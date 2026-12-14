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
    expect(doc.title, 'About ChessEver');
    expect(
      doc.blocks.whereType<SiteHeading>().map((heading) => heading.anchor),
      containsAllInOrder([
        'download',
        'features',
        'community',
        'team',
        'chess-data',
      ]),
    );

    final text = _documentText(doc);
    for (final sentence in const <String>[
      'Keep the board and commentary together when a stream is available',
      'Rated by ChessEver users',
      'Kedar Naik',
      'The full ChessEver workspace came to the web',
      'An official result can be available even when there are no moves to replay.',
    ]) {
      expect(text, contains(sentence));
    }
  });
}
