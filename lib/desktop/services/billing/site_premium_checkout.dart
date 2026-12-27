import 'dart:convert';

import 'package:chessever/desktop/auth/desktop_access_context.dart';
import 'package:chessever/desktop/services/auth/desktop_guest_upgrade.dart';
import 'package:chessever/desktop/services/billing/collection_purchase_client.dart';
import 'package:chessever/desktop/services/billing/desktop_billing_service.dart';
import 'package:chessever/desktop/services/billing/premium_current_plan.dart';
import 'package:chessever/desktop/services/billing/premium_trial.dart';
import 'package:chessever/desktop/services/desktop_web_link_launcher.dart';
import 'package:chessever/desktop/site_pages/widgets/site_premium_prices.dart';
import 'package:chessever/web/holiday_strip.dart';
import 'package:chessever/web/premium_attribution.dart';
import 'package:chessever/web/premium_plan_memory.dart';
import 'package:chessever/web/premium_return_memory.dart';
import 'package:chessever/web/web_analytics.dart';
import 'package:flutter/foundation.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';

/// The browser has the signed pricing cookie. Native clients keep their
/// website handoff and store-specific purchase mechanisms.
final sitePremiumCheckoutProvider = Provider<SitePremiumCheckout?>(
  (ref) => kIsWeb ? const SitePremiumCheckout() : null,
);

/// The plan picked in the paywall, for a Premium page that is already open.
/// The page selects it and clears the request. It never starts a purchase.
final requestedPremiumPlanProvider = StateProvider<String?>((_) => null);

class PremiumCheckoutProblem implements Exception {
  const PremiumCheckoutProblem(this.message);
  final String message;

  static const signedOut = PremiumCheckoutProblem(
    'Your account changed. Sign in and try again.',
  );
  static const unavailable = PremiumCheckoutProblem(
    'Could not open checkout. Please try again.',
  );
  static const promoRefused = PremiumCheckoutProblem(
    'Your partner code is not valid for this plan. '
    'Try again to continue without it.',
  );
}

/// The buyer moved to another tab or closed the paywall before checkout
/// opened. Nothing failed and nothing is said.
class PremiumCheckoutLeft implements Exception {
  const PremiumCheckoutLeft();
}

/// Checkout refuses a partner code it knows but can no longer apply.
bool _refusedPromoCode(String body) {
  try {
    final data = jsonDecode(body);
    return data is Map && data['error'] == 'invalid_promo_code';
  } on FormatException {
    return false;
  }
}

PremiumTrialRefused? _trialRefusal(http.Response response) {
  if (response.statusCode != 409) return null;
  try {
    return PremiumTrialRefused.fromAnswer(409, jsonDecode(response.body));
  } on FormatException {
    return null;
  }
}

/// The server's own words when this account is paying, or has paid, through
/// another checkout. Lifetime's sold-out answer is a 409 as well.
String? _paidAlready(http.Response response) {
  if (response.statusCode != 409) return null;
  try {
    final data = jsonDecode(response.body);
    if (data is! Map ||
        !const {
          'already_subscribed',
          'checkout_in_progress',
        }.contains(data['error'])) {
      return null;
    }
    return data['message'] is String ? data['message'] as String : null;
  } on FormatException {
    return null;
  }
}

class SitePremiumCheckout {
  const SitePremiumCheckout();

  String? get accountId =>
      desktopCurrentUserIsPermanent()
          ? Supabase.instance.client.auth.currentUser?.id
          : null;

  /// The account's membership, read from the server just before checkout.
  Future<EntitlementSnapshot> membership() async {
    final membership =
        await DesktopBillingService.instance.currentEntitlement();
    if (membership == null) throw PremiumCheckoutProblem.signedOut;
    return membership;
  }

  Future<String> accessToken(String account) async {
    final auth = Supabase.instance.client.auth;
    var session = auth.currentSession;
    if (session != null && session.isExpired) {
      session = (await auth.refreshSession()).session;
    }
    if (session == null ||
        session.user.isAnonymous ||
        session.user.id != account ||
        session.isExpired) {
      throw PremiumCheckoutProblem.signedOut;
    }
    return session.accessToken;
  }

  Future<bool> open(Uri uri) => launchDesktopAttachmentWebsite(uri);

  Future<http.Response> send(http.Request request) async =>
      http.Response.fromStream(await request.send());

