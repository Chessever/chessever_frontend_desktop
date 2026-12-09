import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/news/news_providers.dart';
import 'package:chessever/desktop/news/news_repository.dart';
import 'package:chessever/desktop/panes/desktop_news_pane.dart';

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

Widget _app() => ProviderScope(
  overrides: [
    desktopNewsCatalogFactoryProvider.overrideWithValue(
      () => NewsCatalogRepository(
        fetchOwn:
            (offset, limit) async => _rows.skip(offset).take(limit).toList(),
        fetchPartners: (_, _) async => const [],
      ),
    ),
    desktopNewsGroupRepositoryProvider.overrideWithValue(
      NewsGroupRepository(
        fetchAnchor: (_) async => null,
        fetchRows: (_, _, _, _) async => const [],
      ),
    ),
  ],
  child: const MaterialApp(home: DesktopNewsPane(tabId: 'news')),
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
    expect(find.text('Open on chessever.com'), findsWidgets);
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
