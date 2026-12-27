import 'dart:async';

import 'package:chessever/desktop/auth/desktop_access_admission.dart';
import 'package:chessever/desktop/services/billing/desktop_billing_service.dart';
import 'package:flutter/foundation.dart';

/// Premium being bought right now: what the reader wanted when they met the
/// paywall, and the checkout that is open for them.
class PremiumPurchase {
  PremiumPurchase._(this.account, this.startedAt);

  final String account;
  final DateTime startedAt;

  /// What the reader tapped before the paywall.
  DesktopAccessResume? resume;

  ({String plan, DesktopCheckoutSession session, DateTime at})? _checkout;
}

/// Follows a purchase from the button to the welcome, also when the paywall
/// was closed in between. One per app; nothing here is stored.
///
/// It never grants anything. Only a membership read from the server ends a
/// purchase, through [complete].
class PremiumPurchases {
  PremiumPurchases({DateTime Function() now = DateTime.now}) : _now = now;

  static final PremiumPurchases instance = PremiumPurchases();

  /// Stripe closes a checkout after 24 hours. Older ones are not reopened.
  static const checkoutLife = Duration(hours: 20);

  final DateTime Function() _now;
  PremiumPurchase? _current;

  /// Raises the app's window for the welcome. Set by the desktop entrypoint.
  Future<void> Function()? bringToFront;

  PremiumPurchase? of(String? account) =>
      account != null && _current?.account == account ? _current : null;

  PremiumPurchase begin(String account) =>
      of(account) ?? (_current = PremiumPurchase._(account, _now()));

  /// The checkout already open for [plan]. Opening it again can only be paid
  /// once, where a new one next to it could be paid as well.
  DesktopCheckoutSession? openCheckout(String account, String plan) {
    final open = of(account)?._checkout;
    if (open == null || open.plan != plan) return null;
    return _now().difference(open.at) < checkoutLife ? open.session : null;
  }

  /// Another plan's checkout may still be open in the browser.
  bool hasOtherCheckout(String? account, String plan) {
    final open = of(account)?._checkout;
    return open != null &&
        open.plan != plan &&
        _now().difference(open.at) < checkoutLife;
  }

  void checkoutOpened(
    String account,
    String plan,
    DesktopCheckoutSession session,
  ) {
    final purchase = begin(account);
    if (identical(purchase._checkout?.session, session)) return;
    purchase._checkout = (plan: plan, session: session, at: _now());
  }

  /// Stripe closed this checkout, so the next one is new.
  void forgetCheckout(String? account) => of(account)?._checkout = null;

  /// Ends the purchase once [account]'s membership is active. Null when none
  /// was under way or it was welcomed already, so a welcome shows once.
  PremiumPurchase? complete(String? account) {
    final purchase = of(account);
    if (purchase != null) _current = null;
    return purchase;
  }

  void abandon(String? account) => complete(account);
}

/// How the reader came back from Stripe.
enum PremiumCheckoutReturn { paid, canceled }

/// Returns delivered by the system, for the paywall that is waiting and for
/// the window behind it.
class PremiumCheckoutReturns {
  PremiumCheckoutReturns._();
  static final PremiumCheckoutReturns instance = PremiumCheckoutReturns._();

  final _controller = StreamController<PremiumCheckoutReturn>.broadcast();
  Stream<PremiumCheckoutReturn> get stream => _controller.stream;

  void add(PremiumCheckoutReturn value) => _controller.add(value);

  @visibleForTesting
  bool get hasListener => _controller.hasListener;
}
