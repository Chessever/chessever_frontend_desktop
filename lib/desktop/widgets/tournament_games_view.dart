import 'package:chessever/desktop/widgets/page_scaffold.dart';
import 'package:chessever/utils/unfinished_work.dart';
import 'package:chessever/web/web_analytics.dart';
import 'package:chessever/desktop/events/event_before_start.dart';
import 'package:chessever/desktop/repertoire/repertoire_entry.dart'
    show repertoireReplayFenForPgn;
import 'package:chessever/desktop/state/consultation_pairs_provider.dart';
import 'package:chessever/desktop/combined/combined_group_expansion.dart';
import 'package:chessever/desktop/combined/combined_group_header.dart';
import 'package:chessever/desktop/combined/combined_hall_provider.dart';
import 'package:chessever/desktop/state/combined_tournament.dart';
import 'package:chessever/desktop/knockout/match_play.dart';
import 'package:chessever/desktop/knockout/match_time_controls.dart';
import 'package:chessever/desktop/widgets/match_time_control_segments_view.dart';
import 'package:chessever/utils/match_time_control_segments.dart';

import 'dart:async';

import '../state/event_player_board_games.dart';

import 'package:chessever/desktop/widgets/desktop_scroll_controller.dart';
import 'package:chessever/desktop/auth/desktop_access_admission.dart';
import 'package:chessever/desktop/auth/desktop_access_context.dart';
import 'package:chessever/desktop/auth/desktop_past_event_access.dart';
import 'package:chessever/desktop/auth/visitor_gate.dart';
import 'package:chessever/desktop/setup/visitor_player_picks.dart';
import 'package:chessever/desktop/auth/web_account.dart'
    show VisitorGateAction, requestVisitorGate, webVisitorProvider;
import 'package:chessever/desktop/rankings/rankings_location.dart';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:forui/forui.dart' show FIcons;
import 'package:chessever/desktop/events/event_board_timing.dart';
import 'package:chessever/desktop/events/event_player_marks.dart';
import 'package:chessever/desktop/events/what_to_watch.dart';
import 'package:chessever/desktop/events/what_to_watch_provider.dart';
import 'package:chessever/desktop/events/phone_event_header.dart';
import 'package:chessever/desktop/events/phone_event_swipe.dart';
import 'package:chessever/desktop/events/phone_games.dart';
import 'package:chessever/desktop/state/phone_recent_games.dart';
// Flutter stable (CI) only exports ScrollCacheExtent from rendering; newer
// channels re-export it from material and flag this import as unnecessary.
// Keep it, or the release builds stop compiling.
// ignore: unnecessary_import
import 'package:flutter/rendering.dart'
    show RenderRepaintBoundary, ScrollCacheExtent;
import 'package:flutter/services.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:intl/intl.dart';

import 'package:chessever/desktop/services/desktop_like_actions.dart';
import 'package:chessever/desktop/widgets/bucketed_layout_builder.dart';
import 'package:chessever/desktop/widgets/library/my_likes/like_tags_dialog.dart';
import 'package:chessever/repository/liked_games/liked_games_provider.dart';
import 'package:chessever/desktop/panes/tournament_detail_pane.dart'
    show tournamentDetailGamesSearchByTabIdProvider;
import 'package:chessever/desktop/panes/player_score_card_pane.dart'
    show synthesizePlayerStandingModel;
import 'package:chessever/desktop/shell/compact_web_layout.dart';
import 'package:chessever/desktop/services/desktop_board_window_service.dart';
import 'package:chessever/desktop/services/desktop_game_library_saver.dart';
import 'package:chessever/desktop/services/desktop_share_actions.dart';
import 'package:chessever/desktop/services/miniatures_access.dart';
import 'package:chessever/desktop/state/active_board_game.dart';
import 'package:chessever/desktop/state/active_player.dart';
import 'package:chessever/desktop/state/active_tournament.dart';
import 'package:chessever/desktop/state/desktop_tabs.dart';
import 'package:chessever/desktop/state/tournament_games.dart';
import 'package:chessever/desktop/widgets/live_cards_scroll_pause.dart'
    show
        ScrollIdleTimer,
        holdGameCardEvalScrollGate,
        releaseGameCardEvalScrollGate;
import 'package:chessever/desktop/widgets/cursor_mode.dart';
import 'package:chessever/desktop/widgets/desktop_compact_player_identity.dart';
import 'package:chessever/desktop/widgets/desktop_context_menu.dart';
import 'package:chessever/desktop/widgets/desktop_game_card.dart';
import 'package:chessever/desktop/widgets/game_cards_pending.dart';
import 'package:chessever/desktop/widgets/desktop_game_keyboard_focus.dart';
import 'package:chessever/desktop/widgets/desktop_grouped_game_keyboard_focus.dart';
import 'package:chessever/desktop/widgets/desktop_header_action_button.dart';
import 'package:chessever/desktop/widgets/desktop_header_icon_button.dart'
    as header_icon;
import 'package:chessever/desktop/widgets/desktop_keyboard_action.dart';
import 'package:chessever/desktop/widgets/collapsing_header.dart';
import 'package:chessever/desktop/widgets/desktop_search_field.dart';
import 'package:chessever/desktop/widgets/desktop_quick_list_toggles.dart';
import 'package:chessever/desktop/widgets/desktop_toolbar_metrics.dart';
import 'package:chessever/desktop/widgets/desktop_segmented_tabs.dart';
import 'package:chessever/desktop/widgets/desktop_team_match_grouping.dart';
import 'package:chessever/desktop/widgets/motion_translate.dart';
import 'package:chessever/desktop/widgets/game_card_data.dart';
import 'package:chessever/desktop/widgets/game_view_mode_toggle.dart';
import 'package:chessever/desktop/widgets/game_tab_drag_payload.dart';
import 'package:chessever/desktop/widgets/spring_scroll_physics.dart';
import 'package:chessever/desktop/widgets/round_header_card.dart';
import 'package:chessever/screens/chessboard/provider/chess_board_screen_provider_new.dart';
import 'package:chessever/screens/chessboard/provider/game_pgn_stream_provider.dart';
import 'package:chessever/repository/supabase/game/game_repository.dart';
import 'package:chessever/screens/tour_detail/games_tour/models/games_app_bar_view_model.dart';
import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever/screens/tour_detail/games_tour/providers/games_app_bar_provider.dart';
import 'package:chessever/screens/tour_detail/games_tour/providers/games_list_view_mode_provider.dart';
import 'package:chessever/screens/tour_detail/games_tour/providers/games_tour_grouped_provider.dart';
import 'package:chessever/screens/tour_detail/games_tour/providers/games_tour_provider.dart';
import 'package:chessever/screens/tour_detail/games_tour/providers/games_tour_screen_provider.dart';
import 'package:chessever/screens/tour_detail/games_tour/providers/games_tour_screen_mode_provider.dart';
import 'package:chessever/screens/tour_detail/games_tour/providers/round_ordering.dart';
import 'package:chessever/screens/tour_detail/games_tour/utils/knockout_match_detector.dart';
import 'package:chessever/screens/tour_detail/games_tour/utils/live_game_position_resolver.dart';
import 'package:chessever/screens/tour_detail/games_tour/widgets/game_card_wrapper/live_game_card_provider.dart';
import 'package:chessever/screens/tour_detail/bracket/utils/knockout_stage_parser.dart';
import 'package:chessever/providers/country_dropdown_provider.dart';
import 'package:chessever/screens/tour_detail/provider/tour_detail_screen_provider.dart';
import 'package:chessever/screens/tour_detail/provider/tour_detail_mode_provider.dart'
    show selectedBroadcastModelProvider;
import 'package:chessever/screens/library/utils/gamebase_pgn_builder.dart'
    show pgnHasMoves;
import 'package:chessever/theme/app_theme.dart';
import 'package:chessever/widgets/backfilled_federation_flag.dart';
import 'package:chessever/desktop/widgets/desktop_feedback_transition.dart';
import 'package:chessever/desktop/widgets/desktop_spinner.dart';

/// Per-round expansion for the desktop Games tab.
///
/// Keyed by `(roundId, initiallyExpanded)` so only the current/top round mounts
/// its board wall initially, while still honouring a manual toggle afterwards.
/// Kept local to the desktop tab so the shared `roundExpansionProvider`
/// (mobile app-bar scroll logic) is left untouched.
typedef _TournamentRoundExpansionKey = ({String id, bool initiallyExpanded});

typedef _TournamentMatchExpansionKey =
    ({String scopeId, String roundId, String matchId});

final _tournamentRoundExpandedProvider = StateProvider.autoDispose
    .family<bool, _TournamentRoundExpansionKey>(
      (ref, key) => key.initiallyExpanded,
    );

final _tournamentMatchExpandedProvider = StateProvider.autoDispose
    .family<bool, _TournamentMatchExpansionKey>((ref, key) => true);

typedef _TournamentDayExpansionKey =
    ({String roundId, String matchId, String day});

// Retained by the Games view, not the day sliver: folding a parent or a
// background refresh must not reset the reader's individual day choices.
final _tournamentDayExpansionProvider = StateProvider.autoDispose
    .family<Map<_TournamentDayExpansionKey, bool>, String>(
      (ref, scopeId) => const {},
    );

enum DesktopKnockoutGamesPresentation { matchSeries, allBoards }

final tournamentKnockoutGamesPresentationByTabIdProvider =
    StateProvider.family<DesktopKnockoutGamesPresentation, String>(
      (ref, tabId) => DesktopKnockoutGamesPresentation.matchSeries,
    );

@visibleForTesting
bool shouldShowKnockoutMatchSections({
  required bool isKnockout,
  required bool canGroup,
  required DesktopKnockoutGamesPresentation presentation,
}) =>
    isKnockout &&
    canGroup &&
    presentation == DesktopKnockoutGamesPresentation.matchSeries;

/// The Games tab's round (or knockout stage row) order: the contract of
/// [sortRoundsForDisplay], fed by what the tab has loaded. A row's time is
/// its own start (a knockout stage row's is `knockoutStageSortTime`), a row
/// holding only published pairings has not started, and a row with no games
/// and no time goes last.
@visibleForTesting
List<GamesAppBarModel> orderTournamentGamesTabRounds(
  List<GamesAppBarModel> rounds, {
  required Map<String, List<GamesTourModel>> gamesByRound,
  Set<String> upcomingPairingRoundIds = const <String>{},
  DateTime? now,
}) {
  final effectiveNow = now ?? DateTime.now();
  bool hasRoundGames(GamesAppBarModel model) =>
      (gamesByRound[model.id] ?? const <GamesTourModel>[]).isNotEmpty;
  final effectiveDates = <String, DateTime?>{
    for (final round in rounds)
      round.id: matchPlayEffectiveRoundTime(
        scheduledStartsAt: round.startsAt,
        games: gamesByRound[round.id] ?? const <GamesTourModel>[],
        factsOf: matchPlayFactsOfTourModel,
        identityOf: matchPlayIdentityOfTourModel,
        now: effectiveNow,
      ),
  };
  return sortRoundsForDisplay(
    rounds,
    resolveDate: (model) => effectiveDates[model.id],
    hasGames: hasRoundGames,
    isRoundFullyPlayed: (model) {
      final games = gamesByRound[model.id] ?? const <GamesTourModel>[];
      return games.isNotEmpty &&
          games.every((game) => game.gameStatus.isFinished);
    },
    // A round holding only published pairings has not started.
    hasStartedActivity:
        (model) =>
            !upcomingPairingRoundIds.contains(model.id) && hasRoundGames(model),
    now: effectiveNow,
  );
}

@visibleForTesting
bool shouldInitiallyExpandTournamentRound({
  required String roundId,
  required String? topRoundId,
}) => roundId == topRoundId;

/// Orders match sections by elimination stage, then by pairing start time with
/// the latest pairing first. Some feeds number matches in their slug
/// (`quarterfinals-match-3-4`); treating that match number as a round number
/// puts quarterfinal boards ahead of a later semifinal/final.
///
/// Stay conservative for legacy feeds: unless at least two distinct named
/// stages can be resolved, do not apply stage ranking. Inside a stage, matches
/// with a game in play come first, in the detector's insertion order (two
/// matches played at once must not swap on every move). Missing or equal
/// start times preserve the detector's insertion order.
@visibleForTesting
List<MapEntry<String, List<GamesTourModel>>>
orderedKnockoutMatchEntriesForDisplay(List<GamesTourModel> games) {
  final entries = KnockoutMatchDetector.groupByMatches(
    games,
  ).entries.toList(growable: false);
  if (entries.length <= 1) return entries;

  final ranked = <
    ({
      MapEntry<String, List<GamesTourModel>> entry,
      int index,
      int? stageOrder,
      DateTime? startsAt,
      bool isLive,
      int firstBoard,
    })
  >[
    for (var index = 0; index < entries.length; index += 1)
      (
        entry: entries[index],
        index: index,
        stageOrder: _latestKnockoutStageOrder(entries[index].value),
        startsAt:
            KnockoutMatchDetector.createMatchHeader(
              entries[index].key,
              entries[index].value,
            ).startsAt,
        isLive: entries[index].value.any(isKnockoutGameLive),
        firstBoard: entries[index].value.fold<int>(
          1 << 30,
          (lowest, game) =>
              game.boardNr != null && game.boardNr! < lowest
                  ? game.boardNr!
                  : lowest,
        ),
      ),
  ];
  // Matches played side by side share source rounds (Total Chess: every
  // "Game N" round holds one board of each match). They keep board order in
  // every state; their per-board PGN start times are not an order.
  final matchKeysByRound = <String, Set<String>>{};
  for (final entry in entries) {
    for (final game in entry.value) {
      matchKeysByRound
          .putIfAbsent(game.roundId, () => <String>{})
          .add(entry.key);
    }
  }
  final roundCountByMatch = <String, int>{};
  for (final keys in matchKeysByRound.values) {
    for (final key in keys) {
      roundCountByMatch[key] = (roundCountByMatch[key] ?? 0) + 1;
    }
  }
  // One board per match in each of several shared rounds. Matches that share
  // a single round file but play at different times (Esports World Cup) keep
  // their recency order.
  final playedSideBySide =
      matchKeysByRound.values.any((keys) => keys.length > 1) &&
      roundCountByMatch.values.every((count) => count > 1);
  final resolvedStageOrders =
      ranked.map((item) => item.stageOrder).whereType<int>().toSet();
  final shouldOrderByStage = resolvedStageOrders.length > 1;

  ranked.sort((left, right) {
    if (shouldOrderByStage) {
      final leftStage = left.stageOrder;
      final rightStage = right.stageOrder;
      if (leftStage != null && rightStage != null) {
        final stageOrder = rightStage.compareTo(leftStage);
        if (stageOrder != 0) return stageOrder;
      } else if (leftStage != null) {
        return -1;
      } else if (rightStage != null) {
        return 1;
      }
    }

    // Side by side, the event's board order is the order in every state: a
    // match whose game ended first must not drop below the ones still
    // playing (Giri-MVL, board 1).
    if (playedSideBySide) {
      final byBoard = left.firstBoard.compareTo(right.firstBoard);
      return byBoard != 0 ? byBoard : left.index.compareTo(right.index);
    }
    if (left.isLive != right.isLive) return left.isLive ? -1 : 1;
    if (left.isLive) {
      final byBoard = left.firstBoard.compareTo(right.firstBoard);
      return byBoard != 0 ? byBoard : left.index.compareTo(right.index);
    }

    final leftStart = left.startsAt;
    final rightStart = right.startsAt;
    if (leftStart != null && rightStart != null) {
      final startOrder = rightStart.compareTo(leftStart);
      if (startOrder != 0) return startOrder;
    } else if (leftStart != null) {
      return -1;
    } else if (rightStart != null) {
      return 1;
    }
    return left.index.compareTo(right.index);
  });
  return ranked.map((item) => item.entry).toList(growable: false);
}

/// Whether a knockout board has been played: it has a move or a move time.
/// Organizers publish every game of a stage up front as 0-move `*` boards
/// (Total Chess semifinals: Games 1-14 on day one); those are future games,
/// never live ones.
bool knockoutGameStarted(GamesTourModel game) =>
    game.effectiveGameStatus.isFinished ||
    game.lastMoveTime != null ||
    game.hasStarted;

/// A knockout board in play: started and not finished.
bool isKnockoutGameLive(GamesTourModel game) =>
    !game.effectiveGameStatus.isFinished && knockoutGameStarted(game);

/// Display order of one legacy knockout match's boards: the game in play
/// first, then finished games newest first, then games not started yet in
/// game order. [chronologicalGames] is game 1 first, as the detector groups.
@visibleForTesting
List<GamesTourModel> knockoutMatchGamesForDisplay(
  List<GamesTourModel> chronologicalGames,
) {
  final live = <GamesTourModel>[];
  final finished = <GamesTourModel>[];
  final unstarted = <GamesTourModel>[];
  for (final game in chronologicalGames) {
    if (game.effectiveGameStatus.isFinished) {
      finished.add(game);
    } else if (knockoutGameStarted(game)) {
      live.add(game);
    } else {
      unstarted.add(game);
    }
  }
  return [...live, ...finished.reversed, ...unstarted];
}

/// One player-pairing section of a knockout round on the Games tab.
@immutable
class DesktopKnockoutMatchSection {
  const DesktopKnockoutMatchSection({
    required this.key,
    required this.header,
    this.anchorIsWhiteById,
    this.matchPlayChronology,
    this.totalChessGroups = const [],
  });

  final String key;

  /// [MatchHeaderModel.games] are the section's cards in render order.
  final MatchHeaderModel header;
  final List<({String label, String? score, List<GamesTourModel> games})>
  totalChessGroups;

  /// Match play only: per game id, whether side A ([MatchHeaderModel.player1])
  /// has White. Null for every other knockout round.
  final Map<String, bool>? anchorIsWhiteById;

  /// Match play only: the match's games, game 1 first, for its time-control
  /// segments (`lib/utils/match_time_control_segments.dart`).
  final List<MatchPlayGameFacts>? matchPlayChronology;

  bool get isMatchPlay => anchorIsWhiteById != null;
}

/// The match sections of one knockout round, in display order.
///
/// A MATCH-PLAY round (`lib/desktop/knockout/match_play.dart`: one pair with
/// 2+ games in a source round, e.g. Speed Chess Championship) gets the
/// match-play rule: side A (White of game 1) on the left of the header and
/// first on every card, its A–B score, live match first, then played matches
/// newest first, then the rest in bracket order, and inside a match the game
/// in play, finished games newest first, then unplayed shells. Every other
/// knockout round keeps [orderedKnockoutMatchEntriesForDisplay] exactly.
@visibleForTesting
List<DesktopKnockoutMatchSection> desktopKnockoutMatchSections(
  List<GamesTourModel> games,
) {
  final matchPlay =
      isMatchPlayRound(games, matchPlayIdentityOfTourModel)
          ? buildMatchPlayRound(games, matchPlayFactsOfTourModel)
          : null;
  if (matchPlay == null || matchPlay.looseGames.isNotEmpty) {
    return [
      for (final entry in orderedKnockoutMatchEntriesForDisplay(games))
        _legacyKnockoutMatchSection(entry.key, entry.value),
    ];
  }
  return [
    for (final match in matchPlay.matches)
      DesktopKnockoutMatchSection(
        key: match.key,
        header: MatchHeaderModel(
          matchKey: match.key,
          player1Card: match.firstGame.whitePlayer,
          player2Card: match.firstGame.blackPlayer,
          player1Score: match.aPoints,
          player2Score: match.bPoints,
          games: match.displayGames,
          roundName: match.firstGame.roundSlug ?? '',
          isComplete: match.chronologicalFacts.every((game) => game.isFinished),
        ),
        anchorIsWhiteById: match.anchorIsWhiteById,
        matchPlayChronology: match.chronologicalFacts,
      ),
  ];
}

// Total Chess 2026 split each semifinal and final into two independently
// scored days. Use the relay slug: the PGN Round tag may be off by one.
final _totalChessGameSlug = RegExp(r'^game-(\d+)(?:-|$)');

int _totalChessGameNumber(GamesTourModel game) {
  final slug = game.roundSlug ?? '';
  if (slug == 'armageddon') return 15;
  final number = int.tryParse(
    _totalChessGameSlug.firstMatch(slug)?.group(1) ?? '',
  );
  return number != null && number >= 1 && number <= 14 ? number : 16;
}

DesktopKnockoutMatchSection _legacyKnockoutMatchSection(
  String key,
  List<GamesTourModel> games,
) {
  final totalChess =
      games.first.tourId == 'qEXour3L' || games.first.tourId == '6PTzCQFL';
  final chronological =
      totalChess
          ? ([...games]..sort(
            (a, b) =>
                _totalChessGameNumber(a).compareTo(_totalChessGameNumber(b)),
          ))
          : games;
  final header = KnockoutMatchDetector.createMatchHeader(key, chronological);
  final display = knockoutMatchGamesForDisplay(chronological);
  final groups = <int, List<GamesTourModel>>{};
  if (totalChess) {
    for (final game in display) {
      final n = _totalChessGameNumber(game);
      final section =
          n <= 7
              ? 1
              : n <= 14
              ? 2
              : n == 15
              ? 3
              : 4;
      groups.putIfAbsent(section, () => []).add(game);
    }
  }
  final daily = [
    for (final MapEntry(key: day, value: games) in groups.entries)
      (
        label:
            day <= 2
                ? 'Day $day'
                : day == 3
                ? 'Armageddon'
                : 'Other games',
        games: games,
        score:
            day <= 2 && games.any((game) => game.effectiveGameStatus.isFinished)
                ? _totalChessDayScore(header.player1Card, games)
                : null,
      ),
  ];
  return DesktopKnockoutMatchSection(
    key: key,
    header: MatchHeaderModel(
      matchKey: key,
      player1Card: header.player1Card,
      player2Card: header.player2Card,
      player1Score: header.player1Score,
      player2Score: header.player2Score,
      games: totalChess ? [for (final group in daily) ...group.games] : display,
      roundName: header.roundName,
      isComplete: header.isComplete,
    ),
    totalChessGroups: daily,
  );
}

