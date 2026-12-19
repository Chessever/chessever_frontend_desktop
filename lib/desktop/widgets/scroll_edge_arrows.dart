import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:forui/forui.dart';

import 'package:chessever/desktop/shell/compact_web_layout.dart';
import 'package:chessever/desktop/widgets/cursor_mode.dart';
import 'package:chessever/desktop/widgets/desktop_scroll_controller.dart';
import 'package:chessever/desktop/widgets/desktop_tooltip.dart';
import 'package:chessever/theme/app_theme.dart';

/// A scroll view with no scrollbar. Where there is more to see, the content
/// fades out at that edge and an arrow button sits over it; pressing the
/// arrow (or Enter on it) moves most of a view that way. The wheel and the
/// trackpad scroll as usual.
///
/// [child] is a [ScrollView] or [SingleChildScrollView] without its own
/// controller (it gets a wheel-aware one, like `DesktopScrollHost`), or use
/// [ScrollEdgeArrows.builder] to wire a controller yourself.
///
/// By default it fills its box. With [shrinkWrap] it is as long as its
/// scroll view along the scroll axis (a [SingleChildScrollView] under loose
/// constraints is as long as its content, up to the limit), sized in the
/// same layout pass, while still filling the cross axis.
class ScrollEdgeArrows extends StatefulWidget {
  const ScrollEdgeArrows({
    required Widget this.child,
    this.axis,
    this.fade = 28,
    this.inset = 6,
    this.shrinkWrap = false,
    this.background,
    this.borderRadius,
    super.key,
  }) : builder = null;

  const ScrollEdgeArrows.builder({
    required Widget Function(BuildContext context, ScrollController controller)
    this.builder,
    required Axis this.axis,
    this.fade = 28,
    this.inset = 6,
    this.shrinkWrap = false,
    this.background,
    this.borderRadius,
    super.key,
  }) : child = null;

  final Widget? child;
  final Widget Function(BuildContext context, ScrollController controller)?
  builder;

  /// The scroll direction; read from [child] when null.
  final Axis? axis;

  /// How far the content fades out under an arrow, in pixels.
  final double fade;

  /// Gap between an arrow and the edge.
  final double inset;

  /// Size to the scroll view along the scroll axis instead of filling.
  final bool shrinkWrap;

  /// The opaque colour this scroller sits on. The fade is painted over the
  /// content in this colour, so it must match what is behind the scroller.
  final Color? background;

  /// Clips the fade to a rounded box, for a scroller that fills one edge to
  /// edge (the inner radius of that box).
  final BorderRadius? borderRadius;

  @override
  State<ScrollEdgeArrows> createState() => _ScrollEdgeArrowsState();
}

class _ScrollEdgeArrowsState extends State<ScrollEdgeArrows> {
  final DesktopScrollController _controller = DesktopScrollController();
  bool _before = false;
  bool _after = false;
  bool _layoutCheckScheduled = false;

  /// The last press in this scroller was a finger. Touch readers swipe, so
  /// the arrows would only cover text; the fade still says there is more.
  bool _touch = false;

  @override
  void initState() {
    super.initState();
    _checkAfterLayout();
  }

