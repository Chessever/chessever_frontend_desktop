import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/services/import_jobs/import_job_model.dart';
import 'package:chessever/desktop/services/import_jobs/import_progress_copy.dart';
import 'package:chessever/desktop/models/player_workspace_models.dart';
import 'package:chessever/desktop/shell/desktop_activity_row.dart';
import 'package:chessever/desktop/state/import_jobs.dart';
import 'package:chessever/desktop/widgets/import_progress/import_progress_widgets.dart';

const _now = 1000000;

ImportTask _task({
  ImportPhase phase = ImportPhase.fetching,
  ImportFetchStep? step = ImportFetchStep.serverPreparing,
  ImportCounts counts = const ImportCounts(),
  ImportPauseReason? reason,
  int? nextTry,
  ImportTaskError? error,
}) => ImportTask(
  id: 't',
  source: ImportSource.lichess,
  accountKey: 'account:lichess',
  label: '@drnykterstein',
  phase: phase,
  fetchStep: step,
  counts: counts,
  pauseReason: reason,
  nextTryAtMs: nextTry,
  error: error,
);

Widget _host(Widget child, {bool reduceMotion = false}) => MaterialApp(
  home: MediaQuery(
    data: MediaQueryData(disableAnimations: reduceMotion),
    child: Scaffold(body: SizedBox(width: 320, child: child)),
  ),
);

void main() {
  testWidgets('a count with no total shows a live count, no percent', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(
        ImportTaskRow(
          task: _task(counts: const ImportCounts(prepared: 2340)),
          nowMs: _now,
        ),
      ),
    );
    expect(find.text('Lichess · @drnykterstein'), findsOneWidget);
    expect(
      find.text('Collecting games from Lichess · 2,340 so far'),
      findsOneWidget,
    );
    expect(find.textContaining('%'), findsNothing);
    expect(find.text('Step 1 of 3 · Collect'), findsOneWidget);
    // Indeterminate: the travelling segment runs; nothing is gated on it.
    await tester.pump(const Duration(milliseconds: 800));
    expect(find.textContaining('2,340'), findsOneWidget);
  });

  testWidgets('a real total fills the current step', (tester) async {
    final task = _task(
      counts: const ImportCounts(
        prepared: 2500,
        expected: 5000,
        expectedKind: ImportExpectedKind.exact,
      ),
    );
    expect(importTaskStepFraction(task), 0.5);
    await tester.pumpWidget(_host(ImportTaskRow(task: task, nowMs: _now)));
    await tester.pumpAndSettle();
    expect(
      find.text('Collecting games from Lichess · 2,500 of 5,000'),
      findsOneWidget,
    );
  });

  testWidgets('reduced motion shows a static segment and still settles', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(ImportTaskRow(task: _task(), nowMs: _now), reduceMotion: true),
    );
    // No ticker runs, so pumpAndSettle returns.
    await tester.pumpAndSettle();
    expect(find.text('Collecting games from Lichess'), findsOneWidget);
  });

  testWidgets('a wait shows its reason, a countdown and Try now', (
    tester,
  ) async {
    ImportTaskAction? pressed;
    await tester.pumpWidget(
      _host(
        ImportTaskRow(
          task: _task(
            phase: ImportPhase.paused,
            reason: ImportPauseReason.serverBusy,
            nextTry: _now + 45000,
          ),
          nowMs: _now,
          onAction: (action) => pressed = action,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      find.text('Our server is busy · trying again in 0:45'),
      findsOneWidget,
    );
    await tester.tap(find.text('Try now'));
    expect(pressed, ImportTaskAction.tryNow);
  });

  testWidgets('a failure reads in red with Try again', (tester) async {
    await tester.pumpWidget(
      _host(
        ImportTaskRow(
          task: _task(
            phase: ImportPhase.failed,
            error: const ImportTaskError(
              code: ImportErrorCode.retriesExhausted,
              message: 'x',
            ),
          ),
          nowMs: _now,
          onAction: (_) {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    final line = tester.widget<Text>(
      find.text("Couldn't finish after 6 tries"),
    );
    expect(line.style!.color, isNot(Colors.white));
    expect(find.text('Try again'), findsOneWidget);
  });

  testWidgets('the activity row shows the job line and opens the downloads', (
    tester,
  ) async {
    final container = ProviderContainer(
      overrides: [importJobsProvider.overrideWith((ref) => _StaticJobs())],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: _host(const DesktopActivityRow(expanded: true)),
      ),
    );
    await tester.pump();
    expect(find.text("Magnus Carlsen's games"), findsOneWidget);
    expect(
      find.text('Collecting games from Lichess · 812 so far'),
      findsOneWidget,
    );
    await tester.tap(find.text("Magnus Carlsen's games"));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Lichess · @drnykterstein'), findsOneWidget);
    expect(find.text('Stop'), findsOneWidget);
  });

  testWidgets('a 30-character name does not overflow at 320 px', (
    tester,
  ) async {
    final long = _task().copyWith(label: '@abcdefghijklmnopqrstuvwxyz1234');
    await tester.pumpWidget(_host(ImportTaskRow(task: long, nowMs: _now)));
    await tester.pump();
    expect(tester.takeException(), isNull);
  });
}

class _StaticJobs extends ImportJobsNotifier {
  _StaticJobs()
    : super(
        store: _NoStore(),
        runner: _NoRunner(),
        resumeDelay: Duration.zero,
      ) {
    state = ImportJobsState(
      loaded: true,
      jobs: [
        ImportJob(
          id: 'j',
          profileId: 'p',
          profileName: 'Magnus Carlsen',
          createdAtMs: DateTime.now().millisecondsSinceEpoch,
          tasks: [_task(counts: const ImportCounts(prepared: 812))],
        ),
      ],
    );
  }
}

class _NoStore extends ImportJobStore {
  @override
  Future<ImportJobsFile> read() async => const ImportJobsFile();

  @override
  Future<void> write(ImportJobsFile file) async {}
}

class _NoRunner implements ImportJobRunner {
  @override
  PlayerWorkspaceAccount? accountFor(String profileId, String accountKey) =>
      null;

  @override
  Future<void> get ready => Future<void>.value();

  @override
  Future<void> resume(
    String profileId,
    PlayerWorkspaceAccount account, {
    required bool reinstall,
  }) async {}

  @override
  Future<void> stop(String profileId, PlayerWorkspaceAccount account) async {}

  @override
  bool pgnFilesReachable(List<String> paths) => false;

  @override
  Future<void> resumePgnImport(
    String profileId,
    List<String> paths, {
    required int byteOffset,
  }) async {}
}
