import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:forui/forui.dart';

import 'package:chessever/desktop/widgets/cursor_mode.dart';
import 'package:chessever/desktop/widgets/deferred_pointer_state.dart';
import 'package:chessever/desktop/widgets/desktop_scroll_controller.dart'
    show scrollHoverSuppressed;
import 'package:chessever/theme/app_theme.dart';

/// The pieces a Library catalog list is made of: the column header strip,
/// the section label, the row frame and the muted cell. Library Home lists
/// databases with them; Collections lists published collections with the
/// same ones, so the two lists read as one family.

/// Text style of a catalog column header ("NAME", "GAMES").
TextStyle kLibraryCatalogHeaderStyle(BuildContext context) => TextStyle(
  color: context.chessColors.muted,
  fontSize: 10.5,
  fontWeight: FontWeight.w700,
  letterSpacing: 0.25,
);

/// Height of one catalog row.
const double kLibraryCatalogRowHeight = 42;

/// Width of the accent bar a selected row carries on its left edge. A row's
/// cells start this far right of the header strip's, so a header that lines
/// its labels up with the cells insets itself by it.
const double kLibraryCatalogRowBarWidth = 2;

/// The strip that carries a catalog's column headers.
class LibraryCatalogHeaderStrip extends StatelessWidget {
  const LibraryCatalogHeaderStrip({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 29,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(
        color: context.chessColors.hover.withValues(alpha: 0.52),
        border: Border(bottom: BorderSide(color: context.chessColors.divider)),
      ),
      child: child,
    );
  }
}

/// A quiet band naming the run of rows under it.
class LibraryCatalogSectionLabel extends StatelessWidget {
  const LibraryCatalogSectionLabel({
    super.key,
    required this.label,
    this.expanded,
    this.onToggle,
  });

  final String label;
  final bool? expanded;
  final VoidCallback? onToggle;

