import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import 'package:chessever/desktop/news/news_content.dart';
import 'package:chessever/desktop/news/news_cover.dart';
import 'package:chessever/desktop/news/news_links.dart';
import 'package:chessever/desktop/news/news_models.dart';
import 'package:chessever/desktop/news/news_providers.dart';
import 'package:chessever/desktop/news/news_repository.dart';
import 'package:chessever/desktop/news/news_story.dart';

/// A `news_daily_feed` row as the server returns it (shape copied from the
/// live view: same columns, same value types).
Map<String, dynamic> ownRow(
  int id, {
  required String publishedAt,
  String title = 'Faustino Oro Reaches 5/5 at the Argentine Chess Championship',
  String? content,
  String? imageUrl,
  int groupCount = 1,
  String? sourceUrl =
      'https://s1.chess-results.com/tnr1532947.aspx?lan=1&art=4&turdet=YES',
}) => {
  'id': id,
  'title': title,
  'summary':
      'Five straight wins give the grandmaster a half-point lead after '
      'Round 5 in La Plata.',
  'content':
      content ??
      '<!-- news-author: vasif-durarbayli -->\n\n'
          '[Faustino Oro](/broadcast/101-final/F1ykJlgW/player/20000197) beat '
          'Sandro Mareco with White on Saturday.\n\n'
          '<!-- news-section: Standings -->\n\n'
          'Oro leads by half a point.\n\n'
          '<!-- news-youtube: dQw4w9WgXcQ -->',
  'source_url': sourceUrl,
  'image_url': imageUrl,
  'status': 'published',
  'published_at': publishedAt,
  'created_at': publishedAt,
  'updated_at': publishedAt,
  'feed_published_at': publishedAt,
  'group_article_count': groupCount,
  'group_broadcast_id': '101_final_campeonato_argentino',
};

/// A `partner_news` row (RookReview), as the live table returns it.
Map<String, dynamic> partnerRow(
  int id, {
  required String publishedAt,
  String url =
      'https://rookreview.com/news/nodirbek-abdusattorov-wins-second-london',
  String image =
      'https://rookreview.b-cdn.net/Players/Men/Abdusattorov/cover.jpeg',
}) => {
  'id': id,
  'source_id': 'rookreview',
  'url': url,
  'title': 'Nodirbek Abdusattorov Wins Second London Chess Classic',
  'summary': 'The 9th and final day of the London Chess Classic concluded.',
  'content':
      'The 9th and final day of the London Chess Classic concluded. '
      'Nodirbek Abdusattorov won.',
  'image_url': image,
  'status': 'published',
  'published_at': publishedAt,
  'updated_at': publishedAt,
};

