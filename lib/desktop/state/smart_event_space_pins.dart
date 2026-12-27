import 'dart:async';

import 'package:chessever/utils/unfinished_work.dart';
import 'package:chessever/providers/auth_state_provider.dart';
import 'package:chessever/repository/favorites/models/favorite_event.dart';
import 'package:chessever/screens/group_event/smart_event/smart_aggregate_event_provider.dart';
import 'package:flutter/foundation.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

// A smart event the reader keeps is a pin in the phone app's My Space: one
// row of `public.user_space_shortcuts`, kind `smartEvent`, keyed on the
// criteria. This file reads and writes those rows in the phone's exact shape
// (`smart_event_shortcut.dart`, `space_shortcuts_provider.dart` there), so a
// smart event made on one device is on the other.
//
// A pin is not a star. The star is the smart event's favourites row
// (`user_favorite_events`, `smart_event:v2:<criteria>`), which is also the
// phone's push subscription; it stays in `favoriteEventsProvider`.

/// The `kind` the phone stores a smart event pin under.
const String kSmartEventSpaceKind = 'smartEvent';

const String _table = 'user_space_shortcuts';

/// One smart event pinned in My Space.
@immutable
class SmartEventSpacePin {
  const SmartEventSpacePin({
    required this.targetId,
    required this.title,
    required this.request,
    this.subtitle,
    this.params = const {},
    this.sortIndex = 0,
    this.createdAt,
  });

  /// The criteria key the phone keyed the row on.
  final String targetId;
  final String title;
  final String? subtitle;

  /// The row's `params`, whole: `request` and every key another client put
  /// beside it (`seed`, `kept`).
  final Map<String, dynamic> params;
  final double sortIndex;
  final DateTime? createdAt;

  /// The smart event the pin opens.
  final SmartEventRequest request;

  /// A row of `user_space_shortcuts` as a pin. Null when it is not a smart
  /// event, or when this app reads other criteria from it than the phone
  /// keyed it on (a criterion this build does not know): it could only open
  /// the wrong games.
  static SmartEventSpacePin? fromRow(Map<String, dynamic> row) {
    if (row['kind'] != kSmartEventSpaceKind) return null;
    final targetId = row['target_id']?.toString() ?? '';
    final title = row['title']?.toString() ?? '';
    if (targetId.isEmpty || title.isEmpty) return null;
    final params =
        row['params'] is Map
            ? Map<String, dynamic>.from(row['params'] as Map)
            : const <String, dynamic>{};
    final raw = params['request'];
    if (raw is! Map) return null;
    final createdAt = DateTime.tryParse(row['created_at']?.toString() ?? '');
    final stamp = createdAt ?? DateTime.fromMillisecondsSinceEpoch(0);
    final SmartEventRequest request;
    try {
      request = SmartEventRequest.fromFavoriteEvent(
        FavoriteEvent(
          id: row['id']?.toString() ?? '',
          userId: '',
          eventId: 'smart_event:v2:$targetId',
          eventName: title,
          metadata: Map<String, dynamic>.from(raw),
          createdAt: stamp,
          updatedAt: stamp,
        ),
      );
    } catch (_) {
      return null;
    }
    if (request.criteriaKey != targetId) return null;
    return SmartEventSpacePin(
      targetId: targetId,
      title: title,
      subtitle: row['subtitle']?.toString(),
      params: params,
      sortIndex: (row['sort_index'] as num?)?.toDouble() ?? 0,
      createdAt: createdAt,
      request: request,
    );
  }
}

/// The `params.request` of a smart event pin: the favourites metadata
/// without the event snapshot or the notification flag. The pin and the star
/// share criteria, not the resolved events.
Map<String, dynamic> smartEventSpaceRequestParams(SmartEventRequest request) {
  return Map<String, dynamic>.of(request.toFavoriteMetadata())
    ..remove('events')
    ..remove('notificationsEnabled');
}

/// The columns of a new smart event pin, as the phone's `SpaceShortcut`
/// writes them. `id` and `user_id` come from the caller and the table.
Map<String, dynamic> smartEventSpaceRow(
  SmartEventRequest request, {
  required double sortIndex,
}) {
  return {
    'kind': kSmartEventSpaceKind,
    'target_id': request.criteriaKey,
    'title': request.displayName,
    'subtitle': request.caption,
    'params': {'request': smartEventSpaceRequestParams(request)},
    'sort_index': sortIndex,
  };
}

