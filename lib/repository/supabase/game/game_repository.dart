// repositories/game_repository.dart

import 'package:chessever/screens/tour_detail/bracket/utils/knockout_round_name.dart';
import 'package:chessever/desktop/repertoire/repertoire_match.dart';
import 'package:chessever/repository/supabase/game/games.dart';
import 'package:chessever/repository/supabase/base_repository.dart';
import 'package:chessever/utils/event_liveness.dart';
import 'package:chessever/widgets/game_filter/game_filter_model.dart';
import 'package:supabase_flutter/supabase_flutter.dart'
    show PostgrestException, SupabaseClient;
import 'package:flutter/foundation.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

final gameRepositoryProvider = Provider<GameRepository>((ref) {
  return GameRepository();
});

/// Chess title prefixes that may appear before player names
const _chessTitlePrefixes = [
  'GM ',
  'IM ',
  'FM ',
  'CM ',
  'NM ',
  'WGM ',
  'WIM ',
  'WFM ',
  'WCM ',
  'WNM ',
];

/// Strips chess title prefix from a player name if present.
/// e.g., "GM Nakamura, Hikaru" -> "Nakamura, Hikaru"
String _stripTitlePrefix(String playerName) {
  final trimmed = playerName.trim();
  for (final prefix in _chessTitlePrefixes) {
    if (trimmed.startsWith(prefix)) {
      return trimmed.substring(prefix.length).trim();
    }
  }
  return trimmed;
}

int? _parseRpcInt(Object? value) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  if (value is String) return int.tryParse(value);
  return null;
}

@visibleForTesting
List<String> parseStrictLiveGroupBroadcastIds(Object? response) {
  if (response is! List) return const <String>[];

  final ids = <String>{};
  for (final row in response) {
    if (row is! Map) continue;
    final id = row['group_broadcast_id'];
    if (id is String && id.isNotEmpty) {
      ids.add(id);
    }
  }
  return ids.toList(growable: false);
}

DateTime? _tryParseRepositoryDateTime(Object? value) {
  if (value is DateTime) return value;
  if (value is String && value.trim().isNotEmpty) {
    return DateTime.tryParse(value.trim());
  }
  return null;
}

/// `games.is_mirror`: true on every game of a "mirror" tour, such as a
/// "Combined" section that republishes the real sections' boards as new rows.
/// Cross-event lists (player history, favorites, countrymen, search, feed,
/// smart events, date lists) filter it to false so a game never shows twice.
/// Tour-, round- and id-scoped reads keep mirrors: a mirror tour still opens
/// with its own rounds and games.
const String kGameIsMirrorColumn = 'is_mirror';

/// A game's own columns, without its round and its event.
const String _gameRowSelectColumns = '''
          id,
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
          lichess_id,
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
          opening_name
        ''';

/// What a game shows of its event.
const String _gameTourSelectColumns = '''
            name,
            avg_elo,
            tc:info->>tc,
            fide_tc:info->>fideTC,
            fide_tc_legacy:info->>fideTc,
            section_name:name,
            group_broadcasts!tours_group_broadcast_id_fkey(
              name,
              max_avg_elo,
              time_control
            )
          ''';

/// A game with its round and event nested into every row. For lists that mix
/// events; one event's whole catalog reads both once (`_getTourGameRows`).
const String _gameSummarySelectColumns = '''
          $_gameRowSelectColumns,
          round_schedule:rounds!games_round_id_fkey(name,starts_at),
          tours!games_tour_id_fkey($_gameTourSelectColumns)
        ''';

/// [_gameSummarySelectColumns] with what says whether the event is played
/// online ([Games.playedOnline]).
const String _headToHeadSelectColumns = '''
          $_gameRowSelectColumns,
          round_schedule:rounds!games_round_id_fkey(name,starts_at),
          tours!games_tour_id_fkey($_gameTourSelectColumns,location:info->>location)
        ''';

/// What the refresh of a loaded event compares (`GamesTourNotifier`).
/// Positions, players and clocks arrive per visible board instead.
const String _gameUpdateSelectColumns =
    'id,round_id,round_slug,tour_id,tour_slug,name,search,board_nr,'
    'date_start,status,last_move_time';

/// Who played whom and how it ended, for `GameRepository.getEventResults`.
const String _gameResultSelectColumns =
    'id,round_id,round_slug,tour_id,tour_slug,status,last_move,players';

const String _gameListSelectColumns = '''
          $_gameSummarySelectColumns,
          pgn
        ''';

/// Board-rail rows intentionally omit PGN and search. The focused game owns
/// PGN hydration, while the rail keeps the two scalar clock columns needed to
/// render every game's trusted recorded times.
const String _eventRailGameSelectColumns = '''
          id,
          round_id,
          round_slug,
          tour_id,
          tour_slug,
          name,
          fen,
          players,
          last_move,
          status,
          date_start,
          round_schedule:rounds!games_round_id_fkey(name,starts_at),
          board_nr,
          last_move_time,
          last_clock_white,
          last_clock_black,
          game_day,
          eco,
          opening_name
        ''';

/// One game as [GameRepository.getGamesForUnplayedCheck] reads it.
typedef UnplayedCheckRow =
    ({String id, String? status, String? fen, String? lastMove, String? pgn});

@visibleForTesting
const String unplayedCheckSelectColumns = 'id,status,fen,last_move,pgn';

/// Ids per `in` filter of that read: eight-letter ids, well inside URL limits.
const int kUnplayedCheckInFilterChunkSize = 150;

/// The row a board opens with: every game column, and what its section says
/// about its rating list beside the clock text.
const String _gameWithPgnSelectColumns =
    '*,tours!games_tour_id_fkey('
    'tc:info->>tc,'
    'fide_tc:info->>fideTC,'
    'fide_tc_legacy:info->>fideTc,'
    'section_name:name)';

@visibleForTesting
String get eventRailGameSelectColumnsForTesting => _eventRailGameSelectColumns;

/// Every select that embeds `tours`, for the test that each one asks for the
/// section's FIDE label and name beside its clock.
@visibleForTesting
Map<String, String> get tourEmbeddingGameSelectsForTesting => {
  'summary': _gameSummarySelectColumns,
  'list': _gameListSelectColumns,
  'smartEventDay': _smartEventDaySelectColumns,
  'gameWithPgn': _gameWithPgnSelectColumns,
};

@visibleForTesting
const List<String> eventRailTourOrderColumnsForTesting = <String>[
  'round_id',
  'board_nr',
  'id',
];

@visibleForTesting
const List<String> eventRailRoundOrderColumnsForTesting = <String>[
  'board_nr',
  'id',
];

@visibleForTesting
String get countrymenDaySelectColumnsForTesting => _gameSummarySelectColumns;

@visibleForTesting
({int from, int to}) eventRailPageRangeForTesting({
  required int limit,
  required int offset,
}) {
  if (limit <= 0) throw ArgumentError.value(limit, 'limit');
  if (offset < 0) throw ArgumentError.value(offset, 'offset');
  return (from: offset, to: offset + limit - 1);
}

const List<String> _classicalTimeControlValues = [
  'standard',
  'classical',
  'Standard',
  'Classical',
];

@immutable
class EventRailRoundMetadata {
  const EventRailRoundMetadata({
    required this.id,
    required this.name,
    required this.startsAt,
    required this.createdAt,
  });

  final String id;
  final String name;

  /// Scheduled start. A round is treated as started once this is in the past;
  /// `rounds` carries no live/ongoing flag, so live status is derived from game
  /// rows and the live-round signal rather than from this catalog.
  final DateTime? startsAt;
  final DateTime? createdAt;
}

/// PostgREST answers at most 1000 rows per request whatever `limit` asks for,
/// so a day wider than this is read in successive ranges. A single `.limit()`
/// here would silently hand back a partial day.
const int _currentSmartGamesPageSize = 1000;

/// Runaway guard on one day's read, far above any real broadcast day. A day
/// that reaches it is logged rather than passed off as complete.
const int _currentSmartGamesDayReadCap = 8000;

const Duration _currentSmartLiveMaxAge = Duration(hours: 8);

/// PostgREST `in` lists this long stay inside typical URL limits.
const int _smartEventInFilterChunkSize = 40;

/// Status values the Live chip (and the live-game clock predicates) count as
/// still running. Completed must exclude these: `.neq('status', '*')` alone
/// lets `ongoing` / `live` through as finished games.
const List<String> smartEventLiveGameStatuses = ['*', 'ongoing', 'live'];

bool smartEventGameStatusIsLive(String? status) {
  final value = status?.trim().toLowerCase();
  return value == '*' || value == 'ongoing' || value == 'live';
}

/// One player pair inside one source round: FIDE ids when both players have
/// one, else the names as written (the `get_for_you_top_games` pair rule).
typedef ForYouRoundPair =
    ({
      String roundId,
      int whiteFideId,
      int blackFideId,
      String whiteName,
      String blackName,
    });

/// A lean game row of [GameRepository.getForYouRoundPairGames].
typedef ForYouPairGameRef =
    ({
      String id,
      String roundId,
      List<int> fideIds,
      String whiteName,
      String blackName,
    });

@visibleForTesting
bool smartEventGameStatusIsCompleted(String? status) {
  if (status == null || status.trim().isEmpty) return false;
  return !smartEventGameStatusIsLive(status);
}

/// List projection for one criteria-driven smart-event day. PGN is omitted so
/// first paint is not waiting on megabytes of movetext; the board hydrates it
/// on open. Broadcast identity travels with the row so the event grouping does
/// not need a second round-trip. The `group_broadcasts` embed is a plain left
/// embed: an inner join on it is the 23s statement-timeout plan.
const String _smartEventDaySelectColumns = '''
          id,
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
            group_broadcasts!tours_group_broadcast_id_fkey(
              id,
              name,
              max_avg_elo,
              time_control,
              date_start,
              date_end
            )
          )
        ''';

/// Exact ECO equality / `IN` so PostgreSQL can use the ordinary B-tree index
/// for single codes, whole families and irregular inclusive ranges alike.
@visibleForTesting
dynamic applyEcoFilterToSupabaseQuery(dynamic query, GameEcoFilter eco) {
  if (eco.isAll) return query;
  final codes = eco.exactEcoCodes;
  if (codes.length == 1) {
    return query.eq('eco', codes.single);
  }
  return query.inFilter('eco', codes);
}

/// Status values that map to GameResultFilter.draw on the games table. The
/// table is denormalized and historic rows use any of these three encodings.
const List<String> _smartEventDrawStatusValues = ['1/2', '1/2-1/2', '½-½'];

DateTime _smartEventTodayUtc([DateTime? now]) {
  final nowUtc = (now ?? DateTime.now()).toUtc();
  return DateTime.utc(nowUtc.year, nowUtc.month, nowUtc.day);
}

String _smartEventLiveDayFilter() {
  final todayUtc = _smartEventTodayUtc();
  final nextDayUtc = todayUtc.add(const Duration(days: 1));
  final dateStr = formatSmartEventDay(todayUtc);

  return 'and(last_move_time.gte.${todayUtc.toIso8601String()},last_move_time.lt.${nextDayUtc.toIso8601String()}),'
      'and(last_move_time.is.null,game_day.eq.$dateStr),'
      'and(last_move_time.is.null,game_day.is.null,date_start.eq.$dateStr)';
}

String _smartEventYearLowerBoundFilter(int year) {
  final startUtc = DateTime.utc(year).toIso8601String();
  final dateStr = '$year-01-01';
  return 'game_day.gte.$dateStr,'
      'and(game_day.is.null,last_move_time.gte.$startUtc),'
      'and(game_day.is.null,last_move_time.is.null,date_start.gte.$dateStr)';
}

String _smartEventYearUpperBoundFilter(int year) {
  final nextYearUtc = DateTime.utc(year + 1).toIso8601String();
  final nextYearDateStr = '${year + 1}-01-01';
  return 'game_day.lt.$nextYearDateStr,'
      'and(game_day.is.null,last_move_time.lt.$nextYearUtc),'
      'and(game_day.is.null,last_move_time.is.null,date_start.lt.$nextYearDateStr)';
}

