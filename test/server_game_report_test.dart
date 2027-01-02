import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:chessever/desktop/services/engine/game_analysis_report.dart';
import 'package:chessever/desktop/services/engine/server_game_report.dart';
import 'package:chessever/screens/chessboard/analysis/chess_game.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

/// The wire contract with the `chessever-analysis` Worker.
///
/// `test/fixtures/server_game_report.json` is a real response captured from the
/// service, not a hand-written approximation — a fixture someone wrote from the
/// docs would keep passing after the server changed shape, which is the one
/// failure this test exists to catch.
void main() {
  late Map<String, dynamic> payload;
  late ChessGame game;

  const pgn = '1. e4 e5 2. Bc4 Nc6 3. Qh5 Nf6 4. Qxf7# 1-0';

  setUp(() {
    payload =
        jsonDecode(
              File('test/fixtures/server_game_report.json').readAsStringSync(),
            )
            as Map<String, dynamic>;
    game = ChessGame.fromPgn('test', pgn);
  });

  test('a real server response rebuilds into a report', () {
    final report = gameAnalysisReportFromServerJson(payload, game: game);

    expect(report.fingerprint, gameReportFingerprint(game));
    expect(report.moves, hasLength(game.mainline.length));
    // One evaluation per position, starting position included.
    expect(report.positions, hasLength(game.mainline.length + 1));
    expect(report.whiteAccuracy, closeTo(88.27, 0.01));
    expect(report.blackAccuracy, closeTo(21.81, 0.01));
    expect(report.whiteEstimatedRating, 1920);
    expect(report.blackEstimatedRating, 362);
  });

  test('a report for a different game is refused, not adapted', () {
    // Everything downstream — badges, graph, PGN export — is keyed on the
    // fingerprint, so accepting a mismatch would paint one game's verdicts onto
    // another rather than fail.
    final otherGame = ChessGame.fromPgn('other', '1. d4 d5 2. c4 e6 *');

    expect(
      () => gameAnalysisReportFromServerJson(payload, game: otherGame),
      throwsA(isA<ServerGameReportException>()),
    );
  });

  test('a truncated report is refused', () {
    final short = Map<String, dynamic>.from(payload);
    short['moves'] = (payload['moves'] as List).sublist(0, 3);

    expect(
      () => gameAnalysisReportFromServerJson(short, game: game),
      throwsA(isA<ServerGameReportException>()),
    );
  });

  test('the response carries the report back in the PGN', () {
    // How a report already travels between ChessEver clients: the ChessEver
    // `$240`-`$247` NAG beside the standard glyph.
    final returnedPgn = payload['pgn'] as String;
    expect(returnedPgn, contains(r'$247')); // book
    expect(returnedPgn, contains(r'$246')); // blunder
  });

  group('the game id in the report request', () {
    /// Runs one report through the controller-facing runner against a stub
    /// Worker and returns the body it posted. The stub answers the create call
    /// with a finished job, so nothing waits on a poll.
    Future<Map<String, dynamic>> postedBody(String? Function()? gameId) async {
      Map<String, dynamic>? body;
      final runner =
          serverGameReportRunner(
            databaseGameId: gameId,
            clientFactory:
                () => ServerGameReportClient(
                  baseUrl: 'https://analysis.test',
                  accessToken: () => 'token',
                  httpClient: MockClient((request) async {
                    if (request.method == 'POST') {
                      expect(request.url.path, '/v1/reports');
                      body = jsonDecode(request.body) as Map<String, dynamic>;
                      return http.Response(
                        '{"id":"job-1","status":"succeeded","progress":1}',
                        200,
                      );
                    }
                    expect(request.url.path, '/v1/reports/job-1/result');
                    return http.Response.bytes(
                      utf8.encode(jsonEncode(payload)),
                      200,
                    );
                  }),
                ),
          )!;
      final report = await runner(
        game,
        onProgress: (_, _) {},
        isCancelled: () => false,
      );
      expect(report.moves, hasLength(game.mainline.length));
      return body!;
    }

    test('is sent for every id shape the games table holds', () async {
      for (final id in const [
        'GLT6Si5W',
        'chess.com:181569501439',
        '0kWCULYV-13etm2g',
        'gb_0000c846-df42-4105-bb7a-c01a82e4b80f',
      ]) {
        final body = await postedBody(() => id);
        expect(body['gameId'], id, reason: id);
        expect(body['pgn'], contains('Qxf7#'), reason: id);
      }
    });

  });

  group('waiting for the report', () {
    /// Runs one report whose status requests are answered by [polls] in turn.
    Object? outcomeOf(List<Future<http.Response> Function()> polls) {
      Object? outcome;
      fakeAsync((async) {
        var poll = 0;
        final client = ServerGameReportClient(
          accessToken: () => 'token',
          baseUrl: 'https://reports.test',
          httpClient: MockClient((request) async {
            if (request.method == 'POST') {
              return http.Response('{"id":"job","status":"queued"}', 202);
            }
            if (request.url.path.endsWith('/result')) {
              return http.Response.bytes(utf8.encode(jsonEncode(payload)), 200);
            }
            return polls[poll++]();
          }),
        );
        client
            .analyze(game)
            .then<void>(
              (report) => outcome = report,
              onError: (Object error) => outcome = error,
            );
        async.elapse(const Duration(minutes: 1));
      });
      return outcome;
    }

    Future<http.Response> done() async =>
        http.Response('{"id":"job","status":"succeeded"}', 200);
    Future<http.Response> dropped() async =>
        throw http.ClientException('connection lost');
    Future<http.Response> overloaded() async => http.Response('', 503);
    Future<http.Response> silent() => Completer<http.Response>().future;

    test('goes on after dropped, refused and lost status requests', () {
      expect(
        outcomeOf([dropped, overloaded, silent, dropped, done]),
        isA<GameAnalysisReport>(),
      );
    });

    test('gives up when the server stays away, and at once on a refusal', () {
      expect(outcomeOf(List.filled(5, dropped)), isA<http.ClientException>());
      expect(
        outcomeOf([() async => http.Response('{"error":"not_found"}', 404)]),
        isA<ServerGameReportException>(),
      );
    });

  });
}
