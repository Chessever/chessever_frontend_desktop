import 'package:chessground/chessground.dart';
import 'package:dartchess/dartchess.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

const _startingFen = 'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1';

class BoardEditorState {
  const BoardEditorState({
    this.pieces = const {},
    this.orientation = Side.white,
    this.sideToMove = Side.white,
    this.whiteKingsideCastle = true,
    this.whiteQueensideCastle = true,
    this.blackKingsideCastle = true,
    this.blackQueensideCastle = true,
    this.epSquare,
    this.halfmoves = 0,
    this.fullmoves = 1,
    this.selectedPiece,
    this.pointerMode = EditorPointerMode.drag,
    this.isDeleteMode = false,
    this.selectedDragSquare,
  });

  final Pieces pieces;
  final Side orientation;
  final Side sideToMove;
  final bool whiteKingsideCastle;
  final bool whiteQueensideCastle;
  final bool blackKingsideCastle;
  final bool blackQueensideCastle;
  final Square? epSquare;
  final int halfmoves;
  final int fullmoves;
  final Piece? selectedPiece;
  final EditorPointerMode pointerMode;
  final bool isDeleteMode;
  final Square? selectedDragSquare;

  /// Whether the position is a legal chess position that can be evaluated.
  ///
  /// Validates using dartchess to ensure the FEN won't crash Stockfish.
  /// Requires both kings, no pawns on back ranks, and the side not to move
  /// must not have their king in check.
  bool get isEvaluatable {
    // Quick pre-check: need both kings
    bool hasWhiteKing = false;
    bool hasBlackKing = false;
    for (final piece in pieces.values) {
      if (piece.role == Role.king) {
        if (piece.color == Side.white) hasWhiteKing = true;
        if (piece.color == Side.black) hasBlackKing = true;
      }
    }
    if (!hasWhiteKing || !hasBlackKing) return false;

    // Full legality check via dartchess
    try {
      final setup = Setup.parseFen(fullFen);
      Chess.fromSetup(setup, ignoreImpossibleCheck: true);
      return true;
    } catch (_) {
      return false;
    }
  }

  String get boardFen => writeFen(pieces);

  /// Whether the board allows this castling right: the king on e1/e8 and its
  /// own rook on the matching corner. Always worked out from the pieces, so
  /// it can differ from the right itself, which the user can turn off and a
  /// loaded position can lack.
  bool canCastle(Side side, {required bool kingside}) =>
      _hasCastlingPieces(pieces, side, kingside: kingside);

  String get fullFen {
    final board = boardFen;
    final turn = sideToMove == Side.white ? 'w' : 'b';
    final castling = _castlingString;
    final ep = epSquare?.name ?? '-';
    return '$board $turn $castling $ep $halfmoves $fullmoves';
  }

  String get _castlingString {
    final buf = StringBuffer();
    if (whiteKingsideCastle) buf.write('K');
    if (whiteQueensideCastle) buf.write('Q');
    if (blackKingsideCastle) buf.write('k');
    if (blackQueensideCastle) buf.write('q');
    final result = buf.toString();
    return result.isEmpty ? '-' : result;
  }

  BoardEditorState copyWith({
    Pieces? pieces,
    Side? orientation,
    Side? sideToMove,
    bool? whiteKingsideCastle,
    bool? whiteQueensideCastle,
    bool? blackKingsideCastle,
    bool? blackQueensideCastle,
    Square? Function()? epSquare,
    int? halfmoves,
    int? fullmoves,
    Piece? Function()? selectedPiece,
    EditorPointerMode? pointerMode,
    bool? isDeleteMode,
    Square? Function()? selectedDragSquare,
  }) {
    return BoardEditorState(
      pieces: pieces ?? this.pieces,
      orientation: orientation ?? this.orientation,
      sideToMove: sideToMove ?? this.sideToMove,
      whiteKingsideCastle: whiteKingsideCastle ?? this.whiteKingsideCastle,
      whiteQueensideCastle: whiteQueensideCastle ?? this.whiteQueensideCastle,
      blackKingsideCastle: blackKingsideCastle ?? this.blackKingsideCastle,
      blackQueensideCastle: blackQueensideCastle ?? this.blackQueensideCastle,
      epSquare: epSquare != null ? epSquare() : this.epSquare,
      halfmoves: halfmoves ?? this.halfmoves,
      fullmoves: fullmoves ?? this.fullmoves,
      selectedPiece:
          selectedPiece != null ? selectedPiece() : this.selectedPiece,
      pointerMode: pointerMode ?? this.pointerMode,
      isDeleteMode: isDeleteMode ?? this.isDeleteMode,
      selectedDragSquare:
          selectedDragSquare != null
              ? selectedDragSquare()
              : this.selectedDragSquare,
    );
  }
}

