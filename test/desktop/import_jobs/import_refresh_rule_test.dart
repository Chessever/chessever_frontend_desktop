import 'package:flutter_test/flutter_test.dart';

import 'package:chessever/desktop/services/player_workspace_repository.dart';
import 'package:chessever/desktop/state/player_workspace.dart';

void main() {
  test('since: an hour before the last sync, else the newest game day', () {
    final last = DateTime.utc(2026, 12, 1, 12).millisecondsSinceEpoch;
    expect(
      importRefreshSinceMs(
        fresh: false,
        lastSyncAtMs: last,
        hasStoredGames: true,
        latestStoredGameDate: DateTime.utc(2026, 6, 2, 18),
      ),
      last - const Duration(hours: 1).inMilliseconds,
    );
    expect(
      importRefreshSinceMs(
        fresh: false,
        lastSyncAtMs: null,
        hasStoredGames: true,
        latestStoredGameDate: DateTime.utc(2026, 6, 2, 18),
      ),
      DateTime.utc(2026, 6, 2).millisecondsSinceEpoch,
      reason: 'the file-date rule stays as the fallback',
    );
    expect(
      importRefreshSinceMs(
        fresh: true,
        lastSyncAtMs: last,
        hasStoredGames: true,
        latestStoredGameDate: DateTime.utc(2026, 6, 2),
      ),
      isNull,
      reason: 'a reinstall or changed options downloads everything',
    );
    expect(
      importRefreshSinceMs(
        fresh: false,
        lastSyncAtMs: last,
        hasStoredGames: false,
        latestStoredGameDate: null,
      ),
      isNull,
    );
  });

  test('ChessEver dateFrom: 1 January of the newest stored game year', () {
    expect(
      importChessEverDateFrom(DateTime.utc(2024, 9, 14)),
      DateTime.utc(2024),
    );
    expect(importChessEverDateFrom(null), isNull);
  });

  test(
    'polling a preparing server: Retry-After clamped, 60 s after 20 min',
    () {
      expect(
        externalPgnPollDelay(
          const Duration(seconds: 1),
          elapsed: Duration.zero,
        ),
        const Duration(seconds: 5),
      );
      expect(
        externalPgnPollDelay(
          const Duration(seconds: 15),
          elapsed: Duration.zero,
        ),
        const Duration(seconds: 15),
      );
      expect(
        externalPgnPollDelay(
          const Duration(minutes: 5),
          elapsed: Duration.zero,
        ),
        const Duration(seconds: 60),
      );
      expect(
        externalPgnPollDelay(
          const Duration(seconds: 15),
          elapsed: const Duration(minutes: 21),
        ),
        const Duration(seconds: 60),
      );
    },
  );
}