  @override
  void didUpdateWidget(covariant ScrollEdgeArrows oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.child != widget.child ||
        oldWidget.builder != widget.builder ||
        oldWidget.axis != widget.axis) {
      _checkAfterLayout();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Axis get _axis {
    final axis = widget.axis;
    if (axis != null) return axis;
    final child = widget.child;
    if (child is ScrollView) return child.scrollDirection;
    if (child is SingleChildScrollView) return child.scrollDirection;
    return Axis.vertical;
  }

  bool _onMetrics(ScrollMetrics metrics, {bool now = false}) {
    if (metrics.axis != _axis) return false;
    // Half a pixel of slack: fractional extents never leave a lone arrow.
    final before = metrics.pixels > metrics.minScrollExtent + 0.5;
    final after = metrics.pixels < metrics.maxScrollExtent - 0.5;
    if (before != _before || after != _after) {
      if (now) {
        setState(() {
          _before = before;
          _after = after;
        });
        return false;
      }
      // Metrics arrive during layout; update after it.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        setState(() {
          _before = before;
          _after = after;
        });
      });
    }
    return false;
  }

  void _step(int direction) {
    if (!_controller.hasClients) return;
    final position = _controller.position;
    final target = (position.pixels +
            direction * position.viewportDimension * 0.8)
        .clamp(position.minScrollExtent, position.maxScrollExtent);
    _controller.animateTo(
      target,
      duration: const Duration(milliseconds: 280),
      curve: Curves.easeOutCubic,
    );
  }

  /// The first layout sends no metrics notification: read the position
  /// once the frame is laid out (it only rebuilds when an arrow changes).
  void _checkAfterLayout() {
    if (_layoutCheckScheduled) return;
    _layoutCheckScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _layoutCheckScheduled = false;
      if (!mounted || !_controller.hasClients) return;
      final position = _controller.position;
      if (position.hasContentDimensions) _onMetrics(position, now: true);
    });
  }

  @override
  Widget build(BuildContext context) {
    final axis = _axis;
    final horizontal = axis == Axis.horizontal;
    final builder = widget.builder;
    Widget view =
        builder != null
            ? builder(context, _controller)
            : PrimaryScrollController(
              controller: _controller,
              scrollDirection: axis,
              automaticallyInheritForPlatforms: TargetPlatform.values.toSet(),
              child: widget.child!,
            );
    view = Listener(
      onPointerDown: (event) {
        final touch = event.kind == ui.PointerDeviceKind.touch;
        if (touch != _touch) setState(() => _touch = touch);
      },
      child: view,
    );
    view = ScrollConfiguration(
      behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
      child: NotificationListener<ScrollMetricsNotification>(
        onNotification: (n) => n.depth == 0 && _onMetrics(n.metrics),
        child: NotificationListener<ScrollUpdateNotification>(
          onNotification: (n) => n.depth == 0 && _onMetrics(n.metrics),
          child: view,
        ),
      ),
    );

    final inset = widget.inset;
    // A phone-width browser is a touch layout: no arrows there either.
    final arrows = !_touch && !isCompactWebLayout(context);
    return Stack(
      fit: widget.shrinkWrap ? StackFit.passthrough : StackFit.expand,
      children: [
        // The scroll view is the Stack's only non-positioned child, so the
        // Stack takes its size; the fade and the arrows sit over it. It is
        // always the first child, never wrapped, so it keeps its state
        // when the arrows come and go.
        widget.shrinkWrap ? _FillCrossAxis(axis: axis, child: view) : view,
        // The content fades out under an arrow, so the edge itself says
        // there is more; the fade lifts when that end is reached. Painted
        // over the content in the background colour rather than masking
        // it, so scrolling needs no offscreen layer: the viewport is its
        // own repaint boundary and this paints only when an arrow changes.
        Positioned.fill(
          child: IgnorePointer(
            child: CustomPaint(
              painter:
                  _before || _after
                      ? _EdgeFadePainter(
                        axis: axis,
                        fade: widget.fade,
                        color:
                            widget.background ?? context.chessColors.background,
                        before: _before,
                        after: _after,
                        borderRadius: widget.borderRadius,
                      )
                      : null,
            ),
          ),
        ),
        if (arrows && _before)
          horizontal
              ? Positioned(
                left: inset,
                top: 0,
                bottom: 0,
                child: Center(
                  child: _EdgeArrow(
                    icon: Icons.chevron_left_rounded,
                    label: 'Scroll left',
                    onPress: () => _step(-1),
                  ),
                ),
              )
              : Positioned(
                top: inset,
                left: 0,
                right: 0,
                child: Center(
                  child: _EdgeArrow(
                    icon: Icons.keyboard_arrow_up_rounded,
                    label: 'Scroll up',
                    onPress: () => _step(-1),
                  ),
                ),
              ),
        if (arrows && _after)
          horizontal
              ? Positioned(
                right: inset,
                top: 0,
                bottom: 0,
                child: Center(
                  child: _EdgeArrow(
                    icon: Icons.chevron_right_rounded,
                    label: 'More to the right',
                    onPress: () => _step(1),
                  ),
                ),
              )
              : Positioned(
                bottom: inset,
                left: 0,
                right: 0,
                child: Center(
                  child: _EdgeArrow(
                    icon: Icons.keyboard_arrow_down_rounded,
                    label: 'More below',
                    onPress: () => _step(1),
                  ),
                ),
              ),
      ],
    );
  }
}

/// Fills the bounded cross axis and passes the scroll axis through, so a
/// shrink-wrapped scroller stays as wide (or tall) as its slot.
class _FillCrossAxis extends SingleChildRenderObjectWidget {
  const _FillCrossAxis({required this.axis, required super.child});

  final Axis axis;

  @override
  _RenderFillCrossAxis createRenderObject(BuildContext context) =>
      _RenderFillCrossAxis(axis);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderFillCrossAxis renderObject,
  ) {
    renderObject.axis = axis;
  }
}

class _RenderFillCrossAxis extends RenderProxyBox {
  _RenderFillCrossAxis(this._axis);

  Axis _axis;
  set axis(Axis value) {
    if (value == _axis) return;
    _axis = value;
    markNeedsLayout();
  }

  BoxConstraints _fill(BoxConstraints c) => switch (_axis) {
    Axis.vertical when c.hasBoundedWidth => c.copyWith(minWidth: c.maxWidth),
    Axis.horizontal when c.hasBoundedHeight => c.copyWith(
      minHeight: c.maxHeight,
    ),
    _ => c,
  };

  @override
  Size computeDryLayout(BoxConstraints constraints) =>
      child?.getDryLayout(_fill(constraints)) ?? constraints.smallest;

