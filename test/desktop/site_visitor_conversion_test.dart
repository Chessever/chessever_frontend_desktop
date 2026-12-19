import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forui/forui.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/auth/visitor_gate.dart';
import 'package:chessever/desktop/auth/web_visitor.dart';
import 'package:chessever/desktop/services/billing/desktop_pricing.dart';
import 'package:chessever/desktop/services/billing/gift_checkout.dart';
import 'package:chessever/desktop/services/editorial/editorial_links.dart';
import 'package:chessever/desktop/site_pages/content/landing_guides.dart';
import 'package:chessever/desktop/site_pages/site_page_model.dart';
import 'package:chessever/desktop/site_pages/site_page_registry.dart';
import 'package:chessever/desktop/site_pages/site_page_view.dart';
import 'package:chessever/desktop/site_pages/widgets/site_gift_page.dart';
import 'package:chessever/desktop/site_pages/widgets/site_premium_plans.dart';
import 'package:chessever/desktop/site_pages/widgets/site_premium_prices.dart';
import 'package:chessever/desktop/site_pages/widgets/site_visitor_sign_up.dart';

/// Wave 3 of the signed-out visitor experience on the site pages: the
/// closing free-account invitation, the gift page's price, preview and
/// field-level validation, and the use-case guides' Premium copy.
void main() {
  tearDown(() => debugVisitorGateNeedsAccount = null);

  void size(WidgetTester tester, Size value) {
    tester.view.physicalSize = value;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  group('closing sign-up section', () {
    Future<List<String>> pumpSection(
      WidgetTester tester, {
      required bool visitor,
    }) async {
      size(tester, const Size(1200, 900));
      final links = <String>[];
      await tester.pumpWidget(
        ProviderScope(
          overrides: [webVisitorProvider.overrideWithValue(visitor)],
          child: MaterialApp(
            home: FTheme(
              data: FThemes.zinc.dark,
              child: Scaffold(body: SiteVisitorSignUp(onLink: links.add)),
            ),
          ),
        ),
      );
      addTearDown(() => tester.pump(const Duration(seconds: 1)));
      return links;
    }

    testWidgets('signed-in readers see nothing new', (tester) async {
      await pumpSection(tester, visitor: false);
      expect(find.text(kSiteVisitorSignUpHeadline), findsNothing);
      expect(find.text(kSiteVisitorSignUpButton), findsNothing);
    });

    testWidgets('visitors get the headline, benefits and both actions', (
      tester,
    ) async {
      debugVisitorGateNeedsAccount = true;
      final links = await pumpSection(tester, visitor: true);
      expect(find.text(kSiteVisitorSignUpHeadline), findsOneWidget);
      for (final (_, label) in kSiteVisitorSignUpBenefits) {
        expect(find.text(label), findsOneWidget);
      }
      expect(kSiteVisitorSignUpBenefits, hasLength(3));

      await tester.tap(find.text(kSiteVisitorSignUpWatch));
      await tester.pump();
      expect(links, ['/events']);

      await tester.tap(find.text(kSiteVisitorSignUpButton));
      await tester.pumpAndSettle();
      expect(find.text(VisitorGateAction.generic.title), findsOneWidget);
      await tester.tap(find.text('Not now'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    test('Premium and Gift Premium keep their own calls to action', () {
      expect(kSiteVisitorSignUpPages, isNot(contains(SitePage.premium)));
      expect(kSiteVisitorSignUpPages, isNot(contains(SitePage.gift)));
      for (final page in [
        SitePage.about,
        SitePage.faq,
        SitePage.desktop,
        SitePage.download,
        SitePage.apps,
        SitePage.mobile,
        SitePage.openingTraining,
        SitePage.gameAnalysis,
        SitePage.followchessAlternative,
        SitePage.chessbaseAlternative,
      ]) {
        expect(kSiteVisitorSignUpPages, contains(page), reason: page.name);
      }
    });

    Future<void> pumpPage(
      WidgetTester tester,
      SitePage page, {
      required bool visitor,
    }) async {
      size(tester, const Size(1400, 900));
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            webVisitorProvider.overrideWithValue(visitor),
            desktopEditorialLinkOpenerProvider.overrideWithValue(
              (_, _) async {},
            ),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: SitePageView(document: sitePageDocument(page)),
            ),
          ),
        ),
      );
      await tester.pump();
      addTearDown(() => tester.pump(const Duration(seconds: 1)));
    }

    Future<void> scrollToEnd(WidgetTester tester) async {
      final scrollable = find.byType(Scrollable).first;
      final state = tester.state<ScrollableState>(scrollable);
      for (var i = 0; i < 6; i++) {
        state.position.jumpTo(state.position.maxScrollExtent);
        await tester.pump();
      }
    }

    for (final page in [SitePage.about, SitePage.desktop]) {
      testWidgets('${page.name} ends with it for visitors only', (
        tester,
      ) async {
        await pumpPage(tester, page, visitor: true);
        await scrollToEnd(tester);
        expect(
          find.byKey(const ValueKey('site-visitor-sign-up')),
          findsOneWidget,
        );

        await pumpPage(tester, page, visitor: false);
        await scrollToEnd(tester);
        expect(
          find.byKey(const ValueKey('site-visitor-sign-up')),
          findsNothing,
        );
      });
    }

    testWidgets('Premium never shows it', (tester) async {
      await pumpPage(tester, SitePage.premium, visitor: true);
      await scrollToEnd(tester);
      expect(find.byKey(const ValueKey('site-visitor-sign-up')), findsNothing);
    });
  });

  group('gift page', () {
    Future<void> pumpGift(
      WidgetTester tester, {
      DateTime? now,
      bool fail = false,
    }) async {
      size(tester, const Size(1200, 2400));
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sitePremiumClockProvider.overrideWithValue(
              () => now ?? DateTime.utc(2027, 2, 1),
            ),
            sitePremiumPricesProvider.overrideWith((_) async {
              if (fail) throw const FormatException();
              return SitePremiumPrices(DesktopPricing.prices[3]!);
            }),
          ],
          child: const MaterialApp(
            home: Scaffold(body: SingleChildScrollView(child: SiteGiftPage())),
          ),
        ),
      );
      await tester.pumpAndSettle();
      addTearDown(() => tester.pump(const Duration(seconds: 1)));
    }

    String money(double value) => '\$${value.toStringAsFixed(2)}';

    testWidgets('shows the regional annual price', (tester) async {
      await pumpGift(tester);
      final annual = DesktopPricing.prices[3]!.annualAmount;
      expect(find.text('A year of ChessEver Premium'), findsOneWidget);
      expect(find.text(money(annual)), findsOneWidget);
      expect(find.textContaining('HOLIDAYS27'), findsNothing);
    });

    testWidgets('never promises a sale price Stripe may not apply', (
      tester,
    ) async {
      await pumpGift(tester, now: DateTime.utc(2026, 12, 18));
      final annual = DesktopPricing.prices[3]!.annualAmount;
      final sale = SitePremiumPrices.holidayPrice(annual);
      expect(find.text(money(annual)), findsOneWidget);
      expect(find.text(money(sale)), findsNothing);
      expect(find.textContaining('HOLIDAYS27'), findsNothing);
      expect(
        find.textContaining('Stripe shows your final price before you pay'),
        findsOneWidget,
      );
    });

    testWidgets('a missing quote says Stripe shows the price', (tester) async {
      await pumpGift(tester, fail: true);
      expect(find.byKey(const ValueKey('gift-price')), findsNothing);
      expect(
        find.textContaining('Stripe shows your price before you pay'),
        findsOneWidget,
      );
    });

    testWidgets('the preview never reads "You gave you"', (tester) async {
      await pumpGift(tester);
      expect(find.textContaining('You gave you'), findsNothing);
      expect(
        find.text(
          'Someone who loves chess gave you a year of ChessEver Premium.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('validation sits under the field and focuses it', (
      tester,
    ) async {
      await pumpGift(tester);
      await tester.tap(find.text('Continue to checkout'));
      await tester.pumpAndSettle();

      final message = find.text('Who is the gift for?');
      expect(message, findsOneWidget);
      final field = find.ancestor(
        of: find.text('Their name'),
        matching: find.byType(FTextField),
      );
      expect(
        find.descendant(of: field, matching: message),
        findsOneWidget,
        reason: 'the error belongs to the recipient field',
      );
      final editable = tester.widget<EditableText>(
        find.descendant(of: field, matching: find.byType(EditableText)),
      );
      expect(editable.focusNode.hasFocus, isTrue);

      // Typing clears it.
      await tester.enterText(field, 'Alex');
      await tester.pump();
      expect(message, findsNothing);
    });
  });

  group('giftProblemField', () {
    GiftDraft draft({String recipient = '', String buyer = ''}) => GiftDraft(
      recipientName: recipient,
      recipientEmail: '',
      buyerName: buyer,
      message: '',
      sendNow: true,
      day: null,
      time: '08:00',
      zone: 'UTC',
    );

    test('maps every draft problem to its field', () {
      final d = draft();
      expect(
        giftProblemField(d, 'Who is the gift for?'),
        GiftProblemField.recipient,
      );
      expect(
        giftProblemField(d, 'Enter the email the gift should go to.'),
        GiftProblemField.email,
      );
      expect(
        giftProblemField(d, 'Sign the gift with your name.'),
        GiftProblemField.buyer,
      );
      expect(
        giftProblemField(d, 'Keep the message to 500 characters.'),
        GiftProblemField.message,
      );
      expect(
        giftProblemField(d, 'Pick a valid day and time in their time zone.'),
        GiftProblemField.schedule,
      );
      expect(
        giftProblemField(d, 'Gifts can be scheduled up to a year ahead.'),
        GiftProblemField.schedule,
      );
      expect(
        giftProblemField(
          draft(recipient: 'x' * (giftNameMaxLength + 1)),
          'Keep each name under 81 characters.',
        ),
        GiftProblemField.recipient,
      );
      expect(
        giftProblemField(
          draft(buyer: 'x' * (giftNameMaxLength + 1)),
          'Keep each name under 81 characters.',
        ),
        GiftProblemField.buyer,
      );
      expect(giftProblemField(d, 'Could not open Stripe Checkout.'), isNull);
    });

    test('each real draft problem has a field', () {
      final now = DateTime.utc(2026, 12, 18);
      for (final d in [
        draft(),
        draft(recipient: 'Alex'),
        GiftDraft(
          recipientName: 'Alex',
          recipientEmail: 'alex@example.com',
          buyerName: '',
          message: '',
          sendNow: true,
          day: null,
          time: '08:00',
          zone: 'UTC',
        ),
      ]) {
        final problem = d.problem(now)!;
        expect(giftProblemField(d, problem), isNotNull, reason: problem);
      }
    });
  });

  test('use-case guides no longer call Desktop and web Premium-only', () {
    for (final doc in [kOpeningTrainingPage, kGameAnalysisPage]) {
      final text = [
        for (final block in doc.blocks)
          if (block is SiteFacts)
            for (final fact in block.items) fact.value
          else if (block is SiteFaqs)
            for (final faq in block.items)
              for (final span in faq.answer) span.text,
      ].join('\n');
      expect(text, contains('ChessEver Desktop is free to download'));
      expect(text, isNot(contains('as part of ChessEver Premium')));
      expect(text, isNot(contains('desktop access, web access')));
    }
  });
}
