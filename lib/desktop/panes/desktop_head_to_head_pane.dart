import 'dart:async';

import 'package:flutter/material.dart';
import 'package:forui/forui.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:intl/intl.dart';

import 'package:chessever/desktop/widgets/page_scaffold.dart';
import 'package:chessever/desktop/auth/desktop_access_admission.dart';
import 'package:chessever/desktop/auth/desktop_access_context.dart';
import 'package:chessever/desktop/auth/desktop_access_policy.dart';
import 'package:chessever/desktop/auth/desktop_access_providers.dart';
import 'package:chessever/desktop/head_to_head/versus_models.dart';
import 'package:chessever/desktop/head_to_head/versus_picker_dialog.dart';
import 'package:chessever/desktop/head_to_head/versus_provider.dart';
import 'package:chessever/desktop/state/desktop_tabs.dart';
import 'package:chessever/desktop/shell/compact_web_layout.dart';
import 'package:chessever/desktop/widgets/desktop_game_card.dart';
import 'package:chessever/desktop/widgets/desktop_game_filter_dialog.dart';
import 'package:chessever/desktop/widgets/desktop_game_keyboard_focus.dart';
import 'package:chessever/desktop/widgets/desktop_keyboard_action.dart';
import 'package:chessever/desktop/widgets/desktop_scroll_controller.dart';
import 'package:chessever/desktop/widgets/desktop_search_field.dart';
import 'package:chessever/desktop/widgets/desktop_segmented_tabs.dart';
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
import 'package:chessever/screens/favorites/tabs/favorites_players_tab.dart'
    show playerPhotoProvider;
import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever/screens/tour_detail/games_tour/providers/games_list_view_mode_provider.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:chessever/utils/event_title.dart';
import 'package:chessever/widgets/federation_flag.dart';
import 'package:chessever/widgets/game_filter/game_filter_model.dart';
import 'package:chessever/widgets/player_initials_avatar.dart';

/// Distance from the end at which the next country page is asked for.
const double _kLoadAheadExtent = 900;

/// Below this pane width the toolbar takes two rows and the matchup sides
/// shrink their portraits.
const double _kNarrowBelow = 720;

/// From this pane width the toolbar fits on one row.
const double _kToolbarOneRowFrom = 940;

/// What reading a matchup asks of the access policy.
const DesktopAccessContext kHeadToHeadAccessContext = DesktopAccessContext(
  feature: DesktopFeature.headToHead,
  action: DesktopAction.openContent,
  origin: DesktopDiscoveryOrigin.gamebase,
);

