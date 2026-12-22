import 'dart:math' as math;

import 'package:chessever/theme/app_theme.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// Home's scroll-collapse, shared by every page with a large header above a
/// scrolling body (Home v3, "the Discovery grid folds into the toolbar").
///
/// What makes Home feel right, and what this keeps exactly:
///
///  * A threshold, not a scroll-linked tween. The header folds once the list
///    has moved [CollapsingHeaderPolicy.foldAfter] pixels and unfolds when it
///    is back at its top. The fold itself is a short timed animation
///    ([CollapsingHeaderPolicy.duration], [Curves.easeOutCubic]), so a fling,
///    a wheel notch or a trackpad flick all look the same, and the content
///    never stutters between "half folded" states.
///  * The fold moves the body by paint only. The body keeps one layout
///    height for the whole animation, so a list viewport changes size once
///    when a fold starts and once when an unfold ends, never per frame, and
///    the subtrees are never rebuilt by the animation.
///  * A short list never folds: it would gain the room, fit, and have no way
///    to scroll back up.
///
/// Additions over Home, for pages whose header carries controls:
///
///  * [CollapsibleHeader.collapsed] is a small bar that stays at the top while
///    folded, holding what that page needs while you read (its title, its
///    tabs, the main filter). The bar crossfades in over the folded header.
///  * Tapping the bar's reveal control ([CollapsingHeaderController.reveal])
///    drops the full header over the content without moving the content
///    ("peek"). The next scroll, or focus leaving the header, folds it again.
///  * A header holding focus (a search field being typed into) never folds.
///  * The mouse wheel over the header scrolls the body.
///  * Reduced motion turns every animation into a jump.
class CollapsingHeaderPolicy {
  const CollapsingHeaderPolicy._();

  /// Home's fold threshold, in logical pixels of list scroll.
  static const double foldAfter = 24;

  /// Home's fold duration.
  static const Duration duration = Duration(milliseconds: 220);

  /// Home's fold curve, used in both directions.
  static const Curve curve = Curves.easeOutCubic;

  /// A folded bar's usual height ([CollapsedHeaderBar]'s), assumed before a
  /// page's bar has been laid out once.
  static const double barExtentHint = 56;

  /// Whether a docked header should be folded after the list below scrolls
  /// to [pixels]. Identical to Home's `nextDiscoveryFolded`.
  ///
  /// It folds once the list has moved past [foldAfter], but only when the
  /// list would still scroll after gaining the header's [foldRoom]. It
  /// unfolds when the list returns to its top.
  static bool nextCollapsed({
    required bool collapsed,
    required double pixels,
    required double minScrollExtent,
    required double maxScrollExtent,
    required double foldRoom,
  }) {
    if (collapsed) return pixels > minScrollExtent;
    return pixels > minScrollExtent + foldAfter &&
        maxScrollExtent > foldRoom + foldAfter;
  }

  /// The next phase after the primary list reports a scroll.
  ///
  /// [scrolled] is true for an actual scroll update (not a metrics change),
  /// which is what closes a peek. A header holding focus stays open.
  static CollapsingHeaderPhase next({
    required CollapsingHeaderPhase phase,
    required double pixels,
    required double minScrollExtent,
    required double maxScrollExtent,
    required double foldRoom,
    required bool headerHasFocus,
    required bool scrolled,
  }) {
    switch (phase) {
      case CollapsingHeaderPhase.peeking:
        if (!scrolled) return phase;
        // Scrolled back to the top under a peek: it settles open in place,
        // hiding nothing, so even a focused header does.
        if (pixels <= minScrollExtent) return CollapsingHeaderPhase.expanded;
        return headerHasFocus ? phase : CollapsingHeaderPhase.collapsed;
      case CollapsingHeaderPhase.expanded:
        if (headerHasFocus) return phase;
        return nextCollapsed(
              collapsed: false,
              pixels: pixels,
              minScrollExtent: minScrollExtent,
              maxScrollExtent: maxScrollExtent,
              foldRoom: foldRoom,
            )
            ? CollapsingHeaderPhase.collapsed
            : phase;
      case CollapsingHeaderPhase.collapsed:
        return nextCollapsed(
              collapsed: true,
              pixels: pixels,
              minScrollExtent: minScrollExtent,
              maxScrollExtent: maxScrollExtent,
              foldRoom: foldRoom,
            )
            ? phase
            : CollapsingHeaderPhase.expanded;
    }
  }
}

/// Where a [CollapsingHeaderLayout] is.
enum CollapsingHeaderPhase {
  /// The full header sits above the body (the page's top).
  expanded,

  /// Only the collapsed bar shows; the body has the rest of the viewport.
  collapsed,

  /// The full header is shown over the body, which does not move.
  peeking,
}

