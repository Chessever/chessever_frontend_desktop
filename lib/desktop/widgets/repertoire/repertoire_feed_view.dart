import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:intl/intl.dart';

import 'package:chessever/desktop/events/phone_event_header.dart';
import 'package:chessever/desktop/events/phone_games.dart' show isPhoneLiveGame;
import 'package:chessever/desktop/panes/desktop_smart_event_pane.dart'
    show formatSmartEventDayLabel;
import 'package:chessever/desktop/repertoire/my_repertoire_provider.dart';
import 'package:chessever/desktop/repertoire/repertoire_actions.dart';
import 'package:chessever/desktop/repertoire/repertoire_entry.dart';
import 'package:chessever/desktop/repertoire/repertoire_feed.dart';
import 'package:chessever/desktop/repertoire/repertoire_match.dart';
import 'package:chessever/desktop/shell/compact_web_layout.dart';
import 'package:chessever/desktop/shell/phone_scroll_actions.dart';
import 'package:chessever/desktop/shell/phone_web_home.dart'
    show PhoneGlassButton;
import 'package:chessever/desktop/state/desktop_tabs.dart';
import 'package:chessever/desktop/widgets/desktop_context_menu.dart';
import 'package:chessever/desktop/widgets/desktop_game_section_heading.dart';
import 'package:chessever/desktop/widgets/desktop_dialog.dart';
import 'package:chessever/desktop/widgets/desktop_dialog_button.dart';
import 'package:chessever/desktop/widgets/desktop_game_card.dart'
    show DesktopCardLayout, GamesListViewModeDesktopX;
import 'package:chessever/desktop/widgets/desktop_game_filter_dialog.dart';
import 'package:chessever/desktop/widgets/desktop_position_games_table.dart';
import 'package:chessever/desktop/widgets/desktop_scroll_controller.dart';
import 'package:chessever/desktop/widgets/desktop_spinner.dart';
import 'package:chessever/desktop/widgets/desktop_tappable.dart';
import 'package:chessever/desktop/widgets/desktop_toast.dart';
import 'package:chessever/desktop/widgets/desktop_toolbar_pill_button.dart';
import 'package:chessever/desktop/widgets/live_cards_scroll_pause.dart';
import 'package:chessever/desktop/widgets/phone_discovery.dart';
import 'package:chessever/desktop/widgets/repertoire/repertoire_ui.dart';
import 'package:chessever/desktop/widgets/spring_scroll_physics.dart';
import 'package:chessever/desktop/widgets/tournament_games_view.dart'
    show LiveDesktopGameCard, openTournamentGameTab;
import 'package:chessever/repository/gamebase/search/gamebase_search_models.dart';
import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever/screens/tour_detail/games_tour/providers/games_list_view_mode_provider.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:chessever/widgets/game_filter/game_filter_model.dart';

part 'phone_repertoire_feed.dart';

/// How often a feed on screen reads its newest day again (the phone's
/// "about every 30 seconds").
const Duration kRepertoireRefreshInterval = Duration(seconds: 30);

/// One feed of Repertoire games: the whole repertoire's, or one entry's
/// under its board.
class RepertoireFeedView extends ConsumerStatefulWidget {
  const RepertoireFeedView.whole({
    super.key,
    required this.account,
    required List<RepertoireEntry> this.entries,
    required this.filters,
    required this.open,
    required this.onOpenSaved,
    this.active = true,
  }) : entry = null,
       onRemove = null,
       onBack = null;

  const RepertoireFeedView.entry({
    super.key,
    required this.account,
    required RepertoireEntry this.entry,
    required this.filters,
    required this.open,
    required VoidCallback this.onRemove,
    this.onBack,
    this.active = true,
  }) : entries = null,
       onOpenSaved = null;

  final String? account;

  /// The one entry on show, or null for the whole repertoire.
  final RepertoireEntry? entry;

  /// Every saved entry, for the whole repertoire.
  final List<RepertoireEntry>? entries;

  /// The reader's pace, band and sort, shared by every feed.
  final GameFilter filters;

  /// Whether the games may be shown ([repertoireUnionGamesOpen],
  /// [repertoireEntryGamesOpen]).
  final bool open;

  /// Offscreen pages can keep their scroll offset without refreshing boards.
  final bool active;

  final VoidCallback? onRemove;

