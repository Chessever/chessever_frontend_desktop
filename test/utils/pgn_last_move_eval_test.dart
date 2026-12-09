import 'package:chessever/utils/pgn_last_move_eval.dart';
import 'package:flutter_test/flutter_test.dart';

// After 1. e4 e5 2. Nf3 Nc6: White to move, move 3.
const _afterNc6 =
    'r1bqkbnr/pppp1ppp/2n5/4p3/4P3/5N2/PPPP1PPP/RNBQKB1R w KQkq - 2 3';

const _reported = '''
[Event "Test Open"]
[White "A"]
[Black "B"]
[Result "1/2-1/2"]

1. e4 { [%eval 0.18] [%clk 1:30:00] } 1... e5 { [%eval 0.25] [%clk 1:29:58] }
2. Nf3 { [%eval 0.2] } 2... Nc6 { [%eval 0.31,22] [%clk 1:29:10] } 1/2-1/2
''';

void main() {
  test('reads the last main-line move eval, White-relative centipawns', () {
    final eval = lastMoveEvalFromPgn(pgn: _reported, fen: _afterNc6)!;
    expect(eval.pvs.single.cp, 31);
    expect(eval.pvs.single.isMate, isFalse);
    expect(eval.depth, 22);
  });

  test('a PGN that trails the position does not label it', () {
    // The FEN is one move ahead of the PGN (3. Bb5 played, not yet in pgn).
    const afterBb5 =
        'r1bqkbnr/pppp1ppp/2n5/1B2p3/4P3/5N2/PPPP1PPP/RNBQK2R b KQkq - 3 3';
    expect(lastMoveEvalFromPgn(pgn: _reported, fen: afterBb5), isNull);
  });

  test('a live PGN with clocks only has no eval', () {
    const live =
        '1. e4 { [%clk 1:30:00] } 1... e5 { [%clk 1:29:58] } '
        '2. Nf3 { [%clk 1:29:40] } 2... Nc6 { [%clk 1:29:10] } *';
    expect(lastMoveEvalFromPgn(pgn: live, fen: _afterNc6), isNull);
  });

  test('mate scores keep their sign', () {
    const pgn =
        '1. f3 { [%eval -0.5] } 1... e5 { [%eval 0.1] } '
        '2. g4 { [%eval #-1] } 0-1';
    const afterG4 =
        'rnbqkbnr/pppp1ppp/8/4p3/6P1/5P2/PPPPP2P/RNBQKBNR b KQkq - 0 2';
    final pv = lastMoveEvalFromPgn(pgn: pgn, fen: afterG4)!.pvs.single;
    expect(pv.isMate, isTrue);
    expect(pv.mate, -1);
    expect(pv.cp, -100000);
  });

  test('variations and unnumbered Black moves do not shift the count', () {
    const pgn =
        '1. e4 e5 2. Nf3 { [%eval 0.2] } (2. Bc4 Nf6 3. d3) '
        '2... Nc6 { [%eval 0.3] } (2... d6 3. d4 { [%eval 0.6] }) 1-0';
    expect(lastMoveEvalFromPgn(pgn: pgn, fen: _afterNc6)!.pvs.single.cp, 30);
  });
}
