# Past winners in an event's About

About shows who won a recurring event before. When About opens, `lib/utils/past_winners.dart` asks the server (`lib/desktop/events/past_winners_source.dart`). Without an answer within 1.5 seconds it shows the last good one, then the files of the release: `assets/data/past_winners/index.json` and the one small file the index names for that event. Never edit these files by hand: they are built from the tables in `tool/past_winners/`.

| File | Holds |
| --- | --- |
| `editions.tsv` | one row per edition: winners, runner-up, score, city, note, sources |
| `people.tsv` | which player a winner is: FIDE id, flag, flag history, own page, photo |
| `series.tsv` | the name of each series |
| `events.json` | which event names show which series |
| `own.tsv` | winners from our own final standings, made by `own.py`; a name or FIDE id corrected by hand is kept |
| `weekly.tsv` | Titled Tuesday and Freestyle Friday, from our archive of the official results, made by `weekly.py` |
| `own_names.tsv` | the event names of those series |

After a change run `python3 tool/past_winners/build.py`, then `flutter test test/desktop/past_winners_test.dart`. Then `build.py publish --apply`. The files are what a release shows when the server cannot be reached.

## The server

The winners also live in the database, so that a new one or a correction reaches the website, desktop and the phone without a release. `supabase/migrations/20261225140000_past_winners.sql` holds the tables, `supabase/deployment/past_winners_rollback.sql` takes them back. Test with `python3 supabase/tests/run_past_winners_tests.py`; it starts its own local PostgreSQL.

**Reading**, the same for every client: `event_past_winners(p_event, p_titles)` through PostgREST, with the public key.

- `p_event`: the `group_broadcasts` id, or the page's own key where there is none (`calendar~fide-21369`). `p_titles`: up to four names the page shows, the most visible first.
- Ask when the winners are about to be shown, never at the start of the app.
- `{"v": 1, "none": true}`: show nothing, whatever the client has built in.
- Otherwise `v`, `event`, `group` ("Masters"), `tab` (open this one first), `tabs` (`[series, speed, group]`), `series` (`name`, `own`, `partial`, `editions`) and `players`: the format of the files in `assets/data/past_winners/`. Ignore fields you do not know. Another `v`, null or an error is no answer: use the last good answer, then what the client has built in.
- The client decides by date what an event may show: this year's winner only once that title is decided, a later year never. The server sends all years.

The order on the server: the link of this event, then "youth sections only" (none), then the name rules.

**Writing.** The tables in `tool/past_winners/` stay the source, with their sources and second reading.

- `build.py publish` shows what would be added, changed and removed. `--apply` writes it. Removing a list, a rule or an edition needs `--allow-remove`. Both need `SUPABASE_SERVICE_ROLE_KEY` in the environment; never write it into a file.
- A row changed by hand on the server is not overwritten: take the change into the tables first, or use `--overwrite`.
- `build.py undo N` takes the newest publish back. `past_winners.revisions` keeps every earlier state.
- **One wrongly named event** needs one row in `past_winners.links`: `event_key`, `event_slug` (null says "none"), `tab`, `reason`.

An editor in the admin portal should write the same tables with the service role. The triggers count the revisions for it.

## Adding a winner

- Add the row only after the official result, with its source. Several winners are separated by `; `, a country is `team:India`, a club is `club:SC Viernheim (GER)`. A row with only one source gets `one-source` among its sources: it stays in the table and is not shown. A series with such rows counts no titles.
- Give the full `end` date. A title shows on its own last day, before the rest of the event is over; without a full date it waits for the whole event.
- `key` starts with the year the edition is named after, which must be the year the event starts in.
- A new winner also needs a row in `people.tsv`. Check the FIDE id against the player, not only the name.

## Matching

A rule in `events.json` must match the whole name, without year and edition number, as `PastWinners.normalize` returns it. A wrong history is worse than none, so there is no partial match. Test a new rule against real names, including the ones that must not match: junior, team, qualifier and side events. The website's title and the broadcast's name often differ, so cover both. A youth event can carry the plain name of the main one (Campeonato de España 2026, Austrian Championships 2025): look at the sections of every event a new rule matches. An event with youth sections only gets no history.

## What it does not say

- Winners that sources disagree about are left out.
- World Championship matches carry no title count: a defended title is not a new one, and from 1993 to 2006 there were two champions.
- A flag is the player's federation at the time, from FIDE's rating lists.

Series done, open and left out: `docs/agents/past-winners-rounds.md`. Read it before collecting a new one.
