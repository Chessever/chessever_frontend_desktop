import 'package:chessever/desktop/widgets/desktop_linear_progress.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _host(Widget child) => MaterialApp(home: Scaffold(body: child));

RenderPaintDrivenLinearProgress _bar(WidgetTester tester) =>
    tester.renderObject<RenderPaintDrivenLinearProgress>(
      find.byWidgetPredicate(
        (w) => w.runtimeType.toString() == '_PaintDrivenLinearProgress',
        skipOffstage: false,
      ),
    );

const _frame = Duration(milliseconds: 16);

void main() {
  testWidgets('a painted bar keeps the next frame booked', (tester) async {
    await tester.pumpWidget(
      _host(const Center(child: DesktopLinearProgress(minHeight: 2))),
    );
    expect(find.byType(LinearProgressIndicator), findsNothing);
    for (var i = 0; i < 5; i++) {
      await tester.pump(_frame);
      expect(tester.binding.hasScheduledFrame, isTrue);
      expect(_bar(tester).isAnimating, isTrue);
    }
    expect(tester.getSize(find.byType(DesktopLinearProgress)).height, 2);
  });

  testWidgets('an offstage bar books nothing, and resumes on show', (
    tester,
  ) async {
    Widget build({required bool offstage}) => _host(
      Offstage(
        offstage: offstage,
        child: const Center(child: DesktopLinearProgress()),
      ),
    );

    await tester.pumpWidget(build(offstage: true));
    await tester.pump(_frame);
    await tester.pump(_frame);
    expect(_bar(tester).isAnimating, isFalse);
    expect(tester.binding.hasScheduledFrame, isFalse);

    await tester.pumpWidget(build(offstage: false));
    await tester.pump(_frame);
    expect(_bar(tester).isAnimating, isTrue);
    expect(tester.binding.hasScheduledFrame, isTrue);
  });

  testWidgets('a bar in a hidden IndexedStack slot schedules no frames', (
    tester,
  ) async {
    Widget build(int index) => _host(
      IndexedStack(
        index: index,
        children: const [
          SizedBox.expand(),
          Center(child: DesktopLinearProgress()),
        ],
      ),
    );

    await tester.pumpWidget(build(1));
    await tester.pump(_frame);
    expect(_bar(tester).isAnimating, isTrue);

    await tester.pumpWidget(build(0));
    await tester.pump(_frame);
    await tester.pump(_frame);
    expect(_bar(tester).isAnimating, isFalse);
    expect(tester.binding.hasScheduledFrame, isFalse);

    await tester.pumpWidget(build(1));
    await tester.pump(_frame);
    expect(_bar(tester).isAnimating, isTrue);
  });

  testWidgets('a determinate bar is a LinearProgressIndicator', (tester) async {
    await tester.pumpWidget(
      _host(const Center(child: DesktopLinearProgress(value: 0.4))),
    );
    final bar = tester.widget<LinearProgressIndicator>(
      find.byType(LinearProgressIndicator),
    );
    expect(bar.value, 0.4);
    await tester.pump();
    expect(tester.binding.hasScheduledFrame, isFalse);
  });
}
