import 'package:chessever/desktop/site_pages/content/terms.dart';
import 'package:chessever/desktop/site_pages/site_page_model.dart';
import 'package:flutter_test/flutter_test.dart';

/// Every piece of text in [doc], in reading order, one entry per paragraph,
/// list item, heading or fact.
List<String> _texts(SitePageDocument doc) {
  String join(List<SiteSpan> spans) => spans.map((s) => s.text).join();
  return [
    doc.title,
    doc.description,
    for (final block in doc.blocks)
      ...switch (block) {
        SiteHeading(:final text) => [text],
        SiteParagraph(:final spans) => [join(spans)],
        SiteList(:final items) => items.map(join),
        SiteFaqs(:final items) => [
          for (final faq in items) ...[faq.question, join(faq.answer)],
        ],
        SiteFacts(:final items) => [
          for (final fact in items) '${fact.label} ${fact.value}',
        ],
        SiteTable(:final columns, :final rows) => [
          columns.join(' '),
          for (final row in rows) row.join(' '),
        ],
        SiteLinks(:final items) => [
          for (final link in items) '${link.label} ${link.description ?? ''}',
        ],
        SiteCallToAction(:final label) => [label],
      },
  ];
}

void main() {
  // Source: chessever_web_frontend/src/app/terms-of-use/page.tsx.
  group('kTermsPage', () {
    const doc = kTermsPage;
    final text = _texts(doc).join('\n');

    test('is the terms page with the website h1 and date', () {
      expect(doc.page, SitePage.terms);
      expect(doc.title, 'Terms of Use');
      expect(doc.updated, 'October 29, 2026');
    });

    test('keeps every heading: 18 h2 (1-17 and 7a) and 5 h3', () {
      final headings = doc.blocks.whereType<SiteHeading>().toList();
      expect(headings, hasLength(23));
      expect(headings.where((h) => h.level == 2), hasLength(18));
      expect(headings.where((h) => h.level == 3), hasLength(5));
      expect(headings.first.text, '1. Acceptance of Terms');
      expect(headings.last.text, '17. Contact Us');
    });

    test('carries the copy verbatim', () {
      expect(
        text,
        contains(
          'Premium features marketed as "unlimited" are subject to a '
          'fair-use ceiling of 100,000 items per feature, per account. This '
          'applies to:',
        ),
      );
      expect(
        text,
        contains(
          'Cancellation: Manage Apple subscriptions in your Apple '
          'subscription settings, Google Play subscriptions in Google Play, '
          'and Stripe subscriptions through Manage subscription on your '
          'ChessEver Account page. Cancellation stops future renewals; access '
          'normally continues until the paid period ends, subject to the '
          'provider\'s terms.',
        ),
      );
      expect(
        text,
        contains(
          'THE APP IS PROVIDED "AS IS" AND "AS AVAILABLE" WITHOUT WARRANTIES '
          'OF ANY KIND, EXPRESS OR IMPLIED,',
        ),
      );
    });

    test('keeps the website link targets', () {
      final hrefs = <String>{
        for (final block in doc.blocks)
          ...switch (block) {
            SiteParagraph(:final spans) => spans,
            SiteList(:final items) => items.expand((i) => i),
            _ => const <SiteSpan>[],
          }.map((s) => s.href).whereType<String>(),
      };
      expect(
        hrefs,
        containsAll(<String>[
          'mailto:info@chessever.com',
          'https://apps.apple.com/account/subscriptions',
          'https://play.google.com/store/account/subscriptions',
          '/account',
          'https://reportaproblem.apple.com/',
          '/privacy-policy#account-deletion',
          'https://partner.chessever.com',
          'https://x.com/chesseverapp',
        ]),
      );
    });

    test('sections carry the website\'s element ids', () {
      final anchors = {
        for (final heading in doc.blocks.whereType<SiteHeading>())
          if (heading.anchor != null) heading.anchor!: heading.text,
      };
      expect(anchors, {
        'fair-use': 'Fair Use of "Unlimited" Features:',
        'billing': 'Billing Terms:',
        'lifetime': 'Lifetime Purchase:',
      });
    });
  });
}
