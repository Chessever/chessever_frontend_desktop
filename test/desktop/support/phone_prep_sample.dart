import 'package:chessever/desktop/models/player_stats.dart';
import 'package:chessever/desktop/state/player_stats_provider.dart';

PlayerStatsSnapshot phonePrepSampleFor(PlayerStatsRequest request) {
  const tally = PlayerResultTally.new;
  final result = switch (request.databasePath) {
    'sample/lichess.pgn' => (
      tally(wins: 32, draws: 4, losses: 12),
      tally(wins: 28, draws: 9, losses: 11),
    ),
    'sample/chess.pgn' => (
      tally(wins: 16, draws: 6, losses: 2),
      tally(wins: 13, draws: 8, losses: 3),
    ),
    _ when request.windowDays == 180 => (
      tally(wins: 7, draws: 4, losses: 1),
      tally(wins: 5, draws: 2, losses: 3),
    ),
    _ when request.playerOutcome == PlayerStatsOutcomeFilter.win => (
      tally(wins: 39),
      tally(wins: 25),
    ),
    _ => null,
  };
  if (result == null) return phonePrepSample;
  final (white, black) = result;
  final tempo = request.preferredRatingTimeControl ?? 'classical';
  return PlayerStatsSnapshot(
    overall: white + black,
    asWhite: white,
    asBlack: black,
    ratingSeries: phonePrepSample.ratingSeries,
    ratingTimeControlCategory: tempo,
    openings: phonePrepSample.openings.take(2).toList(),
    opponents: const [],
    years: const [],
    lengthBuckets: const [],
    timeControls: [
      PlayerTimeControlStat(category: tempo, count: white.games + black.games),
    ],
  );
}

// Sample statistics for phone previews. No network, files or account required.
final phonePrepSample = PlayerStatsSnapshot(
  overall: const PlayerResultTally(wins: 64, draws: 43, losses: 23),
  asWhite: const PlayerResultTally(wins: 39, draws: 18, losses: 8),
  asBlack: const PlayerResultTally(wins: 25, draws: 25, losses: 15),
  peakRating: 2783,
  latestRating: 2778,
  averageOpponentRating: 2652,
  performanceRating: 2766,
  ratingTimeControlCategory: 'classical',
  ratingSeries: [
    for (final (i, rating)
        in const [
          2742,
          2741,
          2750,
          2743,
          2759,
          2756,
          2765,
          2773,
          2761,
          2771,
          2783,
          2778,
        ].indexed)
      PlayerRatingSpot(date: DateTime(2026, i + 1), rating: rating),
  ],
  openings: const [
    PlayerOpeningStat(
      eco: 'B90',
      name: 'Sicilian Defence, Najdorf Variation',
      tally: PlayerResultTally(wins: 11, draws: 7, losses: 3),
    ),
    PlayerOpeningStat(
      eco: 'C65',
      name: 'Ruy Lopez, Berlin Defence',
      tally: PlayerResultTally(wins: 6, draws: 4, losses: 4),
    ),
    PlayerOpeningStat(
      eco: 'D37',
      name: 'Queen’s Gambit Declined',
      tally: PlayerResultTally(wins: 6, draws: 4, losses: 2),
    ),
    PlayerOpeningStat(
      eco: 'A13',
      name: 'English Opening',
      tally: PlayerResultTally(wins: 5, draws: 3, losses: 2),
    ),
  ],
  opponents: const [
    PlayerOpponentStat(
      name: 'Gukesh D',
      averageRating: 2778,
      tally: PlayerResultTally(wins: 3, draws: 4, losses: 1),
    ),
    PlayerOpponentStat(
      name: 'Fabiano Caruana',
      averageRating: 2794,
      tally: PlayerResultTally(wins: 2, draws: 4, losses: 1),
    ),
  ],
  years: const [
    PlayerYearStat(
      year: 2023,
      tally: PlayerResultTally(wins: 11, draws: 6, losses: 4),
    ),
    PlayerYearStat(
      year: 2024,
      tally: PlayerResultTally(wins: 17, draws: 14, losses: 7),
    ),
    PlayerYearStat(
      year: 2025,
      tally: PlayerResultTally(wins: 16, draws: 11, losses: 6),
    ),
    PlayerYearStat(
      year: 2026,
      tally: PlayerResultTally(wins: 20, draws: 12, losses: 6),
    ),
  ],
  lengthBuckets: const [
    PlayerLengthBucket(label: '0–20', count: 11),
    PlayerLengthBucket(label: '21–30', count: 22),
    PlayerLengthBucket(label: '31–40', count: 41),
    PlayerLengthBucket(label: '41–50', count: 38),
    PlayerLengthBucket(label: '50+', count: 18),
  ],
  timeControls: const [
    PlayerTimeControlStat(category: 'classical', count: 74),
    PlayerTimeControlStat(category: 'rapid', count: 32),
    PlayerTimeControlStat(category: 'blitz', count: 24),
  ],
);
