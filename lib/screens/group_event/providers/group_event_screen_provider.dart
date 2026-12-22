import 'dart:async';

import 'package:chessever/repository/local_storage/group_broadcast/group_broadcast_local_storage.dart';
import 'package:chessever/repository/supabase/game/games.dart';
import 'package:chessever/repository/supabase/group_broadcast/group_broadcast.dart';
import 'package:chessever/screens/group_event/model/tour_event_card_model.dart';
import 'package:chessever/screens/tour_detail/games_tour/providers/games_app_bar_provider.dart';
import 'package:chessever/screens/tour_detail/games_tour/providers/games_tour_screen_provider.dart';
import 'package:chessever/screens/group_event/providers/interfaces/igroup_event_screen_controller.dart';
import 'package:chessever/screens/group_event/providers/live_event_feed.dart';
import 'package:chessever/screens/group_event/providers/live_group_broadcast_id_provider.dart';
import 'package:chessever/screens/group_event/providers/sorting_all_event_provider.dart';
import 'package:chessever/screens/group_event/widget/filter_popup/filter_popup_provider.dart';
import 'package:chessever/screens/group_event/widget/filter_popup/filter_popup_state.dart';
import 'package:chessever/screens/tour_detail/provider/tour_detail_mode_provider.dart';
import 'package:chessever/screens/tour_detail/provider/tour_detail_screen_provider.dart';
import 'package:chessever/screens/group_event/group_event_screen.dart';
import 'package:chessever/providers/favorite_events_provider.dart';
import 'package:chessever/providers/live_refresh.dart';
import 'package:chessever/providers/live_stream_lifecycle_provider.dart';
import 'package:chessever/providers/event_favorite_players_provider.dart';
import 'package:chessever/services/analytics/analytics_service.dart';
import 'package:flutter/cupertino.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:chessever/repository/supabase/group_broadcast/group_tour_repository.dart';
import 'package:chessever/screens/tour_detail/player_tour/player_tour_screen_provider.dart';

/// How old the open Current or Upcoming list may get.
const Duration _kListStaleAfter = Duration(minutes: 10);

final selectedPlayerNameProvider = StateProvider<String?>((ref) => null);
final isSearchingProvider = StateProvider<bool>((ref) => false);
final searchQueryProvider = StateProvider<String>((ref) => '');
final liveBroadcastIdsProvider = StateProvider<List<String>>((ref) => []);

/// Debounced search query - only updates after user stops typing for 400ms
/// This prevents heavy search operations on every keystroke
final debouncedSearchQueryProvider = StateProvider<String>((ref) => '');

Timer? _searchDebounceTimer;

/// Call this to update the debounced search query with debouncing
void updateDebouncedSearchQuery(WidgetRef ref, String query) {
  _searchDebounceTimer?.cancel();
  _searchDebounceTimer = Timer(const Duration(milliseconds: 400), () {
    ref.read(debouncedSearchQueryProvider.notifier).state = query;
  });
}

/// Cancel any pending debounce timer
void cancelSearchDebounce() {
  _searchDebounceTimer?.cancel();
}

final supabaseSearchProvider =
    FutureProvider.family<List<GroupBroadcast>, String>((ref, query) async {
      return ref
          .read(groupBroadcastRepositoryProvider)
          .searchGroupBroadcastsFromSupabase(query);
    });

final groupEventScreenProvider = AutoDisposeStateNotifierProvider<
  _GroupEventScreenController,
  AsyncValue<List<GroupEventCardModel>>
>((ref) {
  final tourEventCategory = ref.watch(selectedGroupCategoryProvider);
  return _buildGroupEventController(ref, tourEventCategory);
});

final groupEventScreenByCategoryProvider =
    AutoDisposeStateNotifierProvider.family<
      _GroupEventScreenController,
      AsyncValue<List<GroupEventCardModel>>,
      GroupEventCategory
    >((ref, tourEventCategory) {
      return _buildGroupEventController(ref, tourEventCategory);
    });

_GroupEventScreenController _buildGroupEventController(
  Ref ref,
  GroupEventCategory tourEventCategory,
) {
  // All three broadcast tabs share the same filters.
  FilterPopupState appliedFilter = defaultFilterPopupState;
  if (tourEventCategory == GroupEventCategory.upcoming ||
      tourEventCategory == GroupEventCategory.current ||
      tourEventCategory == GroupEventCategory.past) {
    appliedFilter = ref.watch(currentPastAppliedFilterProvider);
  }

  // Initial Live-first state is read once; the controller listens to
  // `liveFirstOrderingProvider` in place so toggling Live first reorders the
  // loaded list synchronously without disposing the controller or flashing a
  // loading spinner. Past and Upcoming have no live cohort.
  final liveFirst =
      tourEventCategory != GroupEventCategory.upcoming &&
      tourEventCategory != GroupEventCategory.past &&
      ref.read(liveFirstOrderingProvider);

  return _GroupEventScreenController(
    ref: ref,
    tourEventCategory: tourEventCategory,
    appliedFilter: appliedFilter,
    liveFirst: liveFirst,
  );
}

