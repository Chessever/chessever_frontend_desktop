import 'dart:async';

import 'package:flutter/material.dart';
import 'package:forui/forui.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/widgets/page_scaffold.dart';
import 'package:chessever/desktop/auth/desktop_access_admission.dart';
import 'package:chessever/desktop/auth/desktop_access_context.dart';
import 'package:chessever/desktop/auth/desktop_access_policy.dart';
import 'package:chessever/desktop/auth/desktop_access_providers.dart';
import 'package:chessever/desktop/head_to_head/featured_matchups.dart';
import 'package:chessever/desktop/head_to_head/versus_matchup.dart';
import 'package:chessever/desktop/head_to_head/versus_models.dart';
import 'package:chessever/desktop/head_to_head/versus_picker_dialog.dart';
import 'package:chessever/desktop/head_to_head/versus_provider.dart';
import 'package:chessever/desktop/head_to_head/versus_words.dart';
import 'package:chessever/desktop/state/desktop_tabs.dart';
import 'package:chessever/desktop/shell/compact_web_layout.dart';
import 'package:chessever/desktop/widgets/collapsing_header.dart';
import 'package:chessever/desktop/widgets/desktop_game_card.dart';
import 'package:chessever/desktop/widgets/desktop_game_filter_dialog.dart';
import 'package:chessever/desktop/widgets/desktop_game_keyboard_focus.dart';
import 'package:chessever/desktop/widgets/desktop_keyboard_action.dart';
import 'package:chessever/desktop/widgets/desktop_scroll_controller.dart';
import 'package:chessever/desktop/widgets/desktop_search_field.dart';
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
import 'package:chessever/widgets/federation_flag.dart';
import 'package:chessever/widgets/game_filter/game_filter_model.dart';

/// Below this pane width the toolbar takes two rows and the matchup sides
/// shrink their portraits.
const double _kNarrowBelow = 720;