  @override
  Widget build(BuildContext context) {
    final headerFill =
        context.chessColors.isLight
            ? context.chessColors.hover
            : kBlackColor.withValues(alpha: 0.34);
    final text = Text(
      label,
      style: TextStyle(
        color: context.chessColors.subduedText(darkAlpha: 0.52),
        fontSize: 10.5,
        fontWeight: FontWeight.w700,
        letterSpacing: 0.2,
      ),
    );
    final toggle = onToggle;
    if (toggle == null) {
      return Container(
        height: 25,
        alignment: Alignment.centerLeft,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        color: headerFill,
        child: text,
      );
    }
    return ColoredBox(
      color: headerFill,
      child: FTheme(
        data: context.chessColors.forui,
        child: Semantics(
          button: true,
          expanded: expanded,
          label: '$label section',
          onTap: toggle,
          child: FButton.raw(
            onPress: toggle,
            style: FButtonStyle.ghost(
              (style) => style.copyWith(
                decoration: FWidgetStateMap({
                  WidgetState.focused: BoxDecoration(
                    color: context.chessColors.hover,
                    border: Border(
                      left: BorderSide(color: context.chessColors.accent),
                    ),
                  ),
                  WidgetState.hovered | WidgetState.pressed: BoxDecoration(
                    color: context.chessColors.hover,
                  ),
                  WidgetState.any: const BoxDecoration(
                    color: Colors.transparent,
                  ),
                }),
              ),
            ),
            child: SizedBox(
              height: 25,
              width: double.infinity,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Row(
                  children: [
                    Icon(
                      expanded == false
                          ? Icons.chevron_right_rounded
                          : Icons.expand_more_rounded,
                      size: 14,
                      color: context.chessColors.secondary,
                    ),
                    const SizedBox(width: 3),
                    text,
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A secondary value in a catalog row (a count, a source, a date).
class LibraryCatalogMutedCell extends StatelessWidget {
  const LibraryCatalogMutedCell(this.value, {super.key, this.textAlign});

  final String value;
  final TextAlign? textAlign;

  @override
  Widget build(BuildContext context) {
    return Text(
      value,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      textAlign: textAlign,
      style: TextStyle(
        color: context.chessColors.metadata,
        fontSize: 11.5,
        fontWeight: FontWeight.w600,
        fontFeatures: [FontFeature.tabularFigures()],
      ),
    );
  }
}

/// The title of a catalog row.
TextStyle libraryCatalogTitleStyle(
  BuildContext context, {
  required bool selected,
}) => TextStyle(
  color: selected ? context.chessColors.accent : context.chessColors.foreground,
  fontSize: 12.5,
  fontWeight: FontWeight.w700,
);

/// One row of a catalog list: a click selects it, a double click or Enter
/// opens it, a right click selects it and asks for its menu. The selected row
/// carries the accent bar on its left edge and a tint; a hovered one lifts a
/// step. [builder] lays out the row's cells and is told whether the pointer
/// is over the row.
class LibraryCatalogRowFrame extends StatefulWidget {
  const LibraryCatalogRowFrame({
    super.key,
    required this.selected,
    required this.semanticsLabel,
    required this.onSelect,
    required this.onOpen,
    required this.builder,
    this.onContextMenu,
    this.expanded,
    this.onToggleExpanded,
    this.onSetExpanded,
    this.height = kLibraryCatalogRowHeight,
    this.focusDebugLabel = 'library-catalog-row',
    this.openOnTap = false,
  });

  final bool selected;
  final String semanticsLabel;
  final VoidCallback onSelect;
  final VoidCallback onOpen;
  final ValueChanged<Offset>? onContextMenu;
  final bool? expanded;
  final VoidCallback? onToggleExpanded;
  final ValueChanged<bool>? onSetExpanded;
  final Widget Function(BuildContext context, bool hovered) builder;
  final double height;
  final String focusDebugLabel;
  final bool openOnTap;

  @override
  State<LibraryCatalogRowFrame> createState() => _LibraryCatalogRowFrameState();
}

class _LibraryCatalogRowFrameState extends State<LibraryCatalogRowFrame>
    with DeferredPointerStateMixin<LibraryCatalogRowFrame> {
  late final FocusNode _focusNode = FocusNode(
    debugLabel: widget.focusDebugLabel,
  );
  bool _hovered = false;

  @override
  void dispose() {
    _focusNode.dispose();
    super.dispose();
  }

  void _select() {
    _focusNode.requestFocus();
    widget.onSelect();
  }

  void _open() {
    _focusNode.requestFocus();
    widget.onOpen();
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: widget.selected,
      expanded: widget.expanded,
      label: widget.semanticsLabel,
      child: Focus(
        focusNode: _focusNode,
        canRequestFocus: true,
        onKeyEvent: (_, event) {
          if (event is! KeyDownEvent) return KeyEventResult.ignored;
          if (event.logicalKey == LogicalKeyboardKey.enter ||
              event.logicalKey == LogicalKeyboardKey.numpadEnter) {
            _open();
            return KeyEventResult.handled;
          }
          if (widget.onToggleExpanded != null &&
              event.logicalKey == LogicalKeyboardKey.space) {
            widget.onToggleExpanded!();
            return KeyEventResult.handled;
          }
          if (widget.onSetExpanded != null &&
              (event.logicalKey == LogicalKeyboardKey.arrowRight ||
                  event.logicalKey == LogicalKeyboardKey.arrowLeft)) {
            widget.onSetExpanded!(
              event.logicalKey == LogicalKeyboardKey.arrowRight,
            );
            return KeyEventResult.handled;
          }
          return KeyEventResult.ignored;
        },
        child: ClickCursor(
          child: MouseRegion(
            onEnter: (_) {
              if (!scrollHoverSuppressed && !_hovered) {
                setStateAfterPointerEvent(() => _hovered = true);
              }
            },
            onHover: (_) {
              if (!scrollHoverSuppressed && !_hovered) {
                setStateAfterPointerEvent(() => _hovered = true);
              }
            },
            onExit: (_) {
              if (_hovered) setStateAfterPointerEvent(() => _hovered = false);
            },
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap:
                  widget.openOnTap
                      ? _open
                      : () {
                        _select();
                        widget.onToggleExpanded?.call();
                      },
              onDoubleTap: widget.openOnTap ? null : _open,
              onLongPressStart:
                  !widget.openOnTap || widget.onContextMenu == null
                      ? null
                      : (details) {
                        _select();
                        widget.onContextMenu!(details.globalPosition);
                      },
              onSecondaryTapUp:
                  widget.onContextMenu == null
                      ? null
                      : (details) {
                        _select();
                        widget.onContextMenu!(details.globalPosition);
                      },
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 100),
                curve: Curves.easeOutCubic,
                height: widget.height,
                padding: const EdgeInsets.symmetric(horizontal: 10),
                decoration: BoxDecoration(
                  color:
                      widget.selected
                          ? context.chessColors.accent.withValues(alpha: 0.075)
                          : (_hovered
                              ? context.chessColors.hover.withValues(
                                alpha: 0.72,
                              )
                              : Colors.transparent),
                  border: Border(
                    left: BorderSide(
                      color:
                          widget.selected
                              ? context.chessColors.accent
                              : Colors.transparent,
                      width: kLibraryCatalogRowBarWidth,
                    ),
                    bottom: BorderSide(
                      color: context.chessColors.divider.withValues(
                        alpha: 0.72,
                      ),
                    ),
                  ),
                ),
                child: widget.builder(context, _hovered),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