class _GroupEventScreenController
    extends StateNotifier<AsyncValue<List<GroupEventCardModel>>>
    implements IGroupEventScreenController {
  _GroupEventScreenController({
    required this.ref,
    required this.tourEventCategory,
    this.appliedFilter = defaultFilterPopupState,
    bool liveFirst = false,
  }) : _liveFirst = liveFirst,
       super(const AsyncValue.loading()) {
    loadTours();
    _keepListCurrent();
    if (tourEventCategory == GroupEventCategory.upcoming) return;
    _listenToLiveIds();
    _listenToFavorites();
    if (_supportsLiveFirst) {
      _listenToLiveFirst();
    }
  }

  @override
  final Ref ref;
  @override
  final GroupEventCategory tourEventCategory;
  final FilterPopupState appliedFilter;
  bool _liveFirst;
  bool get _supportsLiveFirst =>
      tourEventCategory != GroupEventCategory.upcoming &&
      tourEventCategory != GroupEventCategory.past;
  bool get isFetchingMore => _pastIsFetching;

  int _pastOffset = 50;
  final int _pastLimit = 50;
  bool _pastIsFetching = false;
  bool pastHasMore = true;

  var _groupBroadcastList = <GroupBroadcast>[];
  List<GroupEventCardModel> _canonicalEvents = const <GroupEventCardModel>[];
  List<String> _liveCohortIds = const <String>[];
  List<GroupEventCardModel> _liveCohortAdditions =
      const <GroupEventCardModel>[];
  int _liveFirstGeneration = 0;
  bool _isLoadingTours = false;
  Timer? _currencyTimer;
  DateTime? _listReadAt;
  bool _showsGivenList = false;
  final LiveRetryGate _listGate = LiveRetryGate();

  /// Re-reads the list in place while it stays open: when it is old, and
  /// after a wait when the last read failed.
  /// Past only grows and is paged, so it is left alone.
  void _keepListCurrent() {
    if (tourEventCategory != GroupEventCategory.current &&
        tourEventCategory != GroupEventCategory.upcoming) {
      return;
    }
    void check() {
      if (!mounted || _isLoadingTours || _showsGivenList) return;
      if (!ref.read(liveGameStreamingLifecycleProvider)) return;
      final now = DateTime.now();
      final readAt = _listReadAt;
      final due =
          _listGate.failing ||
          readAt == null ||
          now.difference(readAt).abs() >= _kListStaleAfter;
      if (!due || !_listGate.isOpen(now)) return;
      unawaited(loadTours(inPlace: true));
    }

    _currencyTimer = Timer.periodic(
      const Duration(seconds: 30),
      (_) => check(),
    );
    ref.listen<bool>(liveGameStreamingLifecycleProvider, (_, visible) {
      if (visible) check();
    });
  }

  @override
  void dispose() {
    _currencyTimer?.cancel();
    super.dispose();
  }

  GroupEventCardModel _cardFromBroadcast(
    GroupBroadcast broadcast,
    List<String> liveIds,
  ) {
    final card = GroupEventCardModel.fromGroupBroadcast(broadcast, liveIds);
    if (tourEventCategory != GroupEventCategory.past) return card;
    return card.asCompleted();
  }

  bool get _isFilterActive {
    if (appliedFilter.formatsAndStates.isNotEmpty) {
      return true;
    }
    if (appliedFilter.eloRange.start > defaultFilterPopupState.eloRange.start) {
      return true;
    }
    if (appliedFilter.eloRange.end < defaultFilterPopupState.eloRange.end) {
      return true;
    }
    return false;
  }

  List<GroupBroadcast> _applyClientFilter(
    List<GroupBroadcast> broadcasts, {
    List<String>? liveIds,
  }) {
    final filterSet =
        appliedFilter.formatsAndStates
            .map((f) => f.trim().toLowerCase())
            .where((f) => f.isNotEmpty)
            .toSet();

    final requestedStatuses = <String>{
      'live',
      'completed',
    }.intersection(filterSet);
    final requestedFormats = filterSet.difference(requestedStatuses);

    final List<String> effectiveLiveIds =
        liveIds ?? ref.read(liveBroadcastIdsProvider);

    return broadcasts.where((tour) {
      if (requestedStatuses.isNotEmpty) {
        if (tourEventCategory == GroupEventCategory.upcoming) return false;
        final isLive =
            tourEventCategory != GroupEventCategory.past &&
            effectiveLiveIds.contains(tour.id);
        final matchesStatus =
            (requestedStatuses.contains('live') && isLive) ||
            (requestedStatuses.contains('completed') && !isLive);
        if (!matchesStatus) return false;
      }

      if (requestedFormats.isNotEmpty) {
        final tourFormat = broadcastFormat(tour.timeControl);
        if (tourFormat == null || !requestedFormats.contains(tourFormat)) {
          return false;
        }
      }

      // Only apply ELO filter if user changed the range from default
      final hasEloFilter =
          appliedFilter.eloRange.start >
              defaultFilterPopupState.eloRange.start ||
          appliedFilter.eloRange.end < defaultFilterPopupState.eloRange.end;
      if (hasEloFilter && tour.maxAvgElo != null) {
        final minElo = appliedFilter.eloRange.start.round();
        final maxElo = appliedFilter.eloRange.end.round();
        if (tour.maxAvgElo! < minElo || tour.maxAvgElo! > maxElo) {
          return false;
        }
      }

      return true;
    }).toList();
  }

  void _listenToLiveIds() {
    ref.listen<AsyncValue<List<String>>>(liveGroupBroadcastIdsProvider, (
      previous,
      next,
    ) {
      next.whenData((liveIds) {
        // Only update if live IDs actually changed
        if (ref.read(liveBroadcastIdsProvider).length != liveIds.length ||
            !ref
                .read(liveBroadcastIdsProvider)
                .every((id) => liveIds.contains(id))) {
          ref.read(liveBroadcastIdsProvider.notifier).state = liveIds;
          unawaited(_applyLiveIds(liveIds));
        }
      });
    });
  }

  void _listenToFavorites() {
    ref.listen(favoriteEventsProvider, (previous, next) {
      // When favorites change, re-sort the current list
      next.whenData((_) => _resortForFavorites());
    });

    // The mobile screen sorts at paint time against this cache, so heart data
    // that lands after the list was fetched still ranks its event. Mirror that
    // here: hydrate the counts and re-rank the visible list.
    ref.listen<Map<String, EventFavoritePlayers>>(
      eventFavoritePlayersCacheProvider,
      (previous, next) {
        if (identical(previous, next)) return;
        _resortForFavorites();
      },
    );
  }

  void _listenToLiveFirst() {
    ref.listen<bool>(liveFirstOrderingProvider, (_, next) {
      _setLiveFirst(next);
    });
  }

  void _setLiveFirst(bool value) {
    if (_liveFirst == value) return;
    _liveFirst = value;
    final generation = ++_liveFirstGeneration;

    if (_canonicalEvents.isNotEmpty) {
      final next = _present(_canonicalEvents);
      final current = state.valueOrNull;
      if (current == null || !liveEventFeedUnchanged(current, next)) {
        state = AsyncValue.data(next);
      }
    }

    if (!value || _isLoadingTours) return;
    unawaited(_reconcileLiveFirstCohort(generation));
  }

  void _resortForFavorites() {
    final currentModels =
        _canonicalEvents.isNotEmpty ? _canonicalEvents : state.valueOrNull;
    if (currentModels == null || currentModels.isEmpty) return;

    // Get cached favorite player data for proper sorting
    final eventFavoritePlayersMap = ref.read(eventFavoritePlayersCacheProvider);

    // Re-sort with updated favorites and heart data
    final sortingService = ref.read(tournamentSortingServiceProvider);
    final sortedTours =
        tourEventCategory == GroupEventCategory.forYou
            ? sortingService.sortUpcomingTours(
              currentModels,
              eventFavoritePlayersMap: eventFavoritePlayersMap,
            )
            : tourEventCategory == GroupEventCategory.past
            ? sortingService.sortPastTours(
              currentModels,
              eventFavoritePlayersMap: eventFavoritePlayersMap,
              prioritizeFavorites: false,
            )
            : sortingService.sortAllTours(
              currentModels,
              eventFavoritePlayersMap: eventFavoritePlayersMap,
              prioritizePins: tourEventCategory == GroupEventCategory.current,
            );

    state = AsyncValue.data(_present(sortedTours));
  }

  Future<List<String>> _getLiveIdsSnapshot() async {
    final cached = ref.read(liveGroupBroadcastIdsProvider).valueOrNull;
    if (cached != null) {
      return cached;
    }

    try {
      return await ref.read(liveGroupBroadcastIdsProvider.future);
    } catch (_) {
      return const <String>[];
    }
  }

  Future<List<GroupBroadcast>?> _fetchLiveCohortBroadcasts() async {
    try {
      return await ref
          .read(groupBroadcastRepositoryProvider)
          .getLiveFirstGroupBroadcasts();
    } catch (error, stackTrace) {
      debugPrint('Live-first ordering query failed: $error\n$stackTrace');
      return null;
    }
  }

  void _storeLiveCohortFromBroadcasts(
    List<GroupBroadcast> ranked, {
    required List<GroupEventCardModel> canonicalEvents,
    required List<String> liveIds,
  }) {
    final cohortIds = <String>[
      for (final broadcast in ranked)
        if (broadcast.id.trim().isNotEmpty) broadcast.id.trim(),
    ];
    final knownIds = canonicalEvents.map((event) => event.id).toSet();
    var missingBroadcasts = <GroupBroadcast>[
      for (final broadcast in ranked)
        if (broadcast.id.isNotEmpty && !knownIds.contains(broadcast.id))
          broadcast,
    ];
    final mergedLiveIds = <String>{
      ...liveIds,
      ...cohortIds,
    }.toList(growable: false);
    if (_isFilterActive && missingBroadcasts.isNotEmpty) {
      missingBroadcasts = _applyClientFilter(
        missingBroadcasts,
        liveIds: mergedLiveIds,
      );
    }
    _liveCohortIds = cohortIds;
    _liveCohortAdditions = <GroupEventCardModel>[
      for (final broadcast in missingBroadcasts)
        _cardFromBroadcast(broadcast, mergedLiveIds),
    ];
  }

  Future<void> _reconcileLiveFirstCohort(int generation) async {
    if (!_liveFirst || !mounted) return;
    final ranked = await _fetchLiveCohortBroadcasts();
    if (!mounted ||
        !_liveFirst ||
        generation != _liveFirstGeneration ||
        ranked == null) {
      return;
    }
    if (_canonicalEvents.isEmpty && ranked.isEmpty) return;

    _storeLiveCohortFromBroadcasts(
      ranked,
      canonicalEvents: _canonicalEvents,
      liveIds: ref.read(liveBroadcastIdsProvider),
    );
    final next = _present(_canonicalEvents);
    final current = state.valueOrNull;
    if (current != null && liveEventFeedUnchanged(current, next)) return;
    state = AsyncValue.data(next);
  }

  /// Projects Live-first ordering onto [canonicalEvents] synchronously while
  /// keeping `_canonicalEvents` intact so toggling off restores canonical order
  /// in the same frame with zero network calls.
  List<GroupEventCardModel> _present(
    List<GroupEventCardModel> canonicalEvents, {
    List<String>? liveIds,
  }) {
    _canonicalEvents = canonicalEvents;
    if (!_liveFirst ||
        (canonicalEvents.isEmpty && _liveCohortAdditions.isEmpty)) {
      return canonicalEvents;
    }

    final List<String> effectiveLiveIds =
        liveIds ?? ref.read(liveBroadcastIdsProvider);
    final List<String> streamedLiveIds =
        ref.read(liveGroupBroadcastIdsProvider).valueOrNull ?? const <String>[];
    final orderedCohort = <String>{
      for (final id in _liveCohortIds)
        if (id.trim().isNotEmpty) id.trim(),
      for (final id in effectiveLiveIds)
        if (id.trim().isNotEmpty) id.trim(),
      for (final id in streamedLiveIds)
        if (id.trim().isNotEmpty) id.trim(),
      for (final event in canonicalEvents)
        if (event.tourEventCategory == TourEventCategory.live &&
            event.id.trim().isNotEmpty)
          event.id.trim(),
    }.toList(growable: false);
    if (orderedCohort.isEmpty && _liveCohortAdditions.isEmpty) {
      return canonicalEvents;
    }

    final merged =
        _liveCohortAdditions.isEmpty
            ? canonicalEvents
            : mergeLiveEventsPreservingSourceOrder(
              current: canonicalEvents,
              additions: _liveCohortAdditions,
              liveIds: orderedCohort,
            );
    if (orderedCohort.isEmpty) return merged;

    return orderEventsByLiveCohort(
      events: merged,
      cohortIds: orderedCohort,
      rankPinnedCohort:
          tourEventCategory == GroupEventCategory.current
              ? (cohort) => ref
                  .read(tournamentSortingServiceProvider)
                  .sortAllTours(
                    cohort,
                    eventFavoritePlayersMap: ref.read(
                      eventFavoritePlayersCacheProvider,
                    ),
                    prioritizePins: true,
                  )
              : null,
    );
  }

  Future<List<GroupBroadcast>> _appendMissingLiveBroadcasts(
    List<GroupBroadcast> tours,
    List<String> liveIds,
  ) async {
    if (tourEventCategory == GroupEventCategory.past) return tours;

    final missing = missingLiveEventIds(
      knownIds: tours.map((broadcast) => broadcast.id),
      liveIds: liveIds,
    );
    if (missing.isEmpty) return tours;

    try {
      final fetched = await ref
          .read(groupBroadcastRepositoryProvider)
          .getGroupBroadcastsByIdsOrNames(missing.toList(growable: false));
      return appendUnknownBroadcasts(current: tours, incoming: fetched);
    } catch (error, stackTrace) {
      debugPrint('Live event append failed: $error\n$stackTrace');
      return tours;
    }
  }

  Future<void> _applyLiveIds(List<String> liveIds) async {
    if (tourEventCategory == GroupEventCategory.past) {
      _updateLiveStatusInExistingModels();
      return;
    }

    _groupBroadcastList = await _appendMissingLiveBroadcasts(
      _groupBroadcastList,
      liveIds,
    );
    if (!mounted) return;

    final currentModels = state.valueOrNull;
    if (_groupBroadcastList.isEmpty) return;

    var toDisplay = _groupBroadcastList;
    if (_isFilterActive) {
      toDisplay = _applyClientFilter(toDisplay, liveIds: liveIds);
    }

    final additions =
        toDisplay
            .map((broadcast) => _cardFromBroadcast(broadcast, liveIds))
            .toList();
    final merged = mergeLiveEventsPreservingSourceOrder(
      current:
          _canonicalEvents.isNotEmpty
              ? _canonicalEvents
              : (currentModels ?? const <GroupEventCardModel>[]),
      additions: additions,
      liveIds: liveIds,
    );
    final ranked =
        tourEventCategory == GroupEventCategory.current &&
                merged.any((event) => event.pinnedAt != null)
            ? ref
                .read(tournamentSortingServiceProvider)
                .sortAllTours(
                  merged,
                  eventFavoritePlayersMap: ref.read(
                    eventFavoritePlayersCacheProvider,
                  ),
                  prioritizePins: true,
                )
            : merged;
    if (_liveCohortAdditions.isNotEmpty) {
      final canonicalIds = ranked.map((event) => event.id).toSet();
      _liveCohortAdditions = _liveCohortAdditions
          .where((event) => !canonicalIds.contains(event.id))
          .toList(growable: false);
    }
    final next = _present(ranked, liveIds: liveIds);
    if (!mounted) return;
    if (liveEventFeedUnchanged(currentModels ?? const [], next)) return;

    state = AsyncValue.data(next);
  }

  // Update live status without rebuilding the entire state
  void _updateLiveStatusInExistingModels() {
    final currentModels = state.valueOrNull;
    if (currentModels == null || currentModels.isEmpty) return;

    // Create updated models with new live status
    final updatedModels =
        currentModels.map((model) {
          return _cardFromBroadcast(
            _groupBroadcastList.firstWhere(
              (broadcast) => broadcast.id == model.id,
              orElse: () => _groupBroadcastList.first,
            ),
            ref.read(liveBroadcastIdsProvider),
          );
        }).toList();

    // Only update state if there are actual changes in live status
    bool hasChanges = false;
    for (int i = 0; i < currentModels.length; i++) {
      if (currentModels[i].tourEventCategory !=
          updatedModels[i].tourEventCategory) {
        hasChanges = true;
        break;
      }
    }

    if (hasChanges) {
      state = AsyncValue.data(updatedModels);
    }
  }

  @override
  Future<void> loadTours({
    List<GroupBroadcast>? inputBroadcast,
    List<String>? liveIds,
    bool inPlace = false,
  }) async {
    _isLoadingTours = true;
    _listReadAt = DateTime.now();
    _showsGivenList =
        inputBroadcast != null &&
        tourEventCategory != GroupEventCategory.upcoming;
    try {
      if (!inPlace) state = const AsyncValue.loading();

      final Future<List<GroupBroadcast>?>? prefetchedLiveCohort =
          _supportsLiveFirst && _liveFirst
              ? _fetchLiveCohortBroadcasts()
              : null;

      List<GroupBroadcast> tour = <GroupBroadcast>[];

      if (inputBroadcast != null) {
        tour = inputBroadcast;
      } else if (inPlace) {
        tour = await ref
            .read(groupBroadcastLocalStorage(tourEventCategory))
            .refreshFromServer()
            .timeout(kLiveReadTimeout);
      } else if (appliedFilter.hasEloFilter ||
          appliedFilter.formatsAndStates.any(
            const {'live', 'completed'}.contains,
          )) {
        // When filters are active, refresh from server to ensure we have
        // latest time_control / elo data for accurate filtering.
        tour =
            await ref
                .read(groupBroadcastLocalStorage(tourEventCategory))
                .refresh();
      } else {
        tour =
            await ref
                .read(groupBroadcastLocalStorage(tourEventCategory))
                .fetchGroupBroadcasts();
      }

      if (!mounted) return;
      // A first load answers with nothing when neither the server nor the
      // saved copy could be read.
      if (inPlace || tour.isNotEmpty) {
        _listGate.reset();
      } else {
        _listGate.failed(DateTime.now());
      }
      if (tourEventCategory == GroupEventCategory.upcoming) {
        final upcoming = upcomingBroadcastCards(
          _applyClientFilter(tour, liveIds: const []),
          DateTime.now(),
        );
        _canonicalEvents = upcoming;
        state = AsyncValue.data(upcoming);
        return;
      }
      final strictLiveIds = liveIds ?? await _getLiveIdsSnapshot();
      tour = await _appendMissingLiveBroadcasts(tour, strictLiveIds);

      if (tour.isEmpty) {
        _canonicalEvents = const <GroupEventCardModel>[];
        state = AsyncValue.data(<GroupEventCardModel>[]);
        return;
      }

      _groupBroadcastList = tour;

      // Apply client-side filter if active
      if (inputBroadcast == null && _isFilterActive) {
        tour = _applyClientFilter(tour, liveIds: strictLiveIds);
      }

      final sortingService = ref.read(tournamentSortingServiceProvider);

      final tourEventCardModel =
          tour.map((t) => _cardFromBroadcast(t, strictLiveIds)).toList();

      final sortedTours =
          tourEventCategory == GroupEventCategory.forYou
              ? sortingService.sortUpcomingTours(tourEventCardModel)
              : tourEventCategory == GroupEventCategory.past
              ? sortingService.sortPastTours(
                tourEventCardModel,
                prioritizeFavorites: false,
              )
              : sortingService.sortAllTours(
                tourEventCardModel,
                eventFavoritePlayersMap:
                    tourEventCategory == GroupEventCategory.current
                        ? ref.read(eventFavoritePlayersCacheProvider)
                        : null,
                prioritizePins: tourEventCategory == GroupEventCategory.current,
              );

      if (_supportsLiveFirst && _liveFirst) {
        final ranked =
            await (prefetchedLiveCohort ?? _fetchLiveCohortBroadcasts());
        if (!mounted) return;
        if (_liveFirst && ranked != null) {
          _storeLiveCohortFromBroadcasts(
            ranked,
            canonicalEvents: sortedTours,
            liveIds: strictLiveIds,
          );
        }
      } else {
        _liveCohortIds = const <String>[];
        _liveCohortAdditions = const <GroupEventCardModel>[];
      }
      if (!mounted) return;

      state = AsyncValue.data(_present(sortedTours, liveIds: strictLiveIds));
    } catch (error, stackTrace) {
      _listGate.failed(DateTime.now());
      if (mounted && !(inPlace && state.hasValue)) {
        state = AsyncValue.error(error, stackTrace);
      }
    } finally {
      _isLoadingTours = false;
    }
  }

  Future<void> loadMorePast() async {
    if (_pastIsFetching || !pastHasMore) return;
    _pastIsFetching = true;
    state = AsyncValue.data(state.valueOrNull ?? []);
    try {
      final repo = ref.read(groupBroadcastRepositoryProvider);
      final broadcasts = await repo.getPastGroupBroadcasts(
        limit: _pastLimit,
        offset: _pastOffset,
      );
      final strictLiveIds = await _getLiveIdsSnapshot();

      // Apply client-side filter to new batch if active
      var filteredBroadcasts = broadcasts;
      if (_isFilterActive) {
        filteredBroadcasts = _applyClientFilter(
          broadcasts,
          liveIds: strictLiveIds,
        );
      }

      final existingIds = state.valueOrNull?.map((e) => e.id).toSet() ?? {};
      final newBroadcasts = filteredBroadcasts
          .where((broadcast) => !existingIds.contains(broadcast.id))
          .toList(growable: false);
      final newModels =
          newBroadcasts
              .map((b) => _cardFromBroadcast(b, strictLiveIds))
              .toList();

      final knownIds =
          _groupBroadcastList.map((broadcast) => broadcast.id).toSet();
      _groupBroadcastList = [
        ..._groupBroadcastList,
        ...newBroadcasts.where((broadcast) => !knownIds.contains(broadcast.id)),
      ];

      final current = state.valueOrNull ?? [];
      final totalEvents = [...current, ...newModels];

      final sortedEvents = ref
          .read(tournamentSortingServiceProvider)
          .sortPastTours(totalEvents, prioritizeFavorites: false);

      state = AsyncValue.data(sortedEvents);

      _pastOffset += broadcasts.length;
      pastHasMore = broadcasts.length == _pastLimit;
    } catch (_) {
    } finally {
      _pastIsFetching = false;
    }
  }

  @override
  Future<void> setFilteredModels(List<GroupBroadcast> filterBroadcast) async {
    await loadTours(inputBroadcast: filterBroadcast);
  }

  @override
  Future<void> resetFilters() async {
    await loadTours();
  }

  @override
  Future<void> onRefresh() async {
    try {
      state = const AsyncValue.loading();

      final refreshed =
          await ref
              .read(groupBroadcastLocalStorage(tourEventCategory))
              .refresh();

      if (!mounted) return;
      if (tourEventCategory == GroupEventCategory.upcoming) {
        await loadTours(inputBroadcast: refreshed);
        return;
      }
      final strictLiveIds = await _getLiveIdsSnapshot();
      final merged = await _appendMissingLiveBroadcasts(
        refreshed,
        strictLiveIds,
      );
      _groupBroadcastList = merged;

      // Apply client-side filter if active
      var toDisplay = merged;
      if (_isFilterActive) {
        toDisplay = _applyClientFilter(merged, liveIds: strictLiveIds);
      }

      final tourEventCardModel =
          toDisplay.map((t) => _cardFromBroadcast(t, strictLiveIds)).toList();
      final sortingService = ref.read(tournamentSortingServiceProvider);

      final sortedTours =
          tourEventCategory == GroupEventCategory.forYou
              ? sortingService.sortUpcomingTours(tourEventCardModel)
              : tourEventCategory == GroupEventCategory.past
              ? sortingService.sortPastTours(
                tourEventCardModel,
                prioritizeFavorites: false,
              )
              : sortingService.sortAllTours(
                tourEventCardModel,
                eventFavoritePlayersMap:
                    tourEventCategory == GroupEventCategory.current
                        ? ref.read(eventFavoritePlayersCacheProvider)
                        : null,
                prioritizePins: tourEventCategory == GroupEventCategory.current,
              );

      if (_supportsLiveFirst && _liveFirst) {
        final ranked = await _fetchLiveCohortBroadcasts();
        if (!mounted) return;
        if (_liveFirst && ranked != null) {
          _storeLiveCohortFromBroadcasts(
            ranked,
            canonicalEvents: sortedTours,
            liveIds: strictLiveIds,
          );
        }
      } else {
        _liveCohortIds = const <String>[];
        _liveCohortAdditions = const <GroupEventCardModel>[];
      }
      if (!mounted) return;

      state = AsyncValue.data(_present(sortedTours, liveIds: strictLiveIds));
    } catch (err, stk) {
      state = AsyncValue.error(err, stk);
    }
  }

  @override
  void onSelectTournament({
    required BuildContext context,
    required String id,
  }) async {
    try {
      // First try to find in current list
      GroupBroadcast? selectedBroadcast;
      for (final broadcast in _groupBroadcastList) {
        if (broadcast.id == id) {
          selectedBroadcast = broadcast;
          break;
        }
      }

      // If not found in current list, fetch directly from repository
      selectedBroadcast ??= await ref
          .read(groupBroadcastRepositoryProvider)
          .getGroupBroadcastById(id);

      ref.read(selectedBroadcastModelProvider.notifier).state =
          selectedBroadcast;

      if (context.mounted && ref.read(selectedBroadcastModelProvider) != null) {
        // Navigate to games tab instead of about tab
        ref.read(selectedTourModeProvider.notifier).state =
            TournamentDetailScreenMode.games;

        unawaited(
          AnalyticsService.instance.trackEvent(
            'Tournament Opened',
            properties: {
              'tournament_id': id,
              'tournament_name': selectedBroadcast.name,
              'category': tourEventCategory.name,
              'is_live': ref.read(liveBroadcastIdsProvider).contains(id),
              'time_control': selectedBroadcast.timeControl,
            },
          ),
        );
        Navigator.pushNamed(context, '/tournament_detail_screen');
      }
    } catch (e, st) {
      state = AsyncValue.error('Tournament not found: $id', st);
    }
  }

  @override
  void onSelectPlayer({
    required BuildContext context,
    required SearchPlayer player,
  }) {
    final selectedBroadcast = _groupBroadcastList.firstWhere(
      (broadcast) => broadcast.id == player.tournamentId,
      orElse: () => _groupBroadcastList.first,
    );

    ref.read(selectedBroadcastModelProvider.notifier).state = selectedBroadcast;

    ref.read(selectedPlayerNameProvider.notifier).state = player.name;

    ref.invalidate(gamesAppBarProvider);
    ref.invalidate(gamesTourScreenProvider);
    ref.invalidate(playerTourStandingsSnapshotProvider);
    ref.invalidate(tourDetailScreenProvider);

    if (ref.read(selectedBroadcastModelProvider) != null) {
      Navigator.pushNamed(context, '/tournament_detail_screen');
    }
  }

  @override
  Future<void> searchForTournament(
    String query,
    GroupEventCategory tourEventCategory,
  ) async {
    if (query.isEmpty) {
      await loadTournaments(tourEventCategory);
      return;
    }

    state = const AsyncValue.loading();

    try {
      final broadcasts = await ref.read(supabaseSearchProvider(query).future);
      final strictLiveIds = await _getLiveIdsSnapshot();

      final tourEventCardModel =
          broadcasts
              .map(
                (b) => GroupEventCardModel.fromGroupBroadcast(b, strictLiveIds),
              )
              .toList();

      state = AsyncValue.data(tourEventCardModel);
      unawaited(
        AnalyticsService.instance.trackEvent(
          'Tournament Search',
          properties: {
            'query': query,
            'query_length': query.length,
            'result_count': tourEventCardModel.length,
            'category': tourEventCategory.name,
          },
        ),
      );
    } catch (error, stackTrace) {
      state = AsyncValue.error(error, stackTrace);
    }
  }

  @override
  Future<void> loadTournaments(GroupEventCategory tourEventCategory) async {
    state = const AsyncValue.loading();

    try {
      var groupBroadcast =
          await ref
              .read(groupBroadcastLocalStorage(tourEventCategory))
              .getGroupBroadcasts();
      final strictLiveIds = await _getLiveIdsSnapshot();
      groupBroadcast = await _appendMissingLiveBroadcasts(
        groupBroadcast,
        strictLiveIds,
      );
      _groupBroadcastList = groupBroadcast;

      final filteredTournaments =
          groupBroadcast.map((e) => _cardFromBroadcast(e, strictLiveIds)).where(
            (tour) {
              if (tourEventCategory == GroupEventCategory.current) {
                return true;
              } else if (tourEventCategory == GroupEventCategory.forYou) {
                return tour.tourEventCategory == TourEventCategory.upcoming;
              } else {
                return true;
              }
            },
          ).toList();

      state = AsyncValue.data(filteredTournaments);
    } catch (error, stackTrace) {
      state = AsyncValue.error(error, stackTrace);
    }
  }

  @override
  Future<List<SearchPlayer>> getAllPlayersFromCurrentTournaments() async {
    try {
      final allPlayers = <SearchPlayer>[];
      for (final broadcast in _groupBroadcastList) {
        final players = await _fetchPlayersFromTournament(broadcast.id);
        allPlayers.addAll(players);
      }
      return allPlayers;
    } catch (e) {
      return [];
    }
  }

  @override
  Future<List<SearchPlayer>> searchPlayersOnly(String query) async {
    if (query.isEmpty) return [];
    try {
      final allPlayers = await getAllPlayersFromCurrentTournaments();
      final queryLower = query.toLowerCase().trim();
      return allPlayers.where((player) {
          return player.name.toLowerCase().contains(queryLower);
        }).toList()
        ..sort((a, b) {
          final aExact = a.name.toLowerCase() == queryLower;
          final bExact = b.name.toLowerCase() == queryLower;
          if (aExact && !bExact) return -1;
          if (!aExact && bExact) return 1;
          final aStarts = a.name.toLowerCase().startsWith(queryLower);
          final bStarts = b.name.toLowerCase().startsWith(queryLower);
          if (aStarts && !bStarts) return -1;
          if (!aStarts && bStarts) return 1;
          return a.name.compareTo(b.name);
        });
    } catch (e) {
      return [];
    }
  }

  Future<List<SearchPlayer>> _fetchPlayersFromTournament(
    String tournamentId,
  ) async {
    try {
      final broadcast = _groupBroadcastList.firstWhere(
        (b) => b.id == tournamentId,
        orElse: () => throw Exception('Tournament not found'),
      );

      final players = <SearchPlayer>[];
      for (final searchTerm in broadcast.search) {
        if (_isPlayerName(searchTerm)) {
          players.add(
            SearchPlayer.fromSearchTerm(
              searchTerm,
              tournamentId,
              broadcast.name,
            ),
          );
        }
      }
      return players;
    } catch (e) {
      return [];
    }
  }

  bool _isPlayerName(String searchTerm) {
    final lowerTerm = searchTerm.toLowerCase();
    if (lowerTerm.contains('chess') ||
        lowerTerm.contains('tournament') ||
        lowerTerm.contains('championship') ||
        lowerTerm.contains('festival') ||
        lowerTerm.contains('open') ||
        lowerTerm.contains('classic')) {
      return false;
    }
    final words = searchTerm.trim().split(' ');
    if (words.length == 1 || (words.length >= 2 && words.length <= 4)) {
      return words.every((w) => w.isNotEmpty && w[0] == w[0].toUpperCase());
    }
    return false;
  }
}

