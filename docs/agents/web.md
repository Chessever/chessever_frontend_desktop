# chessever.com: ownership, parity and deploy

There is one public website, https://chessever.com; the retired `app.chessever.com` 301-redirects there, so use chessever.com for links, tests and release checks. Keep phone `/app/...` links distinct.

## Which repo owns what

- This repo owns the front end: the apex Worker `chessever-app-apex` (`wrangler.web.apex.jsonc`) receives all of `chessever.com/*`, serves the Flutter app for the routes in `web_worker/public_routes.js`, and injects server-rendered HTML for crawlers (`web_worker/*_ssr.js`).
- `Chessever/chessever-web-frontend` owns the backend: the apex Worker forwards to its Next.js Worker `chessever-web` (`RANKINGS_SITE` binding) for all `/api/*`, `sitemap.xml`, `robots.txt`, embeds, unmigrated pages and SEO data. Pushing its `main` deploys to production, so trace a route before editing it.
- The backend supplies the dynamic sitemap inventory and crawler policy. The apex Worker (`web_worker/discovery.js`) filters and canonicalizes page locations, adds the fixed public app routes, allows the HTML download landing page, and advertises the anonymous catalog's `/author-sitemap.xml` when configured. Keep per-record availability and suppression checks in the backend. A new fixed route should resolve through the same public document parser for both discovery and the page response.
- Website UI, pages and paywall screens go here; APIs, checkout, sitemap, SEO data and unmigrated pages go to the backend. Add the Flutter page or Worker handler here before removing a migrated route there, and keep this summary in sync with the backend repo's `AGENTS.md`.
- The web workflow also updates the compatibility Worker `chessever-app` (`wrangler.web.jsonc`); keep its access-protected legacy route intact.
- `broadcast.chessever.com` and `broadcasting.chessever.com` belong to `chessever-legacy-hosts`, which is deployed by hand: `npx wrangler@4 deploy -c wrangler.legacy-hosts.jsonc`.
- Old addresses of an event whose sections were merged, renamed or deleted: `web_worker/moved_sections.js`. A deleted section's addresses move only once `/api/events/resolve` answers 404 for it, so the table can go live before the data changes. The apps open such links themselves and do not use it.

## Parity

- Every desktop feature, fix or auth change updates the browser path in the same change; browser mechanisms (OAuth redirect with PKCE, IndexedDB, downloads) may differ if the user keeps the capability.
- Build same-origin paths with `lib/web/web_mount.dart`.
- Record real gaps, with cause and follow-up, in `docs/web_build_feature_parity.md` rather than silently disabling a feature.

## Deploy

- Publish the web build alongside authorized desktop releases from the same revision and `pubspec.yaml` version; a desktop push alone does not update chessever.com.
- Deploy only through the manual Web deploy workflow (`web-deploy.yml`, from `main`), never from an older worktree's `build/web`.
- After deploying, check the active Worker and the served `/version.json` against the intended version and build, and say so if verification is incomplete.
- `wrangler deploy` is not instant: for up to about a minute (sometimes longer) some Cloudflare servers still run the previous Worker version, so a new page can get a 404 for its new `main.dart.<hash>.wasm`, and an old page for its old one. `retryBoot` in `web/flutter_bootstrap.js` covers both: it waits until the files download, then reloads, at most twice.
- A browser tab that was hidden for 10 minutes moves to a waiting build by itself at the reader's next page change (`lib/web/web_auto_update.dart`), once per version and only when nothing on the page would be lost or look different. A new kind of page that holds work (a draft, a player, a purchase) is safe by default: it blocks the reload until it is added to the allowlist there. The Update button uses the same checks but asks first; it shows once the running build is 24 hours old, or at once for tabs older than the version in `scripts/web_important_version`. Wrap a new action that looks something up before it writes in `UnfinishedWork.track` (`lib/utils/unfinished_work.dart`), or a reload can cut it off.

## The globe on the Events page

`assets/events_globe/` is built; its source is not public. It lives in the private repo `Chessever/chessever-world`, folder `events-globe/`, whose `build.mjs` writes this folder. Nothing of it loads before somebody presses the globe: the website gets it from `scripts/build_web.sh` under `events-globe/<hash>/`, outside the asset, preload and service worker lists, and the desktop apps carry it as an asset. Keep it so. `view=globe` is its address on `/events`.

