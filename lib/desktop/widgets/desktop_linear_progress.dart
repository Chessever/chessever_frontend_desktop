import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';

/// Drop-in replacement for [LinearProgressIndicator] that stops animating
/// while it is not painted.
///
/// An indeterminate [LinearProgressIndicator] runs an [AnimationController]
/// for as long as it is mounted, scrolled away or in a hidden tab included,
/// and asks for a frame at the display's refresh rate. On renderers without a
/// raster cache (the browser build and Impeller) each of those frames
/// rasterizes the whole window again. This bar paints Material's indeterminate
/// motion from the frame clock and asks for the next frame only after it was
/// painted, like `DesktopSpinner`: a bar outside the viewport, offstage, in a
/// hidden tab or under a fully transparent [Opacity] schedules nothing and
/// continues when its parent paints it again.
///
/// A determinate bar ([value] non-null) does not animate and is drawn by
/// [LinearProgressIndicator] itself.
class DesktopLinearProgress extends StatelessWidget {
  const DesktopLinearProgress({
    super.key,
    this.value,
    this.backgroundColor,
    this.color,
    this.valueColor,
    this.minHeight,
    this.semanticsLabel,
  });

  final double? value;
  final Color? backgroundColor;
  final Color? color;
  final Animation<Color?>? valueColor;
  final double? minHeight;
  final String? semanticsLabel;

  @override
  Widget build(BuildContext context) {
    if (value != null) {
      return LinearProgressIndicator(
        value: value,
        backgroundColor: backgroundColor,
        color: color,
        valueColor: valueColor,
        minHeight: minHeight,
        semanticsLabel: semanticsLabel,
      );
    }
    // Material's year-2023 defaults, which LinearProgressIndicator uses.
    final theme = Theme.of(context);
    final indicatorTheme = ProgressIndicatorTheme.of(context);
    final trackColor =
        backgroundColor ??
        indicatorTheme.linearTrackColor ??
        (theme.useMaterial3
            ? theme.colorScheme.secondaryContainer
            : theme.colorScheme.surface);
    final barColor =
        valueColor?.value ??
        color ??
        indicatorTheme.color ??
        theme.colorScheme.primary;
    return Semantics(
      label: semanticsLabel,
      role: SemanticsRole.loadingSpinner,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          minWidth: double.infinity,
          minHeight: minHeight ?? indicatorTheme.linearMinHeight ?? 4.0,
        ),
        child: _PaintDrivenLinearProgress(
          trackColor: trackColor,
          valueColor: barColor,
          textDirection: Directionality.of(context),
        ),
      ),
    );
  }
}

class _PaintDrivenLinearProgress extends LeafRenderObjectWidget {
  const _PaintDrivenLinearProgress({
    required this.trackColor,
    required this.valueColor,
    required this.textDirection,
  });

  final Color trackColor;
  final Color valueColor;
  final TextDirection textDirection;

  @override
  RenderPaintDrivenLinearProgress createRenderObject(BuildContext context) =>
      RenderPaintDrivenLinearProgress(
        trackColor: trackColor,
        valueColor: valueColor,
        textDirection: textDirection,
      );

  @override
  void updateRenderObject(
    BuildContext context,
    RenderPaintDrivenLinearProgress renderObject,
  ) {
    renderObject
      ..trackColor = trackColor
      ..valueColor = valueColor
      ..textDirection = textDirection;
  }
}

/// Paints Material's indeterminate linear progress (two lines, 1800 ms) from
/// the frame clock. Visible for tests.
@visibleForTesting
class RenderPaintDrivenLinearProgress extends RenderBox {
  RenderPaintDrivenLinearProgress({
    required Color trackColor,
    required Color valueColor,
    required TextDirection textDirection,
  }) : _trackColor = trackColor,
       _valueColor = valueColor,
       _textDirection = textDirection;

