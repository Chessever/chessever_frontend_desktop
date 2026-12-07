
import 'package:chessever/desktop/utils/tournament_event_grid_layout.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('shipped nextTournamentEventGridSelectedId (production key path)', () {
    test('right arrow advances selection across a multi-card grid', () {
      const ids = ['norway', 'limburg', 'chicago', 'wijk', 'tata', 'dortmund'];
      String? selectedId;

      void apply(TournamentEventGridNavigationIntent intent) {
        selectedId = nextTournamentEventGridSelectedId(
          ids: ids,
          selectedId: selectedId,
          columns: 3,
          intent: intent,
          pageRows: 5,
        );
      }

      apply(TournamentEventGridNavigationIntent.right);
      expect(selectedId, 'limburg');
      apply(TournamentEventGridNavigationIntent.right);
      expect(selectedId, 'chicago');
      apply(TournamentEventGridNavigationIntent.down);
      expect(selectedId, 'dortmund');
      apply(TournamentEventGridNavigationIntent.left);
      expect(selectedId, 'tata');
      apply(TournamentEventGridNavigationIntent.home);
      expect(selectedId, 'norway');
      apply(TournamentEventGridNavigationIntent.end);
      expect(selectedId, 'dortmund');
    });

    test('returns null for an empty grid', () {
      expect(
        nextTournamentEventGridSelectedId(
          ids: const [],
          selectedId: 'x',
          columns: 2,
          intent: TournamentEventGridNavigationIntent.right,
          pageRows: 5,
        ),
        isNull,
      );
    });
  });
}
