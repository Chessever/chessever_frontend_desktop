import 'dart:async';

import 'package:chessever/desktop/services/engine/stockfish_facade.dart';
import 'package:chessever/desktop/state/board_eval.dart';
import 'package:chessever/repository/eval/server_eval.dart';
import 'package:chessever/repository/lichess/cloud_eval/cloud_eval.dart';
import 'package:chessever/screens/chessboard/provider/stockfish_singleton.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

// The two positions from the 2026-12-10 incident, recorded from the bundled
// desktop Stockfish 19: the parent at depth 37 scores cp 0 with 42...Qc3
// (c7c3) as its first line; a cold search of the child at depth 24 scores
// about cp -126, which is the jump users saw.
const _parentFen = '6k1/2q2pb1/3Np2p/p2pP1p1/P5P1/1P5P/4QPK1/8 b - - 8 42';
const _childFen = '6k1/5pb1/3Np2p/p2pP1p1/P5P1/1Pq4P/4QPK1/8 w - - 9 43';
const _parentLine = 'c7c3 e2b5 c3e5 b5e8 g8h7 e8d7 d5d4 d6f7 e5e4 g2g1';

const _config = BoardEvalConfig(
  enabled: true,
  searchTimeIndex: 0,
  principalVariationIndex: 1, // 2 lines
);

CloudEval _eval(int depth, List<Pv> pvs) =>
    CloudEval(fen: _childFen, knodes: 100, depth: depth, pvs: pvs);

Pv _pv(int cp, String moves) => Pv(cp: cp, moves: moves);

class _Engine implements Stockfish {
  final output = StreamController<String>.broadcast();
  final commands = <String>[];

  @override
  final ValueNotifier<StockfishState> state = ValueNotifier<StockfishState>(
    StockfishState.ready,
  );

  @override
  Stream<String> get stdout => output.stream;

  @override
  set stdin(String command) {
    commands.add(command);
    if (command == 'isready') output.add('readyok');
    if (command == 'stop') output.add('bestmove e2b5');
  }

  List<String> get searches =>
      commands.where((c) => c.startsWith('go ')).toList();

