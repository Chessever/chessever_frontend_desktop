import 'package:web/web.dart' as web;

import 'package:chessever/desktop/services/billing/collection_checkout_return.dart';
import 'package:chessever/web/web_mount.dart';

/// The browser: Checkout replaces this page in the same tab. A location
/// change made after an `await` is never caught by a popup blocker.
Future<bool> openCollectionCheckoutPage(Uri checkout) async {
  web.window.location.assign(checkout.toString());
  return true;
}

/// Whether opening Checkout leaves this page (the browser) or not (desktop).
const bool collectionCheckoutLeavesPage = true;

/// Reads a return from Checkout off the address bar and strips its keys, so
/// neither a reload nor WebUrlSync (which pins the arrival URL) ever sees
/// them again. Runs before the app starts.
CollectionCheckoutReturn? takeWebCollectionCheckoutReturn() {
  try {
    final href = Uri.parse(web.window.location.href);
    final query = href.queryParameters;
    if (!query.containsKey(kCollectionPurchaseParam) &&
        !query.containsKey(kCollectionSessionParam)) {
      return null;
    }
    final parsed = parseWebCollectionCheckoutReturn(
      webAppUri(href, webMountPath),
    );
    final stripped = stripCollectionCheckoutParams(href);
    final local =
        '${stripped.path}${stripped.hasQuery ? '?${stripped.query}' : ''}'
        '${stripped.hasFragment ? '#${stripped.fragment}' : ''}';
    web.window.history.replaceState(web.window.history.state, '', local);
    return parsed;
  } catch (_) {
    // A malformed address is never a reason to stop the app.
    return null;
  }
}
