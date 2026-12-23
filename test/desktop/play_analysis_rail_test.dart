import 'package:dartchess/dartchess.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:chessever/desktop/panes/play_active_game.dart';
import 'package:chessever/desktop/widgets/board_move_badge.dart';

Position _after(String fen, String uci) =>
    Chess.fromSetup(Setup.parseFen(fen)).play(Move.parse(uci)!);

void main() {
  group('show threat', () {
    test('a threat is read only on the player\'s turn, out of check', () {
      final start = Chess.initial;
      expect(playThreatApplies(start, humanSide: Side.white), isTrue);
      expect(playThreatApplies(start, humanSide: Side.black), isFalse);
      // 1.f3 e5 2.g4 Qh4+: White to move, in check, cannot pass.
      var checked = Chess.initial as Position;
      for (final uci in ['f2f3', 'e7e5', 'g2g4', 'd8h4']) {
        checked = checked.play(Move.parse(uci)!);
      }
      expect(checked.isCheck, isTrue);
      expect(playThreatApplies(checked, humanSide: Side.white), isFalse);
    });
  });

  group('board move badge square', () {
    test('sits on the square the piece landed on', () {
      final after = _after(Chess.initial.fen, 'g1f3');
      expect(boardMoveBadgeSquare(after, Move.parse('g1f3')), Square.f3);
    });

    test('a king-to-rook castle anchors to the king, not the rook', () {
      const castleFen = 'r3k2r/pppppppp/8/8/8/8/PPPPPPPP/R3K2R w KQkq - 0 1';
      final kingSide = _after(castleFen, 'e1h1');
      expect(boardMoveBadgeSquare(kingSide, Move.parse('e1h1')), Square.g1);
      final queenSide = _after(castleFen, 'e1a1');
      expect(boardMoveBadgeSquare(queenSide, Move.parse('e1a1')), Square.c1);
    });

    test('a rook move to a corner stays on the rook', () {
      const fen = '4k3/8/8/8/8/8/8/R3K3 w Q - 0 1';
      final after = _after(fen, 'a1a8');
      expect(boardMoveBadgeSquare(after, Move.parse('a1a8')), Square.a8);
    });
  });
}
