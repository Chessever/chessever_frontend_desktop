import 'dart:async';

import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

/// Blinks [child] between full opacity and [dimOpacity], one step every
/// [interval], for live dots and "thinking" carets.
///
/// A `FadeTransition` on a repeating controller asks for a frame at the
/// display's refresh rate for as long as it is mounted; in the browser build
/// each of those frames rasterizes the whole window, so an 8 px dot cost 120
/// full redraws a second. This blink books its next step on a timer each time
/// it is composited, so it costs one frame per step, and none while it is not
/// painted (scrolled away, offstage, in a hidden tab): its last step leaves it
/// dirty and it continues when its parent paints it again. Only its opacity
/// layer changes; the child is not repainted.
///
/// It starts at full opacity, so a dot that appears is seen at once. While
/// [enabled] is false (reduced motion, or the indicator is off) the child
/// rests at full opacity.
class SteppedBlink extends SingleChildRenderObjectWidget {
  const SteppedBlink({
    super.key,
    required this.interval,
    this.dimOpacity = 0.35,
    this.enabled = true,
    required Widget super.child,
  });

  /// How long each state (bright, dim) is held.
  final Duration interval;

  /// The opacity of the dim state.
  final double dimOpacity;

  final bool enabled;

  @override
  RenderSteppedBlink createRenderObject(BuildContext context) =>
      RenderSteppedBlink(
        interval: interval,
        dimOpacity: dimOpacity,
        enabled: enabled,
      );

  @override
  void updateRenderObject(
    BuildContext context,
    RenderSteppedBlink renderObject,
  ) {
    renderObject
      ..interval = interval
      ..dimOpacity = dimOpacity
      ..enabled = enabled;
  }
}

/// Render object of [SteppedBlink]. Visible for tests.
@visibleForTesting
class RenderSteppedBlink extends RenderProxyBox {
  RenderSteppedBlink({
    required Duration interval,
    required double dimOpacity,
    required bool enabled,
    RenderBox? child,
  }) : assert(dimOpacity >= 0 && dimOpacity <= 1),
       _interval = interval,
       _dimAlpha = Color.getAlphaFromOpacity(dimOpacity),
       _enabled = enabled,
       super(child);

  Duration get interval => _interval;
  Duration _interval;
  set interval(Duration value) {
    if (value == _interval) return;
    _interval = value;
    _cancelStep();
    markNeedsCompositedLayerUpdate();
  }

  set dimOpacity(double value) {
    assert(value >= 0 && value <= 1);
    final alpha = Color.getAlphaFromOpacity(value);
    if (alpha == _dimAlpha) return;
    _dimAlpha = alpha;
    if (_dim) markNeedsCompositedLayerUpdate();
  }

  int _dimAlpha;

  bool get enabled => _enabled;
  bool _enabled;
  set enabled(bool value) {
    if (value == _enabled) return;
    _enabled = value;
    if (!value) {
      _cancelStep();
      _dim = false;
    }
    markNeedsCompositedLayerUpdate();
  }

  bool _dim = false;
  Timer? _stepTimer;

  /// Whether the child is in its dim state. Visible for tests.
  @visibleForTesting
  bool get isDim => _dim;

  /// Whether the next step is booked because this blink was composited.
  /// Visible for tests.
  @visibleForTesting
  bool get isStepBooked => _stepTimer != null;

  // Its own layer: a step updates the layer's alpha and nothing else.
  @override
  bool get isRepaintBoundary => true;

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    // Moved to a new parent that reuses its layer: book the next step there.
    if (_enabled) markNeedsCompositedLayerUpdate();
  }

  @override
  void detach() {
    _cancelStep();
    super.detach();
  }

  void _cancelStep() {
    _stepTimer?.cancel();
    _stepTimer = null;
  }

  void _step() {
    _stepTimer = null;
    if (!attached || !_enabled) return;
    _dim = !_dim;
    markNeedsCompositedLayerUpdate();
  }

  @override
  OffsetLayer updateCompositedLayer({
    required covariant OpacityLayer? oldLayer,
  }) {
    final layer = oldLayer ?? OpacityLayer();
    layer.alpha = _dim ? _dimAlpha : 255;
    // A composite outside a frame (an image capture) books nothing.
    final inFrame =
        SchedulerBinding.instance.schedulerPhase != SchedulerPhase.idle;
    if (_enabled && inFrame) _stepTimer ??= Timer(_interval, _step);
    return layer;
  }
}
