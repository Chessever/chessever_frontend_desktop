# gamebase-proxy

Supabase Edge Function proxy for Chessever Gamebase API requests.

The Flutter desktop release path calls this function instead of compiling the
upstream Gamebase API key into the app. The function forwards only an allowlist
of Gamebase routes and injects `GAMEBASE_API_KEY` server-side.

## Required Secret

Set the upstream key as a Supabase function secret:

```bash
supabase secrets set --env-file /path/to/gamebase-secret.env
```

The env file must contain:

```text
GAMEBASE_API_KEY=...
GAMEBASE_CLIENT_ANON_KEY=...
```

Do not pass `GAMEBASE_API_KEY` to Flutter release builds.
`GAMEBASE_CLIENT_ANON_KEY` is the public production key used by the apps. Set it
explicitly to keep caller validation independent of platform-generated runtime
keys, and update it together with the apps' public configuration.

## Deploy

```bash
supabase functions deploy gamebase-proxy --project-ref oelbsuggrzyqwzmvidju --no-verify-jwt --use-api
```

Gateway JWT verification stays disabled, as pinned in `supabase/config.toml`.
It rejects legacy public project keys after the ES256 migration. The function
checks the public project key; Gamebase verifies account tokens and permissions
for all member/viewer operations. The route allowlist never exposes staff ingest
or admin endpoints. Rewarded requests forward the user's bearer and short-lived
rewarded session so the service can validate their bound access grant.

## Opening pages

The opening pages on chessever.com send `x-chessever-source: openings`. The
function passes exactly this value on and drops any other. Gamebase then ends a
filtered move count after 20 seconds with a 503 and `Retry-After`.

## Player download previews

Deploy the Gamebase preview access checks first. The edge function filters
requests and forwards the bearer. Gamebase verifies it before looking up the
player or reading the preview cache.

- `GET /api/player/{uuid}/download-preview`
- `GET /api/player/fide/{fideId}/download-preview` (6 to 10 digits, excluding all zeros)

Send the project key in `apikey` and the signed-in user's Supabase access token
in `Authorization`. No query parameters are accepted. The browser origin is
`https://app.chessever.com`. Native requests omit Origin and require the same
credentials. The origin check alone cannot authenticate a native app.

The upstream requires the first-party key and a verified non-anonymous account
from the primary project. Both paths share one Redis quota per account and an
overall cap. Responses are private and clients should respect `Retry-After` on
429 and 503. A signed-out client can skip the preview.

## Member routes

Most routes are anonymous reads behind the server key. The book-publishing
routes (`/api/library/authors`, `/api/library/folders/{id}/book`, its `cover`
and `author-photo`) act for one signed-in member: the function forwards the
caller's own Supabase bearer upstream, Gamebase verifies it and checks that the
folder is theirs, and the answer is `private, no-store`.

None of these routes can publish. Gamebase keeps every submission a private
draft until a ChessEver superadmin approves it from chessever.com/account.

## Collections console & superadmin review (CONTRACT §11)

The desktop and web apps host both the author's publishing workspace ("My books")
and the superadmin review queue ("Review queue") over the `/api/superadmin/...`
member routes:

- `GET /api/superadmin/me`
- `GET`, `POST /api/superadmin/collections`
- `GET`, `PATCH /api/superadmin/collections/{id}`
- `POST /api/superadmin/collections/{id}/{submit,publish,request-changes,unpublish,archive,restore,import}`
- `POST`, `DELETE /api/superadmin/collections/{id}/{cover,author-photo}`
- `PUT /api/superadmin/collections/{id}/sections`
- `GET /api/superadmin/collections/{id}/{games,stats,audit}`
- `GET /api/superadmin/collections/{id}/games/{gameId}/pgn`

Every route forwards the signed-in member's own Supabase JWT upstream and is
never cached. Gamebase verifies the token and enforces role and ownership:
publishers only ever see and edit their own books and cannot approve (`403`),
while superadmins (the `superadmin` roster or verified `app_metadata` marker)
can inspect any submission and approve (`publish`) or send it back
(`request-changes`). Unreviewed staff routes (author grants, event bindings,
game video moderation) stay closed on this proxy.

## Viewer routes

Published collections are read through `/api/collections/...`, and only the
routes the app calls are open. The catalog, the author list and the books
bound to an event are anonymous reads like the rest. A collection itself, its
games and its players are *viewer* routes: a Premium collection opens only
for an entitled account, so the function forwards the caller's bearer when it
names an account (a token with a `sub`; the app's public key is not a
viewer), passes a `Cache-Control: no-cache` re-check along (sent right after
a purchase), and answers `private, no-store`. A slug is letters, digits,
dashes and underscores. Counting a read (`POST .../view`) is anonymous;
starring (`PUT .../star`) is a member route.

No route here publishes a collection: publishing is the member routes above,
setting an author's offer is the two console routes for one book, and
approval is the superadmin console.

A function deployed before these routes existed answers `route_not_allowed`
(or `method_not_allowed` for PUT and DELETE). The desktop app reads that as
"publishing is not available here yet" and still lets a folder be deleted.

## Next-move predictions and polling

`POST /api/next-move` and `POST /api/toby-performance` (Toby's level estimate
for Game Reports, polled the same way on 202) are viewer routes: Gamebase decides from the caller's
bearer whether the answer is theirs to see. The function relays `Retry-After`
(exposed to browsers) so clients pace their polls, and never relays or exposes
`X-Prediction-Cache`, which would tell one reader what others looked at.

The apps send players, dates, the kinds of ratings and the live games list's clocks to Toby only
while an answer of `/api/next-move` carries `X-Toby-Player-Fields: on`. That is
the switch for Toby 2.3, without an app release. Turn it on only once Gamebase
accepts `game.whiteFideId`, `game.blackFideId`, `game.date`,
`game.whiteRatingKind` and `game.blackRatingKind`, and runs Toby 2.3; off again with `supabase secrets unset TOBY_PLAYER_FIELDS`:

```bash
supabase secrets set TOBY_PLAYER_FIELDS=on --project-ref oelbsuggrzyqwzmvidju
```

Browsers may reuse a CORS preflight for ten minutes (`Access-Control-Max-Age:
600`), so a poll costs one request instead of two. When a caller hangs up
before its answer has been relayed in full (a board moved on during a long
poll), the function aborts the upstream request too. This is best effort and
depends on the runtime reporting the hang-up; Gamebase also drops a reader's
old position when the same board asks for a new one.

The request handling lives in `handler.ts` so it can be tested without a
server: `deno test` in this directory runs every test.
