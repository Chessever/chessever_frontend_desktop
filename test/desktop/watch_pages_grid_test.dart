import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forui/forui.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:chessever/desktop/shell/compact_web_layout.dart';
import 'package:chessever/desktop/site_pages/site_page_model.dart';
import 'package:chessever/desktop/site_pages/site_page_registry.dart';
import 'package:chessever/desktop/site_pages/site_page_view.dart';
import 'package:chessever/desktop/site_pages/widgets/site_page_frame.dart';
import 'package:chessever/desktop/widgets/desktop_search_field.dart';
import 'package:chessever/desktop/widgets/desktop_segmented_tabs.dart';
import 'package:chessever/desktop/widgets/page_scaffold.dart';
import 'package:chessever/theme/app_theme.dart';

import 'support/phone_screenshots.dart';
import 'support/watch_library_fixture.dart';

const _events = [
  'Tata Steel Chess 2027',
  'FIDE Grand Swiss 2026',
  'London Chess Classic 2026',
  'Hastings Masters 2026/27',
  'Rilton Cup 2026/27',
  'Sunway Sitges Open 2026',
];

String _watchLibrary() => watchLibraryJson([
  for (final (i, title) in _events.indexed)
    watchEventJson(
      id: 'tour:event-$i',
      name: title,
      videos: [
        for (final (language, code) in [('English', 'en'), ('Spanish', 'es')])
          if (i.isEven || code == 'en')
            watchVideoJson(
              path: '/watch/tour/event-$i/$code',
              title: '$title · $language commentary',
              language: code,
              languageLabel: language,
              sessionKey: 'time:$i',
              sessionLabel: '',
              sessionTime: '2026-12-0${i + 1}T14:00:00Z',
            ),
      ],
    ),
]);

String _creators() {
  final rows = [
    for (final (i, name)
        in [
          'Levy Rozman',
          'Hikaru Nakamura',
          'Anna Cramling',
          'Daniel Naroditsky',
          'Alexandra Botez',
          'Eric Rosen',
        ].indexed)
      '<div class="sr-entry"><div class="sr-row">'
          '<a class="sr-player" title="$name" href="/player/creator-$i/${100 + i}">$name</a>'
          '<span data-metric="average" data-sort-value="${(9 - i) * 1000}">${9 - i}K</span>'
          '<span data-metric="total" data-sort-value="${(18 - i) * 1000}">${18 - i}K</span>'
          '<span data-metric="youtube" data-sort-value="${(12 - i) * 1000}">${12 - i}K</span>'
          '<span data-metric="twitch" data-sort-value="${(6 - i) * 1000}">${6 - i}K</span>'
          '<span data-metric="rating">${2100 + i * 50}</span>'
          '</div><div class="sr-details"></div></div>',
  ];
  return '<section class="sr-directory">${rows.join()}</section>';
}

final _client = MockClient((request) async {
  final path = request.url.path;
  if (path == '/_rankings/api/watch/streams') {
    return http.Response(
      _watchLibrary(),
      200,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );
  }
  if (path.startsWith('/_rankings/watch/creators')) {
    return http.Response(
      _creators(),
      200,
      headers: {'content-type': 'text/html; charset=utf-8'},
    );
  }
  return http.Response('', 404);
});

Future<void> _mount(
  WidgetTester tester,
  Size size,
  SitePage page, {
  Uri? location,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);
  final app = ProviderScope(
    child: MaterialApp(
      theme: ThemeData.dark().copyWith(
        textTheme: ThemeData.dark().textTheme.apply(
          fontFamily: 'packages/forui/Inter',
        ),
      ),
      home: Scaffold(
        backgroundColor: kBackgroundColor,
        body: CompactWebLayout(
          enabled: size.width < 600,
          child: RepaintBoundary(
            key: phoneShotKey,
            child: SitePageView(
              key: ValueKey((page, location)),
              document: sitePageDocument(page),
              location: location,
              onOpenLink: (_, _) async {},
            ),
          ),
        ),
      ),
    ),
  );
  if (page == SitePage.chesscomEvents) {
    // The archive reads its bundled asset on a real event loop.
    await tester.runAsync(() async {
      await tester.pumpWidget(app);
      await rootBundle.loadString('assets/site_pages/chesscom_events.json');
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });
  } else {
    await tester.pumpWidget(app);
  }
  await tester.pumpAndSettle();
}

