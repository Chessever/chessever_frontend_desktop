import 'dart:io';

import 'package:chessever/web/holiday_strip.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('the sale strip offers Premium for yourself beside the gift', () {
    final html = File('web/index.html').readAsStringSync();
    final start = html.indexOf('<template id="holiday-sale">');
    final sale = html.substring(start, html.indexOf('</template>', start));
    final actions =
        RegExp(
          r'<a class="(site-season__cta[^"]*)" href="([^"]+)">(.*?)</a>',
        ).allMatches(sale).map((m) => (m[1], m[2], m[3])).toList();
    expect(actions, [
      ('site-season__cta', 'https://chessever.com/premium', 'Get Premium'),
      (
        'site-season__cta site-season__cta--gift',
        'https://chessever.com/gift',
        '<span>Give<span class="site-season__cta-what"> Premium</span></span>',
      ),
    ]);
    // Each tile is a flex box: its label is one flex item, or a hidden part's
    // leading space is dropped ("GivePremium").
    for (final (_, _, String? text) in actions) {
      final label = text!;
      expect(
        label.startsWith('<span')
            ? label.endsWith('</span>')
            : !label.contains('<'),
        isTrue,
        reason: label,
      );
    }
    // A plain /premium link: a query would send the reader to the old site.
    expect(sale, isNot(contains('/premium?')));
    expect(sale, contains('<b>${HolidayPhase.saleCode}</b>'));
  });

  test('the strip keeps its close button below Flutter dialogs and menus', () {
    // The strip is a platform view. Without its own stacking context the
    // close button's z-index lifts it over the layers Flutter draws on top
    // (the phone menu, the search palette), leaving two X buttons.
    final css = File('web/holiday/strip.css').readAsStringSync();
    final host = RegExp(r':host\s*\{([^}]*)\}').firstMatch(css)![1]!;
    expect(host, contains('isolation: isolate'));
  });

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
            buildStrip: (phase, _) => Text(phase.name),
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

  testWidgets('dismissal frees the space and survives a shell reload', (
    tester,
  ) async {
    var saved = false;
    var now = HolidayPhase.start;
    Widget app() => Directionality(
      textDirection: TextDirection.ltr,
      child: HolidayStripLayout(
        now: () => now,
        isDismissed: () => saved,
        saveDismissal: () => saved = true,
        buildStrip:
            (phase, dismiss) =>
                GestureDetector(onTap: dismiss, child: Text(phase.name)),
        child: const ColoredBox(color: Color(0xff000000)),
      ),
    );

    await tester.pumpWidget(app());
    final workspace = find.byType(ColoredBox);
    final original = tester.element(workspace);
    expect(tester.getTopLeft(workspace).dy, 36);

    await tester.tap(find.text('sale'));
    await tester.pump();
    expect(saved, isTrue);
    expect(find.text('sale'), findsNothing);
    expect(tester.getTopLeft(workspace).dy, 0);
    expect(tester.element(workspace), same(original));

    await tester.pumpWidget(const SizedBox());
    now = HolidayPhase.saleEnd;
    await tester.pumpWidget(app());
    expect(find.text('gift'), findsNothing);
    expect(tester.getTopLeft(workspace).dy, 0);
  });
}
