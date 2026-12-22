import 'package:flutter/material.dart';

import 'package:chessever/desktop/desktop_app.dart'
    show desktopRootNavigatorKey;
import 'package:chessever/desktop/widgets/desktop_dialog_button.dart';
import 'package:chessever/desktop/widgets/desktop_modal.dart';
import 'package:chessever/theme/app_theme.dart';

/// Asks before the Update button reloads a page that would lose something.
/// Without a page to ask on, the answer is no.
Future<bool> confirmWebUpdate(List<String> losses) async {
  final context = desktopRootNavigatorKey.currentContext;
  if (context == null || !context.mounted) return false;
  final confirmed = await showDesktopModal<bool>(
    context,
    title: 'Update ChessEver',
    maxWidth: 400,
    maxHeight: 420,
    builder:
        (context) => SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(18, 18, 18, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                '${losses.join(' ')} Update anyway?',
                style: TextStyle(
                  color: context.chessColors.secondary,
                  fontSize: 14,
                  height: 1.4,
                ),
              ),
              const SizedBox(height: 18),
              Wrap(
                alignment: WrapAlignment.end,
                spacing: 10,
                runSpacing: 10,
                children: [
                  DesktopDialogButton(
                    label: 'Update anyway',
                    onPress: () => Navigator.of(context).pop(true),
                    tone: DesktopDialogButtonTone.secondary,
                  ),
                  DesktopDialogButton(
                    label: 'Not now',
                    onPress: () => Navigator.of(context).pop(false),
                    tone: DesktopDialogButtonTone.primary,
                  ),
                ],
              ),
            ],
          ),
        ),
  );
  return confirmed == true;
}
