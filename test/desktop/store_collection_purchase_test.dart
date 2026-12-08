import 'dart:convert';

import 'package:chessever/desktop/auth/desktop_access_providers.dart';
import 'package:chessever/desktop/auth/desktop_entitlement_snapshot.dart';
import 'package:chessever/desktop/services/billing/collection_purchase_client.dart';
import 'package:chessever/desktop/services/billing/collection_purchase_ledger.dart';
import 'package:chessever/desktop/services/billing/collection_store.dart';
import 'package:chessever/desktop/services/billing/store_collection_purchase.dart';
import 'package:chessever/desktop/services/billing/mac_app_store_billing.dart';
import 'package:chessever/repository/gamebase/collections/collections_models.dart';
import 'package:flutter/services.dart' show PlatformException;
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:purchases_flutter/purchases_flutter.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'support/collection_store_fakes.dart';

const _user = 'member-fixture';

Session _session() =>
    Session.fromJson({
      'access_token': 'member-token',
      'token_type': 'bearer',
      'expires_at': 4102444800,
      'user': {
        'id': _user,
        'aud': 'authenticated',
        'role': 'authenticated',
        'app_metadata': <String, Object>{},
        'user_metadata': <String, Object>{},
        'created_at': '2026-11-01T00:00:00Z',
        'is_anonymous': false,
      },
    })!;

final Collection _book = Collection.fromJson({
  'id': 'id-tal',
  'slug': 'tal-games',
  'kind': 'book',
  'title': 'Tal',
  'access': 'premium',
  'offer': {
    'mode': 'paid',
    'price': {'tier': 3, 'productId': 'col_2999', 'usdCents': 2999},
  },
});

const _target = {'id': 'id-tal', 'slug': 'tal-games', 'title': 'Tal'};

/// The edge function, answering by action.
class _Function {
  final List<Map<String, dynamic>> calls = [];
  Map<String, dynamic> status = {
    'mode': 'paid',
    'owned': false,
    'sales_open': true,
    'premium_eligible': false,
    'viewer_price': 'full',
    'product_id': 'mac_col_2999',
    'usd_cents': 2999,
    'full': {'product_id': 'mac_col_2999', 'usd_cents': 2999},
    'premium': null,
    'credit': null,
    'collection': _target,
  };
  http.Response Function() intent =
      () => http.Response(
        jsonEncode({'intent_id': 'intent-1', 'product_id': 'mac_col_2999'}),
        200,
      );

  /// Claim answers in order; once spent, granted.
  final List<http.Response> claims = [];
  http.Response Function() reconcile =
      () => http.Response(jsonEncode({'granted': [], 'credits': 0}), 200);

  Future<http.Response> handle(http.Request request) async {
    final body = jsonDecode(request.body) as Map<String, dynamic>;
    calls.add(body);
    return switch (body['action']) {
      'status' => http.Response(jsonEncode(status), 200),
      'intent' => intent(),
      'claim' =>
        claims.isNotEmpty
            ? claims.removeAt(0)
            : http.Response(
              jsonEncode({'granted': true, 'collection': _target}),
              200,
            ),
      'reconcile' => reconcile(),
      _ => http.Response('{"code":"bad_action"}', 400),
    };
  }

  List<String> get actions => [for (final c in calls) c['action'] as String];
}

http.Response _pending() => http.Response('{"pending":true}', 202);

