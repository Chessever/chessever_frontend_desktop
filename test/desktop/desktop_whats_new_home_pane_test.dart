import 'package:chessever/desktop/panes/tournaments_pane.dart';
import 'package:chessever/desktop/shell/desktop_shell.dart';
import 'package:chessever/desktop/state/desktop_tabs.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('legacy How to use tab resolves safely to Home', () {
    final pane = resolveDesktopTabContent(
      const DesktopTab(
        id: 'how-to-use-test',
        kind: TabKind.howToUse,
        title: 'How to use',
      ),
      feedbackScreenshotKey: GlobalKey(),
    );

    expect(pane, isA<TournamentsPane>());
  });
}
