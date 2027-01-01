import 'dart:async';

import 'package:chessever/repository/local_storage/tournament/games/games_local_storage.dart';
import 'package:chessever/repository/supabase/game/game_repository.dart';
import 'package:chessever/repository/supabase/game/games.dart';
import 'package:chessever/repository/supabase/round/round.dart';
import 'package:chessever/repository/supabase/round/round_repository.dart';
import 'package:chessever/screens/tour_detail/games_tour/providers/live_rounds_id_provider.dart';
import 'package:chessever/repository/supabase/game/game_stream_repository.dart';
import 'package:chessever/screens/chessboard/provider/live_feed_catch_up.dart';
import 'package:chessever/screens/tour_detail/games_tour/providers/games_tour_provider.dart';
import 'package:chessever/screens/tour_detail/games_tour/providers/live_tour_id_provider.dart';
import 'package:chessever/screens/tour_detail/games_tour/providers/on_screen_tours.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

Games _game(String id) {
  return _gameInRound(id, 'round');
}

Games _gameInRound(String id, String roundId) {
  return Games(
    id: id,
    roundId: roundId,
    roundSlug: roundId,
    tourId: 'tour',
    tourSlug: 'tour',
  );
}

Games _serverGame(String id, String roundId, {String status = '*'}) =>
    _gameInRound(id, roundId).copyWith(status: status, fen: 'fen of $id');

Player _player(String name) => Player(
  name: name,
  title: '',
  rating: 0,
  fideId: 0,
  fed: '',
  clock: 0,
  team: '',
);

class _StartedGames extends LiveFeedCatchUp {
  _StartedGames() : super(GameStreamRepository.new);

  final started = <String>{};

  @override
  void expectStart(String gameId) => started.add(gameId);
}

class _GamesServer {
  _GamesServer() {
    put(_serverGame('a1', 'r1', status: '1-0'));
    put(_serverGame('a2', 'r1', status: '1-0'));
    put(_serverGame('b1', 'r2'));
    put(_serverGame('b2', 'r2'));
    put(_serverGame('s1', 'spring')); // Paired months ahead.
  }

  final Map<String, Games> games = {};
  final List<Set<String>?> asked = [];
  final List<List<Games>> saved = [];
  int loads = 0;
  bool wholeFails = false;

  List<Games> cached = const [];

  /// How the whole catalog and the refresh answer, the server's games if null.
  Future<List<Games>> Function()? load;
  Duration refreshTakes = Duration.zero;

  void put(Games game) => games[game.id] = game;
}

/// Answers from [server]: light rows for the refresh, whole ones else.
class _ServerGamesLocalStorage extends GamesLocalStorage {
  _ServerGamesLocalStorage(super.ref, this.server);

  final _GamesServer server;

  @override
  Future<List<Games>> getCachedGames(String tourId) async => server.cached;

  @override
  Future<List<Games>> fetchAndSaveGames(
    String tourId, {
    bool forceRefresh = false,
    String? priorityRoundId,
    void Function(List<Games>)? onPriorityRound,
    Future<void> Function()? afterPriorityRound,
  }) async {
    server.loads++;
    if (server.load case final load?) return load();
    return server.games.values.toList();
  }

  @override
  Future<List<Games>> fetchGameUpdates(
    String tourId, {
    Iterable<String>? roundIds,
  }) async {
    server.asked.add(roundIds?.toSet());
    if (roundIds == null && server.wholeFails) {
      throw StateError('statement timeout');
    }
    final answer = [
      for (final game in server.games.values)
        if (roundIds == null || roundIds.contains(game.roundId))
          _gameInRound(
            game.id,
            game.roundId,
          ).copyWith(status: game.status, lastMoveTime: game.lastMoveTime),
    ];
    if (server.refreshTakes > Duration.zero) {
      await Future<void>.delayed(server.refreshTakes);
    }
    return answer;
  }

  @override
  Future<List<Games>> addNewGames(
    String tourId,
    List<Games> loaded,
    List<String> newIds,
  ) async => [...loaded, for (final id in newIds) server.games[id]!];

