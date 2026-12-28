import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:chessever/desktop/auth/web_sign_in_preview_gate.dart';
import 'package:chessever/desktop/events/event_news.dart';
import 'package:chessever/desktop/news/article_event_links.dart';
import 'package:chessever/desktop/news/news_models.dart';
import 'package:chessever/desktop/news/news_providers.dart';
import 'package:chessever/desktop/news/news_repository.dart';
import 'package:chessever/desktop/panes/desktop_news_pane.dart';
import 'package:chessever/desktop/services/desktop_web_location.dart';
import 'package:chessever/desktop/services/desktop_web_navigation.dart';
import 'package:chessever/desktop/services/public_website_api.dart';
import 'package:chessever/desktop/shell/compact_web_layout.dart';
import 'package:chessever/desktop/state/desktop_page_title.dart';
import 'package:chessever/desktop/state/desktop_tabs.dart';
import 'package:chessever/l10n/app_localizations.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'support/phone_screenshots.dart';

const _article = '/news/405/round-1-pairings-set-for-the-2026-chess-olympiad';
const _event = '/events/46th-chess-olympiad-2026';
const _title = '46th Chess Olympiad 2026';
const _body =
    'The first round pairings are available for the Open and Women’s sections.';

http.Response _response(List<Object> events) =>
    http.Response.bytes(utf8.encode(jsonEncode({'events': events})), 200);

