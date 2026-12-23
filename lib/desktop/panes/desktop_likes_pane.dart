import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:chessever/desktop/events/phone_event_header.dart';
import 'package:chessever/desktop/services/desktop_player_favorite_actions.dart';
import 'package:chessever/desktop/widgets/desktop_tappable.dart';
import 'package:chessever/desktop/widgets/phone_discovery.dart';
import 'package:chessever/desktop/widgets/phone_standing_row.dart';
import 'package:chessever/providers/favorite_players_provider.dart';
import 'package:chessever/screens/standings/player_standing_model.dart';
import 'package:forui/forui.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/widgets/desktop_scroll_controller.dart';
import 'package:chessever/desktop/auth/desktop_access_context.dart';
import 'package:chessever/desktop/auth/web_account.dart';
import 'package:chessever/desktop/shell/desktop_pane.dart';
import 'package:chessever/desktop/shell/desktop_pane_navigation.dart';
import 'package:chessever/desktop/widgets/desktop_friendly_state.dart';
import 'package:chessever/desktop/services/desktop_local_day_clock.dart';
import 'package:chessever/desktop/services/likes/community_likes_access.dart';
import 'package:chessever/desktop/services/likes/community_likes_models.dart';
import 'package:chessever/desktop/shell/compact_web_layout.dart';
import 'package:chessever/desktop/state/active_player.dart';
import 'package:chessever/desktop/state/community_likes_providers.dart';
import 'package:chessever/desktop/state/desktop_tabs.dart';
import 'package:chessever/desktop/state/library_destination.dart';
import 'package:chessever/desktop/widgets/desktop_game_card.dart';
import 'package:chessever/desktop/widgets/desktop_game_keyboard_focus.dart';
import 'package:chessever/desktop/widgets/desktop_keyboard_action.dart';
import 'package:chessever/desktop/widgets/desktop_segmented_tabs.dart';
import 'package:chessever/desktop/widgets/desktop_toolbar_pill_button.dart';
import 'package:chessever/desktop/widgets/game_view_mode_toggle.dart';
import 'package:chessever/desktop/widgets/desktop_like_count_heart.dart';
import 'package:chessever/desktop/widgets/desktop_tooltip.dart';
import 'package:chessever/desktop/widgets/library/library_table_row_style.dart';
import 'package:chessever/desktop/widgets/library/my_likes/my_likes_view.dart'
    show kMyLikesDestinationId;
import 'package:chessever/desktop/widgets/live_cards_scroll_pause.dart';
import 'package:chessever/desktop/widgets/page_scaffold.dart';
import 'package:chessever/desktop/widgets/spring_scroll_physics.dart';
import 'package:chessever/desktop/widgets/tournament_games_view.dart'
    show LiveDesktopGameCard;
import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever/screens/tour_detail/games_tour/providers/games_list_view_mode_provider.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:chessever/desktop/widgets/desktop_spinner.dart';

typedef _LikesSection = CommunityLikesSection;

extension on CommunityLikesSection {
  String get label => switch (this) {
    _LikesSection.about => 'About',
    _LikesSection.games => 'Games',
    _LikesSection.players => 'Players',
  };

  IconData get icon => switch (this) {
    _LikesSection.about => Icons.info_outline_rounded,
    _LikesSection.games => Icons.grid_view_rounded,
    _LikesSection.players => Icons.people_alt_outlined,
  };
}

/// The community Likes ranking: the phone's Discovery › Likes on desktop and
/// in the browser build.
///
/// The header's My Likes button opens the user's own likes, the Library's
/// My Likes destination. About explains the ranking. Games
/// ranks the most liked games of the chosen day, week, month or year. Players
/// lists everyone in those games by the likes their games drew; picking one
/// narrows Games to their games. Browsing every ranking is free; opening a
/// game outside today's ranking is Premium (checked at the click).
class DesktopLikesPane extends ConsumerStatefulWidget {
  const DesktopLikesPane({
    super.key,
    required this.tabId,
    this.readOnlyPresentation = false,
  });

  final String tabId;
  final bool readOnlyPresentation;

  @override
  ConsumerState<DesktopLikesPane> createState() => _DesktopLikesPaneState();
}

// One automatic choice per pane lifetime. Manual input closes it immediately,
// including while a fallback request is still awaiting its response.
class _InitialRankingSelection {
  bool _automatic = true;
  bool get automatic => _automatic;
  void complete() => _automatic = false;
}

class _DesktopLikesPaneState extends ConsumerState<DesktopLikesPane> {
  final _initialSelection = _InitialRankingSelection();
  // A cancelled swipe must not select another period in the background.
  final _previewSelection = _InitialRankingSelection()..complete();
  CommunityLikesPlayer? _player;

  @override
  void dispose() {
    _initialSelection.complete();
    super.dispose();
  }

  void _showSection(CommunityLikesSection section) {
    ref.read(communityLikesSectionProvider.notifier).state = section;
  }

  void _pickPlayer(CommunityLikesPlayer player) {
    setState(() => _player = player);
    _showSection(CommunityLikesSection.games);
  }

  void _setPeriod(CommunityLikesPeriod period) {
    _initialSelection.complete();
    if (ref.read(communityLikesPeriodProvider) == period) {
      // A tap on the active segment still cancels an initial fallback, but
      // must not reset an explicitly browsed date or player selection.
      setState(() {});
      return;
    }
    ref.read(communityLikesPeriodProvider.notifier).state = period;
    ref.read(communityLikesDayProvider.notifier).state = null;
    setState(() => _player = null);
  }

  void _step(CommunityLikesQuery? target) {
    if (target == null) return;
    _initialSelection.complete();
    ref.read(communityLikesPeriodProvider.notifier).state = target.period;
    final now = DateTime.now();
    // Landing on the current period follows the clock again.
    ref.read(communityLikesDayProvider.notifier).state =
        target.isCurrent(now) ? null : target.start;
    setState(() => _player = null);
  }

  void _refresh(CommunityLikesQuery query) {
    ref.invalidate(communityLikesProvider(query));
  }