  @override
  void saveRefreshedGames(String tourId, List<Games> games) =>
      server.saved.add(games);
}

({
  ProviderContainer container,
  ProviderSubscription<AsyncValue<List<Games>>> games,
  GamesTourNotifier notifier,
  DateTime start,
})
_openEvent(
  FakeAsync async,
  _GamesServer server, {
  List<String>? live,
  void Function()? onLiveChannel,
  LiveFeedCatchUp? catchUp,
}) {
  final start = DateTime.utc(2026, 12, 28, 11);
  final container = ProviderContainer(
    overrides: [
      roundRepositoryProvider.overrideWithValue(_FourRoundRepository()),
      liveRoundsIdProvider.overrideWith((ref) {
        onLiveChannel?.call();
        return Stream.value(live ?? ['r2']);
      }),
      liveTourIdProvider.overrideWith((ref) => Stream.value(['tour'])),
      if (catchUp != null) liveFeedCatchUpProvider.overrideWithValue(catchUp),
      onScreenTourRegistryProvider.overrideWithValue(null),
      tournamentGamesClockProvider.overrideWithValue(
        () => start.add(async.elapsed),
      ),
      gamesLocalStorage.overrideWith(
        (ref) => _ServerGamesLocalStorage(ref, server),
      ),
    ],
  );
  if (onLiveChannel == null) {
    container.listen(liveRoundsIdProvider, (_, __) {});
  }
  return (
    container: container,
    games: container.listen(gamesTourProvider('tour'), (_, __) {}),
    notifier: container.read(gamesTourProvider('tour').notifier),
    start: start,
  );
}

Round _round(String id, DateTime startsAt) => Round(
  id: id,
  slug: id,
  tourId: 'tour',
  tourSlug: 'tour',
  name: 'Round $id',
  createdAt: DateTime.utc(2026, 12, 28),
  startsAt: startsAt,
  url: '',
);

final _rounds = [
  for (var i = 1; i <= 3; i++) _round('r$i', DateTime.utc(2026, 12, 28, 9 + i)),
  _round('spring', DateTime.utc(2027, 3, 1)),
];

class _FourRoundRepository extends RoundRepository {
  @override
  Future<List<Round>> getRoundsByTourId(String tourId) async => _rounds;

