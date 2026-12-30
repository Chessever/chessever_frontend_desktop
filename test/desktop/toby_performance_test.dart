import 'package:chessever/desktop/services/engine/game_analysis_report.dart';
import 'package:chessever/desktop/services/engine/game_analysis_report_store.dart';
import 'package:chessever/desktop/services/engine/server_game_report.dart';
import 'package:chessever/desktop/services/toby/toby_performance.dart';
import 'package:chessever/desktop/services/toby/toby_prediction.dart';
import 'package:chessever/desktop/widgets/engine_panel.dart'
    show tobyRatingCells, tobyRatingSemanticsLabel;
import 'package:chessever/repository/gamebase/gamebase_repository.dart';
import 'package:flutter_test/flutter_test.dart';

const _start = 'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1';
const _afterE4 = 'rnbqkbnr/pppppppp/8/8/4P3/8/PPPP1PPP/RNBQKBNR b KQkq - 0 1';
const _afterE5 = 'rnbqkbnr/pppp1ppp/8/4p3/4P3/8/PPPP1PPP/RNBQKBNR w KQkq - 0 2';
const _afterNf3 =
    'rnbqkbnr/pppp1ppp/8/4p3/4P3/5N2/PPPP1PPP/RNBQKB1R b KQkq - 1 2';

GameReportLine _cp(int cp, [List<String> moves = const []]) =>
    GameReportLine(moves: moves, depth: 20, centipawns: cp);

GameReportLine _mate(int mate) =>
    GameReportLine(moves: const [], depth: 20, mate: mate);

GameReportPosition _at(String fen, List<GameReportLine> lines) =>
    GameReportPosition(fen: fen, lines: lines);

GameAnalysisReport _report(List<GameReportPosition> positions) =>
    GameAnalysisReport(
      fingerprint: 'fp-1',
      positions: positions,
      moves: const [],
      whiteAccuracy: 90,
      blackAccuracy: 80,
      generatedAt: DateTime.utc(2026),
    );

Map<String, dynamic> _side(
  int rating,
  String display, {
  String method = 'moves',
}) => {
  'rating': rating,
  'display': display,
  'method': method,
  'moves': 24,
  'sd': 180.5,
};

Map<String, dynamic> _body() => {
  'model': 'toby2-level-v1',
  'cadence': 'classical',
  'white': _side(2480, '2480', method: 'rated'),
  'black': _side(2550, '2500+'),
};

GamebaseTobyReply _reply(
  int? status, [
  Map<String, dynamic>? data,
  Duration? retryAfter,
]) => (statusCode: status, data: data, retryAfter: retryAfter);

TobyPerformanceRequest _request({
  int? whiteRating = 2500,
  String? timeControl = '5400+30',
  List<TobyMoveValues?>? values = const [(best: 30, played: 25), null],
}) => TobyPerformanceRequest(
  moves: const ['e2e4', 'e7e5'],
  values: values,
  whiteRating: whiteRating,
  timeControl: timeControl,
);

TobyPerformanceQuery _query({
  String? accountId = 'acct',
  TobyPerformanceRequest? request,
}) => TobyPerformanceQuery(
  fingerprint: 'fp-1',
  accountId: accountId,
  request: request ?? _request(),
);

