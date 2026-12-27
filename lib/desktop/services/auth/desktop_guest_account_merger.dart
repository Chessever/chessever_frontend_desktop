import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:chessever/desktop/services/auth/guest_account_merge.dart';
import 'package:chessever/desktop/services/play/play_profile_repository.dart';
import 'package:chessever/desktop/services/play/play_tournament_history_repository.dart';
import 'package:chessever/repository/sqlite/app_database.dart';
import 'package:chessever/utils/host_platform.dart';

/// Reads and writes one account's mergeable rows.
abstract interface class GuestAccountMergeGateway {
  Future<GuestAccountRows> readAccountRows(String userId);

  /// `id` and `created_at` of the account's folders among [ids].
  Future<List<GuestMergeRow>> readFolders(String userId, Set<String> ids);

  /// Applies [plan] as far as the server takes it. Every write must be
  /// idempotent: it runs again when a previous attempt failed partway.
  Future<GuestMergeWrite> applyPlan(GuestMergePlan plan);
}

/// Durable home of the snapshot between capture and a confirmed replay.
abstract interface class GuestMergePendingStore {
  Future<GuestAccountSnapshot?> read();
  Future<void> write(GuestAccountSnapshot snapshot);
  Future<void> clear();
}

/// Extension point for a server-authorized merge into an account that already
/// existed before the guest signed in (see
/// `docs/freemium_guest_merge_contract.md`). Such a merge can prove control of
/// both identities and reach guest rows the client can no longer read.
///
/// No such RPC is deployed, so the shipped implementation is
/// [UnavailableGuestAccountServerMerge] and every merge uses the client-side
/// replay, which carries everything the guest could read before signing in.
abstract interface class GuestAccountServerMerge {
  bool get isAvailable;

  Future<void> mergeInto({
    required GuestAccountSnapshot snapshot,
    required String targetUserId,
  });
}

class UnavailableGuestAccountServerMerge implements GuestAccountServerMerge {
  const UnavailableGuestAccountServerMerge();

  @override
  bool get isAvailable => false;

  @override
  Future<void> mergeInto({
    required GuestAccountSnapshot snapshot,
    required String targetUserId,
  }) {
    throw UnsupportedError('No server-authorized guest merge is deployed.');
  }
}

/// A sign-in landing on a user created more than this long ago joined an
/// account that already existed.
const kGuestMergeNewIdentityWindow = Duration(minutes: 10);

bool isLikelyExistingDesktopAccount({
  required String? createdAt,
  required DateTime now,
}) {
  final created = DateTime.tryParse(createdAt ?? '');
  if (created == null) return true;
  return now.toUtc().difference(created.toUtc()) > kGuestMergeNewIdentityWindow;
}

enum GuestMergeStatus {
  nothingPending,
  sameAccount,

  /// A snapshot waits here for another account.
  someoneElses,

  /// The same, found out just now.
  withheld,
  merged,
  failed,
}

/// Hands this device's Play documents (games, ratings, rewards) from the
/// guest to the account it signed in to. Their upload happens in the Play
/// sync (`PlayProfileRepository.syncNow`), which re-sends everything under
/// the account's id; the guest's own server rows are left in place.
typedef GuestPlayDataAdopter =
    Future<void> Function({
      required String guestUserId,
      required String targetUserId,
    });

Future<void> adoptGuestPlayDataOnThisDevice({
  required String guestUserId,
  required String targetUserId,
}) async {
  // Played events first: their hand-over never throws, so the games'
  // hand-over below always runs too.
  await PlayTournamentHistoryRepository(
    AppDatabase.instance,
  ).adoptGuestEvents(guestUserId: guestUserId, targetUserId: targetUserId);
  await PlayProfileRepository().adoptGuestPlayData(
    guestUserId: guestUserId,
    targetUserId: targetUserId,
  );
}

@immutable
class GuestMergeOutcome {
  const GuestMergeOutcome(this.status, {this.writeCount = 0, this.error});

  final GuestMergeStatus status;
  final int writeCount;
  final Object? error;

  /// The snapshot is still stored and the next attempt retries it.
  bool get retryPending => status == GuestMergeStatus.failed;
}

/// Carries a guest's data across the anonymous to permanent switch.
///
/// 1. [captureGuest] runs while still signed in as the guest and persists the
///    snapshot before any auth call.
/// 2. [replayPending] runs as the new account. It clears the snapshot only
///    after every write succeeded; a failure keeps it for the next attempt,
///    and the guest's own rows are never deleted by the client.
class DesktopGuestAccountMerger {
  DesktopGuestAccountMerger({
    required this.gateway,
    required this.pendingStore,
    this.serverMerge = const UnavailableGuestAccountServerMerge(),
    this.adoptPlayData = adoptGuestPlayDataOnThisDevice,
  });

