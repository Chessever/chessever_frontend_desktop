import 'package:chessever/desktop/site_pages/site_page_model.dart';

// Website guides from src/app/canonical-page-content.ts.
const kOpeningTrainingPage = SitePageDocument(
  page: SitePage.openingTraining,
  title: "Chess Opening Training with ChessEver",
  description:
      "Use ChessEver to study openings from recent games, import PGNs, explore positions, and prepare against players with a desktop workflow built around live chess context.",
  blocks: [
    SiteCallToAction(label: "Explore Desktop", href: "/desktop"),
    SiteFacts([
      SiteFact(
        "Use case",
        "Chess opening training: study recurring positions, review recent games, import PGNs, and prepare lines for upcoming opponents.",
      ),
      SiteFact(
        "Who it helps",
        "Club players, titled players, coaches, juniors, and creators who need practical opening preparation linked to real games and players.",
      ),
      SiteFact(
        "Main features",
        "PGN import, database search, opening exploration, player preparation, game analysis, and favorite-player tracking.",
      ),
      SiteFact(
        "Premium",
        "ChessEver is free on iOS, Android, the web, and desktop. ChessEver Premium is an optional subscription that unlocks advanced search, unlimited favorites, opponent preparation, expanded library storage, and an ad-free experience.",
      ),
      SiteFact(
        "Supported platforms",
        "ChessEver is available on iOS and Android as a free mobile app and on the web at chessever.com. ChessEver Desktop is free to download for macOS, Windows, and Debian/Ubuntu Linux; some features require ChessEver Premium.",
      ),
      SiteFact(
        "Company and contact",
        "Support and company contact: info@chessever.com.",
      ),
    ]),
    SiteHeading("Train openings from real games"),
    SiteParagraph([
      SiteSpan(
        "ChessEver connects opening study to games that players are actually playing. Users can move from broadcasts and player profiles into analysis and preparation workflows.",
      ),
    ]),
    SiteHeading("Prepare against specific players"),
    SiteParagraph([
      SiteSpan(
        "ChessEver Desktop is designed for opponent preparation, so a player or coach can study recent games, recurring openings, and practical tendencies before a tournament game.",
      ),
    ]),
    SiteHeading("Bring your own PGNs"),
    SiteParagraph([
      SiteSpan(
        "PGN import lets users add their own games, training files, and saved lines to the same workspace they use for analysis and database search.",
      ),
    ]),
    SiteHeading("Use mobile for following, desktop for study"),
    SiteParagraph([
      SiteSpan(
        "The mobile app is useful for discovering players and live games. Desktop gives more room for board, notation, engine context, search, and opening work.",
      ),
    ]),
    SiteFaqs([
      SiteFaq("Can I train chess openings with ChessEver?", [
        SiteSpan(
          "Yes. ChessEver Desktop is designed for opening exploration, PGN import, game analysis, database search, and player preparation.",
        ),
      ]),
      SiteFaq("Can I prepare against an opponent with ChessEver?", [
        SiteSpan(
          "Yes. ChessEver helps users follow player profiles and recent games, then study those games in a desktop workflow for practical preparation.",
        ),
      ]),
      SiteFaq("Can I import PGN files for opening study?", [
        SiteSpan(
          "Yes. ChessEver Desktop supports PGN import for users who want to study their own games, training material, and opening files.",
        ),
      ]),
      SiteFaq("Is opening training free?", [
        SiteSpan(
          "Yes, you can start for free on mobile, the web, and desktop. Some deeper tools for PGN libraries, database search, and player preparation require ChessEver Premium.",
        ),
      ]),
    ]),
    SiteLinks([
      SiteLink(
        label: "ChessEver Desktop",
        href: "/desktop",
        description: "The main ChessEver workspace for opening and PGN work.",
      ),
      SiteLink(
        label: "Game Analysis",
        href: "/use-cases/game-analysis",
        description: "Study complete games with board, notation, and context.",
      ),
      SiteLink(
        label: "Premium",
        href: "/premium",
        description: "See what is included in ChessEver Premium.",
      ),
    ], title: "Related pages"),
  ],
);

