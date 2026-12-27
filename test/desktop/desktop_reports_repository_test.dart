import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:chessever/desktop/reports/report_game_type.dart';
import 'package:chessever/desktop/reports/reports_open.dart';
import 'package:chessever/desktop/reports/reports_providers.dart';
import 'package:chessever/desktop/reports/reports_query.dart';
import 'package:chessever/desktop/reports/reports_repository.dart';
import 'package:chessever/desktop/reports/saved_game_report.dart';
import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';

/// A finished game whose PGN carries a ChessEver verdict ($241) and an eval
/// on the same move: what the hourly report prewarm writes back.
String _reportPgn({String clock = '1:00:00', String result = '1-0'}) => '''
[Event "Fixture Open"]
[White "Carlsen, Magnus"]
[Black "Caruana, Fabiano"]
[Result "$result"]

1. e4 \$241 { [%eval 0.30] [%clk $clock] } 1... e5 { [%eval 0.20] [%clk $clock] } 2. Nf3 { [%eval 0.25] [%clk 0:59:00] } 2... Nc6 { [%eval 0.20] [%clk 0:59:00] } $result''';

/// A row shaped like the live `games` select (tours embed included).
Map<String, dynamic> _row({
  required String id,
  String status = '1-0',
  String? pgn,
  String? lastMoveTime = '2026-12-07T11:23:36.933841+00:00',
  Object? classification,
  int whiteRating = 2830,
  int blackRating = 2795,
}) => {
  'id': id,
  'pgn': pgn ?? _reportPgn(result: status),
  'round_id': 'round-1',
  'round_slug': 'round-1',
  'tour_id': 'tour-1',
  'tour_slug': 'fixture-open',
  'name': 'Carlsen - Caruana',
  'fen': 'r1bqkbnr/pppp1ppp/2n5/4p3/4P3/5N2/PPPP1PPP/RNBQKB1R w KQkq - 2 3',
  'players': [
    {'name': 'Carlsen, Magnus', 'rating': whiteRating, 'fideId': 1503014},
    {'name': 'Caruana, Fabiano', 'rating': blackRating, 'fideId': 2020009},
  ],
  'last_move': 'b8c6',
  'status': status,
  'board_nr': 1,
  'last_move_time': lastMoveTime,
  'last_clock_white': 3540,
  'last_clock_black': 3540,
  'eco': 'C44',
  'opening_name': "King's Knight Opening",
  'tours': {
    'name': 'Open',
    'avg_elo': 2700,
    'tc': '90 min / 40 moves + 30 min + 30 sec / move',
    'fide_tc': 'standard',
    'fide_tc_legacy': null,
    'section_name': 'Open',
    'group_broadcasts': {
      'name': 'Fixture Open 2026',
      'time_control': 'standard',
    },
  },
  if (classification != null) 'report_game_classification': classification,
};

Map<String, dynamic> _classification(
  String pgn, {
  required List<String> tags,
  String result = '1-0',
  List<Map<String, Object?>> evidence = const [],
}) => {
  'tags': tags,
  'moves': 2,
  'result': result,
  'pgnHash': md5.convert(utf8.encode(pgn)).toString(),
  'primary': tags.first,
  'version': 1,
  'coverage': 'complete',
  'evidence': evidence,
};

