import 'position.dart';

/// One piece travelling between squares, optionally changing into another
/// piece on arrival (promotion).
final class PieceMotion {
  const PieceMotion({
    required this.code,
    required this.from,
    required this.to,
    this.morphTo,
  });

  final int code;
  final int from;
  final int to;

  /// The piece code shown after landing, when it differs from [code].
  final int? morphTo;

  int get landedCode => morphTo ?? code;
}

/// What changed between two positions, in the terms an animator needs.
final class PositionDiff {
  const PositionDiff({
    required this.motions,
    required this.vanished,
    required this.appeared,
  });

  /// Pieces that moved (castling yields two).
  final List<PieceMotion> motions;

  /// `(square, code)` pairs for pieces that left the board (captures).
  final List<(int, int)> vanished;

  /// `(square, code)` pairs for pieces that arrived from nowhere.
  final List<(int, int)> appeared;

  bool get isEmpty => motions.isEmpty && vanished.isEmpty && appeared.isEmpty;

  /// True when this looks like moves rather than a different game loaded
  /// into the same board. Big jumps are cut, not animated: thirty pieces
  /// flying across the board explains nothing.
  bool get isAnimatable =>
      motions.length <= 3 && vanished.length <= 2 && appeared.length <= 2;

  bool get isCapture => vanished.isNotEmpty;

  /// A king and a rook of the same color both moving along their home rank,
  /// with nothing captured. Two plies that happen to move a king and some
  /// other piece are not castling.
  bool get isCastle {
    if (motions.length != 2 || vanished.isNotEmpty) return false;
    final kings = motions.where(
      (m) => TesseraPiece.kindOf(m.code) == TesseraPiece.king,
    );
    final rooks = motions.where(
      (m) => TesseraPiece.kindOf(m.code) == TesseraPiece.rook,
    );
    if (kings.length != 1 || rooks.length != 1) return false;
    final king = kings.first;
    final rook = rooks.first;
    final black = TesseraPiece.isBlack(king.code);
    if (TesseraPiece.isBlack(rook.code) != black) return false;
    final home = black ? 7 : 0;
    return [
      king.from,
      king.to,
      rook.from,
      rook.to,
    ].every((s) => TesseraSquare.rank(s) == home);
  }

  /// A pawn turning into another piece. Stepping back over a promotion (the
  /// piece turning back into a pawn) is not one.
  bool get isPromotion => motions.any(
    (m) =>
        m.morphTo != null &&
        TesseraPiece.kindOf(m.morphTo!) != TesseraPiece.pawn,
  );

  static const PositionDiff none = PositionDiff(
    motions: [],
    vanished: [],
    appeared: [],
  );
}

/// Pairs every piece that disappeared with the closest identical piece that
/// appeared. Unpaired pawns that reach the last rank are matched with the
/// new piece there as a promotion.
PositionDiff diffPositions(TesseraPosition a, TesseraPosition b) {
  if (identical(a, b)) return PositionDiff.none;
  final missing = <int>[]; // squares in a whose piece left
  final added = <int>[]; // squares in b whose piece arrived
  for (var s = 0; s < 64; s++) {
    final pa = a[s];
    final pb = b[s];
    if (pa == pb) continue;
    if (pa != 0) missing.add(s);
    if (pb != 0) added.add(s);
  }
  if (missing.isEmpty && added.isEmpty) return PositionDiff.none;

  final usedMissing = List<bool>.filled(missing.length, false);
  final motions = <PieceMotion>[];
  final appeared = <(int, int)>[];

  for (final to in added) {
    final code = b[to];
    var best = -1;
    var bestDistance = 1 << 30;
    for (var i = 0; i < missing.length; i++) {
      if (usedMissing[i] || a[missing[i]] != code) continue;
      final d = _distance(missing[i], to);
      if (d < bestDistance) {
        bestDistance = d;
        best = i;
      }
    }
    if (best >= 0) {
      usedMissing[best] = true;
      motions.add(PieceMotion(code: code, from: missing[best], to: to));
    } else {
      appeared.add((to, code));
    }
  }

  // Promotion: a pawn vanished from the 7th rank and an unpaired piece of
  // its color appeared one rank ahead.
  for (var j = appeared.length - 1; j >= 0; j--) {
    final (to, code) = appeared[j];
    final black = TesseraPiece.isBlack(code);
    final pawn = TesseraPiece.make(TesseraPiece.pawn, black: black);
    final promoRank = black ? 0 : 7;
    if (TesseraSquare.rank(to) != promoRank) continue;
    for (var i = 0; i < missing.length; i++) {
      final from = missing[i];
      if (usedMissing[i] || a[from] != pawn) continue;
      if ((TesseraSquare.rank(from) - promoRank).abs() != 1) continue;
      if ((TesseraSquare.file(from) - TesseraSquare.file(to)).abs() > 1) {
        continue;
      }
      usedMissing[i] = true;
      motions.add(PieceMotion(code: pawn, from: from, to: to, morphTo: code));
      appeared.removeAt(j);
      break;
    }
  }

  // Un-promotion, when stepping back through a game: a pawn appears on its
  // 7th rank where an unpaired piece of its color left the last rank. That
  // piece walks back and turns into the pawn; nothing was captured.
  for (var j = appeared.length - 1; j >= 0; j--) {
    final (to, code) = appeared[j];
    if (TesseraPiece.kindOf(code) != TesseraPiece.pawn) continue;
    final black = TesseraPiece.isBlack(code);
    final promoRank = black ? 0 : 7;
    if ((TesseraSquare.rank(to) - promoRank).abs() != 1) continue;
    for (var i = 0; i < missing.length; i++) {
      final from = missing[i];
      final piece = a[from];
      if (usedMissing[i] ||
          TesseraPiece.kindOf(piece) == TesseraPiece.pawn ||
          TesseraPiece.kindOf(piece) == TesseraPiece.king ||
          TesseraPiece.isBlack(piece) != black ||
          TesseraSquare.rank(from) != promoRank ||
          (TesseraSquare.file(from) - TesseraSquare.file(to)).abs() > 1) {
        continue;
      }
      usedMissing[i] = true;
      motions.add(PieceMotion(code: piece, from: from, to: to, morphTo: code));
      appeared.removeAt(j);
      break;
    }
  }

  final vanished = <(int, int)>[
    for (var i = 0; i < missing.length; i++)
      if (!usedMissing[i]) (missing[i], a[missing[i]]),
  ];
  return PositionDiff(motions: motions, vanished: vanished, appeared: appeared);
}

int _distance(int s1, int s2) {
  final df = TesseraSquare.file(s1) - TesseraSquare.file(s2);
  final dr = TesseraSquare.rank(s1) - TesseraSquare.rank(s2);
  return df * df + dr * dr;
}