({double player1Score, double player2Score}) _totalChessDayPoints(
  PlayerCard player1,
  List<GamesTourModel> games,
) => KnockoutMatchDetector.scoreMatchGames(
  games,
  player1: player1,
  winPoints: (game) {
    final gameOfDay = (_totalChessGameNumber(game) - 1) % 7 + 1;
    return gameOfDay <= 4
        ? 1
        : gameOfDay <= 6
        ? 4
        : 8;
  },
);

String _totalChessDayScore(PlayerCard player1, List<GamesTourModel> games) {
  final score = _totalChessDayPoints(player1, games);
  String format(double points) {
    final whole = points.floor();
    return points == whole
        ? '$whole'
        : whole == 0
        ? '½'
        : '$whole½';
  }

  return '${format(score.player1Score)}–${format(score.player2Score)}';
}

int? _latestKnockoutStageOrder(List<GamesTourModel> matchGames) {
  int? latest;
  for (final game in matchGames) {
    final stage = resolveLogicalKnockoutStage(
      '',
      game.roundSlug ?? '',
      tourName: game.tourName,
    );
    if (stage != null && (latest == null || stage.sortOrder > latest)) {
      latest = stage.sortOrder;
    }
  }
  return latest;
}

/// Games sub-view of the Tournament Detail.
///
/// Pipes through the same `gamesTourGroupedProvider` mobile uses, then
/// renders each round as a [RoundHeaderCard] followed by its games as
/// [DesktopGameCard]s. Layout toggles between list and grid; eval bars are
/// always rendered (settings to suppress them are a follow-up).
class TournamentGamesView extends ConsumerStatefulWidget {
  const TournamentGamesView({
    super.key,
    required this.tabId,
    required this.tournamentId,
    this.onHeaderCollapsedChanged,
    this.selectedRoundId,
    this.headerBuilder,
    this.preview = false,
  });

  final String tabId;
  final String tournamentId;
  final ValueChanged<bool>? onHeaderCollapsedChanged;
  final String? selectedRoundId;

  /// While dragging back to Games, paint the list without taking ownership
  /// of polling, replaying searches or mounting the broadcast player.
  final bool preview;
  final Widget Function(Widget search, Widget? roundActions)? headerBuilder;

  @override
  ConsumerState<TournamentGamesView> createState() =>
      _TournamentGamesViewState();
}

/// Sent up once an event's first games are drawn, or it turns out that there
/// are none to wait for.
class EventGamesDrawn extends Notification {
  const EventGamesDrawn();
}

class _TournamentGamesViewState extends ConsumerState<TournamentGamesView> {
  bool _drawn = false;

