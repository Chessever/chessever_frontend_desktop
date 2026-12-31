import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/knockout/match_play.dart';
import 'package:chessever/desktop/state/active_board_game.dart';
import 'package:chessever/desktop/state/tournament_games.dart';
import 'package:chessever/providers/live_stream_lifecycle_provider.dart';
import 'package:chessever/repository/supabase/game/game_repository.dart';
import 'package:chessever/repository/supabase/game/game_stream_repository.dart'
    show LiveGameUpdate;
import 'package:chessever/repository/supabase/game/games.dart';
import 'package:chessever/repository/supabase/round/round_repository.dart';
import 'package:chessever/screens/chessboard/provider/live_round_rows.dart';
import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart'
    show GameStatus;

/// The event rail deliberately stays below the live-stream batch size's third
/// chunk while still covering substantially more rows than fit on screen.
const int kEventRailGamesPageSize = 64;

/// A page of an open round. Its rows carry no moves.
const int _roundReadingPageSize = 250;
const Duration _roundReadingTimeout = Duration(seconds: 15);

/// At the live pace of the safety refresh about every 30 seconds.
const int _refreshesPerReading = 6;

/// Whole-round read for a match-play knockout round (one pairing with several
/// games in the round, e.g. Speed Chess Championship's ~200-board stage). A
/// match's score, its side A and focus-follow need every game of the match,
/// and a 64-row window around the selected board misses games the source
/// appends later. Data only: rendering still requires a knockout event.
const int kEventRailMatchPlayRoundLimit = 256;
const Duration _eventRailSafetyRefreshInterval = Duration(seconds: 5);

/// The safety refresh's cadence while every loaded game is decided and no
/// round starts within [_eventRailRoundStartWindow]. The set of a finished or
/// resting event rarely changes, and realtime still carries visible rows.
const Duration _eventRailQuietRefreshInterval = Duration(seconds: 30);
const Duration _eventRailRoundStartWindow = Duration(minutes: 30);
const Duration _eventRailRecentActivityWindow = Duration(minutes: 15);
const Duration _eventRailRoundPublishLeadWindow = Duration(minutes: 5);

/// Whether the rail holds a game still being played (or with no result yet),
/// a recently active game during a live round transition, an explicitly
/// expanded empty round waiting for pairings, or a round that starts/started
/// within [_eventRailRoundStartWindow].
@visibleForTesting
bool eventRailHasLiveActivity(
  EventRailGamesState state, {
  required DateTime now,
}) {
  if (state.loadingRoundIds.isNotEmpty ||
      state.watchedEmptyRoundIds.isNotEmpty) {
    return true;
  }
  for (final game in state.games) {
    if (!game.status.isFinished) return true;
    final lastMove = game.lastMoveTime;
    if (lastMove != null &&
        !lastMove.isAfter(now.add(_eventRailRoundPublishLeadWindow)) &&
        now.difference(lastMove) <= _eventRailRecentActivityWindow) {
      return true;
    }
  }
  for (final round in state.roundCatalog) {
    final startsAt = round.startsAt;
    if (startsAt != null &&
        startsAt.difference(now).abs() <= _eventRailRoundStartWindow) {
      return true;
    }
  }
  return false;
}

/// The wait before the next safety refresh. A rail that has not loaded yet
/// keeps the live cadence, and so does a match-play round
/// ([matchPlayRound]): the next game of a match appears only through this
/// refresh, and focus-follow must open it within seconds of its first move
/// even while every loaded game is decided (`docs/agents/knockouts.md`).
@visibleForTesting
Duration eventRailSafetyRefreshInterval(
  EventRailGamesState? state, {
  required DateTime now,
  bool matchPlayRound = false,
}) {
  return state == null ||
          matchPlayRound ||
          eventRailHasLiveActivity(state, now: now)
      ? _eventRailSafetyRefreshInterval
      : _eventRailQuietRefreshInterval;
}

/// What a safety refresh could learn about a round from [answer], the reading
/// all pages share (/api/live-round): its games, which have begun and how they
/// ended. Null when only the refresh itself can tell: nobody has read the
/// round just now, or no game of it is being played.
@visibleForTesting
Set<String>? eventRailRoundNews(Map<String, LiveGameUpdate>? answer) {
  if (answer == null) return null;
  var playing = false;
  final news = <String>{};
  for (final MapEntry(key: id, value: row) in answer.entries) {
    final begun = row.lastMoveTime != null;
    playing |= begun && !GameStatus.fromString(row.status).isFinished;
    news.add('$id $begun ${row.status}');
  }
  return playing ? news : null;
}

/// How many safety refreshes in a row the shared reading may stand in for.
const int _refreshesSparedAtMost = 2;

/// How far the games of an opened round are.
enum EventRailRoundLoad {
  /// Nobody has asked for them, or the answer is gone again.
  unasked,
  loading,
  failed,

  /// Its games are here.
  loaded,

  /// The server has answered that there are none.
  empty,
}

@immutable
class EventRailGamesState {
  const EventRailGamesState({
    this.games = const <TournamentGameSummary>[],
    this.nextOffset = 0,
    this.totalCount,
    this.hasMore = false,
    this.isLoadingMore = false,
    this.loadMoreError,
    this.roundCatalog = const <EventRailRoundMetadata>[],
    this.loadingRoundIds = const <String>{},
    this.failedRoundIds = const <String>{},
    this.watchedEmptyRoundIds = const <String>{},
  });

  final List<TournamentGameSummary> games;

  /// Every round the tournament has, independent of which rows are loaded.
  /// Headings come from this, so the full round list is present at first paint
  /// and its order never re-shuffles as rows stream in.
  final List<EventRailRoundMetadata> roundCatalog;

  /// Offset into the canonical tour-wide query. The selected-round window is
  /// merged separately and therefore never advances this cursor.
  final int nextOffset;
  final int? totalCount;
  final bool hasMore;
  final bool isLoadingMore;
  final String? loadMoreError;

  /// Round ids currently being fetched on demand after the user expanded an
  /// unloaded catalog header.
  final Set<String> loadingRoundIds;

  /// Round ids whose latest on-demand load failed and can be retried.
  final Set<String> failedRoundIds;

  /// User-expanded catalog rounds that returned no games yet and are polled
  /// automatically until pairings arrive.
  final Set<String> watchedEmptyRoundIds;

  /// How far the games of the round made of [roundIds] are.
  EventRailRoundLoad roundLoad(Iterable<String> roundIds) {
    final ids = {
      for (final id in roundIds)
        if (id.trim().isNotEmpty) id.trim(),
    };
    if (games.any((game) => ids.contains(game.roundId.trim()))) {
      return EventRailRoundLoad.loaded;
    }
    if (ids.any(loadingRoundIds.contains)) return EventRailRoundLoad.loading;
    if (ids.any(failedRoundIds.contains)) return EventRailRoundLoad.failed;
    return ids.every(watchedEmptyRoundIds.contains)
        ? EventRailRoundLoad.empty
        : EventRailRoundLoad.unasked;
  }

  EventRailGamesState copyWith({
    List<TournamentGameSummary>? games,
    int? nextOffset,
    int? totalCount,
    bool? hasMore,
    bool? isLoadingMore,
    String? loadMoreError,
    bool clearLoadMoreError = false,
    List<EventRailRoundMetadata>? roundCatalog,
    Set<String>? loadingRoundIds,
    Set<String>? failedRoundIds,
    Set<String>? watchedEmptyRoundIds,
  }) {
    return EventRailGamesState(
      games: games ?? this.games,
      nextOffset: nextOffset ?? this.nextOffset,
      totalCount: totalCount ?? this.totalCount,
      hasMore: hasMore ?? this.hasMore,
      isLoadingMore: isLoadingMore ?? this.isLoadingMore,
      loadMoreError:
          clearLoadMoreError ? null : loadMoreError ?? this.loadMoreError,
      roundCatalog: roundCatalog ?? this.roundCatalog,
      loadingRoundIds: loadingRoundIds ?? this.loadingRoundIds,
      failedRoundIds: failedRoundIds ?? this.failedRoundIds,
      watchedEmptyRoundIds: watchedEmptyRoundIds ?? this.watchedEmptyRoundIds,
    );
  }
}

/// Identifies one retained Board tab's lightweight tournament rail.
///
/// Separate tabs can intentionally open the same game. Keeping [ownerId] out
/// of [BoardTabEventGamesKey] preserves the serialized continuation payload,
/// while preventing one hidden duplicate tab from pausing another tab's
/// periodic metadata refresh.
@immutable
class EventRailGamesProviderKey {
  const EventRailGamesProviderKey({
    required this.ownerId,
    required this.eventKey,
  });

  final String ownerId;
  final BoardTabEventGamesKey eventKey;

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        other is EventRailGamesProviderKey &&
            other.ownerId == ownerId &&
            other.eventKey.tourId.trim() == eventKey.tourId.trim();
  }

  @override
  int get hashCode => Object.hash(ownerId, eventKey.tourId.trim());

  @override
  String toString() => '$ownerId:${eventKey.tourId.trim()}';
}

/// Per-Board-tab tournament continuation.
///
/// The first state is published atomically after four bounded operations run
/// concurrently: an exact count, one tour page, one page around the selected
/// board's round, and the selected metadata row itself. Rows contain
/// metadata/FEN only; PGN hydration remains the existing on-open
/// responsibility of the active game.
final eventRailGamesProvider = AutoDisposeAsyncNotifierProvider.family<
  EventRailGamesNotifier,
  EventRailGamesState,
  EventRailGamesProviderKey
>(EventRailGamesNotifier.new);

