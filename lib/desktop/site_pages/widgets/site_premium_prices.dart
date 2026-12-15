import 'dart:convert';

import 'package:chessever/desktop/services/billing/desktop_pricing.dart';
import 'package:flutter/foundation.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:http/http.dart' as http;

/// The public page and checkout use the same signed regional pricing cookie.
/// A desktop country preference, IP guess or fallback tier could disagree
/// with the price the visitor will be asked to confirm.
final sitePremiumPricesProvider = FutureProvider.autoDispose<SitePremiumPrices>(
  (ref) {
    final client = http.Client();
    ref.onDispose(client.close);
    return fetchSitePremiumPrices(client);
  },
);

@immutable
class SitePremiumPrices {
  const SitePremiumPrices(this.pricing);

  final DesktopTierPricing pricing;
  double get monthly => pricing.monthlyAmount;
  double get annual => pricing.annualAmount;
  double get annualMonthlyEquivalent => pricing.annualMonthlyEquivalent;
  double get annualSavings => pricing.annualSavingsAmount;

  // The website's src/lib/pricing.ts defines one worldwide Lifetime SKU.
  // The checkout service verifies availability before opening Stripe.
  static const lifetimeAmount = 499.99;
  double get lifetime => lifetimeAmount;

  /// HOLIDAYS27 applies once, to the monthly or annual invoice. The caller
  /// checks HolidayPhase.sale. Stripe rounds the discount before subtracting.
  static double holidayPrice(double amount) {
    final cents = (amount * 100).round();
    return (cents - (cents * 27 / 100).round()) / 100;
  }
}

@visibleForTesting
Future<SitePremiumPrices> fetchSitePremiumPrices(http.Client client) async {
  final response = await client
      .get(
        kIsWeb
            ? Uri.base.resolve('/api/pricing')
            : Uri.https('chessever.com', '/api/pricing'),
        headers: const {'accept': 'application/json'},
      )
      .timeout(const Duration(seconds: 5));
  if (response.statusCode != 200) {
    throw StateError('Regional prices unavailable (${response.statusCode}).');
  }

  final body = jsonDecode(utf8.decode(response.bodyBytes));
  // Require both quoted amounts. The desktop paywall can fill incomplete
  // responses from its local table, but the public offer must never do so.
  if (body
      case {
        'currency': 'USD',
        'tier': int tier,
        'monthlyAmount': num monthly,
        'annualAmount': num annual,
      }
      when DesktopPricing.prices.containsKey(tier) &&
          _validPrice(monthly) &&
          _validPrice(annual)) {
    return SitePremiumPrices(
      DesktopTierPricing(
        tier: tier,
        monthlyAmount: monthly.toDouble(),
        annualAmount: annual.toDouble(),
      ),
    );
  }
  throw const FormatException('Incomplete regional pricing.');
}

bool _validPrice(num value) =>
    value > 0 && value.isFinite && (value * 100).roundToDouble() / 100 == value;
