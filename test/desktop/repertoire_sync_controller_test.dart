import 'dart:async';
import 'dart:convert';

import 'package:chessever/desktop/repertoire/my_repertoire_provider.dart';
import 'package:chessever/desktop/repertoire/repertoire_positions_provider.dart';
import 'package:chessever/desktop/repertoire/repertoire_sync.dart';
import 'package:chessever/desktop/repertoire/repertoire_sync_ledger.dart';
import 'package:chessever/desktop/setup/visitor_picks.dart';
import 'package:chessever/repository/freemium/freemium_quota.dart';
import 'package:chessever/repository/freemium/freemium_quota_repository.dart';
import 'package:chessever/repository/local_storage/local_storage_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;

const _account = 'user-1';

RepertoireOpening _opening(String eco, String label, List<String> moves) =>
    RepertoireOpening.fromJson({
      'eco': eco,
      'label': label,
      'moves': moves,
      'aggregate': false,
    })!;

RepertoirePosition _position(String title, List<String> moves) {
  // The position after [moves], by replaying them.
  final opening = _opening('C00', title, moves);
  return RepertoirePosition.fromJson({
    'fen': opening.positionFen,
    'title': title,
    'moves': moves,
  })!;
}

final _najdorf = _opening('B90', 'Sicilian Najdorf', [
  'e4',
  'c5',
  'Nf3',
  'd6',
  'd4',
  'cxd4',
  'Nxd4',
  'Nf6',
  'Nc3',
  'a6',
]);
final _french = _opening('C00', 'French Defense', ['e4', 'e6']);
final _caro = _opening('B10', 'Caro-Kann Defense', ['e4', 'c6']);
final _london = _opening('D02', 'London System', [
  'd4',
  'd5',
  'Nf3',
  'Nf6',
  'Bf4',
]);
final _iqp = _position('My IQP', ['d4', 'd5', 'c4', 'e6', 'Nc3', 'c5']);

/// A server that applies the contract's §3.1 rules: an older or equal
/// `updated_at` never overwrites a stored row; settings groups each on their
/// own clock.
class _FakeServer implements RepertoireSyncRemote {
  final rows = <String, RepertoireSyncEntry>{};
  RepertoireSyncSettings? settings;
  bool unsupported = false;
  bool offline = false;

  /// A row this server never takes; a request with it fails as a whole.
  String? refusedKey;

  /// Runs once a push has landed, before the device hears of it.
  void Function()? onLanded;
  int pulls = 0;
  int pushes = 0;
  final _changes = StreamController<void>.broadcast();

  String _key(RepertoireSyncEntry row) => '${row.kind.wire}|${row.entryKey}';

  void store(RepertoireSyncEntry row) {
    final current = rows[_key(row)];
    if (current != null && !row.updatedAt.isAfter(current.updatedAt)) return;
    rows[_key(row)] = row.copyWith(
      dirty: false,
      createdAt: current?.createdAt ?? row.createdAt,
    );
  }

  void _check() {
    if (unsupported) throw const RepertoireSyncUnsupported();
    if (offline) throw Exception('offline');
  }

  @override
  Future<RepertoireRemoteSnapshot> pull() async {
    _check();
    pulls++;
    return (entries: rows.values.toList(), settings: settings);
  }

  @override
  Future<void> pushEntries(List<RepertoireSyncEntry> rows) async {
    _check();
    pushes++;
    if (rows.any((row) => row.entryKey == refusedKey)) {
      throw const PostgrestException(message: 'refused', code: '23514');
    }
    rows.forEach(store);
    final landed = onLanded;
    onLanded = null;
    landed?.call();
  }

  @override
  Future<void> pushSettings(RepertoireSyncSettings incoming) async {
    _check();
    final current = settings;
    if (current == null) {
      settings = incoming.copyWith(starDirty: false, filtersDirty: false);
      return;
    }
    var next = current;
    if (incoming.starUpdatedAt.isAfter(current.starUpdatedAt)) {
      next = next.copyWith(
        star: incoming.star,
        starUpdatedAt: incoming.starUpdatedAt,
      );
    }
    if (incoming.filtersUpdatedAt.isAfter(current.filtersUpdatedAt)) {
      next = next.copyWith(
        pace: incoming.pace,
        minRating: incoming.minRating,
        maxRating: incoming.maxRating,
        sorts: incoming.sorts,
        filtersUpdatedAt: incoming.filtersUpdatedAt,
      );
    }
    settings = next.copyWith(starDirty: false, filtersDirty: false);
  }