void main() {
  late _Function function;
  late FakeCollectionStore store;
  late CollectionPurchaseLedger ledger;
  late List<Duration> slept;
  late List<(String, Map<String, Object?>)> events;

  CollectionPurchaseClient client({String channel = 'mac_app_store'}) =>
      CollectionPurchaseClient(
        client: MockClient(function.handle),
        activeSession: ({required forceRefresh}) async => _session(),
        baseUrl: 'https://example.invalid/functions/v1',
        channel: channel,
        sleep: (d) async => slept.add(d),
      );

  StoreCollectionPurchaseFlow flow() => StoreCollectionPurchaseFlow(
    client: client(),
    store: store,
    ledger: ledger,
    userId: () => _user,
    analytics: (event, props) => events.add((event, props)),
  );

  setUp(() {
    function = _Function();
    store = FakeCollectionStore();
    ledger = CollectionPurchaseLedger(
      storage: MemoryCollectionPurchaseStorage(),
    );
    slept = [];
    events = [];
  });

  group('the client on the store channel', () {
    test('status, intent and claim name the mac_app_store channel', () async {
      final c = client();
      final status = await c.status('tal-games');
      expect(status.price?.productId, 'mac_col_2999');
      final intent = await c.intent('tal-games');
      expect(intent, isA<CollectionIntentCreated>());
      expect((intent as CollectionIntentCreated).productId, 'mac_col_2999');
      expect(function.calls[0]['channel'], 'mac_app_store');
      expect(function.calls[1], {
        'action': 'intent',
        'collection': 'tal-games',
        'channel': 'mac_app_store',
      });
    });

    test(
      'a bare col_ id from the server is bought as its mac_ product',
      () async {
        function.intent =
            () => http.Response(
              jsonEncode({'intent_id': 'intent-1', 'product_id': 'col_2999'}),
              200,
            );
        final intent = await client().intent('tal-games');
        expect((intent as CollectionIntentCreated).productId, 'mac_col_2999');
        expect(
          collectionStoreProductId('mac_app_store', 'col_39999'),
          'mac_col_39999',
        );
        expect(
          collectionStoreProductId('mac_app_store', 'mac_col_0999'),
          'mac_col_0999',
        );
        expect(collectionStoreProductId('stripe', 'col_0999'), 'col_0999');
      },
    );

    test('a credit is granted by intent, without the store', () async {
      function.intent =
          () => http.Response(
            jsonEncode({
              'granted': true,
              'via': 'credit',
              'collection': _target,
            }),
            200,
          );
      final intent = await client().intent('tal-games');
      expect(intent, isA<CollectionIntentGranted>());
      expect((intent as CollectionIntentGranted).collection?.slug, 'tal-games');
    });

    test(
      'claim waits 1, 2, 4, 8 and 16 s while the store catches up',
      () async {
        function.claims.addAll(List.generate(5, (_) => _pending()));
        final result = await client().claimWithRetry('intent-1', 'txn-1');
        expect(result, isA<CollectionClaimGranted>());
        expect(slept, const [
          Duration(seconds: 1),
          Duration(seconds: 2),
          Duration(seconds: 4),
          Duration(seconds: 8),
          Duration(seconds: 16),
        ]);
        expect(function.actions, List.filled(6, 'claim'));
        expect(function.calls.first, {
          'action': 'claim',
          'intent_id': 'intent-1',
          'transaction_id': 'txn-1',
        });
      },
    );

    test('claim gives up as pending after the last wait', () async {
      function.claims.addAll(List.generate(6, (_) => _pending()));
      final result = await client().claimWithRetry('intent-1', 'txn-1');
      expect(result, isA<CollectionClaimPending>());
      expect(function.actions.length, 6);
    });

    test('a refusal for good is thrown at once, a 503 is waited out', () async {
      function.claims.addAll([
        http.Response('{"code":"unavailable"}', 503),
        http.Response('{"code":"intent_not_found"}', 404),
      ]);
      await expectLater(
        client().claimWithRetry('intent-1', 'txn-1'),
        throwsA(
          isA<CollectionPurchaseException>().having(
            (e) => e.code,
            'code',
            'intent_not_found',
          ),
        ),
      );
      expect(slept, const [Duration(seconds: 1)]);
    });

    test('reconcile reads the granted collections and credits', () async {
      function.reconcile =
          () => http.Response(
            jsonEncode({
              'granted': [_target],
              'credits': 2,
            }),
            200,
          );
      final result = await client().reconcile();
      expect(result.grants('tal-games'), isTrue);
      expect(result.grants('id-tal'), isTrue);
      expect(result.credits, 2);
      expect(function.calls.single['channel'], 'mac_app_store');
    });

    test('store actions never run on the Stripe channel', () async {
      final stripe = client(channel: 'stripe');
      expect(stripe.usesStore, isFalse);
      await expectLater(
        stripe.intent('tal-games'),
        throwsA(isA<CollectionPurchaseException>()),
      );
      await expectLater(
        stripe.claim('intent-1', 'txn-1'),
        throwsA(isA<CollectionPurchaseException>()),
      );
      await expectLater(
        stripe.reconcile(),
        throwsA(isA<CollectionPurchaseException>()),
      );
      expect(function.calls, isEmpty);
    });
  });

  group('the purchase flow', () {
    test('quote shows the store price of the mac_ product', () async {
      final quote = await flow().quote(_book);
      expect(quote.buy?.priceString, '€29,99');
      expect(quote.storeUnavailable, isFalse);
      expect(store.loaded, ['mac_col_2999']);
    });

    test(
      'a product the store does not list is a retry, never a price',
      () async {
        store.prices.clear();
        final quote = await flow().quote(_book);
        expect(quote.buy, isNull);
        expect(quote.storeUnavailable, isTrue);
      },
    );

    test(
      'intent, purchase, the persisted pair, claim 202 then granted',
      () async {
        function.claims.add(_pending());
        final f = flow();
        final quote = await f.quote(_book);
        final result = await f.buy(_book, quote);

        expect(result, CollectionBuyResult.granted);
        expect(function.actions, ['status', 'intent', 'claim', 'claim']);
        expect(store.purchased, ['mac_col_2999']);
        expect(slept, const [Duration(seconds: 1)]);
        expect(function.calls.last['transaction_id'], 'txn-1');
        expect(await ledger.unclaimed(_user), isEmpty);
        expect(await ledger.confirmedTransactions(_user), {'txn-1'});
        expect(
          [for (final e in events) e.$1],
          [kCollectionPurchaseStarted, kCollectionPurchased],
        );
        expect(events.last.$2['provider'], 'mac_app_store');
      },
    );

    test('the pair is written before the store sheet opens', () async {
      final storage = MemoryCollectionPurchaseStorage();
      ledger = CollectionPurchaseLedger(storage: storage);
      late List<UnclaimedCollectionPurchase> during;
      final watching = _WatchingStore(store, () async {
        during = await ledger.unclaimed(_user);
      });
      final f = StoreCollectionPurchaseFlow(
        client: client(),
        store: watching,
        ledger: ledger,
        userId: () => _user,
        analytics: (_, _) {},
      );
      await f.buy(_book, await f.quote(_book));
      expect(during.single.intentId, 'intent-1');
      expect(during.single.transactionId, isNull);
      expect(during.single.productId, 'mac_col_2999');
    });

    test('an unanswered claim keeps the pair for the next start', () async {
      function.claims.addAll(List.generate(6, (_) => _pending()));
      final f = flow();
      final result = await f.buy(_book, await f.quote(_book));
      expect(result, CollectionBuyResult.awaitingStore);
      final kept = await ledger.unclaimed(_user);
      expect(kept.single.transactionId, 'txn-1');
    });

    test('a pending payment is kept without a transaction', () async {
      store.outcomes.add(const CollectionStorePending());
      final f = flow();
      final result = await f.buy(_book, await f.quote(_book));
      expect(result, CollectionBuyResult.paymentPending);
      expect(function.actions, isNot(contains('claim')));
      final kept = await ledger.unclaimed(_user);
      expect(kept.single.transactionId, isNull);
    });

    test('a cancelled sheet forgets the pair', () async {
      store.outcomes.add(const CollectionStoreCancelled());
      final f = flow();
      final result = await f.buy(_book, await f.quote(_book));
      expect(result, CollectionBuyResult.cancelled);
      expect(await ledger.unclaimed(_user), isEmpty);
    });

    test('already purchased: sync, reconcile, then granted', () async {
      store.outcomes.add(const CollectionStoreAlreadyPurchased());
      function.reconcile =
          () => http.Response(
            jsonEncode({
              'granted': [_target],
              'credits': 0,
            }),
            200,
          );
      final f = flow();
      final result = await f.buy(_book, await f.quote(_book));
      expect(result, CollectionBuyResult.granted);
      expect(store.syncs, 1);
      expect(function.actions, ['status', 'intent', 'reconcile']);
    });

    test('already purchased, nothing reconciled: one more try only', () async {
      store.outcomes.addAll(const [
        CollectionStoreAlreadyPurchased(),
        CollectionStoreAlreadyPurchased(),
      ]);
      final f = flow();
      final result = await f.buy(_book, await f.quote(_book));
      expect(result, CollectionBuyResult.failed);
      expect(store.purchased.length, 2);
    });

    test('already owned at intent is granted without the store', () async {
      function.intent =
          () => http.Response(jsonEncode({'code': 'already_owned'}), 409);
      final f = flow();
      final result = await f.buy(_book, await f.quote(_book));
      expect(result, CollectionBuyResult.granted);
      expect(store.purchased, isEmpty);
    });

    test('sales closed at intent', () async {
      function.intent =
          () => http.Response(jsonEncode({'code': 'sales_closed'}), 409);
      final f = flow();
      final result = await f.buy(_book, await f.quote(_book));
      expect(result, CollectionBuyResult.salesClosed);
    });

    test('premium_included at intent: nothing bought (CONTRACT §11.1)', () async {
      function.intent =
          () => http.Response(jsonEncode({'code': 'premium_included'}), 409);
      final f = flow();
      final result = await f.buy(
        _book,
        await f.quote(_book),
        surface: 'collection',
      );
      expect(result, CollectionBuyResult.premiumIncluded);
      expect(store.purchased, isEmpty);
      final failed = events.lastWhere((e) => e.$1 == kCollectionPurchaseFailed);
      expect(failed.$2['reason'], 'premium_included');
    });

    test('the funnel events carry tier, price kind, provider and surface', () async {
      final f = flow();
      await f.buy(_book, await f.quote(_book), surface: 'collection_about');
      final started = events.firstWhere(
        (e) => e.$1 == kCollectionPurchaseStarted,
      );
      expect(started.$2['collection_id'], 'id-tal');
      expect(started.$2['price_tier'], 3);
      expect(started.$2['price_kind'], 'full');
      expect(started.$2['provider'], 'mac_app_store');
      expect(started.$2['surface'], 'collection_about');
    });

    test('restore: the store syncs, the server matches it', () async {
      function.reconcile =
          () => http.Response(
            jsonEncode({
              'granted': [_target],
              'credits': 0,
            }),
            200,
          );
      expect(await flow().restore(_book), CollectionBuyResult.granted);
      expect(function.actions, ['reconcile']);
    });

    test('restore: owned already, or nothing to restore', () async {
      function.status = {...function.status, 'owned': true};
      expect(await flow().restore(_book), CollectionBuyResult.granted);
      function.status = {...function.status, 'owned': false};
      expect(
        await flow().restore(_book),
        CollectionBuyResult.nothingToRestore,
      );
      expect(store.purchased, isEmpty);
    });

    test('a guest is asked to sign in before anything is sent', () async {
      final f = StoreCollectionPurchaseFlow(
        client: client(),
        store: store,
        ledger: ledger,
        userId: () => null,
        analytics: (_, _) {},
      );
      final result = await f.buy(
        _book,
        const StoreCollectionQuote(
          status: CollectionPurchaseStatus(
            mode: CollectionMode.paid,
            owned: false,
            salesOpen: true,
            premiumEligible: false,
          ),
        ),
      );
      expect(result, CollectionBuyResult.signInRequired);
      expect(function.calls, isEmpty);
    });
  });

  group('recovery at start', () {
    StoreCollectionPurchaseRecovery recovery() =>
        StoreCollectionPurchaseRecovery(
          client: client(),
          store: store,
          ledger: ledger,
        );

    test(
      'nothing persisted, nothing unconfirmed: the server is not asked',
      () async {
        store.transactions = {'txn-old'};
        await ledger.confirm(_user, ['txn-old']);
        expect(await recovery().run(_user), isFalse);
        expect(function.calls, isEmpty);
      },
    );

    test('a persisted pair is claimed and forgotten', () async {
      await ledger.remember(
        UnclaimedCollectionPurchase(
          userId: _user,
          intentId: 'intent-9',
          productId: 'mac_col_2999',
          collection: 'tal-games',
          createdAt: DateTime.now(),
          transactionId: 'txn-9',
        ),
      );
      expect(await recovery().run(_user), isTrue);
      expect(function.actions, ['claim']);
      expect(function.calls.single['intent_id'], 'intent-9');
      expect(await ledger.unclaimed(_user), isEmpty);
      expect(await ledger.confirmedTransactions(_user), {'txn-9'});
    });

    test('another account\'s pair is never claimed here', () async {
      await ledger.remember(
        UnclaimedCollectionPurchase(
          userId: 'someone-else',
          intentId: 'intent-9',
          productId: 'mac_col_2999',
          collection: 'tal-games',
          createdAt: DateTime.now(),
          transactionId: 'txn-9',
        ),
      );
      expect(await recovery().run(_user), isFalse);
      expect(function.calls, isEmpty);
    });

    test('a pending pair asks the server to reconcile', () async {
      await ledger.remember(
        UnclaimedCollectionPurchase(
          userId: _user,
          intentId: 'intent-7',
          productId: 'mac_col_2999',
          collection: 'tal-games',
          createdAt: DateTime.now(),
        ),
      );
      function.reconcile =
          () => http.Response(
            jsonEncode({
              'granted': [_target],
              'credits': 0,
            }),
            200,
          );
      expect(await recovery().run(_user), isTrue);
      expect(function.actions, ['reconcile']);
      expect(await ledger.unclaimed(_user), isEmpty);
    });

    test('an unconfirmed store transaction asks the server once', () async {
      store.transactions = {'txn-new'};
      expect(await recovery().run(_user), isFalse);
      expect(function.actions, ['reconcile']);
      expect(await ledger.confirmedTransactions(_user), {'txn-new'});
      // Confirmed now: the next start stays quiet.
      function.calls.clear();
      await recovery().run(_user);
      expect(function.calls, isEmpty);
    });

    test(
      'a Mac with no collection purchase never sets the store SDK up',
      () async {
        store.ready = false;
        store.transactions = {'txn-elsewhere'};
        expect(await recovery().run(_user), isFalse);
        expect(store.transactionReads, 0);
        expect(function.calls, isEmpty);
      },
    );

    test('a Mac that bought here still reads the store SDK', () async {
      store.ready = false;
      await ledger.confirm(_user, ['txn-old']);
      store.transactions = {'txn-old', 'txn-new'};
      expect(await recovery().run(_user), isFalse);
      expect(store.transactionReads, 1);
      expect(function.actions, ['reconcile']);
    });

    test('a persisted pair reads the store SDK too', () async {
      store.ready = false;
      await ledger.remember(
        UnclaimedCollectionPurchase(
          userId: _user,
          intentId: 'intent-7',
          productId: 'mac_col_2999',
          collection: 'tal-games',
          createdAt: DateTime.now(),
        ),
      );
      store.transactions = {'txn-7'};
      await recovery().run(_user);
      expect(store.transactionReads, 1);
      expect(await ledger.confirmedTransactions(_user), {'txn-7'});
    });

    test('an outage stops the run and keeps the pair', () async {
      await ledger.remember(
        UnclaimedCollectionPurchase(
          userId: _user,
          intentId: 'intent-9',
          productId: 'mac_col_2999',
          collection: 'tal-games',
          createdAt: DateTime.now(),
          transactionId: 'txn-9',
        ),
      );
      function.claims.add(http.Response('{"code":"unavailable"}', 503));
      expect(await recovery().run(_user), isFalse);
      expect((await ledger.unclaimed(_user)).single.intentId, 'intent-9');
    });
  });

  group('the recovery at start, as the shell runs it', () {
    Future<void> runShell({
      required String channel,
      DesktopEntitlementSnapshot entitlement = const DesktopEntitlementSnapshot(
        accountId: _user,
      ),
    }) async {
      final container = ProviderContainer(
        overrides: [
          collectionPurchaseClientProvider.overrideWithValue(
            client(channel: channel),
          ),
          desktopEntitlementProvider.overrideWithValue(entitlement),
          collectionStoreProvider.overrideWithValue(store),
          collectionPurchaseLedgerProvider.overrideWithValue(ledger),
          storeCollectionRecoveryDelayProvider.overrideWithValue(Duration.zero),
        ],
      );
      addTearDown(container.dispose);
      container.listen(storeCollectionPurchaseRecoveryProvider, (_, _) {});
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }

    Future<void> persistPair() => ledger.remember(
      UnclaimedCollectionPurchase(
        userId: _user,
        intentId: 'intent-9',
        productId: 'mac_col_2999',
        collection: 'tal-games',
        createdAt: DateTime.now(),
        transactionId: 'txn-9',
      ),
    );

    test('the Mac App Store edition claims a persisted pair', () async {
      await persistPair();
      await runShell(channel: 'mac_app_store');
      expect(function.actions, ['claim']);
      expect(await ledger.unclaimed(_user), isEmpty);
    });

    test('the website downloads and the browser never run it', () async {
      await persistPair();
      store.transactions = {'txn-x'};
      await runShell(channel: 'stripe');
      expect(function.calls, isEmpty);
      expect((await ledger.unclaimed(_user)).single.intentId, 'intent-9');
    });

    test('a guest never runs it', () async {
      await persistPair();
      await runShell(
        channel: 'mac_app_store',
        entitlement: const DesktopEntitlementSnapshot(
          accountId: _user,
          isAnonymous: true,
        ),
      );
      expect(function.calls, isEmpty);
    });
  });

  group('the store\'s answers', () {
    test('pending, already purchased and cancelled map as on the phone', () {
      PlatformException platform(PurchasesErrorCode code) =>
          PlatformException(code: '${code.index}', message: code.name);
      expect(
        collectionStoreOutcomeForError(
          platform(PurchasesErrorCode.paymentPendingError),
        ),
        isA<CollectionStorePending>(),
      );
      expect(
        collectionStoreOutcomeForError(
          platform(PurchasesErrorCode.productAlreadyPurchasedError),
        ),
        isA<CollectionStoreAlreadyPurchased>(),
      );
      expect(
        collectionStoreOutcomeForError(
          platform(PurchasesErrorCode.purchaseCancelledError),
        ),
        isA<CollectionStoreCancelled>(),
      );
      expect(
        collectionStoreOutcomeForError(StateError('Sign in first.')),
        isA<CollectionStoreFailed>().having((f) => f.code, 'code', 'account'),
      );
    });

    test('only mac_col_ transactions count as collection purchases', () {
      final info = CustomerInfo(
        const EntitlementInfos({}, {}),
        const {},
        const [],
        const [],
        const [
          StoreTransaction('t-1', 'mac_col_2999', '2026-12-01T00:00:00Z'),
          StoreTransaction(
            't-2',
            'rc_chessever_monthly',
            '2026-12-01T00:00:00Z',
          ),
          StoreTransaction('t-3', 'col_2999', '2026-12-01T00:00:00Z'),
          StoreTransaction('', 'mac_col_0999', '2026-12-01T00:00:00Z'),
        ],
        '2026-10-01T00:00:00Z',
        _user,
        const {},
        '2026-12-01T00:00:00Z',
      );
      expect(MacAppStoreBilling.collectionTransactionIdsFrom(info), {'t-1'});
    });
  });

  group('the ledger', () {
    test('pairs older than thirty days are given up', () async {
      final now = DateTime.utc(2026, 12, 1);
      final l = CollectionPurchaseLedger(
        storage: MemoryCollectionPurchaseStorage(),
        now: () => now,
      );
      await l.remember(
        UnclaimedCollectionPurchase(
          userId: _user,
          intentId: 'old',
          productId: 'mac_col_2999',
          collection: 'tal-games',
          createdAt: now.subtract(const Duration(days: 31)),
        ),
      );
      await l.remember(
        UnclaimedCollectionPurchase(
          userId: _user,
          intentId: 'new',
          productId: 'mac_col_2999',
          collection: 'tal-games',
          createdAt: now.subtract(const Duration(days: 1)),
        ),
      );
      expect([for (final p in await l.unclaimed(_user)) p.intentId], ['new']);
    });
  });
}

/// Runs [onPurchase] when the store sheet would open.
class _WatchingStore implements CollectionStore {
  _WatchingStore(this.inner, this.onPurchase);

  final CollectionStore inner;
  final Future<void> Function() onPurchase;

  @override
  Future<CollectionStoreProduct?> loadProduct(String productId) =>
      inner.loadProduct(productId);

  @override
  Future<CollectionStorePurchase> purchase(
    CollectionStoreProduct product,
  ) async {
    await onPurchase();
    return inner.purchase(product);
  }

  @override
  Future<void> syncPurchases() => inner.syncPurchases();

  @override
  Future<Set<String>> collectionTransactionIds() =>
      inner.collectionTransactionIds();

  @override
  bool get sdkReady => inner.sdkReady;
}
