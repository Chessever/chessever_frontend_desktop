import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:chessever/desktop/reports/report_game_type.dart';
import 'package:chessever/desktop/reports/reports_open.dart';
import 'package:chessever/desktop/reports/reports_providers.dart';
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
        gameType: null,
        pageSize: 30,
      );
      expect(page.items.map((g) => g.gameId), ['kept']);
      final game = page.items.single;
      expect(game.whitePlayer.name, 'Carlsen, Magnus');
      expect(game.gameStatus, GameStatus.whiteWins);
      expect(game.eventName, 'Fixture Open 2026');
      expect(game.lastMoveTime, isNotNull);
      expect(page.storyPlies, isEmpty);
      expect(page.nextCursor, isNull, reason: 'fewer rows than a page');
    });

    test('a full page carries the last raw row as the cursor', () {
      final page = mapReportRows(
        [
          _row(id: 'a'),
          _row(id: 'b', status: '*', lastMoveTime: '2026-12-06T10:00:00+00:00'),
        ],
        gameType: null,
        pageSize: 2,
      );
      expect(page.items.map((g) => g.gameId), ['a']);
      expect(page.nextCursor, (
        lastMoveTime: '2026-12-06T10:00:00+00:00',
        gameId: 'b',
      ));
    });

    test('a type keeps only classifications bound to this PGN and result', () {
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
        gameType: ReportGameType.domination,
        pageSize: 30,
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
        gameType: ReportGameType.missedChance,
        pageSize: 30,
      );
      expect(page.items.map((g) => g.gameId), ['calm']);
      expect(page.storyPlies, {'calm': 3});
    });
  });

  group('fetchPage', () {
    late http.Request request;
    late http.Response Function() respond;

    ReportsRepository repository() {
      final client = SupabaseClient(
        'https://fixture.supabase.co',
        'fixture-key',
        httpClient: MockClient((r) async {
          request = r;
          final response = respond();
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
      return ReportsRepository(client: () => client);
    }

    test('All asks for the indexed report candidates, newest first', () async {
      respond =
          () => http.Response(
            jsonEncode([_row(id: 'kept')]),
            200,
            headers: {'content-type': 'application/json'},
          );
      final page = await repository().fetchPage(
        after: (lastMoveTime: '2026-12-07T11:00:00+00:00', gameId: 'x'),
      );
      expect(page.items.map((g) => g.gameId), ['kept']);
      final params = request.url.queryParametersAll;
      expect(params['status'], ['in.("1-0","0-1","1/2-1/2")']);
      expect(params['pgn'], [r'like.%[\%eval %']);
      expect(params['is_mirror'], ['eq.false']);
      expect(params['or'], hasLength(2));
      expect(params['or']!.last, contains('last_move_time.lt.'));
      expect(params['order'], ['last_move_time.desc.nullslast,id.asc.nullslast']);
      expect(params['limit'], ['30']);
      expect(
        params['select']!.single,
        isNot(contains('report_game_classification')),
      );
    });

    test('a type filters by tag and reads the classification', () async {
      respond =
          () => http.Response(
            '[]',
            200,
            headers: {'content-type': 'application/json'},
          );
      await repository().fetchPage(gameType: ReportGameType.brilliant);
      final params = request.url.queryParameters;
      expect(params['select'], contains('report_game_classification'));
      expect(params['report_game_classification'], 'cs.{"tags":["brilliant"]}');
    });

    test('a backend without the column has no type filters', () async {
      respond =
          () => http.Response(
            jsonEncode({'code': '42703', 'message': 'column does not exist'}),
            400,
            headers: {'content-type': 'application/json'},
          );
      await expectLater(
        repository().fetchPage(gameType: ReportGameType.comeback),
        throwsA(isA<ReportGameTypesUnavailable>()),
      );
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
      gameType: null,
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
