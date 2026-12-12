import 'package:chessever/desktop/widgets/desktop_eval_bar.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('the eval badge moves without rebuilding its unchanged score', (
    tester,
  ) async {
    Widget bar(double? score, {int? mate, String? position}) => Directionality(
      textDirection: TextDirection.ltr,
      child: Center(
        child: DesktopEvalBar(
          width: 24,
          height: 300,
          isFlipped: false,
          evaluation: score,
          mate: mate,
          positionKey: position,
          isEvaluating: true,
        ),
      ),
    );

    await tester.pumpWidget(bar(0));
    await tester.pumpWidget(bar(4));
    await tester.pump();
    final score = find.text('+4.0');
    final start = tester.getCenter(score).dy;
    var builds = 0;
    final previous = debugOnRebuildDirtyWidget;
    debugOnRebuildDirtyWidget = (element, builtOnce) {
      previous?.call(element, builtOnce);
      if (element.widget case Text(data: '+4.0')) builds++;
    };
    try {
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
    } finally {
      debugOnRebuildDirtyWidget = previous;
    }
    expect(tester.getCenter(score).dy, lessThan(start));
    expect(builds, 0);

    // Retarget the spring before it settles. The new score appears immediately.
    await tester.pumpWidget(bar(-2));
    expect(find.text('-2.0'), findsOneWidget);
    expect(score, findsNothing);

    await tester.pumpWidget(bar(null, position: 'next'));
    expect(find.text('…'), findsOneWidget);
    expect(find.text('-2.0'), findsNothing);
    await tester.pumpWidget(bar(10, mate: 3, position: 'next'));
    expect(find.text('#3'), findsOneWidget);
    expect(find.text('…'), findsNothing);
  });
}
