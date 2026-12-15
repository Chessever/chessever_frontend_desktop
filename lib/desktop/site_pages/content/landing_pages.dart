import 'package:chessever/desktop/services/mobile_store_links.dart';
import 'package:chessever/desktop/site_pages/site_page_model.dart';

const mobileAppStore = SiteLink(
  label: 'App Store',
  href: mobileAppStoreUrl,
  description: 'For iPhone and iPad',
);
const mobileGooglePlay = SiteLink(
  label: 'Google Play',
  href: mobileGooglePlayUrl,
  description: 'For Android phones and tablets',
);
const _desktopDownloads = SiteLinks([
  SiteLink(
    label: 'macOS · Apple Silicon',
    href: 'https://chessever.com/updates/desktop/downloads/Chessever.dmg',
  ),
  SiteLink(
    label: 'macOS · Intel',
    href: 'https://chessever.com/updates/desktop/downloads/Chessever-intel.dmg',
  ),
  SiteLink(
    label: 'Windows',
    href: 'https://chessever.com/updates/desktop/downloads/Chessever-Setup.exe',
  ),
  SiteLink(
    label: 'Linux',
    href: 'https://chessever.com/updates/desktop/downloads/Chessever.deb',
    description: 'Debian and Ubuntu',
  ),
], title: 'Desktop downloads');

const kDesktopPage = SitePageDocument(
  page: SitePage.desktop,
  title: 'Follow live chess. Prepare with confidence.',
  description:
      'Follow tournaments, understand games with Game Report, and build your '
      'preparation from ChessEver, Chess.com, and Lichess—all in one desktop workspace.',
  blocks: [
    SiteCallToAction(label: 'Download ChessEver Desktop', href: '#download'),
    SiteHeading('Follow the game. Understand what changed it.'),
    SiteParagraph([
      SiteSpan(
        'Watch live and recent tournament games. Use Game Report to review '
        'accuracy, evaluations, and the decisions that changed the game.',
      ),
    ]),
    SiteHeading('Prepare with the full position in view.'),
    SiteFacts([
      SiteFact(
        'Opening preparation',
        'Explore opening trees, move statistics, and matching games.',
      ),
      SiteFact(
        'Player preparation',
        'Study recent games and opening tendencies from ChessEver, Chess.com, and Lichess.',
      ),
      SiteFact(
        'PGN library',
        'Import, search, and analyze your own games and databases.',
      ),
    ]),
    SiteHeading('Install ChessEver Desktop.', anchor: 'download'),
    SiteParagraph([
      SiteSpan(
        'Free to download for macOS, Windows, and Linux. Some features require ChessEver Premium.',
      ),
    ]),
    _desktopDownloads,
    SiteLinks([
      SiteLink(
        label: 'Chess opening training',
        href: '/use-cases/chess-opening-training',
      ),
      SiteLink(label: 'Chess game analysis', href: '/use-cases/game-analysis'),
      SiteLink(label: 'See Premium plans', href: '/premium'),
    ]),
  ],
);

const kMobilePage = SitePageDocument(
  page: SitePage.mobile,
  title: 'Follow live chess with ChessEver',
  description:
      'Follow your favorite players, tournaments, and live chess games on iPhone, iPad, and Android.',
  blocks: [
    SiteLinks([mobileAppStore, mobileGooglePlay]),
    SiteHeading('Follow live games and tournaments'),
    SiteParagraph([
      SiteSpan(
        'See moves, clocks, and evaluations across multiple boards as tournament games unfold.',
      ),
    ]),
    SiteHeading('Keep up with your favorite players'),
    SiteParagraph([
      SiteSpan(
        'Favorite players and events and get notifications when the games you follow begin.',
      ),
    ]),
    SiteHeading('Review games on the go'),
    SiteParagraph([
      SiteSpan(
        'Open a game to explore the position, play through its moves, and see available analysis.',
      ),
    ]),
    SiteLinks([
      SiteLink(label: 'Browse live tournaments', href: '/?tab=current'),
      SiteLink(label: 'Explore ChessEver Desktop', href: '/desktop'),
      SiteLink(label: 'Download ChessEver', href: '/download'),
    ]),
  ],
);