/// How many of a famous matchup's games everyone sees.
const int _kFreeGames = 10;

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
/// Picking the two sides is free. Their score and games are Premium, except
/// for the famous matchups ([featuredMatchups]), which everyone sees with
/// their latest games; the paywall is asked once the second side completes the
/// pair, and again from the Unlock button. Search and the filter dialog narrow the score and the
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

  /// The last matchup as its search and filters left it: the page builds
  /// again for a photo, the layout or the lock.
  ({
    VersusResult result,
    VersusPair pair,
    GameFilter filter,
    String query,
    ({VersusScore score, List<GamesTourModel> games}) narrowed,
  })?
  _shown;

  @override
  String get liveCardsPauseReason => 'desktop_head_to_head_${widget.tabId}';

  @override
  void initState() {
    super.initState();
    ref.read(versusVisitProvider);
    _scroll.addListener(markLiveCardsScrolling);
  }

  @override
  void dispose() {
    _scroll
      ..removeListener(markLiveCardsScrolling)
      ..dispose();
    _search.dispose();
    super.dispose();
  }

  StateController<VersusSide?> _side(int slot) =>
      ref.read(versusSideProvider(slot).notifier);

  Future<void> _pick(int slot) async {
    final side = await showVersusSidePicker(
      context,
      current: _side(slot).state,
      exclude: _side(1 - slot).state,
    );
    if (side == null || !mounted) return;
    _side(slot).state = side;
    _jumpToTop();
    // The second side completes the pair: ask for Premium at once.
    if (_side(1 - slot).state != null && !_allowed) await _unlock();
  }

  void _swap() {
    final a = _side(0).state;
    _side(0).state = _side(1).state;
    _side(1).state = a;
  }

  void _reset() {
    _search.clear();
    ref.read(versusVisitProvider).reset();
    _jumpToTop();
  }

  ({VersusScore score, List<GamesTourModel> games})? _narrowed(
    VersusResult? loaded,
    VersusPair? pair,
    VersusNarrowing narrowing,
  ) {
    if (loaded == null || pair == null) return null;
    if (_shown case final shown?
        when identical(shown.result, loaded) &&
            shown.pair == pair &&
            shown.filter == narrowing.filter &&
            shown.query == narrowing.query) {
      return shown.narrowed;
    }
    final narrowed = loaded.narrowed(pair, narrowing);
    _shown = (
      result: loaded,
      pair: pair,
      filter: narrowing.filter,
      query: narrowing.query,
      narrowed: narrowed,
    );
    return narrowed;
  }

  bool get _allowed =>
      featuredMatchupOf(_side(0).state, _side(1).state) != null ||
      readDesktopAccess(ref.read, kHeadToHeadAccessContext).isAllowed;

  void _showFeatured(FeaturedMatchup matchup) {
    unawaited(
      showFeaturedMatchup(
        ProviderScope.containerOf(context, listen: false),
        matchup,
      ),
    );
    _jumpToTop();
  }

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

  void _refresh(VersusPair pair) => invalidateVersusResult(ref, pair);

  void _jumpToTop() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _scroll.hasClients) _scroll.jumpTo(0);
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
    final a = ref.watch(versusSideProvider(0));
    final b = ref.watch(versusSideProvider(1));
    final pair = a != null && b != null ? VersusPair(a, b) : null;
    final access = ref.watch(
      desktopAccessDecisionProvider(kHeadToHeadAccessContext),
    );
    final featured = featuredMatchupOf(a, b) != null;
    final allowed = access.isAllowed || featured;
    final checking = !featured && access.outcome == DesktopAccess.checking;
    final filter = ref.watch(versusFilterProvider);
    final narrowing = VersusNarrowing(
      filter: filter,
      query: ref.watch(versusQueryProvider),
    );
    final result =
        pair == null || !allowed ? null : ref.watch(versusResultProvider(pair));
    final loaded = result?.valueOrNull;
    final shown = _narrowed(loaded, pair, narrowing);
    final layout = ref.watch(gamesListViewModeProvider).desktopLayout;
    final active = ref.watch(
      desktopTabsProvider.select((tabs) => tabs.activeId == widget.tabId),
    );

    return ColoredBox(
      color: context.chessColors.background,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final narrow = constraints.maxWidth < _kNarrowBelow;
          // The toolbar's own gutter, so every edge lines up.
          final gutter = narrow ? 12.0 : PageGrid.gutter;
          final all = shown?.games ?? const <GamesTourModel>[];
          // A famous matchup is free with its latest games; Premium lists
          // them all.
          final games =
              access.isAllowed || all.length <= _kFreeGames
                  ? all
                  : all.sublist(0, _kFreeGames);
          final phone = isCompactWebLayout(context);
          // On the phone-width site it slides away while the games scroll and
          // returns on a quick swipe back, as on the pages of an event.
          return CollapsingHeaderLayout.wrap(
            phone: phone,
            resetKey: pair,
            header: _Toolbar(
              width: constraints.maxWidth,
              games: pair != null && (allowed || checking),
              onReset: a == null && b == null ? null : _reset,
              search: _search,
              onSearch: _searchFor,
              onClearSearch: () {
                _search.clear();
                _searchFor('');
              },
              filter: filter,
              onFilters: _showFilters,
              onRefresh: pair == null || !allowed ? null : () => _refresh(pair),
            ),
            body: DesktopGameKeyboardFocus(
              scopeId:
                  'head-to-head-${widget.tabId}-${pair?.a.id}-${pair?.b.id}',
              games: games,
              scrollController: _scroll,
              resolveColumnCount: () => _columns,
              // The score comes first; the games start under it.
              ensureInitialSelectionVisible: false,
              onActivateGame: (game) => unawaited(_open(game, games, pair!)),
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
                          games: all,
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
                          touch: phone,
                          onUnlock: () => unawaited(_unlock()),
                          onPick: (slot) => unawaited(_pick(slot)),
                          onSwap: a == null && b == null ? null : _swap,
                        ),
                      ),
                    ),
                    if (a == null && b == null)
                      SliverToBoxAdapter(
                        child: _FamousMatchups(
                          gutter: gutter,
                          touch: phone,
                          onOpen: _showFeatured,
                        ),
                      ),
                    ..._body(
                      pair: pair,
                      allowed: allowed,
                      checking: checking,
                      result: result,
                      shownGames: games,
                      hidden: all.length - games.length,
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
          );
        },
      ),
    );
  }

  List<Widget> _body({
    required VersusPair? pair,
    required bool allowed,
    required bool checking,
    required AsyncValue<VersusResult>? result,
    required List<GamesTourModel> shownGames,
    required int hidden,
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
    if (loaded?.incomplete ?? false) {
      slivers.add(
        message(
          'Some of their games did not load',
          body: 'The score is of the games shown here.',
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
        if (hidden > 0) {
          slivers.add(
            message(
              'See all ${shownGames.length + hidden} games',
              body: 'Premium lists every game two players had.',
              action: 'Unlock with Premium',
              icon: Icons.lock_open_rounded,
              onAction: () => unawaited(_unlock()),
            ),
          );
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
        // The card itself says that the score is loading.
        break;
    }
    return slivers;
  }
}

/// Reset on the left; search, filters, layout and refresh on the right. On a
/// narrow pane the search has a row of its own.
class _Toolbar extends StatelessWidget {
  const _Toolbar({
    required this.width,
    required this.games,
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

  /// Whether there are games to search, filter and lay out. Before two
  /// players are picked, and while their score is locked, there are none.
  final bool games;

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
    if (!games) {
      if (phone && reset == null) return const SizedBox(height: 10);
      return Padding(
        padding:
            phone
                ? const EdgeInsets.fromLTRB(12, 10, 12, 10)
                : PageGrid.sides(context, top: 14, bottom: 12, phone: 20),
        child: SizedBox(
          // As tall as with them, where they share one row.
          height: touch ? 44 : 38,
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            child: reset,
          ),
        ),
      );
    }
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

/// The famous matchups, under the two empty sides: one press shows who is
/// ahead. They are free, and each has an address of its own.
class _FamousMatchups extends StatelessWidget {
  const _FamousMatchups({
    required this.gutter,
    required this.touch,
    required this.onOpen,
  });

  final double gutter;
  final bool touch;
  final ValueChanged<FeaturedMatchup> onOpen;

  @override
  Widget build(BuildContext context) {
    final colors = context.chessColors;
    return Padding(
      padding: EdgeInsets.fromLTRB(gutter, 8, gutter, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            header: true,
            child: Text(
              'Famous matchups',
              style: TextStyle(
                color: colors.foreground,
                fontSize: 17,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Free for everyone.',
            style: TextStyle(color: colors.secondary, fontSize: 13),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final matchup in featuredMatchups)
                _MatchupPill(
                  key: ValueKey(matchup.path),
                  matchup: matchup,
                  touch: touch,
                  onOpen: () => onOpen(matchup),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _MatchupPill extends StatefulWidget {
  const _MatchupPill({
    super.key,
    required this.matchup,
    required this.touch,
    required this.onOpen,
  });

  final FeaturedMatchup matchup;
  final bool touch;
  final VoidCallback onOpen;

  @override
  State<_MatchupPill> createState() => _MatchupPillState();
}

class _MatchupPillState extends State<_MatchupPill> {
  bool _hovered = false;

  Widget _flag(VersusSide side) => FederationFlag(
    federation: side.federation,
    width: 20,
    height: 14,
    borderRadius: BorderRadius.circular(2),
  );

  @override
  Widget build(BuildContext context) {
    final colors = context.chessColors;
    final (a, b) = versusNames(widget.matchup.pair.a, widget.matchup.pair.b);
    return DesktopKeyboardAction(
      label: '$a against $b',
      focusRingRadius: 10,
      onPress: widget.onOpen,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: Container(
          height: widget.touch ? 44 : 36,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          decoration: BoxDecoration(
            color: _hovered ? colors.hover : colors.panel,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _flag(widget.matchup.pair.a),
              const SizedBox(width: 6),
              Text(
                '$a – $b',
                style: TextStyle(
                  color: colors.foreground,
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(width: 6),
              _flag(widget.matchup.pair.b),
            ],
          ),
        ),
      ),
    );
  }
}
