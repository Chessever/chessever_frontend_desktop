import 'package:chessever/desktop/services/engine/pv_san_formatter.dart';
import 'package:chessever/desktop/state/board_eval.dart';
import 'package:chessever/desktop/state/engine_formatted_display.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

const _start = 'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1';
const _lines = [
  'e2e4 e7e5 g1f3 b8c6 f1b5 a7a6 b5a4 g8f6 e1g1 f8e7 f1e1 b7b5',
  'd2d4 d7d5 c2c4 e7e6 b1c3 g8f6 c1g5 f8e7 e2e3 e8g8 g1f3 h7h6',
  'c2c4 e7e5 b1c3 g8f6 g1f3 b8c6 g2g3 d7d5 c4d5 f6d5 f1g2 d5b6',
];

BoardEvalState _reading(int depth) => BoardEvalState(
  pvs: [
    for (var i = 0; i < _lines.length; i++)
      BoardPv(evaluation: .3 - i / 10, mate: null, moves: _lines[i]),
  ],
  isEvaluating: true,
  depth: depth,
);

void main() {
  test('a batched reading formats exactly like one call per line', () {
    final batched = formatEnginePvSanLines({'fen': _start, 'lines': _lines});
    final perLine = [
      for (final moves in _lines)
        formatEnginePvSanLine({'fen': _start, 'moves': moves}),
    ];
    expect(batched, perLine);
    expect(batched.first.take(3), ['1.e4', 'e5', '2.Nf3']);
  });

  test('the display formats a whole MultiPV reading in one call', () async {
    var lineCalls = 0;
    var batchCalls = 0;
    final display = EngineFormattedDisplay(
      formatSan: (input) async {
        lineCalls++;
        return formatEnginePvSanLine(input);
      },
      formatSanLines: (fen, lines) async {
        batchCalls++;
        return formatEnginePvSanLines({'fen': fen, 'lines': lines});
      },
    );
    addTearDown(display.dispose);

    display.update(_start, _reading(12), enabled: true);
    await Future<void>.delayed(const Duration(milliseconds: 150));
    await Future<void>.delayed(Duration.zero);

    expect(batchCalls, 1);
    expect(lineCalls, 0);
    expect(display.snapshot?.sanLines, [
      for (final moves in _lines)
        formatEnginePvSanLine({'fen': _start, 'moves': moves}),
    ]);
  });

  test('worker isolates per reading: one per line before, one now', () async {
    const readings = 20;
    final perLine = Stopwatch()..start();
    for (var i = 0; i < readings; i++) {
      await Future.wait([
        for (final moves in _lines)
          compute(formatEnginePvSanLine, {'fen': _start, 'moves': moves}),
      ]);
    }
    perLine.stop();
    final batched = Stopwatch()..start();
    for (var i = 0; i < readings; i++) {
      await formatEnginePvSanLinesForDisplay(_start, _lines);
    }
    batched.stop();
    // ignore: avoid_print
    print(
      '$readings MultiPV-${_lines.length} readings: '
      '${readings * _lines.length} isolates in '
      '${perLine.elapsedMilliseconds} ms before, '
      '$readings isolates in ${batched.elapsedMilliseconds} ms now',
    );
    expect(
      await formatEnginePvSanLinesForDisplay(_start, _lines),
      formatEnginePvSanLines({'fen': _start, 'lines': _lines}),
    );
  });
}
