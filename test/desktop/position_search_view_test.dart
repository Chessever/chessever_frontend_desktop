import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:chessever/desktop/auth/web_account.dart';
import 'package:chessever/desktop/panes/desktop_site_page_pane.dart';
import 'package:chessever/desktop/position_search/position_search_data.dart';
import 'package:chessever/desktop/position_search/position_search_location.dart';
import 'package:chessever/desktop/services/desktop_web_location.dart';
import 'package:chessever/desktop/services/desktop_web_navigation.dart';
import 'package:chessever/desktop/state/active_board_game.dart';
import 'package:chessever/desktop/state/desktop_tabs.dart';
import 'package:chessever/desktop/widgets/repertoire/repertoire_ui.dart';
import 'package:chessever/l10n/app_localizations.dart';
import 'package:chessever/providers/board_settings_provider_new.dart';
import 'package:chessever/repository/supabase/game/game_repository.dart';
import 'package:chessever/repository/supabase/game/games.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'support/phone_screenshots.dart';

class _OfflineGames extends Fake implements GameRepository {
  final requests = <String>[];

  @override
  Future<Games> getGameByAnyId(String id) async {
    requests.add(id);
    throw StateError('Game unavailable in test');
  }
}

class _BoardSettings extends BoardSettingsNotifierNew {
  @override
  Future<BoardSettingsNew> build() async => const BoardSettingsNew();
}

const _fen = '3r2k1/pb3ppp/1p2p1n1/1Pp1P1q1/8/P1Q1PPP1/1B1RB2P/6K1 w - - 0 1';
const _other = 'rnbqkbnr/pppppppp/8/8/4P3/8/PPPP1PPP/RNBQKBNR b KQkq e3 0 1';
const _names = [
  'Magnus Carlsen',
  'Hikaru Nakamura',
  'Fabiano Caruana',
  'Wesley So',
  'Alireza Firouzja',
  'Arjun Erigaisi',
  'Anish Giri',
  'Vincent Keymer',
  'Nihal Sarin',
  'Levon Aronian',
];

// Sample results for layout and paging tests, independent of live games.
http.Response _page(List<int> ids, {bool more = false}) => http.Response.bytes(
  utf8.encode(
    jsonEncode({
      'games': [
        for (final i in ids)
          {
            'id': 'game-$i',
            'white': _names[i * 2],
            'black': _names[i * 2 + 1],
            'whiteTitle': 'GM',
            'blackTitle': 'GM',
            'whiteElo': 2830 - i * 21,
            'blackElo': 2800 - i * 18,
            'result': ['W', 'D', 'B'][i % 3],
            'event':
                ['Winter Invitational', 'Masters Open', 'City Rapid'][i % 3],
            'date': '2026-12-${14 - i}T15:00:00Z',
          },
      ],
      'hasMore': more,
    }),
  ),
  200,
);

