import 'dart:convert';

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
import 'package:chessever/desktop/state/desktop_tabs.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forui/forui.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('Rankings follows Events and preserves existing shortcuts', () {
    final visible = desktopMainRoutes.where((route) => route.showInSidebar);
    expect(
      visible.map((route) => route.pane).toList().sublist(visible.length - 2),
      [DesktopPane.events, DesktopPane.rankings],
    );
    expect(desktopMainRouteShortcutNumber(DesktopPane.events), 7);
    expect(desktopMainRouteShortcutNumber(DesktopPane.rankings), 8);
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

  testWidgets(
    'pagination retains rows on failure, resets on filter change, and opens a profile',
    (tester) async {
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
              {'fideid': id, 'name': 'Player $id', 'rating': 2800 - id},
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
          child: FTheme(
            data: FThemes.zinc.dark,
            child: Directionality(
              textDirection: TextDirection.ltr,
              child: RankingsPane(tabId: tabId),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Player 1'), findsOneWidget);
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
    'the hub searches both directories and preserves global search shortcuts',
    (tester) async {
      final calls = <Uri>[];
      final client = MockClient((request) async {
        calls.add(request.url);
        return http.Response(
          jsonEncode(switch (request.url.pathSegments[2]) {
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
      expect(
        calls.where((uri) => uri.queryParameters['limit'] == '3'),
        hasLength(3),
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
      expect(calls.last.path, '/api/chess-players/country/NOR');
      await tester.tap(find.text('Blitz').first);
      await tester.pump(const Duration(milliseconds: 250));
      await tester.pumpAndSettle();
      expect(calls.last.queryParameters, {'list': 'blitz'});
      expect(
        container.read(desktopWebLocationProvider),
        '/chess-players/country/norway?list=blitz',
      );
    },
  );
}
