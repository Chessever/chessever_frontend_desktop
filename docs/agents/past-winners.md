# Past winners in an event's About

About shows who won a recurring event before. When About opens, `lib/utils/past_winners.dart` asks the server (`lib/desktop/events/past_winners_source.dart`). Without an answer within a second it shows the last good one, then the files of the release: `assets/data/past_winners/index.json` and the one small file the index names for that event. Never edit these files by hand: they are built from the tables in `tool/past_winners/`.

| File | Holds |
| --- | --- |
| `editions.tsv` | one row per edition: winners, runner-up, score, city, note, sources |
| `people.tsv` | which player a winner is: FIDE id, flag, flag history, own page, photo |
| `series.tsv` | the name of each series |
| `events.json` | which event names show which series |
| `own.tsv` | winners from our own final standings, made by `own.py`; a name or FIDE id corrected by hand is kept |
| `weekly.tsv` | Titled Tuesday and Freestyle Friday, from our archive of the official results, made by `weekly.py` |
| `own_names.tsv` | the event names of those series |
| `links.tsv` | single events whose name says the wrong thing: whose winners they show, or none; server only |

After a change run `python3 tool/past_winners/build.py`, then `flutter test test/desktop/past_winners_test.dart`. Then `build.py publish --apply`. The files are what a release shows when the server cannot be reached.

## The server

The winners also live in the database, so that a new one or a correction reaches the website, desktop and the phone without a release. `supabase/migrations/20261225140000_past_winners.sql` holds it, `supabase/deployment/past_winners_rollback.sql` takes it back. Test with `python3 supabase/tests/run_past_winners_tests.py`; it starts its own local PostgreSQL.

**Reading**, the same for every client: `event_past_winners(p_event, p_titles)` through PostgREST, with the public key.

- `p_event`: the `group_broadcasts` id, or the page's own key where there is none (`calendar~fide-21369`). `p_titles`: up to four names the page shows, the most visible first.
- Ask when the winners are about to be shown, never at the start of the app. Hold back what stands below them until the answer is known, a second at most, so that nothing moves.
- `{"v": 1, "none": true}`: show nothing, whatever the client has built in.
- Otherwise `v`, `event`, `group` ("Masters"), `linked`, `tab` (open this one first), `tabs` (`[series, speed, group]`), `series` (`name`, `own`, `partial`, `editions`) and `players`: the format of the files in `assets/data/past_winners/`. Ignore fields you do not know. Another `v`, null or an error is no answer: use the last good answer, then what the client has built in.
- Without `linked`, show nothing when all sections on the page are youth sections (U16, U18). The server checks the sections it has, but a calendar page can know more.
- The client decides by date what an event may show: this year's winner only once that title is decided, a later year never. The server sends all years.

The order on the server: the link of this event, then "youth sections only" (none), then the names: each title in turn, exact names before patterns.

**Writing.** Every change stores the complete content as the next version in `past_winners.publishes`; the other tables are only what the newest version unpacks to. Never write into them by hand. All three functions are a dry run unless `dry_run` is false, need the service role, and answer with the same report: `changes`, `removes`, `problems`.

| Function | Command | For |
| --- | --- | --- |
| `past_winners_publish(payload, base_version, note, dry_run, allow_remove)` | `build.py publish` | the tables of `tool/past_winners/` |
| `past_winners_patch(patch, ...)` | `build.py correct FILE --note "..."` | one winner, one link, hiding a list |
| `past_winners_restore(version, ...)` | `build.py restore N` | an earlier version once more, any number of steps back |

- Each command shows the difference; `--apply` writes it. Losing a list, an edition, a winner, a tab or a name needs `--allow-remove`. Everything else a change leaves out (score, runner-up, city, flag, a player's photo) stands in the report as `before` and `after`: read it.
- `base_version` is the version a change was made from. If another one came in between, the change is refused and the report names what came in between.
- The key comes from `SUPABASE_SERVICE_ROLE_KEY` in the environment; never write it into a file. `--sql FILE` writes the call into a file for another connection instead.
- The tables here stay the source, with their sources and second reading. After a correction on the server, enter it here too, then run `build.py publish`: when both agree it notes the version in `server_version.txt`. Until then a publish is refused.

A patch names only what changes. `null` takes a row away, a field replaces that field, `players` adds to what is known of each player:

```json
{"series": {"rapid": {
   "put": [{"year": 2026, "end": "2026-12-28", "city": "Istanbul", "winners": [{"name": "...", "fed": "NOR"}]}],
   "players": {"...": {"profile": "...", "fide": 1503014}}}},
 "links": {"some_event_id": {"event": null, "reason": "Not the old series"}}}
```

- `put` adds an edition, or replaces the one of the same year, label and `end`. It replaces the whole edition, so repeat its city and runner-up. With another `end` it is refused until it says which is meant: `"instead": "2026-12-27"` (the end of the one it replaces, null if it has none) or `"beside": true` (one more in that year).
- `drop` takes one edition away: `[{"year": 2026}]`, with `label` or `end` when the year has several.
- `year` is the year an edition is named after: Hastings 2026/27 is 2026 and ends in January 2027.
- **One wrongly named event** needs one link: `event` (a rule id of `events.json`, or null for "shows none"), `tab` if another title should open first, and a `reason`. A calendar event gets another key once it has a broadcast: then add its link again under the `group_broadcasts` id. In the tables a link is a row of `links.tsv`. The app's own lists do not know links.
- **Hiding a list:** `{"series": {"rapid": {"hidden": true}}}`; in the tables its id in `"hidden": [...]` at the top of `events.json`.

An editor in the admin portal calls the same functions from its server.

## Adding a winner

- `python3 tool/past_winners/propose.py --days 30` lists finished events whose winner is missing, with the winner our own standings show. It only reads. A person checks every proposal against the official result; `--out FOLDER` prepares the patch for `build.py correct`.
- Add the row only after the official result, with its source. Several winners are separated by `; `, a country is `team:India`, a club is `club:SC Viernheim (GER)`. A row with only one source gets `one-source` among its sources: it stays in the table and is not shown. A series with such rows counts no titles.
- Give the full `end` date. A title shows on its own last day, before the rest of the event is over; without a full date it waits for the whole event.
- A league's `key` is the year its season starts, and its id stands in `SEASONS` of `build.py`: the page then says "2025/26" and shows a season to events that end in its last year or later.
- `key` starts with the year the edition is named after, which must be the year the event starts in.
- A new winner also needs a row in `people.tsv`. Check the FIDE id against the player, not only the name.

## Matching

A rule in `events.json` must match the whole name, without year and edition number, as `PastWinners.normalize` returns it. A wrong history is worse than none, so there is no partial match. Test a new rule against real names, including the ones that must not match: junior, team, qualifier and side events. The website's title and the broadcast's name often differ, so cover both. A youth event can carry the plain name of the main one (Campeonato de España 2026, Austrian Championships 2025): look at the sections of every event a new rule matches. An event with youth sections only gets no history.

## What it does not say

- Winners that sources disagree about are left out.
- World Championship matches carry no title count: a defended title is not a new one, and from 1993 to 2006 there were two champions.
- A flag is the player's federation at the time, from FIDE's rating lists and its transfer lists. After adding people run `transfers.py`: the rating lists only hold top players, so a later change is missing in them.

Series done, open and left out: `docs/agents/past-winners-rounds.md`. Read it before collecting a new one.
