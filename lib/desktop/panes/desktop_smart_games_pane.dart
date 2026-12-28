import 'dart:async';

import 'package:flutter/material.dart';
import 'package:forui/forui.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:skeletonizer/skeletonizer.dart';

import 'package:chessever/desktop/widgets/desktop_segmented_tabs.dart';
import 'package:chessever/desktop/shell/compact_web_layout.dart';
import 'package:chessever/desktop/widgets/page_scaffold.dart';
import 'package:chessever/desktop/widgets/desktop_scroll_controller.dart';
import 'package:chessever/desktop/auth/desktop_access_context.dart';
import 'package:chessever/desktop/auth/desktop_access_providers.dart';
import 'package:chessever/desktop/services/desktop_local_day_clock.dart';
import 'package:chessever/desktop/services/miniature_game_open.dart';
import 'package:chessever/desktop/services/miniatures_access.dart';
import 'package:chessever/desktop/state/desktop_tabs.dart';
import 'package:chessever/desktop/state/desktop_miniature_players.dart';
import 'package:chessever/desktop/state/desktop_smart_games.dart';
import 'package:chessever/desktop/state/smart_collection_access.dart';
import 'package:chessever/desktop/state/active_board_game.dart';
import 'package:chessever/desktop/utils/desktop_smart_game_sections.dart';
import 'package:chessever/desktop/utils/game_date_groups.dart';
import 'package:chessever/desktop/widgets/collapsed_header_bar.dart';
import 'package:chessever/desktop/widgets/collapsing_header.dart';
import 'package:chessever/desktop/widgets/desktop_game_section_heading.dart';
import 'package:chessever/desktop/widgets/desktop_game_card.dart';
import 'package:chessever/desktop/widgets/desktop_grouped_game_keyboard_focus.dart';
import 'package:chessever/desktop/widgets/desktop_game_keyboard_focus.dart'
    show DesktopGameKeyboardItem;
import 'package:chessever/desktop/widgets/desktop_search_field.dart';
import 'package:chessever/desktop/widgets/desktop_miniatures_filter_controls.dart';
import 'package:chessever/desktop/widgets/desktop_lock_reasons.dart';
import 'package:chessever/desktop/widgets/desktop_locked_content.dart';
import 'package:chessever/desktop/widgets/desktop_toolbar_pill_button.dart';
import 'package:chessever/desktop/widgets/desktop_tooltip.dart';
import 'package:chessever/desktop/widgets/miniatures/desktop_miniature_players_view.dart';
import 'package:chessever/desktop/widgets/miniatures/desktop_miniatures_about_view.dart';
import 'package:chessever/desktop/widgets/game_view_mode_toggle.dart';
import 'package:chessever/desktop/widgets/live_cards_scroll_pause.dart';
import 'package:chessever/desktop/widgets/spring_scroll_physics.dart';
import 'package:chessever/desktop/widgets/tournament_games_view.dart'
    show LiveDesktopGameCard, openTournamentGameTab;
import 'package:chessever/repository/gamebase/gamebase_repository.dart';
import 'package:chessever/repository/gamebase/miniatures/miniatures_order.dart';
import 'package:chessever/repository/supabase/game/game_stream_repository.dart';
import 'package:chessever/revenue_cat_service/subscribe_state.dart';
import 'package:chessever/screens/chessboard/provider/chess_board_screen_provider_new.dart';
import 'package:chessever/screens/chessboard/provider/game_pgn_stream_provider.dart';
import 'package:chessever/screens/premium_games/providers/premium_games_provider.dart';
import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever/screens/tour_detail/games_tour/providers/games_list_view_mode_provider.dart';
import 'package:chessever/screens/tour_detail/games_tour/providers/games_tour_provider.dart';
import 'package:chessever/screens/tour_detail/games_tour/widgets/game_card_wrapper/live_game_card_provider.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:chessever/desktop/widgets/live_indicator.dart';
import 'package:chessever/utils/event_title.dart';

class DesktopSmartGamesPane extends ConsumerStatefulWidget {
  const DesktopSmartGamesPane({super.key, required this.tabId});

  final String tabId;

  @override
  ConsumerState<DesktopSmartGamesPane> createState() =>
      _DesktopSmartGamesPaneState();
}

class _DesktopSmartGamesPaneState extends ConsumerState<DesktopSmartGamesPane> {
  static const Duration _miniatureSearchDebounceDuration = Duration(
    milliseconds: 350,
  );

  late final TextEditingController _searchController;
  final FocusNode _searchFocus = FocusNode(debugLabel: 'smart-games-search');
  Timer? _miniatureSearchDebounce;
  String _query = '';
  bool _didSyncInitialMiniatureSearch = false;

  @override
  void initState() {
    super.initState();
    _searchController = TextEditingController();
  }

