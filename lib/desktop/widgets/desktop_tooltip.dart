import 'package:chessever/theme/app_theme.dart';
import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:forui/forui.dart';

/// Hover/long-press tooltip for desktop chrome.
///
/// Per `docs/agents/desktop-ui.md`, desktop chrome (sidebar, dialogs, dropdowns, tooltips)
/// must use forui — not Material. Material's `Tooltip` was rebuilt on top of
/// the new internal `RawTooltip` in Flutter 3.41.9 and asserts on
/// `SingleTickerProviderStateMixin` when widgets are reparented during tab
/// switches. Routing chrome tooltips through `FTooltip` sidesteps that and
/// keeps us aligned with the documented UI direction.
///
/// An empty [message] renders [child] alone (mirrors the prior call sites
/// that suppressed the tooltip when the sidebar was expanded).
///
/// Hover and focus are handled here, not by `FTooltip`. `FTooltip` wraps its
/// child in a focusable `Focus` of its own, so every tooltipped button took
/// two Tab presses: one for the invisible tooltip node, one for the button.
/// Here the tooltip is a Tab stop only when nothing inside [child] can take
/// focus: a button or field gets one stop, and a hint on a plain icon (a
/// lock, an info mark) stays reachable from the keyboard. Either way the tip
/// opens when focus arrives from the keyboard, and a mouse click that
/// focuses a button does not open it.
class DesktopTooltip extends StatefulWidget {
  const DesktopTooltip({
    super.key,
    required this.message,
    required this.child,
    this.content,
    this.hoverEnterDuration = const Duration(milliseconds: 350),
    this.tipAnchor = Alignment.bottomCenter,
    this.childAnchor = Alignment.topCenter,
    this.controller,
    this.hover = true,
    this.maxWidth = double.infinity,
  });

  final String message;

  /// Optional rich replacement for the plain message, built only while open.
  final Widget? content;
  final Widget child;
  final Duration hoverEnterDuration;
  final AlignmentGeometry tipAnchor;
  final AlignmentGeometry childAnchor;

  /// Opens the tip on hover and on keyboard focus. False leaves the tip to
  /// [controller] alone.
  final bool hover;
  final double maxWidth;

  /// Opens and closes the tip from outside. Owned (and disposed) by the
  /// caller.
  final FTooltipController? controller;

  @override
  State<DesktopTooltip> createState() => _DesktopTooltipState();
}

class _DesktopTooltipState extends State<DesktopTooltip>
    with TickerProviderStateMixin {
  FTooltipController? _ownController;

  /// The pending show after [DesktopTooltip.hoverEnterDuration]. A timer,
  /// not a delayed future, so leaving or unmounting cancels it outright.
  Timer? _enterTimer;

  /// Listens for focus anywhere inside the child.
  final FocusNode _focusNode = FocusNode(debugLabel: 'DesktopTooltip');

  /// True while [DesktopTooltip.child] holds nothing focusable, so the
  /// tooltip itself is the Tab stop. Settled after each layout.
  bool _selfFocusable = false;
  bool _checkScheduled = false;

  void _scheduleFocusableCheck() {
    if (_checkScheduled) return;
    _checkScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _checkScheduled = false;
      if (!mounted) return;
      final holdsStop = _focusNode.descendants.any(
        (node) => node.canRequestFocus && !node.skipTraversal,
      );
      if (holdsStop == !_selfFocusable) return;
      setState(() => _selfFocusable = !holdsStop);
    });
  }

  FTooltipController get _controller =>
      widget.controller ?? (_ownController ??= FTooltipController(vsync: this));

  @override
  void didUpdateWidget(covariant DesktopTooltip old) {
    super.didUpdateWidget(old);
    if (widget.controller != null && _ownController != null) {
      _ownController!.dispose();
      _ownController = null;
    }
  }

  @override
  void dispose() {
    _enterTimer?.cancel();
    _focusNode.dispose();
    _ownController?.dispose();
    super.dispose();
  }

  void _enter() {
    _enterTimer?.cancel();
    _enterTimer = Timer(widget.hoverEnterDuration, () {
      _enterTimer = null;
      if (!mounted) return;
      final controller = _controller;
      if (!controller.disposed) unawaited(controller.show());
    });
  }

  void _exit() {
    _enterTimer?.cancel();
    _enterTimer = null;
    final controller = _controller;
    if (!controller.disposed &&
        controller.status != AnimationStatus.dismissed) {
      unawaited(controller.hide());
    }
  }

  void _onFocusChange(bool focused) {
    if (!focused) {
      _exit();
    } else if (FocusManager.instance.highlightMode ==
        FocusHighlightMode.traditional) {
      _enter();
    }
  }

  /// Escape closes an open tip. When no tip is open the key is left alone,
  /// so it still reaches a dialog or the shell above.
  KeyEventResult _onKey(FocusNode _, KeyEvent event) {
    if (event is! KeyDownEvent ||
        event.logicalKey != LogicalKeyboardKey.escape) {
      return KeyEventResult.ignored;
    }
    final controller = _controller;
    if (controller.disposed || controller.status == AnimationStatus.dismissed) {
      return KeyEventResult.ignored;
    }
    _exit();
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    if (widget.message.isEmpty) return widget.child;
    var child = widget.child;
    if (widget.hover) {
      _scheduleFocusableCheck();
      child = MouseRegion(
        onEnter: (_) => _enter(),
        onExit: (_) => _exit(),
        // A Listener, not a GestureDetector: it must not join the gesture
        // arena the child's own tap recognizer is in.
        child: Listener(
          onPointerDown: (_) => _exit(),
          child: Focus(
            focusNode: _focusNode,
            canRequestFocus: _selfFocusable,
            skipTraversal: !_selfFocusable,
            includeSemantics: _selfFocusable,
            onFocusChange: _onFocusChange,
            onKeyEvent: _onKey,
            child: child,
          ),
        ),
      );
    }
    final tooltip = FTooltip(
      controller: _controller,
      hoverEnterDuration: widget.hoverEnterDuration,
      tipAnchor: widget.tipAnchor,
      childAnchor: widget.childAnchor,
      // Desktop chrome is mouse-driven, and FTooltip's long-press support
      // wraps the child in an ancestor `GestureDetector(onLongPressStart:)`.
      // That recognizer shares the gesture arena with the button's own tap
      // recognizer and wins outright once the press passes
      // `kLongPressTimeout` (500ms), so a slow click on any tooltipped
      // control is swallowed and the button looks dead. Hover already covers
      // the desktop affordance, so drop the long-press path entirely.
      longPress: false,
      // Hover and focus are wired above, without FTooltip's focusable node.
      hover: false,
      tipBuilder:
          (_, _) => ConstrainedBox(
            constraints: BoxConstraints(maxWidth: widget.maxWidth),
            child: widget.content ?? Text(widget.message),
          ),
      child: child,
    );
    // DesktopApp already provides FTheme at the shell root; avoid wrapping
    // every single tooltip control in a redundant FTheme subtree while keeping
    // standalone widget tests (bare MaterialApp) working.
    if (context.findAncestorWidgetOfExactType<FTheme>() != null) {
      return tooltip;
    }
    return FTheme(data: context.chessColors.forui, child: tooltip);
  }
}
