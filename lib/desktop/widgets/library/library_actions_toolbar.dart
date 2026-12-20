import 'package:chessever/theme/app_theme.dart';
import 'package:chessever/desktop/auth/web_pgn_access.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:forui/forui.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/state/library_import_buffer.dart';
import 'package:chessever/desktop/widgets/deferred_pointer_state.dart';
import 'package:chessever/desktop/widgets/desktop_tooltip.dart';
import 'package:chessever/desktop/widgets/desktop_toast.dart';
import 'package:chessever/utils/pgn_multi_parser.dart';

/// Compact forui action bar that lives on the right side of a folder
/// header in the Library pane. Surfaces the import / new-folder / tools
/// actions that mobile reaches through a bottom sheet, adapted to the
/// desktop idiom: icon-only buttons with tooltips, keyboard-friendly,
/// no haptics.
///
/// Exposes its callbacks instead of triggering navigation directly so the
/// pane wiring (which folder is currently selected, which dialog to show
/// for "New folder") stays in `library_pane.dart`.
class LibraryActionsToolbar extends ConsumerWidget {
  const LibraryActionsToolbar({
    super.key,
    required this.onNewFolder,
    required this.onImportPgnFiles,
    this.onNewDatabase,
    this.onPastePgn,
    this.newFolderTooltip = 'New folder',
    this.disabledNewFolderTooltip,
    this.suggestedFolderId,
    this.buttonSize = 34,
    this.iconSize = 17,
    this.spacing = 6,
    this.hitSize,
    this.showLabels = false,
    this.compactLabels = false,
    this.showNewFolderAction = true,
    this.showImportAction = true,
  });

  /// Opens the create-folder dialog. Routed through the pane so the call
  /// site can decide whether to lock the parent (when invoked from inside
  /// a folder context).
  final VoidCallback? onNewFolder;

  /// Creates a cloud database. Local databases enter through Import.
  final VoidCallback? onNewDatabase;

  /// Tooltip shown for the create-folder action while it is enabled.
  final String newFolderTooltip;

  /// Tooltip shown for the create-folder action while it is disabled.
  final String? disabledNewFolderTooltip;

  /// Opens picked chess files as a persistent local database. This action must
  /// not stage games in the temporary Library import preview.
  final VoidCallback onImportPgnFiles;

  /// Opens clipboard PGN content in its own database workspace tab. Legacy
  /// folder headers can omit this and retain the inline import-buffer flow.
  final VoidCallback? onPastePgn;

  /// When set, pasted games are pre-routed to this folder in the
  /// save-to-folder dialog (used when toolbar actions are invoked while
  /// a folder is selected in the sidebar).
  final String? suggestedFolderId;

  /// Visible square size for each icon button.
  final double buttonSize;

  /// Icon size inside each action button.
  final double iconSize;

  /// Horizontal gap between action buttons.
  final double spacing;

  /// Optional pointer target size. When larger than [buttonSize], the
  /// visible button stays compact while the hit area remains comfortable.
  final double? hitSize;

  /// Uses visible labels for the primary Library Home actions.
  final bool showLabels;
  final bool compactLabels;
  final bool showNewFolderAction;
  final bool showImportAction;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    Future<void> handlePasteClipboard() async {
      if (!await ensureWebPgnAccess(context, importing: true)) return;
      final clipboard = await Clipboard.getData(Clipboard.kTextPlain);
      final text = clipboard?.text?.trim();
      if (text == null || text.isEmpty) {
        if (!context.mounted) return;
        showDesktopToast(
          context,
          'Clipboard is empty — copy a PGN first.',
          error: true,
        );
        return;
      }
      final parsed = await parsePgnsToChessGamesAsync(text);
      if (!context.mounted) return;
      if (parsed.isEmpty) {
        if (!context.mounted) return;
        showDesktopToast(
          context,
          'Clipboard does not contain a valid PGN.',
          error: true,
        );
        return;
      }
      ref
          .read(libraryImportBufferProvider.notifier)
          .accept(
            games: parsed.map((e) => e.chessGame).toList(),
            sourceLabel: 'clipboard',
            suggestedFolderId: suggestedFolderId,
          );
    }

    return FTheme(
      data: context.chessColors.forui,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (showImportAction) ...[
            _IconAction(
              tooltip: 'Import PGN, compressed PGN, or ChessBase files',
              label: showLabels ? 'Import' : null,
              icon: Icons.file_upload_rounded,
              accent: const Color(0xFFFBBF24),
              buttonSize: buttonSize,
              iconSize: iconSize,
              hitSize: hitSize,
              onPress: onImportPgnFiles,
            ),
            SizedBox(width: spacing),
          ],
          if (showNewFolderAction) ...[
            _IconAction(
              tooltip:
                  onNewFolder == null
                      ? disabledNewFolderTooltip ?? newFolderTooltip
                      : newFolderTooltip,
              label:
                  showLabels ? (compactLabels ? 'Folder' : 'New folder') : null,
              icon: Icons.create_new_folder_rounded,
              accent: const Color(0xFF60A5FA),
              buttonSize: buttonSize,
              iconSize: iconSize,
              hitSize: hitSize,
              onPress: onNewFolder,
            ),
            SizedBox(width: spacing),
          ],
          if (onNewDatabase != null) ...[
            _IconAction(
              tooltip: 'Create a cloud database',
              label:
                  showLabels
                      ? (compactLabels ? 'Database' : 'New database')
                      : null,
              icon: Icons.add_rounded,
              accent: const Color(0xFF38BDF8),
              buttonSize: buttonSize,
              iconSize: iconSize,
              hitSize: hitSize,
              emphasized: true,
              onPress: onNewDatabase,
            ),
            SizedBox(width: spacing),
          ],
          _IconAction(
            tooltip: 'Paste PGN',
            tooltipBelow: true,
            label:
                compactLabels
                    ? 'Paste'
                    : showLabels
                    ? 'Paste PGN'
                    : null,
            icon: Icons.content_paste_rounded,
            accent: const Color(0xFF34D399),
            buttonSize: buttonSize,
            iconSize: iconSize,
            hitSize: hitSize,
            onPress: onPastePgn ?? handlePasteClipboard,
          ),
        ],
      ),
    );
  }
}

