import 'dart:async';

import 'package:flutter/material.dart';
import 'package:forui/forui.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/widgets/page_scaffold.dart';
import 'package:chessever/desktop/auth/desktop_access_admission.dart';
import 'package:chessever/desktop/auth/desktop_access_context.dart';
import 'package:chessever/desktop/auth/desktop_access_policy.dart';
import 'package:chessever/desktop/auth/desktop_access_providers.dart';
import 'package:chessever/desktop/head_to_head/versus_matchup.dart';
import 'package:chessever/desktop/head_to_head/versus_models.dart';
import 'package:chessever/desktop/head_to_head/versus_picker_dialog.dart';
import 'package:chessever/desktop/head_to_head/versus_provider.dart';
import 'package:chessever/desktop/head_to_head/versus_words.dart';
import 'package:chessever/desktop/state/desktop_tabs.dart';
import 'package:chessever/desktop/shell/compact_web_layout.dart';
import 'package:chessever/desktop/widgets/desktop_game_card.dart';
import 'package:chessever/desktop/widgets/desktop_game_filter_dialog.dart';
import 'package:chessever/desktop/widgets/desktop_game_keyboard_focus.dart';
import 'package:chessever/desktop/widgets/desktop_keyboard_action.dart';
import 'package:chessever/desktop/widgets/desktop_scroll_controller.dart';
import 'package:chessever/desktop/widgets/desktop_search_field.dart';
import 'package:chessever/desktop/widgets/desktop_spinner.dart';
import 'package:chessever/desktop/widgets/desktop_toolbar_pill_button.dart';
import 'package:chessever/desktop/widgets/desktop_tooltip.dart';
import 'package:chessever/desktop/widgets/game_view_mode_toggle.dart';
import 'package:chessever/desktop/widgets/live_cards_scroll_pause.dart';
import 'package:chessever/desktop/widgets/spring_scroll_physics.dart';
import 'package:chessever/desktop/widgets/tournament_games_view.dart'
    show LiveDesktopGameCard, openTournamentGameTab;
import 'package:chessever/screens/chessboard/provider/chess_board_screen_provider_new.dart'
    show ChessboardView;
import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever/screens/tour_detail/games_tour/providers/games_list_view_mode_provider.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:chessever/utils/event_title.dart';
import 'package:chessever/widgets/game_filter/game_filter_model.dart';

/// Distance from the end at which the next country page is asked for.
const double _kLoadAheadExtent = 900;

/// Below this pane width the toolbar takes two rows and the matchup sides
/// shrink their portraits.
const double _kNarrowBelow = 720;

/// Players only, as on the phone: scores of countries miss too many games to
/// be shown. The country half of the models and the reads has no way in.
const VersusKind _kKind = VersusKind.players;

/// What reading a matchup asks of the access policy.
const DesktopAccessContext kHeadToHeadAccessContext = DesktopAccessContext(
  feature: DesktopFeature.headToHead,
  action: DesktopAction.openContent,
  origin: DesktopDiscoveryOrigin.gamebase,
);

/// Discovery › Head to Head: the score of two players, with the games behind
/// that score listed under it. The phone's Versus screen on desktop and in
/// the browser build.
///
/// Picking the two sides is free. Their score and games are Premium; the
/// paywall is asked once the second side completes the pair, and again from
/// the Unlock button. Search and the filter dialog narrow the score and the
/// games alike, so the score always counts what the list shows.
class DesktopHeadToHeadPane extends ConsumerStatefulWidget {
  const DesktopHeadToHeadPane({super.key, required this.tabId});

  final String tabId;

  @override
  ConsumerState<DesktopHeadToHeadPane> createState() =>
      _DesktopHeadToHeadPaneState();
}

