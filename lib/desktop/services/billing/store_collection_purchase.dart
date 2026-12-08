/// Buying a collection in the Mac App Store edition (CONTRACT §9), on the
/// phone's path (§4 steps 1 to 6): `status`, the store's localized price,
/// `intent`, the store purchase of the `mac_` product, the persisted pair,
/// and the `claim` with backoff. The re-read until the collection opens and
/// the celebration belong to the dialog.
///
/// Also the recovery at start: a purchase the server has not credited (the
/// app quit between the store and the claim, the store held the payment
/// for approval, the claim ran out of tries) is claimed or reconciled once
/// per session, and only when this Mac has a reason to ask.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/auth/desktop_access_providers.dart';
import 'package:chessever/desktop/services/billing/collection_purchase_client.dart';
import 'package:chessever/desktop/services/billing/collection_purchase_ledger.dart';
import 'package:chessever/desktop/services/billing/collection_store.dart';
import 'package:chessever/desktop/services/collections_reader.dart';
import 'package:chessever/repository/gamebase/collections/collection_price_ladder.dart';
import 'package:chessever/services/analytics/analytics_service.dart';

/// Records the funnel in Amplitude. Revenue is counted on the server.
typedef CollectionPurchaseAnalytics =
    void Function(String event, Map<String, Object?> properties);

void desktopCollectionPurchaseAnalytics(
  String event,
  Map<String, Object?> properties,
) {
  final cleaned = {
    for (final e in properties.entries)
      if (e.value != null) e.key: e.value!,
  };
  AnalyticsService.instance.trackEventDetached(event, properties: cleaned);
  // CONTRACT §11.5 names the funnel's end "Completed"; "Collection
  // Purchased" (§4) stays for the dashboards built on it.
  if (event == kCollectionPurchased) {
    AnalyticsService.instance.trackEventDetached(
      kCollectionPurchaseCompleted,
      properties: cleaned,
    );
  }
}

const String kCollectionPurchaseStarted = 'Collection Purchase Started';
const String kCollectionPurchased = 'Collection Purchased';
const String kCollectionPurchaseCompleted = 'Collection Purchase Completed';
const String kCollectionPurchaseFailed = 'Collection Purchase Failed';

/// The properties every collection purchase event carries (CONTRACT
/// §11.5): `collection_id`, `price_tier`, `price_kind`, `provider` and
/// `surface`, plus the slug and mode. Null values are dropped when sent.
Map<String, Object?> collectionPurchaseEventProps({
  required Collection collection,
  required String provider,
  String? surface,
  CollectionPurchaseStatus? status,
}) {
  final productId =
      status?.price?.productId ?? collection.priceForViewer?.productId;
  final viewerPrice = status?.viewerPrice ?? collection.viewerPrice;
  return {
    'collection_id': collection.id.isEmpty ? null : collection.id,
    'collection_slug': collection.slug,
    'mode': (status?.mode ?? collection.mode).apiValue,
    'price_tier':
        collectionTierFromProductId(productId) ??
        collection.priceForViewer?.tier,
    'price_kind': viewerPrice?.name,
    'product_id': productId,
    'usd_cents': status?.price?.usdCents ?? collection.priceForViewer?.usdCents,
    'provider': provider,
    'surface': surface,
  };
}

/// What the store edition's buy dialog shows: the server's status with the
/// store's own prices.
@immutable
class StoreCollectionQuote {
  const StoreCollectionQuote({
    required this.status,
    this.buy,
    this.full,
    this.premium,
    this.storeUnavailable = false,
  });

  final CollectionPurchaseStatus status;

  /// The product this reader buys, at the price the server set for them.
  final CollectionStoreProduct? buy;

  /// The full price's product (a discount's "without Premium" line).
  final CollectionStoreProduct? full;

  /// The Premium price's product (a discount's member price).
  final CollectionStoreProduct? premium;

  /// The store did not list the product to buy: a retry, never a price.
  final bool storeUnavailable;

  bool get owned => status.owned;
  bool get forSale => status.isForSale;
  bool get salesOpen => status.salesOpen;
  bool get hasCredit => status.credit != null;
}

/// How one press on Buy ended.
enum CollectionBuyResult {
  /// The server granted the collection (a purchase, a credit, or one the
  /// reader already owned).
  granted,

  /// The store charged the reader and the server has not credited it yet.
  /// The pair stays persisted for the next start.
  awaitingStore,

  /// The store holds the payment for approval.
  paymentPending,

  cancelled,

  /// The store would not list or sell the product.
  storeUnavailable,

  salesClosed,
  notForSale,
  signInRequired,

  /// A Premium member's membership already opens this `premium_or_paid`
  /// collection (409 `premium_included`): nothing was charged, and the
  /// collection is read again.
  premiumIncluded,

