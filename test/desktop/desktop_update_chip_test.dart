import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forui/forui.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/services/desktop_updater.dart';
import 'package:chessever/desktop/widgets/desktop_update_chip.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    // Check the chip's width using the app font instead of the square test glyphs.
    for (final family in [
      'Geist',
      FThemes.zinc.dark.typography.defaultFontFamily,
    ]) {
      final loader = FontLoader(family)
        ..addFont(rootBundle.load('assets/fonts/Geist-VariableFont_wght.ttf'));
      await loader.load();
    }
  });

  const update = DesktopUpdateState.available(
    version: '23.14.3+972',
    releaseNotes: 'NEW: Chessever 23.14.3+972 is available.',
    tier: DesktopUpdateTier.patch,
  );

  for (final manual in [false, true]) {
    testWidgets('compact update action and popover, manual=$manual', (
      tester,
    ) async {
      final state = DesktopUpdaterService.instance.state;
      final initial = state.value;
      addTearDown(() => state.value = initial);
      state.value = const DesktopUpdateState.idle();
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: ThemeData(fontFamily: 'Geist'),
            home: const Scaffold(body: Center(child: DesktopUpdateChip())),
          ),
        ),
      );
      expect(find.text('Update'), findsNothing);
      state.value =
          manual
              ? update.copyManualDownloadRequired(
                message: 'Download 23.14.3+972',
                manualDownloadUrl: 'https://chessever.com/desktop',
              )
              : update.copyDownloaded();
      await tester.pumpAndSettle();
      expect(find.text('Update'), findsOneWidget);
      expect(
        tester.getSize(find.byType(DesktopUpdateChip)).width,
        lessThan(100),
      );
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer();
      await mouse.moveTo(tester.getCenter(find.text('Update')));
      await tester.pumpAndSettle();
      expect(
        find.text(manual ? 'Manual update required' : 'Update available'),
        findsOneWidget,
      );
      expect(
        find.text(manual ? 'Open download page' : 'Restart & Update'),
        findsOneWidget,
      );
      expect(find.textContaining(update.version), findsNothing);
      await mouse.removePointer();
      await tester.pump(const Duration(milliseconds: 250));
      await tester.pumpAndSettle();
    });
  }
}