class BoardEditorNotifier extends StateNotifier<BoardEditorState> {
  BoardEditorNotifier()
    : super(BoardEditorState(pieces: readFen(_startingFen)));

  void reset() {
    state = BoardEditorState(pieces: readFen(_startingFen));
  }

  void clear() {
    state = const BoardEditorState(
      pieces: {},
      whiteKingsideCastle: false,
      whiteQueensideCastle: false,
      blackKingsideCastle: false,
      blackQueensideCastle: false,
    );
  }

  void flipBoard() {
    state = state.copyWith(
      orientation: state.orientation == Side.white ? Side.black : Side.white,
    );
  }

  void selectPiece(Piece? piece) {
    if (piece == null) {
      // Deselect
      state = state.copyWith(
        selectedPiece: () => null,
        pointerMode: EditorPointerMode.drag,
        isDeleteMode: false,
      );
    } else if (state.selectedPiece == piece && !state.isDeleteMode) {
      // Tap same piece again → deselect
      state = state.copyWith(
        selectedPiece: () => null,
        pointerMode: EditorPointerMode.drag,
        isDeleteMode: false,
      );
    } else {
      state = state.copyWith(
        selectedPiece: () => piece,
        pointerMode: EditorPointerMode.edit,
        isDeleteMode: false,
      );
    }
  }

  void toggleDeleteMode() {
    if (state.isDeleteMode) {
      state = state.copyWith(
        isDeleteMode: false,
        selectedPiece: () => null,
        pointerMode: EditorPointerMode.drag,
      );
    } else {
      state = state.copyWith(
        isDeleteMode: true,
        selectedPiece: () => null,
        pointerMode: EditorPointerMode.edit,
      );
    }
  }

  void onTapSquare(Square square) {
    if (state.pointerMode == EditorPointerMode.edit) return;

    final selected = state.selectedDragSquare;

    if (selected == null) {
      // No square selected yet — select if there's a piece
      if (state.pieces.containsKey(square)) {
        state = state.copyWith(selectedDragSquare: () => square);
      }
    } else if (selected == square) {
      // Same square tapped again — deselect
      state = state.copyWith(selectedDragSquare: () => null);
    } else {
      // Different square tapped — move the piece
      final piece = state.pieces[selected];
      if (piece != null) {
        final newPieces = Map<Square, Piece>.of(state.pieces);
        newPieces.remove(selected);
        newPieces[square] = piece;
        state = _withBoardMutation(
          pieces: newPieces,
          clearDragSquare: true,
        );
      } else {
        state = state.copyWith(selectedDragSquare: () => null);
      }
    }
  }

  void onEditedSquare(Square square) {
    _editSquare(square, oppositeColor: false);
  }

  void onEditedSquareWithOppositeColor(Square square) {
    _editSquare(square, oppositeColor: true);
  }

  void _editSquare(Square square, {required bool oppositeColor}) {
    final newPieces = Map<Square, Piece>.of(state.pieces);
    if (state.isDeleteMode) {
      newPieces.remove(square);
    } else if (state.selectedPiece != null) {
      final selected = state.selectedPiece!;
      newPieces[square] = oppositeColor
          ? Piece(
              color: selected.color == Side.white ? Side.black : Side.white,
              role: selected.role,
            )
          : selected;
    }
    state = _withBoardMutation(pieces: newPieces, clearDragSquare: true);
  }

  void onDroppedPiece(Square? origin, Square destination, Piece piece) {
    final newPieces = Map<Square, Piece>.of(state.pieces);
    if (origin != null) {
      newPieces.remove(origin);
    }
    newPieces[destination] = piece;
    state = _withBoardMutation(pieces: newPieces, clearDragSquare: true);
  }

  void onDiscardedPiece(Square square) {
    final newPieces = Map<Square, Piece>.of(state.pieces);
    newPieces.remove(square);
    state = _withBoardMutation(pieces: newPieces, clearDragSquare: true);
  }

