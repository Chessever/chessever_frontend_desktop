import 'package:chessever/desktop/state/active_board_game.dart';
import 'package:chessever/desktop/state/event_rail_games.dart';
import 'package:chessever/repository/supabase/game/game_repository.dart';
import 'package:chessever/repository/supabase/game/games.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

Games _railGame({
  required String id,
  required String roundId,
  required int boardNumber,
  String status = '*',
}) {
  return Games(
    id: id,
    roundId: roundId,
    roundSlug: roundId,
    tourId: 'tour-tt',
    tourSlug: 'titled-tuesday',
    name: 'Board $boardNumber',
    players: <Player>[
      Player(
        name: 'White $boardNumber',
        title: 'GM',
        rating: 2700,
        fideId: boardNumber * 2,
        fed: 'USA',
        clock: 180,
        team: '',
      ),
      Player(
        name: 'Black $boardNumber',
        title: 'GM',
        rating: 2680,
        fideId: boardNumber * 2 + 1,
        fed: 'GER',
        clock: 180,
        team: '',
      ),
    ],
    status: status,
    lastMove: 'e2e4',
    boardNr: boardNumber,
  );
}

class _FakeRoundAutoloadRepo implements GameRepository {
  List<Games> round1Games = <Games>[
    _railGame(id: 'r1-b1', roundId: 'round-1', boardNumber: 1, status: '1-0'),
  ];
  List<Games> round2Games = <Games>[];
  List<EventRailRoundMetadata> rounds = <EventRailRoundMetadata>[
    EventRailRoundMetadata(
      id: 'round-1',
      name: 'Round 1',
      startsAt: DateTime.now().subtract(const Duration(minutes: 10)),
      createdAt: DateTime.now().subtract(const Duration(minutes: 15)),
    ),
    EventRailRoundMetadata(
      id: 'round-2',
      name: 'Round 2',
      startsAt: DateTime.now().add(const Duration(minutes: 2)),
      createdAt: DateTime.now().subtract(const Duration(minutes: 1)),
    ),
  ];

  @override
  Future<List<EventRailRoundMetadata>> getEventRailRoundsByTourId(
    String tourId,
  ) async => rounds;

  @override
  Future<int> countGamesByTourId(String tourId) async =>
      round1Games.length + round2Games.length;

  @override
  Future<int> countEventRailGamesByRoundIds(List<String> roundIds) async {
    var total = 0;
    if (roundIds.contains('round-1')) total += round1Games.length;
    if (roundIds.contains('round-2')) total += round2Games.length;
    return total;
  }

  @override
  Future<List<Games>> getEventRailGamesByTourId(
    String tourId, {
    required int limit,
    int offset = 0,
  }) async {
    // Canonical tour page holds Round 1 only to verify round-specific merge &
    // _retainAuthoritativeRows preservation when totalCount changes.
    if (offset > 0) return const <Games>[];
    return round1Games;
  }

  @override
  Future<int> countEventRailGamesBeforeSelectedInRound({
    required String roundId,
    required String selectedGameId,
    int? selectedBoardNumber,
  }) async => 0;

  @override
  Future<List<Games>> getEventRailGamesByRoundId(
    String roundId, {
    required int limit,
    int offset = 0,
  }) async =>
      getEventRailGamesByRoundIds([roundId], limit: limit, offset: offset);

  @override
  Future<List<Games>> getEventRailGamesByRoundIds(
    List<String> roundIds, {
    required int limit,
    int offset = 0,
  }) async {
    if (offset > 0) return const <Games>[];
    return <Games>[
      if (roundIds.contains('round-2')) ...round2Games,
      if (roundIds.contains('round-1')) ...round1Games,
    ];
  }

  @override
  Future<Games> getEventRailGameById(String gameId) async {
    final all = <Games>[...round1Games, ...round2Games];
    return all.firstWhere((game) => game.id == gameId);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  test(
    'loadRoundGames tracks an expanded empty round and auto-loads + retains it once Round 2 publishes',
    () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      final repo = _FakeRoundAutoloadRepo();
      final container = ProviderContainer(
        overrides: [gameRepositoryProvider.overrideWithValue(repo)],
      );
      addTearDown(container.dispose);

      const key = EventRailGamesProviderKey(
        ownerId: 'tab-1',
        eventKey: BoardTabEventGamesKey(
          tourId: 'tour-tt',
          selectedRoundId: 'round-1',
          selectedGameId: 'r1-b1',
        ),
      );
      final provider = eventRailGamesProvider(key);
      final sub = container.listen(provider, (_, _) {});
      addTearDown(sub.close);

      final initial = await container.read(provider.future);
      expect(initial.games.map((g) => g.id), ['r1-b1']);

      // User expands Round 2 before pairings publish.
      final loadedNow = await container
          .read(provider.notifier)
          .loadRoundGames(const ['round-2']);
      expect(loadedNow, isFalse);
      final waiting = container.read(provider).requireValue;
      expect(waiting.loadingRoundIds, isEmpty);
      expect(waiting.watchedEmptyRoundIds, contains('round-2'));

      // Round 2 publishes its games (2 minutes before nominal startsAt).
      repo.round2Games = <Games>[
        _railGame(id: 'r2-b1', roundId: 'round-2', boardNumber: 1),
        _railGame(id: 'r2-b2', roundId: 'round-2', boardNumber: 2),
      ];

      final refreshed =
          await container.read(provider.notifier).refreshLoadedMetadata();
      expect(refreshed, isTrue);

      final updated = container.read(provider).requireValue;
      expect(
        updated.games.map((g) => g.id),
        containsAll(<String>['r1-b1', 'r2-b1', 'r2-b2']),
      );
      expect(updated.watchedEmptyRoundIds, isNot(contains('round-2')));
    },
  );
}
