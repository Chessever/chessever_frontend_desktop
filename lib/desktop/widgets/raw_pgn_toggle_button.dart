import 'package:flutter/material.dart';
import 'package:motor/motor.dart';

import 'package:chessever/desktop/widgets/cursor_mode.dart';
import 'package:chessever/desktop/widgets/desktop_tooltip.dart';
import 'package:chessever/desktop/widgets/motion_translate.dart';
import 'package:chessever/desktop/widgets/spring_tokens.dart';
import 'package:chessever/theme/app_theme.dart';

/// The notation header's quick switch for raw PGN mode: one tap shows the
/// mainline alone, another brings variations, comments and annotations
/// back. It flips the reader's account setting, the same one as Settings.
///
/// It sits beside the layout toggle and follows the header icon buttons
/// (`DesktopHeaderIconButton`): unboxed ink at rest, so it reads as a quiet
/// label among them, and an accent-tinted chip while raw PGN mode is on, so
/// the state is never in doubt. [compact] drops the word for narrow panes.
class RawPgnToggleButton extends StatefulWidget {
  const RawPgnToggleButton({
    super.key,
    required this.active,
    required this.onPress,
    this.shortcutLabel,
    this.compact = false,
  });

  /// Raw PGN mode is on.
  final bool active;
  final VoidCallback onPress;

  /// The bound key ("R"), shown in the tooltip.
  final String? shortcutLabel;
  final bool compact;

  static const String label = 'Raw PGN';

  /// The tooltip for [active], with its shortcut when it has one.
  static String tooltipFor({required bool active, String? shortcutLabel}) {
    final text =
        active
            ? 'Raw PGN is on: mainline only. Show variations, comments and '
                'annotations'
            : 'Raw PGN: show mainline moves only, without variations, '
                'comments or annotations';
    return shortcutLabel == null || shortcutLabel.isEmpty
        ? text
        : '$text ($shortcutLabel)';
  }

  @override
  State<RawPgnToggleButton> createState() => _RawPgnToggleButtonState();
}

class _RawPgnToggleButtonState extends State<RawPgnToggleButton> {
  bool _hovered = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final colors = context.chessColors;
    final active = widget.active;
    final foreground =
        active
            ? colors.accent
            : _hovered
            ? colors.foreground
            : colors.secondary;
    final background =
        active
            ? colors.accent.withValues(alpha: _hovered ? 0.20 : 0.12)
            : _hovered
            ? colors.hover
            : Colors.transparent;
    final border =
        active
            ? colors.accent.withValues(alpha: _hovered ? 0.52 : 0.36)
            : Colors.transparent;
    final message = RawPgnToggleButton.tooltipFor(
      active: active,
      shortcutLabel: widget.shortcutLabel,
    );
    return DesktopTooltip(
      message: message,
      child: Semantics(
        button: true,
        toggled: active,
        label: RawPgnToggleButton.label,
        child: ClickCursor(
          child: MouseRegion(
            onEnter: (_) => setState(() => _hovered = true),
            onExit:
                (_) => setState(() {
                  _hovered = false;
                  _pressed = false;
                }),
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: widget.onPress,
              onTapDown: (_) => setState(() => _pressed = true),
              onTapUp: (_) => setState(() => _pressed = false),
              onTapCancel: () => setState(() => _pressed = false),
              child: SingleMotionBuilder(
                value: _pressed ? 0.97 : (_hovered ? 1.012 : 1.0),
                motion: _pressed ? DesktopMotion.tap : DesktopMotion.hover,
                builder:
                    (context, scale, child) =>
                        MotionScale(scale: scale, child: child),
                child: AnimatedContainer(
                  duration: _kColorDuration,
                  curve: Curves.easeOutCubic,
                  height: 28,
                  constraints: const BoxConstraints(minWidth: 28),
                  padding: EdgeInsets.symmetric(
                    horizontal: widget.compact ? 0 : 8,
                  ),
                  decoration: BoxDecoration(
                    color: background,
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: border),
                  ),
                  alignment: Alignment.center,
                  child: TweenAnimationBuilder<Color?>(
                    tween: ColorTween(end: foreground),
                    duration: _kColorDuration,
                    curve: Curves.easeOutCubic,
                    builder: (context, color, _) {
                      final ink = color ?? foreground;
                      final icon = Icon(
                        Icons.data_object_rounded,
                        size: 16,
                        color: ink,
                      );
                      if (widget.compact) return icon;
                      return Row(
                        mainAxisSize: MainAxisSize.min,
                        spacing: 5,
                        children: [
                          icon,
                          Text(
                            RawPgnToggleButton.label,
                            maxLines: 1,
                            style: TextStyle(
                              color: ink,
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              height: 1,
                              letterSpacing: 0.1,
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

const Duration _kColorDuration = Duration(milliseconds: 120);
