import 'package:flutter/material.dart';
import 'package:forui/forui.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/services/board_opening_metadata.dart';
import 'package:chessever/desktop/state/cloud_library_refresh.dart';
import 'package:chessever/desktop/widgets/desktop_scroll_controller.dart';
import 'package:chessever/desktop/widgets/desktop_dialog.dart';
import 'package:chessever/desktop/widgets/desktop_dialog_button.dart';
import 'package:chessever/desktop/widgets/event_info_popover.dart';
import 'package:chessever/desktop/widgets/library/library_save_to_folder_dialog.dart';
import 'package:chessever/repository/library/library_repository.dart';
import 'package:chessever/repository/library/models/saved_analysis.dart';
import 'package:chessever/screens/chessboard/analysis/chess_game.dart';
import 'package:chessever/theme/app_theme.dart';

/// Confirmation dialog for deleting a single saved game from the library.
/// Returns `true` on confirm. Mirrors the folder delete dialog in style.
Future<bool> showLibraryDeleteAnalysisConfirmation(
  BuildContext context, {
  required SavedAnalysis analysis,
}) async {
  final title =
      analysis.title.trim().isEmpty
          ? 'this game'
          : '"${analysis.title.trim()}"';
  final confirmed = await showGeneralDialog<bool>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Delete game',
    barrierColor: Colors.black.withValues(alpha: 0.55),
    transitionDuration: const Duration(milliseconds: 140),
    pageBuilder:
        (ctx, _, _) => FTheme(
          data: ctx.chessColors.forui,
          child: Center(
            child: Container(
              width: 420,
              padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
              decoration: BoxDecoration(
                color: ctx.chessColors.panel,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: ctx.chessColors.divider),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.4),
                    blurRadius: 24,
                    offset: const Offset(0, 8),
                  ),
                ],
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Icon(
                        Icons.delete_forever_outlined,
                        color: ctx.chessColors.destructive,
                        size: 18,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'Delete $title?',
                          style: TextStyle(
                            color: ctx.chessColors.foreground,
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'The game and any analysis you saved on it will be removed '
                    'from your library. This cannot be undone.',
                    style: TextStyle(
                      color: ctx.chessColors.secondary,
                      fontSize: 12,
                      height: 1.5,
                    ),
                  ),
                  const SizedBox(height: 18),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      DesktopDialogButton(
                        label: 'Cancel',
                        onPress: () => Navigator.of(ctx).pop(false),
                      ),
                      const SizedBox(width: 8),
                      DesktopDialogButton(
                        label: 'Delete',
                        tone: DesktopDialogButtonTone.danger,
                        onPress: () => Navigator.of(ctx).pop(true),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
  );
  return confirmed == true;
}

/// Right-click → "Game info" on a **cloud** database row: the game's details,
/// ready to edit when the row is the reader's own ([editable]). A followed
/// database shows every PGN tag the saved analysis kept, read-only.
///
/// Cloud rows are library records, not files: the row's `chessGame.metadata` is
/// the authoritative header set, exactly what Copy PGN / Export write out.
Future<void> showSavedAnalysisGameInfoDialog(
  BuildContext context,
  WidgetRef ref, {
  required SavedAnalysis analysis,
  required bool editable,
}) async {
  if (editable) {
    await showLibrarySaveToFolderDialog(
      context: context,
      ref: ref,
      games: [analysis.chessGame],
      detailsOnly: true,
      updateTarget: LibraryUpdateTarget(
        title: analysis.title,
        subtitle: 'Cloud library',
        onUpdate: (edited) => _saveGameDetails(context, ref, analysis, edited),
      ),
    );
    return;
  }
  final headers = <String, String>{
    for (final entry in analysis.chessGame.metadata.entries)
      entry.key: entry.value?.toString() ?? '',
  };
  return showDesktopDialog<void>(
    context,
    child: Center(
      child: DesktopScrollHost(
        child: SingleChildScrollView(child: EventInfoBody(headers: headers)),
      ),
    ),
  );
}

Future<void> _saveGameDetails(
  BuildContext context,
  WidgetRef ref,
  SavedAnalysis row,
  ChessGame edited,
) async {
  await ref
      .read(libraryRepositoryProvider)
      .updateSavedGameDetails(
        analysisId: row.id,
        title: libraryTitleAfterEdit(
          title: row.title,
          before: row.chessGame,
          after: edited,
        ),
        game: edited,
      );
  if (context.mounted) notifyCloudLibraryChanged(ref);
}

/// A title made from the details follows them; one the reader gave the game
/// stays.
@visibleForTesting
String libraryTitleAfterEdit({
  required String title,
  required ChessGame before,
  required ChessGame after,
}) {
  String named(ChessGame game) {
    String name(String key) {
      final value = game.metadata[key]?.toString().trim() ?? '';
      return value.isEmpty ? key : value;
    }

    return '${name('White')} vs ${name('Black')}';
  }

  final current = title.trim();
  // Pasted and imported games are titled with their tags as written.
  return current == savedGameTitle(before) || current == named(before)
      ? savedGameTitle(after)
      : title;
}
