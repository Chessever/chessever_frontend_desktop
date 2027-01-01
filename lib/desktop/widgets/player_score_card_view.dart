import 'dart:async';
import 'package:chessever/desktop/services/team_share_url.dart';
import 'package:chessever/desktop/share/player_event_card.dart';
import 'package:chessever/desktop/share/share_picture.dart';
import 'package:chessever/desktop/share/share_poster.dart' show loadSharePhoto;
import 'package:chessever/web/web_analytics.dart';
import 'package:chessever/desktop/widgets/page_scaffold.dart';
import 'package:chessever/desktop/widgets/plain_desktop_tooltip.dart';
import 'package:chessever/desktop/performance/performance_card_view.dart';
import 'package:chessever/desktop/performance/performance_look.dart'
    show PerformanceEventLine, performanceInitials;
import 'package:chessever/desktop/performance/performance_share.dart';
import 'package:chessever/desktop/performance/performance_table.dart';
import 'package:chessever/desktop/services/player_score_card_results.dart';
import 'package:chessever/desktop/widgets/official_player_result_row.dart';
import 'package:chessever/desktop/events/what_to_watch_games.dart'
    show isChessComGame, watchPlayerKey;
import 'package:chessever/desktop/events/what_to_watch_provider.dart'
    show eventOnlineRatingsProvider;
import 'package:chessever/services/official_round_results.dart';
import 'package:chessever/utils/online_ratings.dart';
import 'package:chessever/screens/tour_detail/official_round_results_provider.dart';
import 'package:chessever/desktop/widgets/desktop_scroll_controller.dart';
import 'package:chessever/desktop/services/desktop_player_favorite_actions.dart';
import 'dart:math' as math;

import 'package:chessground/chessground.dart' as cg;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:forui/forui.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:motor/motor.dart';

import 'package:chessever/desktop/services/desktop_game_library_saver.dart';
import 'package:chessever/desktop/services/player_score_card_board_context.dart';
import 'package:chessever/desktop/utils/list_keyboard_nav.dart';
import 'package:chessever/desktop/services/desktop_share_actions.dart';
import 'package:chessever/desktop/auth/desktop_access_admission.dart';
import 'package:chessever/desktop/auth/desktop_past_event_access.dart'
    show resolveDesktopGameEventAccess;
import 'package:chessever/desktop/events/phone_event_header.dart'
    show PhoneEventButton;
import 'package:chessever/desktop/shell/compact_web_layout.dart';
import 'package:chessever/desktop/shell/phone_web_home.dart'
    show PhoneWebActions;

import 'package:chessever/desktop/state/active_board_game.dart';
import 'package:chessever/desktop/state/active_player.dart';
import 'package:chessever/desktop/state/active_tournament.dart'
    show setActiveTournament;
import 'package:chessever/desktop/state/desktop_tabs.dart';
import 'package:chessever/desktop/state/consultation_pairs_provider.dart';
import 'package:chessever/desktop/widgets/consultation_pair_name.dart';
import 'package:chessever/desktop/panes/player_score_card_pane.dart'
    show synthesizePlayerStandingModel;
import 'package:chessever/desktop/widgets/cursor_mode.dart';
import 'package:chessever/desktop/widgets/desktop_context_menu.dart';
import 'package:chessever/desktop/widgets/desktop_header_action_button.dart';
import 'package:chessever/desktop/widgets/desktop_icon.dart';
import 'package:chessever/desktop/widgets/desktop_toast.dart';
import 'package:chessever/desktop/widgets/desktop_tooltip.dart';
import 'package:chessever/desktop/widgets/motion_card.dart';
import 'package:chessever/desktop/widgets/new_tab_modifier.dart';
import 'package:chessever/desktop/widgets/player_name_link.dart';
import 'package:chessever/desktop/widgets/spring_scroll_physics.dart';
import 'package:chessever/desktop/widgets/spring_tokens.dart';
import 'package:chessever/desktop/widgets/tournament_games_view.dart'
    show
        buildTournamentBoardTabArgs,
        openTournamentGameTab,
        tournamentGameAccessContext;

import 'package:chessever/providers/board_settings_provider_new.dart';
import 'package:chessever/providers/favorite_players_provider.dart';
import 'package:chessever/providers/live_stream_lifecycle_provider.dart';
import 'package:chessever/providers/player_backfill_provider.dart';
import 'package:chessever/repository/supabase/game/game_repository.dart';
import 'package:chessever/repository/supabase/game/games.dart';
import 'package:chessever/repository/supabase/group_broadcast/group_broadcast.dart';
import 'package:chessever/screens/chessboard/provider/chess_board_screen_provider_new.dart';
import 'package:chessever/screens/group_event/model/tour_event_card_model.dart';
import 'package:chessever/screens/player_profile/player_profile_data_source.dart';
import 'package:chessever/screens/standings/performance/performance_event.dart'
    show PerformanceEvent, performanceScore;
import 'package:chessever/screens/standings/performance/performance_event_provider.dart';
import 'package:chessever/screens/standings/performance/performance_story.dart';
import 'package:chessever/screens/standings/performance/performance_words.dart'
    show isArmageddonGame;
import 'package:chessever/screens/standings/player_standing_model.dart';
import 'package:chessever/screens/standings/providers/player_ratings_provider.dart'
    show AllRatingsRequest, AllRatingsResult, allRatingsProvider;
import 'package:chessever/screens/standings/providers/player_utils_provider.dart';
import 'package:chessever/screens/standings/providers/twic_scorecard_event_games_provider.dart';
import 'package:chessever/screens/standings/utils/fide_rating_change.dart'
    show TournamentGameRecord, scorecardRatingPools;
import 'package:chessever/screens/standings/score_card_screen.dart'
    show
        scoreCardGamesContextProvider,
        scoreCardHasEventContextProvider,
        scoreCardPlayerProfileDataSourceProvider,
        selectedPlayerProvider;
import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever/screens/tour_detail/games_tour/widgets/game_card_wrapper/live_game_card_provider.dart';
import 'package:chessever/screens/tour_detail/player_tour/player_tour_screen_provider.dart';
import 'package:chessever/screens/tour_detail/provider/tour_detail_mode_provider.dart';
import 'package:chessever/screens/tour_detail/provider/tour_detail_screen_provider.dart';
import 'package:chessever/services/fide_photo_service.dart';
import 'package:chessever/theme/app_theme.dart';

import 'package:chessever/utils/repeated_games.dart';
import 'package:chessever/utils/round_stage.dart';
import 'package:chessever/utils/consultation_pairs.dart';
import 'package:chessever/utils/event_title.dart';
import 'package:chessever/utils/fide_time_control_pool.dart';
import 'package:chessever/utils/location_service_provider.dart';
import 'package:chessever/utils/png_asset.dart';
import 'package:chessever/utils/svg_asset.dart';

import 'package:chessever/widgets/federation_flag.dart';
import 'package:chessever/widgets/player_initials_avatar.dart';
import 'package:chessever/desktop/widgets/desktop_spinner.dart';
import 'package:chessever/desktop/widgets/motion_translate.dart';

/// Desktop-native score card view.
///
/// Replaces the mobile `ScoreCardScreen` with a Chrome-tab-shaped layout:
///
/// ```text
/// ┌──────────────────────────────────────────────────────────────────┐
/// │ Header  flag · TITLE · Name  ♡                                   │
/// ├───────────────────────┬──────────────────────────────────────────┤
/// │  Avatar               │  Round · Opponent · Result · Δ           │
/// │  ─────────            │  …                                       │
/// │  Cls / Rapid / Blitz  │  scrollable games list                   │
/// │  Performance card     │                                          │
/// │  Open player profile  │                                          │
/// └───────────────────────┴──────────────────────────────────────────┘
/// ```
///
/// Mouse semantics on the games list mirror `desktop_tab_bar`:
/// - Left click: open the game in the active tab (Chrome-style "follow link")
/// - Middle click: open in a background board tab
/// - Right click: context menu (Open / Open in background / Profile / Copy id)
/// - Wheel: native vertical scroll
///
/// Keyboard (focus on the list):
/// - Arrow Up/Down: move selection
/// - Home / End: jump to first / last
/// - Enter / Space: open the selected game
///
/// Desktop score-card tabs carry their own context. That explicit snapshot
/// must win over the shared legacy broadcast provider: a Favorites score card
/// can be opened after a tournament, when the global provider still points at
/// that old tournament.
@visibleForTesting
ChessboardView playerScoreCardBoardViewSource({
  required PlayerScoreCardTabContext? tabContext,
  required bool hasSelectedBroadcast,
}) {
  final hasEventContext = tabContext?.hasEventContext;
  if (hasEventContext != null) {
    return hasEventContext ? ChessboardView.tour : ChessboardView.favScorecard;
  }
  return hasSelectedBroadcast
      ? ChessboardView.tour
      : ChessboardView.favScorecard;
}

@immutable
class EventPlayerGamesKey {
  EventPlayerGamesKey({
    required this.tourId,
    required this.playerName,
    this.fideId,
    this.ownerId = '',
    Iterable<String> additionalTourIds = const <String>[],
  }) : additionalTourIds = List<String>.unmodifiable(additionalTourIds);

  final String tourId;
  final String playerName;
  final int? fideId;
  final String ownerId;
  final List<String> additionalTourIds;

  List<String> get tourIds {
    final seen = <String>{};
    final ids = <String>[];
    for (final value in <String>[tourId, ...additionalTourIds]) {
      final id = value.trim();
      if (id.isNotEmpty && seen.add(id)) ids.add(id);
    }
    return ids;
  }

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        other is EventPlayerGamesKey &&
            other.tourId == tourId &&
            other.playerName == playerName &&
            other.fideId == fideId &&
            other.ownerId == ownerId &&
            _stringListsEqual(other.additionalTourIds, additionalTourIds);
  }

  @override
  int get hashCode => Object.hash(
    tourId,
    playerName,
    fideId,
    ownerId,
    Object.hashAll(additionalTourIds),
  );
}

bool _stringListsEqual(List<String> left, List<String> right) {
  if (left.length != right.length) return false;
  for (var index = 0; index < left.length; index++) {
    if (left[index] != right[index]) return false;
  }
  return true;
}

/// Exact scorecard rows for one player in one event. This deliberately does
/// not reuse the Board rail's selected-centered window and does not fetch the
/// tournament's unrelated games. The active scorecard keeps the former
/// five-second live-result safety cadence; retained hidden tabs and paused apps
/// keep their last complete rows without polling.
final eventPlayerGamesProvider = AutoDisposeAsyncNotifierProvider.family<
  EventPlayerGamesNotifier,
  List<GamesTourModel>,
  EventPlayerGamesKey
>(EventPlayerGamesNotifier.new);

const Duration _eventPlayerGamesRefreshInterval = Duration(seconds: 5);

class EventPlayerGamesNotifier
    extends
        AutoDisposeFamilyAsyncNotifier<
          List<GamesTourModel>,
          EventPlayerGamesKey
        > {
  Timer? _refreshTimer;
  bool _disposed = false;
  bool _initialLoadComplete = false;
  bool _refreshInFlight = false;
  bool _tabForeground = true;
  bool _lifecycleAllowsStreaming = true;
  int _activityEpoch = 0;
  late EventPlayerGamesKey _key;

  bool get _isActive => _tabForeground && _lifecycleAllowsStreaming;

  @override
  Future<List<GamesTourModel>> build(EventPlayerGamesKey arg) async {
    _key = arg;
    _disposed = false;
    _initialLoadComplete = false;
    _refreshInFlight = false;
    _activityEpoch++;
    final ownerId = arg.ownerId.trim();
    _tabForeground =
        ownerId.isEmpty || ref.read(desktopTabsProvider).activeId == ownerId;
    _lifecycleAllowsStreaming = ref.read(liveGameStreamingLifecycleProvider);
    _stopRefreshTimer();
    ref.listen<bool>(
      desktopTabsProvider.select(
        (tabs) => ownerId.isEmpty || tabs.activeId == ownerId,
      ),
      (_, next) => _setTabForeground(next),
    );
    ref.listen<bool>(liveGameStreamingLifecycleProvider, (_, next) {
      _setLifecycleAllowsStreaming(next);
    });
    ref.onDispose(() {
      _disposed = true;
      _activityEpoch++;
      _stopRefreshTimer();
    });

    try {
      return await _loadRows();
    } finally {
      // A first-load error must remain retryable while the owning tab is open.
      if (!_disposed) {
        _initialLoadComplete = true;
        _startRefreshTimer();
      }
    }
  }

  Future<bool> refresh() async {
    if (_disposed || !_initialLoadComplete || !_isActive || _refreshInFlight) {
      return false;
    }
    _refreshInFlight = true;
    final activityEpoch = _activityEpoch;
    try {
      final refreshed = await _loadRows();
      if (_disposed || !_isActive || activityEpoch != _activityEpoch) {
        return false;
      }
      final current = state.valueOrNull;
      if (current == null || !_eventPlayerGameListsEqual(current, refreshed)) {
        state = AsyncData(refreshed);
      }
      return true;
    } catch (_) {
      // Keep the last complete scorecard. A transient safety-refresh failure
      // must not blank results or fall back to a partial opening seed.
      return false;
    } finally {
      final needsCatchUp =
          !_disposed && _isActive && activityEpoch != _activityEpoch;
      _refreshInFlight = false;
      // A tab can be hidden and reactivated while its old request is still in
      // flight. The resume callback cannot start a second request at that
      // instant, so explicitly catch up after the stale request releases the
      // guard instead of waiting another five seconds.
      if (needsCatchUp) {
        scheduleMicrotask(() => unawaited(refresh()));
      }
    }
  }

  Future<List<GamesTourModel>> _loadRows() async {
    final repository = ref.read(gameRepositoryProvider);
    final rowsByTour = await Future.wait(
      _key.tourIds.map(
        (tourId) => repository.getEventGamesByPlayer(
          tourId: tourId,
          fideId: _key.fideId,
          playerName: _key.playerName,
        ),
      ),
    );
    final seenGameIds = <String>{};
    final rows =
        rowsByTour
            .expand((tourRows) => tourRows)
            .where((game) => seenGameIds.add(game.id.trim()))
            .toList();
    return convertEventPlayerGameRows(rows);
  }

  void _setTabForeground(bool foreground) {
    if (_disposed || _tabForeground == foreground) return;
    final wasActive = _isActive;
    _tabForeground = foreground;
    _handleActivityTransition(wasActive);
  }

  void _setLifecycleAllowsStreaming(bool allowsStreaming) {
    if (_disposed || _lifecycleAllowsStreaming == allowsStreaming) return;
    final wasActive = _isActive;
    _lifecycleAllowsStreaming = allowsStreaming;
    _handleActivityTransition(wasActive);
  }

  void _handleActivityTransition(bool wasActive) {
    if (wasActive == _isActive) return;
    _activityEpoch++;
    if (!_isActive) {
      _stopRefreshTimer();
      return;
    }
    _startRefreshTimer();
    unawaited(refresh());
  }

  void _startRefreshTimer() {
    _stopRefreshTimer();
    if (_disposed || !_initialLoadComplete || !_isActive) return;
    _refreshTimer = Timer.periodic(
      _eventPlayerGamesRefreshInterval,
      (_) => unawaited(refresh()),
    );
  }

  void _stopRefreshTimer() {
    _refreshTimer?.cancel();
    _refreshTimer = null;
  }

  @visibleForTesting
  bool get safetyRefreshScheduled => _refreshTimer?.isActive ?? false;
}

