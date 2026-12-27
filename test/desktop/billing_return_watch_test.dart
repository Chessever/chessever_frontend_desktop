import 'package:chessever/desktop/services/billing/billing_return_watch.dart';
import 'package:chessever/desktop/services/billing/premium_current_plan.dart';
import 'package:chessever/desktop/services/desktop_web_link_launcher.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('every page the app sends a buyer or member to counts as billing', () {
    for (final uri in [
      Uri.parse('https://checkout.stripe.com/c/pay/cs_test'),
      Uri.parse('https://billing.stripe.com/p/session/x'),
      desktopAccountWebUri(),
      desktopAccountWebUri(action: 'fix_payment'),
      desktopPricingWebUri(interval: 'year'),
      Uri.parse('https://chessever.com/premium'),
      for (final store in PremiumStore.values)
        if (premiumManageSubscriptionUri(store) case final Uri uri) uri,
    ]) {
      expect(BillingReturnWatch.isBillingPage(uri), isTrue, reason: '$uri');
    }
    for (final uri in [
      Uri.parse('https://chessever.com/events'),
      Uri.parse('https://chessever.com/premium-players'),
      Uri.parse('https://lichess.org/account'),
      Uri.parse('mailto:x@example.com'),
    ]) {
      expect(BillingReturnWatch.isBillingPage(uri), isFalse, reason: '$uri');
    }
  });

  test('an opened billing page counts for half an hour', () {
    var now = DateTime(2026, 12, 22, 12);
    final watch = BillingReturnWatch(now: () => now);
    watch.noteOpened(Uri.parse('https://chessever.com/events'));
    expect(watch.isOpen, isFalse);
    watch.noteOpened(desktopAccountWebUri());
    now = now.add(const Duration(minutes: 29));
    expect(watch.isOpen, isTrue);
    now = now.add(const Duration(minutes: 1));
    expect(watch.isOpen, isFalse);
  });
}
