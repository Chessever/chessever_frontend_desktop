import 'dart:convert';

import 'package:chessever/desktop/news/news_cover.dart';
import 'package:chessever/desktop/rankings/rankings_reader.dart';
import 'package:chessever/desktop/services/desktop_web_location.dart';
import 'package:chessever/desktop/widgets/player_profile_editorial_views.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forui/forui.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  test(
    'only published profile destinations and readable news appear',
    () async {
      final client = MockClient((request) async {
        expect(
          request.url.path,
          '/_rankings/api/chess-players/player/1503014/editorial',
        );
        return http.Response.bytes(
          utf8.encode(
            jsonEncode({
              'birthYear': 1990,
              'accounts': [
                for (final (provider, label, url) in [
                  (
                    'fide',
                    'FIDE · 1503014',
                    'https://ratings.fide.com/profile/1503014',
                  ),
                  (
                    'fide',
                    'Other profile',
                    'https://ratings.fide.com/profile/1',
                  ),
                  ('lichess', 'Lichess', 'https://lichess.org/@/Example'),
                  ('lichess', 'Duplicate', 'https://lichess.org/@/Example'),
                  (
                    'chesscom',
                    'Account one',
                    'https://www.chess.com/member/first',
                  ),
                  (
                    'chesscom',
                    'Account two',
                    'https://www.chess.com/member/second',
                  ),
                  ('youtube', 'YouTube', 'https://www.youtube.com/@example'),
                  (
                    'youtube',
                    'Wrong host',
                    'https://youtube.com.example.com/@example',
                  ),
                  ('x', 'Insecure', 'http://x.com/example'),
                  ('x', 'Credentials', 'https://other@x.com/example'),
                  ('other', 'Unsupported', 'https://example.com'),
                ])
                  {'provider': provider, 'label': label, 'url': url},
                null,
              ],
              'news': {
                'totalCount': 3,
                'items': [
                  {
                    'path': '/news/42/first',
                    'title': 'First',
                    'articles': [
                      {
                        'path': '/news/partners/rookreview/12/second',
                        'title': 'Partner',
                      },
                      {'path': '/auxnews/1/old', 'title': 'Archived'},
                      {
                        'path': '//example.com/news/2/third',
                        'title': 'External',
                      },
                      {'path': '/news', 'title': 'Listing'},
                    ],
                  },
                  {'path': '/auxnews/1/old', 'title': 'Archived'},
                  {'path': '/chess-players', 'title': 'Unrelated'},
                ],
              },
            }),
          ),
          200,
        );
      });
      addTearDown(client.close);
      final profile = await RankingsReader(
        client,
        rankingsApiBase(inBrowser: true),
      ).playerEditorial(1503014);
      expect(profile.birthYear, 1990);
      expect(profile.accounts.map((a) => a.label), [
        'FIDE · 1503014',
        'Lichess',
        'Account one',
        'Account two',
        'YouTube',
      ]);
      expect(profile.newsCount, 1);
      expect(profile.news!.single.articles.single.title, 'Partner');
    },
  );

  test('an empty publication has no guessed accounts, news or year', () async {
    final client = MockClient(
      (_) async => http.Response(
        '{"birthYear":9999,"news":{"items":[],"totalCount":0}}',
        200,
      ),
    );
    addTearDown(client.close);
    final profile = await RankingsReader(
      client,
      rankingsApiBase(inBrowser: false),
    ).playerEditorial(1);
    expect(profile.birthYear, isNull);
    expect(profile.accounts, isEmpty);
    expect(profile.news, isEmpty);
    expect(profile.about, isNull);
  });

  testWidgets('biography and grouped news use the requested FIDE profile', (
    tester,
  ) async {
    final client = MockClient((request) async {
      expect(request.url.path, '/api/chess-players/player/15600572/editorial');
      return http.Response(
        jsonEncode({
          'about': {
            'summary': ['A reviewed player biography.'],
            'achievements': [
              {'year': '2022', 'label': 'Represented Jersey.'},
            ],
            'sources': [
              {
                'label': 'FIDE profile',
                'url': 'https://ratings.fide.com/profile/15600572',
              },
            ],
          },
          'news': {
            'totalCount': 2,
            'items': [
              {
                'title': 'Latest profile story',
                'path': '/news/42/latest-profile-story',
                'description': 'News from the same verified player profile.',
                'articles': [
                  {
                    'title': 'Latest profile story',
                    'path': '/news/42/latest-profile-story',
                  },
                  {
                    'title': 'Earlier profile story',
                    'path': '/news/41/earlier-profile-story',
                  },
                ],
              },
              {
                'title': 'Another profile story',
                'path': '/news/40/another-profile-story',
                'description': 'A separate news group.',
                'articles': [],
              },
            ],
          },
        }),
        200,
      );
    });
    addTearDown(client.close);
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final editorial = await RankingsReader(
      client,
      rankingsApiBase(inBrowser: false),
    ).playerEditorial(15600572);

    Future<void> show(Widget child) => tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: WidgetsApp(
          color: const Color(0xFF101010),
          builder:
              (context, _) => FTheme(data: FThemes.zinc.dark, child: child),
        ),
      ),
    );

    await show(
      PlayerBiographyView(
        biography: editorial.about!,
        title: 'WCM',
        birthday: null,
      ),
    );
    expect(find.text('A reviewed player biography.'), findsOneWidget);
    expect(find.text('2022 · Represented Jersey.'), findsOneWidget);
    expect(find.text('FIDE profile'), findsOneWidget);

    await show(
      PlayerRelatedNewsView(
        playerName: 'Tallulah Roberts',
        editorial: AsyncData(editorial),
        onRetry: () {},
      ),
    );
    expect(find.text('News about Tallulah Roberts'), findsOneWidget);
    final covers = find.byType(NewsCoverImage);
    expect(covers, findsNWidgets(2));
    Rect firstCover() => tester.getRect(covers.first);
    Rect secondCover() => tester.getRect(covers.last);

    expect(firstCover().top, secondCover().top);
    expect(secondCover().left, greaterThanOrEqualTo(firstCover().right));
    expect(firstCover().width / firstCover().height, closeTo(16 / 9, .01));

    await tester.binding.setSurfaceSize(const Size(560, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpAndSettle();
    expect(firstCover().left, secondCover().left);
    expect(secondCover().top, greaterThan(firstCover().bottom));
    expect(tester.takeException(), isNull);

    await tester.binding.setSurfaceSize(const Size(800, 600));
    await tester.pumpAndSettle();
    expect(find.text('Earlier profile story').hitTestable(), findsNothing);
    await tester.tap(find.text('Show all 2 articles'));
    await tester.pump(const Duration(milliseconds: 250));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Earlier profile story'));
    await tester.pump(const Duration(milliseconds: 250));
    await tester.pumpAndSettle();
    expect(
      container.read(desktopWebLocationProvider),
      '/news/41/earlier-profile-story',
    );
  });
}
