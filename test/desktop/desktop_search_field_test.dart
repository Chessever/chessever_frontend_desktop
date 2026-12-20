import 'package:chessever/theme/app_theme.dart';
import 'package:chessever/desktop/widgets/desktop_search_field.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('clear keeps the caret ready and leaves the field in place', (
    tester,
  ) async {
    final controller = TextEditingController();
    addTearDown(controller.dispose);
    final changes = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: DesktopSearchField(
            controller: controller,
            hintText: 'Search players',
            onChanged: changes.add,
          ),
        ),
      ),
    );
    final field = find.byType(TextField);
    final input = tester.getTopLeft(field);
    await tester.enterText(field, 'Alice');
    await tester.pump();
    expect(tester.getTopLeft(field), input);
    final clear = find.bySemanticsLabel('Clear search field');
    expect(tester.getSize(clear).shortestSide, greaterThanOrEqualTo(24));
    await tester.tap(clear);
    await tester.pump(const Duration(milliseconds: 300));
    expect(changes, ['Alice', '']);
    expect(controller.text, isEmpty);
    expect(tester.widget<TextField>(field).focusNode!.hasFocus, isTrue);
    expect(tester.getTopLeft(field), input);
  });

  testWidgets('search hint follows the theme and respects a custom tint', (
    tester,
  ) async {
    final controller = TextEditingController();
    addTearDown(controller.dispose);
    for (final light in [false, true, false]) {
      for (final custom in [null, Colors.red]) {
        await tester.pumpWidget(
          MaterialApp(
            theme: light ? AppTheme.lightTheme : AppTheme.darkTheme,
            themeAnimationDuration: Duration.zero,
            home: Scaffold(
              body: DesktopSearchField(
                controller: controller,
                onChanged: (_) {},
                hintColor: custom,
              ),
            ),
          ),
        );
        final expected =
            custom ?? (light ? ChessColors.light : ChessColors.dark).metadata;
        expect(
          tester
              .widget<TextField>(find.byType(TextField))
              .decoration!
              .hintStyle!
              .color,
          expected,
        );
        expect(tester.widget<Icon>(find.byIcon(Icons.search)).color, expected);
      }
    }
  });

  testWidgets(
    'renders inside raw desktop overlays without a Material ancestor',
    (tester) async {
      final controller = TextEditingController();
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        Localizations(
          locale: const Locale('en'),
          delegates: const [
            DefaultMaterialLocalizations.delegate,
            DefaultWidgetsLocalizations.delegate,
          ],
          child: Directionality(
            textDirection: TextDirection.ltr,
            child: Overlay(
              initialEntries: [
                OverlayEntry(
                  builder:
                      (_) => DesktopSearchField(
                        controller: controller,
                        hintText: 'Search username',
                        onChanged: (_) {},
                      ),
                ),
              ],
            ),
          ),
        ),
      );

      expect(tester.takeException(), isNull);
      await tester.enterText(find.byType(TextField), 'hikaru');
      expect(controller.text, 'hikaru');
      expect(tester.takeException(), isNull);
    },
  );
}
