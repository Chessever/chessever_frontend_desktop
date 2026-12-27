import 'dart:async';

import 'package:chessever/desktop/widgets/desktop_tappable.dart';
import 'package:chessever/desktop/widgets/desktop_toolbar_metrics.dart';
import 'package:chessever/desktop/widgets/desktop_tooltip.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:flutter/widgets.dart';
import 'package:forui/forui.dart';

/// Creation and clipboard actions for Library Home. The pane owns the
/// current destination, account checks and PGN handling.
class LibraryNewMenu extends StatelessWidget {
  const LibraryNewMenu({
    super.key,
    required this.compact,
    required this.onNewFolder,
    required this.onNewDatabase,
    required this.onPastePgn,
  });

  final bool compact;
  final VoidCallback? onNewFolder;
  final VoidCallback onNewDatabase;
  final VoidCallback onPastePgn;

  @override
  Widget build(BuildContext context) {
    const radius = BorderRadius.all(
      Radius.circular(DesktopButtonMetrics.radius),
    );
    return FTheme(
      data: context.chessColors.forui,
      child: FPopoverMenu(
        semanticsLabel: 'Add to library',
        autofocus: true,
        menuAnchor: Alignment.topRight,
        childAnchor: Alignment.bottomRight,
        spacing: const FPortalSpacing(6),
        style: (style) => style.copyWith(maxWidth: 200),
        menuBuilder: (context, controller, _) {
          void choose(VoidCallback action) {
            // Keep clipboard access in the browser's user gesture.
            if (!controller.status.isForwardOrCompleted) return;
            unawaited(controller.hide());
            action();
          }

          return [
            FItemGroup(
              children: [
                FItem(
                  title: const Text('Database'),
                  prefix: Icon(FIcons.database),
                  autofocus: true,
                  onPress: () => choose(onNewDatabase),
                ),
                if (onNewFolder case final createFolder?)
                  FItem(
                    title: const Text('Folder'),
                    prefix: Icon(FIcons.folderPlus),
                    onPress: () => choose(createFolder),
                  ),
              ],
            ),
            FItemGroup(
              children: [
                FItem(
                  title: const Text('Paste PGN'),
                  prefix: Icon(FIcons.clipboardPaste),
                  onPress: () => choose(onPastePgn),
                ),
              ],
            ),
          ];
        },
        builder:
            (context, controller, _) => DesktopTooltip(
              message: compact ? 'Add to library' : '',
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: context.chessColors.accent,
                  borderRadius: radius,
                ),
                child: DesktopTappable(
                  semanticsLabel: 'Add to library',
                  onPress: controller.toggle,
                  borderRadius: radius,
                  hoverColor: context.chessColors.foreground.withValues(
                    alpha: 0.14,
                  ),
                  // A primary button of the one size (DesktopButtonMetrics):
                  // the same height, padding, icon and label as Import.
                  child: SizedBox(
                    height: DesktopButtonMetrics.height,
                    width: compact ? DesktopButtonMetrics.height : null,
                    child: Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal:
                            compact
                                ? 0
                                : DesktopButtonMetrics.horizontalPadding,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        mainAxisAlignment: MainAxisAlignment.center,
                        spacing: DesktopButtonMetrics.gap,
                        children: [
                          Icon(
                            FIcons.plus,
                            size: DesktopButtonMetrics.iconSize,
                            color:
                                (context.chessColors.isLight
                                    ? context.chessColors.panel
                                    : kBlackColor),
                          ),
                          if (!compact) ...[
                            Text(
                              'New',
                              style: DesktopButtonMetrics.label(
                                context.chessColors.isLight
                                    ? kWhiteColor
                                    : kBlackColor,
                              ),
                            ),
                            Icon(
                              FIcons.chevronDown,
                              size: 14,
                              color:
                                  (context.chessColors.isLight
                                      ? context.chessColors.panel
                                      : kBlackColor),
                            ),
                          ],
                        ],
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
