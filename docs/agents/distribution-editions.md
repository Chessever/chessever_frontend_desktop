# Distribution editions

All editions build from `main`: four website downloads (macOS Apple Silicon,
macOS Intel, Windows, Linux), the Mac App Store edition, the Microsoft Store
edition (below), and the browser build at chessever.com.

The two macOS editions share code but behave differently. Only
`scripts/build_mac_app_store.sh` sets `MAC_APP_STORE=true` together with the
native `CHESSEVER_APP_STORE=YES`. In Dart, every difference goes through
`isMacAppStore` (`lib/desktop/services/mac_app_store.dart`), which is false in
every website build. Never apply store sandbox, billing or sign-in behavior to
the direct downloads, and never send the store edition down a website path.

| | Website downloads | Mac App Store edition |
|---|---|---|
| Apple sign-in | Supabase-hosted Apple OAuth in the default browser, back through `SupabaseOAuthLoopback` | Native Sign in with Apple sheet (`signInWithIdToken`); guideline 4 forbids leaving the app |
| Google sign-in | Loopback OAuth in the default browser | Same flow inside an `ASWebAuthenticationSession` sheet (`DesktopAuthBrowser`, `DesktopWebAuthBridge.swift`) |
| Subscriptions | Stripe Checkout via chessever.com; cancelling goes to the web account page | RevenueCat App Store purchases (`MacAppStoreBilling`), same account and `Chessever Subscription` entitlement as mobile; Stripe checkout throws. `/premium` shows `MacAppStorePlans`, and no link reaches the website's checkout |
| Updates | `desktop_updater` and the Settings Updates card | The App Store; updater and its UI are off |
| Engines | Bundled or downloaded into Application Support | Sealed helpers in `Contents/Helpers` only (`macAppStoreBundledPath`); nothing is extracted, downloaded or discovered elsewhere |
| Files | Unsandboxed | App Sandbox; user-picked files kept via `MacSandboxFilePicker` bookmarks |
| Other downloads | Settings, About and the marketing pages link every edition and phone store | None: `storeEditionHiddenPages`, `storeEditionDocument` and `isBlockedInStoreEdition` leave them out (guidelines 2.3.10, 2.4.5) |
| chessever.com links | Open in the browser | Never open: any page of ours can carry a sale. The app shows its own copy (`showLegalPage`, site-page tabs) or leaves the link out, and the Inbox drops messages that sell (`hiddenInStoreEdition`) |
| Wrong-chip check | A package for the other chip offers the right download | Off: one package holds both (`detectMacOsChipMismatch`) |
| 3D board camera | Depth View follows the reader's head | Off (`board3DUsesCamera`); no camera entitlement or usage text |
| Terms of Use | The website's text, word for word | `_terms` in `store_edition_pages.dart`: Apple billing only, no trial, Lifetime or affiliate section. Change both when the website's billing terms change |
| Guests | Sign-in required after 28 days | Reminded once a week, never required (guideline 5.1.1(v)) |
| Referrals, points, gifts | In Settings, Profile and `/gift` | Left out |
| Signing | `Release.entitlements`, Developer ID | `AppStore.entitlements` (+ `AppStoreHelper.entitlements`), store profile |
| Feedback, analytics | Screenshot on by default | Screenshot off, feedback needs a session, ad consent denied |

The browser build is gated by `kIsWeb`. It signs in with Supabase-hosted OAuth
redirecting back to the page (PKCE), because a tab cannot run a loopback
server. Check `kIsWeb` before `isMacAppStore` so native builds keep their
branch.

## When a change touches sign-in, billing, updates, engines, files, entitlements, feedback or analytics

- Keep the `isMacAppStore` branch and test both editions.
- A new capability (camera, microphone, network server, a new helper binary)
  is denied in the store edition until it is added to `AppStore.entitlements`.
  App Review sees every entitlement, so add it with a justification or hide
  the feature when `isMacAppStore` is true.
- Do not put "Mac" or "macOS" in the store listing's name, subtitle or
  screenshot captions (guideline 5.2.5). The listing name is "ChessEver".

- `purchases_flutter` (RevenueCat) is for the store edition only; never initialize it in website or Windows builds.

## Microsoft Store edition

An MSIX package of the Windows app. Only `scripts/build_microsoft_store.ps1`,
run by `microsoft-store.yml`, sets `MICROSOFT_STORE=true` and the native
`CHESSEVER_MICROSOFT_STORE`; in Dart ask `isMicrosoftStore`
(`lib/desktop/services/microsoft_store.dart`), after `kIsWeb`. It behaves like
the website's Windows app except:

- **Data:** its own executable (`ChessEverStore.exe`) and company name
  (`ChessEver LLC`), so its own data folders. Windows redirects a folder into
  the package only when its first part does not exist in the real AppData.
  Under `ChessEver` the data of a reader who also has the website edition would
  outlive an uninstall, and with the same product name both programs would
  write one database. Web views keep their files in the package too
  (`main.cpp`).
  Data of an installed website edition therefore does not carry over.
- **Updates:** the Store; no updater, no Updates card.
- **Engines:** Stockfish, Leela and Maia start inside the read-only package.
  Pins: `scripts/prepare_microsoft_store_engines.py`, the same as
  `engine_catalog.dart`. Nothing executable is downloaded or written to disk.
- **Links:** `chessever://` and `.pgn` come from `windows/msix/AppxManifest.xml.in`,
  not the registry. Its hand-over port is 47685.
- **Notifications** use the package's own id; a packaged app may use no other.
- **Current folder** is a system folder, so give every plugin an absolute path.
- **Hidden:** our installers, other stores (Store Policies 10.1.5), gifts (sold
  without an account, 10.8.2) and the camera. Capabilities are `internetClient` and `runFullTrust` only.
- **Purchases:** the website checkout, allowed only while the Store lists the
  app outside Games (10.8.1). An app can never change between Games and another
  category after its first publication.

The package version is `x.y.z.0`; the Store keeps the fourth number.

## Store releases

Procedure: `docs/ci/github-actions-release.md`. The App Store workflow
uploads and submits with `releaseType=MANUAL`; never add automatic release
after approval. Do not cancel a pending review unless the operator chooses
replacement. Keep App Store signing assets separate from Developer ID assets,
and out of source, Dart defines and artifacts.