  /// The same destination as Library › My Likes; the Library gates it.
  void _openMyLikes() =>
      openLibraryDestination(ref.read, kMyLikesDestinationId);

  @override
  Widget build(BuildContext context) {
    // Re-derive "today" at local midnight so the free day and labels move.
    if (!widget.readOnlyPresentation) ref.watch(desktopLocalDayProvider);
    final now = DateTime.now();
    final query = communityLikesActiveQuery(ref, now: now);
    final current = ref.watch(communityLikesSectionProvider);
    final browsing = current != _LikesSection.about;
    Widget page(CommunityLikesSection section) => switch (section) {
      _LikesSection.about => _LikesAboutView(onMyLikes: _openMyLikes),
      _LikesSection.games => _RankedGamesView(
        tabId: widget.tabId,
        query: query,
        player: _player,
        initialSelection:
            section == current ? _initialSelection : _previewSelection,
        readOnlyPresentation: widget.readOnlyPresentation || section != current,
        onClearPlayer: () => setState(() => _player = null),
      ),
      _LikesSection.players => _RankedPlayersView(
        query: query,
        selected: _player,
        initialSelection:
            section == current ? _initialSelection : _previewSelection,
        onPick: _pickPlayer,
      ),
    };
    if (isCompactWebLayout(context)) {
      return PhoneDiscoveryPage(
        title: 'Likes',
        icon: Icons.favorite_rounded,
        tabs: [for (final section in _LikesSection.values) section.label],
        selected: current.index,
        onSelected: (index) => _showSection(_LikesSection.values[index]),
        trailing:
            current == _LikesSection.games ? const PhoneGameViewButton() : null,
        // The period controls fold with the title and sections (the page's
        // one fold) while a ranking scrolls, and a new period opens them.
        controls:
            current == _LikesSection.about
                ? null
                : _PeriodControl(
                  query: query,
                  now: now,
                  onPeriod: _setPeriod,
                  onStep: _step,
                  compact: true,
                  refresh: () => _refresh(query),
                  onMyLikes: _openMyLikes,
                ),
        resetKey: (query, _player?.key),
        pageBuilder: (context, index) => page(_LikesSection.values[index]),
      );
    }
    void selectSection(CommunityLikesSection section) {
      if (section != current) _showSection(section);
    }

    // The app's page: the "Likes" title with its sections as tabs and My
    // Likes on its row, the ranking's period, view and refresh under it, the
    // ranking on the page grid. The title row never changes between
    // sections, so the tabs stay put. It folds into one bar while a ranking
    // scrolls; About has nothing long enough to need it.
    return PageScaffold(
      title: 'Likes',
      collapsible: true,
      foldEnabled: browsing,
      resetKey: (current, query, _player?.key),
      padBody: false,
      // Every control on one toolbar row: the sections, then (while a
      // ranking shows) its period, view and refresh, then My Likes.
      controls: [
        _LikesSectionTabs(current: current, onChanged: selectSection),
        if (browsing) ...[
          _PeriodControl(
            query: query,
            now: now,
            onPeriod: _setPeriod,
            onStep: _step,
            compact: false,
          ),
          _PeriodSteps(query: query, now: now, onStep: _step, framed: true),
          if (current == _LikesSection.games)
            const GameViewModeToggle(
              buttonSize: PageGrid.controlHeight,
              segmented: true,
            ),
          DesktopSegmentIconButton(
            icon: Icons.refresh_rounded,
            label: 'Refresh',
            onPress: () => _refresh(query),
          ),
        ],
        DesktopSegmentButton(
          label: 'My Likes',
          icon: Icons.favorite_rounded,
          tooltip: 'Open the games you liked',
          onPress: _openMyLikes,
        ),
      ],
      collapsedNavigation:
          (_) => _LikesSectionTabs(current: current, onChanged: selectSection),
      revealLabel: 'Show all likes controls',
      collapsedTrailingMinWidth: 640,
      collapsedTrailing: [_PeriodSteps(query: query, now: now, onStep: _step)],
      body: page(current),
    );
  }
}

/// The page's horizontal inset: the page grid's on wide pages, the phone
/// Discovery page's own 20 px on phones.
double _likesInset(BuildContext context) =>
    isCompactWebLayout(context) ? 20 : PageInset.of(context);

/// About / Games / Players. The full header and its folded bar each build
/// their own copy.
class _LikesSectionTabs extends StatelessWidget {
  const _LikesSectionTabs({required this.current, required this.onChanged});

  final CommunityLikesSection current;
  final ValueChanged<CommunityLikesSection> onChanged;

  @override
  Widget build(BuildContext context) =>
      DesktopSegmentedTabs<CommunityLikesSection>(
        expand: false,
        height: 38,
        selected: current,
        onChanged: onChanged,
        tabs: [
          for (final section in _LikesSection.values)
            DesktopSegmentedTab(
              value: section,
              label: section.label,
              icon: section.icon,
            ),
        ],
      );
}

/// Today / Week / Month / Year, then "‹ Sep 21–27 ›" walking the picked
/// period. Earlier periods stop at the first day there were likes; the next
/// arrow is disabled on the current period.
class _PeriodControl extends StatelessWidget {
  const _PeriodControl({
    required this.query,
    required this.now,
    required this.onPeriod,
    required this.onStep,
    required this.compact,
    this.onMyLikes,
    this.refresh,
  });

  final CommunityLikesQuery query;
  final DateTime now;
  final ValueChanged<CommunityLikesPeriod> onPeriod;
  final ValueChanged<CommunityLikesQuery?> onStep;
  final bool compact;
  final VoidCallback? onMyLikes;
  final VoidCallback? refresh;

