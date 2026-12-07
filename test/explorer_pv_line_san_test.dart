import 'package:chessever/screens/gamebase/providers/explorer_eval_provider.dart';
import 'package:flutter_test/flutter_test.dart';

const _start = 'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1';

void main() {
  test('an engine line reads the same SAN as before, on demand', () {
    final line = ExplorerPvLine.fromUci(
      evaluation: 0.3,
      baseFen: _start,
      uciMoves: const ['e2e4', 'e7e5', 'g1f3', 'b8c6', 'f1b5'],
    );

    expect(line.uciMoves, ['e2e4', 'e7e5', 'g1f3', 'b8c6', 'f1b5']);
    expect(line.sanMoves, ['e4', 'e5', 'Nf3', 'Nc6', 'Bb5']);
    expect(identical(line.sanMoves, line.sanMoves), isTrue);
    expect(line.isEmpty, isFalse);
  });

  test('SAN stops at the first move that is not legal', () {
    expect(explorerUciToSanMoves(_start, const ['e2e4', 'e2e4', 'g1f3']), [
      'e4',
    ]);
    expect(explorerUciToSanMoves(_start, const ['e2', 'e2e4']), isEmpty);
    expect(
      explorerUciToSanMoves('7k/P7/8/8/8/8/8/K7 w - - 0 1', const ['a7a8q']),
      ['a8=Q+'],
    );
  });

  test('a line built with SAN keeps it', () {
    final line = ExplorerPvLine(
      sanMoves: const ['e4'],
      uciMoves: const ['e2e4'],
    );
    expect(line.sanMoves, ['e4']);
    expect(ExplorerPvLine().isEmpty, isTrue);
  });
}