const kDownloadPage = SitePageDocument(
  page: SitePage.download,
  title: 'Download ChessEver',
  description:
      'Download ChessEver for macOS, Windows, Linux, iPhone, iPad, or Android and follow live chess your way.',
  blocks: [
    _desktopDownloads,
    SiteLinks([mobileAppStore, mobileGooglePlay], title: 'Mobile downloads'),
    SiteLinks([
      SiteLink(label: 'Open ChessEver in your browser', href: '/'),
      SiteLink(label: 'About ChessEver Desktop', href: '/desktop'),
      SiteLink(label: 'About ChessEver Mobile', href: '/mobile'),
    ]),
  ],
);

const kFidePlayerProfilesPage = SitePageDocument(
  page: SitePage.fidePlayerProfiles,
  title: 'FIDE Player Search',
  description:
      'Search by name or exact FIDE ID. Explore player profiles with classical, rapid and blitz ratings, federation, recent games and tournament activity where available.',
  blocks: [
    SiteCallToAction(
      label: 'View a player profile',
      href: '/player/magnus-carlsen/1503014',
    ),
    SiteFacts([
      SiteFact(
        'Official rating context',
        'Player pages surface classical, rapid, and blitz rating details when available from the player database.',
      ),
      SiteFact(
        'Recent games',
        'Jump from a profile to recent games, round information, and the broadcast where the game appeared.',
      ),
      SiteFact(
        'Search-friendly profiles',
        'Readable profile URLs help fans find and share FIDE player pages from search results and social posts.',
      ),
    ]),
    SiteFaqs([
      SiteFaq('What is on a ChessEver player profile?', [
        SiteSpan(
          'A player profile can include title, federation, FIDE ID, ratings, recent games, and links back to tournament broadcasts.',
        ),
      ]),
    ]),
    SiteLinks([
      SiteLink(
        label: 'FIDE rating lists',
        href: '/chess-players',
        description: 'Browse top players by classical, rapid, and blitz lists.',
      ),
      SiteLink(
        label: 'Tournament broadcasts',
        href: '/?tab=current',
        description: 'Connect player activity back to current chess events.',
      ),
    ]),
  ],
);