/// Reads and drives a [CollapsingHeaderLayout]. Pass one in to listen to it
/// from outside (Home's toolbar dock), or find the layout's own with
/// [CollapsingHeaderController.maybeOf] from inside the header or bar.
class CollapsingHeaderController extends ChangeNotifier {
  CollapsingHeaderPhase _phase = CollapsingHeaderPhase.expanded;
  FocusNode? _pendingFocus;

  CollapsingHeaderPhase get phase => _phase;

  /// Whether the full header is out of the way (the bar shows instead).
  bool get collapsed => _phase == CollapsingHeaderPhase.collapsed;

  set phase(CollapsingHeaderPhase value) {
    if (_phase == value) return;
    _phase = value;
    notifyListeners();
  }

  /// Shows the full header again. Over the content when the page is
  /// scrolled, in place when it is not. Focuses [focus] once it is visible.
  void reveal({FocusNode? focus}) {
    _pendingFocus = focus;
    if (_phase == CollapsingHeaderPhase.collapsed) {
      phase = CollapsingHeaderPhase.peeking;
    } else {
      notifyListeners();
    }
  }

  /// Folds a peeking header back.
  void dismissPeek() {
    if (_phase == CollapsingHeaderPhase.peeking) {
      phase = CollapsingHeaderPhase.collapsed;
    }
  }

  FocusNode? _takePendingFocus() {
    final focus = _pendingFocus;
    _pendingFocus = null;
    return focus;
  }

  static CollapsingHeaderController? maybeOf(BuildContext context) =>
      context
          .dependOnInheritedWidgetOfExactType<_CollapsingHeaderScope>()
          ?.controller;
}

/// A header with the small bar that replaces it while the page is scrolled.
///
/// Header builders return one of these so the host that places the header
/// above its list ([CollapsingHeaderLayout.wrap]) can fold it. Anywhere else
/// it builds as [expanded], so returning it is backwards compatible with a
/// host that still stacks the header in a Column.
class CollapsibleHeader extends StatelessWidget {
  const CollapsibleHeader({super.key, required this.expanded, this.collapsed});

  final Widget expanded;
  final Widget? collapsed;

  /// The same header with [expanded] replaced by [wrap]'s result, e.g. to put
  /// a video panel under it. A plain widget is wrapped as a whole.
  static Widget map(Widget header, Widget Function(Widget expanded) wrap) =>
      header is CollapsibleHeader
          ? CollapsibleHeader(
            key: header.key,
            expanded: wrap(header.expanded),
            collapsed: header.collapsed,
          )
          : wrap(header);

  @override
  Widget build(BuildContext context) => expanded;
}

/// Puts [header] above [body] and folds it away while [body]'s list scrolls.
///
/// [body] must hold the page's vertical list as its first vertical
/// [Scrollable] (scroll notification depth 0). Nested and horizontal lists
/// are ignored, as are lists in retained tabs that are not on screen.
class CollapsingHeaderLayout extends StatefulWidget {
  const CollapsingHeaderLayout({
    super.key,
    required this.header,
    required this.body,
    this.collapsedBar,
    this.controller,
    this.resetKey,
    this.enabled = true,
    this.keepHeaderMounted = true,
    this.minBodyHeight = 0,
    this.backgroundColor,
  });

  /// [header] above [body], folding when [header] is a [CollapsibleHeader]
  /// and [enabled]; otherwise the plain Column every host used before.
  static Widget wrap({
    Key? key,
    required Widget? header,
    required Widget body,
    bool enabled = true,
    Object? resetKey,
    double minBodyHeight = 0,
  }) {
    if (header is CollapsibleHeader && enabled) {
      return CollapsingHeaderLayout(
        key: key,
        header: header.expanded,
        collapsedBar: header.collapsed,
        resetKey: resetKey,
        minBodyHeight: minBodyHeight,
        body: body,
      );
    }
    return Column(
      key: key,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [if (header != null) header, Expanded(child: body)],
    );
  }

  final Widget header;
  final Widget body;

  /// Shown at the top while the header is folded. Null folds to nothing, as
  /// Home does (its dock lives in the body's toolbar instead).
  final Widget? collapsedBar;

  final CollapsingHeaderController? controller;

  /// A new value opens the header again (a new list starts at its top).
  final Object? resetKey;

  /// False keeps the header expanded and ignores the list.
  final bool enabled;

  /// Whether the folded header stays in the tree (keeping its state, a
  /// playing video, a typed search). Home drops its tiles to save the work.
  final bool keepHeaderMounted;

  /// The least room the body gets under an open header. When the header
  /// leaves less (a video in a laptop window), the page itself scrolls, so a
  /// list too short to fold the header can still be reached.
  final double minBodyHeight;

