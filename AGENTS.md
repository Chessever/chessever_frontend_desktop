# AGENTS.md — chessever_frontend_desktop

> **Single source of truth for every coding agent.** `CLAUDE.md` is just
> `@AGENTS.md` (Claude Code import); Codex, Cursor, Kiro and opencode read this
> file directly. It merges the former `CLAUDE.md` (**Part I — project
> contract**, the *what* and *why*) and the former `AGENTS.md` (**Part II —
> working agreements**, the *how*). Both keep their original section numbers,
> so a citation `CLAUDE.md §N` in code comments, scripts or tests means
> **Part I §N**, and `AGENTS.md §N` means **Part II §N**. Long reference
> sections live in `docs/agents/`, stubbed below under their original headings
> with the path — read the file before you work in that area; it is just as
> binding.

> **This repository ships the public website at chessever.com.** The same
> `lib/desktop/` shell runs in the browser as Wasm (`lib/web/web_main.dart`),
> and the goal is full feature parity with the desktop app. Every feature and
> fix is adapted to the browser in the same change, through browser
> implementations of the platform mechanism, never by hiding it behind
> `kIsWeb`. Rules, deploy steps and gap tracking: "Web port parity and
> synchronized updates" in Part I, and `docs/web_build_feature_parity.md`.

### chessever.com: which repo owns what (since the 2026-12-14/15 cutover)

**ChessEver has one public website, https://chessever.com.** The former
WebApp is now the site. Use that address for links, tests and release checks.
The retired `app.chessever.com` redirects there with HTTP 301, preserving the
path and query. Legacy `/webapp/...` links redirect to canonical routes.
Keep phone `/app/...` links distinct.

The web workflow can update both the apex Worker and the compatibility
Worker `chessever-app` (`wrangler.web.jsonc`) from one build. Keep the
access-protected legacy route intact. “Push live” means web only unless a
desktop release is explicitly requested. Check the Flutter repo's
`docs/web_build_feature_parity.md` (Browser app address),
`web_worker/public_routes.js` and `.github/workflows/web-deploy.yml`
when older labels conflict.

- `chessever_frontend_desktop` owns the chessever.com **front end**.
  Its apex Worker `chessever-app-apex` (`wrangler.web.apex.jsonc`) receives all of
  `chessever.com/*` and serves the Flutter web app for the migrated pages
  (listed in `web_worker/public_routes.js`: home, events, news, rankings,
  premium, gift, about/faq, download, player/event pages, watch, workspace pages).
  For crawlers it injects server-rendered HTML (title, description, canonical,
  readable content) into those Flutter pages (`web_worker/*_ssr.js`).

- `Chessever/chessever-web-frontend` owns the **backend**. Trace each route
  before editing it. The apex Worker forwards backend requests to the Next.js Worker
  `chessever-web` through the `RANKINGS_SITE` service binding:
  - all `/api/*` (pricing, stripe-checkout, gift checkout, lifetime-seats,
    events API, rankings search)
  - `sitemap.xml`, `robots.txt`, embeds
  - older pages that have no Flutter screen yet
  - the data the SEO HTML above is built from

  Pushing to its `main` still auto-deploys `chessever-web` to production.

- Retired hosts: `broadcast.chessever.com` and `broadcasting.chessever.com`
  are custom domains of `chessever-legacy-hosts` (`wrangler.legacy-hosts.jsonc`,
  `web_worker/legacy_hosts.js`). It 301s every old spectator, round, player and
  desk address to its chessever.com page in one hop, keeps `/api/*` proxied to
  the broadcast API, and sends the installers there. Deploy it by hand with
  `npx wrangler@4 deploy -c wrangler.legacy-hosts.jsonc`. `www` and `memorial`
  still redirect through `chessever-web`; `tui` stays on its Pages project.

- Routing:
  - Website UI, pages, layout, Premium/paywall screens → `chessever_frontend_desktop`
  - chessever.com APIs, checkout/pricing backend, sitemap, SEO data,
    not-yet-migrated pages → `chessever-web-frontend`
  - Add the Flutter page or Worker handler in the desktop repository before
    removing a migrated route from the backend.

## Fast checks — run these first

| What | Fast (while iterating) | Reference / gate |
|---|---|---|
| Analyze | `dartr analyze <paths>` when `dartr` is on PATH | `flutter analyze` — once before you finish; it is the validation signal (Part II §8) |
| Format | `dartr format <paths>` | `dart format <paths>` |
| Fix preview | `dartr fix --dry-run` | `dart fix --dry-run` |
| Tests | `flutter test test/desktop/<file>_test.dart` (targeted tests covering the change) | Full suite (`flutter test`) only when the user explicitly asks |

- dartr (`brew install orestesgaolin/tap/dartr`) is a preview Rust port of the
  Dart 3.13.3 analyzer and we run Dart 3.14 beta, so it is a fast first pass
  only. Run `flutter analyze` once before finishing; if they disagree,
  `flutter analyze` wins. `analysis_options.yaml` has no analyzer `plugins:`
  (plain `flutter_lints`), so there are no plugin-only lints dartr would miss.
- Run only the tests relevant to the change. Run the full suite only when the
  user explicitly asks for it.
- None of this relaxes the build rule: never `flutter build` / `flutter run`
  to self-verify (Part I §2.7, Part II §9).

---

# Part I — Project contract (formerly `CLAUDE.md`; cited as `CLAUDE.md §N`)

This repo is the **desktop port** of the Chessever Flutter app, targeting **macOS and Windows**. The mission is to ship a desktop client that offers professional chess database capability in capability and UX while reusing the existing mobile codebase as the source of truth for domain logic, repositories, and providers.

This file is the orientation Claude reads on every Ralph-loop iteration. It is the contract for what "done" looks like and the rules of engagement while iterating.

---

## 1. Mission

- Turn the existing iOS/Android Chessever app into a **first-class native desktop application** for macOS and Windows.
- Match or exceed professional desktop-database ergonomics on the parts we already do well: live broadcast viewing, engine analysis, opening prep, game library, FEN/PGN import, study tools.
- Preserve the *visual identity* and *domain logic* of mobile. Replace only the things that are demonstrably wrong for keyboard+mouse on a 1440p display.
- Keep the browser port at **chessever.com** updated together with the
  desktop app. Full desktop feature parity is the target; shared features and
  fixes must reach both distributions.

## 2. Non-negotiables

1. **Two platforms ship together.** A change that builds on macOS but breaks Windows (or vice versa) is not done. Use `Platform.isMacOS` / `Platform.isWindows` only when behavior must diverge; prefer cross-platform packages.
2. **No mobile-only package may remain in `pubspec.yaml`.** See §6 for the matrix. Replacements must run on both desktop platforms.
3. **No `dart:io` socket, FFI, or path call may assume mobile-only directories.** Use `path_provider` and check `Platform.isWindows` for path separators.
4. **Domain logic stays.** Repositories under `lib/repository/`, providers under `lib/providers/`, and feature view-models keep their public contracts. UI is what changes.
5. **Mobile shell stays buildable** during the transition (we do not delete mobile codepaths until the desktop shell is fully wired). Use platform branching in `main.dart` to pick the shell.
6. **Never claim completion that hasn't been verified.** A successful `flutter analyze` is not a successful build. A successful build is not a working app. Use the runners.
7. **Never run `flutter build` (macos/windows/ipa/apk/any target) to validate work.** Builds are slow, churn artifacts, and are reserved for the user / release flow. `flutter analyze` is the validation signal — if analyze is clean, the chunk is verified. Do not invoke `flutter build`, `flutter run`, or any compile-to-artifact command as a self-check. The user runs the app; you confirm with analyze.
8. **Updater pipeline is stable. Do not touch it unless explicitly requested.** The desktop updater already works end-to-end; do not modify its archive format, diff/staging/install flow, recovery markers, state machine, `DesktopUpdaterService`, or `third_party/desktop_updater` unless the user clearly asks for updater-pipeline work. Additive entry points such as native menu items may only call the existing public updater API and must not change updater behavior.
9. **Local chess cache writes must be single-writer.** Local databases go through our `package:sqlite3` driver in `lib/desktop/services/local_sqlite/`, imported via `lib/web/shims/local_sqlite.dart` (the browser build swaps in `lib/web/shims/local_sqlite_web.dart`). On desktop one `Database.open(...)` handle is one writer connection on its own isolate (in the browser, one connection on the page thread), so writes are serialized inside that handle only; the driver does not coordinate multiple `Database.open(...)` handles or dedicated writer connections pointed at the same physical SQLite file. Library/Players code must not introduce ad hoc same-file opens for imports, deletes, purges, stat refreshes, source sync, or tree/cache rebuilds. Prefer the already-open app cache connection and route every mutation through the shared local chess write queue (`LocalChessDatabaseRepository._runLocalCacheWriteQueued` or the public helper that wraps it). If a dedicated connection is unavoidable, it must be documented, serialized by the same queue for its full write lifetime, and covered by a regression test that would fail on `database is locked` (`LocalSqliteQueryException` / `LocalSqliteTransactionException` with SQLite code 5, `SQLITE_BUSY`).
10. **Apple Silicon macOS release naming is frozen. Intel is additive only.** Silicon has shipped under the same identifiers since the first desktop release and they must never change:
    - updater platform key / archive dir slug / `ingest` arg: **`macos`** (bare — never `macos-arm64`, never `macos-silicon`)
    - stable website DMG: **`Chessever.dmg`**
    - versioned DMG: **`Chessever-<version>.dmg`** (no arch label)

    Intel, added later, is a **parallel additive** set that must not perturb any of the above: platform key `macos-x64`, DMG label `intel`, stable `Chessever-intel.dmg`, versioned `Chessever-<version>-intel.dmg`. The branch that decides this lives in `scripts/codemagic_publish_macos.sh` (`UPDATE_PLATFORM` / `DMG_ARCH_LABEL` / `STABLE_DMG_NAME`) and is correct today — do not "normalize", "symmetrize", or arch-suffix the Silicon side to make the two branches look alike. Renaming Silicon strands every existing installed client (they poll `platform: macos`) and breaks the website download link.

    Corollary for consumers: anything linking a macOS build (chessever.com `#download`, docs, release notes) must point at `Chessever.dmg` for Silicon. **`Chessever-arm64.dmg` is not a download to link to**: the release flow writes it only as a copy of `Chessever.dmg` for the stranded builds described below. When adding a new macOS variant, add new names beside the frozen ones; never repoint or rename the existing ones.

    **Builds 264/265 were stranded by a Silicon rename (Jul 29–30) and two compensations keep them alive** — the release service's additive `macos-arm64` mirror and `downloads/Chessever-arm64.dmg`. They **must not be "cleaned up"** until those installs have drained; read `docs/agents/macos-arm64-stranded-builds.md` before touching either, or the release service / R2 publish script.

    `test/desktop/macos_release_arch_test.dart` pins the frozen Silicon strings so this cannot recur silently.
