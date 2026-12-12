import 'dart:ui' as ui;

import 'package:chessever/utils/png_asset.dart';
import 'package:chessever/widgets/logo_pattern_fallback.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final dpr in [1.0, 1.25, 1.5, 2.0]) {
    testWidgets('event artwork matches centered logo tiles at ${dpr}x', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(360, 190) * dpr;
      tester.view.devicePixelRatio = dpr;
      addTearDown(tester.view.reset);
      final key = GlobalKey();
      await tester.pumpWidget(SizedBox(key: key));
      final extent = (32 * dpr).round();
      final asset = ResizeImage.resizeIfNeeded(
        extent,
        extent,
        const AssetImage(PngAsset.premium2Icon),
      );
      // Decode before the comparison so two empty backgrounds cannot pass.
      await tester.runAsync(
        () => precacheImage(
          asset,
          key.currentContext!,
          onError: (error, _) => throw error,
        ),
      );

      Future<ui.Image> render(
        Size size, {
        required bool batch,
        double dy = 0,
      }) async {
        await tester.pumpWidget(
          RepaintBoundary(
            key: key,
            child: Directionality(
              textDirection: TextDirection.ltr,
              child: Center(
                child: Transform.translate(
                  offset: Offset(0, dy),
                  child: SizedBox.fromSize(
                    size: size,
                    child: LogoPatternFallback(batchTiles: batch),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        final box =
            key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        return (await tester.runAsync(() => box.toImage(pixelRatio: dpr)))!;
      }

      List<Symbol> patternCalls() {
        // Count framework operations, independent of any GPU batching.
        final tiles =
            find
                .descendant(
                  of: find.byType(LogoPatternFallback),
                  matching: find.byType(DecoratedBox),
                )
                .last;
        final target = tester.renderObject<RenderDecoratedBox>(tiles);
        final canvas = TestRecordingCanvas();
        target.paint(TestRecordingPaintingContext(canvas), Offset.zero);
        return canvas.invocations
            .map((call) => call.invocation.memberName)
            .toList();
      }

      for (final (size, dy) in const [
        (Size(278, 121.8), 0.0),
        (Size(278, 121.8), 0.375),
        (Size(231, 117), 0.0),
        (Size(6, 4), 0.0),
      ]) {
        final reference = await render(size, dy: dy, batch: false);
        addTearDown(reference.dispose);
        final countRows = size.width == 278 && dy == 0 && dpr == 1;
        if (countRows) {
          expect(
            patternCalls().where((name) => name == #drawImageRect),
            hasLength(595),
          );
        }
        final actual = await render(size, dy: dy, batch: true);
        addTearDown(actual.dispose);
        if (countRows) {
          final calls = patternCalls();
          expect(calls.where((name) => name == #drawRect), hasLength(17));
          expect(calls, isNot(contains(#drawImageRect)));
        }
        await expectLater(
          actual,
          matchesReferenceImage(reference),
          reason: '$size translated by $dy at ${dpr}x',
        );
      }
    });
  }
}
