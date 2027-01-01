# Web build (chessever.com and app.chessever.com): feature parity and packages

## Required parity policy

The browser app is the shared-source port of the desktop app, and full feature
parity is the target. Ship shared desktop features and fixes to both paths in
the same change, and publish authorized releases from the same source revision
and application version. Browser-native mechanisms may differ while preserving
the capability. The limitations below remain work to close, not permanent
exclusions. Keep this inventory current and report new gaps explicitly.

This repository owns the primary router (`chessever-app-apex`) and the
compatibility host (`chessever-app`). The sibling Next.js repository owns
the bound `chessever-web` website that serves remaining pages and APIs.

## Browser app address

Cloudflare Single Redirect matches only `app.chessever.com` and returns a 301
to `https://chessever.com` with the request path and query string preserved.
This zone rule runs before Access. Keep both custom domains in
`wrangler.web.jsonc`. The **ChessEver Legacy App** Access application targets
the `chessever-app` Worker by ID and protects `legacy-app.chessever.com` with
the UAT policies. Disabling the redirect puts the old name behind Access again.
After deployment check both the redirect and the signed-out legacy login.

Use `https://chessever.com/` for Home (For You). Other Home tabs use
`/?tab=current`, `/?tab=past` and `/?tab=upcoming`. The Worker redirects
`/home` and `/webapp/home` to the root, and `/broadcast` to Current.
Old broadcast links with directory filters still open Events. The apex
Worker streams both Home and Current into the website's sitemap.
Keep the phone's `/app` destinations distinct from legacy `/webapp` links.

Use `lib/web/web_mount.dart` for same-origin paths used by URL sync, OAuth,
release checks, and the app's relays. Settings, IndexedDB, and local databases
are scoped to their browser origin. The browser app stores its Supabase
session in `chessever-app-session*` cookies on `Domain=chessever.com`
(`lib/web/shared_auth_session.dart`). The marketing website manages its own
sign-in separately.

## Website holiday strip (23.6.44)

The browser shell reserves 36 px above the workspace for the website's
holiday strip. Both signed-out and signed-in visitors see it. During the sale
it offers HOLIDAYS27 for both buyers: the discount and Get Premium link to
chessever.com/premium (always without a query, which would reach the old
website), and Give Premium links to chessever.com/gift. Phones keep both
buttons and drop the sentence below 440 px.
The gift-only strip replaces the sale at 05:59 UTC on January 1, 2027 and
disappears at 05:59 UTC on January 8. Closing the strip saves the dismissal
in the current browser across both messages. Keep `lib/web/holiday_strip.dart`,
the templates in `web/index.html` and `web/holiday/` in sync with the
website's seasonal skin, Premium offer and header.

## Optional browser sign-in (23.6.42)

After session restoration the browser opens the interactive shell, including
on deep links and after sign-out. It never creates a Supabase guest or starts
a guest reminder clock. Native desktop keeps its guest flow. For You on Home
shows current live broadcasts to visitors. Likes uses the public Worker
projection until a permanent account is present.

Signed-out visitors can open 100 distinct public games. A focused game counts
after ten continuous seconds in the foreground. The next opening asks for
sign-in without interrupting game 100. The website and app share the
`chessever:guest-game-views:v1` localStorage key on the same origin, with a
page-memory fallback. Local files, grids and previews do not spend views.

Inbox, Library, cloud folders, Favorites (including the games feed), saved
smart events, Repertoire and both Profile views show inline sign-in before
loading personal content.

Every account-only action a visitor tries goes through one sign-in sheet
(`lib/desktop/auth/visitor_gate.dart`, `requestVisitorGate`): a message for
the action, what a free account adds, Google and Apple, and Not now. It is a
bottom sheet at phone width and a dialog on wider screens. The personal panes
above show that feature's preview with links to public pages instead of a
bare card. The sidebar and phone menu Sign in open the sheet in place. The
funnel is `visitor_gate_view`, `visitor_gate_dismiss` and
`visitor_signup_start`, then `login` / `sign_up` (`docs/web_analytics.md`).
The browser has a short setup (`lib/desktop/setup/`): country, up to three
favorite players, then the free account for a visitor or the phone app for a
signed-in reader. It opens by itself once, on a calm page, for an account made
in the last 15 minutes that follows nobody. Everyone else is only offered it by
a card on Home's For You, until it is finished or closed twice (two weeks
apart). A visitor's picks stay in the browser for 30 minutes and are saved at
sign-in, also when the sign-in reloads the page; an account that already has a
country keeps it. The native desktop app does not have this setup.
Visitors get the board's free Explorer statistics and position games (up to
move 10, then the Premium notice). A paywall shown to a visitor
offers "Already Premium? Sign in" instead of Refresh membership. Public smart events, local database workspaces,
Play setup and locally recorded Play events remain available.

Google and Apple sign-in is available from the profile menu. Account prompts
also appear for event filters, remote opening statistics, study ply 20,
personal writes, cloud saves, server analysis, GIFs and video submissions.
Existing Premium checks still apply after sign-in.

Public About, FAQ, Privacy, Terms, marketing, and directory pages are readable without a
session. Settings → Important links shows four rows at a time and scrolls through
the marketing and website footer links. Desktop, Mobile, Download, FIDE player
profiles, Opening Training, Game Analysis, MCP setup, and Terminal also open
inside the native workspace. Website-only destinations, downloads, and external
links retain their public addresses.
The marketing layouts follow the website page bodies, with the original
product screenshots bundled in `assets/marketing/`. Download app opens
`/mobile` from the compact menu and `/desktop` from the wide browser sidebar.
Both pages support tapping or swiping between examples and enlarging a
screenshot. `/download` and `/download/app` use the same installer list.
Phones see store links first unless a `platform=windows|linux|macos` hint
promotes a desktop option. The Apple Silicon and Intel DMGs stay separate.
The four public installer links keep HTTPS and bypass the desktop updater.

More in the sidebar and compact menu opens Watch, Chess Creators, How to use,
and Feedback. Learn and Chess.com Events open app pages from Important links.
The sidebar, menu, Important links and direct `/premium` links show the
Premium page inside the workspace. It uses the site's regional pricing and
holiday cutoffs: the winter square until the sale ends, then the everyday page
by itself. Annual is selected first. Selecting a plan only changes the price
shown.
In the browser, Upgrade asks guests to sign in within the app, checks for an
existing membership and sends the chosen plan to the website's authenticated
checkout endpoint. Only a validated Stripe URL opens. A full-page sign-in
can restore the selection and requires another tap to start checkout.
During the holiday sale (`HolidayPhase.sale`), monthly and annual checkout
asks for `promo_code: holidays27` unless a partner code is attached; Lifetime
never does. The checkout service applies it only when the code exists in its
discount-code table; otherwise the buyer enters it on Stripe, as the page says.
`saleAppliedAtCheckoutProvider` follows that table. While it is false, the
page and the paywall show the code to enter and their buttons name no amount.
Turn it on only after checkout has been seen opening at the sale price.
A feature's Premium prompt in the browser opens Stripe checkout itself for a
signed-in reader. A visitor goes to the Premium page with the chosen plan
selected, because a full-page sign-in would lose the prompt. The browser and
direct-download apps use one paywall: what Premium adds beside the regional
price of the selected plan. The browser shows the holiday price; the
direct-download apps never do, because their checkout takes no code. Its
headline names the action or game source that triggered it. A quota prompt
shows measured usage, and a general upgrade prompt gives a short overview.
Both show the App Store and Google Play averages with their review counts from
`/_rankings/app-ratings`; a store without a verified average is left out.
Neither app requests a first-month promotion. An older client that submits a
retired offer must show the current price and get a new confirmation before
checkout.
Campaign links, receipts and store-specific billing retain their existing
flows. Watch uses the website's
section tabs, language filter, and expandable thumbnail cards. The public
broadcast index supplies videos as results arrive and the website supplies
event artwork where available. The expanded cards open the in-app player at
the public Watch URL, with a separate link to the provider. Playback uses the
existing video panel. Where the Watch catalog identifies a round, the player
also shows its boards, lets readers switch rounds and boards, and opens a
selected game in the existing board workspace. Chess Creators uses the
website's filters, statistics, and horizontally scrollable rankings and account rows through the app's
read-only Worker relay. Learn uses the website's published guides and
Chess.com Events uses its bundled prize archive for competition overviews,
results, earnings, edition details, and player prize histories. Official videos and event sources keep their public destinations.

