// ignore_for_file: avoid_print, empty_catches, unused_element

import 'dart:async';

import 'package:collection/collection.dart';
import 'package:chessever/desktop/knockout/match_play.dart';
import 'package:chessever/repository/supabase/game/games.dart';
import 'package:chessever/screens/tour_detail/bracket/utils/knockout_round_name.dart';
import 'package:chessever/screens/tour_detail/bracket/utils/knockout_stage_parser.dart';
import 'package:chessever/screens/tour_detail/games_tour/providers/games_list_view_mode_provider.dart';
import 'package:chessever/screens/tour_detail/games_tour/providers/games_tour_provider.dart';
import 'package:chessever/screens/tour_detail/games_tour/providers/games_tour_screen_provider.dart';
import 'package:chessever/screens/tour_detail/games_tour/providers/games_tour_scroll_provider.dart';
import 'package:chessever/screens/tour_detail/games_tour/providers/games_tour_screen_mode_provider.dart';
import 'package:chessever/screens/tour_detail/games_tour/providers/match_expansion_provider.dart';
import 'package:chessever/screens/tour_detail/games_tour/providers/round_expansion_provider.dart';
import 'package:chessever/screens/tour_detail/games_tour/providers/round_ordering.dart';
import 'package:chessever/screens/tour_detail/games_tour/providers/knockout_stage_round_resolver.dart';
import 'package:chessever/screens/tour_detail/games_tour/utils/knockout_match_detector.dart';
import 'package:chessever/screens/tour_detail/games_tour/widgets/games_tour_content_provider.dart';
import 'package:chessever/screens/tour_detail/games_tour/providers/knockout_tournament_state_provider.dart';
import 'package:flutter/animation.dart';
import 'package:flutter/foundation.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:chessever/repository/supabase/round/round_repository.dart';
import 'package:chessever/repository/supabase/round/round.dart';
import 'package:chessever/screens/tour_detail/provider/tour_detail_screen_provider.dart';
import 'package:chessever/screens/tour_detail/games_tour/providers/live_rounds_id_provider.dart';
import 'package:chessever/screens/tour_detail/games_tour/models/games_app_bar_view_model.dart'; // adjust import path if needed
import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever/repository/supabase/tour/tour.dart';

export 'knockout_tournament_state_provider.dart'
    show shouldIncludeNamedKnockoutStageTour;

const int kPublishedRoundMissingSnapshotTolerance = 5;
const Duration kTournamentRoundsRequestTimeout = Duration(seconds: 10);
const Duration kTournamentRoundSelectionRequestTimeout = Duration(seconds: 2);

/// Sticky user selection
final userSelectedRoundProvider =
    StateProvider<({String id, bool userSelected})?>((ref) => null);

/// Auto-disposed optimized provider
final gamesAppBarProvider =
    StateNotifierProvider<
      _GamesAppBarNotifier,
      AsyncValue<GamesAppBarViewModel>
    >((ref) {
      final tourId = ref.watch(
        tourDetailScreenProvider.select(
          (tourAsync) => tourAsync.valueOrNull?.aboutTourModel.id,
        ),
      );

      return _GamesAppBarNotifier(ref: ref, tourId: tourId);
    });

final gamesAppBarRetryProvider = Provider<Future<void> Function()>((ref) {
  // Resolve the notifier when Retry is clicked. Capturing the tear-off here
  // permanently binds this provider to the first tournament's notifier.
  return () => ref.read(gamesAppBarProvider.notifier).refresh();
});