@visibleForTesting
List<GamesTourModel> convertEventPlayerGameRows(Iterable<Games> rows) {
  final converted = <GamesTourModel>[];
  for (final row in rows) {
    try {
      converted.add(GamesTourModel.fromGame(row));
    } catch (_) {
      // Preserve every valid round if one legacy row has incomplete players.
    }
  }
  return List<GamesTourModel>.unmodifiable(converted);
}

bool _eventPlayerGameListsEqual(
  List<GamesTourModel> current,
  List<GamesTourModel> incoming,
) {
  if (current.length != incoming.length) return false;
  for (var index = 0; index < current.length; index++) {
    if (current[index] != incoming[index]) return false;
  }
  return true;
}

/// Resolves the exact tour IDs that form the currently selected event scope.
///
/// Most event categories map to one tour. Some large broadcasts split one
/// standings table into pagination-only sibling tours such as "Open Boards
/// 1-66" and "Open Boards 67-126". A player scorecard must query each of
/// those siblings, but no unrelated category, to retain every round without
/// loading every board in the event.
List<String> resolveEventPlayerTourIds({
  required String selectedTourId,
  required String selectedTourName,
  required Iterable<({String id, String name})> eventTours,
}) {
  final normalizedSelectedId = selectedTourId.trim();
  if (normalizedSelectedId.isEmpty) return const <String>[];

  bool isPaginationCategory(String name) {
    return RegExp(
      r'Boards?\s+\d+[\-\+]?\d*\+?$',
      caseSensitive: false,
    ).hasMatch(name);
  }

  String categoryBaseName(String name) {
    return name
        .replaceAll(
          RegExp(r'\s*Boards?\s+\d+[\-\+]?\d*\+?$', caseSensitive: false),
          '',
        )
        .trim();
  }

  if (!isPaginationCategory(selectedTourName)) {
    return <String>[normalizedSelectedId];
  }

  final selectedBaseName = categoryBaseName(selectedTourName);
  final seen = <String>{normalizedSelectedId};
  final related = <String>[normalizedSelectedId];
  for (final tour in eventTours) {
    final id = tour.id.trim();
    if (id.isEmpty || !isPaginationCategory(tour.name)) continue;
    if (categoryBaseName(tour.name) != selectedBaseName) continue;
    if (seen.add(id)) related.add(id);
  }
  return List<String>.unmodifiable(related);
}

class PlayerScoreCardView extends ConsumerStatefulWidget {
  const PlayerScoreCardView({
    super.key,
    required this.player,
    this.tabContext,
    this.tabId = '',
  });

  final PlayerStandingModel player;
  final PlayerScoreCardTabContext? tabContext;
  final String tabId;

  @override
  ConsumerState<PlayerScoreCardView> createState() =>
      _PlayerScoreCardViewState();
}

