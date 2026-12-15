import 'dart:io';

import 'package:chessever/desktop/services/billing/desktop_pricing.dart';
import 'package:chessever/desktop/site_pages/content/premium.dart';
import 'package:chessever/desktop/site_pages/site_page_view.dart';
import 'package:chessever/desktop/site_pages/widgets/site_premium_plans.dart';
import 'package:chessever/desktop/site_pages/widgets/site_premium_prices.dart';
import 'package:chessever/desktop/shell/compact_web_layout.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'support/phone_screenshots.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadPhoneFonts);
  Future<List<Uri>> show(
    WidgetTester tester,
    Size size, {
    DateTime Function()? time,
    int tier = 1,
    bool fail = false,
    double textSize = 1,
  }) async {
    final opened = <Uri>[];
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    addTearDown(tester.view.reset);
    addTearDown(() => tester.pump(const Duration(seconds: 1)));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sitePremiumClockProvider.overrideWithValue(
            time ?? () => DateTime.utc(2026, 12, 15),
          ),
          sitePremiumPricesProvider.overrideWith((_) async {
            if (fail) throw const FormatException();
            return SitePremiumPrices(DesktopPricing.prices[tier]!);
          }),
        ],
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          home: Scaffold(
            backgroundColor: kBackgroundColor,
            body: MediaQuery(
              data: MediaQueryData(
                size: size,
                textScaler: TextScaler.linear(textSize),
              ),
              child: CompactWebLayout(
                enabled: size.width < 700,
                child: RepaintBoundary(
                  key: phoneShotKey,
                  child: SitePageView(
                    document: kPremiumPage,
                    onOpenLink: (context, uri) async {
                      opened.add(uri);
                    },
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.takeException(), isNull);
    expect(find.byType(SitePremiumPlans), findsOneWidget);
    expect(find.text('On this page'), findsNothing);
    expect(find.text('Compare plans and subscribe'), findsNothing);
    return opened;
  }

  Future<void> shot(WidgetTester tester, String label) async {
    final dir = Platform.environment['PREMIUM_SHOTS_DIR'];
    if (dir != null) await capturePhoneShot(tester, dir, label);
  }

  Future<void> tap(WidgetTester tester, String label) async {
    final action = find.text(label).first;
    if (action.hitTestable().evaluate().isEmpty) {
      await tester.ensureVisible(action);
    }
    await tester.pumpAndSettle();
    await tester.tap(action);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  }

  for (final size in [
    const Size(1440, 940),
    const Size(1036, 850),
    const Size(390, 760),
    const Size(320, 568),
    const Size(740, 360),
  ]) {
    testWidgets('Premium comparison fits the workspace at $size', (t) async {
      final links = await show(t, size);
      expect(find.text(r'$6.08'), findsOneWidget);
      expect(
        find.image(
          const AssetImage('assets/site_pages/premium-winter-poster.png'),
        ),
        findsOneWidget,
      );
      expect(find.text('HOLIDAYS27'), findsOneWidget);
      final width = size.width.toInt();
      await shot(t, '$width-annual');
      await tap(t, 'Monthly');
      expect(find.text(r'$8.02'), findsOneWidget);
      await shot(t, '$width-monthly');
      await tap(t, 'Lifetime');
      expect(find.text(r'$499.99'), findsOneWidget);
      expect(find.textContaining('your first year'), findsNothing);
      await shot(t, '$width-lifetime');
      expect(links, isEmpty);
      await tap(t, 'Check Lifetime availability');
      expect(links.single.queryParameters['interval'], 'lifetime');
      expect(links.single.queryParameters['view'], 'plans');
    });
  }
  for (final width in [320.0, 1200.0]) {
    testWidgets(
      'Scrolling the Premium sections and returning to plans at $width',
      (t) async {
        final links = await show(t, Size(width, 760));
        final scroll = find.byType(Scrollable).first;
        await t.scrollUntilVisible(
          find.text('Get Premium'),
          510,
          scrollable: scroll,
          maxScrolls: 30,
        );
        await t.pumpAndSettle();
        expect(t.takeException(), isNull);
        await tap(t, 'Get Premium');
        expect(
          find
              .textContaining(RegExp(r'Your chess\.\s+Without the ads\.'))
              .hitTestable(),
          findsOneWidget,
        );
        expect(links, isEmpty);
      },
    );
  }

  testWidgets(
    'Regional amount, selected interval and gift use their own destinations',
    (t) async {
      final links = await show(t, const Size(1200, 870), tier: 3);
      expect(find.text(r'$1.95'), findsOneWidget);
      await tap(t, 'Give Premium');
      await tap(t, 'Monthly');
      await tap(t, 'Upgrade to Premium');
      expect(links.first.path, '/gift');
      expect(links.last.path, '/premium');
      expect(links.last.queryParameters['interval'], 'month');
    },
  );
  testWidgets('A long-lived page removes the offer when the sale ends', (
    t,
  ) async {
    var now = DateTime.utc(2027, 1, 1, 5, 58, 59);
    await show(t, const Size(1090, 900), time: () => now);
    expect(find.text('HOLIDAYS27'), findsOneWidget);
    now = now.add(const Duration(seconds: 2));
    await t.pump(const Duration(seconds: 2));
    expect(find.text('HOLIDAYS27'), findsNothing);
    expect(find.text(r'$8.33'), findsOneWidget);
    await tap(t, 'Monthly');
    expect(find.text(r'$10.99'), findsOneWidget);
  });
  testWidgets(
    'Failed price lookup never quotes a guessed tier on narrow screens',
    (t) async {
      await show(
        t,
        const Size(320, 650),
        time: () => DateTime.utc(2027, 1, 10),
        fail: true,
        textSize: 1.4,
      );
      expect(find.text('HOLIDAYS27'), findsNothing);
      expect(find.textContaining('Price unavailable'), findsOneWidget);
      expect(find.text(r'$8.33'), findsNothing);
      expect(
        find.image(
          const AssetImage('assets/site_pages/premium-winter-poster.png'),
        ),
        findsNothing,
      );
    },
  );
}
