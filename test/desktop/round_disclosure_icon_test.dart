import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:chessever/desktop/widgets/round_header_card.dart';

void main() {
  testWidgets(
    'round disclosure reverses in place and stops for reduced motion',
    (tester) async {
      Future<void> show(bool expanded, {bool reduce = false}) =>
          tester.pumpWidget(
            Directionality(
              textDirection: TextDirection.ltr,
              child: MediaQuery(
                data: MediaQueryData(disableAnimations: reduce),
                child: Center(
                  child: RoundDisclosureIcon(expanded: expanded, size: 20),
                ),
              ),
            ),
          );
      double cosine() => tester
          .widget<Transform>(find.byType(Transform).first)
          .transform
          .entry(0, 0);
      await show(false);
      final box = tester.getRect(find.byType(RoundDisclosureIcon));
      expect(cosine(), 1);
      await show(true);
      await tester.pump(const Duration(milliseconds: 60));
      final value = cosine();
      expect(value, inExclusiveRange(-1, 1));
      await show(false);
      expect(cosine(), closeTo(value, .001));
      await tester.pumpAndSettle();
      expect(cosine(), 1);
      await show(true, reduce: true);
      expect(cosine(), -1);
      expect(tester.getRect(find.byType(RoundDisclosureIcon)), box);
    },
  );
}
