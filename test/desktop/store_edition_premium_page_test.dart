import 'package:chessever/desktop/panes/settings/settings_system_sections.dart'
    show settingsShowsUpdates;
import 'package:chessever/desktop/panes/settings_pane.dart';
import 'package:chessever/desktop/services/desktop_attachment_location.dart';
import 'package:chessever/desktop/services/desktop_web_link_launcher.dart';
import 'package:chessever/desktop/services/editorial/editorial_links.dart';
import 'package:chessever/desktop/services/editorial/inbox_message.dart';
import 'package:chessever/desktop/services/desktop_web_location.dart';
import 'package:chessever/desktop/services/engine/macos_chip_guard.dart';
import 'package:chessever/desktop/services/engine/macos_release_arch.dart';
import 'package:chessever/desktop/services/mac_app_store.dart';
import 'package:chessever/desktop/services/microsoft_store.dart';
import 'package:chessever/desktop/site_pages/site_page_model.dart';
import 'package:chessever/desktop/site_pages/site_page_registry.dart';
import 'package:chessever/desktop/site_pages/site_page_view.dart';
import 'package:chessever/desktop/site_pages/store_edition_pages.dart';
import 'package:chessever/desktop/site_pages/widgets/site_premium_prices.dart';
import 'package:chessever/desktop/services/billing/desktop_pricing.dart';
import 'package:chessever/desktop/services/billing/premium_current_plan.dart';
import 'package:chessever/desktop/widgets/board_3d/desktop_board_3d.dart';
import 'package:chessever/desktop/widgets/desktop_toast.dart';
import 'package:chessever/desktop/widgets/paywall/mac_app_store_plans.dart';
import 'package:chessever/desktop/widgets/tournament_about_view.dart';
import 'package:chessever/desktop/widgets/paywall/premium_showcase.dart';
import 'package:chessever/desktop/widgets/paywall/web_premium_paywall.dart';
import 'package:chessever/revenue_cat_service/subscribe_state.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forui/forui.dart' show FTheme, FThemes, FToaster;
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
    // The website can sell beside any page, so none opens from here.
    for (final link in [
      'https://chessever.com',
      'https://chessever.com/privacy-policy',
      'https://app.chessever.com/news',
    ]) {
      expect(await launchDesktopWebUrl(Uri.parse(link)), isFalse, reason: link);
    }
    expect(settings.where((href) => href.contains('chessever.com/')), isEmpty);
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

  test('the Microsoft Store edition offers no other download or updater', () {
    debugIsMacAppStoreOverride = false;
    debugIsMicrosoftStoreOverride = true;
    addTearDown(() => debugIsMicrosoftStoreOverride = null);

    for (final page in SitePage.values) {
      final links = [
        for (final block in sitePageDocument(page).blocks)
          ...switch (block) {
            SiteCallToAction(:final href) => [href],
            SiteLinks(:final items) => items.map((link) => link.href),
            _ => const <String>[],
          },
      ];
      expect(links.where(microsoftStoreHidesHref), isEmpty, reason: page.path);
    }
    final settings = [
      for (final (_, links) in SettingsImportantLinks.shownGroups)
        for (final (_, href) in links) href,
    ];
    expect(settings.where(microsoftStoreHidesHref), isEmpty);
    expect(settingsShowsUpdates, isFalse);
    // Premium is still bought on the website, unlike in the Mac edition.
    expect(settings, contains('/premium'));
    expect(
      microsoftStoreHides(Uri.parse('https://chessever.com/pricing')),
      isFalse,
    );
  });

  test('the 3D board uses the camera only outside the store edition', () {
    expect(board3DUsesCamera, isFalse);
    debugIsMacAppStoreOverride = false;
    expect(board3DUsesCamera, isTrue);
  });

  testWidgets('Terms and Privacy open in the app from the purchase screen', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(900, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          subscriptionProvider.overrideWith(
            (_) => SubscriptionNotifier.stub(SubscriptionState()),
          ),
        ],
        child: const MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(child: MacAppStorePlans()),
          ),
        ),
      ),
    );
    await tester.pump();
    for (final (label, page) in const [
      ('Terms of use', SitePage.terms),
      ('Privacy policy', SitePage.privacy),
    ]) {
      await tester.tap(find.text(label));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      final shown = tester.widget<SitePageView>(find.byType(SitePageView));
      expect(shown.document.page, page);
      Navigator.of(tester.element(find.byType(SitePageView))).pop();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byType(SitePageView), findsNothing);
      expect(find.byType(MacAppStorePlans), findsOneWidget);
    }
  });

  test('the Inbox leaves out messages that sell on the website', () {
    bool hidden(String title, String body, [String? url]) =>
        InboxMessage(
          id: 'id',
          title: title,
          body: body,
          publishedAt: DateTime(2026),
          actionLabel: url == null ? null : 'Open',
          actionUrl: url,
        ).hiddenInStoreEdition;
    expect(hidden('New site', 'Hello', 'https://chessever.com/gift'), isTrue);
    expect(hidden('News', '[See](https://chessever.com/premium).'), isTrue);
    expect(hidden('Sale', 'Use Code: CYBER to get 40% off'), isTrue);
    expect(hidden('Win a free year', 'Year-end referral contest'), isTrue);
    expect(hidden('Update', 'Live on both iOS and Android'), isTrue);
    expect(hidden('Bring a friend', 'Win 12 months of Premium'), isTrue);
    expect(hidden('Thank you', 'We are giving away Premium today'), isTrue);
    expect(
      hidden(
        'World Rapid & Blitz',
        'Round 1 starts today. The prize fund is shared equally.',
        'https://chessever.com/events/fide-world-rapid-blitz-2026',
      ),
      isFalse,
    );
  });

  testWidgets(
    'a link to a website-only page says so instead of doing nothing',
    (tester) async {
      late BuildContext context;
      late WidgetRef ref;
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: FTheme(
              data: FThemes.zinc.dark,
              child: FToaster(
                child: Consumer(
                  builder: (c, r, _) {
                    context = c;
                    ref = r;
                    return const Scaffold();
                  },
                ),
              ),
            ),
          ),
        ),
      );
      await ref.read(desktopEditorialNavigationProvider)(
        context,
        Uri.parse('https://chessever.com/no-such-page'),
      );
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text(kStoreEditionNoPage), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 10));
    },
  );

  testWidgets('what Premium includes shows even without Apple’s prices', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(900, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          subscriptionProvider.overrideWith(
            (_) => SubscriptionNotifier.stub(SubscriptionState()),
          ),
        ],
        child: const MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(child: MacAppStorePlans()),
          ),
        ),
      ),
    );
    // Nobody is signed in here, so the store answers with an error.
    await tester.pumpAndSettle();
    expect(find.text('Retry loading prices'), findsOneWidget);
    expect(find.textContaining('monthly or annual'), findsOneWidget);
    for (final benefit in kPremiumPlanBenefits) {
      expect(find.text(benefit), findsOneWidget);
    }
  });

  test('no Mac is told to fetch another package from the website', () async {
    for (final machine in ['x86_64', 'arm64']) {
      expect(
        await detectMacOsChipMismatch(
          buildFlavor: MacOsReleaseArch.arm64,
          machineResolver: () async => machine,
        ),
        isNull,
        reason: machine,
      );
    }
  });

  test('a source or ticket link cannot lead to the website', () async {
    for (final link in [
      'https://chessever.com/premium',
      'https://checkout.stripe.com/c/pay/cs_1',
      'https://billing.stripe.com/p/session/1',
    ]) {
      expect(await launchContentUrl(Uri.parse(link)), isFalse, reason: link);
      expect(await launchDesktopWebUrl(Uri.parse(link)), isFalse, reason: link);
    }
  });

  test('an event links to its broadcaster, never to the website', () {
    const own = 'https://broadcast.chessever.com/city-open/abc';
    expect(eventAboutLink(own), isNull);
    expect(eventAboutLink('chessever.com/events/city-open'), isNull);
    expect(eventAboutLink(''), isNull);
    final lichess = eventAboutLink('https://lichess.org/broadcast/x/y')!;
    expect(eventBroadcasterName(lichess), 'Lichess');
    expect(eventAboutLink('fide.com/open').toString(), 'https://fide.com/open');
    // The website downloads keep the link, under its real name.
    debugIsMacAppStoreOverride = false;
    expect(eventBroadcasterName(eventAboutLink(own)!), 'ChessEver');
  });

  test('the Terms beside Subscribe describe only Apple’s billing', () {
    String words(SitePageDocument document) => [
      for (final block in document.blocks)
        ...switch (block) {
          SiteHeading(:final text) => [text],
          SiteParagraph(:final spans) => [
            for (final span in spans) '${span.text} ${span.href ?? ''}',
          ],
          SiteList(:final items) => [
            for (final item in items)
              for (final span in item) '${span.text} ${span.href ?? ''}',
          ],
          _ => const <String>[],
        },
    ].join('\n');
    final store = words(sitePageDocument(SitePage.terms));
    for (final banned in [
      'Stripe',
      'Google',
      'Lifetime',
      'trial',
      'ChessEver.com offers',
      'On ChessEver.com',
      'Ad-Free',
      'checkout',
      'partner.chessever.com',
    ]) {
      expect(
        store.toLowerCase(),
        isNot(contains(banned.toLowerCase())),
        reason: banned,
      );
    }
    for (final kept in [
      'Auto-Renewal:',
      'at least 24 hours',
      'Cancellation:',
      'https://apps.apple.com/account/subscriptions',
      'Refunds:',
      'https://reportaproblem.apple.com/',
      'Purchases Made Elsewhere:',
      '8. Third-Party Content',
      '17. Contact Us',
    ]) {
      expect(store, contains(kept));
    }
    // The website's own Terms stay whole.
    debugIsMacAppStoreOverride = false;
    final website = words(sitePageDocument(SitePage.terms));
    expect(website, contains('Lifetime Purchase:'));
    expect(website, contains('The trial lasts 7 days on Annual'));
    expect(website, isNot(contains('Purchases Made Elsewhere:')));
  });

  test('a member billed elsewhere reads no other store’s name', () {
    for (final provider in ['stripe', 'google', 'revenuecat']) {
      final offer = premiumPlanOffer(
        subscription: SubscriptionState(
          isSubscribed: true,
          provider: provider,
          productId: 'premium_annual',
        ),
        plan: PremiumPlanPeriod.monthly,
        sellingStore: PremiumStore.appStore,
        buyLabel: 'Subscribe',
        now: DateTime.utc(2026, 12, 27),
        storeEdition: true,
      );
      expect(offer.enabled, isFalse);
      expect(offer.manage, isNull);
      for (final banned in ['web', 'Google', 'chessever.com', 'phone']) {
        expect(
          '${offer.label} ${offer.note}',
          isNot(contains(banned)),
          reason: provider,
        );
      }
    }
  });

  test('Stripe’s privacy policy opens, its payment pages do not', () {
    bool blocked(String link) => isBlockedInStoreEdition(Uri.parse(link));
    expect(blocked('https://stripe.com/privacy'), isFalse);
    expect(blocked('https://buy.stripe.com/abc'), isTrue);
    expect(blocked('https://checkout.stripe.com/privacy'), isTrue);
  });
}
