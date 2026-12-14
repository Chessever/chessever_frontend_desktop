import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/services/import_jobs/import_eta.dart';
import 'package:chessever/desktop/services/import_jobs/desktop_import_signals.dart';
import 'package:chessever/desktop/services/import_jobs/import_job_model.dart';
import 'package:chessever/desktop/models/player_workspace_models.dart';
import 'package:chessever/desktop/services/import_jobs/import_storage_flush.dart';
import 'package:chessever/desktop/services/import_notifications.dart';
import 'package:chessever/desktop/services/player_import_reporter.dart';
import 'package:chessever/desktop/services/player_workspace_repository.dart';
import 'package:chessever/desktop/state/my_prep_profile.dart';
import 'package:chessever/desktop/state/player_workspace.dart';
import 'package:chessever/repository/sqlite/app_database.dart';

/// Persists the import jobs (contract 2.5): `AppDatabase` key
/// `desktop_import_jobs_v1`, next to the workspace snapshot. SQLite on
/// desktop, SQLite on IndexedDB in the browser.
class ImportJobStore {
  ImportJobStore({AppDatabase? database}) : _database = database;

  static const String storageKey = 'desktop_import_jobs_v1';

  /// Read once at start, before the first frame, so the jobs provider is
  /// built from it synchronously (contract 2.5). Taken once.
  static ImportJobsFile? _preloaded;

  static Future<void> preload() async {
    try {
      _preloaded = await ImportJobStore()
          .read()
          .timeout(const Duration(seconds: 2));
    } catch (_) {
      _preloaded = null;
    }
  }

  static ImportJobsFile? takePreloaded() {
    final file = _preloaded;
    _preloaded = null;
    return file;
  }

  final AppDatabase? _database;

  AppDatabase get _db => _database ?? AppDatabase.instance;

  Future<ImportJobsFile> read() async {
    final raw = await _db.getJson<Object?>(storageKey);
    return ImportJobsFile.fromJson(raw);
  }

  Future<void> write(ImportJobsFile file) async {
    if (file.jobs.isEmpty && file.cursors.isEmpty) {
      await _db.remove(storageKey);
      return;
    }
    await _db.setJson(storageKey, file.toJson());
  }
}

/// Thrown by [ImportJobRunner.resume] when the quiet Premium check says no.
class ImportNeedsPremium implements Exception {
  const ImportNeedsPremium();
}

/// What the jobs need from the Players workspace. An interface so the state
/// machine is testable without the whole workspace.
abstract interface class ImportJobRunner {
  /// Resolves when the roster has loaded.
  Future<void> get ready;

  /// The account a task drives, or null when it was removed.
  PlayerWorkspaceAccount? accountFor(String profileId, String accountKey);

  Future<void> resume(
    String profileId,
    PlayerWorkspaceAccount account, {
    required bool reinstall,
  });

  Future<void> stop(String profileId, PlayerWorkspaceAccount account);

  /// Whether a PGN import's files can be read again (a browser tab, or a
  /// file moved or deleted since, cannot).
  bool pgnFilesReachable(List<String> paths);

  /// Continues a PGN import at [byteOffset].
  Future<void> resumePgnImport(
    String profileId,
    List<String> paths, {
    required int byteOffset,
  });
}

class WorkspaceImportJobRunner implements ImportJobRunner {
  WorkspaceImportJobRunner(this._workspace, this._readState);

  final PlayerWorkspaceNotifier _workspace;
  final PlayerWorkspaceState Function() _readState;

  @override
  Future<void> get ready => _workspace.rosterReady;

  @override
  PlayerWorkspaceAccount? accountFor(String profileId, String accountKey) {
    for (final player in _readState().players) {
      if (player.id != profileId) continue;
      for (final account in player.allAccounts) {
        if (playerWorkspaceAccountOperationKey(account) == accountKey) {
          return account;
        }
      }
    }
    return null;
  }

  @override
  Future<void> resume(
    String profileId,
    PlayerWorkspaceAccount account, {
    required bool reinstall,
  }) async {
    if (!_workspace.canDownloadSourcesQuietly) throw const ImportNeedsPremium();
    return _workspace.syncAccount(
      account,
      playerId: profileId,
      interactive: false,
      reinstall: reinstall,
    );
  }

  @override
  Future<void> stop(String profileId, PlayerWorkspaceAccount account) {
    return _workspace.cancelAccountOperation(account, playerId: profileId);
  }

  @override
  bool pgnFilesReachable(List<String> paths) {
    if (kIsWeb || paths.isEmpty) return false;
    try {
      return paths.every((path) => File(path).existsSync());
    } catch (_) {
      return false;
    }
  }

  @override
  Future<void> resumePgnImport(
    String profileId,
    List<String> paths, {
    required int byteOffset,
  }) async {
    if (!_workspace.canDownloadSourcesQuietly) throw const ImportNeedsPremium();
    await _workspace.importManualPgnPaths(
      paths: paths,
      playerId: profileId,
      resumeByteOffset: byteOffset,
    );
  }
}

@immutable
class ImportJobsState {
  const ImportJobsState({this.jobs = const [], this.loaded = false});

  /// Open jobs first, then newest first.
  final List<ImportJob> jobs;
  final bool loaded;

  ImportJob? job(String id) {
    for (final job in jobs) {
      if (job.id == id) return job;
    }
    return null;
  }

  /// The open job of a profile, else its latest one.
  ImportJob? forProfile(String profileId) {
    ImportJob? latest;
    for (final job in jobs) {
      if (job.profileId != profileId) continue;
      if (job.isOpen) return job;
      latest ??= job;
    }
    return latest;
  }

  List<ImportJob> get open => [
    for (final job in jobs)
      if (job.isOpen && job.userVisible) job,
  ];