/// The rows behind [smartEventSpacePinsProvider]. Overridden in tests.
abstract class SmartEventSpacePinStore {
  /// The signed-in account, or null for a visitor.
  String? get userId;

  /// Every smart event row of [userId], My Space's order first.
  Future<List<Map<String, dynamic>>> read(String userId);

  /// The largest `sort_index` among all of [userId]'s pins, of any kind: a
  /// new pin goes first in My Space.
  Future<double> topSortIndex(String userId);

  Future<Map<String, dynamic>> insert(String userId, Map<String, dynamic> row);

  Future<void> delete(String userId, String targetId);

  /// Rewrites the row keyed [targetId] with [fields].
  Future<void> update(
    String userId,
    String targetId,
    Map<String, dynamic> fields,
  );

  /// Calls [onChange] when a row of [userId] changes on the server. Returns
  /// the unsubscribe.
  void Function() watch(String userId, void Function() onChange);
}

class _SupabaseSmartEventSpacePinStore implements SmartEventSpacePinStore {
  SupabaseClient get _db => Supabase.instance.client;

  @override
  String? get userId {
    try {
      return _db.auth.currentUser?.id;
    } catch (_) {
      // No client yet (a test, or a start before sign-in is ready): nobody
      // is signed in.
      return null;
    }
  }

  @override
  Future<List<Map<String, dynamic>>> read(String userId) async {
    final rows = await _db
        .from(_table)
        .select()
        .eq('user_id', userId)
        .eq('kind', kSmartEventSpaceKind)
        .order('sort_index', ascending: false)
        .order('created_at', ascending: false);
    return [for (final row in rows) Map<String, dynamic>.from(row)];
  }

  @override
  Future<double> topSortIndex(String userId) async {
    final rows = await _db
        .from(_table)
        .select('sort_index')
        .eq('user_id', userId)
        .order('sort_index', ascending: false)
        .limit(1);
    if (rows.isEmpty) return 0;
    return (rows.first['sort_index'] as num?)?.toDouble() ?? 0;
  }

  @override
  Future<Map<String, dynamic>> insert(
    String userId,
    Map<String, dynamic> row,
  ) async {
    try {
      final written =
          await _db
              .from(_table)
              .insert({...row, 'user_id': userId})
              .select()
              .single();
      return Map<String, dynamic>.from(written);
    } on PostgrestException catch (error) {
      // Another device pinned the same criteria first: its row stands.
      if (error.code != '23505') rethrow;
      final existing =
          await _db
              .from(_table)
              .select()
              .eq('user_id', userId)
              .eq('kind', kSmartEventSpaceKind)
              .eq('target_id', row['target_id'] as String)
              .single();
      return Map<String, dynamic>.from(existing);
    }
  }

  @override
  Future<void> delete(String userId, String targetId) async {
    await _db
        .from(_table)
        .delete()
        .eq('user_id', userId)
        .eq('kind', kSmartEventSpaceKind)
        .eq('target_id', targetId);
  }

  @override
  Future<void> update(
    String userId,
    String targetId,
    Map<String, dynamic> fields,
  ) async {
    await _db
        .from(_table)
        .update(fields)
        .eq('user_id', userId)
        .eq('kind', kSmartEventSpaceKind)
        .eq('target_id', targetId);
  }

  @override
  void Function() watch(String userId, void Function() onChange) {
    final channel =
        _db
            .channel('desktop-space-smart-events:$userId')
            .onPostgresChanges(
              event: PostgresChangeEvent.all,
              schema: 'public',
              table: _table,
              filter: PostgresChangeFilter(
                type: PostgresChangeFilterType.eq,
                column: 'user_id',
                value: userId,
              ),
              callback: (_) => onChange(),
            )
            .subscribe();
    return () => unawaited(_db.removeChannel(channel));
  }
}

final smartEventSpacePinStoreProvider = Provider<SmartEventSpacePinStore>(
  (ref) => _SupabaseSmartEventSpacePinStore(),
);

/// The smart events the reader keeps in My Space, the phone's order first.
/// Empty for a visitor.
final smartEventSpacePinsProvider = AsyncNotifierProvider<
  SmartEventSpacePinsNotifier,
  List<SmartEventSpacePin>
>(SmartEventSpacePinsNotifier.new);

/// Whether the smart event keyed [criteriaKey] is pinned in My Space.
final smartEventSpacePinnedProvider = Provider.family<bool, String>((
  ref,
  criteriaKey,
) {
  final pins = ref.watch(smartEventSpacePinsProvider).valueOrNull ?? const [];
  return pins.any((pin) => pin.targetId == criteriaKey);
});

