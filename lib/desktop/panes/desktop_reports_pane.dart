import 'dart:async';

import 'package:flutter/material.dart';
import 'package:forui/forui.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:share_plus/share_plus.dart';

import 'package:chessever/desktop/events/phone_event_header.dart';
import 'package:chessever/desktop/reports/report_game_type.dart';
import 'package:chessever/desktop/reports/reports_open.dart';
import 'package:chessever/desktop/reports/reports_providers.dart';
import 'package:chessever/desktop/services/desktop_share_actions.dart';
import 'package:chessever/desktop/services/time_control_classifier.dart';
import 'package:chessever/desktop/shell/compact_web_layout.dart';
import 'package:chessever/desktop/state/active_board_game.dart'
    show BoardTabGamesContinuation;
import 'package:chessever/desktop/state/desktop_tabs.dart';
import 'package:chessever/desktop/widgets/desktop_game_card.dart';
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
import 'package:chessever/desktop/widgets/page_scaffold.dart';
import 'package:chessever/desktop/widgets/phone_discovery.dart';
import 'package:chessever/desktop/widgets/spring_scroll_physics.dart';
import 'package:chessever/desktop/widgets/tempo_icon.dart';
import 'package:chessever/desktop/widgets/tournament_games_view.dart'
    show LiveDesktopGameCard;
import 'package:chessever/screens/chessboard/provider/chess_board_screen_provider_new.dart'
    show ChessboardView;
import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever/screens/tour_detail/games_tour/providers/games_list_view_mode_provider.dart';
import 'package:chessever/theme/app_theme.dart';

part 'phone_reports.dart';

/// Distance from the end at which the next page is asked for.
const double _kLoadAheadExtent = 900;

/// The day heading's fixed height, so a fold never shifts anything but the
/// cards under it.
const double _kDayHeaderHeight = 44;

/// How far a day heading's hover fill reaches past the page grid.
const double _kDayHeaderBleed = 6;

/// Discovery › Reports: games with a published, move-by-move ChessEver game
/// report, the phone's Reports screen on desktop and in the browser build.
///
/// The report types stand where the phone's chips do, the layout toggle and
/// a name search sit beside them, and the games come newest day first, the
/// strongest pairing first within a day, in the reader's own card layout.
/// Each day folds from its heading. Opening a card goes through the report
/// gate and lands on the Board, where the game's stamped report is read back
/// from its PGN.
class DesktopReportsPane extends ConsumerStatefulWidget {
  const DesktopReportsPane({super.key, required this.tabId});

  final String tabId;

  @override
  ConsumerState<DesktopReportsPane> createState() => _DesktopReportsPaneState();
}