  /// Back to the whole repertoire, where the pane is one column.
  final VoidCallback? onBack;

  /// Shows the saved list, where the pane is one column.
  final VoidCallback? onOpenSaved;

  @override
  ConsumerState<RepertoireFeedView> createState() => _RepertoireFeedViewState();
}

class _RepertoireFeedViewState extends ConsumerState<RepertoireFeedView>
    with LiveCardsScrollPause<RepertoireFeedView> {
  final _scroll = DesktopScrollController();
  Timer? _refresh;

  @override
  late final String liveCardsPauseReason =
      'desktop_repertoire_scroll_${widget.entry?.id ?? 'whole'}';

  RepertoireMatch get _match =>
      widget.entry?.match ??
      RepertoireMatch.union([
        for (final entry in widget.entries ?? const <RepertoireEntry>[])
          entry.match,
      ]);

  RepertoireFeedKey get _key =>
      RepertoireFeedKey(_match, RepertoireFeedFilter.of(widget.filters));

  /// The positions a game opens on, best first (the phone's `replayFens`).
  List<String> get _replay {
    final entry = widget.entry;
    if (entry != null) {
      return [if (entry.boardFen case final fen?) fen];
    }
    final entries = widget.entries ?? const <RepertoireEntry>[];
    return repertoireReplayFens(
      openings: [
        for (final entry in entries)
          if (entry.opening case final opening?) opening,
      ],
      positions: [
        for (final entry in entries)
          if (entry.position case final position?) position,
      ],
    );
  }

  @override
  void initState() {
    super.initState();
    _refresh = Timer.periodic(kRepertoireRefreshInterval, (_) {
      // Only a feed the reader can see reads again.
      if (!mounted ||
          !widget.active ||
          !widget.open ||
          !TickerMode.valuesOf(context).enabled) {
        return;
      }
      unawaited(ref.read(repertoireFeedProvider(_key).notifier).refresh());
    });
  }

  @override
  void dispose() {
    _refresh?.cancel();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _editView() async {
    final next = await showDesktopGameFilterDialog(
      context: context,
      currentFilter: widget.filters,
      sections: const {
        DesktopGameFilterSection.timeControl,
        DesktopGameFilterSection.rating,
      },
    );
    if (next == null || !mounted) return;
    await _saveFilters(
      widget.filters.copyWith(
        timeControl: next.timeControl,
        minRating: next.minRating,
        maxRating: next.maxRating,
      ),
    );
  }

  Future<void> _saveFilters(GameFilter filters) async {
    final saved = await ref
        .read(myRepertoireProvider(widget.account).notifier)
        .setFilters(filters);
    if (!saved && mounted) {
      showDesktopToast(context, 'Couldn’t save your view.', error: true);
    }
  }

  Future<void> _pickSort(Offset at) async {
    final current = widget.filters.sorts.firstOrNull;
    final choice = await showDesktopContextMenu<RepertoireSortChoice>(
      context: context,
      position: at,
      width: 220,
      entries: [
        for (final choice in RepertoireSortChoice.values)
          DesktopContextMenuItem(
            value: choice,
            icon:
                choice.matches(current)
                    ? Icons.check_rounded
                    : Icons.sort_rounded,
            label: choice.label,
          ),
      ],
    );
    if (choice == null || !mounted) return;
    await _saveFilters(
      widget.filters.copyWith(
        sorts: [if (choice.criterion case final criterion?) criterion],
      ),
    );
  }

  void _openGame(GamesTourModel game, List<GamesTourModel> route) {
    unawaited(
      openTournamentGameTab(
        ref,
        game,
        game.tourName ?? game.eventName ?? 'Repertoire',
        routeTitle: widget.entry?.title ?? 'Repertoire',
        routeGames: route,
        initialFenCandidates: _replay,
      ),
    );
  }

  void _openOlderGames(String fen, String title) {
    if (isCompactWebLayout(context)) {
      unawaited(
        showDesktopDialog<void>(context, child: _PhoneHistory(fen: fen)),
      );
      return;
    }
    unawaited(
      showDesktopDialog<void>(
        context,
        builder:
            (dialogContext) => RepertoireDialogFrame(
              width: 1080,
              padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
              child: SizedBox(
                height: 620,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                'Every game that reached this position',
                                style: RepertoireType.heading,
                              ),
                              const SizedBox(height: 2),
                              Text(
                                title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: RepertoireType.meta,
                              ),
                            ],
                          ),
                        ),
                        DesktopDialogButton(
                          label: 'Close',
                          onPress: () => Navigator.of(dialogContext).pop(),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    Expanded(
                      child: DesktopPositionGamesTable(
                        fen: fen,
                        exactFenSearch: true,
                      ),
                    ),
                  ],
                ),
              ),
            ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final view = RepertoireFeedFilter.of(widget.filters);
    final entry = widget.entry;
    final phone = isCompactWebLayout(context);
    final header =
        entry == null
            ? _WholeHeader(
              view: view,
              showControls: widget.open,
              onEditView: _editView,
              onPickSort: _pickSort,
            )
            : _EntryHeader(
              entry: entry,
              view: view,
              showControls: widget.open,
              onEditView: _editView,
              onPickSort: _pickSort,
              onRemove: widget.onRemove!,
              onBack: widget.onBack,
            );
    if (!widget.open) {
      return ListView(
        physics: const DesktopScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 32),
        children: [
          if (!phone)
            header
          else if (entry != null)
            _PhoneEntryStrip(entry: entry, onRemove: widget.onRemove!),
          const SizedBox(height: 24),
          _LockedGames(
            whole: entry == null,
            onPlans: () => askRepertoireGamesPremium(context, ref),
            onOpenSaved: widget.onOpenSaved,
          ),
        ],
      );
    }
    final key = _key;
    final state = ref.watch(repertoireFeedProvider(key));
    final active = widget.active && TickerMode.valuesOf(context).enabled;
    final canLoadOlder =
        active &&
        state.hasMore &&
        state.error == null &&
        !state.loadingOlder &&
        !state.loading;
    return NotificationListener<ScrollUpdateNotification>(
      onNotification: (notification) {
        if (!active || notification.depth != 0) return false;
        markLiveCardsScrolling();
        if (canLoadOlder && notification.metrics.extentAfter < 600) {
          unawaited(ref.read(repertoireFeedProvider(key).notifier).loadOlder());
        }
        return false;
      },
      child: LayoutBuilder(
        builder: (context, constraints) {
          if (phone) {
            return _PhoneRepertoireFeed(
              key: ValueKey((widget.account, entry?.id, key)),
              feed: widget,
              feedKey: key,
              data: state,
              active: active,
              scroll: _scroll,
              onOpen: _openGame,
              onHistory: _openOlderGames,
            );
          }
          // A sparse day can fit entirely below the header. Until the grid
          // scrolls there is no scroll update to request the next day.
          if (canLoadOlder) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (!mounted ||
                  !widget.active ||
                  !widget.open ||
                  !_scroll.hasClients ||
                  !TickerMode.valuesOf(context).enabled ||
                  isCompactWebLayout(context) ||
                  key != _key ||
                  !identical(ref.read(repertoireFeedProvider(key)), state)) {
                return;
              }
              final position = _scroll.position;
              if (position.hasContentDimensions &&
                  position.viewportDimension > 0 &&
                  position.maxScrollExtent <= 0) {
                unawaited(
                  ref.read(repertoireFeedProvider(key).notifier).loadOlder(),
                );
              }
            });
          }
          const gutter = 24.0;
          const spacing = 8.0;
          const minTileWidth = 248.0;
          final columns = math.max(
            1,
            ((constraints.maxWidth - gutter * 2 + spacing) /
                    (minTileWidth + spacing))
                .floor(),
          );
          final route = sortRepertoireGames(state.all, view);
          final live = sortRepertoireGames(state.live, view);
          final liveIds = {for (final game in live) game.gameId};
          final groups = <({String label, List<GamesTourModel> games})>[
            if (live.isNotEmpty) (label: 'Live', games: live),
            if (view.sort == null)
              for (final day in state.days)
                if ([
                      for (final game in day.games)
                        if (!liveIds.contains(game.gameId)) game,
                    ]
                    case final games when games.isNotEmpty)
                  (label: formatSmartEventDayLabel(day.day), games: games)
                else
                  ...<({String label, List<GamesTourModel> games})>[]
            else if ([
                  for (final game in route)
                    if (!liveIds.contains(game.gameId)) game,
                ]
                case final games when games.isNotEmpty)
              (label: RepertoireSortChoice.of(view.sort).label, games: games),
          ];
          final history = entry?.historyFen;
          return CustomScrollView(
            controller: _scroll,
            physics: const DesktopScrollPhysics(),
            slivers: [
              SliverPadding(
                padding: const EdgeInsets.symmetric(horizontal: gutter),
                sliver: SliverToBoxAdapter(child: header),
              ),
              if (state.loading && state.days.isEmpty)
                const SliverToBoxAdapter(child: _FeedSpinner())
              else if (state.error != null && state.days.isEmpty)
                SliverToBoxAdapter(
                  child: _FeedNote(
                    text: state.error!,
                    action: DesktopToolbarPillButton(
                      label: 'Try again',
                      icon: Icons.refresh_rounded,
                      onPress:
                          () => unawaited(
                            ref
                                .read(repertoireFeedProvider(key).notifier)
                                .reload(),
                          ),
                    ),
                  ),
                )
              else if (groups.isEmpty)
                SliverToBoxAdapter(
                  child: _FeedNote(
                    text:
                        view.narrowed
                            ? 'No recent games in this pace and rating band.'
                            : entry == null
                            ? 'No recent games in your repertoire yet.'
                            : history == null
                            ? 'No recent games in this opening yet.'
                            : 'No recent games here yet.',
                  ),
                ),
              for (var i = 0; i < groups.length; i++) ...[
                SliverPadding(
                  padding: EdgeInsets.fromLTRB(
                    gutter,
                    i == 0 ? 20 : 24,
                    gutter,
                    10,
                  ),
                  sliver: SliverToBoxAdapter(
                    child: DesktopGameSectionHeading(
                      label: groups[i].label,
                      gameCount: groups[i].games.length,
                    ),
                  ),
                ),
                SliverPadding(
                  padding: const EdgeInsets.symmetric(horizontal: gutter),
                  sliver: SliverGrid(
                    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: columns,
                      mainAxisSpacing: spacing,
                      crossAxisSpacing: spacing,
                      childAspectRatio: 0.95,
                    ),
                    delegate: SliverChildBuilderDelegate(
                      (context, index) {
                        final game = groups[i].games[index];
                        return LiveDesktopGameCard(
                          key: ValueKey<String>('repertoire:${game.gameId}'),
                          game: game,
                          tournamentTitle:
                              game.tourName ?? game.eventName ?? 'Repertoire',
                          routeTitle: widget.entry?.title ?? 'Repertoire',
                          routeGames: route,
                          layout: DesktopCardLayout.grid,
                          onTap: () => _openGame(game, route),
                        );
                      },
                      childCount: groups[i].games.length,
                      addAutomaticKeepAlives: false,
                    ),
                  ),
                ),
              ],
              if (state.loadingOlder)
                const SliverToBoxAdapter(child: _FeedSpinner())
              else if (state.error != null && state.days.isNotEmpty)
                SliverToBoxAdapter(
                  child: _FeedNote(
                    text: state.error!,
                    action: DesktopToolbarPillButton(
                      label: 'Load older games',
                      icon: Icons.history_rounded,
                      onPress:
                          () => unawaited(
                            ref
                                .read(repertoireFeedProvider(key).notifier)
                                .loadOlder(),
                          ),
                    ),
                  ),
                ),
              // The feed reaches back only as far as the server indexed a
              // position's games; a position's own way on is every game
              // Gamebase holds for it.
              if (!state.loading && !state.hasMore && state.loaded) ...[
                if (history != null)
                  SliverToBoxAdapter(
                    child: _OlderGames(
                      label: 'Every game that reached this position',
                      action: 'All games',
                      onPress: () => _openOlderGames(history, entry!.title),
                    ),
                  )
                else if (entry == null &&
                    (widget.entries ?? const []).any(
                      (entry) => !entry.isOpening,
                    ))
                  SliverToBoxAdapter(
                    child: _OlderGames(
                      label: 'Older games: open any saved position',
                      action: widget.onOpenSaved == null ? null : 'Saved',
                      onPress: widget.onOpenSaved,
                    ),
                  ),
              ],
              const SliverToBoxAdapter(child: SizedBox(height: 32)),
            ],
          );
        },
      ),
    );
  }
}