11. **Exactly one release per platform lives in release storage.** `KEEP_LAST_N=1` in `scripts/codemagic_publish_wrapper.sh` applies this policy to the legacy release server, and `KEEP_RELEASES_PER_PLATFORM=1` in `scripts/r2_publish_release.py` applies it to R2 after a new release and both updater manifests have been uploaded successfully. One release per platform means one `archive/<version+build-platform>/` directory, one `app-archive.json` item, and one versioned download per platform — plus the stable aliases (`Chessever.dmg`, `Chessever-intel.dmg`, `Chessever-Setup.exe`, `Chessever.deb`), which are overwritten in place and never counted as history.

    This is safe because `desktop_updater` always targets the highest `shortVersion` and rollback is defined as a new forward build (`docs/AUTO_UPDATER_SETUP.md`), so a superseded archive is never fetched again. Do not raise the value to "keep a spare" — four platforms × ~1.3 GB of archives per retained release is what fills the droplet. The one real cost: a client mid-download of the previous archive when the next release is ingested loses its staged diff and re-checks against the new build on the next cycle, which is correct behavior, not a regression to defend against with extra retention.

12. **This repo is PUBLIC open source, and so is the phone repo. No secret may enter the source tree — or the shipped binary.** `github.com/Chessever/chessever_frontend_desktop` and `github.com/Chessever/chessever-frontend` are both public. Write every line as if a stranger reads it the minute it is pushed, because automated scrapers do exactly that. There are **two** exposure channels, and the second is the one that keeps getting missed:

    - **Channel 1 — git.** Anything committed to any branch of either repo is public the moment it is pushed. Deleting it later does not help: it was already scraped, and it stays in forks, PR refs, and the GitHub events API. A leaked credential is burned permanently; the only remedy is rotation at the issuer.
    - **Channel 2 — the app binary.** A Flutter client cannot keep a secret from its own user. A Dart `const`, a `--dart-define`, a value read from a bundled `.env` asset — all of them are compiled into the AOT snapshot as plaintext and come back out with `strings App | grep`. Every DMG, `.exe`, AppImage, APK and IPA we publish is a public artifact. **Making the repo private would not have prevented this.** "Move it to `.env`" is not a fix, it is the same leak with an extra step.

    Therefore: **any credential that grants write, admin, send, or impersonation rights lives server-side only.** The client calls an endpoint we control (Supabase edge function, Cloudflare worker, release droplet); that endpoint holds the key and enforces rate limits and abuse rules. The client never sees it.

    Values that *are* safe to ship in the client are the ones designed to be public and defended on the server: the Supabase **anon** key (RLS is the actual boundary), Firebase `apiKey` (a project identifier, not a credential), public API base URLs. If leaking a value lets someone act *as us*, it is not in this category. Never put a real credential in `.env.example`, and never uncomment the `.env` entry in `pubspec.yaml`'s asset list (it is commented out on purpose — bundling `.env` puts every key in it straight into channel 2).

    **Precedent, 2026-08-03:** `TelegramNotificationService` carried the feedback bot token as a hardcoded `const` next to the private group's chat ID. It went public with the OSS release on 2026-06-01, shipped in every release binary, and was harvested; the attacker used the Bot API to rename `@chesseverfeedbackbot` into a casino advert and gained send access to the internal feedback group. The token had to be revoked at BotFather — no code change could undo the leak. Assume the same fate for anything you hardcode.

## 3. UI direction

