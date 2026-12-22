import 'dart:async';
import 'dart:math' as math;

import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/reports/report_game_type.dart';
import 'package:chessever/desktop/reports/reports_query.dart';
import 'package:chessever/desktop/reports/reports_repository.dart';
import 'package:chessever/desktop/state/active_board_game.dart';
import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';

/// The active Reports search and filters. Top level (not auto-disposed) so
/// the web URL (`/app/reports/<key>?…`) and browser Back/Forward can read and
/// write it. Filters do not persist across visits: Home's Reports door resets
/// it, and only the address (a link, a reload, Back) brings a query back.
final reportsQueryProvider = StateProvider<ReportsQuery>(
  (ref) => ReportsQuery.empty,
);

const kReportsFirstPageMaxAge = Duration(minutes: 2);

/// The default list's first page, cards parsed, kept for two idle minutes so
/// a reopened tab paints at once. Failures are released immediately so a
/// later visit retries.
final reportsFirstPageProvider = FutureProvider.autoDispose<ReportsPage>((
  ref,
) async {
  final link = ref.keepAlive();
  final expiry = Timer(kReportsFirstPageMaxAge, link.close);
  ref.onDispose(expiry.cancel);
  try {
    return await ref
        .watch(reportsRepositoryProvider)
        .fetchPage(query: ReportsQuery.empty);
  } catch (_) {
    expiry.cancel();
    link.close();
    rethrow;
  }
});

class ReportsPaginationState {
  const ReportsPaginationState({
    this.query = ReportsQuery.empty,
    this.items = const [],
    this.storyPlies = const {},
    this.storyTypes = const {},
    this.isLoading = false,
    this.isRefreshing = false,
    this.hasMore = true,
    this.error,
    this.errorRetryable = true,
    this.typesUnavailable = false,
    this.searchUnavailable = false,
    this.legacyFallback = false,
  });

  final ReportsQuery query;
  final List<GamesTourModel> items;

  /// Where each loaded game's story starts in one-based plies.
  final Map<String, int> storyPlies;

  /// Which selected report type each loaded game's story tells.
  final Map<String, ReportGameType> storyTypes;
  final bool isLoading;
  final bool isRefreshing;
  final bool hasMore;
  final String? error;

  /// False when retrying [error] would fail the same way (the server
  /// rejected the query's parameters).
  final bool errorRetryable;

  /// The backend cannot filter by report type yet; only All can load.
  final bool typesUnavailable;

  /// The backend has no search RPC; only All, one type and one day load.
  final bool searchUnavailable;

  /// This list came from the legacy read, so search and filters are off.
  final bool legacyFallback;

  /// This list while another query's first page loads: still shown (the
  /// pane dims it) but loading, and without its own error or Retry.
  ReportsPaginationState asStale() => ReportsPaginationState(
    query: query,
    items: items,
    storyPlies: storyPlies,
    storyTypes: storyTypes,
    isLoading: true,
    hasMore: hasMore,
    legacyFallback: legacyFallback,
  );
}

/// One Reports query's pagination stream, shared by the Reports pane and any
/// Board tab opened from it (the board rail pages through the same server
/// query). It stays alive while an open Board tab holds this query as its
/// continuation, even after the Reports tab closed or moved on to another
/// query, and disposes once neither the pane nor such a tab watches it.
final reportsFeedProvider = StateNotifierProvider.autoDispose.family<
  ReportsPaginationNotifier,
  ReportsPaginationState,
  ReportsQuery
>((ref, query) {
  KeepAliveLink? boardHold;
  void syncBoardHold(Map<String, BoardTabGameArgs> tabs) {
    final heldByBoard = tabs.values.any(
      (args) =>
          args.routeGamesContinuation?.kind ==
              BoardTabGamesContinuationKind.reports &&
          args.routeGamesContinuation?.argument == query,
    );
    if (heldByBoard) {
      boardHold ??= ref.keepAlive();
    } else {
      boardHold?.close();
      boardHold = null;
    }
  }

  syncBoardHold(ref.read(boardTabGameArgsByTabIdProvider));
  ref.listen<Map<String, BoardTabGameArgs>>(
    boardTabGameArgsByTabIdProvider,
    (_, next) => syncBoardHold(next),
  );
  ref.onDispose(() {
    boardHold?.close();
    boardHold = null;
  });

  final useFirstPageCache = query.isDefault;
  return ReportsPaginationNotifier(
    ref.watch(reportsRepositoryProvider),
    query: query,
    firstPage:
        useFirstPageCache ? ref.read(reportsFirstPageProvider.future) : null,
    reloadFirstPage:
        useFirstPageCache
            ? () => ref.refresh(reportsFirstPageProvider.future)
            : null,
  );
});

