import 'package:chessever/desktop/site_pages/site_page_model.dart';

/// chessever.com/faq, ported from `chessever_web_frontend`
/// `src/app/canonical-page-content.ts` (`faqContent`) as rendered by
/// `src/app/canonical-info-page.tsx`. The page has no facts, sections or
/// primary call to action, so it is the lead, the questions and the related
/// pages. Keep the copy identical to the website's.
const SitePageDocument kFaqPage = SitePageDocument(
  page: SitePage.faq,
  title: 'ChessEver FAQ',
  description:
      'Quick answers about ChessEver Premium, supported platforms, and features.',
  blocks: <SitePageBlock>[
    SiteHeading('Frequently asked questions'),
    SiteFaqs(<SiteFaq>[
      SiteFaq('What is ChessEver?', <SiteSpan>[
        SiteSpan(
          'ChessEver helps you follow live tournaments, players, standings, and games, then analyze them on mobile or desktop.',
        ),
      ]),
      SiteFaq('Who is ChessEver for?', <SiteSpan>[
        SiteSpan(
          'ChessEver is for chess fans, players, coaches, and creators who follow professional chess or study games.',
        ),
      ]),
      SiteFaq('Does ChessEver work on desktop?', <SiteSpan>[
        SiteSpan(
          'Yes. ChessEver Desktop supports macOS, Windows, and Debian/Ubuntu Linux.',
        ),
      ]),
      SiteFaq('How much does ChessEver cost?', <SiteSpan>[
        SiteSpan(
          'The iOS and Android apps are free to download. Premium adds advanced search, unlimited favorites, preparation tools, and Desktop and web access.',
        ),
      ]),
      SiteFaq(
        'What makes ChessEver different from Lichess or Chess.com tools?',
        <SiteSpan>[
          SiteSpan(
            'Lichess and Chess.com focus mainly on playing. ChessEver focuses on following professional chess and studying its games.',
          ),
        ],
      ),
      SiteFaq('Is ChessEver a Followchess alternative?', <SiteSpan>[
        SiteSpan(
          'Yes. ChessEver offers live boards, tournament pages, standings, player context, and personalized following on mobile and desktop.',
        ),
      ]),
      SiteFaq('Which chess tournaments can I follow on ChessEver?', <SiteSpan>[
        SiteSpan(
          'ChessEver covers major international events and other available professional broadcasts. See Broadcasts for current, upcoming, and recent events.',
        ),
      ]),
      SiteFaq('Does ChessEver show FIDE ratings?', <SiteSpan>[
        SiteSpan(
          'Yes. Player pages show available official FIDE classical, rapid, and blitz ratings alongside recent games and tournament activity.',
        ),
      ]),
      SiteFaq('Can I analyze games, import PGNs, and train openings?', <
        SiteSpan
      >[
        SiteSpan(
          'Yes. ChessEver Desktop supports game analysis, PGN import, database search, opening work, and player preparation.',
        ),
      ]),
      SiteFaq('Where can I contact ChessEver?', <SiteSpan>[
        SiteSpan('Contact us at info@chessever.com.'),
      ]),
    ]),
    SiteHeading('Related pages'),
    SiteLinks(<SiteLink>[
      SiteLink(
        label: 'ChessEver Desktop',
        href: '/desktop',
        description:
            'Desktop chess workspace for PGNs, search, analysis, and prep.',
      ),
      SiteLink(
        label: 'ChessEver Premium',
        href: '/premium',
        description:
            'Premium subscription details and cross-platform features.',
      ),
      SiteLink(
        label: 'Opening Training',
        href: '/use-cases/chess-opening-training',
        description: 'Use PGN import, database search, and prep workflows.',
      ),
      SiteLink(
        label: 'Game Analysis',
        href: '/use-cases/game-analysis',
        description: 'Analyze live games, imported PGNs, and player context.',
      ),
    ]),
  ],
);
