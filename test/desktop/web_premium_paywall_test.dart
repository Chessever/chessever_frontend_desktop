import 'dart:io';
import 'dart:ui' as ui;

import 'package:chessever/desktop/services/billing/desktop_pricing.dart';
import 'package:chessever/desktop/widgets/paywall/web_premium_paywall.dart';
import 'package:chessever/desktop/widgets/desktop_modal.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forui/forui.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:chessever/utils/png_asset.dart';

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
                            subtitle: 'Premium for your next move.',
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
      expect(find.text('ChessEver Premium'), findsOneWidget);
      switch (dismissal) {
        case 'close':
          await tester.tap(find.byIcon(Icons.close_rounded));
        case 'escape':
          await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        case 'backdrop':
          await tester.tapAt(const Offset(1, 1));
      }
      await tester.pumpAndSettle();
      expect(find.text('ChessEver Premium'), findsNothing);
      expect(tester.takeException(), isNull);
    }
  });
  Future<void> pumpPlans(
    WidgetTester tester, {
    DesktopResolvedPricing? pricing,
    String interval = 'year',
    ValueChanged<String>? onChanged,
  }) => tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Center(
          child: SizedBox(
            width: 468,
            child: WebPremiumPlans(
              pricing: pricing,
              interval: interval,
              showsTrial: false,
              onChanged: onChanged,
            ),
          ),
        ),
      ),
    ),
  );

  testWidgets('monthly and annual charges stay visible for either selection', (
    tester,
  ) async {
    for (final interval in ['month', 'year']) {
      await pumpPlans(
        tester,
        pricing: DesktopPricing.resolveForCountry('US'),
        interval: interval,
      );
      expect(find.text(r'$10.99'), findsOneWidget);
      expect(find.text(r'$99.99'), findsOneWidget);
      expect(find.text('per year'), findsOneWidget);
      expect(find.textContaining(r'$8.33 per month'), findsOneWidget);
      expect(find.text('Save 24%'), findsOneWidget);
      expect(tester.takeException(), isNull);
    }
  });
  testWidgets(
    'regional annual equivalent and full annual charge, not USD examples',
    (tester) async {
      final pricing = DesktopResolvedPricing(
        pricing: DesktopPricing.priceForTier(3),
        currencyCode: 'EUR',
        isRemote: true,
      );
      String? interval;
      await pumpPlans(
        tester,
        pricing: pricing,
        onChanged: (value) => interval = value,
      );
      expect(find.text('31.99 EUR'), findsOneWidget);
      expect(
        find.textContaining('2.67 EUR', findRichText: true),
        findsOneWidget,
      );
      expect(find.text('4.49 EUR'), findsOneWidget);
      expect(find.text('Save 41%'), findsOneWidget);
      expect(find.textContaining(r'$99.99'), findsNothing);
      final selected = tester
          .widgetList<Semantics>(find.byType(Semantics))
          .where((widget) => widget.properties.selected == true);
      expect(selected, hasLength(1));
      await tester.tap(find.text('4.49 EUR'));
      expect(interval, 'month');
      await tester.tap(find.text('31.99 EUR'));
      // Forui keeps its pressed pointer state for 200ms, independently of frames.
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();
      expect(interval, 'year');
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('equal annual and monthly totals show no savings badge', (
    tester,
  ) async {
    await pumpPlans(
      tester,
      pricing: const DesktopResolvedPricing(
        pricing: DesktopTierPricing(
          tier: 1,
          monthlyAmount: 9,
          annualAmount: 108,
        ),
        currencyCode: 'USD',
        isRemote: true,
      ),
    );
    expect(find.text(r'$108'), findsOneWidget);
    expect(find.textContaining('Save '), findsNothing);
  });

  testWidgets('busy plans retain both prices but cannot change interval', (
    tester,
  ) async {
    await pumpPlans(tester, pricing: DesktopPricing.resolveForCountry('US'));
    expect(find.text(r'$10.99'), findsOneWidget);
    expect(find.text(r'$99.99'), findsOneWidget);
    final choices = tester.widgetList<FButton>(
      find.descendant(
        of: find.byType(WebPremiumPlans),
        matching: find.byType(FButton),
      ),
    );
    expect(choices, hasLength(2));
    expect(choices.map((choice) => choice.onPress), everyElement(isNull));
  });

  testWidgets('plan control responds to keyboard activation', (tester) async {
    String? interval;
    await pumpPlans(
      tester,
      pricing: DesktopPricing.resolveForCountry('US'),
      onChanged: (value) => interval = value,
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(interval, 'month');
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pump();
    expect(interval, 'year');
  });

  testWidgets(
    'unresolved prices never invent an amount; disabled checkout stays disabled',
    (tester) async {
      await pumpPlans(tester);
      expect(find.text('—'), findsNWidgets(2));
      expect(find.textContaining('Save '), findsNothing);
      await tester.pumpWidget(
        MaterialApp(
          home: WebPremiumCheckoutButton(
            label: 'Continue to checkout',
            onPress: null,
          ),
        ),
      );
      expect(tester.widget<FButton>(find.byType(FButton)).onPress, isNull);
      expect(
        tester.widget<Text>(find.text('Continue to checkout')).style!.color,
        kWhiteColor70,
      );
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
                          subtitle: 'Full Countrymen games, with Premium.',
                          children: [
                            WebPremiumPlans(
                              pricing: DesktopPricing.resolveForCountry('US'),
                              interval: 'month',
                              showsTrial: false,
                              onChanged: (_) {},
                            ),
                            const SizedBox(height: 20),
                            WebPremiumCheckoutButton(
                              label: 'Continue to checkout',
                              isPlanAction: true,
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
        await tester.runAsync(() async {
          await precacheImage(
            const AssetImage(PngAsset.premium2Icon),
            tester.element(find.byType(WebPremiumPaywall)),
          );
        });
        await tester.pumpAndSettle();
        await capture(
          tester,
          '${size.width.toInt()}-${size.height.toInt()}-${scale.toInt()}x-top',
        );
        expect(
          find.text('Full Countrymen games, with Premium.'),
          findsOneWidget,
        );
        if (scale == 1 && size.width >= 390) {
          expect(
            tester.getRect(find.byType(WebPremiumCheckoutButton)).bottom,
            lessThanOrEqualTo(
              tester.getRect(find.byType(WebPremiumPaywall)).bottom,
            ),
          );
        }
        expect(find.textContaining('Botvinnik'), findsOneWidget);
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
