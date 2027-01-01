import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever/screens/standings/utils/fide_rating_change.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:chessever/desktop/services/player_score_card_results.dart';
import 'package:chessever/services/official_round_results.dart';

void main() {
  group('Rilton Cup, round 1, board 44', () {
    final game = _game('board44', 'round-1').copyWith(
      whitePlayer: _player('Perets, Dmytro', 14174456, 2204),
      blackPlayer: _player('Eilenberg, Jonas', 16204271, 2401),
      gameStatus: GameStatus.blackWins,
      fen: 'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1',
      pgn: '[Result "0-1"]\n[Termination "Unplayed"]\n\n0-1',
    );

    List<OfficialRoundResults> pairings(
      String result,
    ) => normalizeOfficialRoundResults(
      {
        'id': 'event',
        'info': {'standings': 'https://chess-results.com/tnr1475608.aspx'},
        'players': [
          {'name': 'Perets, Dmytro', 'fideId': 14174456, 'startNumber': 135},
          {'name': 'Eilenberg, Jonas', 'fideId': 16204271, 'startNumber': 44},
        ],
      },
      [
        {
          'id': 'round-1',
          'slug': 'round-1',
          'tour_id': 'event',
          'pairings': {
            'sourceUrl': 'https://chess-results.com/tnr1475608.aspx',
            'format': 'individual',
            'round_number': 1,
            'pairings': [
              {
                'white': {'no': 135, 'name': 'Dmytro Perets', 'rating': 2204},
                'black': {'no': 44, 'name': 'Jonas Eilenberg', 'rating': 2401},
                'result': result,
              },
            ],
          },
        },
      ],
    );

    test('the one result counts for both players with no moves broadcast', () {
      for (final white in [true, false]) {
        final player = white ? game.whitePlayer : game.blackPlayer;
        final rows = buildPlayerScoreCardResults(
          games: [game],
          playerName: player.name,
          playerFideId: player.fideId,
          officialResults: pairings('0 - 1'),
        );
        expect(rows.single.record, TournamentGameRecord.resultOnly);
        expect(rows.single.points, white ? 0 : 1);
        final metrics = calculateScorecardMetrics(
          playerRating: player.rating.toDouble(),
          kFactor: null,
          games: scoreCardMetricGames(
            rows,
            pools: scoreCardRatingPools(rows),
            playerRating: player.rating.toDouble(),
            kFactorFor: (_, _) => white ? 20 : 10,
          ),
        );
        expect(metrics.byPool['standard']!.games, 1);
        expect(metrics.performanceRating, white ? 1601 : 3004);
        expect(metrics.gameRatingChanges.single, white ? -5 : 2);
        expect(metrics.ratingChange, white ? -5 : 2);
      }
    });

    test('removing the relay row preserves the result and performance', () {
      final row =
          buildPlayerScoreCardResults(
            games: const [],
            playerName: game.whitePlayer.name,
            playerFideId: game.whitePlayer.fideId,
            officialResults: pairings('0 - 1'),
          ).single;
      expect(row.game, isNull);
      expect(row.record, TournamentGameRecord.resultOnly);
      final metrics = calculateScorecardMetrics(
        playerRating: 2204,
        kFactor: 20,
        games: [row.metricGame],
      );
      expect(metrics.performanceRating, 1601);
      expect(metrics.ratingChange, -5);
    });

    test('an official forfeit still scores without rating the game', () {
      final row =
          buildPlayerScoreCardResults(
            games: [game],
            playerName: game.blackPlayer.name,
            officialResults: pairings('- - +'),
          ).single;
      expect(row.points, 1);
      expect(row.metricGame.rated, isFalse);
      expect(row.nonPlayed, isTrue);
    });

    test('a draw outside broadcast coverage counts for performance', () {
      final row =
          buildPlayerScoreCardResults(
            games: [
              game.copyWith(
                gameStatus: GameStatus.draw,
                pgn: '[Termination "Unplayed"]\n\n1/2-1/2',
              ),
            ],
            playerName: game.whitePlayer.name,
            officialResults: pairings('½ - ½'),
          ).single;
      expect(row.points, .5);
      expect(row.metricGame.rated, isTrue);
      expect(row.record, TournamentGameRecord.resultOnly);
    });

    test('conflicting or absent evidence cannot override a no-show', () {
      final official = pairings('0-1').single.results.first;
      for (final candidate in [
        game.copyWith(blackPlayer: _player('Eilenberg, Jonas', 9999, 2401)),
        game.copyWith(pgn: '[Termination "Walkover"]\n\n0-1'),
        game.copyWith(pgn: '[Termination "Unplayed"]\n\n1. e4 0-1'),
        game.copyWith(isDoubleForfeit: true),
      ]) {
        expect(
          tournamentGameRecord(candidate, official: official),
          TournamentGameRecord.unplayed,
        );
      }
      expect(tournamentGameRecord(game), TournamentGameRecord.unplayed);
      expect(
        tournamentGameRecord(
          game,
          official: pairings('1-0').single.results.first,
        ),
        TournamentGameRecord.unplayed,
      );
    });
  });

  test(
    'event scorecard includes an official outcome without inventing a game',
    () {
      final entries = buildPlayerScoreCardResults(
        playerName: 'Player',
        playerFideId: 1,
        games: [],
        officialResults: [
          OfficialRoundResults(
            roundId: 'real-round',
            roundName: 'Round 2',
            roundNumber: 2,
            tourId: 'event',
            results: [
              const OfficialRoundResult(
                playerName: 'Player',
                playerFideId: '1',
                roundId: 'real-round',
                roundName: 'Round 2',
                roundNumber: 2,
                tourId: 'event',
                color: 'black',
                points: .5,
                opponentName: 'Opponent',
                opponentRating: 1700,
              ),
            ],
          ),
        ],
      );
      expect(entries.single.game, isNull);
      expect(entries.single.points, .5);
      expect(entries.single.opponent.name, 'Opponent');
      expect(entries.single.roundLabel, 'R2');
    },
  );
  test(
    'real board and its result win while verified NP enriches rating eligibility',
    () {
      final game = _game('real', 'round-2');
      final rows = buildPlayerScoreCardResults(
        playerName: 'Player',
        playerFideId: 1,
        games: [game],
        officialResults: [_round(nonPlayed: true)],
      );
      expect(rows, hasLength(1));
      expect(rows.single.game, same(game));
      expect(rows.single.points, 1);
      expect(rows.single.nonPlayed, isTrue);
      expect(
        calculateScorecardMetrics(
          playerRating: 1800,
          kFactor: 40,
          games: rows.map((r) => r.metricGame),
        ).ratingChange,
        isNull,
      );
    },
  );
  test('an Armageddon keeps its point and is not rated', () {
    // Norway Chess: a drawn classical game, then the decider of the round.
    final rows = buildPlayerScoreCardResults(
      playerName: 'Player',
      playerFideId: 1,
      games: [_game('decider', 'round-1-armageddon'), _game('b', 'round-2')],
    );
    expect(rows.map((row) => row.points), [1, 1]);
    expect(
      calculateScorecardMetrics(
        playerRating: 1800,
        kFactor: 20,
        games: rows.map((row) => row.metricGame),
      ).gameRatingChanges,
      [null, 10],
    );
  });
  test('ambiguous recorded boards block a synthetic result fallback', () {
    final rows = buildPlayerScoreCardResults(
      playerName: 'Player',
      playerFideId: 1,
      games: [_game('real-a', 'round-2'), _game('real-b', 'round-2')],
      officialResults: [_round()],
    );
    expect(rows, hasLength(2));
    expect(rows.every((row) => row.game != null), isTrue);
  });
  test('duplicate official round entries fail closed', () {
    final rows = buildPlayerScoreCardResults(
      playerName: 'Player',
      playerFideId: 1,
      games: [],
      officialResults: [_round(), _round()],
    );
    expect(rows, isEmpty);
  });
  test(
    'history retains caller order instead of adopting event round order',
    () {
      final rows = buildPlayerScoreCardResults(
        playerName: 'Player',
        playerFideId: 1,
        games: [_game('newer', 'round-8'), _game('older', 'round-1')],
        sortByRound: false,
      );
      expect(rows.map((row) => row.game!.gameId), ['newer', 'older']);
    },
  );
}