/// Discovery › Head to Head: the score of two players, or of two countries,
/// with the games behind that score listed under it. The phone's Versus
/// screen on desktop and in the browser build.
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
      final pair = _pairOf(ref.read(versusKindProvider));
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
          'Head to Head · ${_shortName(pair.a)} vs ${_shortName(pair.b)}';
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
    final kind = ref.watch(versusKindProvider);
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
                kind: kind,
                onKind: (value) {
                  ref.read(versusKindProvider.notifier).state = value;
                  _jumpToTop();
                },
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
                            child: _MatchupPanel(
                              narrow: narrow,
                              kind: kind,
                              a: a,
                              b: b,
                              result: loaded,
                              score: shown?.score,
                              narrowed: !narrowing.isNone,
                              onClearNarrowing: _clearNarrowing,
                              loading:
                                  pair != null &&
                                  (checking ||
                                      (allowed &&
                                          result!.isLoading &&
                                          loaded == null)),
                              locked: pair != null && !allowed && !checking,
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

    final players = kind == VersusKind.players;
    if (pair == null) {
      return [
        message(
          players
              ? 'Choose two players to see their score against each other.'
              : 'Choose two countries to see their score against each other.',
        ),
      ];
    }
    if (checking) return const [SliverToBoxAdapter(child: _Spinner())];
    if (!allowed) {
      return [
        message(
          'Their score and games are Premium',
          body:
              'Premium shows the score of any two players or countries, '
              'split by format and colour, with every game behind it.',
        ),
      ];
    }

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
              (value.games.isNotEmpty ||
                  (!narrowing.isNone && value.score.total.games > 0)):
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
          if (missing == null) {
            slivers.add(
              message(
                players
                    ? 'No games found between these players'
                    : 'No games found between these countries',
              ),
            );
          }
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

/// "Carlsen" of "Carlsen, Magnus"; a country's own name.
String _shortName(VersusSide side) =>
    side.kind == VersusKind.players
        ? side.name.split(',').first.trim()
        : side.name;

/// The two kinds and Reset on the left; search, filters, layout and refresh
/// on the right. Narrow panes put the right-hand controls on a second row, and
/// a phone puts Reset there too, after the filters.
class _Toolbar extends StatelessWidget {
  const _Toolbar({
    required this.width,
    required this.kind,
    required this.onKind,
    required this.onReset,
    required this.search,
    required this.onSearch,
    required this.onClearSearch,
    required this.filter,
    required this.onFilters,
    required this.onRefresh,
  });

  /// The pane's width: one row from [_kToolbarOneRowFrom] up, two below,
  /// and below [_kNarrowBelow] the kinds stretch across the first row.
  final double width;
  final VersusKind kind;
  final ValueChanged<VersusKind> onKind;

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
    final oneRow = width >= _kToolbarOneRowFrom;
    final phone = width < _kNarrowBelow;
    final tabs = DesktopSegmentedTabs<VersusKind>(
      expand: phone,
      height: touch ? 44 : 38,
      selected: kind,
      onChanged: onKind,
      tabs: [
        DesktopSegmentedTab(
          value: VersusKind.players,
          label: 'Players',
          icon: phone ? null : Icons.person_outline_rounded,
        ),
        DesktopSegmentedTab(
          value: VersusKind.countries,
          label: 'Countries',
          icon: phone ? null : Icons.public_rounded,
        ),
      ],
    );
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
      maxWidth: oneRow ? 260 : double.infinity,
    );
    final filters = DesktopGameFilterButton(filter: filter, onPress: onFilters);
    final toggle = GameViewModeToggle(buttonSize: touch ? 44 : 36);
    if (oneRow) {
      return Padding(
        padding: PageGrid.sides(context, top: 14, bottom: 12, phone: 20),
        child: Row(
          children: [
            tabs,
            if (reset != null) ...[const SizedBox(width: 8), reset],
            const SizedBox(width: 16),
            Expanded(
              child: Align(alignment: Alignment.centerRight, child: field),
            ),
            const SizedBox(width: 8),
            filters,
            const SizedBox(width: 8),
            toggle,
            if (refresh != null) ...[const SizedBox(width: 4), refresh],
          ],
        ),
      );
    }
    // Two rows: what to compare and how to show it, then the search with
    // its filters, so the field keeps a usable width.
    return Padding(
      padding:
          phone
              ? const EdgeInsets.fromLTRB(12, 10, 12, 10)
              : PageGrid.sides(context, top: 14, bottom: 12, phone: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              if (phone) Expanded(child: tabs) else tabs,
              if (!phone && reset != null) ...[const SizedBox(width: 8), reset],
              if (phone) const SizedBox(width: 8) else const Spacer(),
              toggle,
              if (refresh != null) ...[const SizedBox(width: 4), refresh],
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(child: field),
              const SizedBox(width: 8),
              filters,
              if (phone && reset != null) ...[const SizedBox(width: 8), reset],
            ],
          ),
        ],
      ),
    );
  }
}

