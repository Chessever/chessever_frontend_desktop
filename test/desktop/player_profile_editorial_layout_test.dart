import 'dart:convert';

import 'package:chessever/desktop/news/news_cover.dart';
import 'package:chessever/desktop/rankings/rankings_reader.dart';
import 'package:chessever/desktop/services/desktop_web_location.dart';
import 'package:chessever/desktop/shell/compact_web_layout.dart';
import 'package:chessever/desktop/widgets/desktop_spinner.dart';
import 'package:chessever/desktop/widgets/player_profile_editorial_views.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forui/forui.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  late ProviderContainer container;

  setUp(() {
    container = ProviderContainer();
    addTearDown(container.dispose);
  });

  Future<void> show(WidgetTester tester, Widget child) async {
    await tester.binding.setSurfaceSize(const Size(320, 480));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: WidgetsApp(
          color: const Color(0xFF101010),
          builder:
              (context, _) => FTheme(
                data: FThemes.zinc.dark,
                child: CompactWebLayout(enabled: true, child: child),
              ),
        ),
      ),
    );
  }

  PlayerEditorial feed(int count) => (
    about: null,
    birthYear: null,
    accounts: const <PlayerPublicAccount>[],
    newsCount: count,
    news: List<PlayerNewsGroup>.generate(
      count,
      (i) => (
        latest: (
          title: 'Round ${count - i}',
          path: i == 0 ? '/news/partners/rookreview/7/round' : '/news/$i/round',
          publishedAt: DateTime.utc(2026, 11, 4),
        ),
        description: 'A game from the tournament.',
        imageUrl: i == 0 ? 'https://[' : null,
        articles: const <PlayerNewsArticle>[],
      ),
    ),
  );

  testWidgets('a long feed loads on scroll and opens partner news in the app', (
    tester,
  ) async {
    await show(
      tester,
      PlayerRelatedNewsView(
        playerName: 'Magnus Carlsen',
        editorial: AsyncData(feed(32)),
        onRetry: () {},
      ),
    );
    expect(find.text('RookReview · Nov 4, 2026'), findsOneWidget);
    expect(
      tester.widget<NewsCoverImage>(find.byType(NewsCoverImage).first).url,
      isNull,
    );
    expect(find.byType(NewsCoverImage).evaluate().length, lessThan(32));
    expect(find.text('Round 1'), findsNothing);
    await tester.tap(find.text('Round 32'));
    await tester.pump(const Duration(milliseconds: 250));
    await tester.pumpAndSettle();
    expect(
      container.read(desktopWebLocationProvider),
      '/news/partners/rookreview/7/round',
    );

    final footer = find.text('More ChessEver News');
    await tester.scrollUntilVisible(footer, 360);
    await tester.pumpAndSettle();
    expect(find.text('Round 1').hitTestable(), findsOneWidget);
    expect(tester.getBottomLeft(footer).dy, lessThanOrEqualTo(480 - 128));
    expect(tester.takeException(), isNull);
  });

  testWidgets('loading, retry and no stories are distinct on phones', (
    tester,
  ) async {
    var retries = 0;
    Future<void> state(AsyncValue<PlayerEditorial> value) => show(
      tester,
      PlayerRelatedNewsView(
        playerName: 'A Player',
        editorial: value,
        onRetry: () => retries++,
      ),
    );

    await state(const AsyncLoading());
    expect(find.byType(DesktopSpinner), findsOneWidget);
    expect(find.text('Retry'), findsNothing);
    await state(AsyncError(Exception('Offline'), StackTrace.empty));
    expect(find.text('Could not load player news.'), findsOneWidget);
    await tester.tap(find.text('Retry'));
    await tester.pump(const Duration(milliseconds: 250));
    await tester.pumpAndSettle();
    expect(retries, 1);
    await state(AsyncData(feed(0)));
    expect(find.text('No related news yet.'), findsOneWidget);
    expect(find.text('Retry'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'a narrow phone can still read the biography when news is unavailable',
    (tester) async {
      const label =
          'International Chess Federation player profile and full title history';
      final client = MockClient(
        (_) async => http.Response(
          jsonEncode({
            'birthYear': 1995,
            'about': {
              'summary': [
                'A biography with multiple paragraphs.',
                'Second paragraph.',
              ],
              'achievements': [
                {
                  'year': '2018',
                  'label': 'Awarded the International Master title.',
                },
              ],
              'sources': [
                {'label': label, 'url': 'https://ratings.fide.com'},
              ],
            },
            'news': null,
          }),
          200,
        ),
      );
      addTearDown(client.close);
      final editorial = await RankingsReader(
        client,
        rankingsApiBase(inBrowser: false),
      ).playerEditorial(123);
      await show(
        tester,
        PlayerRelatedNewsView(
          playerName: 'A Player',
          editorial: AsyncData(editorial),
          onRetry: () {},
        ),
      );
      expect(find.text('Retry'), findsOneWidget);
      expect(find.text('No related news yet.'), findsNothing);
      await show(
        tester,
        PlayerBiographyView(
          title: 'International Master',
          birthday: editorial.birthYear?.toString(),
          biography: editorial.about!,
        ),
      );
      expect(find.text('1995'), findsOneWidget);
      expect(
        find.text('2018 · Awarded the International Master title.'),
        findsOneWidget,
      );
      await tester.drag(
        find.byType(SingleChildScrollView),
        const Offset(0, -600),
      );
      await tester.pumpAndSettle();
      expect(find.text(label).hitTestable(), findsOneWidget);
      expect(
        tester.getBottomLeft(find.text(label)).dy,
        lessThanOrEqualTo(480 - 128),
      );
      expect(tester.takeException(), isNull);
    },
  );
}