class EventRailGamesNotifier
    extends
        AutoDisposeFamilyAsyncNotifier<
          EventRailGamesState,
          EventRailGamesProviderKey
        > {
  Timer? _safetyRefreshTimer;
  bool _refreshInFlight = false;
  bool _selectionRefreshInFlight = false;
  bool _navigationHydrationInFlight = false;
  Completer<void>? _selectionRefreshCompletion;
  Completer<bool>? _loadMoreCompletion;
  Completer<bool>? _refreshCompletion;
  Completer<bool>? _navigationHydrationCompletion;
  bool _disposed = false;

  /// Counts the builds: a rail loaded anew is the same object, and an answer
  /// to a question from before must not reach it.
  int _buildEpoch = 0;
  bool _tabForeground = true;
  bool _lifecycleAllowsStreaming = true;
  bool _refreshRequested = false;
  bool _fullRefreshRequested = false;
  bool _selectionRefreshNeeded = false;
  int _activityEpoch = 0;
  int _selectionEpoch = 0;
  int? _selectedContextHydratedSelectionEpoch;
  late BoardTabEventGamesKey _eventKey;
  final Map<int, List<String>> _canonicalPageIdsByOffset =
      <int, List<String>>{};
  int _nextSafetyPageOffset = kEventRailGamesPageSize;
  List<String> _selectedRoundPageIds = const <String>[];

  /// The selected round's last rows repeated a player pairing (see
  /// [kEventRailMatchPlayRoundLimit]). Reset whenever the round changes.
  bool _selectedRoundRepeatsPairing = false;
  Games? _selectedGameSeed;
  bool _selectedRoundBaselineInitialized = false;
  Set<String> _openRoundIds = const <String>{};
  final Set<String> _readingRoundIds = <String>{};

  /// The last reading of a round to its end: how many games the event had,
  /// and with which safety refresh the round has its next turn.
  final Map<String, ({int? total, int next})> _lastReading = {};

  /// A round that could not be read is not asked for before this refresh.
  final Map<String, int> _pausedUntil = {};
  int _refreshes = 0;

  /// The selected round as the shared reading had it at the last refresh, and
  /// how many refreshes it has stood in for since.
  Set<String>? _roundNews;
  int _refreshesSpared = 0;
  static final _random = math.Random();

  /// Every question to the server has a number, and a game remembers which
  /// one its row came from: an answer that arrives late cannot replace it.
  int _question = 0;
  final Map<String, int> _answeredQuestion = <String, int>{};

  bool get _isActive => _tabForeground && _lifecycleAllowsStreaming;

  @override
  Future<EventRailGamesState> build(EventRailGamesProviderKey arg) async {
    _disposed = false;
    _buildEpoch++;
    _tabForeground = true;
    _lifecycleAllowsStreaming = ref.read(liveGameStreamingLifecycleProvider);
    _refreshRequested = false;
    _fullRefreshRequested = false;
    _selectionRefreshNeeded = false;
    _selectionRefreshInFlight = false;
    _navigationHydrationInFlight = false;
    _loadMoreCompletion = null;
    _refreshCompletion = null;
    _navigationHydrationCompletion = null;
    _activityEpoch++;
    _selectionEpoch++;
    _eventKey = arg.eventKey;
    _stopSafetyRefresh();
    _canonicalPageIdsByOffset.clear();
    _nextSafetyPageOffset = kEventRailGamesPageSize;
    _selectedRoundPageIds = const <String>[];
    _selectedRoundRepeatsPairing = false;
    _selectedGameSeed = null;
    _selectedRoundBaselineInitialized = false;
    _selectedContextHydratedSelectionEpoch = null;
    _openRoundIds = const <String>{};
    _readingRoundIds.clear();
    _lastReading.clear();
    _pausedUntil.clear();
    _answeredQuestion.clear();
    _roundNews = null;
    _refreshesSpared = 0;
    ref.listen<bool>(liveGameStreamingLifecycleProvider, (_, next) {
      _setLifecycleAllowsStreaming(next);
    });
    ref.onDispose(() {
      _disposed = true;
      _activityEpoch++;
      _selectionEpoch++;
      _stopSafetyRefresh();
    });

    final eventKey = _eventKey;
    final buildSelectionEpoch = _selectionEpoch;
    final tourId = eventKey.tourId.trim();
    if (tourId.isEmpty) return const EventRailGamesState();

    final repository = ref.watch(gameRepositoryProvider);
    final tourPageFuture = _loadInitialTourPage(repository, tourId);
    final roundPageFuture = _loadSelectedRoundWindowOrEmpty(
      repository,
      eventKey,
    );
    final selectedGameFuture = _loadSelectedGameOrEmpty(repository, eventKey);
    final totalCountFuture = _loadTotalCount(repository, tourId);
    final roundCatalogFuture = _loadRoundCatalogOrEmpty(repository, tourId);

    final auxiliaryPagesFuture = Future.wait(<Future<List<Games>>>[
      roundPageFuture,
      selectedGameFuture,
    ]);
    final tourPageResult = await tourPageFuture;
    final auxiliaryPages = await auxiliaryPagesFuture;
    final tourPage = tourPageResult.games;
    final selectedRoundPage = auxiliaryPages[0];
    final selectedGamePage = auxiliaryPages[1];
    final totalCount = await totalCountFuture;
    final roundCatalog = await roundCatalogFuture;
    final nextOffset = tourPage.length;
    final pageCanContinue = tourPage.length >= kEventRailGamesPageSize;
    _canonicalPageIdsByOffset[0] = _gameIds(tourPage);
    if (buildSelectionEpoch == _selectionEpoch) {
      _selectedRoundPageIds = _gameIds(selectedRoundPage);
      _noteSelectedRoundShape(selectedRoundPage);
      _selectedRoundBaselineInitialized = true;
      if (selectedRoundPage.isNotEmpty ||
          eventKey.selectedRoundId.trim().isEmpty) {
        _selectedContextHydratedSelectionEpoch = buildSelectionEpoch;
      }
      _selectedGameSeed =
          selectedGamePage.isEmpty ? null : selectedGamePage.first;
    }

    final initial = EventRailGamesState(
      games: _mergeMetadataPages(<Games>[
        ...selectedGamePage,
        ...selectedRoundPage,
      ], tourPage),
      nextOffset: nextOffset,
      totalCount: totalCount,
      roundCatalog: roundCatalog,
      hasMore:
          tourPageResult.error != null
              ? totalCount == null || totalCount > 0
              : pageCanContinue &&
                  (totalCount == null || nextOffset < totalCount),
      loadMoreError: tourPageResult.error,
    );
    if (!_disposed) {
      _startSafetyRefresh();
      if (_selectionRefreshNeeded && _isActive) {
        _refreshRequested = true;
        scheduleMicrotask(_runRequestedRefresh);
      }
    }
    return initial;
  }

  /// Keeps a mounted background Board tab's cached rail intact while stopping
  /// its periodic REST work. The visible tab refreshes once on reactivation,
  /// then resumes the normal safety cadence.
  void setForeground(bool foreground) {
    if (_disposed || _tabForeground == foreground) return;
    final wasActive = _isActive;
    _tabForeground = foreground;
    _handleActivityTransition(wasActive);
  }

  void _setLifecycleAllowsStreaming(bool allowsStreaming) {
    if (_disposed || _lifecycleAllowsStreaming == allowsStreaming) return;
    final wasActive = _isActive;
    _lifecycleAllowsStreaming = allowsStreaming;
    _handleActivityTransition(wasActive);
  }

  void _handleActivityTransition(bool wasActive) {
    final isActive = _isActive;
    if (wasActive == isActive) return;
    _activityEpoch++;
    if (!isActive) {
      _refreshRequested = false;
      _fullRefreshRequested = false;
      _stopSafetyRefresh();
      final current = state.valueOrNull;
      if (current?.isLoadingMore == true) {
        state = AsyncData(current!.copyWith(isLoadingMore: false));
      }
      return;
    }
    _startSafetyRefresh();
    _refreshRequested = true;
    _fullRefreshRequested = true;
    unawaited(_runRequestedRefresh());
  }

  /// Updates the selected game without replacing the retained canonical
  /// pages for this Board tab and tournament.
  ///
  /// The provider family is intentionally identified only by owner+tour.
  /// Selection is mutable context: navigating within a tournament must not
  /// throw away the cursor and re-download count/first-page metadata.
  void updateSelection(BoardTabEventGamesKey selection) {
    if (_disposed ||
        selection.tourId.trim() != _eventKey.tourId.trim() ||
        selection == _eventKey) {
      return;
    }

    final previousRoundId = _eventKey.selectedRoundId.trim();
    _eventKey = selection;
    _selectionEpoch++;
    if (selection.selectedRoundId.trim() != previousRoundId) {
      _selectedRoundPageIds = const <String>[];
      _selectedRoundRepeatsPairing = false;
      _selectedRoundBaselineInitialized = false;
    }

    final selectedId = selection.selectedGameId.trim();
    final current = state.valueOrNull;
    final alreadyLoaded =
        selectedId.isEmpty ||
        (current?.games.any((game) => game.id == selectedId) ?? false);
    _selectionRefreshNeeded = !alreadyLoaded;
    if (_selectionRefreshNeeded && _isActive) {
      _refreshRequested = true;
      unawaited(_runRequestedRefresh());
    }
  }

  /// Ensures keyboard navigation has a contiguous bounded window on both sides
  /// of the current selection.
  ///
  /// The rail intentionally merges canonical page zero with a selected-round
  /// window. That union can be sparse (for example boards 1-64 plus 468-531).
  /// Before index-based navigation, re-center the one-page round window when
  /// the selected row is absent or touches either edge, so +/-1 cannot jump
  /// across an unloaded gap. The operation stays bounded to one metadata page.
  Future<bool> ensureSelectionWindow() async {
    if (_disposed || !_isActive) return false;
    final selectedId = _eventKey.selectedGameId.trim();
    final roundId = _eventKey.selectedRoundId.trim();
    if (selectedId.isEmpty || roundId.isEmpty) return false;

    final selectedIndex = _selectedRoundPageIds.indexOf(selectedId);
    final hasBothNeighbors =
        selectedIndex > 0 && selectedIndex < _selectedRoundPageIds.length - 1;
    if (hasBothNeighbors) return false;
    if (_selectedContextHydratedSelectionEpoch == _selectionEpoch) return false;

    var attempted = false;
    // One pass may only await an older in-flight selection refresh. Retry once
    // if that request was invalidated by [_selectionEpoch] and therefore did
    // not hydrate the selection navigation is currently anchored to.
    for (var attempt = 0; attempt < 2; attempt++) {
      _selectionRefreshNeeded = true;
      await _refreshSelectedContext();
      attempted = true;
      if (_selectedContextHydratedSelectionEpoch == _selectionEpoch ||
          _disposed ||
          !_isActive) {
        break;
      }
    }
    return attempted;
  }

  /// Proves that the row in [delta]'s direction is genuinely adjacent before
  /// index-based keyboard navigation uses the merged rail.
  ///
  /// A selected-round window is sufficient while the selection has another
  /// board in that same round. At a round edge, load the small round catalog and
  /// only the adjacent round's boundary page. This proves display adjacency
  /// without draining every game in a 1,000-board event. The exceptional
  /// fallback still walks canonical metadata if the round catalog is missing,
  /// preserving navigation rather than guessing.
  Future<bool> ensureNavigationAdjacency(int delta) async {
    if (_disposed || delta == 0) return false;
    final selectedId = _eventKey.selectedGameId.trim();
    if (selectedId.isEmpty) return false;

    // When the rail cannot hydrate (background tab, paused lifecycle), still
    // report success if a neighbor is already present in memory so keyboard /
    // button prev-next can advance without waiting on network work.
    if (!_isActive) {
      return _hasInMemoryDirectionalNeighbor(delta, selectedId: selectedId);
    }

    final pendingNavigation = _navigationHydrationCompletion;
    if (pendingNavigation != null) return pendingNavigation.future;

    await _awaitPendingRailMutation();
    if (_disposed) return false;
    if (!_isActive) {
      return _hasInMemoryDirectionalNeighbor(delta, selectedId: selectedId);
    }

    if (_eventKey.selectedRoundId.trim().isNotEmpty) {
      await ensureSelectionWindow();
      if (_disposed) return false;
      if (!_isActive) {
        return _hasInMemoryDirectionalNeighbor(delta, selectedId: selectedId);
      }

      if (_hasSelectedRoundPageNeighbor(delta, selectedId: selectedId)) {
        return true;
      }
      // The merged rail can already hold a same-round neighbor even when the
      // selected-round page id list is incomplete (e.g. only the tour page
      // seed loaded). Treat that as adjacency so navigation does not demand
      // a network hop for a jump that is already safe in memory.
      if (_hasInMemoryDirectionalNeighbor(delta, selectedId: selectedId)) {
        return true;
      }
    } else if (_hasInMemoryDirectionalNeighbor(delta, selectedId: selectedId)) {
      return true;
    }

    _navigationHydrationInFlight = true;
    final completion = Completer<bool>();
    _navigationHydrationCompletion = completion;
    var result = false;
    try {
      result = await _hydrateAdjacentStageMetadata(delta);
      return result;
    } finally {
      _navigationHydrationInFlight = false;
      _navigationHydrationCompletion = null;
      if (!completion.isCompleted) completion.complete(result);
      if (_refreshRequested && _isActive && !_disposed) {
        scheduleMicrotask(_runRequestedRefresh);
      }
    }
  }

  bool _hasSelectedRoundPageNeighbor(int delta, {required String selectedId}) {
    final roundIndex = _selectedRoundPageIds.indexOf(selectedId);
    if (delta < 0) return roundIndex > 0;
    return roundIndex >= 0 && roundIndex < _selectedRoundPageIds.length - 1;
  }

  /// True when the retained rail metadata already contains a neighbor in
  /// [delta]'s direction for [selectedId], without starting network work.
  bool _hasInMemoryDirectionalNeighbor(
    int delta, {
    required String selectedId,
  }) {
    if (_hasSelectedRoundPageNeighbor(delta, selectedId: selectedId)) {
      return true;
    }
    final games = state.valueOrNull?.games ?? const <TournamentGameSummary>[];
    if (games.isEmpty) return false;

    final selectedRoundId = _eventKey.selectedRoundId.trim();
    final scoped =
        selectedRoundId.isEmpty
            ? games
            : [
              for (final game in games)
                if (game.roundId.trim() == selectedRoundId) game,
            ];
    if (scoped.isEmpty) return false;

    // Prefer board-number order within the round so sparse merge order does
    // not invent a false neighbor across an unloaded gap of board numbers.
    final ordered = List<TournamentGameSummary>.of(scoped)..sort((a, b) {
      final boardA = a.boardNumber ?? 1 << 30;
      final boardB = b.boardNumber ?? 1 << 30;
      final byBoard = boardA.compareTo(boardB);
      if (byBoard != 0) return byBoard;
      return a.id.compareTo(b.id);
    });
    final selectedIndex = ordered.indexWhere(
      (game) => game.id.trim() == selectedId,
    );
    if (selectedIndex < 0) return false;
    if (delta < 0) {
      if (selectedIndex <= 0) return false;
      return _areAdjacentBoards(
        ordered[selectedIndex - 1],
        ordered[selectedIndex],
      );
    }
    if (selectedIndex >= ordered.length - 1) return false;
    return _areAdjacentBoards(
      ordered[selectedIndex],
      ordered[selectedIndex + 1],
    );
  }

  bool _areAdjacentBoards(
    TournamentGameSummary left,
    TournamentGameSummary right,
  ) {
    final leftBoard = left.boardNumber;
    final rightBoard = right.boardNumber;
    if (leftBoard == null || rightBoard == null) {
      // Without board numbers, list adjacency is the best available signal.
      return true;
    }
    return rightBoard - leftBoard == 1;
  }

  Future<void> _awaitPendingRailMutation() async {
    while (!_disposed && _isActive) {
      final load = _loadMoreCompletion;
      if (load != null) {
        await load.future;
        continue;
      }
      final selection = _selectionRefreshCompletion;
      if (selection != null) {
        await selection.future;
        continue;
      }
      final refresh = _refreshCompletion;
      if (refresh != null) {
        await refresh.future;
        continue;
      }
      return;
    }
  }

  /// Headings are presentation-only, so a catalog failure degrades the rail to
  /// row-derived headings instead of failing the whole load. The lightweight
  /// game-repository projection is tried first because it is one small select;
  /// the canonical round repository is the fallback when that projection is
  /// empty or rejected. Without the second read a failed lightweight query
  /// left the rail showing only the rounds present in the seed page (the
  /// Total Chess report where Round 1 never appeared).
  Future<List<EventRailRoundMetadata>> _loadRoundCatalogOrEmpty(
    GameRepository repository,
    String tourId, {
    List<EventRailRoundMetadata> fallback = const <EventRailRoundMetadata>[],
  }) async {
    try {
      final rounds = await repository.getEventRailRoundsByTourId(tourId);
      if (rounds.isNotEmpty) return rounds;
    } catch (_) {
      // Fall through to the canonical repository.
    }
    try {
      final rounds = await ref
          .read(roundRepositoryProvider)
          .getRoundsByTourId(tourId);
      if (rounds.isNotEmpty) {
        return <EventRailRoundMetadata>[
          for (final round in rounds)
            EventRailRoundMetadata(
              id: round.id,
              name: round.name,
              startsAt: round.startsAt,
              createdAt: round.createdAt,
            ),
        ];
      }
    } catch (_) {
      // Keep the caller's retained catalog / row-derived headings.
    }
    return fallback;
  }

  Future<List<Games>> _loadNewestStartedRoundPage(
    GameRepository repository,
    List<EventRailRoundMetadata> catalog,
    List<TournamentGameSummary> loadedGames,
  ) async {
    if (catalog.isEmpty) return const <Games>[];
    try {
      final now = DateTime.now();
      final orderedStages = _orderedNavigationStages(catalog);
      if (orderedStages.every(
        (stage) => _eventRailGenericRoundNumber(stage.name) != null,
      )) {
        orderedStages.sort(
          (a, b) => _eventRailGenericRoundNumber(
            b.name,
          )!.compareTo(_eventRailGenericRoundNumber(a.name)!),
        );
      }
      final publishCutoff = now.add(_eventRailRoundPublishLeadWindow);
      final startedStages = orderedStages
          .where(
            (stage) =>
                stage.startsAt == null ||
                !stage.startsAt!.isAfter(publishCutoff),
          )
          .toList(growable: false);
      if (startedStages.isEmpty) return const <Games>[];

      final loadedRoundIds = <String>{
        for (final game in loadedGames)
          if (game.roundId.trim().isNotEmpty) game.roundId.trim(),
      };
      final newestLoadedIndex = startedStages.indexWhere(
        (stage) => stage.roundIds.any(loadedRoundIds.contains),
      );
      _EventRailNavigationStage? newest;
      if (newestLoadedIndex > 0) {
        newest = await _findNewestStageWithGames(
          repository,
          startedStages.take(newestLoadedIndex).toList(growable: false),
        );
      }
      if (newest == null && newestLoadedIndex >= 0) {
        newest = startedStages[newestLoadedIndex];
      }
      newest ??= await _findNewestStageWithGames(repository, startedStages);
      if (newest == null) return const <Games>[];

      final newestRoundIds = newest.roundIds.toSet();
      final loadedCount =
          <String>{
            for (final game in loadedGames)
              if (newestRoundIds.contains(game.roundId.trim()) &&
                  game.id.trim().isNotEmpty)
                game.id.trim(),
          }.length;
      final serverCount = await repository.countEventRailGamesByRoundIds(
        newest.roundIds,
      );
      if (serverCount <= loadedCount) return const <Games>[];
      final offset =
          (loadedCount ~/ kEventRailGamesPageSize) * kEventRailGamesPageSize;
      return await repository.getEventRailGamesByRoundIds(
        newest.roundIds,
        limit: kEventRailGamesPageSize,
        offset: offset,
      );
    } catch (_) {
      // This probe only fills a newer round that lies outside retained pages.
      // A transient failure must not block the normal clock/result refresh.
      return const <Games>[];
    }
  }

  Future<_EventRailNavigationStage?> _findNewestStageWithGames(
    GameRepository repository,
    List<_EventRailNavigationStage> candidates,
  ) async {
    if (candidates.isEmpty) return null;
    if (candidates.length == 1) {
      final count = await repository.countEventRailGamesByRoundIds(
        candidates.single.roundIds,
      );
      return count > 0 ? candidates.single : null;
    }

    final split = (candidates.length + 1) ~/ 2;
    final newer = candidates.sublist(0, split);
    final newerCount = await repository.countEventRailGamesByRoundIds(<String>[
      for (final stage in newer) ...stage.roundIds,
    ]);
    if (newerCount > 0) {
      return _findNewestStageWithGames(repository, newer);
    }
    return _findNewestStageWithGames(repository, candidates.sublist(split));
  }

  Future<bool> _hydrateAdjacentStageMetadata(int delta) async {
    final repository = ref.read(gameRepositoryProvider);
    final tourId = _eventKey.tourId.trim();
    final selectedRoundId = _eventKey.selectedRoundId.trim();
    if (tourId.isEmpty || selectedRoundId.isEmpty) return false;

    try {
      // Always refresh this catalog at a round edge. Live broadcasts can append
      // rounds while a Board tab remains retained for hours.
      final catalog = await repository.getEventRailRoundsByTourId(tourId);
      if (_disposed || !_isActive) return false;
      final stages = _orderedNavigationStages(catalog);
      final currentIndex = stages.indexWhere(
        (stage) => stage.roundIds.contains(selectedRoundId),
      );
      if (currentIndex < 0) {
        return await _hydrateCanonicalNavigationFallback(
          selectedId: _eventKey.selectedGameId,
        );
      }

      final currentStage = stages[currentIndex];
      var question = ++_question;
      final currentRows = await _loadNavigationStage(
        repository,
        currentStage,
        // A multi-round knockout stage still needs its complete lightweight
        // matchup ordering. For a normal one-round stage, load only the
        // boundary in the direction of the selected row. This proves whether
        // a same-round neighbor exists before crossing into another stage.
        boundaryDelta: currentStage.roundIds.length > 1 ? null : -delta,
      );
      if (_disposed || !_isActive) return false;
      _mergeNavigationMetadata(question, currentRows);
      if (_rowsContainDirectionalNeighbor(
        currentRows,
        selectedId: _eventKey.selectedGameId,
        delta: delta,
      )) {
        return true;
      }

      var targetIndex = currentIndex + (delta < 0 ? -1 : 1);
      while (targetIndex >= 0 && targetIndex < stages.length) {
        question = ++_question;
        final rows = await _loadNavigationStage(
          repository,
          stages[targetIndex],
          boundaryDelta: delta,
        );
        if (_disposed || !_isActive) return false;
        _mergeNavigationMetadata(question, rows);
        if (_containsRepresentableGame(rows)) return true;
        targetIndex += delta < 0 ? -1 : 1;
      }

      // Reaching the catalog edge is an exact no-op. Returning false stops the
      // caller from waking unrelated canonical pages after the final board.
      return false;
    } catch (_) {
      return _hydrateCanonicalNavigationFallback(
        selectedId: _eventKey.selectedGameId,
      );
    }
  }

  Future<List<Games>> _loadNavigationStage(
    GameRepository repository,
    _EventRailNavigationStage stage, {
    required int? boundaryDelta,
  }) async {
    final roundIds = stage.roundIds;
    final count = await repository.countEventRailGamesByRoundIds(roundIds);
    if (count <= 0) return const <Games>[];

    // A named knockout stage can span game-1/game-2/tiebreak DB rounds. Its
    // exact matchup ordering depends on all of those lightweight rows, so load
    // that stage only. Plain rounds need just the entering boundary page.
    final loadWholeStage = roundIds.length > 1 || boundaryDelta == null;
    if (!loadWholeStage) {
      final offset =
          boundaryDelta < 0 ? math.max(0, count - kEventRailGamesPageSize) : 0;
      return repository.getEventRailGamesByRoundIds(
        roundIds,
        limit: kEventRailGamesPageSize,
        offset: offset,
      );
    }

    final rows = <Games>[];
    for (var offset = 0; offset < count; offset += kEventRailGamesPageSize) {
      rows.addAll(
        await repository.getEventRailGamesByRoundIds(
          roundIds,
          limit: kEventRailGamesPageSize,
          offset: offset,
        ),
      );
      if (_disposed || !_isActive) return const <Games>[];
    }
    return rows;
  }

  void _mergeNavigationMetadata(int question, List<Games> rows) {
    if (rows.isEmpty) return;
    final current = state.valueOrNull;
    if (current == null || current.isLoadingMore) return;
    final games = _mergeSelectedContextMetadata(
      current.games,
      _onlyNewer(question, rows),
    );
    if (!_eventRailGameListsEqual(current.games, games)) {
      state = AsyncData(current.copyWith(games: games));
    }
  }

  Future<bool> _hydrateCanonicalNavigationFallback({
    required String selectedId,
  }) async {
    while (state.valueOrNull?.hasMore == true) {
      final previousOffset = state.valueOrNull?.nextOffset;
      if (!await _loadMorePage(forNavigation: true)) return false;
      final current = state.valueOrNull;
      if (current == null ||
          (current.hasMore && current.nextOffset == previousOffset)) {
        return false;
      }
    }
    return _canonicalPageIdsByOffset.values.any(
      (ids) => ids.contains(selectedId.trim()),
    );
  }

  Future<void> _runRequestedRefresh() async {
    if (_disposed ||
        !_isActive ||
        !_refreshRequested ||
        _refreshInFlight ||
        _selectionRefreshInFlight ||
        _navigationHydrationInFlight ||
        state.valueOrNull?.isLoadingMore == true) {
      return;
    }

    _refreshRequested = false;
    final shouldRefreshAllMetadata = _fullRefreshRequested;
    _fullRefreshRequested = false;

    if (_selectionRefreshNeeded) {
      await _refreshSelectedContext();
    }
    if (_disposed || !_isActive) return;

    final currentAfterSelection = state.valueOrNull;
    if (currentAfterSelection?.loadMoreError != null &&
        currentAfterSelection?.hasMore == true) {
      await loadMore();
    }
    if (_disposed || !_isActive || !shouldRefreshAllMetadata) return;
    await refreshLoadedMetadata();
  }

  Future<void> _refreshSelectedContext() async {
    if (_selectionRefreshInFlight) {
      await _selectionRefreshCompletion?.future;
      return;
    }
    final initial = state.valueOrNull;
    if (initial == null || initial.isLoadingMore || _disposed || !_isActive) {
      return;
    }

    _selectionRefreshInFlight = true;
    final question = ++_question;
    final completion = Completer<void>();
    _selectionRefreshCompletion = completion;
    final eventKey = _eventKey;
    final activityEpoch = _activityEpoch;
    final selectionEpoch = _selectionEpoch;
    try {
      final repository = ref.read(gameRepositoryProvider);
      final pages = await Future.wait(<Future<List<Games>>>[
        _loadSelectedRoundWindowOrEmpty(repository, eventKey),
        _loadSelectedGameOrEmpty(repository, eventKey),
      ]);
      if (_disposed ||
          !_isActive ||
          activityEpoch != _activityEpoch ||
          selectionEpoch != _selectionEpoch) {
        return;
      }

      final latest = state.valueOrNull;
      if (latest == null || latest.isLoadingMore) return;
      final roundPage = pages[0];
      final selectedPage = pages[1];
      if (selectedPage.isNotEmpty) _selectedGameSeed = selectedPage.first;
      if (roundPage.isNotEmpty || eventKey.selectedRoundId.trim().isEmpty) {
        _selectedRoundPageIds = _gameIds(roundPage);
        _noteSelectedRoundShape(roundPage);
        _selectedRoundBaselineInitialized = true;
        _selectedContextHydratedSelectionEpoch = selectionEpoch;
      }
      final games = _mergeSelectedContextMetadata(
        latest.games,
        _onlyNewer(question, <Games>[...selectedPage, ...roundPage]),
      );
      final selectedId = eventKey.selectedGameId.trim();
      _selectionRefreshNeeded =
          selectedId.isNotEmpty && !games.any((game) => game.id == selectedId);
      if (!_eventRailGameListsEqual(latest.games, games)) {
        state = AsyncData(latest.copyWith(games: games));
      }
    } finally {
      _selectionRefreshInFlight = false;
      _selectionRefreshCompletion = null;
      if (!completion.isCompleted) completion.complete();
      if (_refreshRequested && _isActive && !_disposed) {
        scheduleMicrotask(_runRequestedRefresh);
      }
    }
  }

  Future<bool> loadMore() => _loadMorePage();

  Future<bool> _loadMorePage({bool forNavigation = false}) async {
    final pending = _loadMoreCompletion;
    if (pending != null) return pending.future;
    final current = state.valueOrNull;
    if (current == null ||
        current.isLoadingMore ||
        !current.hasMore ||
        _refreshInFlight ||
        _selectionRefreshInFlight ||
        (_navigationHydrationInFlight && !forNavigation) ||
        !_isActive ||
        _disposed) {
      return false;
    }

    final question = ++_question;
    final completion = Completer<bool>();
    _loadMoreCompletion = completion;
    var result = false;
    state = AsyncData(
      current.copyWith(isLoadingMore: true, clearLoadMoreError: true),
    );
    final activityEpoch = _activityEpoch;

    try {
      final repository = ref.read(gameRepositoryProvider);
      final tourId = _eventKey.tourId.trim();
      final page = await repository.getEventRailGamesByTourId(
        tourId,
        limit: kEventRailGamesPageSize,
        offset: current.nextOffset,
      );
      if (_disposed || !_isActive || activityEpoch != _activityEpoch) {
        return false;
      }
      // A round opened meanwhile has put its games here.
      final latest = state.valueOrNull ?? current;
      final nextOffset = current.nextOffset + page.length;
      final pageCanContinue = page.length >= kEventRailGamesPageSize;
      final hasMore =
          pageCanContinue &&
          (current.totalCount == null || nextOffset < current.totalCount!);
      var games = _mergeMetadataPages(
        const <Games>[],
        _onlyNewer(question, page),
        existing: latest.games,
      );
      _rememberSelectedGameSeed(page);
      _canonicalPageIdsByOffset[current.nextOffset] = _gameIds(page);
      if (!hasMore) {
        _canonicalPageIdsByOffset.removeWhere(
          (offset, _) => offset >= nextOffset,
        );
        games = _retainAuthoritativeCompletedCursorRows(games);
      }
      final populatedRoundIds = <String>{
        for (final game in games)
          if (game.roundId.trim().isNotEmpty) game.roundId.trim(),
      };
      // Everything else is carried forward. Dropping the round catalog here
      // made the rail fall back to headings derived from loaded rows: rounds
      // vanished and the order reshuffled mid-scroll.
      state = AsyncData(
        latest.copyWith(
          games: games,
          nextOffset: nextOffset,
          hasMore: hasMore,
          isLoadingMore: false,
          clearLoadMoreError: true,
          failedRoundIds: latest.failedRoundIds.difference(populatedRoundIds),
          watchedEmptyRoundIds: latest.watchedEmptyRoundIds.difference(
            populatedRoundIds,
          ),
        ),
      );
      result = true;
      return result;
    } catch (error) {
      if (_disposed || !_isActive || activityEpoch != _activityEpoch) {
        return result;
      }
      state = AsyncData(
        (state.valueOrNull ?? current).copyWith(
          isLoadingMore: false,
          loadMoreError: error.toString().replaceFirst('Exception: ', ''),
        ),
      );
      return result;
    } finally {
      _loadMoreCompletion = null;
      if (!completion.isCompleted) completion.complete(result);
      if (_refreshRequested && _isActive && !_disposed) {
        scheduleMicrotask(_runRequestedRefresh);
      }
    }
  }

  /// The rounds that are open in the list, told after every build of it.
  ///
  /// An open round is read to its last board. Until its games are over it is
  /// read again with about every sixth safety refresh, and at once when
  /// the event has another number of games than at its last reading.
  void setOpenRounds(Set<String> roundIds) {
    final current = _disposed ? null : state.valueOrNull;
    if (current == null) return;
    final opened = roundIds.difference(_openRoundIds);
    final total = current.totalCount;
    for (final id in opened) {
      _pausedUntil.remove(id);
      // A finished round can have got a late game as well.
      if (total == null || _lastReading[id]?.total != total) {
        _lastReading.remove(id);
      }
    }
    _openRoundIds = roundIds;
    final waiting = _waitingRounds(current);
    final failed = current.failedRoundIds.difference(opened);
    if (!setEquals(waiting, current.watchedEmptyRoundIds) ||
        !setEquals(failed, current.failedRoundIds)) {
      state = AsyncData(
        current.copyWith(watchedEmptyRoundIds: waiting, failedRoundIds: failed),
      );
    }
    unawaited(_readOpenRounds());
  }

  /// The open rounds the server has no games for, which are watched at the
  /// live pace. Not a tiebreak nobody needed, under a heading with games.
  Set<String> _waitingRounds(EventRailGamesState state) {
    final here = {for (final game in state.games) game.roundId.trim()};
    return {
      for (final stage in _orderedNavigationStages(state.roundCatalog))
        if (!stage.roundIds.any(here.contains))
          for (final id in stage.roundIds)
            if (_openRoundIds.contains(id) && _lastReading.containsKey(id)) id,
    };
  }

  /// Retry or Refresh was pressed for a round without games.
  Future<void> rereadRounds(Iterable<String> roundIds) async {
    final current = _disposed ? null : state.valueOrNull;
    if (current == null) return;
    roundIds.forEach(_lastReading.remove);
    roundIds.forEach(_pausedUntil.remove);
    state = AsyncData(
      current.copyWith(
        failedRoundIds: current.failedRoundIds.difference(roundIds.toSet()),
      ),
    );
    await _readOpenRounds();
  }

  Future<void> _readOpenRounds() async {
    if (_disposed) return;
    final before = state.valueOrNull;
    if (before == null) return;
    final here = <String>{};
    final unfinished = <String>{};
    for (final game in before.games) {
      here.add(game.roundId.trim());
      if (!game.status.isFinished) unfinished.add(game.roundId.trim());
    }
    bool isTime(String id) =>
        _refreshes >= (_lastReading[id]?.next ?? _refreshes + 1);
    bool isDue(String id) {
      if (_readingRoundIds.contains(id)) return false;
      if (_refreshes < (_pausedUntil[id] ?? 0)) return false;
      final isOpen = _openRoundIds.contains(id);
      final last = _lastReading[id];
      if (last == null) return isOpen && (!here.contains(id) || before.hasMore);
      final hasGrown = isOpen && last.total != before.totalCount;
      // Also when it is closed by now: the rail would refresh at the live pace
      // for good, waiting for results that nobody asks for.
      if (unfinished.contains(id)) return isTime(id) || hasGrown;
      return isOpen && !here.contains(id) && (isTime(id) || hasGrown);
    }

    final ids = {..._openRoundIds, ..._lastReading.keys}.where(isDue).toSet();
    if (ids.isEmpty) return;
    final buildEpoch = _buildEpoch;
    bool gone() => _disposed || buildEpoch != _buildEpoch;
    final question = ++_question;
    // New pairings make all readers of an event ask in the same few seconds.
    // Their next turns are spread over half a minute, and stay apart.
    final turn = _refreshes + _refreshesPerReading;
    final next =
        ids.every(isTime)
            ? turn - 1 + _random.nextInt(3)
            : turn + _random.nextInt(6);
    // The count as it is now: more games can come before the reading ends.
    final reading = (total: before.totalCount, next: next);
    _readingRoundIds.addAll(ids);
    // One that says "no games" or "Retry" keeps saying so meanwhile.
    final unknown = {
      for (final id in ids)
        if (!here.contains(id) &&
            !_lastReading.containsKey(id) &&
            !before.failedRoundIds.contains(id))
          id,
    };
    if (unknown.isNotEmpty) {
      state = AsyncData(
        before.copyWith(loadingRoundIds: before.loadingRoundIds.union(unknown)),
      );
    }
    try {
      final repository = ref.read(gameRepositoryProvider);
      final rows = <Games>[];
      while (true) {
        final page = await repository
            .getEventRailGamesByRoundIds(
              ids.toList(),
              limit: _roundReadingPageSize,
              offset: rows.length,
            )
            .timeout(_roundReadingTimeout);
        if (gone()) return;
        rows.addAll(page);
        if (page.length < _roundReadingPageSize) break;
      }
      final latest = state.valueOrNull;
      if (latest == null) return;
      final answered = _gameIds(rows).toSet();
      // One answer holds all the games of the round: any other one is gone.
      // Between two pages a game can move, and be missed.
      bool isGone(TournamentGameSummary game) =>
          rows.length < _roundReadingPageSize &&
          ids.contains(game.roundId.trim()) &&
          !answered.contains(game.id.trim()) &&
          (_answeredQuestion[game.id.trim()] ?? 0) <= question &&
          game.id.trim() != _eventKey.selectedGameId.trim();
      for (final id in ids) {
        _lastReading[id] = reading;
        _pausedUntil.remove(id);
      }
      final read = latest.copyWith(
        games: _mergeMetadataPages(
          _onlyNewer(question, rows),
          const <Games>[],
          existing: [
            for (final game in latest.games)
              if (!isGone(game)) game,
          ],
        ),
        loadingRoundIds: latest.loadingRoundIds.difference(ids),
        failedRoundIds: latest.failedRoundIds.difference(ids),
      );
      final waiting = _waitingRounds(read);
      state = AsyncData(read.copyWith(watchedEmptyRoundIds: waiting));
      // A round just found empty is watched at the live pace from now on.
      if (!latest.watchedEmptyRoundIds.containsAll(waiting) && _isActive) {
        _startSafetyRefresh();
      }
    } catch (_) {
      final latest = gone() ? null : state.valueOrNull;
      if (latest != null) {
        for (final id in ids) {
          _pausedUntil[id] = next;
        }
        state = AsyncData(
          latest.copyWith(
            loadingRoundIds: latest.loadingRoundIds.difference(ids),
            failedRoundIds: latest.failedRoundIds.union(ids),
          ),
        );
      }
    } finally {
      if (!gone()) _readingRoundIds.removeAll(ids);
    }
  }

  /// Its games did not come with the pages of the event, so those cannot say
  /// that one is gone.
  bool _isReadByItself(String roundId) =>
      _readingRoundIds.contains(roundId) || _lastReading.containsKey(roundId);

  /// [rows] without the games that a later question has answered already.
  List<Games> _onlyNewer(int question, List<Games> rows) {
    final newer = <Games>[];
    for (final row in rows) {
      final id = row.id.trim();
      if ((_answeredQuestion[id] ?? 0) > question) continue;
      _answeredQuestion[id] = question;
      newer.add(row);
    }
    return newer;
  }

  /// Refreshes the first lightweight canonical page, one rotating loaded
  /// page, the selected-round window, and the exact count.
  ///
  /// This replaces the former full-tour safety poll for For You boards. A
  /// changed count or page boundary atomically resets the lightweight cursor,
  /// preventing mutable offset pages from skipping or retaining games. Stable
  /// refreshes keep later pages in memory and never download PGNs.
  Future<bool> refreshLoadedMetadata() async {
    final pending = _refreshCompletion;
    if (pending != null) return pending.future;
    final before = state.valueOrNull;
    if (before == null ||
        before.isLoadingMore ||
        _refreshInFlight ||
        _selectionRefreshInFlight ||
        _navigationHydrationInFlight ||
        !_isActive ||
        _disposed) {
      return false;
    }

    final eventKey = _eventKey;
    final activityEpoch = _activityEpoch;
    final selectionEpoch = _selectionEpoch;
    final tourId = eventKey.tourId.trim();
    if (tourId.isEmpty) return false;

    _refreshInFlight = true;
    final question = ++_question;
    final completion = Completer<bool>();
    _refreshCompletion = completion;
    var result = false;
    try {
      final repository = ref.read(gameRepositoryProvider);
      final roundCatalogFuture = _loadRoundCatalogOrEmpty(
        repository,
        tourId,
        fallback: before.roundCatalog,
      );
      final newestStartedRoundFuture = roundCatalogFuture.then(
        (catalog) =>
            _loadNewestStartedRoundPage(repository, catalog, before.games),
      );
      final canonicalFuture = repository.getEventRailGamesByTourId(
        tourId,
        limit: kEventRailGamesPageSize,
        offset: 0,
      );
      final sampledPageOffset = _safetyPageOffset(before.nextOffset);
      final sampledPageFuture =
          sampledPageOffset == null
              ? Future<List<Games>>.value(const <Games>[])
              : repository.getEventRailGamesByTourId(
                tourId,
                limit: kEventRailGamesPageSize,
                offset: sampledPageOffset,
              );
      final roundFuture = _loadSelectedRoundWindowStrict(repository, eventKey);
      final totalCountFuture = _loadTotalCount(repository, tourId);
      final pages = await Future.wait(<Future<List<Games>>>[
        canonicalFuture,
        roundFuture,
        sampledPageFuture,
      ]);
      final canonicalGames = pages[0];
      final selectedRoundGames = pages[1];
      final sampledPageGames = pages[2];
      final newestStartedRoundGames = await newestStartedRoundFuture;
      final roundCatalog = await roundCatalogFuture;
      final fetchedTotalCount = await totalCountFuture;
      if (_disposed ||
          !_isActive ||
          activityEpoch != _activityEpoch ||
          selectionEpoch != _selectionEpoch) {
        return false;
      }
      // Rounds opened while this was running have their games, or their
      // "loading", in the newest state only.
      final current = state.valueOrNull ?? before;
      final totalCount = fetchedTotalCount ?? current.totalCount;
      final canonicalFirstPageIds = _gameIds(canonicalGames);
      final selectedRoundPageIds = _gameIds(selectedRoundGames);
      final sampledPageIds = _gameIds(sampledPageGames);
      final newestStartedRoundIds = _gameIds(newestStartedRoundGames);
      final gameSetChanged =
          !listEquals(
            canonicalFirstPageIds,
            _canonicalPageIdsByOffset[0] ?? const <String>[],
          ) ||
          (_selectedRoundBaselineInitialized &&
              !listEquals(selectedRoundPageIds, _selectedRoundPageIds)) ||
          (sampledPageOffset != null &&
              !listEquals(
                sampledPageIds,
                _canonicalPageIdsByOffset[sampledPageOffset] ??
                    const <String>[],
              )) ||
          (fetchedTotalCount != null &&
              current.totalCount != null &&
              fetchedTotalCount != current.totalCount) ||
          (fetchedTotalCount != null &&
              current.totalCount == null &&
              current.nextOffset > kEventRailGamesPageSize) ||
          (totalCount != null && current.nextOffset > totalCount);
      final nextOffset =
          gameSetChanged ? canonicalGames.length : current.nextOffset;
      final pageCanContinue = canonicalGames.length >= kEventRailGamesPageSize;
      _rememberSelectedGameSeed(<Games>[
        ...canonicalGames,
        ...selectedRoundGames,
        ...sampledPageGames,
        ...newestStartedRoundGames,
      ]);
      final resetHasMore =
          pageCanContinue && (totalCount == null || nextOffset < totalCount);
      var refreshedGames =
          gameSetChanged
              ? _resetCursorMetadataPreservingLoaded(
                existing: current.games,
                selectedRoundPage: <Games>[
                  // Only when it is missing: it can be older than its row.
                  if (_selectedGameSeed case final seed?
                      when !current.games.any((game) => game.id == seed.id))
                    seed,
                  ..._onlyNewer(question, selectedRoundGames),
                ],
                canonicalPage: _onlyNewer(question, canonicalGames),
              )
              : _overlayRefreshedMetadata(
                existing: current.games,
                selectedRoundPage: _onlyNewer(question, selectedRoundGames),
                refreshedTourPages: _onlyNewer(question, <Games>[
                  ...canonicalGames,
                  ...sampledPageGames,
                ]),
              );
      refreshedGames = _mergeMetadataPages(
        _onlyNewer(question, newestStartedRoundGames),
        const <Games>[],
        existing: refreshedGames,
      );
      if (gameSetChanged && !resetHasMore) {
        final preservedRequestedIds = <String>{
          ...newestStartedRoundIds,
          for (final game in refreshedGames)
            if (_isReadByItself(game.roundId.trim()) &&
                game.id.trim().isNotEmpty)
              game.id.trim(),
        };
        refreshedGames = _retainAuthoritativeRows(
          refreshedGames,
          canonicalIds: canonicalFirstPageIds.toSet(),
          selectedRoundIds: selectedRoundPageIds.toSet(),
          selectedGameId: _eventKey.selectedGameId.trim(),
          preservedIds: preservedRequestedIds,
        );
      }
      final populatedRoundIds = <String>{
        for (final game in refreshedGames)
          if (game.roundId.trim().isNotEmpty) game.roundId.trim(),
      };
      final refreshedWatchedEmpty = Set<String>.unmodifiable(
        current.watchedEmptyRoundIds.difference(populatedRoundIds),
      );
      final refreshedFailed = Set<String>.unmodifiable(
        current.failedRoundIds.difference(populatedRoundIds),
      );
      final refreshed = EventRailGamesState(
        games: refreshedGames,
        nextOffset: nextOffset,
        totalCount: totalCount,
        // Discover appended rounds even when the retained game pages are stable.
        roundCatalog: roundCatalog,
        loadingRoundIds: current.loadingRoundIds,
        failedRoundIds: refreshedFailed,
        watchedEmptyRoundIds: refreshedWatchedEmpty,
        hasMore:
            gameSetChanged
                ? resetHasMore
                : totalCount == null
                ? current.hasMore
                : nextOffset < totalCount,
      );
      if (gameSetChanged) {
        // Retain old page membership while the reset cursor re-downloads it.
        // Those rows stay represented in the rail instead of blinking away;
        // [loadMore] reconciles the complete authoritative id set once it
        // reaches the new end of the event.
        _canonicalPageIdsByOffset[0] = canonicalFirstPageIds;
        _nextSafetyPageOffset = kEventRailGamesPageSize;
      } else {
        _canonicalPageIdsByOffset[0] = canonicalFirstPageIds;
        if (sampledPageOffset != null) {
          _canonicalPageIdsByOffset[sampledPageOffset] = sampledPageIds;
          _advanceSafetyPageOffset(
            sampledPageOffset: sampledPageOffset,
            nextOffset: current.nextOffset,
          );
        }
      }
      _selectedRoundPageIds = selectedRoundPageIds;
      _noteSelectedRoundShape(selectedRoundGames);
      _selectedRoundBaselineInitialized = true;
      if (!_eventRailStatesEqual(current, refreshed)) {
        state = AsyncData(refreshed);
      }
      _refreshes++;
      unawaited(_readOpenRounds());
      result = true;
      return result;
    } catch (_) {
      // Realtime continues to own visible rows. A failed safety refresh keeps
      // the last complete atomic page instead of blanking or partially
      // replacing the rail.
      return result;
    } finally {
      _refreshInFlight = false;
      _refreshCompletion = null;
      if (!completion.isCompleted) completion.complete(result);
      if (_refreshRequested && _isActive && !_disposed) {
        scheduleMicrotask(_runRequestedRefresh);
      }
    }
  }

  void _startSafetyRefresh() {
    _stopSafetyRefresh();
    if (!_isActive || _disposed) return;
    _scheduleSafetyRefresh();
  }

  /// One tick at a time, so each wait follows what the rail holds: the live
  /// cadence while a game is played or a round is starting, the quiet one
  /// otherwise.
  void _scheduleSafetyRefresh() {
    final interval = eventRailSafetyRefreshInterval(
      state.valueOrNull,
      now: DateTime.now(),
      matchPlayRound: _selectedRoundRepeatsPairing,
    );
    _safetyRefreshTimer = Timer(interval, () {
      if (!_isActive || _disposed) return;
      _scheduleSafetyRefresh();
      final current = state.valueOrNull;
      if (_selectionRefreshNeeded || current?.loadMoreError != null) {
        _refreshRequested = true;
        unawaited(_runRequestedRefresh());
        return;
      }
      if (_roundIsUnchanged()) {
        _refreshes++;
        unawaited(_readOpenRounds());
        return;
      }
      unawaited(refreshLoadedMetadata());
    });
  }

  /// Whether the reading all pages share says that a refresh, five or six
  /// questions to the database, would find the selected round as it was. The
  /// cards take positions and clocks from that reading anyway.
  bool _roundIsUnchanged() {
    final current = state.valueOrNull;
    final news =
        current != null &&
                !_selectedRoundRepeatsPairing &&
                current.loadingRoundIds.isEmpty &&
                current.watchedEmptyRoundIds.isEmpty &&
                ref.exists(liveRoundRowsProvider)
            ? eventRailRoundNews(
              ref
                  .read(liveRoundRowsProvider)
                  .answerOf(_eventKey.selectedRoundId.trim()),
            )
            : null;
    if (news != null &&
        setEquals(news, _roundNews) &&
        _refreshesSpared < _refreshesSparedAtMost) {
      _refreshesSpared++;
      return true;
    }
    _roundNews = news;
    _refreshesSpared = 0;
    return false;
  }

  void _stopSafetyRefresh() {
    _safetyRefreshTimer?.cancel();
    _safetyRefreshTimer = null;
  }

  @visibleForTesting
  bool get safetyRefreshScheduled => _safetyRefreshTimer?.isActive ?? false;

  int? _safetyPageOffset(int nextOffset) {
    if (nextOffset <= kEventRailGamesPageSize) return null;
    if (_nextSafetyPageOffset >= nextOffset) {
      return kEventRailGamesPageSize;
    }
    return _nextSafetyPageOffset;
  }

  void _advanceSafetyPageOffset({
    required int sampledPageOffset,
    required int nextOffset,
  }) {
    final followingOffset = sampledPageOffset + kEventRailGamesPageSize;
    _nextSafetyPageOffset =
        followingOffset < nextOffset
            ? followingOffset
            : kEventRailGamesPageSize;
  }

  Future<List<Games>> _loadSelectedRoundWindowOrEmpty(
    GameRepository repository,
    BoardTabEventGamesKey key,
  ) async {
    try {
      return await _loadSelectedRoundWindowStrict(repository, key);
    } catch (_) {
      // The selected game remains present in the Board tab's fallback seed;
      // an auxiliary initial-window failure must not discard the tour page.
      return const <Games>[];
    }
  }

  Future<({List<Games> games, String? error})> _loadInitialTourPage(
    GameRepository repository,
    String tourId,
  ) async {
    try {
      return (
        games: await repository.getEventRailGamesByTourId(
          tourId,
          limit: kEventRailGamesPageSize,
          offset: 0,
        ),
        error: null,
      );
    } catch (error) {
      return (
        games: const <Games>[],
        error: error.toString().replaceFirst('Exception: ', ''),
      );
    }
  }

  Future<List<Games>> _loadSelectedGameOrEmpty(
    GameRepository repository,
    BoardTabEventGamesKey key,
  ) async {
    final gameId = key.selectedGameId.trim();
    if (gameId.isEmpty) return const <Games>[];
    try {
      return <Games>[await repository.getEventRailGameById(gameId)];
    } catch (_) {
      // The Board args already retain the tapped row as a fallback. A failed
      // exact metadata lookup must not block the atomic tour/round page.
      return const <Games>[];
    }
  }

  void _rememberSelectedGameSeed(Iterable<Games> games) {
    final selectedId = _eventKey.selectedGameId.trim();
    if (selectedId.isEmpty) return;
    for (final game in games) {
      if (game.id.trim() == selectedId) {
        _selectedGameSeed = game;
        return;
      }
    }
  }

  List<TournamentGameSummary> _retainAuthoritativeCompletedCursorRows(
    List<TournamentGameSummary> games,
  ) {
    final canonicalIds = <String>{
      for (final ids in _canonicalPageIdsByOffset.values) ...ids,
    };
    return _retainAuthoritativeRows(
      games,
      canonicalIds: canonicalIds,
      selectedRoundIds: _selectedRoundPageIds.toSet(),
      selectedGameId: _eventKey.selectedGameId.trim(),
      // A round published after these pages were counted.
      preservedIds: {
        for (final game in games)
          if (_isReadByItself(game.roundId.trim())) game.id.trim(),
      },
    );
  }

  Future<List<Games>> _loadSelectedRoundWindowStrict(
    GameRepository repository,
    BoardTabEventGamesKey key,
  ) async {
    final roundId = key.selectedRoundId.trim();
    if (roundId.isEmpty) return const <Games>[];

    final selectedId = key.selectedGameId.trim();
    final selectedIndex =
        selectedId.isEmpty
            ? math.max(0, (key.selectedBoardNumber ?? 1) - 1)
            : await repository.countEventRailGamesBeforeSelectedInRound(
              roundId: roundId,
              selectedGameId: selectedId,
              selectedBoardNumber: key.selectedBoardNumber,
            );
    if (_selectedRoundRepeatsPairing &&
        selectedIndex < kEventRailMatchPlayRoundLimit) {
      return repository.getEventRailGamesByRoundId(
        roundId,
        limit: kEventRailMatchPlayRoundLimit,
        offset: 0,
      );
    }
    final offset = math.max(0, selectedIndex - kEventRailGamesPageSize ~/ 2);
    return repository.getEventRailGamesByRoundId(
      roundId,
      limit: kEventRailGamesPageSize,
      offset: offset,
    );
  }

  /// Widens the next selected-round read once the round's rows repeat a
  /// pairing. Only rows of the selected round count: a stray row of another
  /// round in [rows] cannot switch it on.
  void _noteSelectedRoundShape(List<Games> rows) {
    if (_selectedRoundRepeatsPairing || rows.isEmpty) return;
    final roundId = _eventKey.selectedRoundId.trim();
    if (roundId.isEmpty) return;
    _selectedRoundRepeatsPairing = mayHoldMatchPlayPairs<Games>(
      rows.where((game) => game.roundId.trim() == roundId),
      (game) {
        final players = game.players ?? const <Player>[];
        final white = players.isNotEmpty ? players.first : null;
        final black = players.length >= 2 ? players[1] : null;
        return (
          roundId: game.roundId,
          white: white?.name ?? '',
          black: black?.name ?? '',
          whiteFideId: white?.fideId,
          blackFideId: black?.fideId,
        );
      },
    );
  }

  Future<int?> _loadTotalCount(GameRepository repository, String tourId) async {
    try {
      return await repository.countGamesByTourId(tourId);
    } catch (_) {
      // Pagination remains correct using the page-length fallback. A failed
      // count must not hide the already available selected-game rail seed.
      return null;
    }
  }
}