/// Match /broadcast's time-control families while keeping the existing
/// filter dialog's "standard" key for Classical.
String? broadcastFormat(String? raw) {
  final value = raw?.trim().toLowerCase() ?? '';
  if (value.contains('bullet')) return null;
  if (value.contains('blitz')) return 'blitz';
  if (value.contains('rapid')) return 'rapid';
  if (value.contains('classic') || value.contains('standard')) {
    return 'standard';
  }
  final first = RegExp(r'\d+').firstMatch(value);
  if (first == null) return null;
  final n = int.tryParse(first[0]!);
  if (n == null || n <= 0) return null;
  final unit = value.substring(first.end).trimLeft();
  final seconds =
      RegExp(r'^(s\b|sec)').hasMatch(unit) ||
      (!RegExp(r'^(m\b|min)').hasMatch(unit) && n >= 180 && n % 60 == 0);
  final minutes = seconds ? n / 60 : n;
  if (minutes < 3) return null;
  if (minutes < 10) return 'blitz';
  return minutes < 60 ? 'rapid' : 'standard';
}

List<GroupEventCardModel> upcomingBroadcastCards(
  List<GroupBroadcast> events,
  DateTime now,
) {
  final utc = now.toUtc();
  final today = DateTime.utc(utc.year, utc.month, utc.day);
  final upcoming =
      events.where((event) {
          final start = event.dateStart ?? event.dateEnd;
          return start != null && !start.isBefore(today);
        }).toList()
        ..sort((a, b) {
          if (a.pinnedAt != b.pinnedAt) {
            if (a.pinnedAt == null) return 1;
            if (b.pinnedAt == null) return -1;
            return b.pinnedAt!.compareTo(a.pinnedAt!);
          }
          final date = (a.dateStart ?? a.dateEnd!).compareTo(
            b.dateStart ?? b.dateEnd!,
          );
          if (date != 0) return date;
          final name = a.name.compareTo(b.name);
          return name != 0 ? name : a.id.compareTo(b.id);
        });
  return [
    for (final event in upcoming)
      GroupEventCardModel.fromGroupBroadcast(
        event,
        const [],
      ).copyWith(tourEventCategory: TourEventCategory.upcoming),
  ];
}
