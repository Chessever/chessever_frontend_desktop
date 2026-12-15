import 'dart:async';
import 'package:chessever/desktop/widgets/desktop_compact_player_identity.dart';
import 'package:chessever/desktop/widgets/desktop_scroll_controller.dart';
import 'package:chessever/desktop/services/desktop_player_favorite_actions.dart';

import 'package:flutter/material.dart';
import 'package:chessever/widgets/federation_flag.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:chessever/desktop/state/game_list_live_first.dart';
import 'package:chessever/desktop/widgets/desktop_quick_list_toggles.dart';
import 'package:chessever/widgets/game_filter/game_filter_model.dart';
import 'package:motor/motor.dart';

import 'package:chessever/desktop/state/active_player.dart';
import 'package:chessever/desktop/state/active_board_game.dart';
import 'package:chessever/desktop/state/desktop_tabs.dart';
import 'package:chessever/desktop/utils/game_date_groups.dart';
import 'package:chessever/desktop/widgets/bucketed_layout_builder.dart';
import 'package:chessever/desktop/widgets/desktop_context_menu.dart';
import 'package:chessever/desktop/widgets/desktop_date_group_card.dart';
import 'package:chessever/desktop/widgets/desktop_game_filter_dialog.dart';
import 'package:chessever/desktop/widgets/desktop_game_card.dart';
import 'package:chessever/desktop/widgets/desktop_player_title_chip.dart';
import 'package:chessever/desktop/widgets/desktop_grouped_game_keyboard_focus.dart';
import 'package:chessever/desktop/widgets/desktop_segmented_tabs.dart';
import 'package:chessever/desktop/widgets/cursor_mode.dart';
import 'package:chessever/desktop/widgets/desktop_search_field.dart';
import 'package:chessever/desktop/widgets/collapsed_header_bar.dart';
import 'package:chessever/desktop/widgets/collapsing_header.dart';
import 'package:chessever/desktop/widgets/game_view_mode_toggle.dart';
import 'package:chessever/desktop/widgets/live_cards_scroll_pause.dart';
import 'package:chessever/desktop/widgets/motion_card.dart';
import 'package:chessever/desktop/widgets/spring_scroll_physics.dart';
import 'package:chessever/desktop/widgets/spring_tokens.dart';
import 'package:chessever/desktop/widgets/tournament_games_view.dart'
    show LiveDesktopGameCard, openTournamentGameTab;

import 'package:chessever/screens/chessboard/provider/chess_board_screen_provider_new.dart';
import 'package:chessever/screens/favorites/favorite_players_provider.dart';
import 'package:chessever/screens/favorites/player_games/provider/favorites_combined_games_provider.dart';
import 'package:chessever/screens/favorites/provider/favorites_mode_provider.dart';
import 'package:chessever/screens/favorites/tabs/favorites_players_tab.dart';
import 'package:chessever/screens/standings/player_standing_model.dart';
import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever/screens/tour_detail/games_tour/providers/games_list_view_mode_provider.dart';
import 'package:chessever/services/fide_photo_service.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:chessever/widgets/player_initials_avatar.dart';
import 'package:chessever/desktop/widgets/desktop_spinner.dart';
import 'package:chessever/desktop/widgets/motion_translate.dart';

/// Favorites pane built on the same Supabase-backed providers the mobile
/// Favorites entry uses.
///
/// The desktop presentation keeps the mobile tab contract — Favorites,
/// Games, Players — but adapts each surface for desktop scanning. The
/// Favorites tab keeps the two-column event/player overview, Games uses
/// live desktop cards, and Players exposes the global player search.
///
/// Motion is sourced exclusively from [DesktopMotion] / [DesktopSprings]:
/// `PressableScale` springs handle hover/press feedback, count chips spring
/// when the underlying list changes, and tile entry uses a stagger so the
/// content lands in waves rather than as a single block.
class FavoritesPane extends HookConsumerWidget {
  const FavoritesPane({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selectedMode = ref.watch(selectedFavoritesModeProvider);
    final searchFocus = {
      FavoritesScreenMode.favorites: useFocusNode(
        debugLabel: 'favorites-players',
      ),
      FavoritesScreenMode.games: useFocusNode(debugLabel: 'favorites-games'),
      FavoritesScreenMode.players: useFocusNode(
        debugLabel: 'favorites-world-players',
      ),
    };

    // The Favorites tab's filter lives here: its field is in the header and
    // its list in the body. Coming back to the tab starts unfiltered, as
    // before.
    final favoritePlayersQuery = useValueNotifier<String>('');

    void selectMode(FavoritesScreenMode mode) {
      if (mode == FavoritesScreenMode.favorites &&
          selectedMode != FavoritesScreenMode.favorites) {
        favoritePlayersQuery.value = '';
      }
      ref.read(selectedFavoritesModeProvider.notifier).update((_) => mode);
    }

    // The title row, the tab's search and the player filter strip fold away
    // while the list scrolls (Home's collapse); the bar keeps the title, the
    // tabs, Live first and Filters on Games, and a search button.
    return Container(
      color: kBackgroundColor,
      child: CollapsingHeaderLayout(
        resetKey: selectedMode,
        collapsedBar: _FavoritesCollapsedBar(
          selectedMode: selectedMode,
          onModeChanged: selectMode,
          searchFocus: searchFocus[selectedMode]!,
          searchHint: _favoritesSearchHint(selectedMode),
        ),
        header: Padding(
          padding: const EdgeInsets.fromLTRB(24, 24, 24, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              // The Games controls sit right after the title, so the list
              // starts one row higher. A narrow pane wraps the tabs, then the
              // controls, onto their own lines instead of overflowing.
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 16,
                runSpacing: 8,
                children: [
                  Wrap(
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 20,
                    runSpacing: 8,
                    children: [
                      const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.favorite_rounded,
                            size: 18,
                            color: kRedColor,
                          ),
                          SizedBox(width: 10),
                          Text(
                            'Favorites',
                            style: TextStyle(
                              color: kWhiteColor,
                              fontSize: 18,
                              fontWeight: FontWeight.w800,
                              height: 1,
                            ),
                          ),
                        ],
                      ),
                      if (selectedMode == FavoritesScreenMode.games)
                        const _FavoritesGamesControls(),
                    ],
                  ),
                  _FavoritesModeTabs(
                    selected: selectedMode,
                    onChanged: selectMode,
                  ),
                ],
              ),
              const SizedBox(height: 16),
              // Each tab keeps its own search (and focus node), switched with
              // the same fade as the list below it.
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 180),
                switchInCurve: Curves.easeOutCubic,
                switchOutCurve: Curves.easeInCubic,
                layoutBuilder:
                    (current, previous) => Stack(
                      alignment: Alignment.topCenter,
                      fit: StackFit.passthrough,
                      children: [...previous, if (current != null) current],
                    ),
                child: switch (selectedMode) {
                  FavoritesScreenMode.favorites => _FavoritePlayersSearch(
                    key: const ValueKey('favorite-players-search'),
                    focusNode: searchFocus[FavoritesScreenMode.favorites]!,
                    query: favoritePlayersQuery,
                  ),
                  FavoritesScreenMode.games => _FavoritesGamesSearch(
                    key: const ValueKey('games-search'),
                    focusNode: searchFocus[FavoritesScreenMode.games]!,
                  ),
                  FavoritesScreenMode.players => _WorldPlayersSearch(
                    key: const ValueKey('players-search'),
                    focusNode: searchFocus[FavoritesScreenMode.players]!,
                  ),
                },
              ),
              const SizedBox(height: 12),
            ],
          ),
        ),
        body: Padding(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 180),
            switchInCurve: Curves.easeOutCubic,
            switchOutCurve: Curves.easeInCubic,
            child: switch (selectedMode) {
              FavoritesScreenMode.favorites => _FavoritePlayersListTab(
                key: const ValueKey('favorite-players'),
                query: favoritePlayersQuery,
              ),
              FavoritesScreenMode.games => const _FavoritesGamesTab(
                key: ValueKey('games'),
              ),
              FavoritesScreenMode.players => const _WorldPlayersTab(
                key: ValueKey('players'),
              ),
            },
          ),
        ),
      ),
    );
  }
}

