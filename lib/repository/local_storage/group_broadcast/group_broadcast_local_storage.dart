import 'dart:convert';

import 'package:flutter/foundation.dart';

import 'package:chessever/repository/sqlite/app_database.dart';
import 'package:chessever/repository/supabase/group_broadcast/group_broadcast.dart';
import 'package:chessever/repository/supabase/group_broadcast/group_tour_repository.dart';
import 'package:chessever/screens/group_event/group_event_screen.dart';
import 'package:chessever/widgets/event_card/starred_provider.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

final groupBroadcastLocalStorage = Provider.family<
  GroupBroadcastLocalStorage,
  GroupEventCategory
>((ref, category) => GroupBroadcastLocalStorage(ref: ref, category: category));

enum _LocalGroupBroadcastStorage { upcoming, current, past, forYou }

class GroupBroadcastLocalStorage {
  GroupBroadcastLocalStorage({required this.ref, required this.category});

  final Ref ref;
  final GroupEventCategory category;

  String get localStorageName {
    switch (category) {
      case GroupEventCategory.forYou:
        return _LocalGroupBroadcastStorage.forYou.name;
      case GroupEventCategory.upcoming:
        return _LocalGroupBroadcastStorage.upcoming.name;
      case GroupEventCategory.current:
        return _LocalGroupBroadcastStorage.current.name;
      case GroupEventCategory.past:
        return _LocalGroupBroadcastStorage.past.name;
      case GroupEventCategory.search:
        return _LocalGroupBroadcastStorage.current.name;
    }
  }

  String get _cacheKey => 'group_broadcast_$localStorageName';
  String get _cacheTimeKey => 'group_broadcast_${localStorageName}_time';

  Future<void> fetchAndSaveGroupBroadcasts() async {
    try {
      final broadcasts = await _fetchGroupBroadcastsFromSource();
      final db = ref.read(appDatabaseProvider);
      final encoded = _encodeGroupBroadcastsList(broadcasts);
      await db.setCacheAndInt(
        cacheKey: _cacheKey,
        cacheValue: jsonEncode(encoded),
        intKey: _cacheTimeKey,
        intValue: DateTime.now().millisecondsSinceEpoch,
      );
    } catch (_) {
      // Local storage failure is not critical - Supabase is source of truth
    }
  }

  Future<List<GroupBroadcast>> _fetchGroupBroadcastsFromSource() async {
    switch (category) {
      case GroupEventCategory.forYou:
      case GroupEventCategory.search:
        return <GroupBroadcast>[];
      case GroupEventCategory.current:
        return ref
            .read(groupBroadcastRepositoryProvider)
            .getCurrentGroupBroadcasts();
      case GroupEventCategory.upcoming:
        return ref
            .read(groupBroadcastRepositoryProvider)
            .getUpcomingGroupBroadcasts(orderBy: 'date_start', ascending: true);
      case GroupEventCategory.past:
        final events = await ref
            .read(groupBroadcastRepositoryProvider)
            .getPastGroupBroadcasts(limit: 300);
        return _ensureStarredEventsIncluded(events);
    }
  }

  Future<List<GroupBroadcast>> _fetchSaveAndReturnGroupBroadcasts() async {
    final broadcasts = await _fetchGroupBroadcastsFromSource();
    // Caching is strictly best-effort. A failed local write (a slow or locked
    // SQLite file on desktop, a transient init timeout, ...) must never drop
    // data we already fetched from Supabase — otherwise the caller falls back
    // to an empty list even though the network succeeded.
    try {
      final db = ref.read(appDatabaseProvider);
      final encoded = _encodeGroupBroadcastsList(broadcasts);
      await db.setCacheAndInt(
        cacheKey: _cacheKey,
        cacheValue: jsonEncode(encoded),
        intKey: _cacheTimeKey,
        intValue: DateTime.now().millisecondsSinceEpoch,
      );
    } catch (error) {
      debugPrint('GroupBroadcast cache write failed ($_cacheKey): $error');
    }
    return broadcasts;
  }

