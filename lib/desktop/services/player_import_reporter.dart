import 'package:chessever/desktop/services/import_jobs/import_job_model.dart';
import 'package:chessever/desktop/services/player_workspace_repository.dart';

/// What the Players workspace tells the app-level import jobs while it
/// downloads (hub import-progress contract 2.1). Implemented by
/// `ImportJobsNotifier`; null in tests and in windows that do not own the
/// jobs (detached board windows).
///
/// Every call is keyed by the player id ([profileId]) and the workspace's
/// account operation key ([accountKey]).
abstract interface class PlayerImportReporter {
  void taskStarted({
    required String profileId,
    required String profileName,
    required String accountKey,
    required ImportSource source,
    required String label,
    required bool reinstall,
    required bool firstDownload,
    int? expectedGames,
    ImportExpectedKind expectedKind = ImportExpectedKind.unknown,
  });

  /// Raw progress text and the phase-local fraction (null: unknown).
  void taskProgress({
    required String profileId,
    required String accountKey,
    required String message,
    double? fraction,
  });

  /// The source's games are in the library: the cursor moves.
  void taskCommitted({
    required String profileId,
    required String accountKey,
    required int gameCount,
    required int newGames,
  });

  /// Returns true when the job owns the failure (a transient wait with a
  /// retry); the caller then keeps it out of its own UI and off the account.
  bool taskFailed({
    required String profileId,
    required String accountKey,
    required Object error,
  });

  void taskCancelled({required String profileId, required String accountKey});

  /// The combined database rebuild (the job's Build step).
  void combining({
    required String profileId,
    required bool active,
    double? fraction,
  });

  /// The app is quitting: running tasks pause (`paused/quit`) and resume on
  /// the next launch instead of being cancelled.
  void shuttingDown();

  /// The cursor of a task this run continues (contract 4.3), or null for a
  /// fresh run.
  Map<String, Object?>? resumeCursor({
    required String profileId,
    required String accountKey,
  });

  /// Cursor fields fixed at the start of a run (the request it sends).
  void taskCursor({
    required String profileId,
    required String accountKey,
    required Map<String, Object?> fields,
  });

  /// Structured counts, months, queue position or bytes from the source.
  void taskSignal({
    required String profileId,
    required String accountKey,
    required PlayerWorkspaceSourceSignal signal,
  });

  /// Headers are in: the body starts. [expected] is `X-Game-Count`;
  /// [gamesRead] the games a resume skips.
  void taskReceiving({
    required String profileId,
    required String accountKey,
    required int? expected,
    required int gamesRead,
    required Map<String, Object?> cursor,
  });

  /// A batch is on disk; only now does the cursor move (contract 4.2).
  void taskBatchCommitted({
    required String profileId,
    required String accountKey,
    required int gamesRead,
    required int fileGames,
    required int newGames,
    required Map<String, Object?> cursor,
  });
}
