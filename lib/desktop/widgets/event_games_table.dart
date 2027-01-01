import 'package:chessever/desktop/state/consultation_pairs_provider.dart';
import 'package:chessever/desktop/widgets/consultation_pair_name.dart';
import 'package:chessever/utils/consultation_pairs.dart';
import 'package:chessever/desktop/state/board_split_view.dart';
import 'package:chessever/desktop/shell/compact_web_layout.dart';
import 'package:chessever/desktop/widgets/phone_game_peek.dart';
import 'package:chessever/desktop/widgets/phone_game_picker.dart';
import 'package:chessever/desktop/widgets/game_drag_source.dart';
import 'package:chessever/desktop/widgets/game_tab_drag_payload.dart';
import 'package:chessever/desktop/combined/combined_category.dart';
import 'package:chessever/desktop/knockout/match_play.dart';
import 'package:chessever/desktop/knockout/match_time_controls.dart';
import 'package:chessever/desktop/widgets/match_time_control_segments_view.dart';
import 'package:chessever/utils/match_time_control_segments.dart';
import 'package:chessever/desktop/widgets/match_play_color_mark.dart';
import 'package:chessever/desktop/widgets/desktop_scroll_controller.dart';
import 'package:chessever/desktop/auth/web_pgn_access.dart';

import 'dart:async';

import '../state/local_board_games.dart';

import 'package:forui/forui.dart';

import 'package:chessever/desktop/auth/desktop_access_admission.dart';
import 'package:chessever/desktop/auth/desktop_access_context.dart';
import 'package:chessever/desktop/auth/desktop_past_event_access.dart';

import '../state/event_player_board_games.dart';

import 'dart:math' as math;

import 'package:chessever/desktop/services/retained_local_pgn.dart';
import 'package:chessever/desktop/widgets/desktop_game_points.dart';
import 'package:chessever/utils/awarded_points.dart';
import 'package:chessever/screens/chessboard/utils/pgn_external_compat.dart';

import 'package:flutter/foundation.dart' show setEquals;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart'
    show RenderAbstractViewport, ScrollDirection;
import 'package:flutter/services.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:intl/intl.dart' hide TextDirection;
import 'package:motor/motor.dart';

import 'package:chessever/desktop/services/gamebase_position_games_loader.dart';
import 'package:chessever/desktop/services/desktop_board_window_service.dart';
import 'package:chessever/desktop/services/board_unsaved_analysis_guard.dart';
import 'package:chessever/desktop/services/local_chess_database_repository.dart';
import 'package:chessever/desktop/services/local_pgn_source_recovery.dart';
import 'package:chessever/desktop/services/miniatures_access.dart';
import 'package:chessever/desktop/state/local_chess_library.dart';
import 'package:chessever/desktop/widgets/desktop_toast.dart';
import 'package:chessever/desktop/state/active_board_game.dart';
import 'package:chessever/desktop/reports/reports_open.dart'
    show
        reportInitialFenForStoryPly,
        reportOpeningStoryPlies,
        reportsQuerySingleType;
import 'package:chessever/desktop/reports/reports_providers.dart'
    show reportsFeedProvider, sortReportGames;
import 'package:chessever/desktop/reports/saved_game_report.dart'
    show hasSavedGameReport;
import 'package:chessever/desktop/state/board_pane_session.dart';
import 'package:chessever/desktop/state/desktop_tabs.dart';
import 'package:chessever/desktop/state/board_event_sections.dart';
import 'package:chessever/desktop/state/combined_tournament.dart'
    show combinedTournamentCategoryId;
import 'package:chessever/desktop/state/event_rail_games.dart';
import 'package:chessever/desktop/state/live_round_board_follow.dart';
import 'package:chessever/desktop/state/tournament_games.dart';
import 'package:chessever/desktop/utils/desktop_smart_game_sections.dart';
import 'package:chessever/desktop/widgets/adaptive_games_table.dart';
import 'package:chessever/desktop/widgets/board_unsaved_analysis_dialog.dart';
import 'package:chessever/desktop/widgets/cursor_mode.dart';
import 'package:chessever/desktop/widgets/desktop_compact_player_identity.dart';
import 'package:chessever/desktop/widgets/desktop_context_menu.dart';
import 'package:chessever/desktop/widgets/desktop_segmented_tabs.dart';
import 'package:chessever/desktop/widgets/desktop_tappable.dart';
import 'package:chessever/desktop/widgets/desktop_tooltip.dart';
import 'package:chessever/desktop/widgets/desktop_underline_tab.dart';
import 'package:chessever/desktop/widgets/new_tab_modifier.dart';
import 'package:chessever/desktop/widgets/spring_scroll_physics.dart';
import 'package:chessever/desktop/widgets/round_header_card.dart';
import 'package:chessever/desktop/widgets/spring_tokens.dart';
import 'package:chessever/desktop/widgets/desktop_team_standings_view.dart';
import 'package:chessever/desktop/widgets/tournament_standings_view.dart';
import 'package:chessever/screens/tour_detail/games_tour/providers/knockout_tournament_state_provider.dart';
import 'package:chessever/desktop/reports/reports_query.dart';
import 'package:chessever/desktop/widgets/table_display_value.dart';
import 'package:chessever/desktop/widgets/database_game_label.dart';
import 'package:chessever/repository/gamebase/collections/collection_copy_pgn.dart';
import 'package:chessever/repository/gamebase/collections/collection_copy_rules.dart';
import 'package:chessever/repository/gamebase/gamebase_repository.dart';
import 'package:chessever/repository/supabase/game/games.dart';
import 'package:chessever/repository/supabase/game/game_repository.dart';
import 'package:chessever/screens/chessboard/provider/game_pgn_stream_provider.dart';
import 'package:chessever/screens/chessboard/provider/chess_board_screen_provider_new.dart';
import 'package:chessever/screens/countrymen/provider/countrymen_combined_games_provider.dart';
import 'package:chessever/screens/favorites/player_games/provider/favorites_combined_games_provider.dart';
import 'package:chessever/screens/gamebase/providers/explorer_games_cache.dart';
import 'package:chessever/screens/library/providers/gamebase_database_games_provider.dart';
import 'package:chessever/screens/library/utils/gamebase_pgn_builder.dart'
    show buildPgnFromGamebaseData, pgnHasMoves;
import 'package:chessever/screens/player_profile/provider/player_profile_provider.dart';
import 'package:chessever/screens/premium_games/providers/premium_games_provider.dart';
import 'package:chessever/screens/tour_detail/games_tour/models/games_app_bar_view_model.dart';
import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever/screens/tour_detail/games_tour/providers/games_tour_provider.dart';
import 'package:chessever/screens/tour_detail/games_tour/utils/live_game_position_resolver.dart';
import 'package:chessever/screens/tour_detail/games_tour/widgets/game_card_wrapper/live_game_card_provider.dart';
import 'package:chessever/desktop/widgets/desktop_header_icon_button.dart';
import 'package:chessever/desktop/widgets/desktop_keyboard_action.dart';
import 'package:chessever/desktop/widgets/desktop_search_field.dart';
import 'package:chessever/desktop/widgets/event_rail_search.dart';
import 'package:chessever/desktop/widgets/tournament_category_switcher.dart';
import 'package:chessever/desktop/events/what_to_watch_provider.dart'
    show watchEventRating;
import 'package:chessever/desktop/events/phone_event_header.dart'
    show PhoneEventAction, PhoneEventSheetTitle, showPhoneEventSheet;
import 'package:chessever/theme/app_theme.dart';
import 'package:chessever/widgets/backfilled_federation_flag.dart';
import 'package:chessever/widgets/atomic_countdown_text.dart';
import 'package:chessever/desktop/widgets/desktop_spinner.dart';
import 'package:chessever/desktop/widgets/live_indicator.dart';

const Duration _kSidebarLiveActivityWindow = Duration(minutes: 120);

typedef _EventRoundExpansionKey = ({String id, bool initiallyExpanded});

final _eventRoundExpandedProvider = StateProvider.autoDispose
    .family<bool, _EventRoundExpansionKey>((ref, key) => key.initiallyExpanded);

/// Independently expanded Event-rail rounds, scoped per Board tab and event.
/// `null` means first use, when the selected game's round opens by default; an
/// empty set means the user explicitly collapsed every round.
final _eventRailExpandedRoundsProvider = StateProvider.autoDispose
    .family<Set<String>?, String>((ref, scope) => null);

/// Legacy matchup disclosure state (retained for unit-test coverage of
/// collapse-all semantics on newly arriving matchups).
typedef EventRailMatchupExpansionState =
    ({bool collapseNewMatchups, Set<String> exceptions});

/// Per-tab, per-event matchup disclosure state in the event rail.
///
/// While [collapseAllOverride] is `null`, each matchup uses its smart default
/// (team matchups expand by default; match-play and knockout player matchups
/// expand only when they hold the selected game, are live, or are the first
/// matchup of a round with neither). Individual header toggles live in
/// [manualOverrides] so toggling one matchup never disturbs smart defaults for
/// other matchups.
typedef EventRailSmartMatchupExpansionState =
    ({bool? collapseAllOverride, Map<String, bool> manualOverrides});

final _eventRailMatchupExpansionProvider = StateProvider.autoDispose
    .family<EventRailSmartMatchupExpansionState, String>(
      (ref, scope) => (
        collapseAllOverride: null,
        manualOverrides: const <String, bool>{},
      ),
    );

Set<String> _resolveExpandedEventRoundIds({
  required Set<String>? stored,
  required List<String> orderedRoundIds,
  String? initialRoundId,
}) {
  if (stored == null) {
    if (initialRoundId != null && orderedRoundIds.contains(initialRoundId)) {
      return <String>{initialRoundId};
    }
    return orderedRoundIds.isEmpty
        ? const <String>{}
        : <String>{orderedRoundIds.first};
  }
  return stored.where(orderedRoundIds.contains).toSet();
}

String _eventRailMatchupId(
  _EventRoundGroup group,
  _EventRoundSegment segment,
) => '${group.id}:${segment.id}';

@visibleForTesting
bool eventRailMatchupIsExpanded({
  required EventRailMatchupExpansionState state,
  required String matchupId,
}) =>
    state.collapseNewMatchups
        ? state.exceptions.contains(matchupId)
        : !state.exceptions.contains(matchupId);

@visibleForTesting
EventRailMatchupExpansionState eventRailMatchupStateAfterToggleAll({
  required EventRailMatchupExpansionState state,
  required List<String> matchupIds,
}) {
  final allExpanded = matchupIds.every(
    (id) => eventRailMatchupIsExpanded(state: state, matchupId: id),
  );
  return (collapseNewMatchups: allExpanded, exceptions: const <String>{});
}

@visibleForTesting
bool eventRailResolveMatchupExpanded({
  required EventRailSmartMatchupExpansionState state,
  required String matchupId,
  required bool defaultExpanded,
}) {
  final manual = state.manualOverrides[matchupId];
  if (manual != null) return manual;
  final override = state.collapseAllOverride;
  if (override != null) return !override;
  return defaultExpanded;
}

@visibleForTesting
EventRailSmartMatchupExpansionState eventRailToggleSingleMatchup({
  required EventRailSmartMatchupExpansionState state,
  required String matchupId,
  required bool currentlyExpanded,
}) {
  return (
    collapseAllOverride: state.collapseAllOverride,
    manualOverrides: Map<String, bool>.unmodifiable({
      ...state.manualOverrides,
      matchupId: !currentlyExpanded,
    }),
  );
}

@visibleForTesting
EventRailSmartMatchupExpansionState eventRailToggleAllMatchups({
  required EventRailSmartMatchupExpansionState state,
  required Map<String, bool> defaultExpandedByMatchupId,
}) {
  final allExpanded = defaultExpandedByMatchupId.entries.every(
    (entry) => eventRailResolveMatchupExpanded(
      state: state,
      matchupId: entry.key,
      defaultExpanded: entry.value,
    ),
  );
  return (
    collapseAllOverride: allExpanded,
    manualOverrides: const <String, bool>{},
  );
}

bool _eventRailSegmentDefaultExpanded({
  required _EventRoundGroup group,
  required _EventRoundSegment segment,
  required String? selectedGameId,
}) {
  if (segment.title == null || !segment.collapseInactiveByDefault) {
    return true;
  }
  if (segment.isLive) return true;
  final selected = selectedGameId?.trim();
  if (selected != null &&
      selected.isNotEmpty &&
      segment.games.any((game) => game.id == selected)) {
    return true;
  }
  final collapsible = <_EventRoundSegment>[
    for (final candidate in group.displaySegments)
      if (candidate.title != null && candidate.collapseInactiveByDefault)
        candidate,
  ];
  if (collapsible.isEmpty) return true;
  final hasActive = collapsible.any(
    (candidate) =>
        candidate.isLive ||
        (selected != null &&
            selected.isNotEmpty &&
            candidate.games.any((game) => game.id == selected)),
  );
  return !hasActive && identical(segment, collapsible.first);
}

Map<String, bool> _eventRailDefaultExpandedByMatchupId({
  required List<_EventRoundGroup> roundGroups,
  required String? selectedGameId,
}) {
  return <String, bool>{
    for (final group in roundGroups)
      for (final segment in group.displaySegments)
        if (segment.title != null)
          _eventRailMatchupId(group, segment): _eventRailSegmentDefaultExpanded(
            group: group,
            segment: segment,
            selectedGameId: selectedGameId,
          ),
  };
}

@visibleForTesting
Set<String> eventRailExpandedRoundIdsAfterNavigation({
  required Set<String>? stored,
  required List<String> orderedRoundIds,
  required String destinationRoundId,
}) {
  final next = _resolveExpandedEventRoundIds(
    stored: stored,
    orderedRoundIds: orderedRoundIds,
  );
  if (orderedRoundIds.contains(destinationRoundId)) {
    next.add(destinationRoundId);
  }
  return Set<String>.unmodifiable(next);
}

final _gameRailTabProvider = StateProvider.autoDispose
    .family<_GameRailTab?, String>((ref, tabId) => null);

enum _BoardEventRailView { games, standings }

final _boardEventRailViewProvider = StateProvider.autoDispose
    .family<_BoardEventRailView, String>(
      (ref, tabId) => _BoardEventRailView.games,
    );

/// Another section of the open game's event, picked for the games list. The
/// board keeps its game. [ownTourId] is the section that game was in then;
/// the choice ends when a game of another one opens.
typedef _EventRailSection = ({String tourId, String title, String ownTourId});

final _eventRailSectionProvider = StateProvider.autoDispose
    .family<_EventRailSection?, String>((ref, tabId) => null);

String _eventRailOwnTourId(BoardTabGameArgs? args) => _eventRailStandingsTourId(
  activeArgs: args,
  games: args?.eventGames ?? const <TournamentGameSummary>[],
  keyedTourId: args?.eventGamesKey?.tourId,
);

bool _eventRailIsCombined(BoardTabGameArgs? args) =>
    hasCombinedTournamentSources(
      (args?.eventGames ?? const <TournamentGameSummary>[]).map(
        (game) => game.tourId,
      ),
    );

/// What the games list goes by: the open game's own args, or, while the
/// reader has picked another section, that section with the same source list
/// beside it. The very same [own] when no other section is shown.
BoardTabGameArgs? _eventRailArgsFor(
  BoardTabGameArgs? own,
  _EventRailSection? section,
) {
  if (own == null || section == null) return own;
  final ownTourId = _eventRailOwnTourId(own);
  if (section.ownTourId != ownTourId ||
      section.tourId == ownTourId && !_eventRailIsCombined(own)) {
    return own;
  }
  return BoardTabGameArgs(
    gameId: own.gameId,
    gameListSelectedId: own.gameListSelectedId,
    pgn: own.pgn,
    label: own.label,
    whiteName: own.whiteName,
    blackName: own.blackName,
    eventBroadcastId: own.eventBroadcastId,
    tournamentTitle: section.title,
    eventGamesKey: BoardTabEventGamesKey(tourId: section.tourId),
    routeTitle: own.routeTitle,
    routeGames: own.routeGames,
    routeGamesContinuation: own.routeGamesContinuation,
    databaseTitle: own.databaseTitle,
    databaseGames: own.databaseGames,
    databaseGamesPagination: own.databaseGamesPagination,
    databaseGamesContinuation: own.databaseGamesContinuation,
    // Its games are judged by the source this game was found in.
    accessContext: own.sourceAccessContext,
  );
}

final _eventRailLiveFirstProvider = StateProvider.autoDispose
    .family<bool, String>((ref, tabId) => false);

@visibleForTesting
final eventRailNowProviderForTesting = Provider<DateTime Function()>(
  (ref) => DateTime.now,
);

bool _eventGameReplacementConfirmationOpen = false;

/// Counts rail entries whose widget was actually constructed.
///
/// With lazily built entries only the rows the rail's [ListView] mounts run
/// their builder, so this stays proportional to the viewport instead of the
/// number of loaded boards in a large live event. Tests reset it to prove a
/// rail rebuild does not construct widgets for off-screen rows.
@visibleForTesting
int eventRailEntryBuilds = 0;

@visibleForTesting
List<String> eventRailRangeSelectionIds({
  required List<TournamentGameSummary> orderedGames,
  required String? anchorGameId,
  required String targetGameId,
}) {
  if (orderedGames.isEmpty) return const <String>[];
  final targetIndex = orderedGames.indexWhere(
    (game) => game.id == targetGameId,
  );
  if (targetIndex < 0) return const <String>[];
  final anchorIndex =
      anchorGameId == null
          ? -1
          : orderedGames.indexWhere((game) => game.id == anchorGameId);
  final start =
      anchorIndex < 0 ? targetIndex : math.min(anchorIndex, targetIndex);
  final end =
      anchorIndex < 0 ? targetIndex : math.max(anchorIndex, targetIndex);
  return [for (var i = start; i <= end; i++) orderedGames[i].id];
}

@visibleForTesting
List<String> eventRailOrderedIdsForTesting(
  List<TournamentGameSummary> games, {
  bool preserveInputOrder = false,
  bool knockoutEvent = false,
}) {
  return _buildRoundGroups(
        games,
        groupByRound: true,
        preserveInputOrder: preserveInputOrder,
        knockoutEvent: knockoutEvent,
      )
      .expand((group) => group.games)
      .map((game) => game.id)
      .toList(growable: false);
}

@visibleForTesting
List<
  ({
    String id,
    String title,
    String status,
    bool pairingOnly,
    List<String> gameIds,
    DateTime? startsAt,
  })
>
eventRailRoundGroupsForTesting(
  List<TournamentGameSummary> games, {
  bool? combinedSources,
  bool preserveInputOrder = false,
  bool knockoutEvent = false,
}) {
  return [
    for (final group in _buildRoundGroups(
      games,
      groupByRound: true,
      combinedSources: combinedSources,
      preserveInputOrder: preserveInputOrder,
      knockoutEvent: knockoutEvent,
    ))
      (
        id: group.id,
        title: group.title,
        status: group.status.name,
        pairingOnly: group.pairingOnly,
        startsAt: group.startsAt,
        gameIds: [for (final game in group.games) game.id],
      ),
  ];
}

@visibleForTesting
List<String> eventRailCatalogRoundTitlesForTesting({
  required List<EventRailRoundMetadata> roundCatalog,
  List<TournamentGameSummary> games = const <TournamentGameSummary>[],
  required DateTime now,
}) {
  final keyFor = _roundKeyResolverFor(games);
  final gamesByRoundKey = <String, List<TournamentGameSummary>>{};
  for (final game in games) {
    gamesByRoundKey
        .putIfAbsent(keyFor(game), () => <TournamentGameSummary>[])
        .add(game);
  }
  return _catalogOrderedRoundGroups(
    roundCatalog: roundCatalog,
    gamesByRoundKey: gamesByRoundKey,
    now: now,
  ).map((group) => group.title).toList(growable: false);
}

@visibleForTesting
bool shouldLoadEventRailCatalog({
  required bool isForegroundTab,
  required bool hasFallbackRail,
  required bool fallbackIsEvent,
}) {
  return isForegroundTab && (!hasFallbackRail || fallbackIsEvent);
}

@visibleForTesting
DateTime? eventRailNextRoundAdvanceAtForTesting({
  required List<EventRailRoundMetadata> roundCatalog,
  required DateTime now,
}) => _nextEventRailRoundAdvanceAt(roundCatalog, now: now);

DateTime? _nextEventRailRoundAdvanceAt(
  List<EventRailRoundMetadata> roundCatalog, {
  required DateTime now,
}) {
  DateTime? nextStart;
  for (final round in roundCatalog) {
    final startsAt = round.startsAt;
    if (startsAt == null || !startsAt.isAfter(now)) continue;
    if (nextStart == null || startsAt.isBefore(nextStart)) {
      nextStart = startsAt;
    }
  }
  return nextStart;
}

@visibleForTesting
class EventRailRoundAdvanceController {
  EventRailRoundAdvanceController({required VoidCallback onAdvance})
    : _onAdvance = onAdvance;

  final VoidCallback _onAdvance;
  Timer? _timer;
  DateTime? _scheduledAt;

  void update(
    List<EventRailRoundMetadata> roundCatalog, {
    required DateTime now,
  }) {
    final nextStart = _nextEventRailRoundAdvanceAt(roundCatalog, now: now);
    final sameSchedule =
        nextStart != null && _scheduledAt?.isAtSameMomentAs(nextStart) == true;
    if (sameSchedule && _timer?.isActive == true) return;
    if (nextStart == null && _scheduledAt == null && _timer == null) return;

    _timer?.cancel();
    _timer = null;
    _scheduledAt = nextStart;
    if (nextStart == null) return;

    _timer = Timer(
      nextStart.difference(now) + const Duration(milliseconds: 1),
      () {
        _timer = null;
        _scheduledAt = null;
        _onAdvance();
      },
    );
  }

  void dispose() {
    _timer?.cancel();
    _timer = null;
    _scheduledAt = null;
  }
}

@visibleForTesting
List<({String? title, String? score, List<String> gameIds})>
eventRailRoundSegmentsForTesting(
  List<TournamentGameSummary> games, {
  bool knockoutEvent = false,
}) {
  return [
    for (final group in _buildRoundGroups(
      games,
      groupByRound: true,
      knockoutEvent: knockoutEvent,
    ))
      for (final segment in group.displaySegments)
        (
          title: segment.title,
          score: segment.scoreLabel,
          gameIds: [for (final game in segment.games) game.id],
        ),
  ];
}

/// Match-play view of the event rail: every segment in render order (after
/// the rail's live-first pass), with the colour of the TOP line of each row.
/// [window] cuts the render window the way the rail does for big events.
@visibleForTesting
List<
  ({String? title, String? score, List<String> gameIds, List<bool>? topIsWhite})
>
eventRailMatchPlaySegmentsForTesting(
  List<TournamentGameSummary> games, {
  bool knockoutEvent = true,
  bool liveFirst = false,
  DateTime? now,
  List<EventRailRoundMetadata> roundCatalog = const <EventRailRoundMetadata>[],
  List<TournamentGameSummary>? window,
}) {
  final full = _buildRoundGroups(
    games,
    groupByRound: true,
    now: now,
    roundCatalog: roundCatalog,
    knockoutEvent: knockoutEvent,
  );
  final groups =
      window == null
          ? full
          : _withFullRailMatchPlayGroups(
            _buildRoundGroups(
              window,
              groupByRound: true,
              now: now,
              roundCatalog: roundCatalog,
              knockoutEvent: knockoutEvent,
            ),
            full,
            window,
          );
  return [
    for (final group in groups)
      for (final segment in group.displaySegments)
        () {
          final shown = _segmentGamesForDisplay(
            segment,
            liveFirst: liveFirst,
            eventRound: true,
          );
          final anchors = segment.matchPlayAnchors;
          return (
            title: segment.title,
            score: segment.scoreLabel,
            gameIds: [for (final game in shown) game.id],
            topIsWhite:
                anchors == null
                    ? null
                    : [for (final game in shown) anchors[game.id] ?? true],
          );
        }(),
  ];
}

@visibleForTesting
List<TournamentGameSummary> eventRailMergeFreshEventGamesForTesting(
  List<TournamentGameSummary> fallbackGames,
  List<TournamentGameSummary> freshGames,
) {
  return _mergeFreshEventGameSummaries(fallbackGames, freshGames);
}

@visibleForTesting
List<TournamentGameSummary> eventRailMergeTournamentProviderGamesForTesting(
  List<TournamentGameSummary> fallbackGames,
  List<Games> freshGames,
) {
  return _mergeFreshTournamentProviderGames(fallbackGames, freshGames);
}

@visibleForTesting
List<LiveGamesBatchKey> eventRailLiveBatchKeysForTesting({
  required String activeTabId,
  required List<TournamentGameSummary> games,
  required bool isEventRail,
  required bool isDatabaseRail,
}) {
  return _eventRailLiveBatchKeys(
    activeTabId: activeTabId,
    games: games,
    kind:
        isDatabaseRail
            ? _GameListKind.database
            : isEventRail
            ? _GameListKind.event
            : _GameListKind.source,
  );
}

@visibleForTesting
List<TournamentGameSummary> eventRailWindowContinuationGamesForTesting({
  required List<TournamentGameSummary> fallbackGames,
  required List<TournamentGameSummary> providerGames,
  required String? selectedGameId,
  required int visibleLimit,
}) {
  return _windowContinuationGames(
    fallbackGames: fallbackGames,
    providerGames: providerGames,
    selectedGameId: selectedGameId,
    visibleLimit: visibleLimit,
  );
}

/// Whether [tourId] is a knockout event, for the rail's match-play opt-in.
/// The rail already reads the same state for its team-standings decision.
final _eventRailKnockoutTourProvider = Provider.autoDispose
    .family<bool, String>(
      (ref, tourId) => ref.watch(
        knockoutTournamentStateProvider(
          tourId,
        ).select((state) => state.isKnockout && !state.isTeamEvent),
      ),
    );

/// The match-play opt-in for keyboard paths that run outside the rail's
/// build. Never wakes the tournament-format provider: when no rail is
/// watching it, the answer is false and prev/next keeps the plain order.
bool _eventRailMatchPlayKnockoutFor(
  WidgetRef ref,
  BoardTabGameArgs? args,
  List<TournamentGameSummary> games,
) {
  if (preserveTournamentEventInputOrder(args, games)) return false;
  if (!eventRailMayHoldMatchPlay(games)) return false;
  final tourId = _eventRailStandingsTourId(
    activeArgs: args,
    games: games,
    keyedTourId: args?.eventGamesKey?.tourId,
  );
  if (tourId.isEmpty) return false;
  final provider = _eventRailKnockoutTourProvider(tourId);
  return ref.exists(provider) && ref.read(provider);
}

/// Board-pane companion table for the event that produced the active game.
///
/// The source of truth is the active Board tab's [BoardTabGameArgs]. The
/// legacy [tournamentGamesProvider] is kept as a fallback for older flows
/// that still load a tournament into the scratch board through PGN intake.
class EventGamesTable extends ConsumerStatefulWidget {
  const EventGamesTable({
    super.key,
    required this.tabId,
    this.onClose,
    this.phonePicker = false,
  });

  final bool phonePicker;

  static const double width = 320;

  final String tabId;

  /// Optional dismissal hook. When supplied, the rail renders a close
  /// affordance in its header that invokes this. Hosts wire it to the
  /// outer split-view controller's `collapse(...)` so the rail's
  /// collapsed-state restore button takes over.
  final VoidCallback? onClose;

  @override
  ConsumerState<EventGamesTable> createState() => _EventGamesTableState();
}

class _EventGamesTableState extends ConsumerState<EventGamesTable>
    with WidgetsBindingObserver {
  static const double _databaseScrollPrefetchExtent = 360;
  static const double _databaseGameRowHeight = 44;

  /// Above and below each row, so two games read apart and a game's two
  /// players read together.
  static const double _databaseGameRowGap = 3;

  /// The step from one row to the next.
  static const double _databaseGameRowExtent =
      _databaseGameRowHeight + _databaseGameRowGap * 2;
  static const int _continuationInitialContextRadius = 30;
  static const int _continuationVisiblePageSize =
      _continuationInitialContextRadius * 2 + 1;
  static const int _eventRailRenderPageSize = kEventRailGamesPageSize;

  final ScrollController _scrollController = DesktopScrollController();
  final FocusNode _railFocusNode = FocusNode(debugLabel: 'event-games-rail');
  final _searchController = TextEditingController();
  final _searchFocus = FocusNode(debugLabel: 'event-rail-search');
  EventRailSearch _search = EventRailSearch('');
  Timer? _searchPageTimer;
  Object? _searchPageScope;

  void _scheduleSearchPage(Object? scope, Future<void> Function()? load) {
    if (scope != _searchPageScope || load == null) {
      _searchPageTimer?.cancel();
      _searchPageTimer = null;
      _searchPageScope = scope;
    }
    if (load == null || _searchPageTimer != null) return;
    _searchPageTimer = Timer(const Duration(milliseconds: 220), () {
      _searchPageTimer = null;
      if (!mounted || _searchPageScope != scope) return;
      unawaited(load());
    });
  }

  void _updateSearch(String query) {
    _scheduleSearchPage(null, null);
    setState(() {
      _search = EventRailSearch(query);
      _lastScrollSignature = null;
      _userScrolledSelectionKey = null;
    });
    if (_scrollController.hasClients) _scrollController.jumpTo(0);
  }

  final Map<String, GlobalKey> _rowKeys = <String, GlobalKey>{};
  final Map<String, int> _continuationVisibleLimits = <String, int>{};
  String? _lastScrollSignature;
  String? _lastScrollSelectionKey;
  String? _userScrolledSelectionKey;
  String? _lastAutoExpandedMatchupSelectionKey;
  String? _loadingDatabaseTabId;
  String? _databaseLoadErrorTabId;
  String? _highlightedGameId;
  String? _rangeAnchorGameId;
  Set<String> _highlightedGameIds = const <String>{};
  Future<void> _highlightNavigationTail = Future<void>.value();
  String? _lastCanonicalSelectionId;
  ({String staleId, String canonicalId})? _pendingHighlightSync;
  String? _databaseLoadError;
  String? _loadingContinuationKey;
  String? _continuationLoadErrorKey;
  String? _continuationLoadError;
  EventRailGamesProviderKey? _scheduledEventRailProviderKey;
  BoardTabEventGamesKey? _scheduledEventRailSelection;
  bool? _scheduledEventRailForeground;
  int _eventRailScheduleGeneration = 0;
  String? _activatedEventRailTourId;
  bool _eventRailWasActivated = false;
  bool _appLifecycleAllowsStreaming = true;

  /// The tour catalog [_watchFreshTournamentEventGames] keeps alive, and the
  /// activity this rail last reported for it. See [_syncRailPolling].
  GamesTourNotifier? _railPollingNotifier;
  bool? _railPollingActive;
  String? _pendingRailPollingTourId;
  bool _pendingRailPollingActive = false;
  bool _railPollingSyncScheduled = false;
  String get _railPollingConsumerId => 'event-rail:${widget.tabId}';
  String? _eventRailPageScope;
  String? _eventRailPageSelectionId;
  int _eventRailVisibleLimit = _eventRailRenderPageSize;
  late final EventRailRoundAdvanceController _roundAdvanceController;

  /// Whether the last build opted this rail into match-play knockout rounds.
  /// Keyboard paths outside build read it so prev/next walks the same order
  /// the rail shows.
  bool _lastMatchPlayKnockout = false;

  /// Focus-follow bookkeeping for match play (see
  /// [decideMatchPlayFocusFollow]); scoped to [_matchPlayFollowTabId].
  MatchPlayFollowState? _matchPlayFollow;
  String? _matchPlayFollowTabId;

  /// Focus-follow bookkeeping for live-round same-board transitions (see
  /// [decideLiveRoundBoardFollow]); scoped to [_liveRoundBoardFollowTabId].
  LiveRoundBoardFollowState? _liveRoundBoardFollow;
  String? _liveRoundBoardFollowTabId;

  /// Whether the reader watched the open game live to its end, which both
  /// follow rules require; scoped to [_watchedGameTabId].
  WatchedGame? _watchedGame;
  String? _watchedGameTabId;

  /// A published pairing can precede play by days. Track rounds with a live
  /// board separately from the catalog and the current render window.
  String? _knownLiveRoundsScope;
  final Set<String> _knownLiveRoundIds = <String>{};
  final Set<String> _userCollapsedRoundIds = <String>{};

  /// Set once the reader has picked a section. From then on the header stays
  /// while a section's games load, or when it has none yet.
  bool _pickedSection = false;

  /// The last sections read, for the moment a game of another one opens.
  BoardEventSections? _lastSections;

  /// Rounds of a picked section that turned out to have no games (a tiebreak
  /// nobody needed). Such a round is not the one to open first.
  final Set<String> _emptySectionRounds = <String>{};

  /// Ordered-row count behind the current window, so growth stops at the end
  /// of what is loaded instead of climbing forever.
  int _eventRailWindowTotal = 0;

  /// Rail entries by content id, reused across rebuilds while their signature
  /// still matches (see [_buildRoundGroupsList] and [_RailChunkSignature]).
  final Map<String, _RailEntry> _railEntryCache = <String, _RailEntry>{};

  /// The current build's rail inputs, read by cached row callbacks at INVOKE
  /// time — the same reason the web rail keeps `onSelectRef.current = onSelect`
  /// (RoundGamesList.tsx:403).
  List<TournamentGameSummary> _railLatestOrderedGames =
      const <TournamentGameSummary>[];
  List<TournamentGameSummary> _railLatestScopeGames =
      const <TournamentGameSummary>[];
  BoardTabGameArgs? _railLatestArgs;
  _GameListKind _railLatestKind = _GameListKind.event;
  String _railLatestTitle = '';
  Map<String, LiveGamesBatchKey> _railLatestLiveBatchKeys =
      const <String, LiveGamesBatchKey>{};

  @override
  void initState() {
    super.initState();
    _roundAdvanceController = EventRailRoundAdvanceController(
      onAdvance: () {
        if (!mounted) return;
        setState(() {});
      },
    );
    WidgetsBinding.instance.addObserver(this);
    _appLifecycleAllowsStreaming = _lifecycleAllowsStreaming(
      WidgetsBinding.instance.lifecycleState,
    );
    _scrollController.addListener(_onScroll);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final allowsStreaming = _lifecycleAllowsStreaming(state);
    if (_appLifecycleAllowsStreaming == allowsStreaming || !mounted) return;
    // A hidden window or browser tab draws no frames, so build cannot see it.
    if (!allowsStreaming) _watchedGame = watchedGameAfterHiding(_watchedGame);
    setState(() => _appLifecycleAllowsStreaming = allowsStreaming);
  }

  bool _lifecycleAllowsStreaming(AppLifecycleState? state) {
    return state == null ||
        state == AppLifecycleState.resumed ||
        state == AppLifecycleState.inactive;
  }

  @override
  void dispose() {
    _eventRailScheduleGeneration++;
    _roundAdvanceController.dispose();
    WidgetsBinding.instance.removeObserver(this);
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    _railFocusNode.dispose();
    _searchPageTimer?.cancel();
    _searchController.dispose();
    _searchFocus.dispose();
    _releaseRailPolling();
    super.dispose();
  }

  /// Reports this rail as a desktop polling consumer of the tour catalog it
  /// watches, active only while its Board tab is on screen and streaming.
  ///
  /// Unregistered, the catalog counted as unmanaged and re-read the whole
  /// tour every 5 s for as long as the Board tab existed, on screen or not.
  /// In the browser that was a 120 ms main-thread task every 5 s on Home
  /// (923 games of a finished Blitz section, 207 KB a read), the hitch that
  /// made scrolling For You stutter. Registered, the tour polls only while a
  /// consumer of it is on screen; the rail keeps its last games while hidden.
  void _syncRailPolling({required String? tourId, required bool active}) {
    _pendingRailPollingTourId = tourId;
    _pendingRailPollingActive = active;
    if (_railPollingSyncScheduled) return;
    _railPollingSyncScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _railPollingSyncScheduled = false;
      if (!mounted) return;
      final tourId = _pendingRailPollingTourId;
      final active = _pendingRailPollingActive;
      final notifier =
          tourId == null ? null : ref.read(gamesTourProvider(tourId).notifier);
      if (identical(notifier, _railPollingNotifier) &&
          active == _railPollingActive) {
        return;
      }
      if (!identical(notifier, _railPollingNotifier)) _releaseRailPolling();
      if (notifier == null) return;
      _railPollingNotifier = notifier;
      _railPollingActive = active;
      notifier.setDesktopPollingConsumer(
        consumerId: _railPollingConsumerId,
        active: active,
      );
    });
  }

  void _releaseRailPolling() {
    final notifier = _railPollingNotifier;
    _railPollingNotifier = null;
    _railPollingActive = null;
    if (notifier != null && notifier.mounted) {
      notifier.removeDesktopPollingConsumer(_railPollingConsumerId);
    }
  }

  void _scheduleRoundAdvance(
    List<EventRailRoundMetadata> roundCatalog, {
    required DateTime now,
  }) {
    _roundAdvanceController.update(roundCatalog, now: now);
  }

  /// The args the games list goes by right now ([_eventRailArgsFor]).
  BoardTabGameArgs? _readRailArgs() => _eventRailArgsFor(
    ref.read(boardTabGameArgsByTabIdProvider)[widget.tabId],
    ref.read(_eventRailSectionProvider(widget.tabId)),
  );

  /// Shows another section's games and standings, or with null the list the
  /// open game came with. The board does not change.
  void _pickSection(_EventRailSection? section) {
    _scheduleSearchPage(null, null);
    setState(() {
      _pickedSection = true;
      _highlightedGameId = null;
      _rangeAnchorGameId = null;
      _highlightedGameIds = const <String>{};
      _lastScrollSignature = null;
      _userScrolledSelectionKey = null;
      _emptySectionRounds.clear();
      // Its own list is out of sight, so the board does not move on by itself
      // when the reader comes back to it.
      _watchedGame = watchedGameAfterHiding(_watchedGame);
    });
    ref.read(_eventRailSectionProvider(widget.tabId).notifier).state = section;
    if (_scrollController.hasClients) _scrollController.jumpTo(0);
  }

  /// The choice between the event's sections, or null when there is none.
  /// [args] are the open game's own.
  _SectionChoice? _sectionChoice(
    BoardTabGameArgs? args,
    _EventRailSection? section, {
    required bool onScreen,
  }) {
    final ownTourId = _eventRailOwnTourId(args);
    if (args == null || ownTourId.isEmpty) return null;
    final provider = boardEventSectionsProvider(ownTourId);
    if (!onScreen && !ref.exists(provider)) return null;
    final read = ref.watch(provider).valueOrNull;
    if (read != null) _lastSections = read;
    final sections = read ?? _lastSections;
    if (sections == null ||
        sections.tours.length < 2 ||
        !sections.contains(ownTourId)) {
      return null;
    }
    final combined = _eventRailIsCombined(args);
    final shown =
        section?.tourId ??
        (combined ? combinedTournamentCategoryId : ownTourId);
    final labels = tournamentCategoryLabels(
      sections.tours,
      eventName: sections.eventName,
    );
    return _SectionChoice(
      sections: sections,
      labels: labels,
      shown: shown,
      canCombine: combined,
      onOpen: () {
        if (sections.shouldLookAgain(DateTime.now())) ref.invalidate(provider);
      },
      onPick: (tourId) {
        if (tourId == shown) return;
        final own = combined ? combinedTournamentCategoryId : ownTourId;
        final tour =
            sections.tours
                .where((model) => model.tour.id == tourId)
                .firstOrNull
                ?.tour;
        _pickSection(
          tourId == own || tour == null
              ? null
              : (tourId: tourId, title: tour.name, ownTourId: ownTourId),
        );
      },
    );
  }

  /// The round of a picked section to open first: the live one, else the
  /// newest that has started and has games. Before the start, round 1.
  _EventRoundGroup? _firstSectionRound(
    List<_EventRoundGroup> groups,
    EventRailGamesState? state,
  ) {
    for (final group in groups) {
      if (group.games.isEmpty &&
          state?.roundLoad(group.catalogRoundIds) == EventRailRoundLoad.empty) {
        _emptySectionRounds.add(group.id);
      }
    }
    final started = [
      for (final group in groups)
        if (group.status != RoundStatus.upcoming &&
            !(group.games.isEmpty && _emptySectionRounds.contains(group.id)))
          group,
    ];
    return started
            .where((group) => group.status == RoundStatus.live)
            .firstOrNull ??
        started.firstOrNull ??
        groups.lastOrNull;
  }

  void _onScroll() {
    if (!mounted || !_scrollController.hasClients) return;
    final position = _scrollController.position;
    final nearBottom =
        position.maxScrollExtent <= 0 ||
        position.pixels >=
            position.maxScrollExtent - _databaseScrollPrefetchExtent;
    if (!nearBottom) return;
    unawaited(_maybeLoadMoreDatabaseGames());
    unawaited(_maybeLoadMoreContinuedGames());
    // Revealing rows we already hold is a pure render concern, so it must not
    // sit behind the streaming/foreground gates that guard network fetches.
    _maybeGrowEventRailWindow();
    if (_search.isEmpty) unawaited(_maybeLoadMoreEventRailGames());
  }

  void _maybeGrowEventRailWindow() {
    if (!mounted || !_scrollController.hasClients) return;
    if (_eventRailVisibleLimit >= _eventRailWindowTotal) return;
    final position = _scrollController.position;
    final nearBottom =
        position.maxScrollExtent <= 0 ||
        position.pixels >=
            position.maxScrollExtent - _databaseScrollPrefetchExtent;
    if (!nearBottom) return;
    _growEventRailWindow();
  }

  Future<void> _maybeLoadMoreEventRailGames({bool force = false}) async {
    if (!mounted) return;
    final activeTabId = widget.tabId;
    if (!ref.read(boardTabShowsPanelsProvider(activeTabId)) ||
        !ref.read(shouldStreamProvider) ||
        !_appLifecycleAllowsStreaming) {
      return;
    }
    final activeArgs = _readRailArgs();
    final eventKey = activeArgs?.eventGamesKey;
    if (activeArgs == null || eventKey == null) return;

    final rail = _resolveGameRail(
      activeArgs,
      ref.read(tournamentGamesProvider),
      holdEvent: _pickedSection,
    );
    final selectedTab = _normalizeRailTab(
      ref.read(_gameRailTabProvider(activeTabId)),
      rail,
    );
    if (rail.resolve(selectedTab)?.kind != _GameListKind.event) return;

    if (!force) {
      if (!_scrollController.hasClients) return;
      final position = _scrollController.position;
      final nearBottom =
          position.maxScrollExtent <= 0 ||
          position.pixels >=
              position.maxScrollExtent - _databaseScrollPrefetchExtent;
      if (!nearBottom) return;
    }

    final provider = eventRailGamesProvider(
      EventRailGamesProviderKey(ownerId: activeTabId, eventKey: eventKey),
    );
    // After an error the safety refresh tries again, not every scroll.
    if (!force && ref.read(provider).valueOrNull?.loadMoreError != null) return;
    await ref.read(provider.notifier).loadMore();
  }

  void _scheduleEventRailForeground(
    EventRailGamesProviderKey providerKey,
    BoardTabEventGamesKey selection,
    bool isForeground,
  ) {
    if (_scheduledEventRailProviderKey == providerKey &&
        _scheduledEventRailSelection == selection &&
        _scheduledEventRailForeground == isForeground) {
      return;
    }
    _scheduledEventRailProviderKey = providerKey;
    _scheduledEventRailSelection = selection;
    _scheduledEventRailForeground = isForeground;
    final generation = ++_eventRailScheduleGeneration;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted ||
          generation != _eventRailScheduleGeneration ||
          _scheduledEventRailProviderKey != providerKey ||
          _scheduledEventRailSelection != selection ||
          _scheduledEventRailForeground != isForeground) {
        return;
      }
      final currentSelection = _readRailArgs()?.eventGamesKey;
      if (currentSelection == null || currentSelection != selection) return;
      final notifier = ref.read(eventRailGamesProvider(providerKey).notifier);
      notifier.setForeground(isForeground);
      notifier.updateSelection(selection);
    });
  }

  void _clearScheduledEventRail() {
    if (_scheduledEventRailProviderKey == null &&
        _scheduledEventRailSelection == null &&
        _scheduledEventRailForeground == null) {
      return;
    }
    _eventRailScheduleGeneration++;
    _scheduledEventRailProviderKey = null;
    _scheduledEventRailSelection = null;
    _scheduledEventRailForeground = null;
  }

  /// Rows the rail is willing to build right now — a prefix of the ordered
  /// games that grows as the user scrolls, never a page the user has to click
  /// through. Every round above the limit is still reachable by scrolling, and
  /// the window always stretches far enough to contain the selected game and
  /// every open round to its last board: the closed rounds above it count too,
  /// and a wheel at the end of the list moves nothing that would ask for more.
  /// The list itself builds and subscribes only the rows in view.
  _EventRailWindow _eventRailWindowFor({
    required String scope,
    required List<TournamentGameSummary> games,
    required String? selectedGameId,
    required List<_EventRoundGroup> groups,
    required Set<String> openRoundIds,
  }) {
    final normalizedSelectedId = selectedGameId?.trim();
    if (_eventRailPageScope != scope) {
      // New event (or new rail scope): start small again.
      _eventRailPageScope = scope;
      _eventRailPageSelectionId = normalizedSelectedId;
      _eventRailVisibleLimit = _eventRailRenderPageSize;
    } else if (_eventRailPageSelectionId != normalizedSelectedId) {
      _eventRailPageSelectionId = normalizedSelectedId;
    }

    // Never hide the selected row behind the limit, however deep it sits.
    if (normalizedSelectedId != null && normalizedSelectedId.isNotEmpty) {
      final selectedIndex = games.indexWhere(
        (game) => game.id == normalizedSelectedId,
      );
      if (selectedIndex >= _eventRailVisibleLimit) {
        _eventRailVisibleLimit =
            ((selectedIndex + 1) / _eventRailRenderPageSize).ceil() *
            _eventRailRenderPageSize;
      }
    }
    var above = 0;
    for (final group in groups) {
      final count = group.games.length;
      if (count > 0 && openRoundIds.contains(group.id)) {
        final needed = above + count;
        if (needed > _eventRailVisibleLimit) {
          _eventRailVisibleLimit =
              (needed / _eventRailRenderPageSize).ceil() *
              _eventRailRenderPageSize;
        }
      }
      above += count;
    }

    final limit =
        _eventRailVisibleLimit
            .clamp(
              _eventRailRenderPageSize,
              math.max(_eventRailRenderPageSize, games.length),
            )
            .toInt();
    _eventRailWindowTotal = games.length;
    final end = math.min(games.length, limit);
    return _EventRailWindow(
      games: games.sublist(0, end),
      hasMoreRows: end < games.length,
    );
  }

  /// Reveals the next slice of already-loaded rows. Paired with
  /// [_maybeLoadMoreEventRailGames], which fetches further rows from the
  /// backend, so one scroll gesture both reveals and fetches.
  void _growEventRailWindow() {
    if (!mounted) return;
    setState(() {
      _eventRailVisibleLimit = math.min(
        _eventRailVisibleLimit + _eventRailRenderPageSize,
        math.max(_eventRailRenderPageSize, _eventRailWindowTotal),
      );
    });
  }

  GlobalKey _rowKeyFor(String id) {
    return _rowKeys.putIfAbsent(
      id,
      () => GlobalKey(debugLabel: 'event-games-row-$id'),
    );
  }

  void _pruneRowKeys(Iterable<TournamentGameSummary> games) {
    final liveIds = games.map((game) => game.id).toSet();
    _rowKeys.removeWhere((id, _) => !liveIds.contains(id));
  }

  void _highlightGame(TournamentGameSummary game) {
    _railFocusNode.requestFocus();
    if (_highlightedGameId == game.id && _highlightedGameIds.isEmpty) return;
    setState(() {
      _highlightedGameId = game.id;
      _rangeAnchorGameId = game.id;
      _highlightedGameIds = const <String>{};
    });
  }

  void _highlightGameRange(
    List<TournamentGameSummary> orderedGames,
    TournamentGameSummary target, {
    String? fallbackAnchorGameId,
  }) {
    _railFocusNode.requestFocus();
    final anchorId =
        _rangeAnchorGameId ??
        _highlightedGameId ??
        fallbackAnchorGameId ??
        target.id;
    final nextIds =
        eventRailRangeSelectionIds(
          orderedGames: orderedGames,
          anchorGameId: anchorId,
          targetGameId: target.id,
        ).toSet();
    setState(() {
      _rangeAnchorGameId = anchorId;
      _highlightedGameId = target.id;
      _highlightedGameIds = nextIds;
    });
  }

  bool _moveHighlightedGame(
    List<TournamentGameSummary> orderedGames, {
    required int delta,
    String? fallbackSelectedGameId,
  }) {
    if (orderedGames.isEmpty || delta == 0) return false;

    final activeId = _highlightedGameId ?? fallbackSelectedGameId;
    final currentIdx =
        activeId == null
            ? -1
            : orderedGames.indexWhere((game) => game.id == activeId);
    final anchor =
        currentIdx >= 0 ? currentIdx : (delta > 0 ? -1 : orderedGames.length);
    final nextIdx = (anchor + delta).clamp(0, orderedGames.length - 1);
    final nextGame = orderedGames[nextIdx];
    if (nextGame.id == _highlightedGameId && _highlightedGameIds.isEmpty) {
      return true;
    }
    setState(() {
      _highlightedGameId = nextGame.id;
      _rangeAnchorGameId = nextGame.id;
      _highlightedGameIds = const <String>{};
    });
    return true;
  }

  void _queueEventHighlightMove(
    List<TournamentGameSummary> visibleOrderedGames, {
    required int delta,
    required String? fallbackSelectedGameId,
    required BoardTabGameArgs? activeArgs,
  }) {
    final previous = _highlightNavigationTail;
    _highlightNavigationTail = () async {
      try {
        await previous;
      } catch (_) {
        // A failed hydration must not poison later keyboard navigation.
      }
      if (!mounted) return;
      final activeTabId = ref.read(desktopTabsProvider).activeId;
      final eventKey = activeArgs?.eventGamesKey;
      if (activeTabId == null || eventKey == null) {
        _moveHighlightedGame(
          visibleOrderedGames,
          delta: delta,
          fallbackSelectedGameId: fallbackSelectedGameId,
        );
        return;
      }

      final provider = eventRailGamesProvider(
        EventRailGamesProviderKey(ownerId: activeTabId, eventKey: eventKey),
      );
      final snapshot = ref.read(provider).valueOrNull;
      final available = snapshot?.games ?? visibleOrderedGames;
      final activeId = _highlightedGameId ?? fallbackSelectedGameId;
      final selectedIndex =
          activeId == null
              ? -1
              : available.indexWhere((game) => game.id == activeId);
      final selected = selectedIndex < 0 ? null : available[selectedIndex];
      if (selected == null) {
        _moveHighlightedGame(
          visibleOrderedGames,
          delta: delta,
          fallbackSelectedGameId: fallbackSelectedGameId,
        );
        return;
      }

      final notifier = ref.read(provider.notifier);
      notifier.updateSelection(
        eventKey.copyWith(
          selectedGameId: selected.id,
          selectedRoundId: selected.roundId,
          selectedBoardNumber: selected.boardNumber,
        ),
      );
      if (!await notifier.ensureNavigationAdjacency(delta) || !mounted) return;

      final refreshed = ref.read(provider).valueOrNull?.games ?? available;
      final visibleRoundKeys = visibleOrderedGames.map(_roundKey).toSet();
      final refreshedVisible = _buildRoundGroups(
            refreshed,
            groupByRound: true,
            knockoutEvent: _lastMatchPlayKnockout,
          )
          .where((group) => visibleRoundKeys.contains(group.id))
          .expand((group) => group.games)
          .toList(growable: false);
      _moveHighlightedGame(
        refreshedVisible.isEmpty ? visibleOrderedGames : refreshedVisible,
        delta: delta,
        fallbackSelectedGameId: fallbackSelectedGameId,
      );
    }();
  }

  KeyEventResult _handleRailKeyEvent(
    KeyEvent event,
    List<TournamentGameSummary> orderedGames, {
    required _GameListKind kind,
    required Map<String, LiveGamesBatchKey> liveBatchKeyByGameId,
    required List<TournamentGameSummary> eventGames,
    required String tournamentTitle,
    required String? selectedGameId,
    required BoardTabGameArgs? activeArgs,
  }) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    final copyModifierPressed =
        (HardwareKeyboard.instance.isControlPressed ||
            HardwareKeyboard.instance.isMetaPressed) &&
        !HardwareKeyboard.instance.isAltPressed;
    if (copyModifierPressed && event.logicalKey == LogicalKeyboardKey.keyC) {
      if (event is KeyDownEvent) {
        unawaited(
          _copyHighlightedGamesAsPgn(
            orderedGames,
            selectedGameId: selectedGameId,
            activeArgs: activeArgs,
          ),
        );
      }
      return KeyEventResult.handled;
    }

    if (HardwareKeyboard.instance.isControlPressed ||
        HardwareKeyboard.instance.isMetaPressed ||
        HardwareKeyboard.instance.isAltPressed) {
      return KeyEventResult.ignored;
    }

    if (event.logicalKey == LogicalKeyboardKey.arrowDown) {
      if (kind == _GameListKind.event && activeArgs?.eventGamesKey != null) {
        _queueEventHighlightMove(
          orderedGames,
          delta: 1,
          fallbackSelectedGameId: selectedGameId,
          activeArgs: activeArgs,
        );
        return KeyEventResult.handled;
      }
      return _moveHighlightedGame(
            orderedGames,
            delta: 1,
            fallbackSelectedGameId: selectedGameId,
          )
          ? KeyEventResult.handled
          : KeyEventResult.ignored;
    }
    if (event.logicalKey == LogicalKeyboardKey.arrowUp) {
      if (kind == _GameListKind.event && activeArgs?.eventGamesKey != null) {
        _queueEventHighlightMove(
          orderedGames,
          delta: -1,
          fallbackSelectedGameId: selectedGameId,
          activeArgs: activeArgs,
        );
        return KeyEventResult.handled;
      }
      return _moveHighlightedGame(
            orderedGames,
            delta: -1,
            fallbackSelectedGameId: selectedGameId,
          )
          ? KeyEventResult.handled
          : KeyEventResult.ignored;
    }
    if (event.logicalKey == LogicalKeyboardKey.enter ||
        event.logicalKey == LogicalKeyboardKey.numpadEnter) {
      if (orderedGames.isEmpty) return KeyEventResult.ignored;
      final activeId = _highlightedGameId ?? selectedGameId;
      final index =
          activeId == null
              ? 0
              : orderedGames.indexWhere((game) => game.id == activeId);
      final game = orderedGames[index < 0 ? 0 : index];
      final openGame = _eventSummaryWithCurrentLiveUpdate(
        ref,
        game,
        liveBatchKeyByGameId[game.id],
      );
      if (_highlightedGameId != game.id) {
        setState(() => _highlightedGameId = game.id);
      }
      unawaited(
        _openEventGame(
          ref: ref,
          context: context,
          container: ProviderScope.containerOf(context, listen: false),
          kind: kind,
          game: openGame,
          eventGames: eventGames,
          tournamentTitle: tournamentTitle,
          activeArgs: activeArgs,
        ),
      );
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  Future<void> _copyHighlightedGamesAsPgn(
    List<TournamentGameSummary> orderedGames, {
    required String? selectedGameId,
    required BoardTabGameArgs? activeArgs,
  }) async {
    final games = eventRailGamesForCopy(
      orderedGames: orderedGames,
      selectedIds: _highlightedGameIds,
      highlightedGameId: _highlightedGameId,
      selectedGameId: selectedGameId,
    );
    await _copyEventGameSummariesAsPgn(
      context: context,
      ref: ref,
      games: games,
      activeArgs: activeArgs,
    );
  }

  /// Source and event rails have a deliberately local keyboard/multiselect
  /// cursor. Keep that cursor while the user moves through rows in the rail,
  /// but drop it when the board's own Cmd/Ctrl navigation changes the canonical
  /// selection. Otherwise the stale local cursor keeps overriding the game now
  /// shown on the board.
  void _synchronizeHighlight({
    required String? canonicalSelectionId,
    required List<TournamentGameSummary> games,
  }) {
    final canonicalId = canonicalSelectionId?.trim();
    final normalizedCanonicalId =
        canonicalId == null || canonicalId.isEmpty ? null : canonicalId;
    final previousCanonicalId = _lastCanonicalSelectionId;
    _lastCanonicalSelectionId = normalizedCanonicalId;

    final highlightedId = _highlightedGameId;
    if (highlightedId == null ||
        normalizedCanonicalId == null ||
        previousCanonicalId == normalizedCanonicalId ||
        highlightedId == normalizedCanonicalId ||
        !games.any((game) => game.id == normalizedCanonicalId)) {
      return;
    }

    final sync = (staleId: highlightedId, canonicalId: normalizedCanonicalId);
    _pendingHighlightSync = sync;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _pendingHighlightSync != sync) return;
      _pendingHighlightSync = null;
      // Do not overwrite a new row selection the user made while this frame
      // was settling.
      if (_highlightedGameId != sync.staleId) return;
      setState(() {
        _highlightedGameId = null;
        _rangeAnchorGameId = null;
        _highlightedGameIds = const <String>{};
      });
    });
  }

  void _clearHighlightTracking() {
    _lastCanonicalSelectionId = null;
    _pendingHighlightSync = null;
  }

  void _scheduleSelectedScroll({
    required String? selectedGameId,
    required String selectionKey,
    required String signature,
    required double? estimatedOffset,
  }) {
    if (selectedGameId == null || selectedGameId.isEmpty) return;
    if (estimatedOffset == null) return;
    if (_userScrolledSelectionKey == selectionKey) return;
    if (_lastScrollSignature == signature) return;
    _lastScrollSelectionKey = selectionKey;
    _lastScrollSignature = signature;

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _userScrolledSelectionKey == selectionKey) return;
      final rowContext = _rowKeys[selectedGameId]?.currentContext;
      if (rowContext != null) {
        _ensureEventRowVisible(rowContext);
        return;
      }
      if (!_scrollController.hasClients) {
        _lastScrollSignature = null;
        return;
      }
      final position = _scrollController.position;
      final target =
          (estimatedOffset - position.viewportDimension * 0.34)
              .clamp(position.minScrollExtent, position.maxScrollExtent)
              .toDouble();
      _scrollController
          .animateTo(
            target,
            duration: const Duration(milliseconds: 140),
            curve: Curves.easeOutCubic,
          )
          .whenComplete(() {
            if (!mounted || _userScrolledSelectionKey == selectionKey) return;
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (!mounted || _userScrolledSelectionKey == selectionKey) return;
              final mountedRow = _rowKeys[selectedGameId]?.currentContext;
              if (mountedRow != null) _ensureEventRowVisible(mountedRow);
            });
          });
    });
  }

  void _ensureEventRowVisible(BuildContext rowContext) {
    Scrollable.ensureVisible(
      rowContext,
      alignment: 0.34,
      duration: const Duration(milliseconds: 140),
      curve: Curves.easeOutCubic,
      alignmentPolicy: ScrollPositionAlignmentPolicy.explicit,
    );
  }

  double? _estimatedEventRowOffset({
    required List<_EventRoundGroup> roundGroups,
    required Map<String, bool> expandedByGroup,
    required bool Function(_EventRoundGroup group, _EventRoundSegment segment)
    isMatchupExpanded,
    required String? selectedGameId,
    required bool liveFirst,
    required bool isEventRail,
  }) {
    if (selectedGameId == null || selectedGameId.isEmpty) return null;
    // Matches ListView.builder top padding and item heights in
    // _buildRoundGroupsList, including collapsed rounds and collapsed matchup
    // headers above the selected row.
    var offset = 6.0;
    for (final group in roundGroups) {
      offset += 44.0;
      if (expandedByGroup[group.id] == true) {
        if (isEventRail && group.games.isEmpty) {
          offset += 40.0;
        }
        for (final segment in group.displaySegments) {
          if (segment.title != null) offset += 27.0;
          if (!isMatchupExpanded(group, segment)) continue;
          offset += 5.0;
          final segmentGames = _segmentGamesForDisplay(
            segment,
            liveFirst: liveFirst,
            eventRound: isEventRail,
          );
          for (final game in segmentGames) {
            if (game.id == selectedGameId) return offset;
            offset += 57.0;
          }
        }
      }
      offset += 5.0;
    }
    return null;
  }

  void _ensureSelectedMatchupExpanded({
    required String scope,
    required String? selectedGameId,
    required List<_EventRoundGroup> roundGroups,
    required EventRailSmartMatchupExpansionState state,
    required Map<String, bool> defaultExpandedByMatchupId,
  }) {
    final selected = selectedGameId?.trim();
    if (selected == null || selected.isEmpty) return;
    String? targetMatchupId;
    for (final group in roundGroups) {
      for (final segment in group.displaySegments) {
        if (segment.title == null) continue;
        if (segment.games.any((game) => game.id == selected)) {
          targetMatchupId = _eventRailMatchupId(group, segment);
          break;
        }
      }
      if (targetMatchupId != null) break;
    }
    if (targetMatchupId == null) return;
    final selectionKey = '$scope|$selected';
    if (_lastAutoExpandedMatchupSelectionKey == selectionKey) return;
    _lastAutoExpandedMatchupSelectionKey = selectionKey;
    final expanded = eventRailResolveMatchupExpanded(
      state: state,
      matchupId: targetMatchupId,
      defaultExpanded: defaultExpandedByMatchupId[targetMatchupId] ?? true,
    );
    if (expanded) return;
    final matchupToOpen = targetMatchupId;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final notifier = ref.read(
        _eventRailMatchupExpansionProvider(scope).notifier,
      );
      final current = notifier.state;
      notifier.state = (
        collapseAllOverride: current.collapseAllOverride,
        manualOverrides: Map<String, bool>.unmodifiable({
          ...current.manualOverrides,
          matchupToOpen: true,
        }),
      );
      _lastScrollSignature = null;
    });
  }

  void _scheduleDatabaseSelectedScroll({
    required List<TournamentGameSummary> orderedGames,
    required String? selectedGameId,
    required String signature,
  }) {
    if (selectedGameId == null || selectedGameId.isEmpty) return;
    if (_lastScrollSignature == signature) return;
    _lastScrollSignature = signature;
    final selectedIndex = orderedGames.indexWhere(
      (game) => game.id == selectedGameId,
    );
    if (selectedIndex < 0) return;

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scrollController.hasClients) return;
      final position = _scrollController.position;
      final target =
          (selectedIndex * _databaseGameRowExtent -
                  position.viewportDimension * 0.34)
              .clamp(position.minScrollExtent, position.maxScrollExtent)
              .toDouble();
      _scrollController.animateTo(
        target,
        duration: const Duration(milliseconds: 140),
        curve: Curves.easeOutCubic,
      );
    });
  }

  Future<void> _maybeLoadMoreDatabaseGames({bool force = false}) async {
    if (!mounted) return;
    final activeTabId = widget.tabId;
    if (_loadingDatabaseTabId == activeTabId) return;
    if (!force && _databaseLoadErrorTabId == activeTabId) return;

    final activeArgs = ref.read(boardTabGameArgsByTabIdProvider)[activeTabId];
    final pagination = activeArgs?.databaseGamesPagination;
    if (activeArgs == null || pagination == null || !pagination.hasMore) {
      return;
    }

    final rail = _resolveGameRail(
      activeArgs,
      ref.read(tournamentGamesProvider),
    );
    final selectedTab = _normalizeRailTab(
      ref.read(_gameRailTabProvider(activeTabId)),
      rail,
    );
    if (rail.resolve(selectedTab)?.kind != _GameListKind.database) return;

    if (!force) {
      if (!_scrollController.hasClients) return;
      final position = _scrollController.position;
      final nearBottom =
          position.maxScrollExtent <= 0 ||
          position.pixels >=
              position.maxScrollExtent - _databaseScrollPrefetchExtent;
      if (!nearBottom) return;
    }

    setState(() {
      _loadingDatabaseTabId = activeTabId;
      _databaseLoadErrorTabId = null;
      _databaseLoadError = null;
    });

    try {
      var current = pagination;
      if (current.firstPageIsSavedCopy) {
        final checked = await _checkSavedDatabaseFirstPage(
          activeTabId,
          current,
        );
        if (!mounted) return;
        if (checked == null || !checked.hasMore) {
          setState(() {
            if (_loadingDatabaseTabId == activeTabId) {
              _loadingDatabaseTabId = null;
            }
          });
          return;
        }
        current = checked;
      }
      final pageQuery = gamebasePositionGamesQueryWithPage(
        current.query,
        current.nextPageNumber,
      );
      final page = await fetchDesktopPositionGamesPage(
        ref,
        pageQuery,
        exactFenSearch: current.exactFenSearch,
        resolvedApi: current.resolvedApi,
        notOlderThan: current.firstPageAskedAt,
      );
      if (!mounted) return;

      final latestArgs = ref.read(boardTabGameArgsByTabIdProvider)[activeTabId];
      final latestPagination = latestArgs?.databaseGamesPagination;
      if (latestArgs == null || latestPagination == null) {
        setState(() {
          if (_loadingDatabaseTabId == activeTabId) {
            _loadingDatabaseTabId = null;
          }
        });
        return;
      }

      final fallbackFen =
          (latestArgs.initialFen ?? latestArgs.fenSeed ?? pageQuery.fen).trim();
      final merged = List<TournamentGameSummary>.of(latestArgs.databaseGames);
      final existingIds = <String>{
        for (final game in merged)
          if (game.id.trim().isNotEmpty) game.id.trim(),
      };
      var added = 0;
      for (final row in page.response.data) {
        final summary = gamebasePositionGameSummaryFromRow(
          row,
          fallbackFen: fallbackFen,
        );
        if (summary.id.trim().isEmpty) continue;
        if (!existingIds.add(summary.id.trim())) continue;
        merged.add(summary);
        added += 1;
      }

      final updatedPagination = latestPagination.copyWith(
        nextPageNumber: pageQuery.pageNumber + 1,
        hasMore: page.response.metadata.hasMore && added > 0,
        resolvedApi: page.resolvedApi ?? latestPagination.resolvedApi,
        totalCount:
            page.response.metadata.totalCount ?? latestPagination.totalCount,
      );

      ref.read(boardTabGameArgsByTabIdProvider.notifier).update((argsByTab) {
        final latest = argsByTab[activeTabId];
        if (latest == null) return argsByTab;
        return <String, BoardTabGameArgs>{
          ...argsByTab,
          activeTabId: latest.copyWith(
            databaseGames: merged,
            databaseGamesPagination: updatedPagination,
          ),
        };
      });

      if (!mounted) return;
      setState(() {
        if (_loadingDatabaseTabId == activeTabId) _loadingDatabaseTabId = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        if (_loadingDatabaseTabId == activeTabId) _loadingDatabaseTabId = null;
        _databaseLoadErrorTabId = activeTabId;
        _databaseLoadError = e.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  /// The tab opened on a saved page 0 still being checked
  /// ([BoardTabDatabaseGamesPagination.firstPageIsSavedCopy]): asks for page 0
  /// again, the way the games table checks it, and lists that answer in
  /// place of the copy, so the next page is stacked on offsets that match.
  /// Returns the pagination now in the tab, or null when the tab is gone.
  Future<BoardTabDatabaseGamesPagination?> _checkSavedDatabaseFirstPage(
    String activeTabId,
    BoardTabDatabaseGamesPagination pagination,
  ) async {
    final firstQuery = gamebasePositionGamesQueryWithPage(pagination.query, 0);
    final first = await fetchDesktopPositionGamesPage(
      ref,
      firstQuery,
      exactFenSearch: pagination.exactFenSearch,
    );
    if (!mounted) return null;
    final latestArgs = ref.read(boardTabGameArgsByTabIdProvider)[activeTabId];
    final latestPagination = latestArgs?.databaseGamesPagination;
    if (latestArgs == null || latestPagination == null) return null;
    final fallbackFen =
        (latestArgs.initialFen ?? latestArgs.fenSeed ?? firstQuery.fen).trim();
    final games = <TournamentGameSummary>[];
    final ids = <String>{};
    for (final row in first.response.data) {
      final summary = gamebasePositionGameSummaryFromRow(
        row,
        fallbackFen: fallbackFen,
      );
      if (summary.id.trim().isEmpty || !ids.add(summary.id.trim())) continue;
      games.add(summary);
    }
    final checked = latestPagination.copyWith(
      nextPageNumber: 1,
      hasMore: first.response.metadata.hasMore && games.isNotEmpty,
      resolvedApi: first.resolvedApi,
      totalCount:
          first.response.metadata.totalCount ?? latestPagination.totalCount,
      firstPageAskedAt: ref
          .read(explorerGamesCacheProvider)
          .fetchedAtOf(first.response),
      firstPageIsSavedCopy: false,
    );
    ref.read(boardTabGameArgsByTabIdProvider.notifier).update((argsByTab) {
      final latest = argsByTab[activeTabId];
      if (latest == null) return argsByTab;
      return <String, BoardTabGameArgs>{
        ...argsByTab,
        activeTabId: latest.copyWith(
          // An empty answer leaves the games already listed (the open game
          // among them) rather than blanking the rail; nothing is stacked.
          databaseGames: games.isEmpty ? latest.databaseGames : games,
          databaseGamesPagination: checked,
        ),
      };
    });
    return checked;
  }

  Future<void> _maybeLoadMoreContinuedGames({bool force = false}) async {
    if (!mounted) return;
    final activeTabId = widget.tabId;

    final activeArgs = _readRailArgs();
    if (activeArgs == null) return;

    final rail = _resolveGameRail(
      activeArgs,
      ref.read(tournamentGamesProvider),
      holdEvent: _pickedSection,
    );
    final selectedTab = _normalizeRailTab(
      ref.read(_gameRailTabProvider(activeTabId)),
      rail,
    );
    final resolved = rail.resolve(selectedTab);
    if (resolved == null) return;

    final continuation = _continuationForKind(activeArgs, resolved.kind);
    if (continuation == null) return;
    if (continuation.kind == BoardTabGamesContinuationKind.localPgn) return;
    final loadKey = _continuationKey(activeTabId, continuation);
    if (_loadingContinuationKey == loadKey) return;
    if (!force && _continuationLoadErrorKey == loadKey) return;

    if (!force) {
      if (!_scrollController.hasClients) return;
      final position = _scrollController.position;
      final nearBottom =
          position.maxScrollExtent <= 0 ||
          position.pixels >=
              position.maxScrollExtent - _databaseScrollPrefetchExtent;
      if (!nearBottom) return;
    }

    setState(() {
      _loadingContinuationKey = loadKey;
      _continuationLoadErrorKey = null;
      _continuationLoadError = null;
    });

    try {
      final selectedGameId = _selectedGameIdForArgs(activeArgs);
      final fallbackGames = _fallbackGamesForKind(activeArgs, resolved.kind);
      final providerGames = _readContinuationProviderGames(
        ref.read,
        continuation,
      );
      final visibleLimit = _continuationVisibleLimit(
        loadKey,
        fallbackCount: fallbackGames.length,
      );
      final hasHiddenLoadedGames = _hasHiddenContinuationProviderGames(
        providerGames: providerGames,
        selectedGameId: selectedGameId,
        visibleLimit: visibleLimit,
      );
      final hasHiddenTrailingGames =
          _hasHiddenTrailingContinuationProviderGames(
            providerGames: providerGames,
            selectedGameId: selectedGameId,
            visibleLimit: visibleLimit,
          );

      if (hasHiddenTrailingGames) {
        setState(() {
          _continuationVisibleLimits[loadKey] =
              visibleLimit + _continuationVisiblePageSize;
          if (_loadingContinuationKey == loadKey) {
            _loadingContinuationKey = null;
          }
        });
        return;
      }

      if (!_canLoadMoreContinuation(
        ref.read,
        continuation,
        allowErrorRetry: force,
      )) {
        setState(() {
          if (hasHiddenLoadedGames) {
            _continuationVisibleLimits[loadKey] =
                visibleLimit + _continuationVisiblePageSize;
          }
          if (_loadingContinuationKey == loadKey) {
            _loadingContinuationKey = null;
          }
        });
        return;
      }

      await _loadMoreContinuation(ref, continuation, allowErrorRetry: force);
      if (!mounted) return;
      setState(() {
        _continuationVisibleLimits[loadKey] =
            visibleLimit + _continuationVisiblePageSize;
        if (_loadingContinuationKey == loadKey) _loadingContinuationKey = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        if (_loadingContinuationKey == loadKey) _loadingContinuationKey = null;
        _continuationLoadErrorKey = loadKey;
        _continuationLoadError = e.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  _ContinuationSnapshot? _watchContinuationSnapshot(
    BoardTabGamesContinuation? continuation, {
    required List<TournamentGameSummary> fallbackGames,
    required String? selectedGameId,
  }) {
    if (continuation == null) return null;
    final continuationKey = _continuationKey(widget.tabId, continuation);
    final visibleLimit = _continuationVisibleLimit(
      continuationKey,
      fallbackCount: fallbackGames.length,
    );
    _ContinuationSnapshot snapshot({
      required List<TournamentGameSummary> providerGames,
      required bool isLoading,
      required bool providerHasMore,
      int? totalCount,
      String? error,
    }) {
      final games = _windowContinuationGames(
        fallbackGames: fallbackGames,
        providerGames: providerGames,
        selectedGameId: selectedGameId,
        visibleLimit: visibleLimit,
      );
      final hasHiddenLoadedGames = _hasHiddenContinuationProviderGames(
        providerGames: providerGames,
        selectedGameId: selectedGameId,
        visibleLimit: visibleLimit,
      );
      return _ContinuationSnapshot(
        games: games,
        isLoading: isLoading,
        hasMore: providerHasMore || hasHiddenLoadedGames,
        totalCount: totalCount,
        error: error,
      );
    }

    switch (continuation.kind) {
      case BoardTabGamesContinuationKind.smartGames:
        final argument = continuation.argument;
        if (argument is! PremiumGamesType) return null;

        final async = ref.watch(premiumGamesProvider(argument));
        final state = async.valueOrNull;
        return snapshot(
          providerGames: _summariesFromGameModels(
            orderedDesktopSmartGames(
              state?.games ?? const <GamesTourModel>[],
              type: argument,
            ),
          ),
          isLoading: async.isLoading || (state?.isLoadingMore ?? false),
          providerHasMore: state?.hasMore ?? false,
          error: async.hasError ? async.error.toString() : null,
        );
      case BoardTabGamesContinuationKind.favorites:
        final state = ref.watch(favoritesCombinedGamesProvider);
        return snapshot(
          providerGames: _summariesFromGameModels(state.filteredGames),
          isLoading: state.isLoading,
          providerHasMore: state.hasMore,
          error: state.error,
        );
      case BoardTabGamesContinuationKind.countrymen:
        final state = ref.watch(
          countrymenGamesFor(continuation.argument as String?),
        );
        return snapshot(
          providerGames: _summariesFromGameModels(state.filteredGames),
          isLoading: state.isLoading,
          providerHasMore: state.hasMore,
          error: state.error,
        );
      case BoardTabGamesContinuationKind.playerProfile:
        final argument = continuation.argument;
        if (argument is! PlayerProfileKey) return null;
        final state = ref.watch(playerProfileGamesKeyProvider(argument));
        return snapshot(
          providerGames: _summariesFromGameModels(state.filteredGames),
          isLoading: state.isLoading || state.isLoadingMore,
          providerHasMore: state.hasMorePages,
          totalCount: state.totalCount,
          error: state.error,
        );
      case BoardTabGamesContinuationKind.twicDatabase:
        final state = ref.watch(gamebaseDatabaseGamesPaginatedProvider);
        return snapshot(
          providerGames: _summariesFromGameModels(state.games),
          isLoading: state.isLoading,
          providerHasMore: state.hasMore,
          totalCount: state.totalCount > 0 ? state.totalCount : null,
          error: state.error,
        );
      case BoardTabGamesContinuationKind.localPgn:
        final source = continuation.argument;
        if (source is! LocalBoardGamesSource) return null;
        final page = _localPage(source, selectedGameId);
        final value = ref.watch(
          localBoardGamesPageProvider((source: source, page: page)),
        );
        return _ContinuationSnapshot(
          games: value.valueOrNull ?? fallbackGames,
          isLoading: value.isLoading,
          hasMore: false,
          totalCount: source.totalCount,
          error:
              value.hasError
                  ? 'Could not load this page. Retry or reopen the database.'
                  : null,
        );
      case BoardTabGamesContinuationKind.reports:
        final key = continuation.argument;
        if (key is! ReportsQuery) return null;
        final state = ref.watch(reportsFeedProvider(key));
        return snapshot(
          providerGames: _summariesFromGameModels(sortReportGames(state.items)),
          isLoading: state.isLoading,
          providerHasMore: state.hasMore,
          error: state.error,
        );
    }
  }

  ({List<TournamentGameSummary>? games, bool isLoading})
  _watchFreshTournamentEventGames(BoardTabGameArgs? activeArgs, String tourId) {
    if (tourId.isEmpty) return (games: null, isLoading: false);

    final fresh = ref.watch(gamesTourProvider(tourId));
    final freshGames = fresh.valueOrNull;
    if (freshGames == null) {
      return (games: null, isLoading: fresh.isLoading);
    }

    return (
      games: _mergeFreshTournamentProviderGames(
        activeArgs?.eventGames ?? const <TournamentGameSummary>[],
        freshGames,
      ),
      isLoading: false,
    );
  }

  int _continuationVisibleLimit(
    String continuationKey, {
    required int fallbackCount,
  }) {
    final initial = math.max(fallbackCount, _continuationVisiblePageSize);
    final current = _continuationVisibleLimits[continuationKey];
    return current == null || current < initial ? initial : current;
  }

  /// Match-play focus-follow: when the board's game is finished and the next
  /// game of the same match gets its first move while the reader watches,
  /// open that game in this Board tab. The decision is
  /// [decideMatchPlayFocusFollow]; this only observes and acts on it.
  /// The time-control segments of an open match-play match in the rail
  /// (`lib/utils/match_time_control_segments.dart`), or an empty list.
  List<MatchTimeControlSegment> _railMatchTimeControlSegments(
    _EventRoundSegment segment,
  ) {
    final chronology = segment.matchPlayChronology;
    final anchors = segment.matchPlayAnchors;
    if (chronology == null || anchors == null) {
      return const <MatchTimeControlSegment>[];
    }
    return watchMatchPlayTimeControlSegments(
      ref,
      chronology: chronology,
      anchorIsWhiteById: anchors,
    );
  }

  /// Records this look at the open game and answers whether the reader watched
  /// it live to its end.
  bool _sawFocusedGameEnd({
    required String activeTabId,
    required String? focusedGameId,
    required bool watching,
    required List<TournamentGameSummary> eventGames,
    required BoardTabGameArgs? activeArgs,
  }) {
    if (_watchedGameTabId != activeTabId) {
      _watchedGameTabId = activeTabId;
      _watchedGame = null;
    }
    if (!watching) {
      _watchedGame = watchedGameAfterHiding(_watchedGame);
      return false;
    }
    final focusId = focusedGameId?.trim() ?? '';
    final row = eventGames.where((game) => game.id == focusId).firstOrNull;
    final current =
        row == null
            ? null
            : _eventSummaryWithCurrentLiveUpdate(
              ref,
              row,
              _railLatestLiveBatchKeys[row.id],
            );
    final source =
        activeArgs?.gameId == focusId ? activeArgs?.sourceGame : null;
    final rowMove = current?.lastMoveTime;
    final sourceMove = source?.lastMoveTime;
    _watchedGame = observeWatchedGame(
      previous: _watchedGame,
      gameId: focusId,
      isFinished:
          (current?.status.isFinished ?? false) ||
          (source?.gameStatus.isFinished ?? false),
      lastMoveTime:
          rowMove == null || (sourceMove?.isAfter(rowMove) ?? false)
              ? sourceMove
              : rowMove,
    );
    return _watchedGame?.sawEnd ?? false;
  }

  bool _followMatchPlayFocus({
    required List<_EventRoundGroup> groups,
    required String activeTabId,
    required String? focusedGameId,
    required bool watching,
    required bool sawFocusedGameEnd,
    required List<TournamentGameSummary> eventGames,
    required String tournamentTitle,
    required BoardTabGameArgs? activeArgs,
  }) {
    if (_matchPlayFollowTabId != activeTabId) {
      _matchPlayFollowTabId = activeTabId;
      _matchPlayFollow = null;
    }
    // A hidden rail keeps its last observation; a start that lands while the
    // reader is away is judged when the board is on screen again.
    if (!watching) return false;
    final focusId = focusedGameId?.trim() ?? '';
    List<MatchPlayGameFacts>? chronology;
    if (focusId.isNotEmpty) {
      search:
      for (final group in groups) {
        for (final segment in group.segments ?? const <_EventRoundSegment>[]) {
          final games = segment.matchPlayChronology;
          if (games != null && games.any((game) => game.id == focusId)) {
            chronology = games;
            break search;
          }
        }
      }
    }
    final decision = decideMatchPlayFocusFollow(
      previous: _matchPlayFollow,
      focusedGameId: focusId,
      matchGames: chronology,
      sawFocusedGameEnd: sawFocusedGameEnd,
      isUserAnalysing:
          () => boardTabHasUnsavedAnalysis(tabId: activeTabId, read: ref.read),
    );
    _matchPlayFollow = decision.state;
    final targetId = decision.followGameId;
    if (targetId == null) return false;
    final target = eventGames.where((game) => game.id == targetId).firstOrNull;
    if (target == null) return false;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      // Only the Board tab the reader is on, still on the game it was on, and
      // still not mid-analysis: a follow never asks to discard anything.
      if (ref.read(desktopTabsProvider).activeId != activeTabId) return;
      final args = ref.read(boardTabGameArgsByTabIdProvider)[activeTabId];
      if (_selectedGameIdForArgs(args) != focusId) return;
      if (boardTabHasUnsavedAnalysis(tabId: activeTabId, read: ref.read)) {
        return;
      }
      unawaited(
        _openEventGame(
          ref: ref,
          context: context,
          container: ProviderScope.containerOf(context, listen: false),
          kind: _GameListKind.event,
          game: _eventSummaryWithCurrentLiveUpdate(
            ref,
            target,
            _railLatestLiveBatchKeys[target.id],
          ),
          eventGames: eventGames,
          tournamentTitle: tournamentTitle,
          activeArgs: activeArgs,
        ),
      );
    });
    return true;
  }

  /// Live-round same-board auto-follow: while live-watching board K of the
  /// active round, automatically jump in place to board K of the next round
  /// as soon as that round starts (keeping the live video stream mounted).
  void _followLiveRoundSameBoard({
    required List<_EventRoundGroup> groups,
    required String activeTabId,
    required String expandedRoundScope,
    required String? focusedGameId,
    required bool watching,
    required DateTime now,
    required bool sawFocusedGameEnd,
    required List<TournamentGameSummary> eventGames,
    required String tournamentTitle,
    required BoardTabGameArgs? activeArgs,
  }) {
    if (_liveRoundBoardFollowTabId != activeTabId) {
      _liveRoundBoardFollowTabId = activeTabId;
      _liveRoundBoardFollow = null;
    }
    if (!watching) return;
    final focusId = focusedGameId?.trim() ?? '';
    if (focusId.isEmpty || groups.isEmpty) {
      _liveRoundBoardFollow = null;
      return;
    }
    final activeSourceStatus =
        activeArgs?.gameId == focusId
            ? activeArgs?.sourceGame?.gameStatus
            : null;
    final roundFacts = <LiveRoundBoardRoundFacts>[
      for (final group in groups)
        LiveRoundBoardRoundFacts(
          roundId: group.id,
          games: <LiveRoundBoardGameFacts>[
            for (var index = 0; index < group.games.length; index++)
              () {
                final raw = group.games[index];
                final current = _eventSummaryWithCurrentLiveUpdate(
                  ref,
                  raw,
                  _railLatestLiveBatchKeys[raw.id],
                );
                final effectiveStatus =
                    current.id == focusId &&
                            activeSourceStatus != null &&
                            activeSourceStatus.isFinished
                        ? activeSourceStatus
                        : current.status;
                return LiveRoundBoardGameFacts.fromStatus(
                  id: current.id,
                  boardNumber: current.boardNumber,
                  displayIndex: index + 1,
                  status: effectiveStatus,
                  // The streamed copy of a row drops `hasStarted`.
                  hasMoves:
                      raw.hasStarted ||
                      current.hasStarted ||
                      _hasPlayedPosition(raw) ||
                      _hasPlayedPosition(current),
                  roundHasStarted:
                      group.startsAt != null && !group.startsAt!.isAfter(now),
                );
              }(),
          ],
        ),
    ];
    final decision = decideLiveRoundBoardFollow(
      previous: _liveRoundBoardFollow,
      focusedGameId: focusId,
      rounds: roundFacts,
      sawFocusedGameEnd: sawFocusedGameEnd,
      isUserAnalysing:
          () => boardTabHasUnsavedAnalysis(tabId: activeTabId, read: ref.read),
    );
    _liveRoundBoardFollow = decision.state;
    final targetId = decision.followGameId;
    if (targetId == null) return;
    final target = eventGames.where((game) => game.id == targetId).firstOrNull;
    if (target == null) return;
    final targetRoundId = decision.followRoundId;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (ref.read(desktopTabsProvider).activeId != activeTabId) return;
      final args = ref.read(boardTabGameArgsByTabIdProvider)[activeTabId];
      if (_selectedGameIdForArgs(args) != focusId) return;
      if (boardTabHasUnsavedAnalysis(tabId: activeTabId, read: ref.read)) {
        return;
      }
      if (targetRoundId != null && targetRoundId.isNotEmpty) {
        final notifier = ref.read(
          _eventRailExpandedRoundsProvider(expandedRoundScope).notifier,
        );
        final currentExpanded = notifier.state;
        if (currentExpanded != null &&
            !currentExpanded.contains(targetRoundId)) {
          notifier.state = Set<String>.unmodifiable(<String>{
            ...currentExpanded,
            targetRoundId,
          });
        }
      }
      unawaited(
        _openEventGame(
          ref: ref,
          context: context,
          container: ProviderScope.containerOf(context, listen: false),
          kind: _GameListKind.event,
          game: _eventSummaryWithCurrentLiveUpdate(
            ref,
            target,
            _railLatestLiveBatchKeys[target.id],
          ),
          eventGames: eventGames,
          tournamentTitle: tournamentTitle,
          activeArgs: activeArgs,
        ),
      );
    });
  }

  /// Open a round on its first live move, including a round whose pairings
  /// were already published. Preserve every disclosure choice the reader made.
  void _autoExpandLiveRounds({
    required String scope,
    required Set<String> liveRoundIds,
    required Set<String> expandedRoundIds,
  }) {
    if (_knownLiveRoundsScope != scope) {
      _knownLiveRoundsScope = scope;
      _knownLiveRoundIds
        ..clear()
        ..addAll(liveRoundIds);
      _userCollapsedRoundIds.clear();
      return;
    }
    final newlyLive =
        liveRoundIds.difference(_knownLiveRoundIds)
          ..removeAll(_userCollapsedRoundIds)
          ..removeAll(expandedRoundIds);
    _knownLiveRoundIds.addAll(liveRoundIds);
    if (newlyLive.isEmpty) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _knownLiveRoundsScope != scope) return;
      final notifier = ref.read(
        _eventRailExpandedRoundsProvider(scope).notifier,
      );
      final current = notifier.state ?? expandedRoundIds;
      final next = <String>{...current, ...newlyLive};
      if (next.length == current.length) return;
      notifier.state = Set<String>.unmodifiable(next);
    });
  }

  @override
  Widget build(BuildContext context) {
    final referenceNow = ref.watch(eventRailNowProviderForTesting)();
    final activeTabId = widget.tabId;
    final ownArgs = ref.watch(
      boardTabGameArgsByTabIdProvider.select((m) => m[activeTabId]),
    );
    final pickedSection = ref.watch(_eventRailSectionProvider(activeTabId));
    final activeArgs = _eventRailArgsFor(ownArgs, pickedSection);
    final otherSection = !identical(activeArgs, ownArgs);
    if (pickedSection != null && !otherSection) {
      // A game of another section has opened: its list is the game's own now.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final choice = ref.read(
          _eventRailSectionProvider(activeTabId).notifier,
        );
        if (choice.state == pickedSection) choice.state = null;
      });
    }
    // Only the main board shows its list. The boards beside it are cards, and
    // their lists, all of the same event, would each read the server again.
    final isForegroundTab = ref.watch(boardTabShowsPanelsProvider(activeTabId));
    final streamingEnabled = ref.watch(shouldStreamProvider);
    // Closing the picker should stop live thumbnail subscriptions. Keep
    // the active board's lightweight round catalog eligible for a swipe
    // across a page boundary, just as before the picker was first opened.
    final catalogActive =
        isForegroundTab && streamingEnabled && _appLifecycleAllowsStreaming;
    final shouldStreamVisibleRail =
        catalogActive &&
        (!widget.phonePicker || TickerMode.valuesOf(context).enabled);
    final activeSelectedGameId = _selectedGameIdForArgs(activeArgs);
    final requestedRailTab = ref.watch(_gameRailTabProvider(activeTabId));
    final pendingOpen = ref.watch(_localRailOpenPendingProvider(activeTabId));
    final pendingOpenLabel =
        pendingOpen != null && identical(pendingOpen.ownerArgs, ownArgs)
            ? pendingOpen.label
            : null;
    final eventRailProviderKey =
        activeArgs?.eventGamesKey == null
            ? null
            : EventRailGamesProviderKey(
              ownerId: activeTabId,
              eventKey: activeArgs!.eventGamesKey!,
            );
    final eventTourId = activeArgs?.eventGamesKey?.tourId.trim();
    if (_activatedEventRailTourId != eventTourId) {
      _activatedEventRailTourId = eventTourId;
      _eventRailWasActivated = false;
    }
    if (eventRailProviderKey != null && !_eventRailWasActivated) {
      final fallbackRail = _resolveGameRail(
        activeArgs,
        null,
        holdEvent: _pickedSection,
      );
      final fallbackResolved =
          fallbackRail.isEmpty
              ? null
              : fallbackRail.resolve(
                _normalizeRailTab(requestedRailTab, fallbackRail),
              );
      // The rail's round catalog is presentation data, not a live stream.
      // Activating it only while streaming is allowed meant a paused/lifecycle
      // gated session kept the seed page's handful of rounds forever and never
      // loaded the tournament's full schedule (Round 1 simply missing). Read
      // it whenever the Board tab is foreground; the provider itself gates its
      // own refresh/stream work on lifecycle and activity.
      _eventRailWasActivated = shouldLoadEventRailCatalog(
        isForegroundTab: isForegroundTab,
        hasFallbackRail: fallbackResolved != null,
        fallbackIsEvent: fallbackResolved?.kind == _GameListKind.event,
      );
    }
    final eventRailAsync =
        eventRailProviderKey == null || !_eventRailWasActivated
            ? null
            : ref.watch(eventRailGamesProvider(eventRailProviderKey));
    final eventRailValue = eventRailAsync?.valueOrNull;
    final eventRailSnapshot =
        eventRailProviderKey == null || !_eventRailWasActivated
            ? null
            : _ContinuationSnapshot(
              games:
                  eventRailValue == null
                      ? activeArgs?.eventGames ??
                          const <TournamentGameSummary>[]
                      : _mergeFreshEventGameSummaries(
                        activeArgs?.eventGames ??
                            const <TournamentGameSummary>[],
                        eventRailValue.games,
                      ),
              isLoading: eventRailAsync?.isLoading ?? false,
              hasMore: eventRailValue?.hasMore ?? false,
              totalCount: eventRailValue?.totalCount,
              error: eventRailValue?.loadMoreError,
            );
    final routeContinuationSnapshot = _watchContinuationSnapshot(
      activeArgs?.routeGamesContinuation,
      fallbackGames: activeArgs?.routeGames ?? const <TournamentGameSummary>[],
      selectedGameId: activeSelectedGameId,
    );
    final playerScope = activeArgs?.eventPlayerScope;
    final playerRows =
        playerScope == null
            ? null
            : ref.watch(
              eventPlayerBoardGamesProvider(
                eventPlayerBoardGamesKey(playerScope, activeTabId),
              ),
            );
    final eventContinuationSnapshot =
        playerScope != null
            ? _ContinuationSnapshot(
              games: _mergeEventPlayerGames(
                playerScope,
                activeArgs!.eventGames,
                playerRows?.valueOrNull,
              ),
              isLoading: playerRows?.isLoading ?? false,
              hasMore: false,
              totalCount: playerRows?.valueOrNull?.length,
              error:
                  playerRows?.hasError == true
                      ? playerRows!.error.toString()
                      : null,
            )
            : _watchContinuationSnapshot(
              activeArgs?.eventGamesContinuation,
              fallbackGames:
                  activeArgs?.eventGames ?? const <TournamentGameSummary>[],
              selectedGameId: activeSelectedGameId,
            );
    final freshTourId =
        eventRailProviderKey == null ? _eventTourIdForArgs(activeArgs) : '';
    final freshTournamentEventGames = _watchFreshTournamentEventGames(
      activeArgs,
      freshTourId,
    );
    _syncRailPolling(
      tourId: freshTourId.isEmpty ? null : freshTourId,
      active: shouldStreamVisibleRail,
    );
    final databaseContinuationSnapshot = _watchContinuationSnapshot(
      activeArgs?.databaseGamesContinuation,
      fallbackGames:
          activeArgs?.databaseGames ?? const <TournamentGameSummary>[],
      selectedGameId: activeSelectedGameId,
    );
    final baseEventGamesLoading = activeArgs?.eventGamesLoading ?? false;
    final effectiveArgs = activeArgs?.copyWith(
      routeGames: routeContinuationSnapshot?.games,
      eventGames:
          eventRailSnapshot?.games ??
          freshTournamentEventGames.games ??
          eventContinuationSnapshot?.games,
      databaseGames: databaseContinuationSnapshot?.games,
      eventGamesLoading:
          baseEventGamesLoading ||
          freshTournamentEventGames.isLoading ||
          (eventRailSnapshot?.isLoading ?? false),
    );
    final legacy =
        effectiveArgs == null ? ref.watch(tournamentGamesProvider) : null;
    final rail = _resolveGameRail(
      effectiveArgs,
      legacy,
      holdEvent: _pickedSection,
    );
    Widget emptyPicker() {
      if (!widget.phonePicker) return const SizedBox.shrink();
      return PhoneGamePicker(
        games: const [],
        rounds: const [],
        selectedId: activeSelectedGameId,
        title: 'Games',
        loading:
            eventRailAsync?.isLoading == true ||
            effectiveArgs?.eventGamesLoading == true,
        onLoadMore:
            eventRailProviderKey != null && eventRailAsync?.hasError == true
                ? () =>
                    ref.invalidate(eventRailGamesProvider(eventRailProviderKey))
                : null,
        onSelect: (_) {},
        board: (_, _, _) => const SizedBox.shrink(),
      );
    }

    if (rail.isEmpty) {
      _scheduleRoundAdvance(
        const <EventRailRoundMetadata>[],
        now: referenceNow,
      );
      if (eventRailProviderKey == null || !_eventRailWasActivated) {
        _clearScheduledEventRail();
      } else {
        _scheduleEventRailForeground(
          eventRailProviderKey,
          activeArgs!.eventGamesKey!,
          false,
        );
      }
      return emptyPicker();
    }
    final railKey = activeTabId;
    final selectedTab = _normalizeRailTab(requestedRailTab, rail);
    final resolved = rail.resolve(selectedTab);
    if (resolved == null || !resolved.isShown) {
      _scheduleRoundAdvance(
        const <EventRailRoundMetadata>[],
        now: referenceNow,
      );
      if (eventRailProviderKey != null && _eventRailWasActivated) {
        _scheduleEventRailForeground(
          eventRailProviderKey,
          activeArgs!.eventGamesKey!,
          false,
        );
      } else {
        _clearScheduledEventRail();
      }
      return emptyPicker();
    }
    if (eventRailProviderKey == null || !_eventRailWasActivated) {
      _clearScheduledEventRail();
    } else {
      _scheduleEventRailForeground(
        eventRailProviderKey,
        activeArgs!.eventGamesKey!,
        catalogActive && resolved.kind == _GameListKind.event,
      );
    }
    if (resolved.kind == _GameListKind.source ||
        resolved.kind == _GameListKind.event) {
      _synchronizeHighlight(
        canonicalSelectionId: resolved.selectedGameId,
        games: resolved.games,
      );
    } else {
      _clearHighlightTracking();
    }
    final preserveEventInputOrder =
        resolved.kind == _GameListKind.event &&
        preserveTournamentEventInputOrder(effectiveArgs, resolved.games);

    // The rail seeds from the games handed over when the board opened, then the
    // provider resolves with the authoritative round catalog. Painting headings
    // from the seed first made the round list visibly re-sort a second later, so
    // the event rail waits for the catalog before painting its schedule. Once
    // hydrated, only a scheduled round-start boundary may advance that order.
    final isEventRail = resolved.kind == _GameListKind.event;
    final requestedEventView = ref.watch(
      _boardEventRailViewProvider(activeTabId),
    );
    final eventView =
        isEventRail ? requestedEventView : _BoardEventRailView.games;
    final liveFirst =
        isEventRail && ref.watch(_eventRailLiveFirstProvider(activeTabId));
    final sectionChoice =
        isEventRail
            ? _sectionChoice(
              ownArgs,
              otherSection ? pickedSection : null,
              onScreen: isForegroundTab,
            )
            : null;
    final standingsTourId = _eventRailStandingsTourId(
      activeArgs: effectiveArgs,
      games: resolved.games,
      keyedTourId: eventTourId,
    );
    final eventGamesLookLikeTeam = eventRailGamesLookLikeTeamEvent(
      resolved.games,
    );
    final officialTeamEvent =
        eventGamesLookLikeTeam || standingsTourId.isEmpty
            ? false
            : ref.watch(isTeamEventProvider(standingsTourId));
    final showTeamStandings = eventRailShowsTeamStandings(
      officialTeamEvent: officialTeamEvent,
      games: resolved.games,
    );
    // Match play is opt-in per knockout event. The board pre-check keeps every
    // other rail from even asking for the tournament's format.
    final knockoutEvent =
        isEventRail &&
        !preserveEventInputOrder &&
        standingsTourId.isNotEmpty &&
        eventRailMayHoldMatchPlay(resolved.games) &&
        ref.watch(_eventRailKnockoutTourProvider(standingsTourId));
    _lastMatchPlayKnockout = knockoutEvent;
    final eventRoundCatalog =
        eventRailValue?.roundCatalog ?? const <EventRailRoundMetadata>[];
    _scheduleRoundAdvance(
      isEventRail && !preserveEventInputOrder
          ? eventRoundCatalog
          : const <EventRailRoundMetadata>[],
      now: referenceNow,
    );
    if (widget.phonePicker) {
      if (!TickerMode.valuesOf(context).enabled) {
        return const SizedBox(height: PhoneGamePicker.height);
      }
      final order = _navigationOrdering(
        resolved,
        effectiveArgs,
        roundCatalog: eventRoundCatalog,
        knockoutEvent: knockoutEvent,
      );
      if (otherSection && eventRailValue != null) {
        // The first page is any part of a big section. Read the round the
        // strip begins with whole, as an open round is in the wide list.
        final first = _firstSectionRound(order.groups, eventRailValue);
        final rail = ref.read(
          eventRailGamesProvider(eventRailProviderKey!).notifier,
        );
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) rail.setOpenRounds({...?first?.catalogRoundIds});
        });
      }
      final rounds = <({int start, String title})>[];
      if (isEventRail || resolved.kind == _GameListKind.favorites) {
        var start = 0;
        for (final group in order.groups) {
          if (group.games.isEmpty) continue;
          rounds.add((start: start, title: group.title));
          start += group.games.length;
        }
      }
      final pages = _continuationSnapshotForKind(
        resolved.kind,
        routeSnapshot: routeContinuationSnapshot,
        eventSnapshot: eventContinuationSnapshot,
        databaseSnapshot: databaseContinuationSnapshot,
      );
      VoidCallback? loadMore;
      if (isEventRail &&
          eventRailProviderKey != null &&
          _eventRailWasActivated) {
        final provider = eventRailGamesProvider(eventRailProviderKey);
        if (eventRailAsync?.hasError == true) {
          loadMore = () => ref.invalidate(provider);
        } else if (eventRailValue?.hasMore == true) {
          loadMore = () => ref.read(provider.notifier).loadMore();
        }
      } else if (pages?.hasMore == true) {
        loadMore = () => _maybeLoadMoreContinuedGames(force: true);
      } else if (resolved.kind == _GameListKind.database &&
          effectiveArgs?.databaseGamesPagination?.hasMore == true) {
        loadMore = () => _maybeLoadMoreDatabaseGames(force: true);
      }
      final picker = PhoneGamePicker(
        games: order.orderedGames,
        selectedId: resolved.selectedGameId,
        title: resolved.title,
        rounds: rounds,
        event: isEventRail,
        emptyLabel:
            otherSection
                ? 'No games published yet.'
                : 'No other games in this round',
        onChangeSource:
            !rail.hasTabs
                ? null
                : () {
                  ref.read(_gameRailTabProvider(railKey).notifier).state =
                      isEventRail ? _GameRailTab.source : _GameRailTab.event;
                },
        loading:
            resolved.isLoading ||
            (isEventRail && eventRailValue?.isLoadingMore == true) ||
            pages?.isLoading == true ||
            _loadingDatabaseTabId == activeTabId,
        onLoadMore: loadMore,
        board:
            (game, side, selected) => Consumer(
              builder:
                  (context, ref, _) => PhoneGameThumbnail(
                    game: game,
                    access: watchPhoneGameAccess(ref, effectiveArgs, game),
                    side: side,
                    selected: selected,
                  ),
            ),
        onSelect:
            (game) => unawaited(
              _openEventGame(
                ref: ref,
                context: context,
                kind: resolved.kind,
                game: game,
                eventGames: order.orderedGames,
                tournamentTitle: resolved.title,
                activeArgs: effectiveArgs,
              ),
            ),
      );
      if (sectionChoice == null) return picker;
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [_PhoneSectionButton(sectionChoice), Flexible(child: picker)],
      );
    }
    // Only while the event-rail provider is genuinely in flight. Without the
    // activation check a rail that never runs the provider (profile/route rails)
    // would wait forever and render empty.
    final awaitingEventRoundCatalog =
        isEventRail &&
        !preserveEventInputOrder &&
        eventRailProviderKey != null &&
        _eventRailWasActivated &&
        eventRailValue == null;
    final allRoundGroups =
        resolved.kind == _GameListKind.database
            ? const <_EventRoundGroup>[]
            : resolved.kind == _GameListKind.favorites
            ? _buildDateGroups(resolved.games)
            : awaitingEventRoundCatalog
            ? const <_EventRoundGroup>[]
            : _buildRoundGroups(
              resolved.games,
              groupByRound: isEventRail,
              preserveInputOrder: preserveEventInputOrder,
              now: referenceNow,
              roundCatalog:
                  isEventRail
                      ? eventRoundCatalog
                      : const <EventRailRoundMetadata>[],
              knockoutEvent: knockoutEvent,
            );
    final allOrderedGames =
        resolved.kind == _GameListKind.database
            ? resolved.games
            : allRoundGroups
                .expand((round) => round.games)
                .toList(growable: false);
    final expandedRoundScope =
        '$activeTabId:${eventRailProviderKey?.eventKey.tourId.trim() ?? eventTourId ?? resolved.title}';
    final gamesTab = isEventRail && eventView == _BoardEventRailView.games;
    final searchingGames = gamesTab && !_search.isEmpty;
    // Another section's list says nothing about the open game's next one.
    final sawFocusedGameEnd =
        !otherSection &&
        _sawFocusedGameEnd(
          activeTabId: activeTabId,
          focusedGameId: activeSelectedGameId,
          watching: isForegroundTab,
          eventGames: allOrderedGames,
          activeArgs: effectiveArgs,
        );
    var matchPlayFollowed = false;
    if (knockoutEvent && !otherSection) {
      matchPlayFollowed = _followMatchPlayFocus(
        groups: allRoundGroups,
        activeTabId: activeTabId,
        focusedGameId: activeSelectedGameId,
        watching: isForegroundTab,
        sawFocusedGameEnd: sawFocusedGameEnd,
        eventGames: allOrderedGames,
        tournamentTitle: resolved.title,
        activeArgs: effectiveArgs,
      );
    } else {
      _matchPlayFollow = null;
    }
    if (!matchPlayFollowed &&
        isEventRail &&
        !otherSection &&
        !searchingGames &&
        effectiveArgs?.eventPlayerScope == null) {
      _followLiveRoundSameBoard(
        groups: allRoundGroups,
        activeTabId: activeTabId,
        expandedRoundScope: expandedRoundScope,
        focusedGameId: activeSelectedGameId,
        watching: isForegroundTab,
        now: referenceNow,
        sawFocusedGameEnd: sawFocusedGameEnd,
        eventGames: allOrderedGames,
        tournamentTitle: resolved.title,
        activeArgs: effectiveArgs,
      );
    } else {
      _liveRoundBoardFollow = null;
    }
    final pageGames =
        searchingGames
            ? allOrderedGames
                .where(
                  (game) =>
                      _search.matches(game.whitePlayer) ||
                      _search.matches(game.blackPlayer) ||
                      _search.matches(game.whiteTeam) ||
                      _search.matches(game.blackTeam),
                )
                .toList(growable: false)
            : allOrderedGames;
    // Use the complete loaded round for its indicator. An event page or a
    // player search can contain only the finished boards of a live round.
    final liveRoundIds = <String>{
      if (isEventRail)
        for (final group in allRoundGroups)
          if (group.status == RoundStatus.live) group.id,
    };
    final storedExpandedRoundIds =
        isEventRail
            ? ref.watch(_eventRailExpandedRoundsProvider(expandedRoundScope))
            : null;
    // Without a choice of the reader the selected game's round is open, or
    // else the live one, or in another section its newest.
    Set<String> expandedRoundIdsOf(
      List<_EventRoundGroup> groups,
    ) => _resolveExpandedEventRoundIds(
      stored: storedExpandedRoundIds,
      initialRoundId:
          groups
              .where(
                (group) =>
                    group.games.any((game) => game.id == activeSelectedGameId),
              )
              .firstOrNull
              ?.id ??
          groups
              .where((g) => g.games.isNotEmpty && liveRoundIds.contains(g.id))
              .firstOrNull
              ?.id ??
          (otherSection
              ? _firstSectionRound(groups, eventRailValue)?.id
              : null),
      orderedRoundIds: <String>[for (final group in groups) group.id],
    );
    final eventPage =
        resolved.kind == _GameListKind.event
            ? _eventRailWindowFor(
              scope:
                  '$activeTabId:${eventRailProviderKey?.eventKey.tourId.trim() ?? eventTourId ?? resolved.title}',
              games: pageGames,
              selectedGameId: searchingGames ? null : activeSelectedGameId,
              // A search draws its matches from every round.
              groups: searchingGames ? const [] : allRoundGroups,
              openRoundIds: expandedRoundIdsOf(allRoundGroups),
            )
            : null;
    // A Board rail is intentionally page-bounded. Grouping every row and
    // watching every round made a thousand-board event expensive even though
    // Flutter lazily painted the outer list. The current page alone owns row
    // widgets, expansion providers, and realtime batch membership.
    final combinedEventRail =
        isEventRail &&
        hasCombinedTournamentSources(resolved.games.map((game) => game.tourId));
    final roundGroups =
        eventPage == null
            ? allRoundGroups
            : searchingGames
            ? _roundGroupsInWindow(
              allRoundGroups,
              eventPage.games,
              matchesOnly: true,
            )
            : combinedEventRail
            ? _roundGroupsInWindow(allRoundGroups, eventPage.games)
            : _withCompleteRailMatchPlayGroups(
              _withFullRailMatchPlayGroups(
                _buildRoundGroups(
                  eventPage.games,
                  groupByRound: true,
                  preserveInputOrder: preserveEventInputOrder,
                  combinedSources: hasCombinedTournamentSources(
                    resolved.games.map((game) => game.tourId),
                  ),
                  now: referenceNow,
                  // The catalog has to reach the groups that actually render.
                  // Without it only rounds holding a game inside the current
                  // window got a heading, so a 9-round event listed 9, 7, 5, 4
                  // and simply dropped 8, 6, 3, 2 and 1.
                  roundCatalog: eventRoundCatalog,
                  knockoutEvent: knockoutEvent,
                ),
                allRoundGroups,
                eventPage.games,
              ),
              allRoundGroups,
            );
    final expansionKeys = <String, _EventRoundExpansionKey>{
      for (final group in roundGroups)
        group.id: _eventRoundExpansionKey(
          group,
          groups: roundGroups,
          collapseUpcomingDuringActiveRound:
              resolved.kind == _GameListKind.event,
        ),
    };
    // Open the selected game's round without moving its header out of sequence,
    // then preserve each user-controlled expansion. The event window bounds
    // how many rows are built and streamed at once for large broadcasts.
    final matchupExpansionState =
        isEventRail && !searchingGames
            ? ref.watch(_eventRailMatchupExpansionProvider(expandedRoundScope))
            : (
              collapseAllOverride: false,
              manualOverrides: const <String, bool>{},
            );
    final defaultExpandedByMatchupId = _eventRailDefaultExpandedByMatchupId(
      roundGroups: roundGroups,
      selectedGameId: activeSelectedGameId,
    );
    bool isSegmentExpanded(_EventRoundGroup group, _EventRoundSegment segment) {
      if (segment.title == null) return true;
      final matchupId = _eventRailMatchupId(group, segment);
      return eventRailResolveMatchupExpanded(
        state: matchupExpansionState,
        matchupId: matchupId,
        defaultExpanded: defaultExpandedByMatchupId[matchupId] ?? true,
      );
    }

    if (isEventRail && !searchingGames) {
      _ensureSelectedMatchupExpanded(
        scope: expandedRoundScope,
        selectedGameId: activeSelectedGameId,
        roundGroups: roundGroups,
        state: matchupExpansionState,
        defaultExpandedByMatchupId: defaultExpandedByMatchupId,
      );
    }
    final expandedRoundIds =
        isEventRail ? expandedRoundIdsOf(roundGroups) : const <String>{};
    if (isEventRail && !searchingGames && isForegroundTab) {
      _autoExpandLiveRounds(
        scope: expandedRoundScope,
        liveRoundIds: liveRoundIds,
        expandedRoundIds: expandedRoundIds,
      );
    }
    final expandedByGroup = <String, bool>{
      for (final group in roundGroups)
        group.id:
            isEventRail
                ? searchingGames || expandedRoundIds.contains(group.id)
                : ref.watch(
                  _eventRoundExpandedProvider(expansionKeys[group.id]!),
                ),
    };
    final visibleRoundGroups = [
      for (final group in roundGroups)
        if (expandedByGroup[group.id] == true) group,
    ];
    final orderedGames =
        resolved.kind == _GameListKind.database
            ? resolved.games
            : visibleRoundGroups
                .expand(
                  (round) => round.displaySegments
                      .where((segment) => isSegmentExpanded(round, segment))
                      .expand(
                        (segment) => _segmentGamesForDisplay(
                          segment,
                          liveFirst: liveFirst,
                          eventRound: isEventRail,
                        ),
                      ),
                )
                .toList(growable: false);
    final selectedGameId = resolved.selectedGameId;
    final activeSelectionId = _highlightedGameId ?? selectedGameId;
    _pruneRowKeys(orderedGames);
    // The rows keep their keys while the tab is hidden and stop watching them
    // through [_RailLiveScope]; everything else reads live rows only on screen.
    final railBatchKeyByGameId = <String, LiveGamesBatchKey>{
      for (final batchKey in _eventRailLiveBatchKeys(
        activeTabId: activeTabId,
        games: orderedGames,
        kind: resolved.kind,
      ))
        for (final gameId in batchKey.gameIds) gameId: batchKey,
    };
    final liveBatchKeyByGameId =
        shouldStreamVisibleRail
            ? railBatchKeyByGameId
            : const <String, LiveGamesBatchKey>{};

    final scrollSelectionKey = [
      resolved.kind.index,
      activeSelectionId ?? '',
      liveFirst,
    ].join('|');
    final eventRailCatalogReady =
        eventRailProviderKey == null || eventRailValue != null;
    final scrollSignature =
        resolved.kind == _GameListKind.database
            ? [
              activeSelectionId ?? '',
              resolved.kind.index,
              orderedGames.length,
              orderedGames.isEmpty ? '' : orderedGames.first.id,
              orderedGames.isEmpty ? '' : orderedGames.last.id,
            ].join('|')
            // Selection identity + one-time catalog-ready flip. Never include
            // row counts or pagination growth so scroll-to-fetch cannot yank
            // the viewport back under the user; user scroll also latches off
            // auto-scroll for the current selection.
            : '$scrollSelectionKey|$eventRailCatalogReady';
    if (resolved.kind == _GameListKind.database) {
      _scheduleDatabaseSelectedScroll(
        orderedGames: orderedGames,
        selectedGameId: activeSelectionId,
        signature: scrollSignature,
      );
    } else if (!searchingGames) {
      _scheduleSelectedScroll(
        selectedGameId: activeSelectionId,
        selectionKey: scrollSelectionKey,
        signature: scrollSignature,
        estimatedOffset: _estimatedEventRowOffset(
          roundGroups: roundGroups,
          expandedByGroup: expandedByGroup,
          isMatchupExpanded: isSegmentExpanded,
          selectedGameId: activeSelectionId,
          liveFirst: liveFirst,
          isEventRail: isEventRail,
        ),
      );
    }

    final databasePagination =
        resolved.kind == _GameListKind.database
            ? effectiveArgs?.databaseGamesPagination
            : null;
    final activeContinuation =
        effectiveArgs == null
            ? null
            : _continuationForKind(effectiveArgs, resolved.kind);
    final baseContinuationSnapshot = _continuationSnapshotForKind(
      resolved.kind,
      routeSnapshot: routeContinuationSnapshot,
      eventSnapshot: eventContinuationSnapshot,
      databaseSnapshot: databaseContinuationSnapshot,
    );
    final continuationSnapshot =
        resolved.kind == _GameListKind.event && eventRailSnapshot != null
            ? eventRailSnapshot
            : baseContinuationSnapshot;
    final continuationKey =
        activeContinuation != null
            ? _continuationKey(activeTabId, activeContinuation)
            : null;
    final isLoadingMoreDatabase = _loadingDatabaseTabId == activeTabId;
    final isLoadingMoreContinuation =
        (continuationSnapshot?.isLoading ?? false) ||
        (continuationKey != null && _loadingContinuationKey == continuationKey);
    final databaseLoadError =
        _databaseLoadErrorTabId == activeTabId ? _databaseLoadError : null;
    final continuationLoadError =
        continuationSnapshot?.error ??
        (continuationKey != null && _continuationLoadErrorKey == continuationKey
            ? _continuationLoadError
            : null);
    final searchHasMore =
        searchingGames && continuationSnapshot?.hasMore == true;
    final searchLoadFailed =
        searchingGames &&
        (continuationLoadError != null || eventRailAsync?.hasError == true);
    final canSearchPages =
        isForegroundTab &&
        _appLifecycleAllowsStreaming &&
        (eventRailProviderKey == null || shouldStreamVisibleRail);
    final Future<void> Function()? loadSearchPage =
        !canSearchPages
            ? null
            : eventRailProviderKey != null && _eventRailWasActivated
            ? () async {
              final provider = eventRailGamesProvider(eventRailProviderKey);
              if (ref.read(provider).hasError) {
                ref.invalidate(provider);
              } else {
                await ref.read(provider.notifier).loadMore();
              }
            }
            : activeContinuation != null
            ? () => _maybeLoadMoreContinuedGames(force: true)
            : null;
    _scheduleSearchPage(
      (eventRailProviderKey, continuationKey),
      searchHasMore &&
              !searchLoadFailed &&
              !isLoadingMoreContinuation &&
              eventRailValue?.isLoadingMore != true
          ? loadSearchPage
          : null,
    );
    final searchStatus =
        searchLoadFailed
            ? "Couldn't search all games."
            : searchHasMore || (searchingGames && resolved.isLoading)
            ? loadSearchPage != null || resolved.isLoading
                ? 'Searching remaining rounds…'
                : 'Some games are not loaded.'
            : null;
    final countGames =
        resolved.kind == _GameListKind.event ? allOrderedGames : orderedGames;
    final countText = _railCountText(
      resolved: resolved,
      loadedCount: countGames.length,
      pagination: databasePagination,
      continuation: continuationSnapshot,
      isLoadingMore: isLoadingMoreDatabase || isLoadingMoreContinuation,
    );

    final railActivationGames =
        resolved.kind == _GameListKind.event ? allOrderedGames : orderedGames;

    return Focus(
      focusNode: _railFocusNode,
      onKeyEvent:
          (_, event) =>
              _searchFocus.hasFocus
                  ? KeyEventResult.ignored
                  : _handleRailKeyEvent(
                    event,
                    orderedGames,
                    kind: resolved.kind,
                    liveBatchKeyByGameId: liveBatchKeyByGameId,
                    eventGames: railActivationGames,
                    tournamentTitle: resolved.title,
                    selectedGameId: selectedGameId,
                    activeArgs: effectiveArgs,
                  ),
      child: Listener(
        behavior: HitTestBehavior.translucent,
        onPointerDown: (_) => _railFocusNode.requestFocus(),
        child: Container(
          decoration: BoxDecoration(color: context.chessColors.panel),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (pendingOpenLabel != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                  child: Semantics(
                    liveRegion: true,
                    child: Text(
                      pendingOpenLabel,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: context.chessColors.accent,
                        fontSize: 12,
                      ),
                    ),
                  ),
                ),
              Padding(
                padding:
                    isEventRail
                        ? EdgeInsets.zero
                        : const EdgeInsets.fromLTRB(12, 10, 12, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (isEventRail)
                      _BoardEventRailHeader(
                        tabs: _BoardEventRailTabs(
                          selected: eventView,
                          onChanged:
                              (view) =>
                                  ref
                                      .read(
                                        _boardEventRailViewProvider(
                                          activeTabId,
                                        ).notifier,
                                      )
                                      .state = view,
                        ),
                        sections: sectionChoice,
                        onClose: widget.onClose,
                      )
                    else
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: DesktopTooltip(
                              message:
                                  resolved.title.isNotEmpty
                                      ? resolved.title
                                      : _railHeading(resolved.kind),
                              child: Text(
                                resolved.title.isNotEmpty
                                    ? resolved.title
                                    : _railHeading(resolved.kind),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: context.chessColors.foreground,
                                  fontSize: 13,
                                  fontWeight: FontWeight.w800,
                                  height: 1.15,
                                ),
                              ),
                            ),
                          ),
                          if (countText.isNotEmpty) ...[
                            const SizedBox(width: 8),
                            Text(
                              countText,
                              style: TextStyle(
                                color: context.chessColors.secondary,
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                fontFeatures: [FontFeature.tabularFigures()],
                              ),
                            ),
                          ],
                          if (widget.onClose != null) ...[
                            const SizedBox(width: 8),
                            _GameRailCloseButton(onClose: widget.onClose!),
                          ],
                        ],
                      ),
                    if (rail.hasTabs &&
                        eventView == _BoardEventRailView.games) ...[
                      const SizedBox(height: 8),
                      DesktopSegmentedTabs<_GameRailTab>(
                        expand: true,
                        selected: selectedTab,
                        onChanged:
                            (tab) =>
                                ref
                                    .read(
                                      _gameRailTabProvider(railKey).notifier,
                                    )
                                    .state = tab,
                        tabs: const [
                          DesktopSegmentedTab(
                            value: _GameRailTab.source,
                            label: 'Source',
                            icon: Icons.route_rounded,
                          ),
                          DesktopSegmentedTab(
                            value: _GameRailTab.event,
                            label: 'Event',
                            icon: Icons.event_note_rounded,
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
              if (isEventRail)
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 12, 12, 6),
                  child: SizedBox(
                    height: 32,
                    child: Row(
                      children: [
                        Expanded(
                          child: DesktopSearchField(
                            key: const ValueKey('event-rail-search'),
                            controller: _searchController,
                            fillColor: context.chessColors.background,
                            hintColor: context.chessColors.subduedText(
                              darkAlpha: 0.60,
                            ),
                            focusNode: _searchFocus,
                            hintText: 'Search players or teams…',
                            onChanged: _updateSearch,
                            onClear: () {
                              _searchController.clear();
                              _updateSearch('');
                            },
                          ),
                        ),
                        if (gamesTab) ...[
                          const SizedBox(width: 6),
                          SizedBox.square(
                            dimension: 32,
                            child: DesktopHeaderIconButton(
                              key: const Key('event-rail-live-first-toggle'),
                              message:
                                  liveFirst
                                      ? 'Restore board order'
                                      : 'Live games first',
                              icon: FIcons.arrowDownWideNarrow,
                              selected: liveFirst,
                              onPress:
                                  () =>
                                      ref
                                          .read(
                                            _eventRailLiveFirstProvider(
                                              activeTabId,
                                            ).notifier,
                                          )
                                          .state = !liveFirst,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              if (searchStatus != null)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: Row(
                    children: [
                      Expanded(child: EventRailSearchMessage(searchStatus)),
                      if (searchLoadFailed && loadSearchPage != null)
                        TextButton(
                          onPressed: () => unawaited(loadSearchPage()),
                          child: const Text('Retry'),
                        ),
                    ],
                  ),
                ),
              Expanded(
                child:
                    eventView == _BoardEventRailView.standings
                        ? showTeamStandings
                            ? DesktopCompactTeamStandingsView(
                              tabId: activeTabId,
                              tournamentId: standingsTourId,
                              tournamentTitle: resolved.title,
                              eventSearch: _search,
                            )
                            : TournamentStandingsView(
                              key: ValueKey(standingsTourId),
                              tabId: activeTabId,
                              tournamentId: standingsTourId,
                              tournamentTitle: resolved.title,
                              eventSearch: _search,
                              compact: true,
                            )
                        : resolved.kind == _GameListKind.database
                        ? Column(
                          children: [
                            Expanded(
                              child: NotificationListener<ScrollNotification>(
                                onNotification: _onLocalPageScroll,
                                child: _DatabaseGamesList(
                                  controller: _scrollController,
                                  games: orderedGames,
                                  copyScopeGames: railActivationGames,
                                  selectedGameId: selectedGameId,
                                  selectedGameIds: _highlightedGameIds,
                                  highlightedGameId: _highlightedGameId,
                                  selectedRowKey:
                                      (_highlightedGameId ?? selectedGameId) ==
                                              null
                                          ? null
                                          : _rowKeyFor(
                                            _highlightedGameId ??
                                                selectedGameId!,
                                          ),
                                  tournamentTitle: resolved.title,
                                  activeArgs: effectiveArgs,
                                  isLoadingMoreDatabase: isLoadingMoreDatabase,
                                  databaseHasMore:
                                      databasePagination?.hasMore == true,
                                  databaseLoadError: databaseLoadError,
                                  activeContinuation: activeContinuation,
                                  isLoadingMoreContinuation:
                                      isLoadingMoreContinuation,
                                  continuationHasMore:
                                      continuationSnapshot?.hasMore == true,
                                  continuationLoadError: continuationLoadError,
                                  isLoading: resolved.isLoading,
                                  onHighlightGame: _highlightGame,
                                  onRangeHighlightGame:
                                      (game) => _highlightGameRange(
                                        orderedGames,
                                        game,
                                        fallbackAnchorGameId: selectedGameId,
                                      ),
                                ),
                              ),
                            ),
                            if (activeContinuation?.argument
                                is LocalBoardGamesSource)
                              _localPager(
                                activeContinuation!.argument!
                                    as LocalBoardGamesSource,
                                selectedGameId,
                              ),
                          ],
                        )
                        : isEventRail &&
                            !searchingGames &&
                            roundGroups.isEmpty &&
                            !resolved.isLoading &&
                            !awaitingEventRoundCatalog &&
                            continuationLoadError == null
                        ? const EventRailSearchMessage(
                          'No games published yet.',
                        )
                        : searchingGames && pageGames.isEmpty
                        ? searchStatus == null
                            ? const EventRailSearchMessage('No matching games.')
                            : const SizedBox.shrink()
                        : _buildRoundGroupsList(
                          searching: searchingGames,
                          roundGroups: roundGroups,
                          expansionKeys: expansionKeys,
                          expandedByGroup: expandedByGroup,
                          selectedGameId: selectedGameId,
                          railBatchKeyByGameId: railBatchKeyByGameId,
                          streaming: shouldStreamVisibleRail,
                          eventGames:
                              resolved.kind == _GameListKind.event
                                  ? allOrderedGames
                                  : orderedGames,
                          orderedGames: orderedGames,
                          resolved: resolved,
                          effectiveArgs: effectiveArgs,
                          showBoardColumn: false,
                          liveFirst: liveFirst,
                          liveRoundIds: liveRoundIds,
                          activeContinuation: activeContinuation,
                          isEventRail: isEventRail,
                          expandedRoundScope: expandedRoundScope,
                          expandedRoundIds: expandedRoundIds,
                          matchupExpansionState: matchupExpansionState,
                          defaultExpandedByMatchupId:
                              defaultExpandedByMatchupId,
                          eventWindow: eventPage,
                          hasEventRailPagination:
                              resolved.kind == _GameListKind.event &&
                              eventRailSnapshot != null,
                          roundLoad:
                              (roundIds) =>
                                  eventRailValue?.roundLoad(roundIds) ??
                                  // Without a rail of its own nothing more
                                  // is on the way.
                                  (eventRailAsync == null
                                      ? EventRailRoundLoad.empty
                                      : EventRailRoundLoad.unasked),
                          onScreen: isForegroundTab,
                          rail:
                              eventRailProviderKey != null &&
                                      _eventRailWasActivated
                                  ? ref.read(
                                    eventRailGamesProvider(
                                      eventRailProviderKey,
                                    ).notifier,
                                  )
                                  : null,
                          isLoadingMoreContinuation: isLoadingMoreContinuation,
                          continuationHasMore:
                              continuationSnapshot?.hasMore == true,
                          continuationLoadError: continuationLoadError,
                        ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  final _localPages =
      <LocalBoardGamesSource, ({String? selection, int page})>{};

  int _localPage(LocalBoardGamesSource source, String? selection) {
    final saved = _localPages[source];
    if (saved != null && saved.selection == selection) return saved.page;
    return (source.rankOf(selection ?? '') ?? 0) ~/
        LocalBoardGamesSource.pageSize;
  }

  ({LocalBoardGamesSource source, String? selection, int page})?
  _localPagerScope;
  int _localScrollBoundary = 0;
  bool _localUserScrolling = false;
  bool? _localPendingEntryBottom;

  bool _onLocalPageScroll(ScrollNotification notification) {
    final scope = _localPagerScope;
    if (scope == null ||
        notification.depth != 0 ||
        notification.metrics.axis != Axis.vertical) {
      return false;
    }
    if (ref
        .read(
          localBoardGamesPageProvider((source: scope.source, page: scope.page)),
        )
        .isLoading) {
      return false;
    }
    if (notification is UserScrollNotification) {
      _localUserScrolling = notification.direction != ScrollDirection.idle;
    } else if (notification is ScrollStartNotification &&
        notification.dragDetails != null) {
      _localUserScrolling = true;
    }
    final metrics = notification.metrics;
    final boundary =
        metrics.maxScrollExtent - metrics.minScrollExtent <= 1
            ? 0
            : metrics.extentBefore <= 1
            ? -1
            : metrics.extentAfter <= 1
            ? 1
            : 0;
    // Programmatic selection/restore can clear a stale hint, never create one.
    final hint =
        _localUserScrolling
            ? boundary
            : boundary == _localScrollBoundary
            ? _localScrollBoundary
            : 0;
    if (hint != _localScrollBoundary) {
      setState(() => _localScrollBoundary = hint);
    }
    if (notification is ScrollEndNotification) _localUserScrolling = false;
    return false;
  }

  Widget _localPager(LocalBoardGamesSource source, String? selection) {
    final page = _localPage(source, selection);
    final provider = localBoardGamesPageProvider((source: source, page: page));
    final value = ref.watch(provider);
    final scope = (source: source, selection: selection, page: page);
    if (_localPagerScope != scope) {
      // A different source/selection is not a continuation of a pager click.
      if (_localPagerScope?.source != source ||
          _localPagerScope?.selection != selection) {
        _localPendingEntryBottom = null;
      }
      _localPagerScope = scope;
      _localScrollBoundary = 0;
      _localUserScrolling = false;
    }
    if (!value.isLoading &&
        !value.hasError &&
        _localPendingEntryBottom != null) {
      final bottom = _localPendingEntryBottom!;
      _localPendingEntryBottom = null;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted ||
            _localPagerScope != scope ||
            !_scrollController.hasClients) {
          return;
        }
        final position = _scrollController.position;
        _scrollController.jumpTo(
          bottom ? position.maxScrollExtent : position.minScrollExtent,
        );
      });
    }
    void move(int target) {
      // Guard the callback too: two clicks can arrive before the next frame.
      if (_localPage(source, selection) != page ||
          ref.read(provider).isLoading) {
        return;
      }
      setState(() {
        _localPendingEntryBottom =
            target == page - 1 && _localScrollBoundary == -1;
        _localScrollBoundary = 0;
        _localUserScrolling = false;
        _localPages[source] = (selection: selection, page: target);
      });
    }

    Widget button(String label, int target, bool enabled, {IconData? icon}) =>
        DesktopTooltip(
          message: '$label page',
          child: FButton.raw(
            key: ValueKey('local-page-$label'),
            style: FButtonStyle.ghost(),
            onPress: enabled && !value.isLoading ? () => move(target) : null,
            child: SizedBox(
              height: 34,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 5),
                child: Center(
                  child:
                      icon != null
                          ? Icon(icon, size: 16, semanticLabel: '$label page')
                          : Text(
                            label,
                            style: TextStyle(
                              fontSize: 11,
                              color:
                                  enabled &&
                                          !value.isLoading &&
                                          ((label == 'Next' &&
                                                  _localScrollBoundary == 1) ||
                                              (label == 'Previous' &&
                                                  _localScrollBoundary == -1))
                                      ? context.chessColors.accent
                                      : null,
                            ),
                          ),
                ),
              ),
            ),
          ),
        );
    return Container(
      key: const ValueKey('local-page-footer'),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: context.chessColors.divider)),
      ),
      child: Column(
        children: [
          if (value.hasError)
            FButton.raw(
              style: FButtonStyle.ghost(),
              onPress: () => ref.invalidate(provider),
              child: const Padding(
                padding: EdgeInsets.all(8),
                child: Text(
                  'Could not load page · Retry',
                  style: TextStyle(fontSize: 11),
                ),
              ),
            ),
          Row(
            children: [
              button('First', 0, page > 0, icon: Icons.first_page),
              button('Previous', page - 1, page > 0),
              Expanded(
                child: Center(
                  child: Text(
                    value.isLoading
                        ? 'Loading…'
                        : 'Page ${page + 1} / ${source.lastPage + 1}',
                    maxLines: 1,
                    style: const TextStyle(
                      fontSize: 11,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              ),
              button('Next', page + 1, page < source.lastPage),
              button(
                'Last',
                source.lastPage,
                page < source.lastPage,
                icon: Icons.last_page,
              ),
            ],
          ),
        ],
      ),
    );
  }

  /// Lazily renders the round-grouped rail (event/favorites kinds).
  ///
  /// Uses [ListView.builder] so a tournament round with an arbitrary number
  /// of boards (a big open can publish hundreds) only instantiates the
  /// round sections near the viewport instead of building every section up
  /// front. Entries are built lazily, so a rebuild constructs widgets only for
  /// the rows the viewport actually mounts. Trailing pagination/loading
  /// affordances are appended after the round sections.
  Widget _buildRoundGroupsList({
    required bool searching,
    required List<_EventRoundGroup> roundGroups,
    required Map<String, _EventRoundExpansionKey> expansionKeys,
    required Map<String, bool> expandedByGroup,
    required String? selectedGameId,
    required Map<String, LiveGamesBatchKey> railBatchKeyByGameId,
    required bool streaming,
    required List<TournamentGameSummary> eventGames,
    required List<TournamentGameSummary> orderedGames,
    required _ResolvedEventGames resolved,
    required BoardTabGameArgs? effectiveArgs,
    required bool showBoardColumn,
    required bool liveFirst,
    required Set<String> liveRoundIds,
    required BoardTabGamesContinuation? activeContinuation,
    required bool isEventRail,
    required String expandedRoundScope,
    required Set<String> expandedRoundIds,
    required EventRailSmartMatchupExpansionState matchupExpansionState,
    required Map<String, bool> defaultExpandedByMatchupId,
    required _EventRailWindow? eventWindow,
    required bool hasEventRailPagination,
    required EventRailRoundLoad Function(List<String> roundIds) roundLoad,
    required bool onScreen,
    required EventRailGamesNotifier? rail,
    required bool isLoadingMoreContinuation,
    required bool continuationHasMore,
    required String? continuationLoadError,
  }) {
    final selectedRowKey =
        (_highlightedGameId ?? selectedGameId) == null
            ? null
            : _rowKeyFor(_highlightedGameId ?? selectedGameId!);
    // Entries are cached across rebuilds and reused by CONTENT identity.
    //
    // This is the Flutter side of `memo(RoundGameRowImpl, railRowEqual)`: web
    // holds the row handlers in refs because "the owner hands in fresh arrows on
    // every render ... with unstable handlers the memo never held: one move
    // repainted every mounted row" (RoundGamesList.tsx:396-409,
    // RoundGameRow.tsx:294-312). Flutter cannot memoize a widget by hand, but an
    // element whose incoming widget is IDENTICAL is not rebuilt at all
    // (`Element.updateChild` short-circuits on `child.widget == newWidget`), so
    // handing back the same widget instance while an entry's content is
    // unchanged is the faithful equivalent — and it matters far more here than
    // on the web: each rail chunk is an intrinsic-width [Table], so rebuilding
    // one dirties its layout and re-measures every cell in it.
    final entries = <_RailEntry>[];
    final entryIds = <String>{};
    _RailEntry entry({
      required String id,
      Object? signature,
      required Widget Function() build,
    }) {
      entryIds.add(id);
      final cached = signature == null ? null : _railEntryCache[id];
      if (cached != null && cached.signature == signature) {
        entries.add(cached);
        return cached;
      }
      final created = _RailEntry(
        key: ValueKey<String>(id),
        signature: signature,
        build: build,
      );
      if (signature == null) {
        _railEntryCache.remove(id);
      } else {
        _railEntryCache[id] = created;
      }
      entries.add(created);
      return created;
    }

    // Row callbacks read these AT INVOKE TIME, so a cached row widget never acts
    // on the values it closed over. Same reason the web rail keeps
    // `onSelectRef.current = onSelect` (RoundGamesList.tsx:403).
    _railLatestOrderedGames = orderedGames;
    if (isEventRail && onScreen && !searching && rail != null) {
      final openRoundIds = {
        for (final group in roundGroups)
          if (expandedByGroup[group.id] == true) ...group.catalogRoundIds,
      };
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) rail.setOpenRounds(openRoundIds);
      });
    }
    _railLatestScopeGames = eventGames;
    _railLatestArgs = effectiveArgs;
    _railLatestKind = resolved.kind;
    _railLatestTitle = resolved.title;
    _railLatestLiveBatchKeys =
        streaming ? railBatchKeyByGameId : const <String, LiveGamesBatchKey>{};
    const rowChunkSize = 24;
    final allMatchupIds = <String>[
      for (final group in roundGroups)
        for (final segment in group.segments ?? const <_EventRoundSegment>[])
          if (segment.title != null) _eventRailMatchupId(group, segment),
    ];
    final allMatchupsExpanded = allMatchupIds.every(
      (id) => eventRailResolveMatchupExpanded(
        state: matchupExpansionState,
        matchupId: id,
        defaultExpanded: defaultExpandedByMatchupId[id] ?? true,
      ),
    );
    for (var groupIndex = 0; groupIndex < roundGroups.length; groupIndex++) {
      final group = roundGroups[groupIndex];
      final expansionKey = expansionKeys[group.id]!;
      final expanded = expandedByGroup[group.id] == true;
      entry(
        id: 'rail-header-${group.id}',
        build:
            () => _EventRoundHeaderItem(
              group: group,
              expanded: expanded,
              allMatchupsExpanded: allMatchupsExpanded,
              onToggleAllMatchups:
                  isEventRail &&
                          !searching &&
                          groupIndex == 0 &&
                          allMatchupIds.isNotEmpty
                      ? () {
                        ref
                            .read(
                              _eventRailMatchupExpansionProvider(
                                expandedRoundScope,
                              ).notifier,
                            )
                            .state = eventRailToggleAllMatchups(
                          state: matchupExpansionState,
                          defaultExpandedByMatchupId:
                              defaultExpandedByMatchupId,
                        );
                      }
                      : null,
              live: liveRoundIds.contains(group.id),
              reserveMatchupSlot:
                  isEventRail &&
                  !searching &&
                  groupIndex > 0 &&
                  allMatchupIds.isNotEmpty,
              onToggle:
                  searching
                      ? null
                      : () {
                        if (isEventRail) {
                          final nextExpandedRoundIds = <String>{
                            ...expandedRoundIds,
                          };
                          if (expanded) {
                            nextExpandedRoundIds.remove(group.id);
                            _userCollapsedRoundIds.add(group.id);
                          } else {
                            nextExpandedRoundIds.add(group.id);
                            _userCollapsedRoundIds.remove(group.id);
                          }
                          ref
                              .read(
                                _eventRailExpandedRoundsProvider(
                                  expandedRoundScope,
                                ).notifier,
                              )
                              .state = Set<String>.unmodifiable(
                            nextExpandedRoundIds,
                          );
                          return;
                        }
                        ref
                            .read(
                              _eventRoundExpandedProvider(
                                expansionKey,
                              ).notifier,
                            )
                            .state = !expanded;
                      },
            ),
      );
      if (expanded) {
        final roundIds = group.catalogRoundIds;
        final load =
            isEventRail && group.games.isEmpty
                ? roundLoad(roundIds)
                : EventRailRoundLoad.loaded;
        if (load != EventRailRoundLoad.loaded) {
          entry(
            id: 'rail-empty-${group.id}',
            build:
                () => _EmptyEventRoundStatusRow(
                  // Nothing is called empty before the server has said so.
                  loading:
                      load == EventRailRoundLoad.loading ||
                      load == EventRailRoundLoad.unasked,
                  failed: load == EventRailRoundLoad.failed,
                  upcoming: group.status == RoundStatus.upcoming,
                  onRefresh:
                      roundIds.isNotEmpty && rail != null
                          ? () => unawaited(rail.rereadRounds(roundIds))
                          : null,
                ),
          );
        }
        for (final segment in group.displaySegments) {
          final matchupId = _eventRailMatchupId(group, segment);
          final segmentExpanded =
              segment.title == null ||
              eventRailResolveMatchupExpanded(
                state: matchupExpansionState,
                matchupId: matchupId,
                defaultExpanded: defaultExpandedByMatchupId[matchupId] ?? true,
              );
          if (segment.title != null) {
            entry(
              id: 'rail-label-$matchupId',
              build:
                  () => Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: _EventMatchupHeader(
                      title: segment.title!,
                      score: segment.score,
                      expanded: segmentExpanded,
                      onToggle: () {
                        ref
                            .read(
                              _eventRailMatchupExpansionProvider(
                                expandedRoundScope,
                              ).notifier,
                            )
                            .state = eventRailToggleSingleMatchup(
                          state: matchupExpansionState,
                          matchupId: matchupId,
                          currentlyExpanded: segmentExpanded,
                        );
                      },
                    ),
                  ),
            );
          }
          if (!segmentExpanded) continue;
          final segmentGames = _segmentGamesForDisplay(
            segment,
            liveFirst: liveFirst,
            eventRound: isEventRail,
          );
          final runs = _railTimeControlRuns(
            segmentGames,
            _railMatchTimeControlSegments(segment),
          );
          for (final run in runs) {
            final runSegment = run.segment;
            if (runSegment != null) {
              entry(
                id: 'rail-tc-$matchupId-${runSegment.firstGame}',
                build: () => MatchSegmentDivider(segment: runSegment),
              );
            }
            for (
              var start = run.start;
              start < run.end;
              start += rowChunkSize
            ) {
              final end = math.min(start + rowChunkSize, run.end);
              final chunk = segmentGames.sublist(start, end);
              final matchPlayAnchors = segment.matchPlayAnchors;
              final topPadding =
                  runSegment != null && start == run.start
                      ? 3.0
                      : start == 0
                      ? 5.0
                      : 0.0;
              entry(
                id: 'rail-chunk-$matchupId-$start',
                signature: _RailChunkSignature(
                  tabId: widget.tabId,
                  groupId: matchupId,
                  kind: resolved.kind,
                  start: start,
                  games: chunk,
                  showBoardColumn: showBoardColumn,
                  selectedGameId: selectedGameId,
                  highlightedGameId: _highlightedGameId,
                  highlightedGameIds: _highlightedGameIds,
                  matchPlaySides: _matchPlaySidesSignature(
                    chunk,
                    matchPlayAnchors,
                  ),
                  topPadding: topPadding,
                ),
                build:
                    () => Padding(
                      padding: EdgeInsets.only(top: topPadding),
                      child: _EventRoundTable(
                        games: chunk,
                        matchPlayAnchors: matchPlayAnchors,
                        copyScopeGamesOf: () => _railLatestScopeGames,
                        selectedGameId: selectedGameId,
                        selectedGameIds: _highlightedGameIds,
                        highlightedGameId: _highlightedGameId,
                        selectedRowKey:
                            chunk.any(
                                  (game) =>
                                      game.id ==
                                      (_highlightedGameId ?? selectedGameId),
                                )
                                ? selectedRowKey
                                : null,
                        liveBatchKeyByGameId: railBatchKeyByGameId,
                        showBoardColumn: showBoardColumn,
                        onHighlightGame: _highlightGame,
                        onRangeHighlightGame:
                            (game) => _highlightGameRange(
                              _railLatestOrderedGames,
                              game,
                              fallbackAnchorGameId: selectedGameId,
                            ),
                        onOpenGame: (
                          game, {
                          required bool inNewTab,
                          bool inNewWindow = false,
                          bool focus = true,
                        }) async {
                          await _openEventGame(
                            ref: ref,
                            context: context,
                            container: ProviderScope.containerOf(
                              context,
                              listen: false,
                            ),
                            kind: _railLatestKind,
                            game: _eventSummaryWithCurrentLiveUpdate(
                              ref,
                              game,
                              _railLatestLiveBatchKeys[game.id],
                            ),
                            eventGames: _railLatestScopeGames,
                            tournamentTitle: _railLatestTitle,
                            activeArgs: _railLatestArgs,
                            inNewTab: inNewTab,
                            inNewWindow: inNewWindow,
                            focus: focus,
                          );
                        },
                        onInsertGame:
                            (game) => _insertEventGame(
                              ref: ref,
                              game: game,
                              tournamentTitle: _railLatestTitle,
                              activeArgs: _railLatestArgs,
                            ),
                        onCopyGames:
                            (games) => _copyEventGameSummariesAsPgn(
                              context: context,
                              ref: ref,
                              games: games,
                              activeArgs: _railLatestArgs,
                            ),
                      ),
                    ),
              );
            }
          }
        }
      }
      entry(id: 'rail-gap-${group.id}', build: () => const SizedBox(height: 5));
    }

    if (!searching &&
        (activeContinuation != null || hasEventRailPagination) &&
        (isLoadingMoreContinuation ||
            continuationHasMore ||
            continuationLoadError != null)) {
      entry(
        id: 'rail-pagination',
        build:
            () => _GamesPaginationSection(
              isLoading: isLoadingMoreContinuation,
              error: continuationLoadError,
            ),
      );
    }
    if (resolved.isLoading) {
      entry(id: 'rail-loading', build: () => const _EventGamesLoadingSection());
    }
    // Entries whose round is no longer rendered drop out of the cache.
    _railEntryCache.removeWhere((id, _) => !entryIds.contains(id));

    // Hiding the Board tab keeps the list, its rows and its scroll position.
    // [_RailLiveScope] reaches every mounted row, those kept outside the
    // viewport too, and ends its live subscription.
    return Scrollbar(
      controller: _scrollController,
      // The rail is taller than its viewport on any real event (Round 1 and
      // the next rounds sit below the fold). Without a persistent thumb the
      // list looked like it ended at the last visible round.
      thumbVisibility: true,
      interactive: true,
      thickness: 5,
      radius: const Radius.circular(3),
      // The explicit thumb above replaces the platform's automatic desktop
      // scrollbar; without this the rail paints two thumbs on one track.
      child: ScrollConfiguration(
        behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
        child: NotificationListener<UserScrollNotification>(
          onNotification: (notification) {
            if (notification.direction != ScrollDirection.idle) {
              _userScrolledSelectionKey = _lastScrollSelectionKey;
            }
            return false;
          },
          child: _RailLiveScope(
            streaming: streaming,
            eventTourIds: {
              if (_railLatestArgs?.eventGamesKey?.tourId case final tourId?)
                tourId,
              if (_railLatestArgs?.sourceGame?.tourId case final tourId?)
                tourId,
            },
            child: ListView.builder(
              controller: _scrollController,
              physics: const DesktopScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(12, 6, 12, 10),
              itemCount: entries.length,
              itemBuilder: (context, index) {
                // An entry hands back the SAME widget instance while its
                // content is unchanged, and the delegate's element keeps it.
                return entries[index].widget;
              },
            ),
          ),
        ),
      ),
    );
  }
}

@visibleForTesting
List<TournamentGameSummary> eventRailGamesForCopy({
  required List<TournamentGameSummary> orderedGames,
  required Set<String> selectedIds,
  required String? highlightedGameId,
  required String? selectedGameId,
  TournamentGameSummary? fallbackGame,
}) {
  if (orderedGames.isEmpty) {
    return fallbackGame == null
        ? const <TournamentGameSummary>[]
        : <TournamentGameSummary>[fallbackGame];
  }

  if (selectedIds.isNotEmpty) {
    final selected = orderedGames
        .where((game) => selectedIds.contains(game.id))
        .toList(growable: false);
    if (selected.isNotEmpty) return selected;
  }

  final activeId = highlightedGameId ?? selectedGameId ?? fallbackGame?.id;
  if (activeId != null && activeId.isNotEmpty) {
    final active = orderedGames.where((game) => game.id == activeId).toList();
    if (active.isNotEmpty) return <TournamentGameSummary>[active.first];
  }

  return fallbackGame == null
      ? const <TournamentGameSummary>[]
      : <TournamentGameSummary>[fallbackGame];
}

Future<int> _copyEventGameSummariesAsPgn({
  required BuildContext context,
  required WidgetRef ref,
  required List<TournamentGameSummary> games,
  required BoardTabGameArgs? activeArgs,
}) async {
  if (games.isEmpty) {
    showDesktopToast(context, 'Nothing to copy.', error: true);
    return 0;
  }
  if ((activeArgs?.accessContext?.isCollectionContent ?? false) &&
      activeArgs?.allowGameCopy != true) {
    showDesktopToast(context, "Games in a collection can't be copied.");
    return 0;
  }
  if (!await ensureWebPgnAccess(context, importing: false)) return 0;
  if (!context.mounted) return 0;
  // Denied => no PGN is resolved or fetched for any of the games.
  if (!await admitEventRailCopy(
        ProviderScope.containerOf(context, listen: false),
        activeArgs: activeArgs,
        games: games,
      ) ||
      !context.mounted) {
    return 0;
  }

  final pgns = <String>[];
  var skipped = 0;
  var withheld = 0;
  Object? localReadError;
  final container = ProviderScope.containerOf(context, listen: false);
  final fromCollection =
      activeArgs?.accessContext?.isCollectionContent ?? false;
  for (final game in games) {
    // Each collection game carries what its own copy level lets out
    // (CONTRACT §10): nothing at `none`, the moves only at `moves`.
    final level =
        fromCollection
            ? activeArgs!.copyLevelForGame(game.id)
            : CollectionCopyLevel.full;
    if (level == CollectionCopyLevel.none) {
      withheld += 1;
      continue;
    }
    try {
      final pgn = await resolveEventGameSummaryPgn(
        container,
        game,
        activeArgs: activeArgs,
      );
      if (pgn != null && pgnHasMoves(pgn)) {
        pgns.add(collectionCopyPgn(pgn.trim(), level).trim());
      } else {
        skipped += 1;
      }
    } catch (error) {
      localReadError ??= error;
      skipped += 1;
    }
  }

  if (!context.mounted) return 0;
  if (pgns.isEmpty) {
    showDesktopToast(
      context,
      localReadError != null
          ? localPgnOpenErrorMessage(localReadError)
          : withheld > 0 && skipped == 0
          ? withheld == 1
              ? "This game can't be copied."
              : "These games can't be copied."
          : 'No PGN with moves to copy.',
      error: true,
    );
    return 0;
  }

  await Clipboard.setData(
    ClipboardData(text: toExternalCompatiblePgn(pgns.join('\n\n'))),
  );
  if (!context.mounted) return pgns.length;
  final count = pgns.length;
  final suffix = [
    if (skipped > 0) '$skipped skipped without moves',
    if (withheld > 0) "$withheld that can't be copied left out",
  ].join(', ');
  showDesktopToast(
    context,
    'Copied $count ${count == 1 ? 'game' : 'games'} as PGN'
    '${suffix.isEmpty ? '' : ' ($suffix)'}.',
  );
  return count;
}

/// Local rail rows only retain headers. Resolve their verified source record
/// through the same reader as opening a game, before considering inline data.
/// A failed local read must never fall through to an unrelated remote id.
@visibleForTesting
Future<String?> resolveEventGameSummaryPgn(
  ProviderContainer container,
  TournamentGameSummary game, {
  BoardTabGameArgs? activeArgs,
}) async {
  if (game.localPgnSource != null) {
    var localGame = game;
    final source = activeArgs?.databaseGamesContinuation?.argument;
    if (source is LocalBoardGamesSource) {
      localGame = await source.prepareSelection(
        container.read(localChessDatabaseRepositoryProvider),
        localGame,
      );
    }
    final hydrated = await container.read(retainedLocalPgnHydratorProvider)(
      localGame,
    );
    return hydrated.pgn?.trim();
  }
  final direct = game.pgn?.trim();
  if (direct != null && direct.isNotEmpty && pgnHasMoves(direct)) return direct;

  final id = game.id.trim();
  if (id.isEmpty) return null;

  try {
    final supabasePgn = await container
        .read(gameRepositoryProvider)
        .getGamePgn(id);
    if (supabasePgn != null && pgnHasMoves(supabasePgn)) {
      return supabasePgn.trim();
    }
  } catch (_) {}

  try {
    final fullGame = await container
        .read(gamebaseRepositoryProvider)
        .getGameWithPgn(id);
    final pgn = fullGame?.pgn;
    if (pgn != null && pgnHasMoves(pgn)) return pgn.trim();
    final built = buildPgnFromGamebaseData(fullGame?.data);
    if (built != null && pgnHasMoves(built)) return built.trim();
  } catch (_) {}

  return null;
}

/// Switches the active board tab to the game offset by [delta] (e.g. -1 for
/// the previous game, +1 for the next) within the side-pane list resolved
/// for the active tab. No-op when the list is empty, the delta would land
/// out of bounds, or the active tab has no resolvable list.
///
/// Used by the board pane's keyboard layer to drive Cmd/Ctrl+↑/↓ without
/// duplicating the round-grouping or open-game wiring lived in this file.
final Map<String, Future<void>> _eventNavigationTailByTabId =
    <String, Future<void>>{};

Future<void> navigateActiveEventGame(
  WidgetRef ref, {
  required BuildContext context,
  required int delta,
  bool liveOnly = false,
  String? expectedGameId,
}) async {
  if (delta == 0) return;

  final activeTabId = ref.read(desktopTabsProvider).activeId;
  if (activeTabId == null) return;

  final ownerContainer = ProviderScope.containerOf(context, listen: false);
  // The URL, the picker and a swipe can all replace the game on the SAME
  // tab. A delayed swipe must not advance the newly selected game again.
  final phone = isCompactWebLayout(context);
  String? selection() => _selectedGameIdForArgs(
    ownerContainer.read(boardTabGameArgsByTabIdProvider)[activeTabId],
  );
  final originalId = phone ? selection() : null;
  var leftOwner = false;
  bool ownsNavigation() => !leftOwner && (!phone || selection() == originalId);
  final ownership = ownerContainer.listen(desktopTabsProvider, (
    previous,
    next,
  ) {
    if (next.activeId != activeTabId) leftOwner = true;
  });
  final previous = _eventNavigationTailByTabId[activeTabId];
  final turn = Completer<void>();
  final tail = turn.future;
  _eventNavigationTailByTabId[activeTabId] = tail;
  try {
    if (previous != null) await previous;
    // A queued repeat belongs to the tab that was active when the user pressed
    // the key. Do not mutate a retained background tab after focus moved.
    if (!context.mounted ||
        !ownsNavigation() ||
        ownerContainer.read(desktopTabsProvider).activeId != activeTabId) {
      return;
    }
    await _navigateActiveEventGameNow(
      ref,
      context: context,
      delta: delta,
      activeTabId: activeTabId,
      liveOnly: liveOnly,
      expectedGameId: expectedGameId,
      isCurrentOwner: ownsNavigation,
    );
  } finally {
    ownership.close();
    if (!turn.isCompleted) turn.complete();
    if (identical(_eventNavigationTailByTabId[activeTabId], tail)) {
      _eventNavigationTailByTabId.remove(activeTabId);
    }
  }
}

Future<void> _navigateActiveEventGameNow(
  WidgetRef ref, {
  required BuildContext context,
  required int delta,
  required String activeTabId,
  required bool liveOnly,
  String? expectedGameId,
  bool Function()? isCurrentOwner,
}) async {
  var activeArgs = _readNavigationBoardArgs(ref, activeTabId);
  var legacy = activeArgs == null ? ref.read(tournamentGamesProvider) : null;
  var rail = _resolveGameRail(activeArgs, legacy);
  var resolved = rail.resolve(
    _normalizeRailTab(ref.read(_gameRailTabProvider(activeTabId)), rail),
  );
  var navigationRoundCatalog = const <EventRailRoundMetadata>[];
  final eventKey = activeArgs?.eventGamesKey;
  if ((resolved == null || resolved.games.isEmpty) &&
      eventKey != null &&
      activeArgs?.eventPlayerScope == null) {
    // The games list is collapsed, so nothing has loaded this event's games
    // yet; load them here so Cmd/Ctrl+Up/Down works without opening it.
    final provider = eventRailGamesProvider(
      EventRailGamesProviderKey(ownerId: activeTabId, eventKey: eventKey),
    );
    // Held until the games are read below, or the provider would dispose.
    final hold = ref.listenManual(provider, (_, _) {});
    try {
      await ref.read(provider.future);
      if (!context.mounted || isCurrentOwner?.call() == false) return;
      activeArgs = _readNavigationBoardArgs(ref, activeTabId);
      legacy = activeArgs == null ? ref.read(tournamentGamesProvider) : null;
      rail = _resolveGameRail(activeArgs, legacy);
      resolved = rail.resolve(
        _normalizeRailTab(ref.read(_gameRailTabProvider(activeTabId)), rail),
      );
    } catch (_) {
      return;
    } finally {
      hold.close();
    }
  }
  if (resolved == null || resolved.games.isEmpty) return;

  // A keyed event rail may still be publishing its initial bounded page.
  final localSource = activeArgs?.databaseGamesContinuation?.argument;
  if (resolved.kind == _GameListKind.database &&
      localSource is LocalBoardGamesSource) {
    final owner = ref.read(boardTabGameArgsByTabIdProvider)[activeTabId];
    final rank = localSource.rankOf(activeArgs?.gameListSelectedId ?? '');
    if (rank == null) return;
    final next = rank + delta;
    if (next < 0 || next >= localSource.totalCount) return;
    try {
      final games = await localSource.page(
        ref.read(localChessDatabaseRepositoryProvider),
        next ~/ LocalBoardGamesSource.pageSize,
      );
      if (!context.mounted ||
          isCurrentOwner?.call() == false ||
          ref.read(desktopTabsProvider).activeId != activeTabId ||
          !identical(
            ref.read(boardTabGameArgsByTabIdProvider)[activeTabId],
            owner,
          )) {
        return;
      }
      await _openEventGame(
        ref: ref,
        context: context,
        kind: _GameListKind.database,
        game: games[next % LocalBoardGamesSource.pageSize],
        eventGames: games,
        tournamentTitle: resolved.title,
        activeArgs: activeArgs,
      );
    } catch (_) {
      if (context.mounted) {
        showDesktopToast(
          context,
          'Could not load the next game. Reopen the database to refresh it.',
          error: true,
        );
      }
    }
    return;
  }

  // A keyed event rail may still be publishing its initial bounded page.
  // Await that provider only when the Event list is actually selected; Source
  // navigation must never wake an unrelated tournament session.
  final initialEventKey = activeArgs?.eventGamesKey;
  if (resolved.kind == _GameListKind.event && initialEventKey != null) {
    final provider = eventRailGamesProvider(
      EventRailGamesProviderKey(
        ownerId: activeTabId,
        eventKey: initialEventKey,
      ),
    );
    if (ref.read(provider).valueOrNull == null) {
      await ref.read(provider.future);
      if (!context.mounted || isCurrentOwner?.call() == false) return;
      activeArgs = _readNavigationBoardArgs(ref, activeTabId);
      legacy = activeArgs == null ? ref.read(tournamentGamesProvider) : null;
      rail = _resolveGameRail(activeArgs, legacy);
      resolved = rail.resolve(
        _normalizeRailTab(ref.read(_gameRailTabProvider(activeTabId)), rail),
      );
      if (resolved == null || resolved.games.isEmpty) return;
    }

    // The provider seed is a union of canonical page zero and a bounded window
    // around the selected board. Best-effort: re-center within a round or
    // demand-hydrate lightweight metadata at a cross-round edge so a sparse
    // union does not skip boards. Do not hard-abort when hydration cannot run
    // (inactive / disposed rail, network failure, true event edge): the
    // already-resolved ordered list still supports prev/next when a neighbor
    // is already in memory. Index navigation below is a no-op at list edges.
    final notifier = ref.read(provider.notifier);
    notifier.updateSelection(initialEventKey);
    await notifier.ensureNavigationAdjacency(delta);
    if (!context.mounted || isCurrentOwner?.call() == false) return;
    navigationRoundCatalog =
        ref.read(provider).valueOrNull?.roundCatalog ??
        const <EventRailRoundMetadata>[];
    activeArgs = _readNavigationBoardArgs(ref, activeTabId);
    legacy = activeArgs == null ? ref.read(tournamentGamesProvider) : null;
    rail = _resolveGameRail(activeArgs, legacy);
    resolved = rail.resolve(
      _normalizeRailTab(ref.read(_gameRailTabProvider(activeTabId)), rail),
    );
    if (resolved == null || resolved.games.isEmpty) return;
  }

  var navigation = _navigationOrdering(
    resolved,
    activeArgs,
    roundCatalog: navigationRoundCatalog,
    knockoutEvent: _eventRailMatchPlayKnockoutFor(
      ref,
      activeArgs,
      resolved.games,
    ),
  );
  var orderedGames =
      liveOnly
          ? navigation.orderedGames
              .where((game) => game.status == GameStatus.ongoing)
              .toList(growable: false)
          : navigation.orderedGames;
  var groupsForOrdering = navigation.groups;
  if (orderedGames.isEmpty) return;

  var currentIdx = _navigationSelectedIndex(resolved, orderedGames);
  var nextIdx = _navigationNextIndex(
    currentIndex: currentIdx,
    gameCount: orderedGames.length,
    delta: delta,
  );

  // Demand-load one adjacent metadata page when the current selection sits
  // at the loaded boundary. This crosses normal page boundaries without
  // starting the legacy all-games provider or fetching the entire event in a
  // single key press.
  final boundaryEventKey = activeArgs?.eventGamesKey;
  if (nextIdx == currentIdx &&
      resolved.kind == _GameListKind.event &&
      boundaryEventKey != null) {
    final provider = eventRailGamesProvider(
      EventRailGamesProviderKey(
        ownerId: activeTabId,
        eventKey: boundaryEventKey,
      ),
    );
    final providerState = ref.read(provider).valueOrNull;
    if (providerState?.hasMore == true &&
        await ref.read(provider.notifier).loadMore()) {
      if (!context.mounted || isCurrentOwner?.call() == false) return;
      activeArgs = _readNavigationBoardArgs(ref, activeTabId);
      rail = _resolveGameRail(activeArgs, null);
      resolved = rail.resolve(
        _normalizeRailTab(ref.read(_gameRailTabProvider(activeTabId)), rail),
      );
      if (resolved == null || resolved.games.isEmpty) return;
      navigationRoundCatalog =
          ref.read(provider).valueOrNull?.roundCatalog ??
          navigationRoundCatalog;
      navigation = _navigationOrdering(
        resolved,
        activeArgs,
        roundCatalog: navigationRoundCatalog,
        knockoutEvent: _eventRailMatchPlayKnockoutFor(
          ref,
          activeArgs,
          resolved.games,
        ),
      );
      orderedGames =
          liveOnly
              ? navigation.orderedGames
                  .where((game) => game.status == GameStatus.ongoing)
                  .toList(growable: false)
              : navigation.orderedGames;
      groupsForOrdering = navigation.groups;
      currentIdx = _navigationSelectedIndex(resolved, orderedGames);
      nextIdx = _navigationNextIndex(
        currentIndex: currentIdx,
        gameCount: orderedGames.length,
        delta: delta,
      );
    }
  } else if (delta > 0 && nextIdx == currentIdx && activeArgs != null) {
    final boundaryContinuation = _continuationForKind(
      activeArgs,
      resolved.kind,
    );
    if (boundaryContinuation != null &&
        boundaryContinuation.kind != BoardTabGamesContinuationKind.localPgn) {
      for (
        var attempt = 0;
        attempt < _kMaxContinuationBoundaryPages && nextIdx == currentIdx;
        attempt++
      ) {
        if (boundaryContinuation.kind ==
                BoardTabGamesContinuationKind.reports &&
            boundaryContinuation.argument is ReportsQuery) {
          final key = boundaryContinuation.argument! as ReportsQuery;
          if (ref.read(reportsFeedProvider(key)).isLoading) {
            await ref.read(reportsFeedProvider(key).notifier).waitForInFlight();
            if (!context.mounted || isCurrentOwner?.call() == false) return;
            activeArgs = _readNavigationBoardArgs(ref, activeTabId);
            rail = _resolveGameRail(activeArgs, null);
            final refreshed = rail.resolve(
              _normalizeRailTab(
                ref.read(_gameRailTabProvider(activeTabId)),
                rail,
              ),
            );
            if (refreshed == null || refreshed.games.isEmpty) return;
            resolved = refreshed;
            navigation = _navigationOrdering(
              resolved,
              activeArgs,
              roundCatalog: navigationRoundCatalog,
              knockoutEvent: _eventRailMatchPlayKnockoutFor(
                ref,
                activeArgs,
                resolved.games,
              ),
            );
            orderedGames =
                liveOnly
                    ? navigation.orderedGames
                        .where((game) => game.status == GameStatus.ongoing)
                        .toList(growable: false)
                    : navigation.orderedGames;
            groupsForOrdering = navigation.groups;
            currentIdx = _navigationSelectedIndex(resolved, orderedGames);
            nextIdx = _navigationNextIndex(
              currentIndex: currentIdx,
              gameCount: orderedGames.length,
              delta: delta,
            );
            if (nextIdx != currentIdx) break;
          }
        }
        if (!_canLoadMoreContinuation(ref.read, boundaryContinuation)) break;
        await _loadMoreContinuation(ref, boundaryContinuation);
        if (!context.mounted || isCurrentOwner?.call() == false) return;
        activeArgs = _readNavigationBoardArgs(ref, activeTabId);
        rail = _resolveGameRail(activeArgs, null);
        final refreshed = rail.resolve(
          _normalizeRailTab(ref.read(_gameRailTabProvider(activeTabId)), rail),
        );
        if (refreshed == null || refreshed.games.isEmpty) return;
        resolved = refreshed;
        navigation = _navigationOrdering(
          resolved,
          activeArgs,
          roundCatalog: navigationRoundCatalog,
          knockoutEvent: _eventRailMatchPlayKnockoutFor(
            ref,
            activeArgs,
            resolved.games,
          ),
        );
        orderedGames =
            liveOnly
                ? navigation.orderedGames
                    .where((game) => game.status == GameStatus.ongoing)
                    .toList(growable: false)
                : navigation.orderedGames;
        groupsForOrdering = navigation.groups;
        currentIdx = _navigationSelectedIndex(resolved, orderedGames);
        nextIdx = _navigationNextIndex(
          currentIndex: currentIdx,
          gameCount: orderedGames.length,
          delta: delta,
        );
      }
    }
  }
  if (resolved == null || orderedGames.isEmpty || nextIdx == currentIdx) return;

  final preserveEventInputOrder =
      resolved.kind == _GameListKind.event &&
      preserveTournamentEventInputOrder(activeArgs, resolved.games);

  final nextGame = orderedGames[nextIdx];
  if (!context.mounted || isCurrentOwner?.call() == false) return;
  // A hydration or live reorder must not swap out the previewed game.
  if (expectedGameId != null && nextGame.id != expectedGameId) return;

  // The round/day section containing the next game may have been collapsed by
  // the user. Add it to the Event rail's independent expansion set so keyboard
  // navigation reveals the row without collapsing any other open round.
  if (resolved.kind == _GameListKind.event) {
    final roundKey = _roundKeyResolverFor(resolved.games)(nextGame);
    final displayGroups = _buildRoundGroups(
      resolved.games,
      groupByRound: true,
      preserveInputOrder: preserveEventInputOrder,
      knockoutEvent: _eventRailMatchPlayKnockoutFor(
        ref,
        activeArgs,
        resolved.games,
      ),
    );
    final orderedRoundIds = <String>[
      for (final group in displayGroups) group.id,
    ];
    final expansionScope =
        '$activeTabId:${activeArgs?.eventGamesKey?.tourId.trim() ?? resolved.title}';
    final expansionProvider = _eventRailExpandedRoundsProvider(expansionScope);
    final expandedRoundIds = eventRailExpandedRoundIdsAfterNavigation(
      stored: ref.read(expansionProvider),
      orderedRoundIds: orderedRoundIds,
      destinationRoundId: roundKey,
    );
    ref.read(expansionProvider.notifier).state = expandedRoundIds;
  } else if (resolved.kind == _GameListKind.favorites) {
    final bucket = nextGame.lastMoveTime ?? nextGame.startsAt;
    final dayKey =
        bucket == null
            ? 'fav-day-0000-00-00'
            : 'fav-day-${DateFormat('yyyy-MM-dd').format(bucket)}';
    final expansionKey = (id: dayKey, initiallyExpanded: true);
    if (!ref.read(_eventRoundExpandedProvider(expansionKey))) {
      ref.read(_eventRoundExpandedProvider(expansionKey).notifier).state = true;
    }
  }

  final allGroupsForContext =
      resolved.kind == _GameListKind.favorites
          ? groupsForOrdering
          : _buildRoundGroups(
            resolved.games,
            groupByRound: resolved.kind == _GameListKind.event,
            preserveInputOrder: preserveEventInputOrder,
            knockoutEvent:
                resolved.kind == _GameListKind.event &&
                _eventRailMatchPlayKnockoutFor(ref, activeArgs, resolved.games),
          );
  final contextGames = allGroupsForContext
      .expand((round) => round.games)
      .toList(growable: false);

  if (!context.mounted) return;
  await _openEventGame(
    ref: ref,
    context: context,
    kind: resolved.kind,
    game: nextGame,
    eventGames:
        resolved.kind == _GameListKind.event ? contextGames : orderedGames,
    tournamentTitle: resolved.title,
    activeArgs: activeArgs,
  );
}

typedef _ReadGameList = T? Function<T>(ProviderBase<T> provider);

BoardTabGameArgs? _readNavigationBoardArgs(
  WidgetRef ref,
  String activeTabId, {
  bool cachedOnly = false,
}) {
  // A cancelled swipe must not start loading a tournament, player or
  // collection. The committed step can still request the missing page.
  T? read<T>(ProviderBase<T> provider) =>
      cachedOnly && !ref.exists(provider) ? null : ref.read(provider);

  final raw = ref.read(boardTabGameArgsByTabIdProvider)[activeTabId];
  if (raw == null) return null;
  final selectedGameId = _selectedGameIdForArgs(raw);

  List<TournamentGameSummary>? eventGames;
  final eventKey = raw.eventGamesKey;
  final playerScope = raw.eventPlayerScope;
  if (playerScope != null) {
    eventGames = _mergeEventPlayerGames(
      playerScope,
      raw.eventGames,
      read(
        eventPlayerBoardGamesProvider(
          eventPlayerBoardGamesKey(playerScope, activeTabId),
        ),
      )?.valueOrNull,
    );
  } else if (eventKey != null) {
    final fallbackRail = _resolveGameRail(raw, null);
    final selected =
        fallbackRail.isEmpty
            ? null
            : fallbackRail.resolve(
              _normalizeRailTab(
                ref.read(_gameRailTabProvider(activeTabId)),
                fallbackRail,
              ),
            );
    // With no rows of its own yet (opened from a link, games list closed),
    // the event rail provider is the only place this tab's games can be.
    if (selected?.kind == _GameListKind.event || fallbackRail.isEmpty) {
      final providerState =
          read(
            eventRailGamesProvider(
              EventRailGamesProviderKey(
                ownerId: activeTabId,
                eventKey: eventKey,
              ),
            ),
          )?.valueOrNull;
      if (providerState != null) {
        eventGames = _mergeFreshEventGameSummaries(
          raw.eventGames,
          providerState.games,
        );
      }
    }
  } else {
    eventGames = _readFreshTournamentEventGames(read, raw);
  }

  return raw.copyWith(
    routeGames: _readContinuationGames(
      read,
      raw.routeGamesContinuation,
      fallbackGames: raw.routeGames,
      selectedGameId: selectedGameId,
    ),
    eventGames:
        eventGames ??
        _readContinuationGames(
          read,
          raw.eventGamesContinuation,
          fallbackGames: raw.eventGames,
          selectedGameId: selectedGameId,
        ),
    databaseGames: _readContinuationGames(
      read,
      raw.databaseGamesContinuation,
      fallbackGames: raw.databaseGames,
      selectedGameId: selectedGameId,
    ),
  );
}

/// Combined and player-specific rails follow the source list, including its
/// stage blocks. Refreshes, rendered headers and prev/next use the same rule.
bool preserveTournamentEventInputOrder(
  BoardTabGameArgs? args,
  List<TournamentGameSummary> games,
) =>
    args?.viewSource == ChessboardView.playerProfile ||
    args?.eventPlayerScope != null ||
    hasCombinedTournamentSources(games.map((game) => game.tourId));

({List<_EventRoundGroup> groups, List<TournamentGameSummary> orderedGames})
_navigationOrdering(
  _ResolvedEventGames resolved,
  BoardTabGameArgs? activeArgs, {
  List<EventRailRoundMetadata> roundCatalog = const <EventRailRoundMetadata>[],
  bool knockoutEvent = false,
}) {
  final preserveEventInputOrder =
      resolved.kind == _GameListKind.event &&
      preserveTournamentEventInputOrder(activeArgs, resolved.games);
  final groups = switch (resolved.kind) {
    _GameListKind.favorites => _buildDateGroups(resolved.games),
    // Player-profile event rails mirror the source list's own ordering.
    _GameListKind.event when preserveEventInputOrder => _buildRoundGroups(
      resolved.games,
      groupByRound: true,
      preserveInputOrder: true,
    ),
    // Prev/next follows the same flattened order the user sees in the Event
    // rail, including the catalog's newest-first sequence.
    _GameListKind.event => _buildRoundGroups(
      resolved.games,
      groupByRound: true,
      roundCatalog: roundCatalog,
      knockoutEvent: knockoutEvent,
    ),
    _GameListKind.source || _GameListKind.database => _buildRoundGroups(
      resolved.games,
      groupByRound: false,
    ),
  };
  return (
    groups: groups,
    orderedGames: groups.expand((round) => round.games).toList(growable: false),
  );
}

int _navigationSelectedIndex(
  _ResolvedEventGames resolved,
  List<TournamentGameSummary> orderedGames,
) {
  final selectedId = resolved.selectedGameId;
  return selectedId == null
      ? -1
      : orderedGames.indexWhere((game) => game.id == selectedId);
}

int _navigationNextIndex({
  required int currentIndex,
  required int gameCount,
  required int delta,
}) {
  if (gameCount <= 0) return -1;
  final anchor =
      currentIndex >= 0 ? currentIndex : (delta > 0 ? -1 : gameCount);
  return (anchor + delta).clamp(0, gameCount - 1);
}

/// [holdEvent]: an event list of its own keeps its place without games.
_ResolvedGameRail _resolveGameRail(
  BoardTabGameArgs? activeArgs,
  TournamentGamesState? legacy, {
  bool holdEvent = false,
}) {
  _ResolvedEventGames? source;
  _ResolvedEventGames? event;

  final routeGames = activeArgs?.routeGames ?? const <TournamentGameSummary>[];
  if (routeGames.isNotEmpty) {
    final title = activeArgs?.routeTitle.trim() ?? '';
    source = _ResolvedEventGames(
      kind: _GameListKind.source,
      title: title.isNotEmpty ? title : 'Source',
      games: routeGames,
      selectedGameId: activeArgs?.gameListSelectedId ?? activeArgs?.gameId,
      isLoading: false,
    );
  }

  final databaseGames =
      activeArgs?.databaseGames ?? const <TournamentGameSummary>[];
  if (databaseGames.isNotEmpty) {
    final title = activeArgs?.databaseTitle.trim() ?? '';
    source = _ResolvedEventGames(
      kind: _GameListKind.database,
      title: title.isNotEmpty ? title : 'Database',
      games: databaseGames,
      selectedGameId: activeArgs?.gameListSelectedId ?? activeArgs?.gameId,
      isLoading: false,
    );
  }

  final argsGames = activeArgs?.eventGames ?? const <TournamentGameSummary>[];
  // A board tab opened from the Favorites pane carries `viewSource ==
  // ChessboardView.favScorecard`. In that case the rail should keep the
  // favorites context — group by date, not by tournament round, and never
  // fall back to the legacy single-tournament title.
  final isFavorites = activeArgs?.viewSource == ChessboardView.favScorecard;
  if (isFavorites && argsGames.isNotEmpty) {
    source = _ResolvedEventGames(
      kind: _GameListKind.favorites,
      title: 'Favorites',
      games: argsGames,
      selectedGameId: activeArgs?.gameListSelectedId ?? activeArgs?.gameId,
      isLoading: activeArgs?.eventGamesLoading ?? false,
    );
    return _ResolvedGameRail(source: source);
  }

  final held = holdEvent && activeArgs?.eventGamesKey != null;
  if (argsGames.isNotEmpty || activeArgs == null || held) {
    final games =
        argsGames.isNotEmpty || held
            ? argsGames
            : (legacy?.games ?? const <TournamentGameSummary>[]);
    if (games.isNotEmpty || held) {
      final argsTitle = activeArgs?.tournamentTitle.trim() ?? '';
      final legacyTitle = legacy?.tournamentTitle.trim() ?? '';
      event = _ResolvedEventGames(
        kind: _GameListKind.event,
        title: argsTitle.isNotEmpty ? argsTitle : legacyTitle,
        games: games,
        selectedGameId:
            activeArgs?.gameListSelectedId ??
            activeArgs?.gameId ??
            legacy?.activeGameId,
        isLoading: activeArgs?.eventGamesLoading ?? false,
        held: held,
      );
    }
  }

  return _ResolvedGameRail(source: source, event: event);
}

BoardTabGamesContinuation? _continuationForKind(
  BoardTabGameArgs args,
  _GameListKind kind,
) {
  return switch (kind) {
    _GameListKind.event => args.eventGamesContinuation,
    _GameListKind.favorites => args.eventGamesContinuation,
    _GameListKind.source => args.routeGamesContinuation,
    _GameListKind.database => args.databaseGamesContinuation,
  };
}

List<TournamentGameSummary> _fallbackGamesForKind(
  BoardTabGameArgs args,
  _GameListKind kind,
) {
  return switch (kind) {
    _GameListKind.event => args.eventGames,
    _GameListKind.favorites => args.eventGames,
    _GameListKind.source => args.routeGames,
    _GameListKind.database => args.databaseGames,
  };
}

String _eventRailStandingsTourId({
  required BoardTabGameArgs? activeArgs,
  required Iterable<TournamentGameSummary> games,
  String? keyedTourId,
}) {
  final keyed = keyedTourId?.trim() ?? '';
  if (keyed.isNotEmpty) return keyed;

  final sourceTourId = activeArgs?.sourceGame?.tourId.trim() ?? '';
  if (sourceTourId.isNotEmpty) return sourceTourId;

  final selectedId = _selectedGameIdForArgs(activeArgs);
  if (selectedId != null) {
    for (final game in games) {
      if (game.id == selectedId && game.tourId.trim().isNotEmpty) {
        return game.tourId.trim();
      }
    }
  }

  for (final game in games) {
    final tourId = game.tourId.trim();
    if (tourId.isNotEmpty) return tourId;
  }
  return '';
}

String? _selectedGameIdForArgs(BoardTabGameArgs? args) {
  final selected = args?.gameListSelectedId?.trim();
  if (selected != null && selected.isNotEmpty) return selected;

  final gameId = args?.gameId?.trim();
  return gameId == null || gameId.isEmpty ? null : gameId;
}

/// Returns one canonical tour id only when the tab carries an event context
/// for a single tournament. A Favorites tab deliberately uses `eventGames`
/// as a cross-event source list, so it must never be refreshed as though it
/// were one tournament rail.
String _eventTourIdForArgs(BoardTabGameArgs? args) {
  if (args?.eventPlayerScope != null) return '';
  if (args == null ||
      args.viewSource == ChessboardView.favScorecard ||
      args.eventGames.isEmpty) {
    return '';
  }

  if (hasCombinedTournamentSources(
    args.eventGames.map((game) => game.tourId),
  )) {
    return '';
  }
  final sourceTourId = args.sourceGame?.tourId.trim() ?? '';
  if (sourceTourId.isNotEmpty) return sourceTourId;

  final tourIds = <String>{
    for (final game in args.eventGames)
      if (game.tourId.trim().isNotEmpty) game.tourId.trim(),
  };
  return tourIds.length == 1 ? tourIds.single : '';
}

List<TournamentGameSummary>? _readFreshTournamentEventGames(
  _ReadGameList read,
  BoardTabGameArgs? activeArgs,
) {
  final tourId = _eventTourIdForArgs(activeArgs);
  if (tourId.isEmpty) return null;

  final freshGames = read(gamesTourProvider(tourId))?.valueOrNull;
  if (freshGames == null) return null;
  return _mergeFreshTournamentProviderGames(
    activeArgs?.eventGames ?? const <TournamentGameSummary>[],
    freshGames,
  );
}

_ContinuationSnapshot? _continuationSnapshotForKind(
  _GameListKind kind, {
  required _ContinuationSnapshot? routeSnapshot,
  required _ContinuationSnapshot? eventSnapshot,
  required _ContinuationSnapshot? databaseSnapshot,
}) {
  return switch (kind) {
    _GameListKind.event => eventSnapshot,
    _GameListKind.favorites => eventSnapshot,
    _GameListKind.source => routeSnapshot,
    _GameListKind.database => databaseSnapshot,
  };
}

String _continuationKey(String tabId, BoardTabGamesContinuation continuation) {
  return '$tabId:${continuation.signature}';
}

List<TournamentGameSummary> _summariesFromGameModels(
  List<GamesTourModel> games,
) {
  return [
    for (final game in games) TournamentGameSummary.fromGamesTourModel(game),
  ];
}

List<TournamentGameSummary>? _readContinuationGames(
  _ReadGameList read,
  BoardTabGamesContinuation? continuation, {
  required List<TournamentGameSummary> fallbackGames,
  required String? selectedGameId,
}) {
  if (continuation == null) return null;

  return _windowContinuationGames(
    fallbackGames: fallbackGames,
    providerGames: _readContinuationProviderGames(read, continuation),
    selectedGameId: selectedGameId,
    visibleLimit: math.max(
      fallbackGames.length,
      _EventGamesTableState._continuationVisiblePageSize,
    ),
  );
}

List<TournamentGameSummary> _readContinuationProviderGames(
  _ReadGameList read,
  BoardTabGamesContinuation continuation,
) {
  return switch (continuation.kind) {
    BoardTabGamesContinuationKind.localPgn => const <TournamentGameSummary>[],
    BoardTabGamesContinuationKind.smartGames => () {
      final argument = continuation.argument;
      if (argument is! PremiumGamesType) {
        return const <TournamentGameSummary>[];
      }
      final state = read(premiumGamesProvider(argument))?.valueOrNull;
      final orderedGames = orderedDesktopSmartGames(
        state?.games ?? const <GamesTourModel>[],
        type: argument,
      );
      return _summariesFromGameModels(orderedGames);
    }(),
    BoardTabGamesContinuationKind.favorites => _summariesFromGameModels(
      read(favoritesCombinedGamesProvider)?.filteredGames ??
          const <GamesTourModel>[],
    ),
    BoardTabGamesContinuationKind.countrymen => _summariesFromGameModels(
      read(
            countrymenGamesFor(continuation.argument as String?),
          )?.filteredGames ??
          const <GamesTourModel>[],
    ),
    BoardTabGamesContinuationKind.playerProfile => () {
      final argument = continuation.argument;
      if (argument is! PlayerProfileKey) {
        return const <TournamentGameSummary>[];
      }
      return _summariesFromGameModels(
        read(playerProfileGamesKeyProvider(argument))?.filteredGames ??
            const <GamesTourModel>[],
      );
    }(),
    BoardTabGamesContinuationKind.twicDatabase => _summariesFromGameModels(
      read(gamebaseDatabaseGamesPaginatedProvider)?.games ??
          const <GamesTourModel>[],
    ),
    BoardTabGamesContinuationKind.reports => () {
      final key = continuation.argument;
      if (key is! ReportsQuery) return const <TournamentGameSummary>[];
      final state = read(reportsFeedProvider(key));
      if (state == null) return const <TournamentGameSummary>[];
      return _summariesFromGameModels(sortReportGames(state.items));
    }(),
  };
}

const int _kMaxContinuationBoundaryPages = 5;

bool _canLoadMoreContinuation(
  _ReadGameList read,
  BoardTabGamesContinuation continuation, {
  bool allowErrorRetry = false,
}) {
  switch (continuation.kind) {
    case BoardTabGamesContinuationKind.localPgn:
      return false;
    case BoardTabGamesContinuationKind.smartGames:
      final argument = continuation.argument;
      if (argument is! PremiumGamesType) return false;
      final async = read(premiumGamesProvider(argument));
      final state = async?.valueOrNull;
      return state != null &&
          state.hasMore &&
          !state.isLoadingMore &&
          !(async?.isLoading ?? true);
    case BoardTabGamesContinuationKind.favorites:
      final state = read(favoritesCombinedGamesProvider);
      return state != null && state.hasMore && !state.isLoading;
    case BoardTabGamesContinuationKind.countrymen:
      final state = read(countrymenGamesFor(continuation.argument as String?));
      return state != null && state.hasMore && !state.isLoading;
    case BoardTabGamesContinuationKind.playerProfile:
      final argument = continuation.argument;
      if (argument is! PlayerProfileKey) return false;
      final state = read(playerProfileGamesKeyProvider(argument));
      return state != null &&
          state.hasMorePages &&
          !state.isLoading &&
          !state.isLoadingMore;
    case BoardTabGamesContinuationKind.twicDatabase:
      final state = read(gamebaseDatabaseGamesPaginatedProvider);
      return state != null && state.hasMore && !state.isLoading;
    case BoardTabGamesContinuationKind.reports:
      final key = continuation.argument;
      if (key is! ReportsQuery) return false;
      final state = read(reportsFeedProvider(key));
      if (state == null || state.isLoading || !state.hasMore) return false;
      if (state.error != null) return allowErrorRetry;
      return true;
  }
}

bool _continuationHasMoreForPeek(
  WidgetRef ref,
  BoardTabGamesContinuation continuation,
) {
  T? readCached<T>(ProviderBase<T> provider) =>
      ref.exists(provider) ? ref.read(provider) : null;
  switch (continuation.kind) {
    case BoardTabGamesContinuationKind.localPgn:
      return false;
    case BoardTabGamesContinuationKind.smartGames:
      final argument = continuation.argument;
      if (argument is! PremiumGamesType) return false;
      final state = readCached(premiumGamesProvider(argument))?.valueOrNull;
      return state == null || state.hasMore;
    case BoardTabGamesContinuationKind.favorites:
      final state = readCached(favoritesCombinedGamesProvider);
      return state == null || state.hasMore;
    case BoardTabGamesContinuationKind.countrymen:
      final state = readCached(
        countrymenGamesFor(continuation.argument as String?),
      );
      return state == null || state.hasMore;
    case BoardTabGamesContinuationKind.playerProfile:
      final argument = continuation.argument;
      if (argument is! PlayerProfileKey) return false;
      final state = readCached(playerProfileGamesKeyProvider(argument));
      return state == null || state.hasMorePages;
    case BoardTabGamesContinuationKind.twicDatabase:
      final state = readCached(gamebaseDatabaseGamesPaginatedProvider);
      return state == null || state.hasMore;
    case BoardTabGamesContinuationKind.reports:
      final key = continuation.argument;
      if (key is! ReportsQuery) return false;
      final state = readCached(reportsFeedProvider(key));
      return state == null || state.hasMore;
  }
}

Future<void> _loadMoreContinuation(
  WidgetRef ref,
  BoardTabGamesContinuation continuation, {
  bool allowErrorRetry = false,
}) async {
  switch (continuation.kind) {
    case BoardTabGamesContinuationKind.localPgn:
      return;
    case BoardTabGamesContinuationKind.smartGames:
      final argument = continuation.argument;
      if (argument is! PremiumGamesType) return;
      await ref.read(premiumGamesProvider(argument).notifier).loadMore();
    case BoardTabGamesContinuationKind.favorites:
      final state = ref.read(favoritesCombinedGamesProvider);
      final notifier = ref.read(favoritesCombinedGamesProvider.notifier);
      if (state.isSearching) {
        await notifier.loadMoreSearchResults();
      } else {
        await notifier.loadMoreGames();
      }
    case BoardTabGamesContinuationKind.countrymen:
      final provider = countrymenGamesFor(continuation.argument as String?);
      final state = ref.read(provider);
      final notifier = ref.read(provider.notifier);
      if (state.isSearching) {
        await notifier.loadMoreSearchResults();
      } else {
        await notifier.loadMoreGames();
      }
    case BoardTabGamesContinuationKind.playerProfile:
      final argument = continuation.argument;
      if (argument is! PlayerProfileKey) return;
      await ref
          .read(playerProfileGamesKeyProvider(argument).notifier)
          .loadMore();
    case BoardTabGamesContinuationKind.twicDatabase:
      await ref
          .read(gamebaseDatabaseGamesPaginatedProvider.notifier)
          .loadNextPage();
    case BoardTabGamesContinuationKind.reports:
      final key = continuation.argument;
      if (key is! ReportsQuery) return;
      final provider = reportsFeedProvider(key);
      final notifier = ref.read(provider.notifier);
      final beforeCount = ref.read(provider).items.length;
      if (allowErrorRetry && ref.read(provider).error != null) {
        await notifier.retry();
      } else {
        await notifier.loadNextPage();
      }
      // A filtered report type (e.g. Missed Chance or Brilliant) can return a
      // raw page where every candidate is skipped; keep advancing up to a
      // bounded page cap so scrolling or Next Game still adds games.
      for (var page = 1; page < _kMaxContinuationBoundaryPages; page++) {
        final current = ref.read(provider);
        if (current.items.length > beforeCount ||
            !current.hasMore ||
            current.error != null ||
            current.isLoading) {
          break;
        }
        await notifier.loadNextPage();
      }
  }
}

bool _hasHiddenContinuationProviderGames({
  required List<TournamentGameSummary> providerGames,
  required String? selectedGameId,
  required int visibleLimit,
}) {
  if (providerGames.length <= visibleLimit) return false;
  final selected = selectedGameId?.trim();
  if (selected == null || selected.isEmpty) return true;
  return providerGames.any((game) => game.id == selected);
}

bool _hasHiddenTrailingContinuationProviderGames({
  required List<TournamentGameSummary> providerGames,
  required String? selectedGameId,
  required int visibleLimit,
}) {
  if (providerGames.length <= visibleLimit) return false;
  final limit = math.max(1, visibleLimit);
  final selected = selectedGameId?.trim();
  if (selected == null || selected.isEmpty) {
    return providerGames.length > limit;
  }
  final selectedIndex = providerGames.indexWhere((game) => game.id == selected);
  if (selectedIndex < 0) return false;
  final before = (limit - 1) ~/ 2;
  final start = math.max(0, selectedIndex - before);
  final end = math.min(providerGames.length, start + limit);
  return end < providerGames.length;
}

List<TournamentGameSummary> _windowContinuationGames({
  required List<TournamentGameSummary> fallbackGames,
  required List<TournamentGameSummary> providerGames,
  required String? selectedGameId,
  required int visibleLimit,
}) {
  if (providerGames.isEmpty) return fallbackGames;

  final limit = math.max(1, visibleLimit);
  final selected = selectedGameId?.trim();
  if (selected == null || selected.isEmpty) {
    return providerGames.take(limit).toList(growable: false);
  }

  final selectedIndex = providerGames.indexWhere((game) => game.id == selected);
  if (selectedIndex < 0) {
    return fallbackGames.isNotEmpty
        ? fallbackGames
        : providerGames.take(limit).toList(growable: false);
  }

  final before = (limit - 1) ~/ 2;
  var start = math.max(0, selectedIndex - before);
  var end = math.min(providerGames.length, start + limit);
  start = math.max(0, end - limit);
  final window = providerGames.sublist(start, end);
  if (fallbackGames.isEmpty) return window;

  final fallbackById = <String, TournamentGameSummary>{
    for (final game in fallbackGames)
      if (game.id.trim().isNotEmpty) game.id: game,
  };
  return [for (final game in window) fallbackById[game.id] ?? game];
}

List<LiveGamesBatchKey> _eventRailLiveBatchKeys({
  required String activeTabId,
  required List<TournamentGameSummary> games,
  required _GameListKind kind,
}) {
  if (kind == _GameListKind.database || games.isEmpty) {
    return const <LiveGamesBatchKey>[];
  }

  // Keep membership stable when a game changes from ongoing to finished.
  // Filtering terminal rows here shifted every later chunk and recreated all
  // downstream realtime channels after one result. Visible row leaves still
  // auto-dispose their batch when scrolled away or hidden.
  final liveGames = games
      .where((game) => game.id.trim().isNotEmpty)
      .toList(growable: false);
  if (liveGames.isEmpty) return const <LiveGamesBatchKey>[];

  final scopeId = 'desktop-event-rail:$activeTabId:${kind.index}';
  final keys = <LiveGamesBatchKey>[];
  for (
    var start = 0;
    start < liveGames.length;
    start += kLiveContextBatchSize
  ) {
    final end =
        start + kLiveContextBatchSize > liveGames.length
            ? liveGames.length
            : start + kLiveContextBatchSize;
    final chunk = liveGames.sublist(start, end);
    keys.add(
      LiveGamesBatchKey(
        scopeId:
            '$scopeId:${start ~/ kLiveContextBatchSize}:${chunk.first.id}:${chunk.last.id}',
        gameIds: chunk.map((game) => game.id),
      ),
    );
  }
  return keys;
}

List<TournamentGameSummary> _mergeFreshTournamentProviderGames(
  List<TournamentGameSummary> fallbackGames,
  List<Games> freshGames,
) {
  return _mergeFreshEventGameSummaries(fallbackGames, [
    for (final game in freshGames) TournamentGameSummary.fromGame(game),
  ]);
}

List<TournamentGameSummary> _mergeEventPlayerGames(
  EventPlayerBoardScope scope,
  List<TournamentGameSummary> fallback,
  List<TournamentGameSummary>? fresh,
) => eventPlayerBoardGames(
  scope,
  fresh == null ? fallback : _mergeFreshEventGameSummaries(fallback, fresh),
);

List<TournamentGameSummary> _mergeFreshEventGameSummaries(
  List<TournamentGameSummary> fallbackGames,
  List<TournamentGameSummary> freshGames,
) {
  if (freshGames.isEmpty) return fallbackGames;
  final normalizedFreshGames = [
    for (final game in freshGames) _normalizeFreshEventGameSummary(game),
  ];
  if (fallbackGames.isEmpty) return normalizedFreshGames;

  final freshById = <String, TournamentGameSummary>{};
  for (final game in normalizedFreshGames) {
    final id = game.id.trim();
    if (id.isNotEmpty) freshById[id] = game;
  }
  if (freshById.isEmpty) return fallbackGames;

  final merged = <TournamentGameSummary>[];
  final seen = <String>{};
  for (final fallback in fallbackGames) {
    final id = fallback.id.trim();
    final fresh = freshById[id];
    if (id.isNotEmpty) seen.add(id);
    merged.add(
      fresh == null ? fallback : _mergeFreshEventGameSummary(fallback, fresh),
    );
  }

  for (final fresh in normalizedFreshGames) {
    final id = fresh.id.trim();
    if (id.isEmpty || seen.add(id)) {
      merged.add(fresh);
    }
  }
  return merged;
}

TournamentGameSummary _normalizeFreshEventGameSummary(
  TournamentGameSummary fresh,
) {
  if (fresh.hasStarted || !fresh.status.isOngoing) return fresh;
  return _hasPlayedPosition(fresh) ? fresh.copyWith(hasStarted: true) : fresh;
}

TournamentGameSummary _mergeFreshEventGameSummary(
  TournamentGameSummary current,
  TournamentGameSummary fresh,
) {
  return TournamentGameSummary(
    id: fresh.id,
    name: fresh.name,
    whitePlayer: fresh.whitePlayer,
    blackPlayer: fresh.blackPlayer,
    hasPgn: fresh.hasPgn || current.hasPgn,
    tourId: fresh.tourId.isNotEmpty ? fresh.tourId : current.tourId,
    tourSlug: fresh.tourSlug.isNotEmpty ? fresh.tourSlug : current.tourSlug,
    broadcastSlug: fresh.broadcastSlug ?? current.broadcastSlug,
    timeControlText:
        (fresh.timeControlText?.trim().isNotEmpty ?? false)
            ? fresh.timeControlText
            : fresh.id == current.id &&
                (fresh.tourId.isEmpty || fresh.tourId == current.tourId)
            ? current.timeControlText
            : null,
    whiteFederation:
        fresh.whiteFederation.isNotEmpty
            ? fresh.whiteFederation
            : current.whiteFederation,
    blackFederation:
        fresh.blackFederation.isNotEmpty
            ? fresh.blackFederation
            : current.blackFederation,
    whiteTitle:
        fresh.whiteTitle.isNotEmpty ? fresh.whiteTitle : current.whiteTitle,
    blackTitle:
        fresh.blackTitle.isNotEmpty ? fresh.blackTitle : current.blackTitle,
    whiteRating:
        fresh.whiteRating > 0 ? fresh.whiteRating : current.whiteRating,
    blackRating:
        fresh.blackRating > 0 ? fresh.blackRating : current.blackRating,
    whiteClockSeconds: fresh.whiteClockSeconds ?? current.whiteClockSeconds,
    blackClockSeconds: fresh.blackClockSeconds ?? current.blackClockSeconds,
    whiteFideId: fresh.whiteFideId ?? current.whiteFideId,
    blackFideId: fresh.blackFideId ?? current.blackFideId,
    whiteCustomPoints: fresh.whiteCustomPoints,
    blackCustomPoints: fresh.blackCustomPoints,
    fen: fresh.fen ?? current.fen,
    roundId: fresh.roundId.isNotEmpty ? fresh.roundId : current.roundId,
    roundSlug: fresh.roundSlug.isNotEmpty ? fresh.roundSlug : current.roundSlug,
    roundLabel:
        fresh.roundLabel.isNotEmpty ? fresh.roundLabel : current.roundLabel,
    roundName: fresh.roundName.isNotEmpty ? fresh.roundName : current.roundName,
    boardNumber: fresh.boardNumber ?? current.boardNumber,
    status: mergeEventGameStatus(
      current: current.status,
      incoming: fresh.status,
    ),
    openingName: fresh.openingName ?? current.openingName,
    lastMoveTime: fresh.lastMoveTime ?? current.lastMoveTime,
    startsAt: fresh.startsAt ?? current.startsAt,
    gameDay: fresh.gameDay ?? current.gameDay,
    roundStartsAt: fresh.roundStartsAt ?? current.roundStartsAt,
    hasStarted: fresh.hasStarted || current.hasStarted,
    pgn: fresh.pgn ?? current.pgn,
    whiteTeam: fresh.whiteTeam.isNotEmpty ? fresh.whiteTeam : current.whiteTeam,
    blackTeam: fresh.blackTeam.isNotEmpty ? fresh.blackTeam : current.blackTeam,
    localPgnSource: fresh.localPgnSource ?? current.localPgnSource,
    gameSource: fresh.gameSource ?? current.gameSource,
  );
}

enum _GameRailTab { source, event }

enum _GameListKind { event, source, database, favorites }

class _ResolvedGameRail {
  const _ResolvedGameRail({this.source, this.event});

  final _ResolvedEventGames? source;
  final _ResolvedEventGames? event;

  bool get isEmpty =>
      (source == null || source!.games.isEmpty) &&
      (event == null || !event!.isShown);

  bool get hasTabs =>
      source != null &&
      source!.games.isNotEmpty &&
      event != null &&
      event!.isShown;

  _ResolvedEventGames? resolve(_GameRailTab tab) {
    return switch (tab) {
      _GameRailTab.source => source ?? event,
      _GameRailTab.event => event ?? source,
    };
  }
}

_GameRailTab _normalizeRailTab(
  _GameRailTab? requested,
  _ResolvedGameRail rail,
) {
  if (requested == _GameRailTab.event &&
      rail.event != null &&
      rail.event!.isShown) {
    return _GameRailTab.event;
  }
  if (requested == _GameRailTab.source &&
      rail.source != null &&
      rail.source!.games.isNotEmpty) {
    return _GameRailTab.source;
  }
  return rail.source != null && rail.source!.games.isNotEmpty
      ? _GameRailTab.source
      : _GameRailTab.event;
}

String _railHeading(_GameListKind kind) {
  return switch (kind) {
    _GameListKind.event => 'EVENT GAMES',
    _GameListKind.source => 'SOURCE GAMES',
    _GameListKind.database => 'DATABASE GAMES',
    _GameListKind.favorites => 'FAVORITES',
  };
}

String _railCountText({
  required _ResolvedEventGames resolved,
  required int loadedCount,
  required BoardTabDatabaseGamesPagination? pagination,
  required _ContinuationSnapshot? continuation,
  required bool isLoadingMore,
}) {
  if (resolved.isLoading || isLoadingMore) return 'Loading…';
  if (continuation != null) {
    final total = continuation.totalCount;
    if (total != null && total > loadedCount) {
      return '$loadedCount/$total games';
    }
    if (continuation.hasMore) return '$loadedCount+ games';
    return loadedCount == 1 ? '1 game' : '$loadedCount games';
  }
  if (resolved.kind == _GameListKind.database && pagination != null) {
    final total = pagination.totalCount;
    if (total != null && total > loadedCount) {
      return '$loadedCount/$total games';
    }
    if (pagination.hasMore) return '$loadedCount+ games';
    return loadedCount == 1 ? '1 game' : '$loadedCount games';
  }
  return loadedCount == 1 ? '1 game' : '$loadedCount games';
}

class _ResolvedEventGames {
  const _ResolvedEventGames({
    required this.kind,
    required this.title,
    required this.games,
    required this.selectedGameId,
    required this.isLoading,
    this.held = false,
  });

  final _GameListKind kind;
  final String title;
  final List<TournamentGameSummary> games;
  final String? selectedGameId;
  final bool isLoading;

  /// Keeps its place while it has no games: the reader picked this section.
  final bool held;

  bool get isShown => games.isNotEmpty || held;
}

class _ContinuationSnapshot {
  const _ContinuationSnapshot({
    required this.games,
    required this.isLoading,
    required this.hasMore,
    this.totalCount,
    this.error,
  });

  final List<TournamentGameSummary> games;
  final bool isLoading;
  final bool hasMore;
  final int? totalCount;
  final String? error;
}

class _EventRoundGroup {
  const _EventRoundGroup({
    required this.id,
    required this.title,
    required this.status,
    required this.startsAt,
    required this.games,
    this.pairingOnly = false,
    this.catalogOnly = false,
    this.catalogRoundIds = const <String>[],
    this.segments,
  });

  final String id;
  final String title;
  final RoundStatus status;
  final DateTime? startsAt;

  /// Rows in render order. Always the flattened concatenation of
  /// [displaySegments], so keyboard navigation and range selection walk the
  /// exact order shown on screen.
  final List<TournamentGameSummary> games;

  /// True for upcoming rounds whose rows are published pairings with no
  /// moves yet (mobile's pairing-only round cards).
  final bool pairingOnly;

  /// True for a round the tournament's round metadata knows about but which has
  /// no loaded rows yet. It renders as a collapsed heading, so the full round
  /// list is stable from first paint and nothing appears later.
  final bool catalogOnly;

  /// Underlying Supabase round ids represented by this header, used to fetch
  /// games on demand when a spectator expands an unloaded catalog round.
  final List<String> catalogRoundIds;

  /// Matchup slices for team / knockout rounds; null for plain rounds.
  final List<_EventRoundSegment>? segments;

  List<_EventRoundSegment> get displaySegments =>
      segments ?? [_EventRoundSegment(id: 'all', games: games)];

  _EventRoundGroup withRoundIds(List<String> ids) => _EventRoundGroup(
    id: id,
    title: title,
    status: status,
    startsAt: startsAt,
    games: games,
    pairingOnly: pairingOnly,
    catalogOnly: catalogOnly,
    catalogRoundIds: ids,
    segments: segments,
  );
}

/// Keep every lightweight Combined header even when its boards are outside
/// the current render window. Re-grouping the window alone dropped older and
/// future rounds, and collapsing the remaining headers removed the scrollbar
/// needed to reveal them. Header identity, order, date and status come from the
/// complete collection; only rows and live subscriptions remain page-bounded.
List<_EventRoundGroup> _roundGroupsInWindow(
  List<_EventRoundGroup> groups,
  List<TournamentGameSummary> window, {
  bool matchesOnly = false,
}) {
  final ids = {for (final game in window) game.id};
  List<TournamentGameSummary> visible(List<TournamentGameSummary> games) =>
      games.where((game) => ids.contains(game.id)).toList(growable: false);
  return [
    for (final group in groups)
      if (!matchesOnly || group.games.any((game) => ids.contains(game.id)))
        _EventRoundGroup(
          id: group.id,
          title: group.title,
          status: group.status,
          startsAt: group.startsAt,
          games: visible(group.games),
          pairingOnly: group.pairingOnly,
          catalogOnly: group.catalogOnly,
          catalogRoundIds: group.catalogRoundIds,
          segments:
              group.segments == null
                  ? null
                  : [
                    for (final segment in group.segments!)
                      if (!matchesOnly ||
                          segment.games.any((game) => ids.contains(game.id)))
                        _EventRoundSegment(
                          id: segment.id,
                          title: segment.title,
                          score: segment.score,
                          games: visible(segment.games),
                          matchPlayAnchors: segment.matchPlayAnchors,
                          isLive: segment.isLive,
                          collapseInactiveByDefault:
                              segment.collapseInactiveByDefault,
                        ),
                  ],
        ),
  ];
}

/// The render window of a match-play round, cut from the FULL rail's group.
///
/// Who is side A, the score and the match order are decided by every loaded
/// row of the round; a window regrouped on its own could hold one game of a
/// pair and drop match play, or score a match from half its games. Other
/// groups are returned untouched. A match with no row in the window drops out.
List<_EventRoundGroup> _withFullRailMatchPlayGroups(
  List<_EventRoundGroup> windowGroups,
  List<_EventRoundGroup> fullGroups,
  List<TournamentGameSummary> window,
) {
  final fullById = <String, _EventRoundGroup>{
    for (final group in fullGroups)
      if (group.segments?.any((segment) => segment.isMatchPlay) ?? false)
        group.id: group,
  };
  if (fullById.isEmpty) return windowGroups;
  final ids = {for (final game in window) game.id};
  return [
    for (final group in windowGroups)
      if (fullById[group.id] case final full?
          when full.games.any((game) => ids.contains(game.id)))
        _matchPlayGroupInWindow(full, ids)
      else
        group,
  ];
}

/// Keeps every match header and game of a loaded match-play round visible in
/// the rail. Match-play rounds are already bounded to
/// [kEventRailMatchPlayRoundLimit] and collapse inactive matchups by default;
/// cutting them by the 64-row window hid later matches (and made them
/// unreachable when the active match was collapsed).
List<_EventRoundGroup> _withCompleteRailMatchPlayGroups(
  List<_EventRoundGroup> windowGroups,
  List<_EventRoundGroup> fullGroups,
) {
  final fullById = <String, _EventRoundGroup>{
    for (final group in fullGroups)
      if (group.segments?.any((segment) => segment.isMatchPlay) ?? false)
        group.id: group,
  };
  if (fullById.isEmpty) return windowGroups;
  return [for (final group in windowGroups) fullById[group.id] ?? group];
}

_EventRoundGroup _matchPlayGroupInWindow(
  _EventRoundGroup full,
  Set<String> windowIds,
) {
  final segments = <_EventRoundSegment>[
    for (final segment in full.segments!)
      if (segment.games.any((game) => windowIds.contains(game.id)))
        _EventRoundSegment(
          id: segment.id,
          title: segment.title,
          score: segment.score,
          games: [
            for (final game in segment.games)
              if (windowIds.contains(game.id)) game,
          ],
          matchPlayAnchors: segment.matchPlayAnchors,
          isLive: segment.isLive,
          collapseInactiveByDefault: segment.collapseInactiveByDefault,
        ),
  ];
  return _EventRoundGroup(
    id: full.id,
    title: full.title,
    status: full.status,
    startsAt: full.startsAt,
    games: [for (final segment in segments) ...segment.games],
    pairingOnly: full.pairingOnly,
    catalogRoundIds: full.catalogRoundIds,
    segments: segments,
  );
}

/// A slice of a round's rows rendered under an optional matchup header.
/// Regular events yield one header-less segment; team events group boards
/// by team matchup; knockout match rounds group by player pairing —
/// mirroring the mobile Games tab's team / knockout match cards.
class _EventRoundSegment {
  const _EventRoundSegment({
    required this.id,
    this.title,
    this.score,
    required this.games,
    this.matchPlayAnchors,
    this.matchPlayChronology,
    this.isLive = false,
    this.collapseInactiveByDefault = false,
  });

  final String id;
  final String? title;
  final _MatchScore? score;
  String? get scoreLabel => title == null ? null : score?.label ?? '';
  final List<TournamentGameSummary> games;

  /// Match-play knockout matches only (`lib/desktop/knockout/match_play.dart`):
  /// per game id, whether side A has White. Its rows keep A on the top line
  /// with a colour mark, and [games] is already in match order. Null for every
  /// other segment, which renders exactly as before.
  final Map<String, bool>? matchPlayAnchors;

  /// The match's games, game 1 first, for focus-follow. Null outside match
  /// play, and in a render window (the full rail keeps it).
  final List<MatchPlayGameFacts>? matchPlayChronology;

  /// True when this matchup currently has a game in play.
  final bool isLive;

  /// True for multi-game player matchups (match-play & knockout stages), so
  /// inactive/past matchups collapse by default while live and selected
  /// matchups stay expanded. Team matchups stay expanded by default.
  final bool collapseInactiveByDefault;

  bool get isMatchPlay => matchPlayAnchors != null;
}

/// Splits a match's rows (in render order) into runs that each start at a
/// time-control divider. Rows outside every segment (unplayed shells) stay in
/// the run before them. Without segments, one run without a divider: the
/// rail renders exactly as before.
@visibleForTesting
List<({int start, int end, MatchTimeControlSegment? segment})>
eventRailTimeControlRuns(
  List<String> gameIds,
  List<MatchTimeControlSegment> segments,
) {
  if (segments.isEmpty || gameIds.isEmpty) {
    return [(start: 0, end: gameIds.length, segment: null)];
  }
  final segmentById = <String, MatchTimeControlSegment>{
    for (final segment in segments)
      for (final id in segment.gameIds) id: segment,
  };
  final runs = <({int start, int end, MatchTimeControlSegment? segment})>[];
  var start = 0;
  MatchTimeControlSegment? current;
  for (var index = 0; index < gameIds.length; index++) {
    final segment = segmentById[gameIds[index]];
    if (segment == null || identical(segment, current)) continue;
    if (index > start) {
      runs.add((start: start, end: index, segment: current));
    }
    start = index;
    current = segment;
  }
  runs.add((start: start, end: gameIds.length, segment: current));
  return runs;
}

List<({int start, int end, MatchTimeControlSegment? segment})>
_railTimeControlRuns(
  List<TournamentGameSummary> games,
  List<MatchTimeControlSegment> segments,
) => eventRailTimeControlRuns([for (final game in games) game.id], segments);

/// A segment's rows in render order. Match-play rows are already in match
/// order (the game in play, finished newest first, then shells); a live-first
/// or board re-sort would scramble the match. Boards only number the games of
/// one event round, so a list from anywhere else ([eventRound] false: Reports,
/// Miniatures, a player's games) keeps its own order, the one prev/next takes.
List<TournamentGameSummary> _segmentGamesForDisplay(
  _EventRoundSegment segment, {
  required bool liveFirst,
  required bool eventRound,
}) =>
    segment.isMatchPlay || !eventRound
        ? segment.games
        : orderEventRailGamesForDisplay(segment.games, liveFirst: liveFirst);

/// [knockoutEvent] opts the rail into match-play rounds: true only for a
/// single knockout event's rail (never Combined, player or database rails).
/// Even then a round changes only when it is match-play
/// ([_matchPlayEventRoundGroup]); with the default every round renders as
/// before.
List<_EventRoundGroup> _buildRoundGroups(
  List<TournamentGameSummary> games, {
  required bool groupByRound,
  bool preserveInputOrder = false,
  bool? combinedSources,
  DateTime? now,
  List<EventRailRoundMetadata> roundCatalog = const <EventRailRoundMetadata>[],
  bool knockoutEvent = false,
}) {
  if (!groupByRound) {
    return [
      _EventRoundGroup(
        id: 'database-games',
        title: 'Games',
        status: _roundStatus(games),
        startsAt: null,
        games: List<TournamentGameSummary>.of(games),
      ),
    ];
  }

  final keyFor = _roundKeyResolverFor(games, combinedSources: combinedSources);
  final byRound = <String, List<TournamentGameSummary>>{};
  for (final game in games) {
    byRound
        .putIfAbsent(keyFor(game), () => <TournamentGameSummary>[])
        .add(game);
  }

  // When tournament round metadata is available it owns membership and ordering.
  // The schedule may advance a newly started round, but loaded rows cannot:
  // deriving order from partial pages made a round flip status as its games
  // arrived and reshuffled the list mid-scroll. Rows now fill catalog slots
  // instead of deciding where those slots belong.
  if (roundCatalog.isNotEmpty && !preserveInputOrder) {
    return _catalogOrderedRoundGroups(
      roundCatalog: roundCatalog,
      gamesByRoundKey: byRound,
      now: now,
      knockoutEvent: knockoutEvent,
    );
  }

  if (preserveInputOrder) {
    // Player-profile event rails mirror the source list's own ordering.
    return [
      for (final entry in byRound.entries)
        _EventRoundGroup(
          id: entry.key,
          title: _roundGroupTitle(entry.value),
          status: _roundStatus(entry.value),
          startsAt: _roundHeaderStartsAt(entry.value),
          games: List<TournamentGameSummary>.from(entry.value),
        ),
    ];
  }

  // Keep the mobile Games tab's visibility rules (`gamesTourGroupedProvider`):
  //  - a round shows its board-visible games (resolved players + a played
  //    position);
  //  - upcoming rounds with published pairings surface those pairings;
  //  - rounds whose rows are all "?" placeholders stay hidden until real
  //    pairings or moves arrive.
  final playedGroups = <_EventRoundGroup>[];
  final pairingGroups = <_EventRoundGroup>[];
  for (final entry in byRound.entries) {
    final matchPlay =
        knockoutEvent
            ? _matchPlayEventRoundGroup(entry.key, entry.value, now: now)
            : null;
    if (matchPlay != null) {
      if (!matchPlay.pairingOnly) {
        playedGroups.add(matchPlay);
      } else if (matchPlay.status == RoundStatus.upcoming) {
        pairingGroups.add(matchPlay);
      }
      continue;
    }
    final visible =
        entry.value.where(_isBoardVisibleEventGame).toList()
          ..sort(_compareEventGamesInRound);
    if (visible.isNotEmpty) {
      playedGroups.add(_eventRoundGroupFor(entry.key, visible));
      continue;
    }

    final pairings =
        entry.value.where(_hasResolvedPlayers).toList()
          ..sort(_comparePairingGames);
    if (pairings.isEmpty) continue;
    final group = _eventRoundGroupFor(entry.key, pairings, pairingOnly: true);
    if (group.status != RoundStatus.upcoming) continue;
    pairingGroups.add(group);
  }

  // Match the web games rail: one newest-first sequence, independent of
  // live status, schedule time, and the order in which game pages arrive.
  final groups = [...playedGroups, ...pairingGroups];
  return _orderEventRailRounds(
    groups,
    name: (group) => group.title,
    date: (group) => group.startsAt,
  );
}

_EventRoundExpansionKey _eventRoundExpansionKey(
  _EventRoundGroup group, {
  required List<_EventRoundGroup> groups,
  required bool collapseUpcomingDuringActiveRound,
}) {
  final hasActiveRound =
      collapseUpcomingDuringActiveRound &&
      groups.any((candidate) {
        final gameStatus = _roundStatus(candidate.games);
        return gameStatus == RoundStatus.live ||
            gameStatus == RoundStatus.ongoing;
      });
  return (
    id: group.id,
    initiallyExpanded:
        !group.catalogOnly &&
        !(hasActiveRound && group.status == RoundStatus.upcoming),
  );
}

_EventRoundGroup _eventRoundGroupFor(
  String id,
  List<TournamentGameSummary> games, {
  bool pairingOnly = false,
}) {
  final startsAt = _roundHeaderStartsAt(games);
  final segments = _buildEventRoundSegments(games);
  final orderedGames =
      segments == null
          ? games
          : [for (final segment in segments) ...segment.games];
  return _EventRoundGroup(
    id: id,
    title: _roundGroupTitle(games),
    status: _eventRoundStatus(games, startsAt: startsAt),
    startsAt: startsAt,
    games: orderedGames,
    pairingOnly: pairingOnly,
    segments: segments,
  );
}

/// Round-group key resolver. Knockout stages surface as several DB rounds
/// (`game-1`, `game-2`, `tiebreak-…`) that all carry the same propagated
/// stage `roundName`, so grouping prefers that name — a stage then renders
/// as one section, mirroring the mobile Games tab's synthetic stage rounds.
/// Games missing the name (fresh realtime rows) inherit it from siblings
/// that share their `roundId`.
/// Round key used for both catalog rounds and game-derived rounds, so the two
/// sides always line up (see [_roundKeyResolverFor], which groups by name).
String _catalogRoundKey(EventRailRoundMetadata round) =>
    round.name.trim().isEmpty
        ? 'round-id:${round.id.trim()}'
        : 'round-name:${round.name.trim().toLowerCase()}';

int? _eventRailRoundNumber(String name) {
  final match = RegExp(
    r'^\s*(?:(?:round|rd\.?|r)\s*)?(\d+)(?=$|[\s.|:()-])',
    caseSensitive: false,
  ).firstMatch(name.trim());
  return match == null ? null : int.tryParse(match.group(1)!);
}

/// Same ordering as the Next.js games rail's `orderRoundsForRail`:
/// numbered rounds descend numerically; named stages descend by start time.
/// Loading boards or advancing the schedule must not move headers.
List<T> _orderEventRailRounds<T>(
  List<T> rounds, {
  required String Function(T) name,
  required DateTime? Function(T) date,
}) {
  final numbered = rounds.every(
    (round) => _eventRailRoundNumber(name(round)) != null,
  );
  return List<T>.of(rounds)..sort((a, b) {
    if (numbered) {
      final order = _eventRailRoundNumber(
        name(b),
      )!.compareTo(_eventRailRoundNumber(name(a))!);
      // "Round 4 Game 1" and "Round 4 Game 2": the later one first.
      if (order != 0) return order;
    }
    final aAt = date(a);
    final bAt = date(b);
    return (bAt?.millisecondsSinceEpoch ?? 0).compareTo(
      aAt?.millisecondsSinceEpoch ?? 0,
    );
  });
}

/// Builds catalog headings independently from loaded game rows.
List<_EventRoundGroup> _catalogOrderedRoundGroups({
  required List<EventRailRoundMetadata> roundCatalog,
  required Map<String, List<TournamentGameSummary>> gamesByRoundKey,
  DateTime? now,
  bool knockoutEvent = false,
}) {
  final effectiveNow = now ?? DateTime.now();
  final seen = <String>{};
  final catalogRounds = <EventRailRoundMetadata>[];
  final roundIdsByKey = <String, List<String>>{};
  for (final round in roundCatalog) {
    final trimmedId = round.id.trim();
    if (trimmedId.isEmpty) continue;
    final key = _catalogRoundKey(round);
    final ids = roundIdsByKey.putIfAbsent(key, () => <String>[]);
    if (!ids.contains(trimmedId)) ids.add(trimmedId);
    if (!seen.add(key)) continue;
    catalogRounds.add(round);
  }
  // A round without a time beside rounds that have one was not played yet, or
  // never will be: when its row was created says nothing. "Finals | Game 4"
  // of the World Blitz 2026 stood between Game 2 and Game 1.
  final anyDated = catalogRounds.any((round) => round.startsAt != null);
  final orderedRounds = _orderEventRailRounds(
    catalogRounds,
    name: (round) => round.name,
    date: (round) => anyDated ? round.startsAt : round.createdAt,
  );

  final ordered = <_EventRoundGroup>[];
  for (final round in orderedRounds) {
    final key = _catalogRoundKey(round);
    final catalogIds = List<String>.unmodifiable(
      roundIdsByKey[key] ?? const <String>[],
    );
    final rows = gamesByRoundKey[key] ?? const <TournamentGameSummary>[];
    if (rows.isEmpty) {
      ordered.add(
        _EventRoundGroup(
          id: key,
          title: round.name.trim().isEmpty ? 'Round' : round.name.trim(),
          status:
              round.startsAt != null && round.startsAt!.isAfter(effectiveNow)
                  ? RoundStatus.upcoming
                  : RoundStatus.completed,
          startsAt: round.startsAt,
          games: const <TournamentGameSummary>[],
          catalogOnly: true,
          catalogRoundIds: catalogIds,
        ),
      );
      continue;
    }
    final matchPlay =
        knockoutEvent ? _matchPlayEventRoundGroup(key, rows, now: now) : null;
    if (matchPlay != null) {
      ordered.add(matchPlay.withRoundIds(catalogIds));
      continue;
    }
    final visible =
        rows.where(_isBoardVisibleEventGame).toList()
          ..sort(_compareEventGamesInRound);
    final pairings =
        visible.isNotEmpty
            ? visible
            : (rows.where(_hasResolvedPlayers).toList()
              ..sort(_comparePairingGames));
    ordered.add(
      _eventRoundGroupFor(
        key,
        pairings.isEmpty ? rows : pairings,
        pairingOnly: visible.isEmpty && pairings.isNotEmpty,
      ).withRoundIds(catalogIds),
    );
  }

  // Any round that produced rows but is absent from the catalog still belongs on
  // screen; keep it after the catalog's own order so nothing disappears.
  for (final entry in gamesByRoundKey.entries) {
    if (seen.contains(entry.key)) continue;
    ordered.add(
      (knockoutEvent
              ? _matchPlayEventRoundGroup(entry.key, entry.value, now: now)
              : null) ??
          _eventRoundGroupFor(entry.key, entry.value),
    );
  }
  return ordered;
}

/// A match-play knockout round as one group: a header per match (side A
/// first, A–B score), then its games in match order. Null when [rows] are not
/// a match-play round, so the caller keeps its ordinary path.
///
/// Every named row stays, 0-move shells included: a match with no move yet is
/// still a match of the round, and a shell is never live.
_EventRoundGroup? _matchPlayEventRoundGroup(
  String id,
  List<TournamentGameSummary> rows, {
  DateTime? now,
}) {
  final named = rows.where(_hasResolvedPlayers).toList(growable: false);
  final round = buildMatchPlayRound<TournamentGameSummary>(
    named,
    (game) => matchPlayFactsOfSummary(game, now: now),
  );
  if (round == null) return null;
  final segments = <_EventRoundSegment>[
    for (final match in round.matches)
      _EventRoundSegment(
        id: 'match-play:${match.key}',
        title:
            '${_compactPlayerName(match.firstFacts.whiteName)} vs '
            '${_compactPlayerName(match.firstFacts.blackName)}',
        score:
            match.hasReportedScore
                ? _MatchScore(match.aPoints, match.bPoints)
                : null,
        games: match.displayGames,
        matchPlayAnchors: match.anchorIsWhiteById,
        matchPlayChronology: match.chronologicalFacts,
        isLive: match.isLive,
        collapseInactiveByDefault: true,
      ),
    if (round.looseGames.isNotEmpty)
      _EventRoundSegment(
        id: 'match-play-loose',
        games: List<TournamentGameSummary>.of(round.looseGames)
          ..sort(_compareEventGamesInRound),
      ),
  ];
  final startsAt = _roundHeaderStartsAt(named);
  return _EventRoundGroup(
    id: id,
    title: _roundGroupTitle(named),
    status: _eventRoundStatus(named, startsAt: startsAt),
    startsAt: startsAt,
    games: [for (final segment in segments) ...segment.games],
    pairingOnly: !named.any(_isBoardVisibleEventGame),
    segments: segments,
  );
}

/// Cheap pre-check before the rail asks whether the event is a knockout
/// (see [mayHoldMatchPlayPairs]).
@visibleForTesting
bool eventRailMayHoldMatchPlay(Iterable<TournamentGameSummary> games) =>
    mayHoldMatchPlayPairs(
      games,
      (game) => (
        roundId: game.roundId,
        white: game.whitePlayer,
        black: game.blackPlayer,
        whiteFideId: game.whiteFideId,
        blackFideId: game.blackFideId,
      ),
    );

String Function(TournamentGameSummary game) _roundKeyResolverFor(
  List<TournamentGameSummary> games, {
  bool? combinedSources,
}) {
  final combined =
      combinedSources ??
      hasCombinedTournamentSources(games.map((game) => game.tourId));
  final startsByRoundId = <String, DateTime>{};
  for (final game in games) {
    if (game.roundId.trim().isNotEmpty && game.roundStartsAt != null) {
      startsByRoundId.putIfAbsent(
        game.roundId.trim(),
        () => game.roundStartsAt!,
      );
    }
  }
  final nameByRoundId = <String, String>{};
  for (final game in games) {
    final roundId = game.roundId.trim();
    final name = game.roundName.trim();
    if (roundId.isEmpty || name.isEmpty) continue;
    nameByRoundId.putIfAbsent(roundId, () => name);
  }
  return (game) {
    var name = game.roundName.trim();
    if (name.isEmpty) {
      final roundId = game.roundId.trim();
      name = roundId.isEmpty ? '' : (nameByRoundId[roundId] ?? '');
    }
    if (combined) {
      // Match combinedRoundKey and the website: a repeated round name on a
      // different UTC day is a different sitting, not another source grid.
      // Use the scheduled round date, never last-move time or a pairing's
      // stale date_start. Rows from the same real round inherit its schedule.
      final start =
          (game.roundStartsAt ??
                  startsByRoundId[game.roundId.trim()] ??
                  game.startsAt)
              ?.toUtc();
      final label = (name.isEmpty ? _roundTitle(game) : name)
          .trim()
          .toLowerCase()
          .replaceAll(RegExp(r'\s+'), ' ');
      if (start != null) {
        return 'round-name:$label@${start.year}-${start.month}-${start.day}';
      }
      // Unknown dates cannot establish that two source rounds coincide.
      return 'round-source:${game.tourId}:${_roundKey(game)}';
    }
    if (name.isNotEmpty) return 'round-name:${name.toLowerCase()}';
    return _roundKey(game);
  };
}

String _roundGroupTitle(List<TournamentGameSummary> games) {
  for (final game in games) {
    final name = game.roundName.trim();
    if (name.isNotEmpty) return name;
  }
  return _roundTitle(games.first);
}

/// Team / knockout matchup slices for a round, mirroring the mobile Games
/// tab: team events group boards into `Team A vs Team B` matchups, knockout
/// match rounds group repeated head-to-head games (`game-1`, `game-2`,
/// `tiebreak-*`) into player matchups. Returns null for plain rounds.
List<_EventRoundSegment>? _buildEventRoundSegments(
  List<TournamentGameSummary> games,
) {
  if (games.isEmpty) return null;
  if (_isTeamEventRound(games)) {
    return _matchupSegments(
      games,
      leftLabelOf: (game) => game.whiteTeam,
      rightLabelOf: (game) => game.blackTeam,
    );
  }
  if (_isKnockoutMatchRound(games)) {
    final segments = _matchupSegments(
      games,
      leftLabelOf: (game) => game.whitePlayer,
      rightLabelOf: (game) => game.blackPlayer,
      compactLabels: true,
      collapseInactiveByDefault: true,
    );
    for (final segment in segments) {
      segment.games.sort(
        (a, b) => _compareMatchGameSlugs(a.roundSlug, b.roundSlug),
      );
    }
    return segments;
  }
  return null;
}

/// A team round pairs two different teams on every board. A "Combined"
/// mirror tags each player with their own group, so its boards read
/// "Group A vs Group A" and must stay a plain round.
bool _isTeamEventRound(List<TournamentGameSummary> games) {
  return games.every((game) {
    final white = game.whiteTeam.trim();
    final black = game.blackTeam.trim();
    return white.isNotEmpty &&
        black.isNotEmpty &&
        white.toLowerCase() != black.toLowerCase();
  });
}

/// Whether the in-game rail Standings tab should show team rows.
///
/// Official tour metadata wins. Otherwise the boards themselves: same
/// half-tagged rule as the web rail (`isTeamRound`).
@visibleForTesting
bool eventRailShowsTeamStandings({
  required bool officialTeamEvent,
  required Iterable<TournamentGameSummary> games,
}) {
  return officialTeamEvent || eventRailGamesLookLikeTeamEvent(games);
}

/// True when at least half the boards carry distinct teams on both sides.
@visibleForTesting
bool eventRailGamesLookLikeTeamEvent(Iterable<TournamentGameSummary> games) {
  var total = 0;
  var tagged = 0;
  for (final game in games) {
    total++;
    final white = game.whiteTeam.trim();
    final black = game.blackTeam.trim();
    if (white.isNotEmpty &&
        black.isNotEmpty &&
        white.toLowerCase() != black.toLowerCase()) {
      tagged++;
    }
  }
  return total > 0 && tagged * 2 >= total;
}

/// Summary-model port of `KnockoutMatchDetector.isKnockoutMatchFormat`:
/// ≥4 games, ≥30% of round slugs look like `game-N` / `tiebreak`, more than
/// one distinct matchup, and most matchups have 2+ games.
bool _isKnockoutMatchRound(List<TournamentGameSummary> games) {
  if (games.length < 4) return false;

  final patternCount =
      games.where((game) {
        final slug = game.roundSlug.toLowerCase();
        return RegExp(r'game-\d+').hasMatch(slug) || slug.contains('tiebreak');
      }).length;
  if (patternCount / games.length < 0.3) return false;

  final matchups = <String, int>{};
  for (final game in games) {
    final key = _normalizedPairKey(game.whitePlayer, game.blackPlayer);
    matchups[key] = (matchups[key] ?? 0) + 1;
  }
  if (matchups.length <= 1) return false;
  final multiGameMatchups = matchups.values.where((count) => count >= 2).length;
  return multiGameMatchups / matchups.length > 0.5;
}

List<_EventRoundSegment> _matchupSegments(
  List<TournamentGameSummary> games, {
  required String Function(TournamentGameSummary game) leftLabelOf,
  required String Function(TournamentGameSummary game) rightLabelOf,
  bool compactLabels = false,
  bool collapseInactiveByDefault = false,
}) {
  final buckets = <String, List<TournamentGameSummary>>{};
  final labels = <String, (String, String)>{};
  for (final game in games) {
    final left = leftLabelOf(game).trim();
    final right = rightLabelOf(game).trim();
    final key = _normalizedPairKey(left, right);
    buckets.putIfAbsent(key, () => <TournamentGameSummary>[]).add(game);
    labels.putIfAbsent(key, () => (left, right));
  }
  return [
    for (final entry in buckets.entries)
      _EventRoundSegment(
        id: entry.key,
        title:
            compactLabels
                ? '${_compactPlayerName(labels[entry.key]!.$1)} vs ${_compactPlayerName(labels[entry.key]!.$2)}'
                : '${labels[entry.key]!.$1} vs ${labels[entry.key]!.$2}',
        score: _matchupScoreDisplay(
          entry.value,
          isLeftSideWhite:
              (game) =>
                  leftLabelOf(game).trim().toLowerCase() ==
                  labels[entry.key]!.$1.toLowerCase(),
        ),
        games: entry.value,
        isLive: entry.value.any(
          (game) => _isActualLiveGame(
            status: game.status,
            hasStarted: game.hasStarted,
            lastMoveTime: game.lastMoveTime,
          ),
        ),
        collapseInactiveByDefault: collapseInactiveByDefault,
      ),
  ];
}

String _normalizedPairKey(String a, String b) {
  final pair = [a.trim().toLowerCase(), b.trim().toLowerCase()]..sort();
  return '${pair[0]}|${pair[1]}';
}

/// `game-N` before tiebreaks (rapid < blitz < armageddon), matching
/// `KnockoutMatchDetector._compareRoundSlugs`.
int _compareMatchGameSlugs(String a, String b) {
  final aInfo = _parseMatchSlugInfo(a);
  final bInfo = _parseMatchSlugInfo(b);
  if (aInfo.$1 != bInfo.$1) return aInfo.$1.compareTo(bInfo.$1);
  if (aInfo.$2 != bInfo.$2) return aInfo.$2.compareTo(bInfo.$2);
  return aInfo.$3.compareTo(bInfo.$3);
}

(int, int, int) _parseMatchSlugInfo(String slug) {
  final lower = slug.trim().toLowerCase();
  if (lower.startsWith('game-')) {
    final number = int.tryParse(lower.replaceAll('game-', '')) ?? 0;
    return (0, number, 0);
  }
  if (lower.contains('tiebreak')) {
    final tiebreakMatch = RegExp(r'tiebreak-(\d+)').firstMatch(lower);
    final rapidMatch = RegExp(r'rapid-(\d+)').firstMatch(lower);
    final blitzMatch = RegExp(r'blitz-(\d+)').firstMatch(lower);
    final tiebreakNumber = int.tryParse(tiebreakMatch?.group(1) ?? '1') ?? 1;
    final subNumber =
        int.tryParse(rapidMatch?.group(1) ?? blitzMatch?.group(1) ?? '1') ?? 1;
    var typePriority = 10;
    if (blitzMatch != null) typePriority = 20;
    if (lower.contains('armageddon')) typePriority = 30;
    return (typePriority + tiebreakNumber, tiebreakNumber, subNumber);
  }
  return (999, 0, 0);
}

_MatchScore? _matchupScoreDisplay(
  List<TournamentGameSummary> games, {
  required bool Function(TournamentGameSummary game) isLeftSideWhite,
}) {
  var left = 0.0;
  var right = 0.0;
  var finished = 0;
  for (final game in games) {
    final leftIsWhite = isLeftSideWhite(game);
    if (!game.status.isFinished) continue;
    final white =
        desktopGamePoints(
          game.status,
          isWhite: true,
          customPoints: game.whiteCustomPoints,
        )!;
    final black =
        desktopGamePoints(
          game.status,
          isWhite: false,
          customPoints: game.blackCustomPoints,
        )!;
    left += leftIsWhite ? white : black;
    right += leftIsWhite ? black : white;
    finished++;
  }
  if (finished == 0) return null;
  return _MatchScore(left, right);
}

class _MatchScore {
  const _MatchScore(this.left, this.right);

  final double left;
  final double right;

  TextSpan _side(BuildContext context, double points, double opponent) {
    final color =
        points > opponent
            ? context.chessColors.accent
            : context.chessColors.error;
    return TextSpan(
      text: _formatMatchPoints(points),
      style: points == opponent ? null : TextStyle(color: color),
    );
  }

  String get label =>
      '${_formatMatchPoints(left)}–${_formatMatchPoints(right)}';

  TextSpan span(BuildContext context) => TextSpan(
    children: [
      _side(context, left, right),
      const TextSpan(text: '–'),
      _side(context, right, left),
    ],
  );
}

String _formatMatchPoints(double value) {
  if (value < 0 || value % 0.5 != 0) return formatAwardedPoints(value);
  final whole = value.truncate();
  final hasHalf = (value - whole) >= 0.5;
  if (whole == 0 && hasHalf) return '½';
  return hasHalf ? '$whole½' : '$whole';
}

/// Round status with mobile semantics: any actually-live board marks the
/// round LIVE (the rail's realtime stand-in for mobile's `live_round_ids`
/// signal); otherwise classify from the round's scheduled start time via
/// `GamesAppBarModel.status` — a future start is UPCOMING even when the
/// pre-created game rows claim `hasStarted`.
RoundStatus _eventRoundStatus(
  List<TournamentGameSummary> games, {
  required DateTime? startsAt,
}) {
  final hasLiveGame = games.any(
    (game) => _isActualLiveGame(
      status: game.status,
      hasStarted: game.hasStarted,
      lastMoveTime: game.lastMoveTime,
    ),
  );
  if (hasLiveGame) return RoundStatus.live;
  // Rounds with no propagated schedule (data-poor sources) fall back to the
  // game-derived classification instead of reading as perpetually upcoming.
  if (startsAt == null) return _roundStatus(games);
  return GamesAppBarModel.status(
    currentId: '',
    startsAt: startsAt,
    liveRound: const <String>[],
  );
}

bool _isBoardVisibleEventGame(TournamentGameSummary game) {
  return _hasResolvedPlayers(game) && _hasPlayedPosition(game);
}

bool _hasResolvedPlayers(TournamentGameSummary game) {
  return _isResolvedPlayerName(game.whitePlayer) &&
      _isResolvedPlayerName(game.blackPlayer);
}

bool _isResolvedPlayerName(String name) {
  final normalized = name.trim().toLowerCase();
  if (normalized.isEmpty) return false;
  return normalized != '?' &&
      normalized != '??' &&
      normalized != 'tbd' &&
      normalized != 'tba' &&
      normalized != 'unknown';
}

bool _hasPlayedPosition(TournamentGameSummary game) {
  final lastMoveTime = game.lastMoveTime;
  if (lastMoveTime != null && !lastMoveTime.isAfter(DateTime.now())) {
    return true;
  }
  if (pgnHasMoves(game.pgn)) return true;
  final fen = game.fen?.trim();
  if (fen == null || fen.isEmpty) return false;
  return !_isInitialFen(fen);
}

bool _isInitialFen(String fen) {
  final board = fen.split(RegExp(r'\s+')).first;
  return board == 'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR';
}

int _comparePairingGames(TournamentGameSummary a, TournamentGameSummary b) {
  final aBoard = a.boardNumber;
  final bBoard = b.boardNumber;
  if (aBoard != null && bBoard != null && aBoard != bBoard) {
    return aBoard.compareTo(bBoard);
  }
  if (aBoard != null) return -1;
  if (bBoard != null) return 1;
  return a.id.compareTo(b.id);
}

/// Groups favorites-rail games by their playing day rather than by round,
/// since a favorites feed spans many tournaments and a "Round 1" header
/// would collide across them. Falls back to the game's [startsAt] when no
/// last-move time exists. Sorted most-recent-day-first; unknown dates are
/// bucketed together at the bottom.
List<_EventRoundGroup> _buildDateGroups(List<TournamentGameSummary> games) {
  const unknownDateKey = '0000-00-00';
  final byDay = <String, List<TournamentGameSummary>>{};
  final dateByKey = <String, DateTime?>{};
  for (final game in games) {
    final bucket = game.lastMoveTime ?? game.startsAt;
    final key =
        bucket == null
            ? unknownDateKey
            : DateFormat('yyyy-MM-dd').format(bucket);
    byDay.putIfAbsent(key, () => <TournamentGameSummary>[]).add(game);
    dateByKey.putIfAbsent(key, () => bucket);
  }

  final sortedKeys = byDay.keys.toList()..sort((a, b) => b.compareTo(a));

  return [
    for (final key in sortedKeys)
      _EventRoundGroup(
        id: 'fav-day-$key',
        title: _formatDayHeader(key),
        status: _roundStatus(byDay[key]!),
        startsAt: dateByKey[key],
        games: byDay[key]!,
      ),
  ];
}

TournamentGameSummary _eventSummaryWithCurrentLiveUpdate(
  WidgetRef ref,
  TournamentGameSummary game,
  LiveGamesBatchKey? batchKey,
) {
  if (batchKey == null) return game;
  final arbitrated = ref.read(baseGameProvider(game.id));
  if (arbitrated == null) return game;
  return tournamentSummaryWithArbitratedLiveGame(
    structuralSummary: game,
    liveGame: arbitrated,
  );
}

TournamentGameSummary _watchArbitratedEventSummary(
  WidgetRef ref,
  TournamentGameSummary game,
  LiveGamesBatchKey? batchKey,
) {
  if (batchKey == null) return game;
  final live = watchLiveGamePosition(
    ref,
    gamesTourModelFromTournamentSummary(game),
    batchKey: batchKey,
  );
  return tournamentSummaryWithArbitratedLiveGame(
    structuralSummary: game,
    liveGame: withLiveRoundRow(ref, live, batchKey: batchKey),
  );
}

/// Whether the rail's rows may watch live updates: off while the Board tab is
/// hidden or streaming is paused.
class _RailLiveScope extends InheritedWidget {
  const _RailLiveScope({
    required this.streaming,
    required this.eventTourIds,
    required super.child,
  });

  final bool streaming;

  /// The event the rail lists. Its games show the event's ratings
  /// ([watchEventRating]); a list of many events would have to read them all.
  final Set<String> eventTourIds;

  static bool inEvent(BuildContext context, String tourId) =>
      context
          .dependOnInheritedWidgetOfExactType<_RailLiveScope>()
          ?.eventTourIds
          .contains(tourId) ??
      false;

  static bool of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_RailLiveScope>()?.streaming ??
      true;

  @override
  bool updateShouldNotify(_RailLiveScope oldWidget) =>
      streaming != oldWidget.streaming ||
      !setEquals(eventTourIds, oldWidget.eventTourIds);
}

/// A broadcast pairing for selectors that already have live snapshots.
class EventBoardMatchup extends StatelessWidget {
  const EventBoardMatchup({
    super.key,
    required this.game,
    required this.selected,
  });

  final TournamentGameSummary game;
  final bool selected;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      SizedBox(width: 28, child: _BoardBadge(game: game, selected: selected)),
      Expanded(child: _EventGameMatchupCell(game: game, selected: selected)),
    ],
  );
}

/// Realtime is deliberately consumed once per visible matchup, not at the rail
/// or round level. One clock/status push therefore dirties one compact row leaf
/// instead of rebuilding every board in a large event.
class _EventGameMatchupCell extends ConsumerStatefulWidget {
  const _EventGameMatchupCell({
    required this.game,
    required this.selected,
    this.liveBatchKey,
    this.matchPlayAnchorIsWhite,
  });

  final TournamentGameSummary game;
  final bool selected;
  final LiveGamesBatchKey? liveBatchKey;

  /// Match play: whether side A, always on the top line, has White in this
  /// game. Both lines then carry a colour mark, since position no longer
  /// tells the colour. Null keeps White on top with no mark.
  final bool? matchPlayAnchorIsWhite;

  @override
  ConsumerState<_EventGameMatchupCell> createState() =>
      _EventGameMatchupCellState();
}

class _EventGameMatchupCellState extends ConsumerState<_EventGameMatchupCell> {
  /// The row as last shown, and the catalog row it was made from.
  TournamentGameSummary? _shown;
  TournamentGameSummary? _shownFor;

  /// While the rail is paused the row watches nothing, which ends its live
  /// subscription, and stays as it was instead of falling back to the older
  /// catalog clocks.
  TournamentGameSummary _displayedGame() {
    final game = widget.game;
    final streaming = _RailLiveScope.of(context);
    final shown = _shown;
    if (!streaming && shown != null && identical(_shownFor, game)) return shown;
    _shownFor = game;
    return _shown = _watchArbitratedEventSummary(
      ref,
      game,
      streaming ? widget.liveBatchKey : null,
    );
  }

  @override
  Widget build(BuildContext context) {
    final selected = widget.selected;
    final displayed = _displayedGame();
    // Consultation pairs (`tours.info.consultationPairs`) of the game's tour.
    final pairs = watchConsultationPairs(
      ref,
      consultationPairsTourIdForSummary(displayed),
    );
    final isLive = _isActualLiveGame(
      status: displayed.status,
      hasStarted: displayed.hasStarted,
      lastMoveTime: displayed.lastMoveTime,
    );
    final fenParts = displayed.fen?.trim().split(RegExp(r'\s+'));
    final bool? whiteToMove =
        fenParts != null && fenParts.length > 1
            ? switch (fenParts[1]) {
              'w' => true,
              'b' => false,
              _ => null,
            }
            : null;

    final inEvent = _RailLiveScope.inEvent(context, displayed.tourId);
    int ratingOf({required bool white}) {
      final fide = white ? displayed.whiteRating : displayed.blackRating;
      if (!inEvent) return fide;
      return watchEventRating(
        ref,
        tourId: displayed.tourId,
        roundId: displayed.roundId,
        gameId: displayed.id,
        fideId: white ? displayed.whiteFideId : displayed.blackFideId,
        name: white ? displayed.whitePlayer : displayed.blackPlayer,
        fide: fide,
      );
    }

    final anchorIsWhite = widget.matchPlayAnchorIsWhite;
    final topIsWhite = anchorIsWhite ?? true;
    final showColorMarks = anchorIsWhite != null;
    return Row(
      children: [
        Expanded(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _EventGamePlayerLine(
                game: displayed,
                rating: ratingOf(white: topIsWhite),
                isWhite: topIsWhite,
                selected: selected,
                clockActive: isLive && whiteToMove == topIsWhite,
                showColorMark: showColorMarks,
                pair: pairs.lookup(
                  topIsWhite ? displayed.whitePlayer : displayed.blackPlayer,
                ),
              ),
              const SizedBox(height: 5),
              _EventGamePlayerLine(
                game: displayed,
                rating: ratingOf(white: !topIsWhite),
                isWhite: !topIsWhite,
                selected: selected,
                clockActive: isLive && whiteToMove == !topIsWhite,
                showColorMark: showColorMarks,
                pair: pairs.lookup(
                  topIsWhite ? displayed.blackPlayer : displayed.whitePlayer,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _EventGamePlayerLine extends StatelessWidget {
  const _EventGamePlayerLine({
    required this.game,
    required this.rating,
    required this.isWhite,
    required this.selected,
    required this.clockActive,
    this.showColorMark = false,
    this.pair,
  });

  final TournamentGameSummary game;
  final int rating;
  final bool isWhite;
  final bool selected;
  final bool clockActive;

  /// This line's side is a consultation pair; null for a plain player.
  final ConsultationPair? pair;

  /// Match-play rows keep each player on one line, so the line names its
  /// colour with a small White / Black square instead.
  final bool showColorMark;

  @override
  Widget build(BuildContext context) {
    final clockSeconds =
        isWhite ? game.whiteClockSeconds : game.blackClockSeconds;
    final result = _eventGamePlayerResult(game.status, isWhite: isWhite);
    final phone = isCompactWebLayout(context);
    final trailingStyle = TextStyle(
      color:
          result != null
              ? _eventGameResultColor(context.chessColors, result)
              : clockSeconds != null && clockActive
              ? context.chessColors.accent
              : context.chessColors.secondary,
      fontSize: 12.5,
      fontWeight:
          result == '1' || result == null && clockSeconds != null && clockActive
              ? FontWeight.w700
              : FontWeight.w600,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    return Row(
      key: Key('event-game-${game.id}-${isWhite ? 'white' : 'black'}-line'),
      children: [
        if (showColorMark) ...[
          MatchPlayColorMark(isWhite: isWhite),
          const SizedBox(width: 6),
        ],
        Expanded(
          child: _PlayerCell(
            name: isWhite ? game.whitePlayer : game.blackPlayer,
            federation: isWhite ? game.whiteFederation : game.blackFederation,
            fideId: isWhite ? game.whiteFideId : game.blackFideId,
            title: isWhite ? game.whiteTitle : game.blackTitle,
            rating: rating,
            selected: selected,
            dimmed: !phone && result == '0',
            pair: pair,
          ),
        ),
        const SizedBox(width: 8),
        // Web isolates this exact slot with `contain: layout paint` so "a clock
        // tick cannot dirt the whole row" (.ce-cell in components.css,
        // BoardCell.tsx:11). [RepaintBoundary] is Flutter's primitive for that:
        // the 1 Hz digit repaints this slot, not the row chunk behind it.
        // The slot is also a relayout boundary: a fixed one-line height
        // makes its constraints tight, so the digit change re-lays out this
        // slot only. Without it each 1 Hz tick climbed to the RenderTable and
        // re-measured the intrinsic widths of every cell in the round.
        RepaintBoundary(
          child: _FixedLineSlot(
            key: Key(
              'event-game-${game.id}-${isWhite ? 'white' : 'black'}-trailing',
            ),
            // Room for a clock while one can show. A finished game's score is
            // a glyph or two, and the name gets the rest.
            width: result != null ? 24 : 64,
            style: trailingStyle,
            child:
                result != null
                    ? Text(
                      desktopGamePointsLabel(
                        game.status,
                        isWhite: isWhite,
                        customPoints:
                            isWhite
                                ? game.whiteCustomPoints
                                : game.blackCustomPoints,
                      ),
                      textAlign: TextAlign.right,
                      style: trailingStyle,
                    )
                    : clockSeconds == null
                    ? const SizedBox.shrink()
                    : Align(
                      alignment: Alignment.centerRight,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerRight,
                        child: AtomicCountdownText(
                          clockSeconds: clockSeconds,
                          clockCentiseconds: 0,
                          lastMoveTime: game.lastMoveTime,
                          isActive: clockActive,
                          style: trailingStyle,
                        ),
                      ),
                    ),
          ),
        ),
      ],
    );
  }
}

/// A [width] wide box exactly one line of [style] tall, the height the
/// [Text] inside would take anyway. Tight constraints make the child a
/// relayout boundary.
class _FixedLineSlot extends StatelessWidget {
  const _FixedLineSlot({
    super.key,
    required this.width,
    required this.style,
    required this.child,
  });

  final double width;
  final TextStyle style;
  final Widget child;

  static final Map<(TextStyle, TextScaler), double> _lineHeights = {};

  static double _lineHeight(TextStyle style, TextScaler scaler) {
    return _lineHeights[(style, scaler)] ??= () {
      if (_lineHeights.length > 64) _lineHeights.clear();
      final painter = TextPainter(
        text: TextSpan(text: '0:00:00', style: style),
        textDirection: TextDirection.ltr,
        textScaler: scaler,
        maxLines: 1,
      )..layout();
      final height = painter.height;
      painter.dispose();
      return height;
    }();
  }

  @override
  Widget build(BuildContext context) {
    final merged = DefaultTextStyle.of(context).style.merge(style);
    return SizedBox(
      width: width,
      height: _lineHeight(merged, MediaQuery.textScalerOf(context)),
      child: child,
    );
  }
}

Color _eventGameResultColor(ChessColors palette, String result) {
  return switch (result) {
    '1' => palette.accent,
    '0' => palette.error,
    '½' => palette.secondary,
    _ => palette.muted,
  };
}

String? _eventGamePlayerResult(GameStatus status, {required bool isWhite}) {
  return switch (status) {
    GameStatus.whiteWins => isWhite ? '1' : '0',
    GameStatus.blackWins => isWhite ? '0' : '1',
    GameStatus.draw => '½',
    GameStatus.bothLost => '0',
    _ => null,
  };
}

String _formatDayHeader(String dateKey) {
  if (dateKey == '0000-00-00') return 'Unknown date';
  final date = DateTime.tryParse(dateKey);
  if (date == null) return dateKey;
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final yesterday = today.subtract(const Duration(days: 1));
  final day = DateTime(date.year, date.month, date.day);
  if (day == today) return 'Today';
  if (day == yesterday) return 'Yesterday';
  return DateFormat('EEEE, MMM d').format(date);
}

String _roundKey(TournamentGameSummary game) {
  final roundId = game.roundId.trim();
  if (roundId.isNotEmpty) return roundId;

  final slug = game.roundSlug.trim();
  if (slug.isNotEmpty) return slug.toLowerCase();

  final label = game.roundLabel.trim();
  if (label.isNotEmpty) return label.toLowerCase();

  return 'round-unknown';
}

String _roundTitle(TournamentGameSummary game) {
  final roundName = game.roundName.trim();
  if (roundName.isNotEmpty) return roundName;

  final label = game.roundLabel.trim();
  final compactLabelRound = RegExp(
    r'^r(?:ound)?[\s\-_]*(\d+)$',
    caseSensitive: false,
  ).firstMatch(label);
  if (compactLabelRound != null) {
    return 'Round ${compactLabelRound.group(1)}';
  }

  final slugRound =
      RegExp(
        r'round[\s\-_]*(\d+)',
        caseSensitive: false,
      ).firstMatch(game.roundSlug) ??
      RegExp(
        r'round[\s\-_]*(\d+)',
        caseSensitive: false,
      ).firstMatch(game.roundId);
  if (slugRound != null) return 'Round ${slugRound.group(1)}';

  if (label.isNotEmpty) return _humanizeRoundLabel(label);
  if (game.roundSlug.trim().isNotEmpty) {
    return _humanizeRoundLabel(game.roundSlug);
  }
  if (game.roundId.trim().isNotEmpty) return _humanizeRoundLabel(game.roundId);
  return 'Round';
}

String _humanizeRoundLabel(String value) {
  final normalized = value.trim();
  if (normalized.isEmpty) return 'Round';

  final lower = normalized.toLowerCase();
  if (lower == 'quarterfinal' || lower == 'quarterfinals') {
    return 'Quarterfinals';
  }
  if (lower == 'semifinal' || lower == 'semifinals') {
    return 'Semifinals';
  }
  if (lower == 'final' || lower == 'finals') {
    return 'Finals';
  }

  return normalized
      .replaceAll(RegExp(r'[-_]+'), ' ')
      .split(RegExp(r'\s+'))
      .where((part) => part.isNotEmpty)
      .map((part) => part[0].toUpperCase() + part.substring(1))
      .join(' ');
}

RoundStatus _roundStatus(List<TournamentGameSummary> games) {
  if (games.any(
    (game) => _isActualLiveGame(
      status: game.status,
      hasStarted: game.hasStarted,
      lastMoveTime: game.lastMoveTime,
    ),
  )) {
    return RoundStatus.live;
  }

  if (games.any((game) => game.status.isOngoing && game.hasStarted)) {
    return RoundStatus.ongoing;
  }

  if (games.isNotEmpty && games.every((game) => game.status.isFinished)) {
    return RoundStatus.completed;
  }

  return RoundStatus.upcoming;
}

DateTime? _roundHeaderStartsAt(List<TournamentGameSummary> games) {
  // Prefer the canonical round schedule propagated from the Tournament Games
  // header. `TournamentGameSummary.startsAt` comes from the game row and, for
  // some broadcasts, is the pairing/upload timestamp rather than the actual
  // round time shown in the tournament screen.
  final scheduled =
      games.map((game) => game.roundStartsAt).whereType<DateTime>();
  final scheduledStart = _earliestDateTime(scheduled);
  if (scheduledStart != null) return scheduledStart;

  return _earliestDateTime(
    games.map((game) => game.startsAt).whereType<DateTime>(),
  );
}

DateTime? _earliestDateTime(Iterable<DateTime> dates) {
  DateTime? earliest;
  for (final date in dates) {
    if (earliest == null || date.isBefore(earliest)) {
      earliest = date;
    }
  }
  return earliest;
}

@visibleForTesting
List<TournamentGameSummary> orderEventRailGamesForDisplay(
  Iterable<TournamentGameSummary> games, {
  required bool liveFirst,
}) {
  final ordered = games.toList(growable: false)..sort((a, b) {
    if (liveFirst) {
      final aLive = _isActualLiveGame(
        status: a.status,
        hasStarted: a.hasStarted,
        lastMoveTime: a.lastMoveTime,
      );
      final bLive = _isActualLiveGame(
        status: b.status,
        hasStarted: b.hasStarted,
        lastMoveTime: b.lastMoveTime,
      );
      if (aLive != bLive) return aLive ? -1 : 1;
    }
    return _compareEventGamesInRound(a, b);
  });
  return ordered;
}

int _compareEventGamesInRound(
  TournamentGameSummary a,
  TournamentGameSummary b,
) {
  final aBoard = a.boardNumber;
  final bBoard = b.boardNumber;
  if (aBoard != null && bBoard != null && aBoard != bBoard) {
    return aBoard.compareTo(bBoard);
  }
  if (aBoard != null && bBoard == null) return -1;
  if (aBoard == null && bBoard != null) return 1;

  final aGame = _parseGameNumber(a.roundSlug) ?? _parseGameNumber(a.id);
  final bGame = _parseGameNumber(b.roundSlug) ?? _parseGameNumber(b.id);
  if (aGame != null && bGame != null && aGame != bGame) {
    return aGame.compareTo(bGame);
  }
  if (aGame != null && bGame == null) return -1;
  if (aGame == null && bGame != null) return 1;

  final aStart = _eventGameDateTime(a);
  final bStart = _eventGameDateTime(b);
  if (aStart != null && bStart != null) {
    final startCompare = bStart.compareTo(aStart);
    if (startCompare != 0) return startCompare;
  } else if (aStart != null) {
    return -1;
  } else if (bStart != null) {
    return 1;
  }

  final whiteCompare = a.whitePlayer.compareTo(b.whitePlayer);
  if (whiteCompare != 0) return whiteCompare;
  return a.blackPlayer.compareTo(b.blackPlayer);
}

DateTime? _eventGameDateTime(TournamentGameSummary game) {
  return game.startsAt ?? game.lastMoveTime;
}

int? _parseGameNumber(String value) {
  if (value.trim().isEmpty) return null;
  final match = RegExp(
    r'(?:game|board|match)[\s_\-:.]*?(\d+)',
    caseSensitive: false,
  ).firstMatch(value);
  return match == null ? null : int.tryParse(match.group(1)!);
}

bool _isActualLiveGame({
  required GameStatus status,
  required bool hasStarted,
  required DateTime? lastMoveTime,
}) {
  if (!status.isOngoing || !hasStarted || lastMoveTime == null) {
    return false;
  }
  final timeSinceLastMove = DateTime.now().difference(lastMoveTime);
  return !timeSinceLastMove.isNegative &&
      timeSinceLastMove <= _kSidebarLiveActivityWindow;
}

/// Admits a content action ([DesktopAction.insertMove], [DesktopAction.copy])
/// on rail [games] BEFORE any PGN is resolved or fetched.
///
/// Each game keeps the board's SOURCE provenance, never the ownership of the
/// document on the board, and a Miniatures game is judged by its own date.
/// Rows of a local PGN file are the user's own files and stay free. A denial
/// presents once in this window; nothing is fetched.
@visibleForTesting
bool admitEventRailContentAction(
  ProviderContainer container, {
  required BoardTabGameArgs? activeArgs,
  required Iterable<TournamentGameSummary> games,
  required DesktopAction action,
  required String surface,
}) {
  final args = activeArgs;
  if (args == null) return true;
  final source = args.sourceAccessContext;
  // A published collection's games are read on the board and taken from it
  // only where the collection lets this reader copy them (the server's
  // canCopy, CONTRACT §8). Inserting one into another game is refused for
  // every reader. Not a purchase prompt: the reader already reads them.
  if (source.isCollectionContent) {
    return action == DesktopAction.copy && args.allowGameCopy == true;
  }
  for (final game in games) {
    if (game.localPgnSource != null) continue;
    final request = retargetMiniatureAccessContext(
      source,
      game.lastMoveTime,
    ).copyWith(action: action, quota: DesktopQuota.none, additions: 0);
    if (!admitDesktopAction(container, request, surface: surface)) {
      return false;
    }
  }
  return true;
}

/// The game a rail row stands for, as its event's access rule reads it. An
/// archive row says so itself; other rows share the board's source.
GamesTourModel _railGameForAccess(
  TournamentGameSummary game,
  DesktopAccessContext access,
  BoardTabGameArgs? activeArgs,
) => gamesTourModelFromTournamentSummary(
  game,
  source: switch ((game.gameSource, access.feature)) {
    (GameSource.gamebase, _) ||
    (_, DesktopFeature.gamebase) => GameSource.gamebase,
    (GameSource.twic, _) || (_, DesktopFeature.twic) => GameSource.twic,
    _ => game.sourceBeside(activeArgs?.sourceGame?.source),
  },
);

/// Admits copying rail [games]. The board's own game can be free while others
/// in its list are not, so each row's event is asked: a game that would not
/// open is not copied either. One locked game refuses the whole copy.
@visibleForTesting
Future<bool> admitEventRailCopy(
  ProviderContainer container, {
  required BoardTabGameArgs? activeArgs,
  required Iterable<TournamentGameSummary> games,
}) async {
  const surface = 'board_rail_copy';
  if (!admitEventRailContentAction(
    container,
    activeArgs: activeArgs,
    games: games,
    action: DesktopAction.copy,
    surface: surface,
  )) {
    return false;
  }
  final source = activeArgs?.sourceAccessContext;
  if (source == null ||
      source.isCollectionContent ||
      !container.read(desktopPastEventAccessEnabledProvider)) {
    return true;
  }
  DesktopAccessContext copying(DesktopAccessContext access) => access.copyWith(
    action: DesktopAction.copy,
    quota: DesktopQuota.none,
    additions: 0,
  );
  // A member may copy past games too; no event has to be looked up.
  if (readDesktopAccess(
    container.read,
    copying(desktopGameEventAccessContext(source, past: true)),
  ).isAllowed) {
    return true;
  }
  Future<DesktopAccessContext> resolve(TournamentGameSummary game) {
    final access = retargetMiniatureAccessContext(
      source,
      game.lastMoveTime,
    ).copyWith(action: DesktopAction.openContent);
    return resolveDesktopGameEventAccess(
      container,
      game: _railGameForAccess(game, access, activeArgs),
      access: access,
    );
  }

  // A few at a time: a player's list can name a hundred events. Games of one
  // event and day share a lookup.
  final cloudGames = [
    for (final game in games)
      if (game.localPgnSource == null) game,
  ];
  for (var i = 0; i < cloudGames.length; i += 6) {
    final some = cloudGames.skip(i).take(6);
    for (final resolved in await Future.wait(some.map(resolve))) {
      if (!await requireDesktopAction(
        container,
        copying(resolved),
        surface: surface,
      )) {
        return false;
      }
    }
  }
  return true;
}

Future<void> _insertEventGame({
  required WidgetRef ref,
  required TournamentGameSummary game,
  required String tournamentTitle,
  required BoardTabGameArgs? activeArgs,
}) async {
  final container = ProviderScope.containerOf(ref.context, listen: false);
  final sourceAccess = activeArgs?.sourceAccessContext;
  if (sourceAccess != null &&
      game.localPgnSource == null &&
      container.read(desktopPastEventAccessEnabledProvider)) {
    final access = await resolveDesktopGameEventAccess(
      container,
      game: _railGameForAccess(game, sourceAccess, activeArgs),
      access: sourceAccess.copyWith(action: DesktopAction.insertMove),
    );
    if (!await requireDesktopAction(
          container,
          access,
          surface: 'board_rail_insert',
        ) ||
        !ref.context.mounted) {
      return;
    }
  }
  if (!admitEventRailContentAction(
    container,
    activeArgs: activeArgs,
    games: <TournamentGameSummary>[game],
    action: DesktopAction.insertMove,
    surface: 'board_rail_insert',
  )) {
    return;
  }
  var pgn = game.pgn?.trim() ?? '';
  if (!pgnHasMoves(pgn) && game.id.trim().isNotEmpty) {
    pgn =
        (await ref.read(gameRepositoryProvider).getGamePgn(game.id))?.trim() ??
        '';
  }
  if (!pgnHasMoves(pgn)) return;
  ref
      .read(boardGameInsertRequestProvider.notifier)
      .state = BoardGameInsertRequest(
    id: DateTime.now().microsecondsSinceEpoch,
    pgn: pgn,
    sourceLabel: _sourceLabelFromSummary(game, tournamentTitle),
  );
}

String _sourceLabelFromSummary(
  TournamentGameSummary game,
  String tournamentTitle,
) {
  final result = _resultForSummary(game.status);
  final white = _compactSummaryPlayerCitation(
    game.whitePlayer,
    game.whiteRating,
  );
  final black = _compactSummaryPlayerCitation(
    game.blackPlayer,
    game.blackRating,
  );
  final place = tournamentTitle.trim();
  final year = _summaryYear(game);
  return [
    if (result.isNotEmpty) result,
    if (white.isNotEmpty || black.isNotEmpty) '$white-$black',
    if (place.isNotEmpty) place,
    if (year.isNotEmpty) year,
  ].join(' ');
}

String _compactSummaryPlayerCitation(String rawName, int rating) {
  final clean = rawName.replaceAll(RegExp(r'\s+'), ' ').trim();
  if (clean.isEmpty) return '';
  final parts =
      clean.split(RegExp(r'[ ,]+')).where((p) => p.isNotEmpty).toList();
  final last = parts.isEmpty ? clean : parts.first;
  final initial = parts.length >= 2 ? ',${parts[1].substring(0, 1)}' : '';
  final ratingText = rating > 0 ? ' ($rating)' : '';
  return '$last$initial$ratingText';
}

String _summaryYear(TournamentGameSummary game) {
  final date = game.lastMoveTime ?? game.startsAt;
  return date == null ? '' : date.year.toString();
}

String _resultForSummary(GameStatus status) => switch (status) {
  GameStatus.whiteWins => '1-0',
  GameStatus.blackWins => '0-1',
  GameStatus.draw => '½-½',
  GameStatus.bothLost => '0-0',
  _ => '',
};

Future<bool> _confirmReplaceActiveBoardGameIfNeeded({
  required WidgetRef ref,
  required BuildContext? context,
  required TournamentGameSummary nextGame,
  required bool inNewTab,
}) async {
  if (inNewTab) return true;

  final activeTabId = ref.read(desktopTabsProvider).activeId;
  if (activeTabId == null) return true;

  final activeArgs = ref.read(boardTabGameArgsByTabIdProvider)[activeTabId];
  final selectedId = activeArgs?.gameListSelectedId ?? activeArgs?.gameId;
  // Re-opening the already selected game would rebuild the active Board tab
  // and can discard local analysis for no user-visible benefit. Treat it as
  // a no-op unless the caller explicitly asked for a new tab.
  if (selectedId == nextGame.id) return false;

  if (!boardTabHasUnsavedAnalysis(tabId: activeTabId, read: ref.read)) {
    return true;
  }

  if (context == null || !context.mounted) return false;
  if (_eventGameReplacementConfirmationOpen) return false;
  _eventGameReplacementConfirmationOpen = true;
  return confirmDiscardBoardAnalysis(
    context,
  ).whenComplete(() => _eventGameReplacementConfirmationOpen = false);
}

class _EventGameOpenSeed {
  const _EventGameOpenSeed({required this.game, this.sourceGame});

  final TournamentGameSummary game;
  final GamesTourModel? sourceGame;
}

Future<_EventGameOpenSeed> _resolveEventGameOpenSeed({
  required GameRepository gameRepository,
  required TournamentGameSummary game,
}) async {
  final gameId = game.id.trim();
  if (gameId.isEmpty) return _EventGameOpenSeed(game: game);

  try {
    final latestRow = await gameRepository.getGameWithPGN(gameId);
    final latestModel = GamesTourModel.fromGame(latestRow);
    final hydratedSummary = tournamentSummaryWithArbitratedLiveGame(
      structuralSummary: game,
      liveGame: latestModel,
    );
    return _EventGameOpenSeed(game: hydratedSummary, sourceGame: latestModel);
  } catch (_) {
    return _EventGameOpenSeed(game: game);
  }
}

@visibleForTesting
TournamentGameSummary selectFreshestEventSummaryForOpen({
  required TournamentGameSummary current,
  required TournamentGameSummary incoming,
}) {
  if (current.id != incoming.id) return current;
  if (_shouldUseIncomingEventSummary(current, incoming) ||
      _incomingSummaryHasRicherPgn(current, incoming)) {
    return _mergeFreshEventGameSummary(current, incoming);
  }
  return current;
}

bool _shouldUseIncomingEventSummary(
  TournamentGameSummary current,
  TournamentGameSummary incoming,
) {
  final currentTime = current.lastMoveTime;
  final incomingTime = incoming.lastMoveTime;
  if (currentTime != null && incomingTime != null) {
    if (incomingTime.isBefore(currentTime)) return false;
    if (incomingTime.isAfter(currentTime)) return true;
  } else if (currentTime != null && incomingTime == null) {
    return false;
  } else if (currentTime == null && incomingTime != null) {
    return true;
  }

  if (current.status.isOngoing && incoming.status.isFinished) return true;
  if (current.status.isFinished && incoming.status.isOngoing) return false;

  final currentPly = _knownSummaryPly(current);
  final incomingPly = _knownSummaryPly(incoming);
  if (currentPly != null && incomingPly != null) {
    if (incomingPly < currentPly) return false;
    if (incomingPly > currentPly) return true;
  } else if (currentPly != null && incomingPly == null) {
    return false;
  } else if (currentPly == null && incomingPly != null) {
    return true;
  }

  final currentFen = current.fen?.trim();
  final incomingFen = incoming.fen?.trim();
  if ((currentFen == null || currentFen.isEmpty) &&
      incomingFen != null &&
      incomingFen.isNotEmpty) {
    return true;
  }

  return current.status != incoming.status &&
      incoming.status != GameStatus.unknown;
}

bool _incomingSummaryHasRicherPgn(
  TournamentGameSummary current,
  TournamentGameSummary incoming,
) {
  if (current.status.isFinished && !incoming.status.isFinished) return false;
  final incomingPgnLength = incoming.pgn?.trim().length ?? 0;
  final currentPgnLength = current.pgn?.trim().length ?? 0;
  if (incomingPgnLength <= currentPgnLength) return false;

  final currentTime = current.lastMoveTime;
  final incomingTime = incoming.lastMoveTime;
  if (currentTime != null &&
      incomingTime != null &&
      incomingTime.isBefore(currentTime)) {
    return false;
  }

  final currentPly = _knownSummaryPly(current);
  final incomingPly = _knownSummaryPly(incoming);
  if (currentPly != null && incomingPly != null && incomingPly < currentPly) {
    return false;
  }
  if (currentPly != null && incomingPly == null) return false;

  return true;
}

int? _knownSummaryPly(TournamentGameSummary game) {
  final pgnPly = resolveFinalPositionFromPgn(game.pgn)?.moveCount;
  final fenPly = plyFromFen(game.fen);
  if (pgnPly == null) return fenPly;
  if (fenPly == null) return pgnPly;
  return pgnPly > fenPly ? pgnPly : fenPly;
}

List<TournamentGameSummary> _replaceEventSummary(
  List<TournamentGameSummary> games,
  TournamentGameSummary selected,
) {
  if (games.isEmpty) return games;
  final index = games.indexWhere((game) => game.id == selected.id);
  if (index < 0) return games;

  final next = List<TournamentGameSummary>.from(games);
  next[index] = selected;
  return next;
}

GameRepository? _tryReadGameRepositoryForEventOpen({
  required WidgetRef ref,
  required BuildContext? context,
  required ProviderContainer? container,
}) {
  try {
    if (container != null) return container.read(gameRepositoryProvider);
    if (context != null && context.mounted) {
      return ProviderScope.containerOf(
        context,
        listen: false,
      ).read(gameRepositoryProvider);
    }
    return ref.read(gameRepositoryProvider);
  } catch (_) {
    return null;
  }
}

final _railOpenRequestByContainer = Expando<Object>();

/// Explicit recovery action offered when a local database row could not be
/// opened: re-index the changed source from disk, then re-scan the Library node
/// when one is mounted. It never opens the game by itself — the user retries
/// the row, and by then the fresh cache carries verifiable coordinates.
Future<void> _refreshLocalDatabaseSource({
  required ProviderContainer container,
  required TournamentGameSummary game,
  required BuildContext context,
}) async {
  final sourcePath = game.localPgnSource?.sourcePath.trim() ?? '';
  if (sourcePath.isEmpty) return;
  try {
    await container
        .read(localChessDatabaseRepositoryProvider)
        .reconcileLocalPgnCacheFromFile(databasePath: sourcePath);
    await container
        .read(localChessLibraryProvider.notifier)
        .refreshSavedFile(sourcePath);
    if (context.mounted) {
      showDesktopToast(context, 'Database refreshed — open the game again.');
    }
  } catch (_) {
    if (context.mounted) {
      showDesktopToast(
        context,
        'Could not refresh the local database.',
        error: true,
      );
    }
  }
}

final _localRailOpenPendingProvider = StateProvider.autoDispose.family<
  ({Object request, BoardTabGameArgs? ownerArgs, String label})?,
  String
>((ref, tabId) => null);

Future<void> _openEventGame({
  required WidgetRef ref,
  BuildContext? context,
  ProviderContainer? container,
  required _GameListKind kind,
  required TournamentGameSummary game,
  required List<TournamentGameSummary> eventGames,
  required String tournamentTitle,
  required BoardTabGameArgs? activeArgs,
  bool inNewTab = false,
  bool inNewWindow = false,
  // Only a new tab can open in the background (a drag into a split, a
  // background new-tab gesture); replacing the board always shows it.
  bool focus = true,
}) async {
  final ownerContext = context ?? ref.context;
  final ownerContainer =
      container ?? ProviderScope.containerOf(ownerContext, listen: false);
  final request = Object();
  if (!inNewTab && !inNewWindow) {
    _railOpenRequestByContainer[ownerContainer] = request;
  }
  final ownerTabs = ownerContainer.read(desktopTabsProvider);
  final ownerArgs =
      ownerContainer.read(boardTabGameArgsByTabIdProvider)[ownerTabs.activeId];
  final ownerSession =
      ownerContainer.read(boardPaneSessionByTabIdProvider)[ownerTabs.activeId];
  final inPlaceReplacement = !inNewTab && !inNewWindow;
  final phoneReplacement =
      inPlaceReplacement && isCompactWebLayout(ownerContext);
  bool stillOwnsOpen() =>
      ownerContext.mounted &&
      (!inPlaceReplacement ||
          (identical(_railOpenRequestByContainer[ownerContainer], request) &&
              ownerContainer.read(desktopTabsProvider).activeId ==
                  ownerTabs.activeId)) &&
      (!phoneReplacement ||
          _selectedGameIdForArgs(
                ownerContainer.read(boardTabGameArgsByTabIdProvider)[ownerTabs
                    .activeId],
              ) ==
              _selectedGameIdForArgs(ownerArgs)) &&
      (kind != _GameListKind.database ||
          inNewTab ||
          inNewWindow ||
          (identical(_railOpenRequestByContainer[ownerContainer], request) &&
              identical(ownerContainer.read(desktopTabsProvider), ownerTabs) &&
              identical(
                ownerContainer.read(boardPaneSessionByTabIdProvider)[ownerTabs
                    .activeId],
                ownerSession,
              ) &&
              identical(
                ownerContainer.read(boardTabGameArgsByTabIdProvider)[ownerTabs
                    .activeId],
                ownerArgs,
              )));
  final GameRepository? gameRepository =
      kind == _GameListKind.database
          ? null
          : _tryReadGameRepositoryForEventOpen(
            ref: ref,
            context: context,
            container: container,
          );

  // The next game of a rail keeps the rail's SOURCE provenance; owning the
  // current document never carries to it, and a Miniatures rail judges the
  // next game by its own date. Denied => no replace prompt, no local hydrate,
  // no open-seed fetch, and the active board is untouched.
  DesktopAccessContext? railAccess =
      activeArgs == null
          ? null
          : retargetMiniatureAccessContext(
            activeArgs.sourceAccessContext,
            game.lastMoveTime,
          );
  if (railAccess != null &&
      game.localPgnSource == null &&
      ownerContainer.read(desktopPastEventAccessEnabledProvider)) {
    railAccess = await resolveDesktopGameEventAccess(
      ownerContainer,
      game: _railGameForAccess(game, railAccess, activeArgs),
      access: railAccess,
    );
    if (!stillOwnsOpen() ||
        !await requireDesktopAction(
          ownerContainer,
          railAccess,
          surface: 'board_rail_open',
        ) ||
        !stillOwnsOpen()) {
      return;
    }
  }
  if (railAccess != null &&
      !(kind == _GameListKind.database && game.localPgnSource != null) &&
      !admitBoardSourceOpen(
        ownerContainer,
        railAccess,
        surface: 'board_rail_open',
      )) {
    return;
  }
  if (context != null && !context.mounted) return;
  if (!inNewTab &&
      !inNewWindow &&
      ownerContainer.read(desktopTabsProvider).activeId == ownerTabs.activeId) {
    final wall = ownerContainer.read(visibleBoardSplitProvider);
    if (wall != null) {
      final byTab = ownerContainer.read(boardTabGameArgsByTabIdProvider);
      for (final tabId in wall.watchedTabIds) {
        final watched = byTab[tabId];
        if (watched?.gameListSelectedId != game.id &&
            watched?.gameId != game.id) {
          continue;
        }
        ownerContainer.read(desktopTabsProvider.notifier).activate(tabId);
        return;
      }
    }
  }
  if (!await _confirmReplaceActiveBoardGameIfNeeded(
    ref: ref,
    context: context,
    nextGame: game,
    inNewTab: inNewTab || inNewWindow,
  )) {
    return;
  }
  if (!stillOwnsOpen()) return;

  TournamentGameSummary localGame = game;
  if (kind == _GameListKind.database && game.localPgnSource != null) {
    final pendingProvider = _localRailOpenPendingProvider(
      ownerTabs.activeId ?? '',
    );
    ownerContainer.read(pendingProvider.notifier).state = (
      request: request,
      ownerArgs: ownerArgs,
      label: 'Opening ${game.whitePlayer} vs ${game.blackPlayer}…',
    );
    try {
      final source = activeArgs?.databaseGamesContinuation?.argument;
      if (source is LocalBoardGamesSource) {
        localGame = await source.prepareSelection(
          ownerContainer.read(localChessDatabaseRepositoryProvider),
          game,
        );
        if (!stillOwnsOpen()) return;
      }
      localGame = await ownerContainer.read(retainedLocalPgnHydratorProvider)(
        localGame,
      );
    } catch (error) {
      if (stillOwnsOpen() && context != null && context.mounted) {
        final failedOpenContext = context;
        final refreshable = error is LocalPgnGameUnavailableException;
        showDesktopToast(
          failedOpenContext,
          localPgnOpenErrorMessage(error),
          error: true,
          actionLabel: refreshable ? 'Refresh' : null,
          onAction:
              refreshable
                  ? () => _refreshLocalDatabaseSource(
                    container: ownerContainer,
                    game: game,
                    context: failedOpenContext,
                  )
                  : null,
        );
      }
      return; // Never fall back to the stale inline PGN or a remote id.
    } finally {
      // An older completion must not erase a newer request's feedback. Do not
      // recreate an auto-disposed rail merely to clear its pending state.
      if (ownerContext.mounted &&
          ownerContainer.exists(pendingProvider) &&
          identical(ownerContainer.read(pendingProvider)?.request, request)) {
        ownerContainer.read(pendingProvider.notifier).state = null;
      }
    }
    if (!stillOwnsOpen()) return;
  }

  GamesTourModel? fallbackSourceGameFor(TournamentGameSummary summary) =>
      summary.tourId.trim().isEmpty
          ? null
          : gamesTourModelFromTournamentSummary(
            summary,
            source: summary.sourceBeside(activeArgs?.sourceGame?.source),
          );

  // Event-rail switches replace the active board immediately from the summary
  // we already hold (avoiding a blanking wait or stream teardown), then
  // hydrate the full PGN + authoritative row into the same tab in place.
  if (kind == _GameListKind.event && !inNewTab && !inNewWindow) {
    final immediatePgn = game.pgn?.trim() ?? '';
    if (activeArgs?.eventPlayerScope == null) {
      ownerContainer.read(tournamentGamesProvider.notifier).markActive(game.id);
    }
    final initialArgs = BoardTabGameArgs(
      gameId: game.id,
      pgn: immediatePgn,
      label:
          activeArgs?.eventPlayerScope != null
              ? (activeArgs!.eventPlayerScope!).title
              : game.name.isEmpty
              ? '${game.whitePlayer} vs ${game.blackPlayer}'
              : game.name,
      whiteName: game.whitePlayer,
      blackName: game.blackPlayer,
      whiteFederation: game.whiteFederation,
      blackFederation: game.blackFederation,
      whiteTitle: game.whiteTitle,
      blackTitle: game.blackTitle,
      whiteRating: game.whiteRating,
      blackRating: game.blackRating,
      whiteFideId: game.whiteFideId,
      blackFideId: game.blackFideId,
      fenSeed: game.fen,
      sourceGame: fallbackSourceGameFor(game),
      eventBroadcastId: activeArgs?.eventBroadcastId,
      viewSource: activeArgs?.viewSource ?? ChessboardView.tour,
      tournamentTitle: tournamentTitle,
      eventGames: eventGames,
      eventGamesKey: eventGamesKeyForSummary(game, activeArgs),
      eventGamesContinuation: activeArgs?.eventGamesContinuation,
      eventPlayerScope: activeArgs?.eventPlayerScope,
      routeTitle: activeArgs?.routeTitle ?? '',
      routeGames: activeArgs?.routeGames ?? const <TournamentGameSummary>[],
      routeGamesContinuation: activeArgs?.routeGamesContinuation,
      gameListSelectedId: game.id,
      accessContext: railAccess,
    );
    final tabId = openBoardGameTabFromContainer(
      ownerContainer,
      initialArgs,
      focus: true,
      reuseExisting: false,
      replaceActive: true,
    );
    if (gameRepository == null || tabId.isEmpty) return;

    final openSeed = await _resolveEventGameOpenSeed(
      gameRepository: gameRepository,
      game: game,
    );
    if (!ownerContext.mounted ||
        !identical(_railOpenRequestByContainer[ownerContainer], request)) {
      return;
    }
    final openGame = openSeed.game;
    final hydratedPgn = openGame.pgn?.trim() ?? '';
    final hydratedSource = openSeed.sourceGame;
    ownerContainer.read(boardTabGameArgsByTabIdProvider.notifier).update((
      tabs,
    ) {
      final current = tabs[tabId];
      if (current == null || current.gameId != game.id) return tabs;
      final shouldUpdatePgn =
          hydratedPgn.isNotEmpty &&
          hydratedPgn != current.pgn.trim() &&
          (pgnHasMoves(hydratedPgn) || !pgnHasMoves(current.pgn));
      final hydratedFen = openGame.fen?.trim();
      final shouldUpdateFen =
          hydratedFen != null &&
          hydratedFen.isNotEmpty &&
          hydratedFen != current.fenSeed?.trim();
      final shouldUpdateSource =
          hydratedSource != null && current.sourceGame != hydratedSource;
      final hydratedEventGames = _replaceEventSummary(
        current.eventGames,
        openGame,
      );
      if (!shouldUpdatePgn &&
          !shouldUpdateFen &&
          !shouldUpdateSource &&
          identical(hydratedEventGames, current.eventGames)) {
        return tabs;
      }
      return <String, BoardTabGameArgs>{
        ...tabs,
        tabId: current.copyWith(
          retainedSeedIdentity: current.retainedSeedIdentity ?? current,
          pgn: shouldUpdatePgn ? hydratedPgn : null,
          fenSeed: shouldUpdateFen ? hydratedFen : null,
          sourceGame: shouldUpdateSource ? hydratedSource : null,
          whiteName: openGame.whitePlayer,
          blackName: openGame.blackPlayer,
          whiteFederation: openGame.whiteFederation,
          blackFederation: openGame.blackFederation,
          whiteTitle: openGame.whiteTitle,
          blackTitle: openGame.blackTitle,
          whiteRating: openGame.whiteRating,
          blackRating: openGame.blackRating,
          whiteFideId: openGame.whiteFideId,
          blackFideId: openGame.blackFideId,
          eventGames:
              identical(hydratedEventGames, current.eventGames)
                  ? null
                  : hydratedEventGames,
        ),
      };
    });
    return;
  }

  final reportsContinuationKey =
      kind == _GameListKind.source &&
              activeArgs?.routeGamesContinuation?.kind ==
                  BoardTabGamesContinuationKind.reports &&
              activeArgs?.routeGamesContinuation?.argument is ReportsQuery
          ? activeArgs!.routeGamesContinuation!.argument! as ReportsQuery
          : null;
  final isReportsSource =
      kind == _GameListKind.source &&
      (reportsContinuationKey != null ||
          activeArgs?.revealReportOnOpen == true);
  GamesTourModel? preloadedReportModel;
  if (isReportsSource &&
      reportsContinuationKey != null &&
      ownerContainer.exists(reportsFeedProvider(reportsContinuationKey))) {
    for (final item
        in ownerContainer
            .read(reportsFeedProvider(reportsContinuationKey))
            .items) {
      if (item.gameId == game.id) {
        preloadedReportModel = item;
        break;
      }
    }
  }
  final hasCompleteSavedReportSeed =
      isReportsSource &&
      game.status.isFinished &&
      hasSavedGameReport(preloadedReportModel?.pgn ?? game.pgn);

  final openSeed =
      gameRepository == null
          ? _EventGameOpenSeed(game: localGame)
          : hasCompleteSavedReportSeed
          ? _EventGameOpenSeed(
            game:
                preloadedReportModel != null
                    ? tournamentSummaryWithArbitratedLiveGame(
                      structuralSummary: game,
                      liveGame: preloadedReportModel,
                    )
                    : game,
            sourceGame: preloadedReportModel,
          )
          : await _resolveEventGameOpenSeed(
            gameRepository: gameRepository,
            game: game,
          );
  if (!stillOwnsOpen()) return;
  final openGame = openSeed.game;
  final openEventGames = _replaceEventSummary(eventGames, openGame);

  if (kind == _GameListKind.database) {
    final pgn = openGame.pgn?.trim() ?? '';
    final hasPlayableLocalPgn = pgnHasMoves(pgn);
    final localPgnSaveOrigin = _localPgnSaveOriginForSummary(openGame);
    final args = BoardTabGameArgs(
      // A local database id is not a Supabase id. Keep it detached even if
      // the file can no longer be read, so a failed local lookup never binds
      // the board to an unrelated remote stream.
      gameId:
          hasPlayableLocalPgn || localPgnSaveOrigin != null
              ? null
              : openGame.id,
      pgn: pgn,
      label:
          activeArgs?.eventPlayerScope != null
              ? (activeArgs!.eventPlayerScope!).title
              : openGame.name.isEmpty
              ? '${openGame.whitePlayer} vs ${openGame.blackPlayer}'
              : openGame.name,
      whiteName: openGame.whitePlayer,
      blackName: openGame.blackPlayer,
      whiteFederation: openGame.whiteFederation,
      blackFederation: openGame.blackFederation,
      whiteTitle: openGame.whiteTitle,
      blackTitle: openGame.blackTitle,
      whiteRating: openGame.whiteRating,
      blackRating: openGame.blackRating,
      whiteFideId: openGame.whiteFideId,
      blackFideId: openGame.blackFideId,
      fenSeed: openGame.fen,
      initialFen: activeArgs?.initialFen ?? openGame.fen,
      viewSource: activeArgs?.viewSource ?? ChessboardView.tour,
      databaseTitle: tournamentTitle,
      databaseGames: openEventGames,
      databaseGamesPagination: activeArgs?.databaseGamesPagination,
      databaseGamesContinuation: activeArgs?.databaseGamesContinuation,
      localOpeningTreeIndex: activeArgs?.localOpeningTreeIndex,
      localOpeningTreeTitle: activeArgs?.localOpeningTreeTitle ?? '',
      enableLocalOpeningTreePicker:
          activeArgs?.enableLocalOpeningTreePicker ?? false,
      hideLocalOpeningTreePicker:
          activeArgs?.hideLocalOpeningTreePicker ?? false,
      gameListSelectedId: openGame.id,
      librarySaveOrigin: localPgnSaveOrigin,
      accessContext: railAccess,
      // A collection's next game keeps the collection's copy and save
      // verdicts (CONTRACT §8); any other source starts from the default.
      allowGameCopy:
          railAccess?.isCollectionContent ?? false
              ? activeArgs?.allowGameCopy
              : null,
      allowGameSave:
          railAccess?.isCollectionContent ?? false
              ? activeArgs?.allowGameSave
              : null,
      // And each game's own copy level (CONTRACT §10), by game id.
      gameCopyLevels:
          (railAccess?.isCollectionContent ?? false
              ? activeArgs?.gameCopyLevels
              : null) ??
          const <String, CollectionCopyLevel>{},
      // And each game's own video, by the same id.
      collectionVideos:
          railAccess?.isCollectionContent ?? false
              ? activeArgs?.collectionVideos
              : null,
    );

    if (inNewWindow) {
      await openBoardGameWindow(ref, args);
      return;
    }

    openBoardGameTabFromContainer(
      ownerContainer,
      args,
      focus: focus || !inNewTab,
      reuseExisting: false,
      replaceActive: !inNewTab,
    );
    return;
  }

  if (kind == _GameListKind.source) {
    final pgn = openGame.pgn?.trim() ?? '';
    final eventSeed = _replaceEventSummary(
      _eventSeedForSourceGame(openGame, activeArgs),
      openGame,
    );
    // Only the games whose story opens at its moment (Missed Chance,
    // Brilliant) keep a landing ply; with several types each game's own
    // story type decides.
    final feedState =
        reportsContinuationKey != null &&
                ownerContainer.exists(
                  reportsFeedProvider(reportsContinuationKey),
                )
            ? ownerContainer.read(reportsFeedProvider(reportsContinuationKey))
            : null;
    final feedStoryPlies =
        feedState == null
            ? const <String, int>{}
            : reportOpeningStoryPlies(
              storyPlies: feedState.storyPlies,
              storyTypes: feedState.storyTypes,
              fallbackType: reportsQuerySingleType(reportsContinuationKey!),
            );
    final mergedStoryPlies =
        !isReportsSource
            ? const <String, int>{}
            : feedStoryPlies.isEmpty
            ? (activeArgs?.reportStoryPlies ?? const <String, int>{})
            : Map<String, int>.unmodifiable(<String, int>{
              ...?activeArgs?.reportStoryPlies,
              ...feedStoryPlies,
            });
    final nextInitialFen =
        isReportsSource
            ? reportInitialFenForStoryPly(
              gameId: openGame.id,
              pgn: pgn,
              storyPlies: mergedStoryPlies,
            )
            : activeArgs?.initialFen;
    final args = BoardTabGameArgs(
      gameId: openGame.id,
      pgn: pgn,
      label:
          activeArgs?.eventPlayerScope != null
              ? (activeArgs!.eventPlayerScope!).title
              : openGame.name.isEmpty
              ? '${openGame.whitePlayer} vs ${openGame.blackPlayer}'
              : openGame.name,
      whiteName: openGame.whitePlayer,
      blackName: openGame.blackPlayer,
      whiteFederation: openGame.whiteFederation,
      blackFederation: openGame.blackFederation,
      whiteTitle: openGame.whiteTitle,
      blackTitle: openGame.blackTitle,
      whiteRating: openGame.whiteRating,
      blackRating: openGame.blackRating,
      whiteFideId: openGame.whiteFideId,
      blackFideId: openGame.blackFideId,
      fenSeed: openGame.fen,
      initialFen: nextInitialFen,
      revealReportOnOpen:
          isReportsSource ? (activeArgs?.revealReportOnOpen ?? false) : false,
      reportStoryPlies: mergedStoryPlies,
      sourceGame: openSeed.sourceGame ?? fallbackSourceGameFor(openGame),
      eventBroadcastId: activeArgs?.eventBroadcastId,
      viewSource: activeArgs?.viewSource ?? ChessboardView.tour,
      tournamentTitle: _eventTitleForGame(openGame, activeArgs),
      eventGames: eventSeed,
      eventGamesLoading: false,
      eventGamesKey: eventGamesKeyForSummary(openGame, activeArgs),
      eventGamesContinuation: activeArgs?.eventGamesContinuation,
      eventPlayerScope: activeArgs?.eventPlayerScope,
      routeTitle: tournamentTitle,
      routeGames: openEventGames,
      routeGamesContinuation: activeArgs?.routeGamesContinuation,
      gameListSelectedId: openGame.id,
      accessContext: railAccess,
    );

    if (inNewWindow) {
      await openBoardGameWindow(ref, args);
      return;
    }

    openBoardGameTabFromContainer(
      ownerContainer,
      args,
      focus: focus || !inNewTab,
      reuseExisting: false,
      replaceActive: !inNewTab,
    );
    return;
  }

  final pgn = openGame.pgn?.trim() ?? '';
  if (!inNewTab && !inNewWindow && activeArgs?.eventPlayerScope == null) {
    ownerContainer
        .read(tournamentGamesProvider.notifier)
        .markActive(openGame.id);
  }

  final args = BoardTabGameArgs(
    gameId: openGame.id,
    pgn: pgn,
    label:
        activeArgs?.eventPlayerScope != null
            ? (activeArgs!.eventPlayerScope!).title
            : openGame.name.isEmpty
            ? '${openGame.whitePlayer} vs ${openGame.blackPlayer}'
            : openGame.name,
    whiteName: openGame.whitePlayer,
    blackName: openGame.blackPlayer,
    whiteFederation: openGame.whiteFederation,
    blackFederation: openGame.blackFederation,
    whiteTitle: openGame.whiteTitle,
    blackTitle: openGame.blackTitle,
    whiteRating: openGame.whiteRating,
    blackRating: openGame.blackRating,
    whiteFideId: openGame.whiteFideId,
    blackFideId: openGame.blackFideId,
    fenSeed: openGame.fen,
    sourceGame: openSeed.sourceGame ?? fallbackSourceGameFor(openGame),
    eventBroadcastId: activeArgs?.eventBroadcastId,
    viewSource: activeArgs?.viewSource ?? ChessboardView.tour,
    tournamentTitle: tournamentTitle,
    eventGames: openEventGames,
    eventGamesKey: eventGamesKeyForSummary(openGame, activeArgs),
    eventGamesContinuation: activeArgs?.eventGamesContinuation,
    eventPlayerScope: activeArgs?.eventPlayerScope,
    routeTitle: activeArgs?.routeTitle ?? '',
    routeGames: activeArgs?.routeGames ?? const <TournamentGameSummary>[],
    routeGamesContinuation: activeArgs?.routeGamesContinuation,
    gameListSelectedId: openGame.id,
    accessContext: railAccess,
  );

  if (inNewWindow) {
    await openBoardGameWindow(ref, args);
    return;
  }

  openBoardGameTabFromContainer(
    ownerContainer,
    args,
    focus: focus || !inNewTab,
    reuseExisting: false,
    replaceActive: !inNewTab,
  );
}

BoardTabEventGamesKey? eventGamesKeyForSummary(
  TournamentGameSummary game,
  BoardTabGameArgs? activeArgs,
) {
  final sourceOwnsSmartCollection =
      activeArgs?.routeGamesContinuation?.kind ==
      BoardTabGamesContinuationKind.smartGames;
  if (sourceOwnsSmartCollection ||
      hasCombinedTournamentSources(
        (activeArgs?.eventGames ?? const <TournamentGameSummary>[]).map(
          (game) => game.tourId,
        ),
      ) ||
      activeArgs?.eventPlayerScope != null ||
      activeArgs?.viewSource == ChessboardView.favScorecard) {
    return null;
  }
  final tourId = game.tourId.trim();
  // A local/database/source row without a canonical tournament id must not
  // inherit the previously selected event. That would keep polling and
  // merging an unrelated tournament after the source switch.
  if (tourId.isEmpty) return null;
  return BoardTabEventGamesKey(
    tourId: tourId,
    selectedGameId: game.id,
    selectedRoundId: game.roundId,
    selectedBoardNumber: game.boardNumber,
  );
}

BoardTabLibrarySaveOrigin? _localPgnSaveOriginForSummary(
  TournamentGameSummary game,
) {
  final source = game.localPgnSource;
  if (source == null || source.sourcePath.trim().isEmpty) return null;
  return BoardTabLibrarySaveOrigin.localPgnFile(
    sourcePath: source.sourcePath,
    sourceIndex: source.sourceIndex,
    sourceFileGameCount: source.sourceFileGameCount,
    sourcePgnFingerprint: source.pgnFingerprint,
    sourceRecordRevision: source.recordRevision,
    title: source.title,
  );
}

List<TournamentGameSummary> _eventSeedForSourceGame(
  TournamentGameSummary game,
  BoardTabGameArgs? activeArgs,
) {
  final currentEvent =
      activeArgs?.eventGames ?? const <TournamentGameSummary>[];
  if (currentEvent.any((summary) => summary.id == game.id)) {
    return currentEvent;
  }
  return <TournamentGameSummary>[game];
}

String _eventTitleForGame(
  TournamentGameSummary game,
  BoardTabGameArgs? activeArgs,
) {
  final currentEvent =
      activeArgs?.eventGames ?? const <TournamentGameSummary>[];
  if (currentEvent.any((summary) => summary.id == game.id)) {
    final title = activeArgs?.tournamentTitle.trim() ?? '';
    if (title.isNotEmpty) return title;
  }
  final slug = game.tourSlug.trim();
  if (slug.isNotEmpty) return _humanizeContextLabel(slug);
  final tourId = game.tourId.trim();
  return tourId.isEmpty ? '' : tourId;
}

String _humanizeContextLabel(String value) {
  final text = value.trim();
  if (text.isEmpty) return '';
  return text
      .replaceAll(RegExp(r'[-_]+'), ' ')
      .split(RegExp(r'\s+'))
      .where((part) => part.isNotEmpty)
      .map((part) {
        final lower = part.toLowerCase();
        return '${lower[0].toUpperCase()}${lower.substring(1)}';
      })
      .join(' ');
}

class _DatabaseGamesList extends ConsumerWidget {
  const _DatabaseGamesList({
    required this.controller,
    required this.games,
    required this.copyScopeGames,
    required this.selectedGameId,
    required this.selectedGameIds,
    required this.highlightedGameId,
    required this.selectedRowKey,
    required this.tournamentTitle,
    required this.activeArgs,
    required this.isLoadingMoreDatabase,
    required this.databaseHasMore,
    required this.databaseLoadError,
    required this.activeContinuation,
    required this.isLoadingMoreContinuation,
    required this.continuationHasMore,
    required this.continuationLoadError,
    required this.isLoading,
    required this.onHighlightGame,
    required this.onRangeHighlightGame,
  });

  final ScrollController controller;
  final List<TournamentGameSummary> games;
  final List<TournamentGameSummary> copyScopeGames;
  final String? selectedGameId;
  final Set<String> selectedGameIds;
  final String? highlightedGameId;
  final GlobalKey? selectedRowKey;
  final String tournamentTitle;
  final BoardTabGameArgs? activeArgs;
  final bool isLoadingMoreDatabase;
  final bool databaseHasMore;
  final String? databaseLoadError;
  final BoardTabGamesContinuation? activeContinuation;
  final bool isLoadingMoreContinuation;
  final bool continuationHasMore;
  final String? continuationLoadError;
  final bool isLoading;
  final void Function(TournamentGameSummary game) onHighlightGame;
  final void Function(TournamentGameSummary game) onRangeHighlightGame;

  String? get _activeSelectionId => highlightedGameId ?? selectedGameId;

  bool _isSelected(TournamentGameSummary game) {
    if (selectedGameIds.isNotEmpty) return selectedGameIds.contains(game.id);
    return game.id == _activeSelectionId;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final compact = isCompactWebLayout(context);
    final showDatabasePagination =
        isLoadingMoreDatabase || databaseHasMore || databaseLoadError != null;
    final showContinuationPagination =
        activeContinuation != null &&
        (isLoadingMoreContinuation ||
            continuationHasMore ||
            continuationLoadError != null);
    final itemCount =
        games.length +
        (showDatabasePagination ? 1 : 0) +
        (showContinuationPagination ? 1 : 0) +
        (isLoading ? 1 : 0);

    return ListView.builder(
      controller: controller,
      physics: const DesktopScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(8, 6, 8, 10),
      itemCount: itemCount,
      itemBuilder: (context, index) {
        if (index < games.length) {
          final game = games[index];
          Future<void> openGame({required bool inNewTab, bool focus = true}) =>
              _openEventGame(
                ref: ref,
                context: context,
                container: ProviderScope.containerOf(context, listen: false),
                kind: _GameListKind.database,
                game: game,
                eventGames: copyScopeGames,
                tournamentTitle: tournamentTitle,
                activeArgs: activeArgs,
                inNewTab: inNewTab,
                focus: focus,
              );

          return _DatabaseGameRow(
            key: game.id == _activeSelectionId ? selectedRowKey : null,
            game: game,
            selected: _isSelected(game),
            openContextMenuOnLongPress: compact,
            dragPayload:
                compact
                    ? null
                    : GameTabDragPayload(
                      id: game.id,
                      label: gameDragLabel(game.whitePlayer, game.blackPlayer),
                      spawn:
                          (_, {required focus}) =>
                              openGame(inNewTab: true, focus: focus),
                    ),
            onTap: ({required bool inNewTab, required bool shiftPressed}) {
              if (inNewTab) {
                onHighlightGame(game);
                unawaited(openGame(inNewTab: true));
                return;
              }
              if (shiftPressed) {
                onRangeHighlightGame(game);
                return;
              }
              onHighlightGame(game);
              unawaited(openGame(inNewTab: false));
            },
            onSecondaryTap: (position) async {
              final action = await showDesktopContextMenu<_GameRowAction>(
                context: context,
                position: position,
                entries: const [
                  DesktopContextMenuItem<_GameRowAction>(
                    value: _GameRowAction.openInNewTab,
                    icon: Icons.open_in_new_rounded,
                    label: 'Open game in new tab',
                    shortcut: 'Ctrl/⌘·Click',
                  ),
                  DesktopContextMenuItem<_GameRowAction>(
                    value: _GameRowAction.openInNewWindow,
                    icon: Icons.open_in_browser_rounded,
                    label: 'Open game in new window',
                  ),
                  DesktopContextMenuItem<_GameRowAction>(
                    value: _GameRowAction.insertGame,
                    icon: Icons.call_merge_rounded,
                    label: 'Insert game',
                  ),
                  DesktopContextMenuDivider<_GameRowAction>(),
                  DesktopContextMenuItem<_GameRowAction>(
                    value: _GameRowAction.copyPgn,
                    icon: Icons.copy_rounded,
                    label: 'Copy PGN',
                    shortcut: 'Ctrl/⌘C',
                  ),
                ],
              );
              if (action == null) return;
              if (!context.mounted) return;
              final container = ProviderScope.containerOf(
                context,
                listen: false,
              );
              switch (action) {
                case _GameRowAction.openInNewTab:
                  await _openEventGame(
                    ref: ref,
                    context: context,
                    container: container,
                    kind: _GameListKind.database,
                    game: game,
                    eventGames: copyScopeGames,
                    tournamentTitle: tournamentTitle,
                    activeArgs: activeArgs,
                    inNewTab: true,
                  );
                case _GameRowAction.openInNewWindow:
                  await _openEventGame(
                    ref: ref,
                    context: context,
                    container: container,
                    kind: _GameListKind.database,
                    game: game,
                    eventGames: copyScopeGames,
                    tournamentTitle: tournamentTitle,
                    activeArgs: activeArgs,
                    inNewWindow: true,
                  );
                case _GameRowAction.insertGame:
                  await _insertEventGame(
                    ref: ref,
                    game: game,
                    tournamentTitle: tournamentTitle,
                    activeArgs: activeArgs,
                  );
                case _GameRowAction.copyPgn:
                  final copyGames = eventRailGamesForCopy(
                    orderedGames: copyScopeGames,
                    selectedIds: selectedGameIds,
                    highlightedGameId: highlightedGameId,
                    selectedGameId: selectedGameId,
                    fallbackGame: game,
                  );
                  await _copyEventGameSummariesAsPgn(
                    context: context,
                    ref: ref,
                    games: copyGames,
                    activeArgs: activeArgs,
                  );
              }
            },
          );
        }

        var footerIndex = index - games.length;
        if (showDatabasePagination) {
          if (footerIndex == 0) {
            return _GamesPaginationSection(
              isLoading: isLoadingMoreDatabase,
              error: databaseLoadError,
            );
          }
          footerIndex--;
        }
        if (showContinuationPagination) {
          if (footerIndex == 0) {
            return _GamesPaginationSection(
              isLoading: isLoadingMoreContinuation,
              error: continuationLoadError,
            );
          }
          footerIndex--;
        }
        return const _EventGamesLoadingSection();
      },
    );
  }
}

class _DatabaseGameRow extends StatefulWidget {
  const _DatabaseGameRow({
    super.key,
    required this.game,
    required this.selected,
    required this.onTap,
    required this.onSecondaryTap,
    required this.openContextMenuOnLongPress,
    this.dragPayload,
  });

  final TournamentGameSummary game;
  final bool selected;

  /// Lets the row be dragged into a split beside the board.
  final GameTabDragPayload? dragPayload;
  final void Function({required bool inNewTab, required bool shiftPressed})
  onTap;
  final ValueChanged<Offset> onSecondaryTap;
  final bool openContextMenuOnLongPress;

  @override
  State<_DatabaseGameRow> createState() => _DatabaseGameRowState();
}

class _DatabaseGameRowState extends State<_DatabaseGameRow> {
  bool _hovered = false;
  bool _tapDownInNewTab = false;
  bool _tapDownShiftPressed = false;

  void _captureGestureModifiers(TapDownDetails _) {
    _tapDownInNewTab = isNewTabModifierPressed();
    _tapDownShiftPressed = HardwareKeyboard.instance.isShiftPressed;
  }

  bool _newTabForGesture() {
    final inNewTab = _tapDownInNewTab || isNewTabModifierPressed();
    _tapDownInNewTab = false;
    return inNewTab;
  }

  bool _shiftForGesture() {
    final shiftPressed =
        _tapDownShiftPressed || HardwareKeyboard.instance.isShiftPressed;
    _tapDownShiftPressed = false;
    return shiftPressed;
  }

  Widget _playerLine(BuildContext context, {required bool isWhite}) {
    final game = widget.game;
    final result = _eventGamePlayerResult(game.status, isWhite: isWhite);
    return Row(
      children: [
        Expanded(
          child: _PlayerCell(
            key: ValueKey(
              'database-player-${isWhite ? 'white' : 'black'}-${game.id}',
            ),
            databaseSide: isWhite ? 'White' : 'Black',
            name: isWhite ? game.whitePlayer : game.blackPlayer,
            federation: isWhite ? game.whiteFederation : game.blackFederation,
            fideId: isWhite ? game.whiteFideId : game.blackFideId,
            title: isWhite ? game.whiteTitle : game.blackTitle,
            rating: isWhite ? game.whiteRating : game.blackRating,
            selected: widget.selected,
          ),
        ),
        if (result != null) ...[
          const SizedBox(width: 8),
          Text(
            desktopGamePointsLabel(game.status, isWhite: isWhite),
            style: TextStyle(
              color: _eventGameResultColor(context.chessColors, result),
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final selected = widget.selected;
    final bg =
        selected
            ? context.chessColors.accent.withValues(alpha: 0.18)
            : (_hovered ? context.chessColors.hover : Colors.transparent);
    final border =
        selected
            ? context.chessColors.accent.withValues(alpha: 0.72)
            : Colors.transparent;

    final payload = widget.dragPayload;
    Widget draggable(Widget row) =>
        payload == null ? row : GameDragSource(payload: payload, child: row);
    return draggable(
      Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: 6,
          vertical: _EventGamesTableState._databaseGameRowGap,
        ),
        child: ClickCursor(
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
              onTapDown: _captureGestureModifiers,
              onTap:
                  () => widget.onTap(
                    inNewTab: _newTabForGesture(),
                    shiftPressed: _shiftForGesture(),
                  ),
              onSecondaryTapUp:
                  (details) => widget.onSecondaryTap(details.globalPosition),
              onLongPressStart:
                  widget.openContextMenuOnLongPress
                      ? (details) =>
                          widget.onSecondaryTap(details.globalPosition)
                      : null,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 90),
                curve: Curves.easeOutCubic,
                height: _EventGamesTableState._databaseGameRowHeight,
                // 10 px of side padding plus the 1 px all round a transparent
                // layout border used to add. Padding gives the same inset
                // without a transparent border stroke recorded per row and
                // replayed on every scrolled frame. The visible 1.2 px
                // selection edge paints from foregroundDecoration, so the
                // player cells never re-inset during the selection fade.
                padding: const EdgeInsets.symmetric(
                  horizontal: 11,
                  vertical: 1,
                ),
                foregroundDecoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: border, width: 1.2),
                ),
                decoration: BoxDecoration(
                  color: bg,
                  borderRadius: BorderRadius.circular(6),
                  boxShadow:
                      selected
                          ? [
                            BoxShadow(
                              color: context.chessColors.accent.withValues(
                                alpha: 0.18,
                              ),
                              blurRadius: 14,
                              offset: const Offset(0, 3),
                            ),
                          ]
                          : null,
                ),
                // White over Black, as in the event list: side by side, each
                // name had half the rail and lost most of itself.
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  spacing: 1,
                  children: [
                    _playerLine(context, isWhite: true),
                    _playerLine(context, isWhite: false),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The drag chip label of an event row; a consultation pair side shows its
/// members' short names when the row has already loaded them.
String _eventGameDragLabel(BuildContext context, TournamentGameSummary game) {
  final pairs = loadedConsultationPairs(
    context,
    consultationPairsTourIdForSummary(game),
  );
  return gameDragLabel(
    game.whitePlayer,
    game.blackPlayer,
    whitePair: pairs.lookup(game.whitePlayer),
    blackPair: pairs.lookup(game.blackPlayer),
  );
}

/// Per-round compact matchup block. Each game is one stacked White/Black row;
/// the outer ListView in [EventGamesTable] owns vertical scrolling.
class _EventRoundTable extends StatelessWidget {
  const _EventRoundTable({
    required this.games,
    this.matchPlayAnchors,
    required this.copyScopeGamesOf,
    required this.selectedGameId,
    required this.selectedGameIds,
    required this.highlightedGameId,
    required this.selectedRowKey,
    required this.liveBatchKeyByGameId,
    required this.showBoardColumn,
    required this.onHighlightGame,
    required this.onRangeHighlightGame,
    required this.onOpenGame,
    required this.onInsertGame,
    required this.onCopyGames,
  });

  final List<TournamentGameSummary> games;

  /// Match-play rows: per game id, whether side A has White. Null renders
  /// every row White-first, as always.
  final Map<String, bool>? matchPlayAnchors;

  /// Read at INVOKE time, not baked at build time: a cached row chunk outlives
  /// the build that produced it, and the copy scope must stay the live one.
  final List<TournamentGameSummary> Function() copyScopeGamesOf;
  final String? selectedGameId;
  final Set<String> selectedGameIds;
  final String? highlightedGameId;
  final GlobalKey? selectedRowKey;
  final Map<String, LiveGamesBatchKey> liveBatchKeyByGameId;
  final bool showBoardColumn;
  final void Function(TournamentGameSummary game) onHighlightGame;
  final void Function(TournamentGameSummary game) onRangeHighlightGame;
  final Future<void> Function(
    TournamentGameSummary game, {
    required bool inNewTab,
    bool inNewWindow,
    bool focus,
  })
  onOpenGame;
  final Future<void> Function(TournamentGameSummary game) onInsertGame;
  final Future<void> Function(List<TournamentGameSummary> games) onCopyGames;

  String? get _activeSelectionId => highlightedGameId ?? selectedGameId;

  bool _isSelected(TournamentGameSummary game) {
    if (selectedGameIds.isNotEmpty) return selectedGameIds.contains(game.id);
    return game.id == _activeSelectionId;
  }

  bool _isShiftPressedForRowTap(bool shiftPressed) {
    if (shiftPressed || HardwareKeyboard.instance.isShiftPressed) return true;
    final pressed = HardwareKeyboard.instance.logicalKeysPressed;
    return pressed.contains(LogicalKeyboardKey.shift) ||
        pressed.contains(LogicalKeyboardKey.shiftLeft) ||
        pressed.contains(LogicalKeyboardKey.shiftRight);
  }

  @override
  Widget build(BuildContext context) {
    final compact = isCompactWebLayout(context);
    final columns = <AdaptiveColumn<TournamentGameSummary>>[
      if (showBoardColumn)
        AdaptiveColumn<TournamentGameSummary>(
          id: 'board',
          label: 'BD',
          minWidth: 28,
          cellBuilder:
              (_, game) => _BoardBadge(game: game, selected: _isSelected(game)),
        ),
      AdaptiveColumn<TournamentGameSummary>(
        id: 'matchup',
        label: 'GAME',
        flex: 1,
        cellBuilder:
            (_, game) => _EventGameMatchupCell(
              game: game,
              selected: _isSelected(game),
              liveBatchKey: liveBatchKeyByGameId[game.id],
              matchPlayAnchorIsWhite:
                  matchPlayAnchors == null
                      ? null
                      : matchPlayAnchors![game.id] ?? true,
            ),
      ),
    ];

    return _OwnedScrollControllers(
      builder:
          (
            verticalController,
            horizontalController,
          ) => AdaptiveGamesTable<TournamentGameSummary>(
            columns: columns,
            rows: games,
            // Round-section tables sit inside the outer rail ListView, so they
            // can't own internal vertical scrolling. `useFixedRowAlignment` flips
            // the body to a single [Table] (no inner ListView) — column widths
            // align *across* rows too, which is what the user expects within a
            // round. The player identity is the flexible region at narrow rail
            // widths, so it must shrink before the fixed result/clock trailing
            // column can be pushed outside the viewport.
            useFixedRowAlignment: true,
            scrollController: verticalController,
            horizontalScrollController: horizontalController,
            showHeader: false,
            openContextMenuOnLongPress: compact,
            padding: const EdgeInsets.symmetric(horizontal: 11),
            rowMinHeight: 56,
            rowKeyBuilder:
                (game) => game.id == _activeSelectionId ? selectedRowKey : null,
            rowDragPayload:
                compact
                    ? null
                    : (game) => GameTabDragPayload(
                      id: game.id,
                      label: _eventGameDragLabel(context, game),
                      spawn:
                          (_, {required focus}) =>
                              onOpenGame(game, inNewTab: true, focus: focus),
                    ),
            onRowTap: (
              game, {
              required bool inNewTab,
              required bool shiftPressed,
            }) {
              final effectiveShiftPressed = _isShiftPressedForRowTap(
                shiftPressed,
              );
              if (effectiveShiftPressed) {
                onRangeHighlightGame(game);
                return;
              }
              onHighlightGame(game);
              unawaited(onOpenGame(game, inNewTab: inNewTab));
            },
            onRowSecondaryTap: (game, position) async {
              final action = await showDesktopContextMenu<_GameRowAction>(
                context: context,
                position: position,
                entries: const [
                  DesktopContextMenuItem<_GameRowAction>(
                    value: _GameRowAction.openInNewTab,
                    icon: Icons.open_in_new_rounded,
                    label: 'Open game in new tab',
                    shortcut: 'Ctrl/⌘·Click',
                  ),
                  DesktopContextMenuItem<_GameRowAction>(
                    value: _GameRowAction.openInNewWindow,
                    icon: Icons.open_in_browser_rounded,
                    label: 'Open game in new window',
                  ),
                  DesktopContextMenuItem<_GameRowAction>(
                    value: _GameRowAction.insertGame,
                    icon: Icons.call_merge_rounded,
                    label: 'Insert game',
                  ),
                  DesktopContextMenuDivider<_GameRowAction>(),
                  DesktopContextMenuItem<_GameRowAction>(
                    value: _GameRowAction.copyPgn,
                    icon: Icons.copy_rounded,
                    label: 'Copy PGN',
                    shortcut: 'Ctrl/⌘C',
                  ),
                ],
              );
              if (action == null) return;
              switch (action) {
                case _GameRowAction.openInNewTab:
                  await onOpenGame(game, inNewTab: true);
                case _GameRowAction.openInNewWindow:
                  await onOpenGame(game, inNewTab: false, inNewWindow: true);
                case _GameRowAction.insertGame:
                  await onInsertGame(game);
                case _GameRowAction.copyPgn:
                  final copyGames = eventRailGamesForCopy(
                    orderedGames: copyScopeGamesOf(),
                    selectedIds: selectedGameIds,
                    highlightedGameId: highlightedGameId,
                    selectedGameId: selectedGameId,
                    fallbackGame: game,
                  );
                  await onCopyGames(copyGames);
              }
            },
            rowDecorationBuilder: (game, hovered) {
              final selected = _isSelected(game);
              final hasFollowingGame = game.id != games.last.id;
              final selection = context.chessColors.accent.withValues(
                alpha: hovered ? 0.22 : 0.17,
              );
              return BoxDecoration(
                color:
                    selected
                        ? null
                        : (hovered
                            ? context.chessColors.hover
                            : Colors.transparent),
                gradient:
                    selected
                        ? LinearGradient(
                          begin: Alignment.centerLeft,
                          end: Alignment.centerRight,
                          colors: <Color>[
                            context.chessColors.accent,
                            context.chessColors.accent,
                            selection,
                            selection,
                          ],
                          stops: const <double>[0, 0.01, 0.01, 1],
                        )
                        : null,
                borderRadius: BorderRadius.circular(6),
                border: Border(
                  bottom:
                      hasFollowingGame && !selected
                          ? BorderSide(color: context.chessColors.divider)
                          : BorderSide.none,
                ),
              );
            },
          ),
    );
  }
}

class _OwnedScrollControllers extends StatefulWidget {
  const _OwnedScrollControllers({required this.builder});

  final Widget Function(
    ScrollController verticalController,
    ScrollController horizontalController,
  )
  builder;

  @override
  State<_OwnedScrollControllers> createState() =>
      _OwnedScrollControllersState();
}

class _OwnedScrollControllersState extends State<_OwnedScrollControllers> {
  final ScrollController _verticalController = DesktopScrollController();
  final ScrollController _horizontalController = DesktopScrollController();

  @override
  void dispose() {
    _verticalController.dispose();
    _horizontalController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return widget.builder(_verticalController, _horizontalController);
  }
}

/// The event's sections as the games list offers them.
@immutable
class _SectionChoice {
  const _SectionChoice({
    required this.sections,
    required this.labels,
    required this.shown,
    required this.canCombine,
    required this.onOpen,
    required this.onPick,
  });

  final BoardEventSections sections;

  /// Each section's name, by tour id.
  final Map<String, String> labels;

  /// The section on screen, or [combinedTournamentCategoryId].
  final String shown;

  /// The game came from the event's Combined list, which is one more choice.
  final bool canCombine;
  final VoidCallback onOpen;
  final ValueChanged<String> onPick;

  String get label =>
      shown == combinedTournamentCategoryId
          ? kCombinedCategoryLabel
          : labels[shown] ?? sections.eventName;

  Widget picker() => EventSectionPicker(
    key: const ValueKey('board-event-section'),
    tours: sections.tours,
    labels: labels,
    label: label,
    selectedId: shown,
    canCombine: canCombine,
    onOpen: onOpen,
    onPick: onPick,
  );
}

/// The section above the phone's strip of games. Its list is the sheet the
/// phone's event page opens for the same choice.
class _PhoneSectionButton extends StatelessWidget {
  const _PhoneSectionButton(this.sections);

  final _SectionChoice sections;

  @override
  Widget build(BuildContext context) => DesktopTappable(
    key: const ValueKey('board-event-section'),
    semanticsLabel: 'Choose section, ${sections.label}',
    onPress: () {
      sections.onOpen();
      showPhoneEventSheet(context, [
        PhoneEventSheetTitle(sections.sections.eventName),
        if (sections.canCombine)
          PhoneEventAction(
            label: kCombinedCategoryLabel,
            selected: sections.shown == combinedTournamentCategoryId,
            onPress: () => sections.onPick(combinedTournamentCategoryId),
          ),
        for (final model in sections.sections.tours)
          PhoneEventAction(
            label: sections.labels[model.tour.id] ?? model.tour.name,
            selected: model.tour.id == sections.shown,
            onPress: () => sections.onPick(model.tour.id),
          ),
      ]);
    },
    child: SizedBox(
      height: 44,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Flexible(
              child: Text(
                sections.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: context.chessColors.accent,
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            const SizedBox(width: 4),
            Icon(
              FIcons.chevronDown,
              size: 16,
              color: context.chessColors.accent,
            ),
          ],
        ),
      ),
    ),
  );
}

/// Games and Standings, and beside them the event's other sections. In a
/// narrow list the section has a line of its own, so its name can be read.
class _BoardEventRailHeader extends StatelessWidget {
  const _BoardEventRailHeader({
    required this.tabs,
    required this.sections,
    required this.onClose,
  });

  /// The two tabs, a section's name and the close button side by side.
  static const double _oneLineWidth = 430;

  final Widget tabs;
  final _SectionChoice? sections;
  final VoidCallback? onClose;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final sections = this.sections;
      final oneLine = box.maxWidth >= _oneLineWidth;
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            height: 48,
            // The first label stands over the rows' flags.
            padding: const EdgeInsets.only(left: 11, right: 12),
            decoration: BoxDecoration(
              border: Border(
                bottom: BorderSide(color: context.chessColors.divider),
              ),
            ),
            child: Row(
              children: [
                if (sections != null && oneLine) ...[
                  tabs,
                  const SizedBox(width: 12),
                  Expanded(
                    child: Align(
                      alignment: AlignmentDirectional.centerEnd,
                      child: sections.picker(),
                    ),
                  ),
                ] else
                  Expanded(child: tabs),
                if (onClose case final onClose?) ...[
                  const SizedBox(width: 8),
                  _GameRailCloseButton(onClose: onClose),
                ],
              ],
            ),
          ),
          if (sections != null && !oneLine)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: sections.picker(),
              ),
            ),
        ],
      );
    },
  );
}

class _BoardEventRailTabs extends StatelessWidget {
  const _BoardEventRailTabs({required this.selected, required this.onChanged});

  final _BoardEventRailView selected;
  final ValueChanged<_BoardEventRailView> onChanged;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    child: Row(
      children: [
        for (final view in _BoardEventRailView.values)
          DesktopUnderlineTab(
            label: switch (view) {
              _BoardEventRailView.games => 'Games',
              _BoardEventRailView.standings => 'Standings',
            },
            selected: selected == view,
            onPress: () => onChanged(view),
          ),
      ],
    ),
  );
}

class _EmptyEventRoundStatusRow extends StatelessWidget {
  const _EmptyEventRoundStatusRow({
    required this.loading,
    required this.failed,
    required this.upcoming,
    this.onRefresh,
  });

  final bool loading;
  final bool failed;
  final bool upcoming;
  final VoidCallback? onRefresh;

  @override
  Widget build(BuildContext context) {
    final label =
        loading
            ? 'Loading games…'
            : failed
            ? 'Could not load games.'
            : upcoming
            ? 'Waiting for pairings…'
            : 'No games published yet.';
    final actionLabel = failed ? 'Retry' : 'Refresh';
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
      child: Row(
        children: [
          if (loading) ...[
            SizedBox(
              width: 12,
              height: 12,
              child: CircularProgressIndicator(
                strokeWidth: 1.6,
                color: context.chessColors.secondary,
              ),
            ),
            const SizedBox(width: 8),
          ],
          Expanded(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: context.chessColors.secondary,
                fontSize: 12,
              ),
            ),
          ),
          if (!loading && onRefresh != null)
            MouseRegion(
              cursor: SystemMouseCursors.click,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: onRefresh,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 2,
                  ),
                  child: Text(
                    actionLabel,
                    style: TextStyle(
                      color: context.chessColors.accent,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _EventRoundHeaderItem extends StatelessWidget {
  const _EventRoundHeaderItem({
    required this.group,
    required this.expanded,
    required this.allMatchupsExpanded,
    this.onToggleAllMatchups,
    required this.live,
    required this.reserveMatchupSlot,
    required this.onToggle,
  });

  final _EventRoundGroup group;
  final bool expanded;
  final bool allMatchupsExpanded;
  final VoidCallback? onToggleAllMatchups;
  final bool live;

  /// Keep dates aligned when the first row carries the matchup toggle.
  final bool reserveMatchupSlot;
  final VoidCallback? onToggle;

  @override
  Widget build(BuildContext context) {
    return _EventRoundHeader(
      group: group,
      expanded: expanded,
      allMatchupsExpanded: allMatchupsExpanded,
      onToggleAllMatchups: onToggleAllMatchups,
      live: live,
      reserveMatchupSlot: reserveMatchupSlot,
      onToggle: onToggle,
    );
  }
}

class _EventGamesLoadingSection extends StatelessWidget {
  const _EventGamesLoadingSection();

  @override
  Widget build(BuildContext context) {
    return const Padding(
      padding: EdgeInsets.only(top: 2, bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _LoadingRoundHeader(),
          SizedBox(height: 6),
          _LoadingGameRow(),
          SizedBox(height: 4),
          _LoadingGameRow(),
          SizedBox(height: 4),
          _LoadingGameRow(),
        ],
      ),
    );
  }
}

class _GamesPaginationSection extends StatelessWidget {
  const _GamesPaginationSection({required this.isLoading, required this.error});

  final bool isLoading;
  final String? error;

  @override
  Widget build(BuildContext context) {
    final hasError = error != null && error!.trim().isNotEmpty;
    return Padding(
      padding: const EdgeInsets.fromLTRB(6, 8, 6, 12),
      child: Center(
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 140),
          child:
              hasError
                  ? Text(
                    "Couldn't load more games",
                    key: const ValueKey('database-pagination-error'),
                    style: TextStyle(
                      color: context.chessColors.error.withValues(alpha: 0.82),
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                    ),
                  )
                  : Row(
                    key: ValueKey(
                      isLoading
                          ? 'database-pagination-loading'
                          : 'database-pagination-ready',
                    ),
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (isLoading) ...[
                        SizedBox(
                          width: 13,
                          height: 13,
                          child: DesktopSpinner(
                            strokeWidth: 1.6,
                            valueColor: AlwaysStoppedAnimation(
                              context.chessColors.accent,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                      ],
                      Text(
                        isLoading ? 'Loading more games' : 'More games below',
                        style: TextStyle(
                          color: context.chessColors.secondary,
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
        ),
      ),
    );
  }
}

@immutable
/// One lazily built, reusable entry in the rail's list.
///
/// Mirrors a keyed virtual item on the web (`getItemKey`, RoundGamesList.tsx:359)
/// and lets an unchanged entry hand back the SAME widget instance. That identity
/// is what stops Flutter rebuilding — and therefore re-laying-out — a mounted
/// chunk: `Element.updateChild` returns the existing element untouched when the
/// incoming widget is identical.
class _RailEntry {
  _RailEntry({
    required this.key,
    required this.signature,
    required Widget Function() build,
  }) : _build = build;

  final ValueKey<String> key;

  /// Content identity, compared exactly like the web's `railRowEqual`
  /// (RoundGameRow.tsx:294). `null` means "rebuild me on every build" — headers
  /// and one-off affordances, which are cheap.
  final Object? signature;

  final Widget Function() _build;

  late final Widget widget = _countedBuild();

  Widget _countedBuild() {
    eventRailEntryBuilds++;
    // Keep the key on the direct list child, alongside the cached subtree.
    return KeyedSubtree(key: key, child: _build());
  }
}

/// Content identity of one rail chunk.
///
/// The fields are precisely what a `_EventRoundTable` renders or closes over —
/// the Flutter counterpart of `railRowEqual`'s prop list. Games are compared by
/// INSTANCE: summaries are immutable and shared between builds unless a fetch
/// replaced that row, so identity equality means "this chunk shows the same
/// data". A rebuild that merely appends rows at the end of the rail (the
/// scroll-driven window growth) therefore reuses every mounted chunk verbatim
/// and never re-runs [Table]'s intrinsic column measurement.
@immutable
class _RailChunkSignature {
  const _RailChunkSignature({
    required this.tabId,
    required this.groupId,
    required this.kind,
    required this.start,
    required this.games,
    required this.showBoardColumn,
    required this.selectedGameId,
    required this.highlightedGameId,
    required this.highlightedGameIds,
    this.matchPlaySides = '',
    this.topPadding = 0,
  });

  final String tabId;
  final String groupId;
  final _GameListKind kind;
  final int start;
  final List<TournamentGameSummary> games;
  final bool showBoardColumn;
  final String? selectedGameId;
  final String? highlightedGameId;
  final Set<String> highlightedGameIds;

  /// Which side is on top of each match-play row (empty elsewhere). Side A
  /// can change without any row of this chunk changing (an earlier game of
  /// the match arrives), so the cached chunk must not outlive it.
  final String matchPlaySides;

  /// Room above the chunk: more when it opens a round, less under a
  /// time-control divider.
  final double topPadding;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! _RailChunkSignature) return false;
    if (other.tabId != tabId ||
        other.groupId != groupId ||
        other.kind != kind ||
        other.start != start ||
        other.showBoardColumn != showBoardColumn ||
        other.selectedGameId != selectedGameId ||
        other.highlightedGameId != highlightedGameId ||
        !identical(other.highlightedGameIds, highlightedGameIds) ||
        other.matchPlaySides != matchPlaySides ||
        other.topPadding != topPadding ||
        other.games.length != games.length) {
      return false;
    }
    for (var index = 0; index < games.length; index++) {
      if (!identical(other.games[index], games[index])) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hash(
    tabId,
    groupId,
    kind,
    start,
    selectedGameId,
    highlightedGameId,
    matchPlaySides,
    games.length,
  );
}

String _matchPlaySidesSignature(
  List<TournamentGameSummary> chunk,
  Map<String, bool>? anchors,
) {
  if (anchors == null) return '';
  return String.fromCharCodes([
    for (final game in chunk) (anchors[game.id] ?? true) ? 0x77 : 0x62,
  ]);
}

class _EventRailWindow {
  const _EventRailWindow({required this.games, required this.hasMoreRows});

  final List<TournamentGameSummary> games;

  /// True when more already-loaded rows sit past the current window, so the
  /// rail shows a scroll affordance instead of page arrows.
  final bool hasMoreRows;
}

class _LoadingRoundHeader extends StatelessWidget {
  const _LoadingRoundHeader();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 8),
      decoration: BoxDecoration(
        color: context.chessColors.background,
        borderRadius: BorderRadius.circular(7),
        border: Border.all(color: context.chessColors.divider),
      ),
      child: const Row(
        children: [
          _ShimmerBlock(width: 46, height: 18, radius: 3),
          SizedBox(width: 8),
          Expanded(child: _ShimmerBlock(height: 13, radius: 3)),
          SizedBox(width: 8),
          _ShimmerBlock(width: 18, height: 12, radius: 3),
        ],
      ),
    );
  }
}

class _LoadingGameRow extends StatelessWidget {
  const _LoadingGameRow();

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 50,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        color: context.chessColors.hover.withValues(alpha: 0.36),
        borderRadius: BorderRadius.circular(6),
      ),
      child: const Row(
        children: [
          _ShimmerBlock(width: 30, height: 18, radius: 4),
          SizedBox(width: 10),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _ShimmerBlock(height: 12, radius: 3),
                SizedBox(height: 7),
                _ShimmerBlock(width: 56, height: 9, radius: 3),
              ],
            ),
          ),
          SizedBox(width: 12),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _ShimmerBlock(height: 12, radius: 3),
                SizedBox(height: 7),
                _ShimmerBlock(width: 56, height: 9, radius: 3),
              ],
            ),
          ),
          SizedBox(width: 10),
          _ShimmerBlock(width: 38, height: 20, radius: 999),
        ],
      ),
    );
  }
}

class _ShimmerBlock extends StatelessWidget {
  const _ShimmerBlock({this.width, required this.height, required this.radius});

  final double? width;
  final double height;
  final double radius;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        color: context.chessColors.foreground.withValues(alpha: 0.08),
      ),
    );
  }
}

class _EventRoundHeader extends StatefulWidget {
  const _EventRoundHeader({
    required this.group,
    required this.expanded,
    required this.allMatchupsExpanded,
    this.onToggleAllMatchups,
    required this.live,
    required this.reserveMatchupSlot,
    required this.onToggle,
  });

  final _EventRoundGroup group;
  final bool expanded;
  final bool allMatchupsExpanded;
  final VoidCallback? onToggleAllMatchups;
  final bool live;

  /// Keep dates aligned when the first row carries the matchup toggle.
  final bool reserveMatchupSlot;
  final VoidCallback? onToggle;

  @override
  State<_EventRoundHeader> createState() => _EventRoundHeaderState();
}

class _EventRoundHeaderState extends State<_EventRoundHeader> {
  bool _hovered = false;
  bool _pressed = false;
  bool _toggleAllFocused = false;

  void _toggleRound() {
    final opening = !widget.expanded && !isCompactWebLayout(context);
    widget.onToggle?.call();
    if (!opening) return;

    // Only a deliberate expansion near the bottom should move the list.
    // Use this rail's position so the main board and outer scrollables stay put.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !widget.expanded) return;
      final position =
          Scrollable.maybeOf(context, axis: Axis.vertical)?.position;
      final header = context.findRenderObject();
      if (position == null || header is! RenderBox || !header.hasSize) return;
      final viewport = RenderAbstractViewport.maybeOf(header);
      if (viewport == null) return;
      final top =
          viewport.getOffsetToReveal(header, 0).offset - position.pixels;
      final space = position.viewportDimension - top - header.size.height;
      // Leave at least three typical rows below the newly opened heading.
      if (space < math.min(position.viewportDimension * .5, 3 * 57.0)) {
        unawaited(position.ensureVisible(header, alignment: .1));
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final group = widget.group;
    final compact = isCompactWebLayout(context);
    final subtitle =
        group.startsAt == null
            ? ''
            : compact
            ? DateFormat('d MMM HH:mm').format(group.startsAt!.toLocal())
            : roundHeadingTime(group.startsAt);
    final reduce = !compact && MediaQuery.disableAnimationsOf(context);
    final header = ClickCursor(
      child: MouseRegion(
        onEnter: (_) {
          if (!scrollHoverSuppressed && !_hovered) {
            setState(() => _hovered = true);
          }
        },
        onHover: (_) {
          if (!scrollHoverSuppressed && !_hovered) {
            setState(() => _hovered = true);
          }
        },
        onExit: (_) {
          if (_hovered || _pressed) {
            setState(() {
              _hovered = false;
              _pressed = false;
            });
          }
        },
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onToggle == null ? null : _toggleRound,
          onTapDown: (_) => setState(() => _pressed = true),
          onTapUp: (_) => setState(() => _pressed = false),
          onTapCancel: () => setState(() => _pressed = false),
          child: SingleMotionBuilder(
            active: !reduce,
            value:
                reduce
                    ? 1.0
                    : _pressed
                    ? 0.985
                    : (_hovered ? 1.003 : 1.0),
            motion: _pressed ? DesktopMotion.tap : DesktopMotion.hover,
            builder:
                (context, scale, child) => Transform.scale(
                  scale: scale,
                  // Filtered only while off rest: the scale moves a bitmap
                  // smoothly, and every idle header in the list stays a
                  // plain vector paint with no filter layer.
                  filterQuality:
                      (scale - 1).abs() > 0.0005 ? FilterQuality.medium : null,
                  child: child,
                ),
            // A neutral hover keeps cyan reserved for the selected game.
            child: SingleMotionBuilder(
              active: compact,
              value: _hovered ? 1.0 : 0.0,
              motion: DesktopMotion.hover,
              builder: (context, h, child) {
                final t =
                    compact
                        ? h.clamp(0.0, 1.0)
                        : _hovered
                        ? 1.0
                        : 0.0;
                if (!compact) {
                  return Container(
                    padding: const EdgeInsets.fromLTRB(11, 8, 8, 8),
                    decoration: BoxDecoration(
                      color: _hovered ? context.chessColors.hover : null,
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: child,
                  );
                }
                return Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: Color.lerp(
                      widget.expanded
                          ? Color.lerp(
                            context.chessColors.hover,
                            context.chessColors.divider,
                            0.4,
                          )
                          : Color.lerp(
                            context.chessColors.panel,
                            context.chessColors.hover,
                            0.6,
                          ),
                      context.chessColors.divider,
                      t,
                    ),
                    borderRadius: BorderRadius.circular(7),
                    border: Border.all(color: context.chessColors.divider),
                  ),
                  child: child,
                );
              },
              child: Row(
                children: [
                  Expanded(
                    child: LayoutBuilder(
                      builder: (context, constraints) {
                        final width = constraints.maxWidth;
                        final scale =
                            MediaQuery.textScalerOf(context).scale(12) / 12;
                        // A round-wall column can shrink to 144 px. Wrap the
                        // date there instead of squeezing the round name out.
                        final stackDate = width < 152 * scale;
                        final showLiveLabel =
                            width >=
                            (stackDate || subtitle.isEmpty ? 120 : 207) * scale;
                        final title = Row(
                          children: [
                            Flexible(
                              child: Text(
                                group.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: context.chessColors.foreground,
                                  fontSize: compact ? 13 : 14,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            if (widget.live) ...[
                              const SizedBox(width: 7),
                              showLiveLabel
                                  ? const LiveIndicator.label(
                                    key: kEventRoundLiveIndicatorKey,
                                    fontSize: 11,
                                  )
                                  : const LiveIndicator.dot(
                                    key: kEventRoundLiveIndicatorKey,
                                  ),
                            ],
                          ],
                        );
                        if (subtitle.isNotEmpty) {
                          final date = ConstrainedBox(
                            constraints: BoxConstraints(
                              maxWidth: stackDate ? width : width * .45,
                            ),
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                subtitle,
                                maxLines: 1,
                                style: TextStyle(
                                  color: context.chessColors.subduedText(
                                    darkAlpha: 0.63,
                                  ),
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w500,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                            ),
                          );
                          if (stackDate) {
                            return Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [title, date],
                            );
                          }
                          return Row(
                            children: [
                              Expanded(child: title),
                              const SizedBox(width: 6),
                              date,
                            ],
                          );
                        }
                        return title;
                      },
                    ),
                  ),
                  if (widget.onToggleAllMatchups != null) ...[
                    const SizedBox(width: 6),
                    DesktopTooltip(
                      message:
                          widget.allMatchupsExpanded
                              ? 'Collapse all matchups'
                              : 'Expand all matchups',
                      child: Semantics(
                        button: true,
                        toggled: !widget.allMatchupsExpanded,
                        label:
                            widget.allMatchupsExpanded
                                ? 'Collapse all matchups'
                                : 'Expand all matchups',
                        child: Focus(
                          onFocusChange:
                              (focused) =>
                                  setState(() => _toggleAllFocused = focused),
                          onKeyEvent: (node, event) {
                            if (event is! KeyDownEvent) {
                              return KeyEventResult.ignored;
                            }
                            if (event.logicalKey == LogicalKeyboardKey.enter ||
                                event.logicalKey == LogicalKeyboardKey.space) {
                              widget.onToggleAllMatchups?.call();
                              return KeyEventResult.handled;
                            }
                            return KeyEventResult.ignored;
                          },
                          child: ClickCursor(
                            child: GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTap: widget.onToggleAllMatchups,
                              child: Container(
                                key: const Key(
                                  'event-rail-toggle-all-matchups',
                                ),
                                width: 28,
                                height: 28,
                                alignment: Alignment.center,
                                // Same unboxed vocabulary as the rest of the
                                // rail: ink only, cyan while active/focused.
                                child: Icon(
                                  widget.allMatchupsExpanded
                                      ? Icons.unfold_less_rounded
                                      : Icons.unfold_more_rounded,
                                  size: 16,
                                  color:
                                      widget.allMatchupsExpanded &&
                                              !_toggleAllFocused
                                          ? context.chessColors.secondary
                                          : context.chessColors.accent,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                  if (widget.reserveMatchupSlot) const SizedBox(width: 6 + 28),
                  const SizedBox(width: 6),
                  if (!compact)
                    RoundDisclosureIcon(expanded: widget.expanded, size: 17)
                  else
                    SingleMotionBuilder(
                      value: widget.expanded ? 1.0 : 0.0,
                      motion: DesktopMotion.layout,
                      builder:
                          (context, t, child) => Transform.rotate(
                            angle: t * 3.14159,
                            filterQuality: _chevronTurnQuality(t),
                            child: child,
                          ),
                      child: Icon(
                        Icons.keyboard_arrow_down_rounded,
                        size: 17,
                        color: context.chessColors.secondary,
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    // The matchup variant already contains its own focusable disclosure.
    // Keep it independent of the keyboard action for an ordinary round.
    if (widget.onToggle == null ||
        widget.onToggleAllMatchups != null ||
        compact) {
      return header;
    }
    return DesktopGestureFocus(
      expanded: widget.expanded,
      onActivate: _toggleRound,
      child: header,
    );
  }
}

/// Filter quality for a turning disclosure chevron: rasterized (so the
/// glyph turns as one smooth bitmap instead of re-snapping its outline each
/// frame) only mid-turn, plain vector paint when resting open or closed.
FilterQuality? _chevronTurnQuality(double t) =>
    t > 0.001 && t < 0.999 ? FilterQuality.medium : null;

/// Slim matchup label above a segment of rows: `Team A vs Team B  2½–1½`
/// for team rounds, `Player 1 vs Player 2  1½–½` for knockout matches.
class _EventMatchupHeader extends StatefulWidget {
  const _EventMatchupHeader({
    required this.title,
    this.score,
    required this.expanded,
    required this.onToggle,
  });

  final String title;
  final _MatchScore? score;
  final bool expanded;
  final VoidCallback onToggle;

  @override
  State<_EventMatchupHeader> createState() => _EventMatchupHeaderState();
}

class _EventMatchupHeaderState extends State<_EventMatchupHeader> {
  bool _hovered = false;
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final score = widget.score;
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 0, 8, 0),
      child: Semantics(
        button: true,
        expanded: widget.expanded,
        label: widget.title,
        child: Focus(
          onFocusChange: (focused) => setState(() => _focused = focused),
          onKeyEvent: (node, event) {
            if (event is! KeyDownEvent) return KeyEventResult.ignored;
            if (event.logicalKey == LogicalKeyboardKey.enter ||
                event.logicalKey == LogicalKeyboardKey.space) {
              widget.onToggle();
              return KeyEventResult.handled;
            }
            return KeyEventResult.ignored;
          },
          child: ClickCursor(
            child: MouseRegion(
              onEnter: (_) {
                if (!scrollHoverSuppressed && !_hovered) {
                  setState(() => _hovered = true);
                }
              },
              onHover: (_) {
                if (!scrollHoverSuppressed && !_hovered) {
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
                  duration: const Duration(milliseconds: 100),
                  curve: Curves.easeOutCubic,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 4,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color:
                        _hovered || _focused
                            ? context.chessColors.hover
                            : Colors.transparent,
                    borderRadius: BorderRadius.circular(5),
                  ),
                  child: Row(
                    children: [
                      SingleMotionBuilder(
                        value: widget.expanded ? 1.0 : 0.0,
                        motion: DesktopMotion.layout,
                        builder:
                            (context, t, child) => Transform.rotate(
                              angle: t * 3.14159,
                              filterQuality: _chevronTurnQuality(t),
                              child: child,
                            ),
                        child: Icon(
                          Icons.keyboard_arrow_down_rounded,
                          size: 15,
                          color: context.chessColors.secondary,
                        ),
                      ),
                      const SizedBox(width: 3),
                      Expanded(
                        child: Text(
                          widget.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: context.chessColors.secondary,
                            fontSize: 10.5,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.2,
                          ),
                        ),
                      ),
                      if (score != null) ...[
                        const SizedBox(width: 8),
                        Text.rich(
                          score.span(context),
                          maxLines: 1,
                          style: TextStyle(
                            color: context.chessColors.foreground,
                            fontSize: 10.5,
                            fontWeight: FontWeight.w800,
                            fontFeatures: [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

enum _GameRowAction { openInNewTab, openInNewWindow, insertGame, copyPgn }

class _BoardBadge extends StatelessWidget {
  const _BoardBadge({required this.game, required this.selected});

  final TournamentGameSummary game;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final boardNumber = game.boardNumber;
    final label = boardNumber == null ? '' : '$boardNumber';
    return Text(
      label,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        color:
            selected
                ? context.chessColors.accent
                : context.chessColors.secondary,
        fontSize: 11,
        fontWeight: FontWeight.w800,
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
    );
  }
}

String _compactPlayerName(String name) {
  final trimmed = desktopTablePlayerValue(name);
  if (trimmed.isEmpty) return '';
  final commaParts = trimmed.split(',');
  if (commaParts.length >= 2) {
    final last = commaParts.first.trim();
    final first = commaParts.sublist(1).join(',').trim();
    final initial =
        first.isEmpty
            ? ''
            : String.fromCharCode(first.runes.first).toUpperCase();
    return initial.isEmpty ? last : '$last,$initial';
  }

  // Most event-feed names already arrive as "Last, First". When they do
  // not, keep the source spelling so legacy search/test finders and unusual
  // name orders remain stable instead of guessing the surname.
  return trimmed;
}

class _PlayerCell extends StatelessWidget {
  const _PlayerCell({
    super.key,
    this.databaseSide,
    required this.name,
    required this.federation,
    required this.fideId,
    required this.title,
    required this.rating,
    required this.selected,
    this.dimmed = false,
    this.pair,
  });

  /// The side that lost, a step behind the winner.
  final bool dimmed;
  final String? databaseSide;
  final String name;
  final String federation;
  final int? fideId;
  final String title;
  final int rating;
  final bool selected;

  /// A consultation pair: its members, each with their own flag and title,
  /// replace the one name. Null renders the cell as always.
  final ConsultationPair? pair;

  @override
  Widget build(BuildContext context) {
    final playerName =
        databaseSide == null
            ? _compactPlayerName(name)
            : databaseGamePlayerLabel(name, databaseSide!);
    if (playerName.isEmpty) return const SizedBox.shrink();
    final titleText = title.trim();
    final ratingText = rating > 0 ? rating.toString() : '';
    final pair = this.pair;
    final nameStyle = TextStyle(
      color:
          dimmed
              ? context.chessColors.subduedText(darkAlpha: selected ? .7 : .58)
              : selected
              ? context.chessColors.foreground
              : context.chessColors.foreground.withValues(alpha: 0.94),
      fontSize: 13,
      fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
    );
    final titleStyle = TextStyle(
      color: context.chessColors.accent,
      fontSize: 11,
      fontWeight: FontWeight.w700,
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        // Elo is secondary metadata. At compact rail widths, drop it before
        // taking characters away from the player's name; the clock/result is
        // reserved independently by _EventGamePlayerLine.
        final showRating =
            ratingText.isNotEmpty &&
            (!constraints.maxWidth.isFinite || constraints.maxWidth >= 160);
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (pair != null)
              Flexible(
                child: DesktopConsultationPairName(
                  pair: pair,
                  style: nameStyle,
                  titleStyle: constraints.maxWidth >= 68 ? titleStyle : null,
                  flag: const ConsultationPairFlagSize(width: 17, height: 12),
                ),
              )
            else ...[
              BackfilledFederationFlag(
                federation: federation,
                fideId: fideId,
                width: 17,
                height: 12,
                borderRadius: BorderRadius.circular(2),
              ),
              const SizedBox(width: 5),
              Flexible(
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  children: [
                    if (titleText.isNotEmpty && constraints.maxWidth >= 68) ...[
                      Text(
                        titleText,
                        maxLines: 1,
                        overflow: TextOverflow.fade,
                        softWrap: false,
                        style: titleStyle,
                      ),
                      const SizedBox(width: 4),
                    ],
                    Flexible(
                      child:
                          databaseSide == null && !isCompactWebLayout(context)
                              ? DesktopCompactPlayerNameText(
                                name: name,
                                style: nameStyle,
                                writtenFirst: true,
                              )
                              : Text(
                                playerName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: nameStyle,
                              ),
                    ),
                  ],
                ),
              ),
            ],
            if (showRating) ...[
              const SizedBox(width: 5),
              Text(
                ratingText,
                maxLines: 1,
                overflow: TextOverflow.fade,
                softWrap: false,
                style: TextStyle(
                  color: context.chessColors.subduedText(darkAlpha: 0.60),
                  fontSize: 11,
                  fontWeight: FontWeight.w500,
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

/// The round header's Live indicator, distinct from the game rows' own.
const kEventRoundLiveIndicatorKey = ValueKey<String>('event-round-live');

class _GameRailCloseButton extends StatefulWidget {
  const _GameRailCloseButton({required this.onClose});

  final VoidCallback onClose;

  @override
  State<_GameRailCloseButton> createState() => _GameRailCloseButtonState();
}

class _GameRailCloseButtonState extends State<_GameRailCloseButton> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    return DesktopKeyboardAction(
      label: 'Hide games',
      onPress: widget.onClose,
      focusRingRadius: 6,
      child: DesktopTooltip(
        message: 'Hide games',
        child: MouseRegion(
          onEnter: (_) => setState(() => _hover = true),
          onExit: (_) => setState(() => _hover = false),
          child: SizedBox.square(
            dimension: 28,
            child: Icon(
              FIcons.panelLeftClose,
              size: 16,
              color:
                  _hover
                      ? context.chessColors.foreground
                      : context.chessColors.secondary,
            ),
          ),
        ),
      ),
    );
  }
}

/// The game a step of [delta] through the active board's games would open,
/// as far as the games already in memory tell. Null game: a game may be that
/// way but is not loaded (a database page, a further event page).
@immutable
class PeekedEventGame {
  const PeekedEventGame(this.game);
  const PeekedEventGame.unknown() : game = null;

  final TournamentGameSummary? game;
}

/// For the phone's game swipe: what [navigateActiveEventGame] with [delta]
/// would most likely open, read synchronously from what is already loaded,
/// so the swipe can show it under the finger. It never loads, opens, asks
/// for access or starts a lookup; the step itself still decides. Null when
/// there is no game that way.
PeekedEventGame? peekActiveEventGame(
  WidgetRef ref, {
  required int delta,
  bool liveOnly = false,
}) {
  if (delta == 0) return null;
  final activeTabId = ref.read(desktopTabsProvider).activeId;
  if (activeTabId == null) return null;
  final activeArgs = _readNavigationBoardArgs(
    ref,
    activeTabId,
    cachedOnly: true,
  );
  final legacy = activeArgs == null ? ref.read(tournamentGamesProvider) : null;
  final rail = _resolveGameRail(activeArgs, legacy);
  final resolved = rail.resolve(
    _normalizeRailTab(ref.read(_gameRailTabProvider(activeTabId)), rail),
  );
  // Not loaded yet, or paged from disk: the step will find out.
  if (resolved == null ||
      resolved.games.isEmpty ||
      resolved.kind == _GameListKind.database) {
    return const PeekedEventGame.unknown();
  }
  var roundCatalog = const <EventRailRoundMetadata>[];
  var partial = false;
  final eventKey = activeArgs?.eventGamesKey;
  if (resolved.kind == _GameListKind.event && eventKey != null) {
    final provider = eventRailGamesProvider(
      EventRailGamesProviderKey(ownerId: activeTabId, eventKey: eventKey),
    );
    final state = ref.exists(provider) ? ref.read(provider).valueOrNull : null;
    roundCatalog = state?.roundCatalog ?? roundCatalog;
    partial = state == null || state.hasMore;
  }
  final navigation = _navigationOrdering(
    resolved,
    activeArgs,
    roundCatalog: roundCatalog,
    knockoutEvent: _eventRailMatchPlayKnockoutFor(
      ref,
      activeArgs,
      resolved.games,
    ),
  );
  final ordered =
      liveOnly
          ? navigation.orderedGames
              .where((game) => game.status == GameStatus.ongoing)
              .toList(growable: false)
          : navigation.orderedGames;
  if (ordered.isEmpty) return null;
  final current = _navigationSelectedIndex(resolved, ordered);
  final next = _navigationNextIndex(
    currentIndex: current,
    gameCount: ordered.length,
    delta: delta,
  );
  if (current < 0) return const PeekedEventGame.unknown();
  final continuation =
      activeArgs == null
          ? null
          : _continuationForKind(activeArgs, resolved.kind);
  final continuationHasMore =
      delta > 0 &&
      continuation != null &&
      _continuationHasMoreForPeek(ref, continuation);
  if (next == current) {
    return (partial || continuationHasMore)
        ? const PeekedEventGame.unknown()
        : null;
  }
  final game = ordered[next];
  if (partial) {
    // Pages spliced together can look adjacent across a missing round.
    // Let navigation fill in the gap before showing a different game.
    final from = ordered[current];
    if (from.roundId.isEmpty ||
        from.roundId != game.roundId ||
        from.boardNumber == null ||
        game.boardNumber != from.boardNumber! + delta) {
      return const PeekedEventGame.unknown();
    }
  }
  return PeekedEventGame(game);
}

/// Observe the same per-game decision as [_openEventGame]. A visible
/// thumbnail may need classification even if a neighbouring game was open.
/// While a decision is pending the preview must hide the position.
PeekedEventGameAccess watchPhoneGameAccess(
  WidgetRef ref,
  BoardTabGameArgs? activeArgs,
  TournamentGameSummary game,
) {
  final sourceAccess = activeArgs?.sourceAccessContext;
  if (sourceAccess == null) return PeekedEventGameAccess.open;
  var access = retargetMiniatureAccessContext(sourceAccess, game.lastMoveTime);
  if (game.localPgnSource == null &&
      ref.watch(desktopPastEventAccessEnabledProvider)) {
    final model = _railGameForAccess(game, access, activeArgs);
    final immediate = desktopGameEventAccessWithoutLookup(access, model);
    if (immediate != null) {
      access = immediate;
    } else {
      final provider = desktopGameIsPastProvider(
        desktopGameEventKey(model, access),
      );
      final past = ref.watch(provider).valueOrNull;
      if (past == null) return PeekedEventGameAccess.unknown;
      access = desktopGameEventAccessContext(access, past: past);
    }
  }
  return readDesktopAccess(
        ref.watch,
        access.copyWith(action: DesktopAction.openContent),
      ).isAllowed
      ? PeekedEventGameAccess.open
      : PeekedEventGameAccess.locked;
}
