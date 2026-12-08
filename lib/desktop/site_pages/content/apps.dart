import 'package:chessever/desktop/site_pages/site_page_model.dart';

/// chessever.com/apps, ported from
/// `chessever_web_frontend/src/app/apps/AppsMarketing.tsx` (the page that
/// `page.tsx` renders). The website shows one copy at desktop width and a
/// shorter one at phone width in the hero and the workspace section; this is
/// the desktop-width copy, because the app is the full workspace. Section
/// kickers and screenshots are left out; screenshot captions are kept.
const SitePageDocument kAppsPage = SitePageDocument(
  page: SitePage.apps,
  title: 'Your chess workspace. Right in your browser.',
  description:
      'Follow live games. Find the turning points. Explore openings and '
      'prepare for your next opponent—all in ChessEver.',
  blocks: <SitePageBlock>[
    SiteCallToAction(
      label: 'Open ChessEver',
      href: 'https://app.chessever.com/',
    ),
    SiteParagraph(<SiteSpan>[
      SiteSpan('01 / ', bold: true),
      SiteSpan('Live games. Analysis. The whole position.'),
    ]),
    SiteHeading('From the live game to your next idea.'),
    SiteParagraph(<SiteSpan>[
      SiteSpan(
        'Follow an opening through the statistics. Explore a player\'s games. '
        'Keep your analysis and preparation together.',
      ),
    ]),
    SiteHeading('Understand the decisions.', level: 3),
    SiteParagraph(<SiteSpan>[
      SiteSpan(
        'Use Game Report to explore accuracy, evaluations and the moments '
        'that changed a game.',
      ),
    ]),
    SiteHeading('Prepare with context.', level: 3),
    SiteParagraph(<SiteSpan>[
      SiteSpan(
        'Explore a player\'s games from ChessEver, Chess.com and Lichess, and '
        'build a practical opening tree.',
      ),
    ]),
    SiteHeading('Your PGN library.', level: 3),
    SiteParagraph(<SiteSpan>[
      SiteSpan(
        'Import, browse, search and analyze your own games and databases.',
      ),
    ]),
    SiteFacts(<SiteFact>[
      SiteFact('Opening exploration', 'Statistics, trees & matching games'),
      SiteFact('Player preparation', 'The games behind the player'),
    ]),
    SiteHeading('Take the game with you.', anchor: 'mobile'),
    SiteParagraph(<SiteSpan>[
      SiteSpan(
        'Prefer the mobile app? Keep the players and tournaments you follow '
        'close, wherever the day takes you.',
      ),
    ]),
    SiteList(<List<SiteSpan>>[
      <SiteSpan>[
        SiteSpan('Every board, in view.', bold: true),
        SiteSpan(' Follow multiple games with clocks and evaluations.'),
      ],
      <SiteSpan>[
        SiteSpan('Your players. Your events.', bold: true),
        SiteSpan(' Favorite the chess you care about and get notifications.'),
      ],
      <SiteSpan>[
        SiteSpan('Stay with the position.', bold: true),
        SiteSpan(' Open a game and explore the moves and analysis.'),
      ],
    ]),
    SiteLinks(<SiteLink>[
      SiteLink(
        label: 'App Store',
        href: 'https://apps.apple.com/us/app/chessever/id6752567269',
        description: 'Download for iPhone',
      ),
      SiteLink(
        label: 'Google Play',
        href: 'https://play.google.com/store/apps/details?id=com.chessEver.app',
        description: 'Download for Android',
      ),
    ]),
    SiteLinks(<SiteLink>[
      SiteLink(label: 'Game Report', href: '/app/reports'),
      SiteLink(label: 'Miniatures', href: '/app/miniatures'),
      SiteLink(label: 'My Likes', href: '/app/likes'),
    ]),
    SiteFacts(<SiteFact>[
      SiteFact('01', 'Follow the field'),
      SiteFact('02', 'Look a move deeper'),
    ]),
    SiteParagraph(<SiteSpan>[
      SiteSpan(
        'It has now become my favorite chess app for following live games. '
        'It’s easy to use, very intuitive, and has a clean, user-friendly '
        'interface.',
      ),
    ]),
    SiteParagraph(<SiteSpan>[
      SiteSpan('GM '),
      SiteSpan('Susan Polgar', bold: true),
      SiteSpan(' Former Women’s World Champion '),
      SiteSpan(
        'View original',
        href: 'https://x.com/SusanPolgar/status/2102004863257219485',
      ),
    ]),
    SiteHeading('Prefer an installed app?', anchor: 'desktop'),
    SiteParagraph(<SiteSpan>[
      SiteSpan('The same ChessEver workspace, as an app on your computer.'),
    ]),
    // The website's one macOS button opens a chooser (MacOsChipDialog.tsx)
    // with these two choices; Apple Silicon is always Chessever.dmg.
    SiteLinks(<SiteLink>[
      SiteLink(
        label: 'Apple Silicon',
        href: 'https://chessever.com/updates/desktop/downloads/Chessever.dmg',
        description: 'M1, M2, M3, M4 and later',
      ),
      SiteLink(
        label: 'Intel',
        href:
            'https://chessever.com/updates/desktop/downloads/Chessever-intel.dmg',
        description: 'Intel Macs (2010s–2020)',
      ),
    ], title: 'macOS'),
    SiteLinks(<SiteLink>[
      SiteLink(
        label: 'Windows',
        href:
            'https://chessever.com/updates/desktop/downloads/Chessever-Setup.exe',
      ),
      SiteLink(
        label: 'Linux',
        href: 'https://chessever.com/updates/desktop/downloads/Chessever.deb',
      ),
    ]),
    SiteParagraph(<SiteSpan>[
      SiteSpan('macOS Apple Silicon & Intel · Windows · Debian / Ubuntu Linux'),
    ]),
    SiteParagraph(<SiteSpan>[
      SiteSpan(
        'Not sure? Apple menu → About This Mac. If the chip says Apple '
        'M1/M2/M3/M4, pick Apple Silicon. If it says Intel, pick Intel.',
      ),
    ]),
    SiteHeading('One ChessEver. Your way in.'),
    SiteParagraph(<SiteSpan>[
      SiteSpan(
        'Follow on the website. Take the mobile app. Or open the workspace on '
        'your computer.',
      ),
    ]),
    SiteParagraph(<SiteSpan>[SiteSpan('Explore Premium', href: '/premium')]),
    SiteFaqs(<SiteFaq>[
      SiteFaq('Can I follow games without downloading an app?', <SiteSpan>[
        SiteSpan(
          'Yes. You can follow live tournaments and games on the ChessEver '
          'website, including on your phone. Installing the mobile app is '
          'optional.',
        ),
      ]),
      SiteFaq('How should I use the full workspace?', <SiteSpan>[
        SiteSpan(
          'Open the web app on your computer for the full workspace. It has '
          'the same features as the installed Desktop app. For following on '
          'your phone, use this website or the mobile app.',
        ),
      ]),
      SiteFaq('What is included with Premium?', <SiteSpan>[
        SiteSpan(
          'Live game viewing is free. Additional features and options are '
          'available with Premium. Explore the Premium plans for the current '
          'details.',
        ),
      ]),
      SiteFaq('Which devices are supported?', <SiteSpan>[
        SiteSpan(
          'The mobile app is available for iOS and Android. The installed app '
          'supports macOS on Apple Silicon and Intel, Windows, and '
          'Debian/Ubuntu-based Linux distributions.',
        ),
      ]),
    ]),
    SiteHeading('Follow chess better.', anchor: 'download'),
    SiteCallToAction(
      label: 'Open ChessEver',
      href: 'https://app.chessever.com/',
    ),
  ],
);
