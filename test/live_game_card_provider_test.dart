import 'dart:async';
import 'dart:math';

import 'package:chessever/repository/supabase/game/game_stream_repository.dart';
import 'package:chessever/screens/chessboard/provider/game_pgn_stream_provider.dart';
import 'package:chessever/screens/chessboard/provider/live_feed_catch_up.dart';
import 'package:chessever/screens/chessboard/provider/live_round_rows.dart';
import 'package:chessever/screens/chessboard/provider/live_row_check.dart';
import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever/screens/tour_detail/games_tour/widgets/game_card_wrapper/live_game_card_provider.dart';
import 'package:clock/clock.dart';
import 'package:dartchess/dartchess.dart' show Chess, Position;
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/widgets.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// The server for [LiveRowCheck]: row [now] of every game, after a second.
class _RowServer extends GameStreamRepository {
  int now = 100;
  bool down = false;
  final asked = <({DateTime at, List<String> ids})>[];
  int _open = 0;
  bool overlapped = false;

  @override
  Future<Map<String, LiveGameUpdate>> fetchCurrentLiveGameUpdates(
    List<String> gameIds,
  ) async {
    asked.add((at: clock.now(), ids: gameIds));
    overlapped |= ++_open > 1;
    await Future<void>.delayed(const Duration(seconds: 1));
    _open--;
    if (down) throw Exception('statement timeout');
    return {for (final id in gameIds) id: _row(id, now)};
  }
}

LiveGameUpdate _row(String id, int move) =>
    LiveGameUpdate(gameId: id, lastMove: 'move $move', isFullRow: true);

class _FakeGameStreamRepository extends GameStreamRepository {
  _FakeGameStreamRepository(
    this.stream, {
    this.confirmedUpdate,
    this.fetchCurrentOverride,
  });

  final Stream<Map<String, dynamic>?> stream;
  LiveGameUpdate? confirmedUpdate;
  final Future<LiveGameUpdate?> Function(String gameId)? fetchCurrentOverride;
  int subscribeToGameUpdatesCount = 0;
  int subscribeToBatchUpdatesCount = 0;
  int subscribeToRoundUpdatesCount = 0;
  int subscribeToTourUpdatesCount = 0;
  int fetchCurrentLiveGameUpdateCount = 0;

  @override
  Future<LiveGameUpdate?> fetchCurrentLiveGameUpdate(String gameId) async {
    fetchCurrentLiveGameUpdateCount++;
    final override = fetchCurrentOverride;
    if (override != null) return override(gameId);
    return confirmedUpdate;
  }

  // `subscribeToLiveGameUpdate` is the repository's stream primitive;
  // `subscribeToGameUpdates` is derived from it. Override the primitive so the
  // fake controller stream flows through both paths, mirroring production.
  @override
  Stream<LiveGameUpdate?> subscribeToLiveGameUpdate(String gameId) {
    subscribeToGameUpdatesCount++;
    return stream.map(
      (row) => row == null ? null : LiveGameUpdate.fromLegacyMap(gameId, row),
    );
  }

  @override
  Stream<Map<String, LiveGameUpdate>> subscribeToLiveGameUpdatesBatch(
    List<String> gameIds,
  ) {
    subscribeToBatchUpdatesCount++;
    return _liveGameUpdatesForIds(gameIds);
  }

  @override
  Stream<Map<String, LiveGameUpdate>> subscribeToLiveGameUpdatesForRound(
    String roundId,
  ) {
    subscribeToRoundUpdatesCount++;
    return _liveGameUpdatesForIds(const ['game-1']);
  }

  @override
  Stream<Map<String, LiveGameUpdate>> subscribeToLiveGameUpdatesForTour(
    String tourId,
  ) {
    subscribeToTourUpdatesCount++;
    return _liveGameUpdatesForIds(const ['game-1']);
  }

  Stream<Map<String, LiveGameUpdate>> _liveGameUpdatesForIds(
    List<String> gameIds,
  ) {
    return stream.map((row) {
      if (row == null) return const <String, LiveGameUpdate>{};
      return {
        for (final gameId in gameIds)
          gameId: LiveGameUpdate.fromLegacyMap(gameId, row),
      };
    });
  }
}

PlayerCard _player(String name) {
  return PlayerCard(
    name: name,
    federation: 'USA',
    title: 'GM',
    rating: 2700,
    countryCode: 'USA',
    team: null,
  );
}