/// The phone's single-key sorts, as the feed offers them.
enum RepertoireSortChoice {
  newest('Newest first', null),
  oldest(
    'Oldest first',
    GameSortCriterion(
      field: GamebaseSortField.date,
      direction: GamebaseSortDirection.asc,
    ),
  ),
  strongest(
    'Strongest first',
    GameSortCriterion(
      field: GamebaseSortField.avgElo,
      direction: GamebaseSortDirection.desc,
    ),
  );

  const RepertoireSortChoice(this.label, this.criterion);

  final String label;
  final GameSortCriterion? criterion;

  bool matches(GameSortCriterion? sort) =>
      sort?.field == criterion?.field &&
      sort?.direction == criterion?.direction;

  static RepertoireSortChoice of(GameSortCriterion? sort) =>
      values.where((choice) => choice.matches(sort)).firstOrNull ??
      (sort == null ? newest : strongest);
}

class _ViewControls extends StatelessWidget {
  const _ViewControls({
    required this.view,
    required this.onEditView,
    required this.onPickSort,
  });

  final RepertoireFeedFilter view;
  final VoidCallback onEditView;
  final ValueChanged<Offset> onPickSort;

  @override
  Widget build(BuildContext context) {
    final narrowedCount =
        (view.pace != GameTimeControlFilter.all ? 1 : 0) +
        (view.minRating != GameFilter.defaultMinRating ||
                view.maxRating != GameFilter.absoluteMaxRating
            ? 1
            : 0);
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        Builder(
          builder:
              (buttonContext) => DesktopToolbarPillButton(
                label: RepertoireSortChoice.of(view.sort).label,
                icon: Icons.swap_vert_rounded,
                tooltip: 'Order of the games',
                onPress: () {
                  final box = buttonContext.findRenderObject() as RenderBox?;
                  onPickSort(
                    box == null
                        ? Offset.zero
                        : box.localToGlobal(Offset(0, box.size.height + 6)),
                  );
                },
              ),
        ),
        DesktopToolbarPillButton(
          label:
              narrowedCount == 0
                  ? 'Pace and rating'
                  : [
                    if (view.pace != GameTimeControlFilter.all)
                      view.pace.displayText,
                    if (view.minRating != GameFilter.defaultMinRating ||
                        view.maxRating != GameFilter.absoluteMaxRating)
                      '${view.minRating}–${view.maxRating}',
                  ].join(' · '),
          icon: Icons.tune_rounded,
          tone:
              narrowedCount == 0
                  ? DesktopToolbarPillTone.neutral
                  : DesktopToolbarPillTone.primary,
          tooltip: 'Narrow the games by pace and rating',
          tabularFigures: true,
          onPress: onEditView,
        ),
      ],
    );
  }
}