@immutable
class _EventRailNavigationStage {
  const _EventRailNavigationStage({
    required this.name,
    required this.roundIds,
    required this.startsAt,
    required this.createdAt,
  });

  final String name;
  final List<String> roundIds;
  final DateTime? startsAt;
  final DateTime? createdAt;
}

int? _eventRailGenericRoundNumber(String name) {
  final match = RegExp(
    r'^round\s+(\d+)$',
    caseSensitive: false,
  ).firstMatch(name.trim());
  return match == null ? null : int.tryParse(match.group(1)!);
}

List<_EventRailNavigationStage> _orderedNavigationStages(
  List<EventRailRoundMetadata> catalog,
) {
  final grouped = <String, List<EventRailRoundMetadata>>{};
  for (final round in catalog) {
    final id = round.id.trim();
    if (id.isEmpty) continue;
    final name = round.name.trim();
    final key =
        name.isEmpty ? 'round-id:$id' : 'round-name:${name.toLowerCase()}';
    grouped.putIfAbsent(key, () => <EventRailRoundMetadata>[]).add(round);
  }

  final stages = <_EventRailNavigationStage>[
    for (final rounds in grouped.values)
      _EventRailNavigationStage(
        name: rounds.first.name.trim(),
        roundIds: List<String>.unmodifiable(
          rounds.map((round) => round.id.trim()),
        ),
        startsAt: _earliestMetadataDate(rounds.map((round) => round.startsAt)),
        createdAt: _earliestMetadataDate(
          rounds.map((round) => round.createdAt),
        ),
      ),
  ];
  final now = DateTime.now();
  final started = <_EventRailNavigationStage>[];
  final upcoming = <_EventRailNavigationStage>[];
  for (final stage in stages) {
    final startsAt = stage.startsAt;
    if (startsAt != null && startsAt.isAfter(now)) {
      upcoming.add(stage);
    } else {
      started.add(stage);
    }
  }
  started.sort((a, b) => _compareNavigationStageDates(a, b, ascending: false));
  upcoming.sort((a, b) => _compareNavigationStageDates(a, b, ascending: true));
  // Match the catalog-backed rendered rail exactly: started rounds newest
  // first, followed by upcoming rounds oldest first.
  return <_EventRailNavigationStage>[...started, ...upcoming];
}

