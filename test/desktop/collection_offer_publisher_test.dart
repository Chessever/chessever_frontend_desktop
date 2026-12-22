// CONTRACT §11.2 and §11.3: the author's offer (five modes, the ladder, an
// exclusive Premium price) and copy rules, set on the console route for one
// collection, and the publish dialog's "How readers get it" section.
import 'dart:convert';
import 'dart:typed_data';

import 'package:chessever/desktop/services/collection_offer_publisher.dart';
import 'package:chessever/repository/gamebase/collections/collections_models.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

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
}
