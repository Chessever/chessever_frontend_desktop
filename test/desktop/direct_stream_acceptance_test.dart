// Acceptance cases for the direct broadcast stream, from the reading of #775 at
// efe6b439, where all of them fail. The messages are what counts: if the merge
// becomes one function, call that one instead. Belongs into an existing file
// before a merge (test budget).
import 'package:chessever/desktop/services/direct_broadcast_stream.dart';
import 'package:chessever/desktop/services/direct_broadcast_transport.dart';
import 'package:chessever/repository/supabase/game/game_stream_repository.dart';
import 'package:chessever/repository/supabase/game/games.dart';
import 'package:chessever/screens/chessboard/provider/game_pgn_stream_provider.dart';
import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever/screens/tour_detail/games_tour/widgets/game_card_wrapper/live_game_card_provider.dart';
import 'dart:async';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';

const f38 = 'rnbqkbnr/pp1ppppp/8/2p5/4P3/8/PPPP1PPP/RNBQKBNR w KQkq - 0 2';
const f3 = 'rnbqkbnr/pp1ppppp/8/2p5/4P3/5N2/PPPP1PPP/RNBQKB1R b KQkq - 1 2';
const f3b = 'rnbqkbnr/pp1ppppp/8/2p5/4P3/2N5/PPPP1PPP/R1BQKBNR b KQkq - 1 2';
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
LiveGameUpdate d(String line) => (parseDirectBroadcastFrame(
          '{"t":"d","v":9,"b":[$line]}',
        )!
        as DirectDeltaFrame)
    .boards
    .single
    .let(
      (b) => b.toLiveGameUpdate(isSnapshot: false, isCorrection: b.corrected),
    );

extension<T> on T {
  R let<R>(R Function(T) f) => f(this);
}

void main() {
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
      final t = _T();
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
      final t = _T();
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
}

class _T implements DirectBroadcastTransport {
  final asked = <String>[], posts = <String>[];
  late StreamController<String> last;
  @override
  Future<DirectBroadcastStreamConnection> open(
    Uri uri, {
    Duration connectTimeout = Duration.zero,
  }) async {
    asked.add(uri.query);
    last = StreamController<String>();
    final c = _C(last);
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

class _C implements DirectBroadcastStreamConnection {
  _C(this.c);
  final StreamController<String> c;
  @override
  Stream<String> get lines => c.stream;
  @override
  Future<void> close() async {}
}