  void setSideToMove(Side side) {
    state = state.copyWith(sideToMove: side);
  }

  void setLastPawnMove(String text) {
    final trimmed = text.trim().toLowerCase();
    if (trimmed.isEmpty || trimmed == '-') {
      state = state.copyWith(epSquare: () => null);
      return;
    }
    final lastMover = state.sideToMove == Side.white ? Side.black : Side.white;
    final pawnDestination = _lastPawnDestinationFromEnPassantInput(
      trimmed,
      lastMover: lastMover,
    );
    if (pawnDestination == null) return;

    final destinationRank = int.parse(pawnDestination[1]);
    final epRank = switch ((lastMover, destinationRank)) {
      (Side.white, 4) => 3,
      (Side.black, 5) => 6,
      _ => null,
    };
    if (epRank == null) return;
    state = state.copyWith(
      epSquare: () => Square.fromName('${pawnDestination[0]}$epRank'),
    );
  }

  void setFullmoves(int fullmoves) {
    if (fullmoves < 1) return;
    state = state.copyWith(fullmoves: fullmoves);
  }

  void toggleCastling({
    bool? whiteKingside,
    bool? whiteQueenside,
    bool? blackKingside,
    bool? blackQueenside,
  }) {
    // Any right can be turned off, but only one the board allows can be
    // turned on.
    bool next(bool? wanted, bool current, Side side, {required bool kingside}) {
      if (wanted == null) return current;
      return wanted && (current || state.canCastle(side, kingside: kingside));
    }

    state = state.copyWith(
      whiteKingsideCastle: next(
        whiteKingside,
        state.whiteKingsideCastle,
        Side.white,
        kingside: true,
      ),
      whiteQueensideCastle: next(
        whiteQueenside,
        state.whiteQueensideCastle,
        Side.white,
        kingside: false,
      ),
      blackKingsideCastle: next(
        blackKingside,
        state.blackKingsideCastle,
        Side.black,
        kingside: true,
      ),
      blackQueensideCastle: next(
        blackQueenside,
        state.blackQueensideCastle,
        Side.black,
        kingside: false,
      ),
    );
  }

  void loadFen(String fen) {
    final Setup setup;
    try {
      setup = Setup.parseFen(fen);
    } catch (_) {
      return;
    }

    final pieces = <Square, Piece>{};
    for (final (square, piece) in setup.board.pieces) {
      pieces[square] = piece;
    }

    state = state.copyWith(
      pieces: pieces,
      sideToMove: setup.turn,
      whiteKingsideCastle: _hasCastling(setup, Side.white, kingside: true),
      whiteQueensideCastle: _hasCastling(setup, Side.white, kingside: false),
      blackKingsideCastle: _hasCastling(setup, Side.black, kingside: true),
      blackQueensideCastle: _hasCastling(setup, Side.black, kingside: false),
      epSquare: () => setup.epSquare,
      halfmoves: setup.halfmoves,
      fullmoves: setup.fullmoves,
      selectedPiece: () => null,
      pointerMode: EditorPointerMode.drag,
      isDeleteMode: false,
    );
  }

  // Any board mutation invalidates the en-passant target and the
  // halfmove/fullmove counters parsed from a pasted FEN — they describe
  // a specific move history that no longer applies. Castling rights follow
  // the squares the edit changed.
  BoardEditorState _withBoardMutation({
    required Pieces pieces,
    bool clearDragSquare = false,
  }) {
    bool right(bool current, Side side, {required bool kingside}) =>
        _rightAfterEdit(
          before: state.pieces,
          after: pieces,
          current: current,
          side: side,
          kingside: kingside,
        );

    return state.copyWith(
      pieces: pieces,
      whiteKingsideCastle: right(
        state.whiteKingsideCastle,
        Side.white,
        kingside: true,
      ),
      whiteQueensideCastle: right(
        state.whiteQueensideCastle,
        Side.white,
        kingside: false,
      ),
      blackKingsideCastle: right(
        state.blackKingsideCastle,
        Side.black,
        kingside: true,
      ),
      blackQueensideCastle: right(
        state.blackQueensideCastle,
        Side.black,
        kingside: false,
      ),
      epSquare: () => null,
      halfmoves: 0,
      fullmoves: 1,
      selectedDragSquare: clearDragSquare ? () => null : null,
    );
  }

