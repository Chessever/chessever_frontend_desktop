import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

import 'package:chessever/desktop/models/import_job.dart';
import 'package:chessever/desktop/models/import_progress_copy.dart';
import 'package:chessever/desktop/widgets/cursor_mode.dart';
import 'package:chessever/theme/app_theme.dart';

/// Import-progress surfaces (hub contract section 5): the step track, a task
/// row and a job block. Text never shimmers; motion lives only in the track.
/// Counts use tabular figures. Content is visible from the first frame.

const _kTabular = [FontFeature.tabularFigures()];

/// Rebuilds once a second while [active], for countdowns and elapsed time
/// (contract 3.4, 3.5). Under reduced motion the text still ticks: it is
/// text, not motion.
class ImportClock extends StatefulWidget {
  const ImportClock({super.key, required this.active, required this.builder});

  final bool active;
  final Widget Function(BuildContext context, int nowMs) builder;

  @override
  State<ImportClock> createState() => _ImportClockState();
}

class _ImportClockState extends State<ImportClock> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _sync();
  }

  @override
  void didUpdateWidget(covariant ImportClock oldWidget) {
    super.didUpdateWidget(oldWidget);
    _sync();
  }

  void _sync() {
    if (widget.active && _timer == null) {
      _timer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted) setState(() {});
      });
    } else if (!widget.active) {
      _timer?.cancel();
      _timer = null;
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      widget.builder(context, DateTime.now().millisecondsSinceEpoch);
}

/// One short segment per step (contract 3.2). Past steps are full, future
/// steps empty. The current step fills against a real total, or shows a
/// travelling segment when the total is unknown. It never moves backward.
class ImportStepTrack extends StatelessWidget {
  const ImportStepTrack({
    super.key,
    required this.steps,
    required this.current,
    this.complete = false,
    this.fraction,
    this.tone = ImportTrackTone.running,
    this.height = 3,
  });

  final int steps;
  final int current;
  final bool complete;

  /// The current step's real fraction; null is indeterminate.
  final double? fraction;
  final ImportTrackTone tone;
  final double height;

  @override
  Widget build(BuildContext context) {
    final fill = switch (tone) {
      ImportTrackTone.running => kPrimaryColor,
      ImportTrackTone.waiting => kWhiteColor70,
      ImportTrackTone.failed => kRedColor.withValues(alpha: 0.8),
      ImportTrackTone.done => kWhiteColor70,
    };
    final past = tone == ImportTrackTone.running
        ? kPrimaryColor.withValues(alpha: 0.55)
        : kWhiteColor.withValues(alpha: 0.38);
    return Semantics(
      label: complete ? 'Complete' : 'Step ${current + 1} of $steps',
      child: Row(
        children: [
          for (var i = 0; i < steps; i++) ...[
            if (i > 0) const SizedBox(width: 3),
            Expanded(
              child: _Segment(
                height: height,
                state:
                    complete || i < current
                        ? _SegmentState.full
                        : i > current
                        ? _SegmentState.empty
                        : _SegmentState.current,
                fraction: fraction,
                fill: i < current || complete ? past : fill,
                moving: tone == ImportTrackTone.running,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

enum ImportTrackTone { running, waiting, failed, done }

enum _SegmentState { empty, current, full }

class _Segment extends StatelessWidget {
  const _Segment({
    required this.height,
    required this.state,
    required this.fraction,
    required this.fill,
    required this.moving,
  });

  final double height;
  final _SegmentState state;
  final double? fraction;
  final Color fill;
  final bool moving;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(height);
    final base = DecoratedBox(
      decoration: BoxDecoration(color: kDividerColor, borderRadius: radius),
      child: SizedBox(height: height),
    );
    Widget? overlay;
    switch (state) {
      case _SegmentState.empty:
        overlay = null;
      case _SegmentState.full:
        overlay = DecoratedBox(
          decoration: BoxDecoration(color: fill, borderRadius: radius),
        );
      case _SegmentState.current:
        overlay =
            fraction != null
                ? _DeterminateFill(
                  fraction: fraction!,
                  color: fill,
                  radius: radius,
                  height: height,
                )
                : _TravellingFill(
                  color: fill,
                  radius: radius,
                  moving: moving,
                );
    }
    return SizedBox(
      height: height,
      child: Stack(
        fit: StackFit.expand,
        children: [base, if (overlay != null) overlay],
      ),
    );
  }
}

/// Width through a clip with stable rounded caps, 250 ms ease-out
/// (contract 5.5). Never scaleX on a rounded bar.
class _DeterminateFill extends StatelessWidget {
  const _DeterminateFill({
    required this.fraction,
    required this.color,
    required this.radius,
    required this.height,
  });

  final double fraction;
  final Color color;
  final BorderRadius radius;
  final double height;

  @override
  Widget build(BuildContext context) {
    final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        return TweenAnimationBuilder<double>(
          tween: Tween(end: fraction.clamp(0.0, 1.0)),
          duration: reduce ? Duration.zero : const Duration(milliseconds: 250),
          curve: Curves.easeOut,
          builder: (context, value, _) {
            if (value <= 0) return const SizedBox.shrink();
            // Never narrower than the cap, so the round ends stay round.
            final w = (width * value).clamp(height, width);
            return Align(
              alignment: Alignment.centerLeft,
              child: SizedBox(
                width: w,
                child: DecoratedBox(
                  decoration: BoxDecoration(color: color, borderRadius: radius),
                ),
              ),
            );
          },
        );
      },
    );
  }
}

/// A 30% segment travelling at constant speed in a 1.6 s loop; a static,
/// muted segment under reduced motion or while waiting (contract 5.5).
class _TravellingFill extends StatefulWidget {
  const _TravellingFill({
    required this.color,
    required this.radius,
    required this.moving,
  });

  final Color color;
  final BorderRadius radius;
  final bool moving;

  @override
  State<_TravellingFill> createState() => _TravellingFillState();
}

class _TravellingFillState extends State<_TravellingFill>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1600),
  );

  bool _shouldMove(BuildContext context) =>
      widget.moving &&
      !(MediaQuery.maybeDisableAnimationsOf(context) ?? false) &&
      TickerMode.valuesOf(context).enabled;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncMotion();
  }

  @override
  void didUpdateWidget(covariant _TravellingFill oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncMotion();
  }

  void _syncMotion() {
    if (_shouldMove(context)) {
      if (!_controller.isAnimating) _controller.repeat();
    } else {
      _controller.stop();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final moving = _shouldMove(context);
    final color = moving ? widget.color : widget.color.withValues(alpha: 0.45);
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final segment = width * 0.3;
        final bar = SizedBox(
          width: segment,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: color,
              borderRadius: widget.radius,
            ),
          ),
        );
        if (!moving) {
          return Align(alignment: Alignment.centerLeft, child: bar);
        }
        return ClipRRect(
          borderRadius: widget.radius,
          child: AnimatedBuilder(
            animation: _controller,
            builder: (context, child) {
              // Linear: constant speed, entering on the left and leaving on
              // the right.
              final x = -segment + (width + segment) * _controller.value;
              return Stack(
                clipBehavior: Clip.none,
                children: [Positioned(left: x, top: 0, bottom: 0, child: child!)],
              );
            },
            child: bar,
          ),
        );
      },
    );
  }
}

