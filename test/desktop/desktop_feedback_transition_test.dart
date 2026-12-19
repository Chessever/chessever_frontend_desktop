import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:chessever/desktop/widgets/desktop_feedback_transition.dart';
import 'package:chessever/desktop/widgets/spring_tokens.dart';

void main() {
  testWidgets(
    'status changes animate once without moving the target or remounting its child',
    (tester) async {
      final key = GlobalKey();
      Future<void> show(int value, {bool reduce = false}) => tester.pumpWidget(
        MediaQuery(
          data: MediaQueryData(disableAnimations: reduce),
          child: Center(
            child: DesktopFeedbackTransition(
              change: value,
              child: SizedBox(key: key, width: 80, height: 40),
            ),
          ),
        ),
      );
      final status = find.byType(DesktopFeedbackTransition);
      double opacity() => tester.widget<Opacity>(find.byType(Opacity)).opacity;
      await show(0);
      final bounds = tester.getRect(status);
      final element = key.currentContext;
      expect(opacity(), 1);
      await show(1);
      await tester.pump(const Duration(milliseconds: 32));
      expect(opacity(), inExclusiveRange(.5, 1));
      expect(tester.getRect(status), bounds);
      final partial = opacity();
      await show(1);
      expect(opacity(), partial);
      await show(2);
      expect(opacity(), .5);
      await tester.pump(DesktopMotion.feedbackDuration);
      expect(opacity(), 1);
      expect(key.currentContext, same(element));
      await show(3);
      await show(3, reduce: true);
      expect(opacity(), 1);
      await show(4, reduce: true);
      expect(opacity(), 1);
      expect(tester.getRect(status), bounds);
      expect(key.currentContext, same(element));
      await tester.pumpAndSettle();
      expect(tester.binding.hasScheduledFrame, isFalse);
    },
  );

  testWidgets('first appearance is optional and respects reduced motion', (
    tester,
  ) async {
    for (final reduce in [false, true]) {
      await tester.pumpWidget(
        MediaQuery(
          key: ValueKey(reduce),
          data: MediaQueryData(disableAnimations: reduce),
          child: const DesktopFeedbackTransition(
            onMount: true,
            child: SizedBox.shrink(),
          ),
        ),
      );
      expect(
        tester.widget<Opacity>(find.byType(Opacity)).opacity,
        reduce ? 1 : .5,
      );
      await tester.pumpAndSettle();
      expect(tester.widget<Opacity>(find.byType(Opacity)).opacity, 1);
    }
  });
}