  @override
  void dispose() {
    _miniatureSearchDebounce?.cancel();
    _searchController.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  void _syncMiniatureSearchController(String search) {
    if (_searchController.text != search) {
      _searchController.value = TextEditingValue(
        text: search,
        selection: TextSelection.collapsed(offset: search.length),
      );
    }
    _query = search;
  }

  void _onSearchChanged(PremiumGamesType type, String value) {
    if (type != PremiumGamesType.miniatures) {
      setState(() => _query = value);
      return;
    }

    final normalized = value.trim();
    setState(() => _query = normalized);
    _miniatureSearchDebounce?.cancel();
    _miniatureSearchDebounce = Timer(
      _miniatureSearchDebounceDuration,
      () => _applyMiniatureSearch(normalized),
    );
  }

  void _applyMiniatureSearch(String query) {
    if (!mounted) return;
    final current = ref.read(miniatureGamesFilterProvider);
    final currentSearch = current.search?.trim() ?? '';
    if (currentSearch == query) return;

    unawaited(
      ref
          .read(premiumGamesProvider(PremiumGamesType.miniatures).notifier)
          .applyMiniatureFilter(
            current.copyWith(
              search: query.isEmpty ? null : query,
              clearSearch: query.isEmpty,
            ),
          ),
    );
  }

  void _clearMiniatureSearch() {
    _miniatureSearchDebounce?.cancel();
    setState(() => _syncMiniatureSearchController(''));
    _applyMiniatureSearch('');
  }

  @override
  Widget build(BuildContext context) {
    final miniaturesSection = ref.watch(
      desktopMiniaturesSectionByTabIdProvider(widget.tabId),
    );
    ref.listen<MiniatureGamesFilter>(miniatureGamesFilterProvider, (
      previous,
      next,
    ) {
      final previousSearch = previous?.search?.trim() ?? '';
      final nextSearch = next.search?.trim() ?? '';
      if (previousSearch == nextSearch) return;
      _syncMiniatureSearchController(nextSearch);
    });

    final type =
        ref.watch(
          desktopSmartGamesTypeByTabIdProvider.select(
            (types) => types[widget.tabId],
          ),
        ) ??
        PremiumGamesType.live;
    final miniatureFilter = ref.watch(miniatureGamesFilterProvider);
    if (type == PremiumGamesType.miniatures) {
      if (!_didSyncInitialMiniatureSearch) {
        _didSyncInitialMiniatureSearch = true;
        _syncMiniatureSearchController(miniatureFilter.search?.trim() ?? '');
      }
    } else {
      _didSyncInitialMiniatureSearch = false;
    }
    final gamesAsync = ref.watch(premiumGamesProvider(type));
    final copy = _copyForType(type);
    final showGamesList =
        type != PremiumGamesType.miniatures ||
        miniaturesSection == DesktopMiniaturesSection.games;

    void refresh() {
      if (showGamesList) {
        ref.read(premiumGamesProvider(type).notifier).refresh();
        return;
      }
      unawaited(ref.read(desktopMiniaturePlayersProvider.notifier).refresh());
      ref.invalidate(desktopMiniaturePlayerRecordProvider);
      ref.invalidate(desktopMiniaturePlayerGamesProvider);
    }

    Widget phoneHeader() => Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: PageGrid.sides(context, top: 24, bottom: 14),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      copy.title,
                      style: TextStyle(
                        color: context.chessColors.foreground,
                        fontSize: 24,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      copy.subtitle,
                      style: TextStyle(
                        color: context.chessColors.subduedText(darkAlpha: 0.68),
                        fontSize: 13,
                      ),
                    ),
                  ],
                ),
              ),
              // Header controls act on what is on screen: the games list on
              // Games, the leaderboard on Players, nothing on About.
              if (showGamesList ||
                  miniaturesSection == DesktopMiniaturesSection.players)
                DesktopTooltip(
                  message: showGamesList ? 'Refresh' : 'Refresh players',
                  child: FButton.icon(
                    style: FButtonStyle.ghost(),
                    onPress: refresh,
                    child: const Icon(Icons.refresh_rounded),
                  ),
                ),
              if (showGamesList) ...[
                const SizedBox(width: 8),
                const GameViewModeToggle(),
              ],
            ],
          ),
        ),
        if (type == PremiumGamesType.miniatures)
          Padding(
            padding: PageGrid.sides(context, bottom: 14),
            child: Row(children: [_miniaturesSectionTabs(miniaturesSection)]),
          ),
        if (showGamesList)
          Padding(
            padding: PageGrid.sides(context, bottom: 14),
            child:
                type == PremiumGamesType.miniatures
                    ? Row(
                      children: [
                        Expanded(
                          child: DesktopSearchField(
                            controller: _searchController,
                            focusNode: _searchFocus,
                            hintText: 'Player, event, opening or ECO',
                            onChanged: (value) => _onSearchChanged(type, value),
                          ),
                        ),
                        const SizedBox(width: 12),
                        const DesktopMiniaturesFilterButton(),
                      ],
                    )
                    : Row(
                      children: [
                        Expanded(
                          child: DesktopSearchField(
                            controller: _searchController,
                            focusNode: _searchFocus,
                            hintText: 'Player, event, opening, ECO',
                            onChanged: (value) => _onSearchChanged(type, value),
                            onClear: () {
                              _searchController.clear();
                              _onSearchChanged(type, '');
                            },
                          ),
                        ),
                        const SizedBox(width: 12),
                        DesktopPremiumGamesFilterButton(type: type),
                      ],
                    ),
          ),
      ],
    );

    // The title, the Miniatures section switch and the search row fold into
    // a one-line bar (title, sections, view mode, search) while the games
    // list scrolls, as Home's Discovery grid folds into its toolbar.
    // Players puts two lists side by side (leaderboard, scorecard), neither
    // of which owns the page, so that section keeps its header.
    return Container(
      color: context.chessColors.background,
      child: CollapsingHeaderLayout(
        resetKey: (type, miniaturesSection),
        enabled:
            miniaturesSection != DesktopMiniaturesSection.players ||
            type != PremiumGamesType.miniatures,
        collapsedBar: CollapsedHeaderBar(
          title: copy.title,
          revealLabel: 'Show collection header',
          navigation:
              type == PremiumGamesType.miniatures
                  ? _miniaturesSectionTabs(miniaturesSection)
                  : null,
          trailing: [if (showGamesList) const GameViewModeToggle()],
          trailingMinWidth: 640,
          searchFocus: showGamesList ? _searchFocus : null,
        ),
        header:
            isCompactWebLayout(context)
                ? phoneHeader()
                : PageHeader(
                  inset: PageGrid.gutter,
                  title: copy.title,
                  subtitle: copy.subtitle,
                  controls: [
                    if (type == PremiumGamesType.miniatures)
                      _miniaturesSectionTabs(miniaturesSection),
                    if (showGamesList) ...[
                      Center(
                        widthFactor: 1,
                        child:
                            type == PremiumGamesType.miniatures
                                ? const DesktopMiniaturesFilterButton()
                                : DesktopPremiumGamesFilterButton(type: type),
                      ),
                      const GameViewModeToggle(
                        buttonSize: PageGrid.controlHeight,
                        segmented: true,
                      ),
                    ],
                    if (showGamesList ||
                        miniaturesSection == DesktopMiniaturesSection.players)
                      DesktopSegmentIconButton(
                        icon: Icons.refresh_rounded,
                        label: showGamesList ? 'Refresh' : 'Refresh players',
                        onPress: refresh,
                      ),
                  ],
                  search:
                      !showGamesList
                          ? null
                          : DesktopSearchField(
                            controller: _searchController,
                            focusNode: _searchFocus,
                            hintText: 'Player, event, opening or ECO',
                            onChanged: (value) => _onSearchChanged(type, value),
                            onClear: () {
                              _searchController.clear();
                              _onSearchChanged(type, '');
                            },
                          ),
                ),
        body:
            !showGamesList
                ? miniaturesSection == DesktopMiniaturesSection.players
                    ? const DesktopMiniaturePlayersView()
                    : const DesktopMiniaturesAboutView()
                : gamesAsync.when(
                  loading: () => const _SmartGamesLoadingSkeleton(),
                  error:
                      (error, stack) => _PaneMessage(
                        icon: Icons.error_outline_rounded,
                        title: 'Could not load games',
                        message: '$error',
                        error: true,
                      ),
                  data: (state) {
                    final visibleGames = visibleDesktopSmartGames(
                      type: type,
                      games: state.games,
                      query: _query,
                    );
                    if (state.games.isEmpty) {
                      final hasMiniatureSearch =
                          type == PremiumGamesType.miniatures &&
                          _query.trim().isNotEmpty;
                      final activeMiniatureFilter =
                          type == PremiumGamesType.miniatures
                              ? miniatureFilter
                              : MiniatureGamesFilter.defaultFilter;
                      final premiumFilter =
                          type == PremiumGamesType.miniatures
                              ? PremiumGamesFilter.defaultFilter
                              : ref.watch(premiumGamesFilterProvider(type));
                      final hasPremiumFilter =
                          type != PremiumGamesType.miniatures &&
                          premiumFilter.hasActiveFilters;
                      return _PaneMessage(
                        icon: Icons.grid_off_rounded,
                        title:
                            hasMiniatureSearch
                                ? 'No matching miniatures'
                                : activeMiniatureFilter.hasActiveFilters
                                ? 'No matching miniatures'
                                : hasPremiumFilter
                                ? 'No matching games'
                                : 'No games found',
                        message:
                            hasMiniatureSearch
                                ? 'No miniatures match "${_query.trim()}".'
                                : activeMiniatureFilter.hasActiveFilters
                                ? 'No miniatures match your filters.'
                                : hasPremiumFilter
                                ? 'No games match your filters.'
                                : copy.emptyMessage,
                        actionLabel:
                            hasMiniatureSearch
                                ? 'Clear search'
                                : activeMiniatureFilter.hasActiveFilters ||
                                    hasPremiumFilter
                                ? 'Reset filters'
                                : null,
                        onAction:
                            hasMiniatureSearch
                                ? _clearMiniatureSearch
                                : activeMiniatureFilter.hasActiveFilters
                                ? () {
                                  unawaited(
                                    ref
                                        .read(
                                          premiumGamesProvider(
                                            PremiumGamesType.miniatures,
                                          ).notifier,
                                        )
                                        .applyMiniatureFilter(
                                          MiniatureGamesFilter.defaultFilter
                                              .copyWith(
                                                sort:
                                                    activeMiniatureFilter.sort,
                                                order:
                                                    activeMiniatureFilter.order,
                                              ),
                                        ),
                                  );
                                }
                                : hasPremiumFilter
                                ? () {
                                  ref
                                      .read(premiumGamesProvider(type).notifier)
                                      .resetFilter();
                                }
                                : null,
                      );
                    }
                    if (visibleGames.isEmpty) {
                      return _PaneMessage(
                        icon: Icons.search_off_rounded,
                        title: 'No matching games',
                        message: 'No games match "${_query.trim()}".',
                      );
                    }
                    return _SmartGamesList(
                      tabId: widget.tabId,
                      type: type,
                      games: visibleGames,
                      routeTitle: copy.title,
                      hasMore: state.hasMore,
                      isLoading: state.isLoadingMore,
                      // A day-paginated collection only ever holds whole days, so
                      // its counts are final the moment a day lands.
                      showCounts:
                          type == PremiumGamesType.miniatures ||
                          isDayPaginatedSmartGamesType(type) ||
                          !state.hasMore,
                      onLoadMore: () {
                        ref
                            .read(premiumGamesProvider(type).notifier)
                            .loadMore();
                      },
                    );
                  },
                ),
      ),
    );
  }

  /// The Games / Players / About switch of Miniatures. Built once for the
  /// full header and again, as a fresh instance, for the folded bar.
  Widget _miniaturesSectionTabs(DesktopMiniaturesSection selected) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      for (final section in DesktopMiniaturesSection.values) ...[
        if (section != DesktopMiniaturesSection.values.first)
          const SizedBox(width: 6),
        _MiniaturesSectionTab(
          label: section.label,
          selected: selected == section,
          onPressed:
              () =>
                  ref
                      .read(
                        desktopMiniaturesSectionByTabIdProvider(
                          widget.tabId,
                        ).notifier,
                      )
                      .state = section,
        ),
      ],
    ],
  );
}

