import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:chessever/desktop/shell/compact_web_layout.dart';
import 'package:chessever/desktop/widgets/desktop_keyboard_action.dart';
import 'package:chessever/desktop/widgets/desktop_toolbar_metrics.dart';
import 'package:chessever/theme/app_theme.dart';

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

  /// Runs after clearing both the input and upstream search query.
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

  void _clear() {
    _focusNode.requestFocus();
    widget.controller.clear();
    widget.onChanged('');
    widget.onClear?.call();
    if (mounted) setState(() {});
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
      child: Container(
        height: desktopToolbarControlHeight,
        padding: EdgeInsets.only(left: 12, right: hasText ? 6 : 12),
        decoration: BoxDecoration(
          color: widget.fillColor ?? context.chessColors.panel,
          borderRadius: BorderRadius.circular(desktopToolbarControlRadius),
          border: Border.all(color: context.chessColors.divider),
        ),
        // Paint focus immediately over a fixed border. Keeping the decoration
        // mounted preserves the editable, selection, focus and caret position.
        foregroundDecoration: BoxDecoration(
          borderRadius: BorderRadius.circular(desktopToolbarControlRadius),
          border: Border.all(
            color: _focused ? context.chessColors.accent : Colors.transparent,
            width: 1.5,
          ),
        ),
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
                        _clear();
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
              DesktopKeyboardAction(
                label: 'Clear search field',
                focusRingRadius: 6,
                onPress: _clear,
                child: SizedBox.square(
                  dimension: 28,
                  child: Icon(
                    Icons.close_rounded,
                    size: 16,
                    color: context.chessColors.secondary,
                  ),
                ),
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
