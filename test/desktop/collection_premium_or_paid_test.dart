// CONTRACT §11.1: the fifth mode, `premium_or_paid` (Premium reads it free,
// everyone else buys it or subscribes), and the price ladder the author
// picks from.
import 'package:chessever/desktop/services/billing/collection_purchase_client.dart';
import 'package:chessever/desktop/services/collections_reader.dart';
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


  test('premium_included is its own refusal', () {
    const refusal = CollectionPurchaseException(
      'premium_included',
      statusCode: 409,
    );
    expect(refusal.premiumIncluded, isTrue);
    expect(refusal.alreadyOwned, isFalse);
    expect(refusal.isTransient, isFalse);
  });

}
