import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:chessever/desktop/reports/missed_chance_topic.dart';
import 'package:chessever/desktop/reports/report_game_type.dart';
import 'package:chessever/desktop/reports/reports_query.dart';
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
    this.storyTypes = const {},
    this.legacyFallback = false,
  });

  final List<GamesTourModel> items;
  final ReportsCursor? nextCursor;

  /// Where each loaded game's story starts (one-based ply), by game id.
  /// Length types carry no evidence, and All carries none.
  final Map<String, int> storyPlies;

  /// Which selected report type each loaded game's story tells, by game id.
  final Map<String, ReportGameType> storyTypes;

  /// The backend has no search RPC yet; this page came from the legacy read
  /// and only All, one type and one UTC day work.
  final bool legacyFallback;
}

/// Rows read per page.
const int kReportsPageSize = 30;

/// A stalled request is bounded; the pane offers Retry.
const Duration kReportsRequestTimeout = Duration(seconds: 10);

/// The backend has no `search_report_games` RPC (or it is switched off).
class ReportSearchUnavailable implements Exception {
  const ReportSearchUnavailable();
}

/// A request was superseded or the pane went away.
class ReportRequestCancelled implements Exception {
  const ReportRequestCancelled();
}

/// The server refused the search or timed out.
class ReportsRequestException implements Exception {
  const ReportsRequestException(this.message, {this.retryable = true});
  final String message;

  /// False when the same request would fail the same way (the server
  /// rejected its parameters): the pane offers no Retry then.
  final bool retryable;

  @override
  String toString() => 'ReportsRequestException: $message';
}

/// One in-flight page request that can be aborted.
class ReportsPageRequest {
  ReportsPageRequest({required this.future, required void Function() cancel})
    : _cancel = cancel;

  final Future<ReportsPage> future;
  final void Function() _cancel;

  void cancel() => _cancel();
}

final reportsRepositoryProvider = Provider<ReportsRepository>(
  (ref) => ReportsRepository(client: () => Supabase.instance.client),
);

/// How long a missing RPC is trusted before a new list asks again: the
/// contract's off switch (§9) is temporary.
const Duration kReportsSearchReprobeAfter = Duration(seconds: 60);

/// Saved ChessEver reports, newest first, through the shared
/// `search_report_games` RPC (Trello #1535 contract). A backend without the
/// RPC falls back to the legacy `games` read for All, one type and one UTC
/// day; every other query asks the user to clear its search and filters.
class ReportsRepository {
  ReportsRepository({required this.client, DateTime Function()? now})
    : _now = now ?? DateTime.now;

  final SupabaseClient Function() client;
  final DateTime Function() _now;

  DateTime? _searchUnavailableSince;

  /// True while this repository treats the RPC as missing.
  bool get searchUnavailable => _searchUnavailableSince != null;

  /// A list's first page asks the RPC again once the last miss is older
  /// than [kReportsSearchReprobeAfter]; its later pages stay on the path
  /// the list began on, so one list never mixes the two reads.
  bool _tryRpc(ReportsCursor? after) {
    final since = _searchUnavailableSince;
    if (since == null) return true;
    if (after != null) return false;
    return _now().difference(since) >= kReportsSearchReprobeAfter;
  }

  /// Starts one page request. Cancel it to abort the HTTP call when typing
  /// or a filter supersedes it.
  ReportsPageRequest requestPage({
    required ReportsQuery query,
    int pageSize = kReportsPageSize,
    ReportsCursor? after,
  }) {
    final cancel = _RequestCancel();
    final future = _fetchPage(
      query: query,
      pageSize: pageSize,
      after: after,
      cancel: cancel,
    );
    return ReportsPageRequest(future: future, cancel: cancel.cancel);
  }

  /// Convenience wrapper that awaits [requestPage].
  Future<ReportsPage> fetchPage({
    required ReportsQuery query,
    int pageSize = kReportsPageSize,
    ReportsCursor? after,
  }) => requestPage(query: query, pageSize: pageSize, after: after).future;

  Future<ReportsPage> _fetchPage({
    required ReportsQuery query,
    required int pageSize,
    required ReportsCursor? after,
    required _RequestCancel cancel,
  }) async {
    if (pageSize <= 0) return const ReportsPage(items: []);
    if (_tryRpc(after)) {
      try {
        final page = await _fetchRpcPage(
          query: query,
          pageSize: pageSize,
          after: after,
          cancel: cancel,
        );
        _searchUnavailableSince = null;
        return page;
      } on ReportSearchUnavailable {
        _searchUnavailableSince = _now();
        if (!legacySupportsQuery(query)) rethrow;
      }
    } else if (!legacySupportsQuery(query)) {
      throw const ReportSearchUnavailable();
    }
    return _fetchLegacyPage(query: query, pageSize: pageSize, after: after);
  }

