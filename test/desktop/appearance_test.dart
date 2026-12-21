import 'package:chessever/desktop/widgets/library/local_game_player_cell.dart';
import 'package:chessever/desktop/widgets/phone_profile_performance.dart';
import 'package:chessever/desktop/widgets/match_time_control_segments_view.dart';
import 'package:chessever/desktop/widgets/paywall/desktop_billing_issue_dialog.dart';
import 'package:chessever/utils/match_time_control_segments.dart';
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
  test('light labels and primary actions keep contrast on tinted surfaces', () {
    const colors = ChessColors.light;
    expect(
      _contrast(colors.background, colors.accentHover),
      greaterThanOrEqualTo(4.5),
    );
    for (final surface in [colors.panel, colors.background, colors.hover]) {
      for (final color in [
        colors.accent,
        colors.danger,
        colors.tertiary,
        colors.inactive,
        colors.hint,
      ]) {
        expect(
          _contrast(color, surface),
          greaterThanOrEqualTo(4.5),
          reason: '$color on $surface',
        );
      }
      final selected = Color.alphaBlend(
        colors.accent.withValues(alpha: .18),
        surface,
      );
      expect(_contrast(colors.accent, selected), greaterThanOrEqualTo(4.5));
      final button = Color.alphaBlend(
        colors.accent.withValues(alpha: .92),
        surface,
      );
      expect(_contrast(colors.background, button), greaterThanOrEqualTo(4.5));
    }
  });

  test(
    'the active filter count and selection tick contrast with their fills',
    () {
      for (final colors in [ChessColors.light, ChessColors.dark]) {
        for (final fill in [colors.accent, colors.error]) {
          expect(_contrast(fill, colors.background), greaterThanOrEqualTo(4.5));
        }
      }
    },
  );

  testWidgets('profile captions and selected rates contrast with their tiles', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: Scaffold(
          body: SingleChildScrollView(
            child: SizedBox(
              width: 355,
              child: PhoneProfilePerformance(
                total: const PhonePerformanceRecord(45, 35, 20),
                white: const PhonePerformanceRecord(30, 10, 10),
                black: const PhonePerformanceRecord(15, 25, 10),
                selectedOutcome: 'loss',
                averageOpponent: 2350,
                onOutcome: (_) {},
                onSide: (_) {},
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    for (final label in [
      'Win Rate',
      'Draw Rate',
      'Loss Rate',
      '45.0%',
      '35.0%',
      '20.0%',
    ]) {
      final target = find.text(label).first;
      final tile = tester.widget<AnimatedContainer>(
        find
            .ancestor(of: target, matching: find.byType(AnimatedContainer))
            .first,
      );
      final fill = (tile.decoration! as BoxDecoration).color!;
      final background = Color.alphaBlend(fill, ChessColors.light.panel);
      final ink = tester.widget<Text>(target).style!.color!;
      expect(
        _contrast(ink, background),
        greaterThanOrEqualTo(4.5),
        reason: label,
      );
    }
    for (final label in ['Total Games', 'Avg. Opponent', 'Score', '50 games']) {
      final ink = tester.widget<Text>(find.text(label).first).style!.color!;
      expect(
        _contrast(ink, ChessColors.light.panel),
        greaterThanOrEqualTo(4.5),
        reason: label,
      );
    }
  });

  testWidgets(
    'match clocks, segment scores and local PGN titles follow the theme',
    (tester) async {
      final segments = matchTimeControlSegments(const [
        MatchSegmentGame(
          id: 'a',
          timeControl: '300+1',
          played: true,
          aPoints: 1,
          bPoints: 0,
        ),
        MatchSegmentGame(
          id: 'b',
          timeControl: '60+1',
          played: true,
          aPoints: 0,
          bPoints: 1,
        ),
      ]);
      final content = Column(
        children: [
          MatchSegmentDivider(segment: segments.first),
          MatchSegmentStrip(segments: segments),
          const LocalGamePlayerCell(
            metadata: {'White': 'Caruana, F.', 'WhiteTitle': 'GM'},
            side: 'White',
          ),
        ],
      );
      for (final theme in [
        AppTheme.darkTheme,
        AppTheme.lightTheme,
        AppTheme.darkTheme,
      ]) {
        await tester.pumpWidget(
          ProviderScope(
            child: MaterialApp(
              theme: theme,
              themeAnimationDuration: Duration.zero,
              home: Scaffold(body: content),
            ),
          ),
        );
        await tester.pump();
        final colors = theme.extension<ChessColors>()!;
        final gm = tester.widgetList<Text>(find.text('GM'));
        expect(gm, isNotEmpty);
        for (final label in gm) {
          expect(
            _contrast(label.style!.color!, colors.panel),
            greaterThanOrEqualTo(4.5),
            reason: 'GM',
          );
        }
        // Segment clocks and both sides' scores, in the divider and the
        // strip. The dash is the main score's decorative dash.
        final seen = <String>{};
        for (final finder in [
          find.byType(MatchSegmentDivider),
          find.byType(MatchSegmentStrip),
        ]) {
          for (final paragraph in tester.widgetList<RichText>(
            find.descendant(of: finder, matching: find.byType(RichText)),
          )) {
            paragraph.text.visitChildren((span) {
              final text = span is TextSpan ? span.text : null;
              if (text == null ||
                  text.trim().isEmpty ||
                  text == '–' ||
                  span.style?.fontFamily == 'MaterialIcons') {
                return true;
              }
              seen.add(text);
              expect(
                _contrast(span.style!.color!, colors.panel),
                greaterThanOrEqualTo(4.5),
                reason: text,
              );
              return true;
            });
          }
        }
        expect(seen, containsAll(['5+1', '1+1', '1', '0']));
      }
    },
  );

  testWidgets('payment recovery copy stays readable in an open light dialog', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        builder:
            (context, child) =>
                FTheme(data: context.chessColors.forui, child: child!),
        home: const Scaffold(),
      ),
    );
    final page = tester.element(find.byType(Scaffold));
    final result = showDesktopBillingIssueDialog(
      page,
      expirationDate: null,
      provider: 'stripe',
    );
    await tester.pumpAndSettle();
    final message = tester.widget<Text>(
      find.textContaining('process your latest'),
    );
    expect(
      _contrast(message.style!.color!, ChessColors.light.panel),
      greaterThanOrEqualTo(4.5),
    );
    Navigator.of(page).pop(false);
    await tester.pumpAndSettle();
    expect(await result, isFalse);
  });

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

  testWidgets(
    'short landscape Home aligns Search and Live with the dock in both themes',
    (tester) async {
      tester.view.physicalSize = const Size(667, 270);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      for (final theme in [AppTheme.lightTheme, AppTheme.darkTheme]) {
        await tester.pumpWidget(
          ProviderScope(
            child: MaterialApp(
              theme: theme,
              themeAnimationDuration: Duration.zero,
              home: Scaffold(
                body: PhoneWebHome(
                  today: const SizedBox.shrink(),
                  space: const SizedBox.shrink(),
                  discovery: const SizedBox.shrink(),
                  onTodayTop: () {},
                  onSearch: () {},
                  onLiveFirst: () {},
                  dockBuilder:
                      (onHome) => PhoneDock(
                        section: PhoneDockSection.home,
                        onHome: onHome,
                        onEvents: () {},
                        onBotvinnik: null,
                        onProfile: () {},
                      ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final y =
            tester.getCenter(find.byKey(const ValueKey('phone-dock-Home'))).dy;
        for (final label in ['Search', 'Live first']) {
          expect(
            tester.getCenter(find.bySemanticsLabel(label)).dy,
            y,
            reason: label,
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
        (<String, Object>{}, ThemeMode.system),
        ({lightModeKey: 'true'}, ThemeMode.system),
        ({lightModeKey: true}, ThemeMode.light),
        ({lightModeKey: false}, ThemeMode.dark),
        ({themeModeKey: 'invalid', lightModeKey: true}, ThemeMode.system),
        ({themeModeKey: 'dark', lightModeKey: true}, ThemeMode.dark),
        ({themeModeKey: 'light', lightModeKey: false}, ThemeMode.light),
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
    expect(container.read(themeModeProvider), ThemeMode.system);
    expect(container.read(lightModeProvider), isTrue);
    SharedPreferences.setMockInitialValues({});
    await mode.restore();
    expect(container.read(themeModeProvider), ThemeMode.system);
    expect(
      (await SharedPreferences.getInstance()).containsKey(themeModeKey),
      isFalse,
    );
    dispatcher.platformBrightnessTestValue = Brightness.dark;
    await tester.pump();
    expect(container.read(lightModeProvider), isFalse);
    mode.mirror(ThemeMode.dark);
    dispatcher.platformBrightnessTestValue = Brightness.light;
    await tester.pump();
    expect(container.read(lightModeProvider), isFalse);
    mode.mirror(ThemeMode.light);
    dispatcher.platformBrightnessTestValue = Brightness.dark;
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
      await tester.tap(find.byIcon(Icons.brightness_auto_outlined));
      await tester.pumpAndSettle();
      for (final option in ThemeMode.values) {
        expect(find.text(option.label), findsOneWidget);
      }
      await tester.tap(find.text('Dark'));
      await tester.pumpAndSettle();
      expect(await readThemeMode(), ThemeMode.dark);
      await tester.tap(find.byIcon(Icons.dark_mode_outlined));
      await tester.pumpAndSettle();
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

  for (final width in [320.0, 375.0, 420.0, 768.0, 1150.0]) {
    testWidgets('Appearance switches in place at width $width', (tester) async {
      SharedPreferences.setMockInitialValues({});
      addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
      tester.platformDispatcher.platformBrightnessTestValue = Brightness.light;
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
      expect(container.read(themeModeProvider), ThemeMode.system);
      expect(page.chessColors, ChessColors.light);
      final system =
          find.text(width <= 420 ? 'System' : 'System settings').hitTestable();
      if (width <= 420) {
        final top = tester.getTopLeft(system).dy;
        for (final label in ['Light', 'Dark']) {
          expect(tester.getTopLeft(find.text(label)).dy, top);
        }
      }
      await tester.tap(find.text('Dark'));
      await tester.pumpAndSettle();
      expect(page.chessColors, ChessColors.dark);
      await tester.tap(system);
      await tester.pumpAndSettle();
      expect(container.read(themeModeProvider), ThemeMode.system);
      expect(await readThemeMode(), ThemeMode.system);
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

double _contrast(Color ink, Color surface) {
  final a = Color.alphaBlend(ink, surface).computeLuminance() + .05;
  final b = surface.computeLuminance() + .05;
  return a > b ? a / b : b / a;
}