class SmartEventSpacePinsNotifier
    extends AsyncNotifier<List<SmartEventSpacePin>> {
  SmartEventSpacePinStore get _store =>
      ref.read(smartEventSpacePinStoreProvider);

  Timer? _refetch;
  void Function()? _unwatch;

  @override
  Future<List<SmartEventSpacePin>> build() async {
    // Only the id: any other change to the account must not reload the pins.
    try {
      ref.watch(currentUserProvider.select((user) => user?.id));
    } catch (_) {
      // No session layer yet: the store below answers "nobody signed in".
    }
    ref.onDispose(() {
      _refetch?.cancel();
      _unwatch?.call();
      _unwatch = null;
    });
    final uid = _store.userId;
    if (uid == null) return const [];
    try {
      _unwatch = _store.watch(uid, _scheduleRefetch);
    } catch (error) {
      debugPrint('[SmartEventSpacePins] realtime unavailable: $error');
    }
    return _read(uid);
  }

  Future<List<SmartEventSpacePin>> _read(String uid) async {
    final rows = await _store.read(uid);
    final seen = <String>{};
    return [
      for (final row in rows)
        if (SmartEventSpacePin.fromRow(row) case final pin?)
          if (seen.add(pin.targetId)) pin,
    ];
  }

  void _scheduleRefetch() {
    _refetch?.cancel();
    _refetch = Timer(const Duration(milliseconds: 400), () {
      unawaited(refresh());
    });
  }

  /// Reads the pins again. A failed read keeps the list on screen.
  Future<void> refresh() async {
    final uid = _store.userId;
    if (uid == null) return;
    try {
      state = AsyncData(await _read(uid));
    } catch (error) {
      debugPrint('[SmartEventSpacePins] refresh failed: $error');
    }
  }

  /// Pins [request] in My Space, first in its order. No-op when it is pinned
  /// already: the row another device wrote stays as written. Throws when the
  /// write fails, with the list unchanged.
  Future<void> add(SmartEventRequest request) => UnfinishedWork.track(() async {
    final uid = _store.userId;
    if (uid == null) throw StateError('No signed-in account');
    final current = await future;
    final key = request.criteriaKey;
    if (current.any((pin) => pin.targetId == key)) return;
    final top = await _store.topSortIndex(uid);
    final written = await _store.insert(
      uid,
      smartEventSpaceRow(request, sortIndex: top + 1),
    );
    final pin = SmartEventSpacePin.fromRow(written);
    if (pin == null) {
      await refresh();
      return;
    }
    final latest = state.valueOrNull ?? current;
    state = AsyncData([
      pin,
      for (final other in latest)
        if (other.targetId != key) other,
    ]);
  });

  /// Takes the smart event keyed [criteriaKey] out of My Space. Its star, if
  /// any, is untouched. Throws when the write fails, with the list unchanged.
  Future<void> remove(String criteriaKey) => UnfinishedWork.track(() async {
    final uid = _store.userId;
    if (uid == null) throw StateError('No signed-in account');
    await _store.delete(uid, criteriaKey);
    final latest = state.valueOrNull ?? const <SmartEventSpacePin>[];
    state = AsyncData([
      for (final pin in latest)
        if (pin.targetId != criteriaKey) pin,
    ]);
  });

  /// Moves the pin keyed [previousKey] onto [updated]'s criteria, keeping
  /// its place and every other key of its `params`. When [updated] is pinned
  /// already the two collapse onto that pin. No-op without the old pin.
  Future<void> rekey({
    required String previousKey,
    required SmartEventRequest updated,
  }) => UnfinishedWork.track(() async {
    final uid = _store.userId;
    if (uid == null) throw StateError('No signed-in account');
    final current = await future;
    SmartEventSpacePin? previous;
    for (final pin in current) {
      if (pin.targetId == previousKey) previous = pin;
    }
    if (previous == null) return;
    final nextKey = updated.criteriaKey;
    if (nextKey == previousKey) return;
    if (current.any((pin) => pin.targetId == nextKey)) {
      await remove(previousKey);
      return;
    }
    await _store.update(uid, previousKey, {
      'target_id': nextKey,
      'title': updated.displayName,
      'subtitle': updated.caption,
      'params': {
        ...previous.params,
        'request': smartEventSpaceRequestParams(updated),
      },
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    });
    await refresh();
  });
}
