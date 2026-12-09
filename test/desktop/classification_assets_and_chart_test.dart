import 'dart:io';

import 'package:chessever/desktop/services/engine/game_analysis_report.dart';
import 'package:chessever/screens/chessboard/game_review/classification_style.dart';
import 'package:chessever/screens/chessboard/game_review/evaluation_graph_markers.dart';
import 'package:flutter_test/flutter_test.dart';

/// Report-analysis classification set used on desktop today.
const _reportClassifications = <GameMoveClassification>[
  GameMoveClassification.brilliant,
  GameMoveClassification.missedWin,
  GameMoveClassification.mistake,
  GameMoveClassification.blunder,
  GameMoveClassification.inaccuracy,
  GameMoveClassification.goodMove,
  GameMoveClassification.bestMove,
  GameMoveClassification.bookMove,
];

GameReportLine _line({int? cp, int? mate}) => GameReportLine(
  moves: const ['e7e5'],
  depth: 12,
  centipawns: cp,
  mate: mate,
);

GameReportPosition _position({int? cp, int? mate}) =>
    GameReportPosition(fen: '8/8/8/8/8/8/8/8 w - - 0 1', lines: [_line(cp: cp, mate: mate)]);

GameReportMove _move({
  required int ply,
  required bool isWhite,
  GameMoveClassification? classification,
  int? cp,
}) => GameReportMove(
  ply: ply,
  san: isWhite ? 'e4' : 'e5',
  uci: isWhite ? 'e2e4' : 'e7e5',
  isWhite: isWhite,
  classification: classification,
  evaluation: _line(cp: cp ?? 0),
);

void main() {
  group('classification icon asset map', () {

    test('every mapped classification asset file exists on disk', () {
      for (final classification in _reportClassifications) {
        final assetPath = classificationIconAsset(classification);
        final file = File(assetPath);
        expect(
          file.existsSync(),
          isTrue,
          reason: 'missing asset for $classification: $assetPath',
        );
        final body = file.readAsStringSync();
        expect(body.contains('<svg'), isTrue);
        expect(
          body.contains('linearGradient') || body.contains('url(#'),
          isTrue,
          reason: '$assetPath should be a self-contained gradient badge',
        );
      }
      for (final path in const [
        'assets/svgs/book.svg',
        'assets/svgs/forced_move.svg',
      ]) {
        expect(File(path).existsSync(), isTrue, reason: 'missing $path');
      }
    });

  });

  group('buildEvaluationGraphClassificationMarkers', () {
    test('returns one marker per non-null classification in ply order', () {
      final positions = [
        _position(cp: 0),
        _position(cp: 20),
        _position(cp: 15),
        _position(cp: 40),
        _position(cp: -120),
        _position(cp: 250),
      ];
      final moves = [
        _move(
          ply: 1,
          isWhite: true,
          classification: null,
          cp: 20,
        ),
        _move(
          ply: 2,
          isWhite: false,
          classification: null,
          cp: 15,
        ),
        _move(
          ply: 3,
          isWhite: true,
          classification: GameMoveClassification.bestMove,
          cp: 40,
        ),
        _move(
          ply: 4,
          isWhite: false,
          classification: GameMoveClassification.blunder,
          cp: -120,
        ),
        _move(
          ply: 5,
          isWhite: true,
          classification: GameMoveClassification.brilliant,
          cp: 250,
        ),
      ];

      final markers = buildEvaluationGraphClassificationMarkers(
        moves: moves,
        positions: positions,
      );

      expect(markers, hasLength(3));
      expect(
        markers.map((m) => m.classification).toList(),
        [
          GameMoveClassification.bestMove,
          GameMoveClassification.blunder,
          GameMoveClassification.brilliant,
        ],
      );
      expect(markers.map((m) => m.ply).toList(), [3, 4, 5]);
    });

    test('empty inputs yield no markers', () {
      expect(
        buildEvaluationGraphClassificationMarkers(
          moves: const [],
          positions: [_position(cp: 0)],
        ),
        isEmpty,
      );
      expect(
        buildEvaluationGraphClassificationMarkers(
          moves: [
            _move(
              ply: 1,
              isWhite: true,
              classification: GameMoveClassification.bestMove,
            ),
          ],
          positions: const [],
        ),
        isEmpty,
      );
    });
  });
}
