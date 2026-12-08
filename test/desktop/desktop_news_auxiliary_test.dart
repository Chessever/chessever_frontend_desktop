import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/news/news_content.dart';
import 'package:chessever/desktop/news/news_links.dart';
import 'package:chessever/desktop/news/news_models.dart';
import 'package:chessever/desktop/news/news_providers.dart';
import 'package:chessever/desktop/news/news_repository.dart';
import 'package:chessever/desktop/panes/desktop_news_pane.dart';

/// An `auxnews_daily_feed` row as the live view returns it.
Map<String, dynamic> auxRow(
  int id, {
  required String publishedAt,
  String title =
      '2026 UK Open Blitz Women’s Final: Bodhana Sivanandan Wins With 13 Points',
  String content =
      'The Women’s final in Leamington Spa was decided by one point.',
  int groupCount = 1,
}) => {
  'id': id,
  'title': title,
  'summary': 'The Women’s final was decided by one point after 15 rounds.',
  'content': content,
  'source_url':
      'https://s2.chess-results.com/tnr1488862.aspx?lan=1&art=1&SNode=S0',
  'image_url': null,
  'status': 'published',
  'published_at': publishedAt,
  'created_at': publishedAt,
  'updated_at': publishedAt,
  'feed_published_at': publishedAt,
  'group_article_count': groupCount,
  'group_broadcast_id': null,
};

Map<String, dynamic> _mainRow(int id, String title, String body, String day) =>
    {
      ...auxRow(id, publishedAt: day, title: title, content: body),
      'summary': '',
    };

