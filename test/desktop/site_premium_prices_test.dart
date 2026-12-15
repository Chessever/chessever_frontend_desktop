import 'dart:async';
import 'dart:convert';

import 'package:chessever/desktop/site_pages/widgets/site_premium_prices.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  test('Lifetime inventory accepts only validated counts', () async {
    Future<int> readSeats(Object count, {int total = 100, int status = 200}) {
      final client = MockClient((request) async {
        expect(request.url.path, '/api/lifetime-seats');
        expect(request.method, 'GET');
        return http.Response(
          jsonEncode({'remaining': count, 'total': total}),
          status,
        );
      });
      addTearDown(client.close);
      return fetchLifetimeSeats(client);
    }

    expect(await readSeats(0), 0);
    expect(await readSeats(100), 100);
    for (final bad in [-1, 101, 2.5, '42']) {
      await expectLater(readSeats(bad), throwsFormatException);
    }
    await expectLater(readSeats(3, total: 64), throwsFormatException);
    await expectLater(readSeats(0, status: 503), throwsStateError);
  });

  const quote = {
    'tier': 3,
    'currency': 'USD',
    'monthlyAmount': 4.49,
    'annualAmount': 31.99,
  };

  Future<SitePremiumPrices> read(
    Map<String, Object?> body, [
    int status = 200,
  ]) {
    final client = MockClient((request) async {
      expect(request.method, 'GET');
      expect(request.url, Uri.parse('https://chessever.com/api/pricing'));
      return http.Response(jsonEncode(body), status);
    });
    addTearDown(client.close);
    return fetchSitePremiumPrices(client);
  }

  test(
    'regional quote comes from the website, including price revisions',
    () async {
      final prices = await read({...quote, 'annualAmount': 32.49});
      expect(prices.monthly, 4.49);
      expect(prices.annual, 32.49);
      expect(prices.annualMonthlyEquivalent, 32.49 / 12);
      expect(prices.annualSavings, closeTo(21.39, .0001));
      expect(prices.lifetime, 499.99);
    },
  );

  test(
    'unavailable or incomplete prices never turn into default offers',
    () async {
      await expectLater(read(quote, 503), throwsStateError);
      for (final invalid in [
        {...quote}..remove('annualAmount'),
        {...quote, 'monthlyAmount': 0},
        {...quote, 'tier': 4},
        {...quote, 'currency': 'EUR'},
        {...quote, 'annualAmount': 1.001},
      ]) {
        await expectLater(read(invalid), throwsFormatException);
      }
    },
  );

  group('retry', () {
    MockClient answers(List<Object> replies, List<int> calls) =>
        MockClient((request) async {
          final reply = replies[calls.length.clamp(0, replies.length - 1)];
          calls.add(calls.length);
          if (reply is Exception) throw reply;
          if (reply == 'slow') return Completer<http.Response>().future;
          if (reply is String) return http.Response(reply, 403);
          return http.Response(jsonEncode(reply), reply == quote ? 200 : 503);
        });

    test(
      'a challenge page, a server error and a timeout are retried',
      () async {
        final calls = <int>[];
        final client = answers([
          '<!DOCTYPE html><title>Just a moment...</title>',
          'slow',
          {'error': 'busy'},
          quote,
        ], calls);
        addTearDown(client.close);
        final prices = await fetchSitePremiumPricesWithRetry(
          client,
          delays: const [Duration.zero, Duration.zero, Duration.zero],
          timeout: const Duration(milliseconds: 20),
        );
        expect(prices.annual, 31.99);
        expect(calls, hasLength(4));
      },
    );

    test(
      'gives up after the last attempt so the page can show Retry',
      () async {
        final calls = <int>[];
        final client = answers([
          {'error': 'busy'},
        ], calls);
        addTearDown(client.close);
        await expectLater(
          fetchSitePremiumPricesWithRetry(
            client,
            delays: const [Duration.zero, Duration.zero],
          ),
          throwsStateError,
        );
        expect(calls, hasLength(3));
      },
    );

    test('a closed page stops retrying', () async {
      final calls = <int>[];
      final client = answers([
        {'error': 'busy'},
      ], calls);
      addTearDown(client.close);
      var alive = true;
      final load = fetchSitePremiumPricesWithRetry(
        client,
        alive: () => alive,
        delays: const [Duration(milliseconds: 30), Duration.zero],
      );
      await Future<void>.delayed(const Duration(milliseconds: 10));
      alive = false;
      await expectLater(load, throwsStateError);
      expect(calls, hasLength(1));
    });

    test('the request limit covers the measured slow answers', () {
      expect(
        sitePremiumPriceTimeout,
        greaterThanOrEqualTo(const Duration(seconds: 11)),
      );
    });

    test(
      'lifetime inventory retries timeouts, server errors and challenge pages',
      () async {
        final calls = <int>[];
        final replies = <Object>[
          '<!DOCTYPE html><title>Just a moment...</title>',
          'slow',
          {'error': 'busy'},
          {'total': 100, 'remaining': 91},
        ];
        final client = MockClient((request) async {
          final reply = replies[calls.length.clamp(0, replies.length - 1)];
          calls.add(calls.length);
          if (reply == 'slow') return Completer<http.Response>().future;
          if (reply is String) return http.Response(reply, 403);
          final map = reply as Map<String, Object?>;
          return http.Response(
            jsonEncode(map),
            map.containsKey('remaining') ? 200 : 503,
          );
        });
        addTearDown(client.close);
        final remaining = await fetchLifetimeSeatsWithRetry(
          client,
          delays: const [Duration.zero, Duration.zero, Duration.zero],
          timeout: const Duration(milliseconds: 20),
        );
        expect(remaining, 91);
        expect(calls, hasLength(4));
      },
    );
  });

  test('holiday discount rounds in cents on the first full invoice', () {
    expect(SitePremiumPrices.holidayPrice(4.49), 3.28);
    expect(SitePremiumPrices.holidayPrice(99.99), 72.99);
    expect(SitePremiumPrices.holidayPrice(10.50), 7.66);
  });
}
