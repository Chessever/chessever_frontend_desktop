import 'package:chessever/desktop/services/import_jobs/import_dock.dart';
import 'package:chessever/desktop/services/import_jobs/import_job_model.dart';
import 'package:chessever/desktop/services/import_jobs/import_progress_copy.dart';
import 'package:chessever/desktop/services/import_notifications_io.dart'
    if (dart.library.js_interop) 'package:chessever/desktop/services/import_notifications_web.dart'
    as platform;

/// Tells the reader an import finished or failed while they were elsewhere.
///
/// * macOS, Windows, Linux: an OS notification through `local_notifier`
///   (already in pubspec). Clicking it brings the window forward.
/// * Browser: the Notification API, with permission asked only from the
///   `Notify me` button, shown while the tab is hidden. Clicking it focuses
///   the tab.
///
/// The OS notification is only sent while the app is not focused; inside the
/// app the shell shows a toast instead. Either way a click opens the profile
/// the job belongs to through [onOpen].
class ImportNotifications {
  ImportNotifications();

  /// Opens the job's profile. Set by the shell.
  void Function(String jobId)? onOpen;

  bool _permissionAsked = false;

  /// Browser: asks for notification permission from the `Notify me` click
  /// (a user gesture, contract 6.6). Desktop has nothing to ask: macOS shows
  /// its own prompt on the first notification.
  Future<void> requestPermission() async {
    if (_permissionAsked) return;
    _permissionAsked = true;
    try {
      await platform.requestImportNotificationPermission();
    } catch (_) {}
  }

  Future<void> jobFinished(ImportJob job, {required int nowMs}) async {
    try {
      if (await platform.importAppHasFocus()) return;
      // The Dock badge is the fallback where the notification is not shown
      // (macOS without permission for the deprecated notification center).
      importDockBadgeFinished();
      final text = importNoticeText(job, nowMs: nowMs);
      await platform.showImportNotification(
        id: 'import-${job.id}',
        title: text.title,
        body: text.body,
        onClick: () => onOpen?.call(job.profileId),
      );
    } catch (_) {
      // A notification is a courtesy; the activity row still shows the end.
    }
  }

  /// Browser only: whether `Notify me` can be offered (contract 5.2).
  bool get canOfferPermission => platform.importNotificationPermissionAskable();

  /// Browser tab chrome for the running jobs (contract 5.1, 6.6). No-ops on
  /// desktop.
  void reflectJobs(List<ImportJob> open) {
    try {
      final running = [
        for (final job in open)
          for (final task in job.tasks)
            if (task.phase.isRunning) task,
      ];
      if (running.isEmpty) {
        platform.setImportTitlePrefix(null);
      } else if (running.length == 1) {
        final task = running.single;
        final counts = task.counts;
        double? fraction;
        if (task.source == ImportSource.pgnFile) {
          fraction = counts.readFraction;
        } else if (counts.expectedKind == ImportExpectedKind.exact &&
            (counts.expected ?? 0) > 0 &&
            task.fetchStep == ImportFetchStep.serverPreparing &&
            counts.prepared != null) {
          fraction = counts.prepared! / counts.expected!;
        }
        platform.setImportTitlePrefix(
          fraction == null
              ? 'Downloading · '
              : '(${(fraction * 100).floor().clamp(0, 99)}%) ',
        );
      } else {
        platform.setImportTitlePrefix('Downloading · ');
      }
      platform.setImportUnloadGuard(
        running.any(
          (task) =>
              task.phase == ImportPhase.parsing ||
              (task.phase == ImportPhase.fetching &&
                  task.fetchStep == ImportFetchStep.receiving),
        ),
      );
    } catch (_) {}
  }
}