/// The matchup in one panel: side A on the left, side B on the right, the
/// total score between them, and the win / draw / loss bar under all three.
/// Each side is a button that opens the picker. The split by format and by
/// colour stays folded under Details.
class _MatchupPanel extends StatefulWidget {
  const _MatchupPanel({
    required this.narrow,
    required this.kind,
    required this.a,
    required this.b,
    required this.result,
    required this.score,
    required this.narrowed,
    required this.onClearNarrowing,
    required this.loading,
    required this.locked,
    required this.onUnlock,
    required this.onPick,
    required this.onSwap,
  });

  final bool narrow;
  final VersusKind kind;
  final VersusSide? a;
  final VersusSide? b;
  final VersusResult? result;

  /// [result]'s score as the search and filters narrow it.
  final VersusScore? score;
  final bool narrowed;
  final VoidCallback onClearNarrowing;
  final bool loading;
  final bool locked;
  final VoidCallback onUnlock;
  final ValueChanged<int> onPick;
  final VoidCallback? onSwap;

  @override
  State<_MatchupPanel> createState() => _MatchupPanelState();
}

class _MatchupPanelState extends State<_MatchupPanel> {
  bool _details = false;

  static const _poolNames = {
    'standard': 'Classical',
    'rapid': 'Rapid',
    'blitz': 'Blitz',
    'freestyle': 'Freestyle',
  };

  @override
  Widget build(BuildContext context) {
    final a = widget.a;
    final b = widget.b;
    final result = widget.result;
    final score = widget.score;
    final total = score?.total;
    final scored = total != null && a != null && b != null;

    final Widget middle;
    if (scored) {
      middle = _TotalScore(a: a, b: b, total: total, narrow: widget.narrow);
    } else if (widget.loading) {
      middle = const _Spinner(padding: 0);
    } else if (widget.locked) {
      middle = DesktopKeyboardAction(
        label: 'Unlock Head to Head',
        onPress: widget.onUnlock,
        child: DesktopToolbarPillButton(
          key: const ValueKey('versus_unlock'),
          label: 'Unlock score',
          icon: Icons.lock_open_rounded,
          tone: DesktopToolbarPillTone.primary,
          onPress: widget.onUnlock,
        ),
      );
    } else {
      middle = Text(
        'vs',
        style: TextStyle(
          color: context.chessColors.secondary,
          fontSize: 15,
          fontWeight: FontWeight.w600,
        ),
      );
    }

    return Container(
      key: const ValueKey('versus_score_card'),
      decoration: BoxDecoration(
        color: context.chessColors.panel,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: context.chessColors.divider),
      ),
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: _SideButton(
                    key: const ValueKey('versus_slot_a'),
                    kind: widget.kind,
                    side: a,
                    mirrored: false,
                    narrow: widget.narrow,
                    onTap: () => widget.onPick(0),
                  ),
                ),
                SizedBox(
                  width: widget.narrow ? 120 : 220,
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      middle,
                      if (widget.onSwap != null) ...[
                        const SizedBox(height: 6),
                        DesktopTooltip(
                          message: 'Swap sides',
                          child: FTheme(
                            data: context.chessColors.forui,
                            child: FButton.icon(
                              key: const ValueKey('versus_swap'),
                              style: FButtonStyle.ghost(),
                              onPress: widget.onSwap,
                              child: const Icon(
                                Icons.swap_horiz_rounded,
                                size: 18,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                Expanded(
                  child: _SideButton(
                    key: const ValueKey('versus_slot_b'),
                    kind: widget.kind,
                    side: b,
                    mirrored: true,
                    narrow: widget.narrow,
                    onTap: () => widget.onPick(1),
                  ),
                ),
              ],
            ),
          ),
          if (scored && result != null) ...[
            const SizedBox(height: 14),
            _TallyBar(tally: total),
            const SizedBox(height: 7),
            _TallyLegend(tally: total),
            const SizedBox(height: 4),
            Row(
              children: [
                Expanded(
                  child: Text(
                    _gamesLine(
                      total,
                      of: widget.narrowed ? result.score.total : null,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: context.chessColors.secondary,
                      fontSize: 12.5,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
                // The actions' hover fill reaches into the card's padding so
                // their text, not the fill, lines up with the bar's end.
                Transform.translate(
                  offset: const Offset(10, 0),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (widget.narrowed)
                        _FooterAction(
                          key: const ValueKey('versus_clear_narrowing'),
                          label: 'Clear',
                          semanticsLabel: 'Clear search and filters',
                          onTap: widget.onClearNarrowing,
                        ),
                      if (total.games > 0)
                        _FooterAction(
                          key: const ValueKey('versus_details'),
                          label: _details ? 'Hide details' : 'Details',
                          semanticsLabel: _details ? 'Hide details' : 'Details',
                          trailing: AnimatedRotation(
                            turns: _details ? 0.5 : 0,
                            duration: const Duration(milliseconds: 200),
                            curve: Curves.easeOutCubic,
                            child: Icon(
                              Icons.expand_more_rounded,
                              size: 16,
                              color: context.chessColors.accent,
                            ),
                          ),
                          onTap: () => setState(() => _details = !_details),
                        ),
                    ],
                  ),
                ),
              ],
            ),
            AnimatedSize(
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOutCubic,
              alignment: Alignment.topCenter,
              child:
                  _details && total.games > 0
                      ? Padding(
                        padding: const EdgeInsets.only(top: 2, bottom: 8),
                        child: _TallyTable(
                          side: _shortName(a),
                          groups: [
                            [
                              for (final pool in versusPools)
                                if (score!.byPool[pool] case final tally?)
                                  (_poolNames[pool]!, tally),
                            ],
                            [
                              ('As White', score!.aAsWhite),
                              ('As Black', score.aAsBlack),
                            ],
                          ],
                        ),
                      )
                      : const SizedBox(width: double.infinity),
            ),
          ] else
            const SizedBox(height: 8),
        ],
      ),
    );
  }

