import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:chessever/desktop/auth/desktop_access_analytics.dart';
import 'package:chessever/desktop/auth/desktop_access_context.dart';
import 'package:chessever/desktop/auth/desktop_access_decision.dart';
import 'package:chessever/desktop/auth/desktop_access_policy.dart';
import 'package:chessever/desktop/auth/desktop_access_providers.dart';
import 'package:chessever/desktop/auth/desktop_entitlement_snapshot.dart';
import 'package:chessever/desktop/auth/web_visitor.dart';
import 'package:chessever/desktop/services/billing/desktop_billing_service.dart';
import 'package:chessever/desktop/services/billing/desktop_pricing.dart';
import 'package:chessever/desktop/services/billing/desktop_pricing_provider.dart';
import 'package:chessever/desktop/services/billing/desktop_trial_eligibility_provider.dart';
import 'package:chessever/desktop/services/billing/site_premium_checkout.dart';
import 'package:chessever/desktop/services/store_ratings.dart';
import 'package:chessever/desktop/site_pages/widgets/site_premium_prices.dart';
import 'package:chessever/desktop/widgets/desktop_paywall_dialog.dart';
import 'package:chessever/desktop/widgets/paywall/premium_showcase.dart';
import 'package:chessever/desktop/widgets/paywall/web_premium_paywall.dart';
import 'package:chessever/revenue_cat_service/subscribe_state.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forui/forui.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:http/http.dart' as http;

