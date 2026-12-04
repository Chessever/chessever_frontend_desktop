import 'dart:convert';

import 'package:chessever/desktop/auth/desktop_access_providers.dart';
import 'package:chessever/desktop/auth/desktop_entitlement_snapshot.dart';
import 'package:chessever/desktop/desktop_app.dart'
    show desktopRootNavigatorKey;
import 'package:chessever/desktop/services/billing/collection_checkout_return.dart';
import 'package:chessever/desktop/services/billing/collection_purchase_client.dart';
import 'package:chessever/desktop/services/billing/collection_purchase_ledger.dart';
import 'package:chessever/desktop/services/billing/collection_store.dart';
import 'package:chessever/desktop/services/billing/store_collection_purchase.dart';
import 'package:chessever/desktop/services/collections_reader.dart';
import 'package:chessever/desktop/widgets/collections/collection_celebration.dart';
import 'package:chessever/desktop/widgets/collections/collection_purchase_dialog.dart';
import 'package:chessever/desktop/widgets/collections/collection_reading_views.dart';
import 'package:chessever/providers/favorite_events_provider.dart';
import 'package:chessever/revenue_cat_service/subscribe_state.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'support/collection_store_fakes.dart';
import 'support/collections_fakes.dart';

const _sessionId = 'cs_test_a1B2c3D4e5F6g7H8';
const _checkoutUrl = 'https://checkout.stripe.com/c/pay/$_sessionId';

Session _session() =>
    Session.fromJson({
      'access_token': 'member-token',
      'token_type': 'bearer',
      'expires_at': 4102444800,
      'user': {
        'id': 'member-fixture',
        'aud': 'authenticated',
        'role': 'authenticated',
        'app_metadata': <String, Object>{},
        'user_metadata': <String, Object>{},
        'created_at': '2026-11-01T00:00:00Z',
        'is_anonymous': false,
      },
    })!;

Collection _paid({
  String mode = 'paid',
  String viewerPrice = 'full',
  Map<String, Object?>? copyRules,
}) =>
    Collection.fromJson({
      'author': 'Mikhail Tal',
      if (copyRules != null) 'copyRules': copyRules,
      'id': 'id-tal',
      'slug': 'tal-games',
      'kind': 'book',
      'title': 'The Life and Games of Mikhail Tal',
      'access': 'premium',
      'gameCount': 12,
      'offer': {
        'mode': mode,
        'price':
            mode == 'premium_or_paid'
                ? {'tier': 1, 'productId': 'col_0999', 'usdCents': 999}
                : {'tier': 3, 'productId': 'col_2999', 'usdCents': 2999},
        'premiumPrice':
            mode == 'paid_discount'
                ? {'tier': 2, 'productId': 'col_1999', 'usdCents': 1999}
                : null,
      },
      'owned': false,
      'viewerPrice': viewerPrice,
      'contentLocked': true,
      'lockReason': 'purchase_required',
    });

/// The edge function, answering by action.
class _Function {
  final List<Map<String, dynamic>> calls = [];
  Map<String, dynamic>? status;
  http.Response Function()? checkout;
  final List<String> confirmStates = [];

  /// How long each confirm takes to answer, in call order (none: at once).
  final List<Duration> confirmDelays = [];

  /// Store channel (CONTRACT §9): claim answers in order, then granted.
  final List<http.Response> claims = [];

