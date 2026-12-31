import 'dart:async';

import 'package:chessever/desktop/events/about/event_games.dart';
import 'package:chessever/desktop/head_to_head/versus_models.dart';
import 'package:chessever/desktop/head_to_head/versus_provider.dart';
import 'package:chessever/screens/standings/performance/performance_words.dart'
    show shortEventName;
import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever/utils/event_title.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// What two players played against each other before an event. The score is
/// open to everybody; opening one of the games asks for Premium, as on Head
/// to Head.

/// Two players by FIDE id, the lower one first: both ways round are one
/// question.
typedef PairKey = ({int a, int b});

PairKey? pairKeyOf(PlayerCard a, PlayerCard b) {
  final x = a.fideId ?? 0;
  final y = b.fideId ?? 0;
  if (x <= 0 || y <= 0 || x == y) return null;
  return x < y ? (a: x, b: y) : (a: y, b: x);
}

VersusPair _pairOf(PairKey key) => VersusPair(
  VersusSide.player(fideId: key.a, name: ''),
  VersusSide.player(fideId: key.b, name: ''),
);

/// Every game of two players ChessEver knows, kept a while: the pointer comes
/// back to the same two.
final pairGamesProvider = FutureProvider.autoDispose
    .family<List<GamesTourModel>, PairKey>((ref, key) async {
      final result = await ref.watch(versusResultProvider(_pairOf(key)).future);
      final link = ref.keepAlive();
      final timer = Timer(const Duration(minutes: 10), link.close);
      ref.onDispose(timer.cancel);
      return [
        for (final game in result.games)
          if (versusCountsGame(
            game,
            verifiedResultIds: result.verifiedResultIds,
          ))
            game,
      ];
    });

DateTime? playedOn(GamesTourModel game) =>
    game.dateStart ?? game.gameDay ?? game.lastMoveTime;

DateTime _dayOf(DateTime d) => DateTime.utc(d.year, d.month, d.day);

/// One game on the list of two players, seen from the left one.
class PairGame {
  const PairGame({
    required this.game,
    required this.points,
    this.label = '',
    this.startsAt,
  });

  final GamesTourModel game;
  final double points;

  /// "Round 7", "Game 2": a game of this event.
  final String label;
  bool get here => label.isNotEmpty;

  /// When its round began, for a game of this event.
  final DateTime? startsAt;
  DateTime? get day => startsAt ?? playedOn(game);

  /// The event an earlier game was played in.
  String get event {
    final name = game.eventName ?? gameEventTitle(game) ?? '';
    return shortEventName(name)
        .replaceFirst(RegExp(r'^(GCT: |FIDE )'), '')
        .replaceFirst(RegExp(r'\s*-\s*Boards.*$'), '');
  }

  /// "classical", "rapid", "blitz".
  String get speed => switch (game.source == GameSource.gamebase
      ? versusArchiveFormat(
        timeControl: game.timeControl,
        isOnline: game.isOnline,
        event: game.tourSlug,
        canonicalEvent: game.tourSlug,
      )
      : versusBroadcastFormat(game)) {
    'standard' => 'classical',
    final other => other,
  };
}

/// The games of [a] and [b] before this event, the last one first.
///
/// [here] are the ones they play in it and [from] its first day. The archive
/// can have a game of this event too, under another number and a day off.
List<PairGame> gamesBefore({
  required List<GamesTourModel> games,
  required PlayerCard a,
  required List<EventRound> here,
  required DateTime? from,
}) {
  final ids = {for (final round in here) round.game.gameId};
  final start = [
    if (from != null) _dayOf(from),
    for (final round in here)
      if (round.startsAt ?? playedOn(round.game) case final day?) _dayOf(day),
  ].fold<DateTime?>(null, (a, b) => a == null || b.isBefore(a) ? b : a);
  final old = <(DateTime, PairGame)>[];
  for (final game in games) {
    if (ids.contains(game.gameId)) continue;
    final played = playedOn(game);
    if (played == null) continue;
    final day = _dayOf(played);
    if (start != null && !day.isBefore(start)) continue;
    final white = game.whitePlayer.fideId == a.fideId;
    final points = switch (game.gameStatus) {
      GameStatus.draw => .5,
      GameStatus.whiteWins => white ? 1.0 : 0.0,
      GameStatus.blackWins => white ? 0.0 : 1.0,
      _ => null,
    };
    if (points == null) continue;
    final twin =
        start != null &&
        start.difference(day).inDays <= 1 &&
        here.any((round) => round.meWhite == white && round.points == points);
    if (twin) continue;
    old.add((day, PairGame(game: game, points: points)));
  }
  old.sort((x, y) => y.$1.compareTo(x.$1));
  return [for (final (_, game) in old) game];
}

/// Wins, draws and losses of the left player.
({int wins, int draws, int losses}) pairTally(Iterable<PairGame> games) {
  var wins = 0, draws = 0, losses = 0;
  for (final game in games) {
    switch (game.points) {
      case 1:
        wins++;
      case 0:
        losses++;
      default:
        draws++;
    }
  }
  return (wins: wins, draws: draws, losses: losses);
}