const _member = DesktopEntitlementSnapshot(
  accountId: 'free-member',
  generation: 1,
);
const _guest = DesktopEntitlementSnapshot(
  accountId: 'anonymous-guest',
  isAnonymous: true,
  generation: 1,
);
const _countrymen = DesktopAccessContext(
  feature: DesktopFeature.countrymen,
  action: DesktopAction.openContent,
  origin: DesktopDiscoveryOrigin.countrymen,
);
const _twic = DesktopAccessContext(
  feature: DesktopFeature.twic,
  action: DesktopAction.openContent,
  origin: DesktopDiscoveryOrigin.twic,
);
const _adAction = 'Watch an ad';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final originalSignIn = debugDesktopPaywallSignIn;
  final captureKey = GlobalKey();

  setUpAll(() async {
    final foruiFont = FontLoader(FThemes.zinc.dark.typography.defaultFontFamily)
      ..addFont(
        rootBundle.load('packages/forui/assets/fonts/inter/Inter-Regular.ttf'),
      );
    final appFont = FontLoader('Geist')
      ..addFont(rootBundle.load('assets/fonts/Geist-VariableFont_wght.ttf'));
    final icons = FontLoader('MaterialIcons')
      ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'));
    await Future.wait([
      foruiFont.load(),
      appFont.load(),
      icons.load(),
      loadPremiumSerif(),
    ]);
  });

  setUp(() {
    DesktopAccessAnalytics.debugSink = (_, _) {};
  });

  tearDown(() {
    DesktopAccessAnalytics.debugSink = null;
    debugDesktopPaywallSignIn = originalSignIn;
  });

  Future<void> mount(
    WidgetTester tester, {
    DesktopEntitlementSnapshot entitlement = _member,
    Future<DesktopResolvedPricing>? pendingPrice,
    bool browser = false,
    DesktopAccessContext? accessContext = _countrymen,
    DesktopAccessDecision decision = const DesktopAccessDecision(
      DesktopAccess.premiumRequired,
      DesktopAccessReason.premiumPaidSource,
    ),
    Size size = const Size(1040, 920),
    double scale = 1,
    bool visitor = false,
    DateTime? now,
    bool saleApplied = false,
    SitePremiumCheckout checkout = const SitePremiumCheckout(),
    StoreRatings ratings = (ios: null, android: null),
  }) async {
    // Run the actual native DesktopPaywallView branch, not a stand-alone
    // presentation widget that could pass while desktop still uses old plans.
    expect(kIsWeb, isFalse);
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          subscriptionProvider.overrideWith(
            (_) => SubscriptionNotifier.stub(SubscriptionState()),
          ),
          desktopEntitlementProvider.overrideWithValue(entitlement),
          desktopPricingProvider.overrideWith(
            (_) async => pendingPrice ?? DesktopPricing.resolveForCountry('US'),
          ),
          desktopTrialEligibilityProvider.overrideWith((_) async => false),
          storeRatingsProvider.overrideWith((_) async => ratings),
          saleAppliedAtCheckoutProvider.overrideWithValue(saleApplied),
          // Outside the holiday sale unless a test asks for it.
          sitePremiumClockProvider.overrideWithValue(
            () => now ?? DateTime.utc(2027, 2),
          ),
          sitePremiumPricesProvider.overrideWith(
            (_) async => SitePremiumPrices(
              (await (pendingPrice ??
                      Future.value(DesktopPricing.resolveForCountry('US'))))
                  .pricing,
            ),
          ),
          webVisitorProvider.overrideWithValue(visitor),
          if (browser) sitePremiumCheckoutProvider.overrideWithValue(checkout),
        ],
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: ThemeData.dark().copyWith(
            scaffoldBackgroundColor: kBackgroundColor,
            textTheme: ThemeData.dark().textTheme.apply(fontFamily: 'Geist'),
          ),
          builder:
              (context, child) => MediaQuery(
                data: MediaQuery.of(
                  context,
                ).copyWith(textScaler: TextScaler.linear(scale)),
                child: FTheme(data: FThemes.zinc.dark, child: child!),
              ),
          home: Scaffold(
            body: Center(
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: (size.width - 32).clamp(
                    0.0,
                    WebPremiumPaywall.maxWidth,
                  ),
                  maxHeight: WebPremiumPaywall.maxHeight(size.height),
                ),
                child: RepaintBoundary(
                  key: captureKey,
                  child: Material(
                    color: kBlack2Color,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(18),
                      side: const BorderSide(color: kDividerColor),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: DesktopPaywallView(
                      decision: decision,
                      accessContext: accessContext,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  }

  Future<void> capture(WidgetTester tester, String name) async {
    final directory = Platform.environment['CHESSEVER_PAYWALL_QA_DIR'];
    if (directory == null) return;
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      final boundary =
          captureKey.currentContext!.findRenderObject()!
              as RenderRepaintBoundary;
      final image = await boundary.toImage(pixelRatio: 2);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      await Directory(directory).create(recursive: true);
      await File(
        '$directory/$name.png',
      ).writeAsBytes(bytes!.buffer.asUint8List());
      image.dispose();
    });
  }

  testWidgets('desktop uses regular regional prices for both plan choices', (
    tester,
  ) async {
    await mount(tester, accessContext: _twic);
    expect(find.byType(WebPremiumPaywall), findsOneWidget);
    expect(find.textContaining('Unlock ChessEver games'), findsOneWidget);
    expect(find.textContaining('TWIC'), findsNothing);
    expect(find.text(_adAction), findsNothing);
    await capture(tester, 'native-annual');
    for (final interval in ['year', 'month', 'year']) {
      if (tester
              .widget<WebPremiumPlans>(find.byType(WebPremiumPlans))
              .interval !=
          interval) {
        await tester.tap(find.text(interval == 'month' ? 'Monthly' : 'Annual'));
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pumpAndSettle();
      }
      expect(
        tester.widget<WebPremiumPlans>(find.byType(WebPremiumPlans)).interval,
        interval,
      );
      final price = interval == 'year' ? r'$99.99' : r'$10.99';
      expect(find.text(price), findsOneWidget);
      expect(find.text(r'$0.99'), findsNothing);
      expect(
        find.text('Annual costs 24% less than paying monthly'),
        findsOneWidget,
      );
      expect(
        find
            .text('Get ${interval == 'year' ? 'Annual' : 'Monthly'} for $price')
            .hitTestable(),
        findsOneWidget,
      );
    }
    expect(tester.takeException(), isNull);
  });

  for (final viewer in [DesktopEntitlementSnapshot.guest, _guest]) {
    for (final collection in [false, true]) {
      testWidgets(
        'web ad requires sign-in (anonymous: ${viewer.isAnonymous}, collection: $collection)',
        (tester) async {
          var signIns = 0;
          debugDesktopPaywallSignIn = (_) async {
            signIns++;
            return false;
          };
          await mount(
            tester,
            entitlement: viewer,
            browser: true,
            accessContext: collection ? null : _twic,
            decision: DesktopAccessDecision(
              DesktopAccess.premiumRequired,
              collection
                  ? DesktopAccessReason.premiumCollectionRead
                  : DesktopAccessReason.premiumPaidSource,
            ),
          );
          expect(find.text(_adAction), findsNothing);
          final signIn = find.text('Sign in to watch an ad');
          await tester.ensureVisible(signIn);
          await tester.tap(signIn);
          await tester.pump(const Duration(milliseconds: 300));
          await tester.pumpAndSettle();
          expect(signIns, 1);
          expect(find.text(_adAction), findsNothing);
          expect(signIn, findsOneWidget);
        },
      );
    }
  }

  testWidgets('guest sees the standard price and signs in before checkout', (
    tester,
  ) async {
    var signInCalls = 0;
    debugDesktopPaywallSignIn = (_) async {
      signInCalls++;
      return false;
    };
    await mount(tester, entitlement: _guest);
    expect(find.text(r'$99.99'), findsOneWidget);
    expect(find.text(r'$0.99'), findsNothing);
    await tester.tap(find.text(r'Get Annual for $99.99'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    expect(find.text('Sign in'), findsOneWidget);
    expect(find.byType(WebPremiumCheckoutButton), findsNothing);
    await tester.tap(find.text('Sign in'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    expect(signInCalls, 1);
    expect(find.text('Sign in'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('checkout waits for the regional price', (tester) async {
    final pending = Completer<DesktopResolvedPricing>();
    await mount(tester, pendingPrice: pending.future);
    WebPremiumCheckoutButton checkout() =>
        tester.widget<WebPremiumCheckoutButton>(
          find.byType(WebPremiumCheckoutButton),
        );
    expect(find.text('Loading prices'), findsOneWidget);
    expect(checkout().onPress, isNull);
    expect(find.textContaining('less than paying monthly'), findsNothing);
    expect(find.textContaining(r'$'), findsNothing);
    pending.complete(DesktopPricing.resolveForCountry('US'));
    await tester.pumpAndSettle();
    expect(find.text(r'Get Annual for $99.99'), findsOneWidget);
    expect(checkout().onPress, isNotNull);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'the ChessEver database prompt compares both plans in the browser',
    (tester) async {
      await mount(tester, browser: true, accessContext: _twic);

      expect(find.textContaining('Unlock ChessEver games'), findsOneWidget);
      expect(find.textContaining('browse for free'), findsNothing);
      expect(find.textContaining('Every plan includes'), findsNothing);
      expect(find.textContaining('10 min on eligible tools'), findsOneWidget);
      expect(find.text('Refresh membership'), findsOneWidget);
      expect(find.text(r'$0.99'), findsNothing);
      expect(find.text(r'$99.99'), findsOneWidget);
      expect(find.text(r'Get Annual for $99.99').hitTestable(), findsOneWidget);
      expect(find.text(_adAction).hitTestable(), findsOneWidget);
      expect(
        tester
            .widget<WebPremiumCheckoutButton>(
              find.byType(WebPremiumCheckoutButton),
            )
            .onPress,
        isNotNull,
      );
      await capture(tester, 'browser-chessever-annual');

      await tester.tap(find.text('Monthly'));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();
      expect(
        tester.widget<WebPremiumPlans>(find.byType(WebPremiumPlans)).interval,
        'month',
      );
      expect(find.text(r'$10.99'), findsOneWidget);
      expect(find.text(r'$0.99'), findsNothing);
      expect(
        find.text(r'Get Monthly for $10.99').hitTestable(),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
      await capture(tester, 'browser-chessever-monthly');
    },
  );

  for (final reason in [
    DesktopAccessReason.premiumPlay,
    DesktopAccessReason.premiumEventDiscovery,
    DesktopAccessReason.premiumPgnCopy,
  ]) {
    testWidgets(
      'a browser visitor gets "Already Premium? Sign in" (${reason.name})',
      (tester) async {
        var signIns = 0;
        debugDesktopPaywallSignIn = (_) async {
          signIns++;
          return false;
        };
        await mount(
          tester,
          entitlement: DesktopEntitlementSnapshot.guest,
          browser: true,
          visitor: true,
          accessContext: null,
          decision: DesktopAccessDecision(
            DesktopAccess.premiumRequired,
            reason,
          ),
        );
        expect(find.text('Refresh membership'), findsNothing);
        final signIn = find.text('Already Premium? Sign in');
        expect(signIn, findsOneWidget);
        // Prices and checkout are untouched.
        expect(find.text(r'$99.99'), findsOneWidget);
        expect(find.text(r'Get Annual for $99.99'), findsOneWidget);
        await tester.ensureVisible(signIn);
        await tester.tap(signIn);
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pumpAndSettle();
        expect(signIns, 1);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('a visitor still signs in to watch an ad', (tester) async {
    var signIns = 0;
    debugDesktopPaywallSignIn = (_) async {
      signIns++;
      return false;
    };
    await mount(
      tester,
      entitlement: DesktopEntitlementSnapshot.guest,
      browser: true,
      visitor: true,
      accessContext: _twic,
    );
    expect(find.text('Already Premium? Sign in'), findsOneWidget);
    expect(find.text('Sign in to watch an ad'), findsOneWidget);
    expect(find.text('Refresh membership'), findsNothing);
    await tester.ensureVisible(find.text('Sign in to watch an ad'));
    await tester.tap(find.text('Sign in to watch an ad'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    expect(signIns, 1);
  });

  testWidgets('a signed-in member keeps Refresh membership', (tester) async {
    var signIns = 0;
    debugDesktopPaywallSignIn = (_) async {
      signIns++;
      return false;
    };
    await mount(
      tester,
      browser: true,
      accessContext: null,
      decision: const DesktopAccessDecision(
        DesktopAccess.premiumRequired,
        DesktopAccessReason.premiumPlay,
      ),
    );
    expect(find.text('Refresh membership'), findsOneWidget);
    expect(find.text('Already Premium? Sign in'), findsNothing);
    await tester.ensureVisible(find.text('Refresh membership'));
    await tester.tap(find.text('Refresh membership'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    expect(signIns, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a visitor on an archived game reads what stays free', (
    tester,
  ) async {
    await mount(
      tester,
      entitlement: DesktopEntitlementSnapshot.guest,
      browser: true,
      visitor: true,
      accessContext: null,
      decision: const DesktopAccessDecision(
        DesktopAccess.premiumRequired,
        DesktopAccessReason.premiumEventDiscovery,
      ),
    );
    expect(find.textContaining('Open archived games'), findsOneWidget);
    expect(
      find.textContaining('live and current events stay free'),
      findsOneWidget,
    );
    expect(find.text('Already Premium? Sign in'), findsOneWidget);
  });

  testWidgets('an export uses the game source even on a restored board', (
    tester,
  ) async {
    await mount(
      tester,
      browser: true,
      accessContext: const DesktopAccessContext(
        feature: DesktopFeature.broadcast,
        action: DesktopAction.export,
        origin: DesktopDiscoveryOrigin.countrymen,
      ),
    );
    expect(find.textContaining('Export Countrymen games'), findsOneWidget);
    expect(find.textContaining('Unlock ChessEver games'), findsNothing);
    expect(find.text(r'Get Annual for $99.99').hitTestable(), findsOneWidget);
  });

  testWidgets('a game report has its own prompt without a discovery source', (
    tester,
  ) async {
    await mount(
      tester,
      browser: true,
      accessContext: null,
      decision: const DesktopAccessDecision(
        DesktopAccess.premiumRequired,
        DesktopAccessReason.premiumGameReport,
      ),
    );
    expect(find.textContaining('Get unlimited game reports'), findsOneWidget);
    expect(find.text('Choose your plan'), findsNothing);
    await capture(tester, 'browser-reports');
  });

  testWidgets('Explorer asks to continue at the current depth', (tester) async {
    await mount(
      tester,
      browser: true,
      accessContext: const DesktopAccessContext(
        feature: DesktopFeature.openingExplorer,
        action: DesktopAction.previewNavigate,
        origin: DesktopDiscoveryOrigin.gamebase,
        playedPlies: 21,
      ),
      decision: const DesktopAccessDecision(
        DesktopAccess.premiumRequired,
        DesktopAccessReason.premiumExplorerDepth,
      ),
    );
    expect(find.textContaining('Explore beyond move 10'), findsOneWidget);
    expect(find.textContaining('Unlock ChessEver games'), findsNothing);
    expect(find.text(_adAction), findsOneWidget);
    await capture(tester, 'browser-explorer');
  });

  for (final reason in [
    DesktopAccessReason.premiumRepertoireEntries,
    DesktopAccessReason.quotaPrepOwnAccounts,
    DesktopAccessReason.quotaPrepOpponents,
  ]) {
    testWidgets('${reason.name} offers only a subscription', (tester) async {
      await mount(
        tester,
        browser: true,
        accessContext: null,
        decision: DesktopAccessDecision(
          reason == DesktopAccessReason.premiumRepertoireEntries
              ? DesktopAccess.premiumRequired
              : DesktopAccess.quotaExceeded,
          reason,
        ),
      );
      expect(find.byType(WebPremiumAdOffer), findsNothing);
      expect(find.byType(WebPremiumCheckoutButton), findsOneWidget);
    });
  }

  testWidgets(
    'a storage limit keeps its count and never offers a temporary pass',
    (tester) async {
      await mount(
        tester,
        browser: true,
        accessContext: null,
        decision: const DesktopAccessDecision(
          DesktopAccess.quotaExceeded,
          DesktopAccessReason.quotaCloudSavedGames,
          capacity: DesktopQuotaCapacity(
            quota: DesktopQuota.cloudSavedGames,
            used: 10,
            limit: 10,
            requested: 1,
          ),
        ),
      );
      expect(find.textContaining('Save unlimited games'), findsOneWidget);
      expect(find.text('10 of 10 saved games used'), findsOneWidget);
      expect(find.byType(WebPremiumAdOffer), findsNothing);
      await capture(tester, 'browser-saves');
    },
  );

  testWidgets(
    'general upgrades give a short overview without naming a source',
    (tester) async {
      await mount(tester, browser: true, accessContext: null);
      expect(find.textContaining('Every tool,'), findsOneWidget);
      expect(find.textContaining('and a lot more'), findsNothing);
      expect(find.textContaining('unlimited reports'), findsOneWidget);
      expect(find.textContaining('Unlock ChessEver games'), findsNothing);
      await capture(tester, 'browser-general');
    },
  );

  testWidgets('a membership prompt distinguishes separately sold collections', (
    tester,
  ) async {
    await mount(
      tester,
      browser: true,
      accessContext: null,
      decision: const DesktopAccessDecision(
        DesktopAccess.premiumRequired,
        DesktopAccessReason.premiumCollectionMembership,
      ),
    );
    expect(find.textContaining('Get Premium for collections'), findsOneWidget);
    expect(find.textContaining('separate purchase'), findsOneWidget);
    expect(find.byType(WebPremiumAdOffer), findsNothing);
  });

  group('the holiday sale', () {
    final sale = DateTime.utc(2026, 12, 21);

    testWidgets('never quotes 27% off without the code that grants it', (
      tester,
    ) async {
      final checkout = _BrowserCheckout();
      await mount(
        tester,
        browser: true,
        accessContext: null,
        now: sale,
        checkout: checkout,
      );
      expect(find.text(r'$72.99'), findsOneWidget);
      expect(find.text(r'$99.99'), findsOneWidget);
      expect(find.text(r'Then $99.99/year. Cancel anytime.'), findsOneWidget);
      expect(find.textContaining('HOLIDAYS27'), findsOneWidget);
      // The payment page opens at the regular price, so the button names none.
      expect(find.text('Get Annual'), findsOneWidget);
      expect(find.textContaining(r'Get Annual for'), findsNothing);
      await tester.tap(find.text('Monthly'));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();
      expect(find.text(r'$8.02'), findsOneWidget);
      expect(find.text('Get Monthly'), findsOneWidget);
    });

    testWidgets('drops the code once checkout applies it', (tester) async {
      await mount(
        tester,
        browser: true,
        accessContext: null,
        now: sale,
        saleApplied: true,
      );
      expect(find.textContaining('HOLIDAYS27'), findsNothing);
      expect(find.text(r'Get Annual for $72.99'), findsOneWidget);
    });

    testWidgets('is not offered where checkout takes no code', (tester) async {
      await mount(tester, accessContext: null, now: sale, saleApplied: true);
      expect(find.text(r'$72.99'), findsNothing);
      expect(find.textContaining('HOLIDAYS27'), findsNothing);
      expect(find.text(r'Get Annual for $99.99'), findsOneWidget);
    });
  });

  testWidgets('a signed-in browser reader buys from the paywall itself', (
    tester,
  ) async {
    final checkout = _BrowserCheckout();
    await mount(
      tester,
      browser: true,
      accessContext: null,
      now: DateTime.utc(2026, 12, 21),
      checkout: checkout,
    );
    await tester.tap(find.text('Monthly'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(WebPremiumCheckoutButton));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    final body = jsonDecode(checkout.requests.single.body) as Map;
    expect(body['interval'], 'month');
    expect(body['promo_code'], 'holidays27');
    expect(checkout.opened.single.host, 'checkout.stripe.com');
    expect(find.byType(WebPremiumPaywall), findsOneWidget);
  });

  for (final size in const [
    Size(390, 664), // iPhone in Safari
    Size(375, 553), // iPhone SE in Safari
    Size(360, 640), // small Android
  ]) {
    testWidgets('price and button need no scrolling at $size', (tester) async {
      await mount(
        tester,
        browser: true,
        accessContext: null,
        decision: const DesktopAccessDecision(
          DesktopAccess.quotaExceeded,
          DesktopAccessReason.quotaFavoritePlayers,
          capacity: DesktopQuotaCapacity(
            quota: DesktopQuota.favoritePlayers,
            used: 3,
            limit: 3,
            requested: 1,
          ),
        ),
        now: DateTime.utc(2026, 12, 21),
        size: size,
      );
      expect(find.text(r'$72.99').hitTestable(), findsOneWidget);
      expect(
        find.byType(WebPremiumCheckoutButton).hitTestable(),
        findsOneWidget,
      );
    });
  }

  testWidgets('a refused checkout says so and can be tried again', (
    tester,
  ) async {
    final checkout = _BrowserCheckout()..status = 500;
    await mount(tester, browser: true, accessContext: null, checkout: checkout);
    await tester.tap(find.byType(WebPremiumCheckoutButton));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    expect(find.textContaining('Could not open checkout'), findsOneWidget);
    expect(checkout.opened, isEmpty);
    checkout.status = 200;
    await tester.tap(find.byType(WebPremiumCheckoutButton));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    expect(checkout.opened, hasLength(1));
  });

  testWidgets('no store rating is invented when none loads', (tester) async {
    await mount(tester, browser: true, accessContext: null);
    expect(find.bySemanticsLabel(RegExp('out of 5')), findsNothing);
  });

  testWidgets('store ratings show their real averages', (tester) async {
    await mount(
      tester,
      browser: true,
      accessContext: null,
      ratings: (ios: (score: 5, count: 56), android: (score: 4.8, count: null)),
    );
    expect(
      find.bySemanticsLabel(RegExp(r'5\.0 out of 5 on App Store, 56 ratings')),
      findsOneWidget,
    );
    expect(
      find.bySemanticsLabel(RegExp(r'4\.8 out of 5 on Google Play')),
      findsOneWidget,
    );
  });

  for (final (size, scale) in [
    (const Size(390, 844), 1.0),
    (const Size(320, 480), 2.0),
  ]) {
    testWidgets('Ad and checkout remain reachable at $size × $scale', (
      tester,
    ) async {
      await mount(
        tester,
        browser: true,
        accessContext: _twic,
        size: size,
        scale: scale,
      );
      await capture(
        tester,
        'browser-chessever-${size.width.toInt()}-${scale.toInt()}x',
      );
      final close = find.byIcon(Icons.close_rounded);
      final ad = find.text(_adAction);
      await tester.ensureVisible(ad);
      await tester.pumpAndSettle();
      await tester.tap(ad);
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();

      // The native test's ad stub has no inventory. Checkout must still work.
      expect(find.textContaining('No ad available'), findsOneWidget);
      expect(close.hitTestable(), findsOneWidget);
      final checkout = find.byType(WebPremiumCheckoutButton);
      await tester.ensureVisible(checkout);
      await tester.pumpAndSettle();
      expect(find.text(r'Get Annual for $99.99').hitTestable(), findsOneWidget);
      expect(
        tester.widget<WebPremiumCheckoutButton>(checkout).onPress,
        isNotNull,
      );
      expect(close.hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}

class _BrowserCheckout extends SitePremiumCheckout {
  int status = 200;
  final requests = <http.Request>[];
  final opened = <Uri>[];

  @override
  String? get accountId => 'free-member';
  @override
  Future<EntitlementSnapshot> membership() async =>
      const EntitlementSnapshot(isActive: false);
  @override
  Future<String> accessToken(String account) async => 'example';
  @override
  Future<http.Response> send(http.Request request) async {
    requests.add(request);
    return http.Response(
      jsonEncode({'url': 'https://checkout.stripe.com/c/pay/example'}),
      status,
    );
  }

  @override
  Future<bool> open(Uri uri) async {
    opened.add(uri);
    return true;
  }
}