const kMcpSetupPage = SitePageDocument(
  page: SitePage.mcpSetup,
  title: 'ChessEver public MCP setup',
  description:
      'Connect your MCP client to public chess broadcasts, game snapshots and recorded score leaders. '
      'The service is read-only and requires no ChessEver account.',
  blocks: [
    SiteHeading('Connect your client', anchor: 'connection'),
    SiteFacts([
      SiteFact(
        'Server URL',
        'https://chessever-public-mcp.young-sun-69a8.workers.dev/mcp',
      ),
      SiteFact('Transport', 'Streamable HTTP over HTTPS'),
      SiteFact('Authentication', 'None'),
    ]),
    SiteParagraph([
      SiteSpan(
        'Add the URL as a remote MCP server in a client that supports Streamable HTTP. Refresh tool discovery after server updates.',
      ),
    ]),
    SiteHeading('Available tools', anchor: 'tools'),
    SiteFacts([
      SiteFact(
        'search_tournaments',
        'Find public broadcasts by name and obtain tournament or section IDs.',
      ),
      SiteFact(
        'list_live_tournaments',
        'Browse the upstream in-progress event directory, with pagination.',
      ),
      SiteFact(
        'get_tournament',
        'Inspect a returned tournament ID and its rounds.',
      ),
      SiteFact(
        'get_round_games',
        'Retrieve a bounded board window using returned tournament and round IDs.',
      ),
      SiteFact(
        'get_game',
        'Retrieve one returned game ID, its position and available PGN.',
      ),
      SiteFact(
        'get_latest_tournament_result',
        'Inspect completed broadcasts and recorded score leaders.',
      ),
    ]),
    SiteHeading('Select an event or section', anchor: 'selection'),
    SiteParagraph([
      SiteSpan(
        'If an exact section name returns no matches, search for a broader event and pass a returned ID as tournamentId to get_latest_tournament_result. Keep query as the request label. Optional since and until values use ISO timestamps with a time zone and filter the event end date.',
      ),
    ]),
    SiteFacts([
      SiteFact('query', 'Intercontinental Prisoners 2026 Playoff A'),
      SiteFact('tournamentId', '1Q5zyTsN'),
      SiteFact('since', '2026-08-01T00:00:00Z'),
    ], title: 'Example parameters'),
    SiteHeading('Understand the results', anchor: 'results'),
    SiteParagraph([
      SiteSpan(
        'The server computes scores from broadcast games. Equal top scores remain co-leaders and officialWinner is always null. Incomplete board or round evidence can cause results to be withheld. Responses include source links and retrieval timestamps.',
      ),
    ]),
    SiteHeading('Operational data handling', anchor: 'data-handling'),
    SiteParagraph([
      SiteSpan(
        'The public MCP endpoint forwards relevant queries and IDs to the public broadcast API over HTTPS. Client account credentials and cookies stay with your client. See the ',
      ),
      SiteSpan('ChessEver privacy policy', href: '/privacy-policy'),
      SiteSpan(' for company privacy information.'),
    ]),
    SiteHeading('Troubleshooting and support', anchor: 'support'),
    SiteList([
      [
        SiteSpan(
          'Refresh tool discovery if a newly added parameter is missing.',
        ),
      ],
      [
        SiteSpan(
          'Use a returned section ID when exact-name discovery returns no matches.',
        ),
      ],
      [
        SiteSpan(
          'Review candidate reasons when date-window or completion checks withhold a result.',
        ),
      ],
      [
        SiteSpan(
          'Retry later if the service reports a rate limit or temporary upstream error.',
        ),
      ],
    ]),
    SiteParagraph([
      SiteSpan('Contact '),
      SiteSpan('info@chessever.com', href: 'mailto:info@chessever.com'),
      SiteSpan(' for help.'),
    ]),
  ],
);

const kTuiPage = SitePageDocument(
  page: SitePage.tui,
  title: 'Play chess in your terminal',
  description:
      'Play against Maia in a keyboard-first terminal chess client on macOS, Linux, or Windows.',
  blocks: [
    SiteHeading('Install ChessEver Terminal'),
    SiteFacts([
      SiteFact(
        'macOS and Linux',
        'curl -fsSL https://tui.chessever.com/install.sh | sh',
      ),
      SiteFact(
        'Windows PowerShell',
        'iwr https://tui.chessever.com/install.ps1 -useb | iex',
      ),
    ]),
    SiteLinks([
      SiteLink(
        label: 'macOS · Apple Silicon',
        href:
            'https://tui.chessever.com/releases/chessever-tui-macos-arm64.tar.gz',
      ),
      SiteLink(
        label: 'Linux · x64',
        href:
            'https://tui.chessever.com/releases/chessever-tui-linux-x64.tar.gz',
      ),
      SiteLink(
        label: 'Windows · x64',
        href:
            'https://tui.chessever.com/releases/chessever-tui-windows-x64.zip',
      ),
    ], title: 'Manual downloads'),
    SiteHeading('Start a game'),
    SiteFacts([
      SiteFact('Open the terminal app', 'chessever'),
      SiteFact(
        'Start a 1500-rated Maia blitz game',
        'chessever start Maia 1500 blitz',
      ),
      SiteFact('Start a 1900-rated blitz game', 'chessever 1900 blitz'),
      SiteFact('Play Black in a 5+3 game', 'chessever 2200 5+3 black'),
      SiteFact('List shortcuts', 'chessever shortcuts'),
      SiteFact('Update ChessEver Terminal', 'chessever update'),
    ]),
    SiteLinks([
      SiteLink(
        label: 'Source code and documentation',
        href: 'https://github.com/Chessever/chessever-tui',
      ),
      SiteLink(label: 'ChessEver Desktop', href: '/desktop'),
      SiteLink(label: 'ChessEver Mobile', href: '/mobile'),
    ]),
  ],
);
