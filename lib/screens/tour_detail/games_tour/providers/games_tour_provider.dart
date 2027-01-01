import 'dart:async';
import 'dart:math';

import 'package:chessever/providers/live_refresh.dart';
import 'package:chessever/repository/local_storage/tournament/games/games_local_storage.dart';
import 'package:chessever/repository/supabase/game/game_repository.dart';
import 'package:chessever/repository/supabase/game/games.dart';
import 'package:chessever/repository/supabase/round/round.dart';
import 'package:chessever/repository/supabase/round/round_repository.dart';
import 'package:chessever/screens/chessboard/provider/live_feed_catch_up.dart';
import 'package:chessever/screens/tour_detail/games_tour/providers/initial_tour_round.dart';
import 'package:chessever/screens/tour_detail/games_tour/providers/live_rounds_id_provider.dart';
import 'package:chessever/screens/tour_detail/games_tour/providers/live_tour_id_provider.dart';
import 'package:chessever/utils/repeated_games.dart';
import 'package:chessever/screens/tour_detail/games_tour/providers/on_screen_tours.dart';
import 'package:chessever/screens/tour_detail/provider/tour_detail_screen_provider.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

final shouldStreamProvider = StateProvider((ref) => true);
final liveGameCardsPauseReasonsProvider = StateProvider<Set<String>>(
  (ref) => const <String>{},
);
final liveGameCardsPausedProvider = Provider<bool>(
  (ref) => ref.watch(liveGameCardsPauseReasonsProvider).isNotEmpty,
);

const Duration kTournamentGamesRequestTimeout = Duration(seconds: 10);

/// Whether a tour's safety-net poll runs.
///
/// An active desktop consumer always polls. Otherwise, when the app lists
/// on-screen tours ([requireOnScreen], desktop and web), the tour polls only
/// while a surface on screen shows it ([onScreen]); hidden tabs stay quiet
/// however many providers they keep alive. Nothing polls while the app is
/// not visible ([appVisible]). Phone code keeps the old rule.
@visibleForTesting
bool shouldRunTournamentSafetyRefresh({
  required bool globallyEnabled,
  required bool desktopManaged,
  required Iterable<bool> desktopConsumerActivity,
  bool requireOnScreen = false,
  bool onScreen = false,
  bool appVisible = true,
}) {
  // A minimised window or hidden browser tab shows nothing, active pane or
  // not; the registry calls back when it is visible again.
  if (!globallyEnabled || !appVisible) return false;
  if (desktopConsumerActivity.any((active) => active)) return true;
  if (requireOnScreen) return onScreen;
  return !desktopManaged;
}

@visibleForTesting
Future<List<Games>> loadInitialTournamentGames({
  required Future<List<Games>> Function() readCachedGames,
  required Future<List<Games>> Function() fetchFreshGames,
  bool useCache = true,
  Duration timeout = kTournamentGamesRequestTimeout,
  int suspectPageSize = 1000,
}) async {
  assert(suspectPageSize > 0);
  var cachedGames = const <Games>[];
  if (useCache) {
    cachedGames = await readCachedGames();
    final endsOnPageBoundary =
        cachedGames.isNotEmpty && cachedGames.length % suspectPageSize == 0;
    if (!endsOnPageBoundary && cachedGames.isNotEmpty) return cachedGames;
  }

  try {
    return await fetchFreshGames().timeout(timeout);
  } catch (_) {
    // A cache written before complete paging was introduced can contain exactly
    // one PostgREST page. Try to heal it, but retain offline availability when
    // that refresh cannot complete.
    if (cachedGames.isNotEmpty) return cachedGames;
    rethrow;
  }
}

@visibleForTesting
final tournamentGamesClockProvider = Provider<DateTime Function()>(
  (ref) => DateTime.now,
);

void setLiveGameCardsPaused(
  WidgetRef ref, {
  required String reason,
  required bool paused,
}) {
  setLiveGameCardsPausedWithNotifier(
    ref.read(liveGameCardsPauseReasonsProvider.notifier),
    reason: reason,
    paused: paused,
  );
}

