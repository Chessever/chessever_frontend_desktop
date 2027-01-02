import 'dart:convert';

import 'package:chessever/desktop/services/billing/collection_checkout_return.dart';
import 'package:chessever/desktop/services/billing/collection_purchase_client.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

Session _session({bool anonymous = false}) =>
    Session.fromJson({
      'access_token': 'member-token',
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

const _sessionId = 'cs_test_a1B2c3D4e5F6g7H8';

void main() {
  late List<http.Request> requests;
  late Future<http.Response> Function(http.Request) respond;
  late Session? session;

  CollectionPurchaseClient client({String channel = 'stripe'}) =>
      CollectionPurchaseClient(
        client: MockClient((request) {
          requests.add(request);
          return respond(request);
        }),
        activeSession: ({required forceRefresh}) async => session,
        baseUrl: 'https://example.invalid/functions/v1/',
        channel: channel,
      );

  Map<String, dynamic> body(http.Request request) =>
      jsonDecode(request.body) as Map<String, dynamic>;

  setUp(() {
    requests = [];
    session = _session();
    respond = (_) async => http.Response('{}', 200);
  });


  group('the Checkout host check', () {
    test('only https://checkout.stripe.com passes', () {
      expect(
        isStripeCheckoutUrl('https://checkout.stripe.com/c/pay/cs_test_x'),
        isTrue,
      );
      for (final url in [
        'http://checkout.stripe.com/c/pay/cs_test_x',
        'https://checkout.stripe.com.evil.test/c/pay',
        'https://evil.test/checkout.stripe.com',
        'https://user@checkout.stripe.com/c/pay',
        'https://checkout.stripe.com:8443/c/pay',
        'javascript:alert(1)',
        '',
      ]) {
        expect(isStripeCheckoutUrl(url), isFalse, reason: url);
      }
    });

    test('a checkout answer with any other page never leaves the client', () {
      respond =
          (_) async => http.Response(
            jsonEncode({
              'url': 'https://pay.example.test/c/pay',
              'session_id': _sessionId,
            }),
            200,
          );
      expect(
        client().checkout('tal-games', returnTo: 'desktop'),
        throwsA(
          isA<CollectionPurchaseException>().having(
            (e) => e.code,
            'code',
            'invalid_checkout',
          ),
        ),
      );
    });
  });

  test('checkout posts the slug and return_to with the bearer', () async {
    respond =
        (_) async => http.Response(
          jsonEncode({
            'url': 'https://checkout.stripe.com/c/pay/$_sessionId',
            'session_id': _sessionId,
          }),
          200,
        );
    final checkout = await client().checkout(
      'tal-games',
      returnTo: 'desktop-dev',
    );
    expect(checkout.sessionId, _sessionId);
    final request = requests.single;
    expect(request.method, 'POST');
    expect(
      request.url.toString(),
      'https://example.invalid/functions/v1/collection-purchase',
    );
    expect(request.headers['authorization'], 'Bearer member-token');
    expect(body(request), {
      'action': 'checkout',
      'collection': 'tal-games',
      'return_to': 'desktop-dev',
    });
  });

  test('an unknown return_to is refused before any request', () {
    expect(
      () => client().checkout('tal-games', returnTo: 'chessever://x'),
      throwsArgumentError,
    );
    expect(requests, isEmpty);
  });

  test('a refusal carries the function code', () async {
    respond =
        (_) async => http.Response(jsonEncode({'code': 'already_owned'}), 409);
    await expectLater(
      client().checkout('tal-games', returnTo: 'web'),
      throwsA(
        isA<CollectionPurchaseException>()
            .having((e) => e.alreadyOwned, 'alreadyOwned', isTrue)
            .having((e) => e.statusCode, 'statusCode', 409),
      ),
    );
  });

  test('a guest is sent to sign in, with no request', () async {
    session = _session(anonymous: true);
    await expectLater(
      client().status('tal-games'),
      throwsA(
        isA<CollectionPurchaseException>().having(
          (e) => e.signInRequired,
          'signInRequired',
          isTrue,
        ),
      ),
    );
    expect(requests, isEmpty);
  });

  test('the Mac App Store edition never calls Stripe', () async {
    final store = client(channel: 'mac_app_store');
    // It sells through Apple (CONTRACT §9), never through Checkout.
    expect(store.sells, isTrue);
    expect(store.usesStore, isTrue);
    expect(store.showsUsdPrices, isFalse);
    await expectLater(
      store.checkout('tal-games', returnTo: 'desktop'),
      throwsA(isA<CollectionPurchaseException>()),
    );
    await expectLater(store.confirm(_sessionId), throwsA(anything));
    expect(requests, isEmpty);
  });

  test('the poll asks until the session settles', () async {
    final states = ['open', 'processing', 'granted'];
    respond =
        (_) async =>
            http.Response(jsonEncode({'state': states.removeAt(0)}), 200);
    final seen =
        await pollCollectionConfirm(
          client(),
          _sessionId,
          period: Duration.zero,
        ).map((a) => a.state).toList();
    expect(seen, [
      CollectionConfirmState.open,
      CollectionConfirmState.processing,
      CollectionConfirmState.granted,
    ]);
  });

  test('the poll stops at its deadline, and when no one listens', () async {
    respond = (_) async => http.Response(jsonEncode({'state': 'open'}), 200);
    var clock = DateTime.utc(2026, 12, 1);
    final timed =
        await pollCollectionConfirm(
          client(),
          _sessionId,
          period: Duration.zero,
          timeout: const Duration(minutes: 3),
          now: () {
            final value = clock;
            clock = clock.add(const Duration(minutes: 1));
            return value;
          },
        ).toList();
    expect(timed, hasLength(2));

    requests.clear();
    var active = true;
    final stopped =
        await pollCollectionConfirm(
          client(),
          _sessionId,
          period: Duration.zero,
          active: () {
            final value = active;
            active = false;
            return value;
          },
        ).toList();
    expect(stopped, hasLength(1));
  });

  group('return links', () {
    test('desktop success and cancel match the build scheme only', () {
      expect(
        parseDesktopCollectionCheckoutReturn(
          Uri.parse(
            'chessever://billing/collection-success?session_id=$_sessionId',
          ),
          scheme: 'chessever',
        ),
        const CollectionCheckoutReturn.success(_sessionId),
      );
      expect(
        parseDesktopCollectionCheckoutReturn(
          Uri.parse('chessever-development://billing/collection-cancel'),
          scheme: 'chessever-development',
        ),
        const CollectionCheckoutReturn.canceled(),
      );
      // A release build never answers a development link, nor the reverse.
      expect(
        parseDesktopCollectionCheckoutReturn(
          Uri.parse(
            'chessever-development://billing/collection-success?session_id=$_sessionId',
          ),
          scheme: 'chessever',
        ),
        isNull,
      );
      for (final link in [
        'chessever://billing/collection-success',
        'chessever://billing/collection-success?session_id=../../x',
        'chessever://billing/success?session_id=$_sessionId',
        'chessever://collections/collection-success?session_id=$_sessionId',
      ]) {
        expect(
          parseDesktopCollectionCheckoutReturn(
            Uri.parse(link),
            scheme: 'chessever',
          ),
          isNull,
          reason: link,
        );
      }
    });

    test('a pending web return is taken once', () {
      PendingCollectionCheckoutReturn.set(
        const CollectionCheckoutReturn.success(_sessionId, slug: 'tal-games'),
      );
      expect(
        PendingCollectionCheckoutReturn.take(),
        const CollectionCheckoutReturn.success(_sessionId, slug: 'tal-games'),
      );
      expect(PendingCollectionCheckoutReturn.take(), isNull);
    });
  });
}
