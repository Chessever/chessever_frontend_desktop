import 'package:flutter_test/flutter_test.dart';

import 'package:chessever/desktop/services/import_jobs/desktop_import_signals.dart';
import 'package:chessever/desktop/services/import_jobs/import_job_model.dart';

void main() {
  group('progress signals from the workspace text', () {
    test('server preparation with counts', () {
      final signal = importSignalForMessage(
        ImportSource.lichess,
        'Lichess: preparing the complete game history on ChessEver - 2,340 '
        'games received so far · 5,120 currently listed by Lichess. This '
        'one-time step can take a while for large accounts...',
      );
      expect(signal.phase, ImportPhase.fetching);
      expect(signal.fetchStep, ImportFetchStep.serverPreparing);
      expect(signal.prepared, 2340);
      expect(signal.expected, 5120);
    });

    test('a received snapshot is an exact count', () {
      final signal = importSignalForMessage(
        ImportSource.chesscom,
        'Chess.com: received latest source snapshot (1,842 games).',
      );
      expect(signal.fetchStep, ImportFetchStep.receiving);
      expect(signal.received, 1842);
      final chessever = importSignalForMessage(
        ImportSource.chessever,
        'ChessEver: downloaded 912 games as PGN.',
      );
      expect(chessever.received, 912);
    });

    test('ChessEver waits are gathering, saves are parsing', () {
      expect(
        importSignalForMessage(
          ImportSource.chessever,
          'ChessEver: preparing source snapshot...',
        ).fetchStep,
        ImportFetchStep.gathering,
      );
      for (final message in [
        'Preparing downloaded games...',
        'Saving downloaded PGN (3.1 MB)...',
        'Checking existing games...',
        'Finalizing Magnus Lichess...',
        'Importing Lichess games...',
      ]) {
        expect(
          importSignalForMessage(ImportSource.lichess, message).phase,
          ImportPhase.parsing,
          reason: message,
        );
      }
    });

    test('a PGN scan reports its real read fraction', () {
      final signal = importSignalForMessage(
        ImportSource.pgnFile,
        'Scanning PGN...',
        fraction: 0.41,
      );
      expect(signal.phase, ImportPhase.parsing);
      expect(signal.readFraction, 0.41);
      expect(
        importSignalForMessage(
          ImportSource.pgnFile,
          'Preparing downloaded games...',
          fraction: 0.0,
        ).readFraction,
        isNull,
      );
    });
  });

  test('a 202 without counts is the server queue, with counts collecting', () {
    expect(
      importSignalForMessage(
        ImportSource.lichess,
        'Lichess: preparing selected games. Larger selections can take a while...',
      ).fetchStep,
      ImportFetchStep.serverQueue,
    );
    expect(
      importSignalForMessage(
        ImportSource.lichess,
        'Lichess: checking source cache...',
      ).fetchStep,
      ImportFetchStep.serverQueue,
    );
  });
}
