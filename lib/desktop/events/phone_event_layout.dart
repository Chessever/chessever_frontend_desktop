import 'dart:collection';
import 'dart:math' as math;

import 'package:flutter/rendering.dart' show ScrollDirection;
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:motor/motor.dart';

/// Mobile Events follows the phone app's quick-reveal ScrollChromeRegion.
/// The title and tabs leave together, with no compact bar left behind.
class PhoneEventLayout extends StatefulWidget {
  const PhoneEventLayout({
    super.key,
    required this.header,
    required this.body,
    this.page,
    this.pinned = false,
  });

  final Widget header;
  final Widget body;
  final Object? page;
  final bool pinned;

  @override
  State<PhoneEventLayout> createState() => _PhoneEventLayoutState();
}

class _PhoneEventLayoutState extends State<PhoneEventLayout>
    with SingleTickerProviderStateMixin {
  late final _open = BoundedSingleMotionController(
    vsync: this,
    initialValue: 1,
    motion: const CupertinoMotion.smooth(snapToEnd: true),
  );
  final _up = Queue<({Duration time, double distance})>();
  final _nested = Expando<bool>();
  ScrollableState? _source;
  double _height = 0;
  double _previous = 1;
  double _travel = 0;
  Duration? _last;
  bool _hidden = false;
  bool _reader = false;
  bool _wheel = false;
  bool _accessible = false;
  bool _reduceMotion = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _accessible = MediaQuery.accessibleNavigationOf(context);
    _reduceMotion = MediaQuery.disableAnimationsOf(context);
    if (_accessible) _reset();
  }

  @override
  void didUpdateWidget(PhoneEventLayout oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.page != oldWidget.page || widget.pinned && !oldWidget.pinned) {
      _reset();
    }
  }

  void _reset() {
    _source = null;
    _reader = _hidden = false;
    _previous = _open.value = 1;
    _restart();
  }

  void _restart() {
    _travel = 0;
    _last = null;
    _up.clear();
  }

  void _show(bool show, [double speed = 0]) {
    if (_hidden == !show) return;
    _hidden = !show;
    final target = show ? 1.0 : 0.0;
    if (_reduceMotion) {
      _open.value = target;
      return;
    }
    // Same slow-drag and flick springs as the phone app.
    final pace = math.sqrt(((speed - 200) / 2600).clamp(0.0, 1.0));
    final ms = speed == 0 ? 260 : (420 - 240 * pace).round();
    final velocity = math.min(
      speed / math.max(96, _height),
      .9 * 2000 * math.pi / ms,
    );
    if (_open.isAnimating) _open.stop(canceled: true);
    _open.motion = CupertinoMotion.smooth(
      duration: Duration(milliseconds: ms),
      snapToEnd: true,
    );
    _open.animateTo(target, withVelocity: show ? velocity : -velocity);
  }

  // A wide standings table has a horizontal viewport around its vertical
  // list. Only another vertical viewport makes a list nested.
  ScrollableState? _primary(BuildContext? origin, ScrollMetrics metrics) {
    if (widget.pinned ||
        _accessible ||
        metrics.axisDirection != AxisDirection.down ||
        origin == null ||
        !TickerMode.getValuesNotifier(origin).value.enabled) {
      return null;
    }
    final list = origin.findAncestorStateOfType<ScrollableState>();
    if (list == null) return null;
    final nested = _nested[list] ??= _insideList(list);
    return nested ? null : list;
  }

  bool _insideList(ScrollableState list) {
    var nested = false;
    list.context.visitAncestorElements((element) {
      if (element == context) return false;
      final ancestor = element.widget;
      nested =
          ancestor is Scrollable &&
          axisDirectionToAxis(ancestor.axisDirection) == Axis.vertical;
      return !nested;
    });
    return nested;
  }

  bool _short(ScrollMetrics m) =>
      m.maxScrollExtent - m.minScrollExtent + (1 - _previous) * _height <
      math.max(160, _height + 48);

  bool _metrics(ScrollMetricsNotification event) {
    final list = _primary(event.context, event.metrics);
    if (list == null) return false;
    if (list != _source ||
        event.metrics.extentBefore <= 4 ||
        _short(event.metrics)) {
      _show(true);
    }
    return false;
  }

  bool _scroll(ScrollNotification event) {
    final m = event.metrics;
    final list = _primary(event.context, m);
    if (list == null) return false;
    if (event is ScrollStartNotification || list != _source) {
      _source = list;
      // Wheel and trackpad events on web set the direction before scroll
      // start. A touch fling instead inherits its drag until scroll end.
      final wheel =
          event is ScrollStartNotification &&
          event.dragDetails == null &&
          list.position.userScrollDirection != ScrollDirection.idle;
      if (!wheel || !_wheel) _restart();
      _wheel = wheel;
      _reader =
          wheel ||
          event is ScrollStartNotification && event.dragDetails != null;
    }
    if (event is! ScrollUpdateNotification) return false;
    if (m.extentBefore <= 4 || _short(m)) {
      _show(true);
      return false;
    }
    final delta = event.scrollDelta ?? 0;
    if (delta == 0 || m.outOfRange || m.pixels - delta > m.maxScrollExtent) {
      return false;
    }
    final finger = event.dragDetails;
    if (!_reader && finger == null) return false;
    if (delta.sign != _travel.sign) _restart();
    final now =
        finger?.sourceTimeStamp ??
        SchedulerBinding.instance.currentSystemFrameTimeStamp;
    final elapsed = _last == null ? 0 : (now - _last!).inMicroseconds;
    final speed = elapsed > 0 ? delta.abs() * 1e6 / elapsed : 0.0;
    _last = now;
    _travel += delta;
    if (_travel >= 10 && m.extentBefore > _height + 18) {
      _show(false, speed);
    } else if (_hidden && delta < 0 && (finger != null || _wheel)) {
      // A slow read back or a fling coasting to a stop cannot reveal the
      // bar. Require 60 logical pixels under the finger within 140 ms.
      while (_up.isNotEmpty &&
          now - _up.first.time > const Duration(milliseconds: 140)) {
        _up.removeFirst();
      }
      _up.addLast((time: now, distance: _travel));
      if (_up.first.distance - _travel >= 60) _show(true, speed);
    }
    return false;
  }

  // Change the offset in the same layout as the viewport, so a spring
  // never drags a row away from the reader's finger.
  void _carry(double height) {
    _height = height;
    final step = (_open.value - _previous) * height;
    _previous = _open.value;
    final source = _source;
    if (step == 0 || source == null || !source.mounted) return;
    final list = source.position;
    if (!list.hasContentDimensions ||
        list.outOfRange ||
        list.extentBefore <= 4) {
      return;
    }
    list.correctBy(math.max(-list.extentBefore, step));
  }

  @override
  Widget build(BuildContext context) => ClipRect(
    child: CustomMultiChildLayout(
      delegate: _PhoneLayoutDelegate(this),
      children: [
        LayoutId(
          id: 0,
          child: AnimatedBuilder(
            animation: _open,
            child: RepaintBoundary(child: widget.header),
            builder:
                (_, child) => ExcludeFocus(
                  excluding: _open.value == 0,
                  child: ExcludeSemantics(
                    excluding: _open.value == 0,
                    child: child,
                  ),
                ),
          ),
        ),
        LayoutId(
          id: 1,
          child: NotificationListener<ScrollMetricsNotification>(
            onNotification: _metrics,
            child: NotificationListener<ScrollNotification>(
              onNotification: _scroll,
              child: widget.body,
            ),
          ),
        ),
      ],
    ),
  );

  @override
  void dispose() {
    _open.dispose();
    super.dispose();
  }
}

class _PhoneLayoutDelegate extends MultiChildLayoutDelegate {
  _PhoneLayoutDelegate(this.state) : super(relayout: state._open);
  final _PhoneEventLayoutState state;

  @override
  void performLayout(Size size) {
    final height =
        layoutChild(0, BoxConstraints.tightFor(width: size.width)).height;
    state._carry(height);
    final visible = height * state._open.value;
    positionChild(0, Offset(0, visible - height));
    layoutChild(
      1,
      BoxConstraints.tight(
        Size(size.width, math.max(0, size.height - visible)),
      ),
    );
    positionChild(1, Offset(0, visible));
  }

  @override
  bool shouldRelayout(_PhoneLayoutDelegate oldDelegate) =>
      oldDelegate.state != state;
}