String _favoritesSearchHint(FavoritesScreenMode mode) => switch (mode) {
  FavoritesScreenMode.favorites => 'Filter favorited players',
  FavoritesScreenMode.games => 'Search favorite games by player',
  FavoritesScreenMode.players => 'Search all players',
};

/// The Favorites / Games / Players switch, used by the header and (as a
/// second instance) by the folded bar.
class _FavoritesModeTabs extends StatelessWidget {
  const _FavoritesModeTabs({required this.selected, required this.onChanged});

  final FavoritesScreenMode selected;
  final ValueChanged<FavoritesScreenMode> onChanged;

  @override
  Widget build(BuildContext context) {
    return DesktopSegmentedTabs<FavoritesScreenMode>(
      selected: selected,
      onChanged: onChanged,
      tabs: const [
        DesktopSegmentedTab(
          value: FavoritesScreenMode.favorites,
          label: 'Favorites',
          icon: Icons.favorite_rounded,
        ),
        DesktopSegmentedTab(
          value: FavoritesScreenMode.games,
          label: 'Games',
          icon: Icons.grid_4x4_outlined,
        ),
        DesktopSegmentedTab(
          value: FavoritesScreenMode.players,
          label: 'Players',
          icon: Icons.person_search_rounded,
        ),
      ],
    );
  }
}

/// What stays while the Favorites header is folded: the title, the tabs,
/// Live first and Filters on the Games tab, and search.
class _FavoritesCollapsedBar extends StatelessWidget {
  const _FavoritesCollapsedBar({
    required this.selectedMode,
    required this.onModeChanged,
    required this.searchFocus,
    required this.searchHint,
  });

  final FavoritesScreenMode selectedMode;
  final ValueChanged<FavoritesScreenMode> onModeChanged;
  final FocusNode searchFocus;
  final String searchHint;

  @override
  Widget build(BuildContext context) {
    return CollapsedHeaderBar(
      title: 'Favorites',
      revealLabel: 'Show favorites header',
      leading: const Icon(Icons.favorite_rounded, size: 18, color: kRedColor),
      navigation: _FavoritesModeTabs(
        selected: selectedMode,
        onChanged: onModeChanged,
      ),
      titleMaxWidth: 200,
      trailingMinWidth: 900,
      trailing: [
        if (selectedMode == FavoritesScreenMode.games)
          const _FavoritesGamesBarControls(),
      ],
      searchFocus: searchFocus,
      searchTooltip: searchHint,
    );
  }
}

/// Live first and Filters for the folded bar: fresh instances of the title
/// row's controls (their keys stay on the header's copies).
class _FavoritesGamesBarControls extends ConsumerWidget {
  const _FavoritesGamesBarControls();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(favoritesCombinedGamesProvider);
    final liveFirst = ref.watch(
      gameListLiveFirstProvider(GameListLiveFirstSurface.favorites),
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
                surface: GameListLiveFirstSurface.favorites,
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
                .read(favoritesCombinedGamesProvider.notifier)
                .applyFilter(result);
          },
        ),
      ],
    );
  }
}

/// First tab inside the Favorites pane — a flat list of favourited players.
///
/// Earlier this tab carried favourited events; that view never matched the
/// way the user actually scans favourites (they reach for *who* they're
/// following, not *what* tournament). Events stay reachable from the
/// Tournaments pane's star; this surface is reserved for the player list
/// + one-tap heart unfavourite so the user can curate without leaving the
/// pane.
class _FavoritePlayersListTab extends HookConsumerWidget {
  const _FavoritePlayersListTab({super.key, required this.query});

  final ValueNotifier<String> query;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final favoritesAsync = ref.watch(favoritePlayersNotifierProvider);
    final q = useValueListenable(query).trim().toLowerCase();

