import 'package:chessever/desktop/events/desktop_events.dart';
import 'package:chessever/desktop/events/phone_catalog_header.dart';
import 'package:chessever/repository/supabase/tour/tour.dart';
import 'package:flutter_test/flutter_test.dart';

EventDetails _details({
  String slug = 'sitges-2026',
  String state = 'upcoming',
  String? tour = 'open',
  String edition = '2026',
  bool published = false,
  List<Map<String, dynamic>> entries = const [],
  List<String> sections = const [
    'about',
    'games',
    'players',
    'results',
    'schedule',
  ],
  List<String>? coverage,
  List<Map<String, dynamic>> rounds = const [],
}) => EventDetails({
  'card': {'slug': slug, 'title': 'Sitges', 'state': state},
  'sections': sections,
  'initialSection': 'about',
  'tour': tour,
  'edition': edition,
  'entries': entries,
  if (published) 'hasPublishedResults': true,
  'rounds': rounds,
  if (coverage != null) 'coverage': coverage,
});

EventLocation _at(String path) => parseEventLocation(Uri.parse(path))!;

void main() {
  setUp(resetEventStandingsMemory);

  test('a section added to an open event joins the website\'s list', () {
    EventDetails event({bool series = false}) => EventDetails({
      'card': {'slug': 'blitz', 'title': 'Blitz', 'state': 'live'},
      'sections': ['about', 'games'],
      'initialSection': 'games',
      'tour': 'open',
      'isSeries': series,
      'tours': [
        {'id': 'open', 'slug': 'open', 'title': 'Blitz | Open'},
      ],
      'rounds': [
        {'id': 'r1', 'slug': 'r1', 'title': 'Round 1'},
      ],
    });
    final knockout = Tour(
      id: 'knockout',
      name: 'Blitz | Open Knockout',
      slug: 'knockout',
      info: const TourInfo(),
      createdAt: DateTime.utc(2026, 12, 30),
      url: '',
      tier: 5,
      dates: const [],
      players: const [],
    );
    final before = event();
    final after = before.withAddedSections([knockout]);
    expect(after.tours.map((item) => item['id']), ['knockout', 'open']);
    expect(after.canCombine, isTrue);
    expect(after.tour, 'open');
    expect(after.rounds, before.rounds);
    expect(after.withAddedSections([knockout]), same(after));
    expect(before.withAddedSections(const []), same(before));
    final series = event(series: true);
    expect(series.withAddedSections([knockout]), same(series));
  });

  group('Results tab', () {
    test('published results stay visible regardless of the open section', () {
      for (final published in [false, true]) {
        for (final page in [
          'about',
          'games',
          'players',
          'schedule',
          'results',
        ]) {
          final details = _details(
            published: published,
            entries:
                page == 'results'
                    ? [
                      {
                        'title':
                            published
                                ? 'Winner'
                                : 'Standings are temporarily unavailable.',
                      },
                    ]
                    : [],
          );
          expect(details.showTab('results'), published);
          late EventLocation next;
          final tabs = phoneCatalogTabs(
            details: details,
            location: _at('/events/sitges-2026/$page?edition=2026&tour=open'),
            navigate: (value) => next = value,
          );
          final results = tabs.where((tab) => tab.label == 'Results');
          expect(results.length, published ? 1 : 0);
          if (published) {
            expect(results.single.selected, page == 'results');
            results.single.open();
            expect(
              eventLocationUri(next).toString(),
              '/events/sitges-2026/results?edition=2026&tour=open',
            );
          }
        }
      }
    });

    test(
      'published Results sit alongside Standings without repeating rankings',
      () {
        final event = _details(
          state: 'past',
          published: true,
          coverage: ['standings'],
          entries: [
            {'title': 'Team A', 'group': 'standings'},
            {'title': 'Winner', 'description': 'Team A'},
            {'title': 'Prize', 'group': 'awards'},
          ],
        );
        final location = _at(
          '/events/sitges-2026/results?edition=2026&tour=open',
        );
        final section = event.sectionFor(location);
        expect(section, EventSection.results);
        expect(event.entriesFor(section).map((row) => row['title']), [
          'Winner',
          'Prize',
        ]);
        late EventLocation next;
        final tabs = phoneCatalogTabs(
          details: event,
          location: location,
          navigate: (value) => next = value,
        );
        expect(tabs.singleWhere((tab) => tab.selected).label, 'Results');
        tabs.singleWhere((tab) => tab.label == 'Standings').open();
        expect(
          eventLocationUri(next).toString(),
          '/events/sitges-2026/standings?edition=2026&tour=open',
        );
      },
    );

    test(
      'past and standalone events need a publication to advertise Results',
      () {
        expect(_details(state: 'past').showTab('results'), isFalse);
        expect(
          _details(sections: ['about', 'results']).showTab('results'),
          isFalse,
        );
      },
    );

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
        published: true,
        state: 'past',
        sections: ['about', 'players', 'results'],
      );
      final location = _at('/events/sitges-2026/results');
      final section = event.sectionFor(location);
      expect(section, EventSection.results);
      expect(event.activeTab(location, section), 'results');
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
      expect(players.showTab('players'), isFalse);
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
      expect(location.isPlayerList, isTrue);
      expect(
        live.activeTab(location, live.sectionFor(location)),
        isNot('standings'),
      );
      final standings = _at('/events/sitges-2026/standings');
      expect(
        live.activeTab(standings, live.sectionFor(standings)),
        'standings',
      );
    });

    test('an upcoming tour with no evidence still shows its roster', () {
      final upcoming = _details();
      expect(upcoming.hasStandings, isFalse);
      final location = _at('/events/sitges-2026/players');
      expect(upcoming.sectionFor(location), EventSection.players);
      expect(upcoming.activeTab(location, EventSection.players), 'players');
    });
  });

  group('Games tabs stay available across event sections', () {
    for (final (panel, label, coverage) in [
      ('bracket', 'Bracket', ['bracket', 'standings']),
      (
        'board-prizes',
        'Board Prizes',
        ['standings', 'board-prizes', 'players'],
      ),
    ]) {
      test('$label keeps its position and destination after Games', () {
        final schedule = _details(coverage: []);
        expect(schedule.navigationCoverage, isEmpty);
        final games = _details(coverage: coverage);
        expect(games.navigationCoverage, coverage);
        for (final path in [
          'about',
          'schedule',
          'players',
          'standings',
          'results',
          'news',
        ]) {
          final details = path == 'schedule' ? schedule : _details();
          expect(details.navigationCoverage, coverage);
          expect(details.coverage, isEmpty);
          final location = _at(
            '/events/sitges-2026/$path?edition=2026&tour=open',
          );
          late EventLocation destination;
          final tabs = phoneCatalogTabs(
            details: details,
            location: location,
            started: true,
            navigate: (next) => destination = next,
          );
          tabs.singleWhere((tab) => tab.label == label).open();
          expect(
            eventLocationUri(destination).toString(),
            '/events/sitges-2026/$panel?edition=2026&tour=open',
          );
        }
      });
    }

    test('coverage belongs to one tour, event and edition', () {
      final games = _details(coverage: ['bracket', 'standings']);
      expect(games.navigationCoverage, contains('bracket'));
      for (final other in [
        _details(tour: 'women'),
        _details(edition: '2027'),
        _details(slug: 'another'),
        _details(tour: null),
        _details(sections: ['about']),
        EventDetails.onSection(games, tour: 'women', rounds: const []),
      ]) {
        expect(other.navigationCoverage, isNot(contains('bracket')));
      }
      expect(_details(coverage: ['standings']).navigationCoverage, [
        'standings',
      ]);
      expect(_details().navigationCoverage, ['standings']);
    });
  });
}
