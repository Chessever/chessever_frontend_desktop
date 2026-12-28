import 'dart:async';

import 'package:chessever/desktop/widgets/on_screen_tours.dart';
import 'package:chessever/repository/local_storage/tournament/games/games_local_storage.dart';
import 'package:chessever/repository/supabase/game/games.dart';
import 'package:chessever/repository/supabase/round/round.dart';
import 'package:chessever/repository/supabase/round/round_repository.dart';
import 'package:chessever/repository/supabase/tour/tour.dart';
import 'package:chessever/repository/supabase/tour/tour_repository.dart';
import 'package:chessever/screens/tour_detail/games_tour/providers/games_tour_provider.dart';
import 'package:chessever/screens/tour_detail/games_tour/providers/live_rounds_id_provider.dart';
import 'package:chessever/screens/tour_detail/games_tour/providers/live_tour_id_provider.dart';
import 'package:chessever/screens/tour_detail/games_tour/providers/on_screen_tours.dart';
import 'package:chessever/screens/tour_detail/player_tour/player_tour_screen_provider.dart';
import 'package:chessever/screens/tour_detail/provider/tour_detail_mode_provider.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    try {
      Supabase.instance.client;
    } catch (_) {
      await Supabase.initialize(
        url: 'https://placeholder.supabase.co',
        anonKey: 'placeholder-anon-key',
      );
    }
  });

  test(
    'the registry counts surfaces and tells a tour when it comes and goes',
    () async {
      final registry = OnScreenTourRegistry();
      final heard = <bool>[];
      final stop = registry.listen(
        't1',
        () => heard.add(registry.contains('t1')),
      );

      registry.show('board', ['t1']);
      registry.show('event', ['t1', 't2']);
      expect(registry.contains('t1'), isTrue);
      expect(heard, isEmpty, reason: 'Listeners hear after the build.');
      await Future<void>.delayed(Duration.zero);
      expect(heard, [true]);

      registry.hide('board');
      expect(
        registry.contains('t1'),
        isTrue,
        reason: 'The event still shows it.',
      );
      registry.hide('event');
      expect(registry.contains('t1'), isFalse);
      expect(registry.contains('t2'), isFalse);
      await Future<void>.delayed(Duration.zero);
      expect(heard, [true, false]);

      stop();
      registry.show('board', [' t1 ']);
      expect(registry.contains('t1'), isTrue);
      await Future<void>.delayed(Duration.zero);
      expect(heard, [true, false]);
    },
  );

  test(
    'with the registry, a tour polls only on screen or for an active pane',
    () {
      bool runs({
        bool managed = false,
        List<bool> consumers = const [],
        required bool onScreen,
      }) => shouldRunTournamentSafetyRefresh(
        globallyEnabled: true,
        desktopManaged: managed,
        desktopConsumerActivity: consumers,
        requireOnScreen: true,
        onScreen: onScreen,
      );

      expect(
        runs(onScreen: false),
        isFalse,
        reason: 'A tour kept alive by a hidden tab stays quiet.',
      );
      expect(runs(onScreen: true), isTrue);
      expect(
        runs(managed: true, consumers: [false], onScreen: true),
        isTrue,
        reason: 'Standings on screen after the Games view was left.',
      );
      expect(runs(managed: true, consumers: [true], onScreen: false), isTrue);
      expect(
        shouldRunTournamentSafetyRefresh(
          globallyEnabled: true,
          desktopManaged: true,
          desktopConsumerActivity: const [true],
          requireOnScreen: true,
          onScreen: true,
          appVisible: false,
        ),
        isFalse,
        reason: 'A minimised window polls nothing, active pane or not.',
      );
      expect(
        shouldRunTournamentSafetyRefresh(
          globallyEnabled: false,
          desktopManaged: false,
          desktopConsumerActivity: const [true],
          requireOnScreen: true,
          onScreen: true,
        ),
        isFalse,
      );
    },
  );

  testWidgets('OnScreenTours lists its tours only while its tab is shown', (
    tester,
  ) async {
    final registry = OnScreenTourRegistry();
    final shown = ValueNotifier<bool>(true);
    addTearDown(shown.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [onScreenTourRegistryProvider.overrideWithValue(registry)],
        child: ValueListenableBuilder<bool>(
          valueListenable: shown,
          builder:
              (_, on, _) => TickerMode(
                enabled: on,
                child: const OnScreenTours(
                  consumerId: 'event:tab',
                  tourIds: ['t1'],
                  child: SizedBox(),
                ),
              ),
        ),
      ),
    );
    expect(registry.contains('t1'), isTrue);

    shown.value = false;
    await tester.pump();
    expect(registry.contains('t1'), isFalse);

    shown.value = true;
    await tester.pump();
    expect(registry.contains('t1'), isTrue);

    await tester.pumpWidget(const SizedBox());
    expect(registry.contains('t1'), isFalse, reason: 'A closed tab leaves.');
  });

  testWidgets(
    'a tour off screen stops its catalog poll and resumes on return',
    (tester) async {
      final registry = OnScreenTourRegistry();
      final fetches = _Count();
      final container = ProviderContainer(
        overrides: [
          onScreenTourRegistryProvider.overrideWithValue(registry),
          roundRepositoryProvider.overrideWithValue(_NoRounds()),
          liveRoundsIdProvider.overrideWith(
            (ref) => Stream.value(const <String>[]),
          ),
          liveTourIdProvider.overrideWith(
            (ref) => Stream.value(const <String>['tour']),
          ),
          gamesLocalStorage.overrideWith(
            (ref) => _CountingGamesLocalStorage(ref, fetches),
          ),
        ],
      );
      final subscription = container.listen(
        gamesTourProvider('tour'),
        (_, _) {},
      );
      addTearDown(() {
        subscription.close();
        container.dispose();
      });

      await tester.pump();
      await tester.pump();
      final afterLoad = fetches.value;
      await tester.pump(const Duration(seconds: 30));
      expect(
        fetches.value,
        afterLoad,
        reason: 'Nothing on screen shows the tour: no safety-net reads.',
      );

      registry.show('board:tab', ['tour']);
      await tester.pump();
      await tester.pump(const Duration(seconds: 3));
      expect(fetches.value, afterLoad + 1);
      await tester.pump(const Duration(seconds: 5));
      expect(fetches.value, afterLoad + 2);

      registry.hide('board:tab');
      await tester.pump();
      await tester.pump(const Duration(seconds: 30));
      expect(fetches.value, afterLoad + 2);
    },
  );

  testWidgets(
    'a minimised window stops an active pane catalog poll and resumes it',
    (tester) async {
      final registry = OnScreenTourRegistry();
      final fetches = _Count();
      final container = ProviderContainer(
        overrides: [
          onScreenTourRegistryProvider.overrideWithValue(registry),
          roundRepositoryProvider.overrideWithValue(_NoRounds()),
          liveRoundsIdProvider.overrideWith(
            (ref) => Stream.value(const <String>[]),
          ),
          liveTourIdProvider.overrideWith(
            (ref) => Stream.value(const <String>['tour']),
          ),
          gamesLocalStorage.overrideWith(
            (ref) => _CountingGamesLocalStorage(ref, fetches),
          ),
        ],
      );
      final subscription = container.listen(
        gamesTourProvider('tour'),
        (_, _) {},
      );
      addTearDown(() {
        subscription.close();
        container.dispose();
      });

      await tester.pump();
      await tester.pump();
      // The event's Games tab is in front: an active pane, and on screen.
      container
          .read(gamesTourProvider('tour').notifier)
          .setDesktopPollingConsumer(consumerId: 'games:tab', active: true);
      registry.show('event:tab', ['tour']);
      await tester.pump();
      await tester.pump(const Duration(seconds: 3));
      final visible = fetches.value;
      expect(visible, greaterThan(0));

      // Two minutes minimised: before, 24 full catalog reads.
      registry.setAppVisible(false);
      expect(registry.contains('tour'), isFalse);
      await tester.pump(const Duration(minutes: 2));
      expect(fetches.value, visible, reason: 'No reads while minimised.');

      registry.setAppVisible(true);
      expect(registry.contains('tour'), isTrue);
      await tester.pump(const Duration(seconds: 3));
      expect(fetches.value, visible + 1, reason: 'Catches up on restore.');
    },
  );

  test(
    'the roster waits while the window is minimised and catches up',
    () async {
      final registry = OnScreenTourRegistry();
      final roster = _CountingRoster();
      final container = ProviderContainer(
        overrides: [
          onScreenTourRegistryProvider.overrideWithValue(registry),
          selectedBroadcastModelProvider.overrideWith((ref) => null),
          tourRepositoryProvider.overrideWithValue(roster),
          playerTourStandingsSnapshotProvider.overrideWith(_NoLiveRows.new),
          tournamentRosterRefreshIntervalProvider.overrideWithValue(
            const Duration(milliseconds: 20),
          ),
        ],
      );
      addTearDown(container.dispose);

      registry.show('board:tab', ['event']);
      container.listen(tournamentRosterStandingsProvider('event'), (_, _) {});
      await roster.readsReach(3);

      registry.setAppVisible(false);
      final hidden = roster.reads;
      await Future<void>.delayed(const Duration(milliseconds: 120));
      expect(roster.reads, hidden, reason: 'No roster reads while minimised.');

      registry.setAppVisible(true);
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(
        roster.reads,
        hidden + 1,
        reason: 'The overdue read runs at once.',
      );
    },
  );

  test('the registry follows the app lifecycle', () {
    final binding = TestWidgetsFlutterBinding.ensureInitialized();
    final registry = OnScreenTourRegistry.followingAppLifecycle();
    registry.show('board:tab', ['t1']);
    expect(registry.contains('t1'), isTrue);
    binding
      ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
      ..handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    expect(registry.appVisible, isFalse);
    expect(registry.contains('t1'), isFalse);
    binding
      ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
      ..handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    expect(registry.appVisible, isTrue);
    expect(registry.contains('t1'), isTrue);
  });

  test(
    'the roster waits while its tour is off screen and catches up on return',
    () async {
      final registry = OnScreenTourRegistry();
      final roster = _CountingRoster();
      final container = ProviderContainer(
        overrides: [
          onScreenTourRegistryProvider.overrideWithValue(registry),
          selectedBroadcastModelProvider.overrideWith((ref) => null),
          tourRepositoryProvider.overrideWithValue(roster),
          playerTourStandingsSnapshotProvider.overrideWith(_NoLiveRows.new),
          tournamentRosterRefreshIntervalProvider.overrideWithValue(
            const Duration(milliseconds: 20),
          ),
        ],
      );
      addTearDown(container.dispose);

      registry.show('board:tab', ['event']);
      container.listen(tournamentRosterStandingsProvider('event'), (_, _) {});
      await roster.readsReach(3);

      registry.hide('board:tab');
      await Future<void>.delayed(Duration.zero);
      final hidden = roster.reads;
      await Future<void>.delayed(const Duration(milliseconds: 120));
      expect(roster.reads, hidden, reason: 'No roster reads behind Home.');

      registry.show('board:tab', ['event']);
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(
        roster.reads,
        hidden + 1,
        reason: 'The overdue read runs at once.',
      );
    },
  );
}