class _DesktopReportsPaneState extends ConsumerState<DesktopReportsPane>
    with LiveCardsScrollPause<DesktopReportsPane> {
  final ScrollController _scroll = DesktopScrollController();
  final TextEditingController _search = TextEditingController();
  final FocusNode _searchFocus = FocusNode(debugLabel: 'reports-search');
  String _query = '';
  double? _beforeSearch;
  int _columns = 1;
  bool _opening = false;
  bool _loadCheckScheduled = false;

  /// Days the reader folded (UTC `yyyymmdd`, null for undated games), and
  /// those folded while a search runs: a search opens every day so its hits
  /// are in view, and the reader's own folds come back when it is emptied.
  final Set<int?> _folded = {};
  final Set<int?> _searchFolded = {};
  Set<int?> get _folds => _query.isEmpty ? _folded : _searchFolded;

  // Grouping memo: the list is regrouped only when its inputs change.
  List<GamesTourModel>? _groupedFrom;
  String? _groupedQuery;
  List<_ReportDay> _days = const [];

  @override
  String get liveCardsPauseReason => 'desktop_reports_scroll_${widget.tabId}';

  @override
  void initState() {
    super.initState();
    // Cards scrolled past must not start Stockfish or fetch evals mid-fling.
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
    _searchFocus.dispose();
    super.dispose();
  }

  void _searchFor(String value) {
    final query = value.trim();
    if (query == _query) return;
    if (_query.isEmpty && _scroll.hasClients && isCompactWebLayout(context)) {
      _beforeSearch = _scroll.offset;
    }
    final restore = query.isEmpty ? _beforeSearch : null;
    setState(() {
      if (query.isEmpty) {
        _searchFolded.clear();
        _beforeSearch = null;
      }
      _query = query;
    });
    _jumpTo(restore ?? 0);
  }

  void _clearSearch() {
    _search.clear();
    _searchFor('');
  }

  void _selectType(ReportGameType? type) {
    final current = ref.read(reportsGameTypeProvider);
    // The active type pressed again goes back to All, as on the phone.
    ref.read(reportsGameTypeProvider.notifier).state =
        type == current ? null : type;
  }

  void _toggleDay(int? day) {
    setState(() {
      final folds = _folds;
      if (!folds.remove(day)) folds.add(day);
    });
    _scheduleLoadCheck();
  }

  void _jumpTo(double offset) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _scroll.hasClients) {
        _scroll.jumpTo(offset.clamp(0.0, _scroll.position.maxScrollExtent));
      }
    });
  }

  Future<void> _open(GamesTourModel game, List<GamesTourModel> shown) async {
    if (_opening) return;
    _opening = true;
    try {
      final feedKey = ref.read(reportsFeedKeyProvider);
      await openReportGame(
        context,
        ref,
        game,
        routeGames: shown,
        type: feedKey.gameType,
        day: feedKey.day,
        storyPlies: ref.read(reportsFeedProvider(feedKey)).storyPlies,
        withContinuation: _query.isEmpty,
      );
    } finally {
      _opening = false;
    }
  }

  /// Asks for the next page once the reader is near the end, and keeps going
  /// while a page leaves nothing on screen (a fully filtered or folded page,
  /// or a search with no hits yet).
  void _scheduleLoadCheck() {
    if (_loadCheckScheduled) return;
    _loadCheckScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _loadCheckScheduled = false;
      if (!mounted) return;
      final feedKey = ref.read(reportsFeedKeyProvider);
      final reports = ref.read(reportsFeedProvider(feedKey));
      if (reports.isLoading || !reports.hasMore || reports.error != null) {
        return;
      }
      final nearEnd =
          !_scroll.hasClients ||
          _scroll.position.extentAfter <= _kLoadAheadExtent;
      if (reports.items.isEmpty || _days.isEmpty || nearEnd) {
        unawaited(
          ref.read(reportsFeedProvider(feedKey).notifier).loadNextPage(),
        );
      }
    });
  }

  List<_ReportDay> _groupByDay(List<GamesTourModel> games) {
    if (identical(games, _groupedFrom) && _query == _groupedQuery) {
      return _days;
    }
    final query = _query.toLowerCase();
    final days = <_ReportDay>[];
    for (final game in games) {
      if (query.isNotEmpty &&
          !'${game.whitePlayer.name} ${game.blackPlayer.name}'
              .toLowerCase()
              .contains(query)) {
        continue;
      }
      final key = reportUtcDayKey(game.lastMoveTime);
      if (days.isEmpty || days.last.key != key) {
        days.add(_ReportDay(key, game.lastMoveTime, []));
      }
      days.last.games.add(game);
    }
    _groupedFrom = games;
    _groupedQuery = _query;
    return _days = days;
  }

  @override
  Widget build(BuildContext context) {
    void resetList(Object? previous, Object? next) {
      if (previous == next) return;
      // Another type is another list: it starts at its top, unfolded.
      _folded.clear();
      _searchFolded.clear();
      _beforeSearch = null;
      _jumpTo(0);
    }

    ref.listen<ReportGameType?>(reportsGameTypeProvider, resetList);
    ref.listen<DateTime?>(reportsDateProvider, resetList);
    final phone = isCompactWebLayout(context);
    final gameType = ref.watch(reportsGameTypeProvider);
    final pinnedDay = ref.watch(reportsDateProvider);
    final reports = ref.watch(reportsPaginationProvider);
    final mode = ref.watch(gamesListViewModeProvider);
    final days = _groupByDay(ref.watch(reportsGamesProvider));
    final active = ref.watch(
      desktopTabsProvider.select((tabs) => tabs.activeId == widget.tabId),
    );
    _scheduleLoadCheck();

    // A shared day still filters the server query when it has no games.
    // Keep the way back to all dates outside the list and its empty state.
    final dateFilter =
        pinnedDay == null
            ? null
            : Align(
              alignment: Alignment.centerLeft,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
                child: DesktopToolbarPillButton(
                  key: const ValueKey('reports_clear_date'),
                  label: DateFormat.yMMMd('en_US').format(pinnedDay.toUtc()),
                  tooltip: 'Show all dates',
                  icon: FIcons.x,
                  tone: DesktopToolbarPillTone.primary,
                  height: phone ? 44 : 34,
                  onPress:
                      () => ref.read(reportsDateProvider.notifier).state = null,
                ),
              ),
            );

    // Built below the scaffold, so the body reads the page grid's inset
    // from the PageScaffold rather than the 24 px fallback above it.
    Widget buildBody(BuildContext context) => _buildBody(
      context,
      phone: phone,
      gameType: gameType,
      reports: reports,
      layout: phone ? mode.phoneLayout : mode.desktopLayout,
      days: days,
      active: active,
    );
    final body = Builder(builder: buildBody);
    if (phone) {
      return FTheme(
        data: context.chessColors.forui,
        child: PhoneDiscoveryPage(
          title: 'Reports',
          icon: Icons.assessment_rounded,
          trailing: const PhoneGameViewButton(),
          controls: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _ReportTypeChips(selected: gameType, onSelect: _selectType),
              if (dateFilter != null) dateFilter,
            ],
          ),
          searchController: _search,
          searchHint: 'Search players',
          onSearch: _searchFor,
          pageBuilder:
              (_, _) => RefreshIndicator(
                onRefresh:
                    () =>
                        ref
                            .read(
                              reportsFeedProvider(
                                ref.read(reportsFeedKeyProvider),
                              ).notifier,
                            )
                            .refresh(),
                color: context.chessColors.accent,
                backgroundColor: context.chessColors.panel,
                child: body,
              ),
        ),
      );
    }
    void clearDay() => ref.read(reportsDateProvider.notifier).state = null;
    // The app's page: one title, the report types, layout, refresh and
    // search on one toolbar row under it, the days on the page grid. The header
    // folds into one bar while the list scrolls and comes back at its top;
    // a new type, day or an empty list (no scroll to unfold with) opens it.
    return PageScaffold(
      title: 'Reports',
      collapsible: true,
      resetKey: (gameType, pinnedDay, days.isEmpty),
      padBody: false,
      // Every control on one toolbar row: the report types, the layout and
      // refresh, then search taking the rest of the row.
      controls: [
        _ReportTypeTabs(selected: gameType, onSelect: _selectType),
        const GameViewModeToggle(
          buttonSize: PageGrid.controlHeight,
          segmented: true,
        ),
        DesktopSegmentIconButton(
          icon: Icons.refresh_rounded,
          label: 'Refresh',
          onPress:
              () => unawaited(
                ref
                    .read(
                      reportsFeedProvider(
                        ref.read(reportsFeedKeyProvider),
                      ).notifier,
                    )
                    .refresh(),
              ),
        ),
      ],
      search: DesktopSearchField(
        controller: _search,
        focusNode: _searchFocus,
        onChanged: _searchFor,
        hintText: 'Search players',
        onClear: _clearSearch,
      ),
      searchFocus: _searchFocus,
      searchTooltip: 'Search players',
      revealLabel: 'Show report types',
      // The folded bar keeps the chosen type and the pinned day.
      collapsedTrailing: [
        _CollapsedReportType(type: gameType),
        if (pinnedDay != null)
          DesktopToolbarPillButton(
            key: const ValueKey('reports_clear_date_collapsed'),
            label: DateFormat.yMMMd('en_US').format(pinnedDay.toUtc()),
            tooltip: 'Show all dates',
            icon: FIcons.x,
            tone: DesktopToolbarPillTone.primary,
            onPress: clearDay,
          ),
      ],
      body: body,
    );
  }

  Widget _buildBody(
    BuildContext context, {
    required bool phone,
    required ReportGameType? gameType,
    required ReportsPaginationState reports,
    required DesktopCardLayout layout,
    required List<_ReportDay> days,
    required bool active,
  }) {
    final feedKey = ref.watch(reportsFeedKeyProvider);
    final notifier = ref.read(reportsFeedProvider(feedKey).notifier);
    final searching = _query.isNotEmpty;
    final inset = phone ? 0.0 : PageInset.of(context);
    // A shared day still filters the server query when it has no games: on
    // wide pages its way back to all dates leads the list and its empty
    // state (the phone keeps it under its type chips).
    final pinnedDay = ref.watch(reportsDateProvider);
    final pinned =
        phone || pinnedDay == null
            ? null
            : Padding(
              padding: EdgeInsets.fromLTRB(inset, 0, inset, PageGrid.space2),
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: DesktopKeyboardAction(
                  label: 'Show all dates',
                  onPress:
                      () => ref.read(reportsDateProvider.notifier).state = null,
                  child: DesktopToolbarPillButton(
                    key: const ValueKey('reports_clear_date'),
                    label: DateFormat.yMMMd('en_US').format(pinnedDay.toUtc()),
                    tooltip: 'Show all dates',
                    icon: FIcons.x,
                    tone: DesktopToolbarPillTone.primary,
                    onPress:
                        () =>
                            ref.read(reportsDateProvider.notifier).state = null,
                  ),
                ),
              ),
            );
    Widget emptyState() {
      if (reports.error != null) {
        // Retrying a type filter the backend cannot run would fail the same
        // way every time; offer the list that does load instead.
        if (reports.typesUnavailable) {
          return _Message(
            title: reports.error!,
            body: 'Every report is still listed under All.',
            actionLabel: 'Show all reports',
            onAction:
                () => ref.read(reportsGameTypeProvider.notifier).state = null,
          );
        }
        return _Message(
          title: reports.error!,
          body: 'Check your connection and try again.',
          actionLabel: 'Retry',
          onAction: () => unawaited(notifier.retry()),
        );
      }
      if (reports.isLoading || reports.hasMore) {
        // Searching through reports still to come: say so quietly instead
        // of a spinner that implies hits are on their way.
        if (searching && reports.items.isNotEmpty) {
          return const _Message(
            title: 'Looking through older reports',
            body: 'Older pages are loading to find that name.',
            busy: true,
          );
        }
        return const _Spinner();
      }
      if (searching) {
        return _Message(
          title: 'No reports with "$_query"',
          body: 'Every loaded report was searched by player name.',
          actionLabel: 'Clear search',
          actionIcon: Icons.close_rounded,
          onAction: _clearSearch,
        );
      }
      return _Message(
        title:
            gameType == null
                ? 'No reports yet'
                : 'No ${gameType.label} reports yet',
        body: 'Analyzed games appear here when their report is published.',
      );
    }

    if (days.isEmpty) {
      if (!phone) {
        if (pinned == null) return emptyState();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [pinned, Expanded(child: emptyState())],
        );
      }
      return CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          SliverFillRemaining(
            hasScrollBody: false,
            child: Padding(
              padding: const EdgeInsets.only(bottom: 72),
              child: emptyState(),
            ),
          ),
        ],
      );
    }

    // The keyboard walks what is on screen: folded days are skipped.
    final folds = _folds;
    final shown = <GamesTourModel>[
      for (final day in days)
        if (!folds.contains(day.key)) ...day.games,
    ];
    final allShown = <GamesTourModel>[for (final day in days) ...day.games];
    final now = DateTime.now();

    return DesktopGameKeyboardFocus(
      scopeId: 'reports-${widget.tabId}-${gameType?.key ?? 'all'}',
      ensureInitialSelectionVisible: !phone,
      games: shown,
      scrollController: _scroll,
      resolveColumnCount: () => _columns,
      onActivateGame: (game) => unawaited(_open(game, allShown)),
      builder: (context, selectedId, select, keyFor) {
        Widget cards(_ReportDay day) {
          void columns(int count) => _columns = count;
          Widget item(BuildContext context, int index) {
            final game = day.games[index];
            final card = LiveDesktopGameCard(
              game: game,
              tournamentTitle: game.eventName ?? game.tourName ?? 'Reports',
              routeTitle: reportsRouteTitle(gameType),
              routeGames: allShown,
              routeGamesContinuation:
                  _query.isEmpty
                      ? BoardTabGamesContinuation.reports(feedKey)
                      : null,
              layout: layout,
              selected: !phone && selectedId == game.gameId,
              viewSource: ChessboardView.forYou,
              // Every report is a finished game: nothing to stream.
              streamingEnabled: false,
              allowStockfishFallback: active,
              onTap: () => unawaited(_open(game, allShown)),
            );
            return DesktopGameKeyboardItem(
              itemKey: keyFor(game.gameId),
              gameId: game.gameId,
              onSelect: select,
              child:
                  phone && layout == DesktopCardLayout.compact
                      ? _reportPairing(context, game, card)
                      : card,
            );
          }

          final key = ValueKey('reports_cards_${day.key}');
          return phone
              ? PhoneGameSliver(
                key: key,
                itemCount: day.games.length,
                itemBuilder: item,
                onColumnsResolved: columns,
              )
              : DesktopGameCardsSliverFlow(
                key: key,
                layout: layout,
                itemCount: day.games.length,
                padding: EdgeInsets.fromLTRB(
                  inset,
                  PageGrid.space1,
                  inset,
                  PageGrid.space5,
                ),
                onColumnsResolved: columns,
                itemBuilder: item,
              );
        }

        return CustomScrollView(
          controller: _scroll,
          physics:
              phone
                  ? const AlwaysScrollableScrollPhysics(
                    parent: DesktopScrollPhysics(),
                  )
                  : const DesktopScrollPhysics(),
          slivers: [
            SliverToBoxAdapter(child: SizedBox(height: phone ? 12 : 0)),
            if (pinned != null) SliverToBoxAdapter(child: pinned),
            for (final day in days) ...[
              SliverToBoxAdapter(
                key: ValueKey('reports_day_${day.key}'),
                child:
                    phone
                        ? _PhoneReportDay(
                          label: _dayLabel(day.date, now, phone: true),
                          date: day.date,
                          type: gameType,
                          expanded: !folds.contains(day.key),
                          onToggle: () => _toggleDay(day.key),
                        )
                        // The heading's hover fill bleeds past the grid so
                        // its chevron lines up with the cards' edge.
                        : Padding(
                          padding: EdgeInsets.symmetric(
                            horizontal: inset - _kDayHeaderBleed,
                          ),
                          child: _DayHeader(
                            label: _dayLabel(day.date, now),
                            count: day.games.length,
                            expanded: !folds.contains(day.key),
                            onToggle: () => _toggleDay(day.key),
                          ),
                        ),
              ),
              if (!folds.contains(day.key)) cards(day),
            ],
            SliverToBoxAdapter(
              child: _ListEnd(
                reports: reports,
                onRetry: () => unawaited(notifier.retry()),
              ),
            ),
            if (phone) const SliverToBoxAdapter(child: SizedBox(height: 72)),
          ],
        );
      },
    );
  }
}