void setLiveGameCardsPausedWithNotifier(
  StateController<Set<String>> notifier, {
  required String reason,
  required bool paused,
}) {
  if (reason.isEmpty) return;

  final current = notifier.state;
  final hasReason = current.contains(reason);
  if (paused == hasReason) return;

  if (paused) {
    notifier.state = <String>{...current, reason};
  } else {
    notifier.state = <String>{...current}..remove(reason);
  }
}

/// A Home preview can start the small round list before its featured tour
/// is confirmed. It must not start the games archive or live polling.
final initialTourRoundsProvider = FutureProvider.autoDispose
    .family<List<Round>, String>(
      (ref, id) => ref
          .read(roundRepositoryProvider)
          .getRoundsByTourId(id)
          .timeout(kTournamentGamesRequestTimeout),
    );

final gamesTourProvider = AutoDisposeStateNotifierProvider.family<
  GamesTourNotifier,
  AsyncValue<List<Games>>,
  String
>((ref, tourId) => GamesTourNotifier(ref: ref, tourId: tourId));

/// Games that began after their row was loaded as a pairing.
///
/// The safety net reads no positions, so such a row stays at the start position
/// while the card's own feed goes on. The knockout stages list a board only once
/// it is played: without this they left the game out until its result or a
/// reload.
final begunTourGamesProvider = StateProvider.autoDispose
    .family<Set<String>, String>((ref, tourId) => const <String>{});

/// The complete tournament catalog for standings, brackets, and totals.
///
/// [gamesTourProvider] may expose a complete priority round early so the Games
/// tab can paint quickly. Consumers that calculate across all rounds must wait
/// for this provider instead of treating that preview as the whole event.
final completeGamesTourProvider = Provider.autoDispose
    .family<AsyncValue<List<Games>>, String>((ref, tourId) {
      final games = ref.watch(gamesTourProvider(tourId));
      final loader = ref.read(gamesTourProvider(tourId).notifier);
      if (loader.isCatalogComplete) return games;
      final error = loader.catalogError;
      if (error != null) return AsyncValue.error(error, StackTrace.current);
      return const AsyncValue.loading();
    });

final completeGamesTourFutureProvider = FutureProvider.autoDispose
    .family<List<Games>, String>((ref, tourId) {
      final complete = ref.watch(completeGamesTourProvider(tourId));
      if (complete.hasValue) return complete.requireValue;
      if (complete.hasError) {
        Error.throwWithStackTrace(complete.error!, complete.stackTrace!);
      }
      return ref
          .read(gamesTourProvider(tourId).notifier)
          .waitForCompleteCatalog();
    });

/// Notifier that manages the list of games for a tournament.
///
/// **Architecture:**
/// - This provider publishes the current round first, then holds all games
/// - It does NOT maintain individual Supabase Realtime streams per game
/// - Instead, it asks every 5 seconds for the rounds that can still change, and
///   about once a minute for the results of the whole event
/// - Individual game cards use `liveGameCardProvider` with `.autoDispose`
///   to get realtime updates only for VISIBLE games
/// - When a game card scrolls out of view, its stream is disposed
///
/// This approach minimizes Supabase Realtime connections while still
/// providing instant updates for games the user is actively viewing.
class GamesTourNotifier extends StateNotifier<AsyncValue<List<Games>>> {
  GamesTourNotifier({required this.ref, required this.tourId})
    : super(const AsyncValue.loading()) {
    _loadFinished = _loadInitialGames(initial: true);
    // Kept as long as the games are, whoever looks at it.
    ref.listen(begunTourGamesProvider(tourId), (_, _) {});

    // Listen to shouldStreamProvider changes
    _shouldStreamListener = ref.listen<bool>(shouldStreamProvider, (
      previous,
      next,
    ) {
      _reconcilePeriodicRefresh();
    });
    _stopOnScreenListener = _onScreenTours?.listen(tourId, () {
      if (mounted) _reconcilePeriodicRefresh();
    });
  }

  final Ref ref;
  final String tourId;

  /// Every row of the event. [state] shows a game sent twice only once; a
  /// refresh compares with these, or the copy would look new each time.
  List<Games>? _rows;

  @override
  set state(AsyncValue<List<Games>> value) {
    _rows = value.valueOrNull;
    super.state = value.whenData(withoutRepeatedGames);
  }

