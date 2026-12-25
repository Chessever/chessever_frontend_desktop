# Past winners in an event's About

About shows who won a recurring event before. When About opens, `lib/utils/past_winners.dart` reads `assets/data/past_winners/index.json` and the one small file the index names for that event. Never edit these files by hand: they are built from the tables in `tool/past_winners/`.

| File | Holds |
| --- | --- |
| `editions.tsv` | one row per edition: winners, runner-up, score, city, note, sources |
| `people.tsv` | which player a winner is: FIDE id, flag, flag history, own page, photo |
| `series.tsv` | the name of each series |
| `events.json` | which event names show which series |
| `own.tsv` | winners from our own final standings, made by `own.py`; a name or FIDE id corrected by hand is kept |
| `weekly.tsv` | Titled Tuesday and Freestyle Friday, from our archive of the official results, made by `weekly.py` |
| `own_names.tsv` | the event names of those series |

After a change run `python3 tool/past_winners/build.py`, then `flutter test test/desktop/past_winners_test.dart`. The website has it after its next deploy; desktop with its next release.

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