  /// Use the website's checkout endpoint so region, pricing and Lifetime
  /// availability are decided there. Keep its web receipt/confirmation flow.
  ///
  /// [saleCode] asks checkout to apply a running campaign's code to a monthly
  /// or annual plan. A partner's code from [attribution] takes its place.
  ///
  /// [trialDays] is the trial the page showed. Checkout grants exactly that or
  /// this throws [PremiumTrialRefused]; it never bills at once instead.
  Future<Uri> create({
    required String account,
    required String interval,
    required PremiumAttribution attribution,
    required bool Function() stillHere,
    String? saleCode,
    int trialDays = 0,
  }) async {
    void checkAccount() {
      if (accountId != account) throw PremiumCheckoutProblem.signedOut;
      if (!stillHere()) throw const PremiumCheckoutLeft();
    }

    final applied = attribution.forPlan(interval);
    checkAccount();
    final current = await membership();
    checkAccount();
    // A member only ever adds Lifetime, and only once nothing renews.
    if (premiumCheckoutBlocked(current, interval)) {
      throw const PremiumCheckoutProblem(
        'You already have Premium on this account.',
      );
    }
    final token = await accessToken(account);
    checkAccount();
    if (token.isEmpty) throw PremiumCheckoutProblem.signedOut;
    final request =
        http.Request(
            'POST',
            kIsWeb
                ? Uri.base.resolve('/api/stripe-checkout')
                : Uri.https('chessever.com', '/api/stripe-checkout'),
          )
          ..followRedirects = false
          ..headers.addAll({
            'authorization': 'Bearer $token',
            'content-type': 'application/json',
          })
          ..body = jsonEncode({
            'interval': interval,
            'return_to': 'web',
            'currency': 'usd',
            'cancel_url': 'https://chessever.com/premium?checkout=canceled',
            if (saleCode != null && interval != 'lifetime' && !applied.hasPromo)
              'promo_code': saleCode.toLowerCase(),
            ...applied.checkoutFields,
            if (trialDays > 0) 'expected_trial_days': trialDays,
          });
    final response = await send(request).timeout(const Duration(seconds: 20));
    checkAccount();
    if (kIsWeb &&
        Uri.base.host == 'uat.app.chessever.com' &&
        response.statusCode == 502) {
      throw const PremiumCheckoutProblem(
        'Stripe sandbox checkout is unavailable on UAT.',
      );
    }
    if (response.statusCode == 401) throw PremiumCheckoutProblem.signedOut;
    if (_trialRefusal(response) case final refused?) throw refused;
    if (_paidAlready(response) case final message?) {
      throw PremiumCheckoutProblem(message);
    }
    if (interval == 'lifetime') {
      if (response.statusCode == 409) {
        throw const PremiumCheckoutProblem(
          'Lifetime memberships are sold out.',
        );
      }
      if (response.statusCode == 503) {
        throw const PremiumCheckoutProblem(
          'Could not check Lifetime availability. Please try again.',
        );
      }
    }
    if (response.statusCode == 400 &&
        applied.hasPromo &&
        _refusedPromoCode(response.body)) {
      attribution.refusePromo(interval);
      throw PremiumCheckoutProblem.promoRefused;
    }
    if (response.statusCode != 200) throw PremiumCheckoutProblem.unavailable;
    final data = jsonDecode(response.body);
    final url = data is Map ? data['url'] : null;
    if (url is! String || !isStripeCheckoutUrl(url)) {
      throw PremiumCheckoutProblem.unavailable;
    }
    requirePromisedTrial(trialDays, (data as Map)['trial_days']);
    return Uri.parse(url);
  }
}

/// Creates and opens the browser checkout for a signed-in [account]. The
/// Premium page and the paywall both buy through here, so the running sale,
/// partner attribution and the receipt hint cannot differ between them.
///
/// Returns false when the buyer left before checkout opened.
Future<bool> openSitePremiumCheckout({
  required SitePremiumCheckout checkout,
  required String account,
  required String interval,
  required SitePremiumPrices? prices,
  required DateTime now,
  required bool Function() stillHere,
  int trialDays = 0,
  RankingGameTarget? rankingGame,
}) async {
  final attribution = readPremiumAttribution();
  final Uri url;
  try {
    url = await checkout.create(
      account: account,
      interval: interval,
      attribution: attribution,
      stillHere: stillHere,
      trialDays: trialDays,
      saleCode:
          HolidayPhase.at(now) == HolidayPhase.sale
              ? HolidayPhase.saleCode
              : null,
    );
  } on PremiumCheckoutLeft {
    return false;
  }
  if (!stillHere()) return false;
  if (account != checkout.accountId) throw PremiumCheckoutProblem.signedOut;
  // This hint is never revenue (the website reports the server receipt), so
  // it is skipped rather than guessed when the quote is missing.
  if (prices != null) {
    attribution.rememberCheckout(
      tier: prices.pricing.tier,
      interval: interval,
      amount: switch (interval) {
        'lifetime' => prices.lifetime,
        'year' => prices.annual,
        _ => prices.monthly,
      },
    );
  }
  // Cancel and browser Back can restore the selected plan, never an action.
  rememberPendingPremiumPlan(interval);
  rememberPremiumCheckout(
    interval,
    rankingGame: rankingGame,
    account: account,
    checkout: url,
  );
  WebEvent.beginCheckout.track(
    rankingGame == null ? WebPlacement.premium : WebPlacement.countryRankings,
    federation: rankingGame?.federation,
  );
  if (!await checkout.open(url)) throw PremiumCheckoutProblem.unavailable;
  return true;
}