  late Future<void> _loadFinished;
  late final Future<List<Round>> initialRounds = ref.read(
    initialTourRoundsProvider(tourId).future,
  );

  Future<List<Round>> _fetchRounds() => ref
      .read(roundRepositoryProvider)
      .getRoundsByTourId(tourId)
      .timeout(kTournamentGamesRequestTimeout);
  String? _initialRound;

  /// Prefer the round named in a link if this catalog is still loading.
  void prioritizeInitialRound(String? round) => _initialRound = round;

  bool isCatalogComplete = false;
  Object? catalogError;
  int _loadGeneration = 0;
  ProviderSubscription? _shouldStreamListener;
  late final OnScreenTourRegistry? _onScreenTours = ref.read(
    onScreenTourRegistryProvider,
  );
  VoidCallback? _stopOnScreenListener;
  ProviderSubscription<AsyncValue<List<String>>>? _liveTourIdsListener;

  /// Whether the server lists this tour as live; null until it says.
  bool? _tourIsLive;
  Timer? _refreshTimer;
  bool _refreshLoopActive = false;
  bool _refreshInFlight = false;

  /// Waits after failed loads of the whole catalog. Its own gate: the small
  /// read below still succeeds when the database cuts this one off.
  final LiveRetryGate _loadGate = LiveRetryGate();

  /// Waits after failed reads of the rounds being played.
  final LiveRetryGate _readGate = LiveRetryGate();
  Timer? _loadRetryTimer;
  int _refreshGeneration = 0;
  final Map<String, bool> _desktopPollingConsumers = <String, bool>{};
  bool _desktopPollingManaged = false;

  bool get _periodicRefreshAllowed => shouldRunTournamentSafetyRefresh(
    globallyEnabled: ref.read(shouldStreamProvider),
    desktopManaged: _desktopPollingManaged,
    desktopConsumerActivity: _desktopPollingConsumers.values,
    requireOnScreen: _onScreenTours != null,
    onScreen: _onScreenTours?.contains(tourId) ?? false,
    appVisible: _onScreenTours?.appVisible ?? true,
  );

  bool get backgroundRefreshAllowed => _periodicRefreshAllowed;

  /// Registers one retained desktop tournament pane without dropping its last
  /// data when hidden. Mobile callers never register and preserve the existing
  /// polling behavior. Multiple tabs sharing a tour poll while any is active.
  void setDesktopPollingConsumer({
    required String consumerId,
    required bool active,
  }) {
    if (consumerId.isEmpty || _desktopPollingConsumers[consumerId] == active) {
      return;
    }
    _desktopPollingManaged = true;
    _desktopPollingConsumers[consumerId] = active;
    _reconcilePeriodicRefresh();
  }

  void removeDesktopPollingConsumer(String consumerId) {
    if (_desktopPollingConsumers.remove(consumerId) == null) return;
    _reconcilePeriodicRefresh();
  }

  /// A catalog whose load failed has no safety net yet, so nothing would ask
  /// again while the page stays open.
  void _retryLoadLater() {
    _loadRetryTimer?.cancel();
    if (!mounted || catalogError == null || !_periodicRefreshAllowed) return;
    final wait =
        _loadGate.isOpen(_now()) ? Duration.zero : const Duration(seconds: 2);
    _loadRetryTimer = Timer(wait, () {
      if (!mounted || catalogError == null || !_periodicRefreshAllowed) return;
      if (!_loadGate.isOpen(_now())) return _retryLoadLater();
      _loadFinished = _loadInitialGames(forceRefresh: true);
    });
  }

  void _reconcilePeriodicRefresh() {
    if (catalogError != null) _retryLoadLater();
    if (_periodicRefreshAllowed && state.hasValue) {
      if (!_refreshLoopActive) _startPeriodicRefresh();
    } else {
      _stopPeriodicRefresh();
    }
  }

