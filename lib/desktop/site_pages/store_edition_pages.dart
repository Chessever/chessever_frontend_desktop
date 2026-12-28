import 'package:chessever/desktop/services/mac_app_store.dart';
import 'package:chessever/desktop/services/microsoft_store.dart';
import 'package:chessever/desktop/site_pages/site_page_model.dart';

/// Website pages the Mac App Store edition does not carry: they offer other
/// editions, other platforms' apps or software installed outside the App
/// Store (App Review 2.3.10 and 2.4.5), or a gift only the website sells.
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
  SitePage.gift,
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

/// Website pages the Microsoft Store edition does not carry: they exist to
/// offer our installers and apps outside that store (Store Policies 10.1.5), or
/// sell without an account, which the Store does not allow (10.8.2).
const Set<SitePage> microsoftStoreHiddenPages = {
  SitePage.gift,
  SitePage.apps,
  SitePage.desktop,
  SitePage.mobile,
  SitePage.download,
  SitePage.tui,
};

SitePage microsoftStorePage(SitePage page) =>
    microsoftStoreHiddenPages.contains(page) ? SitePage.about : page;

/// Whether the Microsoft Store edition leaves out a link to [href], written
/// the way the website copy writes it.
bool microsoftStoreHidesHref(String href) {
  final uri = Uri.https('chessever.com').resolve(href);
  if (microsoftStoreHides(uri)) return true;
  final page = isChesseverHost(uri.host) ? SitePage.ofPath(uri.path) : null;
  return microsoftStoreHiddenPages.contains(page);
}

final Map<SitePage, SitePageDocument> _microsoftPages = {};

/// [document] as the Microsoft Store edition shows it: the website's page
/// without its download links. The legal pages stay whole.
SitePageDocument microsoftStoreDocument(SitePageDocument document) =>
    _microsoftPages[document.page] ??= switch (document.page) {
      SitePage.terms || SitePage.privacy => document,
      _ => _withoutOtherEditions(
        document,
        hidesHref: microsoftStoreHidesHref,
        otherPlatforms: null,
      ),
    };

/// One copy per page: [SitePageView] starts again when its document changes.
final Map<SitePage, SitePageDocument> _storePages = {};

/// [document] as the store edition shows it. The Privacy Policy stays whole.
SitePageDocument storeEditionDocument(SitePageDocument document) =>
    _storePages[document.page] ??= switch (document.page) {
      SitePage.about || SitePage.faq => _withoutOtherEditions(
        document,
        otherPlatforms: _otherPlatforms,
      ),
      SitePage.premium => _premium(document),
      SitePage.terms => _terms(document),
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

SitePageDocument _withoutOtherEditions(
  SitePageDocument document, {
  bool Function(String href) hidesHref = storeEditionHidesHref,
  RegExp? otherPlatforms,
}) {
  bool shown(List<SiteSpan> spans) => spans.every(
    (span) =>
        !(otherPlatforms?.hasMatch(span.text) ?? false) &&
        (span.href == null || !hidesHref(span.href!)),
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
            hidesHref(href)) {
          continue;
        }
        blocks.add(block);
      case SiteLinks(:final items, :final title):
        final kept = [
          for (final link in items)
            if (!hidesHref(link.href)) link,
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

/// The bold words that open an entry of the Terms this edition words for
/// itself. Null leaves the entry out: this edition has no ads and no trial.
const Map<String, List<SiteSpan>?> _termsEntries = {
  'Ad-Free Experience:': null,
  'Free Trials:': null,
  'Monthly Subscription:': [
    SiteSpan(
      ' Billed monthly at the price displayed in the App Store at the time of '
      'purchase.',
    ),
  ],
  'Auto-Renewal:': [
    SiteSpan(
      ' Subscriptions automatically renew until cancelled. Cancel at least 24 '
      'hours before the current period ends; Apple may charge for renewal '
      'during those final 24 hours.',
    ),
  ],
  'Billing:': [
    SiteSpan(
      ' Purchases made in this app are charged to your Apple Account through '
      'Apple in-app purchase.',
    ),
  ],
  'Cancellation:': [
    SiteSpan(' Manage your subscription in your '),
    SiteSpan(
      'Apple subscription settings',
      href: 'https://apps.apple.com/account/subscriptions',
    ),
    SiteSpan(
      '. Cancellation stops future renewals; access normally continues until '
      "the paid period ends, subject to Apple's terms.",
    ),
  ],
  'Refunds:': [
    SiteSpan(' For Apple purchases, '),
    SiteSpan(
      'request a refund from Apple',
      href: 'https://reportaproblem.apple.com/',
    ),
    SiteSpan(
      ". Refund eligibility is subject to Apple's terms and your statutory "
      'rights.',
    ),
  ],
};

const List<SiteSpan> _termsElsewhere = [
  SiteSpan('Purchases Made Elsewhere:', bold: true),
  SiteSpan(
    ' If you bought Premium outside the Mac App Store, the terms of the '
    'provider you bought it from apply to its billing, renewal, cancellation '
    'and refunds.',
  ),
];

/// The Terms beside Apple's Subscribe button: no website trial or checkout,
/// no other store, nothing this edition does not sell. The website's own text
/// stays as it is.
SitePageDocument _terms(SitePageDocument document) {
  final blocks = <SitePageBlock>[];
  var skipping = false;
  for (final block in document.blocks) {
    if (block is SiteHeading) {
      skipping =
          block.anchor == 'lifetime' ||
          block.text == '7a. Affiliate & Creator Program';
    }
    if (skipping) continue;
    if (block is! SiteList) {
      blocks.add(block);
      continue;
    }
    final items = <List<SiteSpan>>[];
    for (final item in block.items) {
      final name = item.first.text;
      if (!_termsEntries.containsKey(name)) {
        items.add(item);
      } else if (_termsEntries[name] case final words?) {
        items.add([item.first, ...words]);
      }
      if (name == 'Refunds:') items.add(_termsElsewhere);
    }
    blocks.add(SiteList(items, ordered: block.ordered));
  }
  return _copy(document, blocks);
}
