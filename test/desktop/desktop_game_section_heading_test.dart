import 'package:chessever/desktop/widgets/desktop_game_section_heading.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('A date and count form one compact, non-interactive heading', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1680, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      const Directionality(
        textDirection: TextDirection.ltr,
        child: Column(
          children: [
            DesktopGameSectionHeading(label: 'Yesterday', gameCount: 283),
          ],
        ),
      ),
    );

    final title = tester.getRect(find.text('Yesterday'));
    final count = tester.getRect(find.text('283 games'));
    expect(count.center.dy, closeTo(title.center.dy, 0.5));
    expect(count.left - title.right, inInclusiveRange(8, 12));
    final node = tester.getSemantics(find.text('Yesterday'));
    expect(
      node,
      isSemantics(isHeader: true, isButton: false, hasTapAction: false),
    );
    expect(node.label, contains('283 games'));
    expect(node.rect.width, closeTo(count.right - title.left, 1));
  });

  testWidgets('Long dates and counts wrap without truncation in narrow panes', (
    tester,
  ) async {
    const date = 'Wednesday, September 30, 2026';
    await tester.pumpWidget(
      const Directionality(
        textDirection: TextDirection.ltr,
        child: MediaQuery(
          data: MediaQueryData(textScaler: TextScaler.linear(1.5)),
          child: Center(
            child: SizedBox(
              width: 240,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  DesktopGameSectionHeading(label: date, gameCount: 1),
                  DesktopGameSectionHeading(label: 'Live', gameCount: null),
                ],
              ),
            ),
          ),
        ),
      ),
    );

    final label = tester.getRect(find.text(date));
    final count = tester.getRect(find.text('1 game'));
    expect(label.height, greaterThan(2 * count.height));
    expect(count.left, label.left);
    expect(count.top, greaterThanOrEqualTo(label.bottom));
    expect(
      tester.getTopLeft(find.text('Live')).dy,
      greaterThanOrEqualTo(count.bottom),
    );
    expect(find.byType(Text), findsNWidgets(3));
    expect(tester.takeException(), isNull);
  });

  testWidgets('Event details fit below a long title in a narrow pane', (
    tester,
  ) async {
    const title = 'European Individual Chess Championship';
    const details = ['8 games', '3 live', 'Yesterday', 'Classical', 'Avg 2642'];
    await tester.pumpWidget(
      const Directionality(
        textDirection: TextDirection.ltr,
        child: Center(
          child: SizedBox(
            width: 315,
            child: DesktopGameSectionHeading(
              label: title,
              gameCount: 8,
              liveCount: 3,
              details: ['Yesterday', 'Classical', 'Avg 2642'],
            ),
          ),
        ),
      ),
    );
    final bounds = tester.getRect(find.byType(DesktopGameSectionHeading));
    final name = tester.getRect(find.text(title));
    for (final detail in details) {
      final rect = tester.getRect(find.text(detail));
      expect(rect.left, greaterThanOrEqualTo(bounds.left));
      expect(rect.right, lessThanOrEqualTo(bounds.right));
      expect(rect.top, greaterThanOrEqualTo(name.bottom));
      expect(rect.bottom, lessThanOrEqualTo(bounds.bottom));
    }
    expect(tester.takeException(), isNull);
  });
}
