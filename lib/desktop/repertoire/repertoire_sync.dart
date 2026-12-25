// Repertoire account sync: the phone, this app and app.chessever.com keep one
// Repertoire per account. The binding contract is the shared
// `repertoire-sync-contract.md` (tables `repertoire_entries` and
// `repertoire_settings`, last write wins with tombstones, the alert
// subscription derived by the server). The merge rules live in
// `repertoire_sync_ledger.dart`; this file moves rows between the ledger,
// the device's lists and the server.
import 'dart:async';
import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:chessever/desktop/repertoire/my_repertoire_provider.dart';
import 'package:chessever/desktop/repertoire/repertoire_positions_provider.dart';
import 'package:chessever/desktop/repertoire/repertoire_sync_hooks.dart';
import 'package:chessever/desktop/repertoire/repertoire_sync_ledger.dart';
import 'package:chessever/desktop/repertoire/repertoire_sync_status.dart';
import 'package:chessever/desktop/state/desktop_account_identity.dart';
import 'package:chessever/desktop/state/desktop_window_role.dart';
import 'package:chessever/repository/local_storage/local_storage_repository.dart';

/// Every 3 minutes as a fallback (contract §8).
const Duration kRepertoireSyncEvery = Duration(minutes: 3);

/// Realtime events are coalesced this long before a sync (contract §8).
const Duration kRepertoireSyncDebounce = Duration(milliseconds: 400);

/// Not on the first frames: the first sync, the realtime channel and the
/// timers wait this long after launch, as Prepare's sync does. An account
/// that signs in later starts at once.
const Duration kRepertoireSyncLaunchDelay = Duration(seconds: 8);

/// Completes [kRepertoireSyncLaunchDelay] after the shell first watches
/// Repertoire sync. Once per container, so a later sign-in does not wait
/// again. A provider so tests need not wait.
final repertoireSyncLaunchGateProvider = Provider<Future<void>>(
  (ref) => Future<void>.delayed(kRepertoireSyncLaunchDelay),
);

/// The device key of an account's ledger (contract §6).
String repertoireLedgerStorageKey(String account) =>
    'my_repertoire_sync_v1:$account';

/// The scopes written while signed out or as a guest (contract §7).
const String kRepertoireGuestScopesKey = 'my_repertoire_guest_scopes_v1';

/// The account Repertoire syncs for: a signed-in, non-anonymous account, in
/// the main window only. Null otherwise.
final repertoireSyncUserProvider = Provider<String?>((ref) {
  if (ref.watch(desktopWindowRoleProvider) != DesktopWindowRole.main) {
    return null;
  }
  final identity = ref.watch(desktopAccountIdentityProvider);
  if (identity.staleSession || !identity.isPermanent) return null;
  return identity.userId;
});

/// What the server holds for an account.
typedef RepertoireRemoteSnapshot =
    ({List<RepertoireSyncEntry> entries, RepertoireSyncSettings? settings});

/// This server has no Repertoire sync tables yet.
class RepertoireSyncUnsupported implements Exception {
  const RepertoireSyncUnsupported();
}

/// The server side of one account's sync. A provider so tests can stand in.
abstract interface class RepertoireSyncRemote {
  Future<RepertoireRemoteSnapshot> pull();
  Future<void> pushEntries(List<RepertoireSyncEntry> rows);
  Future<void> pushSettings(RepertoireSyncSettings settings);

  /// Fires on any change to the account's rows, and once the channel is
  /// subscribed (which catches up after a reconnect).
  Stream<void> changes();
}

final repertoireSyncRemoteProvider =
    Provider.family<RepertoireSyncRemote, String>(
      (ref, account) => RepertoireSyncSupabase(account),
    );

/// Reads and writes the account's rows through PostgREST (RLS keeps them the
/// account's own) and listens on `repertoire-sync:<uid>`.
class RepertoireSyncSupabase implements RepertoireSyncRemote {
  RepertoireSyncSupabase(this.account);

  final String account;

  SupabaseClient get _client => Supabase.instance.client;

  static bool _missing(PostgrestException error) =>
      error.code == '42P01' ||
      error.code == 'PGRST205' ||
      error.code == 'PGRST204' ||
      error.code == 'PGRST202';

