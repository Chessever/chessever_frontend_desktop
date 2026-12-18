import 'package:flutter/material.dart';
import 'package:forui/forui.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/shell/desktop_nav_icons.dart';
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
    final version = ref.watch(appVersionProvider).valueOrNull;
    final text = SizedBox(
      height: versionHeight,
      child: Text(
        version == null ? '' : 'v$version',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(
          color: kLightGreyColor,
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
                            color: kPrimaryColor,
                            size: touch ? 20 : 16,
                          ),
                          WidgetState.any: IconThemeData(
                            color: kWhiteColor70,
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
      data: FThemes.zinc.dark,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          button('How to use', DesktopNavIcons.howToUse, onHelp),
          button('Feedback', Icons.feedback_outlined, onFeedback),
        ],
      ),
    );
    if (collapsed) {
      return Column(mainAxisSize: MainAxisSize.min, children: [actions, text]);
    }
    // The rail animates through widths as small as 72 px while expanding.
    return Row(
      children: [
        Expanded(
          child: Padding(padding: const EdgeInsets.only(left: 12), child: text),
        ),
        actions,
        const SizedBox(width: 6),
      ],
    );
  }
}
