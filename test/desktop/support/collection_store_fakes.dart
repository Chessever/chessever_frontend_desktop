import 'package:chessever/desktop/services/billing/collection_store.dart';

/// The Mac App Store, as a collection purchase sees it.
class FakeCollectionStore implements CollectionStore {
  FakeCollectionStore({Map<String, String>? prices})
    : prices = prices ?? {'mac_col_2999': '€29,99', 'mac_col_1999': '€19,99'};

  /// Listed products and their localized prices.
  final Map<String, String> prices;

  /// What each purchase answers, in order (a purchase with none left buys).
  final List<CollectionStorePurchase> outcomes = [];

  final List<String> loaded = [];
  final List<String> purchased = [];
  int syncs = 0;

  /// The SDK's collection transactions.
  Set<String> transactions = <String>{};

  @override
  Future<CollectionStoreProduct?> loadProduct(String productId) async {
    loaded.add(productId);
    final price = prices[productId];
    if (price == null) return null;
    return CollectionStoreProduct(productId: productId, priceString: price);
  }

  @override
  Future<CollectionStorePurchase> purchase(
    CollectionStoreProduct product,
  ) async {
    purchased.add(product.productId);
    if (outcomes.isNotEmpty) return outcomes.removeAt(0);
    return CollectionStorePurchased(
      transactionId: 'txn-${purchased.length}',
      productId: product.productId,
    );
  }

  @override
  Future<void> syncPurchases() async => syncs++;

  /// Whether the SDK is already set up this session.
  bool ready = true;

  /// How often the SDK's transactions were read.
  int transactionReads = 0;

  @override
  bool get sdkReady => ready;

  @override
  Future<Set<String>> collectionTransactionIds() async {
    transactionReads++;
    return transactions;
  }
}