- **Primary UI library for desktop chrome: [forui](https://pub.dev/packages/forui).** Declared in `pubspec.yaml`; this is the chrome library — not optional. Use forui (NOT Material) for: sidebar items, dialogs, dropdowns, popovers, **tooltips**, command palette host, menus, sheets, command items, switches, sliders. If forui has a component for it, use forui.
  - **Never reach for `material.Tooltip` / `material.Dialog` / `material.PopupMenuButton` etc. in `lib/desktop/`.** Material's `Tooltip` was rewritten on top of `RawTooltip` in Flutter 3.41.9 and asserts on tab switches (`SingleTickerProviderStateMixin` ticker leak); forui sidesteps that and gives us native-feeling desktop chrome.
  - Reusable wrappers live under `lib/desktop/widgets/` (e.g. `desktop_tooltip.dart` wraps `FTooltip` with our defaults). Add new wrappers there rather than scattering raw `FTooltip`/`FDialog`/etc. across panes.
  - forui requires an `FTheme` ancestor. Either wrap the shell once or scope `FTheme` per-component when forui content sits inside a Material screen — both patterns are fine; don't mix `MaterialApp.theme` with forui defaults at the same level.
- **Existing widgets are the design vocabulary — for board / eval bar / PV list / score card / tournament list.** Those scale to desktop with layout changes, not a rewrite. *Only the chrome is forui — don't replace those widgets with forui equivalents.*
- **Game cards (Compact / List / Grid in `desktop_game_card.dart`) are exempt from the "reuse mobile" rule.** Redesign them freely for desktop — multi-column tile flows, denser footers, custom hover states, whatever reads best on a 1440 px pane. There is no "match mobile" contract on these.
- **Bespoke desktop buttons match the sidebar button vocabulary.** When a clickable control needs to feel native to the shell (toolbar pills, action buttons above the board, etc.) and a stock forui `FButton` reads as generic, copy the sidebar's look from `lib/desktop/shell/desktop_sidebar.dart` (`_SidebarItem` / `_SidebarHeaderButton`): rounded-8 pill, transparent→`kBlack3Color` hover fill, `kWhiteColor70`→`kWhiteColor` fg, `kPrimaryColor`-tinted "primary/selected" state (fill `0.10`/hover `0.16`, border `0.35`, accent fg), thin `kDividerColor` resting border, ~16–18px icon + 13px `w600` label, and the `SingleMotionBuilder`+`DesktopMotion` hover/press nudge with `CursorAware`. Reference impl: `lib/desktop/widgets/library/local_tree_action_button.dart`. (forui still owns dialogs/tooltips/menus/popovers per the first bullet — this is only for custom buttons.)
- Use the `frontend-design` skill when creating new desktop layouts — but constrain it to existing tokens (colors, fonts, radii) declared in `lib/theme/`.

## 4. Desktop UX rules (the part that actually changes from mobile)

On demand — read `docs/agents/desktop-ux-rules.md` before working on this area. Gist: The mobile app navigates through pushed routes.

Deep linking (incoming links, share URLs, browser addresses) follows one contract mirroring the phone's deep-link service: read `docs/agents/deep-linking.md` before changing link parsing, dispatch, share-link generation, or web-location round-trips. The phone repo is the reference and is not edited for desktop parity work.

## 5. Architecture (target)

On demand — read `docs/agents/architecture.md` before working on this area. Gist: Desktop screens reuse the existing `screens/<feature>/` widgets.

## 6. Package replacement matrix

On demand — read `docs/agents/package-replacement-matrix.md` before working on this area. Gist: Add: `forui`, `desktop_drop`, `window_manager` (or `bitsdojo_window`), `hotkey_manager`, `local_notifier`, `tray_manager` (optional), `sqflite_common_ffi`.
It is the desktop status of every mobile-only package — read it before adding, removing or gating any dependency.

## 7. Phases (the roadmap)

On demand — read `docs/agents/phases-roadmap.md` before working on this area. Gist: Foundation — write CLAUDE.md + AGENTS.md (this), bootstrap desktop runners, replace pubspec packages, wire `sqflite_common_ffi`, get `flutter run -d macos` past `main()`.

## 8. How to work on this repo

- Every iteration should leave the tree buildable on at least the current platform you're working on. If a package replacement breaks compilation for now, do it on a feature branch or land it together with its replacement.
- Read this file *and* `AGENTS.md` before you start. Read `lib/main.dart` for the current entry sequence.
- Never delete a mobile-only feature without first writing the desktop equivalent or putting it behind a `Platform` guard. Hot paths (auth, engine, persistence) get equivalents; cosmetic ones (in-app review prompts, ATT) get dropped.
- When introducing a new desktop file, place it under `lib/desktop/`. Don't pollute `lib/screens/` with desktop-only widgets.
- Tests live under `test/`. Add desktop-relevant tests next to the unit they cover.
- **Every commit that changes shipped code bumps `version:` in `pubspec.yaml`**, patch segment and build number together (`20.27.6+276` → `20.27.7+277`), with the new version at the end of the commit subject. The bump rides with the change, never as a follow-up `chore: bump`. Docs/test/CI-only commits are exempt. See `AGENTS.md` §2 — and note the phone repo now carries the same rule, so shared logic ported to both bumps both.
- `flutter analyze` clean is table stakes. `flutter run -d macos` and `flutter run -d windows` succeeding is the actual signal.

## 9. Definition of done (release-ready)

On demand — read `docs/agents/definition-of-done.md` before working on this area. Gist: The Ralph loop's completion promise will only be true when all of these hold:…

## 10. Anti-patterns (don't do these)

- ❌ Reimplementing the chess board, eval bar, or PV list because it "looks mobile-y." Resize and reuse. (Game cards in `desktop_game_card.dart` are NOT covered by this rule — redesign them however reads best on desktop.)
- ❌ Adding `if (kIsWeb)` branches for features. The browser build at
  chessever.com (`lib/web/`, `scripts/build_web.sh`, `scripts/deploy_web.sh`)
  runs this same shell as Wasm. Adapt platform mechanisms through browser
  implementations instead of hiding shared features. Keep it compiling: ask
  `lib/utils/host_platform.dart` (`hostIsMacOS`, …) instead of `dart:io`'s
  `Platform`, which throws in the browser, and import FFI packages through
  `lib/web/shims/`.
- ❌ Stuffing desktop-only logic into existing screen files. Add a desktop wrapper instead.
- ❌ Deleting a feature because the desktop equivalent is hard. File a tracked TODO and move on.
- ❌ Output the loop's completion promise when it isn't true. The promise text is in the loop config; only emit it when §9 is fully satisfied.
- ❌ Run `flutter build <target>` (macos/windows/ios/android/web) as your own validation step. Builds belong to the user and the release flow. `flutter analyze` is the signal; stop there.
- ❌ Hardcode a token, API key, bot token, webhook URL, private chat/channel ID, admin endpoint, or internal hostname anywhere under `lib/`. The repo is public and the binary is shippable — see §2.12. Route it through a server endpoint instead.
- ❌ "Fix" a leaked secret by moving it to `--dart-define`, a bundled `.env`, base64, or string-splitting. All of those still ship the value to the user; obfuscation is not secrecy. The only fix is that the client never holds it.
- ❌ Write a code comment, TODO, log line, error message, or test fixture that names internal infrastructure (droplet IPs, admin paths, private group IDs, staff usernames). It is published with everything else.

---

# Part II — Working agreements (formerly `AGENTS.md`; cited as `AGENTS.md §N`)

This file is the **operational** companion to `CLAUDE.md`. Read CLAUDE.md first for the *what* and *why*; read this for the *how*.

---

## TL;DR

You are porting a Flutter mobile app (chessever) to a native desktop app for **macOS and Windows**, designed as a **professional desktop chess database client**. Domain layer (repositories, providers, services) is reused as-is. The shell, navigation, layouts, and a handful of platform-bound packages are replaced.

The Ralph loop will keep waking you. Make every iteration land a verifiable, contained chunk of progress. Never lie to exit the loop.

**This repo is public open source, and so is the phone repo (`Chessever/chessever-frontend`).** Every line you write is readable by strangers the moment it is pushed, and every value you compile in is readable by anyone who downloads a release and runs `strings`. Nothing secret goes in `lib/`, ever — see CLAUDE.md §2.12 and §3 below.

---

## 1. Where to start each iteration

1. `git status` and `git log -n 10 --oneline` — see what previous iterations did.
2. Read `CLAUDE.md` §7 (phases). Identify the **current phase** by reading the tree (e.g. has `lib/desktop/` been created? does `pubspec.yaml` still contain `onesignal_flutter`?).
3. Run `flutter analyze` — if it's red, prefer fixing that before adding new work.
4. Use the task list (`TaskList` tool). Pick the lowest-id task that is `pending` and not blocked. Mark `in_progress` before you start.
5. Do one phase-coherent chunk. Don't half-finish three things.
6. Mark the task `completed` only when the chunk is real and verified (analyze clean for code changes, file exists for doc changes).

## 2. Branching and commits

- Stay on `main` unless the user gave you a branch.
- Desktop CI/CD uses GitHub Actions, not the Codemagic hosted service.
  Keep the five recipes in `codemagic.yaml` as the behavior reference and run
  `ruby scripts/ci/check_codemagic_parity.rb` when changing either workflow.
  Release workflows stay manually dispatched, with signing and R2 credentials
  behind the `main`-only `release` environment. Publishing to R2 is a manual
  release choice, not an automatic consequence of a push or store approval.
- Push commits and open a pull request only when the user explicitly asks.
- One commit per coherent chunk. Imperative subject, focused body.
- **Every commit that changes shipped code bumps `version:` in `pubspec.yaml`** — patch segment and build number together, both by one (`20.27.6+276` → `20.27.7+277`). The bump rides with the change that earned it; never leave it for a separate `chore: bump` commit. Put the resulting version at the end of the subject: `Suppress Game Report errors in retained decisive wins (20.27.7).` Docs-only, test-only, CI-only and tooling-only commits are exempt. The phone repo (`chessever-frontend`) follows the same rule, so shared logic ported to both — the Game Report classifier above all — bumps both.
- Do **not** commit unless the chunk leaves the tree in a buildable state (or the chunk *is* the buildable state).
- Never commit `.env`, `.env.e2e`, `.flutter-plugins-dependencies` (regenerated), `build/`, `.dart_tool/`, `flutter_*.png` debug screenshots.

## 3. Editing rules

- **Don't modify `lib/repository/**` or `lib/providers/**` unless** the change is required to make the existing API work on desktop (e.g. swapping sqflite for sqflite_common_ffi inside `AppDatabase`). Domain stability is what makes this port tractable.
- **Don't modify `lib/screens/**` widgets** to add desktop-only branches. Wrap them at a higher level under `lib/desktop/`.
- **Do** add `lib/desktop/...` files for new desktop UI.
- **Custom desktop buttons/controls match the sidebar button vocabulary.** The desktop sidebar items (`_SidebarItem` / `_SidebarHeaderButton` in `lib/desktop/shell/desktop_sidebar.dart`) are the canonical "our button" look for any bespoke clickable chrome (toolbar pills, action buttons above the board, etc.). Reuse the same recipe: rounded-8 pill, transparent→`kBlack3Color` hover fill, `kWhiteColor70`→`kWhiteColor` foreground, `kPrimaryColor`-tinted "primary/selected" state (fill `0.10`/hover `0.16`, border `0.35`, accent fg), thin `kDividerColor` resting border, icon ~16–18 + 13px `w600` label, and the `SingleMotionBuilder`+`DesktopMotion` hover/press nudge with `CursorAware`. Prefer this over a stock forui `FButton` when the control needs to feel native to the shell — a plain `FButton.outline` reads as generic/ugly next to the sidebar. (forui chrome — `FDialog`, `FTooltip`, menus, popovers — still stands per CLAUDE.md §3.)
- **Do** edit `lib/main.dart` to branch on platform when needed; keep the mobile path working.
- **Do** edit `pubspec.yaml`, `macos/`, `windows/` runner configs as needed.
- **Don't touch the updater pipeline unless the user explicitly asks for updater-pipeline changes.** The existing updater works and should be treated as stable. Avoid changes to `lib/desktop/services/desktop_updater.dart`, `desktop_updater_state.dart`, recovery/staged-marker services, release archive/diff/staging/install behavior, and `third_party/desktop_updater`. Additive native controls are allowed only when requested and should call the existing public API (`checkForUpdates`, `applyUpdate`, `openDownloadPage`) without changing updater internals.
- **Don't** rename existing public types unless you also update every callsite in the same commit.
- **Never bypass local chess cache write serialization.** The local SQLite driver (`lib/desktop/services/local_sqlite/`, imported via `lib/web/shims/local_sqlite.dart`) gives each `Database.open(...)` handle its own writer connection (on its own isolate on desktop, on the page thread in the browser), so write serialization is scoped to that one handle. It does not protect us when Library/Players/import code opens another handle to the same `chessever_local_chess.db`. Do not add path-only import writers, purge writers, tree/cache rebuild writers, stat refresh writes, or source-sync writes that touch the same file outside `LocalChessDatabaseRepository._runLocalCacheWriteQueued` (or a public repository method that already uses it). Prefer reusing the open app cache connection. If a separate connection is truly required, serialize the entire write lifetime through the shared queue, keep it short-lived, close it deterministically, and add a regression test for the same-file concurrent writer case.
- **Never rename or arch-suffix the Apple Silicon macOS release artifacts.** Silicon is the original macOS release and its identifiers are frozen: updater platform key / archive slug / `ingest` arg `macos` (bare), stable DMG `Chessever.dmg`, versioned DMG `Chessever-<version>.dmg`. Intel was added later and is strictly additive: `macos-x64`, `Chessever-intel.dmg`, `Chessever-<version>-intel.dmg`. `scripts/codemagic_publish_macos.sh` already encodes this in `UPDATE_PLATFORM` / `DMG_ARCH_LABEL` / `STABLE_DMG_NAME`; leave the Silicon branch alone. Do not make the two branches "symmetric" — every installed macOS client polls `platform: macos`, and the website Mac link resolves `Chessever.dmg`. `Chessever-arm64.dmg` is **not** a download to link to — the release flow writes it only as a copy of `Chessever.dmg` for the stranded 264/265 builds. New macOS variants get new names added beside the frozen ones. See CLAUDE.md §2.10.
- **Never put a secret in `lib/` — the repo is public and the binary ships to users.** No bot tokens, API keys, webhook URLs, private chat/channel IDs, admin endpoints, or internal hostnames as Dart constants, `--dart-define` values, or bundled `.env` assets. All of those are recoverable from a published DMG/exe/AppImage/APK with `strings`, so making the repo private would not save you. Any credential granting write/send/admin/impersonation rights belongs behind a server endpoint we control (Supabase edge function, Cloudflare worker, release droplet) that holds the key and rate-limits the caller; the client posts to our endpoint and nothing else. Client-safe values are only the ones designed to be public and defended server-side: Supabase **anon** key (RLS is the boundary), Firebase `apiKey`, public base URLs. Keep the `# - .env` line in `pubspec.yaml`'s asset list commented out. When you need a new third-party integration, the first design question is "where does the key live", and the answer is never "in the app". See CLAUDE.md §2.12 for the 2026-08-03 Telegram bot-token incident that produced this rule.
- **Never raise `KEEP_LAST_N` above 1.** `scripts/codemagic_publish_wrapper.sh` keeps exactly one release per platform on the release server (one archive dir, one `app-archive.json` item, one versioned download; stable aliases are overwritten in place and don't count). The updater only ever targets the highest `shortVersion` and rollback is a new forward build, so older archives are unreachable dead weight — and at ~1.3 GB per release across four platforms they are what fills the droplet disk. See CLAUDE.md §2.11.

## 4. Package changes

On demand — read `docs/agents/package-changes.md` before working on this area. Gist: When removing a mobile-only package:…

## 5. Stockfish replacement (the hard one)

On demand — read `docs/agents/stockfish-replacement.md` before working on this area. Gist: Pub package `stockfish` is mobile-only because it bundles native libs for Android/iOS.
Never add `assets/engine/linux/stockfish` to `pubspec.yaml` — the Linux build script injects it so mac/Windows downloads stay 103 MB lighter.

## 6. Auth (the second-hardest)

On demand — read `docs/agents/desktop-auth.md` before working on this area. Gist: Google: ditch `google_sign_in`. Use OAuth 2.0 desktop flow: 1.

## 7. Window, shell, and shortcuts

- `window_manager` (preferred) for window state, min size, hiding before first frame, fullscreen.
- `hotkey_manager` for global hotkeys when needed; otherwise prefer `Shortcuts`/`Actions`/`Focus` Flutter primitives for in-app shortcuts.
- Global search is always available: `Cmd+Shift+F` on macOS and `Ctrl+Shift+F` on Windows must open global search from every route, pane, and feature state. New Library/Players subviews, nested navigators, focus scopes, text fields, and feature shortcuts must not shadow or disable this shell-level shortcut.
- **Use `forui` components for desktop chrome — this is mandatory, not a preference.** That includes: `FTooltip`, `FDialog`, `FPopover`, `FSelect`/`FSelectMenu`, `FButton`, `FSwitch`, `FSlider`, command palette host, sheets, dropdowns. Anywhere `lib/desktop/` would otherwise reach for a Material chrome widget, use forui instead.
  - **Banned in `lib/desktop/`:** `material.Tooltip`, `material.PopupMenuButton`, `material.Dialog`/`showDialog` for chrome dialogs, `material.DropdownButton`, `material.BottomSheet`, Material `IconButton`, Material `TextButton`, and button-like Material tap targets such as `InkWell` for desktop chrome (use a forui sheet, right-pane inspector, `FButton`, or a forui-backed helper instead).
  - **Why this matters concretely:** Flutter 3.41.9 rewrote Material `Tooltip` on top of an internal `RawTooltip`. Both share `SingleTickerProviderStateMixin`; the new lazy-controller path asserts ("multiple tickers were created") when chrome tooltips reparent during tab switches. forui's `FTooltip` uses an independent state tree and doesn't trip the assertion.
  - **Helper wrappers, not raw forui in panes.** Add a thin helper under `lib/desktop/widgets/` (e.g. `desktop_tooltip.dart` → `DesktopTooltip`) that supplies the project's defaults (350 ms hover, dark `FThemes.zinc.dark`) and call the helper from panes. New chrome primitive → new helper next to the existing ones.
  - **`FTheme` ancestor is required.** forui widgets read `context.theme`. Scope it locally when injecting into a Material subtree (the helper does this), or wrap the shell once if you've migrated the whole shell. Don't sprinkle stray `FTheme` ancestors mid-tree.
  - **Don't replace existing in-screen widgets with forui equivalents** — only the chrome is forui. Board, eval bar, PV list etc. stay as-is.
- Persist window bounds and pane splitter positions in SQLite via the existing `AppDatabase`.

## 8. Verification checklist (run before marking a task complete)

- [ ] `flutter analyze` clean on changed files. **This is the only validation signal you run.** Do **not** run `flutter build` or `flutter run` to self-verify — builds belong to the user and the release flow. Analyze clean = chunk verified.
- [ ] If you touched a domain repository: existing mobile path still compiles (`flutter analyze` covers this).
- [ ] If you replaced a package: `pubspec.yaml` no longer references the old one; `pubspec.lock` regenerated.
- [ ] If you added a UI surface: keyboard navigation works without using the mouse (reasoned from code, not a runtime check).
- [ ] If you added or changed a route, pane, focus scope, text field, shortcut map, or nested Library/Players view: global search still works from that surface (`Cmd+Shift+F` on macOS, `Ctrl+Shift+F` on Windows).
- [ ] If you touched `scripts/codemagic_publish_macos.sh`, `codemagic.yaml`, or anything naming a macOS release artifact: Silicon still publishes as platform `macos` + `Chessever.dmg` + `Chessever-<version>.dmg`, and Intel changes stayed additive (`macos-x64` / `-intel`).
- [ ] **Secret check on every commit.** Nothing you are about to commit contains a credential, token, key, webhook URL, private chat/channel ID, or internal hostname. Cheap gate before you commit: `git diff --cached -U0 | grep -nIE '[0-9]{8,10}:[A-Za-z0-9_-]{35}|sk-[A-Za-z0-9]{20,}|ghp_[A-Za-z0-9]{30,}|service_role|-----BEGIN [A-Z ]*PRIVATE KEY|api[_-]?key\s*[:=]\s*.[A-Za-z0-9]{16,}'` — any hit is a stop-and-rethink, not a "well it's only internal".
- [ ] If you touched Library/Players local chess cache code, source imports, deletes, purges, stat refreshes, or tree/cache rebuilds: no new same-file `Database.open` writer (from `lib/web/shims/local_sqlite.dart`) bypasses the shared local chess write queue, and tests cover the relevant queue/concurrency path.

## 9. Things to never do

- ❌ Run `flutter clean` and commit the resulting state. Just don't.
- ❌ Edit `pubspec.lock` by hand. Always via `flutter pub get`.
- ❌ Commit binary changes to `macos/Runner/Assets.xcassets` or `windows/runner/resources/` without explicit reason.
- ❌ Disable analyzer rules to make a build green. Fix the code.
- ❌ Output the Ralph loop's completion promise unless every checkbox in `CLAUDE.md` §9 is true. The loop will run forever rather than ship a half-built app — that is by design.
- ❌ Commit a secret "temporarily", "just for testing", or "it's only a low-value token". This repo is public; a push is a publication, and rotation at the issuer is the only remedy afterwards.
- ❌ Obfuscate a shipped secret (base64, split strings, `--dart-define`, XOR) and call it fixed. The user's own device has to decode it to use it, so the user can decode it. Move it server-side or drop the feature.
- ❌ Run `flutter build macos`, `flutter build windows`, or any `flutter build <target>` to validate your work. Builds are slow, produce artifacts the repo doesn't track, and are the user's / release flow's job. `flutter analyze` is the validation signal — full stop. Same for `flutter run`: don't auto-launch the app to smoke-test.

## 10. When you're stuck

- If a package has no obvious desktop replacement, drop it (with a CLAUDE.md note in the matrix) rather than blocking the loop.
- If a UI pattern doesn't translate (e.g. mobile bottom sheets), pick a desktop equivalent (right inspector pane, modal dialog, dropdown) and document the choice.
- If you don't know what to do this iteration, run `flutter analyze` — the next thing to fix usually shouts at you from there.

---

End of AGENTS.md.

## Desktop distribution editions

Maintain the four website downloads (macOS Apple Silicon, macOS Intel, Windows,
Linux) and the separate Mac App Store edition from `main`. **The two macOS
editions are the same code but do not behave the same.** Only
`scripts/build_mac_app_store.sh` enables `MAC_APP_STORE=true` together with
native `CHESSEVER_APP_STORE=YES`. In Dart every difference goes through
`isMacAppStore` (`lib/desktop/services/mac_app_store.dart`), which is false in
every website build. Never apply store sandbox, billing or sign-in behavior to
the direct-download lanes, and never route the store edition through a website
path.

| | Website downloads (Developer ID macOS, Windows, Linux) | Mac App Store edition |
|---|---|---|
| Apple sign-in | Sent to the web: Supabase-hosted Apple OAuth in the default browser, back through the loopback callback (`SupabaseOAuthLoopback`) | In the app: the native Sign in with Apple sheet (`_signInWithAppleNatively` → `signInWithIdToken`). App Review guideline 4 forbids leaving the app |
| Google sign-in | Loopback OAuth in the default browser | Same loopback flow, but the page opens in an in-app `ASWebAuthenticationSession` sheet (`DesktopAuthBrowser`, `macos/Runner/DesktopWebAuthBridge.swift`) |
| Subscriptions | Stripe Checkout through chessever.com; cancelling goes to the web account page | RevenueCat with App Store in-app purchases (`MacAppStoreBilling`, `MacAppStorePlans`; same account id and `Chessever Subscription` entitlement as mobile). Stripe checkout throws here |
| Updates | `desktop_updater` and the Settings Updates card | The App Store. The updater and its UI are off |
| Engines | Bundled or downloaded into Application Support | Sealed helpers in `Contents/Helpers` only (`macAppStoreBundledPath`); nothing is extracted, downloaded or discovered elsewhere |
| Files | Unsandboxed | App Sandbox: only user-picked files and folders, retained through `MacSandboxFilePicker` (security-scoped bookmarks) |
| Signing | `Release.entitlements`, Developer ID | `AppStore.entitlements` (+ `AppStoreHelper.entitlements` for helpers) and the store provisioning profile |
| Feedback, analytics | Screenshot on by default | Screenshot off by default, feedback needs a session, ad consent denied |

The browser build at chessever.com (`lib/web/`) is a third distribution
of the same shell, gated by `kIsWeb`. Its sign-in is Supabase-hosted OAuth
that redirects back to the page (PKCE), because a tab cannot run the loopback
server. It has no installer updater: `DesktopUpdaterService` watches for a
newer deploy (`lib/web/web_release_watcher.dart`) and the update chip
reloads the page. `docs/web_build_feature_parity.md` lists what else differs. Put a `kIsWeb` check before an `isMacAppStore` one, so
native builds take the same branch as before.

### Web port parity and synchronized updates

**The website at https://chessever.com shares the desktop Flutter shell.**
Use `lib/web/web_mount.dart` for same-origin paths. This repository owns the
Flutter source and deployment. `lib/web/web_main.dart` boots the shared
`lib/desktop/` shell. Keep the website ownership guidance synchronized
with the backend repository's `AGENTS.md`.

- For every desktop feature, fix, auth change or shared behavior change,
  assess and update the browser path in the same change. Reuse shared widgets,
  providers and domain logic; add browser adapters only for platform mechanisms.
  Hiding a feature behind a platform check does not satisfy parity.
- Keep keyboard behavior, account/guest transitions, library and analysis data,
  imports/exports and persistence equivalent. Browser-native mechanisms such
  as OAuth redirects, IndexedDB and downloads can differ while preserving the
  user's capability. Preserve the website and Mac App Store edition branches.
- Track actual browser limitations and remaining feature gaps in
  `docs/web_build_feature_parity.md`, including their cause and follow-up.
  Those gaps are work to close, not permanent exemptions. Report any new gap
  rather than claiming full parity or silently disabling the feature.
- Publish the web port alongside authorized desktop releases from the same
  source revision and `pubspec.yaml` version. Use `scripts/build_web.sh` with
  allowlisted public configuration, then `scripts/deploy_web.sh`; never deploy
  an older worktree's `build/web`. Building assets for a requested deployment
  is a release action; the ban on builds as self-verification still applies.
- Check shared changes with focused tests and `flutter analyze`, reason through
  browser APIs, and exercise the affected browser surface when available.
  After deployment, verify the active Worker and the served `/version.json`
  against the intended version/build. A desktop push alone does not update
  chessever.com. State explicitly if web deployment or verification remains
  incomplete.

When a change touches sign-in, billing or the paywall, updates, engine paths,
file access, entitlements, feedback or analytics:

- Keep the existing `isMacAppStore` branch, and reason through both editions.
  Test both. `desktop_in_app_sign_in_test.dart` and
  `desktop_website_sign_in_test.dart` are the pattern.
- A new capability (camera, microphone, network server, a new helper binary)
  is denied in the store edition until it is added to `AppStore.entitlements`
  on purpose. App Review sees every entitlement. Either add it with a
  justification or hide the feature when `isMacAppStore` is true.
- Don't put Mac or macOS in the store listing's name, subtitle or screenshot
  captions (guideline 5.2.5). The listing name is "ChessEver".

Release instructions: `docs/ci/github-actions-release.md`. The Mac App Store
workflow must upload and submit for review with `releaseType=MANUAL`; never add
automatic release after approval. Do not cancel a pending review unless the
operator explicitly selects replacement. Keep App Store signing assets separate
from Developer ID signing assets, and out of source, Dart defines and artifacts.

---

## Prep profiles sync with the mobile app

The Players workspace and its files are stored on this machine. What makes a
profile (name, the reader's own or an opponent, its Lichess / Chess.com /
ChessEver database sources and their download options) is also kept in
`public.prep_profiles`, one row per profile, so this app and the mobile
app's My Prep hold the same profiles. Games are never sent; each device
downloads them. Manual PGN and Combined sources stay local.

- **The rules live in one file shared byte for byte with the mobile app:**
  `lib/desktop/services/prep_cloud_sync.dart` here,
  `lib/screens/my_prep/services/prep_cloud_sync.dart` in `chessever-frontend`.
  Change one, copy it to the other, and run
  `test/desktop/prep_cloud_sync_test.dart` in both. The row's JSON shape is
  documented at the top of that file; the table's migration is in the mobile
  repo (`supabase/migrations/20261112120000_prep_profiles.sql`).
- This app's side is `lib/desktop/state/prep_profiles_cloud.dart`
  (`prepCloudSyncProvider`, watched from `DesktopShell`, main window only).
  It changes the roster only through `addSyncedPlayer`, `updateSyncedPlayer`
  and `removeSyncedAccount` on `PlayerWorkspaceNotifier`, which skip the
  access and capacity guards: they bring over profiles the reader already
  made. Downloading games stays behind the guards.
- A profile from mobile arrives connected and not downloaded.
- Mobile's own profile is the My Prep pointer (`myPrepPlayerIdProvider`).
- Mobile's rolling date ranges read here as all dates and are written back
  untouched unless the reader changes the options here.
- A profile holding only imported PGN files has no row and is never written
  as an empty one. When its row already exists (the same id, or the reader's
  own profile made on another device) it takes that row's sources and keeps
  its id and its files.
- The sync of the account that was signed in is stopped
  (`PrepCloudSync.stop`) before the next one starts and when the shell
  closes: a read still in flight claims no profile and applies no row.
- **Never drop a key you do not understand when writing a row** (download
  options included, when the reader changes them here), never
  change a player's id, never delete rows (a deleted profile keeps its row
  with `deleted_at`), and never sync before `isRosterLoaded`.

## Repertoire syncs with the mobile app

Repertoire (saved openings and positions, the star and the feed's pace,
band and sort) is one list per account across the phone, this app and
chessever.com. The contract is the mobile repo's Repertoire sync
contract and its migration
(`chessever-frontend` `supabase/migrations/20261211120000_repertoire_sync.sql`):
tables `repertoire_entries` and `repertoire_settings`, last write wins on a
client `updated_at`, tombstones (never deletes), and the push subscription
derived by the server from the synced rows.

- The merge rules are `lib/desktop/repertoire/repertoire_sync_ledger.dart`
  (pure, tested in `test/desktop/repertoire_sync_ledger_test.dart`). The
  I/O, adoption, realtime channel and timers are `repertoire_sync.dart`,
  started from `DesktopShell` (main window only).
- The device lists keep the phone's keys and JSON (`my_repertoire_v1:`,
  `my_repertoire_positions_v1:`); the notifiers report each saved edit
  through `repertoireLocalChangesProvider` and land pulls through
  `applySynced`, which never reports back.