  // Castling rights in dartchess point at rook squares, which lets us
  // round-trip Shredder-FEN / X-FEN (e.g. "HAha"). Compare each rook
  // square to the king's file rather than only checking a1/h1/a8/h8.
  // A right with no rook behind it, or a king off its back rank, is illegal
  // and dartchess drops it, so it loads as off.
  static bool _hasCastling(Setup setup, Side side, {required bool kingside}) {
    final king = setup.board.kingOf(side);
    if (king == null || !SquareSet.backrankOf(side).has(king)) return false;
    final rooks =
        setup.castlingRights &
        SquareSet.backrankOf(side) &
        setup.board.bySide(side) &
        setup.board.rooks;
    return rooks.squares.any((sq) => kingside ? sq > king : sq < king);
  }
}

({Square king, Square rook}) _castlingHomes(
  Side side, {
  required bool kingside,
}) => switch ((side, kingside)) {
  (Side.white, true) => (king: Square.e1, rook: Square.h1),
  (Side.white, false) => (king: Square.e1, rook: Square.a1),
  (Side.black, true) => (king: Square.e8, rook: Square.h8),
  (Side.black, false) => (king: Square.e8, rook: Square.a8),
};

bool _hasCastlingPieces(Pieces pieces, Side side, {required bool kingside}) {
  final homes = _castlingHomes(side, kingside: kingside);
  return pieces[homes.king] == Piece(color: side, role: Role.king) &&
      pieces[homes.rook] == Piece(color: side, role: Role.rook);
}

/// The right after the board goes from [before] to [after].
///
/// With king and rook home, an edit to either square turns the right on. Any
/// other edit leaves it alone, so a right the user turned off, or one a
/// loaded position lacks, stays off.
bool _rightAfterEdit({
  required Pieces before,
  required Pieces after,
  required bool current,
  required Side side,
  required bool kingside,
}) {
  if (_hasCastlingPieces(after, side, kingside: kingside)) {
    final homes = _castlingHomes(side, kingside: kingside);
    final touched =
        before[homes.king] != after[homes.king] ||
        before[homes.rook] != after[homes.rook];
    return touched || current;
  }
  if (!current) return false;
  // Only a loaded Chess960 position still has a right here. It lasts while
  // its king and rook stay put.
  final pair = _outermostCastlingPair(after, side, kingside: kingside);
  return pair != null &&
      pair == _outermostCastlingPair(before, side, kingside: kingside);
}

/// The back-rank king and the outermost own rook on the castling flank: the
/// pair a K/Q/k/q letter stands for in X-FEN.
({Square king, Square rook})? _outermostCastlingPair(
  Pieces pieces,
  Side side, {
  required bool kingside,
}) {
  final backrank = SquareSet.backrankOf(side).squares;
  final king =
      backrank
          .where((sq) => pieces[sq] == Piece(color: side, role: Role.king))
          .firstOrNull;
  if (king == null) return null;
  final rooks = backrank.where(
    (sq) =>
        pieces[sq] == Piece(color: side, role: Role.rook) &&
        (kingside ? sq > king : sq < king),
  );
  final rook = kingside ? rooks.lastOrNull : rooks.firstOrNull;
  return rook == null ? null : (king: king, rook: rook);
}

String? _lastPawnDestinationFromEnPassantInput(
  String raw, {
  required Side lastMover,
}) {
  final trimmed = raw.trim().toLowerCase();
  if (RegExp(r'^[a-h][1-8]$').hasMatch(trimmed)) return trimmed;

  // Chess-player shorthand: "ed" means the e-pawn can capture on the d-file
  // en passant. FEN stores the captured pawn's destination square instead.
  if (!RegExp(r'^[a-h][a-h]$').hasMatch(trimmed)) return null;
  final fromFile = trimmed.codeUnitAt(0);
  final capturedFile = trimmed.codeUnitAt(1);
  if ((fromFile - capturedFile).abs() != 1) return null;
  final capturedRank = lastMover == Side.white ? '4' : '5';
  return '${trimmed[1]}$capturedRank';
}

final boardEditorProvider =
    StateNotifierProvider.autoDispose<BoardEditorNotifier, BoardEditorState>(
      (ref) => BoardEditorNotifier(),
    );
