import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/state/board_keyboard_shortcuts.dart';
import 'package:chessever/desktop/widgets/desktop_context_menu.dart';

/// The board menu's raw PGN row: what choosing it does.
String rawPgnModeMenuLabel(bool rawPgnMode) =>
    rawPgnMode ? 'Show annotations (Raw PGN off)' : 'Raw PGN: mainline only';

enum _BoardContextAction {
  share,
  attachVideo,
  flipBoard,
  pictureInPicture,
  toggleBoardFocus,
  copyPgn,
  copyFen,
  saveToRepertoire,
  saveGameToLibrary,
  savePgn,
  clearAnalysis,
  rawPgn,
  playFromHere,
  positionSetup,
  boardSettings,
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
  // Saves the position on the board to Repertoire (the phone's Add
  // Position). Null hides the row.
  VoidCallback? onSaveToRepertoire,
  // Raw PGN mode: the row shows its state and flips the reader's setting.
  // Null hides the row.
  bool rawPgnMode = false,
  VoidCallback? onToggleRawPgnMode,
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
    width: 280,
    entries: [
      const DesktopContextMenuItem(
        value: _BoardContextAction.share,
        icon: Icons.share_rounded,
        label: 'Share Game',
      ),
      const DesktopContextMenuItem(
        value: _BoardContextAction.flipBoard,
        icon: Icons.flip_camera_android_rounded,
        label: 'Flip board',
      ),
      if (showPictureInPictureAction)
        DesktopContextMenuItem(
          value: _BoardContextAction.pictureInPicture,
          icon: Icons.picture_in_picture_alt_rounded,
          label:
              pictureInPictureSelected
                  ? 'Close picture in picture'
                  : 'Open picture in picture',
          enabled: onOpenPictureInPicture != null,
        ),
      if (showBoardFocusAction)
        DesktopContextMenuItem(
          value: _BoardContextAction.toggleBoardFocus,
          icon:
              boardFocusMode
                  ? Icons.fullscreen_exit_rounded
                  : Icons.fullscreen_rounded,
          label: boardFocusMode ? 'Exit board focus' : 'Board focus',
          shortcut: hintFor(BoardActionKey.toggleBoardFocus),
        ),
      if (onAttachVideo != null)
        const DesktopContextMenuItem(
          value: _BoardContextAction.attachVideo,
          icon: Icons.video_library_outlined,
          label: 'Attach analysis video',
        ),
      const DesktopContextMenuDivider(),
      DesktopContextMenuItem(
        value: _BoardContextAction.copyPgn,
        icon: Icons.copy_rounded,
        label: 'Copy PGN',
        shortcut: hintFor(BoardActionKey.copyPgn),
        enabled: canCopyOrSavePgn,
      ),
      const DesktopContextMenuItem(
        value: _BoardContextAction.copyFen,
        icon: Icons.content_paste_go_rounded,
        label: 'Copy FEN',
      ),
      if (onSaveToRepertoire != null)
        const DesktopContextMenuItem(
          value: _BoardContextAction.saveToRepertoire,
          icon: Icons.account_tree_outlined,
          label: 'Save position to Repertoire…',
        ),
      DesktopContextMenuItem(
        value: _BoardContextAction.saveGameToLibrary,
        icon: Icons.library_add_outlined,
        label: 'Save to library…',
        shortcut: hintFor(BoardActionKey.saveGameToLibrary),
        enabled: canSaveGameToLibrary ?? canCopyOrSavePgn,
      ),
      DesktopContextMenuItem(
        value: _BoardContextAction.savePgn,
        icon: Icons.save_alt_rounded,
        label: 'Save PGN to file...',
        shortcut: hintFor(BoardActionKey.savePgnFile),
        enabled: canCopyOrSavePgn,
      ),
      if (onClearAnalysis != null) ...[
        const DesktopContextMenuDivider(),
        if (restoreAnalysis)
          DesktopContextMenuItem(
            value: _BoardContextAction.clearAnalysis,
            icon: Icons.restore_rounded,
            label: 'Restore analysis',
            shortcut: hintFor(BoardActionKey.clearAnalysis),
          )
        else
          DesktopContextMenuItem(
            value: _BoardContextAction.clearAnalysis,
            icon: Icons.cleaning_services_outlined,
            label: 'Clear analysis',
            shortcut: hintFor(BoardActionKey.clearAnalysis),
          ),
      ],
      if (onToggleRawPgnMode != null) ...[
        const DesktopContextMenuDivider(),
        DesktopContextMenuItem(
          value: _BoardContextAction.rawPgn,
          icon: Icons.data_object_rounded,
          label: rawPgnModeMenuLabel(rawPgnMode),
          shortcut: hintFor(BoardActionKey.toggleRawPgn),
        ),
      ],
      const DesktopContextMenuDivider(),
      DesktopContextMenuItem(
        value: _BoardContextAction.playFromHere,
        icon: Icons.sports_esports_outlined,
        label: 'Play from here…',
        enabled: onPlayFromHere != null,
      ),
      const DesktopContextMenuDivider(),
      DesktopContextMenuItem(
        value: _BoardContextAction.positionSetup,
        icon: Icons.edit_location_alt_outlined,
        label: 'Position setup',
        shortcut: hintFor(BoardActionKey.openPositionSetup),
      ),
      DesktopContextMenuItem(
        value: _BoardContextAction.boardSettings,
        icon: Icons.dashboard_customize_outlined,
        label: 'Board settings',
        shortcut: hintFor(BoardActionKey.openBoardSettings),
      ),
    ],
  );
  if (selected == null || !context.mounted) return;

  switch (selected) {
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
    case _BoardContextAction.saveToRepertoire:
      onSaveToRepertoire?.call();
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
