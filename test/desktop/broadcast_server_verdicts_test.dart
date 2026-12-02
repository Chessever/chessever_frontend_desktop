import 'dart:io';

import 'package:chessever/desktop/panes/board_pane.dart';
import 'package:chessever/desktop/services/engine/game_analysis_report.dart';
import 'package:chessever/desktop/services/engine/game_analysis_report_store.dart';
import 'package:chessever/desktop/services/engine/game_report_allowance.dart';
import 'package:chessever/desktop/services/engine/game_report_from_pgn.dart';
import 'package:chessever/desktop/services/engine/game_report_request_coordinator.dart';
import 'package:chessever/desktop/state/active_board_game.dart';
import 'package:chessever/desktop/widgets/engine_panel.dart';
import 'package:chessever/repository/lichess/cloud_eval/cloud_eval.dart';
import 'package:chessever/screens/chessboard/analysis/chess_game.dart';
import 'package:chessever/screens/chessboard/provider/stockfish_singleton.dart';
import 'package:chessever/screens/chessboard/utils/chessever_report_stamp.dart';
import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever/services/lichess_move_annotations_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

// A broadcast game's moves are judged by ChessEver's server alone: the
// `$240`-`$247` classes the analysis service writes into `games.pgn`, plus the
// reader's own NAGs. During World Championship game 7 a `?!` showed on
// 13...Qd7 that no server report kept; these pin every client path that could
// put a verdict of its own on such a move.

/// A live broadcast game at Black's 3...Qd7: the server has judged the moves
/// before it (book), and Qd7 is still bare, waiting for its reply.
ChessGame _liveQd7({bool live = true, String result = '*'}) {
  final game = ChessGame.fromPgn(
    'wcc-g7',
    '[Event "FIDE World Championship 2026"]\n[Result "$result"]\n\n'
        '1. e4 \$247 e5 \$247 2. Nf3 \$247 d6 \$247 3. d4 \$247 Qd7 $result',
  );
  return game.copyWith(
    metadata: <String, dynamic>{
      ...game.metadata,
      ChessGame.metadataIsLiveKey: live,
    },
  );
}

/// What this device's Stockfish, run as a Game Report, says of the same
/// moves: Qd7 (ply 6) an inaccuracy.
GameAnalysisReport _localReport(ChessGame game) => GameAnalysisReport(
  fingerprint: gameReportFingerprint(game),
  positions: const [],
  moves: [
    for (var i = 0; i < game.mainline.length; i++)
      GameReportMove(
        ply: i + 1,
        san: game.mainline[i].san,
        uci: game.mainline[i].uci,
        isWhite: i.isEven,
        classification:
            i == 5
                ? GameMoveClassification.inaccuracy
                : GameMoveClassification.bookMove,
        evaluation: const GameReportLine(moves: [], depth: 14, centipawns: 20),
      ),
  ],
  whiteAccuracy: 90,
  blackAccuracy: 80,
  generatedAt: DateTime.utc(2026, 12, 2),
);

/// A finished broadcast game whose PGN carries the server's stamped report.
ChessGame _serverReported() => withChesseverReportStamp(
  ChessGame.fromPgn(
    'chess.com:188037485477',
    File(
      'test/fixtures/prewarmed_report_nakamura_bok_2026.pgn',
    ).readAsStringSync(),
  ),
);

ChessGame _finishedUnreported() => ChessGame.fromPgn(
  'wcc-g6',
  '[Result "1/2-1/2"]\n\n1. e4 e5 2. Nf3 d6 3. d4 Qd7 1/2-1/2',
);

/// A report controller whose every engine path is counted: the on-demand
/// server job and, behind it, this device's Stockfish.
({GameAnalysisReportController controller, List<String> runs}) _controller() {
  final runs = <String>[];
  final controller = GameAnalysisReportController(
    remoteRunner: (
      game, {
      whiteRating,
      blackRating,
      required onProgress,
      required isCancelled,
    }) async {
      runs.add('server');
      throw StateError('offline');
    },
    evaluator: (
      fen, {
      required depth,
      required multiPv,
      required ownerId,
      onProgress,
    }) async {
      runs.add('stockfish');
      return EnhancedCloudEval(
        fen: fen,
        knodes: 1,
        depth: depth,
        pvs: [Pv(moves: '', cp: 0)],
      );
    },
  );
  return (controller: controller, runs: runs);
}

