part of 'library_pane.dart';

/// Page just the shortcuts so the database list always has room.
class _LibraryShelf extends HookWidget {
  const _LibraryShelf({
    required this.count,
    required this.card,
    required this.collapsed,
    required this.onToggle,
  });

  final bool collapsed;
  final VoidCallback onToggle;
  final int count;
  final Widget Function(int index) card;

  @override
  Widget build(BuildContext context) {
    final page = useState(0);
    return LayoutBuilder(
      builder: (context, c) {
        final size = math.min(
          count,
          math.max(1, ((c.maxWidth + 14) / 228).floor()),
        );
        final last = (count - 1) ~/ size;
        final current = page.value.clamp(0, last);
        final start = current * size;
        final width = math.min(560.0, (c.maxWidth - 14 * (size - 1)) / size);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                FButton.raw(
                  onPress: onToggle,
                  style: FButtonStyle.ghost(),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.push_pin_outlined,
                        size: 17,
                        color: context.chessColors.secondary,
                      ),
                      const SizedBox(width: 7),
                      Text(
                        'Pinned',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          color: context.chessColors.foreground,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Icon(
                        collapsed
                            ? Icons.chevron_right_rounded
                            : Icons.expand_more_rounded,
                        size: 17,
                        color: context.chessColors.secondary,
                      ),
                    ],
                  ),
                ),
                if (!collapsed && last > 0) ...[
                  const Spacer(),
                  DesktopHeaderIconButton(
                    icon: Icons.chevron_left_rounded,
                    tooltip: 'Previous pins',
                    onPress:
                        current == 0 ? null : () => page.value = current - 1,
                  ),
                  Text(
                    ' ${current + 1} / ${last + 1} ',
                    style: TextStyle(
                      fontSize: 12,
                      color: context.chessColors.secondary,
                    ),
                  ),
                  DesktopHeaderIconButton(
                    icon: Icons.chevron_right_rounded,
                    tooltip: 'Next pins',
                    onPress:
                        current == last ? null : () => page.value = current + 1,
                  ),
                ],
              ],
            ),
            if (!collapsed) ...[
              const SizedBox(height: 10),
              Row(
                children: [
                  for (
                    int i = start;
                    i < math.min(start + size, count);
                    i++
                  ) ...[
                    if (i != start) const SizedBox(width: 14),
                    SizedBox(height: 96, width: width, child: card(i)),
                  ],
                ],
              ),
              const SizedBox(height: 8),
            ],
          ],
        );
      },
    );
  }
}

const _cloudHint = 'Stored in ChessEver Cloud';
const _localHint = 'Stored on this device';

class _CatalogSourceLabel extends StatelessWidget {
  const _CatalogSourceLabel(this.label);
  final String label;

  @override
  Widget build(BuildContext context) {
    final cloud = label == 'Cloud';
    return DesktopTooltip(
      message: cloud ? _cloudHint : _localHint,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            cloud ? Icons.cloud_outlined : FIcons.hardDrive,
            size: 15,
            color:
                cloud
                    ? _LibraryKindChrome.database(context.chessColors)
                    : _LibraryKindChrome.local(context.chessColors),
          ),
          const SizedBox(width: 6),
          Flexible(child: _DatabaseBoardMutedCell(label)),
        ],
      ),
    );
  }
}

