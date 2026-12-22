import 'package:chessever/desktop/utils/event_game_card_keyboard_navigation.dart';
import 'package:chessever/desktop/widgets/desktop_for_you_strip_layout.dart';
import 'package:chessever/desktop/widgets/desktop_game_card.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('a column is added only when its cards and gaps fit', () {
    for (final layout in [DesktopCardLayout.compact, DesktopCardLayout.grid]) {
      final metrics = DesktopGameCardsFlow.metricsFor(layout);
      final threshold = metrics.targetWidth * 3 + metrics.spacing * 2;
      expect(
        DesktopGameCardsFlow.columnCountForWidth(layout, threshold - 1),
        2,
      );
      expect(DesktopGameCardsFlow.columnCountForWidth(layout, threshold), 3);
      expect(DesktopGameCardsFlow.columnCountForWidth(layout, 320), 1);
    }
    // Home v3: Card view tiles are at least 270 px wide with 10 px gaps.
    expect(
      DesktopGameCardsFlow.columnCountForWidth(DesktopCardLayout.compact, 3840),
      13,
    );
    // List view is one full-width column of rows at any width.
    for (final width in [320.0, 1200.0, 3840.0]) {
      expect(
        DesktopGameCardsFlow.columnCountForWidth(DesktopCardLayout.list, width),
        1,
      );
    }
  });

  test('Compact arrows reach each row with the rendered column count', () {
    final layout = DesktopForYouStripLayout.compute(
      available: 1218,
      gameCount: 12,
      layout: DesktopCardLayout.compact,
    );
    // floor((1218 + 10) / (270 + 10)) = 4 columns, two rows.
    expect(layout.columns, 4);
    expect(layout.rows, 2);
    expect(layout.visibleCount, 8);
    EventGameCardFocus? focus = const EventGameCardFocus(
      eventIndex: 0,
      column: EventGameCardFocusColumn.game,
    );
    focus = moveEventGameCardFocus(
      current: focus,
      key: LogicalKeyboardKey.arrowDown,
      eventCount: 1,
      gameCountForEvent: (_) => layout.visibleCount,
      gameColumnCountForEvent: (_) => layout.columns,
      hierarchicalGroups: true,
    );
    expect(focus!.gameIndex, 4);
  });
}
