import 'dart:async';
import 'dart:convert';

import 'package:chessever/desktop/auth/desktop_access_admission.dart';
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
import 'package:chessever/desktop/services/billing/premium_trial.dart';
import 'package:chessever/desktop/services/billing/premium_purchase.dart';
import 'package:chessever/desktop/services/billing/site_premium_checkout.dart';
import 'package:chessever/desktop/services/store_ratings.dart';
import 'package:chessever/desktop/site_pages/widgets/site_premium_prices.dart';
import 'package:chessever/desktop/widgets/desktop_paywall_dialog.dart';
import 'package:chessever/desktop/widgets/paywall/premium_showcase.dart';
import 'package:chessever/desktop/widgets/paywall/premium_welcome.dart';
import 'package:chessever/desktop/widgets/paywall/web_premium_paywall.dart';
import 'package:chessever/revenue_cat_service/subscribe_state.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:chessever/web/web_analytics.dart';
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
    String? adResult,
    PremiumTrial? trial,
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
          premiumTrialProvider.overrideWith((_) async => trial),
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
          if (adResult != null)
            paywallRewardPresenterProvider.overrideWithValue((
              eligible,
              grant, {
              required prepare,
            }) async {
              if (!eligible() || await prepare('test') != 'local-tool') {
                return 'unavailable';
              }
              if (adResult == 'earned') grant();
              return adResult;
            }),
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

  for (final visitor in [DesktopEntitlementSnapshot.guest, _guest]) {
    for (final result in ['earned', 'closed', 'blocked']) {
      testWidgets(
        'visitor ${visitor.accountId} ad returns $result without login',
        (tester) async {
          var signIns = 0;
          debugDesktopPaywallSignIn = (_) async {
            signIns++;
            return false;
          };
          await mount(
            tester,
            entitlement: visitor,
            browser: true,
            visitor: true,
            accessContext: _twic,
            adResult: result,
          );
          expect(find.text('Already Premium? Sign in'), findsOneWidget);
          final ad = find.text('Watch an ad for 10 free minutes');
          final container = ProviderScope.containerOf(
            tester.element(ad),
            listen: false,
          );
          await tester.ensureVisible(ad);
          await tester.pumpAndSettle();
          final before = DateTime.now();
          await tester.tap(ad);
          await tester.pump(const Duration(milliseconds: 300));
          await tester.pumpAndSettle();
          expect(signIns, 0);
          final until = container.read(webRewardProvider);
          if (result == 'earned') {
            expect(until!.difference(before).inMinutes, 10);
            DesktopAccessDecision accessAt(DateTime now) =>
                evaluateDesktopAccess(
                  context: _twic,
                  subscription: container.read(subscriptionProvider),
                  entitlement: visitor.copyWith(webRewardUntil: until),
                  isWebApp: true,
                  now: now,
                );
            expect(
              accessAt(before).reason,
              DesktopAccessReason.allowedWebReward,
            );
            expect(accessAt(until).isAllowed, isFalse);
          } else {
            expect(until, isNull);
            expect(
              find.text(
                result == 'blocked'
                    ? 'Disable your ad blocker for ChessEver and try again.'
                    : 'Ad closed. No reward earned.',
              ),
              findsOneWidget,
            );
          }
          expect(container.read(verifiedCollectionPassProvider), isNull);
          expect(container.read(subscriptionProvider).isSubscribed, isFalse);
        },
      );
    }
  }

  testWidgets(
    'visitors cannot spend a local reward on a protected collection',
    (tester) async {
      await mount(
        tester,
        entitlement: _guest,
        browser: true,
        visitor: true,
        accessContext: null,
        decision: const DesktopAccessDecision(
          DesktopAccess.premiumRequired,
          DesktopAccessReason.premiumCollectionRead,
        ),
      );
      expect(find.text('Watch an ad for 10 free minutes'), findsNothing);
      expect(find.text('Sign in to unlock this collection'), findsOneWidget);
    },
  );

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

  testWidgets(
    'a ranking checkout retains the clicked federation without sending game data',
    (tester) async {
      final checkout = _BrowserCheckout();
      final events = <WebEvent>[];
      WebEvent.debugSink = (event, placement) {
        if (placement == WebPlacement.countryRankings) events.add(event);
      };
      addTearDown(() => WebEvent.debugSink = null);
      await mount(
        tester,
        browser: true,
        accessContext: _countrymen.copyWith(
          rankingGame: (federation: 'SCO', gameId: 'ranked-game'),
        ),
        checkout: checkout,
      );
      expect(
        tester
            .widget<WebPremiumPaywall>(find.byType(WebPremiumPaywall))
            .country,
        'SCO',
      );
      await tester.tap(find.byType(WebPremiumCheckoutButton));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();
      expect(events, [WebEvent.paywallView, WebEvent.beginCheckout]);
      expect(checkout.requests.single.body, isNot(contains('ranked-game')));
      expect(checkout.opened, hasLength(1));
    },
  );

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

  testWidgets('a payment after the paywall closed welcomes once and resumes', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1280, 860);
    addTearDown(tester.view.reset);
    final navigator = GlobalKey<NavigatorState>();
    final membership = _Membership();
    var resumed = 0;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          subscriptionProvider.overrideWith((_) => membership),
          desktopEntitlementProvider.overrideWithValue(_member),
        ],
        child: MaterialApp(
          navigatorKey: navigator,
          builder:
              (_, child) =>
                  DesktopPaywallHost(navigatorKey: navigator, child: child!),
          home: const Scaffold(),
        ),
      ),
    );
    final member = SubscriptionState(
      isSubscribed: true,
      provider: 'stripe',
      billingInterval: 'year',
      expirationDate: DateTime.utc(2027, 12, 23),
    );

    // Premium that nobody bought here just now is not celebrated.
    membership.set(member);
    await tester.pumpAndSettle();
    expect(find.byType(PremiumWelcome), findsNothing);
    membership.set(SubscriptionState());

    PremiumPurchases.instance.begin('free-member').resume = DesktopAccessResume(
      run: () => resumed++,
    );
    membership.set(member);
    await tester.pumpAndSettle();
    expect(find.byType(PremiumWelcome), findsOneWidget);
    expect(resumed, 0);
    await tester.tap(find.text('Continue where you left off'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    expect(find.byType(PremiumWelcome), findsNothing);
    expect(resumed, 1);

    membership
      ..set(SubscriptionState())
      ..set(member);
    await tester.pumpAndSettle();
    expect(find.byType(PremiumWelcome), findsNothing);
    expect(resumed, 1);
  });
}

class _Membership extends SubscriptionNotifier {
  _Membership() : super.stub(SubscriptionState());
  void set(SubscriptionState value) => state = value;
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
