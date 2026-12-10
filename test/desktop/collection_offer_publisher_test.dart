// CONTRACT §11.2 and §11.3: the author's offer (five modes, the ladder, an
// exclusive Premium price) and copy rules, set on the console route for one
// collection, and the publish dialog's "How readers get it" section.
import 'dart:convert';
import 'dart:typed_data';

import 'package:chessever/desktop/services/collection_offer_publisher.dart';
import 'package:chessever/desktop/widgets/library/collection_offer_fields.dart';
import 'package:chessever/repository/gamebase/collections/collections_models.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forui/forui.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

const _bookId = '11111111-2222-4333-8444-555555555555';

const _premiumCopy = CollectionCopyRules(
  copy: CollectionActionGroups(free: false, premium: true, buyers: true),
  save: CollectionActionGroups.buyersOnly,
);

Map<String, Object?> _console({
  String mode = 'premium',
  int? priceTier,
  int? premiumPriceTier,
  bool paidEnabled = true,
  String status = 'draft',
  Map<String, Object?>? copyRules,
}) => {
  'id': _bookId,
  'status': status,
  'access': mode == 'free' ? 'free' : 'premium',
  'mode': mode,
  'priceTier': priceTier,
  'premiumPriceTier': premiumPriceTier,
  'paidEnabled': paidEnabled,
  'copyRules':
      copyRules ??
      {
        // The server's defaults-filled rules: no group allows anyone.
        'copy': {'free': false, 'premium': false, 'buyers': false},
        'save': {'free': false, 'premium': false, 'buyers': false},
        'analysis': 'full',
      },
};

class _Adapter implements HttpClientAdapter {
  _Adapter(this.answer);

  ResponseBody Function(RequestOptions options) answer;
  final List<RequestOptions> requests = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    return answer(options);
  }

  @override
  void close({bool force = false}) {}
}

ResponseBody _json(Object body, [int status = 200]) => ResponseBody.fromString(
  jsonEncode(body),
  status,
  headers: {
    Headers.contentTypeHeader: [Headers.jsonContentType],
  },
);

GamebaseCollectionOfferPublisher _publisher(_Adapter adapter) =>
    GamebaseCollectionOfferPublisher(
      dio: Dio()..httpClientAdapter = adapter,
      endpoint:
          () => (
            base: 'https://proxy.test/functions/v1/gamebase-proxy',
            headers: const {
              'Authorization': 'Bearer member',
              'Accept': 'application/json',
            },
          ),
    );

class _FakePublisher implements CollectionOfferPublisher {
  _FakePublisher(this.settings);

  CollectionOfferSettings settings;
  final List<Map<String, Object?>> patches = [];
  CollectionOfferException? refuse;
  List<CollectionGameCopyRow> games = const [];
  final List<(Set<String>, CollectionCopyLevel?)> gameCopies = [];
  final List<(Set<String>, CollectionGameAccess?)> gameAccesses = [];
  CollectionOfferException? refuseGameCopy;

  @override
  Future<List<CollectionGameCopyRow>> listGames(String bookId) async => games;

  @override
  Future<void> setGameCopy(
    String bookId,
    Iterable<String> gameIds,
    CollectionCopyLevel? level,
  ) async {
    final refused = refuseGameCopy;
    if (refused != null) throw refused;
    gameCopies.add((gameIds.toSet(), level));
  }

  @override
  Future<void> setGameAccess(
    String bookId,
    Iterable<String> gameIds,
    CollectionGameAccess? access,
  ) async {
    gameAccesses.add((gameIds.toSet(), access));
  }

  @override
  bool get isConfigured => true;

  @override
  Future<CollectionOfferSettings> load(String bookId) async => settings;

  @override
  Future<CollectionOfferSettings> save(
    String bookId, {
    required CollectionOfferSettings before,
    required CollectionOfferSettings after,
  }) async {
    final refusal = refuse;
    if (refusal != null) throw refusal;
    patches.add(after.patchFrom(before));
    // As gamebase does: a new mode or price of a live book returns it to
    // review (a draft again).
    return settings = CollectionOfferSettings(
      mode: after.mode,
      priceTier: after.sentPriceTier,
      premiumPriceTier: after.sentPremiumPriceTier,
      copyRules: after.copyRules,
      paidEnabled: after.paidEnabled,
      status: after.sameOfferAs(before) ? before.status : 'draft',
    );
  }
}

