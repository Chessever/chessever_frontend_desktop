import 'dart:async';

import 'package:chessever/desktop/widgets/desktop_game_filter_dialog.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:chessever/utils/responsive_helper.dart';
import 'package:chessever/widgets/game_filter/eco_filter_dropdown.dart';
import 'package:chessever/widgets/game_filter/expandable_filter_dropdown.dart';
import 'package:chessever/widgets/game_filter/game_filter_model.dart';
import 'package:chessever/widgets/game_filter/wheel_range_filter.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final light in [true, false]) {
    Future<void> show(WidgetTester tester, Widget filter) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: light ? AppTheme.lightTheme : AppTheme.darkTheme,
          home: Scaffold(
            body: Builder(
              builder: (context) {
                ResponsiveHelper.init(context);
                return Align(alignment: Alignment.topCenter, child: filter);
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    void expectHeader(WidgetTester tester, String label) {
      final header = find.byType(AnimatedContainer).first;
      final box = tester.widget<AnimatedContainer>(header);
      final fill = (box.decoration! as BoxDecoration).color!;
      final text = tester.widget<Text>(
        find.descendant(of: header, matching: find.text(label)),
      );
      final ink = Color.alphaBlend(text.style!.color!, fill);
      final ratio =
          (ink.computeLuminance() + .05) / (fill.computeLuminance() + .05);
      expect(
        ratio < 1 ? 1 / ratio : ratio,
        greaterThanOrEqualTo(4.5),
        reason: label,
      );
    }

    testWidgets(
      'opening filters keep their code and name readable (light=$light)',
      (tester) async {
        await show(
          tester,
          EcoFilterDropdown(
            value: GameEcoFilter.forCode('A49'),
            onChanged: (_) {},
          ),
        );
        expectHeader(tester, 'A49');
        await tester.tap(find.text('A49').first);
        await tester.pumpAndSettle();
        expectHeader(tester, 'A49');
        expectHeader(tester, "King's Indian: Fianchetto");
        await tester.enterText(find.byType(TextField), 'A49');
        await tester.pumpAndSettle();
        expect(find.text('A49'), findsAtLeastNWidgets(2));
        await tester.tap(find.text('A49').first);
        await tester.pumpAndSettle();
        expectHeader(tester, 'A49');
      },
    );

    testWidgets(
      'time filters keep rapid visible on the header and in the list (light=$light)',
      (tester) async {
        var value = GameTimeControlFilter.rapid;
        await show(
          tester,
          StatefulBuilder(
            builder:
                (_, setState) =>
                    ExpandableFilterDropdown<GameTimeControlFilter>(
                      value: value,
                      items: GameTimeControlFilter.values,
                      itemLabel: (option) => option.displayText,
                      itemAssetPath: (option) => option.assetPath,
                      onChanged: (choice) => setState(() => value = choice),
                    ),
          ),
        );
        expectHeader(tester, 'Rapid');
        final image = find.descendant(
          of: find.byType(AnimatedContainer).first,
          matching: find.byType(Image),
        );
        expect(
          tester.widget<Image>(image).color,
          light ? ChessColors.light.secondary : null,
        );
        await tester.tap(find.text('Rapid'));
        await tester.pumpAndSettle();
        expectHeader(tester, 'Rapid');
        expect(
          tester.widget<Image>(image).color,
          light ? ChessColors.light.background : ChessColors.dark.background,
        );
        await tester.tap(find.text('Blitz'));
        await tester.pumpAndSettle();
        expectHeader(tester, 'Blitz');
        await tester.tap(find.text('Blitz'));
        await tester.pumpAndSettle();
        final imageWidgets = tester.widgetList<Image>(find.byType(Image));
        final rapidImage = imageWidgets.singleWhere((image) {
          final provider = image.image;
          final asset =
              provider is ResizeImage ? provider.imageProvider : provider;
          return asset == AssetImage(GameTimeControlFilter.rapid.assetPath!);
        });
        expect(rapidImage.color, light ? ChessColors.light.secondary : null);
      },
    );
  }

  testWidgets('game filters show opening-explorer style year range', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) {
            return TextButton(
              onPressed: () {
                unawaited(
                  showDesktopGameFilterDialog(
                    context: context,
                    currentFilter: GameFilter.defaultFilter(),
                  ),
                );
              },
              child: const Text('Open filters'),
            );
          },
        ),
      ),
    );

    await tester.tap(find.text('Open filters'));
    await tester.pumpAndSettle();

    expect(find.text('YEAR RANGE'), findsOneWidget);
    expect(find.byType(WheelRangeFilter), findsOneWidget);
    expect(find.text('any year'), findsOneWidget);
  });
}
