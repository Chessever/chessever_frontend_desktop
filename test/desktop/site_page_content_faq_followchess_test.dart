import 'package:chessever/desktop/site_pages/content/faq.dart';
import 'package:chessever/desktop/site_pages/content/followchess_alternative.dart';
import 'package:chessever/desktop/site_pages/site_page_model.dart';
import 'package:flutter_test/flutter_test.dart';

String _spans(List<SiteSpan> spans) => spans.map((s) => s.text).join();

/// Every visible string of [doc], one per line, for verbatim checks.
String _text(SitePageDocument doc) {
  final out = <String>[doc.title, doc.description];
  for (final block in doc.blocks) {
    switch (block) {
      case SiteHeading(:final text):
        out.add(text);
      case SiteParagraph(:final spans):
        out.add(_spans(spans));
      case SiteList(:final items):
        out.addAll(items.map(_spans));
      case SiteFaqs(:final items):
        for (final faq in items) {
          out
            ..add(faq.question)
            ..add(_spans(faq.answer));
        }
      case SiteFacts(:final items, :final title):
        if (title != null) out.add(title);
        for (final fact in items) {
          out
            ..add(fact.label)
            ..add(fact.value);
        }
      case SiteTable(:final columns, :final rows, :final title):
        if (title != null) out.add(title);
        out
          ..addAll(columns)
          ..addAll(rows.expand((row) => row));
      case SiteLinks(:final items, :final title):
        if (title != null) out.add(title);
        for (final link in items) {
          out.add(link.label);
          if (link.description != null) out.add(link.description!);
        }
      case SiteCallToAction(:final label):
        out.add(label);
    }
  }
  return out.join('\n');
}

int _headings(SitePageDocument doc) =>
    doc.blocks.whereType<SiteHeading>().length;

void main() {
  group('FAQ page (canonical-page-content.ts faqContent)', () {
    test('title is the website h1', () {
      expect(kFaqPage.page, SitePage.faq);
      expect(kFaqPage.title, 'ChessEver FAQ');
    });

    test('keeps the section headings and the h3 entries', () {
      // canonical-info-page.tsx renders two h2s for this page ("Frequently
      // asked questions", "Related pages"); facts and sections are empty.
      // Its h3s are the 10 questions and the 4 related-link labels, carried
      // by SiteFaqs and SiteLinks.
      expect(_headings(kFaqPage), 2);
      expect(kFaqPage.blocks.whereType<SiteFaqs>().single.items, hasLength(10));
      expect(kFaqPage.blocks.whereType<SiteLinks>().single.items, hasLength(4));
    });

    test('copy is verbatim', () {
      final text = _text(kFaqPage);
      expect(
        text,
        contains(
          'Lichess and Chess.com focus mainly on playing. ChessEver focuses on following professional chess and studying its games.',
        ),
      );
      expect(
        text,
        contains(
          'Yes. ChessEver Desktop supports macOS, Windows, and Debian/Ubuntu Linux.',
        ),
      );
      expect(text, contains('Contact us at info@chessever.com.'));
    });
  });

  group('Followchess alternative (seo-landing-page.tsx)', () {
    test('title is the website h1', () {
      expect(kFollowchessAlternativePage.page, SitePage.followchessAlternative);
      expect(
        kFollowchessAlternativePage.title,
        'A Modern Followchess Alternative',
      );
    });

    test('keeps the section headings and the h3 entries', () {
      // SeoLandingPage renders five h2s: the three feature sections, "Common
      // Questions" and "Explore ChessEver". Its h3s are the 2 questions and
      // the 3 related-link labels, carried by SiteFaqs and SiteLinks.
      expect(_headings(kFollowchessAlternativePage), 5);
      expect(
        kFollowchessAlternativePage.blocks.whereType<SiteFaqs>().single.items,
        hasLength(2),
      );
      expect(
        kFollowchessAlternativePage.blocks.whereType<SiteLinks>().single.items,
        hasLength(3),
      );
    });

    test('copy is verbatim', () {
      final text = _text(kFollowchessAlternativePage);
      expect(text, contains('Built for today’s chess calendar'));
      expect(
        text,
        contains(
          'ChessEver is designed around quick tournament checks, player discovery, and notifications from your phone.',
        ),
      );
      expect(
        text,
        contains(
          'ChessEver includes FIDE player profile pages and links player activity back to recent games and tournament broadcasts.',
        ),
      );
    });
  });
}
