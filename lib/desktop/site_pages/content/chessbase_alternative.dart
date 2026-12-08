import 'package:chessever/desktop/site_pages/site_page_model.dart';

/// chessever.com/chessbase-alternative, ported from
/// `chessever_web_frontend/src/app/chessbase-alternative/page.tsx`.
///
/// The section kickers ("The essentials", "Practical questions", …) and the
/// two product screenshots are left out: they are decoration on the website.
const SitePageDocument kChessbaseAlternativePage = SitePageDocument(
  page: SitePage.chessbaseAlternative,
  title: 'A modern ChessBase alternative.',
  description:
      'ChessEver Desktop is not a ChessBase clone. It focuses on the essential '
      'database and preparation workflow, with live chess built in.',
  blocks: <SitePageBlock>[
    SiteCallToAction(label: 'Explore ChessEver Desktop', href: '/desktop'),
    SiteHeading('Serious preparation. Less switching between tools.'),
    SiteHeading('Bring the games together', level: 3),
    SiteParagraph(<SiteSpan>[
      SiteSpan(
        'Work with ChessEver, Chess.com, and Lichess from one player '
        'preparation library.',
      ),
    ]),
    SiteHeading('Build practical opening trees', level: 3),
    SiteParagraph(<SiteSpan>[
      SiteSpan(
        'Prepare by color, choose individual sources, or combine a player’s '
        'complete game history.',
      ),
    ]),
    SiteHeading('Analyze with the full context', level: 3),
    SiteParagraph(<SiteSpan>[
      SiteSpan(
        'Keep the board, notation, engine lines, opening statistics, and '
        'matching games in one workspace.',
      ),
    ]),
    SiteHeading('One player. Every useful source.'),
    SiteParagraph(<SiteSpan>[
      SiteSpan(
        'ChessEver, Chess.com, and Lichess can feed the same player '
        'preparation workflow. Choose the sources you trust, filter by color, '
        'and build the opening tree you need.',
      ),
    ]),
    SiteList(<List<SiteSpan>>[
      <SiteSpan>[SiteSpan('Source-specific or combined trees')],
      <SiteSpan>[SiteSpan('White and Black preparation')],
      <SiteSpan>[SiteSpan('Complete player game histories')],
      <SiteSpan>[SiteSpan('Matching games beside the board')],
    ]),
    SiteHeading('Preparation and live chess belong together.'),
    SiteParagraph(<SiteSpan>[
      SiteSpan(
        'Move from a player profile or live tournament into games, analysis, '
        'opening exploration, and saved study without rebuilding the context '
        'in another app.',
      ),
    ]),
    SiteFacts(<SiteFact>[
      SiteFact(
        'What ChessEver focuses on',
        'PGN databases, player preparation, opening trees, position '
            'exploration, game analysis, and a direct connection to live '
            'tournaments.',
      ),
      SiteFact(
        'What it does not claim',
        'ChessEver is not a ChessBase clone and does not open proprietary '
            'ChessBase database formats. Export those databases as PGN before '
            'importing them.',
      ),
    ]),
    SiteHeading('The short version.'),
    SiteFaqs(<SiteFaq>[
      SiteFaq('Is ChessEver Desktop a ChessBase alternative?', <SiteSpan>[
        SiteSpan(
          'Yes. ChessEver Desktop is an alternative for players who want '
          'essential database, PGN, opening exploration, analysis, and '
          'player-preparation workflows in a modern product connected to '
          'live chess.',
        ),
      ]),
      SiteFaq('Can ChessEver open ChessBase CBH files?', <SiteSpan>[
        SiteSpan(
          'No. ChessEver Desktop currently supports PGN rather than '
          'proprietary ChessBase database formats. Export a ChessBase '
          'database as PGN before importing it into ChessEver.',
        ),
      ]),
      SiteFaq('Can I use ChessEver Desktop as a chess database?', <SiteSpan>[
        SiteSpan(
          'Yes. ChessEver Desktop supports practical database workflows for '
          'organizing, searching, importing, and studying games alongside '
          'live chess and player preparation.',
        ),
      ]),
      SiteFaq('Can I import PGN files into ChessEver Desktop?', <SiteSpan>[
        SiteSpan(
          'Yes. You can import PGN files for browsing, search, and analysis. '
          'ChessBase databases should first be exported to PGN because '
          'ChessEver does not open proprietary CBH files.',
        ),
      ]),
      SiteFaq('How does ChessEver Desktop differ from ChessBase?', <SiteSpan>[
        SiteSpan(
          'ChessEver focuses on a modern connection between live tournaments, '
          'Game Report, PGN databases, player preparation, and opening trees '
          'rather than reproducing every legacy ChessBase workflow.',
        ),
      ]),
      SiteFaq('Is ChessEver Desktop available for macOS?', <SiteSpan>[
        SiteSpan('Yes. ChessEver Desktop is available for macOS.'),
      ]),
      SiteFaq('Is ChessEver Desktop available for Windows?', <SiteSpan>[
        SiteSpan(
          'Yes. ChessEver Desktop is available through the Windows installer.',
        ),
      ]),
      SiteFaq('Is ChessEver Desktop available for Linux?', <SiteSpan>[
        SiteSpan(
          'Yes. ChessEver Desktop is available as a .deb package for Debian or '
          'Ubuntu-based Linux distributions.',
        ),
      ]),
    ]),
    SiteHeading('See the complete Desktop experience.'),
    SiteParagraph(<SiteSpan>[
      SiteSpan(
        'Explore live-event workflows, PGN databases, player preparation, '
        'opening tools, platform downloads, and ChessEver Premium.',
      ),
    ]),
    SiteCallToAction(label: 'Explore ChessEver Desktop', href: '/desktop'),
  ],
);