  Future<T> _guard<T>(Future<T> Function() call) async {
    try {
      return await call();
    } on PostgrestException catch (error) {
      if (_missing(error)) throw const RepertoireSyncUnsupported();
      rethrow;
    }
  }

  @override
  Future<RepertoireRemoteSnapshot> pull() => _guard(() async {
    final rows = await _client
        .from('repertoire_entries')
        .select()
        .eq('user_id', account);
    final settings =
        await _client
            .from('repertoire_settings')
            .select()
            .eq('user_id', account)
            .maybeSingle();
    return (
      entries: [
        for (final row in rows as List)
          if (RepertoireSyncEntry.fromRow(row) case final entry?) entry,
      ],
      settings:
          settings == null ? null : RepertoireSyncSettings.fromRow(settings),
    );
  });

  @override
  Future<void> pushEntries(List<RepertoireSyncEntry> rows) => _guard(() async {
    if (rows.isEmpty) return;
    await _client.from('repertoire_entries').upsert([
      for (final row in rows) row.toRow(account),
    ], onConflict: 'user_id,kind,entry_key');
  });

  @override
  Future<void> pushSettings(RepertoireSyncSettings settings) =>
      _guard(() async {
        await _client
            .from('repertoire_settings')
            .upsert(settings.toRow(account), onConflict: 'user_id');
      });

  @override
  Stream<void> changes() {
    late final RealtimeChannel channel;
    late final StreamController<void> controller;
    controller = StreamController<void>(
      onListen: () {
        channel = _client.channel('repertoire-sync:$account');
        for (final table in const [
          'repertoire_entries',
          'repertoire_settings',
        ]) {
          channel.onPostgresChanges(
            event: PostgresChangeEvent.all,
            schema: 'public',
            table: table,
            filter: PostgresChangeFilter(
              type: PostgresChangeFilterType.eq,
              column: 'user_id',
              value: account,
            ),
            callback: (_) => controller.add(null),
          );
        }
        channel.subscribe((status, _) {
          if (status == RealtimeSubscribeStatus.subscribed) {
            controller.add(null);
          }
        });
      },
      onCancel: () async {
        try {
          await _client.removeChannel(channel);
        } catch (_) {
          // The channel is gone with the session.
        }
      },
    );
    return controller.stream;
  }
}

/// One account's sync on this device. It records every local edit in the
/// ledger, pushes then pulls, and lands what it pulls in the device's lists.
class RepertoireSyncController implements RepertoireLocalChanges {
  RepertoireSyncController({
    required this.account,
    required RepertoireSyncRemote remote,
    required this.readOpenings,
    required this.readPositions,
    required this.applyOpenings,
    required this.applyPositions,
    required this.writeLegacyAlerts,
    required this.setStatus,
    DateTime Function()? clock,
    SharedPreferences? prefs,
  }) : _remote = remote,
       _clock = clock ?? (() => DateTime.now().toUtc()),
       _prefsOverride = prefs {
    _ledger = RepertoireSyncLedger.decode(
      _prefs?.getString(repertoireLedgerStorageKey(account)),
    );
  }

  final String account;
  final RepertoireSyncRemote _remote;
  final DateTime Function() _clock;
  final SharedPreferences? _prefsOverride;

  /// The device's lists of a scope (the account's, or a guest scope's).
  final RepertoireState Function(String? scope) readOpenings;
  final List<RepertoirePosition> Function(String? scope) readPositions;

  /// Lands the ledger's visible lists in the account's notifiers.
  final Future<void> Function(RepertoireState state) applyOpenings;
  final Future<void> Function(List<RepertoirePosition> positions)
  applyPositions;

  /// The subscription write of a server without sync tables.
  final Future<void> Function() writeLegacyAlerts;
  final void Function(String? status) setStatus;

  late RepertoireSyncLedger _ledger;
  bool? _supported;
  Future<void>? _inflight;
  bool _again = false;
  bool _disposed = false;
  Timer? _debounce;

  /// The entries added here since the app started: the clock of the row the
  /// add wrote (null while the first sync has not written one) and the row it
  /// took the place of. Undo takes back that row and no other.
  final _adds =
      <RepertoireEntryId, ({DateTime? at, RepertoireSyncEntry? before})>{};