  void _reportDrawn() {
    if (_drawn || widget.preview) return;
    _drawn = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) const EventGamesDrawn().dispatch(context);
    });
  }

  static const Duration _scrollIdleDelay = Duration(milliseconds: 180);

  late final TextEditingController _searchController;
  late final ScrollController _scrollController;
  Timer? _debounce;
  late final ScrollIdleTimer _scrollIdleTimer = ScrollIdleTimer(
    _scrollIdleDelay,
    _markLiveCardsIdle,
  );
  bool _liveCardsPausedForScroll = false;
  bool _headerCollapsed = false;
  bool _phoneSearch = false;
  final _searchFocus = FocusNode(debugLabel: 'tournament-game-search');
  GroupedGamesData? _lastStableGrouped;
  bool? _lastCombinedSelection;
  String? _searchReplayInFlight;
  Set<String> _registeredPollingTourIds = const <String>{};
  final Map<String, GamesTourNotifier> _pollingNotifiersByTourId =
      <String, GamesTourNotifier>{};
  List<String> _liveBatchMembership = const <String>[];
  Map<String, LiveGamesBatchKey> _cachedLiveBatchKeys =
      const <String, LiveGamesBatchKey>{};
  Set<String> _pendingPollingTourIds = const <String>{};
  bool? _registeredPollingActive;
  bool _pendingPollingActive = false;
  bool _pollingSyncScheduled = false;
  late final StateController<Set<String>> _liveCardsPauseReasonsController;

  // Captured once. liveGameCardsPaused is global, so a reason recomputed from a
  // changing widget.tabId could strand a stale reason in the pause set and
  // freeze every live card app-wide. tabId is fixed per pane today; freeze it
  // defensively so a future tabId-reusing State can't trip that.
  late final String _liveCardsPauseReason =
      'desktop_tournament_games_scroll_${widget.tabId}';

  @override
  void initState() {
    super.initState();
    _liveCardsPauseReasonsController = ref.read(
      liveGameCardsPauseReasonsProvider.notifier,
    );
    // Seed from the per-tab provider so search text restores after the tab
    // has been flipped to a Board route and back (which disposes this
    // state). The provider survives because it's owned by the
    // ProviderContainer, not the widget tree.
    final persisted = ref.read(
      tournamentDetailGamesSearchByTabIdProvider(widget.tabId),
    );
    _searchController = TextEditingController(text: persisted);
    _phoneSearch = persisted.isNotEmpty;
    _scrollController = DesktopScrollController(
      debugLabel: 'desktop-tournament-games-${widget.tabId}',
    );
    // On re-mount, the games provider may have lost its search query (e.g.
    // because a sibling tournament tab cleared it). Replay the persisted
    // text once after first frame so the filter matches what the controller
    // shows. Skip if empty so we don't spam clearSearch.
    if (!widget.preview &&
        persisted.trim().isNotEmpty &&
        !ref.read(combinedTournamentSelectedProvider)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        ref
            .read(gamesTourScreenProvider.notifier)
            .searchGamesEnhanced(persisted.trim());
      });
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    // Unmounted mid-scroll: release the eval gate so other card surfaces
    // are not left cache-only.
    releaseGameCardEvalScrollGate(this);
    _scrollIdleTimer.cancel();
    for (final notifier in _pollingNotifiersByTourId.values) {
      if (notifier.mounted) {
        notifier.removeDesktopPollingConsumer(widget.tabId);
      }
    }
    _pollingNotifiersByTourId.clear();
    _searchController.dispose();
    _searchFocus.dispose();
    _scrollController.dispose();
    _setHeaderCollapsed(false);
    if (_liveCardsPausedForScroll) {
      _liveCardsPausedForScroll = false;
      final controller = _liveCardsPauseReasonsController;
      final reason = _liveCardsPauseReason;
      // Unmounts can happen during tree finalization, when providers must
      // not be written synchronously.
      scheduleMicrotask(() {
        if (controller.mounted) {
          setLiveGameCardsPausedWithNotifier(
            controller,
            reason: reason,
            paused: false,
          );
        }
      });
    }
    super.dispose();
  }

  void _schedulePollingActivitySync({
    required Set<String> tourIds,
    required bool active,
  }) {
    _pendingPollingTourIds = Set<String>.unmodifiable(tourIds);
    _pendingPollingActive = active;
    if (_pollingSyncScheduled) return;
    _pollingSyncScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _pollingSyncScheduled = false;
      if (!mounted) return;
      final nextIds = _pendingPollingTourIds;
      final nextActive = _pendingPollingActive;
      if (setEquals(_registeredPollingTourIds, nextIds) &&
          _registeredPollingActive == nextActive) {
        return;
      }
      for (final removedId in _registeredPollingTourIds.difference(nextIds)) {
        final notifier = _pollingNotifiersByTourId.remove(removedId);
        if (notifier?.mounted == true) {
          notifier!.removeDesktopPollingConsumer(widget.tabId);
        }
      }
      for (final tourId in nextIds) {
        final notifier = ref.read(gamesTourProvider(tourId).notifier);
        _pollingNotifiersByTourId[tourId] = notifier;
        notifier.setDesktopPollingConsumer(
          consumerId: widget.tabId,
          active: nextActive,
        );
      }
      // First mount already consumes the shared initial round list. Refresh
      // on return from a hidden tab, not again on the opening frame.
      final becameActive = nextActive && _registeredPollingActive == false;
      _registeredPollingTourIds = nextIds;
      _registeredPollingActive = nextActive;
      if (becameActive) {
        unawaited(ref.read(gamesAppBarProvider.notifier).refresh());
      }
    });
  }

  /// Follows the clocks while the tab is on screen.
  void _syncWhatToWatch(WhatToWatchKey? key, {required bool active}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || key == null) return;
      ref
          .read(whatToWatchProvider(key).notifier)
          .setActive(active && TickerMode.valuesOf(context).enabled);
    });
  }

  /// [games] of the round that match [filter], in the order they stand on the
  /// page; in time trouble the shortest clock comes first.
  static List<GamesTourModel> _watchedGames(
    WhatToWatchState watch,
    WatchFilter filter,
    List<GamesTourModel> games,
  ) {
    final ids = watch.gamesOf(filter);
    final matching = [
      for (final game in games)
        if (ids.contains(game.gameId)) game,
    ];
    if (filter != WatchFilter.timeTrouble) return matching;
    final place = {
      for (final (index, id) in watch.shortestClocks.indexed) id: index,
    };
    // A board that came in since the last order waits at the end.
    return [
      ...matching.where((game) => place.containsKey(game.gameId)).toList()
        ..sort((a, b) => place[a.gameId]!.compareTo(place[b.gameId]!)),
      ...matching.where((game) => !place.containsKey(game.gameId)),
    ];
  }

  void _runSearch(String q) {
    ref
        .read(tournamentDetailGamesSearchByTabIdProvider(widget.tabId).notifier)
        .state = q;
    _debounce?.cancel();
    if (ref.read(combinedTournamentSelectedProvider)) return;
    _debounce = Timer(const Duration(milliseconds: 300), () {
      final notifier = ref.read(gamesTourScreenProvider.notifier);
      if (q.trim().isEmpty) {
        notifier.clearSearch();
      } else {
        notifier.searchGamesEnhanced(q.trim());
      }
    });
  }

  bool _handleScrollNotification(ScrollNotification notification) {
    if (notification.metrics.axis != Axis.vertical) return false;

    _setHeaderCollapsed(notification.metrics.pixels > 18);

    if (notification is ScrollEndNotification) {
      _scheduleLiveCardsIdle();
      return false;
    }

    if (notification is ScrollStartNotification ||
        notification is ScrollUpdateNotification ||
        notification is OverscrollNotification ||
        notification is UserScrollNotification) {
      _markLiveCardsScrolling();
    }

    return false;
  }

  void _setHeaderCollapsed(bool collapsed) {
    if (_headerCollapsed == collapsed) return;
    _headerCollapsed = collapsed;
    widget.onHeaderCollapsedChanged?.call(collapsed);
  }

  void _markLiveCardsScrolling() {
    _setLiveCardsPausedForScroll(true);
    // WEB PARITY: while this surface scrolls, a card whose eval is not cached
    // locally does no evaluation I/O at all.
    holdGameCardEvalScrollGate(this);
    _scrollIdleTimer.ping();
  }

  void _scheduleLiveCardsIdle() {
    _scrollIdleTimer.ping();
  }

  void _markLiveCardsIdle() {
    if (!mounted) return;
    _setLiveCardsPausedForScroll(false);
    releaseGameCardEvalScrollGate(this);
  }

  void _setLiveCardsPausedForScroll(bool paused) {
    if (_liveCardsPausedForScroll == paused) return;
    _liveCardsPausedForScroll = paused;
    setLiveGameCardsPausedWithNotifier(
      _liveCardsPauseReasonsController,
      reason: _liveCardsPauseReason,
      paused: paused,
    );
  }

  Map<String, LiveGamesBatchKey> _liveBatchKeysForExpandedGames(
    List<GamesTourModel> games, {
    required bool enabled,
  }) {
    if (!enabled) return const <String, LiveGamesBatchKey>{};
    final membership = <String>[for (final game in games) game.gameId];
    if (listEquals(_liveBatchMembership, membership)) {
      return _cachedLiveBatchKeys;
    }
    _liveBatchMembership = List<String>.unmodifiable(membership);
    _cachedLiveBatchKeys = liveBatchKeysForGames(
      games: games,
      scopePrefix: 'desktop_context:${widget.tabId}',
      includeFinishedGames: true,
    );
    return _cachedLiveBatchKeys;
  }

  Future<void> _retryTournamentGames() async {
    if (ref.read(combinedTournamentSelectedProvider)) {
      final ids = ref.read(combinedTournamentCategoriesProvider).tourIds;
      ref
          .read(combinedHallProvider(ids.join(',')).notifier)
          .loader
          .refresh(retry: true);
      return;
    }

    if (!mounted) return;
    final canonicalTourId =
        ref
            .read(tourDetailScreenProvider)
            .valueOrNull
            ?.aboutTourModel
            .id
            .trim();
    if (canonicalTourId == null || canonicalTourId.isEmpty) return;

    setState(() => _lastStableGrouped = null);
    try {
      await Future.wait<void>([
        ref.read(gamesTourProvider(canonicalTourId).notifier).retry(),
        ref.read(gamesAppBarRetryProvider)(),
      ]);
    } catch (error) {
      debugPrint('Tournament games retry failed: $error');
    }
  }

  /// The event's plan while the selected category has not started. Games that
  /// are out already (hidden by the live filter, or in another round than the
  /// one picked) say otherwise, whatever the start time is.
  EventBeforeStart? _beforeStart(GroupedGamesData grouped) {
    if (grouped.providerGameCount > 0 ||
        grouped.allGames.isNotEmpty ||
        grouped.gamesByRound.values.any((games) => games.isNotEmpty)) {
      return null;
    }
    final detail = ref.watch(tourDetailScreenProvider).valueOrNull;
    if (detail == null) return null;
    return watchEventBeforeStart(
      ref,
      tours: detail.tours,
      selectedTourId: detail.aboutTourModel.id,
      liveTourIds: detail.liveTourIds,
      // Combined lists every category's rounds, not the selected one's.
      firstRound:
          ref.watch(combinedTournamentSelectedProvider)
              ? null
              : grouped.rounds
                  .map((round) => round.startsAt)
                  .nonNulls
                  .fold<DateTime?>(
                    null,
                    (first, start) =>
                        first == null || start.isBefore(first) ? start : first,
                  ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final compact = isCompactWebLayout(context);
    final gutter = compact ? 12.0 : PageGrid.gutter;
    final combinedSelected = ref.watch(combinedTournamentSelectedProvider);
    final sourceExpansion = ref.watch(combinedGroupExpansionProvider);
    if (_lastCombinedSelection != combinedSelected) {
      _lastStableGrouped = null;
      _lastCombinedSelection = combinedSelected;
      _searchReplayInFlight = null;
    }
    final combinedData =
        combinedSelected
            ? ref.watch(combinedTournamentDataProvider(widget.tabId))
            : null;
    final GroupedGamesData watchedGrouped =
        combinedData?.grouped ?? ref.watch(gamesTourGroupedProvider);
    final persistedQuery =
        ref
            .watch(tournamentDetailGamesSearchByTabIdProvider(widget.tabId))
            .trim();
    final screenModel =
        combinedSelected
            ? null
            : ref.watch(gamesTourScreenProvider).valueOrNull;
    final gamesTourMode =
        combinedSelected
            ? null
            : ref.watch(gamesTourScreenModeProvider).valueOrNull;
    if (persistedQuery.isEmpty) {
      _searchReplayInFlight = null;
    } else if (!widget.preview && !combinedSelected && screenModel != null) {
      if (screenModel.isSearchMode &&
          screenModel.searchQuery == persistedQuery) {
        _searchReplayInFlight = null;
      } else if (_searchReplayInFlight != persistedQuery) {
        _searchReplayInFlight = persistedQuery;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          ref
              .read(gamesTourScreenProvider.notifier)
              .searchGamesEnhanced(persistedQuery);
        });
      }
    }
    final isRestoringSearch =
        !combinedSelected &&
        persistedQuery.isNotEmpty &&
        !(screenModel?.isSearchMode == true &&
            screenModel?.searchQuery == persistedQuery);
    final liveOnly =
        (combinedSelected
            ? ref.watch(combinedTournamentDisplayModeProvider)
            : screenModel?.gameDisplayMode) ==
        GameDisplayMode.hideFinishedGames;
    final GroupedGamesData grouped =
        (watchedGrouped.isLoading || isRestoringSearch) &&
                _lastStableGrouped != null
            ? _lastStableGrouped!
            : watchedGrouped;
    final knockoutPresentation = ref.watch(
      tournamentKnockoutGamesPresentationByTabIdProvider(widget.tabId),
    );
    if (!watchedGrouped.isLoading && !isRestoringSearch) {
      _lastStableGrouped = watchedGrouped;
    }
    final tournamentTitle = ref.watch(activeTournamentProvider)?.title ?? '';
    final isTeamEvent =
        !combinedSelected &&
        gamesTourMode == GamesTourScreenMode.groupEvent &&
        !grouped.isKnockoutTournament;
    final streamingEnabled = ref.watch(
      desktopTabsProvider.select((state) => state.activeId == widget.tabId),
    );
    final canonicalTourId =
        ref
            .watch(tourDetailScreenProvider)
            .valueOrNull
            ?.aboutTourModel
            .id
            .trim();
    final pollingTourIds = <String>{
      if (canonicalTourId != null && canonicalTourId.isNotEmpty)
        canonicalTourId,
      for (final game in grouped.allGames)
        if (game.tourId.trim().isNotEmpty) game.tourId.trim(),
    };
    if (!widget.preview) {
      _schedulePollingActivitySync(
        tourIds: combinedSelected ? const {} : pollingTourIds,
        active: streamingEnabled,
      );
    }
    final cardStreamingEnabled = !widget.preview && streamingEnabled;
    // What to watch in a big round. A knockout or team round is read match by
    // match.
    final watchKey =
        widget.preview ||
                combinedSelected ||
                isTeamEvent ||
                grouped.isKnockoutTournament ||
                canonicalTourId == null ||
                canonicalTourId.isEmpty
            ? null
            : (tabId: widget.tabId, tourId: canonicalTourId);
    final watch =
        watchKey == null
            ? const WhatToWatchState()
            : ref.watch(whatToWatchProvider(watchKey));
    // Source of truth: the persisted board-settings store. Toggling here
    // (or anywhere else — Settings, Library, etc.) writes to the same
    // record, so every desktop pane stays in sync. See `desktop_game_card.dart`
    // for the GamesListViewMode → DesktopCardLayout mapping.
    final viewMode = ref.watch(gamesListViewModeProvider);
    final layout = compact ? viewMode.phoneLayout : viewMode.desktopLayout;
    final page = 'tournament-detail-games:${widget.tabId}';
    final phonePage =
        '$page:${widget.tournamentId}:${combinedSelected ? 'combined' : canonicalTourId}:${widget.selectedRoundId}';
    final memory =
        compact ? PhoneRoundMemory.forPage(context, phonePage) : null;
    final liveFirst = memory?.liveFirst == true && persistedQuery.isEmpty;
    final recentGame =
        compact && !widget.preview
            ? lastPhoneEventGame(
              ref.watch(phoneRecentGamesProvider),
              grouped.allGames,
            )
            : null;
    final roundStartsAtById = <String, DateTime?>{
      if (combinedData != null)
        for (final section in combinedData.sections)
          section.round.id: section.startsAt,
      for (final round in grouped.filteredRounds) round.id: round.startsAt,
    };
    final roundNameById = <String, String>{
      if (combinedData != null)
        for (final section in combinedData.sections)
          section.round.id: section.round.name,
      for (final round in grouped.rounds) round.id: round.name,
    };
    // Knockout stages are synthetic rounds (`knockout-stage-*`) whose ids
    // never match a game's real roundId. Map each game's roundId back to its
    // owning stage so board-rail summaries inherit the stage name and
    // schedule; direct id matches added above stay authoritative.
    for (final round in grouped.rounds) {
      final roundGames =
          grouped.gamesByRound[round.id] ?? const <GamesTourModel>[];
      for (final game in roundGames) {
        final gameRoundId = game.roundId.trim();
        if (gameRoundId.isEmpty) continue;
        roundNameById.putIfAbsent(gameRoundId, () => round.name);
        roundStartsAtById.putIfAbsent(gameRoundId, () => round.startsAt);
      }
    }
    // The list order is the source of truth: started rounds latest first,
    // then future rounds soonest first. The next round goes on
    // top as soon as its boards are out and every started board is finished,
    // however far off its start time is, or if it has none at all.
    bool hasRoundGames(GamesAppBarModel model) =>
        (grouped.gamesByRound[model.id] ?? const <GamesTourModel>[]).isNotEmpty;
    final selectedRound = widget.selectedRoundId;
    final filteredRounds =
        selectedRound == null || compact
            ? grouped.filteredRounds
            : grouped.filteredRounds
                .where(
                  (round) =>
                      round.id == selectedRound ||
                      round.sourceRoundIds.contains(selectedRound) ||
                      (grouped.gamesByRound[round.id]?.any(
                            (game) => game.roundId == selectedRound,
                          ) ??
                          false),
                )
                .toList();
    final orderedRounds =
        combinedSelected
            ? filteredRounds
            : orderTournamentGamesTabRounds(
              filteredRounds,
              gamesByRound: grouped.gamesByRound,
              upcomingPairingRoundIds: grouped.upcomingPairingRoundIds,
            );
    // A live round may still be in the catalog before it has any boards.
    // A search should only show rounds that contain actual matches.
    final searching = persistedQuery.isNotEmpty;
    // The filters are about one round: the one picked, else the one on top.
    final watchRound =
        watchKey == null || searching
            ? null
            : (compact
                    ? phoneRoundOrder(
                      orderedRounds,
                      grouped.gamesByRound,
                      selectedRound,
                    )
                    : orderedRounds)
                .where(hasRoundGames)
                .firstOrNull;
    final watchRoundGames =
        grouped.gamesByRound[watchRound?.id] ?? const <GamesTourModel>[];
    final offerWatch = watchRoundGames.length >= whatToWatchMinimumBoards;
    _syncWhatToWatch(watchKey, active: streamingEnabled && offerWatch);
    final watchFilter = offerWatch ? watch.selected : null;
    final watchedGames =
        watchFilter == null
            ? null
            : _watchedGames(watch, watchFilter, watchRoundGames);
    final visibleRounds =
        watchedGames != null
            ? [if (watchedGames.isNotEmpty) watchRound!]
            : searching
            ? orderedRounds.where(hasRoundGames).toList()
            : orderedRounds;
    final displayRounds =
        compact
            ? phoneRoundOrder(
              visibleRounds,
              grouped.gamesByRound,
              selectedRound,
            )
            : visibleRounds;
    final topRoundId =
        (compact &&
                (selectedRound != null ||
                    displayRounds.firstOrNull?.roundStatus == RoundStatus.live)
            ? displayRounds.firstOrNull?.id
            : null) ??
        displayRounds.where(hasRoundGames).firstOrNull?.id ??
        displayRounds.firstOrNull?.id;
    final tournamentScopeId = 'tournament:${widget.tournamentId}';
    final dayExpansion = ref.watch(
      _tournamentDayExpansionProvider(tournamentScopeId),
    );
    // Mount only the current/top round initially. The "top" for expansion is
    // the newest round that actually has boards: a round that just started
    // without any yet shows its heading above the list without collapsing the
    // last round's visible games into an empty panel.
    final hallForExpansion =
        combinedSelected
            ? ref.read(
              combinedHallProvider(
                ref
                    .watch(combinedTournamentCategoriesProvider)
                    .tourIds
                    .join(','),
              ).notifier,
            )
            : null;
    if (hallForExpansion != null && displayRounds.isNotEmpty) {
      hallForExpansion.initiallyExpandedRoundId ??= displayRounds.first.id;
    }
    bool initialExpanded(GamesAppBarModel round) =>
        shouldInitiallyExpandTournamentRound(
          roundId: round.id,
          topRoundId: hallForExpansion?.initiallyExpandedRoundId ?? topRoundId,
        );
    final openRounds = <String, bool>{
      for (final round in displayRounds)
        round.id:
            memory == null
                ? ref.watch(
                  _tournamentRoundExpandedProvider((
                    id: round.id,
                    initiallyExpanded: initialExpanded(round),
                  )),
                )
                : persistedQuery.isNotEmpty ||
                    (memory.expanded[round.id] ?? initialExpanded(round)),
    };
    bool isRoundExpanded(GamesAppBarModel round) => openRounds[round.id]!;

    if (combinedSelected && !widget.preview) {
      final key = ref
          .watch(combinedTournamentCategoriesProvider)
          .tourIds
          .join(',');
      final demanded = [
        for (final round in displayRounds)
          if (isRoundExpanded(round))
            for (final id in round.sourceRoundIds)
              if (sourceExpansion[id] ?? true) id,
      ];
      final active = streamingEnabled && TickerMode.valuesOf(context).enabled;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted ||
            !ref.read(combinedTournamentSelectedProvider) ||
            ref.read(combinedTournamentCategoriesProvider).tourIds.join(',') !=
                key) {
          return;
        }
        final hall = ref.read(combinedHallProvider(key).notifier);
        hall.setVisible(active);
        hall.loader.demand(demanded);
      });
    }

    // Keyboard nav must only step through games that are currently visible.
    // When a round is collapsed its games stay in `grouped.allGames` but the
    // rows aren't rendered — stepping into those would land the highlight on an
    // invisible item with no `currentContext` for `Scrollable.ensureVisible`.
    // Filter to expanded rounds only, in on-screen (descending) order.
    final keyboardGroups = <DesktopGameKeyboardGroup>[];
    final expandedGames = <GamesTourModel>[];
    final orderedGames = <String, List<GamesTourModel>>{};
    final sources = <String, List<GamesTourSourceSection>>{};
    for (final round in displayRounds) {
      final expanded = isRoundExpanded(round);
      final original =
          watchedGames ??
          grouped.gamesByRound[round.id] ??
          const <GamesTourModel>[];
      // Sorting a match's games would change its anchors and board order.
      // Match sections already put in-play matchups first.
      final sortLive = liveFirst && expanded && !combinedSelected;
      final series =
          grouped.isKnockoutTournament &&
          knockoutPresentation == DesktopKnockoutGamesPresentation.matchSeries;
      final roundGames =
          orderedGames[round.id] =
              !sortLive || series
                  ? original
                  : isTeamEvent && desktopRoundHasTeamPairings(original)
                  ? _liveTeamMatchesFirst(original)
                  : phoneLiveFirst(original);
      if (combinedData != null) {
        final groups = combinedData.sourcesFor(round.id);
        sources[round.id] =
            liveFirst && expanded
                ? [
                  for (final source in groups)
                    GamesTourSourceSection(
                      roundId: source.roundId,
                      label: source.label,
                      games: phoneLiveFirst(source.games),
                    ),
                ]
                : groups;
      }
      final visibleRoundGames = <GamesTourModel>[];
      final showMatches = shouldShowKnockoutMatchSections(
        isKnockout: grouped.isKnockoutTournament,
        canGroup:
            grouped.isKnockoutTournament &&
            KnockoutMatchDetector.canGroupConfirmedKnockout(roundGames),
        presentation: knockoutPresentation,
      );
      if (expanded) {
        if (!showMatches) {
          visibleRoundGames.addAll(
            combinedData == null
                ? roundGames
                : [
                  for (final source in sources[round.id]!)
                    if (sourceExpansion[source.roundId] ?? true)
                      ...source.games,
                ],
          );
        } else {
          for (final section in desktopKnockoutMatchSections(roundGames)) {
            final expansionKey = (
              scopeId: tournamentScopeId,
              roundId: round.id,
              matchId: section.key,
            );
            if (ref.watch(_tournamentMatchExpandedProvider(expansionKey))) {
              visibleRoundGames.addAll(
                section.totalChessGroups.isEmpty
                    ? section.header.games
                    : [
                      for (final group in section.totalChessGroups)
                        if (dayExpansion[(
                              roundId: round.id,
                              matchId: section.key,
                              day: group.label,
                            )] ??
                            true)
                          ...group.games,
                    ],
              );
            }
          }
        }
      }
      expandedGames.addAll(visibleRoundGames);
      keyboardGroups.add(
        DesktopGameKeyboardGroup(
          id: round.id,
          games: visibleRoundGames,
          expanded: expanded,
        ),
      );
    }

    // Only expanded rounds can mount cards. Building Realtime chunks for the
    // complete historical catalog made a lazy grid pay eager O(allGames) work
    // on every parent refresh.
    final liveBatchKeyByGameId = _liveBatchKeysForExpandedGames(
      expandedGames,
      enabled: cardStreamingEnabled,
    );

    void toggleRound(String roundId) {
      if (memory != null) {
        if (persistedQuery.isEmpty) {
          setState(() => memory.expanded[roundId] = !openRounds[roundId]!);
        }
        return;
      }
      final round = displayRounds.firstWhere((item) => item.id == roundId);
      final expansionKey = (
        id: round.id,
        initiallyExpanded: initialExpanded(round),
      );
      final notifier = ref.read(
        _tournamentRoundExpandedProvider(expansionKey).notifier,
      );
      notifier.state =
          !ref.read(_tournamentRoundExpandedProvider(expansionKey));
    }

    // One click folds or opens every round, the desktop counterpart of the
    // phone's Collapse all / Expand all menu entry. All rounds folded reads
    // as "Expand all"; anything open reads as "Collapse all".
    final allRoundsCollapsed =
        displayRounds.isNotEmpty &&
        displayRounds.every((round) => !isRoundExpanded(round));
    final collapseAllLabel =
        allRoundsCollapsed ? 'Expand all rounds' : 'Collapse all rounds';
    void setAllRoundsExpanded(bool expanded) {
      if (memory != null) {
        setState(() {
          for (final round in displayRounds) {
            memory.expanded[round.id] = expanded;
          }
        });
        return;
      }
      for (final round in displayRounds) {
        ref
            .read(
              _tournamentRoundExpandedProvider((
                id: round.id,
                initiallyExpanded: initialExpanded(round),
              )).notifier,
            )
            .state = expanded;
      }
    }

    final buildHeader = widget.headerBuilder;
    void clearSearch() {
      _debounce?.cancel();
      ref
          .read(
            tournamentDetailGamesSearchByTabIdProvider(widget.tabId).notifier,
          )
          .state = '';
      if (!combinedSelected) {
        ref.read(gamesTourScreenProvider.notifier).clearSearch();
      }
    }

    final search = DesktopSearchField(
      controller: _searchController,
      focusNode: _searchFocus,
      onDismissEmpty:
          !compact && buildHeader != null ? _searchFocus.unfocus : null,
      hintText:
          buildHeader != null
              ? 'Search players or teams'
              : compact
              ? 'Search games'
              : 'Search games in this tournament (player, opening, ECO)…',
      onChanged: _runSearch,
      onClear: clearSearch,
    );
    void filter() {
      if (combinedSelected) {
        ref.read(combinedTournamentDisplayModeProvider.notifier).state =
            liveOnly ? GameDisplayMode.all : GameDisplayMode.hideFinishedGames;
      } else {
        final notifier = ref.read(gamesTourScreenProvider.notifier);
        unawaited(
          liveOnly ? notifier.showAllGames() : notifier.hideFinishedGames(),
        );
      }
    }

    final matches =
        knockoutPresentation == DesktopKnockoutGamesPresentation.matchSeries;
    // Keep the search field under the pointer as filtering narrows the list.
    final canFoldAll = displayRounds.length > 1;
    final showFoldAll =
        canFoldAll ||
        (!compact && buildHeader != null && grouped.rounds.length > 1);
    final toggleAll =
        canFoldAll ? () => setAllRoundsExpanded(allRoundsCollapsed) : null;
    final roundActions =
        compact && buildHeader != null
            ? Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (recentGame != null)
                  PhoneEventAction(
                    key: const ValueKey('phone-event-resume'),
                    label:
                        'Return to ${recentGame.whitePlayer.name} vs ${recentGame.blackPlayer.name}',
                    icon: FIcons.history,
                    onPress:
                        () => unawaited(
                          openTournamentGameTab(
                            ref,
                            recentGame,
                            tournamentTitle,
                            eventGames: grouped.allGames,
                            roundStartsAtById: roundStartsAtById,
                            roundNameById: roundNameById,
                          ),
                        ),
                  ),
                if (displayRounds.length > 1)
                  PhoneEventAction(
                    key: const ValueKey('tournament-games-collapse-all'),
                    label: collapseAllLabel,
                    icon:
                        allRoundsCollapsed
                            ? FIcons.chevronDown
                            : FIcons.chevronUp,
                    onPress: () => setAllRoundsExpanded(allRoundsCollapsed),
                  ),
                PhoneEventAction(
                  label: liveOnly ? 'Show all games' : 'Hide finished games',
                  icon: FIcons.list,
                  onPress: filter,
                ),
                if (grouped.isKnockoutTournament && !combinedSelected)
                  PhoneEventAction(
                    label: matches ? 'Show all boards' : 'Group by match',
                    icon: FIcons.grid2x2,
                    onPress: () {
                      ref
                          .read(
                            tournamentKnockoutGamesPresentationByTabIdProvider(
                              widget.tabId,
                            ).notifier,
                          )
                          .state = matches
                              ? DesktopKnockoutGamesPresentation.allBoards
                              : DesktopKnockoutGamesPresentation.matchSeries;
                    },
                  ),
              ],
            )
            : !showFoldAll
            ? null
            : DesktopKeyboardAction(
              label: collapseAllLabel,
              focusRingRadius: 6,
              onPress: toggleAll,
              child: SizedBox(
                width: compact ? 44 : null,
                height: compact ? 44 : null,
                child: header_icon.DesktopHeaderIconButton(
                  key: const ValueKey<String>('tournament-games-collapse-all'),
                  unboxed: true,
                  disabled: !canFoldAll,
                  message:
                      canFoldAll
                          ? collapseAllLabel
                          : 'No other rounds to collapse',
                  icon:
                      allRoundsCollapsed
                          ? Icons.unfold_more_rounded
                          : Icons.unfold_less_rounded,
                  onPress: toggleAll,
                ),
              ),
            );

    final offerLive =
        compact && (liveFirst || grouped.allGames.any(isPhoneLiveGame));
    final phoneHeader = compact && buildHeader != null;
    final header =
        phoneHeader && _phoneSearch
            ? PhoneEventSearchBar(
              closeLabel: 'Close game search',
              field: search,
              onClose: () {
                _searchController.clear();
                clearSearch();
                setState(() => _phoneSearch = false);
              },
            )
            : buildHeader?.call(search, roundActions);
    final timing =
        cardStreamingEnabled &&
                !watchedGrouped.isLoading &&
                !isRestoringSearch &&
                expandedGames.isNotEmpty &&
                TickerMode.valuesOf(context).enabled
            ? ref.read(eventBoardTimingProvider)
            : null;
    final tabId = widget.tabId;
    if (grouped.loadError != null ||
        !(watchedGrouped.isLoading || isRestoringSearch) ||
        _lastStableGrouped != null) {
      _reportDrawn();
    }
    final watchBar =
        watchKey != null && offerWatch
            ? _WhatToWatchBar(
              watch: watch,
              selected: watchFilter,
              games: watchRoundGames,
              gutter: gutter,
              onPress: (filter) {
                ref.read(whatToWatchProvider(watchKey).notifier).toggle(filter);
                if (_scrollController.hasClients) {
                  _scrollController.jumpTo(0);
                }
              },
            )
            : null;
    // A list under an event header starts behind that header, so what stands
    // above the boards has to scroll with them.
    final watchBarScrolls =
        header != null && !compact && displayRounds.isNotEmpty;
    // An event header folds away while the boards scroll (the shared Home
    // fold); any other header stacks above them as before.
    final content = CollapsingHeaderLayout.wrap(
      header: phoneHeader ? null : header,
      minBodyHeight: 240,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (grouped.loadError != null)
            Expanded(
              child: TournamentGamesLoadError(
                onRetry: () => unawaited(_retryTournamentGames()),
              ),
            )
          else if ((watchedGrouped.isLoading || isRestoringSearch) &&
              _lastStableGrouped == null)
            Expanded(
              child:
                  compact
                      ? const _LoadingState()
                      : GameCardsPending(layout: layout),
            )
          else ...[
            if (buildHeader == null && !widget.preview) ...[
              Padding(
                padding: EdgeInsets.fromLTRB(
                  gutter,
                  compact ? 8 : 12,
                  gutter,
                  4,
                ),
                child: Row(
                  spacing: 8,
                  children: [
                    Expanded(child: search),
                    if (roundActions != null) roundActions,
                  ],
                ),
              ),
              const SizedBox(height: 4),
            ],
            if (watchBar != null && !watchBarScrolls) watchBar,
            if (watchFilter != null && displayRounds.isEmpty)
              Expanded(
                child: Center(
                  child: Text(
                    switch (watchFilter) {
                      WatchFilter.timeTrouble =>
                        'Nobody is in time trouble right now',
                      WatchFilter.upsets => 'No upset in this round yet',
                      _ => 'No such game in this round',
                    },
                    style: TextStyle(
                      color: context.chessColors.secondary,
                      fontSize: 14,
                    ),
                  ),
                ),
              )
            else if (displayRounds.isEmpty &&
                (searching || grouped.matchFormatHeader == null))
              Expanded(
                child: switch ((
                  searching ? null : _beforeStart(grouped),
                  ref.watch(selectedBroadcastModelProvider),
                )) {
                  (final event?, final broadcast?) => EventBeforeStartView(
                    event: event,
                    broadcast: broadcast,
                  ),
                  _ => TournamentGamesEmptyState(
                    query: persistedQuery,
                    liveOnly: liveOnly,
                    roundsScheduled: grouped.rounds.isNotEmpty,
                    onClearSearch: () {
                      _searchController.clear();
                      clearSearch();
                      _searchFocus.requestFocus();
                    },
                    onShowAll: filter,
                  ),
                },
              )
            else
              Expanded(
                // Rebuilds only when the card column count changes, not on every
                // resize frame; the grid itself still re-lays out at the new width.
                child: BucketedLayoutBuilder<int>(
                  bucket:
                      (constraints) =>
                          compact
                              ? PhoneCardMetrics.columnsFor(
                                viewMode,
                                constraints.maxWidth - gutter * 2,
                              )
                              : DesktopGameCardsFlow.columnCountForWidth(
                                layout,
                                (constraints.maxWidth - gutter * 2)
                                    .clamp(0, double.infinity)
                                    .toDouble(),
                              ),
                  builder: (context, cardColumns) {
                    // Row stride for ArrowUp/ArrowDown must match the on-screen
                    // grid. Grid/list/compact rounds all render at the same column
                    // count (the ListView eats 24px of padding on each side).
                    // Match/knockout/team rounds aren't a uniform grid, so keep the
                    // flat single-step walk there.
                    final isMatchStyle =
                        (grouped.isKnockoutTournament &&
                            knockoutPresentation ==
                                DesktopKnockoutGamesPresentation.matchSeries) ||
                        isTeamEvent;
                    final keyboardColumns = isMatchStyle ? 1 : cardColumns;
                    return DesktopGroupedGameKeyboardFocus(
                      scopeId: tournamentScopeId,
                      groups: keyboardGroups,
                      scrollController: _scrollController,
                      resolveColumnCount: (_) => keyboardColumns,
                      resolveVerticalGameIndex:
                          combinedData == null
                              ? null
                              : (id, index, columns, forward) =>
                                  combinedVerticalGameIndex(
                                    combinedData
                                        .sourcesFor(id)
                                        .where(
                                          (source) =>
                                              sourceExpansion[source.roundId] ??
                                              true,
                                        )
                                        .toList(),
                                    index,
                                    columns,
                                    forward,
                                  ),
                      onActivateGroup: toggleRound,
                      onActivateGame:
                          (game) => openTournamentGameTab(
                            ref,
                            game,
                            tournamentTitle,
                            eventGames: grouped.allGames,
                            roundNameById: roundNameById,
                          ),
                      builder:
                          (
                            context,
                            selection,
                            selectGroup,
                            selectGame,
                            keyForGroup,
                            keyForGame,
                          ) => EventPlayerMarks(
                            onFire: watch.onFire,
                            unbeaten: watch.unbeaten,
                            pool: watch.pool,
                            lowClock:
                                offerWatch
                                    ? timeTroubleSeconds(watch.pool)
                                    : null,
                            child: _TournamentGamesScope(
                              keysByGameId: liveBatchKeyByGameId,
                              eventId:
                                  widget.preview ? null : widget.tournamentId,
                              onBoardPaint:
                                  timing != null && timing.isPending(tabId)
                                      ? () => timing.boardBuilt(tabId)
                                      : null,
                              child: NotificationListener<ScrollNotification>(
                                onNotification: _handleScrollNotification,
                                child: CustomScrollView(
                                  key: PageStorageKey<String>(
                                    compact ? phonePage : page,
                                  ),
                                  controller: _scrollController,
                                  physics: const DesktopScrollPhysics(),
                                  // A small overscan keeps wheel/trackpad scrolling
                                  // smooth without mounting an entire 1,000-board
                                  // broadcast and its realtime subscriptions.
                                  // Flutter's sliver builder is the RecyclerView
                                  // equivalent. Keep a small prefetch band so a
                                  // fast wheel scroll stays smooth without eagerly
                                  // mounting several extra rows of chessboards.
                                  scrollCacheExtent:
                                      const ScrollCacheExtent.viewport(0.15),
                                  slivers: [
                                    if (header != null && !compact)
                                      const CollapsingHeaderSpacer(),
                                    if (watchBar != null && watchBarScrolls)
                                      SliverToBoxAdapter(child: watchBar),
                                    SliverPadding(
                                      padding: EdgeInsets.fromLTRB(
                                        gutter,
                                        0,
                                        gutter,
                                        compact ? (offerLive ? 144 : 84) : 24,
                                      ),
                                      sliver: SliverMainAxisGroup(
                                        slivers: [
                                          // Match-format tournaments (e.g. "12-game Match" —
                                          // Carlsen vs Nepo) get one summary above the rounds.
                                          if (grouped.matchFormatHeader !=
                                                  null &&
                                              knockoutPresentation ==
                                                  DesktopKnockoutGamesPresentation
                                                      .matchSeries)
                                            SliverToBoxAdapter(
                                              child: _MatchHeaderBanner(
                                                match:
                                                    grouped.matchFormatHeader!,
                                              ),
                                            ),
                                          for (final round in displayRounds)
                                            _RoundSliverSection(
                                              key: ValueKey<String>(round.id),
                                              scopeId: tournamentScopeId,
                                              selectedGameId:
                                                  compact
                                                      ? recentGame?.gameId
                                                      : selection?.groupId ==
                                                          round.id
                                                      ? selection?.gameId
                                                      : null,
                                              onSelectGame:
                                                  (gameId) => selectGame(
                                                    round.id,
                                                    gameId,
                                                  ),
                                              keyForGame:
                                                  (gameId) => keyForGame(
                                                    round.id,
                                                    gameId,
                                                  ),
                                              selectedHeader:
                                                  selection?.isGroup == true &&
                                                  selection?.groupId ==
                                                      round.id,
                                              onSelectHeader: selectGroup,
                                              headerKey: keyForGroup(round.id),
                                              round: round,
                                              expanded: isRoundExpanded(round),
                                              onToggle:
                                                  compact &&
                                                          persistedQuery
                                                              .isNotEmpty
                                                      ? null
                                                      : () =>
                                                          toggleRound(round.id),
                                              games: orderedGames[round.id]!,
                                              sources:
                                                  sources[round.id] ?? const [],
                                              eventGames: grouped.allGames,
                                              tournamentTitle: tournamentTitle,
                                              layout: layout,
                                              columns: cardColumns,
                                              isKnockout:
                                                  grouped
                                                      .isKnockoutTournament &&
                                                  knockoutPresentation ==
                                                      DesktopKnockoutGamesPresentation
                                                          .matchSeries,
                                              isTeamEvent: isTeamEvent,
                                              roundStartsAtById:
                                                  roundStartsAtById,
                                              roundNameById: roundNameById,
                                              streamingEnabled:
                                                  cardStreamingEnabled,
                                            ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                    );
                  },
                ),
              ),
          ],
        ],
      ),
    );
    if (widget.preview) return PhoneTournamentCards(child: content);
    if (memory == null || header == null) return content;
    final frame = PhoneEventListFrame(
      searching: _phoneSearch,
      liveFirst: memory.liveFirst,
      onSearch: () {
        setState(() => _phoneSearch = true);
        _searchFocus.requestFocus();
      },
      onLiveFirst:
          offerLive
              ? () {
                setState(() => memory.liveFirst = !memory.liveFirst);
                if (memory.liveFirst && _scrollController.hasClients) {
                  _scrollController.jumpTo(0);
                }
              }
              : null,
      child: content,
    );
    return PhoneTournamentCards(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [header, Expanded(child: PhoneEventBody(child: frame))],
      ),
    );
  }
}

/// Move whole team matches together. Changing the order of boards within a
/// match would also change which team appears on the left of its score.
List<GamesTourModel> _liveTeamMatchesFirst(List<GamesTourModel> games) {
  final active = <GamesTourModel>[];
  final rest = <GamesTourModel>[];
  for (final team in buildDesktopTeamMatchGroups(games)) {
    final boards = team.gameModels;
    (boards.any(isPhoneLiveGame) ? active : rest).addAll(boards);
  }
  return [...active, ...rest];
}

final _desktopCardPgnProvider = FutureProvider.autoDispose
    .family<String?, String>((ref, gameId) async {
      final id = gameId.trim();
      if (id.isEmpty) return null;

      final pgn = await ref.read(gameRepositoryProvider).getGamePgn(id);
      final trimmed = pgn?.trim();
      return pgnHasMoves(trimmed) ? trimmed : null;
    });

/// In short landscape windows a video or keyboard can leave little vertical
/// space. Keep the entire message and any retry action reachable.
Widget _gamesNotice(BuildContext context, {required Widget child}) => Center(
  child:
      isCompactWebLayout(context)
          ? SingleChildScrollView(primary: false, child: child)
          : child,
);

class TournamentGamesHeaderControls extends ConsumerWidget {
  const TournamentGamesHeaderControls({
    super.key,
    required this.tabId,
    required this.showKnockoutPresentation,
    this.compact = false,
  });

  final String tabId;
  final bool showKnockoutPresentation;
  final bool compact;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final combined = ref.watch(combinedTournamentSelectedProvider);
    final displayMode =
        combined
            ? ref.watch(combinedTournamentDisplayModeProvider)
            : ref.watch(gamesTourScreenProvider).valueOrNull?.gameDisplayMode ??
                GameDisplayMode.all;
    final liveOnly = displayMode == GameDisplayMode.hideFinishedGames;
    final knockoutPresentation =
        showKnockoutPresentation &&
                !ref.watch(combinedTournamentSelectedProvider)
            ? ref.watch(
              tournamentKnockoutGamesPresentationByTabIdProvider(tabId),
            )
            : null;

    final filters = DesktopLiveGamesButton(
      pressed: liveOnly,
      height: compact ? 44 : 38,
      onPress: () {
        if (combined) {
          ref.read(combinedTournamentDisplayModeProvider.notifier).state =
              liveOnly
                  ? GameDisplayMode.all
                  : GameDisplayMode.hideFinishedGames;
        } else {
          final notifier = ref.read(gamesTourScreenProvider.notifier);
          unawaited(
            liveOnly ? notifier.showAllGames() : notifier.hideFinishedGames(),
          );
        }
      },
    );
    final presentation =
        knockoutPresentation == null
            ? null
            : DesktopSegmentedTabs<DesktopKnockoutGamesPresentation>(
              tabs: [
                DesktopSegmentedTab(
                  value: DesktopKnockoutGamesPresentation.matchSeries,
                  label: compact ? 'Matches' : 'Match series',
                  icon: compact ? null : Icons.account_tree_outlined,
                ),
                DesktopSegmentedTab(
                  value: DesktopKnockoutGamesPresentation.allBoards,
                  label: 'All boards',
                  icon: compact ? null : Icons.grid_view_outlined,
                ),
              ],
              selected: knockoutPresentation,
              height: compact ? 44 : 38,
              wrap: compact,
              onChanged:
                  (next) =>
                      ref
                          .read(
                            tournamentKnockoutGamesPresentationByTabIdProvider(
                              tabId,
                            ).notifier,
                          )
                          .state = next,
            );
    if (compact) {
      return Wrap(
        spacing: 8,
        runSpacing: 4,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          filters,
          const GameViewModeToggle(buttonSize: 44),
          if (presentation != null) presentation,
        ],
      );
    }
    return Wrap(
      spacing: 10,
      runSpacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        filters,
        if (presentation != null) presentation,
        const GameViewModeToggle(segmented: true, buttonSize: 38),
      ],
    );
  }
}

/// Game-count label rendered next to the segment tabs so the controllers
/// can hug the right edge of the bar without a leading text block pushing
/// them inward. Hidden until the grouped provider resolves a non-zero
/// count so a fresh tab doesn't briefly read "0 games".
class TournamentGamesCountLabel extends ConsumerWidget {
  const TournamentGamesCountLabel({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Combined shows no tally: it counts only the boards loaded so far.
    if (ref.watch(combinedTournamentSelectedProvider)) {
      return const SizedBox.shrink();
    }
    final grouped = ref.watch(gamesTourGroupedProvider);
    final totalGames = grouped.allGames.length;
    if (grouped.loadError != null) {
      return Text(
        'Games unavailable',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          color: context.chessColors.secondary,
          fontSize: 12,
          fontWeight: FontWeight.w600,
        ),
      );
    }
    if (grouped.isLoading) {
      return Text(
        'Loading games…',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          color: context.chessColors.secondary,
          fontSize: 12,
          fontWeight: FontWeight.w600,
        ),
      );
    }
    if (totalGames == 0) {
      return const SizedBox.shrink();
    }
    return Text(
      totalGames == 1 ? '1 game' : '$totalGames games',
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        color: context.chessColors.secondary,
        fontSize: 12,
        fontWeight: FontWeight.w600,
      ),
    );
  }
}

