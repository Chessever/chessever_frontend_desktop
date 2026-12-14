import 'dart:math' as math;

import 'package:chessever/desktop/widgets/phone_scroll_drag_handoff.dart';
import 'package:flutter/foundation.dart' show clampDouble;
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// Adapted from the phone app's engine_analysis_page.dart. The engine
/// lines and the notation or explorer under them scroll as one page.
///
/// A vertical drag on the lines slides them up out of the way, so the panel
/// under them grows into their room, and what is left of the drag goes on in
/// that panel's list ([analysisScrollable]). Lines taller than [engineCap]
/// first scroll inside that room. A pull-down at the top of the panel's list
/// (a list that hands its leading edge on, see [ScrollDragHandoff]) brings
/// the lines back.
///
class EngineAnalysisPage extends StatefulWidget {
  const EngineAnalysisPage({
    super.key,
    required this.engine,
    required this.analysis,
    required this.engineCap,
    this.analysisScrollable,
    this.pinned = false,
  });

  /// Room the lines may take before they scroll inside it.
  final double engineCap;
  final Widget engine;
  final Widget analysis;
  final bool pinned;

  /// The panel's list that goes on with a drag once the lines are gone.
  final ScrollableState? Function()? analysisScrollable;

  @override
  State<EngineAnalysisPage> createState() => _EngineAnalysisPageState();
}

class _EngineAnalysisPageState extends State<EngineAnalysisPage> {
  // A page mounted again (another game, a rebuilt layout) shows its lines.
  final _controller = ScrollController(keepScrollOffset: false);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Keep the engine, notation and their accessibility nodes under the
    // same viewport when Report opens. Moving them into a separate Stack
    // also detaches any ongoing drags and the current notation position.
    final scrollable = Scrollable(
      key: const ValueKey('board-engine-scroll'),
      controller: _controller,
      axisDirection: AxisDirection.down,
      // The edges lead into the panel below: no glow, no stretch, no bar.
      scrollBehavior: ScrollConfiguration.of(
        context,
      ).copyWith(overscroll: false, scrollbars: false),
      physics:
          widget.pinned
              ? const NeverScrollableScrollPhysics()
              : const ClampingScrollPhysics(),
      viewportBuilder:
          (context, offset) => _EngineAnalysisViewport(
            offset: offset,
            engineCap: widget.engineCap,
            pinned: widget.pinned,
            engine: widget.engine,
            analysis: widget.analysis,
          ),
    );
    final target = widget.analysisScrollable;
    return target == null
        ? scrollable
        : ScrollDragHandoff(
          target: target,
          enabled: !widget.pinned,
          child: scrollable,
        );
  }
}

class _EngineAnalysisViewport extends MultiChildRenderObjectWidget {
  _EngineAnalysisViewport({
    required this.offset,
    required this.pinned,
    required this.engineCap,
    required Widget engine,
    required Widget analysis,
  }) : super(children: [engine, analysis]);

  final ViewportOffset offset;
  final bool pinned;
  final double engineCap;

  @override
  RenderEngineAnalysisViewport createRenderObject(BuildContext context) =>
      RenderEngineAnalysisViewport(
        offset: offset,
        pinned: pinned,
        engineCap: engineCap,
      );

  @override
  void updateRenderObject(
    BuildContext context,
    RenderEngineAnalysisViewport renderObject,
  ) {
    renderObject
      ..offset = offset
      ..pinned = pinned
      ..engineCap = engineCap;
  }
}

class _PartData extends ContainerBoxParentData<RenderBox> {}

