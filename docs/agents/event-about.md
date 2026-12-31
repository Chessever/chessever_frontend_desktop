# The About page of an event

An event told in one picture over its words: a headline, how it works, then who comes, who leads or who is left, with the head to head of any two players beside it. `lib/desktop/events/about/`, shown as `EventAboutPicture` on the catalog's event page (`desktop_events_panes.dart`) and on events without one (`tournament_about_view.dart`).

## Where each part comes from

- `eventAboutProvider` reads one section of an event, on its own, whatever event the rest of the window has open. `EventAbout` holds the race (`EventRace`), the knockout (`KnockoutStory`), the boards of a broadcast that shows only some games (`EventBoards`) and the plan (`EventPlan`). It runs again when a result changes, not on every move.
- `event_games.dart`, `event_story.dart`, `knockout_story.dart`, `event_plan.dart`, `event_rules.dart` and `event_words.dart` follow the phone's files in `lib/screens/tour_detail/about/`. Port a change of wording or logic both ways.
- The rules are the hub's `formatSummary` and `formatDetail` blocks. Without them the page says what the rounds themselves show.
- Earlier games of two players come from `versusResultProvider`, as on Head to Head, and are asked for only after the pointer has rested on a pair.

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
- A match is over once the other player cannot catch up, also in the bracket (`_settledEarly` in `knockout_bracket_builder.dart`), and only where the number of its games is certain.
- Two players play the "games" of one match, not "rounds".
