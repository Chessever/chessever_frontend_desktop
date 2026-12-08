import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/news/news_models.dart';
import 'package:chessever/desktop/news/news_providers.dart';
import 'package:chessever/desktop/news/news_repository.dart';
import 'package:chessever/desktop/panes/desktop_news_pane.dart';

Map<String, dynamic> _row(int id, {required String title}) {
  final day = DateTime.utc(2026, 12, 6).subtract(Duration(hours: 100 - id));
  final at = day.toIso8601String();
  return {
    'id': id,
    'title': title,
    'summary': '',
    'content': 'Body of story $id.',
    'source_url': 'https://example.com/$id',
    'image_url': null,
    'status': 'published',
    'published_at': at,
    'created_at': at,
    'updated_at': at,
    'feed_published_at': at,
    'group_article_count': 1,
    'group_broadcast_id': null,
  };
}

void main() {
  final mainRows = [
    for (var id = 60; id >= 1; id--) _row(id, title: 'Main story $id'),
  ];
  final auxRows = [
    for (var id = 90; id >= 61; id--) _row(id, title: 'Aux story $id'),
  ];

  Widget app({required bool shellStorage, List<int>? auxReads}) {
    Widget pane = const DesktopNewsPane(tabId: 'news');
    if (shellStorage) {
      // As in the shell: one bucket above the tabs and a storage key above
      // the pane, shared by everything inside it.
      pane = PageStorage(
        bucket: PageStorageBucket(),
        child: KeyedSubtree(
          key: const PageStorageKey<String>('tab-group'),
          child: pane,
        ),
      );
    }
    return ProviderScope(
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
      child: MaterialApp(home: pane),
    );
  }

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 4; i++) {
      await tester.pump();
    }
    // Lets ballistic scrolls and forui's press feedback finish.
    await tester.pump(const Duration(seconds: 1));
  }

  /// The story list's scroll position, found through one of its rows.
  ScrollPosition listPosition(WidgetTester tester, String rowKey) =>
      tester
          .state<ScrollableState>(
            find
                .ancestor(
                  of: find.byKey(ValueKey('news_row_$rowKey')),
                  matching: find.byType(Scrollable),
                )
                .first,
          )
          .position;

  Future<ProviderContainer> pump(
    WidgetTester tester, {
    required bool shellStorage,
    List<int>? auxReads,
  }) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      app(shellStorage: shellStorage, auxReads: auxReads),
    );
    await settle(tester);
    return ProviderScope.containerOf(
      tester.element(find.byType(DesktopNewsPane)),
    );
  }

  for (final shellStorage in [false, true]) {
    final where = shellStorage ? ' under the shell\'s PageStorage' : '';
    testWidgets('News keeps its position and offers no Auxiliary list$where', (
      tester,
    ) async {
      final auxReads = <int>[];
      final container = await pump(
        tester,
        shellStorage: shellStorage,
        auxReads: auxReads,
      );

      await tester.drag(
        find.byKey(const ValueKey('news_row_60')),
        const Offset(0, -700),
      );
      await settle(tester);
      final mainOffset = listPosition(tester, '50').pixels;
      expect(mainOffset, greaterThan(300));

      // Auxiliary News is not offered: no switch, no rows, no reads.
      expect(find.text('Auxiliary'), findsNothing);
      expect(find.byKey(const ValueKey('news_feed_switch')), findsNothing);
      expect(container.read(desktopNewsFeedProvider), DesktopNewsFeed.main);
      expect(find.byKey(const ValueKey('news_row_auxnews:90')), findsNothing);
      expect(auxReads, isEmpty);
      // The list did not move.
      expect(listPosition(tester, '50').pixels, mainOffset);
    });
  }

  testWidgets('crossing the split breakpoint keeps the live offset', (
    tester,
  ) async {
    await pump(tester, shellStorage: true);
    await tester.drag(
      find.byKey(const ValueKey('news_row_60')),
      const Offset(0, -700),
    );
    await settle(tester);
    expect(listPosition(tester, '50').pixels, greaterThan(300));

    // Back to the top, then the pane narrows past 900px (window resize or
    // the dock opening): the rebuilt list must start where the old one is,
    // not at the offset saved by the last switch.
    final position = listPosition(tester, '50');
    position.jumpTo(0);
    await settle(tester);
    tester.view.physicalSize = const Size(700, 900);
    await settle(tester);
    expect(listPosition(tester, '60').pixels, 0);

    final narrow = listPosition(tester, '60');
    narrow.jumpTo(250);
    await settle(tester);
    tester.view.physicalSize = const Size(1400, 900);
    await settle(tester);
    expect(
      listPosition(tester, '55').pixels,
      moreOrLessEquals(250, epsilon: 0.5),
    );
  });

  testWidgets('a narrow pane comes back from a story where the list was', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(700, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(app(shellStorage: true));
    await settle(tester);

    await tester.drag(
      find.byKey(const ValueKey('news_row_60')),
      const Offset(0, -600),
    );
    await settle(tester);
    final offset = listPosition(tester, '50').pixels;
    expect(offset, greaterThan(300));

    await tester.tap(find.byKey(const ValueKey('news_row_50')));
    await settle(tester);
    expect(find.byKey(const ValueKey('news_row_50')), findsNothing);

    await tester.tap(find.text('All news'));
    await settle(tester);
    expect(listPosition(tester, '50').pixels, offset);
  });
}
