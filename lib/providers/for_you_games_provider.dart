import 'dart:async';

import 'package:chessever/providers/error_logger_provider.dart';
import 'package:chessever/providers/event_favorite_players_provider.dart';
import 'package:chessever/providers/event_pin_refresh_provider.dart';
import 'package:chessever/providers/favorite_events_provider.dart';
import 'package:chessever/providers/favorite_players_provider.dart';
import 'package:chessever/providers/for_you_games_logic.dart';
import 'package:chessever/providers/live_refresh.dart';
import 'package:chessever/providers/live_stream_lifecycle_provider.dart';
import 'package:chessever/repository/api_utils/api_exceptions.dart';
import 'package:chessever/repository/favorites/models/favorite_event.dart';
import 'package:chessever/repository/favorites/models/favorite_player.dart';
import 'package:chessever/repository/local_storage/tournament/games/pin_games_local_storage.dart';
import 'package:chessever/repository/supabase/game/game_stream_repository.dart';
import 'package:chessever/repository/supabase/game/game_repository.dart';
import 'package:chessever/repository/supabase/game/games.dart';
import 'package:chessever/repository/supabase/group_broadcast/group_broadcast.dart';
import 'package:chessever/repository/supabase/group_broadcast/group_tour_repository.dart';
import 'package:chessever/screens/group_event/model/tour_event_card_model.dart';
import 'package:chessever/screens/group_event/providers/live_event_feed.dart';
import 'package:chessever/screens/group_event/providers/live_group_broadcast_id_provider.dart';
import 'package:chessever/screens/group_event/providers/sorting_all_event_provider.dart';
import 'package:chessever/screens/group_event/widget/filter_popup/filter_popup_provider.dart';
import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever/screens/tour_detail/games_tour/providers/games_pin_provider.dart';
import 'package:chessever/screens/tour_detail/games_tour/providers/games_tour_provider.dart';
import 'package:chessever/screens/tour_detail/games_tour/providers/games_tour_screen_provider.dart';
import 'package:chessever/screens/tour_detail/games_tour/widgets/game_card_wrapper/live_game_card_provider.dart';
import 'package:chessever/screens/chessboard/provider/game_pgn_stream_provider.dart';
import 'package:chessever/screens/tour_detail/games_tour/providers/live_rounds_id_provider.dart';
import 'package:chessever/screens/tour_detail/provider/tour_detail_mode_provider.dart';
import 'package:chessever/screens/tour_detail/provider/tour_detail_screen_provider.dart';
import 'package:clock/clock.dart';
import 'package:collection/collection.dart';
import 'package:flutter/foundation.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

const int kGamesPerEvent = 4;
const int kDesktopForYouGamesPerEvent = 12;
const int _kPageSize = 20;
const Duration _kForYouStaleThreshold = Duration(minutes: 5);

/// Shortest time between two top-games reads nobody asked for: boards
/// finishing, rounds changing, the check of the boards in play. Moves, clocks
/// and results reach the cards over their own channel meanwhile; only which
/// boards a row shows waits. In a Swiss round one open page read them 44 times
/// in 20 minutes. A row left without a board in play does not wait, see
/// [ForYouNotifier.checkLiveBoards].
const Duration kForYouTopGamesGap = Duration(minutes: 2);

/// The most events one question for boards covers. Without a session the
/// database stops a question after 3 s: in a busy World Rapid round two of
/// three for 30 events and more, and next to none of the small ones. With one
/// it has 8 s, but 20 events are 300 kB, which a slow connection does not
/// bring in one go.
const int kForYouTopGamesPart = 12;

/// How long the boards of one part may take to arrive. The database limits its
/// own work, so this is for the way here: an answer given up on has already
/// cost everything, and asking again only starts the same download over.
const Duration kForYouTopGamesReadLimit = Duration(seconds: 30);

/// How long the list waits for the boards of its first rows. After that it
/// shows with those rows still loading.
const Duration _kForYouListWait = Duration(seconds: 6);

/// The most events one background re-read of the list covers. Rows loaded
/// beyond it stay as they are.
const int _kForYouRereadLimit = 60;

/// The list is not re-read while the reader scrolled this recently, so rows
/// do not move under them.
const Duration kForYouScrollRest = Duration(minutes: 1);

/// How often the feed on screen asks which boards are in play.
const Duration kForYouLiveBoardCheckInterval = Duration(seconds: 20);

/// A board is in play with a move this recent; the same window
/// `get_for_you_top_games` uses to rank live boards first.
const Duration _kForYouLiveBoardWindow = Duration(minutes: 120);

/// The most live events one check covers.
const int _kForYouLiveBoardCheckEventLimit = 40;

int get _topGamesPerEventSnapshotLimit {
  if (kIsWeb) return kGamesPerEvent;
  return switch (defaultTargetPlatform) {
    TargetPlatform.macOS ||
    TargetPlatform.windows ||
    TargetPlatform.linux => kDesktopForYouGamesPerEvent,
    _ => kGamesPerEvent,
  };
}

/// The desktop shell overrides this in both native and browser startup.
/// Shared/mobile callers retain their existing four-game preview contract.
final forYouGamesPerEventLimitProvider = Provider<int>(
  (ref) => _topGamesPerEventSnapshotLimit,
);

/// One bounded realtime key shared by For You membership refresh and every
/// rendered card leaf for the same event.
///
/// Terminal rows remain represented while the snapshot is mounted so a
/// result event cannot detach the channel before a trailing final PGN/FEN or
/// player correction arrives.
LiveGamesBatchKey forYouEventLiveBatchKey({
  required String eventId,
  required String tourId,
  required Iterable<GamesTourModel> games,
  int? maxGames,
}) {
  final boundedGames = games
      .take(maxGames ?? _topGamesPerEventSnapshotLimit)
      .toList(growable: false);
  final keysByGame = liveBatchKeysForGames(
    games: boundedGames,
    scopePrefix: 'for_you:$eventId:$tourId',
    includeFinishedGames: true,
  );
  if (keysByGame.isNotEmpty) return keysByGame.values.first;
  return LiveGamesBatchKey(
    scopeId: 'for_you:$eventId:$tourId:empty',
    gameIds: const <String>[],
  );
}

final forYouTopGamesSnapshotCacheProvider =
    StateProvider<Map<String, ForYouEventGamesSnapshot>>((ref) {
      return const <String, ForYouEventGamesSnapshot>{};
    });

@visibleForTesting
Map<String, ForYouEventGamesSnapshot> mergeForYouTopGameSnapshots({
  required Map<String, ForYouEventGamesSnapshot> current,
  required Map<String, ForYouEventGamesSnapshot> incoming,
  required bool replace,
}) {
  var changed =
      replace && !setEquals(current.keys.toSet(), incoming.keys.toSet());
  final merged =
      replace
          ? <String, ForYouEventGamesSnapshot>{}
          : <String, ForYouEventGamesSnapshot>{...current};

  for (final entry in incoming.entries) {
    final existing = current[entry.key];
    // A fetch that comes back with no boards for an event we already have a
    // preview for is a transient, such as a live refresh that raced a round
    // rollover. It is not the server saying the event lost its games. Since an
    // empty snapshot hides the entire row, keep the last good preview until a
    // fetch actually answers with boards.
    if (existing != null && existing.hasGames && !entry.value.hasGames) {
      if (replace) merged[entry.key] = existing;
      continue;
    }
    if (existing != null &&
        areEquivalentForYouSnapshots(existing, entry.value)) {
      if (replace) merged[entry.key] = existing;
      continue;
    }
    merged[entry.key] = entry.value;
    changed = true;
  }

  return changed ? merged : current;
}

// ============================================================================
// FOR YOU EVENTS - PAGINATED WITH SUPABASE QUERIES
// ============================================================================

class ForYouState {
  final List<GroupEventCardModel> events;
  final bool isLoading;
  final bool hasMore;
  final String? error;

  const ForYouState({
    this.events = const [],
    this.isLoading = false,
    this.hasMore = true,
    this.error,
  });

  ForYouState copyWith({
    List<GroupEventCardModel>? events,
    bool? isLoading,
    bool? hasMore,
    String? error,
  }) {
    return ForYouState(
      events: events ?? this.events,
      isLoading: isLoading ?? this.isLoading,
      hasMore: hasMore ?? this.hasMore,
      error: error,
    );
  }
}

class ForYouNotifier extends StateNotifier<ForYouState> {
  final Ref ref;
  int _offset = 0;
  bool _isFetching = false;
  bool _isInitialFetching = false;
  DateTime? _lastRefreshAt;
  final Map<String, int> _sessionEventOrder = <String, int>{};
  int _nextSessionEventOrder = 0;
  // Always holds the canonical (non-live-first) feed order for this session.
  // Live-first reordering is projected on top of this list in `_present`, so
  // toggling Live first on or off updates the UI synchronously in 0 ms.
  List<GroupEventCardModel> _sessionEvents = const [];
  bool _pendingFavoritePlayerOrderHydration = false;
  bool _isRefreshingVisibleTopGameSnapshots = false;
  final Set<String> _handledFinishedTopGameRefreshes = <String>{};
  // Events without boards only because the fetch failed or timed out. Their
  // rows stay loading and are fetched again with backoff.
  final Set<String> _unresolvedTopGameEventIds = <String>{};
  Timer? _unresolvedTopGameRetryTimer;
  int _unresolvedTopGameRetryAttempt = 0;
  // In-flight `hydrateEvents` ids, so repeated live-first recomputes cannot
  // stack duplicate fetches for the same event.
  final Set<String> _hydratingEventIds = <String>{};
  // Events whose top-game preview fetch is in flight, so a top-up pass
  // ([_ensureTopGameSnapshotsForEvents]) never stacks a second request for
  // an event a fetch is already answering.
  final Set<String> _inFlightTopGameEventIds = <String>{};
  // Live first projects over `_sessionEvents` immediately on toggle and uses
  // `getLiveFirstGroupBroadcasts` in the background to reconcile off-page live
  // events into `_liveCohortAdditions` without mutating canonical order.
  bool _liveFirst = false;
  List<String> _liveCohortIds = const <String>[];
  List<GroupEventCardModel> _liveCohortAdditions =
      const <GroupEventCardModel>[];
  int _liveFirstCohortGeneration = 0;
  final Set<String> _reconciledLiveSignalIds = <String>{};
  // The live-board check ([checkLiveBoards]): each event's tours, read once
  // per feed load, and per event the boards in play a fetch was last asked
  // for, so one live set asks the server once.
  final Map<String, List<String>> _tourIdsByEvent = <String, List<String>>{};
  final Map<String, String> _liveRepickRequested = <String, String>{};
  bool _isCheckingLiveBoards = false;
  // Waits after failed reads of the event list and of the rows' boards.
  final LiveRetryGate _listGate = LiveRetryGate();
  final LiveRetryGate _boardGate = LiveRetryGate();
  // Live events whose own read failed; only these are asked for again.
  final LiveRetryGate _hydrationGate = LiveRetryGate();
  final Set<String> _failedHydrationIds = <String>{};
  DateTime? _lastScrollAt;
  bool _loadMoreRequested = false;
  final Set<String> _queuedTopGameEventIds = <String>{};
  Timer? _queuedTopGamesTimer;
  DateTime? _topGamesRequestedAt;
  Future<void> _lastTopGamesPart = Future<void>.value();
  bool _onScreen = false;

