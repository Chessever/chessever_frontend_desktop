import 'dart:async';

import 'package:chessever/desktop/services/desktop_global_search_intent.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_hooks/flutter_hooks.dart';

/// Hand a confirmed Library catalog miss to the shell's normal global search.
///
/// With [forwardWhileTyping] a miss moves on by itself after a short pause.
/// The phone passes false: a pause between taps on its keyboard is ordinary,
/// and the search would take the rest of the word. There the keyboard's
/// Search key forwards the miss.
void useLibraryGlobalSearchFallback({
  required TextEditingController controller,
  required FocusNode focusNode,
  required String query,
  required bool catalogReady,
  required bool hasMatches,
  required Listenable submit,
  Object? scope,
  bool forwardWhileTyping = true,
}) {
  final context = useContext();
  final editing = useValueListenable(controller);
  useListenable(focusNode);
  final focused = focusNode.hasPrimaryFocus;
  final composing =
      editing.isComposingRangeValid && !editing.composing.isCollapsed;
  final forwarded = useRef(false);

  useEffect(() {
    forwarded.value = false;
    return null;
  }, [query]);

  useEffect(
    () {
      if (!catalogReady ||
          hasMatches ||
          !focused ||
          composing ||
          editing.text != query ||
          query.trim().length < 2 ||
          forwarded.value) {
        return null;
      }
      void forward() {
        if (forwarded.value ||
            !context.mounted ||
            !focusNode.hasPrimaryFocus ||
            controller.text != query ||
            (controller.value.isComposingRangeValid &&
                !controller.value.composing.isCollapsed) ||
            ModalRoute.of(context)?.isCurrent == false) {
          return;
        }
        forwarded.value = true;
        Actions.maybeInvoke(
          context,
          DesktopGlobalSearchIntent(initialQuery: query),
        );
      }

      // Let Enter bypass the pause without bypassing the Library check.
      submit.addListener(forward);
      final timer =
          forwardWhileTyping
              ? Timer(const Duration(milliseconds: 250), forward)
              : null;
      return () {
        timer?.cancel();
        submit.removeListener(forward);
      };
    },
    [
      query,
      editing.text,
      catalogReady,
      hasMatches,
      focused,
      composing,
      submit,
      scope,
      forwardWhileTyping,
    ],
  );
}