class _SmartGamesList extends ConsumerStatefulWidget {
  const _SmartGamesList({
    required this.tabId,
    required this.type,
    required this.games,
    required this.routeTitle,
    required this.hasMore,
    required this.isLoading,
    required this.onLoadMore,
    required this.showCounts,
  });

  final String tabId;
  final PremiumGamesType type;
  final List<GamesTourModel> games;
  final String routeTitle;
  final bool hasMore;
  final bool isLoading;
  final VoidCallback onLoadMore;
  final bool showCounts;

  @override
  ConsumerState<_SmartGamesList> createState() => _SmartGamesListState();
}

class _SmartGamesListState extends ConsumerState<_SmartGamesList>
    with LiveCardsScrollPause<_SmartGamesList> {
  static const _sectionGap = 8.0;
  final ScrollController _scrollController = DesktopScrollController();
  bool _viewportFillCheckQueued = false;
  // Guards the viewport auto-fill loop: pages that arrive fully filtered out
  // would otherwise keep `hasMore` true forever with nothing new to render.
  int _viewportFillLoads = 0;
  int _viewportFillGameCount = -1;
  // Follow the number of columns resolved by the current card layout.
  int _keyboardColumns = 1;

  @override
  late final String liveCardsPauseReason =
      'desktop_smart_games_scroll_${widget.routeTitle}';

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_maybeLoadMore);
  }

  @override
  void dispose() {
    _scrollController
      ..removeListener(_maybeLoadMore)
      ..dispose();
    super.dispose();
  }

  void _maybeLoadMore() {
    if (!_scrollController.hasClients) {
      return;
    }
    markLiveCardsScrolling();
    if (!widget.hasMore || widget.isLoading) {
      return;
    }
    final position = _scrollController.position;
    if (position.pixels >=
        position.maxScrollExtent - kSmartGamesLoadMoreThreshold) {
      widget.onLoadMore();
    }
  }

  /// Keeps pulling pages until the feed is actually scrollable.
  ///
  /// Smart collections filter hard on the client (GM keeps only games whose
  /// *average* rating clears 2500, Live keeps only games with running clocks),
  /// so a 30-row page routinely renders as a single day that does not overflow
  /// the viewport. Without this the scroll listener never fires and the feed
  /// stops at "Today" forever.
  void _scheduleViewportFillCheck() {
    if (_viewportFillCheckQueued) return;
    if (!widget.hasMore || widget.isLoading) return;
    _viewportFillCheckQueued = true;

    WidgetsBinding.instance.addPostFrameCallback((_) {
      _viewportFillCheckQueued = false;
      if (!mounted) return;
      if (!_scrollController.hasClients) return;

      final position = _scrollController.position;
      if (!position.hasContentDimensions) return;

      // Any change in what is rendered means the last request made progress,
      // so the no-progress budget starts over.
      if (widget.games.length != _viewportFillGameCount) {
        _viewportFillGameCount = widget.games.length;
        _viewportFillLoads = 0;
      }

      if (!shouldAutoFillSmartGamesViewport(
        hasMore: widget.hasMore,
        isLoading: widget.isLoading,
        remainingScrollExtent: position.maxScrollExtent - position.pixels,
        autoFillLoads: _viewportFillLoads,
      )) {
        return;
      }

      _viewportFillLoads += 1;
      widget.onLoadMore();
    });
  }

  List<DesktopSmartGameSection> _buildMiniatureSections(
    List<GamesTourModel> games,
    MiniatureGamesFilter filter,
  ) {
    // UTC calendar day of each game, labelled against the LOCAL today, the
    // same frame the today-only rule uses, so a Today section is openable.
    final groups = buildMiniatureDayGroups(games);

    return [
      for (final group in groups)
        DesktopSmartGameSection(
          key: 'miniatures-${group.key}',
          title: group.label,
          dateLabel: filter.window.label,
          games: group.games,
          liveCount: 0,
          eventAverageRating: _peakMiniatureRating(group.games),
          latestActivity: _latestMiniatureActivity(group.games),
          sortDay: _miniatureSortDay(group.key),
        ),
    ];
  }

  int _peakMiniatureRating(List<GamesTourModel> games) {
    var peakRating = 0;
    for (final game in games) {
      final rating = game.avgElo ?? desktopGameAverageRating(game);
      if (rating > peakRating) peakRating = rating;
    }
    return peakRating;
  }

  DateTime _latestMiniatureActivity(List<GamesTourModel> games) {
    var latestActivity = DateTime(0);
    for (final game in games) {
      final activity = game.lastMoveTime ?? game.gameDay ?? DateTime(0);
      if (activity.isAfter(latestActivity)) latestActivity = activity;
    }
    return latestActivity;
  }

  DateTime _miniatureSortDay(String dateKey) {
    if (dateKey == '0000-00-00') return DateTime(0);
    return DateTime.tryParse(dateKey) ?? DateTime(0);
  }

  @override
  Widget build(BuildContext context) {
    final layout = ref.watch(gamesListViewModeProvider).desktopLayout;
    final streamingEnabled = ref.watch(
      desktopTabsProvider.select((state) => state.activeId == widget.tabId),
    );
    final isMiniatures = widget.type == PremiumGamesType.miniatures;
    // Miniatures are free only when dated today: redraw locks at local
    // midnight, on resume and when the membership changes.
    final subscription = isMiniatures ? ref.watch(subscriptionProvider) : null;
    final entitlement =
        isMiniatures ? ref.watch(desktopEntitlementProvider) : null;
    if (isMiniatures) ref.watch(desktopLocalDayProvider);
    bool lockedAtRest(GamesTourModel game) =>
        subscription != null &&
        entitlement != null &&
        miniatureGameIsLockedAtRest(
          game,
          subscription: subscription,
          entitlement: entitlement,
        );
    final sections =
        isMiniatures
            ? _buildMiniatureSections(
              widget.games,
              ref.watch(miniatureGamesFilterProvider),
            )
            : buildDesktopSmartGameSections(widget.games, type: widget.type);
    final groupedGames = <GamesTourModel>[
      for (final section in sections) ...section.games,
    ];
    _scheduleViewportFillCheck();

    if (sections.isEmpty) {
      return const _PaneMessage(
        icon: Icons.grid_off_rounded,
        title: 'No games found',
        message: 'No current games match this smart collection.',
      );
    }

    final isTable = layout == DesktopCardLayout.list;
    final byEvent = !isMiniatures && widget.type != PremiumGamesType.gm;
    return DesktopGroupedGameKeyboardFocus(
      scopeId: 'smart-games-${widget.type.name}',
      groups: [
        for (final section in sections)
          DesktopGameKeyboardGroup(id: section.key, games: section.games),
      ],
      selectableHeaders: false,
      scrollController: _scrollController,
      resolveColumnCount: (_) => isTable ? 1 : _keyboardColumns,
      gameRectFromHeader:
          isTable
              ? (header, index) => Rect.fromLTWH(
                0,
                header.height +
                    _sectionGap +
                    _SmartGamesTableHeader.height +
                    index * _SmartGamesTableRow.height,
                header.width,
                _SmartGamesTableRow.height,
              )
              : null,
      onActivateGame:
          (game) => _openSmartGame(
            context,
            ref,
            game,
            widget.type,
            widget.routeTitle,
            groupedGames,
          ),
      builder: (context, selection, _, selectGame, keyForGroup, keyForGame) {
        return CustomScrollView(
          controller: _scrollController,
          physics: const DesktopScrollPhysics(),
          slivers: [
            for (final (index, section) in sections.indexed) ...[
              SliverPadding(
                padding: PageGrid.sides(
                  context,
                  top: index == 0 ? 4 : 16,
                  bottom: _sectionGap,
                ),
                sliver: SliverToBoxAdapter(
                  child: DesktopGameSectionHeading(
                    key: keyForGroup(section.key),
                    label: section.title,
                    gameCount: widget.showCounts ? section.gameCount : null,
                    liveCount: byEvent ? section.liveCount : 0,
                    details: [
                      if (byEvent) ...[
                        section.dateLabel,
                        if (section.timeControlLabel case final control?)
                          control,
                        if (section.eventAverageRating > 0)
                          'Avg ${section.eventAverageRating}',
                      ],
                    ],
                  ),
                ),
              ),
              if (isTable)
                SliverPadding(
                  padding: PageGrid.sides(context),
                  sliver: _SmartGamesTable(
                    type: widget.type,
                    lockedAtRest: lockedAtRest,
                    games: section.games,
                    routeTitle: widget.routeTitle,
                    routeGames: groupedGames,
                    streamingEnabled: streamingEnabled,
                    selectedGameId:
                        selection?.groupId == section.key
                            ? selection?.gameId
                            : null,
                    onSelectGame: (gameId) => selectGame(section.key, gameId),
                    keyForGame: (gameId) => keyForGame(section.key, gameId),
                  ),
                )
              else
                DesktopGameCardsSliverFlow(
                  padding: PageGrid.sides(context),
                  layout: layout,
                  onColumnsResolved: (c) => _keyboardColumns = c,
                  itemCount: section.games.length,
                  itemBuilder: (context, i) {
                    final game = section.games[i];
                    return DesktopGroupedGameKeyboardItem(
                      itemKey: keyForGame(section.key, game.gameId),
                      groupId: section.key,
                      gameId: game.gameId,
                      onSelect: selectGame,
                      child: LiveDesktopGameCard(
                        lockedReason:
                            lockedAtRest(game) ? kMiniatureLockedReason : null,
                        game: game,
                        accessContext: smartGamesAccessContextFor(
                          widget.type,
                          game,
                        ),
                        onTap:
                            isMiniatures
                                ? () => _openSmartGame(
                                  context,
                                  ref,
                                  game,
                                  widget.type,
                                  widget.routeTitle,
                                  groupedGames,
                                )
                                : null,
                        // Its Open entries would bypass the Miniatures gate.
                        enableContextMenu: !isMiniatures,
                        tournamentTitle: _smartGameTournamentTitle(
                          game,
                          widget.routeTitle,
                        ),
                        routeTitle: widget.routeTitle,
                        routeGames: groupedGames,
                        routeGamesContinuation: smartGamesBoardContinuationFor(
                          widget.type,
                        ),
                        layout: layout,
                        selected:
                            selection?.groupId == section.key &&
                            selection?.gameId == game.gameId,
                        viewSource: ChessboardView.tour,
                        streamingEnabled: streamingEnabled,
                        allowStockfishFallback: true,
                      ),
                    );
                  },
                ),
            ],
            if (widget.isLoading)
              const SliverToBoxAdapter(child: _InlineLoader()),
            const SliverToBoxAdapter(child: SizedBox(height: 24)),
          ],
        );
      },
    );
  }
}

