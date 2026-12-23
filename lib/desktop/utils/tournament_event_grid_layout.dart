enum TournamentEventGridNavigationIntent {
  left,
  right,
  up,
  down,
  pageUp,
  pageDown,
  home,
  end,
}

/// Side padding of Home (the open event's gutter, so nothing shifts between
/// the two), spacing between cards, and the narrowest a card may get before
/// the grid drops a column. The Events page lays its posters out the same way,
/// so a card keeps its size and its whole name in both lists.
const double kTournamentEventGridPadding = 24;
const double kTournamentEventGridSpacing = 16;
const double kTournamentEventCardMinWidth = 264;

/// Past a regular page's width the cards grow too, as on the Events page.
const double kTournamentEventRegularPage = 1320;
const double kTournamentEventWideCardMinWidth = 320;

/// Columns the Current/Past grid shows in a pane [width] wide. The keyboard
/// navigation and the grid both read this, so arrows move by real rows.
/// Columns for the phone-sized browser's event list, whose tiles are
/// horizontal rows (thumbnail, title, favorite) that need about 320 px each.
int calculateCompactTournamentEventGridColumns(double width) {
  if (width >= 980) return 3;
  if (width >= 640) return 2;
  return 1;
}

int calculateTournamentEventGridColumns(double width) {
  final inner = width - kTournamentEventGridPadding * 2;
  if (!inner.isFinite || inner <= kTournamentEventCardMinWidth) return 1;
  final minCard =
      inner > kTournamentEventRegularPage
          ? kTournamentEventWideCardMinWidth
          : kTournamentEventCardMinWidth;
  return ((inner + kTournamentEventGridSpacing) /
          (minCard + kTournamentEventGridSpacing))
      .floor()
      .clamp(1, 12);
}

/// Width of each of [columns] cards across a pane [width] wide.
double tournamentEventGridCardWidth({
  required double width,
  required int columns,
}) =>
    (width -
        kTournamentEventGridPadding * 2 -
        kTournamentEventGridSpacing * (columns - 1)) /
    columns;

/// Card height for [columns] cards across a pane [width] wide: the cover plus
/// a fixed text block, so every card in a row lines up.
double tournamentEventGridCardHeight({
  required double width,
  required int columns,
  required double coverAspect,
  required double bodyHeight,
}) {
  return tournamentEventGridCardWidth(width: width, columns: columns) /
          coverAspect +
      bodyHeight;
}

int resolveTournamentEventGridSelectionIndex({
  required List<String> ids,
  required String? selectedId,
}) {
  if (ids.isEmpty) {
    return -1;
  }
  if (selectedId == null) {
    return 0;
  }
  final index = ids.indexOf(selectedId);
  return index < 0 ? 0 : index;
}

int moveTournamentEventGridSelectionIndex({
  required int currentIndex,
  required int itemCount,
  required int columns,
  required TournamentEventGridNavigationIntent intent,
  required int pageRows,
}) {
  if (itemCount <= 0) {
    return -1;
  }
  final base = currentIndex.clamp(0, itemCount - 1).toInt();
  final safeColumns = columns.clamp(1, itemCount).toInt();
  final safePageRows = pageRows < 1 ? 1 : pageRows;
  final target = switch (intent) {
    TournamentEventGridNavigationIntent.right => base + 1,
    TournamentEventGridNavigationIntent.left => base - 1,
    TournamentEventGridNavigationIntent.down => base + safeColumns,
    TournamentEventGridNavigationIntent.up => base - safeColumns,
    TournamentEventGridNavigationIntent.pageDown =>
      base + safeColumns * safePageRows,
    TournamentEventGridNavigationIntent.pageUp =>
      base - safeColumns * safePageRows,
    TournamentEventGridNavigationIntent.home => 0,
    TournamentEventGridNavigationIntent.end => itemCount - 1,
  };
  return target.clamp(0, itemCount - 1).toInt();
}

/// Resolves the next selected tournament id for a Current/Past grid intent.
///
/// Returns `null` when the grid is empty. When the selection does not move
/// (already at an edge), returns the same id that is currently resolved so
/// callers can keep the highlighter stable and still treat the key as handled.
String? nextTournamentEventGridSelectedId({
  required List<String> ids,
  required String? selectedId,
  required int columns,
  required TournamentEventGridNavigationIntent intent,
  required int pageRows,
}) {
  if (ids.isEmpty) return null;
  final base = resolveTournamentEventGridSelectionIndex(
    ids: ids,
    selectedId: selectedId,
  );
  final next = moveTournamentEventGridSelectionIndex(
    currentIndex: base,
    itemCount: ids.length,
    columns: columns,
    intent: intent,
    pageRows: pageRows,
  );
  return ids[next];
}

/// Whether a Current/Past grid [HardwareKeyboard] host may intercept a key.
///
/// Persistent tab stacks keep inactive panes mounted under [TickerMode]
/// disabled. Those hosts must return false so the active pane owns arrows /
/// Page / Home / End (same contract as For You `activeId` gating and
/// [PaneKeyboardScroll] / grouped game keyboard TickerMode checks).
bool shouldTournamentEventGridHandleGlobalKey({
  required bool mounted,
  required bool tickerModeEnabled,
  required bool hostHasFocus,
  required bool hasNavigationModifier,
  required bool hasEditableTextFocus,
  required bool isRelevantKey,
}) {
  if (!mounted || !tickerModeEnabled) return false;
  // When the host Focus already owns the event, leave it to onKeyEvent so we
  // do not advance selection twice.
  if (hostHasFocus) return false;
  if (hasNavigationModifier || hasEditableTextFocus) return false;
  return isRelevantKey;
}
