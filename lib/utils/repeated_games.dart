import 'package:chessever/repository/supabase/game/games.dart';
import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';

/// [games] with each finished game once.
///
/// Broadcasts now and then send a game twice under two ids: same round, same
/// players, same moves (Vienna Advent Open 2026: 89 of them). Both players
/// then had two results in one round of the Standings and an extra point.
///
/// A replay between the same players in one round has other moves and stays,
/// and so does a game without moves. Of two copies the one on the first board
/// is kept, the same on every page. Without copies the list itself comes back.
List<Games> withoutRepeatedGames(List<Games> games) => _once(
  games,
  (game) =>
      !GameStatus.fromString(game.status).isFinished
          ? null
          : _played(
            round: game.roundId,
            white: game.players?.firstOrNull?.name,
            black: game.players?.elementAtOrNull(1)?.name,
            result: game.status,
            fen: game.fen,
            lastMove: game.lastMove,
          ),
  (game) => (game.boardNr, game.id),
);

/// [withoutRepeatedGames] for game cards.
List<GamesTourModel> withoutRepeatedCards(List<GamesTourModel> games) => _once(
  games,
  (game) =>
      !game.effectiveGameStatus.isFinished
          ? null
          : _played(
            round: game.roundId,
            white: game.whitePlayer.name,
            black: game.blackPlayer.name,
            result: game.effectiveGameStatus,
            fen: game.fen,
            lastMove: game.lastMove,
          ),
  (game) => (game.boardNr, game.gameId),
);

Object? _played({
  required String round,
  required String? white,
  required String? black,
  required Object? result,
  required String? fen,
  required String? lastMove,
}) =>
    white == null || black == null || (fen ?? '').isEmpty
        ? null
        : (lastMove ?? '').isEmpty
        ? null
        : (round, white, black, result, fen, lastMove);

List<T> _once<T extends Object>(
  List<T> games,
  Object? Function(T game) played,
  (int?, String) Function(T game) place,
) {
  bool before(T a, T b) {
    final (boardA, idA) = place(a);
    final (boardB, idB) = place(b);
    final byBoard = (boardA ?? 1 << 30).compareTo(boardB ?? 1 << 30);
    return (byBoard != 0 ? byBoard : idA.compareTo(idB)) < 0;
  }

  final kept = <Object, T>{};
  final copies = Set<T>.identity();
  for (final game in games) {
    final key = played(game);
    if (key == null) continue;
    final other = kept[key];
    if (other == null) {
      kept[key] = game;
    } else if (before(game, other)) {
      kept[key] = game;
      copies.add(other);
    } else {
      copies.add(game);
    }
  }
  return copies.isEmpty
      ? games
      : [
        for (final game in games)
          if (!copies.contains(game)) game,
      ];
}
