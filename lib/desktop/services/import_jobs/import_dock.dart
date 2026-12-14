import 'import_dock_io.dart'
    if (dart.library.js_interop) 'import_dock_web.dart'
    as platform;
import 'import_job_model.dart';

/// The Dock (macOS) and taskbar (Windows) while downloads run (hub
/// import-progress contract 6.5): a progress bar only for a single running
/// task with a real total; on Windows a moving bar when the total is not
/// known; nothing otherwise. macOS's Dock bar has no indeterminate state
/// that can be undone, so it shows only real fractions.
void reflectImportDockProgress(double? fraction, {required bool running}) =>
    platform.reflectImportDockProgress(fraction, running: running);

/// The Dock badge (macOS): the number of downloads that finished while the
/// window was not focused. Cleared when the window is focused.
void importDockBadgeFinished() => platform.importDockBadgeFinished();

/// The fraction the Dock shows for [jobs]: the single running task's real
/// fraction, or null.
double? importDockFraction(List<ImportJob> jobs) {
  final running = [
    for (final job in jobs)
      for (final task in job.tasks)
        if (task.phase.isRunning) task,
  ];
  if (running.length != 1) return null;
  return importTaskStepFraction(running.single);
}
