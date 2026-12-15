import 'dart:convert';

import 'package:chessever/desktop/site_pages/widgets/site_premium_prices.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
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

  test('holiday discount rounds in cents on the first full invoice', () {
    expect(SitePremiumPrices.holidayPrice(4.49), 3.28);
    expect(SitePremiumPrices.holidayPrice(99.99), 72.99);
    expect(SitePremiumPrices.holidayPrice(10.50), 7.66);
  });
}