  /// Painted under the header, so a peeking header covers the content.
  final Color? backgroundColor;

  @override
  State<CollapsingHeaderLayout> createState() => _CollapsingHeaderLayoutState();
}

class _CollapsingHeaderLayoutState extends State<CollapsingHeaderLayout>
    with TickerProviderStateMixin {
  /// How far the header is open: 1 open, 0 folded to the bar.
  late final AnimationController _open = AnimationController(
    vsync: this,
    duration: CollapsingHeaderPolicy.duration,
    value: 1,
  );

  /// Whether the body follows the header (1, docked below it) or stays
  /// under a peek (0). Animated only when a peek settles open at the top, so
  /// the content slides down under the header instead of jumping.
  late final AnimationController _dock = AnimationController(
    vsync: this,
    duration: CollapsingHeaderPolicy.duration,
    value: 1,
  );
  late final Listenable _frames = Listenable.merge([_open, _dock]);

  CollapsingHeaderController? _ownController;
  final _headerFocus = FocusNode(
    debugLabel: 'collapsing-header',
    canRequestFocus: false,
    skipTraversal: true,
  );
  final _barFocus = FocusNode(
    debugLabel: 'collapsing-header-bar',
    canRequestFocus: false,
    skipTraversal: true,
  );
  final _page = ScrollController(keepScrollOffset: false);
  final _layoutKey = GlobalKey();
  final _bodyKey = GlobalKey();

  /// The page's list, as last reported. Checked before every use: it can
  /// be disposed (a loading state replaced it) or hidden (a retained tab).
  ScrollableState? _primaryState;

  CollapsingHeaderController get _controller =>
      widget.controller ?? (_ownController ??= CollapsingHeaderController());

  @override
  void initState() {
    super.initState();
    _controller.addListener(_phaseChanged);
    _headerFocus.addListener(_headerFocusChanged);
    _open.addStatusListener(_openStatusChanged);
    _sync(animate: false);
  }

  /// Focus moving from a peeking header into the content (Tab past the
  /// header, a field in the list) closes the peek, as a click there does.
  /// Focus merely leaving it (dropped, or parked on an ancestor) does not.
  void _headerFocusChanged() {
    if (_headerFocus.hasFocus ||
        _controller.phase != CollapsingHeaderPhase.peeking) {
      return;
    }
    final focused = FocusManager.instance.primaryFocus?.context;
    final body = _bodyKey.currentContext;
    if (focused == null || body == null) return;
    var inBody = false;
    focused.visitAncestorElements((ancestor) {
      if (identical(ancestor, body)) {
        inBody = true;
        return false;
      }
      return true;
    });
    if (inBody) _controller.dismissPeek();
  }

  /// When a fold ends: drop a header that is not kept mounted, settle the
  /// body under the bar, and unfold again if the list is at its top (a peek
  /// closed there, or content that shrank meanwhile) rather than leave the
  /// page with no scroll to bring the header back.
  void _openStatusChanged(AnimationStatus status) {
    if (!mounted || status.isAnimating) return;
    final phase = _controller.phase;
    if (_open.value >= 1) {
      // Fully open: drop the bar from the tree until the next fold.
      if (phase != CollapsingHeaderPhase.collapsed) setState(() {});
      return;
    }
    // animateTo(0) ends "completed", so read the value, not the status.
    if (_open.value > 0 || phase != CollapsingHeaderPhase.collapsed) return;
    // Folded: the body is under the bar whether it was docked or not.
    _dock.value = 1;
    if (!widget.keepHeaderMounted) setState(() {});
    final position = _usablePrimary()?.position;
    if (position != null &&
        position.hasContentDimensions &&
        position.pixels <= position.minScrollExtent) {
      _controller.phase = CollapsingHeaderPhase.expanded;
    }
  }

  @override
  void didUpdateWidget(CollapsingHeaderLayout oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      (oldWidget.controller ?? _ownController)?.removeListener(_phaseChanged);
      _controller.addListener(_phaseChanged);
      _sync(animate: false);
    }
    if (oldWidget.resetKey != widget.resetKey ||
        oldWidget.enabled != widget.enabled) {
      _primaryState = null;
    }
    if (oldWidget.resetKey != widget.resetKey ||
        (oldWidget.enabled && !widget.enabled)) {
      _controller.phase = CollapsingHeaderPhase.expanded;
    }
  }

  @override
  void dispose() {
    (widget.controller ?? _ownController)?.removeListener(_phaseChanged);
    _ownController?.dispose();
    _headerFocus.dispose();
    _barFocus.dispose();
    _page.dispose();
    _open.dispose();
    _dock.dispose();
    super.dispose();
  }

  bool get _reduceMotion =>
      MediaQuery.maybeDisableAnimationsOf(context) ?? false;

  void _phaseChanged() {
    if (!mounted) return;
    // A keyboard user who revealed the header from the bar continues in
    // the header, not wherever focus falls when the bar steps aside.
    final fromBar =
        _barFocus.hasFocus &&
        _controller.phase == CollapsingHeaderPhase.peeking;
    _sync(animate: !_reduceMotion);
    final focus = _controller._takePendingFocus();
    if (focus != null || fromBar) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final target =
            focus ??
            _headerFocus.traversalDescendants
                .where((node) => node.canRequestFocus && !node.skipTraversal)
                .firstOrNull;
        if (target != null && target.canRequestFocus) target.requestFocus();
      });
    }
  }

  void _sync({required bool animate}) {
    final phase = _controller.phase;
    final openTarget = phase == CollapsingHeaderPhase.collapsed ? 0.0 : 1.0;
    if (mounted) setState(() {});
    if (!animate) {
      _open.value = openTarget;
      _dock.value = phase == CollapsingHeaderPhase.peeking ? 0 : 1;
      return;
    }
    switch (phase) {
      case CollapsingHeaderPhase.peeking:
        // From folded the header drops over a still body. Mid-fold it simply
        // opens again where it is (still docked).
        if (_open.value <= 0) _dock.value = 0;
      case CollapsingHeaderPhase.expanded:
        // A peek that settles at the top: the body slides down under the
        // open header.
        if (_dock.value < 1) {
          _dock.animateTo(1, curve: CollapsingHeaderPolicy.curve);
        }
      case CollapsingHeaderPhase.collapsed:
        // The body keeps its mode until the fold ends ([_openStatusChanged]).
        break;
    }
    // Retarget a running fold too: the phase can flip back on the frame a
    // fold starts, while the value still reads its old end.
    if (_open.value != openTarget || _open.isAnimating) {
      _open.animateTo(openTarget, curve: CollapsingHeaderPolicy.curve);
    }
  }

  double get _foldRoom {
    final render = _layoutKey.currentContext?.findRenderObject();
    return render is _RenderCollapsingHeader ? render.foldRoom : 0;
  }

  bool _accept(BuildContext? source, Axis axis, int depth) {
    if (!widget.enabled || axis != Axis.vertical) return false;
    if (source == null) return depth == 0;
    // A retained tab that is not on screen can still finish a fling.
    if (!TickerMode.getValuesNotifier(source).value.enabled) return false;
    return depth == 0 || _isPrimary(source);
  }

  /// Whether [source]'s list is the page's first vertical list. Horizontal
  /// lists in between (a wide standings table) do not count; a vertical
  /// list inside another one (a nested panel) does. Cached per list.
  final _primaryBySource = Expando<bool>('collapsing-header-primary');

  bool _isPrimary(BuildContext source) {
    final element = source as Element;
    final cached = _primaryBySource[element];
    if (cached != null) return cached;
    final self = context as Element;
    var vertical = 0;
    var reached = false;
    element.visitAncestorElements((ancestor) {
      if (identical(ancestor, self)) {
        reached = true;
        return false;
      }
      final widget = ancestor.widget;
      if (widget is Scrollable &&
          axisDirectionToAxis(widget.axisDirection) == Axis.vertical) {
        vertical++;
      }
      return vertical <= 1;
    });
    return _primaryBySource[element] = reached && vertical == 1;
  }

  void _remember(BuildContext? source) {
    if (source == null) return;
    // No dependency on the list's scope: this is not our build.
    final state = source.findAncestorStateOfType<ScrollableState>();
    if (state != null) _primaryState = state;
  }

  static bool _usable(ScrollableState? state) =>
      state != null &&
      state.mounted &&
      state.position.hasPixels &&
      TickerMode.getValuesNotifier(state.context).value.enabled;

  /// The list to forward to: the remembered one if it is still mounted and
  /// on screen, else the first visible vertical list in the body.
  ScrollableState? _usablePrimary() {
    if (_usable(_primaryState)) return _primaryState;
    _primaryState = null;
    ScrollableState? found;
    void visit(Element element) {
      if (found != null) return;
      final widget = element.widget;
      if (widget is TickerMode && !widget.enabled) return;
      if (widget is Scrollable &&
          axisDirectionToAxis(widget.axisDirection) == Axis.vertical &&
          element is StatefulElement &&
          element.state is ScrollableState) {
        final state = element.state as ScrollableState;
        if (_usable(state)) found = state;
        return;
      }
      element.visitChildren(visit);
    }

    final body = _bodyKey.currentContext;
    if (body is Element) body.visitChildren(visit);
    return _primaryState = found;
  }

  void _update(ScrollMetrics metrics, {required bool scrolled}) {
    final next = CollapsingHeaderPolicy.next(
      phase: _controller.phase,
      pixels: metrics.pixels,
      minScrollExtent: metrics.minScrollExtent,
      maxScrollExtent: metrics.maxScrollExtent,
      foldRoom: _foldRoom,
      headerHasFocus: _headerFocus.hasFocus,
      scrolled: scrolled,
    );
    _controller.phase = next;
  }

  bool _onScroll(ScrollNotification notification) {
    if (!_accept(
      notification.context,
      notification.metrics.axis,
      notification.depth,
    )) {
      return false;
    }
    _remember(notification.context);
    if (notification is ScrollUpdateNotification) {
      final delta = notification.scrollDelta ?? 0;
      _update(notification.metrics, scrolled: delta.abs() > 0.5);
    }
    return false;
  }

  bool _onMetrics(ScrollMetricsNotification notification) {
    if (!_accept(
      notification.context,
      notification.metrics.axis,
      notification.depth,
    )) {
      return false;
    }
    _remember(notification.context);
    // Content that shrank to fit (a search, a filter chip, a collapsed
    // round) has no scroll left to unfold with or to close a peek with:
    // open the header in place for it.
    final metrics = notification.metrics;
    final phase = _controller.phase;
    if (phase != CollapsingHeaderPhase.expanded &&
        metrics.hasPixels &&
        metrics.pixels <= metrics.minScrollExtent &&
        (phase == CollapsingHeaderPhase.collapsed ||
            metrics.maxScrollExtent <= metrics.minScrollExtent)) {
      _controller.phase = CollapsingHeaderPhase.expanded;
    }
    return false;
  }

  void _forward(double delta) {
    final position = _usablePrimary()?.position;
    if (position == null || delta == 0) return;
    final target = (position.pixels + delta).clamp(
      position.minScrollExtent,
      position.maxScrollExtent,
    );
    if (target != position.pixels) position.pointerScroll(delta);
  }

  /// Whether scrolling the list folds the header (or already did). The page
  /// only scrolls as a whole for a list that cannot.
  bool get _listFolds {
    if (_controller.phase != CollapsingHeaderPhase.expanded) return true;
    final position = _usablePrimary()?.position;
    return position != null &&
        position.hasContentDimensions &&
        position.maxScrollExtent > _foldRoom + CollapsingHeaderPolicy.foldAfter;
  }

  bool _pageTakes(double delta) =>
      _page.hasClients &&
      _page.position.hasContentDimensions &&
      !_listFolds &&
      _moves(_page.position, delta);

  static bool _moves(ScrollPosition position, double delta) =>
      (position.pixels + delta).clamp(
        position.minScrollExtent,
        position.maxScrollExtent,
      ) !=
      position.pixels;

  /// The wheel over the header, or over the body beside its list, scrolls
  /// the list.
  void _onHeaderSignal(PointerSignalEvent event) {
    if (event is! PointerScrollEvent || !widget.enabled) return;
    final delta =
        HardwareKeyboard.instance.isShiftPressed ? 0.0 : event.scrollDelta.dy;
    if (delta == 0 || _usablePrimary() == null || _pageTakes(delta)) return;
    GestureBinding.instance.pointerSignalResolver.register(
      event,
      (_) => _forward(delta),
    );
  }

  /// Two-finger trackpad scrolling over the header (desktop precision
  /// touchpads report pan/zoom, not wheel events).
  void _onHeaderPanZoom(PointerPanZoomUpdateEvent event) {
    if (!widget.enabled || _pageTakes(-event.panDelta.dy)) return;
    _forward(-event.panDelta.dy);
  }

  @override
  Widget build(BuildContext context) {
    final phase = _controller.phase;
    final headerShown = phase != CollapsingHeaderPhase.collapsed;
    final folded = phase == CollapsingHeaderPhase.collapsed && _open.value <= 0;
    // The bar exists only while it can show: an open page builds it no
    // work, and finders and semantics see one copy of its tabs.
    final barMounted =
        phase != CollapsingHeaderPhase.expanded || _open.value < 1;
    final bar = barMounted ? widget.collapsedBar : null;
    Widget header = Focus(
      focusNode: _headerFocus,
      includeSemantics: false,
      child: Listener(
        behavior: HitTestBehavior.translucent,
        onPointerSignal: _onHeaderSignal,
        onPointerPanZoomUpdate: _onHeaderPanZoom,
        child: ExcludeFocus(
          // A focused header never folds, so this never pulls focus out of
          // a field being typed into.
          excluding: !headerShown,
          child: ExcludeSemantics(
            excluding: !headerShown,
            child: widget.header,
          ),
        ),
      ),
    );
    if (!widget.keepHeaderMounted && folded) header = const SizedBox.shrink();
    // Only the body's lists drive the fold: a menu opened from the bar or
    // a list inside the header never does.
    final body = NotificationListener<ScrollMetricsNotification>(
      onNotification: _onMetrics,
      child: NotificationListener<ScrollNotification>(
        onNotification: _onScroll,
        child: Listener(
          behavior: HitTestBehavior.translucent,
          // A click in the content closes a peek over it.
          onPointerDown: (_) => _controller.dismissPeek(),
          // The wheel beside the list (a page margin, a toolbar) scrolls it
          // too. Over the list, the list itself has claimed the event first.
          onPointerSignal: _onHeaderSignal,
          child: KeyedSubtree(key: _bodyKey, child: widget.body),
        ),
      ),
    );
    final children = <Widget>[
      RepaintBoundary(child: header),
      RepaintBoundary(
        child: Focus(
          focusNode: _barFocus,
          includeSemantics: false,
          child: ExcludeFocus(
            excluding: phase != CollapsingHeaderPhase.collapsed,
            child: ExcludeSemantics(
              excluding: phase != CollapsingHeaderPhase.collapsed,
              child: bar ?? const SizedBox.shrink(),
            ),
          ),
        ),
      ),
      RepaintBoundary(child: body),
    ];
    Widget layout({double? viewport}) => _CollapsingHeaderScope(
      controller: _controller,
      phase: phase,
      // The three children are built once per phase change. Animation
      // frames only hand the same instances back, so nothing below them
      // rebuilds while the header folds.
      child: AnimatedBuilder(
        animation: _frames,
        builder:
            (context, _) => _CollapsingHeaderRenderWidget(
              key: _layoutKey,
              open: _open.value,
              dock: _dock.value,
              viewport: viewport,
              minBodyHeight: widget.minBodyHeight,
              barHint:
                  widget.collapsedBar == null
                      ? 0
                      : CollapsingHeaderPolicy.barExtentHint,
              backgroundColor:
                  widget.backgroundColor ?? context.chessColors.background,
              children: children,
            ),
      ),
    );
    if (widget.minBodyHeight <= 0) return layout();
    return LayoutBuilder(
      builder:
          (context, constraints) => ScrollConfiguration(
            behavior: ScrollConfiguration.of(
              context,
            ).copyWith(scrollbars: false),
            child: SingleChildScrollView(
              controller: _page,
              physics: _PageScrollPhysics(() => !_listFolds),
              child: layout(viewport: constraints.maxHeight),
            ),
          ),
    );
  }
}

