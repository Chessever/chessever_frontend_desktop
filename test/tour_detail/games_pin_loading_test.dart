import 'dart:async';

import 'package:chessever/repository/supabase/tour/tour.dart';
import 'package:chessever/screens/group_event/model/about_tour_model.dart';
import 'package:chessever/screens/group_event/model/tour_detail_view_model.dart';
import 'package:chessever/screens/tour_detail/games_tour/models/games_app_bar_view_model.dart';
import 'package:chessever/screens/tour_detail/games_tour/providers/games_auto_pin_provider.dart';
import 'package:chessever/screens/tour_detail/games_tour/providers/games_pin_provider.dart';
import 'package:chessever/screens/tour_detail/games_tour/providers/knockout_tournament_state_provider.dart';
import 'package:chessever/screens/tour_detail/provider/tour_detail_screen_provider.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

void main() {
  TourModel section(String id, String group, {String format = 'Swiss'}) =>
      TourModel(
        roundStatus: RoundStatus.live,
        tour: Tour(
          id: id,
          name: id,
          slug: id,
          info: TourInfo(format: format),
          createdAt: DateTime.utc(2026),
          url: '',
          tier: 1,
          dates: const [],
          players: const [],
          groupBroadcastId: group,
        ),
      );

  test(
    'manual pins keep their source group and never borrow the first tour',
    () {
      final selected = section('selected', 'festival');
      final detail = TourDetailViewModel(
        aboutTourModel: AboutTourModel.fromTour(selected.tour),
        liveTourIds: const [],
        tours: [
          section('other', 'unrelated'),
          section('sibling', 'festival'),
          selected,
        ],
      );
      expect(pinGroupTourIds(detail, 'selected').toList(), [
        'selected',
        'sibling',
      ]);
      expect(pinGroupTourIds(detail, 'missing'), {'missing'});
      expect(pinGroupTourIds(null, 'selected'), {'selected'});
    },
  );

  test('only related knockout stages participate after detection', () {
    final detected = StateProvider((_) => false);
    final container = ProviderContainer(
      overrides: [
        knockoutTournamentStateProvider('selected').overrideWith(
          (ref) => KnockoutTournamentState(
            isKnockout: ref.watch(detected),
            isTeamEvent: false,
            stageName: null,
            allGames: const [],
          ),
        ),
      ],
    );
    addTearDown(container.dispose);
    final selected = section('selected', 'festival', format: '');
    final tours = [
      section('other', 'unrelated', format: 'Knockout'),
      section('parallel', 'festival'),
      section('teams', 'festival', format: 'Team Knockout'),
      section('final', 'festival', format: 'Knockout'),
      selected,
    ];
    void publish(List<TourModel> members) {
      container
          .read(tourDetailScreenProvider.notifier)
          .setDataState(
            TourDetailViewModel(
              aboutTourModel: AboutTourModel.fromTour(selected.tour),
              liveTourIds: const [],
              tours: members,
            ),
          );
    }

    publish(tours);
    final stages = container.listen(
      pinSiblingStageIdsProvider('selected'),
      (_, _) {},
    );
    expect(stages.read(), isEmpty);
    container.read(detected.notifier).state = true;
    expect(stages.read(), {'final'});
    publish(tours.where((item) => item != selected).toList());
    expect(stages.read(), isEmpty);
  });

  test(
    'pin reload burst is serialized into one load and one catch-up',
    () async {
      final coordinator = GamesPinLoadCoordinator();
      final firstLoad = Completer<void>();
      final catchUpLoad = Completer<void>();
      var calls = 0;
      var activeLoads = 0;
      var maxActiveLoads = 0;

      Future<void> load() async {
        calls++;
        activeLoads++;
        if (activeLoads > maxActiveLoads) maxActiveLoads = activeLoads;
        try {
          if (calls == 1) {
            await firstLoad.future;
          } else {
            await catchUpLoad.future;
          }
        } finally {
          activeLoads--;
        }
      }

      final requests = <Future<void>>[
        for (var i = 0; i < 21; i++) coordinator.schedule(load),
      ];
      await Future<void>.delayed(Duration.zero);

      expect(calls, 1);
      expect(maxActiveLoads, 1);

      firstLoad.complete();
      await _waitUntil(() => calls == 2);

      expect(calls, 2);
      expect(maxActiveLoads, 1);

      catchUpLoad.complete();
      await Future.wait(requests);

      expect(calls, 2);
      expect(maxActiveLoads, 1);
    },
  );

  test(
    'queued pin catch-up still runs after a transient first failure',
    () async {
      final coordinator = GamesPinLoadCoordinator();
      final firstStarted = Completer<void>();
      final releaseFirst = Completer<void>();
      var calls = 0;

      Future<void> load() async {
        calls++;
        if (calls == 1) {
          firstStarted.complete();
          await releaseFirst.future;
          throw StateError('transient pin storage failure');
        }
      }

      final firstRequest = coordinator.schedule(load);
      await firstStarted.future;
      final catchUpRequest = coordinator.schedule(load);
      releaseFirst.complete();

      await Future.wait(<Future<void>>[firstRequest, catchUpRequest]);
      expect(calls, 2);
    },
  );

  test('a final empty or failed stage still requests pin reconciliation', () {
    for (final nextIds in <List<String>>[const <String>[], const <String>[]]) {
      expect(
        tournamentStageUpdateNeedsPinRefresh(
          previousSettled: false,
          nextSettled: true,
          previousGameIds: const <String>[],
          nextGameIds: nextIds,
        ),
        isTrue,
      );
    }

    expect(
      tournamentStageUpdateNeedsPinRefresh(
        previousSettled: true,
        nextSettled: true,
        previousGameIds: const <String>[],
        nextGameIds: const <String>[],
      ),
      isFalse,
      reason: 'an unchanged settled stage must not restart the scan',
    );
  });

  test(
    'a stuck sibling permits one primary-stage scan plus the final scan',
    () {
      expect(
        tournamentStageLoadsReadyForPinRefresh(
          primarySettled: true,
          allSettled: false,
          partialRefreshAlreadyScheduled: false,
        ),
        isTrue,
      );
      expect(
        tournamentStageLoadsReadyForPinRefresh(
          primarySettled: true,
          allSettled: false,
          partialRefreshAlreadyScheduled: true,
        ),
        isFalse,
      );
      expect(
        tournamentStageLoadsReadyForPinRefresh(
          primarySettled: true,
          allSettled: true,
          partialRefreshAlreadyScheduled: true,
        ),
        isTrue,
      );
    },
  );
}

Future<void> _waitUntil(bool Function() predicate) async {
  for (var i = 0; i < 20; i++) {
    if (predicate()) return;
    await Future<void>.delayed(const Duration(milliseconds: 1));
  }
  fail('condition was not reached');
}
