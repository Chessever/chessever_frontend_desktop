import 'package:dartchess/dartchess.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:chessever/screens/board_editor/board_editor_state.dart';

void main() {
  group('BoardEditorNotifier position setup helpers', () {
    test(
      'secondary edit places the selected piece with the opposite color',
      () {
        final notifier = BoardEditorNotifier();
        notifier.selectPiece(const Piece(color: Side.white, role: Role.pawn));

        notifier.onEditedSquareWithOppositeColor(Square.e4);

        expect(
          notifier.state.pieces[Square.e4],
          const Piece(color: Side.black, role: Role.pawn),
        );
      },
    );

    test('last pawn move is converted into the FEN en passant target', () {
      final notifier = BoardEditorNotifier();
      notifier.setSideToMove(Side.white);

      notifier.setLastPawnMove('e5');

      expect(notifier.state.epSquare, Square.e6);
      expect(notifier.state.fullFen.split(' ')[3], 'e6');
    });

    test('en passant capture shorthand is converted into the FEN target', () {
      final notifier = BoardEditorNotifier();
      notifier.setSideToMove(Side.white);

      notifier.setLastPawnMove('ed');

      expect(notifier.state.epSquare, Square.d6);
      expect(notifier.state.fullFen.split(' ')[3], 'd6');
    });

    test('clearing last pawn move clears en passant target', () {
      final notifier = BoardEditorNotifier();
      notifier.setSideToMove(Side.white);
      notifier.setLastPawnMove('e5');

      notifier.setLastPawnMove('');

      expect(notifier.state.epSquare, isNull);
      expect(notifier.state.fullFen.split(' ')[3], '-');
    });

    test('move number rejects non-positive values', () {
      final notifier = BoardEditorNotifier();

      notifier.setFullmoves(12);
      notifier.setFullmoves(0);

      expect(notifier.state.fullmoves, 12);
      expect(notifier.state.fullFen.split(' ')[5], '12');
    });
  });

  group('automatic castling rights', () {
    const start = 'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR';
    String rights(BoardEditorNotifier n) => n.state.fullFen.split(' ')[2];
    BoardEditorNotifier loaded(String fen) =>
        BoardEditorNotifier()..loadFen(fen);
    void move(BoardEditorNotifier n, Square from, Square to) =>
        n.onDroppedPiece(from, to, n.state.pieces[from]!);

    for (final side in Side.values) {
      final white = side == Side.white;
      final king = Piece(color: side, role: Role.king);
      final rook = Piece(color: side, role: Role.rook);
      final e = white ? Square.e1 : Square.e8;
      final a = white ? Square.a1 : Square.a8;
      final h = white ? Square.h1 : Square.h8;
      final away = white ? Square.e2 : Square.e7;
      final k = white ? 'K' : 'k';
      final q = white ? 'Q' : 'q';

      group(side.name, () {
        test('king and rook home give the right, in any order', () {
          final n = BoardEditorNotifier()..clear();
          n.onDroppedPiece(null, e, king);
          expect(rights(n), '-');
          n.onDroppedPiece(null, h, rook);
          expect(rights(n), k);
          n.onDroppedPiece(null, a, rook);
          expect(rights(n), '$k$q');

          final kingLast = BoardEditorNotifier()..clear();
          kingLast.onDroppedPiece(null, a, rook);
          kingLast.onDroppedPiece(null, h, rook);
          expect(rights(kingLast), '-');
          kingLast.onDroppedPiece(null, e, king);
          expect(rights(kingLast), '$k$q');
        });

        test('an enemy rook in the corner gives nothing', () {
          final n = BoardEditorNotifier()..clear();
          n.onDroppedPiece(null, e, king);
          n.onDroppedPiece(
            null,
            h,
            Piece(color: side.opposite, role: Role.rook),
          );
          expect(rights(n), '-');
          expect(n.state.canCastle(side, kingside: true), isFalse);
        });

        test('moving the king away and back restores both rights', () {
          final n = loaded('4k3/8/8/8/8/8/8/4K3 w - - 0 1');
          n.onDroppedPiece(null, a, rook);
          n.onDroppedPiece(null, h, rook);
          expect(rights(n), '$k$q');
          move(n, e, away);
          expect(rights(n), '-');
          move(n, away, e);
          expect(rights(n), '$k$q');
        });

        test('removing a rook drops only its own right', () {
          final n = loaded('$start w KQkq - 0 1');
          n.onDiscardedPiece(h);
          expect(rights(n), white ? 'Qkq' : 'KQq');
          n.onDroppedPiece(null, h, rook);
          expect(rights(n), 'KQkq');
        });

        test('a manual off lasts until the rook or king moves', () {
          final n = loaded('$start w KQkq - 0 1');
          n.toggleCastling(
            whiteKingside: white ? false : null,
            blackKingside: white ? null : false,
          );
          final off = white ? 'Qkq' : 'KQq';
          expect(rights(n), off);

          // Unrelated edits, the other rook and a drop in place keep it off.
          move(n, Square.d2, Square.d4);
          n.onDiscardedPiece(a);
          n.onDroppedPiece(null, a, rook);
          move(n, h, h);
          n.flipBoard();
          expect(rights(n), off);

          n.onDiscardedPiece(h);
          n.onDroppedPiece(null, h, rook);
          expect(rights(n), 'KQkq');
        });

        test('an unavailable right cannot be switched on', () {
          final n = loaded('4k3/8/8/8/8/8/8/4K3 w - - 0 1');
          n.toggleCastling(
            whiteKingside: true,
            whiteQueenside: true,
            blackKingside: true,
            blackQueenside: true,
          );
          expect(rights(n), '-');
        });
      });
    }

    test('a loaded position keeps its own rights until its pieces move', () {
      final n = loaded('r3k2r/8/8/8/8/8/P7/R3K2R w Qk - 3 15');
      expect(rights(n), 'Qk');
      expect(n.state.canCastle(Side.white, kingside: true), isTrue);
      move(n, Square.a2, Square.a3);
      expect(rights(n), 'Qk');
      // Only the touched corner is worked out again.
      n.onDiscardedPiece(Square.h1);
      n.onDroppedPiece(
        null,
        Square.h1,
        const Piece(color: Side.white, role: Role.rook),
      );
      expect(rights(n), 'KQk');
    });

    test('an available right a loaded position lacks can be turned on', () {
      final n = loaded('r3k2r/8/8/8/8/8/8/R3K2R w - - 0 1');
      expect(rights(n), '-');
      n.toggleCastling(blackQueenside: true);
      expect(rights(n), 'q');
    });

    test('rights with no king and rook behind them load as off', () {
      expect(rights(loaded('4k3/8/8/8/8/8/8/4K2R w KQkq - 0 1')), 'K');
      expect(rights(loaded('4k3/8/8/8/4K3/8/8/R6R w KQ - 0 1')), '-');
    });

    test('Clear turns everything off and Reset turns it back on', () {
      final n = BoardEditorNotifier();
      expect(rights(n), 'KQkq');
      n.toggleCastling(whiteKingside: false);
      n.clear();
      expect(rights(n), '-');
      n.reset();
      expect(rights(n), 'KQkq');
    });

    test('Chess960 rights last while their king and rook stay put', () {
      const fen = '1r3kr1/pppppppp/8/8/8/8/PPPPPPPP/1R3KR1 w KQkq - 0 1';
      final n = loaded(fen);
      expect(rights(n), 'KQkq');
      move(n, Square.a2, Square.a4);
      n.onDroppedPiece(
        null,
        Square.e1,
        const Piece(color: Side.white, role: Role.knight),
      );
      expect(rights(n), 'KQkq');
      n.onDiscardedPiece(Square.g1);
      expect(rights(n), 'Qkq');
      // Never invented again off the standard squares.
      n.onDroppedPiece(
        null,
        Square.g1,
        const Piece(color: Side.white, role: Role.rook),
      );
      expect(rights(n), 'Qkq');
    });

    test('dartchess reads the same rights the editor shows', () {
      final n = loaded('$start w KQkq - 0 1');
      n.onDiscardedPiece(Square.h1);
      n.toggleCastling(blackQueenside: false);
      expect(rights(n), 'Qk');
      final position = Chess.fromSetup(Setup.parseFen(n.state.fullFen));
      expect(position.fen.split(' ')[2], 'Qk');
    });
  });
}
