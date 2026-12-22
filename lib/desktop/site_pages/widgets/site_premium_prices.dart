import 'dart:async';
import 'dart:convert';

import 'package:chessever/desktop/services/billing/desktop_pricing.dart';
import 'package:flutter/foundation.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:http/http.dart' as http;

/// The public page and checkout use the same signed regional pricing cookie.
/// A desktop country preference, IP guess or fallback tier could disagree
/// with the price the visitor will be asked to confirm.
///
/// The quote only labels the offer. Checkout reprices on the server and
/// shows the final amount on Stripe, so a missing quote must never block it.
///
/// Kept alive across the session (not autoDispose) so the initial startup
/// handoff from `WebSignInPreviewGate` to `DesktopShell` and workspace tab
/// switches do not abort an in-flight `/api/pricing` request or discard the
/// resolved quote.
final sitePremiumPricesProvider = FutureProvider<SitePremiumPrices>((ref) {
  final client = http.Client();
  var alive = true;
  ref.onDispose(() {
    alive = false;
    client.close();
  });
  return fetchSitePremiumPricesWithRetry(client, alive: () => alive);
});

/// Keep the campaign switch independent of whether the visitor closed the
/// shell's banner. Long-lived tabs must stop quoting an expired promotion.
final sitePremiumClockProvider = Provider<DateTime Function()>(
  (ref) => DateTime.now,
);

/// Whether the checkout service takes HOLIDAYS27 off by itself.
///
/// It does so only for a code in `affiliate_discount_codes`. For any other
/// code Stripe charges the regular price unless the buyer enters it on the
/// payment page, so while this is false every surface that quotes the sale
/// price must also say to enter the code. Turn it on only after the row is
/// live and a checkout has been seen to open at the sale price.
final saleAppliedAtCheckoutProvider = Provider<bool>((ref) => false);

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

/// The website answers `/api/pricing` from its Node runtime behind the apex
/// Worker. Measured on 2026-12-15 it took 2–3 s alone and up to 10.5 s with a
/// few requests in flight, so a 5 s limit failed real visitors.
const sitePremiumPriceTimeout = Duration(seconds: 12);

/// Waits between attempts inside one load. The page retries a failed load
/// again later, and whenever the tab regains focus or visibility.
const sitePremiumPriceRetryDelays = [
  Duration(seconds: 1),
  Duration(seconds: 3),
];

Future<T> _withRetry<T>(
  Future<T> Function() run, {
  required String cancelledMessage,
  bool Function()? alive,
  List<Duration> delays = sitePremiumPriceRetryDelays,
}) async {
  for (var attempt = 0; ; attempt++) {
    try {
      return await run();
    } catch (_) {
      if (attempt >= delays.length || !(alive?.call() ?? true)) rethrow;
    }
    await Future<void>.delayed(delays[attempt]);
    if (!(alive?.call() ?? true)) {
      throw StateError(cancelledMessage);
    }
  }
}

/// Retries slow answers, server errors and challenge pages (HTML, which
/// fails to decode). An attempt stops once [alive] turns false.
@visibleForTesting
Future<SitePremiumPrices> fetchSitePremiumPricesWithRetry(
  http.Client client, {
  bool Function()? alive,
  List<Duration> delays = sitePremiumPriceRetryDelays,
  Duration timeout = sitePremiumPriceTimeout,
}) => _withRetry(
  () => fetchSitePremiumPrices(client, timeout: timeout),
  cancelledMessage: 'Regional price lookup cancelled.',
  alive: alive,
  delays: delays,
);

@visibleForTesting
Future<SitePremiumPrices> fetchSitePremiumPrices(
  http.Client client, {
  Duration timeout = sitePremiumPriceTimeout,
}) async {
  final response = await client
      .get(
        kIsWeb
            ? Uri.base.resolve('/api/pricing')
            : Uri.https('chessever.com', '/api/pricing'),
        headers: const {'accept': 'application/json'},
      )
      .timeout(timeout);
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

const lifetimeSeatTotal = 100;

/// Inventory failures must not delay regional quotes or other plans.
/// Kept alive across the session (not autoDispose) so the startup handoff from
/// `WebSignInPreviewGate` to `DesktopShell` does not cancel the in-flight read;
/// `SitePremiumPlans` refreshes it on resume when no load is in flight.
final lifetimeSeatsProvider = FutureProvider<int>((ref) {
  final client = http.Client();
  var alive = true;
  ref.onDispose(() {
    alive = false;
    client.close();
  });
  return fetchLifetimeSeatsWithRetry(client, alive: () => alive);
});

@visibleForTesting
Future<int> fetchLifetimeSeatsWithRetry(
  http.Client client, {
  bool Function()? alive,
  List<Duration> delays = sitePremiumPriceRetryDelays,
  Duration timeout = sitePremiumPriceTimeout,
}) => _withRetry(
  () => fetchLifetimeSeats(client, timeout: timeout),
  cancelledMessage: 'Lifetime inventory lookup cancelled.',
  alive: alive,
  delays: delays,
);

@visibleForTesting
Future<int> fetchLifetimeSeats(
  http.Client client, {
  Duration timeout = sitePremiumPriceTimeout,
}) async {
  const path = '/api/lifetime-seats';
  final response = await client
      .get(
        kIsWeb ? Uri.base.resolve(path) : Uri.https('chessever.com', path),
        headers: const {'accept': 'application/json'},
      )
      .timeout(timeout);
  if (response.statusCode != 200) {
    throw StateError('Lifetime inventory unavailable');
  }
  if (jsonDecode(response.body) case {
    'total': lifetimeSeatTotal,
    'remaining': int count,
  } when count >= 0 && count <= lifetimeSeatTotal) {
    return count;
  }
  throw const FormatException('Invalid Lifetime inventory');
}