/// The bare platform mark for a source (contract 5.5: never in a tile).
class ImportSourceMark extends StatelessWidget {
  const ImportSourceMark({super.key, required this.source, this.size = 16});

  final ImportSource source;
  final double size;

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: switch (source) {
        ImportSource.lichess => SvgPicture.asset(
          'assets/svgs/lichess_logo.svg',
          width: size,
          height: size,
          colorFilter: const ColorFilter.mode(kWhiteColor, BlendMode.srcIn),
        ),
        ImportSource.chesscom => Image.asset(
          'assets/pngs/chesscom_pawn.png',
          width: size,
          height: size,
          fit: BoxFit.contain,
          filterQuality: FilterQuality.high,
        ),
        ImportSource.chessever => ClipRRect(
          borderRadius: BorderRadius.circular(size * 0.28),
          child: Image.asset(
            'assets/pngs/new_app_logo.png',
            width: size,
            height: size,
            fit: BoxFit.cover,
            filterQuality: FilterQuality.high,
          ),
        ),
        ImportSource.pgnFile => Icon(
          Icons.description_outlined,
          size: size,
          color: kWhiteColor70,
        ),
      },
    );
  }
}

ImportTrackTone importTrackTone(ImportTask task) => switch (task.phase) {
  ImportPhase.failed => ImportTrackTone.failed,
  ImportPhase.paused || ImportPhase.cancelled => ImportTrackTone.waiting,
  ImportPhase.done => ImportTrackTone.done,
  _ => ImportTrackTone.running,
};

/// The current step's real fraction, or null (contract 3.2).
double? importTaskStepFraction(
  ImportTask task, {
  bool building = false,
  double? buildFraction,
}) {
  final counts = task.counts;
  final exact = counts.expectedKind == ImportExpectedKind.exact;
  switch (task.phase) {
    case ImportPhase.fetching:
      if (task.fetchStep == ImportFetchStep.serverPreparing &&
          exact &&
          counts.prepared != null &&
          (counts.expected ?? 0) > 0) {
        return counts.prepared! / counts.expected!;
      }
      if (counts.monthsDone != null && (counts.monthsTotal ?? 0) > 0) {
        return counts.monthsDone! / counts.monthsTotal!;
      }
      if (task.fetchStep == ImportFetchStep.receiving &&
          exact &&
          counts.received > 0 &&
          (counts.expected ?? 0) > 0) {
        return counts.received / counts.expected!;
      }
      return null;
    case ImportPhase.parsing:
      if (task.source == ImportSource.pgnFile && counts.committed == 0) {
        return counts.readFraction;
      }
      if (exact && counts.committed > 0 && (counts.expected ?? 0) > 0) {
        return counts.committed / counts.expected!;
      }
      return null;
    case ImportPhase.indexing:
      return buildFraction;
    case ImportPhase.done:
      return building ? buildFraction : 1;
    default:
      return null;
  }
}