  /// What the activity row shows: open jobs, and finished ones not seen yet.
  List<ImportJob> get visible => [
    for (final job in jobs)
      if (job.userVisible && (job.isOpen || !job.seen)) job,
  ];

  /// Terminal jobs of the last 7 days, for the popover's Recent list.
  List<ImportJob> get recent => [
    for (final job in jobs)
      if (job.userVisible && !job.isOpen) job,
  ];
}

/// Whether quitting now would cut a download that is receiving or saving
/// games, the moment the quit confirm is for (contract 6.5).
bool importJobsNeedQuitConfirm(ImportJobsState state) {
  for (final job in state.open) {
    for (final task in job.tasks) {
      if (task.phase == ImportPhase.parsing) return true;
      if (task.phase == ImportPhase.fetching &&
          task.fetchStep == ImportFetchStep.receiving) {
        return true;
      }
    }
  }
  return false;
}

/// A finished run, for the in-app toast (contract 5.4).
@immutable
class ImportJobFinished {
  const ImportJobFinished(this.job);

  final ImportJob job;
}

/// Seconds the activity row keeps a finished job's line (contract 5.4).
const Duration kImportFinishedLinger = Duration(seconds: 6);

/// The app-level owner of import jobs (contract 2.1). The workspace reports
/// into it; it decides retries, resumes and notices.
class ImportJobsNotifier extends StateNotifier<ImportJobsState>
    implements PlayerImportReporter {
  ImportJobsNotifier({
    required ImportJobStore store,
    required ImportJobRunner runner,
    ImportNotifications? notifications,
    bool Function(String profileId)? isOwnProfile,
    int Function()? clock,
    double Function()? jitter,
    Duration resumeDelay = const Duration(seconds: 5),
    bool storeWriter = true,
    ImportJobsFile? initial,
  }) : _store = store,
       _storeWriter = storeWriter,
       _runner = runner,
       _notifications = notifications,
       _isOwnProfile = isOwnProfile,
       _clock = clock ?? (() => DateTime.now().millisecondsSinceEpoch),
       _jitter = jitter ?? (() => math.Random().nextDouble() * 2 - 1),
       super(const ImportJobsState()) {
    // Read before the first frame (contract 2.5): the restored jobs show at
    // once, with their last counts.
    if (initial != null) _applyRestored(initial);
    _loaded = _load(resumeDelay, initial: initial);
  }

  /// False in a browser tab that does not own the app's storage (another
  /// tab does): it shows the stored jobs as running elsewhere and never
  /// writes the store (contract 4.8).
  final bool _storeWriter;

  final ImportJobStore _store;
  final ImportJobRunner _runner;
  final ImportNotifications? _notifications;
  final bool Function(String profileId)? _isOwnProfile;
  final int Function() _clock;
  final double Function() _jitter;
  late final Future<void> _loaded;
  final Map<String, Timer> _retryTimers = {};
  final Map<String, Timer> _lingerTimers = {};
  final Map<String, ImportEtaTracker> _eta = {};
  final Map<String, Duration?> _etaShown = {};
  final StreamController<ImportJobFinished> _finished =
      StreamController<ImportJobFinished>.broadcast();
  Map<String, Object?> _cursors = const {};
  Timer? _persistTimer;
  Future<void> _writeQueue = Future<void>.value();
  bool _disposed = false;
  bool _shuttingDown = false;
  int _idCounter = 0;

  Stream<ImportJobFinished> get finished => _finished.stream;

  Future<void> get loaded => _loaded;

  /// The stable ETA of a running task (contract 3.3), or null.
  Duration? etaFor(String profileId, String accountKey) =>
      _etaShown[_key(profileId, accountKey)];

  @override
  void dispose() {
    _disposed = true;
    for (final timer in _retryTimers.values) {
      timer.cancel();
    }
    _retryTimers.clear();
    for (final timer in _lingerTimers.values) {
      timer.cancel();
    }
    _lingerTimers.clear();
    _persistTimer?.cancel();
    unawaited(_finished.close());
    super.dispose();
  }

  List<ImportJob> _restoredJobs = const [];

  void _applyRestored(ImportJobsFile stored) {
    final now = _clock();
    _cursors = stored.cursors;
    final restored = <ImportJob>[
      for (final job in stored.jobs)
        () {
          if (!_storeWriter) {
            // Another tab owns these: show them, never run them here.
            return job.copyWith(
              tasks: List.unmodifiable([
                for (final task in job.tasks)
                  if (task.phase.isOpen)
                    task.copyWith(
                      phase: ImportPhase.paused,
                      pauseReason: ImportPauseReason.otherTab,
                      clearNextTry: true,
                    )
                  else
                    task,
              ]),
            );
          }
          final restoredJob = _restorePgnTasks(job.restoredAfterRestart(now));
          // A run that ended before the quit has had its moment.
          return restoredJob.isOpen
              ? restoredJob
              : restoredJob.copyWith(seen: true);
        }(),
    ];
    _restoredJobs = restored;
    final live = {for (final job in state.jobs) job.profileId};
    final merged = _pruned([
      ...state.jobs,
      for (final job in restored)
        if (!(job.isOpen && live.contains(job.profileId))) job,
    ], now);
    state = ImportJobsState(jobs: _sorted(merged), loaded: true);
  }

  Future<void> _load(Duration resumeDelay, {ImportJobsFile? initial}) async {
    if (initial == null) {
      ImportJobsFile stored;
      try {
        stored = await _store.read();
      } catch (error) {
        debugPrint('Import jobs could not load: $error');
        stored = const ImportJobsFile();
      }
      if (_disposed) return;
      _applyRestored(stored);
    }
    _persist(immediate: true);
    if (!_storeWriter) return;
    final restored = _restoredJobs;
    if (_disposed) return;
    try {
      await _runner.ready;
    } catch (_) {
      return;
    }
    if (_disposed) return;
    // Reopening continues the download (contract 2.5): interrupted tasks
    // resume 5 s after the workspace has loaded, from their cursor.
    await Future<void>.delayed(resumeDelay);
    if (_disposed) return;
    // Only tasks read from the store: live ones already own their timers.
    final restoredIds = {for (final job in restored) job.id};
    for (final job in state.jobs) {
      if (!restoredIds.contains(job.id)) continue;
      for (final task in job.tasks) {
        if (task.phase != ImportPhase.paused) continue;
        final reason = task.pauseReason;
        if (reason == ImportPauseReason.quit ||
            reason == ImportPauseReason.offline ||
            (reason != null && task.nextTryAtMs == null)) {
          unawaited(tryNow(job.id, task.accountKey));
        } else if (task.nextTryAtMs != null) {
          _scheduleRetry(job.id, task.accountKey, task.nextTryAtMs! - _clock());
        }
      }
    }
  }

  /// A PGN file cannot be read again after a restart (a browser tab loses
  /// the handle). Saved games stay; the task says so.
  ImportJob _restorePgnTasks(ImportJob job) {
    var changed = false;
    final tasks = [
      for (final task in job.tasks)
        if (task.source == ImportSource.pgnFile &&
            task.phase == ImportPhase.paused &&
            !_runner.pgnFilesReachable(_pgnPaths(task)))
          () {
            changed = true;
            return task.copyWith(
              phase: ImportPhase.failed,
              clearPauseReason: true,
              error: const ImportTaskError(
                code: ImportErrorCode.unknown,
                message:
                    'Stopped when ChessEver closed. Import the file again: '
                    'saved games are kept and nothing is added twice.',
              ),
            );
          }()
        else
          task,
    ];
    if (!changed) return job;
    final next = job.copyWith(tasks: List.unmodifiable(tasks));
    return next.isOpen ? next : next.copyWith(finishedAtMs: _clock());
  }

  // ---- PlayerImportReporter ------------------------------------------------

  @override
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
  }) {
    if (_disposed) return;
    final now = _clock();
    _cancelRetry(profileId, accountKey);
    _eta.remove(_key(profileId, accountKey))?.reset();
    _etaShown.remove(_key(profileId, accountKey));
    final open = _openJob(profileId);
    final kind =
        source == ImportSource.pgnFile
            ? ImportJobKind.import
            : (firstDownload || reinstall)
            ? ImportJobKind.download
            : ImportJobKind.refresh;
    var job =
        open ??
        ImportJob(
          id: _newJobId(now),
          kind: kind,
          profileId: profileId,
          profileName: profileName,
          profileKind:
              (_isOwnProfile?.call(profileId) ?? false)
                  ? ImportProfileKind.mine
                  : ImportProfileKind.opponent,
          // A refresh the reader started by hand does not notify (6.1).
          wantsNotice: kind != ImportJobKind.refresh,
          createdAtMs: now,
          updatedAtMs: now,
        );
    if (open != null && kind != ImportJobKind.refresh && !open.wantsNotice) {
      job = ImportJob(
        id: open.id,
        kind: kind,
        profileId: open.profileId,
        profileName: open.profileName,
        profileKind: open.profileKind,
        createdAtMs: open.createdAtMs,
        updatedAtMs: now,
        tasks: open.tasks,
        building: open.building,
      );
    }
    final previous = job.task(accountKey);
    final carry = previous != null && previous.phase.isOpen;
    // A finished run's cursor belongs to that run; failed and stopped ones
    // continue from theirs ("Try again", "Download the rest").
    final continues = previous != null && previous.phase != ImportPhase.done;
    final task = ImportTask(
      id: previous?.id ?? 't_${source.name}_${_slug(label)}',
      source: source,
      accountKey: accountKey,
      label: label,
      phase:
          source == ImportSource.pgnFile
              ? ImportPhase.parsing
              : ImportPhase.fetching,
      fetchStep:
          source == ImportSource.pgnFile
              ? null
              : source == ImportSource.chessever
              ? ImportFetchStep.gathering
              : ImportFetchStep.serverPreparing,
      // The retry budget carries across retries and resumes; a fresh run or
      // a landed commit resets it.
      attempts: carry ? previous.attempts : 0,
      startedAtMs: carry ? previous.startedAtMs : now,
      phaseStartedAtMs: now,
      step: carry ? previous.step : 0,
      counts: ImportCounts(
        expected: expectedGames,
        expectedKind:
            expectedGames == null ? ImportExpectedKind.unknown : expectedKind,
        committed: carry ? previous.counts.committed : 0,
      ),
      cursor: (continues ? previous.cursor : const ImportCursor()).merged({
        'firstDownload': firstDownload || reinstall,
      }),
      reinstall: reinstall,
    );
    _put(
      job
          .withTask(task)
          .copyWith(
            profileName: profileName,
            updatedAtMs: now,
            clearFinishedAt: true,
            clearNoticeSent: true,
            seen: false,
          ),
      immediate: true,
    );
  }

  @override
  void taskProgress({
    required String profileId,
    required String accountKey,
    required String message,
    double? fraction,
  }) {
    if (_disposed || _shuttingDown) return;
    final job = _openJob(profileId);
    final task = job?.task(accountKey);
    if (job == null || task == null || !task.phase.isRunning) return;
    final now = _clock();
    final signal = importSignalForMessage(
      task.source,
      message,
      fraction: fraction,
    );
    var next = task.moved(signal.phase, now);
    if (next.phase != signal.phase) return;
    var counts = next.counts;
    if (signal.phase == ImportPhase.fetching) {
      final step = signal.fetchStep;
      if (step != null && step != next.fetchStep) {
        // Steps only move forward inside fetching.
        if (next.fetchStep == null || step.index > next.fetchStep!.index) {
          next = next.copyWith(fetchStep: step, phaseStartedAtMs: now);
        }
      }
      if (signal.prepared != null) {
        counts = counts.copyWith(
          prepared: math.max(counts.prepared ?? 0, signal.prepared!),
        );
      }
      if (signal.expected != null) {
        // The server's own listing for this selection.
        counts = counts.copyWith(
          expected: signal.expected,
          expectedKind: ImportExpectedKind.exact,
        );
      }
      if (signal.received != null) {
        counts = counts.copyWith(
          received: signal.received,
          expected: signal.received,
          expectedKind: ImportExpectedKind.exact,
        );
      }
    } else if (signal.phase == ImportPhase.parsing) {
      if (signal.readFraction != null) {
        counts = counts.copyWith(
          readFraction: math.max(counts.readFraction ?? 0, signal.readFraction!),
        );
      }
      if (task.phase == ImportPhase.fetching && counts.received > 0) {
        // The body is in hand: the count is exact from here on.
        counts = counts.copyWith(
          expected: counts.received,
          expectedKind: ImportExpectedKind.exact,
        );
      }
    }
    next = next.copyWith(
      counts: counts,
      clearPauseReason: true,
      clearNextTry: true,
      clearError: true,
    );
    final stepNow = importTaskStep(next).step;
    if (stepNow > next.step) next = next.copyWith(step: stepNow);
    _updateEta(profileId, next, now);
    final changedPhase =
        next.phase != task.phase || next.fetchStep != task.fetchStep;
    _put(
      job.withTask(next).copyWith(updatedAtMs: now),
      immediate: changedPhase,
    );
  }

  @override
  void taskCommitted({
    required String profileId,
    required String accountKey,
    required int gameCount,
    required int newGames,
  }) {
    if (_disposed) return;
    final job = _openJob(profileId);
    final task = job?.task(accountKey);
    if (job == null || task == null) return;
    final now = _clock();
    _eta.remove(_key(profileId, accountKey));
    _etaShown.remove(_key(profileId, accountKey));
    var next = task.phase == ImportPhase.done ? task : task.moved(ImportPhase.done, now);
    if (next.phase != ImportPhase.done) {
      // A commit always lands, whatever the last signal said.
      next = task.copyWith(phase: ImportPhase.done, phaseStartedAtMs: now);
    }
    next = next.copyWith(
      counts: next.counts.copyWith(
        committed: gameCount,
        newGames: newGames,
        clearReadFraction: true,
      ),
      cursor: next.cursor.merged({
        'committed': gameCount,
        'offlineStreak': false,
        'gatherCut': false,
      }),
      attempts: 0,
      clearPauseReason: true,
      clearNextTry: true,
      clearError: true,
      step: importStepNames(task.source).length - 1,
    );
    _cursors = {
      ..._cursors,
      task.accountKey: next.cursor.toJson(),
    };
    _put(job.withTask(next).copyWith(updatedAtMs: now), immediate: true);
    _maybeFinish(job.id);
  }

  @override
  bool taskFailed({
    required String profileId,
    required String accountKey,
    required Object error,
  }) {
    if (_disposed) return false;
    final job = _openJob(profileId);
    final task = job?.task(accountKey);
    if (job == null || task == null) return false;
    final now = _clock();
    _eta.remove(_key(profileId, accountKey));
    _etaShown.remove(_key(profileId, accountKey));
    final failure = classifyImportFailure(error);
    final message = _friendlyError(error);
    if (!failure.transient || task.source == ImportSource.pgnFile) {
      _put(
        job
            .withTask(
              task.copyWith(
                phase: ImportPhase.failed,
                phaseStartedAtMs: now,
                clearPauseReason: true,
                clearNextTry: true,
                error: ImportTaskError(code: failure.errorCode, message: message),
              ),
            )
            .copyWith(updatedAtMs: now),
        immediate: true,
      );
      _maybeFinish(job.id);
      return false;
    }
    // Offline is paused/offline only the second time in a row; it has no
    // timer and does not spend the retry budget (contract 7.1, 7.2).
    final wasOffline =
        task.pauseReason == ImportPauseReason.offline || task.offlineStreak;
    if (failure == ImportFailureClass.offline && wasOffline) {
      _put(
        job
            .withTask(
              task.copyWith(
                phase: ImportPhase.paused,
                pauseReason: ImportPauseReason.offline,
                clearNextTry: true,
                phaseStartedAtMs: now,
                error: ImportTaskError(
                  code: ImportErrorCode.unknown,
                  message: message,
                  permanent: false,
                ),
              ),
            )
            .copyWith(updatedAtMs: now),
        immediate: true,
      );
      // The next real request is the probe, every 20 s while the app runs.
      _scheduleRetry(job.id, accountKey, 20000);
      return true;
    }
    // The proxy stops waiting for headers after about 240 s while ChessEver
    // builds a big export: transient once, then serverTimeout (7.1).
    final gatheringCut =
        task.source == ImportSource.chessever &&
        task.fetchStep == ImportFetchStep.gathering &&
        failure == ImportFailureClass.serverBusy;
    if (gatheringCut && task.cursor.fields['gatherCut'] == true) {
      _put(
        job
            .withTask(
              task.copyWith(
                phase: ImportPhase.failed,
                phaseStartedAtMs: now,
                clearPauseReason: true,
                clearNextTry: true,
                error: ImportTaskError(
                  code: ImportErrorCode.serverTimeout,
                  message: message,
                ),
              ),
            )
            .copyWith(updatedAtMs: now),
        immediate: true,
      );
      _maybeFinish(job.id);
      return false;
    }
    final attempts = task.attempts + 1;
    if (attempts >= kImportMaxAttempts && job.userVisible) {
      _put(
        job
            .withTask(
              task.copyWith(
                phase: ImportPhase.failed,
                phaseStartedAtMs: now,
                attempts: attempts,
                clearPauseReason: true,
                clearNextTry: true,
                error: ImportTaskError(
                  code: ImportErrorCode.retriesExhausted,
                  message: message,
                ),
              ),
            )
            .copyWith(updatedAtMs: now),
        immediate: true,
      );
      _maybeFinish(job.id);
      return false;
    }
    final reason = switch (failure) {
      ImportFailureClass.rateLimited => ImportPauseReason.rateLimited,
      ImportFailureClass.serverBusy => ImportPauseReason.serverBusy,
      _ => ImportPauseReason.retryWait,
    };
    final delay = importRetryDelay(
      attempts,
      userVisible: job.userVisible,
      jitter: _jitter(),
    );
    final at = now + delay.inMilliseconds;
    _put(
      job
          .withTask(
            task
                .copyWith(
                  phase: ImportPhase.paused,
                  pauseReason: reason,
                  nextTryAtMs: at,
                  attempts: attempts,
                  phaseStartedAtMs: now,
                  error: ImportTaskError(
                    code: ImportErrorCode.unknown,
                    message: message,
                    permanent: false,
                  ),
                )
                .withOfflineStreak(failure == ImportFailureClass.offline)
                .withGatherCut(gatheringCut),
          )
          .copyWith(updatedAtMs: now),
      immediate: true,
    );
    _scheduleRetry(job.id, accountKey, delay.inMilliseconds);
    return true;
  }

  @override
  Map<String, Object?>? resumeCursor({
    required String profileId,
    required String accountKey,
  }) {
    final task = _openJob(profileId)?.task(accountKey);
    if (task == null) return null;
    final fields = task.cursor.fields;
    // Only a run that already sent its request continues one.
    if (!fields.containsKey('sinceMs') && !fields.containsKey('etag')) {
      return null;
    }
    return Map.of(fields);
  }

  @override
  void taskCursor({
    required String profileId,
    required String accountKey,
    required Map<String, Object?> fields,
  }) {
    if (_disposed) return;
    final job = _openJob(profileId);
    final task = job?.task(accountKey);
    if (job == null || task == null) return;
    // Keys with a null value are written too: "no since" is a decision.
    final next = Map<String, Object?>.of(task.cursor.fields)..addAll(fields);
    _put(
      job.withTask(task.copyWith(cursor: ImportCursor(Map.unmodifiable(next)))),
      immediate: true,
    );
  }

  @override
  void taskSignal({
    required String profileId,
    required String accountKey,
    required PlayerWorkspaceSourceSignal signal,
  }) {
    if (_disposed || _shuttingDown) return;
    final job = _openJob(profileId);
    final task = job?.task(accountKey);
    if (job == null || task == null || !task.phase.isRunning) return;
    final now = _clock();
    var next = task;
    var counts = task.counts;
    if (signal.preparing) {
      final step =
          task.source == ImportSource.chessever
              ? ImportFetchStep.gathering
              : signal.progressReported
              ? ImportFetchStep.serverPreparing
              : ImportFetchStep.serverQueue;
      if (next.phase != ImportPhase.fetching) {
        next = next.moved(ImportPhase.fetching, now);
      }
      if (next.fetchStep == null || step.index > next.fetchStep!.index) {
        next = next.copyWith(fetchStep: step, phaseStartedAtMs: now);
      }
      counts = counts.copyWith(
        prepared:
            signal.prepared == null
                ? null
                : math.max(counts.prepared ?? 0, signal.prepared!),
        monthsDone:
            signal.monthsDone == null
                ? null
                : math.max(counts.monthsDone ?? 0, signal.monthsDone!),
        monthsTotal: signal.monthsTotal,
        queueAhead: signal.queueAhead,
        clearQueueAhead: signal.queueAhead == null,
      );
      if (signal.expected != null) {
        counts = counts.copyWith(
          expected: signal.expected,
          expectedKind:
              signal.expectedIsEstimate
                  ? ImportExpectedKind.about
                  : ImportExpectedKind.exact,
        );
      }
    } else if (signal.bytesReceived != null) {
      if (next.phase == ImportPhase.fetching &&
          next.fetchStep != ImportFetchStep.receiving) {
        next = next.copyWith(
          fetchStep: ImportFetchStep.receiving,
          phaseStartedAtMs: now,
        );
      }
      counts = counts.copyWith(bytesReceived: signal.bytesReceived);
    }
    next = next.copyWith(counts: counts);
    final stepNow = importTaskStep(next).step;
    if (stepNow > next.step) next = next.copyWith(step: stepNow);
    _updateEta(profileId, next, now);
    _put(
      job.withTask(next).copyWith(updatedAtMs: now),
      immediate: next.fetchStep != task.fetchStep,
    );
  }

  @override
  void taskReceiving({
    required String profileId,
    required String accountKey,
    required int? expected,
    required int gamesRead,
    required Map<String, Object?> cursor,
  }) {
    if (_disposed || _shuttingDown) return;
    final job = _openJob(profileId);
    final task = job?.task(accountKey);
    if (job == null || task == null || !task.phase.isRunning) return;
    final now = _clock();
    var next = task.phase == ImportPhase.fetching
        ? task
        : task.moved(ImportPhase.fetching, now);
    next = next.copyWith(
      fetchStep: ImportFetchStep.receiving,
      phaseStartedAtMs: now,
      counts: next.counts.copyWith(
        received: gamesRead,
        expected: expected,
        expectedKind: expected == null ? null : ImportExpectedKind.exact,
      ),
      cursor: ImportCursor(
        Map.unmodifiable(Map<String, Object?>.of(next.cursor.fields)..addAll(cursor)),
      ),
    );
    if (expected == null) {
      next = next.copyWith(
        counts: next.counts.copyWith(clearExpected: true),
      );
    }
    final stepNow = importTaskStep(next).step;
    if (stepNow > next.step) next = next.copyWith(step: stepNow);
    _eta.remove(_key(profileId, accountKey))?.reset();
    _put(job.withTask(next).copyWith(updatedAtMs: now), immediate: true);
  }

  @override
  void taskBatchCommitted({
    required String profileId,
    required String accountKey,
    required int gamesRead,
    required int fileGames,
    required int newGames,
    required Map<String, Object?> cursor,
  }) {
    if (_disposed) return;
    final job = _openJob(profileId);
    final task = job?.task(accountKey);
    if (job == null || task == null) return;
    final now = _clock();
    final byteOffset = cursor['byteOffset'];
    final size = task.cursor.sizeBytes;
    final next = task.copyWith(
      counts: task.counts.copyWith(
        received: math.max(task.counts.received, gamesRead),
        committed: fileGames,
        newGames: newGames,
        // A PGN file: how far through its bytes the import is.
        readFraction:
            byteOffset is int && size != null && size > 0
                ? (byteOffset / size).clamp(0.0, 1.0).toDouble()
                : null,
      ),
      cursor: task.cursor.merged(cursor),
      // A landed batch resets the retry budget (contract 7.2).
      attempts: 0,
    );
    _updateEta(profileId, next, now);
    // The cursor moved: written at once (contract 2.5).
    _put(job.withTask(next).copyWith(updatedAtMs: now), immediate: true);
  }

  @override
  void taskCancelled({required String profileId, required String accountKey}) {
    if (_disposed || _shuttingDown) return;
    final job = _openJob(profileId);
    final task = job?.task(accountKey);
    if (job == null || task == null) return;
    // A paused task's request is stopped on purpose; it stays paused.
    if (!task.phase.isRunning) return;
    final now = _clock();
    _put(
      job
          .withTask(
            task.copyWith(phase: ImportPhase.cancelled, phaseStartedAtMs: now),
          )
          .copyWith(updatedAtMs: now),
      immediate: true,
    );
    _maybeFinish(job.id);
  }

  @override
  void combining({
    required String profileId,
    required bool active,
    double? fraction,
  }) {
    if (_disposed || _shuttingDown) return;
    final job = state.forProfile(profileId);
    if (job == null || job.tasks.isEmpty) return;
    // A rebuild of its own (no download this run) is not a job.
    if (active && !job.isOpen && job.noticeSentAtMs != null) return;
    if (job.building == active &&
        (fraction == null || fraction == job.buildFraction)) {
      return;
    }
    _put(
      job.copyWith(
        building: active,
        buildFraction: active ? fraction : null,
        clearBuildFraction: !active || fraction == null,
        updatedAtMs: _clock(),
      ),
    );
    if (!active) _maybeFinish(job.id);
  }

  @override
  void shuttingDown() {
    if (_disposed || _shuttingDown) return;
    _shuttingDown = true;
    final now = _clock();
    var changed = false;
    final jobs = [
      for (final job in state.jobs)
        if (job.tasks.any((t) => t.phase.isRunning))
          () {
            changed = true;
            return job.copyWith(
              tasks: List.unmodifiable([
                for (final task in job.tasks)
                  if (task.phase.isRunning)
                    task.copyWith(
                      phase: ImportPhase.paused,
                      pauseReason: ImportPauseReason.quit,
                      clearNextTry: true,
                      phaseStartedAtMs: now,
                    )
                  else
                    task,
              ]),
            );
          }()
        else
          job,
    ];
    if (!changed) return;
    state = ImportJobsState(jobs: _sorted(jobs), loaded: state.loaded);
    _persist(immediate: true);
  }

  // ---- Reader intents (contract 2.1: start, stop, retryNow, continue) ------

  /// Stop: committed games stay; `Download the rest` continues.
  Future<void> stop(String jobId, String accountKey) async {
    final job = state.job(jobId);
    final task = job?.task(accountKey);
    if (job == null || task == null || task.phase.isTerminal) return;
    _cancelRetry(job.profileId, accountKey);
    final now = _clock();
    _put(
      job
          .withTask(
            task.copyWith(
              phase: ImportPhase.cancelled,
              clearNextTry: true,
              phaseStartedAtMs: now,
            ),
          )
          .copyWith(updatedAtMs: now),
      immediate: true,
    );
    final account = _runner.accountFor(job.profileId, accountKey);
    if (account != null) await _runner.stop(job.profileId, account);
    _maybeFinish(jobId);
  }

  /// `Try now`, `Try again`, `Download the rest`: the same job reopens and
  /// continues from the cursor (contract 2.3).
  Future<void> tryNow(String jobId, String accountKey) async {
    if (_disposed) return;
    final job = state.job(jobId);
    final task = job?.task(accountKey);
    if (job == null || task == null || task.phase.isRunning) return;
    if (task.phase == ImportPhase.done) return;
    _cancelRetry(job.profileId, accountKey);
    if (task.source == ImportSource.pgnFile) {
      await _resumePgn(job, task);
      return;
    }
    final account = _runner.accountFor(job.profileId, accountKey);
    if (account == null) {
      // The account or the player was removed meanwhile.
      _put(
        job.withTask(
          task.copyWith(
            phase: ImportPhase.cancelled,
            clearNextTry: true,
            phaseStartedAtMs: _clock(),
          ),
        ),
        immediate: true,
      );
      _maybeFinish(jobId, notify: false);
      return;
    }
    _put(
      job
          .withTask(task.moved(ImportPhase.queued, _clock()))
          .copyWith(clearFinishedAt: true, clearNoticeSent: true, seen: false),
    );
    var needsPremium = false;
    try {
      await _runner.resume(job.profileId, account, reinstall: task.reinstall);
    } on ImportNeedsPremium {
      needsPremium = true;
    } catch (error) {
      // Recorded on the task through taskFailed.
      debugPrint('Import resume failed: $error');
    }
    final after = state.job(jobId)?.task(accountKey);
    if (after != null && after.phase == ImportPhase.queued) {
      // The workspace started nothing (no access, nothing to do): never
      // leave the task waiting.
      _put(
        state
            .job(jobId)!
            .withTask(
              after.copyWith(
                phase: ImportPhase.failed,
                phaseStartedAtMs: _clock(),
                error:
                    needsPremium
                        ? const ImportTaskError(
                          code: ImportErrorCode.needsPremium,
                          message: 'Downloading games needs Premium',
                        )
                        : const ImportTaskError(
                          code: ImportErrorCode.unknown,
                          message:
                              "This download couldn't continue. Start it "
                              'again from the profile.',
                        ),
              ),
            ),
        immediate: true,
      );
      _maybeFinish(jobId);
    }
  }

  Future<void> _resumePgn(ImportJob job, ImportTask task) async {
    final paths = _pgnPaths(task);
    if (!_runner.pgnFilesReachable(paths)) {
      _put(
        job.withTask(
          task.copyWith(
            phase: ImportPhase.failed,
            phaseStartedAtMs: _clock(),
            clearPauseReason: true,
            error: const ImportTaskError(
              code: ImportErrorCode.unknown,
              message:
                  'The file is no longer where it was. Import it again: '
                  'saved games are kept and nothing is added twice.',
            ),
          ),
        ),
        immediate: true,
      );
      _maybeFinish(job.id);
      return;
    }
    _put(
      job
          .withTask(task.moved(ImportPhase.queued, _clock()))
          .copyWith(clearFinishedAt: true, clearNoticeSent: true, seen: false),
    );
    var needsPremium = false;
    try {
      await _runner.resumePgnImport(
        job.profileId,
        paths,
        byteOffset: task.cursor.byteOffset,
      );
    } on ImportNeedsPremium {
      needsPremium = true;
    } catch (error) {
      debugPrint('PGN import resume failed: $error');
    }
    final after = state.job(job.id)?.task(task.accountKey);
    if (after != null && after.phase == ImportPhase.queued) {
      _put(
        state
            .job(job.id)!
            .withTask(
              after.copyWith(
                phase: ImportPhase.failed,
                phaseStartedAtMs: _clock(),
                error: ImportTaskError(
                  code:
                      needsPremium
                          ? ImportErrorCode.needsPremium
                          : ImportErrorCode.unknown,
                  message:
                      needsPremium
                          ? 'Downloading games needs Premium'
                          : "This import couldn't continue. Import the file "
                              'again.',
                ),
              ),
            ),
        immediate: true,
      );
      _maybeFinish(job.id);
    }
  }

  /// The reader opened the popover: finished jobs leave the activity row.
  void markSeen() {
    var changed = false;
    final jobs = [
      for (final job in state.jobs)
        if (!job.isOpen && !job.seen)
          () {
            changed = true;
            return job.copyWith(seen: true);
          }()
        else
          job,
    ];
    if (!changed) return;
    state = ImportJobsState(jobs: jobs, loaded: state.loaded);
    _persist(immediate: true);
  }

  void _markJobSeen(String jobId) {
    if (_disposed) return;
    final job = state.job(jobId);
    if (job == null || job.isOpen || job.seen) return;
    _put(job.copyWith(seen: true), immediate: true);
  }

  void dismiss(String jobId) {
    final job = state.job(jobId);
    if (job == null || job.isOpen) return;
    state = ImportJobsState(
      jobs: [
        for (final candidate in state.jobs)
          if (candidate.id != jobId) candidate,
      ],
      loaded: state.loaded,
    );
    _persist(immediate: true);
  }

  // ---- Internals ----------------------------------------------------------

  ImportJob? _openJob(String profileId) {
    for (final job in state.jobs) {
      if (job.profileId == profileId && job.isOpen) return job;
    }
    return null;
  }

  void _updateEta(String profileId, ImportTask task, int now) {
    final key = _key(profileId, task.accountKey);
    final counts = task.counts;
    int? done;
    int? total;
    if (counts.expectedKind == ImportExpectedKind.exact) {
      if (task.phase == ImportPhase.fetching &&
          task.fetchStep == ImportFetchStep.serverPreparing) {
        done = counts.prepared;
        total = counts.expected;
      } else if (task.phase == ImportPhase.fetching &&
          task.fetchStep == ImportFetchStep.receiving &&
          counts.received > 0) {
        done = counts.received;
        total = counts.expected;
      }
    }
    if (done == null || total == null) {
      _eta.remove(key)?.reset();
      _etaShown.remove(key);
      return;
    }
    final tracker = _eta.putIfAbsent(key, ImportEtaTracker.new);
    _etaShown[key] = tracker.add(now, done, total);
  }

  void _scheduleRetry(String jobId, String accountKey, int delayMs) {
    final job = state.job(jobId);
    if (job == null) return;
    final key = _key(job.profileId, accountKey);
    _retryTimers.remove(key)?.cancel();
    _retryTimers[key] = Timer(
      Duration(milliseconds: math.max(0, delayMs)),
      () {
        _retryTimers.remove(key);
        unawaited(tryNow(jobId, accountKey));
      },
    );
  }

  void _cancelRetry(String profileId, String accountKey) {
    _retryTimers.remove(_key(profileId, accountKey))?.cancel();
  }

  /// At most one notice per job (contract 6.1), never for cancelled jobs,
  /// pauses, or a refresh that found nothing new.
  void _maybeFinish(String jobId, {bool notify = true}) {
    final job = state.job(jobId);
    if (job == null || job.isOpen || job.noticeSentAtMs != null) return;
    final now = _clock();
    final jobState = job.state;
    final noNewGames =
        jobState == ImportJobState.done &&
        job.tasks.every((t) => (t.counts.newGames ?? 0) == 0) &&
        job.kind == ImportJobKind.refresh;
    final worthNotice =
        notify &&
        job.userVisible &&
        jobState != ImportJobState.cancelled &&
        !noNewGames &&
        (job.wantsNotice || jobState != ImportJobState.done);
    final finished = job.copyWith(
      finishedAtMs: now,
      updatedAtMs: now,
      noticeSentAtMs: now,
    );
    _put(finished, immediate: true);
    // The activity row shows the final line for 6 s, then the job moves to
    // the popover's Recent list (contract 5.4).
    _lingerTimers.remove(jobId)?.cancel();
    _lingerTimers[jobId] = Timer(kImportFinishedLinger, () {
      _lingerTimers.remove(jobId);
      _markJobSeen(jobId);
    });
    if (!worthNotice) return;
    if (!_finished.isClosed) _finished.add(ImportJobFinished(finished));
    unawaited(_notifications?.jobFinished(finished, nowMs: now));
  }

  void _put(ImportJob job, {bool immediate = false}) {
    final now = _clock();
    final jobs = _pruned([
      job,
      for (final candidate in state.jobs)
        if (candidate.id != job.id) candidate,
    ], now);
    state = ImportJobsState(jobs: _sorted(jobs), loaded: state.loaded);
    _persist(immediate: immediate);
  }

  /// Terminal jobs are kept 7 days, at most 50 jobs (contract 2.5).
  List<ImportJob> _pruned(List<ImportJob> jobs, int now) {
    final kept = [
      for (final job in jobs)
        if (job.isOpen ||
            now - (job.finishedAtMs ?? job.updatedAtMs) <
                kImportJobRetention.inMilliseconds)
          job,
    ];
    if (kept.length <= kImportJobsMax) return kept;
    final sorted = _sorted(kept);
    return sorted.sublist(0, kImportJobsMax);
  }

  List<ImportJob> _sorted(List<ImportJob> jobs) {
    final sorted = [...jobs]..sort((a, b) {
      if (a.isOpen != b.isOpen) return a.isOpen ? -1 : 1;
      return b.createdAtMs.compareTo(a.createdAtMs);
    });
    return List.unmodifiable(sorted);
  }

  /// Phase changes, commits, pauses and failures are written at once;
  /// counters at most every 5 s (contract 2.5).
  void _persist({bool immediate = false}) {
    if (_disposed || !_storeWriter) return;
    if (immediate) {
      _persistTimer?.cancel();
      _persistTimer = null;
      _writeNow();
      return;
    }
    _persistTimer ??= Timer(const Duration(seconds: 5), () {
      _persistTimer = null;
      _writeNow();
    });
  }

  void _writeNow() {
    final file = ImportJobsFile(jobs: state.jobs, cursors: _cursors);
    _writeQueue = _writeQueue.then((_) async {
      try {
        await _store.write(file);
      } catch (error) {
        debugPrint('Import jobs could not be saved: $error');
      }
    });
  }

  /// Writes now and resolves when every queued write landed (tests, quit).
  Future<void> flush() {
    _persistTimer?.cancel();
    _persistTimer = null;
    _writeNow();
    return _writeQueue;
  }

  String _newJobId(int now) =>
      'j_${now.toRadixString(16)}${(_idCounter++).toRadixString(16)}';
}