DateTime? _earliestMetadataDate(Iterable<DateTime?> values) {
  DateTime? earliest;
  for (final value in values) {
    if (value != null && (earliest == null || value.isBefore(earliest))) {
      earliest = value;
    }
  }
  return earliest;
}

int _compareNavigationStageDates(
  _EventRailNavigationStage a,
  _EventRailNavigationStage b, {
  required bool ascending,
}) {
  final aDate = a.startsAt ?? a.createdAt;
  final bDate = b.startsAt ?? b.createdAt;
  var result = 0;
  if (aDate == null && bDate == null) {
    result = a.name.compareTo(b.name);
  } else if (aDate == null) {
    result = 1;
  } else if (bDate == null) {
    result = -1;
  } else {
    result = aDate.compareTo(bDate);
    if (result == 0) result = a.name.compareTo(b.name);
  }
  return ascending ? result : -result;
}

bool _containsRepresentableGame(List<Games> rows) {
  return rows.any((game) {
    final players = game.players;
    if (players == null || players.length < 2) return false;
    return _isResolvedEventRailPlayer(players[0].name) &&
        _isResolvedEventRailPlayer(players[1].name);
  });
}

bool _rowsContainDirectionalNeighbor(
  List<Games> rows, {
  required String selectedId,
  required int delta,
}) {
  final normalizedId = selectedId.trim();
  if (normalizedId.isEmpty || delta == 0) return false;
  final selectedIndex = rows.indexWhere(
    (game) => game.id.trim() == normalizedId,
  );
  if (selectedIndex < 0) return false;
  return delta < 0 ? selectedIndex > 0 : selectedIndex < rows.length - 1;
}