  // LinearProgressIndicator.defaultAnimationDuration and its painter's curves.
  static const int _periodMs = 1800;
  static const Curve _line1Head = Interval(
    0.0,
    750.0 / _periodMs,
    curve: Cubic(0.2, 0.0, 0.8, 1.0),
  );
  static const Curve _line1Tail = Interval(
    333.0 / _periodMs,
    (333.0 + 750.0) / _periodMs,
    curve: Cubic(0.4, 0.0, 1.0, 1.0),
  );
  static const Curve _line2Head = Interval(
    1000.0 / _periodMs,
    (1000.0 + 567.0) / _periodMs,
    curve: Cubic(0.0, 0.0, 0.65, 1.0),
  );
  static const Curve _line2Tail = Interval(
    1267.0 / _periodMs,
    (1267.0 + 533.0) / _periodMs,
    curve: Cubic(0.10, 0.0, 0.45, 1.0),
  );

  Color get trackColor => _trackColor;
  Color _trackColor;
  set trackColor(Color value) {
    if (value == _trackColor) return;
    _trackColor = value;
    markNeedsPaint();
  }

  Color get valueColor => _valueColor;
  Color _valueColor;
  set valueColor(Color value) {
    if (value == _valueColor) return;
    _valueColor = value;
    markNeedsPaint();
  }

  TextDirection get textDirection => _textDirection;
  TextDirection _textDirection;
  set textDirection(TextDirection value) {
    if (value == _textDirection) return;
    _textDirection = value;
    markNeedsPaint();
  }

  Duration? _start;
  Duration _lastFrameTime = Duration.zero;
  int? _frameCallbackId;

  /// Whether a frame is booked because this bar was painted. False once it
  /// stops being painted. Visible for tests.
  @visibleForTesting
  bool get isAnimating => _frameCallbackId != null;

  // Only the bar's own layer re-records each frame.
  @override
  bool get isRepaintBoundary => true;

  @override
  bool get sizedByParent => true;

  @override
  Size computeDryLayout(BoxConstraints constraints) => constraints.smallest;

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    // Moved to a new parent that reuses its layer: keep animating there.
    markNeedsPaint();
  }

  @override
  void detach() {
    _cancelFrame();
    super.detach();
  }

  void _cancelFrame() {
    final id = _frameCallbackId;
    if (id == null) return;
    SchedulerBinding.instance.cancelFrameCallbackWithId(id);
    _frameCallbackId = null;
  }

  void _onFrame(Duration _) {
    _frameCallbackId = null;
    // Stays dirty if this frame does not paint it (its layer is no longer
    // composited), so the next paint by its parent resumes the animation.
    if (attached) markNeedsPaint();
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final scheduler = SchedulerBinding.instance;
    // A paint outside a frame (an image capture) reuses the last pose.
    final inFrame = scheduler.schedulerPhase != SchedulerPhase.idle;
    final now = inFrame ? scheduler.currentFrameTimeStamp : _lastFrameTime;
    _lastFrameTime = now;
    final start = _start ??= now;
    final t = ((now - start).inMicroseconds / 1000 % _periodMs) / _periodMs;

    final canvas = context.canvas;
    final ltr = _textDirection == TextDirection.ltr;
    void segment(double startFraction, double endFraction, Color color) {
      if (endFraction - startFraction <= 0) return;
      final left = (ltr ? startFraction : 1 - endFraction) * size.width;
      final right = (ltr ? endFraction : 1 - startFraction) * size.width;
      canvas.drawRect(
        Rect.fromLTRB(
          offset.dx + left,
          offset.dy,
          offset.dx + right,
          offset.dy + size.height,
        ),
        Paint()..color = color,
      );
    }

    // The same segments, in the same order, as Material's painter without a
    // track gap: the head is the right end for left-to-right text.
    final head1 = _line1Head.transform(t);
    final tail1 = _line1Tail.transform(t);
    final head2 = _line2Head.transform(t);
    final tail2 = _line2Tail.transform(t);
    if (head1 < 1) segment(head1 > 0 ? head1 : 0, 1, _trackColor);
    if (head1 - tail1 > 0) segment(tail1, head1, _valueColor);
    if (tail1 > 0) segment(head2 > 0 ? head2 : 0, tail1, _trackColor);
    if (head2 - tail2 > 0) segment(tail2, head2, _valueColor);
    if (tail2 > 0) segment(0, tail2, _trackColor);

    if (inFrame) _frameCallbackId ??= scheduler.scheduleFrameCallback(_onFrame);
  }
}