/// What the Reports pane shows for the active query. While a new query's
/// first page is on its way, the list on screen stays (with its own query, so
/// the pane dims it and a card opened from it keeps its own continuation)
/// instead of a blank spinner. Its feed stays watched, so a Board tab opened
/// from it attaches to the pages already loaded.
final reportsPaginationProvider = NotifierProvider.autoDispose<
  ReportsShownListNotifier,
  ReportsPaginationState
>(ReportsShownListNotifier.new);

class ReportsShownListNotifier
    extends AutoDisposeNotifier<ReportsPaginationState> {
  /// The query whose list is on screen.
  ReportsQuery? _shown;

  @override
  ReportsPaginationState build() {
    final query = ref.watch(reportsQueryProvider);
    final current = ref.watch(reportsFeedProvider(query));
    final shown = _shown;
    final waiting =
        current.isLoading && current.items.isEmpty && current.error == null;
    if (waiting && shown != null && shown != query) {
      final previous = ref.watch(reportsFeedProvider(shown));
      if (previous.items.isNotEmpty) return previous.asStale();
    }
    _shown = query;
    return current;
  }
}

/// Newest day first, then the highest average rating within the day, as on
/// the phone. Every loaded card sorts together so a page boundary never
/// splits a day's ranking; pagination keeps the server order and cursor.
final reportsGamesProvider = Provider.autoDispose<List<GamesTourModel>>((ref) {
  final games = ref
      .watch(reportsPaginationProvider.select((state) => state.items))
      .toList(growable: false);
  return sortReportGames(games);
});

List<GamesTourModel> sortReportGames(List<GamesTourModel> games) {
  int averageRating(GamesTourModel game) => effectiveAverageGameRating(
    game.whitePlayer.rating,
    game.blackPlayer.rating,
  );
  final sorted = List<GamesTourModel>.of(games);
  sorted.sort((left, right) {
    final leftDay = reportUtcDayKey(left.lastMoveTime);
    final rightDay = reportUtcDayKey(right.lastMoveTime);
    if (leftDay != rightDay) {
      if (leftDay == null) return 1;
      if (rightDay == null) return -1;
      return rightDay.compareTo(leftDay);
    }
    final byRating = averageRating(right).compareTo(averageRating(left));
    if (byRating != 0) return byRating;
    return left.gameId.compareTo(right.gameId);
  });
  return List.unmodifiable(sorted);
}

const int kMissingGameRatingFallback = 1800;

/// The phone's `effectiveAverageGameRating`: each unrated player counts as
/// the same fallback, and half-point averages round up.
int effectiveAverageGameRating(int? whiteRating, int? blackRating) {
  final white =
      whiteRating != null && whiteRating > 0
          ? whiteRating
          : kMissingGameRatingFallback;
  final black =
      blackRating != null && blackRating > 0
          ? blackRating
          : kMissingGameRatingFallback;
  return ((white + black) / 2).round();
}

/// `yyyymmdd` of the UTC day, or null for an undated game.
int? reportUtcDayKey(DateTime? date) {
  if (date == null) return null;
  final utc = date.toUtc();
  return utc.year * 10000 + utc.month * 100 + utc.day;
}

/// The board's move index one half-move before each report's featured ply.
/// Report plies are one-based and the board uses -1 for the start.
Map<String, int> reportBoardMovesBeforeMoment(Map<String, int> storyPlies) => {
  for (final MapEntry(:key, :value) in storyPlies.entries)
    key: math.max(-1, value - 2),
};

/// One query's pages, one in flight at a time. A refresh or retry cancels the
/// previous HTTP request and ignores its late answer.
class ReportsPaginationNotifier extends StateNotifier<ReportsPaginationState> {
  ReportsPaginationNotifier(
    this._repository, {
    required ReportsQuery query,
    Future<ReportsPage>? firstPage,
    Future<ReportsPage> Function()? reloadFirstPage,
  }) : _query = query,
       _reloadFirstPage = reloadFirstPage,
       super(ReportsPaginationState(query: query)) {
    unawaited(_fetch(reset: true, firstPage: firstPage));
  }

  final ReportsRepository _repository;
  final ReportsQuery _query;
  final Future<ReportsPage> Function()? _reloadFirstPage;
  ReportsPageRequest? _inFlight;
  Future<void>? _inFlightFetch;
  ReportsCursor? _cursor;
  final Set<String> _seenIds = {};
  int _request = 0;
  bool _retryRefresh = true;