Future<void> _openSmartGame(
  BuildContext context,
  WidgetRef ref,
  GamesTourModel game,
  PremiumGamesType type,
  String routeTitle,
  List<GamesTourModel> routeGames,
) async {
  if (type == PremiumGamesType.miniatures) {
    await openMiniatureGame(
      context,
      ref,
      game,
      routeTitle: routeTitle,
      routeGames: routeGames,
    );
    return;
  }
  await openTournamentGameTab(
    ref,
    game,
    gameEventTitle(game) ?? routeTitle,
    routeTitle: routeTitle,
    routeGames: routeGames,
    routeGamesContinuation: smartGamesBoardContinuationFor(type),
    viewSource: ChessboardView.tour,
    accessContext: smartGamesAccessContextFor(type, game),
  );
}

/// Provenance of a game opened from a fixed collection. Its card carries it
/// through tap, keyboard, context menu, Cmd/Ctrl-click, middle-click and drag,
/// and every board it opens keeps it.
///
/// Miniatures are judged by each game's own date. Live, GM and Classical are
/// smart collections: opening content through them is Premium, as it is
/// through the phone's smart events, while the same game stays free through
/// its own broadcast. Favorites stay free; Countrymen keep their paid origin.
@visibleForTesting
DesktopAccessContext smartGamesAccessContextFor(
  PremiumGamesType type,
  GamesTourModel game,
) => switch (type) {
  PremiumGamesType.miniatures => miniatureGameAccessContext(
    game,
    DesktopAction.openContent,
  ),
  PremiumGamesType.live || PremiumGamesType.gm || PremiumGamesType.classical =>
    smartCollectionAccessContext(SmartCollectionContentAction.openGame),
  PremiumGamesType.favorites => desktopFavoritesFeedAccessContext,
  PremiumGamesType.countrymen => const DesktopAccessContext(
    feature: DesktopFeature.countrymen,
    action: DesktopAction.openContent,
    origin: DesktopDiscoveryOrigin.countrymen,
  ),
};

