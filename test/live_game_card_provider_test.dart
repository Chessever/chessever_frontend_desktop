import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:chessever/desktop/services/direct_broadcast_reconciler.dart';
import 'package:chessever/desktop/services/direct_broadcast_stream.dart';
import 'package:chessever/desktop/services/direct_broadcast_transport.dart';

import 'package:chessever/providers/live_stream_lifecycle_provider.dart';
import 'package:chessever/repository/supabase/game/game_stream_repository.dart';
import 'package:chessever/repository/supabase/game/games.dart';
import 'package:chessever/screens/chessboard/provider/game_pgn_stream_provider.dart';
import 'package:chessever/screens/chessboard/provider/live_feed_catch_up.dart';
import 'package:chessever/screens/chessboard/provider/live_row_check.dart';
import 'package:chessever/screens/tour_detail/games_tour/providers/games_tour_provider.dart';
import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever/screens/tour_detail/games_tour/utils/live_game_position_resolver.dart';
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

/// A direct line that can be cut.
class _CutLine implements DirectBroadcastTransport {
  bool up = true;
  StreamController<String>? lines;

  @override
  Future<DirectBroadcastStreamConnection> open(
    Uri uri, {
    Duration connectTimeout = Duration.zero,
  }) async {
    if (!up) throw const DirectBroadcastHttpException(502);
    return _CutConnection(lines = StreamController<String>());
  }

  @override
  Future<bool> postViewport(
    Uri uri, {
    required String streamId,
    required String? boards,
    Duration timeout = Duration.zero,
  }) async => true;
}

class _CutConnection implements DirectBroadcastStreamConnection {
  _CutConnection(this._lines);
  final StreamController<String> _lines;
  @override
  Stream<String> get lines => _lines.stream;
  @override
  Future<void> close() async {}
}

/// The live feed and the table behind it, for one game.
class _FeedAndTable extends GameStreamRepository {
  final feed = StreamController<Map<String, LiveGameUpdate>>.broadcast();
  LiveGameUpdate? table;
  int reads = 0;

  @override
  Stream<Map<String, LiveGameUpdate>> subscribeToLiveGameUpdatesBatch(
    List<String> gameIds,
  ) => feed.stream;