class _DesktopHeadToHeadPaneState extends ConsumerState<DesktopHeadToHeadPane>
    with LiveCardsScrollPause<DesktopHeadToHeadPane> {
  final ScrollController _scroll = DesktopScrollController();
  late final TextEditingController _search = TextEditingController(
    text: ref.read(versusQueryProvider),
  );
  int _columns = 1;
  bool _opening = false;
  bool _asking = false;
  bool _loadCheckScheduled = false;

  @override
  String get liveCardsPauseReason => 'desktop_head_to_head_${widget.tabId}';

  @override
  void initState() {
    super.initState();
    ref.read(versusVisitProvider);
    _scroll
      ..addListener(markLiveCardsScrolling)
      ..addListener(_scheduleLoadCheck);
  }

  @override
  void dispose() {
    _scroll
      ..removeListener(markLiveCardsScrolling)
      ..removeListener(_scheduleLoadCheck)
      ..dispose();
    _search.dispose();
    super.dispose();
  }

  VersusPair? _pairOf(VersusKind kind) {
    final a = ref.read(versusSideProvider((kind, 0)));
    final b = ref.read(versusSideProvider((kind, 1)));
    return a != null && b != null ? VersusPair(a, b) : null;
  }

  Future<void> _pick(VersusKind kind, int slot) async {
    final current = ref.read(versusSideProvider((kind, slot)));
    final other = ref.read(versusSideProvider((kind, 1 - slot)));
    final side = await showVersusSidePicker(
      context,
      kind: kind,
      current: current,
      exclude: other,
    );
    if (side == null || !mounted) return;
    ref.read(versusSideProvider((kind, slot)).notifier).state = side;
    _jumpToTop();
    // The second side completes the pair: ask for Premium at once.
    if (_pairOf(kind) != null && !_allowed) await _unlock();
  }

  void _swap(VersusKind kind) {
    final a = ref.read(versusSideProvider((kind, 0)));
    final b = ref.read(versusSideProvider((kind, 1)));
    ref.read(versusSideProvider((kind, 0)).notifier).state = b;
    ref.read(versusSideProvider((kind, 1)).notifier).state = a;
  }

  void _reset(VersusKind kind) {
    _search.clear();
    ref.read(versusVisitProvider).reset(kind);
    _jumpToTop();
  }

  bool get _allowed =>
      readDesktopAccess(ref.read, kHeadToHeadAccessContext).isAllowed;

  Future<void> _unlock() async {
    if (_asking) return;
    _asking = true;
    try {
      await requireDesktopAction(
        ProviderScope.containerOf(context, listen: false),
        kHeadToHeadAccessContext,
        surface: 'head_to_head',
      );
    } finally {
      _asking = false;
    }
  }

  void _searchFor(String value) {
    final query = value.trim();
    if (query == ref.read(versusQueryProvider)) return;
    ref.read(versusQueryProvider.notifier).state = query;
    _jumpToTop();
  }

  void _clearNarrowing() {
    _search.clear();
    ref.read(versusQueryProvider.notifier).state = '';
    ref.read(versusFilterProvider.notifier).state = GameFilter();
  }

  /// A choice on the card itself: the page stays where it is.
  void _setFilter(GameFilter filter) =>
      ref.read(versusFilterProvider.notifier).state = filter;

  Future<void> _showFilters() async {
    final result = await showDesktopGameFilterDialog(
      context: context,
      currentFilter: ref.read(versusFilterProvider),
      // Every Head to Head game is finished: no live or level filters.
      // Colour reads as the left side's colour.
      sections: const {
        DesktopGameFilterSection.timeControl,
        DesktopGameFilterSection.eco,
        DesktopGameFilterSection.result,
        DesktopGameFilterSection.year,
        DesktopGameFilterSection.color,
        DesktopGameFilterSection.format,
        DesktopGameFilterSection.chess960,
      },
      showFormatFilter: true,
    );
    if (result == null || !mounted) return;
    ref.read(versusFilterProvider.notifier).state = result;
    _jumpToTop();
  }

  void _refresh(VersusPair pair) {
    if (pair.a.kind == VersusKind.countries) {
      ref.invalidate(versusCountryBroadcastProvider(pair));
    }
    ref.invalidate(versusResultProvider(pair));
  }

  void _jumpToTop() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _scroll.hasClients) _scroll.jumpTo(0);
    });
  }

  /// Asks for the next country page once the reader nears the end.
  void _scheduleLoadCheck() {
    if (_loadCheckScheduled) return;
    _loadCheckScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _loadCheckScheduled = false;
      if (!mounted || !_allowed) return;
      final pair = _pairOf(_kKind);
      if (pair == null) return;
      final result = ref.read(versusResultProvider(pair)).valueOrNull;
      if (result == null || !result.hasMore) return;
      final nearEnd =
          !_scroll.hasClients ||
          _scroll.position.extentAfter <= _kLoadAheadExtent;
      if (nearEnd) {
        unawaited(
          ref
              .read(versusResultProvider(pair).notifier)
              .loadMore()
              .catchError((Object _) {}),
        );
      }
    });
  }

  Future<void> _open(
    GamesTourModel game,
    List<GamesTourModel> shown,
    VersusPair pair,
  ) async {
    if (_opening) return;
    _opening = true;
    try {
      final routeTitle =
          'Head to Head · ${versusName(pair.a)} vs ${versusName(pair.b)}';
      await openTournamentGameTab(
        ref,
        game,
        game.eventName ?? gameEventTitle(game) ?? routeTitle,
        routeTitle: routeTitle,
        routeGames: shown,
        viewSource: ChessboardView.tour,
        accessContext: kHeadToHeadAccessContext,
      );
    } finally {
      _opening = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    // Leaving Head to Head clears the search while this pane stays mounted
    // behind the page the reader went to.
    ref.listen(versusQueryProvider, (_, query) {
      if (query.isEmpty && _search.text.trim().isNotEmpty) _search.clear();
    });
    const kind = _kKind;
    final a = ref.watch(versusSideProvider((kind, 0)));
    final b = ref.watch(versusSideProvider((kind, 1)));
    final pair = a != null && b != null ? VersusPair(a, b) : null;
    final access = ref.watch(
      desktopAccessDecisionProvider(kHeadToHeadAccessContext),
    );
    final allowed = access.isAllowed;
    final checking = access.outcome == DesktopAccess.checking;
    final filter = ref.watch(versusFilterProvider);
    final narrowing = VersusNarrowing(
      filter: filter,
      query: ref.watch(versusQueryProvider),
    );
    final result =
        pair == null || !allowed ? null : ref.watch(versusResultProvider(pair));
    final loaded = result?.valueOrNull;
    final shown = loaded?.narrowed(pair!, narrowing);
    final layout = ref.watch(gamesListViewModeProvider).desktopLayout;
    final active = ref.watch(
      desktopTabsProvider.select((tabs) => tabs.activeId == widget.tabId),
    );
    if (loaded?.hasMore ?? false) _scheduleLoadCheck();

    return ColoredBox(
      color: context.chessColors.background,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final narrow = constraints.maxWidth < _kNarrowBelow;
          // The toolbar's own gutter, so every edge lines up.
          final gutter = narrow ? 12.0 : PageGrid.gutter;
          final games = shown?.games ?? const <GamesTourModel>[];
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _Toolbar(
                width: constraints.maxWidth,
                onReset: a == null && b == null ? null : () => _reset(kind),
                search: _search,
                onSearch: _searchFor,
                onClearSearch: () {
                  _search.clear();
                  _searchFor('');
                },
                filter: filter,
                onFilters: _showFilters,
                onRefresh:
                    pair == null || !allowed ? null : () => _refresh(pair),
              ),
              Expanded(
                child: DesktopGameKeyboardFocus(
                  scopeId:
                      'head-to-head-${widget.tabId}-${kind.name}-${pair?.a.id}-${pair?.b.id}',
                  games: games,
                  scrollController: _scroll,
                  resolveColumnCount: () => _columns,
                  // The score comes first; the games start under it.
                  ensureInitialSelectionVisible: false,
                  onActivateGame:
                      (game) => unawaited(_open(game, games, pair!)),
                  builder: (context, selectedId, select, keyFor) {
                    return CustomScrollView(
                      controller: _scroll,
                      physics: const DesktopScrollPhysics(),
                      slivers: [
                        SliverToBoxAdapter(
                          child: Padding(
                            padding: EdgeInsets.fromLTRB(gutter, 4, gutter, 16),
                            child: VersusMatchup(
                              a: a,
                              b: b,
                              result: loaded,
                              score: shown?.score,
                              games: games,
                              narrowing: narrowing,
                              onFilter: _setFilter,
                              onClearNarrowing: _clearNarrowing,
                              loading:
                                  pair != null &&
                                  (checking ||
                                      (allowed &&
                                          result!.isLoading &&
                                          loaded == null)),
                              locked: pair != null && !allowed && !checking,
                              touch: isCompactWebLayout(context),
                              onUnlock: () => unawaited(_unlock()),
                              onPick: (slot) => unawaited(_pick(kind, slot)),
                              onSwap:
                                  a == null && b == null
                                      ? null
                                      : () => _swap(kind),
                            ),
                          ),
                        ),
                        ..._body(
                          kind: kind,
                          pair: pair,
                          allowed: allowed,
                          checking: checking,
                          result: result,
                          shownGames: games,
                          narrowing: narrowing,
                          layout: layout,
                          active: active,
                          selectedId: selectedId,
                          select: select,
                          keyFor: keyFor,
                          gutter: gutter,
                        ),
                        const SliverToBoxAdapter(child: SizedBox(height: 28)),
                      ],
                    );
                  },
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  List<Widget> _body({
    required VersusKind kind,
    required VersusPair? pair,
    required bool allowed,
    required bool checking,
    required AsyncValue<VersusResult>? result,
    required List<GamesTourModel> shownGames,
    required VersusNarrowing narrowing,
    required DesktopCardLayout layout,
    required bool active,
    required String? selectedId,
    required void Function(String) select,
    required Key Function(String) keyFor,
    required double gutter,
  }) {
    Widget message(
      String title, {
      String? body,
      String? action,
      VoidCallback? onAction,
      IconData icon = Icons.refresh_rounded,
    }) => SliverToBoxAdapter(
      child: _Message(
        title: title,
        body: body,
        actionLabel: action,
        actionIcon: icon,
        onAction: onAction,
      ),
    );

    // The card itself says what to choose, that the score is loading, and
    // that it is Premium.
    if (pair == null || checking || !allowed) return const [];

    final slivers = <Widget>[];
    final loaded = result!.valueOrNull;
    final missing = loaded?.missingCountrySource;
    if (missing != null) {
      slivers.add(
        message(
          missing == MissingCountrySource.archive
              ? 'Showing broadcast games. The archive is unavailable.'
              : 'Showing archive games. Broadcasts are unavailable.',
          action: 'Retry',
          onAction: () => _refresh(pair),
        ),
      );
    }
    switch (result) {
      case AsyncData(:final value)
          when shownGames.isEmpty &&
              // With nothing narrowed, what is missing is Chess960, and the
              // card says that.
              !narrowing.isNone &&
              value.games.isNotEmpty:
        slivers.add(
          message(
            'No games match',
            body: 'Nothing in this matchup fits the search and filters.',
            action: 'Clear search and filters',
            icon: Icons.close_rounded,
            onAction: _clearNarrowing,
          ),
        );
      case AsyncData(:final value):
        if (value.games.isEmpty) {
          // The card says when the two never met.
          break;
        }
        slivers.add(
          DesktopGameCardsSliverFlow(
            key: ValueKey('versus_games_${pair.a.id}_${pair.b.id}'),
            layout: layout,
            itemCount: shownGames.length,
            padding: EdgeInsets.fromLTRB(gutter, 2, gutter, 8),
            onColumnsResolved: (columns) => _columns = columns,
            itemBuilder: (context, index) {
              final game = shownGames[index];
              return DesktopGameKeyboardItem(
                itemKey: keyFor(game.gameId),
                gameId: game.gameId,
                onSelect: select,
                child: LiveDesktopGameCard(
                  game: game,
                  tournamentTitle:
                      game.eventName ?? gameEventTitle(game) ?? 'Head to Head',
                  layout: layout,
                  selected: selectedId == game.gameId,
                  viewSource: ChessboardView.tour,
                  // Every scored game is finished: nothing to stream.
                  streamingEnabled: false,
                  allowStockfishFallback: active,
                  onTap: () => unawaited(_open(game, shownGames, pair)),
                ),
              );
            },
          ),
        );
        if (value.hasMore) {
          slivers.add(const SliverToBoxAdapter(child: _Spinner()));
        }
      case AsyncError():
        slivers.add(
          message(
            "Couldn't load these games",
            body: 'Check your connection and try again.',
            action: 'Retry',
            onAction: () => _refresh(pair),
          ),
        );
      default:
        slivers.add(const SliverToBoxAdapter(child: _Spinner()));
    }
    return slivers;
  }
}

/// Reset on the left; search, filters, layout and refresh on the right. On a
/// narrow pane the search has a row of its own.
class _Toolbar extends StatelessWidget {
  const _Toolbar({
    required this.width,
    required this.onReset,
    required this.search,
    required this.onSearch,
    required this.onClearSearch,
    required this.filter,
    required this.onFilters,
    required this.onRefresh,
  });

  /// The pane's width.
  final double width;

  /// Null while neither side is picked: there is nothing to reset.
  final VoidCallback? onReset;
  final TextEditingController search;
  final ValueChanged<String> onSearch;
  final VoidCallback onClearSearch;
  final GameFilter filter;
  final VoidCallback onFilters;
  final VoidCallback? onRefresh;

  @override
  Widget build(BuildContext context) {
    final touch = isCompactWebLayout(context);
    final phone = width < _kNarrowBelow;
    final refresh =
        onRefresh == null
            ? null
            : DesktopTooltip(
              message: 'Refresh',
              child: FTheme(
                data: context.chessColors.forui,
                child: FButton.icon(
                  style: FButtonStyle.ghost(),
                  onPress: onRefresh,
                  child: const Icon(Icons.refresh_rounded, size: 18),
                ),
              ),
            );
    final reset =
        onReset == null
            ? null
            : DesktopKeyboardAction(
              label: 'Reset both sides',
              onPress: onReset,
              child: DesktopToolbarPillButton(
                key: const ValueKey('versus_reset'),
                label: 'Reset',
                // Words alone on a phone, so the search keeps its width.
                icon: phone ? null : Icons.close_rounded,
                tooltip: 'Clear both sides, the search and the filters',
                onPress: onReset,
              ),
            );
    final field = DesktopSearchField(
      controller: search,
      onChanged: onSearch,
      hintText: 'Search event, opening or year',
      onClear: onClearSearch,
      maxWidth: phone ? double.infinity : 260,
    );
    final filters = DesktopGameFilterButton(filter: filter, onPress: onFilters);
    final toggle = GameViewModeToggle(buttonSize: touch ? 44 : 36);
    final layout = [
      toggle,
      if (refresh != null) ...[const SizedBox(width: 4), refresh],
    ];
    if (phone) {
      // Two rows, so the field keeps a usable width.
      return Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            field,
            const SizedBox(height: 10),
            // Large text on a small phone puts the layouts under the filters.
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              runSpacing: 8,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    filters,
                    if (reset != null) ...[const SizedBox(width: 8), reset],
                  ],
                ),
                Row(mainAxisSize: MainAxisSize.min, children: layout),
              ],
            ),
          ],
        ),
      );
    }
    return Padding(
      padding: PageGrid.sides(context, top: 14, bottom: 12, phone: 20),
      child: Row(
        children: [
          if (reset != null) ...[reset, const SizedBox(width: 16)],
          Expanded(
            child: Align(alignment: Alignment.centerRight, child: field),
          ),
          const SizedBox(width: 8),
          filters,
          const SizedBox(width: 8),
          ...layout,
        ],
      ),
    );
  }
}

class _Spinner extends StatelessWidget {
  const _Spinner();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Center(
        child: SizedBox.square(
          dimension: 20,
          child: DesktopSpinner(
            strokeWidth: 2,
            valueColor: AlwaysStoppedAnimation(context.chessColors.accent),
          ),
        ),
      ),
    );
  }
}

class _Message extends StatelessWidget {
  const _Message({
    required this.title,
    this.body,
    this.actionLabel,
    this.actionIcon = Icons.refresh_rounded,
    this.onAction,
  });

  final String title;
  final String? body;
  final String? actionLabel;
  final IconData actionIcon;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 20, 24, 12),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            title,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: context.chessColors.foreground,
              fontSize: 14.5,
              fontWeight: FontWeight.w700,
            ),
          ),
          if (body != null) ...[
            const SizedBox(height: 6),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Text(
                body!,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: context.chessColors.secondary,
                  fontSize: 13,
                ),
              ),
            ),
          ],
          if (actionLabel != null && onAction != null) ...[
            const SizedBox(height: 12),
            DesktopKeyboardAction(
              label: actionLabel!,
              onPress: onAction,
              child: DesktopToolbarPillButton(
                label: actionLabel!,
                icon: actionIcon,
                onPress: onAction,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
