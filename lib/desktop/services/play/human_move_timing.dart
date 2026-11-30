import 'dart:math' as math;

/// How hard a position looks to a human, read from Maia's move policy.
///
/// Maia is trained on human moves, so the shape of its policy is a good
/// stand-in for how obvious a position feels: a 90% top move is the move
/// everyone plays at once, a flat spread is the position people sink time
/// into.
class HumanMoveComplexity {
  const HumanMoveComplexity({
    required this.legalMoveCount,
    required this.topProbability,
    this.isRecapture = false,
  });

  /// Number of legal moves. One legal move is played on reflex.
  final int legalMoveCount;

  /// Probability of the policy's most likely move, 0..1.
  final double topProbability;

  /// The chosen move lands on the square the opponent just moved to, which
  /// is the take-back people play almost without looking.
  final bool isRecapture;

  /// Multiplier on the average per-move budget. Obvious moves land around
  /// 0.2-0.5x, unclear positions around 1.5-1.8x.
  double get thinkFactor {
    if (legalMoveCount <= 1) return 0.15;
    final uncertainty = (1.0 - topProbability.clamp(0.0, 1.0)).toDouble();
    var factor = 0.45 + 1.4 * math.pow(uncertainty, 1.3).toDouble();
    if (isRecapture) factor *= 0.45;
    return factor;
  }

  /// A move a human would often premove or flick out with no thought.
  bool get isReflex =>
      legalMoveCount <= 1 || isRecapture && topProbability >= 0.6;
}

/// Human-like think time for a bot move, in milliseconds.
///
/// The bot spreads its remaining clock (plus the increments it expects to
/// collect) over the moves a human expects the game to last, adjusts by game
/// phase and by how hard the position looks ([complexity]), adds natural
/// variance with occasional long thinks, and never moves faster than a person
/// can see a move and drag a piece. In bullet that means it uses most of its
/// clock the way a human does, instead of answering every move instantly.
///
/// With [random] null the result is deterministic (no variance, no
/// premove-speed reflex moves), which tests rely on.
int humanMoveTimeMillis({
  required int elo,
  required int ownMillis,
  required int incrementMillis,
  int? baseMillis,
  int ply = 20,
  HumanMoveComplexity? complexity,
  math.Random? random,
}) {
  if (ownMillis <= 0) return 20;
  final base = math.max(baseMillis ?? ownMillis, ownMillis);
  final eloFactor = ((elo.clamp(800, 3200) - 800) / 2400).toDouble();

  // Spread what is left over the moves people expect to still play.
  final fullMoves = ply ~/ 2;
  final movesLeft = (40 - fullMoves * 0.5).clamp(15.0, 40.0).toDouble();
  final average = (ownMillis + movesLeft * incrementMillis * 0.9) / movesLeft;

  var target = average * _phaseFactor(ply) * (complexity?.thinkFactor ?? 1.0);

  if (random != null) {
    target *= math.exp(0.38 * _gaussian(random));
    // Every so often a person stops and really thinks, as long as the clock
    // allows it and the position is not trivial.
    final healthyClock = ownMillis >= base * 0.35;
    final nonTrivial = (complexity?.thinkFactor ?? 1.0) >= 0.9;
    if (healthyClock && nonTrivial && random.nextDouble() < 0.07) {
      target *= 2.2 + random.nextDouble();
    }
  }

  final floor = _physicalFloorMillis(
    ownMillis: ownMillis,
    eloFactor: eloFactor,
    complexity: complexity,
    random: random,
  );

  final perMoveCap = math.min(
    _absoluteCapMillis(base).toDouble(),
    ownMillis * (incrementMillis > 0 ? 0.25 : 0.18),
  );
  // Keep a sliver of clock so the bot does not flag on a move it could make.
  final hardCap = ownMillis - math.max(50, ownMillis * 0.1);
  final cap = math.min(perMoveCap, hardCap);
  if (cap <= floor) return math.max(20, cap.round());
  return target.clamp(floor, cap).round();
}

double _phaseFactor(int ply) {
  if (ply < 10) return 0.4; // book moves come out fast
  if (ply < 20) return 0.85;
  if (ply < 70) return 1.15;
  return 0.9;
}

/// Fastest a person plausibly moves: seeing the reply and dragging a piece.
double _physicalFloorMillis({
  required int ownMillis,
  required double eloFactor,
  required HumanMoveComplexity? complexity,
  required math.Random? random,
}) {
  if (random != null &&
      complexity != null &&
      complexity.isReflex &&
      ownMillis < 20000 &&
      random.nextDouble() < 0.6) {
    // Premoved recapture or only move.
    return 90 + random.nextDouble() * 60;
  }
  if (ownMillis < 10000) return 220 - eloFactor * 60; // scramble
  return 340 - eloFactor * 90;
}

int _absoluteCapMillis(int baseMillis) {
  if (baseMillis <= 120000) return 7000;
  if (baseMillis <= 300000) return 18000;
  if (baseMillis <= 1800000) return 60000;
  return 120000;
}

double _gaussian(math.Random random) {
  final u1 = math.max(random.nextDouble(), 1e-9);
  final u2 = random.nextDouble();
  return math.sqrt(-2 * math.log(u1)) * math.cos(2 * math.pi * u2);
}
