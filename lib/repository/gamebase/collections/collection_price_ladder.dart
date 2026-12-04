/// The price ladder a sold collection's prices come from (CONTRACT §1):
/// tier n (1-40) costs `999 + (n-1)*1000` US cents, from $9.99 to $399.99.
///
/// The apps never compute what a reader pays; the server quotes it. This
/// copy only lists the tiers an author picks from when publishing, so the
/// form and the server name the same prices.
library;

import 'package:chessever/repository/gamebase/collections/collection_offer.dart';

/// How many steps the ladder has.
const int kCollectionLadderTiers = 40;

/// Whether [tier] is a step of the ladder.
bool isCollectionLadderTier(int? tier) =>
    tier != null && tier >= 1 && tier <= kCollectionLadderTiers;

/// The price of [tier] in US cents: 1 -> 999, 40 -> 39999.
int collectionTierUsdCents(int tier) {
  if (!isCollectionLadderTier(tier)) {
    throw RangeError.range(tier, 1, kCollectionLadderTiers, 'tier');
  }
  return 999 + (tier - 1) * 1000;
}

/// The store and Stripe product of [tier]: `col_0999` ... `col_39999`.
String collectionTierProductId(int tier) =>
    'col_${collectionTierUsdCents(tier).toString().padLeft(4, '0')}';

/// The tier of a ladder product id, with or without the Mac App Store
/// `mac_` prefix. Null for anything off the ladder.
int? collectionTierFromProductId(String? productId) {
  final id = productId?.trim() ?? '';
  final match = RegExp(r'^(?:mac_)?col_(\d{4,5})$').firstMatch(id);
  if (match == null) return null;
  final cents = int.parse(match.group(1)!);
  if (cents < 999 || (cents - 999) % 1000 != 0) return null;
  final tier = (cents - 999) ~/ 1000 + 1;
  if (!isCollectionLadderTier(tier)) return null;
  // `col_999` is not the spelling: four digits at least, no extra zeros.
  return collectionTierProductId(tier) == id.replaceFirst('mac_', '')
      ? tier
      : null;
}

/// "$29.99" for [tier].
String collectionTierLabel(int tier) =>
    formatCollectionUsd(collectionTierUsdCents(tier));

/// Every tier, lowest first.
List<int> get collectionLadderTiers => [
  for (var tier = 1; tier <= kCollectionLadderTiers; tier++) tier,
];
