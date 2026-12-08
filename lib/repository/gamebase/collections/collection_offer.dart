/// How a collection is offered: free, with Premium, or sold on its own
/// (Trello #1457, `docs/collections-marketplace/CONTRACT.md` §2.3).
///
/// The server sends `offer` only to a client that names its sales channel
/// (`offers=<channel>`). A row without `offer` reads exactly as before: its
/// legacy `access` decides between free and Premium.
library;

import 'package:flutter/foundation.dart';

/// Who reads a collection, as the team set it.
enum CollectionMode {
  /// Everyone, with no popup.
  free,

  /// Premium members (the default).
  premium,

  /// Premium members read it with nothing to pay; everyone else may buy it
  /// at one price, or subscribe (CONTRACT §11.1).
  premiumOrPaid,

  /// Buyers only, at one price, Premium members included.
  paid,

  /// Buyers only, with a lower price for Premium members.
  paidDiscount;

  /// The server's spelling (`premium_or_paid`, `paid_discount`).
  String get apiValue => switch (this) {
    premiumOrPaid => 'premium_or_paid',
    paidDiscount => 'paid_discount',
    _ => name,
  };

  /// Has a price: a purchase opens it, a buyer keeps it, and it is left out
  /// where the app does not sell. [premiumOrPaid] is one too, though
  /// Premium also opens it ([premiumReads]).
  bool get isPaid => this == premiumOrPaid || this == paid || this == paidDiscount;

  /// A Premium membership opens it with nothing to pay.
  bool get premiumReads => this == premium || this == premiumOrPaid;

  /// Has a lower price for Premium members (`premiumPriceTier`).
  bool get hasPremiumPrice => this == paidDiscount;

  /// Null for a value this build does not know. Callers then keep the
  /// legacy `access`, which an older server also sent.
  static CollectionMode? tryParse(Object? raw) => switch (raw
      ?.toString()
      .trim()
      .toLowerCase()) {
    'free' => CollectionMode.free,
    'premium' => CollectionMode.premium,
    'premium_or_paid' => CollectionMode.premiumOrPaid,
    'paid' => CollectionMode.paid,
    'paid_discount' => CollectionMode.paidDiscount,
    _ => null,
  };
}

/// The price the server expects this viewer to pay. A display hint only:
/// the purchase function decides the real price.
enum CollectionViewerPrice {
  full,
  premium;

  static CollectionViewerPrice? tryParse(Object? raw) => switch (raw
      ?.toString()
      .trim()
      .toLowerCase()) {
    'full' => CollectionViewerPrice.full,
    'premium' => CollectionViewerPrice.premium,
    _ => null,
  };
}

/// One step of the price ladder, as the server sent it. Apps never compute a
/// price; they show [usdCents] and pass the collection to the purchase
/// function, which looks the price up again.
@immutable
class CollectionPrice {
  const CollectionPrice({
    required this.tier,
    required this.productId,
    required this.usdCents,
  });

  final int tier;
  final String productId;
  final int usdCents;

  /// "$29.99".
  String get label => formatCollectionUsd(usdCents);

  /// Null unless the three fields are there and make sense.
  static CollectionPrice? tryParse(Object? raw) {
    if (raw is! Map) return null;
    final tier = _int(raw['tier']);
    final cents = _int(raw['usdCents']);
    final productId = raw['productId']?.toString().trim() ?? '';
    if (tier == null || tier < 1 || cents == null || cents <= 0) return null;
    if (productId.isEmpty) return null;
    return CollectionPrice(tier: tier, productId: productId, usdCents: cents);
  }

  @override
  bool operator ==(Object other) =>
      other is CollectionPrice &&
      other.tier == tier &&
      other.productId == productId &&
      other.usdCents == usdCents;

  @override
  int get hashCode => Object.hash(tier, productId, usdCents);
}

/// The `offer` object of a collection summary or detail. The same for every
/// viewer; who owns it and which price they see come with the detail.
@immutable
class CollectionOffer {
  const CollectionOffer({required this.mode, this.price, this.premiumPrice});

  final CollectionMode mode;

  /// Null unless [mode] is paid.
  final CollectionPrice? price;

  /// Null unless [mode] is [CollectionMode.paidDiscount].
  final CollectionPrice? premiumPrice;

