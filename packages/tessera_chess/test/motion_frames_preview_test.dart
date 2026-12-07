// Freezes the newer flights, captures and the rise promotion at fixed
// moments, to judge them by eye. Skipped unless TESSERA_PREVIEW_DIR is set.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tessera_chess/src/art/paper.dart';
import 'package:tessera_chess/tessera_chess.dart';

final String? _out = Platform.environment['TESSERA_PREVIEW_DIR'];

typedef _Case =
    ({
      String label,
      TesseraMotion motion,
      String before,
      String after,
      String? last,
    });

const _slide = ('8/8/8/8/8/8/8/R7', '8/8/8/8/8/8/8/4R3', 'a1e1');
const _take = ('8/8/8/8/8/R2n4/8/8', '8/8/8/8/8/3R4/8/8', 'a3d3');
const _promote = ('8/P7/8/8/8/8/8/8', 'Q7/8/8/8/8/8/8/8', 'a7a8q');

final List<_Case> _cases = [
  for (final (label, motion) in [
    ('sweep', const TesseraMotion(flight: TesseraFlight.sweep)),
    ('drag', const TesseraMotion(flight: TesseraFlight.drag)),
    (
      'swing',
      const TesseraMotion(
        flight: TesseraFlight.swing,
        landing: TesseraLanding.sway,
      ),
    ),
    ('spring', const TesseraMotion(flight: TesseraFlight.spring)),
  ])
    (
      label: label,
      motion: motion,
      before: _slide.$1,
      after: _slide.$2,
      last: _slide.$3,
    ),
  for (final (label, capture) in [
    ('topple', TesseraCapture.topple),
    ('flatten', TesseraCapture.flatten),
    ('pluck', TesseraCapture.pluck),
  ])
    (
      label: label,
      motion: TesseraMotion(capture: capture),
      before: _take.$1,
      after: _take.$2,
      last: _take.$3,
    ),
  // Edges: a sweep back along the first rank must bow onto the board, and
  // a piece taken on the h-file from below must topple inward.
  (
    label: 'sweep back',
    motion: const TesseraMotion(flight: TesseraFlight.sweep),
    before: '8/8/8/8/8/8/8/4R3',
    after: '8/8/8/8/8/8/8/R7',
    last: 'e1a1',
  ),
  (
    label: 'topple edge',
    motion: const TesseraMotion(capture: TesseraCapture.topple),
    before: '8/8/8/8/7n/8/8/7R',
    after: '8/8/8/8/7R/8/8/8',
    last: 'h1h4',
  ),
  (
    label: 'rise',
    motion: const TesseraMotion(promotion: TesseraPromotion.rise),
    before: _promote.$1,
    after: _promote.$2,
    last: _promote.$3,
  ),
];

void main() {
  testWidgets('newer motions frame by frame', skip: _out == null, (
    tester,
  ) async {
    Directory('$_out/frames').createSync(recursive: true);
    tester.view.physicalSize = const Size(2000, 840);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final key = GlobalKey();
    final after = ValueNotifier(false);
    addTearDown(after.dispose);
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
                        for (final c in _cases)
                          Padding(
                            padding: const EdgeInsets.all(10),
                            child: SizedBox.square(
                              dimension: 380,
                              child: TesseraBoard(
                                fen: done ? c.after : c.before,
                                lastMove:
                                    done ? TesseraMove.tryUci(c.last) : null,
                                theme: TesseraTheme(
                                  board: TesseraBoardTheme.kraft,
                                  pieces: TesseraPieceSet.custom(
                                    id: 'frames-${c.label}',
                                    painter: paintPaperPiece,
                                    motion: c.motion,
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
    for (final at in [70, 140, 210, 280, 360, 460, 620]) {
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
          '$_out/frames/at_${at}ms.png',
        ).writeAsBytesSync(bytes!.buffer.asUint8List());
      });
    }
  });
}