  @override
  Widget build(BuildContext context) {
    final periods = DesktopSegmentedTabs<CommunityLikesPeriod>(
      expand: compact,
      height: compact ? 44 : 38,
      selected: query.period,
      onChanged: onPeriod,
      tabs: [
        for (final period in CommunityLikesPeriod.values)
          DesktopSegmentedTab(value: period, label: period.label),
      ],
    );
    final arrows = _PeriodSteps(
      query: query,
      now: now,
      onStep: onStep,
      compact: compact,
    );
    // On a page toolbar the steps are a control of their own beside it.
    if (!compact) return periods;
    final short = MediaQuery.sizeOf(context).height < 500;
    final controls = Row(
      children: [
        PhoneEventButton(
          label: 'My Likes',
          icon: const Icon(Icons.favorite_outline_rounded, size: 21),
          onPress: onMyLikes!,
        ),
        Expanded(child: Center(child: arrows)),
        PhoneEventButton(
          label: 'Refresh',
          icon: const Icon(Icons.refresh_rounded, size: 20),
          onPress: refresh!,
        ),
      ],
    );
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: PageGrid.compactGutter,
        vertical: 4,
      ),
      child:
          short && MediaQuery.sizeOf(context).width >= 600
              ? Row(
                children: [Expanded(child: periods), Expanded(child: controls)],
              )
              : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [periods, controls],
              ),
    );
  }
}

/// "‹ Sep 21–27 ›": the picked period's label between its arrows. The
/// period control and the folded header bar each build one.
class _PeriodSteps extends StatelessWidget {
  const _PeriodSteps({
    required this.query,
    required this.now,
    required this.onStep,
    this.compact = false,
    this.framed = false,
  });

  final CommunityLikesQuery query;
  final DateTime now;
  final ValueChanged<CommunityLikesQuery?> onStep;
  final bool compact;

  /// In a segment frame, as a control on the page's toolbar row.
  final bool framed;

  @override
  Widget build(BuildContext context) {
    final previous = query.previous;
    final next = query.next(now);
    final unit = query.period.unit;
    final label = Text(
      query.label(now),
      textAlign: TextAlign.center,
      maxLines: compact ? 2 : 1,
      overflow: TextOverflow.ellipsis,
      semanticsLabel: 'Most liked, ${query.label(now)}',
      style: TextStyle(
        color: context.chessColors.foreground,
        fontSize: 13,
        fontWeight: FontWeight.w600,
        fontFeatures: [FontFeature.tabularFigures()],
      ),
    );
    if (framed) {
      return DesktopSegmentFrame(
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            DesktopSegmentIconButton(
              icon: Icons.chevron_left_rounded,
              label: 'Previous $unit',
              framed: false,
              onPress: previous == null ? null : () => onStep(previous),
            ),
            SizedBox(width: 132, child: label),
            DesktopSegmentIconButton(
              icon: Icons.chevron_right_rounded,
              label: 'Next $unit',
              framed: false,
              onPress: next == null ? null : () => onStep(next),
            ),
          ],
        ),
      );
    }
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _StepButton(
          icon: Icons.chevron_left_rounded,
          tooltip: 'Previous $unit',
          onPress: previous == null ? null : () => onStep(previous),
          compact: compact,
        ),
        if (compact)
          Flexible(child: label)
        else
          SizedBox(width: 150, child: label),
        _StepButton(
          icon: Icons.chevron_right_rounded,
          tooltip: 'Next $unit',
          onPress: next == null ? null : () => onStep(next),
          compact: compact,
        ),
      ],
    );
  }
}

class _StepButton extends StatelessWidget {
  const _StepButton({
    required this.icon,
    required this.tooltip,
    required this.onPress,
    this.compact = false,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPress;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final button = DesktopTooltip(
      message: tooltip,
      child: FTheme(
        data: context.chessColors.forui,
        child: FButton.icon(
          style: FButtonStyle.ghost(),
          onPress: onPress,
          child: Icon(icon, size: 20, semanticLabel: tooltip),
        ),
      ),
    );
    return compact ? SizedBox.square(dimension: 44, child: button) : button;
  }
}

/// The first page plus any loaded later pages, or the state to show instead.
typedef _Ranking =
    ({
      List<CommunityLikesEntry>? entries,
      CommunityLikesPagingState paging,
      Widget? placeholder,
    });

_Ranking _watchRanking(
  WidgetRef ref,
  CommunityLikesQuery query, {
  required String emptyTitle,
  required _InitialRankingSelection initialSelection,
}) {
  final first = ref.watch(communityLikesProvider(query));
  final paging = ref.watch(communityLikesPagesProvider(query));
  final visitor = ref.watch(webVisitorProvider);
  void retry() => ref.invalidate(communityLikesProvider(query));

  Widget? placeholder;
  List<CommunityLikesEntry>? entries;
  first.when(
    loading: () => placeholder = const _Spinner(),
    // A signed-out browser visitor gets a calm state with ways onward; every
    // other reader keeps the existing message.
    error:
        (error, _) =>
            placeholder =
                visitor
                    ? _VisitorRankingUnavailable(onRetry: retry)
                    : _Message(
                      title: 'Could not load the ranking',
                      body: 'Check your connection and try again.',
                      actionLabel: 'Retry',
                      onAction: retry,
                    ),
    data: (result) {
      switch (result.status) {
        case CommunityLikesStatus.notLive:
          placeholder = const _Message(
            title: 'Rankings are not live yet',
            body: 'Most liked games appear here once ranking starts.',
          );
        case CommunityLikesStatus.premiumRequired:
          placeholder = _Message(
            title: 'This ranking needs Premium',
            body:
                "Today's ranking is free. If you have Premium, it may "
                'still be syncing.',
            actionLabel: 'Retry',
            onAction: retry,
          );
        case CommunityLikesStatus.ranked:
          final all = mergeCommunityLikesPages(result.entries, paging.entries);
          if (all.isEmpty) {
            placeholder =
                initialSelection.automatic
                    ? _EmptyRankingFallback(
                      key: ValueKey(query),
                      query: query,
                      emptyTitle: emptyTitle,
                      initialSelection: initialSelection,
                    )
                    : _emptyRankingMessage(emptyTitle);
          } else {
            initialSelection.complete();
            entries = all;
          }
      }
    },
  );
  return (entries: entries, paging: paging, placeholder: placeholder);
}

String _emptyTitle(CommunityLikesQuery query, DateTime now) {
  if (query.period == CommunityLikesPeriod.today) {
    return query.isCurrent(now)
        ? 'No games liked yet today'
        : 'No games liked that day';
  }
  return 'No games liked in this period';
}

/// The ranked games, in rank order and in the viewer's own games view (the
/// Card / List / Grid toggle every games list shares). Boards carry their
/// like count on the corner; a scorecard has no board, so its count and
/// event ride on a line above it, as on the phone.
class _RankedGamesView extends ConsumerStatefulWidget {
  const _RankedGamesView({
    required this.tabId,
    required this.query,
    required this.player,
    required this.initialSelection,
    required this.onClearPlayer,
    this.readOnlyPresentation = false,
  });

