import 'package:flutter_test/flutter_test.dart';

import 'package:chessever/desktop/reports/reports_query.dart';

void main() {
  group('ReportsQuery normalization', () {
    test('empty query is default', () {
      expect(ReportsQuery.empty.isDefault, isTrue);
      expect(ReportsQuery.empty.hasFilters, isFalse);
      expect(ReportsQuery.empty.queryKey, '/app/reports');
    });

    test('types keep only known keys in contract order', () {
      final query = ReportsQuery(
        types: ['marathon', 'brilliant', 'nope', 'brilliant', 'deadlock'],
      );
      expect(query.types, ['brilliant', 'marathon']);
    });

    test('colour and player results need a player', () {
      final without = ReportsQuery(color: 'white', playerResults: ['win']);
      expect(without.color, isNull);
      expect(without.playerResults, isEmpty);
      final withPlayer = ReportsQuery(
        fideId: 1503014,
        color: 'white',
        playerResults: ['loss', 'win'],
      );
      expect(withPlayer.color, 'white');
      expect(withPlayer.playerResults, ['win', 'loss']);
    });

    test('query trims, clamps length and word count', () {
      expect(ReportsQuery(q: '  magnus   carlsen ').q, 'magnus   carlsen');
      final many = List.generate(20, (i) => 'w$i').join(' ');
      expect(ReportsQuery(q: many).q.split(' '), hasLength(16));
      expect(ReportsQuery(q: 'a' * 250).q.length, 200);
    });

    test('time controls accept classical, drop the all-three selection', () {
      expect(ReportsQuery(timeControls: ['classical', 'rapid']).timeControls, [
        'standard',
        'rapid',
      ]);
      expect(
        ReportsQuery(timeControls: ['standard', 'rapid', 'blitz']).timeControls,
        isEmpty,
      );
    });

    test('ECO normalizes, validates and sorts', () {
      expect(normalizeReportEco('b9-c1'), 'B90-C19');
      expect(normalizeReportEco('B90, B2-B9, ?'), '?,B20-B99,B90');
      expect(normalizeReportEco('b2-c'), 'B20-C99');
      expect(normalizeReportEco('B99-B20'), '');
      expect(normalizeReportEco('F90'), '');
      expect(reportEcoIsValid(''), isTrue);
      expect(reportEcoIsValid('B2-B9,?'), isTrue);
      expect(reportEcoIsValid('B99-B20'), isFalse);
      expect(reportEcoTokens('?,B20-B99'), ['?', 'B20-B99']);
    });

    test('rating swaps bounds and clamps to 0..3500', () {
      final query = ReportsQuery(ratingMin: 2800, ratingMax: 2400);
      expect(query.ratingMin, 2400);
      expect(query.ratingMax, 2800);
      expect(ReportsQuery(ratingMin: 5000).ratingMin, 3500);
      expect(ReportsQuery(ratingBasis: 'weird').ratingBasis, 'average');
    });

    test('dates swap reversed bounds and strip time', () {
      final query = ReportsQuery(
        dateFrom: DateTime.utc(2026, 10, 31, 15, 30),
        dateTo: DateTime.utc(2026, 10, 1),
      );
      expect(query.dateFrom, DateTime.utc(2026, 10, 1));
      expect(query.dateTo, DateTime.utc(2026, 10, 31));
    });

    test('player name is display data only', () {
      final plain = ReportsQuery(fideId: 1503014);
      final named = ReportsQuery(fideId: 1503014, playerName: 'Carlsen');
      expect(named, plain);
      expect(named.hashCode, plain.hashCode);
      expect(named.queryKey, plain.queryKey);
      expect(named.toQueryParameters().containsKey('name'), isFalse);
    });

    test('active filter count covers each dimension, not search', () {
      final query = ReportsQuery(
        q: 'carlsen',
        types: ['brilliant'],
        fideId: 1503014,
        color: 'black',
        playerResults: ['win'],
        timeControls: ['blitz'],
        eco: 'B90',
        ratingMin: 2500,
        feds: ['NOR'],
        titles: ['GM'],
        dateFrom: DateTime.utc(2026, 10, 1),
      );
      // One type is a tab, not a filter; several types are one.
      expect(query.activeFilterCount, 9);
      expect(query.hasAnyNarrowing, isTrue);
      expect(ReportsQuery(q: 'x').activeFilterCount, 0);
      expect(ReportsQuery(types: ['brilliant']).activeFilterCount, 0);
      expect(ReportsQuery(types: ['brilliant']).hasAnyNarrowing, isFalse);
      expect(
        ReportsQuery(types: ['brilliant', 'comeback']).activeFilterCount,
        1,
      );
    });
  });

  group('address codec', () {
    test('default query is the bare path', () {
      expect(reportsQueryUri(ReportsQuery.empty).toString(), '/app/reports');
    });

    test('single type is the path segment', () {
      final query = ReportsQuery(types: ['missed_chance']);
      expect(reportsQueryUri(query).toString(), '/app/reports/missed_chance');
      expect(parseReportsQuery(Uri.parse('/app/reports/missed_chance')), query);
    });

    test('several types use types= under all', () {
      final query = ReportsQuery(types: ['brilliant', 'missed_chance']);
      final uri = reportsQueryUri(query);
      expect(uri.path, '/app/reports/all');
      expect(uri.queryParameters['types'], 'missed_chance,brilliant');
      expect(parseReportsQuery(uri), query);
    });

    test('every key round-trips', () {
      final query = ReportsQuery(
        q: 'carlsen sicilian',
        types: ['brilliant', 'comeback'],
        fideId: 1503014,
        playerName: 'Carlsen, Magnus',
        color: 'black',
        playerResults: ['win', 'draw'],
        timeControls: ['rapid', 'blitz'],
        eco: '?,B20-B99',
        ratingMin: 2500,
        ratingMax: 2800,
        ratingBasis: 'max',
        feds: ['NOR', 'USA'],
        titles: ['GM', 'IM'],
        dateFrom: DateTime.utc(2026, 10, 1),
        dateTo: DateTime.utc(2026, 10, 31),
      );
      final uri = reportsQueryUri(query);
      final parsed = parseReportsQuery(uri);
      expect(parsed, query);
      expect(parsed.playerName, isNull);
      expect(parsed.q, 'carlsen sicilian');
    });

    test('absolute results round-trip without a player', () {
      final query = ReportsQuery(results: ['white', 'draw']);
      final uri = reportsQueryUri(query);
      expect(uri.queryParameters['result'], 'white,draw');
      expect(parseReportsQuery(uri), query);
    });

    test('a single day keeps the legacy date key', () {
      final query = ReportsQuery(
        types: ['brilliant'],
        dateFrom: DateTime.utc(2026, 10, 20),
        dateTo: DateTime.utc(2026, 10, 20),
      );
      final uri = reportsQueryUri(query);
      expect(uri.queryParameters['date'], '2026-10-20');
      expect(uri.queryParameters.containsKey('from'), isFalse);
      expect(parseReportsQuery(uri), query);
    });

    test('each key validates on its own', () {
      final parsed = parseReportsQuery(
        Uri.parse(
          '/app/reports/deadlock?q=carlsen&player=abc&color=white'
          '&result=win,black&tc=classical,nonsense&eco=Z9'
          '&elo=2800-2400&basis=max&from=2026-10-31&to=2026-10-01'
          '&fed=nor,,usa&title=gm&unknown=1',
        ),
      );
      expect(parsed.types, isEmpty);
      expect(parsed.q, 'carlsen');
      expect(parsed.fideId, isNull);
      expect(parsed.color, isNull);
      expect(parsed.results, ['black']);
      expect(parsed.timeControls, ['standard']);
      expect(parsed.eco, '');
      expect(parsed.ratingMin, 2400);
      expect(parsed.ratingMax, 2800);
      expect(parsed.ratingBasis, 'max');
      expect(parsed.dateFrom, DateTime.utc(2026, 10, 1));
      expect(parsed.dateTo, DateTime.utc(2026, 10, 31));
      expect(parsed.feds, ['NOR', 'USA']);
      expect(parsed.titles, ['GM']);
    });

    test('legacy date wins over from and to', () {
      final parsed = parseReportsQuery(
        Uri.parse('/app/reports?date=2026-10-20&from=2026-01-01&to=2026-02-01'),
      );
      expect(parsed.dateFrom, DateTime.utc(2026, 10, 20));
      expect(parsed.dateTo, DateTime.utc(2026, 10, 20));
    });

    test('elo accepts open ends and a bare minimum', () {
      expect(
        parseReportsQuery(Uri.parse('/app/reports?elo=2400-')).ratingMin,
        2400,
      );
      expect(
        parseReportsQuery(Uri.parse('/app/reports?elo=2400-')).ratingMax,
        isNull,
      );
      expect(
        parseReportsQuery(Uri.parse('/app/reports?elo=-2700')).ratingMin,
        isNull,
      );
      expect(
        parseReportsQuery(Uri.parse('/app/reports?elo=-2700')).ratingMax,
        2700,
      );
      expect(
        parseReportsQuery(Uri.parse('/app/reports?elo=2400')).ratingMin,
        2400,
      );
    });

    test('invalid dates are dropped', () {
      expect(
        parseReportsQuery(Uri.parse('/app/reports?date=2026-02-30')).isDefault,
        isTrue,
      );
      expect(
        parseReportsQuery(Uri.parse('/app/reports?from=2026-1-1')).isDefault,
        isTrue,
      );
    });

    test('result is absolute and presult is the player\'s own', () {
      final parsed = parseReportsQuery(
        Uri.parse('/app/reports?result=win,draw'),
      );
      expect(parsed.results, ['draw']);
      expect(parsed.playerResults, isEmpty);
      final both = parseReportsQuery(
        Uri.parse('/app/reports?player=1503014&result=black&presult=win,x'),
      );
      expect(both.results, ['black']);
      expect(both.playerResults, ['win']);
      // A player result needs the player.
      expect(
        parseReportsQuery(Uri.parse('/app/reports?presult=win')).playerResults,
        isEmpty,
      );
      final query = ReportsQuery(
        fideId: 1503014,
        results: ['white'],
        playerResults: ['win', 'draw'],
      );
      expect(
        reportsQueryUri(query).toString(),
        '/app/reports/all?player=1503014&result=white&presult=win%2Cdraw',
      );
      expect(parseReportsQuery(reportsQueryUri(query)), query);
    });
  });

  group('server limits and lenient address reads', () {
    test('words are counted after the server fold and cut at 16', () {
      final query = ReportsQuery(
        q: '1.e4 e5 2.Nf3 Nc6 3.Bb5 a6 4.Ba4 Nf6 5.O-O Be7 6.Re1 b5',
      );
      expect(query.q, '1.e4 e5 2.Nf3 Nc6 3.Bb5 a6 4.Ba4 Nf6 5.O-O Be7 6.');
      final words =
          RegExp(
            r'[\p{L}\p{N}\p{M}]+',
            unicode: true,
          ).allMatches(query.q).map((m) => m.group(0)!.toLowerCase()).toSet();
      expect(words.length, lessThanOrEqualTo(kReportsQueryMaxWords));
      // Repeated words count once.
      final repeated = ReportsQuery(q: List.filled(20, 'carlsen').join(' '));
      expect(repeated.q.split(' ').length, 20);
      // A hyphenated run is many words on the server.
      final hyphens = List.generate(20, (i) => 'w$i').join('-');
      expect(
        RegExp(
          r'[\p{L}\p{N}]+',
          unicode: true,
        ).allMatches(ReportsQuery(q: hyphens).q).length,
        kReportsQueryMaxWords,
      );
    });

    test('a cut at 200 characters leaves no trailing space', () {
      final query = ReportsQuery(q: '${'a' * 199} b');
      expect(query.q, 'a' * 199);
      expect(parseReportsQuery(reportsQueryUri(query)), query);
    });

    test('all three time controls are off, with or without unknown', () {
      expect(
        ReportsQuery(
          timeControls: ['standard', 'rapid', 'blitz', 'unknown'],
        ).timeControls,
        isEmpty,
      );
      expect(ReportsQuery(timeControls: ['unknown']).timeControls, ['unknown']);
      expect(
        parseReportsQuery(
          Uri.parse('/app/reports?tc=classical,rapid,blitz,unknown'),
        ).isDefault,
        isTrue,
      );
    });

    test('ECO lists split on spaces and +, cap at 100, keep valid tokens', () {
      expect(ReportsQuery(eco: 'B90 C20, b2-c').eco, 'B20-C99,B90,C20');
      expect(ReportsQuery(eco: 'B20 - B99').eco, 'B20-B99');
      expect(ReportsQuery(eco: 'B90,XX').eco, '');
      expect(
        parseReportsQuery(Uri.parse('/app/reports?eco=B90+C20,XX')).eco,
        'B90,C20',
      );
      final many = [
        for (var i = 0; i < 100; i++) 'A${i.toString().padLeft(2, '0')}',
        'B00',
      ].join(',');
      expect(reportEcoTokens(ReportsQuery(eco: many).eco).length, 100);
    });

    test('the whole rating scale is no bound and basis needs a bound', () {
      expect(ReportsQuery(ratingMin: 0, ratingMax: 3500).isDefault, isTrue);
      expect(ReportsQuery(ratingBasis: 'max').isDefault, isTrue);
      expect(ReportsQuery(ratingMin: 0, ratingBasis: 'max').isDefault, isTrue);
      final bounded = ReportsQuery(ratingMin: 2500, ratingBasis: 'max');
      expect(bounded.ratingBasis, 'max');
      expect(
        parseReportsQuery(Uri.parse('/app/reports?basis=max')).isDefault,
        isTrue,
      );
    });

    test('federations are three letters and titles one to four', () {
      final query = ReportsQuery(
        feds: ['nor', 'india', 'USA'],
        titles: ['gm', 'Grandmaster', 'WGM'],
      );
      expect(query.feds, ['NOR', 'USA']);
      expect(query.titles, ['GM', 'WGM']);
      final parsed = parseReportsQuery(
        Uri.parse('/app/reports?fed=nor%20usa,india&title=gm+im'),
      );
      expect(parsed.feds, ['NOR', 'USA']);
      expect(parsed.titles, ['GM', 'IM']);
      expect(reportFedsAreValid('NOR, usa'), isTrue);
      expect(reportFedsAreValid('Norway'), isFalse);
      expect(reportTitlesAreValid('GM IM'), isTrue);
      expect(reportTitlesAreValid('Grandmaster'), isFalse);
    });

    test('an event is its tour ids, kept as written', () {
      final query = ReportsQuery(
        tourIds: ['zzTour02', 'abcTour1', 'abcTour1', 'bad id'],
        eventName: 'Fixture Open',
      );
      expect(query.tourIds, ['abcTour1', 'zzTour02']);
      expect(query.eventName, 'Fixture Open');
      expect(query.activeFilterCount, 1);
      final uri = reportsQueryUri(query);
      expect(uri.toString(), '/app/reports/all?event=abcTour1%2CzzTour02');
      final back = parseReportsQuery(uri);
      expect(back, query);
      expect(back.eventName, isNull);
      expect(ReportsQuery(eventName: 'No tours').eventName, isNull);
    });
  });
}
