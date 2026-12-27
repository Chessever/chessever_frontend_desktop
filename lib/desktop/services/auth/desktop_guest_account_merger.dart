import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:chessever/desktop/services/auth/guest_account_merge.dart';
import 'package:chessever/desktop/services/error_reporter.dart';
import 'package:chessever/desktop/services/play/play_profile_repository.dart';
import 'package:chessever/desktop/services/play/play_tournament_history_repository.dart';
import 'package:chessever/repository/sqlite/app_database.dart';
import 'package:chessever/utils/host_platform.dart';

/// Reads and writes one account's mergeable rows.
abstract interface class GuestAccountMergeGateway {
  /// Throws when a table cannot be read. A [lenient] read leaves that table
  /// out, and throws only without a connection or when nothing can be read.
  Future<GuestAccountRows> readAccountRows(
    String userId, {
    bool lenient = false,
  });

  /// Writes what the server takes of [plan]. [save] is given what is left after
  /// each write, and completes before the next.
  Future<GuestMergeWrite> applyPlan(
    GuestMergePlan plan, {
    required Future<void> Function(GuestMergePlan left) save,
  });
}

/// Durable home of the copies that wait for their account, one per guest.
abstract class GuestMergePendingStore {
  static const _name = 'guest_merge_pending_v2';

  /// Older builds kept one copy, without its owner.
  static const _oldName = 'guest_merge_pending_v1';

  Future<String?> load(String name);
  Future<void> save(String name, String text);
  Future<void> remove(String name);

  Future<List<GuestAccountSnapshot>> read() async {
    if (await load(_name) case final text?) {
      final list = jsonDecode(text);
      return [
        if (list is List)
          for (final copy in list)
            if (GuestAccountSnapshot.tryDecode(copy.toString())
                case final copy?)
              copy,
      ];
    }
    final old = GuestAccountSnapshot.tryDecode(await load(_oldName));
    return [
      if (old != null)
        GuestAccountSnapshot(
          guestUserId: old.guestUserId,
          capturedAt: old.capturedAt,
          rows: old.rows,
        ),
    ];
  }

  Future<void> write(List<GuestAccountSnapshot> copies) async {
    await save(_name, jsonEncode([for (final copy in copies) copy.encode()]));
    await remove(_oldName);
  }
}

enum GuestMergeStatus { nothingPending, merged, failed }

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
/// 1. [captureGuest] runs while still signed in as the guest, before any auth
///    call.
/// 2. [replayPending] runs as the account. It gives the copy its owner when
///    that is certain, plans the rows once, and writes them until none is left.
class DesktopGuestAccountMerger {
  DesktopGuestAccountMerger({
    required this.gateway,
    required this.pendingStore,
    this.adoptPlayData = adoptGuestPlayDataOnThisDevice,
  });

  final GuestAccountMergeGateway gateway;
  final GuestMergePendingStore pendingStore;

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

  /// Captures the guest's rows. Throws without a connection, so the caller can
  /// stop the sign-in instead of switching away from data it failed to carry.
  /// One broken table does not keep the guest out of their account.
  Future<void> captureGuest(
    String guestUserId, {
    bool leavesPage = false,
    DateTime? now,
  }) => _queued(() async {
    final rows = await gateway.readAccountRows(guestUserId, lenient: true);
    final copies = await pendingStore.read();
    bool isOpen(GuestAccountSnapshot copy) =>
        copy.guestUserId == guestUserId && copy.targetUserId == null;
    final hasOwner = copies.any(
      (copy) => copy.guestUserId == guestUserId && !isOpen(copy),
    );
    await pendingStore.write([
      for (final copy in copies)
        if (!isOpen(copy)) copy,
      if (!rows.isEmpty && !hasOwner)
        GuestAccountSnapshot(
          guestUserId: guestUserId,
          capturedAt: now ?? DateTime.now(),
          rows: rows,
          leavesPage: leavesPage,
        ),
    ]);
  });

  /// Drops the copies [drop] picks.
  Future<void> _remove(bool Function(GuestAccountSnapshot copy) drop) =>
      _queued(() async {
        final copies = await pendingStore.read();
        if (copies.any(drop)) {
          await pendingStore.write([
            for (final copy in copies)
              if (!drop(copy)) copy,
          ]);
        }
      });

  /// The guest gave the sign-in up, and still has everything.
  Future<void> signInCancelled(String guestUserId) => _remove(
    (copy) => copy.guestUserId == guestUserId && copy.targetUserId == null,
  );

  /// [userId], a guest or an account, was deleted.
  Future<void> forgetUser(String userId) => _remove(
    (copy) => copy.guestUserId == userId || copy.targetUserId == userId,
  );