  Future<void> _loadInitialGames({
    bool forceRefresh = false,
    bool initial = false,
  }) async {
    final generation = ++_loadGeneration;
    bool isCurrent() => mounted && generation == _loadGeneration;
    final visibleGames = _rows ?? const <Games>[];
    var networkFinished = false;
    var priorityRoundPublished = false;
    catalogError = null;
    isCatalogComplete = false;

    try {
      final gamesLocalStorageProvider = ref.read(gamesLocalStorage);
      final cachedFuture =
          forceRefresh
              ? Future<List<Games>>.value(const <Games>[])
              : gamesLocalStorageProvider.getCachedGames(tourId);
      if (!forceRefresh) {
        unawaited(
          cachedFuture.then((cachedGames) {
            if (isCurrent() &&
                !networkFinished &&
                !priorityRoundPublished &&
                cachedGames.isNotEmpty) {
              isCatalogComplete = true;
              state = AsyncValue.data(cachedGames);
            }
          }),
        );
      }

      String? priorityRoundId;
      try {
        final rounds = await (initial ? initialRounds : _fetchRounds());
        if (!isCurrent()) return;
        noteRounds(rounds);
        priorityRoundId = initialTourRoundId(
          rounds: rounds,
          now: DateTime.now(),
          requestedRoundId:
              rounds
                  .where(
                    (round) =>
                        round.id == _initialRound ||
                        round.slug == _initialRound,
                  )
                  .firstOrNull
                  ?.id,
          liveRoundIds:
              ref.read(liveRoundsIdProvider).valueOrNull ?? const <String>[],
        );
        priorityRoundId ??=
            (await ref
                .read(roundRepositoryProvider)
                .getLatestRoundByLastMove(tourId))?.id;
      } catch (_) {
        // Round metadata only controls first-paint order. The complete catalog
        // remains available when metadata is temporarily unavailable.
      }
      if (!isCurrent()) return;

      final games = await gamesLocalStorageProvider.fetchAndSaveGames(
        tourId,
        forceRefresh: forceRefresh,
        priorityRoundId: priorityRoundId,
        onPriorityRound: (roundGames) {
          // A retry behind games already on the page replaces them only with
          // the whole catalog.
          if (!isCurrent() || visibleGames.isNotEmpty) return;
          priorityRoundPublished = true;
          isCatalogComplete = false;
          // Replace a potentially huge cached catalog for this interim paint.
          // Only the current round should build board cards while older rounds
          // continue downloading.
          state = AsyncValue.data(roundGames);
        },
        afterPriorityRound: () => SchedulerBinding.instance.endOfFrame,
      );
      networkFinished = true;

      if (isCurrent()) {
        isCatalogComplete = true;
        _loadGate.reset();
        _scheduleWholeRefresh();
        state = AsyncValue.data(games);

        // Only start periodic refresh if streaming is enabled
        if (_periodicRefreshAllowed) {
          _startPeriodicRefresh();
        }
      }
    } catch (error, stackTrace) {
      if (isCurrent()) {
        catalogError = error;
        debugPrint(
          'GamesTourNotifier: initial load failed for $tourId: $error',
        );
        final cached =
            forceRefresh
                ? const <Games>[]
                : await ref.read(gamesLocalStorage).getCachedGames(tourId);
        if (!isCurrent()) return;
        final retained = _rows ?? visibleGames;
        if (retained.isNotEmpty) {
          state = AsyncValue.data(retained);
        } else if (cached.isNotEmpty) {
          isCatalogComplete = true;
          state = AsyncValue.data(cached);
        } else {
          state = AsyncValue.error(error, stackTrace);
        }
        _loadGate.failed(_now());
        _retryLoadLater();
      }
    }
  }

  // Per-MOVE updates for visible games come from batched Supabase Realtime
  // channels (see liveGameCardProvider / LiveGamesBatchKey), NOT this poll.
  // This timer is only a slow safety net for set-level changes the per-game
  // streams don't cover: newly added games, round rollovers, completions that
  // arrive while a card is off-screen. Keep the selected tour responsive while
  // it is live, but avoid starting a synchronized network loop for every
  // sibling stage in multi-stage events, or for a tour with no live round.
  static const Duration _primarySafetyNetInterval = Duration(seconds: 5);
  static const Duration _siblingSafetyNetInterval = Duration(seconds: 45);
  static const Duration _primaryFirstSafetyNetDelay = Duration(seconds: 2);
  static const Duration _siblingFirstSafetyNetDelayBase = Duration(seconds: 24);

