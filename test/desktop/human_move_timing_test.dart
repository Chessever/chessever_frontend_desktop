import 'dart:math' as math;

import 'package:chessever/desktop/services/play/human_move_timing.dart';
import 'package:flutter_test/flutter_test.dart';

/// Plays [moves] bot moves on one clock and returns every think time.
List<int> _simulate({
  required int baseMillis,
  required int incrementMillis,
  required int seed,
  int moves = 60,
}) {
  final random = math.Random(seed);
  var clock = baseMillis;
  final times = <int>[];
  for (var i = 0; i < moves; i++) {
    final ply = i * 2 + 1;
    final complexity = HumanMoveComplexity(
      legalMoveCount: 2 + random.nextInt(35),
      topProbability: random.nextDouble(),
      isRecapture: random.nextDouble() < 0.1,
    );
    final t = humanMoveTimeMillis(
      elo: 1600,
      ownMillis: clock,
      incrementMillis: incrementMillis,
      baseMillis: baseMillis,
      ply: ply,
      complexity: complexity,
      random: random,
    );
    times.add(t);
    clock = clock - t + incrementMillis;
  }
  return times;
}

void main() {
  test('1+0 bullet bot spends its clock like a human and never flags', () {
    for (var seed = 0; seed < 50; seed++) {
      final times = _simulate(
        baseMillis: 60000,
        incrementMillis: 0,
        seed: seed,
      );
      final first40 = times.take(40).fold<int>(0, (a, b) => a + b);
      // A human uses most of a bullet clock over 40 moves.
      expect(first40, greaterThan(30000), reason: 'seed $seed');
      expect(first40, lessThan(60000), reason: 'seed $seed');
      final total = times.fold<int>(0, (a, b) => a + b);
      expect(total, lessThan(60000), reason: 'seed $seed');
    }
  });

  test('bullet middlegame moves are not instant', () {
    final t = humanMoveTimeMillis(
      elo: 1600,
      ownMillis: 50000,
      incrementMillis: 0,
      baseMillis: 60000,
      ply: 30,
      complexity: const HumanMoveComplexity(
        legalMoveCount: 30,
        topProbability: 0.35,
      ),
    );
    expect(t, greaterThan(1200));
  });

  test('obvious moves are faster than unclear ones', () {
    int at(HumanMoveComplexity c) => humanMoveTimeMillis(
      elo: 1600,
      ownMillis: 150000,
      incrementMillis: 2000,
      baseMillis: 180000,
      ply: 30,
      complexity: c,
    );
    final obvious = at(
      const HumanMoveComplexity(legalMoveCount: 25, topProbability: 0.92),
    );
    final unclear = at(
      const HumanMoveComplexity(legalMoveCount: 25, topProbability: 0.15),
    );
    final recapture = at(
      const HumanMoveComplexity(
        legalMoveCount: 25,
        topProbability: 0.92,
        isRecapture: true,
      ),
    );
    expect(unclear, greaterThan(obvious * 2));
    expect(recapture, lessThan(obvious));
  });

  test('openings are played faster than middlegames', () {
    int at(int ply) => humanMoveTimeMillis(
      elo: 1600,
      ownMillis: 170000,
      incrementMillis: 0,
      baseMillis: 180000,
      ply: ply,
    );
    expect(at(4), lessThan(at(30)));
  });

  test('never faster than a human hand outside reflex moves', () {
    final random = math.Random(3);
    for (var i = 0; i < 500; i++) {
      final t = humanMoveTimeMillis(
        elo: 2600,
        ownMillis: 12000 + random.nextInt(40000),
        incrementMillis: 0,
        baseMillis: 60000,
        ply: 20 + random.nextInt(40),
        complexity: HumanMoveComplexity(
          legalMoveCount: 20,
          topProbability: random.nextDouble() * 0.9,
        ),
        random: random,
      );
      expect(t, greaterThanOrEqualTo(240));
    }
  });

  test('scrambles quickly but keeps clock in hand', () {
    final t = humanMoveTimeMillis(
      elo: 1600,
      ownMillis: 2000,
      incrementMillis: 0,
      baseMillis: 60000,
      ply: 80,
    );
    expect(t, lessThan(400));
    expect(t, lessThan(2000 - 50));
  });
}
