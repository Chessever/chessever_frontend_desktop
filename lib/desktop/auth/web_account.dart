import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import 'package:chessever/desktop/auth/visitor_gate.dart';
import 'package:chessever/desktop/services/auth/desktop_guest_upgrade.dart';
import 'package:chessever/desktop/widgets/desktop_dialog_button.dart';

export 'package:chessever/desktop/auth/visitor_gate.dart'
    show VisitorGateAction, requestVisitorGate;
export 'package:chessever/desktop/auth/web_visitor.dart';

bool get needsWebAccount => kIsWeb && !desktopCurrentUserIsPermanent();

bool webStudyNeedsAccount({
  required int ply,
  required bool publicOrSavedGame,
}) => !publicOrSavedGame && ply >= 20;

/// Older free-text form of [requestVisitorGate]: [action] ("save favorite
/// events") is mapped onto its [VisitorGateAction]. An action outside the
/// catalog keeps a "Sign in to [action]" title over the generic copy.
Future<bool> requestWebAccount(BuildContext context, String action) {
  final gate = VisitorGateAction.fromLegacy(action);
  return requestVisitorGate(
    context,
    gate,
    title: gate == VisitorGateAction.generic ? 'Sign in to $action' : null,
  );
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
