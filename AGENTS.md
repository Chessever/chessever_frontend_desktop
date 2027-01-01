# chessever_frontend_desktop

ChessEver's desktop app (macOS Silicon and Intel, Windows, Linux, plus a Mac App Store edition) and chessever.com, which runs the same `lib/desktop/` shell as Wasm. The phone app (`Chessever/chessever-frontend`) is the domain reference. Both repos are public.

## Working rules

- Do not run `flutter build` or `flutter run` to check your work; the owner runs the app, and builds belong to the release workflows. Use `flutter analyze` and `scripts/quick_tests.sh`.
- Browser tests need the SQLite module served first: `python3 test/web_browser/serve_wasm.py`, then `flutter test --platform chrome --wasm <file>`.
- Work on `main` unless given a branch; push or open a PR only when asked.
- Every commit that changes shipped code bumps `version:` in `pubspec.yaml`, patch and build together (`20.27.6+276` → `20.27.7+277`), with the version at the end of the subject (`Fix X (20.27.7).`); docs, test, CI and tooling commits are exempt.
- Every value compiled into the app is recoverable from the binary with `strings`, so a credential with write, send or admin rights lives only server-side, and the `# - .env` asset line in `pubspec.yaml` stays commented out.
- `.env.example` is committed and public, so it holds only values that already ship in the app; a pushed secret is burned and can only be fixed by rotating it at the issuer.
- Do not name internal infrastructure (server IPs, admin paths, chat IDs, staff usernames) anywhere in this public repo.

## Tests

- Before a push run `scripts/quick_tests.sh` (usually under a minute): the tests your change affects plus the core set in `test/ci/core_tests.txt`. Green means push and merge. Do not wait for GitHub, and never run the whole suite on this Mac.
- Never run mutation loops or "prove it fails on old code" reruns locally. Reviewers read the diff and run at most one focused file (`scripts/quick_tests.sh <file>`), never full suites locally.
- GitHub runs everything after a merge to `main`; it blocks neither merging nor deploys. If it goes red, whoever merged last fixes it before their next merge: fix the code, or delete the test if it no longer guards anything. There is no list of accepted failures. `scripts/ci_tests.sh` runs it for a pushed branch when a change is risky.
- Add a test for a real bug that reached users, or for logic where a mistake costs money, access or data: checkout and plans, sign-in, saved games and sync, URLs and Back, event pages loading, live games, the updater. Put it in an existing file.
- Do not test looks, sizes, positions, wording, trivial code, or source files read as text. No screenshot tests.
- Test logic with plain `test()`. A `testWidgets` test is the exception: at most 60 files have them, and a new main screen gets one line in `main_screens_smoke_test.dart`. Check what the user gets, not which method was called; find widgets by key or type; use fake time, never a real wait.
- `BUDGET` in `scripts/ci/run_tests.py` caps test files, widget test files and total test time, and the checks fail above it. Merge or delete tests to get back under it; do not raise it.
- Test files run combined in shared processes. One that cannot share says why in a `// test-bundle: alone (why)` line.

## Hazards

- Do not touch `DesktopUpdaterService` or `third_party/desktop_updater` unless asked; installed clients depend on it, and new callers use only its public API.
- Release names and retention (`KEEP_LAST_N=1`, `KEEP_RELEASES_PER_PLATFORM=1`) are frozen because installed clients poll by them: read `docs/agents/release.md` first.
- Local chess database writes must go through `LocalChessDatabaseRepository._runLocalCacheWriteQueued` on the open connection; a second SQLite handle gets `SQLITE_BUSY`.
- Never list the Linux Stockfish binary in `pubspec.yaml`; it would add ~100 MB to every mac and Windows download (`docs/agents/engine.md`).
- Store-only behavior goes through `isMacAppStore`, and `kIsWeb` is checked first (`docs/agents/distribution-editions.md`).
- Deploys and releases are manual GitHub Actions runs from `main`; "push live" means web only, and pushing `chessever-web-frontend` `main` deploys its backend to production (`docs/agents/web.md`, `docs/ci/github-actions-release.md`).
- Shared features ship to desktop and the browser in the same change: use `lib/utils/host_platform.dart` instead of `dart:io` `Platform` (it throws in the browser), import FFI packages through `lib/web/shims/`, and record real gaps in `docs/web_build_feature_parity.md`.
- `supabase/` here is live production (`oelbsuggrzyqwzmvidju`): this repo owns the functions in `supabase/functions/` (gamebase-proxy, delete-account, account-data-cleanup, apple-*, creator-youtube-avatars, rewarded-web) and the migrations beside them. Deploy with `supabase functions deploy <slug> --project-ref oelbsuggrzyqwzmvidju --no-verify-jwt`, not through the MCP tool or dashboard, which default to `verify_jwt = true` and make the gateway reject callers before the function runs. Other functions belong to other repos; see `docs/agents/edge-functions.md` in `chessever-frontend` before touching one.
- Desktop chrome uses the forui wrappers in `lib/desktop/widgets/`, not Material, because Material `Tooltip` asserts on tab switches (`docs/agents/desktop-ui.md`).

## Files copied byte for byte with the phone repo

Change one, copy it to `chessever-frontend` and run its test in both, and bump the phone repo's `pubspec.yaml` version too (it follows the same rule): `lib/desktop/services/prep_cloud_sync.dart` (the phone's `lib/screens/my_prep/services/prep_cloud_sync.dart`), `lib/utils/fide_time_control_pool.dart`, `lib/utils/consultation_pairs.dart`, `lib/utils/match_time_control_segments.dart` and `lib/repository/library/saved_game_order.dart`.

Never copy these four, which share a name with the phone's but have diverged; port a change by hand: `lib/repository/library/library_game_event.dart`, `knockout_round_name.dart` and `knockout_stage_parser.dart` in `lib/screens/tour_detail/bracket/utils/`, and `test/fixtures/knockout_round_names_corpus.json`.

`lib/desktop/reports/report_time_control_bonus.dart` is the phone's `lib/utils/time_control_bonus.dart` apart from header, import and formatting; port changes both ways.

`lib/utils/report_progress_pace.dart` holds the same numbers and curve as the phone's `lib/screens/chessboard/game_review/game_report_progress.dart`; change both together.

The performance card tells the same story in both apps: `performance_event.dart` and `performance_story.dart` in `lib/screens/standings/performance/` follow the phone's files of the same names, and `lib/desktop/performance/performance_picture.dart` its share pictures (`docs/agents/performance-card.md`). Port a change of wording, places or colors both ways.

## On-demand docs (read before working in the area)

- chessever.com repo ownership, parity, deploy: `docs/agents/web.md`
- Link shapes shared with the phone and website: `docs/agents/deep-linking.md`
- Website downloads vs Mac App Store edition: `docs/agents/distribution-editions.md`
- Release names, retention, stranded macOS builds: `docs/agents/release.md`
- forui chrome, reserved shortcuts: `docs/agents/desktop-ui.md`
- Stockfish bundling: `docs/agents/engine.md`
- Prep profiles, Repertoire, Smart Events sync: `docs/agents/cloud-sync.md`
- Rating changes, event names, consultation pairs: `docs/agents/broadcast-rules.md`
- Knockouts, match play, round order: `docs/agents/knockouts.md`
- A player's run through one event: `docs/agents/performance-card.md`
- The About page of an event, its three views and the head to head on it: `docs/agents/event-about.md`
- Paid collections: `docs/agents/paid-collections.md`
- Past winners in an event's About: `docs/agents/past-winners.md`
