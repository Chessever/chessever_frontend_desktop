@TestOn('browser')
library;

import 'package:chessever/desktop/state/appearance.dart';
import 'package:chessever/web/web_appearance.dart';
import 'package:chessever/web/web_unsupported_browser.dart' as fallback;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:web/web.dart' as web;

void main() {
  testWidgets('unsupported browser notice respects the page at startup', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 160);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final root = web.document.documentElement!;
    final original = root.getAttribute('data-theme');
    addTearDown(() {
      if (original == null) {
        root.removeAttribute('data-theme');
      } else {
        root.setAttribute('data-theme', original);
      }
    });
    for (final light in [true, false]) {
      root.setAttribute('data-theme', light ? 'light' : 'dark');
      await fallback.runChessEverWeb();
      await tester.pump(Duration.zero);
      await tester.pumpAndSettle();
      expect(find.text('This browser cannot run ChessEver.'), findsOneWidget);
      final advice = find.textContaining('Update your browser');
      await tester.ensureVisible(advice);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(
        tester.widget<Scaffold>(find.byType(Scaffold)).backgroundColor,
        light ? const Color(0xfff5f5f7) : const Color(0xff141416),
      );
    }
  });
  testWidgets(
    'page and picture in picture follow fixed and system brightness',
    (tester) async {
      final dispatcher = tester.platformDispatcher;
      addTearDown(dispatcher.clearPlatformBrightnessTestValue);
      final page = web.document.implementation.createHTMLDocument();
      final pip = web.document.implementation.createHTMLDocument();
      (pip.documentElement! as web.HTMLElement).style.setProperty(
        '--host',
        'preserved',
      );
      for (final name in [
        'theme-color',
        'color-scheme',
        'apple-mobile-web-app-status-bar-style',
      ]) {
        page.head!.appendChild(
          page.createElement('meta')..setAttribute('name', name),
        );
      }
      final container = ProviderContainer();
      addTearDown(container.dispose);
      container.listen(lightModeProvider, (_, light) {
        applyWebAppearance(page, light);
        applyPictureInPictureAppearance(pip, light);
      }, fireImmediately: true);

      void verify(bool light) {
        final scheme = light ? 'light' : 'dark';
        String? meta(String name) =>
            page.querySelector('meta[name="$name"]')?.getAttribute('content');
        expect(
          page.documentElement!.getAttribute('data-theme'),
          scheme,
          reason: container.read(themeModeProvider).name,
        );
        expect(meta('theme-color'), light ? '#f5f5f7' : '#141416');
        expect(meta('color-scheme'), scheme);
        expect(
          meta('apple-mobile-web-app-status-bar-style'),
          light ? 'default' : 'black',
        );
        final style = (pip.documentElement! as web.HTMLElement).style;
        expect(style.getPropertyValue('color-scheme'), scheme);
        expect(style.getPropertyValue('--host'), 'preserved');
        expect(style.height, '100%');
        expect(
          style.backgroundColor,
          light ? 'rgb(245, 245, 247)' : 'rgb(20, 20, 22)',
        );
      }

      final theme = container.read(themeModeProvider.notifier);
      dispatcher.platformBrightnessTestValue = Brightness.light;
      verify(false);
      theme.mirror(ThemeMode.system);
      await tester.pump(Duration.zero);
      verify(true);
      dispatcher.platformBrightnessTestValue = Brightness.dark;
      await tester.pump(Duration.zero);
      verify(false);
      theme.mirror(ThemeMode.light);
      await tester.pump(Duration.zero);
      verify(true);
      theme.mirror(ThemeMode.dark);
      await tester.pump(Duration.zero);
      verify(false);
    },
  );
}
