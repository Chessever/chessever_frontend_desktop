import 'package:flutter/widgets.dart';

import 'package:chessever/desktop/widgets/desktop_dialog.dart';
import 'package:chessever/desktop/widgets/desktop_dialog_button.dart';
import 'package:chessever/theme/app_theme.dart';

enum LibraryRepeatChoice { addAll, addNew }

/// Asks what to do with games a database already holds: [repeats] of the
/// [total] about to be added. Null when the reader changes their mind.
Future<LibraryRepeatChoice?> showLibraryRepeatDialog(
  BuildContext context, {
  required String database,
  required int repeats,
  required int total,
}) {
  final fresh = total - repeats;
  final message =
      total == 1
          ? 'This game is already in "$database". Add it again?'
          : fresh == 0
          ? 'All $total games are already in "$database". Add them again?'
          : '$repeats of these $total games '
              '${repeats == 1 ? 'is' : 'are'} already in "$database".';
  return showDesktopDialog<LibraryRepeatChoice>(
    context,
    builder:
        (context) => Center(
          child: Container(
            width: 420,
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
            decoration: BoxDecoration(
              color: context.chessColors.panel,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: context.chessColors.divider),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Already here',
                  style: TextStyle(
                    color: context.chessColors.foreground,
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  message,
                  style: TextStyle(
                    color: context.chessColors.secondary,
                    fontSize: 13,
                    height: 1.5,
                  ),
                ),
                const SizedBox(height: 18),
                Wrap(
                  alignment: WrapAlignment.end,
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    DesktopDialogButton(
                      label: 'Cancel',
                      onPress: () => Navigator.of(context).pop(),
                    ),
                    DesktopDialogButton(
                      label: fresh == 0 ? 'Add again' : 'Add all $total',
                      onPress:
                          () => Navigator.of(
                            context,
                          ).pop(LibraryRepeatChoice.addAll),
                    ),
                    if (fresh > 0)
                      DesktopDialogButton(
                        label: 'Add $fresh new',
                        tone: DesktopDialogButtonTone.primary,
                        onPress:
                            () => Navigator.of(
                              context,
                            ).pop(LibraryRepeatChoice.addNew),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
  );
}
