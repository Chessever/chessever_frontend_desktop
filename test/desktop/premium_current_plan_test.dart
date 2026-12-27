import 'package:chessever/desktop/services/store_ratings.dart';
import 'dart:convert';

import 'package:chessever/desktop/auth/desktop_access_providers.dart';
import 'package:chessever/desktop/auth/desktop_entitlement_snapshot.dart';
import 'package:chessever/desktop/services/billing/desktop_billing_service.dart';
import 'package:chessever/desktop/services/billing/desktop_pricing.dart';
import 'package:chessever/desktop/services/billing/premium_current_plan.dart';
import 'package:chessever/desktop/services/billing/site_premium_checkout.dart';
import 'package:chessever/desktop/site_pages/content/premium.dart';
import 'package:chessever/desktop/site_pages/site_page_view.dart';
import 'package:chessever/desktop/site_pages/widgets/site_premium_prices.dart';
import 'package:chessever/desktop/widgets/desktop_paywall_dialog.dart';
import 'package:chessever/desktop/widgets/paywall/web_premium_paywall.dart';
import 'package:chessever/revenue_cat_service/subscribe_state.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:http/http.dart' as http;

final _now = DateTime.utc(2026, 12, 15);
final _renews = DateTime.utc(2027, 1, 12, 12);

SubscriptionState _stripe(
  String interval, {
  bool willRenew = true,
  String productId = 'prod_web_premium',
}) => SubscriptionState(
  isSubscribed: true,
  provider: 'stripe',
  billingInterval: interval,
  productId: productId,
  expirationDate: interval == 'lifetime' ? null : _renews,
  willRenew: willRenew,
);

PremiumPlanOffer _offer(
  SubscriptionState state,
  PremiumPlanPeriod plan, {
  PremiumStore selling = PremiumStore.web,
}) => premiumPlanOffer(
  subscription: state,
  plan: plan,
  sellingStore: selling,
  buyLabel: 'Upgrade to Premium',
  now: _now,
);