  /// The selected tour polls at the fast cadence unless the server's live
  /// tour list (`settings.live_tour_ids`) says it has no live round. Until the
  /// list arrives it counts as live, as it always did.
  bool get _usesFastSafetyNet => _isPrimaryTour && _tourIsLive != false;

  bool get _isPrimaryTour {
    final primaryTourId =
        ref.read(tourDetailScreenProvider).valueOrNull?.aboutTourModel.id;
    return primaryTourId == null ||
        primaryTourId.isEmpty ||
        primaryTourId == tourId;
  }

  int get _stableTourJitterSeconds {
    var hash = 0;
    for (final codeUnit in tourId.codeUnits) {
      hash = (hash * 31 + codeUnit) & 0x7fffffff;
    }
    return hash % 12;
  }

  Duration get _safetyNetInterval =>
      _usesFastSafetyNet
          ? _primarySafetyNetInterval
          : _siblingSafetyNetInterval;

  Duration get _firstSafetyNetDelay =>
      _usesFastSafetyNet
          ? _primaryFirstSafetyNetDelay
          : _siblingFirstSafetyNetDelayBase +
              Duration(seconds: _stableTourJitterSeconds);

  void _startPeriodicRefresh() {
    if (!_periodicRefreshAllowed || !mounted) return;
    _stopPeriodicRefresh();
    _watchTourLiveness();
    _armSafetyNet();
    lookForStartedRounds();
  }

  /// Follows this tour's place in the live tour list while the safety net
  /// runs, moving the loop between the fast and the quiet cadence.
  void _watchTourLiveness() {
    if (_liveTourIdsListener != null) return;
    final id = tourId.trim();
    _liveTourIdsListener = ref.listen<AsyncValue<List<String>>>(
      liveTourIdProvider,
      (_, next) {
        final liveIds = next.valueOrNull;
        if (liveIds == null) return;
        final isLive = liveIds.any((liveId) => liveId.trim() == id);
        if (isLive == _tourIsLive) return;
        final wasFast = _usesFastSafetyNet;
        _tourIsLive = isLive;
        if (_refreshLoopActive && mounted && wasFast != _usesFastSafetyNet) {
          _armSafetyNet();
        }
      },
      fireImmediately: true,
    );
  }

  void _armSafetyNet() {
    _cancelSafetyNetTimer();
    if (_usesFastSafetyNet) _dropStartLooks();
    final interval = _safetyNetInterval;
    final firstDelay = _firstSafetyNetDelay;
    final generation = _refreshGeneration;
    _refreshLoopActive = true;

    _refreshTimer = Timer(firstDelay, () async {
      await _checkForNewGames();
      if (!mounted || !_refreshLoopActive || generation != _refreshGeneration) {
        return;
      }

      _refreshTimer = Timer.periodic(interval, (_) async {
        if (!_refreshLoopActive || generation != _refreshGeneration) return;
        await _checkForNewGames();
      });
    });

    debugPrint(
      '🔥 GamesTourNotifier: Started safety-net refresh '
      '(${interval.inSeconds}s interval, first in ${firstDelay.inSeconds}s) '
      'for tour $tourId',
    );
  }

  void _cancelSafetyNetTimer() {
    _refreshGeneration++;
    _refreshTimer?.cancel();
    _refreshTimer = null;
  }

  void _stopPeriodicRefresh() {
    _cancelSafetyNetTimer();
    _dropStartLooks();
    _refreshLoopActive = false;
    _liveTourIdsListener?.close();
    _liveTourIdsListener = null;
    _tourIsLive = null;
    debugPrint(
      '🔥 GamesTourNotifier: Stopped periodic refresh for tour $tourId',
    );
  }

  /// A round whose last game ended is still followed this long: a correction
  /// or a late board most often comes right then.
  static const Duration _followFinishedRound = Duration(minutes: 10);

  /// More new games than this are quicker to read as a whole catalog.
  static const int _maxGamesAddedById = 300;

