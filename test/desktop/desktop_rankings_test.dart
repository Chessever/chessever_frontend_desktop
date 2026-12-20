import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:chessever/chat/botvinnik_provider.dart';
import 'package:chessever/desktop/shell/compact_web_layout.dart';
import 'package:chessever/desktop/shell/compact_web_chrome.dart';
import 'package:chessever/desktop/events/phone_event_header.dart';
import 'package:chessever/desktop/widgets/tempo_icon.dart';
import 'package:chessever/desktop/shell/phone_web_home.dart';
import 'package:chessever/theme/app_theme.dart' show kBackgroundColor;

import 'package:chessever/desktop/panes/players_pane.dart';
import 'package:chessever/desktop/rankings/rankings_location.dart';
import 'package:chessever/desktop/rankings/rankings_reader.dart';
import 'package:chessever/desktop/services/desktop_web_location.dart';
import 'package:chessever/desktop/services/desktop_web_navigation.dart';
import 'package:chessever/desktop/shell/desktop_main_routes.dart';
import 'package:chessever/desktop/shell/desktop_pane.dart';
import 'package:chessever/desktop/shell/desktop_pane_navigation.dart';
import 'package:chessever/desktop/shell/desktop_shell.dart';
import 'package:chessever/desktop/state/active_player.dart';
import 'package:chessever/desktop/state/desktop_page_title.dart';
import 'package:chessever/desktop/state/desktop_tabs.dart';
import 'package:chessever/desktop/widgets/desktop_search_field.dart';
import 'package:chessever/desktop/widgets/desktop_segmented_tabs.dart';
// DesktopSearchField's TextField needs the matching Flutter MaterialLocalizations
// until the shell migrates to material_ui.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forui/forui.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'support/phone_screenshots.dart';

class _ChatEnabled extends BotvinnikEnabledNotifier {
  @override
  Future<bool> build() async => true;
}

