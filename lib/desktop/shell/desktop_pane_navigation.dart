import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/auth/web_visitor.dart';
import 'package:chessever/desktop/rankings/rankings_location.dart';
import 'package:chessever/desktop/events/desktop_events.dart';
import 'package:chessever/desktop/head_to_head/versus_provider.dart';
import 'package:chessever/desktop/shell/desktop_pane.dart';
import 'package:chessever/desktop/state/active_board_game.dart';
import 'package:chessever/desktop/state/desktop_tabs.dart';
import 'package:chessever/desktop/state/library_destination.dart';
import 'package:chessever/desktop/widgets/library/my_likes/my_likes_view.dart'
    show kMyLikesDestinationId;
import 'package:chessever/desktop/state/play_session.dart';

/// Shared sidebar/command-palette pane navigation.
///
/// Plain sidebar clicks open or activate a destination tab without rewriting
/// the route hosted by the currently active tab.
void openDesktopPaneFromContainer(
  ProviderContainer container,
  DesktopPane pane, {
  bool inNewTab = false,
}) {
  final tabsNotifier = container.read(desktopTabsProvider.notifier);
  final kind = tabKindForPane(pane);

  if (pane == DesktopPane.rankings) {
    openRankingsLocation(container, rankingsHome, inNewTab: inNewTab);
    return;
  }

  // From a matchup the row leads to the page's start, as Rankings' does.
  if (pane == DesktopPane.headToHead &&
      container.read(desktopTabsProvider).active?.kind == TabKind.headToHead) {
    container.read(versusVisitProvider).reset();
    return;
  }

  if (pane == DesktopPane.calendar) {
    final id = tabsNotifier.open(TabKind.events, reuseExisting: !inNewTab);
    final selection = parseEventDirectory(Uri.parse('/events?filter=fide'));
    container
        .read(eventDirectoryByTabProvider.notifier)
        .update((values) => {...values, id: selection});
    return;
  }

  // Special-case Board's scratch tab - the user expects "Board" (Cmd+T new
  // tab, command palette, etc.) to land on a clean workspace, never on a per-game
  // Board tab. Only relevant on plain clicks.
  if (!inNewTab && pane == DesktopPane.board) {
    final tabsState = container.read(desktopTabsProvider);
    final argsByTab = container.read(boardTabGameArgsByTabIdProvider);
    for (final t in tabsState.tabs) {
      if (t.kind == TabKind.board && !argsByTab.containsKey(t.id)) {
        tabsNotifier.activate(t.id);
        return;
      }
    }
    tabsNotifier.open(TabKind.board, reuseExisting: false);
    return;
  }

  // Special-case Play - sidebar click should always land the user on a tab
  // where they can start a *new* game. If the active tab is already a Play tab
  // and it's mid-session, navigating in place is a no-op (the route doesn't
  // change) and the user feels stuck. Look for any existing Play tab in setup;
  // failing that, spawn a fresh one.
  if (!inNewTab && pane == DesktopPane.play) {
    final tabsState = container.read(desktopTabsProvider);
    final sessions = container.read(playSessionArgsByTabIdProvider);
    final active = tabsState.active;
    final activeIsPlayInSetup =
        active != null &&
        active.kind == TabKind.play &&
        !sessions.containsKey(active.id);
    if (!activeIsPlayInSetup) {
      for (final t in tabsState.tabs) {
        if (t.kind == TabKind.play && !sessions.containsKey(t.id)) {
          tabsNotifier.activate(t.id);
          return;
        }
      }
      tabsNotifier.open(TabKind.play, reuseExisting: false);
      return;
    }
  }

  // A /my-likes request waits for LibraryPane, which a signed-out visitor
  // never builds, and the visitor's Library tab shows the My Likes preview
  // while it waits. Asking for the Library itself drops it. Signed-in readers
  // and the native apps consume the request at once, so nothing changes there.
  if (pane == DesktopPane.library &&
      container.read(webVisitorProvider) &&
      container.read(libraryDestinationRequestProvider)?.$2 ==
          kMyLikesDestinationId) {
    container.read(libraryDestinationRequestProvider.notifier).state = null;
  }

  if (inNewTab) {
    // Explicit "open in new tab" - bypass active-tab navigation.
    tabsNotifier.open(kind, reuseExisting: false);
  } else {
    // Default: preserve the active tab's route and open or activate the
    // destination's category tab.
    tabsNotifier.open(kind);
  }
}