  static final Random _random = Random();
  late final DateTime Function() _now = ref.read(tournamentGamesClockProvider);
  Map<String, DateTime?> _roundStarts = const <String, DateTime?>{};
  final Map<String, DateTime> _followRoundUntil = <String, DateTime>{};
  DateTime? _wholeRefreshAt;
  int _wholeRefreshFailures = 0;
  bool _changedSinceSave = false;

  /// The event's rounds as the round list has them. One without games is asked
  /// for with the round being played, so its pairings show at once.
  void noteRounds(Iterable<Round> rounds) {
    _roundStarts = {for (final round in rounds) round.id: round.startsAt};
    lookForStartedRounds();
  }

  /// The waits before the looks at a round that has just gone live.
  static const List<int> _startLookSeconds = [2, 6, 15];

  final Set<String> _startsSeen = <String>{};
  final Map<String, int> _startLooksLeft = <String, int>{};
  Timer? _startLookTimer;
  bool _startLookInFlight = false;

  /// A tour on the quiet cadence showed a new round up to a minute and a half
  /// after its first move. When the server's live list names a round without a
  /// board in play here, that round alone is read soon, three times at most.
  void lookForStartedRounds() {
    if (!mounted ||
        !isCatalogComplete ||
        !_refreshLoopActive ||
        !_periodicRefreshAllowed ||
        _usesFastSafetyNet) {
      return;
    }
    for (final id in _liveRoundIds) {
      if (_roundStarts.containsKey(id) &&
          _startsSeen.add(id) &&
          !_hasBegun(id)) {
        _startLooksLeft[id] = _startLookSeconds.length;
      }
    }
    _armStartLook();
  }

  /// Rounds that were not looked at to the end may start anew later.
  void _dropStartLooks() {
    _startLookTimer?.cancel();
    _startsSeen.removeAll(_startLooksLeft.keys);
    _startLooksLeft.clear();
  }

  void _armStartLook() {
    if (_startLooksLeft.isEmpty ||
        _startLookInFlight ||
        (_startLookTimer?.isActive ?? false) ||
        !isCatalogComplete ||
        !_refreshLoopActive ||
        !_periodicRefreshAllowed ||
        _usesFastSafetyNet) {
      return;
    }
    final step = _startLookSeconds.length - _startLooksLeft.values.reduce(max);
    // Every open page hears of the round at the same moment.
    final milliseconds = _startLookSeconds[step] * 1000 + _random.nextInt(3000);
    _startLookTimer = Timer(Duration(milliseconds: milliseconds), () async {
      final rounds = _startLooksLeft.keys.toSet();
      _startLookInFlight = true;
      var asked = false;
      try {
        asked = await _checkForNewGames(only: rounds);
      } finally {
        _startLookInFlight = false;
      }
      if (!mounted) return;
      // Another read or a pause after a failure was in the way: that was no
      // look, and the same one comes again.
      if (asked) {
        _startLooksLeft.updateAll(
          (id, left) => rounds.contains(id) ? left - 1 : left,
        );
      }
      _startLooksLeft.removeWhere((id, left) => left <= 0 || _hasBegun(id));
      _armStartLook();
    });
  }

  bool _hasBegun(String roundId) {
    final begun = ref.read(begunTourGamesProvider(tourId));
    return (state.valueOrNull ?? const <Games>[]).any(
      (game) =>
          game.roundId == roundId &&
          (_hasMove(game) || begun.contains(game.id)),
    );
  }

  static bool _hasMove(Games game) => game.lastMove?.isNotEmpty ?? false;

  // Only while something else keeps it: reading it alone would open and close
  // a live channel at every check.
  List<String> get _liveRoundIds =>
      ref.exists(liveRoundsIdProvider)
          ? ref.read(liveRoundsIdProvider).valueOrNull ?? const <String>[]
          : const <String>[];

  /// A league can publish every pairing of the season, and a board can stay
  /// without a result for good. Neither changes every few seconds.
  bool _isPlayedAround(String roundId, DateTime now) {
    final start = _roundStarts[roundId];
    return start == null || now.difference(start).abs().inHours < 18;
  }

