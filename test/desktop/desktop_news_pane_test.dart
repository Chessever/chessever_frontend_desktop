import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/auth/web_sign_in_preview_gate.dart';
import 'package:chessever/desktop/news/news_content.dart';
import 'package:chessever/desktop/news/news_filter.dart';
import 'package:chessever/desktop/news/news_models.dart';
import 'package:chessever/desktop/news/news_reader.dart';
import 'package:chessever/repository/favorites/models/favorite_event.dart';
import 'package:chessever/repository/favorites/models/favorite_player.dart';
import 'package:chessever/desktop/news/news_providers.dart';
import 'package:chessever/desktop/news/news_repository.dart';
import 'package:chessever/desktop/news/phone_news_card.dart';
import 'package:chessever/desktop/panes/desktop_news_pane.dart';
import 'package:chessever/desktop/services/editorial/editorial_links.dart';
import 'package:chessever/desktop/shell/compact_web_layout.dart';

Map<String, dynamic> _row(int id, String title, String body, String day) => {
  'id': id,
  'title': title,
  'summary': '',
  'content': body,
  'source_url': null,
  'image_url': null,
  'status': 'published',
  'published_at': day,
  'created_at': day,
  'updated_at': day,
  'feed_published_at': day,
  'group_article_count': 1,
  'group_broadcast_id': null,
};

final _rows = [
  _row(
    3,
    'Carlsen wins the Rapid',
    'Body of the Rapid story.',
    '2026-12-06T10:00:00Z',
  ),
  _row(2, 'Oro reaches 5/5', 'Body of the Oro story.', '2026-12-05T10:00:00Z'),
  _row(
    1,
    'Svane clinches the Masters',
    'Body of the Svane story.',
    '2026-12-04T10:00:00Z',
  ),
];

Widget _app({
  Widget home = const DesktopNewsPane(tabId: 'news'),
  List<Map<String, dynamic>>? rows,
  List<Map<String, dynamic>> partners = const [],
  NewsGroupRepository? groups,
  NewsFavorites? favorites,
  DesktopEditorialLinkOpener? openLink,
}) => ProviderScope(
  overrides: [
    if (openLink != null)
      desktopEditorialLinkOpenerProvider.overrideWithValue(openLink),
    if (favorites != null)
      newsFavoritesProvider.overrideWithValue(AsyncData(favorites)),
    desktopNewsCatalogFactoryProvider.overrideWithValue(
      () => NewsCatalogRepository(
        fetchOwn:
            (offset, limit) async =>
                (rows ?? _rows).skip(offset).take(limit).toList(),
        fetchPartners:
            (offset, limit) async => partners.skip(offset).take(limit).toList(),
      ),
    ),
    desktopNewsArticleLoaderProvider.overrideWithValue((link) async {
      final row =
          (rows ?? _rows).where((row) => row['id'] == link.id).firstOrNull;
      return row == null ? null : normalizeNewsRow(row);
    }),
    desktopNewsGroupRepositoryProvider.overrideWithValue(
      groups ??
          NewsGroupRepository(
            fetchAnchor: (_) async => null,
            fetchRows: (_, _, _, _) async => const [],
          ),
    ),
  ],
  child: MaterialApp(home: home),
);

Future<void> _pumpAt(WidgetTester tester, Size size) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(_app());
  await tester.pump();
  await tester.pump();
}