ProviderContainer _container(MockClient client) {
  final container = ProviderContainer(
    overrides: [
      articleEventClientProvider.overrideWithValue(client),
      desktopNewsArticleLoaderProvider.overrideWithValue(
        (link) async => FeedNews(
          id: link.id!,
          publisher: link.publisher,
          title: 'Round 1 pairings set for the 2026 Chess Olympiad',
          content: _body,
          summary: '',
          publishedAt: DateTime.utc(2026, 9, 15),
          webUrl: 'https://chessever.com$_article',
        ),
      ),
      desktopNewsCatalogFactoryProvider.overrideWithValue(
        () => NewsCatalogRepository(
          fetchOwn: (_, _) async => const [],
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
  );
  addTearDown(client.close);
  addTearDown(container.dispose);
  return container;
}

Future<void> _show(
  WidgetTester tester,
  ProviderContainer container,
  Size size, {
  Widget? child,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: WidgetsApp(
        debugShowCheckedModeBanner: false,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        color: kBackgroundColor,
        textStyle: const TextStyle(fontFamily: 'Geist', color: kWhiteColor),
        pageRouteBuilder:
            <T>(settings, builder) => PageRouteBuilder<T>(
              settings: settings,
              pageBuilder: (context, _, _) => builder(context),
            ),
        home: RepaintBoundary(
          key: phoneShotKey,
          child: ColoredBox(
            color: kBackgroundColor,
            child: CompactWebLayout(
              enabled: true,
              child:
                  child ??
                  DesktopNewsPane(
                    tabId: container.read(desktopTabsProvider).activeId!,
                  ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  test(
    'News page title follows the selected article and resets on return',
    () async {
      final container = _container(MockClient((_) async => _response([])));
      container.read(desktopTabsProvider.notifier).open(TabKind.news);
      final title = container.listen(desktopPageTitleProvider, (_, _) {});
      expect(title.read(), 'News');

      final selection = container.read(
        desktopNewsSelectedArticleIdProvider.notifier,
      );
      selection.state = '405';
      expect(title.read(), 'News');
      await container.read(desktopNewsArticleProvider('405').future);
      expect(title.read(), 'Round 1 pairings set for the 2026 Chess Olympiad');

      selection.state = null;
      expect(title.read(), 'News');
    },
  );

  test('article lookup stays on the app origin at each browser mount', () {
    const path = '/api/news/858/events';
    for (final origin in [
      'https://app.chessever.com',
      'https://chessever.com/webapp',
      'https://chessever.com',
    ]) {
      final base = Uri.parse('$origin/index.html');
      expect(
        publicWebsiteApi(path, document: base).toString(),
        '$origin/_rankings$path',
      );
    }
    expect(
      publicWebsiteApi(path, document: Uri.parse('file:///local/')).toString(),
      'https://chessever.com$path',
    );
  });
  test(
    'only first-party articles read events and only canonical event roots survive',
    () async {
      final requests = <Uri>[];
      final container = _container(
        MockClient((request) async {
          requests.add(request.url);
          return _response([
            {'title': _title, 'href': _event},
            {'title': 'Duplicate', 'href': _event},
            {'title': 'Open', 'href': '/events/cup~hub-2'},
            {'title': ' ', 'href': '/events/empty'},
            for (final path in [
              '/events/chesscom',
              '/events/cup/about',
              '/events/cup?tab=games',
              '/events/cup#test',
              '/events/%2e%2e',
              '/events/../play',
              '/play',
              'https://other.invalid/events/other',
              '//other.invalid/events/other',
            ])
              {'title': 'Invalid', 'href': path},
          ]);
        }),
      );
      for (final key in [
        'rookreview:405',
        'auxnews:405',
        'unknown:405',
        '-1',
      ]) {
        expect(
          await container.read(articleEventLinksProvider(key).future),
          isEmpty,
        );
      }
      expect(requests, isEmpty);
      final events = await container.read(
        articleEventLinksProvider('405').future,
      );
      expect(
        requests.single.toString(),
        'https://chessever.com/api/news/405/events',
      );
      expect(events.map((e) => e.title), [_title, 'Open']);
      expect(
        events.last.uri.toString(),
        'https://chessever.com/events/cup~hub-2',
      );
    },
  );

  test('signed-out tournament links stay on the current web app mount', () {
    final target = Uri.https('chessever.com', _event);
    final app = Uri.https('app.chessever.com', _article);
    expect(
      publicArticleEventDestination(target, app, '/'),
      Uri.https('app.chessever.com', _event),
    );
    expect(
      publicArticleEventDestination(
        target,
        Uri.https('chessever.com', '/webapp$_article'),
        '/webapp/',
      ),
      Uri.https('chessever.com', '/webapp$_event'),
    );
    for (final other in [
      Uri.https('other.invalid', _event),
      Uri.https('chessever.com', '/play'),
      Uri.parse('https://chessever.com$_event?edition=old'),
      Uri.http('chessever.com', _event),
    ]) {
      expect(publicArticleEventDestination(other, app, '/'), isNull);
    }
  });

  for (final width in [390.0, 1280.0]) {
    testWidgets(
      'event news → article → tournament and browser history at ${width}px',
      (tester) async {
        final shots = Platform.environment['PHONE_SHOTS_DIR'];
        if (shots != null) await tester.runAsync(loadPhoneFonts);
        final response = Completer<http.Response>();
        var requests = 0;
        final container = _container(
          MockClient((_) {
            requests++;
            return response.future;
          }),
        );
        container.read(desktopTabsProvider.notifier).showHome();
        expect(
          await openDesktopWebLocation(Uri.parse('$_event/news'), container),
          isTrue,
        );
        final backToEvent = captureDesktopWebPage(container);
        await _show(
          tester,
          container,
          Size(width, 818),
          child: EventNewsView(
            entries: const [
              {'title': 'Round 1 pairings', 'href': _article},
            ],
            partnerUnavailable: false,
            onRetry: () {},
          ),
        );
        await tester.tap(find.text('Round 1 pairings'));
        await tester.pump(const Duration(milliseconds: 250));
        await tester.pumpAndSettle();
        expect(container.read(desktopWebLocationProvider), _article);
        await _show(tester, container, Size(width, 818));
        expect(find.textContaining(_body), findsOneWidget);
        expect(find.text(_title), findsNothing);
        final backToArticle = captureDesktopWebPage(container);
        response.complete(
          _response([
            {'title': _title, 'href': _event},
          ]),
        );
        await tester.pumpAndSettle();
        expect(find.text(_title).hitTestable(), findsOneWidget);
        expect(requests, 1);
        if (shots != null && width == 390) {
          await capturePhoneShot(tester, shots, 'article-tournament');
        }
        await tester.tap(find.text(_title));
        await tester.pump(const Duration(milliseconds: 250));
        await tester.pumpAndSettle();
        expect(container.read(desktopWebLocationProvider), _event);
        final forwardToEvent = captureDesktopWebPage(container);
        backToArticle();
        expect(container.read(desktopWebLocationProvider), _article);
        backToEvent();
        expect(container.read(desktopWebLocationProvider), '$_event/news');
        backToArticle();
        forwardToEvent();
        expect(container.read(desktopWebLocationProvider), _event);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('an unavailable lookup can retry without hiding the article', (
    tester,
  ) async {
    var calls = 0;
    final container = _container(
      MockClient(
        (_) async => ++calls == 1 ? http.Response('', 503) : _response([]),
      ),
    );
    await openDesktopAttachment(
      Uri.https('chessever.com', _article),
      container,
    );
    await _show(tester, container, const Size(320, 640));
    expect(find.textContaining(_body), findsOneWidget);
    await tester.tap(find.text('Retry tournament links'));
    await tester.pump(const Duration(milliseconds: 250));
    await tester.pumpAndSettle();
    expect(calls, 2);
    expect(find.text('Retry tournament links'), findsNothing);
    expect(find.textContaining(_body), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
