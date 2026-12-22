import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:chessever/desktop/shell/desktop_shell.dart';

void main() {
  test('global search chords remain reserved from board remapping', () {
    expect(
      isReservedDesktopGlobalSearchShortcut(
        const SingleActivator(LogicalKeyboardKey.keyF, meta: true),
      ),
      isTrue,
    );
    expect(
      isReservedDesktopGlobalSearchShortcut(
        const SingleActivator(LogicalKeyboardKey.keyF, control: true),
      ),
      isTrue,
    );
    expect(
      isReservedDesktopGlobalSearchShortcut(
        const SingleActivator(LogicalKeyboardKey.keyF),
      ),
      isFalse,
    );
  });

  group('desktop Backspace navigation shortcut guard', () {
    test('does nothing when the active tab has no back route', () {
      expect(
        shouldHandleDesktopBackspaceNavigation(
          canGoBack: false,
          primaryFocus: null,
        ),
        isFalse,
      );
    });
  });
}
