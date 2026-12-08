import 'package:chessever/desktop/utils/tournament_event_grid_layout.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('calculateTournamentEventGridColumns', () {
    // Home v3: cards are at least 200px wide with 14px gaps, inside 20px of
    // pane padding on each side.
    test('adds a column only when a full 200px card and its gap fit', () {
      // inner = width - 40; columns = floor((inner + 14) / 214).
      expect(calculateTournamentEventGridColumns(40 + 200), 1);
      expect(calculateTournamentEventGridColumns(40 + 413), 1);
      expect(calculateTournamentEventGridColumns(40 + 414), 2);
      expect(calculateTournamentEventGridColumns(1200), 5);
      expect(calculateTournamentEventGridColumns(1400), 6);
    });

    test('never fewer than one column, even on very narrow panes', () {
      expect(calculateTournamentEventGridColumns(320), 1);
      expect(calculateTournamentEventGridColumns(0), 1);
    });
  });

  test('every card in a row is the cover plus the same text block', () {
    final height = tournamentEventGridCardHeight(
      width: 1200,
      columns: 5,
      coverAspect: 16 / 10,
      bodyHeight: 108,
    );
    // (1160 - 4 * 14) / 5 = 220.8 wide -> 138 cover + 108 text.
    expect(height, closeTo(246, 0.01));
  });

  group('resolveTournamentEventGridSelectionIndex', () {
    test('keeps the selected event when it is still visible', () {
      expect(
        resolveTournamentEventGridSelectionIndex(
          ids: const ['norway', 'limburg', 'chicago'],
          selectedId: 'limburg',
        ),
        1,
      );
    });

    test('falls back to the first visible event for stale selections', () {
      expect(
        resolveTournamentEventGridSelectionIndex(
          ids: const ['norway', 'limburg', 'chicago'],
          selectedId: 'missing-event',
        ),
        0,
      );
      expect(
        resolveTournamentEventGridSelectionIndex(
          ids: const ['norway', 'limburg', 'chicago'],
          selectedId: null,
        ),
        0,
      );
    });

    test('returns -1 for empty grids', () {
      expect(
        resolveTournamentEventGridSelectionIndex(
          ids: const [],
          selectedId: 'missing-event',
        ),
        -1,
      );
    });
  });

  group('moveTournamentEventGridSelectionIndex', () {
    test('moves through a three-column grid by row and column', () {
      expect(
        moveTournamentEventGridSelectionIndex(
          currentIndex: 4,
          itemCount: 9,
          columns: 3,
          intent: TournamentEventGridNavigationIntent.right,
          pageRows: 5,
        ),
        5,
      );
      expect(
        moveTournamentEventGridSelectionIndex(
          currentIndex: 4,
          itemCount: 9,
          columns: 3,
          intent: TournamentEventGridNavigationIntent.left,
          pageRows: 5,
        ),
        3,
      );
      expect(
        moveTournamentEventGridSelectionIndex(
          currentIndex: 4,
          itemCount: 9,
          columns: 3,
          intent: TournamentEventGridNavigationIntent.down,
          pageRows: 5,
        ),
        7,
      );
      expect(
        moveTournamentEventGridSelectionIndex(
          currentIndex: 4,
          itemCount: 9,
          columns: 3,
          intent: TournamentEventGridNavigationIntent.up,
          pageRows: 5,
        ),
        1,
      );
    });

    test('clamps paging and edge navigation inside the visible events', () {
      expect(
        moveTournamentEventGridSelectionIndex(
          currentIndex: 1,
          itemCount: 10,
          columns: 3,
          intent: TournamentEventGridNavigationIntent.pageDown,
          pageRows: 3,
        ),
        9,
      );
      expect(
        moveTournamentEventGridSelectionIndex(
          currentIndex: 2,
          itemCount: 10,
          columns: 3,
          intent: TournamentEventGridNavigationIntent.pageUp,
          pageRows: 3,
        ),
        0,
      );
      expect(
        moveTournamentEventGridSelectionIndex(
          currentIndex: 5,
          itemCount: 10,
          columns: 3,
          intent: TournamentEventGridNavigationIntent.home,
          pageRows: 3,
        ),
        0,
      );
      expect(
        moveTournamentEventGridSelectionIndex(
          currentIndex: 5,
          itemCount: 10,
          columns: 3,
          intent: TournamentEventGridNavigationIntent.end,
          pageRows: 3,
        ),
        9,
      );
    });

    test('arrow navigation leaves the initial card when more cards exist', () {
      // Production path: null selectedId resolves to 0, then Right moves to 1.
      final base = resolveTournamentEventGridSelectionIndex(
        ids: const ['a', 'b', 'c', 'd'],
        selectedId: null,
      );
      expect(base, 0);
      expect(
        moveTournamentEventGridSelectionIndex(
          currentIndex: base,
          itemCount: 4,
          columns: 2,
          intent: TournamentEventGridNavigationIntent.right,
          pageRows: 5,
        ),
        1,
      );
      expect(
        moveTournamentEventGridSelectionIndex(
          currentIndex: 0,
          itemCount: 4,
          columns: 2,
          intent: TournamentEventGridNavigationIntent.down,
          pageRows: 5,
        ),
        2,
      );
    });
  });

  group('shouldTournamentEventGridHandleGlobalKey', () {
    test('inactive ticker mode never claims keys (mounted host must yield)', () {
      expect(
        shouldTournamentEventGridHandleGlobalKey(
          mounted: true,
          tickerModeEnabled: false,
          hostHasFocus: false,
          hasNavigationModifier: false,
          hasEditableTextFocus: false,
          isRelevantKey: true,
        ),
        isFalse,
      );
    });

    test('active host without focus claims relevant navigation keys', () {
      expect(
        shouldTournamentEventGridHandleGlobalKey(
          mounted: true,
          tickerModeEnabled: true,
          hostHasFocus: false,
          hasNavigationModifier: false,
          hasEditableTextFocus: false,
          isRelevantKey: true,
        ),
        isTrue,
      );
    });

    test('when host Focus already owns the key, hardware path yields', () {
      expect(
        shouldTournamentEventGridHandleGlobalKey(
          mounted: true,
          tickerModeEnabled: true,
          hostHasFocus: true,
          hasNavigationModifier: false,
          hasEditableTextFocus: false,
          isRelevantKey: true,
        ),
        isFalse,
      );
    });

    test('does not claim keys for text fields or modifier combos', () {
      expect(
        shouldTournamentEventGridHandleGlobalKey(
          mounted: true,
          tickerModeEnabled: true,
          hostHasFocus: false,
          hasNavigationModifier: false,
          hasEditableTextFocus: true,
          isRelevantKey: true,
        ),
        isFalse,
      );
      expect(
        shouldTournamentEventGridHandleGlobalKey(
          mounted: true,
          tickerModeEnabled: true,
          hostHasFocus: false,
          hasNavigationModifier: true,
          hasEditableTextFocus: false,
          isRelevantKey: true,
        ),
        isFalse,
      );
    });

    test('unmounted host never claims keys', () {
      expect(
        shouldTournamentEventGridHandleGlobalKey(
          mounted: false,
          tickerModeEnabled: true,
          hostHasFocus: false,
          hasNavigationModifier: false,
          hasEditableTextFocus: false,
          isRelevantKey: true,
        ),
        isFalse,
      );
    });
  });

  test('phone-browser event rows never shrink below a readable width', () {
    // Compact tiles are horizontal rows; the desktop cover-card rule would
    // put three or four on a landscape phone and cut every title.
    expect(calculateCompactTournamentEventGridColumns(390), 1);
    expect(calculateCompactTournamentEventGridColumns(690), 2);
    expect(calculateCompactTournamentEventGridColumns(900), 2);
    expect(calculateCompactTournamentEventGridColumns(1000), 3);
  });
}
