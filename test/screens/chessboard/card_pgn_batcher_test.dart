import 'package:chessever/screens/chessboard/provider/card_pgn_batcher.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('newest requests leave first, a released one never leaves', () {
    fakeAsync((async) {
      final sent = <List<String>>[];
      final batcher = CardPgnBatcher(
        fetch: (ids) async {
          sent.add(ids);
          return {for (final id in ids) id: 'pgn of $id'};
        },
        isHeld: () => false,
        batchSize: 2,
        maxConcurrentRequests: 1,
      );
      final answers = <String, String?>{};
      for (final id in ['a', 'b', 'c', 'd']) {
        batcher.request(id).then((pgn) => answers[id] = pgn);
      }
      batcher.release('a');

      async.elapse(const Duration(seconds: 1));

      expect(sent, [
        ['d', 'c'],
        ['b'],
      ]);
      expect(answers, {'d': 'pgn of d', 'c': 'pgn of c', 'b': 'pgn of b'});
    });
  });

  test('nothing leaves while the list scrolls', () {
    fakeAsync((async) {
      var scrolling = true;
      final sent = <List<String>>[];
      final batcher = CardPgnBatcher(
        fetch: (ids) async {
          sent.add(ids);
          return const {};
        },
        isHeld: () => scrolling,
      );
      String? answer = 'unanswered';
      batcher.request('a').then((pgn) => answer = pgn);

      async.elapse(const Duration(seconds: 5));
      expect(sent, isEmpty);

      scrolling = false;
      async.elapse(const Duration(seconds: 1));
      expect(sent, [
        ['a'],
      ]);
      expect(answer, isNull, reason: 'a game the read did not find has no PGN');
    });
  });

  test('a failed batch fails its requests and the next one is sent', () {
    fakeAsync((async) {
      var fail = true;
      final batcher = CardPgnBatcher(
        fetch: (ids) async {
          if (fail) throw StateError('offline');
          return {for (final id in ids) id: 'pgn'};
        },
        isHeld: () => false,
      );
      Object? error;
      batcher.request('a').catchError((Object e) {
        error = e;
        return null;
      });
      async.elapse(const Duration(seconds: 1));
      expect(error, isA<StateError>());

      fail = false;
      String? answer;
      batcher.request('a').then((pgn) => answer = pgn);
      async.elapse(const Duration(seconds: 1));
      expect(answer, 'pgn');
    });
  });
}