  /// Said by [forYouLiveBoardCheckProvider]. A feed nobody sees keeps what it
  /// would have read again for the moment it is back.
  set onScreen(bool value) {
    if (_onScreen == value) return;
    _onScreen = value;
    if (!value) {
      _queuedTopGamesTimer?.cancel();
      _queuedTopGamesTimer = null;
    } else if (_queuedTopGameEventIds.isNotEmpty) {
      unawaited(_requestTopGames(const <String>[]));
    }
  }

  ForYouNotifier(this.ref) : super(const ForYouState(isLoading: true)) {
    _liveFirst = ref.read(liveFirstOrderingProvider);
    _setupListeners();
    _loadInitial();
  }

  void _setupListeners() {
    // Live first reorders the loaded feed synchronously and reconciles
    // off-page live events in the background.
    ref.listen<bool>(liveFirstOrderingProvider, (_, next) {
      unawaited(setLiveFirst(next));
    });

    // Match the Current tab's behavior: when a tour transitions ongoing→live
    // (or live→completed), re-derive tourEventCategory on every existing card
    // so the _NextRoundLine flips from "starts in…" to "LIVE" without waiting
    // for a full refetch.
    ref.listen<AsyncValue<List<String>>>(liveGroupBroadcastIdsProvider, (
      _,
      next,
    ) {
      next.whenData((liveIds) {
        // Deferred off the notification callstack. Publishing state from inside
        // another provider's synchronous notification let Riverpod deliver it to
        // a listener list captured before a just-unmounted pane was removed,
        // which asserted `_lifecycleState != defunct` in markNeedsBuild. The
        // live-ids poll then repeated that assert on every tick and left the For
        // You feed stuck on its spinner.
        Future<void>.microtask(() async {
          if (!mounted) return;
          await hydrateEvents(liveIds);
          if (!mounted) return;
          _refreshTopGameSnapshotsForLiveSignal();
        });
      });
    });

    ref.listen<AsyncValue<List<String>>>(liveRoundsIdProvider, (
      previous,
      next,
    ) {
      next.whenData((liveRoundIds) {
        if (!shouldRefreshForYouSnapshotsForLiveRoundIds(
          previous?.valueOrNull,
          liveRoundIds,
        )) {
          return;
        }

        _refreshTopGameSnapshotsForLiveSignal();
      });
    });

    // A live stream works again after failing: what failed meanwhile is read
    // on the next check instead of after the rest of its wait.
    ref.listen<int>(liveRecoveryProvider, (_, _) {
      _boardGate.reset();
      _hydrationGate.reset();
      if (!_listGate.failing) return;
      _listGate.reset();
      _lastRefreshAt = null;
    });

    // Set while the reader scrolls the live cards.
    ref.listen<bool>(liveGameCardsPausedProvider, (_, _) {
      _lastScrollAt = clock.now();
    });

    ref.listen(favoritePlayersProviderNew, (_, next) {
      final shouldFinalizeOrder =
          _pendingFavoritePlayerOrderHydration &&
          _favoriteFideIdsFrom(
            next.valueOrNull ?? const <FavoritePlayer>[],
          ).isNotEmpty;

      if (next.hasValue && !shouldFinalizeOrder) {
        _pendingFavoritePlayerOrderHydration = false;
      }

      unawaited(
        _refreshVisibleFavoritePlayerCounts(
          finalizeOrderAfterRefresh: shouldFinalizeOrder,
        ),
      );
    });

    ref.listen(favoriteEventsProvider, (_, next) {
      next.whenData((_) => _resortVisibleEventsForFavoriteChange());
    });

    // The mobile For You screen ranks at paint time against
    // `eventFavoritePlayersCacheProvider`, so a heart count that hydrates after
    // the page was fetched still bubbles its event. The desktop feed has no
    // render-time sort hook, so apply the same rule here: any heart data that
    // lands (prefetch, card hydration, or a resume refresh) re-ranks the
    // visible list with the cache the sort reads.
    ref.listen<Map<String, EventFavoritePlayers>>(
      eventFavoritePlayersCacheProvider,
      (previous, next) {
        if (identical(previous, next)) return;
        // A fetch in flight publishes its own sorted page; reordering the
        // previous list now would only show an intermediate order.
        if (_isFetching) return;
        _resortVisibleEventsForFavoriteChange();
      },
    );
  }

  Future<void> _loadInitial() async {
    await _fetchPage(isInitial: true);
  }

  Future<void> refresh() async {
    _offset = 0;
    _liveFirstCohortGeneration++;
    _reconciledLiveSignalIds.clear();
    // A new stage can add a tour to an event.
    _tourIdsByEvent.clear();
    state = state.copyWith(isLoading: true, error: null);
    // Keep the last resolved snapshots mounted while the replacement page is
    // loading. Clearing this cache first leaves every retained off-page live
    // event with no snapshot, and a missing cache entry is represented by an
    // indefinite loading skeleton in the desktop For You feed.
    await _fetchPage(isInitial: true);
    if (mounted) {
      bumpForYouEventsRefreshSignal(ref);
    }
  }

  /// Switches Live-first mode immediately without waiting on network round
  /// trips.
  ///
  /// `_sessionEvents` preserves the canonical (non-live-first) feed order, so
  /// toggling on promotes loaded live events in the same frame and toggling
  /// off restores canonical order with zero network calls. While on, a single
  /// lightweight cohort query reconciles any off-page live events in the
  /// background without re-fetching the page or cached top-game snapshots.
  Future<void> setLiveFirst(bool value) async {
    if (_liveFirst == value) return;
    _liveFirst = value;
    final generation = ++_liveFirstCohortGeneration;

    if (_sessionEvents.isNotEmpty) {
      final presented = _present(_sessionEvents);
      if (!listEquals(presented, state.events)) {
        state = state.copyWith(events: presented, error: null);
      }
    }

    if (!value || _isInitialFetching) return;
    await _reconcileLiveFirstCohort(generation);
  }

  /// Reconciles the live cohort in the background when a live signal reports
  /// an event id the last server cohort query predates.
  Future<void> refreshLiveFirstOrder(Iterable<String> liveIds) async {
    if (!_liveFirst || _isInitialFetching || state.isLoading) return;
    final ranked = _liveCohortIds.toSet();
    final unreconciled = <String>[
      for (final raw in liveIds)
        if (raw.trim().isNotEmpty &&
            !ranked.contains(raw.trim()) &&
            !_reconciledLiveSignalIds.contains(raw.trim()))
          raw.trim(),
    ];
    if (unreconciled.isEmpty) return;
    _reconciledLiveSignalIds.addAll(unreconciled);
    await _reconcileLiveFirstCohort(_liveFirstCohortGeneration);
  }

  ({
    List<String> formatFilters,
    Set<String> statusFilters,
    int? minElo,
    int? maxElo,
  })
  _readAppliedFilterParams() {
    final appliedFilters = ref.read(forYouAppliedFilterProvider);

    final formatFilters =
        appliedFilters.formatsAndStates
            .where(
              (f) => ['blitz', 'rapid', 'standard'].contains(f.toLowerCase()),
            )
            .map((f) => f.toLowerCase())
            .toList();

    final statusFilters =
        appliedFilters.formatsAndStates
            .where((f) => ['live', 'completed'].contains(f.toLowerCase()))
            .map((f) => f.toLowerCase())
            .toSet();

    final minElo = appliedFilters.eloRange.start.round();
    final maxElo = appliedFilters.eloRange.end.round();
    final hasEloFilter =
        minElo > defaultFilterPopupState.eloRange.start.round() ||
        maxElo < defaultFilterPopupState.eloRange.end.round();

    return (
      formatFilters: formatFilters,
      statusFilters: statusFilters,
      minElo: hasEloFilter ? minElo : null,
      maxElo: hasEloFilter ? maxElo : null,
    );
  }

  Future<void> refreshIfStale({
    Duration maxAge = _kForYouStaleThreshold,
  }) async {
    if (_isFetching || state.isLoading) return;
    final lastRefreshAt = _lastRefreshAt;
    if (lastRefreshAt == null ||
        clock.now().difference(lastRefreshAt) >= maxAge) {
      await refresh();
    }
  }

  Future<void> loadMore() async {
    if (_isFetching) _loadMoreRequested = true;
    if (_isFetching || !state.hasMore || state.isLoading) return;
    await _fetchPage(isInitial: false);
  }

