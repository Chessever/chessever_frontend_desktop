import 'package:chessever/screens/tour_detail/games_tour/models/games_app_bar_view_model.dart';
import 'package:chessever/screens/tour_detail/games_tour/providers/games_app_bar_provider.dart';
import 'package:chessever/screens/tour_detail/games_tour/providers/knockout_stage_id.dart';
import 'package:chessever/screens/tour_detail/games_tour/providers/round_ordering.dart';
import 'package:flutter_test/flutter_test.dart';

GamesAppBarModel _round({
  required String id,
  required String name,
  required DateTime? startsAt,
  required RoundStatus status,
}) {
  return GamesAppBarModel(
    id: id,
    name: name,
    startsAt: startsAt,
    roundStatus: status,
  );
}

List<String> _ids(List<GamesAppBarModel> rounds) =>
    rounds.map((round) => round.id).toList(growable: false);

void main() {
  test('a round played ahead of its planned start goes by its games', () {
    // Zamenhof Memorial 2026, Grupa B: Runda 8 was planned for New Year's Eve
    // at 15:15, after Runda 9, and played the evening before.
    final planned = DateTime.utc(2026, 12, 31, 15, 15);
    RoundGameTime game(String time, DateTime? lastMove) => (
      dateStart: DateTime(2026, 12, 30),
      timeStart: time,
      lastMoveTime: lastMove,
    );
    final evening = game('14:44:35', DateTime.utc(2026, 12, 30, 19, 17));

    final start = roundStartFromGames(planned, [evening]);
    expect(start, DateTime.utc(2026, 12, 30, 14, 44, 35));
    final rounds = [
      _round(
        id: 'r8',
        name: 'Runda 8',
        startsAt: start,
        status: RoundStatus.completed,
      ),
      _round(
        id: 'r9',
        name: 'Runda 9',
        startsAt: DateTime.utc(2026, 12, 31, 8, 15),
        status: RoundStatus.completed,
      ),
    ];
    expect(
      _ids(
        sortRoundsForDisplay(
          rounds,
          resolveDate: (round) => round.startsAt,
          now: DateTime.utc(2026, 12, 31, 16),
        ),
      ),
      ['r9', 'r8'],
    );

    // Another board of that round was online two weeks ahead.
    final ahead = (
      dateStart: DateTime(2026, 12, 15),
      timeStart: '16:27:59',
      lastMoveTime: DateTime.utc(2026, 12, 30, 18, 39),
    );
    expect(roundStartFromGames(planned, [evening, ahead]), start);

    // One early game, a game without a time, or only its day: as planned.
    for (final other in [
      game('15:15:00', planned.add(const Duration(hours: 2))),
      game('14:44:35', null),
      game('14:44:35', DateTime.utc(2026, 12, 30)),
    ]) {
      expect(roundStartFromGames(planned, [evening, other]), planned);
    }
    expect(roundStartFromGames(planned, const []), planned);
  });

  group('sortRoundsForDisplay', () {
    test('orders played newest first and upcoming soonest first', () {
      final now = DateTime(2026, 5, 27, 18);
      final rounds = [
        _round(
          id: 'r1',
          name: 'Round 1',
          startsAt: DateTime(2026, 5, 25, 18),
          status: RoundStatus.completed,
        ),
        _round(
          id: 'r2',
          name: 'Round 2',
          startsAt: DateTime(2026, 5, 26, 18),
          status: RoundStatus.completed,
        ),
        _round(
          id: 'r3',
          name: 'Round 3',
          startsAt: DateTime(2026, 5, 27, 18),
          status: RoundStatus.live,
        ),
        _round(
          id: 'r4',
          name: 'Round 4',
          startsAt: DateTime(2026, 5, 28, 18),
          status: RoundStatus.upcoming,
        ),
        _round(
          id: 'r5',
          name: 'Round 5',
          startsAt: DateTime(2026, 5, 29, 18),
          status: RoundStatus.upcoming,
        ),
        _round(
          id: 'r6',
          name: 'Round 6',
          startsAt: DateTime(2026, 5, 30, 18),
          status: RoundStatus.upcoming,
        ),
      ];

      final sorted = sortRoundsForDisplay(
        rounds,
        resolveDate: (round) => round.startsAt,
        now: now,
      );

      expect(_ids(sorted), ['r3', 'r2', 'r1', 'r4', 'r5', 'r6']);
    });

    test('lists an unstarted championship from Game 1 to Game 14', () {
      final now = DateTime.utc(2026, 11, 24, 13, 35);
      const days = [24, 25, 26, 28, 29, 30, 32, 33, 34, 36, 37, 38, 40, 41];
      final rounds = [
        for (var n = days.length; n >= 1; n--)
          _round(
            id: 'r$n',
            name: 'Game $n',
            startsAt: DateTime.utc(2026, 11, days[n - 1], 14),
            status: RoundStatus.upcoming,
          ),
      ];

      final sorted = sortRoundsForDisplay(
        rounds,
        resolveDate: (round) => round.startsAt,
        hasGames: (_) => true,
        hasStartedActivity: (_) => false,
        now: now,
      );

      expect(_ids(sorted), [for (var n = 1; n <= days.length; n++) 'r$n']);

      final selected = pickPreferredRoundForSelection(
        rounds,
        resolveDate: (round) => round.startsAt,
        hasGames: (_) => true,
        hasStartedActivity: (_) => false,
        now: now,
      );
      expect(selected?.id, 'r1');
    });

    test('promotes the next round once every started round is finished', () {
      final now = DateTime(2026, 3, 30, 16);
      final rounds = [
        _round(
          id: 'r1',
          name: 'Round 1',
          startsAt: now.subtract(const Duration(hours: 4)),
          status: RoundStatus.completed,
        ),
        _round(
          id: 'r2',
          name: 'Round 2',
          startsAt: now.add(const Duration(minutes: 119)),
          status: RoundStatus.upcoming,
        ),
        _round(
          id: 'r3',
          name: 'Round 3',
          startsAt: now.add(const Duration(days: 1)),
          status: RoundStatus.upcoming,
        ),
        _round(
          id: 'r4',
          name: 'Round 4',
          startsAt: now.add(const Duration(days: 2)),
          status: RoundStatus.upcoming,
        ),
      ];

      final sorted = sortRoundsForDisplay(
        rounds,
        resolveDate: (round) => round.startsAt,
        isRoundFullyPlayed: (round) => round.id == 'r1',
        now: now,
      );

      expect(_ids(sorted), ['r2', 'r1', 'r3', 'r4']);
    });

    test('does not promote while a started round is unfinished', () {
      final now = DateTime(2026, 3, 30, 16);
      final rounds = [
        _round(
          id: 'r1',
          name: 'Round 1',
          startsAt: now.subtract(const Duration(hours: 4)),
          status: RoundStatus.ongoing,
        ),
        _round(
          id: 'r2',
          name: 'Round 2',
          startsAt: now.add(const Duration(minutes: 30)),
          status: RoundStatus.upcoming,
        ),
        _round(
          id: 'r3',
          name: 'Round 3',
          startsAt: now.add(const Duration(days: 1)),
          status: RoundStatus.upcoming,
        ),
      ];

      final sorted = sortRoundsForDisplay(
        rounds,
        resolveDate: (round) => round.startsAt,
        isRoundFullyPlayed: (_) => false,
        now: now,
      );

      expect(_ids(sorted), ['r1', 'r2', 'r3']);
    });

    test('promotes a next round whose pairings are out days ahead', () {
      final now = DateTime(2026, 3, 30, 16);
      final rounds = [
        _round(
          id: 'r1',
          name: 'Round 1',
          startsAt: now.subtract(const Duration(hours: 4)),
          status: RoundStatus.completed,
        ),
        _round(
          id: 'r2',
          name: 'Round 2',
          startsAt: now.add(const Duration(days: 3)),
          status: RoundStatus.upcoming,
        ),
        _round(
          id: 'r3',
          name: 'Round 3',
          startsAt: now.add(const Duration(days: 4)),
          status: RoundStatus.upcoming,
        ),
      ];

      final sorted = sortRoundsForDisplay(
        rounds,
        resolveDate: (round) => round.startsAt,
        hasGames: (_) => true,
        isRoundFullyPlayed: (round) => round.id == 'r1',
        hasStartedActivity: (round) => round.id == 'r1',
        now: now,
      );

      expect(_ids(sorted), ['r2', 'r1', 'r3']);
    });

    test('promotes a start-after-previous round that has no start time', () {
      // Khelo Chess India 94.0: round 9 was set to start after round 8, so it
      // had no start time, and it sat below round 1 once its boards were out.
      final now = DateTime(2026, 10, 23, 10);
      final rounds = [
        for (var i = 1; i <= 8; i++)
          _round(
            id: 'r$i',
            name: 'Round $i',
            startsAt: DateTime(2026, 10, 16 + i, 9),
            status: RoundStatus.completed,
          ),
        _round(
          id: 'r9',
          name: 'Round 9',
          startsAt: null,
          status: RoundStatus.upcoming,
        ),
        _round(
          id: 'r10',
          name: 'Round 10',
          startsAt: null,
          status: RoundStatus.upcoming,
        ),
      ];

      final sorted = sortRoundsForDisplay(
        rounds,
        resolveDate: (round) => round.startsAt,
        hasGames: (round) => round.id != 'r10',
        isRoundFullyPlayed: (round) => round.id != 'r9' && round.id != 'r10',
        now: now,
      );

      expect(_ids(sorted), [
        'r9',
        'r8',
        'r7',
        'r6',
        'r5',
        'r4',
        'r3',
        'r2',
        'r1',
        'r10',
      ]);
    });

    test('treats a round holding only pairings as not yet started', () {
      final now = DateTime(2026, 3, 30, 16);
      final rounds = [
        _round(
          id: 'r1',
          name: 'Round 1',
          startsAt: now.subtract(const Duration(days: 1)),
          status: RoundStatus.completed,
        ),
        _round(
          id: 'r2',
          name: 'Round 2',
          startsAt: now.subtract(const Duration(minutes: 10)),
          status: RoundStatus.ongoing,
        ),
      ];

      final sorted = sortRoundsForDisplay(
        rounds,
        resolveDate: (round) => round.startsAt,
        hasGames: (_) => true,
        isRoundFullyPlayed: (round) => round.id == 'r1',
        hasStartedActivity: (round) => round.id == 'r1',
        now: now,
      );

      expect(_ids(sorted), ['r2', 'r1']);
    });

    test('never promotes over a live round', () {
      final now = DateTime(2026, 3, 30, 16);
      final rounds = [
        _round(
          id: 'r4',
          name: 'Round 4',
          startsAt: now.subtract(const Duration(hours: 3)),
          status: RoundStatus.completed,
        ),
        _round(
          id: 'r5',
          name: 'Round 5',
          startsAt: now.subtract(const Duration(minutes: 25)),
          status: RoundStatus.live,
        ),
        _round(
          id: 'r6',
          name: 'Round 6',
          startsAt: now.add(const Duration(minutes: 35)),
          status: RoundStatus.upcoming,
        ),
      ];

      final sorted = sortRoundsForDisplay(
        rounds,
        resolveDate: (round) => round.startsAt,
        isRoundFullyPlayed: (_) => true,
        now: now,
      );

      expect(_ids(sorted), ['r5', 'r4', 'r6']);
    });

    test('keeps future rounds without boards below the started rounds', () {
      final now = DateTime(2026, 3, 31, 16);
      final rounds = [
        _round(
          id: 'r1',
          name: 'Round 1',
          startsAt: now.subtract(const Duration(days: 2)),
          status: RoundStatus.completed,
        ),
        _round(
          id: 'r2',
          name: 'Round 2',
          startsAt: now.subtract(const Duration(days: 1)),
          status: RoundStatus.completed,
        ),
        _round(
          id: 'r3',
          name: 'Round 3',
          startsAt: now.add(const Duration(minutes: 121)),
          status: RoundStatus.upcoming,
        ),
        _round(
          id: 'r4',
          name: 'Round 4',
          startsAt: now.add(const Duration(days: 1)),
          status: RoundStatus.upcoming,
        ),
      ];

      final sorted = sortRoundsForDisplay(
        rounds,
        resolveDate: (round) => round.startsAt,
        hasGames: (round) => round.roundStatus != RoundStatus.upcoming,
        now: now,
      );

      expect(_ids(sorted), ['r2', 'r1', 'r3', 'r4']);
    });

    test('orders started generic rounds by round number when dates jump', () {
      final now = DateTime(2026, 4, 24, 16);
      final rounds = [
        _round(
          id: 'r10',
          name: 'Round 10',
          startsAt: DateTime(2026, 3, 22, 9, 15),
          status: RoundStatus.completed,
        ),
        _round(
          id: 'r11',
          name: 'Round 11',
          startsAt: DateTime(2026, 1, 10, 13, 15),
          status: RoundStatus.completed,
        ),
        _round(
          id: 'r12',
          name: 'Round 12',
          startsAt: DateTime(2026, 1, 11, 9, 15),
          status: RoundStatus.completed,
        ),
        _round(
          id: 'r13',
          name: 'Round 13',
          startsAt: DateTime(2026, 4, 24, 14, 15),
          status: RoundStatus.live,
        ),
      ];

      final sorted = sortRoundsForDisplay(
        rounds,
        resolveDate: (round) => round.startsAt,
        now: now,
      );

      expect(_ids(sorted), ['r13', 'r12', 'r11', 'r10']);
    });
  });

  group('pickPreferredRoundForSelection', () {
    test('selects the next round when the latest round is fully played', () {
      final now = DateTime(2026, 3, 30, 16);
      final rounds = [
        _round(
          id: 'r1',
          name: 'Round 1',
          startsAt: now.subtract(const Duration(hours: 4)),
          status: RoundStatus.completed,
        ),
        _round(
          id: 'r2',
          name: 'Round 2',
          startsAt: now.add(const Duration(minutes: 119)),
          status: RoundStatus.upcoming,
        ),
        _round(
          id: 'r3',
          name: 'Round 3',
          startsAt: now.add(const Duration(days: 1)),
          status: RoundStatus.upcoming,
        ),
      ];

      final selected = pickPreferredRoundForSelection(
        rounds,
        resolveDate: (round) => round.startsAt,
        hasGames: (_) => true,
        isRoundFullyPlayed: (round) => round.id == 'r1',
        now: now,
      );

      expect(selected?.id, 'r2');
    });

    test('selects a next round without a start time once play is over', () {
      final now = DateTime(2026, 10, 23, 10);
      final rounds = [
        _round(
          id: 'r7',
          name: 'Round 7',
          startsAt: DateTime(2026, 10, 20, 9),
          status: RoundStatus.completed,
        ),
        _round(
          id: 'r8',
          name: 'Round 8',
          startsAt: DateTime(2026, 10, 20, 14),
          status: RoundStatus.completed,
        ),
        _round(
          id: 'r9',
          name: 'Round 9',
          startsAt: null,
          status: RoundStatus.upcoming,
        ),
      ];

      final selected = pickPreferredRoundForSelection(
        rounds,
        resolveDate: (round) => round.startsAt,
        hasGames: (_) => true,
        isRoundFullyPlayed: (round) => round.id != 'r9',
        now: now,
      );

      expect(selected?.id, 'r9');
    });

    test('returns null when hasGames filters out every round', () {
      final now = DateTime(2026, 3, 30, 16);
      final rounds = [
        _round(
          id: 'r1',
          name: 'Round 1',
          startsAt: now.subtract(const Duration(hours: 4)),
          status: RoundStatus.completed,
        ),
        _round(
          id: 'r2',
          name: 'Round 2',
          startsAt: now.add(const Duration(hours: 1)),
          status: RoundStatus.upcoming,
        ),
      ];

      final selected = pickPreferredRoundForSelection(
        rounds,
        resolveDate: (round) => round.startsAt,
        hasGames: (_) => false,
        now: now,
      );

      expect(selected, isNull);
    });

    test(
      'prefers the most recent live round when multiple live rounds exist',
      () {
        final now = DateTime(2026, 3, 30, 16);
        final rounds = [
          _round(
            id: 'r1',
            name: 'Round 1',
            startsAt: now.subtract(const Duration(hours: 3)),
            status: RoundStatus.live,
          ),
          _round(
            id: 'r2',
            name: 'Round 2',
            startsAt: now.subtract(const Duration(hours: 1)),
            status: RoundStatus.live,
          ),
          _round(
            id: 'r3',
            name: 'Round 3',
            startsAt: now.add(const Duration(hours: 2)),
            status: RoundStatus.upcoming,
          ),
        ];

        final selected = pickPreferredRoundForSelection(
          rounds,
          resolveDate: (round) => round.startsAt,
          hasGames: (_) => true,
          now: now,
        );

        expect(selected?.id, 'r2');
      },
    );

    test('prefers highest generic started round when round dates jump', () {
      final now = DateTime(2026, 4, 24, 16);
      final rounds = [
        _round(
          id: 'r10',
          name: 'Round 10',
          startsAt: DateTime(2026, 3, 22, 9, 15),
          status: RoundStatus.completed,
        ),
        _round(
          id: 'r11',
          name: 'Round 11',
          startsAt: DateTime(2026, 1, 10, 13, 15),
          status: RoundStatus.completed,
        ),
        _round(
          id: 'r12',
          name: 'Round 12',
          startsAt: DateTime(2026, 1, 11, 9, 15),
          status: RoundStatus.completed,
        ),
      ];

      final selected = pickPreferredRoundForSelection(
        rounds,
        resolveDate: (round) => round.startsAt,
        hasGames: (_) => true,
        now: now,
      );

      expect(selected?.id, 'r12');
    });
  });

  group('selectRoundIdAfterLiveRoundsChanged', () {
    test('switches from a valid stale selection to the live round', () {
      final now = DateTime(2026, 6, 21, 11);
      final rounds = [
        _round(
          id: 'future-final',
          name: 'Finals | Game 1',
          startsAt: now.add(const Duration(hours: 1)),
          status: RoundStatus.upcoming,
        ),
        _round(
          id: 'live-semi',
          name: 'Semi Final 1 & Duels for 5th place | Game 2',
          startsAt: now.subtract(const Duration(minutes: 15)),
          status: RoundStatus.live,
        ),
        _round(
          id: 'old-semi',
          name: 'Semi Final 1 & Duels for 5th place | Game 1',
          startsAt: now.subtract(const Duration(minutes: 45)),
          status: RoundStatus.completed,
        ),
      ];

      final selected = selectRoundIdAfterLiveRoundsChanged(
        models: rounds,
        currentSelectedId: 'old-semi',
        stickySelection: (id: 'old-semi', userSelected: false),
        hasGames: (roundId) => roundId != 'future-final',
        resolveDate: (round) => round.startsAt,
      );

      expect(selected, 'live-semi');
    });

    test('preserves a valid user-selected sticky round', () {
      final now = DateTime(2026, 6, 21, 11);
      final rounds = [
        _round(
          id: 'live-semi',
          name: 'Semi Final 1 & Duels for 5th place | Game 2',
          startsAt: now.subtract(const Duration(minutes: 15)),
          status: RoundStatus.live,
        ),
        _round(
          id: 'old-semi',
          name: 'Semi Final 1 & Duels for 5th place | Game 1',
          startsAt: now.subtract(const Duration(minutes: 45)),
          status: RoundStatus.completed,
        ),
      ];

      final selected = selectRoundIdAfterLiveRoundsChanged(
        models: rounds,
        currentSelectedId: 'old-semi',
        stickySelection: (id: 'old-semi', userSelected: true),
        hasGames: (_) => true,
        resolveDate: (round) => round.startsAt,
      );

      expect(selected, 'old-semi');
    });
  });

  group('roundSlugDerivedKnockoutStageId', () {
    test(
      'maps FIDE team knockout round slug to the app-bar synthetic stage id',
      () {
        final id = roundSlugDerivedKnockoutStageId(
          tourId: 'AbN0a0LQ',
          roundSlug: 'semi-final-1-duels-for-5th-place-game-2',
        );

        expect(
          id,
          'knockout-stage-AbN0a0LQ-semi-final-1-duels-for-5th-place-game-2',
        );
      },
    );

    test('maps legacy double-dash stage slugs to the stage id', () {
      final id = roundSlugDerivedKnockoutStageId(
        tourId: 'tour-1',
        roundSlug: 'quarter-finals--game-1',
      );

      expect(id, 'knockout-stage-tour-1-quarter-finals');
    });
  });
}
