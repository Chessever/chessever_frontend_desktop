// Freezes every capture style mid-motion, to judge the motion engine by
// eye. Skipped unless TESSERA_PREVIEW_DIR is set.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tessera_chess/src/art/paper.dart';
import 'package:tessera_chess/tessera_chess.dart';

final String? _out = Platform.environment['TESSERA_PREVIEW_DIR'];

void main() {
  testWidgets('capture styles mid-motion', skip: _out == null, (tester) async {
    Directory('$_out/motion').createSync(recursive: true);
    tester.view.physicalSize = const Size(2400, 1600);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final key = GlobalKey();
    final styles = [
      TesseraCapture.fold,
      TesseraCapture.shatter,
      TesseraCapture.split,
      TesseraCapture.sink,
      TesseraCapture.slide,
      TesseraCapture.unstitch,
      TesseraCapture.shrink,
    ];
    final after = ValueNotifier(false);
    addTearDown(after.dispose);
    // Close-up: a 3x3 corner of the board, so the effect is large.
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Align(
          alignment: Alignment.topLeft,
          child: RepaintBoundary(
            key: key,
            child: ColoredBox(
              color: const Color(0xFF141210),
              child: ValueListenableBuilder<bool>(
                valueListenable: after,
                builder:
                    (context, done, _) => Wrap(
                      children: [
                        for (final style in styles)
                          Padding(
                            padding: const EdgeInsets.all(10),
                            child: SizedBox.square(
                              dimension: 360,
                              child: TesseraBoard(
                                fen:
                                    done
                                        ? '8/8/8/8/8/2R5/8/8'
                                        : '8/8/8/8/8/2n5/8/2R5',
                                theme: TesseraTheme(
                                  board: TesseraBoardTheme.kraft,
                                  pieces: TesseraPieceSet.custom(
                                    id: 'preview-${style.name}',
                                    painter: paintPaperPiece,
                                    motion: TesseraMotion(capture: style),
                                  ),
                                ),
                                coordinates: false,
                              ),
                            ),
                          ),
                      ],
                    ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    after.value = true;
    await tester.pump();
    var elapsed = 0;
    for (final at in [200, 290, 380, 470]) {
      while (elapsed < at) {
        await tester.pump(const Duration(milliseconds: 10));
        elapsed += 10;
      }
      await tester.runAsync(() async {
        final boundary =
            key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final image = await boundary.toImage(pixelRatio: 1);
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        File(
          '$_out/motion/capture_${at}ms.png',
        ).writeAsBytesSync(bytes!.buffer.asUint8List());
      });
    }
  });
}
