import 'dart:async';

import 'package:chessever/desktop/widgets/desktop_dialog_button.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:flutter/widgets.dart';
import 'package:forui/forui.dart';

class DesktopOverflowAction {
  const DesktopOverflowAction({
    required this.label,
    required this.icon,
    required this.onPress,
    this.destructive = false,
  });

  final String label;
  final IconData icon;
  final VoidCallback? onPress;
  final bool destructive;
}

/// A trailing menu for the less frequent actions on a row.
class DesktopOverflowMenu extends StatelessWidget {
  const DesktopOverflowMenu({
    super.key,
    required this.tooltip,
    required this.actions,
  });

  final String tooltip;
  final List<DesktopOverflowAction> actions;

  @override
  Widget build(BuildContext context) {
    final first = actions.where((action) => action.onPress != null).firstOrNull;
    return FTheme(
      data: context.chessColors.forui,
      child: FPopoverMenu(
        semanticsLabel: tooltip,
        autofocus: true,
        menuAnchor: Alignment.topRight,
        childAnchor: Alignment.bottomRight,
        style: (style) => style.copyWith(maxWidth: 224),
        builder:
            (context, controller, _) => DesktopDialogIconButton(
              tooltip: tooltip,
              icon: FIcons.ellipsis,
              onPress: first == null ? null : controller.toggle,
            ),
        menuBuilder: (context, controller, _) {
          FItem item(DesktopOverflowAction action) {
            final press = action.onPress;
            final color =
                action.destructive && press != null
                    ? context.chessColors.danger
                    : null;
            return FItem(
              title: Text(action.label, style: TextStyle(color: color)),
              prefix: Icon(action.icon, color: color, size: 16),
              enabled: press != null,
              autofocus: action == first,
              onPress:
                  press == null
                      ? null
                      : () {
                        // Keep file pickers in the original browser click.
                        if (!controller.status.isForwardOrCompleted) return;
                        unawaited(controller.hide());
                        press();
                      },
            );
          }

          return [
            FItemGroup(children: [for (final action in actions) item(action)]),
          ];
        },
      ),
    );
  }
}