  @override
  void dispose() => state.value = StockfishState.disposed;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Future<void> _settle() async {
  await pumpEventQueue();
  await Future<void>.delayed(const Duration(milliseconds: 120));
  await pumpEventQueue();
}

({
  _Engine engine,
  ProviderContainer container,
  ProviderSubscription<BoardEvalState> eval,
})
_harness(
  String fen, {
  required ServerEvalFetcher serverFetch,
  ServerEvalFetcher? supabaseFetch,
}) {
  final engine = _Engine();
  final stockfish = StockfishSingleton.withEngineForTesting(engine);
  final reader = ServerEvalReader(
    gamebaseFetcher: serverFetch,
    supabaseFetcher: supabaseFetch,
  );
  final container = ProviderContainer(
    overrides: [
      boardEvalProvider.overrideWith(
        (ref, f) => BoardEvalNotifier(
          ref,
          f,
          _config,
          stockfish: stockfish,
          serverReader: reader,
        ),
      ),
    ],
  );
  final eval = container.listen<BoardEvalState>(
    boardEvalProvider(fen),
    (_, _) {},
    fireImmediately: true,
  );
  addTearDown(() async {
    eval.close();
    container.dispose();
    await _settle();
    await engine.output.close();
    engine.state.dispose();
  });
  return (engine: engine, container: container, eval: eval);
}

void main() {
  setUp(resetLastBoardReadingForTest);
  tearDown(resetLastBoardReadingForTest);

  group('continuity seed (recorded fixture)', () {
    const parent = BoardEvalState(
      pvs: <BoardPv>[
        BoardPv(evaluation: 0.0, mate: null, moves: _parentLine),
        BoardPv(evaluation: 0.1, mate: null, moves: 'd5d4 e2b5 c3e5'),
      ],
      isEvaluating: true,
      depth: 37,
    );

    test('the played predicted move seeds the child at depth 36, cp 0', () {
      final seed = seededChildBoardEval(
        parentFen: _parentFen,
        parent: parent,
        childFen: _childFen,
      );
      expect(seed, isNotNull);
      expect(seed!.depth, 36);
      expect(seed.evaluation, 0.0);
      expect(seed.pvs.single.moves, startsWith('e2b5 c3e5'));
      expect(seed.pvs.single.moves, isNot(startsWith('c7c3')));
    });

    test('a move that was in no shown line seeds nothing', () {
      final seed = seededChildBoardEval(
        parentFen: _parentFen,
        parent: parent,
        childFen: '7k/2q2pb1/3Np2p/p2pP1p1/P5P1/1P5P/4QPK1/8 w - - 9 43',
      );
      expect(seed, isNull);
    });

    test('a depth-1 parent has nothing deeper to pass on', () {
      final seed = seededChildBoardEval(
        parentFen: _parentFen,
        parent: parent.copyWith(depth: 1),
        childFen: _childFen,
      );
      expect(seed, isNull);
    });
  });

  group('deepest wins across sources', () {
    final server = _eval(39, [_pv(0, 'e2b5 c3e5'), _pv(12, 'g2g3 g8h7')]);
    final shallowLocal = _eval(24, [_pv(-110, 'e2b5 d6f7')]);
    final deeperLocal = _eval(40, [_pv(-30, 'e2b5 c3e5 b5e8')]);

    test('pickDeeperCloudEval: depth first, then lines', () {
      expect(pickDeeperCloudEval(server, shallowLocal), same(server));
      expect(pickDeeperCloudEval(shallowLocal, server), same(server));
      expect(pickDeeperCloudEval(server, deeperLocal), same(deeperLocal));
      final moreLines = _eval(39, [
        _pv(0, 'e2b5 c3e5'),
        _pv(12, 'g2g3 g8h7'),
        _pv(20, 'e5e6 g8h7'),
      ]);
      expect(pickDeeperCloudEval(server, moreLines), same(moreLines));
      expect(pickDeeperCloudEval(null, server), same(server));
      expect(pickDeeperCloudEval(server, null), same(server));
    });

    test('serverEvalIsSufficient matches the contract bar', () {
      expect(serverEvalIsSufficient(server, desiredLines: 2), isTrue);
      expect(serverEvalIsSufficient(server, desiredLines: 3), isFalse);
      final belowBar = _eval(12, [_pv(-110, 'e2b5 d6f7')]);
      expect(serverEvalIsSufficient(belowBar, desiredLines: 1), isFalse);
      final duplicateFirstMoves = _eval(39, [
        _pv(0, 'e2b5 c3e5'),
        _pv(5, 'e2b5 d6f7'),
      ]);
      expect(
        serverEvalIsSufficient(duplicateFirstMoves, desiredLines: 2),
        isFalse,
      );
      final mate = _eval(8, [
        Pv(cp: 100000, isMate: true, mate: 3, moves: 'e2b5 c3e5'),
        _pv(0, 'g2g3 g8h7'),
      ]);
      expect(serverEvalIsSufficient(mate, desiredLines: 2), isTrue);
      expect(serverEvalIsSufficient(null, desiredLines: 1), isFalse);
    });

    test('mergeBoardPvs keeps primary lines and only fills missing slots', () {
      const primary = <BoardPv>[
        BoardPv(evaluation: 0.0, mate: null, moves: 'e2b5 c3e5'),
        BoardPv(evaluation: 0.12, mate: null, moves: 'g2g3 g8h7'),
      ];
      const extras = <BoardPv>[
        BoardPv(evaluation: -1.1, mate: null, moves: 'e2b5 d6f7'),
        BoardPv(evaluation: -0.4, mate: null, moves: 'e5e6 g8h7'),
      ];
      final merged = mergeBoardPvs(
        primary: primary,
        extras: extras,
        desiredLines: 3,
      );
      expect(merged, hasLength(3));
      expect(merged[0].evaluation, 0.0); // never the shallow -1.1
      expect(merged[1].moves, startsWith('g2g3'));
      expect(merged[2].moves, startsWith('e5e6'));
    });
  });

  group('server reader and retry schedule', () {
    test(
      'gamebase first, Supabase only on a miss, adoption reported',
      () async {
        final adopted = <CloudEval>[];
        final serverRow = _eval(39, [_pv(0, 'e2b5 c3e5')]);
        final reader = ServerEvalReader(
          gamebaseFetcher: (_) async => null,
          supabaseFetcher: (_) async => serverRow,
          onServerEval: (_, eval) => adopted.add(eval),
        );
        expect(await reader.fetch(_childFen), same(serverRow));
        expect(adopted, [serverRow]);

        var supabaseCalls = 0;
        final gamebaseHit = ServerEvalReader(
          gamebaseFetcher: (_) async => serverRow,
          supabaseFetcher: (_) async {
            supabaseCalls++;
            return null;
          },
        );
        expect(await gamebaseHit.fetch(_childFen), same(serverRow));
        expect(supabaseCalls, 0);
      },
    );

    test('fetchLive waits 1s, 2s, 4s, 8s and stops when sufficient', () async {
      final sufficient = _eval(39, [_pv(0, 'e2b5 c3e5'), _pv(12, 'g2g3 g8h7')]);
      var calls = 0;
      final waits = <Duration>[];
      final adopted = <CloudEval>[];
      final reader = ServerEvalReader(
        gamebaseFetcher: (_) async {
          calls++;
          return calls >= 3 ? sufficient : null;
        },
      );

      final result = await reader.fetchLive(
        _childFen,
        desiredLines: 2,
        isCurrent: () => true,
        onResult: adopted.add,
        wait: (delay) async => waits.add(delay),
      );

      expect(result, same(sufficient));
      expect(calls, 3);
      expect(waits, const [Duration(seconds: 1), Duration(seconds: 2)]);
      expect(adopted, [sufficient]);
    });

    test('fetchLive gives up after the four retries', () async {
      var calls = 0;
      final waits = <Duration>[];
      final reader = ServerEvalReader(
        gamebaseFetcher: (_) async {
          calls++;
          return null;
        },
      );

      final result = await reader.fetchLive(
        _childFen,
        desiredLines: 2,
        isCurrent: () => true,
        wait: (delay) async => waits.add(delay),
      );

      expect(result, isNull);
      expect(calls, 5); // immediate read + 4 retries
      expect(waits, liveEvalRetryDelays);
    });

    test(
      'fetchLive stops retrying once the position is no longer current',
      () async {
        var calls = 0;
        var current = true;
        final reader = ServerEvalReader(
          gamebaseFetcher: (_) async {
            calls++;
            return null;
          },
        );

        final result = await reader.fetchLive(
          _childFen,
          desiredLines: 2,
          isCurrent: () => current,
          wait: (delay) async => current = false,
        );

        expect(result, isNull);
        expect(calls, 1);
      },
    );
  });

  group('board notifier integration', () {
    test(
      'a sufficient server row shows immediately and no engine starts',
      () async {
        final server = _eval(39, [
          _pv(0, 'e2b5 c3e5 b5e8'),
          _pv(12, 'g2g3 g8h7 e5e6'),
        ]);
        final h = _harness(_childFen, serverFetch: (_) async => server);
        await _settle();

        final state = h.eval.read();
        expect(state.depth, 39);
        expect(state.evaluation, 0.0);
        expect(state.pvs, hasLength(2));
        expect(state.isEvaluating, isFalse);
        expect(h.engine.searches, isEmpty);
      },
    );

    test('a shallow local search never replaces a deeper server row', () async {
      // One server line against a two-line preference: the engine runs,
      // but its depth-24 batch must not displace the depth-39 score.
      final server = _eval(39, [_pv(0, 'e2b5 c3e5 b5e8')]);
      final h = _harness(_childFen, serverFetch: (_) async => server);
      await _settle();
      expect(h.engine.searches, isNotEmpty);
      expect(h.eval.read().depth, 39);
      expect(h.eval.read().evaluation, 0.0);

      h.engine.output.add(
        'info depth 24 multipv 1 score cp -110 pv e2b5 d6f7 f7e6',
      );
      h.engine.output.add(
        'info depth 24 multipv 2 score cp -90 pv g2g4 e4e5 g4g5',
      );
      await _settle();

      var state = h.eval.read();
      expect(state.depth, 39);
      expect(state.evaluation, 0.0);
      expect(state.pvs.first.moves, startsWith('e2b5 c3e5'));
      // The local batch only filled the missing second line.
      expect(state.pvs, hasLength(2));
      expect(state.pvs[1].moves, startsWith('g2g4'));

      // Past the server depth the local search owns the board again.
      h.engine.output.add(
        'info depth 40 multipv 1 score cp -30 pv e2b5 c3e5 b5e8',
      );
      h.engine.output.add(
        'info depth 40 multipv 2 score cp -25 pv g2g4 e4e5 g4g5',
      );
      await _settle();

      state = h.eval.read();
      expect(state.depth, 40);
      expect(state.evaluation, -0.3);
    });

    test(
      'the child position is seeded from the parent line actually played',
      () async {
        final parent = _harness(_parentFen, serverFetch: (_) async => null);
        await _settle();
        parent.engine.output.add(
          'info depth 37 multipv 1 score cp 0 pv $_parentLine',
        );
        parent.engine.output.add(
          'info depth 37 multipv 2 score cp 10 pv d5d4 e2b5 c3e5',
        );
        await _settle();
        expect(parent.eval.read().depth, 37);
        expect(parent.eval.read().pvs.first.moves, startsWith('c7c3'));

        final child = _harness(_childFen, serverFetch: (_) async => null);
        await _settle();

        final seeded = child.eval.read();
        expect(seeded.depth, 36); // parent depth - 1, never depth 0
        expect(seeded.evaluation, 0.0); // never the cold -1.1
        expect(seeded.pvs.single.moves, startsWith('e2b5 c3e5'));
      },
    );
  });
}