  @override
  Future<LiveGameUpdate?> fetchCurrentLiveGameUpdate(String gameId) async {
    reads++;
    return table;
  }
}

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

    test('games that began at different moments are soon asked for together', () {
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
    });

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
            question.answer.then(
              (_) => answers[id] = (answers[id] ?? 0) + 1,
            );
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

    test('is asked about at once, also after an outage, never while hidden', () {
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
    });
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

  group('direct broadcast stream client and card integration', () {
    const startFen =
        'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1';
    const fenAfterE4 =
        'rnbqkbnr/pppppppp/8/8/4P3/8/PPPP1PPP/RNBQKBNR b KQkq - 0 1';
    const fenAfterE4E5 =
        'rnbqkbnr/pppp1ppp/8/4p3/4P3/8/PPPP1PPP/RNBQKBNR w KQkq - 0 2';
    const fenAfterNf3 =
        'rnbqkbnr/pppp1ppp/8/4p3/4P3/5N2/PPPP1PPP/RNBQKB1R b KQkq - 1 2';
    const fenAfterNc6 =
        'r1bqkbnr/pppp1ppp/2n5/4p3/4P3/5N2/PPPP1PPP/RNBQKB1R w KQkq - 2 3';

    test('parses hello, snapshot, delta, ping, bye and rejects malformed lines', () {
      expect(parseDirectBroadcastFrame('   '), isNull);

      final hello =
          parseDirectBroadcastFrame(
                jsonEncode(<String, Object?>{
                  't': 'hello',
                  'round': 'r1',
                  'v': 7,
                  'boards': 12,
                  'heartbeat': 30000,
                  'resumed': true,
                  'streamId': 'sid-1',
                  'epoch': 3,
                  'viewport': 4,
                  'clamped': false,
                  'missing': 0,
                  'maxViewport': 250,
                }),
              )
              as DirectHelloFrame;
      expect(hello.roundId, 'r1');
      expect(hello.version, 7);
      expect(hello.resumed, isTrue);
      expect(hello.streamId, 'sid-1');
      expect(hello.epoch, 3);

      final snap =
          parseDirectBroadcastFrame(
                jsonEncode(<String, Object?>{
                  't': 'snapshot',
                  'v': 10,
                  'b': <Object?>[
                    <String, Object?>{
                      'id': 'g1',
                      'ply': 2,
                      'n': 1,
                      'fen': fenAfterE4E5,
                      'lm': 'e7e5',
                      'st': '*',
                      'cw': 170,
                      'cb': 165,
                      'mt': 1700000000500,
                      'w': 'White Name',
                      'bl': 'Black Name',
                      'corrected': false,
                    },
                  ],
                }),
              )
              as DirectSnapshotFrame;
      expect(snap.boards, hasLength(1));
      final snapUpdate = snap.boards.single.toLiveGameUpdate(
        isSnapshot: true,
        isCorrection: false,
      );
      expect(snapUpdate.isFullRow, isFalse);
      expect(snapUpdate.isDirectStream, isTrue);
      expect(snapUpdate.isDirectSnapshot, isTrue);
      expect(snapUpdate.directPly, 2);
      expect(snapUpdate.lastMove, 'e7e5');
      expect(snapUpdate.lastClockWhite, 170);
      expect(snapUpdate.lastClockBlack, 165);

      // Absent lm/mt must NOT clear; explicit null lm/mt MUST clear.
      final delta =
          parseDirectBroadcastFrame(
                jsonEncode(<String, Object?>{
                  't': 'd',
                  'v': 11,
                  'b': <Object?>[
                    <String, Object?>{
                      'id': 'g1',
                      'ply': 2,
                      'st': '1-0',
                      'details': <String, Object?>{
                        'players': <Object?>[
                          <String, Object?>{'name': 'Alice', 'rating': 2700},
                          <String, Object?>{'name': 'Bob', 'rating': 2690},
                        ],
                      },
                    },
                    <String, Object?>{
                      'id': 'g2',
                      'ply': 0,
                      'fen': startFen,
                      'lm': null,
                      'mt': null,
                      'corrected': true,
                    },
                  ],
                }),
              )
              as DirectDeltaFrame;
      final omitted = delta.boards[0].toLiveGameUpdate(
        isSnapshot: false,
        isCorrection: false,
      );
      expect(omitted.clearLastMove, isFalse);
      expect(omitted.clearMoveTime, isFalse);
      expect(omitted.players, isA<List>());

      final cleared = delta.boards[1].toLiveGameUpdate(
        isSnapshot: false,
        isCorrection: true,
      );
      expect(cleared.clearLastMove, isTrue);
      expect(cleared.clearMoveTime, isTrue);
      expect(cleared.isDirectCorrection, isTrue);

      expect(
        parseDirectBroadcastFrame('{"t":"ping","v":12,"at":1700000001000}'),
        isA<DirectPingFrame>(),
      );
      expect(
        parseDirectBroadcastFrame('{"t":"bye","reason":"shutdown"}'),
        isA<DirectByeFrame>(),
      );
      expect(
        () => parseDirectBroadcastFrame('{not-json'),
        throwsA(isA<FormatException>()),
      );
      expect(
        parseDirectBroadcastFrame('{"t":"unknown"}'),
        isNull,
      );
    });

    test('decodes lines split mid-line and mid-UTF-8 character', () async {
      final line1 = '{"t":"hello","round":"r1","streamId":"s","epoch":1}\n';
      final line2 = '{"t":"d","v":1,"b":[],"w":"Müller"}\n';
      final bytes1 = utf8.encode(line1);
      final bytes2 = utf8.encode(line2);
      final splitAt = bytes2.indexOf(0xC3) + 1;
      final controller = StreamController<List<int>>();
      final decodedFuture = decodeDirectBroadcastLines(controller.stream).toList();
      controller.add([...bytes1, ...bytes2.sublist(0, splitAt)]);
      controller.add(bytes2.sublist(splitAt));
      await controller.close();
      final lines = await decodedFuture;
      expect(lines, [line1.trim(), line2.trim()]);
      expect(lines[1], contains('Müller'));
    });

    test('encodes viewport board ranges and caps at 250', () {
      expect(encodeDirectBoardRanges([3, 1, 2, 0, -4, 5, 6, 7, 10, 2]), '1-3,5-7,10');
      expect(encodeDirectBoardRanges([0, -1]), isNull);
      final many = List<int>.generate(260, (i) => i + 1);
      expect(encodeDirectBoardRanges(many), '1-250');
    });

    test('skips non-chessever_direct rounds completely', () {
      fakeAsync((async) {
        final transport = _FakeDirectTransport();
        final hub = DirectBroadcastStreamHub(
          transport: transport,
          eligibility: DirectBroadcastEligibility(
            resolver: (_, __) async => false,
          ),
          random: Random(0),
        );
        addTearDown(hub.dispose);

        final sub = hub.subscribeRound(
          roundId: 'lichess-round',
          tourId: 't1',
          boardNrs: {1, 2},
          gameIds: {'g1', 'g2'},
          onDelta: (_) {},
        );
        addTearDown(sub.cancel);
        async.flushMicrotasks();

        expect(transport.openedUris, isEmpty);
        expect(hub.isGameStreamAlive('g1'), isFalse);
      });
    });

    test('handles 404 permanently and 503 with overload backoff floor', () {
      fakeAsync((async) {
        final transport = _FakeDirectTransport();
        transport.onOpen = (uri) async {
          if (uri.path.endsWith('/gone-round')) {
            throw const DirectBroadcastHttpException(404);
          }
          if (transport.openedUris.where((u) => u.path.endsWith('/busy-round')).length == 1) {
            throw const DirectBroadcastHttpException(503);
          }
          return transport.addConnection();
        };
        final hub = DirectBroadcastStreamHub(
          transport: transport,
          eligibility: DirectBroadcastEligibility(resolver: (_, __) async => true),
          random: Random(1),
        );
        addTearDown(hub.dispose);

        final gone = hub.subscribeRound(
          roundId: 'gone-round',
          boardNrs: {1},
          gameIds: {'g-gone'},
          onDelta: (_) {},
        );
        final busy = hub.subscribeRound(
          roundId: 'busy-round',
          boardNrs: {1},
          gameIds: {'g-busy'},
          onDelta: (_) {},
        );
        addTearDown(gone.cancel);
        addTearDown(busy.cancel);
        async.flushMicrotasks();

        expect(transport.openedUris.where((u) => u.path.endsWith('/gone-round')), hasLength(1));
        expect(transport.openedUris.where((u) => u.path.endsWith('/busy-round')), hasLength(1));

        // 503 overload floor is >= 4 s; gone round stays permanently disabled.
        async.elapse(const Duration(seconds: 3));
        expect(transport.openedUris.where((u) => u.path.endsWith('/busy-round')), hasLength(1));
        async.elapse(const Duration(seconds: 5));
        expect(transport.openedUris.where((u) => u.path.endsWith('/busy-round')), hasLength(2));
        expect(transport.openedUris.where((u) => u.path.endsWith('/gone-round')), hasLength(1));
      });
    });

    test('handles bye, broken line, silence timeout, lifecycle hide, off-switch and 3-stream cap', () {
      fakeAsync((async) {
        final transport = _FakeDirectTransport();
        final hub = DirectBroadcastStreamHub(
          transport: transport,
          eligibility: DirectBroadcastEligibility(resolver: (_, __) async => true),
          random: Random(0),
        );
        addTearDown(hub.dispose);

        final s1 = hub.subscribeRound(roundId: 'r1', boardNrs: {1}, gameIds: {'g1'}, onDelta: (_) {});
        final s2 = hub.subscribeRound(roundId: 'r2', boardNrs: {1}, gameIds: {'g2'}, onDelta: (_) {});
        final s3 = hub.subscribeRound(roundId: 'r3', boardNrs: {1}, gameIds: {'g3'}, onDelta: (_) {});
        final s4 = hub.subscribeRound(roundId: 'r4', boardNrs: {1}, gameIds: {'g4'}, onDelta: (_) {});
        addTearDown(s1.cancel);
        addTearDown(s2.cancel);
        addTearDown(s3.cancel);
        addTearDown(s4.cancel);
        async.flushMicrotasks();

        // 3-stream cap: most recent 3 rounds stay open (r2, r3, r4); r1 is closed.
        expect(transport.connections.where((c) => !c.closed), hasLength(3));
        expect(transport.connections.first.closed, isTrue);
        expect(hub.isGameStreamAlive('g1'), isFalse);
        final conn4 = transport.connections.last;
        conn4.emitHello(roundId: 'r4', epoch: 1);
        conn4.emitSnapshot(version: 1, boards: [{'id': 'g4', 'ply': 1, 'n': 1, 'fen': fenAfterE4}]);
        async.flushMicrotasks();
        expect(hub.isGameStreamAlive('g4'), isTrue);

        // Broken NDJSON line drops connection and reconnects with backoff.
        final opensBeforeBroken = transport.openedUris.length;
        conn4.emitLine('{broken');
        async.flushMicrotasks();
        expect(hub.isGameStreamAlive('g4'), isFalse);
        async.elapse(const Duration(seconds: 2));
        expect(transport.openedUris.length, greaterThan(opensBeforeBroken));

        // Bye frame drops connection and marks game not alive.
        final afterBrokenConn = transport.connections.last;
        afterBrokenConn.emitHello(roundId: 'r4', epoch: 1);
        afterBrokenConn.emitSnapshot(version: 2, boards: [{'id': 'g4', 'ply': 1, 'n': 1, 'fen': fenAfterE4}]);
        async.flushMicrotasks();
        expect(hub.isGameStreamAlive('g4'), isTrue);
        afterBrokenConn.emitLine('{"t":"bye","reason":"restart"}');
        async.flushMicrotasks();
        expect(hub.isGameStreamAlive('g4'), isFalse);
        // Fault G2: backoff does not reset on hello before 30 s alive.
        async.elapse(const Duration(seconds: 4));

        // 45 s silence marks dead and reconnects.
        final silentConn = transport.connections.last;
        silentConn.emitHello(roundId: 'r4', epoch: 1);
        silentConn.emitSnapshot(version: 3, boards: [{'id': 'g4', 'ply': 1, 'n': 1, 'fen': fenAfterE4}]);
        async.flushMicrotasks();
        expect(hub.isGameStreamAlive('g4'), isTrue);
        async.elapse(const Duration(seconds: 46));
        expect(hub.isGameStreamAlive('g4'), isFalse);
        async.elapse(const Duration(seconds: 6));

        // Hidden lifecycle closes all streams; resume reopens them.
        final activeConn = transport.connections.last;
        activeConn.emitHello(roundId: 'r4', epoch: 1);
        activeConn.emitSnapshot(version: 4, boards: [{'id': 'g4', 'ply': 1, 'n': 1, 'fen': fenAfterE4}]);
        async.flushMicrotasks();
        expect(hub.isGameStreamAlive('g4'), isTrue);
        hub.setLifecycleActive(false);
        expect(hub.isGameStreamAlive('g4'), isFalse);
        final opensWhileHidden = transport.openedUris.length;
        hub.setLifecycleActive(true);
        async.flushMicrotasks();
        expect(transport.openedUris.length, greaterThan(opensWhileHidden));

        // Remote off-switch closes all streams immediately.
        final reopenConn = transport.connections.last;
        reopenConn.emitHello(roundId: 'r4', epoch: 1);
        reopenConn.emitSnapshot(version: 5, boards: [{'id': 'g4', 'ply': 1, 'n': 1, 'fen': fenAfterE4}]);
        async.flushMicrotasks();
        expect(hub.isGameStreamAlive('g4'), isTrue);
        hub.setEnabled(false);
        expect(hub.isGameStreamAlive('g4'), isFalse);
      });
    });

    test('empty or partial snapshot keeps missing boards uncovered and retries without since', () {
      fakeAsync((async) {
        final transport = _FakeDirectTransport();
        final hub = DirectBroadcastStreamHub(
          transport: transport,
          eligibility: DirectBroadcastEligibility(resolver: (_, __) async => true),
          random: Random(0),
        );
        addTearDown(hub.dispose);

        final sub = hub.subscribeRound(
          roundId: 'r1',
          boardNrs: {1, 2},
          gameIds: {'g1', 'g2'},
          onDelta: (_) {},
        );
        addTearDown(sub.cancel);
        async.flushMicrotasks();

        // Server bug #1: empty snapshot after restart.
        final first = transport.connections.single;
        first.emitHello(roundId: 'r1', epoch: 1, version: 5);
        first.emitSnapshot(version: 5, boards: const []);
        async.flushMicrotasks();
        expect(hub.isGameStreamAlive('g1'), isFalse);
        expect(hub.isGameStreamAlive('g2'), isFalse);

        // Wait for jittered retry: reconnects without ?since=.
        async.elapse(const Duration(seconds: 13));
        expect(transport.openedUris, hasLength(2));
        expect(transport.openedUris[1].queryParameters.containsKey('since'), isFalse);

        // Partial snapshot delivers g1 only; g2 stays uncovered on Supabase.
        final second = transport.connections[1];
        second.emitHello(roundId: 'r1', epoch: 1, version: 6);
        second.emitSnapshot(
          version: 6,
          boards: [{'id': 'g1', 'ply': 1, 'n': 1, 'fen': fenAfterE4}],
        );
        async.flushMicrotasks();
        expect(hub.isGameStreamAlive('g1'), isTrue);
        expect(hub.isGameStreamAlive('g2'), isFalse);

        // Next jittered retry fetches g2 as well without ?since=.
        async.elapse(const Duration(seconds: 25));
        expect(transport.openedUris, hasLength(3));
        expect(transport.openedUris[2].queryParameters.containsKey('since'), isFalse);
        final third = transport.connections[2];
        third.emitHello(roundId: 'r1', epoch: 1, version: 7);
        third.emitSnapshot(
          version: 7,
          boards: [
            {'id': 'g1', 'ply': 1, 'n': 1, 'fen': fenAfterE4},
            {'id': 'g2', 'ply': 2, 'n': 2, 'fen': fenAfterE4E5},
          ],
        );
        async.flushMicrotasks();
        expect(hub.isGameStreamAlive('g1'), isTrue);
        expect(hub.isGameStreamAlive('g2'), isTrue);
      });
    });

    test('changed epoch on ?since= resume drops since and requests a full snapshot', () {
      fakeAsync((async) {
        final transport = _FakeDirectTransport();
        final hub = DirectBroadcastStreamHub(
          transport: transport,
          eligibility: DirectBroadcastEligibility(resolver: (_, __) async => true),
          random: Random(0),
        );
        addTearDown(hub.dispose);

        final received = <LiveGameUpdate>[];
        final sub = hub.subscribeRound(
          roundId: 'r1',
          boardNrs: {1},
          gameIds: {'g1'},
          onDelta: received.add,
        );
        addTearDown(sub.cancel);
        async.flushMicrotasks();

        final first = transport.connections.first;
        first.emitHello(roundId: 'r1', epoch: 10, version: 42);
        first.emitSnapshot(
          version: 42,
          boards: [{'id': 'g1', 'ply': 2, 'n': 1, 'fen': fenAfterE4E5}],
        );
        async.flushMicrotasks();
        expect(hub.isGameStreamAlive('g1'), isTrue);

        // Drop and reconnect with ?since=42&epoch=10 (Point 2).
        first.emitLine('{"t":"bye","reason":"restart"}');
        async.flushMicrotasks();
        async.elapse(const Duration(seconds: 2));
        expect(transport.openedUris, hasLength(2));
        expect(transport.openedUris[1].queryParameters['since'], '42');
        expect(transport.openedUris[1].queryParameters['epoch'], '10');

        // Server bug #2: old server restarted with new epoch 11 and resumed: true.
        final resumed = transport.connections[1];
        resumed.emitHello(roundId: 'r1', epoch: 11, version: 3, resumed: true);
        async.flushMicrotasks();

        // Client immediately reopens WITHOUT ?since= or &epoch= for full snapshot.
        expect(transport.openedUris, hasLength(3));
        expect(transport.openedUris[2].queryParameters.containsKey('since'), isFalse);
        expect(transport.openedUris[2].queryParameters.containsKey('epoch'), isFalse);
        expect(hub.isGameStreamAlive('g1'), isFalse);

        final full = transport.connections[2];
        full.emitHello(roundId: 'r1', epoch: 11, version: 3, resumed: false);
        full.emitSnapshot(
          version: 3,
          boards: [{'id': 'g1', 'ply': 3, 'n': 1, 'fen': fenAfterNf3}],
        );
        async.flushMicrotasks();
        expect(hub.isGameStreamAlive('g1'), isTrue);
        expect(received.last.directPly, 3);

        // Server PR #108 refusing resume (`resumed: false` on changed epoch)
        // accepts full snapshot on the same connection without an extra open.
        full.emitLine('{"t":"bye","reason":"restart2"}');
        async.flushMicrotasks();
        async.elapse(const Duration(seconds: 4));
        expect(transport.openedUris, hasLength(4));
        expect(transport.openedUris[3].queryParameters['since'], '3');
        expect(transport.openedUris[3].queryParameters['epoch'], '11');
        final refused = transport.connections[3];
        refused.emitHello(roundId: 'r1', epoch: 12, version: 1, resumed: false);
        refused.emitSnapshot(
          version: 1,
          boards: [{'id': 'g1', 'ply': 4, 'n': 1, 'fen': fenAfterNc6}],
        );
        async.flushMicrotasks();
        expect(transport.openedUris, hasLength(4));
        expect(hub.isGameStreamAlive('g1'), isTrue);
        expect(received.last.directPly, 4);
      });
    });

    test('enforces Rule 3 takeback guards for same epoch, corrected, and post-reconnect d vs snapshot', () {
      fakeAsync((async) {
        final transport = _FakeDirectTransport();
        final hub = DirectBroadcastStreamHub(
          transport: transport,
          eligibility: DirectBroadcastEligibility(resolver: (_, __) async => true),
          random: Random(0),
        );
        addTearDown(hub.dispose);

        final received = <LiveGameUpdate>[];
        final sub = hub.subscribeRound(
          roundId: 'r1',
          boardNrs: {1},
          gameIds: {'g1'},
          onDelta: received.add,
        );
        addTearDown(sub.cancel);
        async.flushMicrotasks();

        final c1 = transport.connections.first;
        c1.emitHello(roundId: 'r1', epoch: 1, version: 10);
        c1.emitSnapshot(
          version: 10,
          boards: [{'id': 'g1', 'ply': 4, 'n': 1, 'fen': fenAfterNc6}],
        );
        async.flushMicrotasks();

        // Same epoch + higher v -> real takeback.
        c1.emitDelta(
          version: 11,
          boards: [{'id': 'g1', 'ply': 3, 'n': 1, 'fen': fenAfterNf3, 'lm': 'g1f3'}],
        );
        async.flushMicrotasks();
        expect(received.last.directPly, 3);
        expect(received.last.isDirectCorrection, isTrue);

        // Explicit corrected flag applies as correction.
        c1.emitDelta(
          version: 12,
          boards: [{'id': 'g1', 'ply': 2, 'n': 1, 'fen': fenAfterE4E5, 'corrected': true}],
        );
        async.flushMicrotasks();
        expect(received.last.directPly, 2);
        expect(received.last.isDirectCorrection, isTrue);

        // Advance to ply 4, reconnect, then send lower ply via ordinary `d`
        // BEFORE a snapshot: MUST be ignored.
        c1.emitDelta(
          version: 13,
          boards: [{'id': 'g1', 'ply': 4, 'n': 1, 'fen': fenAfterNc6}],
        );
        async.flushMicrotasks();
        c1.emitLine('{"t":"bye","reason":"bounce"}');
        async.flushMicrotasks();
        async.elapse(const Duration(seconds: 2));

        final c2 = transport.connections.last;
        c2.emitHello(roundId: 'r1', epoch: 1, version: 14, resumed: false);
        final countBefore = received.length;
        c2.emitDelta(
          version: 14,
          boards: [{'id': 'g1', 'ply': 2, 'n': 1, 'fen': fenAfterE4E5}],
        );
        async.flushMicrotasks();
        expect(received.length, countBefore);

        // Lower ply delivered via `snapshot` after reconnect IS real.
        c2.emitSnapshot(
          version: 15,
          boards: [{'id': 'g1', 'ply': 2, 'n': 1, 'fen': fenAfterE4E5}],
        );
        async.flushMicrotasks();
        expect(received.length, countBefore + 1);
        expect(received.last.directPly, 2);
        expect(received.last.isDirectCorrection, isTrue);
      });
    });

    test('card stays ahead at zero REST cost when DB sends older rows then catches up with PGN and players', () async {
      final dbController = StreamController<Map<String, LiveGameUpdate>>();
      addTearDown(dbController.close);
      final transport = _FakeDirectTransport();
      final repo = _CountingBatchGameStreamRepository(dbController.stream);
      final hub = DirectBroadcastStreamHub(
        transport: transport,
        eligibility: DirectBroadcastEligibility(resolver: (_, __) async => true),
        random: Random(0),
      );
      addTearDown(hub.dispose);

      final container = ProviderContainer(
        overrides: [
          gameStreamRepositoryProvider.overrideWithValue(repo),
          directBroadcastStreamHubProvider.overrideWithValue(hub),
        ],
      );
      addTearDown(container.dispose);

      final moveTimeMs = DateTime.utc(2026, 12, 29, 12, 0, 0, 500);
      final moveTimeMicros = DateTime.utc(2026, 12, 29, 12, 0, 0, 500, 123);
      final base = _directCardGame(
        id: 'g1',
        boardNr: 1,
        fen: fenAfterE4,
        pgn: '1. e4 *',
        lastMove: 'e2e4',
        lastMoveTime: moveTimeMs.subtract(const Duration(seconds: 10)),
      );
      container.read(baseGameProvider('g1').notifier).state = base;

      final key = LiveGamesBatchKey(scopeId: 'test', gameIds: const ['g1']);
      final params = LiveGameWatchParams(gameId: 'g1', batchKey: key);
      final cardSub = container.listen(
        scopedLiveGameCardProvider(params),
        (_, __) {},
        fireImmediately: true,
      );
      addTearDown(cardSub.close);
      await Future<void>.delayed(Duration.zero);

      final conn = transport.connections.single;
      conn.emitHello(roundId: 'round-1', epoch: 1, version: 10);
      conn.emitSnapshot(
        version: 10,
        boards: [
          {
            'id': 'g1',
            'ply': 3,
            'n': 1,
            'fen': fenAfterNf3,
            'lm': 'g1f3',
            'st': '*',
            'cw': 150,
            'cb': 160,
            'mt': moveTimeMs.millisecondsSinceEpoch,
          },
        ],
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));
      final atPly3 = container.read(scopedLiveGameCardProvider(params))!;
      expect(atPly3.lastMove, 'g1f3');
      expect(atPly3.whiteClockSeconds, 150);
      expect(atPly3.whiteClockCentiseconds, 15000);

      // DB lags at ply 1 and ply 2: card stays at ply 3 with ZERO REST reads.
      dbController.add({
        'g1': LiveGameUpdate(
          gameId: 'g1',
          pgn: '1. e4 *',
          fen: fenAfterE4,
          lastMove: 'e2e4',
          lastMoveTime: moveTimeMs.subtract(const Duration(seconds: 10)).toIso8601String(),
          status: '*',
          isFullRow: true,
        ),
      });
      await Future<void>.delayed(const Duration(milliseconds: 20));
      dbController.add({
        'g1': LiveGameUpdate(
          gameId: 'g1',
          pgn: '1. e4 e5 *',
          fen: fenAfterE4E5,
          lastMove: 'e7e5',
          lastMoveTime: moveTimeMs.subtract(const Duration(seconds: 5)).toIso8601String(),
          status: '*',
          isFullRow: true,
        ),
      });
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(container.read(scopedLiveGameCardProvider(params))!.lastMove, 'g1f3');
      expect(repo.fetchCurrentCount, 0);
      expect(repo.fetchBatchCount, 0);
      expect(repo.fetchStatesCount, 0);

      // DB catches up at ply 3 with microsecond timestamp, full PGN and players.
      dbController.add({
        'g1': LiveGameUpdate(
          gameId: 'g1',
          pgn: '1. e4 e5 2. Nf3 *',
          fen: fenAfterNf3,
          lastMove: 'g1f3',
          lastMoveTime: moveTimeMicros.toIso8601String(),
          lastClockWhite: 150,
          lastClockBlack: 160,
          status: '*',
          players: const [
            {'name': 'Magnus Carlsen', 'rating': 2830},
            {'name': 'Hikaru Nakamura', 'rating': 2800},
          ],
          isFullRow: true,
        ),
      });
      await Future<void>.delayed(const Duration(milliseconds: 20));
      final enriched = container.read(scopedLiveGameCardProvider(params))!;
      expect(enriched.pgn, '1. e4 e5 2. Nf3 *');
      expect(enriched.whitePlayer.name, 'Magnus Carlsen');
      expect(repo.fetchCurrentCount, 0);
      expect(repo.fetchBatchCount, 0);
      expect(repo.fetchStatesCount, 0);

      // Direct correction clears stale PGN and rolls card back without REST.
      conn.emitDelta(
        version: 11,
        boards: [
          {
            'id': 'g1',
            'ply': 2,
            'n': 1,
            'fen': fenAfterE4E5,
            'lm': 'e7e5',
            'corrected': true,
            'mt': moveTimeMs.add(const Duration(seconds: 1)).millisecondsSinceEpoch,
          },
        ],
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));
      final corrected = container.read(scopedLiveGameCardProvider(params))!;
      expect(corrected.fen, fenAfterE4E5);
      expect(corrected.pgn, isNull);
      expect(repo.fetchCurrentCount, 0);
      expect(repo.fetchBatchCount, 0);
    });

    test('handles result without move, result before last move, and stream fallback', () {
      const mt = '2026-12-29T12:00:00.500Z';
      final atPly2 = LiveGameUpdate(
        gameId: 'g1',
        fen: fenAfterE4E5,
        lastMove: 'e7e5',
        lastMoveTime: mt,
        status: '*',
        isDirectStream: true,
        directPly: 2,
      );
      // Result arrives with same ply and same mt.
      final resultOnly = mergeDirectDeltaOntoRow(
        delta: const LiveGameUpdate(
          gameId: 'g1',
          status: '1-0',
          isDirectStream: true,
          directPly: 2,
        ),
        current: atPly2,
      );
      expect(resultOnly.status, '1-0');
      expect(resultOnly.lastMove, 'e7e5');
      expect(resultOnly.lastMoveTime, mt);

      // Omitted status keeps finished status; explicit '*' reopens (Fault D).
      final moveAfterResultOmitted = mergeDirectDeltaOntoRow(
        delta: const LiveGameUpdate(
          gameId: 'g1',
          fen: fenAfterNf3,
          lastMove: 'g1f3',
          isDirectStream: true,
          directPly: 3,
        ),
        current: resultOnly,
      );
      expect(moveAfterResultOmitted.status, '1-0');
      expect(moveAfterResultOmitted.lastMove, 'g1f3');

      final reopenedByExplicitStar = mergeDirectDeltaOntoRow(
        delta: const LiveGameUpdate(
          gameId: 'g1',
          fen: fenAfterNf3,
          lastMove: 'g1f3',
          status: '*',
          isDirectStream: true,
          directPly: 3,
        ),
        current: resultOnly,
      );
      expect(reopenedByExplicitStar.status, '*');
      expect(reopenedByExplicitStar.lastMove, 'g1f3');

      // Lagging DB row at same ply with status '*' cannot revert finished status.
      final laggingDb = mergeDbRowWithDirectUpdate(
        dbRow: const LiveGameUpdate(
          gameId: 'g1',
          pgn: '1. e4 e5 *',
          fen: fenAfterE4E5,
          lastMove: 'e7e5',
          lastMoveTime: '2026-12-29T12:00:00.500123Z',
          status: '*',
          isFullRow: true,
        ),
        current: resultOnly,
        directStreamAlive: true,
      );
      expect(laggingDb.status, '1-0');
      expect(laggingDb.pgn, '1. e4 e5 *');

      // Once direct stream dies, DB rows take back over seamlessly.
      const dbAhead = LiveGameUpdate(
        gameId: 'g1',
        pgn: '1. e4 e5 2. Nf3 2... Nc6 *',
        fen: fenAfterNc6,
        lastMove: 'b8c6',
        status: '*',
        isFullRow: true,
      );
      expect(
        mergeDbRowWithDirectUpdate(
          dbRow: dbAhead,
          current: resultOnly,
          directStreamAlive: false,
        ),
        same(dbAhead),
      );
    });

    test('LiveFeedCatchUp protects direct stream rows and still repairs Lichess takebacks', () {
      fakeAsync((async) {
        final t0 = clock.now();
        final streamState = DirectStreamGameState(
          gameId: 'g1',
          epoch: 1,
          version: 10,
          ply: 3,
          fen: fenAfterNf3,
          lastMove: 'g1f3',
          lastMoveTime: '2026-12-29T12:00:05.000Z',
          status: '*',
          receivedAt: t0,
        );
        var repaired = false;
        final repo = _CountingBatchGameStreamRepository(
          const Stream<Map<String, LiveGameUpdate>>.empty(),
          statesAnswer: {
            'g1': const LiveGameState(
              status: '*',
              lastMove: 'e7e5',
              lastMoveTime: '2026-12-29T12:00:00.000Z',
            ),
          },
          rowsAnswer: {
            'g1': const LiveGameUpdate(
              gameId: 'g1',
              pgn: '1. e4 e5 *',
              fen: fenAfterE4E5,
              lastMove: 'e7e5',
              lastMoveTime: '2026-12-29T12:00:00.000Z',
              status: '*',
              isFullRow: true,
            ),
          },
        );
        final catchUp = LiveFeedCatchUp(
          () => repo,
          random: Random(0),
          isDirectStreamAlive: (_) => true,
          streamStateForGame: (id) => id == 'g1' ? streamState : null,
        );
        addTearDown(catchUp.dispose);
        final remove = catchUp.show('g1');
        addTearDown(remove);

        final channel = catchUp.open((_) => repaired = true);
        addTearDown(channel.close);
        final shown = channel.heard({
          'g1': const LiveGameUpdate(
            gameId: 'g1',
            fen: fenAfterNf3,
            lastMove: 'g1f3',
            lastMoveTime: '2026-12-29T12:00:05.000Z',
            status: '*',
            isDirectStream: true,
            directPly: 3,
          ),
        });
        expect(shown['g1']!.lastMove, 'g1f3');
        async.elapse(const Duration(seconds: 60));
        expect(repaired, isFalse);

        // Point 5: non-direct (Lichess) event with NO stream state still
        // repairs a lost takeback with a lower ply.
        final lichessRepo = _CountingBatchGameStreamRepository(
          const Stream<Map<String, LiveGameUpdate>>.empty(),
          statesAnswer: {
            'l1': const LiveGameState(
              status: '*',
              lastMove: 'e7e5',
              lastMoveTime: '2026-12-29T12:00:00.000Z',
            ),
          },
          rowsAnswer: {
            'l1': const LiveGameUpdate(
              gameId: 'l1',
              pgn: '1. e4 e5 *',
              fen: fenAfterE4E5,
              lastMove: 'e7e5',
              lastMoveTime: '2026-12-29T12:00:00.000Z',
              status: '*',
              isFullRow: true,
            ),
          },
        );
        Map<String, LiveGameUpdate>? lichessRepaired;
        final lichessCatchUp = LiveFeedCatchUp(
          () => lichessRepo,
          random: Random(0),
          streamStateForGame: (_) => null,
        );
        addTearDown(lichessCatchUp.dispose);
        final removeL = lichessCatchUp.show('l1');
        addTearDown(removeL);
        final lichessChannel = lichessCatchUp.open((r) => lichessRepaired = r);
        addTearDown(lichessChannel.close);
        lichessChannel.heard({
          'l1': const LiveGameUpdate(
            gameId: 'l1',
            pgn: '1. e4 e5 2. Nf3 *',
            fen: fenAfterNf3,
            lastMove: 'g1f3',
            lastMoveTime: '2026-12-29T12:00:05.000Z',
            status: '*',
            isFullRow: true,
          ),
        });
        async.elapse(const Duration(seconds: 60));
        expect(lichessRepaired?['l1']?.lastMove, 'e7e5');
      });
    });

    test('point 3, 4, 6, 7, 9, and item 11 behaviors', () {
      // Point 6: resolveFinalPositionFromPgn caches failures (empty, '*', invalid).
      expect(resolveFinalPositionFromPgn('*'), isNull);
      expect(resolveFinalPositionFromPgn('*'), isNull);
      expect(resolveFinalPositionFromPgn('not-a-valid-pgn {{{'), isNull);
      expect(resolveFinalPositionFromPgn('not-a-valid-pgn {{{'), isNull);

      fakeAsync((async) {
        // Point 4: stops retrying after 4 tries for a never-covered ongoing game
        // and never tears down for finished games.
        final transport = _FakeDirectTransport();
        final hub = DirectBroadcastStreamHub(
          transport: transport,
          eligibility: DirectBroadcastEligibility(resolver: (_, __) async => true),
          random: Random(0),
          defaultSilenceTimeout: const Duration(minutes: 2),
        );
        addTearDown(hub.dispose);

        final sub = hub.subscribeRound(
          roundId: 'r-partial',
          boardNrs: {1, 2},
          gameIds: {'g1', 'g-missing'},
          onDelta: (_) {},
        );
        addTearDown(sub.cancel);
        async.flushMicrotasks();

        for (var i = 0; i < 5; i++) {
          final c = transport.connections.last;
          c.emitHello(roundId: 'r-partial', epoch: 1, version: i + 1);
          c.emitSnapshot(
            version: i + 1,
            boards: [{'id': 'g1', 'ply': 1, 'n': 1, 'fen': fenAfterE4}],
          );
          async.flushMicrotasks();
          if (i < 4) async.elapse(const Duration(seconds: 65));
        }
        final opensAfterCap = transport.openedUris.length;
        expect(opensAfterCap, 5); // 1 initial + 4 retries.
        expect(hub.isGameStreamAlive('g1'), isTrue);
        expect(hub.isGameStreamAlive('g-missing'), isFalse);
        for (var i = 0; i < 5; i++) {
          async.elapse(const Duration(seconds: 60));
          transport.connections.last.emitLine('{"t":"ping","v":10,"at":1}');
        }
        expect(transport.openedUris.length, opensAfterCap);

        // Point 4 + Point 9: finished round sends hello + ping with no snapshot
        // -> zero teardowns and zero retries.
        final finishedTransport = _FakeDirectTransport();
        final finishedHub = DirectBroadcastStreamHub(
          transport: finishedTransport,
          eligibility: DirectBroadcastEligibility(resolver: (_, __) async => true),
          random: Random(0),
        );
        addTearDown(finishedHub.dispose);
        final finSub = finishedHub.subscribeRound(
          roundId: 'r-done',
          boardNrs: {1},
          gameIds: {'g-done'},
          finishedGameIds: {'g-done'},
          onDelta: (_) {},
        );
        addTearDown(finSub.cancel);
        async.flushMicrotasks();
        finishedTransport.connections.single.emitHello(roundId: 'r-done', epoch: 1);
        for (var i = 0; i < 4; i++) {
          async.elapse(const Duration(seconds: 15));
          finishedTransport.connections.single.emitLine('{"t":"ping","v":0,"at":1}');
        }
        expect(finishedTransport.openedUris, hasLength(1));

        // Point 7: DirectBroadcastEligibility caches errors for ~1 min only,
        // while definitive false stays cached > 5 min.
        var flakyCalls = 0;
        var falseCalls = 0;
        final elig = DirectBroadcastEligibility(
          resolver: (roundId, _) async {
            if (roundId == 'r-flaky') {
              flakyCalls++;
              if (flakyCalls == 1) throw Exception('network blip');
              return true;
            }
            falseCalls++;
            return false;
          },
        );
        bool? r1;
        unawaited(elig.isEligible('r-flaky').then((v) => r1 = v));
        async.flushMicrotasks();
        expect(r1, isFalse);
        expect(elig.hasDefinitiveAnswer('r-flaky'), isFalse);
        async.elapse(const Duration(seconds: 30));
        bool? r2;
        unawaited(elig.isEligible('r-flaky').then((v) => r2 = v));
        async.flushMicrotasks();
        expect(r2, isFalse);
        expect(flakyCalls, 1);
        async.elapse(const Duration(seconds: 31));
        bool? r3;
        unawaited(elig.isEligible('r-flaky').then((v) => r3 = v));
        async.flushMicrotasks();
        expect(r3, isTrue);
        expect(flakyCalls, 2);
        expect(elig.hasDefinitiveAnswer('r-flaky'), isTrue);

        unawaited(elig.isEligible('r-hub'));
        async.flushMicrotasks();
        async.elapse(const Duration(minutes: 6));
        unawaited(elig.isEligible('r-hub'));
        async.flushMicrotasks();
        expect(falseCalls, 1);
      });
    });

    test('item 11: late result with null move time is never dropped in either direction', () async {
      final dbController =
          StreamController<Map<String, LiveGameUpdate>>.broadcast();
      addTearDown(dbController.close);
      final transport = _FakeDirectTransport();
      final repo = _CountingBatchGameStreamRepository(dbController.stream);
      final hub = DirectBroadcastStreamHub(
        transport: transport,
        eligibility: DirectBroadcastEligibility(resolver: (_, __) async => true),
        random: Random(0),
      );
      addTearDown(hub.dispose);

      final container = ProviderContainer(
        overrides: [
          gameStreamRepositoryProvider.overrideWithValue(repo),
          directBroadcastStreamHubProvider.overrideWithValue(hub),
        ],
      );
      addTearDown(container.dispose);

      final tMove = DateTime.utc(2026, 12, 29, 12, 0, 0);
      container.read(baseGameProvider('g-null-mt').notifier).state = _directCardGame(
        id: 'g-null-mt',
        boardNr: 1,
        fen: fenAfterE4E5,
        pgn: '1. e4 e5 *',
        lastMove: 'e7e5',
        lastMoveTime: tMove,
      );
      final key = LiveGamesBatchKey(scopeId: 'null-mt', gameIds: const ['g-null-mt']);
      final params = LiveGameWatchParams(gameId: 'g-null-mt', batchKey: key);
      final sub = container.listen(
        scopedLiveGameCardProvider(params),
        (_, __) {},
        fireImmediately: true,
      );
      addTearDown(sub.close);
      await Future<void>.delayed(Duration.zero);

      // DB sends terminal result with last_move_time: null (no stream yet).
      dbController.add({
        'g-null-mt': const LiveGameUpdate(
          gameId: 'g-null-mt',
          pgn: '1. e4 e5 *',
          fen: fenAfterE4E5,
          lastMove: 'e7e5',
          lastMoveTime: null,
          status: '0-1',
          isFullRow: true,
        ),
      });
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(
        container.read(scopedLiveGameCardProvider(params))!.gameStatus,
        GameStatus.blackWins,
      );

      // Stream direction: ongoing -> late result with mt: null, corrected: false.
      container.read(baseGameProvider('g-stream-null-mt').notifier).state =
          _directCardGame(
            id: 'g-stream-null-mt',
            boardNr: 2,
            fen: fenAfterE4E5,
            pgn: '1. e4 e5 *',
            lastMove: 'e7e5',
            lastMoveTime: tMove,
          );
      final key2 = LiveGamesBatchKey(
        scopeId: 'stream-null-mt',
        gameIds: const ['g-stream-null-mt'],
      );
      final params2 = LiveGameWatchParams(
        gameId: 'g-stream-null-mt',
        batchKey: key2,
      );
      final sub2 = container.listen(
        scopedLiveGameCardProvider(params2),
        (_, __) {},
        fireImmediately: true,
      );
      addTearDown(sub2.close);
      await Future<void>.delayed(Duration.zero);
      final conn = transport.connections.last;
      conn.emitHello(roundId: 'round-1', epoch: 1, version: 1);
      conn.emitSnapshot(
        version: 1,
        boards: [
          {
            'id': 'g-stream-null-mt',
            'ply': 2,
            'n': 2,
            'fen': fenAfterE4E5,
            'lm': 'e7e5',
            'st': '1-0',
            'mt': null,
          },
        ],
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));
      final finished = container.read(scopedLiveGameCardProvider(params2))!;
      expect(finished.gameStatus, GameStatus.whiteWins);
      expect(finished.pgn, '1. e4 e5 *');
    });

    test('H: debounces scroll viewport POSTs, opens first set quickly, prunes coverage, and accepts equal-v deltas', () {
      fakeAsync((async) {
        final transport = _FakeDirectTransport();
        final hub = DirectBroadcastStreamHub(
          transport: transport,
          eligibility: DirectBroadcastEligibility(resolver: (_, __) async => true),
          random: Random(0),
        );
        addTearDown(hub.dispose);

        final received = <LiveGameUpdate>[];
        final sub = hub.subscribeRound(
          roundId: 'r-scroll',
          boardNrs: {1},
          gameIds: {'g1'},
          onDelta: received.add,
        );
        addTearDown(sub.cancel);
        async.flushMicrotasks();

        final conn = transport.connections.single;
        conn.emitHello(roundId: 'r-scroll', epoch: 1, version: 10);
        conn.emitSnapshot(
          version: 10,
          boards: [
            {'id': 'g1', 'n': 1, 'ply': 2, 'fen': fenAfterE4E5, 'lm': 'e7e5'},
          ],
        );
        async.flushMicrotasks();
        expect(hub.isGameStreamAlive('g1'), isTrue);

        // 1. Initial page open: first viewport change within 2 s posts at 200 ms.
        async.elapse(const Duration(milliseconds: 100));
        sub.updateViewport({1, 2}, {'g1', 'g2'});
        async.elapse(const Duration(milliseconds: 150));
        expect(transport.postedViewports, isEmpty);
        async.elapse(const Duration(milliseconds: 60));
        expect(transport.postedViewports, ['1-2']);
        conn.emitDelta(
          version: 10,
          boards: [
            {'id': 'g2', 'n': 2, 'ply': 2, 'fen': fenAfterE4E5, 'lm': 'e7e5'},
          ],
        );
        async.flushMicrotasks();
        expect(hub.isGameStreamAlive('g2'), isTrue);

        // 2. Rapid scrolling: 15 viewport changes spaced 450 ms apart (~6.75 s)
        // send 0 POSTs during scroll, then exactly 1 POST 1 s after the last.
        transport.postedViewports.clear();
        for (var i = 1; i <= 15; i++) {
          final start = i + 2;
          sub.updateViewport(
            {start, start + 1},
            {'g$start', 'g${start + 1}'},
          );
          async.elapse(const Duration(milliseconds: 450));
          expect(
            transport.postedViewports,
            isEmpty,
            reason: 'scroll step $i must remain debounced',
          );
          expect(hub.isGameStreamAlive('g$start'), isFalse);
        }
        async.elapse(const Duration(milliseconds: 500));
        expect(transport.postedViewports, isEmpty);
        async.elapse(const Duration(milliseconds: 100));
        expect(transport.postedViewports, ['17-18']);

        // 3. Prunes scrolled-out boards and accepts equal-v `d` frames.
        expect(hub.isGameStreamAlive('g1'), isFalse);
        expect(hub.isGameStreamAlive('g2'), isFalse);
        conn.emitDelta(
          version: 10,
          boards: [
            {'id': 'g17', 'n': 17, 'ply': 3, 'fen': fenAfterNf3, 'lm': 'g1f3'},
          ],
        );
        async.flushMicrotasks();
        expect(hub.isGameStreamAlive('g17'), isTrue);
        expect(received.last.gameId, 'g17');
        expect(received.last.directPly, 3);

        // Scrolling back to g1 with unchanged v=10 re-covers g1.
        transport.postedViewports.clear();
        sub.updateViewport({1, 17}, {'g1', 'g17'});
        async.elapse(const Duration(milliseconds: 1000));
        expect(transport.postedViewports, ['1,17']);
        conn.emitDelta(
          version: 10,
          boards: [
            {'id': 'g1', 'n': 1, 'ply': 2, 'fen': fenAfterE4E5, 'lm': 'e7e5'},
          ],
        );
        async.flushMicrotasks();
        expect(hub.isGameStreamAlive('g1'), isTrue);

        // 4. Adding a second listener on the open session triggers debounced POST.
        transport.postedViewports.clear();
        final sub2 = hub.subscribeRound(
          roundId: 'r-scroll',
          boardNrs: {20},
          gameIds: {'g20'},
          onDelta: (_) {},
        );
        addTearDown(sub2.cancel);
        async.elapse(const Duration(milliseconds: 900));
        expect(transport.postedViewports, isEmpty);
        async.elapse(const Duration(milliseconds: 150));
        expect(transport.postedViewports, ['1,17,20']);
      });
    });
  });

  // 2026-12-29, World Blitz round 6: the line was cut, and for a minute nine of
  // ten cards stood still although the database went on.
  group('A database row ahead of the stream', () {
    final san = [
      ...'Nf3 Nf6 Nc3 Nc6 e3 e6 Be2 Be7 O-O O-O'.split(' '),
      for (var i = 0; i < 30; i++) ...i.isEven ? ['Ne1', 'Ne8'] : ['Nf3', 'Nf6'],
    ];
    ({String fen, String uci, String pgn}) after(List<String> moves) {
      Position position = Chess.initial;
      var uci = '';
      for (final move in moves) {
        final parsed = position.parseSan(move)!;
        uci = parsed.uci;
        position = position.playUnchecked(parsed);
      }
      return (fen: position.fen, uci: uci, pgn: '${moves.join(' ')} *');
    }

    final start = DateTime.utc(2026, 12, 29, 13);
    LiveGameUpdate row(List<String> moves, {String status = '*'}) {
      final at = after(moves);
      return LiveGameUpdate(
        gameId: 'g',
        pgn: at.pgn,
        fen: at.fen,
        lastMove: at.uci,
        lastMoveTime:
            start.add(Duration(seconds: 5 * moves.length)).toIso8601String(),
        lastClockWhite: 100,
        lastClockBlack: 100,
        status: status,
        isFullRow: true,
      );
    }

    DirectStreamGameState? state;
    var version = 0;
    final sent = <int, String>{};
    void stream(List<String> moves, {String status = '*'}) {
      final at = after(moves);
      final result = acceptDirectStreamMessage(
        current: state,
        incoming: DirectStreamGameState(
          gameId: 'g',
          epoch: 1,
          version: ++version,
          ply: moves.length,
          fen: at.fen,
          lastMove: at.uci,
          status: status,
          receivedAt: start,
        ),
        isSnapshot: false,
        awaitingPostReconnectSnapshot: false,
        corrected: false,
        playedPositions: () => {...sent},
      );
      state = result.state;
      sent
        ..removeWhere((ply, _) => ply >= moves.length)
        ..[moves.length] = directPositionKey(at.fen)!;
    }

    DirectReconcileAction ask(
      LiveGameUpdate dbRow, {
      bool alive = true,
      int seconds = 5,
    }) {
      final result = reconcileDirectLiveGame(
        streamState: state,
        dbRow: dbRow,
        streamAlive: alive,
        now: start.add(Duration(seconds: seconds)),
      );
      state = result.advancedState ?? state;
      return result.action;
    }

    setUp(() {
      state = null;
      version = 0;
      sent.clear();
    });
    final line = san.sublist(0, 14);

    test('wins at once when it continues the game, never when it is behind', () {
      for (final alive in [true, false]) {
        state = null;
        stream(line.sublist(0, 10));
        expect(ask(row(line.sublist(0, 9)), alive: alive), DirectReconcileAction.useStreamView);
        expect(ask(row(line.sublist(0, 12)), alive: alive), DirectReconcileAction.databaseAhead);
        expect(state!.ply, 12);
        expect(ask(row(line.sublist(0, 11)), alive: alive), DirectReconcileAction.useStreamView);
        expect(ask(row(line, status: '1-0'), alive: alive), DirectReconcileAction.databaseAhead);
        expect(state!.status, '1-0');
      }
    });

    test('does not go back when the stream catches up', () {
      stream(line.sublist(0, 10));
      ask(row(line.sublist(0, 13)));
      stream(line.sublist(0, 11));
      stream(line.sublist(0, 12));
      expect(state!.ply, 13);
      stream(line);
      expect(state!.ply, 14);
      // A real step back below what the stream had reached still counts.
      stream(line.sublist(0, 12));
      expect(state!.ply, 12);
    });

    test('is old when it holds a move that was taken back', () {
      stream(line.sublist(0, 10));
      stream(line.sublist(0, 11));
      stream(line.sublist(0, 12));
      stream(line.sublist(0, 10));
      for (final alive in [true, false]) {
        expect(ask(row(line.sublist(0, 11)), alive: alive), DirectReconcileAction.useStreamView);
        expect(ask(row(line), alive: alive), DirectReconcileAction.useStreamView);
      }
      // The players repeat the move while the line is gone: a confirmed read.
      expect(
        ask(row(line.sublist(0, 11)), alive: false, seconds: 61),
        DirectReconcileAction.needsConfirmedRead,
      );
      // Another move, and the database goes on from there.
      final other = [...line.sublist(0, 10), 'Rb1'];
      stream(other);
      expect(ask(row(line)), DirectReconcileAction.useStreamView);
      expect(ask(row([...other, 'Rb8'])), DirectReconcileAction.databaseAhead);
      // The same move again on the stream makes it valid again.
      stream(line.sublist(0, 10));
      stream(line.sublist(0, 11));
      expect(ask(row(line)), DirectReconcileAction.useStreamView);
      stream(line.sublist(0, 12));
      expect(ask(row(line)), DirectReconcileAction.databaseAhead);
    });

    test('brings a result for the same position only when the line is gone', () {
      stream(line);
      expect(ask(row(line, status: '1-0')), DirectReconcileAction.useStreamView);
      expect(
        ask(row(line, status: '1-0'), alive: false),
        DirectReconcileAction.databaseAhead,
      );
      expect(state!.status, '1-0');
    });

    test('an open tab hears of the off switch, at next to no cost', () {
      fakeAsync((async) {
        final net = _CutLine();
        var asked = 0;
        late final DirectBroadcastStreamHub hub;
        var wanted = true;
        hub = DirectBroadcastStreamHub(
          transport: net,
          eligibility: DirectBroadcastEligibility(
            resolver: (_, _) async => true,
          ),
          readSwitch: () async {
            asked++;
            hub.setEnabled(wanted);
          },
        );
        hub.subscribeRound(
          roundId: 'r',
          boardNrs: {1},
          gameIds: {'g'},
          onDelta: (_) {},
        );
        void beat(int minutes) {
          for (var i = 0; i < minutes * 2; i++) {
            if (!(net.lines?.isClosed ?? true)) {
              net.lines!.add('{"t":"ping","v":1,"at":1}');
            }
            async.elapse(const Duration(seconds: 30));
          }
        }

        beat(4);
        expect(asked, 0);
        beat(7);
        expect(asked, 2);
        expect(hub.isStreamingPermitted, isTrue);
        wanted = false;
        beat(5);
        expect(hub.isStreamingPermitted, isFalse);
        // And back on, without a reload.
        wanted = true;
        beat(5);
        expect(hub.isStreamingPermitted, isTrue);
        hub.setLifecycleActive(false);
        final before = asked;
        beat(30);
        expect(asked, before);
        hub.dispose();
      }, initialTime: start);
    });

    test('keeps the cards moving after the line was cut', () {
      fakeAsync((async) {
        final net = _CutLine();
        final repository = _FeedAndTable();
        final feed = repository.feed;
        final container = ProviderContainer(
          overrides: [
            gameStreamRepositoryProvider.overrideWithValue(repository),
            directBroadcastTransportProvider.overrideWithValue(net),
            directBroadcastEligibilityProvider.overrideWithValue(
              DirectBroadcastEligibility(resolver: (_, _) async => true),
            ),
            directBroadcastStreamEnabledProvider.overrideWith((_) => true),
            shouldStreamProvider.overrideWith((_) => true),
          ],
        );
        container.read(baseGameProvider('g').notifier).state = _game(
          id: 'g',
          status: GameStatus.ongoing,
          fen: after(line.sublist(0, 10)).fen,
          pgn: after(line.sublist(0, 10)).pgn,
          lastMove: after(line.sublist(0, 10)).uci,
          lastMoveTime: start.add(const Duration(seconds: 50)),
        ).copyWith(roundId: 'r', boardNr: 1);
        final card = container.listen(
          scopedLiveGameCardProvider(
            LiveGameWatchParams(
              gameId: 'g',
              batchKey: LiveGamesBatchKey(scopeId: 's', gameIds: const ['g']),
            ),
          ),
          (_, _) {},
          fireImmediately: true,
        );
        void bring(int ply) {
          repository.table = row(san.sublist(0, ply));
          feed.add({'g': repository.table!});
        }

        async.elapse(const Duration(seconds: 1));
        bring(10);
        async.elapse(const Duration(seconds: 1));
        final at = after(san.sublist(0, 10));
        net.lines!
          ..add('{"t":"hello","round":"r","v":1,"boards":1,"streamId":"x","epoch":1}')
          ..add(
            '{"t":"snapshot","v":1,"b":[{"id":"g","n":1,"ply":10,"fen":"${at.fen}","lm":"${at.uci}","st":"*","cw":100,"cb":100,"mt":${start.add(const Duration(seconds: 50)).millisecondsSinceEpoch}}]}',
          );
        async.elapse(const Duration(seconds: 1));
        net
          ..up = false
          ..lines!.close();
        for (var ply = 11; ply <= 40; ply++) {
          async.elapse(const Duration(seconds: 5));
          bring(ply);
          async.elapse(const Duration(milliseconds: 200));
          expect(card.read()!.fen, after(san.sublist(0, ply)).fen);
        }
        // One confirmed read hands the game back after the protection.
        expect(repository.reads, lessThanOrEqualTo(1));
        card.close();
        container.dispose();
      }, initialTime: start);
    });
  });

  group('direct broadcast reconciler table', () {
    const f1 = 'rnbqkbnr/pppppppp/8/8/4P3/8/PPPP1PPP/RNBQKBNR b KQkq - 0 1';
    const f2 = 'rnbqkbnr/pppp1ppp/8/4p3/4P3/8/PPPP1PPP/RNBQKBNR w KQkq - 0 2';
    const f3Nf3 =
        'rnbqkbnr/pppp1ppp/8/4p3/4P3/5N2/PPPP1PPP/RNBQKB1R b KQkq - 1 2';
    const f3Bc4 =
        'rnbqkbnr/pppp1ppp/8/4p3/2B1P3/8/PPPP1PPP/RNBQK1NR b KQkq - 1 2';
    const f4Old =
        'r1bqkbnr/pppp1ppp/2n5/4p3/4P3/5N2/PPPP1PPP/RNBQKB1R w KQkq - 2 3';
    const pgn2 = '1. e4 e5 *';
    const pgn3Nf3 = '1. e4 e5 2. Nf3 *';
    const pgn3Bc4 = '1. e4 e5 2. Bc4 *';
    const pgn4Old = '1. e4 e5 2. Nf3 Nc6 *';
    final t0 = DateTime.utc(2026, 12, 29, 12, 0, 0);
    final tMove = t0.toIso8601String();
    const dbPlayersWithClock = <Map<String, dynamic>>[
      {'name': 'Alice', 'rating': 2750, 'clock': 99999},
      {'name': 'Bob', 'rating': 2700, 'clock': 88888},
    ];
    const dbPlayersStripped = <Map<String, dynamic>>[
      {'name': 'Alice', 'rating': 2750},
      {'name': 'Bob', 'rating': 2700},
    ];

    DirectStreamGameState stream({
      int epoch = 1,
      int v = 10,
      int ply = 3,
      String? fen = f3Nf3,
      String? lastMove = 'g1f3',
      String? lastMoveTime,
      bool clearMoveTime = false,
      int? cw = 120,
      int? cb = 115,
      String? status = '*',
      DateTime? receivedAt,
      bool justTakenBack = false,
    }) => DirectStreamGameState(
      gameId: 'g1',
      justTakenBack: justTakenBack,
      epoch: epoch,
      version: v,
      ply: ply,
      fen: fen,
      lastMove: lastMove,
      lastMoveTime: lastMoveTime,
      clockWhiteSeconds: cw,
      clockBlackSeconds: cb,
      status: status,
      receivedAt: receivedAt ?? t0,
      clearMoveTime: clearMoveTime,
    );

    final reconcileCases = <
      ({
        String name,
        DirectStreamGameState? streamState,
        LiveGameUpdate? dbRow,
        bool streamAlive,
        Duration elapsed,
        String? retainedPgn,
        bool isCorrection,
        DirectReconcileAction action,
        String? fen,
        String? status,
        String? pgn,
        String? lastMoveTime,
        int? cw,
        int? cb,
        Object? players,
        bool clearStream,
        bool dropPgn,
      })
    >[
      (
        name: 'no stream state keeps legacy database path (Lichess)',
        streamState: null,
        dbRow: const LiveGameUpdate(
          gameId: 'g1',
          pgn: pgn2,
          fen: f2,
          lastMove: 'e7e5',
          status: '*',
          isFullRow: true,
        ),
        streamAlive: false,
        elapsed: Duration.zero,
        retainedPgn: pgn3Nf3,
        isCorrection: false,
        action: DirectReconcileAction.useDatabaseLegacyPath,
        fen: f2,
        status: '*',
        pgn: pgn2,
        lastMoveTime: null,
        cw: null,
        cb: null,
        players: null,
        clearStream: false,
        dropPgn: false,
      ),
      (
        name: 'alive stream ignores lagging lower-ply database row',
        streamState: stream(lastMoveTime: tMove),
        dbRow: LiveGameUpdate(
          gameId: 'g1',
          pgn: pgn2,
          fen: f2,
          lastMove: 'e7e5',
          lastMoveTime: tMove,
          lastClockWhite: 180,
          lastClockBlack: 180,
          status: '*',
          players: dbPlayersWithClock,
          isFullRow: true,
        ),
        streamAlive: true,
        elapsed: const Duration(seconds: 2),
        retainedPgn: pgn2,
        isCorrection: false,
        action: DirectReconcileAction.useStreamView,
        fen: f3Nf3,
        status: '*',
        pgn: null,
        lastMoveTime: tMove,
        cw: 120,
        cb: 115,
        players: null,
        clearStream: false,
        dropPgn: false,
      ),
      (
        name:
            'alive stream accepts matching DB PGN and clock-stripped players only',
        streamState: stream(lastMoveTime: tMove, cw: 120, cb: 115),
        dbRow: LiveGameUpdate(
          gameId: 'g1',
          pgn: pgn3Nf3,
          fen: f3Nf3,
          lastMove: 'g1f3',
          lastMoveTime: tMove,
          lastClockWhite: 999,
          lastClockBlack: 888,
          status: '*',
          players: dbPlayersWithClock,
          isFullRow: true,
        ),
        streamAlive: true,
        elapsed: const Duration(seconds: 2),
        retainedPgn: pgn2,
        isCorrection: false,
        action: DirectReconcileAction.useStreamView,
        fen: f3Nf3,
        status: '*',
        pgn: pgn3Nf3,
        lastMoveTime: tMove,
        cw: 120,
        cb: 115,
        players: dbPlayersStripped,
        clearStream: false,
        dropPgn: false,
      ),
      (
        name:
            'Fault A: late result (corrected: true, mt: null) keeps matching PGN',
        streamState: stream(
          ply: 3,
          fen: f3Nf3,
          status: '1-0',
          lastMoveTime: null,
          clearMoveTime: true,
        ),
        dbRow: LiveGameUpdate(
          gameId: 'g1',
          pgn: pgn3Nf3,
          fen: f3Nf3,
          lastMove: 'g1f3',
          lastMoveTime: tMove,
          status: '*',
          isFullRow: true,
        ),
        streamAlive: true,
        elapsed: const Duration(seconds: 1),
        retainedPgn: pgn3Nf3,
        isCorrection: true,
        action: DirectReconcileAction.useStreamView,
        fen: f3Nf3,
        status: '1-0',
        pgn: pgn3Nf3,
        lastMoveTime: null,
        cw: 120,
        cb: 115,
        players: null,
        clearStream: false,
        dropPgn: false,
      ),
      (
        name:
            'Fault B: takeback with mt: null rejects late DB row and drops longer PGN',
        streamState: stream(
          v: 11,
          ply: 2,
          fen: f2,
          lastMove: 'e7e5',
          lastMoveTime: null,
          clearMoveTime: true,
          justTakenBack: true,
        ),
        dbRow: LiveGameUpdate(
          gameId: 'g1',
          pgn: pgn3Nf3,
          fen: f3Nf3,
          lastMove: 'g1f3',
          lastMoveTime: tMove,
          status: '*',
          isFullRow: true,
        ),
        streamAlive: true,
        elapsed: const Duration(seconds: 1),
        retainedPgn: pgn3Nf3,
        isCorrection: true,
        action: DirectReconcileAction.useStreamView,
        fen: f2,
        status: '*',
        pgn: null,
        lastMoveTime: null,
        cw: 120,
        cb: 115,
        players: null,
        clearStream: false,
        dropPgn: true,
      ),
      (
        name:
            'Fault C: after takeback + new move, late higher-ply DB row from old line is ignored',
        streamState: stream(
          v: 12,
          ply: 3,
          fen: f3Bc4,
          lastMove: 'f1c4',
          lastMoveTime: tMove,
        ),
        dbRow: LiveGameUpdate(
          gameId: 'g1',
          pgn: pgn4Old,
          fen: f4Old,
          lastMove: 'b8c6',
          lastMoveTime: t0.add(const Duration(seconds: 5)).toIso8601String(),
          status: '*',
          isFullRow: true,
        ),
        streamAlive: true,
        elapsed: const Duration(seconds: 2),
        retainedPgn: pgn3Bc4,
        isCorrection: false,
        action: DirectReconcileAction.useStreamView,
        fen: f3Bc4,
        status: '*',
        pgn: null,
        lastMoveTime: tMove,
        cw: 120,
        cb: 115,
        players: null,
        clearStream: false,
        dropPgn: false,
      ),
      (
        name:
            'Fault D: mistaken 1-0 reopened to * stays * against stale DB 1-0 row',
        streamState: stream(
          v: 15,
          ply: 3,
          fen: f3Nf3,
          status: '*',
          lastMoveTime: tMove,
        ),
        dbRow: LiveGameUpdate(
          gameId: 'g1',
          pgn: pgn2,
          fen: f2,
          lastMove: 'e7e5',
          lastMoveTime: tMove,
          status: '1-0',
          isFullRow: true,
        ),
        streamAlive: true,
        elapsed: const Duration(seconds: 2),
        retainedPgn: pgn2,
        isCorrection: true,
        action: DirectReconcileAction.useStreamView,
        fen: f3Nf3,
        status: '*',
        pgn: null,
        lastMoveTime: tMove,
        cw: 120,
        cb: 115,
        players: null,
        clearStream: false,
        dropPgn: false,
      ),
      (
        name:
            'null mt result (corrected: false) keeps terminal status and enriches matching PGN',
        streamState: stream(
          ply: 3,
          fen: f3Nf3,
          status: '1-0',
          lastMoveTime: null,
          clearMoveTime: true,
        ),
        dbRow: LiveGameUpdate(
          gameId: 'g1',
          pgn: pgn3Nf3,
          fen: f3Nf3,
          lastMove: 'g1f3',
          lastMoveTime: tMove,
          status: '*',
          isFullRow: true,
        ),
        streamAlive: true,
        elapsed: const Duration(seconds: 1),
        retainedPgn: pgn3Nf3,
        isCorrection: false,
        action: DirectReconcileAction.useStreamView,
        fen: f3Nf3,
        status: '1-0',
        pgn: pgn3Nf3,
        lastMoveTime: null,
        cw: 120,
        cb: 115,
        players: null,
        clearStream: false,
        dropPgn: false,
      ),
      (
        name:
            'Point 3: dead 10 s (< 60 s) still protects stream against older DB row',
        streamState: stream(ply: 3, fen: f3Nf3, lastMoveTime: tMove),
        dbRow: LiveGameUpdate(
          gameId: 'g1',
          pgn: pgn2,
          fen: f2,
          lastMove: 'e7e5',
          lastMoveTime: t0.subtract(const Duration(seconds: 20)).toIso8601String(),
          status: '*',
          isFullRow: true,
        ),
        streamAlive: false,
        elapsed: const Duration(seconds: 10),
        retainedPgn: pgn2,
        isCorrection: false,
        action: DirectReconcileAction.useStreamView,
        fen: f3Nf3,
        status: '*',
        pgn: null,
        lastMoveTime: tMove,
        cw: 120,
        cb: 115,
        players: null,
        clearStream: false,
        dropPgn: false,
      ),
      (
        name:
            'Point 3: dead 10 s (< 60 s) still enriches PGN and strips DB clock',
        streamState: stream(ply: 3, fen: f3Nf3, lastMoveTime: tMove),
        dbRow: LiveGameUpdate(
          gameId: 'g1',
          pgn: pgn3Nf3,
          fen: f3Nf3,
          lastMove: 'g1f3',
          lastMoveTime: tMove,
          status: '*',
          players: dbPlayersWithClock,
          isFullRow: true,
        ),
        streamAlive: false,
        elapsed: const Duration(seconds: 10),
        retainedPgn: pgn2,
        isCorrection: false,
        action: DirectReconcileAction.useStreamView,
        fen: f3Nf3,
        status: '*',
        pgn: pgn3Nf3,
        lastMoveTime: tMove,
        cw: 120,
        cb: 115,
        players: dbPlayersStripped,
        clearStream: false,
        dropPgn: false,
      ),
      (
        name:
            'protection ended (61 s), DB matches position with null-mt terminal result -> handBackToDatabase',
        streamState: stream(ply: 3, fen: f3Nf3, status: '*', lastMoveTime: tMove),
        dbRow: const LiveGameUpdate(
          gameId: 'g1',
          pgn: pgn3Nf3,
          fen: f3Nf3,
          lastMove: 'g1f3',
          lastMoveTime: null,
          status: '0-1',
          isFullRow: true,
        ),
        streamAlive: false,
        elapsed: const Duration(seconds: 61),
        retainedPgn: pgn3Nf3,
        isCorrection: false,
        action: DirectReconcileAction.handBackToDatabase,
        fen: f3Nf3,
        status: '0-1',
        pgn: pgn3Nf3,
        lastMoveTime: null,
        cw: null,
        cb: null,
        players: null,
        clearStream: true,
        dropPgn: false,
      ),
      (
        name:
            'protection ended (61 s), stale DB row at lower ply -> needsConfirmedRead',
        streamState: stream(ply: 3, fen: f3Nf3, lastMoveTime: tMove),
        dbRow: const LiveGameUpdate(
          gameId: 'g1',
          pgn: pgn2,
          fen: f2,
          lastMove: 'e7e5',
          status: '*',
          isFullRow: true,
        ),
        streamAlive: false,
        elapsed: const Duration(seconds: 61),
        retainedPgn: pgn2,
        isCorrection: false,
        action: DirectReconcileAction.needsConfirmedRead,
        fen: f3Nf3,
        status: '*',
        pgn: null,
        lastMoveTime: tMove,
        cw: 120,
        cb: 115,
        players: null,
        clearStream: false,
        dropPgn: false,
      ),
      (
        name:
            'the DB continues the game after the protection -> databaseAhead',
        streamState: stream(ply: 3, fen: f3Nf3, lastMoveTime: tMove),
        dbRow: const LiveGameUpdate(
          gameId: 'g1',
          pgn: pgn4Old,
          fen: f4Old,
          lastMove: 'b8c6',
          status: '*',
          isFullRow: true,
        ),
        streamAlive: false,
        elapsed: const Duration(seconds: 61),
        retainedPgn: pgn4Old,
        isCorrection: false,
        action: DirectReconcileAction.databaseAhead,
        fen: f4Old,
        status: '*',
        pgn: pgn4Old,
        lastMoveTime: null,
        cw: null,
        cb: null,
        players: null,
        clearStream: false,
        dropPgn: false,
      ),
      (
        name:
            'protection ended (61 s), DB matches position but still * vs stream 1-0 -> needsConfirmedRead',
        streamState: stream(
          ply: 3,
          fen: f3Nf3,
          status: '1-0',
          lastMoveTime: null,
          clearMoveTime: true,
        ),
        dbRow: const LiveGameUpdate(
          gameId: 'g1',
          pgn: pgn3Nf3,
          fen: f3Nf3,
          lastMove: 'g1f3',
          status: '*',
          isFullRow: true,
        ),
        streamAlive: false,
        elapsed: const Duration(seconds: 61),
        retainedPgn: pgn3Nf3,
        isCorrection: false,
        action: DirectReconcileAction.needsConfirmedRead,
        fen: f3Nf3,
        status: '1-0',
        pgn: null,
        lastMoveTime: null,
        cw: 120,
        cb: 115,
        players: null,
        clearStream: false,
        dropPgn: false,
      ),
    ];

    for (final c in reconcileCases) {
      test('reconcile: ${c.name}', () {
        final result = reconcileDirectLiveGame(
          streamState: c.streamState,
          dbRow: c.dbRow,
          streamAlive: c.streamAlive,
          now: t0.add(c.elapsed),
          retainedPgn: c.retainedPgn,
          isStreamCorrection: c.isCorrection,
        );
        expect(result.action, c.action);
        expect(result.shouldClearStreamState, c.clearStream);
        expect(result.shouldDropPgn, c.dropPgn);
        expect(result.row?.fen, c.fen);
        expect(result.row?.status, c.status);
        expect(result.row?.pgn, c.pgn);
        expect(result.row?.lastMoveTime, c.lastMoveTime);
        expect(result.row?.lastClockWhite, c.cw);
        expect(result.row?.lastClockBlack, c.cb);
        expect(result.row?.players, c.players);
      });
    }

    final reducerCases = <
      ({
        String name,
        DirectStreamGameState? current,
        DirectStreamGameState incoming,
        bool isSnapshot,
        bool awaitingSnapshot,
        bool corrected,
        bool accepted,
        bool expectedCorrection,
        int expectedPly,
        String? expectedStatus,
        String? expectedFen,
        String? expectedMoveTime,
      })
    >[
      (
        name: 'first message accepted',
        current: null,
        incoming: stream(epoch: 1, v: 5, ply: 1, fen: f1, lastMoveTime: tMove),
        isSnapshot: true,
        awaitingSnapshot: true,
        corrected: false,
        accepted: true,
        expectedCorrection: false,
        expectedPly: 1,
        expectedStatus: '*',
        expectedFen: f1,
        expectedMoveTime: tMove,
      ),
      (
        name: 'same epoch, higher v, higher ply accepted',
        current: stream(epoch: 1, v: 5, ply: 2, fen: f2, lastMoveTime: tMove),
        incoming: stream(
          epoch: 1,
          v: 6,
          ply: 3,
          fen: f3Nf3,
          lastMoveTime: tMove,
        ),
        isSnapshot: false,
        awaitingSnapshot: false,
        corrected: false,
        accepted: true,
        expectedCorrection: false,
        expectedPly: 3,
        expectedStatus: '*',
        expectedFen: f3Nf3,
        expectedMoveTime: tMove,
      ),
      (
        name: 'same epoch, lower v, higher ply rejected',
        current: stream(
          epoch: 1,
          v: 10,
          ply: 2,
          fen: f2,
          lastMoveTime: tMove,
        ),
        incoming: stream(
          epoch: 1,
          v: 9,
          ply: 3,
          fen: f3Nf3,
          lastMoveTime: tMove,
        ),
        isSnapshot: false,
        awaitingSnapshot: false,
        corrected: false,
        accepted: false,
        expectedCorrection: false,
        expectedPly: 2,
        expectedStatus: '*',
        expectedFen: f2,
        expectedMoveTime: tMove,
      ),
      (
        name: 'lower epoch rejected even with higher v and ply',
        current: stream(epoch: 2, v: 1, ply: 1, fen: f1, lastMoveTime: tMove),
        incoming: stream(
          epoch: 1,
          v: 99,
          ply: 3,
          fen: f3Nf3,
          lastMoveTime: tMove,
        ),
        isSnapshot: false,
        awaitingSnapshot: false,
        corrected: false,
        accepted: false,
        expectedCorrection: false,
        expectedPly: 1,
        expectedStatus: '*',
        expectedFen: f1,
        expectedMoveTime: tMove,
      ),
      (
        name: 'Fault B: same epoch, higher v, lower ply takeback with mt: null accepted',
        current: stream(
          epoch: 1,
          v: 10,
          ply: 3,
          fen: f3Nf3,
          lastMoveTime: tMove,
        ),
        incoming: stream(
          epoch: 1,
          v: 11,
          ply: 2,
          fen: f2,
          lastMove: 'e7e5',
          lastMoveTime: null,
          clearMoveTime: true,
        ),
        isSnapshot: false,
        awaitingSnapshot: false,
        corrected: false,
        accepted: true,
        expectedCorrection: true,
        expectedPly: 2,
        expectedStatus: '*',
        expectedFen: f2,
        expectedMoveTime: null,
      ),
      (
        name: 'Fault D: mistaken 1-0 overwritten by * at higher v',
        current: stream(
          epoch: 1,
          v: 10,
          ply: 2,
          fen: f2,
          status: '1-0',
          lastMoveTime: tMove,
        ),
        incoming: stream(
          epoch: 1,
          v: 11,
          ply: 3,
          fen: f3Nf3,
          status: '*',
          lastMoveTime: tMove,
        ),
        isSnapshot: false,
        awaitingSnapshot: false,
        corrected: false,
        accepted: true,
        expectedCorrection: true,
        expectedPly: 3,
        expectedStatus: '*',
        expectedFen: f3Nf3,
        expectedMoveTime: tMove,
      ),
      (
        name: 'Rule 3: post-reconnect d with lower ply before snapshot rejected',
        current: stream(
          epoch: 1,
          v: 10,
          ply: 3,
          fen: f3Nf3,
          lastMoveTime: tMove,
        ),
        incoming: stream(epoch: 1, v: 11, ply: 2, fen: f2, lastMoveTime: tMove),
        isSnapshot: false,
        awaitingSnapshot: true,
        corrected: false,
        accepted: false,
        expectedCorrection: false,
        expectedPly: 3,
        expectedStatus: '*',
        expectedFen: f3Nf3,
        expectedMoveTime: tMove,
      ),
      (
        name: 'Rule 3: post-reconnect snapshot with lower ply accepted',
        current: stream(
          epoch: 1,
          v: 10,
          ply: 3,
          fen: f3Nf3,
          lastMoveTime: tMove,
        ),
        incoming: stream(epoch: 1, v: 11, ply: 2, fen: f2, lastMoveTime: tMove),
        isSnapshot: true,
        awaitingSnapshot: true,
        corrected: false,
        accepted: true,
        expectedCorrection: true,
        expectedPly: 2,
        expectedStatus: '*',
        expectedFen: f2,
        expectedMoveTime: tMove,
      ),
      (
        name:
            'same epoch, equal v, d frame after viewport change accepted in order',
        current: stream(epoch: 1, v: 10, ply: 2, fen: f2, lastMoveTime: tMove),
        incoming: stream(
          epoch: 1,
          v: 10,
          ply: 3,
          fen: f3Nf3,
          lastMoveTime: tMove,
        ),
        isSnapshot: false,
        awaitingSnapshot: false,
        corrected: false,
        accepted: true,
        expectedCorrection: false,
        expectedPly: 3,
        expectedStatus: '*',
        expectedFen: f3Nf3,
        expectedMoveTime: tMove,
      ),
      (
        name:
            'same epoch, equal v, d frame re-covering unchanged board accepted',
        current: stream(epoch: 1, v: 10, ply: 2, fen: f2, lastMoveTime: tMove),
        incoming: stream(epoch: 1, v: 10, ply: 2, fen: f2, lastMoveTime: tMove),
        isSnapshot: false,
        awaitingSnapshot: false,
        corrected: false,
        accepted: true,
        expectedCorrection: false,
        expectedPly: 2,
        expectedStatus: '*',
        expectedFen: f2,
        expectedMoveTime: tMove,
      ),
    ];

    for (final c in reducerCases) {
      test('reducer: ${c.name}', () {
        final result = acceptDirectStreamMessage(
          current: c.current,
          incoming: c.incoming,
          isSnapshot: c.isSnapshot,
          awaitingPostReconnectSnapshot: c.awaitingSnapshot,
          corrected: c.corrected,
        );
        expect(result.accepted, c.accepted);
        expect(result.isCorrection, c.expectedCorrection);
        expect(result.state.ply, c.expectedPly);
        expect(result.state.status, c.expectedStatus);
        expect(result.state.fen, c.expectedFen);
        expect(result.state.lastMoveTime, c.expectedMoveTime);
      });
    }
  });

  // Verbatim acceptance tests from c0767dfa (branch t3/direct-stream-acceptance-tests, 9ac64400).
  group('direct broadcast acceptance tests (9ac64400)', () {
    const f38 = 'rnbqkbnr/pp1ppppp/8/2p5/4P3/8/PPPP1PPP/RNBQKBNR w KQkq - 0 2';
    const f3 = 'rnbqkbnr/pp1ppppp/8/2p5/4P3/5N2/PPPP1PPP/RNBQKB1R b KQkq - 1 2';
    const f3b =
        'rnbqkbnr/pp1ppppp/8/2p5/4P3/2N5/PPPP1PPP/R1BQKBNR b KQkq - 1 2';
    const pgn3 = '1. e4 c5 2. Nf3 *';
    Map<String, dynamic> db({
      String fen = f3,
      String pgn = pgn3,
      String lm = 'g1f3',
      String? time = '2026-12-29T12:00:10.123456+00:00',
      num cw = 170,
      num cb = 160,
      String status = '*',
      int wc = 17000,
      int bc = 16000,
    }) => {
      'id': 'g',
      'tour_id': 't',
      'round_id': 'r',
      'round_slug': 'r',
      'tour_slug': 't',
      'name': 'A - B',
      'search': ['A - B'],
      'board_nr': 1,
      'pgn': pgn,
      'fen': fen,
      'last_move': lm,
      'last_move_time': time,
      'last_clock_white': cw,
      'last_clock_black': cb,
      'status': status,
      'players': [
        {
          'name': 'Aa, A',
          'title': 'GM',
          'rating': 2700,
          'fed': 'NOR',
          'fideId': 1,
          'clock': wc,
        },
        {
          'name': 'Bb, B',
          'title': 'GM',
          'rating': 2600,
          'fed': 'IND',
          'fideId': 2,
          'clock': bc,
        },
      ],
    };
    LiveGameUpdate d(String line) =>
        (parseDirectBroadcastFrame('{"t":"d","v":9,"b":[$line]}')!
                as DirectDeltaFrame)
            .boards
            .single
            .let(
              (b) => b.toLiveGameUpdate(
                isSnapshot: false,
                isCorrection: b.corrected,
              ),
            );

    final base = GamesTourModel.fromGame(Games.fromJson(db()));
    final row = LiveGameUpdate.fromRow(db());
    GamesTourModel card(LiveGameUpdate u, [GamesTourModel? b]) =>
        mergeLiveGameUpdateWithBase(
          baseGame: b ?? base,
          update: u,
          serverConfirmed: u.isDirectCorrection,
        );

    test(
      'small: the centisecond clock follows a move, not the last database row',
      () {
        const f4 =
            'rnbqkbnr/pp2pppp/3p4/2p5/4P3/5N2/PPPP1PPP/RNBQKB1R w KQkq - 0 3';
        final m = mergeDirectDeltaOntoRow(
          delta: d(
            '{"id":"g","ply":4,"n":1,"fen":"$f4","lm":"d7d6","st":"*","cw":170,"cb":95,"mt":1798545700000,"tt":65}',
          ),
          current: row,
        );
        final c = card(m);
        expect(c.blackClockCentiseconds, 9500);
      },
    );
    test('A: a late result marked corrected, same position, keeps the moves', () {
      final m = mergeDirectDeltaOntoRow(
        delta: d(
          '{"id":"g","ply":3,"corrected":true,"n":1,"fen":"$f3","lm":"g1f3","st":"1/2-1/2","cw":170,"cb":160,"mt":null,"tt":3,"w":"Aa, A","bl":"Bb, B"}',
        ),
        current: row,
      );
      final c = card(m);
      expect(c.pgn, isNotNull);
      expect(c.gameStatus, GameStatus.draw);
    });
    test('B: a move taken back without a move time stays back', () {
      final back = mergeDirectDeltaOntoRow(
        delta: d(
          '{"id":"g","ply":2,"corrected":true,"n":1,"fen":"$f38","lm":"c7c5","st":"*","cw":175,"cb":160,"mt":null}',
        ),
        current: row,
      );
      final next = mergeDbRowWithDirectUpdate(
        dbRow: row,
        current: back,
        directStreamAlive: true,
      );
      expect(next.fen, f38);
    });
    test(
      'C: another move after the one taken back beats a late row of the old line',
      () {
        final back = mergeDirectDeltaOntoRow(
          delta: d(
            '{"id":"g","ply":2,"corrected":true,"n":1,"fen":"$f38","lm":"c7c5","st":"*","mt":1798545620000}',
          ),
          current: row,
        );
        final other = mergeDirectDeltaOntoRow(
          delta: d(
            '{"id":"g","ply":3,"n":1,"fen":"$f3b","lm":"b1c3","st":"*","mt":1798545630000}',
          ),
          current: back,
        );
        const f4 =
            'rnbqkbnr/pp2pppp/3p4/2p5/4P3/5N2/PPPP1PPP/RNBQKB1R w KQkq - 0 3';
        final late = LiveGameUpdate.fromRow(
          db(fen: f4, pgn: '1. e4 c5 2. Nf3 d6 *', lm: 'd7d6'),
        );
        final next = mergeDbRowWithDirectUpdate(
          dbRow: late,
          current: other,
          directStreamAlive: true,
        );
        expect(next.lastMove, 'b1c3');
      },
    );
    test('D: a result entered by mistake goes when play goes on', () {
      final done = mergeDirectDeltaOntoRow(
        delta: d('{"id":"g","ply":3,"n":1,"fen":"$f3","lm":"g1f3","st":"1-0"}'),
        current: row,
      );
      const f4 =
          'rnbqkbnr/pp2pppp/3p4/2p5/4P3/5N2/PPPP1PPP/RNBQKB1R w KQkq - 0 3';
      final on = mergeDirectDeltaOntoRow(
        delta: d(
          '{"id":"g","ply":4,"n":1,"fen":"$f4","lm":"d7d6","st":"*","cb":150,"mt":1798545700000}',
        ),
        current: done,
      );
      final next = mergeDbRowWithDirectUpdate(
        dbRow: LiveGameUpdate.fromRow(
          db(
            fen: f4,
            pgn: '1. e4 c5 2. Nf3 d6 *',
            lm: 'd7d6',
            time: '2026-12-29T12:01:40.000+00:00',
          ),
        ),
        current: on,
        directStreamAlive: true,
      );
      expect(next.status, '*');
    });
    test('E: boards added while the line opens are asked for at hello; '
        'G: an unknown message does not cut the line', () {
      fakeAsync((async) {
        final t = _AcceptanceTransport();
        final hub = DirectBroadcastStreamHub(
          transport: t,
          eligibility: DirectBroadcastEligibility(resolver: (_, _) async => true),
        );
        final s = hub.subscribeRound(
          roundId: 'r',
          boardNrs: {1},
          gameIds: {'g1'},
          onDelta: (_) {},
        );
        async.elapse(const Duration(milliseconds: 100));
        s.updateViewport({1, 2, 3}, {'g1', 'g2', 'g3'});
        async.elapse(const Duration(seconds: 1));
        t.last.add(
          '{"t":"hello","round":"r","v":1,"boards":3,"streamId":"x","epoch":1}',
        );
        t.last.add('{"t":"snapshot","v":1,"b":[{"id":"g1","n":1,"ply":2}]}');
        var s2 = 0;
        while (!t.asked.skip(1).any((q) => q.contains('1-3')) &&
            t.posts.isEmpty &&
            s2 < 60) {
          async.elapse(const Duration(seconds: 1));
          s2++;
        }
        expect(
          s2,
          lessThanOrEqualTo(1),
          reason: 'boards 2 and 3 waited for a new connection',
        );
        t.asked.clear();
        for (var i = 0; i < 60; i++) {
          t.last.add(
            '{"t":"hello","round":"r","v":1,"boards":3,"streamId":"x","epoch":1}',
          );
          t.last.add('{"t":"news","v":1}');
          async.elapse(const Duration(seconds: 1));
        }
        expect(t.asked.length, lessThanOrEqualTo(3));
        hub.dispose();
      });
    });
    test('F: after a short break a board without a new move is covered at once', () {
      fakeAsync((async) {
        final t = _AcceptanceTransport();
        final hub = DirectBroadcastStreamHub(
          transport: t,
          eligibility: DirectBroadcastEligibility(resolver: (_, _) async => true),
        );
        hub.subscribeRound(
          roundId: 'r',
          boardNrs: {1, 2},
          gameIds: {'g1', 'g2'},
          onDelta: (_) {},
        );
        async.elapse(const Duration(milliseconds: 100));
        t.last.add('{"t":"hello","round":"r","v":5,"streamId":"x","epoch":1}');
        t.last.add(
          '{"t":"snapshot","v":5,"b":[{"id":"g1","n":1,"ply":2},{"id":"g2","n":2,"ply":2}]}',
        );
        async.elapse(const Duration(seconds: 1));
        t.last.close();
        async.elapse(const Duration(seconds: 3));
        t.last.add(
          '{"t":"hello","round":"r","v":6,"resumed":true,"streamId":"y","epoch":1}',
        );
        // The real server, 2026-12-29: a resume brings a snapshot of only the
        // boards that changed meanwhile.
        t.last.add('{"t":"snapshot","v":6,"b":[{"id":"g1","n":1,"ply":3}]}');
        final lines = t.asked.length;
        async.elapse(const Duration(seconds: 1));
        expect(
          (hub.isGameStreamAlive('g1'), hub.isGameStreamAlive('g2')),
          (true, true),
        );
        async.elapse(const Duration(seconds: 20));
        expect(t.asked.length, lines, reason: 'no second full connection');
        hub.dispose();
      });
    });
  });
}