Games _game(String id) => Games(
  id: id,
  roundId: 'round',
  roundSlug: 'round',
  tourId: 'tour',
  tourSlug: 'tour',
);

class _Count {
  int value = 0;
}

class _CountingGamesLocalStorage extends GamesLocalStorage {
  _CountingGamesLocalStorage(super.ref, this.fetches);

  final _Count fetches;

  @override
  Future<List<Games>> getCachedGames(String tourId) async => const [];

  @override
  Future<List<Games>> fetchAndSaveGames(
    String tourId, {
    bool forceRefresh = false,
    String? priorityRoundId,
    void Function(List<Games>)? onPriorityRound,
    Future<void> Function()? afterPriorityRound,
  }) async {
    fetches.value += 1;
    return [_game('board-1')];
  }

  @override
  Future<List<Games>> fetchGameUpdates(
    String tourId, {
    Iterable<String>? roundIds,
  }) async {
    fetches.value += 1;
    return [_game('board-1')];
  }
}

class _NoRounds extends RoundRepository {
  @override
  Future<List<Round>> getRoundsByTourId(String tourId) async => const [];

  @override
  Future<Round?> getLatestRoundByLastMove(String tourId) async => null;
}

class _CountingRoster implements TourRepository {
  int reads = 0;

  /// A busy machine needs longer for a few reads than the interval says.
  Future<void> readsReach(int count) async {
    final limit = Stopwatch()..start();
    while (reads < count && limit.elapsed < const Duration(seconds: 5)) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    expect(reads, greaterThanOrEqualTo(count));
  }

  @override
  Future<List<TournamentPlayer>> getTourPlayers(String tourId) async {
    reads += 1;
    return const [];
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _NoLiveRows extends PlayerTourScreenNotifier {
  @override
  Future<PlayerTourStandingsSnapshot> build() async =>
      PlayerTourStandingsSnapshot.empty;
}