  /// Re-reads the event list in place when it is old, or when its last read
  /// failed and the wait after that failure is over.
  ///
  /// Called every [kForYouLiveBoardCheckInterval] while the feed is on screen
  /// and at once on return, so a computer that slept through the interval
  /// catches up on its first check. No loading state: the rows stay.
  Future<void> keepListCurrent({DateTime? now}) async {
    if (!mounted || _isFetching) return;
    final at = now ?? clock.now();
    if (_failedHydrationIds.isNotEmpty && _hydrationGate.isOpen(at)) {
      final live =
          ref.read(liveGroupBroadcastIdsProvider).valueOrNull ??
          const <String>[];
      final again = _failedHydrationIds.intersection(live.toSet());
      _failedHydrationIds.clear();
      if (again.isNotEmpty) unawaited(hydrateEvents(again));
    }
    if (!_listGate.isOpen(at)) return;
    final last = _lastRefreshAt;
    final age = last == null ? null : at.difference(last);
    final due =
        _listGate.failing ||
        age == null ||
        age.isNegative ||
        age >= _kForYouStaleThreshold;
    if (!due) return;
    final scrolledAt = _lastScrollAt;
    if (_sessionEvents.isNotEmpty &&
        scrolledAt != null &&
        at.difference(scrolledAt).abs() < kForYouScrollRest) {
      return;
    }
    // A new stage can add a tour to an event.
    _tourIdsByEvent.clear();
    _loadMoreRequested = false;
    await _fetchPage(isInitial: true, inPlace: true, now: at);
    if (!mounted) return;
    if (_loadMoreRequested) unawaited(loadMore());
  }

  Future<void> _fetchPage({
    required bool isInitial,
    bool inPlace = false,
    DateTime? now,
  }) async {
    if (_isFetching) return;
    _isFetching = true;
    if (isInitial) _isInitialFetching = true;
    // An in-place read covers what is loaded, so a reader who paged further
    // keeps those rows.
    final offset = isInitial ? 0 : _offset;
    final loaded = _offset;
    final limit =
        inPlace ? loaded.clamp(_kPageSize, _kForYouRereadLimit) : _kPageSize;

    try {
      final filters = _readAppliedFilterParams();
      final formatFilters = filters.formatFilters;
      final statusFilters = filters.statusFilters;
      final minElo = filters.minElo;
      final maxElo = filters.maxElo;
      final hasEloFilter = minElo != null || maxElo != null;

      // Query Supabase with filters
      final repo = ref.read(groupBroadcastRepositoryProvider);

      // Kick off the live cohort query in parallel with the initial page fetch
      // whenever Live first is already enabled.
      final Future<List<GroupBroadcast>?>? prefetchedLiveCohort =
          isInitial && _liveFirst
              ? _fetchLiveCohortBroadcasts(
                repo: repo,
                timeControlFilters: formatFilters,
                minElo: minElo,
                maxElo: maxElo,
              )
              : null;

      // Prefer cached live IDs so For You can render after app resume even
      // while the realtime settings stream is reconnecting.
      final liveIds = await _getLiveIdsSnapshot();

      final broadcasts = await repo
          .getForYouGroupBroadcasts(
            limit: limit,
            offset: offset,
            timeControlFilters: formatFilters.isNotEmpty ? formatFilters : null,
            minElo: minElo,
            maxElo: maxElo,
            statusFilters:
                statusFilters.isNotEmpty ? statusFilters.toList() : null,
          )
          .timeout(kLiveReadTimeout);

      debugPrint(
        '[ForYou] RPC fetched ${broadcasts.length} events (offset: $offset, filters: format=$formatFilters, elo=$hasEloFilter, status=$statusFilters)',
      );

      final keepsTail = inPlace && loaded > limit;
      final dbHasMore = keepsTail ? state.hasMore : broadcasts.length >= limit;
      _offset = keepsTail ? loaded : offset + broadcasts.length;

      // Convert to models
      final models =
          broadcasts
              .map((b) => GroupEventCardModel.fromGroupBroadcast(b, liveIds))
              .toList();

      // Initial/stale refreshes merge the new page into the warm cache first.
      // Once the final event list is known below, stale entries are pruned in
      // the same synchronous turn that publishes that list. This prevents a
      // retained live event from observing a cache-cleared intermediate state.
      // An in-place read asks only for rows without boards, also those the
      // server had none for, and rows that can have moved on.
      if (inPlace) {
        await _ensureTopGameSnapshotsForEvents(models);
        if (!mounted) return;
        final shown = ref.read(forYouTopGamesSnapshotCacheProvider);
        await _refreshVisibleTopGameSnapshots([
          for (final event in models)
            if (isLiveRefreshingForYouEvent(event) ||
                !(shown[event.id]?.hasGames ?? true))
              event,
        ]);
      } else {
        if (isInitial) _topGamesRequestedAt = clock.now();
        await _prefetchTopGameSnapshots(models, replace: false);
      }

      if (!mounted) return;

      // Update state
      if (isInitial) {
        await _ensureTopGameSnapshotsForEvents(_retainedLiveEvents(liveIds));
        if (!mounted) return;

        final hasGenuinelyNewEvent =
            _sessionEventOrder.isNotEmpty &&
            models.any((event) => !_sessionEventOrder.containsKey(event.id));
        if (hasGenuinelyNewEvent) {
          // Metadata-only refreshes keep the established session order, but a
          // genuinely new card must enter through the personalized sort. If
          // we merely appended it, a newly starred/favorite-player event
          // would be buried below every card that happened to load earlier.
          _sessionEventOrder.clear();
          _nextSessionEventOrder = 0;
        }
        var canonicalEvents = _sortPageOnceForSession(models);
        if (keepsTail) {
          final readIds = models.map((event) => event.id).toSet();
          // The feed's own order differs from the server's, so a row missing
          // from this read may just rank below it. Only finished ones go.
          canonicalEvents = <GroupEventCardModel>[
            ...canonicalEvents,
            for (final event in _sessionEvents)
              if (!readIds.contains(event.id) &&
                  event.tourEventCategory != TourEventCategory.completed)
                event,
          ];
        }
        canonicalEvents = _retainHydratedLiveEvents(canonicalEvents, liveIds);
        await _refreshLiveCohortForInitialPage(
          canonicalEvents,
          repo: repo,
          liveIds: liveIds,
          timeControlFilters: formatFilters,
          minElo: minElo,
          maxElo: maxElo,
          prefetchedLiveCohort: prefetchedLiveCohort,
        );
        if (!mounted) return;
        final presented = _present(canonicalEvents);
        _pruneTopGameSnapshotsToEvents(<GroupEventCardModel>[
          ...canonicalEvents,
          ..._liveCohortAdditions,
        ]);
        if (!inPlace ||
            state.error != null ||
            state.isLoading ||
            state.hasMore != dbHasMore ||
            !listEquals(state.events, presented)) {
          state = ForYouState(
            events: presented,
            isLoading: false,
            hasMore: dbHasMore,
          );
        }
        _lastRefreshAt = now ?? clock.now();
        _listGate.reset();
        _maybeFinalizePendingFavoritePlayerOrder();
        unawaited(hydrateEvents(liveIds));
      } else {
        final existingIds = _sessionEvents.map((event) => event.id).toSet();
        final newModels =
            models.where((event) => !existingIds.contains(event.id)).toList();
        final nextCanonical = <GroupEventCardModel>[
          ..._sessionEvents,
          ..._sortPageOnceForSession(newModels),
        ];
        if (_liveCohortAdditions.isNotEmpty && newModels.isNotEmpty) {
          final pagedIds = newModels.map((event) => event.id).toSet();
          _liveCohortAdditions = _liveCohortAdditions
              .where((event) => !pagedIds.contains(event.id))
              .toList(growable: false);
        }
        state = state.copyWith(
          events: _present(nextCanonical),
          hasMore: dbHasMore,
        );
        _maybeFinalizePendingFavoritePlayerOrder();
      }
    } catch (e, stack) {
      debugPrint('[ForYou] Error: $e');
      debugPrint('[ForYou] Stack: $stack');
      _logErrorToSentry(e, stack);
      if (!mounted) return;
      if (isInitial) _listGate.failed(now ?? clock.now());
      // A failed background read leaves a feed that has rows as it is.
      if (!inPlace || state.events.isEmpty || state.isLoading) {
        state = state.copyWith(isLoading: false, error: e.toString());
      }
    } finally {
      _isFetching = false;
      if (isInitial) _isInitialFetching = false;
    }
  }

  void _logErrorToSentry(dynamic error, StackTrace stackTrace) {
    if (!mounted) return;
    // Every caller already degrades to what it has (empty snapshots, the
    // cached page, the error state). A timeout or a dead connection on this
    // machine is not a fault to file: the 6s prefetch timeouts and "No
    // internet connection" were most For You reports (CHESSEVER-1WS/1Q5/
    // 22Y/1XM, 1PN/1XJ/23D/23G/24P).
    if (error is Object && isLocalNetworkFailure(error)) return;
    unawaited(ref.read(errorLoggerProvider).logError(error, stackTrace));
  }

