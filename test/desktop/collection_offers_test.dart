import 'dart:convert';
import 'dart:typed_data';

import 'package:chessever/desktop/services/collections_reader.dart';
import 'package:chessever/desktop/widgets/collections/collection_text.dart';
import 'package:chessever/repository/gamebase/gamebase_repository.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, Object?> _row({
  String slug = 'tal-games',
  String access = 'premium',
  Object? offer,
  Object? owned,
  Object? viewerPrice,
  Object? contentLocked,
  String? lockReason,
}) => {
  'id': 'id-$slug',
  'slug': slug,
  'kind': 'book',
  'title': 'The Life and Games of Mikhail Tal',
  'access': access,
  if (offer != null) 'offer': offer,
  if (owned != null) 'owned': owned,
  if (viewerPrice != null) 'viewerPrice': viewerPrice,
  if (contentLocked != null) 'contentLocked': contentLocked,
  if (lockReason != null) 'lockReason': lockReason,
};

const _paidOffer = {
  'mode': 'paid',
  'price': {'tier': 3, 'productId': 'col_2999', 'usdCents': 2999},
  'premiumPrice': null,
};

const _discountOffer = {
  'mode': 'paid_discount',
  'price': {'tier': 3, 'productId': 'col_2999', 'usdCents': 2999},
  'premiumPrice': {'tier': 2, 'productId': 'col_1999', 'usdCents': 1999},
};