void main() {
  setUp(tobyPerformanceMemory.clear);

  group('values from the report', () {
    test('mover terms: White as is, Black negated, played from the next '
        'position', () {
      final report = _report([
        _at(_start, [_cp(30)]),
        _at(_afterE4, [_cp(25)]),
        _at(_afterE5, [_cp(40)]),
      ]);
      expect(tobyPerformanceValues(report, const ['e2e4', 'e7e5']), [
        (best: 30, played: 25),
        (best: -25, played: -40),
      ]);
    });

    test(
      'prefers the played move\'s own MultiPV line, castling either way',
      () {
        final report = _report([
          _at(_start, [
            _cp(35, const ['d2d4']),
            _cp(20, const ['e2e4']),
          ]),
          _at(_afterE4, [_cp(-500)]),
        ]);
        expect(tobyPerformanceValues(report, const ['e2e4']), [
          (best: 35, played: 20),
        ]);

        const castled = 'r3k2r/8/8/8/8/8/8/R3K2R w KQkq - 0 1';
        final castle = _report([
          _at(castled, [
            _cp(10, const ['a1a8']),
            _cp(5, const ['e1g1']),
          ]),
          _at(castled.replaceFirst(' w ', ' b '), [_cp(-90)]),
        ]);
        expect(tobyPerformanceValues(castle, const ['e1h1']), [
          (best: 10, played: 5),
        ]);
      },
    );

    test('mates are ±10000 in the mover\'s terms; scores are clamped', () {
      final report = _report([
        _at(_afterE5, [_mate(3)]),
        _at(_afterNf3, [_mate(0)]),
        _at(_start, [_cp(-20000)]),
      ]);
      // Move 1 (White): best mate for White; played reaches a position where
      // the side to move (Black) is mated.
      // Move 2 (Black): best = -(+10000); played = -(-10000), clamped.
      expect(tobyPerformanceValues(report, const ['g1f3', 'b8c6']), [
        (best: 10000, played: 10000),
        (best: -10000, played: 10000),
      ]);
    });

    test('a missing evaluation is null, and so is a move past the report', () {
      final report = _report([
        _at(_start, [_cp(30)]),
        _at(_afterE4, [const GameReportLine(moves: [], depth: 0)]),
      ]);
      expect(tobyPerformanceValues(report, const ['e2e4', 'e7e5']), [
        null,
        null,
      ]);
    });
  });

  group('request', () {
    test('version 1 body with values and the raw game facts', () {
      final request = TobyPerformanceRequest(
        startFen: _start,
        moves: const ['e2e4', 'e7e5'],
        values: const [(best: 30, played: 25), null],
        whiteRating: 2500,
        blackRating: 0,
        timeControl: ' 5400+30 ',
        site: 'Wijk aan Zee',
      );
      expect(request.toBody(), {
        'version': 1,
        'moves': ['e2e4', 'e7e5'],
        'values': [
          {'best': 30, 'played': 25},
          null,
        ],
        'game': {
          'whiteRating': 2500,
          'blackRating': null,
          'timeControl': '5400+30',
          'category': null,
          'site': 'Wijk aan Zee',
          'event': null,
        },
      });
      expect(request.isSupported, isTrue);
    });

    test('values are left out when none is known or the lengths differ', () {
      expect(
        TobyPerformanceRequest(
          moves: const ['e2e4'],
          values: const [null],
        ).toBody().containsKey('values'),
        isFalse,
      );
      expect(
        TobyPerformanceRequest(
          moves: const ['e2e4', 'e7e5'],
          values: const [(best: 1, played: 1)],
        ).toBody().containsKey('values'),
        isFalse,
      );
    });

    test('forReport skips values when the report is not this game', () {
      final report = _report([
        _at(_start, [_cp(30)]),
      ]);
      final request = TobyPerformanceRequest.forReport(
        report,
        moves: const ['e2e4', 'e7e5'],
      );
      expect(request.values, isNull);
    });

    test('an empty or over-long game is not supported', () {
      expect(TobyPerformanceRequest(moves: const []).isSupported, isFalse);
      expect(
        TobyPerformanceRequest(
          moves: List.filled(tobyMaxMoves + 1, 'g1f3'),
        ).isSupported,
        isFalse,
      );
    });
  });

  group('parsing', () {
    test(
      'a null or malformed side has no estimate; a bad envelope is null',
      () {
        final performance =
            TobyPerformance.fromJson({
              ..._body(),
              'white': null,
              'black': {..._side(2100, '2100'), 'method': 'guess'},
            })!;
        expect(performance.white, isNull);
        expect(performance.black, isNull);
        expect(performance.hasEstimate, isFalse);
        expect(
          TobyPerformance.fromJson({..._body(), 'cadence': 'bullet'}),
          isNull,
        );
        expect(TobyPerformance.fromJson({..._body(), 'model': 3}), isNull);
        expect(TobyPerformance.fromJson('nope'), isNull);
      },
    );

    test('the report JSON field is optional', () {
      expect(tobyPerformanceFromServerJson(const {}), isNull);
      expect(
        tobyPerformanceFromServerJson({
          'tobyPerformance': _body(),
        })!.white!.rating,
        2480,
      );
    });
  });

  group('replies', () {
    test('200, 202, refusals and failures', () {
      expect(
        interpretTobyPerformanceReply(_reply(200, _body())),
        isA<TobyPerformanceReady>(),
      );
      expect(
        interpretTobyPerformanceReply(_reply(200, {'model': 'x'})),
        isA<TobyPerformanceFailed>().having((r) => r.retryable, 'retry', false),
      );
      final pending = interpretTobyPerformanceReply(
        _reply(202, {
          'status': 'pending',
          'progress': {'done': 8, 'total': 40},
        }, const Duration(seconds: 3)),
      );
      expect(
        pending,
        isA<TobyPerformancePending>()
            .having((r) => r.wait, 'wait', const Duration(seconds: 3))
            .having((r) => r.done, 'done', 8)
            .having((r) => r.total, 'total', 40),
      );
      expect(
        (interpretTobyPerformanceReply(
                  _reply(202, null, const Duration(minutes: 5)),
                )
                as TobyPerformancePending)
            .wait,
        const Duration(seconds: 30),
      );
      expect(
        interpretTobyPerformanceReply(_reply(401)),
        isA<TobyPerformanceDenied>().having((r) => r.signIn, 'signIn', true),
      );
      expect(
        interpretTobyPerformanceReply(
          _reply(403, {'error': 'premium_required'}),
        ),
        isA<TobyPerformanceDenied>().having((r) => r.signIn, 'signIn', false),
      );
      for (final status in [null, 429, 503]) {
        expect(
          interpretTobyPerformanceReply(_reply(status)),
          isA<TobyPerformanceFailed>().having((r) => r.retryable, 'r', true),
        );
      }
      expect(
        interpretTobyPerformanceReply(_reply(400)),
        isA<TobyPerformanceFailed>().having((r) => r.retryable, 'r', false),
      );
    });
  });

  group('row cells', () {
    test('hidden, loading, ready and a side without an estimate', () {
      expect(tobyRatingCells(null), isNull);
      expect(tobyRatingCells(TobyPerformanceState.unavailable), isNull);
      expect(tobyRatingCells(TobyPerformanceState.loading), (
        white: '…',
        black: '…',
        loading: true,
      ));
      final ready = TobyPerformance.fromJson({..._body(), 'white': null})!;
      expect(tobyRatingCells(TobyPerformanceState.ready(ready)), (
        white: 'N/A',
        black: '2500+',
        loading: false,
      ));
      final empty =
          TobyPerformance.fromJson({..._body(), 'white': null, 'black': null})!;
      expect(tobyRatingCells(TobyPerformanceState.ready(empty)), isNull);
      // Asked and nothing came: the row stays and says so.
      expect(tobyRatingCells(TobyPerformanceState.failed), (
        white: 'N/A',
        black: 'N/A',
        loading: false,
      ));
    });

    test('the screen-reader label says the state, never the glyph', () {
      String label(TobyPerformanceState? state) =>
          tobyRatingSemanticsLabel(state, white: 'Ada', black: 'Grace');
      expect(
        label(TobyPerformanceState.loading),
        startsWith('Toby rating: Ada loading, Grace loading.'),
      );
      expect(
        label(TobyPerformanceState.failed),
        startsWith('Toby rating: Ada not available, Grace not available.'),
      );
      final oneSide = TobyPerformance.fromJson({..._body(), 'white': null})!;
      expect(
        label(TobyPerformanceState.ready(oneSide)),
        startsWith('Toby rating: Ada not available, Grace 2500+.'),
      );
      expect(label(TobyPerformanceState.loading), isNot(contains('—')));
    });
  });

  group('basis', () {
    test('the game facts and the values are part of it', () {
      final base = _request();
      expect(_request().basis, base.basis);
      expect(_request(whiteRating: 2300).basis, isNot(base.basis));
      expect(_request(timeControl: '180+2').basis, isNot(base.basis));
      expect(
        _request(values: const [(best: 30, played: 0), null]).basis,
        isNot(base.basis),
      );
    });
  });

  group('memory', () {
    final performance = TobyPerformance.fromJson(_body())!;

    test('same moves, other ratings: no cross-hit', () {
      tobyPerformanceMemory.store(_query(), performance);
      expect(tobyPerformanceMemory.lookup(_query()), performance);
      expect(
        tobyPerformanceMemory.lookup(
          _query(request: _request(whiteRating: 2300)),
        ),
        isNull,
      );
      expect(
        tobyPerformanceMemory.lookup(
          _query(request: _request(timeControl: '180+2')),
        ),
        isNull,
      );
    });

    test('scoped by account', () {
      tobyPerformanceMemory.store(_query(), performance);
      expect(tobyPerformanceMemory.lookup(_query(accountId: 'other')), isNull);
      expect(tobyPerformanceMemory.lookup(_query(accountId: null)), isNull);
    });

    test('the Worker\'s estimate serves only the ratings it was sent', () {
      tobyPerformanceMemory.storeFromReport(
        'fp-1',
        performance,
        whiteRating: 2500,
      );
      expect(tobyPerformanceMemory.lookup(_query()), performance);
      expect(
        tobyPerformanceMemory.lookup(_query(accountId: 'other')),
        isNotNull,
      );
      expect(
        tobyPerformanceMemory.lookup(
          _query(request: _request(whiteRating: 2300)),
        ),
        isNull,
      );
    });
  });

  group('store', () {
    final basis = _request().basis;

    test('the estimate is kept beside the report, across a cold start and '
        'a second save in the session', () async {
      final store = GameAnalysisReportStore.memory();
      final report = _report([
        _at(_start, [_cp(30)]),
      ]);
      final performance = TobyPerformance.fromJson(_body())!;
      await store.save('acct', report);
      await store.saveTobyPerformance(
        'acct',
        'fp-1',
        performance,
        basis: basis,
      );
      await store.flush();

      store.clearHotCacheForTest();
      expect(
        await store.loadTobyPerformance('acct', 'fp-1', basis: basis),
        performance,
      );
      expect(
        await store.loadTobyPerformance('other', 'fp-1', basis: basis),
        isNull,
      );

      await store.save('acct', report);
      await store.flush();
      store.clearHotCacheForTest();
      expect((await store.load('acct', 'fp-1'))?.fingerprint, 'fp-1');
      expect(
        await store.loadTobyPerformance('acct', 'fp-1', basis: basis),
        performance,
      );
    });

    test('another basis (facts, values) never reads it', () async {
      final store = GameAnalysisReportStore.memory();
      final performance = TobyPerformance.fromJson(_body())!;
      await store.save(
        'acct',
        _report([
          _at(_start, [_cp(30)]),
        ]),
      );
      await store.saveTobyPerformance(
        'acct',
        'fp-1',
        performance,
        basis: basis,
      );
      await store.flush();
      final other = _request(whiteRating: 2300).basis;
      expect(
        await store.loadTobyPerformance('acct', 'fp-1', basis: other),
        isNull,
      );
      store.clearHotCacheForTest();
      expect(
        await store.loadTobyPerformance('acct', 'fp-1', basis: other),
        isNull,
      );
    });

    test('an estimate from another model is read again', () {
      final stored = desktopGameReportTobyPerformanceFromJson({
        'tobyPerformance': {..._body(), 'model': 'toby2-level-v0'},
        'tobyPerformanceBasis': basis,
      });
      expect(stored, isNull);
      expect(
        desktopGameReportTobyPerformanceFromJson({'tobyPerformance': _body()}),
        isNull,
      );
    });

    test('an estimate that arrives before its report joins it', () async {
      final store = GameAnalysisReportStore.memory();
      final performance = TobyPerformance.fromJson(_body())!;
      await store.saveTobyPerformance(
        'acct',
        'fp-1',
        performance,
        basis: basis,
      );
      await store.save(
        'acct',
        _report([
          _at(_start, [_cp(30)]),
        ]),
      );
      await store.flush();
      store.clearHotCacheForTest();
      expect(
        await store.loadTobyPerformance('acct', 'fp-1', basis: basis),
        performance,
      );
    });

    test('the session tier is capped', () async {
      final store = GameAnalysisReportStore.memory(hotEntries: 2);
      final performance = TobyPerformance.fromJson(_body())!;
      for (var i = 0; i < 5; i++) {
        await store.saveTobyPerformance(
          'acct',
          'fp-$i',
          performance,
          basis: basis,
        );
      }
      // No report rows exist, so only the session tier could answer.
      expect(
        await store.loadTobyPerformance('acct', 'fp-0', basis: basis),
        isNull,
      );
      expect(
        await store.loadTobyPerformance('acct', 'fp-4', basis: basis),
        performance,
      );
    });
  });
}
