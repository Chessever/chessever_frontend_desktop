import 'package:chessever/desktop/panes/desktop_whats_new_home_pane.dart';
import 'package:chessever/desktop/panes/tournaments_pane.dart';
import 'package:chessever/desktop/shell/desktop_shell.dart';
import 'package:chessever/desktop/state/desktop_tabs.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('the updated guide fits and scrolls on a phone', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 600);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: DesktopWhatsNewHomePane(feedbackScreenshotKey: GlobalKey()),
        ),
      ),
    );
    final firstTip = find.text('Home and Events');
    final description = find.textContaining('Click or tap an event');
    expect(firstTip, findsOneWidget);
    expect(
      tester.getTopLeft(description).dy,
      greaterThan(tester.getBottomLeft(firstTip).dy),
    );

    await tester.dragUntilVisible(
      find.text('Ctrl/Cmd + Shift + F'),
      find.byType(SingleChildScrollView),
      const Offset(0, -200),
    );
    expect(find.text('Ctrl/Cmd + Shift + F').hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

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