class _CatalogControls extends StatelessWidget {
  const _CatalogControls({
    required this.title,
    required this.count,
    required this.filter,
    required this.view,
    required this.onFilter,
    required this.onView,
    required this.onBack,
    required this.showSources,
    required this.browseFolders,
    required this.onBrowseFolders,
  });
  final String title;
  final int count;
  final LibraryDatabaseCatalogSourceFilter filter;
  final _DatabaseBoardView view;
  final ValueChanged<LibraryDatabaseCatalogSourceFilter> onFilter;
  final ValueChanged<_DatabaseBoardView> onView;
  final VoidCallback? onBack;
  final bool showSources;
  final bool browseFolders;
  final VoidCallback? onBrowseFolders;
  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, c) {
        final narrow = c.maxWidth < 615;
        Widget segment(
          String label,
          LibraryDatabaseCatalogSourceFilter source, {
          IconData? icon,
          Color? ink,
          String hint = 'All sources',
        }) {
          ink ??= context.chessColors.foreground;
          final active = filter == source;
          return DesktopTooltip(
            message: hint,
            child: Semantics(
              selected: active,
              child: FButton.raw(
                onPress: () => onFilter(source),
                style: FButtonStyle.ghost(),
                child: Container(
                  height: 28,
                  padding: EdgeInsets.symmetric(horizontal: narrow ? 8 : 12),
                  decoration: BoxDecoration(
                    color:
                        active
                            ? ink.withValues(alpha: .09)
                            : Colors.transparent,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (!narrow && icon != null) ...[
                        Icon(icon, size: 15, color: ink),
                        const SizedBox(width: 6),
                      ],
                      Text(
                        label,
                        style: TextStyle(
                          color: active ? ink : context.chessColors.secondary,
                          fontSize: 12,
                          fontWeight:
                              active ? FontWeight.w600 : FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        }

        final heading = Row(
          children: [
            if (onBack != null) ...[
              library_ui.DesktopHeaderIconButton(
                unboxed: true,
                icon: Icons.arrow_back_rounded,
                message: 'Back to parent',
                onPress: onBack,
              ),
              const SizedBox(width: 6),
            ],
            Flexible(
              child: DesktopTooltip(
                message: title,
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: context.chessColors.foreground,
                    fontSize: narrow ? 17 : 20,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -.35,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 9),
            DecoratedBox(
              decoration: BoxDecoration(
                color: context.chessColors.hover,
                borderRadius: BorderRadius.circular(6),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                child: Text(
                  '$count',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: context.chessColors.secondary,
                  ),
                ),
              ),
            ),
          ],
        );
        Widget viewButton({
          required String message,
          required IconData icon,
          required bool selected,
          required VoidCallback onPress,
        }) => CallbackShortcuts(
          bindings: {
            const SingleActivator(LogicalKeyboardKey.enter): onPress,
            const SingleActivator(LogicalKeyboardKey.numpadEnter): onPress,
            const SingleActivator(LogicalKeyboardKey.space): onPress,
          },
          child: library_ui.DesktopHeaderIconButton(
            unboxed: true,
            icon: icon,
            message: message,
            selected: selected,
            onPress: onPress,
          ),
        );

        final group = Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (showSources) ...[
              Container(
                decoration: BoxDecoration(
                  color: context.chessColors.hover.withValues(alpha: .8),
                  borderRadius: BorderRadius.circular(8),
                ),
                padding: const EdgeInsets.all(3),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    segment('All', LibraryDatabaseCatalogSourceFilter.all),
                    segment(
                      'Cloud',
                      LibraryDatabaseCatalogSourceFilter.cloud,
                      icon: Icons.cloud_outlined,
                      ink: _LibraryKindChrome.database(context.chessColors),
                      hint: _cloudHint,
                    ),
                    segment(
                      'Local',
                      LibraryDatabaseCatalogSourceFilter.local,
                      icon: FIcons.hardDrive,
                      ink: _LibraryKindChrome.local(context.chessColors),
                      hint: _localHint,
                    ),
                  ],
                ),
              ),
              SizedBox(width: narrow ? 5 : 12),
              SizedBox(
                width: 1,
                height: 20,
                child: ColoredBox(color: context.chessColors.divider),
              ),
              SizedBox(width: narrow ? 5 : 12),
            ],
            if (onBrowseFolders case final toggle?)
              viewButton(
                icon: Icons.folder_outlined,
                message:
                    browseFolders ? 'Show all databases' : 'Browse folders',
                selected: browseFolders,
                onPress: toggle,
              ),
            viewButton(
              icon: Icons.view_list_rounded,
              message: 'List view',
              selected: view == _DatabaseBoardView.list,
              onPress: () => onView(_DatabaseBoardView.list),
            ),
            viewButton(
              icon: Icons.grid_view_rounded,
              message: 'Grid view',
              selected: view == _DatabaseBoardView.grid,
              onPress: () => onView(_DatabaseBoardView.grid),
            ),
          ],
        );
        if (showSources && c.maxWidth < 435) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [heading, const SizedBox(height: 8), group],
          );
        }
        return Row(
          children: [Expanded(child: heading), const SizedBox(width: 6), group],
        );
      },
    );
  }
}
