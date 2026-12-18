import 'dart:async';

import 'package:flutter/material.dart';
import 'package:chessever/web/web_analytics.dart';
import 'package:forui/forui.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/services/import_jobs/import_job_model.dart';
import 'package:chessever/desktop/services/import_jobs/import_progress_copy.dart';
import 'package:chessever/desktop/models/player_workspace_models.dart';
import 'package:chessever/desktop/state/current_user_profile.dart';
import 'package:chessever/desktop/state/desktop_tabs.dart';
import 'package:chessever/desktop/services/desktop_web_navigation.dart';
import 'package:chessever/desktop/site_pages/site_page_model.dart';
import 'package:chessever/desktop/state/import_jobs.dart';
import 'package:chessever/desktop/state/my_prep_profile.dart';
import 'package:chessever/desktop/state/player_workspace.dart';
import 'package:chessever/desktop/widgets/cursor_mode.dart';
import 'package:chessever/desktop/widgets/desktop_dialog.dart';
import 'package:chessever/desktop/widgets/desktop_dialog_button.dart';
import 'package:chessever/desktop/widgets/desktop_tooltip.dart';
import 'package:chessever/desktop/widgets/import_progress/import_progress_widgets.dart';
import 'package:chessever/theme/app_theme.dart';

/// Opens the profile a job belongs to.
typedef ImportJobOpener = void Function(ImportJob job);

/// Opens [job]'s profile: My Games for the reader's own profile, else the
/// player's Players tab (contract 6.5). Works from a notification click,
/// when the widget that started the download may be gone.
void openImportJobProfile(ProviderContainer container, ImportJob job) {
  final workspace = container.read(playerWorkspaceProvider);
  PlayerWorkspacePlayer? player;
  for (final candidate in workspace.players) {
    if (candidate.id == job.profileId) player = candidate;
  }
  if (job.profileKind == ImportProfileKind.mine) {
    container.read(playProfileShowPrepRequestProvider.notifier).state = true;
    container
        .read(desktopTabsProvider.notifier)
        .open(
          TabKind.userProfile,
          title: 'My profile',
          reuseExisting: true,
          focus: true,
        );
    return;
  }
  if (player == null) return;
  openPlayerWorkspaceTabFromContainer(container, player);
}

/// Height of the activity row, both rail widths (contract 5.1: the sidebar
/// footer grows by this while the row shows).
const double kDesktopActivityRowHeight = 46;

/// Whether [job]'s profile is the active tab, where its panel shows the
/// completion moment and no toast is needed (contract 5.4).
bool importJobIsOnScreen(ProviderContainer container, ImportJob job) {
  final active = container.read(desktopTabsProvider).active;
  if (active == null) return false;
  if (job.profileKind == ImportProfileKind.mine) {
    return active.kind == TabKind.userProfile;
  }
  if (active.kind != TabKind.players) return false;
  final shown =
      container.read(playerWorkspacePlayerByTabIdProvider)[active.id] ??
      playerWorkspacePlayerIdFromTab(active);
  return shown == job.profileId;
}

/// The jobs the activity row shows: open ones, and a finished one for the
/// 6 s before it moves to Recent (contract 5.4).
List<ImportJob> activityRowJobs(ImportJobsState state) => state.visible;

/// The sidebar's activity row (contract 5.1): the running job's line from
/// any pane, opening the downloads popover with per-source rows.
class DesktopActivityRow extends ConsumerStatefulWidget {
  const DesktopActivityRow({super.key, required this.expanded});

  final bool expanded;

  @override
  ConsumerState<DesktopActivityRow> createState() => _DesktopActivityRowState();
}