  final String tabId;
  final CommunityLikesQuery query;
  final CommunityLikesPlayer? player;
  final _InitialRankingSelection initialSelection;
  final VoidCallback onClearPlayer;
  final bool readOnlyPresentation;

  @override
  ConsumerState<_RankedGamesView> createState() => _RankedGamesViewState();
}

class _RankedGamesViewState extends ConsumerState<_RankedGamesView>
    with LiveCardsScrollPause<_RankedGamesView> {
  /// The compact scorecard's likes line, and the gap under it.
  static const double _metaHeight = 22;

  final ScrollController _scroll = DesktopScrollController();
  int _columns = 1;

  @override
  String get liveCardsPauseReason => 'desktop_likes_scroll';

  @override
  void initState() {
    super.initState();
    // Cards scrolled past must not start Stockfish or fetch evals mid-fling.
    _scroll.addListener(markLiveCardsScrolling);
  }

  @override
  void dispose() {
    _scroll
      ..removeListener(markLiveCardsScrolling)
      ..dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final query = widget.query;
    final phone = isCompactWebLayout(context);
    final mode = ref.watch(gamesListViewModeProvider);
    final layout = phone ? mode.phoneLayout : mode.desktopLayout;
    final ranking = _watchRanking(
      ref,
      query,
      emptyTitle: _emptyTitle(query, now),
      initialSelection: widget.initialSelection,
    );
    final placeholder = ranking.placeholder;
    if (placeholder != null) return placeholder;

    final player = widget.player;
    final entries = [
      for (final entry in ranking.entries!)
        if (player == null || communityLikesEntryHasPlayer(entry, player))
          entry,
    ];
    final games = [for (final entry in entries) entry.game];
    final accessContext = communityLikesAccessContext(
      query,
      DesktopAction.openContent,
    );
    void open(GamesTourModel game) => openCommunityLikesGame(
      context,
      ref,
      game,
      query: query,
      routeGames: games,
    );

    final active =
        !widget.readOnlyPresentation &&
        ref.watch(
          desktopTabsProvider.select((tabs) => tabs.activeId == widget.tabId),
        );
    final compact = layout == DesktopCardLayout.compact;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (player != null)
          _PlayerFilterBar(player: player, onClear: widget.onClearPlayer),
        Expanded(
          child:
              entries.isEmpty
                  ? _Message(
                    title: 'No ranked games for ${player?.player.name}',
                    body: 'Their games may be on a later page of the ranking.',
                  )
                  : DesktopGameKeyboardFocus(
                    scopeId: 'community-likes-${query.hashCode}',
                    enabled: !phone && !widget.readOnlyPresentation,
                    ensureInitialSelectionVisible:
                        !phone && !widget.readOnlyPresentation,
                    games: games,
                    scrollController: _scroll,
                    resolveColumnCount: () => _columns,
                    onActivateGame: widget.readOnlyPresentation ? null : open,
                    builder: (context, selectedId, select, keyFor) {
                      Widget buildCard(BuildContext context, int i) {
                        final entry = entries[i];
                        final game = entry.game;
                        final card = LiveDesktopGameCard(
                          game: game,
                          tournamentTitle:
                              game.eventName ?? game.tourName ?? 'Likes',
                          layout: layout,
                          selected: !phone && selectedId == game.gameId,
                          // Drawn as Premium sees it, like
                          // Countrymen; a denied open (click or
                          // menu) shows the paywall instead.
                          accessContext: accessContext,
                          onTap: () => open(game),
                          streamingEnabled:
                              active && (!phone || query.isCurrent(now)),
                          allowStockfishFallback: !phone,
                          readOnlyPresentation: widget.readOnlyPresentation,
                        );
                        return DesktopGameKeyboardItem(
                          itemKey: keyFor(game.gameId),
                          gameId: game.gameId,
                          onSelect: select,
                          child:
                              compact
                                  ? Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      _LikesMeta(entry: entry),
                                      Expanded(
                                        child:
                                            phone &&
                                                    _LikesFooter.hasDetails(
                                                      game,
                                                    )
                                                ? PhonePairingFooter(
                                                  footer: _LikesFooter(
                                                    game: game,
                                                  ),
                                                  child: card,
                                                )
                                                : card,
                                      ),
                                    ],
                                  )
                                  : DesktopBoardLikeBadge(
                                    likes: entry.likes,
                                    child: card,
                                  ),
                        );
                      }

                      return CustomScrollView(
                        key:
                            phone
                                ? PageStorageKey((
                                  'likes-games',
                                  query,
                                  player?.key,
                                ))
                                : null,
                        controller: _scroll,
                        physics: const DesktopScrollPhysics(),
                        slivers: [
                          if (phone)
                            PhoneGameSliver(
                              itemCount: entries.length,
                              itemBuilder: buildCard,
                              extraHeight: compact ? _metaHeight : 0,
                              onColumnsResolved: (count) => _columns = count,
                            )
                          else
                            _DesktopRankingGrid(
                              layout: layout,
                              itemCount: entries.length,
                              itemBuilder: buildCard,
                              onColumnsResolved: (count) => _columns = count,
                            ),
                          SliverToBoxAdapter(
                            child: _LoadMore(
                              paging: ranking.paging,
                              onLoad:
                                  () =>
                                      ref
                                          .read(
                                            communityLikesPagesProvider(
                                              query,
                                            ).notifier,
                                          )
                                          .loadMore(),
                            ),
                          ),
                        ],
                      );
                    },
                  ),
        ),
      ],
    );
  }
}

