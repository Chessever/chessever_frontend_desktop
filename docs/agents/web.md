# chessever.com: ownership, parity and deploy

There is one public website, https://chessever.com; the retired `app.chessever.com` 301-redirects there, so use chessever.com for links, tests and release checks. Keep phone `/app/...` links distinct.

## Which repo owns what

- This repo owns the front end: the apex Worker `chessever-app-apex` (`wrangler.web.apex.jsonc`) receives all of `chessever.com/*`, serves the Flutter app for the routes in `web_worker/public_routes.js`, and injects server-rendered HTML for crawlers (`web_worker/*_ssr.js`).
- `Chessever/chessever-web-frontend` owns the backend: the apex Worker forwards to its Next.js Worker `chessever-web` (`RANKINGS_SITE` binding) for all `/api/*`, `sitemap.xml`, `robots.txt`, embeds, unmigrated pages and SEO data. Pushing its `main` deploys to production, so trace a route before editing it.
- Website UI, pages and paywall screens go here; APIs, checkout, sitemap, SEO data and unmigrated pages go to the backend. Add the Flutter page or Worker handler here before removing a migrated route there, and keep this summary in sync with the backend repo's `AGENTS.md`.
- The web workflow also updates the compatibility Worker `chessever-app` (`wrangler.web.jsonc`); keep its access-protected legacy route intact.
- `broadcast.chessever.com` and `broadcasting.chessever.com` belong to `chessever-legacy-hosts`, which is deployed by hand: `npx wrangler@4 deploy -c wrangler.legacy-hosts.jsonc`.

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

## Shader preparation

The renderer stops for 50-120 ms the first time it meets a new kind of drawing, while the browser compiles a shader. Browsers keep compiled shaders until they update. So on the first visit per browser version, `web/shader-prep/worker.js` compiles the known ones (`web/shader-prep/list.json`) in a worker of its own while the app downloads. It draws nothing, and any failure leaves the site as it was without it. `chessever-shader-prep` in `web/index.html` decides who gets it: Chromium on an Apple silicon Mac with 8 cores and 8 GB, no Save-Data. Phones, Windows, Linux and Intel Macs are left out until someone measures there (the shaders differ per platform). Numbers: `docs/perf/web-engine-2026-12-22.md`.

- **Switch it off** without a build, live within about a minute: `printf off | npx wrangler@4 secret put SHADER_PREP -c wrangler.web.apex.jsonc`. Later deploys keep it off; check it after a Worker rollback. Visitors who are due ask for the list once a day while it is off. Back on: `npx wrangler@4 secret delete SHADER_PREP -c wrangler.web.apex.jsonc`. A login with several Cloudflare accounts also needs `CLOUDFLARE_ACCOUNT_ID` set to ChessEver's.
- **Game report preview:** while a report runs, Premium members see a rough evaluation graph after about a second (`lib/desktop/services/engine/game_report_preview.dart`), from the game's own `[%eval]` comments or a one-second depth 8 search in a worker of its own. Phones, tablets, Save-Data and computers under 4 cores or 4 GB get only the `[%eval]` graph. **Switch it off** without a build: `printf off | npx wrangler@4 secret put GAME_REPORT_PREVIEW -c wrangler.web.apex.jsonc`; back on with `secret delete`. Open pages keep their answer until they reload. The desktop apps have only the build flag `--dart-define=GAME_REPORT_PREVIEW=false`.
- **Lost clicks on Flutter 3.51:** Chrome on macOS often ends the pointer capture just before `pointerup`, and the engine then cancels the press (flutter/flutter#198698). The script `chessever-pointer-release` in `web/index.html` hides that event. Off switch: `KEEP_MOUSE_PRESSES`. Remove it when the web build's Flutter contains flutter/flutter#198860.
- **After a Flutter upgrade** the list no longer fits. `scripts/shader_prep.mjs` then leaves it out of the build and warns, and the site works without it. Once the upgraded site is live, record a new list on a Mac with the three commands at the top of `scripts/shader_list.mjs` and commit it. Also worth doing after a large visual change: a missing shader only costs its old pause.