extension _AcceptanceLet<T> on T {
  R let<R>(R Function(T) f) => f(this);
}

class _AcceptanceTransport implements DirectBroadcastTransport {
  final asked = <String>[], posts = <String>[];
  late StreamController<String> last;
  @override
  Future<DirectBroadcastStreamConnection> open(
    Uri uri, {
    Duration connectTimeout = Duration.zero,
  }) async {
    asked.add(uri.query);
    last = StreamController<String>();
    final c = _AcceptanceConnection(last);
    await Future<void>.delayed(const Duration(milliseconds: 500));
    return c;
  }

  @override
  Future<bool> postViewport(
    Uri uri, {
    required String streamId,
    required String? boards,
    Duration timeout = Duration.zero,
  }) async {
    posts.add('$boards');
    return true;
  }

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _AcceptanceConnection implements DirectBroadcastStreamConnection {
  _AcceptanceConnection(this.c);
  final StreamController<String> c;
  @override
  Stream<String> get lines => c.stream;
  @override
  Future<void> close() async {}
}

GamesTourModel _directCardGame({
  required String id,
  required int boardNr,
  required String fen,
  required String pgn,
  required String lastMove,
  required DateTime lastMoveTime,
}) {
  return GamesTourModel(
    gameId: id,
    whitePlayer: PlayerCard(
      name: 'White',
      federation: '',
      title: '',
      rating: 2500,
      countryCode: '',
      team: null,
    ),
    blackPlayer: PlayerCard(
      name: 'Black',
      federation: '',
      title: '',
      rating: 2500,
      countryCode: '',
      team: null,
    ),
    whiteTimeDisplay: '--:--',
    blackTimeDisplay: '--:--',
    whiteClockCentiseconds: 0,
    blackClockCentiseconds: 0,
    whiteClockSeconds: 180,
    blackClockSeconds: 180,
    gameStatus: GameStatus.ongoing,
    fen: fen,
    pgn: pgn,
    lastMove: lastMove,
    lastMoveTime: lastMoveTime,
    roundId: 'round-1',
    tourId: 'tour-1',
    boardNr: boardNr,
  );
}

class _CountingBatchGameStreamRepository extends GameStreamRepository {
  _CountingBatchGameStreamRepository(
    this.batchStream, {
    this.statesAnswer = const {},
    this.rowsAnswer = const {},
  });

