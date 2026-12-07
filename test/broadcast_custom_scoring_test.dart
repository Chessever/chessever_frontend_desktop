import 'package:flutter_test/flutter_test.dart';
import 'package:chessever/utils/broadcast_custom_scoring.dart';

void main() {
  group('broadcast standings score resolution', () {
    test('preserves custom source score and updates played count', () {
      final resolved = resolveBroadcastStandingScore(
        sourceScore: 3.0,
        sourcePlayed: 1,
        calculatedScore: 1.0,
        calculatedPlayed: 1,
      );

      expect(resolved.score, 3.0);
      expect(resolved.played, 1);
    });

    test('falls back to calculated score when no source score exists', () {
      final resolved = resolveBroadcastStandingScore(
        sourceScore: null,
        sourcePlayed: 0,
        calculatedScore: 1.5,
        calculatedPlayed: 2,
      );

      expect(resolved.score, 1.5);
      expect(resolved.played, 2);
    });
  });
}
