import 'package:chessever/repository/gamebase/gamebase_repository.dart';
import 'package:dartchess/dartchess.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

/// Dio adapter that captures outbound requests and returns a scripted success.
class _CapturingAdapter implements HttpClientAdapter {
  RequestOptions? lastRequest;
  Map<String, dynamic>? lastBody;

  @override
  void close({bool force = false}) {}

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<List<int>>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    lastRequest = options;
    if (options.data is Map<String, dynamic>) {
      lastBody = Map<String, dynamic>.from(options.data as Map);
    }
    return ResponseBody.fromString(
      '{"status":"success","data":{"moves":[]}}',
      200,
      headers: {
        'content-type': ['application/json'],
      },
    );
  }
}

class _TimeoutThenSuccessAdapter implements HttpClientAdapter {
  final requests = <RequestOptions>[];

  @override
  void close({bool force = false}) {}

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<List<int>>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    if (requests.length == 1) {
      throw DioException(
        requestOptions: options,
        type: DioExceptionType.receiveTimeout,
        message: 'scripted receive timeout',
      );
    }
    return ResponseBody.fromString(
      '{"status":"success","data":{"moves":[]}}',
      200,
      headers: {
        'content-type': ['application/json'],
      },
    );
  }
}

void main() {
  group('getMoveAggregates castling UCI normalization', () {

    test('keeps a full 62-ply deep line in aggregate requests', () async {
      final adapter = _CapturingAdapter();
      final dio = Dio()..httpClientAdapter = adapter;
      final repo = GamebaseRepository(dio, baseUrl: 'http://test');

      final moves = <String>[];
      Position position = Chess.initial;

      void play(String uci) {
        final move = NormalMove.fromUci(uci);
        expect(position.isLegal(move), isTrue, reason: '$uci must be legal');
        moves.add(uci);
        position = position.play(move);
      }

      // 15 full knight-shuffle cycles = 60 plies, then two more plies.
      // This intentionally crosses the old shallow boundary and the new
      // 30-full-move indexed boundary without relying on a specific database
      // game being present.
      for (var i = 0; i < 15; i++) {
        play('g1f3');
        play('g8f6');
        play('f3g1');
        play('f6g8');
      }
      play('g1f3');
      play('g8f6');

      await repo.getMoveAggregates(fen: position.fen, moves: moves);

      expect(
        adapter.lastRequest?.path,
        endsWith('/api/game-position/aggregates/query'),
      );
      final sentMoves = (adapter.lastBody!['moves'] as List).cast<String>();
      expect(sentMoves.length, 62);
      expect(sentMoves, moves);
    });
  });

  group('getMoveAggregates timeout handling', () {
    test('retries one receive timeout for cold aggregate queries', () async {
      final adapter = _TimeoutThenSuccessAdapter();
      final dio = Dio()..httpClientAdapter = adapter;
      final repo = GamebaseRepository(dio, baseUrl: 'http://test');

      await repo.getMoveAggregates(
        fen: 'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1',
      );

      expect(adapter.requests, hasLength(2));
      expect(
        adapter.requests.map((r) => r.receiveTimeout),
        everyElement(const Duration(seconds: 75)),
      );
    });
  });
}