String _dayLabel(DateTime? date, DateTime now, {bool phone = false}) {
  if (date == null) return 'Unknown date';
  final utc = date.toUtc();
  final day = DateTime.utc(utc.year, utc.month, utc.day);
  final today = DateTime.utc(now.year, now.month, now.day);
  final daysAgo = today.difference(day).inDays;
  if (daysAgo == 0) return 'Today';
  if (daysAgo == 1) return 'Yesterday';
  return DateFormat(
    !phone && day.year == today.year ? 'EEEE, MMM d' : 'EEEE, MMM d, y',
  ).format(day);
}

class _ReportDay {
  _ReportDay(this.key, this.date, this.games);

  final int? key;
  final DateTime? date;
  final List<GamesTourModel> games;
}

/// The report types as the app's segmented tabs, wrapping onto a second
/// row on narrow pages.
class _ReportTypeTabs extends StatelessWidget {
  const _ReportTypeTabs({required this.selected, required this.onSelect});

  final ReportGameType? selected;
  final ValueChanged<ReportGameType?> onSelect;

  @override
  Widget build(BuildContext context) {
    // One strip, scrolling sideways when the row is narrower than it.
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: DesktopSegmentedTabs<ReportGameType?>(
        selected: selected,
        onChanged: onSelect,
        tabs: [
          for (final type in kReportGameTypeOrder)
            DesktopSegmentedTab(
              value: type,
              label: reportGameTypeLabel(type),
              icon: reportGameTypeIcon(type),
            ),
        ],
      ),
    );
  }
}