void main() {
  group('row normalization (ported from the phone)', () {
    test('a ChessEver row becomes an article with the website address', () {
      final news =
          normalizeNewsRow(
            ownRow(
              828,
              publishedAt: '2026-12-05 18:38:39.316+00',
              groupCount: 3,
            ),
          )!;
      expect(news.key, '828');
      expect(news.publisher, NewsPublisher.chessever);
      expect(news.groupArticleCount, 3);
      expect(
        news.webUrl,
        'https://chessever.com/news/828/'
        'faustino-oro-reaches-5-5-at-the-argentine-chess-championship',
      );
      expect(newsShareUrl(news), news.webUrl);
      expect(
        news.publishedAt.toUtc(),
        DateTime.utc(2026, 12, 5, 18, 38, 39, 316),
      );
    });

    test('rows the web would not publish are dropped', () {
      expect(
        normalizeNewsRow({
          ...ownRow(1, publishedAt: '2026-12-05T00:00:00Z'),
          'title': '  ',
        }),
        isNull,
      );
      expect(
        normalizeNewsRow({
          ...ownRow(1, publishedAt: '2026-12-05T00:00:00Z'),
          'content': '',
        }),
        isNull,
      );
      expect(normalizeNewsRow(ownRow(1, publishedAt: 'not a date')), isNull);
    });

    test('a partner row keeps its original and shares a ChessEver address', () {
      final news =
          normalizePartnerNewsRow(
            partnerRow(170140, publishedAt: '2026-12-04 20:26:00+00'),
          )!;
      expect(news.key, 'rookreview:170140');
      expect(news.publisher, NewsPublisher.rookReview);
      expect(news.webUrl, startsWith('https://rookreview.com/news/'));
      expect(
        newsShareUrl(news),
        'https://chessever.com/news/partners/rookreview/170140/'
        'nodirbek-abdusattorov-wins-second-london-chess-classic',
      );
      expect(news.imageUrl, contains('rookreview.b-cdn.net'));
    });

    test(
      'a partner link off its own site is refused, a foreign cover dropped',
      () {
        expect(
          normalizePartnerNewsRow(
            partnerRow(
              1,
              publishedAt: '2026-12-04T00:00:00Z',
              url: 'https://evil.example/news/x',
            ),
          ),
          isNull,
        );
        final news =
            normalizePartnerNewsRow(
              partnerRow(
                2,
                publishedAt: '2026-12-04T00:00:00Z',
                image: 'https://tracker.example/a.png',
              ),
            )!;
        expect(news.imageUrl, isNull);
      },
    );
  });

  group('reader document', () {
    test('photo links and separate license notices stay together', () {
      for (final credit in [
        'Official event artwork: Vugar Gashimov Memorial 2026, via '
            '[gashimovchess.com](https://gashimovchess.com/). Cover layout by ChessEver.',
        'Official tournament artwork: Federación Argentina de Ajedrez (cropped).',
        '[Official tournament artwork](https://example.org/poster).',
        'Event logo: [Organizer](https://example.org).\n\nCover layout by ChessEver.',
        'Graphic: ChessEver.',
        'Image: Official event promotional artwork.',
        'Cover: Ballroom. Archive photo, cropped. Credit: [Host](https://example.org).',
        '2019 archive photo of a player: [A](https://example.org).\n\n'
            'The adapted image is available under [CC BY](https://example.org/license).',
        '[2023 archive photo: A](https://example.org).\n\n'
            'Photo scaled and padded. [CC BY](https://example.org/license).',
      ]) {
        final row = ownRow(1, publishedAt: '2026-12-05T18:38:39Z');
        row['content'] =
            'Story.\n\n$credit\n\n<!-- related: /events/example -->';
        final document = newsReaderDocument(normalizeNewsRow(row)!);
        expect(document.photoCredit, credit);
        expect(document.blocks.single, const NewsMarkdownBlock('Story.'));
        expect(document.sourceLabel, 'Open Source');
      }
    });

    test('a story reads its moves, standings and games from the article', () {
      List<NewsBlock> read(String content) {
        final row = ownRow(1, publishedAt: '2026-12-26T18:44:36Z');
        return newsReaderDocument(
          normalizeNewsRow({...row, 'content': content})!,
        ).blocks;
      }

      final blocks = read(
        '[Levon Aronian](/player/levon-aronian/13300474) lost to '
        '[30.Ne2](/games/NlCPBXB4-nsh9kc?ply=59), because of '
        '[31.Nxe4 Qxe3+](/games/NlCPBXB4-nsh9kc?ply=60&line=g5e4,b6e3).\n\n'
        '<!-- news-section: Standings -->\n\n'
        '- 4½: [Ansat](/player/ansat/13715658/overview), '
        '[Livaić](/player/livaic/14531534/overview), and two others\n'
        '- 4: [Carlsen](/player/carlsen/1503014/overview)\n\n'
        '- R1: [Lodici beat Aronian](/games/NlCPBXB4-nsh9kc): Equal until 30.Ne2',
      );
      expect(isNewsStory(blocks), isTrue);
      final text = (blocks.first as NewsMarkdownBlock).markdown;
      expect(firstNewsMove(text), const NewsMoveLink('NlCPBXB4-nsh9kc', 59));
      // The line keeps its moves on the way through the sanitizer.
      expect(
        newsMovesMarkdown(
          text,
          const NewsMoveLink('NlCPBXB4-nsh9kc', 60, ['g5e4', 'b6e3']),
        ),
        allOf(contains('[**30.Ne2**]'), contains('[`31.Nxe4 Qxe3+`]')),
      );
      final parts = newsStoryParts((blocks.last as NewsMarkdownBlock).markdown);
      final table = parts.first as NewsStoryTable;
      expect(table.isPlayers, isFalse);
      expect(table.rows.first.players.map((p) => p.fideId), [
        13715658,
        14531534,
      ]);
      expect(table.rows.first.rest, 'and two others');
      expect(
        (parts.last as NewsStoryGames).rows.single.gameId,
        'NlCPBXB4-nsh9kc',
      );
      // A plain game link does not turn an article into a story.
      expect(isNewsStory(read('See [the game](/games/abcd1234).')), isFalse);
    });

    test('leave ordinary text and mid-story credits in place', () {
      for (final text in [
        'Story.\n\nA photo from [the event](https://example.org).',
        'Photo: [A](https://example.org).\n\nThe final score was 4–3.',
        'Story.\n\nCover: no attribution.',
        'Story.\n\nThe official event artwork is at [the site](https://example.org).',
        'Story.\n\nOfficial event artwork: [A](https://example.org).\n\nMore news.',
        'Story.\n\nPhoto: [A](https://example.org).\n\nThe match resumes.',
      ]) {
        final blocks = newsReaderBlocks(text);
        expect(takeNewsPhotoCredit(blocks), isNull);
        expect(blocks.single, NewsMarkdownBlock(text));
      }
    });

    test('markers become blocks, the author a byline, metadata is hidden', () {
      final news =
          normalizeNewsRow(ownRow(828, publishedAt: '2026-12-05T18:38:39Z'))!;
      final document = newsReaderDocument(news);
      expect(document.author?.displayName, 'GM Vasif Durarbayli');
      expect(
        document.blocks.whereType<NewsSectionBlock>().single.text,
        'Standings',
      );
      expect(
        document.blocks.whereType<NewsYoutubeBlock>().single.videoId,
        'dQw4w9WgXcQ',
      );
      expect(
        document.blocks.whereType<NewsMarkdownBlock>().first.markdown,
        isNot(contains('<!--')),
      );
      // Parsed once per article instance.
      expect(identical(newsReaderDocument(news), document), isTrue);
      expect(document.sourceUri?.host, 's1.chess-results.com');
      expect(document.sourceLabel, 'Open Source');
    });

    test(
      'a results snapshot that reconciles is rendered, a broken one dropped',
      () {
        String token(Object value) => base64Url
            .encode(utf8.encode(jsonEncode(value)))
            .replaceAll('=', '');
        final valid = {
          'v': 1,
          'title': 'Round 1',
          'matches': [
            {
              'a': {'n': 'United States', 'f': 'USA'},
              'b': {'n': 'India', 'f': 'IND'},
              's': '2.5-1.5',
              'g': [
                {'n': 1, 'a': 'A1', 'b': 'B1', 'c': 'w', 'r': '1-0'},
                {'n': 2, 'a': 'A2', 'b': 'B2', 'c': 'b', 'r': '0.5-0.5'},
                {'n': 3, 'a': 'A3', 'b': 'B3', 'c': 'w', 'r': '1-0'},
                {'n': 4, 'a': 'A4', 'b': 'B4', 'c': 'b', 'r': '0-1'},
              ],
            },
          ],
        };
        final blocks = newsReaderBlocks(
          'Intro.\n\n<!-- news-results: ${token(valid)} -->',
        );
        expect(
          blocks.whereType<NewsResultsBlock>().single.snapshot.matches,
          hasLength(1),
        );

        final wrongScore =
            jsonDecode(jsonEncode(valid)) as Map<String, dynamic>;
        (wrongScore['matches'] as List).first['s'] = '3-1';
        expect(
          newsReaderBlocks('<!-- news-results: ${token(wrongScore)} -->'),
          isEmpty,
        );
      },
    );
  });

  group('catalogue paging', () {
    test(
      'merges both publishers newest first across pages without skipping',
      () async {
        String day(int d) =>
            '2026-12-${d.toString().padLeft(2, '0')}T12:00:00Z';
        // ChessEver: Dec 20, 18, 16 ... ; partner: Dec 19, 17, 15 ...
        final own = [
          for (var i = 0; i < 6; i++)
            ownRow(100 + i, publishedAt: day(20 - 2 * i)),
        ];
        final partner = [
          for (var i = 0; i < 6; i++)
            partnerRow(200 + i, publishedAt: day(19 - 2 * i)),
        ];
        final repository = NewsCatalogRepository(
          pageSize: 4,
          fetchOwn:
              (offset, limit) async => own.skip(offset).take(limit).toList(),
          fetchPartners:
              (offset, limit) async =>
                  partner.skip(offset).take(limit).toList(),
        );
        final first = await repository.loadNext();
        expect(first.items.map((n) => n.key), [
          '100',
          'rookreview:200',
          '101',
          'rookreview:201',
        ]);
        expect(first.hasMore, isTrue);
        final second = await repository.loadNext();
        expect(second.items.map((n) => n.key), [
          '102',
          'rookreview:202',
          '103',
          'rookreview:203',
        ]);
        final third = await repository.loadNext();
        expect(third.items.map((n) => n.key), [
          '104',
          'rookreview:204',
          '105',
          'rookreview:205',
        ]);
        expect(third.hasMore, isFalse);
      },
    );

    test('a failed read commits no cursor', () async {
      var fail = true;
      final own = [
        for (var i = 0; i < 3; i++)
          ownRow(10 + i, publishedAt: '2026-12-0${5 - i}T00:00:00Z'),
      ];
      final repository = NewsCatalogRepository(
        pageSize: 2,
        fetchOwn: (offset, limit) async {
          if (fail) throw StateError('offline');
          return own.skip(offset).take(limit).toList();
        },
        fetchPartners: (_, _) async => const [],
      );
      await expectLater(repository.loadNext(), throwsStateError);
      fail = false;
      final page = await repository.loadNext();
      expect(page.items.map((n) => n.key), ['10', '11']);
    });

    test('related articles page past twenty', () async {
      final rows = [
        for (var i = 0; i < 21; i++)
          {
            'id': 900 + i,
            'title': i == 0 ? '  ' : 'Story $i',
            'feed_published_at': '2026-12-05T10:00:00Z',
            'group_broadcast_id': 'x',
          },
      ];
      final repository = NewsGroupRepository(
        fetchAnchor: (_) async => {'group_day': '2026-12-05', 'group_key': 'k'},
        fetchRows:
            (_, _, offset, limit) async =>
                rows.skip(offset).take(limit).toList(),
      );
      final page = await repository.load(828);
      expect(page.items, hasLength(20));
      expect(page.items.first.title, 'Chess news');
      expect(page.hasMore, isTrue);

      final none = NewsGroupRepository(
        fetchAnchor: (_) async => null,
        fetchRows: (_, _, _, _) async => fail('no group, no sibling read'),
      );
      expect((await none.load(1)).items, isEmpty);
    });
  });

  group('addresses and helpers', () {
    test('a key names its article', () {
      expect(newsLinkOfKey('828')?.id, 828);
      final partner = newsLinkOfKey('rookreview:170140')!;
      expect(partner.publisher, NewsPublisher.rookReview);
      expect(partner.id, 170140);
      expect(newsLinkOfKey('unknown:5'), isNull);
      expect(newsLinkOfKey('0'), isNull);
    });

    test('website article links parse to the same key', () {
      expect(
        NewsLink.parse(
          Uri.parse('https://chessever.com/news/828/some-slug'),
        )?.key,
        '828',
      );
      expect(
        NewsLink.parse(
          Uri.parse('https://chessever.com/news/partners/rookreview/7/x'),
        )?.key,
        'rookreview:7',
      );
    });

    test('Storage covers are requested at the drawn width', () {
      final uri =
          newsResizedImageUri(
            'https://abc.supabase.co/storage/v1/object/public/news/cover.png',
            pixelWidth: 224,
          )!;
      expect(uri.path, '/storage/v1/render/image/public/news/cover.png');
      expect(uri.queryParameters['width'], '300');
      expect(
        newsResizedImageUri(
          'https://rookreview.b-cdn.net/a.jpg',
          pixelWidth: 200,
        ),
        isNull,
      );
    });

    test('ages read like a list should', () {
      final now = DateTime(2026, 12, 7, 15);
      expect(
        formatNewsAge(now.subtract(const Duration(seconds: 20)), now),
        'Just now',
      );
      expect(
        formatNewsAge(now.subtract(const Duration(minutes: 14)), now),
        '14m ago',
      );
      expect(
        formatNewsAge(now.subtract(const Duration(hours: 3)), now),
        '3h ago',
      );
      expect(formatNewsAge(DateTime(2026, 12, 6, 9), now), 'Yesterday');
      expect(formatNewsAge(DateTime(2026, 12, 3, 9), now), '4 days ago');
      expect(formatNewsAge(DateTime(2026, 11, 2, 9), now), 'Nov 2');
      expect(formatNewsAge(DateTime(2025, 11, 2, 9), now), 'Nov 2, 2025');
    });

    test('federation flags follow the phone rule', () {
      expect(newsFederationHasFlag('USA'), isTrue);
      expect(newsFederationHasFlag('ENG'), isTrue);
      expect(newsFederationHasFlag('FID'), isTrue);
      expect(newsFederationHasFlag('XYZ'), isFalse);
    });
  });
}
