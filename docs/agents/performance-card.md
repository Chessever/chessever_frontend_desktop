# The performance card

A player's run through one event (`player_score_card_view.dart`). Wide panes draw it with `lib/desktop/performance/`; phone widths in the browser, consultation pairs and cards without an event keep the summary with its list.

## Where each part comes from

- `performanceEventProvider` (`lib/screens/standings/performance/`) reads the event once for all of its players: how it is played, everybody's place after every round, the bracket. It runs again when a result changes, not on every move.
- `PerformanceStory` turns one player's games and that event into the headline, the color, the path through the places, the reason why each game is worth opening, and the points against the expected score. No widgets there.
- The card's numbers are the ones of `calculateScorecardMetrics`, as before.

## Rules

- A place is only shown where it is known: published ranks, or every round of (nearly) every player adding up to the table. Two groups on one page, a broadcast of the top boards alone and a team event have no place.
- "Won" and the medals belong to the stage that settles the title. Before a knockout, playoff or final of the same event it reads "Finished 1st, before the knockout".
- A score above one point a game ("18" at Norway Chess) is said in points, never as "13 of 13".
- Games on several rating lists have no total. Each list says its own change and performance beside its rating.
- An Armageddon has no rating change and no place in the performance.
- A chess.com event shows chess.com's ratings (`lib/utils/online_ratings.dart`), and everything on the card is on that scale: seeds, expected score, performance and what each game did to the rating. No FIDE change is worked out from them.
- The final position is open to everybody, as in the event's grid. Playing the moves goes through `requireDesktopAction`, like opening the game.
- Gold, silver and bronze are the first three places, green a big climb or a match won. Nothing else on the card takes a color of its own.
- The board takes its colors and pieces from the reader's settings, also in the share picture.