/// Watch, its Creators directory and the Chess.com archive sit on the app's
/// page grid: the app background, one title on the grid edge, the app's
/// segmented tabs and search, and no overflow from phone to full window.
/// `WAVE2_SHOTS_DIR=<dir>` writes each page at 1280, 768 and 375 px
/// (`WAVE2_BEFORE=1` skips the layout checks, for shots of the old pages).
void main() {
  final shots = Platform.environment['WAVE2_SHOTS_DIR'];
  final before = Platform.environment['WAVE2_BEFORE'] == '1';

  setUpAll(loadPhoneFonts);

  final pages = <(String, SitePage, Uri?, String)>[
    ('streams', SitePage.watch, Uri.parse('/watch'), 'Watch'),
    ('about', SitePage.watchAbout, Uri.parse('/watch/about'), 'Watch'),
    (
      'creators',
      SitePage.creators,
      Uri.parse('/watch/creators'),
      'Chess Creators',
    ),
    (
      'chesscom',
      SitePage.chesscomEvents,
      Uri.parse('/events/chesscom'),
      'Chess.com Events, Results & Prizes',
    ),
    (
      'chesscom-series',
      SitePage.chesscomEvents,
      Uri.parse('/events/chesscom/titled-tuesday/results'),
      'Chess.com Events, Results & Prizes',
    ),
  ];

  for (final (name, page, location, title) in pages) {
    for (final size in const [
      Size(1920, 1000),
      Size(1280, 820),
      Size(1040, 820),
      Size(768, 900),
      Size(375, 760),
    ]) {
      testWidgets('$name sits on the page grid at ${size.width.toInt()}px', (
        tester,
      ) async {
        await http.runWithClient(() async {
          await _mount(tester, size, page, location: location);
          if (shots != null && size.width != 1040) {
            await capturePhoneShot(
              tester,
              shots,
              '$name-${size.width.toInt()}',
            );
          }
          expect(tester.takeException(), isNull);
          if (before) return;

          // The app's background, never the old near-black Watch page.
          expect(
            find.byWidgetPredicate(
              (w) =>
                  w is ColoredBox &&
                  (w.color == kPopUpColor || w.color == kBlackColor),
            ),
            findsNothing,
          );
          final view = tester.getRect(find.byType(SitePageView));
          final edge = PageGrid.inset(view.width) + view.left;
          final phone = size.width < 600;
          if (!phone) {
            // One title, on the grid edge.
            final heading = tester.getRect(find.text(title).first);
            expect(heading.left, closeTo(edge, 0.5), reason: name);
          }
          // The page's own controls start on the same edge.
          final tabs = find.byWidgetPredicate((w) => w is DesktopSegmentedTabs);
          expect(tabs, findsWidgets);
          if (!phone) {
            expect(
              tester.getRect(find.byType(PageTitleRow).first).left,
              closeTo(edge, 0.5),
            );
          }
          if (phone) {
            // A phone keeps the tabs on a row of their own at touch height,
            // one segmented control on every Watch tab (never chips), and
            // the Streams filter sits on screen.
            final segmented = tester.widget<DesktopSegmentedTabs>(tabs.first);
            expect(segmented.height, kSitePagePhoneTabHeight, reason: name);
            expect(
              tester.getRect(tabs.first).height,
              greaterThanOrEqualTo(44),
              reason: name,
            );
            if (!name.startsWith('chesscom')) {
              expect(segmented.wrap, isFalse, reason: name);
              expect(segmented.expand, isTrue, reason: name);
            }
            // Streams has one filter; pages with several scroll them.
            final select = find.byWidgetPredicate((w) => w is FSelect);
            for (final element
                in name == 'streams' ? select.evaluate() : const <Element>[]) {
              final rect = tester.getRect(find.byWidget(element.widget));
              expect(rect.right, lessThanOrEqualTo(view.right), reason: name);
            }
          }
          if (name == 'creators' || name.startsWith('chesscom')) {
            expect(find.byType(DesktopSearchField), findsOneWidget);
            final search = tester.getRect(find.byType(DesktopSearchField));
            expect(search.left, greaterThanOrEqualTo(edge - 0.5));
            expect(search.right, lessThanOrEqualTo(view.right - edge + 0.5));
          }
        }, () => _client);
      });
    }
  }
}
