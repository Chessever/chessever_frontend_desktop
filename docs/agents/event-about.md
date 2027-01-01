# The About page of an event

An event told in one picture over its words: a headline, how it works, then who comes, who leads or who is left, with the head to head of any two players beside it. `lib/desktop/events/about/`, shown as `EventAboutPicture` on the catalog's event page (`desktop_events_panes.dart`) and on events without one (`tournament_about_view.dart`).

## Where each part comes from

- `eventAboutProvider` reads one section of an event, on its own, whatever event the rest of the window has open. `EventAbout` holds the race (`EventRace`), the knockout (`KnockoutStory`), the boards of a broadcast that shows only some games (`EventBoards`) and the plan (`EventPlan`). It runs again when a result changes, not on every move.
- A team event is known by its own words (`tourSaysTeams`) before its games are read. A finished event, or one that is days away, is read once and not asked again (`EventAbout.follows`); the card of a finished event likewise (`player_score_card_pane.dart`).
- A list of players without points is added up from the games (`_addedUp`), as the Standings tab does. Many festivals publish none, and everybody stood at 0.
- `event_games.dart`, `event_story.dart`, `knockout_story.dart`, `event_plan.dart`, `event_rules.dart` and `event_words.dart` follow the phone's files in `lib/screens/tour_detail/about/`. Port a change of wording or logic both ways.
- The rules are the hub's `formatSummary` and `formatDetail` blocks. Without them the page says what the rounds themselves show.
- Earlier games of two players come from `versusResultProvider`, as on Head to Head, and are asked for only after the pointer has rested on a pair, or the reader has stayed for a second. What counts is the score's own list (`result.score.counted`): an archive game has no position, so `versusCountsGame` refuses all of them. Chess960 is left out, known by `VersusResult.chess960`. "All games" is the score of Head to Head: a game of the same days in another section of the event counts, only a copy of a game shown here does not (`gamesBefore`). "Up to here" says that they met again later.
- Small faces are loaded from where they lie, without asking for each whether there is one (`EventPhoto.face`). Every photo asks for WebP: the image server answers anything else with a PNG of up to sixteen times the size.
- The format and the clock stand in "How it works" and are left out of the facts under the picture (`_toldByPicture`).

## The three views

| Event | First | Second | Third |
|---|---|---|---|
| Round robin | Race | Table | Players |
| Open | Race | Everyone | Players |
| Knockout | Last standing | Bracket | Players |

Before the start the first one is "Who comes" ("Top players" in an open). The reader's choice is kept for the next event (`event_about_view_state.dart`). A name clicked in another view opens Players on that player without changing that choice.

## Rules

- Nothing is drawn that is not known: no places from a broadcast of the top boards alone, no empty portraits before the players are named. An event with nothing to draw (teams, no players and no rounds) keeps its words alone.
- Points of a playoff are not points of the tournament. A table that counts them is corrected (`_withoutPlayoff`).
- The score between two players is open to everybody, one of its old games asks for Premium (`kHeadToHeadAccessContext`). When the old games did not load, the page says so and never "They have not met before".
- A match is over once the other player cannot catch up, also in the bracket (`_settledEarly` in `knockout_bracket_builder.dart`), and only where the number of its games is certain: an odd number of listed games can still grow, unless another stage has as many. A listed game without a time is still to come: the World Blitz final of 2026 had one. The phone has the same rule.
- "Finals" of several matches play for all places; no tree is drawn from them.
- Only the lane in front wears a color, the others run on one quiet ground, as on the phone.
- On a phone's width the section is chosen in the header, a table of more than eight players opens as the race, and "How it works" shows the stage on now and the clock until it is opened.
- Two players play the "games" of one match, not "rounds". The players tell a match, not its format: "Match Play" is for 16. An "N-game Match" is never a knockout, whatever its rounds are called (`formatRulesOutKnockout`).
