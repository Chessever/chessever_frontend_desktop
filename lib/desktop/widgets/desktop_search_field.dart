import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:motor/motor.dart';

import 'package:chessever/desktop/shell/compact_web_layout.dart';
import 'package:chessever/desktop/widgets/cursor_mode.dart';
import 'package:chessever/desktop/widgets/deferred_pointer_state.dart';
import 'package:chessever/desktop/widgets/spring_tokens.dart';
import 'package:chessever/desktop/widgets/desktop_toolbar_metrics.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:chessever/desktop/widgets/motion_translate.dart';

/// Desktop search field — square edges, dark chrome, ⌘+F-friendly. Used inside
/// pane chrome (Tournaments, Library, Calendar, Favorites, Countrymen) so each
/// pane has consistent search affordance without each one re-implementing the
/// same Container + TextField scaffolding.
class DesktopSearchField extends StatefulWidget {
  const DesktopSearchField({
    super.key,
    required this.controller,
    required this.onChanged,
    this.hintText = 'Search…',
    this.autofocus = false,
    this.fillColor,
    this.hintColor,
    this.trailing,
    this.onClear,
    this.maxWidth,
    this.focusNode,
    this.onEditingComplete,
    this.onDismissEmpty,
    this.inputFormatters,
  });

  final TextEditingController controller;
  final ValueChanged<String> onChanged;
  final String hintText;
  final bool autofocus;
  final Color? fillColor;
  final Color? hintColor;
  final Widget? trailing;

  /// If provided, a clear (×) button is shown when text is non-empty. The
  /// callback is responsible for clearing both the controller text and any
  /// upstream search-query state.
  final VoidCallback? onClear;

  /// The widest the field gets. Null: [DesktopButtonMetrics.searchFieldWidth]
  /// on desktop, so a search never stretches across a wide pane (in a wider
  /// slot it sits on the start edge and the rest stays empty), and the whole
  /// width on a phone. Pass `double.infinity` for a field that must fill its
  /// slot.
  final double? maxWidth;

  /// Optional external focus node. When supplied, the field defers ownership
  /// to the caller (used by surfaces that need to drive popovers off focus
  /// changes). Otherwise the field allocates and owns one internally.
  final FocusNode? focusNode;
  final VoidCallback? onEditingComplete;
  final VoidCallback? onDismissEmpty;

  /// Limits what can be typed (a length cap the query also applies).
  final List<TextInputFormatter>? inputFormatters;

  @override
  State<DesktopSearchField> createState() => _DesktopSearchFieldState();
}

class _DesktopSearchFieldState extends State<DesktopSearchField> {
  bool _focused = false;
  FocusNode? _ownedFocusNode;

  FocusNode get _focusNode =>
      widget.focusNode ?? (_ownedFocusNode ??= FocusNode());

  @override
  void initState() {
    super.initState();
    _focusNode.addListener(_handleFocusChange);
  }

  @override
  void didUpdateWidget(covariant DesktopSearchField old) {
    super.didUpdateWidget(old);
    if (old.focusNode != widget.focusNode) {
      // Swap listener targets; only dispose the node we own.
      (old.focusNode ?? _ownedFocusNode)?.removeListener(_handleFocusChange);
      _focusNode.addListener(_handleFocusChange);
    }
  }

  @override
  void dispose() {
    _focusNode.removeListener(_handleFocusChange);
    _ownedFocusNode?.dispose();
    super.dispose();
  }

  void _handleFocusChange() {
    if (!mounted) return;
    setState(() => _focused = _focusNode.hasFocus);
  }

