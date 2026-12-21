import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/reports/report_game_type.dart';
import 'package:chessever/desktop/reports/reports_repository.dart';
import 'package:chessever/desktop/state/active_board_game.dart';
import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';

/// The active report type: null browses every saved report. Top level (not
/// auto-disposed) so the web URL (`/app/reports/<key>`) can read and write it
/// and a reopened Reports tab keeps the reader's choice.
final reportsGameTypeProvider = StateProvider<ReportGameType?>((ref) => null);

/// UTC calendar day (from a shared date link); null browses every day.
final reportsDateProvider = StateProvider<DateTime?>((ref) => null);

/// Stable identity for one Reports feed stream (type + optional UTC day),
/// shared between the Reports pane and any Board tab opened from it.
@immutable
class ReportsFeedKey {
  const ReportsFeedKey({this.gameType, DateTime? day}) : _dayUtc = day;

  factory ReportsFeedKey.normalized({ReportGameType? gameType, DateTime? day}) {
    final utc = day?.toUtc();
    return ReportsFeedKey(
      gameType: gameType,
      day: utc == null ? null : DateTime.utc(utc.year, utc.month, utc.day),
    );
  }

  final ReportGameType? gameType;
  final DateTime? _dayUtc;

  DateTime? get day => _dayUtc;

  String? get dayIso =>
      _dayUtc == null
          ? null
          : '${_dayUtc.year.toString().padLeft(4, '0')}-'
              '${_dayUtc.month.toString().padLeft(2, '0')}-'
              '${_dayUtc.day.toString().padLeft(2, '0')}';

  String get signature => '${gameType?.key ?? 'all'}:${dayIso ?? 'any'}';

  Map<String, Object?> toJson() => <String, Object?>{
    if (gameType != null) 'gameType': gameType!.key,
    if (dayIso != null) 'day': dayIso,
  };