  /// "98 games", "2,920 games"; narrowed, "12 of 245 games".
  static String _gamesLine(VersusTally total, {VersusTally? of}) {
    final number = NumberFormat.decimalPattern();
    final scored = total.games;
    if (of != null) {
      return '${number.format(scored)} of ${number.format(of.games)} '
          '${of.games == 1 ? 'game' : 'games'}';
    }
    return '${number.format(scored)} ${scored == 1 ? 'game' : 'games'}';
  }
}

/// The total, side A's points in its wins' ink and side B's in theirs.
class _TotalScore extends StatelessWidget {
  const _TotalScore({
    required this.a,
    required this.b,
    required this.total,
    required this.narrow,
  });

  final VersusSide a;
  final VersusSide b;
  final VersusTally total;
  final bool narrow;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label:
          '${a.label} ${versusPoints(total.aPoints)}, '
          '${b.label} ${versusPoints(total.bPoints)}',
      excludeSemantics: true,
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Text.rich(
          TextSpan(
            style: TextStyle(
              color: context.chessColors.secondary,
              fontSize: narrow ? 28 : 40,
              fontWeight: FontWeight.w700,
              height: 1.1,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
            children: [
              TextSpan(
                text: versusPoints(total.aPoints),
                style: TextStyle(color: context.chessColors.accent),
              ),
              // Room on both sides of the dash so the two figures read apart.
              const TextSpan(text: '  –  '),
              TextSpan(
                text: versusPoints(total.bPoints),
                style: TextStyle(color: context.chessColors.error),
              ),
            ],
          ),
          key: const ValueKey('versus_total'),
          maxLines: 1,
          textAlign: TextAlign.center,
        ),
      ),
    );
  }
}

/// One side of the matchup: the portrait (a player's FIDE photo, else the
/// flag) beside the name, title and rating. Side B mirrors side A, so the
/// two portraits sit at the outer edges and the names face the score.
class _SideButton extends ConsumerStatefulWidget {
  const _SideButton({
    super.key,
    required this.kind,
    required this.side,
    required this.mirrored,
    required this.narrow,
    required this.onTap,
  });