GamesTourModel _game({
  required String id,
  required GameStatus status,
  GameSource source = GameSource.supabase,
  String? fen,
  String? pgn,
  String? lastMove,
  DateTime? lastMoveTime,
  int? whiteClockSeconds,
  int? blackClockSeconds,
}) {
  return GamesTourModel(
    gameId: id,
    source: source,
    whitePlayer: _player('White'),
    blackPlayer: _player('Black'),
    whiteTimeDisplay: '--:--',
    blackTimeDisplay: '--:--',
    whiteClockCentiseconds: 0,
    blackClockCentiseconds: 0,
    gameStatus: status,
    roundId: 'round-1',
    tourId: 'tour-1',
    fen: fen,
    pgn: pgn,
    lastMove: lastMove,
    lastMoveTime: lastMoveTime,
    whiteClockSeconds: whiteClockSeconds,
    blackClockSeconds: blackClockSeconds,
  );
}

LiveGamesBatchKey _batchKey([List<String> gameIds = const ['game-1']]) {
  return LiveGamesBatchKey(
    scopeId: 'test:${gameIds.join(',')}',
    gameIds: gameIds,
  );
}

/// Twenty running games, a server that moves on, and a feed that may not say.
class _LossyFeed extends GameStreamRepository {
  final controller = StreamController<Map<String, LiveGameUpdate>>.broadcast();
  final server = <String, LiveGameUpdate>{};
  final _sent = <String, LiveGameUpdate>{};
  int lightReads = 0;
  final asked = <String>{};
  int fullReads = 0;
  int fullRows = 0;
  int _moves = 0;
  final askedAt = <DateTime>[];
  bool down = false;
  Duration answersAfter = Duration.zero;

  /// How far the reader's own clock is ahead of the server's.
  Duration clockAhead = Duration.zero;

  /// The server takes a move, or a result with [status]; [lost] keeps it from
  /// the feed.
  /// With [noMove] only the result changes, as when somebody resigns.
  void play(
    String id, {
    bool noMove = false,
    bool lost = false,
    String status = '*',
    num seconds = 900,
    String? lastMove,
    bool started = true,
  }) {
    if (noMove) {
      server[id] = LiveGameUpdate.fromLegacyMap(id, {
        ...server[id]!.toLegacyMap(),
        'status': status,
      }, isFullRow: true);
      if (!lost) deliver(id, server[id]!);
      return;
    }
    _moves++;
    server[id] = LiveGameUpdate.fromRow({
      'id': id,
      'pgn': null,
      'fen': '8/8/8/8/8/8/8/8 ${_moves.isEven ? 'w' : 'b'} - - 0 $_moves',
      'last_move': started ? lastMove ?? 'move $_moves' : null,
      'last_move_time':
          started
              ? clock.now().subtract(clockAhead).toUtc().toIso8601String()
              : null,
      'last_clock_white': seconds,
      'last_clock_black': seconds,
      'status': status,
      'players': null,
    });
    if (!lost) deliver(id, server[id]!);
  }

  void deliver(String id, LiveGameUpdate row) {
    _sent[id] = row;
    controller.add(Map.of(_sent));
  }

  @override
  Stream<Map<String, LiveGameUpdate>> subscribeToLiveGameUpdatesBatch(
    List<String> gameIds,
  ) => controller.stream;

  @override
  Future<Map<String, LiveGameState>> fetchLiveGameStates(
    Set<String> gameIds,
  ) async {
    lightReads++;
    asked.addAll(gameIds);
    askedAt.add(clock.now());
    if (down) throw Exception('statement timeout');
    return {
      for (final id in gameIds)
        id: LiveGameState(
          status: server[id]!.status,
          lastMove: server[id]!.lastMove,
          lastMoveTime: server[id]!.lastMoveTime,
        ),
    };
  }

  @override
  Future<Map<String, LiveGameUpdate>> fetchCurrentLiveGameUpdates(
    List<String> gameIds,
  ) async {
    fullReads++;
    fullRows += gameIds.length;
    final rows = {for (final id in gameIds) id: server[id]!};
    await Future<void>.delayed(answersAfter);
    return rows;
  }
}