- **Switch it off** without a build, on the website and in installed desktop apps, within about a minute: `printf off | npx wrangler@4 secret put EVENTS_GLOBE -c wrangler.web.apex.jsonc`. The Worker then says `"globe": false` in the Events list the apps read anyway, and the button goes. Back on: `npx wrangler@4 secret delete EVENTS_GLOBE -c wrangler.web.apex.jsonc`.
- Places come from the events' free text by rules that prefer no place to a wrong one. Only towns become dots: an event whose town nobody names, such as a league played all over a country, stands under "Without a city" in the legend. A new text is matched in the reader's browser; a wrong one is corrected in `events-globe/known.json`.

## Cards during a round (`/api/live-round/<round id>`)

The live feed (Supabase Realtime) runs a minute and more late when thousands watch one round; the rows themselves are current. So the cards and the games rail also read their round from the apex Worker (`web_worker/live_round.js`): position, clocks and result of each game, no moves. `LiveRoundRows` asks once per round and page every 3 s while a game is played, not while hidden or when the round is over, and a data center reads the database about once in 2 s however many people watch. On a cold cache all who ask wait for one read.

- **`at` orders the answers.** It is when the server read the rows. A reader leaves out an older answer, and believes that a move, a position or a game was withdrawn only after two different reads. The phone has the same class.
- **The games rail asks less for it.** While this reading says that the round's games, starts and results are unchanged, the rail skips two of three of its own refreshes (`event_rail_games.dart`).
- **For display only.** The rows are laid over the card (`withLiveRoundRow`) and never go into the shared base game: they have no moves, and an open board would take its own next row for a step back.
- **Switch it off** without a build: `printf off | npx wrangler@4 secret put LIVE_ROUND -c wrangler.web.apex.jsonc`. Open pages hear of it with their next question, live on the feed alone and ask again after 5 minutes. Back on: `npx wrangler@4 secret delete LIVE_ROUND -c wrangler.web.apex.jsonc`.

## Sections added to an open event (`/api/event-tours?group=<id>`)

An event can gain a section while people watch it (a knockout after the Swiss). Open pages find it by asking the apex Worker (`web_worker/event_tours.js`) for the event's section ids, about 200 bytes, and then only for the rows they lack: one row can be 250 KB of players and standings. A data center reads the database about once in 15 s for each event, however many people watch.

- **No live channel on `tours`.** Supabase checks every change against every subscriber, and standings rewrite those rows during play.
- **When a page asks:** when its Section list opens (at most every 30 s), when it comes back on screen and 2-8 s after an unknown section goes live (at most every 60 s), and every 3 minutes. Never while hidden, and never once the last round began over a day ago (`event_sections_watch.dart`).
- A look only adds or drops sections (`refreshTourDetails`). The chosen section, round and board stay, and a failed look changes nothing. A section is dropped only when two answers in a row miss it, because one can come from an older cache.
- The app asks the database directly only when the address does not exist. A 5xx means the edge could not read it, so nobody else tries.
- **Switch it off** without a build: `printf off | npx wrangler@4 secret put EVENT_TOURS -c wrangler.web.apex.jsonc`. Back on: `npx wrangler@4 secret delete EVENT_TOURS -c wrangler.web.apex.jsonc`.

## The limit for ShapBot

One crawler, ShapBot, gets 10 pages or API answers a minute on chessever.com, then a 429 with `Retry-After: 60` (`web_worker/shapbot_limit.js`). It is known by its user agent and its network together; no other bot and no reader is counted. Cloudflare counts per location and roughly.

- **Switch it off** without a build, live within about a minute: `printf off | npx wrangler@4 secret put SHAPBOT -c wrangler.web.apex.jsonc`. Back on: `npx wrangler@4 secret delete SHAPBOT -c wrangler.web.apex.jsonc`.

## The opening pages

`/openings` and everything under it are documents of their own, not Flutter: `openings/` holds the source and its README, `openings/tools/release.mjs` builds them at the end of `scripts/build_web.sh`, and `openings/server/worker.mjs` answers for them in the apex Worker. `OPENINGS_ENABLED` in `wrangler.web.apex.jsonc` decides whether a build carries them.

