import 'dart:async';
import 'dart:math';

import 'package:chessever/providers/live_stream_lifecycle_provider.dart';
import 'package:chessever/repository/supabase/game/game_stream_repository.dart';
import 'package:chessever/screens/chessboard/provider/game_pgn_stream_provider.dart';
import 'package:chessever/screens/chessboard/provider/live_feed_catch_up.dart';
import 'package:chessever/screens/chessboard/provider/live_round_rows.dart';
import 'package:chessever/screens/chessboard/provider/live_row_check.dart';
import 'package:chessever/screens/tour_detail/games_tour/providers/games_tour_provider.dart';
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

class _LiveGameProbe extends ConsumerWidget {
  const _LiveGameProbe({required this.game, required this.onBuild});

  final GamesTourModel game;
  final void Function(GamesTourModel game) onBuild;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final liveGame = watchLiveGame(ref, game, batchKey: _batchKey());
    onBuild(liveGame);
    return const SizedBox.shrink();
  }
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

    test('is asked less and less while nothing happens, and never hidden', () {
      onPage((async, feed, shown, container) {
        async.elapse(const Duration(minutes: 10));
        expect(feed.lightReads, lessThanOrEqualTo(8));
        expect(feed.fullReads, 0);
        final before = feed.lightReads;
        container
            .read(liveGameStreamingLifecycleProvider.notifier)
            .didChangeAppLifecycleState(AppLifecycleState.hidden);
        async.elapse(const Duration(minutes: 10));
        expect(feed.lightReads, before);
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

    for (final count in const [20, 100]) {
      test('costs next to nothing in a 3+2 round of $count games', () {
        final games = [for (var i = 0; i < count; i++) 'blitz-$i'];
        onPage(games: games, (async, feed, shown, _) {
          var withoutMove = 0;
          final random = Random(7);
          final left = {
            for (final id in games) id: [180.0, 180.0],
          };
          final moveAt = {for (final id in games) id: random.nextDouble() * 9};
          final thought = {...moveAt};
          final side = {for (final id in games) id: 0};
          for (var now = 0.0; now < 720; now += .5) {
            for (final id in left.keys.toList()) {
              if (now < moveAt[id]!) continue;
              final who = side[id]!, clocks = left[id]!;
              clocks[who] = max(.6, clocks[who] - thought[id]! + 2);
              final over = now > 300 && random.nextDouble() < .01;
              side[id] = 1 - who;
              // About half of the games end without a last move.
              final resigned = over && random.nextBool();
              if (resigned) withoutMove++;
              feed.play(
                id,
                noMove: resigned,
                status: over ? '1-0' : '*',
                seconds: clocks[1 - who].floor(),
              );
              if (over) {
                left.remove(id);
                continue;
              }
              // Down to the last second, as in a time scramble.
              final has = clocks[1 - who];
              thought[id] =
                  has > 40
                      ? 1 + random.nextDouble() * 8
                      : .5 + random.nextDouble() * min(has - .4, 6);
              moveAt[id] = now + thought[id]!;
            }
            async.elapse(const Duration(milliseconds: 500));
          }
          debugPrint(
            '3+2, $count games, ${count - left.length} over, $withoutMove '
            'without a last move: '
            '${feed.lightReads} light, ${feed.fullReads} full in 12 minutes',
          );
          // One look each whether a last move is missing.
          expect(feed.lightReads, lessThanOrEqualTo(withoutMove));
          expect(feed.fullReads, 0);
        });
      });
    }

    test('a wrong clock on the computer costs nothing', () {
      for (final ahead in const [-200, 200, 1000]) {
        onPage(clockAhead: Duration(seconds: ahead), (async, feed, shown, _) {
          for (var second = 0; second < 600; second += 3) {
            feed.play(ids[second ~/ 3 % 20], seconds: 180);
            async.elapse(const Duration(seconds: 3));
          }
          expect(feed.lightReads, 0, reason: '$ahead s');
        });
      }
    });

    test('pairings alone and forgotten games cost nothing, but a lost first '
        'move comes with the others', () {
      onPage(started: false, (async, feed, shown, _) {
        async.elapse(const Duration(hours: 1));
        expect(feed.lightReads, 0);
        feed.play('game-0');
        feed.play('game-1', lost: true);
        async.elapse(const Duration(minutes: 1));
        expect(shown('game-1'), feed.server['game-1']);
      });
      onPage((async, feed, shown, _) {
        async.elapse(const Duration(hours: 4));
        final reads = feed.lightReads;
        async.elapse(const Duration(hours: 4));
        expect(feed.lightReads, reads);
      });
    });

    for (final count in const [25, 100]) {
      test('a round of $count games starts under a dead feed: the event list '
          'tells, and no board stays behind', () {
        final games = [for (var i = 0; i < count; i++) 'board-$i'];
        onPage(games: games, started: false, (async, feed, shown, container) {
          final catchUp = container.read(liveFeedCatchUpProvider);
          final random = Random(3);
          final startsAt = {for (final id in games) id: random.nextInt(60)};
          final late = <int>[];
          for (var second = 0; second < 180; second++) {
            for (final id in games) {
              if (startsAt[id] == second) feed.play(id, lost: true);
            }
            // The list reads the round in play every 5 s, as it always did.
            if (second % 5 == 4) {
              for (final id in games) {
                if (feed.server[id]!.lastMoveTime != null) {
                  catchUp.expectStart(id);
                }
              }
            }
            async.elapse(const Duration(seconds: 1));
            for (final id in games) {
              if (startsAt[id] == null || shown(id).lastMoveTime == null) {
                continue;
              }
              late.add(second + 1 - startsAt.remove(id)!);
            }
          }
          expect(late, hasLength(count));
          late.sort();
          debugPrint(
            'start under a dead feed, $count games: median '
            '${late[count ~/ 2]} s, worst ${late.last} s, '
            '${feed.lightReads} light, ${feed.fullReads} full in 3 minutes',
          );
          expect(late.last, lessThanOrEqualTo(30));
          // One each ten seconds at most, however many boards.
          expect(feed.lightReads, lessThanOrEqualTo(18));
        });
      });
    }

    test(
      'games that began at different moments are soon asked for together',
      () {
        final games = [for (var i = 0; i < 25; i++) 'board-$i'];
        onPage(games: games, started: false, (async, feed, shown, container) {
          final catchUp = container.read(liveFeedCatchUpProvider);
          final random = Random(5);
          final moveAt = {for (final id in games) id: random.nextInt(60)};
          for (var second = 0; second < 600; second++) {
            for (final id in games) {
              if (moveAt[id] != second) continue;
              feed.play(id, seconds: 600, lost: true);
              moveAt[id] = second + 5 + random.nextInt(50);
              if (second % 5 == 0 || second < 70) catchUp.expectStart(id);
            }
            async.elapse(const Duration(seconds: 1));
          }
          debugPrint(
            'after a start under a dead feed: ${feed.lightReads} light, '
            '${feed.fullReads} full in 10 minutes',
          );
          // Each at its own moment, they asked 60 times.
          expect(feed.lightReads, lessThanOrEqualTo(32));
        });
      },
    );

    test('rows read again after a hidden tab count from their time stamp', () {
      onPage((async, feed, shown, container) {
        feed.play('game-0', seconds: 120);
        final row = feed.server['game-0']!;
        final app = container.read(liveGameStreamingLifecycleProvider.notifier);
        app.didChangeAppLifecycleState(AppLifecycleState.hidden);
        async.elapse(const Duration(seconds: 1));
        feed.play('game-0', seconds: 100, lost: true);
        async.elapse(const Duration(seconds: 59));
        app.didChangeAppLifecycleState(AppLifecycleState.resumed);
        // The read answers with the row of a minute ago, and the feed loses
        // the move after it.
        feed.deliver('game-0', feed.server['game-0']!);
        feed.play('game-0', seconds: 90, lost: true);
        expect(row, isNot(feed.server['game-0']));
        var seconds = 0;
        while (shown('game-0') != feed.server['game-0'] && seconds < 300) {
          feed.play(ids[1 + seconds++ % 19]);
          async.elapse(const Duration(seconds: 1));
        }
        // Forty seconds were left, not a hundred.
        expect(seconds, lessThan(80));
      });
    });

    test('a corrected result that only the list knows is fetched', () {
      onPage((async, feed, shown, container) {
        feed.play('game-0', status: '1-0');
        async.elapse(const Duration(seconds: 30));
        feed.play('game-0', status: '1/2-1/2', noMove: true, lost: true);
        for (var second = 0; second < 60; second++) {
          feed.play(ids[1 + second % 19]);
          container.read(liveFeedCatchUpProvider).expectResult('game-0');
          async.elapse(const Duration(seconds: 1));
        }
        expect(shown('game-0').status, '1/2-1/2');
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

    test('reads keep ten seconds apart, and an outage makes them rarer', () {
      onPage((async, feed, shown, _) {
        // Every clock runs out at another moment.
        for (var i = 0; i < 20; i++) {
          feed.play(ids[i], seconds: 1 + 2 * i, lost: false);
        }
        async.elapse(const Duration(minutes: 1));
        for (var i = 1; i < feed.askedAt.length; i++) {
          expect(
            feed.askedAt[i].difference(feed.askedAt[i - 1]).inSeconds,
            greaterThanOrEqualTo(10),
          );
        }
        expect(feed.lightReads, greaterThan(2));
      });
      onPage((async, feed, shown, _) {
        feed.down = true;
        for (var second = 0; second < 600; second += 3) {
          feed.play(ids[second ~/ 3 % 20], lost: true);
          async.elapse(const Duration(seconds: 3));
        }
        expect(feed.lightReads, inInclusiveRange(5, 8));
      });
    });

    test('many readers do not ask in the same moment', () {
      final first = <int>{};
      for (var seed = 0; seed < 40; seed++) {
        onPage(seed: seed, (async, feed, shown, _) {
          final cut = clock.now();
          while (feed.askedAt.isEmpty) {
            feed.play('game-0', lost: true);
            async.elapse(const Duration(seconds: 1));
          }
          first.add(feed.askedAt.first.difference(cut).inSeconds);
        });
      }
      expect(first.reduce(min), greaterThanOrEqualTo(24));
      expect(first.reduce(max) - first.reduce(min), greaterThan(15));
    });

    test('a result only the list knows is fetched, off screen nothing', () {
      onPage((async, feed, shown, container) {
        feed.play('game-0', status: '1/2-1/2', lost: true);
        feed.play('game-9', seconds: 1);
        container.read(liveFeedCatchUpProvider).expectResult('game-0');
        for (var second = 0; second < 20; second++) {
          feed.play('game-1');
          async.elapse(const Duration(seconds: 1));
        }
        expect(shown('game-0').status, '1/2-1/2');
        expect(feed.asked, {'game-0'}, reason: 'game-9 is off screen.');
      }, visible: ['game-0', 'game-1']);
    });
  });

  group('A row older than the card shows', () {
    // World Blitz, 2026-12-29: the live feed ran a minute late, and one reader
    // sent 3,712 questions for 98 games in three minutes.
    test('costs one shared question at a time, however late the feed is', () {
      fakeAsync((async) {
        final server = _RowServer();
        final check = LiveRowCheck(() => server);
        final ids = [for (var i = 0; i < 98; i++) 'game-$i'];
        final cancel = <String, void Function()>{};
        final answers = <String, int>{};
        for (var second = 0; second < 180; second += 2) {
          server.now++;
          for (final id in ids) {
            // Each late row replaces the question about the one before.
            cancel[id]?.call();
            final question = check.ask(id, _row(id, second));
            cancel[id] = question.cancel;
            question.answer.then((_) => answers[id] = (answers[id] ?? 0) + 1);
          }
          async.elapse(const Duration(seconds: 2));
        }

        // It was more than 20 a second.
        expect(server.asked.length, lessThanOrEqualTo(90));
        expect(server.overlapped, isFalse);
        expect(
          server.asked.map((question) => question.ids.length).reduce(max),
          LiveRowCheck.mostGames,
        );
        final last = <String, DateTime>{};
        for (final (:at, ids: some) in server.asked) {
          for (final id in some) {
            final before = last[id];
            if (before != null) {
              expect(
                at.difference(before),
                greaterThanOrEqualTo(LiveRowCheck.gamePause),
              );
            }
            last[id] = at;
          }
        }
        // And no card is left alone: each is brought up to date all the time.
        expect(answers.keys, unorderedEquals(ids));
        expect(answers.values.reduce(min), greaterThanOrEqualTo(8));
        check.dispose();
      });
    });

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
    const afterNf3 =
        'rnbqkbnr/pppp1ppp/8/4p3/4P3/5N2/PPPP1PPP/RNBQKB1R b KQkq - 1 2';
    const pgnAfterE4E5 = '''
[Event "Test"]

1. e4 e5 *
''';

    test(
      'canonical finished games do not consume the live row stream',
      () async {
        final repository = _FakeGameStreamRepository(
          const Stream<Map<String, dynamic>?>.empty(),
        );

        final container = ProviderContainer(
          overrides: [
            gameStreamRepositoryProvider.overrideWithValue(repository),
          ],
        );
        addTearDown(container.dispose);

        container.read(baseGameProvider('game-1').notifier).state = _game(
          id: 'game-1',
          status: GameStatus.whiteWins,
          fen: afterE4,
          lastMove: 'e2e4',
        );

        final sub = container.listen(
          scopedLiveGameCardProvider(
            const LiveGameWatchParams(gameId: 'game-1', streamEnabled: false),
          ),
          (_, __) {},
          fireImmediately: true,
        );
        addTearDown(sub.close);

        expect(sub.read()?.fen, afterE4);
        expect(repository.subscribeToBatchUpdatesCount, 0);

        final liveGame = sub.read();
        expect(liveGame?.gameStatus, GameStatus.whiteWins);
        expect(liveGame?.lastMove, 'e2e4');
        expect(liveGame?.fen, afterE4);
        await Future<void>.delayed(Duration.zero);
        expect(container.read(baseGameProvider('game-1'))?.fen, afterE4);
      },
    );

    test('context batch keys include only subscribable live game ids', () {
      final liveGame = _game(id: 'game-1', status: GameStatus.ongoing);
      final finishedGame = _game(id: 'game-2', status: GameStatus.draw);
      final databaseGame = _game(
        id: 'gamebase-1',
        status: GameStatus.ongoing,
        source: GameSource.gamebase,
      );

      final key = liveContextBatchKeyForGame(
        game: liveGame,
        contextGames: [liveGame, finishedGame, databaseGame],
        scopePrefix: 'test_context',
      );

      expect(key, isNotNull);
      expect(key!.gameIds, ['game-1']);
      expect(
        liveContextBatchKeyForGame(
          game: finishedGame,
          contextGames: [liveGame, finishedGame, databaseGame],
          scopePrefix: 'test_context',
        ),
        isNull,
      );
      expect(
        liveContextBatchKeyForGame(
          game: databaseGame,
          contextGames: [liveGame, finishedGame, databaseGame],
          scopePrefix: 'test_context',
        ),
        isNull,
      );
    });

    test('live batch key map chunks only subscribable games', () {
      final liveGames = [
        for (var i = 0; i < 26; i++)
          _game(
            id: 'live-${i.toString().padLeft(2, '0')}',
            status: GameStatus.ongoing,
          ),
      ];
      final finishedGame = _game(id: 'finished-1', status: GameStatus.draw);
      final databaseGame = _game(
        id: 'database-1',
        status: GameStatus.ongoing,
        source: GameSource.gamebase,
      );

      final keys = liveBatchKeysForGames(
        games: [...liveGames, finishedGame, databaseGame],
        scopePrefix: 'test_chunk',
        batchSize: 25,
      );

      expect(keys.length, 26);
      expect(keys.containsKey(finishedGame.gameId), isFalse);
      expect(keys.containsKey(databaseGame.gameId), isFalse);
      expect(keys['live-00'], same(keys['live-24']));
      expect(keys['live-00'], isNot(same(keys['live-25'])));
      expect(keys['live-00']!.gameIds.length, 25);
      expect(keys['live-25']!.gameIds, ['live-25']);
    });

    test('visible-card batches retain terminal rows for final hydration', () {
      final liveGame = _game(id: 'live-1', status: GameStatus.ongoing);
      final finishedGame = _game(id: 'finished-1', status: GameStatus.draw);
      final databaseGame = _game(
        id: 'database-1',
        status: GameStatus.draw,
        source: GameSource.gamebase,
      );

      final keys = liveBatchKeysForGames(
        games: [liveGame, finishedGame, databaseGame],
        scopePrefix: 'visible_terminal',
        includeFinishedGames: true,
      );

      expect(keys.keys, containsAll(<String>['live-1', 'finished-1']));
      expect(keys.containsKey('database-1'), isFalse);
      expect(
        liveContextBatchKeyForGame(
          game: finishedGame,
          contextGames: [liveGame, finishedGame],
          scopePrefix: 'visible_terminal',
          includeFinishedGames: true,
        ),
        isNotNull,
      );
    });

    test(
      'shared live merge helper keeps board-side state as fresh as cards',
      () {
        final base = _game(
          id: 'game-1',
          status: GameStatus.ongoing,
          fen: afterE4,
          pgn: '[Event "Test"]\n\n1. e4 *',
          lastMove: 'e2e4',
          lastMoveTime: DateTime.utc(2026, 5, 26, 12),
          whiteClockSeconds: 180,
          blackClockSeconds: 180,
        );

        final merged = mergeLiveGameUpdateWithBase(
          baseGame: base,
          update: const LiveGameUpdate(
            gameId: 'game-1',
            pgn: pgnAfterE4E5,
            fen: afterE4E5,
            lastMove: 'e7e5',
            lastMoveTime: '2026-05-26T12:03:00Z',
            lastClockWhite: 170,
            lastClockBlack: 160,
            status: '*',
          ),
        );

        expect(merged.fen, afterE4E5);
        expect(merged.pgn, pgnAfterE4E5);
        expect(merged.lastMove, 'e7e5');
        expect(merged.lastMoveTime, DateTime.utc(2026, 5, 26, 12, 3));
        expect(merged.whiteClockSeconds, 170);
        expect(merged.blackClockSeconds, 160);
        expect(merged.gameStatus, GameStatus.ongoing);
      },
    );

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
      'live merge applies valid player corrections and rejects partials',
      () {
        final base = _game(id: 'game-1', status: GameStatus.ongoing);
        final corrected = mergeLiveGameUpdateWithBase(
          baseGame: base,
          update: const LiveGameUpdate(
            gameId: 'game-1',
            players: <Object>[
              <String, Object>{
                'name': 'Corrected White',
                'title': 'IM',
                'rating': 2512,
                'fideId': 123,
                'fed': 'TUR',
                'clock': 0,
                'team': 'A',
              },
              <String, Object>{
                'name': 'Corrected Black',
                'title': 'GM',
                'rating': 2601,
                'fideId': 456,
                'fed': 'USA',
                'clock': 0,
                'team': 'B',
              },
            ],
          ),
        );

        expect(corrected.whitePlayer.name, 'Corrected White');
        expect(corrected.whitePlayer.rating, 2512);
        expect(corrected.whitePlayer.team, 'A');
        expect(corrected.blackPlayer.name, 'Corrected Black');
        expect(corrected.blackPlayer.fideId, 456);

        final partial = mergeLiveGameUpdateWithBase(
          baseGame: corrected,
          update: const LiveGameUpdate(
            gameId: 'game-1',
            players: <Object>[
              <String, Object>{'name': 'Corrected White', 'rating': 2520},
              <String, Object>{'name': 'Corrected Black'},
            ],
          ),
        );
        expect(partial.whitePlayer.rating, 2520);
        expect(partial.whitePlayer.title, 'IM');
        expect(partial.whitePlayer.federation, 'TUR');
        expect(partial.whitePlayer.fideId, 123);
        expect(partial.whitePlayer.team, 'A');
        expect(partial.blackPlayer.rating, 2601);
        expect(partial.blackPlayer.title, 'GM');
        expect(partial.blackPlayer.federation, 'USA');
        expect(partial.blackPlayer.fideId, 456);
        expect(partial.blackPlayer.team, 'B');

        final malformed = mergeLiveGameUpdateWithBase(
          baseGame: partial,
          update: const LiveGameUpdate(
            gameId: 'game-1',
            players: <Object>[
              <String, Object>{'name': ''},
            ],
          ),
        );
        expect(malformed.whitePlayer, same(partial.whitePlayer));
        expect(malformed.blackPlayer, same(partial.blackPlayer));
      },
    );

    test(
      'full canonical row preserves player clears without erasing a played position or splitting its clock anchor',
      () {
        final base = _game(
          id: 'game-1',
          status: GameStatus.ongoing,
          fen: afterE4E5,
          pgn: pgnAfterE4E5,
          lastMove: 'e7e5',
          lastMoveTime: DateTime.utc(2026, 5, 26, 12, 3),
          whiteClockSeconds: 170,
          blackClockSeconds: 160,
        ).copyWith(
          whitePlayer: _player(
            'White',
          ).copyWith(title: 'GM', rating: 2700, fideId: 123, team: 'Old Team'),
        );

        const update = LiveGameUpdate(
          gameId: 'game-1',
          lastClockWhite: 0,
          lastClockBlack: 0,
          status: 'live',
          players: <Object>[
            <String, Object?>{
              'name': 'White',
              'fed': '',
              'title': null,
              'rating': 0,
              'fideId': null,
              'team': null,
              'clock': null,
            },
            <String, Object?>{
              'name': 'Black',
              'fed': 'USA',
              'title': 'GM',
              'rating': 2700,
            },
          ],
          isFullRow: true,
        );
        final merged = mergeLiveGameUpdateWithBase(
          baseGame: base,
          update: update,
        );

        expect(merged.pgn, base.pgn);
        expect(merged.fen, base.fen);
        expect(merged.lastMove, base.lastMove);
        expect(merged.lastMoveTime, base.lastMoveTime);
        // The retained move time anchors the retained clocks, not the row's.
        expect(merged.whiteClockSeconds, base.whiteClockSeconds);
        expect(merged.blackClockSeconds, base.blackClockSeconds);
        expect(merged.whiteClockCentiseconds, base.whiteClockCentiseconds);
        expect(merged.blackClockCentiseconds, base.blackClockCentiseconds);
        expect(merged.whitePlayer.title, isEmpty);
        expect(merged.whitePlayer.rating, 0);
        expect(merged.whitePlayer.fideId, isNull);
        expect(merged.whitePlayer.team, isNull);

        // Once an exact read confirms the row, its clears and zeroes apply.
        final confirmed = mergeLiveGameUpdateWithBase(
          baseGame: base,
          update: update,
          serverConfirmed: true,
        );
        expect(confirmed.pgn, isNull);
        expect(confirmed.fen, isNull);
        expect(confirmed.lastMove, isNull);
        expect(confirmed.lastMoveTime, isNull);
        expect(confirmed.whiteClockSeconds, 0);
        expect(confirmed.blackClockSeconds, 0);
        expect(confirmed.whiteClockCentiseconds, 0);
        expect(confirmed.blackClockCentiseconds, 0);
      },
    );

    test('disabled stream gate returns base game without subscribing', () {
      final repository = _FakeGameStreamRepository(
        const Stream<Map<String, dynamic>?>.empty(),
      );

      final container = ProviderContainer(
        overrides: [gameStreamRepositoryProvider.overrideWithValue(repository)],
      );
      addTearDown(container.dispose);

      container.read(baseGameProvider('game-1').notifier).state = _game(
        id: 'game-1',
        status: GameStatus.ongoing,
        fen: afterE4,
        lastMove: 'e2e4',
      );

      final sub = container.listen(
        scopedLiveGameCardProvider(
          LiveGameWatchParams(
            gameId: 'game-1',
            batchKey: _batchKey(),
            streamEnabled: false,
          ),
        ),
        (_, __) {},
        fireImmediately: true,
      );
      addTearDown(sub.close);

      expect(sub.read()?.fen, afterE4);
      expect(repository.subscribeToGameUpdatesCount, 0);
    });

    test('paused live cards still consume realtime row updates', () async {
      final controller = StreamController<Map<String, dynamic>?>();
      addTearDown(controller.close);
      final repository = _FakeGameStreamRepository(controller.stream);

      final container = ProviderContainer(
        overrides: [gameStreamRepositoryProvider.overrideWithValue(repository)],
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
      container.read(liveGameCardsPauseReasonsProvider.notifier).state = {
        'desktop_scroll',
      };

      final sub = container.listen(
        scopedLiveGameCardProvider(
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

      expect(repository.subscribeToGameUpdatesCount, 0);
      expect(repository.subscribeToBatchUpdatesCount, 1);
      expect(sub.read()?.fen, afterE4E5);
      expect(sub.read()?.lastMove, 'e7e5');
      expect(sub.read()?.whiteClockSeconds, 170);
      expect(sub.read()?.blackClockSeconds, 160);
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
      'an equal initial snapshot stays on the zero-REST fast path',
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

        final current = _game(
          id: 'game-1',
          status: GameStatus.ongoing,
          fen: afterE4E5,
          pgn: pgnAfterE4E5,
          lastMove: 'e7e5',
          lastMoveTime: DateTime.utc(2026, 5, 26, 12, 3),
          whiteClockSeconds: 170,
          blackClockSeconds: 160,
        );
        container.read(baseGameProvider('game-1').notifier).state = current;
        final subscription = container.listen(
          scopedLiveGameCardProvider(
            LiveGameWatchParams(gameId: 'game-1', batchKey: _batchKey()),
          ),
          (_, __) {},
          fireImmediately: true,
        );
        addTearDown(subscription.close);

        controller.add(<String, dynamic>{
          'pgn': pgnAfterE4E5,
          'fen': afterE4E5,
          'last_move': 'e7e5',
          'last_move_time': '2026-05-26T12:03:00Z',
          'last_clock_white': 170,
          'last_clock_black': 160,
          'status': 'live',
        });
        for (var attempt = 0; attempt < 5; attempt++) {
          await container.pump();
          await Future<void>.delayed(Duration.zero);
        }

        expect(subscription.read(), current);
        expect(repository.fetchCurrentLiveGameUpdateCount, 0);
      },
    );

    test(
      'a rejected position applies player and status corrections only after exact confirmation',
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
        );
        final subscription = container.listen(
          scopedLiveGameCardProvider(
            LiveGameWatchParams(gameId: 'game-1', batchKey: _batchKey()),
          ),
          (_, __) {},
          fireImmediately: true,
        );
        addTearDown(subscription.close);

        final correctedRow = <String, dynamic>{
          'pgn': '[Event "Test"]\n\n1. e4 *',
          'fen': afterE4,
          'last_move': 'e2e4',
          'last_move_time': '2026-05-26T12:00:00Z',
          'players': <Object>[
            <String, Object>{'name': 'Corrected White', 'rating': 2750},
            <String, Object>{'name': 'Corrected Black', 'rating': 2740},
          ],
          'status': 'D',
        };
        repository.confirmedUpdate = LiveGameUpdate.fromLegacyMap(
          'game-1',
          correctedRow,
        );
        controller.add(correctedRow);
        for (var attempt = 0; attempt < 5; attempt++) {
          await container.pump();
          await Future<void>.delayed(Duration.zero);
        }

        final rendered = subscription.read();
        expect(rendered?.fen, afterE4);
        expect(rendered?.pgn, '[Event "Test"]\n\n1. e4 *');
        expect(rendered?.lastMove, 'e2e4');
        expect(rendered?.whitePlayer.name, 'Corrected White');
        expect(rendered?.whitePlayer.rating, 2750);
        expect(rendered?.blackPlayer.name, 'Corrected Black');
        expect(rendered?.gameStatus, GameStatus.draw);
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
      'a first reconnect snapshot can apply a server-confirmed takeback',
      () async {
        final controller = StreamController<Map<String, dynamic>?>();
        addTearDown(controller.close);
        final takebackRow = <String, dynamic>{
          'pgn': '[Event "Test"]\n\n1. e4 *',
          'fen': afterE4,
          'last_move': 'e2e4',
          'last_move_time': '2026-05-26T12:00:00Z',
          'last_clock_white': 180,
          'last_clock_black': 180,
          'status': 'live',
        };
        final repository = _FakeGameStreamRepository(
          controller.stream,
          confirmedUpdate: LiveGameUpdate.fromLegacyMap('game-1', takebackRow),
        );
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

        controller.add(takebackRow);
        for (var attempt = 0; attempt < 10; attempt++) {
          await container.pump();
          await Future<void>.delayed(Duration.zero);
          if (subscription.read()?.fen == afterE4) break;
        }

        final rendered = subscription.read();
        expect(rendered?.fen, afterE4);
        expect(rendered?.pgn, '[Event "Test"]\n\n1. e4 *');
        expect(rendered?.lastMove, 'e2e4');
        expect(rendered?.whiteClockSeconds, 180);
        expect(rendered?.blackClockSeconds, 180);
        expect(repository.fetchCurrentLiveGameUpdateCount, 1);
      },
    );

    test(
      'a late regression confirmation cannot overwrite a newer row',
      () async {
        final controller = StreamController<Map<String, dynamic>?>();
        addTearDown(controller.close);
        final confirmation = Completer<LiveGameUpdate?>();
        final repository = _FakeGameStreamRepository(
          controller.stream,
          fetchCurrentOverride: (_) => confirmation.future,
        );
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
        );
        final subscription = container.listen(
          scopedLiveGameCardProvider(
            LiveGameWatchParams(gameId: 'game-1', batchKey: _batchKey()),
          ),
          (_, __) {},
          fireImmediately: true,
        );
        addTearDown(subscription.close);

        const staleTakeback = LiveGameUpdate(
          gameId: 'game-1',
          pgn: '[Event "Test"]\n\n1. e4 *',
          fen: afterE4,
          lastMove: 'e2e4',
          lastMoveTime: '2026-05-26T12:00:00Z',
          status: 'live',
        );
        controller.add(staleTakeback.toLegacyMap());
        for (var attempt = 0; attempt < 5; attempt++) {
          await container.pump();
          await Future<void>.delayed(Duration.zero);
          if (repository.fetchCurrentLiveGameUpdateCount == 1) break;
        }

        controller.add(<String, dynamic>{
          'pgn': '[Event "Test"]\n\n1. e4 e5 2. Nf3 *',
          'fen': afterNf3,
          'last_move': 'g1f3',
          'last_move_time': '2026-05-26T12:04:00Z',
          'status': 'live',
        });
        for (var attempt = 0; attempt < 10; attempt++) {
          await container.pump();
          await Future<void>.delayed(Duration.zero);
          if (subscription.read()?.fen == afterNf3) break;
        }
        expect(subscription.read()?.fen, afterNf3);

        confirmation.complete(staleTakeback);
        for (var attempt = 0; attempt < 10; attempt++) {
          await container.pump();
          await Future<void>.delayed(Duration.zero);
        }

        expect(subscription.read()?.fen, afterNf3);
        expect(container.read(baseGameProvider('game-1'))?.fen, afterNf3);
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

    test('cards without a realtime context do not open per-game channels', () {
      final repository = _FakeGameStreamRepository(
        const Stream<Map<String, dynamic>?>.empty(),
      );

      final container = ProviderContainer(
        overrides: [gameStreamRepositoryProvider.overrideWithValue(repository)],
      );
      addTearDown(container.dispose);

      container.read(baseGameProvider('gamebase-1').notifier).state = _game(
        id: 'gamebase-1',
        source: GameSource.gamebase,
        status: GameStatus.ongoing,
        fen: afterE4,
      );

      final sub = container.listen(
        scopedLiveGameCardProvider(
          const LiveGameWatchParams(gameId: 'gamebase-1'),
        ),
        (_, __) {},
        fireImmediately: true,
      );
      addTearDown(sub.close);

      expect(repository.subscribeToGameUpdatesCount, 0);
      expect(repository.subscribeToBatchUpdatesCount, 0);
      expect(repository.subscribeToRoundUpdatesCount, 0);
      expect(repository.subscribeToTourUpdatesCount, 0);
      expect(sub.read()?.fen, afterE4);
    });

    test('supabase cards without context do not open round-wide channels', () {
      final repository = _FakeGameStreamRepository(
        const Stream<Map<String, dynamic>?>.empty(),
      );

      final container = ProviderContainer(
        overrides: [gameStreamRepositoryProvider.overrideWithValue(repository)],
      );
      addTearDown(container.dispose);

      container.read(baseGameProvider('game-1').notifier).state = _game(
        id: 'game-1',
        status: GameStatus.ongoing,
        fen: afterE4,
      );

      final sub = container.listen(
        scopedLiveGameCardProvider(const LiveGameWatchParams(gameId: 'game-1')),
        (_, __) {},
        fireImmediately: true,
      );
      addTearDown(sub.close);

      expect(repository.subscribeToGameUpdatesCount, 0);
      expect(repository.subscribeToBatchUpdatesCount, 0);
      expect(repository.subscribeToRoundUpdatesCount, 0);
      expect(repository.subscribeToTourUpdatesCount, 0);
      expect(sub.read()?.fen, afterE4);
    });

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

    testWidgets(
      'publishing the displayed row skips a build but updates still render',
      (tester) async {
        final rows = StreamController<Map<String, dynamic>?>.broadcast();
        addTearDown(rows.close);
        final repository = _FakeGameStreamRepository(rows.stream);
        final container = ProviderContainer(
          overrides: [
            gameStreamRepositoryProvider.overrideWithValue(repository),
          ],
        );
        addTearDown(container.dispose);

        final seed = _game(
          id: 'game-1',
          status: GameStatus.ongoing,
          fen: afterE4,
          lastMove: 'e2e4',
          whiteClockSeconds: 150,
          blackClockSeconds: 150,
        );
        final rendered = <GamesTourModel>[];
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: _LiveGameProbe(game: seed, onBuild: rendered.add),
          ),
        );
        await tester.pump();
        await tester.pump();
        expect(container.read(baseGameProvider('game-1')), same(seed));
        expect(rendered.single, same(seed));
        expect(repository.subscribeToBatchUpdatesCount, 1);

        container.read(baseGameProvider('game-1').notifier).state = null;
        await tester.pump();
        await tester.pump();
        expect(container.read(baseGameProvider('game-1')), same(seed));

        Future<void> update(
          String status,
          String fen,
          String lastMove,
          int clock,
        ) async {
          rows.add({
            'fen': fen,
            'last_move': lastMove,
            'last_clock_white': clock,
            'last_clock_black': 145,
            'status': status,
          });
          await tester.pump();
          await tester.pump();
        }

        await update('*', afterE4E5, 'e7e5', 150);
        expect(rendered.last.fen, afterE4E5);
        expect(rendered.last.lastMove, 'e7e5');
        await update('*', afterE4E5, 'e7e5', 140);
        expect(rendered.last.whiteClockSeconds, 140);
        await update('W', afterE4E5, 'e7e5', 140);
        expect(rendered.last.gameStatus, GameStatus.whiteWins);
      },
    );

    testWidgets('each watcher compares the seed with its own fallback', (
      tester,
    ) async {
      final rows = StreamController<Map<String, dynamic>?>.broadcast();
      addTearDown(rows.close);
      final container = ProviderContainer(
        overrides: [
          gameStreamRepositoryProvider.overrideWithValue(
            _FakeGameStreamRepository(rows.stream),
          ),
        ],
      );
      addTearDown(container.dispose);
      final first = _game(
        id: 'game-1',
        status: GameStatus.ongoing,
        fen: afterE4E5,
        lastMove: 'e7e5',
      );
      final second = _game(
        id: 'game-1',
        status: GameStatus.ongoing,
        fen: afterE4,
        lastMove: 'e2e4',
      );
      final a = <GamesTourModel>[];
      final b = <GamesTourModel>[];
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: Column(
            children: [
              _LiveGameProbe(game: first, onBuild: a.add),
              _LiveGameProbe(game: second, onBuild: b.add),
            ],
          ),
        ),
      );
      await tester.pump();
      await tester.pump();
      expect(a, [first]);
      expect(b, [second, first]);
    });

    testWidgets(
      'parent rebuilds cannot overwrite newer streamed clocks at the same ply',
      (tester) async {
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

        final moveTime = DateTime.utc(2026, 4, 29, 12);
        final parentGame = _game(
          id: 'game-1',
          status: GameStatus.ongoing,
          fen: afterE4E5,
          pgn: pgnAfterE4E5,
          lastMove: 'e7e5',
          lastMoveTime: moveTime,
          whiteClockSeconds: 120,
          blackClockSeconds: 130,
        );

        GamesTourModel? renderedGame;
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: _LiveGameProbe(
              game: parentGame,
              onBuild: (game) => renderedGame = game,
            ),
          ),
        );
        await tester.pump();

        controller.add({
          'fen': afterE4E5,
          'pgn': pgnAfterE4E5,
          'last_move': 'e7e5',
          'last_move_time': moveTime.toIso8601String(),
          'last_clock_white': 100,
          'last_clock_black': 110,
          'status': '*',
        });
        await tester.pump();
        await tester.pump();

        expect(renderedGame?.whiteClockSeconds, 100);
        expect(renderedGame?.blackClockSeconds, 110);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: _LiveGameProbe(
              game: parentGame,
              onBuild: (game) => renderedGame = game,
            ),
          ),
        );
        await tester.pump();

        expect(renderedGame?.whiteClockSeconds, 100);
        expect(renderedGame?.blackClockSeconds, 110);
        expect(
          container.read(baseGameProvider('game-1'))?.whiteClockSeconds,
          100,
        );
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

    test('a game that was cleared or left the round leaves its card', () {
      fakeAsync((async) {
        const cleared = LiveGameUpdate(gameId: 'g', status: '*');
        var table = {'g': row(4), 'x': row(4, id: 'x')};
        final rows = LiveRoundRows((_) async => (at: null, rows: table));
        LiveRoundRow? held;
        rows.watch('r', 'g', (row) => held = row);
        void read() => async.elapse(const Duration(seconds: 4));
        read();
        expect(rows.showsPosition('g'), isTrue);
        table = {'g': cleared, 'x': row(4, id: 'x')};
        async.elapse(const Duration(seconds: 10));
        final shown = mergeLiveRoundRow(fed(3), held!);
        expect((shown.fen, shown.pgn, shown.lastMove), (null, null, null));
        expect(rows.showsPosition('g'), isFalse);
        // What is played after that counts, from the feed and from the table.
        final next = fed(5);
        expect(mergeLiveRoundRow(next, held!), same(next));
        table = {'g': row(1), 'x': row(4, id: 'x')};
        read();
        expect(held!.row, row(1));
        // Out of the round: gone after two reads, and nobody asks for it.
        table = {'x': row(4, id: 'x')};
        async.elapse(const Duration(seconds: 10));
        expect(held, isNull);
        expect(rows.covers('g'), isTrue);
        rows.dispose();
      }, initialTime: movedAt(4));
    });

    test('a computer clock that is hours off changes nothing', () {
      fakeAsync((async) {
        var asked = 0;
        final rows = LiveRoundRows((_) async {
          asked++;
          return (at: movedAt(4 + asked), rows: {'g': row(4)});
        });
        rows.watch('r', 'g', (_) {});
        async.elapse(const Duration(minutes: 1));
        expect(asked, inInclusiveRange(18, 22));
        rows.dispose();
      }, initialTime: movedAt(4).subtract(const Duration(hours: 9)));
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

    test('pairings without a position are a round that has yet to begin', () {
      fakeAsync((async) {
        var asked = 0;
        var table = const LiveGameUpdate(gameId: 'g', status: '*');
        final rows = LiveRoundRows((_) async {
          asked++;
          return (at: null, rows: {'g': table});
        });
        LiveRoundRow? held;
        rows.watch('r', 'g', (row) => held = row);
        async.elapse(const Duration(minutes: 2));
        expect(asked, inInclusiveRange(10, 15));
        expect(rows.covers('g'), isTrue);
        table = row(1);
        async.elapse(const Duration(seconds: 12));
        expect(held!.row, table);
        rows.dispose();
      }, initialTime: start);
    });

    testWidgets('the end stays on a card the list has called finished', (
      tester,
    ) async {
      // The games are of a fixed day, and a round nobody has played in for
      // hours is hardly asked about any more.
      final began = tester.binding.clock.now();
      final onTheDay = Clock(
        () => movedAt(4).add(tester.binding.clock.now().difference(began)),
      );
      await withClock(onTheDay, () async {
        var table = row(4);
        final rows = LiveRoundRows((_) async => (at: null, rows: {'g': table}));
        var listFinished = false;
        late StateSetter rebuild;
        late GamesTourModel shown;
        await tester.pumpWidget(
          ProviderScope(
            overrides: [liveRoundRowsProvider.overrideWithValue(rows)],
            child: StatefulBuilder(
              builder: (_, setState) {
                rebuild = setState;
                return Consumer(
                  builder: (_, ref, _) {
                    shown = withLiveRoundRow(
                      ref,
                      fed(2),
                      batchKey: LiveGamesBatchKey(
                        scopeId: 's',
                        gameIds: const ['g'],
                      ),
                      streamEnabled: !listFinished,
                      active: true,
                    );
                    return const SizedBox.shrink();
                  },
                );
              },
            ),
          ),
        );
        await tester.pump(const Duration(seconds: 1));
        await tester.pump();
        expect(shown.fen, after(4).fen);
        rebuild(() => listFinished = true);
        await tester.pump();
        expect(shown.fen, after(4).fen);
        table = row(6, status: '0-1');
        await tester.pump(const Duration(seconds: 4));
        await tester.pump();
        expect(
          (shown.fen, shown.gameStatus),
          (after(6).fen, GameStatus.blackWins),
        );
        await tester.pumpWidget(const SizedBox.shrink());
        rows.dispose();
      });
    });

    test('the body of the endpoint, and its off switch', () {
      expect(parseLiveRound('{"off":true}'), isNull);
      final answer =
          parseLiveRound(
            '{"at":1798555259564,"games":[{"id":"a","board_nr":1,"fen":null,'
            '"last_move":null,"last_move_time":null,"last_clock_white":5430,'
            '"last_clock_black":5430,"status":"*"}]}',
          )!;
      expect(answer.at!.isUtc, isTrue);
      expect(answer.rows['a']!.lastClockWhite, 5430);
    });

    test('a round that cannot be read is asked less and less', () {
      fakeAsync((async) {
        var asked = 0;
        final rows = LiveRoundRows((_) async {
          asked++;
          throw Exception('down');
        });
        rows.watch('r', 'g', (_) {});
        async.elapse(const Duration(minutes: 5));
        expect(asked, inInclusiveRange(8, 16));
        rows.dispose();
      }, initialTime: start);
    });
  });

  group('shouldReplaceBaseGame', () {
    const fen = 'rnbqkbnr/pppppppp/8/8/4P3/8/PPPP1PPP/RNBQKBNR b KQkq - 0 1';
    const afterE4E5 =
        'rnbqkbnr/pppp1ppp/8/4p3/4P3/8/PPPP1PPP/RNBQKBNR w KQkq - 0 2';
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

    test('seeds when nothing is stored yet', () {
      expect(shouldReplaceBaseGame(null, at(t0)), isTrue);
    });

    test('rejects an identical snapshot', () {
      final g = at(t0);
      expect(shouldReplaceBaseGame(g, g), isFalse);
    });

    test('rejects a staler REST read (older move time)', () {
      // getGameById() lagging the realtime stream must not clobber the board.
      expect(shouldReplaceBaseGame(at(t1), at(t0)), isFalse);
    });

    test('accepts a fresher snapshot (newer move time)', () {
      expect(shouldReplaceBaseGame(at(t0), at(t1)), isTrue);
    });

    test('accepts newer clocks at the same ply', () {
      expect(
        shouldReplaceBaseGame(at(t0, white: 120), at(t0, white: 100)),
        isTrue,
      );
    });

    test('requires exact confirmation for player-only corrections', () {
      final current = at(t0);
      final corrected = current.copyWith(
        whitePlayer: current.whitePlayer.copyWith(rating: 2712),
      );

      expect(shouldReplaceBaseGame(current, corrected), isFalse);
    });

    test(
      'navigation keeps a newer streamed card over an older fetched row',
      () {
        final current = _game(
          id: 'game-1',
          status: GameStatus.ongoing,
          fen: afterE4E5,
          pgn: '[Event "Test"]\n\n1. e4 e5 *',
          lastMove: 'e7e5',
          lastMoveTime: t1,
        );
        final fetched = _game(
          id: 'game-1',
          status: GameStatus.ongoing,
          fen: fen,
          pgn: '[Event "Test"]\n\n1. e4 *',
          lastMove: 'e2e4',
          lastMoveTime: t0,
        );

        final selected = selectFreshestNavigationGame(
          current: current,
          incoming: fetched,
        );

        expect(selected, same(current));
      },
    );

    test('navigation accepts a richer PGN at the same live position', () {
      final current = _game(
        id: 'game-1',
        status: GameStatus.ongoing,
        fen: afterE4E5,
        pgn: '1. e4 e5 *',
        lastMove: 'e7e5',
        lastMoveTime: t1,
      );
      final fetched = _game(
        id: 'game-1',
        status: GameStatus.ongoing,
        fen: afterE4E5,
        pgn: '''
[Event "Test"]
[White "White"]
[Black "Black"]

1. e4 e5 *
''',
        lastMove: 'e7e5',
        lastMoveTime: t1,
      );

      final selected = selectFreshestNavigationGame(
        current: current,
        incoming: fetched,
      );

      expect(selected, same(fetched));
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
