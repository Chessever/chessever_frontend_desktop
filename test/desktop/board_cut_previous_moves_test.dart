import 'package:chessever/desktop/services/board_cut_previous_moves.dart';
import 'package:chessever/screens/chessboard/analysis/chess_game.dart';
import 'package:chessever/screens/chessboard/notation/notation_tree.dart';
import 'package:flutter_test/flutter_test.dart';

ChessGame _game() => ChessGame.fromPgn('original', '''
[Event "Study"]
[Result "1-0"]

1. e4 e5 (1... c5 2. Nf3 \$5 {Keep this [%clk 0:04:00] [%cal Gg1f3]} (2. Nc3 Nc6) d6) 2. Nf3 Nc6 1-0
''');

void main() {
  test('mainline cut retains original black move number and game ending', () {
    final source = _game().rememberGameEndingPlyIndex(2);
    final before = exportGameToPgn(source);
    final cut = cutBoardPreviousMoves(source, const [1])!;
    final reopened = ChessGame.fromPgn('', exportGameToPgn(cut));

    expect(cut.startingFen, source.mainline.first.fen);
    expect(reopened.mainline.map((m) => m.san), ['e5', 'Nf3', 'Nc6']);
    expect(cut.gameEndingPlyIndex, 1);
    expect(cut.metadata['SetUp'], '1');
    expect(cut.metadata['Result'], '1-0');
    expect(reopened.mainline.first.num, 1);
    expect(reopened.mainline.first.turn, ChessColor.black);
    expect(reopened.mainline.first.variations!.single.first.san, 'c5');
    expect(exportGameToPgn(source), before);
  });

  test('no-op for root, first mainline move, or invalid pointers', () {
    final source = _game();
    for (final pointer in <List<int>>[
      [],
      [0],
      [4],
      [-1],
      [1, 0],
      [1, 3, 0],
      [0, 0, 3],
    ]) {
      expect(
        canCutBoardPreviousMoves(source, pointer),
        isFalse,
        reason: '$pointer',
      );
      expect(
        cutBoardPreviousMoves(source, pointer),
        isNull,
        reason: '$pointer',
      );
    }
  });

  test('cutting before the last move retains it as a one-move game', () {
    final source = _game();
    final cut = cutBoardPreviousMoves(source, const [3])!;
    final reopened = ChessGame.fromPgn('', exportGameToPgn(cut));
    expect(reopened.startingFen, source.mainline[2].fen);
    expect(reopened.mainline.single.san, 'Nc6');
    expect(reopened.mainline.single.fen, source.mainline[3].fen);
  });
}
