import 'package:chessever/desktop/site_pages/site_page_model.dart';

/// The public About page from chessever.com.
const kAboutPage = SitePageDocument(
  page: SitePage.about,
  title: 'About ChessEver',
  description:
      'ChessEver lets you watch live chess tournaments, follow your favorite players, and analyze games. Keep the board and commentary together when a stream is available, then come back to study the position that changed the game.',
  blocks: [
    SiteCallToAction(label: 'Watch live chess', href: '/broadcast'),
    SiteCallToAction(label: 'Get the apps', href: '#download'),
    SiteParagraph([
      SiteSpan('Watching is free · Available on web, mobile, and desktop'),
    ]),
    SiteHeading('Get ChessEver on your device', anchor: 'download'),
    SiteParagraph([
      SiteSpan(
        'Start in your browser, install the mobile app, or download the computer workspace.',
      ),
    ]),
    SiteHeading('Web', level: 3),
    SiteParagraph([
      SiteSpan(
        'No download needed. Watch live chess on the website or open the full workspace on a computer.',
      ),
    ]),
    SiteLinks([
      SiteLink(label: 'Live broadcasts', href: '/broadcast'),
      SiteLink(label: 'Explore the workspace', href: '/apps'),
    ]),
    SiteHeading('iPhone & Android', level: 3),
    SiteParagraph([
      SiteSpan(
        'Follow rounds on the go, pin your boards, and get updates for the players you follow.',
      ),
    ]),
    SiteLinks([
      SiteLink(
        label: 'Download on the App Store',
        href: 'https://apps.apple.com/us/app/chessever/id6752567269',
      ),
      SiteLink(
        label: 'Get it on Google Play',
        href: 'https://play.google.com/store/apps/details?id=com.chessEver.app',
      ),
    ]),
    SiteHeading('Desktop', level: 3),
    SiteParagraph([
      SiteSpan(
        'Install the workspace for game analysis, opponent preparation, and your PGN library.',
      ),
    ]),
    SiteLinks([
      SiteLink(
        label: 'macOS · Apple silicon',
        href: 'https://chessever.com/updates/desktop/downloads/Chessever.dmg',
      ),
      SiteLink(
        label: 'macOS · Intel',
        href:
            'https://chessever.com/updates/desktop/downloads/Chessever-intel.dmg',
      ),
      SiteLink(
        label: 'Windows',
        href:
            'https://chessever.com/updates/desktop/downloads/Chessever-Setup.exe',
      ),
      SiteLink(
        label: 'Linux · .deb',
        href: 'https://chessever.com/updates/desktop/downloads/Chessever.deb',
      ),
    ]),
    SiteHeading('From the first move to your next game', anchor: 'features'),
    SiteHeading('Follow a whole tournament, not just one board.', level: 3),
    SiteParagraph([
      SiteSpan(
        'Open a live event, switch between boards, and check the clocks, pairings, and standings without losing track of the round. When you join a round late, replay the moves you missed.',
      ),
    ]),
    SiteParagraph([
      SiteSpan(
        'For supported rounds, choose a commentary stream and watch it alongside the game. Available languages and video depend on the event.',
      ),
    ]),
    SiteLinks([SiteLink(label: 'Explore live broadcasts', href: '/broadcast')]),
    SiteHeading('Find the players and events you care about.', level: 3),
    SiteParagraph([
      SiteSpan(
        'Browse FIDE rankings by category or country, open a player profile, and find the games and events connected to that player. Use the calendar to see what’s coming up.',
      ),
    ]),
    SiteParagraph([
      SiteSpan(
        'On mobile, favorite a player or tournament to keep it close and get notifications instead of checking every draw by hand.',
      ),
    ]),
    SiteLinks([SiteLink(label: 'Browse player rankings', href: '/rankings')]),
    SiteHeading('Find the turning point. Prepare for the next game.', level: 3),
    SiteParagraph([
      SiteSpan(
        'Use Game Report to revisit critical moves and review evaluations and accuracy. Open the position on the board and compare engine lines with what happened in the game.',
      ),
    ]),
    SiteParagraph([
      SiteSpan(
        'On your computer, bring together an opponent’s ChessEver, Chess.com, and Lichess games to build an opening tree. Or import, search, and analyze your own PGN files.',
      ),
    ]),
    SiteLinks([
      SiteLink(label: 'Explore the analysis workspace', href: '/desktop'),
    ]),
    SiteHeading('Rated by ChessEver users', anchor: 'community'),
    SiteHeading('App Store', level: 3),
    SiteParagraph([SiteSpan('4.9 out of 5')]),
    SiteParagraph([SiteSpan('170 ratings')]),
    SiteLinks([
      SiteLink(
        label: 'Read App Store reviews',
        href:
            'https://apps.apple.com/us/app/chessever-follow-live-chess/id6752567269?see-all=reviews',
      ),
    ]),
    SiteHeading('Google Play', level: 3),
    SiteParagraph([SiteSpan('4.8 out of 5')]),
    SiteParagraph([SiteSpan('245 reviews')]),
    SiteLinks([
      SiteLink(
        label: 'Read Google Play reviews',
        href: 'https://play.google.com/store/apps/details?id=com.chessEver.app',
      ),
    ]),
    SiteHeading('Who builds ChessEver', anchor: 'team'),
    SiteHeading('GM Vasif Durarbayli', level: 3),
    SiteParagraph([SiteSpan('Product Lead')]),
    SiteParagraph([
      SiteSpan(
        'Vasif is a two-time Azerbaijani Chess Champion and reached the last 16 of the 2021 FIDE World Cup. He leads product direction, drawing on his experience as both a tournament player and a spectator.',
      ),
    ]),
    SiteLinks([
      SiteLink(
        label: 'FIDE profile',
        href: 'https://ratings.fide.com/profile/13402935',
      ),
      SiteLink(
        label: 'LinkedIn',
        href: 'https://www.linkedin.com/in/durarbayli/',
      ),
      SiteLink(label: 'Website', href: 'https://durarbayli.com'),
    ]),
    SiteHeading('Berkay Can', level: 3),
    SiteParagraph([SiteSpan('Lead Engineer')]),
    SiteParagraph([
      SiteSpan(
        'Berkay builds the apps people use to switch between live boards, browse games, and analyze positions. He also works on testing and releases across platforms.',
      ),
    ]),
    SiteLinks([
      SiteLink(
        label: 'LinkedIn',
        href: 'https://www.linkedin.com/in/berkay-can-a1b762127/',
      ),
      SiteLink(label: 'GitHub', href: 'https://github.com/devberkay'),
    ]),
    SiteHeading('Kedar Naik', level: 3),
    SiteParagraph([SiteSpan('Senior Applied AI Solutions Engineer')]),
    SiteParagraph([
      SiteSpan(
        'Kedar builds the systems behind ChessEver’s tournament and game data. When a schedule and a live broadcast use different names for the same event, his work helps connect them so fans can find the right boards and results together.',
      ),
    ]),
    SiteLinks([
      SiteLink(
        label: 'LinkedIn',
        href: 'https://www.linkedin.com/in/kedarnath-naik/',
      ),
    ]),
    SiteHeading('How ChessEver has changed', level: 3),
    SiteParagraph([
      SiteSpan('2025 · '),
      SiteSpan(
        'Live chess on mobile',
        href: 'https://www.chess.com/blog/gameofweek/chessever',
      ),
      SiteSpan(
        ' — The original app let readers swipe between games, pin the boards that mattered, and find players and events in one place.',
      ),
    ]),
    SiteParagraph([
      SiteSpan('2026 · '),
      SiteSpan(
        'ChessEver 2.0',
        href:
            '/news/403/chessever-2-0-live-video-desktop-new-website-just-in-time-for-the-olympiad',
      ),
      SiteSpan(
        ' — Ahead of the Samarkand Olympiad, we put commentary beside live boards, rebuilt the public website, and opened Desktop access.',
      ),
    ]),
    SiteParagraph([
      SiteSpan('Late 2026 · '),
      SiteSpan('Study and prepare in your browser', href: '/apps'),
      SiteSpan(
        ' — The full ChessEver workspace came to the web: analyze games, prepare for opponents, and work with your PGN library without installing the desktop app.',
      ),
    ]),
    SiteHeading('Where the chess data comes from', anchor: 'chess-data'),
    SiteParagraph([
      SiteSpan(
        'ChessEver uses FIDE ratings for profiles and rankings, and Lichess broadcasts as one source of live games. Coverage can differ by event, round, or board. An official result can be available even when there are no moves to replay.',
      ),
    ]),
    SiteParagraph([
      SiteSpan('Spot a wrong result or player match? '),
      SiteSpan('Send us the event link', href: 'mailto:info@chessever.com'),
      SiteSpan(' and the official record if you have it.'),
    ]),
    SiteHeading('Is ChessEver free?'),
    SiteParagraph([
      SiteSpan(
        'Yes. Watching live games is free. ChessEver Premium adds opponent preparation, unlimited favorites, and expanded storage and sync for saved games.',
      ),
    ]),
    SiteLinks([
      SiteLink(
        label: 'See current ChessEver Premium pricing',
        href: '/premium',
      ),
    ]),
    SiteHeading('Get in touch'),
    SiteParagraph([
      SiteSpan('For support, tournament coverage, or partnerships.'),
    ]),
    SiteLinks([
      SiteLink(label: 'info@chessever.com', href: 'mailto:info@chessever.com'),
    ]),
  ],
);
