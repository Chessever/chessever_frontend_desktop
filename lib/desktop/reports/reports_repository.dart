import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:chessever/desktop/reports/missed_chance_topic.dart';
import 'package:chessever/desktop/reports/report_game_type.dart';
import 'package:chessever/desktop/reports/saved_game_report.dart';
import 'package:chessever/repository/supabase/game/games.dart';
import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';

/// Keyset position after the last raw row a page read.
typedef ReportsCursor = ({String? lastMoveTime, String gameId});

/// One page of saved reports. Mirrors the phone's `AnalyzedGamesPage`.
@immutable
class ReportsPage {
  const ReportsPage({
    required this.items,
    this.nextCursor,
    this.storyPlies = const {},
  });

  final List<GamesTourModel> items;
  final ReportsCursor? nextCursor;

  /// Under a type filter, the one-based ply where that story starts in each
  /// game, by game id. Length types carry no evidence, and All carries none.
  final Map<String, int> storyPlies;
}

/// Rows read per page.
const int kReportsPageSize = 30;

/// A stalled request is bounded; the pane offers Retry.
const Duration kReportsRequestTimeout = Duration(seconds: 10);

final reportsRepositoryProvider = Provider<ReportsRepository>(
  (ref) => ReportsRepository(client: () => Supabase.instance.client),
);

/// The phone's `DiscoveryRepository.fetchAnalyzedGamesPage`, on its own:
/// saved ChessEver reports, newest first, from existing `games` columns.
class ReportsRepository {
  ReportsRepository({required this.client});

  final SupabaseClient Function() client;

  /// The cursor advances over raw candidates even if none pass validation.
  /// Null timestamps follow dated games; id breaks ties in both groups.
  /// These predicates and this order match the server's
  /// `games_saved_reports_page_idx`: change them on every app together.
  Future<ReportsPage> fetchPage({
    int pageSize = kReportsPageSize,
    ReportsCursor? after,
    DateTime? since,
    DateTime? until,
    ReportGameType? gameType,
  }) async {
    if (pageSize <= 0) return const ReportsPage(items: []);
    // All keeps the phone's exact query. A type reads the same table by tag;
    // its result and PGN binding are checked per row ([reportClassificationBinds]).
    var query = client()
        .from('games')
        .select(
          gameType == null
              ? _reportGameColumns
              : '$_reportGameColumns, report_game_classification',
        )
        .inFilter('status', kReportFinalStatuses.toList(growable: false))
        .like('pgn', r'%[\%eval %')
        .or(r'pgn.like.%$24%,pgn.ilike.%chessever_annotation%')
        // A Combined section's copies of its real sections' games.
        .eq('is_mirror', false);
    if (gameType != null) {
      query = query.contains('report_game_classification', {
        'tags': [gameType.key],
      });
    }
    if (since != null) {
      query = query.gte('last_move_time', since.toUtc().toIso8601String());
    }
    if (until != null) {
      query = query.lt('last_move_time', until.toUtc().toIso8601String());
    }
    if (after != null) {
      final time = after.lastMoveTime;
      if (time == null) {
        query = query.isFilter('last_move_time', null).gt('id', after.gameId);
      } else {
        // Quoted PostgREST literals keep punctuation in ids and timestamps
        // from changing the filter grammar. ANDed with the report filter.
        final timestamp = jsonEncode(time);
        final id = jsonEncode(after.gameId);
        query = query.or(
          'last_move_time.lt.$timestamp,'
          'and(last_move_time.eq.$timestamp,id.gt.$id),'
          'last_move_time.is.null',
        );
      }
    }
    final List<Map<String, dynamic>> rows;
    try {
      rows = await query
          .order('last_move_time', ascending: false)
          .order('id', ascending: true)
          .limit(pageSize)
          // The pane has its own Retry; do not repeat behind the loader.
          .retry(enabled: false)
          .timeout(kReportsRequestTimeout);
    } on PostgrestException catch (error) {
      // A backend without the classification column (42703) or, from older
      // builds' point of view, without the function has no type filters.
      if (gameType != null &&
          (error.code == 'PGRST202' ||
              error.code == '42883' ||
              error.code == '42703')) {
        throw const ReportGameTypesUnavailable();
      }
      rethrow;
    }
    return mapReportRows(rows, gameType: gameType, pageSize: pageSize);
  }
}

