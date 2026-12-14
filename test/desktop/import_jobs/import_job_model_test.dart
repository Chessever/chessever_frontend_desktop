import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import 'package:chessever/desktop/models/import_eta.dart';
import 'package:chessever/desktop/models/import_job.dart';
import 'package:chessever/desktop/models/import_progress_copy.dart';

ImportTask _task({
  ImportPhase phase = ImportPhase.fetching,
  ImportSource source = ImportSource.lichess,
  String key = 'account:lichess',
  ImportCounts counts = const ImportCounts(),
}) => ImportTask(
  id: 't_${source.name}',
  source: source,
  accountKey: key,
  label: 'DrNykterstein',
  phase: phase,
  counts: counts,
);

ImportJob _job(List<ImportTask> tasks, {bool combining = false}) => ImportJob(
  id: 'j_1',
  profileId: 'p_1',
  profileName: 'Magnus Carlsen',
  createdAtMs: 1,
  tasks: tasks,
  combining: combining,
);

void main() {
  group('transitions (contract 2.3)', () {
    const legal = <(ImportPhase, ImportPhase)>[
      (ImportPhase.queued, ImportPhase.fetching),
      (ImportPhase.queued, ImportPhase.parsing),
      (ImportPhase.fetching, ImportPhase.fetching),
      (ImportPhase.fetching, ImportPhase.parsing),
      (ImportPhase.parsing, ImportPhase.indexing),
      (ImportPhase.indexing, ImportPhase.analysing),
      (ImportPhase.indexing, ImportPhase.done),
      (ImportPhase.analysing, ImportPhase.done),
      (ImportPhase.fetching, ImportPhase.paused),
      (ImportPhase.parsing, ImportPhase.paused),
      (ImportPhase.indexing, ImportPhase.paused),
      (ImportPhase.paused, ImportPhase.fetching),
      (ImportPhase.paused, ImportPhase.parsing),
      (ImportPhase.failed, ImportPhase.queued),
      (ImportPhase.cancelled, ImportPhase.queued),
    ];

    test('every legal transition succeeds', () {
      for (final (from, to) in legal) {
        expect(canTransitionImportPhase(from, to), isTrue, reason: '$from -> $to');
      }
    });

    test('any open phase can fail or be cancelled; terminal ones cannot', () {
      for (final from in ImportPhase.values) {
        expect(
          canTransitionImportPhase(from, ImportPhase.failed),
          from.isOpen,
          reason: '$from -> failed',
        );
        expect(
          canTransitionImportPhase(from, ImportPhase.cancelled),
          from.isOpen,
          reason: '$from -> cancelled',
        );
      }
    });

    test('done is terminal and running phases never move backward', () {
      for (final to in ImportPhase.values) {
        expect(canTransitionImportPhase(ImportPhase.done, to), isFalse);
      }
      expect(
        canTransitionImportPhase(ImportPhase.parsing, ImportPhase.fetching),
        isFalse,
      );
      expect(
        canTransitionImportPhase(ImportPhase.indexing, ImportPhase.parsing),
        isFalse,
      );
      expect(
        canTransitionImportPhase(ImportPhase.done, ImportPhase.queued),
        isFalse,
      );
    });

    test('failed and cancelled reopen with the cursor kept', () {
      final stopped = _task(phase: ImportPhase.cancelled).copyWith(
        cursor: const ImportCursor({'committed': 2340}),
      );
      final reopened = stopped.moved(ImportPhase.queued, 10);
      expect(reopened.phase, ImportPhase.queued);
      expect(reopened.cursor.committed, 2340);
    });
  });

  group('derived job state (contract 2.3)', () {
    test('every mix', () {
      expect(_job([_task()]).state, ImportJobState.running);
      expect(
        _job([_task(phase: ImportPhase.paused)]).state,
        ImportJobState.paused,
      );
      expect(
        _job([_task(phase: ImportPhase.done)]).state,
        ImportJobState.done,
      );
      expect(
        _job([
          _task(phase: ImportPhase.done),
          _task(phase: ImportPhase.failed, key: 'b'),
        ]).state,
        ImportJobState.partial,
      );
      expect(
        _job([_task(phase: ImportPhase.failed)]).state,
        ImportJobState.failed,
      );
      expect(
        _job([_task(phase: ImportPhase.cancelled)]).state,
        ImportJobState.cancelled,
      );
      expect(
        _job([_task(phase: ImportPhase.done)], combining: true).state,
        ImportJobState.running,
      );
    });
  });

  group('JSON (contract 2.4)', () {
    test('round trip keeps unknown keys', () {
      final raw = {
        'schema': 1,
        'jobs': [
          {
            'id': 'j_3f9c',
            'kind': 'download',
            'profileId': 'p_1',
            'profileName': 'Magnus Carlsen',
            'profileKind': 'opponent',
            'userVisible': true,
            'wantsNotice': true,
            'noticeSentAtMs': null,
            'createdAtMs': 1765700000000,
            'updatedAtMs': 1765700420000,
            'finishedAtMs': null,
            'futureJobKey': 'kept',
            'tasks': [
              {
                'id': 't_lichess_drnykterstein',
                'source': 'lichess',
                'accountKey': 'lichess:drnykterstein',
                'label': 'DrNykterstein',
                'scopeKey': 'blitz,rapid|m2025-12|',
                'phase': 'fetching',
                'fetchStep': 'serverPreparing',
                'attempts': 0,
                'futureTaskKey': 7,
                'counts': {
                  'expected': null,
                  'expectedKind': 'unknown',
                  'prepared': 2340,
                  'received': 0,
                  'committed': 0,
                  'futureCount': 1,
                },
                'cursor': {'sinceMs': 5, 'etag': 'abc'},
              },
            ],
          },
        ],
        'cursors': {'lichess:drnykterstein|x': {'committed': 1}},
      };
      final file = ImportJobsFile.fromJson(jsonDecode(jsonEncode(raw)));
      final again = jsonDecode(jsonEncode(file.toJson())) as Map;
      final job = (again['jobs'] as List).single as Map;
      final task = (job['tasks'] as List).single as Map;
      expect(job['futureJobKey'], 'kept');
      expect(task['futureTaskKey'], 7);
      expect((task['counts'] as Map)['futureCount'], 1);
      expect((task['counts'] as Map)['prepared'], 2340);
      expect((task['cursor'] as Map)['etag'], 'abc');
      expect(again['cursors'], raw['cursors']);
      expect(again['schema'], 1);
    });

    test('an unknown phase reads as paused/retryWait', () {
      final task = ImportTask.fromJson({
        'id': 't',
        'accountKey': 'k',
        'source': 'lichess',
        'phase': 'teleporting',
      })!;
      expect(task.phase, ImportPhase.paused);
      expect(task.pauseReason, ImportPauseReason.retryWait);
    });

    test('a newer schema and a broken file read as empty', () {
      expect(ImportJobsFile.fromJson({'schema': 2, 'jobs': [{}]}).jobs, isEmpty);
      expect(ImportJobsFile.fromJson('garbage').jobs, isEmpty);
      expect(ImportJobsFile.fromJson(null).jobs, isEmpty);
    });

    test('after a restart running tasks are paused/quit, cursor kept', () {
      final job = _job([
        _task().copyWith(cursor: const ImportCursor({'committed': 12})),
        _task(phase: ImportPhase.done, key: 'b'),
      ]);
      final restored = job.restoredAfterRestart(99);
      expect(restored.tasks.first.phase, ImportPhase.paused);
      expect(restored.tasks.first.pauseReason, ImportPauseReason.quit);
      expect(restored.tasks.first.cursor.committed, 12);
      expect(restored.tasks.last.phase, ImportPhase.done);
    });
  });

  group('cursor', () {
    test('counts only move forward', () {
      const cursor = ImportCursor({'committed': 500, 'gamesConsumed': 900});
      final merged = cursor.merged({'committed': 300, 'gamesConsumed': 1200});
      expect(merged.committed, 500);
      expect(merged.gamesConsumed, 1200);
    });
  });

  group('backoff (contract 7.2)', () {
    test('visible schedule, cap, Retry-After floor and jitter bounds', () {
      expect(importRetryDelay(1), const Duration(seconds: 15));
      expect(importRetryDelay(2), const Duration(minutes: 1));
      expect(importRetryDelay(3), const Duration(minutes: 2));
      expect(importRetryDelay(4), const Duration(minutes: 8));
      expect(importRetryDelay(5), const Duration(minutes: 32));
      expect(importRetryDelay(30), const Duration(hours: 24));
      expect(
        importRetryDelay(1, retryAfter: const Duration(minutes: 3)),
        const Duration(minutes: 3),
      );
      expect(importRetryDelay(1, jitter: 1), const Duration(seconds: 18));
      expect(importRetryDelay(1, jitter: -1), const Duration(seconds: 12));
      expect(importRetryDelay(1, userVisible: false), const Duration(minutes: 2));
    });
  });

  group('classification (contract 7.1)', () {
    test('signals map to classes', () {
      expect(
        classifyImportFailure('SocketException: Failed host lookup'),
        ImportFailureClass.offline,
      );
      expect(
        classifyImportFailure(
          'Lichess is limiting downloads right now. Please wait one minute and try again.',
        ),
        ImportFailureClass.rateLimited,
      );
      expect(
        classifyImportFailure(
          'ChessEver could not load the shared Lichess game cache. Please try again shortly.',
        ),
        ImportFailureClass.serverBusy,
      );
      expect(
        classifyImportFailure(
          'This player dataset is larger than ChessEver currently supports.',
        ),
        ImportFailureClass.tooLarge,
      );
      expect(classifyImportFailure('No playable entries were found.'),
          ImportFailureClass.unreadable);
      expect(classifyImportFailure('Something odd'), ImportFailureClass.unknown);
      expect(ImportFailureClass.serverBusy.transient, isTrue);
      expect(ImportFailureClass.tooLarge.transient, isFalse);
    });
  });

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
    expect(importStepNames(ImportSource.lichess), ['Collect', 'Download', 'Build']);
    expect(importStepNames(ImportSource.pgnFile), ['Read', 'Build']);
    expect(
      importStepNames(ImportSource.chessever),
      ['Gather', 'Download', 'Build'],
    );
    final saving = _task(phase: ImportPhase.parsing);
    expect(importTaskStep(saving).step, 1, reason: 'saving is Download');
  });

  test('the server step says you can leave after 60 s', () {
    final task = _task().copyWith(
      fetchStep: ImportFetchStep.serverPreparing,
      phaseStartedAtMs: 1000,
    );
    expect(importTaskSecondLine(task, nowMs: 30000), isNull);
    expect(
      importTaskSecondLine(task, nowMs: 62000),
      'This runs on our server. You can leave, it keeps going.',
    );
    expect(
      importTaskLine(
        _task(phase: ImportPhase.failed).copyWith(
          error: const ImportTaskError(
            code: ImportErrorCode.needsPremium,
            message: 'x',
          ),
        ),
        nowMs: 0,
      ),
      'Downloading games needs Premium',
    );
  });

  group('ETA (contract 3.3)', () {
    test('no ETA before 3 samples over 20 s, then a stable one', () {
      final eta = ImportEtaTracker();
      expect(eta.add(0, 0, 1000), isNull);
      expect(eta.add(10000, 100, 1000), isNull);
      expect(eta.add(15000, 150, 1000), isNull, reason: 'under 20 s');
      expect(eta.add(20000, 200, 1000), isNull, reason: 'one estimate');
      expect(eta.add(25000, 250, 1000), isNull, reason: 'two estimates');
      final shown = eta.add(30000, 300, 1000);
      expect(shown, isNotNull);
      expect(shown!.inSeconds, inInclusiveRange(60, 80));
    });

    test('indeterminate steps never get an ETA', () {
      final eta = ImportEtaTracker();
      for (var i = 0; i < 10; i++) {
        expect(eta.add(i * 10000, i * 100, null), isNull);
      }
    });

    test('never under 15 s', () {
      final eta = ImportEtaTracker();
      Duration? last;
      for (var i = 0; i <= 10; i++) {
        last = eta.add(i * 5000, i * 99, 1000);
      }
      expect(last, isNull);
    });
  });

  group('copy (contract 3.5)', () {
    test('golden lines', () {
      const now = 100000;
      expect(
        importTaskLine(
          _task(
            counts: const ImportCounts(prepared: 2340),
          ).copyWith(fetchStep: ImportFetchStep.serverPreparing),
          nowMs: now,
        ),
        'Collecting games from Lichess · 2,340 so far',
      );
      expect(
        importTaskLine(
          _task(
            counts: const ImportCounts(
              prepared: 2340,
              expected: 5120,
              expectedKind: ImportExpectedKind.exact,
            ),
          ).copyWith(fetchStep: ImportFetchStep.serverPreparing),
          nowMs: now,
          eta: const Duration(minutes: 3),
        ),
        'Collecting games from Lichess · 2,340 of 5,120 · about 3 min left',
      );
      expect(
        importTaskLine(
          _task(
            counts: const ImportCounts(
              prepared: 2340,
              expected: 5120,
              expectedKind: ImportExpectedKind.about,
            ),
          ).copyWith(fetchStep: ImportFetchStep.serverPreparing),
          nowMs: now,
        ),
        'Collecting games from Lichess · 2,340 so far',
        reason: '"of" only with an exact total',
      );
      expect(
        importTaskLine(
          _task(
            source: ImportSource.chessever,
            counts: const ImportCounts(
              expected: 5100,
              expectedKind: ImportExpectedKind.about,
            ),
          ).copyWith(
            fetchStep: ImportFetchStep.gathering,
            phaseStartedAtMs: now - 40000,
          ),
          nowMs: now,
        ),
        'Gathering about 5,100 games on our server · 40 s',
      );
      expect(
        importTaskLine(
          _task(phase: ImportPhase.paused).copyWith(
            pauseReason: ImportPauseReason.rateLimited,
            nextTryAtMs: now + 45000,
          ),
          nowMs: now,
        ),
        'Lichess asked us to slow down · trying again in 0:45',
      );
      expect(
        importTaskLine(
          _task(phase: ImportPhase.paused).copyWith(
            pauseReason: ImportPauseReason.retryWait,
            nextTryAtMs: now + 90000,
            attempts: 2,
          ),
          nowMs: now,
        ),
        "Couldn't reach Lichess · trying again in 1:30 · try 2 of 6",
      );
      expect(
        importTaskLine(
          _task(phase: ImportPhase.paused).copyWith(
            pauseReason: ImportPauseReason.offline,
          ),
          nowMs: now,
        ),
        'Paused · no connection. Continues when you are back online.',
      );
      expect(
        importTaskLine(
          _task(phase: ImportPhase.paused).copyWith(
            pauseReason: ImportPauseReason.quit,
          ),
          nowMs: now,
        ),
        'Continuing where it stopped',
      );
      expect(
        importTaskLine(
          _task(phase: ImportPhase.cancelled).copyWith(
            cursor: const ImportCursor({'committed': 2340}),
          ),
          nowMs: now,
        ),
        'Stopped · 2,340 games kept',
      );
      expect(
        importTaskLine(
          _task(
            phase: ImportPhase.done,
            counts: const ImportCounts(committed: 5120, newGames: 5120),
          ).copyWith(cursor: const ImportCursor({'firstDownload': true})),
          nowMs: now,
        ),
        '5,120 games ready',
      );
      expect(
        importTaskLine(
          _task(
            phase: ImportPhase.done,
            counts: const ImportCounts(committed: 5132, newGames: 12),
          ),
          nowMs: now,
        ),
        '12 new games',
      );
      expect(
        importTaskLine(
          _task(
            phase: ImportPhase.done,
            counts: const ImportCounts(committed: 5132, newGames: 0),
          ),
          nowMs: now,
        ),
        'No new games',
      );
      expect(
        importTaskLine(
          _task(
            source: ImportSource.pgnFile,
            phase: ImportPhase.parsing,
            counts: const ImportCounts(readFraction: 0.416),
          ).copyWith(label: 'games.pgn'),
          nowMs: now,
        ),
        'Reading games.pgn · 41%',
      );
    });

    test('titles, countdowns and thousands separators', () {
      expect(importCount(1234567), '1,234,567');
      expect(importCount(999), '999');
      expect(importCountdown(const Duration(seconds: 45)), 'in 0:45');
      expect(importCountdown(const Duration(minutes: 32)), 'in 32 min');
      expect(importCountdown(const Duration(hours: 2)), 'in about 2 h');
      expect(importTaskTitle(_task()), 'Lichess · DrNykterstein');
      expect(importJobTitle(_job([_task()])), "Magnus Carlsen's games");
      expect(
        importEtaText(const Duration(seconds: 40)),
        'about 40 sec left',
      );
      expect(importEtaText(const Duration(minutes: 61)), 'about 1 hour left');
    });

    test('job lines', () {
      const now = 1000;
      final ready = _task(
        phase: ImportPhase.done,
        counts: const ImportCounts(committed: 9012),
      );
      expect(importJobLine(_job([ready]), nowMs: now), 'Ready · 9,012 games');
      expect(
        importJobLine(
          _job([
            ready,
            _task(phase: ImportPhase.failed, source: ImportSource.chesscom, key: 'c'),
          ]),
          nowMs: now,
        ),
        "1 of 2 sources ready · Chess.com didn't finish",
      );
      expect(
        importJobLine(_job([ready], combining: true), nowMs: now),
        'Combining sources',
      );
    });

    test('no string contains an em or en dash', () {
      const now = 5000;
      final lines = <String>[];
      for (final phase in ImportPhase.values) {
        for (final reason in [null, ...ImportPauseReason.values]) {
          for (final code in [null, ...ImportErrorCode.values]) {
            final task = _task(phase: phase).copyWith(
              pauseReason: reason,
              nextTryAtMs: now + 1000,
              error:
                  code == null
                      ? null
                      : ImportTaskError(code: code, message: 'x'),
            );
            lines.add(importTaskLine(task, nowMs: now));
          }
        }
      }
      for (final state in ImportJobState.values) {
        final job = _job([
          _task(
            phase: switch (state) {
              ImportJobState.running => ImportPhase.fetching,
              ImportJobState.paused => ImportPhase.paused,
              ImportJobState.failed => ImportPhase.failed,
              ImportJobState.cancelled => ImportPhase.cancelled,
              _ => ImportPhase.done,
            },
          ),
        ]);
        lines
          ..add(importJobLine(job, nowMs: now))
          ..add(importToastText(job))
          ..add(importNoticeText(job, nowMs: now).title)
          ..add(importNoticeText(job, nowMs: now).body);
      }
      for (final line in lines) {
        expect(line.contains('—'), isFalse, reason: line);
        expect(line.contains('–'), isFalse, reason: line);
      }
    });
  });
}
