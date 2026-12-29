import 'package:chessever/providers/for_you_games_logic.dart';
import 'package:chessever/repository/supabase/game/games.dart';
import 'package:chessever/repository/supabase/round/round.dart';
import 'package:chessever/repository/supabase/tour/tour.dart';
import 'package:chessever/screens/tour_detail/games_tour/models/games_app_bar_view_model.dart';
import 'package:chessever/screens/tour_detail/provider/tour_detail_repo_provider.dart';
import 'package:chessever/screens/tour_detail/provider/tour_selection_logic.dart';
import 'package:flutter_test/flutter_test.dart';

TournamentPlayer _tourPlayer({required String name, String? team}) {
  return TournamentPlayer(name: name, played: 0, team: team);
}

Tour _makeTour({
  required String id,
  required String name,
  required List<DateTime> dates,
  String? groupBroadcastId = 'event-1',
  int? avgElo = 2700,
  String? format = 'Swiss',
  List<TournamentPlayer> players = const [],
  bool isMirror = false,
}) {
  return Tour.fromJson({
    'is_mirror': isMirror,
    'id': id,
    'name': name,
    'slug': id,
    'info': {
      'format': format,
      'tc': '90+30',
      'players': '',
      'location': 'Test City',
    },
    'created_at': DateTime(2025, 1, 1, 12).toIso8601String(),
    'url': 'https://example.com/$id',
    'tier': 1,
    'dates': dates.map((date) => date.toIso8601String()).toList(),
    'players': players.map((player) => player.toJson()).toList(),
    'search': const <String>[],
    'group_broadcast_id': groupBroadcastId,
    'avg_elo': avgElo,
  });
}

Round _makeRound({
  required String id,
  required String tourId,
  required String name,
  required DateTime startsAt,
}) {
  return Round(
    id: id,
    slug: id,
    tourId: tourId,
    tourSlug: tourId,
    name: name,
    createdAt: startsAt.subtract(const Duration(hours: 1)),
    startsAt: startsAt,
    url: 'https://example.com/$id',
  );
}

Player _player({required String name, String team = '', int fideId = 1}) {
  return Player(
    name: name,
    title: 'GM',
    rating: 2700,
    fideId: fideId,
    fed: 'USA',
    clock: 0,
    team: team,
  );
}

Games _makeGame({
  required String id,
  required String roundId,
  required String roundSlug,
  required String tourId,
  required List<Player> players,
  int? boardNr,
  String? status = '*',
  String? lastMove = 'e2e4',
  DateTime? lastMoveTime,
  DateTime? dateStart,
}) {
  return Games(
    id: id,
    roundId: roundId,
    roundSlug: roundSlug,
    tourId: tourId,
    tourSlug: tourId,
    players: players,
    boardNr: boardNr,
    status: status,
    lastMove: lastMove,
    lastMoveTime: lastMoveTime,
    dateStart: dateStart,
  );
}