@visibleForTesting
BoardTabGamesContinuation? smartGamesBoardContinuationFor(
  PremiumGamesType type,
) =>
    type == PremiumGamesType.gm
        ? const BoardTabGamesContinuation.smartGames(PremiumGamesType.gm)
        : null;

String _smartGameTournamentTitle(GamesTourModel game, String fallback) {
  for (final value in [
    game.eventName,
    game.tourName,
    game.tourSlug,
    game.roundSlug,
    fallback,
  ]) {
    final title = readableEventTitle(value);
    if (title != null) return title;
  }
  return fallback;
}

List<GamesTourModel> filterDesktopSmartGames(
  List<GamesTourModel> games,
  String query,
) {
  final normalized = query.trim().toLowerCase();
  if (normalized.isEmpty) return games;

  return games.where((game) {
    final haystack =
        <String?>[
          game.whitePlayer.name,
          game.whitePlayer.title,
          game.whitePlayer.federation,
          game.blackPlayer.name,
          game.blackPlayer.title,
          game.blackPlayer.federation,
          game.eventName,
          game.tourName,
          game.tourSlug,
          game.roundSlug,
          game.eco,
          game.openingName,
          game.timeControl,
        ].whereType<String>().join(' ').toLowerCase();
    return haystack.contains(normalized);
  }).toList();
}

