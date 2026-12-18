import 'package:chessever/desktop/widgets/desktop_toolbar_metrics.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:flutter/widgets.dart';
import 'package:forui/forui.dart';

class DesktopRankingsButton extends StatelessWidget {
  const DesktopRankingsButton({
    super.key,
    required this.child,
    required this.onPress,
    this.selected = false,
    this.outlined = false,
    this.borderRadius,
  });
  final Widget child;
  final VoidCallback onPress;
  final bool selected;
  final bool outlined;
  final BorderRadius? borderRadius;

  @override
  Widget build(BuildContext context) => FButton.raw(
    selected: selected,
    onPress: onPress,
    style: FButtonStyle.ghost(
      (style) => style.copyWith(
        decoration: FWidgetStateMap({
          WidgetState.hovered | WidgetState.focused: BoxDecoration(
            color:
                selected
                    ? context.chessColors.accent.withValues(alpha: .16)
                    : context.chessColors.hover,
            border: Border.all(
              color: context.chessColors.accent.withValues(alpha: .35),
            ),
            borderRadius:
                borderRadius ??
                BorderRadius.circular(desktopToolbarControlRadius),
          ),
          WidgetState.any: BoxDecoration(
            color:
                selected
                    ? context.chessColors.accent.withValues(alpha: .10)
                    : outlined
                    ? context.chessColors.panel
                    : const Color(0x00000000),
            border:
                outlined
                    ? Border.all(
                      color:
                          selected
                              ? context.chessColors.accent.withValues(
                                alpha: .50,
                              )
                              : context.chessColors.divider,
                    )
                    : null,
            borderRadius:
                borderRadius ??
                BorderRadius.circular(desktopToolbarControlRadius),
          ),
        }),
      ),
    ),
    child: child,
  );
}

class DesktopRankingsTab extends StatelessWidget {
  const DesktopRankingsTab({
    super.key,
    required this.label,
    required this.selected,
    required this.onPress,
  });

  final String label;
  final bool selected;
  final VoidCallback onPress;

  @override
  Widget build(BuildContext context) => FButton.raw(
    selected: selected,
    onPress: onPress,
    style: FButtonStyle.ghost(
      (style) => style.copyWith(
        decoration: FWidgetStateMap({
          WidgetState.hovered | WidgetState.focused: BoxDecoration(
            color: context.chessColors.hover,
            borderRadius: BorderRadius.vertical(top: Radius.circular(6)),
          ),
          WidgetState.any: const BoxDecoration(),
        }),
      ),
    ),
    child: DecoratedBox(
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(
            color:
                selected ? context.chessColors.accent : const Color(0x00000000),
            width: 2,
          ),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
        child: Text(
          label,
          style: TextStyle(
            color:
                selected
                    ? context.chessColors.accent
                    : context.chessColors.secondary,
            fontSize: 13,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    ),
  );
}