- A synced account never calls `set_repertoire_alerts`. Only a server
  without the sync tables falls back to it.
- The first sign-in on a device adopts the account's and every guest
  scope's entries and drops nothing.
- The Premium rule is the phone's (40.7.1, Trello #1529;
  `repertoireUnionGamesOpen`, `repertoireEntryGamesOpen`): every
  Repertoire game is Premium, an opening's and a saved position's alike,
  with a repertoire of positions alone included. A free reader sees the
  locked note before any game is listed, and a link naming an entry lands
  on that note. The web paywall offers the ad pass; native desktop asks
  for Premium.
- Repertoire's door is Home's Discovery grid; it has no sidebar row and no
  number shortcut. `/app/repertoire?position=<key>&eco=<code>` opens one
  entry, as a Repertoire push does on the phone.

Play data on Supabase: docs/play_supabase_schema.md is the contract; change it with the code.

## Smart Events are the phone's (Trello #1536)

A smart event is a set of criteria (level, time control, live or completed,
opening) that gathers the games of every current event matching it. Home's
Smart Events row and the smart event pane hold the same smart events as the
phone's My Space, in the phone's two stores. No table or function is this
app's own.

- **Kept in My Space** is a pin: a row of `public.user_space_shortcuts`,
  kind `smartEvent`, `target_id` the criteria key, `params.request` the
  favourites metadata without `events` and `notificationsEnabled`. The row
  is written exactly as the phone's `smartEventSpaceDraft` writes it
  (`lib/desktop/state/smart_event_space_pins.dart`,
  `test/desktop/smart_event_space_pins_test.dart` holds a phone row). Other
  kinds are the phone's and are never read or written here. A new pin takes
  the top `sort_index` of every kind. An edit keeps every other key of
  `params`.