class _GamesAppBarNotifier
    extends StateNotifier<AsyncValue<GamesAppBarViewModel>> {
  _GamesAppBarNotifier({required this.ref, required this.tourId})
    : _liveRounds = [],
      _roundSortMeta = {},
      super(const AsyncValue.loading()) {
    // Seed from the current value before subscribing — `ref.listen` does not
    // fire for the existing emission, so a freshly recreated notifier (e.g.
    // after a tourDetailScreenProvider republish) would otherwise compute
    // round statuses with `_liveRounds == []` and mark a currently-live
    // round as `upcoming`, hiding it from `visibleRounds`.
    final initialLiveRounds = ref.read(liveRoundsIdProvider).valueOrNull;
    if (initialLiveRounds != null && initialLiveRounds.isNotEmpty) {
      _liveRounds = List.unmodifiable(initialLiveRounds);
    }

    ref.listen<List<String>?>(
      liveRoundsIdProvider.select((a) => a.valueOrNull),
      (_, next) {
        if (!mounted) return;
        if (next != null) _onLiveRoundsChanged(next);
      },
    );

    if (tourId != null) {
      _shouldStreamListener = ref.listen<bool>(shouldStreamProvider, (
        previous,
        next,
      ) {
        if (next) {
          _startRoundRefresh();
        } else {
          _stopRoundRefresh();
        }
      });

      if (ref.read(shouldStreamProvider)) {
        _startRoundRefresh();
      }

      ref.listen<AsyncValue<List<Games>>>(gamesTourProvider(tourId!), (
        previous,
        next,
      ) {
        if (!mounted) return;
        final games = next.valueOrNull;
        if (games == null) return;

        final signature = _roundCountSignature(games);
        if (signature == _lastRoundCountSignature) return;

        _lastRoundCountSignature = signature;
        _refreshSelectionAfterGamesChange();
      });

      ref.listen<KnockoutTournamentState>(
        knockoutTournamentStateProvider(tourId!),
        (previous, next) {
          if (!mounted) return;
          if (previous == null) return;
          // Knockout stages may need rebuilding when their games first
          // arrive. Regular rounds can use the metadata we already have.
          final gamesWereEmpty = previous.allGames.isEmpty;
          final gamesNowAvailable = next.allGames.isNotEmpty;
          if (previous.isKnockout != next.isKnockout ||
              previous.stageName != next.stageName ||
              (next.isKnockout && gamesWereEmpty && gamesNowAvailable)) {
            _load(showLoading: false);
          }
        },
      );
    }

    _load();
  }

  final Ref ref;

  final String? tourId;
  List<String> _liveRounds;
  final Map<String, _RoundSortMeta> _roundSortMeta;
  List<GamesAppBarModel> _knownRoundModels = const <GamesAppBarModel>[];
  final Map<String, int> _roundMissingSnapshotCounts = <String, int>{};
  String? _lastRoundCountSignature;
  String _lastUnknownLiveRoundSignature = '';

  /// The other tours whose stages the selected knockout shows.
  Set<String> _siblingStageTourIds = const <String>{};
  bool _selectionRefreshScheduled = false;
  ProviderSubscription? _shouldStreamListener;
  Timer? _roundRefreshTimer;
  Future<void>? _activeLoad;
  bool _loadCatchUpRequested = false;
  bool _latestShowLoading = true;
  bool _latestScrollSelection = true;

  Future<void> refresh() async {
    if (!mounted) return;
    await _load(showLoading: false);
  }

  void _startRoundRefresh() {
    _stopRoundRefresh();
    // Back-to-back broadcast rounds are the case this cadence exists for: a
    // new round has to show up in the round list while it is starting, not at
    // the next half-minute tick. This query is a handful of rows.
    _roundRefreshTimer = Timer.periodic(const Duration(seconds: 5), (_) {
      if (!mounted) return;
      final id = tourId;
      if (id != null &&
          !ref.read(gamesTourProvider(id).notifier).backgroundRefreshAllowed) {
        return;
      }
      _load(showLoading: false, scrollSelection: false);
    });
  }

  void _stopRoundRefresh() {
    _roundRefreshTimer?.cancel();
    _roundRefreshTimer = null;
  }

  void select(GamesAppBarModel model) {
    // For multi-stage knockouts, dropdown selection should just scroll to that stage
    // NOT navigate to a different tour (all stages are already in the listview)
    // This matches the behavior of regular and group events

    print('🔵 select() called with round: ${model.name} (${model.id})');

    final current = state.valueOrNull;
    if (current == null) {
      print('❌ select() - current state is null, returning early');
      return;
    }

    final counts = _buildRoundGameCounts();
    var targetModel = model;

    // Never allow selecting a round with zero games.
    if (!_hasGames(targetModel.id, counts)) {
      final fallback = _selectAutoRound(current.gamesAppBarModels, counts);
      if (fallback == null) {
        print(
          '⚠️ select() - no selectable non-empty rounds, ignoring selection',
        );
        return;
      }
      print(
        '⚠️ select() - requested empty round (${targetModel.id}), redirecting to ${fallback.id}',
      );
      targetModel = fallback;
    }

    ref.read(userSelectedRoundProvider.notifier).state = (
      id: targetModel.id,
      userSelected: true,
    );

    print('🔵 select() - calling _scrollToRound');
    _scrollToRound(targetModel.id);

    state = AsyncValue.data(
      GamesAppBarViewModel(
        gamesAppBarModels: current.gamesAppBarModels,
        selectedId: targetModel.id,
        userSelectedId: true,
      ),
    );
  }

  void selectSilently(GamesAppBarModel model) {
    final current = state.valueOrNull;
    if (current == null) return;

    state = AsyncValue.data(
      GamesAppBarViewModel(
        gamesAppBarModels: current.gamesAppBarModels,
        selectedId: model.id,
        userSelectedId: false,
      ),
    );
  }

  /// Public method to calculate round index (for use from widget context)
  int calculateRoundIndex(String roundId) {
    return _calculateRoundHeaderIndex(roundId);
  }

  /// Get list of visible round IDs using the same filtering logic as games_tour_content_body.dart
  /// This is used by collapse/expand all buttons to only affect visible rounds
  List<String> getVisibleRoundIds() {
    final vm = state.valueOrNull;
    final allRounds = vm?.gamesAppBarModels ?? [];
    if (allRounds.isEmpty) return [];

    final selectedId = vm?.selectedId;
    final userSelected = vm?.userSelectedId ?? false;
    final screenMode = ref.read(gamesTourScreenModeProvider).valueOrNull;
    final isGroupEvent = screenMode == GamesTourScreenMode.groupEvent;

    final gamesByRound = _buildRoundGameCounts();

    if (isGroupEvent) {
      return allRounds
          .where((round) {
            final gamesInRound = gamesByRound[round.id] ?? 0;
            if (gamesInRound == 0) return false;

            if (userSelected && selectedId == round.id) {
              return true;
            }

            return round.roundStatus != RoundStatus.upcoming;
          })
          .map((round) => round.id)
          .toList();
    }

    // Smart filtering: Match the EXACT logic in games_tour_content_body.dart

    // Check if this is a multi-stage knockout
    final isMultiStageKnockout = allRounds.any(
      (r) => r.id.startsWith('$kKnockoutStagePrefix-'),
    );
    final isPreConfigured = allRounds.every(_hasConfiguredStartTime);
    final hasLiveOrOngoing = allRounds.any(
      (r) =>
          r.roundStatus == RoundStatus.live ||
          r.roundStatus == RoundStatus.ongoing,
    );
    final hasCompleted = allRounds.any(
      (r) => r.roundStatus == RoundStatus.completed,
    );
    final allAreUpcoming = allRounds.every(
      (r) =>
          r.roundStatus == RoundStatus.upcoming ||
          (gamesByRound[r.id] ?? 0) == 0,
    );

    final visibleRounds = allRounds.where((round) {
      final gamesInRound = gamesByRound[round.id] ?? 0;
      if (gamesInRound == 0) return false;

      // For multi-stage knockouts, show ALL stages with games (no status filtering)
      if (isMultiStageKnockout) {
        return true;
      }

      if (isPreConfigured) return true;

      // Always include explicitly user-selected round
      if (userSelected && selectedId == round.id) return true;

      // If all rounds are upcoming, show them all
      if (allAreUpcoming) return true;

      // If there are live/ongoing rounds, hide upcoming
      if (hasLiveOrOngoing) {
        return round.roundStatus != RoundStatus.upcoming;
      }

      // If only completed rounds exist, show completed + first upcoming
      if (hasCompleted && round.roundStatus == RoundStatus.upcoming) {
        final upcomingRounds =
            allRounds
                .where(
                  (r) =>
                      r.roundStatus == RoundStatus.upcoming &&
                      (gamesByRound[r.id] ?? 0) > 0,
                )
                .toList()
              ..sort((a, b) => _compareByStart(a, b, true));
        return upcomingRounds.isNotEmpty && upcomingRounds.first.id == round.id;
      }

      // Show completed/ongoing/live rounds
      return round.roundStatus != RoundStatus.upcoming;
    }).toList();

    return visibleRounds.map((r) => r.id).toList();
  }

  /// Get match keys for knockout sections that are currently visible in the list.
  /// Collapse/expand actions should follow the sections the user can currently see.
  List<String> getVisibleMatchKeys([Iterable<String>? visibleRoundIds]) {
    final knockoutState = tourId != null
        ? ref.read(knockoutTournamentStateProvider(tourId!))
        : const KnockoutTournamentState.empty();

    // We only care about match keys if it's a knockout tournament
    if (!knockoutState.isKnockout) {
      return [];
    }

    final targetRoundIds = (visibleRoundIds ?? getVisibleRoundIds()).toSet();
    if (targetRoundIds.isEmpty) return [];

    final matchKeys = <String>[];
    final gamesData = ref.read(gamesTourScreenProvider).valueOrNull;
    final allGames = gamesData?.gamesTourModels ?? [];
    final roundModels = state.valueOrNull?.gamesAppBarModels ?? const [];
    final knownTourIds =
        ref
            .read(tourDetailScreenProvider)
            .valueOrNull
            ?.tours
            .map((tour) => tour.tour.id) ??
        const <String>[];

    for (final roundId in targetRoundIds) {
      if (!_isKnockoutRound(roundId)) {
        continue;
      }

      List<GamesTourModel> roundGames;
      if (roundId.startsWith('$kKnockoutStagePrefix-')) {
        final round = roundModels
            .where((model) => model.id == roundId)
            .firstOrNull;
        if (round == null || tourId == null) continue;
        roundGames = itemsForTournamentDisplayRound<GamesTourModel>(
          round: round,
          selectedTourId: tourId!,
          knownTourIds: knownTourIds,
          selectedTourItems: allGames,
          sourceRoundIdOf: (game) => game.roundId,
          siblingTourItems: _readTourGameModels,
        );
      } else if (roundId.toLowerCase().startsWith('knockout-round-')) {
        roundGames = allGames;
      } else {
        roundGames = allGames.where((g) => g.roundId == roundId).toList();
      }

      if (roundGames.isEmpty) continue;

      final matches = KnockoutMatchDetector.groupByMatches(roundGames);
      matchKeys.addAll(matches.keys);
    }

    return matchKeys;
  }

  /// Get all rounds that currently have games in the Games tab dataset.
  /// This is used by the menu actions so "Expand all" / "Collapse all"
  /// always affect the full list dataset, not only the currently visible slice.
  List<String> getAllRoundIdsWithGames() {
    final vm = state.valueOrNull;
    final allRounds = vm?.gamesAppBarModels ?? [];
    if (allRounds.isEmpty) return [];

    final gamesByRound = _buildRoundGameCounts();

    return allRounds
        .where((round) => (gamesByRound[round.id] ?? 0) > 0)
        .map((round) => round.id)
        .toList(growable: false);
  }

  Future<void> _scrollToRound(String roundId) async {
    if (!mounted) return;
    final scopeId = ref.read(gamesTourScrollScopeProvider);
    print('🔵 _scrollToRound - scopeId: $scopeId');

    // Retry with increasing delays to handle category switches where games
    // haven't loaded yet. Re-compute the index each attempt since game data
    // may arrive between retries.
    const maxAttempts = 10;
    const retryDelays = [50, 100, 150, 200, 300, 400, 500, 600, 800, 1000];

    for (int attempt = 0; attempt < maxAttempts; attempt++) {
      if (attempt > 0) {
        await Future.delayed(Duration(milliseconds: retryDelays[attempt]));
      }
      if (!mounted) return;

      final scrollProvider = ref.read(
        gamesTourScrollProvider(scopeId).notifier,
      );
      final controller = scrollProvider.state;
      final itemIndex = _calculateRoundHeaderIndex(roundId);

      print(
        '🎯 Scroll attempt ${attempt + 1}: roundId=$roundId, index=$itemIndex, attached=${controller.isAttached}',
      );

      if (itemIndex < 0) {
        // Games not loaded yet or round not found — retry
        print('⏳ _scrollToRound - index < 0, retrying...');
        continue;
      }

      if (!controller.isAttached) {
        // Controller not ready — retry
        print('⏳ _scrollToRound - controller not attached, retrying...');
        continue;
      }

      // Ready to scroll
      scrollProvider.startProgrammaticScroll(targetRoundId: roundId);

      // Small delay to ensure layout is stable
      await Future.delayed(const Duration(milliseconds: 50));
      if (!mounted) return;

      if (controller.isAttached) {
        try {
          print('🎯 Executing jumpTo(index: $itemIndex)');
          controller.jumpTo(index: itemIndex, alignment: 0.0);
          print('✅ jumpTo completed successfully');
        } catch (e) {
          print('⚠️ jumpTo failed: $e, trying scrollTo...');
          try {
            controller.scrollTo(
              index: itemIndex,
              duration: const Duration(milliseconds: 300),
              curve: Curves.easeInOut,
              alignment: 0.0,
            );
          } catch (e2) {
            print('❌ scrollTo also failed: $e2');
          }
        }
      }

      scrollProvider.endProgrammaticScroll();
      return; // Success — exit retry loop
    }

    print(
      '❌ _scrollToRound - gave up after $maxAttempts attempts for roundId=$roundId',
    );
  }

  /// Extract round number from round name (e.g., "Round 9" -> 9, "round7" -> 7)
  int? _extractRoundNumber(String roundName) {
    return _parseRoundNumber(roundName);
  }

  /// Extract game number from round name (e.g., "Round 6 - Game 2" -> 2)
  int? _extractGameNumber(String roundName) {
    return _parseGameNumber(roundName);
  }

  /// Helper to check if a round ID indicates a knockout format
  bool _isKnockoutRound(String roundId) {
    final id = roundId.toLowerCase();
    return id.startsWith('$kKnockoutStagePrefix-') ||
        id.startsWith('knockout-round-');
  }

  int _calculateRoundHeaderIndex(String roundId) {
    final vm = state.valueOrNull;
    final allRounds = vm?.gamesAppBarModels ?? [];
    final selectedId = vm?.selectedId;
    final userSelected = vm?.userSelectedId ?? false;

    // Smart filtering: Match the EXACT logic in games_tour_content_body.dart
    final gamesByRound = _buildRoundGameCounts();

    // Check if this is a multi-stage knockout (same check as in games_tour_content_body.dart)
    final isMultiStageKnockout = allRounds.any(
      (r) => r.id.startsWith('$kKnockoutStagePrefix-'),
    );
    final isPreConfigured = allRounds.every(_hasConfiguredStartTime);
    final hasLiveOrOngoing = allRounds.any(
      (r) =>
          r.roundStatus == RoundStatus.live ||
          r.roundStatus == RoundStatus.ongoing,
    );
    final hasCompleted = allRounds.any(
      (r) => r.roundStatus == RoundStatus.completed,
    );
    final allAreUpcoming = allRounds.every(
      (r) =>
          r.roundStatus == RoundStatus.upcoming ||
          (gamesByRound[r.id] ?? 0) == 0,
    );

    final rounds = allRounds.where((round) {
      final gamesInRound = gamesByRound[round.id] ?? 0;
      if (gamesInRound == 0) return false;

      // For multi-stage knockouts, show ALL stages with games (no status filtering)
      // This matches the logic in games_tour_content_body.dart line 115-117
      if (isMultiStageKnockout) {
        return true;
      }

      if (isPreConfigured) return true;

      if (userSelected && selectedId == round.id) return true;

      if (allAreUpcoming) return true;

      if (hasLiveOrOngoing) {
        return round.roundStatus != RoundStatus.upcoming;
      }

      if (hasCompleted && round.roundStatus == RoundStatus.upcoming) {
        final upcomingRounds =
            allRounds
                .where(
                  (r) =>
                      r.roundStatus == RoundStatus.upcoming &&
                      (gamesByRound[r.id] ?? 0) > 0,
                )
                .toList()
              ..sort((a, b) => _compareByStart(a, b, true));
        return upcomingRounds.isNotEmpty && upcomingRounds.first.id == round.id;
      }

      return round.roundStatus != RoundStatus.upcoming;
    }).toList();

    // Check if we're in group event mode
    final screenMode = ref.read(gamesTourScreenModeProvider).valueOrNull;
    final isGroupEvent = screenMode == GamesTourScreenMode.groupEvent;
    final viewMode = ref.read(gamesListViewModeProvider);
    final bool isGrid = viewMode == GamesListViewMode.chessBoardGrid;

    // Read round expansion state to match games_list_view.dart behavior
    final roundExpansionState = ref.read(roundExpansionProvider);

    // Check for 1v1 match format score card (adds 1 item at top)
    final knockoutState = tourId != null
        ? ref.read(knockoutTournamentStateProvider(tourId!))
        : const KnockoutTournamentState.empty();
    final isKnockoutTournament = knockoutState.isKnockout;
    int matchFormatOffset = 0;
    if (!isKnockoutTournament && tourId != null) {
      final tourDetail = ref.read(tourDetailScreenProvider).valueOrNull;
      final allTours = tourDetail?.tours ?? [];
      final currentTour = allTours
          .where((t) => t.tour.id == tourId)
          .firstOrNull
          ?.tour;
      final formatString = currentTour?.info.format;
      final allGameModels =
          ref.read(gamesTourScreenProvider).valueOrNull?.gamesTourModels ??
          const <GamesTourModel>[];
      if (KnockoutMatchDetector.isMatchFormat(formatString, allGameModels)) {
        matchFormatOffset = 1;
      }
    }

    print(
      '📊 Index calculation - Target: $roundId, Mode: ${isGroupEvent ? "Group" : "Regular"}, Grid: $isGrid',
    );

    int index = matchFormatOffset;

    for (final round in rounds) {
      // If this is the round we want to scroll to, return the index of its header.
      if (round.id == roundId) {
        print('✅ Found target round "${round.name}" at index: $index');
        return index;
      }

      // Count items in this round (header + content items)
      int itemCount = 1; // header

      // Check if round is expanded (default is true, matching games_list_view.dart)
      final isRoundExpanded = roundExpansionState[round.id] ?? true;

      // If round is collapsed, only count the header (skip games)
      if (!isRoundExpanded) {
        print('   Round "${round.name}": collapsed, only header = 1 item');
        index += itemCount;
        continue;
      }

      if (isGroupEvent) {
        // For group events, count team matchup cards
        final gamesData = ref.read(gamesTourScreenProvider).valueOrNull;
        if (gamesData != null) {
          final grouped = ref
              .read(gamesTourContentProvider)
              .getGroupHeader(
                selectedRoundId: round.id,
                gamesScreenModel: gamesData,
              );
          final cardCount = grouped.keys.length;
          itemCount += cardCount; // number of team matchup cards
          print(
            '   Round "${round.name}": 1 header + $cardCount cards = $itemCount items',
          );
        }
      } else {
        // For regular events, need to check if it's a knockout round
        List<GamesTourModel> roundGames;

        // Special handling for knockout stage-based rounds
        if (round.id.startsWith('$kKnockoutStagePrefix-')) {
          final selectedTourId = tourId;
          if (selectedTourId == null) return -1;
          final selectedItems =
              ref.read(gamesTourScreenProvider).valueOrNull?.gamesTourModels ??
              const <GamesTourModel>[];
          final knownTourIds =
              ref
                  .read(tourDetailScreenProvider)
                  .valueOrNull
                  ?.tours
                  .map((tour) => tour.tour.id) ??
              const <String>[];
          roundGames = itemsForTournamentDisplayRound<GamesTourModel>(
            round: round,
            selectedTourId: selectedTourId,
            knownTourIds: knownTourIds,
            selectedTourItems: selectedItems,
            sourceRoundIdOf: (game) => game.roundId,
            siblingTourItems: _readTourGameModels,
          );
        } else {
          // Regular rounds: match by round ID
          roundGames =
              ref
                  .read(gamesTourScreenProvider)
                  .valueOrNull
                  ?.gamesTourModels
                  .where((g) => g.roundId == round.id)
                  .toList() ??
              [];
        }

        // Check if this is a knockout round (needs match headers)
        final isKnockoutRound = _isKnockoutRound(round.id);

        if (isKnockoutRound && roundGames.isNotEmpty) {
          // Knockout format: count match headers + games within each match
          final matches = KnockoutMatchDetector.groupByMatches(roundGames);
          final expansionState = ref.read(matchExpansionProvider);

          for (final entry in matches.entries) {
            final matchKey = entry.key;
            final matchGames = entry.value;
            final isExpanded = resolveMatchExpansionState(
              expansionState,
              matchKey,
            );

            itemCount++; // match header

            // Only count games if match is expanded
            if (isExpanded) {
              if (isGrid) {
                itemCount += (matchGames.length / 2).ceil();
              } else {
                itemCount += matchGames.length;
              }
            }
          }

          print(
            '   Round "${round.name}": 1 header + ${matches.length} match headers + games = $itemCount items',
          );
        } else {
          // Regular format: just count games
          final gamesInRound = roundGames.length;

          if (isGrid) {
            // grid: ceil(games/2) rows (each row holds up to 2 games)
            final rows = (gamesInRound / 2).ceil();
            itemCount += rows;
            print(
              '   Round "${round.name}": 1 header + $rows rows ($gamesInRound games) = $itemCount items',
            );
          } else {
            // list: one item per game
            itemCount += gamesInRound;
            print(
              '   Round "${round.name}": 1 header + $gamesInRound games = $itemCount items',
            );
          }
        }
      }

      index += itemCount;
    }

    return -1; // not found
  }

  Future<void> _load({bool showLoading = true, bool scrollSelection = true}) {
    _latestShowLoading = showLoading;
    _latestScrollSelection = scrollSelection;

    final activeLoad = _activeLoad;
    if (activeLoad != null) {
      _loadCatchUpRequested = true;
      return activeLoad;
    }

    final completer = Completer<void>();
    _activeLoad = completer.future;
    unawaited(_drainLoads(completer));
    return completer.future;
  }

  Future<void> _drainLoads(Completer<void> completer) async {
    do {
      _loadCatchUpRequested = false;
      final showLoading = _latestShowLoading;
      final scrollSelection = _latestScrollSelection;
      await _performLoad(
        showLoading: showLoading,
        scrollSelection: scrollSelection,
      );
    } while (_loadCatchUpRequested && mounted);

    _activeLoad = null;
    completer.complete();
  }

  bool _initialLoad = true;

  Future<void> _performLoad({
    required bool showLoading,
    required bool scrollSelection,
  }) async {
    if (!mounted) return;
    if (tourId == null) {
      if (showLoading) {
        state = const AsyncValue.loading();
      }
      return;
    }

    if (showLoading) {
      state = const AsyncValue.loading();
    }
    try {
      final repo = ref.read(roundRepositoryProvider);
      final initial = _initialLoad;
      _initialLoad = false;
      final rounds = await (initial
          ? ref.read(gamesTourProvider(tourId!).notifier).initialRounds
          : repo
                .getRoundsByTourId(tourId!)
                .timeout(kTournamentRoundsRequestTimeout));
      if (!mounted) return;
      ref
          .read(gamesTourProvider(tourId!).notifier)
          .noteRounds(rounds);

      _roundSortMeta.addEntries(
        rounds.map(
          (round) => MapEntry(round.id, _RoundSortMeta.fromRound(round)),
        ),
      );

      final models = rounds
          .map((r) => GamesAppBarModel.fromRound(r, _liveRounds))
          .toList();

      // Check if this is a knockout tournament and group sub-rounds
      final incomingModels = await _processKnockoutRoundsIfNeeded(
        models,
        sourceRounds: rounds,
      );
      if (!mounted) return;
      final processedModels = mergePublishedRoundModels(
        previous: _knownRoundModels,
        incoming: incomingModels,
        liveRoundIds: _liveRounds,
        missingSnapshotCounts: _roundMissingSnapshotCounts,
      );

      final previouslyRepresentedIds = <String>{
        for (final model in _knownRoundModels) ..._representedRoundIds(model),
      };
      final retainedRepresentedIds = <String>{
        for (final model in processedModels) ..._representedRoundIds(model),
      };
      for (final prunedId in previouslyRepresentedIds.difference(
        retainedRepresentedIds,
      )) {
        _roundSortMeta.remove(prunedId);
      }

      _sortRounds(processedModels);
      _knownRoundModels = List<GamesAppBarModel>.unmodifiable(processedModels);

      await _applySelectionFrom(
        processedModels,
        tourId!,
        scrollSelection: scrollSelection,
      );
    } catch (e, st) {
      if (!mounted) return;
      if (!showLoading && state.valueOrNull != null) {
        debugPrint('GamesAppBarNotifier: background refresh failed: $e');
        return;
      }
      debugPrint('GamesAppBarNotifier: initial load failed for $tourId: $e');
      state = AsyncValue.error(e, st);
    }
  }

  /// Process knockout tournament rounds: group sub-rounds into logical tournament rounds
  /// For knockout tournaments, check if we're in a group event with multiple stages.
  /// If so, create separate dropdown items for each stage (Round 1, Round 2, etc.).
  /// Otherwise, aggregate all sub-rounds (game-1, game-2, tiebreak-*) into a single item.
  Future<List<GamesAppBarModel>> _processKnockoutRoundsIfNeeded(
    List<GamesAppBarModel> models, {
    List<Round> sourceRounds = const <Round>[],
  }) async {
    _siblingStageTourIds = const <String>{};
    if (models.isEmpty) return models;

    final knockoutState = tourId != null
        ? ref.read(knockoutTournamentStateProvider(tourId!))
        : const KnockoutTournamentState.empty();

    if (!knockoutState.isKnockout) return models;

    // Check if we're in a group event with multiple tours (stages)
    final tourDetail = ref.read(tourDetailScreenProvider).valueOrNull;
    final allTours = tourDetail?.tours ?? [];

    print('🔍 Total tours in tourDetail: ${allTours.length}');
    for (final t in allTours) {
      print(
        '    - ${t.tour.name} (ID: ${t.tour.id}, groupBroadcastId: ${t.tour.groupBroadcastId})',
      );
    }

    // If there are multiple tours with the same group_broadcast_id, treat each as a stage
    final currentTour = allTours
        .where((t) => t.tour.id == tourId)
        .firstOrNull
        ?.tour;
    final groupBroadcastId = currentTour?.groupBroadcastId;

    print('🔑 Current tour ID: $tourId, groupBroadcastId: $groupBroadcastId');

    if (currentTour != null &&
        groupBroadcastId != null &&
        groupBroadcastId.isNotEmpty) {
      // The knockout stages of the selected section. One alone is grouped by
      // its rounds' names below, whatever else the broadcast holds.
      final groupTours = allTours
          .where(
            (t) =>
                t.tour.groupBroadcastId == groupBroadcastId &&
                isKnockoutStageOfSection(currentTour, t.tour),
          )
          .toList();

      print(
        '📊 Found ${groupTours.length} tours with groupBroadcastId: $groupBroadcastId',
      );

      if (groupTours.length > 1) {
        // Multiple stages detected - create separate dropdown items for each
        final allStageModels = <GamesAppBarModel>[];

        // Sort group tours by start date (descending - most recent first) for proper dropdown order
        groupTours.sort((a, b) {
          final aDate = a.tour.dates.isNotEmpty
              ? a.tour.dates.first
              : DateTime(1970);
          final bDate = b.tour.dates.isNotEmpty
              ? b.tour.dates.first
              : DateTime(1970);
          return bDate.compareTo(aDate); // Descending order
        });

        print(
          '🏆 Processing ${groupTours.length} tours in group broadcast (sorted by date descending)',
        );

        _siblingStageTourIds = {
          for (final stage in groupTours)
            if (stage.tour.id != tourId) stage.tour.id,
        };
        final siblingRounds = await ref
            .read(roundRepositoryProvider)
            .getRoundsByTourIds(_siblingStageTourIds.toList(growable: false))
            .timeout(kTournamentRoundsRequestTimeout);
        if (!mounted) return models;
        // The selected tour's own rounds were read just now.
        final roundsByTourId = {tourId!: sourceRounds, ...siblingRounds};

        for (final tourModel in groupTours) {
          final tour = tourModel.tour;
          print('  📋 Tour: ${tour.name} (ID: ${tour.id})');

          final stageRounds = roundsByTourId[tour.id] ?? const <Round>[];
          final stageRoundModels = stageRounds
              .map((r) => GamesAppBarModel.fromRound(r, _liveRounds))
              .toList();

          if (stageRoundModels.isEmpty) {
            print('    ❌ No rounds found, skipping');
            continue;
          }

          // Show ALL stages in dropdown, regardless of games (like 'about' tab does)
          final tourStatus = tourModel.roundStatus;
          print(
            '    ✓ Has ${stageRoundModels.length} rounds, status: $tourStatus',
          );

          // Determine aggregated status for this stage
          RoundStatus stageStatus = RoundStatus.ongoing;
          if (stageRoundModels.any((m) => m.roundStatus == RoundStatus.live)) {
            stageStatus = RoundStatus.live;
          } else if (stageRoundModels.any(
            (m) => m.roundStatus == RoundStatus.ongoing,
          )) {
            stageStatus = RoundStatus.ongoing;
          } else if (stageRoundModels.every(
            (m) => m.roundStatus == RoundStatus.completed,
          )) {
            stageStatus = RoundStatus.completed;
          } else if (stageRoundModels.every(
            (m) => m.roundStatus == RoundStatus.upcoming,
          )) {
            stageStatus = RoundStatus.upcoming;
          }

          // Use the freshest date available to describe this stage (round or tour level)
          final stageStartsAt = _resolveStageStartDate(
            tour: tour,
            stageRoundModels: stageRoundModels,
            gameRoundIds: ref
                .read(knockoutTournamentStateProvider(tour.id))
                .allGames
                .map((game) => game.roundId)
                .toSet(),
          );

          // Extract stage name directly from tour name (e.g., "FIDE World Cup 2025 | Round 1" -> "Round 1")
          final stageName = tour.name.contains('|')
              ? tour.name.split('|').last.trim()
              : tour.name;

          print('    ✅ Created stage: "$stageName" (status: $stageStatus)');

          final stageId = '$kKnockoutStagePrefix-${tour.id}';

          // Add metadata for this synthetic stage ID to enable proper sorting
          _roundSortMeta[stageId] = _RoundSortMeta(
            slug: tour.slug,
            createdAt: tour.createdAt,
            startsAt: stageStartsAt,
            roundNumber: _parseRoundNumber(stageName),
            gameNumber: null,
          );

          allStageModels.add(
            GamesAppBarModel(
              id: stageId,
              name: stageName,
              startsAt: stageStartsAt,
              roundStatus: stageStatus,
              sourceRoundIds: stageRoundModels
                  .expand(_representedRoundIds)
                  .toSet()
                  .toList(growable: false),
            ),
          );
        }

        // The stages' games exist by now; reading them above started them.
        for (final id in _siblingStageTourIds) {
          final rounds = roundsByTourId[id];
          if (rounds != null && ref.exists(gamesTourProvider(id))) {
            ref.read(gamesTourProvider(id).notifier).noteRounds(rounds);
          }
        }

        print('🎯 Total stages created: ${allStageModels.length}');
        for (final stage in allStageModels) {
          print('   - ${stage.name} (${stage.roundStatus})');
        }

        // Return all stages - dropdown shows all, listview shows current
        // When user selects different stage, navigation happens via select() method
        if (allStageModels.isNotEmpty) {
          return allStageModels;
        }
      }
    }

    // Single-tour knockout (phone 40.5.8): every published source round
    // joins its logical stage by name, through the same resolver as the
    // bracket, so "Finals | Game 1", "Finals | Game 2" and "Finals | Eşitlik
    // Bozma Maçları" are one row and each match holds all its games. Games
    // only report which rounds have content; they never decide whether a
    // stage exists, so a scheduled stage keeps its row before its boards.
    final logicalStageGroups = groupSingleTourKnockoutSourceRounds(
      sourceRounds: sourceRounds,
      roundModels: models,
      gameRoundIds: knockoutState.allGames.map((game) => game.roundId),
      tourName: currentTour?.name,
    );

    if (logicalStageGroups.isNotEmpty) {
      final stageRows = buildSingleTourKnockoutStageRows(
        logicalStageGroups,
        tourId: tourId ?? 'stage',
      );
      for (final row in stageRows) {
        _roundSortMeta[row.model.id] = _RoundSortMeta(
          slug: row.stageKey,
          createdAt: row.createdAt,
          startsAt: row.model.startsAt,
          roundNumber: _parseRoundNumber(row.model.name),
          gameNumber: null,
        );
      }
      return [for (final row in stageRows) row.model];
    }

    // Ultimate fallback: aggregate all rounds into one
    final roundName =
        knockoutState.stageName ??
        ref.read(tourDetailScreenProvider).value?.aboutTourModel.name ??
        'Round';

    // Determine the aggregated round status
    RoundStatus roundStatus = RoundStatus.ongoing;
    if (models.any((m) => m.roundStatus == RoundStatus.live)) {
      roundStatus = RoundStatus.live;
    } else if (models.any((m) => m.roundStatus == RoundStatus.ongoing)) {
      roundStatus = RoundStatus.ongoing;
    } else if (models.every((m) => m.roundStatus == RoundStatus.completed)) {
      roundStatus = RoundStatus.completed;
    } else if (models.every((m) => m.roundStatus == RoundStatus.upcoming)) {
      roundStatus = RoundStatus.upcoming;
    }

    // Use the latest event datetime across all sub-rounds.
    final startsAt = models
        .map((m) => m.startsAt)
        .whereType<DateTime>()
        .fold<DateTime?>(null, (latest, date) {
          if (latest == null) return date;
          return date.isAfter(latest) ? date : latest;
        });

    // Get created date from latest sub-round
    final createdAt =
        models
            .map((m) => _roundSortMeta[m.id]?.createdAt)
            .whereType<DateTime>()
            .fold<DateTime?>(null, (latest, date) {
              if (latest == null) return date;
              return date.isAfter(latest) ? date : latest;
            }) ??
        DateTime.now();

    final logicalRoundId = '$kKnockoutStagePrefix-${tourId ?? 'stage'}';

    // Add metadata for this synthetic single-stage ID to enable proper sorting
    _roundSortMeta[logicalRoundId] = _RoundSortMeta(
      slug: models.firstOrNull != null
          ? _roundSortMeta[models.first.id]?.slug ?? ''
          : '',
      createdAt: createdAt,
      startsAt: startsAt,
      roundNumber: _parseRoundNumber(roundName),
      gameNumber: null,
    );

    // Create a single logical tournament round from all sub-rounds
    final logicalRound = GamesAppBarModel(
      id: logicalRoundId,
      name: roundName,
      startsAt: startsAt,
      roundStatus: roundStatus,
      sourceRoundIds: models
          .expand(_representedRoundIds)
          .toSet()
          .toList(growable: false),
    );

    return [logicalRound];
  }

  Map<String, int> _buildRoundGameCounts([List<GamesAppBarModel>? incoming]) {
    final isKnockout =
        tourId != null
            ? ref.read(knockoutTournamentStateProvider(tourId!)).isKnockout
            : false;

    if (isKnockout) {
      // On first load there is no published stage list or sorted screen
      // model yet. Count the new stages against their actual source games.
      final models =
          incoming ??
          state.valueOrNull?.gamesAppBarModels ??
          const <GamesAppBarModel>[];
      final games =
          ref.read(gamesTourScreenProvider).valueOrNull?.gamesTourModels ??
          ref.read(knockoutTournamentStateProvider(tourId!)).allGames;
      final knownTourIds =
          ref
              .read(tourDetailScreenProvider)
              .valueOrNull
              ?.tours
              .map((tour) => tour.tour.id) ??
          const <String>[];
      return <String, int>{
        for (final model in models)
          model.id: itemsForTournamentDisplayRound<GamesTourModel>(
            round: model,
            selectedTourId: tourId!,
            knownTourIds: knownTourIds,
            selectedTourItems: games,
            sourceRoundIdOf: (game) => game.roundId,
            siblingTourItems: _readTourGameModels,
          ).length,
      };
    } else {
      // Regular tournaments - count by actual round ID
      final rawGames = tourId == null
          ? null
          : ref.read(gamesTourProvider(tourId!)).value;
      if (rawGames != null) {
        final counts = <String, int>{};
        for (final game in rawGames) {
          counts.update(game.roundId, (value) => value + 1, ifAbsent: () => 1);
        }
        return counts;
      }

      final games =
          ref.read(gamesTourScreenProvider).valueOrNull?.gamesTourModels ??
          const <GamesTourModel>[];

      final counts = <String, int>{};
      for (final game in games) {
        counts.update(game.roundId, (value) => value + 1, ifAbsent: () => 1);
      }
      return counts;
    }
  }

  /// Per round: whether every board is decided, and whether any board has
  /// moved or been decided. Published pairings alone are not play, so a round
  /// that holds only pairings stays the next round (see
  /// [pickUpcomingRoundForPromotion]) whatever its date says.
  _RoundProgress _buildRoundProgress(List<GamesAppBarModel> models) {
    final isKnockout = tourId != null
        ? ref.read(knockoutTournamentStateProvider(tourId!)).isKnockout
        : false;
    final boardStates = _buildRoundBoardStates(models, isKnockout: isKnockout);
    bool isComplete(GamesAppBarModel model) {
      final boards = boardStates[model.id] ?? const <_RoundBoardState>[];
      if (boards.isEmpty) {
        return !isKnockout && model.roundStatus == RoundStatus.completed;
      }
      return boards.every((board) => board.finished);
    }

    return (
      completion: <String, bool>{
        for (final model in models) model.id: isComplete(model),
      },
      activity: <String, bool>{
        for (final model in models)
          model.id: (boardStates[model.id] ?? const <_RoundBoardState>[]).any(
            (board) => board.finished || board.moved,
          ),
      },
    );
  }

  Map<String, List<_RoundBoardState>> _buildRoundBoardStates(
    List<GamesAppBarModel> models, {
    required bool isKnockout,
  }) {
    if (isKnockout && tourId != null) {
      final games =
          ref.read(gamesTourScreenProvider).valueOrNull?.gamesTourModels ??
          ref.read(knockoutTournamentStateProvider(tourId!)).allGames;
      final knownTourIds =
          ref
              .read(tourDetailScreenProvider)
              .valueOrNull
              ?.tours
              .map((tour) => tour.tour.id) ??
          const <String>[];
      return <String, List<_RoundBoardState>>{
        for (final model in models)
          model.id: [
            for (final game in itemsForTournamentDisplayRound<GamesTourModel>(
              round: model,
              selectedTourId: tourId!,
              knownTourIds: knownTourIds,
              selectedTourItems: games,
              sourceRoundIdOf: (game) => game.roundId,
              siblingTourItems: _readTourGameModels,
            ))
              _RoundBoardState.of(game.gameStatus, game.lastMove),
          ],
      };
    }

    final rawGames = tourId == null
        ? null
        : ref.read(gamesTourProvider(tourId!)).valueOrNull;
    if (rawGames != null) {
      return <String, List<_RoundBoardState>>{
        for (final model in models)
          model.id: [
            for (final game in rawGames)
              if (game.roundId == model.id)
                _RoundBoardState.of(
                  GameStatus.fromString(game.status),
                  game.lastMove,
                ),
          ],
      };
    }

    final games =
        ref.read(gamesTourScreenProvider).valueOrNull?.gamesTourModels ??
        const <GamesTourModel>[];
    return <String, List<_RoundBoardState>>{
      for (final model in models)
        model.id: [
          for (final game in games)
            if (game.roundId == model.id)
              _RoundBoardState.of(game.gameStatus, game.lastMove),
        ],
    };
  }

  List<GamesTourModel> _readTourGameModels(String sourceTourId) {
    final rawGames =
        ref.read(gamesTourProvider(sourceTourId)).valueOrNull ??
        const <Games>[];
    final models = <GamesTourModel>[];
    for (final game in rawGames) {
      try {
        models.add(GamesTourModel.fromGame(game));
      } catch (_) {
        // Keep malformed source rows from breaking sibling-stage presentation.
      }
    }
    return models;
  }

  bool _hasGames(String roundId, Map<String, int> counts) =>
      (counts[roundId] ?? 0) > 0;

  GamesAppBarModel? _pickRoundModelByStatus(
    List<GamesAppBarModel> models,
    Map<String, int> counts,
    RoundStatus status,
  ) {
    final candidates = models
        .where((m) => m.roundStatus == status && _hasGames(m.id, counts))
        .toList();
    if (candidates.isEmpty) return null;

    final bool ascending = status == RoundStatus.upcoming;
    candidates.sort((a, b) => _compareByStart(a, b, ascending));
    return candidates.first;
  }

  int _compareByStart(GamesAppBarModel a, GamesAppBarModel b, bool ascending) {
    final aStart = _roundEventDateTime(a);
    final bStart = _roundEventDateTime(b);

    // An undated round goes after every dated one in either direction.
    if (aStart == null && bStart != null) return 1;
    if (bStart == null && aStart != null) return -1;

    int compare;
    if (aStart == null || bStart == null) {
      compare = a.name.compareTo(b.name);
    } else {
      compare = aStart.compareTo(bStart);
      if (compare == 0) {
        compare = a.name.compareTo(b.name);
      }
    }

    return ascending ? compare : -compare;
  }

  DateTime? _roundEventDateTime(GamesAppBarModel model) {
    final meta = _roundSortMeta[model.id];
    return meta?.startsAt ?? model.startsAt ?? meta?.createdAt;
  }

  /// Latest played-game move time per match-play round. Non-match-play rounds
  /// (and non-knockout events) return empty so their scheduled dates stay
  /// authoritative.
  Map<String, DateTime> _buildRoundMatchPlayLatestActivity(
    List<GamesAppBarModel> models,
  ) {
    if (tourId == null) return const <String, DateTime>{};
    final isKnockout =
        ref.read(knockoutTournamentStateProvider(tourId!)).isKnockout;
    if (!isKnockout) return const <String, DateTime>{};
    final rawGames = ref.read(gamesTourProvider(tourId!)).valueOrNull;
    if (rawGames == null || rawGames.isEmpty) return const <String, DateTime>{};

    final gamesBySourceRound = <String, List<Games>>{};
    for (final game in rawGames) {
      gamesBySourceRound
          .putIfAbsent(game.roundId, () => <Games>[])
          .add(game);
    }

    final result = <String, DateTime>{};
    for (final model in models) {
      final roundGames = <Games>[
        for (final sourceId in _representedRoundIds(model))
          ...?gamesBySourceRound[sourceId],
      ];
      final latest = matchPlayRoundLatestActivity(
        roundGames,
        matchPlayFactsOfRawGame,
      );
      if (latest != null) {
        result[model.id] = latest;
      }
    }
    return result;
  }

  /// [roundEventDate] for this event's rows: a stray round the feed added
  /// with no start and no boards must not read as started when it was
  /// created and sit above the round being played (Turkish Championship 2026,
  /// "Tiebreak 1 | Game 2"). Match-play stages spanning multiple days use the
  /// later of their scheduled time and their latest played move time.
  RoundDateResolver _eventDateResolver(
    Map<String, int> counts, {
    Map<String, DateTime> matchPlayActivity = const <String, DateTime>{},
  }) {
    final gamesByRound = groupBy(
      ref.read(gamesTourProvider(tourId ?? '')).valueOrNull ?? const <Games>[],
      (game) => game.roundId,
    );
    return (model) {
      final meta = _roundSortMeta[model.id];
      final base = roundStartFromGames(
        roundEventDate(
          model,
          metaStartsAt: meta?.startsAt,
          createdAt: meta?.createdAt,
          hasGames: _hasGames(model.id, counts),
        ),
        [
          for (final game in gamesByRound[model.id] ?? const <Games>[])
            (
              dateStart: game.dateStart,
              timeStart: game.timeStart,
              lastMoveTime: game.lastMoveTime,
            ),
        ],
      );
      final latest = matchPlayActivity[model.id];
      if (latest == null) return base;
      if (base == null || latest.isAfter(base)) return latest;
      return base;
    };
  }

  bool _hasConfiguredStartTime(GamesAppBarModel model) {
    final meta = _roundSortMeta[model.id];
    return meta?.startsAt != null || model.startsAt != null;
  }

  GamesAppBarModel? _selectAutoRound(
    List<GamesAppBarModel> models,
    Map<String, int> counts,
  ) {
    final progress = _buildRoundProgress(models);
    final matchPlayActivity = _buildRoundMatchPlayLatestActivity(models);
    return pickPreferredRoundForSelection(
      models,
      resolveDate: _eventDateResolver(
        counts,
        matchPlayActivity: matchPlayActivity,
      ),
      hasGames: (model) => _hasGames(model.id, counts),
      isRoundFullyPlayed: (model) => progress.completion[model.id] ?? false,
      hasStartedActivity: (model) => progress.activity[model.id] ?? false,
    );
  }

  void _sortRounds(List<GamesAppBarModel> models) {
    final counts = _buildRoundGameCounts(models);
    final progress = _buildRoundProgress(models);
    final matchPlayActivity = _buildRoundMatchPlayLatestActivity(models);
    final sorted = sortRoundsForDisplay(
      models,
      resolveDate: _eventDateResolver(
        counts,
        matchPlayActivity: matchPlayActivity,
      ),
      hasGames: (model) => _hasGames(model.id, counts),
      isRoundFullyPlayed: (model) => progress.completion[model.id] ?? false,
      hasStartedActivity: (model) => progress.activity[model.id] ?? false,
    );
    models
      ..clear()
      ..addAll(sorted);
  }

  void _refreshSelectionAfterGamesChange() {
    if (_selectionRefreshScheduled) return;
    _selectionRefreshScheduled = true;

    Future.microtask(() async {
      _selectionRefreshScheduled = false;
      if (!mounted || tourId == null) return;

      final current = state.valueOrNull;
      final games = ref.read(gamesTourProvider(tourId!)).valueOrNull;
      if (current == null || games == null || games.isEmpty) return;

      final knownRoundIds =
          current.gamesAppBarModels.map((model) => model.id).toSet();
      final hasNewGameBackedRound = games.any(
        (game) => !knownRoundIds.contains(game.roundId),
      );
      // The first boards can arrive before a linked or live round. Apply
      // the usual selection rules again when its boards join the list.
      final sticky = ref.read(userSelectedRoundProvider);
      final models = current.gamesAppBarModels.toList();
      final counts = _buildRoundGameCounts(models);
      final preferredId =
          sticky?.userSelected == true
              ? sticky?.id
              : _selectAutoRound(models, counts)?.id;
      final awaitingRound =
          sticky?.userSelected == true
              ? sticky?.id != current.selectedId
              : (preferredId != null && preferredId != current.selectedId) ||
                  current.gamesAppBarModels.any(
                    (m) =>
                        m.roundStatus == RoundStatus.live &&
                        m.id != current.selectedId,
                  );
      if (current.selectedId.isEmpty || awaitingRound) {
        _sortRounds(models);
        await _applySelectionFrom(models, tourId!, scrollSelection: false);
      }
      if (mounted && hasNewGameBackedRound) {
        await _load(showLoading: false, scrollSelection: false);
      }
    });
  }

  Future<void> _refreshMissingLiveRounds() async {
    // The first live snapshot often arrives while the initial round list is
    // in flight. Compare against that list before asking for a second one.
    if (state.valueOrNull == null && _activeLoad != null) {
      await _activeLoad;
      if (!mounted) return;
    }
    final current = state.valueOrNull;
    final knownRoundIds = <String>{
      if (current != null)
        for (final model in current.gamesAppBarModels)
          ..._representedRoundIds(model),
    };
    // Live IDs are global. Throttle to one reload per distinct unknown set.
    final unknownLiveIds = <String>{
      for (final id in _liveRounds)
        if (id.trim().isNotEmpty && !knownRoundIds.contains(id.trim()))
          id.trim(),
    }.toList()..sort();
    final unknownSignature = unknownLiveIds.join(',');
    if (_lastUnknownLiveRoundSignature == unknownSignature) return;
    _lastUnknownLiveRoundSignature = unknownSignature;
    if (unknownLiveIds.isNotEmpty) {
      await _load(showLoading: false, scrollSelection: false);
    }
  }

  /// Recompute statuses on live-rounds change, update selection only if the user
  /// hasn’t made a sticky pick.
  ///
  /// **Transient-empty guard:** `settings` is in the realtime publication, so
  /// reconnect snapshots and momentary empty re-emits can arrive. Treating
  /// empty-after-non-empty as "no rounds are live" would flip every live
  /// round out and back. Drop empty-after-non-empty unless backend
  /// corroborates emptiness on a subsequent emission.
  /// See docs/superpowers/specs/2026-05-29-realtime-live-games-implementation-plan.md
  /// change #3.
  void _onLiveRoundsChanged(List<String> newLive) {
    if (!mounted) return;
    if (newLive.isEmpty && _liveRounds.isNotEmpty) {
      return;
    }
    if (setEquals(_liveRounds.toSet(), newLive.toSet())) {
      return;
    }
    _liveRounds = List.unmodifiable(newLive);

    for (final id in _siblingStageTourIds) {
      if (ref.exists(gamesTourProvider(id))) {
        ref.read(gamesTourProvider(id).notifier).lookForStartedRounds();
      }
    }
    unawaited(_refreshMissingLiveRounds());
    final current = state.valueOrNull;
    if (current == null) return;

    final updated = current.gamesAppBarModels
        .map(
          (m) => GamesAppBarModel(
            id: m.id,
            name: m.name,
            startsAt: m.startsAt,
            roundStatus: roundStatusForLiveSourceRounds(
              model: m,
              liveRoundIds: _liveRounds,
            ),
            sourceRoundIds: m.sourceRoundIds,
          ),
        )
        .toList();

    _sortRounds(updated);
    final liveIds = _liveRounds.toSet();
    for (final model in updated) {
      if (_representedRoundIds(model).any(liveIds.contains)) {
        _roundMissingSnapshotCounts[model.id] = 0;
      }
    }
    // Keep the monotonic cache in lockstep with the status shown to the user;
    // otherwise the next metadata fetch can resurrect an older status.
    _knownRoundModels = List<GamesAppBarModel>.unmodifiable(updated);

    final sticky = ref.read(userSelectedRoundProvider);
    final counts = _buildRoundGameCounts(updated);
    final matchPlayActivity = _buildRoundMatchPlayLatestActivity(updated);
    final nextSelected = selectRoundIdAfterLiveRoundsChanged(
      models: updated,
      currentSelectedId: current.selectedId,
      stickySelection: sticky,
      hasGames: (roundId) => _hasGames(roundId, counts),
      resolveDate: _eventDateResolver(
        counts,
        matchPlayActivity: matchPlayActivity,
      ),
    );
    final selectedIsSticky =
        sticky?.userSelected == true &&
        sticky?.id == nextSelected &&
        nextSelected.isNotEmpty;

    state = AsyncValue.data(
      GamesAppBarViewModel(
        gamesAppBarModels: updated,
        selectedId: nextSelected,
        userSelectedId: selectedIsSticky,
      ),
    );
  }

  Future<void> _applySelectionFrom(
    List<GamesAppBarModel> models,
    String tourId, {
    bool scrollSelection = true,
  }) async {
    if (!mounted) return;
    // 1) Respect sticky user selection if still present
    final sticky = ref.read(userSelectedRoundProvider);
    final stickyId = sticky?.id;
    final counts = _buildRoundGameCounts(models);
    // An activity lookup can only select a round with boards in this
    // snapshot. Publish the metadata now so incoming games can use it.
    if (!models.any((model) => _hasGames(model.id, counts))) {
      state = AsyncValue.data(
        GamesAppBarViewModel(gamesAppBarModels: models, selectedId: ''),
      );
      return;
    }
    if (sticky?.userSelected == true &&
        stickyId != null &&
        models.any((m) => m.id == stickyId) &&
        _hasGames(stickyId, counts)) {
      state = AsyncValue.data(
        GamesAppBarViewModel(
          gamesAppBarModels: models,
          selectedId: stickyId,
          userSelectedId: true,
        ),
      );
      if (scrollSelection) {
        _scrollToRound(stickyId);
      }
      return;
    }

    // 2) Prefer live round first (highest priority for real-time viewing)
    final liveModel = _pickRoundModelByStatus(models, counts, RoundStatus.live);
    if (liveModel != null) {
      state = AsyncValue.data(
        GamesAppBarViewModel(
          gamesAppBarModels: models,
          selectedId: liveModel.id,
          userSelectedId: false,
        ),
      );
      if (scrollSelection) {
        _scrollToRound(liveModel.id);
      }
      return;
    }

    // The next round, once every started round is played out and its boards
    // are published, sits on top of the list; land on it whether or not the
    // rounds carry start times ("start after previous" rounds have none).
    final matchPlayActivity = _buildRoundMatchPlayLatestActivity(models);
    final resolveDate = _eventDateResolver(
      counts,
      matchPlayActivity: matchPlayActivity,
    );
    final allHaveStartTimes = models
        .where((m) => _hasGames(m.id, counts))
        .every((m) => resolveDate(m) != null);
    final progress = _buildRoundProgress(models);
    bool hasGames(GamesAppBarModel model) => _hasGames(model.id, counts);
    bool isRoundFullyPlayed(GamesAppBarModel model) =>
        progress.completion[model.id] ?? false;
    bool hasStartedActivity(GamesAppBarModel model) =>
        progress.activity[model.id] ?? false;
    final preconfiguredFocus = allHaveStartTimes
        ? pickPreferredRoundForSelection(
            models,
            resolveDate: resolveDate,
            hasGames: hasGames,
            isRoundFullyPlayed: isRoundFullyPlayed,
            hasStartedActivity: hasStartedActivity,
          )
        : pickUpcomingRoundForPromotion(
            models,
            resolveDate: resolveDate,
            hasGames: hasGames,
            isRoundFullyPlayed: isRoundFullyPlayed,
            hasStartedActivity: hasStartedActivity,
          );
    if (preconfiguredFocus != null) {
      state = AsyncValue.data(
        GamesAppBarViewModel(
          gamesAppBarModels: models,
          selectedId: preconfiguredFocus.id,
          userSelectedId: false,
        ),
      );
      if (scrollSelection) {
        _scrollToRound(preconfiguredFocus.id);
      }
      return;
    }

    // 3) Try to get the latest round by last move activity
    // This ensures consistency with For You tab which also uses latest round
    GamesAppBarModel? latestByActivityModel;
    final beforeLookup = state;
    try {
      final repo = ref.read(roundRepositoryProvider);
      final latest = await repo
          .getLatestRoundByLastMove(tourId)
          .timeout(kTournamentRoundSelectionRequestTimeout);
      if (!mounted) return;
      if (latest != null &&
          models.any((m) => m.id == latest.id) &&
          _hasGames(latest.id, counts)) {
        latestByActivityModel = models.firstWhere((m) => m.id == latest.id);
      }
    } catch (e) {}

    // A newer selection or live update supersedes this lookup.
    if (!mounted || !identical(state, beforeLookup)) return;

    // 4) If we have a recent round by activity, prefer it.
    // But don't jump to upcoming rounds while there are started rounds with games.
    final hasStartedRoundsWithGames = models.any(
      (m) => m.roundStatus != RoundStatus.upcoming && _hasGames(m.id, counts),
    );
    if (latestByActivityModel != null) {
      final activityIsUpcoming =
          latestByActivityModel.roundStatus == RoundStatus.upcoming;
      if (activityIsUpcoming && hasStartedRoundsWithGames) {
        latestByActivityModel = null;
      }
    }

    if (latestByActivityModel != null) {
      state = AsyncValue.data(
        GamesAppBarViewModel(
          gamesAppBarModels: models,
          selectedId: latestByActivityModel.id,
          userSelectedId: false,
        ),
      );
      if (scrollSelection) {
        _scrollToRound(latestByActivityModel.id);
      }
      return;
    }

    // 5) Fall back to auto-select (ongoing → completed → upcoming)
    final autoModel = _selectAutoRound(models, counts);
    final fallbackId = autoModel?.id ?? '';
    state = AsyncValue.data(
      GamesAppBarViewModel(
        gamesAppBarModels: models,
        selectedId: fallbackId,
        userSelectedId: false,
      ),
    );
    if (fallbackId.isNotEmpty) {
      if (scrollSelection) {
        _scrollToRound(fallbackId);
      }
    }
  }

  @override
  void dispose() {
    _stopRoundRefresh();
    _shouldStreamListener?.close();
    super.dispose();
  }
}