  /// Adds taken back before the server was seen to hold them, by the clock
  /// they wrote: one that was already on its way is removed there too.
  final _undone = <RepertoireEntryId, DateTime>{};

  /// Rows the server refused, as they were sent. They stay on the device and
  /// are sent again when they change or the app starts again.
  final _refused = <RepertoireEntryId, RepertoireSyncEntry>{};

  SharedPreferences? get _prefs =>
      _prefsOverride ?? SharedPreferencesService.instance.prefsOrNull;

  @visibleForTesting
  RepertoireSyncLedger get ledger => _ledger;

  /// Whether this device has taken over what was saved here signed out.
  bool get adopted => _ledger.adopted;

  @override
  bool get alertsFollowSync => _supported != false;

  DateTime get _now => _clock();

  void _save() {
    final prefs = _prefs;
    if (prefs == null) return;
    unawaited(
      prefs
          .setString(repertoireLedgerStorageKey(account), _ledger.encode())
          .catchError((_) => false),
    );
  }

  /// Records a local edit: the ledger first, then a sync (contract §3.2).
  /// Before adoption the device's lists are what adoption reads, so the
  /// edit is already in them. [added] is the entry a new add writes.
  void _record(
    RepertoireSyncLedger Function(RepertoireSyncLedger) change, {
    RepertoireEntryId? added,
  }) {
    if (_disposed) return;
    final before = _ledger.entries[added];
    if (_ledger.adopted) {
      _ledger = change(_ledger);
      _save();
    }
    if (added != null && before?.isLive != true) {
      _adds[added] = (at: _ledger.entries[added]?.updatedAt, before: before);
      _undone.remove(added);
    }
    schedule(immediate: true);
  }

  /// Takes an add back. Only the row that add wrote goes: when another device
  /// had saved the entry, or changed it since, its row stays and shows again.
  void _undoAdd(RepertoireEntryId id) {
    if (_disposed) return;
    final add = _adds.remove(id);
    final row = _ledger.entries[id];
    if (_ledger.adopted && row != null) {
      final at = add?.at;
      if (at == null || !row.updatedAt.isAtSameMomentAs(at)) {
        unawaited(_land());
      } else if (row.dirty) {
        // Not seen on the server: nothing to remove there, unless it is on
        // its way now ([_merge]).
        _ledger = _ledger.putBack(id, add?.before);
        _undone[id] = at;
      } else {
        _ledger = _ledger.remove(id.kind, id.key, now: _after(at));
      }
      _save();
    }
    schedule(immediate: true);
  }

  /// Now, or just past [at] when the device's clock was set back since: the
  /// server skips a write that is not newer than the row it changes.
  DateTime _after(DateTime at) {
    final now = _now;
    return now.isAfter(at) ? now : at.add(const Duration(milliseconds: 1));
  }

  @override
  void openingSaved(RepertoireOpening opening, {String? replacedId}) => _record(
    (ledger) =>
        replacedId == null
            ? ledger.addOpening(opening, now: _now)
            : ledger.replaceOpening(replacedId, opening, now: _now),
    added:
        replacedId == null
            ? (kind: RepertoireEntryKind.opening, key: opening.id)
            : null,
  );

  @override
  void openingRemoved(RepertoireOpening opening, {bool undoesAdd = false}) =>
      _removed((
        kind: RepertoireEntryKind.opening,
        key: opening.id,
      ), undoesAdd: undoesAdd);

  @override
  void positionSaved(RepertoirePosition position) => _record(
    (ledger) => ledger.addPosition(position, now: _now),
    added: (kind: RepertoireEntryKind.position, key: position.id),
  );

  @override
  void positionRemoved(RepertoirePosition position, {bool undoesAdd = false}) =>
      _removed((
        kind: RepertoireEntryKind.position,
        key: position.id,
      ), undoesAdd: undoesAdd);

  void _removed(RepertoireEntryId id, {required bool undoesAdd}) =>
      undoesAdd
          ? _undoAdd(id)
          : _record((ledger) => ledger.remove(id.kind, id.key, now: _now));

  @override
  void starChanged(RepertoireStarChoice star) =>
      _record((ledger) => ledger.setStar(star, now: _now));

