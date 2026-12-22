import 'dart:async';

import 'package:chessever/repository/supabase/tour/tour.dart';
import 'package:chessever/repository/supabase/tour/tour_repository.dart';
import 'package:chessever/screens/tour_detail/games_tour/providers/games_tour_provider.dart';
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
      await Future<void>.delayed(const Duration(milliseconds: 90));
      expect(roster.reads, greaterThanOrEqualTo(3));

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
      await Future<void>.delayed(const Duration(milliseconds: 90));
      expect(roster.reads, greaterThanOrEqualTo(3));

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

class _CountingRoster implements TourRepository {
  int reads = 0;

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
