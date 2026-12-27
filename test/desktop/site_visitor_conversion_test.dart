import 'package:flutter_test/flutter_test.dart';

import 'package:chessever/desktop/auth/visitor_gate.dart';
import 'package:chessever/desktop/services/billing/gift_checkout.dart';
import 'package:chessever/desktop/site_pages/content/landing_guides.dart';
import 'package:chessever/desktop/site_pages/site_page_model.dart';
import 'package:chessever/desktop/site_pages/widgets/site_gift_page.dart';
import 'package:chessever/desktop/site_pages/widgets/site_visitor_sign_up.dart';

/// Wave 3 of the signed-out visitor experience on the site pages: the
/// closing free-account invitation, the gift page's price, preview and
/// field-level validation, and the use-case guides' Premium copy.
void main() {
  tearDown(() => debugVisitorGateNeedsAccount = null);

  group('closing sign-up section', () {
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
