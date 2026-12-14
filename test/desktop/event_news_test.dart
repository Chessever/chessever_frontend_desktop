import 'dart:io';

import 'package:chessever/desktop/events/desktop_events.dart';
import 'package:chessever/desktop/events/desktop_events_panes.dart';
import 'package:chessever/desktop/news/news_cover.dart';
import 'package:chessever/desktop/services/desktop_web_location.dart';
import 'package:chessever/desktop/shell/compact_web_layout.dart';
import 'package:chessever/desktop/shell/phone_web_home.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'support/phone_screenshots.dart';

const _headlines = [
  'Carlsen leads the field at the Winter Invitational',
  'Nakamura joins the Masters lineup',
  'Four rising stars confirmed for the Challengers',
  'Winter Invitational announces its playing schedule',
];

Future<ProviderContainer> _event(
  WidgetTester tester,
  Size size, {
  bool failOnce = false,
}) async {
  await tester.binding.setSurfaceSize(size);
  addTearDown(() => tester.binding.setSurfaceSize(null));
  var attempts = 0;
  final container = ProviderContainer(
    overrides: [
      eventDetailsProvider.overrideWith((_, request) async {
        final partial = failOnce && ++attempts == 1;
        return EventDetails({
          'card': {
            'slug': 'invitational',
            'title': 'Winter Invitational',
            'location': 'London, England',
            'state': 'upcoming',
          },
          'sections': [
            'about',
            'games',
            'players',
            'results',
            'schedule',
            'news',
          ],
          'initialSection': 'about',
          'partnerNewsUnavailable': partial,
          'entries': [
            {
              'title': _headlines.first,
              'href': '/news/1/field',
              'group': 'news',
            },
            if (!partial)
              for (var i = 1; i < _headlines.length; i++)
                {
                  'title': _headlines[i],
                  'href': '/news/partners/rookreview/$i/invitational',
                  'publishedAt': '2026-12-1${4 - i}T12:00:00Z',
                  'group': 'news',
                },
            {
              'title': 'Archived section',
              'href': '/auxnews/2/example',
              'group': 'news',
            },
            {
              'title': 'Unrelated',
              'href': 'https://example.org/news/1/story',
              'group': 'news',
            },
          ],
        });
      }),
    ],
  );
  addTearDown(container.dispose);
  final id = openEventLocation(
    container,
    parseEventLocation(Uri.parse('/events/invitational/news'))!,
  );
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: RepaintBoundary(
        key: phoneShotKey,
        child: WidgetsApp(
          color: kBackgroundColor,
          debugShowCheckedModeBanner: false,
          textStyle: const TextStyle(fontFamily: 'Geist', color: kWhiteColor),
          builder:
              (context, _) => CompactWebLayout(
                enabled: true,
                child: ColoredBox(
                  color: kBackgroundColor,
                  child: Column(
                    children: [
                      Expanded(child: DesktopEventDetailPane(tabId: id)),
                      if (isCompactWebViewport(size))
                        PhoneDock(
                          section: PhoneDockSection.events,
                          onHome: () {},
                          onEvents: () {},
                          onProfile: () {},
                          onBotvinnik: () {},
                        ),
                    ],
                  ),
                ),
              ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return container;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadPhoneFonts);
  final shots = Platform.environment['PHONE_SHOTS_DIR'];
  for (final size in [
    const Size(320, 568),
    const Size(390, 664),
    if (shots != null) const Size(390, 1350),
    const Size(1280, 900),
  ]) {
    testWidgets('event news shows attributed partner coverage at $size', (
      tester,
    ) async {
      final container = await _event(tester, size);
      expect(tester.takeException(), isNull);
      expect(find.text('ChessEver News'), findsOneWidget);
      expect(find.text('RookReview'), findsNWidgets(3));
      expect(find.text('Unrelated'), findsNothing);
      expect(find.text('Archived section'), findsNothing);
      expect(find.byType(NewsCoverImage), findsNothing);
      expect(find.text('Retry'), findsNothing);
      if (shots != null) {
        await capturePhoneShot(
          tester,
          shots,
          'event-${size.height == 1350 ? 'full' : size.width.toInt()}-news',
        );
      }
      await tester.ensureVisible(find.text(_headlines.last));
      await tester.pumpAndSettle();
      expect(find.text(_headlines.last).hitTestable(), findsOneWidget);
      await tester.ensureVisible(find.text(_headlines[1]));
      await tester.tap(find.text(_headlines[1]));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();
      expect(
        container.read(desktopWebLocationProvider),
        '/news/partners/rookreview/1/invitational',
      );
    });
  }
  testWidgets(
    'unavailable partners leave the main story readable and retryable',
    (tester) async {
      await _event(tester, const Size(390, 664), failOnce: true);
      expect(find.text('ChessEver News'), findsOneWidget);
      expect(find.text('RookReview'), findsNothing);
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(find.text('Retry'), findsNothing);
      expect(find.text('RookReview'), findsNWidgets(3));
      expect(tester.takeException(), isNull);
    },
  );
}