OfficialRoundResults _round({bool nonPlayed = false}) => OfficialRoundResults(
  roundId: 'round-2',
  roundName: 'Round 2',
  roundNumber: 2,
  tourId: 'event',
  results: [
    OfficialRoundResult(
      playerName: 'Player',
      playerFideId: '1',
      roundId: 'round-2',
      roundName: 'Round 2',
      roundNumber: 2,
      tourId: 'event',
      points: 0,
      opponentName: 'Opponent',
      opponentFideId: '2',
      opponentRating: 1700,
      nonPlayed: nonPlayed,
    ),
  ],
);
PlayerCard _player(String name, int fide, int rating) => PlayerCard(
  name: name,
  fideId: fide,
  rating: rating,
  countryCode: '',
  federation: '',
  title: '',
  team: null,
);
GamesTourModel _game(String id, String round) {
  return GamesTourModel(
    gameId: id,
    whitePlayer: _player('Player', 1, 1800),
    blackPlayer: _player('Opponent', 2, 1800),
    whiteTimeDisplay: '',
    blackTimeDisplay: '',
    whiteClockCentiseconds: 0,
    blackClockCentiseconds: 0,
    gameStatus: GameStatus.whiteWins,
    roundId: round,
    roundSlug: round,
    tourId: 'event',
  );
}
