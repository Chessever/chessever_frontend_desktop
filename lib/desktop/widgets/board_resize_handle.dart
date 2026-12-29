import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:chessever/desktop/widgets/desktop_tooltip.dart';
import 'package:chessever/theme/app_theme.dart';

/// Edge length of the square grip painted at the board's bottom-right corner.
/// Panes reserve this much trailing space inside their player rows so the grip
/// never lands on top of a clock or a name.
const double kDesktopBoardResizeHandleSize = 22.0;

/// Shared board-size bounds. Watching (Board pane) and playing (Play pane)
/// use the same range so a board feels the same size in both places.
const double kDesktopBoardMinSize = 300.0;
const double kDesktopBoardMaxSize = 1200.0;
const double kDesktopBoardDefaultSize = 760.0;

/// Converts a corner-grip drag offset into a single board-size delta.
double desktopBoardResizeDragDelta(Offset offset) {
  // Use the dominant magnitude for the bottom-right grip. When axes disagree
  // (right+up or left+down), horizontal intent wins so rightward grow-drags
  // cannot be cancelled by upward pointer drift.
  if (offset.dx == 0) return offset.dy;
  if (offset.dy == 0) return offset.dx;
  final magnitude = math.max(offset.dx.abs(), offset.dy.abs());
  final horizontalSign = offset.dx.isNegative ? -1.0 : 1.0;
  if (offset.dx.isNegative != offset.dy.isNegative) {
    return magnitude * horizontalSign;
  }
  return magnitude * (offset.dy.isNegative ? -1.0 : 1.0);
}

/// Corner grip that resizes a chessboard by dragging, and restores the
/// default size on double-click.
class BoardResizeHandle extends StatefulWidget {
  const BoardResizeHandle({
    super.key,
    required this.boardSize,
    required this.minSize,
    required this.maxSize,
    required this.onResize,
    required this.onResizeEnd,
    required this.onReset,
  });

  final double boardSize;
  final double minSize;
  final double maxSize;
  final ValueChanged<double> onResize;
  final VoidCallback onResizeEnd;
  final VoidCallback onReset;

  @override
  State<BoardResizeHandle> createState() => _BoardResizeHandleState();
}

class _BoardResizeHandleState extends State<BoardResizeHandle> {
  Offset? _dragStart;
  double? _sizeStart;
  bool _active = false;
  bool _hovered = false;

  void _begin(DragStartDetails details) {
    _dragStart = details.globalPosition;
    _sizeStart = widget.boardSize;
    setState(() => _active = true);
  }

  void _update(DragUpdateDetails details) {
    final start = _dragStart;
    final sizeStart = _sizeStart;
    if (start == null || sizeStart == null) return;
    final offset = details.globalPosition - start;
    final delta = desktopBoardResizeDragDelta(offset);
    final rawSize = sizeStart + delta;
    widget.onResize(rawSize.clamp(widget.minSize, widget.maxSize).toDouble());
  }

  void _end() {
    if (!_active) return;
    _dragStart = null;
    _sizeStart = null;
    setState(() => _active = false);
    widget.onResizeEnd();
  }

  @override
  Widget build(BuildContext context) {
    final lit = _active || _hovered;
    final accent = context.chessColors.accent;
    final handle = MouseRegion(
      cursor: SystemMouseCursors.resizeUpLeftDownRight,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onPanStart: _begin,
        onPanUpdate: _update,
        onPanEnd: (_) => _end(),
        onPanCancel: _end,
        onDoubleTap: widget.onReset,
        child: AnimatedContainer(
          key: const ValueKey<String>('desktop-board-resize-handle'),
          duration: _kGrabFade,
          curve: Curves.easeOutCubic,
          width: kDesktopBoardResizeHandleSize,
          height: kDesktopBoardResizeHandleSize,
          decoration: BoxDecoration(
            color: lit ? accent.withValues(alpha: 0.94) : Colors.transparent,
            borderRadius: BorderRadius.circular(4),
            boxShadow:
                _active
                    ? [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.35),
                        blurRadius: 14,
                        offset: const Offset(0, 4),
                      ),
                    ]
                    : null,
          ),
          // The grip ink fades with the fill (same duration and curve)
          // instead of snapping dark on the first frame of a 120 ms fade.
          child: TweenAnimationBuilder<Color?>(
            tween: ColorTween(
              // The bottom-right square of a board is always a light one,
              // whichever side it is seen from, so the ink is dark.
              end: lit ? context.chessColors.background : _gripInk,
            ),
            duration: _kGrabFade,
            curve: Curves.easeOutCubic,
            builder:
                (context, color, _) => CustomPaint(
                  painter: _ResizeGripPainter(color: color ?? _gripInk),
                ),
          ),
        ),
      ),
    );
    return DesktopTooltip(
      message: 'Drag to resize board. Double-click to reset.',
      child: handle,
    );
  }
}

const Duration _kGrabFade = Duration(milliseconds: 120);
const Color _gripInk = Color(0xCC1B1F24);

class _ResizeGripPainter extends CustomPainter {
  const _ResizeGripPainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint =
        Paint()
          ..color = color
          ..strokeWidth = 1.6
          ..strokeCap = StrokeCap.round;
    for (final inset in <double>[6, 9.5, 13]) {
      canvas.drawLine(
        Offset(size.width - inset, size.height - 2.5),
        Offset(size.width - 2.5, size.height - inset),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _ResizeGripPainter oldDelegate) {
    return oldDelegate.color != color;
  }
}
