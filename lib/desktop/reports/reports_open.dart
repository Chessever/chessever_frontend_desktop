import 'dart:math' as math;

import 'package:dartchess/dartchess.dart';
import 'package:flutter/widgets.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/auth/desktop_access_admission.dart'
    show requireDesktopAction;
import 'package:chessever/desktop/auth/desktop_access_context.dart';
import 'package:chessever/desktop/reports/report_game_type.dart';
import 'package:chessever/desktop/reports/reports_providers.dart'
    show ReportsFeedKey;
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

/// As on the phone, Missed Chance and Brilliant open one half-move before the
/// moment the report is about.
bool reportTypeOpensAtStoryMoment(ReportGameType? type) =>
    type == ReportGameType.missedChance || type == ReportGameType.brilliant;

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
/// phone's `openDiscoveryGame` keeps its list. The board reads the stamped
/// report back from the game's own PGN, so Report shows it without engine
/// work. Event-access rules for the game itself stay with
/// [openTournamentGameTab].
Future<void> openReportGame(
  BuildContext context,
  WidgetRef ref,
  GamesTourModel game, {
  required List<GamesTourModel> routeGames,
  required ReportGameType? type,
  DateTime? day,
  Map<String, int> storyPlies = const {},
  bool withContinuation = true,
}) async {
  final container = ProviderScope.containerOf(context, listen: false);
  final admitted = await requireDesktopAction(
    container,
    kReportsViewAccessContext,
    surface: 'reports_open',
  );
  if (!admitted || !context.mounted) return;
  final routeTitle = reportsRouteTitle(type);
  final retainedStoryPlies =
      reportTypeOpensAtStoryMoment(type)
          ? Map<String, int>.unmodifiable(storyPlies)
          : const <String, int>{};
  final continuation =
      withContinuation
          ? BoardTabGamesContinuation.reports(
            ReportsFeedKey.normalized(gameType: type, day: day),
          )
          : null;
  await openTournamentGameTab(
    ref,
    game,
    game.eventName ?? game.tourName ?? routeTitle,
    routeTitle: routeTitle,
    routeGames: routeGames.isEmpty ? <GamesTourModel>[game] : routeGames,
    routeGamesContinuation: continuation,
    viewSource: ChessboardView.forYou,
    revealReportOnOpen: true,
    reportStoryPlies: retainedStoryPlies,
    initialFen: reportInitialFenForGame(
      type: type,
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
