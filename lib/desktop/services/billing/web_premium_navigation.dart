import 'package:url_launcher/url_launcher.dart';

/// Only an https Stripe Checkout session may receive a purchase handoff.
Uri premiumCheckoutUri(String url) {
  final uri = Uri.tryParse(url);
  if (uri == null ||
      uri.scheme != 'https' ||
      uri.host != 'checkout.stripe.com' ||
      uri.userInfo.isNotEmpty ||
      uri.port != 443 ||
      uri.pathSegments.isEmpty) {
    throw StateError('Invalid Stripe Checkout URL');
  }
  return uri;
}

typedef WebPremiumNavigator =
    Future<bool> Function(Uri uri, {required String windowName});

Future<bool> _navigate(Uri uri, {required String windowName}) =>
    launchUrl(uri, webOnlyWindowName: windowName);

/// The authenticated request finishes after the click, so use the same tab.
Future<bool> openWebPremiumCheckout(
  String url, {
  WebPremiumNavigator? navigate,
}) => (navigate ?? _navigate)(premiumCheckoutUri(url), windowName: '_self');
