import 'dart:async';
import 'package:chessever/screens/group_event/model/about_tour_model.dart';
import 'package:chessever/screens/group_event/model/tour_detail_view_model.dart';
import 'package:chessever/screens/tour_detail/games_tour/models/games_app_bar_view_model.dart';
import 'package:chessever/screens/tour_detail/provider/tour_detail_mode_provider.dart';
import 'package:chessever/screens/tour_detail/provider/tour_detail_screen_provider.dart';

import 'package:chessever/repository/supabase/tour/tour.dart';
import 'package:chessever/repository/supabase/tour/tour_repository.dart';
import 'package:chessever/screens/standings/player_standing_model.dart';
import 'package:chessever/screens/tour_detail/player_tour/player_tour_screen_provider.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

class _OverlappingSnapshotNotifier extends PlayerTourScreenNotifier {
  static final builds = <Completer<PlayerTourStandingsSnapshot>>[];

  @override
  Future<PlayerTourStandingsSnapshot> build() {
    final completer = Completer<PlayerTourStandingsSnapshot>();
    builds.add(completer);
    return completer.future;
  }
}

class _EmptySnapshotNotifier extends PlayerTourScreenNotifier {
  @override
  Future<PlayerTourStandingsSnapshot> build() async =>
      PlayerTourStandingsSnapshot.empty;
}

class _PublishedSnapshotNotifier extends PlayerTourScreenNotifier {
  @override
  Future<PlayerTourStandingsSnapshot> build() async =>
      PlayerTourStandingsSnapshot.empty;

  void publish(List<PlayerStandingModel> standings) {
    state = AsyncData(
      PlayerTourStandingsSnapshot(
        tourIds: const {'stable-tour'},
        standings: standings,
      ),
    );
  }
}

class _ConflictingIdentitySnapshotNotifier extends PlayerTourScreenNotifier {
  @override
  Future<PlayerTourStandingsSnapshot> build() async =>
      const PlayerTourStandingsSnapshot(
        tourIds: {'stable-tour'},
        standings: [
          PlayerStandingModel(
            countryCode: 'USA',
            name: 'Same, Player',
            score: 2500,
            scoreChange: 0,
            matchScore: '9 / 9',
            fideId: 222,
          ),
        ],
      );
}

class _ControlledRosterRepository implements TourRepository {
  final calls = <Completer<List<TournamentPlayer>>>[];
  int activeRequests = 0;
  int maxActiveRequests = 0;

