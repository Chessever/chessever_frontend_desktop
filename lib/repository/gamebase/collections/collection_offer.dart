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

  /// Buyers only, at one price, Premium members included.
  paid,

  /// Buyers only, with a lower price for Premium members.
  paidDiscount;

  /// The server's spelling (`paid_discount`).
  String get apiValue => this == paidDiscount ? 'paid_discount' : name;

  /// Sold on its own: only a purchase opens it.
  bool get isPaid => this == paid || this == paidDiscount;

  /// Null for a value this build does not know. Callers then keep the
  /// legacy `access`, which an older server also sent.
  static CollectionMode? tryParse(Object? raw) => switch (raw
      ?.toString()
      .trim()
      .toLowerCase()) {
    'free' => CollectionMode.free,
    'premium' => CollectionMode.premium,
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

/// Whether this app can take a payment for a collection on [channel]. Only
/// the Stripe channel sells here; every other one never shows a price or a
/// buy action (Apple 3.1.1 and 3.1.3(b) in the Mac App Store edition).
bool collectionChannelSells(String channel) =>
    channel == kCollectionOffersStripe;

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
