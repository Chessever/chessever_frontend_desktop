import 'package:dio/dio.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:chessever/desktop/services/import_jobs/import_job_model.dart';
import 'package:chessever/desktop/models/player_download_preferences.dart';
import 'package:chessever/desktop/models/player_workspace_models.dart';
import 'package:chessever/desktop/services/local_chess_database_repository.dart';
import 'package:chessever/desktop/services/operation_cancellation.dart';
import 'package:chessever/desktop/services/player_workspace_repository.dart';
import 'package:chessever/desktop/state/import_jobs.dart';
import 'package:chessever/desktop/state/player_workspace.dart';
import 'package:chessever/repository/gamebase/gamebase_repository.dart';

class _MemoryStore extends ImportJobStore {
  ImportJobsFile file = const ImportJobsFile();
  int writes = 0;

  @override
  Future<ImportJobsFile> read() async => file;

  @override
  Future<void> write(ImportJobsFile file) async {
    // Through JSON, as the database would.
    this.file = ImportJobsFile.fromJson(file.toJson());
    writes++;
  }
}

class _FakeRunner implements ImportJobRunner {
  final accounts = <String, PlayerWorkspaceAccount>{};
  final resumed = <String>[];
  final stopped = <String>[];
  bool denyPremium = false;
  void Function(String profileId, String accountKey)? onResume;
  // Created on demand so it completes inside the test's fake zone.
  @override
  Future<void> get ready => Future<void>.value();

  @override
  PlayerWorkspaceAccount? accountFor(String profileId, String accountKey) =>
      accounts['$profileId|$accountKey'];

  @override
  Future<void> resume(
    String profileId,
    PlayerWorkspaceAccount account, {
    required bool reinstall,
  }) async {
    if (denyPremium) throw const ImportNeedsPremium();
    final key = playerWorkspaceAccountOperationKey(account);
    resumed.add('$profileId|$key');
    onResume?.call(profileId, key);
  }

  @override
  Future<void> stop(String profileId, PlayerWorkspaceAccount account) async {
    stopped.add(profileId);
  }

  final reachable = <String>{};
  final pgnResumes = <(String, List<String>, int)>[];

  @override
  bool pgnFilesReachable(List<String> paths) =>
      paths.isNotEmpty && paths.every(reachable.contains);

  @override
  Future<void> resumePgnImport(
    String profileId,
    List<String> paths, {
    required int byteOffset,
  }) async {
    pgnResumes.add((profileId, paths, byteOffset));
  }
}

const _lichess = PlayerWorkspaceAccount(
  source: PlayerWorkspaceSource.lichess,
  username: 'drnykterstein',
);

String get _key => playerWorkspaceAccountOperationKey(_lichess);

