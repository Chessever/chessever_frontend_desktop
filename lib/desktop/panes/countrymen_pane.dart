import 'package:chessever/desktop/widgets/page_scaffold.dart';
import 'package:chessever/desktop/auth/web_account.dart';

import 'dart:async';

import 'package:chessever/desktop/widgets/desktop_scroll_controller.dart';
import 'package:chessever/desktop/services/desktop_player_favorite_actions.dart';

import 'package:cue/cue.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:chessever/desktop/state/game_list_live_first.dart';
import 'package:chessever/desktop/widgets/desktop_quick_list_toggles.dart';
import 'package:chessever/widgets/game_filter/game_filter_model.dart';
import 'package:motor/motor.dart';

import 'package:chessever/providers/country_dropdown_provider.dart';
import 'package:chessever/desktop/utils/game_date_groups.dart';
import 'package:chessever/desktop/widgets/desktop_game_section_heading.dart';
import 'package:chessever/desktop/widgets/desktop_event_context_menu.dart';
import 'package:chessever/desktop/widgets/desktop_game_filter_dialog.dart';
import 'package:chessever/desktop/widgets/cursor_mode.dart';
import 'package:chessever/desktop/widgets/desktop_game_card.dart';
import 'package:chessever/desktop/widgets/desktop_player_card.dart';
import 'package:chessever/desktop/widgets/desktop_grouped_game_keyboard_focus.dart';
import 'package:chessever/desktop/widgets/desktop_friendly_state.dart';
import 'package:chessever/desktop/widgets/desktop_header_action_button.dart';
import 'package:chessever/desktop/shell/compact_web_layout.dart';
import 'package:chessever/desktop/widgets/desktop_hero_action_button.dart';
import 'package:chessever/desktop/widgets/desktop_segmented_tabs.dart';
import 'package:chessever/desktop/widgets/desktop_country_picker.dart';
import 'package:chessever/desktop/widgets/desktop_search_field.dart';
import 'package:chessever/desktop/widgets/collapsed_header_bar.dart';
import 'package:chessever/desktop/widgets/collapsing_header.dart';
import 'package:chessever/desktop/widgets/game_view_mode_toggle.dart';
import 'package:chessever/desktop/widgets/list_keyboard_scroll.dart';
import 'package:chessever/desktop/widgets/live_cards_scroll_pause.dart';
import 'package:chessever/desktop/widgets/motion_card.dart';
import 'package:chessever/desktop/widgets/spring_scroll_physics.dart';
import 'package:chessever/desktop/widgets/spring_tokens.dart';
import 'package:chessever/desktop/widgets/tournament_games_view.dart'
    show LiveDesktopGameCard, openTournamentGameTab;
import 'package:chessever/desktop/state/active_board_game.dart';
import 'package:chessever/desktop/state/active_tournament.dart';
import 'package:chessever/desktop/state/desktop_tabs.dart';
import 'package:chessever/providers/event_favorite_players_provider.dart';
import 'package:chessever/providers/favorite_events_provider.dart';

import 'package:chessever/screens/chessboard/provider/chess_board_screen_provider_new.dart';
import 'package:chessever/screens/countrymen/provider/countrymen_combined_games_provider.dart';
import 'package:chessever/screens/countrymen/provider/countrymen_mode_provider.dart';
import 'package:chessever/screens/countrymen/tabs/countrymen_events_tab.dart';
import 'package:chessever/screens/countrymen/tabs/countrymen_players_tab.dart';
import 'package:chessever/screens/favorites/favorite_players_provider.dart';
import 'package:chessever/screens/group_event/model/tour_event_card_model.dart';
import 'package:chessever/screens/group_event/providers/live_group_broadcast_id_provider.dart';
import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever/screens/tour_detail/games_tour/providers/games_list_view_mode_provider.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:chessever/widgets/federation_flag.dart';
import 'package:chessever/desktop/widgets/desktop_spinner.dart';
import 'package:chessever/desktop/widgets/live_indicator.dart';
import 'package:chessever/desktop/state/live_event_ids.dart';

import '../widgets/motion_translate.dart';