  final Stream<Map<String, LiveGameUpdate>> batchStream;
  final Map<String, LiveGameState> statesAnswer;
  final Map<String, LiveGameUpdate> rowsAnswer;
  int fetchCurrentCount = 0;
  int fetchBatchCount = 0;
  int fetchStatesCount = 0;

  @override
  Stream<Map<String, LiveGameUpdate>> subscribeToLiveGameUpdatesBatch(
    List<String> gameIds,
  ) => batchStream;

  @override
  Future<LiveGameUpdate?> fetchCurrentLiveGameUpdate(String gameId) async {
    fetchCurrentCount++;
    return rowsAnswer[gameId];
  }

  @override
  Future<Map<String, LiveGameUpdate>> fetchCurrentLiveGameUpdates(
    List<String> gameIds,
  ) async {
    fetchBatchCount++;
    return rowsAnswer;
  }

  @override
  Future<Map<String, LiveGameState>> fetchLiveGameStates(
    Set<String> gameIds,
  ) async {
    fetchStatesCount++;
    return statesAnswer;
  }
}

class _FakeDirectTransport implements DirectBroadcastTransport {
  final List<Uri> openedUris = [];
  final List<_FakeDirectConnection> connections = [];
  final List<String?> postedViewports = [];
  Future<DirectBroadcastStreamConnection> Function(Uri uri)? onOpen;

