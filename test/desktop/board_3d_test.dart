import 'package:chessever/desktop/widgets/board_3d/board_3d_moves.dart';
import 'package:chessground/chessground.dart';
import 'package:dartchess/dartchess.dart';
import 'package:flutter_test/flutter_test.dart';

const _normal = GameData(
  fen: 'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1',
  sideToMove: Side.white,
  playerSide: PlayerSide.white,
  validMoves: {
    Square.e2: {Square.e3, Square.e4},
  },
);

void main() {
  test('3D move routing uses Flutter legal destinations', () {
    final moves = Board3DMoves(
      _normal,
      readFen(_normal.fen),
      premovesEnabled: true,
    );
    expect(moves.resolve(Square.e2, Square.e4)?.move.uci, 'e2e4');
    expect(moves.resolve(Square.e2, Square.e7), isNull);
    expect(moves.resolve(Square.e7, Square.e5), isNull);
  });

  test(
    '3D promotions wait for a role and premove promotions queue a queen',
    () {
      const fen = '7k/P7/8/8/8/8/8/7K';
      final pieces = readFen(fen);
      final legal = Board3DMoves(
        const GameData(
          fen: fen,
          sideToMove: Side.white,
          playerSide: PlayerSide.white,
          validMoves: {
            Square.a7: {Square.a8},
          },
        ),
        pieces,
        premovesEnabled: true,
      ).resolve(Square.a7, Square.a8);
      expect(legal?.kind, Board3DMoveKind.promotion);
      expect(legal?.move.promotion, isNull);

      const waiting = GameData(
        fen: fen,
        sideToMove: Side.black,
        playerSide: PlayerSide.white,
        validMoves: {},
      );
      final queued = Board3DMoves(
        waiting,
        pieces,
        premovesEnabled: true,
      ).resolve(Square.a7, Square.a8);
      expect(queued?.kind, Board3DMoveKind.premove);
      expect(queued?.move.uci, 'a7a8q');
      expect(
        Board3DMoves(
          waiting,
          pieces,
          premovesEnabled: false,
        ).resolve(Square.a7, Square.a8),
        isNull,
      );
    },
  );
}
