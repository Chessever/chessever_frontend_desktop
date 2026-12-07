import 'dart:collection';
import 'dart:typed_data';

/// Piece codes used everywhere in Tessera.
///
/// A square holds one byte: `0` is empty, white pieces are `1..6`
/// (pawn, knight, bishop, rook, queen, king) and black pieces set bit 3
/// (`9..14`). Keeping the board as 64 bytes means a position compares, hashes
/// and diffs without allocating piece objects.
abstract final class TesseraPiece {
  static const int none = 0;
  static const int pawn = 1;
  static const int knight = 2;
  static const int bishop = 3;
  static const int rook = 4;
  static const int queen = 5;
  static const int king = 6;

  /// What a pawn may become, in the order the promotion picker shows them
  /// from the promotion square inward.
  static const List<int> promotions = [queen, knight, rook, bishop];

  /// Bit set on black piece codes.
  static const int blackBit = 8;

  static int kindOf(int code) => code & 7;
  static bool isBlack(int code) => code & blackBit != 0;
  static int make(int kind, {required bool black}) =>
      black ? kind | blackBit : kind;

  /// Cell index in a piece atlas: white P N B R Q K = 0..5, black = 6..11.
  static int atlasIndex(int code) =>
      (code & 7) - 1 + (code & blackBit != 0 ? 6 : 0);

  static int? fromFenChar(int c) => switch (c) {
    0x50 => pawn, // P
    0x4E => knight, // N
    0x42 => bishop, // B
    0x52 => rook, // R
    0x51 => queen, // Q
    0x4B => king, // K
    0x70 => pawn | blackBit, // p
    0x6E => knight | blackBit, // n
    0x62 => bishop | blackBit, // b
    0x72 => rook | blackBit, // r
    0x71 => queen | blackBit, // q
    0x6B => king | blackBit, // k
    _ => null,
  };
}

/// Which side sits at the bottom of the board.
enum TesseraSide {
  white,
  black;

  TesseraSide get opposite => this == white ? black : white;
}

/// Square helpers. Squares are `0..63` with a1 = 0, b1 = 1, ..., h8 = 63.
abstract final class TesseraSquare {
  static int file(int square) => square & 7;
  static int rank(int square) => square >> 3;
  static int at(int file, int rank) => rank * 8 + file;

  static String name(int square) =>
      '${String.fromCharCode(0x61 + file(square))}${rank(square) + 1}';

  /// Parses `e4`-style names. Returns null for anything else.
  static int? parse(String name) {
    if (name.length != 2) return null;
    final f = name.codeUnitAt(0) - 0x61;
    final r = name.codeUnitAt(1) - 0x31;
    if (f < 0 || f > 7 || r < 0 || r > 7) return null;
    return at(f, r);
  }
}

/// A board position: 64 piece codes.
///
/// Positions are interned by their FEN board field, so the same position
/// parsed by a hundred game cards is one object and comparing it is an
/// identity check.
final class TesseraPosition {
  TesseraPosition._(this._squares, this.boardFen);

  final Uint8List _squares;

  /// The board field of the FEN (`rnbqkbnr/pppppppp/...`), without side to
  /// move, castling or clocks.
  final String boardFen;

  static const String initialFen =
      'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1';

  static final TesseraPosition initial = TesseraPosition.fromFen(initialFen);
  static final TesseraPosition empty = TesseraPosition.fromFen(
    '8/8/8/8/8/8/8/8',
  );

  static const int _cacheLimit = 512;
  static final LinkedHashMap<String, TesseraPosition> _interned =
      LinkedHashMap<String, TesseraPosition>();

  /// Parses a full FEN or just its board field.
  ///
  /// Throws [FormatException] for a malformed board field.
  factory TesseraPosition.fromFen(String fen) {
    final position = tryParse(fen);
    if (position == null) throw FormatException('Invalid FEN board', fen);
    return position;
  }

  /// Like [TesseraPosition.fromFen] but returns null instead of throwing.
  static TesseraPosition? tryParse(String fen) {
    final space = fen.indexOf(' ');
    final board = (space < 0 ? fen : fen.substring(0, space)).trim();
    final cached = _interned.remove(board);
    if (cached != null) {
      _interned[board] = cached; // move to the most recently used end
      return cached;
    }
    final squares = _parseBoard(board);
    if (squares == null) return null;
    final position = TesseraPosition._(squares, board);
    _interned[board] = position;
    if (_interned.length > _cacheLimit) {
      _interned.remove(_interned.keys.first);
    }
    return position;
  }

  static Uint8List? _parseBoard(String board) {
    final squares = Uint8List(64);
    var rank = 7;
    var file = 0;
    for (var i = 0; i < board.length; i++) {
      final c = board.codeUnitAt(i);
      if (c == 0x2F) {
        // '/'
        if (file != 8 || rank == 0) return null;
        rank--;
        file = 0;
      } else if (c >= 0x31 && c <= 0x38) {
        file += c - 0x30;
        if (file > 8) return null;
      } else {
        final code = TesseraPiece.fromFenChar(c);
        if (code == null || file > 7) return null;
        squares[rank * 8 + file] = code;
        file++;
      }
    }
    if (rank != 0 || file != 8) return null;
    return squares;
  }

  /// Piece code on [square] (`0` when empty).
  int operator [](int square) => _squares[square];

  /// Square of the given side's king, or null.
  int? kingSquare(TesseraSide side) {
    final code = TesseraPiece.make(
      TesseraPiece.king,
      black: side == TesseraSide.black,
    );
    for (var s = 0; s < 64; s++) {
      if (_squares[s] == code) return s;
    }
    return null;
  }