  @override
  void filtersChanged(RepertoireState state) =>
      _record((ledger) => ledger.setFilters(state.filters, now: _now));

  /// Asks for a sync: at once, or after the realtime debounce.
  void schedule({bool immediate = false}) {
    if (_disposed || _supported == false) return;
    _debounce?.cancel();
    if (immediate) {
      unawaited(sync());
      return;
    }
    _debounce = Timer(kRepertoireSyncDebounce, () => unawaited(sync()));
  }

  /// One sync: adoption the first time on this device, then push and pull.
  /// Never two at once: a request during a sync runs one more after it, and
  /// every caller's future completes once that run is done.
  Future<void> sync() {
    if (_disposed || _supported == false) return Future.value();
    final inflight = _inflight;
    if (inflight != null) {
      _again = true;
      return inflight;
    }
    return _inflight = _loop().whenComplete(() => _inflight = null);
  }

  Future<void> _loop() async {
    do {
      _again = false;
      await _syncOnce();
    } while (_again && !_disposed && _supported != false);
  }

  /// Whether anything is left that the server may still take.
  bool get _pending =>
      _ledger.dirtySettings != null || _ledger.pushable(_refused).isNotEmpty;

  /// The status once nothing is [_pending]: synced, or how many changes the
  /// server refused, which stay on this device.
  String get _settled {
    final kept =
        _ledger.dirtyEntries
            .where((row) => _refused[row.id]?.sameContent(row) ?? false)
            .length;
    return switch (kept) {
      0 => 'Synced with your account',
      1 => 'One change is on this device only',
      _ => '$kept changes are on this device only',
    };
  }

  Future<void> _syncOnce() async {
    if (_pending) setStatus('Saving…');
    try {
      if (!_ledger.adopted) {
        await _adopt();
        if (_disposed) return;
      }
      await _push();
      if (_disposed) return;
      await _pull();
      if (_disposed) return;
      _supported = true;
      setStatus(_pending ? 'Saving…' : _settled);
    } on RepertoireSyncUnsupported {
      if (_disposed) return;
      // The server has no sync tables yet: the Repertoire stays on this
      // device and the subscription is written the old way, once now for
      // what was saved while sync was assumed.
      final first = _supported == null;
      _supported = false;
      setStatus(null);
      if (first) {
        try {
          await writeLegacyAlerts();
        } catch (_) {
          // The next star or entry change writes it again.
        }
      }
    } catch (_) {
      if (_disposed) return;
      setStatus(
        _pending || !_ledger.adopted
            ? 'Saved on this device, syncs when online'
            : _settled,
      );
    }
  }

  /// First sync of this account on this device (contract §7): the remote
  /// rows, then everything saved here under the account and as a guest,
  /// nothing dropped.
  Future<void> _adopt() async {
    final remote = await _remote.pull();
    if (_disposed) return;
    final guests = _guestScopes();
    final scopes = <String?>[account, ...guests];
    final openings = <RepertoireOpening>[];
    final positions = <RepertoirePosition>[];
    final seenOpenings = <String>{};
    final seenPositions = <String>{};
    for (final scope in scopes) {
      for (final opening in readOpenings(scope).openings) {
        if (seenOpenings.add(opening.id)) openings.add(opening);
      }
      for (final position in readPositions(scope)) {
        if (seenPositions.add(position.id)) positions.add(position);
      }
    }
    final own = readOpenings(account);
    // A guest's star never carries over: it was never the account's.
    _ledger = RepertoireSyncLedger.adopt(
      remote: remote.entries,
      remoteSettings: remote.settings,
      localOpenings: openings,
      localPositions: positions,
      localState: own,
      now: _now,
    );
    // What was added here before this first sync and is new to the account
    // was written just now.
    _adds.updateAll((id, add) {
      final row = _ledger.entries[id];
      return row != null && row.dirty
          ? (at: row.updatedAt, before: add.before)
          : add;
    });
    _save();
    await _land();
    _clearGuestScopes(guests);
  }

