import 'package:chessever/desktop/site_pages/content/privacy.dart';
import 'package:chessever/desktop/site_pages/site_page_model.dart';
import 'package:flutter_test/flutter_test.dart';

/// Every string a reader can see on the page, in reading order.
String _pageText(SitePageDocument doc) {
  String spans(List<SiteSpan> s) => s.map((span) => span.text).join();
  final out = <String>[doc.title, doc.description, doc.updated ?? ''];
  for (final block in doc.blocks) {
    switch (block) {
      case SiteHeading(:final text):
        out.add(text);
      case SiteParagraph(spans: final s):
        out.add(spans(s));
      case SiteList(:final items):
        out.addAll(items.map(spans));
      case SiteFaqs(:final items):
        for (final faq in items) {
          out
            ..add(faq.question)
            ..add(spans(faq.answer));
        }
      case SiteFacts(:final items, :final title):
        out.add(title ?? '');
        for (final fact in items) {
          out
            ..add(fact.label)
            ..add(fact.value);
        }
      case SiteTable(:final columns, :final rows, :final title):
        out
          ..add(title ?? '')
          ..addAll(columns);
        for (final row in rows) {
          out.addAll(row);
        }
      case SiteLinks(:final items, :final title):
        out.add(title ?? '');
        for (final link in items) {
          out
            ..add(link.label)
            ..add(link.description ?? '');
        }
      case SiteCallToAction(:final label):
        out.add(label);
    }
  }
  return out.join('\n');
}

void main() {
  test('privacy page matches chessever.com/privacy-policy', () {
    expect(kPrivacyPage.page, SitePage.privacy);
    expect(kPrivacyPage.title, 'Privacy Policy');
    expect(kPrivacyPage.updated, 'October 29, 2026');

    // page.tsx has 14 h2 headings and 6 h3 headings.
    final headings = kPrivacyPage.blocks.whereType<SiteHeading>().toList();
    expect(headings.where((h) => h.level == 2), hasLength(14));
    expect(headings.where((h) => h.level == 3), hasLength(6));
    expect(headings, hasLength(20));

    final text = _pageText(kPrivacyPage);
    expect(
      text,
      contains(
        'If you choose Sign in with Google, Google provides ChessEver with your email address, name, profile photo, and a unique Google account identifier.',
      ),
    );
    expect(
      text,
      contains(
        'Removing associated service data and disconnecting Sign in with Apple are separate steps.',
      ),
    );
    expect(
      text,
      contains(
        'ChessEver’s browser extensions display content from our embedded widgets.',
      ),
    );
  });

  test('privacy page keeps the website links', () {
    final hrefs = <String>{
      for (final block in kPrivacyPage.blocks)
        if (block is SiteParagraph)
          for (final span in block.spans)
            if (span.href != null) span.href!,
    };
    expect(
      hrefs,
      containsAll(<String>[
        '/account',
        '/terms-of-use#billing',
        'mailto:info@chessever.com',
        'https://apps.apple.com/account/subscriptions',
        'https://developers.cloudflare.com/workers-ai/platform/data-usage/',
        'https://myadcenter.google.com/',
        'https://www.youtube.com/t/terms',
        'https://policies.google.com/privacy',
      ]),
    );
  });
  test('the provider table links each provider\'s privacy policy', () {
    final table = kPrivacyPage.blocks.whereType<SiteTable>().single;
    final links = <(String, String)>[
      for (final entry in table.cellSpans.entries)
        for (final span in entry.value)
          if (span.href != null) (table.rows[entry.key.$1][0], span.href!),
    ];
    expect(links, <(String, String)>[
      ('Stripe', 'https://stripe.com/privacy'),
      ('Supabase', 'https://supabase.com/privacy'),
      (
        'Cloudflare, Inc. (Workers AI)',
        'https://www.cloudflare.com/privacypolicy/',
      ),
      ('TinyFish Inc.', 'https://www.tinyfish.ai/privacy-policy'),
      ('Google AdSense', 'https://policies.google.com/privacy'),
      ('YouTube (Google LLC)', 'https://policies.google.com/privacy'),
      (
        'Twitch (Twitch Interactive, Inc.)',
        'https://www.twitch.tv/p/legal/privacy-notice/',
      ),
      ('Kick (Kick Streaming Pty Ltd)', 'https://kick.com/privacy-policy'),
    ]);
    // The spans read exactly as the plain cell they replace.
    for (final MapEntry(key: (row, column), value: spans)
        in table.cellSpans.entries) {
      expect(
        spans.map((s) => s.text).join(),
        table.rows[row][column],
        reason: table.rows[row][0],
      );
    }
  });

  test('sections carry the website\'s element ids', () {
    final anchors = {
      for (final heading in kPrivacyPage.blocks.whereType<SiteHeading>())
        if (heading.anchor != null) heading.anchor!: heading.text,
    };
    expect(anchors, {
      'ai-assistant': '4b. AI Assistant (Botvinnik)',
      'account-deletion': '6. Data Retention and Account Deletion',
    });
  });
}
