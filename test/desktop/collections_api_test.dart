import 'dart:convert';
import 'dart:typed_data';

import 'package:chessever/desktop/services/collections_reader.dart'
    show CollectionsReader;
import 'package:chessever/repository/gamebase/collections/collection_search_query.dart';
import 'package:chessever/repository/gamebase/collections/collections_models.dart';
import 'package:chessever/repository/gamebase/gamebase_repository.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

/// Answers each request from a queue and records what was asked.
class _Adapter implements HttpClientAdapter {
  final List<RequestOptions> requests = [];
  final List<(int, Object)> answers = [];

  void answer(int status, Object body) => answers.add((status, body));

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    final (status, body) = answers.removeAt(0);
    return ResponseBody.fromString(
      jsonEncode(body),
      status,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

Map<String, Object?> _ok(Object? data) => {'status': 'success', 'data': data};

Map<String, Object?> _book(String slug) => {
  'id': 'id-$slug',
  'slug': slug,
  'kind': 'book',
  'title': 'Title $slug',
  'gameCount': 3,
};

void main() {
  test('collection requests recheck the tab pass on every read', () async {
    final adapter = _Adapter()
      ..answer(200, _ok(_book('sample')))
      ..answer(200, _ok(_book('sample')));
    String? token = 'tab-only';
    final api = GamebaseRepository(
      Dio()..httpClientAdapter = adapter,
      baseUrl: 'https://example.org',
      collectionRewardToken: () => token,
    );
    await api.getCollection('sample');
    token = null;
    await api.getCollection('sample');
    expect(adapter.requests.first.headers['x-rewarded-session'], 'tab-only');
    expect(adapter.requests.first.headers['Cache-Control'], 'no-cache');
    expect(adapter.requests.last.headers.containsKey('x-rewarded-session'), isFalse);
  });

  test('publication and game-addition dates stay distinct and optional', () {
    final collection = Collection.fromJson({
      ..._book('dated'),
      'publishedAt': '2026-10-01T10:00:00Z',
      'lastGameAddedAt': '2026-11-02T14:30:00Z',
      'updatedAt': '2026-11-03T10:00:00Z',
    });
    expect(collection.publishedAt, DateTime.utc(2026, 10, 1, 10));
    expect(collection.lastGameAddedAt, DateTime.utc(2026, 11, 2, 14, 30));
    expect(Collection.fromJson(_book('legacy')).lastGameAddedAt, isNull);
    expect(
      Collection.fromJson({
        ..._book('edited'),
        'updatedAt': '2026-11-03T10:00:00Z',
      }).lastGameAddedAt,
      isNull,
      reason: 'metadata edits do not prove a game was added',
    );
  });

  late _Adapter adapter;
  late GamebaseRepository api;

  setUp(() {
    adapter = _Adapter();
    api = GamebaseRepository(
      Dio()..httpClientAdapter = adapter,
      baseUrl: 'https://proxy.test/functions/v1/gamebase-proxy',
      collectionOffersChannel: kCollectionOffersStripe,
    );
  });

  test(
    'the catalog is read through the proxy with the search as sent',
    () async {
      adapter.answer(
        200,
        _ok({
          'items': [_book('a'), _book('b')],
          'total': 2,
          'limit': 40,
          'offset': 0,
        }),
      );

      final page = await api.searchCollectionBooks(
        search: const CollectionSearchQuery(
          text: ' najdorf ',
          eco: 'b90',
          minYear: 1960,
          maxYear: 1972,
          authorId: 'account:0123456789abcdef0123456789abcdef',
        ),
        offset: 40,
      );

      expect(page.items.map((c) => c.slug), ['a', 'b']);
      final request = adapter.requests.single;
      expect(request.method, 'GET');
      expect(
        request.uri.path,
        '/functions/v1/gamebase-proxy/api/collections/catalog/books',
      );
      expect(request.uri.queryParameters, {
        'q': 'najdorf',
        'eco': 'B90',
        'minYear': '1960',
        'maxYear': '1972',
        'authorId': 'account:0123456789abcdef0123456789abcdef',
        'limit': '40',
        'offset': '40',
        'offers': 'stripe',
      });
    },
  );

  test(
    'a gamebase before 1.17.0 that refuses offers= is asked again without it',
    () async {
      // Today's gamebase validates the catalog strictly: an unknown query
      // key is a 400. The read must still work, once, and not ask twice.
      adapter
        ..answer(400, {
          'status': 'error',
          'error': {'message': 'Failed to validate request'},
        })
        ..answer(
          200,
          _ok({
            'items': [_book('a')],
            'total': 1,
            'limit': 40,
            'offset': 0,
          }),
        )
        ..answer(200, _ok({'items': [], 'total': 0, 'limit': 40, 'offset': 0}));

      final page = await api.searchCollectionBooks(
        search: const CollectionSearchQuery(),
      );
      expect(page.items.map((c) => c.slug), ['a']);
      expect(adapter.requests, hasLength(2));
      expect(adapter.requests[0].uri.queryParameters['offers'], 'stripe');
      expect(
        adapter.requests[1].uri.queryParameters.containsKey('offers'),
        isFalse,
      );

      await api.searchCollectionBooks(search: const CollectionSearchQuery());
      expect(adapter.requests, hasLength(3));
      expect(
        adapter.requests[2].uri.queryParameters.containsKey('offers'),
        isFalse,
      );
    },
  );

  test(
    'a 400 that is not about offers= still fails, after one retry',
    () async {
      final refusal = {
        'status': 'error',
        'error': {'message': 'Failed to validate request'},
      };
      adapter
        ..answer(400, refusal)
        ..answer(400, refusal);
      await expectLater(
        api.searchCollectionBooks(search: const CollectionSearchQuery()),
        throwsA(isA<CollectionsRequestException>()),
      );
      expect(adapter.requests, hasLength(2));
    },
  );

  test(
    'a sort and its direction go out only when they are not the default',
    () async {
      Future<Map<String, String>> sent(CollectionSearchQuery search) async {
        adapter.answer(
          200,
          _ok({'items': [], 'total': 0, 'limit': 40, 'offset': 0}),
        );
        await api.searchCollectionBooks(search: search);
        return Map.of(adapter.requests.last.uri.queryParameters)
          ..remove('limit')
          ..remove('offset')
          ..remove('offers');
      }

      expect(await sent(const CollectionSearchQuery()), isEmpty);
      // A column in its natural direction: names from A, counts from the top.
      expect(await sent(const CollectionSearchQuery(sort: 'name')), {
        'sort': 'name',
      });
      expect(
        await sent(const CollectionSearchQuery(sort: 'name', order: 'asc')),
        {'sort': 'name'},
      );
      expect(
        await sent(const CollectionSearchQuery(sort: 'stars', order: 'desc')),
        {'sort': 'stars'},
      );
      // The other direction is asked for by name.
      expect(
        await sent(const CollectionSearchQuery(sort: 'author', order: 'desc')),
        {'sort': 'author', 'order': 'desc'},
      );
      expect(
        await sent(const CollectionSearchQuery(sort: 'games', order: 'asc')),
        {'sort': 'games', 'order': 'asc'},
      );
      expect(
        await sent(const CollectionSearchQuery(sort: 'views', order: 'asc')),
        {'sort': 'views', 'order': 'asc'},
      );
      // The phone's dated sorts are untouched.
      expect(await sent(const CollectionSearchQuery(sort: 'newest')), {
        'sort': 'newest',
      });
    },
  );

  test('authors come back with their photo and counts', () async {
    adapter.answer(
      200,
      _ok({
        'items': [
          {
            'id': 'account:0123456789abcdef0123456789abcdef',
            'name': 'Elif Demir',
            'avatarUrl': 'https://img.test/a.png',
            'bookCount': 2,
            'gameCount': 96,
          },
        ],
        'total': 1,
      }),
    );

    final authors = await api.searchCollectionAuthors(limit: 100);

    expect(authors.total, 1);
    expect(authors.items.single.name, 'Elif Demir');
    expect(authors.items.single.bookCount, 2);
    expect(authors.items.single.hasCatalogIdentity, isTrue);
    expect(adapter.requests.single.uri.queryParameters['limit'], '100');
  });

  test('a collection is read by slug, and a fresh read says so', () async {
    adapter
      ..answer(200, _ok({..._book('my book'), 'contentLocked': true}))
      ..answer(200, _ok({..._book('my book'), 'contentLocked': false}));

    final locked = await api.getCollection('my book');
    final open = await api.getCollection('my book', fresh: true);

    expect(locked.contentLocked, isTrue);
    expect(open.contentLocked, isFalse);
    expect(
      adapter.requests.first.uri.path,
      '/functions/v1/gamebase-proxy/api/collections/my%20book',
    );
    expect(adapter.requests.first.headers['Cache-Control'], isNull);
    expect(adapter.requests.last.headers['Cache-Control'], 'no-cache');
  });

  test('games ask for their PGN and carry the search and the player', () async {
    adapter.answer(
      200,
      _ok({
        'items': [
          {
            'id': 'g1',
            'white': {'name': 'A'},
            'black': {'name': 'B'},
            'pgn': '1. e4 e5 *',
          },
        ],
        'total': 1,
        'limit': 200,
        'offset': 0,
      }),
    );

    final page = await api.getCollectionGames(
      'endgames',
      includePgn: true,
      limit: 200,
      playerKey: 'fide:1503014',
      search: const CollectionSearchQuery(result: '1-0'),
    );

    expect(page.items.single.pgn, '1. e4 e5 *');
    expect(adapter.requests.single.uri.queryParameters, {
      'result': '1-0',
      'player': 'fide:1503014',
      'include': 'pgn',
      'limit': '200',
      'offset': '0',
      'offers': 'stripe',
    });
  });

  test('a book order never reaches a collection\'s games endpoint', () async {
    // The games endpoint sorts by default|newest|oldest|name only and
    // answers anything else with a 400 before it checks Premium: the
    // 22.20.6 catalog order `lastGameAdded` leaking here made every book
    // read "Couldn't load the games."
    for (final sort in ['lastGameAdded', 'publishedAt', 'stars']) {
      adapter.answer(
        200,
        _ok({'items': [], 'total': 0, 'limit': 200, 'offset': 0}),
      );
      await CollectionsReader(api).searchGames(
        'exchange-sacrifice',
        search: CollectionSearchQuery(text: 'tal', sort: sort, order: 'asc'),
      );
      expect(adapter.requests.last.uri.queryParameters, {
        'q': 'tal',
        'include': 'pgn',
        'limit': '200',
        'offset': '0',
        'offers': 'stripe',
      }, reason: sort);
    }

    // The orders the endpoint knows go through as asked.
    adapter.answer(
      200,
      _ok({'items': [], 'total': 0, 'limit': 200, 'offset': 0}),
    );
    await CollectionsReader(api).searchGames(
      'exchange-sacrifice',
      search: const CollectionSearchQuery(sort: 'newest'),
    );
    expect(adapter.requests.last.uri.queryParameters['sort'], 'newest');
  });

  test('the Premium gate arrives as a gate, with the server\'s code', () async {
    adapter.answer(402, {
      'status': 'error',
      'error': {'message': 'Premium required', 'code': 'premium_required'},
    });

    await expectLater(
      api.getCollectionGames('zurich-1953', includePgn: true),
      throwsA(
        isA<CollectionsRequestException>()
            .having((e) => e.isPremiumGate, 'isPremiumGate', isTrue)
            .having((e) => e.statusCode, 'statusCode', 402),
      ),
    );
  });

  test('a proxy that predates collections reads as not available', () async {
    adapter
      ..answer(403, {'error': 'route_not_allowed'})
      ..answer(405, {'error': 'method_not_allowed'});

    await expectLater(
      api.searchCollectionBooks(),
      throwsA(
        isA<CollectionsRequestException>().having(
          (e) => e.isNotAvailable,
          'isNotAvailable',
          isTrue,
        ),
      ),
    );
    await expectLater(
      api.recordCollectionEngagement('endgames', {'starred': true}, star: true),
      throwsA(
        isA<CollectionsRequestException>().having(
          (e) => e.isNotAvailable,
          'isNotAvailable',
          isTrue,
        ),
      ),
    );
  });

  test('a bad search keeps its status, so the list can explain it', () async {
    // Asked once more without offers= (a gamebase before 1.17.0 refuses
    // unknown keys); the search is still bad, so the 400 stands.
    final refusal = {
      'status': 'error',
      'error': {'message': 'Invalid eco'},
    };
    adapter
      ..answer(400, refusal)
      ..answer(400, refusal);

    await expectLater(
      api.searchCollectionBooks(search: const CollectionSearchQuery(eco: 'ZZ')),
      throwsA(
        isA<CollectionsRequestException>().having(
          (e) => e.statusCode,
          'statusCode',
          400,
        ),
      ),
    );
  });

  test('a network failure is a plain load failure', () async {
    adapter.answer(502, {'error': 'gamebase_upstream_unavailable'});

    await expectLater(
      api.getCollectionPlayers('endgames'),
      throwsA(
        isA<CollectionsRequestException>()
            .having((e) => e.isNotAvailable, 'isNotAvailable', isFalse)
            .having((e) => e.isPremiumGate, 'isPremiumGate', isFalse),
      ),
    );
  });

  test(
    'a view is a POST with the reader id, a star a PUT with the flag',
    () async {
      adapter
        ..answer(200, _ok({'viewCount': 12, 'starCount': 3}))
        ..answer(200, _ok({'viewCount': 12, 'starCount': 4}));

      final viewed = await api.recordCollectionEngagement('endgames', {
        'viewerId': '11111111-2222-4333-8444-555555555555',
      });
      final starred = await api.recordCollectionEngagement('endgames', {
        'starred': true,
      }, star: true);

      expect(viewed['viewCount'], 12);
      expect(starred['starCount'], 4);
      expect(adapter.requests.first.method, 'POST');
      expect(
        adapter.requests.first.uri.path,
        '/functions/v1/gamebase-proxy/api/collections/endgames/view',
      );
      expect(adapter.requests.first.data, {
        'viewerId': '11111111-2222-4333-8444-555555555555',
      });
      expect(adapter.requests.last.method, 'PUT');
      expect(
        adapter.requests.last.uri.path,
        '/functions/v1/gamebase-proxy/api/collections/endgames/star',
      );
      expect(adapter.requests.last.data, {'starred': true});
    },
  );

  test('event bindings repeat their keys and skip an empty question', () async {
    expect(await api.getCollectionsForEvent(CollectionEventAnchors()), isEmpty);
    expect(adapter.requests, isEmpty);

    adapter.answer(
      200,
      _ok({
        'books': [_book('bound')],
      }),
    );
    final books = await api.getCollectionsForEvent(
      CollectionEventAnchors(groups: ['gb_1'], tours: ['t1', 't2']),
    );

    expect(books.single.slug, 'bound');
    final uri = adapter.requests.single.uri;
    expect(uri.path, '/functions/v1/gamebase-proxy/api/collections/for-event');
    expect(uri.queryParametersAll['tour'], ['t1', 't2']);
    expect(uri.queryParametersAll['group'], ['gb_1']);
  });
}