  Future<void> _push() async {
    if (_ledger.pushable(_refused).any(_isNewHere)) {
      // An entry added here may be on the account already, from a device this
      // one has not heard of. That row stays as it is, name and all.
      final remote = await _remote.pull();
      if (_disposed) return;
      for (final row in remote.entries) {
        final local = _ledger.entries[row.id];
        if (row.isLive && local != null && _isNewHere(local)) {
          _ledger = _ledger.putBack(row.id, row);
        }
      }
      _merge(remote);
    }
    final rows = _ledger.pushable(_refused);
    final settings = _ledger.dirtySettings;
    if (rows.isEmpty && settings == null) return;
    var sent = rows;
    try {
      await _remote.pushEntries(rows);
    } on PostgrestException catch (error) {
      if (!_isRefusal(error)) rethrow;
      sent = [];
      if (rows.length == 1) {
        _refused[rows.single.id] = rows.single;
      } else {
        // One row the server will not take fails the whole request. Send
        // them one by one, so it cannot hold back the others or the pull
        // after it. Live rows first: a replaced opening goes only once its
        // replacement is in.
        for (final row in [
          ...rows.where((row) => row.isLive),
          ...rows.where((row) => !row.isLive),
        ]) {
          if (!_ledger.pushable(_refused).any((r) => r.id == row.id)) continue;
          try {
            await _remote.pushEntries([row]);
            sent.add(row);
          } on PostgrestException catch (error) {
            if (!_isRefusal(error)) rethrow;
            _refused[row.id] = row;
          }
          if (_disposed) return;
        }
      }
    }
    if (settings != null) await _remote.pushSettings(settings);
    if (_disposed) return;
    _ledger = _ledger.markPushed(sent, settings);
    _save();
  }

  /// Whether the server refused the content of a row (SQLSTATE classes 22
  /// and 23), rather than the request.
  static bool _isRefusal(PostgrestException error) =>
      RegExp(r'^2[23]\w{3}$').hasMatch(error.code ?? '');

  /// Whether [row] is an add made here that the server has not been seen to
  /// hold. An entry removed and saved again here is an edit of it instead.
  bool _isNewHere(RepertoireSyncEntry row) {
    final add = _adds[row.id];
    final at = add?.at;
    return at != null &&
        row.isLive &&
        row.dirty &&
        row.updatedAt.isAtSameMomentAs(at) &&
        add?.before?.dirty != true;
  }

  /// Merges a read of the account. An add taken back while it was on its way
  /// to the server is removed there now.
  void _merge(RepertoireRemoteSnapshot remote) {
    _ledger = _ledger.mergePull(remote.entries, remote.settings);
    for (final MapEntry(key: id, value: at) in _undone.entries.toList()) {
      final row = _ledger.entries[id];
      if (row != null && row.isLive && row.updatedAt.isAtSameMomentAs(at)) {
        _ledger = _ledger.remove(id.kind, id.key, now: _after(at));
        _undone.remove(id);
        _again = true;
      }
    }
    _save();
  }

  Future<void> _pull() async {
    final remote = await _remote.pull();
    if (_disposed) return;
    _merge(remote);
    await _land();
  }

  /// Writes the ledger's visible lists to the device when they changed.
  Future<void> _land() async {
    final state = _ledger.visibleState();
    final positions = _ledger.visiblePositions();
    if (state.encode() != readOpenings(account).encode()) {
      await applyOpenings(state);
    }
    if (encodeRepertoirePositions(positions) !=
        encodeRepertoirePositions(readPositions(account))) {
      await applyPositions(positions);
    }
  }

  List<String?> _guestScopes() {
    final raw = _prefs?.getString(kRepertoireGuestScopesKey);
    if (raw == null) return const [];
    try {
      final values = jsonDecode(raw);
      if (values is! List) return const [];
      return [
        for (final value in values)
          if (value is String)
            if (value.isEmpty) null else if (value != account) value,
      ];
    } on FormatException {
      return const [];
    }
  }

  /// Adopted guest scopes leave the device: their entries now live in the
  /// account (contract §7 step 5).
  void _clearGuestScopes(List<String?> adopted) {
    final prefs = _prefs;
    if (prefs == null || adopted.isEmpty) return;
    for (final scope in adopted) {
      unawaited(prefs.remove(repertoireOpeningsStorageKey(scope)));
      unawaited(prefs.remove(repertoirePositionsStorageKey(scope)));
    }
    final left = [
      for (final scope in readGuestScopes(prefs))
        if (!adopted.contains(scope.isEmpty ? null : scope)) scope,
    ];
    unawaited(prefs.setString(kRepertoireGuestScopesKey, jsonEncode(left)));
  }

