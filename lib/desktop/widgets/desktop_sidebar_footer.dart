import 'package:flutter/material.dart';
import 'package:forui/forui.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/shell/desktop_nav_icons.dart';
import 'package:chessever/desktop/state/appearance.dart';
import 'package:chessever/desktop/widgets/desktop_tooltip.dart';
import 'package:chessever/desktop/widgets/sidebar_rail.dart';
import 'package:chessever/providers/app_version_provider.dart';
import 'package:chessever/theme/app_theme.dart';

/// Support stays reachable even while the version is loading.
///
/// On the rail the help and feedback buttons keep the same x on both widths
/// and the version sits to their right, fading and clipping as the rail
/// closes; the collapsed rail names the version in the help tooltip.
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

  /// Left edge of the help button on the rail: the two buttons are centred
  /// on the 72 px collapsed rail.
  static const railButtonsLeft = 6.0;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mode = ref.watch(themeModeProvider);
    final version = ref.watch(appVersionProvider).valueOrNull;
    final versionLabel = version == null ? '' : 'v$version';
    final text = SizedBox(
      height: versionHeight,
      child: Text(
        versionLabel,
        maxLines: 1,
        softWrap: false,
        textAlign: touch ? TextAlign.start : TextAlign.end,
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
          button(
            collapsed && versionLabel.isNotEmpty
                ? 'How to use · $versionLabel'
                : 'How to use',
            DesktopNavIcons.howToUse,
            onHelp,
          ),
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
    if (touch) {
      return Row(
        children: [
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(left: 12),
              child: text,
            ),
          ),
          actions,
          const SizedBox(width: 6),
        ],
      );
    }
    // One layout on both rail widths, laid out at the expanded width and
    // clipped by the collapsed one, so the buttons never move.
    return SizedBox(
      height: buttonSize,
      child: SidebarRailClip(
        minWidth: 240,
        child: Row(
          children: [
            const SizedBox(width: railButtonsLeft),
            actions,
            Expanded(
              child: SidebarRailLabel(
                visible: !collapsed,
                child: Padding(
                  padding: const EdgeInsets.only(left: 8, right: 16),
                  child: text,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