  /// Plans the next look at every round: corrections in finished ones, games
  /// that moved or are gone. Spread, so that open tabs do not ask together;
  /// after a failure one to four minutes later.
  void _scheduleWholeRefresh({bool failed = false}) {
    _wholeRefreshFailures = failed ? _wholeRefreshFailures + 1 : 0;
    final seconds =
        failed
            ? (60 << (_wholeRefreshFailures - 1).clamp(0, 2)) *
                (0.75 + _random.nextDouble() * 0.5)
            : 40 + _random.nextDouble() * 15;
    _wholeRefreshAt = _now().add(
      Duration(milliseconds: (seconds * 1000).round()),
    );
  }

  /// The rounds a new result, pairing or board can come to now. Until the
  /// catalog is complete only loaded ones: the rest is on its way already.
  Set<String> _changingRounds(List<Games> games, DateTime now) {
    final withGames = <String>{};
    for (final game in games) {
      withGames.add(game.roundId);
      final status = game.status?.trim() ?? '';
      if ((status.isEmpty || smartEventGameStatusIsLive(status)) &&
          _isPlayedAround(game.roundId, now)) {
        _followRoundUntil[game.roundId] = now.add(_followFinishedRound);
      }
    }
    _followRoundUntil.removeWhere((_, until) => !until.isAfter(now));
    return {
      ..._followRoundUntil.keys,
      // The server knows, whatever this device's clock or a start time says.
      ..._liveRoundIds.where(
        (id) => withGames.contains(id) || _roundStarts.containsKey(id),
      ),
      if (isCatalogComplete) ..._roundStarts.keys.toSet().difference(withGames),
    };
  }

  /// Whether anything was asked for.
  Future<bool> _checkForNewGames({
    bool ignoreActivity = false,
    Set<String>? only,
  }) async {
    final now = _now();
    if (!mounted ||
        (!ignoreActivity &&
            (!_periodicRefreshAllowed || !_readGate.isOpen(now))) ||
        _refreshInFlight) {
      return false;
    }
    final currentGames = _rows;
    if (currentGames == null) return false;
    // Before the catalog is complete every older game would look new.
    final wholeAt = _wholeRefreshAt;
    final whole =
        ignoreActivity ||
        (only == null &&
            isCatalogComplete &&
            wholeAt != null &&
            // Far ahead means that the clock was set back.
            (!now.isBefore(wholeAt) || wholeAt.difference(now).inMinutes > 5));
    final rounds = whole ? null : only ?? _changingRounds(currentGames, now);
    if (rounds != null && rounds.isEmpty) return false;

    _refreshInFlight = true;
    try {
      final storage = ref.read(gamesLocalStorage);
      final freshGames = await storage
          .fetchGameUpdates(tourId, roundIds: rounds)
          .timeout(kLiveReadTimeout);
      if (!mounted) return true;

      final catchUp = ref.read(liveFeedCatchUpProvider);
      for (final game in freshGames) {
        if (game.lastMoveTime != null) catchUp.expectStart(game.id);
      }

      final freshById = {for (final game in freshGames) game.id: game};
      var hasChanges = false;
      var mergedGames = <Games>[];
      for (final current in currentGames) {
        final fresh = freshById[current.id];
        if (fresh != null) {
          hasChanges |= _hasSafetyNetChange(current, fresh);
          mergedGames.add(_mergeSafetyNetSnapshot(current, fresh));
        } else if (whole) {
          hasChanges = true; // Removed.
        } else {
          mergedGames.add(current);
          // Gone from its round: only the whole event tells where to.
          if (rounds!.contains(current.roundId) && _wholeRefreshFailures == 0) {
            _wholeRefreshAt = now;
          }
        }
      }

      final heldIds = {for (final game in currentGames) game.id};
      final newIds = [
        for (final id in freshById.keys)
          if (!heldIds.contains(id)) id,
      ];
      if (newIds.isNotEmpty) {
        debugPrint(
          '🔥 GamesTourNotifier: ${newIds.length} new games in $tourId',
        );
        hasChanges = true;
        // One limit for both: a request that never answers would otherwise
        // stop every later refresh.
        mergedGames = await (newIds.length > _maxGamesAddedById
                ? storage.fetchAndSaveGames(tourId, forceRefresh: true)
                : storage.addNewGames(tourId, mergedGames, newIds))
            .timeout(kLiveReadTimeout);
        if (!mounted) return true;
      }

      _readGate.reset();
      // A full load finished meanwhile. Its list is newer than this one, which
      // knows only the rounds it asked for.
      if (!identical(_rows, currentGames)) return true;
      _noteBegun(mergedGames, freshById, whole: whole);
      if (hasChanges) {
        _changedSinceSave = true;
        state = AsyncValue.data(mergedGames);
      }
      if (whole) {
        _scheduleWholeRefresh();
        if (_changedSinceSave && isCatalogComplete) {
          _changedSinceSave = false;
          storage.saveRefreshedGames(tourId, mergedGames);
        }
      }
    } catch (error) {
      if (!mounted) return true;
      // The rounds being played go on while the whole event waits.
      if (whole) {
        _scheduleWholeRefresh(failed: true);
      } else {
        _readGate.failed(_now());
      }
      debugPrint('🔥 GamesTourNotifier: Error checking for new games: $error');
    } finally {
      _refreshInFlight = false;
    }
    return true;
  }