  /// Number of occupied squares.
  int get pieceCount {
    var n = 0;
    for (var s = 0; s < 64; s++) {
      if (_squares[s] != 0) n++;
    }
    return n;
  }

  /// Returns the position after moving whatever stands on [from] to [to].
  ///
  /// This is board editing, not chess rules: it handles castling rook hops,
  /// en-passant captures and promotion only so callers without a rules engine
  /// (like the benchmark) can play plausible moves.
  TesseraPosition play(int from, int to, {int? promotion}) {
    final next = Uint8List.fromList(_squares);
    final code = next[from];
    if (code == 0 || from == to) return this;
    final kind = TesseraPiece.kindOf(code);
    final black = TesseraPiece.isBlack(code);
    final rank = TesseraSquare.rank(from);
    final homeRank = black ? 7 : 0;
    final target = next[to];
    final ownRook = TesseraPiece.make(TesseraPiece.rook, black: black);

    // Castling, written either way: the king two files over (e1g1), or the
    // king onto its own rook (e1h1, as dartchess and Chess960 record it).
    // The rook only hops when it is really there.
    final kingOntoRook =
        kind == TesseraPiece.king &&
        target == ownRook &&
        TesseraSquare.rank(to) == rank;
    // Two files over only castles from the e-file (e1/e8); any other two-file
    // king step in an editor is just a king move.
    final kingTwoFiles =
        kind == TesseraPiece.king &&
        rank == homeRank &&
        TesseraSquare.file(from) == 4 &&
        TesseraSquare.rank(to) == rank &&
        (TesseraSquare.file(to) - TesseraSquare.file(from)).abs() == 2;
    if (kingOntoRook || kingTwoFiles) {
      final kingSide = TesseraSquare.file(to) > TesseraSquare.file(from);
      final rookFrom =
          kingOntoRook ? to : TesseraSquare.at(kingSide ? 7 : 0, rank);
      if (next[rookFrom] == ownRook) {
        next[from] = 0;
        next[rookFrom] = 0;
        next[TesseraSquare.at(kingSide ? 6 : 2, rank)] = code;
        next[TesseraSquare.at(kingSide ? 5 : 3, rank)] = ownRook;
        return TesseraPosition.tryParse(_toBoardFen(next))!;
      }
    }

    next[from] = 0;
    // En passant: a pawn on its fifth rank moving diagonally onto an empty
    // square captures the enemy pawn beside it, and only if that pawn is
    // there.
    if (kind == TesseraPiece.pawn &&
        rank == (black ? 3 : 4) &&
        TesseraSquare.file(from) != TesseraSquare.file(to) &&
        target == 0) {
      final passed = TesseraSquare.at(TesseraSquare.file(to), rank);
      if (next[passed] == TesseraPiece.make(TesseraPiece.pawn, black: !black)) {
        next[passed] = 0;
      }
    }
    final lastRank = TesseraSquare.rank(to) == (black ? 0 : 7);
    next[to] =
        kind == TesseraPiece.pawn && lastRank
            ? TesseraPiece.make(promotion ?? TesseraPiece.queen, black: black)
            : code;
    return TesseraPosition.tryParse(_toBoardFen(next))!;
  }

  static String _toBoardFen(Uint8List squares) {
    const letters = ' PNBRQK  pnbrqk';
    final b = StringBuffer();
    for (var rank = 7; rank >= 0; rank--) {
      var empty = 0;
      for (var file = 0; file < 8; file++) {
        final code = squares[rank * 8 + file];
        if (code == 0) {
          empty++;
          continue;
        }
        if (empty > 0) b.write(empty);
        empty = 0;
        b.write(letters[code]);
      }
      if (empty > 0) b.write(empty);
      if (rank > 0) b.write('/');
    }
    return b.toString();
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is TesseraPosition && other.boardFen == boardFen);

  @override
  int get hashCode => boardFen.hashCode;

  @override
  String toString() => 'TesseraPosition($boardFen)';
}

/// A move from one square to another, optionally promoting.
final class TesseraMove {
  const TesseraMove(this.from, this.to, {this.promotion});

  final int from;
  final int to;

  /// Promotion piece kind ([TesseraPiece.queen] etc.), without color.
  final int? promotion;

  /// Parses `e2e4` / `e7e8q`. Returns null for anything else.
  static TesseraMove? tryUci(String? uci) {
    if (uci == null || (uci.length != 4 && uci.length != 5)) return null;
    final from = TesseraSquare.parse(uci.substring(0, 2));
    final to = TesseraSquare.parse(uci.substring(2, 4));
    if (from == null || to == null) return null;
    int? promotion;
    if (uci.length == 5) {
      promotion = switch (uci[4]) {
        'q' => TesseraPiece.queen,
        'r' => TesseraPiece.rook,
        'b' => TesseraPiece.bishop,
        'n' => TesseraPiece.knight,
        _ => null,
      };
      if (promotion == null) return null;
    }
    return TesseraMove(from, to, promotion: promotion);
  }

  String get uci {
    final p = switch (promotion) {
      TesseraPiece.queen => 'q',
      TesseraPiece.rook => 'r',
      TesseraPiece.bishop => 'b',
      TesseraPiece.knight => 'n',
      _ => '',
    };
    return '${TesseraSquare.name(from)}${TesseraSquare.name(to)}$p';
  }

  @override
  bool operator ==(Object other) =>
      other is TesseraMove &&
      other.from == from &&
      other.to == to &&
      other.promotion == promotion;

  @override
  int get hashCode => Object.hash(from, to, promotion);

  @override
  String toString() => 'TesseraMove($uci)';
}
