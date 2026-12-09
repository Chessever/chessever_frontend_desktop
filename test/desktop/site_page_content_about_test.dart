import 'package:chessever/desktop/site_pages/content/about.dart';
import 'package:chessever/desktop/site_pages/site_page_model.dart';
import 'package:flutter_test/flutter_test.dart';

/// Every piece of text a document carries, in reading order.
String _documentText(SitePageDocument doc) {
  final parts = <String>[
    doc.title,
    doc.description,
    if (doc.updated != null) doc.updated!,
  ];
  String spans(List<SiteSpan> runs) => runs.map((s) => s.text).join();
  for (final block in doc.blocks) {
    switch (block) {
      case SiteHeading(:final text):
        parts.add(text);
      case SiteParagraph(spans: final runs):
        parts.add(spans(runs));
      case SiteList(:final items):
        parts.addAll(items.map(spans));
      case SiteFaqs(:final items):
        for (final faq in items) {
          parts
            ..add(faq.question)
            ..add(spans(faq.answer));
        }
      case SiteFacts(:final title, :final items):
        if (title != null) parts.add(title);
        for (final fact in items) {
          parts
            ..add(fact.label)
            ..add(fact.value);
        }
      case SiteTable(:final title, :final columns, :final rows):
        if (title != null) parts.add(title);
        parts.addAll(columns);
        for (final row in rows) {
          parts.addAll(row);
        }
      case SiteLinks(:final title, :final items):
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

void main() {
  test('About page matches chessever.com/about', () {
    const doc = kAboutPage;
    expect(doc.page, SitePage.about);
    // The website's h1 ("Built by chess players,<br/>for chess players.").
    expect(doc.title, 'Built by chess players, for chess players.');

    // src/app/about/page.tsx has 6 h2 (Mission, Product, Team, Journey,
    // Industry Context, closing CTA) and 6 h3 (four feature cards, two team
    // members): 12 headings.
    final headings = doc.blocks.whereType<SiteHeading>().toList();
    expect(headings.length, 12);
    expect(headings.where((h) => h.level == 2).length, 6);
    expect(headings.where((h) => h.level == 3).length, 6);

    final text = _documentText(doc);
    for (final sentence in const <String>[
      'Chess is experiencing a global renaissance.',
      'At age 14, he became the youngest player to represent Azerbaijan\'s '
          'Olympic chess team, a record that still stands.',
      'We understand the game from both sides of the board, and both sides '
          'of the screen.',
    ]) {
      expect(text, contains(sentence));
    }
  });
}