PlayerCard _player(String name) => PlayerCard(
  name: name,
  federation: 'IND',
  title: 'GM',
  rating: 2750,
  countryCode: 'IND',
  team: null,
);

GamesTourModel _source(String id, GameSource source) => GamesTourModel(
  gameId: id,
  source: source,
  whitePlayer: _player('Gukesh, D'),
  blackPlayer: _player('Ding, Liren'),
  whiteTimeDisplay: '01:55',
  blackTimeDisplay: '01:55',
  whiteClockCentiseconds: 690000,
  blackClockCentiseconds: 690000,
  gameStatus: GameStatus.draw,
  roundId: 'round-7',
  tourId: 'wcc',
);

GameReportRequestCoordinator _coordinator({
  GameAnalysisReportStore? store,
  GameReportAllowanceStore? allowance,
}) => GameReportRequestCoordinator(
  accountId: () => 'reader',
  isPremium: () => true,
  premiumRequired: false,
  store: store ?? GameAnalysisReportStore.memory(),
  allowanceStore: allowance ?? GameReportAllowanceStore.memory(),
);

void main() {
  group('the board and notation take a broadcast game\'s verdicts from its '
      'PGN alone', () {
    test('a local Game Report\'s ?! never lands on a live move', () {
      final game = _liveQd7();
      final local = _localReport(game);
      final annotations = resolveBoardMoveAnnotations(
        game: game,
        lichessAnnotations: const {
          5: LichessMoveAnnotation(
            type: LichessMoveAnnotationType.inaccuracy,
            comment: 'Inaccuracy. Nc6 was best.',
          ),
        },
        report: local,
        reportFingerprint: gameReportFingerprint(game),
        reportVisible: true,
        serverMoveQualityOnly: true,
      );
      // Book on the five server-judged moves; Qd7 stays bare.
      expect(annotations.keys, [0, 1, 2, 3, 4]);
      expect(
        annotations.values.map((a) => a.type),
        everyElement(LichessMoveAnnotationType.bookMove),
      );
      expect(annotations[5], isNull);
    });

    test(
      'a finished game outside a broadcast keeps its report on the moves',
      () {
        final game = _liveQd7(live: false, result: '1-0');
        final annotations = resolveBoardMoveAnnotations(
          game: game,
          lichessAnnotations: const {},
          report: _localReport(game),
          reportFingerprint: gameReportFingerprint(game),
          reportVisible: true,
          serverMoveQualityOnly: false,
        );
        expect(annotations[5]?.type, LichessMoveAnnotationType.inaccuracy);
      },
    );

    test('which boards are broadcast games', () {
      final broadcast = BoardTabGameArgs(
        gameId: 'wcc-g7',
        pgn: '',
        label: 'Gukesh vs Ding',
        whiteName: 'Gukesh',
        blackName: 'Ding',
        sourceGame: _source('wcc-g7', GameSource.supabase),
      );
      expect(
        boardMoveQualityIsServerOnly(
          isLiveGame: false,
          gameId: 'wcc-g7',
          args: broadcast,
        ),
        isTrue,
      );
      // Detached: the id stays, the source does not.
      expect(
        boardMoveQualityIsServerOnly(
          isLiveGame: false,
          gameId: 'wcc-g7',
          args: const BoardTabGameArgs(
            gameId: 'wcc-g7',
            pgn: '',
            label: 'Gukesh vs Ding',
            whiteName: 'Gukesh',
            blackName: 'Ding',
          ),
        ),
        isTrue,
      );
      // A live game always is, whatever opened it.
      expect(
        boardMoveQualityIsServerOnly(
          isLiveGame: true,
          gameId: null,
          args: null,
        ),
        isTrue,
      );
      // A file, a database row and a Gamebase game are not.
      expect(
        boardMoveQualityIsServerOnly(
          isLiveGame: false,
          gameId: null,
          args: null,
        ),
        isFalse,
      );
      expect(
        boardMoveQualityIsServerOnly(
          isLiveGame: false,
          gameId: 'db-1',
          args: const BoardTabGameArgs(
            gameId: 'db-1',
            pgn: '',
            label: 'A vs B',
            whiteName: 'A',
            blackName: 'B',
            databaseTitle: 'My games',
          ),
        ),
        isFalse,
      );
      expect(
        boardMoveQualityIsServerOnly(
          isLiveGame: false,
          gameId: 'gb-1',
          args: BoardTabGameArgs(
            gameId: 'gb-1',
            pgn: '',
            label: 'A vs B',
            whiteName: 'A',
            blackName: 'B',
            sourceGame: _source('gb-1', GameSource.gamebase),
          ),
        ),
        isFalse,
      );
    });
  });

  group('a broadcast game\'s report is the server\'s, never one run here', () {
    test('a live game has no report and runs no engine', () async {
      final engine = _controller();
      addTearDown(engine.controller.dispose);
      final result = await _coordinator().request(
        controller: engine.controller,
        game: _liveQd7(),
        gameFinished: false,
        serverReportOnly: true,
      );
      expect(result.outcome, GameReportRequestOutcome.unavailable);
      expect(result.reason, 'live_broadcast_game');
      expect(engine.runs, isEmpty);
      expect(engine.controller.state.report, isNull);
    });

    test('a finished game without the server\'s report runs no engine and '
        'adopts no cached local report', () async {
      final game = _finishedUnreported();
      final store = GameAnalysisReportStore.memory();
      final allowance = GameReportAllowanceStore.memory();
      final fingerprint = gameReportFingerprint(game);
      // A report this device ran on the game before it was a broadcast board.
      await store.save('reader', _localReport(game));
      await allowance.markReportAdmitted('reader', fingerprint);

      final engine = _controller();
      addTearDown(engine.controller.dispose);
      final result = await _coordinator(
        store: store,
        allowance: allowance,
      ).request(
        controller: engine.controller,
        game: game,
        gameFinished: true,
        serverReportOnly: true,
      );
      expect(result.outcome, GameReportRequestOutcome.unavailable);
      expect(result.reason, 'server_report_pending');
      expect(engine.runs, isEmpty);
      expect(engine.controller.state.report, isNull);

      // The same request outside a broadcast restores it, as before.
      final other = _controller();
      addTearDown(other.controller.dispose);
      final restored = await _coordinator(
        store: store,
        allowance: allowance,
      ).request(controller: other.controller, game: game, gameFinished: true);
      expect(restored.outcome, GameReportRequestOutcome.restored);
      expect(
        other.controller.state.report?.moves[5].classification,
        GameMoveClassification.inaccuracy,
      );
    });

    test('a finished game shows the report its PGN carries, over a local '
        'one on screen', () async {
      final game = _serverReported();
      final server = gameAnalysisReportFromPgn(game)!;
      final engine = _controller();
      addTearDown(engine.controller.dispose);
      // A local report for the same moves is on screen.
      expect(
        engine.controller.adoptCompletedReport(_localReport(game)),
        isTrue,
      );

      final result = await _coordinator().request(
        controller: engine.controller,
        game: game,
        gameFinished: true,
        serverReportOnly: true,
      );
      expect(result.outcome, GameReportRequestOutcome.restored);
      expect(engine.runs, isEmpty);
      expect(
        engine.controller.state.report!.moves.map((m) => m.classification),
        server.moves.map((m) => m.classification),
      );
    });
  });

  group('the report pane of a broadcast game', () {
    Future<void> pump(
      WidgetTester tester, {
      required bool live,
      required void Function() onAnalyze,
    }) => tester.pumpWidget(
      MaterialApp(
        home: SizedBox(
          width: 520,
          height: 360,
          child: GameReportView(
            state: const GameReportState(),
            game: _liveQd7(live: live),
            headers: const {},
            activePly: 0,
            serverReportOnly: true,
            liveGame: live,
            onAnalyze: () async => onAnalyze(),
            onCancel: () async {},
            onJumpToPly: null,
          ),
        ),
      ),
    );

    testWidgets('live: says the report opens at the end and offers nothing '
        'to run', (tester) async {
      var asks = 0;
      await pump(tester, live: true, onAnalyze: () => asks++);
      expect(find.text('Report opens when the game ends'), findsOneWidget);
      expect(find.text('Analyze Game'), findsNothing);
      expect(find.byType(FilledButton), findsNothing);
      expect(asks, 0);
    });

    testWidgets('finished: offers ChessEver\'s report, not a Stockfish run', (
      tester,
    ) async {
      var asks = 0;
      await pump(tester, live: false, onAnalyze: () => asks++);
      expect(find.text("ChessEver's report"), findsOneWidget);
      expect(find.textContaining('Stockfish'), findsNothing);
      await tester.tap(find.text('Open Report'));
      await tester.pump(const Duration(milliseconds: 250));
      expect(asks, 1);
    });
  });
}