/// One line of filters above a big round. A filter that matches nothing is not
/// there, unless it is the one picked; what the picked one means stands beside
/// it.
class _WhatToWatchBar extends ConsumerWidget {
  const _WhatToWatchBar({
    required this.watch,
    required this.selected,
    required this.games,
    required this.gutter,
    required this.onPress,
  });

  final WhatToWatchState watch;
  final WatchFilter? selected;
  final List<GamesTourModel> games;
  final double gutter;
  final ValueChanged<WatchFilter> onPress;

  /// The heart for somebody without an account: they pick players of this
  /// round, sign in to keep them, and see their games.
  Future<void> _invite(BuildContext context, WidgetRef ref) async {
    final players = roundPlayers(games, visitorCountry(ref));
    if (players.isEmpty) {
      await requestVisitorGate(context, VisitorGateAction.favoritePlayer);
      return;
    }
    var picked = false;
    final signedIn = await requestVisitorSheet(
      () => showVisitorPlayerPicks(
        context,
        players,
        onKeep: (players) => picked = players.isNotEmpty,
      ),
    );
    if (signedIn && picked && context.mounted) onPress(WatchFilter.favorites);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final counts = {
      for (final filter in WatchFilter.values)
        filter:
            games
                .where((game) => watch.gamesOf(filter).contains(game.gameId))
                .length,
    };
    // Where most of the field shares a country it says nothing.
    if (counts[WatchFilter.countrymen]! * 2 > games.length) {
      counts[WatchFilter.countrymen] = 0;
    }
    final selected = this.selected;
    // Somebody without an account follows nobody yet. The heart is there all
    // the same and says how to begin.
    final visitor = ref.watch(webVisitorProvider);
    bool invites(WatchFilter filter) =>
        visitor && filter == WatchFilter.favorites;
    final shown = [
      for (final filter in WatchFilter.values)
        if (counts[filter]! > 0 || filter == selected || invites(filter))
          filter,
    ];
    if (shown.isEmpty) return const SizedBox.shrink();
    final compact = isCompactWebLayout(context);
    final buttons = [
      for (final filter in shown)
        DesktopWatchFilterButton(
          key: ValueKey<String>('what-to-watch:${filter.name}'),
          filter: filter,
          meaning:
              invites(filter)
                  ? 'Sign up to follow your players'
                  : watchFilterMeaning(filter, pool: watch.pool),
          count: invites(filter) ? null : counts[filter],
          pressed: selected == filter,
          height: compact ? 44 : desktopToolbarControlHeight,
          horizontalPadding: compact ? 8 : 11,
          country:
              filter == WatchFilter.countrymen
                  ? ref
                          .watch(countryDropdownProvider)
                          .valueOrNull
                          ?.countryCode ??
                      ''
                  : '',
          onPress:
              () =>
                  invites(filter)
                      ? unawaited(_invite(context, ref))
                      : onPress(filter),
        ),
    ];
    if (compact) {
      // One line that always fits, and nothing more: a phone has no room for
      // what the picked one means.
      return Padding(
        padding: EdgeInsets.fromLTRB(gutter, 4, gutter, 6),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Row(spacing: 5, children: buttons),
        ),
      );
    }
    final meaning =
        selected == null
            ? null
            : Text(
              watchFilterMeaning(selected, pool: watch.pool),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: context.chessColors.secondary,
                fontSize: 13,
              ),
            );
    return Padding(
      padding: EdgeInsets.fromLTRB(gutter, 4, gutter, 8),
      // Always one line, so that picking a filter does not move the boards.
      child: LayoutBuilder(
        builder:
            (context, constraints) => Row(
              children: [
                ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: constraints.maxWidth),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Row(spacing: 6, children: buttons),
                  ),
                ),
                if (meaning != null)
                  Flexible(
                    child: Padding(
                      padding: const EdgeInsets.only(left: 12),
                      child: meaning,
                    ),
                  ),
              ],
            ),
      ),
    );
  }
}

class _RoundSliverSection extends ConsumerWidget {
  const _RoundSliverSection({
    super.key,
    required this.scopeId,
    required this.selectedGameId,
    required this.onSelectGame,
    required this.keyForGame,
    required this.selectedHeader,
    required this.onSelectHeader,
    required this.headerKey,
    required this.round,
    required this.expanded,
    required this.onToggle,
    required this.games,
    required this.eventGames,
    required this.tournamentTitle,
    required this.layout,
    required this.columns,
    required this.isKnockout,
    required this.isTeamEvent,
    required this.roundStartsAtById,
    required this.roundNameById,
    required this.streamingEnabled,
    this.sources = const [],
  });

  final String scopeId;
  final String? selectedGameId;
  final ValueChanged<String> onSelectGame;
  final Key Function(String gameId) keyForGame;
  final bool selectedHeader;
  final ValueChanged<String> onSelectHeader;
  final Key headerKey;
  final GamesAppBarModel round;

  final bool expanded;
  final VoidCallback? onToggle;
  final List<GamesTourModel> games;
  final List<GamesTourModel> eventGames;
  final String tournamentTitle;
  final DesktopCardLayout layout;
  final int columns;
  final bool isKnockout;
  final bool isTeamEvent;
  final Map<String, DateTime?> roundStartsAtById;
  final Map<String, String> roundNameById;
  final bool streamingEnabled;
  final List<GamesTourSourceSection> sources;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // For knockout-style stages, group games by player pairing. Tournament
    // state is already the trusted format signal; modern feeds may publish a
    // whole playoff stage without legacy `game-N` round slugs.
    final showMatches =
        isKnockout && KnockoutMatchDetector.canGroupConfirmedKnockout(games);
    final showTeamMatches = isTeamEvent && desktopRoundHasTeamPairings(games);

    final contentSlivers = <Widget>[];
    if (expanded) {
      if (sources.isNotEmpty) {
        for (final source in sources) {
          final sourceExpanded =
              ref.watch(combinedGroupExpansionProvider)[source.roundId] ?? true;
          final heading = CombinedGroupHeader(
            label: source.label,
            expanded: sourceExpanded,
            onToggle:
                () => ref
                    .read(combinedGroupExpansionProvider.notifier)
                    .toggle(source.roundId),
          );
          contentSlivers.addAll([
            SliverToBoxAdapter(
              key: ValueKey('combined-source-heading:${source.roundId}'),
              child:
                  sourceExpanded
                      ? _CombinedRoundWatch(
                        roundId: source.roundId,
                        child: heading,
                      )
                      : heading,
            ),
            if (sourceExpanded)
              _TournamentGamesSliverGrid(
                key: ValueKey('combined-source-grid:${source.roundId}'),
                scopeId: scopeId,
                selectedGameId: selectedGameId,
                onSelectGame: onSelectGame,
                keyForGame: keyForGame,
                games: source.games,
                eventGames: eventGames,
                tournamentTitle: tournamentTitle,
                layout: layout,
                columns: columns,
                roundStartsAtById: roundStartsAtById,
                roundNameById: roundNameById,
                streamingEnabled: streamingEnabled,
              ),
            const SliverToBoxAdapter(child: SizedBox(height: 16)),
          ]);
        }
      } else if (showTeamMatches) {
        // WEB PARITY (BoardGrid.tsx:366 `key={board.id}`, StackedRounds.tsx
        // section keys): a sliver list is matched positionally, so an
        // unkeyed run of [header, grid, header, grid, ...] re-inflates
        // every group after the first structural change. Keying each
        // group's slivers by its own identity lets a refresh MOVE them
        // instead of rebuilding the whole wall.
        final teamGroups = buildDesktopTeamMatchGroups(games);
        for (final group in teamGroups) {
          final groupKey = '${group.leftTeam}|${group.rightTeam}';
          contentSlivers
            ..add(
              SliverToBoxAdapter(
                key: ValueKey<String>(
                  'team-match-header:$scopeId:${round.id}:$groupKey',
                ),
                child: _TeamMatchHeader(group: group),
              ),
            )
            ..add(const SliverToBoxAdapter(child: SizedBox(height: 8)))
            ..add(
              _TournamentGamesSliverGrid(
                key: ValueKey<String>(
                  'team-match-grid:$scopeId:${round.id}:$groupKey',
                ),
                scopeId: scopeId,
                selectedGameId: selectedGameId,
                onSelectGame: onSelectGame,
                keyForGame: keyForGame,
                games: group.gameModels,
                eventGames: eventGames,
                tournamentTitle: tournamentTitle,
                layout: layout,
                columns: columns,
                centerSparseRow: true,
                roundStartsAtById: roundStartsAtById,
                roundNameById: roundNameById,
                streamingEnabled: streamingEnabled,
              ),
            )
            ..add(const SliverToBoxAdapter(child: SizedBox(height: 12)));
        }
      } else if (showMatches) {
        for (final section in desktopKnockoutMatchSections(games)) {
          contentSlivers.add(
            _MatchSliverSection(
              key: ValueKey<String>('${round.id}:${section.key}'),
              expansionKey: (
                scopeId: scopeId,
                roundId: round.id,
                matchId: section.key,
              ),
              scopeId: scopeId,
              selectedGameId: selectedGameId,
              onSelectGame: onSelectGame,
              keyForGame: keyForGame,
              header: section.header,
              totalChessGroups: section.totalChessGroups,
              matchPlayAnchors: section.anchorIsWhiteById,
              matchPlayChronology: section.matchPlayChronology,
              eventGames: eventGames,
              tournamentTitle: tournamentTitle,
              layout: layout,
              columns: columns,
              roundStartsAtById: roundStartsAtById,
              roundNameById: roundNameById,
              streamingEnabled: streamingEnabled,
            ),
          );
        }
      } else {
        contentSlivers.add(
          _TournamentGamesSliverGrid(
            key: ValueKey<String>('round-grid:$scopeId:${round.id}'),
            scopeId: scopeId,
            selectedGameId: selectedGameId,
            onSelectGame: onSelectGame,
            keyForGame: keyForGame,
            games: games,
            eventGames: eventGames,
            tournamentTitle: tournamentTitle,
            layout: layout,
            columns: columns,
            roundStartsAtById: roundStartsAtById,
            roundNameById: roundNameById,
            streamingEnabled: streamingEnabled,
          ),
        );
      }
    }

    return SliverMainAxisGroup(
      slivers: [
        SliverToBoxAdapter(
          child: DesktopGroupedGameKeyboardHeader(
            itemKey: headerKey,
            groupId: round.id,
            onSelect: onSelectHeader,
            child: RoundHeaderCard(
              round: round,
              gameCount: games.length,
              expanded: expanded,
              selected: selectedHeader,
              onToggle: onToggle,
            ),
          ),
        ),
        if (expanded && isCompactWebLayout(context))
          const SliverToBoxAdapter(child: SizedBox(height: 8)),
        ...contentSlivers,
        const SliverToBoxAdapter(child: SizedBox(height: 12)),
      ],
    );
  }
}

class _TournamentGamesSliverGrid extends StatelessWidget {
  const _TournamentGamesSliverGrid({
    super.key,
    required this.scopeId,
    required this.selectedGameId,
    required this.onSelectGame,
    required this.keyForGame,
    required this.games,
    required this.eventGames,
    required this.tournamentTitle,
    required this.layout,
    required this.columns,
    required this.roundStartsAtById,
    required this.roundNameById,
    required this.streamingEnabled,
    this.centerSparseRow = false,
    this.matchPlayAnchors,
  });

  final String scopeId;
  final String? selectedGameId;
  final ValueChanged<String> onSelectGame;
  final Key Function(String gameId) keyForGame;
  final List<GamesTourModel> games;

  /// Match-play cards: per game id, whether side A has White. Null renders
  /// every card by colour, as always.
  final Map<String, bool>? matchPlayAnchors;
  final List<GamesTourModel> eventGames;
  final String tournamentTitle;
  final DesktopCardLayout layout;
  final int columns;
  final bool centerSparseRow;
  final Map<String, DateTime?> roundStartsAtById;
  final Map<String, String> roundNameById;
  final bool streamingEnabled;

  @override
  Widget build(BuildContext context) {
    if (!centerSparseRow || games.isEmpty || games.length >= columns) {
      return _buildGrid(context, crossAxisCount: columns);
    }

    if (isCompactWebLayout(context)) {
      // Centre sparse groups with the same tile width as a full phone row.
      return _buildGrid(context, crossAxisCount: games.length);
    }

    // Build the grid and child delegate once outside SliverLayoutBuilder so
    // scroll-offset changes don't recreate SliverChildBuilderDelegate and
    // force RenderSliverMultiBoxAdaptor.performRebuild() on every mounted card.
    final sparseColumns = desktopCenteredSparseRowColumns(
      itemCount: games.length,
      columns: columns,
    );
    final grid = _buildGrid(context, crossAxisCount: sparseColumns);
    final spacing = DesktopGameCardsFlow.metricsFor(layout).spacing;
    return SliverLayoutBuilder(
      builder: (context, constraints) {
        final padding = desktopCenteredSparseRowPadding(
          availableWidth: constraints.crossAxisExtent,
          itemCount: games.length,
          columns: columns,
          spacing: spacing,
        );
        return SliverPadding(
          padding: EdgeInsets.symmetric(horizontal: padding),
          sliver: grid,
        );
      },
    );
  }

  Widget _buildGrid(BuildContext context, {required int crossAxisCount}) {
    final metrics = DesktopGameCardsFlow.metricsFor(layout);
    final gridDelegate =
        layout == DesktopCardLayout.grid
            ? DesktopBoardCardGridDelegate(crossAxisCount: crossAxisCount)
            : SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: crossAxisCount,
              mainAxisSpacing: metrics.spacing,
              crossAxisSpacing: metrics.spacing,
              mainAxisExtent: metrics.tileHeight,
            );
    final indexByGameId = <String, int>{
      for (var index = 0; index < games.length; index++)
        games[index].gameId: index,
    };
    final delegate = SliverChildBuilderDelegate(
      (context, index) {
        final game = games[index];
        // WEB PARITY (.ce-cell `contain: layout paint`, components.css): a
        // card's own clock/eval repaint must not dirty its neighbours.
        // WEB PARITY (BoardGrid.tsx:366 `key={board.id}` + TanStack row
        // recycling): the card's identity key lives on the delegate's
        // own child, and `findChildIndexCallback` maps it back to its
        // index, so a filtered/reordered round moves a card's element
        // instead of destroying and re-inflating it (and its Realtime
        // subscription).
        // The identity key stays on the outermost child, which in list view
        // also draws the row's divider.
        return _GameRowSlot(
          key: ValueKey<String>('tournament-lazy-card:$scopeId:${game.gameId}'),
          index: index,
          listRow: layout == DesktopCardLayout.list,
          child: _BoardBoundary(
            onPaint: _TournamentGamesScope.maybeOf(context)?.onBoardPaint,
            child: _CombinedRoundWatch(
              roundId: game.roundId,
              child: DesktopGameKeyboardItem(
                itemKey: keyForGame(game.gameId),
                gameId: game.gameId,
                onSelect: onSelectGame,
                child: LiveDesktopGameCard(
                  game: game,
                  eventGames: eventGames,
                  tournamentTitle: tournamentTitle,
                  matchPlayAnchorIsWhite: matchPlayAnchors?[game.gameId],
                  layout: layout,
                  selected: selectedGameId == game.gameId,
                  roundStartsAtById: roundStartsAtById,
                  roundNameById: roundNameById,
                  streamingEnabled:
                      streamingEnabled && !game.gameStatus.isFinished,
                  // No event-size cap: only mounted (on-screen) cards evaluate,
                  // fallback pauses while the grid scrolls, and the engine caps
                  // its own low-priority backlog. Capping by event size left
                  // every board without an eval in large team events.
                  allowStockfishFallback: true,
                ),
              ),
            ),
          ),
        );
      },
      childCount: games.length,
      findChildIndexCallback: (Key key) {
        if (key is! ValueKey<String>) return null;
        final prefix = 'tournament-lazy-card:$scopeId:';
        final value = key.value;
        if (!value.startsWith(prefix)) return null;
        final gameId = value.substring(prefix.length);
        return indexByGameId[gameId];
      },
      // Cards outside the viewport must dispose their Riverpod listeners.
      // Selection lives in DesktopGameKeyboardFocus, not in card State, so
      // keeping every historical child alive only wastes realtime/CPU work.
      addAutomaticKeepAlives: false,
      // Each child already has an explicit RepaintBoundary above. Avoid the
      // delegate adding a second layer around the same expensive mini-board.
      addRepaintBoundaries: false,
    );
    if (layout == DesktopCardLayout.list) {
      // List view: one panel per round holds every row (Home v3).
      return DesktopGameListPanelScope(
        child: DecoratedSliver(
          decoration: desktopGameListPanelDecoration(context),
          sliver: SliverPadding(
            padding: const EdgeInsets.symmetric(
              vertical: kGameListPanelPadding,
            ),
            sliver: SliverFixedExtentList(
              itemExtent: metrics.tileHeight,
              delegate: delegate,
            ),
          ),
        ),
      );
    }
    return Builder(
      builder: (context) {
        if (!isCompactWebLayout(context)) {
          return SliverGrid(gridDelegate: gridDelegate, delegate: delegate);
        }
        final miniature = columns > 1;
        final screenHeight = MediaQuery.sizeOf(context).height;
        return SliverLayoutBuilder(
          builder: (context, constraints) {
            final available = constraints.crossAxisExtent;
            final tile = PhoneCardMetrics.fit(
              available: available,
              screenHeight: screenHeight,
              layout: layout,
              columns: columns,
            );
            final grid = SliverGrid(
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: crossAxisCount,
                mainAxisSpacing: PhoneCardMetrics.gap,
                crossAxisSpacing: PhoneCardMetrics.gap,
                mainAxisExtent: tile.height,
              ),
              delegate: delegate,
            );
            final used =
                tile.width * crossAxisCount +
                PhoneCardMetrics.gap * (crossAxisCount - 1);
            return SliverPadding(
              padding: EdgeInsets.symmetric(
                horizontal: ((available - used) / 2).clamp(0.0, available),
              ),
              sliver: miniature ? PhonePreviewGrid(child: grid) : grid,
            );
          },
        );
      },
    );
  }
}