class _PlayerScoreCardViewState extends ConsumerState<PlayerScoreCardView>
    with SingleTickerProviderStateMixin {
  final ScrollController _listController = DesktopScrollController();
  final FocusNode _listFocus = FocusNode(debugLabel: 'scorecard-games');
  late final FPopoverController _switcherController = FPopoverController(
    vsync: this,
  );
  int _selectedIndex = -1;

  /// The game the reader put on the wide card's board.
  String? _boardGameId;

  /// The wide card's photo, asked for once per player.
  ({int? fideId, Future<String?> url})? _photo;

  @override
  void dispose() {
    _listController.dispose();
    _listFocus.dispose();
    _switcherController.dispose();
    super.dispose();
  }

  /// The list of the card's selected section, for a card whose rows have no
  /// game to ask (official results the broadcast never relayed).
  String _sectionRatingPool(GroupBroadcast? broadcast) {
    if (broadcast == null) return 'standard';
    // Such a card already watches this for its rows (see [_resolveGames]).
    final detail = ref.watch(tourDetailScreenProvider).valueOrNull;
    final tourId = widget.tabContext?.tourId ?? detail?.aboutTourModel.id;
    final tour =
        detail?.tours
            .where((model) => model.tour.id == tourId)
            .firstOrNull
            ?.tour;
    return normalizeFidePool(
          resolveTourFidePool(
            declared: tour?.info.fideTc,
            clockText: tour?.info.tc,
            eventLabel: broadcast.timeControl,
            sectionName: tour?.name,
          ),
        ) ??
        'standard';
  }

  String _resultGlyph(GamesTourModel game, bool isWhite) {
    switch (game.gameStatus) {
      case GameStatus.whiteWins:
        return isWhite ? '1' : '0';
      case GameStatus.blackWins:
        return isWhite ? '0' : '1';
      case GameStatus.draw:
        return '½';
      case GameStatus.bothLost:
        return '0';
      case GameStatus.ongoing:
        return '–';
      case GameStatus.unknown:
        return '-';
    }
  }

  String? _roundLabel(GamesTourModel game) =>
      RoundStage(_roundSlug(game)).shortLabel;

  // ---------------------------------------------------------------------
  // Open / activate flows.
  // ---------------------------------------------------------------------

  Future<void> _openGameTab(
    GamesTourModel game,
    String tournamentTitle, {
    bool background = false,
    List<GamesTourModel> eventGames = const <GamesTourModel>[],
  }) async {
    // Capture the card's event identity before hydration can dispose its ref.
    // This is the expanded Tournament games card, not the Board hover card.
    final tabContext = widget.tabContext;
    final broadcast =
        tabContext == null
            ? ref.read(selectedBroadcastModelProvider)
            : tabContext.selectedBroadcast;
    final hasEventContext =
        tabContext?.hasEventContext ??
        (broadcast != null || ref.read(scoreCardHasEventContextProvider));
    if (hasEventContext &&
        game.source == GameSource.supabase &&
        game.tourId.trim().isNotEmpty) {
      final player =
          _sideIsPairOrPending
              ? widget.player
              : ref
                      .read(backfilledStandingPlayerProvider(widget.player))
                      .valueOrNull ??
                  widget.player;
      final scope = EventPlayerBoardScope(
        tourIds: [game.tourId],
        playerName: player.name,
        fideId: player.fideId,
        eventTitle: tournamentTitle,
        eventBroadcastId: broadcast?.id,
      );
      try {
        await openTournamentGameTab(
          ref,
          game,
          tournamentTitle,
          eventGames: eventGames,
          eventPlayerScope: scope,
          accessContext: tabContext?.accessContext,
          eventBroadcastId: scope.eventBroadcastId,
          viewSource: ChessboardView.tour,
          focus: !background,
          reuseExisting: false,
          replaceActive: false,
        );
      } catch (_) {
        if (mounted) {
          showDesktopToast(
            context,
            'Could not open event games. Please retry.',
            error: true,
          );
        }
      }
      return;
    }
    final container = ProviderScope.containerOf(context, listen: false);
    final admission =
        buildTournamentBoardTabArgs(
          game,
          tournamentTitle,
          viewSource: playerScoreCardBoardViewSource(
            tabContext: widget.tabContext,
            hasSelectedBroadcast:
                ref.read(selectedBroadcastModelProvider) != null,
          ),
          includeServerEventRail: false,
          accessContext: widget.tabContext?.accessContext,
        ).admissionContext;
    // Denied => the PGN hydrate never starts.
    if (!admitBoardSourceOpen(
      container,
      admission,
      surface: 'score_card_open',
    )) {
      return;
    }
    final openedGame = await _hydrateGameForBoardOpen(game);
    if (!readDesktopAccess(container.read, admission).isAllowed) return;
    final contextGames = _replaceGameInContext(
      eventGames.isEmpty ? <GamesTourModel>[game] : eventGames,
      openedGame,
    );
    // The board rail resolves its context from the immutable tab arguments,
    // not from the mutable legacy provider. Resolve it once before creating
    // the args so a Favorites score card cannot inherit a previously viewed
    // tournament and be refreshed as a one-event rail.
    final boardViewSource = playerScoreCardBoardViewSource(
      tabContext: widget.tabContext,
      hasSelectedBroadcast: ref.read(selectedBroadcastModelProvider) != null,
    );
    final args = buildTournamentBoardTabArgs(
      openedGame,
      tournamentTitle,
      eventGames: contextGames,
      viewSource: boardViewSource,
      includeServerEventRail: false,
      accessContext: admission,
    );
    // Keep the legacy board provider in sync with the same resolved source.
    ref.read(chessboardViewFromProviderNew.notifier).state = boardViewSource;

    openBoardGameTab(
      ref,
      args,
      focus: !background,
      reuseExisting: false,
      replaceActive: !background,
    );
  }

  Future<GamesTourModel> _hydrateGameForBoardOpen(GamesTourModel game) async {
    if (game.source != GameSource.supabase || game.gameId.trim().isEmpty) {
      return game;
    }

    try {
      final latestRow = await ref
          .read(gameRepositoryProvider)
          .getGameWithPGN(game.gameId);
      final latest = GamesTourModel.fromGame(latestRow);
      return selectFreshestNavigationGame(current: game, incoming: latest);
    } catch (_) {
      return game;
    }
  }

  List<GamesTourModel> _replaceGameInContext(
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

  void _openOpponentScoreCard(GamesTourModel game, bool playerIsWhite) {
    final opponent = playerIsWhite ? game.blackPlayer : game.whitePlayer;
    if (opponent.name.trim().isEmpty) return;
    _openAnotherPlayer(
      synthesizePlayerStandingModel(
        name: opponent.name,
        title: opponent.title,
        countryCode: opponent.federation,
        rating: opponent.rating,
        fideId: opponent.fideId,
      ),
      game: game,
    );
  }

  void _openAnotherPlayer(PlayerStandingModel player, {GamesTourModel? game}) {
    final source = widget.tabContext;
    final tourId = source?.tourId;
    if (tourId == null) {
      openPlayerScoreCard(ref, player);
      return;
    }
    openEventPlayerScoreCard(
      ref,
      player,
      tourId: tourId,
      broadcast: source?.selectedBroadcast,
      accessContext: source?.accessContext,
      games: game == null ? null : [game],
    );
  }

  /// One member of a consultation pair, by that member's own FIDE id. The
  /// pair's side string is never looked up as a player.
  void _openMemberProfile(ConsultationPairMember member) {
    final fideId = member.fideId;
    if (fideId == null) return;
    openPlayerProfile(
      ref,
      PlayerProfileArgs(
        playerName: member.name,
        fideId: fideId,
        title: member.title,
        federation: member.fed,
        dataSource: PlayerProfileDataSource.supabase,
      ),
    );
  }

  /// True while the card's side is a consultation pair, or may still be one
  /// because the event's pairs are loading. Nothing is read by its name then.
  bool _sideIsPairOrPending = false;

  void _openProfile(PlayerStandingModel player) {
    final PlayerProfileDataSource source =
        widget.tabContext?.profileDataSource ??
        ref.read(scoreCardPlayerProfileDataSourceProvider) ??
        PlayerProfileDataSource.supabase;
    openPlayerProfile(
      ref,
      PlayerProfileArgs(
        playerName: player.name,
        fideId: player.fideId,
        title: player.title,
        federation: player.countryCode,
        rating: player.score.round(),
        dataSource: source,
        gamebasePlayerId: player.gamebasePlayerId,
      ),
    );
  }

  Future<void> _showRowContextMenu({
    required Offset globalPos,
    required GamesTourModel game,
    required bool playerIsWhite,
    required String tournamentTitle,
    required List<GamesTourModel> eventGames,
  }) async {
    final canSaveToLibrary = canSaveDesktopGameToLibrary(game);
    final picked = await showDesktopContextMenu<_RowAction>(
      context: context,
      position: globalPos,
      width: 248,
      entries: [
        const DesktopContextMenuItem(
          value: _RowAction.open,
          icon: Icons.open_in_new_rounded,
          label: 'Open game',
        ),
        const DesktopContextMenuItem(
          value: _RowAction.openOpponent,
          icon: Icons.person_search_outlined,
          label: 'Open opponent score card',
        ),
        if (canSaveToLibrary) ...[
          const DesktopContextMenuDivider(),
          const DesktopContextMenuItem(
            value: _RowAction.saveToLibrary,
            icon: Icons.library_add_outlined,
            label: 'Save to library',
          ),
        ],
        const DesktopContextMenuDivider(),
        const DesktopContextMenuItem(
          value: _RowAction.share,
          icon: Icons.share_rounded,
          label: 'Share Game',
        ),
        const DesktopContextMenuItem(
          value: _RowAction.copyShareLink,
          icon: Icons.copy_rounded,
          label: 'Copy share link',
        ),
        const DesktopContextMenuDivider(),
        const DesktopContextMenuItem(
          value: _RowAction.copyId,
          icon: Icons.tag_rounded,
          label: 'Copy game ID',
        ),
        const DesktopContextMenuItem(
          value: _RowAction.copyFen,
          icon: Icons.short_text_rounded,
          label: 'Copy current FEN',
        ),
      ],
    );
    if (picked == null || !mounted) return;
    switch (picked) {
      case _RowAction.open:
        await _openGameTab(game, tournamentTitle, eventGames: eventGames);
      case _RowAction.openOpponent:
        _openOpponentScoreCard(game, playerIsWhite);
      case _RowAction.saveToLibrary:
        await saveDesktopGameToLibrary(
          context: context,
          ref: ref,
          game: game,
          sourceLabel:
              tournamentTitle.trim().isEmpty
                  ? widget.player.name
                  : tournamentTitle,
        );
      case _RowAction.share:
        await showDesktopGameShareDialog(
          context: context,
          ref: ref,
          game: game,
        );
      case _RowAction.copyShareLink:
        await copyResolvedDesktopGameShareUrl(context, ref: ref, game: game);
      case _RowAction.copyId:
        await Clipboard.setData(ClipboardData(text: game.gameId));
      case _RowAction.copyFen:
        final fen = game.fen?.trim();
        if (fen != null && fen.isNotEmpty) {
          await Clipboard.setData(ClipboardData(text: fen));
        }
    }
  }

  Future<void> _toggleFavorite(PlayerStandingModel player) async {
    final favorites =
        ref.read(favoritePlayersProviderNew).valueOrNull ?? const [];
    final already = favorites.any(
      (favorite) => favoritePlayerMatchesIdentity(
        favorite,
        fideId: player.fideId?.toString(),
        playerName: player.name.trim(),
        memorialSourceIdentity: player.memorialSourceIdentity,
      ),
    );
    await setDesktopPlayerFavorite(
      context,
      ref,
      favorite: !already,
      playerName: player.name,
      fideId: player.fideId?.toString(),
      countryCode: player.countryCode,
      rating: player.score,
      title: player.title,
      gamebasePlayerId: player.gamebasePlayerId,
      memorialSourceIdentity: player.memorialSourceIdentity,
      memorialRouteId: player.memorialRouteId,
    );
  }

  // ---------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final selected = widget.player;
    final tabContext = widget.tabContext;
    // A Favorites score card intentionally has no event context. Ignore a
    // stale broadcast snapshot in that case rather than loading one unrelated
    // tournament's games into the Favorites/player-history view.
    final selectedBroadcast =
        tabContext == null
            ? ref.watch(selectedBroadcastModelProvider)
            : (tabContext.hasEventContext
                ? tabContext.selectedBroadcast
                : null);
    final hasEventContext =
        tabContext == null
            ? selectedBroadcast != null ||
                ref.watch(scoreCardHasEventContextProvider)
            : tabContext.hasEventContext;
    final gamesContext =
        tabContext == null
            ? ref.watch(scoreCardGamesContextProvider)
            : tabContext.gamesContext;
    final profileDataSource =
        tabContext == null
            ? ref.watch(scoreCardPlayerProfileDataSourceProvider)
            : tabContext.profileDataSource;

    // A consultation pair's card, decided before anything is read by name:
    // the side keeps its name as the card's identity and the members are
    // shown, each with their own profile. The pair string is never searched
    // as a player (no backfill, no ratings by name), so no member's FIDE id
    // or rating can attach itself to the side.
    final (:pair, :pending) =
        hasEventContext
            ? _watchConsultationPair(
              selected.name,
              gamesContext: gamesContext,
              selectedBroadcastId: selectedBroadcast?.id,
            )
            : (pair: null, pending: false);
    _sideIsPairOrPending = pair != null || pending;
    final PlayerStandingModel player;
    final AsyncValue<AllRatingsResult> ratingsAsync;
    if (pair != null) {
      player = selected;
      ratingsAsync = const AsyncValue.data(AllRatingsResult());
    } else if (pending) {
      // Until the event's pairs are known, nothing is read by this name.
      player = selected;
      ratingsAsync = const AsyncValue.loading();
    } else {
      final hydratedAsync = ref.watch(
        backfilledStandingPlayerProvider(selected),
      );
      player = hydratedAsync.valueOrNull ?? selected;
      ratingsAsync = ref.watch(
        allRatingsProvider(
          AllRatingsRequest(fideId: player.fideId, playerName: player.name),
        ),
      );
    }

    final games = _resolveGames(
      ref: ref,
      player: player,
      hasEventContext: hasEventContext,
      gamesContext: gamesContext,
      profileDataSource: profileDataSource,
      selectedBroadcastId: selectedBroadcast?.id,
    );
    final boardContextTitle = playerScoreCardEventTitle(
      broadcastName: selectedBroadcast?.name,
      games: games.games,
    );

    final filtered = _filterAndSort(
      ref: ref,
      games: games.games,
      player: player,
      hasEventContext: hasEventContext,
    );
    final officialTourIds = <String>{
      if (tabContext?.tourId case final tourId?) tourId,
      if (hasEventContext &&
          tabContext?.tourId == null &&
          (selectedBroadcast?.id ?? '').isNotEmpty)
        selectedBroadcast!.id,
      if (hasEventContext)
        ...games.games.map((game) => game.tourId).where((id) => id.isNotEmpty),
    };
    final official = <OfficialRoundResults>[
      for (final id in officialTourIds)
        ...ref.watch(officialRoundResultsProvider(id)).valueOrNull ??
            const <OfficialRoundResults>[],
    ];
    var results = buildPlayerScoreCardResults(
      playerName: player.name,
      playerFideId: player.fideId,
      games: filtered,
      officialResults: official,
      sortByRound: hasEventContext,
    );
    // Each row is rated on its own FIDE list: the game's section decides it
    // (ratingPoolForGame), never the event's one label for every section.
    final ratings = ratingsAsync.valueOrNull;
    // Only a card with no game at all has to ask its section instead.
    final onlyOfficialRows =
        results.isNotEmpty && results.every((row) => row.game == null);
    // A chess.com event is shown in chess.com ratings, as on its other pages.
    final onlineTourId =
        hasEventContext && pair == null
            ? results
                .map((row) => row.game)
                .nonNulls
                .where((game) => isChessComGame(game.gameId))
                .firstOrNull
                ?.tourId
            : null;
    final online =
        onlineTourId == null
            ? null
            : ref.watch(eventOnlineRatingsProvider(onlineTourId));
    final onlineKey = watchPlayerKey(fideId: player.fideId, name: player.name);
    final onlineRun = online?.runOf(onlineKey);
    if (online != null && onlineRun != null) {
      results = withOnlineRatings(results, online);
    }
    final ratingPools = scoreCardRatingPools(
      results,
      fallbackPool:
          onlyOfficialRows ? _sectionRatingPool(selectedBroadcast) : 'standard',
    );
    final metrics =
        online != null && onlineRun != null
            ? onlineScoreCardMetrics(results, online, onlineKey)
            : calculateScorecardMetrics(
              playerRating: player.score.toDouble(),
              kFactor: null,
              games: scoreCardMetricGames(
                results,
                pools: ratingPools,
                playerRating: player.score.toDouble(),
                kFactorFor:
                    (pool, rating) => scoreCardKFactor(
                      pool: pool,
                      publishedK: ratings?.getK(pool),
                      rating: rating,
                      title: player.title,
                    ),
              ),
            );
    final ratingPoolsInUse =
        hasEventContext ? ratingPools.toSet() : const <String>{};
    List<GamesTourModel> boardRailGamesFor(GamesTourModel selectedGame) {
      return selectPlayerScoreCardBoardRailGames<GamesTourModel>(
        displayedGames: filtered,
        resolvedGames: games.games,
        selectedGame: selectedGame,
        isSameGame:
            (game, selected) => game.gameId.trim() == selected.gameId.trim(),
      );
    }

    final compact = isCompactWebLayout(context);
    // A pair has no places, rating or performance of its own, and a card
    // without an event has nothing to place its games in: both keep the
    // summary beside the list, as phones keep it above.
    if (!compact && hasEventContext && pair == null) {
      return _buildPerformanceCard(
        pending: pending,
        player: player,
        games: games,
        results: results,
        metrics: metrics,
        ratings: ratings,
        ratingsLoading:
            onlineRun == null &&
            ratingsAsync.isLoading &&
            !ratingsAsync.hasValue,
        ratingPools: ratingPools,
        online: onlineRun == null ? null : online,
        onlineKey: onlineKey,
        broadcast: selectedBroadcast,
        isTwic: profileDataSource == PlayerProfileDataSource.twic,
        eventTitle: boardContextTitle,
        railGamesFor: boardRailGamesFor,
      );
    }
    final identity = _ScoreCardSummary(
      player: player,
      ratingsAsync: ratingsAsync,
      hasEventContext: hasEventContext,
      results: results,
      metrics: metrics,
      ratings: ratings,
      ratingPoolsInUse: ratingPoolsInUse,
      online: onlineRun == null ? null : online,
      onlineRun: onlineRun,
      onOpenProfile: () => _openProfile(player),
      eventTitle: boardContextTitle,
      consultationPair: pair,
      onOpenMemberProfile: _openMemberProfile,
    );
    return Container(
      color: context.chessColors.background,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _Header(
            player: player,
            hasTournamentContext: _knowsEventPlayers(selectedBroadcast),
            switcherController: _switcherController,
            onSelectPlayer: _openAnotherPlayer,
            onToggleFavorite: () => _toggleFavorite(player),
            consultationPair: pair,
          ),
          Divider(height: 1, thickness: 1, color: context.chessColors.divider),
          Expanded(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (!compact) identity,
                if (!compact)
                  VerticalDivider(
                    width: 1,
                    thickness: 1,
                    color: context.chessColors.divider,
                  ),
                Expanded(
                  child: _GamesPanel(
                    phoneSummary: compact ? identity : null,
                    player: player,
                    games: filtered,
                    results: results,
                    metrics: metrics,
                    isLoading: games.isLoading,
                    hasEventContext: hasEventContext,
                    listController: _listController,
                    listFocus: _listFocus,
                    selectedIndex: _selectedIndex,
                    onSelect: (i) => setState(() => _selectedIndex = i),
                    roundLabel: _roundLabel,
                    resultGlyph: _resultGlyph,
                    onOpen:
                        (g, isWhite) => _openGameTab(
                          g,
                          boardContextTitle,
                          eventGames: boardRailGamesFor(g),
                        ),
                    onOpenBackground:
                        (g, isWhite) => _openGameTab(
                          g,
                          boardContextTitle,
                          background: true,
                          eventGames: boardRailGamesFor(g),
                        ),
                    onContext:
                        (pos, g, isWhite) => _showRowContextMenu(
                          globalPos: pos,
                          game: g,
                          playerIsWhite: isWhite,
                          tournamentTitle: boardContextTitle,
                          eventGames: boardRailGamesFor(g),
                        ),
                    onOpenOpponent: _openOpponentScoreCard,
                    onOpenOfficialOpponent:
                        (result) => _openAnotherPlayer(
                          synthesizePlayerStandingModel(
                            name: result.opponentName,
                            title: result.opponentTitle ?? '',
                            countryCode: result.opponentFed ?? '',
                            rating: result.opponentRating?.toInt() ?? 0,
                            fideId: int.tryParse(result.opponentFideId ?? ''),
                          ),
                        ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------
  // The wide card: the run through one event, told and drawn by
  // lib/desktop/performance.
  // ---------------------------------------------------------------------

  /// [pending]: the side may still turn out to be a consultation pair.
  /// [ratingsLoading]: the player's K is not read yet. With the usual one in
  /// its place "+21" would first be said as "+42".
  ///
  /// [online]: a chess.com event's own ratings, where [onlineKey] is the
  /// player. Everything on the card is on that scale, as on the narrow card
  /// and on the phone.
  Widget _buildPerformanceCard({
    required bool pending,
    required PlayerStandingModel player,
    required _ResolvedGames games,
    required List<PlayerScoreCardResult> results,
    required ScorecardMetricResult metrics,
    required AllRatingsResult? ratings,
    required bool ratingsLoading,
    required List<String> ratingPools,
    required EventOnlineRatings? online,
    required String onlineKey,
    required GroupBroadcast? broadcast,
    required bool isTwic,
    required String eventTitle,
    required List<GamesTourModel> Function(GamesTourModel game) railGamesFor,
  }) {
    final pinned = widget.tabContext?.tourId?.trim() ?? '';
    final tourIds = {
      for (final game in games.games)
        if (game.tourId.trim().isNotEmpty) game.tourId.trim(),
    };
    // TWIC knows the games of an event, not how it was played.
    final eventKey =
        isTwic
            ? ''
            : pinned.isNotEmpty
            ? pinned
            : (tourIds.toList()..sort()).join(',');
    final read = ref.watch(performanceEventProvider(eventKey));
    final event = read.valueOrNull;
    final waiting =
        pending ||
        (event == null &&
            (read.isLoading || (games.isLoading && results.isEmpty)));

    final onlineRun = online?.runOf(onlineKey);
    final rated = onlineRun?.start ?? player.score;
    final rows = <PerformanceGame>[
      for (final (index, row) in results.indexed)
        PerformanceGame(
          index: index,
          game: row.game ?? _gameOfResult(row, player),
          isWhite: row.playerIsWhite,
          label:
              row.game == null
                  ? _pointsGlyph(row.points)
                  : _resultGlyph(row.game!, row.playerIsWhite),
          unplayed: row.nonPlayed,
          myRating:
              online == null
                  ? row.playerRating ?? player.score
                  : online.ratingIn(row.game?.gameId ?? '', onlineKey) ?? 0,
          opponentRating: row.opponent.rating,
          score: row.points,
          round: event?.roundNumbers[row.roundId] ?? row.roundNumber,
          ratingChange:
              ratingsLoading
                  ? null
                  : metrics.rawGameRatingChanges.elementAtOrNull(index) ??
                      metrics.gameRatingChanges
                          .elementAtOrNull(index)
                          ?.toDouble(),
          pairName: _opponentPair(row)?.shortLabel,
        ),
    ];
    final (:score, :scoreGames) = _eventScore(player, results, event);
    final story = PerformanceStory(
      player: player.name,
      playerTitle: player.title,
      federation: player.countryCode,
      fideId: player.fideId,
      team:
          player.team ??
          results
              .map((row) {
                final game = row.game;
                return game == null
                    ? null
                    : (row.playerIsWhite ? game.whitePlayer : game.blackPlayer)
                        .team;
              })
              .nonNulls
              .firstOrNull,
      games: rows,
      event: event,
      score: score,
      scoreGames: scoreGames,
      performance: metrics.performanceRating,
      ratingDiff: ratingsLoading ? null : metrics.ratingChange,
      rating: rated,
    );

    // A rating change belongs to one list: games on several have no total, so
    // each list says its own beside its rating.
    final pools = ratingPools.toSet();
    final lists =
        metrics.byPool.length > 1
            ? metrics.byPool
            : const <String, ScorecardPoolMetrics>{};
    PerformanceHead change(int? read) => (
      value:
          ratingsLoading || read == null
              ? '–'
              : (read == 0 ? '±0' : performanceSigned(read)),
      label: 'Rating',
      color:
          ratingsLoading || read == null || read == 0
              ? null
              : read > 0
              ? context.chessColors.positive
              : context.chessColors.danger,
    );
    final PerformanceHead? rating;
    final PerformanceHead? performance;
    if (lists.isNotEmpty) {
      rating = (value: '', label: 'Rating', color: null);
      performance = (value: '', label: 'Performance', color: null);
    } else {
      rating =
          metrics.gameRatingChanges.every((change) => change == null)
              ? null
              : change(metrics.ratingChange);
      performance = switch (metrics.performanceRating) {
        null => null,
        final value => (value: '$value', label: 'Performance', color: null),
      };
    }

    final title = event?.name ?? eventTitle;
    PlayerScoreCardResult rowOf(PerformanceGame game) => results[game.index];
    void open(PerformanceGame game, {bool background = false}) {
      final own = rowOf(game).game;
      if (own == null) return;
      unawaited(
        _openGameTab(
          own,
          eventTitle,
          background: background,
          eventGames: railGamesFor(own),
        ),
      );
    }

    return PerformanceCardView(
      key: ValueKey('performance-card:$eventKey:${widget.player.name}'),
      header: _Header(
        player: player,
        hasTournamentContext: _knowsEventPlayers(broadcast),
        switcherController: _switcherController,
        onSelectPlayer: _openAnotherPlayer,
        onToggleFavorite: () => _toggleFavorite(player),
        eventTitle: title.isEmpty ? null : title,
        onOpenEvent:
            broadcast == null
                ? null
                : () => unawaited(
                  setActiveTournament(
                    ref,
                    GroupEventCardModel.fromGroupBroadcast(broadcast, const []),
                  ),
                ),
        onOpenProfile: () => _openProfile(player),
        onShare:
            !results.any((row) => row.points != null)
                ? null
                : () => _sharePerformance(
                  story: story,
                  player: player,
                  results: results,
                  eventTitle: title,
                  linkTitle: eventTitle,
                  ratingName:
                      online != null
                          ? 'Chess.com'
                          : pools.length == 1
                          ? _poolName(pools.first)
                          : null,
                ),
      ),
      story: story,
      waiting: waiting,
      loadingGames: games.isLoading,
      playerName: player.name,
      face:
          (size) => FutureBuilder<String?>(
            future: _photoUrl(player.fideId),
            builder:
                (context, photo) => PlayerInitialsAvatar(
                  photoUrl: photo.data,
                  initials: performanceInitials(player.name),
                  size: size,
                  borderRadius: size / 2,
                ),
          ),
      ratings: [
        if (onlineRun != null)
          (
            label: 'Chess.com',
            asset: PngAsset.blitzIcon,
            value:
                onlineRun.now == onlineRun.start
                    ? '${onlineRun.start}'
                    : '${onlineRun.start} → ${onlineRun.now}',
            inUse: true,
            change: null,
            performance: null,
          ),
        for (final (pool, asset) in [
          if (onlineRun == null) ...const [
            ('standard', PngAsset.classicalIcon),
            ('rapid', PngAsset.rapidIcon),
            ('blitz', PngAsset.blitzIcon),
          ],
        ])
          (
            label: _poolName(pool),
            asset: asset,
            value: ratings?.getRating(pool)?.toString(),
            inUse: pools.contains(pool),
            change:
                lists[pool] == null ? null : change(lists[pool]!.ratingChange),
            performance: lists[pool]?.performanceRating,
          ),
      ],
      rating: rating,
      ratingFrom: lists.isNotEmpty ? 0 : story.tower.rating ?? rated,
      performance: performance,
      onOpenProfile: () => _openProfile(player),
      onOpen: open,
      onOpenInBackground: (game) => open(game, background: true),
      onMenu: (game, position) {
        final own = rowOf(game).game;
        if (own == null) return;
        unawaited(
          _showRowContextMenu(
            globalPos: position,
            game: own,
            playerIsWhite: game.isWhite,
            tournamentTitle: eventTitle,
            eventGames: railGamesFor(own),
          ),
        );
      },
      onOpenOpponent: (game) {
        final row = rowOf(game);
        final own = row.game;
        if (own != null) return _openOpponentScoreCard(own, game.isWhite);
        final opponent = row.opponent;
        if (opponent.name.trim().isEmpty) return;
        _openAnotherPlayer(
          synthesizePlayerStandingModel(
            name: opponent.name,
            title: opponent.title,
            countryCode: opponent.federation,
            rating: opponent.rating,
            fideId: opponent.fideId,
          ),
        );
      },
      mayPlay: (game) => _mayPlayMoves(game.game, eventTitle, broadcast?.id),
      shownGame: (game) => _boardGameId = game.game.gameId,
      controller: _listController,
      focus: _listFocus,
    );
  }

  static String _poolName(String pool) => scorecardRatingPools[pool] ?? pool;

  static String _pointsGlyph(double? points) => switch (points) {
    null => '–',
    .5 => '½',
    _ => performancePoints(points),
  };

  /// A published result nobody relayed, as a game without a board: it has no
  /// ID, so nothing can open it.
  static GamesTourModel _gameOfResult(
    PlayerScoreCardResult row,
    PlayerStandingModel player,
  ) {
    final me = PlayerCard(
      name: player.name,
      federation: player.countryCode,
      title: player.title ?? '',
      rating: player.score,
      countryCode: player.countryCode,
      fideId: player.fideId,
      team: player.team,
    );
    final points = row.points;
    return GamesTourModel(
      gameId: '',
      whitePlayer: row.playerIsWhite ? me : row.opponent,
      blackPlayer: row.playerIsWhite ? row.opponent : me,
      whiteTimeDisplay: '',
      blackTimeDisplay: '',
      whiteClockCentiseconds: 0,
      blackClockCentiseconds: 0,
      gameStatus:
          points == .5
              ? GameStatus.draw
              : (points == 1) == row.playerIsWhite
              ? GameStatus.whiteWins
              : GameStatus.blackWins,
      roundId: row.roundId,
      tourId: row.official?.tourId ?? '',
    );
  }

  ConsultationPair? _opponentPair(PlayerScoreCardResult row) {
    final game = row.game;
    final tourId = game == null ? null : consultationPairsTourIdFor(game);
    if (tourId == null) return null;
    return watchConsultationPairsOrNull(ref, tourId)?.lookup(row.opponent.name);
  }

  /// The published score, unless more of the player's games are on the card
  /// already than it counts.
  static ({double? score, int? scoreGames}) _eventScore(
    PlayerStandingModel player,
    List<PlayerScoreCardResult> results,
    PerformanceEvent? event,
  ) {
    final done = [
      for (final row in results)
        if (row.points != null) row.points!,
    ];
    final (score, games) = performanceScore(player.matchScore);
    if (score != null && games != null && games >= done.length) {
      return (score: score, scoreGames: games);
    }
    if (done.isEmpty) return (score: null, scoreGames: null);
    // Opened from a link or a board, the player comes without the table's
    // score: three points for a win cannot be added up from the results.
    if (score == null && (event?.hasOwnPoints ?? false)) {
      final entry = event!.entryOf(player.name, player.fideId);
      if (entry != null) return (score: entry.points, scoreGames: done.length);
    }
    return (
      score: done.fold<double>(0, (sum, points) => sum + points),
      scoreGames: done.length,
    );
  }

  Future<String?> _photoUrl(int? fideId) {
    final known = _photo;
    if (known != null && known.fideId == fideId) return known.url;
    final url = FidePhotoService.getPhotoUrlOrNull(fideId?.toString());
    _photo = (fideId: fideId, url: url);
    return url;
  }

  /// The final position is open to everybody, as in the event's grid; the
  /// moves are the game, so a locked one asks for Premium here as well.
  Future<bool> _mayPlayMoves(
    GamesTourModel game,
    String title,
    String? broadcastId,
  ) async {
    final container = ProviderScope.containerOf(context, listen: false);
    final access = await resolveDesktopGameEventAccess(
      container,
      game: game,
      access: tournamentGameAccessContext(
        game,
        title,
        accessContext: widget.tabContext?.accessContext,
        viewSource: playerScoreCardBoardViewSource(
          tabContext: widget.tabContext,
          hasSelectedBroadcast: broadcastId != null,
        ),
        eventBroadcastId: broadcastId,
      ),
      eventBroadcastId: broadcastId,
    );
    return requireDesktopAction(container, access, surface: 'score_card_play');
  }

  void _sharePerformance({
    required PerformanceStory story,
    required PlayerStandingModel player,
    required List<PlayerScoreCardResult> results,
    required String eventTitle,
    required String linkTitle,
    required String? ratingName,
  }) {
    final board =
        ref.read(boardSettingsProviderNew).valueOrNull ??
        const BoardSettingsNew();
    unawaited(
      showPerformanceShareDialog(
        context,
        story: story,
        game:
            story.games
                .where((game) => game.game.gameId == _boardGameId)
                .firstOrNull,
        share: (
          eventTitle: eventTitle,
          initials: performanceInitials(player.name),
          ratingName: ratingName,
          url: _scoreCardShareUrl(
            player: player,
            results: results,
            eventTitle: linkTitle,
          ),
          board: cg.ChessboardSettings(
            enableCoordinates: false,
            animationDuration: Duration.zero,
            colorScheme: board.colorScheme,
            pieceAssets: board.pieceAssets,
          ),
          photo: () => loadSharePhoto(context, _photoUrl(player.fideId)),
        ),
      ),
    );
  }

  /// The players of the open event stand in the header's menu, when that is
  /// the event of this card.
  bool _knowsEventPlayers(GroupBroadcast? broadcast) {
    final tourId = widget.tabContext?.tourId;
    return broadcast != null &&
        (tourId == null ||
            ref
                    .watch(tourDetailScreenProvider)
                    .valueOrNull
                    ?.aboutTourModel
                    .id ==
                tourId);
  }

  /// The consultation pair named [sideName] in any ChessEver tour this card
  /// reads its games from: every tour of [gamesContext] (a combined event
  /// carries several) and, for a card opened inside an event, every tour of
  /// that event. [pair] is null when the side is a single player; [pending]
  /// is true while a tour's pairs are still being read for the first time.
  ({ConsultationPair? pair, bool pending}) _watchConsultationPair(
    String sideName, {
    required List<GamesTourModel>? gamesContext,
    required String? selectedBroadcastId,
  }) {
    final tourIds = <String>{};
    for (final game in gamesContext ?? const <GamesTourModel>[]) {
      final id = consultationPairsTourIdFor(game);
      if (id != null) tourIds.add(id);
    }
    if (selectedBroadcastId != null) {
      // [_resolveGames] watches the same event for this card's games.
      final detail = ref.watch(tourDetailScreenProvider).valueOrNull;
      final detailBroadcastId =
          detail?.aboutTourModel.groupBroadcastId?.trim() ?? '';
      if (detail != null &&
          (detailBroadcastId.isEmpty ||
              detailBroadcastId == selectedBroadcastId)) {
        for (final model in detail.tours) {
          final id = model.tour.id.trim();
          if (id.isNotEmpty) tourIds.add(id);
        }
      }
    }
    var pending = false;
    for (final id in tourIds) {
      final pairs = watchConsultationPairsOrNull(ref, id);
      if (pairs == null) {
        pending = true;
        continue;
      }
      final pair = pairs.lookup(sideName);
      if (pair != null) return (pair: pair, pending: false);
    }
    return (pair: null, pending: pending);
  }

  // ---------------------------------------------------------------------
  // Resolve which games provider to read for the active context. Mirrors
  // the priority chain the mobile screen uses.
  // ---------------------------------------------------------------------

  _ResolvedGames _resolveGames({
    required WidgetRef ref,
    required PlayerStandingModel player,
    required bool hasEventContext,
    required List<GamesTourModel>? gamesContext,
    required PlayerProfileDataSource profileDataSource,
    required String? selectedBroadcastId,
  }) {
    final contextTourId =
        (gamesContext != null && gamesContext.isNotEmpty)
            ? gamesContext.first.tourId.trim()
            : null;
    final hasExplicitEvent =
        hasEventContext && contextTourId != null && contextTourId.isNotEmpty;
    final gamebaseId = player.gamebasePlayerId?.trim();

    final shouldFetchTwic =
        hasExplicitEvent &&
        profileDataSource == PlayerProfileDataSource.twic &&
        gamebaseId != null &&
        gamebaseId.isNotEmpty;
    final shouldFetchEvent =
        hasExplicitEvent && profileDataSource != PlayerProfileDataSource.twic;

    if (hasEventContext && _hasMultipleTourIds(gamesContext)) {
      return _ResolvedGames(games: gamesContext!, isLoading: false);
    }

    if (shouldFetchTwic) {
      final req = TwicScorecardEventGamesRequest(
        playerId: gamebaseId,
        event: contextTourId,
      );
      final async = ref.watch(twicScorecardEventGamesProvider(req));
      return async.when(
        data:
            (g) => _ResolvedGames(
              games: g.isNotEmpty ? g : (gamesContext ?? const []),
              isLoading: false,
            ),
        loading:
            () => _ResolvedGames(
              games: gamesContext ?? const [],
              isLoading: true,
            ),
        error:
            (_, __) => _ResolvedGames(
              games: gamesContext ?? const [],
              isLoading: false,
            ),
      );
    }

    // An event roster can open directly, before Games or Standings have
    // mounted. A global selection in a different tab may be a sibling tour.
    final pinned = widget.tabContext?.tourId;
    if (pinned != null && pinned.isNotEmpty) {
      final detail =
          selectedBroadcastId == null
              ? null
              : ref.watch(tourDetailScreenProvider).valueOrNull;
      final tours = detail?.tours.map(
        (item) => (id: item.tour.id, name: item.tour.name),
      );
      final name = tours?.where((tour) => tour.id == pinned).firstOrNull?.name;
      return _watchExactEventPlayerGames(
        ref: ref,
        player: player,
        tourIds:
            tours == null || name == null
                ? [pinned]
                : resolveEventPlayerTourIds(
                  selectedTourId: pinned,
                  selectedTourName: name,
                  eventTours: tours,
                ),
        gamesContext: gamesContext,
      );
    }
    if (selectedBroadcastId != null) {
      final detailAsync = ref.watch(tourDetailScreenProvider);
      final detail = detailAsync.valueOrNull;
      if (detail == null) {
        return _ResolvedGames(
          games: gamesContext ?? const <GamesTourModel>[],
          isLoading: detailAsync.isLoading,
        );
      }
      final selectedTour = detail.aboutTourModel;
      final detailBroadcastId = selectedTour.groupBroadcastId?.trim() ?? '';
      if (detailBroadcastId.isNotEmpty &&
          detailBroadcastId != selectedBroadcastId) {
        // Per-tab scorecard context is restored before the legacy global
        // tournament provider finishes switching. Never issue an exact query
        // against the previous tab's event during that hand-off.
        return _ResolvedGames(
          games: gamesContext ?? const <GamesTourModel>[],
          isLoading: true,
        );
      }
      final tourIds = resolveEventPlayerTourIds(
        selectedTourId: selectedTour.id,
        selectedTourName: selectedTour.name,
        eventTours: detail.tours.map(
          (model) => (id: model.tour.id, name: model.tour.name),
        ),
      );
      if (tourIds.isEmpty) {
        return _ResolvedGames(
          games: gamesContext ?? const <GamesTourModel>[],
          isLoading: false,
        );
      }
      return _watchExactEventPlayerGames(
        ref: ref,
        player: player,
        tourIds: tourIds,
        gamesContext: gamesContext,
      );
    }

    if (shouldFetchEvent) {
      return _watchExactEventPlayerGames(
        ref: ref,
        player: player,
        tourIds: <String>[contextTourId],
        gamesContext: gamesContext,
      );
    }

    if (gamesContext != null && gamesContext.isNotEmpty) {
      return _ResolvedGames(games: gamesContext, isLoading: false);
    }

    // No valid game source — score cards only show event-context games.
    return const _ResolvedGames(games: [], isLoading: false);
  }

  _ResolvedGames _watchExactEventPlayerGames({
    required WidgetRef ref,
    required PlayerStandingModel player,
    required List<String> tourIds,
    required List<GamesTourModel>? gamesContext,
  }) {
    final async = ref.watch(
      eventPlayerGamesProvider(
        EventPlayerGamesKey(
          tourId: tourIds.first,
          additionalTourIds: tourIds.skip(1).toList(growable: false),
          playerName: player.name,
          fideId: player.fideId,
          ownerId: widget.tabId,
        ),
      ),
    );
    return async.when(
      data:
          (converted) => _ResolvedGames(
            games:
                converted.isNotEmpty ? converted : (gamesContext ?? const []),
            isLoading: false,
          ),
      loading:
          () =>
              _ResolvedGames(games: gamesContext ?? const [], isLoading: true),
      error:
          (_, __) =>
              _ResolvedGames(games: gamesContext ?? const [], isLoading: false),
    );
  }

  bool _hasMultipleTourIds(List<GamesTourModel>? games) {
    if (games == null || games.length <= 1) return false;
    final tourIds = <String>{};
    for (final game in games) {
      final tourId = game.tourId.trim();
      if (tourId.isEmpty) continue;
      tourIds.add(tourId);
      if (tourIds.length > 1) return true;
    }
    return false;
  }

  List<GamesTourModel> _filterAndSort({
    required WidgetRef ref,
    required List<GamesTourModel> games,
    required PlayerStandingModel player,
    required bool hasEventContext,
  }) {
    final utils = ref.read(playerUtilsProvider);
    final mine =
        games.where((g) {
          return utils.isSamePlayerWithFideId(
                g.whitePlayer.name,
                player.name,
                fideId1: g.whitePlayer.fideId,
                fideId2: player.fideId,
              ) ||
              utils.isSamePlayerWithFideId(
                g.blackPlayer.name,
                player.name,
                fideId1: g.blackPlayer.fideId,
                fideId2: player.fideId,
              );
        }).toList();

    // Deduplicate by gameId, keep richest opponent metadata.
    final byId = <String, GamesTourModel>{};
    for (final g in mine) {
      final existing = byId[g.gameId];
      if (existing == null) {
        byId[g.gameId] = g;
      } else {
        final isWhite = utils.isSamePlayerWithFideId(
          g.whitePlayer.name,
          player.name,
          fideId1: g.whitePlayer.fideId,
          fideId2: player.fideId,
        );
        final opp = isWhite ? g.blackPlayer : g.whitePlayer;
        final exIsWhite = utils.isSamePlayerWithFideId(
          existing.whitePlayer.name,
          player.name,
          fideId1: existing.whitePlayer.fideId,
          fideId2: player.fideId,
        );
        final exOpp = exIsWhite ? existing.blackPlayer : existing.whitePlayer;
        int score(p) {
          var s = 0;
          if (p.rating > 0) s += 2;
          if (p.countryCode.isNotEmpty) s += 1;
          if (p.title.isNotEmpty) s += 1;
          return s;
        }

        if (score(opp) > score(exOpp)) byId[g.gameId] = g;
      }
    }
    final result = withoutRepeatedCards([...byId.values]);

    final epoch = DateTime.fromMillisecondsSinceEpoch(0);
    if (hasEventContext) {
      final stages = roundStages(
        result,
        slug: _roundSlug,
        playedAt: (game) => game.playedAt,
      );
      result.sort((a, b) {
        for (final order in [
          stages[_roundSlug(a)]!.compareTo(stages[_roundSlug(b)]!),
          // The decider of a round comes after the game it decides.
          (isArmageddonGame(a) ? 1 : 0) - (isArmageddonGame(b) ? 1 : 0),
          (a.playedAt ?? epoch).compareTo(b.playedAt ?? epoch),
          (a.boardNr ?? 9999).compareTo(b.boardNr ?? 9999),
        ]) {
          if (order != 0) return order;
        }
        return 0;
      });
    } else {
      result.sort(
        (a, b) => (b.playedAt ?? epoch).compareTo(a.playedAt ?? epoch),
      );
    }
    return result;
  }
}

String _roundSlug(GamesTourModel game) {
  final slug = game.roundSlug?.trim() ?? '';
  return slug.isNotEmpty ? slug : game.roundId.trim();
}

/// The event named on the card and its share picture. Games of one section
/// carry its full name ("… | Rapid | Open"), as on the standings picture; a run
/// through several sections goes by the event. The card can open without a
/// selected event, from a game's own link or a game on Home.
@visibleForTesting
String playerScoreCardEventTitle({
  required String? broadcastName,
  required List<GamesTourModel> games,
}) {
  final sections = {
    for (final game in games) readableEventTitle(game.tourName),
  };
  return (sections.length == 1 ? sections.single : null) ??
      readableEventTitle(broadcastName) ??
      games.map(gameEventTitle).nonNulls.firstOrNull ??
      '';
}

/// The public page of this run: the event's address with the player's id.
String? _scoreCardShareUrl({
  required PlayerStandingModel player,
  required List<PlayerScoreCardResult> results,
  required String eventTitle,
}) {
  final fideId = player.fideId ?? 0;
  if (fideId <= 0) return null;
  for (final result in results) {
    final game = result.game;
    if (game == null ||
        !isDesktopUrlBackedTourIdentity(
          tourId: game.tourId,
          tourSlug: game.tourSlug,
        )) {
      continue;
    }
    final event = buildDesktopEventShareUrl(
      id: game.tourId,
      title: eventTitle,
      tourId: game.tourId,
      tourSlug: game.tourSlug,
    );
    return '$event/player/$fideId';
  }
  return null;
}

class _ResolvedGames {
  const _ResolvedGames({required this.games, required this.isLoading});
  final List<GamesTourModel> games;
  final bool isLoading;
}

enum _RowAction {
  open,
  openOpponent,
  saveToLibrary,
  share,
  copyShareLink,
  copyId,
  copyFen,
}

// ---------------------------------------------------------------------
// Header
// ---------------------------------------------------------------------

class _Header extends ConsumerWidget {
  const _Header({
    required this.player,
    required this.hasTournamentContext,
    required this.switcherController,
    required this.onSelectPlayer,
    required this.onToggleFavorite,
    this.consultationPair,
    this.eventTitle,
    this.onOpenEvent,
    this.onOpenProfile,
    this.onShare,
  });

  /// The wide card says and does these here; the summary of the others has
  /// them already.
  final String? eventTitle;
  final VoidCallback? onOpenEvent;
  final VoidCallback? onOpenProfile;
  final VoidCallback? onShare;

  final PlayerStandingModel player;
  final bool hasTournamentContext;
  final FPopoverController switcherController;
  final ValueChanged<PlayerStandingModel> onSelectPlayer;
  final VoidCallback onToggleFavorite;

  /// The card's side is a consultation pair: the header names every member,
  /// each with their own flag and title.
  final ConsultationPair? consultationPair;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final loc = ref.read(locationServiceProvider);
    final validCountry = loc.getValidCountryCode(player.countryCode);
    final favs = ref.watch(favoritePlayersProviderNew);
    final favoriteFideId = player.fideId?.toString();
    final favoritePlayerName = player.name.trim();
    final isFavorite = favs.maybeWhen(
      data:
          (players) => players.any(
            (p) =>
                (favoriteFideId != null &&
                    favoriteFideId.isNotEmpty &&
                    p.fideId == favoriteFideId) ||
                p.playerName.trim() == favoritePlayerName,
          ),
      orElse: () => false,
      skipLoadingOnRefresh: true,
      skipLoadingOnReload: true,
    );
    final favoriteLabel =
        isFavorite ? 'Remove favorite player' : 'Favorite this player';

    final compact = isCompactWebLayout(context);
    final flag =
        (player.countryCode.trim().isNotEmpty || validCountry.isNotEmpty)
            ? FederationFlag(
              federation:
                  player.countryCode.trim().isNotEmpty
                      ? player.countryCode
                      : validCountry,
              height: 16,
              width: 22,
              borderRadius: BorderRadius.circular(2),
            )
            : const SizedBox(width: 22, height: 16);

    final pair = consultationPair;
    final nameRow = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (pair != null)
          // Shrinks with the header; the last member's name gives way first.
          Flexible(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: DesktopConsultationPairName(
                key: const ValueKey<String>('score-card-header-pair'),
                pair: pair,
                full: true,
                style: TextStyle(
                  color: context.chessColors.foreground,
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.1,
                ),
                titleStyle: TextStyle(
                  color: context.chessColors.highlight,
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                ),
                flag: ConsultationPairFlagSize(
                  width: compact ? 18 : 22,
                  height: compact ? 13 : 16,
                ),
              ),
            ),
          ),
        if (pair == null &&
            (!compact || player.countryCode.trim().isNotEmpty)) ...[
          flag,
          SizedBox(width: compact ? 6 : 10),
        ],
        if (pair == null && (player.title ?? '').isNotEmpty) ...[
          Text(
            player.title!,
            style: TextStyle(
              color: context.chessColors.highlight,
              fontSize: 15,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(width: 8),
        ],
        if (pair == null)
          Flexible(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
              child: Text(
                player.name,
                maxLines: compact ? 2 : 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: context.chessColors.foreground,
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.1,
                ),
              ),
            ),
          ),
        if (hasTournamentContext) ...[
          const SizedBox(width: 4),
          Icon(
            Icons.expand_more_rounded,
            size: 18,
            color: context.chessColors.secondary,
          ),
        ],
      ],
    );

    final nameWidget =
        hasTournamentContext
            ? FTheme(
              data: context.chessColors.forui,
              child: FPopover(
                controller: switcherController,
                popoverBuilder:
                    (context, _) => _PlayerSwitcherPopover(
                      controller: switcherController,
                      onSelect: onSelectPlayer,
                    ),
                child: ClickCursor(
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: switcherController.toggle,
                    child: nameRow,
                  ),
                ),
              ),
            )
            : nameRow;

    if (compact) {
      final back = PhoneWebActions.maybeOf(context)?.onBack;
      return FTheme(
        data: context.chessColors.forui,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
          child: Row(
            children: [
              if (back != null)
                PhoneEventButton(
                  label: 'Back',
                  icon: const Icon(FIcons.chevronLeft, size: 26),
                  onPress: back,
                ),
              Expanded(child: nameWidget),
              PhoneEventButton(
                label: favoriteLabel,
                icon: Icon(
                  isFavorite ? Icons.favorite : Icons.favorite_border,
                  color:
                      isFavorite
                          ? context.chessColors.error
                          : context.chessColors.foreground,
                ),
                onPress: onToggleFavorite,
              ),
            ],
          ),
        ),
      );
    }
    final favorite = DesktopTooltip(
      message: favoriteLabel,
      child: Semantics(
        label: favoriteLabel,
        toggled: isFavorite,
        child: FButton.icon(
          style: FButtonStyle.ghost(
            (style) => style.copyWith(
              iconContentStyle:
                  (content) =>
                      content.copyWith(padding: const EdgeInsets.all(8)),
            ),
          ),
          onPress: onToggleFavorite,
          child: DesktopIcon(
            isFavorite ? SvgAsset.favouriteRedIcon : SvgAsset.favouriteIcon2,
            color:
                !isFavorite && context.chessColors.isLight
                    ? context.chessColors.secondary
                    : null,
            size: 20,
          ),
        ),
      ),
    );
    final profile = onOpenProfile;
    if (profile == null) {
      return Container(
        height: 56,
        padding: PageGrid.sides(context, top: 8, bottom: 8, phone: 20),
        decoration: BoxDecoration(color: context.chessColors.background),
        child: Row(
          children: [
            Flexible(child: nameWidget),
            const SizedBox(width: 4),
            favorite,
          ],
        ),
      );
    }
    return LayoutBuilder(
      builder: (context, box) {
        final small = box.maxWidth < 860;
        final gutter = PageGrid.gutterFor(box.maxWidth);
        return Padding(
          padding: EdgeInsets.symmetric(horizontal: gutter),
          child: Row(
            children: [
              ConstrainedBox(
                constraints: BoxConstraints(
                  // The name comes first: beside it only the buttons stay.
                  maxWidth:
                      small
                          ? math.max(120, box.maxWidth - 2 * gutter - 236)
                          : box.maxWidth * .42,
                ),
                child: nameWidget,
              ),
              const SizedBox(width: 6),
              favorite,
              const SizedBox(width: 14),
              Expanded(child: _eventLink(context)),
              const SizedBox(width: 14),
              if (small)
                DesktopHeaderIconButton(
                  icon: Icons.person_outline_rounded,
                  tooltip: 'Player profile',
                  onPress: profile,
                )
              else
                DesktopHeaderActionButton(
                  label: 'Player profile',
                  icon: Icons.person_outline_rounded,
                  onPress: profile,
                ),
              if (onShare case final share?) ...[
                const SizedBox(width: 10),
                SharePictureButton(onShare: (_) => share()),
              ],
            ],
          ),
        );
      },
    );
  }

  /// The event, quietly: a click goes to its page.
  Widget _eventLink(BuildContext context) {
    final title = eventTitle;
    if (title == null) return const SizedBox.shrink();
    final line = Align(
      alignment: Alignment.centerLeft,
      child: PerformanceEventLine(
        title,
        orNothing: true,
        style: TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.w500,
          color: context.chessColors.metadata,
        ),
      ),
    );
    final open = onOpenEvent;
    if (open == null) return line;
    return Semantics(
      link: true,
      child: ClickCursor(child: GestureDetector(onTap: open, child: line)),
    );
  }
}

