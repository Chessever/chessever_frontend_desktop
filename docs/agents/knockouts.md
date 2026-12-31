# Knockouts and match play

These rules exist in three copies: here, the phone (`chessever-frontend`) and
the website backend (`chessever-web-frontend`). Change one, change all, each
with its tests.

## Match-play rounds

A match-play round is a knockout round where one player pair has two or more
games inside one source round. Speed Chess Championship publishes a whole
stage in one round: games 1 and 2 of every match as 0-move `*` shells, then
each match grows to about 200 boards. Only such rounds change; every other
round and view renders as before.

- Gate: the event is a knockout (`knockoutTournamentStateProvider`) and
  `isMatchPlayRound`. Callers opt in.
- Identity: unordered FIDE-id pair, else normalized name pair. Never
  `board_nr` (the ingest renumbers it every cycle) and never PGN `[Board]`.
- Game index: PGN `[Round]` `S.NN` → NN, `S.SET.G` → (SET, G). Rail rows have
  no PGN, so there: finished games by last move time, then the game in play,
  then shells by board number, then id.
- Side A is White of game 1 and stays first in header, rows and cards, never
  swapped to the leader. Each player shows a colour square
  (`MatchPlayColorMark`); grid cards turn the board.
- Score: A–B over every finished game of the round. Live only with a move and
  no result; a shell is never live and shows no start time.
- Order: live matches, then played ones newest first, then the rest in
  bracket order. Inside a match: in play, finished newest first, shells.
- Focus-follow (`decideMatchPlayFocusFollow`): when the board's game is
  finished and a later game of the same match gets its first move while the
  reader watches, open it in that tab. Once per transition; never on first
  load, never after the reader opened an older game while a newer one had
  started, never with unsaved analysis. Only for a reader who saw a move and
  then the result arrive in this tab (`observeWatchedGame`, shared with the
  round follow in `live_round_board_follow.dart`).
- Data: the rail reads the whole round (up to
  `kEventRailMatchPlayRoundLimit`) once its rows repeat a pairing; the Games
  tab merges named shells into stage rows (`hasMatchPlayPairing`).
- Code: `lib/desktop/knockout/match_play.dart`, tested in
  `test/desktop/match_play_knockout_test.dart`. Backend copy:
  `src/broadcast/components/knockout.ts`. Phone:
  `knockout_match_detector.dart`, `games_tour_flattened_layout.dart`. Check
  against SCC XI (tour `fqCjSUpE`, round `60IswAYI`).

### Time-control segments

For matches that change clocks between games (SCC 5+1, 3+1, 1+1):
`lib/utils/match_time_control_segments.dart` (pure Dart, byte for byte the
phone's) cuts a match's played games into runs by PGN `TimeControl` and
scores each run. It is active only with two or more runs and no clock coming
back; an unknown clock on a played game turns it off, and shells are skipped.
`lib/desktop/knockout/match_time_controls.dart` reads the tag once per played
game. The rail draws a divider before each run and the Games tab header adds
one line of segments. Fixture:
`test/fixtures/scc_2026_r16_caruana_sindarov.json`.

## Stages in more than one tour

- The Games tab shows a stage of another tour (Semifinals and Finals as two
  tours) beside the selected one, but never the Women's knockout on the Open
  page or the other way round (`isKnockoutStageOfSection`, which reads the
  event's own name and the part after "|" apart). A knockout left without other
  stages is cut into its own by round name, and its named pairings stay listed
  while the stage is open. The phone and the
  Bracket tab separate every lane; the Games tab only this one, because pairs
  like "Preliminary | Main Event" belong together here.
- A stage lists a board once it is played. Pairings are often published minutes
  before the first move, and the event refresh reads no positions, so
  `begunTourGamesProvider` carries which loaded pairings have begun, out of the
  refresh that runs anyway.
- A stage beside the selected one is read every 45 seconds. When the live list
  names a round of it without a board in play here, that round alone is read
  after about 2, 6 and 15 more seconds until it has one
  (`lookForStartedRounds`). No polling at a faster rate and no channel for it.

## Stages and round order

Reference event: Turkish Championship 2026 (tour `iSldnVU7`), with
"<Stage> | Game N" rounds, a Turkish tiebreak round, empty stray rounds and a
third-place match inside Finals.

- Round names in every language follow the hub contract
  `_hubs/chessever/contracts/knockout-round-names-contract.md`.
  `knockout_round_name.dart` and
  `knockout_stage_parser.dart` (under
  `lib/screens/tour_detail/bracket/utils/`) have diverged from the phone's
  (a Grand Final reset is a lane here and a leg there): port changes by hand,
  never copy the files. Text is folded (case, diacritics, ё), split at `|`, `:`,
  spaced dashes or a `.` before a word, and read against one stage and leg
  vocabulary. A known stage before a separator owns the round; an unknown
  prefix becomes `custom:<prefix>`; a bare leg joins the stage its players met
  in or whose time holds it, never an "Other pairings" pile. Double
  elimination is a stage per lane with no bracket connectors
  (`KnockoutBracket.isStageList`). Extend the vocabulary; never special-case
  one event. The corpus `test/fixtures/knockout_round_names_corpus.json` has
  this repo's own shape (flat keys; the phone and the hub nest them under
  `expect`), so add a case by hand in each repo. It runs in
  `test/knockout_round_names_corpus_test.dart`.
- Game order inside a match: `[Round "A.B"]` is game A on board B when A
  differs across the match (`roundTagGameOrder`, labels by
  `knockoutMatchLegLabel`). One shared A is a match-play stage and B the game.
  The tour load fills PGN for pairs repeating inside a tiebreak round
  (`GameRepository.withKnockoutLegPgns`).
- Stage rows (`groupSingleTourKnockoutSourceRounds`,
  `buildSingleTourKnockoutStageRows`): every round joins its stage by name.
  A round with no stage, games or start opens no row or bracket column.
- Round order (`round_ordering.dart`): live or newest real round first. A
  stage's time is `knockoutStageSortTime`. Rounds with no games and no time
  sort last; an undated round never leads a newest-first list; a live round
  leads before its boards load. The picker's date is `roundEventDate`.
- Bracket: a Finals stage holding the semifinal losers' match splits into
  Final and Third place; columns follow where winners play next; the camera
  opens fit to width, never below 0.72x.
- Tests: `test/tour_detail_knockout_stage_order_test.dart`,
  `test/screens/tour_detail/bracket/turkish_championship_2026_test.dart`.

## Confirmed match finals before the next pairing exists

`tours.info.matchPlayBracket` carries `seeds` (`roundId`, ordered `fideIds`
pairs) and `results` (`roundId`, `fideIds`, `scores` in that order,
`gameCount`, `winnerFideId`, `sourceUrl`, `finishedAt`). It is written only
from a confirmed organiser result, never inferred from a score lead.

- A confirmed final must match the loaded match's identities, terminal game
  count and aggregate score. Duplicates, partial reads, new games or
  corrected results invalidate it. A pause between games is never a final.
- A valid complete seed order reserves the whole future tree at once, with TBD
  opponents and pale arrows. Published pairings fill their slots without
  shifting the tree; conflicting pairings are never guessed into a slot.
  Planned routes are kept separate from winner evidence.
- Semifinals feed the final; third place sits below it and takes semifinal
  losers through dashed arrows. Projected cards are view-only: no fake rows,
  scores, live state or navigation. Match finals are independent of the rest
  of a shared stage.
- Keep this contract and its SCC 12–8 regression fixture in all three apps.
