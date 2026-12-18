import 'package:flutter/material.dart';
import 'package:forui/forui.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/shell/desktop_nav_icons.dart';
import 'package:chessever/desktop/state/appearance.dart';
import 'package:chessever/desktop/widgets/desktop_tooltip.dart';
import 'package:chessever/providers/app_version_provider.dart';
import 'package:chessever/theme/app_theme.dart';

/// Support stays reachable even while the version is loading.
class DesktopSidebarFooter extends ConsumerWidget {
  const DesktopSidebarFooter({
    super.key,
    required this.onHelp,
    required this.onFeedback,
    this.collapsed = false,
    this.touch = false,
  });

  final VoidCallback? onHelp;
  final VoidCallback? onFeedback;
  final bool collapsed;
  final bool touch;

  static const buttonSize = 30.0;
  static const versionHeight = 14.0;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mode = ref.watch(themeModeProvider);
    final version = ref.watch(appVersionProvider).valueOrNull;
    final text = SizedBox(
      height: versionHeight,
      child: Text(
        version == null ? '' : 'v$version',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          color:
              context.chessColors.isLight
                  ? context.chessColors.navigationLabel
                  : context.chessColors.muted,
          fontSize: 11,
          height: 1.2,
          fontFeatures: [FontFeature.tabularFigures()],
        ),
      ),
    );
    final size = touch ? 44.0 : buttonSize;
    Widget button(String label, IconData icon, VoidCallback? action) =>
        SizedBox.square(
          dimension: size,
          child: DesktopTooltip(
            message: label,
            child: FButton.icon(
              style: FButtonStyle.ghost(
                (style) => style.copyWith(
                  iconContentStyle:
                      (content) => content.copyWith(
                        padding: EdgeInsets.zero,
                        iconStyle: FWidgetStateMap({
                          WidgetState.hovered |
                              WidgetState.pressed: IconThemeData(
                            color: context.chessColors.accent,
                            size: touch ? 20 : 16,
                          ),
                          WidgetState.any: IconThemeData(
                            color: context.chessColors.navigationLabel,
                            size: touch ? 20 : 16,
                          ),
                        }),
                      ),
                ),
              ),
              onPress: action,
              child: Center(child: Icon(icon, semanticLabel: label)),
            ),
          ),
        );
    final actions = FTheme(
      data: context.chessColors.forui,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          button('How to use', DesktopNavIcons.howToUse, onHelp),
          button('Feedback', Icons.feedback_outlined, onFeedback),
          if (!collapsed)
            FPopoverMenu(
              semanticsLabel: 'Theme',
              autofocus: true,
              menuAnchor: Alignment.bottomRight,
              childAnchor: Alignment.topRight,
              spacing: const FPortalSpacing(6),
              style: (style) => style.copyWith(maxWidth: 208),
              menuBuilder:
                  (context, controller, _) => [
                    FItemGroup(
                      children: [
                        for (final option in ThemeMode.values)
                          FItem(
                            title: Text(option.label),
                            prefix: Icon(option.icon),
                            selected: option == mode,
                            suffix: option == mode ? Icon(FIcons.check) : null,
                            onPress: () {
                              controller.hide();
                              ref
                                  .read(themeModeProvider.notifier)
                                  .select(option);
                            },
                          ),
                      ],
                    ),
                  ],
              builder:
                  (context, controller, _) =>
                      button('Theme', mode.icon, controller.toggle),
            ),
        ],
      ),
    );
    if (collapsed) {
      return Column(mainAxisSize: MainAxisSize.min, children: [actions, text]);
    }
    // The rail animates through widths as small as 72 px while expanding.
    return LayoutBuilder(
      builder:
          (context, constraints) => Row(
            children: [
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(left: 12),
                  child: text,
                ),
              ),
              if (constraints.maxWidth >= 3 * size + 6) actions,
              const SizedBox(width: 6),
            ],
          ),
    );
  }
}