/// A lazy grid/list child: carries the row's identity key and, in list view,
/// the hairline above every row but the first.
class _GameRowSlot extends StatelessWidget {
  const _GameRowSlot({
    super.key,
    required this.index,
    required this.listRow,
    required this.child,
  });

  final int index;
  final bool listRow;
  final Widget child;

  @override
  Widget build(BuildContext context) =>
      listRow ? desktopGameListRowDivider(context, index, child) : child;
}

class _TeamMatchHeader extends StatelessWidget {
  const _TeamMatchHeader({required this.group});

  final DesktopTeamMatchGroup group;

  @override
  Widget build(BuildContext context) {
    final score = group.score;
    final leftScore = formatDesktopTeamMatchScore(score.left);
    final rightScore = formatDesktopTeamMatchScore(score.right);
    final leftColor =
        score.isDraw
            ? context.chessColors.foreground
            : score.left > score.right
            ? context.chessColors.accent
            : context.chessColors.error;
    final rightColor =
        score.isDraw
            ? context.chessColors.foreground
            : score.right > score.left
            ? context.chessColors.accent
            : context.chessColors.error;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: context.chessColors.panel,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: context.chessColors.divider),
      ),
      child: Row(
        children: [
          Expanded(
            child: _TeamMatchSideLabel(
              name: group.leftTeam,
              flag: desktopTeamMatchFlagCode(
                teamName: group.leftTeam,
                players: group.leftPlayers,
              ),
              fideId:
                  group.leftPlayers
                      .map((player) => player.fideId)
                      .whereType<int>()
                      .where((id) => id > 0)
                      .firstOrNull,
              playerName:
                  group.leftPlayers
                      .map((player) => player.name.trim())
                      .where((name) => name.isNotEmpty)
                      .firstOrNull,
              isRight: false,
            ),
          ),
          const SizedBox(width: 12),
          _TeamScoreText(label: leftScore, color: leftColor),
          const SizedBox(width: 10),
          Text(
            'VS',
            style: TextStyle(
              color: context.chessColors.metadata,
              fontSize: 11,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.7,
            ),
          ),
          const SizedBox(width: 10),
          _TeamScoreText(label: rightScore, color: rightColor),
          const SizedBox(width: 12),
          Expanded(
            child: _TeamMatchSideLabel(
              name: group.rightTeam,
              flag: desktopTeamMatchFlagCode(
                teamName: group.rightTeam,
                players: group.rightPlayers,
              ),
              fideId:
                  group.rightPlayers
                      .map((player) => player.fideId)
                      .whereType<int>()
                      .where((id) => id > 0)
                      .firstOrNull,
              playerName:
                  group.rightPlayers
                      .map((player) => player.name.trim())
                      .where((name) => name.isNotEmpty)
                      .firstOrNull,
              isRight: true,
            ),
          ),
        ],
      ),
    );
  }
}

class _TeamMatchSideLabel extends StatelessWidget {
  const _TeamMatchSideLabel({
    required this.name,
    required this.flag,
    required this.fideId,
    required this.playerName,
    required this.isRight,
  });

  final String name;
  final String? flag;
  final int? fideId;
  final String? playerName;
  final bool isRight;

  @override
  Widget build(BuildContext context) {
    final federation = (flag ?? name).trim();
    final flagWidget =
        federation.isEmpty
            ? const SizedBox.shrink()
            : BackfilledFederationFlag(
              federation: federation,
              fideId: fideId,
              playerName: playerName,
              width: 20,
              height: 14,
              borderRadius: BorderRadius.circular(2),
            );
    final nameWidget = Flexible(
      fit: FlexFit.loose,
      child: Text(
        name,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        textAlign: isRight ? TextAlign.start : TextAlign.end,
        style: TextStyle(
          color: context.chessColors.foreground,
          fontSize: 14,
          fontWeight: FontWeight.w700,
        ),
      ),
    );

    return Row(
      mainAxisAlignment:
          isRight ? MainAxisAlignment.start : MainAxisAlignment.end,
      children:
          isRight
              ? [
                nameWidget,
                if (federation.isNotEmpty) ...[
                  const SizedBox(width: 8),
                  flagWidget,
                ],
              ]
              : [
                if (federation.isNotEmpty) ...[
                  flagWidget,
                  const SizedBox(width: 8),
                ],
                nameWidget,
              ],
    );
  }
}

class _TeamScoreText extends StatelessWidget {
  const _TeamScoreText({required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 34,
      child: Text(
        label,
        textAlign: TextAlign.center,
        style: TextStyle(
          color: color,
          fontSize: 15,
          fontWeight: FontWeight.w800,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
    );
  }
}

/// Builds the production lazy tournament-card sliver in isolation.
///
/// This intentionally exposes only a test seam, not a second rendering path:
/// stress regressions exercise the same [_TournamentGamesSliverGrid], live
/// batch scoping, and [LiveDesktopGameCard] lifecycle used by
/// [TournamentGamesView].
@visibleForTesting
Widget buildLazyTournamentGamesViewportForTesting({
  required List<GamesTourModel> games,
  required ScrollController scrollController,
  ValueChanged<String>? onSelectGame,
  DesktopCardLayout layout = DesktopCardLayout.compact,
  bool streamingEnabled = true,
  double cacheExtent = 400,
  String scopeId = 'tournament-lazy-stress',
}) {
  final batchKeys =
      streamingEnabled
          ? liveBatchKeysForGames(
            games: games,
            scopePrefix: 'desktop_context:$scopeId',
            includeFinishedGames: true,
          )
          : const <String, LiveGamesBatchKey>{};
  return LayoutBuilder(
    builder: (context, constraints) {
      final columns = DesktopGameCardsFlow.columnCountForWidth(
        layout,
        constraints.maxWidth,
      );
      return _TournamentGamesScope(
        keysByGameId: batchKeys,
        eventId: scopeId,
        child: CustomScrollView(
          controller: scrollController,
          scrollCacheExtent: ScrollCacheExtent.pixels(cacheExtent),
          slivers: [
            SliverPadding(
              padding: const EdgeInsets.all(24),
              sliver: _TournamentGamesSliverGrid(
                scopeId: scopeId,
                selectedGameId: null,
                onSelectGame: onSelectGame ?? (_) {},
                keyForGame:
                    (gameId) => ValueKey<String>(
                      'tournament-lazy-stress-item:$scopeId:$gameId',
                    ),
                games: games,
                eventGames: games,
                tournamentTitle: 'Stress fixture',
                layout: layout,
                columns: columns,
                roundStartsAtById: const <String, DateTime?>{},
                roundNameById: const <String, String>{},
                streamingEnabled: streamingEnabled,
              ),
            ),
          ],
        ),
      );
    },
  );
}

class _MatchSliverSection extends ConsumerWidget {
  const _MatchSliverSection({
    super.key,
    required this.expansionKey,
    required this.scopeId,
    required this.selectedGameId,
    required this.onSelectGame,
    required this.keyForGame,
    required this.header,
    required this.totalChessGroups,
    this.matchPlayAnchors,
    this.matchPlayChronology,
    required this.eventGames,
    required this.tournamentTitle,
    required this.layout,
    required this.columns,
    required this.roundStartsAtById,
    required this.roundNameById,
    required this.streamingEnabled,
  });

  final _TournamentMatchExpansionKey expansionKey;
  final String scopeId;
  final String? selectedGameId;
  final ValueChanged<String> onSelectGame;
  final Key Function(String gameId) keyForGame;
  final MatchHeaderModel header;
  final List<({String label, String? score, List<GamesTourModel> games})>
  totalChessGroups;

  /// Match play: per game id, whether side A has White (cards keep A first).
  /// Null for every other knockout round.
  final Map<String, bool>? matchPlayAnchors;

  /// Match play: the match, game 1 first. Null for every other round.
  final List<MatchPlayGameFacts>? matchPlayChronology;
  final List<GamesTourModel> eventGames;
  final String tournamentTitle;
  final DesktopCardLayout layout;
  final int columns;
  final Map<String, DateTime?> roundStartsAtById;
  final Map<String, String> roundNameById;
  final bool streamingEnabled;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final expanded = ref.watch(_tournamentMatchExpandedProvider(expansionKey));
    final anchors = matchPlayAnchors;
    final chronology = matchPlayChronology;
    final timeControlSegments =
        anchors == null || chronology == null
            ? const <MatchTimeControlSegment>[]
            : watchMatchPlayTimeControlSegments(
              ref,
              chronology: chronology,
              anchorIsWhiteById: anchors,
            );
    final dayExpansion = ref.watch(_tournamentDayExpansionProvider(scopeId));
    _TournamentDayExpansionKey dayKey(String day) => (
      roundId: expansionKey.roundId,
      matchId: expansionKey.matchId,
      day: day,
    );
    bool dayExpanded(String day) => dayExpansion[dayKey(day)] ?? true;
    void toggleDay(String day) {
      final provider = _tournamentDayExpansionProvider(scopeId);
      final current = ref.read(provider);
      ref.read(provider.notifier).state = {
        ...current,
        dayKey(day): !(current[dayKey(day)] ?? true),
      };
    }

    return SliverMainAxisGroup(
      slivers: [
        SliverToBoxAdapter(
          child: _MatchSectionHeader(
            header: header,
            // A match-play shell's date is when the file was published, not
            // when the match is played: no schedule in that header.
            showSchedule: matchPlayAnchors == null,
            showScore: totalChessGroups.isEmpty,
            timeControlSegments: timeControlSegments,
            expanded: expanded,
            onToggle:
                () =>
                    ref
                        .read(
                          _tournamentMatchExpandedProvider(
                            expansionKey,
                          ).notifier,
                        )
                        .state = !expanded,
          ),
        ),
        if (expanded) ...[
          const SliverToBoxAdapter(child: SizedBox(height: 8)),
          for (final group
              in totalChessGroups.isEmpty
                  ? [(label: '', score: null, games: header.games)]
                  : totalChessGroups) ...[
            if (group.label.isNotEmpty)
              SliverToBoxAdapter(
                child: _TotalChessDayHeader(
                  label: group.label,
                  score: group.score,
                  points:
                      group.score == null
                          ? null
                          : _totalChessDayPoints(
                            header.player1Card,
                            group.games,
                          ),
                  expanded: dayExpanded(group.label),
                  onToggle: () => toggleDay(group.label),
                ),
              ),
            if (group.label.isEmpty || dayExpanded(group.label))
              _TournamentGamesSliverGrid(
                scopeId: scopeId,
                selectedGameId: selectedGameId,
                onSelectGame: onSelectGame,
                keyForGame: keyForGame,
                games: group.games,
                matchPlayAnchors: matchPlayAnchors,
                eventGames: eventGames,
                tournamentTitle: tournamentTitle,
                layout: layout,
                columns: columns,
                // A match shorter than one row sits centered under its pairing,
                // like the web's `.ce-komatch__boards` grid.
                centerSparseRow: true,
                roundStartsAtById: roundStartsAtById,
                roundNameById: roundNameById,
                streamingEnabled: streamingEnabled,
              ),
          ],
        ],
        const SliverToBoxAdapter(child: SizedBox(height: 12)),
      ],
    );
  }
}

class _TotalChessDayHeader extends StatelessWidget {
  const _TotalChessDayHeader({
    required this.label,
    required this.score,
    required this.points,
    required this.expanded,
    required this.onToggle,
  });