/// Reconciles a newly fetched round page with rounds already published by this
/// notifier. Broadcast ingestion can briefly return a partial page while a new
/// round and its settings row are hydrating; absence from one response is not
/// evidence that a previously visible round was deleted. Missing rows are
/// retained for a bounded number of successful snapshots (and for as long as
/// they remain live), so transient gaps cannot make cards blink while genuine
/// deletions do not remain forever.
@visibleForTesting
List<GamesAppBarModel> mergePublishedRoundModels({
  required Iterable<GamesAppBarModel> previous,
  required Iterable<GamesAppBarModel> incoming,
  Iterable<String> liveRoundIds = const <String>[],
  Map<String, int>? missingSnapshotCounts,
  int missingSnapshotTolerance = kPublishedRoundMissingSnapshotTolerance,
  bool snapshotIsAuthoritativelyComplete = false,
}) {
  final previousModels = previous.toList(growable: false);
  final incomingModels = incoming.toList(growable: false);
  final liveIds = liveRoundIds.toSet();

  GamesAppBarModel withCurrentStatus(GamesAppBarModel model) => model.copyWith(
    roundStatus: roundStatusForLiveSourceRounds(
      model: model,
      liveRoundIds: liveIds,
    ),
  );

  if (previousModels.isEmpty) {
    missingSnapshotCounts?.clear();
    // The app-bar sorter reorders this snapshot in place before publishing it.
    return incomingModels.map(withCurrentStatus).toList();
  }

  bool usesSyntheticStages(Iterable<GamesAppBarModel> models) =>
      models.any((model) => model.id.startsWith('$kKnockoutStagePrefix-'));

  // Knockout detection can legitimately replace raw source-round rows with
  // synthetic stage rows. Do not retain the incompatible representation.
  if (incomingModels.isNotEmpty &&
      usesSyntheticStages(previousModels) !=
          usesSyntheticStages(incomingModels)) {
    missingSnapshotCounts?.clear();
    return incomingModels.map(withCurrentStatus).toList();
  }

  final previousById = <String, GamesAppBarModel>{
    for (final model in previousModels) model.id: model,
  };
  final incomingIds = <String>{};
  final merged = <GamesAppBarModel>[];

  for (final next in incomingModels) {
    incomingIds.add(next.id);
    missingSnapshotCounts?.remove(next.id);
    final current = previousById[next.id];
    if (current == null) {
      merged.add(withCurrentStatus(next));
      continue;
    }

    final reconciled = GamesAppBarModel(
      id: next.id,
      name: next.name.trim().isEmpty ? current.name : next.name,
      startsAt: next.startsAt ?? current.startsAt,
      roundStatus: next.roundStatus,
      sourceRoundIds: <String>{
        ..._representedRoundIds(current),
        ..._representedRoundIds(next),
      }.toList(growable: false),
    );
    // Recompute after reconciliation: a partial row can carry startsAt=null
    // and `upcoming`, while cached canonical metadata proves it is ongoing.
    merged.add(withCurrentStatus(reconciled));
  }

  // Rows can be cut anew: one tour's stages by round name, or the tour as one
  // stage once another tour joins it. A row whose rounds all stand in new rows
  // is not missing.
  final incomingRoundIds = <String>{
    for (final model in incomingModels) ...model.sourceRoundIds,
  };
  for (final current in previousModels) {
    if (incomingIds.contains(current.id)) continue;
    if (current.id.startsWith('$kKnockoutStagePrefix-') &&
        current.sourceRoundIds.isNotEmpty &&
        current.sourceRoundIds.every(incomingRoundIds.contains)) {
      missingSnapshotCounts?.remove(current.id);
      continue;
    }

    final isStillLive = _representedRoundIds(current).any(liveIds.contains);
    if (isStillLive && !snapshotIsAuthoritativelyComplete) {
      // Hydration misses while live do not consume the post-live grace window.
      if (missingSnapshotCounts != null) {
        missingSnapshotCounts[current.id] = 0;
      }
      merged.add(withCurrentStatus(current));
      continue;
    }

    final misses = (missingSnapshotCounts?[current.id] ?? 0) + 1;
    if (missingSnapshotCounts != null) {
      missingSnapshotCounts[current.id] = misses;
    }
    final shouldPrune =
        snapshotIsAuthoritativelyComplete ||
        (missingSnapshotTolerance >= 0 && misses > missingSnapshotTolerance);
    if (shouldPrune) {
      missingSnapshotCounts?.remove(current.id);
      continue;
    }
    merged.add(withCurrentStatus(current));
  }
  return merged;
}

