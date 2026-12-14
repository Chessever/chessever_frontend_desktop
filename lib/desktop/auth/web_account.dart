import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import 'package:chessever/desktop/auth/desktop_guest_upgrade_dialog.dart';
import 'package:chessever/desktop/services/auth/desktop_guest_upgrade.dart';
import 'package:chessever/desktop/widgets/desktop_dialog_button.dart';

export 'package:chessever/desktop/auth/web_visitor.dart';

bool get needsWebAccount => kIsWeb && !desktopCurrentUserIsPermanent();

bool webStudyNeedsAccount({
  required int ply,
  required bool publicOrSavedGame,
}) => !publicOrSavedGame && ply >= 20;

Future<bool>? _pending;
Future<bool> requestWebAccount(BuildContext context, String action) {
  if (!needsWebAccount) return Future.value(true);
  // Held shortcuts and repeated taps must not queue dialogs or replay twice.
  if (_pending != null) return Future.value(false);
  return _pending = showDesktopAccountSignIn(
    context,
    surface: 'web_account',
    title: 'Sign in to $action',
    message:
        'Use Google or Apple to continue. You can also keep browsing without signing in.',
  ).whenComplete(() => _pending = null);
}

class WebAccountButton extends StatelessWidget {
  const WebAccountButton(this.action, {super.key});
  final String action;
  @override
  Widget build(BuildContext context) => Center(
    child: DesktopDialogButton(
      label: 'Sign in to $action',
      onPress: () => requestWebAccount(context, action),
    ),
  );
}