  ReportsQuery get query => _query;

  Future<void> refresh() => _fetch(reset: true);

  /// Waits until no page is on its way, so a caller (such as Next Game at
  /// the end of the loaded list) sees it arrive instead of giving up. A
  /// refresh that cancels the awaited page is waited for too.
  Future<void> waitForInFlight() async {
    while (mounted) {
      final inFlight = _inFlightFetch;
      if (inFlight == null) return;
      await inFlight;
    }
  }

  Future<void> loadNextPage() async {
    if (!mounted) return;
    final inFlight = _inFlightFetch;
    if (inFlight != null) {
      await inFlight;
      return;
    }
    if (state.isLoading || !state.hasMore || state.error != null) return;
    await _fetch(reset: false);
  }

  Future<void> retry() async {
    if (!mounted || state.isLoading || state.error == null) return;
    await _fetch(reset: _retryRefresh);
  }

  @override
  void dispose() {
    _inFlight?.cancel();
    _inFlight = null;
    super.dispose();
  }

  Future<void> _fetch({
    required bool reset,
    Future<ReportsPage>? firstPage,
  }) async {
    if (!mounted) return;
    final run = _runFetch(reset: reset, firstPage: firstPage);
    _inFlightFetch = run;
    try {
      await run;
    } finally {
      if (identical(_inFlightFetch, run)) _inFlightFetch = null;
    }
  }

  Future<void> _runFetch({
    required bool reset,
    Future<ReportsPage>? firstPage,
  }) async {
    final request = ++_request;
    final query = _query;
    final after = reset ? null : _cursor;
    final sameQuery = state.query == query;
    final keepLegacy = sameQuery && state.legacyFallback;
    _retryRefresh = reset;
    _inFlight?.cancel();
    _inFlight = null;
    state = ReportsPaginationState(
      query: query,
      items: state.items,
      storyPlies: state.storyPlies,
      storyTypes: state.storyTypes,
      isLoading: true,
      isRefreshing: reset && state.items.isNotEmpty,
      hasMore: reset ? true : state.hasMore,
      legacyFallback: keepLegacy,
    );
    try {
      final future =
          firstPage ??
          (reset && _reloadFirstPage != null
              ? _reloadFirstPage()
              : () {
                final request = _repository.requestPage(
                  query: query,
                  after: after,
                );
                _inFlight = request;
                return request.future;
              }());
      final page = await future;
      if (!mounted || request != _request || query != _query) return;
      if (page.nextCursor != null && page.nextCursor == after) {
        throw StateError('Report pagination did not advance');
      }
      if (reset) _seenIds.clear();
      final items = <GamesTourModel>[
        if (!reset) ...state.items,
        for (final game in page.items)
          if (_seenIds.add(game.gameId)) game,
      ];
      _cursor = page.nextCursor;
      state = ReportsPaginationState(
        query: query,
        items: List.unmodifiable(items),
        storyPlies: Map.unmodifiable({
          if (!reset) ...state.storyPlies,
          ...page.storyPlies,
        }),
        storyTypes: Map.unmodifiable({
          if (!reset) ...state.storyTypes,
          ...page.storyTypes,
        }),
        hasMore: page.nextCursor != null,
        legacyFallback: page.legacyFallback,
      );
    } catch (error) {
      if (!mounted || request != _request || query != _query) return;
      if (error is ReportRequestCancelled) return;
      final typesUnavailable = error is ReportGameTypesUnavailable;
      final searchUnavailable = error is ReportSearchUnavailable;
      final requestError = error is ReportsRequestException ? error : null;
      final message =
          typesUnavailable
              ? 'Report filters are not available yet. Choose All to browse reports.'
              : searchUnavailable
              ? "Search isn't available right now"
              : requestError != null && !requestError.retryable
              ? requestError.message
              : state.items.isEmpty
              ? requestError?.message ?? "Couldn't load reports"
              : reset
              ? "Couldn't refresh reports"
              : "Couldn't load more reports";
      // A failed refresh keeps the list it was refreshing (a Board tab may be
      // paging through it); only the error is new.
      state = ReportsPaginationState(
        query: query,
        items: state.items,
        storyPlies: state.storyPlies,
        storyTypes: state.storyTypes,
        hasMore: state.hasMore,
        typesUnavailable: typesUnavailable,
        searchUnavailable: searchUnavailable,
        legacyFallback: keepLegacy,
        error: message,
        errorRetryable: requestError?.retryable ?? true,
      );
    }
  }
}
