# Broadcast data rules shared with the phone

The browser build runs the same code for everything here.

## Rating changes: the game's section decides the FIDE list

A rating change needs the FIDE list a game belongs to (`standard`, `rapid`,
`blitz`), which picks the K-factor and the rating. The event label
(`group_broadcasts.time_control`) is one value for all sections and is never
used alone for rating math. The full rule is in the phone repo's
`docs/agents/clocks-and-ratings.md`; read it before changing anything here.

- The resolver `lib/utils/fide_time_control_pool.dart` is byte for byte the
  phone's. Copy changes across and run
  `test/utils/fide_time_control_pool_test.dart` in both (only the package
  import differs).
- The game-level rule is `lib/screens/standings/utils/fide_rating_change.dart`
  (`ratingPoolForGame`, `isUnplayedGame`), ported line for line from the
  phone. Nothing else decides a game's list.
- Games carry `fideTimeControl` and `sectionName` beside `timeControlText`, on
  `Games` (JSON and disk cache) and `GamesTourModel`. Every select embedding
  `tours` asks for `fide_tc:info->>fideTC`, `fide_tc_legacy:info->>fideTc` and
  `section_name:name` (`test/repository/supabase/game_section_select_test.dart`).
- Unlike the phone, both fields are part of `GamesTourModel ==`, so a row
  cached by an older build does not pass for its replacement. `_sameListGame`,
  the Games tab change check, `standingsGamesSignature` and the list's safety
  refresh compare them too.
- Score card (`player_score_card_view.dart` via `scoreCardRatingPools`,
  `scoreCardMetricGames`, `calculateScorecardMetrics`): each row is rated on
  its own list with that list's K and the published rating. A card spanning
  lists shows an estimate per list and no total.
- Standings and team average: `standingsFallbackRatingDiff`, `teamRatingPool`.
- A game Black never moved in scores but is not rated. Score card rows have
  PGN and are read as on the phone. The tournament list has no PGN, so a list
  row is never called a forfeit on its position alone (`isUnplayedListGame`);
  standings re-read those rows (`getGamesForUnplayedCheck`), and an unreadable
  row is rated.
- A broadcast PGN can say `Unplayed` simply because the board had no move
  coverage. For a result at the starting position, `tournamentGameRecord`
  checks the verified pairing for that section, round, players, colours and
  score. A normal result counts toward performance, Elo and the broadcast
  head-to-head score. Official forfeits, byes and walkovers still score
  without rating changes.
- When a roster is renumbered, older pairings can still be verified if
  every entrant matches uniquely by name and rating, all roster FIDE IDs
  are unique and any supplied IDs agree, and the two lists use the same
  set of start numbers. A partial round still requires matching numbers.
- Est. perf. is the linear estimate shared with chessever.com, not FIDE's
  table, so it differs from the phone by a few points.
- Tests: `test/desktop/player_score_card_rating_list_test.dart`,
  `test/standings/`, `test/games_fide_time_control_test.dart`.

## Event names: a pairing label is never the event

Lichess writes `Event = "{round}: {White} - {Black}"` when the organiser's PGN
has no Event tag; the tournament is in `BroadcastName`. Likes and saves
snapshot that PGN.

- `lib/repository/library/library_game_event.dart` has diverged from the
  phone's, which lacks `savedGameEventName` and `savedGameTournamentName`.
  Port changes by hand, never copy the file. `looksLikeRoundPairingEvent` is the only detector; with the game's
  player names it catches labels in any language ("Ronda 5:", "Тур 2:",
  "Round 3.Tiebreaks:") and never a real title with a colon ("Speed Chess
  Championship: Final").
- Display goes through `savedGameEventName`. Writers repairing a stored Event
  use `savedGameTournamentName` and keep the round in `Round`.
- Never print a raw `['Event']` from a saved, liked or library game. Tests:
  `test/library_game_event_test.dart`.

## Consultation pairs

A board side can be a pair playing together (London Chess Classic 2026 Pro
Biz Cup, tour `y4zMp0Kj`). The feed gives one string per side with no FIDE
id, title or rating. `tours.info.consultationPairs` names the members:
`[{side, members: [{name, title?, fideId?, fed?, short?}]}]`.

- Additive only: every pair behavior needs a valid entry whose `side` equals
  the side's name (trimmed, case-insensitive). Without one, behavior is
  unchanged. Never split a name on " & " by itself; `BOSNIA & HERZEGOVINA1`
  is a team.
- Identity does not change. Standings rows, score card ids, favourites and
  hover matching keep the raw side string. A member's FIDE id is display and
  per-member profile data only, never the side's `fideId`
  (`PlayerCard.consultationPair`, `GameCardData.whitePair`/`blackPair` sit
  beside the side).
- `lib/utils/consultation_pairs.dart` (pure Dart) is byte for byte the
  phone's. Keep it format-stable under both repos' language versions (no
  null-aware elements; this repo's SDK constraint is 3.7). chessever.com reads
  the same map in `src/broadcast/lib/consultation-pairs.ts`; in all three a
  FIDE id is a positive safe integer and a string id is digits only.
- Data: `consultationPairsForTourProvider` (`lib/desktop/state/`). Only
  ChessEver broadcast rows read a tour (`consultationPairsTourIdFor`,
  `consultationPairsTourIdForSummary`); Gamebase, TWIC, local and unknown rows
  read nothing. A fully loaded tour answers from
  `LoadedTourConsultationPairs`; other tours in a frame go out as one
  `tours` request. Success is cached for the session; failure retries every
  30 s while shown. `watchConsultationPairs` watches only the parsed value.
- No per-member data by name. The score card decides first whether its side
  is a pair (or pairs are still loading) and then skips the name backfill and
  ratings-by-name lookup. Member profiles go by FIDE id.
- Rendering: `lib/desktop/widgets/consultation_pair_name.dart`. Tight slots
  show short names and clip the last member first; roomy slots show full
  names. Game tabs shed flags, then titles, before clipping a short name.
- Known gaps (raw side string shown): a board tab's stored `title`, and rail
  rows restored into a popped-out window before refresh.
- Tests: `test/fixtures/consultation_pairs_y4zMp0Kj.json`,
  `test/desktop/consultation_pairs_test.dart`,
  `consultation_pairs_wiring_test.dart`.