void main() {
  // The phone's cases (chessever-frontend, the test of the same name).
  group('sectionToOpen', () {
    OpenableSection section(
      String id, {
      String? name,
      List<String> dates = const [],
      int elo = 0,
      bool mirror = false,
    }) => (
      id: id,
      slug: id,
      name: name ?? id,
      dates: dates.map(DateTime.parse).toList(),
      avgElo: elo,
      isMirror: mirror,
      speed: null,
    );

    group('World Rapid & Blitz 2026 opens', () {
      const rapidDays = ['2026-12-26T11:05:00Z', '2026-12-28T15:05:00Z'];
      final event = [
        section(
          'blitz-w',
          name: 'World Rapid & Blitz | Blitz | Women',
          dates: ['2026-12-29T11:02:00Z', '2026-12-30T13:02:00Z'],
        ),
        section(
          'blitz',
          name: 'World Rapid & Blitz | Blitz | Open',
          dates: ['2026-12-29T11:02:00Z', '2026-12-30T13:32:00Z'],
        ),
        section(
          'rapid-w',
          name: 'World Rapid & Blitz | Rapid | Women',
          dates: ['2026-12-26T11:05:00Z', '2026-12-28T13:45:00Z'],
        ),
        section(
          'rapid',
          name: 'World Rapid & Blitz | Rapid | Open',
          dates: rapidDays,
        ),
      ];
      String? opens(String now, {List<String> live = const []}) =>
          sectionToOpen(event, now: DateTime.parse(now), liveTourIds: live)?.id;

      test('on the section played next, then on the one played last', () {
        for (final (now, expected) in [
          ('2026-12-24T18:00:00Z', 'rapid'),
          ('2026-12-27T08:00:00Z', 'rapid'),
          ('2026-12-28T14:30:00Z', 'rapid'),
          ('2026-12-28T20:00:00Z', 'blitz'),
          ('2026-12-30T08:00:00Z', 'blitz'),
          ('2026-12-31T08:00:00Z', 'blitz'),
        ]) {
          expect(opens(now), expected, reason: now);
        }
      });

      test('on the live one, also after its last round has started', () {
        expect(opens('2026-12-28T15:30:00Z', live: ['rapid']), 'rapid');
        expect(opens('2026-12-27T12:00:00Z', live: ['rapid-w']), 'rapid-w');
        expect(
          opens('2026-12-29T11:04:00Z', live: ['blitz-w', 'blitz']),
          'blitz',
        );
      });
    });

    test('several live sections: the strongest one', () {
      expect(
        sectionToOpen(
          [
            section(
              'lower-elo-later',
              dates: ['2026-05-10T10:00:00Z', '2026-05-10T16:00:00Z'],
              elo: 2550,
            ),
            section(
              'higher-elo-earlier',
              dates: ['2026-05-10T09:00:00Z', '2026-05-10T15:00:00Z'],
              elo: 2750,
            ),
          ],
          now: DateTime.utc(2026, 5, 10, 12),
          liveTourIds: const ['lower-elo-later', 'higher-elo-earlier'],
        )?.id,
        'higher-elo-earlier',
      );
    });

    test('league divisions of one season open the strongest', () {
      expect(
        sectionToOpen(
          [
            for (final (id, elo) in [
              ('div-27', 649),
              ('div-7', 0),
              ('div-1', 2519),
            ])
              section(
                id,
                dates: ['2026-04-01T00:00:00Z', '2026-05-20T00:00:00Z'],
                elo: elo,
              ),
          ],
          now: DateTime.utc(2026, 5, 10),
          liveTourIds: const [],
        )?.id,
        'div-1',
      );
    });

    test('a mirror of the other sections never opens by itself', () {
      const dates = ['2026-12-26T00:00:00Z', '2026-12-28T00:00:00Z'];
      final sections = [
        section('all', dates: dates, elo: 2700, mirror: true),
        section('own', dates: dates),
      ];
      for (final live in [
        <String>[],
        ['all', 'own'],
      ]) {
        expect(
          sectionToOpen(
            sections,
            now: DateTime.utc(2026, 12, 25),
            liveTourIds: live,
          )?.id,
          'own',
        );
      }
    });

    test('sections without dates open the first one', () {
      expect(
        sectionToOpen(
          [section('a'), section('b')],
          now: DateTime.utc(2026),
          liveTourIds: const [],
        )?.id,
        'a',
      );
      expect(
        sectionToOpen(const [], now: DateTime.utc(2026), liveTourIds: const []),
        isNull,
      );
    });
  });

  // The table both apps share. Times are UTC, Dec 2026 unless said otherwise.
  group('a pick and what is played now', () {
    OpenableSection section(
      String id,
      String first,
      String last,
      int elo, {
      bool mirror = false,
    }) => (
      id: id,
      slug: id,
      name: id,
      dates: [DateTime.parse('${first}Z'), DateTime.parse('${last}Z')],
      avgElo: elo,
      isMirror: mirror,
      speed: null,
    );
    final world = [
      section('Rapid Open', '2026-12-26T11:05', '2026-12-28T15:05', 2699),
      section('Rapid Women', '2026-12-26T11:05', '2026-12-28T13:45', 2426),
      section('Blitz Open', '2026-12-29T11:02', '2026-12-30T13:32', 2730),
      section('Blitz Women', '2026-12-29T11:02', '2026-12-30T13:02', 2411),
    ];
    final finals = [
      ...world,
      section('Finals Open', '2026-12-30T16:00', '2026-12-30T18:00', 2780),
      section('Finals Women', '2026-12-30T16:00', '2026-12-30T18:00', 2500),
    ];
    final sideBySide = [
      section('Open', '2026-12-10T12:00', '2026-12-18T12:00', 2600),
      section('Women', '2026-12-10T12:00', '2026-12-18T12:00', 2300),
      section(
        'Combined',
        '2026-12-10T12:00',
        '2026-12-18T12:00',
        2700,
        mirror: true,
      ),
    ];
    final festival = [
      section('Main event', '2026-12-10T12:00', '2026-12-18T12:00', 2500),
      section('Side Blitz', '2026-12-14T17:00', '2026-12-14T19:00', 2650),
    ];
    final thursday = [
      section('Early', '2026-12-17T16:00', '2026-12-17T18:00', 2650),
      section('Late', '2026-12-18T00:00', '2026-12-18T02:00', 2600),
    ];
    final league = [
      section('1st division', '2026-10-01T12:00', '2027-04-20T12:00', 2500),
      section('2nd division', '2026-10-01T12:00', '2027-04-20T12:00', 2300),
    ];
    const blitz = ['Blitz Open', 'Blitz Women'];
    for (final (name, sections, now, live, picked, at, opens) in [
      (
        'picked the Rapid yesterday, the Blitz is live',
        world,
        '2026-12-29T14:04',
        blitz,
        'Rapid Open',
        '2026-12-28T14:30',
        'Blitz Open',
      ),
      (
        "picked the Women's Rapid yesterday, the Blitz is live",
        world,
        '2026-12-29T14:04',
        blitz,
        'Rapid Women',
        '2026-12-28T14:30',
        'Blitz Women',
      ),
      (
        'picked the Rapid 5 minutes ago while the Blitz is live',
        world,
        '2026-12-29T14:04',
        blitz,
        'Rapid Open',
        '2026-12-29T13:59',
        'Rapid Open',
      ),
      (
        'picked the Women on day 1, day 2 before its first round',
        world,
        '2026-12-30T09:00',
        <String>[],
        'Blitz Women',
        '2026-12-29T12:00',
        'Blitz Women',
      ),
      (
        'no pick, the Blitz is live',
        world,
        '2026-12-29T14:04',
        blitz,
        null,
        null,
        'Blitz Open',
      ),
      (
        "picked the Women's Blitz, the finals are live",
        finals,
        '2026-12-30T16:30',
        ['Finals Open', 'Finals Women'],
        'Blitz Women',
        '2026-12-29T12:00',
        'Finals Women',
      ),
      (
        'the evening after the Rapid, picked 3 hours ago, nothing is on',
        world,
        '2026-12-28T20:00',
        <String>[],
        'Rapid Open',
        '2026-12-28T17:00',
        'Rapid Open',
      ),
      (
        'half an hour before the Blitz, picked the Rapid this morning',
        world,
        '2026-12-29T10:32',
        <String>[],
        'Rapid Open',
        '2026-12-29T08:00',
        'Blitz Open',
      ),
      (
        'picked the Women, only the Open is in the live list',
        sideBySide,
        '2026-12-14T15:00',
        ['Open', 'Combined'],
        'Women',
        '2026-12-12T12:00',
        'Women',
      ),
      (
        'picked the main event, a side Blitz is live',
        festival,
        '2026-12-14T17:30',
        ['Side Blitz'],
        'Main event',
        '2026-12-11T12:00',
        'Main event',
      ),
      (
        'picked Early, it is over and Late is live',
        thursday,
        '2026-12-18T00:30',
        ['Late'],
        'Early',
        '2026-12-17T16:10',
        'Late',
      ),
      (
        'picked the 2nd division three weeks ago, still running',
        league,
        '2026-12-20T12:00',
        <String>[],
        '2nd division',
        '2026-11-29T12:00',
        '2nd division',
      ),
      (
        'everything is over, picked the Women 2 hours ago',
        world,
        '2027-01-02T12:00',
        <String>[],
        'Rapid Women',
        '2027-01-02T10:00',
        'Rapid Women',
      ),
      (
        'everything is over, picked 2 days ago',
        world,
        '2027-01-02T12:00',
        <String>[],
        'Rapid Women',
        '2026-12-31T12:00',
        'Blitz Open',
      ),
      (
        'a picked mirror is kept, though it never opens by itself',
        sideBySide,
        '2026-12-14T15:00',
        ['Open', 'Women', 'Combined'],
        'Combined',
        '2026-12-12T12:00',
        'Combined',
      ),
    ]) {
      test(name, () {
        expect(
          sectionToOpen(
            sections,
            now: DateTime.parse('${now}Z'),
            liveTourIds: live,
            pick:
                picked == null
                    ? null
                    : (id: picked, at: DateTime.parse('${at}Z')),
          )?.id,
          opens,
        );
      });
    }
  });

  test('picks are kept for a season, the latest one of an event counts', () {
    var now = DateTime.utc(2026, 10, 1, 12);
    final picks = SectionPicks(now: () => now, store: null);
    picks.save('2nd division');
    now = now.add(const Duration(days: 90));
    picks.save('rapid');
    now = now.add(const Duration(hours: 1));
    picks.save('rapid-w');
    expect(picks.among(['rapid', 'rapid-w', 'blitz'])?.id, 'rapid-w');
    expect(picks.among(['rapid', 'blitz'])?.id, 'rapid');
    expect(picks.among(['2nd division'])?.at, DateTime.utc(2026, 10, 1, 12));
    expect(picks.among(['other']), isNull);
  });

  group('selectDefaultTour', () {
    test('a live mirror tour with the top avg_elo is never the default', () {
      final now = DateTime.now();
      final dates = [now.subtract(const Duration(hours: 2)), now];
      final a = _makeTour(id: 'A', name: 'A', dates: dates, avgElo: 2718);
      final b = _makeTour(id: 'B', name: 'B', dates: dates, avgElo: 2735);
      final c = _makeTour(id: 'C', name: 'C', dates: dates, avgElo: 2718);
      final combined = _makeTour(
        id: 'wLrwkC0C',
        name: 'Group Stage | Combined',
        dates: dates,
        avgElo: 2735,
        isMirror: true,
      );
      final models = [
        TourModel(tour: a, roundStatus: RoundStatus.live),
        TourModel(tour: b, roundStatus: RoundStatus.ongoing),
        TourModel(tour: c, roundStatus: RoundStatus.live),
        TourModel(tour: combined, roundStatus: RoundStatus.live),
      ];

      final selected = selectDefaultTour(
        tourModels: models,
        liveTourIds: const ['A', 'C', 'wLrwkC0C'],
        savedTourId: 'wLrwkC0C',
        activityTourId: 'wLrwkC0C',
      );
      expect(selected.isMirror, isFalse);
      expect(['A', 'C'], contains(selected.id));

      // The tab itself stays selectable.
      expect(
        selectDefaultTour(
          tourModels: models,
          liveTourIds: const ['A', 'C', 'wLrwkC0C'],
          currentSelectedId: 'wLrwkC0C',
        ).id,
        'wLrwkC0C',
      );
      // An event made only of mirrors still resolves.
      expect(
        selectDefaultTour(
          tourModels: [
            TourModel(tour: combined, roundStatus: RoundStatus.live),
          ],
          liveTourIds: const ['wLrwkC0C'],
        ).id,
        'wLrwkC0C',
      );
    });

    test('reuses saved valid selection', () {
      final now = DateTime.now();
      final tourA = _makeTour(
        id: 'tour-a',
        name: 'Open',
        dates: [now.subtract(const Duration(days: 1)), now],
      );
      final tourB = _makeTour(
        id: 'tour-b',
        name: 'Challengers',
        dates: [now.subtract(const Duration(days: 1)), now],
        avgElo: 2600,
      );

      final selected = selectDefaultTour(
        tourModels: [
          TourModel(tour: tourA, roundStatus: RoundStatus.ongoing),
          TourModel(tour: tourB, roundStatus: RoundStatus.ongoing),
        ],
        liveTourIds: const [],
        savedTourId: 'tour-b',
      );

      expect(selected.id, 'tour-b');
    });

    test('ignores upcoming saved selection when a started tour exists', () {
      final now = DateTime.now();
      final liveTour = _makeTour(
        id: 'tour-live',
        name: 'Live Section',
        dates: [now.subtract(const Duration(hours: 2)), now],
      );
      final upcomingTour = _makeTour(
        id: 'tour-upcoming',
        name: 'Future Section',
        dates: [
          now.add(const Duration(days: 1)),
          now.add(const Duration(days: 2)),
        ],
      );

      final selected = selectDefaultTour(
        tourModels: [
          TourModel(tour: liveTour, roundStatus: RoundStatus.live),
          TourModel(tour: upcomingTour, roundStatus: RoundStatus.upcoming),
        ],
        liveTourIds: const ['tour-live'],
        savedTourId: 'tour-upcoming',
      );

      expect(selected.id, 'tour-live');
    });

    test('live category overrides a stale saved started category', () {
      final now = DateTime.now();
      final liveRapid = _makeTour(
        id: 'rapid-live',
        name: 'Biel Rapid',
        dates: [now.subtract(const Duration(hours: 2)), now],
        avgElo: 2650,
      );
      final savedClassical = _makeTour(
        id: 'classical-saved',
        name: 'Biel Classical',
        dates: [
          now.subtract(const Duration(days: 2)),
          now.add(const Duration(days: 3)),
        ],
        avgElo: 2750,
      );

      final selected = selectDefaultTour(
        tourModels: [
          TourModel(tour: savedClassical, roundStatus: RoundStatus.ongoing),
          TourModel(tour: liveRapid, roundStatus: RoundStatus.live),
        ],
        liveTourIds: const ['rapid-live'],
        savedTourId: 'classical-saved',
        latestPlayedRoundAtByTourId: {
          'rapid-live': now.subtract(const Duration(minutes: 20)),
          'classical-saved': now.subtract(const Duration(days: 1)),
        },
      );

      expect(selected.id, 'rapid-live');
    });

    test(
      'multiple live categories prioritize average Elo over recent activity',
      () {
        final now = DateTime.now();
        final higherEloEarlier = _makeTour(
          id: 'higher-elo-earlier',
          name: 'Higher Elo Earlier',
          dates: [
            now.subtract(const Duration(hours: 3)),
            now.add(const Duration(hours: 3)),
          ],
          avgElo: 2750,
        );
        final lowerEloLater = _makeTour(
          id: 'lower-elo-later',
          name: 'Lower Elo Later',
          dates: [
            now.subtract(const Duration(hours: 2)),
            now.add(const Duration(hours: 4)),
          ],
          avgElo: 2550,
        );

        final selected = selectDefaultTour(
          tourModels: [
            TourModel(tour: lowerEloLater, roundStatus: RoundStatus.live),
            TourModel(tour: higherEloEarlier, roundStatus: RoundStatus.live),
          ],
          liveTourIds: const ['lower-elo-later', 'higher-elo-earlier'],
          activityTourId: 'lower-elo-later',
          latestPlayedRoundAtByTourId: {
            'higher-elo-earlier': now.subtract(const Duration(minutes: 20)),
            'lower-elo-later': now.subtract(const Duration(minutes: 2)),
          },
        );

        expect(selected.id, 'higher-elo-earlier');
      },
    );

    test('chooses latest played category before saved state', () {
      final now = DateTime.now();
      final older = _makeTour(
        id: 'older',
        name: 'Older category',
        dates: [now.subtract(const Duration(days: 3)), now],
      );
      final recent = _makeTour(
        id: 'recent',
        name: 'Recent category',
        dates: [now.subtract(const Duration(days: 3)), now],
      );

      final selected = selectDefaultTour(
        tourModels: [
          TourModel(tour: older, roundStatus: RoundStatus.ongoing),
          TourModel(tour: recent, roundStatus: RoundStatus.ongoing),
        ],
        liveTourIds: const [],
        savedTourId: 'older',
        latestPlayedRoundAtByTourId: {
          'older': now.subtract(const Duration(days: 1)),
          'recent': now.subtract(const Duration(hours: 2)),
        },
      );

      expect(selected.id, 'recent');
    });

    test('breaks equal latest-round ties by average Elo', () {
      final now = DateTime.now();
      final lowerElo = _makeTour(
        id: 'lower-elo',
        name: 'Lower Elo',
        dates: [now.subtract(const Duration(days: 1)), now],
        avgElo: 2500,
      );
      final higherElo = _makeTour(
        id: 'higher-elo',
        name: 'Higher Elo',
        dates: [now.subtract(const Duration(days: 1)), now],
        avgElo: 2700,
      );
      final latestRound = now.subtract(const Duration(hours: 1));

      final selected = selectDefaultTour(
        tourModels: [
          TourModel(tour: lowerElo, roundStatus: RoundStatus.ongoing),
          TourModel(tour: higherElo, roundStatus: RoundStatus.ongoing),
        ],
        liveTourIds: const [],
        latestPlayedRoundAtByTourId: {
          'lower-elo': latestRound,
          'higher-elo': latestRound,
        },
      );

      expect(selected.id, 'higher-elo');
    });

    test('falls back to activity tour when other signals are absent', () {
      final now = DateTime.now();
      final tourA = _makeTour(
        id: 'tour-a',
        name: 'Older',
        dates: [
          now.subtract(const Duration(days: 4)),
          now.subtract(const Duration(days: 3)),
        ],
        avgElo: null,
      );
      final tourB = _makeTour(
        id: 'tour-b',
        name: 'Recent Activity',
        dates: [
          now.subtract(const Duration(days: 4)),
          now.subtract(const Duration(days: 3)),
        ],
        avgElo: null,
      );

      final selected = selectDefaultTour(
        tourModels: [
          TourModel(tour: tourA, roundStatus: RoundStatus.completed),
          TourModel(tour: tourB, roundStatus: RoundStatus.completed),
        ],
        liveTourIds: const [],
        activityTourId: 'tour-b',
      );

      expect(selected.id, 'tour-b');
    });
  });

  group('buildForYouEventGamesSnapshot', () {
    test(
      'preconfigured events prioritize the same top round as the game list',
      () {
        final now = DateTime.now();
        final tour = _makeTour(
          id: 'tour-1',
          name: 'FIDE Candidates 2026: Open',
          dates: [
            now.subtract(const Duration(days: 1)),
            now.add(const Duration(days: 10)),
          ],
        );
        final rounds = [
          _makeRound(
            id: 'round-1',
            tourId: 'tour-1',
            name: 'Round 1',
            startsAt: now.subtract(const Duration(hours: 4)),
          ),
          _makeRound(
            id: 'round-2',
            tourId: 'tour-1',
            name: 'Round 2',
            startsAt: now.add(const Duration(hours: 1)),
          ),
          _makeRound(
            id: 'round-3',
            tourId: 'tour-1',
            name: 'Round 3',
            startsAt: now.add(const Duration(days: 1)),
          ),
        ];
        final games = [
          _makeGame(
            id: 'r2-g1',
            roundId: 'round-2',
            roundSlug: 'round-2',
            tourId: 'tour-1',
            boardNr: 1,
            lastMoveTime: now,
            players: [_player(name: 'A'), _player(name: 'B', fideId: 2)],
          ),
          _makeGame(
            id: 'r2-g2',
            roundId: 'round-2',
            roundSlug: 'round-2',
            tourId: 'tour-1',
            boardNr: 2,
            lastMoveTime: now,
            players: [
              _player(name: 'C', fideId: 3),
              _player(name: 'D', fideId: 4),
            ],
          ),
          _makeGame(
            id: 'r1-g1',
            roundId: 'round-1',
            roundSlug: 'round-1',
            tourId: 'tour-1',
            boardNr: 1,
            lastMoveTime: now.subtract(const Duration(hours: 3)),
            players: [
              _player(name: 'E', fideId: 5),
              _player(name: 'F', fideId: 6),
            ],
          ),
          _makeGame(
            id: 'r1-g2',
            roundId: 'round-1',
            roundSlug: 'round-1',
            tourId: 'tour-1',
            boardNr: 2,
            lastMoveTime: now.subtract(const Duration(hours: 3)),
            players: [
              _player(name: 'G', fideId: 7),
              _player(name: 'H', fideId: 8),
            ],
          ),
          _makeGame(
            id: 'r3-g1',
            roundId: 'round-3',
            roundSlug: 'round-3',
            tourId: 'tour-1',
            boardNr: 1,
            lastMoveTime: now.subtract(const Duration(days: 1)),
            players: [
              _player(name: 'I', fideId: 9),
              _player(name: 'J', fideId: 10),
            ],
          ),
        ];

        final snapshot = buildForYouEventGamesSnapshot(
          eventId: 'event-1',
          selectedTour: tour,
          eventTours: [tour],
          selectedTourRounds: rounds,
          roundsByTourId: {'tour-1': rounds},
          selectedTourGames: games,
          gamesByTourId: {'tour-1': games},
          liveRoundIds: const [],
          pinnedIds: const [],
        );

        expect(snapshot.visibleGames.map((game) => game.gameId).take(4), [
          'r2-g1',
          'r2-g2',
          'r1-g1',
          'r1-g2',
        ]);
      },
    );

    test('actual live game rows override stale live round ids', () {
      final now = DateTime.now();
      final tour = _makeTour(
        id: 'tour-1',
        name: 'Titled Tuesday',
        dates: [now.subtract(const Duration(hours: 3)), now],
      );
      final rounds = [
        _makeRound(
          id: 'round-10',
          tourId: 'tour-1',
          name: 'Round 10',
          startsAt: now.subtract(const Duration(minutes: 30)),
        ),
        _makeRound(
          id: 'round-11',
          tourId: 'tour-1',
          name: 'Round 11',
          startsAt: now.add(const Duration(hours: 2)),
        ),
      ];
      final games = [
        _makeGame(
          id: 'r10-g1',
          roundId: 'round-10',
          roundSlug: 'round-10',
          tourId: 'tour-1',
          status: '1-0',
          boardNr: 1,
          lastMoveTime: now.subtract(const Duration(minutes: 3)),
          players: [_player(name: 'A'), _player(name: 'B', fideId: 2)],
        ),
        _makeGame(
          id: 'r11-g1',
          roundId: 'round-11',
          roundSlug: 'round-11',
          tourId: 'tour-1',
          boardNr: 1,
          lastMoveTime: now.subtract(const Duration(minutes: 1)),
          players: [
            _player(name: 'C', fideId: 3),
            _player(name: 'D', fideId: 4),
          ],
        ),
      ];

      final snapshot = buildForYouEventGamesSnapshot(
        eventId: 'event-1',
        selectedTour: tour,
        eventTours: [tour],
        selectedTourRounds: rounds,
        roundsByTourId: {'tour-1': rounds},
        selectedTourGames: games,
        gamesByTourId: {'tour-1': games},
        liveRoundIds: const ['round-10'],
        pinnedIds: const [],
      );

      expect(snapshot.visibleGames.first.gameId, 'r11-g1');
    });

    test('preconfigured future placeholders do not override live games', () {
      final now = DateTime.now();
      final tour = _makeTour(
        id: 'tour-1',
        name: 'GCT: Super Rapid & Blitz Poland 2026 | Rapid',
        dates: [now.subtract(const Duration(days: 1)), now],
      );
      final liveRound = _makeRound(
        id: 'round-8',
        tourId: 'tour-1',
        name: 'Round 8',
        startsAt: now.subtract(const Duration(minutes: 20)),
      );
      final upcomingRound = _makeRound(
        id: 'round-9',
        tourId: 'tour-1',
        name: 'Round 9',
        startsAt: now.add(const Duration(minutes: 40)),
      );
      final games = [
        _makeGame(
          id: 'r8-g1',
          roundId: liveRound.id,
          roundSlug: 'round-8',
          tourId: 'tour-1',
          boardNr: 1,
          lastMoveTime: now.subtract(const Duration(minutes: 1)),
          players: [_player(name: 'A'), _player(name: 'B', fideId: 2)],
        ),
        _makeGame(
          id: 'r8-g2',
          roundId: liveRound.id,
          roundSlug: 'round-8',
          tourId: 'tour-1',
          boardNr: 2,
          lastMoveTime: now.subtract(const Duration(minutes: 2)),
          players: [
            _player(name: 'C', fideId: 3),
            _player(name: 'D', fideId: 4),
          ],
        ),
        _makeGame(
          id: 'r9-g1',
          roundId: upcomingRound.id,
          roundSlug: 'round-9',
          tourId: 'tour-1',
          boardNr: 1,
          lastMove: null,
          lastMoveTime: null,
          dateStart: upcomingRound.startsAt,
          players: [
            _player(name: 'E', fideId: 5),
            _player(name: 'F', fideId: 6),
          ],
        ),
        _makeGame(
          id: 'r9-g2',
          roundId: upcomingRound.id,
          roundSlug: 'round-9',
          tourId: 'tour-1',
          boardNr: 2,
          lastMove: null,
          lastMoveTime: null,
          dateStart: upcomingRound.startsAt,
          players: [
            _player(name: 'G', fideId: 7),
            _player(name: 'H', fideId: 8),
          ],
        ),
      ];

      final snapshot = buildForYouEventGamesSnapshot(
        eventId: 'event-1',
        selectedTour: tour,
        eventTours: [tour],
        selectedTourRounds: [liveRound, upcomingRound],
        roundsByTourId: {
          'tour-1': [liveRound, upcomingRound],
        },
        selectedTourGames: games,
        gamesByTourId: {'tour-1': games},
        liveRoundIds: const [],
        pinnedIds: const [],
      );

      expect(snapshot.visibleGames.map((game) => game.gameId).take(2), [
        'r8-g1',
        'r8-g2',
      ]);
    });

    test('regular event returns Games-tab visible order', () {
      final now = DateTime.now();
      final tour = _makeTour(
        id: 'tour-1',
        name: 'Masters',
        dates: [now.subtract(const Duration(days: 1)), now],
      );
      final rounds = [
        _makeRound(
          id: 'round-2',
          tourId: 'tour-1',
          name: 'Round 2',
          startsAt: now.subtract(const Duration(hours: 2)),
        ),
        _makeRound(
          id: 'round-1',
          tourId: 'tour-1',
          name: 'Round 1',
          startsAt: now.subtract(const Duration(days: 1)),
        ),
      ];
      final games = [
        _makeGame(
          id: 'g1',
          roundId: 'round-2',
          roundSlug: 'round-2',
          tourId: 'tour-1',
          boardNr: 1,
          lastMoveTime: now,
          players: [_player(name: 'A'), _player(name: 'B', fideId: 2)],
        ),
        _makeGame(
          id: 'g2',
          roundId: 'round-2',
          roundSlug: 'round-2',
          tourId: 'tour-1',
          boardNr: 2,
          lastMoveTime: now,
          players: [
            _player(name: 'C', fideId: 3),
            _player(name: 'D', fideId: 4),
          ],
        ),
        _makeGame(
          id: 'g3',
          roundId: 'round-1',
          roundSlug: 'round-1',
          tourId: 'tour-1',
          boardNr: 1,
          lastMoveTime: now.subtract(const Duration(hours: 5)),
          players: [
            _player(name: 'E', fideId: 5),
            _player(name: 'F', fideId: 6),
          ],
        ),
        _makeGame(
          id: 'g4',
          roundId: 'round-1',
          roundSlug: 'round-1',
          tourId: 'tour-1',
          boardNr: 2,
          lastMoveTime: now.subtract(const Duration(hours: 5)),
          players: [
            _player(name: 'G', fideId: 7),
            _player(name: 'H', fideId: 8),
          ],
        ),
        _makeGame(
          id: 'g5',
          roundId: 'round-1',
          roundSlug: 'round-1',
          tourId: 'tour-1',
          boardNr: 3,
          lastMoveTime: now.subtract(const Duration(hours: 5)),
          players: [
            _player(name: 'I', fideId: 9),
            _player(name: 'J', fideId: 10),
          ],
        ),
      ];

      final snapshot = buildForYouEventGamesSnapshot(
        eventId: 'event-1',
        selectedTour: tour,
        eventTours: [tour],
        selectedTourRounds: rounds,
        roundsByTourId: {'tour-1': rounds},
        selectedTourGames: games,
        gamesByTourId: {'tour-1': games},
        liveRoundIds: const [],
        pinnedIds: const [],
      );

      expect(snapshot.visibleGames.map((game) => game.gameId).take(4), [
        'g1',
        'g2',
        'g3',
        'g4',
      ]);
    });

    test('group event flattens matchup cards without round headers', () {
      final now = DateTime.now();
      final tour = _makeTour(
        id: 'team-tour',
        name: 'Team Championship',
        dates: [now.subtract(const Duration(days: 1)), now],
        players: [
          _tourPlayer(name: 'A1', team: 'Team A'),
          _tourPlayer(name: 'B1', team: 'Team B'),
        ],
      );
      final rounds = [
        _makeRound(
          id: 'round-1',
          tourId: 'team-tour',
          name: 'Round 1',
          startsAt: now.subtract(const Duration(hours: 2)),
        ),
      ];
      final games = [
        _makeGame(
          id: 'match-a-1',
          roundId: 'round-1',
          roundSlug: 'round-1',
          tourId: 'team-tour',
          boardNr: 1,
          lastMoveTime: now,
          players: [
            _player(name: 'A1', team: 'Team A', fideId: 1),
            _player(name: 'B1', team: 'Team B', fideId: 2),
          ],
        ),
        _makeGame(
          id: 'match-c-1',
          roundId: 'round-1',
          roundSlug: 'round-1',
          tourId: 'team-tour',
          boardNr: 2,
          lastMoveTime: now,
          players: [
            _player(name: 'C1', team: 'Team C', fideId: 3),
            _player(name: 'D1', team: 'Team D', fideId: 4),
          ],
        ),
        _makeGame(
          id: 'match-a-2',
          roundId: 'round-1',
          roundSlug: 'round-1',
          tourId: 'team-tour',
          boardNr: 3,
          lastMoveTime: now,
          players: [
            _player(name: 'A2', team: 'Team A', fideId: 5),
            _player(name: 'B2', team: 'Team B', fideId: 6),
          ],
        ),
      ];

      final snapshot = buildForYouEventGamesSnapshot(
        eventId: 'event-1',
        selectedTour: tour,
        eventTours: [tour],
        selectedTourRounds: rounds,
        roundsByTourId: {'team-tour': rounds},
        selectedTourGames: games,
        gamesByTourId: {'team-tour': games},
        liveRoundIds: const [],
        pinnedIds: const [],
      );

      expect(snapshot.visibleGames.map((game) => game.gameId), [
        'match-a-1',
        'match-a-2',
        'match-c-1',
      ]);
      expect(snapshot.isGroupEvent, true);
      expect(snapshot.isKnockoutTournament, false);
    });

    test('group event keeps matchup grouping when team name contains vs', () {
      final now = DateTime.now();
      final tour = _makeTour(
        id: 'team-tour',
        name: 'Team Championship',
        dates: [now.subtract(const Duration(days: 1)), now],
        players: [
          _tourPlayer(name: 'P1', team: 'Team vs Shadows'),
          _tourPlayer(name: 'P2', team: 'Rivals Club'),
        ],
      );
      final rounds = [
        _makeRound(
          id: 'round-1',
          tourId: 'team-tour',
          name: 'Round 1',
          startsAt: now.subtract(const Duration(hours: 2)),
        ),
      ];
      final games = [
        _makeGame(
          id: 'match-1-board-1',
          roundId: 'round-1',
          roundSlug: 'round-1',
          tourId: 'team-tour',
          boardNr: 1,
          lastMoveTime: now,
          players: [
            _player(name: 'A1', team: 'Team vs Shadows', fideId: 1),
            _player(name: 'B1', team: 'Rivals Club', fideId: 2),
          ],
        ),
        _makeGame(
          id: 'other-match',
          roundId: 'round-1',
          roundSlug: 'round-1',
          tourId: 'team-tour',
          boardNr: 2,
          lastMoveTime: now,
          players: [
            _player(name: 'C1', team: 'Knights', fideId: 3),
            _player(name: 'D1', team: 'Bishops', fideId: 4),
          ],
        ),
        _makeGame(
          id: 'match-1-board-2',
          roundId: 'round-1',
          roundSlug: 'round-1',
          tourId: 'team-tour',
          boardNr: 3,
          lastMoveTime: now,
          players: [
            _player(name: 'B2', team: 'Rivals Club', fideId: 5),
            _player(name: 'A2', team: 'Team vs Shadows', fideId: 6),
          ],
        ),
      ];

      final snapshot = buildForYouEventGamesSnapshot(
        eventId: 'event-1',
        selectedTour: tour,
        eventTours: [tour],
        selectedTourRounds: rounds,
        roundsByTourId: {'team-tour': rounds},
        selectedTourGames: games,
        gamesByTourId: {'team-tour': games},
        liveRoundIds: const [],
        pinnedIds: const [],
      );

      expect(snapshot.visibleGames.map((game) => game.gameId), [
        'match-1-board-1',
        'match-1-board-2',
        'other-match',
      ]);
      expect(snapshot.isGroupEvent, true);
      expect(snapshot.isKnockoutTournament, false);
    });

    test('multi-stage knockout includes sibling stages in Games-tab order', () {
      final now = DateTime.now();
      final stage1 = _makeTour(
        id: 'stage-1',
        name: 'World Cup | Round 1',
        dates: [
          now.subtract(const Duration(days: 2)),
          now.subtract(const Duration(days: 1)),
        ],
        format: 'Knockout',
      );
      final stage2 = _makeTour(
        id: 'stage-2',
        name: 'World Cup | Round 2',
        dates: [now.subtract(const Duration(hours: 8)), now],
        format: 'Knockout',
      );
      final stage1Rounds = [
        _makeRound(
          id: 'stage-1-round',
          tourId: 'stage-1',
          name: 'Stage 1',
          startsAt: now.subtract(const Duration(days: 2)),
        ),
      ];
      final stage2Rounds = [
        _makeRound(
          id: 'stage-2-round',
          tourId: 'stage-2',
          name: 'Stage 2',
          startsAt: now.subtract(const Duration(hours: 8)),
        ),
      ];
      final stage1Games = [
        _makeGame(
          id: 's1-g1',
          roundId: 'stage-1-round',
          roundSlug: 'game-1',
          tourId: 'stage-1',
          boardNr: 1,
          lastMoveTime: now.subtract(const Duration(days: 1)),
          players: [_player(name: 'A'), _player(name: 'B', fideId: 2)],
        ),
        _makeGame(
          id: 's1-g2',
          roundId: 'stage-1-round',
          roundSlug: 'game-2',
          tourId: 'stage-1',
          boardNr: 1,
          lastMoveTime: now.subtract(const Duration(days: 1)),
          players: [_player(name: 'A'), _player(name: 'B', fideId: 2)],
        ),
      ];
      final stage2Games = [
        _makeGame(
          id: 's2-g1',
          roundId: 'stage-2-round',
          roundSlug: 'game-1',
          tourId: 'stage-2',
          boardNr: 1,
          lastMoveTime: now.subtract(const Duration(hours: 2)),
          players: [
            _player(name: 'C', fideId: 3),
            _player(name: 'D', fideId: 4),
          ],
        ),
        _makeGame(
          id: 's2-g2',
          roundId: 'stage-2-round',
          roundSlug: 'game-2',
          tourId: 'stage-2',
          boardNr: 1,
          lastMoveTime: now.subtract(const Duration(hours: 1)),
          players: [
            _player(name: 'C', fideId: 3),
            _player(name: 'D', fideId: 4),
          ],
        ),
      ];

      final snapshot = buildForYouEventGamesSnapshot(
        eventId: 'event-1',
        selectedTour: stage2,
        eventTours: [stage1, stage2],
        selectedTourRounds: stage2Rounds,
        roundsByTourId: {'stage-1': stage1Rounds, 'stage-2': stage2Rounds},
        selectedTourGames: stage2Games,
        gamesByTourId: {'stage-1': stage1Games, 'stage-2': stage2Games},
        liveRoundIds: const [],
        pinnedIds: const [],
      );

      expect(snapshot.visibleGames.map((game) => game.gameId).take(4), [
        's2-g1',
        's2-g2',
        's1-g1',
        's1-g2',
      ]);
      expect(snapshot.isGroupEvent, false);
      expect(snapshot.isKnockoutTournament, true);
    });

    test('multi-stage knockout keeps sibling-stage pins in snapshot', () {
      final now = DateTime.now();
      final stage1 = _makeTour(
        id: 'stage-1',
        name: 'World Cup | Round 1',
        dates: [
          now.subtract(const Duration(days: 2)),
          now.subtract(const Duration(days: 1)),
        ],
        format: 'Knockout',
      );
      final stage2 = _makeTour(
        id: 'stage-2',
        name: 'World Cup | Round 2',
        dates: [now.subtract(const Duration(hours: 8)), now],
        format: 'Knockout',
      );
      final stage1Rounds = [
        _makeRound(
          id: 'stage-1-round',
          tourId: 'stage-1',
          name: 'Stage 1',
          startsAt: now.subtract(const Duration(days: 2)),
        ),
      ];
      final stage2Rounds = [
        _makeRound(
          id: 'stage-2-round',
          tourId: 'stage-2',
          name: 'Stage 2',
          startsAt: now.subtract(const Duration(hours: 8)),
        ),
      ];
      final stage1Games = [
        _makeGame(
          id: 's1-g1',
          roundId: 'stage-1-round',
          roundSlug: 'game-1',
          tourId: 'stage-1',
          boardNr: 1,
          lastMoveTime: now.subtract(const Duration(days: 1)),
          players: [_player(name: 'A'), _player(name: 'B', fideId: 2)],
        ),
        _makeGame(
          id: 's1-g2',
          roundId: 'stage-1-round',
          roundSlug: 'game-2',
          tourId: 'stage-1',
          boardNr: 1,
          lastMoveTime: now.subtract(const Duration(days: 1)),
          players: [_player(name: 'A'), _player(name: 'B', fideId: 2)],
        ),
      ];
      final stage2Games = [
        _makeGame(
          id: 's2-g1',
          roundId: 'stage-2-round',
          roundSlug: 'game-1',
          tourId: 'stage-2',
          boardNr: 1,
          lastMoveTime: now.subtract(const Duration(hours: 2)),
          players: [
            _player(name: 'C', fideId: 3),
            _player(name: 'D', fideId: 4),
          ],
        ),
        _makeGame(
          id: 's2-g2',
          roundId: 'stage-2-round',
          roundSlug: 'game-2',
          tourId: 'stage-2',
          boardNr: 1,
          lastMoveTime: now.subtract(const Duration(hours: 1)),
          players: [
            _player(name: 'C', fideId: 3),
            _player(name: 'D', fideId: 4),
          ],
        ),
      ];

      final snapshot = buildForYouEventGamesSnapshot(
        eventId: 'event-1',
        selectedTour: stage2,
        eventTours: [stage1, stage2],
        selectedTourRounds: stage2Rounds,
        roundsByTourId: {'stage-1': stage1Rounds, 'stage-2': stage2Rounds},
        selectedTourGames: stage2Games,
        gamesByTourId: {'stage-1': stage1Games, 'stage-2': stage2Games},
        liveRoundIds: const [],
        pinnedIds: const ['s1-g2'],
      );

      expect(snapshot.pinnedIds, ['s1-g2']);
      expect(
        snapshot.visibleGames.map((game) => game.gameId).take(4),
        containsAll(['s2-g1', 's2-g2', 's1-g1', 's1-g2']),
      );
    });

    test(
      'pins are applied with Games-tab priority inside the selected tour',
      () {
        final now = DateTime.now();
        final tour = _makeTour(
          id: 'tour-1',
          name: 'Pinned Event',
          dates: [now.subtract(const Duration(days: 1)), now],
        );
        final rounds = [
          _makeRound(
            id: 'round-1',
            tourId: 'tour-1',
            name: 'Round 1',
            startsAt: now.subtract(const Duration(hours: 2)),
          ),
        ];
        final games = [
          _makeGame(
            id: 'g1',
            roundId: 'round-1',
            roundSlug: 'round-1',
            tourId: 'tour-1',
            boardNr: 1,
            lastMoveTime: now,
            players: [_player(name: 'A'), _player(name: 'B', fideId: 2)],
          ),
          _makeGame(
            id: 'g2',
            roundId: 'round-1',
            roundSlug: 'round-1',
            tourId: 'tour-1',
            boardNr: 2,
            lastMoveTime: now,
            players: [
              _player(name: 'C', fideId: 3),
              _player(name: 'D', fideId: 4),
            ],
          ),
          _makeGame(
            id: 'g3',
            roundId: 'round-1',
            roundSlug: 'round-1',
            tourId: 'tour-1',
            boardNr: 3,
            lastMoveTime: now,
            players: [
              _player(name: 'E', fideId: 5),
              _player(name: 'F', fideId: 6),
            ],
          ),
        ];

        final snapshot = buildForYouEventGamesSnapshot(
          eventId: 'event-1',
          selectedTour: tour,
          eventTours: [tour],
          selectedTourRounds: rounds,
          roundsByTourId: {'tour-1': rounds},
          selectedTourGames: games,
          gamesByTourId: {'tour-1': games},
          liveRoundIds: const [],
          pinnedIds: const ['g3'],
        );

        expect(snapshot.visibleGames.first.gameId, 'g3');
        expect(snapshot.pinnedIds, ['g3']);
      },
    );

    test('returns only available visible games when fewer than four exist', () {
      final now = DateTime.now();
      final tour = _makeTour(
        id: 'tour-1',
        name: 'Small Event',
        dates: [now.subtract(const Duration(days: 1)), now],
      );
      final rounds = [
        _makeRound(
          id: 'round-1',
          tourId: 'tour-1',
          name: 'Round 1',
          startsAt: now.subtract(const Duration(hours: 2)),
        ),
      ];
      final games = [
        _makeGame(
          id: 'g1',
          roundId: 'round-1',
          roundSlug: 'round-1',
          tourId: 'tour-1',
          boardNr: 1,
          lastMoveTime: now,
          players: [_player(name: 'A'), _player(name: 'B', fideId: 2)],
        ),
        _makeGame(
          id: 'g2',
          roundId: 'round-1',
          roundSlug: 'round-1',
          tourId: 'tour-1',
          boardNr: 2,
          lastMoveTime: now,
          players: [
            _player(name: 'C', fideId: 3),
            _player(name: 'D', fideId: 4),
          ],
        ),
      ];

      final snapshot = buildForYouEventGamesSnapshot(
        eventId: 'event-1',
        selectedTour: tour,
        eventTours: [tour],
        selectedTourRounds: rounds,
        roundsByTourId: {'tour-1': rounds},
        selectedTourGames: games,
        gamesByTourId: {'tour-1': games},
        liveRoundIds: const [],
        pinnedIds: const [],
      );

      expect(snapshot.visibleGames, hasLength(2));
    });
  });
}
