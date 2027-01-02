
import 'package:chessever/desktop/services/local_chess_database_open_guard.dart';
import 'package:flutter_test/flutter_test.dart';

/// Regression sources for the intermittent
/// `Failed to open database at "<path>"` dead-end reported when a player's
/// opening-tree store (`<database>.pgn.cetg`) was being published while the
/// position games table opened it for reading.
void main() {
  group('open failure classification', () {
    test('treats an open failure and lock contention as retryable, and a '
        'programming error as not retryable', () {
      expect(
        isRetryableLocalChessDatabaseFailure(
          Exception('Failed to open database at "X.pgn.cetg"'),
        ),
        isTrue,
      );
      expect(
        isRetryableLocalChessDatabaseFailure(Exception('database is locked')),
        isTrue,
      );
      expect(
        isRetryableLocalChessDatabaseFailure(StateError('bad state')),
        isFalse,
      );
    });
  });

  group('bounded retry', () {
    const transient = 'Failed to open database at "C:/ws/X.pgn.cetg"';

    test('retries a transient open failure and returns the handle', () async {
      var calls = 0;
      final result = await openLocalChessResourceWithRetry<String>(
        path: 'C:/ws/X.pgn.cetg',
        operation: LocalChessDatabaseOperation.open,
        open: (path) async {
          calls += 1;
          if (calls <= 2) throw Exception(transient);
          return 'handle';
        },
        pathExists: (path) async => true,
        retryDelays: const <Duration>[Duration.zero, Duration.zero],
      );

      expect(result, 'handle');
      // Two failures, then the successful third attempt: bounded, no spin.
      expect(calls, 3);
    });

    test('falls back instead of failing when the file vanished mid-open', () async {
      var calls = 0;
      final result = await openLocalChessResourceWithRetry<String>(
        path: 'C:/ws/X.pgn.cetg',
        operation: LocalChessDatabaseOperation.open,
        open: (path) async {
          calls += 1;
          throw Exception(transient);
        },
        pathExists: (path) async => false,
        retryDelays: const <Duration>[Duration.zero, Duration.zero],
      );

      // The caller reuses its existing connection; no retry is spent on a path
      // that is not there.
      expect(result, isNull);
      expect(calls, 1);
    });

    test('a missing file still fails when the caller cannot continue without '
        'it', () async {
      await expectLater(
        openLocalChessResourceWithRetry<String>(
          path: 'C:/ws/X.pgn.cetg',
          operation: LocalChessDatabaseOperation.open,
          absentPolicy: LocalChessDatabaseAbsentPolicy.fail,
          open: (path) async => throw Exception(transient),
          pathExists: (path) async => false,
          retryDelays: const <Duration>[Duration.zero],
        ),
        throwsA(isA<LocalChessDatabaseUnavailableException>()),
      );
    });

    test('never retries or masks an error that is not an open failure', () async {
      var calls = 0;
      await expectLater(
        openLocalChessResourceWithRetry<String>(
          path: 'C:/ws/X.pgn.cetg',
          operation: LocalChessDatabaseOperation.open,
          open: (path) async {
            calls += 1;
            throw StateError('database disk image is malformed');
          },
          pathExists: (path) async => true,
        ),
        throwsA(
          isA<StateError>().having(
            (error) => error.message,
            'message',
            'database disk image is malformed',
          ),
        ),
      );
      expect(calls, 1);
    });
  });



}