  /// Loads events the paged feed has not fetched yet and refreshes live status
  /// without changing the normal personalized source order.
  ///
  /// For You pages 20 events at a time ordered by rating, so an event the user
  /// needs to see — a Titled Tuesday that starts while the tab is open — can
  /// sit far below the loaded window, or not be in the ranking yet. Hydration
  /// pulls that row in and re-derives its live category; where it *sits* is
  /// decided by the ranking query, not here. When Live first is on,
  /// [refreshLiveFirstOrder] turns a newly live id into a fresh cohort query
  /// so the promotion is something the server ranked.
  Future<void> hydrateEvents(Iterable<String> eventIds) async {
    final requested =
        eventIds.map((id) => id.trim()).where((id) => id.isNotEmpty).toSet();

    final liveIds = <String>{
      ...await _getLiveIdsSnapshot(),
      ...requested,
    }.toList(growable: false);

    final loadedIds = _sessionEvents.map((event) => event.id).toSet();
    final missing = requested
        .difference(loadedIds)
        .difference(_hydratingEventIds);

    var additions = const <GroupEventCardModel>[];
    if (missing.isNotEmpty) {
      _hydratingEventIds.addAll(missing);
      try {
        final broadcasts = await ref
            .read(groupBroadcastRepositoryProvider)
            .getGroupBroadcastsByIdsOrNames(missing.toList(growable: false))
            .timeout(kLiveReadTimeout);
        if (!mounted) return;
        _failedHydrationIds.removeAll(missing);
        if (_failedHydrationIds.isEmpty) _hydrationGate.reset();
        if (broadcasts.isNotEmpty) {
          additions = broadcasts
              .map(
                (broadcast) =>
                    GroupEventCardModel.fromGroupBroadcast(broadcast, liveIds),
              )
              .toList(growable: false);
          await _prefetchTopGameSnapshots(additions, replace: false);
          if (!mounted) return;
        }
      } catch (e, stack) {
        debugPrint('[ForYou] Event hydration failed: $e');
        _logErrorToSentry(e, stack);
        // Nothing else asks for these events until the live ids change.
        _failedHydrationIds.addAll(missing);
        _hydrationGate.failed(clock.now());
      } finally {
        _hydratingEventIds.removeAll(missing);
      }
    }

    if (!mounted) return;
    await _ensureTopGameSnapshotsForEvents([
      for (final event in state.events)
        if (requested.contains(event.id)) event,
    ]);
    if (!mounted) return;

    final next = mergeLiveEventsPreservingSourceOrder(
      current: _sessionEvents,
      additions: additions,
      liveIds: liveIds,
    );
    if (liveEventFeedUnchanged(_sessionEvents, next)) return;

    if (additions.isNotEmpty) {
      debugPrint('[ForYou] Hydrated ${additions.length} off-page event(s)');
      if (_liveCohortAdditions.isNotEmpty) {
        final canonicalIds = next.map((event) => event.id).toSet();
        _liveCohortAdditions = _liveCohortAdditions
            .where((event) => !canonicalIds.contains(event.id))
            .toList(growable: false);
      }
    }
    _replaceSessionEventOrder(next);
    state = state.copyWith(events: _present(next));
  }

  Future<List<GroupBroadcast>?> _fetchLiveCohortBroadcasts({
    required GroupBroadcastRepository repo,
    required List<String> timeControlFilters,
    int? minElo,
    int? maxElo,
  }) async {
    try {
      return await repo
          .getLiveFirstGroupBroadcasts(
            timeControlFilters:
                timeControlFilters.isNotEmpty ? timeControlFilters : null,
            minElo: minElo,
            maxElo: maxElo,
          )
          .timeout(kLiveReadTimeout);
    } catch (error, stackTrace) {
      debugPrint('[ForYou] Live-first ordering query failed: $error');
      if (shouldReportForYouLiveFirstQueryFailure(error)) {
        _logErrorToSentry(error, stackTrace);
      }
      return null;
    }
  }

  /// Queries the server live slice during an initial page load or refresh and
  /// stores the resulting cohort + off-page additions without mutating the
  /// canonical page order.
  Future<void> _refreshLiveCohortForInitialPage(
    List<GroupEventCardModel> canonicalEvents, {
    required GroupBroadcastRepository repo,
    required List<String> liveIds,
    required List<String> timeControlFilters,
    int? minElo,
    int? maxElo,
    Future<List<GroupBroadcast>?>? prefetchedLiveCohort,
  }) async {
    if (!_liveFirst) {
      _liveCohortIds = const <String>[];
      _liveCohortAdditions = const <GroupEventCardModel>[];
      return;
    }

    final ranked =
        await (prefetchedLiveCohort ??
            _fetchLiveCohortBroadcasts(
              repo: repo,
              timeControlFilters: timeControlFilters,
              minElo: minElo,
              maxElo: maxElo,
            ));
    if (!mounted || !_liveFirst || ranked == null) return;

    final cohortIds = <String>[
      for (final broadcast in ranked)
        if (broadcast.id.trim().isNotEmpty) broadcast.id.trim(),
    ];
    final mergedLiveIds = <String>{
      ...liveIds,
      ...cohortIds,
    }.toList(growable: false);
    final knownIds = canonicalEvents.map((event) => event.id).toSet();
    final additions = <GroupEventCardModel>[
      for (final broadcast in ranked)
        if (broadcast.id.isNotEmpty && !knownIds.contains(broadcast.id))
          GroupEventCardModel.fromGroupBroadcast(broadcast, mergedLiveIds),
    ];
    if (additions.isNotEmpty) {
      await _ensureTopGameSnapshotsForEvents(additions);
      if (!mounted || !_liveFirst) return;
    }

    _liveCohortIds = cohortIds;
    _liveCohortAdditions = additions;
  }

  /// Reconciles the server live cohort in the background after toggling Live
  /// first on or receiving a newly live event signal, without re-fetching the
  /// canonical page or already-cached board snapshots.
  Future<void> _reconcileLiveFirstCohort(int generation) async {
    if (!_liveFirst || !mounted) return;
    final repo = ref.read(groupBroadcastRepositoryProvider);
    final filters = _readAppliedFilterParams();

    final ranked = await _fetchLiveCohortBroadcasts(
      repo: repo,
      timeControlFilters: filters.formatFilters,
      minElo: filters.minElo,
      maxElo: filters.maxElo,
    );
    if (!mounted ||
        !_liveFirst ||
        generation != _liveFirstCohortGeneration ||
        ranked == null) {
      return;
    }

    final cohortIds = <String>[
      for (final broadcast in ranked)
        if (broadcast.id.trim().isNotEmpty) broadcast.id.trim(),
    ];
    final mergedLiveIds = <String>{
      ...(ref.read(liveGroupBroadcastIdsProvider).valueOrNull ??
          const <String>[]),
      ...cohortIds,
    }.toList(growable: false);
    final knownIds = _sessionEvents.map((event) => event.id).toSet();
    final additions = <GroupEventCardModel>[
      for (final broadcast in ranked)
        if (broadcast.id.isNotEmpty && !knownIds.contains(broadcast.id))
          GroupEventCardModel.fromGroupBroadcast(broadcast, mergedLiveIds),
    ];
    if (additions.isNotEmpty) {
      await _ensureTopGameSnapshotsForEvents(additions);
      if (!mounted || !_liveFirst || generation != _liveFirstCohortGeneration) {
        return;
      }
    }

    _liveCohortIds = cohortIds;
    _liveCohortAdditions = additions;
    if (_sessionEvents.isEmpty && additions.isEmpty) return;

    final next = _present(_sessionEvents);
    if (!liveEventFeedUnchanged(state.events, next)) {
      state = state.copyWith(events: next);
    }
  }

  List<GroupEventCardModel> _retainHydratedLiveEvents(
    List<GroupEventCardModel> pageEvents,
    List<String> liveIds,
  ) {
    final retained = _retainedLiveEvents(liveIds);
    if (retained.isEmpty) return pageEvents;

    final next = mergeLiveEventsPreservingSourceOrder(
      current: pageEvents,
      additions: retained,
      liveIds: <String>{...liveIds, for (final event in retained) event.id},
    );
    _replaceSessionEventOrder(next);
    return next;
  }

  List<GroupEventCardModel> _retainedLiveEvents(List<String> liveIds) {
    return <GroupEventCardModel>[
      for (final event in _sessionEvents)
        if (event.tourEventCategory == TourEventCategory.live ||
            liveIds.contains(event.id))
          event,
    ];
  }

  Future<void> _ensureTopGameSnapshotsForEvents(
    Iterable<GroupEventCardModel> events,
  ) async {
    final cache = ref.read(forYouTopGamesSnapshotCacheProvider);
    final missing = <GroupEventCardModel>[
      for (final event in events)
        if (event.id.isNotEmpty &&
            !_inFlightTopGameEventIds.contains(event.id) &&
            // A row whose read failed waits for its own, growing pause.
            !_unresolvedTopGameEventIds.contains(event.id) &&
            !cache.containsKey(event.id))
          event,
    ];
    if (missing.isEmpty) return;
    await _prefetchTopGameSnapshots(missing, replace: false);
  }

  void _pruneTopGameSnapshotsToEvents(Iterable<GroupEventCardModel> events) {
    final visibleIds = <String>{
      for (final event in events)
        if (event.id.isNotEmpty) event.id,
    };
    final notifier = ref.read(forYouTopGamesSnapshotCacheProvider.notifier);
    final current = notifier.state;
    if (current.keys.every(visibleIds.contains)) return;
    notifier.state = <String, ForYouEventGamesSnapshot>{
      for (final entry in current.entries)
        if (visibleIds.contains(entry.key)) entry.key: entry.value,
    };
  }

  Future<List<String>> _getLiveIdsSnapshot() async {
    final cached = ref.read(liveGroupBroadcastIdsProvider).valueOrNull;
    if (cached != null) return cached;

    try {
      return await ref.read(liveGroupBroadcastIdsProvider.future);
    } catch (e, stack) {
      debugPrint(
        '[ForYou] liveGroupBroadcastIdsProvider failed, falling back to empty list: $e',
      );
      debugPrint('[ForYou] Live IDs stack: $stack');
      _logErrorToSentry(e, stack);
      return const <String>[];
    }
  }

  Future<void> _prefetchTopGameSnapshots(
    List<GroupEventCardModel> models, {
    required bool replace,
  }) async {
    final snapshotsNotifier = ref.read(
      forYouTopGamesSnapshotCacheProvider.notifier,
    );

    if (models.isEmpty) {
      if (replace) {
        snapshotsNotifier.state = const <String, ForYouEventGamesSnapshot>{};
      }
      return;
    }

    final eventIds = models
        .map((model) => model.id)
        .where((eventId) => eventId.isNotEmpty)
        .toSet()
        .toList(growable: false);

    if (eventIds.isEmpty) {
      if (replace) {
        snapshotsNotifier.state = const <String, ForYouEventGamesSnapshot>{};
      }
      return;
    }

    _inFlightTopGameEventIds.addAll(eventIds);
    // Kick off both reads together, then await them independently so a games
    // failure never discards a successful favorite-player result (or writes
    // zero hearts over good ones).
    final favoriteMatchesFuture = _loadFavoritePlayerMatches(
      gameRepository: ref.read(gameRepositoryProvider),
      eventIds: eventIds,
      allowOrderHydrationFinalize: replace && _sessionEventOrder.isEmpty,
    );
    final parts = _topGameParts(models);
    final firstRows = _prefetchTopGamePart(parts.first, replace: replace);
    // The first rows are enough to show the list; the others fill in.
    unawaited(() async {
      await firstRows;
      for (final part in parts.skip(1)) {
        await _prefetchTopGamePart(part, replace: false);
      }
    }());
    await firstRows.timeout(_kForYouListWait, onTimeout: () {});

    final favoriteMatches = await favoriteMatchesFuture;
    if (mounted && favoriteMatches.authoritative) {
      _cacheFavoritePlayerMatches(
        eventIds: eventIds,
        matchesByEventId: favoriteMatches.matches,
      );
    }
  }