  final String label;
  final String? score;
  final ({double player1Score, double player2Score})? points;
  final bool expanded;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) => Semantics(
    header: true,
    expanded: expanded,
    child: DesktopKeyboardAction(
      label: [label, if (score != null) score!].join(', '),
      onPress: onToggle,
      focusRingRadius: 4,
      child: ClickCursor(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
          child: Row(
            children: [
              Text(
                label,
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
              if (score != null) ...[
                const SizedBox(width: 10),
                Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(
                        text: score!.split('–').first,
                        style: TextStyle(
                          color:
                              points!.player1Score == points!.player2Score
                                  ? context.chessColors.foreground
                                  : points!.player1Score > points!.player2Score
                                  ? context.chessColors.accent
                                  : context.chessColors.error,
                        ),
                      ),
                      TextSpan(
                        text: '–',
                        style: TextStyle(color: context.chessColors.secondary),
                      ),
                      TextSpan(
                        text: score!.split('–').last,
                        style: TextStyle(
                          color:
                              points!.player1Score == points!.player2Score
                                  ? context.chessColors.foreground
                                  : points!.player2Score > points!.player1Score
                                  ? context.chessColors.accent
                                  : context.chessColors.error,
                        ),
                      ),
                    ],
                  ),
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
              const Spacer(),
              Icon(
                expanded
                    ? Icons.keyboard_arrow_down_rounded
                    : Icons.keyboard_arrow_right_rounded,
                size: 18,
                color: context.chessColors.secondary,
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

@visibleForTesting
Widget buildKnockoutMatchSectionHeaderForTesting(
  MatchHeaderModel header, {
  bool showSchedule = true,
  bool showScore = true,
  List<MatchTimeControlSegment> timeControlSegments =
      const <MatchTimeControlSegment>[],
}) => _MatchSectionHeader(
  header: header,
  showSchedule: showSchedule,
  showScore: showScore,
  timeControlSegments: timeControlSegments,
  expanded: true,
  onToggle: () {},
);

class _MatchSectionHeader extends StatefulWidget {
  const _MatchSectionHeader({
    required this.header,
    required this.expanded,
    required this.onToggle,
    this.showSchedule = true,
    this.showScore = true,
    this.timeControlSegments = const <MatchTimeControlSegment>[],
  });

  final MatchHeaderModel header;
  final bool expanded;
  final VoidCallback onToggle;
  final bool showSchedule;
  final bool showScore;

  /// A match that changes clocks (5+1, 3+1, 1+1): its segment scoreboard
  /// under the caption. Empty everywhere else: no extra line.
  final List<MatchTimeControlSegment> timeControlSegments;

  @override
  State<_MatchSectionHeader> createState() => _MatchSectionHeaderState();
}

class _MatchSectionHeaderState extends State<_MatchSectionHeader> {
  bool _hovered = false;

  static const double _chevronSize = 18;
  static const double _chevronGap = 12;

  @override
  Widget build(BuildContext context) {
    final h = widget.header;
    final startsAt = widget.showSchedule ? h.startsAt : null;
    final segments = widget.timeControlSegments;
    final captionInStrip = segments.isNotEmpty && startsAt == null;
    return ClickCursor(
      child: MouseRegion(
        onEnter: (_) {
          if (!scrollHoverSuppressed) setState(() => _hovered = true);
        },
        onHover: (_) {
          if (!_hovered && !scrollHoverSuppressed) {
            setState(() => _hovered = true);
          }
        },
        onExit: (_) {
          if (_hovered) setState(() => _hovered = false);
        },
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onToggle,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 120),
            curve: Curves.easeOutCubic,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            decoration: BoxDecoration(
              color:
                  _hovered
                      ? context.chessColors.hover
                      : context.chessColors.panel,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color:
                    _hovered
                        ? context.chessColors.accent.withValues(alpha: 0.3)
                        : context.chessColors.divider,
              ),
            ),
            // The chevron sits on the card's vertical center; the pairing and
            // caption keep an empty chevron-sized slot on each side so they
            // stay on the true center axis. The segment line spends the
            // card's full inner width (it never reaches the chevron's
            // height band), so it can stay one line on a phone.
            child: Stack(
              children: [
                Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: _chevronSize + _chevronGap,
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          // chessever.com's `1fr auto 1fr` match head: the
                          // score owns the center, the left player ends
                          // against it and the right player starts from it.
                          Row(
                            children: [
                              Expanded(
                                child: Align(
                                  alignment: AlignmentDirectional.centerEnd,
                                  child: _MatchPlayerIdentity(
                                    player: h.player1Card,
                                  ),
                                ),
                              ),
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                ),
                                child: _MatchScoreSlot(
                                  header: h,
                                  showScore: widget.showScore,
                                ),
                              ),
                              Expanded(
                                child: Align(
                                  alignment: AlignmentDirectional.centerStart,
                                  child: _MatchPlayerIdentity(
                                    player: h.player2Card,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          if (!captionInStrip) ...[
                            const SizedBox(height: 3),
                            _MatchHeaderCaption(
                              startsAt: startsAt,
                              gameCount: h.games.length,
                            ),
                          ],
                        ],
                      ),
                    ),
                    if (segments.isNotEmpty) ...[
                      const SizedBox(height: 3),
                      MatchSegmentStrip(
                        segments: segments,
                        decimalPoints: true,
                        showScores: widget.showScore,
                        // Without a schedule the caption is the game count
                        // alone, the segment label's style: the strip draws
                        // it, so a phone can fold it into the segment flow.
                        caption:
                            captionInStrip
                                ? _MatchHeaderCaption.gameCountLabel(
                                  h.games.length,
                                )
                                : null,
                      ),
                    ],
                  ],
                ),
                PositionedDirectional(
                  top: 0,
                  bottom: 0,
                  end: 0,
                  child: Center(
                    child: Icon(
                      widget.expanded
                          ? Icons.keyboard_arrow_down_rounded
                          : Icons.keyboard_arrow_right_rounded,
                      size: _chevronSize,
                      color: context.chessColors.secondary,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The center of a match header: the running score, or `vs` before any game
/// has a result.
///
/// The slot is as wide as the widest score this match can reach (`0.5 – 0.5`
/// wide for a match of up to nine games, `00.5 – 00.5` up to 99, in tabular
/// figures) and as tall as a score line, so neither the names nor the header
/// height move when the first result replaces `vs` or as half points come and
/// go. The web reserves the same room with
/// `.ce-komatch__score`'s min-width.
class _MatchScoreSlot extends StatelessWidget {
  const _MatchScoreSlot({required this.header, required this.showScore});

  final MatchHeaderModel header;
  final bool showScore;

  static const double _dashGap = 7;
  static const TextStyle _dashStyle = TextStyle(
    fontSize: 13,
    fontWeight: FontWeight.w700,
  );

  Size _widestScoreSize(BuildContext context) {
    // A side scores at most one point per game, so the game count bounds the
    // integer digits of either label; `.5` covers a half point.
    final label = '${'0' * '${header.games.length}'.length}.5';
    final base = DefaultTextStyle.of(context).style;
    final scoreStyle = base.merge(_MatchScoreText.textStyle);
    final painter = TextPainter(
      text: TextSpan(
        children: [
          TextSpan(text: label, style: scoreStyle),
          TextSpan(text: '–', style: base.merge(_dashStyle)),
          TextSpan(text: label, style: scoreStyle),
        ],
      ),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    )..layout();
    final size = Size(
      (painter.width + 2 * _dashGap).ceilToDouble(),
      painter.height.ceilToDouble(),
    );
    painter.dispose();
    return size;
  }

  @override
  Widget build(BuildContext context) {
    final h = header;
    final reserved = _widestScoreSize(context);
    return ConstrainedBox(
      constraints: BoxConstraints(
        minWidth: reserved.width,
        minHeight: reserved.height,
      ),
      child: Center(
        widthFactor: 1,
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 180),
          switchInCurve: Curves.easeOutCubic,
          switchOutCurve: Curves.easeInCubic,
          // A ~6 px rise on small score glyphs: MotionTranslate rasterizes
          // only while moving, so the digits glide instead of stepping whole
          // pixels (flutter#149652).
          transitionBuilder:
              (child, animation) => FadeTransition(
                opacity: animation,
                child: AnimatedBuilder(
                  animation: animation,
                  builder:
                      (context, child) => MotionTranslate(
                        offset: Offset(0, (1 - animation.value) * 6),
                        child: child,
                      ),
                  child: child,
                ),
              ),
          child:
              showScore && h.hasReportedScore
                  ? Row(
                    key: const ValueKey<String>('scores'),
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _MatchScoreText(
                        label: h.player1ScoreLabel,
                        tone: h.player1ResultTone,
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: _dashGap,
                        ),
                        child: Text(
                          '–',
                          style: _dashStyle.copyWith(
                            color: matchScoreDashColor(context.chessColors),
                          ),
                        ),
                      ),
                      _MatchScoreText(
                        label: h.player2ScoreLabel,
                        tone: h.player2ResultTone,
                      ),
                    ],
                  )
                  : Text(
                    'vs',
                    key: const ValueKey<String>('pairing'),
                    style: TextStyle(
                      color: context.chessColors.subduedText(darkAlpha: 0.42),
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
        ),
      ),
    );
  }
}

/// When the match starts and how many games it holds, centered under the
/// pairing like the web's match state line. The date gives way first when
/// the header is narrow.
class _MatchHeaderCaption extends StatelessWidget {
  const _MatchHeaderCaption({required this.startsAt, required this.gameCount});

  final DateTime? startsAt;
  final int gameCount;

  static String gameCountLabel(int gameCount) =>
      '$gameCount game${gameCount == 1 ? '' : 's'}';

  @override
  Widget build(BuildContext context) {
    final startsAt = this.startsAt;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (startsAt != null) ...[
          Icon(
            Icons.schedule_rounded,
            size: 12,
            color: context.chessColors.metadata,
          ),
          const SizedBox(width: 5),
          Flexible(
            child: Text(
              DateFormat('MMM d · HH:mm').format(startsAt.toLocal()),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              softWrap: false,
              style: TextStyle(
                color: context.chessColors.metadata,
                fontSize: 11,
                fontWeight: FontWeight.w600,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
          const SizedBox(width: 12),
        ],
        Text(
          gameCountLabel(gameCount),
          maxLines: 1,
          softWrap: false,
          style: MatchSegmentStrip.captionStyle(context.chessColors),
        ),
      ],
    );
  }
}

class _MatchPlayerIdentity extends StatelessWidget {
  const _MatchPlayerIdentity({required this.player});

  final PlayerCard player;

  @override
  Widget build(BuildContext context) {
    final hasFlag =
        player.federation.trim().isNotEmpty || (player.fideId ?? 0) > 0;
    return LayoutBuilder(
      builder: (context, constraints) {
        // Each player owns half of a centered header. When that half is
        // narrow (a phone-width browser window) the extras give way before
        // the name does: the rating first, as in the board rail's
        // _PlayerCell, then the title, then the flag. The name always keeps
        // room and ellipsizes; the row never overflows.
        final width = constraints.maxWidth;
        final unbounded = !width.isFinite;
        final showRating = player.rating > 0 && (unbounded || width >= 160);
        final showTitle =
            player.title.trim().isNotEmpty && (unbounded || width >= 100);
        final showFlag = hasFlag && (unbounded || width >= 60);
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (showFlag) ...[
              BackfilledFederationFlag(
                federation: player.federation,
                fideId: player.fideId,
                playerName: player.name,
                width: 18,
                height: 12,
                borderRadius: BorderRadius.circular(2),
              ),
              const SizedBox(width: 6),
            ],
            if (showTitle) ...[
              DesktopPlainPlayerTitle(title: player.title, compact: true),
              const SizedBox(width: 5),
            ],
            Flexible(
              child: Text(
                player.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                softWrap: false,
                style: TextStyle(
                  color: context.chessColors.foreground,
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                  height: 1.15,
                ),
              ),
            ),
            if (showRating) ...[
              const SizedBox(width: 5),
              Text(
                '(${player.rating})',
                style: TextStyle(
                  color: context.chessColors.metadata,
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ],
        );
      },
    );
  }
}

class _MatchScoreText extends StatelessWidget {
  const _MatchScoreText({required this.label, required this.tone});

  final String label;
  final MatchPlayerResultTone tone;

  @override
  Widget build(BuildContext context) {
    final color = matchScoreToneColor(context.chessColors, tone);
    return Text(label, style: textStyle.copyWith(color: color));
  }

  // The phone's main score (14 px w700, tabular); the segment scores are
  // this style one step down (12 px, same weight). The names' 1.15 leading
  // keeps the score line inside the header's pre-redesign height.
  static const TextStyle textStyle = TextStyle(
    fontSize: 14,
    fontWeight: FontWeight.w700,
    height: 1.15,
    fontFeatures: [FontFeature.tabularFigures()],
  );
}

class _MatchHeaderBanner extends StatelessWidget {
  const _MatchHeaderBanner({required this.match});
  final MatchHeaderModel match;

  @override
  Widget build(BuildContext context) {
    final status =
        match.isComplete
            ? 'Match complete'
            : match.games.any(isEventBoardGameVisible)
            ? 'In progress'
            : 'Upcoming';
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Container(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
        decoration: BoxDecoration(
          color: context.chessColors.panel,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: context.chessColors.accent.withValues(alpha: 0.3),
          ),
        ),
        child: Row(
          children: [
            Icon(
              Icons.sports_kabaddi_outlined,
              size: 18,
              color: context.chessColors.accent,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    match.matchTitle,
                    style: TextStyle(
                      color: context.chessColors.foreground,
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${match.games.length} games · $status',
                    style: TextStyle(
                      color: context.chessColors.metadata,
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: context.chessColors.background,
                borderRadius: BorderRadius.circular(6),
                border: Border.all(color: context.chessColors.divider),
              ),
              child: Text(
                match.scoreDisplay,
                style: TextStyle(
                  color: context.chessColors.foreground,
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Opens a tournament game in a Board tab.
///
/// Opens a Board tab keyed to this game after resolving the freshest available
/// PGN/FEN snapshot. Server-backed event rails retain a bounded immediate
/// window and page the rest; broader route/source lists remain capped around
/// the selection.
///
/// Plain clicks use [replaceActive] so a game opens in the tab the user is
/// currently reading, even if another copy of that game is already open.
/// Explicit new-tab gestures (Cmd/Ctrl-click, middle-click, tab-strip drop)
/// pass `replaceActive: false` and `reuseExisting: false`.
const int _kRouteRailContextRadius = 30;

BoardTabGameArgs buildTournamentBoardTabArgs(
  GamesTourModel game,
  String tournamentTitle, {
  List<GamesTourModel> eventGames = const <GamesTourModel>[],
  String routeTitle = '',
  List<GamesTourModel> routeGames = const <GamesTourModel>[],
  BoardTabGamesContinuation? eventGamesContinuation,
  BoardTabGamesContinuation? routeGamesContinuation,
  Map<String, DateTime?> roundStartsAtById = const <String, DateTime?>{},
  Map<String, String> roundNameById = const <String, String>{},
  ChessboardView viewSource = ChessboardView.tour,
  String? eventBroadcastId,
  bool includeServerEventRail = true,
  DesktopAccessContext? accessContext,
  EventPlayerBoardScope? eventPlayerScope,
}) {
  final pgn = pgnHasMoves(game.pgn) ? game.pgn!.trim() : '';
  final normalizedGame = _withFreshestFen(game, pgnOverride: pgn);
  final eventTourId = normalizedGame.tourId.trim();
  final sourceOwnsSmartCollection =
      routeGamesContinuation?.kind == BoardTabGamesContinuationKind.smartGames;
  final eventGamesKey =
      !includeServerEventRail ||
              eventPlayerScope != null ||
              sourceOwnsSmartCollection ||
              viewSource == ChessboardView.favScorecard ||
              eventTourId.isEmpty ||
              eventGames.any((entry) => entry.tourId != eventTourId)
          ? null
          : BoardTabEventGamesKey(
            tourId: eventTourId,
            selectedGameId: normalizedGame.gameId,
            selectedRoundId: normalizedGame.roundId,
            selectedBoardNumber: normalizedGame.boardNr,
          );
  if (eventPlayerScope != null) {
    final modelsById = {for (final row in eventGames) row.gameId: row};
    eventGames = [
      for (final row in eventPlayerBoardGames(
        eventPlayerScope,
        eventGames.map(TournamentGameSummary.fromGamesTourModel),
      ))
        modelsById[row.id]!,
    ];
  }
  final eventContextGames = _boardRailContextGames(
    normalizedGame,
    eventGames,
    fallbackToSelected: true,
    // Multi-tournament Favorites rails stay keyless, but their continuation
    // can still restore every game on demand. Keep only the selected window
    // in immutable Board args so opening a large Favorites feed does not
    // mount or retain the full collection at once.
    retainAll: eventGamesKey == null && eventGamesContinuation == null,
  );
  final routeContextGames = _boardRailContextGames(
    normalizedGame,
    routeGames,
    fallbackToSelected: false,
  );
  final eventSummaries = _summariesFromModels(
    eventContextGames,
    fallbackGame: normalizedGame,
    roundStartsAtById: roundStartsAtById,
    roundNameById: roundNameById,
  );
  final routeSummaries =
      routeGames.isEmpty
          ? const <TournamentGameSummary>[]
          : _summariesFromModels(
            routeContextGames,
            fallbackGame: normalizedGame,
            roundStartsAtById: roundStartsAtById,
            roundNameById: roundNameById,
          );
  return BoardTabGameArgs(
    gameId: normalizedGame.gameId,
    pgn: pgn,
    label:
        eventPlayerScope != null
            ? eventPlayerScope.title
            : '${normalizedGame.whitePlayer.name} vs ${normalizedGame.blackPlayer.name}',
    whiteName: normalizedGame.whitePlayer.name,
    blackName: normalizedGame.blackPlayer.name,
    whiteFederation: normalizedGame.whitePlayer.federation,
    blackFederation: normalizedGame.blackPlayer.federation,
    whiteTitle: normalizedGame.whitePlayer.title,
    blackTitle: normalizedGame.blackPlayer.title,
    whiteRating: normalizedGame.whitePlayer.rating,
    blackRating: normalizedGame.blackPlayer.rating,
    whiteFideId: normalizedGame.whitePlayer.fideId,
    blackFideId: normalizedGame.blackPlayer.fideId,
    fenSeed: normalizedGame.fen,
    sourceGame: normalizedGame.copyWith(pgn: pgn.isEmpty ? game.pgn : pgn),
    viewSource: viewSource,
    eventBroadcastId: _normalizedOptionalId(eventBroadcastId),
    tournamentTitle: tournamentTitle,
    eventGames: eventSummaries,
    eventGamesLoading: false,
    eventGamesKey: eventGamesKey,
    eventPlayerScope: eventPlayerScope,
    eventGamesContinuation: eventGamesContinuation,
    routeTitle: routeTitle,
    routeGames: routeSummaries,
    routeGamesContinuation: routeGamesContinuation,
    gameListSelectedId: normalizedGame.gameId,
    accessContext: accessContext,
  );
}

/// Provenance of a tournament-feed open, decided BEFORE any fetch: the
/// explicit [accessContext] when the surface supplied one, otherwise the
/// board's conservative inference from the same args shape the open builds.
DesktopAccessContext tournamentGameAccessContext(
  GamesTourModel game,
  String tournamentTitle, {
  DesktopAccessContext? accessContext,
  BoardTabGamesContinuation? eventGamesContinuation,
  BoardTabGamesContinuation? routeGamesContinuation,
  ChessboardView viewSource = ChessboardView.tour,
  String? eventBroadcastId,
}) {
  if (accessContext != null) {
    // A Miniatures context is always judged by THIS game's date, never by the
    // game it was first built for.
    return retargetMiniatureAccessContext(
      accessContext.copyWith(action: DesktopAction.openContent),
      game.lastMoveTime,
    );
  }
  return buildTournamentBoardTabArgs(
    game,
    tournamentTitle,
    eventGamesContinuation: eventGamesContinuation,
    routeGamesContinuation: routeGamesContinuation,
    viewSource: viewSource,
    eventBroadcastId: eventBroadcastId,
    includeServerEventRail: false,
  ).admissionContext;
}

/// Membership and PGN lookups may finish after the reader switches country
/// or tab. A corrected pairing must still belong to the selected federation.
bool Function(GamesTourModel)? _rankingGameOpenGuard(
  ProviderContainer container,
  RankingGameTarget? target,
) {
  if (target == null) return null;
  final tab = container.read(desktopTabsProvider).activeId;
  final page = container.read(rankingsLocationByTabProvider)[tab];
  if (page?.page != RankingsPage.countryGames) return null;
  return (game) =>
      container.read(desktopTabsProvider).activeId == tab &&
      container.read(activeTabKindProvider) == TabKind.rankings &&
      container.read(rankingsLocationByTabProvider)[tab] == page &&
      game.gameId == target.gameId &&
      (game.whitePlayer.federation.trim().toUpperCase() == target.federation ||
          game.blackPlayer.federation.trim().toUpperCase() ==
              target.federation);
}

Future<void> openTournamentGameTab(
  WidgetRef ref,
  GamesTourModel game,
  String tournamentTitle, {
  List<GamesTourModel> eventGames = const <GamesTourModel>[],
  String routeTitle = '',
  List<GamesTourModel> routeGames = const <GamesTourModel>[],
  BoardTabGamesContinuation? eventGamesContinuation,
  BoardTabGamesContinuation? routeGamesContinuation,
  Map<String, DateTime?> roundStartsAtById = const <String, DateTime?>{},
  Map<String, String> roundNameById = const <String, String>{},
  bool focus = true,
  bool reuseExisting = true,
  bool replaceActive = true,
  ChessboardView viewSource = ChessboardView.tour,
  String? eventBroadcastId,
  bool Function(ProviderContainer container)? canCommitOpen,
  DesktopAccessContext? accessContext,
  // A browser returning from checkout has already counted the selection.
  // A changed entitlement must not trigger a second dialog on page load.
  bool resumingRankingGame = false,
  EventPlayerBoardScope? eventPlayerScope,
  // Position the board seeks to once the PGN loads (a report's story
  // moment); null keeps the board's usual starting cursor.
  String? initialFen,
  // Repertoire's ordered replay: positions the board may land on, best
  // first. The game opens on the best one its mainline reaches (the phone's
  // `initialFenCandidates`); [initialFen], when set, wins.
  List<String> initialFenCandidates = const <String>[],
  // Show the game's report as soon as it loads (Discovery › Reports).
  bool revealReportOnOpen = false,
  // Story plies by game id for Reports rails (Missed Chance / Brilliant).
  Map<String, int> reportStoryPlies = const <String, int>{},
}) async {
  // Capture the ProviderContainer up front. `ref` belongs to the widget
  // that owns the tap (often a LiveDesktopGameCard whose live-stream
  // rebuild can dispose the card while we await the PGN fetch below),
  // and Riverpod asserts on `ref.read` once the underlying element is
  // unmounted — which used to swallow the click silently. The container
  // is held by the surrounding ProviderScope and survives card disposal.
  final container = ProviderScope.containerOf(ref.context, listen: false);
  var admission = tournamentGameAccessContext(
    game,
    tournamentTitle,
    accessContext: accessContext,
    eventGamesContinuation: eventGamesContinuation,
    routeGamesContinuation: routeGamesContinuation,
    viewSource: viewSource,
    eventBroadcastId: eventBroadcastId,
  );
  final stillSelected = _rankingGameOpenGuard(container, admission.rankingGame);
  if (!resumingRankingGame) {
    final federation = admission.rankingGame?.federation;
    WebEvent.gameSelect.track(
      federation == null ? WebPlacement.event : WebPlacement.countryRankings,
      federation: federation,
    );
  }
  admission = await resolveDesktopGameEventAccess(
    container,
    game: game,
    access: admission,
    eventBroadcastId: eventBroadcastId,
  );
  if (stillSelected != null && !stillSelected(game)) return;
  if (!resumingRankingGame &&
      (admission.rankingGame != null ||
          container.read(desktopPastEventAccessEnabledProvider)) &&
      !await requireDesktopAction(
        container,
        admission,
        surface: 'tournament_game_open',
      )) {
    return;
  }
  if (stillSelected != null && !stillSelected(game)) return;
  // Denied => the PGN hydrate below never starts. The click's window shows
  // the decision; the source list keeps its selection.
  if (!admitBoardSourceOpen(
    container,
    admission,
    interactive: !resumingRankingGame,
    surface: 'tournament_game_open',
  )) {
    return;
  }
  final gameRepo = container.read(gameRepositoryProvider);
  if (eventPlayerScope != null) {
    eventPlayerScope = await resolveEventPlayerBoardScope(
      container,
      eventPlayerScope,
    );
    eventBroadcastId = eventPlayerScope.eventBroadcastId;
  }

  final hydratedGame = await _hydrateTournamentGameForBoardOpen(
    gameRepo: gameRepo,
    game: game,
  );
  if (stillSelected != null && !stillSelected(hydratedGame)) return;
  if (canCommitOpen != null && !canCommitOpen(container)) return;
  // Membership can move while the hydrate is in flight (logout, expiry).
  if (!readDesktopAccess(container.read, admission).isAllowed) return;
  _seedBaseGameIfFresher(container, hydratedGame);

  var args = buildTournamentBoardTabArgs(
    hydratedGame,
    tournamentTitle,
    eventPlayerScope: eventPlayerScope,
    eventGames: _replaceGameInModels(eventGames, hydratedGame),
    routeTitle: routeTitle,
    routeGames: _replaceGameInModels(routeGames, hydratedGame),
    eventGamesContinuation: eventGamesContinuation,
    routeGamesContinuation: routeGamesContinuation,
    roundStartsAtById: roundStartsAtById,
    roundNameById: roundNameById,
    viewSource: viewSource,
    eventBroadcastId: eventBroadcastId,
    accessContext: admission,
  );
  final landing =
      initialFen ??
      (initialFenCandidates.isEmpty
          ? null
          : repertoireReplayFenForPgn(
            hydratedGame.pgn,
            candidates: initialFenCandidates,
          ));
  if (landing != null) args = args.copyWith(initialFen: landing);
  if (revealReportOnOpen) args = args.copyWith(revealReportOnOpen: true);
  if (reportStoryPlies.isNotEmpty) {
    args = args.copyWith(reportStoryPlies: reportStoryPlies);
  }
  args = await completeCombinedBoardNavigation(container, args);
  if (stillSelected != null && !stillSelected(hydratedGame)) return;
  if (canCommitOpen != null && !canCommitOpen(container)) return;
  if (!readDesktopAccess(container.read, admission).isAllowed) return;
  if (focus && preserveOpeningEventForBack(container, game.tourId)) {
    // WebUrlSync coalesces changes in one turn. Let it record the event
    // before the board gets its own entry, without waiting on the network.
    await Future<void>.value();
  }
  container.read(chessboardViewFromProviderNew.notifier).state = viewSource;
  final tabId = openBoardGameTabFromContainer(
    container,
    args,
    focus: focus,
    reuseExisting: reuseExisting,
    replaceActive: replaceActive,
  );
  if (tabId.isEmpty) return;

  unawaited(
    _refreshOpenedBoardTabWithLatestLiveGame(
      container: container,
      gameRepo: gameRepo,
      tabId: tabId,
      openedGame: args.sourceGame ?? hydratedGame,
    ),
  );
}

Future<void> openTournamentGameWindow({
  required ProviderContainer container,
  required GamesTourModel game,
  required String tournamentTitle,
  List<GamesTourModel> eventGames = const <GamesTourModel>[],
  String routeTitle = '',
  List<GamesTourModel> routeGames = const <GamesTourModel>[],
  BoardTabGamesContinuation? eventGamesContinuation,
  BoardTabGamesContinuation? routeGamesContinuation,
  Map<String, DateTime?> roundStartsAtById = const <String, DateTime?>{},
  Map<String, String> roundNameById = const <String, String>{},
  ChessboardView viewSource = ChessboardView.tour,
  String? eventBroadcastId,
  DesktopAccessContext? accessContext,
}) async {
  var admission = tournamentGameAccessContext(
    game,
    tournamentTitle,
    accessContext: accessContext,
    eventGamesContinuation: eventGamesContinuation,
    routeGamesContinuation: routeGamesContinuation,
    viewSource: viewSource,
    eventBroadcastId: eventBroadcastId,
  );
  final stillSelected = _rankingGameOpenGuard(container, admission.rankingGame);
  if (admission.rankingGame case final target?) {
    WebEvent.gameSelect.track(
      WebPlacement.countryRankings,
      federation: target.federation,
    );
  }
  admission = await resolveDesktopGameEventAccess(
    container,
    game: game,
    access: admission,
    eventBroadcastId: eventBroadcastId,
  );
  if (stillSelected != null && !stillSelected(game)) return;
  if ((admission.rankingGame != null ||
          container.read(desktopPastEventAccessEnabledProvider)) &&
      !await requireDesktopAction(
        container,
        admission,
        surface: 'tournament_game_window_open',
      )) {
    return;
  }
  if (stillSelected != null && !stillSelected(game)) return;
  if (!admitBoardSourceOpen(
    container,
    admission,
    surface: 'tournament_game_window_open',
  )) {
    return;
  }
  // Both services belong to the surrounding ProviderScope, not to the live
  // card that initiated the action. Capture them before hydration so removing
  // or filtering that card cannot invalidate the detached-window open.
  final gameRepo = container.read(gameRepositoryProvider);
  final windowService = container.read(desktopBoardWindowServiceProvider);
  final hydratedGame = await _hydrateTournamentGameForBoardOpen(
    gameRepo: gameRepo,
    game: game,
  );
  if (!readDesktopAccess(container.read, admission).isAllowed) return;
  _seedBaseGameIfFresher(container, hydratedGame);
  var args = buildTournamentBoardTabArgs(
    hydratedGame,
    tournamentTitle,
    eventGames: _replaceGameInModels(eventGames, hydratedGame),
    routeTitle: routeTitle,
    routeGames: _replaceGameInModels(routeGames, hydratedGame),
    eventGamesContinuation: eventGamesContinuation,
    routeGamesContinuation: routeGamesContinuation,
    roundStartsAtById: roundStartsAtById,
    roundNameById: roundNameById,
    viewSource: viewSource,
    eventBroadcastId: eventBroadcastId,
    accessContext: admission,
  );
  args = await completeCombinedBoardNavigation(container, args);
  if (stillSelected != null && !stillSelected(hydratedGame)) return;
  if (!readDesktopAccess(container.read, admission).isAllowed) return;

  await windowService.openBoardGameWindow(args);
}

@visibleForTesting
String? forYouEventBroadcastIdFromScopeId(String? scopeId) {
  final normalized = scopeId?.trim() ?? '';
  final match = RegExp(r'^for_you:([^:]+):').firstMatch(normalized);
  final eventId = match?.group(1)?.trim() ?? '';
  return eventId.isEmpty ? null : eventId;
}

String? _normalizedOptionalId(String? value) {
  final normalized = value?.trim() ?? '';
  return normalized.isEmpty ? null : normalized;
}

Future<GamesTourModel> _hydrateTournamentGameForBoardOpen({
  required GameRepository gameRepo,
  required GamesTourModel game,
}) async {
  return hydrateTournamentGameForBoardOpen(
    game: game,
    fetchCanonicalGame: (gameId) async {
      final latestRow = await gameRepo.getGameWithPGN(gameId);
      return GamesTourModel.fromGame(latestRow);
    },
  );
}

/// Resolves a canonical event game before it reaches a desktop board tab.
///
/// Smart Event rows may be sourced from Gamebase even though their UUID maps
/// to a real ChessEver broadcast game. Fetching that UUID supplies the full
/// canonical PGN. Local Gamebase/TWIC rows remain offline-only and are left
/// untouched.
Future<GamesTourModel> hydrateTournamentGameForBoardOpen({
  required GamesTourModel game,
  required Future<GamesTourModel> Function(String gameId) fetchCanonicalGame,
}) async {
  final normalizedCurrent = _withFreshestFen(game);
  final shouldFetchCanonicalGame =
      game.source == GameSource.supabase ||
      isDesktopCanonicalGamebaseGame(game);
  if (!shouldFetchCanonicalGame || game.gameId.trim().isEmpty) {
    return normalizedCurrent;
  }

  try {
    final latest = _withFreshestFen(await fetchCanonicalGame(game.gameId));
    return _withFreshestFen(
      selectFreshestNavigationGame(
        current: normalizedCurrent,
        incoming: latest,
      ),
    );
  } catch (error) {
    debugPrint(
      '[DesktopBoard] Failed to hydrate game ${game.gameId} before open: $error',
    );
    return normalizedCurrent;
  }
}

/// Picks the shared base after the opened Board's one-shot `games` row read.
///
/// That read is the same exact row read the live confirmation performs. When
/// nothing moved the base while it was in flight, the row is the canonical
/// current state, so it may also apply a reset that a live packet alone could
/// not. A base that changed meanwhile keeps the ordinary freshness rules.
@visibleForTesting
GamesTourModel selectRefreshedLiveBase({
  required GamesTourModel? baseBeforeRead,
  required GamesTourModel? currentBase,
  required GamesTourModel fetched,
}) {
  return shouldReplaceBaseGame(
        currentBase,
        fetched,
        serverConfirmed: currentBase == baseBeforeRead,
      )
      ? fetched
      : (currentBase ?? fetched);
}

void _seedBaseGameIfFresher(ProviderContainer container, GamesTourModel game) {
  final gameId = game.gameId.trim();
  if (gameId.isEmpty) return;

  final currentBase = container.read(baseGameProvider(gameId));
  if (!shouldReplaceBaseGame(currentBase, game)) return;
  container.read(baseGameProvider(gameId).notifier).state = game;
}

List<GamesTourModel> _replaceGameInModels(
  List<GamesTourModel> games,
  GamesTourModel selected,
) {
  if (games.isEmpty) return games;
  final index = games.indexWhere((game) => game.gameId == selected.gameId);
  if (index < 0) return games;

  final next = List<GamesTourModel>.from(games);
  next[index] = selected;
  return next;
}

List<GamesTourModel> _boardRailContextGames(
  GamesTourModel selected,
  List<GamesTourModel> games, {
  required bool fallbackToSelected,
  bool retainAll = false,
}) {
  if (games.isEmpty) {
    return fallbackToSelected ? <GamesTourModel>[selected] : const [];
  }
  final selectedIndex = games.indexWhere(
    (game) => game.gameId == selected.gameId,
  );
  if (selectedIndex < 0) return <GamesTourModel>[selected];

  if (retainAll) {
    final context = List<GamesTourModel>.from(games);
    context[selectedIndex] = selected;
    return context;
  }

  final start =
      selectedIndex - _kRouteRailContextRadius < 0
          ? 0
          : selectedIndex - _kRouteRailContextRadius;
  final end =
      selectedIndex + _kRouteRailContextRadius + 1 > games.length
          ? games.length
          : selectedIndex + _kRouteRailContextRadius + 1;
  final context = games.sublist(start, end);
  final contextSelectedIndex = selectedIndex - start;
  if (contextSelectedIndex >= 0 && contextSelectedIndex < context.length) {
    context[contextSelectedIndex] = selected;
  }
  return context;
}

Future<void> _refreshOpenedBoardTabWithLatestLiveGame({
  required ProviderContainer container,
  required GameRepository gameRepo,
  required String tabId,
  required GamesTourModel openedGame,
}) async {
  final gameId = openedGame.gameId.trim();
  if (gameId.isEmpty || openedGame.gameStatus.isFinished) return;

  try {
    final baseBeforeRead = container.read(baseGameProvider(gameId));
    final latestRow = await gameRepo.getGameWithPGN(gameId);
    final fetched = _withFreshestFen(GamesTourModel.fromGame(latestRow));

    // A live card may already hold a newer realtime snapshot than this one-shot
    // REST read (the stream can be ahead of the games table). Seed the board
    // from whichever is fresher so we neither show a stale position/clock nor
    // clobber fresher realtime data already in flight on another channel.
    final currentBase = container.read(baseGameProvider(gameId));
    final positionWinner = selectRefreshedLiveBase(
      baseBeforeRead: baseBeforeRead,
      currentBase: currentBase,
      fetched: fetched,
    );
    final latestGame = retainMissingGameTimeControl(
      selected: positionWinner,
      alternate:
          identical(positionWinner, fetched)
              ? (currentBase ?? openedGame)
              : fetched,
    );

    if (currentBase != latestGame) {
      container.read(baseGameProvider(gameId).notifier).state = latestGame;
    }

    final latestPgn =
        pgnHasMoves(latestGame.pgn) ? latestGame.pgn!.trim() : null;
    final latestFen = latestGame.fen?.trim();
    final usableLatestFen =
        latestFen == null || latestFen.isEmpty ? null : latestFen;

    container.read(boardTabGameArgsByTabIdProvider.notifier).update((tabs) {
      final current = tabs[tabId];
      if (current == null || current.gameId != gameId) return tabs;

      final shouldUpdatePgn = latestPgn != null && latestPgn != current.pgn;
      final shouldUpdateFen =
          usableLatestFen != null && usableLatestFen != current.fenSeed;
      final shouldUpdateSourceGame = current.sourceGame != latestGame;

      if (!shouldUpdatePgn && !shouldUpdateFen && !shouldUpdateSourceGame) {
        return tabs;
      }

      return <String, BoardTabGameArgs>{
        ...tabs,
        tabId: current.copyWith(
          pgn: shouldUpdatePgn ? latestPgn : null,
          fenSeed: shouldUpdateFen ? usableLatestFen : null,
          sourceGame: shouldUpdateSourceGame ? latestGame : null,
        ),
      };
    });
  } catch (error) {
    debugPrint(
      '[DesktopBoard] Failed to refresh latest live game seed for $gameId: $error',
    );
  }
}

List<TournamentGameSummary> _summariesFromModels(
  List<GamesTourModel> games, {
  required GamesTourModel fallbackGame,
  Map<String, DateTime?> roundStartsAtById = const <String, DateTime?>{},
  Map<String, String> roundNameById = const <String, String>{},
}) {
  final byId = <String, TournamentGameSummary>{};
  for (final game in games) {
    byId[game.gameId] = TournamentGameSummary.fromGamesTourModel(
      game,
      roundStartsAt: _roundStartsAtForGame(game, roundStartsAtById),
      roundName: _roundNameForGame(game, roundNameById),
    );
  }
  byId.putIfAbsent(
    fallbackGame.gameId,
    () => TournamentGameSummary.fromGamesTourModel(
      fallbackGame,
      roundStartsAt: _roundStartsAtForGame(fallbackGame, roundStartsAtById),
      roundName: _roundNameForGame(fallbackGame, roundNameById),
    ),
  );
  return byId.values.toList(growable: false);
}

GamesTourModel _withFreshestFen(GamesTourModel game, {String? pgnOverride}) {
  final resolvedFen = resolveFreshestGameFen(
    fen: game.fen,
    pgn: pgnOverride?.trim().isNotEmpty == true ? pgnOverride : game.pgn,
    lastMove: game.lastMove,
  );
  if (resolvedFen == null || resolvedFen == game.fen) return game;
  return game.copyWith(fen: resolvedFen);
}

GamesTourModel _withHydratedCardPgn(GamesTourModel game, String? pgn) {
  final trimmed = pgn?.trim();
  if (!pgnHasMoves(trimmed)) return game;

  final snapshot = resolveFinalPositionFromPgn(trimmed);
  if (snapshot == null) return game.copyWith(pgn: trimmed);

  return game.copyWith(
    pgn: trimmed,
    fen: snapshot.fen,
    lastMove: snapshot.lastMoveUci ?? game.lastMove,
  );
}

bool _needsDesktopCardPgnHydration(GamesTourModel game) {
  if (game.source != GameSource.supabase || game.gameId.trim().isEmpty) {
    return false;
  }
  return game.gameStatus.isFinished &&
      !pgnHasMoves(game.pgn) &&
      !isValidGameFen(game.fen);
}

DateTime? _roundStartsAtForGame(
  GamesTourModel game,
  Map<String, DateTime?> roundStartsAtById,
) {
  final byId = roundStartsAtById[game.roundId];
  if (byId != null) return byId;
  final slug = game.roundSlug?.trim();
  if (slug != null && slug.isNotEmpty) {
    return roundStartsAtById[slug];
  }
  return null;
}

String? _roundNameForGame(
  GamesTourModel game,
  Map<String, String> roundNameById,
) {
  final byId = roundNameById[game.roundId]?.trim();
  if (byId != null && byId.isNotEmpty) return byId;
  final slug = game.roundSlug?.trim();
  if (slug != null && slug.isNotEmpty) {
    final bySlug = roundNameById[slug]?.trim();
    if (bySlug != null && bySlug.isNotEmpty) return bySlug;
  }
  return null;
}

/// Wraps a tournament-feed game into a [GameTabDragPayload] so it can be
/// dragged onto the tab strip. The spawn callback delegates to
/// [openTournamentGameTab] (which fetches PGN if needed and registers
/// the live-stream args), passing through the drop target's `focus`.
GameTabDragPayload tournamentGameDragPayload(
  GamesTourModel game,
  String tournamentTitle, {
  List<GamesTourModel> eventGames = const <GamesTourModel>[],
  String routeTitle = '',
  List<GamesTourModel> routeGames = const <GamesTourModel>[],
  BoardTabGamesContinuation? eventGamesContinuation,
  BoardTabGamesContinuation? routeGamesContinuation,
  Map<String, DateTime?> roundStartsAtById = const <String, DateTime?>{},
  Map<String, String> roundNameById = const <String, String>{},
  ChessboardView viewSource = ChessboardView.tour,
  String? eventBroadcastId,
  DesktopAccessContext? accessContext,
}) {
  return GameTabDragPayload(
    id: game.gameId,
    label: '${game.whitePlayer.name} vs ${game.blackPlayer.name}',
    eventBroadcastId: _normalizedOptionalId(eventBroadcastId),
    // Admitted by the drop target and the card's new-tab gestures before the
    // spawn runs, so a gated payload opens nothing.
    accessContext:
        accessContext == null
            ? null
            : tournamentGameAccessContext(
              game,
              tournamentTitle,
              accessContext: accessContext,
            ),
    spawn:
        (ref, {required focus}) => openTournamentGameTab(
          ref,
          game,
          tournamentTitle,
          eventGames: eventGames,
          routeTitle: routeTitle,
          routeGames: routeGames,
          eventGamesContinuation: eventGamesContinuation,
          routeGamesContinuation: routeGamesContinuation,
          roundStartsAtById: roundStartsAtById,
          roundNameById: roundNameById,
          focus: focus,
          viewSource: viewSource,
          eventBroadcastId: eventBroadcastId,
          // The drop re-runs admission with the card's provenance.
          accessContext: accessContext,
          // Drag/drop and modifier clicks are explicit new-tab gestures.
          // They must not jump to an already-open copy of the same game.
          replaceActive: false,
          reuseExisting: false,
        ),
  );
}

/// `DesktopGameCard` wrapper that subscribes to Supabase Realtime updates
/// for [game] via [watchLiveGame] (the same provider mobile uses) and
/// rebuilds the card whenever the broadcast pushes a new PGN, FEN,
/// last_move, clock, or status. Broadcast lists must pass [liveBatchKey] so
/// visible cards share a scoped Realtime channel instead of opening one
/// channel per board.
///
/// Use this anywhere a tournament-feed game appears on the desktop — the
/// static [DesktopGameCard] is reserved for non-live sources (Library
/// saved analyses, drag-and-drop import previews) where there's no row in
/// the `games` table to subscribe to.
class LiveDesktopGameCard extends ConsumerWidget {
  const LiveDesktopGameCard({
    super.key,
    required this.game,
    required this.tournamentTitle,
    this.eventGames = const <GamesTourModel>[],
    this.routeTitle = '',
    this.routeGames = const <GamesTourModel>[],
    this.eventGamesContinuation,
    this.routeGamesContinuation,
    this.layout = DesktopCardLayout.list,
    this.roundStartsAtById = const <String, DateTime?>{},
    this.roundNameById = const <String, String>{},
    this.selected = false,
    this.onTap,
    this.onSelect,
    this.openOnSingleClick = false,
    this.enableContextMenu = true,
    this.viewSource = ChessboardView.tour,
    this.liveBatchKey,
    this.streamingEnabled = true,
    this.acceptLiveGame,
    this.allowStockfishFallback = true,
    this.federationFallbackForName,
    this.federationFallback,
    this.accessContext,
    this.lockedReason,
    this.readOnlyPresentation = false,
    this.matchPlayAnchorIsWhite,
    this.onRemove,
    this.onMoveToOwnTab,
  });

  final GamesTourModel game;

  /// Set for a board shown beside the active one: the card and its menu can
  /// take the board off the screen ([DesktopGameCard.onRemove]), the menu
  /// moves it to a tab of its own, and the owner supplies the drag.
  final VoidCallback? onRemove;
  final VoidCallback? onMoveToOwnTab;

  /// Match-play knockout cards: whether the match's side A has White in this
  /// game (see [GameCardData.matchPlayAnchorIsWhite]). Null everywhere else.
  final bool? matchPlayAnchorIsWhite;

  /// Paint public card data without live, PGN, engine or admission work.
  /// This is inert presentation, not a grant of access.
  final bool readOnlyPresentation;
  final String tournamentTitle;

  /// Draws the card locked at rest; see [DesktopGameCard.lockedReason].
  final String? lockedReason;

  /// Where this card's game was discovered. Countrymen, player profiles and
  /// smart collections pass their paid provenance; ordinary broadcast lists
  /// leave it null (free).
  final DesktopAccessContext? accessContext;
  final List<GamesTourModel> eventGames;
  final String routeTitle;
  final List<GamesTourModel> routeGames;
  final BoardTabGamesContinuation? eventGamesContinuation;
  final BoardTabGamesContinuation? routeGamesContinuation;
  final DesktopCardLayout layout;
  final Map<String, DateTime?> roundStartsAtById;
  final Map<String, String> roundNameById;
  final bool selected;
  final bool enableContextMenu;
  final ChessboardView viewSource;
  final LiveGamesBatchKey? liveBatchKey;
  final bool streamingEnabled;

  /// A live pairing correction can move the game out of a filtered feed.
  /// That feed also removes the row when it declines the new pairing.
  final bool Function(GamesTourModel original, GamesTourModel latest)?
  acceptLiveGame;

  /// When false, the eval bar inside this card suppresses Stockfish fallback.
  /// Pass `false` while the host list is actively scrolling so we don't burn
  /// CPU evaluating boards that are about to leave the viewport.
  final bool allowStockfishFallback;

  /// Tap handler override. Defaults to the standard
  /// [openTournamentGameTab] flow so callers don't have to repeat the
  /// boilerplate; pass a custom callback (e.g. to land on a dedicated
  /// player score-card pane) when needed.
  final VoidCallback? onTap;

  /// Optional card selection, used before opening or on a standalone click
  /// on surfaces that retain a separate double-click action.
  final VoidCallback? onSelect;

  /// Open on the same click that selects the card.
  final bool openOnSingleClick;

  /// When set together with [federationFallback], any side whose name
  /// matches and whose federation is empty inherits the fallback ISO2 code.
  /// Used by the player profile to honour the user's Countrymen selection
  /// when the profile player has no federation on file.
  final String? federationFallbackForName;
  final String? federationFallback;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (readOnlyPresentation) {
      final pairs = watchConsultationPairs(
        ref,
        consultationPairsTourIdFor(game),
      );
      return DesktopGameCard(
        data: GameCardData.fromGamesTourModel(
          withConsultationPairs(game, pairs),
        ),
        onTap: null,
        layout: layout,
        selected: selected,
        allowStockfishFallback: false,
        visualPreviewOnly: true,
      );
    }
    final compact = isCompactWebLayout(context);
    final batchScope = _TournamentGamesScope.maybeOf(context);
    final effectiveLiveBatchKey =
        liveBatchKey ??
        batchScope?.keysByGameId[game.gameId] ??
        (batchScope == null
            ? _memoizedContextBatchKey(
              game,
              eventGames.isNotEmpty ? eventGames : routeGames,
            )
            : null);
    final liveGame = watchLiveGame(
      ref,
      game,
      batchKey: effectiveLiveBatchKey,
      streamEnabled: streamingEnabled,
    );
    if (acceptLiveGame?.call(game, liveGame) == false) {
      return const SizedBox.shrink();
    }
    final hydratedPgn =
        _needsDesktopCardPgnHydration(liveGame)
            ? ref.watch(_desktopCardPgnProvider(liveGame.gameId)).valueOrNull
            : null;
    final displayGame = _withHydratedCardPgn(liveGame, hydratedPgn);
    final eventBroadcastId =
        viewSource == ChessboardView.forYou
            ? forYouEventBroadcastIdFromScopeId(effectiveLiveBatchKey?.scopeId)
            : null;
    final shouldStream = ref.watch(shouldStreamProvider);
    // Consultation pairs are attached for display only: [displayGame], which
    // opens the tab, keeps the plain sides.
    final pairs = watchConsultationPairs(
      ref,
      consultationPairsTourIdFor(displayGame),
    );
    var data = GameCardData.fromGamesTourModel(
      withConsultationPairs(displayGame, pairs),
    );
    if (matchPlayAnchorIsWhite case final anchorIsWhite?) {
      data = data.copyWith(matchPlayAnchorIsWhite: anchorIsWhite);
    }
    final fallback = federationFallback?.trim();
    final fallbackName = federationFallbackForName?.trim();
    if (fallback != null &&
        fallback.isNotEmpty &&
        fallbackName != null &&
        fallbackName.isNotEmpty) {
      final lcName = fallbackName.toLowerCase();
      if (data.whiteName.trim().toLowerCase() == lcName &&
          data.whiteFederation.trim().isEmpty) {
        data = data.copyWith(whiteFederation: fallback);
      }
      if (data.blackName.trim().toLowerCase() == lcName &&
          data.blackFederation.trim().isEmpty) {
        data = data.copyWith(blackFederation: fallback);
      }
    }
    void openGame() {
      final callback = onTap;
      if (callback != null) {
        callback();
        return;
      }
      openTournamentGameTab(
        ref,
        displayGame,
        tournamentTitle,
        eventGames: eventGames,
        routeTitle: routeTitle,
        routeGames: routeGames,
        eventGamesContinuation: eventGamesContinuation,
        routeGamesContinuation: routeGamesContinuation,
        roundStartsAtById: roundStartsAtById,
        roundNameById: roundNameById,
        viewSource: viewSource,
        eventBroadcastId: eventBroadcastId,
        accessContext: accessContext,
      );
    }

    void selectAndOpen() {
      onSelect?.call();
      openGame();
    }

    // The feed-scrolling pause is deliberately not part of this value: the
    // card's eval leaves apply it themselves (`_ScrollGatedEvalFallback` in
    // desktop_game_card.dart). Folding it in here put it in the memo
    // signature below, so every scroll start and stop rebuilt every card.
    final resolvedAllowStockfishFallback =
        streamingEnabled && allowStockfishFallback && shouldStream;
    // WEB PARITY (RoundGameRow.tsx:294 `railRowEqual`, RoundGamesList.tsx:396):
    // the card subtree is memoized on the exact fields it renders, so a
    // Realtime batch tick that only touches another board (or a flag/clock it
    // does not draw) no longer rebuilds this card's mini board. Without this
    // the grid rebuilt ~520 cards/second during a Round-4 scroll.
    final card = _LiveCardMemo(
      signature: _liveCardSignature(
        data: data,
        selected: selected,
        allowStockfishFallback: resolvedAllowStockfishFallback,
        layout: layout,
        lockedReason: lockedReason,
        compact: compact,
        openOnSingleClick: openOnSingleClick,
      ),
      builder:
          () => DesktopGameCard(
            // Re-derive every rebuild so the eval bar's FEN, the status pill,
            // and the "In play"/result label pick up Realtime deltas.
            data: data,
            onTap:
                compact
                    ? openGame
                    : openOnSingleClick
                    ? selectAndOpen
                    : onSelect ?? openGame,
            onDoubleTap:
                compact || openOnSingleClick || onSelect == null
                    ? null
                    : selectAndOpen,
            onContextMenu:
                enableContextMenu
                    ? (position) {
                      unawaited(
                        _showLiveGameContextMenu(
                          context: context,
                          ref: ref,
                          position: position,
                          game: liveGame,
                          tournamentTitle: tournamentTitle,
                          eventGames: eventGames,
                          routeTitle: routeTitle,
                          routeGames: routeGames,
                          eventGamesContinuation: eventGamesContinuation,
                          routeGamesContinuation: routeGamesContinuation,
                          roundStartsAtById: roundStartsAtById,
                          roundNameById: roundNameById,
                          viewSource: viewSource,
                          eventBroadcastId: eventBroadcastId,
                          accessContext: accessContext,
                          onOpen: onTap,
                          onRemove: onRemove,
                          onMoveToOwnTab: onMoveToOwnTab,
                        ),
                      );
                    }
                    : null,
            onRemove: onRemove,
            dragPayload:
                onRemove != null
                    ? null
                    : tournamentGameDragPayload(
                      liveGame,
                      tournamentTitle,
                      eventGames: eventGames,
                      routeTitle: routeTitle,
                      routeGames: routeGames,
                      eventGamesContinuation: eventGamesContinuation,
                      routeGamesContinuation: routeGamesContinuation,
                      roundStartsAtById: roundStartsAtById,
                      roundNameById: roundNameById,
                      viewSource: viewSource,
                      eventBroadcastId: eventBroadcastId,
                      accessContext: accessContext,
                    ),
            layout: layout,
            selected: selected,
            lockedReason: lockedReason,
            allowStockfishFallback: resolvedAllowStockfishFallback,
          ),
    );
    final eventId = batchScope?.eventId;
    if (eventId == null || lockedReason != null) return card;
    return GameCardPlayerActions(
      open:
          (white) => _openEventGamePlayer(
            ref,
            tournamentId: eventId,
            game: displayGame,
            player: white ? displayGame.whitePlayer : displayGame.blackPlayer,
            eventGames: eventGames,
            accessContext: accessContext,
          ),
      child: card,
    );
  }
}

/// Content signature of one tournament game card - the Flutter equivalent of
/// the web rail's `railRowEqual`: only the values the card actually renders.
Object _liveCardSignature({
  required GameCardData data,
  required bool selected,
  required bool allowStockfishFallback,
  required DesktopCardLayout layout,
  required String? lockedReason,
  required bool compact,
  required bool openOnSingleClick,
}) {
  return Object.hashAll(<Object?>[
    data.id,
    data.title,
    data.whiteName,
    data.blackName,
    data.whiteFederation,
    data.blackFederation,
    data.whiteTitle,
    data.blackTitle,
    data.whiteRating,
    data.blackRating,
    data.whiteFideId,
    data.blackFideId,
    data.whiteCustomPoints,
    data.blackCustomPoints,
    data.fen,
    data.lastMove,
    data.status,
    data.hasStarted,
    data.openingName,
    data.subtitle,
    data.whiteClockSeconds,
    data.blackClockSeconds,
    data.whiteClockCentiseconds,
    data.blackClockCentiseconds,
    data.lastMoveTime,
    data.activePlayer,
    data.canResolveRemoteFen,
    data.matchPlayAnchorIsWhite,
    data.whitePair,
    data.blackPair,
    selected,
    allowStockfishFallback,
    layout,
    lockedReason,
    compact,
    openOnSingleClick,
  ]);
}

/// Hands back the SAME widget instance while [signature] is unchanged, so
/// `Element.updateChild` short-circuits and the card's mini board, players,
/// clocks and eval bar are not rebuilt for an unrelated live tick.
class _LiveCardMemo extends StatefulWidget {
  const _LiveCardMemo({required this.signature, required this.builder});

  final Object signature;
  final Widget Function() builder;

  @override
  State<_LiveCardMemo> createState() => _LiveCardMemoState();
}

class _LiveCardMemoState extends State<_LiveCardMemo> {
  Object? _signature;
  Widget? _child;

  @override
  void initState() {
    super.initState();
    _signature = widget.signature;
    _child = widget.builder();
  }

  @override
  void didUpdateWidget(_LiveCardMemo oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(_signature, widget.signature)) {
      _signature = widget.signature;
      _child = widget.builder();
    }
  }

  @override
  Widget build(BuildContext context) => _child!;
}

/// Batch maps for card lists rendered without a [_TournamentGamesScope],
/// keyed by the list object every card of that list shares.
///
/// [liveContextBatchKeyForGame] chunks the whole context list to answer for
/// one game, so N cards each paying for it made one list rebuild O(N²).
/// Caching the map on the list keeps it O(N) per distinct list. The cached
/// length guards against a list mutated in place.
final Expando<(int, Map<String, LiveGamesBatchKey>)> _contextBatchKeysByList =
    Expando<(int, Map<String, LiveGamesBatchKey>)>('desktop-context-batch');

LiveGamesBatchKey? _memoizedContextBatchKey(
  GamesTourModel game,
  List<GamesTourModel> contextGames,
) {
  // The map holds only games that can be live, so a game
  // liveContextBatchKeyForGame would reject has no entry and reads null.
  final cached = _contextBatchKeysByList[contextGames];
  final Map<String, LiveGamesBatchKey> keys;
  if (cached != null && cached.$1 == contextGames.length) {
    keys = cached.$2;
  } else {
    keys = liveBatchKeysForGames(
      games: contextGames,
      scopePrefix: 'desktop_context',
      includeFinishedGames: true,
    );
    _contextBatchKeysByList[contextGames] = (contextGames.length, keys);
  }
  return keys[game.gameId];
}

// Observe the existing isolation boundary. Sliver children can be built for
// the scroll cache long before the first board actually reaches the viewport.
class _BoardBoundary extends RepaintBoundary {
  const _BoardBoundary({required this.onPaint, required super.child});
  final VoidCallback? onPaint;

  @override
  RenderRepaintBoundary createRenderObject(BuildContext context) =>
      _PaintedBoard()..onPaint = onPaint;

  @override
  void updateRenderObject(
    BuildContext context,
    covariant _PaintedBoard renderObject,
  ) {
    // A warm reopen can reuse a previously composited game card.
    if (onPaint != null && renderObject.onPaint == null) {
      renderObject.markNeedsPaint();
    }
    renderObject.onPaint = onPaint;
  }
}

class _PaintedBoard extends RenderRepaintBoundary {
  VoidCallback? onPaint;

  @override
  void paint(PaintingContext context, Offset offset) {
    super.paint(context, offset);
    onPaint?.call();
    onPaint = null;
  }
}

class _TournamentGamesScope extends InheritedWidget {
  const _TournamentGamesScope({
    required this.keysByGameId,
    required this.eventId,
    this.onBoardPaint,
    required super.child,
  });

  final Map<String, LiveGamesBatchKey> keysByGameId;
  final String? eventId;
  final VoidCallback? onBoardPaint;

  static _TournamentGamesScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_TournamentGamesScope>();

  @override
  bool updateShouldNotify(_TournamentGamesScope oldWidget) {
    return !identical(keysByGameId, oldWidget.keysByGameId) ||
        onBoardPaint != oldWidget.onBoardPaint ||
        eventId != oldWidget.eventId;
  }
}

enum _LiveGameContextAction {
  open,
  openNewTab,
  openNewWindow,
  openBackground,
  saveToLibrary,
  toggleLike,
  editLikeTags,
  share,
  copyShareLink,
  whiteProfile,
  blackProfile,
  copyGameId,
  moveToOwnTab,
  remove,
}

/// A board shown as a card can hold the reader's own analysis. The card's menu
/// only knows the plain game, so there saving stays with the board itself.
@visibleForTesting
bool liveGameMenuOffersSave(
  GamesTourModel game, {
  required bool besideActiveBoard,
}) => !besideActiveBoard && canSaveDesktopGameToLibrary(game);

Future<void> _showLiveGameContextMenu({
  required BuildContext context,
  required WidgetRef ref,
  required Offset position,
  required GamesTourModel game,
  required String tournamentTitle,
  required List<GamesTourModel> eventGames,
  required String routeTitle,
  required List<GamesTourModel> routeGames,
  required BoardTabGamesContinuation? eventGamesContinuation,
  required BoardTabGamesContinuation? routeGamesContinuation,
  required Map<String, DateTime?> roundStartsAtById,
  required Map<String, String> roundNameById,
  required ChessboardView viewSource,
  required String? eventBroadcastId,
  DesktopAccessContext? accessContext,
  VoidCallback? onOpen,
  VoidCallback? onRemove,
  VoidCallback? onMoveToOwnTab,
}) async {
  final shareUrl = buildDesktopGameShareUrl(game: game);
  final canSaveToLibrary = liveGameMenuOffersSave(
    game,
    besideActiveBoard: onRemove != null,
  );
  final isLiked = ref.read(isGameLikedProvider(game.likeId));
  final picked = await showDesktopContextMenu<_LiveGameContextAction>(
    context: context,
    position: position,
    width: 248,
    entries: [
      const DesktopContextMenuItem(
        value: _LiveGameContextAction.open,
        icon: Icons.open_in_new_rounded,
        label: 'Open game',
      ),
      // A board already on this screen moves; it is not opened twice.
      if (onMoveToOwnTab != null)
        const DesktopContextMenuItem(
          value: _LiveGameContextAction.moveToOwnTab,
          icon: Icons.add_to_photos_outlined,
          label: 'Move to its own tab',
        )
      else ...[
        const DesktopContextMenuItem(
          value: _LiveGameContextAction.openNewTab,
          icon: Icons.add_to_photos_outlined,
          label: 'Open in new tab',
        ),
        const DesktopContextMenuItem(
          value: _LiveGameContextAction.openNewWindow,
          icon: Icons.open_in_new_rounded,
          label: 'Open in new window',
        ),
        const DesktopContextMenuItem(
          value: _LiveGameContextAction.openBackground,
          icon: Icons.tab_unselected_rounded,
          label: 'Open in background',
        ),
      ],
      if (onRemove != null)
        const DesktopContextMenuItem(
          value: _LiveGameContextAction.remove,
          icon: Icons.close_rounded,
          label: 'Remove from this screen',
        ),
      if (canSaveToLibrary) ...[
        const DesktopContextMenuDivider(),
        const DesktopContextMenuItem(
          value: _LiveGameContextAction.saveToLibrary,
          icon: Icons.library_add_outlined,
          label: 'Save to library',
        ),
      ],
      const DesktopContextMenuDivider(),
      DesktopContextMenuItem(
        value: _LiveGameContextAction.toggleLike,
        icon: isLiked ? Icons.favorite_rounded : Icons.favorite_border_rounded,
        label: isLiked ? 'Remove from My Likes' : 'Like game',
      ),
      if (isLiked)
        const DesktopContextMenuItem(
          value: _LiveGameContextAction.editLikeTags,
          icon: Icons.sell_outlined,
          label: 'Edit like tags',
        ),
      const DesktopContextMenuDivider(),
      const DesktopContextMenuItem(
        value: _LiveGameContextAction.share,
        icon: Icons.share_rounded,
        label: 'Share Game',
      ),
      DesktopContextMenuItem(
        value: _LiveGameContextAction.copyShareLink,
        icon: Icons.copy_rounded,
        label: 'Copy share link',
        enabled: shareUrl != null,
      ),
      const DesktopContextMenuDivider(),
      const DesktopContextMenuItem(
        value: _LiveGameContextAction.whiteProfile,
        icon: Icons.person_outline_rounded,
        label: 'Open White profile',
      ),
      const DesktopContextMenuItem(
        value: _LiveGameContextAction.blackProfile,
        icon: Icons.person_2_outlined,
        label: 'Open Black profile',
      ),
      const DesktopContextMenuDivider(),
      const DesktopContextMenuItem(
        value: _LiveGameContextAction.copyGameId,
        icon: Icons.tag_rounded,
        label: 'Copy game ID',
      ),
    ],
  );
  if (picked == null || !context.mounted) return;

  // Opens admit themselves inside openTournamentGameTab/Window. Save, share,
  // share-link and liking are content actions on the game's provenance; the
  // saved game quota itself is decided by the save flow.
  final contentAction = switch (picked) {
    _LiveGameContextAction.saveToLibrary => DesktopAction.save,
    _LiveGameContextAction.share ||
    _LiveGameContextAction.copyShareLink => DesktopAction.share,
    // Liking stores the full game in My Likes: a copy of the content. Removing
    // a like is never gated.
    _LiveGameContextAction.toggleLike when !isLiked => DesktopAction.copy,
    _ => null,
  };
  if (contentAction != null) {
    var provenance = tournamentGameAccessContext(
      game,
      tournamentTitle,
      accessContext: accessContext,
      eventGamesContinuation: eventGamesContinuation,
      routeGamesContinuation: routeGamesContinuation,
      viewSource: viewSource,
      eventBroadcastId: eventBroadcastId,
    ).copyWith(action: contentAction, quota: DesktopQuota.none, additions: 0);
    final container = ProviderScope.containerOf(context, listen: false);
    provenance = await UnfinishedWork.track(
      () => resolveDesktopGameEventAccess(
        container,
        game: game,
        access: provenance,
        eventBroadcastId: eventBroadcastId,
      ),
    );
    if (!context.mounted) return;
    if (!admitDesktopAction(
      container,
      provenance,
      surface: 'tournament_game_context_menu',
    )) {
      return;
    }
  }

  switch (picked) {
    case _LiveGameContextAction.moveToOwnTab:
      onMoveToOwnTab?.call();
    case _LiveGameContextAction.remove:
      onRemove?.call();
    case _LiveGameContextAction.open when onRemove != null:
      onOpen?.call();
    case _LiveGameContextAction.open:
      await openTournamentGameTab(
        ref,
        game,
        tournamentTitle,
        eventGames: eventGames,
        routeTitle: routeTitle,
        routeGames: routeGames,
        eventGamesContinuation: eventGamesContinuation,
        routeGamesContinuation: routeGamesContinuation,
        roundStartsAtById: roundStartsAtById,
        roundNameById: roundNameById,
        viewSource: viewSource,
        eventBroadcastId: eventBroadcastId,
        accessContext: accessContext,
      );
    case _LiveGameContextAction.openNewTab:
      await openTournamentGameTab(
        ref,
        game,
        tournamentTitle,
        eventGames: eventGames,
        routeTitle: routeTitle,
        routeGames: routeGames,
        eventGamesContinuation: eventGamesContinuation,
        routeGamesContinuation: routeGamesContinuation,
        roundStartsAtById: roundStartsAtById,
        focus: true,
        reuseExisting: false,
        replaceActive: false,
        viewSource: viewSource,
        eventBroadcastId: eventBroadcastId,
        accessContext: accessContext,
      );
    case _LiveGameContextAction.openNewWindow:
      final container = ProviderScope.containerOf(context, listen: false);
      await openTournamentGameWindow(
        container: container,
        game: game,
        tournamentTitle: tournamentTitle,
        eventGames: eventGames,
        routeTitle: routeTitle,
        routeGames: routeGames,
        eventGamesContinuation: eventGamesContinuation,
        routeGamesContinuation: routeGamesContinuation,
        roundStartsAtById: roundStartsAtById,
        roundNameById: roundNameById,
        viewSource: viewSource,
        eventBroadcastId: eventBroadcastId,
        accessContext: accessContext,
      );
    case _LiveGameContextAction.openBackground:
      await openTournamentGameTab(
        ref,
        game,
        tournamentTitle,
        eventGames: eventGames,
        routeTitle: routeTitle,
        routeGames: routeGames,
        eventGamesContinuation: eventGamesContinuation,
        routeGamesContinuation: routeGamesContinuation,
        roundStartsAtById: roundStartsAtById,
        focus: false,
        reuseExisting: false,
        replaceActive: false,
        viewSource: viewSource,
        eventBroadcastId: eventBroadcastId,
        accessContext: accessContext,
      );
    case _LiveGameContextAction.saveToLibrary:
      await saveDesktopGameToLibrary(
        context: context,
        ref: ref,
        game: game,
        sourceLabel: tournamentTitle,
      );
    case _LiveGameContextAction.toggleLike:
      await toggleDesktopGameLike(context: context, ref: ref, game: game);
    case _LiveGameContextAction.editLikeTags:
      await showLikeTagsDialog(context, game.likeId);
    case _LiveGameContextAction.share:
      await showDesktopGameShareDialog(context: context, ref: ref, game: game);
    case _LiveGameContextAction.copyShareLink:
      await copyDesktopShareUrl(
        context,
        shareUrl,
        copiedLabel: 'Game link copied to clipboard',
        missingLabel: 'This game has no shareable link yet.',
      );
    case _LiveGameContextAction.whiteProfile:
      _openGamePlayerProfile(ref, game.whitePlayer);
    case _LiveGameContextAction.blackProfile:
      _openGamePlayerProfile(ref, game.blackPlayer);
    case _LiveGameContextAction.copyGameId:
      await Clipboard.setData(ClipboardData(text: game.gameId));
  }
}

void _openEventGamePlayer(
  WidgetRef ref, {
  required String tournamentId,
  required GamesTourModel game,
  required PlayerCard player,
  required List<GamesTourModel> eventGames,
  required DesktopAccessContext? accessContext,
}) {
  final tour = game.tourId.trim();
  if (tour.isEmpty || game.source != GameSource.supabase) {
    return _openGamePlayerProfile(ref, player);
  }
  // A combined event can show simultaneous sections. Only include the
  // selected section, with the tapped board's latest realtime snapshot.
  final section = [
    game,
    for (final row in eventGames)
      if (row.tourId == tour &&
          row.source == GameSource.supabase &&
          row.gameId != game.gameId)
        row,
  ];
  if (!section.any(isEventBoardGameVisible)) {
    return _openGamePlayerProfile(ref, player);
  }
  final selected = ref.read(selectedBroadcastModelProvider);
  openEventPlayerScoreCard(
    ref,
    synthesizePlayerStandingModel(
      name: player.name,
      title: player.title,
      countryCode:
          player.federation.isEmpty ? player.countryCode : player.federation,
      rating: player.rating,
      fideId: player.fideId,
    ),
    tourId: tour,
    broadcast: selected?.id == tournamentId ? selected : null,
    games: section,
    accessContext: accessContext,
  );
}

void _openGamePlayerProfile(WidgetRef ref, PlayerCard player) {
  WebEvent.playerSelect.track(WebPlacement.event);
  final name = player.name.trim();
  if (name.isEmpty) return;
  openPlayerProfile(
    ref,
    PlayerProfileArgs(
      playerName: name,
      fideId: player.fideId,
      title: player.title.trim().isEmpty ? null : player.title.trim(),
      federation:
          player.federation.trim().isNotEmpty
              ? player.federation.trim()
              : (player.countryCode.trim().isEmpty
                  ? null
                  : player.countryCode.trim()),
      rating: player.rating > 0 ? player.rating : null,
      gamebasePlayerId: player.gamebasePlayerId,
    ),
  );
}

class _LoadingState extends StatelessWidget {
  const _LoadingState();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: SizedBox(
        width: 18,
        height: 18,
        child: DesktopSpinner(
          fixedArc: true,
          semanticsLabel: 'Loading games',
          strokeWidth: 2,
          valueColor: AlwaysStoppedAnimation(context.chessColors.accent),
        ),
      ),
    );
  }
}

class TournamentGamesLoadError extends StatelessWidget {
  const TournamentGamesLoadError({required this.onRetry, super.key});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return _gamesNotice(
      context,
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            DesktopFeedbackTransition(
              onMount: true,
              child: Icon(
                Icons.cloud_off_outlined,
                size: 32,
                color: context.chessColors.secondary,
              ),
            ),
            const SizedBox(height: 12),
            Semantics(
              liveRegion: true,
              child: Text(
                'Could not load games',
                style: TextStyle(
                  color: context.chessColors.foreground,
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'The tournament feed did not respond. Check your connection and try again.',
              style: TextStyle(
                color: context.chessColors.secondary,
                fontSize: 14,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 16),
            DesktopHeaderActionButton(
              label: 'Retry',
              icon: Icons.refresh_rounded,
              onPress: onRetry,
              accented: true,
            ),
          ],
        ),
      ),
    );
  }
}

class TournamentGamesEmptyState extends StatelessWidget {
  const TournamentGamesEmptyState({
    required this.liveOnly,
    this.roundsScheduled = false,
    this.query = '',
    this.onClearSearch,
    this.onShowAll,
    super.key,
  });

  final bool liveOnly;
  final String query;
  final VoidCallback? onClearSearch;
  final VoidCallback? onShowAll;

  /// The event has rounds, but none has boards yet: the pairings are
  /// not out, so "No rounds yet" would be wrong.
  final bool roundsScheduled;

  @override
  Widget build(BuildContext context) {
    final searching = query.isNotEmpty;
    final icon =
        searching
            ? FIcons.search
            : liveOnly
            ? FIcons.radio
            : FIcons.calendarDays;
    final title =
        searching
            ? 'No ${liveOnly ? 'live ' : ''}games match "$query"'
            : liveOnly
            ? 'No live games right now'
            : roundsScheduled
            ? 'Pairings not published yet'
            : 'No rounds yet';
    final message =
        searching
            ? 'Check the spelling or try part of a name.'
            : !liveOnly
            ? roundsScheduled
                ? 'Games will appear here once the organizer publishes the pairings.'
                : "Tournament rounds will appear here once they're scheduled."
            : 'Turn off Live to see all games.';
    final reset =
        searching
            ? onClearSearch
            : liveOnly
            ? onShowAll
            : null;
    return _gamesNotice(
      context,
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 380),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DesktopFeedbackTransition(
                change: icon,
                onMount: true,
                child: Icon(
                  icon,
                  size: 28,
                  color: context.chessColors.secondary,
                ),
              ),
              const SizedBox(height: 12),
              Semantics(
                liveRegion: true,
                child: Text(
                  title,
                  maxLines: searching ? 2 : null,
                  overflow: searching ? TextOverflow.ellipsis : null,
                  style: TextStyle(
                    color: context.chessColors.foreground,
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                  textAlign: TextAlign.center,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                message,
                style: TextStyle(
                  color: context.chessColors.secondary,
                  fontSize: 14,
                ),
                textAlign: TextAlign.center,
              ),
              if (reset != null) ...[
                const SizedBox(height: 16),
                DesktopHeaderActionButton(
                  label: searching ? 'Clear search' : 'Show all games',
                  icon: searching ? FIcons.x : FIcons.list,
                  onPress: reset,
                  accented: true,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Sliver children mount only in the viewport plus the small prefetch band.
/// Their lifetime scopes safety-net refreshes without scanning the whole event.
class _CombinedRoundWatch extends ConsumerWidget {
  const _CombinedRoundWatch({required this.roundId, required this.child});
  final String roundId;
  final Widget child;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(combinedTournamentSelectedProvider)) return child;
    final key = ref
        .watch(combinedTournamentCategoriesProvider)
        .tourIds
        .join(',');
    final hall = ref.watch(combinedHallProvider(key).notifier);
    return CombinedHallRoundMount(hall: hall, roundId: roundId, child: child);
  }
}

/// A hall preview is partial; focused-game entry retains the complete catalog
/// path. Filtered collection views never enter this tournament-only path.
@visibleForTesting
Future<BoardTabGameArgs> completeCombinedBoardNavigation(
  ProviderContainer container,
  BoardTabGameArgs args,
) async {
  final source = args.sourceGame;
  if (source == null ||
      args.viewSource != ChessboardView.tour ||
      !container.read(combinedTournamentSelectedProvider)) {
    return args;
  }
  final sources =
      container.read(combinedTournamentCategoriesProvider).tourIds.toSet();
  if (!sources.contains(source.tourId) ||
      args.eventGames.isEmpty ||
      args.eventGames.any((row) => !sources.contains(row.tourId))) {
    return args;
  }
  try {
    final full = await container.read(
      combinedTournamentLinkProvider(source.tourId).future,
    );
    if (full != null && full.games.any((row) => row.id == args.gameId)) {
      return args.copyWith(
        eventBroadcastId: full.eventId,
        eventGames: [
          for (final row in full.games)
            row.id == args.gameId
                ? TournamentGameSummary.fromGamesTourModel(
                  source,
                  roundStartsAt: row.roundStartsAt,
                  roundName: row.roundName,
                )
                : row,
        ],
        clearEventGamesKey: true,
      );
    }
  } catch (_) {
    /* Keep usable preview boards when a source is offline. */
  }
  return args;
}
