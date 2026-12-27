import 'dart:math' as math;

import 'package:dartchess/dartchess.dart';
import 'package:flutter/widgets.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/auth/desktop_access_admission.dart'
    show requireDesktopAction;
import 'package:chessever/desktop/auth/desktop_access_context.dart';
import 'package:chessever/desktop/reports/report_game_type.dart';
import 'package:chessever/desktop/reports/reports_query.dart';
import 'package:chessever/desktop/state/active_board_game.dart'
    show BoardTabGamesContinuation;
import 'package:chessever/desktop/widgets/tournament_games_view.dart'
    show openTournamentGameTab;
import 'package:chessever/screens/chessboard/provider/chess_board_screen_provider_new.dart'
    show ChessboardView;
import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';

/// Viewing a saved report from Discovery. The desktop counterpart of the
/// phone's `ensureGameReportAccess`: the browser build gates every report on
/// Premium (as the phone does), while native desktop keeps its existing
/// lifetime allowance, which the board's report coordinator applies when the
/// report is shown. Reading it through [requireDesktopAction] waits for a
/// membership lookup still in flight and presents the paywall when refused.
const DesktopAccessContext kReportsViewAccessContext = DesktopAccessContext(
  feature: DesktopFeature.gameReport,
  action: DesktopAction.view,
  origin: DesktopDiscoveryOrigin.broadcast,
  quota: DesktopQuota.none,
);

/// The board list's title for a Reports tab.
String reportsRouteTitle(ReportGameType? type) =>
    type == null ? 'Reports' : 'Reports · ${type.label}';

/// The board list's title for a Reports query: one type names it, several
/// are joined.
String reportsRouteTitleForQuery(ReportsQuery query) {
  if (query.types.isEmpty) return 'Reports';
  if (query.types.length == 1) {
    return reportsRouteTitle(ReportGameType.fromKey(query.types.single));
  }
  final labels = [
    for (final key in query.types) ReportGameType.fromKey(key)?.label ?? key,
  ];
  return 'Reports · ${labels.join(' + ')}';
}

/// As on the phone, Missed Chance and Brilliant open one half-move before the
/// moment the report is about.
bool reportTypeOpensAtStoryMoment(ReportGameType? type) =>
    type == ReportGameType.missedChance || type == ReportGameType.brilliant;

/// The single report type [query] selects, or null for All or several.
ReportGameType? reportsQuerySingleType(ReportsQuery query) =>
    query.types.length == 1 ? ReportGameType.fromKey(query.types.single) : null;

/// The story plies of the games that open at their story moment. With
/// several types selected, each game tells the story of the type that
/// matched it ([storyTypes]); otherwise [fallbackType] decides for all.
Map<String, int> reportOpeningStoryPlies({
  required Map<String, int> storyPlies,
  Map<String, ReportGameType> storyTypes = const {},
  ReportGameType? fallbackType,
}) {
  final kept = <String, int>{
    for (final MapEntry(:key, :value) in storyPlies.entries)
      if (reportTypeOpensAtStoryMoment(storyTypes[key] ?? fallbackType))
        key: value,
  };
  return kept.isEmpty ? const <String, int>{} : Map.unmodifiable(kept);
}

/// Resolves the board landing FEN for [gameId] in a Reports rail. Returns null
/// when [type] does not jump to a story moment or the game has no story ply.
String? reportInitialFenForGame({
  required ReportGameType? type,
  required String? gameId,
  required String? pgn,
  required Map<String, int> storyPlies,
}) {
  if (!reportTypeOpensAtStoryMoment(type)) return null;
  return reportInitialFenForStoryPly(
    gameId: gameId,
    pgn: pgn,
    storyPlies: storyPlies,
  );
}

/// Resolves the board landing FEN directly from [storyPlies] when a Reports
/// rail is already known to be on a story type (for example a player-filtered
/// Reports tab carrying retained story plies without a live continuation).
String? reportInitialFenForStoryPly({
  required String? gameId,
  required String? pgn,
  required Map<String, int> storyPlies,
}) {
  if (gameId == null) return null;
  final ply = storyPlies[gameId];
  if (ply == null) return null;
  return reportStoryFen(pgn, math.max(-1, ply - 2));
}

/// Opens [game] on a Board tab after the report gate, keeping [routeGames]
/// (the list exactly as shown) as the board's previous/next rail, as the
/// phone's `openDiscoveryGame` keeps its list. The rail pages through the
/// same server query through [query] when given.
///
/// The board reads the stamped report back from the game's own PGN, so
/// Report shows it without engine work. Event-access rules for the game
/// itself stay with [openTournamentGameTab].
Future<void> openReportGame(
  BuildContext context,
  WidgetRef ref,
  GamesTourModel game, {
  required List<GamesTourModel> routeGames,
  ReportGameType? type,
  Map<String, ReportGameType> storyTypes = const {},
  Map<String, int> storyPlies = const {},
  ReportsQuery? query,
}) async {
  final container = ProviderScope.containerOf(context, listen: false);
  final admitted = await requireDesktopAction(
    container,
    kReportsViewAccessContext,
    surface: 'reports_open',
  );
  if (!admitted || !context.mounted) return;
  final routeTitle =
      query != null
          ? reportsRouteTitleForQuery(query)
          : reportsRouteTitle(type);
  final retainedStoryPlies = reportOpeningStoryPlies(
    storyPlies: storyPlies,
    storyTypes: storyTypes,
    fallbackType: type,
  );
  await openTournamentGameTab(
    ref,
    game,
    game.eventName ?? game.tourName ?? routeTitle,
    routeTitle: routeTitle,
    routeGames: routeGames.isEmpty ? <GamesTourModel>[game] : routeGames,
    routeGamesContinuation:
        query == null ? null : BoardTabGamesContinuation.reports(query),
    viewSource: ChessboardView.forYou,
    revealReportOnOpen: true,
    reportStoryPlies: retainedStoryPlies,
    initialFen: reportInitialFenForStoryPly(
      gameId: game.gameId,
      pgn: game.pgn,
      storyPlies: retainedStoryPlies,
    ),
  );
}

/// The position after mainline move [moveIndex] of [pgn] (-1 is the start),
/// or null when either is missing or the line does not replay.
@visibleForTesting
String? reportStoryFen(String? pgn, int? moveIndex) {
  if (pgn == null || pgn.trim().isEmpty || moveIndex == null) return null;
  try {
    final parsed = PgnGame.parsePgn(pgn);
    Position position = PgnGame.startingPosition(parsed.headers);
    var played = -1;
    for (final node in parsed.moves.mainline()) {
      if (played >= moveIndex) break;
      final move = position.parseSan(node.san);
      if (move == null) return null;
      position = position.play(move);
      played++;
    }
    if (played < moveIndex) return null;
    return position.fen;
  } catch (_) {
    return null;
  }
}