/// Free text is spliced into a PostgREST `or=(...)` expression, where commas,
/// parentheses and quotes are grammar. Strip them rather than let a player
/// name such as `Carlsen, Magnus` open a second filter branch.
@visibleForTesting
String smartEventSearchTerm(String raw) {
  return raw
      .replaceAll(RegExp(r'[,()"\\%*:]'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
}

/// A day's event roster only changes when a broadcast is added or rescheduled,
/// so it is worth holding across the several fetches one scroll session makes.
const Duration _currentSmartEventScopeCacheTtl = Duration(minutes: 5);

/// One whole day of a smart collection.
///
/// Smart collections paginate by day, never inside one: a day is either fully
/// loaded or not loaded at all, so [games] is every in-scope game on [day].
class CurrentSmartEventDayPage {
  const CurrentSmartEventDayPage({
    required this.day,
    required this.games,
    required this.nextDay,
  });

  final DateTime day;
  final List<Games> games;

  /// Next older day that holds in-scope games, or null when [day] is the last.
  final DateTime? nextDay;

  bool get hasMore => nextDay != null;
}

/// `game_day` is a `date` column and is the day key the UI groups on, so it is
/// the pagination cursor. Formats it the way PostgREST compares dates.
String formatSmartEventDay(DateTime day) {
  return '${day.year.toString().padLeft(4, '0')}-'
      '${day.month.toString().padLeft(2, '0')}-'
      '${day.day.toString().padLeft(2, '0')}';
}

/// The day rows of a Repertoire feed, read through `repertoire_games`.
///
/// [_smartEventDaySelectColumns] with every other column the feed's filters
/// and orders name: `is_mirror` and `player_max_rating`, and the rounds the
/// started-round filter reads. Selecting them all is valid whether or not
/// the server builds the RPC result from the selected columns only, and
/// should a server still reject the request, the feed reads by ECO code
/// alone ([repertoireRpcRejected]). Mirrors the phone app's constant.
const String _repertoireDaySelectColumns =
    '$_smartEventDaySelectColumns,\n'
    'is_mirror,\n'
    'player_max_rating,\n'
    'rounds!games_round_id_fkey!inner(starts_at)';

/// The arguments of `repertoire_games` for [match] on the inclusive UTC game
/// days [from]..[to]. Every list always travels, empty when it holds
/// nothing: the request is a POST, so they go as JSON arrays in its body.
/// `p_unindexed_eco_codes` lists, for the games the server has not indexed,
/// the codes of the named lines matched by position.
@visibleForTesting
Map<String, dynamic> repertoireGamesRpcParams(
  RepertoireMatch match, {
  required DateTime from,
  required DateTime to,
}) => {
  'p_position_keys': match.positionKeys,
  'p_eco_codes': match.ecoCodes,
  'p_unindexed_eco_codes': match.unindexedEcoCodes,
  'p_day_from': formatSmartEventDay(from),
  'p_day_to': formatSmartEventDay(to),
};

/// Whether [error], the answer to a Repertoire read through
/// `repertoire_games` or `repertoire_newest_day`, says this server cannot
/// take the request as it is built: it has no such function (`PGRST202`, or
/// `42883` naming one of the two), or it rejects the request's shape
/// (`PGRST100` parse, `PGRST200` relationship, `PGRST203` overload, `42703`
/// column). The feed then reads by ECO code alone. A timeout (`57014`), a
/// network failure and every other error are real ones and propagate.
@visibleForTesting
bool repertoireRpcRejected(PostgrestException error) => switch (error.code) {
  'PGRST202' || 'PGRST100' || 'PGRST200' || 'PGRST203' || '42703' => true,
  '42883' =>
    error.message.contains('repertoire_games') ||
        error.message.contains('repertoire_newest_day'),
  _ => false,
};

/// Cap on newest-`game_day` probes for one countrymen date page. Each probe
/// is a single-row query (~200ms); this is a runaway guard, not a timeout.
const int countrymenDateProbeCap = 60;

/// Newest calendar day from a one-row `game_day` probe, or null.
@visibleForTesting
DateTime? parseCountryGameDay(Object? response) {
  if (response is! List || response.isEmpty) return null;
  final first = response.first;
  if (first is! Map) return null;
  final raw = first['game_day']?.toString().trim();
  if (raw == null || raw.isEmpty) return null;
  final parsed = DateTime.tryParse(raw);
  if (parsed == null) return null;
  return DateTime(parsed.year, parsed.month, parsed.day);
}

DateTime _countrymenCalendarDay(DateTime day) =>
    DateTime(day.year, day.month, day.day);

/// Newest-first days from a LIMIT-1 "next older `game_day`" probe.
///
/// `get_distinct_dates_for_country` does `DISTINCT COALESCE(game_day, …)`
/// over a federation's full history and is cancelled by the ~3s PostgREST
/// statement timeout (USA / IND / TUR all fail). Walking one newest day at
/// a time uses the `game_day` index and stays around 200ms per probe.
@visibleForTesting
Future<List<DateTime>> walkNewestCountryDays({
  required int limit,
  int skip = 0,
  DateTime? before,
  required Future<DateTime?> Function(DateTime? before) probe,
  int maxProbes = countrymenDateProbeCap,
}) async {
  if (limit <= 0) return const <DateTime>[];
  final dates = <DateTime>[];
  var cursor = before == null ? null : _countrymenCalendarDay(before);
  var skipped = 0;
  for (var i = 0; i < maxProbes && dates.length < limit; i++) {
    final day = await probe(cursor);
    if (day == null) break;
    final normalized = _countrymenCalendarDay(day);
    if (cursor != null && !normalized.isBefore(cursor)) {
      break;
    }
    cursor = normalized;
    if (skipped < skip) {
      skipped++;
      continue;
    }
    dates.add(normalized);
  }
  return dates;
}

class _CurrentSmartEventScopeCache {
  const _CurrentSmartEventScopeCache({
    required this.tourIds,
    required this.expiresAt,
  });

  final List<String> tourIds;
  final DateTime expiresAt;
}

int gameStructuredAverageRating(Games game) {
  final players = game.players;
  if (players == null || players.length < 2) return 0;

  final whiteElo = players.first.rating;
  final blackElo = players[1].rating;
  if (whiteElo <= 0 || blackElo <= 0) return 0;
  return (whiteElo + blackElo) ~/ 2;
}

/// Whether the backend has published an authoritative move for [game].
///
/// Clocks, schedule state, FEN hydration, and timestamps are deliberately not
/// accepted here: Smart GM games stay hidden until `games.last_move` carries
/// the first actual move.
bool gameHasAuthoritativeMove(Games game) =>
    game.lastMove?.trim().isNotEmpty ?? false;

/// Reads a complete deterministic result through PostgREST-sized keyset pages.
///
/// A full page cannot prove that it was the final page, so exact multiples
/// intentionally issue one empty terminator request. Explicit paginated callers
/// of [GameRepository.getGamesByTourId] bypass this helper and retain their
/// existing single-page contract. [idOf] must return the immutable unique key
/// used by the server-side `ORDER BY` and continuation predicate.
@visibleForTesting
Future<List<T>> loadAllTournamentGamePages<T>({
  required Future<List<T>> Function(int limit, String? afterId) fetchPage,
  required String Function(T value) idOf,
  int pageSize = 1000,
}) async {
  assert(pageSize > 0);
  final values = <T>[];
  final seenIds = <String>{};
  final seenCursors = <String>{};
  String? afterId;
  while (true) {
    final page = await fetchPage(pageSize, afterId);
    if (page.isEmpty) return values;

    final nextCursor = idOf(page.last);
    if (nextCursor.isEmpty ||
        nextCursor == afterId ||
        !seenCursors.add(nextCursor)) {
      throw StateError('Tournament game page cursor did not advance');
    }
    for (final value in page) {
      if (seenIds.add(idOf(value))) values.add(value);
    }
    if (page.length < pageSize) return values;
    afterId = nextCursor;
  }
}

/// Rows per read of an event's whole catalog. Under load 1,000 took a third
/// of the three seconds the database gives a visitor.
const int _tourGamesPageSize = 500;

/// The event of a page of games, read once instead of nested into each row.
class _TourOfGames {
  _TourOfGames(this._supabase, this.id);

  final SupabaseClient _supabase;
  final String id;
  Future<(Map<String, dynamic>?, Map<String, Map<String, dynamic>>)>? _loaded;

  Future<Map<String, Map<String, dynamic>>> _readRounds() async => {
    for (final round in await _supabase
        .from('rounds')
        .select('id,name,starts_at')
        .eq('tour_id', id))
      round['id'] as String: round,
  };

  Future<(Map<String, dynamic>?, Map<String, Map<String, dynamic>>)> load() =>
      _loaded ??= _load();

  Future<(Map<String, dynamic>?, Map<String, Map<String, dynamic>>)>
  _load() async {
    try {
      final rounds = _readRounds()..ignore();
      final tour =
          await _supabase
              .from('tours')
              .select(_gameTourSelectColumns)
              .eq('id', id)
              .maybeSingle();
      return (tour, await rounds);
    } catch (_) {
      _loaded = null; // The next page asks again.
      rethrow;
    }
  }

  /// [rows] as if the event and the round had been nested into them.
  Future<List<Map<String, dynamic>>> addTo(
    List<Map<String, dynamic>> rows,
  ) async {
    var (tour, rounds) = await load();
    // A round can be created between the two reads.
    if (rows.any((row) => !rounds.containsKey(row['round_id']))) {
      rounds = await _readRounds();
      _loaded = Future.value((tour, rounds));
    }
    return [
      for (final row in rows)
        {...row, 'tours': tour, 'round_schedule': rounds[row['round_id']]},
    ];
  }
}

/// For a count: without a limit the server reads every counted row as well,
/// only to throw it away. The number is the same.
const int _countOnly = 1;

class GameRepository extends BaseRepository {
  final Map<String, _CurrentSmartEventScopeCache> _currentSmartEventScopeCache =
      <String, _CurrentSmartEventScopeCache>{};

  List<int> _parseFideIds(List<String> fideIds) {
    return fideIds.map((id) => int.tryParse(id)).whereType<int>().toList();
  }

  int? _parseFideId(String fideId) => int.tryParse(fideId);

  String _normalizeCountryCode(String countryCode) {
    return countryCode.trim().toUpperCase();
  }

  // Fetch games by round ID
  /// Combined hall pages omit PGN; opening a board hydrates it on demand.
  Future<List<Games>> getCombinedRoundGamesPage(
    String tourId,
    String roundId, {
    required int offset,
    required int limit,
  }) async {
    if (offset < 0 || limit < 1 || limit > 1000) {
      throw ArgumentError('Invalid Combined page');
    }
    final rows = await supabase
        .from('games')
        .select(_gameSummarySelectColumns)
        .eq('tour_id', tourId)
        .eq('round_id', roundId)
        .eq('is_mirror', false)
        .order('board_nr', ascending: true, nullsFirst: false)
        .order('id', ascending: true)
        .range(offset, offset + limit - 1);
    return [for (final row in rows) Games.fromJson(row)];
  }

  Future<List<Games>> getGamesByRoundId(String roundId) async {
    return handleApiCall(() async {
      final response = await supabase
          .from('games')
          .select(_gameListSelectColumns)
          .eq('round_id', roundId)
          .order('id', ascending: true);

      final games =
          (response as List).map((json) => Games.fromJson(json)).toList();
      return _deduplicateGames(games);
    });
  }

  // Fetch games by tour ID
  Future<List<Games>> getGamesByTourId(
    String tourId, {
    int? limit,
    int offset = 0,
  }) async {
    return handleApiCall(() async {
      final tour = _TourOfGames(supabase, tourId);
      // Tournament cards render from FEN/player/status metadata. Loading
      // every full PGN here makes large and live events wait on a much
      // larger payload; the selected game is hydrated on demand before
      // the board tab opens.
      Future<List<Games>> fetchPage(
        int pageLimit, {
        int pageOffset = 0,
        String? afterId,
      }) => _getTourGameRows(
        tour,
        offset: pageOffset,
        pageSize: pageLimit,
        afterId: afterId,
      );

      if (limit != null) return fetchPage(limit, pageOffset: offset);
      var isFirstPage = true;
      return loadAllTournamentGamePages<Games>(
        fetchPage: (pageLimit, afterId) {
          final pageOffset = isFirstPage ? offset : 0;
          isFirstPage = false;
          return fetchPage(pageLimit, pageOffset: pageOffset, afterId: afterId);
        },
        idOf: (game) => game.id,
        pageSize: _tourGamesPageSize,
      );
    });
  }

  /// Fetches a tournament's current round before the remaining catalog.
  ///
  /// Large broadcasts can contain thousands of boards. Publishing one whole
  /// round first gives the UI a useful, correctly sortable snapshot while the
  /// older rounds continue loading in the background.
  Future<List<Games>> getTourGamePreviews(
    String tourId, {
    String? priorityRoundId,
    void Function(List<Games>)? onPriorityRound,
    Future<void> Function()? afterPriorityRound,
  }) {
    return handleApiCall(() async {
      const pageSize = _tourGamesPageSize;
      final tour = _TourOfGames(supabase, tourId);
      final games = <Games>[];
      String? loadedRoundId;

      if (priorityRoundId != null && priorityRoundId.isNotEmpty) {
        try {
          var offset = 0;
          while (true) {
            final page = await _getTourGameRows(
              tour,
              offset: offset,
              pageSize: pageSize,
              roundId: priorityRoundId,
            );
            games.addAll(page);
            if (page.length < pageSize) break;
            offset += page.length;
          }
          loadedRoundId = priorityRoundId;
        } catch (_) {
          // Round metadata can race a replaced round. Fall back to the full
          // catalog, but never publish a partially fetched priority round.
          games.clear();
        }

        if (games.isNotEmpty) {
          onPriorityRound?.call(List<Games>.unmodifiable(games));
          await afterPriorityRound?.call();
        }
      }

      var offset = 0;
      while (true) {
        final page = await _getTourGameRows(
          tour,
          offset: offset,
          pageSize: pageSize,
          excludingRoundId: loadedRoundId,
        );
        games.addAll(page);
        if (page.length < pageSize) break;
        offset += page.length;
      }
      return _deduplicateGames(games);
    });
  }

  /// One page of [tour]'s games.
  ///
  /// The round and the event are read once and added here. Nested into every
  /// row they made up most of the read: World Rapid's 1,022 games took over
  /// three seconds, where the database cuts a visitor off.
  Future<List<Games>> _getTourGameRows(
    _TourOfGames tour, {
    required int offset,
    required int pageSize,
    String? roundId,
    String? excludingRoundId,
    String? afterId,
    List<String>? ids,
  }) async {
    var query = supabase
        .from('games')
        .select(_gameRowSelectColumns)
        .eq('tour_id', tour.id);
    if (roundId != null) query = query.eq('round_id', roundId);
    if (excludingRoundId != null) {
      query = query.neq('round_id', excludingRoundId);
    }
    if (afterId != null) query = query.gt('id', afterId);
    if (ids != null) query = query.inFilter('id', ids);
    tour.load().ignore(); // Beside the rows; its error surfaces in addTo.
    final rows = await query
        .order('id', ascending: true)
        .range(offset, offset + pageSize - 1);
    return _decodeGameRows(await tour.addTo(rows));
  }

  /// Games of a loaded event by id, for those its refresh finds new.
  Future<List<Games>> getTourGamesByIds(String tourId, List<String> ids) {
    return handleApiCall(() async {
      final tour = _TourOfGames(supabase, tourId);
      return [
        for (final chunk in _chunks(
          ids.toSet().toList(growable: false),
          kUnplayedCheckInFilterChunkSize,
        ))
          ...await _getTourGameRows(
            tour,
            offset: 0,
            pageSize: chunk.length,
            ids: chunk,
          ),
      ];
    });
  }

  /// Every game of some events, with who played whom and how it ended only: a
  /// list with a few games of an event cannot tell how its players are doing.
  ///
  /// Without the games of [settledRoundIds], which the caller has already.
  ///
  /// The rows carry nothing else and must not replace a loaded game.
  Future<Map<String, List<Games>>> getEventResults(
    Iterable<String> tourIds, {
    Set<String> settledRoundIds = const {},
  }) {
    return handleApiCall(() async {
      final ids = tourIds.toSet().toList(growable: false);
      if (ids.isEmpty) return const {};
      final schedule = <String, Map<String, dynamic>>{
        for (final chunk in _chunks(ids, kUnplayedCheckInFilterChunkSize))
          for (final row in await supabase
              .from('rounds')
              .select('id,starts_at')
              .inFilter('tour_id', chunk))
            row['id'] as String: row,
      };
      // By round, not "the event without these": the database walked its whole
      // games table for that, until it gave up.
      final open = [
        for (final id in schedule.keys)
          if (!settledRoundIds.contains(id)) id,
      ];
      if (settledRoundIds.isNotEmpty && open.isEmpty) {
        return {for (final id in ids) id: const []};
      }
      Future<List<Games>> read(String tourId) =>
          loadAllTournamentGamePages<Games>(
            fetchPage: (limit, afterId) async {
              var query = supabase
                  .from('games')
                  .select(_gameResultSelectColumns)
                  .eq('tour_id', tourId);
              if (settledRoundIds.isNotEmpty) {
                query = query.inFilter('round_id', open);
              }
              if (afterId != null) query = query.gt('id', afterId);
              final rows = await query
                  .order('id', ascending: true)
                  .limit(limit);
              return _decodeGameRows([
                for (final row in rows)
                  {...row, 'round_schedule': schedule[row['round_id']]},
              ]);
            },
            idOf: (game) => game.id,
          );
      return {
        // A big country plays in dozens of events at once.
        for (final chunk in _chunks(ids, 4))
          for (final (index, games)
              in (await Future.wait(chunk.map(read))).indexed)
            chunk[index]: games,
      };
    });
  }

  /// Whether any game of [tourId] came with a chess.com rating. An event from
  /// before they were kept has none, and is not worth reading for them.
  Future<bool> hasOnlineRatings(String tourId) {
    return handleApiCall(() async {
      final rows = await supabase
          .from('games')
          .select('id')
          .eq('tour_id', tourId)
          .or(
            'players->0->>onlineRating.not.is.null,'
            'players->1->>onlineRating.not.is.null',
          )
          .limit(1);
      return rows.isNotEmpty;
    });
  }

  /// The games of [roundIds] that are over, by id: how each ended, and whether
  /// a move was played.
  Future<Map<String, ({String status, bool played})>> getRoundResults(
    Iterable<String> roundIds,
  ) {
    return handleApiCall(
      () async => {
        for (final chunk in _chunks(roundIds.toList(growable: false), 8))
          for (final row in await supabase
              .from('games')
              .select('id,status,last_move')
              .inFilter('round_id', chunk)
              .neq('status', '*'))
            row['id'] as String: (
              status: row['status'] as String,
              played: (row['last_move'] as String? ?? '').isNotEmpty,
            ),
      },
    );
  }

  /// What can change about an event's games besides their moves: results,
  /// rounds, boards and names. Only [roundIds] when given, else every round.
  ///
  /// The rows carry nothing else and must not replace a loaded game.
  Future<List<Games>> getTourGameUpdates(
    String tourId, {
    Iterable<String>? roundIds,
  }) {
    return handleApiCall(() async {
      // A changed time control moves games to another rating list. The whole
      // read brings it along, as every read did before.
      final tour = roundIds == null ? _TourOfGames(supabase, tourId) : null;
      // Continues after the last id: with an offset, a game deleted between two
      // pages would hide another one, and a missing game counts as removed.
      return loadAllTournamentGamePages<Games>(
        fetchPage: (limit, afterId) async {
          var query = supabase
              .from('games')
              .select(_gameUpdateSelectColumns)
              .eq('tour_id', tourId);
          if (roundIds != null) {
            query = query.inFilter(
              'round_id',
              roundIds.toList(growable: false),
            );
          }
          if (afterId != null) query = query.gt('id', afterId);
          final rows = await query.order('id', ascending: true).limit(limit);
          return _decodeGameRows(tour == null ? rows : await tour.addTo(rows));
        },
        idOf: (game) => game.id,
      );
    });
  }

  Future<List<Games>> getEventRailGamesByTourId(
    String tourId, {
    required int limit,
    required int offset,
  }) async {
    final range = eventRailPageRangeForTesting(limit: limit, offset: offset);
    return handleApiCall(() async {
      final response = await supabase
          .from('games')
          .select(_eventRailGameSelectColumns)
          .eq('tour_id', tourId)
          .order('round_id', ascending: true)
          .order('board_nr', ascending: true, nullsFirst: false)
          .order('id', ascending: true)
          .range(range.from, range.to);
      return _decodeGameRows(response as List);
    });
  }

  Future<List<Games>> getEventRailGamesByRoundId(
    String roundId, {
    required int limit,
    required int offset,
  }) async {
    final range = eventRailPageRangeForTesting(limit: limit, offset: offset);
    return handleApiCall(() async {
      final response = await supabase
          .from('games')
          .select(_eventRailGameSelectColumns)
          .eq('round_id', roundId)
          .order('board_nr', ascending: true, nullsFirst: false)
          .order('id', ascending: true)
          .range(range.from, range.to);
      return _decodeGameRows(response as List);
    });
  }

  /// Returns the selected row's zero-based index in the event rail's exact
  /// round ordering (`board_nr ASC NULLS LAST, id ASC`).
  ///
  /// Board numbers are presentation metadata, not ranks: team events can
  /// repeat them, feeds can leave gaps, and some rows have no number. Two
  /// small count queries locate the selected id without downloading or
  /// retaining every preceding game in a large round.
  Future<int> countEventRailGamesBeforeSelectedInRound({
    required String roundId,
    required String selectedGameId,
    required int? selectedBoardNumber,
  }) {
    return handleApiCall(() async {
      final counts =
          selectedBoardNumber == null
              ? await Future.wait<int>(<Future<int>>[
                supabase
                    .from('games')
                    .count()
                    .eq('round_id', roundId)
                    .not('board_nr', 'is', null)
                    .limit(_countOnly),
                supabase
                    .from('games')
                    .count()
                    .eq('round_id', roundId)
                    .isFilter('board_nr', null)
                    .lt('id', selectedGameId)
                    .limit(_countOnly),
              ])
              : await Future.wait<int>(<Future<int>>[
                supabase
                    .from('games')
                    .count()
                    .eq('round_id', roundId)
                    .lt('board_nr', selectedBoardNumber)
                    .limit(_countOnly),
                supabase
                    .from('games')
                    .count()
                    .eq('round_id', roundId)
                    .eq('board_nr', selectedBoardNumber)
                    .lt('id', selectedGameId)
                    .limit(_countOnly),
              ]);
      return counts[0] + counts[1];
    });
  }

  /// Loads only the round catalog needed to resolve cross-round navigation.
  /// This stays O(round count), not O(game count), for very large broadcasts.
  Future<List<EventRailRoundMetadata>> getEventRailRoundsByTourId(
    String tourId,
  ) {
    return handleApiCall(() async {
      // `rounds` has no `ongoing` column. Selecting it made PostgREST answer
      // 400 (`column rounds.ongoing does not exist`), so this catalog always
      // threw and the rail lost every authoritative round heading.
      final response = await supabase
          .from('rounds')
          .select('id,name,starts_at,created_at')
          .eq('tour_id', tourId)
          .order('created_at', ascending: true);
      return <EventRailRoundMetadata>[
        for (final raw in response as List)
          if (raw is Map)
            EventRailRoundMetadata(
              id: raw['id']?.toString() ?? '',
              name: raw['name']?.toString() ?? '',
              startsAt: _tryParseRepositoryDateTime(raw['starts_at']),
              createdAt: _tryParseRepositoryDateTime(raw['created_at']),
            ),
      ];
    });
  }

  Future<int> countEventRailGamesByRoundIds(List<String> roundIds) {
    final ids = roundIds.where((id) => id.trim().isNotEmpty).toSet().toList();
    if (ids.isEmpty) return Future<int>.value(0);
    return handleApiCall(
      () => supabase
          .from('games')
          .count()
          .inFilter('round_id', ids)
          .limit(_countOnly),
    );
  }

  Future<List<Games>> getEventRailGamesByRoundIds(
    List<String> roundIds, {
    required int limit,
    required int offset,
  }) async {
    final ids = roundIds.where((id) => id.trim().isNotEmpty).toSet().toList();
    if (ids.isEmpty) return const <Games>[];
    final range = eventRailPageRangeForTesting(limit: limit, offset: offset);
    return handleApiCall(() async {
      final response = await supabase
          .from('games')
          .select(_eventRailGameSelectColumns)
          .inFilter('round_id', ids)
          .order('round_id', ascending: true)
          .order('board_nr', ascending: true, nullsFirst: false)
          .order('id', ascending: true)
          .range(range.from, range.to);
      return _decodeGameRows(response as List);
    });
  }

  Future<Games> getEventRailGameById(String gameId) async {
    return handleApiCall(() async {
      final response =
          await supabase
              .from('games')
              .select(_eventRailGameSelectColumns)
              .eq('id', gameId)
              .single();
      return Games.fromJson(response);
    });
  }

  Future<int> countGamesByTourId(String tourId) {
    return handleApiCall(
      () => supabase
          .from('games')
          .count()
          .eq('tour_id', tourId)
          .limit(_countOnly),
    );
  }

  /// Fetches the complete event context for one player without downloading
  /// every other board in the tournament.
  ///
  /// Scorecards need all of this player's rounds for exact scoring, but a
  /// 1,000-game open may contain only a dozen games for that player. Prefer
  /// the indexed FIDE-id array and fall back to the canonical player names
  /// for older rows that do not carry FIDE ids.
  Future<List<Games>> getEventGamesByPlayer({
    required String tourId,
    int? fideId,
    required String playerName,
  }) async {
    final normalizedTourId = tourId.trim();
    if (normalizedTourId.isEmpty) return const <Games>[];
    final normalizedName = _stripTitlePrefix(playerName);
    final escapedName = normalizedName.replaceAll('"', r'\"');

    Future<List<Games>> loadPages({
      required bool byId,
    }) => handleApiCall(() async {
      const pageSize = 500;
      final games = <Games>[];
      for (var offset = 0; ; offset += pageSize) {
        final query = supabase
            .from('games')
            .select(_gameListSelectColumns)
            .eq('tour_id', normalizedTourId);
        final filtered =
            byId
                ? query.contains('player_fide_ids', <int>[fideId!])
                : query.or(
                  'player_white.eq."$escapedName",player_black.eq."$escapedName"',
                );
        final response = await filtered
            .order('round_id', ascending: true)
            .order('board_nr', ascending: true, nullsFirst: false)
            .order('id', ascending: true)
            .range(offset, offset + pageSize - 1);
        games.addAll((response as List).map((json) => Games.fromJson(json)));
        if (response.length < pageSize) return games;
      }
    });

    var byFide = const <Games>[];
    if (fideId != null && fideId > 0) {
      try {
        byFide = await loadPages(byId: true);
      } catch (_) {
        // Legacy rows can lack the FIDE array; exact canonical-name fallback
        // remains subject to identity checks at the consumer boundary.
      }
    }
    if (normalizedName.isEmpty) {
      return mergeEventPlayerGameQueryResults(byFide: byFide);
    }
    final byName = await loadPages(byId: false);
    return mergeEventPlayerGameQueryResults(byFide: byFide, byName: byName);
  }

  /// The status, position and PGN of a few games as the server has them now.
  ///
  /// A tournament list row carries no PGN and keeps the position it was
  /// loaded with when only its result is patched in, so it cannot tell a
  /// forfeit from a played game (`isUnplayedGame`). The standings read the
  /// few rows that look like one again before leaving a game unrated.
  Future<List<UnplayedCheckRow>> getGamesForUnplayedCheck(
    List<String> gameIds,
  ) async {
    final ids = gameIds.toSet().toList(growable: false);
    if (ids.isEmpty) return const <UnplayedCheckRow>[];
    return handleApiCall(() async {
      final rows = <UnplayedCheckRow>[];
      for (final chunk in _chunks(ids, kUnplayedCheckInFilterChunkSize)) {
        final response = await supabase
            .from('games')
            .select(unplayedCheckSelectColumns)
            .inFilter('id', chunk);
        for (final row in response as List) {
          final id = row['id'];
          if (id is! String) continue;
          rows.add((
            id: id,
            status: row['status'] as String?,
            fen: row['fen'] as String?,
            lastMove: row['last_move'] as String?,
            pgn: row['pgn'] as String?,
          ));
        }
      }
      return rows;
    });
  }

  Future<Games> getGameWithPGN(String gameId) async {
    return handleApiCall(() async {
      final response =
          await supabase
              .from('games')
              .select(_gameWithPgnSelectColumns)
              .eq('id', gameId)
              .single();

      return Games.fromJson(response);
    });
  }

  // Fetch game by its Supabase UUID (games.id column).
  Future<Games> getGameById(String id) async {
    debugPrint('Fetching game by ID: $id');
    return handleApiCall(() async {
      final response =
          await supabase
              .from('games')
              .select(_gameListSelectColumns)
              .eq('id', id)
              .single();

      return Games.fromJson(response);
    });
  }

  /// The game whose games.id is [id], or null when there is none.
  Future<Games?> findGameById(String id) async {
    return handleApiCall(() async {
      final response =
          await supabase
              .from('games')
              .select(_gameListSelectColumns)
              .eq('id', id)
              .maybeSingle();
      return response == null ? null : Games.fromJson(response);
    });
  }

  // Fetch game by Lichess short ID (games.lichess_id column).
  Future<Games> getGameByLichessId(String lichessId) async {
    debugPrint('Fetching game by Lichess ID: $lichessId');
    return handleApiCall(() async {
      final response =
          await supabase
              .from('games')
              .select(_gameListSelectColumns)
              .eq('lichess_id', lichessId)
              .single();

      return Games.fromJson(response);
    });
  }

  static final _uuidPattern = RegExp(
    r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$',
    caseSensitive: false,
  );
  static final _namespacedCanonicalIdPattern = RegExp(
    r'^[A-Za-z0-9][A-Za-z0-9._-]*:[^\s/?#]+$',
  );

  /// ChessEver Direct fallback game id (`<8-char round id>-<base36 hash>`).
  /// Lives in `games.id`, so it must resolve there, not via `lichess_id`.
  static final _directGameIdPattern = RegExp(r'^[A-Za-z0-9]{8}-[A-Za-z0-9]+$');

  /// Resolves a game from a canonical database ID or a Lichess short ID.
  /// UUID / namespaced / Direct ID → queries games.id
  /// Other (e.g. "4uVwSr9q")       → games.id first, then games.lichess_id
  ///
  /// Every game URL the apps write carries games.id. For most broadcast games
  /// that equals lichess_id, but not for all (a re-ingested tour keeps its
  /// ids under new Lichess ids), so a `/games/<id>` link tries games.id before
  /// a Lichess id shared from elsewhere.
  Future<Games> getGameByAnyId(String id) async {
    final trimmed = id.trim();
    if (_uuidPattern.hasMatch(trimmed) ||
        _namespacedCanonicalIdPattern.hasMatch(trimmed) ||
        _directGameIdPattern.hasMatch(trimmed)) {
      return getGameById(trimmed);
    }
    final byId = await findGameById(trimmed);
    if (byId != null) return byId;
    return getGameByLichessId(trimmed);
  }

  // Get all games for a specific player by fideId
  Future<List<Games>> getGamesByFideId(String fideId, {int? limit}) async {
    return handleApiCall(() async {
      debugPrint(
        '===== GameRepository: Fetching games for fideId: $fideId =====',
      );

      final fideIdInt = _parseFideId(fideId);
      if (fideIdInt == null) return <Games>[];

      // Query games where the fideId appears in the generated array column
      var query = supabase
          .from('games')
          .select(_gameListSelectColumns)
          .contains('player_fide_ids', [fideIdInt])
          .eq(kGameIsMirrorColumn, false)
          .order('date_start', ascending: false)
          .order('time_start', ascending: false);

      if (limit != null) {
        query = query.limit(limit);
      }

      debugPrint(
        '===== GameRepository: Executing query with limit: $limit =====',
      );
      final response = await query;

      final games = await _decodeGameRows(response as List);

      return games;
    });
  }

  // Get games for a specific player by fideId with pagination
  Future<List<Games>> getGamesByFideIdPaginated(
    String fideId, {
    required int limit,
    required int offset,
  }) async {
    return handleApiCall(() async {
      final fideIdInt = _parseFideId(fideId);
      if (fideIdInt == null) return <Games>[];

      final response = await supabase
          .from('games')
          .select(_gameListSelectColumns)
          .contains('player_fide_ids', [fideIdInt])
          .eq(kGameIsMirrorColumn, false)
          .order('date_start', ascending: false)
          .order('time_start', ascending: false)
          .range(offset, offset + limit - 1);

      final games = await _decodeGameRows(response as List);

      return games;
    });
  }

  // Get all games for a specific player by player name (for players without fideId)
  Future<List<Games>> getGamesByPlayerName(
    String playerName, {
    int? limit,
    int offset = 0,
  }) async {
    return handleApiCall(() async {
      // Strip title prefix if present (e.g., "GM Nakamura, Hikaru" -> "Nakamura, Hikaru")
      final normalizedName = _stripTitlePrefix(playerName);

      debugPrint(
        '===== GameRepository: Fetching games for player name: $playerName (normalized: $normalizedName) =====',
      );

      // Query games where player_white or player_black matches the name
      var query = supabase
          .from('games')
          .select(_gameListSelectColumns)
          .or(
            'player_white.eq."$normalizedName",player_black.eq."$normalizedName"',
          )
          .eq(kGameIsMirrorColumn, false)
          .order('date_start', ascending: false)
          .order('time_start', ascending: false);

      if (limit != null) {
        query = query.range(offset, offset + limit - 1);
      }

      debugPrint(
        '===== GameRepository: Executing name query with limit: $limit =====',
      );
      final response = await query;

      debugPrint(
        '===== GameRepository: Received ${(response as List).length} games =====',
      );
      final games =
          (response as List).map((json) => Games.fromJson(json)).toList();
      return _deduplicateGames(games);
    });
  }

  // Get games for a specific player by name with pagination (for players without fideId)
  Future<List<Games>> getGamesByPlayerNamePaginated(
    String playerName, {
    required int limit,
    required int offset,
  }) async {
    return handleApiCall(() async {
      // Strip title prefix if present (e.g., "GM Nakamura, Hikaru" -> "Nakamura, Hikaru")
      final normalizedName = _stripTitlePrefix(playerName);

      final response = await supabase
          .from('games')
          .select(_gameListSelectColumns)
          .or(
            'player_white.eq."$normalizedName",player_black.eq."$normalizedName"',
          )
          .eq(kGameIsMirrorColumn, false)
          .order('date_start', ascending: false)
          .order('time_start', ascending: false)
          .range(offset, offset + limit - 1);

      final games = await _decodeGameRows(response as List);

      return games;
    });
  }

  /// The PGN of each game in [gameIds] it finds, and nothing else: a finished
  /// game's card reads the eval its PGN records (`CardPgnBatcher`). An id
  /// left out of the result has no row.
  Future<Map<String, String?>> getGamePgnsByIds(List<String> gameIds) async {
    final ids = gameIds.toSet().toList(growable: false);
    if (ids.isEmpty) return const <String, String?>{};
    return handleApiCall(() async {
      final pgns = <String, String?>{};
      for (final chunk in _chunks(ids, kUnplayedCheckInFilterChunkSize)) {
        final response = await supabase
            .from('games')
            .select('id,pgn')
            .inFilter('id', chunk);
        for (final row in response as List) {
          final id = row['id'];
          if (id is String) pgns[id] = row['pgn'] as String?;
        }
      }
      return pgns;
    });
  }

  /// [games] with the PGN filled in for the knockout games whose order inside
  /// their match only the PGN knows.
  ///
  /// Summary rows carry no PGN, so a match's `[Round "A.B"]` tags (A is the
  /// game) are missing, and a feed that stamps every tiebreak with the minute
  /// it read it leaves no other order (2026 Turkish Championship: game 4 read
  /// before game 3). Only pairs that play two or more games inside one
  /// tiebreak, decider or time-control round are filled, with every game of
  /// that pair; any other row, and any event with more such rows than
  /// [maxRows], is returned as it was. With [only], just those games are filled.
  Future<List<Games>> withKnockoutLegPgns(
    List<Games> games, {
    int maxRows = 240,
    Set<String>? only,
  }) async {
    final ids = [
      for (final id in knockoutLegGameIdsNeedingPgn(games))
        if (only?.contains(id) ?? true) id,
    ];
    if (ids.isEmpty || ids.length > maxRows) return games;
    try {
      final pgns = await getGamePgnsByIds(ids);
      if (pgns.isEmpty) return games;
      return [
        for (final game in games)
          if (pgns[game.id] case final String pgn when game.pgn == null)
            game.copyWith(pgn: pgn)
          else
            game,
      ];
    } catch (_) {
      // Order falls back to results and move times; never lose the list.
      return games;
    }
  }

  Future<String?> getGamePgn(String gameId) async {
    return handleApiCall(() async {
      final response =
          await supabase.from('games').select('pgn').eq('id', gameId).single();

      return response['pgn'] as String?;
    });
  }

  // Get games where any player has a specific country code
  Future<List<Games>> getGamesByCountryCode(String countryCode) async {
    return handleApiCall(() async {
      final normalizedCode = _normalizeCountryCode(countryCode);
      final response = await supabase
          .from('games')
          .select(_gameListSelectColumns)
          .contains('player_feds', [normalizedCode])
          .eq(kGameIsMirrorColumn, false)
          .order('id', ascending: true);

      final games = await _decodeGameRows(response as List);

      return games;
    });
  }

  /// One page of the games the players [fideIds] played against each other,
  /// newest first, without PGN (Head to Head). [rawFetched] counts every row
  /// read, decoded or not, so a caller knows when the last page came back
  /// short.
  Future<({List<Games> games, int rawFetched})> getHeadToHeadGamesPage({
    required List<int> fideIds,
    required int limit,
    required int offset,
  }) async {
    return handleApiCall(() async {
      final response = await supabase
          .from('games')
          .select(_headToHeadSelectColumns)
          .contains('player_fide_ids', fideIds)
          .eq(kGameIsMirrorColumn, false)
          .order('date_start', ascending: false, nullsFirst: false)
          .order('last_move_time', ascending: false, nullsFirst: false)
          .order('id', ascending: true)
          .range(offset, offset + limit - 1);
      final rows = response as List;
      return (games: await _decodeGameRows(rows), rawFetched: rows.length);
    });
  }

  /// A player's newest games by day, without their moves: `date_start` is
  /// missing on part of the rows, so the day the database keeps decides.
  Future<List<Games>> getLatestGamesOfPlayer(
    int fideId, {
    required int limit,
  }) async {
    return handleApiCall(() async {
      final rows = await supabase
          .from('games')
          .select(_gameSummarySelectColumns)
          .contains('player_fide_ids', [fideId])
          .eq(kGameIsMirrorColumn, false)
          .order('game_day', ascending: false, nullsFirst: false)
          .order('last_move_time', ascending: false, nullsFirst: false)
          .limit(limit);
      return _decodeGameRows((rows as List).cast<Map<String, dynamic>>());
    });
  }

  /// These games whole, with their moves and clocks.
  Future<List<Games>> getGamesByIds(List<String> ids) async {
    if (ids.isEmpty) return const [];
    return handleApiCall(() async {
      final rows = await supabase
          .from('games')
          .select(_gameListSelectColumns)
          .inFilter('id', ids);
      return _decodeGameRows((rows as List).cast<Map<String, dynamic>>());
    });
  }

  /// The games [fideIds] are playing right now, by the server's one rule (the
  /// phone's `getLiveGameIds`): a game in a fresh live round, with a move, not
  /// finished, not a mirror. Null when it cannot say, as for a visitor.
  Future<Set<String>?> getLiveGameIdsOfPlayers(Iterable<int> fideIds) async {
    final ids = fideIds.where((id) => id > 0).toSet().toList()..sort();
    if (ids.isEmpty) return const {};
    if (supabase.auth.currentSession == null) return null;
    return handleApiCall(() async {
      try {
        final rows = await supabase.rpc(
          'get_live_game_ids',
          params: {'p_fide_ids': ids},
        );
        return {
          for (final row in rows as List)
            if ((row as Map)['id'] case final String id when id.isNotEmpty) id,
        };
      } on PostgrestException catch (error) {
        // No such function on this backend, or the session has just ended.
        if (const {'PGRST202', '42883', '42501'}.contains(error.code)) {
          return null;
        }
        rethrow;
      }
    });
  }

  // Get "For You" games - personalized feed based on favorited players, country, and high ELO
  // This fetches ALL matching games and sorting/pagination is done in the provider
  Future<List<Games>> getForYouGames({
    List<String>? favoritedFideIds,
    String? countryCode,
    int limit = 50,
    int offset = 0,
  }) async {
    return handleApiCall(() async {
      debugPrint('===== GameRepository: Fetching For You games =====');
      debugPrint('Favorited FIDE IDs: $favoritedFideIds');
      debugPrint('Country code: $countryCode');
      debugPrint('Limit: $limit, Offset: $offset');

      // Build the query based on what filters we have
      // If we have favorited players or country code, filter for them
      // Otherwise, just get high ELO games as fallback
      // Order by date_start first to group games by day, then by last_move_time
      final response = await supabase
          .from('games')
          .select(_gameListSelectColumns)
          .eq(kGameIsMirrorColumn, false)
          .order('date_start', ascending: false, nullsFirst: false)
          .order('last_move_time', ascending: false, nullsFirst: false)
          .range(offset, offset + limit - 1);

      final games = await _decodeGameRows(response as List);

      debugPrint('===== GameRepository: Fetched ${games.length} games =====');

      return games;
    });
  }

  // Get games by multiple FIDE IDs (for favorited players) with pagination
  Future<List<Games>> getGamesByMultipleFideIds({
    required List<String> fideIds,
    int limit = 50,
    int offset = 0,
  }) async {
    return handleApiCall(() async {
      final fideIdInts = _parseFideIds(fideIds);
      if (fideIdInts.isEmpty) {
        return <Games>[];
      }

      debugPrint(
        '===== GameRepository: Fetching games for ${fideIdInts.length} FIDE IDs =====',
      );

      // Order by date_start first to group games by day, then by last_move_time
      final response = await supabase
          .from('games')
          .select(_gameListSelectColumns)
          .overlaps('player_fide_ids', fideIdInts)
          .eq(kGameIsMirrorColumn, false)
          .order('date_start', ascending: false, nullsFirst: false)
          .order('last_move_time', ascending: false, nullsFirst: false)
          .range(offset, offset + limit - 1);

      final games = await _decodeGameRows(response as List);

      debugPrint(
        '===== GameRepository: Fetched ${games.length} games for favorited players =====',
      );

      return games;
    });
  }

  // Get games by country code with pagination
  Future<List<Games>> getGamesByCountryCodePaginated({
    required String countryCode,
    int limit = 50,
    int offset = 0,
  }) async {
    return handleApiCall(() async {
      final normalizedCode = _normalizeCountryCode(countryCode);
      debugPrint(
        '===== GameRepository: Fetching games for country $normalizedCode =====',
      );

      // Order by date_start first to group games by day, then by last_move_time
      final response = await supabase
          .from('games')
          .select(_gameListSelectColumns)
          .contains('player_feds', [normalizedCode])
          .eq(kGameIsMirrorColumn, false)
          .order('date_start', ascending: false, nullsFirst: false)
          .order('last_move_time', ascending: false, nullsFirst: false)
          .range(offset, offset + limit - 1);

      final games = await _decodeGameRows(response as List);

      debugPrint(
        '===== GameRepository: Fetched ${games.length} games for country =====',
      );

      return games;
    });
  }

  /// Get highest ELO games (fallback when no favorites/country)
  /// Only returns games where at least one player has ELO >= minElo (default 2500)
  Future<List<Games>> getHighEloGames({
    int minElo = 2500,
    int limit = 50,
    int offset = 0,
    bool onlyLive = false,
  }) async {
    return handleApiCall(() async {
      debugPrint(
        '===== GameRepository: Fetching high ELO games (>= $minElo) =====',
      );

      // Fetch more games than needed since we filter by ELO in Dart
      // (JSONB nested field filtering is complex in Supabase)
      dynamic query = supabase
          .from('games')
          .select(_gameListSelectColumns)
          .eq(kGameIsMirrorColumn, false);

      if (onlyLive) {
        query = query.eq('status', '*');
      }

      // Order by date_start first to group games by day, then by last_move_time
      query = query
          .order('date_start', ascending: false, nullsFirst: false)
          .order('last_move_time', ascending: false, nullsFirst: false)
          .range(
            offset,
            offset +
                limit * (onlyLive ? 2 : 3) -
                1, // Fetch extra to compensate for ELO filter
          );

      final response = await query;

      var games = await _decodeGameRows(response as List);

      // Filter games where at least one player has ELO >= minElo
      games =
          games
              .where((game) {
                if (game.players == null || game.players!.isEmpty) return false;
                return game.players!.any((player) => player.rating >= minElo);
              })
              .take(limit)
              .toList();

      debugPrint(
        '===== GameRepository: Fetched ${games.length} high ELO games (>= $minElo) =====',
      );

      return games;
    });
  }

  /// Get games where the average rating of the two players is at least
  /// [minAverageElo]. Used by smart event collections where "GM" means a
  /// genuinely elite game, not just one 2500+ player paired down.
  Future<List<Games>> getHighAverageEloGames({
    int minAverageElo = 2500,
    int limit = 30,
    int offset = 0,
  }) async {
    return handleApiCall(() async {
      debugPrint(
        '===== GameRepository: Fetching avg ELO games (>= $minAverageElo) =====',
      );

      final collected = <Games>[];

      // Start from recent broadcasts/tours, then qualify games using the same
      // structured player ratings the desktop UI displays. PGN WhiteElo/
      // BlackElo tags can be missing or lag behind live/imported rows, which
      // makes obviously qualifying GM games disappear from the desktop smart
      // collection.
      final broadcastResponse = await supabase
          .from('group_broadcasts')
          .select('id')
          .order('date_start', ascending: false, nullsFirst: false)
          .range(offset, offset + 119);

      final broadcastIds =
          (broadcastResponse as List)
              .map((row) => row['id'] as String?)
              .whereType<String>()
              .toList();

      if (broadcastIds.isNotEmpty) {
        final tourIds = <String>[];
        for (final chunk in _chunks(broadcastIds, 40)) {
          final tourResponse = await supabase
              .from('tours')
              .select('id')
              .inFilter('group_broadcast_id', chunk);
          tourIds.addAll(
            (tourResponse as List)
                .map((row) => row['id'] as String?)
                .whereType<String>(),
          );
        }

        for (final chunk in _chunks(tourIds, 40)) {
          final response = await supabase
              .from('games')
              .select(_gameListSelectColumns)
              .inFilter('tour_id', chunk)
              .eq(kGameIsMirrorColumn, false)
              .order('date_start', ascending: false, nullsFirst: false)
              .order('last_move_time', ascending: false, nullsFirst: false)
              .limit(limit * 2);

          final games = await _decodeGameRows(response as List);
          collected.addAll(
            games.where(
              (game) => gameStructuredAverageRating(game) >= minAverageElo,
            ),
          );
        }
      }

      var rawOffset = offset;
      var exhausted = false;

      // Fallback for rows outside the recent broadcast window. This is only a
      // candidate source; the two-player structured rating check remains the
      // source of truth.
      while (collected.length < limit && !exhausted) {
        final rawLimit = (limit - collected.length) * 3;
        final response = await supabase
            .from('games')
            .select(_gameListSelectColumns)
            .gte('player_max_rating', minAverageElo)
            .eq(kGameIsMirrorColumn, false)
            .order('date_start', ascending: false, nullsFirst: false)
            .order('last_move_time', ascending: false, nullsFirst: false)
            .range(rawOffset, rawOffset + rawLimit - 1);

        final rawRows = response as List;
        exhausted = rawRows.length < rawLimit;
        rawOffset += rawRows.length;

        final games = await _decodeGameRows(rawRows);

        collected.addAll(
          games.where(
            (game) => gameStructuredAverageRating(game) >= minAverageElo,
          ),
        );
      }

      final result = _deduplicateGames(collected);
      result.sort((a, b) {
        final eloCompare = gameStructuredAverageRating(
          b,
        ).compareTo(gameStructuredAverageRating(a));
        if (eloCompare != 0) return eloCompare;

        final aDate = a.lastMoveTime ?? a.gameDay ?? a.dateStart ?? DateTime(0);
        final bDate = b.lastMoveTime ?? b.gameDay ?? b.dateStart ?? DateTime(0);
        return bDate.compareTo(aDate);
      });

      return result.take(limit).toList();
    });
  }

  /// Reads every row a query matches, one PostgREST page at a time.
  ///
  /// PostgREST caps a response at [_currentSmartGamesPageSize] rows no matter
  /// what `limit` asks for, so any read that can exceed that has to walk
  /// ranges. [build] is handed an inclusive row range and returns the query for
  /// it; the walk stops on the first short page, or at [cap], which is logged
  /// rather than returned as if it were the whole set.
  ///
  /// The query [build] returns must carry a total order (a unique tiebreaker on
  /// the last `order`), otherwise successive ranges can repeat and skip rows.
  Future<List<dynamic>> _readAllRows(
    Future<dynamic> Function(int from, int to) build, {
    required String label,
    int cap = _currentSmartGamesDayReadCap,
  }) async {
    final rows = <dynamic>[];
    var offset = 0;

    while (true) {
      final range = smartEventReadRange(offset, cap: cap);
      if (range == null) break;
      final page = await build(range.from, range.to) as List;
      rows.addAll(page);
      if (page.length < range.to - range.from + 1) return rows;
      offset += page.length;
    }

    debugPrint(
      '[GameRepository] $label reached the $cap-row read cap; '
      'the result is partial',
    );
    return rows;
  }

  /// Inclusive row range to request once [offset] rows have been read, or null
  /// once [cap] is reached.
  ///
  /// Split out so the walk's arithmetic — full pages until the cap, a short
  /// final page rather than an overshoot, and a definite stop — is checkable
  /// without a backend.
  @visibleForTesting
  static ({int from, int to})? smartEventReadRange(
    int offset, {
    int cap = _currentSmartGamesDayReadCap,
  }) {
    if (offset >= cap) return null;
    final remaining = cap - offset;
    final size =
        remaining < _currentSmartGamesPageSize
            ? remaining
            : _currentSmartGamesPageSize;
    return (from: offset, to: offset + size - 1);
  }

  /// UTC half-open window that a `game_day` corresponds to.
  ///
  /// `rounds.starts_at` is an instant while `game_day` is a plain date, so the
  /// two are bridged by the round's UTC calendar day. Verified against
  /// production: the events holding a round inside this window are exactly the
  /// events whose games carry that `game_day`.
  @visibleForTesting
  static ({String startIso, String endIso}) smartEventDayUtcBounds(
    DateTime day,
  ) {
    final start = DateTime.utc(day.year, day.month, day.day);
    return (
      startIso: start.toIso8601String(),
      endIso: start.add(const Duration(days: 1)).toIso8601String(),
    );
  }

  /// Tours a smart-collection day is scoped to, or null when the collection
  /// needs no event-level scoping at all.
  ///
  /// Only the time-control collections carry a predicate that lives on the
  /// event rather than on the game row, and it cannot be pushed into the games
  /// query: filtering games through an inner join on `group_broadcasts` makes
  /// the planner drive from the thousands of matching events down into `games`
  /// — measured at 23s against a 3s statement timeout. Resolving the day's
  /// tours first and filtering `tour_id in (...)` returns the same rows in
  /// ~140ms.
  ///
  /// A day's events are the ones holding a round that day. The broadcast's own
  /// `date_start`/`date_end` cannot stand in for that: broadcast windows
  /// routinely disagree with the PGN dates their games carry, and on a spot
  /// check one day lost 1114 of its 2163 in-scope games to an event whose
  /// `date_start` fell after the day its own games are dated.
  Future<List<String>?> _smartEventTourIdsForDay({
    required DateTime day,
    List<String>? eventTimeControls,
  }) async {
    final timeControls = (eventTimeControls ?? const <String>[])
        .map((value) => value.trim())
        .where((value) => value.isNotEmpty)
        .toList(growable: false);
    if (timeControls.isEmpty) return null;

    final cacheKey =
        '${formatSmartEventDay(day)}|'
        '${(timeControls.map((value) => value.toLowerCase()).toSet().toList()..sort()).join(',')}';
    final now = DateTime.now().toUtc();
    final cached = _currentSmartEventScopeCache[cacheKey];
    if (cached != null && now.isBefore(cached.expiresAt)) {
      return cached.tourIds;
    }

    final bounds = smartEventDayUtcBounds(day);
    final roundRows = await _readAllRows(
      (from, to) => supabase
          .from('rounds')
          .select('tour_id')
          .gte('starts_at', bounds.startIso)
          .lt('starts_at', bounds.endIso)
          .order('id', ascending: true)
          .range(from, to),
      label: 'smart-event rounds on ${formatSmartEventDay(day)}',
    );

    final dayTourIds = roundRows
        .map((row) => row['tour_id'] as String?)
        .whereType<String>()
        .where((id) => id.isNotEmpty)
        .toSet()
        .toList(growable: false);

    if (dayTourIds.isEmpty) {
      return _cacheSmartEventTourIds(cacheKey, const <String>[], now);
    }

    final broadcastByTour = <String, String>{};
    for (final chunk in _chunks(dayTourIds, 40)) {
      final response = await supabase
          .from('tours')
          .select('id,group_broadcast_id')
          .inFilter('id', chunk);
      for (final row in response as List) {
        final tourId = row['id'] as String?;
        final broadcastId = row['group_broadcast_id'] as String?;
        if (tourId == null || broadcastId == null) continue;
        broadcastByTour[tourId] = broadcastId;
      }
    }

    final matchingBroadcasts = <String>{};
    for (final chunk in _chunks(
      broadcastByTour.values.toSet().toList(growable: false),
      40,
    )) {
      final response = await supabase
          .from('group_broadcasts')
          .select('id')
          .inFilter('id', chunk)
          .inFilter('time_control', timeControls);
      matchingBroadcasts.addAll(
        (response as List)
            .map((row) => row['id'] as String?)
            .whereType<String>(),
      );
    }

    return _cacheSmartEventTourIds(
      cacheKey,
      broadcastByTour.entries
          .where((entry) => matchingBroadcasts.contains(entry.value))
          .map((entry) => entry.key)
          .toList(growable: false),
      now,
    );
  }

  List<String> _cacheSmartEventTourIds(
    String cacheKey,
    List<String> tourIds,
    DateTime now,
  ) {
    final scoped = List<String>.unmodifiable(tourIds);
    _currentSmartEventScopeCache[cacheKey] = _CurrentSmartEventScopeCache(
      tourIds: scoped,
      expiresAt: now.add(_currentSmartEventScopeCacheTtl),
    );
    return scoped;
  }

  /// Applies the shared smart-collection row predicates to [query].
  ///
  /// Kept in one place so the day probe and the day fetch can never disagree
  /// about which rows count as in-scope — if they did, the probe would hand out
  /// a day the fetch then returns empty.
  dynamic _applyCurrentSmartEventPredicates(
    dynamic query, {
    required bool liveOnly,
    required bool requiresMove,
    bool completedOnly = false,
    int? minGameAverageElo,
    String? searchQuery,
    GameFilter? extraFilter,
  }) {
    final now = DateTime.now().toUtc();
    var scoped = query
        .eq(kGameIsMirrorColumn, false)
        .or(
          'starts_at.is.null,starts_at.lte.${now.toIso8601String()}',
          referencedTable: 'rounds',
        );

    if (requiresMove) {
      scoped = scoped.not('last_move', 'is', null).neq('last_move', '');
    }

    if (liveOnly) {
      final liveCutoffIso =
          now.subtract(_currentSmartLiveMaxAge).toIso8601String();
      scoped = scoped
          .inFilter('status', smartEventLiveGameStatuses)
          .not('last_move_time', 'is', null)
          .not('last_clock_white', 'is', null)
          .not('last_clock_black', 'is', null)
          .gt('last_clock_white', 0)
          .gt('last_clock_black', 0)
          .gte('last_move_time', liveCutoffIso);
    } else if (completedOnly) {
      scoped = scoped
          .not('status', 'is', null)
          .not('status', 'in', smartEventLiveGameStatuses);
    }

    if (minGameAverageElo != null) {
      scoped = scoped.gte('player_max_rating', minGameAverageElo);
    }

    final term = smartEventSearchTerm(searchQuery ?? '');
    if (term.isNotEmpty) {
      scoped = scoped.or(
        'name.ilike.%$term%,'
        'player_white.ilike.%$term%,'
        'player_black.ilike.%$term%,'
        'eco.ilike.%$term%,'
        'opening_name.ilike.%$term%',
      );
    }

    if (extraFilter != null) {
      scoped = _applySmartEventFilterChain(query: scoped, filter: extraFilter);
    }

    return scoped;
  }

  /// Row-level residual filters of a criteria-driven smart event (ECO, result,
  /// year, online/OTB). Live / time control / rating are expressed as day
  /// scope by the caller and are deliberately not re-applied here: time control
  /// in particular lives on `group_broadcasts`, and filtering games through it
  /// is the inner-join plan that exceeds the statement timeout.
  dynamic _applySmartEventFilterChain({
    required dynamic query,
    required GameFilter filter,
  }) {
    if (!filter.hasActiveFilters) return query;

    switch (filter.live) {
      case GameLiveFilter.live:
        query = query.or('status.is.null,status.eq.*');
        query = query.or(_smartEventLiveDayFilter());
      case GameLiveFilter.completed:
        query = query.not('status', 'is', null).neq('status', '*');
      case GameLiveFilter.all:
        break;
    }

    switch (filter.result) {
      case GameResultFilter.whiteWins:
        query = query.eq('status', '1-0');
      case GameResultFilter.blackWins:
        query = query.eq('status', '0-1');
      case GameResultFilter.draw:
        query = query.inFilter('status', _smartEventDrawStatusValues);
      case GameResultFilter.all:
        break;
    }

    query = applyEcoFilterToSupabaseQuery(query, filter.eco);

    if (filter.minYear != GameFilter.defaultMinYear) {
      query = query.or(_smartEventYearLowerBoundFilter(filter.minYear));
    }
    if (filter.maxYear < DateTime.now().year) {
      query = query.or(_smartEventYearUpperBoundFilter(filter.maxYear));
    }

    switch (filter.online) {
      case GameOnlineFilter.online:
        query = query.not('lichess_id', 'is', null);
      case GameOnlineFilter.otb:
        query = query.filter('lichess_id', 'is', 'null');
      case GameOnlineFilter.all:
        break;
    }

    if (filter.minRating > GameFilter.defaultMinRating) {
      query = query.gte('player_max_rating', filter.minRating);
    }

    return query;
  }

  /// Newest smart-collection day that holds candidate games.
  ///
  /// Never returns a future day, and returns the newest day strictly older than
  /// [before] when given, which is how the feed walks backwards one day at a
  /// time. Null means there is nothing left to load.
  ///
  /// Answers on row predicates alone — no event scoping and none of the
  /// narrowing that only the fetched rows can decide — so it is a superset
  /// probe, not a promise. [getCurrentSmartEventGamesOnDay] is authoritative,
  /// and a caller that gets an empty day from it walks on to [nextDay].
  Future<DateTime?> getCurrentSmartEventDay({
    bool liveOnly = false,
    bool requiresMove = false,
    bool completedOnly = false,
    int? minGameAverageElo,
    DateTime? before,
    String? searchQuery,
    GameFilter? extraFilter,
  }) async {
    return handleApiCall(() async {
      final today = DateTime.now();
      dynamic dayQuery = supabase
          .from('games')
          .select('game_day,\nrounds!games_round_id_fkey!inner(starts_at)')
          .not('game_day', 'is', null)
          .lte('game_day', formatSmartEventDay(today));

      if (before != null) {
        dayQuery = dayQuery.lt('game_day', formatSmartEventDay(before));
      }

      dayQuery = _applyCurrentSmartEventPredicates(
        dayQuery,
        liveOnly: liveOnly,
        requiresMove: requiresMove,
        completedOnly: completedOnly,
        minGameAverageElo: minGameAverageElo,
        searchQuery: searchQuery,
        extraFilter: extraFilter,
      );

      final response = await dayQuery
          .order('game_day', ascending: false, nullsFirst: false)
          .limit(1);

      final rows = response as List;
      if (rows.isEmpty) return null;

      final rawDay = rows.first['game_day'] as String?;
      if (rawDay == null) return null;
      final parsed = DateTime.tryParse(rawDay);
      if (parsed == null) return null;
      return DateTime(parsed.year, parsed.month, parsed.day);
    });
  }

  /// Newest day holding games for a Repertoire [match], through
  /// `repertoire_newest_day`, or null when it matches nothing (or matches by
  /// position only on a server without the position RPCs, where an ECO
  /// query has nothing to ask for). [before] walks strictly older, as
  /// [getCurrentSmartEventDay] does. Mirrors the phone app's read.
  Future<DateTime?> getRepertoireNewestDay({
    required RepertoireMatch match,
    GameFilter? filter,
    DateTime? before,
  }) async {
    return handleApiCall(() async {
      // The non-ECO arguments `repertoire_newest_day` takes, as the phone
      // app's day probe sends them for a Repertoire read.
      Map<String, dynamic> dayParams(GameFilter? f) => {
        'p_before': before == null ? null : formatSmartEventDay(before),
        'p_min_rating': null,
        'p_max_rating': null,
        'p_time_controls': null,
        'p_eco_codes': null,
        'p_live_only': false,
        'p_completed_only': false,
        'p_search': null,
        'p_results': switch (f?.result) {
          GameResultFilter.whiteWins => const ['1-0'],
          GameResultFilter.blackWins => const ['0-1'],
          GameResultFilter.draw => _smartEventDrawStatusValues,
          GameResultFilter.all || null => null,
        },
        'p_min_year':
            f == null || f.minYear == GameFilter.defaultMinYear
                ? null
                : f.minYear,
        'p_max_year':
            f == null || f.maxYear >= DateTime.now().year ? null : f.maxYear,
        'p_online': switch (f?.online) {
          GameOnlineFilter.online => true,
          GameOnlineFilter.otb => false,
          GameOnlineFilter.all || null => null,
        },
      };
      try {
        final rawDay = await supabase.rpc(
          'repertoire_newest_day',
          params: {
            ...dayParams(filter?.copyWith(eco: GameEcoFilter.all)),
            'p_eco_codes': match.ecoCodes,
            'p_position_keys': match.positionKeys,
            'p_unindexed_eco_codes': match.unindexedEcoCodes,
          },
        );
        if (rawDay == null) return null;
        final parsed = DateTime.tryParse(rawDay as String);
        if (parsed == null) return null;
        return DateTime(parsed.year, parsed.month, parsed.day);
      } on PostgrestException catch (error) {
        if (!repertoireRpcRejected(error)) rethrow;
        // ECO-only fallback: every opening's codes, named lines included.
        // Desktop GameEcoFilter holds one code, so the union filters the
        // eco column here directly instead of travelling in a GameFilter.
        final codes = match.fallbackEcoCodes;
        if (codes.isEmpty) return null;
        dynamic dayQuery = supabase
            .from('games')
            .select('game_day')
            .not('game_day', 'is', null)
            .lte('game_day', formatSmartEventDay(DateTime.now()))
            .inFilter('eco', codes);
        if (before != null) {
          dayQuery = dayQuery.lt('game_day', formatSmartEventDay(before));
        }
        final response = await dayQuery
            .order('game_day', ascending: false, nullsFirst: false)
            .limit(1);
        final rows = response as List;
        if (rows.isEmpty) return null;
        final rawDay = rows.first['game_day'] as String?;
        final parsed = rawDay == null ? null : DateTime.tryParse(rawDay);
        if (parsed == null) return null;
        return DateTime(parsed.year, parsed.month, parsed.day);
      }
    });
  }

  /// Every game for a Repertoire [match] on [day], through
  /// `repertoire_games`, newest first. On a server without the position
  /// RPCs the read falls back to the ECO codes of every opening (named
  /// lines included), as older phone builds asked. Mirrors the phone app.
  Future<List<Games>> getRepertoireGamesOnDay({
    required RepertoireMatch match,
    required DateTime day,
    GameFilter? filter,
  }) async {
    return handleApiCall(() async {
      final normalizedDay = DateTime(day.year, day.month, day.day);
      final withoutEco = filter?.copyWith(eco: GameEcoFilter.all);
      List<Games> decode(List<dynamic> rows) => [
        for (final row in rows)
          if (row is Map) Games.fromJson(Map<String, dynamic>.from(row)),
      ];
      try {
        final rows = await _readAllRows((from, to) {
          dynamic query = _applyCurrentSmartEventPredicates(
            supabase.rpc(
              'repertoire_games',
              params: repertoireGamesRpcParams(
                match,
                from: normalizedDay,
                to: normalizedDay,
              ),
            ),
            liveOnly: false,
            requiresMove: false,
            extraFilter: withoutEco,
          ).select(_repertoireDaySelectColumns);
          return query
              .order('last_move_time', ascending: false, nullsFirst: false)
              .order('player_max_rating', ascending: false, nullsFirst: false)
              .order('id', ascending: true)
              .range(from, to);
        }, label: 'repertoire games on ${formatSmartEventDay(normalizedDay)}');
        return decode(rows);
      } on PostgrestException catch (error) {
        if (!repertoireRpcRejected(error)) rethrow;
        final codes = match.fallbackEcoCodes;
        if (codes.isEmpty) return const <Games>[];
        final rows = await _readAllRows(
          (from, to) {
            dynamic query = _applyCurrentSmartEventPredicates(
              supabase
                  .from('games')
                  .select(
                    '$_smartEventDaySelectColumns,\n'
                    'rounds!games_round_id_fkey!inner(starts_at)',
                  )
                  .eq('game_day', formatSmartEventDay(normalizedDay))
                  .inFilter('eco', codes),
              liveOnly: false,
              requiresMove: false,
              extraFilter: withoutEco,
            );
            return query
                .order('last_move_time', ascending: false, nullsFirst: false)
                .order('player_max_rating', ascending: false, nullsFirst: false)
                .order('id', ascending: true)
                .range(from, to);
          },
          label:
              'repertoire games by ECO on ${formatSmartEventDay(normalizedDay)}',
        );
        return decode(rows);
      }
    });
  }

  /// One day's smart-collection rows, chunking `tour_id IN (...)` so a busy
  /// time-control day with hundreds of tours does not overflow the URL.
  Future<List<dynamic>> _readSmartEventDayGameRows({
    required DateTime day,
    required List<String>? tourIds,
    required bool liveOnly,
    required bool requiresMove,
    required bool completedOnly,
    required String selectColumns,
    int? minGameAverageElo,
    String? searchQuery,
    GameFilter? extraFilter,
  }) async {
    final chunks =
        tourIds == null
            ? <List<String>?>[null]
            : _chunks(tourIds, _smartEventInFilterChunkSize).toList();
    if (chunks.isEmpty) return const [];

    final rows = <dynamic>[];
    final seenIds = <String>{};
    var remaining = _currentSmartGamesDayReadCap;
    final label = 'smart-event games on ${formatSmartEventDay(day)}';

    for (final chunk in chunks) {
      if (remaining <= 0) break;
      final chunkRows = await _readAllRows(
        (from, to) {
          dynamic gamesQuery = supabase
              .from('games')
              .select(
                '$selectColumns,\nrounds!games_round_id_fkey!inner(starts_at)',
              )
              .eq('game_day', formatSmartEventDay(day));

          if (chunk != null) {
            gamesQuery = gamesQuery.inFilter('tour_id', chunk);
          }

          gamesQuery = _applyCurrentSmartEventPredicates(
            gamesQuery,
            liveOnly: liveOnly,
            requiresMove: requiresMove,
            completedOnly: completedOnly,
            minGameAverageElo: minGameAverageElo,
            searchQuery: searchQuery,
            extraFilter: extraFilter,
          );

          return gamesQuery
              .order('last_move_time', ascending: false, nullsFirst: false)
              .order('player_max_rating', ascending: false, nullsFirst: false)
              // Unique tiebreaker: without it the two sort keys above leave
              // ties in an unspecified order and successive ranges repeat and
              // skip.
              .order('id', ascending: true)
              .range(from, to);
        },
        label: label,
        cap: remaining,
      );

      for (final row in chunkRows) {
        final id = row is Map ? row['id'] as String? : null;
        if (id != null && !seenIds.add(id)) continue;
        rows.add(row);
      }
      remaining = _currentSmartGamesDayReadCap - rows.length;
    }

    return rows;
  }

  /// Every in-scope smart-collection game on [day], plus the next older day.
  ///
  /// The day is the unit of pagination, so a day arrives whole: the rows are
  /// read in successive PostgREST ranges until the day is exhausted rather than
  /// under one `limit`, which would leave a busy day showing only its first
  /// slice. Time-control and average-rating narrowing that the backend cannot
  /// express still runs here, so the caller receives the final day contents.
  ///
  /// [withBroadcastIdentity] selects the PGN-less projection that carries the
  /// owning broadcast's id and dates, which criteria-driven smart events group
  /// on. The fixed collections keep the full list projection.
  Future<CurrentSmartEventDayPage> getCurrentSmartEventGamesOnDay({
    required DateTime day,
    bool liveOnly = false,
    bool requiresMove = false,
    bool completedOnly = false,
    int? minGameAverageElo,
    int? maxGameAverageElo,
    List<String>? eventTimeControls,
    String? searchQuery,
    GameFilter? extraFilter,
    bool withBroadcastIdentity = false,
  }) async {
    return handleApiCall(() async {
      final normalizedDay = DateTime(day.year, day.month, day.day);
      final tourIds = await _smartEventTourIdsForDay(
        day: normalizedDay,
        eventTimeControls: eventTimeControls,
      );

      // Null means the collection has no event predicate; an empty list means
      // it has one and no event on this day satisfies it.
      if (tourIds != null && tourIds.isEmpty) {
        return CurrentSmartEventDayPage(
          day: normalizedDay,
          games: const <Games>[],
          nextDay: await getCurrentSmartEventDay(
            liveOnly: liveOnly,
            requiresMove: requiresMove,
            completedOnly: completedOnly,
            minGameAverageElo: minGameAverageElo,
            before: normalizedDay,
            searchQuery: searchQuery,
            extraFilter: extraFilter,
          ),
        );
      }

      final response = await _readSmartEventDayGameRows(
        day: normalizedDay,
        tourIds: tourIds,
        liveOnly: liveOnly,
        requiresMove: requiresMove,
        completedOnly: completedOnly,
        selectColumns:
            withBroadcastIdentity
                ? _smartEventDaySelectColumns
                : _gameListSelectColumns,
        minGameAverageElo: minGameAverageElo,
        searchQuery: searchQuery,
        extraFilter: extraFilter,
      );

      var games = await _decodeGameRows(response);

      if (requiresMove) {
        games = games.where(gameHasAuthoritativeMove).toList();
      }

      if (eventTimeControls != null && eventTimeControls.isNotEmpty) {
        final normalizedEventTimeControls =
            eventTimeControls
                .map((value) => value.trim().toLowerCase())
                .where((value) => value.isNotEmpty)
                .toSet();
        games =
            games
                .where(
                  (game) => normalizedEventTimeControls.contains(
                    game.timeControl?.trim().toLowerCase(),
                  ),
                )
                .toList();
      }

      if (completedOnly) {
        games =
            games
                .where((game) => smartEventGameStatusIsCompleted(game.status))
                .toList();
      }

      if (minGameAverageElo != null) {
        games =
            games
                .where(
                  (game) =>
                      gameStructuredAverageRating(game) >= minGameAverageElo,
                )
                .toList();
      }
      if (maxGameAverageElo != null) {
        games =
            games.where((game) {
              final avg = gameStructuredAverageRating(game);
              return avg > 0 && avg <= maxGameAverageElo;
            }).toList();
      }

      final result = _deduplicateGames(games);
      result.sort(_compareCurrentSmartGames);

      final nextDay = await getCurrentSmartEventDay(
        liveOnly: liveOnly,
        requiresMove: requiresMove,
        completedOnly: completedOnly,
        minGameAverageElo: minGameAverageElo,
        before: normalizedDay,
        searchQuery: searchQuery,
        extraFilter: extraFilter,
      );

      return CurrentSmartEventDayPage(
        day: normalizedDay,
        games: result,
        nextDay: nextDay,
      );
    });
  }

  /// Get classical/standard games globally.
  Future<List<Games>> getClassicalGames({
    int limit = 30,
    int offset = 0,
  }) async {
    return handleApiCall(() async {
      debugPrint('===== GameRepository: Fetching classical games =====');

      final broadcastResponse = await supabase
          .from('group_broadcasts')
          .select('id')
          .inFilter('time_control', _classicalTimeControlValues)
          .order('date_start', ascending: false, nullsFirst: false)
          .range(offset, offset + 79);

      final broadcastIds =
          (broadcastResponse as List)
              .map((row) => row['id'] as String?)
              .whereType<String>()
              .toList();

      if (broadcastIds.isEmpty) return <Games>[];

      final tourIds = <String>[];
      for (final chunk in _chunks(broadcastIds, 40)) {
        final tourResponse = await supabase
            .from('tours')
            .select('id')
            .inFilter('group_broadcast_id', chunk);
        tourIds.addAll(
          (tourResponse as List)
              .map((row) => row['id'] as String?)
              .whereType<String>(),
        );
      }

      if (tourIds.isEmpty) return <Games>[];

      final collected = <Games>[];
      for (final chunk in _chunks(tourIds, 40)) {
        final response = await supabase
            .from('games')
            .select(_gameListSelectColumns)
            .inFilter('tour_id', chunk)
            .eq(kGameIsMirrorColumn, false)
            .order('date_start', ascending: false, nullsFirst: false)
            .order('last_move_time', ascending: false, nullsFirst: false)
            .limit(limit);

        final games = await _decodeGameRows(response as List);
        collected.addAll(games.where(_isClassicalTimeControl));
      }

      collected.sort((a, b) {
        final aDate = a.lastMoveTime ?? a.gameDay ?? a.dateStart ?? DateTime(0);
        final bDate = b.lastMoveTime ?? b.gameDay ?? b.dateStart ?? DateTime(0);
        return bDate.compareTo(aDate);
      });

      return _deduplicateGames(collected).take(limit).toList();
    });
  }

  bool _isClassicalTimeControl(Games game) {
    final normalized = game.timeControl?.trim().toLowerCase();
    return normalized == 'standard' || normalized == 'classical';
  }

  /// Get LIVE games (status = '*') - highest priority in For You
  /// These are ongoing games with recent activity
  Future<List<Games>> getLiveGames({int limit = 30, int offset = 0}) async {
    return handleApiCall(() async {
      debugPrint('===== GameRepository: Fetching LIVE games =====');

      // Order by date_start first to group games by day, then by last_move_time
      final response = await supabase
          .from('games')
          .select(_gameListSelectColumns)
          .eq('status', '*')
          .eq(kGameIsMirrorColumn, false)
          .order('date_start', ascending: false, nullsFirst: false)
          .order('last_move_time', ascending: false, nullsFirst: false)
          .range(offset, offset + limit - 1);

      final games = await _decodeGameRows(response as List);

      debugPrint(
        '===== GameRepository: Fetched ${games.length} LIVE games =====',
      );

      return games;
    });
  }

  /// Get countryman games with minimum ELO filter.
  /// Shows games where at least one player from the country has rating >= minElo.
  ///
  /// The caller is responsible for pagination. This method fetches exactly
  /// `limit` games starting at `offset` with server-side ELO filtering.
  /// Returns: (filteredGames, rawGamesFetched).
  Future<({List<Games> games, int rawFetched})>
  getCountrymanGamesWithMinEloAndRawCount({
    required String countryCode,
    int minElo = 2300,
    int limit = 20,
    int rawOffset = 0,
  }) async {
    return handleApiCall(() async {
      final normalizedCode = _normalizeCountryCode(countryCode);
      debugPrint(
        '===== GameRepository: Fetching countryman games (ELO >= $minElo) for countryCode="$normalizedCode", limit=$limit, rawOffset=$rawOffset =====',
      );

      // Order by date_start first to group games by day, then by last_move_time
      // This ensures all games from today appear together, even if some have NULL last_move_time
      final response = await supabase
          .from('games')
          .select(_gameListSelectColumns)
          .contains('player_feds', [normalizedCode])
          .gte('player_max_rating', minElo)
          .eq(kGameIsMirrorColumn, false)
          .order('date_start', ascending: false, nullsFirst: false)
          .order('last_move_time', ascending: false, nullsFirst: false)
          .range(rawOffset, rawOffset + limit - 1);

      final rawCount = (response as List).length;
      debugPrint('===== GameRepository: Raw response count: $rawCount =====');

      final games = await _decodeGameRows(response as List);

      debugPrint('===== GameRepository: Decoded ${games.length} games =====');

      return (games: games, rawFetched: rawCount);
    });
  }

  /// Get countryman games with minimum ELO filter (simple version).
  /// For backwards compatibility - just returns filtered games.
  Future<List<Games>> getCountrymanGamesWithMinElo({
    required String countryCode,
    int minElo = 2300,
    int limit = 50,
    int offset = 0,
  }) async {
    final result = await getCountrymanGamesWithMinEloAndRawCount(
      countryCode: countryCode,
      minElo: minElo,
      limit: limit,
      rawOffset: offset,
    );
    return result.games;
  }

  /// Get live games for specific players (favorited players who are currently playing)
  Future<List<Games>> getLiveGamesForPlayers({
    required List<String> fideIds,
    int limit = 20,
  }) async {
    return handleApiCall(() async {
      final fideIdInts = _parseFideIds(fideIds);
      if (fideIdInts.isEmpty) return <Games>[];

      debugPrint(
        '===== GameRepository: Fetching LIVE games for ${fideIdInts.length} players =====',
      );

      // Order by date_start first to group games by day, then by last_move_time
      final response = await supabase
          .from('games')
          .select(_gameListSelectColumns)
          .eq('status', '*')
          .overlaps('player_fide_ids', fideIdInts)
          .eq(kGameIsMirrorColumn, false)
          .order('date_start', ascending: false, nullsFirst: false)
          .order('last_move_time', ascending: false, nullsFirst: false)
          .limit(limit);

      final games = await _decodeGameRows(response as List);

      debugPrint(
        '===== GameRepository: Fetched ${games.length} LIVE games for players =====',
      );

      return games;
    });
  }

  /// Get live games for favorited events
  Future<List<Games>> getLiveGamesForEvents({
    required List<String> eventIds,
    int limit = 20,
  }) async {
    return handleApiCall(() async {
      if (eventIds.isEmpty) return <Games>[];

      debugPrint(
        '===== GameRepository: Fetching LIVE games for ${eventIds.length} events =====',
      );

      // Order by date_start first to group games by day, then by last_move_time
      final response = await supabase
          .from('games')
          .select(_gameListSelectColumns)
          .eq('status', '*')
          .inFilter('tour_id', eventIds)
          .eq(kGameIsMirrorColumn, false)
          .order('date_start', ascending: false, nullsFirst: false)
          .order('last_move_time', ascending: false, nullsFirst: false)
          .limit(limit);

      final games = await _decodeGameRows(response as List);

      debugPrint(
        '===== GameRepository: Fetched ${games.length} LIVE games for events =====',
      );

      return games;
    });
  }

  /// Get top board games from a specific tournament (highest ELO players)
  /// Used to fill up the "For You" feed when there aren't enough personalized games
  Future<List<Games>> getTopBoardGamesByTourId({
    required String tourId,
    int limit = 4,
    Set<String>? excludeGameIds,
  }) async {
    return handleApiCall(() async {
      debugPrint(
        '===== GameRepository: Fetching top $limit board games for tour $tourId =====',
      );

      // Fetch more games than needed since we sort by ELO in Dart
      final response = await supabase
          .from('games')
          .select(_gameListSelectColumns)
          .eq('tour_id', tourId)
          .order(
            'board_nr',
            ascending: true,
          ) // Lower board number = higher boards
          .limit(limit * 3); // Fetch extra for filtering

      var games = await _decodeGameRows(response as List);

      // Exclude games already in the feed
      if (excludeGameIds != null && excludeGameIds.isNotEmpty) {
        games = games.where((g) => !excludeGameIds.contains(g.id)).toList();
      }

      // Sort by max ELO (highest first) - top boards have highest rated players
      games.sort((a, b) {
        final maxEloA =
            a.players
                ?.map((p) => p.rating)
                .fold<int>(0, (max, r) => r > max ? r : max) ??
            0;
        final maxEloB =
            b.players
                ?.map((p) => p.rating)
                .fold<int>(0, (max, r) => r > max ? r : max) ??
            0;
        return maxEloB.compareTo(maxEloA);
      });

      final result = games.take(limit).toList();

      debugPrint(
        '===== GameRepository: Fetched ${result.length} top board games for tour $tourId =====',
      );

      return result;
    });
  }

  /// `get_for_you_favorite_player_counts` is granted to `authenticated` only
  /// (guests are anonymous users, so they qualify). Without a session the
  /// call reaches PostgREST as anon and fails with "permission denied", once
  /// per live refresh (CHESSEVER-1PR/1WM/1WN); a reader without a session
  /// has no favourites to count anyway.
  bool get _hasSignedInSession => supabase.auth.currentSession != null;

  /// `get_for_you_top_games` is granted to anon as well (migration
  /// `20261218150000_for_you_rpcs_anon_grant`), so chessever.com's signed-out
  /// visitor reads the same rows as a signed-in reader.
  Future<Map<String, List<Games>>> getForYouTopGamesByEventIds({
    required List<String> eventIds,
    int boardsPerEvent = 4,
  }) async {
    if (eventIds.isEmpty) {
      return <String, List<Games>>{};
    }

    return handleApiCall(() async {
      final response = await supabase.rpc(
        'get_for_you_top_games',
        params: {'p_event_ids': eventIds, 'p_boards_per_event': boardsPerEvent},
      );

      final gamesByEvent = <String, List<Games>>{};
      for (final item in response as List) {
        final row = Map<String, dynamic>.from(item as Map);
        final eventId = row['event_id'] as String?;
        if (eventId == null || eventId.isEmpty) continue;

        try {
          gamesByEvent
              .putIfAbsent(eventId, () => <Games>[])
              .add(Games.fromJson(row));
        } catch (e) {
          debugPrint('[GameRepository] Skipping malformed top game row: $e');
        }
      }

      return {
        for (final entry in gamesByEvent.entries)
          entry.key: _deduplicateGames(entry.value),
      };
    });
  }

  /// The boards in play in [tourIds]: a move within [activeSince] and a
  /// live status. Only ids, tours and rounds, so the For You live check can
  /// run every few seconds while the feed is on screen.
  Future<List<({String gameId, String tourId, String roundId})>>
  getForYouLiveBoardRefs({
    required List<String> tourIds,
    required DateTime activeSince,
    int limit = 500,
  }) async {
    if (tourIds.isEmpty) {
      return const <({String gameId, String tourId, String roundId})>[];
    }
    return handleApiCall(() async {
      final response = await supabase
          .from('games')
          .select('id, tour_id, round_id')
          .inFilter('tour_id', tourIds)
          .eq(kGameIsMirrorColumn, false)
          .inFilter('status', smartEventLiveGameStatuses)
          .gte('last_move_time', activeSince.toUtc().toIso8601String())
          .not('last_move', 'is', null)
          .neq('last_move', '')
          .limit(limit);
      return <({String gameId, String tourId, String roundId})>[
        for (final row in response as List)
          if (row case {
            'id': final String gameId,
            'tour_id': final String tourId,
          })
            (
              gameId: gameId,
              tourId: tourId,
              roundId: (row['round_id'] as String?) ?? '',
            ),
      ];
    });
  }

  /// Returns matching favorite-player FIDE IDs for each For You event in one batched RPC.
  Future<Map<String, List<int>>> getForYouFavoritePlayerFideIdsByEventIds({
    required List<String> eventIds,
    required List<int> favoriteFideIds,
  }) async {
    if (eventIds.isEmpty || favoriteFideIds.isEmpty || !_hasSignedInSession) {
      return <String, List<int>>{};
    }

    return handleApiCall(() async {
      final response = await supabase.rpc(
        'get_for_you_favorite_player_counts',
        params: {'p_event_ids': eventIds, 'p_fide_ids': favoriteFideIds},
      );

      final matchesByEventId = <String, List<int>>{};
      for (final item in response as List) {
        final json = Map<String, dynamic>.from(item as Map);
        final eventId = json['event_id'] as String?;
        if (eventId == null || eventId.isEmpty) continue;

        final fideIds =
            (json['fide_ids'] as List? ?? const [])
                .map(_parseRpcInt)
                .whereType<int>()
                .toSet()
                .toList()
              ..sort();
        matchesByEventId[eventId] = fideIds;
      }

      return matchesByEventId;
    });
  }

  /// Search games using the precomputed `search` tokens column.
  ///
  /// The `games.search` column contains normalized tokens (players, events,
  /// openings, ECO codes, countries, common move strings, etc). This query
  /// matches games that contain all provided tokens.
  Future<List<Games>> searchGamesBySearchTermsPaginated({
    required List<String> terms,
    int limit = 30,
    int offset = 0,
    String? status,
  }) async {
    return handleApiCall(() async {
      final normalizedTerms =
          terms
              .map((t) => t.trim().toLowerCase())
              .where((t) => t.isNotEmpty)
              .toList();

      if (normalizedTerms.isEmpty) return <Games>[];

      // Build filter chain first (must come before transform operations)
      var query = supabase
          .from('games')
          .select(_gameListSelectColumns)
          .contains('search', normalizedTerms)
          .eq(kGameIsMirrorColumn, false);

      if (status != null && status.isNotEmpty) {
        query = query.eq('status', status);
      }

      // Transform operations (order, range) come after filters
      // Order by date_start first to group games by day, then by last_move_time
      final response = await query
          .order('date_start', ascending: false, nullsFirst: false)
          .order('last_move_time', ascending: false, nullsFirst: false)
          .range(offset, offset + limit - 1);

      final games = await _decodeGameRows(response as List);
      return games;
    });
  }

  /// Search games using flexible text matching on the `name` column.
  /// The `name` column contains "WhitePlayer - BlackPlayer" format.
  /// This uses ILIKE for partial matching (e.g., "carlsen" matches "Carlsen, Magnus").
  ///
  /// Optionally filter by country using the `players` JSONB column.
  Future<List<Games>> searchGamesFlexible({
    required String query,
    String? countryCode,
    int limit = 30,
    int offset = 0,
  }) async {
    return handleApiCall(() async {
      final trimmedQuery = query.trim();
      if (trimmedQuery.isEmpty && countryCode == null) return <Games>[];

      debugPrint(
        '[GameRepository] searchGamesFlexible: query="$trimmedQuery", countryCode=$countryCode, limit=$limit, offset=$offset',
      );

      // Build the query with ILIKE on the name column
      var dbQuery = supabase
          .from('games')
          .select(_gameListSelectColumns)
          .eq(kGameIsMirrorColumn, false);

      // If we have a text query, use ILIKE on the name column
      if (trimmedQuery.isNotEmpty) {
        dbQuery = dbQuery.ilike('name', '%$trimmedQuery%');
      }

      // If we have a country filter, add it
      if (countryCode != null && countryCode.isNotEmpty) {
        dbQuery = dbQuery.contains('player_feds', [
          _normalizeCountryCode(countryCode),
        ]);
      }

      // Order by date_start first to group games by day, then by last_move_time
      final response = await dbQuery
          .order('date_start', ascending: false, nullsFirst: false)
          .order('last_move_time', ascending: false, nullsFirst: false)
          .range(offset, offset + limit - 1);

      final rawCount = (response as List).length;
      debugPrint('[GameRepository] searchGamesFlexible: got $rawCount results');

      final games = await _decodeGameRows(response);
      return games;
    });
  }

  /// Search games for a specific country with optional text query.
  /// Returns games where at least one player is from the country AND
  /// optionally matches the search query.
  Future<List<Games>> searchCountrymenGames({
    required String countryCode,
    String? query,
    int limit = 30,
    int offset = 0,
  }) async {
    return handleApiCall(() async {
      final normalizedCode = _normalizeCountryCode(countryCode);
      debugPrint(
        '[GameRepository] searchCountrymenGames: country=$normalizedCode, query=$query',
      );

      var dbQuery = supabase
          .from('games')
          .select(_gameSummarySelectColumns)
          .contains('player_feds', [normalizedCode])
          .eq(kGameIsMirrorColumn, false);

      // Add text search if query provided (searches player names, ECO code, and opening name)
      if (query != null && query.trim().isNotEmpty) {
        dbQuery = dbQuery.or(
          'name.ilike.%${query.trim()}%,eco.ilike.%${query.trim()}%,opening_name.ilike.%${query.trim()}%',
        );
      }

      // Order by date_start first to group games by day, then by last_move_time
      final response = await dbQuery
          .order('date_start', ascending: false, nullsFirst: false)
          .order('last_move_time', ascending: false, nullsFirst: false)
          .range(offset, offset + limit - 1);

      debugPrint(
        '[GameRepository] searchCountrymenGames: raw results = ${(response as List).length}',
      );

      final games = await _decodeGameRows(response);

      return games;
    });
  }

  /// Search games for favorite players with optional text query.
  /// First filters by FIDE IDs (indexed), then applies text search.
  Future<List<Games>> searchFavoritesGames({
    required List<String> fideIds,
    required List<String> playerNames,
    String? query,
    int limit = 30,
    int offset = 0,
  }) async {
    return handleApiCall(() async {
      debugPrint(
        '[GameRepository] searchFavoritesGames: fideIds=${fideIds.length}, query=$query, offset=$offset',
      );

      final fideIdInts = _parseFideIds(fideIds);
      if (fideIdInts.isEmpty) return <Games>[];

      var dbQuery = supabase
          .from('games')
          .select(_gameListSelectColumns)
          .overlaps('player_fide_ids', fideIdInts)
          .eq(kGameIsMirrorColumn, false);

      // Add text search if query provided (searches player names, ECO code, and opening name)
      if (query != null && query.trim().isNotEmpty) {
        dbQuery = dbQuery.or(
          'name.ilike.%${query.trim()}%,eco.ilike.%${query.trim()}%,opening_name.ilike.%${query.trim()}%',
        );
      }

      // Order and paginate
      final response = await dbQuery
          .order('date_start', ascending: false, nullsFirst: false)
          .order('last_move_time', ascending: false, nullsFirst: false)
          .range(offset, offset + limit - 1);

      debugPrint(
        '[GameRepository] searchFavoritesGames: results = ${(response as List).length}',
      );

      final games = await _decodeGameRows(response as List);

      return games;
    });
  }

  /// Get games from multiple tour IDs (for fetching all current events' games)
  /// Returns games ordered by last_move_time descending
  Future<List<Games>> getGamesFromTourIds({
    required List<String> tourIds,
    int limit = 500,
    int offset = 0,
  }) async {
    if (tourIds.isEmpty) {
      return <Games>[];
    }

    debugPrint(
      '[GameRepository] Fetching games from ${tourIds.length} tour IDs (limit: $limit, offset: $offset)',
    );

    try {
      // Use inFilter for multiple tour IDs
      // Order by date_start first to group games by day, then by last_move_time
      final response = await supabase
          .from('games')
          .select(_gameListSelectColumns)
          .inFilter('tour_id', tourIds)
          .eq(kGameIsMirrorColumn, false)
          .order('date_start', ascending: false, nullsFirst: false)
          .order('last_move_time', ascending: false, nullsFirst: false)
          .range(offset, offset + limit - 1);

      final responseList = response as List<dynamic>;

      if (responseList.isEmpty) {
        debugPrint(
          '[GameRepository] Empty response from getGamesFromTourIds query',
        );
        return <Games>[];
      }

      final games = await _decodeGameRows(responseList);

      debugPrint(
        '[GameRepository] Fetched ${games.length} games from current events',
      );

      return games;
    } catch (e) {
      debugPrint('[GameRepository] Error in getGamesFromTourIds: $e');
      return <Games>[];
    }
  }

  /// Resolve the best tour to open for an event group.
  ///
  /// Priority:
  /// 1) live games with moves
  /// 2) most recently moved game
  /// 3) most recently started round
  /// 4) nearest upcoming round when nothing started yet
  ///
  /// The four `limit(1)` lookups are sent together and read in that priority
  /// order, so opening an event waits one round trip instead of up to four.
  /// The answer is the one the lookups gave one after another: the first
  /// lookup with a tour wins, and a failed lookup ends the search with null
  /// only when no lookup ahead of it found a tour.
  Future<String?> getMostRelevantTourId({required List<String> tourIds}) async {
    if (tourIds.isEmpty) return null;

    try {
      final nowIso = DateTime.now().toUtc().toIso8601String();
      final lookups = <Future<List<Map<String, dynamic>>>>[
        supabase
            .from('games')
            .select('tour_id,last_move_time,date_start')
            .inFilter('tour_id', tourIds)
            .eq(kGameIsMirrorColumn, false)
            .inFilter('status', ['*', 'ongoing'])
            .not('last_move_time', 'is', null)
            .order('last_move_time', ascending: false, nullsFirst: false)
            .order('date_start', ascending: false, nullsFirst: false)
            .limit(1),
        supabase
            .from('games')
            .select('tour_id,last_move_time,date_start')
            .inFilter('tour_id', tourIds)
            .eq(kGameIsMirrorColumn, false)
            .not('last_move_time', 'is', null)
            .order('last_move_time', ascending: false, nullsFirst: false)
            .limit(1),
        supabase
            .from('rounds')
            .select('tour_id,starts_at,tours!inner(is_mirror)')
            .inFilter('tour_id', tourIds)
            .eq('tours.is_mirror', false)
            .not('starts_at', 'is', null)
            .lte('starts_at', nowIso)
            .order('starts_at', ascending: false)
            .limit(1),
        supabase
            .from('rounds')
            .select('tour_id,starts_at,tours!inner(is_mirror)')
            .inFilter('tour_id', tourIds)
            .eq('tours.is_mirror', false)
            .not('starts_at', 'is', null)
            .gte('starts_at', nowIso)
            .order('starts_at', ascending: true)
            .limit(1),
      ];
      // Every lookup settles before any is read, so none can surface as an
      // unhandled error once the answer is known.
      final settled = await Future.wait([
        for (final lookup in lookups)
          lookup.then<({List<Map<String, dynamic>> rows, Object? error})>(
            (rows) => (rows: rows, error: null),
            onError:
                (Object e) => (rows: const <Map<String, dynamic>>[], error: e),
          ),
      ]);

      for (final result in settled) {
        if (result.error != null) {
          debugPrint(
            '[GameRepository] Error in getMostRelevantTourId: ${result.error}',
          );
          return null;
        }
        if (result.rows.isNotEmpty) {
          final id = result.rows.first['tour_id'];
          if (id is String && id.isNotEmpty) {
            return id;
          }
        }
      }
      return null;
    } catch (e) {
      debugPrint('[GameRepository] Error in getMostRelevantTourId: $e');
      return null;
    }
  }

  Future<Map<String, DateTime>> getLatestLastMoveTimesByRoundIds(
    List<String> roundIds,
  ) async {
    if (roundIds.isEmpty) return <String, DateTime>{};

    return handleApiCall(() async {
      final response = await supabase
          .from('games')
          .select('round_id,last_move_time')
          .inFilter('round_id', roundIds)
          .not('last_move_time', 'is', null)
          .order('last_move_time', ascending: false, nullsFirst: false);

      final latestByRoundId = <String, DateTime>{};
      for (final row in response as List) {
        final roundId = row['round_id'] as String?;
        final lastMoveTimeRaw = row['last_move_time'] as String?;
        if (roundId == null || roundId.isEmpty || lastMoveTimeRaw == null) {
          continue;
        }
        latestByRoundId.putIfAbsent(
          roundId,
          () => DateTime.parse(lastMoveTimeRaw),
        );
      }

      return latestByRoundId;
    });
  }

  /// Compact RPC used by mobile: map `settings.live_round_ids` to event IDs
  /// that still have fresh board activity inside [staleAfterSeconds].
  ///
  /// Called with an empty list too: the RPC also returns events between the
  /// games of a match (`live_between_games_group_broadcast_ids`), which does
  /// not depend on the settings row at all.
  Future<List<String>> getStrictLiveGroupBroadcastIds({
    required List<String> liveRoundIds,
    int staleAfterSeconds = 7200,
  }) async {
    return handleApiCall(() async {
      final response = await supabase.rpc(
        'get_strict_live_group_broadcast_ids',
        params: {
          'p_live_round_ids': liveRoundIds,
          'p_stale_after_seconds': staleAfterSeconds,
        },
      );

      return parseStrictLiveGroupBroadcastIds(response);
    });
  }

  /// Events that currently have an unfinished game with a recent move.
  ///
  /// Matches the Live collection / Live filter: status `*` / `ongoing` /
  /// `live`, a real last move, and `last_move_time` inside
  /// [staleAfterSeconds] (8 hours, same window as smart Live games).
  /// When [eventIds] is given, tours for those events are resolved first so
  /// homepage rows are not lost in an unscoped 2k-row slice of `games`.
  Future<List<String>> getGroupBroadcastIdsWithLiveGames({
    List<String>? eventIds,
    int staleAfterSeconds = 28800,
  }) async {
    return handleApiCall(() async {
      final cutoff =
          DateTime.now()
              .toUtc()
              .subtract(Duration(seconds: staleAfterSeconds))
              .toIso8601String();
      final requestedEventIds = eventIds?.where((id) => id.isNotEmpty).toSet();
      final tourToEvent = <String, String>{};

      if (requestedEventIds != null && requestedEventIds.isNotEmpty) {
        for (final chunk in _chunks(
          requestedEventIds.toList(growable: false),
          40,
        )) {
          final tours = await supabase
              .from('tours')
              .select('id, group_broadcast_id')
              .inFilter('group_broadcast_id', chunk);
          for (final row in tours as List) {
            final tourId = row['id'] as String?;
            final eventId = row['group_broadcast_id'] as String?;
            if (tourId == null || tourId.isEmpty) continue;
            if (eventId == null || eventId.isEmpty) continue;
            tourToEvent[tourId] = eventId;
          }
        }
        if (tourToEvent.isEmpty) return const <String>[];
      }

      final liveTourIds = <String>{};
      Future<void> collectLiveTourIds({List<String>? tourIdChunk}) async {
        var query = supabase
            .from('games')
            .select('tour_id, last_move')
            .inFilter('status', const ['*', 'ongoing', 'live'])
            .gte('last_move_time', cutoff)
            .not('last_move_time', 'is', null)
            .not('tour_id', 'is', null)
            .not('last_move', 'is', null)
            .neq('last_move', '');
        if (tourIdChunk != null) {
          query = query.inFilter('tour_id', tourIdChunk);
        }
        final response = await query
            .order('last_move_time', ascending: false, nullsFirst: false)
            .limit(tourIdChunk == null ? 2000 : 4000);
        for (final row in response as List) {
          final tourId = row['tour_id'] as String?;
          final lastMove = row['last_move'] as String?;
          if (tourId == null || tourId.isEmpty) continue;
          if (lastMove == null || lastMove.trim().isEmpty) continue;
          liveTourIds.add(tourId);
        }
      }

      if (tourToEvent.isEmpty) {
        await collectLiveTourIds();
      } else {
        for (final chunk in _chunks(
          tourToEvent.keys.toList(growable: false),
          40,
        )) {
          await collectLiveTourIds(tourIdChunk: chunk);
        }
      }
      if (liveTourIds.isEmpty) return const <String>[];

      if (tourToEvent.isNotEmpty) {
        return liveTourIds
            .map((tourId) => tourToEvent[tourId])
            .whereType<String>()
            .toSet()
            .toList(growable: false);
      }

      final broadcastIds = <String>{};
      for (final chunk in _chunks(liveTourIds.toList(growable: false), 40)) {
        final tours = await supabase
            .from('tours')
            .select('group_broadcast_id')
            .inFilter('id', chunk);
        for (final row in tours as List) {
          final id = row['group_broadcast_id'] as String?;
          if (id == null || id.isEmpty) continue;
          broadcastIds.add(id);
        }
      }
      return broadcastIds.toList(growable: false);
    });
  }

  /// The newest move of every event that has an unfinished game with a move
  /// inside [within], with the event's time control.
  ///
  /// This is the board-level evidence behind "live", read straight from
  /// `games`, so it holds for every source that writes boards: the Lichess
  /// pull (data hub) and our own broadcasting service alike. The settings
  /// ledger (`settings.live_*_ids`) is written only by the data hub, and an
  /// event streamed by the broadcasting service (Speed Chess Championship)
  /// drops out of it between games. `isEventLiveFromGameActivity` applies
  /// the per-time-control window. Tours already in [tours] are not looked up
  /// again, so a repeated read is one request.
  Future<LiveGameActivity> getLiveGameActivityByEvent({
    Duration within = const Duration(hours: 2),
    LiveTourDirectory? tours,
  }) async {
    final directory = tours ?? LiveTourDirectory();
    return handleApiCall(() async {
      final cutoff = DateTime.now().toUtc().subtract(within).toIso8601String();
      final response = await supabase
          .from('games')
          .select('tour_id, last_move, last_move_time')
          .inFilter('status', const ['*', 'ongoing', 'live'])
          .gte('last_move_time', cutoff)
          .not('last_move_time', 'is', null)
          .not('tour_id', 'is', null)
          .not('last_move', 'is', null)
          .neq('last_move', '')
          .order('last_move_time', ascending: false, nullsFirst: false)
          .limit(2000);
      final latestByTour = <String, DateTime>{};
      for (final row in response as List) {
        final tourId = row['tour_id'] as String?;
        final lastMove = (row['last_move'] as String?)?.trim() ?? '';
        final at = _tryParseRepositoryDateTime(row['last_move_time']);
        if (tourId == null || tourId.isEmpty || lastMove.isEmpty) continue;
        if (at == null) continue;
        final known = latestByTour[tourId];
        if (known == null || at.isAfter(known)) latestByTour[tourId] = at;
      }
      if (latestByTour.isEmpty) return const LiveGameActivity();

      final eventByTour = <String, String>{};
      final unknownTours = [
        for (final tourId in latestByTour.keys)
          if (directory[tourId] == null) tourId,
      ];
      for (final chunk in _chunks(unknownTours, 40)) {
        final rows = await supabase
            .from('tours')
            .select('id, group_broadcast_id')
            .inFilter('id', chunk);
        for (final row in rows as List) {
          final tourId = row['id'] as String?;
          final eventId = row['group_broadcast_id'] as String?;
          if (tourId == null || eventId == null || eventId.isEmpty) continue;
          eventByTour[tourId] = eventId;
        }
      }
      final newTimeControls = <String, String?>{};
      final newEvents = eventByTour.values.toSet().toList();
      for (final chunk in _chunks(newEvents, 40)) {
        final events = await supabase
            .from('group_broadcasts')
            .select('id, time_control')
            .inFilter('id', chunk);
        for (final row in events as List) {
          final id = row['id'] as String?;
          if (id == null || id.isEmpty) continue;
          newTimeControls[id] = row['time_control'] as String?;
        }
      }
      eventByTour.forEach(
        (tourId, eventId) => directory.remember(
          tourId,
          eventId: eventId,
          timeControl: newTimeControls[eventId],
        ),
      );

      final latestByEvent = <String, DateTime>{};
      final timeControls = <String, String?>{};
      latestByTour.forEach((tourId, at) {
        final tour = directory[tourId];
        if (tour == null) return;
        timeControls[tour.eventId] = tour.timeControl;
        final known = latestByEvent[tour.eventId];
        if (known == null || at.isAfter(known)) {
          latestByEvent[tour.eventId] = at;
        }
      });
      return LiveGameActivity(
        latestMoveByEvent: latestByEvent,
        timeControlByEvent: timeControls,
      );
    });
  }

  /// Get games for "For You" event cards
  /// Current round = live games with moves, else most recently played,
  /// else earliest upcoming round when nothing has started yet.
  Future<List<Games>> getForYouEventGames({
    required List<String> tourIds,
    int neededCount = 4,
  }) async {
    if (tourIds.isEmpty) return <Games>[];

    try {
      // Step 1: Check for live games first - their round is the "current" round
      final liveResponse = await supabase
          .from('games')
          .select('round_id, last_move_time, date_start')
          .inFilter('tour_id', tourIds)
          .eq(kGameIsMirrorColumn, false)
          .inFilter('status', ['*', 'ongoing'])
          .not('last_move_time', 'is', null)
          .order('last_move_time', ascending: false, nullsFirst: false)
          .order('date_start', ascending: false, nullsFirst: false)
          .limit(1);

      Set<String> currentRoundIds = {};

      if (liveResponse.isNotEmpty) {
        // Live games exist - use the most recently active live round
        final liveRoundId = liveResponse.first['round_id'];
        if (liveRoundId is String && liveRoundId.isNotEmpty) {
          currentRoundIds = {liveRoundId};
          debugPrint(
            '[GameRepository] ForYou: Found live round: $currentRoundIds',
          );
        }
      }

      if (currentRoundIds.isEmpty) {
        // No live games - find most recently played round (by last_move_time)
        final recentResponse = await supabase
            .from('games')
            .select('round_id')
            .inFilter('tour_id', tourIds)
            .eq(kGameIsMirrorColumn, false)
            .not('last_move_time', 'is', null)
            .order('last_move_time', ascending: false)
            .limit(1);

        if (recentResponse.isNotEmpty) {
          currentRoundIds.add(recentResponse.first['round_id'] as String);
          debugPrint(
            '[GameRepository] ForYou: Most recent round: $currentRoundIds',
          );
        }
      }

      if (currentRoundIds.isEmpty) {
        // No games played yet - use the earliest upcoming round (by starts_at)
        final nowIso = DateTime.now().toUtc().toIso8601String();
        List<dynamic>? roundResponse;
        try {
          roundResponse = await supabase
              .from('rounds')
              .select('id, starts_at, tours!inner(is_mirror)')
              .inFilter('tour_id', tourIds)
              .eq('tours.is_mirror', false)
              .not('starts_at', 'is', null)
              .gte('starts_at', nowIso)
              .order('starts_at', ascending: true)
              .limit(1);
        } catch (e) {
          debugPrint(
            '[GameRepository] ForYou: Failed to load upcoming rounds ($e)',
          );
        }

        if (roundResponse != null && roundResponse.isNotEmpty) {
          final roundId = roundResponse.first['id'];
          if (roundId is String && roundId.isNotEmpty) {
            currentRoundIds.add(roundId);
            debugPrint(
              '[GameRepository] ForYou: Earliest upcoming round: $currentRoundIds',
            );
          }
        }
      }

      if (currentRoundIds.isEmpty) return <Games>[];

      // Step 2: Fetch games from current round(s), ordered by ELO
      final gamesResponse = await supabase
          .from('games')
          .select(_gameListSelectColumns)
          .inFilter('round_id', currentRoundIds.toList())
          .order('player_max_rating', ascending: false, nullsFirst: false)
          .limit(neededCount + 4);

      final games = <Games>[];
      if (gamesResponse.isNotEmpty) {
        games.addAll(await _decodeGameRows(gamesResponse));
      }

      return games;
    } catch (e) {
      debugPrint('[GameRepository] Error in getForYouEventGames: $e');
      return <Games>[];
    }
  }

  /// Get top live games globally, ordered by recency.
  /// With [activeSince], fetch Home previews for games with a recent move.
  Future<List<Games>> getTopLiveGames({
    int limit = 200,
    DateTime? activeSince,
  }) async {
    return handleApiCall(() async {
      var query = supabase
          .from('games')
          .select(
            activeSince == null
                ? _gameListSelectColumns
                : _gameSummarySelectColumns,
          )
          .eq(kGameIsMirrorColumn, false);
      if (activeSince == null) {
        query = query.eq('status', '*');
      } else {
        query = query
            .inFilter('status', smartEventLiveGameStatuses)
            .gte('last_move_time', activeSince.toUtc().toIso8601String())
            .not('last_move', 'is', null)
            .neq('last_move', '');
      }
      final ordered =
          activeSince == null
              ? query.order('date_start', ascending: false, nullsFirst: false)
              : query;
      final response = await ordered
          .order('last_move_time', ascending: false, nullsFirst: false)
          .limit(limit);

      final games = await _decodeGameRows(response as List);
      return games;
    });
  }

  /// Every game the given player pairs have in the given rounds, as lean
  /// scalar rows (unplayed shells included). The signed-out For You row reads
  /// it once a minute to learn which live boards sit in a match-play round:
  /// a pair with 2+ games in one round. Swiss and team rounds get one row per
  /// pair back, which is the live board itself.
  Future<List<ForYouPairGameRef>> getForYouRoundPairGames(
    List<ForYouRoundPair> pairs,
  ) async {
    if (pairs.isEmpty) return const <ForYouPairGameRef>[];
    String quoted(String value) =>
        '"${value.replaceAll(r'\', r'\\').replaceAll('"', r'\"')}"';
    final clauses = <String>[];
    for (final pair in pairs) {
      final round = 'round_id.eq.${quoted(pair.roundId)}';
      if (pair.whiteFideId > 0 && pair.blackFideId > 0) {
        clauses.add(
          'and($round,player_fide_ids.cs.{${pair.whiteFideId},${pair.blackFideId}})',
        );
      } else {
        final white = quoted(pair.whiteName);
        final black = quoted(pair.blackName);
        clauses.add(
          'and($round,or(and(player_white.eq.$white,player_black.eq.$black),'
          'and(player_white.eq.$black,player_black.eq.$white)))',
        );
      }
    }
    return handleApiCall(() async {
      final response = await supabase
          .from('games')
          .select('id, round_id, player_fide_ids, player_white, player_black')
          .eq(kGameIsMirrorColumn, false)
          .or(clauses.join(','))
          .limit(500);
      return <ForYouPairGameRef>[
        for (final row in response as List)
          if (row case {'id': final String id, 'round_id': final String round})
            (
              id: id,
              roundId: round,
              fideIds: [
                for (final value in (row['player_fide_ids'] as List?) ?? [])
                  if (value is num) value.toInt(),
              ],
              whiteName: (row['player_white'] as String?) ?? '',
              blackName: (row['player_black'] as String?) ?? '',
            ),
      ];
    });
  }

  /// The most recently played games of [roundIds], newest first, up to
  /// [perRound] per round on average. Feeds the signed-out For You row of a
  /// match-play round with the games `get_for_you_top_games` would show.
  Future<List<Games>> getForYouRecentRoundGames({
    required List<String> roundIds,
    required int perRound,
  }) async {
    if (roundIds.isEmpty || perRound <= 0) return const <Games>[];
    return handleApiCall(() async {
      final response = await supabase
          .from('games')
          .select(_gameSummarySelectColumns)
          .inFilter('round_id', roundIds)
          .eq(kGameIsMirrorColumn, false)
          .not('last_move_time', 'is', null)
          .order('last_move_time', ascending: false)
          .limit(perRound * roundIds.length);
      return _decodeGameRows(response as List);
    });
  }

  /// Get distinct game dates for favorited players.
  /// Returns dates in descending order (most recent first).
  Future<List<DateTime>> getDistinctDatesForFavorites({
    required List<String> fideIds,
    int limit = 30,
    int offset = 0,
  }) async {
    return handleApiCall(() async {
      final fideIdInts = _parseFideIds(fideIds);
      if (fideIdInts.isEmpty) return <DateTime>[];

      debugPrint(
        '[GameRepository] getDistinctDatesForFavorites: fideIds=${fideIdInts.length}',
      );

      final response = await supabase.rpc(
        'get_distinct_dates_for_favorites',
        params: {
          'fide_ids': fideIdInts,
          'limit_count': limit,
          'offset_count': offset,
        },
      );

      final dates = <DateTime>[];

      for (final row in (response as List)) {
        final dateStr = row['date_start']?.toString();
        if (dateStr == null) continue;
        try {
          dates.add(DateTime.parse(dateStr));
        } catch (e) {
          debugPrint('[GameRepository] Error parsing date: $dateStr');
        }
      }

      final filteredDates = _filterOutFutureDates(dates);
      debugPrint(
        '[GameRepository] getDistinctDatesForFavorites: found ${filteredDates.length} dates',
      );
      return filteredDates;
    });
  }

  /// Get ALL games by FIDE IDs for a specific date.
  /// No pagination - returns all games for the date.
  Future<List<Games>> getGamesByFideIdsAndDate({
    required List<String> fideIds,
    required DateTime date,
    String? eco,
  }) async {
    return handleApiCall(() async {
      final fideIdInts = _parseFideIds(fideIds);
      if (fideIdInts.isEmpty) return <Games>[];

      final dateStr =
          '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
      final dayStartUtc = DateTime.utc(date.year, date.month, date.day);
      final nextDayUtc = dayStartUtc.add(const Duration(days: 1));
      // Match game_day first (PGN [Date], stable per round), then fall back
      // to last_move_time, then date_start. date_start is the broadcast
      // pairing-upload day and can drift several days from the round day on
      // pre-created multi-round broadcasts (e.g. GCT), so it is only used
      // when game_day and last_move_time are both null on the row.
      final dayFilter =
          'game_day.eq.$dateStr,'
          'and(game_day.is.null,last_move_time.gte.${dayStartUtc.toIso8601String()},last_move_time.lt.${nextDayUtc.toIso8601String()}),'
          'and(game_day.is.null,last_move_time.is.null,date_start.eq.$dateStr)';
      debugPrint(
        '[GameRepository] getGamesByFideIdsAndDate: fideIds=${fideIdInts.length}, date=$dateStr, eco=$eco',
      );

      // Fetch ALL games for this date (no limit)
      var dbQuery = supabase
          .from('games')
          .select(_gameListSelectColumns)
          .overlaps('player_fide_ids', fideIdInts)
          .eq(kGameIsMirrorColumn, false)
          .or(dayFilter);

      if (eco != null && eco.isNotEmpty) {
        dbQuery = dbQuery.eq('eco', eco);
      }

      final response = await dbQuery.order(
        'last_move_time',
        ascending: false,
        nullsFirst: false,
      );

      final games = await _decodeGameRows(response as List);

      debugPrint(
        '[GameRepository] getGamesByFideIdsAndDate: found ${games.length} games for $dateStr',
      );
      return games;
    });
  }

  /// Newest `game_day` for [countryCode] strictly older than [before], or the
  /// newest day on or before [today] when [before] is omitted.
  ///
  /// One-row query on purpose: ordering a federation's full history and then
  /// DISTINCT-ing it is what trips the statement timeout.
  @visibleForTesting
  Future<DateTime?> probeNewestCountryGameDay({
    required String countryCode,
    int minElo = 2000,
    DateTime? before,
    DateTime? today,
  }) async {
    final todayDay = today ?? DateTime.now().toUtc();
    final todayKey = formatSmartEventDay(todayDay);
    var query = supabase
        .from('games')
        .select('game_day')
        .contains('player_feds', [countryCode])
        .gte('player_max_rating', minElo)
        .eq(kGameIsMirrorColumn, false)
        .not('game_day', 'is', null)
        .lte('game_day', todayKey);
    if (before != null) {
      query = query.lt('game_day', formatSmartEventDay(before));
    }
    final response = await query
        .order('game_day', ascending: false, nullsFirst: false)
        .limit(1);
    return parseCountryGameDay(response);
  }

  /// Get distinct game dates for a country, newest first.
  ///
  /// Walks newest `game_day` values one at a time instead of calling
  /// `get_distinct_dates_for_country`, which times out on large federations.
  /// Pass [before] (the oldest date already in hand) to continue paging.
  Future<List<DateTime>> getDistinctDatesForCountry({
    required String countryCode,
    int minElo = 2000,
    int limit = 30,
    int offset = 0,
    DateTime? before,
  }) async {
    return handleApiCall(() async {
      final normalizedCode = _normalizeCountryCode(countryCode);
      debugPrint(
        '[GameRepository] getDistinctDatesForCountry: countryCode=$normalizedCode',
      );

      final dates = await walkNewestCountryDays(
        limit: limit,
        skip: offset,
        before: before,
        probe:
            (cursor) => probeNewestCountryGameDay(
              countryCode: normalizedCode,
              minElo: minElo,
              before: cursor,
            ),
      );

      final filteredDates = _filterOutFutureDates(dates);
      debugPrint(
        '[GameRepository] getDistinctDatesForCountry: found ${filteredDates.length} dates',
      );
      return filteredDates;
    });
  }

  List<DateTime> _filterOutFutureDates(List<DateTime> dates) {
    if (dates.isEmpty) return dates;
    final nowUtc = DateTime.now().toUtc();
    final todayUtc = DateTime.utc(nowUtc.year, nowUtc.month, nowUtc.day);
    return dates.where((date) {
      final dateUtc = DateTime.utc(date.year, date.month, date.day);
      return !dateUtc.isAfter(todayUtc);
    }).toList();
  }

  /// Get games by country for a specific date.
  ///
  /// Equality on `game_day` is what stays inside the statement timeout; the
  /// previous three-way OR over `game_day` / `last_move_time` / `date_start`
  /// plus unbounded PGN was both slower and a 1000-row silent cap. PGN is
  /// omitted so first paint is not waiting on movetext; the board hydrates
  /// it on open.
  Future<List<Games>> getGamesByCountryAndDate({
    required String countryCode,
    required DateTime date,
    int minElo = 2000,
    String? eco,
  }) async {
    return handleApiCall(() async {
      final normalizedCode = _normalizeCountryCode(countryCode);
      final dateStr = formatSmartEventDay(date);
      debugPrint(
        '[GameRepository] getGamesByCountryAndDate: countryCode=$normalizedCode, date=$dateStr, eco=$eco',
      );

      final rows = await _readAllRows((from, to) {
        dynamic dbQuery = supabase
            .from('games')
            .select(_gameSummarySelectColumns)
            .contains('player_feds', [normalizedCode])
            .eq(kGameIsMirrorColumn, false)
            .eq('game_day', dateStr)
            .gte('player_max_rating', minElo);
        if (eco != null && eco.isNotEmpty) {
          dbQuery = dbQuery.eq('eco', eco);
        }
        return dbQuery
            .order('last_move_time', ascending: false, nullsFirst: false)
            .order('id', ascending: true)
            .range(from, to);
      }, label: 'countrymen $normalizedCode on $dateStr');

      if (rows.isEmpty) return const <Games>[];

      final games = await _decodeGameRows(rows);

      debugPrint(
        '[GameRepository] getGamesByCountryAndDate: found ${games.length} games',
      );
      return games;
    });
  }
}

/// Turns PostgREST game rows into [Games], first occurrence of an id kept.
///
/// Native builds decode on a background isolate. The rows are already plain
/// JSON-shaped maps and lists, so they are sent as they are: the isolate
/// message copy is several times cheaper on the calling thread than
/// `json.encode`-ing every row there only for the worker to `json.decode` it
/// again (about 1.6 ms instead of 7 ms of UI-thread time for 1,000 rows).
/// The browser build has no isolates: `compute()` runs inline on the page
/// thread there, so it parses the rows directly. Same result and order on
/// both.
Future<List<Games>> _decodeGameRows(List<dynamic> rows) async {
  if (kIsWeb) return decodeGameRowsInline(rows);
  return compute(decodeGameRowsInline, rows);
}

/// Parses already-decoded game rows, first occurrence of an id kept. The
/// worker of [_decodeGameRows] on native builds and its inline path on web.
@visibleForTesting
List<Games> decodeGameRowsInline(List<dynamic> rows) {
  return _deduplicateGames([
    for (final row in rows) Games.fromJson(row as Map<String, dynamic>),
  ]);
}

/// Removes duplicate games by ID, keeping the first occurrence.
List<Games> _deduplicateGames(List<Games> games) {
  final seen = <String>{};
  return games.where((game) => seen.add(game.id)).toList();
}

/// Combines indexed FIDE matches with canonical-name matches from legacy rows.
///
/// A mixed event can contain both representations. Returning the FIDE result
/// early silently loses historical rounds whose generated id array is absent.
@visibleForTesting
List<Games> mergeEventPlayerGameQueryResults({
  Iterable<Games> byFide = const <Games>[],
  Iterable<Games> byName = const <Games>[],
}) {
  final byId = <String, Games>{};
  for (final game in <Games>[...byFide, ...byName]) {
    final id = game.id.trim();
    if (id.isNotEmpty) byId.putIfAbsent(id, () => game);
  }
  final merged = byId.values.toList(growable: false);
  merged.sort((a, b) {
    final byRound = a.roundId.compareTo(b.roundId);
    if (byRound != 0) return byRound;
    final aBoard = a.boardNr;
    final bBoard = b.boardNr;
    if (aBoard != null && bBoard != null && aBoard != bBoard) {
      return aBoard.compareTo(bBoard);
    }
    if (aBoard != null && bBoard == null) return -1;
    if (aBoard == null && bBoard != null) return 1;
    return a.id.compareTo(b.id);
  });
  return merged;
}

int _compareCurrentSmartGames(Games a, Games b) {
  final aDay = _currentSmartGameDay(a);
  final bDay = _currentSmartGameDay(b);
  final byDay = bDay.compareTo(aDay);
  if (byDay != 0) return byDay;

  final byAverageElo = gameStructuredAverageRating(
    b,
  ).compareTo(gameStructuredAverageRating(a));
  if (byAverageElo != 0) return byAverageElo;

  final byTopElo = _currentSmartGameTopElo(
    b,
  ).compareTo(_currentSmartGameTopElo(a));
  if (byTopElo != 0) return byTopElo;

  final aBoard = a.boardNr;
  final bBoard = b.boardNr;
  if (aBoard != null && bBoard != null) return aBoard.compareTo(bBoard);
  if (aBoard != null) return -1;
  if (bBoard != null) return 1;

  return a.id.compareTo(b.id);
}

DateTime _currentSmartGameDay(Games game) {
  final raw =
      game.lastMoveTime ?? game.gameDay ?? game.dateStart ?? DateTime(0);
  final local = raw.toLocal();
  return DateTime(local.year, local.month, local.day);
}

int _currentSmartGameTopElo(Games game) {
  final players = game.players;
  if (players == null || players.isEmpty) return 0;
  return players.fold<int>(
    0,
    (maxRating, player) =>
        player.rating > maxRating ? player.rating : maxRating,
  );
}

Iterable<List<T>> _chunks<T>(List<T> items, int size) sync* {
  for (var start = 0; start < items.length; start += size) {
    final end = start + size > items.length ? items.length : start + size;
    yield items.sublist(start, end);
  }
}

/// Ids of the rows [GameRepository.withKnockoutLegPgns] fills: every game,
/// without its PGN, of a pair that plays two or more games inside one
/// tiebreak, decider or time-control round.
List<String> knockoutLegGameIdsNeedingPgn(List<Games> games) {
  String? pairOf(Games game) {
    final players = game.players;
    if (players == null || players.length < 2) return null;
    String id(Player player) =>
        player.fideId > 0
            ? 'fide:${player.fideId}'
            : 'name:${player.name.trim().toLowerCase()}';
    final a = id(players[0]);
    final b = id(players[1]);
    if (a == b || a == 'name:' || b == 'name:') return null;
    return a.compareTo(b) < 0 ? '$a|$b' : '$b|$a';
  }

  const legRounds = {
    KnockoutLegKind.tiebreak,
    KnockoutLegKind.decider,
    KnockoutLegKind.timeControl,
  };
  KnockoutLegKind legKindOf(Games game) {
    final name = game.roundName?.trim() ?? '';
    final byName = parseKnockoutRoundName(name).legKind;
    if (name.isNotEmpty) return byName;
    return parseKnockoutRoundName(
      game.roundSlug.replaceAll(RegExp(r'[-_]+'), ' '),
    ).legKind;
  }

  final legKindByRound = <String, bool>{};
  final seen = <String>{};
  final pairs = <String>{};
  for (final game in games) {
    final isLegRound = legKindByRound.putIfAbsent(
      game.roundId,
      () => legRounds.contains(legKindOf(game)),
    );
    if (!isLegRound) continue;
    final pair = pairOf(game);
    if (pair == null) continue;
    if (!seen.add('${game.roundId}\u0000$pair')) pairs.add(pair);
  }
  if (pairs.isEmpty) return const <String>[];
  return [
    for (final game in games)
      if (game.pgn == null && pairs.contains(pairOf(game))) game.id,
  ];
}
