import 'dart:io';
import 'dart:ui' as ui;

import 'package:chessever/desktop/services/billing/desktop_pricing.dart';
import 'package:chessever/desktop/widgets/desktop_keyboard_action.dart';
import 'package:chessever/desktop/widgets/paywall/premium_showcase.dart';
import 'package:chessever/desktop/widgets/paywall/web_premium_paywall.dart';
import 'package:chessever/desktop/widgets/desktop_modal.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forui/forui.dart';
import 'package:chessever/theme/app_theme.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final captureKey = GlobalKey();
  setUpAll(() async {
    for (final entry
        in {
          'Geist': 'assets/fonts/Geist-VariableFont_wght.ttf',
          FThemes.zinc.dark.typography.defaultFontFamily:
              'packages/forui/assets/fonts/inter/Inter-Regular.ttf',
          'MaterialIcons': 'fonts/MaterialIcons-Regular.otf',
        }.entries) {
      final loader = FontLoader(entry.key);
      loader.addFont(rootBundle.load(entry.value));
      await loader.load();
    }
    await loadPremiumSerif();
  });

  Future<void> capture(WidgetTester tester, String name) async {
    final directory = Platform.environment['CHESSEVER_PAYWALL_QA_DIR'];
    if (directory == null) return;
    await tester.runAsync(() async {
      final boundary =
          captureKey.currentContext!.findRenderObject()!
              as RenderRepaintBoundary;
      final image = await boundary.toImage(pixelRatio: 2);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      await Directory(directory).create(recursive: true);
      await File(
        '$directory/$name.png',
      ).writeAsBytes(bytes!.buffer.asUint8List());
      image.dispose();
    });
  }

  testWidgets('real modal retains Close, Escape and backdrop dismissal', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder:
              (context) => GestureDetector(
                onTap:
                    () => showDesktopModal<void>(
                      context,
                      maxWidth: WebPremiumPaywall.maxWidth,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(18),
                      ),
                      builder:
                          (_) => const WebPremiumPaywall(
                            headline: 'Premium for your next move.',
                            children: [],
                          ),
                    ),
                child: const Text('Open'),
              ),
        ),
      ),
    );
    for (final dismissal in ['close', 'escape', 'backdrop']) {
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Premium for your next move'), findsOneWidget);
      switch (dismissal) {
        case 'close':
          await tester.tap(find.byIcon(Icons.close_rounded));
        case 'escape':
          await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        case 'backdrop':
          await tester.tapAt(const Offset(1, 1));
      }
      await tester.pumpAndSettle();
      expect(find.textContaining('Premium for your next move'), findsNothing);
      expect(tester.takeException(), isNull);
    }
  });
  ({PremiumQuote month, PremiumQuote year}) quotes(
    DesktopTierPricing pricing, {
    bool sale = false,
  }) {
    PremiumQuote quote(String interval, double amount) => PremiumQuote(
      interval: interval,
      regular: amount,
      money: DesktopPricing.formatUsd,
      sale: sale,
    );
    return (
      month: quote('month', pricing.monthlyAmount),
      year: quote('year', pricing.annualAmount),
    );
  }

  Future<void> pumpPlans(
    WidgetTester tester, {
    DesktopTierPricing? pricing,
    bool sale = false,
    String interval = 'year',
    ValueChanged<String>? onChanged,
  }) => tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Center(
          child: SizedBox(
            width: 468,
            child: WebPremiumPlans(
              quotes: pricing == null ? null : quotes(pricing, sale: sale),
              savings: pricing?.annualSavingsPercent ?? 0,
              sale: sale,
              interval: interval,
              onChanged: onChanged,
            ),
          ),
        ),
      ),
    ),
  );

  testWidgets('each plan names its whole charge and its renewal', (
    tester,
  ) async {
    final us = DesktopPricing.prices[1]!;
    await pumpPlans(tester, pricing: us);
    expect(find.text(r'$99.99'), findsOneWidget);
    expect(find.text(r'a year · $8.33 a month'), findsOneWidget);
    await pumpPlans(tester, pricing: us, interval: 'month');
    expect(find.text(r'$10.99'), findsOneWidget);
    expect(find.text('a month'), findsOneWidget);
    expect(
      find.text('Annual costs 24% less than paying monthly'),
      findsOneWidget,
    );
    expect(quotes(us).year.terms, r'Renews at $99.99/year. Cancel anytime.');
    expect(tester.takeException(), isNull);
  });

  testWidgets('the sale prices only the first payment and never Lifetime', (
    tester,
  ) async {
    final us = DesktopPricing.prices[1]!;
    await pumpPlans(tester, pricing: us, sale: true);
    expect(find.text(r'$72.99'), findsOneWidget);
    expect(find.text(r'$99.99'), findsOneWidget);
    expect(find.text(r'first year · $6.08 a month'), findsOneWidget);
    expect(
      quotes(us, sale: true).month.terms,
      r'Then $10.99/month. Cancel anytime.',
    );
    const lifetime = PremiumQuote(
      interval: 'lifetime',
      regular: 499.99,
      money: DesktopPricing.formatUsd,
      sale: true,
    );
    expect(lifetime.price, r'$499.99');
    expect(lifetime.was, isNull);
  });

  testWidgets('a regional price never shows a US example', (tester) async {
    String? interval;
    await pumpPlans(
      tester,
      pricing: DesktopPricing.prices[3]!,
      onChanged: (value) => interval = value,
    );
    expect(find.text(r'$31.99'), findsOneWidget);
    expect(find.textContaining(r'$2.67 a month'), findsOneWidget);
    expect(find.textContaining('41% less'), findsOneWidget);
    expect(find.textContaining(r'$99.99'), findsNothing);
    final selected = tester
        .widgetList<Semantics>(find.byType(Semantics))
        .where((widget) => widget.properties.selected == true);
    expect(selected, hasLength(1));
    await tester.tap(find.text('Monthly'));
    expect(interval, 'month');
    await tester.tap(find.text('Annual'));
    // Forui keeps its pressed pointer state for 200ms, independently of frames.
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    expect(interval, 'year');
    expect(tester.takeException(), isNull);
  });

  testWidgets('equal annual and monthly totals claim no saving', (
    tester,
  ) async {
    await pumpPlans(
      tester,
      pricing: const DesktopTierPricing(
        tier: 1,
        monthlyAmount: 9,
        annualAmount: 108,
      ),
    );
    expect(find.textContaining(r'$108'), findsOneWidget);
    expect(find.textContaining('less than paying monthly'), findsNothing);
  });

  testWidgets('busy plans keep the price but cannot change interval', (
    tester,
  ) async {
    await pumpPlans(tester, pricing: DesktopPricing.prices[1]!);
    expect(find.text(r'$99.99'), findsOneWidget);
    final choices = tester.widgetList<DesktopKeyboardAction>(
      find.descendant(
        of: find.byType(WebPremiumPlans),
        matching: find.byType(DesktopKeyboardAction),
      ),
    );
    expect(choices, hasLength(2));
    expect(choices.map((choice) => choice.onPress), everyElement(isNull));
  });

  testWidgets('plan control responds to keyboard activation', (tester) async {
    String? interval;
    await pumpPlans(
      tester,
      pricing: DesktopPricing.prices[1]!,
      onChanged: (value) => interval = value,
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(interval, 'year');
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pump();
    expect(interval, 'month');
  });

  testWidgets(
    'unresolved prices never invent an amount; disabled checkout stays disabled',
    (tester) async {
      await pumpPlans(tester);
      expect(find.textContaining(r'$'), findsNothing);
      expect(find.textContaining('less than paying monthly'), findsNothing);
      expect(find.text('Checking local prices…'), findsOneWidget);
      await tester.pumpWidget(
        const MaterialApp(
          home: WebPremiumCheckoutButton(
            label: 'Continue to checkout',
            onPress: null,
          ),
        ),
      );
      expect(tester.widget<FButton>(find.byType(FButton)).onPress, isNull);
    },
  );

  for (final (size, scale) in [
    (const Size(1040, 920), 1.0),
    (const Size(390, 520), 1.0),
    (const Size(320, 480), 1.0),
    (const Size(320, 480), 2.0),
    (const Size(390, 844), 2.0),
    (const Size(1040, 720), 2.0),
  ]) {
    testWidgets(
      'bounded dialog scrolls without overflow at $size text $scale',
      (tester) async {
        await tester.binding.setSurfaceSize(size);
        addTearDown(() => tester.binding.setSurfaceSize(null));
        var purchased = false;
        await tester.pumpWidget(
          MaterialApp(
            builder:
                (context, child) => MediaQuery(
                  data: MediaQuery.of(
                    context,
                  ).copyWith(textScaler: TextScaler.linear(scale)),
                  child: child!,
                ),
            theme: ThemeData.dark().copyWith(
              scaffoldBackgroundColor: kBackgroundColor,
              textTheme: ThemeData.dark().textTheme.apply(fontFamily: 'Geist'),
            ),
            home: RepaintBoundary(
              key: captureKey,
              child: Scaffold(
                body: Center(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        maxWidth: WebPremiumPaywall.maxWidth,
                        maxHeight: WebPremiumPaywall.maxHeight(size.height),
                      ),
                      child: Material(
                        color: kBlack2Color,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(18),
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: WebPremiumPaywall(
                          headline: 'Unlock Countrymen games',
                          children: [
                            WebPremiumPlans(
                              quotes: quotes(DesktopPricing.prices[1]!),
                              interval: 'month',
                              onChanged: (_) {},
                            ),
                            const SizedBox(height: 20),
                            WebPremiumCheckoutButton(
                              label: 'Continue to checkout',
                              onPress: () => purchased = true,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await capture(
          tester,
          '${size.width.toInt()}-${size.height.toInt()}-${scale.toInt()}x-top',
        );
        expect(find.textContaining('Unlock Countrymen games'), findsOneWidget);
        if (scale == 1 && size.width >= 390) {
          expect(
            tester.getRect(find.byType(WebPremiumCheckoutButton)).bottom,
            lessThanOrEqualTo(
              tester.getRect(find.byType(WebPremiumPaywall)).bottom,
            ),
          );
        }
        expect(find.textContaining('Botvinnik'), findsNothing);
        expect(
          tester.getSize(find.byType(WebPremiumPaywall)).width,
          lessThanOrEqualTo(WebPremiumPaywall.maxWidth),
        );
        expect(tester.takeException(), isNull);
        final close = find.byIcon(Icons.close_rounded);
        expect(tester.getRect(close).top, greaterThan(0));
        await tester.ensureVisible(find.byType(WebPremiumCheckoutButton));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Continue to checkout'));
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pumpAndSettle();
        expect(purchased, isTrue);
        expect(tester.getRect(close).top, greaterThan(0));
        expect(tester.takeException(), isNull);
      },
    );
  }
}
