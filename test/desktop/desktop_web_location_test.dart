import 'package:chessever/desktop/services/friend_attribution.dart';
import 'package:chessever/desktop/events/desktop_events.dart';
import 'package:chessever/desktop/state/board_pane_session.dart';
import 'package:chessever/desktop/state/desktop_web_board_position.dart';

import 'package:chessever/screens/chessboard/analysis/chess_game.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/auth/desktop_access_context.dart';
import 'package:chessever/desktop/rankings/rankings_location.dart';
import 'package:chessever/desktop/services/desktop_attachment_location.dart';
import 'package:chessever/desktop/services/desktop_deep_link_router.dart';
import 'package:chessever/desktop/services/desktop_web_location.dart';
import 'package:chessever/desktop/services/desktop_web_navigation.dart';
import 'package:chessever/desktop/shell/phone_web_home.dart'
    show PhoneHomePage;
import 'package:chessever/desktop/state/active_board_game.dart';
import 'package:chessever/desktop/state/active_player.dart';
import 'package:chessever/desktop/state/active_tournament.dart';
import 'package:chessever/desktop/state/desktop_tabs.dart';
import 'package:chessever/desktop/models/player_workspace_models.dart';
import 'package:chessever/desktop/services/local_chess_database_repository.dart';
import 'package:chessever/desktop/services/player_workspace_repository.dart';
import 'package:chessever/desktop/state/desktop_page_title.dart';
import 'package:chessever/desktop/state/player_workspace.dart';
import 'package:chessever/desktop/state/prepare_location.dart';
import 'package:chessever/repository/gamebase/gamebase_repository.dart';
import 'package:chessever/repository/supabase/chess_player/chess_player_repository.dart';

BoardTabGameArgs game(String id) => BoardTabGameArgs(
  gameId: id,
  pgn: '1. e4 e5 *',
  label: id,
  whiteName: 'White',
  blackName: 'Black',
);

