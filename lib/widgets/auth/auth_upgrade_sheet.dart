import 'package:chessever/desktop/auth/desktop_guest_upgrade_dialog.dart';
import 'package:chessever/desktop/auth/visitor_gate.dart';
import 'package:flutter/widgets.dart';

/// Offers a guest the desktop sign-in (Google or Apple).
///
/// Returns `true` when the window ends up acting for a permanent,
/// non-anonymous account, including when it already was one.
///
/// With [gate] (and always in the browser) this is the visitor sheet, with
/// that action's catalog copy.
Future<bool> showAuthUpgradeSheet({
  required BuildContext context,
  VisitorGateAction? gate,
  VisitorGateAbout? about,
}) {
  if (gate != null) return showVisitorGateSheet(context, gate, about: about);
  return showDesktopAccountSignIn(
    context,
    surface: 'auth_upgrade',
    title: 'Sign in',
    message:
        'A free account keeps your favorites, databases and analysis safe '
        'on every device.',
  );
}

/// Guests are ordinary free accounts, so nothing a free user can do is
/// blocked here. This matches mobile, where this guard also always allows.
/// The account requirements that do exist (purchasing, Botvinnik) are
/// enforced at those entry points instead.
///
/// Kept async so existing call sites stay unchanged.
Future<bool> requireFullAuthGuard(BuildContext context) async => true;