class _PlayerSwitcherPopover extends ConsumerWidget {
  const _PlayerSwitcherPopover({
    required this.controller,
    required this.onSelect,
  });

  final FPopoverController controller;
  final ValueChanged<PlayerStandingModel> onSelect;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selected = ref.watch(selectedPlayerProvider);
    final players = ref.watch(playerTourScreenProvider).valueOrNull ?? const [];
    if (players.isEmpty) {
      return _PopoverShell(
        child: Padding(
          padding: EdgeInsets.all(16),
          child: Text(
            'No other players in this tournament.',
            style: TextStyle(
              color: context.chessColors.secondary,
              fontSize: 12,
            ),
          ),
        ),
      );
    }
    return _PopoverShell(
      child: SizedBox(
        width: 320,
        height: math.min(420.0, players.length * 36.0 + 16),
        child: DesktopScrollHost(
          child: ListView.builder(
            physics: const DesktopScrollPhysics(),
            padding: const EdgeInsets.symmetric(vertical: 6),
            itemCount: players.length,
            itemBuilder: (context, i) {
              final p = players[i];
              final active =
                  selected?.name == p.name && selected?.fideId == p.fideId;
              return ClickCursor(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () {
                    controller.hide();
                    onSelect(p);
                  },
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    color:
                        active
                            ? context.chessColors.accent.withValues(alpha: 0.12)
                            : Colors.transparent,
                    child: Row(
                      children: [
                        if (p.countryCode.trim().isNotEmpty)
                          FederationFlag(
                            federation: p.countryCode,
                            height: 12,
                            width: 18,
                            borderRadius: BorderRadius.circular(2),
                          )
                        else
                          const SizedBox(width: 18, height: 12),
                        const SizedBox(width: 10),
                        if ((p.title ?? '').isNotEmpty) ...[
                          Text(
                            p.title!,
                            style: TextStyle(
                              color: context.chessColors.highlight,
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const SizedBox(width: 6),
                        ],
                        Expanded(
                          child: Text(
                            p.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color:
                                  active
                                      ? context.chessColors.accent
                                      : context.chessColors.foreground,
                              fontSize: 12,
                              fontWeight:
                                  active ? FontWeight.w700 : FontWeight.w500,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          '${p.score}',
                          style: TextStyle(
                            color: context.chessColors.secondary,
                            fontSize: 11,
                            fontFeatures: [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

class _PopoverShell extends StatelessWidget {
  const _PopoverShell({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: context.chessColors.panel,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: context.chessColors.divider),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.45),
            blurRadius: 20,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: child,
    );
  }
}

// ---------------------------------------------------------------------
// Player information above the games on phones and alongside them on desktop.
// ---------------------------------------------------------------------

class _ScoreCardSummary extends StatelessWidget {
  const _ScoreCardSummary({
    required this.results,
    required this.metrics,
    required this.player,
    required this.ratingsAsync,
    required this.hasEventContext,
    required this.eventTitle,
    required this.ratings,
    required this.ratingPoolsInUse,
    required this.onOpenProfile,
    this.consultationPair,
    this.onOpenMemberProfile,
    this.online,
    this.onlineRun,
  });

  /// In a chess.com event: its chess.com ratings, and the player's own.
  final EventOnlineRatings? online;
  final OnlineRatingRun? onlineRun;

  /// The card's side is a consultation pair: the photo is the first
  /// member's, with the second beside it, and each member with a FIDE id
  /// gets their own profile button. The side itself has no profile.
  final ConsultationPair? consultationPair;
  final ValueChanged<ConsultationPairMember>? onOpenMemberProfile;

  final PlayerStandingModel player;
  final AsyncValue<AllRatingsResult> ratingsAsync;
  final List<PlayerScoreCardResult> results;
  final ScorecardMetricResult metrics;
  final bool hasEventContext;
  final String eventTitle;
  final AllRatingsResult? ratings;

  /// The FIDE lists this event's games are rated on, read from each game's
  /// own section. Their tiles are marked: the estimates below count from
  /// those ratings, whatever the event is labelled.
  final Set<String> ratingPoolsInUse;
  final VoidCallback onOpenProfile;

  Widget _ratingTile(String pool, String asset) => _RatingTile(
    label: scorecardRatingPools[pool]!,
    asset: asset,
    value: ratings?.getRating(pool),
    loading: ratingsAsync.isLoading,
    inUse: ratingPoolsInUse.contains(pool),
    sharesEvent: ratingPoolsInUse.length > 1,
    onTap: _openSideProfile,
  );

  /// A pair's ratings are its members': a tile opens the first member who
  /// has a FIDE id, never a profile looked up by the pair's name.
  void _openSideProfile() {
    final pair = consultationPair;
    if (pair == null) return onOpenProfile();
    for (final member in pair.members) {
      if (member.fideId != null) return onOpenMemberProfile?.call(member);
    }
  }

  @override
  Widget build(BuildContext context) {
    final pair = consultationPair;
    final initials = _initialsFor(player.name);
    final compact = isCompactWebLayout(context);
    final perf = hasEventContext ? _computePerformance() : null;
    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (compact && eventTitle.isNotEmpty) ...[
          Text(
            eventTitleInLines(eventTitle),
            textAlign: TextAlign.center,
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: context.chessColors.secondary,
            ),
          ),
          const SizedBox(height: 10),
        ],
        if (!compact) ...[
          Center(
            child:
                pair != null
                    ? _ConsultationPairAvatar(pair: pair)
                    : SizedBox(
                      width: 200,
                      height: 200,
                      child: FutureBuilder<String?>(
                        future: FidePhotoService.getPhotoUrlOrNull(
                          player.fideId?.toString(),
                        ),
                        builder: (context, snap) {
                          return PlayerInitialsAvatar(
                            photoUrl: snap.data,
                            initials: initials,
                            size: 200,
                            borderRadius: 14,
                            title: player.title,
                          );
                        },
                      ),
                    ),
          ),
          const SizedBox(height: 20),
        ],
        if (onlineRun case final run?)
          _RatingTile(
            label: 'Chess.com',
            asset: PngAsset.blitzIcon,
            value: run.start,
            now: run.now,
            loading: false,
            onTap: _openSideProfile,
          )
        else
          Row(
            children: [
              Expanded(child: _ratingTile('standard', PngAsset.classicalIcon)),
              const SizedBox(width: 6),
              Expanded(child: _ratingTile('rapid', PngAsset.rapidIcon)),
              const SizedBox(width: 6),
              Expanded(child: _ratingTile('blitz', PngAsset.blitzIcon)),
            ],
          ),
        SizedBox(height: compact ? 8 : 14),
        _PerformanceCard(
          perf: perf,
          hasEventContext: hasEventContext,
          changeLabel: onlineRun == null ? 'Est. Elo Δ' : 'Rating Δ',
        ),
        if (pair == null) ...[
          const SizedBox(height: 10),
          DesktopHeaderActionButton(
            label: 'Open player profile',
            icon: Icons.person_outline_rounded,
            onPress: onOpenProfile,
            fillWidth: true,
          ),
          if (hasEventContext && results.isNotEmpty) ...[
            const SizedBox(height: 10),
            Builder(
              builder:
                  (context) => SharePictureButton(
                    fillWidth: true,
                    onShare: (position) => _share(context, position),
                  ),
            ),
          ],
        ] else
          // One profile per member who has a FIDE id.
          for (final member in pair.members)
            if (member.fideId != null) ...[
              const SizedBox(height: 10),
              DesktopHeaderActionButton(
                key: ValueKey<String>(
                  'score-card-member-profile-${member.fideId}',
                ),
                label: member.fullLabel,
                icon: Icons.person_outline_rounded,
                onPress: () => onOpenMemberProfile?.call(member),
                tooltip: "Open ${member.fullLabel}'s profile",
                fillWidth: true,
              ),
            ],
      ],
    );
    if (compact) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
        child: content,
      );
    }
    return SizedBox(
      width: 360,
      child: DesktopScrollHost(
        child: SingleChildScrollView(
          physics: const DesktopScrollPhysics(),
          padding: const EdgeInsets.all(20),
          child: content,
        ),
      ),
    );
  }

  /// The player's run through this event, as a link or a picture.
  void _share(BuildContext context, Offset position) {
    final url = _scoreCardShareUrl(
      player: player,
      results: results,
      eventTitle: eventTitle,
    );
    showSharePictureMenu(
      context,
      position: position,
      hasLink: url != null,
      link: () => url,
      fileName: '${player.name} $eventTitle',
      placement: WebPlacement.player,
      poster: () async {
        final perf = _computePerformance();
        final photo = await loadSharePhoto(
          context,
          FidePhotoService.getPhotoUrlOrNull(player.fideId?.toString()),
        );
        return PlayerEventShareImageCard(
          width: kSharePictureWidth,
          player: player,
          photo: photo,
          eventName: eventTitle.isEmpty ? null : eventTitleInLines(eventTitle),
          performanceRating: perf?.performance,
          eventScore: perf?.score,
          eventTotalGames: perf?.games,
          ratingDiff: perf?.ratingDiff,
          rating: onlineRun?.start ?? (player.score > 0 ? player.score : null),
          rows: [for (final result in results) _shareRow(result)],
        );
      },
    );
  }

  PlayerEventShareGameRow _shareRow(PlayerScoreCardResult result) {
    final points = result.points;
    final game = result.game;
    final official = result.official;
    final opponent =
        result.playerIsWhite ? game?.blackPlayer : game?.whitePlayer;
    return PlayerEventShareGameRow(
      roundLabel: result.roundNumber?.toString(),
      countryCode: opponent?.federation ?? official?.opponentFed ?? '',
      title: opponent?.title ?? official?.opponentTitle,
      name: opponent?.name ?? official?.opponentName ?? '',
      rating:
          online != null
              ? result.opponent.rating
              : opponent?.rating ?? official?.opponentRating?.toInt() ?? 0,
      ratingChange: null,
      result:
          points == null
              ? '–'
              : points == 0.5
              ? '½'
              : points == points.truncate()
              ? '${points.truncate()}'
              : '$points',
      outcome:
          points == null
              ? PlayerEventGameOutcome.other
              : points >= 1
              ? PlayerEventGameOutcome.win
              : points > 0
              ? PlayerEventGameOutcome.draw
              : PlayerEventGameOutcome.loss,
      isWhite: result.playerIsWhite,
      isUnplayed: result.nonPlayed,
    );
  }

  _PerformanceData? _computePerformance() {
    final completed = results.where((row) => row.points != null).toList();
    if (completed.isEmpty) return null;
    return _PerformanceData(
      performance: metrics.performanceRating,
      score: completed.fold(0.0, (sum, row) => sum + row.points!),
      games: completed.length,
      scoreText: player.matchScore,
      ratingDiff: metrics.ratingChange,
      // Games on more than one list have no single estimate: one line each.
      lists:
          metrics.byPool.length > 1
              ? [
                for (final MapEntry(key: pool, value: list)
                    in metrics.byPool.entries)
                  (
                    label: scorecardRatingPools[pool] ?? pool,
                    performance: list.performanceRating,
                    ratingDiff: list.ratingChange,
                  ),
              ]
              : const [],
    );
  }
}

typedef _ListEstimate = ({String label, int? performance, int? ratingDiff});

/// A consultation pair's photo slot: the first member large, the second
/// smaller over its lower corner, each from their own FIDE id with their
/// own initials. The titles sit with the names in the header, so no badge
/// strip runs under the smaller photo.
class _ConsultationPairAvatar extends StatelessWidget {
  const _ConsultationPairAvatar({required this.pair});

  final ConsultationPair pair;

  static const double _size = 200;
  static const double _inset = 72;
  static const double _ring = 4;

  @override
  Widget build(BuildContext context) {
    final first = pair.members.first;
    final second = pair.members[1];
    Widget photo(ConsultationPairMember member, double size, double radius) {
      return FutureBuilder<String?>(
        future: FidePhotoService.getPhotoUrlOrNull(member.fideId?.toString()),
        builder:
            (context, snap) => PlayerInitialsAvatar(
              photoUrl: snap.data,
              initials: member.initials,
              size: size,
              borderRadius: radius,
            ),
      );
    }

    return Semantics(
      label: pair.fullLabel,
      image: true,
      child: SizedBox(
        width: _size,
        height: _size,
        child: Stack(
          children: [
            Positioned.fill(child: photo(first, _size, 14)),
            Positioned(
              right: 0,
              bottom: 0,
              child: Container(
                key: const ValueKey<String>('score-card-pair-second-avatar'),
                padding: const EdgeInsets.all(_ring),
                decoration: BoxDecoration(
                  color: context.chessColors.background,
                  borderRadius: BorderRadius.circular(10 + _ring),
                ),
                child: SizedBox.square(
                  dimension: _inset,
                  child: photo(second, _inset, 10),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PerformanceData {
  const _PerformanceData({
    this.scoreText,
    required this.performance,
    required this.score,
    required this.games,
    required this.ratingDiff,
    this.lists = const [],
  });
  final int? performance;
  final double score;
  final int games;
  final int? ratingDiff;
  final String? scoreText;

  /// The two estimates of each rating list, when the card's games are on
  /// more than one. Empty for the usual card of one list.
  final List<_ListEstimate> lists;
}

String _initialsFor(String name) {
  final parts = name.split(',');
  if (parts.length > 1) {
    final a = parts[0].trim();
    final b = parts[1].trim();
    return '${a.isNotEmpty ? a[0] : ''}${b.isNotEmpty ? b[0] : ''}';
  }
  final t = name.trim();
  if (t.isEmpty) return '';
  return t.substring(0, math.min(2, t.length));
}

class _RatingTile extends StatefulWidget {
  const _RatingTile({
    required this.label,
    required this.asset,
    required this.value,
    required this.loading,
    required this.onTap,
    this.inUse = false,
    this.sharesEvent = false,
    this.now,
  });

  final String label;
  final String asset;
  final int? value;

  /// Where the rating stands by now, when it moved from [value].
  final int? now;
  final bool loading;
  final VoidCallback onTap;

  /// The list this event's games are rated on, or one of them when the
  /// event has games on more than one ([sharesEvent]).
  final bool inUse;
  final bool sharesEvent;

  @override
  State<_RatingTile> createState() => _RatingTileState();
}

class _RatingTileState extends State<_RatingTile> {
  bool _hover = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    // A list in use wears the sidebar's selected state: a primary tint on
    // the fill and the edge, and the label in the accent.
    final inUse = widget.inUse;
    final compact = isCompactWebLayout(context);
    final restFill =
        inUse
            ? Color.alphaBlend(
              context.chessColors.accent.withValues(alpha: 0.10),
              context.chessColors.panel,
            )
            : context.chessColors.panel;
    final hoverFill =
        inUse
            ? Color.alphaBlend(
              context.chessColors.accent.withValues(alpha: 0.16),
              context.chessColors.hover,
            )
            : context.chessColors.hover;
    final restEdge =
        inUse
            ? context.chessColors.accent.withValues(alpha: 0.35)
            : context.chessColors.divider;
    final hoverEdge = context.chessColors.accent.withValues(
      alpha: inUse ? 0.55 : 0.4,
    );
    final tile = ClickCursor(
      child: MouseRegion(
        onEnter: (_) => setState(() => _hover = true),
        onExit:
            (_) => setState(() {
              _hover = false;
              _pressed = false;
            }),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          onTapDown: (_) => setState(() => _pressed = true),
          onTapUp: (_) => setState(() => _pressed = false),
          onTapCancel: () => setState(() => _pressed = false),
          // Fill and border ride one hover spring so they ease in step with
          // the scale spring instead of a 120 ms linear fade beside it.
          child: SingleMotionBuilder(
            value: _hover ? 1.0 : 0.0,
            motion: DesktopMotion.hover,
            builder: (context, h, content) {
              final t = h.clamp(0.0, 1.0);
              return SingleMotionBuilder(
                value: _pressed ? 0.97 : (_hover ? 1.015 : 1.0),
                motion: _pressed ? DesktopMotion.tap : DesktopMotion.hover,
                builder:
                    (context, scale, child) =>
                        MotionScale(scale: scale, child: child),
                child: Container(
                  // The active tile's tooltip portal loosens its constraints.
                  // Fill the width allocated by Expanded in either case.
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 10,
                  ),
                  height: compact ? 46 : 92,
                  decoration: BoxDecoration(
                    color: Color.lerp(restFill, hoverFill, t),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: Color.lerp(restEdge, hoverEdge, t)!,
                    ),
                  ),
                  child: content,
                ),
              );
            },
            child: Flex(
              direction: compact ? Axis.horizontal : Axis.vertical,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Image.asset(
                  widget.asset,
                  color: context.chessColors.tempoAssetTint(widget.asset),
                  semanticLabel: compact ? widget.label : null,
                  width: 18,
                  height: 18,
                  cacheWidth:
                      (18 * MediaQuery.devicePixelRatioOf(context)).round(),
                  cacheHeight:
                      (18 * MediaQuery.devicePixelRatioOf(context)).round(),
                ),
                if (compact)
                  const SizedBox(width: 6)
                else ...[
                  const SizedBox(height: 6),
                  Text(
                    widget.label,
                    style: TextStyle(
                      color:
                          inUse
                              ? context.chessColors.accent
                              : context.chessColors.muted,
                      fontSize: 10,
                      fontWeight: FontWeight.w600,
                      letterSpacing: 0.4,
                    ),
                  ),
                  const SizedBox(height: 4),
                ],
                Flexible(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      widget.loading
                          ? '–'
                          : widget.now == null || widget.now == widget.value
                          ? (widget.value?.toString() ?? '–')
                          : '${widget.value} → ${widget.now}',
                      style: TextStyle(
                        color: context.chessColors.foreground,
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (!inUse) return tile;
    return PlainDesktopTooltip(
      message:
          widget.sharesEvent
              ? 'Some games of this event are rated on the '
                  '${widget.label} list.'
              : 'This event is rated on the ${widget.label} list.',
      child: tile,
    );
  }
}

class _PerformanceCard extends StatelessWidget {
  const _PerformanceCard({
    required this.perf,
    required this.hasEventContext,
    required this.changeLabel,
  });

  final _PerformanceData? perf;
  final bool hasEventContext;
  final String changeLabel;

  @override
  Widget build(BuildContext context) {
    final lists = perf?.lists ?? const <_ListEstimate>[];
    if (lists.isNotEmpty) {
      return Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: context.chessColors.panel,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: context.chessColors.divider),
        ),
        child: _ListEstimates(
          lists: lists,
          score:
              perf!.scoreText ?? '${_fmtScore(perf!.score)} / ${perf!.games}',
        ),
      );
    }
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: context.chessColors.panel,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: context.chessColors.divider),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          _PerfStat(
            label: 'Est. perf.',
            value: perf?.performance?.toString() ?? '–',
            color: context.chessColors.foreground,
          ),
          _PerfStat(
            label: 'Score',
            value:
                perf == null
                    ? '–'
                    : perf!.scoreText ??
                        '${_fmtScore(perf!.score)} / ${perf!.games}',
            color: context.chessColors.foreground,
          ),
          _PerfStat(
            label: changeLabel,
            value:
                perf?.ratingDiff == null
                    ? '–'
                    : (perf!.ratingDiff! >= 0
                        ? '+${perf!.ratingDiff}'
                        : '${perf!.ratingDiff}'),
            color:
                perf?.ratingDiff == null
                    ? context.chessColors.foreground
                    : (perf!.ratingDiff! >= 0
                        ? context.chessColors.statusGreen
                        : context.chessColors.error),
          ),
        ],
      ),
    );
  }

  String _fmtScore(double s) {
    if (s == s.truncate()) return s.truncate().toString();
    return s.toString();
  }
}

String _signedChange(int? change) =>
    change == null ? '–' : (change >= 0 ? '+$change' : '$change');

Color _changeColor(BuildContext context, int? change) =>
    change == null
        ? context.chessColors.foreground
        : (change >= 0
            ? context.chessColors.statusGreen
            : context.chessColors.error);

TextStyle _perfLabelStyle(BuildContext context) => TextStyle(
  color: context.chessColors.muted,
  fontSize: 9,
  fontWeight: FontWeight.w700,
  letterSpacing: 0.6,
);

/// The estimates of a card whose games are on more than one rating list: a
/// row for each list under the same two headings, and the event's score
/// above them. A rating change belongs to one rating, so there is no total.
class _ListEstimates extends StatelessWidget {
  const _ListEstimates({required this.lists, required this.score});

  final List<_ListEstimate> lists;
  final String score;

  @override
  Widget build(BuildContext context) {
    const rowGap = EdgeInsets.only(top: 6);
    Widget number(String text, Color color) => Padding(
      padding: rowGap,
      child: Align(
        alignment: Alignment.centerRight,
        child: Text(
          text,
          style: TextStyle(
            color: color,
            fontSize: 14,
            fontWeight: FontWeight.w800,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ),
    );
    Widget heading(String text) => Align(
      alignment: Alignment.centerRight,
      child: Text(text.toUpperCase(), style: _perfLabelStyle(context)),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Text('SCORE', style: _perfLabelStyle(context)),
            const Spacer(),
            Text(
              score,
              style: TextStyle(
                color: context.chessColors.foreground,
                fontSize: 14,
                fontWeight: FontWeight.w800,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Table(
          columnWidths: const {
            0: FlexColumnWidth(1.3),
            1: FlexColumnWidth(),
            2: FlexColumnWidth(),
          },
          defaultVerticalAlignment: TableCellVerticalAlignment.middle,
          children: [
            TableRow(
              children: [
                const SizedBox.shrink(),
                heading('Est. perf.'),
                heading('Est. Elo Δ'),
              ],
            ),
            for (final list in lists)
              TableRow(
                children: [
                  Padding(
                    padding: rowGap,
                    child: Text(
                      list.label,
                      style: TextStyle(
                        color: context.chessColors.secondary,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  number(
                    list.performance?.toString() ?? '–',
                    context.chessColors.foreground,
                  ),
                  number(
                    _signedChange(list.ratingDiff),
                    _changeColor(context, list.ratingDiff),
                  ),
                ],
              ),
          ],
        ),
      ],
    );
  }
}

class _PerfStat extends StatelessWidget {
  const _PerfStat({
    required this.label,
    required this.value,
    required this.color,
  });

  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          label.toUpperCase(),
          style: TextStyle(
            color: context.chessColors.muted,
            fontSize: 9,
            fontWeight: FontWeight.w700,
            letterSpacing: 0.6,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          value,
          style: TextStyle(
            color: color,
            fontSize: 16,
            fontWeight: FontWeight.w800,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------
// Games panel (right column)
// ---------------------------------------------------------------------

class _GamesPanel extends ConsumerWidget {
  const _GamesPanel({
    required this.phoneSummary,
    required this.results,
    required this.metrics,
    required this.onOpenOfficialOpponent,
    required this.player,
    required this.games,
    required this.isLoading,
    required this.hasEventContext,
    required this.listController,
    required this.listFocus,
    required this.selectedIndex,
    required this.onSelect,
    required this.roundLabel,
    required this.resultGlyph,
    required this.onOpen,
    required this.onOpenBackground,
    required this.onContext,
    required this.onOpenOpponent,
  });

  final PlayerStandingModel player;
  final List<GamesTourModel> games;
  final bool isLoading;
  final bool hasEventContext;
  final ScrollController listController;
  final FocusNode listFocus;
  final int selectedIndex;
  final ValueChanged<int> onSelect;
  final String? Function(GamesTourModel game) roundLabel;
  final String Function(GamesTourModel game, bool isWhite) resultGlyph;
  final void Function(GamesTourModel game, bool isWhite) onOpen;
  final void Function(GamesTourModel game, bool isWhite) onOpenBackground;
  final void Function(Offset pos, GamesTourModel game, bool isWhite) onContext;
  final void Function(GamesTourModel game, bool playerIsWhite) onOpenOpponent;
  final List<PlayerScoreCardResult> results;
  final ScorecardMetricResult metrics;
  final ValueChanged<OfficialRoundResult> onOpenOfficialOpponent;
  final Widget? phoneSummary;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (phoneSummary != null) return _buildBody(context, ref);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _GamesHeader(isLoading: isLoading),
        Divider(height: 1, thickness: 1, color: context.chessColors.divider),
        Expanded(child: _buildBody(context, ref)),
      ],
    );
  }

  Widget _buildBody(BuildContext context, WidgetRef ref) {
    final summary = phoneSummary;
    final intro =
        summary == null
            ? null
            : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                summary,
                _GamesHeader(isLoading: isLoading),
                Divider(
                  height: 1,
                  thickness: 1,
                  color: context.chessColors.divider,
                ),
              ],
            );
    Widget empty(Widget child) =>
        intro == null
            ? child
            : ListView(
              controller: listController,
              padding: EdgeInsets.zero,
              children: [intro, if (!isLoading) child],
            );
    if (isLoading && results.isEmpty) {
      return empty(
        Center(
          child: SizedBox(
            width: 18,
            height: 18,
            child: DesktopSpinner(
              strokeWidth: 2,
              valueColor: AlwaysStoppedAnimation(context.chessColors.accent),
            ),
          ),
        ),
      );
    }
    if (results.isEmpty) {
      return empty(
        Center(
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.menu_book_outlined,
                  size: 32,
                  color: context.chessColors.muted,
                ),
                const SizedBox(height: 12),
                Text(
                  'No games in this tournament yet',
                  style: TextStyle(
                    color: context.chessColors.secondary,
                    fontSize: 13,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Games will appear here as the rounds are played.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: context.chessColors.muted,
                    fontSize: 11,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }
    return Focus(
      focusNode: listFocus,
      onKeyEvent: (node, event) {
        if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
          return KeyEventResult.ignored;
        }
        final key = event.logicalKey;
        if (key == LogicalKeyboardKey.arrowDown) {
          final next = (selectedIndex + 1).clamp(0, results.length - 1);
          onSelect(next);
          return KeyEventResult.handled;
        }
        if (key == LogicalKeyboardKey.arrowUp) {
          final next = (selectedIndex - 1).clamp(0, results.length - 1);
          onSelect(next);
          return KeyEventResult.handled;
        }
        if (key == LogicalKeyboardKey.pageDown) {
          final next = (selectedIndex + kDesktopListPageStep).clamp(
            0,
            results.length - 1,
          );
          onSelect(next);
          return KeyEventResult.handled;
        }
        if (key == LogicalKeyboardKey.pageUp) {
          final next = (selectedIndex - kDesktopListPageStep).clamp(
            0,
            results.length - 1,
          );
          onSelect(next);
          return KeyEventResult.handled;
        }
        if (key == LogicalKeyboardKey.home) {
          onSelect(0);
          return KeyEventResult.handled;
        }
        if (key == LogicalKeyboardKey.end) {
          onSelect(results.length - 1);
          return KeyEventResult.handled;
        }
        if (key == LogicalKeyboardKey.enter ||
            key == LogicalKeyboardKey.space) {
          if (selectedIndex >= 0 && selectedIndex < results.length) {
            final entry = results[selectedIndex];
            final game = entry.game;
            if (game != null) onOpen(game, entry.playerIsWhite);
          }
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: ListView.builder(
        controller: listController,
        physics: const DesktopScrollPhysics(),
        padding: const EdgeInsets.symmetric(vertical: 4),
        itemCount: results.length + (intro == null ? 0 : 1),
        itemBuilder: (context, item) {
          // One scroll view keeps all games reachable in landscape, with
          // their original zero-based indices for selection and metrics.
          if (intro != null && item == 0) return intro;
          final index = intro == null ? item : item - 1;
          final entry = results[index];
          final g = entry.game;
          if (g == null) {
            final official = entry.official!;
            return OfficialPlayerResultRow(
              key: ValueKey('official:${official.tourId}:${official.roundId}'),
              compact: intro != null,
              result: official,
              roundLabel: entry.roundLabel,
              ratingChange: metrics.gameRatingChanges[index],
              onOpenOpponent:
                  official.color == null
                      ? null
                      : () => onOpenOfficialOpponent(official),
            );
          }
          final isWhite = entry.playerIsWhite;
          final change = metrics.gameRatingChanges[index];
          return _GameRow(
            index: index,
            game: g,
            playerIsWhite: isWhite,
            playerName: player.name,
            roundLabel: hasEventContext ? roundLabel(g) : null,
            opponentRatingChange: change?.toDouble(),
            opponentOverride: entry.opponent,
            result: resultGlyph(g, isWhite),
            record: entry.record,
            selected: index == selectedIndex,
            onTap: () {
              onSelect(index);
              onOpen(g, isWhite);
            },
            onMiddleClick: () => onOpenBackground(g, isWhite),
            onContext: (pos) => onContext(pos, g, isWhite),
            onOpenOpponent: () => onOpenOpponent(g, isWhite),
          );
        },
      ),
    );
  }
}

class _GamesHeader extends StatelessWidget {
  const _GamesHeader({required this.isLoading});

  final bool isLoading;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: PageGrid.sides(context, top: 12, bottom: 12, phone: 20),
      child: Row(
        children: [
          Text(
            'Tournament games',
            style: TextStyle(
              color: context.chessColors.foreground,
              fontSize: 13,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.1,
            ),
          ),
          const Spacer(),
          if (isLoading)
            SizedBox(
              width: 12,
              height: 12,
              child: DesktopSpinner(
                strokeWidth: 1.4,
                valueColor: AlwaysStoppedAnimation(context.chessColors.accent),
              ),
            ),
        ],
      ),
    );
  }
}

/// One row of a player's tournament games, for the click test.
@visibleForTesting
Widget buildPlayerGameRowForTesting({
  required GamesTourModel game,
  required VoidCallback onOpenGame,
  required VoidCallback onOpenOpponent,
}) => _GameRow(
  index: 0,
  game: game,
  playerIsWhite: true,
  playerName: game.whitePlayer.name,
  roundLabel: '1',
  opponentRatingChange: null,
  result: '1',
  selected: false,
  onTap: onOpenGame,
  onMiddleClick: () {},
  onContext: (_) {},
  onOpenOpponent: onOpenOpponent,
);

class _GameRow extends StatefulWidget {
  const _GameRow({
    this.opponentOverride,
    required this.index,
    required this.game,
    required this.playerIsWhite,
    required this.playerName,
    required this.roundLabel,
    required this.opponentRatingChange,
    required this.result,
    this.record = TournamentGameRecord.played,
    required this.selected,
    required this.onTap,
    required this.onMiddleClick,
    required this.onContext,
    required this.onOpenOpponent,
  });

  final int index;
  final PlayerCard? opponentOverride;
  final GamesTourModel game;
  final bool playerIsWhite;
  final String playerName;
  final String? roundLabel;
  final double? opponentRatingChange;
  final String result;

  final TournamentGameRecord record;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback onMiddleClick;
  final ValueChanged<Offset> onContext;
  final VoidCallback onOpenOpponent;

  @override
  State<_GameRow> createState() => _GameRowState();
}

class _GameRowState extends State<_GameRow> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final game = widget.game;
    final opponent =
        widget.opponentOverride ??
        (widget.playerIsWhite ? game.blackPlayer : game.whitePlayer);
    final bg =
        widget.selected
            ? context.chessColors.accent.withValues(alpha: 0.10)
            : (_hover ? context.chessColors.hover : Colors.transparent);

    final compact = isCompactWebLayout(context);
    Widget activate(Widget child) {
      if (compact) {
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          onLongPressStart:
              (details) => widget.onContext(details.globalPosition),
          child: child,
        );
      }
      return Listener(
        behavior: HitTestBehavior.opaque,
        onPointerDown: (event) {
          final btn = event.buttons;
          if (btn & kTertiaryButton != 0) {
            widget.onMiddleClick();
          } else if (btn & kSecondaryMouseButton != 0) {
            widget.onContext(event.position);
          }
        },
        // Opening on the press would open the game before the opponent's
        // name inside the row could take the click.
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap:
              () =>
                  isNewTabModifierPressed()
                      ? widget.onMiddleClick()
                      : widget.onTap(),
          child: child,
        ),
      );
    }

    return ClickCursor(
      child: MouseRegion(
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: activate(
          MotionCard(
            borderRadius: 0,
            // Same 140 ms easeOutCubic as the MotionCard shadow around it.
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 140),
              curve: Curves.easeOutCubic,
              padding:
                  compact
                      ? const EdgeInsets.symmetric(horizontal: 12, vertical: 13)
                      : PageGrid.sides(context, top: 8, bottom: 8, phone: 20),
              decoration: BoxDecoration(
                color: bg,
                border: Border(
                  bottom: BorderSide(
                    color: context.chessColors.divider,
                    width: 0.5,
                  ),
                ),
              ),
              child: Row(
                children: [
                  SizedBox(
                    width: compact ? 28 : 42,
                    child: Text(
                      widget.roundLabel ?? '${widget.index + 1}.',
                      style: TextStyle(
                        color: context.chessColors.muted,
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                  _ResultBadge(
                    result: widget.result,
                    playerIsWhite: widget.playerIsWhite,
                  ),
                  const SizedBox(width: 10),
                  if (opponent.federation.trim().isNotEmpty) ...[
                    FederationFlag(
                      federation: opponent.federation,
                      height: 12,
                      width: 18,
                      borderRadius: BorderRadius.circular(2),
                    ),
                    const SizedBox(width: 8),
                  ] else if (!compact)
                    const SizedBox(width: 26),
                  if (opponent.title.isNotEmpty) ...[
                    Text(
                      opponent.title,
                      style: TextStyle(
                        color: context.chessColors.highlight,
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(width: 6),
                  ],
                  Expanded(
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.start,
                      mainAxisSize: MainAxisSize.max,
                      children: [
                        Flexible(
                          fit: compact ? FlexFit.tight : FlexFit.loose,
                          child: PlayerNameLink(
                            playerName:
                                opponent.displayName.isEmpty
                                    ? '—'
                                    : opponent.displayName,
                            onTap: widget.onOpenOpponent,
                            maxLines: compact ? 2 : 1,
                            fontSize: 13,
                            fontWeight:
                                widget.selected
                                    ? FontWeight.w700
                                    : FontWeight.w600,
                          ),
                        ),
                        const SizedBox(width: 8),
                        if (opponent.rating > 0)
                          Text(
                            '${opponent.rating}',
                            style: TextStyle(
                              color: context.chessColors.secondary,
                              fontSize: 12,
                              fontFeatures: [FontFeature.tabularFigures()],
                            ),
                          )
                        else
                          Text(
                            '—',
                            style: TextStyle(
                              color: context.chessColors.muted,
                              fontSize: 12,
                            ),
                          ),
                        if (widget.opponentRatingChange != null) ...[
                          const SizedBox(width: 6),
                          SizedBox(
                            width: compact ? 28 : null,
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                widget.opponentRatingChange! > 0
                                    ? '+${widget.opponentRatingChange!.toStringAsFixed(0)}'
                                    : widget.opponentRatingChange!
                                        .toStringAsFixed(0),
                                style: TextStyle(
                                  color:
                                      widget.opponentRatingChange! > 0
                                          ? context.chessColors.statusGreen
                                          : context.chessColors.error,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ],
                        if (widget.record != TournamentGameRecord.played) ...[
                          const SizedBox(width: 6),
                          PlainDesktopTooltip(
                            message: ScoreCardResultLabel.explanation(
                              widget.record == TournamentGameRecord.unplayed,
                            ),
                            child: ScoreCardResultLabel(
                              compact: compact,
                              nonPlayed:
                                  widget.record ==
                                  TournamentGameRecord.unplayed,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  if (compact)
                    Icon(
                      FIcons.chevronRight,
                      color: context.chessColors.secondary,
                      size: 16,
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ResultBadge extends StatelessWidget {
  const _ResultBadge({required this.result, required this.playerIsWhite});

  final String result;
  final bool playerIsWhite;

  @override
  Widget build(BuildContext context) {
    final fill = playerIsWhite ? Colors.white : Colors.black;
    final foreground = playerIsWhite ? Colors.black : Colors.white;
    final border =
        playerIsWhite
            ? context.chessColors.foreground.withValues(alpha: 0.18)
            : context.chessColors.foreground.withValues(alpha: 0.38);

    return Container(
      width: 24,
      height: 24,
      decoration: BoxDecoration(
        color: fill,
        shape: BoxShape.circle,
        border: Border.all(color: border, width: 1),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.22),
            blurRadius: 6,
            offset: const Offset(0, 1),
          ),
        ],
      ),
      alignment: Alignment.center,
      child: Text(
        result,
        textAlign: TextAlign.center,
        style: TextStyle(
          color: foreground,
          fontSize: 12,
          fontWeight: FontWeight.w900,
          height: 1,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
    );
  }
}