  final VersusKind kind;
  final VersusSide? side;
  final bool mirrored;
  final bool narrow;
  final VoidCallback onTap;

  @override
  ConsumerState<_SideButton> createState() => _SideButtonState();
}

class _SideButtonState extends ConsumerState<_SideButton> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final side = widget.side;
    final players = widget.kind == VersusKind.players;
    final placeholder = players ? 'Choose player' : 'Choose country';
    final portraitSize = widget.narrow ? 52.0 : 76.0;
    final gap = widget.narrow ? 10.0 : 14.0;

    final Widget portrait;
    final Widget Function(CrossAxisAlignment align, TextAlign textAlign) text;
    if (side == null) {
      portrait = Container(
        width: portraitSize,
        height: portraitSize,
        decoration: BoxDecoration(
          color: context.chessColors.hover,
          borderRadius: BorderRadius.circular(12),
        ),
        alignment: Alignment.center,
        child: Icon(
          players ? Icons.person_add_alt_rounded : Icons.flag_outlined,
          size: widget.narrow ? 22 : 28,
          color:
              _hovered
                  ? context.chessColors.foreground
                  : context.chessColors.secondary,
        ),
      );
      text =
          (align, textAlign) => Text(
            placeholder,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: textAlign,
            style: TextStyle(
              color: context.chessColors.accent,
              fontSize: 14,
              fontWeight: FontWeight.w600,
            ),
          );
    } else {
      final name = _shortName(side);
      final first =
          players && side.name.contains(',')
              ? side.name.split(',').skip(1).join(',').trim()
              : null;
      final title = players ? side.title?.trim() : null;
      final rating =
          players && side.rating != null && side.rating! > 0
              ? '${side.rating}'
              : null;
      final details = [
        if (title != null && title.isNotEmpty) title,
        if (rating != null) rating,
        if (!players) side.id,
      ].join('  ');
      portrait = _Portrait(kind: widget.kind, side: side, size: portraitSize);
      text =
          (align, textAlign) => Column(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: align,
            children: [
              if (first != null && first.isNotEmpty && !widget.narrow)
                Text(
                  first,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: textAlign,
                  style: TextStyle(
                    color: context.chessColors.secondary,
                    fontSize: 12.5,
                  ),
                ),
              Text(
                name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: textAlign,
                style: TextStyle(
                  color: context.chessColors.foreground,
                  fontSize: widget.narrow ? 15 : 19,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.2,
                ),
              ),
              if (details.isNotEmpty) ...[
                const SizedBox(height: 2),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (players && side.federation != null) ...[
                      FederationFlag(
                        federation: side.federation,
                        width: 18,
                        height: 12,
                        borderRadius: BorderRadius.circular(2),
                      ),
                      const SizedBox(width: 6),
                    ],
                    Flexible(
                      child: Text(
                        details,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: context.chessColors.secondary,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          fontFeatures: [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ],
          );
    }

    // Beside each other on a wide pane; on a phone-width pane the
    // portrait sits over the name, centred. A flag rather than a
    // LayoutBuilder: the row above measures its intrinsic height.
    final Widget content;
    if (widget.narrow) {
      content = Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          portrait,
          const SizedBox(height: 8),
          text(CrossAxisAlignment.center, TextAlign.center),
        ],
      );
    } else {
      final align =
          widget.mirrored ? CrossAxisAlignment.end : CrossAxisAlignment.start;
      final textAlign = widget.mirrored ? TextAlign.right : TextAlign.left;
      final parts = [
        portrait,
        SizedBox(width: gap),
        Flexible(child: text(align, textAlign)),
      ];
      content = Row(
        mainAxisAlignment:
            widget.mirrored ? MainAxisAlignment.end : MainAxisAlignment.start,
        children: widget.mirrored ? parts.reversed.toList() : parts,
      );
    }

    return Semantics(
      button: true,
      label: side == null ? placeholder : 'Change ${side.label}',
      excludeSemantics: true,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: DesktopKeyboardAction(
          label: side == null ? placeholder : 'Change ${side.label}',
          onPress: widget.onTap,
          focusRingRadius: 12,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 140),
            curve: Curves.easeOutCubic,
            padding: EdgeInsets.all(widget.narrow ? 8 : 10),
            decoration: BoxDecoration(
              color:
                  _hovered
                      ? context.chessColors.hover
                      : const Color(0x00000000),
              borderRadius: BorderRadius.circular(12),
            ),
            child: content,
          ),
        ),
      ),
    );
  }
}