Iterable<String> _representedRoundIds(GamesAppBarModel model) sync* {
  if (model.sourceRoundIds.isEmpty) {
    yield model.id;
    return;
  }
  yield* model.sourceRoundIds;
}

@visibleForTesting
RoundStatus roundStatusForLiveSourceRounds({
  required GamesAppBarModel model,
  required Iterable<String> liveRoundIds,
}) {
  final liveIds = liveRoundIds.toSet();
  if (_representedRoundIds(model).any(liveIds.contains)) {
    return RoundStatus.live;
  }
  return GamesAppBarModel.status(
    currentId: model.id,
    startsAt: model.startsAt,
    liveRound: liveIds.toList(growable: false),
  );
}

@visibleForTesting
String selectRoundIdAfterLiveRoundsChanged({
  required List<GamesAppBarModel> models,
  required String currentSelectedId,
  required ({String id, bool userSelected})? stickySelection,
  required bool Function(String roundId) hasGames,
  required RoundDateResolver resolveDate,
}) {
  final stickyId = stickySelection?.id;
  if (stickySelection?.userSelected == true &&
      stickyId != null &&
      models.any((m) => m.id == stickyId) &&
      hasGames(stickyId)) {
    return stickyId;
  }

  final liveRounds =
      models
          .where((m) => m.roundStatus == RoundStatus.live && hasGames(m.id))
          .toList()
        ..sort((a, b) => _compareResolvedDate(a, b, false, resolveDate));
  if (liveRounds.isNotEmpty) {
    return liveRounds.first.id;
  }

  final currentStillValid =
      currentSelectedId.isNotEmpty &&
      models.any((m) => m.id == currentSelectedId) &&
      hasGames(currentSelectedId);
  if (currentStillValid) {
    return currentSelectedId;
  }

  final autoModel = pickPreferredRoundForSelection(
    models,
    resolveDate: resolveDate,
    hasGames: (model) => hasGames(model.id),
  );
  return autoModel?.id ?? '';
}

