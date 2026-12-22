import 'package:chessever/desktop/services/engine/game_analysis_report.dart';
import 'package:chessever/repository/lichess/cloud_eval/cloud_eval.dart';
import 'package:chessever/screens/chessboard/provider/stockfish_singleton.dart';
import 'package:flutter_test/flutter_test.dart';

import 'native_report_consistency_test.dart' as fixture;

void main() {
  test(
    'local desktop/browser controller reconciles final snapshots, not pass2 selection',
    () async {
      final game = fixture.rc7Game();
      final fens = gameReportFens(game);
      final calls = <({String fen, int depth, int multiPv})>[];
      final controller = GameAnalysisReportController(
        evaluator: (
          fen, {
          required depth,
          required multiPv,
          required ownerId,
          onProgress,
        }) async {
          calls.add((fen: fen, depth: depth, multiPv: multiPv));
          final i = fens.indexOf(fen);
          final pvs =
              depth >= 18
                  ? i == 0
                      ? [
                        Pv(moves: 'd2e3', cp: 31),
                        Pv(moves: 'b3b4', cp: 2),
                        Pv(moves: 'f3g1', cp: 0),
                      ]
                      : i == 1
                      ? [
                        Pv(moves: 'h5h3 g2h1 h3f1 f3g1 f6e4', cp: -729),
                        Pv(moves: 'f6e4', cp: 0),
                        Pv(moves: 'g5g4', cp: 27),
                      ]
                      : [Pv(moves: 'g2h1 h3f1 f3g1 f6e4', cp: -729)]
                  : [
                    Pv(
                      moves:
                          i == 0
                              ? 'c1c7 g5g4'
                              : i == 1
                              ? 'h5h3 g2h1 h3f1 f3g1 f6e4'
                              : i == 2
                              ? 'g2h1 h3f1 f3g1 f6e4'
                              : 'h3f1',
                      cp: i == 0 ? 70 : -736,
                    ),
                  ];
          return EnhancedCloudEval(
            fen: fen,
            knodes: 20,
            depth: depth,
            pvs: pvs,
            requestedMultiPv: multiPv,
          );
        },
      );
      addTearDown(controller.dispose);
      await controller.analyze(game);
      expect(controller.state.status, GameReportStatus.completed);
      final report = controller.state.report!;
      expect(report.moves[0].classification, GameMoveClassification.blunder);
      expect(report.moves[0].bestAlternative, 'd2e3');
      expect(report.moves[1].classification, GameMoveClassification.brilliant);
      expect(report.positions.first.bestLine.depth, 18);
      expect(
        calls
            .take(4)
            .every(
              (c) =>
                  c.multiPv == 1 &&
                  c.depth == GameAnalysisReportController.reportDepth,
            ),
        true,
      );
      // The Rc7 candidate is refined despite its collapsing child, because the
      // frozen primary-pass selector still includes played-is-best.
      expect(
        calls.any(
          (c) =>
              c.fen == fens.first &&
              c.multiPv == 3 &&
              c.depth == GameAnalysisReportController.reportDepth,
        ),
        true,
      );
      expect(calls.where((c) => c.depth >= 18).length, lessThanOrEqualTo(6));
    },
  );

  test(
    'node exhaustion leaves uncertainty and no unsupported praise',
    () async {
      final game = fixture.rc7Game();
      final fens = gameReportFens(game);
      var confirmations = 0;
      final controller = GameAnalysisReportController(
        evaluator: (
          fen, {
          required depth,
          required multiPv,
          required ownerId,
          onProgress,
        }) async {
          final i = fens.indexOf(fen);
          if (depth >= 18) {
            confirmations++;
            onProgress?.call(depth, 7000);
          }
          return EnhancedCloudEval(
            fen: fen,
            knodes: depth >= 18 ? 7000 : 10,
            depth: depth,
            pvs: [
              Pv(
                moves:
                    i == 0
                        ? 'c1c7'
                        : i == 1
                        ? 'h5h3 g2h1 h3f1 f3g1 f6e4'
                        : i == 2
                        ? 'g2h1 h3f1 f3g1 f6e4'
                        : 'h3f1',
                cp: i == 0 ? 70 : -736,
              ),
            ],
            requestedMultiPv: multiPv,
          );
        },
      );
      addTearDown(controller.dispose);
      await controller.analyze(game);
      expect(controller.state.status, GameReportStatus.completed);
      expect(confirmations, 1);
      expect(controller.state.report!.positions.first.uncertainty, isNotNull);
      expect(controller.state.report!.moves.first.classification, isNull);
    },
  );
}