    return SizedBox.expand(
      child: favoritesAsync.when(
        loading: () => const _PaneLoading(),
        error:
            (e, _) => _PaneMessage(
              icon: Icons.error_outline_rounded,
              title: 'Could not load favorite players',
              message: '$e',
              tone: _PaneMessageTone.error,
            ),
        data: (state) {
          final players =
              q.isEmpty
                  ? state.players
                  : state.players
                      .where((p) => p.name.toLowerCase().contains(q))
                      .toList(growable: false);
          if (players.isEmpty) {
            return _PaneMessage(
              icon:
                  q.isEmpty
                      ? Icons.person_add_alt_rounded
                      : Icons.search_off_rounded,
              title:
                  q.isEmpty
                      ? 'No favorite players yet'
                      : 'No players match your filter',
              message:
                  q.isEmpty
                      ? 'Click the heart on any player to follow them.'
                      : 'Try another name.',
            );
          }
          return _FavoritePlayersList(players: players);
        },
      ),
    );
  }
}

/// The Favorites tab's filter field, carried in the folding header.
class _FavoritePlayersSearch extends HookWidget {
  const _FavoritePlayersSearch({
    super.key,
    required this.focusNode,
    required this.query,
  });

  final FocusNode focusNode;
  final ValueNotifier<String> query;

  @override
  Widget build(BuildContext context) {
    final searchController = useTextEditingController(text: query.value);
    return DesktopSearchField(
      controller: searchController,
      focusNode: focusNode,
      hintText: _favoritesSearchHint(FavoritesScreenMode.favorites),
      onChanged: (v) => query.value = v,
      onClear: () => query.value = '',
    );
  }
}

class _FavoritePlayersList extends StatelessWidget {
  const _FavoritePlayersList({required this.players});

  final List<PlayerStandingModel> players;

  @override
  Widget build(BuildContext context) {
    return DesktopScrollHost(
      child: ListView.builder(
        physics: const DesktopScrollPhysics(),
        padding: const EdgeInsets.only(bottom: 24),
        itemCount: players.length,
        itemBuilder: (context, i) {
          return Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: _PlayerTile(player: players[i], isFavorite: true),
          );
        },
      ),
    );
  }
}

/// Live first, Classical, Filters and the card layout for the Games tab,
/// carried next to the pane title.
class _FavoritesGamesControls extends ConsumerWidget {
  const _FavoritesGamesControls();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(favoritesCombinedGamesProvider);
    final liveFirst = ref.watch(
      gameListLiveFirstProvider(GameListLiveFirstSurface.favorites),
    );
    final classicalOnly =
        state.filter.timeControl == GameTimeControlFilter.classical;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        DesktopLiveFirstButton(
          key: const ValueKey<String>('favorites-live-first'),
          pressed: liveFirst,
          onPress:
              () => pressGameListLiveFirst(
                context: context,
                ref: ref,
                surface: GameListLiveFirstSurface.favorites,
                games: state.filteredGames,
              ),
        ),
        const SizedBox(width: 8),
        DesktopClassicalOnlyButton(
          key: const ValueKey<String>('favorites-classical-only'),
          pressed: classicalOnly,
          onPress:
              () => ref
                  .read(favoritesCombinedGamesProvider.notifier)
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
                .read(favoritesCombinedGamesProvider.notifier)
                .applyFilter(result);
          },
        ),
        const SizedBox(width: 12),
        const GameViewModeToggle(),
      ],
    );
  }
}

/// The Games tab's search and favorite-player filter strip, carried in the
/// folding header.
class _FavoritesGamesSearch extends HookConsumerWidget {
  const _FavoritesGamesSearch({super.key, required this.focusNode});

  final FocusNode focusNode;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(favoritesCombinedGamesProvider);
    final favoritePlayersAsync = ref.watch(favoritePlayersNotifierProvider);
    final favoritePlayers = favoritePlayersAsync.valueOrNull?.players ?? [];
    final searchController = useTextEditingController(text: state.searchQuery);
    final debounceTimer = useRef<Timer?>(null);

    useEffect(() {
      return () => debounceTimer.value?.cancel();
    }, const []);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Expanded(
              child: DesktopSearchField(
                controller: searchController,
                focusNode: focusNode,
                hintText: _favoritesSearchHint(FavoritesScreenMode.games),
                onChanged: (value) {
                  debounceTimer.value?.cancel();
                  debounceTimer.value = Timer(
                    const Duration(milliseconds: 300),
                    () {
                      final notifier = ref.read(
                        favoritesCombinedGamesProvider.notifier,
                      );
                      if (value.trim().isEmpty) {
                        notifier.clearSearch();
                      } else {
                        notifier.searchGames(value);
                      }
                    },
                  );
                },
                onClear: () {
                  debounceTimer.value?.cancel();
                  ref
                      .read(favoritesCombinedGamesProvider.notifier)
                      .clearSearch();
                },
              ),
            ),
          ],
        ),
        if (favoritePlayers.length > 1 && !state.isSearching) ...[
          const SizedBox(height: 10),
          _FavoritePlayerFilterStrip(
            players: favoritePlayers,
            selectedFideIds: state.selectedFideIds,
            onToggle:
                (fideId) => ref
                    .read(favoritesCombinedGamesProvider.notifier)
                    .togglePlayerFilter(fideId),
            onClear:
                () =>
                    ref
                        .read(favoritesCombinedGamesProvider.notifier)
                        .clearPlayerFilters(),
          ),
        ],
      ],
    );
  }
}

