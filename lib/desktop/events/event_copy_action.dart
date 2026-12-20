import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:forui/forui.dart';

import 'package:chessever/desktop/widgets/desktop_feedback_transition.dart';
import 'package:chessever/desktop/widgets/desktop_keyboard_action.dart';
import 'package:chessever/desktop/widgets/desktop_tooltip.dart';
import 'package:chessever/theme/app_theme.dart';

enum _CopyState { ready, copying, copied, failed }

/// A local confirmation keeps the visitor's attention on the share action.
/// A denied browser clipboard request offers an immediate way to try again.
class EventCopyAction extends HookWidget {
  const EventCopyAction({super.key, required this.link});

  final Uri link;

  @override
  Widget build(BuildContext context) {
    final state = useState(_CopyState.ready);
    useEffect(() {
      if (state.value != _CopyState.copied) return null;
      final reset = Timer(const Duration(seconds: 2), () {
        state.value = _CopyState.ready;
      });
      return reset.cancel;
    }, [state.value]);

    Future<void> copy() async {
      if (state.value == _CopyState.copying) return;
      state.value = _CopyState.copying;
      try {
        await Clipboard.setData(ClipboardData(text: link.toString()));
        if (context.mounted) state.value = _CopyState.copied;
      } on Exception {
        if (context.mounted) state.value = _CopyState.failed;
      }
    }

    final failed = state.value == _CopyState.failed;
    final label = failed ? 'Try copying again' : 'Copy event link';
    final (message, icon) = switch (state.value) {
      _CopyState.ready => ('', FIcons.link),
      _CopyState.copying => ('Copying…', FIcons.link),
      _CopyState.copied => ('Event link copied', FIcons.check),
      _CopyState.failed => ('Couldn’t copy link. Try again.', FIcons.refreshCw),
    };
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(
          child: Semantics(
            liveRegion: true,
            child: DesktopFeedbackTransition(
              change: state.value,
              child: Text(
                message,
                overflow: TextOverflow.ellipsis,
                maxLines: 1,
                style: TextStyle(
                  color:
                      failed
                          ? context.chessColors.highlight
                          : context.chessColors.secondary,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 6),
        DesktopTooltip(
          message: label,
          child: DesktopKeyboardAction(
            label: label,
            onPress: copy,
            focusRingRadius: 6,
            child: SizedBox.square(
              dimension: 36,
              child: DesktopFeedbackTransition(
                change: icon,
                child: Icon(
                  icon,
                  size: 17,
                  color:
                      state.value == _CopyState.ready
                          ? context.chessColors.secondary
                          : context.chessColors.accent,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