/// A player's FIDE photo (initials while it loads or when there is none),
/// or a country's flag.
class _Portrait extends ConsumerWidget {
  const _Portrait({required this.kind, required this.side, required this.size});

  final VersusKind kind;
  final VersusSide side;
  final double size;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (kind == VersusKind.countries) {
      return SizedBox(
        width: size,
        height: size,
        child: Center(
          child: FederationFlag(
            federation: side.federation,
            width: size,
            height: size * 2 / 3,
            borderRadius: BorderRadius.circular(6),
          ),
        ),
      );
    }
    final photo =
        ref.watch(playerPhotoProvider(side.fideId)).valueOrNull?.trim();
    final words =
        side.name
            .replaceAll(',', ' ')
            .split(RegExp(r'\s+'))
            .where((w) => w.isNotEmpty)
            .toList();
    final initials =
        [
          if (words.length > 1) words[1][0],
          if (words.isNotEmpty) words[0][0],
        ].join().toUpperCase();
    return PlayerInitialsAvatarCompact(
      photoUrl: photo,
      initials: initials,
      size: size,
      borderRadius: 12,
    );
  }
}

/// Side A's wins, the draws and side B's wins, as one bar.
class _TallyBar extends StatelessWidget {
  const _TallyBar({required this.tally});

  final VersusTally tally;

  @override
  Widget build(BuildContext context) {
    final parts = [
      for (final (count, color) in [
        (tally.aWins, context.chessColors.accent),
        (tally.draws, context.chessColors.foreground.withValues(alpha: 0.22)),
        (tally.bWins, context.chessColors.error),
      ])
        if (count > 0) (count, color),
    ];
    return SizedBox(
      height: 8,
      child:
          tally.games == 0
              ? DecoratedBox(
                decoration: BoxDecoration(
                  color: context.chessColors.hover,
                  borderRadius: BorderRadius.circular(4),
                ),
              )
              : Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var i = 0; i < parts.length; i++) ...[
                    if (i > 0) const SizedBox(width: 2),
                    Expanded(
                      flex: parts[i].$1,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: parts[i].$2,
                          borderRadius: BorderRadius.circular(4),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
    );
  }
}

class _TallyLegend extends StatelessWidget {
  const _TallyLegend({required this.tally});

  final VersusTally tally;