  _FakeDirectConnection addConnection() {
    final conn = _FakeDirectConnection();
    connections.add(conn);
    return conn;
  }

  @override
  Future<DirectBroadcastStreamConnection> open(
    Uri uri, {
    Duration connectTimeout = const Duration(seconds: 6),
  }) async {
    openedUris.add(uri);
    final handler = onOpen;
    if (handler != null) return handler(uri);
    return addConnection();
  }

  @override
  Future<bool> postViewport(
    Uri uri, {
    required String streamId,
    required String? boards,
    Duration timeout = const Duration(seconds: 5),
  }) async {
    postedViewports.add(boards);
    return true;
  }
}

class _FakeDirectConnection implements DirectBroadcastStreamConnection {
  final StreamController<String> _lines = StreamController<String>();
  bool closed = false;

  @override
  Stream<String> get lines => _lines.stream;

  void emitLine(String line) {
    if (!closed && !_lines.isClosed) _lines.add(line);
  }

  void emitHello({
    required String roundId,
    required int epoch,
    int version = 0,
    bool resumed = false,
  }) {
    emitLine(
      jsonEncode(<String, Object?>{
        't': 'hello',
        'round': roundId,
        'v': version,
        'boards': 1,
        'heartbeat': 30000,
        'resumed': resumed,
        'streamId': 'stream-$epoch',
        'epoch': epoch,
        'viewport': 1,
        'clamped': false,
        'missing': 0,
        'maxViewport': 250,
      }),
    );
  }

  void emitSnapshot({
    required int version,
    required List<Map<String, Object?>> boards,
  }) {
    emitLine(
      jsonEncode(<String, Object?>{'t': 'snapshot', 'v': version, 'b': boards}),
    );
  }

  void emitDelta({
    required int version,
    required List<Map<String, Object?>> boards,
  }) {
    emitLine(jsonEncode(<String, Object?>{'t': 'd', 'v': version, 'b': boards}));
  }

  @override
  Future<void> close() async {
    if (closed) return;
    closed = true;
    await _lines.close();
  }
}
