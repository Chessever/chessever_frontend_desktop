import 'package:chessever/screens/tour_detail/games_tour/models/games_app_bar_view_model.dart';
import 'package:chessever/screens/tour_detail/games_tour/providers/games_app_bar_provider.dart';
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

}