  /// Restore found no purchase of this collection for the account.
  nothingToRestore,
  failed,
}

/// Steps 1 to 6 of a store purchase.
class StoreCollectionPurchaseFlow {
  StoreCollectionPurchaseFlow({
    required this.client,
    required this.store,
    required this.ledger,
    required this.userId,
    this.analytics = desktopCollectionPurchaseAnalytics,
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now;

  final CollectionPurchaseClient client;
  final CollectionStore store;
  final CollectionPurchaseLedger ledger;

  /// The signed-in permanent account, or null.
  final String? Function() userId;
  final CollectionPurchaseAnalytics analytics;
  final DateTime Function() _now;

  /// The key the function knows the collection by.
  static String keyOf(Collection c) => c.slug.isNotEmpty ? c.slug : c.id;

  String _product(String id) => collectionStoreProductId(client.channel, id);

  Map<String, Object?> _props(
    Collection c, [
    StoreCollectionQuote? quote,
    String? surface,
  ]) => {
    ...collectionPurchaseEventProps(
      collection: c,
      provider: client.channel,
      surface: surface,
      status: quote?.status,
    ),
    'channel': client.channel,
  };

  /// Steps 1 and 2: the server's status, then the store's listing of each
  /// product the dialog names.
  Future<StoreCollectionQuote> quote(Collection c) async {
    final status = await client.status(keyOf(c));
    if (!status.isForSale || status.owned || !status.salesOpen) {
      return StoreCollectionQuote(status: status);
    }
    final buyId = status.price?.productId;
    final fullId = status.full?.productId;
    final premiumId = status.premium?.productId;
    final ids = {
      for (final id in [buyId, fullId, premiumId])
        if (id != null) _product(id),
    };
    final listed = <String, CollectionStoreProduct?>{};
    await Future.wait([
      for (final id in ids)
        store
            .loadProduct(id)
            .then((p) => listed[id] = p, onError: (Object _) => null),
    ]);
    final buy = buyId == null ? null : listed[_product(buyId)];
    return StoreCollectionQuote(
      status: status,
      buy: buy,
      full: fullId == null ? null : listed[_product(fullId)],
      premium: premiumId == null ? null : listed[_product(premiumId)],
      // A credit buys without the store, so it never waits on it.
      storeUnavailable: buy == null && status.credit == null,
    );
  }

  /// Steps 3 to 6. [quote] is what the dialog showed.
  Future<CollectionBuyResult> buy(
    Collection c,
    StoreCollectionQuote quote, {
    bool retried = false,
    String? surface,
  }) async {
    final user = userId();
    if (user == null) return CollectionBuyResult.signInRequired;
    final props = _props(c, quote, surface);
    if (!retried) analytics(kCollectionPurchaseStarted, props);
    CollectionBuyResult fail(String reason, CollectionBuyResult result) {
      analytics(kCollectionPurchaseFailed, {...props, 'reason': reason});
      return result;
    }

    final CollectionPurchaseIntent intent;
    try {
      intent = await client.intent(keyOf(c));
    } on CollectionPurchaseException catch (e) {
      if (e.alreadyOwned) {
        analytics(kCollectionPurchased, {...props, 'via': 'already_owned'});
        return CollectionBuyResult.granted;
      }
      if (e.premiumIncluded) {
        return fail(e.code, CollectionBuyResult.premiumIncluded);
      }
      if (e.salesClosed) return fail(e.code, CollectionBuyResult.salesClosed);
      if (e.notForSale) return fail(e.code, CollectionBuyResult.notForSale);
      if (e.signInRequired) {
        return fail(e.code, CollectionBuyResult.signInRequired);
      }
      return fail(e.code, CollectionBuyResult.failed);
    } catch (_) {
      return fail('intent_error', CollectionBuyResult.failed);
    }

    switch (intent) {
      case CollectionIntentGranted(:final via):
        analytics(kCollectionPurchased, {...props, 'via': via});
        return CollectionBuyResult.granted;
      case CollectionIntentCreated(:final intentId, :final productId):
        var product = quote.buy;
        if (product == null || product.productId != productId) {
          // The price changed since the dialog opened: buy what the server
          // asks for, never the product the dialog showed.
          product = await store.loadProduct(productId);
        }
        if (product == null) {
          return fail(
            'store_unavailable',
            CollectionBuyResult.storeUnavailable,
          );
        }
        final pending = UnclaimedCollectionPurchase(
          userId: user,
          intentId: intentId,
          productId: productId,
          collection: keyOf(c),
          createdAt: _now(),
        );
        // Written before the store sheet opens: an app quit under it still
        // reconciles at the next start.
        await ledger.remember(pending);
        final outcome = await store.purchase(product);
        switch (outcome) {
          case CollectionStorePurchased(:final transactionId):
            if (transactionId.isEmpty) {
              return _reconcileFor(c, props, intentId);
            }
            await ledger.remember(pending.withTransaction(transactionId));
            return _claim(c, props, user, intentId, transactionId);
          case CollectionStorePending():
            // Kept without a transaction: the server's reconcile (or the
            // store webhook) credits it once the store approves.
            return fail('payment_pending', CollectionBuyResult.paymentPending);
          case CollectionStoreCancelled():
            await ledger.forget(intentId);
            return CollectionBuyResult.cancelled;
          case CollectionStoreAlreadyPurchased():
            await ledger.forget(intentId);
            if (retried) {
              return fail('already_purchased', CollectionBuyResult.failed);
            }
            await store.syncPurchases();
            final reconciled = await _reconcileQuietly();
            if (reconciled != null && reconciled.grants(keyOf(c))) {
              analytics(kCollectionPurchased, {...props, 'via': 'reconcile'});
              return CollectionBuyResult.granted;
            }
            return buy(c, quote, retried: true, surface: surface);
          case CollectionStoreFailed(:final code):
            await ledger.forget(intentId);
            return fail(code, CollectionBuyResult.storeUnavailable);
        }
    }
  }

  Future<CollectionBuyResult> _claim(
    Collection c,
    Map<String, Object?> props,
    String user,
    String intentId,
    String transactionId,
  ) async {
    try {
      final result = await client.claimWithRetry(intentId, transactionId);
      if (result is CollectionClaimGranted) {
        await ledger.forget(intentId);
        await ledger.confirm(user, [transactionId]);
        analytics(kCollectionPurchased, {...props, 'via': 'store'});
        return CollectionBuyResult.granted;
      }
      analytics(kCollectionPurchaseFailed, {
        ...props,
        'reason': 'claim_pending',
      });
      return CollectionBuyResult.awaitingStore;
    } on CollectionPurchaseException catch (e) {
      // Refused for good: the server's reconcile and the store webhook
      // still see the transaction, so nothing of the reader's is lost.
      await ledger.forget(intentId);
      analytics(kCollectionPurchaseFailed, {...props, 'reason': e.code});
      return CollectionBuyResult.awaitingStore;
    }
  }

  Future<CollectionBuyResult> _reconcileFor(
    Collection c,
    Map<String, Object?> props,
    String intentId,
  ) async {
    final reconciled = await _reconcileQuietly();
    if (reconciled != null && reconciled.grants(keyOf(c))) {
      await ledger.forget(intentId);
      analytics(kCollectionPurchased, {...props, 'via': 'reconcile'});
      return CollectionBuyResult.granted;
    }
    return CollectionBuyResult.awaitingStore;
  }

  /// "Restore purchase": the store's own record of this account's
  /// purchases is synced, the server matches what it has not recorded, and
  /// the status says whether the account owns [c] now.
  Future<CollectionBuyResult> restore(Collection c) async {
    if (userId() == null) return CollectionBuyResult.signInRequired;
    try {
      await store.syncPurchases();
    } catch (e) {
      debugPrint('[Collections] store sync failed: $e');
    }
    final reconciled = await _reconcileQuietly();
    if (reconciled != null && reconciled.grants(keyOf(c))) {
      analytics(kCollectionPurchased, {..._props(c), 'via': 'restore'});
      return CollectionBuyResult.granted;
    }
    try {
      final status = await client.status(keyOf(c));
      if (status.owned) return CollectionBuyResult.granted;
      return CollectionBuyResult.nothingToRestore;
    } on CollectionPurchaseException catch (e) {
      if (e.signInRequired) return CollectionBuyResult.signInRequired;
      return CollectionBuyResult.failed;
    } catch (_) {
      return CollectionBuyResult.failed;
    }
  }

  Future<CollectionReconcileResult?> _reconcileQuietly() async {
    try {
      final result = await client.reconcile();
      final user = userId();
      if (user != null) {
        // Every collection transaction the server has now seen.
        await ledger.confirm(user, await store.collectionTransactionIds());
      }
      return result;
    } catch (e) {
      debugPrint('[Collections] reconcile failed: $e');
      return null;
    }
  }
}

/// Credits, at the start of a session, a store purchase the server has not
/// seen. It costs nothing for almost every reader: the server is asked only
/// when this Mac persisted an unclaimed purchase, or when the store SDK
/// holds a `mac_col_` transaction this Mac never saw confirmed (the phone's
/// guard, CONTRACT §4 "Reconcile at start").
class StoreCollectionPurchaseRecovery {
  StoreCollectionPurchaseRecovery({
    required this.client,
    required this.store,
    required this.ledger,
  });

  final CollectionPurchaseClient client;
  final CollectionStore store;
  final CollectionPurchaseLedger ledger;

  /// Runs once for [userId]. True when the server granted anything, so the
  /// caller refreshes what the reader owns.
  Future<bool> run(String userId) async {
    var granted = false;
    var reconcileNeeded = false;
    final pairs = await ledger.unclaimed(userId);
    for (final pair in pairs) {
      final txn = pair.transactionId;
      if (txn == null) {
        // Still pending in the store: only the server's reconcile sees it
        // once the store approves.
        reconcileNeeded = true;
        continue;
      }
      try {
        final result = await client.claim(pair.intentId, txn);
        if (result is CollectionClaimGranted) {
          granted = true;
          await ledger.forget(pair.intentId);
          await ledger.confirm(userId, [txn]);
        } else {
          reconcileNeeded = true;
        }
      } on CollectionPurchaseException catch (e) {
        if (e.isTransient) return granted;
        // Refused for good (claimed elsewhere, or not this account's): the
        // reconcile below still matches the transaction if it is unrecorded.
        await ledger.forget(pair.intentId);
        reconcileNeeded = true;
      }
    }

    final confirmed = await ledger.confirmedTransactions(userId);
    // Reading the SDK sets RevenueCat up for the account when nothing has
    // yet, which a Mac App Store start never did before collections were
    // sold there. So the SDK is read only where this Mac has bought a
    // collection for this account, or the SDK is already set up this
    // session. A purchase from anywhere else is the server's webhook's.
    final readSdk = store.sdkReady || pairs.isNotEmpty || confirmed.isNotEmpty;
    final seen =
        readSdk ? await store.collectionTransactionIds() : const <String>{};
    if (seen.difference(confirmed).isNotEmpty) reconcileNeeded = true;
    if (!reconcileNeeded) return granted;

    try {
      final result = await client.reconcile();
      if (result.granted.isNotEmpty) granted = true;
      await ledger.confirm(userId, seen);
      // A pending payment the reconcile settled is no longer pending.
      for (final pair in await ledger.unclaimed(userId)) {
        if (pair.transactionId == null && result.grants(pair.collection)) {
          await ledger.forget(pair.intentId);
        }
      }
    } on CollectionPurchaseException catch (e) {
      debugPrint('[Collections] start reconcile refused: $e');
    }
    return granted;
  }
}

/// The store a collection is bought in. Tests hand in a fake.
final collectionStoreProvider = Provider<CollectionStore>(
  (_) => MacAppStoreCollectionStore(),
);

/// The store purchase flow for the signed-in account. Only the Mac App
/// Store edition ever builds one.
final storeCollectionPurchaseFlowProvider =
    Provider<StoreCollectionPurchaseFlow>((ref) {
      return StoreCollectionPurchaseFlow(
        client: ref.watch(collectionPurchaseClientProvider),
        store: ref.watch(collectionStoreProvider),
        ledger: ref.watch(collectionPurchaseLedgerProvider),
        userId: () {
          final snapshot = ref.read(desktopEntitlementProvider);
          return snapshot.hasPermanentAccount ? snapshot.accountId : null;
        },
      );
    });

/// How long after the first frame the recovery waits, so it never competes
/// with the first screen. Six seconds, as the phone waits.
final storeCollectionRecoveryDelayProvider = Provider<Duration>(
  (_) => const Duration(seconds: 6),
);

/// Watched from the desktop shell: in the Mac App Store edition only (the
/// browser and the website downloads never take this path: the client's
/// channel puts `kIsWeb` before `isMacAppStore`), runs the recovery once per
/// signed-in permanent account.
final storeCollectionPurchaseRecoveryProvider = Provider<void>((ref) {
  final client = ref.watch(collectionPurchaseClientProvider);
  if (!client.usesStore) return;
  final account = ref.watch(
    desktopEntitlementProvider.select(
      (s) => s.hasPermanentAccount ? s.accountId : null,
    ),
  );
  if (account == null) return;
  var disposed = false;
  final timer = Timer(ref.read(storeCollectionRecoveryDelayProvider), () async {
    if (disposed) return;
    final recovery = StoreCollectionPurchaseRecovery(
      client: client,
      store: ref.read(collectionStoreProvider),
      ledger: ref.read(collectionPurchaseLedgerProvider),
    );
    try {
      final granted = await recovery.run(account);
      if (granted && !disposed) ref.invalidate(ownedCollectionIdsProvider);
    } catch (e) {
      debugPrint('[Collections] start recovery failed: $e');
    }
  });
  ref.onDispose(() {
    disposed = true;
    timer.cancel();
  });
});