/// One task: mark, title, line, track and the one action that fits
/// (contract 5.2).
class ImportTaskRow extends StatelessWidget {
  const ImportTaskRow({
    super.key,
    required this.task,
    required this.nowMs,
    this.eta,
    this.building = false,
    this.buildFraction,
    this.onAction,
    this.showTitle = true,
  });

  final ImportTask task;
  final int nowMs;
  final Duration? eta;

  /// The job's combined rebuild is running (the Build step of a done task).
  final bool building;
  final double? buildFraction;
  final void Function(ImportTaskAction action)? onAction;

  /// The source card already names the source.
  final bool showTitle;

  @override
  Widget build(BuildContext context) {
    final steps = importStepNames(task.source);
    final step = importTaskStep(task, building: building);
    final failed = task.phase == ImportPhase.failed;
    final line = importTaskLine(
      task,
      nowMs: nowMs,
      eta: eta,
      building: building,
      buildFraction: buildFraction,
    );
    final action = importTaskAction(task);
    final stepLabel =
        step.complete
            ? null
            : 'Step ${step.step + 1} of ${steps.length} · ${steps[step.step]}';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (showTitle)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Row(
              children: [
                ImportSourceMark(source: task.source),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    importTaskTitle(task),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: kWhiteColor,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
        Text(
          line,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: failed ? kRedColor : kWhiteColor70,
            fontSize: 12,
            height: 1.3,
            fontWeight: task.phase.isRunning ? FontWeight.w600 : FontWeight.w500,
            fontFeatures: _kTabular,
          ),
        ),
        if (importTaskSecondLine(task, nowMs: nowMs) case final second?)
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Text(
              second,
              style: const TextStyle(
                color: kSubtleIconColor,
                fontSize: 11,
                height: 1.3,
              ),
            ),
          ),
        const SizedBox(height: 7),
        ImportStepTrack(
          steps: steps.length,
          current: step.step,
          complete: step.complete,
          fraction: importTaskStepFraction(
            task,
            building: building,
            buildFraction: buildFraction,
          ),
          tone: building ? ImportTrackTone.running : importTrackTone(task),
        ),
        if (stepLabel != null || (action != ImportTaskAction.none && onAction != null))
          Padding(
            padding: const EdgeInsets.only(top: 5),
            child: Row(
              children: [
                if (stepLabel != null)
                  Expanded(
                    child: Text(
                      stepLabel,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: kSubtleIconColor,
                        fontSize: 11,
                        fontFeatures: _kTabular,
                      ),
                    ),
                  )
                else
                  const Spacer(),
                if (action != ImportTaskAction.none && onAction != null)
                  ImportQuietButton(
                    label: importTaskActionLabel(action),
                    danger: action == ImportTaskAction.stop,
                    onPress: () => onAction!(action),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

/// A text action: tonal hover fill, no lift (contract 5.5).
class ImportQuietButton extends StatefulWidget {
  const ImportQuietButton({
    super.key,
    required this.label,
    required this.onPress,
    this.danger = false,
  });

  final String label;
  final VoidCallback onPress;
  final bool danger;

  @override
  State<ImportQuietButton> createState() => _ImportQuietButtonState();
}

class _ImportQuietButtonState extends State<ImportQuietButton> {
  bool _hovered = false;
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final fg =
        widget.danger
            ? (_hovered ? kRedColor : kRedColor.withValues(alpha: 0.85))
            : (_hovered ? kWhiteColor : kPrimaryColor);
    return CursorAware(
      mode: CursorMode.hover,
      child: FocusableActionDetector(
        onShowHoverHighlight: (v) => setState(() => _hovered = v),
        onShowFocusHighlight: (v) => setState(() => _focused = v),
        actions: {
          ActivateIntent: CallbackAction<ActivateIntent>(
            onInvoke: (_) {
              widget.onPress();
              return null;
            },
          ),
        },
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onPress,
          child: Semantics(
            button: true,
            label: widget.label,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 120),
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color: _hovered ? kBlack3Color : Colors.transparent,
                borderRadius: BorderRadius.circular(6),
                border: Border.all(
                  color:
                      _focused
                          ? kPrimaryColor.withValues(alpha: 0.6)
                          : Colors.transparent,
                ),
              ),
              child: Text(
                widget.label,
                style: TextStyle(
                  color: fg,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// "Started 6 min ago" (contract 5.2).
String importStartedAgo(ImportJob job, int nowMs) {
  final seconds = ((nowMs - job.createdAtMs) / 1000).round();
  if (seconds < 60) return 'Started just now';
  final minutes = seconds ~/ 60;
  if (minutes < 60) return 'Started $minutes min ago';
  final hours = minutes ~/ 60;
  if (hours < 24) return 'Started $hours h ago';
  final days = hours ~/ 24;
  return days == 1 ? 'Started yesterday' : 'Started $days days ago';
}
