/// The store side of a collection purchase in the Mac App Store edition
/// (CONTRACT §9): Apple in-app purchase through RevenueCat
/// ([MacAppStoreBilling], the Mac App Store key, a permanent account). A
/// fake stands in for it in tests.
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show PlatformException;
import 'package:purchases_flutter/purchases_flutter.dart';

import 'package:chessever/desktop/services/billing/mac_app_store_billing.dart';

/// One collection product as the store lists it.
@immutable
class CollectionStoreProduct {
  const CollectionStoreProduct({
    required this.productId,
    required this.priceString,
    this.native,
  });

  final String productId;

  /// The store's own localized price ("€27,99"). The store edition never
  /// shows the ladder's US dollars.
  final String priceString;

  /// The SDK's product, handed back to the store to buy it.
  final Object? native;
}

/// How one store purchase of a collection product ended. A collection
/// product is a consumable on no entitlement: success is a store
/// transaction, and ownership is the server ledger's to grant.
sealed class CollectionStorePurchase {
  const CollectionStorePurchase();
}

/// The store charged the reader. [transactionId] is the store's id for it
/// (empty in the rare answer that carries none: the server reconciles it).
final class CollectionStorePurchased extends CollectionStorePurchase {
  const CollectionStorePurchased({
    required this.transactionId,
    required this.productId,
  });

  final String transactionId;
  final String productId;
}

/// The reader backed out of the store's sheet.
final class CollectionStoreCancelled extends CollectionStorePurchase {
  const CollectionStoreCancelled();
}

/// The store holds the payment for approval (Ask to Buy, a slow method).
final class CollectionStorePending extends CollectionStorePurchase {
  const CollectionStorePending();
}

/// The store still holds an earlier purchase of this product unfinished:
/// sync, ask the server to reconcile, then try once more.
final class CollectionStoreAlreadyPurchased extends CollectionStorePurchase {
  const CollectionStoreAlreadyPurchased();
}

/// Anything else, by its store error [code].
final class CollectionStoreFailed extends CollectionStorePurchase {
  const CollectionStoreFailed(this.code, [this.message]);

  final String code;
  final String? message;
}

/// The store a collection is bought in.
abstract interface class CollectionStore {
  /// The store's listing of [productId], or null when it has none.
  Future<CollectionStoreProduct?> loadProduct(String productId);

  /// Buys [product]. Never throws: every outcome is a value.
  Future<CollectionStorePurchase> purchase(CollectionStoreProduct product);

  /// Hands unfinished store transactions to RevenueCat.
  Future<void> syncPurchases();

  /// This account's collection transactions in the SDK's customer info.
  Future<Set<String>> collectionTransactionIds();

  /// Whether the store SDK is already set up for an account in this
  /// session, so reading [collectionTransactionIds] configures nothing.
  bool get sdkReady;
}

/// [CollectionStore] on the Mac App Store, through [MacAppStoreBilling].
class MacAppStoreCollectionStore implements CollectionStore {
  MacAppStoreCollectionStore([MacAppStoreBilling? billing])
    : _billing = billing ?? MacAppStoreBilling.instance;

  final MacAppStoreBilling _billing;

  @override
  Future<CollectionStoreProduct?> loadProduct(String productId) async {
    try {
      final product = await _billing.collectionProduct(productId);
      if (product == null) return null;
      return CollectionStoreProduct(
        productId: product.identifier,
        priceString: product.priceString,
        native: product,
      );
    } catch (e) {
      debugPrint('[Collections] store product $productId: $e');
      return null;
    }
  }

  @override
  Future<CollectionStorePurchase> purchase(
    CollectionStoreProduct product,
  ) async {
    final native = product.native;
    if (native is! StoreProduct) {
      return const CollectionStoreFailed('no_product');
    }
    try {
      final transaction = await _billing.purchaseCollection(native);
      return CollectionStorePurchased(
        transactionId: transaction.transactionIdentifier,
        productId: transaction.productIdentifier,
      );
    } catch (e) {
      return collectionStoreOutcomeForError(e);
    }
  }

  @override
  Future<void> syncPurchases() async {
    try {
      await _billing.syncCollectionPurchases();
    } catch (e) {
      debugPrint('[Collections] store sync failed: $e');
    }
  }

  @override
  bool get sdkReady => _billing.isConfigured;

  @override
  Future<Set<String>> collectionTransactionIds() async {
    try {
      return await _billing.collectionTransactionIds();
    } catch (e) {
      debugPrint('[Collections] store transactions unavailable: $e');
      return const <String>{};
    }
  }
}

/// How a thrown purchase error reads for a collection product: the phone's
/// mapping (`RevenueCatService.collectionPurchaseOutcomeForError`).
@visibleForTesting
CollectionStorePurchase collectionStoreOutcomeForError(Object error) {
  PurchasesErrorCode? code;
  if (error is PurchasesErrorCode) {
    code = error;
  } else if (error is PlatformException) {
    try {
      code = PurchasesErrorHelper.getErrorCode(error);
    } catch (_) {
      code = null;
    }
    if (code == null || code == PurchasesErrorCode.unknownError) {
      final text = '${error.code} ${error.message}'.toLowerCase();
      if (text.contains('cancel')) return const CollectionStoreCancelled();
    }
  } else if (error is StateError) {
    // MacAppStoreBilling's account guard: signed out, a guest, or the
    // account changed under the purchase.
    return CollectionStoreFailed('account', error.message);
  }
  return switch (code) {
    PurchasesErrorCode.purchaseCancelledError =>
      const CollectionStoreCancelled(),
    PurchasesErrorCode.paymentPendingError => const CollectionStorePending(),
    PurchasesErrorCode.productAlreadyPurchasedError =>
      const CollectionStoreAlreadyPurchased(),
    final PurchasesErrorCode c => CollectionStoreFailed(
      c.name,
      error is PlatformException ? error.message : null,
    ),
    null => CollectionStoreFailed(error.runtimeType.toString(), '$error'),
  };
}
