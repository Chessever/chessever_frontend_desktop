import 'package:url_launcher/url_launcher.dart';

import 'package:chessever/desktop/services/billing/collection_checkout_return.dart';

/// Desktop: Checkout opens in the system browser; the app stays open and
/// waits for the deep link or its own confirm poll.
Future<bool> openCollectionCheckoutPage(Uri checkout) =>
    launchUrl(checkout, mode: LaunchMode.externalApplication);

/// Whether opening Checkout leaves this page (the browser) or not (desktop).
const bool collectionCheckoutLeavesPage = false;

/// Desktop has no address bar to read a return from.
CollectionCheckoutReturn? takeWebCollectionCheckoutReturn() => null;