class _DesktopRankingGrid extends StatelessWidget {
  const _DesktopRankingGrid({
    required this.layout,
    required this.itemCount,
    required this.itemBuilder,
    required this.onColumnsResolved,
  });
  final DesktopCardLayout layout;
  final int itemCount;
  final IndexedWidgetBuilder itemBuilder;
  final ValueChanged<int> onColumnsResolved;

  @override
  Widget build(BuildContext context) {
    final metrics = DesktopGameCardsFlow.metricsFor(layout);
    final delegate = SliverChildBuilderDelegate(
      itemBuilder,
      childCount: itemCount,
      addAutomaticKeepAlives: false,
    );
    final inset = PageInset.of(context);
    return SliverPadding(
      padding: EdgeInsets.fromLTRB(inset, 0, inset, PageGrid.space4),
      sliver: SliverLayoutBuilder(
        builder: (context, constraints) {
          final columns = DesktopGameCardsFlow.columnCountForWidth(
            layout,
            constraints.crossAxisExtent,
          );
          onColumnsResolved(columns);
          return SliverGrid(
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: columns,
              mainAxisSpacing: metrics.spacing,
              crossAxisSpacing: metrics.spacing,
              mainAxisExtent:
                  DesktopGameCardsFlow.cellHeightFor(
                    layout,
                    constraints.crossAxisExtent,
                    columns,
                  ) +
                  (layout == DesktopCardLayout.compact
                      ? _RankedGamesViewState._metaHeight
                      : 0),
            ),
            delegate: delegate,
          );
        },
      ),
    );
  }
}

class _LikesFooter extends StatelessWidget {
  const _LikesFooter({required this.game});

  static bool hasDetails(GamesTourModel game) =>
      game.bucketDate != null ||
      game.eco?.trim().isNotEmpty == true ||
      game.openingName?.trim().isNotEmpty == true;

  final GamesTourModel game;

  @override
  Widget build(BuildContext context) {
    final opening = [
      game.eco,
      game.openingName,
    ].whereType<String>().where((s) => s.trim().isNotEmpty).join(' ');
    final date = game.bucketDate;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10),
      child: DefaultTextStyle.merge(
        style: TextStyle(
          color: context.chessColors.foreground,
          fontSize: 11,
          fontWeight: FontWeight.w500,
        ),
        child: Row(
          children: [
            Expanded(
              child: Text(
                opening,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            if (date != null) ...[
              const SizedBox(width: 6),
              Text(DateFormat.yMMMd('en_US').format(date), maxLines: 1),
            ],
          ],
        ),
      ),
    );
  }
}

/// "♥ 1.2K · Sinquefield Cup" over a scorecard: the card has no board for
/// the heart, so the count rides here with the game's event.
class _LikesMeta extends StatelessWidget {
  const _LikesMeta({required this.entry});

  final CommunityLikesEntry entry;