  Future<http.Response> handle(http.Request request) async {
    final body = jsonDecode(request.body) as Map<String, dynamic>;
    calls.add(body);
    switch (body['action']) {
      case 'status':
        final answer = status;
        return answer == null
            ? http.Response('{"code":"unavailable"}', 503)
            : http.Response(jsonEncode(answer), 200);
      case 'checkout':
        return checkout?.call() ??
            http.Response(
              jsonEncode({'url': _checkoutUrl, 'session_id': _sessionId}),
              200,
            );
      case 'confirm':
        final state =
            confirmStates.isEmpty ? 'open' : confirmStates.removeAt(0);
        if (confirmDelays.isNotEmpty) {
          await Future<void>.delayed(confirmDelays.removeAt(0));
        }
        return http.Response(
          jsonEncode({
            'state': state,
            'collection': {
              'id': 'id-tal',
              'slug': 'tal-games',
              'title': 'The Life and Games of Mikhail Tal',
            },
            'amount_minor': 2999,
            'currency': 'usd',
          }),
          200,
        );
      case 'intent':
        return http.Response(
          jsonEncode({'intent_id': 'intent-1', 'product_id': 'mac_col_2999'}),
          200,
        );
      case 'claim':
        return claims.isNotEmpty
            ? claims.removeAt(0)
            : http.Response(
              jsonEncode({
                'granted': true,
                'collection': {
                  'id': 'id-tal',
                  'slug': 'tal-games',
                  'title': 'The Life and Games of Mikhail Tal',
                },
              }),
              200,
            );
      case 'reconcile':
        return http.Response(jsonEncode({'granted': [], 'credits': 0}), 200);
    }
    return http.Response('{}', 400);
  }

  List<String> get actions => [for (final c in calls) c['action'] as String];
}

