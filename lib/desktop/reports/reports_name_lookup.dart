import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/repository/gamebase/gamebase_repository.dart';
import 'package:chessever/repository/supabase/group_broadcast/group_tour_repository.dart';

/// One event the Reports filter can pick: a `group_broadcasts` row.
class ReportsEventOption {
  const ReportsEventOption({
    required this.id,
    required this.name,
    this.dateStart,
  });

  final String id;
  final String name;
  final DateTime? dateStart;
}

/// The names a Reports address does not carry (Trello #1535): a shared or
/// reloaded `?player=<fideId>` or `?event=<tour ids>` holds ids only, and the
/// pills read better with the player's and the event's names. Also the
/// event picker's search and the tours an event picks.
///
/// It reuses the repositories the rest of the app already reads: the
/// Gamebase player lookup the filter's player picker uses, and the event
/// search and tour reads of [GroupBroadcastRepository].
abstract interface class ReportsNameLookup {
  /// The player's name for [fideId], or null when none is known.
  Future<String?> playerName(int fideId);

  /// Events whose name matches [query], newest first.
  Future<List<ReportsEventOption>> searchEvents(String query);

  /// Every tour (category) of the event: `p_tour_ids` filters by tour.
  Future<List<String>> tourIdsForEvent(String eventId);

  /// The event that holds most of [tourIds], by name, or null.
  Future<String?> eventName(List<String> tourIds);
}

class RepositoryReportsNameLookup implements ReportsNameLookup {
  RepositoryReportsNameLookup({
    required GamebaseRepository gamebase,
    required GroupBroadcastRepository events,
  }) : _gamebase = gamebase,
       _events = events;

  final GamebaseRepository _gamebase;
  final GroupBroadcastRepository _events;

  @override
  Future<String?> playerName(int fideId) async {
    final players = await _gamebase.getPlayers(fideId: '$fideId', pageSize: 5);
    for (final player in players) {
      if (int.tryParse(player.fideId.trim()) != fideId) continue;
      final name = player.name.trim();
      if (name.isNotEmpty) return name;
    }
    return null;
  }

  @override
  Future<List<ReportsEventOption>> searchEvents(String query) async {
    final rows = await _events.searchGroupBroadcastsFromSupabase(
      query,
      throwOnError: true,
    );
    return [
      for (final row in rows)
        if (row.id.isNotEmpty && row.name.trim().isNotEmpty)
          ReportsEventOption(
            id: row.id,
            name: row.name.trim(),
            dateStart: row.dateStart,
          ),
    ];
  }

  @override
  Future<List<String>> tourIdsForEvent(String eventId) =>
      _events.getTourIdsForGroupBroadcast(eventId);

  @override
  Future<String?> eventName(List<String> tourIds) async {
    if (tourIds.isEmpty) return null;
    final repository = _events;
    final mapping = await repository.getTourToGroupBroadcastMapping(tourIds);
    if (mapping.isEmpty) return null;
    final counts = <String, int>{};
    for (final groupId in mapping.values) {
      counts[groupId] = (counts[groupId] ?? 0) + 1;
    }
    final groupId =
        (counts.entries.toList()..sort((a, b) {
              final byCount = b.value.compareTo(a.value);
              return byCount != 0 ? byCount : a.key.compareTo(b.key);
            }))
            .first
            .key;
    final event = await repository.getGroupBroadcastById(groupId);
    final name = event.name.trim();
    return name.isEmpty ? null : name;
  }
}

final reportsNameLookupProvider = Provider.autoDispose<ReportsNameLookup>(
  (ref) => RepositoryReportsNameLookup(
    gamebase: ref.watch(gamebaseRepositoryProvider),
    events: ref.watch(groupBroadcastRepositoryProvider),
  ),
);

/// The Reports event picker's matches for [query] (two characters or more).
final reportsEventSearchProvider = FutureProvider.autoDispose
    .family<List<ReportsEventOption>, String>((ref, query) async {
      final text = query.trim();
      if (text.length < 2) return const [];
      return ref.watch(reportsNameLookupProvider).searchEvents(text);
    });
