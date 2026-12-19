import 'package:flutter/widgets.dart';
import 'package:forui/forui.dart';

import 'package:chessever/desktop/widgets/desktop_feedback_transition.dart';
import 'package:chessever/desktop/widgets/desktop_keyboard_action.dart';
import 'package:chessever/theme/app_theme.dart';

/// A live board keeps this slot when the reader steps into history. The
/// existing Last move shortcut and the button here use the same live tip.
class DesktopBroadcastPosition extends StatelessWidget {
  const DesktopBroadcastPosition({
    super.key,
    this.onReturnLive,
    this.position = '',
  });

  final String position;

  final VoidCallback? onReturnLive;

  @override
  Widget build(BuildContext context) {
    final review = onReturnLive != null;
    final color = review ? kPrimaryColor : kGreenColor2;
    final indicator = Container(
      width: 76,
      height: 36,
      alignment: Alignment.center,
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: review ? .12 : .07),
        borderRadius: BorderRadius.circular(7),
        border: Border.all(color: color.withValues(alpha: review ? .5 : .18)),
      ),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          spacing: 1,
          children: [
            if (review)
              const Text(
                'Replay',
                style: TextStyle(
                  fontSize: 11,
                  height: 1.1,
                  fontWeight: FontWeight.w500,
                  color: kWhiteColor70,
                ),
              ),
            Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 4,
              children: [
                Icon(FIcons.radio, size: 14, color: color),
                Text(
                  review ? 'Go live' : 'Live',
                  style: TextStyle(
                    fontSize: 12,
                    height: 1.1,
                    fontWeight: FontWeight.w700,
                    color: color,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
    return DesktopFeedbackTransition(
      // Ordinary clock/engine updates and incoming live moves stay quiet.
      change: review ? position : null,
      child:
          review
              ? DesktopKeyboardAction(
                label: 'Reviewing an earlier position. Return to live game',
                focusRingRadius: 7,
                onPress: onReturnLive,
                child: indicator,
              )
              : Semantics(
                container: true,
                label: 'Following the live game',
                excludeSemantics: true,
                child: indicator,
              ),
    );
  }
}
