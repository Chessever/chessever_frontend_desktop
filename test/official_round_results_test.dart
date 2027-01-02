import 'package:chessever/services/official_round_results.dart';
import 'package:flutter_test/flutter_test.dart';

// Deliberately synthetic fixtures; these are not saved production data.
Map<String, dynamic> tourFixture() => {
  'id': 'section-a',
  'info': {'standings': 'https://chess-results.com/tnr123.aspx?lan=1'},
  'players': [
    {'name': 'Alice, Example', 'fideId': 1001, 'startNumber': 1},
    {
      'name': 'Béla Example',
      'fideId': 1002,
      'startNumber': 2,
      'title': 'IM',
      'fed': 'HUN',
      'rank': 7,
    },
  ],
};
Map<String, dynamic> roundFixture({String result = '1-0'}) => {
  'id': 'r1',
  'tour_id': 'section-a',
  'name': 'First round',
  'slug': 'section-a-round-1',
  'pairings': {
    'format': 'individual',
    'sourceUrl': 'https://s1.chess-results.com/tnr123.aspx',
    'round_number': 1,
    'pairings': [
      <String, dynamic>{
        'white': {
          'name': 'Alice Example',
          'no': 1,
          'fideId': 1001,
          'rating': 2100,
        },
        'black': {
          'name': 'Béla Example',
          'no': 2,
          'fideId': 1002,
          'rating': 2200,
        },
        'result': result,
      },
    ],
  },
};
void main() {
  group('a tournament renumbers the field after publishing pairings', () {
    late Map<String, dynamic> tour;
    late Map<String, dynamic> round;
    late List players;
    late Map pairing;
    setUp(() {
      tour = tourFixture();
      players = tour['players'];
      players.first.addAll({'startNumber': 2, 'rating': 2100});
      players.last.addAll({'startNumber': 1, 'rating': 2200});
      round = roundFixture();
      pairing = round['pairings']['pairings'].single;
      pairing['white'] = {'name': 'Example Alice', 'no': 1, 'rating': 2100};
      pairing['black'] = {'name': 'Béla Example', 'no': 2, 'rating': 2200};
    });

    test('the complete roster keeps the result with its original player', () {
      final rows = normalizeOfficialRoundResults(tour, [round]).single.results;
      expect(rows.map((row) => row.playerFideId), ['1001', '1002']);
      expect(rows.first.opponentRating, 2200);
      expect(rows.first.points, 1);
      expect(rows.last.points, 0);
      expect(rows.last.opponentFideId, '1001');
      expect(players.first['startNumber'], 2);
    });

    test('any conflicting identity, number or rating blocks reassignment', () {
      for (final change in [
        {'no': 3},
        {'no': 2},
        {'no': 0},
        {'no': null},
        {'fideId': 1002},
        {'rating': 2101},
        {'rating': null},
        {'name': 'Example Alice Jr'},
      ]) {
        final original = pairing['white'];
        pairing['white'] = {...original, ...change};
        expect(
          normalizeOfficialRoundResults(tour, [round]),
          isEmpty,
          reason: '$change',
        );
        pairing['white'] = original;
      }
      players.last['fideId'] = 1001;
      expect(normalizeOfficialRoundResults(tour, [round]), isEmpty);
    });

    test('a partial roster cannot establish a number change', () {
      players.add({
        'name': 'Third Player',
        'no': 3,
        'startNumber': 3,
        'rating': 1900,
        'fideId': 1003,
      });
      expect(normalizeOfficialRoundResults(tour, [round]), isEmpty);
    });

  });

  test(
    'duplicate participants invalidate the whole round including unfinished duplicates',
    () {
      for (final duplicateResult in ['1-0', '*']) {
        final r = roundFixture();
        final pairs = (r['pairings'] as Map)['pairings'] as List;
        pairs.add(
          (((roundFixture(result: duplicateResult)['pairings'])
                      as Map)['pairings']
                  as List)
              .first,
        );
        expect(normalizeOfficialRoundResults(tourFixture(), [r]), isEmpty);
      }
      expect(
        normalizeOfficialRoundResults(tourFixture(), [
          roundFixture(),
          roundFixture(),
        ]),
        isEmpty,
      );
    },
  );
  test(
    'official completed scores and non-played marks map without scoring unfinished pairings',
    () {
      final marks = <String, List<double>>{
        '1-0': [1, 0],
        '0-1': [0, 1],
        '½-½': [.5, .5],
        '1/2-1/2': [.5, .5],
        '+--': [1, 0],
        '--+': [0, 1],
        '0-0': [0, 0],
        '---': [0, 0],
      };
      for (final entry in marks.entries) {
        final results =
            normalizeOfficialRoundResults(tourFixture(), [
              roundFixture(result: entry.key),
            ]).single.results;
        expect(results.map((r) => r.points), entry.value, reason: entry.key);
        expect(
          results.every((r) => r.nonPlayed),
          ['+--', '--+', '0-0', '---'].contains(entry.key),
        );
      }
      for (final unfinished in ['', '*', 'pending', '1', 'NaN']) {
        expect(
          normalizeOfficialRoundResults(tourFixture(), [
            roundFixture(result: unfinished),
          ]),
          isEmpty,
        );
      }
      for (final byeName in ['bye', 'not paired', 'Not paired bye']) {
        for (final score in ['1', '½', '0.5', '0']) {
          final round = roundFixture(result: score);
          final p =
              ((round['pairings'] as Map)['pairings'] as List).first as Map;
          p['black'] = {'name': byeName};
          final result =
              normalizeOfficialRoundResults(tourFixture(), [
                round,
              ]).single.results.single;
          expect(
            result.points,
            score == '1'
                ? 1
                : score == '0'
                ? 0
                : .5,
          );
          expect(result.nonPlayed, isTrue);
          expect(result.color, isNull);
          expect(result.opponentName, byeName);
        }
      }
    },
  );
  test(
    'only exact HTTPS Chess Results section and round provenance is trusted',
    () {
      for (final source in [
        'https://chess-results.com/tnr999.aspx',
        'http://chess-results.com/tnr123.aspx',
        'https://evil.chess-results.com/tnr123.aspx',
        'https://chess-results.com.evil.test/tnr123.aspx',
        'https://user@chess-results.com/tnr123.aspx',
        'https://chess-results.com:443/tnr123.aspx',
        'https://chess-results.com:444/tnr123.aspx',
        'https://chess-results.com/tnr123.aspx/extra',
      ]) {
        final r = roundFixture();
        (r['pairings'] as Map)['sourceUrl'] = source;
        expect(
          normalizeOfficialRoundResults(tourFixture(), [r]),
          isEmpty,
          reason: source,
        );
      }
      final mismatch = roundFixture()..['slug'] = 'round-2';
      expect(normalizeOfficialRoundResults(tourFixture(), [mismatch]), isEmpty);
      final team = roundFixture();
      (team['pairings'] as Map)['format'] = 'team';
      expect(normalizeOfficialRoundResults(tourFixture(), [team]), isEmpty);
      expect(normalizeOfficialRoundResults({}, [roundFixture()]), isEmpty);
      expect(
        normalizeOfficialRoundResults(tourFixture(), [null, {}, []]),
        isEmpty,
      );
    },
  );
  test('verified individual result retains roster and round metadata', () {
    final rounds = normalizeOfficialRoundResults(tourFixture(), [
      roundFixture(),
    ]);
    expect(rounds, hasLength(1));
    final round = rounds.single;
    expect(round.roundId, 'r1');
    expect(round.roundName, 'First round');
    expect(round.roundNumber, 1);
    expect(round.tourId, 'section-a');
    expect(round.results, hasLength(2));
    final alice = round.results.first;
    expect(alice.playerName, 'Alice, Example');
    expect(alice.playerFideId, '1001');
    expect(alice.color, 'white');
    expect(alice.points, 1);
    expect(alice.opponentName, 'Béla Example');
    expect(alice.opponentFideId, '1002');
    expect(alice.opponentRating, 2200);
    expect(alice.opponentTitle, 'IM');
    expect(alice.opponentFed, 'HUN');
    expect(alice.opponentRank, 7);
    expect(alice.nonPlayed, false);
    expect(alice.roundId, round.roundId);
    expect(round.results.last.points, 0);
    expect(round.results.last.color, 'black');
  });
}
