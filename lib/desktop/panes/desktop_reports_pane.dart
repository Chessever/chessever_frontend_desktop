import 'dart:async';

import 'package:flutter/material.dart';
import 'package:forui/forui.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:share_plus/share_plus.dart';

import 'package:chessever/desktop/events/phone_event_header.dart';
import 'package:chessever/desktop/reports/report_game_type.dart';
import 'package:chessever/desktop/reports/reports_name_lookup.dart';
import 'package:chessever/desktop/reports/reports_open.dart';
import 'package:chessever/desktop/reports/reports_providers.dart';
import 'package:chessever/desktop/reports/reports_query.dart';
import 'package:chessever/desktop/services/desktop_share_actions.dart';
import 'package:chessever/desktop/services/time_control_classifier.dart';
import 'package:chessever/desktop/shell/compact_web_layout.dart';
import 'package:chessever/desktop/state/active_board_game.dart'
    show BoardTabGamesContinuation;
import 'package:chessever/desktop/state/desktop_tabs.dart';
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
import 'package:chessever/desktop/widgets/page_scaffold.dart';
import 'package:chessever/desktop/widgets/phone_discovery.dart';
import 'package:chessever/desktop/widgets/reports_filter_dialog.dart';
import 'package:chessever/desktop/widgets/spring_scroll_physics.dart';
import 'package:chessever/desktop/widgets/tempo_icon.dart';
import 'package:chessever/desktop/widgets/tournament_games_view.dart'
    show LiveDesktopGameCard;
import 'package:chessever/screens/chessboard/provider/chess_board_screen_provider_new.dart'
    show ChessboardView;
import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever/screens/tour_detail/games_tour/providers/games_list_view_mode_provider.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:chessever/utils/event_title.dart';
import 'package:chessever/widgets/game_filter/game_filter_model.dart';

part 'phone_reports.dart';

/// Distance from the end at which the next page is asked for.
const double _kLoadAheadExtent = 900;

/// The day heading's fixed height, so a fold never shifts anything but the
/// cards under it.
const double _kDayHeaderHeight = 44;

/// How far a day heading's hover fill reaches past the page grid.
const double _kDayHeaderBleed = 6;

/// How long typing pauses before the search reaches the server.
const Duration _kSearchDebounce = Duration(milliseconds: 300);

/// [query] with its search and every filter cleared. A single report type
/// stays: it is the page's tab, not a filter. Several types are a filter.
ReportsQuery _clearedQuery(ReportsQuery query) =>
    ReportsQuery(types: query.types.length == 1 ? query.types : const []);

/// The name of [fideId] on the first loaded game that player played.
String? _playerNameFromGames(int fideId, List<GamesTourModel> games) {
  for (final game in games) {
    for (final player in [game.whitePlayer, game.blackPlayer]) {
      if (player.fideId != fideId) continue;
      final name = player.name.trim();
      if (name.isNotEmpty) return name;
    }
  }
  return null;
}

/// The event name on the first loaded game of one of [tourIds].
String? _eventNameFromGames(List<String> tourIds, List<GamesTourModel> games) {
  for (final game in games) {
    if (!tourIds.contains(game.tourId)) continue;
    final name = game.eventName?.trim() ?? '';
    if (name.isNotEmpty) return name;
  }
  return null;
}