void main() {
  group('the rule', () {
    test('a free account, a visitor and an ad-grant reader buy as before', () {
      // A rewarded-ad pass lives beside the membership, never in it.
      for (final state in [SubscriptionState()]) {
        for (final plan in PremiumPlanPeriod.values) {
          final offer = _offer(state, plan);
          expect(offer.status, PremiumPlanStatus.purchasable);
          expect(offer.label, 'Upgrade to Premium');
          expect(offer.enabled, isTrue);
        }
      }
    });

    test('an unknown membership is never a sale', () {
      final loading = _offer(
        SubscriptionState(isLoading: true),
        PremiumPlanPeriod.annual,
      );
      expect(loading.status, PremiumPlanStatus.checking);
      expect(loading.label, 'Checking your plan…');
      expect(loading.enabled, isFalse);

      final failed = _offer(
        SubscriptionState(error: 'unreachable'),
        PremiumPlanPeriod.annual,
      );
      expect(failed.status, PremiumPlanStatus.unverified);
      // Its button checks again; it never opens checkout.
      expect(failed.label, 'Check your plan again');
    });

    test('the member\'s own plan is marked and cannot be bought', () {
      final offer = _offer(_stripe('year'), PremiumPlanPeriod.annual);
      expect(offer.isCurrent, isTrue);
      expect(offer.label, 'Current plan');
      expect(offer.enabled, isFalse);
      expect(offer.renewal, 'Renews Jan 12, 2027');
      expect(offer.manage.toString(), contains('chessever.com/account'));
      expect(offer.manage!.queryParameters['action'], 'manage_subscription');

      final ending = _offer(
        _stripe('month', willRenew: false),
        PremiumPlanPeriod.monthly,
      );
      expect(ending.renewal, 'Ends Jan 12, 2027');
    });

    test('other plans on the same store are switches', () {
      final toAnnual = _offer(_stripe('month'), PremiumPlanPeriod.annual);
      expect(toAnnual.status, PremiumPlanStatus.switchTo);
      expect(toAnnual.label, 'Switch to Annual');
      expect(toAnnual.enabled, isTrue);
      expect(toAnnual.manage, isNotNull);

      final toMonthly = _offer(_stripe('year'), PremiumPlanPeriod.monthly);
      expect(toMonthly.label, 'Switch to Monthly');
    });

    test('Lifetime waits until a recurring plan stops renewing', () {
      final renewing = _offer(_stripe('month'), PremiumPlanPeriod.lifetime);
      expect(renewing.status, PremiumPlanStatus.renewalOn);
      expect(renewing.enabled, isFalse);
      expect(renewing.note, contains('Turn off renewal'));

      final ending = _offer(
        _stripe('month', willRenew: false),
        PremiumPlanPeriod.lifetime,
      );
      expect(ending.status, PremiumPlanStatus.purchasable);
      expect(ending.label, 'Upgrade to Lifetime');
    });

    test('a Lifetime owner needs no recurring plan', () {
      final owner = _stripe('lifetime');
      for (final plan in [
        PremiumPlanPeriod.monthly,
        PremiumPlanPeriod.annual,
        PremiumPlanPeriod.threeMonth,
      ]) {
        final offer = _offer(owner, plan);
        expect(offer.status, PremiumPlanStatus.includedInLifetime);
        expect(offer.label, 'Included in Lifetime');
        expect(offer.enabled, isFalse);
      }
      final own = _offer(owner, PremiumPlanPeriod.lifetime);
      expect(own.isCurrent, isTrue);
      expect(own.renewal, isNull);
      expect(own.manage, isNull);
    });

    test('a member of another store is sent there, with no buy button', () {
      final apple = SubscriptionState(
        isSubscribed: true,
        provider: 'apple',
        productId: 'chessever_premium_monthly',
        expirationDate: _renews,
      );
      final current = _offer(apple, PremiumPlanPeriod.monthly);
      expect(current.isCurrent, isTrue);
      expect(current.note, "You're subscribed via App Store, manage it there.");
      expect(current.manage.toString(), kAppStoreManageSubscriptionsUrl);

      for (final plan in [
        PremiumPlanPeriod.annual,
        PremiumPlanPeriod.lifetime,
      ]) {
        final offer = _offer(apple, plan);
        expect(offer.status, PremiumPlanStatus.otherStore);
        expect(offer.label, 'Subscribed via App Store');
        expect(offer.enabled, isFalse);
      }

      final google = SubscriptionState(
        isSubscribed: true,
        provider: 'google',
        productId: 'premium_annual',
      );
      final other = _offer(google, PremiumPlanPeriod.monthly);
      expect(other.label, 'Subscribed via Google Play');
      expect(other.manage.toString(), kGooglePlayManageSubscriptionsUrl);

      // A web member seen from the Mac App Store edition.
      final web = premiumPlanOffer(
        subscription: _stripe('year'),
        plan: PremiumPlanPeriod.monthly,
        sellingStore: PremiumStore.appStore,
        buyLabel: 'Subscribe',
        now: _now,
        storeEdition: true,
      );
      expect(web.label, 'Subscribed elsewhere');
      expect(web.enabled, isFalse);
      // That edition never links to the website.
      expect(web.manage, isNull);
    });

    test('a claimed gift year never renews and has nothing to switch', () {
      final gift = _stripe('year', productId: '');
      final member = PremiumMembership.of(gift)!;
      expect(member.gift, isTrue);
      expect(member.willRenew, isFalse);
      final own = _offer(gift, PremiumPlanPeriod.annual);
      expect(own.isCurrent, isTrue);
      expect(own.renewal, 'Ends Jan 12, 2027');
      // No Stripe customer: the billing page would only show an error.
      for (final plan in PremiumPlanPeriod.values) {
        for (final selling in PremiumStore.values) {
          final offer = _offer(gift, plan, selling: selling);
          expect(offer.manage, isNull, reason: '$plan on $selling');
          expect(offer.note ?? '', isNot(contains('manage it there')));
        }
      }
      expect(
        _offer(_stripe('year'), PremiumPlanPeriod.annual).manage,
        isNotNull,
      );
      expect(
        _offer(gift, PremiumPlanPeriod.monthly).status,
        PremiumPlanStatus.afterCurrentPlan,
      );
      expect(
        _offer(gift, PremiumPlanPeriod.lifetime).status,
        PremiumPlanStatus.purchasable,
      );
    });

    test('a membership with no known plan marks nothing and sells nothing', () {
      // Offline grace: Premium is honoured with no live answer.
      final grace = SubscriptionState(isSubscribed: true);
      for (final plan in PremiumPlanPeriod.values) {
        final offer = _offer(grace, plan);
        expect(offer.status, PremiumPlanStatus.active);
        expect(offer.enabled, isFalse);
      }
    });

    test('periods read from store product ids', () {
      expect(
        PremiumPlanPeriod.fromProductId('mac_premium_monthly'),
        PremiumPlanPeriod.monthly,
      );
      expect(
        PremiumPlanPeriod.fromProductId('chessever_premium_annual'),
        PremiumPlanPeriod.annual,
      );
      expect(
        PremiumPlanPeriod.fromProductId('premium_yearly:p1y'),
        PremiumPlanPeriod.annual,
      );
      expect(
        PremiumPlanPeriod.fromProductId('premium_3_month'),
        PremiumPlanPeriod.threeMonth,
      );
      expect(
        PremiumPlanPeriod.fromProductId('rc_promo_premium_lifetime'),
        PremiumPlanPeriod.lifetime,
      );
      expect(PremiumPlanPeriod.fromProductId('prod_Stripe123'), isNull);
    });

    test('the entitlement carries the web plan interval', () {
      final snapshot = EntitlementSnapshot.fromJson(
        jsonDecode('''{
          "is_premium": true, "provider": "stripe", "interval": "year",
          "product_id": "prod_x", "expires_at": "2027-01-12T00:00:00Z"
        }''')
            as Map<String, dynamic>,
      );
      expect(snapshot.interval, 'year');
    });

    test('website checkout re-check refuses every duplicate', () {
      EntitlementSnapshot web(
        String interval, {
        bool renew = true,
        String id = 'prod_x',
      }) => EntitlementSnapshot(
        isActive: true,
        provider: 'stripe',
        interval: interval,
        willRenew: renew,
        productId: id,
      );
      const free = EntitlementSnapshot(isActive: false);
      expect(premiumCheckoutBlocked(free, 'month'), isFalse);
      expect(premiumCheckoutBlocked(free, 'lifetime'), isFalse);
      expect(premiumCheckoutBlocked(web('month'), 'month'), isTrue);
      expect(premiumCheckoutBlocked(web('month'), 'year'), isTrue);
      expect(premiumCheckoutBlocked(web('month'), 'lifetime'), isTrue);
      expect(
        premiumCheckoutBlocked(web('month', renew: false), 'lifetime'),
        isFalse,
      );
      expect(premiumCheckoutBlocked(web('year', id: ''), 'lifetime'), isFalse);
      expect(premiumCheckoutBlocked(web('lifetime'), 'lifetime'), isTrue);
      expect(
        premiumCheckoutBlocked(
          const EntitlementSnapshot(
            isActive: true,
            provider: 'apple',
            willRenew: false,
          ),
          'lifetime',
        ),
        isTrue,
      );
    });
  });

  group('chessever.com/premium', () {
    Future<_Checkout> show(
      WidgetTester tester,
      SubscriptionState state, {
      String? interval,
    }) async {
      final checkout = _Checkout();
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1440, 1200);
      addTearDown(tester.view.reset);
      addTearDown(() => tester.pump(const Duration(seconds: 1)));
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            // The paywall reads the stores' ratings over the network.
            storeRatingsProvider.overrideWith(
              (_) async => (ios: null, android: null),
            ),
            subscriptionProvider.overrideWith(
              (_) => SubscriptionNotifier.stub(state),
            ),
            lifetimeSeatsProvider.overrideWith((_) async => 91),
            sitePremiumCheckoutProvider.overrideWithValue(checkout),
            sitePremiumClockProvider.overrideWithValue(() => _now),
            sitePremiumPricesProvider.overrideWith(
              (_) async => SitePremiumPrices(DesktopPricing.prices[1]!),
            ),
          ],
          child: MaterialApp(
            home: Scaffold(
              backgroundColor: kBackgroundColor,
              body: SitePageView(
                document: kPremiumPage,
                onOpenLink: (_, _) async {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      return checkout;
    }

    Future<void> pick(WidgetTester tester, String plan) async {
      final chip = find.text(plan).first;
      await tester.ensureVisible(chip);
      await tester.pumpAndSettle();
      await tester.tap(chip);
      await tester.pumpAndSettle();
    }

    Future<void> press(WidgetTester tester, String label) async {
      final button = find.text(label).last;
      await tester.ensureVisible(button);
      await tester.pumpAndSettle();
      await tester.tap(button, warnIfMissed: false);
      await tester.pumpAndSettle();
    }

    testWidgets('a free reader still upgrades', (tester) async {
      final checkout = await show(tester, SubscriptionState());
      expect(find.text('Current plan'), findsNothing);
      await press(tester, 'Get Annual');
      expect(checkout.requests, hasLength(1));
    });

    testWidgets('an annual member sees Annual as their current plan', (
      tester,
    ) async {
      final checkout = await show(tester, _stripe('year'));
      // The member's plan is the one shown, badged on the selector,
      // and its button is grey and does nothing.
      expect(find.text('Current plan'), findsNWidgets(2));
      expect(find.text('Renews Jan 12, 2027'), findsOneWidget);
      expect(find.text('Manage subscription'), findsOneWidget);
      expect(find.byType(WebPremiumCheckoutButton), findsNothing);
      await press(tester, 'Current plan');
      expect(checkout.requests, isEmpty);

      await pick(tester, 'Monthly');
      expect(find.text('Switch to Monthly'), findsOneWidget);

      await pick(tester, 'Lifetime');
      expect(find.text('Upgrade to Lifetime'), findsOneWidget);
      expect(find.textContaining('Turn off renewal'), findsOneWidget);
      await press(tester, 'Upgrade to Lifetime');
      expect(checkout.requests, isEmpty);
    });

    testWidgets('a non-renewing member may upgrade to Lifetime', (
      tester,
    ) async {
      final checkout = await show(tester, _stripe('month', willRenew: false));
      expect(find.text('Ends Jan 12, 2027'), findsOneWidget);
      await pick(tester, 'Lifetime');
      checkout.member = EntitlementSnapshot(
        isActive: true,
        provider: 'stripe',
        interval: 'month',
        productId: 'prod_x',
      );
      await press(tester, 'Upgrade to Lifetime');
      expect(checkout.requests, hasLength(1));
      expect(jsonDecode(checkout.requests.single.body)['interval'], 'lifetime');
    });

    testWidgets('an App Store member is sent to the App Store', (tester) async {
      final checkout = await show(
        tester,
        SubscriptionState(
          isSubscribed: true,
          provider: 'apple',
          productId: 'chessever_premium_monthly',
          expirationDate: _renews,
        ),
      );
      expect(find.text('Current plan'), findsWidgets);
      expect(
        find.text("You're subscribed via App Store, manage it there."),
        findsOneWidget,
      );
      await pick(tester, 'Annual');
      expect(find.text('Subscribed via App Store'), findsOneWidget);
      await press(tester, 'Subscribed via App Store');
      await pick(tester, 'Lifetime');
      await press(tester, 'Subscribed via App Store');
      expect(checkout.requests, isEmpty);
    });

    testWidgets('a Lifetime owner sees every plan included', (tester) async {
      final checkout = await show(tester, _stripe('lifetime'));
      expect(find.text('Current plan'), findsWidgets);
      expect(find.text('Manage subscription'), findsNothing);
      await pick(tester, 'Monthly');
      expect(find.text('Included in Lifetime'), findsOneWidget);
      await press(tester, 'Included in Lifetime');
      await pick(tester, 'Annual');
      expect(find.text('Included in Lifetime'), findsOneWidget);
      expect(checkout.requests, isEmpty);
    });

    testWidgets('nothing is for sale while the membership loads', (
      tester,
    ) async {
      final checkout = await show(tester, SubscriptionState(isLoading: true));
      expect(find.text('Checking your plan…'), findsOneWidget);
      expect(find.byType(WebPremiumCheckoutButton), findsNothing);
      await press(tester, 'Checking your plan…');
      expect(checkout.requests, isEmpty);
    });
  });

  testWidgets('a feature gate never opens the paywall for a member', (
    tester,
  ) async {
    bool? admitted;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          // The paywall reads the stores' ratings over the network.
          storeRatingsProvider.overrideWith(
            (_) async => (ios: null, android: null),
          ),
          subscriptionProvider.overrideWith(
            (_) => SubscriptionNotifier.stub(_stripe('year')),
          ),
          desktopEntitlementProvider.overrideWithValue(
            const DesktopEntitlementSnapshot(
              accountId: 'member',
              generation: 1,
            ),
          ),
        ],
        child: MaterialApp(
          home: Builder(
            builder:
                (context) => TextButton(
                  onPressed: () async {
                    admitted = await showDesktopPremiumPaywall(context);
                  },
                  child: const Text('gate'),
                ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('gate'));
    await tester.pumpAndSettle();
    expect(admitted, isTrue);
    expect(find.byType(DesktopPaywallView), findsNothing);
  });
}

class _Checkout extends SitePremiumCheckout {
  @override
  String? get accountId => 'member-account';
  EntitlementSnapshot member = const EntitlementSnapshot(isActive: false);
  final requests = <http.Request>[];

  @override
  Future<EntitlementSnapshot> membership() async => member;
  @override
  Future<String> accessToken(String account) async => 'token';
  @override
  Future<http.Response> send(http.Request request) async {
    requests.add(request);
    return http.Response(
      jsonEncode({'url': 'https://checkout.stripe.com/c/pay/example'}),
      200,
    );
  }

  @override
  Future<bool> open(Uri uri) async => true;
}