  final GuestAccountMergeGateway gateway;
  final GuestMergePendingStore pendingStore;
  final GuestAccountServerMerge serverMerge;

  /// Play data lives on this device, not in the snapshot. A guest who
  /// played without favourites or folders leaves no snapshot; the Play
  /// sync adopts guest-owned documents on its own for that case.
  final GuestPlayDataAdopter? adoptPlayData;

  Future<void> _serial = Future<void>.value();

  Future<T> _queued<T>(Future<T> Function() task) {
    final result = _serial.then((_) => task());
    _serial = result.then<void>((_) {}, onError: (_) {});
    return result;
  }

  /// Captures the guest's rows. Throws when they cannot be read, so the caller
  /// can stop the sign-in instead of switching away from data it failed to
  /// carry. An empty guest keeps any snapshot an earlier attempt left behind.
  Future<GuestAccountSnapshot?> captureGuest(
    String guestUserId, {
    DateTime? now,
  }) {
    return _queued(() async {
      final rows = await gateway.readAccountRows(guestUserId);
      if (rows.isEmpty) return pendingStore.read();
      final snapshot = GuestAccountSnapshot(
        guestUserId: guestUserId,
        capturedAt: now ?? DateTime.now(),
        rows: rows,
        signInStarted: true,
      );
      await pendingStore.write(snapshot);
      return snapshot;
    });
  }

  /// The sign-in a snapshot was taken for did not happen, or the device was
  /// signed out: whoever signs in next is not known to be that guest.
  Future<void> signInOver() => _queued(() async {
    final snapshot = await pendingStore.read();
    if (snapshot == null || !snapshot.signInStarted) return;
    if (snapshot.targetUserId != null) return;
    await pendingStore.write(snapshot.signInOver());
  });

  Future<GuestMergeOutcome> replayPending({
    required String targetUserId,
    required bool targetIsExistingAccount,
    String? signedInFromGuestId,
    DateTime? signedInAt,
  }) {
    return _queued(() async {
      GuestAccountSnapshot? snapshot;
      try {
        snapshot = await pendingStore.read();
      } catch (e) {
        return GuestMergeOutcome(GuestMergeStatus.failed, error: e);
      }
      if (snapshot == null) {
        return const GuestMergeOutcome(GuestMergeStatus.nothingPending);
      }
      if (snapshot.guestUserId == targetUserId) {
        // The identity was linked in place: the rows already belong here.
        await pendingStore.clear();
        return const GuestMergeOutcome(GuestMergeStatus.sameAccount);
      }
      try {
        var theirs = guestSnapshotIsFor(
          snapshot,
          targetUserId: targetUserId,
          signedInFromGuestId: signedInFromGuestId,
          signedInAt: signedInAt,
        );
        if (theirs == null) {
          final ids = guestMergeFolderCopyIds(snapshot, targetUserId);
          theirs = guestMergeCopiedAtSignIn(
            snapshot,
            ids.isEmpty
                ? const []
                : await gateway.readFolders(targetUserId, ids),
          );
          if (!theirs) {
            await pendingStore.write(snapshot.withheldFrom(targetUserId));
            return const GuestMergeOutcome(GuestMergeStatus.withheld);
          }
        }
        if (!theirs) {
          return const GuestMergeOutcome(GuestMergeStatus.someoneElses);
        }
        if (snapshot.targetUserId == null) {
          snapshot = snapshot.claimedBy(targetUserId);
          await pendingStore.write(snapshot);
        }
      } catch (e) {
        return GuestMergeOutcome(GuestMergeStatus.failed, error: e);
      }
      final adopt = adoptPlayData;
      if (adopt != null) {
        try {
          await adopt(
            guestUserId: snapshot.guestUserId,
            targetUserId: targetUserId,
          );
        } catch (e) {
          debugPrint('[GuestMerge] Play data hand-over failed: $e');
        }
      }
      try {
        var writes = 0;
        Object? error;
        if (targetIsExistingAccount && serverMerge.isAvailable) {
          await serverMerge.mergeInto(
            snapshot: snapshot,
            targetUserId: targetUserId,
          );
        } else {
          for (var attempt = 1; ; attempt++) {
            final plan =
                snapshot!.rest ??
                planGuestAccountMerge(
                  snapshot: snapshot,
                  destination: await gateway.readAccountRows(targetUserId),
                  targetUserId: targetUserId,
                );
            if (plan.isEmpty) break;
            final write = await gateway.applyPlan(plan);
            writes += plan.writeCount - write.left.writeCount;
            error = write.error;
            final next = snapshot.after(plan, write);
            if (next == null) break;
            // Kept at once, so that a stop here repeats nothing already done.
            await pendingStore.write(snapshot = next);
            if (write.replan && attempt < 3) continue;
            debugPrint('[GuestMerge] not all written, rest kept: $error');
            return GuestMergeOutcome(
              GuestMergeStatus.failed,
              writeCount: writes,
              error: error,
            );
          }
        }
        await pendingStore.clear();
        return GuestMergeOutcome(
          GuestMergeStatus.merged,
          writeCount: writes,
          error: error,
        );
      } catch (e) {
        debugPrint('[GuestMerge] replay failed, kept: $e');
        return GuestMergeOutcome(GuestMergeStatus.failed, error: e);
      }
    });
  }
}