  @override
  Future<List<TournamentPlayer>> getTourPlayers(String tourId) {
    expect(tourId, 'stable-tour');
    final completer = Completer<List<TournamentPlayer>>();
    calls.add(completer);
    activeRequests += 1;
    if (activeRequests > maxActiveRequests) {
      maxActiveRequests = activeRequests;
    }
    return completer.future.whenComplete(() => activeRequests -= 1);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _ConflictingIdentityRosterRepository implements TourRepository {
  @override
  Future<List<TournamentPlayer>> getTourPlayers(String tourId) async {
    expect(tourId, 'stable-tour');
    return [
      TournamentPlayer(
        federation: 'USA',
        name: 'Same Player',
        fideId: 111,
        played: 3,
        rating: 2400,
        score: 2,
      ),
    ];
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _CountingRosterRepository implements TourRepository {
  int calls = 0;

  @override
  Future<List<TournamentPlayer>> getTourPlayers(String tourId) async {
    expect(tourId, 'stable-tour');
    calls += 1;
    return const <TournamentPlayer>[];
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

void main() {
  for (final gamesFirst in [true, false]) {
    test(
      'empty roster keeps game standings (games first: $gamesFirst)',
      () async {
        _OverlappingSnapshotNotifier.builds.clear();
        final repository = _ControlledRosterRepository();
        final container = ProviderContainer(
          overrides: [
            selectedBroadcastModelProvider.overrideWith((ref) => null),
            tourRepositoryProvider.overrideWithValue(repository),
            playerTourStandingsSnapshotProvider.overrideWith(
              _OverlappingSnapshotNotifier.new,
            ),
          ],
        );
        addTearDown(container.dispose);
        final tour = Tour.fromJson({
          'id': 'stable-tour',
          'name': 'Event',
          'slug': 'event',
          'created_at': '2026-12-19T00:00:00Z',
          'url': '',
          'tier': 1,
          'dates': [],
          'players': [],
          'info': {'standingsSource': 'chess-results'},
        });
        container
            .read(tourDetailScreenProvider.notifier)
            .setDataState(
              TourDetailViewModel(
                aboutTourModel: AboutTourModel.fromTour(tour),
                liveTourIds: const [],
                tours: [
                  TourModel(tour: tour, roundStatus: RoundStatus.completed),
                ],
              ),
            );
        final provider = tournamentRosterStandingsProvider('stable-tour');
        final subscription = container.listen(provider, (_, _) {});
        addTearDown(subscription.close);
        await Future<void>.delayed(Duration.zero);
        void finishGames() {
          _OverlappingSnapshotNotifier.builds.single.complete(
            const PlayerTourStandingsSnapshot(
              fromGamesOnly: true,
              tourIds: {'stable-tour'},
              standings: [
                PlayerStandingModel(
                  countryCode: 'USA',
                  name: 'Round One',
                  score: 2500,
                  scoreChange: 0,
                  matchScore: '1 / 1',
                ),
              ],
            ),
          );
        }

        void finishRoster() => repository.calls.single.complete([]);
        (gamesFirst ? finishGames : finishRoster)();
        await Future<void>.delayed(Duration.zero);
        expect(
          container.read(provider).valueOrNull?.length,
          gamesFirst ? null : 0,
        );
        (gamesFirst ? finishRoster : finishGames)();
        await Future<void>.delayed(Duration.zero);
        expect(
          container.read(provider).valueOrNull?.single.matchScore,
          '1 / 1',
        );
      },
    );
  }

  test(
    'successful empty roster resolves as data instead of loading forever',
    () async {
      final repository = _CountingRosterRepository();
      final container = ProviderContainer(
        overrides: [
          tourRepositoryProvider.overrideWithValue(repository),
          playerTourStandingsSnapshotProvider.overrideWith(
            _EmptySnapshotNotifier.new,
          ),
          tournamentRosterRefreshIntervalProvider.overrideWithValue(
            const Duration(days: 1),
          ),
        ],
      );
      addTearDown(container.dispose);
      final provider = tournamentRosterStandingsProvider('stable-tour');
      final subscription = container.listen(
        provider,
        (previous, next) {},
        fireImmediately: true,
      );
      addTearDown(subscription.close);
      for (var i = 0; i < 3; i += 1) {
        await Future<void>.delayed(Duration.zero);
      }

      expect(repository.calls, 1);
      expect(container.read(provider).valueOrNull, isEmpty);
    },
  );

  test(
    'authoritative empty refresh clears previously published roster rows',
    () async {
      final repository = _ControlledRosterRepository();
      final container = ProviderContainer(
        overrides: [
          tourRepositoryProvider.overrideWithValue(repository),
          playerTourStandingsSnapshotProvider.overrideWith(
            _EmptySnapshotNotifier.new,
          ),
          tournamentRosterRefreshIntervalProvider.overrideWithValue(
            const Duration(milliseconds: 1),
          ),
        ],
      );
      addTearDown(container.dispose);
      final provider = tournamentRosterStandingsProvider('stable-tour');
      final subscription = container.listen(
        provider,
        (previous, next) {},
        fireImmediately: true,
      );
      addTearDown(subscription.close);
      await Future<void>.delayed(Duration.zero);

      repository.calls.single.complete([
        TournamentPlayer(
          federation: 'USA',
          name: 'Stale Player',
          fideId: 1,
          played: 1,
          rating: 2400,
          score: 1,
        ),
      ]);
      for (var i = 0; i < 20 && repository.calls.length < 2; i += 1) {
        await Future<void>.delayed(const Duration(milliseconds: 2));
      }
      expect(container.read(provider).valueOrNull?.single.name, 'Stale Player');

      repository.calls[1].complete(const <TournamentPlayer>[]);
      for (var i = 0; i < 3; i += 1) {
        await Future<void>.delayed(Duration.zero);
      }

      expect(container.read(provider).valueOrNull, isEmpty);
    },
  );

  test('standings move players as results come in', () async {
    final repository = _ControlledRosterRepository();
    final container = ProviderContainer(
      overrides: [
        tourRepositoryProvider.overrideWithValue(repository),
        playerTourStandingsSnapshotProvider.overrideWith(
          _PublishedSnapshotNotifier.new,
        ),
        tournamentRosterRefreshIntervalProvider.overrideWithValue(
          const Duration(milliseconds: 1),
        ),
      ],
    );
    addTearDown(container.dispose);
    final provider = tournamentRosterStandingsProvider('stable-tour');
    final subscription = container.listen(provider, (_, _) {});
    addTearDown(subscription.close);
    const ids = {'Erigaisi': 1, 'Pragg': 2, 'Bu': 3, 'Livaic': 4, 'Carlsen': 5};
    TournamentPlayer roster(String name, int rank, double score, int played) =>
        TournamentPlayer(
          federation: 'IND',
          name: name,
          fideId: ids[name],
          played: played,
          rating: 2700,
          score: score,
          rank: rank,
        );
    Future<void> answerRoster(List<TournamentPlayer> players) async {
      for (
        var i = 0;
        i < 50 &&
            (repository.calls.isEmpty || repository.calls.last.isCompleted);
        i += 1
      ) {
        await Future<void>.delayed(const Duration(milliseconds: 1));
      }
      repository.calls.last.complete(players);
      await Future<void>.delayed(Duration.zero);
    }

    List<String> table() => [
      for (final row in container.read(provider).requireValue)
        '${row.overallRank} ${row.name} ${row.matchScore}',
    ];

    await answerRoster([
      roster('Erigaisi', 1, 6, 7),
      roster('Pragg', 2, 6, 7),
      roster('Bu', 3, 5, 7),
      roster('Livaic', 4, 5, 7),
      roster('Carlsen', 5, 5, 7),
    ]);

    // Carlsen wins and the leaders draw before the server's table has it.
    (container.read(playerTourStandingsSnapshotProvider.notifier)
            as _PublishedSnapshotNotifier)
        .publish([
          for (final (index, (name, score))
              in const [
                ('Pragg', '6.5 / 8'),
                ('Erigaisi', '6.5 / 8'),
                ('Carlsen', '6 / 8'),
                ('Bu', '5 / 7'),
                ('Livaic', '5 / 7'),
              ].indexed)
            PlayerStandingModel(
              countryCode: 'IND',
              name: name,
              score: 2700,
              scoreChange: 0,
              matchScore: score,
              fideId: ids[name],
              overallRank: index + 1,
            ),
        ]);
    await Future<void>.delayed(Duration.zero);
    expect(table(), [
      // Level on points, the server's order holds.
      '1 Erigaisi 6.5 / 8',
      '2 Pragg 6.5 / 8',
      '3 Carlsen 6 / 8',
      '4 Bu 5 / 7',
      '5 Livaic 5 / 7',
    ]);

    // Once the server has every score, its order and ranks are the table.
    await answerRoster([
      roster('Pragg', 1, 6.5, 8),
      roster('Erigaisi', 2, 6.5, 8),
      roster('Carlsen', 3, 6, 8),
      roster('Livaic', 4, 5, 7),
      roster('Bu', 5, 5, 7),
    ]);
    expect(table(), [
      '1 Pragg 6.5 / 8',
      '2 Erigaisi 6.5 / 8',
      '3 Carlsen 6 / 8',
      '4 Livaic 5 / 7',
      '5 Bu 5 / 7',
    ]);
  });

  test(
    'roster and live rows with conflicting FIDE IDs remain separate',
    () async {
      final container = ProviderContainer(
        overrides: [
          tourRepositoryProvider.overrideWithValue(
            _ConflictingIdentityRosterRepository(),
          ),
          playerTourStandingsSnapshotProvider.overrideWith(
            _ConflictingIdentitySnapshotNotifier.new,
          ),
          tournamentRosterRefreshIntervalProvider.overrideWithValue(
            const Duration(days: 1),
          ),
        ],
      );
      addTearDown(container.dispose);
      final provider = tournamentRosterStandingsProvider('stable-tour');
      final subscription = container.listen(
        provider,
        (previous, next) {},
        fireImmediately: true,
      );
      addTearDown(subscription.close);
      for (var i = 0; i < 4; i += 1) {
        await Future<void>.delayed(Duration.zero);
      }

      final standings = container.read(provider).valueOrNull;
      expect(standings, isNotNull);
      expect(
        standings!.map((standing) => standing.fideId).whereType<int>().toSet(),
        {111, 222},
      );
    },
  );

  test(
    'superseded standings build cannot retag the published snapshot',
    () async {
      _OverlappingSnapshotNotifier.builds.clear();
      final container = ProviderContainer(
        overrides: [
          playerTourStandingsSnapshotProvider.overrideWith(
            _OverlappingSnapshotNotifier.new,
          ),
        ],
      );
      addTearDown(container.dispose);
      final subscription = container.listen(
        playerTourStandingsSnapshotProvider,
        (previous, next) {},
        fireImmediately: true,
      );
      addTearDown(subscription.close);
      await Future<void>.delayed(Duration.zero);
      expect(_OverlappingSnapshotNotifier.builds, hasLength(1));

      container.invalidate(playerTourStandingsSnapshotProvider);
      await Future<void>.delayed(Duration.zero);
      expect(_OverlappingSnapshotNotifier.builds, hasLength(2));

      const eventB = PlayerTourStandingsSnapshot(
        tourIds: {'event-b'},
        standings: [
          PlayerStandingModel(
            countryCode: 'USA',
            name: 'Same Player',
            score: 2500,
            scoreChange: 0,
            matchScore: '4 / 5',
          ),
        ],
      );
      const eventA = PlayerTourStandingsSnapshot(
        tourIds: {'event-a'},
        standings: [
          PlayerStandingModel(
            countryCode: 'USA',
            name: 'Same Player',
            score: 2500,
            scoreChange: 0,
            matchScore: '2 / 5',
          ),
        ],
      );
      _OverlappingSnapshotNotifier.builds[1].complete(eventB);
      await Future<void>.delayed(Duration.zero);
      expect(
        container.read(playerTourStandingsSnapshotProvider).valueOrNull,
        same(eventB),
      );

      _OverlappingSnapshotNotifier.builds[0].complete(eventA);
      await Future<void>.delayed(Duration.zero);
      expect(
        container.read(playerTourStandingsSnapshotProvider).valueOrNull,
        same(eventB),
      );

      container.invalidate(playerTourStandingsSnapshotProvider);
      await Future<void>.delayed(Duration.zero);
      expect(_OverlappingSnapshotNotifier.builds, hasLength(3));
      expect(
        container.read(playerTourStandingsSnapshotProvider).valueOrNull,
        same(eventB),
      );
    },
  );

  test('roster refresh serializes an immediate cancel and resume', () async {
    final repository = _ControlledRosterRepository();
    final container = ProviderContainer(
      overrides: [
        tourRepositoryProvider.overrideWithValue(repository),
        playerTourStandingsSnapshotProvider.overrideWith(
          _EmptySnapshotNotifier.new,
        ),
        tournamentRosterRefreshIntervalProvider.overrideWithValue(
          const Duration(days: 1),
        ),
      ],
    );
    addTearDown(container.dispose);
    final provider = tournamentRosterStandingsProvider('stable-tour');
    final firstSubscription = container.listen(
      provider,
      (previous, next) {},
      fireImmediately: true,
    );
    await Future<void>.delayed(Duration.zero);
    expect(repository.calls, hasLength(1));

    firstSubscription.close();
    final resumedSubscription = container.listen(
      provider,
      (previous, next) {},
      fireImmediately: true,
    );
    addTearDown(resumedSubscription.close);
    await Future<void>.delayed(Duration.zero);

    expect(repository.calls, hasLength(1));
    expect(repository.maxActiveRequests, 1);

    repository.calls.first.complete(const <TournamentPlayer>[]);
    await Future<void>.delayed(Duration.zero);
    await Future<void>.delayed(Duration.zero);
    expect(repository.calls, hasLength(2));
    expect(repository.maxActiveRequests, 1);

    repository.calls[1].complete(const <TournamentPlayer>[]);
    await Future<void>.delayed(Duration.zero);
  });

  test(
    'resumed listener ignores completion from the canceled generation',
    () async {
      final repository = _ControlledRosterRepository();
      final container = ProviderContainer(
        overrides: [
          tourRepositoryProvider.overrideWithValue(repository),
          playerTourStandingsSnapshotProvider.overrideWith(
            _EmptySnapshotNotifier.new,
          ),
          tournamentRosterRefreshIntervalProvider.overrideWithValue(
            const Duration(days: 1),
          ),
        ],
      );
      addTearDown(container.dispose);
      final provider = tournamentRosterStandingsProvider('stable-tour');
      final firstSubscription = container.listen(
        provider,
        (previous, next) {},
        fireImmediately: true,
      );
      await Future<void>.delayed(Duration.zero);
      expect(repository.calls, hasLength(1));

      firstSubscription.close();
      final resumedSubscription = container.listen(
        provider,
        (previous, next) {},
        fireImmediately: true,
      );
      addTearDown(resumedSubscription.close);
      repository.calls.first.complete([
        TournamentPlayer(
          federation: 'USA',
          name: 'Canceled Result',
          fideId: 1,
          played: 1,
          rating: 2400,
          score: 1,
        ),
      ]);
      for (var i = 0; i < 3; i += 1) {
        await Future<void>.delayed(Duration.zero);
      }

      expect(container.read(provider).valueOrNull, isNull);
      expect(repository.calls, hasLength(2));

      repository.calls[1].complete([
        TournamentPlayer(
          federation: 'USA',
          name: 'Current Result',
          fideId: 2,
          played: 1,
          rating: 2450,
          score: 1,
        ),
      ]);
      for (var i = 0; i < 3; i += 1) {
        await Future<void>.delayed(Duration.zero);
      }

      expect(
        container.read(provider).valueOrNull?.single.name,
        'Current Result',
      );
    },
  );

  test('roster refresh timer stops without listeners and restarts', () async {
    final repository = _CountingRosterRepository();
    final container = ProviderContainer(
      overrides: [
        tourRepositoryProvider.overrideWithValue(repository),
        playerTourStandingsSnapshotProvider.overrideWith(
          _EmptySnapshotNotifier.new,
        ),
        tournamentRosterRefreshIntervalProvider.overrideWithValue(
          const Duration(milliseconds: 20),
        ),
      ],
    );
    addTearDown(container.dispose);
    final provider = tournamentRosterStandingsProvider('stable-tour');
    var subscription = container.listen(
      provider,
      (previous, next) {},
      fireImmediately: true,
    );
    await Future<void>.delayed(const Duration(milliseconds: 70));
    expect(repository.calls, greaterThanOrEqualTo(2));

    subscription.close();
    final callsAfterCancel = repository.calls;
    await Future<void>.delayed(const Duration(milliseconds: 70));
    expect(repository.calls, callsAfterCancel);

    subscription = container.listen(
      provider,
      (previous, next) {},
      fireImmediately: true,
    );
    await Future<void>.delayed(const Duration(milliseconds: 70));
    expect(repository.calls, greaterThan(callsAfterCancel));

    subscription.close();
    final callsAfterSecondCancel = repository.calls;
    await Future<void>.delayed(const Duration(milliseconds: 70));
    expect(repository.calls, callsAfterSecondCancel);
  });
}
