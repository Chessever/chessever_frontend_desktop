@TestOn('browser')
library;

import 'dart:ui' show Size;

import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:web/web.dart' as web;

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

  Future<void> play(String tab, int ply, {bool flip = false}) async {
    final args = container.read(boardTabGameArgsByTabIdProvider)[tab]!;
    final chess = ChessGame.fromPgn(args.gameId!, args.pgn);
    container.read(boardPaneSessionByTabIdProvider.notifier).state = {
      tab: BoardPaneSession(
        game: chess,
        pointer: [if (ply > 0) ply - 1],
        pgnHeaders: {},
        flipped: flip,
        loadedFrom: null,
        lastAppliedPgn: null,
        lastAppliedGameId: args.gameId,
        lastAppliedInitialFenKey: null,
        dirtySinceLoad: false,
        hasUnseenMoves: false,
        undoStack: [],
      ),
    };
    await flush();
  }

  test('opening a game is one entry, and Back leaves the board', () async {
    history.replaceState(null, '', '/events?filter=all');
    await WebUrlSync.start(container, viewport: () => const Size(1400, 900));
    const source = '/events?filter=all';
    final tab = await showGame('QsVhf4yB');
    // Earlier tests may leave Forward entries; the push above cut them.
    final opened = history.length;
    // The board places the game at its first position: same entry.
    await play(tab, 0);
    expect(path(), '/games/QsVhf4yB?ply=0');
    expect(history.length, opened);
    await traverse(() => history.back());
    expect(path(), source);
    await traverse(() => history.forward());
    expect(path(), '/games/QsVhf4yB?ply=0');
    // A move after that is a position of its own on wide layouts.
    await play(tab, 1);
    expect(path(), '/games/QsVhf4yB?ply=1');
    await traverse(() => history.back());
    expect(path(), '/games/QsVhf4yB?ply=0');
    await traverse(() => history.back());
    expect(path(), source);
  });
}
