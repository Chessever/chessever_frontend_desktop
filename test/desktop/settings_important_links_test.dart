import 'package:chessever/desktop/services/desktop_web_location.dart';
import 'package:chessever/desktop/site_pages/site_page_model.dart';
import 'package:chessever/desktop/panes/settings_pane.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

void main() {
  testWidgets('Settings lists every footer link and opens landing pages in '
      'the app', (tester) async {
    tester.view.physicalSize = const Size(900, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        child: WidgetsApp(
          color: const Color(0xFF141416),
          builder:
              (_, _) =>
                  const SingleChildScrollView(child: SettingsImportantLinks()),
        ),
      ),
    );
    final labels = [
      for (final (_, links) in SettingsImportantLinks.groups)
        for (final (label, _) in links) label,
    ];
    for (final label in [
      'Followchess alternative',
      'ChessEver on every platform',
      'ChessBase alternative',
      'About',
      'FAQ',
      'Privacy policy',
      'Terms of use',
      'Gift Premium',
      'iOS',
      'Android',
      'macOS',
      'Windows',
      'Linux',
      'Chrome',
      'ChatGPT',
      'Discord',
      'Contact',
      'ChessEver website',
    ]) {
      expect(labels, contains(label));
      expect(find.text(label).hitTestable(), findsOneWidget, reason: label);
    }
    final locations = ProviderScope.containerOf(
      tester.element(find.byType(SettingsImportantLinks)),
    );
    for (final page in SitePage.landingPages) {
      await tester.tap(find.text(page.label));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();
      expect(locations.read(desktopWebLocationProvider), page.path);
    }
  });
}