  @override
  Widget build(BuildContext context) {
    final number = NumberFormat.decimalPattern();
    // "31 wins": the count, in its side's ink, reads first; its word recedes.
    Widget part(int n, String one, Color ink, TextAlign align) => Text.rich(
      TextSpan(
        children: [
          TextSpan(
            text: number.format(n),
            style: TextStyle(
              color: ink,
              fontWeight: FontWeight.w700,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          TextSpan(
            text: n == 1 ? ' $one' : ' ${one}s',
            style: TextStyle(color: context.chessColors.secondary),
          ),
        ],
        style: const TextStyle(fontSize: 13),
      ),
      textAlign: align,
      maxLines: 1,
    );
    return Row(
      children: [
        Expanded(
          child: part(
            tally.aWins,
            'win',
            context.chessColors.accent,
            TextAlign.left,
          ),
        ),
        Expanded(
          child: part(
            tally.draws,
            'draw',
            context.chessColors.foreground,
            TextAlign.center,
          ),
        ),
        Expanded(
          child: part(
            tally.bWins,
            'win',
            context.chessColors.error,
            TextAlign.right,
          ),
        ),
      ],
    );
  }
}

/// The Details split as one table under a header that names side A, so
/// "Won" and "Lost" are read from that side: "Carlsen  Won  Drawn  Lost
/// Score".
class _TallyTable extends StatelessWidget {
  const _TallyTable({required this.side, required this.groups});

  final String side;
  final List<List<(String, VersusTally)>> groups;

  @override
  Widget build(BuildContext context) {
    final head = TextStyle(color: context.chessColors.secondary, fontSize: 12);
    TextStyle figure(Color color) => TextStyle(
      color: color,
      fontSize: 13,
      fontWeight: FontWeight.w600,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    const rowPad = EdgeInsets.symmetric(vertical: 6);
    const cellPad = EdgeInsetsDirectional.only(start: 22);

    Widget cell(String text, TextStyle style, {bool first = false}) => Padding(
      padding: first ? rowPad : rowPad.add(cellPad),
      child: Text(
        text,
        maxLines: 1,
        softWrap: false,
        overflow: first ? TextOverflow.ellipsis : TextOverflow.visible,
        textAlign: first ? TextAlign.left : TextAlign.right,
        style: style,
      ),
    );

    final rows = <TableRow>[
      TableRow(
        children: [
          cell(side, head, first: true),
          cell('Won', head),
          cell('Drawn', head),
          cell('Lost', head),
          cell('Score', head),
        ],
      ),
    ];
    for (var g = 0; g < groups.length; g++) {
      for (var i = 0; i < groups[g].length; i++) {
        final (label, tally) = groups[g][i];
        rows.add(
          TableRow(
            decoration:
                g > 0 && i == 0
                    ? BoxDecoration(
                      border: Border(
                        top: BorderSide(color: context.chessColors.divider),
                      ),
                    )
                    : null,
            children: [
              cell(
                label,
                TextStyle(color: context.chessColors.foreground, fontSize: 13),
                first: true,
              ),
              cell('${tally.aWins}', figure(context.chessColors.accent)),
              cell('${tally.draws}', figure(context.chessColors.foreground)),
              cell('${tally.bWins}', figure(context.chessColors.error)),
              cell(
                '${versusPoints(tally.aPoints)}–${versusPoints(tally.bPoints)}',
                figure(context.chessColors.foreground),
              ),
            ],
          ),
        );
      }
    }
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 560),
      child: Table(
        columnWidths: const {
          0: FlexColumnWidth(),
          1: IntrinsicColumnWidth(),
          2: IntrinsicColumnWidth(),
          3: IntrinsicColumnWidth(),
          4: IntrinsicColumnWidth(),
        },
        defaultVerticalAlignment: TableCellVerticalAlignment.middle,
        children: rows,
      ),
    );
  }
}

/// A quiet text action at the panel's foot in the accent ink.
class _FooterAction extends StatefulWidget {
  const _FooterAction({
    super.key,
    required this.label,
    required this.semanticsLabel,
    required this.onTap,
    this.trailing,
  });

  final String label;
  final String semanticsLabel;
  final VoidCallback onTap;
  final Widget? trailing;

  @override
  State<_FooterAction> createState() => _FooterActionState();
}

class _FooterActionState extends State<_FooterAction> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: DesktopKeyboardAction(
        label: widget.semanticsLabel,
        onPress: widget.onTap,
        focusRingRadius: 8,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 120),
          height: 32,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: BoxDecoration(
            color:
                _hovered ? context.chessColors.hover : const Color(0x00000000),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                widget.label,
                style: TextStyle(
                  color: context.chessColors.accent,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
              if (widget.trailing != null) ...[
                const SizedBox(width: 2),
                widget.trailing!,
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _Spinner extends StatelessWidget {
  const _Spinner({this.padding = 24});

  final double padding;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.all(padding),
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
