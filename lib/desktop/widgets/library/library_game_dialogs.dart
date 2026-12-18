import 'package:flutter/material.dart';
import 'package:forui/forui.dart';

import 'package:chessever/desktop/widgets/desktop_scroll_controller.dart';
import 'package:chessever/desktop/widgets/desktop_dialog.dart';
import 'package:chessever/desktop/widgets/desktop_dialog_button.dart';
import 'package:chessever/desktop/widgets/event_info_popover.dart';
import 'package:chessever/repository/library/models/saved_analysis.dart';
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
          data: context.chessColors.forui,
          child: Center(
            child: Container(
              width: 420,
              padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
              decoration: BoxDecoration(
                color: context.chessColors.panel,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: context.chessColors.divider),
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
                      const Icon(
                        Icons.delete_forever_outlined,
                        color: Color(0xFFEB5757),
                        size: 18,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'Delete $title?',
                          style: TextStyle(
                            color: context.chessColors.foreground,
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
                      color: context.chessColors.secondary,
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

/// Right-click → "Game info" on a **cloud** database row: shows every PGN tag the
/// saved analysis kept, reusing the same body as the local-database and board
/// surfaces so headers render identically everywhere.
///
/// Cloud rows are library records, not files: the row's `chessGame.metadata` is
/// the authoritative header set, exactly what Copy PGN / Export write out.
Future<void> showSavedAnalysisGameInfoDialog(
  BuildContext context, {
  required SavedAnalysis analysis,
}) {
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