  /// Null for a missing or unreadable offer, or a mode this build does not
  /// know (an older client must never guess a newer server's rule).
  static CollectionOffer? tryParse(Object? raw) {
    if (raw is! Map) return null;
    final mode = CollectionMode.tryParse(raw['mode']);
    if (mode == null) return null;
    return CollectionOffer(
      mode: mode,
      price: mode.isPaid ? CollectionPrice.tryParse(raw['price']) : null,
      premiumPrice:
          mode == CollectionMode.paidDiscount
              ? CollectionPrice.tryParse(raw['premiumPrice'])
              : null,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is CollectionOffer &&
      other.mode == mode &&
      other.price == price &&
      other.premiumPrice == premiumPrice;

  @override
  int get hashCode => Object.hash(mode, price, premiumPrice);
}

/// The lock reason (and error code) for a paid collection the viewer has
/// not bought.
const String kCollectionLockPurchaseRequired = 'purchase_required';

/// The error code for a paid collection asked for without a sales channel:
/// an older build.
const String kCollectionUpdateRequired = 'update_required';

/// The error code for a paid collection this channel does not sell.
const String kCollectionNotSoldHere = 'not_sold_here';

/// The purchase function's refusal for a Premium member asking to buy a
/// `premium_or_paid` collection: their membership already opens it
/// (CONTRACT §11.1).
const String kCollectionPremiumIncluded = 'premium_included';

/// The `offers` values (CONTRACT §2.2). Desktop and app.chessever.com sell
/// through Stripe; the Mac App Store edition sells nothing in v1.
const String kCollectionOffersStripe = 'stripe';
const String kCollectionOffersMacAppStore = 'mac_app_store';
const String kCollectionOffersAppStore = 'app_store';
const String kCollectionOffersPlayStore = 'play_store';

/// The channel a build names on every collections read. The browser is
/// checked first, so a native build takes the same branch as before.
String collectionOffersChannelFor({
  required bool isWeb,
  required bool isMacAppStore,
  bool isIOS = false,
  bool isAndroid = false,
}) {
  if (isWeb) return kCollectionOffersStripe;
  if (isMacAppStore) return kCollectionOffersMacAppStore;
  if (isIOS) return kCollectionOffersAppStore;
  if (isAndroid) return kCollectionOffersPlayStore;
  return kCollectionOffersStripe;
}

/// Whether this app can take a payment for a collection on [channel]:
/// Stripe Checkout on the website downloads and app.chessever.com, Apple
/// in-app purchase in the Mac App Store edition (CONTRACT §9). Gamebase
/// shows the Mac App Store edition a paid collection only once
/// `mac_app_store` is in its `COLLECTION_SALES_CHANNELS`, so until then
/// nothing there has a price or a buy action.
bool collectionChannelSells(String channel) =>
    channel == kCollectionOffersStripe ||
    channel == kCollectionOffersMacAppStore;

/// Whether [channel] pays through Stripe Checkout (`checkout`, `confirm`).
bool collectionChannelUsesStripe(String channel) =>
    channel == kCollectionOffersStripe;

/// Whether [channel] pays through a store's in-app purchase (`intent`,
/// `claim`, `reconcile`). The Mac App Store edition is the only one here.
bool collectionChannelUsesStore(String channel) =>
    channel == kCollectionOffersMacAppStore;

/// Whether this app may show the ladder's US dollar price on [channel]. A
/// store edition shows only the store's own localized price, read from the
/// store in the buy dialog (Apple 3.1.1): never a dollar figure in the
/// catalog, the About page or a button.
bool collectionChannelShowsUsd(String channel) =>
    channel == kCollectionOffersStripe;

/// The ladder's Mac App Store product id: `mac_` plus the `col_` id
/// (CONTRACT §9, `tierMacProductId`).
const String kCollectionMacProductPrefix = 'mac_';
const String kCollectionProductPrefix = 'col_';

/// The product a store edition buys for the ladder [productId]. The
/// purchase function already answers `mac_col_…` for `mac_app_store`; a
/// bare `col_…` id is mapped, and any other id is left alone.
String collectionStoreProductId(String channel, String productId) {
  if (channel != kCollectionOffersMacAppStore) return productId;
  if (productId.startsWith(kCollectionProductPrefix)) {
    return '$kCollectionMacProductPrefix$productId';
  }
  return productId;
}

/// Whether [productId] is a collection product on the Mac App Store
/// (`mac_col_…`).
bool isMacCollectionProductId(String productId) => productId.startsWith(
  '$kCollectionMacProductPrefix$kCollectionProductPrefix',
);

/// "$9.99", "$399.99": US dollars, always with cents.
String formatCollectionUsd(int cents) {
  final dollars = cents ~/ 100;
  final rest = (cents % 100).toString().padLeft(2, '0');
  return '\$$dollars.$rest';
}

int? _int(Object? value) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  if (value is String) return int.tryParse(value.trim());
  return null;
}
