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
  Completer<void>? wholeRoundGate;
  int roundRequests = 0;
  final List<List<String>> readings = [];
  Map<String, int> boards = {};
  String status = '1-0';
  bool countFails = false;
  bool wholeRoundsFail = false;
  String? missed;

  /// Rounds whose pairings were taken back and made anew.
  Set<String> repaired = {};
  bool fail = false;

  List<Games> _round(String id) => [
    for (
      var board = 1;
      board <= (boards[id] ?? (id == 'round-5' ? 0 : 114));
      board++
    )
      _railGame(
        id: repaired.contains(id) ? '$id-new-b$board' : '$id-b$board',
        roundId: id,
        boardNumber: board,
        status: status,
      ),
  ];

  List<Games> _page(List<Games> games, int limit, int offset) =>
      games.skip(offset).take(limit).toList();

  @override
  Future<int> countGamesByTourId(String tourId) async =>
      countFails
          ? throw Exception('no count')
          : [for (final round in rounds) ..._round(round.id)].length;

  @override
  Future<int> countEventRailGamesByRoundIds(List<String> roundIds) async =>
      [for (final id in roundIds) ..._round(id)].length;

  @override
  Future<List<Games>> getEventRailGamesByTourId(
    String tourId, {
    required int limit,
    int offset = 0,
  }) async {
    final answer = _page(
      [
        for (final id in ['round-4', 'round-3', 'round-2', 'round-1'])
          ..._round(id),
      ],
      limit,
      offset,
    );
    await tourGate?.future;
    return answer;
  }

  @override
  Future<List<Games>> getEventRailGamesByRoundIds(
    List<String> roundIds, {
    required int limit,
    int offset = 0,
  }) async {
    roundRequests++;
    if (limit > kEventRailGamesPageSize) readings.add(roundIds);
    final failed = fail;
    final answer = _page(
      [
        for (final id in [...roundIds]..sort()) ..._round(id),
      ],
      limit,
      offset,
    );
    if (limit > kEventRailGamesPageSize) await wholeRoundGate?.future;
    if (failed || wholeRoundsFail && limit > kEventRailGamesPageSize) {
      throw Exception('offline');
    }
    return [
      for (final game in answer)
        if (game.id != missed) game,
    ];
  }

  @override
  Future<Games> getEventRailGameById(String gameId) async =>
      _round('round-4').first;
}