  static ReportsFeedKey fromJson(Map<String, Object?> json) {
    final rawType = json['gameType']?.toString();
    final rawDay = json['day']?.toString().trim();
    DateTime? parsedDay;
    if (rawDay != null && rawDay.isNotEmpty) {
      final dateOnly = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$').firstMatch(rawDay);
      if (dateOnly != null) {
        parsedDay = DateTime.utc(
          int.parse(dateOnly.group(1)!),
          int.parse(dateOnly.group(2)!),
          int.parse(dateOnly.group(3)!),
        );
      } else {
        parsedDay = DateTime.tryParse(rawDay);
      }
    }
    return ReportsFeedKey.normalized(
      gameType: ReportGameType.fromKey(rawType),
      day: parsedDay,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ReportsFeedKey &&
          other.gameType == gameType &&
          other._dayUtc == _dayUtc;

  @override
  int get hashCode => Object.hash(gameType, _dayUtc);

  @override
  String toString() => signature;
}

final reportsFeedKeyProvider = Provider<ReportsFeedKey>((ref) {
  return ReportsFeedKey.normalized(
    gameType: ref.watch(reportsGameTypeProvider),
    day: ref.watch(reportsDateProvider),
  );
});

const kReportsFirstPageMaxAge = Duration(minutes: 2);

/// The All list's first page, cards parsed, kept for two idle minutes so a
/// Home tile can warm it before the click and a reopened tab paints at once.
/// Failures are released immediately so a later visit retries.
final reportsFirstPageProvider = FutureProvider.autoDispose<ReportsPage>((
  ref,
) async {
  final link = ref.keepAlive();
  final expiry = Timer(kReportsFirstPageMaxAge, link.close);
  ref.onDispose(expiry.cancel);
  try {
    return await ref.watch(reportsRepositoryProvider).fetchPage();
  } catch (_) {
    expiry.cancel();
    link.close();
    rethrow;
  }
});

class ReportsPaginationState {
  const ReportsPaginationState({
    this.items = const [],
    this.storyPlies = const {},
    this.isLoading = false,
    this.isRefreshing = false,
    this.hasMore = true,
    this.error,
    this.typesUnavailable = false,
  });

  final List<GamesTourModel> items;

  /// Where the filtered story starts in each loaded game.
  final Map<String, int> storyPlies;
  final bool isLoading;
  final bool isRefreshing;
  final bool hasMore;
  final String? error;

  /// The backend cannot filter by report type yet; only All can load.
  final bool typesUnavailable;
}

/// Per-filter Reports pagination stream shared by [DesktopReportsPane] and any
/// Board tab opened from it. Stays alive while an open Board tab references
/// this key (even if the sidebar is collapsed or the Reports tab was replaced)
/// and disposes once both the Reports pane and those Board tabs are gone.
final reportsFeedProvider = StateNotifierProvider.autoDispose.family<
  ReportsPaginationNotifier,
  ReportsPaginationState,
  ReportsFeedKey
>((ref, key) {
  KeepAliveLink? boardHold;
  void syncBoardHold(Map<String, BoardTabGameArgs> tabs) {
    final heldByBoard = tabs.values.any(
      (args) =>
          args.routeGamesContinuation?.kind ==
              BoardTabGamesContinuationKind.reports &&
          args.routeGamesContinuation?.argument == key,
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

  final useFirstPageCache = key.gameType == null && key.day == null;
  return ReportsPaginationNotifier(
    ref.watch(reportsRepositoryProvider),
    gameType: key.gameType,
    day: key.day,
    firstPage:
        useFirstPageCache ? ref.read(reportsFirstPageProvider.future) : null,
    reloadFirstPage:
        useFirstPageCache
            ? () => ref.refresh(reportsFirstPageProvider.future)
            : null,
  );
});

final reportsPaginationProvider = Provider.autoDispose<ReportsPaginationState>((
  ref,
) {
  final key = ref.watch(reportsFeedKeyProvider);
  return ref.watch(reportsFeedProvider(key));
});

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

/// One in-flight page at a time. Refresh supersedes earlier requests without
/// letting a late response replace the fresh list or advance its cursor.
class ReportsPaginationNotifier extends StateNotifier<ReportsPaginationState> {
  ReportsPaginationNotifier(
    this._repository, {
    Future<ReportsPage>? firstPage,
    this.reloadFirstPage,
    this.gameType,
    this.day,
  }) : super(const ReportsPaginationState()) {
    unawaited(_fetch(reset: true, firstPage: firstPage));
  }

  final ReportsRepository _repository;
  final ReportGameType? gameType;
  final DateTime? day;
  final Future<ReportsPage> Function()? reloadFirstPage;
  ReportsCursor? _cursor;
  final Set<String> _seenIds = {};
  int _request = 0;
  bool _retryRefresh = true;
  Future<void>? _inFlightFetch;

  Future<void> refresh() => _fetch(reset: true);

  /// Waits for an already running fetch so a caller (such as Next Game at the
  /// end of the loaded list) observes the incoming page instead of dropping.
  Future<void> waitForInFlight() async {
    final inFlight = _inFlightFetch;
    if (inFlight != null) await inFlight;
  }

  Future<void> loadNextPage() async {
    if (!mounted) return;
    final inFlight = _inFlightFetch;
    if (inFlight != null) {
      await inFlight;
      return;
    }
    if (state.isLoading || !state.hasMore || state.error != null) {
      return;
    }
    await _fetch(reset: false);
  }

  Future<void> retry() async {
    if (!mounted || state.isLoading || state.error == null) return;
    await _fetch(reset: _retryRefresh);
  }

  Future<void> _fetch({
    required bool reset,
    Future<ReportsPage>? firstPage,
  }) async {
    if (!mounted) return;
    final request = ++_request;
    final after = reset ? null : _cursor;
    _retryRefresh = reset;
    state = ReportsPaginationState(
      items: state.items,
      storyPlies: state.storyPlies,
      isLoading: true,
      isRefreshing: reset && state.items.isNotEmpty,
      hasMore: state.hasMore,
    );
    final run = _runFetch(
      request: request,
      reset: reset,
      after: after,
      firstPage: firstPage,
    );
    _inFlightFetch = run;
    try {
      await run;
    } finally {
      if (identical(_inFlightFetch, run)) _inFlightFetch = null;
    }
  }

  Future<void> _runFetch({
    required int request,
    required bool reset,
    required ReportsCursor? after,
    Future<ReportsPage>? firstPage,
  }) async {
    try {
      final selectedDay = day;
      final page =
          await (firstPage ??
              (reset && reloadFirstPage != null
                  ? reloadFirstPage!()
                  : _repository.fetchPage(
                    after: after,
                    gameType: gameType,
                    since:
                        selectedDay == null
                            ? null
                            : DateTime.utc(
                              selectedDay.year,
                              selectedDay.month,
                              selectedDay.day,
                            ),
                    until:
                        selectedDay == null
                            ? null
                            : DateTime.utc(
                              selectedDay.year,
                              selectedDay.month,
                              selectedDay.day + 1,
                            ),
                  )));
      if (!mounted || request != _request) return;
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
        items: List.unmodifiable(items),
        storyPlies: Map.unmodifiable({
          if (!reset) ...state.storyPlies,
          ...page.storyPlies,
        }),
        hasMore: page.nextCursor != null,
      );
    } catch (error) {
      if (!mounted || request != _request) return;
      state = ReportsPaginationState(
        items: state.items,
        storyPlies: state.storyPlies,
        hasMore: state.hasMore,
        typesUnavailable: error is ReportGameTypesUnavailable,
        error:
            error is ReportGameTypesUnavailable
                ? 'Report filters are not available yet. Choose All to browse reports.'
                : state.items.isEmpty
                ? "Couldn't load reports"
                : reset
                ? "Couldn't refresh reports"
                : "Couldn't load more reports",
      );
    }
  }
}
