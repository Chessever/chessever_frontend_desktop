import 'package:chessever/desktop/panes/play_active_game.dart';
import 'package:chessever/desktop/services/engine/game_analysis_report.dart';
import 'package:chessever/services/lichess_move_annotations_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const classes = <int, GameMoveClassification>{
    0: GameMoveClassification.bookMove,
    5: GameMoveClassification.inaccuracy,
    12: GameMoveClassification.blunder,
  };

  test('every judged move gets its report mark, as on watching surfaces', () {
    final marks = playMoveMarkAnnotations(classes);
    expect(marks.keys, [0, 5, 12]);
    expect(marks[5]!.type, LichessMoveAnnotationType.inaccuracy);
    expect(marks[12]!.type, LichessMoveAnnotationType.blunder);
    for (final mark in marks.values) {
      expect(mark.useClassificationIcon, isTrue);
      expect(mark.reportOwnsMoveQuality, isTrue);
    }
  });

  test('hidden marks give the move list nothing', () {
    expect(playMoveMarkAnnotations(classes, shown: false), isEmpty);
  });
}