void main() {
  group('a feed that loses changes', () {
    final ids = [for (var i = 0; i < 20; i++) 'game-$i'];

    /// Runs [body] with [games] on screen and their first rows delivered.
    void onPage(
      void Function(
        FakeAsync async,
        _LossyFeed feed,
        LiveGameUpdate Function(String id) shown,
        ProviderContainer container,
      )
      body, {
      Iterable<String>? visible,
      List<String>? games,
      bool started = true,
      int seed = 1,
      Duration clockAhead = Duration.zero,
    }) => fakeAsync((async) {
      final all = games ?? ids;
      final feed = _LossyFeed()..clockAhead = clockAhead;
      final container = ProviderContainer(
        overrides: [
          gameStreamRepositoryProvider.overrideWithValue(feed),
          liveFeedCatchUpProvider.overrideWith((ref) {
            final catchUp = LiveFeedCatchUp(() => feed, random: Random(seed));
            ref.onDispose(catchUp.dispose);
            return catchUp;
          }),
        ],
      );
      final key = LiveGamesBatchKey(scopeId: 'page', gameIds: all);
      final live = gameUpdatesBatchArrivalStreamProvider(key);
      container.listen(live, (_, _) {});
      for (final id in visible ?? all) {
        container.listen(liveGameOnScreenProvider(id), (_, _) {});
      }
      for (final id in all) {
        feed.play(id, started: started);
      }
      async.elapse(const Duration(milliseconds: 100));
      body(
        async,
        feed,
        (id) => container.read(live).requireValue.value[id]!,
        container,
      );
      container.dispose();
      async.flushMicrotasks();
    });

    test('costs nothing while it works', () {
      onPage((async, feed, shown, _) {
        for (var second = 0; second < 600; second += 3) {
          feed.play(ids[second ~/ 3 % 20]);
          async.elapse(const Duration(seconds: 3));
        }
        expect((feed.lightReads, feed.fullReads), (0, 0));
      });
    });

    test('is replaced by one shared read while it is silent', () {
      onPage((async, feed, shown, _) {
        for (var second = 0; second < 600; second += 3) {
          feed.play(ids[second ~/ 3 % 20], lost: true);
          async.elapse(const Duration(seconds: 3));
          // The first look comes after 25 to 50 s, then every 25 to 35 s.
          final behind = [
            for (final id in ids)
              if (shown(id) != feed.server[id])
                clock.now().difference(
                  DateTime.parse(feed.server[id]!.lastMoveTime!),
                ),
          ];
          expect(behind.where((age) => age.inSeconds > 60), isEmpty);
        }
        debugPrint(
          'silent feed, moves: ${feed.lightReads} light, '
          '${feed.fullReads} full (${feed.fullRows} rows) in 10 minutes',
        );
        expect(feed.lightReads, lessThanOrEqualTo(24));
      });
    });

    test('a clock at zero fetches the lost move, and it stays', () {
      onPage((async, feed, shown, _) {
        feed.play('game-0', seconds: 30);
        async.elapse(const Duration(seconds: 5));
        feed.play('game-0', seconds: 24, lost: true);
        for (var second = 0; second < 50; second++) {
          // The other games go on, so the feed is not silent.
          feed.play(ids[1 + second % 19]);
          async.elapse(const Duration(seconds: 1));
        }
        expect(shown('game-0'), feed.server['game-0']);
        expect(feed.fullRows, 1);
        // The feed repeats its old row with every change of another game.
        feed.play('game-1');
        async.elapse(const Duration(milliseconds: 10));
        expect(shown('game-0'), feed.server['game-0']);
      });
    });

    test('a result that comes without the last move gets it', () {
      onPage((async, feed, shown, _) {
        feed.play('game-0', status: '1-0', noMove: true);
        async.elapse(const Duration(seconds: 1));
        feed.play('game-0', status: '1-0', lastMove: 'mate', lost: true);
        for (var second = 0; second < 40; second++) {
          feed.play(ids[1 + second % 19]);
          async.elapse(const Duration(seconds: 1));
        }
        expect(shown('game-0').lastMove, 'mate');
        final reads = feed.lightReads;
        for (var second = 0; second < 120; second++) {
          feed.play(ids[1 + second % 19]);
          async.elapse(const Duration(seconds: 1));
        }
        expect(feed.lightReads, reads, reason: 'A finished game is over.');
      });
    });



    test('a move that comes during the read wins, a late old one loses', () {
      onPage((async, feed, shown, _) {
        feed.answersAfter = const Duration(seconds: 3);
        feed.play('game-0', lost: true);
        final old = feed.server['game-0']!;
        while (feed.fullReads == 0) {
          async.elapse(const Duration(milliseconds: 500));
        }
        feed.play('game-0');
        final newer = feed.server['game-0'];
        async.elapse(const Duration(seconds: 5));
        expect(shown('game-0'), newer);

        // Lost, fetched, and then the feed delivers what came before it.
        async.elapse(const Duration(seconds: 1));
        feed.play('game-0', lost: true);
        final before = feed.server['game-0']!;
        async.elapse(const Duration(seconds: 1));
        feed.play('game-0', lost: true);
        async.elapse(const Duration(minutes: 1));
        expect(shown('game-0'), feed.server['game-0']);
        feed
          ..deliver('game-0', old)
          ..deliver('game-0', before);
        async.elapse(const Duration(milliseconds: 10));
        expect(shown('game-0'), feed.server['game-0']);
      });
    });

  });

  group('A row older than the card shows', () {
    test(
      'is asked about at once, also after an outage, never while hidden',
      () {
        fakeAsync((async) {
          final server = _RowServer()..down = true;
          final check = LiveRowCheck(() => server);
          final answers = <LiveGameUpdate>[];
          void ask(LiveGameUpdate row) =>
              unawaited(check.ask('a', row).answer.then(answers.add));

          // A move taken back: the server has just the row the feed brought.
          server.now = 7;
          ask(_row('a', 7));
          async.elapse(const Duration(minutes: 1));
          expect(answers, isEmpty);
          expect(server.asked.length, inInclusiveRange(4, 6));
          server.down = false;
          async.elapse(LiveRowCheck.longestGap);
          expect(answers, [_row('a', 7)]);

          async.elapse(const Duration(minutes: 5));
          check.active = false;
          ask(_row('a', 6));
          server.asked.clear();
          async.elapse(const Duration(minutes: 5));
          expect(server.asked, isEmpty);
          check.active = true;
          async.elapse(const Duration(seconds: 2));
          expect(answers, hasLength(2));

          // Known to be late now: asked again only when it stays for a minute.
          server.asked.clear();
          ask(_row('a', 6));
          async.elapse(const Duration(seconds: 50));
          expect(server.asked, isEmpty);
          async.elapse(const Duration(seconds: 20));
          expect(server.asked, hasLength(1));
          async.elapse(const Duration(minutes: 5));
          expect(server.asked, hasLength(1));
          check.dispose();
        });
      },
    );
  });

  group('liveGameCardProvider', () {
    const afterE4 =
        'rnbqkbnr/pppppppp/8/8/4P3/8/PPPP1PPP/RNBQKBNR b KQkq - 0 1';
    const afterE4E5 =
        'rnbqkbnr/pppp1ppp/8/4p3/4P3/8/PPPP1PPP/RNBQKBNR w KQkq - 0 2';
    const pgnAfterE4E5 = '''
[Event "Test"]

1. e4 e5 *
''';

    test('live merge applies every canonical status code', () {
      final base = _game(id: 'game-1', status: GameStatus.ongoing);
      final expected = <String, GameStatus>{
        'W': GameStatus.whiteWins,
        'B': GameStatus.blackWins,
        'D': GameStatus.draw,
        'live': GameStatus.ongoing,
        'ONGOING': GameStatus.ongoing,
      };

      for (final entry in expected.entries) {
        final merged = mergeLiveGameUpdateWithBase(
          baseGame: base,
          update: LiveGameUpdate(gameId: base.gameId, status: entry.key),
        );
        expect(merged.gameStatus, entry.value, reason: 'status=${entry.key}');
      }
    });

    test(
      'an out-of-order row never renders a stale intermediate frame',
      () async {
        final controller = StreamController<Map<String, dynamic>?>();
        addTearDown(controller.close);
        final repository = _FakeGameStreamRepository(controller.stream);
        final container = ProviderContainer(
          overrides: [
            gameStreamRepositoryProvider.overrideWithValue(repository),
          ],
        );
        addTearDown(container.dispose);

        final fresh = _game(
          id: 'game-1',
          status: GameStatus.ongoing,
          fen: afterE4E5,
          pgn: pgnAfterE4E5,
          lastMove: 'e7e5',
          lastMoveTime: DateTime.utc(2026, 5, 26, 12, 3),
        );
        container.read(baseGameProvider('game-1').notifier).state = fresh;
        final provider = scopedLiveGameCardProvider(
          LiveGameWatchParams(gameId: 'game-1', batchKey: _batchKey()),
        );
        final rendered = <GamesTourModel?>[];
        final subscription = container.listen<GamesTourModel?>(
          provider,
          (_, next) => rendered.add(next),
          fireImmediately: true,
        );
        addTearDown(subscription.close);

        controller.add(<String, dynamic>{
          'pgn': '[Event "Test"]\n\n1. e4 *',
          'fen': afterE4,
          'last_move': 'e2e4',
          'last_move_time': '2026-05-26T12:00:00Z',
          'status': 'live',
        });
        for (var attempt = 0; attempt < 5; attempt++) {
          await container.pump();
          await Future<void>.delayed(Duration.zero);
        }

        expect(subscription.read()?.fen, afterE4E5);
        expect(container.read(baseGameProvider('game-1'))?.fen, afterE4E5);
        expect(
          rendered.whereType<GamesTourModel>().map((game) => game.fen),
          isNot(contains(afterE4)),
        );
        expect(repository.fetchCurrentLiveGameUpdateCount, 1);
      },
    );

    test(
      'a server-confirmed later row applies an intentional takeback',
      () async {
        final controller = StreamController<Map<String, dynamic>?>();
        addTearDown(controller.close);
        final repository = _FakeGameStreamRepository(controller.stream);
        final container = ProviderContainer(
          overrides: [
            gameStreamRepositoryProvider.overrideWithValue(repository),
          ],
        );
        addTearDown(container.dispose);

        container.read(baseGameProvider('game-1').notifier).state = _game(
          id: 'game-1',
          status: GameStatus.ongoing,
          fen: afterE4E5,
          pgn: pgnAfterE4E5,
          lastMove: 'e7e5',
          lastMoveTime: DateTime.utc(2026, 5, 26, 12, 3),
          whiteClockSeconds: 170,
          blackClockSeconds: 160,
        );
        final subscription = container.listen(
          scopedLiveGameCardProvider(
            LiveGameWatchParams(gameId: 'game-1', batchKey: _batchKey()),
          ),
          (_, __) {},
          fireImmediately: true,
        );
        addTearDown(subscription.close);

        // Generation one establishes this channel's initial snapshot. It is
        // deliberately identical to the base row.
        controller.add(<String, dynamic>{
          'pgn': pgnAfterE4E5,
          'fen': afterE4E5,
          'last_move': 'e7e5',
          'last_move_time': '2026-05-26T12:03:00Z',
          'last_clock_white': 170,
          'last_clock_black': 160,
          'status': 'live',
        });
        await container.pump();

        // This later row is an arbiter correction on the same active channel.
        // Its shorter PGN and older last-move time are intentional, not stale.
        final takebackRow = <String, dynamic>{
          'pgn': '[Event "Test"]\n\n1. e4 *',
          'fen': afterE4,
          'last_move': 'e2e4',
          'last_move_time': '2026-05-26T12:00:00Z',
          'last_clock_white': 180,
          'last_clock_black': 180,
          'players': <Object>[
            <String, Object>{'name': 'Corrected White', 'rating': 2765},
            <String, Object>{'name': 'Corrected Black', 'rating': 2730},
          ],
          'status': 'D',
        };
        repository.confirmedUpdate = LiveGameUpdate.fromLegacyMap(
          'game-1',
          takebackRow,
        );
        controller.add(takebackRow);
        for (var attempt = 0; attempt < 5; attempt++) {
          await container.pump();
          await Future<void>.delayed(Duration.zero);
        }

        final rendered = subscription.read();
        expect(rendered?.fen, afterE4);
        expect(rendered?.pgn, '[Event "Test"]\n\n1. e4 *');
        expect(rendered?.lastMove, 'e2e4');
        expect(rendered?.lastMoveTime, DateTime.utc(2026, 5, 26, 12));
        expect(rendered?.whiteClockSeconds, 180);
        expect(rendered?.blackClockSeconds, 180);
        expect(rendered?.whitePlayer.name, 'Corrected White');
        expect(rendered?.whitePlayer.rating, 2765);
        expect(rendered?.gameStatus, GameStatus.draw);
        expect(container.read(baseGameProvider('game-1'))?.fen, afterE4);
        expect(repository.fetchCurrentLiveGameUpdateCount, 1);
      },
    );

    test(
      'terminal status does not detach before the final PGN row arrives',
      () async {
        final controller = StreamController<Map<String, dynamic>?>();
        addTearDown(controller.close);
        final container = ProviderContainer(
          overrides: [
            gameStreamRepositoryProvider.overrideWithValue(
              _FakeGameStreamRepository(controller.stream),
            ),
          ],
        );
        addTearDown(container.dispose);

        container.read(baseGameProvider('game-1').notifier).state = _game(
          id: 'game-1',
          status: GameStatus.ongoing,
          fen: afterE4,
          pgn: '[Event "Test"]\n\n1. e4 *',
          lastMove: 'e2e4',
          lastMoveTime: DateTime.utc(2026, 5, 26, 12),
        );
        final subscription = container.listen(
          scopedLiveGameCardProvider(
            LiveGameWatchParams(gameId: 'game-1', batchKey: _batchKey()),
          ),
          (_, __) {},
          fireImmediately: true,
        );
        addTearDown(subscription.close);

        // Some broadcasters commit the result before their final PGN/FEN
        // update. This first terminal row must not tear down the visible
        // card's batch leaf before the next change arrives.
        controller.add(<String, dynamic>{
          'pgn': '[Event "Test"]\n\n1. e4 *',
          'fen': afterE4,
          'last_move': 'e2e4',
          'last_move_time': '2026-05-26T12:01:00Z',
          'status': 'W',
        });
        for (var attempt = 0; attempt < 5; attempt++) {
          await container.pump();
          await Future<void>.delayed(Duration.zero);
          if (subscription.read()?.gameStatus == GameStatus.whiteWins) break;
        }
        expect(subscription.read()?.gameStatus, GameStatus.whiteWins);

        controller.add(<String, dynamic>{
          'pgn': pgnAfterE4E5.replaceFirst('*', '1-0'),
          'fen': afterE4E5,
          'last_move': 'e7e5',
          'last_move_time': '2026-05-26T12:02:00Z',
          'status': 'W',
        });
        for (var attempt = 0; attempt < 5; attempt++) {
          await container.pump();
          await Future<void>.delayed(Duration.zero);
          if (subscription.read()?.fen == afterE4E5) break;
        }

        expect(subscription.read()?.fen, afterE4E5);
        expect(subscription.read()?.lastMove, 'e7e5');
        expect(subscription.read()?.pgn, contains('e4 e5 1-0'));
        expect(subscription.read()?.gameStatus, GameStatus.whiteWins);
      },
    );

    test(
      'clock projection keeps position and move timestamp in sync',
      () async {
        final controller = StreamController<Map<String, dynamic>?>();
        addTearDown(controller.close);

        final container = ProviderContainer(
          overrides: [
            gameStreamRepositoryProvider.overrideWithValue(
              _FakeGameStreamRepository(controller.stream),
            ),
          ],
        );
        addTearDown(container.dispose);

        container.read(baseGameProvider('game-1').notifier).state = _game(
          id: 'game-1',
          status: GameStatus.ongoing,
          fen: afterE4,
          pgn: '[Event "Test"]\n\n1. e4 *',
          lastMove: 'e2e4',
          lastMoveTime: DateTime.utc(2026, 5, 26, 12),
          whiteClockSeconds: 180,
          blackClockSeconds: 180,
        );

        final sub = container.listen(
          liveGameClockProvider(
            LiveGameWatchParams(gameId: 'game-1', batchKey: _batchKey()),
          ),
          (_, __) {},
          fireImmediately: true,
        );
        addTearDown(sub.close);

        controller.add({
          'fen': afterE4E5,
          'pgn': pgnAfterE4E5,
          'last_move': 'e7e5',
          'last_move_time': '2026-05-26T12:03:00Z',
          'last_clock_white': 170,
          'last_clock_black': 160,
          'status': '*',
        });
        await Future<void>.delayed(Duration.zero);
        await Future<void>.delayed(Duration.zero);

        final liveGame = sub.read();
        expect(liveGame?.fen, afterE4E5);
        expect(liveGame?.pgn, pgnAfterE4E5);
        expect(liveGame?.lastMove, 'e7e5');
        expect(liveGame?.lastMoveTime, DateTime.utc(2026, 5, 26, 12, 3));
        expect(liveGame?.whiteClockSeconds, 170);
        expect(liveGame?.blackClockSeconds, 160);
      },
    );

  });

  group('rows of the round from the database', () {
    final start = DateTime.utc(2026, 12, 29, 14);
    const san = ['e4', 'e5', 'Nf3', 'Nc6', 'Bb5', 'a6'];
    ({String fen, String uci, String pgn}) after(int plies) {
      Position position = Chess.initial;
      var uci = '';
      for (final move in san.take(plies)) {
        final parsed = position.parseSan(move)!;
        uci = parsed.uci;
        position = position.playUnchecked(parsed);
      }
      return (
        fen: position.fen,
        uci: uci,
        pgn: '${san.take(plies).join(' ')} *',
      );
    }

    DateTime movedAt(int plies) => start.add(Duration(seconds: 10 * plies));
    LiveGameUpdate row(
      int plies, {
      String status = '*',
      int clock = 100,
      String id = 'g',
    }) => LiveGameUpdate(
      gameId: id,
      fen: after(plies).fen,
      lastMove: plies == 0 ? null : after(plies).uci,
      lastMoveTime: plies == 0 ? null : movedAt(plies).toIso8601String(),
      lastClockWhite: clock,
      lastClockBlack: clock,
      status: status,
    );
    // What the feed has brought to the card.
    GamesTourModel fed(int plies, {GameStatus status = GameStatus.ongoing}) =>
        _game(
          id: 'g',
          status: status,
          fen: after(plies).fen,
          pgn: after(plies).pgn,
          lastMove: after(plies).uci,
          lastMoveTime: movedAt(plies),
          whiteClockSeconds: 120,
          blackClockSeconds: 120,
        );

    test('a late row of the feed never wins, a newer one does', () {
      for (final plies in [1, 2, 3]) {
        final shown = mergeLiveRoundRow(fed(plies), LiveRoundRow(row(4)));
        expect(shown.fen, after(4).fen);
        expect(shown.lastMoveTime, movedAt(4));
        expect((shown.whiteClockSeconds, shown.blackClockSeconds), (100, 100));
        // The feed's notation is all there is, and it is not drawn over it.
        expect(shown.pgn, after(plies).pgn);
      }
      final ahead = fed(5);
      expect(mergeLiveRoundRow(ahead, LiveRoundRow(row(4))), same(ahead));
    });

    test('a result shows at once and is not reopened by an older answer', () {
      expect(
        mergeLiveRoundRow(
          fed(4),
          LiveRoundRow(row(4, status: '1-0')),
        ).gameStatus,
        GameStatus.whiteWins,
      );
      final over = fed(4, status: GameStatus.whiteWins);
      expect(mergeLiveRoundRow(over, LiveRoundRow(row(4))), same(over));
    });

    test('a move taken back needs two reads and then stays back', () {
      fakeAsync((async) {
        var table = row(5);
        var read = 0;
        var fresh = true;
        DateTime at() => start.add(Duration(seconds: fresh ? ++read : read));
        final rows = LiveRoundRows((_) async => (at: at(), rows: {'g': table}));
        LiveRoundRow? held;
        final seen = <String?>[];
        rows.watch('r', 'g', (row) {
          held = row;
          seen.add(row?.row.fen);
        });
        async.elapse(const Duration(seconds: 1));
        // One odd answer passes unseen.
        table = row(4);
        async.elapse(const Duration(seconds: 3));
        table = row(5);
        async.elapse(const Duration(seconds: 3));
        expect(seen, [after(5).fen]);
        // The same read twice is still one read.
        table = row(4);
        async.elapse(const Duration(seconds: 3));
        fresh = false;
        async.elapse(const Duration(seconds: 12));
        expect(held!.row, row(5));
        fresh = true;
        async.elapse(const Duration(seconds: 4));
        expect(held!.row, row(4));
        // The feed brings the withdrawn move late.
        final shown = mergeLiveRoundRow(fed(5), held!);
        expect((shown.fen, shown.pgn), (after(4).fen, null));
        // Played again, it counts again.
        table = row(5, clock: 90);
        async.elapse(const Duration(seconds: 4));
        expect(mergeLiveRoundRow(fed(5), held!).whiteClockSeconds, 90);
        expect(held!.takenBack, isEmpty);
        // An older answer from another cache is left out.
        read = 1;
        table = row(6);
        async.elapse(const Duration(seconds: 4));
        expect(held!.row, row(5, clock: 90));
        rows.dispose();
      });
    });

    test('one question per round, none while hidden, over or switched off', () {
      fakeAsync((async) {
        var asked = 0;
        Map<String, LiveGameUpdate>? table = {
          for (var i = 0; i < 20; i++) 'g$i': row(4, id: 'g$i'),
        };
        final rows = LiveRoundRows((_) async {
          asked++;
          final answer = table;
          return answer == null ? null : (at: null, rows: answer);
        });
        final stops = [
          for (var i = 0; i < 20; i++) rows.watch('r', 'g$i', (_) {}),
        ];
        int during(int seconds) {
          final before = asked;
          async.elapse(Duration(seconds: seconds));
          return asked - before;
        }

        expect(during(1), 1);
        expect(during(60), inInclusiveRange(18, 22));
        expect(rows.covers('g3'), isTrue);
        rows.active = false;
        expect(during(60), 0);
        expect(rows.covers('g3'), isFalse);
        rows.active = true;
        expect(during(1), 1);
        // Switched off: the next question comes after 5 minutes, give or take
        // the tenth that keeps readers apart.
        table = null;
        expect(during(4), 1);
        expect(rows.rowOf('r', 'g3'), isNull);
        // Neither another round nor coming back to the app asks meanwhile.
        final stopOther = rows.watch('other', 'x', (_) {});
        rows
          ..active = false
          ..active = true;
        expect(during(240), 0);
        table = {'g3': row(5, id: 'g3')};
        expect(during(120), greaterThan(5));
        stopOther();
        table = {'g3': row(5, id: 'g3', status: '1-0')};
        during(20);
        expect(during(600), 0);
        for (final stop in stops) {
          stop();
        }
        rows.dispose();
        expect(async.pendingTimers, isEmpty);
      }, initialTime: movedAt(4));
    });

  });

  group('shouldReplaceBaseGame', () {
    const fen = 'rnbqkbnr/pppppppp/8/8/4P3/8/PPPP1PPP/RNBQKBNR b KQkq - 0 1';
    final t0 = DateTime.utc(2026, 5, 26, 12);
    final t1 = DateTime.utc(2026, 5, 26, 12, 3);

    GamesTourModel at(DateTime time, {int white = 180}) => _game(
      id: 'game-1',
      status: GameStatus.ongoing,
      fen: fen,
      pgn: '[Event "Test"]\n\n1. e4 *',
      lastMove: 'e2e4',
      lastMoveTime: time,
      whiteClockSeconds: white,
      blackClockSeconds: 180,
    );

    test('rejects a staler REST read (older move time)', () {
      // getGameById() lagging the realtime stream must not clobber the board.
      expect(shouldReplaceBaseGame(at(t1), at(t0)), isFalse);
    });

    test('accepts newer clocks at the same ply', () {
      expect(
        shouldReplaceBaseGame(at(t0, white: 120), at(t0, white: 100)),
        isTrue,
      );
    });

  });

  group('gameUpdatesStreamProvider', () {
    test('board and card surfaces share one realtime channel per game', () async {
      // Single-subscription stream: if the board (legacy-map) and card (typed)
      // surfaces each opened their own subscription, the second `.map().listen`
      // on this stream would throw — so this both asserts the count and would
      // fail loudly on any re-subscription.
      final controller = StreamController<Map<String, dynamic>?>();
      addTearDown(controller.close);
      final repository = _FakeGameStreamRepository(controller.stream);

      final container = ProviderContainer(
        overrides: [gameStreamRepositoryProvider.overrideWithValue(repository)],
      );
      addTearDown(container.dispose);

      final cardSub = container.listen(
        liveGameUpdateStreamProvider('game-1'),
        (_, __) {},
        fireImmediately: true,
      );
      addTearDown(cardSub.close);
      final boardSub = container.listen(
        gameUpdatesStreamProvider('game-1'),
        (_, __) {},
        fireImmediately: true,
      );
      addTearDown(boardSub.close);

      await Future<void>.delayed(Duration.zero);

      expect(repository.subscribeToGameUpdatesCount, 1);
    });
  });
}
