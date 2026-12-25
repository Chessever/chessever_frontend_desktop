import 'package:chessever/desktop/services/mac_app_store.dart';
import 'package:chessever/desktop/site_pages/site_page_model.dart';

/// Website pages the Mac App Store edition does not carry: they offer other
/// editions, other platforms' apps or software installed outside the App
/// Store (App Review 2.3.10 and 2.4.5).
const Set<SitePage> storeEditionHiddenPages = {
  SitePage.apps,
  SitePage.desktop,
  SitePage.mobile,
  SitePage.download,
  SitePage.openingTraining,
  SitePage.gameAnalysis,
  SitePage.tui,
  SitePage.followchessAlternative,
  SitePage.chessbaseAlternative,
};

/// The page shown when [page] is asked for: About stands in for a hidden one.
SitePage storeEditionPage(SitePage page) =>
    storeEditionHiddenPages.contains(page) ? SitePage.about : page;

/// Whether the store edition leaves out a link to [href], written the way
/// the website copy writes it.
bool storeEditionHidesHref(String href) {
  final uri = Uri.https('chessever.com').resolve(href);
  if (isOtherEditionDownload(uri)) return true;
  final page = isChesseverHost(uri.host) ? SitePage.ofPath(uri.path) : null;
  return storeEditionHiddenPages.contains(page);
}

/// One copy per page: [SitePageView] starts again when its document changes.
final Map<SitePage, SitePageDocument> _storePages = {};

/// [document] as the store edition shows it. The legal pages stay whole.
SitePageDocument storeEditionDocument(SitePageDocument document) =>
    _storePages[document.page] ??= switch (document.page) {
      SitePage.about || SitePage.faq => _withoutOtherEditions(document),
      SitePage.premium => _premium(document),
      _ => document,
    };

SitePageDocument _copy(SitePageDocument from, List<SitePageBlock> blocks) =>
    SitePageDocument(
      page: from.page,
      title: from.title,
      description: from.description,
      updated: from.updated,
      blocks: blocks,
    );

/// Sections that only list downloads and other stores, by anchor.
const _otherEditionSections = {'download', 'community'};
final _otherPlatforms = RegExp('Android|Google Play|Windows|Linux');

SitePageDocument _withoutOtherEditions(SitePageDocument document) {
  bool shown(List<SiteSpan> spans) => spans.every(
    (span) =>
        !_otherPlatforms.hasMatch(span.text) &&
        (span.href == null || !storeEditionHidesHref(span.href!)),
  );
  final blocks = <SitePageBlock>[];
  var skipping = false;
  for (final block in document.blocks) {
    if (block is SiteHeading && block.level == 2) {
      skipping = _otherEditionSections.contains(block.anchor);
    }
    if (skipping) continue;
    switch (block) {
      case SiteCallToAction(:final href):
        if (href.startsWith('#') &&
                _otherEditionSections.contains(href.substring(1)) ||
            storeEditionHidesHref(href)) {
          continue;
        }
        blocks.add(block);
      case SiteLinks(:final items, :final title):
        final kept = [
          for (final link in items)
            if (!storeEditionHidesHref(link.href)) link,
        ];
        if (kept.isNotEmpty) blocks.add(SiteLinks(kept, title: title));
      case SiteFaqs(:final items):
        blocks.add(
          SiteFaqs([
            for (final faq in items)
              if (shown(faq.answer)) faq,
          ]),
        );
      case SiteParagraph(:final spans):
        if (shown(spans)) blocks.add(block);
      default:
        blocks.add(block);
    }
  }
  return _copy(document, blocks);
}

/// Premium sentences that sell the plan with other platforms or their ads.
const Map<String, String> _premiumText = {
  'Follow, explore and prepare your way. On mobile and web, eligible advanced '
          'tools can also be unlocked by watching an ad.':
      'Follow, explore and prepare your way.',
  'Unlock ChessEver Premium on iOS, Android, desktop and the web.':
      'Unlock ChessEver Premium on all your devices.',
  'One subscription unlocks Premium on iOS, Android, ChessEver Desktop and the web.':
      'One subscription unlocks Premium on every device where you sign in to '
      'your ChessEver account.',
};

SitePageDocument _premium(SitePageDocument document) {
  String text(String value) => _premiumText[value] ?? value;
  List<SiteSpan> spans(List<SiteSpan> from) => [
    for (final span in from)
      SiteSpan(text(span.text), href: span.href, bold: span.bold),
  ];
  return _copy(document, [
    for (final block in document.blocks)
      switch (block) {
        SiteParagraph() => SiteParagraph(spans(block.spans)),
        SiteFacts() => SiteFacts([
          for (final fact in block.items)
            // This edition has no ads to remove.
            if (fact.label != 'Ad-free experience')
              SiteFact(fact.label, text(fact.value)),
        ], title: block.title),
        SiteFaqs() => SiteFaqs([
          for (final faq in block.items)
            SiteFaq(faq.question, spans(faq.answer)),
        ]),
        _ => block,
      },
  ]);
}
