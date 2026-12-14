import 'package:chessever/web/holiday_strip.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('holiday and discount boundaries match the website', () {
    expect(
      HolidayPhase.at(DateTime.utc(2026, 11, 30, 23, 59)),
      HolidayPhase.before,
    );
    expect(HolidayPhase.at(DateTime.utc(2026, 12)), HolidayPhase.sale);
    expect(
      HolidayPhase.at(DateTime.parse('2026-12-31T23:58:59-06:00')),
      HolidayPhase.sale,
    );
    expect(
      HolidayPhase.at(DateTime.parse('2026-12-31T23:59:00-06:00')),
      HolidayPhase.gift,
    );
    expect(
      HolidayPhase.at(DateTime.parse('2027-01-07T23:59:00-06:00')),
      HolidayPhase.ended,
    );
  });

  for (final width in [320.0, 1440.0]) {
    testWidgets('strip changes without resetting the workspace at $width', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(width, 600);
      addTearDown(tester.view.reset);
      var time = HolidayPhase.start.subtract(const Duration(seconds: 1));
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: HolidayStripLayout(
            now: () => time,
            buildStrip: (phase) => Text(phase.name),
            child: const ColoredBox(color: Color(0xff000000)),
          ),
        ),
      );
      final shell = find.byType(ColoredBox);
      final original = tester.element(shell);
      expect(tester.getSize(shell), Size(width, 600));
      for (final next in [
        HolidayPhase.start,
        HolidayPhase.saleEnd,
        HolidayPhase.end,
      ]) {
        final elapsed = next.difference(time);
        time = next;
        await tester.pump(elapsed);
        expect(tester.element(shell), same(original));
        final ended = next == HolidayPhase.end;
        expect(tester.getTopLeft(shell).dy, ended ? 0 : 36);
        expect(tester.getSize(shell), Size(width, ended ? 600 : 564));
        if (!ended) {
          expect(
            find.text(next == HolidayPhase.start ? 'sale' : 'gift'),
            findsOneWidget,
          );
        }
      }
    });
  }
}
