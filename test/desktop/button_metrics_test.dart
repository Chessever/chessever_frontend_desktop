import 'dart:io';

import 'package:chessever/desktop/widgets/desktop_dialog_button.dart';
import 'package:chessever/desktop/widgets/desktop_header_action_button.dart';
import 'package:chessever/desktop/widgets/desktop_quick_list_toggles.dart';
import 'package:chessever/desktop/widgets/desktop_search_field.dart';
import 'package:chessever/desktop/widgets/desktop_segmented_tabs.dart';
import 'package:chessever/desktop/widgets/desktop_toolbar_metrics.dart';
import 'package:chessever/desktop/widgets/desktop_toolbar_pill_button.dart';
import 'package:chessever/desktop/widgets/library/library_new_menu.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forui/forui.dart';

import 'support/phone_screenshots.dart';

/// Every button and control that sits beside another has one size
/// (DesktopButtonMetrics): primary, secondary, danger, menu, pill, toggle,
/// segmented and search share one height and one label baseline, and differ
/// only in colour. `BUTTON_SHOTS_DIR=<dir>` writes the Library header's
/// Import and New pair.
void main() {
  setUpAll(loadPhoneFonts);

  Future<void> pump(WidgetTester tester, Widget child) async {
    tester.view.devicePixelRatio = 2;
    tester.view.physicalSize = const Size(1600, 200);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.dark(),
        home: Scaffold(
          backgroundColor: kBackgroundColor,
          body: RepaintBoundary(
            key: phoneShotKey,
            child: ColoredBox(
              color: kBackgroundColor,
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Align(alignment: Alignment.topLeft, child: child),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('the Library header pair: Import and New match', (tester) async {
    // Library Home's header, as library_pane.dart lays it out.
    await pump(
      tester,
      Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 10,
        children: [
          SizedBox(
            height: DesktopButtonMetrics.height,
            child: DesktopHeaderActionButton(
              label: 'Import',
              icon: FIcons.upload,
              onPress: () {},
            ),
          ),
          LibraryNewMenu(
            compact: false,
            onNewFolder: () {},
            onNewDatabase: () {},
            onPastePgn: () {},
          ),
        ],
      ),
    );
    final shots = Platform.environment['BUTTON_SHOTS_DIR'];
    if (shots != null) await capturePhoneShot(tester, shots, 'library-header');
    final import = tester.getRect(find.byType(DesktopHeaderActionButton));
    final add = tester.getRect(find.byType(LibraryNewMenu));
    expect(import.height, DesktopButtonMetrics.height);
    expect(add.height, DesktopButtonMetrics.height);
    expect(add.top, import.top);
    expect(
      tester.getCenter(find.text('New')).dy,
      closeTo(tester.getCenter(find.text('Import')).dy, 0.5),
    );
  });

  testWidgets('every kind of button shares one height and baseline', (
    tester,
  ) async {
    await pump(
      tester,
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          DesktopDialogButton(
            label: 'Primary',
            icon: FIcons.check,
            tone: DesktopDialogButtonTone.primary,
            onPress: () {},
          ),
          DesktopDialogButton(label: 'Secondary', onPress: () {}),
          DesktopDialogButton(
            label: 'Danger',
            tone: DesktopDialogButtonTone.danger,
            onPress: () {},
          ),
          DesktopHeaderActionButton(
            label: 'Header',
            icon: FIcons.upload,
            onPress: () {},
          ),
          DesktopToolbarPillButton(
            label: 'Pill',
            icon: FIcons.plus,
            onPress: () {},
          ),
          DesktopLiveFirstButton(pressed: false, onPress: () {}),
          DesktopSegmentButton(label: 'Segment', onPress: () {}),
          DesktopSegmentedTabs<int>(
            tabs: const [
              DesktopSegmentedTab(value: 0, label: 'Tab one'),
              DesktopSegmentedTab(value: 1, label: 'Tab two'),
            ],
            selected: 0,
            onChanged: (_) {},
          ),
          DesktopHeaderIconButton(
            icon: FIcons.settings,
            tooltip: 'Settings',
            onPress: () {},
          ),
          SizedBox(
            width: 200,
            child: DesktopSearchField(
              controller: TextEditingController(),
              onChanged: (_) {},
            ),
          ),
        ],
      ),
    );
    for (final type in [
      DesktopDialogButton,
      DesktopHeaderActionButton,
      DesktopToolbarPillButton,
      DesktopLiveFirstButton,
      DesktopSegmentButton,
      DesktopSegmentedTabs<int>,
      DesktopHeaderIconButton,
      DesktopSearchField,
    ]) {
      for (final element in find.byType(type).evaluate()) {
        expect(
          tester.getSize(find.byWidget(element.widget)).height,
          DesktopButtonMetrics.height,
          reason: '$type',
        );
      }
    }
    // The labels of the buttons (one font size, line height 1) centre on
    // the same line.
    final line = tester.getCenter(find.text('Primary')).dy;
    for (final label in ['Secondary', 'Danger', 'Header', 'Pill']) {
      expect(tester.getCenter(find.text(label)).dy, closeTo(line, 0.5));
    }
  });
}
