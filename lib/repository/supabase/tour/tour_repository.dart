import 'package:chessever/repository/supabase/base_repository.dart';
import 'package:chessever/repository/supabase/tour/loaded_tour_consultation_pairs.dart';
import 'package:chessever/repository/supabase/tour/tour.dart';
import 'package:flutter/foundation.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

final tourRepositoryProvider = Provider<TourRepository>((ref) {
  return TourRepository();
});

class TourRepository extends BaseRepository {
  /// Fetch tours by group_broadcast_id or tour id.
  /// First tries matching by group_broadcast_id.
  /// If no results, falls back to matching by tour id directly.
  /// This handles cases where the passed ID is a raw tour_id (For You tab fallback).
  Future<List<Tour>> getTourByGroupId(String groupId) async {
    return handleApiCall(() async {
      // First try matching by group_broadcast_id
      final byGroupResponse = await supabase
          .from('tours')
          .select()
          .eq('group_broadcast_id', groupId)
          .order('avg_elo', ascending: false);

      LoadedTourConsultationPairs.recordRows(byGroupResponse);
      final byGroupTours =
          (byGroupResponse as List).map((json) => Tour.fromJson(json)).toList();

      if (byGroupTours.isNotEmpty) {
        return byGroupTours;
      }

      // Fallback: the passed ID might be a raw tour_id
      // (happens when For You tab uses tour_id as event ID)
      final byIdResponse = await supabase
          .from('tours')
          .select()
          .eq('id', groupId);

      LoadedTourConsultationPairs.recordRows(byIdResponse);
      final byIdTours =
          (byIdResponse as List).map((json) => Tour.fromJson(json)).toList();
      if (byIdTours.isEmpty) {
        return byIdTours;
      }

      final siblingGroupId = byIdTours.first.groupBroadcastId?.trim();
      if (siblingGroupId == null ||
          siblingGroupId.isEmpty ||
          siblingGroupId == groupId) {
        return byIdTours;
      }

      final siblingResponse = await supabase
          .from('tours')
          .select()
          .eq('group_broadcast_id', siblingGroupId)
          .order('avg_elo', ascending: false);

      LoadedTourConsultationPairs.recordRows(siblingResponse);
      final siblingTours =
          (siblingResponse as List).map((json) => Tour.fromJson(json)).toList();
      return siblingTours.isNotEmpty ? siblingTours : byIdTours;
    });
  }

  /// Only the ids of a group's sections: a row's players and standings can
  /// weigh 250 KB, too much for a page that only asks whether one was added.
  Future<List<String>> getTourIdsByGroupId(String groupId) async {
    return handleApiCall(() async {
      final rows = await supabase
          .from('tours')
          .select('id')
          .eq('group_broadcast_id', groupId);
      return [for (final row in rows) row['id'] as String];
    });
  }

  /// The event [tourId] belongs to, with every section it has now. Only what
  /// a list of sections shows is read, for the reason above.
  Future<({String name, List<Tour> tours})?> getEventSections(
    String tourId,
  ) async {
    return handleApiCall(() async {
      final rows = await supabase
          .from('tours')
          .select(
            'event:group_broadcasts!tours_group_broadcast_id_fkey('
            'name,tours!tours_group_broadcast_id_fkey('
            'id,name,slug,dates,avg_elo,is_mirror,mirror:info->>mirror,'
            'tc:info->>tc,location:info->>location))',
          )
          .eq('id', tourId)
          .limit(1);
      final event = rows.isEmpty ? null : rows.first['event'];
      if (event is! Map) return null;
      return (
        name: event['name'] as String? ?? '',
        tours: [
          for (final row in event['tours'] as List? ?? const [])
            Tour(
              id: row['id'] as String,
              name: row['name'] as String? ?? '',
              slug: row['slug'] as String? ?? '',
              info: TourInfo(
                tc: row['tc'] as String?,
                location: row['location'] as String?,
              ),
              createdAt: DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
              url: '',
              tier: 0,
              dates: [
                for (final date in row['dates'] as List? ?? const [])
                  if (DateTime.tryParse('$date') case final parsed?) parsed,
              ],
              players: const [],
              avgElo: (row['avg_elo'] as num?)?.toInt(),
              isMirror: row['is_mirror'] == true || row['mirror'] == 'true',
            ),
        ],
      );
    });
  }