class _DesktopActivityRowState extends ConsumerState<DesktopActivityRow>
    with SingleTickerProviderStateMixin {
  late final FPopoverController _popover = FPopoverController(vsync: this);
  bool _hovered = false;

  @override
  void dispose() {
    _popover.dispose();
    super.dispose();
  }

  void _toggle() {
    if (_popover.status == AnimationStatus.completed ||
        _popover.status == AnimationStatus.forward) {
      _popover.hide();
    } else {
      _popover.show();
      ref.read(importJobsProvider.notifier).markSeen();
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(importJobsProvider);
    return ImportClock(
      active: state.open.isNotEmpty,
      builder: (context, nowMs) {
        final jobs = activityRowJobs(state);
        if (jobs.isEmpty) return const SizedBox.shrink();
        final notifier = ref.read(importJobsProvider.notifier);
        return FTheme(
          data: context.chessColors.forui,
          child: FPopover(
            controller: _popover,
            popoverAnchor: Alignment.bottomLeft,
            childAnchor: Alignment.bottomRight,
            spacing: const FPortalSpacing(10),
            hideRegion: FPopoverHideRegion.excludeChild,
            popoverBuilder:
                (context, _) => Consumer(
                  builder: (context, ref, _) {
                    final live = ref.watch(importJobsProvider);
                    return ImportDownloadsPanel(
                      state: live,
                      etaFor: notifier.etaFor,
                      onAction:
                          (job, task, action) => _runAction(
                            ProviderScope.containerOf(context, listen: false),
                            notifier,
                            job,
                            task,
                            action,
                          ),
                      onOpen: (job) {
                        _popover.hide();
                        openImportJobProfile(
                          ProviderScope.containerOf(context, listen: false),
                          job,
                        );
                      },
                      onNotifyMe:
                          ref
                                  .read(importNotificationsProvider)
                                  .canOfferPermission
                              ? () => unawaited(
                                ref
                                    .read(importNotificationsProvider)
                                    .requestPermission(),
                              )
                              : null,
                    );
                  },
                ),
            child: _RowBody(
              jobs: jobs,
              nowMs: nowMs,
              expanded: widget.expanded,
              hovered: _hovered,
              eta:
                  jobs.first.tasks.length == 1
                      ? notifier.etaFor(
                        jobs.first.profileId,
                        jobs.first.tasks.single.accountKey,
                      )
                      : null,
              onHover: (value) => setState(() => _hovered = value),
              onTap: _toggle,
            ),
          ),
        );
      },
    );
  }
}

void _runAction(
  ProviderContainer container,
  ImportJobsNotifier notifier,
  ImportJob job,
  ImportTask task,
  ImportTaskAction action,
) {
  switch (action) {
    case ImportTaskAction.stop:
      unawaited(notifier.stop(job.id, task.accountKey));
    case ImportTaskAction.tryNow:
    case ImportTaskAction.tryAgain:
    case ImportTaskAction.downloadTheRest:
      unawaited(notifier.tryNow(job.id, task.accountKey));
    case ImportTaskAction.seePremium:
      WebEvent.premiumClick.track(WebPlacement.sidebar);
      unawaited(openDesktopWebLocation(SitePage.premium.webAppUri, container));
    case ImportTaskAction.downloadOptions:
      // The options live on the source card of the player's profile.
      openImportJobProfile(container, job);
    case ImportTaskAction.none:
      break;
  }
}

class _RowBody extends StatelessWidget {
  const _RowBody({
    required this.jobs,
    required this.nowMs,
    required this.expanded,
    required this.hovered,
    required this.eta,
    required this.onHover,
    required this.onTap,
  });

  final List<ImportJob> jobs;
  final int nowMs;
  final bool expanded;
  final bool hovered;
  final Duration? eta;
  final ValueChanged<bool> onHover;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final job = jobs.first;
    final open = jobs.where((j) => j.isOpen).length;
    final title = open > 1 ? '$open downloads' : importJobTitle(job);
    final line = importJobLine(job, nowMs: nowMs, eta: eta);
    final fraction = _jobFraction(job);
    final waiting = job.state == ImportJobState.paused;
    final failed =
        job.state == ImportJobState.failed ||
        job.state == ImportJobState.partial;
    final finished = !job.isOpen;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
      child: CursorAware(
        mode: CursorMode.hover,
        child: MouseRegion(
          onEnter: (_) => onHover(true),
          onExit: (_) => onHover(false),
          child: Semantics(
            button: true,
            label: '$title. $line. Show downloads.',
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onTap,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 140),
                height: kDesktopActivityRowHeight,
                padding: EdgeInsets.symmetric(horizontal: expanded ? 12 : 0),
                decoration: BoxDecoration(
                  color:
                      hovered ? context.chessColors.hover : Colors.transparent,
                  borderRadius: BorderRadius.circular(8),
                ),
                child:
                    expanded
                        ? Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text(
                              title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: context.chessColors.foreground,
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              line,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color:
                                    failed
                                        ? context.chessColors.error
                                        : context.chessColors.secondary,
                                fontSize: 11,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                            const SizedBox(height: 5),
                            _JobTrack(
                              job: job,
                              fraction: fraction,
                              waiting: waiting,
                              failed: failed,
                              finished: finished,
                            ),
                          ],
                        )
                        : DesktopTooltip(
                          message: '$title · $line',
                          child: Center(
                            child: SizedBox(
                              width: 22,
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Icon(
                                    finished
                                        ? (failed
                                            ? Icons.error_outline_rounded
                                            : Icons.download_done_rounded)
                                        : Icons.downloading_rounded,
                                    size: 18,
                                    color:
                                        failed
                                            ? context.chessColors.error
                                            : context.chessColors.secondary,
                                  ),
                                  const SizedBox(height: 5),
                                  _JobTrack(
                                    job: job,
                                    fraction: fraction,
                                    waiting: waiting,
                                    failed: failed,
                                    finished: finished,
                                    height: 2,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The job's one bar: determinate only for a single running task with a
/// real total, never a percent across phases (contract 3.2).
double? _jobFraction(ImportJob job) {
  if (!job.isOpen) return 1;
  final running = job.tasks.where((t) => t.phase.isRunning).toList();
  if (running.length != 1) return null;
  return importTaskStepFraction(running.single);
}

class _JobTrack extends StatelessWidget {
  const _JobTrack({
    required this.job,
    required this.fraction,
    required this.waiting,
    required this.failed,
    required this.finished,
    this.height = 3,
  });

  final ImportJob job;
  final double? fraction;
  final bool waiting;
  final bool failed;
  final bool finished;
  final double height;

  @override
  Widget build(BuildContext context) {
    return ImportStepTrack(
      steps: 1,
      current: 0,
      complete: finished && !failed,
      fraction: finished ? 1 : fraction,
      height: height,
      tone:
          failed
              ? ImportTrackTone.failed
              : waiting
              ? ImportTrackTone.waiting
              : finished
              ? ImportTrackTone.done
              : ImportTrackTone.running,
    );
  }
}

/// The downloads popover (contract 5.2): open jobs with one row per source,
/// then the Recent list.
class ImportDownloadsPanel extends StatelessWidget {
  const ImportDownloadsPanel({
    super.key,
    required this.state,
    required this.etaFor,
    required this.onAction,
    required this.onOpen,
    this.onNotifyMe,
  });

  final ImportJobsState state;
  final Duration? Function(String profileId, String accountKey) etaFor;
  final void Function(ImportJob job, ImportTask task, ImportTaskAction action)
  onAction;
  final ImportJobOpener onOpen;

  /// Browser only, while a job has run 20 s without permission (6.6).
  final VoidCallback? onNotifyMe;

  @override
  Widget build(BuildContext context) {
    final open = state.open;
    final recent = state.recent.take(6).toList();
    return ImportClock(
      active: open.isNotEmpty,
      builder: (context, nowMs) {
        return Container(
          width: 360,
          constraints: const BoxConstraints(maxHeight: 520),
          decoration: BoxDecoration(
            color: context.chessColors.panel,
            borderRadius: BorderRadius.circular(12),
            // A self-coloured edge one step up from the surface, not a
            // light hairline.
            border: Border.all(color: context.chessColors.hover),
          ),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (open.isEmpty)
                  Padding(
                    padding: EdgeInsets.only(bottom: 4),
                    child: Text(
                      'Nothing is downloading',
                      style: TextStyle(
                        color: context.chessColors.secondary,
                        fontSize: 12.5,
                      ),
                    ),
                  ),
                for (final job in open) ...[
                  _JobBlock(
                    job: job,
                    nowMs: nowMs,
                    etaFor: etaFor,
                    onAction: onAction,
                    onOpen: onOpen,
                  ),
                  const SizedBox(height: 14),
                ],
                if (onNotifyMe != null &&
                    open.any((j) => nowMs - j.createdAtMs >= 20000)) ...[
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          "Want a notification when it's done?",
                          style: TextStyle(
                            color: context.chessColors.secondary,
                            fontSize: 12,
                          ),
                        ),
                      ),
                      ImportQuietButton(
                        label: 'Notify me',
                        onPress: onNotifyMe!,
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                ],
                if (recent.isNotEmpty) ...[
                  Text(
                    'Recent',
                    style: TextStyle(
                      color: context.chessColors.hint,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 6),
                  for (final job in recent)
                    _RecentRow(job: job, nowMs: nowMs, onOpen: onOpen),
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}

class _JobBlock extends StatelessWidget {
  const _JobBlock({
    required this.job,
    required this.nowMs,
    required this.etaFor,
    required this.onAction,
    required this.onOpen,
  });

  final ImportJob job;
  final int nowMs;
  final Duration? Function(String profileId, String accountKey) etaFor;
  final void Function(ImportJob job, ImportTask task, ImportTaskAction action)
  onAction;
  final ImportJobOpener onOpen;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            Expanded(
              child: Text(
                importJobTitle(job),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: context.chessColors.foreground,
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            ImportQuietButton(label: 'Open', onPress: () => onOpen(job)),
          ],
        ),
        Text(
          importStartedAgo(job, nowMs),
          style: TextStyle(color: context.chessColors.hint, fontSize: 11),
        ),
        const SizedBox(height: 10),
        for (final task in job.tasks) ...[
          ImportTaskRow(
            task: task,
            nowMs: nowMs,
            eta: etaFor(job.profileId, task.accountKey),
            building: job.building && task.phase == ImportPhase.done,
            buildFraction: job.buildFraction,
            onAction: (action) => onAction(job, task, action),
          ),
          const SizedBox(height: 12),
        ],
      ],
    );
  }
}

class _RecentRow extends StatelessWidget {
  const _RecentRow({
    required this.job,
    required this.nowMs,
    required this.onOpen,
  });

  final ImportJob job;
  final int nowMs;
  final ImportJobOpener onOpen;

  @override
  Widget build(BuildContext context) {
    final failed =
        job.state == ImportJobState.failed ||
        job.state == ImportJobState.partial;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  importJobTitle(job),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: context.chessColors.secondary,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(
                  importJobLine(job, nowMs: nowMs),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color:
                        failed
                            ? context.chessColors.error
                            : context.chessColors.hint,
                    fontSize: 11,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
          ),
          ImportQuietButton(label: 'Open', onPress: () => onOpen(job)),
        ],
      ),
    );
  }
}

/// Asked before the window closes or the app quits while a download is
/// receiving or saving games (hub import-progress contract 6.5). True quits.
Future<bool> showImportQuitConfirm(BuildContext context) async {
  if (!context.mounted) return true;
  final quit = await showDesktopDialog<bool>(
    context,
    builder:
        (ctx) => FTheme(
          data: context.chessColors.forui,
          child: Center(
            child: Container(
              width: 400,
              padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
              decoration: BoxDecoration(
                color: context.chessColors.panel,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: context.chessColors.hover),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'A download is running. Quit anyway?',
                    style: TextStyle(
                      color: context.chessColors.foreground,
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'It continues where it stopped next time you open '
                    'ChessEver.',
                    style: TextStyle(
                      color: context.chessColors.secondary,
                      fontSize: 13,
                      height: 1.4,
                    ),
                  ),
                  const SizedBox(height: 18),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      DesktopDialogButton(
                        label: 'Keep downloading',
                        onPress: () => Navigator.of(ctx).pop(false),
                      ),
                      const SizedBox(width: 8),
                      DesktopDialogButton(
                        label: 'Quit',
                        tone: DesktopDialogButtonTone.primary,
                        onPress: () => Navigator.of(ctx).pop(true),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
  );
  return quit ?? false;
}

/// The reader's own download (My Games) as one line, for the Home "My
/// Games" tile (contract 5.1). [fallback] shows while nothing downloads;
/// nothing at all when it is null.
class MyGamesJobLine extends ConsumerWidget {
  const MyGamesJobLine({super.key, this.fallback, required this.style});

  final String? fallback;
  final TextStyle style;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final container = ProviderScope.containerOf(context, listen: false);
    final ownId =
        container.exists(importJobsProvider)
            ? ref.watch(myPrepPlayerIdProvider).valueOrNull
            : null;
    final job =
        ownId == null
            ? null
            : ref.watch(
              importJobsProvider.select((state) {
                final job = state.forProfile(ownId);
                return job != null && job.isOpen ? job : null;
              }),
            );
    if (job == null) {
      final text = fallback;
      if (text == null) return const SizedBox.shrink();
      return Text(
        text,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: style,
      );
    }
    return ImportClock(
      active: true,
      builder:
          (context, nowMs) => Text(
            importJobLine(job, nowMs: nowMs),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: style.copyWith(
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
    );
  }
}
