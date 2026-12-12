import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_hooks/flutter_hooks.dart';

/// Interpolates discrete wheel steps at the display's refresh rate. Touch and
/// native trackpad drags keep Flutter's gesture physics; fine pixel deltas and
/// browser trackpad scrolls keep their direct response instead of acquiring a
/// second layer of momentum.
class DesktopScrollController extends ScrollController {
  DesktopScrollController({
    super.initialScrollOffset,
    super.keepScrollOffset,
    super.debugLabel,
    super.onAttach,
    super.onDetach,
  });

  @override
  ScrollPosition createScrollPosition(
    ScrollPhysics physics,
    ScrollContext context,
    ScrollPosition? oldPosition,
  ) => _DesktopScrollPosition(
    physics: physics,
    context: context,
    initialPixels: initialScrollOffset,
    keepScrollOffset: keepScrollOffset,
    oldPosition: oldPosition,
    debugLabel: debugLabel,
  );
}

/// Hook-owned equivalent of [DesktopScrollController].
ScrollController useDesktopScrollController({
  double initialScrollOffset = 0,
  bool keepScrollOffset = true,
  String? debugLabel,
}) {
  final controller = useMemoized(
    () => DesktopScrollController(
      initialScrollOffset: initialScrollOffset,
      keepScrollOffset: keepScrollOffset,
      debugLabel: debugLabel,
    ),
  );
  useEffect(() => controller.dispose, [controller]);
  return controller;
}

class _DesktopScrollPosition extends ScrollPositionWithSingleContext {
  _DesktopScrollPosition({
    required super.physics,
    required super.context,
    super.initialPixels,
    super.keepScrollOffset,
    super.oldPosition,
    super.debugLabel,
  }) {
    _ScrollInputKind.ensureRecording();
  }

  // Every offset change (wheel, drag, fling, jumpTo, animateTo) passes here.
  @override
  void didUpdateScrollPositionBy(double delta) {
    _ScrollInputKind._lastOffsetMoveAt = _ScrollInputKind._clock.elapsed;
    super.didUpdateScrollPositionBy(delta);
  }

  @override
  void pointerScroll(double delta) {
    // Scrollable forwards PointerScrollInertiaCancelEvent as a zero delta.
    // Let Flutter stop the activity before considering any pending distance.
    if (delta == 0) {
      super.pointerScroll(delta);
      return;
    }
    final current = activity;
    final wheel = current is _WheelScrollActivity ? current : null;
    if (_ScrollInputKind.lastWasTrackpad ||
        MediaQuery.maybeDisableAnimationsOf(context.storageContext) == true) {
      // The direct path drops any wheel step still easing. The web engine can
      // tag the first wheel event of a trackpad swipe as a mouse wheel, so a
      // step may be in flight when the swipe's trackpad deltas begin; carry
      // its unplayed distance when it runs the same way.
      if (wheel != null) {
        final remaining = wheel.target - pixels;
        if (remaining * delta > 0) delta += remaining;
      }
      super.pointerScroll(delta);
      return;
    }
    // A fine delta with nothing in flight (a high-resolution wheel, or a
    // trackpad the engine could not identify) applies directly, as before.
    // Once a step is easing, every delta joins it instead: applying one
    // directly would end the step and drop the distance it had left.
    if (wheel == null && delta.abs() < 24) {
      super.pointerScroll(delta);
      return;
    }
    final pending = wheel?.target ?? pixels;
    // Reversal responds immediately, without first finishing the old direction.
    final base = (pending - pixels) * delta < 0 ? pixels : pending;
    final target = (base + delta).clamp(minScrollExtent, maxScrollExtent);
    if (target == pixels) {
      goIdle();
      return;
    }
    updateUserScrollDirection(
      delta > 0 ? ScrollDirection.reverse : ScrollDirection.forward,
    );
    if (wheel != null) {
      wheel.retarget(target);
    } else {
      beginActivity(_WheelScrollActivity(this, target: target));
    }
  }
}

/// The device kind of the scroll event being delivered.
///
/// [ScrollPosition.pointerScroll] receives only a delta. In the browser a
/// trackpad does not produce pan/zoom gestures: Chromium and Safari send its
/// swipes, momentum included, as wheel events that Flutter's web engine tags
/// [PointerDeviceKind.trackpad], often with deltas well over a wheel step's
/// threshold. Easing each of those over 120 ms restarted an animation on every
/// event of a fling, so the page trailed the fingers and stuttered. The
/// browser has already smoothed these deltas, so they apply directly.
///
/// A global pointer route sees each event before Flutter resolves the pointer
/// signal that calls [ScrollPosition.pointerScroll], so the recorded kind
/// always belongs to the delta being applied.
abstract final class _ScrollInputKind {
  static bool _recording = false;
  static bool lastWasTrackpad = false;

