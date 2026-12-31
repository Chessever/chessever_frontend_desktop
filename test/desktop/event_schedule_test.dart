import 'package:chessever/repository/supabase/round/round.dart';
import 'package:chessever/repository/supabase/tour/tour.dart';
import 'package:chessever/desktop/events/event_before_start.dart';
import 'package:chessever/desktop/events/event_schedule.dart';
import 'package:chessever/desktop/widgets/tournament_category_switcher.dart';
import 'package:chessever/screens/tour_detail/games_tour/models/games_app_bar_view_model.dart';
import 'package:chessever/utils/event_time_control.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/world_rapid_blitz_2026.dart';

TourModel _category(
  String name, {
  String? id,
  String tc = '90 min + 30 sec / move',
  List<DateTime> dates = const [],
}) => TourModel(
  tour: Tour.fromJson({
    'id': id ?? name,
    'name': name,
    'slug': 'slug',
    'info': {'tc': tc},
    'created_at': '2026-12-01T00:00:00Z',
    'url': '',
    'tier': 4,
    'dates': [for (final date in dates) date.toIso8601String()],
    'players': const [],
  }),
  roundStatus: RoundStatus.upcoming,
);

Round _round(String tourId, String name, DateTime? startsAt) => Round(
  id: '$tourId $name',
  slug: name,
  tourId: tourId,
  tourSlug: 'slug',
  name: name,
  createdAt: DateTime(1970),
  startsAt: startsAt,
  url: '',
);

EventBeforeStart? _before(
  List<TourModel> tours,
  String selected,
  DateTime now,
) => resolveEventBeforeStart(tours: tours, selectedTourId: selected, now: now);

List<String> _read(EventScheduleLane lane) => [
  for (final day in lane.days)
    '${day.date.day} ${day.kind?.name} ${day.summary}',
];

