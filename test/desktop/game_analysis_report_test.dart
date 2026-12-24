import 'dart:async';

import 'package:fake_async/fake_async.dart';

import 'package:chessever/desktop/services/engine/game_analysis_report.dart';
import 'package:chessever/desktop/services/engine/game_report_book_lookup.dart';
import 'package:chessever/repository/lichess/cloud_eval/cloud_eval.dart';
import 'package:chessever/screens/chessboard/analysis/chess_game.dart';
import 'package:chessever/screens/chessboard/provider/stockfish_singleton.dart';
import 'package:chessever/utils/report_progress_pace.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('game report snapshots', () {
    final game = ChessGame.fromPgn(
      'report-test',
      '[White "Ada"]\n[Black "Grace"]\n\n1. e4 e5 2. Nf3 *',
    );

    test('fingerprint and FEN list follow only the mainline', () {
      expect(gameReportFingerprint(game), contains('e2e4 e7e5 g1f3'));
      expect(gameReportFens(game), hasLength(game.mainline.length + 1));
      expect(gameReportFens(game).first, game.startingFen);
      expect(gameReportFens(game).last, game.mainline.last.fen);
    });

    test('fingerprint changes when the mainline changes', () {
      final shorter = game.copyWith(mainline: game.mainline.take(2).toList());
      expect(
        gameReportFingerprint(shorter),
        isNot(gameReportFingerprint(game)),
      );
    });
  });

  group('report score calculations', () {
    test('mate and centipawn scores convert to white win percentage', () {
      expect(gameReportWinPercentage(_line(mate: 2)), 100);
      expect(gameReportWinPercentage(_line(mate: -2)), 0);
      expect(gameReportWinPercentage(_line(cp: 0)), closeTo(50, 0.001));
      expect(
        gameReportWinPercentage(_line(cp: 300)),
        greaterThan(gameReportWinPercentage(_line(cp: 100))),
      );
    });

    test('accuracy remains finite and penalizes a large loss', () {
      final steady = computeGameReportAccuracy([50, 50, 50, 50, 50]);
      final blunder = computeGameReportAccuracy([50, 10, 10, 10, 10]);
      expect(steady.white, closeTo(100, 0.1));
      expect(blunder.white, lessThan(steady.white));
      expect(blunder.black, inInclusiveRange(0, 100));
    });

    test('estimated ratings require moves by both players', () {
      expect(
        computeGameReportEstimatedRatings([_position(0), _position(10)]),
        isNull,
      );
      final ratings = computeGameReportEstimatedRatings(
        [_position(0), _position(-20), _position(15)],
        whiteRating: 1800,
        blackRating: 1750,
      );
      expect(ratings, isNotNull);
      expect(ratings!.white, inInclusiveRange(100, 3500));
      expect(ratings.black, inInclusiveRange(100, 3500));
    });

    test('terminal checkmate and draw positions need no engine result', () {
      final mate = terminalGameReportPosition('7k/6Q1/6K1/8/8/8/8/8 b - - 0 1');
      final draw = terminalGameReportPosition('7k/5Q2/6K1/8/8/8/8/8 b - - 0 1');
      expect(mate?.bestLine.mate, 1);
      expect(draw?.bestLine.centipawns, 0);
    });
  });

  group('report progress', () {
    test('visible running reports borrow the foreground board engine', () {
      expect(
        shouldRunLiveBoardAnalysis(
          isForeground: true,
          reportVisible: true,
          reportRunning: true,
        ),
        isFalse,
      );
      expect(
        shouldRunLiveBoardAnalysis(
          isForeground: true,
          reportVisible: false,
          reportRunning: true,
        ),
        isTrue,
      );
      expect(
        shouldRunLiveBoardAnalysis(
          isForeground: true,
          reportVisible: true,
          reportRunning: false,
        ),
        isTrue,
      );
      expect(
        shouldRunLiveBoardAnalysis(
          isForeground: false,
          reportVisible: false,
          reportRunning: false,
        ),
        isFalse,
      );
    });

    // Fake evaluator that mirrors Stockfish: it streams many info ticks with a
    // growing cumulative node count (several per depth) before returning, so
    // the controller reports sub-position progress the way it does live.
    // [tickGap] spaces the ticks the way a real search prints its lines.
    GameReportEvaluator deepeningEvaluator({Duration? tickGap}) {
      return (
        String fen, {
        required int depth,
        required int multiPv,
        required String ownerId,
        void Function(int reachedDepth, int knodes)? onProgress,
      }) async {
        var knodes = 0;
        for (var d = 1; d <= depth; d++) {
          for (var tick = 0; tick < 4; tick++) {
            if (tickGap != null) await Future<void>.delayed(tickGap);
            knodes += 25 * d; // nodes accumulate faster at deeper iterations
            onProgress?.call(d, knodes);
          }
        }
        return EnhancedCloudEval(
          fen: fen,
          knodes: knodes,
          depth: depth,
          pvs: [Pv(moves: 'e2e4', cp: 20)],
          requestedMultiPv: multiPv,
        );
      };
    }

    test('advances within each search and never moves backwards', () {
      fakeAsync((async) {
        final game = ChessGame.fromPgn('smooth', '1. e4 e5 2. Nf3 Nc6 *');
        final positionCount = gameReportFens(game).length;
        final controller = GameAnalysisReportController(
          evaluator: deepeningEvaluator(
            tickGap: const Duration(milliseconds: 40),
          ),
        );

        final progresses = <double>[];
        final heardAt = <Duration>[];
        controller.addListener(() {
          if (controller.state.status == GameReportStatus.running) {
            progresses.add(controller.state.progress);
            heardAt.add(async.elapsed);
          }
        });

        var finished = false;
        unawaited(controller.analyze(game).then((_) => finished = true));
        async.elapse(const Duration(minutes: 5));

        expect(finished, isTrue);
        expect(controller.state.status, GameReportStatus.completed);
        expect(controller.state.progress, 1.0);

        // Monotonic: the bar only ever eases forward.
        for (var i = 1; i < progresses.length; i++) {
          expect(progresses[i], greaterThanOrEqualTo(progresses[i - 1]));
        }

        // Sub-position granularity: far more updates than positions proves the
        // bar creeps *during* a search instead of only jumping when a whole
        // position finishes — the fix for the "stuck then jumps" stall.
        expect(progresses.length, greaterThan(positionCount * 2));
        expect(progresses.toSet().length, greaterThan(positionCount));

        // ...but listeners hear running progress at most every 100ms. The
        // first entry is the start itself, heard at once.
        for (var i = 2; i < heardAt.length; i++) {
          expect(
            heardAt[i] - heardAt[i - 1],
            greaterThanOrEqualTo(
              GameAnalysisReportController.progressNotifyInterval,
            ),
          );
        }
        controller.dispose();
      });
    });

    test('a burst of engine ticks is heard once; the end at once', () async {
      final game = ChessGame.fromPgn('burst', '1. e4 e5 2. Nf3 Nc6 *');
      final controller = GameAnalysisReportController(
        evaluator: deepeningEvaluator(),
      );
      addTearDown(controller.dispose);

      final heard = <GameReportState>[];
      controller.addListener(() => heard.add(controller.state));

      await controller.analyze(game);

      // Hundreds of node ticks land within one interval: the start, the first
      // tick and the finished report are what listeners hear.
      expect(heard.length, lessThanOrEqualTo(4));
      expect(heard.first.status, GameReportStatus.running);
      expect(heard.last.status, GameReportStatus.completed);
      expect(heard.last.progress, 1.0);
    });

    test('primary pass is MultiPV 1; MultiPV 3 only on refinement', () async {
      // Regression: full MultiPV-3 on every ply at depth 18 was slower than
      // mobile multipass. The shipped controller must spend MultiPV selectively.
      final game = ChessGame.fromPgn('multipass', '1. e4 e5 2. Nf3 Nc6 *');
      final multiPvByCall = <int>[];
      final depths = <int>[];

      Future<EnhancedCloudEval> recordingEvaluator(
        String fen, {
        required int depth,
        required int multiPv,
        required String ownerId,
        void Function(int reachedDepth, int knodes)? onProgress,
      }) async {
        multiPvByCall.add(multiPv);
        depths.add(depth);
        onProgress?.call(depth, 100);
        // Distinct first moves so MultiPV refinement can see alternatives.
        final pvs = <Pv>[
          Pv(moves: 'e2e4', cp: 20),
          if (multiPv > 1) Pv(moves: 'd2d4', cp: -30),
          if (multiPv > 2) Pv(moves: 'c2c4', cp: -40),
        ];
        return EnhancedCloudEval(
          fen: fen,
          knodes: 100,
          depth: depth,
          pvs: pvs,
          requestedMultiPv: multiPv,
        );
      }

      final controller = GameAnalysisReportController(
        evaluator: recordingEvaluator,
      );
      addTearDown(controller.dispose);
      await controller.analyze(game);

      expect(controller.state.status, GameReportStatus.completed);
      // First N calls are the primary single-PV sweep over positions.
      final positionCount = gameReportFens(game).length;
      expect(multiPvByCall.length, greaterThanOrEqualTo(positionCount));
      final primary = multiPvByCall.take(positionCount).toList();
      expect(
        primary.every((mpv) => mpv == 1),
        isTrue,
        reason: 'primary pass must be MultiPV 1, got $primary',
      );
      // Depth stays in the efficient band (not 18/22 everywhere).
      expect(
        depths.every((d) => d <= GameAnalysisReportController.brilliantDepth),
        isTrue,
      );
      expect(
        GameAnalysisReportController.reportDepth,
        lessThan(18),
        reason: 'primary depth should stay leaner than the over-spent 18',
      );
    });
  });

  group('opening book (mobile parity)', () {
    // Same fake engine every book test uses: a flat, unremarkable evaluation,
    // so any label that appears comes from the book walk and not from damage
    // or praise.
    Future<EnhancedCloudEval> flatEvaluator(
      String fen, {
      required int depth,
      required int multiPv,
      required String ownerId,
      void Function(int reachedDepth, int knodes)? onProgress,
    }) async => EnhancedCloudEval(
      fen: fen,
      knodes: 100,
      depth: depth,
      pvs: [
        Pv(moves: 'e2e4', cp: 20),
        if (multiPv > 1) Pv(moves: 'd2d4', cp: 15),
      ],
      requestedMultiPv: multiPv,
    );

    test('theory moves are labelled Book, and the walk stops when it dries '
        'up', () async {
      final game = ChessGame.fromPgn('book', '1. e4 e5 2. Nf3 Nc6 3. Na3 *');
      final probed = <String>[];
      final controller = GameAnalysisReportController(
        evaluator: flatEvaluator,
        // The first three plies are theory; 3. Na3 is not.
        bookLookup: (fen, uci, path) async {
          probed.add(uci);
          return path.length < 3 ? kBookMoveMinGames * 10 : 0;
        },
      );
      addTearDown(controller.dispose);

      await controller.analyze(game);

      final report = controller.state.report;
      expect(controller.state.status, GameReportStatus.completed);
      expect(report, isNotNull);
      expect(
        report!.moves.take(3).map((move) => move.classification),
        everyElement(GameMoveClassification.bookMove),
      );
      expect(
        report.moves.last.classification,
        isNot(GameMoveClassification.bookMove),
      );
      expect(report.count(GameMoveClassification.bookMove, white: true), 2);
      expect(report.count(GameMoveClassification.bookMove, white: false), 1);
      // Every mainline ply is asked about — the dry streak is longer than this
      // game, so nothing is cut short.
      expect(probed, hasLength(game.mainline.length));
    });

    test('a game from a custom position is never book', () async {
      // The gamebase reads a position's ply from the FEN, so a set-up game
      // would have every lookup answering about the wrong ply.
      final game = ChessGame.fromPgn(
        'setup',
        '[FEN "rnbqkbnr/pppp1ppp/8/4p3/4P3/8/PPPP1PPP/RNBQKBNR w KQkq - 0 2"]\n'
            '[SetUp "1"]\n\n2. Nf3 *',
      );
      var probes = 0;
      final controller = GameAnalysisReportController(
        evaluator: flatEvaluator,
        bookLookup: (fen, uci, path) async {
          probes++;
          return kBookMoveMinGames * 10;
        },
      );
      addTearDown(controller.dispose);

      await controller.analyze(game);

      expect(probes, 0);
      expect(
        controller.state.report!.moves.first.classification,
        isNot(GameMoveClassification.bookMove),
      );
    });

    test('a failing database costs plies, not the report', () async {
      final game = ChessGame.fromPgn('flaky', '1. e4 e5 2. Nf3 *');
      final controller = GameAnalysisReportController(
        evaluator: flatEvaluator,
        bookLookup: (fen, uci, path) async => throw StateError('gamebase down'),
      );
      addTearDown(controller.dispose);

      await controller.analyze(game);

      expect(controller.state.status, GameReportStatus.completed);
      expect(
        controller.state.report!.count(
          GameMoveClassification.bookMove,
          white: true,
        ),
        0,
      );
    });

    test('castling is matched across both UCI spellings', () {
      // dartchess gives the board e1h1; the backend answers e1g1. Compared
      // raw, every castle read as a move the database had never seen.
      expect(gamebaseAggregateMatchesMove('e1g1', 'e1h1'), isTrue);
      expect(gamebaseAggregateMatchesMove('e8c8', 'e8a8'), isTrue);
      expect(gamebaseAggregateMatchesMove('e2e4', 'e2e4'), isTrue);
      expect(gamebaseAggregateMatchesMove('e2e4', 'd2d4'), isFalse);
    });
  });

  group('move classification (mobile-parity lichess damage + praise)', () {
    final game = ChessGame.fromPgn('classify', '1. e4 *');

    test('lichess winning-chances table marks damage tiers', () {
      // Equal → equal: unmarked.
      expect(_classifyCp(game, beforeCp: 0, afterCp: 0), isNull);
      // Rough lichess table: drop of ~0.3 winning chances ≈ inaccuracy.
      expect(
        _classifyCp(game, beforeCp: 50, afterCp: -50, bestMove: 'a2a3'),
        GameMoveClassification.inaccuracy,
      );
      expect(
        _classifyCp(game, beforeCp: 100, afterCp: -150, bestMove: 'a2a3'),
        anyOf(
          GameMoveClassification.mistake,
          GameMoveClassification.blunder,
          GameMoveClassification.inaccuracy,
        ),
      );
      expect(
        _classifyCp(game, beforeCp: 200, afterCp: -400, bestMove: 'a2a3'),
        anyOf(GameMoveClassification.blunder, GameMoveClassification.mistake),
      );
    });

    test('engine-best played move is not marked as an error', () {
      // hasVariation gate: when PV1 is the played move, no lichess judgment.
      expect(
        _classifyCp(game, beforeCp: 0, afterCp: -300, bestMove: 'e2e4'),
        isNot(GameMoveClassification.blunder),
      );
    });

    test('only-good-move heuristic produces Top move (Great path)', () {
      final positions = [
        GameReportPosition(
          fen: game.startingFen,
          lines: [
            // Praise requires the played score in this same root snapshot.
            _line(cp: 150, moves: ['e2e4']),
            _line(cp: -250, moves: ['h2h3']),
          ],
        ),
        GameReportPosition(
          fen: game.mainline.first.fen,
          lines: [_line(cp: 150)],
        ),
      ];
      expect(
        classifyGameReportMove(
          index: 0,
          game: game,
          positions: positions,
          winPercentages: const [50, 70],
        ),
        // Mobile: Great path returns bestMove ('Top move').
        GameMoveClassification.bestMove,
      );
    });

    test('throwing a clear win produces Missed Win', () {
      expect(
        _classifyCp(
          game,
          beforeCp: 400,
          afterCp: 0,
          bestMove: 'a2a3',
          beforeWin: 80,
          afterWin: 50,
        ),
        anyOf(
          GameMoveClassification.missedWin,
          GameMoveClassification.blunder,
          GameMoveClassification.mistake,
        ),
      );
    });

    test('sacrifice and simple-recapture guards inspect the board', () {
      expect(
        isReportPieceSacrifice(
          '4k3/8/8/8/1p6/8/3Q4/4K3 w - - 0 1',
          'd2c3',
          const ['b4c3'],
        ),
        isTrue,
      );
      expect(
        isSimpleReportRecapture(
          '4k3/8/2p5/3p4/4P3/8/8/4K3 w - - 0 1',
          'e4d5',
          'c6d5',
        ),
        isTrue,
      );
    });
  });

  group('the pace of a server report\'s bar', () {
    ReportProgressPace fiftyMoves() =>
        ReportProgressPace(expectedSeconds: reportExpectedSeconds(plies: 100));

    test('starts at once, moves steadily, then slows without stopping', () {
      final pace = fiftyMoves();
      expect(pace.at(0.6), closeTo(0.10, 0.001));
      expect(pace.at(3), closeTo(0.25, 0.01));
      expect(pace.at(8), closeTo(0.56, 0.01));
      expect(pace.at(13), closeTo(0.87, 0.001));
      expect(pace.at(20), closeTo(0.92, 0.01));
      expect(pace.at(60), closeTo(0.96, 0.01));
      expect(pace.at(1800), lessThan(0.97));
    });

    test('moves forward all the way to a minute, whatever the server says', () {
      final pace = fiftyMoves();
      var last = 0.0;
      for (var tick = 1; tick <= 600; tick++) {
        final seconds = tick / 10;
        // Late, low, high, repeated and impossible fractions.
        if (tick == 20) pace.serverFraction(0.02, seconds);
        if (tick == 40) pace.serverFraction(0.54, seconds);
        if (tick == 41) pace.serverFraction(0.54, seconds);
        if (tick == 60) pace.serverFraction(double.nan, seconds);
        if (tick == 200) pace.serverFraction(1, seconds);
        final value = pace.at(seconds);
        expect(value, greaterThan(last), reason: 'stood still at $seconds s');
        expect(value, lessThan(0.97));
        last = value;
      }
      // A clock that steps back does not take the bar with it.
      expect(pace.at(1), last);
    });

    test('keeps its pace after a server fraction moved it ahead', () {
      final pace = fiftyMoves()..serverFraction(0.5, 2);
      final pushed = pace.at(2);
      expect(pushed, closeTo(0.5, 0.001));
      expect(pace.at(3) - pushed, closeTo(0.062, 0.001));
    });

    test('expects longer games to take longer, evaluated ones less', () {
      expect(reportExpectedSeconds(plies: 100), 13);
      expect(reportExpectedSeconds(plies: 4), 5);
      expect(reportExpectedSeconds(plies: 500), 25);
      expect(reportExpectedSeconds(plies: 100, evaluatedPlies: 99), 4);
      expect(reportExpectedSeconds(plies: 100, evaluatedPlies: 40), 13);
    });

    test('this device goes on where the server left the bar', () {
      expect(reportProgressAfterHandover(0.6, 0), 0.6);
      expect(reportProgressAfterHandover(0.6, 0.5), closeTo(0.8, 0.001));
      expect(reportProgressAfterHandover(0.6, 1), 1);
    });
  });

  // Nothing arrives from the Worker until its first fraction, so these cover
  // the one thing the user sees: the bar must never stand still.
  group('server-backed report progress', () {
    final game = ChessGame.fromPgn('remote', '1. e4 e5 2. Nf3 Nc6 *');

    GameAnalysisReport finishedReport() => GameAnalysisReport(
      fingerprint: gameReportFingerprint(game),
      positions: const [],
      moves: const [],
      whiteAccuracy: 90,
      blackAccuracy: 88,
      generatedAt: DateTime.utc(2026),
    );

    test('the bar creeps while the server has said nothing', () async {
      final pending = Completer<GameAnalysisReport>();
      Future<GameAnalysisReport> silentRunner(
        ChessGame game, {
        int? whiteRating,
        int? blackRating,
        required void Function(double progress, String message) onProgress,
        required bool Function() isCancelled,
      }) => pending.future;

      final controller = GameAnalysisReportController(
        remoteRunner: silentRunner,
      );
      addTearDown(controller.dispose);

      final analysing = controller.analyze(game);
      await Future<void>.delayed(const Duration(milliseconds: 300));
      final crept = controller.state.progress;

      expect(controller.state.status, GameReportStatus.running);
      expect(crept, greaterThan(0));

      await Future<void>.delayed(const Duration(milliseconds: 300));
      expect(controller.state.progress, greaterThan(crept));

      // The bar fills before the report replaces it.
      pending.complete(finishedReport());
      await Future<void>.delayed(Duration.zero);
      expect(controller.state.status, GameReportStatus.running);
      expect(controller.state.progress, 1.0);
      await analysing;
      expect(controller.state.status, GameReportStatus.completed);
      expect(controller.state.progress, 1.0);
    });

    test('a real fraction below the creep never rewinds the bar', () async {
      final pending = Completer<GameAnalysisReport>();
      late void Function(double progress, String message) publish;
      Future<GameAnalysisReport> capturingRunner(
        ChessGame game, {
        int? whiteRating,
        int? blackRating,
        required void Function(double progress, String message) onProgress,
        required bool Function() isCancelled,
      }) {
        publish = onProgress;
        return pending.future;
      }

      final controller = GameAnalysisReportController(
        remoteRunner: capturingRunner,
      );
      addTearDown(controller.dispose);

      final analysing = controller.analyze(game);
      await Future<void>.delayed(const Duration(milliseconds: 300));
      final crept = controller.state.progress;
      expect(crept, greaterThan(0));

      // The Worker's first spoken fraction is 0.02 — below where the creep has
      // already reached. The bar holds rather than jumping back.
      publish(0.02, 'Waiting for an analysis slot…');
      expect(controller.state.progress, greaterThanOrEqualTo(crept));
      expect(controller.state.message, 'Waiting for an analysis slot…');

      // A fraction above the creep takes over immediately.
      publish(0.6, 'Analyzing on the server…');
      expect(controller.state.progress, closeTo(0.6, 0.01));

      pending.complete(finishedReport());
      await analysing;
      expect(controller.state.progress, 1.0);
    });

    test(
      'cancelling stops the creep instead of leaving a timer running',
      () async {
        final pending = Completer<GameAnalysisReport>();
        Future<GameAnalysisReport> silentRunner(
          ChessGame game, {
          int? whiteRating,
          int? blackRating,
          required void Function(double progress, String message) onProgress,
          required bool Function() isCancelled,
        }) => pending.future;

        final controller = GameAnalysisReportController(
          remoteRunner: silentRunner,
        );
        addTearDown(controller.dispose);

        unawaited(controller.analyze(game));
        await Future<void>.delayed(const Duration(milliseconds: 300));
        expect(controller.state.progress, greaterThan(0));

        await controller.cancel();
        expect(controller.state.status, GameReportStatus.cancelled);

        final settled = controller.state.progress;
        await Future<void>.delayed(const Duration(milliseconds: 300));
        expect(controller.state.status, GameReportStatus.cancelled);
        expect(controller.state.progress, settled);
      },
    );
  });
}

GameMoveClassification? _classifyCp(
  ChessGame game, {
  required int beforeCp,
  required int afterCp,
  String bestMove = 'a2a3',
  bool alternatives = true,
  double? beforeWin,
  double? afterWin,
}) {
  final lines = [
    _line(cp: beforeCp, moves: [bestMove]),
    if (alternatives) _line(cp: beforeCp - 50, moves: const ['h2h3']),
  ];
  final beforeLine = lines.first;
  final afterLine = _line(cp: afterCp);
  final before = beforeWin ?? gameReportWinPercentage(beforeLine);
  final after = afterWin ?? gameReportWinPercentage(afterLine);
  return classifyGameReportMove(
    index: 0,
    game: game,
    positions: [
      GameReportPosition(fen: game.startingFen, lines: lines),
      GameReportPosition(fen: game.mainline.first.fen, lines: [afterLine]),
    ],
    winPercentages: [before, after],
  );
}

GameReportPosition _position(int cp) => GameReportPosition(
  fen: '8/8/8/8/8/8/8/8 w - - 0 1',
  lines: [_line(cp: cp)],
);

GameReportLine _line({int? cp, int? mate, List<String> moves = const []}) =>
    GameReportLine(moves: moves, depth: 16, centipawns: cp, mate: mate);