@visibleForTesting
List<GamesTourModel> visibleDesktopSmartGames({
  required PremiumGamesType type,
  required List<GamesTourModel> games,
  required String query,
}) {
  if (type == PremiumGamesType.miniatures) return games;
  return filterDesktopSmartGames(games, query);
}

/// Distance from the bottom of the feed that requests the next page.
const double kSmartGamesLoadMoreThreshold = 420;

/// Upper bound on back-to-back auto-fill pages that add no new games, so a
/// collection whose remaining rows all fail the client filter cannot spin.
const int kSmartGamesMaxViewportFillLoads = 24;

@visibleForTesting
bool shouldAutoFillSmartGamesViewport({
  required bool hasMore,
  required bool isLoading,
  required double remainingScrollExtent,
  required int autoFillLoads,
  int maxAutoFillLoads = kSmartGamesMaxViewportFillLoads,
}) {
  return hasMore &&
      !isLoading &&
      remainingScrollExtent <= kSmartGamesLoadMoreThreshold &&
      autoFillLoads < maxAutoFillLoads;
}

class _SmartGamesTable extends ConsumerWidget {
  const _SmartGamesTable({
    required this.type,
    required this.lockedAtRest,
    required this.games,
    required this.routeTitle,
    required this.routeGames,
    required this.streamingEnabled,
    required this.selectedGameId,
    required this.onSelectGame,
    required this.keyForGame,
  });

  final PremiumGamesType type;
  final bool Function(GamesTourModel game) lockedAtRest;
  final List<GamesTourModel> games;
  final String routeTitle;
  final List<GamesTourModel> routeGames;
  final bool streamingEnabled;
  final String? selectedGameId;
  final ValueChanged<String> onSelectGame;
  final Key Function(String gameId) keyForGame;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final updatesById = <String, LiveGameUpdate>{};
    if (streamingEnabled && ref.watch(shouldStreamProvider)) {
      final batchKeys =
          liveBatchKeysForGames(
            games: games,
            scopePrefix:
                'desktop-smart-table:${routeTitle.hashCode}:${games.length}',
          ).values.toSet();
      for (final batchKey in batchKeys) {
        final updates = ref.watch(
          gameUpdatesBatchStreamProvider(
            batchKey,
          ).select((async) => async.valueOrNull),
        );
        if (updates != null) {
          updatesById.addAll(updates);
        }
      }
    }

    final effectiveGames =
        updatesById.isEmpty
            ? games
            : [
              for (final game in games)
                _mergeSmartTableLiveGame(game, updatesById[game.gameId]),
            ];
    final effectiveRouteGames =
        updatesById.isEmpty
            ? routeGames
            : [
              for (final game in routeGames)
                _mergeSmartTableLiveGame(game, updatesById[game.gameId]),
            ];

    return DecoratedSliver(
      decoration: BoxDecoration(
        color: context.chessColors.panel,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: context.chessColors.divider),
      ),
      // Keep the column headings and rows in one paint order. Separate
      // slivers can paint the divider over a selected row at fractional DPR.
      sliver: SliverVariedExtentList(
        itemExtentBuilder:
            (index, _) =>
                index == 0
                    ? _SmartGamesTableHeader.height
                    : _SmartGamesTableRow.height,
        delegate: _SmartTableChildren(effectiveGames.length, (_, i) {
          final game = effectiveGames[i];
          return DesktopGameKeyboardItem(
            itemKey: keyForGame(game.gameId),
            gameId: game.gameId,
            onSelect: onSelectGame,
            child: _SmartGamesTableRow(
              game: game,
              selected: selectedGameId == game.gameId,
              locked: lockedAtRest(game),
              showDivider: i < effectiveGames.length - 1,
              onSelect: () => onSelectGame(game.gameId),
              onOpen:
                  () => _openSmartGame(
                    context,
                    ref,
                    game,
                    type,
                    routeTitle,
                    effectiveRouteGames,
                  ),
            ),
          );
        }),
      ),
    );
  }
}

// The shorter header skews Flutter's average while rows are offscreen.
// Report the exact extent so the scrollbar and keyboard jumps stay stable.
class _SmartTableChildren extends SliverChildBuilderDelegate {
  _SmartTableChildren(this.rowCount, IndexedWidgetBuilder row)
    : super(
        (context, index) =>
            index == 0
                ? const _SmartGamesTableHeader()
                : row(context, index - 1),
        childCount: rowCount + 1,
        addSemanticIndexes: false,
        addRepaintBoundaries: false,
      );
  final int rowCount;

  @override
  double estimateMaxScrollOffset(
    int firstIndex,
    int lastIndex,
    double leadingScrollOffset,
    double trailingScrollOffset,
  ) => _SmartGamesTableHeader.height + rowCount * _SmartGamesTableRow.height;
}

GamesTourModel _mergeSmartTableLiveGame(
  GamesTourModel game,
  LiveGameUpdate? update,
) {
  if (update == null) return game;
  return mergeLiveGameUpdateWithBase(baseGame: game, update: update);
}

class _SmartGamesTableHeader extends StatelessWidget {
  static const height = 30.0;

  const _SmartGamesTableHeader();

  @override
  Widget build(BuildContext context) {
    return Container(
      height: height,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: context.chessColors.divider)),
      ),
      child: const Row(
        children: [
          SizedBox(width: 68, child: _HeaderText('STATUS')),
          Expanded(flex: 4, child: _HeaderText('WHITE')),
          SizedBox(width: 56, child: Center(child: _HeaderText('RESULT'))),
          Expanded(flex: 4, child: _HeaderText('BLACK')),
          SizedBox(
            width: 64,
            child: Align(
              alignment: Alignment.centerRight,
              child: _HeaderText('AVG'),
            ),
          ),
          SizedBox(width: 14),
          Expanded(flex: 3, child: _HeaderText('EVENT')),
        ],
      ),
    );
  }
}