void main() {
  group('World Rapid & Blitz 2026', () {
    final categories = worldRapidBlitzCategories();
    final lanes = buildEventSchedule(
      categories: categories,
      roundsByTourId: worldRapidBlitzRounds(),
      groupName: kWorldRapidBlitzName,
    );

    test('reads as an Open and a Women schedule across Rapid and Blitz', () {
      expect(lanes.map((lane) => lane.label), ['Open', 'Women']);
      expect(_read(lanes.first), [
        '26 rapid Rounds 1–5',
        '27 rapid Rounds 6–9',
        '28 rapid Rounds 10–13',
        '29 blitz Rounds 1–13',
        '30 blitz Rounds 14–19, finals',
      ]);
      expect(_read(lanes.last), [
        '26 rapid Rounds 1–4',
        '27 rapid Rounds 5–8',
        '28 rapid Rounds 9–11',
        '29 blitz Rounds 1–10',
        '30 blitz Rounds 11–15, finals',
      ]);
    });

    test('lists each round once, though two board sections play it', () {
      // Both board sections of Rapid and of Blitz, and the finals.
      expect(lanes.first.tourIds, hasLength(5));
      expect(lanes.first.days.first.rounds.map((round) => round.name), [
        for (var n = 1; n <= 5; n++) 'Round $n',
      ]);
      // A final of several games is one entry, at its first game.
      final finals = lanes.first.days.last.rounds.last;
      expect(finals.name, 'Finals');
      expect(finals.startsAt!.toUtc(), DateTime.utc(2026, 12, 30, 16, 17));
    });

    test('gives every group its own name in the picker', () {
      final labels =
          tournamentCategoryLabels(
            categories,
            eventName: kWorldRapidBlitzName,
          ).values;
      expect(labels.toSet(), hasLength(8));
      expect(
        labels,
        containsAll([
          'Rapid | Women',
          'Rapid | Open | Boards 1-30',
          'Blitz | Stage 1 | Women',
          'Blitz | Stage 1 | Open | Boards 1-30',
          'Blitz | Stage 2 | Open',
        ]),
      );
    });
  });

  test('the picker reads the shared name off the categories themselves', () {
    expect(
      distinctCategoryLabels([
        'World Rapid & Blitz Blitz | Stage 1 | Women',
        'World Rapid & Blitz | Rapid | Women',
      ], eventName: 'World Rapid and Blitz'),
      ['Blitz | Stage 1 | Women', 'Rapid | Women'],
    );
  });

  test('the picker keeps the short names while they differ', () {
    expect(
      tournamentCategoryLabels([
        _category('Festival 2027 | Group Stage | A'),
        _category('Festival 2027 | Group Stage | B'),
      ], eventName: 'Festival 2027').values,
      ['A', 'B'],
    );
  });

  test('one schedule for groups that play at the same times', () {
    final start = DateTime(2026, 12, 26, 9);
    final lanes = buildEventSchedule(
      categories: [
        _category('Navidad | Open'),
        _category('Navidad | Cerrado A (GM)'),
      ],
      roundsByTourId: {
        for (final id in ['Navidad | Open', 'Navidad | Cerrado A (GM)'])
          id: [_round(id, 'Round 1', start)],
      },
      groupName: 'Navidad',
    );
    expect(lanes, hasLength(1));
    expect(lanes.single.label, isNull);
    expect(lanes.single.tourIds, hasLength(2));
    expect(_read(lanes.single), ['26 classical Round 1']);
  });

  test('a side event open to everybody is in every group', () {
    final blitz = DateTime(2027, 1, 1, 20);
    final lanes = buildEventSchedule(
      categories: [
        _category('Staufer | Open A'),
        _category('Staufer | Open B'),
        _category('Staufer | Blitz', tc: '3 min + 2 sec / move'),
      ],
      roundsByTourId: {
        'Staufer | Open A': [
          _round('Staufer | Open A', 'Round 1', DateTime(2027, 1, 2, 10)),
        ],
        'Staufer | Open B': [
          _round('Staufer | Open B', 'Round 1', DateTime(2027, 1, 2, 16)),
        ],
        // Only the first round has a time; the rest are the same evening.
        'Staufer | Blitz': [
          _round('Staufer | Blitz', 'Round 1', blitz),
          for (var n = 2; n <= 9; n++)
            _round('Staufer | Blitz', 'Round $n', null),
        ],
      },
      groupName: 'Staufer',
    );
    expect(lanes.map((lane) => lane.label), ['Open A', 'Open B']);
    for (final lane in lanes) {
      expect(_read(lane), ['1 blitz Rounds 1–9', '2 classical Round 1']);
      expect(lane.days.first.startsAt, blitz);
    }
  });

  test('a classical event with one timed round is not all played that day', () {
    final lanes = buildEventSchedule(
      categories: [_category('Open')],
      roundsByTourId: {
        'Open': [
          _round('Open', 'Round 1', DateTime(2027, 1, 2, 10)),
          for (var n = 2; n <= 9; n++) _round('Open', 'Round $n', null),
        ],
      },
    );
    expect(_read(lanes.single), ['2 classical Round 1']);
  });

  test('a day whose only timed round has no name is left out', () {
    final lanes = buildEventSchedule(
      categories: [_category('Blitz', tc: '3 min + 2 sec / move')],
      roundsByTourId: {
        'Blitz': [
          _round('Blitz', ' ', DateTime(2027, 1, 2, 10)),
          _round('Blitz', 'Round 2', null),
        ],
      },
    );
    expect(lanes.single.days, isEmpty);
  });

  test('a name with two time controls gives none', () {
    TimeControlBucket? kind(String name) =>
        buildEventSchedule(
          categories: [_category(name, id: 'one', tc: 'see website')],
          roundsByTourId: {
            'one': [_round('one', 'Round 1', DateTime(2027, 1, 2, 10))],
          },
        ).single.days.single.kind;
    expect(kind('Saint Louis Rapid & Blitz'), isNull);
    expect(kind('Saint Louis Rapid & Blitz | Rapid'), TimeControlBucket.rapid);
  });

  test('three stages in a day read as a range', () {
    final lanes = buildEventSchedule(
      categories: [_category('Cup')],
      roundsByTourId: {
        'Cup': [
          for (final (hour, name)
              in ['Quarterfinals', 'Semifinals', 'Finals'].indexed)
            _round('Cup', name, DateTime(2027, 1, 2, 10 + hour)),
        ],
      },
    );
    expect(lanes.single.days.single.summary, 'Quarterfinals – finals');
  });

  test('the Section box drops only the name every section shares', () {
    expect(
      eventSectionLabels([
        'X | Group Stage | A',
        'X | Group Stage | B',
        'X | Knockout',
        'X | Combined',
      ]),
      ['Group Stage | A', 'Group Stage | B', 'Knockout', 'X | Combined'],
    );
    // Nothing shared, nothing dropped.
    expect(eventSectionLabels(['Rapid | Open', 'Blitz | Women']), [
      'Rapid | Open',
      'Blitz | Women',
    ]);
    expect(eventSectionLabels(['Only one | Open']), ['Only one | Open']);
    // Real names of December 2026. Whole, the box cut them all to the same.
    expect(
      eventSectionLabels([
        'XLV Memoriał Szachowy Ludwika Zamenhofa 2026, Grupa A',
        'XLV Memoriał Szachowy Ludwika Zamenhofa 2026, Grupa B',
      ]),
      ['Grupa A', 'Grupa B'],
    );
    expect(
      eventSectionLabels([
        'Bringas Chess Monterrey 2026|Libre',
        'Bringas Chess Monterrey 2026|Sub 12',
      ]),
      ['Libre', 'Sub 12'],
    );
    const bengbu = [
      'Chess Open (Bengbu, Anhui) 2026 Group A',
      'Chess Open (Bengbu, Anhui) 2026 Group B',
    ];
    expect(eventSectionLabels(bengbu), bengbu);
    // Every way organizers join the two names.
    expect(
      eventSectionLabels([
        'Hong Kong International Open 2026 - Open',
        'Hong Kong International Open 2026 - Challengers A',
      ]),
      ['Open', 'Challengers A'],
    );
    expect(
      eventSectionLabels(['Classic 2026: Masters', 'Classic 2026: Swiss']),
      ['Masters', 'Swiss'],
    );
    expect(
      eventSectionLabels([
        '4NCL 2026-2027 Division 1',
        '4NCL 2026-2027 Division 2',
      ], eventName: '4NCL 2026-2027'),
      ['Division 1', 'Division 2'],
    );
  });

  test('a start says whether an event can still be ahead', () {
    final now = DateTime.utc(2026, 12, 26, 12);
    expect(mayStillStart('2026-12-26', now: now), isTrue);
    expect(mayStillStart('2026-12-26T11:30:00.000Z', now: now), isTrue);
    expect(mayStillStart('2026-12-26T10:30:00.000Z', now: now), isFalse);
    expect(mayStillStart('2026-12-12', now: now), isFalse);
    expect(mayStillStart(null, now: now), isTrue);
  });

  test('a round without a name is left out, and its day with it', () {
    final lanes = buildEventSchedule(
      categories: [_category('Blitz', tc: '3 min + 2 sec / move')],
      roundsByTourId: {
        'Blitz': [
          _round('Blitz', '', DateTime(2027, 1, 1, 10)),
          _round('Blitz', 'Round 1', DateTime(2027, 1, 2, 10)),
          _round('Blitz', 'Round 2', null),
        ],
      },
    );
    expect(_read(lanes.single), ['2 blitz Rounds 1–2']);
  });

  test('rounds without a day are left out', () {
    final lanes = buildEventSchedule(
      categories: [_category('League')],
      roundsByTourId: {
        'League': [_round('League', 'Round 1', null)],
      },
    );
    expect(lanes.single.days, isEmpty);
  });

  test('an unreadable clock leaves the time control out', () {
    final lanes = buildEventSchedule(
      categories: [_category('League', tc: 'see website')],
      roundsByTourId: {
        'League': [_round('League', 'Round 1', DateTime(2027, 1, 2, 10))],
      },
    );
    expect(lanes.single.days.single.kind, isNull);
  });

  group('before the start', () {
    final now = DateTime(2026, 12, 21, 21);
    final early = _category('Early', dates: [DateTime(2026, 12, 26, 9)]);
    final late = _category('Late', dates: [DateTime(2026, 12, 29, 9)]);

    test('covers every group until one has started', () {
      final before = _before([early, late], 'Late', now)!;
      expect(before.tourIdsKey.split(','), ['Early', 'Late']);
      expect(before.startsAt, DateTime(2026, 12, 26, 9));
    });

    test('then only a group whose own play is still ahead', () {
      final during = DateTime(2026, 12, 27);
      final before = _before([early, late], 'Late', during)!;
      expect(before.tourIdsKey.split(','), ['Late']);
      expect(_before([early, late], 'Early', during), isNull);
    });

    test('a stage without a date has not started either', () {
      final finals = _category('Finals');
      final before = _before([early, late, finals], 'Late', now)!;
      expect(before.tourIdsKey.split(','), ['Early', 'Late', 'Finals']);
      expect(before.startsAt, DateTime(2026, 12, 26, 9));
      expect(_before([early, late, finals], 'Finals', now), isNull);
    });

    test('is over for a group in play before its planned start', () {
      EventBeforeStart? read(String selected, String live) =>
          resolveEventBeforeStart(
            tours: [early, late],
            selectedTourId: selected,
            now: now,
            liveTourIds: [live],
          );
      expect(read('Early', 'Early'), isNull);
      // The other group's own days are still ahead.
      expect(read('Late', 'Early')!.tourIdsKey, 'Late');
    });

    test('waits for a first round later than the date', () {
      final ceremony = DateTime(2026, 12, 26, 12);
      final firstRound = DateTime(2026, 12, 26, 15);
      EventBeforeStart? read(DateTime? first, DateTime at) =>
          resolveEventBeforeStart(
            tours: [early],
            selectedTourId: 'Early',
            now: at,
            firstRound: first,
          );
      expect(read(null, ceremony), isNull);
      expect(read(firstRound, ceremony)!.startsAt, firstRound);
      expect(read(firstRound, DateTime(2026, 12, 26, 16, 1)), isNull);
      // A round left in the past changes nothing.
      expect(read(DateTime(2026, 12, 1), ceremony), isNull);
    });

    test('waits a little for late pairings, not for ever', () {
      expect(
        _before([early], 'Early', DateTime(2026, 12, 26, 9, 30)),
        isNotNull,
      );
      expect(_before([early], 'Early', DateTime(2026, 12, 26, 10, 30)), isNull);
    });

    test('says nothing about an event without dates', () {
      expect(_before([_category('Engines')], 'Engines', now), isNull);
    });
  });
}