/// Discovery › Reports: games with a published, move-by-move ChessEver game
/// report, the phone's Reports screen on desktop and in the browser build.
///
/// The report types stand where the phone's chips do, the filters and a
/// database-wide search sit beside them, and the games come newest day first,
/// the strongest pairing first within a day, in the reader's own card layout.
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
  Timer? _debounce;
  int _columns = 1;
  bool _opening = false;
  bool _loadCheckScheduled = false;

  /// Days the reader folded (UTC `yyyymmdd`, null for undated games), and
  /// those folded while a search runs: a search opens every day so its hits
  /// are in view, and the reader's own folds come back when it is emptied.
  final Set<int?> _folded = {};
  final Set<int?> _searchFolded = {};

  /// FIDE ids and event tour lists whose names were asked for (true once
  /// the answer is in), so a shared address (ids only) asks once and never
  /// loops.
  final Map<int, bool> _playerLookups = {};
  final Map<String, bool> _eventLookups = {};

  // Grouping memo: the list is regrouped only when its inputs change.
  List<GamesTourModel>? _groupedFrom;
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
    final initial = ref.read(reportsQueryProvider);
    if (initial.q.isNotEmpty) _search.text = initial.q;
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _scroll
      ..removeListener(markLiveCardsScrolling)
      ..removeListener(_scheduleLoadCheck)
      ..dispose();
    _search.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  ReportsQuery get _query => ref.read(reportsQueryProvider);

  /// The list came from the legacy read: search and filters are off.
  bool get _searchOff => ref.read(reportsPaginationProvider).legacyFallback;

  void _setQuery(ReportsQuery next, {bool syncText = false}) {
    // Text still waiting out the search debounce belongs to this change too:
    // a tab, a pill or a filter that keeps the old search must not drop what
    // the reader has typed since.
    final pending = _debounce?.isActive ?? false;
    _debounce?.cancel();
    if (pending && !_searchOff && next.q == _query.q) {
      next = next.copyWith(q: _search.text);
    }
    if (next == _query) return;
    ref.read(reportsQueryProvider.notifier).state = next;
    if (syncText && _search.text != next.q) {
      _search.value = TextEditingValue(
        text: next.q,
        selection: TextSelection.collapsed(offset: next.q.length),
      );
    }
  }

  void _onSearchChanged(String value) {
    _debounce?.cancel();
    if (_searchOff) return;
    final trimmed = value.trim();
    if (trimmed == _query.q) return;
    if (trimmed.isEmpty) {
      _setQuery(_query.copyWith(q: ''));
      return;
    }
    _debounce = Timer(_kSearchDebounce, () {
      if (!mounted) return;
      _setQuery(_query.copyWith(q: _search.text));
    });
  }

  void _commitSearch() {
    _debounce?.cancel();
    if (_searchOff) return;
    _setQuery(_query.copyWith(q: _search.text));
  }

  void _clearSearch() {
    _debounce?.cancel();
    _search.clear();
    _setQuery(_query.copyWith(q: ''));
  }

  /// Clears the search and every filter; a single report type (the tab)
  /// stays.
  void _clearAll() {
    _debounce?.cancel();
    _search.clear();
    _setQuery(_clearedQuery(_query));
  }

  /// Clears every filter but keeps the search and a single report type.
  void _clearFilters() {
    _setQuery(_clearedQuery(_query).copyWith(q: _query.q));
  }

  /// A shared or reloaded address carries a player's FIDE id and an event's
  /// tour ids but no names. Each is looked up once; when the lookup finds
  /// nothing, a loaded game of that player or event names it. The names are
  /// display data only (not part of the query's equality or address), so
  /// writing them reloads nothing.
  void _resolveNames(ReportsQuery query, ReportsPaginationState reports) {
    final fideId = query.fideId;
    if (fideId != null && query.playerName == null) {
      final done = _playerLookups[fideId];
      if (done == null) {
        _playerLookups[fideId] = false;
        unawaited(_lookUpPlayer(fideId));
      } else if (done) {
        final name = _playerNameFromGames(fideId, reports.items);
        if (name != null) _writeNamesAfterFrame(fideId: fideId, player: name);
      }
    }
    final tours = query.tourIds;
    if (tours.isNotEmpty && query.eventName == null) {
      final key = tours.join(',');
      final done = _eventLookups[key];
      if (done == null) {
        _eventLookups[key] = false;
        unawaited(_lookUpEvent(tours));
      } else if (done) {
        final name = _eventNameFromGames(tours, reports.items);
        if (name != null) _writeNamesAfterFrame(tourIds: tours, event: name);
      }
    }
  }

  Future<void> _lookUpPlayer(int fideId) async {
    String? name;
    try {
      name = await ref.read(reportsNameLookupProvider).playerName(fideId);
    } catch (_) {
      name = null;
    }
    if (!mounted) return;
    _playerLookups[fideId] = true;
    // Nothing found: a loaded game of the player names them (a page that
    // lands later is read on its rebuild).
    name ??= _playerNameFromGames(
      fideId,
      ref.read(reportsPaginationProvider).items,
    );
    if (name != null) _writeNames(fideId: fideId, player: name);
  }

  Future<void> _lookUpEvent(List<String> tourIds) async {
    String? name;
    try {
      name = await ref.read(reportsNameLookupProvider).eventName(tourIds);
    } catch (_) {
      name = null;
    }
    if (!mounted) return;
    _eventLookups[tourIds.join(',')] = true;
    name ??= _eventNameFromGames(
      tourIds,
      ref.read(reportsPaginationProvider).items,
    );
    if (name != null) _writeNames(tourIds: tourIds, event: name);
  }

  void _writeNamesAfterFrame({
    int? fideId,
    String? player,
    List<String>? tourIds,
    String? event,
  }) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _writeNames(
        fideId: fideId,
        player: player,
        tourIds: tourIds,
        event: event,
      );
    });
  }

  /// Names the current query's player or event when it still is the one the
  /// name belongs to and has no name yet.
  void _writeNames({
    int? fideId,
    String? player,
    List<String>? tourIds,
    String? event,
  }) {
    final current = _query;
    var next = current;
    if (player != null &&
        current.fideId == fideId &&
        current.playerName == null) {
      next = next.copyWith(playerName: player);
    }
    if (event != null &&
        tourIds != null &&
        current.eventName == null &&
        current.tourIds.join(',') == tourIds.join(',')) {
      next = next.copyWith(eventName: event);
    }
    if (identical(next, current)) return;
    // Equal to the current query (names are not part of it): the same feed
    // keeps its pages, and the address does not change.
    ref.read(reportsQueryProvider.notifier).state = next;
  }

  void _selectType(ReportGameType? type) {
    final types = _query.types;
    if (type == null) {
      _setQuery(_query.copyWith(types: const []));
      return;
    }
    // The active single type pressed again goes back to All, as on the phone.
    if (types.length == 1 && types.single == type.key) {
      _setQuery(_query.copyWith(types: const []));
      return;
    }
    _setQuery(_query.copyWith(types: [type.key]));
  }

  void _toggleType(String key) {
    final next = [..._query.types];
    if (!next.remove(key)) next.add(key);
    _setQuery(_query.copyWith(types: next));
  }

  Future<void> _openFilters({required bool phone}) async {
    // The dialog starts from the search as typed, not as last committed.
    if (_debounce?.isActive ?? false) _commitSearch();
    final result = await showReportsFilterDialog(
      context: context,
      current: _query,
      phone: phone,
    );
    if (result == null || !mounted) return;
    // The dialog edits filters only: the search stays what it is now.
    _setQuery(result.copyWith(q: _query.q));
  }

  void _toggleDay(int? day) {
    setState(() {
      final folds = _folds;
      if (!folds.remove(day)) folds.add(day);
    });
    _scheduleLoadCheck();
  }

  Set<int?> get _folds => _query.q.isEmpty ? _folded : _searchFolded;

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
      // The list on screen: while a new query loads it is still the previous
      // one, so the rail and its continuation follow what the reader clicked.
      final state = ref.read(reportsPaginationProvider);
      final query = state.query;
      final singleType = reportsQuerySingleType(query);
      await openReportGame(
        context,
        ref,
        game,
        routeGames: shown,
        type: singleType,
        storyTypes: state.storyTypes,
        storyPlies: state.storyPlies,
        query: query,
      );
    } finally {
      _opening = false;
    }
  }

  /// Asks for the next page once the reader is near the end, and keeps going
  /// while a page leaves nothing on screen (every card dropped or folded).
  void _scheduleLoadCheck() {
    if (_loadCheckScheduled) return;
    _loadCheckScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _loadCheckScheduled = false;
      if (!mounted) return;
      final query = ref.read(reportsQueryProvider);
      final reports = ref.read(reportsFeedProvider(query));
      if (reports.isLoading || !reports.hasMore || reports.error != null) {
        return;
      }
      final nearEnd =
          !_scroll.hasClients ||
          _scroll.position.extentAfter <= _kLoadAheadExtent;
      if (reports.items.isEmpty || _days.isEmpty || nearEnd) {
        unawaited(ref.read(reportsFeedProvider(query).notifier).loadNextPage());
      }
    });
  }

  List<_ReportDay> _groupByDay(List<GamesTourModel> games) {
    if (identical(games, _groupedFrom)) return _days;
    final days = <_ReportDay>[];
    for (final game in games) {
      final key = reportUtcDayKey(game.lastMoveTime);
      if (days.isEmpty || days.last.key != key) {
        days.add(_ReportDay(key, game.lastMoveTime, []));
      }
      days.last.games.add(game);
    }
    _groupedFrom = games;
    return _days = days;
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<ReportsQuery>(reportsQueryProvider, (previous, next) {
      final filtersChanged =
          previous == null || previous.copyWith(q: '') != next.copyWith(q: '');
      if (filtersChanged) {
        // Another list: it starts at its top, unfolded.
        _folded.clear();
        _searchFolded.clear();
      } else if (previous.q != next.q) {
        // A search opens every day; the reader's own folds come back later.
        _searchFolded.clear();
      }
      if (previous?.queryKey != next.queryKey) _jumpTo(0);
      // Only a new search rewrites the field: a query that keeps its search
      // (a tab, a pill, a looked-up name) never erases text being typed.
      if (previous?.q != next.q &&
          _search.text != next.q &&
          _search.text.trim() != next.q) {
        _search.value = TextEditingValue(
          text: next.q,
          selection: TextSelection.collapsed(offset: next.q.length),
        );
        if (mounted) setState(() {});
      }
    });
    final phone = isCompactWebLayout(context);
    final query = ref.watch(reportsQueryProvider);
    final reports = ref.watch(reportsPaginationProvider);
    final mode = ref.watch(gamesListViewModeProvider);
    final days = _groupByDay(ref.watch(reportsGamesProvider));
    final active = ref.watch(
      desktopTabsProvider.select((tabs) => tabs.activeId == widget.tabId),
    );
    _scheduleLoadCheck();

    final singleType =
        query.types.length == 1
            ? ReportGameType.fromKey(query.types.single)
            : null;
    final searchOff = reports.legacyFallback;
    final chips = _activeFilterChips(query);
    _resolveNames(query, reports);

    // Built below the scaffold, so the body reads the page grid's inset
    // from the PageScaffold rather than the 24 px fallback above it.
    Widget buildBody(BuildContext context) => _buildBody(
      context,
      phone: phone,
      query: query,
      singleType: singleType,
      reports: reports,
      layout: phone ? mode.phoneLayout : mode.desktopLayout,
      days: days,
      active: active,
      chips: chips,
    );
    final body = Builder(builder: buildBody);
    if (phone) {
      Widget filterButton() => PhoneEventButton(
        key: const ValueKey('reports_filters_button'),
        label:
            query.activeFilterCount > 0
                ? 'Filters (${query.activeFilterCount})'
                : 'Filters',
        icon: Icon(
          FIcons.slidersHorizontal,
          color:
              query.activeFilterCount > 0 ? context.chessColors.accent : null,
        ),
        onPress: () => unawaited(_openFilters(phone: true)),
      );
      return FTheme(
        data: context.chessColors.forui,
        child: PhoneDiscoveryPage(
          title: 'Reports',
          icon: Icons.assessment_rounded,
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (!searchOff) filterButton(),
              const PhoneGameViewButton(),
            ],
          ),
          controls: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _ReportTypeChips(
                types: query.types,
                onClear: () => _setQuery(_query.copyWith(types: const [])),
                onToggle: _toggleType,
                onShare:
                    (type) => _showReportShare(
                      context,
                      type == null
                          ? _query.copyWith(types: const [])
                          : _query.copyWith(types: [type.key]),
                    ),
              ),
              if (chips.isNotEmpty)
                _PhoneFilterChips(chips: chips, onClearAll: _clearAll),
              if (searchOff) const _SearchUnavailableNotice(),
            ],
          ),
          searchController: _search,
          searchHint: 'Search players, events, openings or FIDE ID',
          onSearch: _onSearchChanged,
          searchTrailing: searchOff ? null : filterButton(),
          canSearch: !searchOff,
          resetKey: query.queryKey,
          pageBuilder:
              (_, _) => RefreshIndicator(
                onRefresh:
                    () =>
                        ref
                            .read(
                              reportsFeedProvider(
                                ref.read(reportsQueryProvider),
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
    // The app's page: one title, the report types, filters, layout, refresh
    // and search on one toolbar row under it, the days on the page grid. The
    // header folds into one bar while the list scrolls and comes back at its
    // top; a new query or an empty list (no scroll to unfold with) opens it.
    return PageScaffold(
      title: 'Reports',
      collapsible: true,
      resetKey: (query.queryKey, days.isEmpty),
      padBody: false,
      controls: [
        _ReportTypeTabs(
          selected: singleType,
          noneSelected: query.types.length > 1,
          onSelect: _selectType,
        ),
        DesktopGameFilterButton(
          filter: GameFilter.defaultFilter(),
          activeCountOverride: query.activeFilterCount,
          onPress:
              searchOff ? null : () => unawaited(_openFilters(phone: false)),
        ),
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
                        ref.read(reportsQueryProvider),
                      ).notifier,
                    )
                    .refresh(),
              ),
        ),
      ],
      // Off, the field takes no pointer, focus or typing, and the folded bar
      // offers no search button.
      search: Opacity(
        opacity: searchOff ? 0.5 : 1,
        child: IgnorePointer(
          ignoring: searchOff,
          child: ExcludeFocus(
            excluding: searchOff,
            child: DesktopSearchField(
              controller: _search,
              focusNode: _searchFocus,
              onChanged: _onSearchChanged,
              onEditingComplete: _commitSearch,
              hintText:
                  searchOff
                      ? "Search isn't available right now"
                      : 'Search players, events, openings or FIDE ID',
              onClear: _clearSearch,
            ),
          ),
        ),
      ),
      searchFocus: searchOff ? null : _searchFocus,
      searchTooltip: 'Search reports',
      revealLabel: 'Show report types',
      // The folded bar keeps the chosen type and the active filter count.
      collapsedTrailing: [
        if (query.types.length <= 1)
          _CollapsedReportType(type: singleType)
        else
          _CollapsedReportTypeLabel(label: '${query.types.length} types'),
        if (query.activeFilterCount > 0)
          DesktopToolbarPillButton(
            key: const ValueKey('reports_clear_filters_collapsed'),
            label:
                query.activeFilterCount == 1
                    ? '1 filter'
                    : '${query.activeFilterCount} filters',
            tooltip: 'Clear all filters',
            icon: FIcons.x,
            tone: DesktopToolbarPillTone.primary,
            onPress: _clearAll,
          ),
      ],
      body: body,
    );
  }

  /// What a refused query offers instead of Retry.
  (String, VoidCallback) _nonRetryableAction(ReportsQuery query) {
    if (query.hasAnyNarrowing) return ('Clear search and filters', _clearAll);
    if (query.types.isNotEmpty) {
      return ('Show all reports', () => _setQuery(ReportsQuery.empty));
    }
    return (
      'Retry',
      () {
        unawaited(ref.read(reportsFeedProvider(_query).notifier).retry());
      },
    );
  }

  List<_ActiveChip> _activeFilterChips(ReportsQuery query) {
    final chips = <_ActiveChip>[];
    if (query.types.length > 1) {
      final labels = [
        for (final key in query.types)
          ReportGameType.fromKey(key)?.label ?? key,
      ];
      chips.add(
        _ActiveChip(
          id: 'types',
          label: 'Types: ${labels.join(', ')}',
          onRemove: () => _setQuery(_query.copyWith(types: const [])),
        ),
      );
    }
    if (query.fideId != null) {
      final name = query.playerName?.trim();
      final label =
          name == null || name.isEmpty
              ? 'Player ${query.fideId}'
              : 'Player: $name';
      chips.add(
        _ActiveChip(
          id: 'player',
          label: label,
          onRemove:
              () => _setQuery(
                _query.copyWith(
                  fideId: null,
                  playerName: null,
                  color: null,
                  playerResults: const [],
                ),
              ),
        ),
      );
    }
    if (query.color != null) {
      chips.add(
        _ActiveChip(
          id: 'color',
          label: query.color == 'white' ? 'White' : 'Black',
          onRemove: () => _setQuery(_query.copyWith(color: null)),
        ),
      );
    }
    if (query.playerResults.isNotEmpty) {
      chips.add(
        _ActiveChip(
          id: 'player_result',
          label:
              'Result: ${query.playerResults.map(_playerResultLabel).join(', ')}',
          onRemove: () => _setQuery(_query.copyWith(playerResults: const [])),
        ),
      );
    }
    if (query.results.isNotEmpty) {
      chips.add(
        _ActiveChip(
          id: 'result',
          label: 'Result: ${query.results.map(_resultLabel).join(', ')}',
          onRemove: () => _setQuery(_query.copyWith(results: const [])),
        ),
      );
    }
    if (query.timeControls.isNotEmpty) {
      chips.add(
        _ActiveChip(
          id: 'tc',
          label: query.timeControls.map(_tcLabel).join(', '),
          onRemove: () => _setQuery(_query.copyWith(timeControls: const [])),
        ),
      );
    }
    if (query.eco.isNotEmpty) {
      chips.add(
        _ActiveChip(
          id: 'eco',
          label: 'ECO ${query.eco}',
          onRemove: () => _setQuery(_query.copyWith(eco: '')),
        ),
      );
    }
    if (query.ratingMin != null || query.ratingMax != null) {
      final basis = query.ratingBasis == 'max' ? 'Max' : 'Avg';
      final range =
          query.ratingMin != null && query.ratingMax != null
              ? '${query.ratingMin}–${query.ratingMax}'
              : query.ratingMin != null
              ? '${query.ratingMin}+'
              : '≤${query.ratingMax}';
      chips.add(
        _ActiveChip(
          id: 'rating',
          label: '$basis $range',
          onRemove:
              () => _setQuery(
                _query.copyWith(
                  ratingMin: null,
                  ratingMax: null,
                  ratingBasis: 'average',
                ),
              ),
        ),
      );
    }
    if (query.feds.isNotEmpty) {
      chips.add(
        _ActiveChip(
          id: 'fed',
          label: 'Fed ${query.feds.join(', ')}',
          onRemove: () => _setQuery(_query.copyWith(feds: const [])),
        ),
      );
    }
    if (query.titles.isNotEmpty) {
      chips.add(
        _ActiveChip(
          id: 'title',
          label: 'Title ${query.titles.join(', ')}',
          onRemove: () => _setQuery(_query.copyWith(titles: const [])),
        ),
      );
    }
    if (query.tourIds.isNotEmpty) {
      final name = query.eventName?.trim();
      chips.add(
        _ActiveChip(
          id: 'event',
          label:
              name == null || name.isEmpty
                  ? 'Event (${query.tourIds.length == 1 ? '1 tour' : '${query.tourIds.length} tours'})'
                  : 'Event: $name',
          onRemove:
              () => _setQuery(
                _query.copyWith(tourIds: const [], eventName: null),
              ),
        ),
      );
    }
    if (query.dateFrom != null || query.dateTo != null) {
      final from = query.dateFrom;
      final to = query.dateTo;
      final label =
          from != null && to != null && from == to
              ? DateFormat.yMMMd('en_US').format(from.toUtc())
              : '${from == null ? '…' : DateFormat.yMMMd('en_US').format(from.toUtc())}'
                  ' – '
                  '${to == null ? '…' : DateFormat.yMMMd('en_US').format(to.toUtc())}';
      chips.add(
        _ActiveChip(
          id: 'date',
          label: label,
          onRemove:
              () => _setQuery(_query.copyWith(dateFrom: null, dateTo: null)),
        ),
      );
    }
    return chips;
  }

  Widget _buildBody(
    BuildContext context, {
    required bool phone,
    required ReportsQuery query,
    required ReportGameType? singleType,
    required ReportsPaginationState reports,
    required DesktopCardLayout layout,
    required List<_ReportDay> days,
    required bool active,
    required List<_ActiveChip> chips,
  }) {
    final notifier = ref.read(reportsFeedProvider(query).notifier);
    final loading = reports.isLoading || reports.query != query;
    final requery = loading && reports.items.isNotEmpty;
    final inset = phone ? 0.0 : PageInset.of(context);
    Widget emptyState() {
      if (reports.error != null) {
        // Retrying a type filter the backend cannot run would fail the same
        // way every time; offer the list that does load instead.
        if (reports.typesUnavailable) {
          return _Message(
            title: reports.error!,
            body: 'Every report is still listed under All.',
            actionLabel: 'Show all reports',
            onAction: () => _setQuery(_query.copyWith(types: const [])),
          );
        }
        if (reports.searchUnavailable) {
          return _Message(
            title: reports.error!,
            body: 'Clear the search and filters to browse reports.',
            actionLabel: 'Clear search and filters',
            actionIcon: Icons.close_rounded,
            onAction: _clearAll,
          );
        }
        if (!reports.errorRetryable) {
          // The server refused this query: the same request would fail again.
          final (label, action) = _nonRetryableAction(query);
          return _Message(
            title: reports.error!,
            body: 'Change the search or filters and try again.',
            actionLabel: label,
            actionIcon: Icons.close_rounded,
            onAction: action,
          );
        }
        return _Message(
          title: reports.error!,
          body: 'Check your connection and try again.',
          actionLabel: 'Retry',
          onAction: () => unawaited(notifier.retry()),
        );
      }
      if (loading || reports.hasMore) return const _Spinner();
      if (query.hasAnyNarrowing) {
        final label =
            query.hasSearch && query.hasFilters
                ? 'Clear search and filters'
                : query.hasSearch
                ? 'Clear search'
                : 'Clear filters';
        return _Message(
          title:
              query.hasSearch
                  ? 'No reports with "${query.q}"'
                  : 'No reports match these filters',
          body: 'Try a different word or remove a filter.',
          actionLabel: label,
          actionIcon: Icons.close_rounded,
          onAction:
              query.hasSearch && query.hasFilters
                  ? _clearAll
                  : query.hasSearch
                  ? _clearSearch
                  : _clearFilters,
        );
      }
      return _Message(
        title:
            singleType == null
                ? 'No reports yet'
                : 'No ${singleType.label} reports yet',
        body: 'Analyzed games appear here when their report is published.',
      );
    }

    Widget wideChips(Widget child) {
      if (phone || chips.isEmpty) return child;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(inset, 0, inset, PageGrid.space2),
            child: _DesktopFilterChips(chips: chips, onClearAll: _clearAll),
          ),
          Expanded(child: child),
        ],
      );
    }

    if (days.isEmpty) {
      // The active filters stay in view (and removable) while they load.
      if (loading) return wideChips(const _Spinner());
      if (!phone) {
        final content =
            reports.legacyFallback
                ? Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const _SearchUnavailableNotice(),
                    Expanded(child: emptyState()),
                  ],
                )
                : emptyState();
        return wideChips(content);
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
    final now = DateTime.now().toUtc();

    final list = DesktopGameKeyboardFocus(
      scopeId: 'reports-${widget.tabId}-${query.queryKey}',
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
              routeTitle: reportsRouteTitleForQuery(reports.query),
              routeGames: allShown,
              routeGamesContinuation: BoardTabGamesContinuation.reports(
                reports.query,
              ),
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
            if (reports.legacyFallback)
              const SliverToBoxAdapter(child: _SearchUnavailableNotice()),
            for (final day in days) ...[
              SliverToBoxAdapter(
                key: ValueKey('reports_day_${day.key}'),
                child:
                    phone
                        ? _PhoneReportDay(
                          label: _dayLabel(day.date, now, phone: true),
                          date: day.date,
                          query: query,
                          expanded: !folds.contains(day.key),
                          onToggle: () => _toggleDay(day.key),
                          onShare:
                              (day) => _showReportShare(
                                context,
                                _query.copyWith(dateFrom: day, dateTo: day),
                              ),
                        )
                        // The heading's hover fill bleeds past the grid so
                        // its chevron lines up with the cards' edge.
                        : Padding(
                          padding: EdgeInsets.symmetric(
                            horizontal: inset - _kDayHeaderBleed,
                          ),
                          child: _DayHeader(
                            label: _dayLabel(day.date, now),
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
                narrowed: query.hasAnyNarrowing,
                onRetry: () => unawaited(notifier.retry()),
                nonRetryableAction: _nonRetryableAction(query),
              ),
            ),
            if (phone) const SliverToBoxAdapter(child: SizedBox(height: 72)),
          ],
        );
      },
    );

    final dimmed = AnimatedOpacity(
      opacity: requery ? 0.55 : 1,
      duration: const Duration(milliseconds: 120),
      child: IgnorePointer(ignoring: requery, child: list),
    );
    return wideChips(dimmed);
  }
}