  Future<void> _prefetchTopGamePart(
    List<GroupEventCardModel> models, {
    required bool replace,
  }) async {
    final eventIds = [for (final model in models) model.id];
    try {
      final gamesByEvent = await _askForTopGames(eventIds);
      if (!mounted) return;
      _writeTopGameSnapshots(
        models: models,
        gamesByEvent: gamesByEvent,
        replace: replace,
      );
      _markTopGameSnapshotsResolved(eventIds);
    } catch (e, stack) {
      if (!mounted) return;
      debugPrint('[ForYou] Top-game RPC failed: $e');
      debugPrint('[ForYou] Top-game stack: $stack');
      _logErrorToSentry(e, stack);
      // Write nothing: a read that failed does not say an event has no games,
      // and a row without games hides or shrinks. Boards already shown stay,
      // the other rows stay loading until their next try. The same goes for
      // the favorite-player counts: overwriting them made every badge vanish.
      _markTopGameSnapshotsUnresolved(eventIds);
    } finally {
      _inFlightTopGameEventIds.removeAll(eventIds);
    }
  }

  /// What to ask for [models]: parts of [kForYouTopGamesPart], the upper rows
  /// first.
  List<List<GroupEventCardModel>> _topGameParts(
    List<GroupEventCardModel> models,
  ) {
    final byId = <String, GroupEventCardModel>{
      for (final model in models)
        if (model.id.isNotEmpty) model.id: model,
    };
    return byId.values.slices(kForYouTopGamesPart).toList(growable: false);
  }

  /// One question for the boards of a part, after all questions before it.
  Future<Map<String, List<Games>>> _askForTopGames(
    List<String> eventIds,
  ) async {
    final before = _lastTopGamesPart;
    final done = Completer<void>();
    _lastTopGamesPart = done.future;
    try {
      await before;
      if (!mounted) return const <String, List<Games>>{};
      return await ref
          .read(gameRepositoryProvider)
          .getForYouTopGamesByEventIds(
            eventIds: eventIds,
            boardsPerEvent: ref.read(forYouGamesPerEventLimitProvider),
          )
          .timeout(kForYouTopGamesReadLimit);
    } finally {
      done.complete();
    }
  }

  void _markTopGameSnapshotsResolved(Iterable<String> eventIds) {
    _unresolvedTopGameEventIds.removeAll(eventIds);
    if (_unresolvedTopGameEventIds.isEmpty) {
      _unresolvedTopGameRetryTimer?.cancel();
      _unresolvedTopGameRetryTimer = null;
      _unresolvedTopGameRetryAttempt = 0;
    }
  }

  /// Marks events whose fetch could not answer. Only events still showing no
  /// games need another try: merging keeps a good preview over an empty one.
  void _markTopGameSnapshotsUnresolved(Iterable<String> eventIds) {
    if (!mounted) return;
    final cache = ref.read(forYouTopGamesSnapshotCacheProvider);
    for (final eventId in eventIds) {
      if (cache[eventId]?.hasGames ?? false) continue;
      _unresolvedTopGameEventIds.add(eventId);
    }
    _scheduleUnresolvedTopGameRetry();
  }

  void _scheduleUnresolvedTopGameRetry() {
    if (!mounted ||
        _unresolvedTopGameEventIds.isEmpty ||
        (_unresolvedTopGameRetryTimer?.isActive ?? false)) {
      return;
    }
    final delay = forYouTopGameRetryDelay(_unresolvedTopGameRetryAttempt);
    _unresolvedTopGameRetryAttempt++;
    _unresolvedTopGameRetryTimer = Timer(delay, () {
      _unresolvedTopGameRetryTimer = null;
      unawaited(_retryUnresolvedTopGameSnapshots());
    });
  }

  Future<void> _retryUnresolvedTopGameSnapshots() async {
    if (!mounted) return;
    if (!ref.read(liveGameStreamingLifecycleProvider)) {
      // Nobody is looking: wait on without asking.
      _scheduleUnresolvedTopGameRetry();
      return;
    }
    final onScreen = <String, GroupEventCardModel>{
      for (final event in [..._sessionEvents, ...state.events])
        if (_unresolvedTopGameEventIds.contains(event.id)) event.id: event,
    };
    // Events that left the feed no longer need a preview.
    _unresolvedTopGameEventIds.retainAll(onScreen.keys);
    if (onScreen.isEmpty) {
      _markTopGameSnapshotsResolved(const <String>[]);
      return;
    }
    // One still on its way needs no second question; its own end says more.
    onScreen.keys
        .where(_inFlightTopGameEventIds.contains)
        .toList()
        .forEach(onScreen.remove);
    await _prefetchTopGameSnapshots(
      onScreen.values.toList(growable: false),
      replace: false,
    );
  }

  @override
  void dispose() {
    _unresolvedTopGameRetryTimer?.cancel();
    _queuedTopGamesTimer?.cancel();
    super.dispose();
  }

  void _refreshTopGameSnapshotsForLiveSignal() {
    if (!ref.read(shouldStreamProvider)) return;

    final visibleEvents = state.events
        .where(isLiveRefreshingForYouEvent)
        .toList(growable: false);
    if (visibleEvents.isEmpty) return;
    unawaited(_requestTopGames(visibleEvents.map((event) => event.id)));
  }

  /// Reads the rows of [eventIds] now, or together with whatever else asks
  /// before [kForYouTopGamesGap] since the last such read is over.
  Future<void> _requestTopGames(Iterable<String> eventIds) async {
    _queuedTopGameEventIds.addAll(eventIds);
    if (!_onScreen || (_queuedTopGamesTimer?.isActive ?? false)) return;
    final wait = _topGamesWait(clock.now());
    if (wait > Duration.zero ||
        _isFetching ||
        _isRefreshingVisibleTopGameSnapshots) {
      _queuedTopGamesTimer = Timer(
        wait > Duration.zero ? wait : const Duration(seconds: 1),
        () {
          _queuedTopGamesTimer = null;
          if (mounted) unawaited(_requestTopGames(const <String>[]));
        },
      );
      return;
    }
    final models = <GroupEventCardModel>[
      for (final event in state.events)
        if (_queuedTopGameEventIds.contains(event.id)) event,
    ];
    _queuedTopGameEventIds.clear();
    if (models.isEmpty) return;
    await _refreshVisibleTopGameSnapshots(models);
  }

  /// What is left of [kForYouTopGamesGap] at [now].
  Duration _topGamesWait(DateTime now) {
    final last = _topGamesRequestedAt;
    if (last == null) return Duration.zero;
    // Also a moment after [now]; further off, the computer's clock was set.
    final since = now.difference(last);
    return since.abs() >= kForYouTopGamesGap
        ? Duration.zero
        : kForYouTopGamesGap - since.abs();
  }

  /// The events whose part the server did not answer.
  Future<Set<String>> _refreshVisibleTopGameSnapshots(
    List<GroupEventCardModel> visibleEvents,
  ) async {
    final parts = _topGameParts([
      for (final event in visibleEvents)
        if (!_unresolvedTopGameEventIds.contains(event.id) &&
            !_inFlightTopGameEventIds.contains(event.id))
          event,
    ]);
    if (_isRefreshingVisibleTopGameSnapshots) {
      return {for (final event in visibleEvents) event.id};
    }
    if (parts.isEmpty) return const <String>{};

    _isRefreshingVisibleTopGameSnapshots = true;
    final failed = <String>{};
    try {
      for (final models in parts) {
        final eventIds = [for (final model in models) model.id];
        _topGamesRequestedAt = clock.now();
        try {
          final gamesByEvent = await _askForTopGames(eventIds);
          if (!mounted) return failed;
          _writeTopGameSnapshots(
            models: models,
            gamesByEvent: gamesByEvent,
            replace: false,
          );
          _markTopGameSnapshotsResolved(eventIds);
        } catch (e, stack) {
          if (!mounted) return failed;
          failed.addAll(eventIds);
          _markTopGameSnapshotsUnresolved(eventIds);
          if (!shouldReportForYouLiveTopGameRefreshFailure(e)) continue;
          debugPrint('[ForYou] Live top-game refresh failed: $e');
          debugPrint('[ForYou] Live top-game stack: $stack');
          _logErrorToSentry(e, stack);
        }
      }
      if (failed.length < parts.fold(0, (sum, part) => sum + part.length)) {
        bumpForYouEventsRefreshSignal(ref);
      }
      return failed;
    } finally {
      _isRefreshingVisibleTopGameSnapshots = false;
    }
  }

