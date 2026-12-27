import 'dart:async';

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

/// A Swiss of 114 boards in every round, whose tour page can be held back.
class _OpenRepo extends _FakeRoundAutoloadRepo {
  _OpenRepo() {
    rounds = [
      for (final id in ['round-1', 'round-2', 'round-3', 'round-4', 'round-5'])
        EventRailRoundMetadata(
          id: id,
          name: id,
          startsAt: DateTime.now().subtract(const Duration(hours: 5)),
          createdAt: DateTime.now().subtract(const Duration(days: 1)),
        ),
    ];
  }

  Completer<void>? tourGate;
  Completer<void>? roundGate;
  Completer<void>? wholeRoundGate;
  int roundRequests = 0;
  Map<String, int> boards = {};
  String status = '1-0';
  bool fail = false;
  int total = 4 * 114;

  List<Games> _round(String id) => [
    if (id != 'round-5')
      for (var board = 1; board <= (boards[id] ?? 114); board++)
        _railGame(
          id: '$id-b$board',
          roundId: id,
          boardNumber: board,
          status: status,
        ),
  ];

  List<Games> _page(List<Games> games, int limit, int offset) =>
      games.skip(offset).take(limit).toList();

  @override
  Future<int> countGamesByTourId(String tourId) async => total;

  @override
  Future<int> countEventRailGamesByRoundIds(List<String> roundIds) async =>
      [for (final id in roundIds) ..._round(id)].length;

  @override
  Future<List<Games>> getEventRailGamesByTourId(
    String tourId, {
    required int limit,
    int offset = 0,
  }) async {
    await tourGate?.future;
    return _page(
      [
        for (final id in ['round-4', 'round-3', 'round-2', 'round-1'])
          ..._round(id),
      ],
      limit,
      offset,
    );
  }

  @override
  Future<List<Games>> getEventRailGamesByRoundIds(
    List<String> roundIds, {
    required int limit,
    int offset = 0,
  }) async {
    roundRequests++;
    final failed = fail;
    final answer = _page(
      [
        for (final id in [...roundIds]..sort()) ..._round(id),
      ],
      limit,
      offset,
    );
    if (roundIds.any((id) => id != 'round-4')) await roundGate?.future;
    if (limit > kEventRailGamesPageSize) await wholeRoundGate?.future;
    if (failed) throw Exception('offline');
    return answer;
  }

  @override
  Future<Games> getEventRailGameById(String gameId) async =>
      _round('round-4').first;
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
      final loadedNow = await container.read(provider.notifier).loadRoundGames(
        const ['round-2'],
      );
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