  /// Writes what waits for [targetUserId]. [signedInFromGuestId] is the guest
  /// this run of the app acted for until this sign-in.
  Future<GuestMergeOutcome> replayPending({
    required String targetUserId,
    String? signedInFromGuestId,
    DateTime? now,
  }) => _queued(() async {
    var writes = 0;
    Object? error;
    try {
      final stored = await pendingStore.read();
      if (stored.isEmpty) {
        return const GuestMergeOutcome(GuestMergeStatus.nothingPending);
      }
      final copies = assignGuestCopies(
        stored,
        targetUserId: targetUserId,
        fromGuestId: signedInFromGuestId,
        now: now ?? DateTime.now(),
      );
      await pendingStore.write(copies);
      final mine = [
        for (final copy in copies)
          if (copy.targetUserId == targetUserId) copy,
      ];
      if (mine.isEmpty) {
        return const GuestMergeOutcome(GuestMergeStatus.nothingPending);
      }
      for (final copy in mine) {
        await _adoptPlayData(copy, targetUserId);
        Future<void> keep(GuestMergePlan rest) async {
          final at = copies.indexWhere(
            (other) => other.guestUserId == copy.guestUserId,
          );
          copies[at] = copy.withRest(rest);
          await pendingStore.write(copies);
        }

        var plan = copy.rest;
        if (plan == null) {
          plan = planGuestAccountMerge(
            snapshot: copy,
            destination: await gateway.readAccountRows(targetUserId),
            targetUserId: targetUserId,
          );
          await keep(plan);
        }
        final write = await gateway.applyPlan(plan, save: keep);
        writes += plan.writeCount - write.left.writeCount;
        error ??= write.error;
      }
      copies.removeWhere((copy) => copy.rest?.isEmpty ?? false);
      await pendingStore.write(copies);
      return GuestMergeOutcome(
        copies.any((copy) => copy.targetUserId == targetUserId)
            ? GuestMergeStatus.failed
            : GuestMergeStatus.merged,
        writeCount: writes,
        error: error,
      );
    } catch (e) {
      debugPrint('[GuestMerge] replay failed, kept: $e');
      return GuestMergeOutcome(
        GuestMergeStatus.failed,
        writeCount: writes,
        error: e,
      );
    }
  });

  Future<void> _adoptPlayData(GuestAccountSnapshot copy, String userId) async {
    try {
      await adoptPlayData?.call(
        guestUserId: copy.guestUserId,
        targetUserId: userId,
      );
    } catch (e) {
      debugPrint('[GuestMerge] Play data hand-over failed: $e');
    }
  }
}

/// Paged Supabase implementation. Pages stay under PostgREST's row cap.
class SupabaseGuestAccountMergeGateway implements GuestAccountMergeGateway {
  SupabaseGuestAccountMergeGateway(this._client, {this.now = DateTime.now});

