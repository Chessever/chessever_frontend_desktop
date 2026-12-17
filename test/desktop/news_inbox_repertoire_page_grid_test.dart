import 'dart:io';

import 'package:chessever/desktop/news/news_content.dart';
import 'package:chessever/desktop/news/news_cover.dart';
import 'package:chessever/desktop/news/news_providers.dart';
import 'package:chessever/desktop/news/news_repository.dart';
import 'package:chessever/desktop/panes/desktop_news_pane.dart';
import 'package:chessever/desktop/panes/inbox_pane.dart';
import 'package:chessever/desktop/panes/repertoire_pane.dart';
import 'package:chessever/desktop/repertoire/my_repertoire_provider.dart';
import 'package:chessever/desktop/repertoire/repertoire_feed.dart';
import 'package:chessever/desktop/repertoire/repertoire_match.dart';
import 'package:chessever/desktop/repertoire/repertoire_positions_provider.dart';
import 'package:chessever/desktop/services/editorial/inbox_provider.dart';
import 'package:chessever/desktop/shell/compact_web_layout.dart';
import 'package:chessever/desktop/widgets/page_scaffold.dart';
import 'package:chessever/desktop/widgets/repertoire/repertoire_feed_view.dart';
import 'package:chessever/providers/auth_state_provider.dart';
import 'package:chessever/repository/authentication/model/app_user.dart';
import 'package:chessever/repository/local_storage/local_storage_repository.dart';
import 'package:chessever/revenue_cat_service/subscribe_state.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:chessever/utils/responsive_helper.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forui/forui.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:intl/intl.dart';

import '../inbox_fakes.dart';
import 'support/collections_fakes.dart';
import 'support/phone_screenshots.dart';

