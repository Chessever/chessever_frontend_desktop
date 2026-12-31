import 'dart:async';
import 'package:chessever/desktop/widgets/desktop_header_action_button.dart';
import 'package:chessever/desktop/widgets/desktop_drag_strip.dart';
import 'package:chessever/desktop/events/phone_event_layout.dart';
import 'package:chessever/desktop/shell/compact_web_layout.dart';
import 'package:chessever/desktop/widgets/page_scaffold.dart';
import 'package:chessever/desktop/widgets/desktop_compact_player_identity.dart';
import 'package:chessever/desktop/widgets/desktop_scroll_controller.dart';
import 'package:chessever/desktop/services/desktop_player_favorite_actions.dart';

import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:chessever/desktop/state/game_list_live_first.dart';
import 'package:chessever/desktop/widgets/desktop_quick_list_toggles.dart';
import 'package:chessever/widgets/game_filter/game_filter_model.dart';

import 'package:chessever/desktop/state/active_board_game.dart';
import 'package:chessever/desktop/state/desktop_tabs.dart';
import 'package:chessever/desktop/utils/game_date_groups.dart';
import 'package:chessever/desktop/widgets/desktop_game_section_heading.dart';
import 'package:chessever/desktop/widgets/desktop_game_filter_dialog.dart';
import 'package:chessever/desktop/widgets/desktop_game_card.dart';
import 'package:chessever/desktop/widgets/desktop_player_card.dart';
import 'package:chessever/desktop/widgets/favorites/favorite_people.dart';
import 'package:chessever/desktop/widgets/desktop_grouped_game_keyboard_focus.dart';
import 'package:chessever/desktop/widgets/desktop_segmented_tabs.dart';
import 'package:chessever/desktop/widgets/cursor_mode.dart';
import 'package:chessever/desktop/widgets/desktop_search_field.dart';
import 'package:chessever/desktop/widgets/collapsed_header_bar.dart';
import 'package:chessever/desktop/widgets/collapsing_header.dart';
import 'package:chessever/desktop/widgets/game_view_mode_toggle.dart';
import 'package:chessever/desktop/widgets/live_cards_scroll_pause.dart';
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
import 'package:chessever/theme/app_theme.dart';
import 'package:chessever/desktop/widgets/desktop_spinner.dart';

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

    // Each tab keeps its own search (and focus node), switched with the same
    // fade as the list below it.
    final search = AnimatedSwitcher(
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
    );
    Widget phoneHeader() {
      Widget inset(Widget child) =>
          Padding(padding: PageGrid.sides(context), child: child);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox(height: 24),
          inset(
            Row(
              children: [
                Icon(
                  Icons.favorite_rounded,
                  size: 20,
                  color: context.chessColors.error,
                ),
                const SizedBox(width: 10),
                Text(
                  'Favorites',
                  style: PageTitleRow.titleStyle.copyWith(
                    color: context.chessColors.foreground,
                  ),
                ),
                if (selectedMode == FavoritesScreenMode.games) ...[
                  const Spacer(),
                  const GameViewModeToggle(),
                ],
              ],
            ),
          ),
          const SizedBox(height: 14),
          inset(
            _FavoritesModeTabs(
              selected: selectedMode,
              onChanged: selectMode,
              expand: true,
            ),
          ),
          if (selectedMode == FavoritesScreenMode.games) ...[
            const SizedBox(height: 10),
            const _FavoritesGamesControls(),
          ],
          const SizedBox(height: 10),
          inset(search),
          if (selectedMode == FavoritesScreenMode.games)
            const _FavoritesPlayerStrip(wide: false),
          const SizedBox(height: 12),
        ],
      );
    }

    // The title row, the tab's search and the player filter strip fold away
    // while the list scrolls (Home's collapse); the bar keeps the title, the
    // tabs, Live first and Filters on Games, and a search button.
    final compact = isCompactWebLayout(context);
    final body = Padding(
      padding: PageGrid.sides(context, bottom: 24),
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
    );
    return Container(
      color: context.chessColors.background,
      child:
          compact
              ? PhoneEventLayout(
                page: selectedMode,
                header: phoneHeader(),
                body: body,
              )
              : CollapsingHeaderLayout(
                resetKey: selectedMode,
                collapsedBar: _FavoritesCollapsedBar(
                  selectedMode: selectedMode,
                  onModeChanged: selectMode,
                  searchFocus: searchFocus[selectedMode]!,
                  searchHint: _favoritesSearchHint(selectedMode),
                ),
                header: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    PageHeader(
                      inset: PageGrid.gutter,
                      title: 'Favorites',
                      leading: Icon(
                        Icons.favorite_rounded,
                        size: 20,
                        color: context.chessColors.error,
                      ),
                      controls: [
                        _FavoritesModeTabs(
                          selected: selectedMode,
                          onChanged: selectMode,
                        ),
                        if (selectedMode == FavoritesScreenMode.games)
                          const _FavoritesGamesControls(),
                      ],
                      search: search,
                    ),
                    if (selectedMode == FavoritesScreenMode.games)
                      const _FavoritesPlayerStrip(wide: true),
                  ],
                ),
                body: body,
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
  const _FavoritesModeTabs({
    required this.selected,
    required this.onChanged,
    this.expand = false,
  });

  final FavoritesScreenMode selected;
  final ValueChanged<FavoritesScreenMode> onChanged;

  /// Fills a phone's width.
  final bool expand;

  @override
  Widget build(BuildContext context) {
    return DesktopSegmentedTabs<FavoritesScreenMode>(
      selected: selected,
      onChanged: onChanged,
      expand: expand,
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
      leading: Icon(
        Icons.favorite_rounded,
        size: 18,
        color: context.chessColors.error,
      ),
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

/// First tab inside the Favorites pane: the followed players and what each of
/// them did ([FavoritePeople]). The plain list stands in when their games
/// cannot be read.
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
          if (state.players.isEmpty) {
            return const _PaneMessage(
              icon: Icons.person_add_alt_rounded,
              title: 'No favorite players yet',
              message: 'Click the heart on any player to follow them.',
            );
          }
          const noMatch = _PaneMessage(
            icon: Icons.search_off_rounded,
            title: 'No players match your filter',
            message: 'Try another name.',
          );
          final matching =
              q.isEmpty
                  ? state.players
                  : state.players
                      .where((p) => p.name.toLowerCase().contains(q))
                      .toList(growable: false);
          return FavoritePeople(
            players: state.players,
            query: q,
            noMatch: noMatch,
            fallback:
                matching.isEmpty
                    ? noMatch
                    : _FavoritePlayersList(players: matching),
          );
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

class _FavoritePlayersList extends ConsumerWidget {
  const _FavoritePlayersList({required this.players});

  final List<PlayerStandingModel> players;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return DesktopScrollHost(
      child: CustomScrollView(
        physics: const DesktopScrollPhysics(),
        slivers: [
          DesktopPlayerCardSliverGrid(
            itemCount: players.length,
            itemBuilder: (context, i) {
              final player = players[i];
              return DesktopPlayerCard(
                player: player,
                isFavorite: true,
                onFavoriteTap:
                    () => setDesktopPlayerFavorite(
                      context,
                      ref,
                      favorite: false,
                      playerName: player.name,
                      fideId: player.fideId?.toString(),
                      memorialSourceIdentity: player.memorialSourceIdentity,
                    ),
              );
            },
          ),
          const SliverToBoxAdapter(child: SizedBox(height: 24)),
        ],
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
    final row = Row(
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
        // A phone has it beside the title.
        if (!isCompactWebLayout(context)) ...[
          const SizedBox(width: 12),
          const GameViewModeToggle(),
        ],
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

/// The Games tab's search and favorite-player filter strip, carried in the
/// folding header.
class _FavoritesGamesSearch extends HookConsumerWidget {
  const _FavoritesGamesSearch({super.key, required this.focusNode});

  final FocusNode focusNode;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(favoritesCombinedGamesProvider);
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
      ],
    );
  }
}

/// The favorite players as a line of faces: pressing one keeps that player's
/// games. A line of its own on every width; inside the toolbar's search slot
/// it was cut to one control's height.
class _FavoritesPlayerStrip extends ConsumerWidget {
  const _FavoritesPlayerStrip({required this.wide});

  final bool wide;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(favoritesCombinedGamesProvider);
    final players =
        ref.watch(favoritePlayersNotifierProvider).valueOrNull?.players ??
        const <PlayerStandingModel>[];
    if (state.isSearching ||
        players.where((p) => p.fideId != null).length <= 1) {
      return const SizedBox.shrink();
    }
    final notifier = ref.read(favoritesCombinedGamesProvider.notifier);
    return Padding(
      padding:
          wide
              ? const EdgeInsets.only(bottom: PageGrid.space4)
              : const EdgeInsets.only(top: 10),
      child: _FavoritePlayerFilterStrip(
        players: players,
        selectedFideIds: state.selectedFideIds,
        onToggle: notifier.togglePlayerFilter,
        onClear: notifier.clearPlayerFilters,
      ),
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
  // Follow the number of columns resolved by the current layout.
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
    return DesktopGroupedGameKeyboardFocus(
      scopeId: 'favorites-games',
      groups: [
        for (final group in groups)
          DesktopGameKeyboardGroup(id: group.key, games: group.games),
      ],
      selectableHeaders: false,
      scrollController: _scrollController,
      resolveColumnCount: (_) => _keyboardColumns,
      onActivateGame: (game) => _openFavoriteGame(ref, game, widget.games),
      builder: (context, selection, _, selectGame, keyForGroup, keyForGame) {
        return CustomScrollView(
          controller: _scrollController,
          physics: const DesktopScrollPhysics(),
          slivers: [
            for (final (groupIndex, group) in groups.indexed) ...[
              SliverPadding(
                padding: EdgeInsets.only(
                  top: groupIndex == 0 ? 0 : 16,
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
                    child: _FavoriteLiveGameCard(
                      game: game,
                      layout: layout,
                      allGames: widget.games,
                      selected:
                          !isCompactWebLayout(context) &&
                          selection?.groupId == group.key &&
                          selection?.gameId == game.gameId,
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
  });

  final GamesTourModel game;
  final DesktopCardLayout layout;
  final bool selected;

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
      streamingEnabled: streamingEnabled,
      allowStockfishFallback: true,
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

    return LayoutBuilder(
      builder:
          (context, constraints) => DesktopDragStrip(
            height: 38,
            gap: stripGap(
              room: constraints.maxWidth,
              widths: [
                for (final player in filterable)
                  _PlayerFilterChip.widthFor(context, _shortName(player.name)),
              ],
              gap: 8,
              inset: PageGrid.sides(context).left,
            ),
            itemCount: filterable.length + (selectedFideIds.isNotEmpty ? 1 : 0),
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
                player: player,
                selected: selected,
                onTap: () => onToggle(fideId),
              );
            },
          ),
    );
  }
}

class _PlayerFilterChip extends StatefulWidget {
  const _PlayerFilterChip({
    required this.label,
    required this.selected,
    required this.onTap,
    this.player,
    this.icon,
  });

  /// A player's chip: its edges, the face, the gap and the name.
  static double widthFor(BuildContext context, String label) =>
      2 + 4 + 28 + 8 + _boldLabelWidth(context, label) + 13;

  final String label;

  /// Whose face the chip shows.
  final PlayerStandingModel? player;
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
            padding: EdgeInsets.only(
              left: widget.player == null ? 10 : 4,
              right: 13,
            ),
            decoration: BoxDecoration(
              color:
                  selected
                      ? context.chessColors.accent.withValues(alpha: 0.16)
                      : _hovered
                      ? context.chessColors.hover
                      : context.chessColors.panel,
              borderRadius: BorderRadius.circular(999),
              border: Border.all(
                color:
                    selected
                        ? context.chessColors.accent
                        : _hovered
                        ? context.chessColors.accent.withValues(alpha: 0.42)
                        : context.chessColors.divider,
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (widget.icon != null) ...[
                  Icon(
                    widget.icon,
                    color: context.chessColors.secondary,
                    size: 13,
                  ),
                  const SizedBox(width: 5),
                ] else if (widget.player case final player?) ...[
                  DesktopPlayerPhoto(player: player, size: 28),
                  const SizedBox(width: 8),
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
                        end:
                            selected
                                ? context.chessColors.foreground
                                : context.chessColors.secondary,
                      ),
                      builder:
                          (context, color, _) => Text(
                            widget.label,
                            style: TextStyle(
                              color: color,
                              fontSize: 13,
                              fontWeight:
                                  selected ? FontWeight.w700 : FontWeight.w500,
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
                message: 'Try again in a moment.',
                tone: _PaneMessageTone.error,
                action: DesktopHeaderActionButton(
                  label: 'Retry',
                  icon: Icons.refresh_rounded,
                  onPress:
                      () =>
                          ref.read(worldPlayersSearchProvider.notifier).retry(),
                ),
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
    return CustomScrollView(
      controller: _scrollController,
      physics: const DesktopScrollPhysics(),
      slivers: [
        DesktopPlayerCardSliverGrid(
          itemCount: players.length,
          itemBuilder: (context, i) {
            final player = players[i];
            final favorite =
                (player.fideId != null &&
                    widget.favoriteIds.contains(player.fideId)) ||
                widget.favoriteNames.contains(player.name.trim().toLowerCase());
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
        if (widget.state.isLoading)
          const SliverToBoxAdapter(child: _InlineLoader()),
        const SliverToBoxAdapter(child: SizedBox(height: 24)),
      ],
    );
  }
}

String _shortName(String fullName) {
  final words = fullName.trim().split(RegExp(r'\s+'));
  if (fullName.contains(',') || words.length > 1) {
    final surname = desktopPlayerSurname(fullName);
    if (surname.isNotEmpty) return surname;
  }
  return fullName.length > 14 ? '${fullName.substring(0, 12)}...' : fullName;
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

class _PaneLoading extends StatelessWidget {
  const _PaneLoading({super.key});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: SizedBox(
        width: 22,
        height: 22,
        child: DesktopSpinner(
          strokeWidth: 2,
          valueColor: AlwaysStoppedAnimation(context.chessColors.accent),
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
    final accent =
        tone == _PaneMessageTone.error
            ? context.chessColors.error
            : context.chessColors.accent;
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
              style: TextStyle(color: context.chessColors.muted, fontSize: 12),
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
      style: DefaultTextStyle.of(
        context,
      ).style.merge(const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
    ),
    maxLines: 1,
    textDirection: Directionality.of(context),
    textScaler: MediaQuery.textScalerOf(context),
  )..layout();
  final width = painter.width.ceilToDouble();
  painter.dispose();
  return width;
}
