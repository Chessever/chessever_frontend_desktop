import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/state/active_board_game.dart';
import 'package:chessever/desktop/state/desktop_tabs.dart';

/// Identifier for the primary content pane shown in the desktop shell.
///
/// The desktop shell does not push routes for top-level navigation; the user
/// opens content as Chrome-style tabs. This enum is the legacy identifier
/// the sidebar and existing intents speak in — it maps 1:1 onto the subset
/// of [TabKind] values the sidebar can spawn. Newer kinds (opening explorer,
/// board editor, watch) live only on `TabKind`.
enum DesktopPane {
  board,
  tournaments,
  library,
  collections,
  favorites,
  players,
  rankings,
  calendar,
  countrymen,
  openingExplorer,
  boardEditor,
  play,
  settings,
  inbox,

  /// The reader's Repertoire (saved openings and positions). Added last so
  /// existing pane order and number shortcuts do not reshuffle.
  repertoire,
  events,
  news,
}

/// Maps a sidebar pane identifier to its corresponding tab kind.
TabKind tabKindForPane(DesktopPane pane) {
  switch (pane) {
    case DesktopPane.events:
      return TabKind.events;
    case DesktopPane.news:
      return TabKind.news;
    case DesktopPane.inbox:
      return TabKind.inbox;
    case DesktopPane.board:
      return TabKind.board;
    case DesktopPane.tournaments:
      return TabKind.tournaments;
    case DesktopPane.library:
      return TabKind.library;
    case DesktopPane.collections:
      return TabKind.collections;
    case DesktopPane.favorites:
      return TabKind.favorites;
    case DesktopPane.players:
      return TabKind.players;
    case DesktopPane.rankings:
      return TabKind.rankings;
    case DesktopPane.calendar:
      return TabKind.calendar;
    case DesktopPane.countrymen:
      return TabKind.countrymen;
    case DesktopPane.openingExplorer:
      return TabKind.openingExplorer;
    case DesktopPane.boardEditor:
      return TabKind.boardEditor;
    case DesktopPane.play:
      return TabKind.play;
    case DesktopPane.settings:
      return TabKind.settings;
    case DesktopPane.repertoire:
      return TabKind.repertoire;
  }
}

/// Inverse of [tabKindForPane]. Returns null for tab kinds with no matching
/// sidebar entry (opening explorer, board editor, watch — they live only in
/// the new-tab menu).
DesktopPane? paneForTabKind(TabKind kind) {
  switch (kind) {
    case TabKind.events:
      return DesktopPane.events;
    case TabKind.eventDetail:
      // An event page, like an opened game, highlights nothing: it may come
      // from Home, and Events stays one click away from its list.
      return null;
    case TabKind.news:
      return DesktopPane.news;
    case TabKind.inbox:
      return DesktopPane.inbox;
    case TabKind.board:
      return DesktopPane.board;
    case TabKind.tournaments:
    case TabKind.tournamentDetail:
    case TabKind.smartGames:
    case TabKind.likes:
    case TabKind.reports:
    case TabKind.headToHead:
    case TabKind.sitePage:
      // Tournament detail and smart game collection tabs map back to the
      // Tournaments sidebar entry — they're deeper views of the same category.
      return DesktopPane.tournaments;
    case TabKind.library:
    case TabKind.databaseWorkspace:
      return DesktopPane.library;
    case TabKind.collections:
    case TabKind.collectionWorkspace:
      // An opened collection is a deeper view of Collections.
      return DesktopPane.collections;
    case TabKind.favorites:
      return DesktopPane.favorites;
    case TabKind.players:
      return DesktopPane.players;
    case TabKind.rankings:
      return DesktopPane.rankings;
    case TabKind.calendar:
      return DesktopPane.calendar;
    case TabKind.countrymen:
      return DesktopPane.countrymen;
    case TabKind.settings:
      return DesktopPane.settings;
    case TabKind.howToUse:
    case TabKind.watch:
      return null;
    case TabKind.openingExplorer:
      return DesktopPane.openingExplorer;
    case TabKind.boardEditor:
      return DesktopPane.boardEditor;
    case TabKind.play:
      return DesktopPane.play;
    case TabKind.playerScoreCard:
    case TabKind.teamScoreCard:
    case TabKind.playerProfile:
    case TabKind.userProfile:
      // Player detail/profile tabs are destinations, not the Prepare
      // workspace itself. Leaving the sidebar unselected also keeps Prepare
      // clickable as an explicit way back to opponent preparation.
      return null;
    case TabKind.referralContest:
    case TabKind.referrals:
    case TabKind.points:
    case TabKind.boardSettings:
      // Subscreen of the desktop preferences pane: keep the Settings
      // sidebar item highlighted while it is foregrounded.
      return DesktopPane.settings;
    case TabKind.repertoire:
      return DesktopPane.repertoire;
  }
}

/// Sidebar highlight derived from the foreground tab.
///
/// Returns null when the workspace is empty so the welcome/home pane does not
/// incorrectly keep Board highlighted after the last tab is closed.
DesktopPane? sidebarPaneForActiveTabKind(TabKind? kind) {
  if (kind == null) return null;
  return paneForTabKind(kind);
}

/// Sidebar highlight derived from the foreground tab plus its source context.
///
/// Board tabs are special: the clean analysis board highlights Board, while an
/// opened game is treated as a detail workspace and leaves the sidebar clear.
DesktopPane? sidebarPaneForActiveTab(
  DesktopTab? tab, {
  Map<String, BoardTabGameArgs> boardArgsByTabId = const {},
}) => sidebarPaneForTab(
  tab,
  hasBoardArgs: tab != null && boardArgsByTabId.containsKey(tab.id),
);

/// [sidebarPaneForActiveTab] for a caller that only knows whether [tab] has
/// Board-game args. The shell watches that one bool, so a live move that
/// rewrites the args map does not rebuild it.
DesktopPane? sidebarPaneForTab(DesktopTab? tab, {required bool hasBoardArgs}) {
  if (tab == null) return null;

  if (tab.kind == TabKind.board) {
    if (!hasBoardArgs) return DesktopPane.board;

    // An opened game is a detail workspace, not the clean analysis Board.
    // Do not highlight Board (or its source category), so Board remains an
    // obvious clickable route back to a fresh analysis workspace.
    return null;
  }

  return sidebarPaneForActiveTabKind(tab.kind);
}

/// Active pane derived from the foreground tab. Read-only — to *change* the
/// active pane, open or activate a tab via `desktopTabsProvider.notifier`.
/// Returns `DesktopPane.board` as a stable fallback when the foreground tab
/// is one of the kinds the sidebar doesn't represent or the workspace is empty.
final desktopPaneProvider = Provider<DesktopPane>((ref) {
  final tabsState = ref.watch(desktopTabsProvider);
  final boardArgsByTabId = ref.watch(boardTabGameArgsByTabIdProvider);

  return sidebarPaneForActiveTab(
        tabsState.active,
        boardArgsByTabId: boardArgsByTabId,
      ) ??
      DesktopPane.board;
});
