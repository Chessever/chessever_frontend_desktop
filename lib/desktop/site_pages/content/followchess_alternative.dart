import 'package:chessever/desktop/site_pages/site_page_model.dart';

/// chessever.com/followchess-alternative, ported from `chessever_web_frontend`
/// `src/app/seo-landing-page.tsx` (`seoLandingPages.followchessAlternative`)
/// in the order `SeoLandingPage` renders it: lead, the two hero links, the
/// three feature sections, Common Questions and Explore ChessEver. The
/// eyebrow ("Followchess alternative") repeats the page's label and the
/// hero screenshot carries no caption, so neither is carried over. Keep the
/// copy identical to the website's.
const SitePageDocument kFollowchessAlternativePage = SitePageDocument(
  page: SitePage.followchessAlternative,
  title: 'A Modern Followchess Alternative',
  description:
      'ChessEver gives chess fans a modern way to follow tournament broadcasts, players, standings, and mobile notifications.',
  blocks: <SitePageBlock>[
    SiteCallToAction(label: 'See broadcasts', href: '/broadcast'),
    SiteCallToAction(label: 'Download ChessEver', href: '/apps#download'),
    SiteHeading('Built for today’s chess calendar'),
    SiteParagraph(<SiteSpan>[
      SiteSpan(
        'Follow selected live, upcoming, and recent events with a clean broadcast index and shareable event pages.',
      ),
    ]),
    SiteHeading('Mobile-first tournament following'),
    SiteParagraph(<SiteSpan>[
      SiteSpan(
        'ChessEver is designed around quick tournament checks, player discovery, and notifications from your phone.',
      ),
    ]),
    SiteHeading('Better discovery'),
    SiteParagraph(<SiteSpan>[
      SiteSpan(
        'Find player profiles, recent games, and broadcast pages through readable links made for search and sharing.',
      ),
    ]),
    SiteHeading('Common Questions'),
    SiteFaqs(<SiteFaq>[
      SiteFaq('Is ChessEver a replacement for Followchess?', <SiteSpan>[
        SiteSpan(
          'ChessEver is a modern alternative for fans who want live tournament broadcasts, player pages, standings, and mobile-first following.',
        ),
      ]),
      SiteFaq('Can I follow specific players?', <SiteSpan>[
        SiteSpan(
          'ChessEver includes FIDE player profile pages and links player activity back to recent games and tournament broadcasts.',
        ),
      ]),
    ]),
    SiteHeading('Explore ChessEver'),
    SiteLinks(<SiteLink>[
      SiteLink(
        label: 'Chess streams and commentary',
        href: '/watch',
        description:
            'Choose a commentary language and watch alongside live boards.',
      ),
      SiteLink(
        label: 'Broadcast index',
        href: '/broadcast',
        description: 'Open selected current and upcoming chess events.',
      ),
      SiteLink(
        label: 'Chess player rankings',
        href: '/chess-players',
        description: 'Browse FIDE rating lists and player categories.',
      ),
    ]),
  ],
);
