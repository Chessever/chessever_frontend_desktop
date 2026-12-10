import 'dart:ui' show ClipOp;

import 'package:flutter/widgets.dart';

/// Fixed neutral reference over a rail, with optional label clearance.
/// Horizontal rails rotate the reference with the evaluation axis.
class DesktopEvalMidpoint extends StatelessWidget {
  const DesktopEvalMidpoint({
    super.key,
    required this.child,
    this.axis = Axis.vertical,
    this.labelBounds,
  });

  final Widget child;
  final Axis axis;

  /// Actual label geometry in rail coordinates, including animated placement.
  final Rect? labelBounds;

  static Widget behindLabel(BuildContext context, Rect? labelBounds) =>
      DesktopEvalMidpoint(
        labelBounds: labelBounds,
        child: const SizedBox.expand(),
      );

  @override
  Widget build(BuildContext context) {
    // One foreground painter instead of a stack of clip, center and box
    // widgets: every game card carries a rail, and the label clearance moves
    // on every frame of the eval spring. The Align keeps the child's loose
    // layout the reference has always had (a Stack's top-start child).
    return CustomPaint(
      foregroundPainter: DesktopEvalMidpointPainter(
        axis: axis,
        labelBounds: labelBounds,
      ),
      child: Align(
        alignment: AlignmentDirectional.topStart,
        widthFactor: 1,
        heightFactor: 1,
        child: child,
      ),
    );
  }
}

/// Paints the 3 px neutral reference across the middle of the rail, leaving
/// out the label clearance. Never hit-tested, so taps reach the rail below.
class DesktopEvalMidpointPainter extends CustomPainter {
  const DesktopEvalMidpointPainter({required this.axis, this.labelBounds});

  final Axis axis;
  final Rect? labelBounds;

  static const Color color = Color(0xFF808080);
  static const double thickness = 3;

  static final Paint _paint = Paint()..color = color;

  /// The reference line inside a rail of [size]: [thickness] across the
  /// evaluation axis, centred, spanning the rail along it.
  static Rect referenceRect(Size size, Axis axis) {
    if (axis == Axis.vertical) {
      final height = thickness < size.height ? thickness : size.height;
      return Rect.fromLTWH(0, (size.height - height) / 2, size.width, height);
    }
    final width = thickness < size.width ? thickness : size.width;
    return Rect.fromLTWH((size.width - width) / 2, 0, width, size.height);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final line = referenceRect(size, axis);
    if (line.isEmpty) return;
    // Hard-edged canvas clips (no layer, no path): the rail bounds, and the
    // label clearance only while it reaches a pixel the line touches.
    canvas.clipRect(Offset.zero & size, doAntiAlias: false);
    final hole = DesktopEvalLabelClearance(labelBounds).holeIn(size);
    if (hole != null && hole.overlaps(line.inflate(1))) {
      canvas.clipRect(hole, clipOp: ClipOp.difference, doAntiAlias: false);
    }
    canvas.drawRect(line, _paint);
  }

  @override
  bool? hitTest(Offset position) => false;

  @override
  bool shouldRepaint(DesktopEvalMidpointPainter oldDelegate) =>
      axis != oldDelegate.axis || labelBounds != oldDelegate.labelBounds;
}

/// Remove only reference paint, never move the midpoint, badge or fill.
/// Two logical pixels of underlying rail separate nearby cyan/grey edges.
@immutable
class DesktopEvalLabelClearance {
  const DesktopEvalLabelClearance(this.labelBounds);

  final Rect? labelBounds;
  static const gap = 2.0;

  /// The part of a rail of [size] the reference leaves unpainted, or null
  /// when the label is absent or entirely outside the rail.
  Rect? holeIn(Size size) {
    final label = labelBounds;
    if (label == null) return null;
    final hole = label.inflate(gap).intersect(Offset.zero & size);
    if (hole.width <= 0 || hole.height <= 0) return null;
    return hole;
  }
}