class _FavoritesGamesTab extends ConsumerWidget {
  const _FavoritesGamesTab({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(favoritesCombinedGamesProvider);

    ref.listen(favoritePlayersNotifierProvider, (prev, next) {
      final prevCount = prev?.valueOrNull?.players.length ?? 0;
      final nextCount = next.valueOrNull?.players.length ?? 0;
      if (prevCount != nextCount) {
        Future.microtask(
          () =>
              ref.read(favoritesCombinedGamesProvider.notifier).refreshGames(),
        );
      }
    });

    final games = state.filteredGames;
    return SizedBox.expand(
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 180),
        switchInCurve: Curves.easeOutCubic,
        switchOutCurve: Curves.easeInCubic,
        child:
            state.isLoading && state.games.isEmpty
                ? const _PaneLoading(key: ValueKey('loading'))
                : state.error != null && state.games.isEmpty
                ? _PaneMessage(
                  key: const ValueKey('error'),
                  icon: Icons.error_outline_rounded,
                  title: 'Could not load favorite games',
                  message: state.error!,
                  tone: _PaneMessageTone.error,
                )
                : games.isEmpty
                ? _PaneMessage(
                  key: const ValueKey('empty'),
                  icon:
                      state.filter.hasActiveFilters
                          ? Icons.filter_alt_off_outlined
                          : state.isSearching
                          ? Icons.search_off_rounded
                          : Icons.grid_4x4_outlined,
                  title:
                      state.filter.hasActiveFilters
                          ? 'No games match your filters'
                          : state.isSearching
                          ? 'No games match your search'
                          : 'No favorite games yet',
                  message:
                      state.filter.hasActiveFilters
                          ? 'Clear or relax the active filters.'
                          : state.isSearching
                          ? 'Try another player name.'
                          : 'Add favorite players to build this feed.',
                  action:
                      state.filter.hasActiveFilters
                          ? ClearDesktopGameFiltersButton(
                            onPress:
                                () =>
                                    ref
                                        .read(
                                          favoritesCombinedGamesProvider
                                              .notifier,
                                        )
                                        .clearFilter(),
                          )
                          : null,
                )
                : _FavoritesGamesList(
                  key: const ValueKey('list'),
                  games: games,
                  liveFirst: ref.watch(
                    gameListLiveFirstProvider(
                      GameListLiveFirstSurface.favorites,
                    ),
                  ),
                  hasMore: state.hasMore,
                  isLoading: state.isLoading,
                  onLoadMore: () {
                    final notifier = ref.read(
                      favoritesCombinedGamesProvider.notifier,
                    );
                    if (state.isSearching) {
                      notifier.loadMoreSearchResults();
                    } else {
                      notifier.loadMoreGames();
                    }
                  },
                ),
      ),
    );
  }
}

class _FavoritesGamesList extends ConsumerStatefulWidget {
  const _FavoritesGamesList({
    super.key,
    required this.games,
    this.liveFirst = false,
    required this.hasMore,
    required this.isLoading,
    required this.onLoadMore,
  });

  final List<GamesTourModel> games;

  /// Lifts the games in play to the top of their day.
  final bool liveFirst;
  final bool hasMore;
  final bool isLoading;
  final VoidCallback onLoadMore;

  @override
  ConsumerState<_FavoritesGamesList> createState() =>
      _FavoritesGamesListState();
}

