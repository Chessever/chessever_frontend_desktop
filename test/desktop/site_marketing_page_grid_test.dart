import 'dart:io';

import 'package:chessever/desktop/services/billing/desktop_pricing.dart';
import 'package:chessever/desktop/shell/compact_web_layout.dart';
import 'package:chessever/desktop/site_pages/site_page_model.dart';
import 'package:chessever/desktop/site_pages/site_page_registry.dart';
import 'package:chessever/desktop/site_pages/site_page_view.dart';
import 'package:chessever/desktop/site_pages/widgets/site_marketing_layout.dart'
    show kSiteSectionBodyKey;
import 'package:chessever/desktop/site_pages/widgets/site_premium_plans.dart';
import 'package:chessever/desktop/site_pages/widgets/site_premium_prices.dart';
import 'package:chessever/desktop/widgets/page_scaffold.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'support/phone_screenshots.dart';

/// The web build's app font (`desktop_app.dart`).
const _appFont = 'packages/forui/Inter';

Future<void> _mount(WidgetTester tester, SitePage page, Size size) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);
  addTearDown(() => tester.pump(const Duration(seconds: 1)));
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        lifetimeSeatsProvider.overrideWith((_) async => 91),
        sitePremiumClockProvider.overrideWithValue(
          () => DateTime.utc(2026, 11, 10),
        ),
        sitePremiumPricesProvider.overrideWith(
          (_) async => SitePremiumPrices(DesktopPricing.prices[1]!),
        ),
      ],
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: ThemeData.dark().copyWith(
          textTheme: ThemeData.dark().textTheme.apply(fontFamily: _appFont),
        ),
        home: Scaffold(
          backgroundColor: kBackgroundColor,
          body: CompactWebLayout(
            enabled: size.width < 600,
            child: RepaintBoundary(
              key: phoneShotKey,
              child: SitePageView(
                document: sitePageDocument(page),
                onOpenLink: (_, _) async {},
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
  await tester.pumpAndSettle();
}

/// The chessever.com landing pages (Premium, Gift, Download, Apps, Desktop,
/// Mobile and the two comparison pages) sit on the app's page grid: the
/// app background, the app font, and every section's content on the same
/// two edges as every other page (24 px gutter, 16 px on phones, 1320 px
/// at most). `WAVE2_SHOTS_DIR=<dir>` writes each page at 1280, 768 and
/// 375 px; `WAVE2_BEFORE=1` skips the contract to capture the old look.
void main() {
  final shots = Platform.environment['WAVE2_SHOTS_DIR'];
  final before = Platform.environment['WAVE2_BEFORE'] == '1';

  setUpAll(loadPhoneFonts);

  const pages = [
    SitePage.premium,
    SitePage.gift,
    SitePage.download,
    SitePage.apps,
    SitePage.desktop,
    SitePage.mobile,
    SitePage.chessbaseAlternative,
    SitePage.followchessAlternative,
  ];

  for (final page in pages) {
    for (final width in const [1280.0, 1024.0, 768.0, 375.0]) {
      testWidgets('${page.name} sits on the page grid at ${width.toInt()}px', (
        tester,
      ) async {
        await _mount(tester, page, Size(width, 2400));
        expect(tester.takeException(), isNull);
        if (shots != null && width != 1024) {
          await capturePhoneShot(
            tester,
            shots,
            '${page.name}-${width.toInt()}',
          );
        }
        if (before) return;

        // One background, the app's.
        for (final color in [kBlackColor, kPopUpColor]) {
          expect(
            find.byWidgetPredicate(
              (w) =>
                  (w is ColoredBox && w.color == color) ||
                  (w is Container &&
                      (w.color == color ||
                          (w.decoration is BoxDecoration &&
                              (w.decoration as BoxDecoration).color ==
                                  color))) ||
                  (w is DecoratedBox &&
                      w.decoration is BoxDecoration &&
                      (w.decoration as BoxDecoration).color == color),
            ),
            findsNothing,
            reason: '$color',
          );
        }
        // The app font: no page text forces the website's Geist.
        expect(
          find.byWidgetPredicate(
            (w) =>
                (w is Text && w.style?.fontFamily == 'Geist') ||
                (w is DefaultTextStyle && w.style.fontFamily == 'Geist'),
          ),
          findsNothing,
        );

        // Every section's content starts and ends on the grid's edges.
        final inset = PageGrid.inset(width);
        final sections = find.byKey(kSiteSectionBodyKey);
        expect(sections, findsWidgets);
        for (final element in sections.evaluate()) {
          final box = element.renderObject! as RenderBox;
          final rect = box.localToGlobal(Offset.zero) & box.size;
          expect(rect.left, closeTo(inset, 0.5), reason: page.name);
          expect(rect.right, closeTo(width - inset, 0.5), reason: page.name);
        }
      });
    }
  }
}
