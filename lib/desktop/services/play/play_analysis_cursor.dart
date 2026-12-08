import 'package:chessever/screens/chessboard/analysis/chess_game.dart';
import 'package:chessever/screens/chessboard/analysis/chess_game_navigator.dart';
import 'package:dartchess/dartchess.dart';
import 'package:flutter/foundation.dart';

/// A finished Play game read freely: the game's own moves, the lines the
/// reader played from its positions, and where the board is.
///
/// The game's moves never change. A move that differs from the game's next
/// move starts a line from that position, and so does a move played from the
/// game's final position, so the game keeps its numbering and its move marks.
/// Lines are kept by the Board's rules ([ChessGameNavigator.makeOrGoToMove]),
/// so the move list shows them as it shows any variation.
@immutable
class PlayAnalysisCursor {
  PlayAnalysisCursor({required this.game, required ChessMovePointer pointer})
    : pointer = List<int>.unmodifiable(pointer);

  /// The board at [ply] of the game (0 is the starting position).
  factory PlayAnalysisCursor.atPly(ChessGame game, int ply) {
    final clamped = ply.clamp(0, game.mainline.length);
    return PlayAnalysisCursor(
      game: game,
      pointer: clamped == 0 ? const <int>[] : <int>[clamped - 1],
    );
  }

  /// The game, with the reader's lines hung from its moves.
  final ChessGame game;

  /// Where the board is: empty for the starting position, `[i]` after the
  /// game's move `i`, longer inside a line.
  final ChessMovePointer pointer;

  /// The board shows a line the reader played, not the game.
  bool get inLine => pointer.length >= 3;

  /// The game's ply on the board, or null inside a line.
  int? get gamePly {
    if (inLine) return null;
    return pointer.isEmpty ? 0 : pointer.first + 1;
  }

  /// The game's ply the board's line leaves from (the board's own ply on
  /// the game).
  int get branchPly {
    final ply = gamePly;
    if (ply != null) return ply;
    final anchor = game.mainline[pointer.first];
    final line = anchor.variations?[pointer[1]];
    // A line that replaces the anchor move itself (a different first move)
    // leaves from the position before it.
    final replacesAnchor =
        line != null && line.isNotEmpty && line.first.turn == anchor.turn;
    return replacesAnchor ? pointer.first : pointer.first + 1;
  }

  /// The move that made the position on the board; null at the start.
  ChessMove? get move => _moveAt(game, pointer);

  Position get position {
    final fen = move?.fen ?? game.startingFen;
    try {
      return Chess.fromSetup(Setup.parseFen(fen), ignoreImpossibleCheck: true);
    } catch (_) {
      return Chess.initial;
    }
  }

  NormalMove? get lastMove {
    final uci = move?.uci;
    if (uci == null) return null;
    final parsed = Move.parse(uci);
    return parsed is NormalMove ? parsed : null;
  }

  /// Every move from the start to the board, through the line it is in.
  List<String> get moveUcis => List<String>.unmodifiable(
    ChessGameNavigatorState(
      game: game,
      movePointer: pointer,
    ).fullMovePath.map((m) => m.uci),
  );

  bool get canGoBack => pointer.isNotEmpty;

  bool get canGoForward => _nextPointer(game, pointer) != null;

  PlayAnalysisCursor _at(ChessMovePointer next) =>
      PlayAnalysisCursor(game: game, pointer: next);

  /// One move back, out of a line onto the position it left from.
  PlayAnalysisCursor? previous() {
    final previous = _previousPointer(game, pointer);
    return previous == null ? null : _at(previous);
  }

  /// One move on along the line the board is in. A line's last move goes
  /// no further: the game's next move is not what follows it.
  PlayAnalysisCursor? next() {
    final next = _nextPointer(game, pointer);
    return next == null ? null : _at(next);
  }

  /// The last move of the line the board is in.
  PlayAnalysisCursor? lineEnd() {
    final line = _lineAt(game, pointer);
    if (line == null || line.isEmpty) return null;
    final end =
        pointer.isEmpty
            ? <int>[line.length - 1]
            : (List<int>.of(pointer)..last = line.length - 1);
    if (listEquals(end, pointer)) return null;
    return _at(end);
  }

  /// The board at [target], when it is a move of this game or its lines.
  PlayAnalysisCursor? jumpTo(ChessMovePointer target) {
    if (target.isNotEmpty && _moveAt(game, target) == null) return null;
    return _at(target);
  }

