import 'dart:io';

import 'package:chessever/desktop/site_pages/site_page_model.dart';
import 'package:chessever/desktop/site_pages/site_page_registry.dart';
import 'package:chessever/desktop/site_pages/site_page_view.dart';
import 'package:chessever/desktop/site_pages/site_page_state.dart';
import 'package:chessever/desktop/widgets/desktop_keyboard_action.dart';
import 'package:chessever/l10n/app_localizations.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'support/phone_screenshots.dart';

Future<List<Uri>> _show(
  WidgetTester tester,
  SitePage page, {
  Size size = const Size(390, 760),
  String? location,
  ProviderContainer? container,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final urls = <Uri>[];
  final scope = container ?? ProviderContainer();
  if (container == null) addTearDown(scope.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: scope,
      child: WidgetsApp(
        color: kBackgroundColor,
        debugShowCheckedModeBanner: false,
        textStyle: const TextStyle(fontFamily: 'Geist', color: kWhiteColor),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        pageRouteBuilder:
            <T>(settings, builder) => PageRouteBuilder<T>(
              settings: settings,
              pageBuilder: (context, _, _) => builder(context),
            ),
        home: RepaintBoundary(
          key: phoneShotKey,
          child: SitePageView(
            document: sitePageDocument(page),
            tabId: container == null ? null : 't',
            location: location == null ? null : Uri.parse(location),
            onOpenLink: (_, url) async {
              urls.add(url);
            },
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  addTearDown(() => tester.pump(const Duration(milliseconds: 300)));
  return urls;
}

Future<void> _tap(WidgetTester tester, String text) async {
  final button = find.text(text);
  await tester.ensureVisible(button);
  await tester.pumpAndSettle();
  await tester.tap(button);
  await tester.pumpAndSettle();
}

Finder _picture(String match) => find.byWidgetPredicate(
  (w) => w is Image && (w.semanticLabel?.contains(match) ?? false),
);

void main() {
  final shots = Platform.environment['PHONE_SHOTS_DIR'];
  for (final page in [SitePage.mobile, SitePage.desktop, SitePage.download]) {
    for (final size in [
      const Size(320, 530),
      const Size(390, 760),
      const Size(740, 360),
      const Size(1240, 840),
    ]) {
      testWidgets('${page.name} adapts to $size', (tester) async {
        if (shots != null) await tester.runAsync(loadPhoneFonts);
        await _show(tester, page, size: size);
        expect(find.byType(DesktopKeyboardAction), findsWidgets);
        expect(tester.takeException(), isNull);
        if (page == SitePage.download) {
          final stores = tester.getTopLeft(find.text('App Store')).dy;
          final installers = tester.getTopLeft(find.text('Windows')).dy;
          expect(stores < installers, size.width != 1240);
        }
        if (shots != null && [390, 1240].contains(size.width)) {
          await capturePhoneShot(
            tester,
            shots,
            '${page.name}-${size.width.toInt()}',
          );
        }
      });
    }
  }

  testWidgets(
    'mobile gallery switches by touch, tap and zoom without navigating away',
    (tester) async {
      final opened = await _show(tester, SitePage.mobile);
      expect(_picture('mobile game analysis'), findsOneWidget);
      await tester.ensureVisible(find.byType(PageView));
      await tester.pumpAndSettle();
      await tester.drag(find.byType(PageView), const Offset(-265, 0));
      await tester.pumpAndSettle();
      expect(_picture('multiple boards'), findsOneWidget);
      await _tap(tester, 'Events');
      expect(_picture('tournament feed'), findsOneWidget);
      await tester.ensureVisible(_picture('tournament feed'));
      await tester.pumpAndSettle();
      await tester.tap(_picture('tournament feed'));
      await tester.pumpAndSettle();
      expect(find.text('Close'), findsOneWidget);
      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();
      expect(opened, isEmpty);
      await _tap(tester, 'App Store');
      await _tap(tester, 'Google Play');
      expect(opened.map((url) => url.toString()), [
        'https://apps.apple.com/us/app/chessever/id6752567269',
        'https://play.google.com/store/apps/details?id=com.chessEver.app',
      ]);
    },
  );

  testWidgets(
    'desktop gallery and install action keep the page and all four downloads',
    (tester) async {
      final opened = await _show(tester, SitePage.desktop);
      expect(_picture('Game Report'), findsOneWidget);
      await _tap(tester, 'Players');
      expect(_picture('Build Tree'), findsOneWidget);
      await _tap(tester, 'Openings');
      expect(_picture('opening tree'), findsOneWidget);
      await _tap(tester, 'Download ChessEver Desktop');
      expect(opened, isEmpty);
      expect(
        find.text('Install ChessEver Desktop.').hitTestable(),
        findsOneWidget,
      );
      for (final label in [
        'macOS · Apple Silicon',
        'macOS · Intel',
        'Windows',
        'Linux',
      ]) {
        await _tap(tester, label);
      }
      expect(opened.map((url) => url.pathSegments.last), [
        'Chessever.dmg',
        'Chessever-intel.dmg',
        'Chessever-Setup.exe',
        'Chessever.deb',
      ]);
    },
  );

  testWidgets(
    'phone uses the stores first and a platform link promotes its installer',
    (tester) async {
      final c = ProviderContainer();
      addTearDown(c.dispose);
      final opened = await _show(tester, SitePage.download, container: c);
      double top(String label) => tester.getTopLeft(find.text(label)).dy;
      expect(top('App Store'), lessThan(top('Windows')));
      for (final hint in ['windows', 'linux', 'macos', 'unknown']) {
        c.read(desktopSitePageLocationByTabIdProvider.notifier).state = {
          't': Uri.parse('/download/app?platform=$hint'),
        };
        await tester.pumpAndSettle();
        final first = switch (hint) {
          'windows' => 'Windows',
          'linux' => 'Linux',
          'macos' => 'macOS · Apple Silicon',
          _ => 'App Store',
        };
        for (final other in [
          'App Store',
          'macOS · Apple Silicon',
          'macOS · Intel',
          'Windows',
          'Linux',
        ]) {
          expect(top(first), lessThanOrEqualTo(top(other)));
        }
      }
      await _tap(tester, 'About ChessEver Mobile');
      await _tap(tester, 'About ChessEver Desktop');
      expect(opened.map((u) => u.path), ['/mobile', '/desktop']);
    },
  );
}