/// Desktop Countrymen pane.
///
/// Wraps `countrymenCombinedGamesProvider` (the same StateNotifier the
/// mobile combined-games tab uses). Reuses [LiveDesktopGameCard] so each
/// row is fully live-streamed (PGN / FEN / clocks / status) and shows the
/// federation flag beside *every* player name. The chrome — hero header,
/// search field, stat chips — animates in with cue + motor springs.
class CountrymenPane extends HookConsumerWidget {
  const CountrymenPane({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(countrymenCombinedGamesProvider);
    final selectedMode = ref.watch(selectedCountrymenModeProvider);
    final effectiveCountry = ref.watch(effectiveCountryProvider).valueOrNull;
    final temporaryCountry = ref.watch(temporaryCountryProvider);

    // Hero pills summarise *today* only. `state.games` accumulates several
    // day-batches (the feed loads 3 days at a time and grows on scroll), so
    // counting the whole list mixed yesterday's — and older — games into the
    // "Total" / "Live" numbers. Scope both to today; the day-grouped list
    // below still shows the full browsable history with its own per-day counts.
    final todayGames = state.games.where(isCountrymenGameToday).toList();
    final totalCount = todayGames.length;
    final liveCount =
        todayGames.where((g) => !g.effectiveGameStatus.isFinished).length;

    final searchFocus = _useModeFocusNodes();
    final activeSearchFocus = searchFocus[selectedMode]!;

    void selectMode(CountrymenScreenMode mode) {
      ref.read(selectedCountrymenModeProvider.notifier).update((_) => mode);
    }

    final phone = isCompactWebLayout(context);
    // Each tab keeps its own search (and focus node), switched with the same
    // fade as the list below it.
    final search = AnimatedSwitcher(
      duration: const Duration(milliseconds: 220),
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeInCubic,
      layoutBuilder:
          (current, previous) => Stack(
            alignment: Alignment.topCenter,
            fit: StackFit.passthrough,
            children: [...previous, if (current != null) current],
          ),
      child: switch (selectedMode) {
        CountrymenScreenMode.events => _CountrymenEventsSearch(
          key: const ValueKey('events-search'),
          focusNode: searchFocus[CountrymenScreenMode.events]!,
        ),
        CountrymenScreenMode.games => _CountrymenGamesSearch(
          key: const ValueKey('games-search'),
          focusNode: searchFocus[CountrymenScreenMode.games]!,
        ),
        CountrymenScreenMode.players => _CountrymenPlayersSearch(
          key: const ValueKey('players-search'),
          focusNode: searchFocus[CountrymenScreenMode.players]!,
        ),
      },
    );

    // The hero, the tabs row and the tab's search fold away while the list
    // scrolls (Home's collapse); the bar keeps the country, the tabs, the
    // games toggles and a search button that brings the field back.
    return Container(
      color: context.chessColors.background,
      child: CollapsingHeaderLayout(
        resetKey: selectedMode,
        collapsedBar: _CountrymenCollapsedBar(
          countryName: effectiveCountry?.name ?? state.countryName,
          countryCode: effectiveCountry?.countryCode ?? state.countryCode,
          selectedMode: selectedMode,
          onModeChanged: selectMode,
          searchFocus: activeSearchFocus,
          searchHint: _countrymenSearchHint(selectedMode),
        ),
        header: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            _CountrymenHero(
              controls: [
                _CountrymenModeTabs(
                  selected: selectedMode,
                  onChanged: selectMode,
                ),
                if (selectedMode == CountrymenScreenMode.games)
                  const _CountrymenGamesControls(),
              ],
              search: search,
              countryName: effectiveCountry?.name ?? state.countryName,
              countryCode: effectiveCountry?.countryCode ?? state.countryCode,
              summary: _todaySummary(
                total: totalCount,
                live: liveCount,
                loading: state.isLoading && state.games.isEmpty,
              ),
              hasTemporaryCountry: temporaryCountry != null,
              onChangeCountry: () async {
                final picked = await showDesktopCountryPicker(
                  context,
                  initialCountry: effectiveCountry,
                );
                if (picked == null) return;
                ref.read(temporaryCountryProvider.notifier).state = picked;
              },
              onPinCountry:
                  temporaryCountry == null
                      ? null
                      : () {
                        ref
                            .read(countryDropdownProvider.notifier)
                            .selectCountry(temporaryCountry.countryCode);
                        ref.read(temporaryCountryProvider.notifier).state =
                            null;
                      },
            ),
            if (phone) ...[
              Padding(
                padding: PageGrid.sides(context),
                child: _CountrymenModeTabs(
                  selected: selectedMode,
                  onChanged: selectMode,
                  expand: true,
                ),
              ),
              if (selectedMode == CountrymenScreenMode.games) ...[
                const SizedBox(height: 12),
                const _CountrymenGamesControls(),
              ],
              const SizedBox(height: 12),
              search,
              const SizedBox(height: 12),
            ],
          ],
        ),
        body: AnimatedSwitcher(
          duration: const Duration(milliseconds: 220),
          switchInCurve: Curves.easeOutCubic,
          switchOutCurve: Curves.easeInCubic,
          child: switch (selectedMode) {
            CountrymenScreenMode.events => const _CountrymenEventsView(
              key: ValueKey('events'),
            ),
            CountrymenScreenMode.games => const _CountrymenGamesView(
              key: ValueKey('games'),
            ),
            CountrymenScreenMode.players => const _CountrymenPlayersView(
              key: ValueKey('players'),
            ),
          },
        ),
      ),
    );
  }
}

/// One search focus node per tab, so the outgoing tab's field (still fading
/// out) and the incoming one never share a node.
Map<CountrymenScreenMode, FocusNode> _useModeFocusNodes() => {
  CountrymenScreenMode.events: useFocusNode(debugLabel: 'countrymen-events'),
  CountrymenScreenMode.games: useFocusNode(debugLabel: 'countrymen-games'),
  CountrymenScreenMode.players: useFocusNode(debugLabel: 'countrymen-players'),
};

/// A phone's search has a row of its own; a wide page's sits on the toolbar.
EdgeInsets _searchPadding(BuildContext context) =>
    isCompactWebLayout(context) ? PageGrid.sides(context) : EdgeInsets.zero;

String _countrymenSearchHint(CountrymenScreenMode mode) => switch (mode) {
  CountrymenScreenMode.events => 'Search events in this country',
  CountrymenScreenMode.games => 'Search countrymen games by player',
  CountrymenScreenMode.players => 'Search players in this country',
};

/// The Events / Games / Players switch, used by the header and (as a second
/// instance) by the folded bar.
class _CountrymenModeTabs extends StatelessWidget {
  const _CountrymenModeTabs({
    required this.selected,
    required this.onChanged,
    this.expand = false,
  });

  final CountrymenScreenMode selected;
  final ValueChanged<CountrymenScreenMode> onChanged;

  /// Fills a phone's width.
  final bool expand;

  @override
  Widget build(BuildContext context) {
    return DesktopSegmentedTabs<CountrymenScreenMode>(
      selected: selected,
      onChanged: onChanged,
      expand: expand,
      tabs: const [
        DesktopSegmentedTab(
          value: CountrymenScreenMode.events,
          label: 'Events',
          icon: Icons.event_outlined,
        ),
        DesktopSegmentedTab(
          value: CountrymenScreenMode.games,
          label: 'Games',
          icon: Icons.grid_4x4_outlined,
        ),
        DesktopSegmentedTab(
          value: CountrymenScreenMode.players,
          label: 'Players',
          icon: Icons.groups_2_outlined,
        ),
      ],
    );
  }
}