  /// Fetches again the rows whose boards in play changed under them.
  ///
  /// `get_for_you_top_games` picks one round per event, and nothing else
  /// says when another match of the same event starts: in a match-play stage
  /// or an arena the event and its round were already live, so neither live
  /// id set changes, and the realtime channel only covers the boards the row
  /// shows. Run by [forYouLiveBoardCheckProvider] while the feed is on
  /// screen and the app visible; one light read of ids for every live event
  /// in the feed, and a top-games fetch only for the events
  /// [forYouEventsNeedingLiveRepick] names.
  Future<void> checkLiveBoards({DateTime? now}) async {
    final at = now ?? clock.now();
    if (!mounted ||
        !_boardGate.isOpen(at) ||
        _isCheckingLiveBoards ||
        _isFetching ||
        _isRefreshingVisibleTopGameSnapshots ||
        !ref.read(shouldStreamProvider)) {
      return;
    }
    final events = state.events
        .where((event) => event.id.isNotEmpty)
        .where(isLiveRefreshingForYouEvent)
        .take(_kForYouLiveBoardCheckEventLimit)
        .toList(growable: false);
    if (events.isEmpty) return;

    _isCheckingLiveBoards = true;
    try {
      final unknown = <String>[
        for (final event in events)
          if (!_tourIdsByEvent.containsKey(event.id)) event.id,
      ];
      if (unknown.isNotEmpty) {
        final fetched = await ref
            .read(groupBroadcastRepositoryProvider)
            .getTourIdsByGroupBroadcastIds(unknown)
            .timeout(const Duration(seconds: 6));
        if (!mounted) return;
        for (final eventId in unknown) {
          _tourIdsByEvent[eventId] = fetched[eventId] ?? const <String>[];
        }
      }

      final eventByTour = <String, String>{
        for (final event in events)
          for (final tourId in _tourIdsByEvent[event.id] ?? const <String>[])
            tourId: event.id,
      };
      if (eventByTour.isEmpty) return;

      final boards = await ref
          .read(gameRepositoryProvider)
          .getForYouLiveBoardRefs(
            tourIds: eventByTour.keys.toList(growable: false),
            activeSince: at.subtract(_kForYouLiveBoardWindow),
          )
          .timeout(const Duration(seconds: 6));
      if (!mounted) return;

      final liveByEvent = <String, Set<String>>{
        for (final event in events) event.id: <String>{},
      };
      for (final board in boards) {
        final eventId = eventByTour[board.tourId];
        if (eventId != null) liveByEvent[eventId]!.add(board.gameId);
      }
      final needed = forYouEventsNeedingLiveRepick(
        liveBoards: [
          for (final entry in liveByEvent.entries)
            (eventId: entry.key, liveGameIds: entry.value),
        ],
        snapshots: ref.read(forYouTopGamesSnapshotCacheProvider),
        lastRequested: _liveRepickRequested,
        maxGames: ref.read(forYouGamesPerEventLimitProvider),
      )..removeAll(_unresolvedTopGameEventIds);
      if (needed.isEmpty) {
        _boardGate.reset();
        return;
      }
      if (_topGamesWait(at) > Duration.zero) {
        // A row that still shows a board in play waits its turn. One that
        // shows none while the event plays on is what the reader came for.
        final shown = ref.read(forYouTopGamesSnapshotCacheProvider);
        needed.removeWhere((eventId) {
          final live = liveByEvent[eventId]!;
          return live.isEmpty ||
              shown[eventId]!.visibleGames.any(
                (game) => live.contains(game.gameId),
              );
        });
      }
      // Waiting is no answer: the pause after a failure goes on growing.
      if (needed.isEmpty) return;

      for (final eventId in needed) {
        _liveRepickRequested[eventId] = forYouLiveBoardsSignature(
          liveByEvent[eventId]!,
        );
      }
      debugPrint('[ForYou] Boards in play changed for $needed; fetching rows');
      final failed = await _refreshVisibleTopGameSnapshots([
        for (final event in events)
          if (needed.contains(event.id)) event,
      ]);
      if (failed.isEmpty) {
        _boardGate.reset();
      } else {
        // The rows still show the old boards, so the same boards in play must
        // be asked for again: otherwise a finished round stayed on screen
        // until the next start or finish.
        failed.forEach(_liveRepickRequested.remove);
        _boardGate.failed(at);
      }
    } catch (e, stack) {
      _boardGate.failed(at);
      if (e is TimeoutException || isLocalNetworkFailure(e)) {
        return;
      }
      debugPrint('[ForYou] Live board check failed: $e');
      _logErrorToSentry(e, stack);
    } finally {
      _isCheckingLiveBoards = false;
    }
  }

  Future<void> refreshTopGamesForEvent(
    String eventId, {
    String? finishedGameId,
    String? finishedStatus,
  }) async {
    if (eventId.isEmpty) return;

    final normalizedFinishedStatus = finishedStatus?.trim();
    if (finishedGameId != null &&
        finishedGameId.isNotEmpty &&
        normalizedFinishedStatus != null &&
        normalizedFinishedStatus.isNotEmpty) {
      final refreshKey = '$eventId:$finishedGameId:$normalizedFinishedStatus';
      if (!_handledFinishedTopGameRefreshes.add(refreshKey)) return;
    }

    await _requestTopGames([eventId]);
  }

  void _writeTopGameSnapshots({
    required List<GroupEventCardModel> models,
    required Map<String, List<Games>> gamesByEvent,
    required bool replace,
  }) {
    final snapshots = <String, ForYouEventGamesSnapshot>{};
    for (final model in models) {
      snapshots[model.id] = buildForYouTopGamesSnapshot(
        eventId: model.id,
        games: gamesByEvent[model.id] ?? const <Games>[],
        maxGames: ref.read(forYouGamesPerEventLimitProvider),
      );
    }

    final notifier = ref.read(forYouTopGamesSnapshotCacheProvider.notifier);
    final merged = mergeForYouTopGameSnapshots(
      current: notifier.state,
      incoming: snapshots,
      replace: replace,
    );
    if (!identical(merged, notifier.state)) notifier.state = merged;
  }

  List<GroupEventCardModel> _sortLikeCurrentTab(
    List<GroupEventCardModel> models,
  ) {
    return ref
        .read(tournamentSortingServiceProvider)
        .sortAllTours(
          models,
          eventFavoritePlayersMap: ref.read(eventFavoritePlayersCacheProvider),
        );
  }

  List<String> _effectiveLiveCohortIds(
    List<GroupEventCardModel> canonicalEvents,
  ) {
    final ids = <String>{
      for (final id in _liveCohortIds)
        if (id.trim().isNotEmpty) id.trim(),
      for (final id
          in ref.read(liveGroupBroadcastIdsProvider).valueOrNull ??
              const <String>[])
        if (id.trim().isNotEmpty) id.trim(),
      for (final event in canonicalEvents)
        if (event.tourEventCategory == TourEventCategory.live &&
            event.id.trim().isNotEmpty)
          event.id.trim(),
      ...liveEventIdsFromForYouSnapshots(
        ref.read(forYouTopGamesSnapshotCacheProvider),
      ),
    };
    return ids.toList(growable: false);
  }

  List<GroupEventCardModel> _sortPageOnceForSession(
    List<GroupEventCardModel> models,
  ) {
    if (models.isEmpty) return models;

    final knownEvents = <GroupEventCardModel>[];
    final newEvents = <GroupEventCardModel>[];
    for (final model in models) {
      if (_sessionEventOrder.containsKey(model.id)) {
        knownEvents.add(model);
      } else {
        newEvents.add(model);
      }
    }

    knownEvents.sort(
      (a, b) => _sessionEventOrder[a.id]!.compareTo(_sessionEventOrder[b.id]!),
    );

    final sortedNewEvents = _sortLikeCurrentTab(newEvents);
    for (final event in sortedNewEvents) {
      _sessionEventOrder[event.id] = _nextSessionEventOrder++;
    }

    return [...knownEvents, ...sortedNewEvents];
  }

  /// Projects Live-first ordering and pins onto the displayed feed while
  /// keeping `_sessionEvents` in its canonical order for instant toggles,
  /// refreshes, pagination, and unpinning.
  List<GroupEventCardModel> _present(List<GroupEventCardModel> events) {
    _sessionEvents = events;
    final favorites = ref.read(favoriteEventsProvider).valueOrNull;
    final starred = {
      for (final event in favorites ?? const <FavoriteEvent>[]) event.eventId,
    };

    if (!_liveFirst) {
      if (!events.any((event) => event.pinnedAt != null)) return events;
      return prioritizePinnedTours(events, starred);
    }

    final effectiveCohortIds = _effectiveLiveCohortIds(events);
    final merged =
        _liveCohortAdditions.isEmpty && effectiveCohortIds.isEmpty
            ? events
            : mergeLiveEventsPreservingSourceOrder(
              current: events,
              additions: _liveCohortAdditions,
              liveIds: effectiveCohortIds,
            );
    final ordered =
        effectiveCohortIds.isEmpty
            ? merged
            : orderEventsByLiveCohort(
              events: merged,
              cohortIds: effectiveCohortIds,
            );

    if (!ordered.any((event) => event.pinnedAt != null)) return ordered;

    final liveIds = effectiveCohortIds.toSet();
    final live = <GroupEventCardModel>[];
    final rest = <GroupEventCardModel>[];
    for (final event in ordered) {
      (liveIds.contains(event.id) ? live : rest).add(event);
    }
    return [
      ...prioritizePinnedTours(live, starred),
      ...prioritizePinnedTours(rest, starred),
    ];
  }

  void _resortVisibleEventsForFavoriteChange() {
    if (!mounted || _sessionEvents.isEmpty) return;

    final sorted = _sortLikeCurrentTab(_sessionEvents);
    if (!listEquals(sorted, _sessionEvents)) _replaceSessionEventOrder(sorted);
    final next = _present(sorted);
    if (!listEquals(next, state.events)) {
      state = state.copyWith(events: next);
    }
  }

  void _replaceSessionEventOrder(List<GroupEventCardModel> events) {
    _sessionEventOrder
      ..clear()
      ..addEntries(
        events.indexed.map((entry) => MapEntry(entry.$2.id, entry.$1)),
      );
    _nextSessionEventOrder = events.length;
  }

  Future<void> _refreshVisibleFavoritePlayerCounts({
    bool finalizeOrderAfterRefresh = false,
  }) async {
    final eventIds = state.events
        .map((event) => event.id)
        .where((eventId) => eventId.isNotEmpty)
        .toSet()
        .toList(growable: false);
    if (eventIds.isEmpty) return;

    final matches = await _loadFavoritePlayerMatches(
      gameRepository: ref.read(gameRepositoryProvider),
      eventIds: eventIds,
    );
    if (!mounted) return;

    // A transient favorites load (resume, auth refresh, timeout) must not
    // publish zero hearts. Only an authoritative answer may replace the cache.
    if (!matches.authoritative) return;

    _cacheFavoritePlayerMatches(
      eventIds: eventIds,
      matchesByEventId: matches.matches,
    );

    if (finalizeOrderAfterRefresh) {
      _finalizeSessionOrderAfterFavoriteHydration();
    }
  }