- **Switch them off** without a build, live within about a minute: `printf off | npx wrangler@4 secret put OPENINGS -c wrangler.web.apex.jsonc`. Back on: `npx wrangler@4 secret delete OPENINGS -c wrangler.web.apex.jsonc`.
- `/opening` forwards to `/openings`, and so does the bare `/explorer`: the standalone Explorer screen is gone. The Explorer is a panel of the board.
- A game's ECO code and opening name link to `/openings/<ECO>?moves=<uci.uci...>` (`lib/desktop/services/opening_page_link.dart`). The Worker sends the reader to the last named opening the game reached. The store edition shows them as plain text, since it opens no website page.
- `web_worker/discovery.js` lists the guides in the sitemap instead of the 500 plain ECO addresses.

## Head to Head

`/head-to-head` and one page for each famous matchup (`/head-to-head/magnus-carlsen-vs-hikaru-nakamura`) are public and in the sitemap. `web_worker/head_to_head.js` gives search engines the score and the ten latest games, which the app shows everyone on the same addresses; keep it so, or Google reads what a visitor cannot.

- **The list is in two files**, `web_worker/head_to_head.json` and `lib/desktop/head_to_head/featured_matchups.dart`; a test compares them. Taking a matchup off makes its score Premium and its address a 404.
- The Worker counts as the app does (`versus_models.dart`, `online_play.dart`). Both are tested on the same archive of games: change one, change the other.
- The score is read anonymously from the games archive, at most every three hours per data center. Without an answer the last one stands for a week; with none a crawler gets a 503 and comes back.

## The first screen on phones

A phone downloads about 7 MB before the app can draw, 10-15 s on an ordinary connection. So `web_worker/phone_screen.js` puts the top of the page in its document as plain HTML, laid out like the app's own phone screen: home, the events list, an event, a player, a player in an event, a country, rankings, news, a story and a game. The app replaces it when it has drawn (`chessever-arrival-ready`). Crawlers and computers do not get it.

- **Switch it off** without a build, live within about a minute: `printf off | npx wrangler@4 secret put PHONE_SCREEN -c wrangler.web.apex.jsonc`. Back on: `npx wrangler@4 secret delete PHONE_SCREEN -c wrangler.web.apex.jsonc`.
- Public data only: the anonymous database key (`broadcastRows` in `board_ssr.js`), the event API and the country's rows. No cookies, nothing of the visitor. A read that fails, or takes over 4 s, leaves the spinner.
- What the edge holds goes out with the document, compressed. Anything else follows the loader in the stream, so the app's download never waits for it.
- When a phone screen of the app changes its top, change it here too. Look at both: they should lie on top of each other.

## Shader preparation

The renderer stops for 50-120 ms the first time it meets a new kind of drawing, while the browser compiles a shader. Browsers keep compiled shaders until they update. So on the first visit per browser version, `web/shader-prep/worker.js` compiles the known ones (`web/shader-prep/list.json`) in a worker of its own while the app downloads. It draws nothing, and any failure leaves the site as it was without it. `chessever-shader-prep` in `web/index.html` decides who gets it: Chromium on an Apple silicon Mac with 8 cores and 8 GB, no Save-Data. Phones, Windows, Linux and Intel Macs are left out until someone measures there (the shaders differ per platform). Numbers: `docs/perf/web-engine-2026-12-22.md`.

- **Switch it off** without a build, live within about a minute: `printf off | npx wrangler@4 secret put SHADER_PREP -c wrangler.web.apex.jsonc`. Later deploys keep it off; check it after a Worker rollback. Visitors who are due ask for the list once a day while it is off. Back on: `npx wrangler@4 secret delete SHADER_PREP -c wrangler.web.apex.jsonc`. A login with several Cloudflare accounts also needs `CLOUDFLARE_ACCOUNT_ID` set to ChessEver's.
- **Lost clicks on Flutter 3.51:** Chrome on macOS often ends the pointer capture just before `pointerup`, and the engine then cancels the press (flutter/flutter#198698). The script `chessever-pointer-release` in `web/index.html` hides that event. Off switch: `KEEP_MOUSE_PRESSES`. Remove it when the web build's Flutter contains flutter/flutter#198860.
- **After a Flutter upgrade** the list no longer fits. `scripts/shader_prep.mjs` then leaves it out of the build and warns, and the site works without it. Once the upgraded site is live, record a new list on a Mac with the three commands at the top of `scripts/shader_list.mjs` and commit it. Also worth doing after a large visual change: a missing shader only costs its old pause.