  Future<ReportsPage> _fetchRpcPage({
    required ReportsQuery query,
    required int pageSize,
    required ReportsCursor? after,
    required _RequestCancel cancel,
  }) async {
    final supabase = client();
    final columns = _reportColumns(withClassification: query.types.isNotEmpty);
    final params = reportSearchRpcParams(query, after: after, limit: pageSize);
    final List<dynamic> decoded;
    try {
      final pending = supabase
          .rpc('search_report_games', params: params)
          .select(columns)
          // Never send `order=`: the function returns contract order and a
          // PostgREST re-sort would break the keyset cursor.
          .retry(enabled: false, requestTimeout: kReportsRequestTimeout)
          .abortSignal(cancel.signal);
      decoded = await Future.any<List<dynamic>>([
        pending,
        cancel.signal.then<List<dynamic>>(
          (_) => throw const ReportRequestCancelled(),
        ),
      ]);
    } on RequestAbortedException {
      throw const ReportRequestCancelled();
    } on TimeoutException {
      throw const ReportsRequestException(
        'Search took too long. Narrow the filters and try again.',
      );
    } on PostgrestException catch (error) {
      final code = error.code;
      final message = error.message;
      if (code == 'PGRST202' ||
          (code == '42883' && message.contains('search_report_games'))) {
        throw const ReportSearchUnavailable();
      }
      if (code == '57014' || message.contains('statement timeout')) {
        throw const ReportsRequestException(
          'Search took too long. Narrow the filters and try again.',
        );
      }
      if (code == '22023') {
        // The server refused the parameters (contract §2.3): the same
        // request fails the same way, so there is nothing to retry.
        throw const ReportsRequestException(
          "This search can't be run. Shorten it or change the filters.",
          retryable: false,
        );
      }
      throw const ReportsRequestException("Couldn't load reports");
    } catch (_) {
      if (cancel.cancelled) throw const ReportRequestCancelled();
      throw const ReportsRequestException(
        "Couldn't load reports. Check your connection and try again.",
      );
    }
    if (cancel.cancelled) throw const ReportRequestCancelled();
    final rows = <Map<String, dynamic>>[
      for (final row in decoded)
        if (row is Map) Map<String, dynamic>.from(row),
    ];
    return mapReportRows(rows, types: query.types, pageSize: pageSize);
  }

  /// The pre-RPC read, kept for a backend without `search_report_games`:
  /// All, one type and one UTC day, today's semantics.
  Future<ReportsPage> _fetchLegacyPage({
    required ReportsQuery query,
    required int pageSize,
    required ReportsCursor? after,
  }) async {
    final gameType =
        query.types.length == 1
            ? ReportGameType.fromKey(query.types.single)
            : null;
    var builder = client()
        .from('games')
        .select(_reportColumns(withClassification: gameType != null))
        .inFilter('status', kLegacyReportFinalStatuses.toList(growable: false))
        .like('pgn', r'%[\%eval %')
        .or(r'pgn.like.%$24%,pgn.ilike.%chessever_annotation%')
        // A Combined section's copies of its real sections' games.
        .eq('is_mirror', false);
    if (gameType != null) {
      builder = builder.contains('report_game_classification', {
        'tags': [gameType.key],
      });
    }
    final day = query.dateFrom;
    if (day != null) {
      final since = DateTime.utc(day.year, day.month, day.day);
      final until = DateTime.utc(day.year, day.month, day.day + 1);
      builder = builder
          .gte('last_move_time', since.toUtc().toIso8601String())
          .lt('last_move_time', until.toUtc().toIso8601String());
    }
    if (after != null) {
      final time = after.lastMoveTime;
      if (time == null) {
        builder = builder
            .isFilter('last_move_time', null)
            .gt('id', after.gameId);
      } else {
        final timestamp = jsonEncode(time);
        final id = jsonEncode(after.gameId);
        builder = builder.or(
          'last_move_time.lt.$timestamp,'
          'and(last_move_time.eq.$timestamp,id.gt.$id),'
          'last_move_time.is.null',
        );
      }
    }
    final List<Map<String, dynamic>> rows;
    try {
      rows = await builder
          .order('last_move_time', ascending: false)
          .order('id', ascending: true)
          .limit(pageSize)
          .retry(enabled: false)
          .timeout(kReportsRequestTimeout);
    } on PostgrestException catch (error) {
      if (gameType != null &&
          (error.code == 'PGRST202' ||
              error.code == '42883' ||
              error.code == '42703')) {
        throw const ReportGameTypesUnavailable();
      }
      rethrow;
    }
    return mapReportRows(
      rows,
      types: query.types,
      pageSize: pageSize,
      verifyClassification: gameType != null,
      legacyFallback: true,
    );
  }
}

