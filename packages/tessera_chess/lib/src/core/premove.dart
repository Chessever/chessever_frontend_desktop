import 'position.dart';

/// Where a piece may be premoved: its movement pattern alone.
///
/// A premove is decided before the opponent's move, so nothing can be ruled
/// out yet: the move may clear a blocked line, and any square may hold a
/// piece to capture by then. Sliders reach every square on their lines,
/// pawns may step diagonally, and a king on its home square may castle to
/// either side whose rook is still home. The app checks the premove against
/// its rules when its turn comes.
abstract final class TesseraPremoves {
  static const List<(int, int)> _knight = [
    (1, 2),
    (2, 1),
    (2, -1),
    (1, -2),
    (-1, -2),
    (-2, -1),
    (-2, 1),
    (-1, 2),
  ];
  static const List<(int, int)> _straight = [(1, 0), (-1, 0), (0, 1), (0, -1)];
  static const List<(int, int)> _diagonal = [
    (1, 1),
    (1, -1),
    (-1, 1),
    (-1, -1),
  ];

  /// The position [premoves] leave when played in order on [position], by
  /// board geometry alone: what a board shows while they wait.
  static TesseraPosition after(
    TesseraPosition position,
    List<TesseraMove> premoves,
  ) {
    var p = position;
    for (final m in premoves) {
      p = p.play(m.from, m.to, promotion: m.promotion);
    }
    return p;
  }

  /// How many of [premoves], from the first, can still happen on
  /// [position]. Each must move a piece of the side that queued the chain,
  /// from where the moves before it left that piece, by its movement
  /// pattern. The first one that cannot (its piece was captured, or another
  /// piece stands where it should be) breaks the chain: it and every move
  /// after it are void.
  static int validLength(TesseraPosition position, List<TesseraMove> premoves) {
    if (premoves.isEmpty) return 0;
    final first = position[premoves.first.from];
    if (first == 0) return 0;
    final black = TesseraPiece.isBlack(first);
    var p = position;
    for (var i = 0; i < premoves.length; i++) {
      final m = premoves[i];
      final code = p[m.from];
      if (code == 0 || TesseraPiece.isBlack(code) != black) return i;
      if (!dests(p, m.from).contains(m.to)) return i;
      p = p.play(m.from, m.to, promotion: m.promotion);
    }
    return premoves.length;
  }

  /// Squares the piece on [square] could premove to. Empty for an empty
  /// square.
  static List<int> dests(TesseraPosition position, int square) {
    final code = position[square];
    if (code == 0) return const [];
    final black = TesseraPiece.isBlack(code);
    final file = TesseraSquare.file(square);
    final rank = TesseraSquare.rank(square);
    final out = <int>[];
    void add(int f, int r) {
      if (f >= 0 && f < 8 && r >= 0 && r < 8) out.add(TesseraSquare.at(f, r));
    }

    void slide(List<(int, int)> directions) {
      for (final (df, dr) in directions) {
        for (
          var f = file + df, r = rank + dr;
          f >= 0 && f < 8 && r >= 0 && r < 8;
          f += df, r += dr
        ) {
          out.add(TesseraSquare.at(f, r));
        }
      }
    }

    switch (TesseraPiece.kindOf(code)) {
      case TesseraPiece.pawn:
        final ahead = black ? -1 : 1;
        add(file, rank + ahead);
        add(file - 1, rank + ahead);
        add(file + 1, rank + ahead);
        if (rank == (black ? 6 : 1)) add(file, rank + 2 * ahead);
      case TesseraPiece.knight:
        for (final (df, dr) in _knight) {
          add(file + df, rank + dr);
        }
      case TesseraPiece.bishop:
        slide(_diagonal);
      case TesseraPiece.rook:
        slide(_straight);
      case TesseraPiece.queen:
        slide(_straight);
        slide(_diagonal);
      case TesseraPiece.king:
        for (final (df, dr) in [..._straight, ..._diagonal]) {
          add(file + df, rank + dr);
        }
        // Castling, written as the king's two-file step. Only from e1/e8,
        // the square TesseraPosition.play castles from.
        final home = black ? 7 : 0;
        if (rank == home && file == 4) {
          final rook = TesseraPiece.make(TesseraPiece.rook, black: black);
          if (position[TesseraSquare.at(7, home)] == rook) add(6, home);
          if (position[TesseraSquare.at(0, home)] == rook) add(2, home);
        }
    }
    return out;
  }
}