/// Lets the page scroll only while its list cannot fold the header.
class _PageScrollPhysics extends ClampingScrollPhysics {
  const _PageScrollPhysics(this.allowed, {super.parent});

  final bool Function() allowed;

  @override
  _PageScrollPhysics applyTo(ScrollPhysics? ancestor) =>
      _PageScrollPhysics(allowed, parent: buildParent(ancestor));

  @override
  bool shouldAcceptUserOffset(ScrollMetrics position) =>
      allowed() && super.shouldAcceptUserOffset(position);
}

class _CollapsingHeaderScope extends InheritedWidget {
  const _CollapsingHeaderScope({
    required this.controller,
    required this.phase,
    required super.child,
  });

  final CollapsingHeaderController controller;
  final CollapsingHeaderPhase phase;

  @override
  bool updateShouldNotify(_CollapsingHeaderScope oldWidget) =>
      controller != oldWidget.controller || phase != oldWidget.phase;
}

class _CollapsingHeaderRenderWidget extends MultiChildRenderObjectWidget {
  const _CollapsingHeaderRenderWidget({
    super.key,
    required this.open,
    required this.dock,
    required this.barHint,
    required this.viewport,
    required this.minBodyHeight,
    required this.backgroundColor,
    required super.children,
  }) : assert(children.length == 3);