/// One active filter pill in the row under the toolbar.
class _ActiveChip {
  _ActiveChip({required this.id, required this.label, required this.onRemove});
  final String id;
  final String label;
  final VoidCallback onRemove;
}

class _DesktopFilterChips extends StatelessWidget {
  const _DesktopFilterChips({required this.chips, required this.onClearAll});
  final List<_ActiveChip> chips;
  final VoidCallback onClearAll;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 8,
      runSpacing: 6,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        for (final chip in chips)
          DesktopKeyboardAction(
            label: 'Remove ${chip.label}',
            onPress: chip.onRemove,
            child: DesktopToolbarPillButton(
              key: ValueKey('reports_filter_chip_${chip.id}'),
              label: chip.label,
              tooltip: 'Remove ${chip.label}',
              icon: FIcons.x,
              tone: DesktopToolbarPillTone.primary,
              height: 34,
              onPress: chip.onRemove,
            ),
          ),
        if (chips.length >= 2)
          DesktopKeyboardAction(
            label: 'Clear all filters',
            onPress: onClearAll,
            child: DesktopToolbarPillButton(
              key: const ValueKey('reports_clear_all_filters'),
              label: 'Clear all',
              tooltip: 'Clear all filters',
              icon: Icons.filter_alt_off_rounded,
              height: 34,
              onPress: onClearAll,
            ),
          ),
      ],
    );
  }
}

