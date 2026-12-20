import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:forui/forui.dart';

import 'package:chessever/theme/app_theme.dart';

/// Adds forui keyboard activation and focus styling to bespoke desktop chrome.
/// Child tooltip focus nodes are excluded so a button has one Tab stop.
class DesktopKeyboardAction extends StatelessWidget {
  const DesktopKeyboardAction({
    super.key,
    required this.onPress,
    required this.child,
    this.label,
    this.selected = false,
    this.excludeChildFocus = true,
    this.focusRingRadius,
  });

  final VoidCallback? onPress;
  final Widget child;
  final String? label;
  final bool selected;

  /// Rows with independently actionable children keep those children reachable.
  final bool excludeChildFocus;

  /// When set, keyboard focus draws a [kPrimaryColor] ring on this corner
  /// radius around [child]. Unboxed glyphs need it: with no fill or edge of
  /// their own, nothing else shows where focus is. Null keeps the previous
  /// look for existing callers.
  final double? focusRingRadius;

  @override
  Widget build(BuildContext context) => FTheme(
    data: context.chessColors.forui,
    child: FTappable.static(
      semanticsLabel: label,
      selected: selected,
      onPress: onPress,
      focusedOutlineStyle: switch (focusRingRadius) {
        final radius? =>
          (_) => FFocusedOutlineStyle(
            color: context.chessColors.accent.withValues(alpha: 0.75),
            borderRadius: BorderRadius.circular(radius),
            spacing: 0,
          ),
        null => null,
      },
      shortcuts: const {
        SingleActivator(LogicalKeyboardKey.enter): ActivateIntent(),
        SingleActivator(LogicalKeyboardKey.space): ActivateIntent(),
      },
      // Exclude only the inner visuals. Excluding FTappable's descendants
      // would also remove its focus node and accessible tap action.
      child:
          excludeChildFocus
              ? ExcludeSemantics(child: ExcludeFocus(child: child))
              : child,
    ),
  );
}

/// Keyboard support for a single control with existing pointer gestures.
/// Keep the gesture arena and the child's full spoken description intact.
class DesktopGestureFocus extends StatelessWidget {
  const DesktopGestureFocus({
    super.key,
    required this.onActivate,
    required this.child,
    this.selected,
    this.expanded,
  });

  final VoidCallback onActivate;
  final Widget child;
  final bool? selected;
  final bool? expanded;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Semantics(
      button: true,
      expanded: expanded,
      selected: selected,
      child: Focus(
        onKeyEvent: (node, event) {
          if (!node.hasPrimaryFocus ||
              (event.logicalKey != LogicalKeyboardKey.enter &&
                  event.logicalKey != LogicalKeyboardKey.space)) {
            return KeyEventResult.ignored;
          }
          if (event is KeyDownEvent) onActivate();
          return KeyEventResult.handled;
        },
        child: Builder(
          builder:
              (context) => FTheme(
                data: context.chessColors.forui,
                child: FFocusedOutline(
                  focused: Focus.of(context).hasPrimaryFocus,
                  style:
                      (_) => FFocusedOutlineStyle(
                        color: context.chessColors.accent,
                        borderRadius: BorderRadius.circular(5),
                        spacing: 1,
                      ),
                  child: child,
                ),
              ),
        ),
      ),
    ),
  );
}