class _Adapter implements HttpClientAdapter {
  final List<RequestOptions> requests = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    return ResponseBody.fromString(
      jsonEncode({
        'status': 'success',
        'data': {'items': [], 'total': 0, 'limit': 40, 'offset': 0},
      }),
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  group('the offer on the wire', () {
    test('a row without an offer reads exactly as before', () {
      final premium = Collection.fromJson(_row());
      final free = Collection.fromJson(_row(access: 'free'));
      expect(premium.offer, isNull);
      expect(premium.mode, CollectionMode.premium);
      expect(premium.isPremium, isTrue);
      expect(premium.isPaid, isFalse);
      expect(premium.owned, isNull);
      expect(premium.viewerPrice, isNull);
      expect(premium.priceForViewer, isNull);
      expect(free.mode, CollectionMode.free);
      expect(free.isPremium, isFalse);
    });

    test('a paid offer keeps the legacy access and adds the price', () {
      final paid = Collection.fromJson(
        _row(offer: _paidOffer, owned: false, viewerPrice: 'full'),
      );
      expect(paid.access, CollectionAccess.premium);
      expect(paid.mode, CollectionMode.paid);
      expect(paid.isPaid, isTrue);
      expect(paid.isPremium, isFalse, reason: 'Premium never opens it');
      expect(
        paid.offer!.price,
        const CollectionPrice(tier: 3, productId: 'col_2999', usdCents: 2999),
      );
      expect(paid.offer!.premiumPrice, isNull);
      expect(paid.owned, isFalse);
      expect(paid.priceForViewer!.label, r'$29.99');
    });

    test('the Premium price is the viewer price only when the server says', () {
      final full = Collection.fromJson(
        _row(offer: _discountOffer, viewerPrice: 'full'),
      );
      final member = Collection.fromJson(
        _row(offer: _discountOffer, viewerPrice: 'premium'),
      );
      final unsaid = Collection.fromJson(_row(offer: _discountOffer));
      expect(full.mode, CollectionMode.paidDiscount);
      expect(full.priceForViewer!.usdCents, 2999);
      expect(member.priceForViewer!.usdCents, 1999);
      expect(unsaid.priceForViewer!.usdCents, 2999);
    });

    test('an unknown mode or a broken price never guesses', () {
      final future = Collection.fromJson(
        _row(offer: {'mode': 'auction', 'price': null}),
      );
      expect(future.offer, isNull);
      expect(future.mode, CollectionMode.premium);
      final broken = Collection.fromJson(
        _row(offer: {'mode': 'paid', 'price': 'cheap'}),
      );
      expect(broken.mode, CollectionMode.paid);
      expect(broken.priceForViewer, isNull);
      expect(collectionUnlockLabel(broken), 'Buy this collection');
      // A price on a mode that is not sold is ignored.
      final premium = Collection.fromJson(
        _row(offer: {'mode': 'premium', 'price': _paidOffer['price']}),
      );
      expect(premium.offer!.price, isNull);
    });

    test('the server codes are told apart', () {
      const purchase = CollectionsRequestException(
        'This collection is sold separately.',
        statusCode: 403,
        code: 'purchase_required',
      );
      const update = CollectionsRequestException(
        'x',
        statusCode: 404,
        code: 'update_required',
      );
      const notSold = CollectionsRequestException(
        'x',
        statusCode: 404,
        code: 'not_sold_here',
      );
      expect(purchase.isPurchaseGate, isTrue);
      expect(purchase.isPremiumGate, isFalse);
      expect(isCollectionAccessGate(purchase), isTrue);
      expect(isCollectionPremiumGate(purchase), isFalse);
      expect(update.isNotSoldHere, isTrue);
      expect(notSold.isNotSoldHere, isTrue);
      expect(isCollectionNotSoldHere(notSold), isTrue);
      expect(isCollectionAccessGate(notSold), isFalse);
    });

    test('dollars always carry their cents', () {
      expect(formatCollectionUsd(999), r'$9.99');
      expect(formatCollectionUsd(39999), r'$399.99');
      expect(formatCollectionUsd(1000), r'$10.00');
    });
  });

  group('the sales channel', () {
    test('the browser first, then the Mac App Store edition', () {
      expect(
        collectionOffersChannelFor(isWeb: true, isMacAppStore: true),
        'stripe',
      );
      expect(
        collectionOffersChannelFor(isWeb: false, isMacAppStore: true),
        'mac_app_store',
      );
      expect(
        collectionOffersChannelFor(isWeb: false, isMacAppStore: false),
        'stripe',
      );
      expect(collectionChannelSells('stripe'), isTrue);
      // CONTRACT §9: the Mac App Store edition sells through Apple. Gamebase
      // keeps paid collections out of it until the channel is opened.
      expect(collectionChannelSells('mac_app_store'), isTrue);
      expect(collectionChannelSells('app_store'), isFalse);
      expect(collectionChannelUsesStripe('stripe'), isTrue);
      expect(collectionChannelUsesStripe('mac_app_store'), isFalse);
      expect(collectionChannelUsesStore('mac_app_store'), isTrue);
      expect(collectionChannelUsesStore('stripe'), isFalse);
      expect(collectionChannelShowsUsd('stripe'), isTrue);
      expect(collectionChannelShowsUsd('mac_app_store'), isFalse);
    });

    test('every collections read names the channel', () async {
      for (final channel in ['stripe', 'mac_app_store']) {
        final adapter = _Adapter();
        final api = GamebaseRepository(
          Dio()..httpClientAdapter = adapter,
          baseUrl: 'https://proxy.test/functions/v1/gamebase-proxy',
          collectionOffersChannel: channel,
        );
        await api.searchCollectionBooks();
        expect(adapter.requests.single.uri.queryParameters['offers'], channel);
      }
    });
  });

  group('who reads a collection (the lock matrix)', () {
    bool locked(
      Map<String, Object?> json, {
      bool subscribed = false,
      bool loading = false,
      Set<String> owned = const {},
    }) => isCollectionLocked(
      Collection.fromJson(json),
      isSubscribed: subscribed,
      subscriptionLoading: loading,
      ownedIds: owned,
    );

    test('free is always open', () {
      expect(locked(_row(access: 'free')), isFalse);
      expect(locked(_row(access: 'free', offer: {'mode': 'free'})), isFalse);
    });

    test('Premium keeps its old rule', () {
      expect(locked(_row()), isTrue);
      expect(locked(_row(), subscribed: true), isFalse);
      expect(locked(_row(), loading: true), isFalse);
      expect(locked(_row(contentLocked: true), subscribed: true), isTrue);
      expect(locked(_row(contentLocked: false)), isFalse);
    });

    for (final offer in [_paidOffer, _discountOffer]) {
      final mode = offer['mode'];
      test('$mode: Premium and a loading membership never open it', () {
        expect(locked(_row(offer: offer)), isTrue);
        expect(locked(_row(offer: offer), subscribed: true), isTrue);
        expect(locked(_row(offer: offer), loading: true), isTrue);
      });

      test('$mode: a missing verdict stays locked, an explicit one wins', () {
        expect(
          locked(
            _row(offer: offer, lockReason: 'access_check_unavailable'),
            subscribed: true,
          ),
          isTrue,
        );
        expect(locked(_row(offer: offer, contentLocked: true)), isTrue);
        expect(locked(_row(offer: offer, contentLocked: false)), isFalse);
      });

      test('$mode: owned opens it, from the detail or the ledger', () {
        expect(locked(_row(offer: offer, owned: true)), isFalse);
        expect(locked(_row(offer: offer), owned: {'id-tal-games'}), isFalse);
        expect(locked(_row(offer: offer), owned: {'id-other'}), isTrue);
      });
    }

    test('a buyer keeps a book that went back to Premium', () {
      expect(locked(_row(), owned: {'id-tal-games'}), isFalse);
    });
  });

  group('the words', () {
    test('the unlock button names the viewer price', () {
      expect(
        collectionUnlockLabel(
          Collection.fromJson(_row(offer: _paidOffer, viewerPrice: 'full')),
        ),
        r'Buy for $29.99',
      );
      expect(
        collectionUnlockLabel(
          Collection.fromJson(
            _row(offer: _discountOffer, viewerPrice: 'premium'),
          ),
        ),
        r'Buy for $19.99',
      );
    });

    test('rows and the About page say the price or Owned, plain', () {
      final paid = Collection.fromJson(_row(offer: _paidOffer));
      expect(collectionOfferNote(paid, owned: false, sells: true), r'$29.99');
      expect(collectionOfferNote(paid, owned: true, sells: true), 'Owned');
      expect(
        collectionAboutOfferLine(paid, owned: false, sells: true),
        r'Sold separately, $29.99',
      );
      expect(collectionAboutOfferLine(paid, owned: true, sells: true), 'Owned');
      expect(collectionLockReason(paid), 'Sold separately');
      final premium = Collection.fromJson(_row());
      expect(collectionOfferNote(premium, owned: false, sells: true), isNull);
      expect(collectionLockReason(premium), 'Premium collection');
    });

    test('the Mac App Store edition writes no dollar price anywhere', () {
      // CONTRACT §9: its price is the store's, read in the buy dialog.
      final paid = Collection.fromJson(
        _row(offer: _paidOffer, viewerPrice: 'full'),
      );
      expect(
        collectionUnlockLabel(paid, usdPrices: false),
        'Buy this collection',
      );
      expect(
        collectionOfferNote(paid, owned: false, sells: true, usdPrices: false),
        'Sold separately',
      );
      expect(
        collectionAboutOfferLine(
          paid,
          owned: false,
          sells: true,
          usdPrices: false,
        ),
        'Sold separately',
      );
      expect(
        collectionOfferNote(paid, owned: true, sells: true, usdPrices: false),
        'Owned',
      );
    });

    test('where the app does not sell, no price is ever written', () {
      final paid = Collection.fromJson(_row(offer: _paidOffer));
      expect(collectionOfferNote(paid, owned: false, sells: false), isNull);
      expect(
        collectionAboutOfferLine(paid, owned: false, sells: false),
        isNull,
      );
    });
  });
}