  @override
  Future<Round?> getLatestRoundByLastMove(String tourId) async => null;
}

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

  test('a loaded event reads its finished rounds once a minute only', () {
    fakeAsync((async) {
      final server = _GamesServer();
      final (:container, :games, :notifier, :start) = _openEvent(async, server);
      Games? shown(String id) =>
          games.read().requireValue.where((game) => game.id == id).firstOrNull;
      void wait(int seconds) => async.elapse(Duration(seconds: seconds));
      // Longest wait for the next look at every round, and its first tick.
      void aMinute() => wait(60);

      wait(1);
      expect(games.read().requireValue, hasLength(5));
      expect(server.loads, 1);

      // Round 1 is over, 2 is played, 3 has no pairings yet, the last one is
      // paired but months away.
      wait(7);
      expect(server.asked, isNotEmpty);
      expect(server.asked.every((rounds) => rounds != null), isTrue);
      expect(server.asked.last, {'r2', 'r3'});

      // A result of the round being played, and the next round's pairings.
      server.put(_serverGame('b1', 'r2', status: '1-0'));
      server.put(_serverGame('c1', 'r3'));
      wait(5);
      expect(shown('b1')!.status, '1-0');
      expect(shown('b1')!.fen, 'fen of b1', reason: 'Its loaded row stays.');
      expect(shown('c1')!.fen, 'fen of c1', reason: 'A new game is whole.');

      // The round ends; a board published late still shows at once.
      server.put(_serverGame('b2', 'r2', status: '0-1'));
      wait(5);
      server.put(_serverGame('b3', 'r2'));
      wait(5);
      expect(shown('b3'), isNotNull);

      // A finished round: a corrected result, a game more, a game less.
      server.put(_serverGame('a1', 'r1', status: '1/2-1/2'));
      server.put(_serverGame('a3', 'r1', status: '1-0'));
      server.games.remove('a2');
      aMinute();
      expect(shown('a1')!.status, '1/2-1/2');
      expect(shown('a3'), isNotNull);
      expect(shown('a2'), isNull);
      expect(server.saved, isNotEmpty);

      // It is opened again: from then on it is followed like the others.
      server.put(_serverGame('a1', 'r1', status: '*'));
      aMinute();
      server.put(_serverGame('a1', 'r1', status: '0-1'));
      wait(5);
      expect(shown('a1')!.status, '0-1');

      // A round created meanwhile.
      notifier.noteRounds([
        ..._rounds,
        _round('r4', start.add(const Duration(hours: 1))),
      ]);
      server.put(_serverGame('d1', 'r4'));
      wait(5);
      expect(shown('d1'), isNotNull);

      // A game that moves to a finished round is not lost.
      wait(11 * 60);
      server.put(_serverGame('b3', 'r1', status: '1-0'));
      aMinute();
      expect(shown('b3')!.roundId, 'r1');

      // The whole read is cut off: the list stays, the round goes on, and the
      // next tries wait longer each time.
      server
        ..wholeFails = true
        ..asked.clear();
      server.put(_serverGame('d1', 'r4', status: '1-0'));
      wait(8 * 60);
      expect(shown('d1')!.status, '1-0');
      expect(games.read().requireValue.length, server.games.length);
      final whole = server.asked.where((rounds) => rounds == null).length;
      expect(whole, inInclusiveRange(2, 6));

      games.close();
      container.dispose();
    });
  });

  // Vienna Advent Open 2026: 89 games came twice under two ids, so both
  // players had two results in one round and an extra point.
  test('a finished game sent twice shows once, also after a refresh', () {
    Games played(String id, {int board = 1, String fen = 'end'}) =>
        _serverGame(id, 'r1', status: '1-0').copyWith(
          fen: fen,
          lastMove: 'e6e8',
          boardNr: board,
          players: [
            for (final name in ['Stanec', 'Baker']) _player(name),
          ],
        );
    fakeAsync((async) {
      final server =
          _GamesServer()
            ..games.clear()
            ..put(played('copy', board: 4))
            ..put(played('game'))
            // The same two again in this round, with other moves or none.
            ..put(played('replay', board: 2, fen: 'another end'))
            ..put(played('forfeit-1', fen: 'start').copyWith(lastMove: ''))
            ..put(played('forfeit-2', fen: 'start').copyWith(lastMove: ''));
      final event = _openEvent(async, server);
      List<String> shown() => [
        for (final game in event.games.read().requireValue) game.id,
      ];
      const once = ['game', 'replay', 'forfeit-1', 'forfeit-2'];
      async.elapse(const Duration(seconds: 1));
      expect(shown(), once);

      server.put(_serverGame('late', 'r2'));
      async.elapse(const Duration(minutes: 2));
      expect(shown(), [...once, 'late']);
      expect(server.loads, 1);

      event.games.close();
      event.container.dispose();
    });
  });

  test('a refresh that never answers does not stop the later ones', () {
    fakeAsync((async) {
      final server = _GamesServer();
      final event = _openEvent(async, server);
      async.elapse(const Duration(seconds: 1));
      // The tab slept for three rounds: too many new games to read by id.
      for (var i = 0; i < 301; i++) {
        server.put(_serverGame('c$i', 'r3'));
      }
      server.load = () => Completer<List<Games>>().future;
      async.elapse(const Duration(seconds: 30));
      expect(server.loads, greaterThan(1));
      server.load = null;
      async.elapse(const Duration(seconds: 60));
      expect(event.games.read().requireValue, hasLength(306));
      event.container.dispose();
    });
  });

  test('a load that is cut off waits longer although refreshes succeed', () {
    fakeAsync((async) {
      final server = _GamesServer();
      server
        ..cached = server.games.values.toList()
        ..load = () => Future.error(StateError('statement timeout'));
      final event = _openEvent(async, server);
      async.elapse(const Duration(milliseconds: 100));
      event.notifier.setDesktopPollingConsumer(consumerId: 'tab', active: true);
      async.elapse(const Duration(minutes: 4));
      expect(server.asked.length, greaterThan(30), reason: 'Results go on.');
      expect(server.loads, inInclusiveRange(4, 8));
      // Rounds that are not loaded yet are the load's business.
      expect(server.asked.last, {'r2'});
      event.container.dispose();
    });
  });

  test('a refresh never replaces a catalog that was loaded meanwhile', () {
    fakeAsync((async) {
      final server = _GamesServer();
      // Kept from an earlier visit, when this round was still being played.
      server
        ..cached = [_serverGame('b1', 'r2'), _serverGame('s1', 'spring')]
        ..refreshTakes = const Duration(seconds: 3)
        ..load =
            () => Future.delayed(
              const Duration(seconds: 4),
              () => server.games.values.toList(),
            );
      server.put(_serverGame('s1', 'spring', status: '1-0'));
      server.put(_serverGame('b1', 'r2', status: '1-0'));
      final event = _openEvent(async, server);
      async.elapse(const Duration(milliseconds: 100));
      event.notifier.setDesktopPollingConsumer(consumerId: 'tab', active: true);
      async.elapse(const Duration(seconds: 6));
      expect(server.asked, isNotEmpty);
      final shown = {
        for (final game in event.games.read().requireValue)
          game.id: game.status,
      };
      expect(shown, {
        for (final game in server.games.values) game.id: game.status,
      });
      event.container.dispose();
    });
  });

  // Under a dead feed every card stood at the start position: pairings are not
  // asked for, and nobody said that the round had begun.
  test('the refresh of a round in play tells the cards which games began', () {
    fakeAsync((async) {
      final server = _GamesServer();
      final catchUp = _StartedGames();
      final event = _openEvent(async, server, catchUp: catchUp);
      async.elapse(const Duration(seconds: 8));
      expect(catchUp.started, isEmpty);
      server.put(
        _serverGame('b2', 'r2').copyWith(lastMoveTime: DateTime.utc(2026)),
      );
      async.elapse(const Duration(seconds: 7));
      expect(catchUp.started, {'b2'});
      event.container.dispose();
    });
  });

  test('a refresh opens no live channel of its own', () {
    fakeAsync((async) {
      final server = _GamesServer();
      var opened = 0;
      final event = _openEvent(async, server, onLiveChannel: () => opened++);
      async.elapse(const Duration(seconds: 1));
      final byLoad = opened;
      async.elapse(const Duration(seconds: 30));
      expect(server.asked.length, greaterThan(4));
      expect(opened, byLoad);
      event.container.dispose();
    });
  });

  test('a round the server calls live is followed whatever its start', () {
    fakeAsync((async) {
      final server = _GamesServer();
      final event = _openEvent(async, server, live: ['spring', 'elsewhere']);
      async.elapse(const Duration(seconds: 8));
      expect(server.asked.last, {'r2', 'r3', 'spring'});
      event.container.dispose();
    });
  });

  group('initial tournament game loading', () {
    testWidgets('publishes the current round before the full catalog', (
      tester,
    ) async {
      final completeCatalog = Completer<List<Games>>();
      final current = _gameInRound('current-board', 'current');
      final historical = _gameInRound('historical-board', 'historical');
      final container = ProviderContainer(
        overrides: [
          shouldStreamProvider.overrideWith((ref) => false),
          roundRepositoryProvider.overrideWithValue(_CurrentRoundRepository()),
          liveRoundsIdProvider.overrideWith(
            (ref) => Stream.value(const <String>['current']),
          ),
          gamesLocalStorage.overrideWith(
            (ref) => _PreviewGamesLocalStorage(
              ref,
              preview: [current],
              complete: completeCatalog.future,
            ),
          ),
        ],
      );
      final subscription = container.listen(
        gamesTourProvider('tour'),
        (_, __) {},
      );
      addTearDown(() {
        subscription.close();
        container.dispose();
      });

      await tester.pump(Duration.zero);
      expect(container.read(gamesTourProvider('tour')).valueOrNull, [current]);
      expect(
        container.read(completeGamesTourProvider('tour')).isLoading,
        isTrue,
      );

      completeCatalog.complete([current, historical]);
      await tester.pump();
      expect(container.read(gamesTourProvider('tour')).valueOrNull, [
        current,
        historical,
      ]);
      expect(
        container.read(completeGamesTourProvider('tour')).hasValue,
        isTrue,
      );
      await tester.pump(Duration.zero); // Drain Riverpod's auto-disposal.
    });

    test(
      'mounted notifier replaces an arbitrary partial cache with fresh games',
      () async {
        final cachedGames = <Games>[
          _game('cached-board-a'),
          _game('cached-board-b'),
        ];
        final refreshedGames = <Games>[
          _game('current-board-a'),
          _game('current-board-b'),
          _game('current-board-c'),
        ];
        final freshGames = Completer<List<Games>>();
        final cachedPublished = Completer<void>();
        final freshPublished = Completer<void>();
        late _StaleCacheGamesLocalStorage storage;
        final container = ProviderContainer(
          overrides: [
            shouldStreamProvider.overrideWith((ref) => false),
            roundRepositoryProvider.overrideWithValue(_EmptyRoundRepository()),
            liveRoundsIdProvider.overrideWith(
              (ref) => Stream.value(const <String>[]),
            ),
            gamesLocalStorage.overrideWith((ref) {
              storage = _StaleCacheGamesLocalStorage(
                ref,
                cachedGames: cachedGames,
                freshGames: freshGames,
              );
              return storage;
            }),
          ],
        );
        final subscription = container.listen(gamesTourProvider('tour'), (
          _,
          next,
        ) {
          final games = next.valueOrNull;
          if (identical(games, cachedGames) && !cachedPublished.isCompleted) {
            cachedPublished.complete();
          }
          if (identical(games, refreshedGames) && !freshPublished.isCompleted) {
            freshPublished.complete();
          }
        }, fireImmediately: true);
        addTearDown(() {
          subscription.close();
          container.dispose();
        });

        await cachedPublished.future.timeout(const Duration(seconds: 2));
        // Cached boards can be visible before the initial round list returns.
        await storage.fetchStarted.future.timeout(const Duration(seconds: 2));
        expect(storage.freshFetches, 1);
        freshGames.complete(refreshedGames);
        await freshPublished.future.timeout(const Duration(seconds: 2));

        expect(
          container.read(gamesTourProvider('tour')).valueOrNull,
          same(refreshedGames),
        );
      },
    );

    test('publishes cached games without waiting for the network', () async {
      var freshFetches = 0;

      final games = await loadInitialTournamentGames(
        readCachedGames: () async => [_game('cached')],
        fetchFreshGames: () async {
          freshFetches++;
          return [_game('fresh')];
        },
      );

      expect(games.single.id, 'cached');
      expect(freshFetches, 0);
    });

    test('fetches fresh games when no cache exists', () async {
      final games = await loadInitialTournamentGames(
        readCachedGames: () async => const [],
        fetchFreshGames: () async => [_game('fresh')],
      );

      expect(games.single.id, 'fresh');
    });

    test('forced refresh bypasses cached games', () async {
      var cacheReads = 0;

      final games = await loadInitialTournamentGames(
        readCachedGames: () async {
          cacheReads++;
          return [_game('cached')];
        },
        fetchFreshGames: () async => [_game('fresh')],
        useCache: false,
      );

      expect(games.single.id, 'fresh');
      expect(cacheReads, 0);
    });

    test(
      'refreshes a cache that ends exactly on a response-page boundary',
      () async {
        var freshFetches = 0;
        final cached = List<Games>.generate(
          3,
          (index) => _game('cached-$index'),
        );

        final games = await loadInitialTournamentGames(
          readCachedGames: () async => cached,
          fetchFreshGames: () async {
            freshFetches += 1;
            return List<Games>.generate(4, (index) => _game('fresh-$index'));
          },
          suspectPageSize: 3,
        );

        expect(games, hasLength(4));
        expect(games.last.id, 'fresh-3');
        expect(freshFetches, 1);
      },
    );

    test(
      'keeps a page-boundary cache when its healing refresh fails',
      () async {
        final cached = List<Games>.generate(
          3,
          (index) => _game('cached-$index'),
        );

        final games = await loadInitialTournamentGames(
          readCachedGames: () async => cached,
          fetchFreshGames: () async => throw StateError('offline'),
          suspectPageSize: 3,
        );

        expect(games, same(cached));
      },
    );

    test('real cache wrapper preserves repository fetch failures', () async {
      final container = ProviderContainer(
        overrides: [
          gameRepositoryProvider.overrideWithValue(_ThrowingGameRepository()),
        ],
      );
      addTearDown(container.dispose);

      await expectLater(
        container
            .read(gamesLocalStorage)
            .fetchAndSaveGames('failing-tour', forceRefresh: true),
        throwsA(isA<StateError>()),
      );
    });

    test('stops waiting when the tournament feed does not respond', () async {
      final pending = Completer<List<Games>>();

      await expectLater(
        loadInitialTournamentGames(
          readCachedGames: () async => const [],
          fetchFreshGames: () => pending.future,
          timeout: const Duration(milliseconds: 1),
        ),
        throwsA(isA<TimeoutException>()),
      );
    });
  });
}

