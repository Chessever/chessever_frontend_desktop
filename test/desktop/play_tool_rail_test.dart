import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forui/forui.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:chessever/desktop/state/board_keyboard_shortcuts.dart';
import 'package:chessever/desktop/state/play_help_modules.dart';
import 'package:chessever/desktop/state/toby_enabled.dart';
import 'package:chessever/desktop/widgets/play_tool_rail.dart';

class _DefaultShortcuts extends KeyboardShortcutsNotifier {
  @override
  Future<BoardShortcutMap> build() async =>
      BoardShortcutMap(defaultBoardShortcuts());
}

class _TobyOn extends TobyEnabledNotifier {
  @override
  bool build() => true;
}

Widget _rail({bool showThreat = true, List<Widget> footer = const []}) =>
    FTheme(
      data: FThemes.zinc.dark,
      child: MaterialApp(
        home: Scaffold(
          body: Center(
            child: PlayToolRail(
              tabId: 'rail-test',
              height: 760,
              showThreat: showThreat,
              footer: footer,
            ),
          ),
        ),
      ),
    );

bool _lit(WidgetTester tester, IconData icon) =>
    tester
        .widgetList<PlayRailButton>(find.byType(PlayRailButton))
        .singleWhere((b) => b.icon == icon)
        .active;

Future<ProviderContainer> _pump(
  WidgetTester tester, {
  bool showThreat = true,
  List<Widget> footer = const [],
}) async {
  await tester.binding.setSurfaceSize(const Size(600, 900));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  late ProviderContainer container;
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        keyboardShortcutsProvider.overrideWith(_DefaultShortcuts.new),
        tobyEnabledProvider.overrideWith(_TobyOn.new),
      ],
      child: Builder(
        builder: (context) {
          container = ProviderScope.containerOf(context);
          return _rail(showThreat: showThreat, footer: footer);
        },
      ),
    ),
  );
  await tester.pumpAndSettle();
  return container;
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues(<String, Object>{}));

  testWidgets('each icon turns on its own module, and lights while on', (
    tester,
  ) async {
    final container = await _pump(tester);
    expect(_lit(tester, Icons.priority_high_rounded), isFalse);

    await tester.tap(find.byIcon(Icons.priority_high_rounded));
    await tester.pumpAndSettle();
    expect(
      container.read(playHelpModulesProvider),
      const PlayHelpModules(moveMarks: true),
    );
    expect(_lit(tester, Icons.priority_high_rounded), isTrue);

    await tester.tap(find.byIcon(Icons.priority_high_rounded));
    await tester.pumpAndSettle();
    expect(container.read(playHelpModulesProvider), const PlayHelpModules());
    expect(_lit(tester, Icons.priority_high_rounded), isFalse);
  });

  testWidgets('arrows come from one source at a time', (tester) async {
    final container = await _pump(tester);
    await tester.tap(find.byIcon(Icons.north_east_rounded));
    await tester.pumpAndSettle();
    expect(
      container.read(playHelpModulesProvider).arrows,
      PlayHelpArrows.stockfish,
    );

    await tester.tap(find.byIcon(Icons.moving_rounded));
    await tester.pumpAndSettle();
    expect(container.read(playHelpModulesProvider).arrows, PlayHelpArrows.toby);
    expect(_lit(tester, Icons.north_east_rounded), isFalse);
    expect(_lit(tester, Icons.moving_rounded), isTrue);

    await tester.tap(find.byIcon(Icons.moving_rounded));
    await tester.pumpAndSettle();
    expect(container.read(playHelpModulesProvider).arrows, PlayHelpArrows.off);
  });

  testWidgets('the threat is a rail toggle, saved for the next game', (
    tester,
  ) async {
    final container = await _pump(tester);
    expect(_lit(tester, Icons.crisis_alert_rounded), isFalse);
    await tester.tap(find.byIcon(Icons.crisis_alert_rounded));
    await tester.pumpAndSettle();
    expect(container.read(playThreatShownProvider), isTrue);
    expect(_lit(tester, Icons.crisis_alert_rounded), isTrue);

    final preferences = await SharedPreferences.getInstance();
    expect(preferences.getBool('desktop.play.showThreat.v1'), isTrue);

    // A fresh start reads it back.
    final fresh = ProviderContainer();
    addTearDown(fresh.dispose);
    fresh.read(playThreatShownProvider);
    await tester.pump();
    expect(fresh.read(playThreatShownProvider), isTrue);
  });

  testWidgets('no threat after the game; the footer sits at the foot', (
    tester,
  ) async {
    await _pump(
      tester,
      showThreat: false,
      footer: [
        PlayRailButton(
          icon: Icons.flag_outlined,
          tooltip: 'Resign',
          tone: PlayRailTone.danger,
          onPress: () {},
        ),
      ],
    );
    expect(find.byIcon(Icons.crisis_alert_rounded), findsNothing);
    final rail = tester.getRect(find.byType(PlayToolRail));
    final flag = tester.getRect(find.byIcon(Icons.flag_outlined));
    expect(rail.bottom - flag.bottom, lessThan(20));
  });

  testWidgets('every icon sits dead centre in its button', (tester) async {
    await _pump(tester);
    for (final button in find.byType(PlayRailButton).evaluate()) {
      final box = tester.getRect(find.byWidget(button.widget));
      final icon = tester.getRect(
        find.descendant(
          of: find.byWidget(button.widget),
          matching: find.byType(Icon),
        ),
      );
      expect(icon.center.dx, closeTo(box.center.dx, 0.5));
      expect(icon.center.dy, closeTo(box.center.dy, 0.5));
    }
  });
}