  // Fetch multiple tours by their IDs
  Future<List<Tour>> getToursByIds(List<String> tourIds) async {
    return handleApiCall(() async {
      if (tourIds.isEmpty) {
        return [];
      }

      final response = await supabase
          .from('tours')
          .select()
          .inFilter('id', tourIds);

      LoadedTourConsultationPairs.recordRows(response);
      return (response as List).map((json) => Tour.fromJson(json)).toList();
    });
  }

  /// Fetch tours for multiple group_broadcast IDs in a single query.
  /// Returns a map of `group_broadcast_id` to `List<Tour>`.
  Future<Map<String, List<Tour>>> getToursByGroupBroadcastIds(
    List<String> groupBroadcastIds,
  ) async {
    if (groupBroadcastIds.isEmpty) return {};

    return handleApiCall(() async {
      final response = await supabase
          .from('tours')
          .select()
          .inFilter('group_broadcast_id', groupBroadcastIds)
          .order('avg_elo', ascending: false);

      LoadedTourConsultationPairs.recordRows(response);
      final result = <String, List<Tour>>{};
      for (final json in response as List) {
        final tour = Tour.fromJson(json);
        final gbId = json['group_broadcast_id'] as String?;
        if (gbId != null && gbId.isNotEmpty) {
          result.putIfAbsent(gbId, () => []).add(tour);
        }
      }
      return result;
    });
  }

  /// Fetch tours by country location.
  /// Searches the info->location field which contains "City, Country" format.
  Future<List<Tour>> getToursByCountryLocation({
    required String countryName,
    String? searchQuery,
    int limit = 30,
    int offset = 0,
  }) async {
    return handleApiCall(() async {
      debugPrint(
        '[TourRepository] getToursByCountryLocation: countryName=$countryName, searchQuery=$searchQuery',
      );

      var query = supabase
          .from('tours')
          .select()
          .ilike('info->>location', '%$countryName%');

      // Add search filter if provided
      if (searchQuery != null && searchQuery.trim().isNotEmpty) {
        query = query.ilike('name', '%${searchQuery.trim()}%');
      }

      final response = await query
          .order('dates->0', ascending: false) // Most recent first
          .range(offset, offset + limit - 1);

      final tours =
          (response as List).map((json) => Tour.fromJson(json)).toList();

      debugPrint(
        '[TourRepository] getToursByCountryLocation: found ${tours.length} tours',
      );
      return tours;
    });
  }

  /// Search tours by name with optional country filter.
  Future<List<Tour>> searchTours({
    required String query,
    String? countryName,
    int limit = 30,
    int offset = 0,
  }) async {
    return handleApiCall(() async {
      debugPrint(
        '[TourRepository] searchTours: query=$query, countryName=$countryName',
      );

      var dbQuery = supabase.from('tours').select();

      if (query.trim().isNotEmpty) {
        dbQuery = dbQuery.ilike('name', '%${query.trim()}%');
      }

      if (countryName != null && countryName.isNotEmpty) {
        dbQuery = dbQuery.ilike('info->>location', '%$countryName%');
      }

      final response = await dbQuery
          .order('dates->0', ascending: false)
          .range(offset, offset + limit - 1);

      final tours =
          (response as List).map((json) => Tour.fromJson(json)).toList();

      debugPrint('[TourRepository] searchTours: found ${tours.length} tours');
      return tours;
    });
  }

  /// Get recent tours (for featured/home screen).
  Future<List<Tour>> getRecentTours({int limit = 30, int offset = 0}) async {
    return handleApiCall(() async {
      final response = await supabase
          .from('tours')
          .select()
          .order('created_at', ascending: false)
          .range(offset, offset + limit - 1);

      return (response as List).map((json) => Tour.fromJson(json)).toList();
    });
  }