Premium shows plans in Flutter. Ordinary `/premium?view=plans` and
`?interval=month|year|lifetime` links open the selector. Campaign links,
explicit checkout actions and desktop returns keep their website handling.
The browser gets regional prices from `/api/pricing` and posts the selected
plan to `/api/stripe-checkout` with a signed-in session. That website API
checks the pricing cookie and Lifetime inventory. The Lifetime tab and its
10×10 board read the public count from `GET /api/lifetime-seats` on the
website Worker. Deploy that route before releasing the Flutter page.
The display can lag by 30 seconds and never reserves a seat. The web Lifetime price
mirrors the website's global USD SKU. Update both when that SKU changes.
Stripe opens in the current tab. The website confirms the session on
`/thank-you` and Flutter reads membership from the entitlement service.

On UAT, the Premium page uses the same sign-in but an independent billing
path. The UAT Worker checks the user's session with the auth service and
uses a hashed UAT identifier in the separate RevenueCat project. The
monthly and annual test prices match tier 3. Gift and Lifetime purchases
are unavailable in this sandbox.

For payment QA, open `/premium?interval=month` on UAT. Confirm that Stripe
shows Sandbox before using a test card. Let Stripe return to UAT. Cloudflare
Access protects this host, so the return handler retrieves the paid session
from Stripe and submits its subscription to RevenueCat. Closing the tab
before returning skips this step. Verify the active sandbox entitlement
and the duplicate purchase guard after a refresh. This exercises receipt
submission separately from the production webhook.

Give Premium opens the public `/gift` composer from Premium and Important
links. Recipient details, the card preview, and delivery scheduling work in
the shared shell. The website gift endpoint determines regional pricing and
starts Stripe Checkout. Receipts and redemption continue on the website.
The Mac App Store edition shows the gift information and retains store billing.

## Previous verification baseline

What the desktop shell does in a browser, how, and which pub.dev packages
were weighed for the gaps. Checked against pub.dev on 2026-10-28; build
22.17.15. Verified in headless Chromium and WebKit; Firefox and real Safari
still need a manual pass.

### Board and scrolling update (22.28.0)

Desktop and browser scroll views share `DesktopScrollController`: discrete
wheel steps interpolate (see the 22.64.21 note below), while fine pixel deltas, touch/trackpad
gestures and reduced-motion preferences retain direct input. Nested views keep
independent controllers and hand wheel input to their parent at the edges.
Board-wheel navigation coalesces trackpad bursts without queuing later moves.
Interrupted piece animations continue from the displayed position, and cancelling
a drag preserves the board/controller instead of remounting them. Finished game
previews mount in their settled state and static boards isolate repaint work.
Hidden tabs stop submitting new preview-engine work. Browser PV formatting yields
between small batches; native formatting keeps its worker isolate.

For an on-device release measurement, enable
`localStorage.setItem('chessever.frameStats', '1')` and reload. Exercise move
navigation, dragging and the For You grid in a foreground tab. Console reports
and `window.chesseverFrameStats` expose build, raster and total-latency percentiles.
The 120 Hz stage budget is 8.33 ms; build and raster are pipelined, so their sum
is not a throughput test. These timings alone do not prove 120 displayed frames
per second: confirm browser/display cadence in a foreground performance trace.
Remove the storage key and reload to disable sampling.

### Fast piece flicks (23.0.1)

The shared chessground fork magnet-snaps drag releases: a release just past
a valid destination (or just short of it, or a hair off the board) lands on
the nearest legal destination of the dragged piece instead of cancelling,
and the square target sticks to that destination while dragging inside the
snap band. Fast flicks are compensated by their pointer trajectory - the
intent point is pulled back along the recent velocity, covering the
overshoot frame-rate pointer delivery causes in the browser - and a flick
the browser coalesces into a bare down+up pair (no move events) still moves
the piece. A release exactly on a valid destination is never redirected, a
slow release in the centre of the next square over still cancels, and
`tapTwoSquares` boards (mobile) are unaffected. Same code on desktop and
web; `ChessboardSettings.enableDragMagnet` opts a board out.

Since 23.19.106 the magnet also helps the pick-up, which is where fast drags
were really lost: the hand is still moving when the button goes down, so the
press lands just outside the piece. A drag pressed on an empty square within
0.4 squares of one clearly nearest movable piece picks that piece up, a fast
flick that ends exactly on a legal square of the neighbour beside the press
moves the neighbour, and a flick let go slightly short still plays. Clicks,
slow drags of the wrong piece and a drop on the pressed square never move
anything, and a slow release snaps from 0.7 squares instead of 0.85.
`enablePickupMagnet` in `DesktopChessBoard` is the off switch.

Since 23.19.108 the same reach extends past the board's edge, where the pieces
of the first and last rank and the a- and h-file stand. The board competes for
such a press in the gesture arena and claims it only once it is a drag, so the
player rows beside it keep their clicks and the resize grip keeps its drag. It
does not compete when something covers the board at that edge.

Since 24.0.29 the board editor picks up a piece pressed from beside it too. A
piece let go within 0.15 squares outside its board lands on the edge square;
further out it is removed, as before.

### Wheel scrolling and browser scroll limits (22.64.21)

