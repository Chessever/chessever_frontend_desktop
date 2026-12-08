import 'package:chessever/desktop/panes/play_active_game.dart';
import 'package:chessever/desktop/services/play/play_analysis_cursor.dart';
import 'package:chessever/screens/chessboard/analysis/chess_game.dart';
import 'package:dartchess/dartchess.dart';
import 'package:flutter_test/flutter_test.dart';

/// A finished game as Play keeps it: a live notation game (its mainline
/// never extends) with [ucis] as its moves.
ChessGame _game(List<String> ucis) {
  Position position = Chess.initial;
  final mainline = <ChessMove>[];
  for (final uci in ucis) {
    final move = Move.parse(uci)!;
    final (next, san) = position.makeSan(move);
    mainline.add(
      ChessMove(
        num: position.fullmoves,
        fen: next.fen,
        san: san,
        uci: uci,
        turn: position.turn == Side.white ? ChessColor.white : ChessColor.black,
      ),
    );
    position = next;
  }
  return ChessGame(
    gameId: 'play-active',
    startingFen: Chess.initial.fen,
    metadata: <String, dynamic>{ChessGame.metadataIsLiveKey: true},
    mainline: mainline,
  );
}

// Fool's mate: the game ends in checkmate.
const _foolsMate = <String>['f2f3', 'e7e5', 'g2g4', 'd8h4'];
const _open = <String>['e2e4', 'e7e5', 'g1f3', 'b8c6'];

void main() {
  test('a move from the final position starts a line; the game stays', () {
    final game = _game(_open);
    final end = PlayAnalysisCursor.atPly(game, _open.length);
    final next = end.play('f1b5');

    expect(next, isNotNull);
    expect(next!.game.mainline.map((m) => m.uci), _open);
    expect(next.inLine, isTrue);
    expect(next.gamePly, isNull);
    expect(next.branchPly, _open.length);
    expect(next.moveUcis, [..._open, 'f1b5']);
    expect(playAnalysisMoveLabel(next), '3. Bb5 · line');

    // The line grows from its own end.
    final deeper = next.play('a7a6');
    expect(deeper!.moveUcis, [..._open, 'f1b5', 'a7a6']);
    expect(deeper.game.mainline.length, _open.length);
  });

  test('moves can be made from any earlier position of the game', () {
    final game = _game(_open);
    final atTwo = PlayAnalysisCursor.atPly(game, 2);

    // The game's own next move follows the game.
    final followed = atTwo.play('g1f3');
    expect(followed!.gamePly, 3);
    expect(followed.game, same(game));

    // Another move starts a line from there.
    final branched = atTwo.play('f1c4');
    expect(branched!.inLine, isTrue);
    expect(branched.branchPly, 2);
    expect(branched.moveUcis, ['e2e4', 'e7e5', 'f1c4']);
    expect(branched.game.mainline.map((m) => m.uci), _open);

    // The same move again enters the line instead of adding another.
    final again = PlayAnalysisCursor(
      game: branched.game,
      pointer: const <int>[1],
    ).play('f1c4');
    expect(again!.pointer, branched.pointer);
    expect(again.game, same(branched.game));

    // From the start too.
    final fromStart = PlayAnalysisCursor.atPly(branched.game, 0).play('d2d4');
    expect(fromStart!.moveUcis, ['d2d4']);
    expect(fromStart.branchPly, 0);
    expect(fromStart.game.mainline.map((m) => m.uci), _open);
  });

  test('an illegal move, or any move after checkmate, is refused', () {
    final game = _game(_foolsMate);
    final mate = PlayAnalysisCursor.atPly(game, _foolsMate.length);
    expect(mate.position.isCheckmate, isTrue);
    expect(mate.play('e2e4'), isNull);

    final start = PlayAnalysisCursor.atPly(game, 0);
    expect(start.play('e2e5'), isNull);
  });

  test('navigation stays inside a line and back out to the game', () {
    final game = _game(_open);
    var cursor = PlayAnalysisCursor.atPly(game, 2).play('f1c4')!;
    cursor = cursor.play('f8c5')!;

    // A line's end goes no further.
    expect(cursor.next(), isNull);
    expect(cursor.canGoForward, isFalse);

    // Back through the line onto the position it left from.
    final back = cursor.previous()!.previous()!;
    expect(back.gamePly, 2);
    expect(back.inLine, isFalse);

    // Forward from there follows the game.
    expect(back.next()!.gamePly, 3);
    expect(back.lineEnd()!.gamePly, _open.length);
    expect(back.jumpTo(const <int>[])!.gamePly, 0);
  });

  test('a replacing first move steps back to the start', () {
    final game = _game(_open);
    final line = PlayAnalysisCursor.atPly(game, 0).play('d2d4')!;
    expect(line.previous()!.gamePly, 0);
  });

  test('deleting a line takes the board back to where it left', () {
    final game = _game(_open);
    final line = PlayAnalysisCursor.atPly(game, 2).play('f1c4')!;
    final head = line.pointer;
    final deleted = line.deleteLine(head)!;
    expect(deleted.gamePly, 2);
    expect(deleted.game.mainline[1].variations, isNull);
    expect(deleted.game.mainline.map((m) => m.uci), _open);
  });

  test('deleting an earlier line keeps the board on its own line', () {
    final game = _game(_open);
    final first = PlayAnalysisCursor.atPly(game, 2).play('f1c4')!;
    final second =
        PlayAnalysisCursor(
          game: first.game,
          pointer: const <int>[1],
        ).play('d2d4')!;
    expect(second.pointer, [1, 1, 0]);

    final afterDelete = second.deleteLine(const <int>[1, 0, 0])!;
    expect(afterDelete.pointer, [1, 0, 0]);
    expect(afterDelete.moveUcis, ['e2e4', 'e7e5', 'd2d4']);
  });
}