class _FavoritesGamesListState extends ConsumerState<_FavoritesGamesList>
    with LiveCardsScrollPause<_FavoritesGamesList> {
  final ScrollController _scrollController = DesktopScrollController();
  final Set<String> _collapsedGroups = <String>{};
  // On-screen column count of the compact/list flow, stashed from its layout
  // pass so ArrowUp/ArrowDown travel whole rows instead of single cards.
  int _keyboardColumns = 1;

  @override
  String get liveCardsPauseReason => 'desktop_favorites_scroll';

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
    final groups = buildDesktopGameDateGroups(
      widget.games,
      liveFirst: widget.liveFirst,
    );
    final keyboardGroups = [
      for (final group in groups)
        DesktopGameKeyboardGroup(
          id: group.key,
          games: group.games,
          expanded: !_collapsedGroups.contains(group.key),
        ),
    ];
    void toggleGroup(String groupId) {
      setState(() {
        if (!_collapsedGroups.remove(groupId)) {
          _collapsedGroups.add(groupId);
        }
      });
    }

    const cardStreamingEnabled = true;
    if (layout == DesktopCardLayout.grid) {
      // Compute column count first so PageUp/PageDown can stride by a full
      // page (~3 rows of `columns` cards) — `pageStride: 9` was hardcoded to
      // an assumed 3×3 grid and broke on every other window width.
      // Rebuilds only when the column count changes, not on every resize
      // frame; the grid itself still re-lays out at the new width.
      return BucketedLayoutBuilder<int>(
        bucket:
            (constraints) => DesktopGameCardsFlow.columnCountForWidth(
              DesktopCardLayout.grid,
              constraints.maxWidth,
            ),
        builder: (context, columns) {
          return DesktopGroupedGameKeyboardFocus(
            scopeId: 'favorites-games',
            groups: keyboardGroups,
            scrollController: _scrollController,
            resolveColumnCount: (_) => columns,
            onActivateGroup: toggleGroup,
            onActivateGame:
                (game) => _openFavoriteGame(ref, game, widget.games),
            builder: (
              context,
              selection,
              selectGroup,
              selectGame,
              keyForGroup,
              keyForGame,
            ) {
              return CustomScrollView(
                controller: _scrollController,
                physics: const DesktopScrollPhysics(),
                slivers: [
                  for (
                    var groupIndex = 0;
                    groupIndex < groups.length;
                    groupIndex++
                  ) ...[
                    SliverPadding(
                      padding: EdgeInsets.only(
                        top: groupIndex == 0 ? 0 : 16,
                        bottom: 8,
                      ),
                      sliver: SliverToBoxAdapter(
                        child: DesktopGroupedGameKeyboardHeader(
                          itemKey: keyForGroup(groups[groupIndex].key),
                          groupId: groups[groupIndex].key,
                          onSelect: selectGroup,
                          child: DesktopDateGroupCard(
                            label: groups[groupIndex].label,
                            gameCount: groups[groupIndex].games.length,
                            collapsed: _collapsedGroups.contains(
                              groups[groupIndex].key,
                            ),
                            selected:
                                selection?.isGroup == true &&
                                selection?.groupId == groups[groupIndex].key,
                            onToggle: () => toggleGroup(groups[groupIndex].key),
                          ),
                        ),
                      ),
                    ),
                    if (!_collapsedGroups.contains(groups[groupIndex].key))
                      SliverGrid(
                        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: columns,
                          mainAxisSpacing: 8,
                          crossAxisSpacing: 8,
                          childAspectRatio: 0.95,
                        ),
                        delegate: SliverChildBuilderDelegate(
                          (context, i) {
                            final game = groups[groupIndex].games[i];
                            return DesktopGroupedGameKeyboardItem(
                              itemKey: keyForGame(
                                groups[groupIndex].key,
                                game.gameId,
                              ),
                              groupId: groups[groupIndex].key,
                              gameId: game.gameId,
                              onSelect: selectGame,
                              child: _FavoriteLiveGameCard(
                                game: game,
                                layout: DesktopCardLayout.grid,
                                allGames: widget.games,
                                selected:
                                    selection?.groupId ==
                                        groups[groupIndex].key &&
                                    selection?.gameId == game.gameId,
                                streamEnabled: cardStreamingEnabled,
                              ),
                            );
                          },
                          childCount: groups[groupIndex].games.length,
                          addAutomaticKeepAlives: false,
                        ),
                      ),
                  ],
                  if (widget.isLoading)
                    const SliverToBoxAdapter(child: _InlineLoader()),
                  const SliverToBoxAdapter(child: SizedBox(height: 24)),
                ],
              );
            },
          );
        },
      );
    }

    return DesktopGroupedGameKeyboardFocus(
      scopeId: 'favorites-games',
      groups: keyboardGroups,
      scrollController: _scrollController,
      resolveColumnCount: (_) => _keyboardColumns,
      onActivateGroup: toggleGroup,
      onActivateGame: (game) => _openFavoriteGame(ref, game, widget.games),
      builder: (
        context,
        selection,
        selectGroup,
        selectGame,
        keyForGroup,
        keyForGame,
      ) {
        return CustomScrollView(
          controller: _scrollController,
          physics: const DesktopScrollPhysics(),
          slivers: [
            for (
              var groupIndex = 0;
              groupIndex < groups.length;
              groupIndex++
            ) ...[
              SliverPadding(
                padding: EdgeInsets.only(
                  top: groupIndex == 0 ? 0 : 16,
                  bottom: 8,
                ),
                sliver: SliverToBoxAdapter(
                  child: DesktopGroupedGameKeyboardHeader(
                    itemKey: keyForGroup(groups[groupIndex].key),
                    groupId: groups[groupIndex].key,
                    onSelect: selectGroup,
                    child: DesktopDateGroupCard(
                      label: groups[groupIndex].label,
                      gameCount: groups[groupIndex].games.length,
                      collapsed: _collapsedGroups.contains(
                        groups[groupIndex].key,
                      ),
                      selected:
                          selection?.isGroup == true &&
                          selection?.groupId == groups[groupIndex].key,
                      onToggle: () => toggleGroup(groups[groupIndex].key),
                    ),
                  ),
                ),
              ),
              if (!_collapsedGroups.contains(groups[groupIndex].key))
                DesktopGameCardsSliverFlow(
                  layout: layout,
                  onColumnsResolved: (c) => _keyboardColumns = c,
                  itemCount: groups[groupIndex].games.length,
                  itemBuilder: (context, i) {
                    final game = groups[groupIndex].games[i];
                    return DesktopGroupedGameKeyboardItem(
                      itemKey: keyForGame(groups[groupIndex].key, game.gameId),
                      groupId: groups[groupIndex].key,
                      gameId: game.gameId,
                      onSelect: selectGame,
                      child: _FavoriteLiveGameCard(
                        game: game,
                        layout: layout,
                        allGames: widget.games,
                        selected:
                            selection?.groupId == groups[groupIndex].key &&
                            selection?.gameId == game.gameId,
                        streamEnabled: cardStreamingEnabled,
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

void _openFavoriteGame(
  WidgetRef ref,
  GamesTourModel game,
  List<GamesTourModel> allGames,
) {
  openTournamentGameTab(
    ref,
    game,
    'Favorites',
    eventGames: allGames,
    eventGamesContinuation: const BoardTabGamesContinuation.favorites(),
    viewSource: ChessboardView.favScorecard,
    accessContext: desktopFavoritesFeedAccessContext,
  );
}

class _FavoriteLiveGameCard extends ConsumerWidget {
  const _FavoriteLiveGameCard({
    required this.game,
    required this.layout,
    required this.allGames,
    this.selected = false,
    this.streamEnabled = true,
  });

  final GamesTourModel game;
  final DesktopCardLayout layout;
  final bool selected;
  final bool streamEnabled;

  /// Full favorites feed at tap time — handed to [LiveDesktopGameCard] so
  /// the resulting board tab's left rail keeps the favorites context (day-
  /// grouped multi-tournament list) instead of resolving to the tapped
  /// game's single tournament.
  final List<GamesTourModel> allGames;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final streamingEnabled = ref.watch(
      activeTabKindProvider.select((kind) => kind == TabKind.favorites),
    );
    // Visible from its first frame: an on-mount fade ran the card (mini
    // board included) through an offscreen layer.
    return LiveDesktopGameCard(
      game: game,
      tournamentTitle: 'Favorites',
      eventGames: allGames,
      eventGamesContinuation: const BoardTabGamesContinuation.favorites(),
      layout: layout,
      selected: selected,
      viewSource: ChessboardView.favScorecard,
      accessContext: desktopFavoritesFeedAccessContext,
      streamingEnabled: streamingEnabled && streamEnabled,
      allowStockfishFallback: streamEnabled,
    );
  }
}

class _FavoritePlayerFilterStrip extends StatelessWidget {
  const _FavoritePlayerFilterStrip({
    required this.players,
    required this.selectedFideIds,
    required this.onToggle,
    required this.onClear,
  });

  final List<PlayerStandingModel> players;
  final Set<String> selectedFideIds;
  final ValueChanged<String> onToggle;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final filterable = players
        .where((p) => p.fideId != null)
        .toList(growable: false);
    if (filterable.length <= 1) return const SizedBox.shrink();

    return SizedBox(
      height: 38,
      child: DesktopScrollHost(
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          physics: const DesktopScrollPhysics(),
          itemCount: filterable.length + (selectedFideIds.isNotEmpty ? 1 : 0),
          separatorBuilder: (_, _) => const SizedBox(width: 8),
          itemBuilder: (context, index) {
            if (index >= filterable.length) {
              return _PlayerFilterChip(
                label: 'Clear',
                icon: Icons.close_rounded,
                selected: false,
                onTap: onClear,
              );
            }
            final player = filterable[index];
            final fideId = player.fideId!.toString();
            final selected = selectedFideIds.contains(fideId);
            return _PlayerFilterChip(
              label: _shortName(player.name),
              federation: player.countryCode,
              selected: selected,
              onTap: () => onToggle(fideId),
            );
          },
        ),
      ),
    );
  }
}

class _PlayerFilterChip extends StatefulWidget {
  const _PlayerFilterChip({
    required this.label,
    required this.selected,
    required this.onTap,
    this.federation,
    this.icon,
  });

  final String label;
  final String? federation;
  final IconData? icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  State<_PlayerFilterChip> createState() => _PlayerFilterChipState();
}

class _PlayerFilterChipState extends State<_PlayerFilterChip> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final selected = widget.selected;
    return ClickCursor(
      child: MouseRegion(
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 140),
            curve: Curves.easeOutCubic,
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
            decoration: BoxDecoration(
              color:
                  selected
                      ? kRedColor.withValues(alpha: 0.88)
                      : _hovered
                      ? kBlack3Color
                      : kBlack2Color,
              borderRadius: BorderRadius.circular(999),
              border: Border.all(
                color:
                    selected
                        ? kRedColor
                        : _hovered
                        ? kPrimaryColor.withValues(alpha: 0.42)
                        : kDividerColor,
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (widget.icon != null) ...[
                  Icon(widget.icon, color: kWhiteColor70, size: 13),
                  const SizedBox(width: 5),
                ] else if ((widget.federation ?? '').isNotEmpty) ...[
                  FederationFlag(
                    federation: widget.federation!,
                    width: 16,
                    height: 11,
                    borderRadius: BorderRadius.circular(2),
                  ),
                  const SizedBox(width: 6),
                ],
                // The chip always reserves the bold (selected) label width,
                // so selecting a chip never widens it and shoves its
                // neighbours along the row. The label colour eases on the
                // same curve as the fill instead of snapping beside it.
                ConstrainedBox(
                  constraints: BoxConstraints(
                    minWidth: _boldLabelWidth(context, widget.label),
                  ),
                  child: Center(
                    widthFactor: 1,
                    heightFactor: 1,
                    child: TweenAnimationBuilder<Color?>(
                      duration: const Duration(milliseconds: 140),
                      curve: Curves.easeOutCubic,
                      tween: ColorTween(
                        end: selected ? kWhiteColor : kWhiteColor70,
                      ),
                      builder:
                          (context, color, _) => Text(
                            widget.label,
                            style: TextStyle(
                              color: color,
                              fontSize: 11.5,
                              fontWeight:
                                  selected ? FontWeight.w800 : FontWeight.w600,
                            ),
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
  }
}

/// The Players tab's search, carried in the folding header.
class _WorldPlayersSearch extends HookConsumerWidget {
  const _WorldPlayersSearch({super.key, required this.focusNode});

  final FocusNode focusNode;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final searchQuery = ref.watch(
      worldPlayersSearchProvider.select((s) => s.searchQuery),
    );
    final searchController = useTextEditingController(text: searchQuery);
    final debounceTimer = useRef<Timer?>(null);

    useEffect(() {
      return () => debounceTimer.value?.cancel();
    }, const []);

    return DesktopSearchField(
      controller: searchController,
      focusNode: focusNode,
      hintText: _favoritesSearchHint(FavoritesScreenMode.players),
      onChanged: (value) {
        debounceTimer.value?.cancel();
        debounceTimer.value = Timer(const Duration(milliseconds: 350), () {
          ref.read(worldPlayersSearchProvider.notifier).search(value);
        });
      },
      onClear: () {
        debounceTimer.value?.cancel();
        ref.read(worldPlayersSearchProvider.notifier).clearSearch();
      },
    );
  }
}

class _WorldPlayersTab extends ConsumerWidget {
  const _WorldPlayersTab({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(worldPlayersSearchProvider);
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
              ? const _PaneLoading()
              : state.error != null && state.players.isEmpty
              ? _PaneMessage(
                icon: Icons.error_outline_rounded,
                title: 'Could not load players',
                message: state.error!,
                tone: _PaneMessageTone.error,
              )
              : state.players.isEmpty
              ? _PaneMessage(
                icon:
                    state.isSearching
                        ? Icons.search_off_rounded
                        : Icons.person_search_rounded,
                title:
                    state.isSearching
                        ? 'No players match your search'
                        : 'No players found',
                message: 'Try another name or federation.',
              )
              : _WorldPlayersList(
                state: state,
                favoriteIds: favoriteIds,
                favoriteNames: favoriteNames,
              ),
    );
  }
}

class _WorldPlayersList extends ConsumerStatefulWidget {
  const _WorldPlayersList({
    required this.state,
    required this.favoriteIds,
    required this.favoriteNames,
  });

  final WorldPlayersSearchState state;
  final Set<int> favoriteIds;
  final Set<String> favoriteNames;

  @override
  ConsumerState<_WorldPlayersList> createState() => _WorldPlayersListState();
}

class _WorldPlayersListState extends ConsumerState<_WorldPlayersList> {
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
      ref.read(worldPlayersSearchProvider.notifier).loadMore();
    }
  }

  @override
  Widget build(BuildContext context) {
    final players = widget.state.players;
    return ListView.builder(
      controller: _scrollController,
      physics: const DesktopScrollPhysics(),
      padding: const EdgeInsets.only(bottom: 24),
      itemCount: players.length + (widget.state.isLoading ? 1 : 0),
      itemBuilder: (context, i) {
        if (i >= players.length) return const _InlineLoader();
        final player = players[i];
        final favorite =
            (player.fideId != null &&
                widget.favoriteIds.contains(player.fideId)) ||
            widget.favoriteNames.contains(player.name.trim().toLowerCase());
        return Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: _PlayerTile(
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
          ),
        );
      },
    );
  }
}

// =====================================================================
// Player tile — FIDE photo, country flag, title badge, name, rating
// =====================================================================

enum _PlayerContextAction { profile, favorite }

class _PlayerTile extends ConsumerStatefulWidget {
  const _PlayerTile({
    required this.player,
    this.isFavorite = true,
    this.onFavoriteTap,
  });

  final PlayerStandingModel player;
  final bool isFavorite;
  final FutureOr<void> Function()? onFavoriteTap;

  @override
  ConsumerState<_PlayerTile> createState() => _PlayerTileState();
}

class _PlayerTileState extends ConsumerState<_PlayerTile> {
  bool _hovered = false;

  void _open() {
    _openProfile();
  }

  void _openProfile() {
    final p = widget.player;
    openPlayerProfile(
      ref,
      PlayerProfileArgs(
        playerName: p.name,
        fideId: p.fideId,
        title: p.title,
        federation: p.countryCode.trim().isEmpty ? null : p.countryCode.trim(),
        rating: p.score > 0 ? p.score : null,
        gamebasePlayerId: p.gamebasePlayerId,
        memorialSourceIdentity: p.memorialSourceIdentity,
        memorialRouteId: p.memorialRouteId,
      ),
    );
  }

  Future<void> _showContextMenu(Offset position) async {
    final picked = await showDesktopContextMenu<_PlayerContextAction>(
      context: context,
      position: position,
      width: 238,
      entries: [
        const DesktopContextMenuItem(
          value: _PlayerContextAction.profile,
          icon: Icons.person_outline_rounded,
          label: 'Open profile',
        ),
        const DesktopContextMenuDivider(),
        DesktopContextMenuItem(
          value: _PlayerContextAction.favorite,
          icon:
              widget.isFavorite
                  ? Icons.favorite_rounded
                  : Icons.favorite_border_rounded,
          label: widget.isFavorite ? 'Remove from favorites' : 'Add favorite',
          destructive: widget.isFavorite,
        ),
      ],
    );
    if (picked == null || !mounted) return;
    switch (picked) {
      case _PlayerContextAction.profile:
        _openProfile();
      case _PlayerContextAction.favorite:
        await _unfavorite();
    }
  }

  Future<void> _unfavorite() async {
    final custom = widget.onFavoriteTap;
    if (custom != null) {
      await custom();
      return;
    }
    final player = widget.player;
    await setDesktopPlayerFavorite(
      context,
      ref,
      favorite: false,
      playerName: player.name,
      fideId: player.fideId?.toString(),
      memorialSourceIdentity: player.memorialSourceIdentity,
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.player;
    final fed = p.countryCode.trim();
    final hasFed = fed.isNotEmpty && fed.toUpperCase() != 'FID';
    final ratingText = p.score > 0 ? p.score.toString() : null;

    return ClickCursor(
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
          onSecondaryTapDown:
              (details) => unawaited(_showContextMenu(details.globalPosition)),
          child: MotionCard(
            borderRadius: 10,
            // Same 140 ms easeOutCubic as the MotionCard shadow around it.
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 140),
              curve: Curves.easeOutCubic,
              decoration: BoxDecoration(
                color: _hovered ? kBlack3Color : kBlack2Color,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color:
                      _hovered
                          ? kPrimaryColor.withValues(alpha: 0.35)
                          : kDividerColor,
                ),
                // hover/press shadow now owned by MotionCard
              ),
              padding: const EdgeInsets.all(10),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  _PlayerAvatar(player: p, size: 48),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            if (p.title != null && p.title!.isNotEmpty) ...[
                              DesktopPlayerTitleChip(
                                title: p.title!,
                                compact: true,
                              ),
                              const SizedBox(width: 6),
                            ],
                            Expanded(
                              child: Text(
                                p.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: kWhiteColor,
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Row(
                          children: [
                            if (hasFed) ...[
                              _MetaChip(
                                leadingFlag: fed,
                                label: fed.toUpperCase(),
                              ),
                              const SizedBox(width: 6),
                            ],
                            if (ratingText != null)
                              _MetaChip(
                                icon: Icons.equalizer_rounded,
                                label: ratingText,
                              ),
                            if (p.matchScore != null &&
                                p.matchScore!.isNotEmpty) ...[
                              const SizedBox(width: 6),
                              _MetaChip(
                                icon: Icons.scoreboard_outlined,
                                label: p.matchScore!,
                              ),
                            ],
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  _StarToggle(
                    active: widget.isFavorite,
                    onTap: _unfavorite,
                    activeIcon: Icons.favorite_rounded,
                    inactiveIcon: Icons.favorite_border_rounded,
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

class _PlayerAvatar extends StatelessWidget {
  const _PlayerAvatar({required this.player, required this.size});

  final PlayerStandingModel player;
  final double size;

  @override
  Widget build(BuildContext context) {
    final initials = _initials(player.name);
    final fed = player.countryCode.trim();
    final hasFed = fed.isNotEmpty && fed.toUpperCase() != 'FID';

    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned.fill(
            child: FutureBuilder<String?>(
              future: FidePhotoService.getPhotoUrlOrNull(
                player.fideId?.toString(),
              ),
              builder: (context, snap) {
                return PlayerInitialsAvatar(
                  photoUrl: snap.data,
                  initials: initials,
                  size: size,
                  borderRadius: 10,
                  // Title badge is shown next to the name; suppress on the
                  // avatar itself so a 48px tile doesn't double-stamp the
                  // GM/IM glyph.
                );
              },
            ),
          ),
          if (hasFed)
            Positioned(
              right: -2,
              bottom: -2,
              child: Container(
                padding: const EdgeInsets.all(1.5),
                decoration: BoxDecoration(
                  color: kBlack2Color,
                  borderRadius: BorderRadius.circular(4),
                ),
                child: FederationFlag(
                  federation: fed,
                  width: 18,
                  height: 12,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

String _initials(String name) {
  final parts = name.split(',');
  if (parts.length > 1) {
    final last = parts[0].trim();
    final first = parts[1].trim();
    return '${last.isNotEmpty ? last[0] : ''}'
            '${first.isNotEmpty ? first[0] : ''}'
        .toUpperCase();
  }
  final words = name.trim().split(RegExp(r'\s+'));
  return words
      .take(2)
      .map((w) => w.isNotEmpty ? w[0] : '')
      .join()
      .toUpperCase();
}

String _shortName(String fullName) {
  final words = fullName.trim().split(RegExp(r'\s+'));
  if (fullName.contains(',') || words.length > 1) {
    final surname = desktopPlayerSurname(fullName);
    if (surname.isNotEmpty) return surname;
  }
  return fullName.length > 14 ? '${fullName.substring(0, 12)}...' : fullName;
}

// =====================================================================
// Shared bits: meta chip, title pill, star toggle, card chrome, empty
// =====================================================================

class _MetaChip extends StatelessWidget {
  const _MetaChip({this.icon, this.leadingFlag, required this.label});

  final IconData? icon;
  final String? leadingFlag;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: kBlack3Color,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: kDividerColor),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (leadingFlag != null) ...[
            FederationFlag(
              federation: leadingFlag!,
              width: 14,
              height: 10,
              borderRadius: BorderRadius.circular(2),
            ),
            const SizedBox(width: 5),
          ] else if (icon != null) ...[
            Icon(icon, size: 11, color: kWhiteColor70),
            const SizedBox(width: 4),
          ],
          Text(
            label,
            style: const TextStyle(
              color: kWhiteColor70,
              fontSize: 10.5,
              fontWeight: FontWeight.w500,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}

class _StarToggle extends StatefulWidget {
  const _StarToggle({
    required this.active,
    required this.onTap,
    this.activeIcon = Icons.star_rounded,
    this.inactiveIcon = Icons.star_border_rounded,
  });
  final bool active;
  final VoidCallback onTap;
  final IconData activeIcon;
  final IconData inactiveIcon;

  @override
  State<_StarToggle> createState() => _StarToggleState();
}

class _StarToggleState extends State<_StarToggle> {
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
        child: Listener(
          behavior: HitTestBehavior.opaque,
          onPointerDown: (_) => setState(() => _pressed = true),
          onPointerUp: (_) => setState(() => _pressed = false),
          onPointerCancel: (_) => setState(() => _pressed = false),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: widget.onTap,
            child: SingleMotionBuilder(
              value: _pressed ? 0.97 : (_hovered ? 1.02 : 1.0),
              motion: _pressed ? DesktopMotion.tap : DesktopMotion.hover,
              builder:
                  (context, scale, child) =>
                      MotionScale(scale: scale, child: child),
              child: Padding(
                padding: const EdgeInsets.all(6),
                child: Icon(
                  widget.active ? widget.activeIcon : widget.inactiveIcon,
                  size: 18,
                  color: widget.active ? kPrimaryColor : kWhiteColor70,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _InlineLoader extends StatelessWidget {
  const _InlineLoader();

  @override
  Widget build(BuildContext context) {
    return const Padding(
      padding: EdgeInsets.symmetric(vertical: 24),
      child: Center(
        child: SizedBox(
          width: 18,
          height: 18,
          child: DesktopSpinner(
            strokeWidth: 2,
            valueColor: AlwaysStoppedAnimation(kPrimaryColor),
          ),
        ),
      ),
    );
  }
}

class _PaneLoading extends StatelessWidget {
  const _PaneLoading({super.key});

  @override
  Widget build(BuildContext context) {
    return const Center(
      child: SizedBox(
        width: 22,
        height: 22,
        child: DesktopSpinner(
          strokeWidth: 2,
          valueColor: AlwaysStoppedAnimation(kPrimaryColor),
        ),
      ),
    );
  }
}

enum _PaneMessageTone { normal, error }

class _PaneMessage extends StatelessWidget {
  const _PaneMessage({
    super.key,
    required this.icon,
    required this.title,
    required this.message,
    this.tone = _PaneMessageTone.normal,
    this.action,
  });

  final IconData icon;
  final String title;
  final String message;
  final _PaneMessageTone tone;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final accent = tone == _PaneMessageTone.error ? kRedColor : kPrimaryColor;
    return Center(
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
              style: const TextStyle(
                color: kWhiteColor,
                fontSize: 14,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 5),
            Text(
              message,
              textAlign: TextAlign.center,
              style: const TextStyle(color: kLightGreyColor, fontSize: 12),
            ),
            if (action != null) ...[const SizedBox(height: 16), action!],
          ],
        ),
      ),
    ).animate().fadeIn(duration: 240.ms);
  }
}

/// Width of [label] at the bold (selected) weight. Chips reserve it so that
/// toggling selection never widens the chip and reflows its neighbours.
double _boldLabelWidth(BuildContext context, String label) {
  final painter = TextPainter(
    text: TextSpan(
      text: label,
      style: DefaultTextStyle.of(context).style.merge(
        const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800),
      ),
    ),
    maxLines: 1,
    textDirection: Directionality.of(context),
    textScaler: MediaQuery.textScalerOf(context),
  )..layout();
  final width = painter.width.ceilToDouble();
  painter.dispose();
  return width;
}
