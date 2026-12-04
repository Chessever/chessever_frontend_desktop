// CONTRACT §11.1: the fifth mode, `premium_or_paid` (Premium reads it free,
// everyone else buys it or subscribes), and the price ladder the author
// picks from.
import 'package:chessever/desktop/services/billing/collection_purchase_client.dart';
import 'package:chessever/desktop/services/collections_reader.dart';
import 'package:chessever/desktop/widgets/collections/collection_text.dart';
import 'package:chessever/repository/gamebase/collections/collection_price_ladder.dart';
import 'package:flutter_test/flutter_test.dart';

Collection _book({
  Object? offer,
  bool? contentLocked,
  bool? owned,
  Map<String, Object?>? copyRules,
}) => Collection.fromJson({
  'id': 'id-tal',
  'slug': 'tal-games',
  'kind': 'book',
  'title': 'Tal',
  'access': 'premium',
  if (offer != null) 'offer': offer,
  if (contentLocked != null) 'contentLocked': contentLocked,
  if (owned != null) 'owned': owned,
  if (copyRules != null) 'copyRules': copyRules,
});

const _premiumOrPaid = {
  'mode': 'premium_or_paid',
  'price': {'tier': 1, 'productId': 'col_0999', 'usdCents': 999},
  // Only paid_discount has one; a stray value is ignored.
  'premiumPrice': {'tier': 1, 'productId': 'col_0999', 'usdCents': 999},
};

