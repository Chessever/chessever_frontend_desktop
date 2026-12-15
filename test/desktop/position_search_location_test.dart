import 'package:chessever/desktop/auth/web_account.dart';
import 'package:chessever/desktop/panes/board_pane.dart'
    show boardPointerForInitialFenForTesting;
import 'package:chessever/desktop/position_search/position_search_location.dart';
import 'package:chessever/desktop/services/desktop_deep_link_router.dart';
import 'package:chessever/desktop/services/desktop_web_location.dart';
import 'package:chessever/desktop/services/desktop_web_navigation.dart';
import 'package:chessever/desktop/services/public_website_api.dart';
import 'package:chessever/desktop/site_pages/site_page_state.dart';
import 'package:chessever/desktop/state/active_board_game.dart';
import 'package:chessever/desktop/state/desktop_tabs.dart';
import 'package:chessever/screens/chessboard/analysis/chess_game.dart';
import 'package:chessever/web/web_mount.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

const _board = '3r2k1/pb3ppp/1p2p1n1/1Pp1P1q1/8/P1Q1PPP1/1B1RB2P/6K1';
const _example = '$_board w - - 0 1';
const _e4 = 'rnbqkbnr/pppppppp/8/8/4P3/8/PPPP1PPP/RNBQKBNR b KQkq e3 0 1';

