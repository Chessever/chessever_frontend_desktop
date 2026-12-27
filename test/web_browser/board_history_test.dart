@TestOn('browser')
library;

import 'dart:ui' show Size;

import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:web/web.dart' as web;

import 'package:chessever/desktop/rankings/rankings_location.dart';
import 'package:chessever/desktop/state/active_board_game.dart';
import 'package:chessever/desktop/state/board_pane_session.dart';
import 'package:chessever/screens/chessboard/analysis/chess_game.dart';
import 'package:chessever/desktop/state/desktop_tabs.dart';
import 'package:chessever/web/web_url_sync.dart';

// Its own page: Chrome keeps 50 session-history entries, and the event
// suite already uses most of them.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late ProviderContainer container;
  final history = web.window.history;
  String path() => web.window.location.pathname + web.window.location.search;
  Future<void> flush() => Future<void>.delayed(Duration.zero);

  setUp(() {
    final initialUrl = web.window.location.href;
    final initialState = history.state;
    final base = web.document.createElement('base') as web.HTMLBaseElement;
    base.href = Uri.parse(initialUrl).resolve('/').toString();
    web.document.head!.prepend(base);
    container = ProviderContainer();
    addTearDown(() {
      WebUrlSync.stop();
      container.dispose();
      base.remove();
      history.replaceState(initialState, '', initialUrl);
    });
  });

  Future<void> traverse(void Function() navigate) async {
    final pop = web.window.onPopState.first;
    navigate();
    await pop.timeout(const Duration(seconds: 4));
    await flush();
  }

  Future<String> showGame(String gameId, {String? tab}) async {
    final id =
        tab ?? container.read(desktopTabsProvider.notifier).open(TabKind.board);
    container.read(boardTabGameArgsByTabIdProvider.notifier).state = {
      id: BoardTabGameArgs(
        gameId: gameId,
        pgn: '1. e4 e5 2. Nf3 *',
        label: gameId,
        whiteName: 'White',
        blackName: 'Black',
      ),
    };
    await flush();
    expect(path(), '/games/$gameId');
    return id;
  }

  Future<void> play(String tab, List<int> pointer, {bool flip = false}) async {
    final args = container.read(boardTabGameArgsByTabIdProvider)[tab];
    final chess = ChessGame.fromPgn(
      args?.gameId ?? 'analysis',
      args?.pgn ?? '1. e4 e5 (1... c5 2. Nf3) 2. Nf3 *',
    );
    container.read(boardPaneSessionByTabIdProvider.notifier).state = {
      tab: BoardPaneSession(
        game: chess,
        pointer: pointer,
        pgnHeaders: {},
        flipped: flip,
        loadedFrom: null,
        lastAppliedPgn: null,
        lastAppliedGameId: args?.gameId,
        lastAppliedInitialFenKey: null,
        dirtySinceLoad: false,
        hasUnseenMoves: false,
        undoStack: [],
      ),
    };
    await flush();
  }

  for (final size in [const Size(390, 844), const Size(1440, 900)]) {
    test('country Games entry and board restore both ways at $size', () async {
      const pages = [
        '/chess-players/country/england/games',
        '/chess-players/country/scotland?list=rapid&scope=all',
        '/chess-players/country/scotland/news?page=2',
        '/chess-players/country/scotland/games',
      ];
      history.replaceState(null, '', pages.first);
      await WebUrlSync.start(container, viewport: () => size);
      final rankings = container.read(desktopTabsProvider).activeId!;
      void check(String page) {
        expect(path(), page);
        expect(
          container.read(desktopTabsProvider).active?.kind,
          TabKind.rankings,
        );
        expect(container.read(desktopTabsProvider).activeId, rankings);
        expect(
          container.read(rankingsLocationByTabProvider)[rankings],
          parseRankingsLocation(Uri.parse(page)),
        );
      }

      check(pages.first);
      for (final page in pages.skip(1)) {
        setRankingsLocation(
          container,
          rankings,
          parseRankingsLocation(Uri.parse(page))!,
        );
        await flush();
        check(page);
      }
      // A Countrymen card changes the active rankings tab into the board.
      container
          .read(desktopTabsProvider.notifier)
          .navigateActive(TabKind.board);
      await showGame('UKMTO5qg', tab: rankings);
      for (final page in pages.reversed) {
        await traverse(() => history.back());
        check(page);
      }
      for (final page in pages.skip(1)) {
        await traverse(() => history.forward());
        check(page);
      }
      await traverse(() => history.forward());
      expect(path(), '/games/UKMTO5qg');
      expect(container.read(desktopTabsProvider).active?.kind, TabKind.board);
      expect(
        container.read(boardTabGameArgsByTabIdProvider)[rankings]?.gameId,
        'UKMTO5qg',
      );
    });
  }

  test(
    'moves, flips, variations, and scratch analysis never pollute browser history',
    () async {
      history.replaceState(null, '', '/events?filter=all');
      await WebUrlSync.start(container, viewport: () => const Size(1400, 900));
      const source = '/events?filter=all';
      final tab = await showGame('QsVhf4yB');
      final opened = history.length;

      // Stepping mainline moves, flipping, and variations stay at /games/<id>.
      await play(tab, const []);
      await play(tab, const [0], flip: true);
      await play(tab, const [1]);
      await play(tab, const [0, 0, 0]);
      expect(path(), '/games/QsVhf4yB');
      expect(history.length, opened);

      // One Back leaves the board straight back to Events.
      await traverse(() => history.back());
      expect(path(), source);
      await traverse(() => history.forward());
      expect(path(), '/games/QsVhf4yB');

      // Opening another game in the same tab pushes one new history entry.
      await showGame('UKMTO5qg', tab: tab);
      await play(tab, const [0]);
      expect(path(), '/games/UKMTO5qg');
      expect(history.length, opened + 1);

      await traverse(() => history.back());
      expect(path(), '/games/QsVhf4yB');
      await traverse(() => history.back());
      expect(path(), source);

      // Scratch /analysis moves and flips stay on one /analysis entry.
      final scratch = container
          .read(desktopTabsProvider.notifier)
          .open(TabKind.board, reuseExisting: false);
      await flush();
      expect(path(), '/analysis');
      final scratchLength = history.length;
      await play(scratch, const [0], flip: true);
      await play(scratch, const [1]);
      expect(path(), '/analysis');
      expect(history.length, scratchLength);
      await traverse(() => history.back());
      expect(path(), source);
    },
  );
}