/// Paged Supabase implementation. Pages stay under PostgREST's row cap.
class SupabaseGuestAccountMergeGateway implements GuestAccountMergeGateway {
  SupabaseGuestAccountMergeGateway(this._client);

  final SupabaseClient _client;

  static const _pageSize = 500;
  static const _writeChunk = 25;

  Future<List<GuestMergeRow>> _selectAll(
    String table, {
    required String ownerColumn,
    required String userId,
    required String orderColumn,
  }) async {
    final rows = <GuestMergeRow>[];
    for (var from = 0; ; from += _pageSize) {
      final page = await _client
          .from(table)
          .select()
          .eq(ownerColumn, userId)
          .order(orderColumn, ascending: true)
          .range(from, from + _pageSize - 1);
      rows.addAll(page.map((row) => Map<String, dynamic>.from(row)));
      if (page.length < _pageSize) return rows;
    }
  }

  Future<GuestMergeRow?> _selectOne(String table, String userId) async {
    final row =
        await _client.from(table).select().eq('user_id', userId).maybeSingle();
    return row == null ? null : Map<String, dynamic>.from(row);
  }

  @override
  Future<GuestAccountRows> readAccountRows(String userId) async {
    final results = await Future.wait<Object?>([
      _selectAll(
        'user_favorite_players',
        ownerColumn: 'user_id',
        userId: userId,
        orderColumn: 'player_name',
      ),
      _selectAll(
        'user_favorite_events',
        ownerColumn: 'user_id',
        userId: userId,
        orderColumn: 'event_id',
      ),
      _selectAll(
        'user_folders',
        ownerColumn: 'user_id',
        userId: userId,
        orderColumn: 'id',
      ),
      _selectAll(
        'user_saved_analyses',
        ownerColumn: 'user_id',
        userId: userId,
        orderColumn: 'id',
      ),
      _selectAll(
        'book_subscriptions',
        ownerColumn: 'subscriber_id',
        userId: userId,
        orderColumn: 'folder_id',
      ),
      _selectOne('user_engine_settings', userId),
      _selectOne('user_notification_preferences', userId),
    ]);
    return GuestAccountRows(
      favoritePlayers: results[0]! as List<GuestMergeRow>,
      favoriteEvents: results[1]! as List<GuestMergeRow>,
      folders: results[2]! as List<GuestMergeRow>,
      savedAnalyses: results[3]! as List<GuestMergeRow>,
      bookSubscriptions: results[4]! as List<GuestMergeRow>,
      engineSettings: results[5] as GuestMergeRow?,
      notificationPreferences: results[6] as GuestMergeRow?,
    );
  }

  @override
  Future<List<GuestMergeRow>> readFolders(
    String userId,
    Set<String> ids,
  ) async => [
    for (final row in await _client
        .from('user_folders')
        .select('id,created_at')
        .eq('user_id', userId)
        .inFilter('id', ids.toList()))
      Map<String, dynamic>.from(row),
  ];

  static const _conflictKeys = {
    'user_favorite_players': 'user_id,player_name',
    'user_favorite_events': 'user_id,event_id',
    'book_subscriptions': 'folder_id,subscriber_id',
    'user_engine_settings': 'user_id',
    'user_notification_preferences': 'user_id',
    'user_folders': 'id',
    'user_saved_analyses': 'id',
  };

  /// Writes [rows], leaving out a column the database has begun to compute
  /// itself or no longer has. Answers with the error, if any.
  Future<Object?> _errorOf(String table, List<GuestMergeRow> rows) async {
    var batch = rows;
    while (batch.isNotEmpty) {
      try {
        await _client
            .from(table)
            .upsert(
              batch,
              onConflict: _conflictKeys[table],
              ignoreDuplicates: true,
            );
        return null;
      } on PostgrestException catch (e) {
        final named =
            const {'428C9', 'PGRST204'}.contains(e.code)
                ? RegExp(
                  '''["']([^"']+)["'] column|column "([^"]+)"''',
                ).firstMatch(e.message)
                : null;
        final column = named?.group(1) ?? named?.group(2);
        if (column == null || !batch.any((row) => row.containsKey(column))) {
          return e;
        }
        batch = [
          for (final row in batch) {...row}..remove(column),
        ];
      } catch (e) {
        return e;
      }
    }
    return null;
  }

