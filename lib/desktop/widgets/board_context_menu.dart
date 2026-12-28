import 'package:flutter/material.dart';
import 'package:forui/forui.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/state/board_keyboard_shortcuts.dart';
import 'package:chessever/desktop/widgets/desktop_context_menu.dart';
import 'package:chessever/desktop/widgets/desktop_dialog_button.dart';
import 'package:chessever/theme/app_theme.dart';

/// The board menu's raw PGN row: what choosing it does.
String rawPgnModeMenuLabel(bool rawPgnMode) =>
    rawPgnMode ? 'Show annotations (Raw PGN off)' : 'Raw PGN: mainline only';

enum _BoardContextAction {
  openOnItsOwn,
  backToBoards,
  share,
  attachVideo,
  flipBoard,
  pictureInPicture,
  toggleBoardFocus,
  copyPgn,
  copyFen,
  addToRepertoire,
  nameForRepertoire,
  removeFromRepertoire,
  saveGameToLibrary,
  savePgn,
  clearAnalysis,
  rawPgn,
  playFromHere,
  positionSetup,
  boardSettings,
}

typedef _QuickAction = (_BoardContextAction, IconData, String, bool);

/// The everyday actions, side by side on top of the menu.
DesktopContextMenuCustom<_BoardContextAction> _quickActions(
  List<_QuickAction> actions,
) => DesktopContextMenuCustom(
  height: 74,
  builder:
      (context, onSelect, onHover) => SizedBox(
        height: 74,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(8, 2, 8, 6),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final (index, (value, icon, label, enabled))
                  in actions.indexed) ...[
                if (index > 0) const SizedBox(width: 6),
                Expanded(
                  child: _QuickActionTile(
                    icon: icon,
                    label: label,
                    // The one most people open this menu for.
                    leads: index == 0,
                    onHover: onHover,
                    onPress: enabled ? () => onSelect(value) : null,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
);

/// Names the rows under it.
DesktopContextMenuCustom<_BoardContextAction> _heading(String label) =>
    DesktopContextMenuCustom(
      height: 30,
      builder:
          (context, _, _) => Container(
            height: 30,
            padding: const EdgeInsets.fromLTRB(14, 0, 14, 4),
            alignment: Alignment.bottomLeft,
            child: Text(
              label,
              style: TextStyle(
                color: context.chessColors.muted,
                fontSize: 12,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
    );

class _QuickActionTile extends StatelessWidget {
  const _QuickActionTile({
    required this.icon,
    required this.label,
    required this.leads,
    required this.onPress,
    this.onHover,
  });

  final IconData icon;
  final String label;
  final bool leads;
  final VoidCallback? onPress;
  final VoidCallback? onHover;

  @override
  Widget build(BuildContext context) => MouseRegion(
    onEnter: (_) => onHover?.call(),
    child: FButton(
      style: desktopDialogButtonStyle(
        context,
        tone:
            leads
                ? DesktopDialogButtonTone.primary
                : DesktopDialogButtonTone.secondary,
        padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 8),
      ),
      onPress: onPress,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(icon, size: 19),
          const SizedBox(height: 5),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              label,
              maxLines: 1,
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    ),
  );
}

/// Show the board context menu anchored at [position] in screen coordinates.
Future<void> showBoardContextMenu(
  WidgetRef ref,
  BuildContext context, {
  required Offset position,
  required VoidCallback onShareGame,
  required VoidCallback onFlipBoard,
  required VoidCallback onToggleBoardFocus,
  required VoidCallback onCopyPgn,
  required VoidCallback onCopyFen,
  required VoidCallback onSavePgn,
  required VoidCallback onSaveGameToLibrary,
  required VoidCallback onOpenBoardSettings,
  required VoidCallback onOpenPositionSetup,
  required bool canCopyOrSavePgn,
  required bool boardFocusMode,
  // Save to library, when it differs from [canCopyOrSavePgn] (a collection
  // that lets a reader save its games but not copy them, or the reverse).
  // Null: the same as [canCopyOrSavePgn], as before.
  bool? canSaveGameToLibrary,
  VoidCallback? onAttachVideo,
  VoidCallback? onClearAnalysis,
  bool restoreAnalysis = false,
  VoidCallback? onOpenPictureInPicture,
  bool showPictureInPictureAction = false,
  bool pictureInPictureSelected = false,
  bool showBoardFocusAction = true,
  VoidCallback? onPlayFromHere,
  // Adds the position on the board to Repertoire at once, or asks for a name
  // first. Null hides the rows. [onRemoveFromRepertoire] takes their place
  // on a position that is saved already.
  VoidCallback? onAddToRepertoire,
  VoidCallback? onNameForRepertoire,
  VoidCallback? onRemoveFromRepertoire,
  // Raw PGN mode: the row shows its state and flips the reader's setting.
  // Null hides the row.
  bool rawPgnMode = false,
  VoidCallback? onToggleRawPgnMode,
  // Beside other boards: this board alone, with its full analysis, and the
  // way back.
  VoidCallback? onOpenOnItsOwn,
  VoidCallback? onBackToBoards,
}) async {
  final shortcuts =
      ref.read(keyboardShortcutsProvider).valueOrNull ??
      BoardShortcutMap(defaultBoardShortcuts());

  String? hintFor(BoardActionKey action) {
    final chords = shortcuts.chordsFor(action);
    if (chords.isEmpty) return null;
    return chords.first.label;
  }

  final selected = await showDesktopContextMenu<_BoardContextAction>(
    context: context,
    position: position,
    // Leave room for the export shortcuts alongside their action labels.
    width: 300,
    entries: [
      _quickActions([
        const (
          _BoardContextAction.share,
          Icons.ios_share_rounded,
          'Share',
          true,
        ),
        (
          _BoardContextAction.copyPgn,
          Icons.copy_rounded,
          'Copy PGN',
          canCopyOrSavePgn,
        ),
        const (
          _BoardContextAction.flipBoard,
          Icons.flip_camera_android_rounded,
          'Flip',
          true,
        ),
        if (showBoardFocusAction)
          (
            _BoardContextAction.toggleBoardFocus,
            boardFocusMode
                ? Icons.fullscreen_exit_rounded
                : Icons.fullscreen_rounded,
            boardFocusMode ? 'Exit focus' : 'Focus',
            true,
          )
        else if (showPictureInPictureAction)
          (
            _BoardContextAction.pictureInPicture,
            Icons.picture_in_picture_alt_rounded,
            pictureInPictureSelected ? 'Dock' : 'Float',
            onOpenPictureInPicture != null,
          ),
      ]),
      if (onOpenOnItsOwn != null)
        const DesktopContextMenuItem(
          value: _BoardContextAction.openOnItsOwn,
          icon: Icons.menu_book_outlined,
          label: 'Open on its own, with analysis',
        )
      else if (onBackToBoards != null)
        const DesktopContextMenuItem(
          value: _BoardContextAction.backToBoards,
          icon: Icons.grid_view_rounded,
          label: 'Back to all boards',
          shortcut: 'Esc',
        ),
      _heading('Save'),
      DesktopContextMenuItem(
        value: _BoardContextAction.saveGameToLibrary,
        icon: Icons.library_add_outlined,
        label: 'Save to library…',
        shortcut: hintFor(BoardActionKey.saveGameToLibrary),
        enabled: canSaveGameToLibrary ?? canCopyOrSavePgn,
      ),
      if (onRemoveFromRepertoire != null)
        const DesktopContextMenuItem(
          value: _BoardContextAction.removeFromRepertoire,
          icon: Icons.playlist_remove_rounded,
          label: 'Remove position from Repertoire',
        )
      else if (onAddToRepertoire != null) ...[
        const DesktopContextMenuItem(
          value: _BoardContextAction.addToRepertoire,
          icon: Icons.account_tree_outlined,
          label: 'Add position to Repertoire',
        ),
        const DesktopContextMenuItem(
          value: _BoardContextAction.nameForRepertoire,
          icon: Icons.edit_outlined,
          label: 'Add position with a name…',
        ),
      ],
      DesktopContextMenuItem(
        value: _BoardContextAction.savePgn,
        icon: Icons.save_alt_rounded,
        label: 'Save PGN to file…',
        shortcut: hintFor(BoardActionKey.savePgnFile),
        enabled: canCopyOrSavePgn,
      ),
      _heading('Position'),
      DesktopContextMenuItem(
        value: _BoardContextAction.playFromHere,
        icon: Icons.sports_esports_outlined,
        label: 'Play from here…',
        enabled: onPlayFromHere != null,
      ),
      const DesktopContextMenuItem(
        value: _BoardContextAction.copyFen,
        icon: Icons.content_paste_go_rounded,
        label: 'Copy FEN',
      ),
      DesktopContextMenuItem(
        value: _BoardContextAction.positionSetup,
        icon: Icons.edit_location_alt_outlined,
        label: 'Set up a position',
        shortcut: hintFor(BoardActionKey.openPositionSetup),
      ),
      _heading('Analysis and board'),
      if (onClearAnalysis != null)
        DesktopContextMenuItem(
          value: _BoardContextAction.clearAnalysis,
          icon:
              restoreAnalysis
                  ? Icons.restore_rounded
                  : Icons.cleaning_services_outlined,
          label: restoreAnalysis ? 'Restore analysis' : 'Clear analysis',
          shortcut: hintFor(BoardActionKey.clearAnalysis),
        ),
      if (onToggleRawPgnMode != null)
        DesktopContextMenuItem(
          value: _BoardContextAction.rawPgn,
          icon: Icons.data_object_rounded,
          label: rawPgnModeMenuLabel(rawPgnMode),
          shortcut: hintFor(BoardActionKey.toggleRawPgn),
        ),
      if (onAttachVideo != null)
        const DesktopContextMenuItem(
          value: _BoardContextAction.attachVideo,
          icon: Icons.video_library_outlined,
          label: 'Attach analysis video',
        ),
      if (showPictureInPictureAction && showBoardFocusAction)
        DesktopContextMenuItem(
          value: _BoardContextAction.pictureInPicture,
          icon: Icons.picture_in_picture_alt_rounded,
          label:
              pictureInPictureSelected
                  ? 'Close picture in picture'
                  : 'Open picture in picture',
          enabled: onOpenPictureInPicture != null,
        ),
      DesktopContextMenuItem(
        value: _BoardContextAction.boardSettings,
        icon: Icons.tune_rounded,
        label: 'Board settings',
        shortcut: hintFor(BoardActionKey.openBoardSettings),
      ),
    ],
  );
  if (selected == null || !context.mounted) return;

  switch (selected) {
    case _BoardContextAction.openOnItsOwn:
      onOpenOnItsOwn?.call();
    case _BoardContextAction.backToBoards:
      onBackToBoards?.call();
    case _BoardContextAction.share:
      onShareGame();
    case _BoardContextAction.flipBoard:
      onFlipBoard();
    case _BoardContextAction.pictureInPicture:
      onOpenPictureInPicture?.call();
    case _BoardContextAction.toggleBoardFocus:
      onToggleBoardFocus();
    case _BoardContextAction.attachVideo:
      onAttachVideo?.call();
    case _BoardContextAction.copyPgn:
      onCopyPgn();
    case _BoardContextAction.copyFen:
      onCopyFen();
    case _BoardContextAction.addToRepertoire:
      onAddToRepertoire?.call();
    case _BoardContextAction.nameForRepertoire:
      onNameForRepertoire?.call();
    case _BoardContextAction.removeFromRepertoire:
      onRemoveFromRepertoire?.call();
    case _BoardContextAction.saveGameToLibrary:
      onSaveGameToLibrary();
    case _BoardContextAction.savePgn:
      onSavePgn();
    case _BoardContextAction.clearAnalysis:
      onClearAnalysis?.call();
    case _BoardContextAction.rawPgn:
      onToggleRawPgnMode?.call();
    case _BoardContextAction.playFromHere:
      onPlayFromHere?.call();
    case _BoardContextAction.positionSetup:
      onOpenPositionSetup();
    case _BoardContextAction.boardSettings:
      onOpenBoardSettings();
  }
}