void main() {
  test(
    'shared rankings links preserve the frame fragment and Back changes pages',
    () {
      const lists = '/rankings/time-machine#players-1972-07';
      const game = '/rankings/game#higher-open-48213-6';
      expect(rankingsUri(playerPeakRankings('1972-07')).toString(), lists);
      for (final month in [null, '1971-06', '2000-00', '2024-13', '9999-01']) {
        expect(playerPeakRankings(month).anchor, isNull);
      }
      for (final path in [
        lists,
        game,
        '/rankings/time-machine#women-1991-07',
        '/rankings/time-machine#countries-1985-07',
        '/rankings/time-machine#players-2015-01-rapid',
        '/rankings/game#year-women-48213',
        '/rankings/game',
      ]) {
        final uri = Uri.parse(path);
        final location = parseRankingsLocation(uri)!;
        expect(rankingsUri(location).toString(), path);
        expect(rankingsFrameUri(location).fragment, uri.fragment);
        expect(
          rankingsFrameUri(location).path,
          '/rankings-history/${uri.pathSegments.last}.html',
        );
      }
      bool replace(String path) => shouldReplaceWebHistoryEntry(
        previousKind: TabKind.rankings,
        nextKind: TabKind.rankings,
        previousPath: lists,
        nextPath: path,
        previousBoard: null,
        nextBoard: null,
      );
      expect(replace('/rankings/time-machine#women-1991-07'), isTrue);
      expect(replace(game), isFalse);
    },
  );

  TestWidgetsFlutterBinding.ensureInitialized();
  test('referral identity comes only from a trusted invitation path', () {
    String? code(String url) => FriendAttribution.referralCode(Uri.parse(url));
    expect(code('https://chessever.com/r/Knight_23/?code=spoof'), 'knight_23');
    expect(code('https://chessever.com/r/2abcd234'), '2abcd234');
    const legacy = '0123456789abcdef0123456789abcdef';
    expect(code('https://chessever.com/r/$legacy'), legacy);
    for (final url in [
      'https://chessever.com/@knight_23',
      'https://chessever.com/r/knight_23/extra',
      'https://other.example/r/knight_23',
      'https://user@chessever.com/r/knight_23',
      'http://chessever.com/r/knight_23',
    ]) {
      expect(code(url), isNull);
    }
  });

  test('only Home uses the root URL', () {
    for (final kind in TabKind.values) {
      final path = desktopWebBasePath(kind);
      expect(path, startsWith('/'), reason: kind.name);
      expect(path == '/', kind == TabKind.tournaments, reason: kind.name);
      expect(Uri.parse(path).hasFragment, false, reason: kind.name);
    }
  });

  test('reserved list/tool URLs win over game and broadcast ids', () {
    for (final entry
        in {
          '/app/settings': TabKind.settings,
          '/referrals/year-end': TabKind.referralContest,
          '/app/referrals': TabKind.referrals,
          '/app/points': TabKind.points,
          '/app/settings/board': TabKind.boardSettings,
          '/app/settings/engine': TabKind.settings,
          '/broadcast/settings': TabKind.settings,
          '/broadcast/settings?section=board': TabKind.boardSettings,
          '/settings': TabKind.settings,
          '/settings?section=board': TabKind.boardSettings,
          '/broadcast/hubs': TabKind.events,
          '/games/search': TabKind.smartGames,
          '/analysis?editor=1': TabKind.boardEditor,
          '/analysis?explorer=1': TabKind.board,
          '/collections': TabKind.collections,
          '/databases': TabKind.library,
          '/how-to-use': TabKind.howToUse,
          '/app/inbox': TabKind.inbox,
        }.entries) {
      expect(desktopWebListKind(Uri.parse(entry.key)), entry.value);
    }
    expect(desktopWebListKind(Uri.parse('/games/EjfscMGB-1ct01mo')), null);
    expect(desktopWebListKind(Uri.parse('/collections/chess-classics')), null);
  });

  test('app and public hostnames parse to the same game and player', () {
    for (final host in ['chessever.com', 'app.chessever.com']) {
      final game = parseDesktopIncomingLink(
        Uri.parse('https://$host/games/EjfscMGB-1ct01mo'),
      );
      expect(game?.game?.id, 'EjfscMGB-1ct01mo');
      final player = parseDesktopIncomingLink(
        Uri.parse('https://$host/player/mikhail-tal/tal-mikhail-1936'),
      );
      expect(player?.profileId, 'tal-mikhail-1936');
    }
    expect(
      parseDesktopIncomingLink(
        Uri.parse('https://app.chessever.com.evil.test/games/abcd1234'),
      ),
      null,
    );
  });

  test('legacy listing URLs open the unified Events directory', () async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    for (final entry
        in {
          '/broadcast/hubs': '/events?filter=all',
          '/broadcasts': '/events?filter=all',
          '/calendar?mode=major&month=2001-11':
              '/events?filter=fide&status=past&month=2001-11',
          '/events?status=upcoming&month=2901-11':
              '/events?filter=all&status=upcoming&month=2901-11',
          '/calendar?date=2001-11-08':
              '/events?filter=fide&status=past&date=2001-11-08',
          '/calendar?date=2901-11-08':
              '/events?filter=fide&status=upcoming&date=2901-11-08',
          '/event': '/events?filter=all',
        }.entries) {
      expect(
        await openDesktopWebLocation(Uri.parse(entry.key), container),
        isTrue,
      );
      expect(container.read(desktopTabsProvider).active?.kind, TabKind.events);
      expect(
        container.read(desktopWebLocationProvider),
        entry.value,
        reason: entry.key,
      );
    }
    for (final entry
        in {
          '/broadcast': '/?tab=current',
          '/broadcast?tab=past': '/?tab=past',
          '/broadcast?tab=upcoming': '/?tab=upcoming',
          '/home?tab=for-you': '/',
          '/': '/',
        }.entries) {
      expect(
        await openDesktopWebLocation(Uri.parse(entry.key), container),
        isTrue,
      );
      expect(container.read(desktopWebLocationProvider), entry.value);
    }
    expect(
      await openDesktopWebLocation(Uri.parse('/?tab=current'), container),
      isTrue,
    );
    expect(
      container.read(desktopTabsProvider).active?.kind,
      TabKind.tournaments,
    );
    expect(container.read(desktopWebLocationProvider), '/?tab=current');
    expect(
      await openDesktopWebLocation(Uri.parse('/home?tab=upcoming'), container),
      isTrue,
    );
    expect(container.read(desktopWebLocationProvider), '/?tab=upcoming');
  });

  test('direct list URLs select their actual pane', () async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    for (final path in [
      '/collections',
      '/databases',
      '/favorites',
      '/rankings',

      '/app/profile',
      '/referrals/year-end',
      '/app/referrals',
      '/app/points',
      '/play',
      '/app/settings',
      '/app/settings/board',
    ]) {
      expect(
        await openDesktopWebLocation(
          Uri.parse('https://app.chessever.com$path'),
          container,
        ),
        true,
      );
      expect(
        container.read(desktopTabsProvider).active?.kind,
        desktopWebListKind(Uri.parse(path)),
      );
      expect(container.read(desktopWebLocationProvider), path);
    }
  });

  test('a game change in one tab restores the exact game on Back/Forward', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final tabs = container.read(desktopTabsProvider.notifier);
    final id = tabs.open(TabKind.board);
    final args = container.read(boardTabGameArgsByTabIdProvider.notifier);
    args.state = {id: game('EjfscMGB-1ct01mo')};
    final first = captureDesktopWebPage(container);
    args.state = {id: game('chess.com:189867634532')};
    expect(
      container.read(desktopWebLocationProvider),
      '/games/chess.com%3A189867634532',
    );
    args.state = {id: game('UKMTO5qg')};
    final second = captureDesktopWebPage(container);
    expect(container.read(desktopWebLocationProvider), '/games/UKMTO5qg');
    first();
    expect(
      container.read(desktopWebLocationProvider),
      '/games/EjfscMGB-1ct01mo',
    );
    second();
    expect(container.read(desktopWebLocationProvider), '/games/UKMTO5qg');
    expect(
      container
          .read(desktopTabsProvider)
          .tabs
          .where((tab) => tab.kind == TabKind.board),
      hasLength(1),
    );
  });

  test(
    'historical profiles retain their canonical identity instead of returning to root',
    () {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final id = container
          .read(desktopTabsProvider.notifier)
          .open(TabKind.playerProfile);
      container.read(playerProfileByTabIdProvider.notifier).state = {
        id: const PlayerProfileArgs(
          playerName: 'Tal, Mikhail',
          memorialRouteId: 'tal-mikhail-1936',
        ),
      };
      expect(
        container.read(desktopWebLocationProvider),
        '/player/mikhail-tal/tal-mikhail-1936',
      );
    },
  );

  test('Home addresses select their phone Home page', () {
    for (final entry
        in {
          '/discovery': PhoneHomePage.discovery,
          '/home/discovery': PhoneHomePage.discovery,
          '/app/home/discovery': PhoneHomePage.discovery,
          '/': PhoneHomePage.today,
          '/home': PhoneHomePage.today,
          '/app/home/today': PhoneHomePage.today,
          '/?tab=current': PhoneHomePage.today,
          '/events': null,
          '/discovery/extra': null,
        }.entries) {
      expect(
        desktopWebHomePage(Uri.parse(entry.key)),
        entry.value,
        reason: entry.key,
      );
    }
  });

  test(
    'player Games filters round-trip in history and stay off other sections',
    () async {
      final container = ProviderContainer(
        overrides: [
          chessPlayerRepositoryProvider.overrideWithValue(_Players()),
        ],
      );
      addTearDown(container.dispose);
      const path = '/player/magnus-carlsen/1503014';
      expect(
        await openDesktopWebLocation(
          Uri.parse(
            '$path/games?color=white&eco=b90&time=blitz&page=2&sort=date&q=private',
          ),
          container,
        ),
        isTrue,
      );
      final id = container.read(desktopTabsProvider).activeId!;
      final sections = container.read(
        playerProfileSectionByTabIdProvider.notifier,
      );
      expect(
        container.read(desktopWebLocationProvider),
        '$path/games?time=blitz&color=white&eco=B90',
      );
      final restore = captureDesktopWebPage(container);
      expect(
        await openDesktopWebLocation(
          Uri.parse('$path/games?color=red&result=all&eco=Z99&time=all'),
          container,
        ),
        isTrue,
      );
      expect(container.read(desktopWebLocationProvider), '$path/games');
      restore();
      expect(
        container.read(desktopWebLocationProvider),
        '$path/games?time=blitz&color=white&eco=B90',
      );
      sections.state = {id: PlayerProfileSection.overview};
      expect(container.read(desktopWebLocationProvider), '$path/overview');
    },
  );

  test(
    'analysis FEN and orientation round-trip without exposing a PGN',
    () async {
      const fen = '8/8/8/8/8/2k5/8/2K5 w - - 0 1';
      final container = ProviderContainer();
      addTearDown(container.dispose);
      expect(
        await openDesktopWebLocation(
          Uri(path: '/analysis', queryParameters: {'fen': fen, 'flip': '1'}),
          container,
        ),
        true,
      );
      final id = container.read(desktopTabsProvider).activeId!;
      expect(
        container.read(boardTabGameArgsByTabIdProvider)[id]?.initialFen,
        fen,
      );
      expect(
        container.read(desktopWebBoardPositionByTabIdProvider)[id]?.flipped,
        true,
      );
      expect(
        await openDesktopWebLocation(
          Uri.parse('/analysis?fen=broken'),
          container,
        ),
        false,
      );
    },
  );

  test(
    'captureDesktopWebPage preserves same-board session on return and drops stale session on switch',
    () {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final tabs = container.read(desktopTabsProvider.notifier);
      final boardId = tabs.open(TabKind.board);
      container.read(boardTabGameArgsByTabIdProvider.notifier).state = {
        boardId: game('GameA'),
      };
      // Captured before BoardPane writes a session (e.g., on initial open).
      final restoreUnsettledA = captureDesktopWebPage(container);

      final chessA = ChessGame.fromPgn('GameA', '1. e4 e5 2. Nf3 *');
      final sessionA = BoardPaneSession(
        game: chessA,
        pointer: const [1],
        pgnHeaders: const {},
        flipped: false,
        loadedFrom: null,
        lastAppliedPgn: null,
        lastAppliedGameId: 'GameA',
        lastAppliedInitialFenKey: null,
        dirtySinceLoad: false,
        hasUnseenMoves: false,
        undoStack: const [],
      );
      container.read(boardPaneSessionByTabIdProvider.notifier).state = {
        boardId: sessionA,
      };

      // Navigating to another tab and restoring GameA's entry keeps the live session.
      tabs.open(TabKind.collections);
      restoreUnsettledA();
      expect(
        container.read(boardPaneSessionByTabIdProvider)[boardId]?.pointer,
        const [1],
      );

      // Switching the same tab to GameB before GameB's session arrives must not
      // attach GameA's stale session to GameB.
      container.read(boardTabGameArgsByTabIdProvider.notifier).state = {
        boardId: game('GameB'),
      };
      final restoreUnsettledB = captureDesktopWebPage(container);
      // Back to GameA clears GameB's session (none captured for A) and restores A.
      restoreUnsettledA();
      expect(
        container.read(boardTabGameArgsByTabIdProvider)[boardId]?.gameId,
        'GameA',
      );
      expect(container.read(boardPaneSessionByTabIdProvider)[boardId], isNull);
      // Forward to GameB restores GameB without GameA's stale session.
      restoreUnsettledB();
      expect(
        container.read(boardTabGameArgsByTabIdProvider)[boardId]?.gameId,
        'GameB',
      );
      expect(container.read(boardPaneSessionByTabIdProvider)[boardId], isNull);
    },
  );

  test('a Gamebase board address reopens the Gamebase game on reload', () {
    const uuid = '3f1d2c4b-5a6e-4f70-8a9b-0c1d2e3f4a5b';
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final tabs = container.read(desktopTabsProvider.notifier);
    final gamebaseTab = tabs.open(TabKind.board);
    container.read(boardTabGameArgsByTabIdProvider.notifier).state = {
      gamebaseTab: BoardTabGameArgs(
        gameId: uuid,
        pgn: '1. e4 e5 *',
        label: 'A vs B',
        whiteName: 'A',
        blackName: 'B',
        accessContext: const DesktopAccessContext(
          feature: DesktopFeature.gamebase,
          action: DesktopAction.openContent,
          origin: DesktopDiscoveryOrigin.gamebase,
        ),
      ),
    };
    final location = container.read(desktopWebLocationProvider);
    expect(location, '/games/$uuid?src=gamebase');
    final link = parseDesktopGameDeepLink(
      Uri.parse('https://app.chessever.com$location'),
    );
    expect(link?.id, uuid);
    expect(link?.fromGamebase, isTrue);

    // A Gamebase row opened for free elsewhere (today's Likes) keeps the
    // plain address, so a reload never puts it behind the Gamebase gate.
    final likesTab = tabs.open(TabKind.board);
    container.read(boardTabGameArgsByTabIdProvider.notifier).state = {
      ...container.read(boardTabGameArgsByTabIdProvider),
      likesTab: BoardTabGameArgs(
        gameId: uuid,
        pgn: '1. e4 e5 *',
        label: 'A vs B',
        whiteName: 'A',
        blackName: 'B',
        accessContext: const DesktopAccessContext(
          feature: DesktopFeature.communityLikes,
          action: DesktopAction.openContent,
          origin: DesktopDiscoveryOrigin.communityLikes,
        ),
      ),
    };
    expect(container.read(desktopWebLocationProvider), '/games/$uuid');

    // A broadcast game keeps its plain address.
    final broadcastTab = tabs.open(TabKind.board);
    container.read(boardTabGameArgsByTabIdProvider.notifier).state = {
      ...container.read(boardTabGameArgsByTabIdProvider),
      broadcastTab: game('kSsnwYvi'),
    };
    expect(container.read(desktopWebLocationProvider), '/games/kSsnwYvi');
  });

  test(
    'Settings writes the phone link and opens from every older one',
    () async {
      expect(desktopWebBasePath(TabKind.settings), '/app/settings');
      expect(desktopWebBasePath(TabKind.boardSettings), '/app/settings/board');
      for (final (legacy, kind, canonical) in [
        ('/broadcast/settings', TabKind.settings, '/app/settings'),
        (
          '/broadcast/settings?section=board',
          TabKind.boardSettings,
          '/app/settings/board',
        ),
        ('/settings', TabKind.settings, '/app/settings'),
        ('/app/settings/notifications', TabKind.settings, '/app/settings'),
      ]) {
        final container = ProviderContainer();
        addTearDown(container.dispose);
        expect(
          await openDesktopWebLocation(
            Uri.parse('https://chessever.com$legacy'),
            container,
          ),
          isTrue,
          reason: legacy,
        );
        expect(
          container.read(desktopTabsProvider).active?.kind,
          kind,
          reason: legacy,
        );
        expect(
          container.read(desktopWebLocationProvider),
          canonical,
          reason: legacy,
        );
      }
    },
  );

  group('an event opened from Home', () {

    test('its provisional address is a link the phone and app both open', () {
      const path = '/broadcast/fide-freestyle-cup-2027/group-1/round/R2';
      final link = parseDesktopIncomingLink(
        Uri.parse('https://chessever.com$path?tab=about'),
      );
      expect(link?.target, DesktopIncomingLinkTarget.broadcast);
      expect(link!.broadcast?.id, 'group-1');
      expect(link.broadcast?.roundId, 'R2');
      expect(link.broadcast?.tabSegment, TournamentDetailSegment.about);
      expect(
        desktopAttachmentLocation(
          Uri.parse('https://chessever.com$path'),
        )?.website,
        isFalse,
      );
    });
  });

  group('shouldReplaceWebHistoryEntry', () {
    test('an edition picked over the unnamed current one is noticed', () {
      EventLocation at(String path) => parseEventLocation(Uri.parse(path))!;
      final current = at('/events/open/games');
      final older = at('/events/open/games?edition=2024');
      expect(opensAnotherEdition(current, older, shown: '2025'), isTrue);
      expect(opensAnotherEdition(current, older, shown: '2024'), isFalse);
      expect(opensAnotherEdition(current, older, shown: null), isFalse);
      expect(opensAnotherEdition(current, current, shown: '2025'), isFalse);
    });

    test(
      'replaces in-page tabs, filters, rounds, dates, and same-board updates',
      () {
        const boardA = (game: 'GameA', selection: null);
        const boardB = (game: 'GameB', selection: null);

        expect(
          shouldReplaceWebHistoryEntry(
            previousKind: TabKind.board,
            nextKind: TabKind.board,
            previousPath: '/games/GameA',
            nextPath: '/games/GameA',
            previousBoard: boardA,
            nextBoard: boardA,
          ),
          isTrue,
        );
        expect(
          shouldReplaceWebHistoryEntry(
            previousKind: TabKind.board,
            nextKind: TabKind.board,
            previousPath: '/games/GameA',
            nextPath: '/games/GameB',
            previousBoard: boardA,
            nextBoard: boardB,
          ),
          isFalse,
        );
        expect(
          shouldReplaceWebHistoryEntry(
            previousKind: TabKind.tournaments,
            nextKind: TabKind.tournaments,
            previousPath: '/',
            nextPath: '/?tab=current',
            previousBoard: null,
            nextBoard: null,
          ),
          isTrue,
        );
        expect(
          shouldReplaceWebHistoryEntry(
            previousKind: TabKind.events,
            nextKind: TabKind.events,
            previousPath: '/events?filter=all',
            nextPath: '/events?filter=fide&status=past&page=2',
            previousBoard: null,
            nextBoard: null,
          ),
          isTrue,
        );
        expect(
          shouldReplaceWebHistoryEntry(
            previousKind: TabKind.eventDetail,
            nextKind: TabKind.eventDetail,
            previousPath: '/events/cup/games',
            nextPath: '/events/cup/games?round=R2&tab=standings',
            previousBoard: null,
            nextBoard: null,
          ),
          isTrue,
        );
        expect(
          shouldReplaceWebHistoryEntry(
            previousKind: TabKind.eventDetail,
            nextKind: TabKind.eventDetail,
            previousPath: '/events/cup/games',
            nextPath: '/events/other-cup/games',
            previousBoard: null,
            nextBoard: null,
          ),
          isFalse,
        );
        expect(
          shouldReplaceWebHistoryEntry(
            previousKind: TabKind.tournamentDetail,
            nextKind: TabKind.tournamentDetail,
            previousPath: '/broadcast/cup/t1',
            nextPath: '/broadcast/cup/t1/round/r1?tab=standings',
            previousBoard: null,
            nextBoard: null,
          ),
          isTrue,
        );
        expect(
          shouldReplaceWebHistoryEntry(
            previousKind: TabKind.tournamentDetail,
            nextKind: TabKind.tournamentDetail,
            previousPath: '/broadcast/cup/t1',
            nextPath: '/broadcast/other/t2',
            previousBoard: null,
            nextBoard: null,
          ),
          isFalse,
        );
        expect(
          shouldReplaceWebHistoryEntry(
            previousKind: TabKind.playerProfile,
            nextKind: TabKind.playerProfile,
            previousPath: '/player/magnus-carlsen/1503014/overview',
            nextPath: '/player/magnus-carlsen/1503014/games',
            previousBoard: null,
            nextBoard: null,
          ),
          isTrue,
        );
        expect(
          shouldReplaceWebHistoryEntry(
            previousKind: TabKind.playerProfile,
            nextKind: TabKind.playerProfile,
            previousPath: '/player/magnus-carlsen/1503014/overview',
            nextPath: '/player/hikaru-nakamura/2016192/overview',
            previousBoard: null,
            nextBoard: null,
          ),
          isFalse,
        );
        expect(
          shouldReplaceWebHistoryEntry(
            previousKind: TabKind.rankings,
            nextKind: TabKind.rankings,
            previousPath: '/rankings',
            nextPath: '/rankings#federations',
            previousBoard: null,
            nextBoard: null,
          ),
          isTrue,
        );
        expect(
          shouldReplaceWebHistoryEntry(
            previousKind: TabKind.rankings,
            nextKind: TabKind.rankings,
            previousPath: '/chess-players/country/norway',
            nextPath: '/chess-players/country/norway?list=rapid&scope=all',
            previousBoard: null,
            nextBoard: null,
          ),
          isTrue,
        );
        expect(
          shouldReplaceWebHistoryEntry(
            previousKind: TabKind.rankings,
            nextKind: TabKind.rankings,
            previousPath: '/chess-players/country/norway',
            nextPath: '/chess-players/country/india',
            previousBoard: null,
            nextBoard: null,
          ),
          isFalse,
        );
        expect(
          shouldReplaceWebHistoryEntry(
            previousKind: TabKind.rankings,
            nextKind: TabKind.rankings,
            previousPath: '/rankings',
            nextPath: '/chess-players/country/norway',
            previousBoard: null,
            nextBoard: null,
          ),
          isFalse,
        );
        expect(
          shouldReplaceWebHistoryEntry(
            previousKind: TabKind.collectionWorkspace,
            nextKind: TabKind.collectionWorkspace,
            previousPath: '/collections/classics',
            nextPath: '/collections/classics?tab=players',
            previousBoard: null,
            nextBoard: null,
          ),
          isTrue,
        );
        expect(
          shouldReplaceWebHistoryEntry(
            previousKind: TabKind.collectionWorkspace,
            nextKind: TabKind.collectionWorkspace,
            previousPath: '/collections/classics',
            nextPath: '/collections/endgames',
            previousBoard: null,
            nextBoard: null,
          ),
          isFalse,
        );
        expect(
          shouldReplaceWebHistoryEntry(
            previousKind: TabKind.likes,
            nextKind: TabKind.likes,
            previousPath: '/app/likes/week',
            nextPath: '/app/likes/month?date=2026-10-20&view=players',
            previousBoard: null,
            nextBoard: null,
          ),
          isTrue,
        );
        expect(
          shouldReplaceWebHistoryEntry(
            previousKind: TabKind.reports,
            nextKind: TabKind.reports,
            previousPath: '/app/reports/brilliant?date=2026-10-20',
            nextPath: '/app/reports',
            previousBoard: null,
            nextBoard: null,
          ),
          isTrue,
        );
        expect(
          shouldReplaceWebHistoryEntry(
            previousKind: TabKind.databaseWorkspace,
            nextKind: TabKind.databaseWorkspace,
            previousPath: '/databases/twic?player=a',
            nextPath: '/databases/twic?player=a&from=1990',
            previousBoard: null,
            nextBoard: null,
          ),
          isTrue,
        );
        expect(
          shouldReplaceWebHistoryEntry(
            previousKind: TabKind.smartGames,
            nextKind: TabKind.smartGames,
            previousPath: '/games/search',
            nextPath: '/games/search?collection=gm',
            previousBoard: null,
            nextBoard: null,
          ),
          isTrue,
        );
        expect(
          shouldReplaceWebHistoryEntry(
            previousKind: TabKind.calendar,
            nextKind: TabKind.calendar,
            previousPath: '/calendar?mode=major&month=2026-12',
            nextPath: '/calendar?mode=all&month=2027-01',
            previousBoard: null,
            nextBoard: null,
          ),
          isTrue,
        );
        expect(
          shouldReplaceWebHistoryEntry(
            previousKind: TabKind.inbox,
            nextKind: TabKind.inbox,
            previousPath: '/app/inbox',
            nextPath: '/app/inbox/msg-1',
            previousBoard: null,
            nextBoard: null,
          ),
          isFalse,
        );
        expect(
          shouldReplaceWebHistoryEntry(
            previousKind: TabKind.inbox,
            nextKind: TabKind.inbox,
            previousPath: '/app/inbox/msg-1',
            nextPath: '/app/inbox/msg-2',
            previousBoard: null,
            nextBoard: null,
          ),
          isTrue,
        );
        expect(
          shouldReplaceWebHistoryEntry(
            previousKind: TabKind.news,
            nextKind: TabKind.news,
            previousPath: '/news',
            nextPath: '/news/41/story',
            previousBoard: null,
            nextBoard: null,
          ),
          isFalse,
        );
        expect(
          shouldReplaceWebHistoryEntry(
            previousKind: TabKind.news,
            nextKind: TabKind.news,
            previousPath: '/news/41',
            nextPath: '/news/41/story',
            previousBoard: null,
            nextBoard: null,
          ),
          isTrue,
        );
        expect(
          shouldReplaceWebHistoryEntry(
            previousKind: TabKind.sitePage,
            nextKind: TabKind.sitePage,
            previousPath:
                '/games/search?fen=8%2F8%2F8%2F8%2F8%2F8%2F8%2F8+w+-+-+0+1',
            nextPath:
                '/games/search?fen=rnbqkbnr%2Fpppppppp%2F8%2F8%2F4P3%2F8%2FPPPP1PPP%2FRNBQKBNR+b+KQkq+e3+0+1',
            previousBoard: null,
            nextBoard: null,
          ),
          isFalse,
        );
        expect(
          shouldReplaceWebHistoryEntry(
            previousKind: TabKind.sitePage,
            nextKind: TabKind.sitePage,
            previousPath: '/watch/creators',
            nextPath: '/watch/creators/language/french?gender=women',
            previousBoard: null,
            nextBoard: null,
          ),
          isTrue,
        );
        expect(
          shouldReplaceWebHistoryEntry(
            previousKind: TabKind.sitePage,
            nextKind: TabKind.sitePage,
            previousPath: '/premium?view=plans',
            nextPath: '/premium?interval=lifetime',
            previousBoard: null,
            nextBoard: null,
          ),
          isTrue,
        );
        expect(
          shouldReplaceWebHistoryEntry(
            previousKind: TabKind.sitePage,
            nextKind: TabKind.sitePage,
            previousPath: '/watch',
            nextPath: '/watch/some-event',
            previousBoard: null,
            nextBoard: null,
          ),
          isFalse,
        );
      },
    );
  });
  group('Prepare addresses', () {
    const vasif = PlayerWorkspacePlayer(
      id: 'local-secret-id',
      displayName: 'Round 5, weak in the Caro',
      createdAtMs: 2,
      fideId: '13402935',
      combinedPgnPath: '/Users/me/combined.pgn',
      combinedGameCount: 3,
      accounts: {
        PlayerWorkspaceSource.chessever: PlayerWorkspaceAccount(
          source: PlayerWorkspaceSource.chessever,
          username: 'Vasif Durarbayli',
          displayName: 'GM Vasif Durarbayli',
          pgnPath: '/Users/me/chessever.pgn',
          gameCount: 1,
        ),
        PlayerWorkspaceSource.lichess: PlayerWorkspaceAccount(
          source: PlayerWorkspaceSource.lichess,
          username: 'secret-handle',
          pgnPath: '/Users/me/one.pgn',
          gameCount: 1,
        ),
        PlayerWorkspaceSource.manual: PlayerWorkspaceAccount(
          source: PlayerWorkspaceSource.manual,
          username: 'stolen-prep.pgn',
          pgnPath: '/Users/me/stolen-prep.pgn',
          gameCount: 1,
        ),
      },
      additionalAccounts: [
        PlayerWorkspaceAccount(
          source: PlayerWorkspaceSource.lichess,
          username: 'second-handle',
          pgnPath: '/Users/me/two.pgn',
          gameCount: 1,
        ),
      ],
    );
    const private = PlayerWorkspacePlayer(
      id: 'private-id',
      displayName: 'Club rival',
      createdAtMs: 1,
    );

    ProviderContainer open({String? selected}) {
      final container = ProviderContainer(
        overrides: [
          playerWorkspaceProvider.overrideWith(
            (ref) => PlayerWorkspaceNotifier(
              workspaceRepository: _Roster(
                PlayerWorkspaceSnapshot(
                  players: const [vasif, private],
                  selectedPlayerId: selected,
                ),
              ),
              gamebaseRepository: ref.watch(gamebaseRepositoryProvider),
              localRepository: ref.watch(localChessDatabaseRepositoryProvider),
            ),
          ),
          chessPlayerRepositoryProvider.overrideWithValue(_Players()),
        ],
      );
      addTearDown(container.dispose);
      return container;
    }

    String address(ProviderContainer container) =>
        container.read(desktopWebLocationProvider);

    test('every state reopens from its own address', () async {
      const base = '/players/13402935-vasif-durarbayli';
      for (final path in [
        base,
        '$base?tab=accounts',
        '$base?tab=games',
        '$base?tab=games&source=lichess-2',
        '$base?tab=build-tree',
        '$base?source=lichess&range=1y&tc=blitz',
        '$base?range=30d',
      ]) {
        final container = open();
        expect(
          await openDesktopWebLocation(Uri.parse(path), container),
          isTrue,
        );
        expect(
          container.read(desktopTabsProvider).active?.kind,
          TabKind.players,
        );
        expect(address(container), path);
      }
    });

    test('names, handles, files and ids stay out of it', () async {
      for (final player in [vasif, private]) {
        for (final tab in PrepareTab.values) {
          for (final source in prepareSourceKeys(player).keys) {
            final uri = prepareUri(
              player,
              PrepareView(
                playerId: player.id,
                tab: tab,
                source: source,
                timeControl: 'my own label',
              ),
            );
            expect(
              uri.toString().toLowerCase(),
              isNot(
                matches('secret|second|stolen|caro|club|rival|private|label'),
              ),
            );
          }
        }
      }
      final container = open();
      final tabId = openPlayerWorkspaceTabFromContainer(container, private);
      await container.read(playerWorkspaceProvider.notifier).rosterReady;
      expect(container.read(desktopTabsProvider).activeId, tabId);
      expect(address(container), '/players/saved');
      expect(container.read(desktopPageTitleProvider), 'Prep');
    });

    test('a private address opens only the reader\'s own player', () async {
      final owner = open(selected: private.id);
      await openDesktopWebLocation(
        Uri.parse('/players/saved?tab=games'),
        owner,
      );
      expect(address(owner), '/players/saved?tab=games');
      final other = open(selected: vasif.id);
      await openDesktopWebLocation(Uri.parse('/players/saved'), other);
      expect(address(other), '/players');
    });

  });
}

class _Players extends Fake implements ChessPlayerRepository {
  @override
  Future<ChessPlayer?> getPlayerByFideId(int fideId) async =>
      ChessPlayer(fideid: fideId, name: 'Carlsen, Magnus');
}

class _Roster extends PlayerWorkspaceRepository {
  _Roster(this.snapshot);
  PlayerWorkspaceSnapshot snapshot;

  @override
  Future<PlayerWorkspaceSnapshot> loadSnapshot() async => snapshot;

  @override
  Future<void> saveSnapshot(PlayerWorkspaceSnapshot value) async =>
      snapshot = value;
}