  test('an opened round keeps its games, whatever else is loading', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    Future<void> turn() => Future<void>.delayed(Duration.zero);
    ({
      _OpenRepo repo,
      EventRailGamesNotifier rail,
      Future<void> ready,
      EventRailRoundLoad Function(String id) load,
      int Function(String id) games,
      String Function(String gameId) result,
    })
    open() {
      final repo = _OpenRepo();
      final container = ProviderContainer(
        overrides: [gameRepositoryProvider.overrideWithValue(repo)],
      );
      addTearDown(container.dispose);
      final provider = eventRailGamesProvider(
        const EventRailGamesProviderKey(
          ownerId: 'tab-1',
          eventKey: BoardTabEventGamesKey(
            tourId: 'tour-tt',
            selectedRoundId: 'round-4',
            selectedGameId: 'round-4-b1',
          ),
        ),
      );
      container.listen(provider, (_, _) {});
      EventRailGamesState state() => container.read(provider).requireValue;
      return (
        repo: repo,
        rail: container.read(provider.notifier),
        ready: container.read(provider.future),
        load: (id) => state().roundLoad([id]),
        games: (id) => state().games.where((g) => g.roundId == id).length,
        result:
            (id) => state().games.singleWhere((g) => g.id == id).status.name,
      );
    }

    // Vasif, World Rapid 2026: rounds with 114 finished games said "No games
    // published yet", because a refresh wrote back the list from before the tap.
    for (final more in [false, true]) {
      for (final tapAnswersFirst in [true, false]) {
        final reason = 'more: $more, tap answers first: $tapAnswersFirst';
        final board = open();
        await board.ready;
        expect(board.load('round-1'), EventRailRoundLoad.unasked);
        board.repo.tourGate = Completer();
        final background =
            more ? board.rail.loadMore() : board.rail.refreshLoadedMetadata();
        await turn();
        if (!tapAnswersFirst) board.repo.roundGate = Completer();
        final taps = [
          for (final id in ['round-1', 'round-2', 'round-3'])
            board.rail.loadRoundGames([id]),
        ];
        await turn();
        board.repo.tourGate!.complete();
        await background;
        if (!tapAnswersFirst) {
          expect(
            board.load('round-1'),
            EventRailRoundLoad.loading,
            reason: reason,
          );
          board.repo.roundGate!.complete();
        }
        await Future.wait(taps);
        for (final id in ['round-1', 'round-2', 'round-3']) {
          expect(board.load(id), EventRailRoundLoad.loaded, reason: reason);
          expect(board.games(id), greaterThanOrEqualTo(64), reason: reason);
        }
      }
    }

    // Three sections in one heading, tapped before the rail has loaded, and
    // the tab left meanwhile.
    final early = open();
    final tap = early.rail.loadRoundGames(['round-1', 'round-2', 'round-3']);
    await early.ready;
    early.rail.setForeground(false);
    await tap;
    for (final id in ['round-1', 'round-2', 'round-3']) {
      expect(early.games(id), 114, reason: id);
    }

    // An error is no answer; only the server's own answer means "no games".
    early.repo.fail = true;
    await early.rail.loadRoundGames(['round-5']);
    expect(early.load('round-5'), EventRailRoundLoad.failed);
    early.repo.fail = false;
    await early.rail.loadRoundGames(['round-5']);
    expect(early.load('round-5'), EventRailRoundLoad.empty);
    expect(early.games('round-5'), 0);

    // Opened by the reader: one request to the last board, however often it is
    // tapped, also for a round that is here in part.
    final whole = open();
    await whole.ready;
    expect(whole.games('round-4'), 64);
    whole.repo.roundRequests = 0;
    await Future.wait([
      for (final id in ['round-3', 'round-4', 'round-3', 'round-4'])
        whole.rail.openRound([id]),
    ]);
    await whole.rail.openRound(['round-3']);
    expect(whole.games('round-3'), 114);
    expect(whole.games('round-4'), 114);
    expect(whole.repo.roundRequests, 2);

    // Opened while half of its pairings were out: the others follow.
    final growing = open();
    growing.repo
      ..boards = {'round-2': 50}
      ..status = '*'
      ..total = 392;
    await growing.ready;
    await growing.rail.refreshLoadedMetadata();
    await growing.rail.openRound(['round-2']);
    expect(growing.games('round-2'), 50);
    growing.repo
      ..boards = {}
      ..total = 456;
    await growing.rail.refreshLoadedMetadata();
    await turn();
    expect(growing.games('round-2'), 114);

    // A result corrected while a round was being read is not taken back.
    final live = open();
    live.repo
      ..status = '1/2-1/2'
      ..wholeRoundGate = Completer();
    await live.ready;
    final reading = live.rail.openRound(['round-4']);
    await turn();
    live.repo.status = '1-0';
    await live.rail.refreshLoadedMetadata();
    expect(live.result('round-4-b1'), 'whiteWins');
    live.repo.wholeRoundGate!.complete();
    await reading;
    expect(live.games('round-4'), 114);
    expect(live.result('round-4-b1'), 'whiteWins');

    // Published after the pages were counted: the last page keeps it, and
    // clears the error of a round it brings itself.
    final late = open();
    late.repo.total = 128;
    await late.ready;
    await late.rail.loadRoundGames(['round-1']);
    late.repo.fail = true;
    await late.rail.loadRoundGames(['round-3']);
    expect(late.load('round-3'), EventRailRoundLoad.failed);
    await late.rail.loadMore();
    expect(late.games('round-1'), 114);
    expect(late.load('round-3'), EventRailRoundLoad.loaded);
  });
}
