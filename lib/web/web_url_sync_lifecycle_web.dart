import 'dart:async';

import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:web/web.dart' as web;

import 'package:chessever/desktop/services/billing/collection_checkout_return.dart';
import 'package:chessever/desktop/widgets/collections/collection_purchase_dialog.dart'
    show resumeCollectionCheckoutReturn;
import 'package:chessever/web/web_url_sync.dart';
import 'package:chessever/web/web_mount.dart';
import 'package:chessever/desktop/news/news_links.dart';

Future<void> startWebUrlSync(ProviderContainer container) async {
  await WebUrlSync.start(container);
  // The tab came back from a collection's Checkout: the collection's page is
  // open now (its address was the return URL, stripped at boot). Confirm with
  // the server before anything is celebrated.
  final pending = PendingCollectionCheckoutReturn.take();
  if (pending != null) {
    unawaited(resumeCollectionCheckoutReturn(container, pending));
  }
}

void stopWebUrlSync() => WebUrlSync.stop();

bool goBackFromWebWorkspace() => WebUrlSync.goBackFromWorkspace();

/// Gives a signed-out article its canonical slug without adding a Back entry.
void replacePublicNewsArticlePath(NewsLink arrival, String canonicalPath) {
  final location = Uri.parse(web.window.location.href);
  final current = webAppUri(location, webMountPath);
  final link = NewsLink.fromAppLocation(current);
  if (link == null ||
      link.key != arrival.key ||
      current.path == canonicalPath) {
    return;
  }
  final canonical = location.replace(
    path: webBrowserPath(canonicalPath, webMountPath),
  );
  web.window.history.replaceState(
    web.window.history.state,
    '',
    canonical.toString(),
  );
}

/// Gives an open overlay its own browser Back entry (see
/// [WebUrlSync.openOverlay]). Pass the result to [closeWebOverlayEntry].
Object? openWebOverlayEntry(void Function() close) {
  WebUrlSync.openOverlay(close);
  return close;
}

void closeWebOverlayEntry(Object? entry) {
  if (entry is void Function()) WebUrlSync.closeOverlay(entry);
}
