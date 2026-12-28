import 'dart:async';

import 'package:chessever/desktop/services/engine/engine_played.dart';
import 'package:chessever/repository/gamebase/gamebase_repository.dart';
import 'package:chessever/repository/gamebase/move_count_queue.dart';
import 'package:chessever/screens/gamebase/models/models.dart';
import 'package:chessever/screens/gamebase/providers/gamebase_providers.dart';
import 'package:dartchess/dartchess.dart';
import 'package:dio/dio.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

class _FailingGamebaseRepository extends GamebaseRepository {
  _FailingGamebaseRepository() : super(Dio(), baseUrl: 'http://localhost');

  @override
  Future<GamebaseResponse> getMoveAggregates({
    required String fen,
    List<String> moves = const [],
    String? playerId,
    TimeControl? timeControl,
    int? minRating,
    int? maxRating,
    String? color,
    String? result,
    int? yearFrom,
    int? yearTo,
    bool? isOnline,
  }) async {
    throw Exception('scripted aggregate failure');
  }
}

/// Answers when told to, and remembers what it was asked.
class _HeldGamebaseRepository extends GamebaseRepository {
  _HeldGamebaseRepository() : super(Dio(), baseUrl: 'http://localhost');

  final asked = <int>[];
  final _open = <Completer<GamebaseResponse>>[];

  Future<GamebaseResponse> _hold(List<String> moves) {
    asked.add(moves.length);
    final answer = Completer<GamebaseResponse>();
    _open.add(answer);
    return answer.future;
  }

  void answerNext() => _open
      .removeAt(0)
      .complete(
        const GamebaseResponse(
          status: 'success',
          data: GamebaseData(moves: []),
        ),
      );

  @override
  Future<GamebaseResponse> getMoveAggregates({
    required String fen,
    List<String> moves = const [],
    String? playerId,
    TimeControl? timeControl,
    int? minRating,
    int? maxRating,
    String? color,
    String? result,
    int? yearFrom,
    int? yearTo,
    bool? isOnline,
  }) => _hold(moves);

  @override
  Future<GamebaseResponse> getEngineMoveAggregates({
    required String fen,
    required List<String> moves,
  }) => _hold(moves);
}

final _line = [
  for (var i = 0; i < 40; i++) const ['g1f3', 'g8f6', 'f3g1', 'f6g8'][i % 4],
];

String _fenAt(int ply) {
  Position position = Chess.initial;
  for (final uci in _line.take(ply)) {
    position = position.play(NormalMove.fromUci(uci));
  }
  return position.fen;
}

extension on GamebaseExplorerNotifier {
  void goTo(int ply) =>
      setPositionWithMoves(_fenAt(ply), _line.take(ply).toList());
}

/// Boards of one window: each its own Explorer, all on one server.
void _window(
  int boards,
  void Function(
    FakeAsync async,
    _HeldGamebaseRepository server,
    ProviderContainer window,
    List<GamebaseExplorerNotifier> explorers,
  )
  body,
) {
  fakeAsync((async) {
    final server = _HeldGamebaseRepository();
    final window = ProviderContainer(
      overrides: [gamebaseRepositoryProvider.overrideWithValue(server)],
    );
    final scopes = [
      for (var i = 0; i < boards; i++)
        ProviderContainer(
          parent: window,
          overrides: [
            gamebaseExplorerProvider.overrideWith(GamebaseExplorerNotifier.new),
          ],
        )..listen(gamebaseExplorerProvider, (_, _) {}),
    ];
    body(async, server, window, [
      for (final scope in scopes) scope.read(gamebaseExplorerProvider.notifier),
    ]);
    for (final scope in scopes) {
      scope.dispose();
    }
    window.dispose();
  });
}

