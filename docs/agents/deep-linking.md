# Deep linking — one contract for every ChessEver link

Desktop mirrors the phone's deep-link architecture
(`chessever-frontend/lib/services/deep_link_service.dart`, read-only
reference — the phone is not changed by desktop work) inside this repo.
The same link must mean the same thing in the phone app, this app
(desktop and the browser build at app.chessever.com) and the website
(chessever_web_frontend). When a shape changes, change the sender here,
the parser here, and the tests here together; never invent a desktop-only
shape for a link another client also sends or receives.

## Intake layers (desktop)

1. OS, launch-argument and Inbox delivery:
   `DesktopAttachmentDelivery` (desktop_web_navigation.dart) queues links
   in order until the shell is ready and coalesces an identical URI
   delivered twice within 2 s, then calls `openDesktopAttachment`.
   Billing return links are the one exception, handled in desktop_main.dart.
2. Classification: `desktopAttachmentLocation` decides workspace (opens
   in-app), website (opens in the browser over chessever.com) or null
   (not ours / public account pages stay in the system browser).
3. Workspace routing: `_openWorkspaceLocation` handles the desktop-only
   workspace kinds first (calendar, countrymen, favourites, explorer
   openings/positions, likes panes, inbox, analysis positions with
   fen/ply/flip), then delegates every remaining shape the incoming
   parser recognises to `DesktopDeepLinkRouter.handle`.
4. Browser history (app.chessever.com reloads and Back/Forward) enters
   through `openDesktopWebLocation`, which classifies the path the same
   way and then runs the same workspace routing with
   `browserNavigation: true`. Browser revisits bypass the router's
   duplicate guard; OS delivery does not.

The phone supersedes a still-routing link with the newest tap
(generation counter). Desktop instead queues OS links in order (the
final visible state is still the newest link) and ignores a browser
navigation that arrives while another link is routing. Same user-visible
end state, different mechanism — keep it that way unless the queue goes.

## Parser and dispatch priority

`parseDesktopIncomingLink` (desktop_deep_link_router.dart) is the single
parser for game/broadcast/book/folder/collection/scorecard/profile
shapes, in the phone's priority: inbox and likes (desktop extras, in the
phone's own shapes), then game, book, folder, collection, player
scorecard, team scorecard, broadcast, player profile. Hosts: chessever.com,
www.chessever.com, app.chessever.com (with the /webapp/ prefix normalised
away) and the app schemes (this build's scheme and com.chessever.app).

Recognised shapes beyond the obvious paths:

- Lichess-shaped broadcast paths (rebranded PGN Site headers travel
  this way): /broadcast/<tour>/<roundSlug>/<roundId>/<gameId> is a game;
  /broadcast/<tour>/<roundSlug>/<roundId> is a round-only target whose
  event is resolved round -> tour -> broadcast group when it opens.
- /broadcast/<slug>/<id>/round/<roundId> preselects that round.
- A broadcast link's tab query parameter selects the detail segment
  (standings/players -> Standings; other segment names by value).
- A game link's fen query parameter (validated, normalised like browser
  navigation) opens the board on that move when the move is in the game.
- Player identity is the first identity-looking segment (a FIDE id with
  an accidental -NN suffix dropped, a -reused id verbatim, or a
  memorial-<16 hex> id); the segment after it is the view (games, events,
  news, overview, or About by default). Plain memorial slug route ids keep
  desktop's last-segment fallback.

Web-only broadcast pages hand off to the website, as the phone does:
editor/signin hubs, a lone kebab-case hub slug, and an event's /teams
list. Hubs and settings are NOT web-only here: /broadcast/hubs and the
older /broadcast/settings are this app's own tab addresses
(`desktopWebListKind` parses them before the deep-link parser) and must
stay workspace. Settings is written as the phone's /app/settings and
/app/settings/board; the Worker redirects /broadcast/settings and
/settings there.

## Game links: senders and resolution

Senders (`buildGameShareUrl` in game_share_utils.dart, wrapped by
`buildDesktopGameShareUrl` in desktop_share_actions.dart):

- Broadcast/supabase games: /games/<id>?tour=<slug>&round=<slug>.
- Canonical Smart Event rows (source gamebase, UUID in the games table):
  the same plain form, tour context kept. The wrapper checks this before
  the shared builder so the UUID is never tagged src=gamebase.
- Saved analyses: the source game's id (the model's sourceGameId when no
  SavedAnalysisData is at hand).
