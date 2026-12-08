import 'dart:async';

import 'package:flutter/material.dart';
import 'package:forui/forui.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:intl/intl.dart';

import 'package:chessever/desktop/reports/report_game_type.dart';
import 'package:chessever/desktop/reports/reports_open.dart';
import 'package:chessever/desktop/reports/reports_providers.dart';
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
import 'package:chessever/desktop/widgets/spring_scroll_physics.dart';
import 'package:chessever/desktop/widgets/tournament_games_view.dart'
    show LiveDesktopGameCard;
import 'package:chessever/screens/chessboard/provider/chess_board_screen_provider_new.dart'
    show ChessboardView;
import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever/screens/tour_detail/games_tour/providers/games_list_view_mode_provider.dart';
import 'package:chessever/theme/app_theme.dart';

/// Distance from the end at which the next page is asked for.
const double _kLoadAheadExtent = 900;

/// The day heading's fixed height, so a fold never shifts anything but the
/// cards under it.
const double _kDayHeaderHeight = 44;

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
  String _query = '';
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
    super.dispose();
  }

  void _searchFor(String value) {
    final query = value.trim();
    if (query == _query) return;
    setState(() {
      if (query.isEmpty) _searchFolded.clear();
      _query = query;
    });
    _jumpToTop();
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

  void _jumpToTop() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _scroll.hasClients) _scroll.jumpTo(0);
    });
  }

  Future<void> _open(GamesTourModel game, List<GamesTourModel> shown) async {
    if (_opening) return;
    _opening = true;
    try {
      await openReportGame(
        context,
        ref,
        game,
        routeGames: shown,
        type: ref.read(reportsGameTypeProvider),
        storyPlies: ref.read(reportsPaginationProvider).storyPlies,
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
      final reports = ref.read(reportsPaginationProvider);
      if (reports.isLoading || !reports.hasMore || reports.error != null) {
        return;
      }
      final nearEnd =
          !_scroll.hasClients ||
          _scroll.position.extentAfter <= _kLoadAheadExtent;
      if (reports.items.isEmpty || _days.isEmpty || nearEnd) {
        unawaited(ref.read(reportsPaginationProvider.notifier).loadNextPage());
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
    ref.listen(reportsGameTypeProvider, (previous, next) {
      if (previous == next) return;
      // Another type is another list: it starts at its top, unfolded.
      _folded.clear();
      _searchFolded.clear();
      _jumpToTop();
    });
    final gameType = ref.watch(reportsGameTypeProvider);
    final reports = ref.watch(reportsPaginationProvider);
    final layout = ref.watch(gamesListViewModeProvider).desktopLayout;
    final days = _groupByDay(ref.watch(reportsGamesProvider));
    final active = ref.watch(
      desktopTabsProvider.select((tabs) => tabs.activeId == widget.tabId),
    );
    _scheduleLoadCheck();

    return ColoredBox(
      color: kBackgroundColor,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _ReportsToolbar(
            selected: gameType,
            onSelect: _selectType,
            search: _search,
            onSearch: _searchFor,
            onClearSearch: _clearSearch,
            onRefresh:
                () => unawaited(
                  ref.read(reportsPaginationProvider.notifier).refresh(),
                ),
          ),
          Expanded(
            child: _buildBody(
              context,
              gameType: gameType,
              reports: reports,
              layout: layout,
              days: days,
              active: active,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBody(
    BuildContext context, {
    required ReportGameType? gameType,
    required ReportsPaginationState reports,
    required DesktopCardLayout layout,
    required List<_ReportDay> days,
    required bool active,
  }) {
    final notifier = ref.read(reportsPaginationProvider.notifier);
    final searching = _query.isNotEmpty;
    if (days.isEmpty) {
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
      games: shown,
      scrollController: _scroll,
      resolveColumnCount: () => _columns,
      onActivateGame: (game) => unawaited(_open(game, allShown)),
      builder: (context, selectedId, select, keyFor) {
        return CustomScrollView(
          controller: _scroll,
          physics: const DesktopScrollPhysics(),
          slivers: [
            const SliverToBoxAdapter(child: SizedBox(height: 4)),
            for (final day in days) ...[
              SliverToBoxAdapter(
                key: ValueKey('reports_day_${day.key}'),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  child: _DayHeader(
                    label: _dayLabel(day.date, now),
                    count: day.games.length,
                    expanded: !folds.contains(day.key),
                    onToggle: () => _toggleDay(day.key),
                  ),
                ),
              ),
              if (!folds.contains(day.key))
                DesktopGameCardsSliverFlow(
                  key: ValueKey('reports_cards_${day.key}'),
                  layout: layout,
                  itemCount: day.games.length,
                  padding: const EdgeInsets.fromLTRB(20, 2, 20, 18),
                  onColumnsResolved: (columns) => _columns = columns,
                  itemBuilder: (context, index) {
                    final game = day.games[index];
                    return DesktopGameKeyboardItem(
                      itemKey: keyFor(game.gameId),
                      gameId: game.gameId,
                      onSelect: select,
                      child: LiveDesktopGameCard(
                        game: game,
                        tournamentTitle:
                            game.eventName ?? game.tourName ?? 'Reports',
                        layout: layout,
                        selected: selectedId == game.gameId,
                        viewSource: ChessboardView.forYou,
                        // Every report is a finished game: nothing to stream.
                        streamingEnabled: false,
                        allowStockfishFallback: active,
                        onTap: () => unawaited(_open(game, allShown)),
                      ),
                    );
                  },
                ),
            ],
            SliverToBoxAdapter(
              child: _ListEnd(
                reports: reports,
                onRetry: () => unawaited(notifier.retry()),
              ),
            ),
          ],
        );
      },
    );
  }
}

String _dayLabel(DateTime? date, DateTime now) {
  if (date == null) return 'Unknown date';
  final utc = date.toUtc();
  final day = DateTime.utc(utc.year, utc.month, utc.day);
  final today = DateTime.utc(now.year, now.month, now.day);
  final daysAgo = today.difference(day).inDays;
  if (daysAgo == 0) return 'Today';
  if (daysAgo == 1) return 'Yesterday';
  return DateFormat(
    day.year == today.year ? 'EEEE, MMM d' : 'EEEE, MMM d, y',
  ).format(day);
}

class _ReportDay {
  _ReportDay(this.key, this.date, this.games);

  final int? key;
  final DateTime? date;
  final List<GamesTourModel> games;
}

/// Report types on the left, the search, layout and refresh on the right,
/// and one quiet line saying what the chosen type means.
class _ReportsToolbar extends StatelessWidget {
  const _ReportsToolbar({
    required this.selected,
    required this.onSelect,
    required this.search,
    required this.onSearch,
    required this.onClearSearch,
    required this.onRefresh,
  });

  final ReportGameType? selected;
  final ValueChanged<ReportGameType?> onSelect;
  final TextEditingController search;
  final ValueChanged<String> onSearch;
  final VoidCallback onClearSearch;
  final VoidCallback onRefresh;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(top: 3),
                  child: DesktopSegmentedTabs<ReportGameType?>(
                    wrap: true,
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
                ),
              ),
              const SizedBox(width: 16),
              SizedBox(
                width: 220,
                child: DesktopSearchField(
                  controller: search,
                  onChanged: onSearch,
                  hintText: 'Search players',
                  onClear: onClearSearch,
                ),
              ),
              const SizedBox(width: 8),
              const GameViewModeToggle(buttonSize: 38),
              const SizedBox(width: 4),
              DesktopTooltip(
                message: 'Refresh',
                child: FTheme(
                  data: FThemes.zinc.dark,
                  child: FButton.icon(
                    style: FButtonStyle.ghost(),
                    onPress: onRefresh,
                    child: const Icon(Icons.refresh_rounded, size: 18),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            reportGameTypeDescription(selected),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: kWhiteColor70,
              fontSize: 12.5,
              height: 1.3,
            ),
          ),
        ],
      ),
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
    final fg = _hovered ? kWhiteColor : kWhiteColor70;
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
            padding: const EdgeInsets.symmetric(horizontal: 6),
            decoration: BoxDecoration(
              color: _hovered ? kBlack3Color : const Color(0x00000000),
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
                  style: const TextStyle(
                    color: kWhiteColor,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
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
              style: const TextStyle(color: kWhiteColor70, fontSize: 13),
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
    return const Padding(
      padding: EdgeInsets.fromLTRB(20, 8, 20, 28),
      child: Center(
        child: Text(
          'No more reports',
          style: TextStyle(color: kLightGreyColor, fontSize: 12),
        ),
      ),
    );
  }
}

class _Spinner extends StatelessWidget {
  const _Spinner();

  @override
  Widget build(BuildContext context) {
    return const Padding(
      padding: EdgeInsets.all(24),
      child: Center(
        child: SizedBox.square(
          dimension: 20,
          child: DesktopSpinner(
            strokeWidth: 2,
            valueColor: AlwaysStoppedAnimation(kPrimaryColor),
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
              style: const TextStyle(
                color: kWhiteColor,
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
                style: const TextStyle(color: kWhiteColor70, fontSize: 13),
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
