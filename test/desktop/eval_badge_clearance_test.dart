import 'package:chessever/desktop/widgets/desktop_eval_bar.dart';
import 'package:chessever/desktop/widgets/desktop_eval_midpoint.dart';
import 'package:chessever/screens/chessboard/widgets/evaluation_bar_widget.dart';
import 'package:chessever/screens/chessboard/widgets/player_first_row_detail_widget.dart';
import 'package:chessever/repository/lichess/cloud_eval/cloud_eval.dart';
import 'package:chessever/screens/chessboard/provider/current_eval_provider.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:chessever/utils/responsive_helper.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

void main() {
  for (final mini in [false, true]) {
    for (final flipped in [false, true]) {
      for (final score in [0.0, -0.19, 0.19, -0.32, 0.32, -3.0, 3.0]) {
        testWidgets('badge clearance mini=$mini flip=$flipped eval=$score', (
          tester,
        ) async {
          const fen =
              'rnbqkbnr/pppppppp/8/8/4P3/8/PPPP1PPP/RNBQKBNR b KQkq - 0 1';
          await tester.pumpWidget(
            ProviderScope(
              overrides: [
                gameCardEvalCacheOnlyProvider.overrideWith(
                  (ref, fen) async => CloudEval(
                    fen: fen,
                    knodes: 0,
                    depth: 12,
                    pvs: [Pv(moves: 'e7e5', cp: (score * 100).round())],
                    requestedMultiPv: 1,
                  ),
                ),
              ],
              child: MaterialApp(
                home: Builder(
                  builder: (context) {
                    ResponsiveHelper.init(context);
                    return Center(
                      child:
                          mini
                              ? EvaluationBarWidgetForGames(
                                width: 24,
                                height: 401,
                                fen: fen,
                                playerView: PlayerView.gridView,
                                isFlipped: flipped,
                                allowStockfishFallback: false,
                                railDecorationBuilder:
                                    DesktopEvalMidpoint.behindLabel,
                              )
                              : DesktopEvalBar(
                                width: 24,
                                height: 401,
                                isFlipped: flipped,
                                evaluation: score,
                                mate: null,
                                isEvaluating: true,
                              ),
                    );
                  },
                ),
              ),
            ),
          );
          await tester.pump();
          final reference = find.byType(DesktopEvalMidpoint);
          final label = find.byWidgetPredicate(
            (w) => w is Container && w.color == kPrimaryColor,
          );
          final text = tester.widget<Text>(
            find.descendant(of: label, matching: find.byType(Text)),
          );
          final fill = tester.widget<Container>(label).color!;
          final ink = text.style!.color!;
          final ratio =
              (fill.computeLuminance() + .05) / (ink.computeLuminance() + .05);
          expect(
            ratio >= 1 ? ratio : 1 / ratio,
            greaterThanOrEqualTo(4.5),
            reason:
                'Small evaluation labels must stay legible on the cyan badge',
          );
          final origin = tester.getTopLeft(reference);
          final labelBounds = tester.getRect(label).shift(-origin);
          final paint = tester.widget<CustomPaint>(
            find.descendant(
              of: reference,
              matching: find.byWidgetPredicate(
                (w) =>
                    w is CustomPaint &&
                    w.foregroundPainter is DesktopEvalMidpointPainter,
              ),
            ),
          );
          final painter =
              paint.foregroundPainter! as DesktopEvalMidpointPainter;
          expect(painter.labelBounds, rectMoreOrLessEquals(labelBounds));
          const railSize = Size(24, 401);
          expect(tester.getSize(reference), railSize);
          final hole =
              DesktopEvalLabelClearance(painter.labelBounds).holeIn(railSize)!;
          expect(hole.contains(labelBounds.center), isTrue);
          expect(hole.contains(Offset(12, labelBounds.top - 1)), isTrue);
          expect(hole.contains(Offset(12, labelBounds.bottom + 1)), isTrue);
          expect(hole.contains(Offset(12, labelBounds.top - 3)), isFalse);
          expect(hole.contains(Offset(12, labelBounds.bottom + 3)), isFalse);
          final marker = DesktopEvalMidpointPainter.referenceRect(
            railSize,
            painter.axis,
          );
          expect(marker.size, const Size(24, 3));
          expect(marker.center, const Offset(12, 200.5));
          final cutsLine = hole.overlaps(marker.inflate(1));
          expect(
            reference,
            cutsLine
                ? (paints
                  ..clipRect(rect: Offset.zero & railSize)
                  ..clipRect(rect: hole)
                  ..rect(rect: marker, color: DesktopEvalMidpointPainter.color))
                : (paints
                  ..clipRect(rect: Offset.zero & railSize)
                  ..rect(
                    rect: marker,
                    color: DesktopEvalMidpointPainter.color,
                  )),
          );
          // The reference's outer Positioned precedes the opaque label.
          final stack = tester.widget<Stack>(
            find.ancestor(of: label, matching: find.byType(Stack)).first,
          );
          final labelIndex = stack.children.indexWhere(
            (w) =>
                w is Positioned &&
                w.child is Container &&
                (w.child as Container).color == kPrimaryColor,
          );
          final markerIndex = stack.children.indexWhere(
            (w) => w is Positioned && w.child is DesktopEvalMidpoint,
          );
          expect(markerIndex, greaterThanOrEqualTo(0));
          expect(markerIndex, lessThan(labelIndex));
        });
      }
    }
  }
}
