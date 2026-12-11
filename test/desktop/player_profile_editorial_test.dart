import 'dart:convert';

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
            'totalCount': 1,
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
    expect(find.text('Earlier profile story').hitTestable(), findsNothing);
    await tester.tap(find.text('Show all 2 articles'));
    await tester.pump(const Duration(milliseconds: 250));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Earlier profile story'));
    await tester.pump(const Duration(milliseconds: 250));
    await tester.pumpAndSettle();
    expect(container.read(desktopWebLocationProvider), '/app/news/41');
  });
}
