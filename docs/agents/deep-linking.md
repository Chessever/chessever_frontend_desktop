# Deep links: one contract for every ChessEver link

The same link must mean the same thing in the phone app (`chessever-frontend/lib/services/deep_link_service.dart`, read-only reference), this app (desktop and chessever.com) and the website (`chessever-web-frontend`). When a shape changes, change the sender, the parser (`parseDesktopIncomingLink`) and their tests together; never invent a desktop-only shape for a link another client also sends or receives.

## Parsing

- Parse in the phone's priority: inbox and likes, then game, book, folder, collection, player scorecard, team scorecard, broadcast, player profile.
- Hosts: chessever.com, www.chessever.com, app.chessever.com (with `/webapp/` normalised away) and the app schemes (this build's scheme and `com.chessever.app`).
- Lichess-shaped broadcast paths arrive through rebranded PGN Site headers: `/broadcast/<tour>/<roundSlug>/<roundId>/<gameId>` is a game; without the game id it is a round whose event resolves round → tour → broadcast group.
- Player identity is the first identity-looking segment (a FIDE id with an accidental `-NN` suffix dropped, a `-reused` id verbatim, or `memorial-<16 hex>`); the next segment is the view.
- `/broadcast/hubs` and `/broadcast/settings` are this app's own tab addresses and stay workspace; editor/signin hubs, lone hub slugs and an event's `/teams` list hand off to the website, as the phone does.
- Desktop queues OS-delivered links in order and ignores a browser navigation that arrives mid-routing, where the phone supersedes with the newest tap; the end state is the same, so keep it unless the queue goes.

## Game links

- Broadcast and canonical Smart Event games share as `/games/<id>?tour=<slug>&round=<slug>`; a Smart Event UUID is never tagged `src=gamebase`.
- TWIC/Gamebase archive games share the Lichess id from the PGN Site/GameURL header when there is one, else the Gamebase UUID with `?src=gamebase`, and never carry tour/round (they are display labels there, not slugs).
- Collection games have no public address (collections CONTRACT §8).
- A game link is free to view once, as a shared game. The rows in the game lists of the opening pages add `from=openings`: the board then asks for the membership a row in the app's own lists needs, and opens the paywall by itself (`pickedGameOfferProvider`).
- Opening: `src=gamebase` tries Gamebase first, a plain id tries the games table first, and a UUID miss in one falls back to the other; an access refusal is final. The web address drops `src=gamebase` for boards opened outside the Gamebase gate on purpose, and that fallback is what reopens it.

## Opening and position links

- `/explorer`, `/positions?fen=`, `/openings/<ECO>` and the older `/analysis?explorer=1` open a new board on that position with its Explorer panel showing (`openPositionBoard`), also in the apps. `moves` holds SAN or UCI moves.
- `/play?moves=` or `?fen=` opens a board on that position with its Play from here dialog. The opening pages use it. Starting the game is checked like any other (`admitDesktopPlay`).
- On chessever.com the Worker answers `/openings...` and the bare `/explorer` with the opening pages before the app starts (`docs/agents/web.md`). Any other `/openings/...` address belongs to the website.

## Browser addresses

- Every address `desktopWebLocationProvider` emits must reopen to the same surface.
- `WebUrlSync` writes the address in the microtask after the click's state change; nothing may wait for data. An event opened before its slug is known is first written as `/broadcast/<title-slug>/<groupId>` (`provisionalEventPath`) and then replaced in place by the canonical address.
- A new screen, tab, game, event, broadcast, player, collection, article, rankings page or position search pushes; canonicalization, in-page sections, rounds, filters, dates, paging, anchors and same-board updates replace (`shouldReplaceWebHistoryEntry`).
- Real browser history is tested with `flutter test --platform chrome --wasm test/web_browser/event_workspace_back_test.dart`.

## Reports search and filters

- Prepare: `lib/desktop/state/prepare_location.dart` is the codec. `/players` is the list, `/players/<fideId>-<name>` one player, with `tab` (`accounts`, `games`, `build-tree`), `source`, `range` (`1y`, `6m`, `90d`, `30d`) and `tc`; defaults are left out. Tabs push a history step, filters replace. `/players/<fideId>` without a name stays the phone's link to the public profile.
- A Prepare address never carries what its owner typed or imported: the name is ChessEver's (not the renameable display name), a source is its platform and position (`lichess-2`, `pgn`), and a player without a FIDE id is `/players/saved`, which reopens the last one open in that browser. The browser title follows the same rule. A link to a player the reader has not saved opens the public profile and saves nothing. Tests: `Prepare addresses` in `test/desktop/desktop_web_location_test.dart`.
- `lib/desktop/reports/reports_query.dart` is the canonical Reports address codec (`parseReportsQuery`, `reportsQueryUri`), pure Dart with no imports. The phone's `lib/screens/for_you/discovery/models/reports_address_codec.dart` is a byte-for-byte copy, so change it here first and then copy it there; the contract is the phone's `docs/reports_search_contract.md`.
- Path `/app/reports[/<type>|all]`: one type in the path, `all` when narrowed otherwise, bare when nothing is selected; an unknown or retired type (`deadlock`) opens All.
- Keys: `q` (at most 200 characters and 16 distinct words counted after the server's fold), `types` (only when several), `player` (FIDE id), `color` and `presult` (`win,draw,loss`; both need `player`), `result` (`white,black,draw`), `tc` (`standard,rapid,blitz`; `classical` reads as `standard`; all three is omitted), `eco` (codes, families, ranges, `?`; at most 100), `elo` (`lo-hi`, open ends; 0 and 3500 are no bound), `basis` (`max`, only with a bound), `date` or `from`/`to` (inclusive UTC days), `fed` (three letters), `title` (one to four letters), `event` (the event's tour ids, case kept).
- Each key is validated on its own, defaults are omitted and a bad value is dropped without voiding the rest. Player and event names are display data, looked up on arrival, never in the address. Tests: `test/desktop/reports_query_test.dart`.