  @override
  Widget build(BuildContext context) {
    final game = entry.game;
    final event = (game.eventName ?? game.tourName)?.trim();
    const muted = Color(0xB3FFFFFF);
    return Semantics(
      label: [
        communityLikesLabel(entry.likes),
        if (event != null && event.isNotEmpty) event,
      ].join(', '),
      excludeSemantics: true,
      child: SizedBox(
        height: _RankedGamesViewState._metaHeight,
        child: Padding(
          padding: const EdgeInsets.only(left: 4, bottom: 6),
          child: Row(
            children: [
              const Icon(Icons.favorite_rounded, size: 12, color: muted),
              const SizedBox(width: 5),
              Text(
                compactLikeCount(entry.likes),
                style: TextStyle(
                  color: context.chessColors.foreground,
                  fontSize: 12,
                  height: 1,
                  fontWeight: FontWeight.w700,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
              if (event != null && event.isNotEmpty) ...[
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    event,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: muted,
                      fontSize: 12,
                      height: 1,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _PlayerFilterBar extends StatelessWidget {
  const _PlayerFilterBar({required this.player, required this.onClear});

  final CommunityLikesPlayer player;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final inset = _likesInset(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(inset, 0, inset, 12),
      child: Row(
        children: [
          Flexible(
            child: Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: 'Games with ',
                    style: TextStyle(color: context.chessColors.secondary),
                  ),
                  TextSpan(
                    text: player.player.name,
                    style: TextStyle(
                      color: context.chessColors.foreground,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 13),
            ),
          ),
          const SizedBox(width: 12),
          _LikesActionButton(
            label: 'All games',
            icon: Icons.close_rounded,
            height: 30,
            onPress: onClear,
          ),
        ],
      ),
    );
  }
}

class _LoadMore extends StatelessWidget {
  const _LoadMore({required this.paging, required this.onLoad});

  final CommunityLikesPagingState paging;
  final VoidCallback onLoad;

  @override
  Widget build(BuildContext context) {
    if (!paging.hasMore) return const SizedBox(height: 16);
    if (paging.loading) return const _Spinner();
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 28),
      child: Center(
        child: _LikesActionButton(
          label: paging.failed ? 'Retry' : 'Show more',
          icon:
              paging.failed ? Icons.refresh_rounded : Icons.expand_more_rounded,
          onPress: onLoad,
        ),
      ),
    );
  }
}

/// Everyone with a game in the loaded ranking, most liked first. A click
/// narrows Games to their games; the profile opens from the trailing action.
class _RankedPlayersView extends ConsumerWidget {
  const _RankedPlayersView({
    required this.query,
    required this.selected,
    required this.initialSelection,
    required this.onPick,
  });

  final CommunityLikesQuery query;
  final CommunityLikesPlayer? selected;
  final _InitialRankingSelection initialSelection;
  final ValueChanged<CommunityLikesPlayer> onPick;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final now = DateTime.now();
    final ranking = _watchRanking(
      ref,
      query,
      emptyTitle: _emptyTitle(query, now),
      initialSelection: initialSelection,
    );
    final placeholder = ranking.placeholder;
    if (placeholder != null) return placeholder;
    final players = aggregateCommunityLikesPlayers(ranking.entries!);
    final phone = isCompactWebLayout(context);

    return DesktopScrollHost(
      child: ListView.builder(
        physics: const DesktopScrollPhysics(),
        key: phone ? PageStorageKey(('likes-players', query)) : null,
        padding:
            phone
                ? const EdgeInsets.only(bottom: 24)
                // The rank column's text sits 3 px in from the rows, so
                // the header's "#" and the ranks share the grid's edge.
                : EdgeInsets.fromLTRB(
                  PageInset.of(context) - 3,
                  0,
                  PageInset.of(context),
                  24,
                ),
        addAutomaticKeepAlives: false,
        itemCount: players.length + 2,
        itemBuilder: (context, index) {
          if (index == 0) {
            if (phone) return const SizedBox.shrink();
            return const Padding(
              padding: EdgeInsets.only(bottom: 6),
              child: _PlayerColumnsHeader(),
            );
          }
          if (index == players.length + 1) {
            return _LoadMore(
              paging: ranking.paging,
              onLoad:
                  () =>
                      ref
                          .read(communityLikesPagesProvider(query).notifier)
                          .loadMore(),
            );
          }
          final row = players[index - 1];
          return _PlayerRow(
            key: ValueKey('community_likes_player_${row.key}'),
            row: row,
            selected: selected?.key == row.key,
            onPick: () => onPick(row),
          );
        },
      ),
    );
  }
}

const double _kRankColumn = 36;
const double _kRatingColumn = 56;
const double _kGamesColumn = 64;
const double _kLikesColumn = 72;
const double _kProfileColumn = 40;

/// The number columns take a wide page's extra room ([PageGrid.columnGrowth]).
double _numbersGrowth(double width) => PageGrid.columnGrowth(
  width,
  _kRatingColumn + _kGamesColumn + _kLikesColumn,
  fixedWidth: _kRankColumn + 14 + _kProfileColumn,
);

class _PlayerColumnsHeader extends StatelessWidget {
  const _PlayerColumnsHeader();

  static TextStyle _style(BuildContext context) => TextStyle(
    color: context.chessColors.muted,
    fontSize: 11.5,
    fontWeight: FontWeight.w600,
  );

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder:
          (context, bounds) =>
              _columns(context, _numbersGrowth(bounds.maxWidth)),
    );
  }

  Widget _columns(BuildContext context, double growth) {
    return Padding(
      padding: EdgeInsets.fromLTRB(3, 0, 0, 0),
      child: Row(
        children: [
          SizedBox(
            width: _kRankColumn,
            child: Text(
              '#',
              textAlign: TextAlign.right,
              style: _style(context),
            ),
          ),
          SizedBox(width: 14),
          Expanded(child: Text('Player', style: _style(context))),
          SizedBox(
            width: _kRatingColumn * growth,
            child: Text(
              'Rating',
              textAlign: TextAlign.right,
              style: _style(context),
            ),
          ),
          SizedBox(
            width: _kGamesColumn * growth,
            child: Text(
              'Games',
              textAlign: TextAlign.right,
              style: _style(context),
            ),
          ),
          SizedBox(
            width: _kLikesColumn * growth,
            child: Text(
              'Likes',
              textAlign: TextAlign.right,
              style: _style(context),
            ),
          ),
          SizedBox(width: _kProfileColumn),
        ],
      ),
    );
  }
}

class _PlayerRow extends ConsumerStatefulWidget {
  const _PlayerRow({
    super.key,
    required this.row,
    required this.selected,
    required this.onPick,
  });

  final CommunityLikesPlayer row;
  final bool selected;
  final VoidCallback onPick;

  @override
  ConsumerState<_PlayerRow> createState() => _PlayerRowState();
}

class _PlayerRowState extends ConsumerState<_PlayerRow> {
  bool _hovered = false;

  void _openProfile() {
    final p = widget.row.player;
    final title = p.title.trim();
    final fed = p.countryCode.trim();
    openPlayerProfile(
      ref,
      PlayerProfileArgs(
        playerName: p.name,
        fideId: p.fideId,
        title: title.isEmpty ? null : title,
        federation: fed.isEmpty ? null : fed,
        rating: p.rating > 0 ? p.rating : null,
        gamebasePlayerId: p.gamebasePlayerId,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final row = widget.row;
    final p = row.player;
    if (isCompactWebLayout(context)) {
      final favorite = ref.watch(
        favoritePlayersProviderNew.select(
          (state) =>
              state.valueOrNull?.any(
                (player) => favoritePlayerMatchesIdentity(
                  player,
                  fideId: p.fideId?.toString(),
                  playerName: p.name,
                ),
              ) ==
              true,
        ),
      );
      final likes = communityLikesLabel(row.likes);
      final games = row.games == 1 ? '1 game' : '${row.games} games';
      return Row(
        children: [
          Expanded(
            child: Semantics(
              onLongPress: _openProfile,
              onLongPressHint: 'Open profile',
              child: GestureDetector(
                excludeFromSemantics: true,
                onLongPress: _openProfile,
                child: PhoneStandingRow(
                  rank: row.rank,
                  semanticsLabel:
                      '${row.rank}, ${p.title} ${p.name}, ${p.rating}, $games, $likes. Show games.',
                  player: PlayerStandingModel(
                    name: p.name,
                    fideId: p.fideId,
                    gamebasePlayerId: p.gamebasePlayerId,
                    countryCode: p.countryCode,
                    title: p.title,
                    score: p.rating,
                    scoreChange: 0,
                    matchScore: null,
                  ),
                  onOpenScoreCard: widget.onPick,
                  trailing: Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        likes,
                        style: TextStyle(
                          color: context.chessColors.foreground,
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      Text(
                        games,
                        style: TextStyle(
                          color: context.chessColors.secondary,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          PhoneEventButton(
            label: favorite ? 'Remove favorite player' : 'Favorite this player',
            icon: Icon(
              favorite ? Icons.star_rounded : Icons.star_border_rounded,
              color:
                  favorite
                      ? context.chessColors.accent
                      : context.chessColors.secondary,
            ),
            onPress:
                () => setDesktopPlayerFavorite(
                  context,
                  ref,
                  favorite: !favorite,
                  playerName: p.name,
                  fideId: p.fideId?.toString(),
                  countryCode: p.countryCode,
                  title: p.title,
                  rating: p.rating,
                  gamebasePlayerId: p.gamebasePlayerId,
                ),
          ),
        ],
      );
    }
    return Semantics(
      button: true,
      selected: widget.selected,
      label:
          '${row.rank}, ${p.name}, ${row.games == 1 ? '1 game' : '${row.games} games'}, '
          '${communityLikesLabel(row.likes)}. Shows their games.',
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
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
        child: DesktopKeyboardAction(
          excludeChildFocus: false,
          onPress: widget.onPick,
          child: LayoutBuilder(
            builder:
                (context, bounds) =>
                    _numbers(context, _numbersGrowth(bounds.maxWidth)),
          ),
        ),
      ),
    );
  }

  Widget _numbers(BuildContext context, double growth) {
    final row = widget.row;
    final p = row.player;
    const tabular = [FontFeature.tabularFigures()];
    return AnimatedContainer(
      duration: const Duration(milliseconds: 100),
      curve: Curves.easeOutCubic,
      constraints: const BoxConstraints(minHeight: 40),
      decoration: librarySelectedRowDecoration(
        context,
        selected: widget.selected,
        hovered: _hovered,
      ),
      child: Row(
        children: [
          SizedBox(
            width: _kRankColumn,
            child: Text(
              '${row.rank}',
              textAlign: TextAlign.right,
              style: TextStyle(
                color: context.chessColors.muted,
                fontSize: 12,
                fontFeatures: tabular,
              ),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: LibraryTablePlayerCell(
              name: p.name,
              federation: p.countryCode,
              fideId: p.fideId,
              title: p.title,
              abbreviate: false,
            ),
          ),
          SizedBox(
            width: _kRatingColumn * growth,
            child: Text(
              p.rating > 0 ? '${p.rating}' : '',
              textAlign: TextAlign.right,
              style: TextStyle(
                color: context.chessColors.foreground,
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                fontFeatures: tabular,
              ),
            ),
          ),
          SizedBox(
            width: _kGamesColumn * growth,
            child: Text(
              '${row.games}',
              textAlign: TextAlign.right,
              style: TextStyle(
                color: context.chessColors.secondary,
                fontSize: 12,
                fontFeatures: tabular,
              ),
            ),
          ),
          SizedBox(
            width: _kLikesColumn * growth,
            child: Text(
              compactLikeCount(row.likes),
              textAlign: TextAlign.right,
              style: TextStyle(
                color: context.chessColors.foreground,
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                fontFeatures: tabular,
              ),
            ),
          ),
          SizedBox(
            width: _kProfileColumn,
            child: Center(
              child: DesktopTooltip(
                message: 'Open profile',
                child: FTheme(
                  data: context.chessColors.forui,
                  child: FButton.icon(
                    style: FButtonStyle.ghost(),
                    onPress: _openProfile,
                    child: Icon(
                      Icons.north_east_rounded,
                      size: 16,
                      color:
                          _hovered || widget.selected
                              ? context.chessColors.foreground
                              : context.chessColors.secondary,
                    ),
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

/// What the ranking is, what is free, and where the user's own likes live.
class _LikesAboutView extends ConsumerWidget {
  const _LikesAboutView({required this.onMyLikes});
  final VoidCallback onMyLikes;

  static const List<(String, String)> _rules = [
    (
      'Games',
      'The most liked games of the chosen day, week, month or year. A game '
          'needs two likes in that period to rank.',
    ),
    (
      'Players',
      'Everyone in those games, ranked by the likes their games drew. Pick '
          'a player to see their ranked games.',
    ),
    (
      'Liking',
      'Open a game and press its heart to like it. Sign in to keep your '
          'likes across devices. Press again to remove a like.',
    ),
    (
      'Free',
      "Browse all rankings and open games from today’s list for free. "
          'Premium lets you open games from any period.',
    ),
  ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return DesktopScrollHost(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          _likesInset(context),
          isCompactWebLayout(context) ? 12 : 0,
          _likesInset(context),
          32,
        ),
        child: Align(
          alignment: Alignment.topLeft,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (isCompactWebLayout(context)) ...[
                  DesktopTappable(
                    onPress: onMyLikes,
                    child: Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: context.chessColors.hover,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            Icons.favorite_rounded,
                            size: 26,
                            color: context.chessColors.accent,
                          ),
                          SizedBox(width: 14),
                          Expanded(
                            child: Text(
                              'My Likes',
                              style: TextStyle(
                                color: context.chessColors.foreground,
                                fontSize: 16,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          Icon(
                            FIcons.chevronRight,
                            size: 19,
                            color: context.chessColors.secondary,
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 24),
                ],
                Text(
                  'Games the community loves.',
                  style: PageTitleRow.sectionStyle.copyWith(
                    color: context.chessColors.foreground,
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  'Every like on ChessEver, on desktop, web and phone, counts '
                  'toward one shared ranking.',
                  style: TextStyle(
                    color: context.chessColors.secondary,
                    fontSize: 13.5,
                    height: 1.5,
                  ),
                ),
                const SizedBox(height: 28),
                Table(
                  columnWidths: const {
                    0: IntrinsicColumnWidth(),
                    1: FlexColumnWidth(),
                  },
                  children: [
                    for (var i = 0; i < _rules.length; i++)
                      TableRow(
                        children: [
                          Padding(
                            padding: EdgeInsets.only(
                              right: 20,
                              bottom: i == _rules.length - 1 ? 0 : 14,
                            ),
                            child: Text(
                              _rules[i].$1,
                              style: TextStyle(
                                color: context.chessColors.secondary,
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                height: 1.5,
                              ),
                            ),
                          ),
                          Padding(
                            padding: EdgeInsets.only(
                              bottom: i == _rules.length - 1 ? 0 : 14,
                            ),
                            child: Text(
                              _rules[i].$2,
                              style: TextStyle(
                                color: context.chessColors.foreground,
                                fontSize: 13,
                                height: 1.5,
                              ),
                            ),
                          ),
                        ],
                      ),
                  ],
                ),
                if (!isCompactWebLayout(context)) ...[
                  const SizedBox(height: 30),
                  Text(
                    'The games you liked are saved in Library, under My Likes. '
                    'Most liked there brings you back here.',
                    style: TextStyle(
                      color: context.chessColors.secondary,
                      fontSize: 13,
                      height: 1.5,
                    ),
                  ),
                ],
                SizedBox(height: isCompactWebLayout(context) ? 24 : 12),
                Align(
                  alignment: Alignment.centerLeft,
                  child: _LikesActionButton(
                    label: 'Open Library',
                    icon: Icons.collections_bookmark_outlined,
                    onPress:
                        () => ref
                            .read(desktopTabsProvider.notifier)
                            .open(TabKind.library),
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

Widget _emptyRankingMessage(String title) => _Message(
  title: title,
  body:
      'A game enters the ranking once two people like it. '
      'Open a game and press its heart to add yours.',
);

/// Chooses a populated initial ranking only. An explicit period/date selection
/// remains authoritative even when it is empty or an older lookup completes.
class _EmptyRankingFallback extends ConsumerStatefulWidget {
  const _EmptyRankingFallback({
    super.key,
    required this.query,
    required this.emptyTitle,
    required this.initialSelection,
  });

  final CommunityLikesQuery query;
  final String emptyTitle;
  final _InitialRankingSelection initialSelection;

  @override
  ConsumerState<_EmptyRankingFallback> createState() =>
      _EmptyRankingFallbackState();
}

class _EmptyRankingFallbackState extends ConsumerState<_EmptyRankingFallback> {
  bool _searching = true;

  @override
  void initState() {
    super.initState();
    _fallBack();
  }

  Future<void> _fallBack() async {
    final origin = widget.query;
    final initialSelection = widget.initialSelection;
    bool isCurrent() {
      if (!mounted || !initialSelection.automatic) return false;
      return CommunityLikesQuery(
            ref.read(communityLikesPeriodProvider),
            ref.read(communityLikesDayProvider) ?? DateTime.now(),
          ) ==
          origin;
    }

    final pick = await firstRankedCommunityLikesQuery(
      communityLikesFallbackQueries(origin),
      (query) => ref.read(communityLikesProvider(query).future),
      canContinue: isCurrent,
    );
    if (!isCurrent()) {
      if (mounted) setState(() => _searching = false);
      return;
    }
    initialSelection.complete();
    if (pick != null) {
      final now = DateTime.now();
      ref.read(communityLikesPeriodProvider.notifier).state = pick.period;
      ref.read(communityLikesDayProvider.notifier).state =
          pick.isCurrent(now) ? null : pick.start;
      return;
    }
    setState(() => _searching = false);
  }

  @override
  Widget build(BuildContext context) {
    if (_searching) return const _Spinner();
    return _emptyRankingMessage(widget.emptyTitle);
  }
}

class _Spinner extends StatelessWidget {
  const _Spinner();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.all(24),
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

/// A signed-out visitor whose public ranking preview did not arrive: a calm
/// note, a retry, the way in to the full ranking and somewhere else to go.
class _VisitorRankingUnavailable extends StatelessWidget {
  const _VisitorRankingUnavailable({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return DesktopFriendlyState(
      icon: Icons.favorite_border_rounded,
      title: 'Community favorites are resting for a moment',
      message:
          "The most liked games will be back shortly. Sign in to see the "
          'full Likes ranking, or browse live events meanwhile.',
      primaryAction: DesktopFriendlyAction(
        label: 'Retry',
        icon: Icons.refresh_rounded,
        onPress: onRetry,
      ),
      secondaryAction: DesktopFriendlyAction(
        label: 'Sign in',
        icon: Icons.login_rounded,
        onPress: () => requestWebAccount(context, 'see the full Likes ranking'),
      ),
      tertiaryAction: DesktopFriendlyAction(
        label: 'Browse events',
        icon: Icons.emoji_events_outlined,
        onPress:
            () => openDesktopPaneFromContainer(
              ProviderScope.containerOf(context, listen: false),
              DesktopPane.events,
            ),
      ),
    );
  }
}

class _Message extends StatelessWidget {
  const _Message({
    required this.title,
    required this.body,
    this.actionLabel,
    this.onAction,
  });

  final String title;
  final String body;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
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
            const SizedBox(height: 6),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Text(
                body,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: context.chessColors.secondary,
                  fontSize: 13,
                ),
              ),
            ),
            if (actionLabel != null && onAction != null) ...[
              const SizedBox(height: 12),
              _LikesActionButton(
                label: actionLabel!,
                icon: Icons.refresh_rounded,
                onPress: onAction,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Preserve the shell's toolbar appearance while making every ranking action
/// reachable with one Tab stop, Enter and Space.
class _LikesActionButton extends StatelessWidget {
  const _LikesActionButton({
    required this.label,
    required this.icon,
    required this.onPress,
    this.height = 34,
  });

  final String label;
  final IconData icon;
  final VoidCallback? onPress;
  final double height;

  @override
  Widget build(BuildContext context) => DesktopKeyboardAction(
    label: label,
    onPress: onPress,
    child: DesktopToolbarPillButton(
      label: label,
      icon: icon,
      height: height,
      onPress: onPress,
    ),
  );
}