  /// Plays [uci] from the board: the game's next move (or a line's) is
  /// followed, a known line is entered, anything else starts a line.
  /// Null when the move is illegal here.
  PlayAnalysisCursor? play(String uci) {
    // A game with no moves has nothing to hang a line from, and its moves
    // must stay the game's.
    if (game.mainline.isEmpty) return null;
    final navigator = _CursorNavigator(game)..goToMovePointerUnchecked(pointer);
    navigator.makeOrGoToMove(uci);
    final next = navigator.current;
    final unchanged =
        identical(next.game, game) && listEquals(next.movePointer, pointer);
    if (unchanged) return null;
    if (next.game.mainline.length != game.mainline.length) return null;
    return PlayAnalysisCursor(game: next.game, pointer: next.movePointer);
  }

  /// Removes the line starting at [head]. The board leaves it for the
  /// position the line left from when it was on it.
  PlayAnalysisCursor? deleteLine(ChessMovePointer head) {
    if (head.length < 3 || _moveAt(game, head) == null) return null;
    final navigator = _CursorNavigator(game)..goToMovePointerUnchecked(pointer);
    navigator.deleteVariationAtPointer(head);
    final next = navigator.current;
    if (identical(next.game, game)) return null;
    final parent = head.sublist(0, head.length - 2);
    final kept =
        next.movePointer.isEmpty || _moveAt(next.game, next.movePointer) != null
            ? next.movePointer
            : parent;
    // A line after the deleted one moved up a place; keeping its old index
    // would put the board on a different line.
    final shifted =
        _startsWith(pointer, parent) &&
        pointer.length > parent.length &&
        pointer[parent.length] > head[parent.length];
    return PlayAnalysisCursor(
      game: next.game,
      pointer:
          shifted
              ? (List<int>.of(pointer)
                ..[parent.length] = pointer[parent.length] - 1)
              : kept,
    );
  }
}

class _CursorNavigator extends ChessGameNavigator {
  _CursorNavigator(super.game);

  ChessGameNavigatorState get current => state;
}

bool _startsWith(ChessMovePointer pointer, ChessMovePointer prefix) {
  if (prefix.length > pointer.length) return false;
  for (var i = 0; i < prefix.length; i++) {
    if (pointer[i] != prefix[i]) return false;
  }
  return true;
}

ChessLine? _lineAt(ChessGame game, ChessMovePointer pointer) {
  ChessLine? line = game.mainline;
  ChessMove? move;
  for (var i = 0; i < pointer.length; i++) {
    final index = pointer[i];
    if (i.isEven) {
      if (line == null || index < 0 || index >= line.length) return null;
      move = line[index];
    } else {
      final variations = move?.variations;
      if (variations == null || index < 0 || index >= variations.length) {
        return null;
      }
      line = variations[index];
    }
  }
  return line;
}

ChessMove? _moveAt(ChessGame game, ChessMovePointer pointer) {
  if (pointer.isEmpty || pointer.length.isEven) return null;
  final line = _lineAt(game, pointer);
  if (line == null) return null;
  final index = pointer.last;
  return index >= 0 && index < line.length ? line[index] : null;
}

ChessMovePointer? _nextPointer(ChessGame game, ChessMovePointer pointer) {
  final line = _lineAt(game, pointer);
  if (line == null) return null;
  if (pointer.isEmpty) return line.isEmpty ? null : const <int>[0];
  if (pointer.last + 1 >= line.length) return null;
  return List<int>.of(pointer)..last = pointer.last + 1;
}

ChessMovePointer? _previousPointer(ChessGame game, ChessMovePointer pointer) {
  if (pointer.isEmpty) return null;
  if (pointer.last > 0) return List<int>.of(pointer)..last = pointer.last - 1;
  if (pointer.length < 3) return const <int>[];
  // The first move of a line: back to the position the line left from.
  final parent = pointer.sublist(0, pointer.length - 2);
  final anchor = _moveAt(game, parent);
  final line = anchor?.variations?[pointer[pointer.length - 2]];
  final replacesAnchor =
      anchor != null &&
      line != null &&
      line.isNotEmpty &&
      line.first.turn == anchor.turn;
  return replacesAnchor ? _previousPointer(game, parent) : parent;
}