  /// [fresh] speaks for the rounds asked for, and for every game of the event
  /// when it is the [whole] of it.
  void _noteBegun(
    List<Games> held,
    Map<String, Games> fresh, {
    required bool whole,
  }) {
    final known = ref.read(begunTourGamesProvider(tourId));
    final begun = {
      for (final game in held)
        if (!_hasMove(game) &&
            (fresh.containsKey(game.id)
                ? fresh[game.id]!.lastMoveTime != null
                : !whole && known.contains(game.id)))
          game.id,
    };
    if (setEquals(begun, known)) return;
    ref.read(begunTourGamesProvider(tourId).notifier).state = begun;
  }

  bool _hasSafetyNetChange(Games current, Games fresh) {
    return (fresh.status != null && current.status != fresh.status) ||
        current.roundId != fresh.roundId ||
        current.roundSlug != fresh.roundSlug ||
        current.name != fresh.name ||
        !listEquals(current.search, fresh.search) ||
        current.boardNr != fresh.boardNr ||
        current.dateStart != fresh.dateStart ||
        _sectionRatingInputsChanged(current, fresh);
  }

  /// What a game's rating list is read from. A row kept from the disk cache
  /// of an older build has no section label; the server's row brings it.
  bool _sectionRatingInputsChanged(Games current, Games fresh) {
    bool brings(String? held, String? incoming) =>
        incoming != null && incoming != held;
    return brings(current.timeControl, fresh.timeControl) ||
        brings(current.timeControlText, fresh.timeControlText) ||
        brings(current.fideTimeControl, fresh.fideTimeControl) ||
        brings(current.sectionName, fresh.sectionName);
  }

  Games _mergeSafetyNetSnapshot(Games current, Games fresh) {
    return current.copyWith(
      roundId: fresh.roundId,
      roundSlug: fresh.roundSlug,
      name: fresh.name,
      search: fresh.search,
      boardNr: fresh.boardNr,
      dateStart: fresh.dateStart,
      status: fresh.status ?? current.status,
      timeControl: fresh.timeControl,
      timeControlText: fresh.timeControlText,
      fideTimeControl: fresh.fideTimeControl,
      sectionName: fresh.sectionName,
    );
  }

  Future<void> refreshGames({bool forceRefresh = false}) async {
    if (forceRefresh && state.valueOrNull != null) {
      await _checkForNewGames(ignoreActivity: true);
      return;
    }
    await _loadFinished;
    if (!mounted) return;
    _loadFinished = _loadInitialGames(forceRefresh: forceRefresh);
    await _loadFinished;
  }

  Future<void> retry() async {
    if (!mounted) return;
    state = const AsyncValue.loading();
    await refreshGames(forceRefresh: true);
  }

  Future<List<Games>> waitForCompleteCatalog() async {
    await _loadFinished;
    if (!mounted) throw StateError('Tournament closed while loading');
    if (!isCatalogComplete) {
      throw catalogError ?? StateError('Tournament catalog unavailable');
    }
    return state.requireValue;
  }

  @override
  void dispose() {
    _stopPeriodicRefresh();
    _loadRetryTimer?.cancel();
    _shouldStreamListener?.close();
    _stopOnScreenListener?.call();
    super.dispose();
  }
}