void main() {
  group('hasSavedGameReport', () {
    test('needs a verdict and an eval on the same move', () {
      expect(hasSavedGameReport(_reportPgn()), isTrue);
      expect(
        hasSavedGameReport('1. e4 { [%eval 0.3] } e5 \$1 1-0'),
        isFalse,
        reason: 'a standard glyph is not a ChessEver verdict',
      );
      expect(hasSavedGameReport(null), isFalse);
    });

    test('reads the legacy annotation comment', () {
      expect(
        hasSavedGameReport(
          '1. e4 { [%eval 0.3] [%chessever_annotation best] } e5 1-0',
        ),
        isTrue,
      );
    });
  });

  group('mapReportRows', () {
    test('All keeps finished saved reports and skips the rest', () {
      final page = mapReportRows(
        [
          _row(id: 'kept'),
          _row(id: 'running', status: '*'),
          _row(id: 'no-report', pgn: '1. e4 e5 1-0'),
          {'id': 'broken', 'status': '1-0', 'pgn': _reportPgn()},
        ],
        types: const [],
        pageSize: 30,
      );
      expect(page.items.map((g) => g.gameId), ['kept']);
      final game = page.items.single;
      expect(game.whitePlayer.name, 'Carlsen, Magnus');
      expect(game.gameStatus, GameStatus.whiteWins);
      expect(game.eventName, 'Fixture Open 2026');
      expect(game.lastMoveTime, isNotNull);
      expect(page.storyPlies, isEmpty);
      expect(page.storyTypes, isEmpty);
      expect(page.nextCursor, isNull, reason: 'fewer rows than a page');
    });

    test('legacy draw spellings ½-½ and 1/2 are kept as draws', () {
      final half = _row(
        id: 'half',
        status: '½-½',
        pgn: _reportPgn(result: '½-½'),
      );
      final slash = _row(
        id: 'slash',
        status: '1/2',
        pgn: _reportPgn(result: '1/2'),
      );
      final page = mapReportRows([half, slash], types: const [], pageSize: 30);
      expect(page.items.map((g) => g.gameId), ['half', 'slash']);
      expect(page.items.every((g) => g.gameStatus == GameStatus.draw), isTrue);
    });

    test('a full page carries the last raw row as the cursor', () {
      final page = mapReportRows(
        [
          _row(id: 'a'),
          _row(id: 'b', status: '*', lastMoveTime: '2026-12-06T10:00:00+00:00'),
        ],
        types: const [],
        pageSize: 2,
      );
      expect(page.items.map((g) => g.gameId), ['a']);
      expect(page.nextCursor, (
        lastMoveTime: '2026-12-06T10:00:00+00:00',
        gameId: 'b',
      ));
    });

    test('types pick story plies and the first type that carries evidence', () {
      final pgn = _reportPgn();
      final page = mapReportRows(
        [
          _row(
            id: 'both',
            classification: _classification(
              pgn,
              tags: ['domination', 'squeeze'],
              evidence: [
                {'type': 'domination', 'fromPly': 3, 'toPly': 4},
                {'type': 'squeeze', 'fromPly': 5, 'toPly': 6},
              ],
            ),
          ),
        ],
        types: const ['domination', 'squeeze'],
        pageSize: 30,
      );
      expect(page.items.map((g) => g.gameId), ['both']);
      expect(page.storyPlies, {'both': 3});
      expect(page.storyTypes, {'both': ReportGameType.domination});
    });

    test('legacy fallback still checks that the classification binds', () {
      final pgn = _reportPgn();
      final page = mapReportRows(
        [
          _row(
            id: 'bound',
            classification: _classification(
              pgn,
              tags: ['domination'],
              evidence: [
                {'type': 'domination', 'fromPly': 3, 'toPly': 4},
              ],
            ),
          ),
          _row(
            id: 'stale-hash',
            classification: {
              ..._classification(pgn, tags: ['domination']),
              'pgnHash': 'deadbeef',
            },
          ),
          _row(
            id: 'stale-result',
            classification: _classification(
              pgn,
              tags: ['domination'],
              result: '0-1',
            ),
          ),
          _row(
            id: 'other-tag',
            classification: _classification(pgn, tags: ['squeeze']),
          ),
        ],
        types: const ['domination'],
        pageSize: 30,
        verifyClassification: true,
      );
      expect(page.items.map((g) => g.gameId), ['bound']);
      expect(page.storyPlies, {'bound': 3});
    });

    test('Missed Chance leaves out a mutual time scramble', () {
      Map<String, dynamic> missed(String id, String clock) {
        final pgn = _reportPgn(clock: clock, result: '0-1');
        return _row(
          id: id,
          status: '0-1',
          pgn: pgn,
          classification: _classification(
            pgn,
            tags: ['missed_chance'],
            result: '0-1',
            evidence: [
              {'type': 'missed_chance', 'fromPly': 3},
            ],
          ),
        );
      }

      final page = mapReportRows(
        [missed('calm', '1:00:00'), missed('scramble', '0:00:05')],
        types: const ['missed_chance'],
        pageSize: 30,
      );
      expect(page.items.map((g) => g.gameId), ['calm']);
      expect(page.storyPlies, {'calm': 3});
      expect(page.storyTypes, {'calm': ReportGameType.missedChance});
    });

    test('a scrambled Missed Chance stays under another selected type', () {
      final pgn = _reportPgn(clock: '0:00:05', result: '0-1');
      final row = _row(
        id: 'both',
        status: '0-1',
        pgn: pgn,
        classification: _classification(
          pgn,
          tags: ['missed_chance', 'domination'],
          result: '0-1',
          evidence: [
            {'type': 'missed_chance', 'fromPly': 3},
            {'type': 'domination', 'fromPly': 5},
          ],
        ),
      );
      final onlyMissed = mapReportRows(
        [row],
        types: const ['missed_chance'],
        pageSize: 30,
      );
      expect(onlyMissed.items, isEmpty);
      final both = mapReportRows(
        [row],
        types: const ['missed_chance', 'domination'],
        pageSize: 30,
      );
      expect(both.items.map((g) => g.gameId), ['both']);
      expect(both.storyTypes, {'both': ReportGameType.domination});
      expect(both.storyPlies, {'both': 5});
    });
  });

  group('fetchPage through search_report_games', () {
    late List<http.Request> requests;
    late http.Response Function(http.Request request) respond;

    ReportsRepository repository({DateTime Function()? now}) {
      final client = SupabaseClient(
        'https://fixture.supabase.co',
        'fixture-key',
        httpClient: MockClient((r) async {
          requests.add(r);
          final response = respond(r);
          return http.Response(
            response.body,
            response.statusCode,
            headers: response.headers,
            request: r,
          );
        }),
        authOptions: const AuthClientOptions(autoRefreshToken: false),
      );
      addTearDown(client.dispose);
      return ReportsRepository(client: () => client, now: now);
    }

    setUp(() {
      requests = [];
      respond =
          (_) => http.Response(
            jsonEncode([_row(id: 'kept')]),
            200,
            headers: {'content-type': 'application/json'},
          );
    });

    Map<String, dynamic> lastRpcBody() =>
        jsonDecode(requests.last.body) as Map<String, dynamic>;

    test('All calls the RPC in contract order with no order=', () async {
      final page = await repository().fetchPage(query: ReportsQuery.empty);
      expect(page.items.map((g) => g.gameId), ['kept']);
      expect(requests, hasLength(1));
      final request = requests.single;
      expect(request.method, 'POST');
      expect(request.url.path, '/rest/v1/rpc/search_report_games');
      expect(request.url.queryParameters['order'], isNull);
      expect(request.url.queryParameters['select'], contains('id,pgn'));
      expect(
        request.url.queryParameters['select'],
        isNot(contains('report_game_classification')),
      );
      expect(lastRpcBody(), {'p_limit': 30});
    });

    test('every filter maps to its contract parameter', () async {
      final query = ReportsQuery(
        types: ['brilliant'],
        q: '  Magnus Carlsen  ',
        fideId: 1503014,
        color: 'black',
        playerResults: ['win', 'draw'],
        timeControls: ['rapid', 'blitz'],
        eco: 'B2-B9,?',
        ratingMin: 2500,
        ratingMax: 2800,
        ratingBasis: 'max',
        feds: ['nor', 'usa'],
        titles: ['gm', 'im'],
        dateFrom: DateTime.utc(2026, 10, 1),
        dateTo: DateTime.utc(2026, 10, 31),
      );
      await repository().fetchPage(
        query: query,
        after: (
          lastMoveTime: '2026-12-07T11:23:36.933841+00:00',
          gameId: 'abc',
        ),
      );
      expect(
        requests.single.url.queryParameters['select'],
        contains('report_game_classification'),
      );
      expect(lastRpcBody(), {
        'p_limit': 30,
        'p_query': 'Magnus Carlsen',
        'p_types': ['brilliant'],
        'p_fide_id': 1503014,
        'p_color': 'black',
        'p_player_results': ['win', 'draw'],
        'p_time_controls': ['rapid', 'blitz'],
        'p_eco': ['?', 'B20-B99'],
        'p_rating_min': 2500,
        'p_rating_max': 2800,
        'p_rating_basis': 'max',
        'p_feds': ['NOR', 'USA'],
        'p_titles': ['GM', 'IM'],
        'p_date_from': '2026-10-01',
        'p_date_to': '2026-10-31',
        'p_after_time': '2026-12-07T11:23:36.933841+00:00',
        'p_after_id': 'abc',
      });
    });

    test('absolute results and an undated cursor omit what is off', () async {
      final query = ReportsQuery(
        results: ['white', 'draw'],
        dateFrom: DateTime.utc(2026, 10, 1),
        dateTo: DateTime.utc(2026, 10, 1),
      );
      await repository().fetchPage(
        query: query,
        after: (lastMoveTime: null, gameId: 'undated-id'),
      );
      expect(lastRpcBody(), {
        'p_limit': 30,
        'p_results': ['white', 'draw'],
        'p_date_from': '2026-10-01',
        'p_date_to': '2026-10-01',
        'p_after_id': 'undated-id',
      });
    });

    test('a missing RPC falls back to the legacy read for All', () async {
      respond = (request) {
        if (request.url.path.contains('/rpc/')) {
          return http.Response(
            jsonEncode({
              'code': 'PGRST202',
              'message': 'Could not find the function',
            }),
            404,
            headers: {'content-type': 'application/json'},
          );
        }
        return http.Response(
          jsonEncode([_row(id: 'legacy')]),
          200,
          headers: {'content-type': 'application/json'},
        );
      };
      final repo = repository();
      final page = await repo.fetchPage(query: ReportsQuery.empty);
      expect(page.items.map((g) => g.gameId), ['legacy']);
      expect(page.legacyFallback, isTrue);
      expect(repo.searchUnavailable, isTrue);
      expect(requests, hasLength(2));
      final legacy = requests.last;
      expect(legacy.url.path, '/rest/v1/games');
      final params = legacy.url.queryParametersAll;
      expect(params['status'], ['in.("1-0","0-1","1/2-1/2")']);
      expect(params['pgn'], [r'like.%[\%eval %']);
      expect(params['is_mirror'], ['eq.false']);
      expect(params['order'], [
        'last_move_time.desc.nullslast,id.asc.nullslast',
      ]);
      expect(params['limit'], ['30']);

      // Later pages go straight to the legacy read.
      requests.clear();
      await repo.fetchPage(query: ReportsQuery.empty);
      expect(requests, hasLength(1));
      expect(requests.single.url.path, '/rest/v1/games');
    });

    test('a missing RPC rejects a filtered query', () async {
      respond =
          (_) => http.Response(
            jsonEncode({
              'code': 'PGRST202',
              'message': 'Could not find the function',
            }),
            404,
            headers: {'content-type': 'application/json'},
          );
      await expectLater(
        repository().fetchPage(query: ReportsQuery(q: 'carlsen')),
        throwsA(isA<ReportSearchUnavailable>()),
      );
    });

    test(
      'a backend without the classification column has no type filters',
      () async {
        respond = (request) {
          if (request.url.path.contains('/rpc/')) {
            return http.Response(
              jsonEncode({
                'code': 'PGRST202',
                'message': 'Could not find the function',
              }),
              404,
              headers: {'content-type': 'application/json'},
            );
          }
          return http.Response(
            jsonEncode({'code': '42703', 'message': 'column does not exist'}),
            400,
            headers: {'content-type': 'application/json'},
          );
        };
        await expectLater(
          repository().fetchPage(
            query: ReportsQuery(types: const ['comeback']),
          ),
          throwsA(isA<ReportGameTypesUnavailable>()),
        );
      },
    );

    test('a statement timeout becomes a retryable message', () async {
      respond =
          (_) => http.Response(
            jsonEncode({'code': '57014', 'message': 'statement timeout'}),
            500,
            headers: {'content-type': 'application/json'},
          );
      await expectLater(
        repository().fetchPage(query: ReportsQuery(q: 'x')),
        throwsA(
          isA<ReportsRequestException>().having(
            (e) => e.message,
            'message',
            contains('took too long'),
          ),
        ),
      );
    });

    http.Response missingRpc() => http.Response(
      jsonEncode({
        'code': 'PGRST202',
        'message': 'Could not find the function',
      }),
      404,
      headers: {'content-type': 'application/json'},
    );

    http.Response rows(String id) => http.Response(
      jsonEncode([_row(id: id)]),
      200,
      headers: {'content-type': 'application/json'},
    );

    test('a refused parameter (22023) is not retryable', () async {
      respond =
          (_) => http.Response(
            jsonEncode({'code': '22023', 'message': 'invalid parameter value'}),
            400,
            headers: {'content-type': 'application/json'},
          );
      await expectLater(
        repository().fetchPage(query: ReportsQuery(q: 'x')),
        throwsA(
          isA<ReportsRequestException>()
              .having((e) => e.retryable, 'retryable', isFalse)
              .having(
                (e) => e.message,
                'message',
                "This search can't be run. Shorten it or change the filters.",
              ),
        ),
      );
    });

    test('other server errors stay retryable', () async {
      respond =
          (_) => http.Response(
            jsonEncode({'code': '57014', 'message': 'statement timeout'}),
            500,
            headers: {'content-type': 'application/json'},
          );
      await expectLater(
        repository().fetchPage(query: ReportsQuery(q: 'x')),
        throwsA(
          isA<ReportsRequestException>().having(
            (e) => e.retryable,
            'retryable',
            isTrue,
          ),
        ),
      );
    });

    test(
      'a missing RPC rejects an event filter without a legacy read',
      () async {
        respond = (_) => missingRpc();
        await expectLater(
          repository().fetchPage(
            query: ReportsQuery(tourIds: const ['tour-1']),
          ),
          throwsA(isA<ReportSearchUnavailable>()),
        );
        expect(requests, hasLength(1));
        expect(requests.single.url.path, '/rest/v1/rpc/search_report_games');
      },
    );

    test(
      'a missing RPC is asked again on a first page after a minute',
      () async {
        var clock = DateTime.utc(2026, 12, 21, 10);
        var rpcMissing = true;
        respond = (request) {
          if (request.url.path.contains('/rpc/')) {
            return rpcMissing ? missingRpc() : rows('rpc');
          }
          return rows('legacy');
        };
        final repo = repository(now: () => clock);

        final first = await repo.fetchPage(query: ReportsQuery.empty);
        expect(first.legacyFallback, isTrue);
        expect(repo.searchUnavailable, isTrue);
        expect(requests.map((r) => r.url.path), [
          '/rest/v1/rpc/search_report_games',
          '/rest/v1/games',
        ]);

        // Inside the minute: first pages go straight to the legacy read, and
        // a filtered query is refused without a request.
        clock = clock.add(
          kReportsSearchReprobeAfter - const Duration(seconds: 1),
        );
        requests.clear();
        await repo.fetchPage(query: ReportsQuery.empty);
        expect(requests.map((r) => r.url.path), ['/rest/v1/games']);
        requests.clear();
        await expectLater(
          repo.fetchPage(query: ReportsQuery(q: 'carlsen')),
          throwsA(isA<ReportSearchUnavailable>()),
        );
        expect(requests, isEmpty);

        // The RPC is back, and the minute is over.
        rpcMissing = false;
        clock = clock.add(const Duration(seconds: 1));

        // A cursor page stays on the read its list began on.
        requests.clear();
        final cursorPage = await repo.fetchPage(
          query: ReportsQuery.empty,
          after: (
            lastMoveTime: '2026-12-07T11:23:36.933841+00:00',
            gameId: 'a',
          ),
        );
        expect(cursorPage.legacyFallback, isTrue);
        expect(requests.map((r) => r.url.path), ['/rest/v1/games']);
        expect(repo.searchUnavailable, isTrue);

        // A new list's first page asks the RPC again.
        requests.clear();
        final reprobed = await repo.fetchPage(query: ReportsQuery.empty);
        expect(reprobed.items.map((g) => g.gameId), ['rpc']);
        expect(reprobed.legacyFallback, isFalse);
        expect(requests.map((r) => r.url.path), [
          '/rest/v1/rpc/search_report_games',
        ]);
        expect(repo.searchUnavailable, isFalse);
      },
    );

    test('a re-probe that misses again restarts the minute', () async {
      var clock = DateTime.utc(2026, 12, 21, 10);
      respond = (request) {
        if (request.url.path.contains('/rpc/')) return missingRpc();
        return rows('legacy');
      };
      final repo = repository(now: () => clock);
      await repo.fetchPage(query: ReportsQuery.empty);
      clock = clock.add(kReportsSearchReprobeAfter);
      requests.clear();
      await repo.fetchPage(query: ReportsQuery.empty);
      expect(requests.map((r) => r.url.path), [
        '/rest/v1/rpc/search_report_games',
        '/rest/v1/games',
      ]);
      clock = clock.add(const Duration(seconds: 30));
      requests.clear();
      await repo.fetchPage(query: ReportsQuery.empty);
      expect(requests.map((r) => r.url.path), ['/rest/v1/games']);
    });

    test('cancelling a request aborts it', () async {
      final started = Completer<void>();
      final gate = Completer<void>();
      final client = SupabaseClient(
        'https://fixture.supabase.co',
        'fixture-key',
        httpClient: MockClient((r) async {
          started.complete();
          await gate.future;
          return http.Response(
            '[]',
            200,
            headers: {'content-type': 'application/json'},
            request: r,
          );
        }),
        authOptions: const AuthClientOptions(autoRefreshToken: false),
      );
      addTearDown(client.dispose);
      final repo = ReportsRepository(client: () => client);
      final request = repo.requestPage(query: ReportsQuery.empty);
      await started.future;
      request.cancel();
      await expectLater(request.future, throwsA(isA<ReportRequestCancelled>()));
      gate.complete();
    });
  });

  test('reportSearchRpcParams omits off filters and defaults', () {
    expect(reportSearchRpcParams(ReportsQuery.empty), {'p_limit': 30});
    final params = reportSearchRpcParams(
      ReportsQuery(fideId: 7, color: 'white', playerResults: ['loss']),
      limit: 7,
    );
    expect(params, {
      'p_limit': 7,
      'p_fide_id': 7,
      'p_color': 'white',
      'p_player_results': ['loss'],
    });
  });

  test('reportSearchRpcParams sends the event filter as p_tour_ids', () {
    final params = reportSearchRpcParams(
      ReportsQuery(tourIds: const ['tour-b', 'Tour-A'], eventName: 'Fixture'),
    );
    expect(params, {
      'p_limit': 30,
      'p_tour_ids': ['Tour-A', 'tour-b'],
    });
    final empty = reportSearchRpcParams(
      ReportsQuery(
        types: const [],
        results: const [],
        timeControls: const [],
        feds: const [],
        titles: const [],
        tourIds: const [],
      ),
    );
    expect(empty, {'p_limit': 30}, reason: 'empty lists send nothing');
  });

  group('legacySupportsQuery', () {
    test('answers All, one type and one day', () {
      expect(legacySupportsQuery(ReportsQuery.empty), isTrue);
      expect(
        legacySupportsQuery(ReportsQuery(types: const ['brilliant'])),
        isTrue,
      );
      final day = DateTime.utc(2026, 12, 15);
      expect(
        legacySupportsQuery(
          ReportsQuery(types: const ['brilliant'], dateFrom: day, dateTo: day),
        ),
        isTrue,
      );
    });

    test('refuses an event filter and everything else it cannot read', () {
      expect(
        legacySupportsQuery(ReportsQuery(tourIds: const ['tour-1'])),
        isFalse,
      );
      expect(
        legacySupportsQuery(
          ReportsQuery(types: const ['brilliant', 'comeback']),
        ),
        isFalse,
      );
      expect(
        legacySupportsQuery(
          ReportsQuery(
            dateFrom: DateTime.utc(2026, 12, 1),
            dateTo: DateTime.utc(2026, 12, 2),
          ),
        ),
        isFalse,
      );
      expect(legacySupportsQuery(ReportsQuery(q: 'carlsen')), isFalse);
    });
  });

  group('report days are UTC days', () {
    test('reportRowWithUtcDays reads bare dates as UTC midnight', () {
      final row = reportRowWithUtcDays({
        'id': 'x',
        'game_day': '2026-12-19',
        'date_start': ' 2026-12-18 ',
        'last_move_time': null,
      });
      expect(row['game_day'], '2026-12-19T00:00:00Z');
      expect(row['date_start'], '2026-12-18T00:00:00Z');
      expect(DateTime.parse(row['game_day'] as String).isUtc, isTrue);
      expect(
        DateTime.parse(row['game_day'] as String),
        DateTime.utc(2026, 12, 19),
      );
    });

    test('reportRowWithUtcDays leaves timestamps and the input alone', () {
      final raw = {
        'game_day': '2026-12-19T05:00:00+09:00',
        'date_start': null,
        'other': '2026-12-19',
      };
      final row = reportRowWithUtcDays(raw);
      expect(row, raw);
      expect(identical(row, raw), isFalse);
      final input = {'game_day': '2026-12-19'};
      reportRowWithUtcDays(input);
      expect(input, {'game_day': '2026-12-19'}, reason: 'a copy is changed');
    });

    test('an undated report files under its server day in any zone', () {
      final page = mapReportRows(
        [
          {
            ..._row(id: 'undated', lastMoveTime: null),
            'game_day': '2026-12-19',
          },
        ],
        types: const [],
        pageSize: 30,
      );
      final game = page.items.single;
      expect(game.lastMoveTime, isNotNull);
      expect(game.lastMoveTime!.isUtc, isTrue);
      expect(game.lastMoveTime, DateTime.utc(2026, 12, 19));
      expect(reportUtcDayKey(game.lastMoveTime), 20261219);
    });
  });

  test('cards sort newest day first, strongest pairing within a day', () {
    final rows = mapReportRows(
      [
        _row(id: 'old', lastMoveTime: '2026-12-05T09:00:00+00:00'),
        _row(id: 'weak', whiteRating: 2400, blackRating: 2400),
        _row(id: 'undated', lastMoveTime: null),
        _row(id: 'strong', whiteRating: 2850, blackRating: 2840),
      ],
      types: const [],
      pageSize: 30,
    );
    expect(sortReportGames(rows.items).map((g) => g.gameId), [
      'strong',
      'weak',
      'old',
      'undated',
    ]);
  });

  test('effectiveAverageGameRating counts unrated players as 1800', () {
    expect(effectiveAverageGameRating(2801, 2800), 2801);
    expect(effectiveAverageGameRating(null, 2600), 2200);
  });

  test('a story opens one half-move before its moment', () {
    expect(reportBoardMovesBeforeMoment({'a': 3, 'b': 1}), {'a': 1, 'b': -1});
  });

  group('reportStoryFen', () {
    const pgn = '1. e4 e5 2. Nf3 Nc6 3. Bb5 a6 *';
    test('-1 is the starting position', () {
      expect(
        reportStoryFen(pgn, -1),
        'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1',
      );
    });
    test('a move index lands after that mainline move', () {
      // Index 2 = after 2. Nf3.
      expect(
        reportStoryFen(pgn, 2),
        'rnbqkbnr/pppp1ppp/8/4p3/4P3/5N2/PPPP1PPP/RNBQKB1R b KQkq - 1 2',
      );
    });
    test('missing input or an index past the game reads null', () {
      expect(reportStoryFen(null, 2), isNull);
      expect(reportStoryFen(pgn, null), isNull);
      expect(reportStoryFen(pgn, 40), isNull);
      expect(reportStoryFen('not a pgn 1. Qxz9', 0), isNull);
    });
  });

  test('type keys read back from links; retired keys open All', () {
    expect(
      ReportGameType.fromKey('missed_chance'),
      ReportGameType.missedChance,
    );
    expect(ReportGameType.fromKey('deadlock'), isNull);
    expect(kRetiredReportGameTypeKeys, contains('deadlock'));
    expect(kReportGameTypeOrder.take(3), [
      null,
      ReportGameType.missedChance,
      ReportGameType.brilliant,
    ]);
    expect(kReportGameTypeOrder.toSet(), hasLength(11));
  });
}
