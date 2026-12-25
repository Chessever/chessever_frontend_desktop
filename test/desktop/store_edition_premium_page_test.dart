import 'package:chessever/desktop/panes/settings_pane.dart';
import 'package:chessever/desktop/services/desktop_attachment_location.dart';
import 'package:chessever/desktop/services/desktop_web_link_launcher.dart';
import 'package:chessever/desktop/services/desktop_web_location.dart';
import 'package:chessever/desktop/services/mac_app_store.dart';
import 'package:chessever/desktop/site_pages/site_page_model.dart';
import 'package:chessever/desktop/site_pages/site_page_registry.dart';
import 'package:chessever/desktop/site_pages/site_page_view.dart';
import 'package:chessever/desktop/site_pages/store_edition_pages.dart';
import 'package:chessever/desktop/site_pages/widgets/site_gift_page.dart';
import 'package:chessever/desktop/site_pages/widgets/site_premium_prices.dart';
import 'package:chessever/desktop/services/billing/desktop_pricing.dart';
import 'package:chessever/desktop/widgets/board_3d/desktop_board_3d.dart';
import 'package:chessever/desktop/widgets/paywall/mac_app_store_plans.dart';
import 'package:chessever/desktop/widgets/paywall/premium_showcase.dart';
import 'package:chessever/desktop/widgets/paywall/web_premium_paywall.dart';
import 'package:chessever/revenue_cat_service/subscribe_state.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'support/phone_screenshots.dart';