- TWIC/gamebase archive games (the player-profile Games tab reads TWIC):
  the Lichess id from the PGN Site/GameURL header when the PGN carries
  one (broadcast or direct URL, lichess.org or rebranded chessever.com),
  else the gamebase UUID tagged ?src=gamebase. Tour/round here are
  display labels (event name, ECO), never real slugs, so they stay out.
- Collection games have no public game address (CONTRACT §8) — null.

Resolution (`DesktopDeepLinkRouter._openGame`): src=gamebase opens
through the Gamebase API first, a plain id through the games table
first, and a miss in either store falls back to the other (UUIDs only —
the phone's fallback, mirrored both ways). An access refusal is final
and never falls back. A broadcast game opens with its round's rail
context (eventGamesKey), like a tournament open; an archive game opens
standalone, like the phone. The web location builder drops src=gamebase
for boards opened outside the Gamebase gate on purpose (a reload must
not put a free-opened game behind the gate); the fallback above is what
makes that plain address reopen correctly.

## Round-tripping

`desktopWebLocationProvider` builds every tab's browser address;
everything it emits must reopen through the layers above to the same
surface: game paths (`/games/<id>` with `src`/`combined` when needed, or
`/analysis` for scratch/local/collection boards; incoming `fen`/`ply`/`flip`
links still seek on load without being re-emitted on moves or flips),
broadcast paths with /round/<id> and ?tab=, player paths with their
section suffix. The round a detail tab names lives in
`desktopWebRoundByTabIdProvider` (active_tournament.dart) and is written
by both link openers (router and browser navigation) through the same
sticky userSelectedRoundProvider.

### ChessEver database search

`/databases/twic` carries the tab's advanced search
(`databaseGameSearchByTabIdProvider`, `lib/desktop/state/database_game_search.dart`)
as `player=<gamebase uuid>`, `opponent=<uuid>`, `color=white|black`,
`from=<year>`, `to=<year>`, `event=<text>`, `result=win|loss|draw|decisive`
(Player A's side), `eco=<code or opening name>` and
`tc=classical|rapid|blitz|online`. Reopening it restores the search in the
same tab and looks the player names up by id; the bare address ends it.
The plain name box is not part of the address. Each search pushes; the
names arriving change nothing in the address. Tests:
`test/desktop/database_game_search_test.dart`.

## The address follows the click (browser)

`WebUrlSync` (lib/web/web_url_sync.dart) writes the address in the
microtask after the state change that a click makes, so the bar changes
in the frame of the click. Nothing may hold it back until data loads.
An event opened from Home does not know its `/events/<slug>` address
until the catalog answers, so it is first written as the group's
broadcast link (`provisionalEventPath`: `/broadcast/<title-slug>/<groupId>`
with `/round/<id>` and `?tab=`), the share form the phone opens (L4) and
the website redirects to the event page. The canonical address then
replaces that entry through `eventCanonicalizationProvider` (no extra
Back step). Sections and rounds picked while it resolves refine the same
entry. Opening a game before it resolves (`preserveOpeningEventForBack`) and the
catalog-timeout fallback to the broadcast workspace also take that entry's
place. Back or Forward to a provisional entry returns to the tab that still
holds the event (loading or loaded), else reopens the address; it never
restores a half-loaded preview. `?tab=schedule` and `?tab=news` on a
broadcast link open those sections (app and Worker).

Push vs replace: a new screen, tab, game, event, broadcast, player,
collection, article, rankings page, or position search pushes. Replaced
in place: canonicalization (event slug, news slug, provisional event
address), in-page tabs/sections, rounds, filters, dates, periods, paging,
anchors, and same-board updates (`shouldReplaceWebHistoryEntry`).

## Tests

- test/desktop/desktop_deep_link_router_test.dart — game link parsing
  (src, fen).
- test/desktop/desktop_deep_link_incoming_test.dart — incoming dispatch
  shapes (Lichess-shaped, round, tab, player identity).
- test/desktop/desktop_attachment_location_test.dart — workspace vs
  website classification and OS delivery queue.
- test/desktop/desktop_web_location_test.dart — address round-trips,
  Settings links, the provisional event address.
- test/web_browser/event_workspace_back_test.dart (`flutter test
  --platform chrome --wasm`) — real browser history: pushes, in-place
  replacements, Back/Forward.
- test/desktop/desktop_share_actions_test.dart and
  test/screens/chessboard/utils/game_share_utils_test.dart — sender
  shapes, including the TWIC player-profile case (Trello #1517).