  @override
  Stream<void> changes() => _changes.stream;

  List<String> liveKeys(RepertoireEntryKind kind) => [
    for (final row
        in rows.values.where((row) => row.kind == kind && row.isLive).toList()
          ..sort(RepertoireSyncLedger.compareOrder))
      row.entryKey,
  ];
}

/// The device: each scope's lists as the notifiers hold them.
class _Device {
  _Device(this.prefs);

  final SharedPreferences prefs;
  final openings = <String?, RepertoireState>{};
  final positions = <String?, List<RepertoirePosition>>{};
  final statuses = <String?>[];
  int legacyAlerts = 0;

  RepertoireState readOpenings(String? scope) =>
      openings[scope] ??
      RepertoireState.decode(
        prefs.getString(repertoireOpeningsStorageKey(scope)),
      );

  List<RepertoirePosition> readPositions(String? scope) =>
      positions[scope] ??
      decodeRepertoirePositions(
        prefs.getString(repertoirePositionsStorageKey(scope)),
      );

  void save(
    String? scope,
    RepertoireState state, [
    List<RepertoirePosition>? p,
  ]) {
    openings[scope] = state;
    prefs.setString(repertoireOpeningsStorageKey(scope), state.encode());
    if (p != null) {
      positions[scope] = p;
      prefs.setString(
        repertoirePositionsStorageKey(scope),
        encodeRepertoirePositions(p),
      );
    }
  }
}

