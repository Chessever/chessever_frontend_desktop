import 'package:chessever/desktop/events/what_to_watch_games.dart'
    show watchPlayerKey;
import 'package:chessever/screens/standings/performance/performance_words.dart'
    show isArmageddonGame;
import 'package:chessever/screens/standings/utils/fide_rating_change.dart';
import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever/services/official_round_results.dart';
import 'package:chessever/utils/online_ratings.dart';

// A row's list is asked on every build of the card, and reading it scans
// the game's PGN for a TimeControl tag. The model is immutable, so the
// answer is kept with it.
final _ratingPoolOfGame = Expando<String>('scoreCardRatingPool');

/// Presentation data, not a game. A null game must never reach a Board opener.
class PlayerScoreCardResult {
  const PlayerScoreCardResult({
    this.game,
    this.official,
    required this.playerIsWhite,
    this.onlineOpponentRating,
  });
  final GamesTourModel? game;
  final OfficialRoundResult? official;
  final bool playerIsWhite;

  /// In a chess.com event: the opponent's chess.com rating before the game,
  /// 0 when not known. It is what the row shows and counts with.
  final int? onlineOpponentRating;

  String get roundId => game?.roundId ?? official!.roundId;
  int? get roundNumber =>
      official?.roundNumber ??
      int.tryParse(
        RegExp(
              r'(?:round|r)[\s_-]*(\d+)',
              caseSensitive: false,
            ).firstMatch(game?.roundSlug ?? '')?.group(1) ??
            '',
      );
  String? get roundLabel =>
      roundNumber == null ? game?.roundSlug : 'R$roundNumber';

  /// A result nobody played for: a published non-played result, a double
  /// forfeit, or a game Black never moved in. It scores in the event and is
  /// no game for a rating list, so it has no rating change and stays out of
  /// the performance.
  ///
  /// A row that cannot say (a list row with no PGN, [isUnplayedListGame]) is
  /// taken as played, as before: the card's own rows carry their PGN.
  bool get nonPlayed => record == TournamentGameRecord.unplayed;

  TournamentGameRecord get record {
    if (official?.nonPlayed ?? false) return TournamentGameRecord.unplayed;
    final current = game;
    if (current == null) return TournamentGameRecord.resultOnly;
    return tournamentGameRecord(current, official: official);
  }

  /// The FIDE list this row's game is rated on (`standard`, `rapid` or
  /// `blitz`), read from the game's own section and never from the event's
  /// label alone. Null for an official result with no game.
  String? get ratingPool {
    final current = game;
    if (current == null) return null;
    return _ratingPoolOfGame[current] ??= normalizedRatingPool(
      ratingPoolForGame(current),
    );
  }

  /// The rating the broadcast published for the card's player in this game.
  int? get playerRating {
    final current = game;
    if (current == null) return null;
    final rating =
        (playerIsWhite ? current.whitePlayer : current.blackPlayer).rating;
    return rating > 0 ? rating : null;
  }

  double? get points {
    final current = game;
    if (current == null) return official!.points;
    if (current.isDoubleForfeit) return 0;
    return switch (current.gameStatus) {
      GameStatus.whiteWins => playerIsWhite ? 1 : 0,
      GameStatus.blackWins => playerIsWhite ? 0 : 1,
      GameStatus.draw => .5,
      _ => null,
    };
  }

  PlayerCard get opponent {
    final current = game;
    final card =
        current == null
            ? null
            : (playerIsWhite ? current.blackPlayer : current.whitePlayer);
    final source = official;
    return PlayerCard(
      name: card?.name ?? source!.opponentName,
      rating:
          onlineOpponentRating ??
          ((card?.rating ?? 0) > 0
              ? card!.rating
              : source?.opponentRating?.toInt() ?? 0),
      federation:
          (card?.federation ?? '').isNotEmpty
              ? card!.federation
              : source?.opponentFed ?? '',
      countryCode:
          (card?.countryCode ?? '').isNotEmpty
              ? card!.countryCode
              : source?.opponentFed ?? '',
      title:
          (card?.title ?? '').isNotEmpty
              ? card!.title
              : source?.opponentTitle ?? '',
      fideId: card?.fideId ?? int.tryParse(source?.opponentFideId ?? ''),
      team: card?.team,
    );
  }

  /// An Armageddon decides a match or a round; no list rates it.
  bool get isRated => !nonPlayed && !(game != null && isArmageddonGame(game!));

  ScorecardMetricGame get metricGame => ScorecardMetricGame(
    points: points,
    opponentRating: opponent.rating.toDouble(),
    rated: isRated,
  );
}

/// The K a game is counted with on [pool]: FIDE's published K for that list
/// (`chess_players.k`, `rapid_k`, `blitz_k`), else the card's estimate.
double scoreCardKFactor({
  required String pool,
  required int? publishedK,
  required double? rating,
  required String? title,
}) {
  if (publishedK != null && publishedK > 0) return publishedK.toDouble();
  if (pool == 'rapid' || pool == 'blitz') return 20;
  final titled = title == 'GM' || title == 'IM';
  return (rating ?? 0) >= 2400 || titled ? 10 : 20;
}

/// The [rows] of a chess.com event's card with the chess.com ratings of the
/// opponents.
List<PlayerScoreCardResult> withOnlineRatings(
  List<PlayerScoreCardResult> rows,
  EventOnlineRatings online,
) => [
  for (final row in rows)
    PlayerScoreCardResult(
      game: row.game,
      official: row.official,
      playerIsWhite: row.playerIsWhite,
      onlineOpponentRating: switch (row.game) {
        null => 0,
        final game =>
          online.ratingIn(
                game.gameId,
                watchPlayerKey(
                  fideId: row.opponent.fideId,
                  name: row.opponent.name,
                ),
              ) ??
              0,
      },
    ),
];

