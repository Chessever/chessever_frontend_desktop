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

  group('return_to', () {
    test('web, desktop for a release build, desktop-dev otherwise', () {
      expect(collectionCheckoutReturnTo(isWeb: true, isRelease: true), 'web');
      expect(collectionCheckoutReturnTo(isWeb: true, isRelease: false), 'web');
      expect(
        collectionCheckoutReturnTo(isWeb: false, isRelease: true),
        'desktop',
      );
      expect(
        collectionCheckoutReturnTo(isWeb: false, isRelease: false),
        'desktop-dev',
      );
    });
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

  test('status names the channel and reads the quotes', () async {
    respond =
        (_) async => http.Response(
          jsonEncode({
            'mode': 'paid_discount',
            'owned': false,
            'sales_open': true,
            'premium_eligible': false,
            'viewer_price': 'full',
            'product_id': 'col_2999',
            'usd_cents': 2999,
            'full': {'product_id': 'col_2999', 'usd_cents': 2999},
            'premium': {'product_id': 'col_1999', 'usd_cents': 1999},
            'credit': null,
            'collection': {
              'id': 'id-1',
              'slug': 'tal-games',
              'title': 'Tal',
              'cover_url': 'https://img.test/c.webp',
            },
          }),
          200,
        );
    final status = await client().status('tal-games');
    expect(body(requests.single), {
      'action': 'status',
      'collection': 'tal-games',
      'channel': 'stripe',
    });
    expect(status.salesOpen, isTrue);
    expect(status.price!.label, r'$29.99');
    expect(status.premium!.label, r'$19.99');
    expect(status.collection!.coverUrl, 'https://img.test/c.webp');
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

  test('confirm reads the state and the collection', () async {
    respond =
        (_) async => http.Response(
          jsonEncode({
            'state': 'granted',
            'collection': {'id': 'id-1', 'slug': 'tal-games', 'title': 'Tal'},
            'amount_minor': 2999,
            'currency': 'usd',
          }),
          200,
        );
    final answer = await client().confirm(_sessionId);
    expect(answer.granted, isTrue);
    expect(answer.collection!.slug, 'tal-games');
    expect(body(requests.single), {
      'action': 'confirm',
      'session_id': _sessionId,
    });
    await expectLater(client().confirm('not-a-session'), throwsA(anything));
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

    test('an open dialog takes the link; otherwise it is confirmed', () async {
      final returns = CollectionCheckoutReturns.forTesting();
      final resumed = <CollectionCheckoutReturn>[];
      final link = Uri.parse(
        'chessever://billing/collection-success?session_id=$_sessionId',
      );

      routeDesktopCollectionCheckoutLink(
        link,
        scheme: 'chessever',
        returns: returns,
        resume: resumed.add,
      );
      expect(resumed, [const CollectionCheckoutReturn.success(_sessionId)]);

      final delivered = <CollectionCheckoutReturn>[];
      final subscription = returns.stream.listen(delivered.add);
      routeDesktopCollectionCheckoutLink(
        link,
        scheme: 'chessever',
        returns: returns,
        resume: resumed.add,
      );
      expect(delivered, [const CollectionCheckoutReturn.success(_sessionId)]);
      expect(resumed, hasLength(1));
      await subscription.cancel();

      expect(
        routeDesktopCollectionCheckoutLink(
          Uri.parse('chessever://billing/success?session_id=$_sessionId'),
          scheme: 'chessever',
          returns: returns,
          resume: resumed.add,
        ),
        isNull,
      );
      expect(resumed, hasLength(1));
    });

    test('the web return is read off the collection page', () {
      expect(
        parseWebCollectionCheckoutReturn(
          Uri.parse(
            'https://app.chessever.com/collections/tal-games?purchase=success&session_id=$_sessionId',
          ),
        ),
        const CollectionCheckoutReturn.success(_sessionId, slug: 'tal-games'),
      );
      expect(
        parseWebCollectionCheckoutReturn(
          Uri.parse('/collections/tal-games?purchase=canceled'),
        ),
        const CollectionCheckoutReturn.canceled(slug: 'tal-games'),
      );
      for (final link in [
        '/collections/tal-games',
        '/collections/tal-games?purchase=success',
        '/collections?purchase=success&session_id=$_sessionId',
        '/games/abc?purchase=success&session_id=$_sessionId',
        '/collections/tal-games?purchase=success&session_id=pi_123456789',
      ]) {
        expect(
          parseWebCollectionCheckoutReturn(Uri.parse(link)),
          isNull,
          reason: link,
        );
      }
    });

    test('the return keys are stripped and nothing else', () {
      expect(
        stripCollectionCheckoutParams(
          Uri.parse(
            'https://app.chessever.com/collections/tal-games?purchase=success&session_id=$_sessionId',
          ),
        ).toString(),
        'https://app.chessever.com/collections/tal-games',
      );
      expect(
        stripCollectionCheckoutParams(
          Uri.parse('/collections/tal-games?tab=about&purchase=canceled#top'),
        ).toString(),
        '/collections/tal-games?tab=about#top',
      );
      final untouched = Uri.parse('/collections/tal-games?tab=about');
      expect(stripCollectionCheckoutParams(untouched), same(untouched));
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