The wheel animation in `DesktopScrollController` follows Chromium's own smooth
wheel scrolling (`cc/animation/scroll_offset_animation_curve.cc`): an ease-in-out
of 200 ms for a step of 120 px or less, down to 100 ms at 480 px. A notch that
arrives mid-step moves the target and keeps the current speed instead of
restarting the curve, so a run of notches is one continuous motion. A fine delta
joins a step in flight rather than cancelling it. Flutter's web engine reports
every Firefox scroll as a mouse wheel (flutter#139990), so Firefox trackpad
swipes go through the same animator; retargeting keeps them smooth.

Limits the app cannot remove, because Flutter draws the page itself on a canvas
and the browser's compositor-thread scrolling never applies:

- Every scrolled frame needs Dart build, layout and paint on the main thread,
  and the web renderer keeps no raster cache, so each frame redraws every
  visible picture (flutter#196633). Blur shadows and saveLayer effects on items
  in a scrolling list cost on every frame.
- Skwasm rasterizes on a worker only when the page is cross-origin isolated:
  Chrome and Edge 137+ through `Document-Isolation-Policy` (`web/_headers`).
  Firefox and Safari draw on the main thread.
- Safari runs Flutter at about 60 Hz on 120 Hz ProMotion displays
  (flutter#117714).
- Trackpads get no rubber-band at list edges in the browser (flutter#187929).
- Browser-owned scrolling (the `flutter-browser-scroll` experiment) only drives
  the outer page of a `Column`, so it does not fit the shell's scrolling panes.

## Features

| Desktop feature | In the browser | How |
|---|---|---|
| Combined event groups | Same, free | Shared generated Combined picker hides organizer mirrors; source separators use web dropdown labels and fold independently; rounds follow the phone app's rules (`combined_round_sections.dart`): each category in its own Games-tab order (next round on top once the latest is fully played; the other future rounds soonest first, as on the phone and chessever.com), the same round name on the same day shares one card titled like "Group Stage · Round 5", categories that share no round stay separate blocks (in play first, finished after), with each real source labeled inside its round card. Cards retain source IDs and board navigation. Shared native/browser loading shows a 16-board anchor preview, reserves one of three request lanes for expanded rounds, batches background publications, keeps metadata headers visible, and refreshes only mounted unfinished rounds. Hidden apps/tabs pause loading; finished and empty round snapshots are cached. Per-event selection uses the existing app database/IndexedDB path; `combined=1` survives browser history. |
| Position search | Same | Deploy the website’s `/api/games/search` endpoint first. It reuses the public exact-position lookup and returns game headers only. Production position searches use the public JSON endpoint directly, like Events. The app can fall back to the `/_rankings` website binding on a failed cross-origin read or temporary server failure. Preview hosts and article tournament links use the binding. Native clients read the website directly. Matching rows open the existing game route with the requested position and normal access checks. Search documents retain the website’s noindex policy. |
| Event players and news | Same | The website provides announced rosters by section, verified profile paths and publisher-specific event stories. ChessEver articles link to published tournaments. Deploy the website’s event detail updates and `/api/news/<id>/events` before the shared app. Older responses still show flat player lists and the article reader works without tournament links. |
| Player profiles | Same | The website supplies public accounts, birth year, reviewed biographies and grouped player news for a FIDE ID. Release the website endpoint `/api/chess-players/player/<fideId>/editorial` first. Web uses the existing `/_rankings` relay. Native reads it directly. Compact browsers open Games as tappable matchups with Table and card views still available through Filters. |
| Live events, games, players, calendar, rankings | Same | Shared code uses the `/_img` relay for images from hosts without CORS. On phones, global Search hides while scrolling down and returns on scrolling up, at list boundaries or on a new page. The bottom dock stays visible. |
| Ranking list search | Same | Search by name or exact FIDE ID in a country or category, keeping the selected rating, group, activity filter and original ranks. The phone control sits beside the rating choices. Release the website’s category and country endpoints with `q` and one-based `rank` support before the app. Web uses the app Worker’s `/_rankings` service binding. Native clients read the website directly. |
| Mobile app invitation | Phone browser | Guests on Home, Events, tournament details, rankings and player profiles can get a dismissible banner above the dock after 45 seconds of foreground browsing and a pause in scrolling. Games, play, chat, keyboards and installed standalone apps are excluded. One message stays visible per visit, rotating on the next eligible impression. A view pauses reminders for a day. Dismissal or opening the store pauses them for a week. Get app opens the device's store without forcing a country. The app Worker serves US store scores at `/_rankings/app-ratings` on either mount, refreshing daily on demand and omitting unavailable scores after 72 hours. See [browser analytics](web_analytics.md) for measurement. |
| Several boards on one screen | Same, Premium | One main board with its moves, the engine and the controls on one line each; up to nine others and the event's stream fill the right half as large game cards. The games list starts folded. The full analysis never stands beside other boards: the board's menu, or a key that needs it, opens that board on its own, and Esc brings all boards back. Drag a game from the list or pull an open board tab down to add it; click a card to make it the main board; remove it on the card, or drag it back to the tab strip. |
| Match-play knockouts (22.50.1) | Same | Shared code, no platform mechanism: `lib/desktop/knockout/match_play.dart` groups a match-play round by match in the board rail and the Games tab (side A fixed first, White/Black marks, A–B score, match order) and follows the next game of the watched match. Rule: AGENTS.md "Match-play knockouts" |
| Feedback reports and optional screenshots | Same | Shared feedback dialog and screenshot capture; the feedback relay allows the exact app origin and returns CORS headers on success and failure |
| Event card artwork | Same | `event_artwork_provider.dart` batches artwork-only tour queries, retains successful covers for 10 minutes across scrolling and tab switches, and retries a failed lookup once. Player metadata no longer delays cover requests; raw tour IDs still resolve sibling artwork |
| Likes, Collections and Reports on phones | Compact layout | These panes share the Events swipe behavior and the same board and pairing layouts as Today. Likes has period controls and player rankings. Collections includes author pages, chapters and player filters. Reports groups games by date and category and has the same database-wide search, multi-select filters and active-filter chips as wide; its filter form opens as a bottom sheet. Collections and Reports use floating search. Wide panes, saved preferences and access checks stay shared. |
| Reports search and filters (#1535) | Same | Desktop and the browser call the shared `search_report_games` RPC with the contract in `chessever-frontend` `docs/reports_search_contract.md`: case/accent-folded database-wide search, report types, player, colour, absolute and player-relative result, time control, ECO, rating, federation, titles, event (all of its tours) and UTC dates, keyset paging in contract order and abortable superseded requests. `/app/reports/<type|all>?q&types&player&color&result&presult&tc&eco&elo&basis&date|from/to&fed&title&event` carries the query (key table in `docs/agents/deep-linking.md`); the browser rewrites arrival addresses to the canonical form and names a linked player or event for its pill. A new query keeps the previous list on screen, dimmed, until its first page lands; a query the server refuses offers Clear search and filters instead of Retry. A backend without the RPC falls back to the legacy read (All, one type, one UTC day) and says search is unavailable instead of searching loaded pages. |
| Library on phones | Compact layout | Open folders one level at a time, filter by source and search the catalog. My Likes, saved cloud games and the ChessEver Database use phone game cards and preserve the existing search, filters, game actions and access checks. Local files and import previews still open in their existing viewers. |
| Repertoire on phones | Compact layout | Games and Saved share the account’s openings, positions, filters and star. A saved line opens its own games with Back to Saved. Every Repertoire game, an opening’s or a saved position’s, uses the Premium check: subscribe, or watch an ad in the browser. Add accepts board moves and the web app’s text input. |
| Prepare on phones | Compact layout | Prepare opens the shared player profile. FIDE players have About, Games and Events. Account-only and PGN profiles skip public lookups and show About and Games. Public profiles and Prepare share the compact Overall Performance and Performance by Color cards. FIDE profiles start with the public ChessEver record even when an older download exists. The download remains available at the end of About. A pinned source switch keeps the selected account between tabs. Local tournaments open filtered Games. Build Tree is a separate action with the web app’s colour and database choices. Sources manages accounts, downloads and PGN import. Existing web access checks apply before loading profile data. |
| Likes (community ranking from the phone's Discovery) | Same | Library > My Likes > Most liked (free) and the Events > For You shelf open `TabKind.likes` (`desktop_likes_pane.dart`); the `most_liked_ranking_page` RPC plus Gamebase lookups, no platform code. Shared `/app/likes/<period>` links route through `DesktopDeepLinkRouter` in both builds |
| Head to Head (the phone's Discovery Versus) | Same | The sidebar row after Rankings opens it, without a number shortcut so the others keep theirs; Discovery has no tile for it. `TabKind.headToHead` (`desktop_head_to_head_pane.dart`, `lib/desktop/head_to_head/`): two players, their score from the Gamebase archive with the broadcast games it does not have yet on top, narrowed by the score table, search and the game filters. Unlike on the phone, a wide window puts the score between the two photos, each number beside its player and under their name, and whoever is ahead has the accent in the bar and the table instead of the color of their shirt. Chess960 counts once it is added. At phone width the toolbar and dock slide away as on the event pages. Reset empties both sides, the search and the filters; leaving for anything but one of its games (closing the tab, Home, another page) forgets both players. Choosing sides is free; the score and games are Premium (`DesktopFeature.headToHead`), except for the famous matchups (`featured_matchups.dart`): everyone sees their score and ten latest games. Supabase and Gamebase reads only, no platform code |
| Like a game from the board | Same | Heart button first in the board's action row (`board_like_button.dart`): writes the same Liked Games row as the phone and shows the `game_like_count` RPC count. Guests and anonymous accounts get the sign-in prompt first, in both builds |
| Board, notation, explorer, keyboard shortcuts | Same | Browser-reserved chords (Cmd/Ctrl+W, T, Tab) also answer to Alt (`browser_safe_shortcuts.dart`) |
| 3D, Immersive and Depth View | Same presentation and local camera tracking | Board, Play, and engine tournament boards share the bundled Three.js renderer with Classic, Halloween, Diwali and Christmas. The main Board has a game-info strip with a view selector and per-tab move sound controls. Immersive uses the website's bottom toolbar layout with anchored Theme, Lighting, and Camera menus and the board's available replay controls. The browser uses a same-origin iframe with an on-demand, versioned renderer bundle in release builds. Desktop uses WKWebView or WebView2 and loopback assets. The camera stays off until the reader enables Depth View and frames are processed on-device. Image exports use the 2D share renderer. |
| Electronic boards via Chessconnect (22.64.0; same refusal messages on every board, dead positions playable, 23.1.3) | Browser only | The page exposes `window.chessconnectAdapter` (Chessconnect Adapter API v1) for chessconnect.de's extension and apps: Play against Stockfish, Leela and Maia as the user's colour, and the analysis/replay board as spec 4.8 (shown position, `playerColor: both`, moves become variations). Contract and security rules: `docs/chessconnect_adapter.md`. Native desktop has no page for Chessconnect to read; DGT/Chessnut support there would be a separate native integration |
| Whole-game native report fallback | Same classifier and bounded confirmation | Shared `GameAnalysisReportController` uses completed effective-depth batches and candidate-only depth18/20 confirmations, with count/time/node/cancellation limits. Browser Worker and native binary can differ; session identity never claims verified Lichess provenance. Unresolved evidence is retained as a diagnostic and withholds unsupported praise. Authoritative server/source reports are not re-run through native confirmation. Unit-tested adapters, not a browser/device runtime acceptance claim |
| Stockfish analysis and Play | Same | Stockfish 19 lite single-threaded Wasm in a Web Worker (`web/stockfish/`). Play pages and the single-game and tournament setup pages are free to browse and configure; Premium admission happens at game/tournament start. A Show threat button always sits beside the player's clock (the Board's red null-move threat arrows, on the player's turn, key X; Stockfish searches only while it is pressed). When a single game ends it stays on the same Play board with a post-game brief (rating change, accuracy, Toby rating, move-mark counts, XP and badge tiers) judged by the same live classifier; Full report opens the Board. Live help is chosen module by module on the Play and tournament setup pages or from the game's folded Live help section (engine lines, eval bar, Toby Predicts, Toby bar, move marks, opening explorer, eval on drawn arrows, and board arrows from Stockfish, Toby or neither), apart from the Board's analysis settings; all off, the game is played as in competition. A help style picks how the chosen help reaches the player: Always on, Hold to peek (shown only while Peek or H is held) or Hints (1, 3 or 5 a game, each showing the help until the next move); held back, the bars keep their room and a help shelf holds the rail's place. A peek or a hint can target one module or all help: H is all help and Shift plus a letter is one module (L lines, E eval bar, T Toby Predicts, B Toby bar, M marks, O explorer, V arrow evals, R arrows), all rebindable in Settings (Play help group) or from each Live help row's keycap; one hint buys one reveal until the next move, and keys for modules that are off do nothing. Same in the browser (shared key handling and `keyboardShortcutsProvider`). A win or a gaining draw keeps only part of its rating gain for the help it used (`playHelpGainFactor`, saved as `metadata.help` on the game record); losses are never softened. Badge tiers earned or claimed, a hovered earned badge and a level reached play short Lottie animations through FastLottie (`play_reward_motion.dart`, authored by `tool/play_rewards_lottie.dart`); in the browser they use its vector playback, so no raster worker script is needed. Move marks are the game report's classes, judged as each move is played (while a side thinks, its likely replies are searched ahead, so an expected move is marked at once): the live classifier (`play_live_move_classifier.dart`) drives its own Stockfish through `UciEngine`, which in the browser is one more Web Worker beside the bot's and the analysis engine's |
| Maia bot | Same | onnxruntime-web through `lib/web/onnx_runtime_web.dart` |
| Toby Predicts (22.54.14; formerly What Toby Thinks) | Same, free for everyone | Shared `WhatTobyThinks` (`lib/desktop/widgets/toby/what_toby_thinks.dart`) is the engine pane's second tab: the engine's name in the header became two text tabs, "Stockfish" and "Toby Predicts" (`TobyViewTabs`), in the same row. Choosing Toby swaps the list area for Toby's candidates, drawn as Stockfish rows (the chance in the score column, the move where the line starts, each row filled to its chance, a 40 x 6 outcome bar per move), with the inputs and the position's verdict over them and the other moves and the attribution under them. The tabs never shorten: a narrow header drops the depth, then brings the labels closer to keep the score, then drops the score (the header keeps its height), and the board's right rail never gets narrower than the header needs for the tabs at 90% of their size or more. A row the list area's edge cuts fades into the pane rather than being sliced. Stockfish keeps analysing while Toby is shown (its score stays in the header) but its arrows leave the board; the Toby tab works with the engine off and sits in the live half of the report split. Nothing is asked on the Stockfish tab. The tab is open to everyone, guests included: Gamebase decides who may read (its next-move access setting), and a 401 or 403 shows one quiet line with Sign in (the guest sign-in prompt; a signed-in reader gets Try again) or Upgrade (the window's Premium prompt, Stripe on the web and website downloads, store plans in the Mac App Store edition). Readings come from Gamebase `POST /api/next-move` protocol 2 through the `gamebase-proxy` edge function: a 180 ms settle after each position change (the first request after the reader chooses the tab goes out at once), a held long poll with a quick network stage before the final reading, `Retry-After` pacing, a 20 s budget per position and a 256-entry cache of final readings. The browser's Dio adapter counts connect and receive time together, so the Toby call allows 15 s. While the tab is shown the board draws Toby's top three candidates, least likely first, each thinner and fainter by its chance relative to the most likely, coloured by its Game Report class (`toby_classes.dart`: each candidate judged as if played, by the report's own classifier and constants with Toby's win/draw/loss standing in for Stockfish, Book from the opening tree's count for the move through the engine pane's "played" request, asked only under that column's rule (`desktopPlayedCountsAllowed`: a permanent account, a live session, explorer access; the web gates `bookLookup` on `explorerCanBrowse`), so a reader without it gets no Book; teal for a move without a class, and no class in the quick network stage); each row carries the report's own mark beside its move at the move list's 17 px, its chance and fill take the class colour, and its label speaks the class name. Hovering a candidate draws only its arrow on the board, with the report's mark on its destination square when it has a class; clicking pins it in place of the three. Two copies, one rule with chessever.com (`src/broadcast/lib/toby-classes.ts`). Choosing the tab grows the engine pane once toward three whole rows; after that the split follows drags and window size exactly as on Stockfish. The chosen tab is device-local (`SharedPreferences`, localStorage in the browser); what-if ratings and time control stay with the board tab. The engine pane keeps its pre-Toby sizing. Replaces the old Next move ribbon under the board, which no longer reserves board height. The Toby bar (`lib/desktop/widgets/toby/toby_bar.dart`) sits on the board's right, the eval bar's width, gap and flat tones, and shows the position's `positionWdl`: White's share at White's end (it follows a flipped board), Black's at Black's end, the draw between, each whole percentage inside its segment when it fits. It is on by default for every reader, guests included, with a "Toby bar" switch beside the evaluation gauge (`EngineSettings.showTobyBar`, device-local). It watches the same `tobyReadingProvider` instance as the tab (`tobyQueryFor`), so one board asks once for both, only for the foreground board of a visible window or page; it keeps its last values while the next position is read, a line is previewed or the board waits in the background, but only while the board still shows the position they describe (a background board whose game moves on shows the empty track); it shows a finished game's result without asking (the PGN result at the last move first, then mate, stalemate or a dead position), and is an empty track after an error or a refusal. Its room is reserved from settings alone, so a reading never moves the board. Keyboard focus opens its tooltip (what it is, the inputs, the attribution) as hover does. Shared board images leave the bar out: it is drawn outside the export boundary and the capture trims its strip, so Toby's numbers never travel without the attribution. Same in the browser (shared code). Two copies, one rule with chessever.com's bar (`chessever_web_frontend` `src/broadcast/lib/toby-bar.ts`: 18 px label floor, game-over order, accepted result strings) |
| Leela (lc0) bot | Not available | No browser build of lc0; marked Unavailable and left out of tournament setup |
| Engine tournaments | Same | Conductor runs in the page; no loopback server. Set up on the page like a single game, with the same Live help switches for the player's own games |
| Local databases, opening trees, Prepare | Same | sqlite3 Wasm (`lib/web/shims/local_sqlite_web.dart`, the browser half of the local SQLite driver) over an IndexedDB-backed filesystem (`lib/web/web_file_system.dart`). One tab saves: a second tab of the app loads the stored files but keeps its own changes in memory without a banner, because two tabs writing chunks into one store corrupt database files. `lib/web/web_storage_notice.dart` reports only a private window and a full browser quota. Checked in Chrome by `test/web_browser/` (`flutter test --platform chrome --wasm`, with `test/web_browser/serve_wasm.py` running); Firefox and Safari run the same Wasm build but have no automated run yet |
| Import chess databases, Paste PGN, drag-and-drop files and folders | Same for supported formats | The Library accepts PGN, bzip2 and Zstandard PGN, classic CBH, and unencrypted CBV. Pick or drop the `.cbh` and all six matching companions together, or select their folder. Each selection is copied into browser storage with its relative paths. The shared Dart converter opens ChessBase databases as PGN. Version-3 UTF-8 guiding text is kept as plain notes with its original bytes archived. Unknown guiding text formats, Chess960, and other unsupported ChessBase encodings still stop conversion on both platforms. |
| Save / export PGN, save board image | Downloads | `lib/web/text_download.dart` |
| Copy board image | Clipboard | `ClipboardItem` (image/png) |
| Share board image | Browser share sheet | `share_plus` with `XFile.fromData` |
| Open game in new window, move tab to new window | New browser tab | The game's chessever.com address, same origin (`browser_tab.dart`); local-only games open as a tab |
| Live streams on the board (Twitch, YouTube, Kick, analysis videos) | Same | The browser frames supported providers directly so it receives their playback and sound reports (`lib/web/broadcast_video_frame_web.dart`). Native players load the ChessEver embed page. The stream / pin menus disable the frame's pointer events while open, because the browser delivers a pointer over the iframe to the frame even when Flutter paints a menu above it (`setBrowserBroadcastVideoFrameInteractive`). The stream list is read through the same-origin `/_broadcast/` relay (`web_worker/index.js`) because the broadcast API sends CORS headers only to chessever.com. Local `flutter run -d chrome` has no relay; set `BROADCAST_API_BASE` |
| Hover previews in Games and Board | Partial for Kick | Moving onto the poster starts a temporary player. YouTube and Twitch report whether the main player is audible. The preview borrows that sound until the pointer leaves. A playing YouTube video pauses during the preview. Kick provides neither sound reports nor a mute command. With Kick as the main player, the preview starts muted. Native webviews can silence Kick, but the browser leaves it playing until Kick provides a control API. |
| Picture-in-picture | Chrome and Edge (Document Picture-in-Picture) | The live board's PiP control opens the browser's always-on-top PiP window. The page's engine draws a second Flutter view into it (`app.addView`, kept on `window.__chesseverFlutterApp` by `web/flutter_bootstrap.js`); the page keeps its implicit view, so the main app boots unchanged. `WebPictureInPicture` gives the PiP board its own provider container, as the desktop PiP window has its own engine, and `WebPictureInPictureHost` mounts it through a `ViewAnchor`. The desktop PiP channel calls (return to the main window, close, game changed) are direct calls there. While the window is open the page's `visibilitychange` to hidden is withheld from Flutter (`browser_picture_in_picture_web.dart`), so live streams and frames keep running when the tab is in the background; the web file system's flush-on-hide still runs. Keys pressed in the PiP window are replayed on the page. One PiP window at a time, opened only from a click. Safari and Firefox have no Document Picture-in-Picture, so the control stays hidden there. Debug web builds keep the engine's multi-view assert on `addView`, so PiP works in profile and release builds only |
| Tear-off tabs | Not available | Hidden on the web |
| Edit a PGN file in place | Chrome, Edge, Opera | Import keeps a File System Access handle; saved changes are written back to the user's file (`lib/web/linked_files_web.dart`). Firefox and Safari edit an imported copy; Export saves it |
| Show in folder, window position | Not applicable | Hidden on the web |
| Updates | Reload | Nothing to install: the tab compares its compiled `appBuildName`+`appBuildNumber` with the deploy's `/version.json` every 5 min and on refocus (`lib/web/web_release_watcher.dart`); a newer build shows the top-bar chip "New update available", and tapping it reloads the page. Settings has no Updates section on the web |
| Google and Apple sign-in | OAuth with PKCE | Shared-session hosts use a separate window to preserve pending actions. Blocked popups and preview hosts use the same-tab redirect and restore the safe return path. |
| Addresses and history | Shared paths and exact page state | Every shell surface has an explicit address; games, player sections, event rounds/scorecards, collections, calendar details and Likes mirror public paths (Miniatures is native-only, its web addresses land on Home). `WebUrlSync` owns Back/Forward, including same-tab game changes and board cursor/orientation. Flutter URL reporting stays off. See the Browser URL contract below |
| Windows analytics account attribution | Windows relay carries signed-in account UUIDs | Guest events use only the installation ID. macOS retains Firebase. [Browser analytics](web_analytics.md) counts eligible Flutter page views and fixed actions on chessever.com only. Cloudflare Access protects legacy-app.chessever.com like UAT |
| Startup page and How to use | Events at the bare domain; direct links keep their destination | Automatic How to use opens in a background tab on the web; native desktop onboarding keeps its existing focus behavior |
| Events membership | Event lists, rounds and standings stay free. Recently finished boards stay free for three days, and older archived games require Premium in every edition. | Live and recently finished boards bypass event archive classification. Other event boards use canonical Past membership and broadcast dates. An event between two rounds (started, end date ahead, a further round scheduled) counts as running even while the Past list holds it, for games of the current edition only. Games in current events remain free where their source allows, and restored boards recheck access. In the browser a game found in Favorites follows the same rule: free while its event is on, Premium with Favorites' own offer once it is past. The native desktop app does not gate Favorites. |
| Guest sign-up | No anonymous accounts | Public browsing starts immediately. Only account actions and viewing limits prompt for login. |
| Phone rewarded features | Guests and signed-in web users can earn 10 minutes of eligible Premium access in the current tab | A pass opens Prep and Repertoire games without increasing free limits (1 Prep opponent on web vs 3 on mobile, 3 own sources, 4 combined Repertoire entries, 3 followed players, 3 cloud databases and 10 saved games total). Premium Collections require sign-in and a verified pass. Separate purchases are excluded. |
| Premium plans | Monthly and annual regional prices | The dialog shows the full annual charge, its monthly equivalent and savings compared with twelve monthly payments. The browser continues to the Premium page with the selected plan. Direct downloads use Stripe checkout. The Mac App Store edition uses store-supplied prices. |
| Collection analysis videos (Trello #1562) | Same | The author's video arrives as `videoUrl` with the entitled games response and travels on the board tab by collection game id (`collection_game_videos.dart`), through next/previous game and detached windows. It is hidden on sign-out, another account, or Premium loss (a purchase keeps it). No lookup is made for a collection game. A collection board has no public address, so a browser reload lands on `/analysis`; reopening the game from `/collections/<slug>` brings the video back |
| Paid collections (22.61.0, Trello #1457) | Same, Stripe Checkout | A collection sold on its own (`offer.mode` `paid` or `paid_discount`) shows its price and one action, "Buy for $X", in the Premium paywall's frame (`collection_purchase_dialog.dart`). The `collection-purchase` edge function creates the Checkout Session and builds the return URLs. Desktop opens Checkout in the system browser after the `checkout.stripe.com` host check, sends `return_to` `desktop` (release) or `desktop-dev`, polls `confirm` every 3 s for up to 3 min while the dialog is open, offers "I've paid, check again", and takes `<urlScheme>://billing/collection-success|collection-cancel`. The browser leaves for Checkout in the same tab (`lib/web/collection_checkout_page*.dart`) and comes back to `/collections/<slug>?purchase=success&session_id=...`; `web_boot.dart` reads and strips those keys before `WebUrlSync` starts, and the signed-in shell confirms them. Only the server's `confirm` answer unlocks or celebrates ("It's yours."). Every collections read sends `offers=stripe`; the Mac App Store edition sends `offers=mac_app_store`, never sees a paid collection and never shows a price or a buy action |
| Publishing collections (23.1.1, 23.1.2) | Same publisher surface | The browser shell runs the same `lib/desktop/` code: Library folder publishing (including the Author's channels field), and Collections' "My books" for accounts the console calls a publisher (`GET /api/superadmin/me`): create a draft book, edit details, cover and author photo, set the offer and PGN copy rules, edit the section tree, import a PGN file (browser file picker; `.gz` decoded in Dart, no `dart:io`), submit for review, unpublish, archive, restore, and read readers and sales (gamebase stats plus the `affiliate_collection_stats` RPC on the signed-in session). A reader account sees none of it. Live end-to-end verification still needs a publisher-granted E2E account: the configured E2E account holds no publisher role, so `/me` and create answer 403 and nothing is created |
| Sidebar number shortcuts | Same as desktop | Cmd/Ctrl+1 through 9, then 0 follow the visible primary routes; labels and bindings share `desktop_main_routes.dart` |
| Phone-sized browser | Touch layout on narrow screens and short landscape viewports | Home starts on Today. Browsing pages share a navigation bar. Individual games use the space for board controls. See the phone sections below for gesture and history behavior. |

## Events directory (23.6.70)

Desktop and both browser layouts open Major Events on Current. Past and
Upcoming are separate lists. All Events uses the same periods. Chess.com opens its existing archive. Upcoming groups events by start month and Past by finish month, both in UTC.
Each has an optional month and year selector. Current has no calendar
and includes events between rounds. Shared links with an exact date still
open that day and provide a way to clear the filter.
Only a confirmed active broadcast receives a Live badge.

Deploy the website's opt-in `/api/events/directory?view=timeline` endpoint
before the app. It splits and orders results before pagination. The public
website and older clients retain their existing combined response. While an
old response is cached the app separates the returned cards using dates.
Major Events includes the published festival pages. Old hub directory links
open Major Events. All Events uses the existing FIDE address and requests
`include=broadcasts` on the timeline to add the full calendar to that same
broadcast list. Deploy this endpoint before the new client. The endpoint sends
current broadcasts together and pages calendar-only entries separately.
Current starts with Live first on both layouts. Devices regroup round times
by local midnight into Live now, Playing later today, Playing tomorrow and
Between rounds. Turning Live first off restores starred events, pins,
cached favorite-player counts and rating rules. The phone directory uses the Home tab strip,
edge-safe swipes and local event search. The website's SEO pages and
existing access checks are unchanged.

## Phone navigation

The Home, Events, Botvinnik and Menu controls also appear when a visitor
lands directly on a browsing page, including a country ranking or a player
profile. Jump to players scrolls past the country summary. Opening a player
keeps the list mounted so that Back can restore the selected ranking and
scroll position. The phone bar stays out of the way on a board, during
active play, while typing and while chat is open. Home keeps its own
scrolling bar.

The sign-in screen has separate visitor controls. They open public pages
for Home, Events and Botvinnik, keeping the web app's sign-in requirement
intact. No temporary account is created. The public site's pages and the
Flutter web app are still served separately.

## Phone games

Tap the title to browse the round, then tap a board to open it. Tap
the current board or outside the picker to close it. Moving a piece
takes two taps. A horizontal swipe over the board brings the adjacent
game alongside it. A partial round shows a placeholder when the next
pairing is uncertain. Each thumbnail waits for its own access decision
before showing the position. The normal game-opening check still applies.
Pinches and starts within 24 logical pixels of either edge are reserved
for the browser.

In portrait the engine lines and notation share the area below the
board. On short screens the board shrinks within limits and the page
can scroll. In landscape the moves sit beside the board. Swipe the
notation or tap the book to open Explorer. Report and Like follow the
last move inside the scrolling notation when available. The game bar
also controls analysis, video or board orientation and move navigation.
Hold a move arrow to jump to the beginning or end.

A move or change of orientation updates the current game URL in place.
Switching games adds a browser history entry. Use browser Back and
Forward to revisit games, or tap the header arrow to return to the
preceding workspace. Wide windows keep their per-position history.
The event menu can reopen the last viewed game when it is still in
the event list. This shortcut only retains game and tournament IDs in
memory for the 16 most recently visited tournaments.

## Phone Home

In a browser under 700 logical pixels wide, or under 1000 wide and 500
high, Home opens on Today between My Space and Discovery. Tap a heading
or swipe the content to switch pages. Horizontal lists handle their own
drags. Tap Today again to scroll to the top. Favorites and Countrymen sit
above the broadcasts on Today. Today shows up to four games per broadcast
in the same view as Event → Games. Opening a preview keeps the full round
available in the game picker. Search floats above the dock across all three pages. On Today,
Live first floats above Search when events are live or the setting is on.
Scrolling down hides the buttons with the dock. In short landscape windows
the buttons fit beside the dock. The three tab headings stay pinned as the
list scrolls. The Home menu contains Filters and game view.

The floating bar opens Home, the web Events directory, Botvinnik when
enabled, and Menu. The three-line menu icon changes to the avatar for a
signed-in, non-anonymous account. Both open Play, Watch and Chess Creators.
Discovery → Tournaments opens the broadcast date browser. My Space and
Discovery use existing workspace tabs. Feed and Stories are omitted.
The signed-out feed is interactive. Its public request omits page filters. On return from sign-in,
the browser restores supported event filters, competition and round.

## Phone game previews

Use Game view in the Home menu or the board button on Games to cycle
through the two-column grid, single boards and compact pairings. Both
screens use the same saved mode. A board has a single player line above
and below it. Compact pairings show the last move between the clocks.
On phones, the initial board palette for previews is Grey. On larger
screens it remains Blue. An explicit palette, including Blue, takes
precedence on both. Older saved settings keep their stored palette.

## Phone events

On desktop and phone, opening a broadcast from Home reuses the Home cover.
Once the primary tour and group match, About can show broadcast details.
The round list enables the schedule and the Players or Standings tab.
These controls work while the website resolves the event address and loads
editorial content. A selection made during that time follows the confirmed
tour. Redirects to a different tour use the destination's own selections.

Event pages and direct broadcast links use the Home breakpoint. The first
three headings are About, Games and Players when available. Players becomes
Standings once the broadcast starts, keeping the same `/events/<slug>/players`
address. A recorded move keeps Standings available between rounds. Tap a heading
or drag the page to move the content and tab strip together. A canceled swipe keeps the
current URL and selection. Horizontal lists and tables keep
their own gestures. The event swipe ignores multi-touch and drags that
start within 24 logical pixels of either edge. Tap the title to choose
between competitions when available. The header Back button returns to
the screen before this event, skipping changes of section and round.
It falls back to Home for a direct visit. Browser Back and Forward still
step through individual sections.

Standings opens as a vertical list with rank and points visible. The
floating search filters players or teams while keeping the original ranks.
Swipe across a row to change tabs or tap it to open a scorecard. Detailed
table in the event menu restores the wider view with round results and
tiebreaks. Horizontal drags there scroll the table.

Player search, rankings, Favorites and Countrymen open full profiles.
An event's Players, Standings and game names open performance cards scoped
to that tournament section. Standings use the displayed section even when
the parent festival has several draws. Board headers use the game's section
when opened from Home or Countrymen too. Published rosters use the verified FIDE link
and fall back to the profile for upcoming events or unavailable results.
The compact card puts the summary and round results in one scroll view
with Back and a link to the profile. In profile Overview, a recent
tournament opens its matching broadcast. Only View all opens the Events
section. Unmatched archive rows stay informational.

Games opens the linked round first, otherwise the live round when one
exists. Other rounds can be expanded without leaving the page. The view
button cycles between a two-column board grid, larger boards and compact
pairings. Search and Live first float over the list. The event menu
includes the round and finished-game controls. Returning to Games in
the same workspace restores the user's round choices and list position.
Opening a board uses the existing event game list and access rules.

## Events before they start (23.19.11)

Desktop and both browser layouts share `lib/desktop/events/event_before_start.dart`.
Until an event's first round (and one hour past it, for late pairings) About
opens with a countdown and the event's star, Games shows the same with the days
of play, and Schedule lists those days above any program the organizer
published. Groups with different days get a switch (Open, Women). Times use the
reader's time zone. Only an event the catalog calls upcoming, or a Games page
without a game, reads the rounds; pages of live and past events ask for nothing
new. `event_schedule.dart` follows the phone app's file of the same name.
When two categories would read the same ("Women" in Rapid and in Blitz), the
pickers use their whole names (`distinctCategoryLabels`).

Open gap: a star made in a browser alerts through the phone app only. Browsers
have no notifications of their own, and the page says so.

## Packages weighed (pub.dev, 2026-10-28)

| Package | In use | Latest | Decision |
|---|---|---|---|
| `web` | 1.1.1 | 1.1.2 | Used for every browser API above; patch update optional |
| `desktop_drop` | 0.6.1 | 0.9.2 (2026-10-20) | Stay. 0.9 fixes drops that carry no filesystem entry on the web, but rewrites the drop API (`onDrop`, `DropFileItem`, `cross_file` 0.4) across six files and every desktop platform; migrate together with a desktop test pass |
| `file_picker` | 8.3.7 | 13.3.0 (2026-10-26) | Stay. Picking with `withData` works on the web. Chess import uses the File System Access API or a browser file input, with `webkitdirectory` for folders |
| `sqlite3` | 3.8.0 (vendored `web/sqlite/sqlite3-3.8.0.wasm`, loaded by `lib/web/shims/local_sqlite_web.dart`) | 3.8.0 (2026-10-23) | Upgraded when `resqlite` was removed; now the local database driver on desktop and web. The vendored Wasm must match the package version exactly (a mismatch is a LinkError at load); upgrade both together, `test/web/local_sqlite_wasm_version_test.dart` checks it. `sqlite3-3.3.3.wasm` stays for one deploy so tabs opened before the 3.8.0 deploy can still load; delete it in the next web release |
| `flutter_onnxruntime` | 1.6.4 | 1.9.0 (2026-10-06) | Not used on the web: its web plugin passes Dart objects to JavaScript, which fails in a Wasm build; Maia uses its own bindings |
| `stockfish` | 1.8.1 | 1.8.1 | Native only; the web build swaps in the Worker shim |
| `pasteboard` | 0.5.0 | 0.6.0 (2026-10-22) | Not needed on the web; images go through `ClipboardItem` |
| `share_plus` | 10.1.4 | 13.3.1 (2026-10-01) | Works on the web as is |
| `file_system_access_api` | not used | 2.0.0 (2024-01-19) | Unmaintained; the API is called through `web` instead (in-place editing above) |

## Still open

- Direct Events links now stream public directory listings, event headings,
  section links and editorial entries as HTML while Flutter starts. The
  event header uses one Players or Standings tab. The initial HTML uses
  the catalog status and includes scores when available. Flutter also
  checks live broadcasts and move history. Published rosters and results
  remain linked as separate records. Direct Results pages
  include rank and points, and schedule rows link to available rounds.
  Before moving the public event pages to the web app, verify canonical
  metadata, structured data and sitemap parity, plus mobile crawling of
  live standings and individual round results.
- The compact browser presents one board at a time. Open boards remain
  available under Menu. Several boards on one screen need the wide layout.
- The phone layouts have Chrome Wasm widget coverage. A signed-in release
  check on physical iOS Safari and Android Chrome is still pending. Check
  edge swipes with browser controls visible and collapsed. Touch layouts
  request horizontal overscroll containment, but the OS or browser can
  reserve edge gestures. All three pages remain reachable by tapping.
- Firefox and real Safari have not been driven: Playwright's Firefox cannot
  start from the agent sandbox here, and Safari needs a visible window.
  WebKit showed event covers black (`texImage2D: the ImageBitmap has been
  detached`), unconfirmed in Safari.
- Leela in the browser would need an ONNX-converted network and a search
  written in Dart.
- News and its articles are readable without a session at the website's
  `/news` paths. Reports remains a signed-in workspace tab. Auxiliary News
  on the public domain is still served by the website Worker.

## Service dependencies for the ticket fixes

Deploy the matching services before releasing the updated browser client:

- Gamebase must accept the book catalog sorts `lastGameAdded` and `publishedAt`
  and return nullable `lastGameAddedAt` in collection summaries. The default
  catalog order is the latest game addition first. This date comes from the
  creation time of games currently in the collection, independently of cover,
  metadata or game edits. Apply the additive `collection_game_added_idx`
  migration to keep those reads indexed. Older services reject the new sorts.
- The feedback relay (`apps/feedback` in `chessever_cloudflare`) must be deployed
  with support for the exact `https://app.chessever.com` origin,
  answer its POST preflight, and include CORS headers on error responses as well
  as successful deliveries. Native clients continue to omit Origin. Provider
  calls use `redirect: "manual"` and reject redirect responses; the deployed
  Workers runtime rejects `redirect: "error"` before sending.
- chessever.com's `/embed/video` page (`VideoEmbedFrame` in
  `chessever_web_frontend`) must list `app.chessever.com` as a Twitch
  `parent`. Twitch refuses to play when any framing ancestor is missing from
  that list; YouTube and Kick streams play without it.
- Botvinnik's chat service must recognize the browser client's
  `desktop-shell-v1` capability as the app at app.chessever.com, distinct from
  the public website. Its help lookup can select an explicitly requested phone,
  tablet, desktop, browser app or website without changing the request's account
  or device identity. AI-sharing consent remains per account in each browser.

## Browser URL contract

The Flutter shell uses the same paths as chessever.com wherever the two sites
have the same destination. `app.` changes the renderer, not the game, player,
event, collection or calendar identity. Flutter's Navigator URL reporting stays
disabled. `WebUrlSync` owns workspace browser history.

| Surface | Path |
| --- | --- |
| Home discovery feed | `/home?tab=current`, `for-you`, `past`, `search` |
| Events directory | `/events[?filter=all|fide&status=past&q=…&date=YYYY-MM-DD&page=…]` |
| Event and event sections | `/events/<slug>[/about|games|players|results|schedule|news]` with `edition`, `tour`, and Games coverage `round`, `tab`, `combined` query parameters |
| Legacy broadcast details | `/broadcast/<slug>/<id>[/round/<roundId>]` resolves to Events when the website catalog recognizes it |
| Game and move cursor | `/games/<id>[?ply=<half-move>&flip=1]` |
| Public position search | `/games/search?fen=<FEN>[&referral=<code>]` opens a board and paged exact matches. With a partner's `referral` the picked game opens free, like a direct game link; without one a Premium game asks for Premium. The bare URL and collection filters still route to Smart Games. |
| Standalone position or variation | `/analysis?fen=<FEN>[&flip=1]` |
| Player profile sections | `/player/<slug>/<identity>[/overview|about|games|events|news]` |
| Historical player About | `/player/<slug>/<historical-identity>` |
| Event player and team scorecards | `/broadcast/<slug>/<id>/player/<fideId>`, `/team/<teamName>` |
| Legacy event indexes | The web Worker redirects `/broadcast` to Major Events, `/broadcast/hubs` to Event Hub, and `/calendar` to Full FIDE Calendar before serving the Flutter app. All three use `/events` |
| Legacy calendar details | `/calendar/<slug>/fide-<id>` or `/calendar/<slug>/date-YYYY-MM-DD` opens the matching unified Events page |
| News | `/news`, `/news/<id>/<slug>`, `/news/partners/<source>/<id>/<slug>` |
| Published collection | `/collections/<slug>` |
| Database | `/databases/<folderId>`, `/databases/twic` |
| Likes | `/app/likes` (About), `/app/likes/<period>[?date=YYYY-MM-DD&view=players]` |
| Repertoire | `/app/repertoire` (saved openings and positions, recent matching games) |
| Miniatures (native desktop only) | `/app/miniatures/...` and `/games/search?collection=miniatures` land on Home (`/home`); Miniatures has no web tile, route or site link |
| Head to Head | `/head-to-head`, and `/head-to-head/<player>-vs-<player>` for each famous matchup; `/app/head-to-head`, the phone's `/app/versus` and the old Countries addresses lead there |
| Settings | `/app/settings`, `/app/settings/board` (the phone's Settings links). `/broadcast/settings[?section=board]` and `/settings` redirect there |
| Marketing pages | `/followchess-alternative`, `/apps`, `/chessbase-alternative` |
| Rankings | `/rankings`, `/chess-players`, `/chess-players/<category>`, `/chess-players/countries`, `/chess-players/country/<federation>` |
| Watch, Creators, Learn, Chess.com Events, Premium | `/watch`, `/watch/creators`, `/learn`, `/events/chesscom`, `/premium` |
| Watch playback | `/watch/<group\|tour\|round>/<scopeId>/<streamId>` |
| Give Premium | `/gift` |
| Play, Inbox, account, help | `/play`, `/app/inbox`, `/account`, `/how-to-use` |

App-only surfaces keep explicit addresses too: Library (`/databases`), Prepare
(`/players`, one player at `/players/<fideId>-<name>`), Favorites (`/favorites`), Countrymen (`/countrymen`), smart game
collections (`/games/search?collection=<kind>`) and position editor (`/analysis?editor=1`). Local device
file paths and private PGNs never enter URLs.

`desktopWebBasePath` exhaustively covers every `TabKind`. New surfaces cannot
silently inherit `/`. Reserved list/tool words are dispatched before legacy
id-based deep links, so `settings` and `search` cannot become event/game ids.

The Events directory, event details, and legacy resolver read public data from the website’s `/api/events/` endpoints. Publish those endpoints before releasing a Flutter client that uses them. Game access is evaluated by the existing broadcast workspace.

On desktop and web, selecting a live card in Current starts the event detail
request and loads group membership in parallel. The timeline can supply an
optional `openingTourId` for an unambiguous broadcast and `openingGroupSize`
for a verified multi-section group. Without a size, only a single tour
qualifies. On a bare event link from that card, the app accepts the selection
only when the page's `renderedAt` timestamp is at most 60 seconds old and the
group size, tour ID, slug and group agree with the local membership lookup.
Duplicate or mirrored sections disqualify the group. The section at the event
address wins even when another section has a higher average rating.
That lets the games load alongside the group
details and lets visitors use the board while the event description loads.
The initial address stays unchanged until the catalog selects the final
section or the visitor navigates. A different selection replaces the
provisional one. Selecting a known round on an already visible board keeps
the board mounted while the new address gets its own detail response.

Entries without a verified selection and stale or conflicting entries keep the
catalog-first selection. The app can still prepare group metadata and rounds.
Direct links, selected editions and Home use their existing selection rules.

The public first page of Major Events / Current can be reused at the edge
for ten seconds. Direct browser visits reuse the matching streamed directory
once. If its delivery stalls for 1.5 seconds after Flutter asks for the list,
the browser also starts a separate request. Keep the original server time.
While Current is visible, refresh pages with verified selections at about
45 seconds of age. Preserve the rows and scroll position while reading
further down the list. On tap, use fresh data only for the same event,
edition and group. A hidden directory resumes refresh when visible again.
Auto-pinning loads sibling games only for eligible knockout stages.

When the initial response selects Games, the pane keeps that response through
the automatic URL change to Games. A different event, edition, tour, round or
section still has its own request. The timing tests in
`test/desktop/desktop_events_test.dart` use simulated delays and compare
the first painted card with the first tappable board. See
[browser analytics](web_analytics.md) for the production measurements.

On chessever.com these requests go straight to the website binding. The
`event-api` entry in `Server-Timing` measures time to upstream headers and
preserves the website’s cache status. Both clients retry a transient detail
failure once after 400 ms. If the first request is still pending after 12 seconds,
they start the second then and let the original finish. Both share a 48-second
deadline. Leaving cancels pending work after a short swipe handoff. Exact About
and Schedule responses stay available for quick returns for 30 seconds
(10 seconds during live play). A refresh failure keeps visible details and
boards in place with a retry action. A missing event still shows as missing.

One user action gets one browser entry, even when opening its tab and attaching
its arguments update different providers. Entries retain exact per-tab identities
and view state, not just tab ids. Back/Forward restores the board session as well
as its route; a closed tab reopens from its address. Native tab navigation and the
shell's global search shortcuts remain in their existing owners.

Tests: `flutter test test/desktop/desktop_web_location_test.dart
 test/desktop/desktop_tabs_test.dart test/desktop/desktop_deep_link_router_test.dart
 test/desktop/desktop_deep_link_incoming_test.dart`.


## Public-domain cutover

`scripts/deploy_web.sh` publishes one release to both Workers using
`wrangler.web.jsonc` and `wrangler.web.apex.jsonc`. Use
`WEB_DEPLOY_TARGET=app` or `WEB_DEPLOY_TARGET=apex` for a single host. The
apex route serves Flutter at the original public paths, including Watch
About and playback, creator language pages, Learn, the Chess.com Events
archive and detail pages, Premium, Give Premium, the News feed and articles,
and the migrated marketing and legal pages. The public landing pages include
`/desktop`, `/mobile`, `/download`, `/download/app`,
`/fide-chess-player-profiles`, `/use-cases/chess-opening-training`,
`/use-cases/game-analysis`, `/mcp/setup`, and `/tui`.
Collection authors have one canonical address at
`/app/collection-authors/<account-or-credit>:<32 lowercase hex digits>`.
The apex Worker reads published profiles and book links using the same
anonymous catalog as Flutter. CI supplies `CATALOG_SUPABASE_URL` and
`CATALOG_ANON_KEY` from the public web settings. For a first manual apex
deployment, export those two public client settings. Later manual deployments
retain existing variables when both are omitted. Miniatures links still
open Home on the web and remain excluded from indexing.

Legacy Chess.com `series` and `view` selectors redirect to the corresponding
archive path with year and search filters preserved.

The Worker handles the site's legacy routes for migrated destinations before
serving Flutter. Examples include `/watch-live-chess`, `/watch/streamers`
and its language routes, `/pricing`, `/chess-memorial`, earlier ranking
categories, event and calendar aliases, old mobile share links and
`/webapp/*`. Calendar and broadcast links use the bound website's Events
resolver to identify the destination when a catalog lookup is required.

Keep the `chessever-web` Worker deployed. The apex app Worker forwards
requests the app does not handle through its service binding. This preserves
site redirects and real 404s for unported routes, including Auxiliary News,
Discovery, gift receipts and claims, campaign and account checkout, sitemaps,
robots.txt, feeds, app association files, downloads and website APIs. The
Flutter shell still requires sign-in for protected workspaces. On direct
visits, the Worker streams public page previews for Home, Events, player
profiles, news, rankings, Watch, Chess.com archives, game links, and site
content. It uses public website responses without the visitor's session.
App workspaces render a route-specific, non-indexable shell. Game previews
show public summary information. Flutter loads boards and account data and
handles in-app navigation.

Only `chessever-app-apex` should claim `chessever.com/*`. Leave `www` and
Memorial on the website. For an initial cutover stage the apex Worker with
an empty routes array and reassign the existing zone route in place after
checking the OAuth allowlist and app release. To roll back, change that same
route back to `chessever-web` and pause dual-host deployments. Keep the
Current destination working for clients that cached the permanent redirect.
Verify both `/version.json` responses, Home, Current, an event, a player,
Discovery, Account and `/sitemap.xml` after a release.

## Local preview of an existing web build

Use the app Worker or run `python3 scripts/preview_web.py` to preview
`build/web` on localhost. A static file server cannot answer the app’s
same-origin API relays. The preview server forwards Events and Rankings to the
local website on port 3124. When that website build predates the Rankings API,
serve the current website checkout on a separate port and pass it as
`--rankings-port` (for example, `--rankings-port 3125`). The browser can keep
using the same localhost URL and session. Chess Creators can use the deployed
app relay if the local website cannot serve the directory.

To rebuild and refresh on save, start the preview in watch mode from the repo:

```sh
python3 scripts/preview_web.py build/web 3000 --watch
```

Watch mode serves an existing build while it compiles the current checkout on
startup. It uses the pinned Flutter SDK and `.env.web` (or the file set in
`WEB_PUBLIC_CONFIG`), then watches `lib/`, `web/`, `pubspec.yaml`, and the web
config for edits. The last good build stays available during compilation or
after a build error. When a build succeeds, tabs loaded from this preview refresh
at their current URL. This is a full page refresh, so in-memory UI state resets.
If dependencies change, run `scripts/with_flutter.sh flutter pub get` and save
again. Press Ctrl+C to stop the preview.
