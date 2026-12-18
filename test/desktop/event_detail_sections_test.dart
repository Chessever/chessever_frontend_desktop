import 'package:chessever/desktop/events/desktop_events.dart';
import 'package:chessever/desktop/events/desktop_events_panes.dart';
import 'package:chessever/desktop/state/desktop_tabs.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forui/forui.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

EventDetails _details({
  String slug = 'sitges-2026',
  String state = 'upcoming',
  String? tour = 'open',
  List<String> sections = const [
    'about',
    'games',
    'players',
    'results',
    'schedule',
  ],
  List<String>? coverage,
  List<Map<String, dynamic>> rounds = const [],
  bool forVisitor = true,
}) => EventDetails(forVisitor: forVisitor, {
  'card': {'slug': slug, 'title': 'Sitges', 'state': state},
  'sections': sections,
  'initialSection': 'about',
  'tour': tour,
  'edition': '2026',
  'rounds': rounds,
  if (coverage != null) 'coverage': coverage,
});

EventLocation _at(String path) => parseEventLocation(Uri.parse(path))!;

void main() {
  setUp(resetEventStandingsMemory);

  group('Results tab', () {
    test('/results opens the standings when the event has them', () {
      final event = _details(
        rounds: [
          {'id': 'r1'},
        ],
      );
      final location = _at('/events/sitges-2026/results');
      expect(location.section, EventSection.results);
      final section = event.sectionFor(location);
      expect(section, EventSection.players);
      expect(event.activeTab(location, section), 'standings');
    });

    test('/results stays Results for an event without standings', () {
      final event = _details(
        tour: null,
        state: 'past',
        sections: ['about', 'players', 'results'],
      );
      final location = _at('/events/sitges-2026/results');
      final section = event.sectionFor(location);
      expect(section, EventSection.results);
      expect(event.activeTab(location, section), 'results');
    });
  });

  group('Signed-in readers and the native app keep the old rules', () {
    test('/results stays Results and standings are not remembered', () {
      final games = _details(
        coverage: ['standings', 'players'],
        forVisitor: false,
      );
      expect(games.hasStandings, isTrue);
      final players = _details(forVisitor: false);
      expect(players.hasStandings, isFalse);
      final results = _details(
        rounds: [
          {'id': 'r1'},
        ],
        forVisitor: false,
      );
      final location = _at('/events/sitges-2026/results');
      expect(results.sectionFor(location), EventSection.results);
    });
  });

  group('Standings stay put across sections', () {
    test('a section without rounds keeps standings seen on Games', () {
      final games = _details(coverage: ['standings', 'players']);
      expect(games.hasStandings, isTrue);
      // The Players and Schedule responses carry neither coverage nor rounds.
      final players = _details();
      expect(players.hasStandings, isTrue);
      final location = _at('/events/sitges-2026/players');
      expect(
        players.activeTab(location, players.sectionFor(location)),
        'standings',
      );
      expect(players.showTab('players', EventSection.schedule), isFalse);
    });

    test('another tour or event does not inherit them', () {
      expect(_details(coverage: ['standings']).hasStandings, isTrue);
      expect(_details(tour: 'women').hasStandings, isFalse);
      expect(_details(slug: 'other-event').hasStandings, isFalse);
    });

    test('a live broadcast tour has standings without rounds', () {
      final live = _details(state: 'live');
      expect(live.hasStandings, isTrue);
      final location = _at('/events/sitges-2026/players');
      expect(live.activeTab(location, live.sectionFor(location)), 'standings');
    });

    test('an upcoming tour with no evidence still shows its roster', () {
      final upcoming = _details();
      expect(upcoming.hasStandings, isFalse);
      final location = _at('/events/sitges-2026/players');
      expect(upcoming.sectionFor(location), EventSection.players);
      expect(upcoming.activeTab(location, EventSection.players), 'players');
    });
  });

  group('Event load failure', () {
    Future<ProviderContainer> pump(
      WidgetTester tester, {
      required VoidCallback onRetry,
      VoidCallback? onOpenGames,
    }) async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            home: Scaffold(
              body: FTheme(
                data: FThemes.zinc.dark,
                child: EventLoadFailure(
                  onRetry: onRetry,
                  onOpenGames: onOpenGames,
                ),
              ),
            ),
          ),
        ),
      );
      return container;
    }

    testWidgets('is friendly, retries and offers ways forward', (tester) async {
      var retries = 0;
      final container = await pump(tester, onRetry: () => retries++);
      expect(find.text('This event is taking a moment'), findsOneWidget);
      expect(find.textContaining('connection'), findsNothing);
      expect(find.textContaining('Error'), findsNothing);
      expect(find.text('Live games'), findsOneWidget);
      expect(find.text('Back to Events'), findsOneWidget);

      await tester.tap(find.text('Try again'));
      await tester.pump();
      expect(retries, 1);

      await tester.tap(find.text('Back to Events'));
      await tester.pump();
      expect(container.read(desktopTabsProvider).active?.kind, TabKind.events);
      // Let the button's press animation finish.
      await tester.pump(const Duration(milliseconds: 250));
    });

    testWidgets('links to the event games when its tour is known', (
      tester,
    ) async {
      var opened = 0;
      await pump(tester, onRetry: () {}, onOpenGames: () => opened++);
      expect(find.text('Live games'), findsNothing);
      await tester.tap(find.text('Open the games'));
      await tester.pump();
      expect(opened, 1);
      // Let the button's press animation finish.
      await tester.pump(const Duration(milliseconds: 250));
    });
  });
}