  /// Search players within a specific tour using Supabase.
  /// This ensures search works correctly regardless of client-side pagination.
  Future<List<TournamentPlayer>> searchPlayersInTour(
    String tourId,
    String query,
  ) async {
    return handleApiCall(() async {
      if (query.trim().isEmpty) return [];

      // Note: Since players are stored in a JSONB array, performing a partial
      // text search directly in Supabase without an RPC requires fetching the
      // array and filtering. If an RPC 'search_tour_players' is added later,
      // it should be used here.
      final response =
          await supabase
              .from('tours')
              .select('players')
              .eq('id', tourId)
              .single();

      final playersRaw = response['players'];
      final playersList = playersRaw is List ? playersRaw : const <dynamic>[];
      final players = parsePlayersFromJson(playersList);

      final lowerQuery = query.toLowerCase().trim();
      return players.where((p) {
        return p.name.toLowerCase().contains(lowerQuery) ||
            (p.title?.toLowerCase().contains(lowerQuery) ?? false) ||
            (p.federation?.toLowerCase().contains(lowerQuery) ?? false);
      }).toList();
    });
  }

  /// The published places of several tours at once, with what says whether a
  /// place means anything there, and nothing else of the tour.
  /// `decidedLater`: the event goes on in a knockout, playoff or tiebreak, so
  /// first place here is not yet the title.
  Future<
    List<
      ({
        String id,
        String name,
        String? format,
        List<TournamentPlayer> players,
        bool decidedLater,
      })
    >
  >
  getTourStandings(List<String> tourIds) async {
    if (tourIds.isEmpty) return const [];
    return handleApiCall(() async {
      final rows = await supabase
          .from('tours')
          .select('id, name, format:info->>format, players, group_broadcast_id')
          .inFilter('id', tourIds);
      final events = {
        for (final row in (rows as List).cast<Map<String, dynamic>>())
          if (row['group_broadcast_id'] case final String event) event,
      };
      final stages =
          events.isEmpty
              ? const <Map<String, dynamic>>[]
              : (await supabase
                          .from('tours')
                          .select('id, name, group_broadcast_id')
                          .inFilter('group_broadcast_id', events.toList())
                      as List)
                  .cast<Map<String, dynamic>>();
      return [
        for (final row in rows.cast<Map<String, dynamic>>())
          (
            id: row['id'] as String,
            name: row['name'] as String? ?? '',
            format: row['format'] as String?,
            players: parsePlayersFromJson(
              row['players'] is List ? row['players'] as List : const [],
            ),
            decidedLater: stages.any(
              (stage) =>
                  stage['id'] != row['id'] &&
                  stage['group_broadcast_id'] == row['group_broadcast_id'] &&
                  isDecidingStageOf(
                    stage['name'] as String? ?? '',
                    row['name'] as String? ?? '',
                  ),
            ),
          ),
      ];
    });
  }

  /// Fetch the full tournament roster for a single tour from Supabase.
  /// Used to compute overall standings / ranks for search results when the
  /// local tour cache may be stale or partial.
  ///
  /// Null when there is no such tour. Games from the game database carry their
  /// event's name as the tour id, so that is an ordinary answer, not an error.
  Future<List<TournamentPlayer>?> getTourPlayers(String tourId) async {
    return handleApiCall(() async {
      final rows = await supabase
          .from('tours')
          .select('players')
          .eq('id', tourId)
          .limit(1);
      if (rows.isEmpty) return null;
      final playersRaw = rows.first['players'];
      final playersList = playersRaw is List ? playersRaw : const <dynamic>[];
      return parsePlayersFromJson(playersList);
    });
  }
}

final _womenSection = RegExp(
  r'\b(women|girls?|female)\b',
  caseSensitive: false,
);

/// Whether [stage] settles the title [section] only leads to: "… | Blitz |
/// Open Knockout" after "… | Blitz | Open", or "… | Playoffs" after
/// "… | Group A". The women's knockout says nothing about the open section.
bool isDecidingStageOf(String stage, String section) {
  final late = RegExp(
    r'knock-?out|play-?offs?|tie-?breaks?|\bfinals?\b',
    caseSensitive: false,
  );
  final early = RegExp(
    r'\b(groups?|pools?|play-?ins?|stages?|qualif\w*|preliminar\w*)\b',
    caseSensitive: false,
  );
  String last(String name) => name.split('|').last;
  if (!late.hasMatch(last(stage)) || late.hasMatch(last(section))) return false;
  // The women's playoffs settle nothing for the open groups beside them.
  if (_womenSection.hasMatch(stage) != _womenSection.hasMatch(section)) {
    return false;
  }
  return stage.toLowerCase().startsWith(section.toLowerCase()) ||
      early.hasMatch(section);
}
