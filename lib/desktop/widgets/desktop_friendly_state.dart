import 'package:flutter/material.dart';

import 'package:chessever/desktop/widgets/desktop_header_action_button.dart';
import 'package:chessever/desktop/widgets/desktop_scroll_controller.dart';
import 'package:chessever/theme/app_theme.dart';

/// One button of a [DesktopFriendlyState].
@immutable
class DesktopFriendlyAction {
  const DesktopFriendlyAction({
    required this.label,
    required this.icon,
    required this.onPress,
  });

  final String label;
  final IconData icon;
  final VoidCallback onPress;
}

/// A whole-pane state for when there is nothing to show yet or a read did
/// not work: an icon tile, a title, a line or two of plain help, and up to
/// three neutral actions. It never shows an exception; callers
/// report those through `ErrorReporter` and pass friendly copy here.
///
/// It keeps phone-friendly side margins, caps its width for reading, wraps
/// its buttons and scrolls when the pane is shorter than the message.
class DesktopFriendlyState extends StatelessWidget {
  const DesktopFriendlyState({
    super.key,
    required this.icon,
    required this.title,
    required this.message,
    this.primaryAction,
    this.secondaryAction,
    this.tertiaryAction,
    this.accent,
  });

  final IconData icon;
  final String title;
  final String message;
  final DesktopFriendlyAction? primaryAction;
  final DesktopFriendlyAction? secondaryAction;
  final DesktopFriendlyAction? tertiaryAction;

  /// Tints the icon tile. The brand accent by default; a quieter grey suits
  /// a state the reader cannot change.
  final Color? accent;

  static const double maxWidth = 440;

  @override
  Widget build(BuildContext context) {
    final accent = this.accent ?? context.chessColors.accent;
    final actions = [
      if (primaryAction case final action?) (action, true),
      if (secondaryAction case final action?) (action, false),
      if (tertiaryAction case final action?) (action, false),
    ];
    return Center(
      child: DesktopScrollHost(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 32),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: maxWidth),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 56,
                  height: 56,
                  decoration: BoxDecoration(
                    color: accent.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: accent.withValues(alpha: 0.28)),
                  ),
                  alignment: Alignment.center,
                  child: Icon(icon, size: 26, color: accent),
                ),
                const SizedBox(height: 16),
                Text(
                  title,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: context.chessColors.foreground,
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    height: 1.3,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  message,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: context.chessColors.secondary,
                    fontSize: 13,
                    height: 1.45,
                  ),
                ),
                if (actions.isNotEmpty) ...[
                  const SizedBox(height: 18),
                  Wrap(
                    alignment: WrapAlignment.center,
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final (action, _) in actions)
                        // A label wider than a phone shrinks rather than
                        // overflows.
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          child: DesktopHeaderActionButton(
                            label: action.label,
                            icon: action.icon,
                            onPress: action.onPress,
                            // The header button's accent is the alert red;
                            // a calm state keeps every action neutral.
                            accented: false,
                          ),
                        ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