/// Statuses a game ends on. Anything else may still be moving.
const Set<String> kReportFinalStatuses = {'1-0', '0-1', '1/2-1/2'};

/// Turns one page of raw `games` rows into cards, the cursor and story plies.
/// All parsing (PGN, classification, clocks) happens here, once per page,
/// never in a build method.
ReportsPage mapReportRows(
  List<Map<String, dynamic>> rows, {
  required ReportGameType? gameType,
  required int pageSize,
}) {
  final finished = <GamesTourModel>[];
  final storyPlies = <String, int>{};
  for (final raw in rows) {
    try {
      if (!kReportFinalStatuses.contains(raw['status']) ||
          !hasSavedGameReport(raw['pgn']) ||
          (gameType != null &&
              !reportClassificationBinds(
                raw['report_game_classification'],
                gameType,
                pgn: raw['pgn'],
                status: raw['status'],
              ))) {
        continue;
      }
      final game = GamesTourModel.fromGame(
        Games.fromJson(Map<String, dynamic>.from(raw)),
      );
      if (!game.gameStatus.isFinished) continue;
      // Topic presentation only: a mutual time scramble is not a Missed
      // Chance. A later useful miss can replace an excluded first one.
      final miss =
          gameType == ReportGameType.missedChance
              ? missedChanceTopicSelection(
                raw['report_game_classification'],
                game.pgn!,
                timeControlText: game.timeControlText,
              )
              : null;
      if (miss != null && !miss.include) continue;
      finished.add(game);
      final ply =
          gameType == ReportGameType.missedChance
              ? miss!.ply
              : gameType == null
              ? null
              : reportStoryPly(raw['report_game_classification'], gameType);
      if (ply != null) storyPlies[game.gameId] = ply;
    } catch (e) {
      // A row the card model cannot read is skipped, as on the phone.
      debugPrint('[Reports] skipped unreadable report row: $e');
    }
  }
  return ReportsPage(
    items: List.unmodifiable(finished),
    storyPlies: Map.unmodifiable(storyPlies),
    nextCursor:
        rows.length < pageSize
            ? null
            : (
              lastMoveTime: rows.last['last_move_time'] as String?,
              gameId: rows.last['id'] as String,
            ),
  );
}

/// What `report_games_by_type` checked on the server: the classification is
/// tagged [type], and its stored result and PGN hash are still this game's.
/// A classification left behind by an edited result or PGN never lists.
bool reportClassificationBinds(
  Object? classification,
  ReportGameType type, {
  required Object? pgn,
  required Object? status,
}) {
  if (classification is! Map || pgn is! String || status is! String) {
    return false;
  }
  final tags = classification['tags'];
  return tags is List &&
      tags.contains(type.key) &&
      classification['result'] == status &&
      classification['pgnHash'] == md5.convert(utf8.encode(pgn)).toString();
}

/// The first ply of [type]'s evidence in a stored report classification.
/// Bound to the game's exact PGN and result, so it indexes its own mainline.
int? reportStoryPly(Object? classification, ReportGameType type) {
  if (classification is! Map) return null;
  final evidence = classification['evidence'];
  if (evidence is! List) return null;
  for (final item in evidence) {
    if (item is Map && item['type'] == type.key) {
      final ply = item['fromPly'];
      return ply is int && ply > 0 ? ply : null;
    }
  }
  return null;
}

/// The phone's `_analyzedGameColumns`, minus `lichess_id` (no desktop model
/// field reads it).
const String _reportGameColumns = '''
          id,
          pgn,
          round_id,
          round_slug,
          tour_id,
          tour_slug,
          name,
          fen,
          players,
          last_move,
          think_time,
          status,
          search,
          player_white,
          player_black,
          date_start,
          time_start,
          board_nr,
          last_move_time,
          game_day,
          last_clock_white,
          last_clock_black,
          eco,
          opening_name,
          tours!games_tour_id_fkey(
            name,
            avg_elo,
            tc:info->>tc,
            fide_tc:info->>fideTC,
            fide_tc_legacy:info->>fideTc,
            section_name:name,
            group_broadcasts!tours_group_broadcast_id_fkey(name, time_control)
          )
        ''';
