import 'package:chessever/desktop/services/import_jobs/import_job_model.dart';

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
}