class _WholeHeader extends StatelessWidget {
  const _WholeHeader({
    required this.view,
    required this.showControls,
    required this.onEditView,
    required this.onPickSort,
  });

  final RepertoireFeedFilter view;
  final bool showControls;
  final VoidCallback onEditView;
  final ValueChanged<Offset> onPickSort;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          const Expanded(
            child: Text(
              'Every game that reaches something you saved, in play first.',
              style: RepertoireType.note,
            ),
          ),
          if (showControls) ...[
            const SizedBox(width: 16),
            _ViewControls(
              view: view,
              onEditView: onEditView,
              onPickSort: onPickSort,
            ),
          ],
        ],
      ),
    );
  }
}

class _EntryHeader extends StatelessWidget {
  const _EntryHeader({
    required this.entry,
    required this.view,
    required this.showControls,
    required this.onEditView,
    required this.onPickSort,
    required this.onRemove,
    this.onBack,
  });

  final RepertoireEntry entry;
  final RepertoireFeedFilter view;
  final bool showControls;
  final VoidCallback onEditView;
  final ValueChanged<Offset> onPickSort;
  final VoidCallback onRemove;
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final boardSize = constraints.maxWidth >= 620 ? 176.0 : 120.0;
        return Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (onBack case final back?) ...[
                DesktopToolbarPillButton(
                  label: 'All games',
                  icon: Icons.arrow_back_rounded,
                  tooltip: 'Back to the whole repertoire',
                  onPress: back,
                ),
                const SizedBox(height: 16),
              ],
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  RepertoireBoard(
                    fen: entry.boardFen,
                    lastMove: entry.lastMove,
                    size: boardSize,
                    radius: 8,
                  ),
                  const SizedBox(width: 20),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          entry.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: RepertoireType.title,
                        ),
                        if (entry.caption.isNotEmpty) ...[
                          const SizedBox(height: 6),
                          Text(entry.caption, style: RepertoireType.meta),
                        ],
                        if (entry.moves.isNotEmpty) ...[
                          const SizedBox(height: 12),
                          _MoveLine(moves: entry.moves),
                        ],
                        const SizedBox(height: 16),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            if (showControls)
                              _ViewControls(
                                view: view,
                                onEditView: onEditView,
                                onPickSort: onPickSort,
                              ),
                            DesktopToolbarPillButton(
                              label: 'Remove',
                              icon: Icons.delete_outline_rounded,
                              tooltip: 'Remove from Repertoire',
                              onPress: onRemove,
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}