  /// Monotonic clock of the last wheel or trackpad scroll input.
  static final Stopwatch _clock = Stopwatch()..start();
  static Duration? _lastScrollInputAt;

  /// Last offset change of any [DesktopScrollController] position.
  static Duration? _lastOffsetMoveAt;

  static void ensureRecording() {
    if (_recording) return;
    _recording = true;
    GestureBinding.instance.pointerRouter.addGlobalRoute(_record);
  }

  static void _record(PointerEvent event) {
    if (event is PointerScrollEvent) {
      lastWasTrackpad = event.kind == PointerDeviceKind.trackpad;
      _lastScrollInputAt = _clock.elapsed;
    } else if (event is PointerPanZoomUpdateEvent) {
      _lastScrollInputAt = _clock.elapsed;
    }
  }

  static bool scrolledWithin(Duration window) {
    final last = _lastScrollInputAt;
    return last != null && _clock.elapsed - last < window;
  }
}

/// How long after a wheel or trackpad event hover-enter stays suppressed.
/// Covers the longest wheel ease (200 ms) plus a couple of frames of slack.
const Duration kScrollHoverSuppressWindow = Duration(milliseconds: 230);

/// True while content is moving under a still pointer because of a wheel or
/// trackpad scroll.
///
/// Scrolling a card grid under a resting cursor otherwise fires a hover
/// enter and exit on every card that slides past it, each one a `setState`
/// plus a hover tween, which is real work inside fling frames. Hover-enter
/// handlers check this and ignore those enters; the card under the cursor
/// lights up again on the next pointer move (`MouseRegion.onHover`).
///
/// In the browser, trackpad swipes arrive as discrete wheel deltas that each
/// end the scroll on the same event, so [ScrollPosition.isScrollingNotifier]
/// cannot express this; a short window after the last input can.
bool get scrollHoverSuppressed {
  _ScrollInputKind.ensureRecording();
  return _ScrollInputKind.scrolledWithin(kScrollHoverSuppressWindow);
}

/// True when content scrolled (by input, a fling or a programmatic jump) in
/// the last [window], i.e. widgets mounting now were most likely revealed by
/// that scroll rather than by a state change while the list stood still.
bool desktopScrollMovedWithin(Duration window) {
  if (scrollHoverSuppressed) return true;
  final last = _ScrollInputKind._lastOffsetMoveAt;
  return last != null && _ScrollInputKind._clock.elapsed - last < window;
}

@visibleForTesting
void debugRecordScrollInputForHover() {
  _ScrollInputKind._lastScrollInputAt = _ScrollInputKind._clock.elapsed;
}

@visibleForTesting
void debugResetScrollHoverSuppression() {
  _ScrollInputKind._lastScrollInputAt = null;
  _ScrollInputKind._lastOffsetMoveAt = null;
}

/// Eases mouse-wheel steps the way Chromium's own smooth wheel scrolling does
/// (`cc/animation/scroll_offset_animation_curve.cc`).
///
/// A step runs an ease-in-out over 200 ms for a delta of 120 px or less,
/// shortening linearly to 100 ms at 480 px or more. A notch that arrives while
/// a step is still moving does not restart the animation: [retarget] starts a
/// new segment from the current offset *at the current speed*, so a run of
/// notches blends into one continuous motion instead of a burst of speed per
/// notch. Like Chromium, a retargeted segment lasts at most 2.5 times the
/// remaining distance over the current speed, which keeps the curve monotonic
/// (no overshoot) and lets a fast spin keep up with the wheel.
///
/// Each segment is a cubic Hermite curve from (offset, speed) to (target, 0).
/// With a starting speed of zero that is the smoothstep ease-in-out.
class _WheelScrollActivity extends ScrollActivity {
  _WheelScrollActivity(
    _DesktopScrollPosition super.delegate, {
    required double target,
  }) : _from = delegate.pixels,
       _target = target,
       _startVelocity = 0 {
    _duration = _stepSeconds((target - _from).abs());
    _ticker = (delegate as ScrollPosition).context.vsync.createTicker(_tick)
      ..start();
  }

  static const double _shortStepPx = 120;
  static const double _longStepPx = 480;
  static const double _shortStepSeconds = 0.2;
  static const double _longStepSeconds = 0.1;
  static const double _minSegmentSeconds = 1 / 120;

  late final Ticker _ticker;
  bool _disposed = false;

  double _from;
  double _target;
  double _startVelocity;
  late double _duration;

