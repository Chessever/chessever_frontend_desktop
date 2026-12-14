import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';

/// Session-only bookmarks, newest tour first. No positions, game payloads
/// or access decisions are retained when the phone leaves a board.
typedef PhoneGameVisit = ({String tourId, String gameId});

final phoneRecentGamesProvider =
    StateNotifierProvider<PhoneRecentGames, List<PhoneGameVisit>>(
      (ref) => PhoneRecentGames(),
    );

class PhoneRecentGames extends StateNotifier<List<PhoneGameVisit>> {
  PhoneRecentGames() : super(const []);

  void opened(String tourId, String gameId) {
    final visit = (tourId: tourId.trim(), gameId: gameId.trim());
    if (visit.gameId.isEmpty ||
        visit.tourId.isEmpty ||
        state.firstOrNull == visit) {
      return;
    }
    state = [visit, ...state.where((v) => v.tourId != visit.tourId).take(15)];
  }
}

/// Combined events can span multiple tours. Only offer the most recently
/// viewed game that is still in this event's own list. Opening it uses the
/// normal event action, including a new access check.
GamesTourModel? lastPhoneEventGame(
  List<PhoneGameVisit> visits,
  List<GamesTourModel> games,
) {
  if (visits.isEmpty || games.isEmpty) return null;
  GamesTourModel? result;
  var best = visits.length;
  for (final game in games) {
    if (game.gameId.isEmpty) continue;
    final index = visits.indexOf((tourId: game.tourId, gameId: game.gameId));
    if (index < 0 || index >= best) continue;
    if (index == 0) return game;
    best = index;
    result = game;
  }
  return result;
}
