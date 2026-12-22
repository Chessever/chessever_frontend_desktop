import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/panes/library_pane.dart';
import 'package:chessever/desktop/state/active_player.dart';
import 'package:chessever/desktop/state/desktop_tabs.dart';

void main() {
  group('DesktopTabsNotifier', () {
    test('starts on tabless Home', () {
      final tabs = DesktopTabsNotifier();

      expect(tabs.state.tabs, isEmpty);
      expect(tabs.state.activeId, desktopHomeTabId);
      expect(tabs.state.active?.kind, TabKind.tournaments);
      expect(tabs.state.active?.title, 'Home');
    });

    test('legacy How to use cannot create a workspace tab', () {
      final tabs = DesktopTabsNotifier();
      tabs.open(TabKind.howToUse);
      expect(tabs.state.tabs, isEmpty);
      expect(tabs.state.isHomeVisible, isTrue);
      final library = tabs.navigateActive(TabKind.library);
      expect(tabs.state.activeId, library);
      expect(tabs.state.tabs.single.kind, TabKind.library);
    });

    test('opens background tabs without changing the active tab', () {
      final tabs = DesktopTabsNotifier();

      final first = tabs.state.activeId;
      final background = tabs.open(
        TabKind.board,
        reuseExisting: false,
        focus: false,
      );

      expect(tabs.state.activeId, first);
      expect(tabs.state.tabs.map((t) => t.id), contains(background));
    });

    test('switches tabs by Chrome-style index and last-tab shortcuts', () {
      final tabs = DesktopTabsNotifier();
      final board = tabs.open(TabKind.board, reuseExisting: false);
      final library = tabs.open(TabKind.library, reuseExisting: false);
      final players = tabs.open(TabKind.players, reuseExisting: false);

      tabs.activateAt(0);
      expect(tabs.state.activeId, board);

      tabs.activateLast();
      expect(tabs.state.activeId, players);

      tabs.activateAt(1);
      expect(tabs.state.activeId, library);
    });

    test('cycles next and previous with wraparound', () {
      final tabs = DesktopTabsNotifier();
      tabs.open(TabKind.board, reuseExisting: false);
      final library = tabs.open(TabKind.library, reuseExisting: false);

      expect(tabs.state.activeId, library);

      tabs.activateNext();
      expect(tabs.state.activeId, tabs.state.tabs.first.id);

      tabs.activatePrevious();
      expect(tabs.state.activeId, library);
    });

    test('tells a tab the viewer picked from a page that opened', () {
      // A stream plays on behind the first and stops behind the second.
      final notifier = DesktopTabsNotifier();
      final board = notifier.open(TabKind.board, reuseExisting: false);
      final card = notifier.open(TabKind.playerScoreCard, reuseExisting: false);
      expect(notifier.activeTabWasPicked, isFalse);

      notifier.pick(board);
      notifier.rename(board, title: 'Carlsen');
      expect(notifier.activeTabWasPicked, isTrue);

      // The same player's score card again: it only comes forward.
      notifier.activate(card);
      expect(notifier.activeTabWasPicked, isFalse);

      notifier.activateNext();
      expect(notifier.activeTabWasPicked, isTrue);
      notifier.showHome();
      expect(notifier.activeTabWasPicked, isFalse);
    });

    test('closing the active tab returns to the previous active tab', () {
      final tabs = DesktopTabsNotifier();
      final board = tabs.open(TabKind.board, reuseExisting: false);
      final library = tabs.open(TabKind.library, reuseExisting: false);
      final players = tabs.open(TabKind.players, reuseExisting: false);

      tabs.activate(board);
      tabs.close(board);
      expect(tabs.state.activeId, players);

      tabs.close(players);
      expect(tabs.state.activeId, library);
    });

    test(
      'closing a database tab opened from Library restores Library context',
      () {
        final tabs = DesktopTabsNotifier();
        final library = tabs.open(TabKind.library, reuseExisting: false);
        tabs.open(TabKind.players, reuseExisting: false);
        tabs.activate(library);

        final database = tabs.open(
          TabKind.databaseWorkspace,
          title: 'ChessEver post',
          reuseExisting: false,
        );

        expect(tabs.state.activeId, database);
        tabs.close(database);
        expect(tabs.state.activeId, library);
        expect(tabs.state.active?.kind, TabKind.library);
      },
    );

    test('keeps independent route history per tab', () {
      final tabs = DesktopTabsNotifier();

      tabs.navigateActive(TabKind.library);
      tabs.navigateActive(TabKind.players);
      final firstTab = tabs.state.activeId!;
      final secondTab = tabs.open(TabKind.settings, reuseExisting: false);
      tabs.navigateActive(TabKind.countrymen);

      tabs.activate(firstTab);
      expect(tabs.state.active?.kind, TabKind.players);
      expect(tabs.state.canGoBack, isTrue);
      expect(tabs.state.canGoForward, isFalse);

      tabs.goBack();
      expect(tabs.state.active?.kind, TabKind.library);
      expect(tabs.state.canGoForward, isTrue);

      tabs.activate(secondTab);
      expect(tabs.state.active?.kind, TabKind.countrymen);
      tabs.goBack();
      expect(tabs.state.active?.kind, TabKind.settings);
    });

    test('route back and forward preserve browser stack semantics', () {
      final tabs = DesktopTabsNotifier();

      tabs.navigateActive(TabKind.library);
      tabs.navigateActive(TabKind.players);
      tabs.navigateActive(TabKind.settings);

      tabs.goBack();
      expect(tabs.state.active?.kind, TabKind.players);
      expect(tabs.state.canGoBack, isTrue);
      expect(tabs.state.canGoForward, isTrue);

      tabs.goBack();
      expect(tabs.state.active?.kind, TabKind.library);
      expect(tabs.state.canGoBack, isFalse);

      tabs.goForward();
      expect(tabs.state.active?.kind, TabKind.players);

      tabs.navigateActive(TabKind.favorites);
      expect(tabs.state.active?.kind, TabKind.favorites);
      expect(tabs.state.canGoForward, isFalse);
    });

    test('player profile section survives opening a game and going back', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      final tabs = container.read(desktopTabsProvider.notifier);
      tabs.navigateActive(TabKind.playerProfile);
      final profileTabId = container.read(desktopTabsProvider).activeId!;
      container.read(playerProfileSectionByTabIdProvider.notifier).state = {
        profileTabId: PlayerProfileSection.games,
      };

      tabs.navigateActive(TabKind.board);
      tabs.goBack();

      expect(container.read(desktopTabsProvider).activeId, profileTabId);
      expect(
        container.read(desktopTabsProvider).active?.kind,
        TabKind.playerProfile,
      );
      expect(
        container.read(playerProfileSectionByTabIdProvider)[profileTabId],
        PlayerProfileSection.games,
      );
    });

    test('route history is bounded for long-running tabs', () {
      final tabs = DesktopTabsNotifier();

      for (var i = 0; i < 60; i++) {
        tabs.navigateActive(i.isEven ? TabKind.library : TabKind.players);
      }

      expect(tabs.state.active?.backHistory.length, 50);
    });

    test('reorders using ReorderableListView indexes', () {
      final tabs = DesktopTabsNotifier();
      final board = tabs.open(TabKind.board, reuseExisting: false);
      final library = tabs.open(TabKind.library, reuseExisting: false);
      final players = tabs.open(TabKind.players, reuseExisting: false);

      // ReorderableListView.onReorder reports the destination before the old
      // item is removed, so moving board after library reports 2.
      tabs.reorder(0, 2);
      expect(tabs.state.tabs.map((t) => t.id), [library, board, players]);

      tabs.reorder(2, 0);
      expect(tabs.state.tabs.map((t) => t.id), [players, library, board]);
    });

    test('opens database workspace tabs as separate database routes', () {
      final tabs = DesktopTabsNotifier();

      final first = tabs.open(
        TabKind.databaseWorkspace,
        title: 'TWIC',
        reuseExisting: false,
      );
      final second = tabs.open(
        TabKind.databaseWorkspace,
        title: 'Rep-Ruben.pgn',
        reuseExisting: false,
      );

      expect(first, isNot(second));
      expect(tabs.state.activeId, second);
      expect(
        tabs.state.tabs.where((t) => t.kind == TabKind.databaseWorkspace),
        hasLength(2),
      );
      expect(tabs.state.active?.title, 'Rep-Ruben.pgn');
    });

    test('opens board Explorer requests as separate Explorer tabs', () {
      final tabs = DesktopTabsNotifier();

      final first = tabs.open(
        TabKind.openingExplorer,
        title: 'Esipenko Explorer',
        reuseExisting: false,
      );
      final second = tabs.open(
        TabKind.openingExplorer,
        title: 'Board Explorer',
        reuseExisting: false,
      );

      expect(first, isNot(second));
      expect(tabs.state.activeId, second);
      expect(
        tabs.state.tabs.where((t) => t.kind == TabKind.openingExplorer),
        hasLength(2),
      );
      expect(tabs.state.active?.title, 'Board Explorer');
    });
    test(
      'container helper reuses an existing local database workspace tab',
      () {
        final container = ProviderContainer();
        addTearDown(container.dispose);

        final first = openDatabaseWorkspaceTabForContainer(
          container,
          const DatabaseWorkspaceArgs.local(
            localPath: '/tmp/repertoire.pgn',
            title: 'repertoire.pgn',
          ),
        );
        final second = openDatabaseWorkspaceTabForContainer(
          container,
          const DatabaseWorkspaceArgs.local(
            localPath: '/tmp/repertoire.pgn',
            title: 'repertoire.pgn',
          ),
        );

        final tabs = container.read(desktopTabsProvider);
        expect(second, first);
        expect(tabs.activeId, first);
        expect(
          tabs.tabs.where((tab) => tab.kind == TabKind.databaseWorkspace),
          hasLength(1),
        );
        expect(
          container
              .read(databaseWorkspaceArgsByTabIdProvider)[first]
              ?.localPath,
          '/tmp/repertoire.pgn',
        );
      },
    );
  });
}
