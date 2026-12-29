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

The live feed (Supabase Realtime) runs a minute and more late when thousands watch one round; the rows themselves are current. So the cards and the games rail also read their round from the apex Worker (`web_worker/live_round.js`): position, clocks and result of each game, no moves. `LiveRoundRows` asks once per round and page every 3 s while a game is played, not while hidden or when the round is over, and a data center reads the database about once in 2 s however many people watch.

With `LIVE_ROUND_SOURCE` set to `do` in `wrangler.web.apex.jsonc` the Worker asks the live stream for its snapshot first (`live.chessever.com/v1/round/<id>/snapshot`, kept 1 s, no database read) and goes to the database when the stream has none that is complete and fresh. For a minute after such a switch no game goes back behind what the stream has shown, neither in moves nor from a result to `*`. The default is `supabase`: then the stream is not asked and nothing it said before is used. It is a plain variable, so changing it takes a deploy, or an edit in the Cloudflare dashboard that the next deploy overwrites; `wrangler secret put` refuses a name that is a variable already. `LIVE_ROUND=off` below works at once in either mode.

- **For display only.** The rows are laid over the card (`withLiveRoundRow`) and never go into the shared base game: they have no moves, and an open board would take its own next row for a step back.
- **Switch it off** without a build: `printf off | npx wrangler@4 secret put LIVE_ROUND -c wrangler.web.apex.jsonc`. Open pages hear of it with their next question, live on the feed alone and ask again after 5 minutes. Back on: `npx wrangler@4 secret delete LIVE_ROUND -c wrangler.web.apex.jsonc`.

## The live stream (WebSocket)

Rounds our own broadcast server publishes also reach the page over one WebSocket per round (`lib/services/live_stream/`), on the website and in the desktop apps. It only adds speed: when it is switched off, not reachable or silent, everything goes on from `/api/live-round` and Realtime, and nothing on screen is cleared.

- `live_ws_client.dart` holds the socket, shared by every card, rail row and board of the round, and tells the server which games are on screen. `LiveRoundRows` puts its frames into the rows the cards show and asks `/api/live-round` only every 10 s meanwhile.
- `live_board_reducer.dart` alone decides what a report does to a game, for cards and boards. It is shared in meaning with the phone app and tested against `test/fixtures/live_durable_objects_v1_fixtures.json`, which both repos copy from the same contract: change neither alone.
- `live_board_follower.dart` follows a game for an open board. Ply and position always come from the board's broadcast notation. A legal next move that leads to the reported position is added at once; anything else reads the exact row, retried because the stream is ahead of the database.
- **Who gets it** is the server's answer at `live.chessever.com/v1/config` (switch, share, rounds allowed and denied), read again every minute by open pages.
- **Trying it out:** `?live_ws=1` takes part whatever the share, `?live_ws=shadow` connects and measures but shows nothing of it, `?live_ws=0` stays out. The choice lasts for the browser tab. With `1` or `shadow`, `chesseverLive()` in the browser console tells how long moves took (`paintAt-pubAt`, `recvAt-pubAt`, `doAt-pubAt`; p50 and p95 in milliseconds). The first two compare the reader's clock with the server's, so a wrong clock shifts them.

## The limit for ShapBot

One crawler, ShapBot, gets 10 pages or API answers a minute on chessever.com, then a 429 with `Retry-After: 60` (`web_worker/shapbot_limit.js`). It is known by its user agent and its network together; no other bot and no reader is counted. Cloudflare counts per location and roughly.

- **Switch it off** without a build, live within about a minute: `printf off | npx wrangler@4 secret put SHAPBOT -c wrangler.web.apex.jsonc`. Back on: `npx wrangler@4 secret delete SHAPBOT -c wrangler.web.apex.jsonc`.

## The opening pages

`/openings` and everything under it are documents of their own, not Flutter: `openings/` holds the source and its README, `openings/tools/release.mjs` builds them at the end of `scripts/build_web.sh`, and `openings/server/worker.mjs` answers for them in the apex Worker. `OPENINGS_ENABLED` in `wrangler.web.apex.jsonc` decides whether a build carries them.

- **Switch them off** without a build, live within about a minute: `printf off | npx wrangler@4 secret put OPENINGS -c wrangler.web.apex.jsonc`. Back on: `npx wrangler@4 secret delete OPENINGS -c wrangler.web.apex.jsonc`.
- `/opening` forwards to `/openings`, and so does the bare `/explorer`: the standalone Explorer screen is gone. The Explorer is a panel of the board.
- A game's ECO code and opening name link to `/openings/<ECO>?moves=<uci.uci...>` (`lib/desktop/services/opening_page_link.dart`). The Worker sends the reader to the last named opening the game reached. The store edition shows them as plain text, since it opens no website page.
- `web_worker/discovery.js` lists the guides in the sitemap instead of the 500 plain ECO addresses.

## Shader preparation

The renderer stops for 50-120 ms the first time it meets a new kind of drawing, while the browser compiles a shader. Browsers keep compiled shaders until they update. So on the first visit per browser version, `web/shader-prep/worker.js` compiles the known ones (`web/shader-prep/list.json`) in a worker of its own while the app downloads. It draws nothing, and any failure leaves the site as it was without it. `chessever-shader-prep` in `web/index.html` decides who gets it: Chromium on an Apple silicon Mac with 8 cores and 8 GB, no Save-Data. Phones, Windows, Linux and Intel Macs are left out until someone measures there (the shaders differ per platform). Numbers: `docs/perf/web-engine-2026-12-22.md`.

- **Switch it off** without a build, live within about a minute: `printf off | npx wrangler@4 secret put SHADER_PREP -c wrangler.web.apex.jsonc`. Later deploys keep it off; check it after a Worker rollback. Visitors who are due ask for the list once a day while it is off. Back on: `npx wrangler@4 secret delete SHADER_PREP -c wrangler.web.apex.jsonc`. A login with several Cloudflare accounts also needs `CLOUDFLARE_ACCOUNT_ID` set to ChessEver's.
- **Lost clicks on Flutter 3.51:** Chrome on macOS often ends the pointer capture just before `pointerup`, and the engine then cancels the press (flutter/flutter#198698). The script `chessever-pointer-release` in `web/index.html` hides that event. Off switch: `KEEP_MOUSE_PRESSES`. Remove it when the web build's Flutter contains flutter/flutter#198860.
- **After a Flutter upgrade** the list no longer fits. `scripts/shader_prep.mjs` then leaves it out of the build and warns, and the site works without it. Once the upgraded site is live, record a new list on a Mac with the three commands at the top of `scripts/shader_list.mjs` and commit it. Also worth doing after a large visual change: a missing shader only costs its old pause.
