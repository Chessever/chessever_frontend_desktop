// Renders the paper (Kirigami) boards to PNG files through the real board,
// for reviewing the art and its motion without launching an app. Skipped
// unless TESSERA_PREVIEW_DIR is set:
//
//   TESSERA_PREVIEW_DIR=/tmp/tessera flutter test test/paper_preview_test.dart
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tessera_chess/tessera_chess.dart';

final String? _out = Platform.environment['TESSERA_PREVIEW_DIR'];

Future<void> _save(WidgetTester tester, GlobalKey key, String name) async {
  await tester.runAsync(() async {
    final boundary =
        key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: 2);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    File('$_out/$name.png').writeAsBytesSync(bytes!.buffer.asUint8List());
  });
}

Widget _frame(GlobalKey key, Widget child) => Directionality(
  textDirection: TextDirection.ltr,
  child: RepaintBoundary(
    key: key,
    child: ColoredBox(
      color: const Color(0xFF16120F),
      child: Padding(padding: const EdgeInsets.all(16), child: child),
    ),
  ),
);

TesseraTheme _paper(TesseraBoardTheme board) =>
    TesseraTheme(board: board, pieces: TesseraPieceSet.kirigami);

const _middlegame =
    'r1bq1rk1/pp2bppp/2n1pn2/3p4/2PP4/2N1PN2/PP1B1PPP/R2QKB1R w KQ - 0 9';
const _foolsMate =
    'rnb1kbnr/pppp1ppp/8/4p3/6Pq/5P2/PPPPP2P/RNBQKBNR w KQkq - 1 3';

void main() {
  testWidgets('render paper previews', skip: _out == null, (tester) async {
    Directory(_out!).createSync(recursive: true);
    tester.view.physicalSize = const Size(2400, 1800);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final key = GlobalKey();
    final boards = [
      TesseraBoardTheme.kraft,
      TesseraBoardTheme.sage,
      TesseraBoardTheme.slate,
    ];

    // 1. The three papers at play size, at rest: last move, check, corners.
    await tester.pumpWidget(
      _frame(
        key,
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final (i, board) in boards.indexed)
              Padding(
                padding: const EdgeInsets.only(right: 16),
                child: SizedBox.square(
                  dimension: 360,
                  child: TesseraBoard(
                    fen: i == 1 ? _foolsMate : _middlegame,
                    theme: _paper(board),
                    borderRadius: 8,
                    lastMove: TesseraMove.tryUci(i == 1 ? 'd8h4' : 'c1d2'),
                    checkSquare: i == 1 ? TesseraSquare.parse('e1') : null,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
    await tester.pump();
    await _save(tester, key, 'paper_boards');

    // 2. Feed-card sizes.
    await tester.pumpWidget(
      _frame(
        key,
        Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final board in boards)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (final side in [176.0, 120.0, 88.0])
                      Padding(
                        padding: const EdgeInsets.only(right: 12),
                        child: SizedBox.square(
                          dimension: side,
                          child: TesseraBoard(
                            fen: _middlegame,
                            theme: _paper(board),
                            borderRadius: 4,
                            lastMove: TesseraMove.tryUci('c1d2'),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
    await tester.pump();
    await _save(tester, key, 'paper_small');

    // 3. Motion, frozen at moments: a quiet knight hop, a capture, a
    // promotion and a check, each played on its own kraft board.
    final scenes = [
      (
        'rnbqkbnr/pppp1ppp/8/4p3/4P3/8/PPPP1PPP/RNBQKBNR',
        'rnbqkbnr/pppp1ppp/8/4p3/4P3/5N2/PPPP1PPP/RNBQKB1R',
        'g1f3',
        null,
      ),
      (
        'rnbqkbnr/pppp1ppp/8/4p3/3P4/8/PPP1PPPP/RNBQKBNR',
        'rnbqkbnr/pppp1ppp/8/4P3/8/8/PPP1PPPP/RNBQKBNR',
        'd4e5',
        null,
      ),
      ('4k3/P7/8/8/8/8/8/4K3', 'Q3k3/8/8/8/8/8/8/4K3', 'a7a8', null),
      (
        'rnbqkbnr/pppp1ppp/8/4p3/4P3/5Q2/PPPP1PPP/RNB1KBNR',
        'rnbqkbnr/pppp1Qpp/8/4p3/4P3/8/PPPP1PPP/RNB1KBNR',
        'f3f7',
        TesseraSquare.parse('e8'),
      ),
    ];
    final after = ValueNotifier(false);
    addTearDown(after.dispose);
    await tester.pumpWidget(
      _frame(
        key,
        ValueListenableBuilder<bool>(
          valueListenable: after,
          builder:
              (context, done, _) => Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final (before, next, uci, check) in scenes)
                    Padding(
                      padding: const EdgeInsets.only(right: 16),
                      child: SizedBox.square(
                        dimension: 270,
                        child: TesseraBoard(
                          fen: done ? next : before,
                          theme: TesseraTheme.kirigami,
                          borderRadius: 8,
                          lastMove: done ? TesseraMove.tryUci(uci) : null,
                          checkSquare: done ? check : null,
                        ),
                      ),
                    ),
                ],
              ),
        ),
      ),
    );
    await tester.pump();
    after.value = true;
    await tester.pump();
    var elapsed = 0;
    for (final at in [120, 190, 260, 330, 420, 900]) {
      while (elapsed < at) {
        await tester.pump(const Duration(milliseconds: 10));
        elapsed += 10;
      }
      await _save(tester, key, 'paper_fx_${at}ms');
    }
  });
}