/// What stays while the Countrymen header is folded: the flag and country,
/// the tabs, Live first and Filters on the Games tab, and search.
class _CountrymenCollapsedBar extends StatelessWidget {
  const _CountrymenCollapsedBar({
    required this.countryName,
    required this.countryCode,
    required this.selectedMode,
    required this.onModeChanged,
    required this.searchFocus,
    required this.searchHint,
  });

  final String? countryName;
  final String? countryCode;
  final CountrymenScreenMode selectedMode;
  final ValueChanged<CountrymenScreenMode> onModeChanged;
  final FocusNode searchFocus;
  final String searchHint;

  @override
  Widget build(BuildContext context) {
    final name = countryName?.trim() ?? '';
    final code = countryCode?.trim().toUpperCase() ?? '';
    return CollapsedHeaderBar(
      title: name.isEmpty ? 'Countrymen' : name,
      revealLabel: 'Show country header',
      leading:
          code.isEmpty
              ? Icon(
                Icons.public_outlined,
                color: context.chessColors.metadata,
                size: 18,
              )
              : FederationFlag(
                federation: code,
                width: 30,
                height: 20,
                borderRadius: BorderRadius.circular(4),
              ),
      navigation: _CountrymenModeTabs(
        selected: selectedMode,
        onChanged: onModeChanged,
      ),
      trailingMinWidth: 900,
      trailing: [
        if (selectedMode == CountrymenScreenMode.games)
          const _CountrymenGamesBarControls(),
      ],
      searchFocus: searchFocus,
      searchTooltip: searchHint,
    );
  }
}

/// Live first and Filters for the folded bar: fresh instances of the tabs
/// row's controls (their keys stay on the header's copies).
class _CountrymenGamesBarControls extends ConsumerWidget {
  const _CountrymenGamesBarControls();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(countrymenCombinedGamesProvider);
    final liveFirst = ref.watch(
      gameListLiveFirstProvider(GameListLiveFirstSurface.countrymen),
    );
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        DesktopLiveFirstButton(
          pressed: liveFirst,
          onPress:
              () => pressGameListLiveFirst(
                context: context,
                ref: ref,
                surface: GameListLiveFirstSurface.countrymen,
                games: state.filteredGames,
              ),
        ),
        const SizedBox(width: 8),
        DesktopGameFilterButton(
          filter: state.filter,
          onPress: () async {
            final result = await showDesktopGameFilterDialog(
              context: context,
              currentFilter: state.filter,
              showFormatFilter: false,
            );
            if (result == null || !context.mounted) return;
            ref
                .read(countrymenCombinedGamesProvider.notifier)
                .applyFilter(result);
          },
        ),
      ],
    );
  }
}

/// All or only live games, Live first, Classical, Filters and the card layout
/// for the Games tab,
/// carried on the tabs row.
class _CountrymenGamesControls extends ConsumerWidget {
  const _CountrymenGamesControls();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(countrymenCombinedGamesProvider);
    final liveFirst = ref.watch(
      gameListLiveFirstProvider(GameListLiveFirstSurface.countrymen),
    );
    final classicalOnly =
        state.filter.timeControl == GameTimeControlFilter.classical;
    final row = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        DesktopSegmentedTabs<bool>(
          selected: state.liveOnly,
          onChanged:
              ref.read(countrymenCombinedGamesProvider.notifier).setLiveOnly,
          tabs: const [
            DesktopSegmentedTab(value: false, label: 'All'),
            DesktopSegmentedTab(value: true, label: 'Live'),
          ],
        ),
        const SizedBox(width: 12),
        DesktopLiveFirstButton(
          key: const ValueKey<String>('countrymen-live-first'),
          pressed: liveFirst,
          onPress:
              () => pressGameListLiveFirst(
                context: context,
                ref: ref,
                surface: GameListLiveFirstSurface.countrymen,
                games: state.filteredGames,
              ),
        ),
        const SizedBox(width: 8),
        DesktopClassicalOnlyButton(
          key: const ValueKey<String>('countrymen-classical-only'),
          pressed: classicalOnly,
          onPress:
              () => ref
                  .read(countrymenCombinedGamesProvider.notifier)
                  .applyFilter(
                    state.filter.copyWith(
                      timeControl:
                          classicalOnly
                              ? GameTimeControlFilter.all
                              : GameTimeControlFilter.classical,
                    ),
                  ),
        ),
        const SizedBox(width: 8),
        DesktopGameFilterButton(
          filter: state.filter,
          onPress: () async {
            final result = await showDesktopGameFilterDialog(
              context: context,
              currentFilter: state.filter,
              showFormatFilter: false,
            );
            if (result == null || !context.mounted) return;
            ref
                .read(countrymenCombinedGamesProvider.notifier)
                .applyFilter(result);
          },
        ),
        const SizedBox(width: 12),
        const GameViewModeToggle(),
      ],
    );
    // Wider than a phone: there the line scrolls, from edge to edge so the
    // next button shows that there is more.
    return isCompactWebLayout(context)
        ? SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: PageGrid.sides(context),
          child: row,
        )
        : row;
  }
}

/// The Games tab's search, carried in the folding header.
class _CountrymenGamesSearch extends HookConsumerWidget {
  const _CountrymenGamesSearch({super.key, required this.focusNode});

  final FocusNode focusNode;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final searchQuery = ref.watch(
      countrymenCombinedGamesProvider.select((s) => s.searchQuery),
    );
    final searchController = useTextEditingController(text: searchQuery);
    final debounceTimer = useRef<Timer?>(null);

    useEffect(() {
      return () => debounceTimer.value?.cancel();
    }, const []);

