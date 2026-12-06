import 'package:chessground/chessground.dart';
import 'package:dartchess/dartchess.dart';

enum Board3DMoveKind { move, premove, promotion }

typedef Board3DMove = ({NormalMove move, Board3DMoveKind kind});

/// Uses the same legal destinations and speculative move generator as the
/// flat board. The renderer only supplies the squares picked by its raycast.
class Board3DMoves {
  Board3DMoves(this.game, this.pieces, {required this.premovesEnabled});

  final GameData game;
  final Pieces pieces;
  final bool premovesEnabled;

  Set<Square> destinations(Square from) {
    final piece = pieces[from];
    if (piece == null) return const {};
    final ownPiece = game.playerSide.name == piece.color.name;
    if (piece.color == game.sideToMove &&
        (ownPiece || game.playerSide == PlayerSide.both)) {
      return game.validMoves[from] ?? const {};
    }
    if (piece.color != game.sideToMove && ownPiece && premovesEnabled) {
      return premovesOf(from, pieces, canCastle: true).toSet();
    }
    return const {};
  }

  Board3DMove? resolve(Square from, Square to) {
    if (from == to || !destinations(from).contains(to)) return null;
    final piece = pieces[from]!;
    final promotion =
        piece.role == Role.pawn &&
        (to.rank == Rank.first || to.rank == Rank.eighth);
    final premove = piece.color != game.sideToMove;
    return (
      move: NormalMove(
        from: from,
        to: to,
        promotion: promotion && premove ? Role.queen : null,
      ),
      kind:
          premove
              ? Board3DMoveKind.premove
              : promotion
              ? Board3DMoveKind.promotion
              : Board3DMoveKind.move,
    );
  }
}
