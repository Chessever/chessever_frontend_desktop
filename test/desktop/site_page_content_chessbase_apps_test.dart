import 'package:chessever/desktop/site_pages/content/apps.dart';
import 'package:chessever/desktop/site_pages/content/chessbase_alternative.dart';
import 'package:chessever/desktop/site_pages/site_page_model.dart';
import 'package:flutter_test/flutter_test.dart';

String _spans(List<SiteSpan> spans) => spans.map((s) => s.text).join();

/// Every visible string of [doc], joined, so copy can be found verbatim.
String _allText(SitePageDocument doc) {
  final parts = <String>[doc.title, doc.description];
  for (final block in doc.blocks) {
    switch (block) {
      case SiteHeading(:final text):
        parts.add(text);
      case SiteParagraph(:final spans):
        parts.add(_spans(spans));
      case SiteList(:final items):
        parts.addAll(items.map(_spans));
      case SiteFaqs(:final items):
        for (final faq in items) {
          parts
            ..add(faq.question)
            ..add(_spans(faq.answer));
        }
      case SiteFacts(:final items, :final title):
        if (title != null) parts.add(title);
        for (final fact in items) {
          parts
            ..add(fact.label)
            ..add(fact.value);
        }
      case SiteTable(:final columns, :final rows, :final title):
        if (title != null) parts.add(title);
        parts.addAll(columns);
        for (final row in rows) {
          parts.addAll(row);
        }
      case SiteLinks(:final items, :final title):
        if (title != null) parts.add(title);
        for (final link in items) {
          parts.add(link.label);
          if (link.description != null) parts.add(link.description!);
        }
      case SiteCallToAction(:final label):
        parts.add(label);
    }
  }
  return parts.join('\n');
}

int _headings(SitePageDocument doc) =>
    doc.blocks.whereType<SiteHeading>().length;

Iterable<String> _hrefs(SitePageDocument doc) sync* {
  for (final block in doc.blocks) {
    switch (block) {
      case SiteParagraph(:final spans):
        yield* spans.map((s) => s.href).whereType<String>();
      case SiteLinks(:final items):
        yield* items.map((l) => l.href);
      case SiteCallToAction(:final href):
        yield href;
      default:
        break;
    }
  }
}

void main() {
  group('ChessBase alternative page', () {
    const doc = kChessbaseAlternativePage;

    test('title is the website h1', () {
      expect(doc.page, SitePage.chessbaseAlternative);
      expect(doc.title, 'A modern ChessBase alternative.');
    });

    test('carries the website headings', () {
      // page.tsx: 5 h2 + 3 essentials h3 = 8. The 8 FAQ h3 questions are
      // a SiteFaqs block.
      expect(_headings(doc), 8);
      final faqs = doc.blocks.whereType<SiteFaqs>().single;
      expect(faqs.items, hasLength(8));
    });

    test('keeps the copy verbatim', () {
      final text = _allText(doc);
      expect(
        text,
        contains(
          'ChessEver Desktop is not a ChessBase clone. It focuses on the '
          'essential database and preparation workflow, with live chess built '
          'in.',
        ),
      );
      expect(
        text,
        contains(
          'Prepare by color, choose individual sources, or combine a '
          'player’s complete game history.',
        ),
      );
      expect(
        text,
        contains(
          'No. ChessEver Desktop currently supports PGN rather than '
          'proprietary ChessBase database formats. Export a ChessBase '
          'database as PGN before importing it into ChessEver.',
        ),
      );
    });
  });

  group('Apps page', () {
    const doc = kAppsPage;

    test('title is the website h1', () {
      expect(doc.page, SitePage.apps);
      expect(doc.title, 'Your chess workspace. Right in your browser.');
    });

    test('carries the website headings', () {
      // AppsMarketing.tsx: 5 h2 + 3 shared-feature h3 = 8.
      expect(_headings(doc), 8);
      final faqs = doc.blocks.whereType<SiteFaqs>().single;
      expect(faqs.items, hasLength(4));
    });

    test('keeps the copy verbatim', () {
      final text = _allText(doc);
      expect(
        text,
        contains(
          'Explore a player\'s games from ChessEver, Chess.com and Lichess, '
          'and build a practical opening tree.',
        ),
      );
      expect(
        text,
        contains(
          'Prefer the mobile app? Keep the players and tournaments you follow '
          'close, wherever the day takes you.',
        ),
      );
      expect(
        text,
        contains(
          'It has now become my favorite chess app for following live games. '
          'It’s easy to use, very intuitive, and has a clean, user-friendly '
          'interface.',
        ),
      );
    });

    test('links the website downloads, Silicon as Chessever.dmg', () {
      final hrefs = _hrefs(doc).toList();
      expect(
        hrefs,
        containsAll(<String>[
          'https://apps.apple.com/us/app/chessever/id6752567269',
          'https://play.google.com/store/apps/details?id=com.chessEver.app',
          'https://chessever.com/updates/desktop/downloads/Chessever.dmg',
          'https://chessever.com/updates/desktop/downloads/Chessever-intel.dmg',
          'https://chessever.com/updates/desktop/downloads/Chessever-Setup.exe',
          'https://chessever.com/updates/desktop/downloads/Chessever.deb',
        ]),
      );
      expect(hrefs.where((h) => h.contains('arm64')), isEmpty);
    });

    test('the testimonial credit reads as the website\'s', () {
      final credit = doc.blocks.whereType<SiteParagraph>().singleWhere(
        (p) => p.spans.any((s) => s.text == 'Susan Polgar'),
      );
      expect(
        _spans(credit.spans),
        'GM Susan Polgar Former Women’s World Champion View original',
      );
      expect(
        credit.spans.last.href,
        'https://x.com/SusanPolgar/status/2102004863257219485',
      );
    });

    test('the Mac downloads are the website chooser\'s two choices', () {
      final mac = doc.blocks.whereType<SiteLinks>().singleWhere(
        (links) => links.title == 'macOS',
      );
      expect(
        [
          for (final link in mac.items)
            (link.label, link.description, link.href),
        ],
        <(String, String?, String)>[
          (
            'Apple Silicon',
            'M1, M2, M3, M4 and later',
            'https://chessever.com/updates/desktop/downloads/Chessever.dmg',
          ),
          (
            'Intel',
            'Intel Macs (2010s–2020)',
            'https://chessever.com/updates/desktop/downloads/Chessever-intel.dmg',
          ),
        ],
      );
      expect(_allText(doc), isNot(contains('macOS (')));
    });

    test('sections carry the website\'s element ids', () {
      final anchors = {
        for (final heading in doc.blocks.whereType<SiteHeading>())
          if (heading.anchor != null) heading.anchor!: heading.text,
      };
      expect(anchors, {
        'mobile': 'Take the game with you.',
        'desktop': 'Prefer an installed app?',
        'download': 'Follow chess better.',
      });
    });
  });
}
