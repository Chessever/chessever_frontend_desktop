import 'dart:convert';
import 'dart:io';

import 'package:chessever/desktop/panes/players_pane.dart';
import 'package:chessever/desktop/rankings/rankings_reader.dart';
import 'package:chessever/desktop/services/desktop_web_location.dart';
import 'package:chessever/desktop/services/desktop_web_navigation.dart';
import 'package:chessever/desktop/shell/compact_web_layout.dart';
import 'package:chessever/desktop/state/desktop_tabs.dart';
import 'package:chessever/desktop/widgets/desktop_segmented_tabs.dart';
import 'package:chessever/desktop/widgets/page_scaffold.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forui/forui.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'support/phone_screenshots.dart';

const _names = [
  'Carlsen, Magnus',
  'Nakamura, Hikaru',
  'Caruana, Fabiano',
  'Gukesh D',
  'Erigaisi Arjun',
  'Abdusattorov, Nodirbek',
  'Firouzja, Alireza',
  'So, Wesley',
  'Giri, Anish',
  'Praggnanandhaa R',
  'Keymer, Vincent',
  'Wei, Yi',
];

http.Client _client() => MockClient((request) async {
  final last = request.url.pathSegments.last;
  final body = switch (last) {
    'overview' => {
      'ratedPlayers': 2540,
      'grandmasters': 18,
      'women': 190,
      'juniors': 271,
      'dataMonth': 'December 2026',
      'topRatedPlayerName': 'Carlsen, Magnus',
      'topRatedPlayerRating': 2830,
      'topTenAverage': 2630,
      'newsCount': 3,
      'events': [],
    },
    'news' => {'totalCount': 0, 'pageSize': 24, 'items': []},
    'memorial' => {
      'launchCount': 1,
      'contributionUrl': 'https://example.com/contribute',
      'players': [
        for (final (i, name)
            in [
              'Fischer, Robert James',
              'Tal, Mikhail',
              'Petrosian, Tigran',
            ].indexed)
          {
            'rank': i + 1,
            'name': name,
            'title': 'GM',
            'lastFederationCode': 'USA',
            'federationName': 'United States of America',
            'peakRating': 2785 - i * 40,
            'born': '19${43 - i}-03-09',
            'died': '2008-01-17',
            'peakDate': '1972-07-01',
          },
      ],
    },
    'federations' => {
      'federations': [
        for (final (i, (code, name))
            in const [
              ('USA', 'United States of America'),
              ('IND', 'India'),
              ('NOR', 'Norway'),
              ('CHN', 'China'),
              ('FRA', 'France'),
              ('GER', 'Germany'),
              ('UZB', 'Uzbekistan'),
              ('NED', 'Netherlands'),
              ('ARM', 'Armenia'),
              ('POL', 'Poland'),
              ('ESP', 'Spain'),
              ('HUN', 'Hungary'),
            ].indexed)
          {
            'code': code,
            'name': name,
            'slug': name.toLowerCase().replaceAll(' ', '-'),
            'rank': i + 1,
            'topTenAverage': 2740 - i * 9,
          },
      ],
    },
    'search' => {
      'results': [
        {
          'fideId': 1,
          'name': 'Testplayer, Ada',
          'country': 'NOR',
          'rating': 2400,
        },
      ],
    },
    _ => {
      'players': [
        for (final (i, name) in _names.indexed)
          {
            'fideid': 1503014 + i,
            'name': name,
            'title': 'GM',
            'rating': 2830 - i * 12,
            'rapid_rating': 2810 - i * 11,
            'blitz_rating': 2860 - i * 14,
            'peak_rating': 2882 - i * 10,
            'peak_rating_period': '2025-10-01',
            'country': 'NOR',
            'birthday': 1990 + i,
          },
      ],
      'nextCursor': null,
    },
  };
  return http.Response(jsonEncode(body), 200);
});

/// A bundle of its own per test: the flags cache their bytes per bundle,
/// and a load left pending by the last test's clock never finishes here.
class _FreshBundle extends CachingAssetBundle {
  @override
  Future<ByteData> load(String key) => rootBundle.load(key);
}