bool _isResolvedEventRailPlayer(String name) {
  final normalized = name.trim().toLowerCase();
  return normalized.isNotEmpty &&
      normalized != '?' &&
      normalized != '??' &&
      normalized != 'tbd' &&
      normalized != 'tba' &&
      normalized != 'unknown';
}

bool _eventRailStatesEqual(
  EventRailGamesState current,
  EventRailGamesState incoming,
) {
  if (current.nextOffset != incoming.nextOffset ||
      current.totalCount != incoming.totalCount ||
      current.hasMore != incoming.hasMore ||
      current.isLoadingMore != incoming.isLoadingMore ||
      current.loadMoreError != incoming.loadMoreError ||
      current.games.length != incoming.games.length ||
      current.roundCatalog.length != incoming.roundCatalog.length ||
      !setEquals(current.loadingRoundIds, incoming.loadingRoundIds) ||
      !setEquals(current.failedRoundIds, incoming.failedRoundIds) ||
      !setEquals(current.watchedEmptyRoundIds, incoming.watchedEmptyRoundIds)) {
    return false;
  }

  for (var index = 0; index < current.roundCatalog.length; index++) {
    final left = current.roundCatalog[index];
    final right = incoming.roundCatalog[index];
    if (left.id != right.id ||
        left.name != right.name ||
        left.startsAt != right.startsAt ||
        left.createdAt != right.createdAt) {
      return false;
    }
  }

  for (var index = 0; index < current.games.length; index++) {
    if (!_eventRailSummariesEqual(
      current.games[index],
      incoming.games[index],
    )) {
      return false;
    }
  }
  return true;
}