int _compareResolvedDate(
  GamesAppBarModel a,
  GamesAppBarModel b,
  bool ascending,
  RoundDateResolver resolveDate,
) {
  final aStart = resolveDate(a);
  final bStart = resolveDate(b);

  int compare;
  if (aStart == null && bStart == null) {
    compare = a.name.compareTo(b.name);
  } else if (aStart == null) {
    compare = 1;
  } else if (bStart == null) {
    compare = -1;
  } else {
    compare = aStart.compareTo(bStart);
    if (compare == 0) {
      compare = a.name.compareTo(b.name);
    }
  }

  return ascending ? compare : -compare;
}

/// The time the round picker and selection order a round by: its start, else
/// (only when it has games) the time its row was created. A round with no
/// start and no games has no time, so it can never sit above a real round.
@visibleForTesting
DateTime? roundEventDate(
  GamesAppBarModel model, {
  required DateTime? metaStartsAt,
  required DateTime? createdAt,
  required bool hasGames,
}) {
  return metaStartsAt ?? model.startsAt ?? (hasGames ? createdAt : null);
}

/// The time a sibling-tour stage row sorts by ([knockoutStageSortTime]),
/// falling back to the tour's first day. Neither the tour's last day nor the
/// day its row was created says when its games were played.
DateTime? _resolveStageStartDate({
  required Tour tour,
  required List<GamesAppBarModel> stageRoundModels,
  required Set<String> gameRoundIds,
}) {
  return knockoutStageSortTime([
        for (final model in stageRoundModels)
          (startsAt: model.startsAt, hasGames: gameRoundIds.contains(model.id)),
      ]) ??
      (tour.dates.isEmpty ? null : tour.dates.first);
}

