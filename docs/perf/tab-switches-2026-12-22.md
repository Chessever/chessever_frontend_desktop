# Tab switches · 22 December 2026

Longest gap between frames when a tab is switched, median, on chessever.com: signed in, five or six tabs on the finished Titled Tuesday event, M4 Max at 120 Hz.

| | 23.19.28 | 23.19.38 |
|---|---|---|
| Board to board | 186 ms | 50 ms |
| Event to board | 144 ms | 47 ms |
| Board to event | 83 ms | 34 ms |

**What helped:** hidden tabs no longer rebuild with the shell; names are cleaned once and knockout checks skip other events; a board keeps its games list and Explorer when its tab is hidden.

**What a hidden board must not do.** Keeping a part mounted also keeps it fetching: a live move or a replay moves hidden boards too. The Explorer is therefore told nothing new until its board is in front (`inFront` in `notation_opening_panel.dart`), and a test counts its requests. Do the same for anything else that stays mounted.

**Tried and not shipped** (branch `perf/board-updates-less`)
- Reusing unchanged rows of the games list and the toolbar of the board being left cut widget updates per switch from 4,087 to 2,414. Board to board went from 57 to 52 ms, the other switches did not get faster. The number of rebuilt widgets is a poor guide to the time they take.
- A lighter `forui` tooltip: about a fifth of the toolbar's updates, estimated at under 1 ms a switch.
- Dropping comments before `resolveFinalPositionFromPgn` parses a game: 35% faster with the same positions in 60 generated games, about 6 ms once per first board opening.

**What is left** is about 25-35 ms of Dart spread over hundreds of functions, because showing a board updates its whole page. Going well below 50 ms means splitting `_BoardPaneContent` so that each part listens only to what it shows. That is a large change to the most used page, on the desktop apps too.

**Measuring:** `scripts/perf/web_frames.mjs`. Compare runs on the same charge and load, switch between two boards that are really different tabs, and count network requests as well as frames.
