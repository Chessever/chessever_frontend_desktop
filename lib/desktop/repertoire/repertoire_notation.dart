import 'package:chessever/desktop/repertoire/repertoire_match.dart';
import 'package:chessever/desktop/services/play/play_analysis_cursor.dart';
import 'package:chessever/screens/chessboard/analysis/chess_game.dart';
import 'package:chessever/screens/chessboard/analysis/chess_game_navigator.dart';
import 'package:chessever/widgets/search/opening_search_suggestion.dart';
import 'package:dartchess/dartchess.dart';

/// The notation built in Add Position: a line, its sublines and the move on
/// the board. Edited by the Board's own rules ([ChessGameNavigator]), so the
/// regular notation widget shows it. Saving a position never changes it, and
/// editing it never changes a saved position.
class RepertoireNotation {
  RepertoireNotation() {
    _start(Chess.initial.fen, const []);
  }

  static int _started = 0;

  late PlayAnalysisCursor _cursor;
  late Position _position;
  PlayAnalysisCursor? _cleared;
  final _openings = <String, OpeningSearchSuggestion?>{};

  ChessGame get game => _cursor.game;
  ChessMovePointer get pointer => _cursor.pointer;
  Position get position => _position;
  Move? get lastMove => _cursor.lastMove;

  bool get canGoBack => _cursor.canGoBack;
  bool get canGoForward => _cursor.canGoForward;
  ChessMovePointer? get nextPointer => _cursor.next()?.pointer;
  bool get canUndoReset => _cleared != null;
  bool get canReset => game.mainline.isNotEmpty || !_fromInitial;
  bool get atStart =>
      repertoirePositionKey(position.fen) ==
      repertoirePositionKey(Chess.initial.fen);
  bool get _fromInitial => game.startingFen == Chess.initial.fen;

  List<ChessMove> get _path =>
      ChessGameNavigatorState(game: game, movePointer: pointer).fullMovePath;

  /// The moves to the board. A line from a pasted FEN cannot replay from the
  /// initial position, so it has none.
  List<String> get moves =>
      _fromInitial ? [for (final move in _path) move.san] : const [];

  /// The last named opening on the way to the board, never a continuation.
  OpeningSearchSuggestion? get opening {
    final fens = [
      if (!_fromInitial) game.startingFen,
      for (final move in _path) move.fen,
    ];
    for (final fen in fens.reversed) {
      final named = _openings.putIfAbsent(repertoirePositionKey(fen), () {
        final matches = OpeningLineMatches.atPosition(
          Chess.fromSetup(Setup.parseFen(fen), ignoreImpossibleCheck: true),
        );
        return matches.endingCount > 0 ? matches[0] : null;
      });
      if (named != null) return named;
    }
    return null;
  }

  void _show(PlayAnalysisCursor? next) {
    if (next == null) return;
    _cleared = null;
    _cursor = next;
    _position = next.position;
  }

  void _start(String fen, ChessLine line) => _show(
    PlayAnalysisCursor(
      game: ChessGame(
        // A new id each time, so the notation widget drops the old moves.
        gameId: 'repertoire-notation-${_started++}',
        startingFen: fen,
        metadata: const {},
        mainline: line,
      ),
      pointer: line.isEmpty ? const [] : [line.length - 1],
    ),
  );

  /// Clears the board. [undoReset] brings it all back until the next change.
  void reset() {
    final before = canReset ? _cursor : null;
    _start(Chess.initial.fen, const []);
    _cleared = before;
  }

  void undoReset() => _show(_cleared);

  /// Starts a new notation from [moves] of the initial board, or without any
  /// from [fen].
  void load(List<String> moves, {String? fen}) {
    if (moves.isEmpty && fen != null) return _start(fen, const []);
    Position position = Chess.initial;
    final line = <ChessMove>[];
    for (final token in moves) {
      final move = position.parseSan(token.replaceAll(RegExp(r'[+#!?]'), ''));
      if (move == null) break;
      final (next, san) = position.makeSan(move);
      line.add(
        ChessMove(
          num: position.fullmoves,
          fen: next.fen,
          san: san,
          uci: move.uci,
          turn:
              position.turn == Side.white ? ChessColor.white : ChessColor.black,
        ),
      );
      position = next;
    }
    _start(Chess.initial.fen, line);
  }

  void jump(ChessMovePointer target) => _show(_cursor.jumpTo(target));
  void back() => _show(_cursor.previous());
  void forward() => _show(_cursor.next());
  void toStart() => jump(const []);
  void toEnd() => _show(_cursor.lineEnd());

  /// Follows a move the notation has, and adds any other: at the end of a
  /// line it goes on, anywhere else it starts a subline.
  void play(Move move) {
    if (!position.isLegal(move)) return;
    final known = _continuation(position.makeSan(move).$2);
    if (known != null) return jump(known);
    _edit((navigator) => navigator.makeOrGoToMove(move.uci));
  }

  /// Where [san] already leads from the board. By SAN, because castling has
  /// two spellings in UCI.
  ChessMovePointer? _continuation(String san) {
    final next = _cursor.next();
    if (next != null) {
      final move = next.move!;
      if (move.san == san) return next.pointer;
      // Another first move hangs from the first move, not before it.
      final other = _variation(move, san, replaces: true);
      if (other != null) return [...next.pointer, other, 0];
    }
    final current = _cursor.move;
    if (current == null) return null;
    final after = _variation(current, san, replaces: false);
    return after == null ? null : [...pointer, after, 0];
  }

  int? _variation(ChessMove anchor, String san, {required bool replaces}) {
    final index = (anchor.variations ?? const <ChessLine>[]).indexWhere(
      (line) =>
          line.isNotEmpty &&
          (line.first.turn == anchor.turn) == replaces &&
          line.first.san == san,
    );
    return index < 0 ? null : index;
  }

  void promote(ChessMovePointer head) =>
      _edit((navigator) => navigator.promoteVariationToMainline(head));

  void deleteLine(ChessMovePointer head) => _show(_cursor.deleteLine(head));

  void deleteAfter(ChessMovePointer move) =>
      _edit((navigator) => navigator.deleteContinuationAfterPointer(move));

  void _edit(void Function(ChessGameNavigator navigator) edit) {
    final navigator = _Navigator(game)..goToMovePointerUnchecked(pointer);
    edit(navigator);
    final next = navigator.current;
    _show(PlayAnalysisCursor(game: next.game, pointer: next.movePointer));
  }
}

class _Navigator extends ChessGameNavigator {
  _Navigator(super.game);

  ChessGameNavigatorState get current => state;
}