void main() {
  group('Auxiliary News rows', () {
    test('a row is credited to Auxiliary News at its /auxnews address', () {
      final news =
          normalizeNewsRow(
            auxRow(
              623,
              publishedAt: '2026-11-21 18:27:11.408+00',
              groupCount: 9,
            ),
            auxiliary: true,
          )!;
      expect(news.key, 'auxnews:623');
      expect(news.publisher, NewsPublisher.auxiliary);
      expect(news.publisher.isPartner, isFalse);
      expect(news.groupArticleCount, 9);
      expect(
        news.webUrl,
        'https://chessever.com/auxnews/623/'
        '2026-uk-open-blitz-women-s-final-bodhana-sivanandan-wins-with-13-points',
      );
      // Copy link gives the website's address.
      expect(newsShareUrl(news), news.webUrl);
      expect(newsReaderDocument(news).shareUrl, news.webUrl);
      // The same id in ChessEver News is another article.
      expect(
        normalizeNewsRow(auxRow(623, publishedAt: '2026-11-21T00:00:00Z'))!.key,
        '623',
      );
    });

    test('a cached Auxiliary article reads back as one', () {
      final news =
          normalizeNewsRow(
            auxRow(7, publishedAt: '2026-11-21T10:00:00Z'),
            auxiliary: true,
          )!;
      expect(news.toJson()['publisher'], 'auxnews');
      expect(FeedNews.fromJson(news.toJson()), news);
    });

    test(
      'the catalogue pages one cursor and skips unpublishable rows',
      () async {
        final rows = [
          for (var i = 6; i >= 1; i--)
            i == 4
                ? {
                  ...auxRow(i, publishedAt: '2026-11-2${i}T10:00:00Z'),
                  'content': '',
                }
                : auxRow(i, publishedAt: '2026-11-2${i}T10:00:00Z'),
        ];
        final reads = <int>[];
        final repository = AuxNewsCatalogRepository(
          pageSize: 2,
          fetch: (offset, limit) async {
            reads.add(offset);
            return rows.skip(offset).take(limit).toList();
          },
        );
        final first = await repository.loadNext();
        expect(first.items.map((n) => n.key), ['auxnews:6', 'auxnews:5']);
        expect(first.hasMore, isTrue);
        // Row 4 is dropped; the page still fills from the next read.
        final second = await repository.loadNext();
        expect(second.items.map((n) => n.key), ['auxnews:3', 'auxnews:2']);
        final third = await repository.loadNext();
        expect(third.items.map((n) => n.key), ['auxnews:1']);
        expect(third.hasMore, isFalse);
        expect(reads, [0, 2, 4, 6]);
      },
    );

    test('a failed read commits no cursor', () async {
      var fail = true;
      final repository = AuxNewsCatalogRepository(
        pageSize: 2,
        fetch: (offset, limit) async {
          if (fail) throw StateError('offline');
          return [
            auxRow(9 - offset, publishedAt: '2026-11-21T10:00:00Z'),
          ].take(limit).toList();
        },
      );
      await expectLater(repository.loadNext(), throwsStateError);
      fail = false;
      final page = await repository.loadNext();
      expect(page.items.single.key, 'auxnews:9');
    });

    test('related articles read the auxnews group', () async {
      final repository = NewsGroupRepository(
        publisher: NewsPublisher.auxiliary,
        fetchAnchor: (_) async => {'group_day': '2026-11-21', 'group_key': 'k'},
        fetchRows:
            (_, _, _, _) async => [
              {
                'id': 622,
                'title': 'Open Final',
                'feed_published_at': '2026-11-21T17:00:00Z',
                'group_broadcast_id': null,
              },
            ],
      );
      final page = await repository.load(623);
      expect(page.items.single.key, 'auxnews:622');
    });
  });

  group('Auxiliary News addresses', () {
    test('website links parse to Auxiliary keys, /news is unchanged', () {
      NewsLink? parse(String url) => NewsLink.parse(Uri.parse(url));
      expect(
        parse('https://chessever.com/auxnews/623/some-slug')?.key,
        'auxnews:623',
      );
      expect(parse('https://chessever.com/auxnews/623')?.key, 'auxnews:623');
      expect(parse('https://chessever.com/app/auxnews/5/x')?.key, 'auxnews:5');
      final section = parse('https://chessever.com/auxnews')!;
      expect(section.id, isNull);
      expect(section.publisher, NewsPublisher.auxiliary);
      expect(section.path, '/auxnews');
      expect(parse('https://chessever.com/auxnews/0/x'), isNull);
      expect(parse('https://chessever.com/auxnews/1/x/y'), isNull);
      expect(parse('https://chessever.com/auxnews/page/2'), isNull);
      expect(parse('https://evil.example/auxnews/1/x'), isNull);
      // ChessEver News and partners still parse as before.
      expect(parse('https://chessever.com/news/828/slug')?.key, '828');
      expect(
        parse('https://chessever.com/news')?.publisher,
        NewsPublisher.chessever,
      );
      expect(
        parse('https://chessever.com/news/partners/rookreview/7/x')?.key,
        'rookreview:7',
      );
      expect(parse('https://chessever.com/news/partners/auxnews/7/x'), isNull);
    });

    test('a key names its article and its feed', () {
      final link = newsLinkOfKey('auxnews:623')!;
      expect(link.publisher, NewsPublisher.auxiliary);
      expect(link.path, '/auxnews/623');
      expect(DesktopNewsFeed.ofKey('auxnews:623'), DesktopNewsFeed.auxiliary);
      expect(DesktopNewsFeed.ofKey('828'), DesktopNewsFeed.main);
      expect(DesktopNewsFeed.ofKey('rookreview:7'), DesktopNewsFeed.main);
    });
  });

  group('the News / Auxiliary switch', () {
    final mainRows = [
      _mainRow(
        3,
        'Carlsen wins the Rapid',
        'Main body three.',
        '2026-12-06T10:00:00Z',
      ),
      _mainRow(2, 'Oro reaches 5/5', 'Main body two.', '2026-12-05T10:00:00Z'),
    ];
    final auxRows = [
      auxRow(
        11,
        publishedAt: '2026-12-06T09:00:00Z',
        title: 'Rudar GM Round Robin: Aleksandrov Wins',
        content: 'Aux body eleven.',
      ),
      auxRow(
        10,
        publishedAt: '2026-12-05T09:00:00Z',
        title: 'Asian Amateur Blitz: Bekbol Wins Open',
        content: 'Aux body ten.',
      ),
    ];

    Widget app({List<int>? auxReads}) => ProviderScope(
      overrides: [
        desktopNewsCatalogFactoryProvider.overrideWithValue(
          () => NewsCatalogRepository(
            fetchOwn:
                (offset, limit) async =>
                    mainRows.skip(offset).take(limit).toList(),
            fetchPartners: (_, _) async => const [],
          ),
        ),
        desktopAuxNewsCatalogFactoryProvider.overrideWithValue(
          () => AuxNewsCatalogRepository(
            fetch: (offset, limit) async {
              auxReads?.add(offset);
              return auxRows.skip(offset).take(limit).toList();
            },
          ),
        ),
        desktopNewsGroupRepositoryProvider.overrideWithValue(
          NewsGroupRepository(
            fetchAnchor: (_) async => null,
            fetchRows: (_, _, _, _) async => const [],
          ),
        ),
        desktopAuxNewsGroupRepositoryProvider.overrideWithValue(
          NewsGroupRepository(
            publisher: NewsPublisher.auxiliary,
            fetchAnchor: (_) async => null,
            fetchRows: (_, _, _, _) async => const [],
          ),
        ),
      ],
      child: const MaterialApp(home: DesktopNewsPane(tabId: 'news')),
    );

    Future<ProviderContainer> pump(
      WidgetTester tester, {
      List<int>? auxReads,
    }) async {
      tester.view.physicalSize = const Size(1400, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(app(auxReads: auxReads));
      await tester.pump();
      await tester.pump();
      return ProviderScope.containerOf(
        tester.element(find.byType(DesktopNewsPane)),
      );
    }

    Future<void> settle(WidgetTester tester) async {
      for (var i = 0; i < 4; i++) {
        await tester.pump();
      }
      // Lets forui's press feedback timers finish.
      await tester.pump(const Duration(milliseconds: 300));
    }

    testWidgets('switching shows the Auxiliary list, read lazily, and back', (
      tester,
    ) async {
      final auxReads = <int>[];
      final container = await pump(tester, auxReads: auxReads);
      expect(find.byKey(const ValueKey('news_feed_switch')), findsOneWidget);
      expect(find.byKey(const ValueKey('news_row_3')), findsOneWidget);
      expect(find.textContaining('Main body three.'), findsOneWidget);
      // Auxiliary News is not read until it is opened.
      expect(auxReads, isEmpty);

      await tester.tap(find.text('Auxiliary'));
      await settle(tester);
      expect(
        container.read(desktopNewsFeedProvider),
        DesktopNewsFeed.auxiliary,
      );
      expect(auxReads, [0]);
      expect(find.byKey(const ValueKey('news_row_auxnews:11')), findsOneWidget);
      expect(find.byKey(const ValueKey('news_row_3')), findsNothing);
      // The newest Auxiliary story is open, credited as on the website.
      expect(find.textContaining('Aux body eleven.'), findsOneWidget);
      expect(find.textContaining('ChessEver Auxiliary News'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('news_row_auxnews:10')));
      await settle(tester);
      expect(
        container.read(desktopNewsSelectedArticleIdProvider),
        'auxnews:10',
      );
      expect(find.textContaining('Aux body ten.'), findsOneWidget);

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await settle(tester);
      expect(
        container.read(desktopNewsSelectedArticleIdProvider),
        'auxnews:11',
      );

      await tester.tap(find.text('News').first);
      await settle(tester);
      expect(container.read(desktopNewsFeedProvider), DesktopNewsFeed.main);
      expect(container.read(desktopNewsSelectedArticleIdProvider), isNull);
      expect(find.byKey(const ValueKey('news_row_3')), findsOneWidget);
      expect(find.textContaining('Main body three.'), findsOneWidget);
      // The Auxiliary list kept its pages.
      expect(auxReads, [0]);
    });

    testWidgets('an Auxiliary key opened from a link turns the switch', (
      tester,
    ) async {
      final container = await pump(tester);
      container.read(desktopNewsSelectedArticleIdProvider.notifier).state =
          'auxnews:10';
      await settle(tester);
      expect(
        container.read(desktopNewsFeedProvider),
        DesktopNewsFeed.auxiliary,
      );
      expect(find.textContaining('Aux body ten.'), findsOneWidget);
      expect(find.byKey(const ValueKey('news_row_auxnews:10')), findsOneWidget);

      container.read(desktopNewsSelectedArticleIdProvider.notifier).state = '2';
      await settle(tester);
      expect(container.read(desktopNewsFeedProvider), DesktopNewsFeed.main);
      expect(find.textContaining('Main body two.'), findsOneWidget);
    });

    testWidgets('Copy link copies the /auxnews address', (tester) async {
      final copied = <String>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            copied.add((call.arguments as Map)['text'] as String);
          }
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );
      final container = await pump(tester);
      container.read(desktopNewsFeedProvider.notifier).state =
          DesktopNewsFeed.auxiliary;
      await settle(tester);
      await tester.tap(find.text('Copy link'));
      await settle(tester);
      expect(copied, [
        'https://chessever.com/auxnews/11/rudar-gm-round-robin-aleksandrov-wins',
      ]);
      await tester.pump(const Duration(seconds: 5));
    });
  });
}
