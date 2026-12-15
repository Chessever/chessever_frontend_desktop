import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:chessever/desktop/shell/desktop_main_routes.dart';
import 'package:chessever/desktop/shell/desktop_pane.dart';
import 'package:chessever/desktop/shell/desktop_sidebar.dart';
import 'package:chessever/desktop/state/active_board_game.dart';
import 'package:chessever/desktop/state/desktop_tabs.dart';

void main() {
  test('empty workspace has no selected sidebar pane', () {
    expect(sidebarPaneForActiveTabKind(null), isNull);
  });

  test('opened game Board tab leaves the sidebar unselected', () {
    const tab = DesktopTab(
      id: 'database-game-tab',
      kind: TabKind.board,
      title: 'Jing - Zhou',
    );
    final args = BoardTabGameArgs(
      pgn: '1. d4 Nf6 *',
      label: 'Jing - Zhou',
      whiteName: 'Jing, Andrew',
      blackName: 'Zhou, Jianchao',
      databaseTitle: 'safs',
      databaseGames: const [],
    );

    expect(
      sidebarPaneForActiveTab(
        tab,
        boardArgsByTabId: {'database-game-tab': args},
      ),
      isNull,
    );
  });

  test('scratch Board tab still selects the Board sidebar pane', () {
    const tab = DesktopTab(
      id: 'scratch-board-tab',
      kind: TabKind.board,
      title: 'Board',
    );

    expect(sidebarPaneForActiveTab(tab), DesktopPane.board);
  });

  test('discovery destinations are hidden only from the sidebar', () {
    for (final name in ['Countrymen', 'Favorites', 'Collections']) {
      expect(debugDesktopSidebarLabelsInOrder(), isNot(contains(name)));
      expect(debugDesktopSidebarPaneForLabel(name), isNull);
      expect(desktopMainRoutes.map((route) => route.label), contains(name));
      expect(debugDesktopSidebarShortcutForLabel(name, isMacOS: false), isNull);
    }
  });

  test('Rankings tabs select the Rankings sidebar pane', () {
    expect(sidebarPaneForActiveTabKind(TabKind.rankings), DesktopPane.rankings);
  });

  test('News links to its existing tab and highlights its sidebar item', () {
    expect(debugDesktopSidebarPaneForLabel('News'), DesktopPane.news);
    expect(tabKindForPane(DesktopPane.news), TabKind.news);
    expect(sidebarPaneForActiveTabKind(TabKind.news), DesktopPane.news);
  });

  test('player detail tabs leave Prepare available in the sidebar', () {
    expect(sidebarPaneForActiveTabKind(TabKind.playerProfile), isNull);
    expect(sidebarPaneForActiveTabKind(TabKind.playerScoreCard), isNull);
    expect(sidebarPaneForActiveTabKind(TabKind.userProfile), isNull);
  });

  test('primary sidebar route shortcuts follow the visual route order', () {
    const labels = [
      'Home',
      'Library',
      'Prepare',
      'Board',
      'Play',
      'Events',
      'Rankings',
      'News',
    ];
    expect(
      debugDesktopSidebarLabelsInOrder().skip(1).take(labels.length),
      labels,
    );
    for (var index = 0; index < labels.length; index++) {
      final digit = (index + 1) % 10;
      expect(
        debugDesktopSidebarShortcutForLabel(labels[index], isMacOS: false),
        'Ctrl+$digit',
      );
      expect(
        debugDesktopSidebarShortcutForLabel(labels[index], isMacOS: true),
        '⌘$digit',
      );
    }
  });

  test('Repertoire lives on Home, not in the sidebar', () {
    expect(debugDesktopSidebarLabelsInOrder(), isNot(contains('Repertoire')));
    expect(
      desktopMainRouteShortcutBindings().map((binding) => binding.pane),
      isNot(contains(DesktopPane.repertoire)),
    );
    // Still a main route: the command palette and /app/repertoire open it.
    expect(
      desktopMainRoutes.where((route) => route.pane == DesktopPane.repertoire),
      hasLength(1),
    );
  });

  test('numbered route bindings match the visible sidebar labels', () {
    final bindings = desktopMainRouteShortcutBindings().toList();

    expect(bindings.map((binding) => binding.pane), [
      DesktopPane.tournaments,
      DesktopPane.library,

      DesktopPane.players,

      DesktopPane.board,
      DesktopPane.play,
      DesktopPane.events,
      DesktopPane.rankings,
      DesktopPane.news,
    ]);
    expect(bindings.map((binding) => binding.key), [
      LogicalKeyboardKey.digit1,
      LogicalKeyboardKey.digit2,
      LogicalKeyboardKey.digit3,
      LogicalKeyboardKey.digit4,
      LogicalKeyboardKey.digit5,
      LogicalKeyboardKey.digit6,
      LogicalKeyboardKey.digit7,
      LogicalKeyboardKey.digit8,
    ]);
    for (var index = 0; index < bindings.length; index++) {
      final label = debugDesktopSidebarLabelsInOrder()[index + 1];
      expect(bindings[index].pane, debugDesktopSidebarPaneForLabel(label));
    }
  });
}