class _IconAction extends StatefulWidget {
  const _IconAction({
    required this.tooltip,
    this.label,
    required this.icon,
    required this.accent,
    required this.buttonSize,
    required this.iconSize,
    this.hitSize,
    required this.onPress,
    this.emphasized = false,
    this.tooltipBelow = false,
  });

  final String tooltip;
  final String? label;
  final IconData icon;
  final Color accent;
  final double buttonSize;
  final double iconSize;
  final double? hitSize;
  final VoidCallback? onPress;
  final bool emphasized;
  final bool tooltipBelow;

  @override
  State<_IconAction> createState() => _IconActionState();
}

class _IconActionState extends State<_IconAction>
    with DeferredPointerStateMixin<_IconAction> {
  bool _hovered = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onPress != null;
    final borderColor =
        enabled
            ? (widget.emphasized
                ? widget.accent.withValues(alpha: _hovered ? 0.85 : 0.55)
                : _hovered
                ? widget.accent.withValues(alpha: 0.70)
                : (context.chessColors.isLight
                    ? context.chessColors.divider
                    : const Color(0xFF3F3F46)))
            : (context.chessColors.isLight
                ? context.chessColors.divider
                : const Color(0xFF27272A));
    final background =
        !enabled
            ? (context.chessColors.isLight
                ? context.chessColors.background
                : const Color(0xFF141416))
            : (_pressed
                ? widget.accent.withValues(alpha: 0.22)
                : (_hovered
                    ? widget.accent.withValues(alpha: 0.14)
                    : widget.emphasized
                    ? widget.accent.withValues(alpha: 0.10)
                    : (context.chessColors.isLight
                        ? context.chessColors.panel
                        : const Color(0xFF18181B))));
    final iconColor =
        !enabled
            ? const Color(0xFF71717A)
            : (_hovered
                ? widget.accent
                : (context.chessColors.isLight
                    ? context.chessColors.foreground
                    : const Color(0xFFE4E4E7)));
    final effectiveHitSize =
        widget.hitSize == null || widget.hitSize! < widget.buttonSize
            ? widget.buttonSize
            : widget.hitSize!;
    return DesktopTooltip(
      message: widget.tooltip,
      tipAnchor:
          widget.tooltipBelow ? Alignment.topRight : Alignment.bottomCenter,
      childAnchor:
          widget.tooltipBelow ? Alignment.bottomRight : Alignment.topCenter,
      child: MouseRegion(
        cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
        onEnter:
            enabled
                ? (_) => setStateAfterPointerEvent(() => _hovered = true)
                : null,
        onExit:
            (_) => setStateAfterPointerEvent(() {
              _hovered = false;
              _pressed = false;
            }),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onPress,
          onTapDown:
              enabled
                  ? (_) => setStateAfterPointerEvent(() => _pressed = true)
                  : null,
          onTapUp:
              enabled
                  ? (_) => setStateAfterPointerEvent(() => _pressed = false)
                  : null,
          onTapCancel: () => setStateAfterPointerEvent(() => _pressed = false),
          child: SizedBox(
            height: effectiveHitSize,
            child: Center(
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 120),
                curve: Curves.easeOutCubic,
                constraints: BoxConstraints(minWidth: widget.buttonSize),
                height: widget.buttonSize,
                padding:
                    widget.label == null
                        ? EdgeInsets.zero
                        : const EdgeInsets.symmetric(horizontal: 10),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: background,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: borderColor),
                  boxShadow:
                      _hovered
                          ? [
                            BoxShadow(
                              color: widget.accent.withValues(alpha: 0.18),
                              blurRadius: 10,
                              offset: const Offset(0, 2),
                            ),
                          ]
                          : null,
                ),
                // Icon and label colour fade on the fill's exact clock
                // (120 ms easeOutCubic) instead of snapping ahead of it.
                child: TweenAnimationBuilder<Color?>(
                  tween: ColorTween(end: iconColor),
                  duration: const Duration(milliseconds: 120),
                  curve: Curves.easeOutCubic,
                  builder: (context, animatedColor, _) {
                    final fg = animatedColor ?? iconColor;
                    return widget.label == null
                        ? Icon(widget.icon, size: widget.iconSize, color: fg)
                        : Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(widget.icon, size: widget.iconSize, color: fg),
                            const SizedBox(width: 6),
                            Text(
                              widget.label!,
                              style: TextStyle(
                                color: fg,
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        );
                  },
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
