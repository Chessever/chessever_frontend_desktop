import 'package:chessever/desktop/services/billing/web_premium_navigation.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('opens the Stripe session directly in this tab', () async {
    const session = 'https://checkout.stripe.com/c/pay/fixture#details';
    var opened = false;
    expect(
      await openWebPremiumCheckout(
        session,
        navigate: (uri, {required windowName}) async {
          expect(uri.toString(), session);
          expect(windowName, '_self');
          opened = true;
          return true;
        },
      ),
      isTrue,
    );
    expect(opened, isTrue);
  });

  for (final url in [
    'https://chessever.com/premium',
    'http://checkout.stripe.com/c/pay/abc',
    'https://checkout.stripe.com.example.org/c/pay/abc',
    'https://user@checkout.stripe.com/c/pay/abc',
    'https://checkout.stripe.com:444/c/pay/abc',
  ]) {
    test(
      'rejects $url',
      () => expect(() => premiumCheckoutUri(url), throwsStateError),
    );
  }
}