  @override
  void performLayout() {
    final child = this.child;
    if (child == null) {
      size = constraints.smallest;
      return;
    }
    child.layout(_fill(constraints), parentUsesSize: true);
    size = constraints.constrain(child.size);
  }
}

/// Paints [color] over the edges with more to see, solid at the edge and
/// clear [fade] pixels in (at most half the extent, so the two fades never
/// overlap). Over content on an opaque [color] this is the same picture as
/// masking the content to transparent there.
class _EdgeFadePainter extends CustomPainter {
  const _EdgeFadePainter({
    required this.axis,
    required this.fade,
    required this.color,
    required this.before,
    required this.after,
    this.borderRadius,
  });

  final Axis axis;
  final double fade;
  final Color color;
  final bool before;
  final bool after;
  final BorderRadius? borderRadius;

  @override
  void paint(Canvas canvas, Size size) {
    final horizontal = axis == Axis.horizontal;
    final extent = horizontal ? size.width : size.height;
    final length = fade.clamp(0.0, extent / 2);
    if (length <= 0) return;
    // The same colour fully clear, so the ramp never passes through black.
    final colors = [color, color.withValues(alpha: 0)];
    final radius = borderRadius;
    if (radius != null) {
      canvas.save();
      canvas.clipRRect(radius.toRRect(Offset.zero & size));
    }
    if (before) {
      final rect =
          horizontal
              ? Rect.fromLTWH(0, 0, length, size.height)
              : Rect.fromLTWH(0, 0, size.width, length);
      _fill(
        canvas,
        rect,
        rect.topLeft,
        horizontal ? rect.topRight : rect.bottomLeft,
        colors,
      );
    }
    if (after) {
      final rect =
          horizontal
              ? Rect.fromLTWH(size.width - length, 0, length, size.height)
              : Rect.fromLTWH(0, size.height - length, size.width, length);
      _fill(
        canvas,
        rect,
        rect.bottomRight,
        horizontal ? rect.bottomLeft : rect.topRight,
        colors,
      );
    }
    if (radius != null) canvas.restore();
  }

  static void _fill(
    Canvas canvas,
    Rect rect,
    Offset from,
    Offset to,
    List<Color> colors,
  ) {
    canvas.drawRect(
      rect,
      Paint()..shader = ui.Gradient.linear(from, to, colors),
    );
  }

  @override
  bool shouldRepaint(_EdgeFadePainter old) =>
      old.axis != axis ||
      old.fade != fade ||
      old.color != color ||
      old.before != before ||
      old.after != after ||
      old.borderRadius != borderRadius;
}

/// A small rounded button over the content's edge: the shell's button
/// vocabulary (8 radius, divider border, white70 to white on hover), with
/// an opaque fill so the content under it never shows through.
class _EdgeArrow extends StatelessWidget {
  const _EdgeArrow({
    required this.icon,
    required this.label,
    required this.onPress,
  });

  final IconData icon;
  final String label;
  final VoidCallback onPress;

  @override
  Widget build(BuildContext context) {
    return FTheme(
      data: context.chessColors.forui,
      child: DesktopTooltip(
        message: label,
        child: ClickCursor(
          child: FTappable(
            semanticsLabel: label,
            style:
                (style) => style.copyWith(motion: (_) => FTappableMotion.none),
            onPress: onPress,
            builder: (context, states, _) {
              final hovered = states.contains(WidgetState.hovered);
              final pressed = states.contains(WidgetState.pressed);
              final focused = states.contains(WidgetState.focused);
              return AnimatedContainer(
                duration: const Duration(milliseconds: 120),
                curve: Curves.easeOut,
                width: 28,
                height: 28,
                decoration: BoxDecoration(
                  color:
                      pressed || hovered
                          ? context.chessColors.hover
                          : context.chessColors.panel,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color:
                        focused
                            ? context.chessColors.accent.withValues(alpha: 0.55)
                            : hovered
                            ? context.chessColors.foreground.withValues(
                              alpha: 0.14,
                            )
                            : context.chessColors.divider,
                  ),
                ),
                alignment: Alignment.center,
                child: Icon(
                  icon,
                  size: 18,
                  color:
                      hovered || focused
                          ? context.chessColors.foreground
                          : context.chessColors.secondary,
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

/// A vertical scroller that is as tall as its [child] up to [maxHeight],
/// then scrolls with no scrollbar: arrows at the ends say there is more
/// ([ScrollEdgeArrows]). Short content never grows to [maxHeight].
class PlayShrinkingScroller extends StatelessWidget {
  const PlayShrinkingScroller({
    required this.maxHeight,
    required this.child,
    super.key,
  });

  final double maxHeight;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    // Sized in one layout pass: the first frame is already the content's
    // height (capped at [maxHeight]), never [maxHeight] first.
    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: maxHeight),
      child: ScrollEdgeArrows(
        shrinkWrap: true,
        child: SingleChildScrollView(child: child),
      ),
    );
  }
}