  final SupabaseClient _client;
  final DateTime Function() now;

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
  Future<GuestAccountRows> readAccountRows(
    String userId, {
    bool lenient = false,
  }) async {
    const tables = 7;
    final unread = <String>[];
    Object? last;
    Future<T> read<T>(String table, Future<T> Function() query, T none) async {
      for (var attempt = 1; ; attempt++) {
        try {
          return await query();
        } on PostgrestException catch (e) {
          if (!lenient) rethrow;
          if (attempt == 1) continue;
          last = e;
          unread.add('$table (${e.code})');
          return none;
        }
      }
    }

    Future<List<GuestMergeRow>> list(
      String table,
      String orderColumn, {
      String ownerColumn = 'user_id',
    }) => read(
      table,
      () => _selectAll(
        table,
        ownerColumn: ownerColumn,
        userId: userId,
        orderColumn: orderColumn,
      ),
      const [],
    );
    Future<GuestMergeRow?> one(String table) =>
        read(table, () => _selectOne(table, userId), null);

    final results = await Future.wait<Object?>([
      list('user_favorite_players', 'player_name'),
      list('user_favorite_events', 'event_id'),
      list('user_folders', 'id'),
      list('user_saved_analyses', 'id'),
      list('book_subscriptions', 'folder_id', ownerColumn: 'subscriber_id'),
      one('user_engine_settings'),
      one('user_notification_preferences'),
    ]);
    if (unread.length == tables) throw last!;
    if (unread.isNotEmpty) {
      ErrorReporter.report(
        StateError('Guest tables not read: ${unread.join(', ')}'),
        tag: 'auth.guest_merge',
      );
    }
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

  /// On how many days the server refused a waiting row, and the last of them:
  /// one sign-in asks several times. Never sent.
  static const _triesKey = '_tries';
  static const _triedOnKey = '_tried_on';
  static const _maxTries = 3;

  /// [row] after being refused today, or null when that was the last time.
  GuestMergeRow? _refused(GuestMergeRow row) {
    final today = now().toUtc().toIso8601String().substring(0, 10);
    if (row[_triedOnKey] == today) return row;
    final tries = (row[_triesKey] as int? ?? 0) + 1;
    if (tries >= _maxTries) return null;
    return {...row, _triesKey: tries, _triedOnKey: today};
  }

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
    var batch = [
      for (final row in rows)
        {...row}
          ..remove(_triesKey)
          ..remove(_triedOnKey),
    ];
    while (true) {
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
  }

  /// Whether the server said no to these rows: bad data, a broken rule, no
  /// right to it. Anything else, a missing column too, can be put right.
  static bool _isRefusal(Object error) =>
      error is PostgrestException &&
      RegExp(r'^((22|23)...|42501)$').hasMatch(error.code ?? '');

  @override
  Future<GuestMergeWrite> applyPlan(
    GuestMergePlan plan, {
    required Future<void> Function(GuestMergePlan left) save,
  }) async {
    var left = plan;
    Object? firstError;
    // Folders the account lacks. What belongs in them waits.
    final missing = <Object?>{};
    final renamed = <Object?>{};
    for (final table in plan.tables.keys) {
      final isFolders = table == 'user_folders';
      final needs = isFolders ? 'parent_id' : 'folder_id';
      final waiting = <GuestMergeRow>[];
      void wait(GuestMergeRow row) {
        waiting.add(row);
        if (isFolders) missing.add(row['id']);
      }

      // Folders one at a time, parents first. The others together, and one at
      // a time once the server refuses something among them.
      var size = isFolders ? 1 : _writeChunk;
      var todo = left.tables[table]!;
      while (todo.isNotEmpty) {
        if (missing.contains(todo.first[needs])) {
          wait(todo.first);
          todo = todo.sublist(1);
          continue;
        }
        final batch = [
          for (final row in todo.take(size))
            if (!missing.contains(row[needs])) row,
        ];
        final error = await _errorOf(table, batch);
        if (error != null && !_isRefusal(error)) {
          firstError ??= error;
          // Without a connection nothing else goes either.
          if (error is! PostgrestException) {
            return (left: left, error: firstError);
          }
          // Not now: the other tables may still go.
          todo.forEach(wait);
          break;
        }
        if (error != null && batch.length > 1) {
          size = 1;
          continue;
        }
        if (error is PostgrestException) {
          final row = batch.single;
          if (isFolders && error.code == '23505' && renamed.add(row['id'])) {
            left = resolveGuestFolderClash(
              left,
              row,
              await _selectAll(
                table,
                ownerColumn: 'user_id',
                userId: row['user_id'] as String,
                orderColumn: 'id',
              ),
            );
            todo = left.folders.sublist(waiting.length);
            await save(left);
            continue;
          }
          // A followed book that is gone, or no longer shared by its owner,
          // is no loss to report or to try again.
          if (table != 'book_subscriptions') {
            firstError ??= error;
            if (_refused(row) case final kept?) wait(kept);
          }
        }
        todo = [
          for (final row in todo)
            if (!batch.contains(row)) row,
        ];
        left = left.withRows(table, [...waiting, ...todo]);
        await save(left);
      }
    }
    return (left: left, error: firstError);
  }
}

/// Stores the waiting copies as a file in application support. Saved analyses
/// carry whole games, which is too much for SharedPreferences. Writes go to a
/// temp file first and are renamed into place.
class FileGuestMergePendingStore extends GuestMergePendingStore {
  FileGuestMergePendingStore({Future<Directory> Function()? directory})
    : _directory = directory ?? getApplicationSupportDirectory;

  final Future<Directory> Function() _directory;

  Future<File> _file(String name) async =>
      File('${(await _directory()).path}$hostPathSeparator$name.json');

  @override
  Future<String?> load(String name) async {
    final file = await _file(name);
    return await file.exists() ? await file.readAsString() : null;
  }

  @override
  Future<void> save(String name, String text) async {
    final file = await _file(name);
    await file.parent.create(recursive: true);
    final temp = File('${file.path}.tmp');
    await temp.writeAsString(text, flush: true);
    await temp.rename(file.path);
  }

  @override
  Future<void> remove(String name) async {
    final file = await _file(name);
    if (await file.exists()) await file.delete();
  }
}

/// Browser variant of [FileGuestMergePendingStore]. A browser tab has no
/// application support directory, and localStorage caps out at a few
/// megabytes, so the copies go to the app's SQLite store, which the browser
/// build keeps in IndexedDB. Sign-in in the browser leaves the page and comes
/// back, so this store is what carries the guest's data across.
class AppDatabaseGuestMergePendingStore extends GuestMergePendingStore {
  @override
  Future<String?> load(String name) => AppDatabase.instance.getString(name);

  @override
  Future<void> save(String name, String text) =>
      AppDatabase.instance.setString(name, text);

  @override
  Future<void> remove(String name) => AppDatabase.instance.remove(name);
}
