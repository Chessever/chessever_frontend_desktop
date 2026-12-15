import 'package:chessever/desktop/widgets/phone_profile_performance.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/phone_screenshots.dart';

const _empty = PhonePerformanceRecord(0, 0, 0);

Future<void> _show(
  WidgetTester tester, {
  bool local = false,
  PhonePerformanceRecord total = const PhonePerformanceRecord(64, 43, 23),
  PhonePerformanceRecord white = const PhonePerformanceRecord(40, 22, 10),
  PhonePerformanceRecord black = const PhonePerformanceRecord(24, 21, 13),
  int? opponent = 2511,
  double width = 390,
  double scale = 1,
  Widget? heading,
  ValueChanged<String>? onOutcome,
  ValueChanged<bool>? onSide,
}) async {
  await tester.pumpWidget(
    WidgetsApp(
      color: kBackgroundColor,
      builder:
          (context, _) => DefaultTextStyle(
            style: const TextStyle(fontFamily: 'Geist'),
            child: Align(
              alignment: Alignment.topLeft,
              child: MediaQuery(
                data: MediaQueryData(textScaler: TextScaler.linear(scale)),
                child: SizedBox(
                  width: width,
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    child: PhoneProfilePerformance(
                      total: total,
                      white: white,
                      black: black,
                      onOutcome: onOutcome ?? (_) {},
                      onSide: onSide ?? (_) {},
                      selectedOutcome: 'draw',
                      selectedWhite: false,
                      localSource: local,
                      averageOpponent: opponent,
                      heading: heading,
                    ),
                  ),
                ),
              ),
            ),
          ),
    ),
  );
  await tester.pumpAndSettle();
  expect(tester.takeException(), isNull);
}

Future<void> _tap(WidgetTester tester, String label) async {
  final target = find.text(label);
  await tester.ensureVisible(target);
  await tester.tap(target);
  await tester.pump(const Duration(milliseconds: 250));
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadPhoneFonts);

  testWidgets(
    'public record shows rates, total and W/D/L with both color cards',
    (tester) async {
      final picks = <Object>[];
      await _show(tester, onOutcome: picks.add, onSide: picks.add);
      expect(find.text('Overall Performance'), findsOneWidget);
      expect(find.text('Performance by Color'), findsOneWidget);
      for (final (text, color) in const [
        ('49.2%', kGreenColor),
        ('33.1%', kSecondaryTextColor),
        ('17.7%', kRedColor),
      ]) {
        expect(tester.widget<Text>(find.text(text)).style!.color, color);
      }
      for (final label in [
        '130',
        'Total Games',
        '64',
        'W',
        '43',
        'D',
        '23',
        'L',
        '2511',
        'Avg. Opponent',
        '70.8%',
        '59.5%',
      ]) {
        expect(find.text(label), findsOneWidget);
      }
      expect(find.text('Games analyzed'), findsNothing);
      expect(
        tester.getCenter(find.text('As White')).dy,
        tester.getCenter(find.text('As Black')).dy,
      );
      expect(
        tester.getCenter(find.text('49.2%')).dy,
        lessThan(tester.getCenter(find.text('Win Rate')).dy),
      );
      for (final label in [
        'Win Rate',
        'Draw Rate',
        'Loss Rate',
        'As White',
        'As Black',
      ]) {
        await _tap(tester, label);
      }
      expect(picks, ['win', 'draw', 'loss', true, false]);
    },
  );

  testWidgets(
    'local record uses independent count filters and expanded colour rows',
    (tester) async {
      final picks = <Object>[];
      await _show(
        tester,
        local: true,
        onOutcome: picks.add,
        onSide: picks.add,
        heading: const Text('Filters'),
      );
      expect(find.text('Filters'), findsOneWidget);
      expect(find.text('Overall Performance'), findsNothing);
      expect(find.text('Performance by colour'), findsOneWidget);
      expect(find.text('Games analyzed'), findsOneWidget);
      expect(find.text('65.8%'), findsOneWidget);
      expect(find.text('Avg. Opponent'), findsOneWidget);
      expect(
        tester.getCenter(find.text('Win Rate')).dy,
        lessThan(tester.getCenter(find.text('Games analyzed')).dy),
      );
      expect(
        tester.getCenter(find.text('Games analyzed')).dy,
        lessThan(tester.getCenter(find.text('Wins')).dy),
      );
      expect(
        tester.getCenter(find.text('As White')).dy,
        lessThan(tester.getCenter(find.text('As Black')).dy),
      );
      for (final label in ['Win Rate', 'Wins', 'Draws', 'Losses', 'As Black']) {
        await _tap(tester, label);
      }
      expect(picks, ['win', 'draw', 'loss', false]);
    },
  );

  for (final local in [false, true]) {
    testWidgets(
      'narrow phone, large text, unequal counts and missing average, local=$local',
      (tester) async {
        await _show(
          tester,
          local: local,
          total: const PhonePerformanceRecord(12400, 828, 1078),
          white: const PhonePerformanceRecord(12400, 828, 1078),
          black: _empty,
          opponent: null,
          width: 320,
          scale: 2,
        );
        expect(find.text(local ? '12,400' : '12.4K'), findsOneWidget);
        expect(find.text('Avg. Opponent'), findsNothing);
        await _tap(tester, 'As Black');
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('empty and one-sided samples have safe ratios, local=$local', (
      tester,
    ) async {
      await _show(
        tester,
        local: local,
        total: _empty,
        white: _empty,
        black: _empty,
        opponent: 0,
      );
      expect(find.text('–'), findsWidgets);
      expect(find.text('Avg. Opponent'), findsNothing);
      await _show(
        tester,
        local: local,
        total: const PhonePerformanceRecord(0, 4, 0),
      );
      expect(find.text('100.0%'), findsOneWidget);
      expect(find.text('0.0%'), findsNWidgets(2));
      expect(tester.takeException(), isNull);
    });
  }
}