/// Aborts the HTTP request of one page read.
class _RequestCancel {
  final Completer<void> _abort = Completer<void>();
  bool cancelled = false;

  Future<void> get signal => _abort.future;

  void cancel() {
    if (cancelled) return;
    cancelled = true;
    if (!_abort.isCompleted) _abort.complete();
  }
}

/// Statuses the legacy read uses. The RPC also returns the legacy draw
/// spellings (`½-½`, `1/2`) and does the status check on the server.
const Set<String> kLegacyReportFinalStatuses = {'1-0', '0-1', '1/2-1/2'};

/// Kept for older callers/tests; the legacy read's status set.
const Set<String> kReportFinalStatuses = kLegacyReportFinalStatuses;

/// Whether the legacy `games` read can answer [query]: All, one type and
/// one UTC day, with no search or other filter.
bool legacySupportsQuery(ReportsQuery query) {
  if (query.q.isNotEmpty ||
      query.fideId != null ||
      query.color != null ||
      query.results.isNotEmpty ||
      query.playerResults.isNotEmpty ||
      query.timeControls.isNotEmpty ||
      query.eco.isNotEmpty ||
      query.ratingMin != null ||
      query.ratingMax != null ||
      query.feds.isNotEmpty ||
      query.titles.isNotEmpty ||
      query.tourIds.isNotEmpty) {
    return false;
  }
  if (query.types.length > 1) return false;
  final from = query.dateFrom;
  final to = query.dateTo;
  if (from == null && to == null) return true;
  if (from == null || to == null) return false;
  return from == to;
}

/// The RPC body for [query], omitting off filters and defaults.
Map<String, dynamic> reportSearchRpcParams(
  ReportsQuery query, {
  ReportsCursor? after,
  int limit = kReportsPageSize,
}) {
  final params = <String, dynamic>{'p_limit': limit};
  if (query.q.isNotEmpty) params['p_query'] = query.q;
  if (query.types.isNotEmpty) params['p_types'] = query.types;
  if (query.fideId != null) params['p_fide_id'] = query.fideId;
  if (query.fideId != null && query.color != null) {
    params['p_color'] = query.color;
  }
  if (query.results.isNotEmpty) params['p_results'] = query.results;
  if (query.fideId != null && query.playerResults.isNotEmpty) {
    params['p_player_results'] = query.playerResults;
  }
  if (query.timeControls.isNotEmpty) {
    params['p_time_controls'] = query.timeControls;
  }
  if (query.eco.isNotEmpty) {
    params['p_eco'] = reportEcoTokens(query.eco);
  }
  if (query.ratingMin != null) params['p_rating_min'] = query.ratingMin;
  if (query.ratingMax != null) params['p_rating_max'] = query.ratingMax;
  if (query.ratingBasis == 'max') params['p_rating_basis'] = 'max';
  if (query.feds.isNotEmpty) params['p_feds'] = query.feds;
  if (query.titles.isNotEmpty) params['p_titles'] = query.titles;
  if (query.tourIds.isNotEmpty) params['p_tour_ids'] = query.tourIds;
  if (query.dateFrom != null) {
    params['p_date_from'] = _dayParam(query.dateFrom!);
  }
  if (query.dateTo != null) params['p_date_to'] = _dayParam(query.dateTo!);
  if (after != null) {
    if (after.lastMoveTime != null) {
      // The raw JSON timestamp, untouched: it keeps microseconds.
      params['p_after_time'] = after.lastMoveTime;
    }
    params['p_after_id'] = after.gameId;
  }
  return params;
}

String _dayParam(DateTime day) {
  final utc = day.toUtc();
  return '${utc.year.toString().padLeft(4, '0')}-'
      '${utc.month.toString().padLeft(2, '0')}-'
      '${utc.day.toString().padLeft(2, '0')}';
}