  /// Ticker time at which the current segment started.
  Duration _segmentStart = Duration.zero;

  /// Ticker time of the latest frame, i.e. of the offset now on screen.
  Duration _lastElapsed = Duration.zero;
  double _velocity = 0;

  double get target => _target;

  static double _stepSeconds(double distance) {
    if (distance <= _shortStepPx) return _shortStepSeconds;
    if (distance >= _longStepPx) return _longStepSeconds;
    final t = (distance - _shortStepPx) / (_longStepPx - _shortStepPx);
    return _shortStepSeconds + (_longStepSeconds - _shortStepSeconds) * t;
  }

  double _segmentSeconds(Duration elapsed) =>
      (elapsed - _segmentStart).inMicroseconds / Duration.microsecondsPerSecond;

  double _offsetAt(double s) {
    final s2 = s * s;
    final s3 = s2 * s;
    return _from +
        (_target - _from) * (3 * s2 - 2 * s3) +
        _duration * _startVelocity * (s3 - 2 * s2 + s);
  }

  double _velocityAt(double s) {
    final s2 = s * s;
    return ((_target - _from) * (6 * s - 6 * s2) +
            _duration * _startVelocity * (3 * s2 - 4 * s + 1)) /
        _duration;
  }

  /// Moves the end of the step to [newTarget], continuing at today's speed.
  void retarget(double newTarget) {
    final position = delegate as ScrollPosition;
    final s = (_segmentSeconds(_lastElapsed) / _duration).clamp(0.0, 1.0);
    var speed = s >= 1 ? 0.0 : _velocityAt(s);
    final from = position.pixels;
    final distance = newTarget - from;
    // A reversal starts the new direction from rest.
    if (speed * distance <= 0) speed = 0;
    var duration = _stepSeconds(distance.abs());
    if (speed != 0) {
      duration = math.min(duration, 2.5 * distance.abs() / speed.abs());
    }
    _from = from;
    _target = newTarget;
    _startVelocity = speed;
    _duration = math.max(duration, _minSegmentSeconds);
    _segmentStart = _lastElapsed;
    _velocity = speed;
  }

  void _tick(Duration elapsed) {
    _lastElapsed = elapsed;
    final s = _segmentSeconds(elapsed) / _duration;
    if (s >= 1) {
      _velocity = 0;
      if (!_applyMoveTo(_target)) {
        delegate.goIdle();
        return;
      }
      delegate.goBallistic(0);
      return;
    }
    _velocity = _velocityAt(s);
    if (!_applyMoveTo(_offsetAt(s))) delegate.goIdle();
  }

  bool _applyMoveTo(double value) {
    final position = delegate as ScrollPosition;
    final bounded = value.clamp(
      position.minScrollExtent,
      position.maxScrollExtent,
    );
    return delegate.setPixels(bounded).abs() < precisionErrorTolerance &&
        bounded == value;
  }

  @override
  void dispatchOverscrollNotification(
    ScrollMetrics metrics,
    BuildContext context,
    double overscroll,
  ) {
    OverscrollNotification(
      metrics: metrics,
      context: context,
      overscroll: overscroll,
      velocity: velocity,
    ).dispatch(context);
  }

  // Wheel events, links and scrollbar drags remain available while settling.
  @override
  bool get shouldIgnorePointer => false;

  @override
  bool get isScrolling => true;

  @override
  double get velocity => _velocity;

  @override
  void dispose() {
    if (!_disposed) {
      _disposed = true;
      _ticker.dispose();
    }
    super.dispose();
  }
}

/// Gives an otherwise controller-free scroll view its own wheel-aware primary
/// controller. Each nested view gets an independent controller, so wheel input
/// still belongs to Flutter's innermost scrollable and chains at its edges.
/// Explicit controllers and explicit primary-controller policies are preserved.
class DesktopScrollHost extends StatefulWidget {
  const DesktopScrollHost({super.key, required this.child});

  final Widget child;

  @override
  State<DesktopScrollHost> createState() => _DesktopScrollHostState();
}

class _DesktopScrollHostState extends State<DesktopScrollHost> {
  final _controller = DesktopScrollController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final view = widget.child;
    final Axis axis;
    if (view is ScrollView) {
      if (view.controller != null || view.primary != null) return view;
      axis = view.scrollDirection;
    } else if (view is SingleChildScrollView) {
      if (view.controller != null || view.primary != null) return view;
      axis = view.scrollDirection;
    } else {
      return view;
    }
    return PrimaryScrollController(
      controller: _controller,
      scrollDirection: axis,
      automaticallyInheritForPlatforms: TargetPlatform.values.toSet(),
      child: view,
    );
  }
}