void main() {
  test(
    'the rail tracks an expanded empty round and auto-loads + retains it once Round 2 publishes',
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
      final rail = container.read(provider.notifier);
      rail.setOpenRounds({'round-2'});
      await pumpEventQueue();
      final waiting = container.read(provider).requireValue;
      expect(waiting.loadingRoundIds, isEmpty);
      expect(waiting.watchedEmptyRoundIds, contains('round-2'));

      // Round 2 publishes its games (2 minutes before nominal startsAt).
      repo.round2Games = <Games>[
        _railGame(id: 'r2-b1', roundId: 'round-2', boardNumber: 1),
        _railGame(id: 'r2-b2', roundId: 'round-2', boardNumber: 2),
      ];

      expect(await rail.refreshLoadedMetadata(), isTrue);
      await pumpEventQueue();

      final updated = container.read(provider).requireValue;
      expect(
        updated.games.map((g) => g.id),
        containsAll(<String>['r1-b1', 'r2-b1', 'r2-b2']),
      );
      expect(updated.watchedEmptyRoundIds, isNot(contains('round-2')));
    },
  );

  /// The rail beside board 1 of round 4, in a Swiss of four played rounds.
  Future<
    ({
      _OpenRepo repo,
      EventRailGamesNotifier rail,
      ProviderContainer container,
      EventRailRoundLoad Function(String id) load,
      int Function(String id) games,
      String Function(String gameId) result,
      Duration Function() pace,
    })
  >
  open([void Function(_OpenRepo repo)? prepare]) async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final repo = _OpenRepo();
    prepare?.call(repo);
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
    await container.read(provider.future);
    repo.roundRequests = 0;
    EventRailGamesState state() => container.read(provider).requireValue;
    return (
      repo: repo,
      rail: container.read(provider.notifier),
      container: container,
      load: (id) => state().roundLoad([id]),
      games: (id) => state().games.where((g) => g.roundId == id).length,
      result: (id) => state().games.singleWhere((g) => g.id == id).status.name,
      pace: () => eventRailSafetyRefreshInterval(state(), now: DateTime.now()),
    );
  }

  test('an opened round keeps its games, whatever else is loading', () async {
    // Vasif, World Rapid 2026: rounds with 114 finished games said "No games
    // published yet", because a refresh wrote back the list from before the tap.
    const opened = {'round-1', 'round-2', 'round-3'};
    for (final more in [false, true]) {
      for (final tapAnswersFirst in [true, false]) {
        final reason = 'more: $more, tap answers first: $tapAnswersFirst';
        final board = await open();
        expect(board.load('round-1'), EventRailRoundLoad.unasked);
        board.repo.tourGate = Completer();
        final background =
            more ? board.rail.loadMore() : board.rail.refreshLoadedMetadata();
        await pumpEventQueue();
        if (!tapAnswersFirst) board.repo.wholeRoundGate = Completer();
        board.rail.setOpenRounds(opened);
        await pumpEventQueue();
        board.repo.tourGate!.complete();
        await background;
        if (!tapAnswersFirst) {
          expect(
            board.load('round-1'),
            EventRailRoundLoad.loading,
            reason: reason,
          );
          board.repo.wholeRoundGate!.complete();
        }
        await pumpEventQueue();
        for (final id in opened) {
          expect(board.load(id), EventRailRoundLoad.loaded, reason: reason);
          expect(board.games(id), 114, reason: reason);
        }
      }
    }
  });

  test('an open round is read once, and again only when it can grow', () async {
    final board = await open((repo) => repo.boards = {'round-1': 0});
    expect(board.games('round-4'), 64);
    // Told with every build, and left out while the tab is hidden.
    for (var build = 0; build < 5; build++) {
      board.rail.setOpenRounds({'round-3', 'round-4'});
    }
    await pumpEventQueue();
    expect(board.games('round-3'), 114);
    expect(board.games('round-4'), 114);
    expect(board.repo.roundRequests, lessThanOrEqualTo(3));

    // An error is no answer; only the server's own answer means "no games".
    board.repo.fail = true;
    board.rail.setOpenRounds({'round-3', 'round-1'});
    await pumpEventQueue();
    expect(board.load('round-1'), EventRailRoundLoad.failed);
    board.repo.roundRequests = 0;
    board.rail.setOpenRounds({'round-3', 'round-1'});
    await pumpEventQueue();
    expect(board.repo.roundRequests, 0);
    board.repo.fail = false;
    await board.rail.rereadRounds(['round-1']);
    expect(board.load('round-1'), EventRailRoundLoad.empty);

    // Its pairings come in three waves, the last ones while it is being read.
    // The finished round 3 is left alone.
    board.repo.status = '*';
    for (final boards in [50, 80]) {
      board.repo.boards = {'round-1': boards};
      await board.rail.refreshLoadedMetadata();
      await pumpEventQueue();
      if (boards == 50) {
        expect(board.games('round-1'), 50);
        board.repo.wholeRoundGate = Completer();
      }
    }
    board.repo.boards = {'round-1': 114};
    await board.rail.refreshLoadedMetadata();
    board.repo.wholeRoundGate!.complete();
    await pumpEventQueue();
    // Nothing is new for the next refresh, but the round is not yet whole.
    expect(board.games('round-1'), 80);
    await board.rail.refreshLoadedMetadata();
    await pumpEventQueue();
    expect(board.games('round-1'), 114);
    expect(
      board.repo.readings.where((ids) => ids.contains('round-3')).length,
      1,
    );
  });

  test('an open round follows its games without a new count', () async {
    const quiet = Duration(seconds: 30);
    Future<void> refresh(EventRailGamesNotifier rail, int times) async {
      for (var i = 0; i < times; i++) {
        await rail.refreshLoadedMetadata();
        await pumpEventQueue();
      }
    }

    // All 114 boards finish, the refresh itself sees 64 of them. The rail
    // must come to rest, also when the round was closed before its end.
    for (final closed in [false, true]) {
      final board = await open((repo) => repo.status = '*');
      board.rail.setOpenRounds({'round-4'});
      await pumpEventQueue();
      expect(board.pace(), lessThan(quiet));
      if (closed) board.rail.setOpenRounds({});
      board.repo.status = '1-0';
      await refresh(board.rail, 11);
      expect(board.result('round-4-b114'), 'whiteWins', reason: '$closed');
      expect(board.pace(), quiet, reason: 'closed: $closed');
      board.repo.readings.clear();
      await refresh(board.rail, 12);
      expect(board.repo.readings, isEmpty);
    }

    // Pairings taken back and made anew, as many as before.
    final swapped = await open((repo) => repo.status = '*');
    swapped.rail.setOpenRounds({'round-3'});
    await pumpEventQueue();
    swapped.repo.repaired = {'round-3'};
    await refresh(swapped.rail, 11);
    expect(swapped.games('round-3'), 114);
    expect(swapped.result('round-3-new-b1'), 'ongoing');

    // The count cannot be read.
    final uncounted = await open(
      (repo) =>
          repo
            ..countFails = true
            ..boards = {'round-1': 0},
    );
    uncounted.rail.setOpenRounds({'round-1'});
    await pumpEventQueue();
    expect(uncounted.load('round-1'), EventRailRoundLoad.empty);
    uncounted.repo.boards = {};
    await refresh(uncounted.rail, 11);
    expect(uncounted.games('round-1'), 114);

    // An empty round asks for the live pace only as long as it is open.
    final empty = await open();
    empty.rail.setOpenRounds({'round-5'});
    await pumpEventQueue();
    expect(empty.pace(), lessThan(quiet));
    empty.rail.setOpenRounds({});
    await pumpEventQueue();
    expect(empty.pace(), quiet);

    // Nor does a tiebreak that nobody needed, under the heading of round 4.
    final tiebreak = await open((repo) {
      final last = repo.rounds.removeLast();
      repo.rounds.add(
        EventRailRoundMetadata(
          id: last.id,
          name: 'round-4',
          startsAt: last.startsAt,
          createdAt: last.createdAt,
        ),
      );
    });
    tiebreak.rail.setOpenRounds({'round-4', 'round-5'});
    await pumpEventQueue();
    expect(tiebreak.games('round-4'), 114);
    expect(tiebreak.pace(), quiet);
  });

  test('reading open rounds spares the server', () async {
    // New pairings: every reader asks at once, but not again all together.
    final turns = <int>{};
    for (var reader = 0; reader < 40; reader++) {
      final board = await open(
        (repo) =>
            repo
              ..status = '*'
              ..boards = {'round-3': 50},
      );
      board.rail.setOpenRounds({'round-3'});
      await pumpEventQueue();
      board.repo.boards = {};
      await board.rail.refreshLoadedMetadata();
      await pumpEventQueue();
      expect(board.games('round-3'), 114);
      final readings = board.repo.readings.length;
      var refreshes = 0;
      while (board.repo.readings.length == readings && refreshes < 20) {
        await board.rail.refreshLoadedMetadata();
        await pumpEventQueue();
        refreshes++;
      }
      turns.add(refreshes);
    }
    expect(turns.length, greaterThanOrEqualTo(4));
    expect(turns.every((turn) => turn >= 6 && turn <= 11), isTrue);

    // Only the reading of rounds fails: a pause, but none for the reader.
    final board = await open((repo) => repo.status = '*');
    board.repo.wholeRoundsFail = true;
    board.rail.setOpenRounds({'round-4', 'round-3'});
    await pumpEventQueue();
    for (var i = 0; i < 5; i++) {
      await board.rail.refreshLoadedMetadata();
      board.rail.setOpenRounds({'round-4', 'round-3'});
      await pumpEventQueue();
    }
    expect(board.repo.readings.length, 1);
    expect(board.load('round-3'), EventRailRoundLoad.failed);
    board.repo.wholeRoundsFail = false;
    await board.rail.rereadRounds(['round-3']);
    expect(board.games('round-3'), 114);
  });

  test('only a whole answer says that a game is gone', () async {
    // Three rounds of 114 boards need two pages. A game that moves up between
    // them is in neither, and stays.
    final paged = await open((repo) => repo.status = '*');
    const three = {'round-1', 'round-2', 'round-3'};
    paged.rail.setOpenRounds(three);
    await pumpEventQueue();
    paged.repo.missed = 'round-3-b100';
    for (var i = 0; i < 11; i++) {
      await paged.rail.refreshLoadedMetadata();
      await pumpEventQueue();
    }
    expect(paged.repo.readings.length, greaterThan(2));
    expect(paged.games('round-3'), 114);

    // The pages of a small event bring everything, and say so for a round
    // that is open too.
    final small = await open(
      (repo) =>
          repo
            ..status = '*'
            ..boards = {
              'round-4': 20,
              'round-3': 20,
              'round-2': 0,
              'round-1': 0,
            },
    );
    small.rail.setOpenRounds({'round-4', 'round-3'});
    await pumpEventQueue();
    small.repo.boards = {...small.repo.boards, 'round-3': 19};
    await small.rail.refreshLoadedMetadata();
    await pumpEventQueue();
    expect(small.games('round-3'), 19);
  });

  test('an older answer never replaces a newer one', () async {
    for (final readingIsOlder in [true, false]) {
      final board = await open((repo) => repo.status = '1/2-1/2');
      expect(board.result('round-4-b1'), 'draw');
      // One of them is asked, then the arbiter corrects the result.
      final gate = Completer<void>();
      Future<void>? refresh;
      if (readingIsOlder) {
        board.repo.wholeRoundGate = gate;
        board.rail.setOpenRounds({'round-4'});
      } else {
        board.repo.tourGate = gate;
        refresh = board.rail.refreshLoadedMetadata();
      }
      await pumpEventQueue();
      board.repo.status = '1-0';
      if (readingIsOlder) {
        await board.rail.refreshLoadedMetadata();
      } else {
        board.rail.setOpenRounds({'round-4'});
        await pumpEventQueue();
      }
      expect(board.result('round-4-b1'), 'whiteWins');
      gate.complete();
      await refresh;
      await pumpEventQueue();
      expect(board.result('round-4-b1'), 'whiteWins');
      expect(board.games('round-4'), 114);
    }
  });
}