  Future<({Map<String, List<int>> matches, bool authoritative})>
  _loadFavoritePlayerMatches({
    required GameRepository gameRepository,
    required List<String> eventIds,
    bool allowOrderHydrationFinalize = false,
  }) async {
    try {
      final snapshot = await _favoriteFideIdsSnapshot(
        allowOrderHydrationFinalize: allowOrderHydrationFinalize,
      );
      if (!snapshot.authoritative) {
        return (matches: <String, List<int>>{}, authoritative: false);
      }
      if (snapshot.fideIds.isEmpty) {
        return (matches: <String, List<int>>{}, authoritative: true);
      }

      final matches = await gameRepository
          .getForYouFavoritePlayerFideIdsByEventIds(
            eventIds: eventIds,
            favoriteFideIds: snapshot.fideIds,
          )
          .timeout(kLiveReadTimeout);
      return (matches: matches, authoritative: true);
    } catch (e, stack) {
      debugPrint('[ForYou] Favorite player count prefetch failed: $e');
      debugPrint('[ForYou] Favorite player count stack: $stack');
      _logErrorToSentry(e, stack);
      return (matches: <String, List<int>>{}, authoritative: false);
    }
  }

  Future<({List<int> fideIds, bool authoritative})> _favoriteFideIdsSnapshot({
    bool allowOrderHydrationFinalize = false,
  }) async {
    final favoritePlayersState = ref.read(favoritePlayersProviderNew);
    final loadedFavorites = favoritePlayersState.valueOrNull;
    if (loadedFavorites != null) {
      return (
        fideIds: _favoriteFideIdsFrom(loadedFavorites),
        authoritative: true,
      );
    }

    try {
      final favorites = await ref
          .read(favoritePlayersProviderNew.future)
          .timeout(const Duration(milliseconds: 1500));
      return (fideIds: _favoriteFideIdsFrom(favorites), authoritative: true);
    } on TimeoutException {
      if (allowOrderHydrationFinalize) {
        _pendingFavoritePlayerOrderHydration = true;
      }
      return (fideIds: const <int>[], authoritative: false);
    } catch (_) {
      // A failed favorites read is not proof the user has no favorites.
      return (fideIds: const <int>[], authoritative: false);
    }
  }

  void _cacheFavoritePlayerMatches({
    required List<String> eventIds,
    required Map<String, List<int>> matchesByEventId,
  }) {
    final cacheEntries = <String, EventFavoritePlayers>{};
    for (final eventId in eventIds) {
      final fideIds = matchesByEventId[eventId] ?? const <int>[];
      cacheEntries[eventId] = EventFavoritePlayers(
        count: fideIds.length,
        fideIds: List<int>.unmodifiable(fideIds),
      );
    }

    ref
        .read(eventFavoritePlayersCacheProvider.notifier)
        .updateCacheBatch(cacheEntries);
  }

  void _finalizeSessionOrderAfterFavoriteHydration() {
    if (!_pendingFavoritePlayerOrderHydration || state.events.isEmpty) return;

    final sortedEvents = _sortLikeCurrentTab(_sessionEvents);
    _replaceSessionEventOrder(sortedEvents);
    _pendingFavoritePlayerOrderHydration = false;

    if (mounted) {
      state = state.copyWith(events: _present(sortedEvents));
    }
  }

  void _maybeFinalizePendingFavoritePlayerOrder() {
    if (!_pendingFavoritePlayerOrderHydration || state.events.isEmpty) return;

    final favoriteFideIds = _favoriteFideIdsFrom(
      ref.read(favoritePlayersProviderNew).valueOrNull ??
          const <FavoritePlayer>[],
    );
    if (favoriteFideIds.isEmpty) return;

    unawaited(
      _refreshVisibleFavoritePlayerCounts(finalizeOrderAfterRefresh: true),
    );
  }
}

@visibleForTesting
bool isLiveRefreshingForYouEvent(GroupEventCardModel event) {
  return event.tourEventCategory == TourEventCategory.live ||
      event.tourEventCategory == TourEventCategory.ongoing;
}

/// Wait before fetching again the previews of events whose fetch could not
/// answer: quick at first, then every two minutes while any remain.
@visibleForTesting
Duration forYouTopGameRetryDelay(int attempt) {
  const steps = <Duration>[
    Duration(seconds: 3),
    Duration(seconds: 10),
    Duration(seconds: 30),
    Duration(seconds: 60),
  ];
  if (attempt < 0) return steps.first;
  return attempt < steps.length ? steps[attempt] : const Duration(minutes: 2);
}

@visibleForTesting
bool shouldReportForYouLiveTopGameRefreshFailure(Object error) {
  return error is! TimeoutException;
}

@visibleForTesting
bool shouldReportForYouLiveFirstQueryFailure(Object error) {
  return !isLocalNetworkFailure(error);
}

List<int> _favoriteFideIdsFrom(Iterable<FavoritePlayer> favorites) {
  final fideIds = <int>{};
  for (final favorite in favorites) {
    final fideId = int.tryParse(favorite.fideId ?? '');
    if (fideId != null && fideId > 0) {
      fideIds.add(fideId);
    }
  }
  return fideIds.toList(growable: false);
}

final forYouEventsProvider =
    StateNotifierProvider.autoDispose<ForYouNotifier, ForYouState>((ref) {
      ref.keepAlive();
      return ForYouNotifier(ref);
    });

/// Keeps the feed on screen current: runs [ForYouNotifier.keepListCurrent] and
/// [ForYouNotifier.checkLiveBoards] every [kForYouLiveBoardCheckInterval]
/// while something watches it and the app is visible, and once at once when
/// either starts.
///
/// The feed watches it only while it is the active tab and streaming, so a
/// hidden tab, a minimised window or a background browser tab never polls.
final forYouLiveBoardCheckProvider = Provider.autoDispose<void>((ref) {
  if (!ref.watch(liveGameStreamingLifecycleProvider)) return;
  if (!ref.watch(shouldStreamProvider)) return;
  ForYouNotifier? feed;
  void check() {
    // Read each time: applying a filter replaces the notifier.
    final notifier = ref.read(forYouEventsProvider.notifier);
    feed = notifier;
    if (!notifier.mounted) return;
    // The list first: its read covers the boards that waited.
    unawaited(notifier.keepListCurrent());
    unawaited(notifier.checkLiveBoards());
    notifier.onScreen = true;
  }

  final first = Timer(Duration.zero, check);
  final timer = Timer.periodic(kForYouLiveBoardCheckInterval, (_) => check());
  ref.onDispose(() {
    first.cancel();
    timer.cancel();
    feed?.onScreen = false;
  });
});

abstract class ForYouPinStorage {
  Future<List<String>> getPinnedGameIds(String tourId);

  Future<void> addPinnedGameId(String tourId, String gameId);

  Future<void> removePinnedGameId(String tourId, String gameId);

  Future<List<String>> getUnpinnedGameIds(String tourId);

  Future<void> addUnpinnedGameId(String tourId, String gameId);

  Future<void> removeUnpinnedGameId(String tourId, String gameId);
}

class _RiverpodForYouPinStorage implements ForYouPinStorage {
  const _RiverpodForYouPinStorage(this._ref);

  final Ref _ref;

  @override
  Future<List<String>> getPinnedGameIds(String tourId) {
    return _ref.read(pinGameLocalStorage).getPinnedGameIds(tourId);
  }

  @override
  Future<void> addPinnedGameId(String tourId, String gameId) {
    return _ref.read(pinGameLocalStorage).addPinnedGameId(tourId, gameId);
  }

  @override
  Future<void> removePinnedGameId(String tourId, String gameId) {
    return _ref.read(pinGameLocalStorage).removePinnedGameId(tourId, gameId);
  }

  @override
  Future<List<String>> getUnpinnedGameIds(String tourId) {
    return _ref.read(pinGameLocalStorage).getUnpinnedGameIds(tourId);
  }

  @override
  Future<void> addUnpinnedGameId(String tourId, String gameId) {
    return _ref.read(pinGameLocalStorage).addUnpinnedGameId(tourId, gameId);
  }

  @override
  Future<void> removeUnpinnedGameId(String tourId, String gameId) {
    return _ref.read(pinGameLocalStorage).removeUnpinnedGameId(tourId, gameId);
  }
}

final forYouPinStorageProvider = Provider<ForYouPinStorage>((ref) {
  return _RiverpodForYouPinStorage(ref);
});

abstract class ForYouPinAction {
  Future<void> togglePin({
    required String eventId,
    required String gameId,
    required String tourId,
  });
}

final forYouPinActionProvider = Provider.autoDispose<ForYouPinAction>(
  (ref) => _ForYouPinActionController(ref),
);

class _ForYouPinActionController implements ForYouPinAction {
  const _ForYouPinActionController(this._ref);

  final Ref _ref;

  @override
  Future<void> togglePin({
    required String eventId,
    required String gameId,
    required String tourId,
  }) async {
    final storage = _ref.read(forYouPinStorageProvider);
    final snapshot =
        _ref.read(forYouEventSnapshotProvider(eventId)).valueOrNull;
    final mode = resolvePinToggleMode(
      isManualPinned:
          snapshot?.manualPinnedIds.contains(gameId) ??
          (await storage.getPinnedGameIds(tourId)).contains(gameId),
      isAutoPinned: snapshot?.autoPinnedIds.contains(gameId) ?? false,
      isOverridden:
          snapshot?.unpinnedOverrideIds.contains(gameId) ??
          (await storage.getUnpinnedGameIds(tourId)).contains(gameId),
    );

    switch (mode) {
      case PinToggleMode.unpinManualOnly:
        await storage.removePinnedGameId(tourId, gameId);
        break;
      case PinToggleMode.unpinWithOverride:
        await Future.wait([
          storage.removePinnedGameId(tourId, gameId),
          storage.addUnpinnedGameId(tourId, gameId),
        ]);
        break;
      case PinToggleMode.repin:
        await Future.wait([
          storage.removeUnpinnedGameId(tourId, gameId),
          storage.addPinnedGameId(tourId, gameId),
        ]);
        break;
    }

    final selectedBroadcast = _ref.read(selectedBroadcastModelProvider);
    final selectedTourId =
        _ref.read(tourDetailScreenProvider).valueOrNull?.aboutTourModel.id;

    if (selectedBroadcast?.id == eventId &&
        selectedTourId != null &&
        selectedTourId.isNotEmpty) {
      _ref.invalidate(gamesPinprovider(selectedTourId));
      _ref.invalidate(gamesTourScreenProvider);
    }

    bumpEventPinRefreshSignal(_ref, eventId);
  }
}