/// The saved line as notation: move numbers quiet, moves in ink.
class _MoveLine extends StatelessWidget {
  const _MoveLine({required this.moves});

  final List<String> moves;

  @override
  Widget build(BuildContext context) {
    return Text.rich(
      TextSpan(
        children: [
          for (var i = 0; i < moves.length; i++) ...[
            if (i.isEven)
              TextSpan(
                text: '${i ~/ 2 + 1}.',
                style: const TextStyle(color: kWhiteColor70),
              ),
            TextSpan(text: '${moves[i]}${i == moves.length - 1 ? '' : ' '}'),
          ],
        ],
      ),
      maxLines: 3,
      overflow: TextOverflow.ellipsis,
      style: const TextStyle(
        color: kWhiteColor,
        fontSize: 13,
        height: 1.6,
        fontFeatures: [FontFeature.tabularFigures()],
      ),
    );
  }
}

class _LockedGames extends StatelessWidget {
  const _LockedGames({
    required this.whole,
    required this.onPlans,
    this.onOpenSaved,
  });

  final bool whole;
  final VoidCallback onPlans;
  final VoidCallback? onOpenSaved;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Opening games in Repertoire are Premium',
            style: RepertoireType.heading,
          ),
          const SizedBox(height: 8),
          Text(
            whole
                ? 'Your openings stay saved. Each saved position shows its '
                    'games for free.'
                : 'This opening stays saved. Saved positions show their games '
                    'for free.',
            style: RepertoireType.note,
          ),
          const SizedBox(height: 16),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              DesktopToolbarPillButton(
                label: 'View plans',
                icon: Icons.workspace_premium_outlined,
                tone: DesktopToolbarPillTone.primary,
                onPress: onPlans,
              ),
              if (onOpenSaved case final open?)
                DesktopToolbarPillButton(
                  label: 'Saved',
                  icon: Icons.view_list_rounded,
                  onPress: open,
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _OlderGames extends StatelessWidget {
  const _OlderGames({required this.label, this.action, this.onPress});

  final String label;
  final String? action;
  final VoidCallback? onPress;

  @override
  Widget build(BuildContext context) {
    return Padding(
      key: const ValueKey('repertoire_older_games'),
      padding: const EdgeInsets.fromLTRB(24, 28, 24, 0),
      child: Wrap(
        spacing: 14,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(label, style: RepertoireType.note),
          if (action case final label? when onPress != null)
            DesktopToolbarPillButton(
              label: label,
              icon: Icons.north_east_rounded,
              onPress: onPress,
            ),
        ],
      ),
    );
  }
}

class _FeedNote extends StatelessWidget {
  const _FeedNote({required this.text, this.action});

  final String text;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    // On the header's left edge, like everything above it.
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 32, 24, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(text, style: RepertoireType.note),
          if (action case final action?) ...[
            const SizedBox(height: 14),
            action,
          ],
        ],
      ),
    );
  }
}

class _FeedSpinner extends StatelessWidget {
  const _FeedSpinner();

  @override
  Widget build(BuildContext context) {
    return const Padding(
      padding: EdgeInsets.symmetric(vertical: 40),
      child: Center(
        child: SizedBox.square(
          dimension: 18,
          child: DesktopSpinner(
            strokeWidth: 2,
            valueColor: AlwaysStoppedAnimation(kPrimaryColor),
          ),
        ),
      ),
    );
  }
}
