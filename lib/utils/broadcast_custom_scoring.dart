import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';

String formatBroadcastScore(double score) {
  return score % 1 == 0 ? score.toInt().toString() : score.toStringAsFixed(1);
}

double? standardResultValueForSide(GameStatus status, {required bool isWhite}) {
  switch (status) {
    case GameStatus.whiteWins:
      return isWhite ? 1.0 : 0.0;
    case GameStatus.blackWins:
      return isWhite ? 0.0 : 1.0;
    case GameStatus.draw:
      return 0.5;
    case GameStatus.bothLost:
      return 0.0;
    case GameStatus.ongoing:
    case GameStatus.unknown:
      return null;
  }
}

String? standardResultLabelForSide(GameStatus status, {required bool isWhite}) {
  final value = standardResultValueForSide(status, isWhite: isWhite);
  if (value == null) return null;
  if (value == 0.5) return '½';
  return formatBroadcastScore(value);
}

({double? score, int played}) resolveBroadcastStandingScore({
  required double? sourceScore,
  required int sourcePlayed,
  required double calculatedScore,
  required int calculatedPlayed,
  bool preserveSourceScore = true,
}) {
  if (preserveSourceScore && sourceScore != null) {
    return (
      score: sourceScore,
      played: sourcePlayed > calculatedPlayed ? sourcePlayed : calculatedPlayed,
    );
  }

  return (score: calculatedScore, played: calculatedPlayed);
}


({double white, double black}) aggregateBroadcastResultPoints({
  required double standardWhitePoints,
  required double standardBlackPoints,
  double? whiteCustomPoints,
  double? blackCustomPoints,
}) {
  final hasAdaptedPoints =
      ((whiteCustomPoints ?? 0) != 0 &&
          whiteCustomPoints != standardWhitePoints) ||
      ((blackCustomPoints ?? 0) != 0 &&
          blackCustomPoints != standardBlackPoints);
  if (!hasAdaptedPoints) {
    return (white: standardWhitePoints, black: standardBlackPoints);
  }

  return (
    white: whiteCustomPoints ?? standardWhitePoints,
    black: blackCustomPoints ?? standardBlackPoints,
  );
}