  /// Whether asking again gives the same answer: bad data, a broken rule, no
  /// right to it. Anything else can pass.
  static bool _isRefusal(Object error) =>
      error is PostgrestException &&
      RegExp(r'^(22|23|42)...$').hasMatch(error.code ?? '');

  @override
  Future<GuestMergeWrite> applyPlan(GuestMergePlan plan) async {
    final left = {...plan.tables};
    Object? firstError;
    for (final MapEntry(key: table, value: rows) in plan.tables.entries) {
      final isFolders = table == 'user_folders';
      final refused = <GuestMergeRow>[];
      // A folder without its parent and a game without its folder would only
      // be refused too.
      final missing = <Object?>{
        if (table == 'user_saved_analyses')
          for (final folder in left['user_folders']!) folder['id'],
      };
      final needs = isFolders ? 'parent_id' : 'folder_id';

      // Folders one at a time, parents first.
      final chunk = isFolders ? 1 : _writeChunk;
      for (var i = 0; i < rows.length; i += chunk) {
        final open = <GuestMergeRow>[];
        for (final row in rows.skip(i).take(chunk)) {
          if (missing.contains(row[needs])) {
            refused.add(row);
            if (isFolders) missing.add(row['id']);
          } else {
            open.add(row);
          }
        }
        final error = await _errorOf(table, open);
        if (error == null) continue;
        // One bad row refuses all it came with: find it.
        for (final row in open) {
          final why = open.length == 1 ? error : await _errorOf(table, [row]);
          if (why == null) continue;
          // A followed book that is gone, or no longer shared by its owner.
          if (table == 'book_subscriptions' && _isRefusal(why)) continue;
          firstError ??= why;
          final replan =
              isFolders && why is PostgrestException && why.code == '23505';
          if (replan || !_isRefusal(why)) {
            left[table] = [...refused, ...rows.skip(i)];
            return GuestMergeWrite(
              left: GuestMergePlan.fromTables(left),
              error: firstError,
              stopped: !replan,
              replan: replan,
            );
          }
          refused.add(row);
          if (isFolders) missing.add(row['id']);
        }
      }
      left[table] = refused;
    }
    return GuestMergeWrite(
      left: GuestMergePlan.fromTables(left),
      error: firstError,
    );
  }
}

/// Stores the pending snapshot as a file in application support. Saved
/// analyses carry whole games, which is too much for SharedPreferences. Writes
/// go to a temp file first and are renamed into place.
class FileGuestMergePendingStore implements GuestMergePendingStore {
  FileGuestMergePendingStore({Future<Directory> Function()? directory})
    : _directory = directory ?? getApplicationSupportDirectory;

  final Future<Directory> Function() _directory;

  Future<File> _file() async {
    final base = await _directory();
    return File('${base.path}${hostPathSeparator}guest_merge_pending_v1.json');
  }

  @override
  Future<GuestAccountSnapshot?> read() async {
    final file = await _file();
    if (!await file.exists()) return null;
    return GuestAccountSnapshot.tryDecode(await file.readAsString());
  }

  @override
  Future<void> write(GuestAccountSnapshot snapshot) async {
    final file = await _file();
    await file.parent.create(recursive: true);
    final temp = File('${file.path}.tmp');
    await temp.writeAsString(snapshot.encode(), flush: true);
    await temp.rename(file.path);
  }

  @override
  Future<void> clear() async {
    final file = await _file();
    if (await file.exists()) await file.delete();
  }
}

/// Browser variant of [FileGuestMergePendingStore]. A browser tab has no
/// application support directory, and localStorage caps out at a few
/// megabytes, so the snapshot goes to the app's SQLite store, which the
/// browser build keeps in IndexedDB. Sign-in in the browser leaves the page
/// and comes back, so this store is what carries the guest's data across.
class AppDatabaseGuestMergePendingStore implements GuestMergePendingStore {
  static const _key = 'guest_merge_pending_v1';

  @override
  Future<GuestAccountSnapshot?> read() async {
    final raw = await AppDatabase.instance.getString(_key);
    return GuestAccountSnapshot.tryDecode(raw);
  }

  @override
  Future<void> write(GuestAccountSnapshot snapshot) =>
      AppDatabase.instance.setString(_key, snapshot.encode());

  @override
  Future<void> clear() => AppDatabase.instance.remove(_key);
}