class _SearchUnavailableNotice extends StatelessWidget {
  const _SearchUnavailableNotice();

  @override
  Widget build(BuildContext context) => Padding(
    key: const ValueKey('reports_search_unavailable'),
    padding: const EdgeInsets.fromLTRB(16, 6, 16, 10),
    child: Text(
      "Search isn't available right now",
      style: TextStyle(color: context.chessColors.secondary, fontSize: 12.5),
    ),
  );
}

String _dayLabel(DateTime? date, DateTime now, {bool phone = false}) {
  if (date == null) return 'Unknown date';
  final utc = date.toUtc();
  final day = DateTime.utc(utc.year, utc.month, utc.day);
  final today = DateTime.utc(
    now.toUtc().year,
    now.toUtc().month,
    now.toUtc().day,
  );
  final daysAgo = today.difference(day).inDays;
  if (daysAgo == 0) return 'Today';
  if (daysAgo == 1) return 'Yesterday';
  return DateFormat(
    !phone && day.year == today.year ? 'EEEE, MMM d' : 'EEEE, MMM d, y',
  ).format(day);
}

String _resultLabel(String value) => switch (value) {
  'white' => 'White wins',
  'black' => 'Black wins',
  'draw' => 'Draw',
  _ => value,
};

String _playerResultLabel(String value) => switch (value) {
  'win' => 'Win',
  'draw' => 'Draw',
  'loss' => 'Loss',
  _ => value,
};

