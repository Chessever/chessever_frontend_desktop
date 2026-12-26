import 'package:flutter/material.dart';
import 'package:motor/motor.dart';

import 'package:chessever/desktop/widgets/desktop_tooltip.dart';
import 'package:chessever/desktop/widgets/spring_tokens.dart';
import 'package:chessever/theme/app_theme.dart';

/// Height of every [DesktopSelectorSegment].
const double kDesktopSelectorSegmentHeight = 32;

/// One choice in a row of mutually exclusive choices: a player's sources, a
/// date range, a time control. Follows the sidebar button vocabulary:
/// rounded 8, a thin resting border, a fill that fades in on hover, and the
/// primary tint when selected. Nothing moves; only colour changes, and every
/// state is drawn at rest on the first frame.
///
/// The [leading] mark is drawn bare, with no tile behind it, in a 16px box
/// so marks of different shapes sit at one size. The label keeps one weight
/// in every state, so selecting a choice never changes its width and shifts
/// its neighbours. A label wider than [maxLabelWidth] is cut at its end.
class DesktopSelectorSegment extends StatefulWidget {
  const DesktopSelectorSegment({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    this.leading,
    this.tooltip,
    this.semanticLabel,
    this.maxLabelWidth = 200,
    this.outlined = true,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final Widget? leading;

  /// Shown on hover and keyboard focus. Null shows none.
  final String? tooltip;

  /// What a screen reader hears; defaults to [tooltip], then [label].
  final String? semanticLabel;
  final double maxLabelWidth;

  /// False draws no border at rest or when selected, only a fill, for a
  /// quiet choice beside other controls. Keyboard focus is still outlined.
  final bool outlined;

  @override
  State<DesktopSelectorSegment> createState() => _DesktopSelectorSegmentState();
}

class _DesktopSelectorSegmentState extends State<DesktopSelectorSegment> {
  bool _hovered = false;
  bool _focused = false;
  final FocusNode _focusNode = FocusNode(debugLabel: 'DesktopSelectorSegment');

  @override
  void dispose() {
    _focusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    Widget segment = FocusableActionDetector(
      focusNode: _focusNode,
      mouseCursor: SystemMouseCursors.click,
      onShowHoverHighlight: (value) => setState(() => _hovered = value),
      onShowFocusHighlight: (value) => setState(() => _focused = value),
      // Only activation is claimed, so shell shortcuts (global search
      // included) still reach the shell from a focused segment.
      actions: <Type, Action<Intent>>{
        ActivateIntent: CallbackAction<ActivateIntent>(
          onInvoke: (_) {
            widget.onTap();
            return null;
          },
        ),
      },
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        // The tap is declared on the semantics node below.
        excludeFromSemantics: true,
        onTap: widget.onTap,
        child: ExcludeSemantics(
          child: SingleMotionBuilder(
            value: _hovered || _focused ? 1.0 : 0.0,
            motion: DesktopMotion.hover,
            builder:
                (context, hover, _) => TweenAnimationBuilder<double>(
                  tween: Tween<double>(end: widget.selected ? 1 : 0),
                  duration: const Duration(milliseconds: 140),
                  curve: Curves.easeOutCubic,
                  builder:
                      (context, selected, _) => _paint(
                        hover: hover.clamp(0.0, 1.0),
                        selected: selected,
                      ),
                ),
          ),
        ),
      ),
    );
    final tooltip = widget.tooltip;
    if (tooltip != null && tooltip.isNotEmpty) {
      segment = DesktopTooltip(message: tooltip, child: segment);
    }
    // One node per choice: its label, its state and its tap. The drawn
    // label is excluded above so it is not read twice.
    return Semantics(
      container: true,
      button: true,
      enabled: true,
      selected: widget.selected,
      inMutuallyExclusiveGroup: true,
      focusable: true,
      focused: _focused,
      label: widget.semanticLabel ?? tooltip ?? widget.label,
      onTap: widget.onTap,
      onFocus: _focusNode.requestFocus,
      child: segment,
    );
  }

  Widget _paint({required double hover, required double selected}) {
    final restingFill =
        Color.lerp(
          context.chessColors.hover.withValues(alpha: 0),
          context.chessColors.hover,
          hover,
        )!;
    final selectedFill = context.chessColors.accent.withValues(
      alpha: 0.10 + 0.06 * hover,
    );
    final restingBorder =
        Color.lerp(
          context.chessColors.divider,
          context.chessColors.foreground.withValues(alpha: 0.14),
          hover,
        )!;
    final selectedBorder = context.chessColors.accent.withValues(alpha: 0.35);
    final focusBorder = context.chessColors.accent.withValues(alpha: 0.75);
    final labelColor =
        Color.lerp(
          Color.lerp(
            context.chessColors.secondary,
            context.chessColors.foreground,
            hover,
          )!,
          context.chessColors.foreground,
          selected,
        )!;
    final leading = widget.leading;
    return Container(
      height: kDesktopSelectorSegmentHeight,
      padding: EdgeInsets.only(left: leading == null ? 12 : 9, right: 12),
      decoration: BoxDecoration(
        color: Color.lerp(restingFill, selectedFill, selected),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color:
              _focused
                  ? focusBorder
                  : widget.outlined
                  ? Color.lerp(restingBorder, selectedBorder, selected)!
                  : Colors.transparent,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          if (leading != null) ...[
            SizedBox.square(dimension: 16, child: Center(child: leading)),
            const SizedBox(width: 8),
          ],
          // Flexible as well as capped: in a pane narrower than one segment
          // the label is cut to fit rather than overflowing the row.
          Flexible(
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: widget.maxLabelWidth),
              child: Text(
                widget.label,
                maxLines: 1,
                softWrap: false,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: labelColor,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  height: 1.0,
                  leadingDistribution: TextLeadingDistribution.even,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