bool _eventRailSummariesEqual(
  TournamentGameSummary current,
  TournamentGameSummary incoming,
) {
  return current.id == incoming.id &&
      current.name == incoming.name &&
      current.whitePlayer == incoming.whitePlayer &&
      current.blackPlayer == incoming.blackPlayer &&
      current.hasPgn == incoming.hasPgn &&
      current.tourId == incoming.tourId &&
      current.tourSlug == incoming.tourSlug &&
      current.broadcastSlug == incoming.broadcastSlug &&
      current.whiteFederation == incoming.whiteFederation &&
      current.blackFederation == incoming.blackFederation &&
      current.whiteTitle == incoming.whiteTitle &&
      current.blackTitle == incoming.blackTitle &&
      current.whiteRating == incoming.whiteRating &&
      current.blackRating == incoming.blackRating &&
      current.whiteClockSeconds == incoming.whiteClockSeconds &&
      current.blackClockSeconds == incoming.blackClockSeconds &&
      current.whiteFideId == incoming.whiteFideId &&
      current.blackFideId == incoming.blackFideId &&
      current.whiteCustomPoints == incoming.whiteCustomPoints &&
      current.blackCustomPoints == incoming.blackCustomPoints &&
      current.fen == incoming.fen &&
      current.roundId == incoming.roundId &&
      current.roundSlug == incoming.roundSlug &&
      current.roundLabel == incoming.roundLabel &&
      current.roundName == incoming.roundName &&
      current.boardNumber == incoming.boardNumber &&
      current.status == incoming.status &&
      current.openingName == incoming.openingName &&
      current.lastMoveTime == incoming.lastMoveTime &&
      current.startsAt == incoming.startsAt &&
      current.gameDay == incoming.gameDay &&
      current.roundStartsAt == incoming.roundStartsAt &&
      current.hasStarted == incoming.hasStarted &&
      current.pgn == incoming.pgn &&
      current.whiteTeam == incoming.whiteTeam &&
      current.blackTeam == incoming.blackTeam;
}

