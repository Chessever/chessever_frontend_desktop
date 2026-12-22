import 'package:chessever/desktop/panes/board_editor_pane.dart';
import 'package:chessever/desktop/shell/compact_web_layout.dart';
import 'package:chessever/providers/board_settings_provider_new.dart';
import 'package:chessground/chessground.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forui/forui.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'support/phone_screenshots.dart';

class _Settings extends BoardSettingsNotifierNew {
  @override
  Future<BoardSettingsNew> build() async => const BoardSettingsNew();
}

void main() {
  setUpAll(loadPhoneFonts);

  for (final (size, board) in const [
    (Size(375, 700), 325.0),
    (Size(320, 568), 220.0),
    (Size(740, 360), 210.0),
  ]) {
    testWidgets('the full-page editor fits a ${size.width}x${size.height} '
        'phone', (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [boardSettingsProviderNew.overrideWith(_Settings.new)],
          child: MaterialApp(
            home: FTheme(
              data: FThemes.zinc.dark,
              child: const Scaffold(
                body: CompactWebLayout(enabled: true, child: BoardEditorPane()),
              ),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(seconds: 1));
      expect(tester.takeException(), isNull);
      final squares = find.byWidgetPredicate(
        (widget) => widget is Chessboard || widget is ChessboardEditor,
      );
      expect(squares, findsOneWidget);
      expect(tester.getSize(squares).width, greaterThanOrEqualTo(board));
      expect(
        (Offset.zero & size).contains(tester.getRect(squares).topLeft) &&
            tester.getRect(squares).right <= size.width &&
            tester.getRect(squares).bottom <= size.height,
        isTrue,
      );
      // The setup is in reach, and nothing is squeezed beside the board.
      expect(find.text('Setup').hitTestable(), findsOneWidget);
      expect(find.text('Reset'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
    });
  }
}