/// News, Inbox and Repertoire sit on the app's page grid: the app
/// background, one title on the PageTitleRow grid, and the content starting
/// on the title's edge. `WAVE2_SHOTS_DIR=<dir>` writes each page at 1280,
/// 1024, 768 and 375 px; `WAVE2_BEFORE=1` only captures (for the untouched
/// tree).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final shots = Platform.environment['WAVE2_SHOTS_DIR'];
  final before = Platform.environment['WAVE2_BEFORE'] == '1';

  setUpAll(loadPhoneFonts);
  setUp(() => SharedPreferences.setMockInitialValues({}));

  const sizes = [
    Size(1280, 820),
    Size(1024, 800),
    Size(768, 900),
    Size(375, 760),
  ];

  Future<void> shot(WidgetTester tester, String page, Size size) async {
    if (shots == null) return;
    await capturePhoneShot(tester, '$shots/$page', '${size.width.toInt()}');
  }

  /// Every surface painted behind [content] is the app's page background:
  /// no band, panel or black page under the list.
  void expectAppBackground(WidgetTester tester, Finder content) {
    final behind = find.ancestor(
      of: content.first,
      matching: find.byType(ColoredBox),
    );
    expect(behind, findsWidgets);
    for (final element in behind.evaluate()) {
      final color = (element.widget as ColoredBox).color;
      expect(
        color,
        anyOf(kBackgroundColor, const Color(0x00000000)),
        reason: 'the content sits on $color',
      );
    }
  }

  for (final size in sizes) {
    final width = size.width.toInt();
    final phone = size.width < 600;

    testWidgets('News sits on the page grid at ${width}px', (tester) async {
      await _mountNews(tester, size);
      await shot(tester, 'news', size);
      expect(tester.takeException(), isNull);
      if (before) return;
      expectAppBackground(tester, find.byKey(const ValueKey('news_row_8')));
      final edge = phone ? PageGrid.compactGutter : PageGrid.inset(size.width);
      final row = find.byKey(const ValueKey('news_row_8'));
      // A story's picture starts on the title's edge; a row's hover and
      // selection fill reach just past it. Phone cards start on the edge.
      final start =
          phone
              ? tester.getRect(row).left
              : tester
                  .getRect(
                    find
                        .descendant(
                          of: row,
                          matching: find.byType(NewsCoverImage),
                        )
                        .first,
                  )
                  .left;
      expect(start, closeTo(edge, 0.5));
      if (phone) {
        // The phone shell's bar names the page.
        expect(find.text('News'), findsNothing);
      } else {
        final title = tester.getRect(find.text('News'));
        expect(title.left, closeTo(edge, 0.5));
        // Refresh belongs to the feed, including on split panes.
        final refresh = tester.getRect(find.byIcon(Icons.refresh_rounded));
        expect(refresh.left, greaterThan(title.right));
        expect(refresh.right, lessThanOrEqualTo(tester.getRect(row).right));
      }
    });

    testWidgets('Inbox sits on the page grid at ${width}px', (tester) async {
      await _mountInbox(tester, size, failFetch: true);
      await shot(tester, 'inbox', size);
      expect(tester.takeException(), isNull);
      if (before) return;
      final row = find.byKey(const ValueKey('inbox-row-$inboxIdA'));
      expectAppBackground(tester, row);
      final edge = phone ? PageGrid.compactGutter : PageGrid.inset(size.width);
      // A message's text starts on the title's edge; its selection fill
      // reaches just past it.
      final localDate = DateFormat.yMMMd(
        'en_US',
      ).format(inboxFixture(inboxIdA).publishedAt.toLocal());
      final date = tester.getRect(
        find.descendant(of: row, matching: find.text(localDate)),
      );
      expect(date.left, closeTo(edge, 0.5));
      // The sync error reads inline, on the content edge.
      final error = tester.getRect(
        find.textContaining('Could not refresh Inbox'),
      );
      expect(error.left, greaterThanOrEqualTo(edge - 0.5));
      expect(error.left, lessThan(edge + 32));
      if (!phone) {
        final title = tester.getRect(find.text('Inbox'));
        expect(title.left, closeTo(edge, 0.5));
        final refresh = tester.getRect(find.byIcon(Icons.refresh_rounded));
        expect(refresh.left, greaterThan(title.right));
        expect(refresh.right, lessThanOrEqualTo(tester.getRect(row).right));
      } else {
        expect(find.text('Inbox'), findsNothing);
      }
    });

    if (!phone) {
      testWidgets('Repertoire sits on the page grid at ${width}px', (
        tester,
      ) async {
        await _mountRepertoire(tester, size);
        await shot(tester, 'repertoire', size);
        expect(tester.takeException(), isNull);
        if (before) return _unmountRepertoire(tester);
        expectAppBackground(tester, find.byType(RepertoireFeedView));
        final edge = PageGrid.inset(size.width);
        final title = tester.getRect(find.text('Repertoire').first);
        expect(title.left, closeTo(edge, 0.5));
        final add = tester.getRect(find.text('Add').first);
        expect(add.right, greaterThan(size.width - edge - 40));
        expect(add.right, lessThan(size.width - edge));
        await _unmountRepertoire(tester);
      });
    } else {
      testWidgets('Repertoire fits the phone at ${width}px', (tester) async {
        await _mountRepertoire(tester, size, compact: true);
        await shot(tester, 'repertoire', size);
        expect(tester.takeException(), isNull);
        await _unmountRepertoire(tester);
      });
    }
  }

  testWidgets('the News and Inbox title rows fit every pane width', (
    tester,
  ) async {
    for (final width in const [600.0, 700.0, 899.0, 900.0, 1440.0, 1920.0]) {
      await _mountNews(tester, Size(width, 800));
      expect(tester.takeException(), isNull, reason: 'News at ${width}px');
      await _mountInbox(tester, Size(width, 800), failFetch: true);
      expect(tester.takeException(), isNull, reason: 'Inbox at ${width}px');
      await _mountRepertoire(tester, Size(width, 800));
      expect(
        tester.takeException(),
        isNull,
        reason: 'Repertoire at ${width}px',
      );
    }
    await _unmountRepertoire(tester);
  });
}

Widget _frame(Size size, Widget child, {bool? compact}) => MaterialApp(
  debugShowCheckedModeBanner: false,
  // The browser build's font, so the shots read like app.chessever.com.
  theme: AppTheme.darkTheme.copyWith(
    textTheme: AppTheme.darkTheme.textTheme.apply(
      fontFamily: 'packages/forui/Inter',
    ),
  ),
  home: Builder(
    builder: (context) {
      ResponsiveHelper.init(context);
      return FTheme(
        data: FThemes.zinc.dark,
        child: FToaster(
          child: Scaffold(
            backgroundColor: kBackgroundColor,
            body: CompactWebLayout(
              enabled: compact ?? size.width < 600,
              child: RepaintBoundary(key: phoneShotKey, child: child),
            ),
          ),
        ),
      );
    },
  ),
);

void _size(WidgetTester tester, Size size) {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);
}