  void dispose() {
    _disposed = true;
    _debounce?.cancel();
  }
}

/// The guest scopes recorded on this device, `""` for signed out.
List<String> readGuestScopes(SharedPreferences prefs) {
  final raw = prefs.getString(kRepertoireGuestScopesKey);
  if (raw == null) return const [];
  try {
    final values = jsonDecode(raw);
    return values is List ? values.whereType<String>().toList() : const [];
  } on FormatException {
    return const [];
  }
}

/// A signed-out or guest scope: it records itself so the next account
/// signed in on this device adopts what it saved (contract §7).
class GuestRepertoireScope extends NoRepertoireSync {
  const GuestRepertoireScope(this.scope);

  final String? scope;

  void _note() {
    final prefs = SharedPreferencesService.instance.prefsOrNull;
    if (prefs == null) return;
    final key = scope ?? '';
    final scopes = readGuestScopes(prefs);
    if (scopes.contains(key)) return;
    unawaited(
      prefs
          .setString(kRepertoireGuestScopesKey, jsonEncode([...scopes, key]))
          .catchError((_) => false),
    );
  }

  @override
  void openingSaved(RepertoireOpening opening, {String? replacedId}) => _note();

  @override
  void positionSaved(RepertoirePosition position) => _note();
}

/// The running sync for [account], while it is the signed-in full account.
final repertoireSyncControllerProvider = Provider.family<
  RepertoireSyncController?,
  String
>((ref, account) {
  if (ref.watch(repertoireSyncUserProvider) != account) return null;
  final controller = RepertoireSyncController(
    account: account,
    remote: ref.watch(repertoireSyncRemoteProvider(account)),
    readOpenings: (scope) => ref.read(myRepertoireProvider(scope)),
    readPositions: (scope) => ref.read(repertoirePositionsProvider(scope)),
    applyOpenings:
        (state) =>
            ref.read(myRepertoireProvider(account).notifier).applySynced(state),
    applyPositions:
        (positions) => ref
            .read(repertoirePositionsProvider(account).notifier)
            .applySynced(positions),
    writeLegacyAlerts: () async {
      final state = ref.read(myRepertoireProvider(account));
      if (state.star != RepertoireStarChoice.notify) return;
      await ref.read(repertoireAlertWriterProvider)(
        account,
        repertoireMatchOf(
          openings: state.openings,
          positions: ref.read(repertoirePositionsProvider(account)),
        ),
        state.filters,
      );
    },
    setStatus: (status) {
      final notifier = ref.read(repertoireSyncStatusProvider(account).notifier);
      if (notifier.state != status) notifier.state = status;
    },
  );
  ref.onDispose(controller.dispose);
  return controller;
});

/// Keeps the signed-in account's Repertoire in sync while the shell runs:
/// at sign-in and start, on every realtime change, when the app comes back
/// to the front, and every [kRepertoireSyncEvery] (contract §8).
final repertoireSyncProvider = Provider<void>((ref) {
  // Read before the account: the launch clock starts with the shell, not
  // with the first signed-in account.
  final launched = ref.read(repertoireSyncLaunchGateProvider);
  final account = ref.watch(repertoireSyncUserProvider);
  if (account == null) return;
  final controller = ref.watch(repertoireSyncControllerProvider(account));
  if (controller == null) return;
  final remote = ref.watch(repertoireSyncRemoteProvider(account));
  var disposed = false;
  StreamSubscription<void>? changes;
  Timer? tick;
  AppLifecycleListener? lifecycle;
  ref.onDispose(() {
    disposed = true;
    unawaited(changes?.cancel());
    tick?.cancel();
    lifecycle?.dispose();
  });
  unawaited(
    launched.then((_) {
      if (disposed) return;
      changes = remote.changes().listen(
        (_) => controller.schedule(),
        onError: (_) {},
      );
      tick = Timer.periodic(
        kRepertoireSyncEvery,
        (_) => unawaited(controller.sync()),
      );
      lifecycle = AppLifecycleListener(
        onResume: () => controller.schedule(immediate: true),
      );
      unawaited(controller.sync());
    }),
  );
});