class _HeaderText extends StatelessWidget {
  const _HeaderText(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        color: context.chessColors.secondary,
        fontSize: 10,
        fontWeight: FontWeight.w800,
        letterSpacing: 0.5,
      ),
    );
  }
}

class _SmartGamesTableRow extends StatefulWidget {
  static const height = 38.0;

  const _SmartGamesTableRow({
    required this.game,
    required this.selected,
    required this.showDivider,
    required this.onSelect,
    required this.onOpen,
    this.locked = false,
  });

  final GamesTourModel game;
  final bool selected;
  final bool locked;
  final bool showDivider;
  final VoidCallback onSelect;
  final VoidCallback onOpen;

  @override
  State<_SmartGamesTableRow> createState() => _SmartGamesTableRowState();
}

class _SmartGamesTableRowState extends State<_SmartGamesTableRow> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final game = widget.game;
    final live = game.effectiveGameStatus == GameStatus.ongoing;
    final statusColor = context.chessColors.secondary;
    return MouseRegion(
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
        onTap: widget.onSelect,
        onDoubleTap: widget.onOpen,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 120),
          curve: Curves.easeOutCubic,
          height: _SmartGamesTableRow.height,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            color:
                widget.selected
                    ? context.chessColors.accent.withValues(alpha: 0.12)
                    : (_hovered
                        ? context.chessColors.hover.withValues(alpha: 0.55)
                        : null),
            border:
                widget.showDivider
                    ? Border(
                      bottom: BorderSide(
                        color: context.chessColors.divider.withValues(
                          alpha: 0.75,
                        ),
                      ),
                    )
                    : null,
          ),
          child: Row(
            children: [
              // The status column stays outside the greyscale, so the lock
              // renders at full strength as it does in every locked table.
              SizedBox(
                width: 68,
                child:
                    widget.locked
                        ? const Align(
                          alignment: Alignment.centerLeft,
                          child: DesktopLockGlyph(
                            reason: kMiniatureLockedReason,
                          ),
                        )
                        : live
                        ? const Align(
                          alignment: Alignment.centerLeft,
                          child: LiveIndicator.label(fontSize: 10),
                        )
                        : Row(
                          children: [
                            Container(
                              width: 6,
                              height: 6,
                              decoration: BoxDecoration(
                                color: statusColor,
                                shape: BoxShape.circle,
                              ),
                            ),
                            const SizedBox(width: 6),
                            Text(
                              'DONE',
                              style: TextStyle(
                                color: statusColor,
                                fontSize: 10,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ],
                        ),
              ),
              Expanded(
                child: DesktopDesaturated(
                  enabled: widget.locked,
                  child: Row(
                    children: [
                      Expanded(
                        flex: 4,
                        child: _PlayerCell(
                          player: game.whitePlayer,
                          muted: widget.locked,
                        ),
                      ),
                      SizedBox(
                        width: 56,
                        child: Center(child: _ResultCell(game: game)),
                      ),
                      Expanded(
                        flex: 4,
                        child: _PlayerCell(
                          player: game.blackPlayer,
                          muted: widget.locked,
                        ),
                      ),
                      SizedBox(
                        width: 64,
                        child: Text(
                          desktopGameAverageRating(game).toString(),
                          textAlign: TextAlign.right,
                          style: TextStyle(
                            color: context.chessColors.secondary,
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            fontFeatures: [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        flex: 3,
                        child: Text(
                          _smartGameEventLabel(game),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: context.chessColors.secondary,
                            fontSize: 12,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PlayerCell extends StatelessWidget {
  const _PlayerCell({required this.player, this.muted = false});
  final PlayerCard player;

  /// On a locked row the title takes the neutral tone: a greyscaled primary
  /// falls below readable contrast.
  final bool muted;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        if (player.title.isNotEmpty) ...[
          Text(
            player.title,
            style: TextStyle(
              color:
                  muted
                      ? context.chessColors.secondary
                      : context.chessColors.accent,
              fontSize: 11,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(width: 6),
        ],
        Expanded(
          child: Text(
            player.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: context.chessColors.foreground,
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        if (player.rating > 0) ...[
          const SizedBox(width: 8),
          Text(
            player.rating.toString(),
            style: TextStyle(
              color: context.chessColors.secondary,
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ],
    );
  }
}

String _smartGameEventLabel(GamesTourModel game) {
  for (final value in [
    game.eventName,
    game.tourName,
    game.tourSlug,
    game.openingName,
  ]) {
    final title = readableEventTitle(value);
    if (title != null) return title;
  }
  return '—';
}

class _ResultCell extends StatelessWidget {
  const _ResultCell({required this.game});
  final GamesTourModel game;

  @override
  Widget build(BuildContext context) {
    final status = game.effectiveGameStatus;
    final label = switch (status) {
      GameStatus.whiteWins => '1-0',
      GameStatus.blackWins => '0-1',
      GameStatus.draw => '½-½',
      _ => '*',
    };
    return Text(
      label,
      style: TextStyle(
        color: context.chessColors.foreground,
        fontSize: 12,
        fontWeight: FontWeight.w800,
        fontFeatures: [FontFeature.tabularFigures()],
      ),
    );
  }
}

class _PaneMessage extends StatelessWidget {
  const _PaneMessage({
    required this.icon,
    required this.title,
    required this.message,
    this.error = false,
    this.actionLabel,
    this.onAction,
  });

  final IconData icon;
  final String title;
  final String message;
  final bool error;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final color = error ? Colors.redAccent : context.chessColors.accent;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 36, color: color.withValues(alpha: 0.85)),
            const SizedBox(height: 12),
            Text(
              title,
              style: TextStyle(
                color: context.chessColors.foreground,
                fontSize: 18,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              message,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: context.chessColors.subduedText(darkAlpha: 0.64),
                fontSize: 13,
              ),
            ),
            if (actionLabel != null && onAction != null) ...[
              const SizedBox(height: 16),
              FTheme(
                data: context.chessColors.forui,
                child: FButton(
                  style: FButtonStyle.outline(),
                  onPress: onAction,
                  child: Text(actionLabel!),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _SmartGamesLoadingSkeleton extends StatelessWidget {
  const _SmartGamesLoadingSkeleton();

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = DesktopGameCardsFlow.columnCountForWidth(
          DesktopCardLayout.grid,
          constraints.maxWidth - 48,
        );

        return Skeletonizer(
          ignorePointers: true,
          effect: ShimmerEffect(
            baseColor: kBlackColor,
            highlightColor: context.chessColors.raised,
          ),
          child: DesktopScrollHost(
            child: CustomScrollView(
              physics: const DesktopScrollPhysics(),
              slivers: [
                SliverPadding(
                  padding: PageGrid.sides(context, top: 4, bottom: 8),
                  sliver: SliverToBoxAdapter(
                    child: _SmartSkeletonSectionHeader(),
                  ),
                ),
                SliverPadding(
                  padding: PageGrid.sides(context),
                  sliver: SliverGrid(
                    gridDelegate: DesktopBoardCardGridDelegate(
                      crossAxisCount: columns,
                    ),
                    delegate: SliverChildBuilderDelegate(
                      (context, index) => const _SmartSkeletonGameCard(),
                      childCount: columns * 2,
                    ),
                  ),
                ),
                SliverPadding(
                  padding: PageGrid.sides(context, top: 16, bottom: 8),
                  sliver: SliverToBoxAdapter(
                    child: _SmartSkeletonSectionHeader(),
                  ),
                ),
                SliverPadding(
                  padding: PageGrid.sides(context),
                  sliver: SliverGrid(
                    gridDelegate: DesktopBoardCardGridDelegate(
                      crossAxisCount: columns,
                    ),
                    delegate: SliverChildBuilderDelegate(
                      (context, index) => const _SmartSkeletonGameCard(),
                      childCount: columns,
                    ),
                  ),
                ),
                const SliverToBoxAdapter(child: SizedBox(height: 24)),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _SmartSkeletonSectionHeader extends StatelessWidget {
  const _SmartSkeletonSectionHeader();

  @override
  Widget build(BuildContext context) {
    return const Padding(
      padding: EdgeInsets.symmetric(vertical: 3),
      child: Wrap(
        spacing: 10,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Bone(width: 88, height: 14, uniRadius: 4),
          Bone(width: 56, height: 11, uniRadius: 4),
        ],
      ),
    );
  }
}

class _SmartSkeletonGameCard extends StatelessWidget {
  const _SmartSkeletonGameCard({this.compact = false});

  final bool compact;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: context.chessColors.panel,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: context.chessColors.divider),
      ),
      child: Padding(
        padding: EdgeInsets.all(compact ? 10 : 12),
        child: Column(
          children: [
            const Row(
              children: [
                Bone.circle(size: 8),
                SizedBox(width: 8),
                Expanded(child: Bone(height: 13, uniRadius: 4)),
                SizedBox(width: 8),
                Bone(width: 38, height: 14, uniRadius: 4),
              ],
            ),
            SizedBox(height: compact ? 10 : 12),
            Expanded(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: const Bone(
                  width: double.infinity,
                  height: double.infinity,
                ),
              ),
            ),
            SizedBox(height: compact ? 10 : 12),
            const Row(
              children: [
                Bone.circle(size: 8),
                SizedBox(width: 8),
                Expanded(child: Bone(height: 13, uniRadius: 4)),
                SizedBox(width: 8),
                Bone(width: 48, height: 18, uniRadius: 4),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _InlineLoader extends StatelessWidget {
  const _InlineLoader();

  @override
  Widget build(BuildContext context) {
    return Skeletonizer(
      ignorePointers: true,
      effect: ShimmerEffect(
        baseColor: kBlackColor,
        highlightColor: context.chessColors.raised,
      ),
      child: Padding(
        padding: PageGrid.sides(context, top: 14, bottom: 20),
        child: SizedBox(
          height: 88,
          child: Row(
            children: const [
              Expanded(child: _SmartSkeletonGameCard(compact: true)),
              SizedBox(width: 8),
              Expanded(child: _SmartSkeletonGameCard(compact: true)),
              SizedBox(width: 8),
              Expanded(child: _SmartSkeletonGameCard(compact: true)),
            ],
          ),
        ),
      ),
    );
  }
}

({String title, String subtitle, String emptyMessage}) _copyForType(
  PremiumGamesType type,
) {
  return switch (type) {
    PremiumGamesType.live => (
      title: 'Live',
      subtitle: 'All games that are currently in progress.',
      emptyMessage: 'No live games are available right now.',
    ),
    PremiumGamesType.gm => (
      title: 'GM',
      subtitle: 'Games with an average player rating of 2500 or higher.',
      emptyMessage: 'No 2500+ average-rating games were found.',
    ),
    PremiumGamesType.classical => (
      title: 'Classical',
      subtitle: 'Classical and standard time-control games.',
      emptyMessage: 'No classical games were found.',
    ),
    PremiumGamesType.miniatures => (
      title: 'Miniatures',
      subtitle: 'Decisive Gamebase wins that ended by move 25.',
      emptyMessage: 'No miniature games were found.',
    ),
    PremiumGamesType.favorites => (
      title: 'Favorites',
      subtitle: 'Games featuring your favorite players.',
      emptyMessage: 'No favorite-player games were found.',
    ),
    PremiumGamesType.countrymen => (
      title: 'Countrymen',
      subtitle: 'Games featuring players from your federation.',
      emptyMessage: 'No countrymen games were found.',
    ),
  };
}

class _MiniaturesSectionTab extends StatelessWidget {
  const _MiniaturesSectionTab({
    required this.label,
    required this.selected,
    required this.onPressed,
  });

  final String label;
  final bool selected;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      selected: selected,
      child: DesktopToolbarPillButton(
        label: label,
        icon: switch (label) {
          'Players' => Icons.people_alt_outlined,
          'About' => Icons.info_outline_rounded,
          _ => Icons.grid_view_rounded,
        },
        tone:
            selected
                ? DesktopToolbarPillTone.primary
                : DesktopToolbarPillTone.neutral,
        onPress: selected ? () {} : onPressed,
      ),
    );
  }
}