    return Padding(
      padding: _searchPadding(context),
      child: Row(
        children: [
          Expanded(
            child: DesktopSearchField(
              controller: searchController,
              focusNode: focusNode,
              hintText: _countrymenSearchHint(CountrymenScreenMode.games),
              onChanged: (v) {
                debounceTimer.value?.cancel();
                debounceTimer.value = Timer(
                  const Duration(milliseconds: 300),
                  () {
                    final notifier = ref.read(
                      countrymenCombinedGamesProvider.notifier,
                    );
                    if (v.trim().isEmpty) {
                      notifier.clearSearch();
                    } else {
                      notifier.searchGames(v);
                    }
                  },
                );
              },
              onClear: () {
                debounceTimer.value?.cancel();
                ref
                    .read(countrymenCombinedGamesProvider.notifier)
                    .clearSearch();
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _CountrymenGamesView extends ConsumerWidget {
  const _CountrymenGamesView({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(countrymenCombinedGamesProvider);
    final games = state.filteredGames;
    return SizedBox.expand(
      child:
          state.isLoading && state.games.isEmpty
              ? const _Loading(key: ValueKey('loading'))
              : state.needsCountry && state.games.isEmpty
              ? DesktopFriendlyState(
                key: const ValueKey('needs-country'),
                icon: Icons.flag_outlined,
                title: 'Choose a country',
                message:
                    'Pick a federation to follow the games its players are '
                    'playing today.',
                primaryAction: DesktopFriendlyAction(
                  label: 'Choose country',
                  icon: Icons.public_rounded,
                  onPress: () async {
                    final picked = await showDesktopCountryPicker(context);
                    if (picked == null) return;
                    ref.read(temporaryCountryProvider.notifier).state = picked;
                  },
                ),
              )
              : state.error != null
              ? _Error(
                key: const ValueKey('error'),
                onRetry:
                    () =>
                        ref
                            .read(countrymenCombinedGamesProvider.notifier)
                            .refreshGames(),
              )
              : state.games.isEmpty
              ? const _Empty(key: ValueKey('empty'))
              : games.isEmpty &&
                  (state.filter.hasActiveFilters || state.liveOnly)
              ? _PaneStateMessage(
                key: const ValueKey('filters-empty'),
                icon: Icons.filter_alt_off_outlined,
                title:
                    state.liveOnly && !state.filter.hasActiveFilters
                        ? 'No live games right now'
                        : 'No games match your filters',
                message:
                    state.liveOnly && !state.filter.hasActiveFilters
                        ? 'Switch to Total to see finished games.'
                        : 'Clear or relax the active filters.',
                action: ClearDesktopGameFiltersButton(
                  onPress:
                      () =>
                          ref
                              .read(countrymenCombinedGamesProvider.notifier)
                              .clearFilter(),
                ),
              )
              : _CountrymenGames(
                key: const ValueKey('list'),
                games: games,
                liveFirst: ref.watch(
                  gameListLiveFirstProvider(
                    GameListLiveFirstSurface.countrymen,
                  ),
                ),
                routeTitle:
                    (state.countryName?.trim().isNotEmpty ?? false)
                        ? '${state.countryName!.trim()} games'
                        : 'Countrymen games',
                hasMore: state.hasMore,
                isLoading: state.isLoading,
                onLoadMore: () {
                  final notifier = ref.read(
                    countrymenCombinedGamesProvider.notifier,
                  );
                  if (state.isSearching) {
                    notifier.loadMoreSearchResults();
                  } else {
                    notifier.loadMoreGames();
                  }
                },
              ),
    );
  }
}

/// The Events tab's search, carried in the folding header.
class _CountrymenEventsSearch extends HookConsumerWidget {
  const _CountrymenEventsSearch({super.key, required this.focusNode});

  final FocusNode focusNode;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final searchQuery = ref.watch(
      countrymenEventsProvider.select((s) => s.searchQuery),
    );
    final searchController = useTextEditingController(text: searchQuery);
    final debounceTimer = useRef<Timer?>(null);

    useEffect(() {
      return () => debounceTimer.value?.cancel();
    }, const []);

    return Padding(
      padding: _searchPadding(context),
      child: DesktopSearchField(
        controller: searchController,
        focusNode: focusNode,
        hintText: _countrymenSearchHint(CountrymenScreenMode.events),
        onChanged: (value) {
          debounceTimer.value?.cancel();
          debounceTimer.value = Timer(const Duration(milliseconds: 350), () {
            ref.read(countrymenEventsProvider.notifier).search(value);
          });
        },
        onClear: () {
          debounceTimer.value?.cancel();
          ref.read(countrymenEventsProvider.notifier).clearSearch();
        },
      ),
    );
  }
}

class _CountrymenEventsView extends ConsumerWidget {
  const _CountrymenEventsView({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(countrymenEventsProvider);
    return SizedBox.expand(
      child:
          state.isLoading && state.events.isEmpty
              ? const _Loading()
              : state.error != null && state.events.isEmpty
              ? _PaneStateMessage(
                icon: Icons.error_outline_rounded,
                title: "Events didn't load",
                message:
                    'The event list is taking a break. Try again in a moment.',
                error: true,
                action: DesktopHeaderActionButton(
                  label: 'Retry',
                  icon: Icons.refresh_rounded,
                  onPress:
                      () =>
                          ref.read(countrymenEventsProvider.notifier).refresh(),
                ),
              )
              : state.events.isEmpty
              ? _PaneStateMessage(
                icon:
                    state.isSearching
                        ? Icons.search_off_rounded
                        : Icons.event_busy_outlined,
                title:
                    state.isSearching
                        ? 'No events match your search'
                        : 'No country events found',
                message:
                    state.isSearching
                        ? 'Try another event name.'
                        : 'Pick another country or check back later.',
              )
              : _CountrymenEventsList(state: state),
    );
  }
}

class _CountrymenEventsList extends ConsumerStatefulWidget {
  const _CountrymenEventsList({required this.state});

  final CountrymenEventsState state;

  @override
  ConsumerState<_CountrymenEventsList> createState() =>
      _CountrymenEventsListState();
}

class _CountrymenEventsListState extends ConsumerState<_CountrymenEventsList> {
  final ScrollController _scrollController = DesktopScrollController();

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
    if (widget.state.isLoading ||
        !widget.state.hasMore ||
        !_scrollController.hasClients) {
      return;
    }
    final position = _scrollController.position;
    if (position.pixels >= position.maxScrollExtent - 360) {
      ref.read(countrymenEventsProvider.notifier).loadMore();
    }
  }

  @override
  Widget build(BuildContext context) {
    final liveEventIds =
        ref.watch(liveGroupBroadcastIdsProvider).valueOrNull ??
        const <String>[];
    final events = widget.state.events;
    return ListKeyboardScrollFocus(
      controller: _scrollController,
      step: 80,
      child: ListView.builder(
        controller: _scrollController,
        physics: const DesktopScrollPhysics(),
        padding: PageGrid.sides(context, bottom: 24),
        itemCount: events.length + (widget.state.isLoading ? 1 : 0),
        itemBuilder: (context, i) {
          if (i >= events.length) return const _InlineLoader();
          final card = GroupEventCardModel.fromGroupBroadcast(
            events[i],
            liveEventIds,
          );
          return Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: _CountryEventTile(event: card),
          );
        },
      ),
    );
  }
}

class _CountryEventTile extends ConsumerStatefulWidget {
  const _CountryEventTile({required this.event});

  final GroupEventCardModel event;

  @override
  ConsumerState<_CountryEventTile> createState() => _CountryEventTileState();
}

class _CountryEventTileState extends ConsumerState<_CountryEventTile> {
  bool _hovered = false;

  void _open() {
    setActiveTournament(ref, widget.event);
  }

  Future<void> _toggleFavorite() async {
    if (needsWebAccount &&
        (!await requestVisitorGate(context, VisitorGateAction.favoriteEvent) ||
            !mounted)) {
      return;
    }
    final event = widget.event;
    await ref
        .read(favoriteEventsProvider.notifier)
        .toggleFavorite(
          eventId: event.id,
          eventName: event.title,
          timeControl: event.timeControl,
          maxAvgElo: event.maxAvgElo > 0 ? event.maxAvgElo : null,
          dates: event.dates.isNotEmpty ? event.dates : null,
        );
  }

  @override
  Widget build(BuildContext context) {
    final event = widget.event;
    final live = watchIsEventLive(
      ref,
      isLiveCategory: event.tourEventCategory == TourEventCategory.live,
      eventIds: [event.id],
    );
    final isStarred = ref.watch(isEventFavoritedProvider(event.id));
    final favoritePlayers =
        isStarred
            ? const EventFavoritePlayers.empty()
            : ref.watch(eventFavoritePlayersProvider(event.id)).valueOrNull ??
                const EventFavoritePlayers.empty();

    return DesktopEventContextMenu(
      event: event,
      onOpen: _open,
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
            onTap: _open,
            child: MotionCard(
              borderRadius: 9,
              // Same 140 ms ease as MotionCard's shadow so the fill, edge
              // and shadow arrive together.
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 140),
                curve: Curves.easeOutCubic,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color:
                      _hovered
                          ? context.chessColors.hover
                          : context.chessColors.panel,
                  borderRadius: BorderRadius.circular(9),
                  border: Border.all(
                    color:
                        _hovered
                            ? context.chessColors.accent.withValues(alpha: 0.32)
                            : context.chessColors.divider,
                  ),
                ),
                child: Row(
                  children: [
                    Container(
                      width: 54,
                      height: 54,
                      decoration: BoxDecoration(
                        color: context.chessColors.hover,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: context.chessColors.divider),
                      ),
                      alignment: Alignment.center,
                      child: Icon(
                        live
                            ? Icons.radio_button_checked_rounded
                            : Icons.emoji_events_outlined,
                        color: context.chessColors.accent,
                        size: 24,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            event.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: context.chessColors.foreground,
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 7),
                          Wrap(
                            spacing: 6,
                            runSpacing: 4,
                            children: [
                              if (live)
                                const LiveIndicator.chip(fontSize: 10.5)
                              else
                                _MiniChip(
                                  icon: Icons.calendar_today_rounded,
                                  label: event.dates,
                                  color: context.chessColors.secondary,
                                ),
                              if (event.timeControl.isNotEmpty)
                                _MiniChip(
                                  icon: Icons.timer_outlined,
                                  label: event.timeControl,
                                ),
                              if (event.maxAvgElo > 0)
                                _MiniChip(
                                  icon: Icons.equalizer_rounded,
                                  label: 'Ø ${event.maxAvgElo}',
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 10),
                    if (!isStarred && favoritePlayers.hasFavorites) ...[
                      _FavoritePlayersHeart(count: favoritePlayers.count),
                      const SizedBox(width: 8),
                    ],
                    _FavoriteStarButton(
                      active: isStarred,
                      onTap: () => unawaited(_toggleFavorite()),
                    ),
                    const SizedBox(width: 8),
                    Icon(
                      Icons.chevron_right_rounded,
                      size: 18,
                      color: context.chessColors.metadata,
                    ),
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

/// The Players tab's search, carried in the folding header.
class _CountrymenPlayersSearch extends HookConsumerWidget {
  const _CountrymenPlayersSearch({super.key, required this.focusNode});

  final FocusNode focusNode;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final searchQuery = ref.watch(
      countrymenPlayersProvider.select((s) => s.searchQuery),
    );
    final searchController = useTextEditingController(text: searchQuery);
    final debounceTimer = useRef<Timer?>(null);

    useEffect(() {
      return () => debounceTimer.value?.cancel();
    }, const []);

    return Padding(
      padding: _searchPadding(context),
      child: DesktopSearchField(
        controller: searchController,
        focusNode: focusNode,
        hintText: _countrymenSearchHint(CountrymenScreenMode.players),
        onChanged: (value) {
          debounceTimer.value?.cancel();
          debounceTimer.value = Timer(const Duration(milliseconds: 350), () {
            ref.read(countrymenPlayersProvider.notifier).search(value);
          });
        },
        onClear: () {
          debounceTimer.value?.cancel();
          ref.read(countrymenPlayersProvider.notifier).clearSearch();
        },
      ),
    );
  }
}

class _CountrymenPlayersView extends ConsumerWidget {
  const _CountrymenPlayersView({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(countrymenPlayersProvider);
    final favorites = ref.watch(favoritePlayersNotifierProvider);
    final favoriteIds =
        favorites.valueOrNull?.players
            .map((p) => p.fideId)
            .whereType<int>()
            .toSet() ??
        <int>{};
    final favoriteNames =
        favorites.valueOrNull?.players
            .map((p) => p.name.trim().toLowerCase())
            .toSet() ??
        <String>{};
    return SizedBox.expand(
      child:
          state.isLoading && state.players.isEmpty
              ? const _Loading()
              : state.error != null && state.players.isEmpty
              ? _PaneStateMessage(
                icon: Icons.error_outline_rounded,
                title: "Players didn't load",
                message:
                    'The player list is taking a break. Try again in a moment.',
                error: true,
                action: DesktopHeaderActionButton(
                  label: 'Retry',
                  icon: Icons.refresh_rounded,
                  onPress:
                      () =>
                          ref
                              .read(countrymenPlayersProvider.notifier)
                              .refresh(),
                ),
              )
              : state.players.isEmpty
              ? _PaneStateMessage(
                icon:
                    state.isSearching
                        ? Icons.search_off_rounded
                        : Icons.group_off_outlined,
                title:
                    state.isSearching
                        ? 'No players match your search'
                        : 'No country players found',
                message:
                    state.isSearching
                        ? 'Try another player name.'
                        : 'Pick another country or check back later.',
              )
              : _CountrymenPlayersList(
                state: state,
                favoriteIds: favoriteIds,
                favoriteNames: favoriteNames,
              ),
    );
  }
}

class _CountrymenPlayersList extends ConsumerStatefulWidget {
  const _CountrymenPlayersList({
    required this.state,
    required this.favoriteIds,
    required this.favoriteNames,
  });

  final CountrymenPlayersState state;
  final Set<int> favoriteIds;
  final Set<String> favoriteNames;

  @override
  ConsumerState<_CountrymenPlayersList> createState() =>
      _CountrymenPlayersListState();
}

class _CountrymenPlayersListState
    extends ConsumerState<_CountrymenPlayersList> {
  final ScrollController _scrollController = DesktopScrollController();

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
    if (widget.state.isLoading ||
        !widget.state.hasMore ||
        !_scrollController.hasClients) {
      return;
    }
    final position = _scrollController.position;
    if (position.pixels >= position.maxScrollExtent - 360) {
      ref.read(countrymenPlayersProvider.notifier).loadMore();
    }
  }

  @override
  Widget build(BuildContext context) {
    final players = widget.state.players;
    return ListKeyboardScrollFocus(
      controller: _scrollController,
      step: 72,
      child: CustomScrollView(
        controller: _scrollController,
        physics: const DesktopScrollPhysics(),
        slivers: [
          SliverPadding(
            padding: PageGrid.sides(context),
            sliver: DesktopPlayerCardSliverGrid(
              itemCount: players.length,
              itemBuilder: (context, i) {
                final player = players[i];
                final favorite =
                    (player.fideId != null &&
                        widget.favoriteIds.contains(player.fideId)) ||
                    widget.favoriteNames.contains(
                      player.name.trim().toLowerCase(),
                    );
                return DesktopPlayerCard(
                  player: player,
                  isFavorite: favorite,
                  onFavoriteTap:
                      () => setDesktopPlayerFavorite(
                        context,
                        ref,
                        favorite: !favorite,
                        playerName: player.name,
                        fideId: player.fideId?.toString(),
                        countryCode: player.countryCode,
                        rating: player.score,
                        title: player.title,
                        gamebasePlayerId: player.gamebasePlayerId,
                        memorialSourceIdentity: player.memorialSourceIdentity,
                        memorialRouteId: player.memorialRouteId,
                      ),
                );
              },
            ),
          ),
          if (widget.state.isLoading)
            const SliverToBoxAdapter(child: _InlineLoader()),
          const SliverToBoxAdapter(child: SizedBox(height: 24)),
        ],
      ),
    );
  }
}

class _FavoriteStarButton extends StatefulWidget {
  const _FavoriteStarButton({required this.active, required this.onTap});

  final bool active;
  final VoidCallback onTap;

  @override
  State<_FavoriteStarButton> createState() => _FavoriteStarButtonState();
}

class _FavoriteStarButtonState extends State<_FavoriteStarButton> {
  bool _hovered = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    return ClickCursor(
      child: MouseRegion(
        onEnter: (_) => setState(() => _hovered = true),
        onExit:
            (_) => setState(() {
              _hovered = false;
              _pressed = false;
            }),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          onTapDown: (_) => setState(() => _pressed = true),
          onTapUp: (_) => setState(() => _pressed = false),
          onTapCancel: () => setState(() => _pressed = false),
          child: SingleMotionBuilder(
            value: _pressed ? 0.97 : (_hovered ? 1.02 : 1.0),
            motion: _pressed ? DesktopMotion.tap : DesktopMotion.hover,
            builder:
                (context, scale, child) =>
                    MotionScale(scale: scale, child: child),
            child: Padding(
              padding: const EdgeInsets.all(6),
              child: Icon(
                widget.active
                    ? Icons.favorite_rounded
                    : Icons.favorite_border_rounded,
                size: 18,
                color:
                    widget.active
                        ? context.chessColors.accent
                        : context.chessColors.secondary,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _FavoritePlayersHeart extends StatelessWidget {
  const _FavoritePlayersHeart({required this.count});

  final int count;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 5),
      decoration: BoxDecoration(
        color: context.chessColors.error.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
          color: context.chessColors.error.withValues(alpha: 0.34),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.favorite_rounded,
            color: context.chessColors.error,
            size: 13,
          ),
          const SizedBox(width: 4),
          Text(
            '$count',
            style: TextStyle(
              color: context.chessColors.error,
              fontSize: 10.5,
              fontWeight: FontWeight.w800,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}

class _MiniChip extends StatelessWidget {
  const _MiniChip({required this.label, this.icon, this.color});

  final String label;
  final IconData? icon;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final color = this.color ?? context.chessColors.secondary;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: context.chessColors.hover,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: context.chessColors.divider),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 10, color: color),
            const SizedBox(width: 4),
          ],
          Text(
            label,
            style: TextStyle(
              color: color,
              fontSize: 10.5,
              fontWeight: FontWeight.w600,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}

class _InlineLoader extends StatelessWidget {
  const _InlineLoader();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.symmetric(vertical: 24),
      child: Center(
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
}

class _PaneStateMessage extends StatelessWidget {
  const _PaneStateMessage({
    required this.icon,
    required this.title,
    required this.message,
    this.error = false,
    this.action,
    super.key,
  });

  final IconData icon;
  final String title;
  final String message;
  final bool error;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final accent =
        error ? context.chessColors.error : context.chessColors.accent;
    return Center(
      child: Cue.onMount(
        motion: const CueMotion.smooth(),
        acts: const [Act.fadeIn(), Act.slideY(from: 0.16)],
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 58,
                height: 58,
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: accent.withValues(alpha: 0.28)),
                ),
                alignment: Alignment.center,
                child: Icon(icon, size: 26, color: accent),
              ),
              const SizedBox(height: 14),
              Text(
                title,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: context.chessColors.foreground,
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 5),
              Text(
                message,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: context.chessColors.metadata,
                  fontSize: 12,
                ),
              ),
              if (action != null) ...[const SizedBox(height: 16), action!],
            ],
          ),
        ),
      ),
    );
  }
}

/// Hero header. Pairs a generously sized country flag with the country
/// name and a row of stat chips (live / total) so the pane finally has a
/// visual centre instead of a wall of text.
class _CountrymenHero extends StatelessWidget {
  const _CountrymenHero({
    required this.countryName,
    required this.countryCode,
    required this.summary,
    required this.hasTemporaryCountry,
    required this.onChangeCountry,
    required this.onPinCountry,
    required this.controls,
    required this.search,
  });

  /// The page's toolbar row under the country (wide pages only; a phone
  /// stacks its own rows below the hero).
  final List<Widget> controls;
  final Widget search;

  final String? countryName;
  final String? countryCode;

  /// Today's games in words, under or beside the country.
  final String summary;
  final bool hasTemporaryCountry;
  final VoidCallback onChangeCountry;
  final VoidCallback? onPinCountry;

  @override
  Widget build(BuildContext context) {
    final phone = isCompactWebLayout(context);
    final name = countryName?.trim() ?? '';
    final title = name.isEmpty ? 'Set country in Settings' : name;
    final subtitle =
        name.isEmpty ? 'Pick a country in Settings → Account.' : summary;
    final flag = _FlagBadge(
      countryCode: name.isEmpty ? '' : countryCode?.trim().toUpperCase() ?? '',
    );
    final changeCountry = DesktopHeroActionButton(
      label: phone ? 'Change' : 'Change country',
      icon: Icons.public_rounded,
      onPress: onChangeCountry,
      tooltip: 'Choose a country for this pane',
    );
    final makeDefault = DesktopHeroActionButton(
      label: 'Make default',
      icon: Icons.push_pin_outlined,
      onPress: onPinCountry,
      tooltip: 'Pin this country as your default',
    );
    if (phone) {
      final colors = context.chessColors;
      return Padding(
        padding: PageGrid.sides(context, top: 16, bottom: 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                flag,
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: PageTitleRow.sectionStyle.copyWith(
                          color: colors.foreground,
                          fontSize: 19,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: PageTitleRow.subtitleStyle.copyWith(
                          color: colors.metadata,
                          fontSize: 13,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                changeCountry,
              ],
            ),
            if (hasTemporaryCountry) ...[
              const SizedBox(height: 12),
              makeDefault,
            ],
          ],
        ),
      );
    }
    return PageHeader(
      inset: PageGrid.gutter,
      title: title,
      subtitle: subtitle,
      leading: flag,
      actions: [if (hasTemporaryCountry) makeDefault, changeCountry],
      controls: controls,
      search: search,
    );
  }
}

String _todaySummary({
  required int total,
  required int live,
  required bool loading,
}) {
  if (loading) return 'Games from your countrymen';
  if (total == 0) return 'No games yet today';
  final games = total == 1 ? '1 game today' : '$total games today';
  return live == 0 ? games : '$games, $live live now';
}

/// The country's flag at the head of the page, or a globe while no country is
/// set.
class _FlagBadge extends StatelessWidget {
  const _FlagBadge({required this.countryCode});

  final String countryCode;

  @override
  Widget build(BuildContext context) {
    final colors = context.chessColors;
    if (countryCode.isEmpty) {
      return Icon(Icons.public_outlined, color: colors.metadata, size: 28);
    }
    final radius = BorderRadius.circular(5);
    return DecoratedBox(
      position: DecorationPosition.foreground,
      decoration: BoxDecoration(
        borderRadius: radius,
        border: Border.all(color: colors.foreground.withValues(alpha: 0.12)),
      ),
      child: FederationFlag(
        federation: countryCode,
        width: 48,
        height: 32,
        borderRadius: radius,
      ),
    );
  }
}

/// Groups live cards by date in the same layout as Library and Tournaments.
class _CountrymenGames extends ConsumerStatefulWidget {
  const _CountrymenGames({
    super.key,
    required this.games,
    this.liveFirst = false,
    required this.routeTitle,
    required this.hasMore,
    required this.isLoading,
    required this.onLoadMore,
  });

  final List<GamesTourModel> games;

  /// Lifts the games in play to the top of their day.
  final bool liveFirst;
  final String routeTitle;
  final bool hasMore;
  final bool isLoading;
  final VoidCallback onLoadMore;

  @override
  ConsumerState<_CountrymenGames> createState() => _CountrymenGamesState();
}

class _CountrymenGamesState extends ConsumerState<_CountrymenGames>
    with LiveCardsScrollPause<_CountrymenGames> {
  final ScrollController _scrollController = DesktopScrollController();
  // Follow the number of columns resolved by the current layout.
  int _keyboardColumns = 1;

  @override
  String get liveCardsPauseReason => 'desktop_countrymen_scroll';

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
    if (position.pixels >= position.maxScrollExtent - 420) {
      widget.onLoadMore();
    }
  }

  @override
  Widget build(BuildContext context) {
    final layout = ref.watch(gamesListViewModeProvider).desktopLayout;
    final streamingEnabled = ref.watch(
      activeTabKindProvider.select((kind) => kind == TabKind.countrymen),
    );
    final groups = buildDesktopGameDateGroups(
      widget.games,
      liveFirst: widget.liveFirst,
    );
    return DesktopGroupedGameKeyboardFocus(
      scopeId: 'countrymen-games',
      groups: [
        for (final group in groups)
          DesktopGameKeyboardGroup(id: group.key, games: group.games),
      ],
      selectableHeaders: false,
      scrollController: _scrollController,
      resolveColumnCount: (_) => _keyboardColumns,
      onActivateGame:
          (game) =>
              _openCountrymenGame(ref, game, widget.routeTitle, widget.games),
      builder: (context, selection, _, selectGame, keyForGroup, keyForGame) {
        return CustomScrollView(
          controller: _scrollController,
          physics: const DesktopScrollPhysics(),
          slivers: [
            for (final (groupIndex, group) in groups.indexed) ...[
              SliverPadding(
                padding: PageGrid.sides(
                  context,
                  top: groupIndex == 0 ? 4 : 16,
                  bottom: 8,
                ),
                sliver: SliverToBoxAdapter(
                  child: DesktopGameSectionHeading(
                    key: keyForGroup(group.key),
                    label: group.label,
                    gameCount: group.games.length,
                  ),
                ),
              ),
              DesktopGameCardsSliverFlow(
                padding: PageGrid.sides(context),
                layout: layout,
                onColumnsResolved: (c) => _keyboardColumns = c,
                itemCount: group.games.length,
                itemBuilder: (context, i) {
                  final game = group.games[i];
                  return DesktopGroupedGameKeyboardItem(
                    itemKey: keyForGame(group.key, game.gameId),
                    groupId: group.key,
                    gameId: game.gameId,
                    onSelect: selectGame,
                    child: LiveDesktopGameCard(
                      game: game,
                      tournamentTitle: game.tourSlug ?? 'Countrymen',
                      routeTitle: widget.routeTitle,
                      routeGames: widget.games,
                      routeGamesContinuation:
                          const BoardTabGamesContinuation.countrymen(),
                      layout: layout,
                      selected:
                          !isCompactWebLayout(context) &&
                          selection?.groupId == group.key &&
                          selection?.gameId == game.gameId,
                      viewSource: ChessboardView.countryman,
                      streamingEnabled: streamingEnabled,
                      allowStockfishFallback: true,
                    ),
                  );
                },
              ),
            ],
            if (widget.isLoading)
              SliverPadding(
                padding: PageGrid.sides(context),
                sliver: SliverToBoxAdapter(child: _InlineLoader()),
              ),
            const SliverToBoxAdapter(child: SizedBox(height: 24)),
          ],
        );
      },
    );
  }
}

void _openCountrymenGame(
  WidgetRef ref,
  GamesTourModel game,
  String routeTitle,
  List<GamesTourModel> routeGames,
) {
  openTournamentGameTab(
    ref,
    game,
    game.tourSlug ?? 'Countrymen',
    routeTitle: routeTitle,
    routeGames: routeGames,
    routeGamesContinuation: const BoardTabGamesContinuation.countrymen(),
    viewSource: ChessboardView.countryman,
  );
}

class _Loading extends StatelessWidget {
  const _Loading({super.key});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Cue.onMount(
        motion: const CueMotion.smooth(),
        acts: const [Act.fadeIn()],
        child: SizedBox(
          width: 22,
          height: 22,
          child: DesktopSpinner(
            strokeWidth: 2,
            valueColor: AlwaysStoppedAnimation(context.chessColors.accent),
          ),
        ),
      ),
    );
  }
}

class _Error extends StatelessWidget {
  const _Error({super.key, required this.onRetry});
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Cue.onMount(
      motion: const CueMotion.smooth(),
      acts: const [Act.fadeIn(), Act.slideY(from: 0.2)],
      child: DesktopFriendlyState(
        icon: Icons.cloud_off_outlined,
        accent: context.chessColors.muted,
        title: "Games didn't load",
        message:
            "We couldn't reach the games for this country just now. "
            'Try again in a moment.',
        primaryAction: DesktopFriendlyAction(
          label: 'Retry',
          icon: Icons.refresh_rounded,
          onPress: onRetry,
        ),
      ),
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty({super.key});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Cue.onMount(
        motion: const CueMotion.spatial(),
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Actor(
                acts: const [Act.fadeIn()],
                child: Container(
                  width: 56,
                  height: 56,
                  decoration: BoxDecoration(
                    color: context.chessColors.panel,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: context.chessColors.divider),
                  ),
                  alignment: Alignment.center,
                  child: Icon(
                    Icons.public_off_outlined,
                    size: 26,
                    color: context.chessColors.metadata,
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Actor(
                delay: const Duration(milliseconds: 100),
                acts: const [Act.fadeIn(), Act.slideY(from: 0.18)],
                child: Text(
                  'No games for your country right now',
                  style: TextStyle(
                    color: context.chessColors.foreground,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const SizedBox(height: 4),
              Actor(
                delay: const Duration(milliseconds: 160),
                acts: const [Act.fadeIn(), Act.slideY(from: 0.18)],
                child: Text(
                  'Set a country in Settings → Account.',
                  style: TextStyle(
                    color: context.chessColors.metadata,
                    fontSize: 12,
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