Map<String, dynamic> _newsRow(int id, String title, String day) => {
  'id': id,
  'title': title,
  'summary': 'The deciding games of the day, and what they mean.',
  'content':
      'Round $id brought the decisive games. The leaders traded blows '
      'in a sharp Sicilian before agreeing to a draw on move 41.\n\n'
      'Behind them the chasing pack closed in, with three players now '
      'half a point back going into the final day.',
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

final _newsRows = [
  for (var i = 8; i >= 1; i--)
    _newsRow(i, switch (i % 4) {
      0 => 'Carlsen wins the World Rapid after a dramatic final round',
      1 => 'Oro reaches 5/5 at the Sunway Sitges Open',
      2 => 'Svane clinches the Masters with a round to spare',
      _ => 'Hastings Masters: the leaders draw, the pack closes in',
    }, '2026-12-${(i + 1).toString().padLeft(2, '0')}T10:00:00Z'),
];

Future<void> _mountNews(WidgetTester tester, Size size) async {
  _size(tester, size);
  await tester.pumpWidget(
    ProviderScope(
      key: UniqueKey(),
      overrides: [
        desktopNewsCatalogFactoryProvider.overrideWithValue(
          () => NewsCatalogRepository(
            fetchOwn:
                (offset, limit) async =>
                    _newsRows.skip(offset).take(limit).toList(),
            fetchPartners: (_, _) async => const [],
          ),
        ),
        desktopNewsArticleLoaderProvider.overrideWithValue((link) async {
          final row =
              _newsRows.where((row) => row['id'] == link.id).firstOrNull;
          return row == null ? null : normalizeNewsRow(row);
        }),
        desktopNewsGroupRepositoryProvider.overrideWithValue(
          NewsGroupRepository(
            fetchAnchor: (_) async => null,
            fetchRows: (_, _, _, _) async => const [],
          ),
        ),
      ],
      child: _frame(size, const DesktopNewsPane(tabId: 'news')),
    ),
  );
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

Future<void> _mountInbox(
  WidgetTester tester,
  Size size, {
  bool failFetch = false,
}) async {
  _size(tester, size);
  final source = FakeInboxSource();
  final cache = FakeInboxCache();
  final controller = InboxController(
    ownerId: inboxOwnerA,
    source: source,
    cache: cache,
  );
  await controller.start();
  // The cached list stays; the next sync fails and says so inline.
  source.failFetch = failFetch;
  final container = ProviderContainer(
    overrides: [inboxProvider.overrideWith((ref) => controller)],
  );
  addTearDown(container.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      key: UniqueKey(),
      container: container,
      child: _frame(size, const InboxPane()),
    ),
  );
  await tester.pumpAndSettle();
}

class _EmptyFeed extends RepertoireFeedNotifier {
  @override
  RepertoireFeedState build(RepertoireFeedKey arg) =>
      const RepertoireFeedState(loaded: true);
}

const _account = 'user-1';

Future<void> _mountRepertoire(
  WidgetTester tester,
  Size size, {
  bool compact = false,
}) async {
  _size(tester, size);
  final prefs = (await SharedPreferencesService.instance.ensureInitialized())!;
  await prefs.clear();
  final najdorf = [
    'e4',
    'c5',
    'Nf3',
    'd6',
    'd4',
    'cxd4',
    'Nxd4',
    'Nf6',
    'Nc3',
    'a6',
  ];
  final carlsbad = ['d4', 'd5', 'c4', 'e6', 'Nc3', 'Nf6', 'cxd5', 'exd5'];
  await prefs.setString(
    repertoireOpeningsStorageKey(_account),
    RepertoireState(
      openings: [
        RepertoireOpening.fromJson({
          'eco': 'B90',
          'label': 'Sicilian Najdorf',
          'moves': najdorf,
          'aggregate': false,
        })!,
      ],
    ).encode(),
  );
  await prefs.setString(
    repertoirePositionsStorageKey(_account),
    encodeRepertoirePositions([
      RepertoirePosition.fromJson({
        'fen': repertoireLineEnd(carlsbad)!.fen,
        'title': 'Carlsbad',
        'moves': carlsbad,
      })!,
    ]),
  );
  final container = ProviderContainer(
    overrides: [
      currentUserProvider.overrideWithValue(
        AppUser(id: _account, createdAt: DateTime.utc(2026)),
      ),
      subscriptionProvider.overrideWith(
        (ref) => FakeSubscription(premiumSubscription),
      ),
      repertoireFeedProvider.overrideWith(_EmptyFeed.new),
    ],
  );
  addTearDown(container.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      key: UniqueKey(),
      container: container,
      child: _frame(size, const RepertoirePane(tabId: 'tab'), compact: compact),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
}

/// The pane's toasts and prompts leave timers; let them run out.
Future<void> _unmountRepertoire(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump(const Duration(seconds: 5));
}
