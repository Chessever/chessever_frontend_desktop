import 'package:chessever/theme/app_theme.dart';
import 'package:flutter/widgets.dart';
import 'package:forui/forui.dart';

class DesktopRankingsButton extends StatelessWidget {
  const DesktopRankingsButton({
    super.key,
    required this.child,
    required this.onPress,
    this.selected = false,
  });
  final Widget child;
  final VoidCallback onPress;
  final bool selected;

  @override
  Widget build(BuildContext context) => FButton.raw(
    selected: selected,
    onPress: onPress,
    style: FButtonStyle.ghost(
      (style) => style.copyWith(
        decoration: FWidgetStateMap({
          WidgetState.hovered | WidgetState.focused: BoxDecoration(
            color:
                selected ? kPrimaryColor.withValues(alpha: .16) : kBlack3Color,
            border: Border.all(color: kPrimaryColor.withValues(alpha: .35)),
            borderRadius: BorderRadius.circular(8),
          ),
          WidgetState.any: BoxDecoration(
            color:
                selected
                    ? kPrimaryColor.withValues(alpha: .10)
                    : const Color(0x00000000),
            borderRadius: BorderRadius.circular(8),
          ),
        }),
      ),
    ),
    child: child,
  );
}