  @override
  Widget build(BuildContext context) {
    final hintColor = widget.hintColor ?? context.chessColors.metadata;
    final hasText = widget.controller.text.isNotEmpty;
    final maxWidth =
        widget.maxWidth ??
        (isCompactWebLayout(context)
            ? double.infinity
            : DesktopButtonMetrics.searchFieldWidth);
    final field = ConstrainedBox(
      constraints: BoxConstraints(maxWidth: maxWidth),
      // Spring-eased focus glow: when the user enters the field a soft
      // primary-tinted halo blooms around the border, then settles. Done
      // with motor's spring rather than a duration tween so the glow
      // responds to rapid tab-jumps without timing artifacts.
      child: SingleMotionBuilder(
        value: _focused ? 1.0 : 0.0,
        motion: DesktopMotion.layout,
        builder: (context, t, child) {
          return Container(
            height: desktopToolbarControlHeight,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(
              color: widget.fillColor ?? context.chessColors.panel,
              borderRadius: BorderRadius.circular(desktopToolbarControlRadius),
              // Layout border stays 1 px so the icon, text and caret never
              // shift while the focus spring runs; the extra 0.2 px of
              // focused weight is painted over it below without insetting
              // the content.
              border: Border.all(
                color:
                    Color.lerp(
                      context.chessColors.divider,
                      context.chessColors.accent,
                      t,
                    )!,
              ),
              boxShadow:
                  t > 0.02
                      ? [
                        BoxShadow(
                          color: context.chessColors.accent.withValues(
                            alpha: 0.18 * t,
                          ),
                          blurRadius: 12 * t,
                        ),
                      ]
                      : null,
            ),
            // Always non-null: toggling it would insert a DecoratedBox above
            // the child and remount the TextField mid-focus.
            foregroundDecoration: BoxDecoration(
              borderRadius: BorderRadius.circular(desktopToolbarControlRadius),
              border: Border.all(
                color:
                    t > 0.02
                        ? Color.lerp(
                          context.chessColors.divider,
                          context.chessColors.accent,
                          t,
                        )!
                        : Colors.transparent,
                width: 1 + 0.2 * t,
              ),
            ),
            child: child,
          );
        },
        child: Row(
          children: [
            Icon(Icons.search, size: 16, color: hintColor),
            const SizedBox(width: 10),
            Expanded(
              child: Shortcuts(
                shortcuts: const <ShortcutActivator, Intent>{
                  // Don't let Cmd+W / Cmd+T / Cmd+B etc. bubble while typing —
                  // matches what most apps do for inputs.
                  SingleActivator(LogicalKeyboardKey.escape): DismissIntent(),
                },
                child: Actions(
                  actions: <Type, Action<Intent>>{
                    DismissIntent: CallbackAction<DismissIntent>(
                      onInvoke: (_) {
                        if (widget.controller.text.isEmpty) {
                          widget.onDismissEmpty?.call();
                          return null;
                        }
                        widget.controller.clear();
                        widget.onChanged('');
                        widget.onClear?.call();
                        return null;
                      },
                    ),
                  },
                  child: Material(
                    type: MaterialType.transparency,
                    child: TextField(
                      controller: widget.controller,
                      focusNode: _focusNode,
                      autofocus: widget.autofocus,
                      onEditingComplete: widget.onEditingComplete,
                      inputFormatters: widget.inputFormatters,
                      onChanged: (v) {
                        widget.onChanged(v);
                        // Keep clear button in sync with text changes.
                        setState(() {});
                      },
                      cursorColor: context.chessColors.accent,
                      style: TextStyle(
                        color: context.chessColors.foreground,
                        fontSize: 13,
                      ),
                      decoration: InputDecoration(
                        isCollapsed: true,
                        border: InputBorder.none,
                        hintText: widget.hintText,
                        hintStyle: TextStyle(color: hintColor, fontSize: 13),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            if (hasText)
              _ClearButton(
                onTap: () {
                  widget.controller.clear();
                  widget.onChanged('');
                  widget.onClear?.call();
                  setState(() {});
                },
              ),
            if (widget.trailing != null) ...[
              const SizedBox(width: 6),
              widget.trailing!,
            ],
          ],
        ),
      ),
    );
    // In a slot wider than the field it keeps its width on the start edge
    // (the rest of the slot stays empty); elsewhere it is as wide as it may.
    return maxWidth.isFinite
        ? Align(
          alignment: AlignmentDirectional.centerStart,
          widthFactor: 1,
          heightFactor: 1,
          child: field,
        )
        : field;
  }
}

class _ClearButton extends StatefulWidget {
  const _ClearButton({required this.onTap});
  final VoidCallback onTap;

  @override
  State<_ClearButton> createState() => _ClearButtonState();
}

class _ClearButtonState extends State<_ClearButton>
    with DeferredPointerStateMixin<_ClearButton> {
  bool _hovered = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    return ClickCursor(
      child: MouseRegion(
        onEnter: (_) => setStateAfterPointerEvent(() => _hovered = true),
        onExit:
            (_) => setStateAfterPointerEvent(() {
              _hovered = false;
              _pressed = false;
            }),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          onTapDown: (_) => setStateAfterPointerEvent(() => _pressed = true),
          onTapUp: (_) => setStateAfterPointerEvent(() => _pressed = false),
          onTapCancel: () => setStateAfterPointerEvent(() => _pressed = false),
          child: SingleMotionBuilder(
            value: _pressed ? 0.97 : (_hovered ? 1.02 : 1.0),
            motion: _pressed ? DesktopMotion.tap : DesktopMotion.hover,
            builder:
                (context, scale, child) =>
                    MotionScale(scale: scale, child: child),
            // Fill and glyph colour ride one hover spring so they ease with
            // the scale instead of snapping beside it.
            child: SingleMotionBuilder(
              value: _hovered ? 1.0 : 0.0,
              motion: DesktopMotion.hover,
              builder: (context, h, _) {
                final t = h.clamp(0.0, 1.0);
                return Container(
                  width: 18,
                  height: 18,
                  decoration: BoxDecoration(
                    color: Color.lerp(
                      Colors.transparent,
                      context.chessColors.hover,
                      t,
                    ),
                    borderRadius: BorderRadius.circular(9),
                  ),
                  alignment: Alignment.center,
                  child: Icon(
                    Icons.close_rounded,
                    size: 12,
                    color: Color.lerp(
                      context.chessColors.muted,
                      context.chessColors.foreground,
                      t,
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}