class _ThrowingGameRepository extends GameRepository {
  @override
  Future<List<Games>> getGamesByTourId(
    String tourId, {
    int? limit,
    int offset = 0,
  }) async {
    throw StateError('offline');
  }
}

class _EmptyRoundRepository extends RoundRepository {
  @override
  Future<List<Round>> getRoundsByTourId(String tourId) async => const [];

  @override
  Future<Round?> getLatestRoundByLastMove(String tourId) async => null;
}

class _CurrentRoundRepository extends RoundRepository {
  @override
  Future<List<Round>> getRoundsByTourId(String tourId) async => [
    Round(
      id: 'current',
      slug: 'current',
      tourId: tourId,
      tourSlug: tourId,
      name: 'Current',
      createdAt: DateTime.utc(2026, 9, 20),
      startsAt: DateTime.utc(2026, 9, 20),
      url: '',
    ),
  ];

  @override
  Future<Round?> getLatestRoundByLastMove(String tourId) async => null;
}

class _PreviewGamesLocalStorage extends GamesLocalStorage {
  _PreviewGamesLocalStorage(
    super.ref, {
    required this.preview,
    required this.complete,
  });

  final List<Games> preview;
  final Future<List<Games>> complete;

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
    expectSync(priorityRoundId, 'current');
    onPriorityRound?.call(preview);
    await afterPriorityRound?.call();
    return complete;
  }
}

class _StaleCacheGamesLocalStorage extends GamesLocalStorage {
  _StaleCacheGamesLocalStorage(
    super.ref, {
    required this.cachedGames,
    required this.freshGames,
  });

  final List<Games> cachedGames;
  final Completer<List<Games>> freshGames;
  final fetchStarted = Completer<void>();
  int freshFetches = 0;

  @override
  Future<List<Games>> getCachedGames(String tourId) async => cachedGames;

  @override
  Future<List<Games>> fetchAndSaveGames(
    String tourId, {
    bool forceRefresh = false,
    String? priorityRoundId,
    void Function(List<Games>)? onPriorityRound,
    Future<void> Function()? afterPriorityRound,
  }) {
    freshFetches += 1;
    if (!fetchStarted.isCompleted) fetchStarted.complete();
    return freshGames.future;
  }
}