void main() {
  group('the settings', () {
    test('read from the console detail', () {
      final s = CollectionOfferSettings.fromConsoleJson(
        _console(mode: 'paid_discount', priceTier: 5, premiumPriceTier: 2),
      );
      expect(s.mode, CollectionMode.paidDiscount);
      expect(s.priceTier, 5);
      expect(s.premiumPriceTier, 2);
      expect(s.paidEnabled, isTrue);
      expect(s.copyRules, CollectionCopyRules.defaults);
      // A mode keeps only the prices it has.
      final premium = CollectionOfferSettings.fromConsoleJson(
        _console(priceTier: 5, premiumPriceTier: 2),
      );
      expect(premium.priceTier, isNull);
      expect(premium.premiumPriceTier, isNull);
      final orPaid = CollectionOfferSettings.fromConsoleJson(
        _console(mode: 'premium_or_paid', priceTier: 1, premiumPriceTier: 1),
      );
      expect(orPaid.priceTier, 1);
      expect(orPaid.premiumPriceTier, isNull);
    });

    test('an older server with access only reads as that access', () {
      final s = CollectionOfferSettings.fromConsoleJson({'access': 'free'});
      expect(s.mode, CollectionMode.free);
      expect(s.paidEnabled, isFalse);
    });

    test('the checks mirror invalid_offer and paid_disabled', () {
      const base = CollectionOfferSettings(
        mode: CollectionMode.paid,
        paidEnabled: true,
      );
      expect(base.problem, 'Choose a price.');
      expect(base.copyWith(priceTier: () => 3).problem, isNull);
      final discount = base.copyWith(
        mode: CollectionMode.paidDiscount,
        priceTier: () => 3,
      );
      expect(discount.problem, 'Choose the Premium price.');
      expect(
        discount.copyWith(premiumPriceTier: () => 3).problem,
        'The Premium price must be lower than the price.',
      );
      expect(discount.copyWith(premiumPriceTier: () => 2).problem, isNull);
      const closed = CollectionOfferSettings(
        mode: CollectionMode.premiumOrPaid,
        priceTier: 1,
      );
      expect(closed.problem, contains('not open yet'));
      for (final mode in [CollectionMode.free, CollectionMode.premium]) {
        expect(CollectionOfferSettings(mode: mode).problem, isNull);
      }
    });

    test('the body sends the offer triple only when it changed', () {
      const before = CollectionOfferSettings(
        mode: CollectionMode.premium,
        paidEnabled: true,
      );
      final sold = before.copyWith(
        mode: CollectionMode.paidDiscount,
        priceTier: () => 3,
        premiumPriceTier: () => 1,
      );
      expect(sold.patchFrom(before), {
        'access': 'paid_discount',
        'priceTier': 3,
        'premiumPriceTier': 1,
      });
      // Back to Premium clears both prices.
      expect(before.patchFrom(sold), {
        'access': 'premium',
        'priceTier': null,
        'premiumPriceTier': null,
      });
      // A copy-only change keeps a published book published: no access.
      final moves = before.copyWith(
        copyRules: const CollectionCopyRules(
          copy: CollectionActionGroups(
            free: false,
            premium: true,
            buyers: false,
          ),
          save: CollectionActionGroups.buyersOnly,
          analysis: CollectionCopyLevel.moves,
        ),
      );
      expect(moves.patchFrom(before), {
        'copyRules': {
          'copy': {'free': false, 'premium': true, 'buyers': false},
          'save': {'free': false, 'premium': false, 'buyers': true},
          'analysis': 'moves',
          // CONTRACT §12: the whole rules go out, top switch included
          // (restricted and the whole-collection scope by default).
          'access': 'restricted',
          'scope': 'collection',
        },
      });
      expect(before.patchFrom(before), isEmpty);
    });

    test('per-game copy bodies hold only gameCopy, 500 games each', () {
      final ids = [for (var i = 0; i < 1201; i++) 'g$i', 'g0', ' '];
      final bodies = collectionGameCopyBodies(ids, CollectionCopyLevel.none);
      expect(bodies.map((b) => b.keys.single), everyElement('gameCopy'));
      expect(bodies.map((b) => (b['gameCopy']! as Map).length), [
        500,
        500,
        201,
      ]);
      expect((bodies.first['gameCopy']! as Map)['g0'], 'none');
      // The book default removes the entry.
      expect(collectionGameCopyBodies(['g1'], null), [
        {
          'gameCopy': {'g1': null},
        },
      ]);
      expect(collectionGameCopyBodies(const [], null), isEmpty);
    });

    test('per-game access bodies hold only gameAccess, 500 games each', () {
      final ids = [for (var i = 0; i < 501; i++) 'g$i', 'g0', ' '];
      final bodies = collectionGameAccessBodies(
        ids,
        CollectionGameAccess.buyers,
      );
      expect(bodies.map((b) => b.keys.single), everyElement('gameAccess'));
      expect(bodies.map((b) => (b['gameAccess']! as Map).length), [500, 1]);
      expect((bodies.first['gameAccess']! as Map)['g0'], 'buyers');
      // Removing the entry reads as restricted again.
      expect(collectionGameAccessBodies(['g1'], null), [
        {
          'gameAccess': {'g1': null},
        },
      ]);
      expect(collectionGameAccessBodies(const [], null), isEmpty);
    });

    test('a console game row carries its access entry and answer', () {
      final row = CollectionGameCopyRow.fromConsoleJson({
        'id': 'g1',
        'white': {'name': 'A'},
        'black': {'name': 'B'},
        'accessOverride': 'buyers',
        'access': 'buyers',
      });
      expect(row.accessOverride, CollectionGameAccess.buyers);
      expect(row.effectiveAccess, CollectionGameAccess.buyers);
      final bare = CollectionGameCopyRow.fromConsoleJson({
        'id': 'g2',
        'white': {'name': 'A'},
        'black': {'name': 'B'},
      });
      expect(bare.accessOverride, isNull);
      expect(
        bare.effectiveAccess,
        CollectionGameAccess.restricted,
        reason: 'a missing entry never opens a game',
      );
      expect(
        bare.withAccess(CollectionGameAccess.everyone).effectiveAccess,
        CollectionGameAccess.everyone,
      );
    });
  });

  group('the console route', () {
    test('load reads this one collection, as the member', () async {
      final adapter = _Adapter(
        (_) => _json({
          'status': 'success',
          'data': _console(mode: 'premium_or_paid', priceTier: 2),
        }),
      );
      final settings = await _publisher(adapter).load(_bookId);
      expect(settings.mode, CollectionMode.premiumOrPaid);
      expect(settings.priceTier, 2);
      final request = adapter.requests.single;
      expect(request.method, 'GET');
      expect(
        request.uri.toString(),
        'https://proxy.test/functions/v1/gamebase-proxy/api/superadmin/collections/$_bookId',
      );
      expect(request.headers['Authorization'], 'Bearer member');
    });

    test('save PATCHes what changed, then reads the console again', () async {
      final adapter = _Adapter(
        (options) => _json({
          'status': 'success',
          'data':
              options.method == 'PATCH'
                  ? {}
                  : _console(mode: 'paid', priceTier: 4, status: 'draft'),
        }),
      );
      const before = CollectionOfferSettings(
        mode: CollectionMode.premium,
        paidEnabled: true,
        status: 'published',
      );
      final saved = await _publisher(adapter).save(
        _bookId,
        before: before,
        after: before.copyWith(mode: CollectionMode.paid, priceTier: () => 4),
      );
      expect(adapter.requests.map((r) => r.method), ['PATCH', 'GET']);
      expect(adapter.requests.first.data, {
        'access': 'paid',
        'priceTier': 4,
        'premiumPriceTier': null,
      });
      expect(saved.mode, CollectionMode.paid);
      expect(saved.status, 'draft');
    });

    test('a copy-only change skips the offer check', () async {
      final adapter = _Adapter(
        (options) => _json({
          'status': 'success',
          'data': options.method == 'PATCH' ? {} : _console(mode: 'paid'),
        }),
      );
      // A sold book while selling is closed: its offer has a problem, but
      // the author changed only who may copy.
      const before = CollectionOfferSettings(
        mode: CollectionMode.paid,
        priceTier: 3,
        status: 'published',
      );
      expect(before.problem, isNotNull);
      await _publisher(adapter).save(
        _bookId,
        before: before,
        after: before.copyWith(copyRules: _premiumCopy),
      );
      expect(adapter.requests.map((r) => r.method), ['PATCH', 'GET']);
      expect(adapter.requests.first.data, {'copyRules': _premiumCopy.toJson()});
    });

    test('copy and offer: the copy rules go first, alone', () async {
      final adapter = _Adapter(
        (options) => _json({
          'status': 'success',
          'data': options.method == 'PATCH' ? {} : _console(mode: 'free'),
        }),
      );
      const before = CollectionOfferSettings(mode: CollectionMode.premium);
      await _publisher(adapter).save(
        _bookId,
        before: before,
        after: before.copyWith(
          mode: CollectionMode.free,
          copyRules: _premiumCopy,
        ),
      );
      expect(adapter.requests.map((r) => r.method), ['PATCH', 'PATCH', 'GET']);
      expect(adapter.requests[0].data, {'copyRules': _premiumCopy.toJson()});
      expect(adapter.requests[1].data, {
        'access': 'free',
        'priceTier': null,
        'premiumPriceTier': null,
      });
    });

    test('a refused offer says the copy rules were saved', () async {
      final adapter = _Adapter((options) {
        final offer = (options.data as Map?)?.containsKey('access') ?? false;
        return offer
            ? _json({
              'error': {'code': 'paid_disabled'},
            }, 422)
            : _json({'status': 'success', 'data': {}});
      });
      const before = CollectionOfferSettings(mode: CollectionMode.premium);
      try {
        await _publisher(adapter).save(
          _bookId,
          before: before,
          after: before.copyWith(
            mode: CollectionMode.free,
            copyRules: _premiumCopy,
          ),
        );
        fail('expected a refusal');
      } on CollectionOfferException catch (e) {
        expect(e.copyRulesSaved, isTrue);
        expect(e.message, startsWith('The copy rules were saved.'));
        expect(e.message, contains('Selling collections is not open yet'));
      }
      expect(adapter.requests.map((r) => r.method), ['PATCH', 'PATCH']);
    });

    test(
      'the games list follows total when the server pages by fewer',
      () async {
        final adapter = _Adapter((options) {
          final offset = options.queryParameters['offset'] as int;
          final count = offset >= 250 ? 0 : (250 - offset).clamp(0, 100);
          return _json({
            'status': 'success',
            'data': {
              'items': [
                for (var i = 0; i < count; i++)
                  {
                    'id': 'g${offset + i}',
                    'white': {'name': 'W'},
                    'black': {'name': 'B'},
                  },
              ],
              'total': 250,
            },
          });
        });
        final rows = await _publisher(adapter).listGames(_bookId);
        expect(rows, hasLength(250));
        expect(adapter.requests.map((r) => r.queryParameters['offset']), [
          0,
          100,
          200,
        ]);
      },
    );

    test(
      'the games list reads every page, with each game\'s own level',
      () async {
        Map<String, Object?> game(int i) => {
          'id': 'g$i',
          'white': {'name': 'White $i'},
          'black': {'name': 'Black $i'},
          'copy': i == 0 ? 'none' : 'full',
          'copyOverride': i == 0 ? 'none' : null,
        };
        final adapter = _Adapter((options) {
          final offset = options.queryParameters['offset'] as int;
          final count = offset == 0 ? 200 : 50;
          return _json({
            'status': 'success',
            'data': {
              'items': [for (var i = 0; i < count; i++) game(offset + i)],
              'total': 250,
              'limit': 200,
              'offset': offset,
            },
          });
        });
        final rows = await _publisher(adapter).listGames(_bookId);
        expect(rows, hasLength(250));
        expect(rows.first.id, 'g0');
        expect(rows.first.copyOverride, CollectionCopyLevel.none);
        expect(rows[1].copyOverride, isNull);
        expect(rows[1].card.white.name, 'White 1');
        expect(adapter.requests.map((r) => r.queryParameters['offset']), [
          0,
          200,
        ]);
        expect(
          adapter.requests.first.uri.path,
          '/functions/v1/gamebase-proxy/api/superadmin/collections/$_bookId/games',
        );
        expect(
          adapter.requests.first.headers['Authorization'],
          'Bearer member',
        );
      },
    );

    test('per-game copy PATCHes only gameCopy, in chunks', () async {
      final adapter = _Adapter((_) => _json({'status': 'success', 'data': {}}));
      await _publisher(adapter).setGameCopy(_bookId, [
        for (var i = 0; i < 501; i++) 'g$i',
      ], CollectionCopyLevel.moves);
      expect(adapter.requests.map((r) => r.method), ['PATCH', 'PATCH']);
      for (final request in adapter.requests) {
        expect((request.data as Map).keys, ['gameCopy']);
      }
      expect(((adapter.requests.last.data as Map)['gameCopy'] as Map), {
        'g500': 'moves',
      });
    });

    test('per-game access PATCHes only gameAccess, in chunks', () async {
      final adapter = _Adapter((_) => _json({'status': 'success', 'data': {}}));
      await _publisher(adapter).setGameAccess(_bookId, [
        for (var i = 0; i < 501; i++) 'g$i',
      ], CollectionGameAccess.everyone);
      expect(adapter.requests.map((r) => r.method), ['PATCH', 'PATCH']);
      for (final request in adapter.requests) {
        expect((request.data as Map).keys, ['gameAccess']);
        expect(request.uri.path, endsWith('/collections/$_bookId'));
      }
      expect(((adapter.requests.last.data as Map)['gameAccess'] as Map), {
        'g500': 'everyone',
      });
    });

    test('nothing changed: nothing is sent', () async {
      final adapter = _Adapter((_) => _json({}));
      const same = CollectionOfferSettings(mode: CollectionMode.free);
      await _publisher(adapter).save(_bookId, before: same, after: same);
      expect(adapter.requests, isEmpty);
    });

    test('an offer gamebase would refuse is never sent', () async {
      final adapter = _Adapter((_) => _json({}));
      const before = CollectionOfferSettings(
        mode: CollectionMode.premium,
        paidEnabled: true,
      );
      await expectLater(
        _publisher(adapter).save(
          _bookId,
          before: before,
          after: before.copyWith(mode: CollectionMode.paid),
        ),
        throwsA(isA<CollectionOfferException>()),
      );
      expect(adapter.requests, isEmpty);
    });

    for (final (status, body, words) in [
      (
        422,
        {
          'error': {'code': 'paid_disabled'},
        },
        'Selling collections is not open yet',
      ),
      (
        422,
        {
          'error': {
            'code': 'invalid_offer',
            'message': 'The Premium price must be lower.',
          },
        },
        'The Premium price must be lower.',
      ),
      (
        403,
        {
          'error': {'code': 'forbidden_field'},
        },
        'ChessEver sets the mode and price',
      ),
      (
        403,
        {
          'error': {'code': 'not_superadmin'},
        },
        'Ask ChessEver to make you a publisher',
      ),
      (403, {'error': 'route_not_allowed'}, 'not available here yet'),
      (401, <String, Object?>{}, 'Sign in again'),
    ]) {
      test('$status ${jsonEncode(body)} reads as words', () async {
        final adapter = _Adapter((_) => _json(body, status));
        const before = CollectionOfferSettings(mode: CollectionMode.premium);
        try {
          await _publisher(adapter).save(
            _bookId,
            before: before,
            after: before.copyWith(mode: CollectionMode.free),
          );
          fail('expected a refusal');
        } on CollectionOfferException catch (e) {
          expect(e.message, contains(words));
        }
      });
    }

    test('no book yet, or no session: nothing leaves', () async {
      final adapter = _Adapter((_) => _json({}));
      await expectLater(
        _publisher(adapter).load('book-1'),
        throwsA(isA<CollectionOfferException>()),
      );
      final unsigned = GamebaseCollectionOfferPublisher(
        dio: Dio()..httpClientAdapter = adapter,
        endpoint: () => null,
      );
      await expectLater(
        unsigned.load(_bookId),
        throwsA(isA<CollectionOfferException>()),
      );
      expect(adapter.requests, isEmpty);
    });
  });

  group('How readers get it', () {
    Future<_FakePublisher> pump(
      WidgetTester tester,
      CollectionOfferSettings settings, {
      String? bookId = _bookId,
      List<(CollectionOfferSettings, bool)>? saved,
    }) async {
      tester.view.physicalSize = const Size(900, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final fake = _FakePublisher(settings);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [collectionOfferPublisherProvider.overrideWithValue(fake)],
          child: MaterialApp(
            home: FTheme(
              data: FThemes.zinc.dark,
              child: Scaffold(
                body: SingleChildScrollView(
                  child: CollectionOfferFields(
                    bookId: bookId,
                    onSaved: (s, changed) => saved?.add((s, changed)),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      return fake;
    }

    String text(WidgetTester tester, String key) =>
        tester.widget<Text>(find.byKey(ValueKey(key))).data!;

    testWidgets('selling closed: Free and Premium only, and why', (
      tester,
    ) async {
      await pump(
        tester,
        const CollectionOfferSettings(mode: CollectionMode.premium),
      );
      expect(find.text('Free for everyone'), findsOneWidget);
      expect(find.text('Premium members'), findsWidgets);
      expect(find.text('Free with Premium, or buy it'), findsNothing);
      expect(find.text('Sold to everyone'), findsNothing);
      expect(find.text('Sold, Premium pays less'), findsNothing);
      expect(
        find.byKey(const ValueKey('collection-offer-paid-closed')),
        findsOneWidget,
      );
    });

    testWidgets('selling open: all five modes, and a price for sold ones', (
      tester,
    ) async {
      await pump(
        tester,
        const CollectionOfferSettings(
          mode: CollectionMode.premiumOrPaid,
          priceTier: 1,
          paidEnabled: true,
        ),
      );
      for (final mode in kCollectionOfferModes) {
        expect(
          find.byKey(ValueKey('collection-offer-mode-${mode.apiValue}')),
          findsOneWidget,
        );
      }
      expect(find.text('Price'), findsOneWidget);
      expect(find.text('Premium price'), findsNothing);
      expect(
        text(tester, 'collection-offer-summary'),
        r'Readers see: $9.99, free with Premium',
      );
      // The exclusive Premium price appears for paid_discount only.
      await tester.tap(
        find.byKey(const ValueKey('collection-offer-mode-paid_discount')),
      );
      await tester.pumpAndSettle();
      expect(find.text('Premium price'), findsOneWidget);
      await tester.tap(
        find.byKey(const ValueKey('collection-offer-mode-free')),
      );
      await tester.pumpAndSettle();
      expect(find.text('Price'), findsNothing);
      expect(text(tester, 'collection-offer-summary'), 'Readers see: Free');
    });

    testWidgets('a live book: the review note, then the offer is sent', (
      tester,
    ) async {
      final saved = <(CollectionOfferSettings, bool)>[];
      final fake = await pump(
        tester,
        const CollectionOfferSettings(
          mode: CollectionMode.premium,
          paidEnabled: true,
          status: 'published',
        ),
        saved: saved,
      );
      expect(
        find.byKey(const ValueKey('collection-offer-review-note')),
        findsNothing,
      );
      await tester.tap(
        find.byKey(const ValueKey('collection-offer-mode-free')),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('collection-offer-review-note')),
        findsOneWidget,
      );
      await tester.tap(find.text('Save and send for review'));
      await tester.pumpAndSettle();
      expect(fake.patches.single, {
        'access': 'free',
        'priceTier': null,
        'premiumPriceTier': null,
      });
      expect(saved.single.$2, isTrue);
      expect(
        find.textContaining('ChessEver reviews the new offer'),
        findsOneWidget,
      );
    });

    testWidgets('a sold mode without a price is not sent', (tester) async {
      final fake = await pump(
        tester,
        const CollectionOfferSettings(
          mode: CollectionMode.premium,
          paidEnabled: true,
        ),
      );
      await tester.tap(
        find.byKey(const ValueKey('collection-offer-mode-paid')),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('collection-offer-save-button')),
      );
      await tester.pumpAndSettle();
      expect(find.text('Choose a price.'), findsOneWidget);
      expect(fake.patches, isEmpty);
    });

    testWidgets('copy rules: who copies, who saves, what a copy holds', (
      tester,
    ) async {
      final saved = <(CollectionOfferSettings, bool)>[];
      final fake = await pump(
        tester,
        const CollectionOfferSettings(
          mode: CollectionMode.paid,
          priceTier: 3,
          paidEnabled: true,
          status: 'published',
        ),
        saved: saved,
      );
      // Restricted by default: nothing copies until the owner opens it.
      expect(
        text(tester, 'collection-offer-copy-summary'),
        'Nobody can copy the PGN. It stays in ChessEver.',
      );
      await tester.tap(
        find.byKey(const ValueKey('collection-offer-access-open')),
      );
      await tester.pumpAndSettle();
      // Open, but the default groups allow nobody yet.
      expect(
        text(tester, 'collection-offer-copy-summary'),
        'Nobody can copy the PGN. It stays in ChessEver.',
      );
      // Buyers may be allowed the PGN even on a sold book.
      await tester.tap(
        find.descendant(
          of: find.byKey(const ValueKey('collection-offer-copy')),
          matching: find.text('Buyers'),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        text(tester, 'collection-offer-copy-summary'),
        'Buyers can copy the PGN with its analysis.',
      );
      await tester.tap(
        find.descendant(
          of: find.byKey(const ValueKey('collection-offer-copy')),
          matching: find.text('Premium members'),
        ),
      );
      await tester.tap(
        find.byKey(const ValueKey('collection-offer-analysis-moves')),
      );
      await tester.pumpAndSettle();
      expect(
        text(tester, 'collection-offer-copy-summary'),
        'Premium members and buyers can copy the moves only.',
      );
      await tester.tap(
        find.descendant(
          of: find.byKey(const ValueKey('collection-offer-save')),
          matching: find.text('Free readers'),
        ),
      );
      await tester.pumpAndSettle();
      // Copy-only: no review note, and the book stays published.
      expect(
        find.byKey(const ValueKey('collection-offer-review-note')),
        findsNothing,
      );
      await tester.tap(find.text('Save how readers get it'));
      await tester.pumpAndSettle();
      expect(fake.patches.single, {
        'copyRules': {
          'copy': {'free': false, 'premium': true, 'buyers': true},
          'save': {'free': true, 'premium': false, 'buyers': false},
          'analysis': 'moves',
          'access': 'open',
          'scope': 'collection',
        },
      });
      expect(saved.single.$2, isFalse);
      expect(fake.settings.status, 'published');
      expect(find.text('Saved. The copy rules apply now.'), findsOneWidget);
    });

    testWidgets('a refusal is shown and the choices stay', (tester) async {
      final fake = await pump(
        tester,
        const CollectionOfferSettings(
          mode: CollectionMode.premium,
          paidEnabled: true,
        ),
      );
      fake.refuse = const CollectionOfferException(
        'Selling collections is not open yet. Choose Free or Premium.',
        code: 'paid_disabled',
      );
      await tester.tap(
        find.byKey(const ValueKey('collection-offer-mode-free')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save how readers get it'));
      await tester.pumpAndSettle();
      expect(
        find.text(
          'Selling collections is not open yet. Choose Free or Premium.',
        ),
        findsOneWidget,
      );
      expect(text(tester, 'collection-offer-summary'), 'Readers see: Free');
    });

    testWidgets('a refused offer after saved copy rules keeps them saved', (
      tester,
    ) async {
      final fake = await pump(
        tester,
        const CollectionOfferSettings(
          mode: CollectionMode.premium,
          paidEnabled: true,
        ),
      );
      fake.refuse = const CollectionOfferException(
        'The copy rules were saved. How readers get it was not: no.',
        copyRulesSaved: true,
      );
      await tester.tap(
        find.byKey(const ValueKey('collection-offer-mode-free')),
      );
      await tester.tap(
        find.byKey(const ValueKey('collection-offer-access-open')),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byKey(const ValueKey('collection-offer-copy')),
          matching: find.text('Premium members'),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save how readers get it'));
      await tester.pumpAndSettle();
      expect(find.textContaining('The copy rules were saved.'), findsOneWidget);
      // Only the offer is still unsaved: Undo puts back the mode and keeps
      // the copy rules that went through.
      await tester.tap(find.text('Undo changes'));
      await tester.pumpAndSettle();
      expect(text(tester, 'collection-offer-summary'), 'Readers see: Premium');
      expect(
        text(tester, 'collection-offer-copy-summary'),
        'Premium members can copy the PGN with its analysis.',
      );
    });

    testWidgets('Buyers can be set in every mode', (tester) async {
      await pump(
        tester,
        const CollectionOfferSettings(mode: CollectionMode.free),
      );
      await tester.tap(
        find.byKey(const ValueKey('collection-offer-access-open')),
      );
      await tester.pumpAndSettle();
      final buyers = tester.widget<FCheckbox>(
        find.ancestor(
          of: find.descendant(
            of: find.byKey(const ValueKey('collection-offer-copy')),
            matching: find.text('Buyers (only for sold collections)'),
          ),
          matching: find.byType(FCheckbox),
        ),
      );
      expect(buyers.enabled, isTrue);
    });

    testWidgets('single games: each one, or several at once', (tester) async {
      CollectionGameCopyRow row(String id, CollectionCopyLevel? override) =>
          CollectionGameCopyRow(
            card: CollectionGameCard(
              id: id,
              white: CollectionPlayerSide(name: 'White $id', key: 'w$id'),
              black: CollectionPlayerSide(name: 'Black $id', key: 'b$id'),
            ),
            copyOverride: override,
          );
      final fake = await pump(
        tester,
        const CollectionOfferSettings(
          mode: CollectionMode.premium,
          copyRules: CollectionCopyRules(
            copy: CollectionActionGroups.buyersOnly,
            save: CollectionActionGroups.buyersOnly,
            analysis: CollectionCopyLevel.moves,
          ),
        ),
      );
      fake.games = [row('g1', null), row('g2', CollectionCopyLevel.none)];
      expect(find.textContaining('chessever.com/account'), findsNothing);
      await tester.tap(find.byKey(const ValueKey('collection-game-copy-load')));
      await tester.pumpAndSettle();
      expect(find.text('White g1 - Black g1'), findsOneWidget);
      // The book default names the book's level; g2 keeps its own.
      Finder inRow(String id, String label) => find.descendant(
        of: find.byKey(ValueKey('collection-game-copy-row-$id')),
        matching: find.text(label),
      );
      expect(inRow('g1', 'Book default (Moves only)'), findsOneWidget);
      expect(inRow('g2', 'Not copyable'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('collection-game-copy-all')));
      await tester.pumpAndSettle();
      expect(find.text('2 selected'), findsOneWidget);
      await tester.tap(find.text('Copy for the selected games'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Moves and analysis').last);
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('collection-game-copy-apply')),
      );
      await tester.pumpAndSettle();
      final (ids, level) = fake.gameCopies.single;
      expect(ids, {'g1', 'g2'});
      expect(level, CollectionCopyLevel.full);
      expect(find.text('Saved for 2 games. It applies now.'), findsOneWidget);
      // Per-game choices never touch the book's offer or copy rules.
      expect(fake.patches, isEmpty);
    });

    testWidgets('per-game access: who may copy, each or several at once', (
      tester,
    ) async {
      CollectionGameCopyRow row(String id, CollectionGameAccess? override) =>
          CollectionGameCopyRow(
            card: CollectionGameCard(
              id: id,
              white: CollectionPlayerSide(name: 'White $id', key: 'w$id'),
              black: CollectionPlayerSide(name: 'Black $id', key: 'b$id'),
            ),
            accessOverride: override,
          );
      final fake = await pump(
        tester,
        const CollectionOfferSettings(
          mode: CollectionMode.premium,
          copyRules: CollectionCopyRules(
            copy: CollectionActionGroups.buyersOnly,
            save: CollectionActionGroups.buyersOnly,
            analysis: CollectionCopyLevel.full,
            access: CollectionPgnAccess.open,
            scope: CollectionCopyScope.perGame,
          ),
        ),
      );
      fake.games = [row('g1', CollectionGameAccess.buyers), row('g2', null)];
      // The whole-collection copy groups give way to the per-game choice.
      expect(find.byKey(const ValueKey('collection-offer-copy')), findsNothing);
      expect(
        text(tester, 'collection-offer-copy-summary'),
        'Each game decides who may copy it.',
      );
      await tester.tap(find.byKey(const ValueKey('collection-game-copy-load')));
      await tester.pumpAndSettle();
      // g1 keeps its stored entry; g2 has none and reads restricted.
      Finder inRow(String id, String label) => find.descendant(
        of: find.byKey(ValueKey('collection-game-copy-row-$id')),
        matching: find.text(label),
      );
      expect(inRow('g1', 'Buyers'), findsOneWidget);
      expect(inRow('g2', 'Restricted'), findsOneWidget);

      // One game at a time.
      await tester.tap(inRow('g2', 'Restricted'), warnIfMissed: false);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Everyone').last);
      await tester.pumpAndSettle();
      final (oneIds, oneAccess) = fake.gameAccesses.single;
      expect(oneIds, {'g2'});
      expect(oneAccess, CollectionGameAccess.everyone);
      expect(inRow('g2', 'Everyone'), findsOneWidget);

      // Several at once, through the shared selection.
      await tester.tap(find.byKey(const ValueKey('collection-game-copy-all')));
      await tester.pumpAndSettle();
      expect(find.text('2 selected'), findsOneWidget);
      await tester.tap(find.text('Who may copy the selected games'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Restricted').last);
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('collection-game-access-apply')),
      );
      await tester.pumpAndSettle();
      final (bulkIds, bulkAccess) = fake.gameAccesses.last;
      expect(bulkIds, {'g1', 'g2'});
      expect(bulkAccess, CollectionGameAccess.restricted);
      // Per-game choices never touch the book's offer or copy rules.
      expect(fake.patches, isEmpty);
    });

    testWidgets('restricted: no per-game access control, nothing written', (
      tester,
    ) async {
      final fake = await pump(
        tester,
        const CollectionOfferSettings(mode: CollectionMode.premium),
      );
      fake.games = [
        CollectionGameCopyRow(
          card: CollectionGameCard(
            id: 'g1',
            white: CollectionPlayerSide(name: 'White g1', key: 'wg1'),
            black: CollectionPlayerSide(name: 'Black g1', key: 'bg1'),
            copy: CollectionCopyLevel.full,
          ),
          accessOverride: CollectionGameAccess.everyone,
        ),
      ];
      await tester.tap(find.byKey(const ValueKey('collection-game-copy-load')));
      await tester.pumpAndSettle();
      expect(find.text('White g1 - Black g1'), findsOneWidget);
      expect(find.text('Who may copy the selected games'), findsNothing);
      expect(find.text('Everyone'), findsNothing);
      // The stored per-game value rides through: nothing was sent.
      expect(fake.gameAccesses, isEmpty);
    });

    testWidgets(
      'single games: a refused save over 500 games reads the list again',
      (tester) async {
        final fake = await pump(
          tester,
          const CollectionOfferSettings(mode: CollectionMode.premium),
        );
        fake.games = [
          for (var i = 0; i < kCollectionGameCopyMax + 1; i++)
            CollectionGameCopyRow(
              card: CollectionGameCard(
                id: 'g$i',
                white: CollectionPlayerSide(name: 'White $i', key: 'w$i'),
                black: CollectionPlayerSide(name: 'Black $i', key: 'b$i'),
              ),
            ),
        ];
        fake.refuseGameCopy = const CollectionOfferException('Refused.');
        await tester.tap(
          find.byKey(const ValueKey('collection-game-copy-load')),
        );
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const ValueKey('collection-game-copy-all')),
        );
        await tester.pumpAndSettle();
        await tester.tap(
          find.text('Copy for the selected games'),
          warnIfMissed: false,
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Not copyable').last);
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const ValueKey('collection-game-copy-apply')),
        );
        await tester.pumpAndSettle();
        // Part of it may have been saved: the list is not shown as it was.
        expect(find.text('Refused.'), findsOneWidget);
        expect(find.text('White 0 - Black 0'), findsNothing);
        expect(find.text('Retry'), findsOneWidget);
      },
    );

    testWidgets('before the first save: a line, no choices', (tester) async {
      await pump(
        tester,
        const CollectionOfferSettings(mode: CollectionMode.premium),
        bookId: null,
      );
      expect(find.textContaining('Save the collection once'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('collection-offer-mode-free')),
        findsNothing,
      );
    });
  });
}
