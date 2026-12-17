import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/auth/web_sign_in_preview_gate.dart';
import 'package:chessever/desktop/news/news_content.dart';
import 'package:chessever/desktop/news/news_providers.dart';
import 'package:chessever/desktop/news/news_repository.dart';
import 'package:chessever/desktop/news/phone_news_card.dart';
import 'package:chessever/desktop/panes/desktop_news_pane.dart';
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
  NewsGroupRepository? groups,
}) => ProviderScope(
  overrides: [
    desktopNewsCatalogFactoryProvider.overrideWithValue(
      () => NewsCatalogRepository(
        fetchOwn:
            (offset, limit) async =>
                (rows ?? _rows).skip(offset).take(limit).toList(),
        fetchPartners: (_, _) async => const [],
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