List<TournamentGameSummary> _mergeMetadataPages(
  List<Games> selectedRoundPage,
  List<Games> tourPage, {
  List<TournamentGameSummary> existing = const <TournamentGameSummary>[],
}) {
  final byId = <String, TournamentGameSummary>{
    for (final game in existing)
      if (game.id.trim().isNotEmpty) game.id: game,
  };
  for (final game in <Games>[...selectedRoundPage, ...tourPage]) {
    final id = game.id.trim();
    if (id.isEmpty) continue;
    byId[id] = _preserveRicherEventRailSnapshot(
      TournamentGameSummary.fromGame(game),
      byId[id],
    );
  }
  return List<TournamentGameSummary>.unmodifiable(byId.values);
}

List<TournamentGameSummary> _retainAuthoritativeRows(
  List<TournamentGameSummary> games, {
  required Set<String> canonicalIds,
  required Set<String> selectedRoundIds,
  required String selectedGameId,
  Set<String> preservedIds = const <String>{},
}) {
  return List<TournamentGameSummary>.unmodifiable(
    games.where((game) {
      final id = game.id.trim();
      return canonicalIds.contains(id) ||
          selectedRoundIds.contains(id) ||
          preservedIds.contains(id) ||
          (selectedGameId.isNotEmpty && id == selectedGameId);
    }),
  );
}