/// The Mac App Store edition must never show the website's prices or lead to
/// its checkout (App Review 3.1.1).
void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues(const {});
    await Supabase.initialize(
      url: 'http://localhost',
      anonKey: 'test',
      authOptions: const FlutterAuthClientOptions(
        autoRefreshToken: false,
        localStorage: EmptyLocalStorage(),
      ),
    );
    await loadPhoneFonts();
    await loadPremiumSerif();
  });
  setUp(() => debugIsMacAppStoreOverride = true);
  tearDown(() => debugIsMacAppStoreOverride = null);

  for (final size in const [Size(1240, 900), Size(760, 900)]) {
    testWidgets('Premium sells only Apple’s plans at ${size.width}', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = size;
      addTearDown(tester.view.reset);
      var websiteReads = 0;
      final opened = <Uri>[];
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            subscriptionProvider.overrideWith(
              (_) => SubscriptionNotifier.stub(SubscriptionState()),
            ),
            // During the holiday sale, when the website page is loudest.
            sitePremiumClockProvider.overrideWithValue(
              () => DateTime.utc(2026, 12, 22),
            ),
            sitePremiumPricesProvider.overrideWith((_) async {
              websiteReads++;
              return SitePremiumPrices(DesktopPricing.prices[1]!);
            }),
            lifetimeSeatsProvider.overrideWith((_) async {
              websiteReads++;
              return 91;
            }),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: SitePageView(
                document: sitePageDocument(SitePage.premium),
                onOpenLink: (_, uri) async => opened.add(uri),
              ),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.byType(MacAppStorePlans), findsOneWidget);
      expect(find.byType(WebPremiumCheckoutButton), findsNothing);
      expect(websiteReads, 0);
      final shown = <String>{};
      final scroll = tester.state<ScrollableState>(
        find.byType(Scrollable).first,
      );
      while (true) {
        for (final text in tester.widgetList<RichText>(find.byType(RichText))) {
          shown.add(text.text.toPlainText());
        }
        final position = scroll.position;
        if (position.pixels >= position.maxScrollExtent) break;
        position.jumpTo(
          (position.pixels + 500).clamp(0, position.maxScrollExtent),
        );
        await tester.pump(const Duration(milliseconds: 50));
      }
      final page = shown.join('\n');
      expect(page, contains('Questions about Premium'));
      for (final banned in [
        r'$',
        'gift',
        'Lifetime',
        'checkout',
        '27%',
        'Android',
        'an ad',
        'No ads',
        'Ad-free',
      ]) {
        expect(
          page.toLowerCase(),
          isNot(contains(banned.toLowerCase())),
          reason: banned,
        );
      }
      expect(opened, isEmpty);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
    });
  }

  testWidgets('the Gift page sells nothing and names no other place to buy', (
    tester,
  ) async {
    await tester.pumpWidget(
      const ProviderScope(
        child: MaterialApp(
          home: Scaffold(body: SingleChildScrollView(child: SiteGiftPage())),
        ),
      ),
    );
    expect(find.textContaining('can’t be bought'), findsOneWidget);
    expect(find.textContaining('web app'), findsNothing);
    expect(find.textContaining(r'$'), findsNothing);
  });

  testWidgets('Settings keeps Premium in the app and lists no gift', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(900, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        child: WidgetsApp(
          color: const Color(0xFF141416),
          builder:
              (_, _) =>
                  const SingleChildScrollView(child: SettingsImportantLinks()),
        ),
      ),
    );
    expect(find.text('Gift Premium'), findsNothing);
    final container = ProviderScope.containerOf(
      tester.element(find.byType(SettingsImportantLinks)),
    );
    await tester.tap(find.text('Premium'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    expect(container.read(desktopWebLocationProvider), '/premium');
  });

  test('Premium and Account links stay in the app', () {
    String? at(String link) =>
        desktopAttachmentLocation(Uri.parse(link))?.location.path;
    const promo = 'https://chessever.com/premium?promo_code=ROOK&action=buy';
    const account = 'https://chessever.com/account';
    expect(at(promo), '/premium');
    expect(desktopAttachmentLocation(Uri.parse(promo))!.website, isFalse);
    expect(at(account), endsWith('/settings'));
    // The website downloads still sell on the website.
    debugIsMacAppStoreOverride = false;
    expect(desktopAttachmentLocation(Uri.parse(promo))!.website, isTrue);
    expect(at(account), isNull);
  });

  test('no link opens a website purchase page in the browser', () async {
    for (final link in [
      'https://chessever.com/premium',
      'https://www.chessever.com/premium/',
      'https://app.chessever.com/premium?view=plans&interval=year',
      'https://chessever.com/app/premium',
      'https://www.chessever.com/webapp/premium',
      'https://chessever.com/gift',
      'https://chessever.com/pricing?action=checkout',
    ]) {
      expect(await launchDesktopWebUrl(Uri.parse(link)), isFalse, reason: link);
      expect(
        await launchDesktopAttachmentWebsite(Uri.parse(link)),
        isFalse,
        reason: link,
      );
    }
    for (final link in [
      'https://chessever.com/terms-of-use',
      'https://chessever.com/news/premium-chess-league',
      'https://example.com/premium',
    ]) {
      expect(isWebsitePurchasePage(Uri.parse(link)), isFalse, reason: link);
    }
  });

  test('no page, Settings link or address offers another edition', () async {
    Iterable<String> hrefs(SitePageDocument document) sync* {
      for (final block in document.blocks) {
        switch (block) {
          case SiteCallToAction(:final href):
            yield href;
          case SiteLinks(:final items):
            yield* items.map((link) => link.href);
          case SiteParagraph(:final spans):
            yield* spans.map((span) => span.href).nonNulls;
          case SiteFaqs(:final items):
            for (final faq in items) {
              yield* faq.answer.map((span) => span.href).nonNulls;
            }
          default:
        }
      }
    }

    for (final page in [SitePage.about, SitePage.faq]) {
      final document = sitePageDocument(page);
      expect(identical(document, sitePageDocument(page)), isTrue);
      expect(hrefs(document).where(storeEditionHidesHref), isEmpty);
    }
    for (final page in storeEditionHiddenPages) {
      expect(sitePageDocument(page).page, SitePage.about, reason: page.path);
    }
    final settings = [
      for (final (_, links) in SettingsImportantLinks.shownGroups)
        for (final (_, href) in links) href,
    ];
    expect(settings, contains('/premium'));
    expect(settings.where(storeEditionHidesHref), isEmpty);
    for (final link in [
      'https://chessever.com/updates/desktop/downloads/Chessever.dmg',
      'https://play.google.com/store/apps/details?id=com.chessEver.app',
    ]) {
      expect(await launchDesktopWebUrl(Uri.parse(link)), isFalse, reason: link);
    }
    // A Google Play subscriber can still reach their own subscription.
    expect(
      isBlockedInStoreEdition(
        Uri.parse('https://play.google.com/store/account/subscriptions'),
      ),
      isFalse,
    );

    // The website downloads keep all of it.
    debugIsMacAppStoreOverride = false;
    expect(sitePageDocument(SitePage.apps).page, SitePage.apps);
    expect(
      SettingsImportantLinks.shownGroups,
      same(SettingsImportantLinks.groups),
    );
  });

  test('the 3D board uses the camera only outside the store edition', () {
    expect(board3DUsesCamera, isFalse);
    debugIsMacAppStoreOverride = false;
    expect(board3DUsesCamera, isTrue);
  });
}