Future<ProviderContainer> _mount(
  WidgetTester tester,
  Size size,
  String path,
) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);
  final container = ProviderContainer(
    overrides: [
      rankingsReaderProvider.overrideWithValue(
        RankingsReader(_client(), rankingsApiBase(inBrowser: false)),
      ),
    ],
  );
  addTearDown(container.dispose);
  await openDesktopWebLocation(Uri.parse(path), container);
  final tabId = container.read(desktopTabsProvider).active!.id;
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: ThemeData.dark().copyWith(
          scaffoldBackgroundColor: kBackgroundColor,
        ),
        // Above the navigator, so a shot holds what floats over the page.
        builder:
            (context, child) =>
                RepaintBoundary(key: phoneShotKey, child: child),
        home: FTheme(
          data: FThemes.zinc.dark,
          child: Material(
            color: kBackgroundColor,
            child: DefaultAssetBundle(
              bundle: _FreshBundle(),
              child: CompactWebLayout(
                enabled: size.width < 600,
                child: RankingsPane(tabId: tabId),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  // Let the search debounce run out.
  await tester.pump(const Duration(seconds: 1));
  await tester.pumpAndSettle();
  return container;
}

const _pages = {
  'hub': ('/rankings', 'Rankings'),
  'players': ('/chess-players', 'Player rankings'),
  'category': (
    '/chess-players/classical-rating-leaders',
    'Classical Rating Leaders',
  ),
  'countries': ('/chess-players/countries', 'Federation rankings'),
  'country': ('/chess-players/country/norway', 'Norway chess rankings'),
  'memorial': ('/memorial', 'ChessEver Memorial'),
};

/// Every rankings page (chessever.com/rankings, /chess-players, the lists,
/// the countries, a country, the Memorial) sits on the app's page grid: the
/// app background, one title in the app's title style, and the title and
/// the content on the same edge, at most 1320 px wide.
/// `RANKINGS_SHOTS_DIR=<dir>` writes each page at 1280, 980, 768 and 375 px
/// (`RANKINGS_BEFORE=1` skips the contract checks, for the old layout).
void main() {
  final shots = Platform.environment['RANKINGS_SHOTS_DIR'];
  final before = Platform.environment['RANKINGS_BEFORE'] == '1';

  setUpAll(loadPhoneFonts);
  setUp(() {
    imageCache.clear();
    imageCache.clearLiveImages();
  });

  for (final size in const [
    Size(1920, 1000),
    Size(1280, 860),
    Size(980, 860),
    Size(768, 900),
    Size(375, 760),
  ]) {
    for (final MapEntry(key: name, value: (path, title)) in _pages.entries) {
      testWidgets('$name sits on the page grid at ${size.width.toInt()}px', (
        tester,
      ) async {
        await _mount(tester, size, path);
        if (shots != null) {
          // Let the rasterised flags finish before the shot.
          for (var i = 0; i < 5; i++) {
            await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 60)),
            );
            await tester.pump();
          }
          await capturePhoneShot(tester, shots, '$name-${size.width.toInt()}');
        }
        expect(tester.takeException(), isNull);
        if (before) return;
        final phone = size.width < 600;
        // One background, the app's.
        expect(
          find.byWidgetPredicate(
            (w) =>
                (w is ColoredBox && w.color == kBlackColor) ||
                (w is ColoredBox && w.color == kPopUpColor),
          ),
          findsNothing,
        );
        if (name == 'hub') {
          // The fixture returns a longer list. Each card stops at fifth place.
          expect(find.text('GM Erigaisi Arjun'), findsNWidgets(3));
          expect(find.textContaining('Abdusattorov'), findsNothing);
          expect(find.textContaining('FIDE player ratings'), findsNothing);
          expect(find.textContaining('Official FIDE ranking'), findsNothing);
        }
        if (phone) return;
        final scaffold = find.byType(PageScaffold);
        expect(scaffold, findsOneWidget);
        expect(tester.widget<PageScaffold>(scaffold).title, title);
        final colors = tester.element(scaffold).chessColors;
        final surface =
            find
                .descendant(of: scaffold, matching: find.byType(ColoredBox))
                .first;
        expect(tester.widget<ColoredBox>(surface).color, colors.background);
        // One title, in the app's title style.
        final heading = find.descendant(
          of: find.byType(PageTitleRow),
          matching: find.text(title),
        );
        expect(heading, findsOneWidget);
        expect(
          tester.widget<Text>(heading).style,
          PageTitleRow.titleStyle.copyWith(color: colors.foreground),
        );
        if (name == 'hub') {
          // A blank subtitle would still add a line and its spacing.
          expect(tester.widget<PageScaffold>(scaffold).subtitle, isNull);
          expect(
            tester.getSize(find.byType(PageTitleRow)).height,
            closeTo(tester.getSize(heading).height, 0.5),
          );
        }
        // The title row (its artwork first, where it has one) and the first
        // content block share the grid's edge.
        final inset = PageGrid.inset(size.width);
        expect(
          tester.getRect(find.byType(PageTitleRow)).left,
          closeTo(inset, 0.5),
        );
        final leading = tester.widget<PageScaffold>(scaffold).leading;
        expect(
          tester.getRect(heading).left,
          closeTo(leading == null ? inset : inset + 40 + PageGrid.space3, 0.5),
        );
        final content = find.byKey(const ValueKey('rankings-page-content'));
        expect(content, findsOneWidget);
        expect(tester.getRect(content).left, closeTo(inset, 0.5));
        expect(
          tester.getRect(content).width,
          lessThanOrEqualTo(PageGrid.maxContentWidth + 0.5),
        );
      });
    }
  }

  testWidgets('hub tabs open full pages even when the previews fit', (
    tester,
  ) async {
    if (before) return;
    final container = await _mount(tester, const Size(1440, 1400), '/rankings');
    final tabs = find.byType(DesktopSegmentedTabs<String>);
    expect(tabs, findsOneWidget);
    expect(find.text('Browse every federation').hitTestable(), findsOneWidget);
    expect(find.text('Spain'), findsNothing);
    await tester.tap(
      find.descendant(of: tabs, matching: find.text('Federation rankings')),
    );
    await tester.pumpAndSettle();
    expect(
      container.read(desktopWebLocationProvider),
      '/chess-players/countries',
    );
    expect(find.text('12 federations'), findsOneWidget);
    expect(find.text('Spain').hitTestable(), findsOneWidget);
    await tester.tap(find.text('Rankings'));
    await tester.pumpAndSettle();
    expect(container.read(desktopWebLocationProvider), '/rankings');
    await tester.tap(
      find.descendant(of: tabs, matching: find.text('Memorial')),
    );
    await tester.pumpAndSettle();
    expect(find.text('ChessEver Memorial'), findsWidgets);
    expect(container.read(desktopWebLocationProvider), '/memorial');
  });

  testWidgets('phone Countries still jumps to the federation preview', (
    tester,
  ) async {
    if (before) return;
    final container = await _mount(tester, const Size(375, 760), '/rankings');
    final countries = find.text('All countries').hitTestable();
    expect(countries, findsNothing);
    await tester.tap(find.text('Countries'));
    await tester.pump(const Duration(milliseconds: 250));
    await tester.pumpAndSettle();
    expect(container.read(desktopWebLocationProvider), '/rankings#federations');
    expect(countries, findsOneWidget);
  });

  testWidgets('a desktop federation anchor still opens the hub preview', (
    tester,
  ) async {
    if (before) return;
    await _mount(tester, const Size(768, 640), '/rankings#federations');
    expect(find.text('All countries').hitTestable(), findsOneWidget);
    expect(find.text('12 federations'), findsNothing);
  });

  for (final (path, size) in const [
    ('/rankings', Size(1280, 860)),
    ('/chess-players', Size(768, 900)),
  ]) {
    testWidgets(
      'title-row search results float inside the page at ${size.width}px',
      (tester) async {
        if (before) return;
        await _mount(tester, size, path);
        final field = find.byType(TextField);
        await tester.enterText(field, 'Ada');
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pumpAndSettle();
        if (shots != null) {
          await capturePhoneShot(tester, shots, 'search-${size.width.toInt()}');
        }
        // The matches sit under the field, inside the pane, over the page.
        final match = find.text('Ada Testplayer');
        final rect = tester.getRect(match);
        expect(rect.top, greaterThan(tester.getRect(field).bottom));
        expect(rect.left, greaterThanOrEqualTo(0));
        expect(rect.right, lessThanOrEqualTo(size.width));
        expect(match.hitTestable(), findsOneWidget);
        // A click elsewhere puts them away; typing brings them back.
        await tester.tapAt(const Offset(4, 300));
        await tester.pumpAndSettle();
        expect(match, findsNothing);
        await tester.enterText(field, 'Ada T');
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pumpAndSettle();
        expect(match.hitTestable(), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('the rankings title rows fit every pane width', (tester) async {
    if (before) return;
    for (final width in const [610.0, 700.0, 860.0, 1000.0, 1600.0]) {
      for (final (path, _) in _pages.values) {
        await _mount(tester, Size(width, 800), path);
        expect(tester.takeException(), isNull, reason: '$path at ${width}px');
        // Unmount before the next container, and let its disposals run.
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
      }
    }
  });
}