List<TournamentGameSummary> _mergeSelectedContextMetadata(
  List<TournamentGameSummary> existing,
  List<Games> freshRows,
) {
  final merged = existing.toList(growable: true);
  final indexById = <String, int>{
    for (var index = 0; index < merged.length; index++)
      if (merged[index].id.trim().isNotEmpty) merged[index].id: index,
  };
  for (final row in freshRows) {
    final id = row.id.trim();
    if (id.isEmpty) continue;
    final fresh = TournamentGameSummary.fromGame(row);
    final index = indexById[id];
    if (index == null) {
      indexById[id] = merged.length;
      merged.add(fresh);
    } else {
      merged[index] = _preserveRicherEventRailSnapshot(fresh, merged[index]);
    }
  }
  return List<TournamentGameSummary>.unmodifiable(merged);
}

bool _eventRailGameListsEqual(
  List<TournamentGameSummary> current,
  List<TournamentGameSummary> incoming,
) {
  if (current.length != incoming.length) return false;
  for (var index = 0; index < current.length; index++) {
    if (!_eventRailSummariesEqual(current[index], incoming[index])) {
      return false;
    }
  }
  return true;
}

List<String> _gameIds(List<Games> games) {
  return <String>[
    for (final game in games)
      if (game.id.trim().isNotEmpty) game.id.trim(),
  ];
}

List<TournamentGameSummary> _overlayRefreshedMetadata({
  required List<TournamentGameSummary> existing,
  required List<Games> selectedRoundPage,
  required List<Games> refreshedTourPages,
}) {
  // The selected-round page remains first, matching the initial atomic seed.
  // Populate the map in reverse priority so its copy wins when the same game
  // is also present in the canonical first page.
  final freshById = <String, TournamentGameSummary>{};
  for (final game in <Games>[...refreshedTourPages, ...selectedRoundPage]) {
    final id = game.id.trim();
    if (id.isEmpty) continue;
    freshById[id] = TournamentGameSummary.fromGame(game);
  }

  return List<TournamentGameSummary>.unmodifiable(
    existing.map((previous) {
      final fresh = freshById[previous.id];
      return fresh == null
          ? previous
          : _preserveRicherEventRailSnapshot(fresh, previous);
    }),
  );
}

List<TournamentGameSummary> _resetCursorMetadataPreservingLoaded({
  required List<TournamentGameSummary> existing,
  required List<Games> selectedRoundPage,
  required List<Games> canonicalPage,
}) {
  final existingById = <String, TournamentGameSummary>{
    for (final game in existing)
      if (game.id.trim().isNotEmpty) game.id: game,
  };
  final merged = <TournamentGameSummary>[];
  final seen = <String>{};
  for (final row in <Games>[...selectedRoundPage, ...canonicalPage]) {
    final id = row.id.trim();
    if (id.isEmpty || !seen.add(id)) continue;
    merged.add(
      _preserveRicherEventRailSnapshot(
        TournamentGameSummary.fromGame(row),
        existingById[id],
      ),
    );
  }
  for (final previous in existing) {
    if (previous.id.trim().isEmpty || seen.add(previous.id)) {
      merged.add(previous);
    }
  }
  return List<TournamentGameSummary>.unmodifiable(merged);
}

TournamentGameSummary _preserveRicherEventRailSnapshot(
  TournamentGameSummary fresh,
  TournamentGameSummary? existing,
) {
  if (existing == null) return fresh;

  final existingIsNewer =
      existing.lastMoveTime != null &&
      (fresh.lastMoveTime == null ||
          existing.lastMoveTime!.isAfter(fresh.lastMoveTime!));
  final merged = fresh.copyWith(
    pgn: (fresh.pgn ?? '').trim().isNotEmpty ? fresh.pgn : existing.pgn,
    whiteClockSeconds:
        existingIsNewer
            ? existing.whiteClockSeconds
            : fresh.whiteClockSeconds ?? existing.whiteClockSeconds,
    blackClockSeconds:
        existingIsNewer
            ? existing.blackClockSeconds
            : fresh.blackClockSeconds ?? existing.blackClockSeconds,
    fen:
        existingIsNewer || (fresh.fen ?? '').trim().isEmpty
            ? existing.fen
            : fresh.fen,
    lastMoveTime:
        existingIsNewer
            ? existing.lastMoveTime
            : fresh.lastMoveTime ?? existing.lastMoveTime,
    status: mergeEventGameStatus(
      current: existing.status,
      incoming: fresh.status,
      currentSnapshotIsNewer: existingIsNewer,
    ),
    hasStarted: existingIsNewer ? existing.hasStarted : fresh.hasStarted,
    localPgnSource: existing.localPgnSource,
  );
  // Keep the old object when nothing changed. The rail caches each row
  // chunk by summary identity, so the 5 s safety refresh handing back a
  // fresh copy of every row rebuilt and re-laid-out the whole round table
  // whenever any single game had moved.
  if (merged.timeControlText == existing.timeControlText &&
      _eventRailSummariesEqual(existing, merged)) {
    return existing;
  }
  return merged;
}