/// One logical stage row of a single-tour knockout, with what its sort
/// metadata needs.
typedef SingleTourKnockoutStageRow = ({
  GamesAppBarModel model,
  String stageKey,
  DateTime createdAt,
});

/// Builds the Games-tab rows of a single-tour knockout from its stage groups.
///
/// A row's time is [knockoutStageSortTime]: the latest round in it that has
/// games, never a scheduled slot with no boards. Turkish Championship 2026
/// (tour `iSldnVU7`): the Finals tiebreak slot set for 16:00 lifted a row of
/// old tiebreaks above the final being played at 11:15.
@visibleForTesting
List<SingleTourKnockoutStageRow> buildSingleTourKnockoutStageRows(
  List<SingleTourKnockoutStageGroup> groups, {
  required String tourId,
}) {
  return [
    for (final group in groups)
      (
        model: GamesAppBarModel(
          id: '$kKnockoutStagePrefix-$tourId-${group.stage.key}',
          name: group.stage.label,
          startsAt: knockoutStageSortTime([
            for (final round in group.roundModels)
              (
                startsAt: round.startsAt,
                hasGames: group.gameRoundIds.contains(round.id),
              ),
          ]),
          roundStatus: _aggregateRoundStatus(group.roundModels),
          sourceRoundIds: group.sourceRounds
              .map((round) => round.id)
              .toList(growable: false),
        ),
        stageKey: group.stage.key,
        createdAt:
            _latestDate(
              group.sourceRounds
                  .where((round) => group.gameRoundIds.contains(round.id))
                  .map((round) => round.createdAt),
            ) ??
            _latestDate(group.sourceRounds.map((round) => round.createdAt)) ??
            DateTime.now(),
      ),
  ];
}