void main() {
  late _Function function;
  late List<Uri> launched;

  setUp(() {
    function = _Function();
    launched = [];
  });

  Future<ProviderContainer> pump(
    WidgetTester tester, {
    required Widget Function(BuildContext context) child,
    String channel = 'stripe',
    bool leavesPage = false,
    Collection? book,
    GlobalKey<NavigatorState>? navigatorKey,
    CollectionStore? store,
    CollectionPurchaseLedger? ledger,
    SubscriptionState? subscription,
    Map<String, List<CollectionGameCard>> lockedCards = const {},
  }) async {
    tester.view.physicalSize = const Size(1440, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final container = ProviderContainer(
      overrides: [
        collectionPurchaseClientProvider.overrideWithValue(
          CollectionPurchaseClient(
            client: MockClient(function.handle),
            activeSession: ({required forceRefresh}) async => _session(),
            baseUrl: 'https://example.invalid/functions/v1',
            channel: channel,
            sleep: (_) async {},
          ),
        ),
        collectionStoreProvider.overrideWithValue(
          store ?? FakeCollectionStore(),
        ),
        collectionPurchaseLedgerProvider.overrideWithValue(
          ledger ??
              CollectionPurchaseLedger(
                storage: MemoryCollectionPurchaseStorage(),
              ),
        ),
        collectionCheckoutLauncherProvider.overrideWithValue((uri) async {
          launched.add(uri);
          return true;
        }),
        collectionCheckoutLeavesPageProvider.overrideWithValue(leavesPage),
        collectionConfirmPollingProvider.overrideWithValue((
          period: const Duration(milliseconds: 50),
          timeout: const Duration(seconds: 2),
        )),
        desktopEntitlementProvider.overrideWithValue(
          const DesktopEntitlementSnapshot(accountId: 'member-fixture'),
        ),
        collectionOwnershipFetcherProvider.overrideWithValue(
          (_) async => const <String>{},
        ),
        collectionsReaderProvider.overrideWithValue(
          FakeCollectionsReader(
              books: [book ?? _paid()],
              lockedSlugs: const {},
            )
            ..lockedCards = lockedCards,
        ),
        favoriteEventsProvider.overrideWith(FakeFavoriteEvents.new),
        subscriptionProvider.overrideWith(
          (ref) => FakeSubscription(subscription ?? freeSubscription),
        ),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          navigatorKey: navigatorKey,
          home: Scaffold(body: Builder(builder: child)),
        ),
      ),
    );
    return container;
  }

  Widget opener(
    Collection book,
    void Function(CollectionPurchaseOutcome) done,
  ) => Builder(
    builder:
        (context) => TextButton(
          onPressed:
              () => showCollectionPurchaseDialog(context, book).then(done),
          child: const Text('open'),
        ),
  );

  testWidgets('paid: one price, one action, the USD note', (tester) async {
    function.status = {
      'mode': 'paid',
      'owned': false,
      'sales_open': true,
      'premium_eligible': false,
      'viewer_price': 'full',
      'product_id': 'col_2999',
      'usd_cents': 2999,
    };
    await pump(tester, child: (_) => opener(_paid(), (_) {}));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    expect(find.text(r'$29.99'), findsOneWidget);
    expect(find.text(r'Buy for $29.99'), findsOneWidget);
    expect(find.text('Yours to keep, on every device.'), findsOneWidget);
    expect(
      find.text('Prices in USD. Checkout may show your currency.'),
      findsOneWidget,
    );
    // Premium pays the same here: no second plate.
    expect(find.byKey(const ValueKey('collection-purchase-premium')), findsNothing);
    expect(find.text('Restore purchase'), findsOneWidget);
    expect(find.text('Not now'), findsOneWidget);
    final price = tester.widget<Text>(
      find.byKey(const ValueKey('collection-purchase-price')),
    );
    expect(price.style!.fontSize, 44);
    expect(
      price.style!.fontFeatures,
      contains(const FontFeature.tabularFigures()),
    );
    expect(function.actions, ['status']);
  });

  testWidgets('website and browser keep the Stripe dialog, not the store', (
    tester,
  ) async {
    final store = FakeCollectionStore();
    for (final leavesPage in [false, true]) {
      await pump(
        tester,
        leavesPage: leavesPage,
        store: store,
        child: (_) => opener(_paid(), (_) {}),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(find.byType(CollectionPurchaseView), findsOneWidget);
      expect(find.byType(StoreCollectionPurchaseView), findsNothing);
      expect(find.text(r'Buy for $29.99'), findsOneWidget);
      expect(
        find.text('Prices in USD. Checkout may show your currency.'),
        findsOneWidget,
      );
      Navigator.of(tester.element(find.byType(CollectionPurchaseView))).pop();
      await tester.pumpAndSettle();
    }
    expect(store.loaded, isEmpty);
    expect(function.actions, isNot(contains('intent')));
  });

  testWidgets('paid_discount, not Premium: the Premium price and a link', (
    tester,
  ) async {
    await pump(
      tester,
      child: (_) => opener(_paid(mode: 'paid_discount'), (_) {}),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text(r'$29.99'), findsOneWidget);
    expect(find.text(r'$19.99 with Premium'), findsOneWidget);
    expect(find.text(r'Get Premium, pay $19.99'), findsOneWidget);
    expect(find.text(r'Buy for $29.99'), findsOneWidget);
  });

  testWidgets('paid_discount, Premium: the member price first', (tester) async {
    await pump(
      tester,
      child:
          (_) => opener(
            _paid(mode: 'paid_discount', viewerPrice: 'premium'),
            (_) {},
          ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text(r'$19.99'), findsOneWidget);
    expect(
      find.text(r'Your Premium price. $29.99 without Premium.'),
      findsOneWidget,
    );
    expect(find.text(r'Buy for $19.99'), findsOneWidget);
    expect(find.byKey(const ValueKey('collection-purchase-premium')), findsNothing);
  });

  testWidgets('desktop: checkout opens, the poll confirms, then celebrates', (
    tester,
  ) async {
    function.confirmStates.addAll(['open', 'granted']);
    CollectionPurchaseOutcome? outcome;
    await pump(tester, child: (_) => opener(_paid(), (o) => outcome = o));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(r'Buy for $29.99'));
    await tester.pump();
    await tester.pump();

    expect(launched, [Uri.parse(_checkoutUrl)]);
    final checkout = function.calls.firstWhere(
      (c) => c['action'] == 'checkout',
    );
    expect(checkout['return_to'], 'desktop-dev');
    expect(checkout['collection'], 'tal-games');
    expect(find.text("I've paid, check again"), findsOneWidget);

    // Two beats of the 50 ms poll: open, then granted.
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 60));
    }
    await tester.pump();
    expect(find.text("It's yours."), findsOneWidget);
    expect(find.text('Open the collection'), findsOneWidget);
    expect(outcome, isNull, reason: 'resolves once the celebration closes');
    await tester.tap(find.text('Open the collection'));
    await tester.pumpAndSettle();
    expect(outcome, CollectionPurchaseOutcome.purchased);
  });

  testWidgets(
    'a return link while the poll is out closes the dialog once, never the page under it',
    (tester) async {
      // The poll's first read finds Checkout open. The success link then
      // asks again (slowly) while the poll's next beat answers granted: two
      // granted answers for one dialog.
      function.confirmStates.addAll(['open', 'granted', 'granted']);
      function.confirmDelays.addAll([
        Duration.zero,
        const Duration(milliseconds: 120),
        Duration.zero,
      ]);
      CollectionPurchaseOutcome? outcome;
      await pump(tester, child: (_) => opener(_paid(), (o) => outcome = o));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(r'Buy for $29.99'));
      await tester.pump();
      await tester.pump();
      expect(find.text("I've paid, check again"), findsOneWidget);

      CollectionCheckoutReturns.instance.deliver(
        const CollectionCheckoutReturn.success(_sessionId),
      );
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 30));
      }
      await tester.pump();

      expect(find.text("It's yours."), findsOneWidget);
      expect(find.text('open'), findsOneWidget, reason: 'the page stays');
      await tester.tap(find.text('Open the collection'));
      await tester.pumpAndSettle();
      expect(outcome, CollectionPurchaseOutcome.purchased);
      expect(find.text('open'), findsOneWidget);
      expect(find.byType(CollectionPurchaseView), findsNothing);
    },
  );

  testWidgets('a return link that arrives twice celebrates once', (
    tester,
  ) async {
    function.confirmStates.addAll(['granted', 'granted']);
    final container = await pump(
      tester,
      navigatorKey: desktopRootNavigatorKey,
      child: (_) => const Text('page'),
    );
    const link = CollectionCheckoutReturn.success(_sessionId);
    final first = resumeCollectionCheckoutReturn(container, link);
    final second = resumeCollectionCheckoutReturn(container, link);
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 20));
    }
    expect(find.text("It's yours."), findsOneWidget);
    expect(function.actions.where((a) => a == 'confirm'), hasLength(1));
    await tester.tap(find.text('Open the collection'));
    await tester.pumpAndSettle();
    await Future.wait([first, second]);
    // A late copy of a link already celebrated stays quiet.
    await resumeCollectionCheckoutReturn(container, link);
    await tester.pumpAndSettle();
    expect(find.text("It's yours."), findsNothing);
    expect(find.text('page'), findsOneWidget);
  });

  testWidgets('a cancel link brings the dialog back to the price', (
    tester,
  ) async {
    await pump(tester, child: (_) => opener(_paid(), (_) {}));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(r'Buy for $29.99'));
    await tester.pump();
    await tester.pump();
    expect(find.text("I've paid, check again"), findsOneWidget);

    final took = CollectionCheckoutReturns.instance.deliver(
      const CollectionCheckoutReturn.canceled(),
    );
    expect(took, isTrue);
    await tester.pump();
    expect(find.text('Checkout was canceled. Nothing was charged.'), findsOne);
    expect(find.text(r'Buy for $29.99'), findsOneWidget);
    Navigator.of(tester.element(find.byType(CollectionPurchaseView))).pop();
    await tester.pumpAndSettle();
    expect(find.byType(CollectionPurchaseView), findsNothing);
  });

  testWidgets('web: the tab leaves for Checkout with return_to web', (
    tester,
  ) async {
    CollectionPurchaseOutcome? outcome;
    await pump(
      tester,
      leavesPage: true,
      child: (_) => opener(_paid(), (o) => outcome = o),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(r'Buy for $29.99'));
    await tester.pumpAndSettle();
    expect(launched, [Uri.parse(_checkoutUrl)]);
    expect(
      function.calls.firstWhere((c) => c['action'] == 'checkout')['return_to'],
      'web',
    );
    expect(function.actions, isNot(contains('confirm')));
    expect(outcome, CollectionPurchaseOutcome.leftForCheckout);
  });

  testWidgets('already owned: no second payment', (tester) async {
    function.checkout =
        () => http.Response(jsonEncode({'code': 'already_owned'}), 409);
    await pump(tester, child: (_) => opener(_paid(), (_) {}));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(r'Buy for $29.99'));
    await tester.pumpAndSettle();
    expect(launched, isEmpty);
    expect(find.text('You own this collection.'), findsOneWidget);
    expect(find.text('Open the collection'), findsOneWidget);
  });

  testWidgets('sales paused: the action is off, and says why', (tester) async {
    function.status = {
      'mode': 'paid',
      'owned': false,
      'sales_open': false,
      'premium_eligible': false,
      'viewer_price': 'full',
      'product_id': 'col_2999',
      'usd_cents': 2999,
    };
    await pump(tester, child: (_) => opener(_paid(), (_) {}));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('Sales are paused'), findsOneWidget);
    expect(
      find.text('Sales are paused. Please try again later.'),
      findsOneWidget,
    );
    await tester.tap(find.text('Sales are paused'));
    await tester.pumpAndSettle();
    expect(function.actions, isNot(contains('checkout')));
    Navigator.of(tester.element(find.byType(CollectionPurchaseView))).pop();
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('a locked collection shows its game cards; a tap asks to buy', (
    tester,
  ) async {
    final card = CollectionGameCard.fromJson({
      'id': 'g1',
      'orderIndex': 0,
      'white': {'name': 'Tal, Mikhail', 'title': 'GM'},
      'black': {'name': 'Botvinnik, Mikhail', 'title': 'GM'},
      'result': '1-0',
      'eco': 'B90',
    });
    await pump(
      tester,
      lockedCards: {
        'tal-games': [card],
      },
      child: (_) => CollectionLockedContents(collection: _paid()),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('collection-locked-games')), findsOneWidget);
    expect(find.text('GM Tal, Mikhail – GM Botvinnik, Mikhail'), findsOneWidget);
    expect(find.text('1-0 · B90'), findsOneWidget);
    expect(find.text('and 11 more games'), findsOneWidget);
    await tester.tap(find.text('GM Tal, Mikhail – GM Botvinnik, Mikhail'));
    await tester.pumpAndSettle();
    expect(find.byType(CollectionPurchaseView), findsOneWidget);
  });

  group('premium_or_paid (CONTRACT §11.1)', () {
    const status = {
      'mode': 'premium_or_paid',
      'owned': false,
      'sales_open': true,
      'premium_eligible': false,
      'viewer_price': 'full',
      'product_id': 'col_0999',
      'usd_cents': 999,
      'full': {'product_id': 'col_0999', 'usd_cents': 999},
      'premium': null,
    };

    testWidgets('a free reader may buy it or get Premium and read it free', (
      tester,
    ) async {
      function.status = Map<String, dynamic>.of(status);
      await pump(
        tester,
        child: (_) => opener(_paid(mode: 'premium_or_paid'), (_) {}),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(find.text(r'$9.99'), findsOneWidget);
      expect(find.text('Free with Premium'), findsOneWidget);
      expect(find.text(r'Buy for $9.99'), findsOneWidget);
      expect(find.text('Get Premium, read free'), findsOneWidget);
      expect(find.text('by Mikhail Tal'), findsOneWidget);
      expect(find.text('Restore purchase'), findsOneWidget);
      expect(find.text('Not now'), findsOneWidget);
    });

    testWidgets('a Premium member never sees a price', (tester) async {
      function.status = Map<String, dynamic>.of(status);
      CollectionPurchaseOutcome? outcome;
      await pump(
        tester,
        subscription: premiumSubscription,
        child:
            (_) => opener(_paid(mode: 'premium_or_paid'), (o) => outcome = o),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(find.byType(CollectionPurchaseView), findsNothing);
      expect(find.textContaining(r'$'), findsNothing);
      expect(outcome, CollectionPurchaseOutcome.premiumIncluded);
      expect(function.actions, isEmpty);
    });

    testWidgets('the server says Premium is included: no checkout', (
      tester,
    ) async {
      function.status = {...status, 'premium_eligible': true};
      CollectionPurchaseOutcome? outcome;
      await pump(
        tester,
        child:
            (_) => opener(_paid(mode: 'premium_or_paid'), (o) => outcome = o),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(find.byType(CollectionPurchaseView), findsNothing);
      expect(outcome, CollectionPurchaseOutcome.premiumIncluded);
      expect(function.actions, ['status']);
    });

    testWidgets('409 premium_included at checkout opens the collection', (
      tester,
    ) async {
      function.status = Map<String, dynamic>.of(status);
      function.checkout =
          () => http.Response('{"code":"premium_included"}', 409);
      CollectionPurchaseOutcome? outcome;
      await pump(
        tester,
        child:
            (_) => opener(_paid(mode: 'premium_or_paid'), (o) => outcome = o),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(r'Buy for $9.99'));
      await tester.pumpAndSettle();
      expect(find.byType(CollectionPurchaseView), findsNothing);
      expect(outcome, CollectionPurchaseOutcome.premiumIncluded);
      expect(launched, isEmpty);
    });
  });

  testWidgets('restore finds the purchase and offers to open it', (
    tester,
  ) async {
    function.status = {
      'mode': 'paid',
      'owned': false,
      'sales_open': true,
      'premium_eligible': false,
      'viewer_price': 'full',
      'product_id': 'col_2999',
      'usd_cents': 2999,
    };
    await pump(tester, child: (_) => opener(_paid(), (_) {}));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    function.status = {...function.status!, 'owned': true};
    await tester.tap(find.text('Restore purchase'));
    await tester.pumpAndSettle();
    expect(find.text('You own this collection.'), findsOneWidget);
    expect(find.text('Open the collection'), findsOneWidget);
    expect(function.actions, ['status', 'status']);
  });

  testWidgets('restore with nothing bought says so', (tester) async {
    function.status = {
      'mode': 'paid',
      'owned': false,
      'sales_open': true,
      'premium_eligible': false,
      'viewer_price': 'full',
      'product_id': 'col_2999',
      'usd_cents': 2999,
    };
    await pump(tester, child: (_) => opener(_paid(), (_) {}));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Restore purchase'));
    await tester.pumpAndSettle();
    expect(
      find.text('No purchase to restore for this collection.'),
      findsOneWidget,
    );
    expect(find.text(r'Buy for $29.99'), findsOneWidget);
  });

  testWidgets('Not now closes without buying', (tester) async {
    CollectionPurchaseOutcome? outcome;
    await pump(tester, child: (_) => opener(_paid(), (o) => outcome = o));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Not now'));
    await tester.pumpAndSettle();
    expect(find.byType(CollectionPurchaseView), findsNothing);
    expect(outcome, CollectionPurchaseOutcome.dismissed);
    expect(function.actions, isNot(contains('checkout')));
  });

  for (final (rules, line) in [
    (
      {
        'copy': {'free': false, 'premium': false, 'buyers': true},
        'save': {'free': false, 'premium': false, 'buyers': true},
        'analysis': 'full',
      },
      'You can copy the PGN',
    ),
    (
      {
        'copy': {'free': false, 'premium': false, 'buyers': true},
        'save': {'free': false, 'premium': false, 'buyers': true},
        'analysis': 'moves',
      },
      'You can copy the moves, without the analysis',
    ),
    (
      {
        'copy': {'free': false, 'premium': false, 'buyers': false},
        'save': {'free': false, 'premium': false, 'buyers': true},
      },
      'The PGN stays in ChessEver',
    ),
  ]) {
    testWidgets('the copy rule in one line: $line', (tester) async {
      await pump(
        tester,
        child: (_) => opener(_paid(copyRules: rules), (_) {}),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<Text>(
              find.byKey(const ValueKey('collection-purchase-copy-rule')),
            )
            .data,
        line,
      );
    });
  }

  testWidgets('no rules from the server: no copy promise', (tester) async {
    await pump(tester, child: (_) => opener(_paid(), (_) {}));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('collection-purchase-copy-rule')),
      findsNothing,
    );
  });

  group('Mac App Store edition (CONTRACT §9)', () {
    const masStatus = {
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
      'collection': {
        'id': 'id-tal',
        'slug': 'tal-games',
        'title': 'The Life and Games of Mikhail Tal',
      },
    };

    void expectNoWebOrStripe(WidgetTester tester) {
      for (final word in [r'$', 'USD', 'Stripe', 'Checkout', 'checkout']) {
        expect(find.textContaining(word), findsNothing, reason: word);
      }
      for (final word in ['browser', 'web']) {
        expect(
          find.byWidgetPredicate(
            (w) =>
                w is Text &&
                (w.data ?? '').toLowerCase().contains(word) &&
                w.data != 'On your phone, desktop and the web.',
          ),
          findsNothing,
          reason: word,
        );
      }
    }

    testWidgets('the store price, one action, no Stripe and no dollars', (
      tester,
    ) async {
      function.status = Map<String, dynamic>.of(masStatus);
      final store = FakeCollectionStore();
      await pump(
        tester,
        channel: 'mac_app_store',
        store: store,
        child:
            (_) => Column(
              children: [
                opener(_paid(), (_) {}),
                CollectionUnlockButton(collection: _paid()),
              ],
            ),
      );
      // The unlock button names no dollar price in this edition.
      expect(find.text('Buy this collection'), findsOneWidget);
      expect(find.textContaining(r'$'), findsNothing);

      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(find.byType(StoreCollectionPurchaseView), findsOneWidget);
      expect(find.byType(CollectionPurchaseView), findsNothing);
      expect(find.text('€29,99'), findsOneWidget);
      expect(find.text('Buy for €29,99'), findsOneWidget);
      expect(find.text('Yours to keep, on every device.'), findsOneWidget);
      final price = tester.widget<Text>(
        find.byKey(const ValueKey('collection-purchase-price')),
      );
      expect(price.style!.fontSize, 44);
      // No dollar note in the store edition.
      expect(find.textContaining('USD'), findsNothing);
      expectNoWebOrStripe(tester);
      expect(store.loaded, ['mac_col_2999']);
      expect(function.actions, ['status']);
      expect(function.calls.single['channel'], 'mac_app_store');
    });

    testWidgets('paid_discount: the store prices of both products', (
      tester,
    ) async {
      function.status = {
        ...masStatus,
        'mode': 'paid_discount',
        'premium': {'product_id': 'mac_col_1999', 'usd_cents': 1999},
      };
      await pump(
        tester,
        channel: 'mac_app_store',
        child: (_) => opener(_paid(mode: 'paid_discount'), (_) {}),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(find.text('€29,99'), findsOneWidget);
      expect(find.text('€19,99 with Premium'), findsOneWidget);
      expect(find.text('Get Premium, pay €19,99'), findsOneWidget);
      expectNoWebOrStripe(tester);
    });

    testWidgets('buy: intent, the mac_ product, claim 202 then granted', (
      tester,
    ) async {
      function.status = Map<String, dynamic>.of(masStatus);
      function.claims.add(http.Response('{"pending":true}', 202));
      final store = FakeCollectionStore();
      final ledger = CollectionPurchaseLedger(
        storage: MemoryCollectionPurchaseStorage(),
      );
      CollectionPurchaseOutcome? outcome;
      await pump(
        tester,
        channel: 'mac_app_store',
        store: store,
        ledger: ledger,
        child: (_) => opener(_paid(), (o) => outcome = o),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Buy for €29,99'));
      await tester.pumpAndSettle();

      expect(function.actions, ['status', 'intent', 'claim', 'claim']);
      expect(function.calls[1]['channel'], 'mac_app_store');
      expect(function.calls[2]['intent_id'], 'intent-1');
      expect(function.calls[2]['transaction_id'], 'txn-1');
      expect(store.purchased, ['mac_col_2999']);
      expect(await ledger.unclaimed('member-fixture'), isEmpty);
      expect(launched, isEmpty, reason: 'no Checkout page in this edition');
      expect(find.text("It's yours."), findsOneWidget);
      await tester.tap(find.text('Open the collection'));
      await tester.pumpAndSettle();
      expect(outcome, CollectionPurchaseOutcome.purchased);
    });

    testWidgets('a pending payment says so and keeps the dialog open', (
      tester,
    ) async {
      function.status = Map<String, dynamic>.of(masStatus);
      final store =
          FakeCollectionStore()..outcomes.add(const CollectionStorePending());
      await pump(
        tester,
        channel: 'mac_app_store',
        store: store,
        child: (_) => opener(_paid(), (_) {}),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Buy for €29,99'));
      await tester.pumpAndSettle();
      expect(
        find.text(
          'Your payment is pending. It unlocks when the store approves it.',
        ),
        findsOneWidget,
      );
      expect(find.text("It's yours."), findsNothing);
      expect(function.actions, isNot(contains('claim')));
    });

    testWidgets('already purchased in the store: reconcile, then granted', (
      tester,
    ) async {
      function.status = Map<String, dynamic>.of(masStatus);
      final store =
          FakeCollectionStore()
            ..outcomes.add(const CollectionStoreAlreadyPurchased());
      await pump(
        tester,
        channel: 'mac_app_store',
        store: store,
        child: (_) => opener(_paid(), (_) {}),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Buy for €29,99'));
      await tester.pumpAndSettle();
      expect(store.syncs, 1);
      expect(function.actions, containsAllInOrder(['intent', 'reconcile']));
      // Nothing reconciled: one more try, which buys and claims.
      expect(store.purchased.length, 2);
      expect(find.text("It's yours."), findsOneWidget);
      await tester.tap(find.text('Open the collection'));
      await tester.pumpAndSettle();
    });

    testWidgets('a Checkout return link is ignored in this edition', (
      tester,
    ) async {
      final container = await pump(
        tester,
        channel: 'mac_app_store',
        child: (_) => const SizedBox.shrink(),
      );
      await resumeCollectionCheckoutReturn(
        container,
        const CollectionCheckoutReturn.success(_sessionId),
      );
      await resumeCollectionCheckoutReturn(
        container,
        const CollectionCheckoutReturn.canceled(),
      );
      await tester.pump();
      expect(function.calls, isEmpty);
      expect(find.textContaining('Checkout'), findsNothing);
    });

    testWidgets('a store with no price offers a retry, never dollars', (
      tester,
    ) async {
      function.status = Map<String, dynamic>.of(masStatus);
      await pump(
        tester,
        channel: 'mac_app_store',
        store: FakeCollectionStore(prices: {}),
        child: (_) => opener(_paid(), (_) {}),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(find.text('Try again'), findsOneWidget);
      expect(
        find.text("The App Store didn't return a price. Please try again."),
        findsOneWidget,
      );
      expectNoWebOrStripe(tester);
    });
  });

  testWidgets('the unlock button sells where the app sells', (tester) async {
    await pump(
      tester,
      child: (_) => CollectionUnlockButton(collection: _paid()),
    );
    expect(find.text(r'Buy for $29.99'), findsOneWidget);
  });

  testWidgets('an access check outage is a retry, never a buy', (tester) async {
    final outage = Collection.fromJson({
      'id': 'id-tal',
      'slug': 'tal-games',
      'kind': 'book',
      'title': 'Tal',
      'access': 'premium',
      'offer': {
        'mode': 'paid',
        'price': {'tier': 3, 'productId': 'col_2999', 'usdCents': 2999},
      },
      'lockReason': 'access_check_unavailable',
    });
    await pump(
      tester,
      child: (_) => CollectionUnlockButton(collection: outage),
    );
    expect(find.textContaining('Buy'), findsNothing);
    expect(find.textContaining('Try again'), findsOneWidget);
  });

  testWidgets('the celebration is fully on screen from its first frame', (
    tester,
  ) async {
    await pump(
      tester,
      child:
          (context) => TextButton(
            onPressed:
                () => showCollectionCelebration(
                  context,
                  title: 'The Life and Games of Mikhail Tal',
                ),
            child: const Text('celebrate'),
          ),
    );
    await tester.tap(find.text('celebrate'));
    await tester.pump();

    for (final text in [
      "It's yours.",
      'The Life and Games of Mikhail Tal',
      'On your phone, desktop and the web.',
      'Open the collection',
    ]) {
      final found = find.text(text);
      expect(found, findsWidgets, reason: text);
      // Nothing above it fades: no opacity below 1 on the way to the root.
      final element = tester.element(found.first);
      element.visitAncestorElements((ancestor) {
        final widget = ancestor.widget;
        if (widget is Opacity) expect(widget.opacity, 1, reason: text);
        if (widget is FadeTransition) {
          expect(widget.opacity.value, 1, reason: text);
        }
        return true;
      });
    }
    expect(find.byType(CollectionCelebration), findsOneWidget);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Open the collection'));
    await tester.pumpAndSettle();
    expect(find.byType(CollectionCelebration), findsNothing);
  });
}