  final double open;
  final double dock;
  final double barHint;
  final double? viewport;
  final double minBodyHeight;
  final Color backgroundColor;

  @override
  _RenderCollapsingHeader createRenderObject(BuildContext context) =>
      _RenderCollapsingHeader(
        open: open,
        dock: dock,
        barHint: barHint,
        viewport: viewport,
        minBodyHeight: minBodyHeight,
        backgroundColor: backgroundColor,
      );

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderCollapsingHeader renderObject,
  ) {
    renderObject
      ..open = open
      ..dock = dock
      ..barHint = barHint
      ..viewport = viewport
      ..minBodyHeight = minBodyHeight
      ..backgroundColor = backgroundColor;
  }
}

class _CollapsingHeaderParentData extends ContainerBoxParentData<RenderBox> {}

/// Lays the header at its natural height on top, the bar over its top edge
/// while folded, and the body below the part of the header that shows.
class _RenderCollapsingHeader extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _CollapsingHeaderParentData>,
        RenderBoxContainerDefaultsMixin<
          RenderBox,
          _CollapsingHeaderParentData
        > {
  _RenderCollapsingHeader({
    required double open,
    required double dock,
    required double barHint,
    required double? viewport,
    required double minBodyHeight,
    required Color backgroundColor,
  }) : _open = open,
       _dock = dock,
       _barHint = barHint,
       _viewport = viewport,
       _minBodyHeight = minBodyHeight,
       _backgroundColor = backgroundColor;

  double _open;
  set open(double value) {
    if (value == _open) return;
    final wasHeader = _headerPainted;
    final wasBar = _barPainted;
    _open = value;
    if (wasHeader != _headerPainted || wasBar != _barPainted) {
      markNeedsSemanticsUpdate();
    }
    // Cheap: the children keep their constraints, so only this box lays out
    // again. The body is laid out anew only when a fold starts or ends.
    markNeedsLayout();
  }

  double _dock;
  set dock(double value) {
    if (value == _dock) return;
    _dock = value;
    markNeedsLayout();
  }

  /// The bar's height before it was ever laid out (it is mounted only while
  /// folded), so the first fold already knows the room it will gain.
  double _barHint;
  set barHint(double value) {
    if (value == _barHint) return;
    _barHint = value;
  }

  /// The window onto the page when the page can scroll; null when this box
  /// fills its parent.
  double? _viewport;
  set viewport(double? value) {
    if (value == _viewport) return;
    if ((value == null) != (_viewport == null)) {
      markNeedsLayoutForSizedByParentChange();
    }
    _viewport = value;
    markNeedsLayout();
  }

  double _minBodyHeight;
  set minBodyHeight(double value) {
    if (value == _minBodyHeight) return;
    _minBodyHeight = value;
    markNeedsLayout();
  }

  double _lastBarHeight = 0;

  Color _backgroundColor;
  set backgroundColor(Color value) {
    if (value == _backgroundColor) return;
    _backgroundColor = value;
    markNeedsPaint();
  }

  double _headerHeight = 0;
  double _barHeight = 0;
  double _shown = 0;
  double _bodyTop = 0;
  double _bodyHeight = 0;

  /// Room the body gains when the header folds.
  double get foldRoom {
    final bar =
        _barHeight > 0
            ? _barHeight
            : _lastBarHeight > 0
            ? _lastBarHeight
            : _barHint;
    final room = _headerHeight - bar;
    return math.max(0, switch (_viewport) {
      final viewport? => math.min(room, viewport - bar - _minBodyHeight),
      null => room,
    });
  }

  bool get _docked => _dock >= 1;

  final _headerClip = LayerHandle<ClipRectLayer>();
  final _bodyClip = LayerHandle<ClipRectLayer>();
  final _barOpacity = LayerHandle<OpacityLayer>();

  RenderBox get _header => firstChild!;
  RenderBox get _bar => childAfter(firstChild!)!;
  RenderBox get _body => lastChild!;

  double get _t => _open.clamp(0.0, 1.0);

  /// The bar fades in over the last part of a fold, once the header's tab
  /// row has nearly reached the top.
  double get _barAlpha => (1 - _t / 0.35).clamp(0.0, 1.0);

  /// With a bar, the header slides up and out as if scrolled away, so its
  /// own tab row ends where the bar's appears. Without one (Home) it is
  /// clipped from the bottom while the list below follows it up.
  double get _headerTop =>
      _barHeight > 0 ? math.min(0.0, _shown - _headerHeight) : 0;

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _CollapsingHeaderParentData) {
      child.parentData = _CollapsingHeaderParentData();
    }
  }

  @override
  bool get sizedByParent => _viewport == null;

  @override
  Size computeDryLayout(covariant BoxConstraints constraints) =>
      Size(constraints.maxWidth, _viewport ?? constraints.maxHeight);

  @override
  void performLayout() {
    final width = constraints.maxWidth;
    _header.layout(BoxConstraints.tightFor(width: width), parentUsesSize: true);
    _bar.layout(BoxConstraints.tightFor(width: width), parentUsesSize: true);
    _headerHeight = _header.size.height;
    final t = _t;
    if (_viewport case final viewport?) {
      size = Size(
        width,
        _docked && t >= 1
            ? math.max(viewport, _headerHeight + _minBodyHeight)
            : viewport,
      );
    }
    _barHeight = math.min(_bar.size.height, size.height);
    if (_barHeight > 0) _lastBarHeight = _barHeight;
    _shown =
        _barHeight + (math.max(_headerHeight, _barHeight) - _barHeight) * t;
    if (_docked && t >= 1) {
      _bodyTop = math.min(_headerHeight, size.height);
      _bodyHeight = size.height - _bodyTop;
    } else {
      // Folding, folded or peeking: the body keeps the folded height and is
      // moved (docked) or left still (under a peek) by paint.
      _bodyHeight = math.max(0.0, size.height - _barHeight);
      final dock = _dock.clamp(0.0, 1.0);
      _bodyTop = _barHeight + (_shown - _barHeight) * dock;
    }
    _body.layout(BoxConstraints.tight(Size(width, _bodyHeight)));
    (_header.parentData! as _CollapsingHeaderParentData).offset = Offset(
      0,
      _headerTop,
    );
    (_body.parentData! as _CollapsingHeaderParentData).offset = Offset(
      0,
      _bodyTop,
    );
  }

  bool get _headerPainted => _t > 0;
  bool get _barPainted => _barAlpha > 0 && _barHeight > 0;

  @override
  void paint(PaintingContext context, Offset offset) {
    final body = _body;
    final bodyOffset = Offset(0, _bodyTop);
    if (_bodyTop + _bodyHeight > size.height + 0.01) {
      _bodyClip.layer = context.pushClipRect(
        needsCompositing,
        offset,
        Offset.zero & size,
        (context, offset) => context.paintChild(body, offset + bodyOffset),
        oldLayer: _bodyClip.layer,
      );
    } else {
      _bodyClip.layer = null;
      context.paintChild(body, offset + bodyOffset);
    }

    if (_headerPainted) {
      final visible = Offset.zero & Size(size.width, _shown);
      if (!_docked) {
        // A peek covers the list: give it an edge.
        final canvas = context.canvas;
        final edge = (offset & size).topLeft + Offset(0, _shown);
        canvas.drawRect(
          Rect.fromLTWH(edge.dx, edge.dy, size.width, 14),
          Paint()
            ..shader = const LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color(0x66000000), Color(0x00000000)],
            ).createShader(Rect.fromLTWH(edge.dx, edge.dy, size.width, 14)),
        );
      }
      _headerClip.layer = context.pushClipRect(
        needsCompositing,
        offset,
        visible,
        (context, offset) {
          context.canvas.drawRect(
            (offset & Size(size.width, _shown)),
            Paint()..color = _backgroundColor,
          );
          context.paintChild(_header, offset + Offset(0, _headerTop));
        },
        oldLayer: _headerClip.layer,
      );
    } else {
      _headerClip.layer = null;
    }

    if (_barPainted) {
      final alpha = _barAlpha;
      // Home's dock: a short slide down into place with the fade.
      final slide = Offset(0, -6 * (1 - alpha));
      _barOpacity.layer = context.pushOpacity(offset, (alpha * 255).round(), (
        context,
        offset,
      ) {
        context.canvas.drawRect(
          offset & Size(size.width, _barHeight),
          Paint()..color = _backgroundColor,
        );
        context.paintChild(_bar, offset + slide);
      }, oldLayer: _barOpacity.layer);
    } else {
      _barOpacity.layer = null;
    }
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) {
    if (_barPainted && _barAlpha >= 0.5 && position.dy < _barHeight) {
      return _bar.hitTest(result, position: position);
    }
    if (_headerPainted && _t >= 0.5 && position.dy < _shown) {
      return result.addWithPaintOffset(
        offset: Offset(0, _headerTop),
        position: position,
        hitTest:
            (result, transformed) =>
                _header.hitTest(result, position: transformed),
      );
    }
    if (position.dy >= _bodyTop) {
      return result.addWithPaintOffset(
        offset: Offset(0, _bodyTop),
        position: position,
        hitTest:
            (result, transformed) =>
                _body.hitTest(result, position: transformed),
      );
    }
    return false;
  }

  @override
  void applyPaintTransform(RenderBox child, Matrix4 transform) {
    final data = child.parentData! as _CollapsingHeaderParentData;
    transform.translateByDouble(data.offset.dx, data.offset.dy, 0, 1);
  }

  @override
  Rect? describeApproximatePaintClip(RenderObject child) {
    if (child == _header && _headerPainted) {
      // In the header's own coordinates.
      return Rect.fromLTWH(0, -_headerTop, size.width, _shown);
    }
    if (child == _body) return Offset.zero & size;
    return null;
  }

  @override
  void visitChildrenForSemantics(RenderObjectVisitor visitor) {
    if (_headerPainted) visitor(_header);
    if (_barPainted) visitor(_bar);
    visitor(_body);
  }

  @override
  void dispose() {
    _headerClip.layer = null;
    _bodyClip.layer = null;
    _barOpacity.layer = null;
    super.dispose();
  }
}