String _tcLabel(String value) => switch (value) {
  'standard' => 'Standard',
  'rapid' => 'Rapid',
  'blitz' => 'Blitz',
  'unknown' => 'Unknown',
  _ => value,
};

class _ReportDay {
  _ReportDay(this.key, this.date, this.games);

  final int? key;
  final DateTime? date;
  final List<GamesTourModel> games;
}

/// The report types as the app's segmented tabs, scrolling sideways when the
/// row is narrower than it.
class _ReportTypeTabs extends StatelessWidget {
  const _ReportTypeTabs({
    required this.selected,
    required this.onSelect,
    this.noneSelected = false,
  });

  final ReportGameType? selected;
  final ValueChanged<ReportGameType?> onSelect;
  final bool noneSelected;

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: DesktopSegmentedTabs<ReportGameType?>(
        selected: selected,
        noneSelected: noneSelected,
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
    return _CollapsedReportTypeLabel(
      icon: reportGameTypeIcon(type),
      label: reportGameTypeLabel(type),
    );
  }
}

class _CollapsedReportTypeLabel extends StatelessWidget {
  const _CollapsedReportTypeLabel({required this.label, this.icon});

  final String label;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return Row(
      key: const ValueKey('reports_collapsed_type'),
      mainAxisSize: MainAxisSize.min,
      children: [
        if (icon != null) ...[
          Icon(icon, size: 16, color: context.chessColors.secondary),
          const SizedBox(width: 6),
        ],
        Text(
          label,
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

/// A day's heading: its name. Pressing it folds the day's cards away, as the
/// phone's date header does.
class _DayHeader extends StatefulWidget {
  const _DayHeader({
    required this.label,
    required this.expanded,
    required this.onToggle,
  });

  final String label;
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
    final fg =
        _hovered
            ? context.chessColors.foreground
            : context.chessColors.secondary;
    return Semantics(
      button: true,
      expanded: widget.expanded,
      label: widget.label,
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
  const _ListEnd({
    required this.reports,
    required this.narrowed,
    required this.onRetry,
    required this.nonRetryableAction,
  });

  final ReportsPaginationState reports;
  final bool narrowed;
  final VoidCallback onRetry;

  /// The label and action a refused query offers instead of Retry.
  final (String, VoidCallback) nonRetryableAction;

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
            if (reports.errorRetryable)
              _ReportsActionButton(
                label: 'Retry',
                icon: Icons.refresh_rounded,
                onPress: onRetry,
              )
            else
              _ReportsActionButton(
                label: nonRetryableAction.$1,
                icon: Icons.close_rounded,
                onPress: nonRetryableAction.$2,
              ),
          ],
        ),
      );
    }
    if (reports.isLoading || reports.hasMore) return const _Spinner();
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
      child: Center(
        child: Text(
          narrowed ? 'End of results' : 'No more reports',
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
    required this.body,
    this.actionLabel,
    this.actionIcon = Icons.refresh_rounded,
    this.onAction,
  });

  final String title;
  final String body;
  final String? actionLabel;
  final IconData actionIcon;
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