void main() {
  late _MemoryStore store;
  late _FakeRunner runner;
  var now = 1000000;

  ImportJobsNotifier make() {
    runner.accounts['p1|$_key'] = _lichess;
    return ImportJobsNotifier(
      store: store,
      runner: runner,
      clock: () => now,
      jitter: () => 0,
      resumeDelay: const Duration(seconds: 5),
    );
  }

  void start(ImportJobsNotifier jobs, {bool first = true}) {
    jobs.taskStarted(
      profileId: 'p1',
      profileName: 'Magnus Carlsen',
      accountKey: _key,
      source: ImportSource.lichess,
      label: 'DrNykterstein',
      reinstall: false,
      firstDownload: first,
      expectedGames: 5100,
      expectedKind: ImportExpectedKind.about,
    );
  }

  setUp(() {
    store = _MemoryStore();
    runner = _FakeRunner();
    now = 1000000;
  });

  test('progress text drives phases and honest counts', () {
    fakeAsync((async) {
      final jobs = make();
      async.flushMicrotasks();
      start(jobs);
      var task = jobs.state.open.single.task(_key)!;
      expect(task.phase, ImportPhase.fetching);
      expect(task.counts.expectedKind, ImportExpectedKind.about);

      jobs.taskProgress(
        profileId: 'p1',
        accountKey: _key,
        message:
            'Lichess: preparing the complete game history on ChessEver - '
            '2,340 games received so far · 5,120 currently listed by Lichess.',
      );
      task = jobs.state.open.single.task(_key)!;
      expect(task.fetchStep, ImportFetchStep.serverPreparing);
      expect(task.counts.prepared, 2340);
      expect(task.counts.expected, 5120);
      expect(task.counts.expectedKind, ImportExpectedKind.exact);

      jobs.taskProgress(
        profileId: 'p1',
        accountKey: _key,
        message: 'Lichess: received latest source snapshot (5,120 games).',
      );
      jobs.taskProgress(
        profileId: 'p1',
        accountKey: _key,
        message: 'Preparing downloaded games...',
        fraction: 0,
      );
      task = jobs.state.open.single.task(_key)!;
      expect(task.phase, ImportPhase.parsing);
      expect(task.step, 1, reason: 'Download step (saving is part of it)');

      // A late download message never moves the task back.
      jobs.taskProgress(
        profileId: 'p1',
        accountKey: _key,
        message: 'Lichess: checking source cache...',
      );
      expect(jobs.state.open.single.task(_key)!.phase, ImportPhase.parsing);

      jobs.taskCommitted(
        profileId: 'p1',
        accountKey: _key,
        gameCount: 5120,
        newGames: 5120,
      );
      final job = jobs.state.jobs.single;
      expect(job.state, ImportJobState.done);
      expect(job.noticeSentAtMs, isNotNull);
      expect(job.tasks.single.cursor.committed, 5120);
      jobs.dispose();
    });
  });

  test('a transient failure waits with a countdown, then retries', () {
    fakeAsync((async) {
      final jobs = make();
      async.flushMicrotasks();
      start(jobs);
      final handled = jobs.taskFailed(
        profileId: 'p1',
        accountKey: _key,
        error:
            'ChessEver could not load the shared Lichess game cache. Please '
            'try again shortly.',
      );
      expect(handled, isTrue, reason: 'the job owns transient failures');
      final task = jobs.state.open.single.task(_key)!;
      expect(task.phase, ImportPhase.paused);
      expect(task.pauseReason, ImportPauseReason.serverBusy);
      expect(task.nextTryAtMs, now + 15000);
      expect(task.attempts, 1);

      async.elapse(const Duration(seconds: 14));
      expect(runner.resumed, isEmpty);
      async.elapse(const Duration(seconds: 2));
      expect(runner.resumed, ['p1|$_key']);
      jobs.dispose();
    });
  });

  test('six transient failures in a row end in retriesExhausted', () {
    fakeAsync((async) {
      final jobs = make();
      async.flushMicrotasks();
      runner.onResume = (profileId, key) => start(jobs);
      start(jobs);
      var handled = true;
      for (var i = 0; i < kImportMaxAttempts; i++) {
        handled = jobs.taskFailed(
          profileId: 'p1',
          accountKey: _key,
          error: 'Lichess is limiting downloads right now.',
        );
        if (!handled) break;
        jobs.tryNow(jobs.state.open.single.id, _key);
        async.flushMicrotasks();
      }
      expect(handled, isFalse);
      final task = jobs.state.jobs.single.tasks.single;
      expect(task.phase, ImportPhase.failed);
      expect(task.error!.code, ImportErrorCode.retriesExhausted);
      expect(jobs.state.jobs.single.state, ImportJobState.failed);
      jobs.dispose();
    });
  });

  test('offline twice in a row is paused/offline and probes every 20 s', () {
    fakeAsync((async) {
      final jobs = make();
      async.flushMicrotasks();
      start(jobs);
      const offline = 'SocketException: Failed host lookup: lichess.org';
      jobs.taskFailed(profileId: 'p1', accountKey: _key, error: offline);
      var task = jobs.state.open.single.task(_key)!;
      expect(task.pauseReason, ImportPauseReason.retryWait);
      start(jobs);
      jobs.taskFailed(profileId: 'p1', accountKey: _key, error: offline);
      task = jobs.state.open.single.task(_key)!;
      expect(task.pauseReason, ImportPauseReason.offline);
      expect(task.nextTryAtMs, isNull, reason: 'offline has no countdown');
      final attempts = task.attempts;
      async.elapse(const Duration(seconds: 21));
      expect(runner.resumed, isNotEmpty);
      start(jobs);
      jobs.taskFailed(profileId: 'p1', accountKey: _key, error: offline);
      expect(
        jobs.state.open.single.task(_key)!.attempts,
        attempts,
        reason: 'offline probes do not spend the retry budget',
      );
      jobs.dispose();
    });
  });

  test('a permanent failure is not retried and is left to the caller', () {
    fakeAsync((async) {
      final jobs = make();
      async.flushMicrotasks();
      start(jobs);
      final handled = jobs.taskFailed(
        profileId: 'p1',
        accountKey: _key,
        error:
            'This player dataset is larger than ChessEver currently supports.',
      );
      expect(handled, isFalse);
      final task = jobs.state.jobs.single.tasks.single;
      expect(task.phase, ImportPhase.failed);
      expect(task.error!.code, ImportErrorCode.tooLarge);
      async.elapse(const Duration(minutes: 5));
      expect(runner.resumed, isEmpty);
      jobs.dispose();
    });
  });

  test('quit pauses and persists; the next launch continues by itself', () {
    fakeAsync((async) {
      final first = make();
      async.flushMicrotasks();
      start(first);
      first.taskProgress(
        profileId: 'p1',
        accountKey: _key,
        message:
            'Lichess: preparing selected games - 812 games received so far.',
      );
      first.shuttingDown();
      // The workspace cancels its requests after shuttingDown.
      first.taskCancelled(profileId: 'p1', accountKey: _key);
      async.flushMicrotasks();
      final stored = store.file.jobs.single.tasks.single;
      expect(stored.phase, ImportPhase.paused);
      expect(stored.pauseReason, ImportPauseReason.quit);
      expect(stored.counts.prepared, 812);
      first.dispose();

      final second = make();
      async.flushMicrotasks();
      expect(
        second.state.open.single.task(_key)!.pauseReason,
        ImportPauseReason.quit,
      );
      async.elapse(const Duration(seconds: 4));
      expect(runner.resumed, isEmpty);
      async.elapse(const Duration(seconds: 2));
      expect(runner.resumed, ['p1|$_key']);
      second.dispose();
    });
  });

  test('stop keeps committed games and Download the rest reopens the job', () {
    fakeAsync((async) {
      final jobs = make();
      async.flushMicrotasks();
      start(jobs);
      final jobId = jobs.state.open.single.id;
      jobs.stop(jobId, _key);
      async.flushMicrotasks();
      expect(runner.stopped, ['p1']);
      expect(jobs.state.jobs.single.state, ImportJobState.cancelled);
      // The workspace's own cancel report after Stop changes nothing.
      jobs.taskCancelled(profileId: 'p1', accountKey: _key);
      runner.onResume = (profileId, key) => start(jobs, first: false);
      jobs.tryNow(jobId, _key);
      async.flushMicrotasks();
      expect(runner.resumed, ['p1|$_key']);
      expect(jobs.state.open.single.id, jobId, reason: 'same job reopens');
      expect(jobs.state.open.single.task(_key)!.phase, ImportPhase.fetching);
      jobs.dispose();
    });
  });

  test('a quiet Premium refusal on resume ends needsPremium, no paywall', () {
    fakeAsync((async) {
      final jobs = make();
      async.flushMicrotasks();
      start(jobs);
      jobs.taskFailed(
        profileId: 'p1',
        accountKey: _key,
        error: 'Please try again shortly.',
      );
      runner.denyPremium = true;
      jobs.tryNow(jobs.state.open.single.id, _key);
      async.flushMicrotasks();
      final task = jobs.state.jobs.single.tasks.single;
      expect(task.phase, ImportPhase.failed);
      expect(task.error!.code, ImportErrorCode.needsPremium);
      jobs.dispose();
    });
  });

  test('a ChessEver export cut by the proxy twice is serverTimeout', () {
    fakeAsync((async) {
      final jobs = make();
      async.flushMicrotasks();
      void startChessEver() => jobs.taskStarted(
        profileId: 'p1',
        profileName: 'Magnus Carlsen',
        accountKey: _key,
        source: ImportSource.chessever,
        label: 'Magnus Carlsen',
        reinstall: false,
        firstDownload: true,
      );
      const cut = 'DioException: 502 gamebase_upstream_unavailable';
      startChessEver();
      expect(
        jobs.taskFailed(profileId: 'p1', accountKey: _key, error: cut),
        isTrue,
      );
      expect(
        jobs.state.open.single.task(_key)!.pauseReason,
        ImportPauseReason.serverBusy,
      );
      startChessEver();
      expect(
        jobs.taskFailed(profileId: 'p1', accountKey: _key, error: cut),
        isFalse,
      );
      expect(
        jobs.state.jobs.single.tasks.single.error!.code,
        ImportErrorCode.serverTimeout,
      );
      jobs.dispose();
    });
  });

  test('a resume the workspace refuses never leaves the task queued', () {
    fakeAsync((async) {
      final jobs = make();
      async.flushMicrotasks();
      start(jobs);
      jobs.taskFailed(
        profileId: 'p1',
        accountKey: _key,
        error: 'Please try again shortly.',
      );
      jobs.tryNow(jobs.state.open.single.id, _key);
      async.flushMicrotasks();
      final task = jobs.state.jobs.single.tasks.single;
      expect(task.phase, ImportPhase.failed);
      jobs.dispose();
    });
  });

  test('notices: none for cancelled or for a refresh with no new games', () {
    fakeAsync((async) {
      final jobs = make();
      async.flushMicrotasks();
      final finished = <ImportJobFinished>[];
      jobs.finished.listen(finished.add);
      start(jobs, first: false);
      jobs.taskCommitted(
        profileId: 'p1',
        accountKey: _key,
        gameCount: 100,
        newGames: 0,
      );
      async.flushMicrotasks();
      expect(finished, isEmpty);

      start(jobs);
      jobs.taskCommitted(
        profileId: 'p1',
        accountKey: _key,
        gameCount: 120,
        newGames: 20,
      );
      async.flushMicrotasks();
      expect(finished, hasLength(1));

      start(jobs);
      jobs.stop(jobs.state.open.single.id, _key);
      async.flushMicrotasks();
      expect(finished, hasLength(1));
      jobs.dispose();
    });
  });

  ImportJobsFile storedRunning() => ImportJobsFile(
    jobs: [
      ImportJob(
        id: 'j_stored',
        profileId: 'p1',
        profileName: 'Magnus Carlsen',
        createdAtMs: now,
        tasks: [
          ImportTask(
            id: 't',
            source: ImportSource.lichess,
            accountKey: _key,
            label: 'DrNykterstein',
            phase: ImportPhase.fetching,
            fetchStep: ImportFetchStep.receiving,
            counts: const ImportCounts(received: 1200, expected: 5120),
          ),
        ],
      ),
    ],
  );

  test('the restored job is there on the first frame', () {
    fakeAsync((async) {
      final jobs = ImportJobsNotifier(
        store: store,
        runner: runner..accounts['p1|$_key'] = _lichess,
        clock: () => now,
        initial: storedRunning(),
      );
      // Synchronously, before any await.
      final task = jobs.state.open.single.task(_key)!;
      expect(task.pauseReason, ImportPauseReason.quit);
      expect(task.counts.received, 1200);
      expect(importJobsNeedQuitConfirm(jobs.state), isFalse);
      jobs.dispose();
    });
  });

  test('a tab that does not own storage shows, never runs or writes', () {
    fakeAsync((async) {
      store.file = storedRunning();
      final jobs = ImportJobsNotifier(
        store: store,
        runner: runner..accounts['p1|$_key'] = _lichess,
        clock: () => now,
        storeWriter: false,
        resumeDelay: const Duration(seconds: 1),
      );
      async.flushMicrotasks();
      final before = store.writes;
      async.elapse(const Duration(seconds: 10));
      final task = jobs.state.open.single.task(_key)!;
      expect(task.pauseReason, ImportPauseReason.otherTab);
      expect(runner.resumed, isEmpty);
      expect(store.writes, before);
      jobs.dispose();
    });
  });

  test('the quit confirm is for receiving or saving games only', () {
    fakeAsync((async) {
      final jobs = make();
      async.flushMicrotasks();
      start(jobs);
      expect(importJobsNeedQuitConfirm(jobs.state), isFalse, reason: 'server');
      jobs.taskReceiving(
        profileId: 'p1',
        accountKey: _key,
        expected: 100,
        gamesRead: 0,
        cursor: const {'etag': '"e"'},
      );
      expect(importJobsNeedQuitConfirm(jobs.state), isTrue);
      jobs.dispose();
    });
  });

  ImportJobsFile storedPgn() => ImportJobsFile(
    jobs: [
      ImportJob(
        id: 'j_pgn',
        kind: ImportJobKind.import,
        profileId: 'p1',
        profileName: 'Magnus Carlsen',
        createdAtMs: now,
        tasks: [
          const ImportTask(
            id: 't_pgn',
            source: ImportSource.pgnFile,
            accountKey: 'source:manual',
            label: 'games',
            phase: ImportPhase.parsing,
            cursor: ImportCursor({
              'paths': ['/data/games.pgn'],
              'byteOffset': 40960,
              'sizeBytes': 81920,
            }),
          ),
        ],
      ),
    ],
  );

  test('a PGN import cut by a quit continues at its byte offset', () {
    fakeAsync((async) {
      store.file = storedPgn();
      runner.reachable.add('/data/games.pgn');
      final jobs = make();
      async.flushMicrotasks();
      expect(
        jobs.state.open.single.tasks.single.pauseReason,
        ImportPauseReason.quit,
      );
      async.elapse(const Duration(seconds: 6));
      final resume = runner.pgnResumes.single;
      expect(resume.$1, 'p1');
      expect(resume.$2, ['/data/games.pgn']);
      expect(resume.$3, 40960);
      jobs.dispose();
    });
  });

  test('a PGN whose file is gone asks to import it again', () {
    fakeAsync((async) {
      store.file = storedPgn();
      final jobs = make();
      async.flushMicrotasks();
      final task = jobs.state.jobs.single.tasks.single;
      expect(task.phase, ImportPhase.failed);
      expect(task.error!.message, contains('Import the file again'));
      async.elapse(const Duration(seconds: 6));
      expect(runner.pgnResumes, isEmpty);
      jobs.dispose();
    });
  });

  test('terminal jobs older than 7 days are pruned on load', () {
    fakeAsync((async) {
      store.file = ImportJobsFile(
        jobs: [
          ImportJob(
            id: 'old',
            profileId: 'p_old',
            profileName: 'Old',
            createdAtMs: 0,
            finishedAtMs: now - const Duration(days: 8).inMilliseconds,
            tasks: const [
              ImportTask(
                id: 't',
                source: ImportSource.lichess,
                accountKey: 'k',
                label: 'x',
                phase: ImportPhase.done,
              ),
            ],
          ),
        ],
      );
      final jobs = make();
      async.flushMicrotasks();
      expect(jobs.state.jobs, isEmpty);
      jobs.dispose();
    });
  });

  group('with the real workspace', () {
    test(
      'a background sync keeps the selection and its wait off the account',
      () async {
        final repository = _Repository(
          PlayerWorkspaceSnapshot(
            players: [
              const PlayerWorkspacePlayer(
                id: 'a',
                displayName: 'Selected',
                createdAtMs: 1,
              ),
              const PlayerWorkspacePlayer(
                id: 'b',
                displayName: 'Background',
                createdAtMs: 2,
              ).withAccount(_lichess),
            ],
            selectedPlayerId: 'a',
          ),
        );
        final workspace = PlayerWorkspaceNotifier(
          workspaceRepository: repository,
          gamebaseRepository: GamebaseRepository(Dio()),
          localRepository: LocalChessDatabaseRepository(
            database: () => throw StateError('No local database work expected'),
          ),
        );
        await workspace.load();
        final jobs = ImportJobsNotifier(
          store: store,
          runner: WorkspaceImportJobRunner(workspace, () => workspace.state),
          jitter: () => 0,
          resumeDelay: const Duration(hours: 1),
        );
        workspace.importReporter = jobs;
        addTearDown(() {
          jobs.dispose();
          workspace.dispose();
        });

        await workspace.syncAccount(
          _lichess,
          playerId: 'b',
          interactive: false,
        );

        expect(workspace.state.selectedPlayerId, 'a');
        final player = workspace.state.players.firstWhere((p) => p.id == 'b');
        expect(player.account(PlayerWorkspaceSource.lichess)!.error, isNull);
        final task = jobs.state.forProfile('b')!.tasks.single;
        expect(task.phase, ImportPhase.paused);
        expect(task.pauseReason, ImportPauseReason.serverBusy);
        expect(repository.downloads, 1);
      },
    );
  });
}

class _Repository extends PlayerWorkspaceRepository {
  _Repository(this.snapshot);

  PlayerWorkspaceSnapshot snapshot;
  int downloads = 0;

  @override
  Future<PlayerWorkspaceSnapshot> loadSnapshot() async => snapshot;

  @override
  Future<void> saveSnapshot(PlayerWorkspaceSnapshot snapshot) async {
    this.snapshot = snapshot;
  }

  @override
  Future<PlayerWorkspaceDownloadedPgn> downloadLichessGames({
    required String username,
    int? sinceMs,
    PlayerDownloadPreferences preferences = const PlayerDownloadPreferences(),
    bool forceRefresh = false,
    int? expectedGameCount,
    PlayerWorkspaceProgress? onProgress,
    OperationCancellationToken? cancellationToken,
  }) async {
    downloads++;
    onProgress?.call(
      'Lichess: preparing selected games - 40 games received so far.',
      null,
    );
    throw StateError(
      'ChessEver could not load the shared Lichess game cache. '
      'Please try again shortly.',
    );
  }
}
