import 'package:flutter/foundation.dart';

import 'package:chessever/desktop/services/broadcast_watch.dart';
import 'package:chessever/desktop/services/chesscom_archive.dart';

/// The chessever.com content pages the app carries (the website footer's
/// About, FAQ, Privacy and Terms, plus its marketing pages), so the browser
/// app can stand in for the website.
///
/// Each page is a [SitePageDocument] ported from the website's source in
/// `chessever_web_frontend/src/app/<slug>/` and rendered by one desktop view.
/// Keep the copy identical to the website's; when a page changes there,
/// change it here too.
enum SitePage {
  about('/about', 'About'),
  faq('/faq', 'FAQ'),
  privacy('/privacy-policy', 'Privacy policy'),
  terms('/terms-of-use', 'Terms of use'),
  apps('/apps', 'Apps'),
  desktop('/desktop', 'ChessEver Desktop'),
  mobile('/mobile', 'ChessEver Mobile'),
  download('/download', 'Download ChessEver'),
  fidePlayerProfiles('/fide-chess-player-profiles', 'FIDE player profiles'),
  openingTraining(
    '/use-cases/chess-opening-training',
    'Chess opening training',
  ),
  gameAnalysis('/use-cases/game-analysis', 'Chess game analysis'),
  mcpSetup('/mcp/setup', 'Public MCP setup'),
  tui('/tui', 'ChessEver Terminal'),
  followchessAlternative('/followchess-alternative', 'Followchess alternative'),
  chessbaseAlternative('/chessbase-alternative', 'ChessBase alternative'),
  watch('/watch', 'Watch'),
  watchAbout('/watch/about', 'About ChessEver Watch'),
  creators('/watch/creators', 'Chess Creators'),
  learn('/learn', 'Learn'),
  chesscomEvents('/events/chesscom', 'Chess.com Events'),
  premium('/premium', 'Premium'),
  gift('/gift', 'Gift Premium');

  const SitePage(this.path, this.label);

  /// Labels a page carried before, so a tab restored from an older session
  /// (its title is the label it was opened with) still finds its page.
  static const Map<String, SitePage> formerLabels = {'Give Premium': gift};

  static const marketingPages = [
    followchessAlternative,
    apps,
    mobile,
    desktop,
    chessbaseAlternative,
    premium,
  ];

  static const landingPages = [
    desktop,
    mobile,
    download,
    fidePlayerProfiles,
    openingTraining,
    gameAnalysis,
    mcpSetup,
    tui,
  ];

  /// The website path, which is also the app's address for the page.
  final String path;

  /// Short name for tabs, menus and links.
  final String label;

  /// The page's canonical address on chessever.com.
  Uri get websiteUri => Uri.https('chessever.com', path);

  /// The same page in the browser app.
  Uri get webAppUri => Uri.https('app.chessever.com', path);

  /// Explicit links to the website's pricing, installation and Watch pages.
  static bool usesWebsite(Uri uri) {
    const promo = {'promo_code', 'promo', 'discount_code', 'af_sub2'};
    final query = uri.queryParameters;
    return switch (ofPath(uri.path)) {
      premium => query.keys.any(
        const {
          'action',
          'affiliate_code',
          'af_sub1',
          'return_to',
          'currency',
          ...promo,
        }.contains,
      ),
      apps => query.keys.any(
        const {...promo, 'affiliate_code', 'af_sub1'}.contains,
      ),
      _ => false,
    };
  }

  static SitePage? ofPath(String path) {
    final normalized =
        path.length > 1 && path.endsWith('/')
            ? path.substring(0, path.length - 1)
            : path;
    if (RegExp(
      r'^/watch/creators/language/[a-z]+(?:-[a-z]+){0,4}$',
    ).hasMatch(normalized)) {
      return creators;
    }
    if (parseBroadcastWatchPath(normalized) != null) return watch;
    if (parseChesscomArchivePath(normalized) != null) return chesscomEvents;
    if (normalized == '/download/app') return download;
    for (final page in values) {
      if (page.path == normalized) return page;
    }
    return null;
  }
}

/// One page of website copy.
@immutable
class SitePageDocument {
  const SitePageDocument({
    required this.page,
    required this.title,
    required this.description,
    required this.blocks,
    this.updated,
  });

  final SitePage page;

  /// The page's main heading (the website's `h1`).
  final String title;

  /// The standfirst under the title (the website's lead paragraph or meta
  /// description when the page shows one).
  final String description;

  /// "Last updated" line for legal pages, verbatim (e.g. "July 1, 2026").
  final String? updated;

  final List<SitePageBlock> blocks;
}

/// A run of text with optional emphasis or a link. Paragraphs are lists of
/// spans so inline links and bold words survive the port.
@immutable
class SiteSpan {
  const SiteSpan(this.text, {this.href, this.bold = false});

  final String text;

  /// Root-relative website path (`/premium`) or absolute URL
  /// (`mailto:info@chessever.com`, `https://…`).
  final String? href;
  final bool bold;
}

/// Content blocks in reading order.
@immutable
sealed class SitePageBlock {
  const SitePageBlock();
}

/// A section heading. [level] 2 is a section, 3 a subsection.
final class SiteHeading extends SitePageBlock {
  const SiteHeading(this.text, {this.level = 2, this.anchor});
  final String text;
  final int level;

  /// The website's element id for this section (`billing` for
  /// `/terms-of-use#billing`), so a link with that fragment lands here.
  final String? anchor;
}

final class SiteParagraph extends SitePageBlock {
  const SiteParagraph(this.spans);
  final List<SiteSpan> spans;
}

/// A bulleted (or numbered) list; each item is a paragraph's spans.
final class SiteList extends SitePageBlock {
  const SiteList(this.items, {this.ordered = false});
  final List<List<SiteSpan>> items;
  final bool ordered;
}

/// Question and answer pairs (FAQ sections).
final class SiteFaqs extends SitePageBlock {
  const SiteFaqs(this.items);
  final List<SiteFaq> items;
}

@immutable
class SiteFaq {
  const SiteFaq(this.question, this.answer);
  final String question;
  final List<SiteSpan> answer;
}

/// Short label/value facts shown together (the website's fact grids and
/// comparison rows).
final class SiteFacts extends SitePageBlock {
  const SiteFacts(this.items, {this.title});
  final String? title;
  final List<SiteFact> items;
}

@immutable
class SiteFact {
  const SiteFact(this.label, this.value);
  final String label;
  final String value;
}

/// A comparison table (marketing "ChessEver vs …" grids). The first column
/// holds row labels; [columns] are the header cells.
final class SiteTable extends SitePageBlock {
  const SiteTable({
    required this.columns,
    required this.rows,
    this.title,
    this.cellSpans = const {},
  });
  final String? title;
  final List<String> columns;
  final List<List<String>> rows;

  /// Cells that carry links or emphasis, keyed by (row, column), both
  /// 0-based over [rows]. Their spans are drawn in place of the cell's plain
  /// string, which stays in [rows] as the cell's text.
  final Map<(int, int), List<SiteSpan>> cellSpans;
}

/// Links to other pages with a one-line description each.
final class SiteLinks extends SitePageBlock {
  const SiteLinks(this.items, {this.title});
  final String? title;
  final List<SiteLink> items;
}

@immutable
class SiteLink {
  const SiteLink({required this.label, required this.href, this.description});
  final String label;
  final String href;
  final String? description;
}

/// A call to action (one primary link, e.g. "Explore Desktop").
final class SiteCallToAction extends SitePageBlock {
  const SiteCallToAction({required this.label, required this.href});
  final String label;
  final String href;
}