  Future<List<GroupBroadcast>> fetchGroupBroadcasts() async {
    // Supabase is the source of truth; the local cache is only an optimization
    // layered on top. Read the cache defensively: if the shared local database
    // is momentarily unavailable (cold-start init timeout, lock contention on
    // the large desktop DB) we must still fall through to the network instead
    // of silently returning an empty list. Returning empty here is what made
    // Current/Past render "No tournaments in this view" while live data — and a
    // perfectly valid on-disk cache — were both available.
    int? lastFetched;
    var cachedBroadcasts = const <GroupBroadcast>[];
    try {
      final db = ref.read(appDatabaseProvider);
      lastFetched = await db.getInt(_cacheTimeKey);
      cachedBroadcasts = await getGroupBroadcasts();
    } catch (error) {
      debugPrint('GroupBroadcast cache read failed ($_cacheKey): $error');
    }

    final isStale =
        lastFetched == null ||
        (DateTime.now().millisecondsSinceEpoch - lastFetched) > 25 * 60 * 1000;
    final shouldRefresh = isStale || cachedBroadcasts.isEmpty;

    if (!shouldRefresh) {
      return cachedBroadcasts;
    }

    try {
      return await _fetchSaveAndReturnGroupBroadcasts();
    } catch (error) {
      // Network failed too — serve whatever cache we managed to read (possibly
      // empty). Both layers down is the only path that yields no events.
      debugPrint('GroupBroadcast network fetch failed ($_cacheKey): $error');
      return cachedBroadcasts;
    }
  }

  Future<List<GroupBroadcast>> _ensureStarredEventsIncluded(
    List<GroupBroadcast> tours,
  ) async {
    final starredIds = ref.read(starredProvider(localStorageName));
    final allStarredIds = <String>{...starredIds};

    if (allStarredIds.isEmpty) return tours;

    final currentIds = tours.map((t) => t.id).toSet();
    final missingStarredIds = allStarredIds.where(
      (id) => !currentIds.contains(id),
    );

    if (missingStarredIds.isEmpty) return tours;

    final missingStarredEvents = <GroupBroadcast>[];
    for (final id in missingStarredIds) {
      try {
        final event = await ref
            .read(groupBroadcastRepositoryProvider)
            .getPastGroupBroadcastById(id);
        missingStarredEvents.add(event);
      } catch (e) {
        continue;
      }
    }

    return [
      ...missingStarredEvents.where((e) => !currentIds.contains(e.id)),
      ...tours,
    ];
  }

  Future<List<GroupBroadcast>> getGroupBroadcasts() async {
    try {
      final db = ref.read(appDatabaseProvider);
      final entry = await db.getCache(key: _cacheKey);
      if (entry == null) return <GroupBroadcast>[];

      final jsonList = jsonDecode(entry.value) as List;
      return _decodeGroupBroadcastsList(jsonList.cast<String>());
    } catch (_) {
      return <GroupBroadcast>[];
    }
  }

  /// The server's list; throws when it cannot be read, where [refresh]
  /// answers with the saved copy.
  Future<List<GroupBroadcast>> refreshFromServer() =>
      _fetchSaveAndReturnGroupBroadcasts();

  Future<List<GroupBroadcast>> refresh() async {
    try {
      return await _fetchSaveAndReturnGroupBroadcasts();
    } catch (_) {
      return getGroupBroadcasts();
    }
  }

  Future<List<GroupBroadcast>> searchGroupBroadcastsByName(String query) async {
    try {
      final broadcasts = await getGroupBroadcasts();
      if (query.isEmpty) return broadcasts;

      final queryLower = query.toLowerCase().trim();
      final queryWords =
          queryLower
              .split(RegExp(r'\s+'))
              .where((word) => word.isNotEmpty)
              .toList();

      return broadcasts.where((gb) {
        final nameLower = gb.name.toLowerCase();
        final allText = [
          nameLower,
          ...gb.search.map((s) => s.toLowerCase()),
        ].join(' ');
        return queryWords.every((word) => allText.contains(word));
      }).toList();
    } catch (e) {
      return <GroupBroadcast>[];
    }
  }
}

List<String> _encodeGroupBroadcastsList(List<GroupBroadcast> list) =>
    list.map((e) => json.encode(e.toJson())).toList();

List<GroupBroadcast> _decodeGroupBroadcastsList(List<String> jsonList) =>
    jsonList.map((e) => GroupBroadcast.fromJson(json.decode(e))).toList();

List<GroupBroadcast> decodeGroupBroadcastsInIsolate(List<String> jsonStrings) =>
    jsonStrings.map((e) => GroupBroadcast.fromJson(json.decode(e))).toList();