final RegExp _plainDay = RegExp(r'^\d{4}-\d{2}-\d{2}$');

/// [raw] with `game_day` and `date_start` read as UTC days (contract §6):
/// `DateTime.parse` reads a bare date as local midnight, which east of UTC
/// files an undated report under the day before the one the server lists
/// it under.
Map<String, dynamic> reportRowWithUtcDays(Map<String, dynamic> raw) {
  final row = Map<String, dynamic>.from(raw);
  for (final key in const ['game_day', 'date_start']) {
    final value = row[key];
    if (value is String && _plainDay.hasMatch(value.trim())) {
      row[key] = '${value.trim()}T00:00:00Z';
    }
  }
  return row;
}

/// Turns one page of raw `games` rows into cards, the cursor and story plies.
/// All parsing (PGN, classification, clocks) happens here, once per page,
/// never in a build method.
///
/// The server already checked eligibility and classification binding, so the
/// device only keeps the saved-report assertion and the Missed Chance
/// time-scramble presentation rule.
ReportsPage mapReportRows(
  List<Map<String, dynamic>> rows, {
  required List<String> types,
  required int pageSize,
  bool verifyClassification = false,
  bool legacyFallback = false,
}) {
  final finished = <GamesTourModel>[];
  final storyPlies = <String, int>{};
  final storyTypes = <String, ReportGameType>{};
  final selected = [
    for (final key in kReportTypeKeys)
      if (types.contains(key)) ReportGameType.fromKey(key)!,
  ];
  for (final raw in rows) {
    try {
      final pgn = raw['pgn'];
      if (!hasSavedGameReport(pgn)) continue;
      final classification = raw['report_game_classification'];
      var boundTypes = selected;
      if (verifyClassification && selected.isNotEmpty) {
        boundTypes = [
          for (final type in selected)
            if (reportClassificationBinds(
              classification,
              type,
              pgn: pgn,
              status: raw['status'],
            ))
              type,
        ];
        if (boundTypes.isEmpty) continue;
      }
      final game = GamesTourModel.fromGame(
        Games.fromJson(reportRowWithUtcDays(raw)),
      );
      if (!game.gameStatus.isFinished) continue;
      if (selected.isNotEmpty) {
        final tags = _classificationTags(classification);
        ReportGameType? storyType;
        int? ply;
        for (final type in selected) {
          if (!boundTypes.contains(type) || !tags.contains(type.key)) continue;
          if (type == ReportGameType.missedChance) {
            // Topic presentation only: a mutual time scramble is not a Missed
            // Chance. A later useful miss can replace an excluded first one.
            final miss = missedChanceTopicSelection(
              classification,
              pgn as String,
              timeControlText: game.timeControlText,
            );
            if (!miss.include) continue;
            storyType = type;
            ply = miss.ply;
            break;
          }
          storyType = type;
          ply = reportStoryPly(classification, type);
          break;
        }
        // Every selected type the game carries was an excluded Missed Chance.
        if (storyType == null) continue;
        storyTypes[game.gameId] = storyType;
        if (ply != null && ply > 0) storyPlies[game.gameId] = ply;
      }
      finished.add(game);
    } catch (e) {
      // A row the card model cannot read is skipped, as on the phone.
      debugPrint('[Reports] skipped unreadable report row: $e');
    }
  }
  return ReportsPage(
    items: List.unmodifiable(finished),
    storyPlies: Map.unmodifiable(storyPlies),
    storyTypes: Map.unmodifiable(storyTypes),
    legacyFallback: legacyFallback,
    nextCursor:
        rows.length < pageSize
            ? null
            : (
              lastMoveTime: rows.last['last_move_time'] as String?,
              gameId: rows.last['id'] as String,
            ),
  );
}

Set<String> _classificationTags(Object? classification) {
  if (classification is! Map) return const {};
  final tags = classification['tags'];
  if (tags is! List) return const {};
  return {
    for (final tag in tags)
      if (tag is String) tag,
  };
}

/// What `report_games_by_type` checked on the server: the classification is
/// tagged [type], and its stored result and PGN hash are still this game's.
/// Used only by the legacy fallback read; the RPC does this on the server.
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

String _reportColumns({required bool withClassification}) =>
    withClassification
        ? '$_reportGameColumns, report_game_classification'
        : _reportGameColumns;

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