/// The figures of a chess.com event's card: the performance against the
/// opponents' chess.com ratings, and what the player's own really did.
/// [rows] are as [withOnlineRatings] gives them.
ScorecardMetricResult onlineScoreCardMetrics(
  List<PlayerScoreCardResult> rows,
  EventOnlineRatings online,
  String player,
) => ScorecardMetricResult(
  performanceRating:
      calculateScorecardMetrics(
        playerRating: null,
        kFactor: null,
        games: [for (final row in rows) row.metricGame],
      ).performanceRating,
  ratingChange: online.runOf(player)?.change,
  gameRatingChanges: [
    for (final row in rows)
      row.game == null ? null : online.changeIn(row.game!.gameId, player),
  ],
);

/// The list each row of a card is rated on. A row with a game says so
/// itself; an official result with no game takes the list of its own
/// section's games, else of the card's first game, else [fallbackPool].
List<String> scoreCardRatingPools(
  List<PlayerScoreCardResult> results, {
  String fallbackPool = 'standard',
}) {
  final own = [for (final row in results) row.ratingPool];
  final byTour = <String, String>{};
  String? first;
  for (final (index, row) in results.indexed) {
    final pool = own[index];
    final game = row.game;
    if (pool == null || game == null) continue;
    first ??= pool;
    byTour.putIfAbsent(game.tourId, () => pool);
  }
  return [
    for (final (index, row) in results.indexed)
      own[index] ?? byTour[row.official?.tourId] ?? first ?? fallbackPool,
  ];
}

/// A card's rows as metric entries, each on its own rating list.
///
/// [pools] is [scoreCardRatingPools] for the same rows. [kFactorFor] gives
/// the player's K on a list for the rating in use (`chess_players.k`,
/// `rapid_k`, `blitz_k`, else the fallback). The rating is the one the
/// broadcast published with the game, else [playerRating].
List<ScorecardMetricGame> scoreCardMetricGames(
  List<PlayerScoreCardResult> results, {
  required List<String> pools,
  required double? playerRating,
  required double? Function(String pool, double? rating) kFactorFor,
}) {
  assert(pools.length == results.length);
  return [
    for (final (index, row) in results.indexed)
      () {
        final rating = row.playerRating?.toDouble() ?? playerRating;
        return ScorecardMetricGame(
          points: row.points,
          opponentRating: row.opponent.rating.toDouble(),
          rated: row.isRated,
          pool: pools[index],
          playerRating: rating,
          kFactor: kFactorFor(pools[index], rating),
        );
      }(),
  ];
}

bool _samePlayer(
  String firstName,
  int? firstFide,
  String secondName,
  Object? secondFide,
) {
  final secondId = int.tryParse(secondFide?.toString() ?? '');
  if ((firstFide ?? 0) > 0 && (secondId ?? 0) > 0) return firstFide == secondId;
  String key(String name) => name.toLowerCase().replaceAll(
    RegExp(r'[^\p{L}\p{N}\p{M}]', unicode: true),
    '',
  );
  return key(firstName).isNotEmpty && key(firstName) == key(secondName);
}

List<PlayerScoreCardResult> buildPlayerScoreCardResults({
  required String playerName,
  Object? playerFideId,
  required List<GamesTourModel> games,
  List<OfficialRoundResults> officialResults = const [],
  bool sortByRound = true,
}) {
  final entries = <PlayerScoreCardResult>[];
  final seen = <String>{};
  for (final game in games) {
    if (!seen.add(game.gameId)) continue;
    final white = _samePlayer(
      game.whitePlayer.name,
      game.whitePlayer.fideId,
      playerName,
      playerFideId,
    );
    final black = _samePlayer(
      game.blackPlayer.name,
      game.blackPlayer.fideId,
      playerName,
      playerFideId,
    );
    if (!white && !black) continue;
    entries.add(PlayerScoreCardResult(game: game, playerIsWhite: white));
  }
  final byRound = <String, List<OfficialRoundResult>>{};
  for (final round in officialResults) {
    for (final result in round.results) {
      if (!officialResultMatchesPlayer(
        result,
        playerName: playerName,
        playerFideId: playerFideId,
      )) {
        continue;
      }
      byRound
          .putIfAbsent('${result.tourId ?? ''}:${result.roundId}', () => [])
          .add(result);
    }
  }
  for (final matches in byRound.values) {
    if (matches.length != 1) continue;
    final result = matches.single;
    final recorded =
        entries.indexed
            .where(
              (entry) =>
                  entry.$2.game != null &&
                  entry.$2.roundId == result.roundId &&
                  (result.tourId == null ||
                      entry.$2.game!.tourId == result.tourId),
            )
            .toList();
    if (recorded.isNotEmpty) {
      if (recorded.length == 1) {
        final (index, entry) = recorded.single;
        final opponent = entry.opponent;
        if (_samePlayer(
          opponent.name,
          opponent.fideId,
          result.opponentName,
          result.opponentFideId,
        )) {
          entries[index] = PlayerScoreCardResult(
            game: entry.game,
            official: result,
            playerIsWhite: entry.playerIsWhite,
          );
        }
      }
      continue;
    }
    entries.add(
      PlayerScoreCardResult(
        official: result,
        playerIsWhite: result.color == 'white',
      ),
    );
  }
  // Keep the caller's existing game ordering stable within the same round.
  final order = {for (final (i, entry) in entries.indexed) entry: i};
  if (sortByRound) {
    entries.sort((a, b) {
      final round = (a.roundNumber ?? 9999).compareTo(b.roundNumber ?? 9999);
      return round != 0 ? round : order[a]!.compareTo(order[b]!);
    });
  }
  return List.unmodifiable(entries);
}