RankingsLocation _country(String path) =>
    parseRankingsLocation(Uri.parse('/chess-players/country/$path'))!;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('Rankings follows Events and Creators in the sidebar', () {
    expect(desktopSidebarRoutes.take(4).map((route) => route.label), [
      'Home',
      'Events',
      'Creators',
      'Rankings',
    ]);
    expect(desktopMainRouteShortcutNumber(DesktopPane.events), 2);
    expect(desktopMainRouteShortcutNumber(DesktopPane.rankings), 4);
  });

  test(
    'direct links, browser restoration, and the hub use canonical paths',
    () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      for (final path in [
        '/rankings#federations',
        '/rankings#players',
        '/chess-players',
        '/chess-players/rapid-girls-prospects?scope=all',
        '/chess-players/countries',
        '/memorial',
        '/chess-players/country/norway/news?page=2',
        '/chess-players/country/norway?list=blitz&scope=all',
      ]) {
        expect(
          rankingsUri(parseRankingsLocation(Uri.parse(path))!).toString(),
          path,
        );
        expect(
          await openDesktopWebLocation(Uri.parse(path), container),
          isTrue,
        );
        expect(container.read(desktopWebLocationProvider), path);
      }
      final country = captureDesktopWebPage(container);
      final newsUri = Uri.parse(
        'https://chessever.com/chess-players/country/norway/news?page=2',
      );
      expect(
        await openDesktopAttachment(
          newsUri,
          container,
          openWebsite: (_) async => throw StateError('External handoff'),
        ),
        isTrue,
      );
      final countryNews = captureDesktopWebPage(container);
      expect(
        rankingsUri(parseRankingsLocation(Uri.parse('/chess-memorial'))!).path,
        '/memorial',
      );
      expect(
        rankingsUri(
          parseRankingsLocation(
            Uri.parse('/chess-players/india-rating-leaders'),
          )!,
        ).toString(),
        '/chess-players/country/india',
      );
      final path = Uri.parse(
        'https://chessever.com/chess-players/classical-rating-leaders',
      );
      expect(await openDesktopAttachment(path, container), isTrue);
      final category = captureDesktopWebPage(container);
      country();
      expect(
        container.read(desktopWebLocationProvider),
        '/chess-players/country/norway?list=blitz&scope=all',
      );
      countryNews();
      expect(
        container.read(desktopWebLocationProvider),
        '/chess-players/country/norway/news?page=2',
      );
      category();
      expect(container.read(desktopWebLocationProvider), path.path);
      openDesktopPaneFromContainer(container, DesktopPane.rankings);
      expect(container.read(desktopWebLocationProvider), '/rankings');
      expect(
        rankingsUri(
          parseRankingsLocation(
            Uri.parse(
              '/chess-players/country/norway?list=classical&scope=active',
            ),
          )!,
        ).toString(),
        '/chess-players/country/norway',
      );
    },
  );

  for (final size in const [Size(320, 568), Size(390, 664), Size(740, 360)]) {
    testWidgets(
      'phone country list keeps the player in view after Back at $size',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = size;
        addTearDown(tester.view.reset);
        final shots = Platform.environment['PHONE_SHOTS_DIR'];
        if (shots != null) await tester.runAsync(loadPhoneFonts);
        final playerLoads = <Uri>[];
        final searchesInCountry = <Uri>[];
        var backs = 0;
        var searches = 0;
        Future<void> capture(String name) async {
          if (shots != null) {
            await capturePhoneShot(
              tester,
              shots,
              '$name-${size.width.toInt()}',
            );
          }
        }

        final client = MockClient((request) async {
          final endpoint = request.url.pathSegments.last;
          if (endpoint == 'NOR' &&
              request.url.queryParameters.containsKey('q')) {
            searchesInCountry.add(request.url);
            return http.Response(
              jsonEncode({
                'players': [
                  {
                    'rank': 127,
                    'fideid': 1503026,
                    'name': 'Moen, Ingrid',
                    'profilePath': '/player/ingrid-moen/1503026',
                    'title': 'WIM',
                    'rapid_rating': 2084,
                    'country': 'NOR',
                  },
                ],
              }),
              200,
            );
          }
          if (endpoint == 'NOR') playerLoads.add(request.url);
          return http.Response(
            jsonEncode(switch (endpoint) {
              'federations' => {
                'federations': [
                  {
                    'code': 'NOR',
                    'name': 'Norway',
                    'slug': 'norway',
                    'rank': 12,
                    'topTenAverage': 2641,
                  },
                ],
              },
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
              _ => {
                'players': [
                  for (final (i, name)
                      in [
                        'Carlsen, Magnus',
                        'Christiansen, Johan-Sebastian',
                        'Tari, Aryan',
                        'Hammer, Jon Ludvig',
                        'Urkedal, Frode',
                        'Tregubov, Pavel',
                        'Agdestein, Simen',
                        'Hauge, Li Chao',
                        'Lie, Kjetil A.',
                        'Gausel, Einar',
                        'Bae, Torstein',
                        'Johannessen, Leif Erlend',
                        'Moen, Ingrid',
                      ].indexed)
                    {
                      'fideid': 1503014 + i,
                      'name': name,
                      'profilePath': '/player/player-$i/${1503014 + i}',
                      'title': 'GM',
                      'rating': 2800 - i * 15,
                      'peak_rating': 2840 - i * 14,
                      'peak_rating_period': '2025-10-01',
                      'rapid_rating': 2830 - i * 23,
                      'country': 'NOR',
                      'birthday': 1990 + i,
                      'rapid_peak_rating': 2860 - i * 18,
                      'rapid_peak_rating_period': '2025-10-01',
                      if (i == 1 &&
                          request.url.queryParameters['scope'] == 'all')
                        'flag': 'i',
                    },
                ],
                'nextCursor': null,
              },
            }),
            200,
          );
        });
        final container = ProviderContainer(
          overrides: [
            rankingsReaderProvider.overrideWithValue(
              RankingsReader(client, rankingsApiBase(inBrowser: false)),
            ),
            botvinnikEnabledProvider.overrideWith(_ChatEnabled.new),
            phoneHasAccountProvider.overrideWith((_) => false),
          ],
        );
        addTearDown(container.dispose);
        const path = '/chess-players/country/norway?list=rapid&scope=all';
        expect(
          await openDesktopWebLocation(Uri.parse(path), container),
          isTrue,
        );
        final back = captureDesktopWebPage(container);
        final key = GlobalKey();
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: ThemeData.dark().copyWith(
                scaffoldBackgroundColor: kBackgroundColor,
              ),
              home: FTheme(
                data: FThemes.zinc.dark,
                child: CompactWebLayout(
                  enabled: true,
                  child: RepaintBoundary(
                    key: phoneShotKey,
                    child: Material(
                      color: kBackgroundColor,
                      child: Consumer(
                        builder: (context, ref, _) {
                          final tabs = ref.watch(desktopTabsProvider);
                          return PhoneWorkspaceColumn(
                            tabs: tabs,
                            compact: true,
                            keyboardVisible: false,
                            children: [
                              Expanded(
                                child: PhoneWebActions(
                                  onBack: () => backs++,
                                  onSearch: () => searches++,
                                  onPane: (_) {},
                                  onProfile: ({onTodayOptions}) {},
                                  onBotvinnik: () {},
                                  child: DesktopWorkspaceStack(
                                    tabs: tabs.tabs,
                                    activeId: tabs.activeId,
                                    feedbackScreenshotKey: key,
                                    contentBuilder:
                                        (tab) =>
                                            tab.kind == TabKind.rankings
                                                ? Stack(
                                                  fit: StackFit.expand,
                                                  children: [
                                                    RankingsPane(tabId: tab.id),
                                                    const PhoneWorkspaceSearch(),
                                                  ],
                                                )
                                                : Text(tab.kind.name),
                                  ),
                                ),
                              ),
                              PhoneWorkspaceDock(
                                tabs: tabs,
                                onSearch: () => searches++,
                                onEvents: () {},
                                onProfile: () {},
                                onBotvinnik: () {},
                              ),
                            ],
                          );
                        },
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await capture('country-top');
        final dock = find.byKey(const ValueKey('phone-dock-Home'));
        expect(dock.hitTestable(), findsOneWidget);
        expect(find.byType(CompactWebToolbar), findsNothing);
        await tester.tap(find.byType(PhoneGlassButton));
        await tester.pumpAndSettle();
        expect(searches, 1);
        final bar = find.text('Countries');
        expect(bar.hitTestable(), findsOneWidget);
        expect(find.text('Norway'), findsOneWidget);
        expect(
          find.textContaining('Follow players representing'),
          findsNothing,
        );
        expect(find.text('Jump to players'), findsNothing);
        expect(find.text('GRANDMASTERS'), findsNothing);
        expect(
          tester
              .widgetList<TempoIcon>(find.byType(TempoIcon))
              .map((i) => i.category),
          ['classical', 'rapid', 'blitz'],
        );
        // Tinting flattens the owl's black face into a solid circle.
        expect(
          tester
              .widgetList<TempoIcon>(find.byType(TempoIcon))
              .every((icon) => icon.color == null),
          isTrue,
        );
        expect(find.text('2830').hitTestable(), findsOneWidget);
        if (size.width < 500) {
          final toggle = find.byKey(
            const ValueKey('ranking-list-search-toggle'),
          );
          await tester.tap(toggle);
          await tester.pumpAndSettle();
          final field = find.descendant(
            of: find.byKey(const ValueKey('ranking-list-search')),
            matching: find.byType(TextField),
          );
          expect(tester.widget<TextField>(field).focusNode!.hasFocus, isTrue);
          await tester.enterText(field, 'M');
          await tester.pump(const Duration(milliseconds: 400));
          expect(searchesInCountry, isEmpty);
          expect(find.text('Enter at least 2 characters.'), findsOneWidget);
          await tester.enterText(field, 'Moen');
          await tester.pump(const Duration(milliseconds: 350));
          await tester.pumpAndSettle();
          expect(searchesInCountry.single.queryParameters, {
            'list': 'rapid',
            'scope': 'all',
            'q': 'Moen',
          });
          expect(find.text('127'), findsOneWidget);
          expect(find.text('2084'), findsOneWidget);
          expect(find.text('2830'), findsNothing);
          expect(container.read(desktopWebLocationProvider), path);
          await capture('country-matches');
          await tester.tap(toggle);
          await tester.pumpAndSettle();
          expect(field, findsNothing);
          expect(find.text('2830'), findsOneWidget);
          expect(playerLoads, hasLength(3));
          expect(searches, 1);
        }
        final top = tester.getCenter(bar);
        final info = find.byIcon(FIcons.info);
        await tester.tap(info);
        await tester.pumpAndSettle();
        expect(find.text('GRANDMASTERS'), findsOneWidget);
        expect(find.text('Norway'), findsOneWidget);
        await capture('country-info');
        await tester.tap(find.byIcon(FIcons.chevronUp));
        await tester.pumpAndSettle();
        expect(find.text('GRANDMASTERS'), findsNothing);
        final list = find.byWidgetPredicate(
          (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
        );
        final player = find.text('2738');
        if (size.width == 390) {
          await tester.drag(list, const Offset(0, -240));
          await tester.pumpAndSettle();
          expect(find.byType(PhoneGlassButton).hitTestable(), findsNothing);
          expect(dock.hitTestable(), findsOneWidget);
          await capture('scrolling');
          await tester.drag(list, const Offset(0, 140));
          await tester.pumpAndSettle();
          expect(find.byType(PhoneGlassButton).hitTestable(), findsOneWidget);
        }
        await tester.scrollUntilVisible(player, 145, scrollable: list);
        await tester.pumpAndSettle();
        expect(
          tester.getBottomRight(player).dy,
          lessThan(tester.getTopLeft(dock).dy),
        );
        await capture('country-list');
        expect(tester.getCenter(bar), top);
        final before = tester.getCenter(player);
        await tester.tap(player);
        await tester.pumpAndSettle();
        expect(
          container.read(desktopTabsProvider).active?.kind,
          TabKind.playerProfile,
        );
        expect(
          container.read(desktopWebLocationProvider),
          '/player/player-4/1503018/overview',
        );
        expect(dock.hitTestable(), findsOneWidget);
        back();
        await tester.pumpAndSettle();
        expect(container.read(desktopWebLocationProvider), path);
        expect(tester.getCenter(player), before);
        expect(
          playerLoads.map((uri) => uri.queryParameters),
          unorderedEquals([
            {'scope': 'all'},
            {'list': 'rapid', 'scope': 'all'},
            {'list': 'blitz', 'scope': 'all'},
          ]),
        );
        await tester.tap(find.byType(PhoneEventButton).first);
        await tester.pumpAndSettle();
        expect(backs, 1);
        await tester.tap(bar);
        await tester.pumpAndSettle();
        expect(
          container.read(desktopWebLocationProvider),
          '/chess-players/countries',
        );
        await capture('countries');
        expect(
          await openDesktopWebLocation(
            Uri.parse('/chess-players/classical-rating-leaders'),
            container,
          ),
          isTrue,
        );
        await tester.pumpAndSettle();
        expect(find.text('Classical Rating Leaders'), findsOneWidget);
        expect(find.text('INACTIVE'), findsNothing);
        await capture('leaders');
        await tester.ensureVisible(find.text('All players'));
        await tester.tap(find.text('All players'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Rapid'));
        await tester.pumpAndSettle();
        expect(
          container.read(desktopWebLocationProvider),
          '/chess-players/rapid-rating-leaders?scope=all',
        );
        await tester.tap(find.text('Women'));
        await tester.pumpAndSettle();
        expect(
          container.read(desktopWebLocationProvider),
          '/chess-players/rapid-women-leaders?scope=all',
        );
        await tester.tap(find.text('Players'));
        await tester.pumpAndSettle();
        expect(container.read(desktopWebLocationProvider), '/chess-players');
        await capture('players');
        await tester.tap(find.text('Rankings'));
        await tester.pumpAndSettle();
        expect(container.read(desktopWebLocationProvider), '/rankings');
        expect(find.text('Rankings'), findsOneWidget);
        await capture('rankings');
        await tester.tap(dock);
        await tester.pumpAndSettle();
        expect(container.read(desktopTabsProvider).isHomeVisible, isTrue);
        expect(dock, findsNothing);
      },
    );
  }

  test('the tab title follows the selected country and list', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    for (final (path, title) in [
      ('india', 'Top Chess Players in India – FIDE Classical Rankings'),
      (
        'philippines?list=rapid',
        'Top Chess Players in the Philippines – FIDE Rapid Rankings',
      ),
      (
        'indonesia?list=blitz',
        'Top Chess Players in Indonesia – FIDE Blitz Rankings',
      ),
      (
        'japan?scope=all',
        'Japan Chess Rankings – FIDE Classical (All Players)',
      ),
      ('philippines/news', 'Rankings'),
      ('poland', 'Top Chess Players in Poland – FIDE Classical Rankings'),
      (
        'united-states',
        'Top Chess Players in the United States of America – FIDE Classical Rankings',
      ),
    ]) {
      openRankingsLocation(container, _country(path));
      expect(container.read(desktopPageTitleProvider), title);
    }
  });

  for (final size in [const Size(320, 568), const Size(1280, 900)]) {
    testWidgets('one batch supplies the visible ranking summary at $size', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = size;
      addTearDown(tester.view.reset);
      const tied =
          'Player One and Player Two share the highest active FIDE classical rating of 2450 for Poland (December 2026).';
      const rapid =
          'Player Three leads Poland’s FIDE rapid ranking at 2500, including inactive players.';
      final calls = <Uri>[];
      final client = MockClient((request) async {
        final url = request.url;
        calls.add(url);
        final more = url.queryParameters.containsKey('cursor');
        final all = url.queryParameters['scope'] == 'all';
        final data = switch (url.pathSegments.last) {
          'federations' => {
            'federations': [
              {'code': 'POL', 'slug': 'poland', 'name': 'Poland'},
            ],
          },
          'overview' => {
            'events': [],
            'topRatedPlayerName': 'Old leader',
            'topRatedPlayerRating': 2600,
            'topTenAverage': 2550,
            'dataMonth': 'November 2026',
          },
          'POL' => {
            if (!more)
              'rankingSummary': {
                'title':
                    all
                        ? 'Poland Chess Rankings – FIDE Rapid (All Players)'
                        : 'Top Chess Players in Poland – FIDE Classical Rankings',
                'description': all ? rapid : tied,
              },
            if (!more && !all) 'nextCursor': 'next',
            'players': [
              if (all)
                {
                  'fideid': 3,
                  'name': 'Player Three',
                  'rapid_rating': 2500,
                  'flag': 'i',
                }
              else if (more)
                {'fideid': 4, 'name': 'Player Four', 'rating': 2200}
              else ...[
                {'fideid': 1, 'name': 'Player One', 'rating': 2450},
                {'fideid': 2, 'name': 'Player Two', 'rating': 2450},
              ],
            ],
          },
          _ => throw StateError('Unexpected request: $url'),
        };
        return http.Response.bytes(utf8.encode(jsonEncode(data)), 200);
      });
      final container = ProviderContainer(
        overrides: [
          rankingsReaderProvider.overrideWithValue(
            RankingsReader(client, rankingsApiBase(inBrowser: false)),
          ),
        ],
      );
      addTearDown(container.dispose);
      openRankingsLocation(container, _country('poland'));
      final tabId = container.read(desktopTabsProvider).active!.id;
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            home: FTheme(
              data: FThemes.zinc.dark,
              child: CompactWebLayout(
                enabled: true,
                child: RankingsPane(tabId: tabId),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text(tied).hitTestable(), findsOneWidget);
      expect(
        calls.map((uri) => (uri.pathSegments.last, uri.query)),
        unorderedEquals([
          ('federations', ''),
          for (final query in ['', 'list=rapid', 'list=blitz']) ...[
            ('POL', query),
            ('overview', query),
          ],
        ]),
      );
      if (isCompactWebViewport(size)) {
        await tester.tap(find.byIcon(FIcons.info));
        await tester.pumpAndSettle();
      }
      expect(find.text(tied), findsOneWidget);
      expect(find.textContaining('November 2026'), findsNothing);
      expect(find.textContaining('Old leader'), findsNothing);
      expect(find.textContaining('TOP 10 AVERAGE'), findsNothing);
      expect(find.text('2,450'), findsOneWidget);
      if (isCompactWebViewport(size)) {
        await tester.tap(find.byIcon(FIcons.chevronUp));
        await tester.pumpAndSettle();
      }
      final loadMore = find.text('Load more');
      await tester.ensureVisible(loadMore);
      await tester.pumpAndSettle();
      await tester.tap(loadMore.hitTestable());
      await tester.pumpAndSettle();
      expect(calls.last.query, 'cursor=next');
      // ensureVisible can pin the button to the top on short screens.
      // Return to the summary and the first three rows after pagination.
      final list = tester.state<ScrollableState>(
        find.byWidgetPredicate(
          (widget) =>
              widget is Scrollable &&
              widget.axisDirection == AxisDirection.down,
        ),
      );
      list.position.jumpTo(0);
      await tester.pumpAndSettle();
      expect(find.text('Player Four'), findsOneWidget);
      expect(find.text(tied).hitTestable(), findsOneWidget);
      setRankingsLocation(
        container,
        tabId,
        _country('poland?list=rapid&scope=all'),
      );
      await tester.pumpAndSettle();
      expect(find.text(tied), findsNothing);
      expect(find.text(rapid), findsOneWidget);
      expect(
        container.read(desktopPageTitleProvider),
        'Poland Chess Rankings – FIDE Rapid (All Players)',
      );
      expect(calls, hasLength(14));
    });
  }

  testWidgets(
    'country rows open before the directory and survive layout changes',
    (tester) async {
      const phone = Size(390, 844);
      const wide = Size(1200, 1000);
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = phone;
      addTearDown(tester.view.reset);
      final cursors = <String?>[];
      final directory = Completer<void>();
      final client = MockClient((request) async {
        final endpoint = request.url.pathSegments.last;
        if (endpoint == 'federations') {
          await directory.future;
          return http.Response(
            jsonEncode({
              'federations': [
                {'code': 'POL', 'name': 'Poland', 'slug': 'poland'},
              ],
            }),
            200,
          );
        }
        if (endpoint == 'overview') return http.Response('{"events":[]}', 200);
        final cursor = request.url.queryParameters['cursor'];
        if (!request.url.queryParameters.containsKey('list')) {
          cursors.add(cursor);
        }
        final id = cursor == null ? 1 : 2;
        return http.Response(
          jsonEncode({
            'players': [
              {
                'fideid': id,
                'name': 'Player $id',
                'rating': 2700 - id,
                'profilePath': '/player/player-$id/$id',
              },
              if (cursor == null) ...[
                {
                  'fideid': 3,
                  'name': 'Unavailable',
                  'rating': 2698,
                  'profilePath': null,
                },
                {
                  'fideid': 4,
                  'name': 'Mismatched',
                  'rating': 2697,
                  'profilePath': '/player/other/1',
                },
              ],
            ],
            if (cursor == null) 'nextCursor': 'next',
          }),
          200,
        );
      });
      final container = ProviderContainer(
        overrides: [
          rankingsReaderProvider.overrideWithValue(
            RankingsReader(client, rankingsApiBase(inBrowser: false)),
          ),
        ],
      );
      addTearDown(container.dispose);
      await openDesktopWebLocation(
        Uri.parse('/chess-players/country/poland'),
        container,
      );
      final tabId = container.read(desktopTabsProvider).active!.id;
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            home: FTheme(
              data: FThemes.zinc.dark,
              child: CompactWebLayout(
                enabled: true,
                child: RankingsPane(tabId: tabId),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Player 1'), findsOneWidget);
      expect(cursors, [null]);
      for (final label in ['Unavailable', 'Mismatched']) {
        await tester.tap(find.text(label));
        await tester.pumpAndSettle();
        expect(container.read(desktopTabsProvider).activeId, tabId);
        expect(container.read(playerProfileByTabIdProvider), isEmpty);
      }
      directory.complete();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Load more'));
      await tester.pumpAndSettle();
      expect(find.text('Player 2'), findsOneWidget);
      final toggle = find.byKey(const ValueKey('ranking-list-search-toggle'));
      for (final size in [wide, phone]) {
        tester.view.physicalSize = size;
        await tester.pump();
        expect(toggle, size == phone ? findsOneWidget : findsNothing);
        // The second page must still be there on the first frame after resize.
        expect(find.text('Player 2'), findsOneWidget);
        await tester.pumpAndSettle();
        expect(find.text('Player 2'), findsOneWidget);
      }
      expect(cursors, [null, 'next']);
      await tester.tap(find.text('Player 2'));
      await tester.pumpAndSettle(const Duration(milliseconds: 250));
      expect(
        container.read(desktopWebLocationProvider),
        '/player/player-2/2/overview',
      );
      expect(cursors, [null, 'next']);
    },
  );

  testWidgets(
    'country warms both alternate lists after paint and joins an early tap',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1200, 1000));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final first = Completer<void>();
      final blitz = Completer<void>();
      final loads = <String>[];
      final stats = <String>[];
      const allRapid = 'list=rapid&scope=all';
      final client = MockClient((request) async {
        final uri = request.url;
        final endpoint = uri.pathSegments.last;
        if (endpoint == 'federations') {
          return http.Response(
            '{"federations":[{"code":"POL","name":"Poland","slug":"poland"}]}',
            200,
          );
        }
        final list = uri.queryParameters['list'] ?? 'classical';
        if (endpoint == 'overview') {
          stats.add(list);
          return http.Response(
            jsonEncode({
              'ratedPlayers': list == 'rapid' ? 123 : 456,
              'grandmasters': 2,
              'women': 3,
              'juniors': 4,
              'events': [],
            }),
            200,
          );
        }
        loads.add(uri.query);
        if (uri.query == allRapid &&
            loads.where((q) => q == allRapid).length == 1) {
          return http.Response('', 503);
        }
        if (list == 'classical') await first.future;
        if (list == 'blitz') await blitz.future;
        return http.Response(
          jsonEncode({
            'rankingSummary': {
              'title': countryRankingTitle(
                'POL',
                RankingList.values.byName(list),
                uri.queryParameters['scope'] == 'all',
              ),
              'description': 'Summary for Poland',
            },
            'players': [
              {
                'fideid': 1,
                'profilePath': null,
                'name': 'Leader $list',
                'rating': 2810,
                'rapid_rating': 2750,
                'blitz_rating': 2880,
              },
            ],
          }),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      });
      final container = ProviderContainer(
        overrides: [
          rankingsReaderProvider.overrideWithValue(
            RankingsReader(client, rankingsApiBase(inBrowser: false)),
          ),
        ],
      );
      addTearDown(container.dispose);
      await openDesktopWebLocation(
        Uri.parse('/chess-players/country/poland'),
        container,
      );
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            home: FTheme(
              data: FThemes.zinc.dark,
              child: RankingsPane(
                tabId: container.read(desktopTabsProvider).active!.id,
              ),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 200));
      expect(loads, ['']);
      expect(stats, ['classical']);
      first.complete();
      await tester.pumpAndSettle();
      expect(find.text('Leader classical'), findsOneWidget);
      expect(loads, ['', 'list=rapid', 'list=blitz']);
      expect(stats, ['classical', 'rapid']);
      await tester.tap(find.text('Rapid').first);
      await tester.pump();
      expect(find.text('Leader rapid'), findsOneWidget);
      expect(find.text('Leader classical'), findsNothing);
      await tester.pumpAndSettle();
      expect(find.text('Players (123)'), findsOneWidget);
      await tester.tap(find.text('Blitz').first);
      await tester.pump();
      expect(find.text('Leader rapid'), findsNothing);
      expect(loads, hasLength(3));
      blitz.complete();
      await tester.pumpAndSettle();
      expect(find.text('Leader blitz'), findsOneWidget);
      expect(loads, ['', 'list=rapid', 'list=blitz']);
      expect(stats, ['classical', 'rapid', 'blitz']);

      // A failed prefetch for a different scope leaves Blitz intact.
      // Opening that Rapid list retries it instead of using Active rows.
      await tester.tap(find.text('All players').first);
      await tester.pumpAndSettle();
      expect(find.text('Leader blitz'), findsOneWidget);
      expect(loads.where((q) => q == allRapid), hasLength(1));
      await tester.tap(find.text('Rapid').first);
      await tester.pumpAndSettle();
      expect(loads.where((q) => q == allRapid), hasLength(2));
      expect(find.text('Leader rapid'), findsOneWidget);
    },
  );

  testWidgets(
    'Poland paints a saved page before checking the publication and replaces its cursor',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1200, 1000));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final disk = <String, String>{};
      final marker = Completer<void>();
      final cursors = <String?>[];
      var published = 'a' * 64;
      final client = MockClient((request) async {
        final endpoint = request.url.pathSegments.last;
        if (endpoint == 'publication') {
          await marker.future;
          return http.Response(jsonEncode({'players': published}), 200);
        }
        if (endpoint == 'federations') {
          return http.Response(
            '{"federations":[{"code":"POL","name":"Poland","slug":"poland"}]}',
            200,
          );
        }
        if (endpoint == 'overview') return http.Response('{"events":[]}', 200);
        final cursor = request.url.queryParameters['cursor'];
        if (!request.url.queryParameters.containsKey('list')) {
          cursors.add(cursor);
        }
        final name = published.startsWith('a') ? 'Old' : 'New';
        return http.Response.bytes(
          utf8.encode(
            jsonEncode({
              if (cursor == null)
                'rankingSummary': {
                  'title':
                      'Top Chess Players in Poland – FIDE Classical Rankings',
                  'description': 'Polish rankings.',
                },
              'players': [
                {
                  'fideid': cursor == null ? 1 : 2,
                  'name': '$name Player',
                  'profilePath':
                      '/player/${name.toLowerCase()}-player/${cursor == null ? 1 : 2}',
                  'rating': 2700,
                },
              ],
              if (cursor == null) 'nextCursor': name,
            }),
          ),
          200,
          headers: {
            'Content-Type': 'application/json; charset=utf-8',
            'X-Ranking-Revision': published,
          },
        );
      });
      RankingsReader reader() => RankingsReader(
        client,
        rankingsApiBase(inBrowser: false),
        previews: RankingPreviews(
          read: (key) => disk[key],
          write: (key, value) => disk[key] = value,
        ),
      );
      await reader().players((
        category: null,
        country: 'POL',
        list: RankingList.classical,
        all: false,
      ));
      published = 'b' * 64;
      final container = ProviderContainer(
        overrides: [rankingsReaderProvider.overrideWithValue(reader())],
      );
      addTearDown(container.dispose);
      await openDesktopWebLocation(
        Uri.parse('/chess-players/country/poland'),
        container,
      );
      final tabId = container.read(desktopTabsProvider).active!.id;
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            home: FTheme(
              data: FThemes.zinc.dark,
              child: RankingsPane(tabId: tabId),
            ),
          ),
        ),
      );
      expect(find.text('Old Player'), findsOneWidget);
      expect(find.text('Load more'), findsNothing);
      expect(cursors, [null]);
      marker.complete();
      await tester.pumpAndSettle();
      expect(find.text('New Player'), findsOneWidget);
      expect(find.text('Old Player'), findsNothing);
      await tester.tap(find.text('Load more'));
      await tester.pump(const Duration(milliseconds: 250));
      await tester.pumpAndSettle();
      expect(cursors, [null, null, 'New']);
      await tester.tap(find.text('New Player').first);
      await tester.pumpAndSettle(const Duration(milliseconds: 250));
      expect(
        container.read(desktopWebLocationProvider),
        '/player/new-player/1/overview',
      );
      expect(cursors, [null, null, 'New']);
    },
  );

  testWidgets(
    'pagination retains rows on failure, resets on filter change, and opens a profile',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1200, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final calls = <Uri>[];
      final client = MockClient((request) async {
        final uri = request.url;
        calls.add(uri);
        final cursor = uri.queryParameters['cursor'];
        if (cursor != null && calls.length == 2) return http.Response('', 503);
        final id =
            uri.queryParameters['scope'] == 'all'
                ? 3
                : cursor != null
                ? 2
                : 1;
        return http.Response(
          jsonEncode({
            'players': [
              {
                'fideid': id,
                'name': 'Player $id',
                'rating': 2800 - id,
                'birthday': 1995,
                'peak_rating': 2855,
                'peak_rating_period': '2025-10-01',
              },
            ],
            'nextCursor': id == 1 ? 'next' : null,
          }),
          200,
        );
      });
      final container = ProviderContainer(
        overrides: [
          rankingsReaderProvider.overrideWithValue(
            RankingsReader(client, rankingsApiBase(inBrowser: false)),
          ),
        ],
      );
      addTearDown(container.dispose);
      await openDesktopWebLocation(
        Uri.parse('/chess-players/classical-rating-leaders'),
        container,
      );
      final tabId = container.read(desktopTabsProvider).active!.id;
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            home: FTheme(
              data: FThemes.zinc.dark,
              child: RankingsPane(tabId: tabId),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Classical Rating Leaders'), findsOneWidget);
      final scope = find.byType(DesktopSegmentedTabs<bool>);
      expect(scope, findsOneWidget);
      final unselected = tester.widget<FButton>(
        find.descendant(
          of: scope,
          matching: find.widgetWithText(FButton, 'All players'),
        ),
      );
      expect(unselected.selected, isFalse);
      expect(tester.widget<DesktopSegmentedTabs<bool>>(scope).wrap, isFalse);

      expect(find.text('BORN'), findsOneWidget);
      expect(find.text('PEAK RATING'), findsOneWidget);
      expect(find.text('PEAK PERIOD'), findsOneWidget);
      expect(find.text('1995'), findsOneWidget);
      expect(find.text('2855'), findsOneWidget);
      expect(find.text('Oct 2025'), findsOneWidget);
      expect(find.text('Player 1'), findsOneWidget);
      await tester.binding.setSurfaceSize(const Size(430, 760));
      await tester.pumpAndSettle();
      expect(find.text('PEAK RATING'), findsNothing);
      final compactDetails = find.textContaining('Born 1995');
      await tester.scrollUntilVisible(
        compactDetails,
        160,
        scrollable: find.byWidgetPredicate(
          (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
        ),
      );
      expect(compactDetails, findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.binding.setSurfaceSize(const Size(1200, 900));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Load more'));
      await tester.pumpAndSettle();
      expect(find.text('Player 1'), findsOneWidget);
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(find.text('Player 2'), findsOneWidget);
      expect(find.text('Load more'), findsNothing);
      expect(calls[1], calls[2]);
      expect(
        calls.first.path,
        '/api/chess-players/category/classical-rating-leaders',
      );

      await tester.tap(find.text('All players'));
      await tester.pumpAndSettle();
      expect(find.text('Player 1'), findsNothing);
      expect(find.text('Player 3'), findsOneWidget);
      expect(calls.last.queryParameters, {'scope': 'all'});
      await tester.tap(find.text('Player 3'));
      await tester.pump(const Duration(milliseconds: 250));
      expect(
        container.read(desktopTabsProvider).active?.kind,
        TabKind.playerProfile,
      );
      expect(
        container.read(playerProfileByTabIdProvider).values.single.fideId,
        3,
      );
    },
  );
  testWidgets(
    'list search preserves rank, term and scope, and drops stale replies',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1280, 900);
      addTearDown(tester.view.reset);
      final shots = Platform.environment['PHONE_SHOTS_DIR'];
      if (shots != null) await tester.runAsync(loadPhoneFonts);
      final calls = <Uri>[];
      final slow = Completer<http.Response>();
      http.Response result(String name, int id, int rank, {String? next}) =>
          http.Response(
            jsonEncode({
              'players': [
                {
                  'fideid': id,
                  'name': name,
                  'rank': rank,
                  'title': 'GM',
                  'rating': 2790,
                  'rapid_rating': 2770,
                  'country': 'USA',
                },
              ],
              'nextCursor': next,
            }),
            200,
          );
      final client = MockClient((request) async {
        final uri = request.url;
        calls.add(uri);
        final q = uri.queryParameters['q'];
        if (q == 'Mo') return slow.future;
        if (q == 'busy') return http.Response('', 429);
        if (q == null) return result('List Leader', 1, 1);
        if (q == 'none') return http.Response('{"players":[]}', 200);
        if (q == 'old') {
          return http.Response(
            '{"players":[{"name":"Wrong","fideid":1}]}',
            200,
          );
        }
        if (uri.queryParameters['cursor'] != null) {
          return result('Another Match', 2, 27864);
        }
        return result(
          'So, Wesley',
          5202213,
          17,
          next: q == 'So' ? 'page2' : null,
        );
      });
      final container = ProviderContainer(
        overrides: [
          rankingsReaderProvider.overrideWithValue(
            RankingsReader(client, rankingsApiBase(inBrowser: false)),
          ),
        ],
      );
      addTearDown(container.dispose);
      const path = '/chess-players/classical-rating-leaders';
      await openDesktopWebLocation(Uri.parse(path), container);
      final tabId = container.read(desktopTabsProvider).active!.id;
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            home: FTheme(
              data: FThemes.zinc.dark,
              child: RepaintBoundary(
                key: phoneShotKey,
                child: RankingsPane(tabId: tabId),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final field = find.descendant(
        of: find.byKey(const ValueKey('ranking-list-search')),
        matching: find.byType(TextField),
      );
      Future<void> search(String term) async {
        await tester.enterText(field, term);
        await tester.pump(const Duration(milliseconds: 350));
        await tester.pumpAndSettle();
      }

      await tester.enterText(field, 'Mo');
      await tester.pump(const Duration(milliseconds: 350));
      await search('So');
      slow.complete(result('Old Result', 3, 19));
      await tester.pumpAndSettle();
      expect(find.text('Old Result'), findsNothing);
      expect(find.text('17'), findsOneWidget);
      expect(container.read(desktopWebLocationProvider), path);
      if (shots != null) {
        await capturePhoneShot(tester, shots, 'desktop-search');
      }
      await tester.tap(find.text('Load more'));
      await tester.pumpAndSettle();
      expect(calls.last.queryParameters, {'q': 'So', 'cursor': 'page2'});
      expect(find.text('27864'), findsOneWidget);
      expect(find.text('17'), findsOneWidget);
      await search('');
      expect(calls.length, 4);
      expect(find.text('2790'), findsWidgets);
      await search('none');
      expect(find.text('No matching players in this list.'), findsOneWidget);
      await search('old');
      expect(find.text('Could not search this list.'), findsOneWidget);
      await search('busy');
      expect(
        find.text('Too many searches. Try again in a minute.'),
        findsOneWidget,
      );
      await search('5202213');
      await tester.tap(find.text('Rapid'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();
      expect(calls.last.path, endsWith('/rapid-rating-leaders'));
      expect(calls.last.queryParameters, {'q': '5202213'});
      await tester.tap(find.text('All players'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();
      expect(calls.last.queryParameters, {'q': '5202213', 'scope': 'all'});
      expect(find.text('2770'), findsWidgets);
      await tester.tap(find.text('17'));
      await tester.pump(const Duration(milliseconds: 250));
      expect(
        container.read(desktopTabsProvider).active?.kind,
        TabKind.playerProfile,
      );
      expect(
        container.read(playerProfileByTabIdProvider).values.single.fideId,
        5202213,
      );
    },
  );

  testWidgets(
    'the hub switches groups immediately and shows saved rows during refresh',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1440, 1100));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final store = <String, String>{};
      final calls = <String>[];
      var now = DateTime.utc(2026, 12, 10);

      Future<void> openHub(
        String version, {
        Future<void>? wait,
        String release = '',
      }) async {
        final revision = (version == 'Fresh' ? 'b' : 'a') * 64;
        final client = MockClient((request) async {
          final slug = request.url.pathSegments.last;
          calls.add(slug);
          if (wait != null) await wait;
          if (slug == 'publication') {
            return http.Response(
              jsonEncode({'players': revision, 'federations': revision}),
              200,
            );
          }
          return http.Response(
            jsonEncode({
              if (slug == 'federations')
                'federations': [
                  for (final (i, code)
                      in 'USA IND NOR CHN FRA GER UZB NED ARM POL'
                          .split(' ')
                          .indexed)
                    {
                      'code': code,
                      'name': '$version $code',
                      'slug': code.toLowerCase(),
                      'rank': i + 1,
                      'topTenAverage': 2700 - i,
                    },
                ]
              else
                'players': [
                  for (var i = 1; i <= 5; i++)
                    {
                      'fideid': i,
                      'name': '$version $slug $i',
                      'rating': 2800 - i,
                      'rapid_rating': 2700 - i,
                      'blitz_rating': 2600 - i,
                    },
                ],
            }),
            200,
            headers: {'X-Ranking-Revision': revision},
          );
        });
        final reader = RankingsReader(
          client,
          rankingsApiBase(inBrowser: true, page: Uri.https('chessever.com')),
          now: () => now,
          previews: RankingPreviews(
            release: release,
            now: () => now,
            read: (key) => store[key],
            write: (key, value) => store[key] = value,
          ),
        );
        final container = ProviderContainer(
          overrides: [rankingsReaderProvider.overrideWithValue(reader)],
        );
        addTearDown(container.dispose);
        openDesktopPaneFromContainer(container, DesktopPane.rankings);
        final tabId = container.read(desktopTabsProvider).active!.id;
        await tester.pumpWidget(
          UncontrolledProviderScope(
            key: ObjectKey(container),
            container: container,
            child: MaterialApp(
              home: FTheme(
                data: FThemes.zinc.dark,
                child: RankingsPane(tabId: tabId),
              ),
            ),
          ),
        );
      }

      void expectCard(String version, RankingList list, RankingGroup group) {
        final slug = rankingCategory(list, group).slug;
        expect(find.textContaining('$version $slug '), findsNWidgets(5));
      }

      // No local storage and no HTTP replies yet. The release includes
      // preview rows only. Its ten countries must never fill the directory.
      final firstLoad = Completer<void>();
      await openHub(
        'Live',
        wait: firstLoad.future,
        release: jsonEncode({
          'saved': now.millisecondsSinceEpoch,
          'revision': 'a' * 64,
          'cards': {
            for (final c in rankingCategories.values.where(
              (c) => c.group != null,
            ))
              c.slug: [
                for (int i = 1; i <= 5; i++)
                  {
                    'fideid': i,
                    'name': 'Bundled ${c.slug} $i',
                    'rating': 2800 - i,
                    'rapid_rating': 2700 - i,
                    'blitz_rating': 2600 - i,
                  },
              ],
          },
          'federations': [
            for (final (i, code)
                in 'USA IND NOR CHN FRA GER UZB NED ARM POL'.split(' ').indexed)
              {'code': code, 'rank': i + 1, 'topTenAverage': 2700 - i},
          ],
        }),
      );
      for (final list in RankingList.values) {
        expectCard('Bundled', list, RankingGroup.open);
      }
      expect(find.text('Poland'), findsOneWidget);
      await tester.tap(find.text('Women').at(RankingList.rapid.index));
      await tester.pump();
      expectCard('Bundled', RankingList.rapid, RankingGroup.women);
      expect(store, isEmpty);
      firstLoad.complete();
      await tester.pump(const Duration(milliseconds: 250));
      await tester.pumpAndSettle();
      expect(calls, unorderedEquals(['publication', 'federations']));
      expect(find.text('Live POL'), findsOneWidget);

      calls.clear();
      store.clear();
      await openHub('Saved');
      await tester.pumpAndSettle();
      expect(calls, hasLength(13));
      final groups = [...RankingGroup.values.skip(1), RankingGroup.open];
      for (final list in RankingList.values) {
        for (final group in groups) {
          await tester.tap(find.text(group.label).at(list.index));
          await tester.pump();
          expectCard('Saved', list, group);
        }
      }
      await tester.pumpAndSettle();
      expect(calls, hasLength(13));

      calls.clear();
      await openHub('Unexpected');
      await tester.pumpAndSettle();
      for (final list in RankingList.values) {
        expectCard('Saved', list, RankingGroup.open);
      }
      expect(find.text('Saved POL'), findsOneWidget);
      expect(calls, ['publication']);

      // A new reader has no in-memory pages. Block every HTTP response until
      // the first frame and a switch to Rapid Women have both been checked.
      now = now.add(const Duration(hours: 1));
      calls.clear();
      final refresh = Completer<void>();
      await openHub('Fresh', wait: refresh.future);
      for (final list in RankingList.values) {
        expectCard('Saved', list, RankingGroup.open);
      }
      expect(find.text('Saved POL'), findsOneWidget);
      await tester.tap(find.text('Women').at(RankingList.rapid.index));
      await tester.pump();
      expectCard('Saved', RankingList.rapid, RankingGroup.women);
      refresh.complete();
      // Finish Forui's 200ms feedback timer after checking the first frame.
      await tester.pump(const Duration(milliseconds: 250));
      await tester.pumpAndSettle();
      expectCard('Fresh', RankingList.rapid, RankingGroup.women);
      expectCard('Fresh', RankingList.classical, RankingGroup.open);
      expectCard('Fresh', RankingList.blitz, RankingGroup.open);
      expect(find.text('Fresh POL'), findsOneWidget);
      expect(
        calls.where((slug) => slug == 'rapid-women-leaders'),
        hasLength(1),
      );
    },
  );

  testWidgets(
    'the hub searches both directories and federation news stays in the app',
    (tester) async {
      Future<void> tapVisible(String label) async {
        final target = find.text(label);
        await tester.ensureVisible(target);
        await tester.pumpAndSettle();
        await tester.tap(target);
        await tester.pump(const Duration(milliseconds: 250));
        await tester.pumpAndSettle();
      }

      Future<void> showListText(String label) => tester.scrollUntilVisible(
        find.text(label),
        160,
        scrollable: find.byWidgetPredicate(
          (widget) =>
              widget is Scrollable &&
              widget.axisDirection == AxisDirection.down,
        ),
      );

      final calls = <Uri>[];
      final client = MockClient((request) async {
        calls.add(request.url);
        final newsPage = request.url.queryParameters['page'];
        if (request.url.pathSegments.last == 'news' &&
            calls.where((uri) => uri == request.url).length == 1) {
          return http.Response('', 503);
        }
        return http.Response(
          jsonEncode(switch (request.url.pathSegments.last) {
            'NOR' => {
              'players': [
                {
                  'fideid': 1503014,
                  'name': 'Carlsen, Magnus',
                  'country': 'NOR',
                  'rating': 2830,
                  'rapid_rating': 2792,
                  'blitz_rating': 2867,
                },
              ],
            },
            'overview' => {
              'ratedPlayers': 1200,
              'grandmasters': 17,
              'women': 140,
              'juniors': 310,
              'dataMonth': 'December 2026',
              'topRatedPlayerName': 'Carlsen, Magnus',
              'topRatedPlayerRating': 2830,
              'topTenAverage': 2630,
              'newsCount': 3,
              'events': [],
            },
            'news' => {
              'totalCount': 25,
              'pageSize': 24,
              'items': [
                {
                  'title':
                      newsPage == null
                          ? 'Norwegian chess story'
                          : 'Older Norwegian chess story',
                  'path': '/news/42/norwegian-chess-story',
                  'publishedAt': '2026-12-10T12:00:00Z',
                  'roles': ['player', 'event-host'],
                },
              ],
            },
            'memorial' => {
              'launchCount': 1,
              'contributionUrl': 'https://example.com/contribute',
              'players': [
                {
                  'rank': 1,
                  'name': 'Fischer, Robert James',
                  'title': 'GM',
                  'lastFederationCode': 'USA',
                  'federationName': 'United States of America',
                  'peakRating': 2785,
                },
                {
                  'rank': 2,
                  'name': 'Tal, Mikhail',
                  'title': 'GM',
                  'lastFederationCode': 'LAT',
                  'federationName': 'Latvia',
                  'peakRating': 2705,
                },
              ],
            },
            'federations' => {
              'federations': [
                {
                  'code': 'NOR',
                  'name': 'Norway',
                  'slug': 'norway',
                  'rank': 1,
                  'topTenAverage': 2650,
                },
              ],
            },
            'search' => {
              'results': [
                {
                  'fideId': 1503014,
                  'name': 'Magnus Carlsen',
                  'country': 'NOR',
                  'rating': 2840,
                },
              ],
            },
            _ => {'players': [], 'nextCursor': null},
          }),
          200,
        );
      });
      final container = ProviderContainer(
        overrides: [
          rankingsReaderProvider.overrideWithValue(
            RankingsReader(client, rankingsApiBase(inBrowser: false)),
          ),
        ],
      );
      addTearDown(container.dispose);
      openDesktopPaneFromContainer(container, DesktopPane.rankings);
      final tabId = container.read(desktopTabsProvider).active!.id;
      var searches = 0;
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            home: Material(
              child: FTheme(
                data: FThemes.zinc.dark,
                child: Focus(
                  onKeyEvent:
                      (_, event) => handleDesktopShellSearchKeyEvent(
                        event: event,
                        onSearch: () => searches++,
                      ),
                  child: RankingsPane(tabId: tabId),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final previews = calls
          .where((uri) => uri.queryParameters['limit'] == '5')
          .map((uri) => uri.pathSegments.last);
      expect(previews.take(3), [
        for (final list in RankingList.values)
          rankingCategory(list, RankingGroup.open).slug,
      ]);
      expect(
        previews,
        unorderedEquals([
          for (final list in RankingList.values)
            for (final group in RankingGroup.values)
              rankingCategory(list, group).slug,
        ]),
      );
      final search = find.byType(TextField);
      await tester.enterText(search, 'Nor');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      await tester.pumpAndSettle();
      expect(calls.last.queryParameters, {'q': 'Nor'});
      expect(find.text('Magnus Carlsen'), findsOneWidget);
      expect(find.text('Norway'), findsWidgets);
      for (final key in [
        LogicalKeyboardKey.metaLeft,
        LogicalKeyboardKey.controlLeft,
      ]) {
        await tester.sendKeyDownEvent(key);
        await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
        await tester.sendKeyUpEvent(key);
      }
      expect(searches, 2);
      await tester.tap(find.text('Norway').first);
      await tester.pumpAndSettle();
      expect(
        calls.any((url) => url.path == '/api/chess-players/country/NOR'),
        isTrue,
      );
      expect(
        calls.any(
          (url) => url.path == '/api/chess-players/country/NOR/overview',
        ),
        isTrue,
      );
      expect(find.text('Norway chess rankings'), findsOneWidget);
      expect(find.text('1,200'), findsOneWidget);
      expect(find.text('17'), findsOneWidget);
      expect(find.text('FIDE TOP 10 AVERAGE'), findsNothing);
      expect(find.text('Follow players representing Norway'), findsNothing);
      // The country's filters are the category page's: the app's tabs.
      final playerStatus = find.byType(DesktopSegmentedTabs<bool>);
      expect(playerStatus, findsOneWidget);
      expect(
        tester.widget<DesktopSegmentedTabs<bool>>(playerStatus).selected,
        isFalse,
      );
      await showListText('PLAYER');
      await tester.pumpAndSettle();
      expect(find.text('PLAYER').hitTestable(), findsOneWidget);
      expect(
        find.text('How many active rated chess players represent Norway?'),
        findsOneWidget,
      );
      // The title row stays put, so the filters may have scrolled out of
      // the list's cache: scroll back to them.
      await tester.scrollUntilVisible(
        find.text('Blitz'),
        -160,
        scrollable: find.byWidgetPredicate(
          (widget) =>
              widget is Scrollable &&
              widget.axisDirection == AxisDirection.down,
        ),
      );
      final blitz = find.text('Blitz').first;
      await tester.ensureVisible(blitz);
      await tester.pumpAndSettle();
      final beforeSwitch = calls.length;
      expect(
        calls.where((url) => url.query == 'list=blitz').map((url) => url.path),
        unorderedEquals([
          '/api/chess-players/country/NOR',
          '/api/chess-players/country/NOR/overview',
        ]),
      );
      await tester.tap(blitz);
      await tester.pump(const Duration(milliseconds: 250));
      await tester.pumpAndSettle();
      expect(calls, hasLength(beforeSwitch));
      expect(
        container.read(desktopWebLocationProvider),
        '/chess-players/country/norway?list=blitz',
      );

      await tapVisible('News (3)');
      expect(
        container.read(desktopWebLocationProvider),
        '/chess-players/country/norway/news',
      );
      expect(container.read(desktopTabsProvider).active?.id, tabId);
      await showListText('Could not load federation news.');
      expect(find.text('Could not load federation news.'), findsOneWidget);
      expect(find.text('RATING LIST'), findsNothing);
      await tapVisible('Retry');
      await showListText('Norwegian chess story');
      expect(find.text('Norwegian chess story'), findsOneWidget);
      expect(find.text('News connected to Norway'), findsOneWidget);
      expect(find.text('25 stories'), findsOneWidget);
      // Players and News are the title row's tabs.
      expect(find.text('News (25)'), findsOneWidget);
      expect(
        tester
            .widget<DesktopSegmentedTabs<String>>(
              find.byType(DesktopSegmentedTabs<String>),
            )
            .selected,
        'news',
      );

      await tapVisible('Next');
      expect(
        container.read(desktopWebLocationProvider),
        '/chess-players/country/norway/news?page=2',
      );
      await showListText('Could not load federation news.');
      await tapVisible('Retry');
      await showListText('Older Norwegian chess story');
      expect(calls.last.queryParameters, {'page': '2'});
      expect(find.text('Older Norwegian chess story'), findsOneWidget);
      expect(find.text('Next'), findsNothing);
      expect(find.text('Previous'), findsOneWidget);

      await tapVisible('Players (1,200)');
      expect(
        container.read(desktopWebLocationProvider),
        '/chess-players/country/norway?list=blitz',
      );

      for (final (label, path) in [
        ('Browse player rankings', '/chess-players'),
        ('Browse every federation', '/chess-players/countries'),
      ]) {
        await openDesktopWebLocation(Uri.parse('/rankings'), container);
        await tester.pumpAndSettle();
        final browse = find.text(label);
        await tester.ensureVisible(browse);
        await tester.pumpAndSettle();
        await tester.tap(browse);
        await tester.pump(const Duration(milliseconds: 250));
        await tester.pumpAndSettle();
        expect(container.read(desktopWebLocationProvider), path);
      }
      expect(find.text('1 federation'), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'unknown');
      await tester.pumpAndSettle();
      expect(find.text('0 federations'), findsOneWidget);
      expect(find.text('No matching federations.'), findsOneWidget);
      await openDesktopWebLocation(Uri.parse('/memorial'), container);
      await tester.pumpAndSettle();
      expect(find.text('ChessEver Memorial'), findsOneWidget);
      final memorialSearch = find.descendant(
        of: find.byType(DesktopSearchField),
        matching: find.byType(TextField),
      );
      await tester.ensureVisible(memorialSearch);
      await tester.enterText(memorialSearch, 'Latvia 2705');
      await tester.pumpAndSettle();
      expect(find.textContaining('Mikhail Tal'), findsOneWidget);
      expect(find.textContaining('Robert James Fischer'), findsNothing);

      await openDesktopWebLocation(
        Uri.parse('/chess-players/country/norway/news?page=2'),
        container,
      );
      await tester.pumpAndSettle();
      expect(
        container.read(desktopWebLocationProvider),
        '/chess-players/country/norway/news?page=2',
      );
      await showListText('Older Norwegian chess story');
      await tapVisible('Older Norwegian chess story');
      expect(container.read(desktopTabsProvider).active?.kind, TabKind.news);
      expect(
        container.read(desktopWebLocationProvider),
        '/news/42/norwegian-chess-story',
      );
    },
  );
}