void main() {
  const native =
      'Nihal Sarin and Javokhir Sindarov Reach Speed Chess Championship Semifinals';
  const recap =
      'Nihal Eliminates Nakamura, Sindarov Defeats Firouzja — Speed Chess Championship Playoffs Are Set';
  const lead = 'Nihal Sarin and Javokhir Sindarov defeated their opponents.';
  const date = '2026-12-21T22:43:52Z';
  final own = _row(891, native, 'Quarterfinal results.', date);
  final partner = {
    ..._row(243921, recap, lead, '2026-12-21T22:58:00Z'),
    'source_id': 'rookreview',
    'url': 'https://rookreview.com/news/playoffs',
    'summary': lead,
  };
  testWidgets('later duplicate has no feed row, label or reader link', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1300, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final unique = {
      ...partner,
      'id': 243922,
      'title': 'London venue announced',
      'published_at': '2026-12-20T12:00:00Z',
    };
    await tester.pumpWidget(_app(rows: [own], partners: [partner, unique]));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('news_row_891')), findsOneWidget);
    expect(
      find.byKey(const ValueKey('news_row_rookreview:243921')),
      findsNothing,
    );
    expect(find.textContaining('ChessEver + RookReview'), findsNothing);
    expect(find.textContaining(recap), findsNothing);
    expect(find.byKey(const ValueKey('news_reader_891')), findsOneWidget);
    await tester.tap(find.byIcon(Icons.tune_rounded));
    await tester.pumpAndSettle();
    await tester.tap(find.text('RookReview'));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('news_row_rookreview:243921')),
      findsNothing,
    );
    expect(
      find.byKey(const ValueKey('news_row_rookreview:243922')),
      findsOneWidget,
    );
  });
  test(
    'earlier partner survives paging, filters and distinct editorial angles',
    () {
      final original = normalizeNewsRow(own)!;
      FeedNews other({
        String title = recap,
        String summary = lead,
        int hours = 1,
      }) => FeedNews(
        id: 243921,
        title: title,
        summary: summary,
        content: lead,
        publisher: NewsPublisher.rookReview,
        publishedAt: original.publishedAt.subtract(Duration(hours: hours)),
      );
      final winner =
          normalizeNewsRow(
            _row(900, 'Giri Wins the London Chess Classic', 'Results.', date),
          )!;
      final second =
          normalizeNewsRow(_row(901, winner.title, 'Results.', date))!;
      final report = other(
        title: 'Giri Clinches London Chess Classic',
        summary: 'Tournament results.',
      );
      expect(NewsCatalogState(items: [report, winner]).grouped.items, [winner]);
      expect(
        NewsCatalogState(items: [report, winner, second]).grouped.items,
        hasLength(3),
      );
      final earlier = other();
      final first = NewsCatalogState(items: [earlier]);
      expect(first.grouped.items, [earlier]);
      final full = first.copyWith(items: [original, earlier]);
      expect(full.grouped.items, [original]);
      expect(full.byKey(earlier.key), earlier);
      expect(full.grouped.indexByKey[earlier.key], 0);

      for (final distinct in [
        other(title: 'Analysis: $recap'),
        other(summary: 'Interview with $lead'),
        other(title: recap.replaceFirst('Speed', 'Rapid')),
        other(title: recap.replaceFirst('Sindarov', 'Carlsen')),
        other(title: recap.replaceFirst('Playoffs', 'Finals')),
        other(hours: 24),
        other(summary: 'Different winners.'),
      ]) {
        expect(
          NewsCatalogState(items: [original, distinct]).grouped.items,
          hasLength(2),
        );
      }
    },
  );
  test(
    'a trailing RookReview cover credit keeps its link without consuming prose',
    () {
      const content =
          'The standings.\n\nCredit: [Photographer](https://example.com/photo)';
      final blocks = newsReaderBlocks(content);
      expect(takeNewsPhotoCredit(blocks), isNull);
      expect(
        takeNewsPhotoCredit(blocks, partnerCover: true),
        'Credit: [Photographer](https://example.com/photo)',
      );
      expect((blocks.single as NewsMarkdownBlock).markdown, 'The standings.');
    },
  );

  final day = DateTime.utc(2026, 12, 6);
  final player = FavoritePlayer(
    id: 'p',
    userId: 'owner',
    playerName: 'Carlsen, Magnus',
    fideId: '1503014',
    metadata: const {},
    createdAt: day,
    updatedAt: day,
  );
  final event = FavoriteEvent(
    id: 'e',
    userId: 'owner',
    eventName: 'Zürich Open',
    eventId: 'Z8open',
    metadata: const {},
    createdAt: day,
    updatedAt: day,
  );
  final favorites = NewsFavorites('owner', [player], [event]);

  test(
    'Favorites use whole names and direct references scoped to the active account',
    () {
      FeedNews article(String title, {String? group, String body = ''}) =>
          FeedNews(
            id: 1,
            title: title,
            summary: '',
            content: body,
            publishedAt: day,
            groupBroadcastId: group,
          );
      expect(favorites.matches(article('Zurich Open starts')), isTrue);
      expect(favorites.matches(article('Results', group: 'Z8open')), isTrue);
      expect(
        favorites.matches(
          article(
            'Results',
            body: '[Standings](/broadcast/edition/Z8open/standings)',
          ),
        ),
        isTrue,
      );
      expect(
        favorites.matches(
          article('News', body: '[Winner](/player/magnus/1503014)'),
        ),
        isTrue,
      );
      expect(
        favorites.matches(article('News', body: 'Magnus Carlsen wins.')),
        isTrue,
      );
      expect(
        favorites.matches(
          article('Carlsenson plays', body: '[Winner](/player/15030145)'),
        ),
        isFalse,
      );
      expect(
        NewsFavorites(
          'other',
          [player],
          [event],
        ).matches(article('Magnus Carlsen', group: 'Z8open')),
        isFalse,
      );
    },
  );

  testWidgets(
    'heart filter, keyboard navigation, search and reading controls work together',
    (tester) async {
      tester.view.physicalSize = const Size(1400, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        _app(
          favorites: favorites,
          rows: [
            _rows[0],
            _rows[1],
            {..._rows[2], 'group_broadcast_id': 'Z8open'},
          ],
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.favorite_border_rounded), findsOneWidget);
      await tester.tap(find.text('Favorites'));
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.favorite_rounded), findsOneWidget);
      expect(find.text('Manage'), findsOneWidget);
      expect(find.byKey(const ValueKey('news_row_2')), findsNothing);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      expect(find.textContaining('Body of the Svane story.'), findsOneWidget);
      await tester.tap(find.byIcon(Icons.view_sidebar_outlined));
      await tester.pumpAndSettle();
      expect(find.text('Latest'), findsNothing);
      await tester.tap(find.byIcon(Icons.view_sidebar_outlined));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.text_fields_rounded));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.add_rounded));
      await tester.pumpAndSettle();
      expect(find.text('110%'), findsOneWidget);
      await tester.tap(find.text('Latest'));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.search_rounded));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(EditableText), 'oro');
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('news_row_2')), findsOneWidget);
      expect(find.byKey(const ValueKey('news_row_3')), findsNothing);
      expect(find.textContaining('Body of the Oro story.'), findsOneWidget);
      await tester.tap(find.byIcon(Icons.tune_rounded));
      await tester.pumpAndSettle();
      await tester.tap(find.text('RookReview'));
      await tester.pumpAndSettle();
      expect(find.text('No matching stories'), findsOneWidget);
    },
  );

  testWidgets('the last reader action clears the floating chat button', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final controller = ScrollController();
    addTearDown(controller.dispose);
    final story = FeedNews(
      id: 12,
      title: 'Round report',
      summary: '',
      content: List.filled(32, 'The next round begins on Friday.').join('\n\n'),
      publishedAt: day,
      publisher: NewsPublisher.rookReview,
    );
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: DesktopNewsReader(
            news: story,
            controller: controller,
            onOpenArticle: (_) {},
            onNext: () {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    controller.jumpTo(controller.position.maxScrollExtent);
    await tester.pumpAndSettle();
    final next = find.text('Next story');
    expect(next.hitTestable(), findsOneWidget);
    expect(tester.getBottomRight(next).dy, lessThan(720 - 24 - 56));
  });

  testWidgets('partner credit and one original link follow the story', (
    tester,
  ) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    final story = FeedNews(
      id: 4,
      title: 'Event report',
      summary: '',
      content: 'Final standings.\n\nPhoto credit: Example',
      publishedAt: day,
      publisher: NewsPublisher.rookReview,
      webUrl: 'https://rookreview.com/news/report',
    );
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: DesktopNewsReader(
            news: story,
            controller: controller,
            onOpenArticle: (_) {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final credit = find.text('Photo credit');
    final source = find.text('Read on RookReview');
    expect(source, findsOneWidget);
    expect(
      tester.getTopLeft(credit).dy,
      greaterThan(
        tester.getTopLeft(find.textContaining('Final standings.')).dy,
      ),
    );
    expect(
      tester.getTopLeft(source).dy,
      greaterThan(tester.getTopLeft(credit).dy),
    );
    await tester.tap(credit);
    await tester.pump(const Duration(milliseconds: 250));
    await tester.pumpAndSettle();
    expect(find.textContaining('Photo credit: Example'), findsOneWidget);
  });

  testWidgets('house article without a source links to the news channel', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final opened = <Uri>[];
    await tester.pumpWidget(
      _app(
        openLink: (_, uri) async {
          opened.add(uri);
        },
      ),
    );
    await tester.pumpAndSettle();
    final link = find.text('Follow ChessEver News on Telegram');
    await tester.ensureVisible(link);
    await tester.tap(link);
    await tester.pump(const Duration(milliseconds: 250));
    await tester.pumpAndSettle();
    expect(opened, [Uri.parse('https://t.me/chesseverapp')]);
  });

  testWidgets('photo credit toggles independently of the article source', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final row = _row(
      3,
      'Rapid final',
      'Story.\n\nOfficial event artwork: Vugar Gashimov Memorial 2026, via '
          '[gashimovchess.com](https://gashimovchess.com/). Cover layout by ChessEver.',
      '2026-12-06T10:00:00Z',
    )..['source_url'] = 'https://example.org/result';
    await tester.pumpWidget(_app(rows: [row]));
    await tester.pumpAndSettle();
    final toggle = find.text('Photo credit');
    final credit = find.textContaining(
      'Official event artwork',
      findRichText: true,
    );
    expect(credit, findsNothing);
    await tester.tap(toggle);
    await tester.pump(const Duration(milliseconds: 250));
    await tester.pumpAndSettle();
    expect(credit, findsOneWidget);
    expect(find.text('Open Source'), findsOneWidget);
    final telegram = find.text('Follow ChessEver News on Telegram');
    expect(telegram, findsOneWidget);
    expect(
      tester.getTopLeft(telegram).dy,
      greaterThan(tester.getTopLeft(find.text('Open Source')).dy),
    );
    await tester.tap(toggle);
    await tester.pump(const Duration(milliseconds: 250));
    await tester.pumpAndSettle();
    expect(credit, findsNothing);
  });

  testWidgets('an indexed News article opens the reader while signed out', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app(
        home: WebSignInPreviewGate(
          location: Uri.parse('/news/2/oro-reaches-5-5'),
          loadPreview:
              () async => throw StateError('Unexpected sign-in preview'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('Body of the Oro story.'), findsOneWidget);
    expect(find.byKey(const ValueKey('web-sign-in-barrier')), findsNothing);
    expect(find.text('Open on chessever.com'), findsNothing);
  });

  testWidgets('wide: the list renders and selecting a story shows it', (
    tester,
  ) async {
    await _pumpAt(tester, const Size(1400, 900));

    expect(find.byKey(const ValueKey('news_row_3')), findsOneWidget);
    expect(find.byKey(const ValueKey('news_row_2')), findsOneWidget);
    expect(find.byKey(const ValueKey('news_row_1')), findsOneWidget);
    // The newest story is open until another is picked.
    expect(find.textContaining('Body of the Rapid story.'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('news_row_2')));
    await tester.pump();
    await tester.pump();
    expect(find.textContaining('Body of the Oro story.'), findsOneWidget);
    expect(find.textContaining('Body of the Rapid story.'), findsNothing);

    final container = ProviderScope.containerOf(
      tester.element(find.byType(DesktopNewsPane)),
    );
    expect(container.read(desktopNewsSelectedArticleIdProvider), '2');

    // ArrowDown moves the selection to the next story.
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    await tester.pump();
    expect(container.read(desktopNewsSelectedArticleIdProvider), '1');
    expect(find.textContaining('Body of the Svane story.'), findsOneWidget);
    expect(find.text('Open on chessever.com'), findsNothing);
    expect(find.text('Copy link'), findsOneWidget);
    final url = container.listen(desktopNewsBrowserPathProvider, (_, _) {});
    addTearDown(url.close);
    expect(url.read(), '/news/1/svane-clinches-the-masters');
  });

  testWidgets('narrow: Enter opens the reader in place, Escape goes back', (
    tester,
  ) async {
    await _pumpAt(tester, const Size(700, 900));

    expect(find.byKey(const ValueKey('news_row_3')), findsOneWidget);
    expect(find.textContaining('Body of the Rapid story.'), findsNothing);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    await tester.pump();
    expect(find.textContaining('Body of the Rapid story.'), findsOneWidget);
    expect(find.text('All news'), findsOneWidget);
    expect(find.byKey(const ValueKey('news_row_3')), findsNothing);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    await tester.pump();
    expect(find.byKey(const ValueKey('news_row_3')), findsOneWidget);
    expect(find.textContaining('Body of the Rapid story.'), findsNothing);
  });

  testWidgets('phone news shows full-width stories and expands daily groups', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    var groupReads = 0;
    await tester.pumpWidget(
      _app(
        home: const CompactWebLayout(
          enabled: true,
          child: DesktopNewsPane(tabId: 'news'),
        ),
        rows: [
          {
            ..._rows.first,
            'summary': 'The final two rounds decided the title.',
            'group_article_count': 2,
          },
          ..._rows.skip(1),
        ],
        groups: NewsGroupRepository(
          fetchAnchor: (id) async {
            if (id != 3) return null;
            groupReads++;
            return {'group_day': '2026-12-06'};
          },
          fetchRows:
              (_, _, _, _) async => [
                {
                  'id': 2,
                  'title': 'Earlier in this group',
                  'feed_published_at': _rows[1]['published_at'],
                },
              ],
        ),
      ),
    );
    await tester.pumpAndSettle();

    final first = find.byKey(const ValueKey('news_row_3'));
    expect(
      find.descendant(of: first, matching: find.byType(PhoneNewsCard)),
      findsOneWidget,
    );
    final cover = find.descendant(
      of: first,
      matching: find.byType(AspectRatio),
    );
    final size = tester.getSize(cover);
    expect(size.width, closeTo(356, 2));
    expect(size.width / size.height, closeTo(16 / 9, 0.01));
    expect(
      tester.getTopLeft(cover).dy,
      lessThan(tester.getTopLeft(find.text('Carlsen wins the Rapid')).dy),
    );
    expect(
      find.text('The final two rounds decided the title.'),
      findsOneWidget,
    );
    expect(find.text('2 articles · Latest'), findsOneWidget);
    expect(groupReads, 0);

    await tester.tap(find.text('Show all 2 articles'));
    await tester.pumpAndSettle();
    expect(groupReads, 1);
    final related = find.text('Earlier in this group');
    await tester.ensureVisible(related);
    await tester.tap(related);
    await tester.pumpAndSettle();
    expect(find.textContaining('Body of the Oro story.'), findsOneWidget);
    await tester.tap(find.text('All news'));
    await tester.pumpAndSettle();
    expect(find.text('Hide articles'), findsOneWidget);
    expect(groupReads, 1);
  });

  testWidgets('landscape phone news places two cards side by side', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(844, 390);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      _app(
        home: const CompactWebLayout(
          enabled: true,
          child: DesktopNewsPane(tabId: 'news'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final first = tester.getTopLeft(find.byKey(const ValueKey('news_row_3')));
    final second = tester.getTopLeft(find.byKey(const ValueKey('news_row_2')));
    expect(second.dy, first.dy);
    expect(second.dx, greaterThan(first.dx));
  });

  testWidgets('an empty catalogue says so', (tester) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          desktopNewsCatalogFactoryProvider.overrideWithValue(
            () => NewsCatalogRepository(
              fetchOwn: (_, _) async => const [],
              fetchPartners: (_, _) async => const [],
            ),
          ),
        ],
        child: const MaterialApp(home: DesktopNewsPane(tabId: 'news')),
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(find.text('No news yet'), findsOneWidget);
  });
}
