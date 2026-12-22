import 'dart:async';
import 'dart:convert';

import 'package:chessever/repository/local_storage/tournament/games/games_local_storage.dart';
import 'package:chessever/repository/sqlite/app_database.dart';
import 'package:chessever/repository/supabase/game/game_repository.dart';
import 'package:chessever/repository/supabase/game/games.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

Games _game(String id, {String? fen, String? status, int clock = 600}) {
  return Games(
    id: id,
    roundId: 'round',
    roundSlug: 'round',
    tourId: 'tour',
    tourSlug: 'tour',
    fen: fen,
    status: status,
    players: [
      Player(
        name: 'White',
        title: 'GM',
        rating: 2700,
        fideId: 1,
        fed: 'NOR',
        clock: clock,
        team: '',
      ),
      Player(
        name: 'Black',
        title: 'GM',
        rating: 2690,
        fideId: 2,
        fed: 'USA',
        clock: clock,
        team: '',
      ),
    ],
  );
}

class _TourGameRepository implements GameRepository {
  List<Games> games = const <Games>[];

  @override
  Future<List<Games>> getGamesByTourId(
    String tourId, {
    int? limit,
    int offset = 0,
  }) async => List<Games>.of(games);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _CacheDatabase implements AppDatabase {
  final writes = <String>[];
  Completer<void> _nextWrite = Completer<void>();

  Future<void> get nextWrite => _nextWrite.future;

  @override
  Future<void> setCache({
    required String key,
    required String value,
    String? userId,
  }) async {
    writes.add(value);
    final done = _nextWrite;
    _nextWrite = Completer<void>();
    done.complete();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('sameGamesCacheSnapshot', () {
    test('equal content in separate objects is the same entry', () {
      expect(
        sameGamesCacheSnapshot(
          [_game('a', fen: 'f1', status: '*')],
          [_game('a', fen: 'f1', status: '*')],
        ),
        isTrue,
      );
    });

    test('any cached field change, order or length is a new entry', () {
      final base = [_game('a', fen: 'f1', status: '*'), _game('b')];
      expect(
        sameGamesCacheSnapshot(base, [
          _game('a', fen: 'f2', status: '*'),
          _game('b'),
        ]),
        isFalse,
      );
      expect(
        sameGamesCacheSnapshot(base, [
          _game('a', fen: 'f1', status: '1-0'),
          _game('b'),
        ]),
        isFalse,
      );
      expect(
        sameGamesCacheSnapshot(base, [
          _game('a', fen: 'f1', status: '*', clock: 599),
          _game('b'),
        ]),
        isFalse,
      );
      expect(
        sameGamesCacheSnapshot(base, [
          _game('b'),
          _game('a', fen: 'f1', status: '*'),
        ]),
        isFalse,
      );
      expect(sameGamesCacheSnapshot(base, base.take(1).toList()), isFalse);
    });
  });

  test('the browser entry written in slices is the same entry', () async {
    final games = [_game('a', fen: 'f1', status: '*'), _game('b "é"')];
    expect(
      await encodeGamesInSlices(
        games,
        cancelled: () => false,
        slice: Duration.zero,
      ),
      json.encode([for (final game in games) json.encode(game.toJson())]),
    );
    expect(
      await encodeGamesInSlices(const [], cancelled: () => false),
      json.encode(const <String>[]),
    );
    // A newer list took over between two slices.
    expect(
      await encodeGamesInSlices(
        games,
        cancelled: () => true,
        slice: Duration.zero,
      ),
      isNull,
    );
  });

  test('an unchanged refetch does not rewrite the cache', () async {
    GamesLocalStorage.resetCacheWriteMemoForTesting();
    final repository = _TourGameRepository();
    final database = _CacheDatabase();
    final container = ProviderContainer(
      overrides: [
        gameRepositoryProvider.overrideWithValue(repository),
        appDatabaseProvider.overrideWithValue(database),
      ],
    );
    addTearDown(container.dispose);
    final storage = container.read(gamesLocalStorage);

    repository.games = [_game('a', fen: 'f1', status: '*'), _game('b')];
    var written = database.nextWrite;
    await storage.fetchAndSaveGames('tour', forceRefresh: true);
    await written.timeout(const Duration(seconds: 10));
    expect(database.writes, hasLength(1));

    // The same tournament again, as fresh objects: nothing to write.
    repository.games = [_game('a', fen: 'f1', status: '*'), _game('b')];
    await storage.fetchAndSaveGames('tour', forceRefresh: true);
    await storage.fetchAndSaveGames('tour', forceRefresh: true);
    await pumpEventQueue();
    expect(database.writes, hasLength(1));

    // A move is a change: it is written.
    repository.games = [_game('a', fen: 'f2', status: '*'), _game('b')];
    written = database.nextWrite;
    await storage.fetchAndSaveGames('tour', forceRefresh: true);
    await written.timeout(const Duration(seconds: 10));
    expect(database.writes, hasLength(2));
    expect(database.writes.last, isNot(database.writes.first));
  });
}
