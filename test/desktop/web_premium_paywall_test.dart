import 'package:chessever/desktop/services/billing/desktop_pricing.dart';
import 'package:chessever/desktop/widgets/desktop_keyboard_action.dart';
import 'package:chessever/desktop/widgets/paywall/premium_showcase.dart';
import 'package:chessever/desktop/widgets/paywall/web_premium_paywall.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forui/forui.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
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

  testWidgets('ad warning bounces once and respects reduced motion', (
    tester,
  ) async {
    const message = 'Disable your ad blocker for ChessEver and try again.';
    Future<void> showOffer({bool warning = true, bool reduce = false}) =>
        tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: MediaQuery(
                data: MediaQueryData(disableAnimations: reduce),
                child: WebPremiumAdOffer(
                  label: 'Watch an ad',
                  onPress: () {},
                  warning: warning,
                  message: warning ? message : null,
                ),
              ),
            ),
          ),
        );
    final animation = find.descendant(
      of: find.byType(WebPremiumAdOffer),
      matching: find.byType(TweenAnimationBuilder<double>),
    );
    double scale() => tester
        .widget<Transform>(
          find.descendant(of: animation, matching: find.byType(Transform)),
        )
        .transform
        .entry(0, 0);
    await showOffer();
    expect(find.text(message), findsOneWidget);
    expect(scale(), lessThan(1));
    await tester.pump(const Duration(milliseconds: 260));
    expect(scale(), greaterThan(1));
    await tester.pumpAndSettle();
    await showOffer();
    expect(scale(), 1);
    await showOffer(warning: false);
    expect(find.text(message), findsNothing);
    await showOffer();
    expect(scale(), lessThan(1));
    await showOffer(reduce: true);
    expect(animation, findsNothing);
    expect(find.text(message), findsOneWidget);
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
}
