import 'dart:convert';

import 'package:chessever/desktop/services/billing/desktop_billing_service.dart';
import 'package:chessever/desktop/services/billing/premium_purchase.dart';
import 'package:chessever/desktop/services/billing/premium_trial.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

Session _session({bool anonymous = false}) =>
    Session.fromJson({
      'access_token': 'test-session',
      'token_type': 'bearer',
      'expires_at': 4102444800,
      'user': {
        'id': anonymous ? 'guest-fixture' : 'member-fixture',
        'aud': 'authenticated',
        'role': 'authenticated',
        'app_metadata': <String, Object>{},
        'user_metadata': <String, Object>{},
        'created_at': '2026-11-01T00:00:00Z',
        'is_anonymous': anonymous,
      },
    })!;

void main() {
  late MockClient client;
  late List<http.Request> requests;
  late List<bool> refreshes;
  late Future<http.Response> Function(http.Request) response;
  late Session? session;

  DesktopBillingService service({bool appStore = false, bool web = false}) =>
      DesktopBillingService.forTesting(
        client: client,
        activeSession: ({required forceRefresh}) async {
          refreshes.add(forceRefresh);
          return session;
        },
        baseUrl: 'https://example.invalid/functions/v1',
        appStore: appStore,
        web: web,
      );

  setUp(() {
    requests = [];
    refreshes = [];
    session = _session();
    response =
        (_) async => http.Response(
          jsonEncode({
            'url': 'https://checkout.stripe.com/c/pay/test-fixture',
            'trial_days': 0,
          }),
          200,
        );
    client = MockClient((request) {
      requests.add(request);
      return response(request);
    });
  });
  tearDown(() => client.close());

  test(
    'Stripe session creation does not grant Premium before server confirmation',
    () async {
      final billing = service(web: true);
      await billing.createCheckoutSession(tier: 1, interval: 'year');
      var paid = false;
      response = (req) async {
        expect(req.url.path, '/functions/v1/entitlement');
        return http.Response(
          jsonEncode({'is_premium': paid, 'provider': 'stripe'}),
          200,
        );
      };
      expect((await billing.currentEntitlement())!.isActive, isFalse);
      paid = true;
      expect(
        (await billing.currentEntitlement(forceSessionRefresh: true))!.isActive,
        isTrue,
      );
    },
  );

  for (final interval in ['month', 'year', 'lifetime']) {
    test('web $interval uses the website proxy with a web return', () async {
      final checkout = await service(
        web: true,
      ).createCheckoutSession(tier: 1, interval: interval);
      expect(requests.single.url.path, '/api/stripe-checkout');
      expect(requests.single.headers['authorization'], 'Bearer test-session');
      expect(jsonDecode(requests.single.body), {
        'return_to': 'web',
        'interval': interval,
      });
      expect(checkout.url, 'https://checkout.stripe.com/c/pay/test-fixture');
    });
  }

  test('sold-out Lifetime never opens a session', () async {
    response = (_) async => http.Response('{}', 409);
    await expectLater(
      service(web: true).createCheckoutSession(tier: 1, interval: 'lifetime'),
      throwsA(isA<DesktopCheckoutException>()),
    );
  });

  test('web guests cannot create a checkout session', () async {
    session = _session(anonymous: true);
    await expectLater(
      service(web: true).createCheckoutSession(tier: 1, interval: 'year'),
      throwsStateError,
    );
    expect(requests, isEmpty);
  });

  for (final interval in ['month', 'year']) {
    test('desktop $interval submits only the selected plan and tier', () async {
      final checkout = await service().createCheckoutSession(
        tier: 2,
        interval: interval,
      );
      expect(refreshes, [true]);
      expect(requests.single.method, 'POST');
      expect(requests.single.url.path, '/functions/v1/stripe-checkout');
      expect(requests.single.headers['authorization'], 'Bearer test-session');
      expect(jsonDecode(requests.single.body), {
        'tier': 2,
        'interval': interval,
        'return_to': 'desktop',
        ...DesktopBillingService.desktopReturnUrls(),
      });
      expect(checkout.url, 'https://checkout.stripe.com/c/pay/test-fixture');
      expect(checkout.authToken, 'test-session');
      expect(checkout.trialDays, 0);
    });
  }

  group('free trial', () {
    http.Response answer(Map<String, Object?> body, [int status = 200]) =>
        http.Response(jsonEncode(body), status);
    const offer = {'monthly_days': 3, 'annual_days': 7};

    test('is shown only when the server grants it to this account', () async {
      final cases = <Map<String, Object?>, bool>{
        {'trial_offer': offer, 'trial_available': true}: true,
        {'trial_offer': offer, 'trial_available': false}: false,
        // The server could not tell, is switched off, or is an older one.
        {'trial_offer': offer, 'trial_available': null}: false,
        {'trial_offer': null, 'trial_available': false}: false,
        {'trial_eligible': true, 'trial_days': 3}: false,
      };
      for (final MapEntry(key: body, value: shown) in cases.entries) {
        response = (_) async => answer(body);
        final trial = await service().fetchPremiumTrial(signedIn: true);
        expect(trial != null, shown, reason: '$body');
      }
      response = (_) async => answer({}, 503);
      expect(await service().fetchPremiumTrial(signedIn: true), isNull);
    });

    test('a visitor asks without an account and gets no promise', () async {
      session = null;
      response = (_) async => answer({'trial_offer': offer});
      final trial = await service().fetchPremiumTrial(signedIn: false);
      expect(requests.single.url.query, 'offer=1');
      expect(requests.single.headers.containsKey('authorization'), isFalse);
      expect([trial!.confirmed, trial.daysFor('lifetime')], [false, 0]);
    });

    test('checkout learns what was shown; a refusal opens nothing', () async {
      response =
          (_) async => answer({
            'url': 'https://checkout.stripe.com/c/pay/test-fixture',
            'trial_days': 7,
          });
      Future<DesktopCheckoutSession> buy() => service().createCheckoutSession(
        tier: 1,
        interval: 'year',
        trialDays: 7,
      );
      expect((await buy()).trialDays, 7);
      expect(
        (jsonDecode(requests.single.body) as Map)['expected_trial_days'],
        7,
      );
      // A server without the trial would bill today: its checkout stays shut.
      response =
          (_) async => answer({
            'url': 'https://checkout.stripe.com/c/pay/test-fixture',
            'trial_days': 0,
          });
      await expectLater(buy(), throwsA(isA<PremiumTrialRefused>()));
      response =
          (_) async => answer({
            'error': 'trial_unavailable',
            'message': 'Already used.',
          }, 409);
      await expectLater(
        buy(),
        throwsA(
          isA<PremiumTrialRefused>().having(
            (error) => error.message,
            'message',
            startsWith('Already used. You were not charged.'),
          ),
        ),
      );
    });

    test('names the first payment, its date and what follows', () {
      final now = DateTime(2026, 12, 23, 12);
      const mine = PremiumTrial(monthlyDays: 3, annualDays: 7, confirmed: true);
      const visitor = PremiumTrial(
        monthlyDays: 3,
        annualDays: 7,
        confirmed: false,
      );
      expect(mine.action('year', plan: 'Annual'), 'Start 7-day free trial');
      expect(
        mine.terms('year', first: 'A', regular: 'A', now: now),
        'Pay nothing today. Your card is charged A on December 30, then every '
        'year. Cancel in your account before December 30 and you pay nothing.',
      );
      expect(
        mine.terms('month', first: 'A', regular: 'B', now: now),
        contains('charged A on December 26, then B/month.'),
      );
      // A code left to type is never quoted as if it were applied.
      expect(
        mine.terms(
          'month',
          first: 'A',
          regular: 'B',
          now: now,
          codeToEnter: 'SALE',
        ),
        contains('charged A with the code SALE (B without it) on December 26'),
      );
      // The buyer's first trial is not "already used" because of a card.
      for (final reason in ['card_used', 'card_unreadable']) {
        expect(premiumTrialDeclinedMessage(reason), contains('card'));
      }
      expect(visitor.action('year', plan: 'Annual'), 'Continue with Annual');
      expect(visitor.lead('year'), contains('for new subscribers'));
      expect(
        visitor.terms('year', first: 'A', regular: 'A', now: now),
        isNot(contains('December')),
      );
    });
  });

  test('a changed price fails checkout without retrying', () async {
    response =
        (_) async => http.Response(
          jsonEncode({
            'error': 'pricing_changed',
            'message': 'Review the updated terms.',
          }),
          409,
        );
    await expectLater(
      service().createCheckoutSession(tier: 1, interval: 'month'),
      throwsA(
        isA<DesktopCheckoutException>().having(
          (error) => error.message,
          'message',
          'Review the updated terms.',
        ),
      ),
    );
    expect(requests, hasLength(1));
  });

  test('desktop checkout requires a signed-in member', () async {
    for (final viewer in [null, _session(anonymous: true)]) {
      session = viewer;
      await expectLater(
        service().createCheckoutSession(tier: 1, interval: 'month'),
        throwsStateError,
      );
    }
    expect(requests, isEmpty);
  });

  test('Mac App Store never starts Stripe checkout', () async {
    await expectLater(
      service(appStore: true).createCheckoutSession(tier: 1, interval: 'month'),
      throwsStateError,
    );
    expect(refreshes, isEmpty);
    expect(requests, isEmpty);
  });

  group('a purchase followed to its welcome', () {
    var now = DateTime(2026, 12, 23, 12);
    late PremiumPurchases purchases;
    const session = DesktopCheckoutSession(
      url: 'https://checkout.stripe.com/c/pay/example',
      trialDays: 0,
      authToken: 'example',
    );
    setUp(() {
      now = DateTime(2026, 12, 23, 12);
      purchases = PremiumPurchases(now: () => now);
    });

    test('opening checkout again never creates a second one', () {
      purchases.checkoutOpened('member', 'year', session);
      expect(purchases.openCheckout('member', 'year'), same(session));
      // Another plan or account needs its own, and is told about the first.
      expect(purchases.openCheckout('member', 'month'), isNull);
      expect(purchases.hasOtherCheckout('member', 'month'), isTrue);
      expect(purchases.openCheckout('someone-else', 'year'), isNull);
      // Stripe has closed it by then.
      now = now.add(const Duration(hours: 21));
      expect(purchases.openCheckout('member', 'year'), isNull);
      expect(purchases.hasOtherCheckout('member', 'month'), isFalse);
    });

    test('is welcomed once, for the account that paid', () {
      purchases.begin('member');
      expect(purchases.complete('someone-else'), isNull);
      expect(purchases.complete('member'), isNotNull);
      expect(purchases.complete('member'), isNull);
      expect(purchases.complete(null), isNull);
    });
  });

  test('a desktop buyer returns to a page that opens the app', () async {
    await service().createCheckoutSession(tier: 1, interval: 'year');
    final body = jsonDecode(requests.single.body) as Map;
    // A development build has its own link and no page.
    expect(
      body['success_url'],
      'chessever-development://billing/success'
      '?session_id={CHECKOUT_SESSION_ID}',
    );
    final release = DesktopBillingService.desktopReturnUrls(release: true);
    // Stripe only fills in the braces when they are not encoded.
    expect(
      release['success_url'],
      'https://chessever.com/thank-you'
      '?session_id={CHECKOUT_SESSION_ID}&return_to=app',
    );
    expect(Uri.parse(release['cancel_url']!).queryParameters, {
      'canceled': '1',
      'return_to': 'app',
    });
  });
}