String _key(String profileId, String accountKey) => '$profileId|$accountKey';

List<String> _pgnPaths(ImportTask task) {
  final raw = task.cursor.fields['paths'];
  return raw is List ? [for (final path in raw) '$path'] : const [];
}

String _slug(String label) =>
    label.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '_');

String _friendlyError(Object error) {
  var text = error.toString().trim();
  for (final prefix in const ['Exception: ', 'Bad state: ', 'StateError: ']) {
    if (text.startsWith(prefix)) text = text.substring(prefix.length);
  }
  if (text.length > 240) text = '${text.substring(0, 237)}...';
  return text;
}

extension on ImportTask {
  /// Desktop bookkeeping for "offline twice in a row" (contract 7.1): the
  /// last transient failure was a connection error.
  bool get offlineStreak => cursor.fields['offlineStreak'] == true;

  ImportTask withOfflineStreak(bool offline) =>
      copyWith(cursor: cursor.merged({'offlineStreak': offline}));

  ImportTask withGatherCut(bool cut) =>
      copyWith(cursor: cursor.merged({'gatherCut': cut}));
}

final importJobStoreProvider = Provider<ImportJobStore>((_) => ImportJobStore());

final importNotificationsProvider = Provider<ImportNotifications>(
  (_) => ImportNotifications(),
);

/// The app-level import jobs (contract 2.1). Watched by the main window's
/// shell, which attaches it to the Players workspace so a download outlives
/// its pane.
final importJobsProvider =
    StateNotifierProvider<ImportJobsNotifier, ImportJobsState>((ref) {
      final workspace = ref.watch(playerWorkspaceProvider.notifier);
      final notifier = ImportJobsNotifier(
        store: ref.watch(importJobStoreProvider),
        runner: WorkspaceImportJobRunner(
          workspace,
          () => ref.read(playerWorkspaceProvider),
        ),
        notifications: ref.watch(importNotificationsProvider),
        isOwnProfile:
            (profileId) =>
                ref.read(myPrepPlayerIdProvider).valueOrNull == profileId,
        initial: ImportJobStore.takePreloaded(),
        // A browser tab that does not own the app's storage never writes
        // the job store and never runs the stored jobs (contract 4.8).
        storeWriter: importJobsOwnStorage(),
      );
      workspace.importReporter = notifier;
      ref.onDispose(() {
        if (identical(workspace.importReporter, notifier)) {
          workspace.importReporter = null;
        }
      });
      return notifier;
    });