// ============================================================================
// LIVE GAME WATCHER - AUTO-REFRESH WHEN GAMES FINISH
// ============================================================================

/// Watches displayed live games while using only the bounded RPC snapshot as
/// the section's membership source.
///
/// The card widgets consume their own live row data, but this wrapper keeps the
/// section subscribed to the same rendered live rows and refreshes the snapshot
/// as soon as a displayed game finishes.
final forYouEventGamesWithAutoRefreshProvider = Provider.autoDispose.family<
  AsyncValue<ForYouEventGamesSnapshot>,
  String
>((ref, eventId) {
  final snapshotAsync = ref.watch(forYouEventSnapshotProvider(eventId));
  final maxGames = ref.watch(forYouGamesPerEventLimitProvider);

  return snapshotAsync.when(
    data: (snapshot) {
      final displayedGames = snapshot.visibleGames
          .take(maxGames)
          .toList(growable: false);

      if (displayedGames.isNotEmpty && ref.watch(shouldStreamProvider)) {
        final liveBatchKey = forYouEventLiveBatchKey(
          eventId: eventId,
          tourId: snapshot.tourId,
          games: displayedGames,
          maxGames: maxGames,
        );
        final representedIds = liveBatchKey.gameIds.toSet();
        final displayedStreamGames = displayedGames
            .where((game) => representedIds.contains(game.gameId))
            .toList(growable: false);
        if (displayedStreamGames.isEmpty) {
          return AsyncValue.data(snapshot);
        }
        final refreshOnFinishedGameIds =
            displayedStreamGames
                .where((game) => game.gameStatus == GameStatus.ongoing)
                .map((game) => game.gameId)
                .toSet();
        final updatesAsync = ref.watch(
          gameUpdatesBatchStreamProvider(liveBatchKey).select(
            (async) => async.whenData(
              (updates) => _ForYouLiveUpdatesProjection.fromUpdates(
                displayedStreamGames.map((game) => game.gameId),
                updates,
              ),
            ),
          ),
        );

        updatesAsync.whenData((projection) {
          if (projection.updates.isNotEmpty) {
            Future.microtask(() {
              try {
                final cacheNotifier = ref.read(
                  forYouTopGamesSnapshotCacheProvider.notifier,
                );
                final updatedCache =
                    mergeLiveUpdatesIntoForYouTopGameSnapshotCache(
                      cacheNotifier.state,
                      eventId,
                      projection.updates,
                    );
                if (!identical(updatedCache, cacheNotifier.state)) {
                  cacheNotifier.state = updatedCache;
                }
              } on StateError {
                // The section can be disposed while a stream event is queued.
              }
            });
          }

          for (final status in projection.statuses) {
            if (refreshOnFinishedGameIds.contains(status.gameId) &&
                status.status != null &&
                _isFinishedStatus(status.status!)) {
              Future.microtask(() {
                try {
                  ref
                      .read(forYouEventsProvider.notifier)
                      .refreshTopGamesForEvent(
                        eventId,
                        finishedGameId: status.gameId,
                        finishedStatus: status.status!,
                      );
                } on StateError {
                  // The section can be disposed while a stream event is queued.
                }
              });
            }
          }
        });
      }

      return AsyncValue.data(snapshot);
    },
    loading: () => const AsyncValue.loading(),
    error: (e, st) => AsyncValue.error(e, st),
  );
});

@immutable
class _ForYouLiveUpdatesProjection {
  const _ForYouLiveUpdatesProjection({
    required this.updates,
    required this.statuses,
  });

  factory _ForYouLiveUpdatesProjection.fromUpdates(
    Iterable<String> gameIds,
    Map<String, LiveGameUpdate> updates,
  ) {
    final relevantUpdates = <String, LiveGameUpdate>{};
    final statuses = <_LiveGameStatus>[];
    for (final gameId in gameIds) {
      final update = updates[gameId];
      if (update != null) {
        relevantUpdates[gameId] = update;
      }
      statuses.add(_LiveGameStatus(gameId, update?.status));
    }

    return _ForYouLiveUpdatesProjection(
      updates: Map<String, LiveGameUpdate>.unmodifiable(relevantUpdates),
      statuses: List<_LiveGameStatus>.unmodifiable(statuses),
    );
  }

  final Map<String, LiveGameUpdate> updates;
  final List<_LiveGameStatus> statuses;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! _ForYouLiveUpdatesProjection) return false;
    return mapEquals(updates, other.updates) &&
        listEquals(statuses, other.statuses);
  }

  @override
  int get hashCode {
    return Object.hash(
      Object.hashAll(
        updates.entries.map((entry) => Object.hash(entry.key, entry.value)),
      ),
      Object.hashAll(statuses),
    );
  }
}

@immutable
class _LiveGameStatus {
  const _LiveGameStatus(this.gameId, this.status);

  final String gameId;
  final String? status;

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        other is _LiveGameStatus &&
            other.gameId == gameId &&
            other.status == status;
  }

  @override
  int get hashCode => Object.hash(gameId, status);
}

/// Read-only snapshot alias for non-rendering code paths.
final forYouEventSnapshotProvider = Provider.autoDispose
    .family<AsyncValue<ForYouEventGamesSnapshot>, String>((ref, eventId) {
      final snapshot = ref.watch(
        forYouTopGamesSnapshotCacheProvider.select((cache) => cache[eventId]),
      );
      return snapshot == null
          ? const AsyncValue.loading()
          : AsyncValue.data(snapshot);
    });

bool _isFinishedStatus(String status) {
  return GameStatus.fromString(status).isFinished;
}

@visibleForTesting
bool shouldRefreshForYouSnapshotsForLiveRoundIds(
  List<String>? previousRoundIds,
  List<String> nextRoundIds,
) {
  if (previousRoundIds == null) {
    return nextRoundIds.isNotEmpty;
  }

  return !setEquals(previousRoundIds.toSet(), nextRoundIds.toSet());
}

@visibleForTesting
Map<String, ForYouEventGamesSnapshot> removeForYouTopGameSnapshotFromCache(
  Map<String, ForYouEventGamesSnapshot> cache,
  String eventId,
) {
  if (eventId.isEmpty || !cache.containsKey(eventId)) {
    return cache;
  }

  return <String, ForYouEventGamesSnapshot>{...cache}..remove(eventId);
}

@visibleForTesting
Map<String, ForYouEventGamesSnapshot>
mergeLiveUpdatesIntoForYouTopGameSnapshotCache(
  Map<String, ForYouEventGamesSnapshot> cache,
  String eventId,
  Map<String, LiveGameUpdate> updates,
) {
  if (eventId.isEmpty || updates.isEmpty) {
    return cache;
  }

  final snapshot = cache[eventId];
  if (snapshot == null) {
    return cache;
  }

  final updatedSnapshot = mergeLiveUpdatesIntoForYouSnapshot(snapshot, updates);
  if (identical(updatedSnapshot, snapshot)) {
    return cache;
  }

  return <String, ForYouEventGamesSnapshot>{...cache, eventId: updatedSnapshot};
}

@visibleForTesting
ForYouEventGamesSnapshot mergeLiveUpdatesIntoForYouSnapshot(
  ForYouEventGamesSnapshot snapshot,
  Map<String, LiveGameUpdate> updates,
) {
  if (updates.isEmpty || snapshot.visibleGames.isEmpty) {
    return snapshot;
  }

  var changed = false;
  final visibleGames = <GamesTourModel>[];
  for (final game in snapshot.visibleGames) {
    final update = updates[game.gameId];
    if (update == null) {
      visibleGames.add(game);
      continue;
    }

    final mergedGame = mergeLiveGameUpdateWithBase(
      baseGame: game,
      update: update,
    );
    if (hasForYouLiveGameChange(game, mergedGame)) {
      changed = true;
      visibleGames.add(mergedGame);
    } else {
      visibleGames.add(game);
    }
  }

  if (!changed) {
    return snapshot;
  }

  return ForYouEventGamesSnapshot(
    eventId: snapshot.eventId,
    tourId: snapshot.tourId,
    visibleGames: visibleGames,
    pinnedIds: snapshot.pinnedIds,
    isGroupEvent: snapshot.isGroupEvent,
    isKnockoutTournament: snapshot.isKnockoutTournament,
    manualPinnedIds: snapshot.manualPinnedIds,
    autoPinnedIds: snapshot.autoPinnedIds,
    unpinnedOverrideIds: snapshot.unpinnedOverrideIds,
  );
}

@visibleForTesting
bool hasForYouLiveGameChange(GamesTourModel current, GamesTourModel incoming) {
  return current.pgn != incoming.pgn ||
      current.fen != incoming.fen ||
      current.lastMove != incoming.lastMove ||
      current.lastMoveTime != incoming.lastMoveTime ||
      current.whiteClockSeconds != incoming.whiteClockSeconds ||
      current.blackClockSeconds != incoming.blackClockSeconds ||
      current.gameStatus != incoming.gameStatus;
}

// ============================================================================
// BACKWARD COMPATIBILITY
// ============================================================================

final convertedForYouGamesProvider = Provider.autoDispose<List<GamesTourModel>>(
  (ref) {
    return const [];
  },
);