Future<ProviderContainer> _show(
  WidgetTester tester,
  MockClient client, {
  String fen = _fen,
  GameRepository? games,
  Size size = const Size(390, 720),
}) async {
  if (Platform.environment['PHONE_SHOTS_DIR'] != null) {
    await tester.runAsync(loadPhoneFonts);
  }
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final c = ProviderContainer(
    overrides: [
      webVisitorProvider.overrideWithValue(true),
      if (games != null) gameRepositoryProvider.overrideWithValue(games),
      boardSettingsProviderNew.overrideWith(_BoardSettings.new),
      positionSearchClientProvider.overrideWithValue(client),
    ],
  );
  addTearDown(client.close);
  addTearDown(c.dispose);
  await openDesktopWebLocation(
    positionSearchUri(fen, referral: 'rookreview'),
    c,
  );
  final id = c.read(desktopTabsProvider).activeId!;
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: c,
      child: WidgetsApp(
        debugShowCheckedModeBanner: false,
        color: kBackgroundColor,
        textStyle: const TextStyle(fontFamily: 'Geist', color: kWhiteColor),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        pageRouteBuilder:
            <T>(settings, builder) => PageRouteBuilder<T>(
              settings: settings,
              pageBuilder: (context, _, _) => builder(context),
            ),
        home: RepaintBoundary(
          key: phoneShotKey,
          child: ColoredBox(
            color: kBackgroundColor,
            child: DesktopSitePagePane(tabId: id),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return c;
}

Future<void> _tap(WidgetTester tester, String text) async {
  final target = find.text(text);
  await tester.scrollUntilVisible(
    target,
    180,
    scrollable: find.byType(Scrollable).first,
  );
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pump(const Duration(milliseconds: 320));
  await tester.pumpAndSettle();
}

void main() {
  test(
    'production opens search directly and can fall back on a blocked read',
    () async {
      for (final host in [
        'https://app.chessever.com/',
        'https://chessever.com/',
        'https://chessever.com/webapp/',
      ]) {
        final requests = <Uri>[];
        final client = MockClient((request) async {
          requests.add(request.url);
          if (requests.length == 1) throw http.ClientException('Cross origin');
          return _page([0]);
        });
        final result = await fetchPositionMatches(
          client,
          _fen,
          3,
          document: Uri.parse(host),
        );
        expect(result.games.single.id, 'game-0');
        expect(requests.map((u) => u.origin + u.path), [
          'https://chessever.com/api/games/search',
          '${host}_rankings/api/games/search',
        ]);
        for (final url in requests) {
          expect(url.queryParameters, {'fen': _fen, 'page': '3'});
        }
      }
    },
  );

  test('preview hosts only use their own binding', () async {
    final requests = <Uri>[];
    final client = MockClient((request) async {
      requests.add(request.url);
      return _page([]);
    });
    await fetchPositionMatches(
      client,
      _fen,
      0,
      document: Uri.parse('https://preview.example/'),
    );
    expect(requests.single.host, 'preview.example');
    expect(requests.single.path, '/_rankings/api/games/search');
  });

  final shots = Platform.environment['PHONE_SHOTS_DIR'];
  for (final size in [
    const Size(320, 510),
    const Size(390, 710),
    const Size(1240, 860),
    if (shots != null) const Size(390, 1190),
  ]) {
    testWidgets('visitor sees results and opens the analysis board at $size', (
      tester,
    ) async {
      final requests = <Uri>[];
      final c = await _show(
        tester,
        MockClient((r) async {
          requests.add(r.url);
          return _page([0, 1, 2, 3], more: true);
        }),
        size: size,
      );
      expect(requests.single.queryParameters, {'fen': _fen, 'page': '0'});
      expect(requests.single.path, '/api/games/search');
      expect(find.text('White to move'), findsOneWidget);
      expect(
        tester.widget<RepertoireBoard>(find.byType(RepertoireBoard)).fen,
        _fen,
      );
      expect(find.text('1–0'), findsWidgets);
      expect(tester.takeException(), isNull);
      if (shots != null) {
        // The chessground piece atlas decodes on the engine thread.
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 250)),
        );
        await tester.pump();
        await capturePhoneShot(
          tester,
          shots,
          'search-${size.height == 1190 ? 'full' : size.width.toInt()}',
        );
      }
      await _tap(tester, 'Open in analysis');
      expect(c.read(desktopTabsProvider).active?.kind, TabKind.board);
      expect(
        c
            .read(boardTabGameArgsByTabIdProvider)[c
                .read(desktopTabsProvider)
                .activeId]
            ?.initialFen,
        _fen,
      );
    });
  }
  testWidgets(
    'invalid FEN is editable, example opens a real query and retries without losing the board',
    (tester) async {
      int requests = 0;
      final c = await _show(
        tester,
        MockClient(
          (_) async => ++requests == 1 ? http.Response('', 429) : _page([]),
        ),
        fen: 'invalid',
      );
      expect(requests, 0);
      expect(find.byType(RepertoireBoard), findsNothing);
      expect(find.textContaining('Enter a valid FEN'), findsOneWidget);
      await _tap(tester, 'Try example');
      expect(find.byType(RepertoireBoard), findsOneWidget);
      expect(Uri.parse(c.read(desktopWebLocationProvider)).queryParameters, {
        'fen': _fen,
        'referral': 'rookreview',
      });
      await _tap(tester, 'Retry');
      expect(requests, 2);
      expect(find.textContaining('No matching games'), findsOneWidget);
    },
  );
  testWidgets('a temporary upstream failure retries the same search once', (
    tester,
  ) async {
    final urls = <Uri>[];
    await _show(
      tester,
      MockClient((r) async {
        urls.add(r.url);
        return urls.length == 1 ? http.Response('', 502) : _page([0]);
      }),
    );
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(urls, [urls.first, urls.first]);
    expect(find.text('1–0'), findsOneWidget);
    expect(find.text('Retry'), findsNothing);
  });

  testWidgets('slow responses can finish and timeout leaves a retry', (
    tester,
  ) async {
    var requests = 0;
    final pending = Completer<http.Response>();
    await _show(
      tester,
      MockClient((_) async {
        requests++;
        return pending.future;
      }),
    );
    await tester.pump(const Duration(seconds: 14));
    expect(find.text('Finding games…'), findsOneWidget);
    await tester.pump(const Duration(seconds: 7));
    expect(find.text('Position search timed out.'), findsOneWidget);
    expect(find.text('Retry'), findsOneWidget);
    pending.complete(_page([0]));
    await tester.pumpAndSettle();
    expect(requests, 1);
    expect(find.text('1–0'), findsNothing);
  });

  testWidgets(
    'paging keeps earlier matches on error and removes repeated IDs',
    (tester) async {
      final pages = <String>[];
      await _show(
        tester,
        MockClient((r) async {
          pages.add(r.url.queryParameters['page']!);
          if (pages.length == 2 || pages.length == 3) {
            return http.Response('', 503);
          }
          return pages.length == 1 ? _page([0], more: true) : _page([0, 1]);
        }),
      );
      await _tap(tester, 'Load more games');
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      expect(find.text('1–0'), findsOneWidget);
      await _tap(tester, 'Retry');
      expect(pages, ['0', '1', '1', '1']);
      expect(find.text('1–0'), findsOneWidget);
      expect(find.text('½–½'), findsOneWidget);
      expect(find.text('Load more games'), findsNothing);
    },
  );
  testWidgets('tapping the same result again retries a failed game link', (
    tester,
  ) async {
    final games = _OfflineGames();
    final c = await _show(
      tester,
      MockClient((_) async => _page([0])),
      games: games,
    );
    await _tap(tester, '1–0');
    await _tap(tester, '1–0');
    expect(games.requests, ['game-0', 'game-0']);
    expect(c.read(desktopTabsProvider).active?.kind, TabKind.sitePage);
    expect(find.text('Matching games'), findsOneWidget);
  });

  testWidgets('editing a shared query supersedes a late reply', (tester) async {
    final first = Completer<http.Response>();
    final c = await _show(
      tester,
      MockClient(
        (r) async =>
            r.url.queryParameters['fen'] == _fen ? first.future : _page([2]),
      ),
    );
    await _tap(tester, 'Edit FEN');
    await tester.enterText(find.byType(EditableText), _other);
    await _tap(tester, 'Search games');
    expect(find.text('Black to move'), findsOneWidget);
    expect(
      Uri.parse(c.read(desktopWebLocationProvider)).queryParameters['fen'],
      _other,
    );
    first.complete(_page([0]));
    await tester.pumpAndSettle();
    expect(find.text('0–1'), findsOneWidget);
    expect(find.text('1–0'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
