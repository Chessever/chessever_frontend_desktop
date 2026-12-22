import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:chessever/desktop/services/billing/desktop_billing_service.dart';
import 'package:chessever/desktop/services/billing/desktop_pricing.dart';
import 'package:chessever/desktop/services/billing/site_premium_checkout.dart';
import 'package:chessever/desktop/site_pages/content/premium.dart';
import 'package:chessever/desktop/site_pages/site_page_view.dart';
import 'package:chessever/desktop/site_pages/widgets/lifetime_seat_board.dart';
import 'package:chessever/desktop/site_pages/widgets/site_premium_hero.dart';
import 'package:chessever/desktop/site_pages/widgets/site_premium_plans.dart';
import 'package:chessever/desktop/site_pages/widgets/site_premium_prices.dart';
import 'package:chessever/desktop/services/store_ratings.dart';
import 'package:chessever/desktop/shell/compact_web_layout.dart';
import 'package:chessever/desktop/widgets/paywall/premium_showcase.dart';
import 'package:chessever/desktop/widgets/paywall/web_premium_paywall.dart';
import 'package:chessever/revenue_cat_service/subscribe_state.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:chessever/web/premium_attribution.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:http/http.dart' as http;
import 'package:intl/intl.dart' show DateFormat;

import 'support/phone_screenshots.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    await loadPhoneFonts();
    await loadPremiumSerif();
  });
  Future<List<Uri>> show(
    WidgetTester tester,
    Size size, {
    DateTime Function()? time,
    SitePremiumCheckout? checkout,
    Future<int> Function()? inventory,
    int tier = 1,
    bool fail = false,
    double textSize = 1,
    Future<SitePremiumPrices> Function()? load,
    bool saleApplied = false,
    StoreRatings ratings = (ios: null, android: null),
    ValueNotifier<bool>? visible,
  }) async {
    final opened = <Uri>[];
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    addTearDown(tester.view.reset);
    addTearDown(() => tester.pump(const Duration(seconds: 1)));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          subscriptionProvider.overrideWith(
            (_) => SubscriptionNotifier.stub(SubscriptionState()),
          ),
          lifetimeSeatsProvider.overrideWith(
            (_) async => inventory == null ? 91 : await inventory(),
          ),
          storeRatingsProvider.overrideWith((_) async => ratings),
          saleAppliedAtCheckoutProvider.overrideWithValue(saleApplied),
          if (checkout != null)
            sitePremiumCheckoutProvider.overrideWithValue(checkout),
          sitePremiumClockProvider.overrideWithValue(
            time ?? () => DateTime.utc(2026, 12, 15),
          ),
          sitePremiumPricesProvider.overrideWith((_) async {
            if (load != null) return load();
            if (fail) throw const FormatException();
            return SitePremiumPrices(DesktopPricing.prices[tier]!);
          }),
        ],
        child: RepaintBoundary(
          key: phoneShotKey,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            home: Scaffold(
              backgroundColor: kBackgroundColor,
              body: MediaQuery(
                data: MediaQueryData(
                  size: size,
                  textScaler: TextScaler.linear(textSize),
                ),
                child: ValueListenableBuilder<bool>(
                  valueListenable: visible ?? ValueNotifier(true),
                  builder:
                      (_, enabled, child) =>
                          TickerMode(enabled: enabled, child: child!),
                  child: CompactWebLayout(
                    enabled: size.width < 700,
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

  Future<void> buy(WidgetTester tester) async {
    final action = find.byType(WebPremiumCheckoutButton);
    await tester.ensureVisible(action);
    await tester.pumpAndSettle();
    await tester.tap(action);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  }

  testWidgets('founding seat count and description follow the plan surface', (
    tester,
  ) async {
    for (final theme in [AppTheme.darkTheme, AppTheme.lightTheme]) {
      await tester.pumpWidget(
        MaterialApp(
          theme: theme,
          themeAnimationDuration: Duration.zero,
          home: const Scaffold(body: LifetimeSeatBoard(remaining: 17)),
        ),
      );
      await tester.pump();
      final scope = find.byType(LifetimeSeatBoard);
      final colors = tester.element(scope).chessColors;
      final number = tester.widget<Text>(
        find.descendant(of: scope, matching: find.textContaining('17')),
      );
      final fragment = (number.textSpan! as TextSpan).children!.first;
      expect(fragment.style!.color, colors.foreground);
      final caption = tester.widget<Text>(find.text('Founding seats'));
      for (final ink in [caption.style!.color!, number.style!.color!]) {
        final f = colors.panel.computeLuminance() + .05;
        final i = ink.computeLuminance() + .05;
        expect(i > f ? i / f : f / i, greaterThanOrEqualTo(4.5));
      }
    }
  });

  testWidgets('Sold-out Lifetime seats disable only that purchase', (t) async {
    final checkout = _Checkout();
    await show(
      t,
      const Size(390, 760),
      inventory: () async => 0,
      checkout: checkout,
    );
    expect(find.text('Sold out'), findsOneWidget);
    await tap(t, 'Lifetime');
    expect(
      find.bySemanticsLabel('0 of 100 founding seats left'),
      findsOneWidget,
    );
    await tap(t, 'Lifetime sold out');
    expect(checkout.requests, isEmpty);
    await tap(t, 'Monthly');
    expect(find.byType(LifetimeSeatBoard), findsNothing);
    await buy(t);
    expect(checkout.requests, hasLength(1));
  });

  testWidgets('Missing inventory shows no invented seats and retry recovers', (
    t,
  ) async {
    var attempts = 0;
    await show(
      t,
      const Size(320, 760),
      textSize: 1.4,
      inventory: () async {
        if (++attempts == 1) throw const FormatException();
        return 100;
      },
    );
    await tap(t, 'Lifetime');
    expect(find.text('Seat count unavailable'), findsOneWidget);
    expect(find.byType(LifetimeSeatBoard), findsNothing);
    await tap(t, 'Retry');
    expect(find.text('100 left'), findsOneWidget);
    expect(
      t.widget<LifetimeSeatBoard>(find.byType(LifetimeSeatBoard)).remaining,
      100,
    );
  });

  const plans = {'year': 'Annual', 'month': 'Monthly', 'lifetime': 'Lifetime'};
  for (final plan in plans.entries) {
    final action =
        plan.key == 'lifetime'
            ? r'Get Lifetime for $499.99'
            : 'Get ${plan.value}';

    testWidgets('Guest ${plan.key} opens in-app sign-in, dismiss keeps plan', (
      t,
    ) async {
      final checkout = _Checkout()..accountId = null;
      final opened = await show(t, const Size(390, 760), checkout: checkout);
      await tap(t, plan.value);
      expect(find.text(action), findsOneWidget);
      await t.ensureVisible(find.text(action));
      await t.pumpAndSettle();
      await shot(t, '390-${plan.key}-cta');
      await buy(t);
      expect(find.text('Sign in to upgrade'), findsOneWidget);
      expect(find.textContaining('the ${plan.value} plan'), findsOneWidget);
      await shot(t, '390-${plan.key}-signin');
      await tap(t, 'Not now');
      expect(find.text('Sign in to upgrade'), findsNothing);
      expect(find.text(action).hitTestable(), findsOneWidget);
      expect(opened, isEmpty);
      expect(checkout.requests, isEmpty);
      expect(checkout.opened, isEmpty);
    });

    testWidgets(
      'Web ${plan.key} opens only verified Stripe URL with selected interval',
      (t) async {
        final checkout = _Checkout();
        final opened = await show(t, const Size(1240, 880), checkout: checkout);
        await tap(t, plan.value);
        expect(checkout.requests, isEmpty);
        expect(find.text(action), findsOneWidget);
        await buy(t);
        expect(opened, isEmpty);
        final request = checkout.requests.single;
        expect(request.method, 'POST');
        expect(
          request.url.toString(),
          'https://chessever.com/api/stripe-checkout',
        );
        expect(request.followRedirects, isFalse);
        expect(request.headers['authorization'], 'Bearer example');
        // Dec 15 is inside the holiday sale: monthly and annual ask
        // checkout for HOLIDAYS27, Lifetime never does.
        expect(jsonDecode(request.body), {
          'interval': plan.key,
          'return_to': 'web',
          'currency': 'usd',
          'cancel_url': 'https://chessever.com/premium',
          if (plan.key != 'lifetime') 'promo_code': 'holidays27',
        });
        expect(checkout.opened.single.toString(), _Checkout.destination);
      },
    );
  }

  testWidgets('After the sale, checkout carries no campaign code', (t) async {
    final checkout = _Checkout();
    await show(
      t,
      const Size(1240, 880),
      checkout: checkout,
      time: () => DateTime.utc(2027, 1, 2),
    );
    await buy(t);
    expect(
      (jsonDecode(checkout.requests.single.body) as Map).containsKey(
        'promo_code',
      ),
      isFalse,
    );
    expect(checkout.opened, hasLength(1));
  });

  testWidgets('Guest Upgrade from a wide page does not open the old site', (
    t,
  ) async {
    final checkout = _Checkout()..accountId = null;
    final opened = await show(t, const Size(1440, 900), checkout: checkout);
    await buy(t);
    expect(find.text('Sign in to upgrade'), findsOneWidget);
    await tap(t, 'Not now');
    expect(opened, isEmpty);
    expect(checkout.requests, isEmpty);
  });

  testWidgets('Account with Premium cannot start a duplicate purchase', (
    t,
  ) async {
    final checkout = _Checkout()..active = true;
    await show(t, const Size(390, 760), checkout: checkout);
    await buy(t);
    expect(find.textContaining('already have Premium'), findsOneWidget);
    expect(checkout.requests, isEmpty);
    expect(checkout.opened, isEmpty);
  });

  testWidgets('Two taps start one checkout and stale account cannot navigate', (
    t,
  ) async {
    final checkout = _Checkout()..pending = Completer<void>();
    await show(t, const Size(390, 760), checkout: checkout);
    final action = find.byType(WebPremiumCheckoutButton);
    await t.ensureVisible(action);
    await t.pumpAndSettle();
    await t.tap(action);
    await t.tap(action);
    await t.pumpAndSettle();
    expect(checkout.requests, hasLength(1));
    expect(find.text('Opening checkout…'), findsOneWidget);
    checkout.accountId = 'someone-else';
    checkout.pending!.complete();
    await t.pumpAndSettle();
    expect(checkout.opened, isEmpty);
    expect(find.textContaining('account changed'), findsOneWidget);
  });

  testWidgets('Leaving the page while checkout opens says nothing', (t) async {
    final checkout = _Checkout()..pending = Completer<void>();
    final shown = ValueNotifier(true);
    addTearDown(shown.dispose);
    await show(t, const Size(390, 760), checkout: checkout, visible: shown);
    final action = find.byType(WebPremiumCheckoutButton);
    await t.ensureVisible(action);
    await t.pumpAndSettle();
    await t.tap(action);
    await t.pump();
    // Another tab of the app comes to the front.
    shown.value = false;
    await t.pump();
    checkout.pending!.complete();
    await t.pump();
    shown.value = true;
    await t.pumpAndSettle();
    expect(checkout.opened, isEmpty);
    expect(find.textContaining('account changed'), findsNothing);
    expect(find.textContaining('Could not open'), findsNothing);
    // The same button works again.
    await buy(t);
    expect(checkout.opened, hasLength(1));
  });

  testWidgets('A changed account is still refused after leaving the page', (
    t,
  ) async {
    final checkout = _Checkout()..pending = Completer<void>();
    final shown = ValueNotifier(true);
    addTearDown(shown.dispose);
    await show(t, const Size(390, 760), checkout: checkout, visible: shown);
    final action = find.byType(WebPremiumCheckoutButton);
    await t.ensureVisible(action);
    await t.pumpAndSettle();
    await t.tap(action);
    await t.pump();
    shown.value = false;
    checkout.accountId = 'someone-else';
    await t.pump();
    checkout.pending!.complete();
    await t.pump();
    shown.value = true;
    await t.pumpAndSettle();
    expect(checkout.opened, isEmpty);
    expect(find.textContaining('account changed'), findsOneWidget);
  });

  testWidgets('A plan picked in the paywall is selected on an open page', (
    t,
  ) async {
    await show(t, const Size(1240, 880), checkout: _Checkout());
    expect(find.textContaining('Get Annual'), findsOneWidget);
    final requests = ProviderScope.containerOf(
      t.element(find.byType(SitePremiumPlans)),
    ).read(requestedPremiumPlanProvider.notifier);
    requests.state = 'month';
    await t.pumpAndSettle();
    expect(find.textContaining('Get Monthly'), findsOneWidget);
    expect(requests.state, isNull);
    // The reader's own choice stands, and the same request works again.
    await tap(t, 'Annual');
    expect(find.textContaining('Get Annual'), findsOneWidget);
    requests.state = 'month';
    await t.pumpAndSettle();
    expect(find.textContaining('Get Monthly'), findsOneWidget);
  });

  testWidgets('Failed or untrusted checkout stays in the app and can retry', (
    t,
  ) async {
    final checkout =
        _Checkout()..url = 'https://checkout.stripe.com.example.org/other';
    final opened = await show(t, const Size(390, 760), checkout: checkout);
    await buy(t);
    expect(find.textContaining('Could not open checkout'), findsOneWidget);
    expect(checkout.opened, isEmpty);
    await tap(t, 'Lifetime');
    checkout.status = 409;
    await buy(t);
    expect(find.textContaining('sold out'), findsOneWidget);
    expect(checkout.opened, isEmpty);
    checkout.status = 503;
    await buy(t);
    expect(find.textContaining('Could not check Lifetime'), findsOneWidget);
    expect(checkout.opened, isEmpty);
    checkout.status = 200;
    checkout.url = _Checkout.destination;
    await buy(t);
    expect(checkout.opened, hasLength(1));
    expect(opened, isEmpty);
  });

  test('a refused partner code is dropped for that plan only', () async {
    final stored = {
      'chessever_web_promo_code': jsonEncode({
        'code': 'rook-expired',
        'captured_at': '2026-12-10T00:00:00.000Z',
      }),
      'chessever_web_affiliate_attribution': jsonEncode({
        'affiliate_code': 'rook',
        'af_status': 'Non-organic',
        'captured_at': '2026-12-10T00:00:00.000Z',
        'af_sub2': 'rook-expired',
      }),
    };
    PremiumAttribution attribution() => PremiumAttribution.fromStorage(
      read: (key) => stored[key],
      write: (_, _) {},
      now: DateTime.utc(2026, 12, 15),
    );
    final checkout = _Checkout();
    Future<Uri> create(String interval) => checkout.create(
      account: 'example-account',
      interval: interval,
      attribution: attribution(),
      stillHere: () => true,
      saleCode: 'HOLIDAYS27',
    );
    Map<String, dynamic> sent() =>
        jsonDecode(checkout.requests.last.body) as Map<String, dynamic>;

    checkout
      ..status = 400
      ..reply = {
        'error': 'invalid_promo_code',
        'message': 'Discount code has expired',
        'reason': 'expired',
      };
    await expectLater(
      create('year'),
      throwsA(
        isA<PremiumCheckoutProblem>().having(
          (problem) => problem.message,
          'message',
          contains('partner code is not valid for this plan'),
        ),
      ),
    );
    expect(sent()['promo_code'], 'rook-expired');

    checkout
      ..status = 200
      ..reply = null;
    expect(await create('year'), Uri.parse(_Checkout.destination));
    // The running sale takes the code's place; the partner stays credited.
    expect(sent()['promo_code'], 'holidays27');
    expect(sent()['affiliate_attribution'], containsPair('af_sub1', 'rook'));
    expect(sent()['affiliate_attribution'], isNot(contains('af_sub2')));

    // The code may still cover the other plan.
    await create('month');
    expect(sent()['promo_code'], 'rook-expired');

    // Any other failure keeps the code.
    checkout.status = 500;
    await expectLater(
      create('month'),
      throwsA(same(PremiumCheckoutProblem.unavailable)),
    );
    checkout.status = 200;
    await create('month');
    expect(sent()['promo_code'], 'rook-expired');
  });

  for (final size in [
    const Size(1440, 940),
    const Size(1036, 850),
    const Size(800, 1100),
    const Size(390, 760),
    const Size(320, 568),
    const Size(740, 360),
  ]) {
    testWidgets('Premium comparison fits the workspace at $size', (t) async {
      final links = await show(t, size);
      expect(find.text(r'$72.99'), findsOneWidget);
      expect(find.text(r'first year · $6.08 a month'), findsOneWidget);
      expect(find.text(r'Then $99.99/year. Cancel anytime.'), findsOneWidget);
      expect(find.byType(SitePremiumWinterHero), findsOneWidget);
      expect(find.byType(PremiumSaleCode), findsOneWidget);
      // Every benefit of the plan is on the page, once.
      expect(find.byType(PremiumBenefitCard), findsNWidgets(6));
      final width = size.width.toInt();
      await shot(t, '$width-annual');
      await tap(t, 'Monthly');
      expect(find.text(r'$8.02'), findsOneWidget);
      await shot(t, '$width-monthly');
      await tap(t, 'Lifetime');
      expect(find.text(r'$499.99'), findsOneWidget);
      expect(find.text('Lifetime is not in the sale'), findsOneWidget);
      expect(find.byType(PremiumSaleCode), findsNothing);
      expect(find.textContaining('27% off'), findsNothing);
      expect(find.text('91 left'), findsOneWidget);
      expect(find.text('Founding seats'), findsOneWidget);
      expect(
        t.widget<LifetimeSeatBoard>(find.byType(LifetimeSeatBoard)).remaining,
        91,
      );
      await Scrollable.ensureVisible(
        t.element(find.text('Lifetime').first),
        alignment: 0.07,
      );
      await t.pumpAndSettle();
      await shot(t, '$width-lifetime');
      expect(links, isEmpty);
      await buy(t);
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
          find.textContaining('best year of chess').hitTestable(),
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
      expect(find.text(r'$23.35'), findsOneWidget);
      expect(find.textContaining(r'$1.95 a month'), findsOneWidget);
      await tap(t, 'Give a year as a gift');
      await tap(t, 'Monthly');
      await buy(t);
      expect(links.first.path, '/gift');
      expect(links.last.path, '/premium');
      expect(links.last.queryParameters['interval'], 'month');
    },
  );
  testWidgets('Once checkout applies the sale, no code is asked for', (
    t,
  ) async {
    await show(t, const Size(1200, 870), saleApplied: true);
    expect(find.byType(PremiumSaleCode), findsNothing);
    expect(find.text(r'Get Annual for $72.99'), findsOneWidget);
    await tap(t, 'Lifetime');
    expect(find.text(r'Get Lifetime for $499.99'), findsOneWidget);
  });

  testWidgets('A long-lived page removes the offer when the sale ends', (
    t,
  ) async {
    var now = DateTime.utc(2027, 1, 1, 5, 58, 59);
    await show(t, const Size(1090, 900), time: () => now);
    expect(find.byType(PremiumSaleCode), findsOneWidget);
    expect(find.byType(SitePremiumWinterHero), findsOneWidget);
    final local = now.add(const Duration(seconds: 1)).toLocal();
    final day = DateFormat('MMMM d', 'en_US').format(local);
    expect(find.text('27% off until $day'), findsOneWidget);
    expect(find.text('Last day'), findsOneWidget);
    now = now.add(const Duration(seconds: 2));
    await t.pump(const Duration(seconds: 2));
    expect(find.byType(PremiumSaleCode), findsNothing);
    expect(find.byType(SitePremiumWinterHero), findsNothing);
    expect(find.byType(SitePremiumHero), findsOneWidget);
    expect(find.textContaining('27% off'), findsNothing);
    expect(find.text(r'Get Annual for $99.99'), findsOneWidget);
    expect(find.text(r'a year · $8.33 a month'), findsOneWidget);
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
      expect(find.byType(PremiumSaleCode), findsNothing);
      expect(
        find.textContaining('Couldn’t load your local price'),
        findsOneWidget,
      );
      expect(find.text('Retry'), findsOneWidget);
      expect(find.textContaining('exact price before you pay'), findsOneWidget);
      expect(find.textContaining(r'$'), findsNothing);
      expect(find.byType(SitePremiumWinterHero), findsNothing);
    },
  );

  group('Regional price lookup failures', () {
    Future<SitePremiumPrices> Function() flaky(
      List<bool> outcomes,
      List<int> calls,
    ) => () async {
      final ok = outcomes[calls.length.clamp(0, outcomes.length - 1)];
      calls.add(calls.length);
      if (!ok) throw StateError('Regional prices unavailable (403).');
      return SitePremiumPrices(DesktopPricing.prices[3]!);
    };

    testWidgets('Upgrade continues to checkout without a quote', (t) async {
      final calls = <int>[];
      final checkout = _Checkout();
      final links = await show(
        t,
        const Size(1240, 880),
        checkout: checkout,
        load: flaky([false], calls),
      );
      expect(
        find.textContaining('Couldn’t load your local price'),
        findsOneWidget,
      );
      expect(find.textContaining(r'$'), findsNothing);
      await buy(t);
      expect(
        find.textContaining('Checking local prices. Try again'),
        findsNothing,
      );
      expect(jsonDecode(checkout.requests.single.body)['interval'], 'year');
      expect(checkout.opened.single.toString(), _Checkout.destination);
      expect(links, isEmpty);
      // Upgrade also asked for the price again.
      expect(calls.length, greaterThanOrEqualTo(2));
    });

    testWidgets('Retry loads the price and the holiday offer', (t) async {
      final calls = <int>[];
      await show(t, const Size(1240, 880), load: flaky([false, true], calls));
      expect(find.text(r'$23.35'), findsNothing);
      await tap(t, 'Retry');
      expect(calls, hasLength(2));
      expect(find.text(r'$23.35'), findsOneWidget);
      expect(find.byType(PremiumSaleCode), findsOneWidget);
      expect(find.text('Retry'), findsNothing);
    });

    testWidgets('A failed lookup retries by itself with backoff', (t) async {
      final calls = <int>[];
      await show(
        t,
        const Size(1240, 880),
        load: flaky([false, false, true], calls),
      );
      expect(calls, hasLength(1));
      await t.pump(sitePremiumPriceBackoff(0));
      await t.pump();
      expect(calls, hasLength(2));
      await t.pump(sitePremiumPriceBackoff(0));
      await t.pump();
      expect(calls, hasLength(2), reason: 'the second wait is longer');
      await t.pump(sitePremiumPriceBackoff(1) - sitePremiumPriceBackoff(0));
      await t.pump();
      expect(calls, hasLength(3));
      expect(find.text(r'$23.35'), findsOneWidget);
      expect(sitePremiumPriceBackoff(9), const Duration(minutes: 2));
    });

    testWidgets('Returning to the tab retries at once', (t) async {
      final calls = <int>[];
      await show(t, const Size(1240, 880), load: flaky([false, true], calls));
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      await t.pump();
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await t.pump();
      await t.pump();
      expect(calls, hasLength(2));
      expect(find.text(r'$23.35'), findsOneWidget);
    });

    testWidgets('A slow lookup reads as loading, not as a failure', (t) async {
      final pending = Completer<SitePremiumPrices>();
      final checkout = _Checkout();
      await show(
        t,
        const Size(1240, 880),
        checkout: checkout,
        load: () => pending.future,
      );
      expect(find.text('Checking local prices…'), findsOneWidget);
      expect(find.text('Retry'), findsNothing);
      await buy(t);
      expect(checkout.opened, hasLength(1));
      pending.complete(SitePremiumPrices(DesktopPricing.prices[3]!));
      await t.pumpAndSettle();
      expect(find.text(r'$23.35'), findsOneWidget);
    });

    testWidgets(
      'Remounting during startup handoff reuses in-flight price and seat loads without cancelling',
      (t) async {
        t.view.devicePixelRatio = 1;
        t.view.physicalSize = const Size(1240, 880);
        addTearDown(t.view.reset);

        var priceCalls = 0;
        var seatCalls = 0;
        final pendingPrice = Completer<SitePremiumPrices>();
        final pendingSeats = Completer<int>();
        final showPlans = ValueNotifier<bool>(true);
        addTearDown(showPlans.dispose);

        await t.pumpWidget(
          ProviderScope(
            overrides: [
              sitePremiumClockProvider.overrideWithValue(
                () => DateTime.utc(2026, 12, 15),
              ),
              sitePremiumPricesProvider.overrideWith((_) {
                priceCalls++;
                return pendingPrice.future;
              }),
              lifetimeSeatsProvider.overrideWith((_) {
                seatCalls++;
                return pendingSeats.future;
              }),
            ],
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              home: Scaffold(
                backgroundColor: kBackgroundColor,
                body: ValueListenableBuilder<bool>(
                  valueListenable: showPlans,
                  builder:
                      (_, visible, _) =>
                          visible
                              ? SitePageView(
                                document: kPremiumPage,
                                onOpenLink: (_, _) async {},
                              )
                              : const SizedBox.shrink(),
                ),
              ),
            ),
          ),
        );
        await t.pump();
        expect(priceCalls, 1);
        expect(seatCalls, 1);

        // Simulate preview gate unmounting and workspace shell mounting.
        showPlans.value = false;
        await t.pump();
        showPlans.value = true;
        await t.pump();

        // Resuming the app while seat inventory is still loading must not cancel it.
        t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
        await t.pump();

        expect(priceCalls, 1);
        expect(seatCalls, 1);

        pendingPrice.complete(SitePremiumPrices(DesktopPricing.prices[1]!));
        pendingSeats.complete(91);
        await t.pumpAndSettle();
        expect(find.text(r'$72.99'), findsOneWidget);
        expect(find.text('91 left'), findsOneWidget);
      },
    );
  });
}

class _Checkout extends SitePremiumCheckout {
  static const destination = 'https://checkout.stripe.com/c/pay/example';
  @override
  String? accountId = 'example-account';
  bool active = false;
  int status = 200;
  String url = destination;
  Map<String, Object?>? reply;
  Completer<void>? pending;
  final requests = <http.Request>[];
  final opened = <Uri>[];

  @override
  Future<EntitlementSnapshot> membership() async =>
      EntitlementSnapshot(isActive: active);
  @override
  Future<String> accessToken(String account) async => 'example';
  @override
  Future<http.Response> send(http.Request request) async {
    requests.add(request);
    await pending?.future;
    return http.Response(jsonEncode(reply ?? {'url': url}), status);
  }

  @override
  Future<bool> open(Uri uri) async {
    opened.add(uri);
    return true;
  }
}
