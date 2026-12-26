import 'package:flutter/widgets.dart';
import 'package:chessever/desktop/widgets/desktop_header_icon_button.dart';
import 'package:chessever/desktop/widgets/desktop_keyboard_action.dart';
import 'package:chessever/desktop/widgets/desktop_toolbar_pill_button.dart';

class NewsIconButton extends StatelessWidget {
  const NewsIconButton(
    this.label,
    this.icon,
    this.onPress, {
    super.key,
    this.active = false,
  });
  final String label;
  final IconData icon;
  final VoidCallback? onPress;
  final bool active;

  @override
  Widget build(BuildContext context) => DesktopKeyboardAction(
    onPress: onPress,
    label: label,
    // The whole square answers a finger, the icon at its centre.
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      excludeFromSemantics: true,
      onTap: onPress,
      child: SizedBox.square(
        dimension: 36,
        child: Center(
          child: DesktopHeaderIconButton(
            message: label,
            icon: icon,
            onPress: onPress,
            unboxed: true,
            selected: active,
            disabled: onPress == null,
          ),
        ),
      ),
    ),
  );
}

class NewsChoice extends StatelessWidget {
  const NewsChoice(
    this.label,
    this.active,
    this.onPress, {
    super.key,
    this.icon,
  });
  final String label;
  final bool active;
  final IconData? icon;
  final VoidCallback onPress;
  @override
  Widget build(BuildContext context) => Semantics(
    selected: active,
    button: true,
    label: label,
    onTap: onPress,
    excludeSemantics: true,
    child: DesktopKeyboardAction(
      onPress: onPress,
      focusRingRadius: 8,
      child: DesktopToolbarPillButton(
        label: label,
        height: 34,
        onPress: onPress,
        icon: icon,
        leading: icon == null ? const SizedBox.shrink() : null,
        tone:
            active
                ? DesktopToolbarPillTone.primary
                : DesktopToolbarPillTone.neutral,
      ),
    ),
  );
}
