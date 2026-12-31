import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';

/// How the performance card and the About page name players, places and
/// events: as the stories on Favorites do.
export 'package:chessever/screens/favorites/story/favorite_story.dart'
    show
        StoryPlayer,
        eventInSentence,
        shortEventName,
        storyPlace,
        storySurname;

/// The deciding game of a tied match counts for the match, not as a game of
/// its own.
bool isArmageddonGame(GamesTourModel game) => [
  game.roundSlug,
  game.roundId,
  game.tourSlug,
].any((part) => part?.toLowerCase().contains('armageddon') ?? false);
