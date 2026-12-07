// Shared preview renderer for piece sets and boards. A set's preview test
// calls [renderSetPreviews]; it renders through the real TesseraBoard, so
// what you see is what an app gets.
//
//   TESSERA_PREVIEW_DIR=/tmp/out flutter test test/sets/<key>_preview_test.dart
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tessera_chess/tessera_chess.dart';

/// The output directory, or null when previews are not requested.
final String? previewDir = Platform.environment['TESSERA_PREVIEW_DIR'];

const _middlegame =
    'r1bq1rk1/pp2bppp/2n1pn2/3p4/2PP4/2N1PN2/PP1B1PPP/R2QKB1R w KQ - 0 9';

/// A neutral board to judge pieces apart from their own board.
const TesseraBoardTheme neutralBoard = TesseraBoardTheme.flat(
  id: 'preview-neutral',
  light: Color(0xFFB9B2A6),
  dark: Color(0xFF7C756B),
);

Future<void> _save(WidgetTester tester, GlobalKey key, String path) async {
  await tester.runAsync(() async {
    final boundary =
        key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: 2);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    File(path).writeAsBytesSync(bytes!.buffer.asUint8List());
    image.dispose();
  });
}

Widget _frame(GlobalKey key, Widget child) => Directionality(
  textDirection: TextDirection.ltr,
  child: Align(
    alignment: Alignment.topLeft,
    child: RepaintBoundary(
      key: key,
      child: ColoredBox(
        color: const Color(0xFF141210),
        child: Padding(padding: const EdgeInsets.all(16), child: child),
      ),
    ),
  ),
);

/// Renders `board.png`, `pieces.png`, `small.png` and `start.png` for
/// [pieces] on [board] into [dir].
Future<void> renderSetPreviews(
  WidgetTester tester, {
  required String dir,
  required TesseraPieceSet pieces,
  required TesseraBoardTheme board,
}) async {
  Directory(dir).createSync(recursive: true);
  tester.view.physicalSize = const Size(2400, 1800);
  tester.view.devicePixelRatio = 2;
  addTearDown(tester.view.reset);
  final key = GlobalKey();
  final theme = TesseraTheme(board: board, pieces: pieces);

  // 1. A full board in play: last move shown, corners rounded.
  await tester.pumpWidget(
    _frame(
      key,
      SizedBox.square(
        dimension: 520,
        child: TesseraBoard(
          fen: _middlegame,
          theme: theme,
          borderRadius: 8,
          lastMove: TesseraMove.tryUci('c1d2'),
        ),
      ),
    ),
  );
  await tester.pump();
  await _save(tester, key, '$dir/board.png');

  // 2. Every piece large, on the board's light and dark squares, through
  // the same atlas the board draws from.
  await tester.pumpWidget(
    _frame(
      key,
      CustomPaint(
        size: const Size(6 * 112, 4 * 112),
        painter: _PiecesPainter(pieces, board),
      ),
    ),
  );
  await tester.pump();
  await _save(tester, key, '$dir/pieces.png');

  // 3. Feed-card sizes: 22 device-pixel squares at the smallest.
  await tester.pumpWidget(
    _frame(
      key,
      Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final side in [176.0, 120.0, 88.0])
            Padding(
              padding: const EdgeInsets.only(right: 14),
              child: SizedBox.square(
                dimension: side,
                child: TesseraBoard(
                  fen: _middlegame,
                  theme: theme,
                  borderRadius: 4,
                  coordinates: false,
                  lastMove: TesseraMove.tryUci('c1d2'),
                ),
              ),
            ),
        ],
      ),
    ),
  );
  await tester.pump();
  await _save(tester, key, '$dir/small.png');

  // 4. The start position on its own board and on a neutral one.
  await tester.pumpWidget(
    _frame(
      key,
      Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final b in [board, neutralBoard])
            Padding(
              padding: const EdgeInsets.only(right: 16),
              child: SizedBox.square(
                dimension: 360,
                child: TesseraBoard(
                  fen: TesseraPosition.initialFen,
                  theme: TesseraTheme(board: b, pieces: pieces),
                  borderRadius: 6,
                ),
              ),
            ),
        ],
      ),
    ),
  );
  await tester.pump();
  await _save(tester, key, '$dir/start.png');
}

class _PiecesPainter extends CustomPainter {
  _PiecesPainter(this.pieces, this.board);

  final TesseraPieceSet pieces;
  final TesseraBoardTheme board;

  @override
  void paint(Canvas canvas, Size size) {
    const cell = 112.0;
    // Rows: white on light, white on dark, black on light, black on dark.
    final atlas = PieceAtlas.of(pieces, cell * 2);
    for (var row = 0; row < 4; row++) {
      final black = row >= 2;
      final lightSquare = row.isEven;
      for (var k = 0; k < 6; k++) {
        final r = Rect.fromLTWH(k * cell, row * cell, cell, cell);
        canvas.drawRect(
          r,
          Paint()..color = lightSquare ? board.light : board.dark,
        );
        final idx = k + (black ? 6 : 0);
        canvas.drawImageRect(
          atlas.image,
          Rect.fromLTWH(
            atlas.srcLeft(idx),
            atlas.srcTop(idx),
            atlas.cell,
            atlas.cell,
          ),
          r,
          Paint()..filterQuality = FilterQuality.medium,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_PiecesPainter old) => false;
}
