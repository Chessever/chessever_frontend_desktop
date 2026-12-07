import 'dart:async';

import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/services/billing/collection_checkout_return.dart';
import 'package:chessever/desktop/widgets/collections/collection_purchase_dialog.dart'
    show resumeCollectionCheckoutReturn;
import 'package:chessever/web/web_url_sync.dart';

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
