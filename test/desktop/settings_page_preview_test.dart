// Renders the Settings page at the three reference widths in each account
// state and checks it lays out without overflow. With SETTINGS_PREVIEW_DIR
// set, it also writes a PNG of every case there for design review:
//
//   SETTINGS_PREVIEW_DIR=/tmp/settings flutter test \
//     test/desktop/settings_page_preview_test.dart
import 'dart:io';
import 'dart:ui' as ui;

import 'package:chessever/desktop/panes/settings_pane.dart';
import 'package:chessever/revenue_cat_service/subscribe_state.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forui/forui.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'settings_page_test_support.dart';

final _outDir = Platform.environment['SETTINGS_PREVIEW_DIR'];
const _shot = ValueKey('settings-shot');

Future<void> _loadFonts() async {
  final inter = FontLoader(FThemes.zinc.dark.typography.defaultFontFamily);
  for (final weight in ['Regular', 'Medium', 'SemiBold', 'Bold']) {
    inter.addFont(
      rootBundle.load('packages/forui/assets/fonts/inter/Inter-$weight.ttf'),
    );
  }
  await inter.load();
  final icons = FontLoader('MaterialIcons')
    ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'));
  await icons.load();
  // Keycap glyphs (⌘ ⇧ ⌥) that Inter lacks; the desktop app draws them
  // with the system font. Local previews only.
  final symbols = File('/System/Library/Fonts/Apple Symbols.ttf');
  if (symbols.existsSync()) {
    final loader = FontLoader('PreviewSymbols')
      ..addFont(Future.value(ByteData.sublistView(symbols.readAsBytesSync())));
    await loader.load();
  }
}

ThemeData get _theme => AppTheme.darkTheme.copyWith(
  textTheme: AppTheme.darkTheme.textTheme.apply(
    fontFamily: FThemes.zinc.dark.typography.defaultFontFamily,
    fontFamilyFallback: const ['PreviewSymbols'],
  ),
);

Future<void> pumpSettings(
  WidgetTester tester, {
  required Size size,
  required SettingsPreviewState state,
  double pixelRatio = 1,
  SettingsSectionId? initialSection,
}) async {
  tester.view.physicalSize = size * pixelRatio;
  tester.view.devicePixelRatio = pixelRatio;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: settingsPreviewOverrides(state),
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: _theme,
        home: Scaffold(
          backgroundColor: kBackgroundColor,
          body: DefaultTextStyle.merge(
            style: TextStyle(
              fontFamily: FThemes.zinc.dark.typography.defaultFontFamily,
              fontFamilyFallback: const ['PreviewSymbols'],
            ),
            child: RepaintBoundary(
              key: _shot,
              child: SettingsPane(initialSection: initialSection),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  // Decode every asset image (board textures, pieces) for real.
  await tester.runAsync(() async {
    for (final element in find.byType(Image).evaluate()) {
      final image = (element.widget as Image).image;
      await precacheImage(image, element);
    }
    await Future<void>.delayed(const Duration(milliseconds: 300));
  });
  await tester.pumpAndSettle();
}

Future<void> _capture(WidgetTester tester, String name, double ratio) async {
  final dir = _outDir;
  if (dir == null) return;
  final boundary = tester.renderObject<RenderRepaintBoundary>(
    find.byKey(_shot),
  );
  await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: ratio);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    Directory(dir).createSync(recursive: true);
    File('$dir/$name.png').writeAsBytesSync(bytes!.buffer.asUint8List());
  });
}

void main() {
  setUpAll(_loadFonts);
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    settingsWrites.clear();
  });

  // Pane widths: a 1280 window with the app sidebar open leaves ~1000 for
  // the page; at 768 and 375 the web shell gives the page the full width.
  const widths = {'1280': 1000.0, '768': 768.0, '375': 375.0};
  const states = {
    'signed-out': SettingsPreviewState(
      account: SettingsPreviewAccount.signedOut,
    ),
    'free': SettingsPreviewState(),
    'premium': SettingsPreviewState(account: SettingsPreviewAccount.premium),
  };

  for (final MapEntry(key: label, value: width) in widths.entries) {
    for (final MapEntry(key: name, value: state) in states.entries) {
      testWidgets('Settings at $label px, $name: whole page lays out', (
        tester,
      ) async {
        // Tall enough to hold the whole page, so one image shows it all.
        await pumpSettings(
          tester,
          size: Size(width, width < 700 ? 9800 : 7000),
          state: state,
        );
        expect(tester.takeException(), isNull);
        await _capture(tester, 'settings-$label-$name-full', 1);
      });
    }
    testWidgets('Settings at $label px, premium: first screen', (tester) async {
      await pumpSettings(
        tester,
        size: Size(width, width < 700 ? 812 : 860),
        state: const SettingsPreviewState(
          account: SettingsPreviewAccount.premium,
        ),
        pixelRatio: 2,
      );
      expect(tester.takeException(), isNull);
      await _capture(tester, 'settings-$label-premium-viewport', 2);
    });
  }

  testWidgets('Settings at 768 px shows the jump control once scrolled', (
    tester,
  ) async {
    await pumpSettings(
      tester,
      size: const Size(768, 860),
      state: const SettingsPreviewState(),
      pixelRatio: 2,
      initialSection: SettingsSectionId.analysis,
    );
    expect(find.text('Analysis'), findsWidgets);
    await _capture(tester, 'settings-768-free-scrolled', 2);
  });

  testWidgets('Premium paid in the phone app shows where to manage it', (
    tester,
  ) async {
    await pumpSettings(
      tester,
      size: const Size(1000, 860),
      pixelRatio: 2,
      initialSection: SettingsSectionId.account,
      state: SettingsPreviewState(
        account: SettingsPreviewAccount.premium,
        subscription: SubscriptionState(
          isSubscribed: true,
          expirationDate: DateTime(2027, 2, 3),
          willRenew: false,
          provider: 'apple',
        ),
      ),
    );
    expect(find.text('Manage in the App Store'), findsOneWidget);
    expect(find.textContaining('Ends Feb 3, 2027'), findsOneWidget);
    await _capture(tester, 'settings-1280-premium-apple-ending', 2);
  });

  testWidgets('a guest sees sign-in and only the guest delete action', (
    tester,
  ) async {
    await pumpSettings(
      tester,
      size: const Size(1000, 860),
      pixelRatio: 2,
      initialSection: SettingsSectionId.account,
      state: const SettingsPreviewState(account: SettingsPreviewAccount.guest),
    );
    expect(find.text('Guest'), findsOneWidget);
    expect(find.text('Delete guest account…'), findsOneWidget);
    expect(find.text('Sign out…'), findsNothing);
    await _capture(tester, 'settings-1280-guest-account', 2);
  });
}