ProviderContainer _visitor() {
  final container = ProviderContainer(
    overrides: [webVisitorProvider.overrideWithValue(true)],
  );
  addTearDown(container.dispose);
  return container;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('the search API avoids the image loader on each app mount', () {
    for (final host in [
      'https://app.chessever.com',
      'https://chessever.com/webapp',
      'https://chessever.com',
    ]) {
      final address = publicWebsiteApi(
        '/api/games/search',
        document: Uri.parse('$host/'),
      ).replace(queryParameters: {'fen': _e4, 'page': '1'});
      expect(address.origin, Uri.parse(host).origin);
      expect(
        address.path,
        '${Uri.parse(host).path}/_rankings/api/games/search',
      );
      expect(address.queryParameters, {'fen': _e4, 'page': '1'});
    }
  });

  test('a four-field search gets counters and preserves position identity', () {
    expect(normalizeSearchFen('  $_board   w\t-  - '), _example);
    expect(normalizeSearchFen('$_board w - - 12 35'), '$_board w - - 12 35');
    expect(normalizeSearchFen(_e4), _e4);
    expect(positionSearchUri('$_board w - -'), positionSearchUri(_example));
  });

  test('a shared position after d4 reaches the first move with either FEN', () {
    const first = 'rnbqkbnr/pppppppp/8/8/3P4/8/PPP1PPPP/RNBQKBNR b KQkq d3 0 1';
    final game = ChessGame.fromPgn('test', '1. d4 Nf6 2. c4 e6 *');
    for (final fen in [first, first.replaceFirst(' d3 ', ' - ')]) {
      final link = positionSearchDestination('/games/example', fen);
      final seek = parseDesktopGameDeepLink(link)!.fen;
      expect(seek, fen);
      expect(boardPointerForInitialFenForTesting(game, seek), [0]);
    }
  });

  test(
    'a legal en passant capture distinguishes otherwise identical boards',
    () {
      final game = ChessGame.fromPgn('test', '1. e4 a6 2. e5 d5 *');
      final legal = game.mainline.last.fen;
      expect(legal, contains(' d6 '));
      expect(boardPointerForInitialFenForTesting(game, legal), [3]);
      expect(
        boardPointerForInitialFenForTesting(
          game,
          legal.replaceFirst(' d6 ', ' - '),
        ),
        isNull,
      );
      final noCapture = ChessGame.fromPgn(
        'test',
        '[SetUp "1"]\n[FEN "${legal.replaceFirst(" d6 ", " - ")}"]\n\n*',
      );
      expect(boardPointerForInitialFenForTesting(noCapture, legal), isNull);
    },
  );

  test('invalid and variant setups never become board links', () {
    for (final raw in [
      '',
      _board,
      '$_board w - - 0',
      '$_example extra',
      '$_board x - -',
      '$_board w - e3',
      '$_board b - e6',
      '$_board w - z1',
      '$_board w A -',
      '$_board w - - -1 1',
      '$_board w - - 0 0',
      '$_board w - - 0 1.2',
      '$_board w - - 1+2 1',
      '$_board w - - 12345 7',
      '8/8/8/8/8/8/8/8 w - -',
      '8/8/8/8/8/2k5/8/2K4 w - -',
      '8/8/8/8/8/2k5/8/2K23 w - -',
      '8/8/8/8/8/2k5/8/2K5[P] w - -',
      '8/8/8/8/8/2k5/8/2K5 w - - 0 1 1+1',
      '$_example${' ' * 256}',
    ]) {
      expect(normalizeSearchFen(raw), isNull, reason: raw);
      expect(
        () => positionSearchDestination('/analysis', raw),
        throwsArgumentError,
      );
    }
  });

  test(
    'referral follows the website and result links preserve the search position',
    () {
      const referral = '  Coach_1-ABC! ';
      expect(positionSearchUri(_example, referral: referral).queryParameters, {
        'fen': _example,
        'referral': 'coach_1-abc',
      });
      for (final invalid in ['', '!@#', 'x' * 49]) {
        expect(
          positionSearchUri(_example, referral: invalid).queryParameters.keys,
          ['fen'],
        );
      }
      const id = 'EjfscMGB-1ct01mo';
      for (final path in ['/analysis', '/games/$id']) {
        final url = positionSearchDestination(path, _e4, referral: referral);
        expect(url.origin, 'https://chessever.com');
        expect(url.path, path);
        expect(url.queryParameters, {'fen': _e4, 'af_sub1': 'coach_1-abc'});
        if (path != '/analysis') {
          final link = parseDesktopGameDeepLink(url)!;
          expect(link.id, id);
          expect(link.fen, _e4);
          expect(link.fromGamebase, isFalse);
        }
      }
      expect(isPositionSearchGameId('event:board_1'), isTrue);
      for (final value in [
        '',
        'search',
        'a/b',
        'a?x=1',
        '..',
        'xx#',
        'x' * 129,
      ]) {
        expect(isPositionSearchGameId(value), isFalse);
        expect(
          () => positionSearchDestination('/games/$value', _e4),
          throwsArgumentError,
        );
      }
      expect(
        () => positionSearchDestination('//another.example', _e4),
        throwsArgumentError,
      );
    },
  );

  test(
    'a shared link reaches one position tab on both browser mounts and OS delivery',
    () async {
      final container = _visitor();
      final location = positionSearchUri(_example, referral: 'player-1');
      final mounted = webOwnUrl(
        Uri.https('chessever.com'),
        location.toString(),
        '/webapp/',
      );
      expect(desktopWebListKind(location), TabKind.sitePage);
      expect(await openDesktopAttachment(mounted, container), isTrue);
      final tab = container.read(desktopTabsProvider).active!;
      expect(tab.kind, TabKind.sitePage);
      expect(tab.title, 'Position search');
      for (final uri in [
        webAppUri(mounted, '/webapp/'),
        Uri.https('app.chessever.com', '/games/search', {
          'fen': '$_board w - -',
          'referral': 'Player-1',
          'other': 'ignored',
        }),
      ]) {
        expect(await openDesktopWebLocation(uri, container), isTrue);
        expect(container.read(desktopTabsProvider).activeId, tab.id);
        expect(container.read(desktopWebLocationProvider), location.toString());
      }
    },
  );

  test(
    'empty and malformed FENs remain editable and never open Live',
    () async {
      final container = _visitor();
      for (final raw in ['', 'broken', 'x' * 1000]) {
        final uri = Uri(path: '/games/search', queryParameters: {'fen': raw});
        expect(await openDesktopWebLocation(uri, container), isTrue);
        expect(
          container.read(desktopTabsProvider).active?.kind,
          TabKind.sitePage,
        );
        final location = Uri.parse(container.read(desktopWebLocationProvider));
        final editable = location.queryParameters['fen']!;
        expect(editable, raw.length > 257 ? raw.substring(0, 257) : raw);
        expect(normalizeSearchFen(editable), isNull);
        expect(isPositionSearchLocation(location), isTrue);
      }
    },
  );

  test(
    'two searches and analysis restore distinct Back and Forward entries',
    () async {
      final container = _visitor();
      final first = positionSearchUri(_example, referral: 'anna');
      final second = positionSearchUri(_e4);
      await openDesktopWebLocation(first, container);
      final searchId = container.read(desktopTabsProvider).activeId!;
      final restoreFirst = captureDesktopWebPage(container);
      await openDesktopWebLocation(second, container);
      expect(container.read(desktopTabsProvider).activeId, searchId);
      final restoreSecond = captureDesktopWebPage(container);
      expect(
        await openDesktopAttachment(
          positionSearchDestination('/analysis', _e4),
          container,
        ),
        isTrue,
      );
      final board = container.read(desktopTabsProvider).active!;
      expect(board.kind, TabKind.board);
      expect(
        container.read(boardTabGameArgsByTabIdProvider)[board.id]?.initialFen,
        _e4,
      );
      restoreSecond();
      expect(container.read(desktopWebLocationProvider), second.toString());
      restoreFirst();
      expect(container.read(desktopWebLocationProvider), first.toString());
      restoreSecond();
      expect(container.read(desktopWebLocationProvider), second.toString());
      expect(container.read(desktopTabsProvider).activeId, searchId);
      container.read(desktopTabsProvider.notifier).close(searchId);
      await openDesktopWebLocation(first, container);
      expect(container.read(desktopTabsProvider).activeId, isNot(searchId));
      expect(container.read(desktopWebLocationProvider), first.toString());
    },
  );

  test(
    'position searches coexist with the website and Smart Games tabs',
    () async {
      final container = _visitor();
      Future<String> go(String path) async {
        expect(
          await openDesktopWebLocation(Uri.parse(path), container),
          isTrue,
        );
        return container.read(desktopTabsProvider).activeId!;
      }

      final about = await go('/about');
      final smart = await go('/games/search');
      expect(
        container.read(desktopTabsProvider).active?.kind,
        TabKind.smartGames,
      );
      expect(await go('/games/search?collection=gm'), smart);
      final search = await go(positionSearchUri(_example).toString());
      expect(search, isNot(about));
      expect(search, isNot(smart));
      expect(await go('/about'), about);
      expect(await go(positionSearchUri(_e4).toString()), search);
      expect(await go('/games/search?collection=favorites'), smart);
      expect(
        container.read(desktopWebLocationProvider),
        '/games/search?collection=favorites',
      );
      await go('/games/search?collection=miniatures');
      expect(
        container.read(desktopTabsProvider).active?.kind,
        TabKind.tournaments,
      );
      expect(
        container.read(desktopSitePageLocationByTabIdProvider)[search],
        positionSearchUri(_e4),
      );
      expect(
        container.read(desktopSitePageLocationByTabIdProvider)[about]?.path,
        '/about',
      );
    },
  );
}