@visibleForTesting
class SingleTourKnockoutStageGroup {
  const SingleTourKnockoutStageGroup({
    required this.stage,
    required this.sourceRounds,
    required this.roundModels,
    required this.gameRoundIds,
  });

  final LogicalKnockoutStage stage;
  final List<Round> sourceRounds;
  final List<GamesAppBarModel> roundModels;

  /// Source round IDs that currently contain at least one published game.
  final Set<String> gameRoundIds;

  bool get hasGames => gameRoundIds.isNotEmpty;
}

/// Groups every published source round into a logical knockout stage.
///
/// Games are deliberately metadata only: they report which stages have
/// content but never decide whether a published stage exists. This prevents a
/// scheduled empty stage from disappearing and preserves a sole trustworthy
/// stage descriptor instead of falling back to the detector's coarse label.
@visibleForTesting
List<SingleTourKnockoutStageGroup> groupSingleTourKnockoutSourceRounds({
  required List<Round> sourceRounds,
  required List<GamesAppBarModel> roundModels,
  required Iterable<String> gameRoundIds,
  String? tourName,
}) {
  final modelByRoundId = <String, GamesAppBarModel>{
    for (final model in roundModels) model.id: model,
  };
  final publishedGameRoundIds = gameRoundIds.toSet();
  final stages = <String, LogicalKnockoutStage>{};
  final roundsByStage = <String, List<Round>>{};
  final modelsByStage = <String, List<GamesAppBarModel>>{};
  final unresolvedRounds = <Round>[];
  final unresolvedModels = <GamesAppBarModel>[];

  for (final round in sourceRounds) {
    final model = modelByRoundId[round.id];
    if (model == null) continue;
    final stage = resolveLogicalKnockoutStage(
      round.name,
      round.slug,
      tourName: tourName,
    );
    // Same rule as the bracket (`_singleTourStageSeeds`): a round no stage
    // owns, with no game and no start, is a leftover the feed abandoned
    // (Turkish Championship 2026, "Tiebreak 1 | Game 2"). It opens no row.
    if (stage == null &&
        round.startsAt == null &&
        !publishedGameRoundIds.contains(round.id)) {
      continue;
    }
    if (stage == null) {
      unresolvedRounds.add(round);
      unresolvedModels.add(model);
      continue;
    }

    stages[stage.key] = stage;
    final stageRounds = roundsByStage.putIfAbsent(stage.key, () => <Round>[]);
    if (!stageRounds.any((existing) => existing.id == round.id)) {
      stageRounds.add(round);
      modelsByStage
          .putIfAbsent(stage.key, () => <GamesAppBarModel>[])
          .add(model);
    }
  }

  if (stages.length == 1 && unresolvedRounds.isNotEmpty) {
    final soleKey = stages.keys.single;
    roundsByStage[soleKey]!.addAll(unresolvedRounds);
    modelsByStage[soleKey]!.addAll(unresolvedModels);
  } else if (stages.length > 1 && unresolvedRounds.isNotEmpty) {
    // Never an "Other pairings" pile (contract §4.2-4.3). A bare leg
    // ("Armageddon", "Tiebreak 1 | Game 2") joins the stage whose time
    // window holds it; any other name is a stage of its own, as written.
    final stageTimes = {
      for (final entry in roundsByStage.entries)
        entry.key: [
          for (final round in entry.value) round.startsAt ?? round.createdAt,
        ],
    };
    for (var index = 0; index < unresolvedRounds.length; index++) {
      final round = unresolvedRounds[index];
      final model = unresolvedModels[index];
      final isBareLeg = parseKnockoutRoundName(round.name).isBareLeg;
      final key =
          isBareLeg
              ? stageForBareLegByTime(
                round.startsAt ?? round.createdAt,
                stageTimes,
              )
              : null;
      if (key != null) {
        roundsByStage[key]!.add(round);
        modelsByStage[key]!.add(model);
        continue;
      }
      final own = unplacedRoundStage(round.name);
      stages[own.key] = own;
      roundsByStage.putIfAbsent(own.key, () => <Round>[]).add(round);
      modelsByStage.putIfAbsent(own.key, () => <GamesAppBarModel>[]).add(model);
    }
  }

  final keys = stages.keys.toList()
    ..sort((left, right) {
      final semantic = stages[left]!.sortOrder.compareTo(
        stages[right]!.sortOrder,
      );
      if (semantic != 0) return semantic;
      final leftDate = roundsByStage[left]!.first.createdAt;
      final rightDate = roundsByStage[right]!.first.createdAt;
      return leftDate.compareTo(rightDate);
    });

  return List<SingleTourKnockoutStageGroup>.unmodifiable(
    keys.map((key) {
      final stageRounds = List<Round>.unmodifiable(roundsByStage[key]!);
      return SingleTourKnockoutStageGroup(
        stage: stages[key]!,
        sourceRounds: stageRounds,
        roundModels: List<GamesAppBarModel>.unmodifiable(modelsByStage[key]!),
        gameRoundIds: Set<String>.unmodifiable(
          stageRounds
              .map((round) => round.id)
              .where(publishedGameRoundIds.contains),
        ),
      );
    }),
  );
}

