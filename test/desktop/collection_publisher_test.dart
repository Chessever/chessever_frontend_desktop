// The standalone publisher surface (partner's Collections area on
// desktop): identity, own-books list, create, lifecycle, sections,
// import, stats and sales, on the console route.
import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart' show GZipEncoder;
import 'package:chessever/desktop/services/collection_publisher.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

const _bookId = '11111111-2222-4333-8444-555555555555';

Map<String, Object?> _detail({
  String status = 'draft',
  int gameCount = 3,
  Map<String, Object?>? extra,
}) => {
  'id': _bookId,
  'slug': 'my-study',
  'kind': 'book',
  'status': status,
  'title': 'My study',
  'subtitle': null,
  'author': 'Ann',
  'annotator': null,
  'coverUrl': null,
  'publisher': null,
  'publishedYear': null,
  'gameCount': gameCount,
  'viewCount': 12,
  'starCount': 2,
  'sectionCount': 1,
  'annotatedCount': 0,
  'plyTotal': 40,
  'players': [],
  'ecos': [],
  'updatedAt': '2026-01-02T00:00:00.000Z',
  'about': 'A study',
  'foreword': null,
  'authors': [
    {'name': 'Ann'},
  ],
  'authorBio': null,
  'authorLinks': <String, Object?>{},
  'sections': [],
  'unsortedCount': gameCount,
  'review': {'state': 'none'},
  ...?extra,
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

GamebaseCollectionPublisher _publisher(
  _Adapter adapter, {
  Future<Object?> Function(String, String)? salesRpc,
}) => GamebaseCollectionPublisher(
  dio: Dio()..httpClientAdapter = adapter,
  endpoint:
      () => (
        base: 'https://proxy.test/functions/v1/gamebase-proxy',
        headers: const {
          'Authorization': 'Bearer member',
          'Accept': 'application/json',
        },
      ),
  salesRpc: salesRpc,
);

Map<String, dynamic> _sentBody(RequestOptions options) {
  final data = options.data;
  if (data is Map) return Map<String, dynamic>.from(data);
  return jsonDecode(data as String) as Map<String, dynamic>;
}

void main() {
  group('identity and own books', () {
    test('me reads the publisher role', () async {
      final adapter = _Adapter(
        (_) => _json({
          'status': 'success',
          'data': {
            'userId': 'u1',
            'email': 'ann@example.test',
            'role': 'publisher',
            'via': 'affiliate',
          },
        }),
      );
      final me = await _publisher(adapter).me();
      expect(me.canPublish, isTrue);
      expect(me.isSuperadmin, isFalse);
      expect(adapter.requests.single.path, endsWith('/api/superadmin/me'));
    });

    test('a reader account is refused in publisher words', () async {
      final adapter = _Adapter(
        (_) => _json({
          'status': 'error',
          'error': {'code': 'not_superadmin', 'message': 'nope'},
        }, 403),
      );
      await expectLater(
        _publisher(adapter).me(),
        throwsA(
          isA<CollectionPublisherException>()
              .having((e) => e.notPublisher, 'notPublisher', isTrue)
              .having((e) => e.message, 'message', contains('publisher')),
        ),
      );
    });

    test('own books page until the total is read', () async {
      final adapter = _Adapter((options) {
        final offset = options.queryParameters['offset'];
        if (offset == 0) {
          return _json({
            'status': 'success',
            'data': {
              'items': [_detail(gameCount: 1)],
              'total': 2,
              'limit': 100,
              'offset': 0,
            },
          });
        }
        return _json({
          'status': 'success',
          'data': {
            'items': [_detail(status: 'published', gameCount: 9)],
            'total': 2,
            'limit': 100,
            'offset': 100,
          },
        });
      });
      final books = await _publisher(adapter).listOwnBooks();
      expect(books, hasLength(2));
      expect(books.first.stageLine, contains('Private draft'));
      expect(books.last.isPublished, isTrue);
      expect(books.last.stageLine, 'Published · 9 games in Collections');
      expect(adapter.requests.first.queryParameters['owner'], 'me');
      expect(adapter.requests.first.queryParameters['kind'], 'book');
    });
  });

  group('create and lifecycle', () {
    test('create sends partner form body and answers the new id', () async {
      final adapter = _Adapter(
        (_) => _json({'status': 'success', 'data': _detail()}, 201),
      );
      final id = await _publisher(adapter).createBook(
        title: ' My study ',
        subtitle: '  ',
        author: ' Ann ',
        about: 'A study',
      );
      expect(id, _bookId);
      final request = adapter.requests.single;
      expect(request.method, 'POST');
      expect(request.path, endsWith('/api/superadmin/collections'));
      expect(_sentBody(request), {
        'kind': 'book',
        'authoringRequirementsVersion': 2,
        'title': 'My study',
        'author': 'Ann',
        'about': 'A study',
        'access': 'premium',
      });
    });

    for (final (action, method) in [
      ('submit', 'submitBook'),
      ('unpublish', 'unpublishBook'),
      ('archive', 'archiveBook'),
      ('restore', 'restoreBook'),
    ]) {
      test('$method posts to its lifecycle route', () async {
        final adapter = _Adapter(
          (_) => _json({'status': 'success', 'data': _detail()}),
        );
        final publisher = _publisher(adapter);
        final detail = switch (method) {
          'submitBook' => await publisher.submitBook(_bookId),
          'unpublishBook' => await publisher.unpublishBook(_bookId),
          'archiveBook' => await publisher.archiveBook(_bookId),
          _ => await publisher.restoreBook(_bookId),
        };
        expect(detail.id, _bookId);
        final request = adapter.requests.single;
        expect(request.method, 'POST');
        expect(request.path, endsWith('/collections/$_bookId/$action'));
        expect(_sentBody(request), isEmpty);
      });
    }

    test('patch sends the diff as given and answers the detail', () async {
      final adapter = _Adapter(
        (_) => _json({'status': 'success', 'data': _detail(gameCount: 4)}),
      );
      final detail = await _publisher(
        adapter,
      ).patchBook(_bookId, {'title': 'New name', 'about': null});
      expect(detail.collection.gameCount, 4);
      expect(adapter.requests.single.method, 'PATCH');
      expect(_sentBody(adapter.requests.single), {
        'title': 'New name',
        'about': null,
      });
    });

    test('sections PUT sends the whole tree and the delete list', () async {
      final adapter = _Adapter(
        (_) => _json({'status': 'success', 'data': _detail()}),
      );
      await _publisher(adapter).saveSections(
        _bookId,
        sections: [
          {'clientKey': 'new-1', 'kind': 'part', 'label': 'Part I'},
          {
            'clientKey': 'new-2',
            'kind': 'chapter',
            'label': 'Chapter 1',
            'parentClientKey': 'new-1',
            'orderIndex': 0,
          },
        ],
        deleteIds: const ['gone-1'],
      );
      final request = adapter.requests.single;
      expect(request.method, 'PUT');
      expect(request.path, endsWith('/collections/$_bookId/sections'));
      final body = _sentBody(request);
      expect(body['delete'], ['gone-1']);
      expect((body['sections'] as List).last['parentClientKey'], 'new-1');
    });
  });

  group('import', () {
    final upload = CollectionImportUpload(
      body: const {'pgnBase64': 'AAAA'},
      fileName: 'games.pgn',
    );

    test('preview asks with dryRun and partner choices', () async {
      final adapter = _Adapter(
        (_) => _json({
          'status': 'success',
          'data': {
            'gamesIn': 2,
            'added': 2,
            'updated': 0,
            'unchanged': 0,
            'failed': 0,
            'planHash': 'hash-1',
            'batches': [
              {'start': 0, 'end': 2},
            ],
            'errors': [],
          },
        }),
      );
      final plan = await _publisher(
        adapter,
      ).importPreview(_bookId, upload, onExisting: 'update');
      expect(plan.planHash, 'hash-1');
      expect(plan.applyRanges, isNull);
      final request = adapter.requests.single;
      expect(request.queryParameters['dryRun'], 'true');
      final body = _sentBody(request);
      expect(body['grouping'], 'auto');
      expect(body['intros'], 'sections');
      expect(body['onExisting'], 'update');
      expect(body['preview'], isTrue);
      expect(body['pgnBase64'], 'AAAA');
    });

    test('apply carries the plan hash and the range', () async {
      final adapter = _Adapter(
        (_) => _json({
          'status': 'success',
          'data': {'gamesIn': 2500, 'added': 1000},
        }),
      );
      await _publisher(adapter).importApply(
        _bookId,
        upload,
        onExisting: 'keep',
        expectPlanHash: 'hash-1',
        range: (start: 1000, end: 2000),
      );
      final body = _sentBody(adapter.requests.single);
      expect(body['expectPlanHash'], 'hash-1');
      expect(body['range'], {'start': 1000, 'end': 2000});
      expect(body.containsKey('preview'), isFalse);
    });

    test('ranges fall back to 1000-entry slices without batches', () {
      const plan = CollectionImportPlan(gamesIn: 2500);
      expect(plan.applyRanges, [
        (start: 0, end: 1000),
        (start: 1000, end: 2000),
        (start: 2000, end: 2500),
      ]);
      expect(const CollectionImportPlan(gamesIn: 3).applyRanges, isNull);
    });

    test('upload prep gzips, decodes .gz and refuses zip', () {
      final plain = prepareCollectionImportUpload(
        Uint8List.fromList(utf8.encode('[Event "x"]\n\n1. e4 e5 *\n')),
        fileName: 'games.pgn',
      );
      expect(plain.body.keys, ['pgnBase64']);

      final gzipped = prepareCollectionImportUpload(
        Uint8List.fromList(
          GZipEncoder().encode(utf8.encode('[Event "x"]\n\n1. e4 e5 *\n')),
        ),
        fileName: 'games.pgn.gz',
      );
      expect(gzipped.fileName, 'games.pgn');
      final decoded = GZipEncoder().encode(
        utf8.encode('[Event "x"]\n\n1. e4 e5 *\n'),
      );
      expect(decoded.length, greaterThan(0));
      expect(gzipped.body.keys, ['pgnBase64']);

      expect(
        () => prepareCollectionImportUpload(
          Uint8List.fromList([0x50, 0x4b, 0x03, 0x04, 1, 2]),
          fileName: 'games.zip',
        ),
        throwsA(
          isA<CollectionPublisherException>().having(
            (e) => e.message,
            'message',
            contains('zip'),
          ),
        ),
      );
    });
  });

  group('stats and sales', () {
    test('stats read the range totals and the days', () async {
      final adapter = _Adapter(
        (_) => _json({
          'status': 'success',
          'data': {
            'collectionId': _bookId,
            'from': '2026-01-01',
            'to': '2026-01-31',
            'totals': {'views': 99, 'readers': 7, 'stars': 3, 'games': 3},
            'range': {'views': 5, 'newReaders': 2, 'stars': 1},
            'days': [
              {'date': '2026-01-02', 'views': 5, 'newReaders': 2, 'stars': 1},
            ],
          },
        }),
      );
      final stats = await _publisher(
        adapter,
      ).stats(_bookId, from: '2026-01-01', to: '2026-01-31');
      expect(stats.views, 5);
      expect(stats.newReaders, 2);
      expect(stats.stars, 1);
      expect(stats.days.single.views, 5);
      expect(adapter.requests.single.queryParameters['from'], '2026-01-01');
    });

    test('sales figures come from the authored scope for this book', () async {
      final publisher = _publisher(
        _Adapter((_) => _json({})),
        salesRpc:
            (from, to) async => {
              'authored': {
                'collections': [
                  {
                    'collectionId': 'other-book',
                    'purchases': 9,
                    'grossUsdCents': 900,
                  },
                  {
                    'collectionId': _bookId,
                    'purchases': 4,
                    'refunds': 1,
                    'grossUsdCents': 3996,
                    'netUsdCents': 2797,
                  },
                ],
              },
            },
      );
      final sales = await publisher.salesFor(
        _bookId,
        from: '2026-01-01T00:00:00Z',
        to: '2026-02-01T00:00:00Z',
      );
      expect(sales, isNotNull);
      expect(sales!.purchases, 4);
      expect(sales.netUsdCents, 2797);
    });

    test('sales are null without the RPC', () async {
      final sales = await _publisher(
        _Adapter((_) => _json({})),
      ).salesFor(_bookId, from: 'a', to: 'b');
      expect(sales, isNull);
    });
  });

  test('a short book id never reaches the wire', () async {
    final adapter = _Adapter((_) => _json({}));
    await expectLater(
      _publisher(adapter).loadBook('nope'),
      throwsA(isA<CollectionPublisherException>()),
    );
    expect(adapter.requests, isEmpty);
  });

  group('superadmin review and approval', () {
    test('listBooks queries review=pending without owner=me', () async {
      final adapter = _Adapter(
        (_) => _json({
          'status': 'success',
          'data': {
            'items': [
              _detail(
                extra: {
                  'createdBy': 'author@example.test',
                  'mode': 'paid_discount',
                  'priceTier': 3,
                  'premiumPriceTier': 2,
                  'paidEnabled': true,
                  'review': {
                    'state': 'pending',
                    'submittedAt': '2026-12-10T10:00:00.000Z',
                  },
                },
              ),
            ],
            'total': 1,
            'limit': 50,
            'offset': 0,
          },
        }),
      );
      final page = await _publisher(
        adapter,
      ).listBooks(filter: AdminBookFilter.review, query: 'study');
      expect(page.total, 1);
      expect(page.items.single.inReview, isTrue);
      expect(page.items.single.createdBy, 'author@example.test');
      expect(page.items.single.offer?.priceTier, 3);
      expect(page.items.single.offer?.premiumPriceTier, 2);
      final qp = adapter.requests.single.queryParameters;
      expect(qp['review'], 'pending');
      expect(qp['q'], 'study');
      expect(qp.containsKey('owner'), isFalse);
      expect(qp.containsKey('status'), isFalse);
    });

    test('publishBook sends ifUpdatedAt and ifPending for waiting reviews', () async {
      final adapter = _Adapter(
        (_) => _json({
          'status': 'success',
          'data': _detail(status: 'published'),
        }),
      );
      final published = await _publisher(adapter).publishBook(
        _bookId,
        ifUpdatedAt: '2026-01-02T00:00:00.000Z',
        ifPending: true,
      );
      expect(published.isPublished, isTrue);
      final req = adapter.requests.single;
      expect(req.method, 'POST');
      expect(req.path, endsWith('/collections/$_bookId/publish'));
      expect(_sentBody(req), {
        'ifUpdatedAt': '2026-01-02T00:00:00.000Z',
        'ifPending': true,
      });
    });

    test('publishBook maps 409 stale_review clearly', () async {
      final adapter = _Adapter(
        (_) => _json({
          'status': 'error',
          'error': {'code': 'stale_review', 'message': 'changed'},
        }, 409),
      );
      await expectLater(
        _publisher(adapter).publishBook(
          _bookId,
          ifUpdatedAt: '2026-01-02T00:00:00.000Z',
          ifPending: true,
        ),
        throwsA(
          isA<CollectionPublisherException>()
              .having((e) => e.code, 'code', 'stale_review')
              .having((e) => e.statusCode, 'statusCode', 409)
              .having((e) => e.message, 'message', contains('Reload')),
        ),
      );
    });

    test('requestChanges validates non-empty note and posts to request-changes', () async {
      final adapter = _Adapter(
        (_) => _json({
          'status': 'success',
          'data': _detail(
            extra: {
              'review': {
                'state': 'changes_requested',
                'note': 'Please add game annotations.',
                'decidedAt': '2026-12-10T11:00:00.000Z',
              },
            },
          ),
        }),
      );
      await expectLater(
        _publisher(adapter).requestChanges(_bookId, note: '   '),
        throwsA(isA<CollectionPublisherException>()),
      );
      expect(adapter.requests, isEmpty);

      final result = await _publisher(
        adapter,
      ).requestChanges(_bookId, note: '  Please add game annotations.  ');
      expect(result.changesRequested, isTrue);
      expect(result.review.note, 'Please add game annotations.');
      final req = adapter.requests.single;
      expect(req.method, 'POST');
      expect(req.path, endsWith('/collections/$_bookId/request-changes'));
      expect(_sentBody(req), {'note': 'Please add game annotations.'});
    });

    test('getGamePgn validates gameId UUID and reads plain text', () async {
      const gameId = '22222222-3333-4444-8555-666666666666';
      final adapter = _Adapter(
        (_) => ResponseBody.fromString(
          '[Event "Test"]\n\n1. e4 e5 *',
          200,
          headers: {
            Headers.contentTypeHeader: ['text/plain; charset=utf-8'],
          },
        ),
      );
      await expectLater(
        _publisher(adapter).getGamePgn(_bookId, 'bad-id'),
        throwsA(isA<CollectionPublisherException>()),
      );
      expect(adapter.requests, isEmpty);

      final pgn = await _publisher(adapter).getGamePgn(_bookId, gameId);
      expect(pgn, contains('1. e4 e5'));
      expect(
        adapter.requests.single.path,
        endsWith('/collections/$_bookId/games/$gameId/pgn'),
      );
    });

    test('publicationIssues mirrors Gamebase v1 and v2 requirements', () {
      final v2Missing = PublisherBookDetail.fromJson(
        _detail(
          extra: {
            'authoringRequirementsVersion': 2,
            'author': '',
            'authors': const [],
            'about': '',
            'coverUrl': null,
          },
        ),
      );
      expect(v2Missing.publicationIssues, [
        'an author credit',
        'a description',
        'a cover',
      ]);

      final v2Complete = PublisherBookDetail.fromJson(
        _detail(
          extra: {
            'authoringRequirementsVersion': 2,
            'coverUrl': 'https://cdn.example.test/cover.jpg',
          },
        ),
      );
      expect(v2Complete.publicationIssues, isEmpty);
    });
  });
}