/// The chosen report type, as the folded header bar names it.
class _CollapsedReportType extends StatelessWidget {
  const _CollapsedReportType({required this.type});

  final ReportGameType? type;

  @override
  Widget build(BuildContext context) {
    return Row(
      key: const ValueKey('reports_collapsed_type'),
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(
          reportGameTypeIcon(type),
          size: 16,
          color: context.chessColors.secondary,
        ),
        const SizedBox(width: 6),
        Text(
          reportGameTypeLabel(type),
          maxLines: 1,
          style: TextStyle(
            color: context.chessColors.secondary,
            fontSize: 13,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    );
  }
}

/// A day's heading: its name and how many reports it holds. Pressing it
/// folds the day's cards away, as the phone's date header does.
class _DayHeader extends StatefulWidget {
  const _DayHeader({
    required this.label,
    required this.count,
    required this.expanded,
    required this.onToggle,
  });

  final String label;
  final int count;
  final bool expanded;
  final VoidCallback onToggle;

  @override
  State<_DayHeader> createState() => _DayHeaderState();
}

class _DayHeaderState extends State<_DayHeader> {
  bool _hovered = false;

  void _setHovered(bool value) {
    if (_hovered != value) setState(() => _hovered = value);
  }

  @override
  Widget build(BuildContext context) {
    final count = widget.count == 1 ? '1 report' : '${widget.count} reports';
    final fg =
        _hovered
            ? context.chessColors.foreground
            : context.chessColors.secondary;
    return Semantics(
      button: true,
      expanded: widget.expanded,
      label: '${widget.label}, $count',
      excludeSemantics: true,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        // Headings sliding under a resting cursor during a scroll stay quiet;
        // the next real pointer move restores hover.
        onEnter: (_) {
          if (!scrollHoverSuppressed) _setHovered(true);
        },
        onHover: (_) {
          if (!_hovered && !scrollHoverSuppressed) _setHovered(true);
        },
        onExit: (_) => _setHovered(false),
        child: DesktopKeyboardAction(
          label: widget.label,
          onPress: widget.onToggle,
          focusRingRadius: 8,
          child: Container(
            height: _kDayHeaderHeight,
            padding: const EdgeInsets.symmetric(horizontal: _kDayHeaderBleed),
            decoration: BoxDecoration(
              color:
                  _hovered
                      ? context.chessColors.hover
                      : const Color(0x00000000),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Row(
              children: [
                AnimatedRotation(
                  turns: widget.expanded ? 0 : -0.25,
                  duration: const Duration(milliseconds: 140),
                  curve: Curves.easeOutCubic,
                  child: Icon(Icons.expand_more_rounded, size: 18, color: fg),
                ),
                const SizedBox(width: 6),
                Text(
                  widget.label,
                  style: PageTitleRow.sectionStyle.copyWith(
                    color: context.chessColors.foreground,
                  ),
                ),
                const SizedBox(width: 10),
                Text(
                  count,
                  style: TextStyle(
                    color: fg,
                    fontSize: 12,
                    fontFeatures: const [FontFeature.tabularFigures()],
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

/// What sits under the last card: the next page loading, a failed page's
/// retry, or the end of the list.
class _ListEnd extends StatelessWidget {
  const _ListEnd({required this.reports, required this.onRetry});

  final ReportsPaginationState reports;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    if (reports.error != null) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 28),
        child: Column(
          children: [
            Text(
              reports.error!,
              style: TextStyle(
                color: context.chessColors.secondary,
                fontSize: 13,
              ),
            ),
            const SizedBox(height: 10),
            _ReportsActionButton(
              label: 'Retry',
              icon: Icons.refresh_rounded,
              onPress: onRetry,
            ),
          ],
        ),
      );
    }
    if (reports.isLoading || reports.hasMore) return const _Spinner();
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 8, 20, 28),
      child: Center(
        child: Text(
          'No more reports',
          style: TextStyle(color: context.chessColors.muted, fontSize: 12),
        ),
      ),
    );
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

class _Message extends StatelessWidget {
  const _Message({
    required this.title,
    required this.body,
    this.actionLabel,
    this.actionIcon = Icons.refresh_rounded,
    this.onAction,
    this.busy = false,
  });

  final String title;
  final String body;
  final String? actionLabel;
  final IconData actionIcon;
  final VoidCallback? onAction;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (busy) ...[const _Spinner(), const SizedBox(height: 4)],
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
              _ReportsActionButton(
                label: actionLabel!,
                icon: actionIcon,
                onPress: onAction,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// The shell's toolbar pill, reachable with one Tab stop, Enter and Space.
class _ReportsActionButton extends StatelessWidget {
  const _ReportsActionButton({
    required this.label,
    required this.icon,
    required this.onPress,
  });

  final String label;
  final IconData icon;
  final VoidCallback? onPress;

  @override
  Widget build(BuildContext context) => DesktopKeyboardAction(
    label: label,
    onPress: onPress,
    child: DesktopToolbarPillButton(label: label, icon: icon, onPress: onPress),
  );
}