- **Starred** is the favourites row `smart_event:v2:<criteria>` in
  `user_favorite_events`, which on the phone is the push subscription. A
  star made here writes `starAlertsOptIn: false` (the phone's Just star):
  this app cannot ask the phone's "Get notifications?", and the phone reads
  an unanswered ask as no. A row that already holds an answer keeps it.
- The two are independent (`lib/desktop/state/smart_event_keep.dart`). A new
  star also pins, as a star on the phone's Search does. An unstar never
  unpins, and taking a pin out never unstars: Home's row lists both, so a
  starred smart event stays there until it is unstarred.
- **A pin this build reads other criteria from than its `target_id` is not
  shown** (an ECO union from the phone's Repertoire): it could only open the
  wrong games.
- **Names and levels come from one table shared with the phone,**
  `lib/screens/group_event/smart_event/smart_event_tiers.dart` (Super GM
  2700, GM 2500, IM 2400, FM 2300, CM 2200, each a floor with no ceiling).
  The event filter's "Under 2400" has no tier; it is named by its ceiling.
- **The card is an event card with a plate where the cover is**
  (`desktop_smart_event_card.dart`, `smart_event_plate.dart`): an opening's
  position, a level's piece on its home square, else stacked boards with the
  fastest time control's mark. What it says is `smartEventCardFace`, the
  phone's rule: a time control counts its events and their average; a level
  and an opening never claim a number of events, because membership cannot
  see a game's rating or opening.
- The For You event filter makes a draft card (accent edge, Hide). Kept
  criteria draw their kept card and no draft beside it.
- The browser build runs the same code. A signed-out visitor sees the draft
  and keeps nothing; a star or a pin asks for an account first.

## Rating changes: the game's own section decides the FIDE list

A rating change needs the FIDE list a game belongs to (`standard`, `rapid`,
`blitz`): it picks the K-factor and the rating. The event's label
(`group_broadcasts.time_control`) is one value for every section of an event
and is never used alone for rating math. The rule, its order and its known
limits are the mobile app's: read "Rating changes: the section decides the
list, never the event label alone" in `chessever-frontend` `AGENTS.md` before
changing anything here.

- **The resolver is one file shared byte for byte with the mobile app:**
  `lib/utils/fide_time_control_pool.dart` in both repos (`cmp` must report no
  difference). Change one, copy it to the other, and run
  `test/utils/fide_time_control_pool_test.dart` in both; only the test's
  package import differs.
- The game-level rule is `lib/screens/standings/utils/fide_rating_change.dart`
  (`ratingPoolForGame`, `isUnplayedGame`), ported line for line from the same
  path on the phone. Nothing else may decide a game's list.
- A game carries what its section says: `fideTimeControl` and `sectionName`
  beside `timeControlText`, on `Games` (JSON and disk cache included) and on
  `GamesTourModel`. Every select that embeds `tours` asks for
  `fide_tc:info->>fideTC`, `fide_tc_legacy:info->>fideTc` and
  `section_name:name` (`test/repository/supabase/game_section_select_test.dart`).
- Unlike on the phone, the two fields are part of `GamesTourModel ==`, as the
  clock text, tour name and event name already were here: a row cached by an
  older build must not pass for the network row that replaces it. The checks
  over `Games` rows name them too: `_sameListGame` (Combined), the Games
  tab's change check, `standingsGamesSignature` and the list's safety refresh.
- **Score card** (`player_score_card_view.dart`, through `scoreCardRatingPools`
  and `scoreCardMetricGames` into `calculateScorecardMetrics`): each row is
  rated on its own list, with that list's K and the rating published with the
  game. A card on more than one list shows an estimate for each list and no
  total, and the tile of a list in use is marked.
- **Standings and team average:** `standingsFallbackRatingDiff` (the event
  change shown when the source publishes none) and `teamRatingPool`.
- **A game Black never moved in scores in the event and is not rated.** The
  score card's rows carry their PGN, so they are read as on the phone. The
  tournament list loads no PGN and its safety refresh patches a result into a
  row that keeps the position it was loaded with, so a list row is never
  called a forfeit on its position alone (`isUnplayedListGame`). The standings
  read those few rows again (`getGamesForUnplayedCheck`); a row that cannot be
  read is rated, as before.
- Est. perf. is still the linear estimate this card shares with chessever.com,
  not FIDE's table, so it differs from the phone by a few points.
- The browser build runs the same code. Fixture and tests:
  `test/desktop/player_score_card_rating_list_test.dart` (Kuru, Croatian Team
  Championship 2026: nine games, total -3 where the label gave +11),
  `test/standings/`, `test/games_fide_time_control_test.dart`.

## Event names: a pairing label is never the event (Trello #1540)

Lichess writes `Event = "{round}: {White} - {Black}"` ("Round 4: Flores,
Diego - Oro, Faustino") when the organiser's PGN has no Event tag; the
tournament is in `BroadcastName`. A like or save is a snapshot of that PGN.

- **One resolver, shared byte for byte with the phone app:**
  `lib/repository/library/library_game_event.dart` (`cmp` must report no
  difference). `looksLikeRoundPairingEvent` is the one detector; with the
  game's own White/Black names it also catches labels in any language
  ("Ronda 5:", "Runde 6:", "Тур 2:", "Finals:", "Round 3.Tiebreaks:") and
  never a real title with a colon ("Speed Chess Championship: Final").
- Display goes through `savedGameEventName` (readable Event as written, else
  `BroadcastName`, tour name, ChessEver tour tags, the broadcast slug, else the
  raw label). Writers that repair a stored Event use `savedGameTournamentName`
  and keep the round in `Round`.
- Never print a raw `['Event']` from a saved, liked or library game. Tests:
  `test/library_game_event_test.dart` (the contract's fixtures) and the My
  Likes row in `test/desktop/my_likes_view_test.dart`.

## Match-play knockouts

A knockout round where one player pair has 2+ games inside one source round.
Speed Chess Championship publishes a whole stage in ONE round: game 1 and 2
of every match as 0-move `*` shells, then each match grows game by game (one
match a day) to ~200 boards. Only such rounds change; every other round, team
event, Combined view, non-repeating knockout and For You renders as before.

- **Gate:** the event is a knockout (`knockoutTournamentStateProvider`) AND
  `isMatchPlayRound`. Callers opt in; the defaults keep today's code paths.
- **Identity:** unordered FIDE-id pair, else normalized name pair. Never
  `board_nr` (the ingest renumbers it every cycle to follow the source file)
  and never PGN `[Board]` tags.
- **Game index:** PGN `[Round]` `S.NN` -> NN, `S.SET.G` -> (SET, G). Board
  rail rows carry no PGN, so there: finished games by last move time, then
  the game in play, then shells by board number, then id.
- **Side A** is White of game 1. It stays first (left / top) in the header
  and every row and card, never swapped to the leader; each player shows a
  White/Black square (`MatchPlayColorMark`). Grid cards turn the board.
- **Score:** A–B over every finished game of the round, either colour.
- **Live** only with a move and no result; a shell is never live and its
  header shows no start time.
- **Order:** live matches first, then played ones newest first, then the
  rest in bracket order (board of game 1). Inside a match: the game in play,
  finished newest first, then shells.
- **Focus-follow** (`decideMatchPlayFocusFollow`, run by the board rail):
  when the board's game is finished and a later game of the same match gets
  its first move while the reader watches, open it in that Board tab. Once
  per transition; never on first load, never after the reader opened an older
  game while a newer one had started, never while the board has unsaved
  analysis.
- **Data:** the rail reads the whole selected round (up to
  `kEventRailMatchPlayRoundLimit`) once its rows repeat a pairing; the Games
  tab merges a match-play stage's named shells into synthetic stage rows
  (`hasMatchPlayPairing`).

**Three copies, one rule.** Here: `lib/desktop/knockout/match_play.dart`
(used by `event_games_table.dart`, `tournament_games_view.dart`,
`desktop_game_card.dart`), tested in `test/desktop/match_play_knockout_test.dart`.
The backend copy lives in `chessever-web-frontend` at `src/broadcast/components/knockout.ts`.
Phone: `chessever-frontend` `knockout_match_detector.dart` and
`games_tour_flattened_layout.dart`. Change one, change all three, each with
its tests. Check against SCC XI (tour `fqCjSUpE`, round `60IswAYI`).

**Time-control segments** (SCC 5+1, then 3+1, then 1+1; any match that
changes clocks between games). The rule is
`lib/utils/match_time_control_segments.dart` (pure Dart, no imports; the
phone copies it byte for byte): a match's played games, game 1 first, cut
into runs by their PGN `TimeControl` tag, each run scored for side A and
side B. It is active only with 2+ runs and no clock coming back; a played
game with an unknown clock turns it off, and shells are skipped. Rows carry
no PGN, so `lib/desktop/knockout/match_time_controls.dart` reads the tag once
per played game of an open match and keeps it. The board rail draws a quiet
divider (icon, clock, segment score) before each run; the Games tab match
header adds one line of segments. Nothing changes for a one-clock match.
Fixture: `test/fixtures/scc_2026_r16_caruana_sindarov.json` (3/3/2.5 vs
4/5/4.5, as chess.com's broadcast showed).

## Knockout stages and round order: one rule with the phone

Turkish Championship 2026 (tour `iSldnVU7`): rounds "<Stage> | Game 1",
"<Stage> | Game 2", "<Stage> | Eşitlik Bozma Maçları" (Turkish for tiebreak
games), four stray rounds with no games and no start, and the third-place
match inside the Finals rounds. The phone's 40.5.8/40.5.9 and this repo's
23.6.14/23.6.15 hold the same rule; change one, change both.

- **Round names, every language** follow the hub contract
  `_hubs/chessever/contracts/knockout-round-names-contract.md`.
  `knockout_round_name.dart` (pure Dart) and `knockout_stage_parser.dart` are
  byte for byte the phone's (40.5.11, package name aside): text is folded
  (case, diacritics, ё), split at `|`, `:`, spaced and en/em dashes or a `.`
  before a word, and read against one stage and leg vocabulary (Тур N,
  Тай - Брейк, Demi-Finales, Cuartos de final, Çeyrek Final, QF/SF/R1, 1/4,
  Armagedón, Départages, Eşitlik Bozma ...). A known stage before a separator
  owns the round; an unknown prefix is `custom:<prefix>`, labelled as
  written; a bare leg joins the stage its players met in (bracket) or whose
  time holds it (Games tab), never an "Other pairings" pile. Double
  elimination (Upper/Lower, Grand Final Reset) is a stage per lane and the
  bracket draws no connectors (`KnockoutBracket.isStageList`). Extend the
  vocabulary, never special-case one event. The corpus
  `test/fixtures/knockout_round_names_corpus.json` is byte-identical in all
  three repos (copy the phone's) and runs in
  `test/knockout_round_names_corpus_test.dart`.
- **Game order inside a match**: `[Round "A.B"]` is game A on board B when a
  match's A parts differ (`roundTagGameOrder`); games order and are labelled
  by A (`knockoutMatchLegLabel`: "Game 5 · Tiebreak"). One shared A is a
  match-play stage and B the game. Summary rows carry no PGN, so the tour load
  fills it for pairs that repeat inside a tiebreak round
  (`GameRepository.withKnockoutLegPgns`).
- **Stage rows** (`groupSingleTourKnockoutSourceRounds`,
  `buildSingleTourKnockoutStageRows`): every source round joins its stage by
  name; games never decide whether a stage exists. A round with no stage, no
  games and no start opens no row and no bracket column.
- **Round order** (`round_ordering.dart`): live or newest real round on top.
  A stage row's time is `knockoutStageSortTime` (latest round with games,
  else its first scheduled round; never an empty slot, the tour's last day or
  a creation time). A round with no games and no time sorts last; an undated
  round never opens a newest-first list; a live round leads before its boards
  load. The picker's date is `roundEventDate` (creation time only for a round
  with games).
- **Bracket**: a Finals stage holding the semifinal losers' match splits into
  Final and Third place; columns are ordered by where winners play next; the
  camera opens fit to width, never below 0.72x.
- Tests, the same cases as the phone:
  `test/tour_detail_knockout_stage_order_test.dart` and
  `test/screens/tour_detail/bracket/turkish_championship_2026_test.dart`.

## Paid collections (Trello #1457)

A collection is free, Premium, or sold (`premium_or_paid`, `paid`,
`paid_discount`). The binding contract is `chessever-frontend`
`docs/collections-marketplace/CONTRACT.md` §5 and §11.

- **`premium_or_paid` (CONTRACT §11.1)** is a sold mode Premium also opens
  (`CollectionMode.premiumReads`): a Premium member reads it and never sees
  the buy dialog (`showCollectionPurchaseDialog` re-reads the collection
  instead, and a `409 premium_included` or a status with `premium_eligible`
  does the same); anyone else gets "Buy for \$X" and "Get Premium, read
  free". Labels read "\$X, free with Premium". The lock guesses it like a
  Premium one until the server's verdict arrives.
- **The author's offer** (mode, ladder price, the exclusive Premium price,
  copy rules and what a copy holds) is the "How readers get it" block of the
  publish dialog (`collection_offer_fields.dart`), saved on its own through
  `GET`/`PATCH /api/superadmin/collections/:id` (`collection_offer_publisher.dart`,
  the gamebase proxy's two member routes for one book). Sold modes are
  listed only while the console says `paidEnabled`. The offer triple is sent
  only when the mode or a price changed (that sends a live book back to
  review, and the dialog says so); a copy-only change keeps it published.
  The ladder is `collection_price_ladder.dart` (40 tiers, \$9.99 to
  \$399.99).
- **The buy dialog (CONTRACT §11.6)** is one layout for Stripe and the Mac
  App Store (`_PurchaseLayout`): cover mark, title, author, the price large,
  the Premium line, the accent Buy plate, Get Premium as the second plate,
  Restore purchase and Not now as quiet links, the buyer's copy rule in one
  line, and the USD note (Stripe only). A locked collection lists its game
  cards (no PGN) when the server shows them; a tap opens the dialog.

- **Every collections read sends `offers=<channel>`**
  (`collection_offers_channel.dart`, through `GamebaseRepository`): `stripe`
  in the browser and the website downloads, `mac_app_store` in the Mac App
  Store edition (`kIsWeb` first). Gamebase leaves paid collections out for
  `mac_app_store` until that channel is in its `COLLECTION_SALES_CHANNELS`
  (CONTRACT §9). A row with no `offer` reads exactly as before.
- **The lock** is `isCollectionLocked`: free is open; owned (the detail's
  `owned`, or `user_collection_ownership` through
  `ownedCollectionIdsProvider`) is open in every mode; a paid collection is
  open only on the server's explicit `contentLocked: false`. Premium never
  opens it, and a missing verdict stays locked.
- **Buying** is `showCollectionPurchaseDialog` against the
  `collection-purchase` edge function (`collection_purchase_client.dart`):
  `checkout` returns a `https://checkout.stripe.com` page or nothing.
  Desktop opens it in the browser (`return_to` `desktop`, or `desktop-dev`
  for non-release builds), polls `confirm` every 3 s for up to 3 min while
  the dialog is open, and takes `<urlScheme>://billing/collection-success`
  and `/collection-cancel` (`desktop_main.dart`). The browser leaves in the
  same tab and comes back to `/collections/<slug>?purchase=…`, read and
  stripped in `web_boot.dart` before `WebUrlSync` starts.
- **Only the server's `confirm` answer unlocks or celebrates.** A return
  link carries a session id and nothing else that counts.
- Premium is the `Chessever Subscription` entitlement only
  (`subscribe_state.dart`); a collection purchase carries no entitlement.
- **Mac App Store edition (CONTRACT §9)** buys through Apple, never Stripe:
  the same dialog frame (`StoreCollectionPurchaseView`), the store's
  `priceString` only (no dollar figure anywhere in that edition:
  `collectionChannelShowsUsd`), and the phone's path in
  `store_collection_purchase.dart`: `status`, `intent` (channel
  `mac_app_store`), the `mac_col_…` product bought by `StoreProduct` through
  `MacAppStoreBilling.purchaseCollection` (never the Premium `purchase`),
  the persisted pair (`CollectionPurchaseLedger`), `claim` at 1, 2, 4, 8,
  16 s, then the celebration. The shell runs
  `storeCollectionPurchaseRecoveryProvider` once per permanent account, and
  it asks the server only for a persisted pair or an unconfirmed `mac_col_`
  transaction. It reads the RevenueCat SDK only when this Mac has bought a
  collection for the account or the SDK is already set up that session
  (`CollectionStore.sdkReady`): reading it configures RevenueCat, which a
  plain Mac App Store start never does. `checkout` and `confirm` throw
  there; `intent`, `claim` and `reconcile` throw everywhere else.
- **Copy and save rules (CONTRACT §8).** A collection detail carries
  `canCopy` and `canSave`; only an explicit `true` allows.
  `openCollectionGame` puts them on the board args (`allowGameCopy`,
  `allowGameSave`), which travel through copies, the collection's own rail
  and detached windows. The board reads `offersGameCopy` (Copy PGN, Save PGN
  to file, the PGN in Share, rail copy) and `offersGameSave` (Like, Save to
  library). Null keeps the old rule: everything but a collection game.
- **What a copy holds (CONTRACT §10).** Each game's copy level (`full`,
  `moves`, `none`) is the card's `copy`, else `copyRules.analysis`, else
  `full`; `openCollectionGame` puts them all on the board args by game id
  (`gameCopyLevels`), so the rail and detached windows read each game's
  own. `none` turns `offersGameCopy` and `offersGameSave` off. At `moves`,
  everything leaving the board (Copy PGN, notation Copy PGN, Share, Save
  PGN to file, Save to library, Like, rail copy) goes through
  `collectionCopyPgn` / `movesOnlyPgn`
  (`lib/repository/gamebase/collections/collection_copy_pgn.dart`); the
  board keeps the full analysis. Desktop reads games with `include=pgn`
  and never the `/pgn` route, so `X-Collection-Copy` is not read here.

## Consultation pairs

A board side can be a pair playing one board together: London Chess Classic
2026: Pro Biz Cup (tour `y4zMp0Kj`), a pro plus a business partner on every
side. The feed gives one string per side (`GM Nihal Sarin & Etan IIfeld`)
with no FIDE id, title, federation or rating. `tours.info.consultationPairs`
names the members: `[{side, members: [{name, title?, fideId?, fed?, short?}]}]`.

- **Additive only.** Every pair behaviour is gated on a valid map entry whose
  `side` equals the side's name (trimmed, case-insensitive). No map, no
  match or a malformed map renders and behaves exactly as before. Never split
  a name on " & " by itself: `BOSNIA & HERZEGOVINA1` is a team.
- **Identity does not change.** Standings rows, score card ids, favourites,
  score lookups and hover matching keep the raw side string. A member's FIDE
  id is display and per-member profile data only: it never becomes the side's
  `fideId` (`PlayerCard.consultationPair`, `GameCardData.whitePair` /
  `blackPair` carry the pair beside the side, never in place of it).
- **The rule is one file shared byte for byte with the phone app:**
  `lib/utils/consultation_pairs.dart` (pure Dart). Change one, copy it to
  the other (`cmp` must report no difference), keep it format-stable under
  both repos' language versions (no null-aware elements; this repo is on
  3.7), and run each repo's tests. chessever.com reads the same map in
  `src/broadcast/lib/consultation-pairs.ts`; in all three a FIDE id is a
  positive safe integer (at most 2^53 - 1) and a string one is digits only.
- **Data:** `consultationPairsForTourProvider` (`lib/desktop/state/`). Only
  ChessEver broadcast rows read a tour: `consultationPairsTourIdFor` for a
  `GamesTourModel`, `consultationPairsTourIdForSummary` for a rail row
  (`TournamentGameSummary.gameSource`). Gamebase and TWIC rows (an event name
  in `tourId`), local files and rows of unknown origin read nothing. A tour
  row `TourRepository` already read in full answers from
  `LoadedTourConsultationPairs` with no request; the rest of one frame's
  tours go out as one `tours` request for the one JSON key. A success is kept
  for the session; a failure is read again every 30 s while shown.
  `watchConsultationPairs` watches only the parsed value, so a tour without
  pairs never rebuilds its watchers.
- **No per-member data by name, and none on the pair string.** The score
  card decides whether its side is a pair before anything else and skips the
  name backfill and the ratings-by-name lookup for a pair (and while the
  event's pairs are still loading), so no member's FIDE id or rating can
  attach itself to the side. Member profiles go by the member's FIDE id.
- **Rendering** (`lib/desktop/widgets/consultation_pair_name.dart`): every
  member with their own flag and title in the surface's existing styles,
  joined by a quiet "&". Tight slots (wall, list and grid cards, event rail
  rows, compact rail standings) show short names (`GM Sarin & Ilfeld`) and
  clip the last member's name first. Roomy slots show full names: the Board
  bar (each member a tap target that opens the pair's score card, as the bar
  does), the score card header, the hover card and the standings identity
  cell (one member a line), whose opponent rows name each member too. Game
  tabs show members' flags and titles from the widths a plain side gains
  them, shedding the flags and then the titles before a short name would
  clip, down to the bare short label (`Sarin & Ilfeld`); drag chips and split
  cells show the short label. Avatars are the first member's photo and
  initials; the score card adds the second member's photo over its corner
  and one profile button per member with a FIDE id, by that id.
- **Known gaps (raw side string still shown):** a board tab's stored
  `title` (window titles, recents), and rail rows restored into a popped-out
  board window before the rail refreshes (the window payload does not carry
  `gameSource`). Library, TWIC and Gamebase cards and the database drag chip
  are not ChessEver broadcast rows, so they have no pairs to show.
- The browser build runs the same code. Fixture and tests:
  `test/fixtures/consultation_pairs_y4zMp0Kj.json` (verbatim),
  `test/desktop/consultation_pairs_test.dart`,
  `consultation_pairs_wiring_test.dart` (rail, tab, board, hover; archive rows
  read no tour) and `consultation_pair_score_card_test.dart` (no lookup by
  name).

## Forui

On demand — read `docs/agents/forui.md` before working on this area. Gist: This repo pins `forui: ^0.16.0` (`pubspec.yaml`).
forui.dev documents the latest release — check every API against 0.16 and never blind-bump forui (0.24+ removed `FThemes.zinc.dark`, which the whole shell uses).


### Confirmed match finals before the next pairing exists

`tours.info.matchPlayBracket` carries `seeds` (one `roundId` plus `fideIds`,
an ordered array of player pairs) and `results` (one `roundId`, `fideIds`,
`scores` in that identity order, `gameCount`, `winnerFideId`, and source audit
fields `sourceUrl`/`finishedAt`). A confirmed final must match the entire
loaded match's identities, terminal game count and aggregate score. Duplicate
records, partial reads, new games or corrected results invalidate it. A pause
between games is never a finalization signal. This metadata is written only
from a confirmed organizer result, not inferred from a score lead.

A validated complete seed order reserves the entire future tree immediately,
with TBD opponents and pale arrows. Published pairings fill their reserved
slots without shifting the tree; conflicting pairings are never guessed into
a slot. Planned routes are separate from winner evidence. Semifinals feed the
final directly; third place sits below the final and takes semifinal losers
through dashed arrows. Projected cards are view-only: no fake game rows,
scores, live status or board navigation. Match finals are independent of the
rest of a shared stage. Keep this contract and its SCC 12–8 regression fixture
in all three apps.
