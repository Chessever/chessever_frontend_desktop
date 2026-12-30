# ChessEver Openings

The public opening library lives alongside the desktop web app. The apex Worker serves pre-rendered articles and a board that works with the existing guest Gamebase API. The Flutter workspace owns its existing deep links. Publication is disabled by default.

## Run it

Use Node 22.14 or newer. With a packaged build, run `node serve.mjs` here. From a fresh source checkout, run the following commands in `openings/`.

```sh
npm ci --include=dev --ignore-scripts
npm test
npm start
```

Open [the library](http://localhost:3000/openings), [the Najdorf](http://localhost:3000/openings/B90), or [a trap](http://localhost:3000/openings/queens-gambit-declined#traps=elephant-trap).

`HOST` and `PORT` configure the local server. Set `HOST=127.0.0.1` for loopback-only access. The preview server disallows indexing. It reads the public pair `SUPABASE_URL` and `SUPABASE_ANON_KEY` from the environment, falling back to the desktop repository's public example file. A standalone copy without those settings uses saved counts and the opening book when the database cannot be reached. No user session, privileged database key or direct Gamebase credential is required.

### Outputs

| Command | Result |
| --- | --- |
| `npm run build` | HTML, directory redirects and sitemap in `dist/_book/`. Browser assets in `dist/opening-assets/`. Rebuilds the small chess.js module at `server/rules.mjs`. |
| `npm test` | Fresh build followed by every check in `tools/audit.mjs`. Requires no external service. |
| `python3 tools/break_test.py` | Uses the built pages in a browser like somebody who wants to break them: double clicks, no connection halfway, two tabs, damaged storage, a novel in the search field. Needs Playwright for Python. Every check in it broke once. |
| `npm run audit:pages` | Validates an existing build, including legal moves, metadata, links, public routes and the guest API contract. |
| `npm run portable` | Web build plus `dist/ChessEver-Openings.html`. Open the downloaded file in a modern browser with JavaScript enabled. |
| `npm run study` | Writes three PGN collections in `dist/study/` (opening ideas, main lines and traps) and replays each exported record with chess.js. |

The single HTML file embeds the guides, search index, complete games, 311 traps, fonts, artwork and Stockfish. The reader uses browser decompression and a local Web Worker. Some file previewers restrict JavaScript. The website has live results and date, speed and rating filters. The file edition shows saved results for 31 positions dated 26 December 2026, with book continuations for other positions. External videos, player profiles, source links and ChessEver app links require a connection.

## What readers can do

- Search openings, games or attached videos. Opening search accepts aliases, ECO, SAN, coordinate moves, four-field EPD or a full FEN, and trap names. A whole game can be pasted as it stands in a PGN file. Whole questions work too, such as `how to beat the london` or `best opening for black` (`src/questions.mjs`). That file also holds the "Good first openings" of the main page: each one is a guide whose own level starts at beginner or all levels, and `tools/audit.mjs` checks it. Game search accepts a pairing such as `So vs Carlsen` in either color order.
- Click or drag pieces, promote, castle, flip the board, change colors, copy a FEN, download a PGN or save an opening in this browser. A flipped board stays flipped on the next guide in the same browser tab. Press `?` for shortcuts. Hold the right mouse button and drag for an arrow, or right-click a square for a circle. Share a marked position or export its PGN.
- Keep the moves they play. Going back and trying something else adds a row under the first line, and a click on a move in the guide leaves these rows alone (`src/own-lines.mjs`). They are kept per opening in this browser and go into the PGN. "Delete this move" and "Clear my moves" are in the menu under the board.
- Choose a move row to explore. Its result bar shows wins for White, draws and wins for Black. Select the total for absolute counts, draw-adjusted scores and the source date. The engine receives the played moves and shows scores from White’s perspective. The board distinguishes claimable draws by repetition or the 50-move rule from automatic draws by fivefold repetition or the 75-move rule.
- The **Guide** opens first, with the article, section menu and citations. Every guide has a short diagram explaining its starting position. The board checks the actual position before drawing, including castling rights. Inline moves play a checked line. Square links highlight a square where a move would be ambiguous.
- **Lines** shows the main lines with a board for each. **Games** under a line opens the list at that exact position, including transpositions.
- **Games** contains complete model games, opening excerpts and a separate live database. Search a tournament, player or idea. Filter by result or main line. Sort by rating, date or length. Play a variation and return to the score. Try [So vs Carlsen](http://localhost:3000/openings/B90#game=3998b3c1e054/23) and follow the reply to the fork. Live database replays preserve the original query and page. The full database record opens in the normal ChessEver viewer under its usual access rules.
- **Traps** has 311 opening traps to watch: what tempts, the slip, how it ends and what to play instead. Most show the real game it happened in. An opening shows the traps that pass through it first. The [Traps](http://localhost:3000/openings?show=traps) view on the main page has all of them.
- **Play from here**, under the board, opens ChessEver's own Play from here on the position on the board. See [Play from here](#play-from-here).
- [**Videos**](http://localhost:3000/openings?videos=1) starts empty. Choose **Add video**, find an opening, then paste a link. A guide’s Videos tab also offers its main lines and the current move order. Attach directly from a line or a game to keep a link with that item. Manage private links under **Saved → My videos**. The reader never loads a player just because a page has a link.
- Confirmed identities link to ChessEver profiles. Players from the rated online archive link to their Lichess accounts. For historical names without a verified ID, the study list uses only the supplied references. Live database entries show the details available in the guest result.

## Release integration

The integration patch targets `Chessever/chessever_frontend_desktop` at `345d862` (27 December 2026). The `openings/` directory is a sibling of `web_worker/`. Commit `server/rules.mjs` with the source so a deploy-only checkout can import the Worker. Keep dependencies, build output and review files out of version control.

1. Review the editorial checklist and the behavior of the alternate ECO lines. Run the commands above and the desktop repository's relevant checks.
2. The single switch is `vars.OPENINGS_ENABLED` in `wrangler.web.apex.jsonc`. At `"0"` the usual site handles opening URLs and the release hook skips the book install and build. Without a new build, the secret `OPENINGS` set to `off` on the apex Worker takes the pages down within a minute.
3. For a reviewed release, set it to `"1"` and use the existing web build. The hook reads the existing `WEB_PUBLIC_CONFIG` after the parent script validates it. It copies only the two public guest client settings to the build's internal `_book/guest.json`. That file is absent from the source and downloadable edition. Explicit Worker bindings for the same public pair take precedence.
4. In the release workflow the deploy checkout includes `openings/server`. The apex asset binding uses exact paths with HTML handling and fallback set to `none`. The app and UAT workers also intercept `/_book/*`. The internal files return 404 when requested directly.
5. Test the release artifact without deployment first. Check `/openings`, `/openings/B90`, a reference redirect and `/sitemap.xml`. Verify a game result against the app. Publish through the repository's normal approved release process. A rollback uses the secret, or sets the same switch to `"0"` and rebuilds.

For a few seconds after a release one server can have the new page and another one still the old files. The worker then answers a missing `book.<hash>.js` with a small script that asks again and, after a few tries, loads the page once more, and a missing `book.<hash>.css` with its own styles (`betweenReleases` in `server/worker.mjs`).

Only the library and 495 article URLs enter the opening sitemap. Each ECO route renders its board and identifies the guide as canonical. Of the 2,764 redirects, 2,762 open a named position inside the parent guide. Two names use the same move order as their guide and link directly to it. The page includes its named positions so the correct board can load independently of the search catalog. Of the 500 published ECO move sequences, 113 reach the supplied position by another order and 25 reach a different board. Each page starts on the established ChessEver route. The supplied sequence remains playable on the same page. Saving a variation or an ECO route with a different move order preserves its own board and notation.

`/opening` and `/opening/<anything>` forward to `/openings`. So does the bare `/explorer`, which these pages replace. `/explorer?moves=` and `?fen=` open the app's board on that position with its Explorer panel.

The opening label of a game in the app links to `/openings/<ECO>?moves=<uci.uci...>`. `server/reached.mjs` plays the moves and looks each position up in `_book/reached.json`, which the build writes from every named line. The reader is sent to the last named opening the game reached, whatever the move order. A game without one goes to its ECO page.

`/app/openings/<code>` and `/games/<id>?src=gamebase` stay with the existing app. The worker validates move orders against the starting board and limits guest queries to 20 half-moves. Games are returned in pages of ten, with up to 16 half-moves of continuation. Statistics and game lists are cached separately. The app handles longer database searches. The local board and engine can continue analyzing any legal variation up to the client’s 512-ply line limit.

## Update the source data

The checked-in compressed inputs are sufficient for a normal build. To ingest a replacement handoff, install `chess==1.11.2` in a Python environment and point the importer at the extracted handoff and desktop repository.

```sh
python3 tools/import_book.py /path/to/chessever-openings-handoff /path/to/desktop
npm test
```

The importer reads editorial JSON, verified game excerpts, original ECO mappings and the shipped Dart ECO catalog. It checks stable EPD-based identifiers with legal en passant, preserves alternate move orders and keeps only playable prose links. The canonical route is independent of the game’s move order. It also resolves duplicated source game IDs using the opening, source ID and annotation. 

The moves in the text were checked again after the import, against Stockfish and 258,000 master games: a move in a sentence often belongs to an earlier position than the move before it ("Answer Bg5 and Bc4 with ...e6" means move six). `data/book.json.gz` holds the corrected links, so a new import would bring the old ones back. A move that names a plan and no line has a square instead of a line and shows as an arrow. After changing a text run `python3 tools/check_links.py path/to/stockfish`: it prints every clickable move that loses a pawn or more, with its sentence.

The study figures in `data/*.mjs` contain explicit moves and diagram marks. The build validates their legality or board geometry.


### Free and Premium

The pages follow the app's rules. Guides, lines, traps, the engine and the model games are free. So are the numbers and the game lists up to move 10. After that the rows are blurred shapes behind a notice (`locked` in `src/game-list.mjs`); no data is sent for them. A game of the big database opens on the app's board: its link carries `from=openings`, so the board asks for a membership where a shared link would show the game. `/openings/api/game` answers everyone for the games of guides and traps only (`_book/free-games.json`).

Members see the numbers and the lists to the end of a line (`PLIES` in `server/gamebase.mjs`), and every game opens on the page. The Worker checks each of these requests (`requirePremium` in `server/account.mjs`): 401 without a valid sign-in, 403 without Premium. What the page itself believes only decides what it draws.

### The reader's account

The app keeps its sign-in in cookies for chessever.com (`lib/web/shared_auth_session.dart` in this repository), so the pages have no sign-in of their own. `GET /openings/api/account` reads them and answers with the name, the photo and whether the account has Premium, which it asks the same `entitlement` function as the app. Answers about Premium are kept for five minutes per Worker, a "no" for 20 seconds.

- A session lasts an hour. When it is over, the Worker renews it and writes the cookies back exactly as the app does. An open app tab follows the cookie, so nobody is signed out. Keep the format in `sessionCookies` the same as in `SharedAuthCookieCodec`.
- Safari drops the cookies after a week. The app's own copy in localStorage then goes to the Worker once (`POST`, same origin only) and the cookies come back.
- `src/account.mjs` remembers the last answer for the first paint and asks again when another tab signs in or out. A failed lookup changes nothing on the page.

The sidebar follows the app's (`lib/desktop/shell/desktop_sidebar.dart`): sizes, order, account row, and Premium as a plain row for members. Its version number comes from `pubspec.yaml` when the folder is inside the site's repository.

Where no model game reached the position, the Games tab shows the whole database by itself, and goes back to the model games with the board.

"Top games" are classical games of players around 2500 and up, the highest rated first (`sort=top`). From 200,000 games on they are the newest ones instead (`sort=recent`), and a position with fewer than ten of them shows its highest rated games (`games` in `src/explorer.mjs`). The database has ready answers for a list without filters, but that one starts with computer games. With filters it searches: by rating it was quick (under 3 seconds, first request) in every position below that size, by date only above it. The other way round took up to 30 seconds, so measure before changing the order, the limits or the filters.

### Play from here

The button under the board is a link to `/play?moves=<uci.uci...>` on chessever.com (`playFromHere` in `src/tools.mjs`). The app opens its board on that position with its own Play from here dialog, bots and clocks included, and checks the membership when the game starts (`lib/desktop/services/position_board.dart`). The pages play no games themselves.

### Complete model games

`data/model-games.json.gz` holds the model games of the guides and the games of the traps, under their IDs in ChessEver's own collections. They were read with read-only lookups. The page of a game asks the live database for the full score. The single-file preview carries the scores itself.

- `guides`: rows of game ID, half-move where the opening is reached, main line of the guide (or -1) and, for some games, one sentence on why it is worth opening.
- `traps`: up to three real games per trap, the strongest victim first.
- `more`: games from the broadcasts that only the preview uses, for its list of all games.

How the model games were chosen: a game had to be picked before by people who write about chess. The names come from public lists of recommended games (Mark Weeks, TheChessWorld, a collection on Chessgames.com, Wikipedia) and from the well-known games of each opening. Each one was then looked up in ChessEver's collection and must reach the position of the opening. The year does not matter. Where an opening has fewer than six such games, the strongest human games of the collection fill the list. Results were compared with the final position by Stockfish.

Names, countries and events in this file are corrected by hand where the collection has a wrong player linked to a game. `src/games.mjs` uses them when such a game is open.

### Notes to older games

`data/game-notes.json` holds the notes for 73 of these games: `sources` (author, title, year, link) and, per game, the source and the notes. A note is a half-move, then text and moves in turn. A move is `[text, k, moves]`: it is played after the first `k` moves of the game and the listed moves. `src/games.mjs` puts the notes between the moves of the game, and a click on a move in a note plays it on the board. The rights are recorded in `SOURCES.md`.

### Move symbols

A move gets ChessEver's own symbol (blunder, mistake, inaccuracy, great, top move, brilliant, missed win) on the corner of its square, in the move list, in the text of a trap and in the moves of an open game. The icons in `static/marks` are the ones of the app. `src/verdict.mjs` follows the Game Review rules of `Chessever/chessever-frontend` (`game_analysis_report.dart`, `lichess_judgment.dart`, `move_position_facts.dart`).

- **Traps** are graded beforehand: `data/trap-evals.json.gz` holds the engine numbers, `data/trap-marks.json` one letter per move. Two differences from the app: opening moves before the slip are only marked when they are a mistake or a blunder, and the move that punishes the slip always keeps its symbol, also when it is a plain capture. A move right on the border between two symbols gets the milder one.
- **Other moves** are graded in the browser while the engine is on, from the position before the move and the one after it. Known opening moves are only marked when they are a mistake or a blunder.
- Nothing shows during a game started with **Play from here**. **Board settings → Move symbols** turns them off.

### Traps and diagrams

`data/traps.mjs` holds the traps. Each row has the moves with the slip marked `?`, the safe move and five short texts. `tools/traps.mjs` finds the openings a trap passes through before the slip. The slips and the safe moves were checked with Stockfish 17 (`python3 tools/check_traps.py path/to/stockfish`). After adding or changing a trap, run `python3 tools/trap_evals.py path/to/stockfish` and `node tools/grade_traps.mjs` for its [symbols](#move-symbols). The build stops if a line is illegal. `traps` in `data/model-games.json.gz` links a trap to real games in the ChessEver database, and `classic` names a known older game where the database has none.

`data/ideas.json` maps guide IDs to highlights and short explanations. Use a square for a circle or two squares for an arrow. The build validates each position, and the geometry of the arrows.

`data/popularity.json` orders the search and the sections of "All openings": twice the logarithm of the number of games that reached a named opening in the public game collections used for the guides. Nothing on the pages shows it. A name without a value counts as rare.

Scrolling a guide never moves a piece. It changes the arrows on the position of the opening, and nothing else. The build leaves out an arrow without a piece at its start (`drawable` in `tools/build.mjs`). "Board follows the guide" in the board settings (off at first) takes the board to the line of each paragraph; moves someone plays (`board.mine`) stay also then, until the board is reset. `Study.paintMine` shows the guide they reached and the way back under the tabs.

The boards are the ones of ChessEver's own settings, with the same colors for the selected piece, the squares it can go to, the last move and the arrows. Change them there and in `src/theme.mjs`, `styles/base.css` and `inks` in `src/format.mjs` together. The board color a reader picks is set on the page, so every small board follows it.

### Attaching videos

1. Use **Videos → Add video** on [a guide](http://localhost:3000/openings/B90#videos), or use **Add video** where the game or line is shown. Choose an individual YouTube video or a Twitch or Kick channel. A title and a spoken language code are optional. YouTube links accept a start and end time, mute, loop, autoplay, caption and language settings. These settings follow the conventions of `game_video_source.dart` and `youtube_video.dart`.
2. Links live in `chess.openings.analysis-videos.v1` in the current browser profile and origin. They are visible to anyone using that profile and do not sync to an account. A file opened directly from disk may have different storage from a hosted copy. **Saved → My videos → Export links** saves a portable `analysis-videos.json`. **Import** previews the number of new links. Existing local entries keep their titles and settings. Shared links can have a private override. Removing the override exposes the shared entry again.
3. To include selected links in a future build, review the export and merge the approved rows into `data/analysis-videos.json`. Keep the top-level `version` at 1. Never add credentials or nonpublic links. Run `npm test` and rebuild the single file with `npm run portable` if distributing it. The build checks canonical URLs, duplicate keys and every destination. The supplied manifest is empty. An export alone never publishes a video.

A target identifies an opening by slug or a distinct ECO board, a line by its full move order, or a full game or excerpt by its record ID. The same game can appear under multiple guides. Its links follow the game. Reattaching the same provider ID to the same target updates that one entry.

The web player uses YouTube’s privacy-enhanced embed only after a click. It includes an external link if embedding is unavailable. Providers can restrict playback and browsers can block autoplay. The file edition opens YouTube externally at the chosen start time. The end time and player controls apply to the embed. Twitch and Kick open the channel directly. No third-party thumbnails, media files or transcripts are stored.

### Linking historical excerpts to the ChessEver viewer

The handoff contains up to 30 half-moves per example. An opening PGN ends with `*` and carries the historical result in `OriginalResult`. A positional match alone cannot identify the entire game. To link full records, use an authorized local export with one JSON object per line containing `id` (ChessEver UUID), `whiteSurname`, `blackSurname`, `year`, `result`, `first_moves_uci` and optional `date`. Surnames must follow the supplied family names. Results may be PGN strings or W, D, B.

```sh
python3 tools/match_games.py /path/to/authorized-export.jsonl \
  --output /tmp/game-links.json --review /tmp/unresolved-games.jsonl
```

Review the output and copy the approved mapping to `data/game-links.json` before building. The matcher requires the same surnames, year and complete supplied prefix. It leaves ambiguous or conflicting records for review. Keep the original export and review log private. The shipped library contains no guessed full-game IDs.

## Source and license notes

[SOURCES.md](SOURCES.md) lists every outside source, what its license asks for and how the pages use it. Readers see the same credits on [Sources and licenses](http://localhost:3000/openings/credits), linked in the menu under the board (the three dots). Keep that link: the license of the chess pieces asks for a credit. The pages have no footer. The sources behind the history in the guides stay in the articles (`source_ids`) and are listed on the same page.
