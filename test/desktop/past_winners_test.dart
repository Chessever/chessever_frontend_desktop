import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:chessever/desktop/events/past_winners_source.dart';
import 'package:chessever/utils/past_winners.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const folder = 'assets/data/past_winners';
  final index = PastWinnersIndex.parse(
    File('$folder/index.json').readAsStringSync(),
  );
  PastWinnersHistory? history(
    String name, {
    int year = 2026,
    bool finished = false,
  }) {
    final event = index.eventFor([name])!;
    return PastWinners.parse(
      File('$folder/${event.file}').readAsStringSync(),
    ).forEvent(event, year: year, finished: finished);
  }

  test('an event gets the history of its own series', () {
    const events = {
      'FIDE World Rapid & Blitz Championships 2026': 'world-rapid-blitz',
      'World Rapid & World Blitz 2026': 'world-rapid-blitz',
      '46th FIDE Chess Olympiad 2026': 'olympiad',
      'Tata Steel Chess 2027 – Masters & Challengers': 'tata-steel',
      'Tata Steel Chess 2026 – Challengers': 'tata-steel',
      'Speed Chess Championship 2026 (XI)': 'speed-chess',
      'Grenke Freestyle Chess Open 2026': 'grenke',
      'Titled Tuesday Blitz, August 25 2026': 'titled-tuesday',
      'Tata Steel India Rapid & Blitz 2026': 'tata-steel-india',
      'Tata Steel Chess India 2027': 'tata-steel-india',
      'Norway Chess 2026': 'norway-chess',
      'London Chess Classic 2026': 'london-chess-classic',
      'GCT: Sinquefield Cup 2026': 'sinquefield',
      'FIDE Candidates 2026': 'candidates',
      '59th Biel International Chess Festival 2026': 'biel',
      'FIDE World Championship Match 2026': 'world-championship',
      'FIDE Women’s World Chess Championship 2025': 'womens-world-championship',
      '2026 U.S. Chess Championships': 'us-championship',
      'The Superfinals of the 79th Russian Championship':
          'russian-championship',
      'President Cup 2026 · Tashkent': 'president-cup',
      'German Schachbundesliga 2026/27': 'german-bundesliga',
      '1. Bundesliga Austria 2026/2027': 'austrian-bundesliga',
      'European Chess Club Cup 2026 — Open and Women': 'european-club-cup',
      '25th European Women\'s Chess Championship 2026': 'european-women',
      'FIDE World Senior Chess Championships 2026': 'world-senior',
      'FIDE World Junior U20 Championships 2027': 'world-junior',
      'Global Chess League Season 4': 'global-chess-league',
      'German Women\'s Bundesliga 2026/27 (1. Frauenbundesliga)':
          'german-womens-bundesliga',
      'European Team Chess Championship 2025': 'european-team',
      'XVII Campeonato Continental Femenino de Ajedrez de Las Américas 2026':
          'american-continental-women',
    };
    for (final MapEntry(key: name, value: rule) in events.entries) {
      expect(index.eventFor([name])?.id, rule, reason: name);
    }
  });

  test('an event with a similar name gets none', () {
    const events = [
      'FIDE World Rapid and Blitz U7-U17 Chess Championships 2026',
      'FIDE World Rapid & Blitz Team Championships 2025',
      'FIDE World Junior Rapid & Blitz Championships 2026',
      '3rd FIDE Chess Olympiad for People with Disabilities 2026',
      '2026 Mind Sports Olympiad London Rapid',
      'Nigeria Chess Olympiad Qualifiers 2026',
      'FIDE World Youth U16 Chess Olympiad 2025',
      'Tata Steel Asian Junior Championship',
      'Norway Chess Open 2026',
      '2022 Norway Chess Blitz',
      'London Chess Classic 2026: Pro Biz Cup',
      '2026 London Chess Classic Super Rapidplay',
      '2026 South Australian Championships + Candidates',
      '58th International Chess Festival Biel (Open)',
      'Bavarian International Chess Festival 2026',
      'ACF FIDE World Cup Qualifier',
      'IPCA World Chess Championship 2026',
      "2026 President's Cup: National College Chess Championship",
      'Vugar Gashimov Open 2026',
      'American Cup 2026 | Blitz',
      '2. German Women\'s Bundesliga 2024/25',
      '2. Bundesliga Nord',
      'Freestyle Friday Finals',
      '5th IPCA European Individual Chess Championship 2025',
      'Aeroflot Open 2026 (Legends)',
      'Campeonato de España 2026',
      '2026 U.S. Junior Championships',
    ];
    for (final name in events) {
      expect(index.eventFor([name])?.id, isNull, reason: name);
    }
  });

  test('a youth event under the name of the main one gets none', () {
    expect(
      PastWinnersIndex.isYouthOnly([
        'Austrian Championships 2025 | U16-Girls',
        'Austrian Championships 2025 | M U18',
        'British Chess Championships 2023 | Under 16, 14, 12, 10, 8',
      ]),
      isTrue,
    );
    expect(
      PastWinnersIndex.isYouthOnly(['Open', 'Women', 'U20 2024']),
      isFalse,
    );
    expect(
      PastWinnersIndex.isYouthOnly(['4NCL Division 1 2025-2026']),
      isFalse,
    );
    expect(PastWinnersIndex.isYouthOnly([]), isFalse);
  });

  test("this year's winner waits until the event has finished", () {
    int newest(PastWinnersHistory? shown) =>
        shown!.tabs.first.editions.first.year;
    expect(newest(history('Tata Steel Chess 2026')), 2025);
    expect(newest(history('Tata Steel Chess 2026', finished: true)), 2026);
    // An older event's page never tells who won later.
    expect(
      newest(history('Tata Steel Chess 2025', year: 2025, finished: true)),
      2025,
    );
    // Only its own result: not a history yet.
    expect(
      history('Jerusalem Masters 2025', year: 2025, finished: true),
      isNull,
    );
  });

  test('a title shows its winner on its own last day', () {
    // The rapid titles are decided two days before the blitz ones.
    final event =
        PastWinnersIndex.parse(
          '''
{"events":[{"id":"x","file":"x.json","match":["world rapid blitz"],"tabs":[
["r","Rapid","Open"],["b","Blitz","Open"]]}]}''',
        ).eventFor(['World Rapid & Blitz 2026'])!;
    final file = PastWinners.parse('''
{"players":{},"series":{
"r":{"name":"R","editions":[
{"year":2026,"end":"2026-12-28","winners":[{"name":"New"}]},
{"year":2025,"winners":[{"name":"Old"}]},{"year":2024,"winners":[]}]},
"b":{"name":"B","editions":[
{"year":2026,"end":"2026-12-30","winners":[{"name":"New"}]},
{"year":2025,"winners":[{"name":"Old"}]},{"year":2024,"winners":[]}]}}}''');
    List<int> newest(int day) => [
      for (final tab
          in file
              .forEvent(
                event,
                year: 2026,
                finished: false,
                now: DateTime.utc(2026, 12, day, 18),
              )!
              .tabs)
        tab.editions.first.year,
    ];
    expect(newest(27), [2025, 2025]);
    expect(newest(28), [2026, 2025]);
    expect(newest(30), [2026, 2026]);
  });

  test('a league page never shows the season after its own', () {
    List<String?> seasons(String name, DateTime until, {bool over = true}) {
      final event = index.eventFor([name])!;
      final file = File('$folder/${event.file}').readAsStringSync();
      return [
        for (final row in PastWinners.parse(file)
            .forEvent(event, year: until.year, finished: over, until: until)!
            .tabs
            .first
            .editions
            .take(1))
          row.label,
      ];
    }

    // One round in the spring of its season.
    expect(seasons('SGM 2024-2025', DateTime(2025, 2, 22)), ['2024/25']);
    // A new season under way, and one that still has its final weekend.
    expect(
      seasons('German Bundesliga 2026/27', DateTime(2027, 4, 4), over: false),
      ['2025/26'],
    );
    expect(
      seasons('German Bundesliga 2025/26', DateTime(2026, 4, 26), over: false),
      ['2024/25'],
    );
    // A weekend in autumn: the last season ended in spring.
    expect(
      seasons('German Bundesliga 2025/26', DateTime(2025, 11, 9), over: false),
      ['2024/25'],
    );
    // Over two years because of the pandemic.
    expect(seasons('German Bundesliga', DateTime(2020, 10, 4)), ['2018/19']);
  });

  test('an event held several times a year never tells who won later', () {
    final event =
        PastWinnersIndex.parse('''
{"events":[{"id":"x","file":"x.json","names":["club open may"],
"tabs":[["x",null,null]]}]}''').eventFor(['Club Open May 2026'])!;
    final shown =
        PastWinners.parse('''
{"players":{},"series":{"x":{"name":"Club Open","own":true,"editions":[
{"year":2026,"end":"2026-07-04","winners":[{"name":"July"}]},
{"year":2026,"end":"2026-05-04","winners":[{"name":"May"}]},
{"year":2026,"end":"2026-03-04","winners":[{"name":"May"}]}]}}}''')
            .forEvent(
              event,
              year: 2026,
              finished: true,
              until: DateTime.utc(2026, 5, 4, 9),
            )!
            .tabs
            .single;
    expect(
      [for (final e in shown.editions) e.winners.single.name],
      ['May', 'May'],
    );
    // Who won before our broadcasts is unknown, so no title is counted.
    expect(shown.editions.first.winners.single.titles, isNull);
    expect(shown.record, isNull);
  });

  test("last year's event played in January shows its own winner", () {
    final event =
        PastWinnersIndex.parse('''
{"events":[{"id":"x","file":"x.json","names":["club open"],
"tabs":[["x",null,null]]}]}''').eventFor(['Club Open 2025'])!;
    final file = PastWinners.parse('''
{"players":{},"series":{"x":{"name":"Club Open","editions":[
{"year":2026,"end":"2026-01-09","winners":[{"name":"January"}]},
{"year":2025,"winners":[{"name":"Older"}]},
{"year":2024,"winners":[{"name":"Before"}]},
{"year":2023,"winners":[{"name":"Before"}]}]}}}''');
    String newest(DateTime until, {bool finished = true}) =>
        file
            .forEvent(event, year: 2025, finished: finished, until: until)!
            .tabs
            .single
            .editions
            .first
            .winners
            .single
            .name;
    expect(newest(DateTime.utc(2026, 1, 9, 15)), 'January');
    expect(newest(DateTime.utc(2026, 1, 9, 15), finished: false), 'Before');
    // Played in December: next January's winner stays out.
    expect(newest(DateTime.utc(2025, 12, 28, 15)), 'Older');
  });

  // A finished year, so that a new champion changes nothing here.
  PastWinnersHistory doha() =>
      history('World Rapid & World Blitz 2025', year: 2025, finished: true)!;

  test('World Rapid & Blitz keeps its four titles apart', () {
    final shown = doha();
    expect(
      [for (final tab in shown.tabs) (tab.speed, tab.group)],
      [
        ('Rapid', 'Open'),
        ('Blitz', 'Open'),
        ('Rapid', 'Women'),
        ('Blitz', 'Women'),
      ],
    );
    String first(String? section) =>
        shown.tabFor(section).editions.first.winners.first.name;
    const event = 'FIDE World Rapid & Blitz Championships 2025';
    expect(first('$event | Rapid | Open'), 'Magnus Carlsen');
    expect(first('$event | Rapid | Women'), 'Aleksandra Goryachkina');
    expect(first('$event | Blitz | Women'), 'Bibisara Assaubayeva');
    expect(
      shown.tabFor('$event | Blitz | Open').name,
      'World Blitz Championship',
    );
    expect(shown.tabFor(null).name, 'World Rapid Championship');
    expect(shown.tabFor(event).name, 'World Rapid Championship');
  });

  test('a side group shows its own winners', () {
    final tata = history('Tata Steel Chess 2026', finished: true)!;
    String first(String section) =>
        tata.tabFor(section).editions.first.winners.single.name;
    expect(first('Tata Steel Chess 2026 | Masters'), 'Nodirbek Abdusattorov');
    expect(first('Tata Steel Chess 2026 | Challengers'), 'Andy Woodward');
    String? group(String section) =>
        history('Polish Championship 2025')!.tabFor(section).group;
    expect(group('Turniej Indywidualny Kobiet'), 'Women');
    expect(group('Turniej Indywidualny OPEN'), 'Open');
    expect(group('Campeonato Absoluto y Femenino'), 'Open');
    expect(group('Championships Open and Women'), 'Open');
  });

  group('the server comes first', () {
    Map<String, dynamic> answer(String winner) => {
      'v': 1,
      'event': 'club-open',
      'tabs': [
        ['club', null, null],
      ],
      'series': {
        'club': {
          'name': 'Club Open',
          'editions': [
            for (final year in [2026, 2025])
              {
                'year': year,
                'winners': [
                  {'name': winner},
                ],
              },
          ],
        },
      },
      'players': <String, dynamic>{},
    };
    PastWinnersAnswer read(String winner) =>
        PastWinnersAnswer.parse(answer(winner))!;
    String? shown(PastWinnersAnswer answer) =>
        answer
            .history(year: 2026, finished: true)
            ?.tabs
            .first
            .editions
            .first
            .winners
            .single
            .name;
    Future<PastWinnersAnswer> resolve({
      required Future<Object?> Function() server,
      Object? last,
      List<Object>? kept,
    }) => resolvePastWinners(
      server: server,
      lastAnswer: () async => last,
      keep: (answer) async => kept?.add(answer),
      builtIn: () async => read('Built in'),
      patience: const Duration(milliseconds: 20),
    );

    test('its answer wins over the lists of the release', () async {
      final kept = <Object>[];
      final got = await resolve(
        server: () async => answer('Server'),
        kept: kept,
      );
      expect(shown(got), 'Server');
      expect(kept, hasLength(1));
    });

    test('its explicit none hides what the release would show', () async {
      final got = await resolve(server: () async => {'v': 1, 'none': true});
      expect(shown(got), isNull);
      expect(got.fromServer, isTrue);
    });

    test('a list chosen for the event says so', () async {
      final chosen = {...answer('Chosen'), 'linked': true, 'tab': 'Women'};
      final got = await resolve(server: () async => chosen);
      expect((got.linked, got.tab), (true, 'Women'));
      expect(read('By name').linked, isFalse);
    });

    test('without it the last good answer shows, then the release', () async {
      Future<Object?> down() => Future.error(StateError('offline'));
      expect(shown(await resolve(server: down, last: answer('Last'))), 'Last');
      expect(shown(await resolve(server: down)), 'Built in');
      expect(shown(await resolve(server: down, last: 'broken')), 'Built in');
    });

    test('an odd answer is no answer', () async {
      for (final odd in [
        null,
        'text',
        <String, dynamic>{},
        {...answer('X'), 'v': 2},
        {...answer('X'), 'tabs': <Object>[]},
        {...answer('X'), 'series': <String, dynamic>{}},
        {...answer('X')}..update(
          'series',
          (_) => {
            'club': {
              'name': 'Club Open',
              'editions': [
                {'year': 'last year'},
              ],
            },
          },
        ),
      ]) {
        final got = await resolve(server: () async => odd);
        expect(shown(got), 'Built in', reason: '$odd');
      }
    });

    test('a late answer is kept and does not change the open page', () async {
      final late = Completer<Object?>();
      final kept = <Object>[];
      final got = await resolve(server: () => late.future, kept: kept);
      expect(shown(got), 'Built in');
      late.complete(answer('Late'));
      await pumpEventQueue();
      expect(kept, hasLength(1));
    });

    test('the kept answers stay small and drop the oldest first', () {
      final now = DateTime(2026, 12, 25);
      String? stored;
      for (var i = 0; i < 20; i++) {
        stored = PastWinnersCache.add(stored, 'event$i', {
          'v': 1,
          'text': 'x' * 8000,
        }, now.add(Duration(minutes: i)));
      }
      final entries = jsonDecode(stored!) as Map<String, dynamic>;
      expect(stored.length, lessThanOrEqualTo(64 * 1024));
      expect(entries.keys, contains('event19'));
      expect(entries.keys, isNot(contains('event0')));
      final month = now.add(const Duration(days: 40));
      expect(
        jsonDecode(PastWinnersCache.add(stored, 'new', {'v': 1}, month)),
        hasLength(1),
      );
    });
  });

  test('titles are counted from the first, shared ones for each winner', () {
    final rapid = doha().tabs.first;
    expect(rapid.editions.first.winners.single.titles, 6);
    expect(rapid.record!.names, ['Magnus Carlsen']);
    expect(rapid.record!.titles, 6);
    final blitz = doha().tabs[1];
    final shared = blitz.editions.firstWhere((e) => e.year == 2024);
    expect(
      [for (final winner in shared.winners) winner.name],
      ['Magnus Carlsen', 'Ian Nepomniachtchi'],
    );
  });

  test('the World Championship tells both titles and counts neither', () {
    final match =
        history(
          'FIDE World Championship Match 2026',
          finished: true,
        )!.tabs.single;
    expect(match.editions.first.winners.single.name, 'Javokhir Sindarov');
    expect(match.editions.first.score, '7½-5½');
    expect(match.record, isNull);
    expect(
      {
        for (final edition in match.editions.where((e) => e.year == 1993))
          edition.winners.single.name: edition.note,
      },
      {
        'Garry Kasparov': 'Classical (PCA) title',
        'Anatoly Karpov': 'FIDE title',
      },
    );
    expect(match.editions.firstWhere((e) => e.year == 1984).winners, isEmpty);
  });
}