/// Lays the lines (first child) over the panel (second child). The scroll
/// offset runs from 0 to the lines' height: the lines are drawn that far up
/// and the panel starts where they end, never lower than [engineCap].
class RenderEngineAnalysisViewport extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _PartData>,
        RenderBoxContainerDefaultsMixin<RenderBox, _PartData>
    implements RenderAbstractViewport {
  RenderEngineAnalysisViewport({
    required ViewportOffset offset,
    required double engineCap,
    required bool pinned,
  }) : _offset = offset,
       _engineCap = engineCap,
       _pinned = pinned;

  bool _pinned;
  set pinned(bool value) {
    if (value == _pinned) return;
    _pinned = value;
    markNeedsLayout();
  }

  ViewportOffset _offset;
  ViewportOffset get offset => _offset;
  set offset(ViewportOffset value) {
    if (identical(value, _offset)) return;
    if (attached) _offset.removeListener(markNeedsLayout);
    _offset = value;
    if (attached) _offset.addListener(markNeedsLayout);
    markNeedsLayout();
  }

  double _engineCap;
  double get engineCap => _engineCap;
  set engineCap(double value) {
    if (value == _engineCap) return;
    _engineCap = value;
    markNeedsLayout();
  }

  /// Height of the lines still on screen.
  double _engineVisible = 0;
  final _clip = LayerHandle<ClipRectLayer>();

  RenderBox get _engine => firstChild!;
  RenderBox get _analysis => lastChild!;

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _PartData) child.parentData = _PartData();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _offset.addListener(markNeedsLayout);
  }

  @override
  void detach() {
    _offset.removeListener(markNeedsLayout);
    super.detach();
  }

  @override
  void dispose() {
    _clip.layer = null;
    super.dispose();
  }

  @override
  Size computeDryLayout(BoxConstraints constraints) => constraints.biggest;

  @override
  void performLayout() {
    assert(childCount == 2);
    assert(constraints.hasBoundedHeight && constraints.hasBoundedWidth);
    size = constraints.biggest;
    final width = size.width;
    final engine = _engine;
    engine.layout(BoxConstraints.tightFor(width: width), parentUsesSize: true);
    final extent = engine.size.height;
    offset.applyViewportDimension(size.height);
    final maxOffset = _pinned ? 0.0 : extent;
    offset.applyContentDimensions(0, maxOffset);
    final scrolled = clampDouble(offset.pixels, 0, maxOffset);
    final cap = clampDouble(_engineCap, 0, size.height);
    _engineVisible = clampDouble(math.min(cap, extent - scrolled), 0, cap);
    (engine.parentData! as _PartData).offset = Offset(0, -scrolled);
    final analysis = _analysis;
    analysis.layout(
      BoxConstraints.tight(
        Size(width, _pinned ? size.height : size.height - _engineVisible),
      ),
    );
    (analysis.parentData! as _PartData).offset = Offset(0, _engineVisible);
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    if (_engineVisible > 0) {
      final engineOffset = (_engine.parentData! as _PartData).offset;
      _clip.layer = context.pushClipRect(
        needsCompositing,
        offset,
        Offset.zero & Size(size.width, _engineVisible),
        (context, offset) => context.paintChild(_engine, offset + engineOffset),
        oldLayer: _clip.layer,
      );
    } else {
      _clip.layer = null;
    }
    context.paintChild(
      _analysis,
      offset + (_analysis.parentData! as _PartData).offset,
    );
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) {
    final child = position.dy < _engineVisible ? _engine : _analysis;
    return result.addWithPaintOffset(
      offset: (child.parentData! as _PartData).offset,
      position: position,
      hitTest:
          (result, transformed) => child.hitTest(result, position: transformed),
    );
  }

  @override
  Rect? describeApproximatePaintClip(RenderObject child) =>
      identical(child, firstChild)
          ? Offset.zero & Size(size.width, _engineVisible)
          : null;

  @override
  Rect? describeSemanticsClip(RenderObject? child) =>
      identical(child, firstChild)
          ? Offset.zero & Size(size.width, _engineVisible)
          : null;

  @override
  RevealedOffset getOffsetToReveal(
    RenderObject target,
    double alignment, {
    Rect? rect,
    Axis? axis,
  }) {
    rect ??= target.paintBounds;
    RenderObject? node = target;
    while (node != null &&
        !identical(node, this) &&
        !identical(node, firstChild)) {
      node = node.parent;
    }
    if (!identical(node, firstChild)) {
      // Something in the panel: its own list reveals it, the page stays.
      return RevealedOffset(
        offset: offset.pixels,
        rect: MatrixUtils.transformRect(target.getTransformTo(this), rect),
      );
    }
    final local = MatrixUtils.transformRect(
      target.getTransformTo(_engine),
      rect,
    );
    final room = math.min(_engineCap, size.height);
    final reveal = local.top - (room - local.height) * alignment;
    return RevealedOffset(offset: reveal, rect: local.translate(0, -reveal));
  }
}
