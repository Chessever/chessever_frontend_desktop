import 'dart:convert';

import 'package:chessever/desktop/services/billing/desktop_billing_service.dart';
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
      });
      expect(checkout.url, 'https://checkout.stripe.com/c/pay/test-fixture');
      expect(checkout.authToken, 'test-session');
      expect(checkout.trialDays, 0);
    });
  }

  for (final trialDays in [0, 7]) {
    test('legacy promotions are ignored with $trialDays trial days', () async {
      final billing = service();
      response =
          (request) async => http.Response(
            jsonEncode({
              'intro_offer': {'eligible': true, 'interval': 'month'},
              if (request.method == 'GET')
                'trial_eligible': trialDays > 0
              else ...{
                'url': 'https://checkout.stripe.com/c/pay/test-fixture',
                'trial_days': trialDays,
              },
            }),
            200,
          );
      expect(await billing.fetchTrialEligibility(), trialDays > 0);
      final checkout = await billing.createCheckoutSession(
        tier: 1,
        interval: 'month',
      );
      expect(refreshes, [false, true]);
      expect(requests.map((request) => request.method), ['GET', 'POST']);
      expect(requests.first.url.query, isEmpty);
      expect(jsonDecode(requests.last.body), {
        'tier': 1,
        'interval': 'month',
        'return_to': 'desktop',
      });
      expect(checkout.trialDays, trialDays);
    });
  }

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
}
