import 'package:chessever/desktop/news/news_rich_blocks.dart';
import 'package:chessever/desktop/shell/phone_web_home.dart';
import 'package:chessever/desktop/widgets/tempo_icon.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:chessever/desktop/widgets/desktop_dialog.dart';
import 'package:chessever/desktop/panes/settings_pane.dart';
import 'package:chessever/desktop/state/appearance.dart';
import 'package:chessever/desktop/widgets/desktop_sidebar_footer.dart';
import 'package:chessever/providers/app_version_provider.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forui/forui.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'settings_page_test_support.dart';

void main() {
  test('navigation preserves dark colours and keeps blue labels legible', () {
    const dark = ChessColors.dark;
    expect(dark.navigationSurface, dark.panel);
    expect(dark.navigationLabel, dark.secondary);
    expect(dark.navigationTitle, dark.foreground);
    expect(dark.navigationEdge, dark.divider);
    expect(dark.navigationHover, dark.hover);
    expect(dark.navigationSelected, dark.accent.withValues(alpha: .10));
    expect(dark.navigationActiveInk, dark.accent);

    const light = ChessColors.light;
    for (final (ink, fill) in [
      (light.navigationLabel, light.navigationSurface),
      (light.navigationLabel, light.navigationHover),
      (light.navigationTitle, light.navigationEdge),
      (light.navigationActiveInk, light.navigationSelected),
    ]) {
      expect(
        (fill.computeLuminance() + .05) / (ink.computeLuminance() + .05),
        greaterThanOrEqualTo(4.5),
      );
    }
  });

  test(
    'small labels remain legible on plain, hovered and selected surfaces',
    () {
      for (final colors in [ChessColors.dark, ChessColors.light]) {
        for (final surface in [
          colors.background,
          colors.panel,
          colors.hover,
          Color.alphaBlend(colors.accent.withValues(alpha: .18), colors.panel),
          Color.alphaBlend(
            colors.metadata.withValues(alpha: .09),
            colors.panel,
          ),
        ]) {
          final ink = colors.metadata.computeLuminance() + .05;
          final fill = surface.computeLuminance() + .05;
          expect(
            ink > fill ? ink / fill : fill / ink,
            greaterThanOrEqualTo(4.5),
          );
        }
      }
    },
  );

  testWidgets('reader, dock and rapid icon follow live theme changes', (
    tester,
  ) async {
    for (final light in [false, true, false]) {
      final colors = light ? ChessColors.light : ChessColors.dark;
      await tester.pumpWidget(
        MaterialApp(
          theme: light ? AppTheme.lightTheme : AppTheme.darkTheme,
          themeAnimationDuration: Duration.zero,
          home: FTheme(
            data: colors.forui,
            child: Scaffold(
              body: Column(
                children: [
                  NewsMarkdown(markdown: 'Article **body**', onLink: (_) {}),
                  const TempoIcon(category: 'rapid'),
                  PhoneDock(
                    section: PhoneDockSection.home,
                    onHome: () {},
                    onEvents: () {},
                    onProfile: () {},
                    onBotvinnik: null,
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      final sheet =
          tester.widget<MarkdownBody>(find.byType(MarkdownBody)).styleSheet!;
      final ink = light ? colors.foreground : const Color(0xFFF0F0F3);
      expect(sheet.p!.color, ink);
      expect(sheet.a!.color, light ? colors.active : colors.accent);
      expect(sheet.strong!.color, ink);
      expect(sheet.h1!.color, ink);
      final rapid = tester.widget<Image>(
        find.descendant(
          of: find.byType(TempoIcon),
          matching: find.byType(Image),
        ),
      );
      expect(rapid.color, light ? colors.secondary : null);
      final dock = find.byType(PhoneDock);
      final plate = tester
          .widgetList<DecoratedBox>(
            find.descendant(of: dock, matching: find.byType(DecoratedBox)),
          )
          .map((box) => box.decoration)
          .whereType<BoxDecoration>()
          .firstWhere(
            (box) =>
                box.borderRadius == BorderRadius.circular(28) &&
                box.color != null,
          );
      expect(
        plate.color,
        light ? colors.panel.withValues(alpha: .96) : const Color(0xDC28282C),
      );
      final icon = tester.widget<Icon>(find.byIcon(FIcons.house));
      expect(icon.color, colors.foreground);
    }
  });

  test(
    'default, invalid and legacy preferences and all restart choices',
    () async {
      for (final (initial, expected) in [
        (<String, Object>{}, ThemeMode.dark),
        ({lightModeKey: 'true'}, ThemeMode.dark),
        ({lightModeKey: true}, ThemeMode.light),
        ({lightModeKey: false}, ThemeMode.dark),
        ({themeModeKey: 'invalid', lightModeKey: true}, ThemeMode.dark),
      ]) {
        SharedPreferences.setMockInitialValues(initial);
        expect(await readThemeMode(), expected);
      }
      final container = ProviderContainer();
      addTearDown(container.dispose);
      for (final option in ThemeMode.values) {
        await container.read(themeModeProvider.notifier).select(option);
        final restored = ProviderContainer();
        final mode = restored.read(themeModeProvider.notifier);
        await mode.restore();
        expect(restored.read(themeModeProvider), option);
        mode.mirror(ThemeMode.light);
        expect(await readThemeMode(), option);
        restored.dispose();
      }
    },
  );

  testWidgets('system follows brightness, fixed themes ignore it', (
    tester,
  ) async {
    final dispatcher = tester.platformDispatcher;
    addTearDown(dispatcher.clearPlatformBrightnessTestValue);
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final mode = container.read(themeModeProvider.notifier);
    dispatcher.platformBrightnessTestValue = Brightness.light;
    expect(container.read(lightModeProvider), isFalse);
    mode.mirror(ThemeMode.system);
    expect(container.read(lightModeProvider), isTrue);
    dispatcher.platformBrightnessTestValue = Brightness.dark;
    await tester.pump();
    expect(container.read(lightModeProvider), isFalse);
    mode.mirror(ThemeMode.light);
    await tester.pump(Duration.zero);
    expect(container.read(lightModeProvider), isTrue);
  });

  testWidgets(
    'expanded footer offers three themes and collapsed rail hides them',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final container = ProviderContainer(
        overrides: [appVersionProvider.overrideWith((ref) async => '1.0')],
      );
      addTearDown(container.dispose);
      Widget footer(bool collapsed) => UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          home: Scaffold(
            body: Align(
              alignment: Alignment.bottomLeft,
              child: SizedBox(
                width: collapsed ? 72 : 240,
                child: DesktopSidebarFooter(
                  collapsed: collapsed,
                  onHelp: () {},
                  onFeedback: () {},
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpWidget(footer(false));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.dark_mode_outlined));
      await tester.pumpAndSettle();
      for (final option in ThemeMode.values) {
        expect(find.text(option.label), findsOneWidget);
      }
      await tester.tap(find.text('System settings'));
      await tester.pumpAndSettle();
      expect(container.read(themeModeProvider), ThemeMode.system);
      expect(await readThemeMode(), ThemeMode.system);
      expect(find.byIcon(Icons.brightness_auto_outlined), findsOneWidget);
      await tester.pumpWidget(footer(true));
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.brightness_auto_outlined), findsNothing);
      expect(find.byIcon(Icons.feedback_outlined), findsOneWidget);
    },
  );

  for (final width in [420.0, 1150.0]) {
    testWidgets('Appearance switches in place at width $width', (tester) async {
      SharedPreferences.setMockInitialValues({});
      tester.view.physicalSize = Size(width, 880);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final container = ProviderContainer(
        overrides: settingsPreviewOverrides(const SettingsPreviewState()),
      );
      addTearDown(container.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: Consumer(
            builder:
                (context, ref, _) => MaterialApp(
                  theme: AppTheme.lightTheme,
                  darkTheme: AppTheme.darkTheme,
                  themeMode: ref.watch(themeModeProvider),
                  themeAnimationDuration: Duration.zero,
                  builder:
                      (context, child) => FTheme(
                        data: context.chessColors.forui,
                        child: child!,
                      ),
                  home: const Scaffold(body: SettingsPane()),
                ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final page = tester.element(find.byType(SettingsPane));
      expect(page.chessColors, ChessColors.dark);
      await tester.tap(find.text('System settings'));
      await tester.pumpAndSettle();
      expect(container.read(themeModeProvider), ThemeMode.system);
      addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
      tester.platformDispatcher.platformBrightnessTestValue = Brightness.light;
      await tester.pumpAndSettle();
      expect(page.chessColors, ChessColors.light);
      tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
      await tester.pumpAndSettle();
      expect(page.chessColors, ChessColors.dark);
      await tester.tap(find.text('Light'));
      await tester.pumpAndSettle();
      expect(tester.element(find.byType(SettingsPane)), same(page));
      expect(page.chessColors, ChessColors.light);
      expect(Theme.of(page).scaffoldBackgroundColor, const Color(0xfff5f5f7));

      expect(
        (await SharedPreferences.getInstance()).getString(themeModeKey),
        'light',
      );
      final dialog = showDesktopDialog<void>(
        page,
        builder:
            (context) => Center(
              child: Text(
                'Overlay',
                style: TextStyle(color: context.chessColors.foreground),
              ),
            ),
      );
      await tester.pumpAndSettle();
      final overlay = find.text('Overlay');
      expect(
        tester.widget<Text>(overlay).style?.color,
        ChessColors.light.foreground,
      );
      container.read(themeModeProvider.notifier).mirror(ThemeMode.dark);
      await tester.pumpAndSettle();
      expect(
        tester.widget<Text>(overlay).style?.color,
        ChessColors.dark.foreground,
      );
      Navigator.of(page).pop();
      await tester.pumpAndSettle();
      await dialog;
      container.read(themeModeProvider.notifier).mirror(ThemeMode.light);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Dark'));
      await tester.pumpAndSettle();
      expect(page.chessColors, ChessColors.dark);
      expect(
        (await SharedPreferences.getInstance()).getString(themeModeKey),
        'dark',
      );
    });
  }
}