void main() {
  const second = Duration(seconds: 1);

  // One reader stepping through a game once took every database connection.
  test('twenty steps in four seconds ask once, for the last position', () {
    _window(1, (async, server, _, explorers) {
      final explorer = explorers.single..goTo(1);
      async.elapse(const Duration(milliseconds: 100));
      expect(server.asked, [1], reason: 'the first position asks at once');
      server.answerNext();
      async.elapse(second);

      for (var ply = 2; ply <= 21; ply++) {
        explorer.goTo(ply);
        async.elapse(const Duration(milliseconds: 200));
      }
      expect(server.asked, [1]);
      async.elapse(second);
      expect(server.asked, [1, 21]);
      expect(explorer.countsArrivedFor(_fenAt(21)), isFalse);
      server.answerNext();
      async.elapse(second);
      expect(explorer.countsArrivedFor(_fenAt(21)), isTrue);
      expect(server.asked, [1, 21], reason: 'nothing is counted ahead');
    });
  });

  test('steps slower than the wait still have one count on its way', () {
    _window(1, (async, server, _, explorers) {
      explorers.single.goTo(1);
      async.elapse(second);
      for (var ply = 2; ply <= 8; ply++) {
        explorers.single.goTo(ply);
        async.elapse(second);
      }
      expect(server.asked, [1]);
      server.answerNext();
      async.elapse(second);
      expect(server.asked, [1, 8]);
    });
  });

  test('two boards and Toby ask one at a time, only the newest waits', () {
    _window(2, (async, server, window, explorers) {
      final [left, right] = explorers;
      left.goTo(4);
      async.elapse(second);
      right.goTo(6);
      async.elapse(second);
      right.goTo(8);
      final toby = window.listen(
        enginePlayedProvider((fen: _fenAt(8), line: _line.take(8).join(' '))),
        (_, _) {},
      );
      async.elapse(second);
      expect(server.asked, [4]);
      server.answerNext();
      async.elapse(second);
      expect(server.asked, [4, 8]);
      server.answerNext();
      async.elapse(second);
      expect(server.asked, [4, 8], reason: 'both read the same answer');
      expect(toby.read().isLoading, isFalse);

      // A board whose question gave way asks again once it is back in front.
      right.goTo(10);
      async.elapse(second);
      left.goTo(12);
      async.elapse(second);
      right.goTo(14);
      async.elapse(second);
      server.answerNext();
      async.elapse(second);
      server.answerNext();
      async.elapse(second);
      expect(server.asked, [4, 8, 10, 14]);
      left.goTo(12);
      async.elapse(second);
      expect(server.asked, [4, 8, 10, 14, 12]);
    });
  });

  test('a count that takes longer than ten seconds lets the next one go', () {
    _window(1, (async, server, _, explorers) {
      explorers.single.goTo(1);
      async.elapse(second);
      explorers.single.goTo(2);
      async.elapse(const Duration(seconds: 8));
      expect(server.asked, [1]);
      async.elapse(const Duration(seconds: 4));
      expect(server.asked, [1, 2]);
    });
  });

  test('a clicked move asks at once after a pause, a replay does not ask', () {
    _window(1, (async, server, window, explorers) {
      final counts = window.read(moveCountQueueProvider);
      final explorer = explorers.single..goTo(1);
      async.elapse(second);
      server.answerNext();
      async.elapse(second);
      counts.moveChosen();
      explorer.goTo(2);
      async.elapse(const Duration(milliseconds: 100));
      expect(server.asked, [1, 2]);
      server.answerNext();
      async.elapse(second);

      counts.replaying = true;
      for (var ply = 3; ply <= 9; ply++) {
        explorer.goTo(ply);
        async.elapse(const Duration(milliseconds: 700));
      }
      expect(server.asked, [1, 2]);
      counts.replaying = false;
      explorer.replayStopped();
      async.elapse(const Duration(milliseconds: 500));
      expect(server.asked, [1, 2, 9]);
    });
  });

  test(
    'aggregate failures update state without leaking cleanup errors',
    () async {
      final container = ProviderContainer(
        overrides: [
          gamebaseRepositoryProvider.overrideWithValue(
            _FailingGamebaseRepository(),
          ),
        ],
      );
      addTearDown(container.dispose);
      final subscription = container.listen(
        gamebaseExplorerProvider,
        (_, __) {},
        fireImmediately: true,
      );
      addTearDown(subscription.close);

      await container.read(gamebaseExplorerProvider.notifier).refresh();
      await Future<void>.delayed(Duration.zero);

      final state = container.read(gamebaseExplorerProvider);
      expect(state.isLoading, isFalse);
      expect(state.error, contains('scripted aggregate failure'));
    },
  );
}