void main() {
  group('the mode', () {
    test('reads and writes premium_or_paid', () {
      expect(
        CollectionMode.tryParse('premium_or_paid'),
        CollectionMode.premiumOrPaid,
      );
      expect(CollectionMode.premiumOrPaid.apiValue, 'premium_or_paid');
      for (final mode in CollectionMode.values) {
        expect(CollectionMode.tryParse(mode.apiValue), mode);
      }
    });

    test('is a sold mode that Premium also opens', () {
      expect(CollectionMode.premiumOrPaid.isPaid, isTrue);
      expect(CollectionMode.premiumOrPaid.premiumReads, isTrue);
      expect(CollectionMode.premiumOrPaid.hasPremiumPrice, isFalse);
      expect(CollectionMode.premium.premiumReads, isTrue);
      expect(CollectionMode.paid.premiumReads, isFalse);
      expect(CollectionMode.paidDiscount.premiumReads, isFalse);
      expect(CollectionMode.free.isPaid, isFalse);
    });

    test('the offer keeps its price and no Premium price', () {
      final book = _book(offer: _premiumOrPaid);
      expect(book.mode, CollectionMode.premiumOrPaid);
      expect(book.offer!.price!.usdCents, 999);
      expect(book.offer!.premiumPrice, isNull);
      expect(book.priceForViewer!.label, r'$9.99');
      expect(book.isPremium, isFalse);
    });

    test('a client that knew only four modes reads the legacy access', () {
      // What an older build does with an unknown mode: the offer is
      // ignored, `access: premium` decides.
      final book = _book(offer: {'mode': 'something_new'});
      expect(book.offer, isNull);
      expect(book.mode, CollectionMode.premium);
    });
  });

  group('the lock', () {
    bool locked(
      Collection book, {
      bool subscribed = false,
      bool loading = false,
      Set<String> owned = const {},
    }) => isCollectionLocked(
      book,
      isSubscribed: subscribed,
      subscriptionLoading: loading,
      ownedIds: owned,
    );

    test('Premium opens it; a free reader stays locked', () {
      final row = _book(offer: _premiumOrPaid);
      expect(locked(row, subscribed: true), isFalse);
      expect(locked(row), isTrue);
      // No flash of a lock while the membership loads.
      expect(locked(row, loading: true), isFalse);
    });

    test("the server's verdict wins, and a buyer keeps it", () {
      expect(
        locked(
          _book(offer: _premiumOrPaid, contentLocked: true),
          subscribed: true,
        ),
        isTrue,
      );
      expect(
        locked(_book(offer: _premiumOrPaid, contentLocked: false)),
        isFalse,
      );
      expect(locked(_book(offer: _premiumOrPaid), owned: {'id-tal'}), isFalse);
      expect(locked(_book(offer: _premiumOrPaid, owned: true)), isFalse);
    });

    test('a paid book still never opens on Premium alone', () {
      final paid = _book(
        offer: {
          'mode': 'paid',
          'price': {'tier': 3, 'productId': 'col_2999', 'usdCents': 2999},
        },
      );
      expect(locked(paid, subscribed: true), isTrue);
    });
  });

  group('the words', () {
    test(r'"$X, free with Premium"', () {
      final book = _book(offer: _premiumOrPaid);
      expect(
        collectionOfferNote(book, owned: false, sells: true),
        r'$9.99, free with Premium',
      );
      expect(
        collectionAboutOfferLine(book, owned: false, sells: true),
        r'$9.99, free with Premium',
      );
      expect(
        collectionOfferNote(book, owned: false, sells: true, usdPrices: false),
        'Free with Premium',
      );
      expect(collectionOfferNote(book, owned: true, sells: true), 'Owned');
      expect(collectionLockedBadge(book), 'Premium or buy');
      expect(collectionUnlockLabel(book), r'Buy for $9.99');
    });

    test('the buyer copy line follows the rules', () {
      Map<String, Object?> rules(bool buyers, String analysis) => {
        'copy': {'free': false, 'premium': false, 'buyers': buyers},
        'save': {'free': false, 'premium': false, 'buyers': true},
        'analysis': analysis,
      };
      expect(collectionBuyerCopyLine(_book()), isNull);
      expect(
        collectionBuyerCopyLine(_book(copyRules: rules(true, 'full'))),
        'You can copy the PGN',
      );
      expect(
        collectionBuyerCopyLine(_book(copyRules: rules(true, 'moves'))),
        'You can copy the moves, without the analysis',
      );
      expect(
        collectionBuyerCopyLine(_book(copyRules: rules(false, 'full'))),
        'The PGN stays in ChessEver',
      );
    });
  });

  test('premium_included is its own refusal', () {
    const refusal = CollectionPurchaseException(
      'premium_included',
      statusCode: 409,
    );
    expect(refusal.premiumIncluded, isTrue);
    expect(refusal.alreadyOwned, isFalse);
    expect(refusal.isTransient, isFalse);
  });

  group('the ladder (CONTRACT §1)', () {
    test('the table', () {
      const table = {
        1: ('col_0999', 999),
        2: ('col_1999', 1999),
        3: ('col_2999', 2999),
        9: ('col_8999', 8999),
        10: ('col_9999', 9999),
        11: ('col_10999', 10999),
        40: ('col_39999', 39999),
      };
      for (final MapEntry(key: tier, value: (id, cents)) in table.entries) {
        expect(collectionTierUsdCents(tier), cents, reason: '$tier');
        expect(collectionTierProductId(tier), id, reason: '$tier');
        expect(collectionTierFromProductId(id), tier, reason: id);
        expect(collectionTierFromProductId('mac_$id'), tier, reason: id);
      }
      expect(collectionLadderTiers, hasLength(40));
      expect(collectionTierLabel(1), r'$9.99');
      expect(collectionTierLabel(40), r'$399.99');
    });

    test('anything off the ladder is null', () {
      for (final id in [
        'col_999',
        'col_00999',
        'col_1000',
        'col_40999',
        'col_0499',
        'mac_col_',
        'premium',
        '',
        null,
      ]) {
        expect(collectionTierFromProductId(id), isNull, reason: '$id');
      }
      expect(() => collectionTierUsdCents(0), throwsRangeError);
      expect(() => collectionTierUsdCents(41), throwsRangeError);
    });
  });
}
