import 'package:chessever/desktop/events/what_to_watch_games.dart';
import 'package:chessever/utils/online_ratings.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

/// Why a player wears a flame or a shield, with the player's own numbers.
@immutable
class PlayerForm {
  const PlayerForm({
    this.pointsAboveRating,
    this.unbeatenGames,
    required this.pool,
    this.byBestRating = false,
  });

  /// How far the player performs above their rating in the event; null when
  /// not on fire.
  final int? pointsAboveRating;

  /// Games in a row without a loss over all events; null without a long run.
  final int? unbeatenGames;

  /// `standard`, `rapid` or `blitz`: the games [unbeatenGames] counts.
  final String pool;

  /// [pointsAboveRating] is over the highest of their FIDE ratings, not over
  /// the one beside the name.
  final bool byBestRating;

  /// Null for a player without a mark. [onFire] and [unbeaten] are as
  /// `playersOnFire` and `unbeatenPlayers` give them.
  static PlayerForm? of({
    required Map<String, Map<String, int>> onFire,
    required Map<int, int> unbeaten,
    required String pool,
    required String gameId,
    int? fideId,
    required String name,
    EventOnlineRatings? online,
  }) {
    final points = onFire[gameId]?[watchPlayerKey(fideId: fideId, name: name)];
    final games = unbeaten[fideId];
    if (points == null && games == null) return null;
    return PlayerForm(
      pointsAboveRating: points,
      unbeatenGames: games,
      pool: pool,
      byBestRating: online == null && isChessComGame(gameId),
    );
  }

  /// How many marks the player wears.
  int get count =>
      (pointsAboveRating == null ? 0 : 1) + (unbeatenGames == null ? 0 : 1);

  String get meaning => [
    if (pointsAboveRating case final points?)
      'On fire: performing $points points above their '
          '${byBestRating ? 'best FIDE rating' : 'rating'} in this event',
    if (unbeatenGames case final games?)
      'Unbeaten: no loss in their last $games '
          '${pool == 'standard' ? 'classical' : pool} games, in all events',
  ].join('\n');
}

/// Tells the board cards below it which players are on fire or unbeaten, and
/// when a clock is low.
class EventPlayerMarks extends InheritedWidget {
  const EventPlayerMarks({
    super.key,
    required this.onFire,
    required this.unbeaten,
    required this.pool,
    this.lowClock,
    this.online = const {},
    required super.child,
  });

  /// As `playersOnFire` gives it.
  final Map<String, Map<String, int>> onFire;

  /// As `unbeatenPlayers` gives it.
  final Map<int, int> unbeaten;
  final String pool;

  /// Seconds at which a player is in time trouble, null to mark no clock.
  final int? lowClock;

  /// The chess.com ratings of chess.com events by tour id, one for each section
  /// of an event. A section from before they were kept is not in it.
  final Map<String, EventOnlineRatings> online;

  static EventPlayerMarks? _of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<EventPlayerMarks>();

  static int? lowClockOf(BuildContext context) => _of(context)?.lowClock;

  /// The rating a card shows beside a name: [fide], or inside a chess.com
  /// event the chess.com rating the player came into the game with.
  static int ratingOf(
    BuildContext context, {
    required String gameId,
    required String? tourId,
    int? fideId,
    required String name,
    required int fide,
  }) {
    final online = _of(context)?.online[tourId];
    if (online == null) return fide;
    return onlineRatingIn(
      online,
      gameId: gameId,
      player: watchPlayerKey(fideId: fideId, name: name),
    );
  }

  /// Null for a player without a mark. A card knows that its own game is
  /// [lost] before the results of the event are read again.
  static PlayerForm? formOf(
    BuildContext context, {
    required String gameId,
    int? fideId,
    required String name,
    required bool lost,
  }) {
    final marks = _of(context);
    if (marks == null) return null;
    return PlayerForm.of(
      onFire: marks.onFire,
      unbeaten: lost ? const {} : marks.unbeaten,
      pool: marks.pool,
      gameId: gameId,
      fideId: fideId,
      name: name,
      online: marks.online.values.firstOrNull,
    );
  }

  @override
  bool updateShouldNotify(EventPlayerMarks oldWidget) =>
      !identical(onFire, oldWidget.onFire) ||
      !identical(unbeaten, oldWidget.unbeaten) ||
      pool != oldWidget.pool ||
      !mapEquals(online, oldWidget.online) ||
      lowClock != oldWidget.lowClock;
}