RoundStatus _aggregateRoundStatus(List<GamesAppBarModel> rounds) {
  if (rounds.any((round) => round.roundStatus == RoundStatus.live)) {
    return RoundStatus.live;
  }
  if (rounds.any((round) => round.roundStatus == RoundStatus.ongoing)) {
    return RoundStatus.ongoing;
  }
  if (rounds.every((round) => round.roundStatus == RoundStatus.completed)) {
    return RoundStatus.completed;
  }
  if (rounds.every((round) => round.roundStatus == RoundStatus.upcoming)) {
    return RoundStatus.upcoming;
  }
  return RoundStatus.ongoing;
}

DateTime? _latestDate(Iterable<DateTime?> dates) {
  DateTime? latest;
  for (final date in dates) {
    if (date != null && (latest == null || date.isAfter(latest))) {
      latest = date;
    }
  }
  return latest;
}

int? _stageHierarchyRank(String name) {
  final lower = name.toLowerCase();

  if (lower.contains('quarter')) return 2;
  if (lower.contains('semi')) return 1;
  if (lower.contains('final')) return 0;

  final roundNumber = _parseRoundNumber(name);
  if (roundNumber != null) {
    return 100 - roundNumber;
  }

  return null;
}

int _compareStageRanks(int? a, int? b) {
  if (a == null && b == null) return 0;
  if (a == null) return 1;
  if (b == null) return -1;
  return a.compareTo(b);
}

typedef _RoundProgress = ({
  Map<String, bool> completion,
  Map<String, bool> activity,
});

class _RoundBoardState {
  const _RoundBoardState({required this.finished, required this.moved});

  factory _RoundBoardState.of(GameStatus status, String? lastMove) =>
      _RoundBoardState(
        finished: status.isFinished,
        moved: lastMove?.trim().isNotEmpty ?? false,
      );

  final bool finished;
  final bool moved;
}

class _RoundSortMeta {
  const _RoundSortMeta({
    required this.slug,
    required this.createdAt,
    required this.startsAt,
    required this.roundNumber,
    required this.gameNumber,
  });

  final String slug;
  final DateTime createdAt;
  final DateTime? startsAt;
  final int? roundNumber;
  final int? gameNumber;

  factory _RoundSortMeta.fromRound(Round round) {
    return _RoundSortMeta(
      slug: round.slug,
      createdAt: round.createdAt,
      startsAt: round.startsAt,
      roundNumber:
          _parseRoundNumber(round.name) ?? _parseRoundNumber(round.slug),
      gameNumber: _parseGameNumber(round.name) ?? _parseGameNumber(round.slug),
    );
  }
}

int? _parseRoundNumber(String? value) {
  if (value == null || value.isEmpty) return null;

  final lower = value.toLowerCase();

  // Handle special knockout stage names with high numbers for correct sorting
  // Finals should appear first (highest), then Semifinals, then Quarterfinals
  if (lower.contains('final') &&
      !lower.contains('semifinal') &&
      !lower.contains('quarterfinal')) {
    return 300; // Finals - highest priority
  }
  if (lower.contains('semifinal')) {
    return 200; // Semifinals
  }
  if (lower.contains('quarterfinal')) {
    return 100; // Quarterfinals
  }

  // Handle numbered rounds (Round 1, Round 2, etc.)
  final match =
      RegExp(r'round[\s_\-:]*?(\d+)', caseSensitive: false).firstMatch(value) ??
      RegExp(r'\b(\d{1,3})\b').firstMatch(value);
  return match != null ? int.tryParse(match.group(1)!) : null;
}

int? _parseGameNumber(String? value) {
  if (value == null || value.isEmpty) return null;
  final match = RegExp(
    r'(?:game|board|match)[\s_\-:]*?(\d+)',
    caseSensitive: false,
  ).firstMatch(value);
  return match != null ? int.tryParse(match.group(1)!) : null;
}

String _roundCountSignature(List<Games> games) {
  if (games.isEmpty) return '';

  final counts = <String, int>{};
  for (final game in games) {
    counts.update(game.roundId, (value) => value + 1, ifAbsent: () => 1);
  }

  final entries = counts.entries.toList()
    ..sort((a, b) => a.key.compareTo(b.key));
  return entries.map((entry) => '${entry.key}:${entry.value}').join('|');
}