const kGameAnalysisPage = SitePageDocument(
  page: SitePage.gameAnalysis,
  title: "Chess Game Analysis with ChessEver",
  description:
      "Analyze chess games from live broadcasts, player profiles, imported PGNs, and desktop study sessions with ChessEver.",
  blocks: [
    SiteCallToAction(label: "Browse Broadcasts", href: "/?tab=current"),
    SiteFacts([
      SiteFact(
        "Use case",
        "Chess game analysis: review moves, notation, player context, tournament context, PGNs, and engine information.",
      ),
      SiteFact(
        "Who it helps",
        "Fans, ambitious players, coaches, commentators, and tournament followers who want to understand games after or during broadcasts.",
      ),
      SiteFact(
        "Main features",
        "Live game pages, notation, board navigation, engine context, FIDE player profiles, PGN import, database search, and desktop analysis.",
      ),
      SiteFact(
        "Premium",
        "ChessEver is free on iOS, Android, the web, and desktop. ChessEver Premium is an optional subscription that unlocks advanced search, unlimited favorites, opponent preparation, expanded library storage, and an ad-free experience.",
      ),
      SiteFact(
        "Supported platforms",
        "ChessEver is available on iOS and Android as a free mobile app and on the web at chessever.com. ChessEver Desktop is free to download for macOS, Windows, and Debian/Ubuntu Linux; some features require ChessEver Premium.",
      ),
      SiteFact(
        "Company and contact",
        "Support and company contact: info@chessever.com.",
      ),
    ]),
    SiteHeading("Analyze live and recent games"),
    SiteParagraph([
      SiteSpan(
        "ChessEver makes it easy to move from a live broadcast to a game page and then into review mode with player, event, and round context close at hand.",
      ),
    ]),
    SiteHeading("Use player context while reviewing"),
    SiteParagraph([
      SiteSpan(
        "FIDE player profiles and recent-game links help users understand who is playing, what ratings are involved, and where the game fits in the tournament.",
      ),
    ]),
    SiteHeading("Import games for deeper work"),
    SiteParagraph([
      SiteSpan(
        "ChessEver Desktop supports PGN import for users who want to analyze personal games, student games, or saved tournament files.",
      ),
    ]),
    SiteHeading("Designed for study after spectating"),
    SiteParagraph([
      SiteSpan(
        "ChessEver is not only for watching. It is also built to turn watched games into study material for preparation, review, and learning.",
      ),
    ]),
    SiteFaqs([
      SiteFaq("Can I analyze games on ChessEver?", [
        SiteSpan(
          "Yes. ChessEver supports game analysis from broadcast games and desktop workflows, including board navigation, notation, and engine context where available.",
        ),
      ]),
      SiteFaq("Can I import PGNs for analysis?", [
        SiteSpan(
          "Yes. ChessEver Desktop supports PGN import for personal games, training files, and tournament games.",
        ),
      ]),
      SiteFaq("Can I analyze games from live tournaments?", [
        SiteSpan(
          "Yes. ChessEver is built around live chess broadcasts and game pages, so users can follow games live and review them afterwards.",
        ),
      ]),
      SiteFaq("Who should use ChessEver for game analysis?", [
        SiteSpan(
          "ChessEver is useful for fans, club players, coaches, titled players, commentators, and creators who want analysis connected to live chess context.",
        ),
      ]),
    ]),
    SiteLinks([
      SiteLink(
        label: "Live Broadcasts",
        href: "/?tab=current",
        description: "Open live and recent tournament pages.",
      ),
      SiteLink(
        label: "ChessEver Desktop",
        href: "/desktop",
        description: "Analyze games and imported PGNs on a bigger screen.",
      ),
      SiteLink(
        label: "Opening Training",
        href: "/use-cases/chess-opening-training",
        description: "Use analysis and PGNs for opening preparation.",
      ),
    ], title: "Related pages"),
  ],
);