void main() {
  late SharedPreferences prefs;
  late _FakeServer server;
  late _Device device;
  late DateTime clock;

  RepertoireSyncController controller() => RepertoireSyncController(
    account: _account,
    remote: server,
    prefs: prefs,
    clock: () => clock = clock.add(const Duration(seconds: 1)),
    readOpenings: device.readOpenings,
    readPositions: device.readPositions,
    applyOpenings: (state) async => device.save(_account, state),
    applyPositions: (positions) async {
      device.positions[_account] = positions;
    },
    writeLegacyAlerts: () async => device.legacyAlerts++,
    setStatus: device.statuses.add,
  );

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    await prefs.clear();
    server = _FakeServer();
    device = _Device(prefs);
    clock = DateTime.utc(2026, 12, 11, 12);
  });

  test('first sign-in adopts the account list and a guest list, dropping '
      'nothing, and remote order wins', () async {
    // The server already holds the Caro-Kann (from the phone) and an old
    // tombstone of the French.
    final remoteCaro = RepertoireSyncEntry.fromOpening(
      _caro,
      now: DateTime.utc(2026, 12, 1),
      sortOrder: 1,
    );
    server.rows['opening|${_caro.id}'] = remoteCaro.copyWith(dirty: false);
    server.rows['opening|${_french.id}'] = RepertoireSyncEntry.fromOpening(
      _french,
      now: DateTime.utc(2026, 11, 1),
      sortOrder: 2,
    ).copyWith(deletedAt: DateTime.utc(2026, 11, 2), dirty: false);
    // This device: the account saved the Najdorf and a position; signed out
    // it saved the French.
    device.save(
      _account,
      RepertoireState(openings: [_najdorf], star: RepertoireStarChoice.notify),
      [_iqp],
    );
    device.save(null, RepertoireState(openings: [_french]));
    await prefs.setString(kRepertoireGuestScopesKey, jsonEncode(['']));

    final sync = controller();
    await sync.sync();

    expect(sync.ledger.adopted, isTrue);
    expect(server.liveKeys(RepertoireEntryKind.opening), [
      _caro.id,
      _najdorf.id,
      _french.id,
    ]);
    expect(server.liveKeys(RepertoireEntryKind.position), [_iqp.id]);
    // The stronger star survives adoption.
    expect(server.settings?.star, RepertoireStarChoice.notify);
    expect(
      device.readOpenings(_account).openings.map((opening) => opening.id),
      [_caro.id, _najdorf.id, _french.id],
    );
    expect(device.readPositions(_account).map((p) => p.id), [_iqp.id]);
    // The adopted guest scope leaves the device.
    expect(prefs.getString(repertoireOpeningsStorageKey(null)), isNull);
    expect(jsonDecode(prefs.getString(kRepertoireGuestScopesKey)!), isEmpty);
    expect(device.statuses.last, 'Synced with your account');
    // The ledger is kept on the device under the contract's key.
    expect(prefs.getString(repertoireLedgerStorageKey(_account)), isNotNull);
  });

  test('a local edit is pushed and another device\'s edit is pulled', () async {
    device.save(_account, RepertoireState(openings: [_najdorf]));
    final sync = controller();
    await sync.sync();

    // Removed here: the server keeps a tombstone, never a delete.
    device.save(_account, RepertoireState());
    sync.openingRemoved(_najdorf);
    await sync.sync();
    final row = server.rows['opening|${_najdorf.id}']!;
    expect(row.isLive, isFalse);
    expect(row.data['label'], 'Sicilian Najdorf');

    // Saved on the phone a moment later.
    server.store(
      RepertoireSyncEntry.fromOpening(
        _london,
        now: clock.add(const Duration(minutes: 1)),
        sortOrder: 5,
      ),
    );
    await sync.sync();
    expect(
      device.readOpenings(_account).openings.map((opening) => opening.id),
      [_london.id],
    );
  });

  test('one row the server refuses holds back neither the others nor the '
      'pull', () async {
    device.save(_account, RepertoireState());
    final sync = controller();
    await sync.sync();

    server.refusedKey = _french.id;
    // Another device saved a line meanwhile.
    server.store(
      RepertoireSyncEntry.fromOpening(_london, now: clock, sortOrder: 0),
    );
    final added = [_najdorf, _french, _caro];
    device.save(_account, RepertoireState(openings: added));
    added.forEach(sync.openingSaved);
    await sync.sync();

    expect(
      server.liveKeys(RepertoireEntryKind.opening),
      unorderedEquals([_london.id, _najdorf.id, _caro.id]),
    );
    // Nothing is lost here, and the refused line is still to be sent.
    expect(
      device.readOpenings(_account).openings.map((opening) => opening.id),
      unorderedEquals([_london.id, _najdorf.id, _french.id, _caro.id]),
    );
    expect(sync.ledger.dirtyEntries.single.entryKey, _french.id);

    // The reader is told, and it is not sent again on every tick.
    expect(device.statuses.last, 'One change is on this device only');
    final pushes = server.pushes;
    await sync.sync();
    expect(server.pushes, pushes);
    expect(device.statuses.last, 'One change is on this device only');
    // A new start of the app tries once more.
    server.refusedKey = null;
    final later = controller();
    await later.sync();
    expect(server.liveKeys(RepertoireEntryKind.opening), contains(_french.id));
    expect(device.statuses.last, 'Synced with your account');
  });

  test('one refused add alone is told and not sent again', () async {
    device.save(_account, RepertoireState());
    final sync = controller();
    await sync.sync();
    server.refusedKey = _french.id;
    device.save(_account, RepertoireState(openings: [_french]));
    sync.openingSaved(_french);
    await sync.sync();
    final pushes = server.pushes;
    await sync.sync();
    expect(server.pushes, pushes);
    expect(device.statuses.last, 'One change is on this device only');
  });

  test('a replaced line stays on the account while its replacement is '
      'refused', () async {
    device.save(_account, RepertoireState(openings: [_najdorf]));
    final sync = controller();
    await sync.sync();

    server.refusedKey = _french.id;
    device.save(_account, RepertoireState(openings: [_french]));
    sync.openingSaved(_french, replacedId: _najdorf.id);
    await sync.sync();
    expect(server.liveKeys(RepertoireEntryKind.opening), [_najdorf.id]);
    expect(device.readOpenings(_account).openings.single.id, _french.id);
    // Also after a new start, when both are sent again.
    await controller().sync();
    expect(server.liveKeys(RepertoireEntryKind.opening), [_najdorf.id]);

    server.refusedKey = null;
    await controller().sync();
    expect(server.liveKeys(RepertoireEntryKind.opening), [_french.id]);
  });

  group('Undo of an add', () {
    late RepertoireSyncController sync;
    // The phone saved this position under a name of the reader's own; this
    // device has not heard of it.
    final phones = RepertoirePosition(
      fen: _iqp.fen,
      title: 'My phone name',
      moves: _iqp.moves,
    );

    setUp(() async {
      device.save(_account, RepertoireState(), const []);
      sync = controller();
      await sync.sync();
    });

    void savedOnPhone() => server.store(
      RepertoireSyncEntry.fromPosition(
        phones,
        now: clock.subtract(const Duration(days: 1)),
        sortOrder: 1,
      ),
    );
    void add() {
      device.positions[_account] = [_iqp];
      sync.positionSaved(_iqp);
    }

    void undo() {
      device.positions[_account] = [];
      sync.positionRemoved(_iqp, undoesAdd: true);
    }

    void phoneStillHasIt() {
      final row = server.rows['position|${_iqp.id}']!;
      expect(row.isLive, isTrue);
      expect(row.data['title'], 'My phone name');
      expect(device.readPositions(_account).single.title, 'My phone name');
    }

    test('removes an entry that is only this add', () async {
      add();
      await sync.sync();
      expect(server.liveKeys(RepertoireEntryKind.position), [_iqp.id]);
      undo();
      await sync.sync();
      expect(server.liveKeys(RepertoireEntryKind.position), isEmpty);
      expect(device.readPositions(_account), isEmpty);
    });

    test('keeps the entry another device had saved, name and all', () async {
      savedOnPhone();
      add();
      await sync.sync();
      phoneStillHasIt();
      undo();
      await sync.sync();
      phoneStillHasIt();
    });

    test('keeps it when both happened offline', () async {
      savedOnPhone();
      server.offline = true;
      add();
      await sync.sync();
      undo();
      await sync.sync();
      server.offline = false;
      await sync.sync();
      phoneStillHasIt();
    });

    test('takes back an add that was on its way', () async {
      server.onLanded = undo;
      add();
      await sync.sync();
      expect(server.liveKeys(RepertoireEntryKind.position), isEmpty);
      expect(device.readPositions(_account), isEmpty);
    });

    test('takes it back once when the clock was set back meanwhile', () async {
      server.onLanded = () {
        clock = clock.subtract(const Duration(minutes: 4));
        undo();
      };
      final before = server.pulls;
      add();
      await sync.sync();
      // One read before the push, one after, one for the removal.
      expect(server.pulls - before, lessThanOrEqualTo(4));
      expect(server.liveKeys(RepertoireEntryKind.position), isEmpty);
      expect(device.readPositions(_account), isEmpty);
    });

    test('keeps an entry saved here before the first sync', () async {
      savedOnPhone();
      await prefs.clear();
      sync = controller();
      add();
      await sync.sync();
      undo();
      await sync.sync();
      phoneStillHasIt();
    });

    test('a removal the reader meant still removes everywhere', () async {
      savedOnPhone();
      await sync.sync();
      sync.positionRemoved(phones);
      await sync.sync();
      expect(server.liveKeys(RepertoireEntryKind.position), isEmpty);
    });
  });

  test(
    'an offline remove and a later re-add elsewhere: the later wins',
    () async {
      device.save(_account, RepertoireState(openings: [_najdorf]));
      final sync = controller();
      await sync.sync();

      server.offline = true;
      device.save(_account, RepertoireState());
      sync.openingRemoved(_najdorf); // offline, at T
      await sync.sync();
      expect(device.statuses.last, 'Saved on this device, syncs when online');

      // Another device re-adds it later than T.
      server.rows['opening|${_najdorf.id}'] = RepertoireSyncEntry.fromOpening(
        _najdorf,
        now: clock.add(const Duration(hours: 1)),
        sortOrder: 9,
      ).copyWith(dirty: false);
      server.offline = false;
      await sync.sync();

      expect(server.rows['opening|${_najdorf.id}']!.isLive, isTrue);
      expect(
        device.readOpenings(_account).openings.map((opening) => opening.id),
        [_najdorf.id],
      );
    },
  );

  test(
    'a server without sync tables keeps the old subscription path',
    () async {
      server.unsupported = true;
      device.save(
        _account,
        RepertoireState(
          openings: [_najdorf],
          star: RepertoireStarChoice.notify,
        ),
      );
      final sync = controller();
      expect(sync.alertsFollowSync, isTrue);
      await sync.sync();
      expect(sync.alertsFollowSync, isFalse);
      // What was starred while sync was assumed is written the old way, once.
      expect(device.legacyAlerts, 1);
      await sync.sync();
      expect(device.legacyAlerts, 1);
      expect(server.pushes, 0);
    },
  );

  test(
    'syncs never overlap: a request during one runs once after it',
    () async {
      device.save(_account, RepertoireState(openings: [_najdorf]));
      final sync = controller();
      final first = sync.sync();
      unawaited(sync.sync());
      unawaited(sync.sync());
      await first;
      // Adoption pull + pull, then exactly one more push-and-pull round.
      expect(server.pulls, 3);
    },
  );

  test('an account that was here before gets the lines picked signed out, '
      'within its limit', () async {
    // The one the app's own providers use.
    final prefs =
        (await SharedPreferencesService.instance.ensureInitialized())!;
    await prefs.clear();
    var premium = false;
    ProviderContainer signedIn() {
      final container = ProviderContainer(
        overrides: [
          repertoireSyncUserProvider.overrideWithValue(_account),
          repertoireSyncRemoteProvider(_account).overrideWithValue(server),
          freemiumQuotaRepositoryProvider.overrideWithValue(
            _Quota(() => premium),
          ),
        ],
      );
      addTearDown(container.dispose);
      return container;
    }

    Future<void> pick(ProviderContainer container, List<RepertoireOpening> o) =>
        container
            .read(myRepertoireProvider(null).notifier)
            .applyEdits(add: [for (final x in o) x.selection], premium: false);
    List<String> own(ProviderContainer container) => [
      for (final o in container.read(myRepertoireProvider(_account)).openings)
        o.id,
    ];

    // The first time, sync takes them over by itself.
    var container = signedIn();
    await pick(container, [_najdorf]);
    expect(await keepVisitorOpenings(container.read, _account), 0);
    expect(own(container), [_najdorf.id]);
    expect(container.read(myRepertoireProvider(null)).openings, isEmpty);

    // Later it no longer looks, so they are added here.
    container = signedIn();
    await pick(container, [_najdorf, _french, _caro]);
    expect(await keepVisitorOpenings(container.read, _account), 0);
    expect(own(container), [_najdorf.id, _french.id, _caro.id]);
    expect(container.read(myRepertoireProvider(null)).openings, isEmpty);

    final slav = _opening('D10', 'Slav Defense', ['d4', 'd5', 'c4', 'c6']);
    container = signedIn();
    await pick(container, [_london, slav]);
    expect(await keepVisitorOpenings(container.read, _account), 1);
    expect(own(container), hasLength(freeRepertoireEntries));

    premium = true;
    container = signedIn();
    await pick(container, [slav]);
    expect(await keepVisitorOpenings(container.read, _account), 0);
    expect(own(container).last, slav.id);

    // A first sign-in that is offline: they wait in the browser.
    await pumpEventQueue();
    server.offline = true;
    await prefs.remove(repertoireLedgerStorageKey(_account));
    container = signedIn();
    await pick(container, [_iqpLine]);
    expect(await keepVisitorOpenings(container.read, _account), 0);
    expect(
      container.read(myRepertoireProvider(null)).openings.single.id,
      _iqpLine.id,
    );
  });
}

final _iqpLine = _opening('B13', 'Panov', ['e4', 'c6', 'd4', 'd5', 'exd5']);

class _Quota extends Fake implements FreemiumQuotaRepository {
  _Quota(this.premium);

  final bool Function() premium;

  @override
  Future<FreemiumQuotaResult> check(
    FreemiumQuotaKind kind, {
    int additions = 1,
  }) async => FreemiumQuotaResult.fromServer(kind, additions, {
    'allowed': true,
    'is_premium': premium(),
  });
}
