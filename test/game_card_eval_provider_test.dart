import 'dart:async';

import 'package:chessever/repository/gamebase/gamebase_repository.dart';
import 'package:chessever/repository/lichess/cloud_eval/cloud_eval.dart';
import 'package:chessever/repository/local_storage/local_eval/local_eval_cache.dart';
import 'package:chessever/screens/chessboard/provider/current_eval_provider.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

// Same position, different move clocks: one server/cache key.
const _fen = 'rnbqkbnr/pppppppp/8/8/4P3/8/PPPP1PPP/RNBQKBNR b KQkq - 0 1';
const _sameFenLater =
    'rnbqkbnr/pppppppp/8/8/4P3/8/PPPP1PPP/RNBQKBNR b KQkq - 4 9';

CloudEval _eval(int cp) => CloudEval(
  fen: _fen,
  knodes: 10,
  depth: 20,
  pvs: [Pv(moves: 'e7e5', cp: cp)],
  requestedMultiPv: 1,
);

class _Local extends Fake implements LocalEvalCache {
  final Map<String, CloudEval> stored = {};
  final List<String> saved = [];

  @override
  Future<CloudEval?> fetch(String fen, {int? multiPV, int minDepth = 0}) async =>
      stored[fen];

  @override
  Future<void> save(String fen, CloudEval eval, {int? multiPV}) async {
    saved.add(fen);
  }
}

class _Server extends Fake implements GamebaseRepository {
  _Server(this.answer);

  /// What the server answers, possibly after a delay.
  Future<CloudEval?> Function() answer;
  int calls = 0;

  @override
  Future<CloudEval?> getEvalByFen(String fen) {
    calls++;
    return answer();
  }
}

ProviderContainer _container(_Local local, _Server server) {
  final container = ProviderContainer(
    overrides: [
      localEvalCacheProvider.overrideWithValue(local),
      gamebaseRepositoryProvider.overrideWithValue(server),
    ],
  );
  addTearDown(container.dispose);
  return container;
}

void main() {
  setUp(resetGameCardEvalMemory);

  test('a locally cached eval is used without asking the server', () async {
    final local = _Local()..stored[_fen] = _eval(40);
    final server = _Server(() async => _eval(99));
    final container = _container(local, server);

    final eval = await container.read(gameCardEvalProvider(_fen).future);

    expect(eval.pvs.single.cp, 40);
    expect(server.calls, 0);
  });

  test('a cache miss is answered by the server and saved locally', () async {
    final local = _Local();
    final server = _Server(() async => _eval(55));
    final container = _container(local, server);

    final eval = await container.read(gameCardEvalProvider(_fen).future);

    expect(eval.pvs.single.cp, 55);
    expect(server.calls, 1);
    expect(local.saved, [_fen]);
  });

  test('a server miss shows no score and is not asked again soon', () async {
    final local = _Local();
    final server = _Server(() async => null);
    final container = _container(local, server);

    final first = await container.read(gameCardEvalProvider(_fen).future);
    // A card remount reaching the same position with other move clocks.
    final again = await container.read(
      gameCardEvalProvider(_sameFenLater).future,
    );

    expect(first.pvs, isEmpty);
    expect(again.pvs, isEmpty);
    expect(server.calls, 1);
  });

  test('cards showing the same position share one server request', () async {
    final local = _Local();
    final reply = Completer<CloudEval?>();
    final server = _Server(() => reply.future);
    final container = _container(local, server);

    final a = container.read(gameCardEvalProvider(_fen).future);
    final b = container.read(gameCardEvalProvider(_sameFenLater).future);
    await Future<void>.delayed(Duration.zero);
    reply.complete(_eval(70));

    expect((await a).pvs.single.cp, 70);
    expect((await b).pvs.single.cp, 70);
    expect(server.calls, 1);
  });

  test('the local-only provider never touches the server', () async {
    final local = _Local();
    final server = _Server(() async => _eval(10));
    final container = _container(local, server);

    final missing = await container.read(
      gameCardEvalLocalOnlyProvider(_fen).future,
    );
    expect(missing.pvs, isEmpty);
    expect(server.calls, 0);

    // Once the settled card fetched it, the scrolling card sees it too.
    await container.read(gameCardEvalProvider(_fen).future);
    container.invalidate(gameCardEvalLocalOnlyProvider(_fen));
    final remembered = await container.read(
      gameCardEvalLocalOnlyProvider(_fen).future,
    );
    expect(remembered.pvs.single.cp, 10);
    expect(server.calls, 1);
  });

  testWidgets('a missing eval is asked again while the card stays on screen', (
    tester,
  ) async {
    var now = DateTime(2026, 11, 14, 12);
    gameCardEvalClock = () => now;
    addTearDown(() => gameCardEvalClock = DateTime.now);
    final local = _Local();
    CloudEval? serverHas;
    final server = _Server(() async => serverHas);
    final container = _container(local, server);
    final sub = container.listen(gameCardEvalProvider(_fen), (_, _) {});
    addTearDown(sub.close);

    await tester.pump();
    expect(sub.read().valueOrNull?.pvs, isEmpty);
    expect(server.calls, 1);

    // The server analyses the live position a little later.
    serverHas = _eval(25);
    now = now.add(const Duration(seconds: 91));
    await tester.pump(const Duration(seconds: 91));
    sub.read();
    await tester.pump();
    await tester.pump();
    expect(sub.read().valueOrNull?.pvs.single.cp, 25);
    expect(server.calls, 2);

    container.dispose();
  });

  testWidgets('a slow server answer still reaches the card', (tester) async {
    final local = _Local();
    final reply = Completer<CloudEval?>();
    final server = _Server(() => reply.future);
    final container = _container(local, server);
    final sub = container.listen(gameCardEvalProvider(_fen), (_, _) {});
    addTearDown(sub.close);

    // The card stops waiting after 5 s and shows no score...
    await tester.pump(const Duration(seconds: 6));
    expect(sub.read().valueOrNull?.pvs, isEmpty);

    // ...and picks the answer up when it lands. The provider invalidates
    // itself; reading it runs the rebuild, which finds the answer in memory.
    reply.complete(_eval(-30));
    await tester.pump();
    sub.read();
    await tester.pump();
    await tester.pump();
    expect(sub.read().valueOrNull?.pvs.single.cp, -30);
    expect(server.calls, 1);

    container.dispose();
    await tester.pump(const Duration(seconds: 30));
  });
}
