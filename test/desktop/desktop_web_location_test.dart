import 'package:chessever/desktop/events/desktop_events.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:chessever/desktop/state/board_pane_session.dart';
import 'package:chessever/desktop/state/desktop_web_board_position.dart';

import 'package:chessever/screens/chessboard/analysis/chess_game.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/auth/desktop_access_context.dart';
import 'package:chessever/desktop/reports/reports_providers.dart';
import 'package:chessever/desktop/reports/reports_query.dart';
import 'package:chessever/desktop/services/desktop_attachment_location.dart';
import 'package:chessever/desktop/services/desktop_deep_link_router.dart';
import 'package:chessever/desktop/services/desktop_web_location.dart';
import 'package:chessever/desktop/services/desktop_web_navigation.dart';
import 'package:chessever/desktop/shell/phone_web_home.dart'
    show PhoneHomePage, phoneHomePageProvider;
import 'package:chessever/providers/group_event_category.dart';
import 'package:chessever/desktop/state/active_board_game.dart';
import 'package:chessever/desktop/state/active_player.dart';
import 'package:chessever/desktop/state/active_tournament.dart';
import 'package:chessever/desktop/state/community_likes_providers.dart';
import 'package:chessever/desktop/state/desktop_tabs.dart';
import 'package:chessever/desktop/widgets/collections/collection_actions.dart';

BoardTabGameArgs game(String id) => BoardTabGameArgs(
  gameId: id,
  pgn: '1. e4 e5 *',
  label: id,
  whiteName: 'White',
  blackName: 'Black',
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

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
          '/app/settings/board': TabKind.boardSettings,
          '/app/settings/engine': TabKind.settings,
          '/broadcast/settings': TabKind.settings,
          '/broadcast/settings?section=board': TabKind.boardSettings,
          '/settings': TabKind.settings,
          '/settings?section=board': TabKind.boardSettings,
          '/broadcast/hubs': TabKind.events,
          '/games/search': TabKind.smartGames,
          '/analysis?editor=1': TabKind.boardEditor,
          '/analysis?explorer=1': TabKind.openingExplorer,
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

  test('News uses the public path and old app links still open', () {
    expect(desktopWebBasePath(TabKind.news), '/news');
    expect(desktopWebBasePath(TabKind.reports), '/app/reports');
    for (final path in ['/app/news', '/news']) {
      expect(desktopWebListKind(Uri.parse(path)), TabKind.news);
    }
    for (final path in ['/app/reports', '/reports']) {
      expect(desktopWebListKind(Uri.parse(path)), TabKind.reports);
    }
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
    'same workspace can go from collection to game and return to its collection',
    () {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final tabs = container.read(desktopTabsProvider.notifier);
      final id = tabs.open(TabKind.collectionWorkspace);
      container.read(collectionWorkspaceArgsByTabIdProvider.notifier).state = {
        id: const CollectionWorkspaceArgs(
          slug: 'classic-games',
          title: 'Classics',
        ),
      };
      final collection = captureDesktopWebPage(container);
      tabs.navigateActive(TabKind.board);
      container.read(boardTabGameArgsByTabIdProvider.notifier).state = {
        id: game('UKMTO5qg'),
      };
      collection();
      expect(
        container.read(desktopTabsProvider).active?.kind,
        TabKind.collectionWorkspace,
      );
      expect(
        container.read(desktopWebLocationProvider),
        '/collections/classic-games',
      );
    },
  );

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

  test('Reports history restores or clears type, day and filters', () async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    const shared = '/app/reports/brilliant?date=2026-10-20';
    await openDesktopWebLocation(Uri.parse(shared), container);
    final filtered = captureDesktopWebPage(container);
    container.read(reportsQueryProvider.notifier).state = ReportsQuery(
      q: 'carlsen',
    );
    final all = captureDesktopWebPage(container);

    filtered();
    final restored = container.read(reportsQueryProvider);
    expect(restored.types, ['brilliant']);
    expect(restored.dateFrom, DateTime.utc(2026, 10, 20));
    expect(restored.dateTo, DateTime.utc(2026, 10, 20));
    expect(container.read(desktopWebLocationProvider), shared);
    all();
    expect(container.read(reportsQueryProvider), ReportsQuery(q: 'carlsen'));
    expect(
      container.read(desktopWebLocationProvider),
      '/app/reports/all?q=carlsen',
    );
  });

  test('Likes view/day are navigable state', () async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final tabs = container.read(desktopTabsProvider.notifier);
    tabs.open(TabKind.likes);
    container.read(communityLikesDayProvider.notifier).state = DateTime(
      2026,
      10,
      20,
    );
    container.read(communityLikesSectionProvider.notifier).state =
        CommunityLikesSection.players;
    expect(
      container.read(desktopWebLocationProvider),
      '/app/likes/week?date=2026-10-20&view=players',
    );
    final earlier = captureDesktopWebPage(container);
    container.read(communityLikesSectionProvider.notifier).state =
        CommunityLikesSection.games;
    earlier();
    expect(
      container.read(communityLikesSectionProvider),
      CommunityLikesSection.players,
    );
  });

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

  test('Discovery owns /discovery and Back restores the Home page', () async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    container.read(phoneHomePageProvider.notifier).state =
        PhoneHomePage.discovery;
    expect(
      await openDesktopWebLocation(Uri.parse('/discovery'), container),
      isTrue,
    );
    expect(
      container.read(desktopTabsProvider).active?.kind,
      TabKind.tournaments,
    );
    expect(container.read(desktopWebLocationProvider), '/discovery');
    final restore = captureDesktopWebPage(container);

    container.read(phoneHomePageProvider.notifier).state = PhoneHomePage.today;
    expect(container.read(desktopWebLocationProvider), '/');
    container.read(phoneHomePageProvider.notifier).state = PhoneHomePage.space;
    expect(container.read(desktopWebLocationProvider), '/');

    // A Home category filter keeps its own address on any page.
    container.read(phoneHomePageProvider.notifier).state =
        PhoneHomePage.discovery;
    container.read(selectedGroupCategoryProvider.notifier).state =
        GroupEventCategory.current;
    expect(container.read(desktopWebLocationProvider), '/?tab=current');

    container.read(phoneHomePageProvider.notifier).state = PhoneHomePage.today;
    container.read(selectedGroupCategoryProvider.notifier).state =
        GroupEventCategory.forYou;
    restore();
    expect(container.read(phoneHomePageProvider), PhoneHomePage.discovery);
    expect(container.read(desktopWebLocationProvider), '/discovery');
  });

  test('retired Miniatures addresses are replaced, others are kept', () {
    for (final path in [
      '/app/miniatures',
      '/app/miniatures/games?date=2026-10-10',
      '/miniatures',
      '/miniatures/about',
      '/miniatures/games',
      '/miniatures/players',
    ]) {
      expect(isRetiredWebLocation(Uri.parse(path)), isTrue, reason: path);
    }
    for (final path in [
      '/',
      '/discovery',
      '/games/search?collection=miniatures',
      '/app/likes',
      '/events/miniatures',
    ]) {
      expect(isRetiredWebLocation(Uri.parse(path)), isFalse, reason: path);
    }
  });

  test(
    'Miniatures web addresses land on Home, never a Miniatures tab',
    () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      for (final path in [
        '/app/miniatures',
        '/app/miniatures/games?date=2026-10-10',
        '/app/miniatures/players',
        '/miniatures/about',
        '/games/search?collection=miniatures',
      ]) {
        expect(
          await openDesktopWebLocation(Uri.parse(path), container),
          isTrue,
        );
        final active = container.read(desktopTabsProvider).active;
        expect(active?.kind, TabKind.tournaments, reason: path);
        expect(container.read(desktopWebLocationProvider), '/', reason: path);
      }
      expect(
        container
            .read(desktopTabsProvider)
            .tabs
            .where((tab) => tab.kind == TabKind.smartGames),
        isEmpty,
      );
    },
  );

  test(
    'manual help URL requests an overlay while preserving the active tab',
    () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final tabs = container.read(desktopTabsProvider.notifier);
      final board = tabs.open(TabKind.board);
      await openDesktopWebLocation(Uri.parse('/how-to-use'), container);
      expect(container.read(desktopHelpRequestedProvider), isTrue);
      expect(tabs.state.activeId, board);
      expect(tabs.state.tabs, hasLength(1));
    },
  );
  test('public player section suffixes keep the player identity', () {
    for (final section in PlayerProfileSection.values) {
      final link = parseDesktopIncomingLink(
        Uri.parse(
          'https://app.chessever.com/player/magnus-carlsen/1503014/${section.name}',
        ),
      );
      expect(link?.profileId, '1503014');
      expect(link?.profileSection, section);
    }
  });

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
    'board moves, flips, variations, and scratch analysis keep clean URLs',
    () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final tabs = container.read(desktopTabsProvider.notifier);
      final id = tabs.open(TabKind.board);
      expect(container.read(desktopWebLocationProvider), '/analysis');

      container.read(boardTabGameArgsByTabIdProvider.notifier).state = {
        id: game('EjfscMGB-1ct01mo'),
      };
      expect(
        container.read(desktopWebLocationProvider),
        '/games/EjfscMGB-1ct01mo',
      );

      final chess = ChessGame.fromPgn(
        'EjfscMGB-1ct01mo',
        '1. e4 e5 (1... c5 2. Nf3) 2. Nf3 *',
      );
      // Mainline move, flip, and variation move all keep the clean game URL.
      for (final pointer in [
        const <int>[],
        const <int>[0],
        const <int>[1],
        const <int>[0, 0, 0],
      ]) {
        container.read(boardPaneSessionByTabIdProvider.notifier).state = {
          id: BoardPaneSession(
            game: chess,
            pointer: pointer,
            pgnHeaders: const {},
            flipped: true,
            loadedFrom: null,
            lastAppliedPgn: null,
            lastAppliedGameId: 'EjfscMGB-1ct01mo',
            lastAppliedInitialFenKey: null,
            dirtySinceLoad: false,
            hasUnseenMoves: false,
            undoStack: const [],
          ),
        };
        expect(
          container.read(desktopWebLocationProvider),
          '/games/EjfscMGB-1ct01mo',
        );
      }

      // Switching to a scratch analysis board stays /analysis across moves/flips.
      final scratch = tabs.open(TabKind.board, reuseExisting: false);
      container
          .read(boardPaneSessionByTabIdProvider.notifier)
          .update(
            (sessions) => {
              ...sessions,
              scratch: BoardPaneSession(
                game: chess,
                pointer: const [0],
                pgnHeaders: const {},
                flipped: true,
                loadedFrom: null,
                lastAppliedPgn: null,
                lastAppliedGameId: null,
                lastAppliedInitialFenKey: null,
                dirtySinceLoad: true,
                hasUnseenMoves: false,
                undoStack: const [],
              ),
            },
          );
      expect(container.read(desktopWebLocationProvider), '/analysis');

      // Incoming links with ?ply= and ?flip= still seek on load.
      expect(
        await openDesktopWebLocation(
          Uri.parse('/analysis?ply=1&flip=1'),
          container,
        ),
        isTrue,
      );
      final activeId = container.read(desktopTabsProvider).activeId!;
      expect(
        container.read(desktopWebBoardPositionByTabIdProvider)[activeId]?.ply,
        1,
      );
      expect(
        container
            .read(desktopWebBoardPositionByTabIdProvider)[activeId]
            ?.flipped,
        isTrue,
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

  test('calendar detail links resolve to their published Events hub', () async {
    final client = MockClient((request) async {
      expect(request.url.path, '/api/events/resolve');
      expect(
        request.url.queryParameters['path'],
        '/calendar/european-team-championship/fide-54321',
      );
      return http.Response(
        '{"path":"/events/european-team-championship/about"}',
        200,
      );
    });
    final container = ProviderContainer(
      overrides: [
        desktopEventsReaderProvider.overrideWithValue(
          DesktopEventsReader(client),
        ),
      ],
    );
    addTearDown(container.dispose);
    final uri = Uri.parse('/calendar/european-team-championship/fide-54321');
    expect(await openDesktopWebLocation(uri, container), isTrue);
    expect(
      container.read(desktopTabsProvider).active?.kind,
      TabKind.eventDetail,
    );
    expect(
      container.read(desktopWebLocationProvider),
      '/events/european-team-championship/about',
    );
  });

  test('the Likes About surface has its own public URL', () async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    await openDesktopWebLocation(Uri.parse('/app/likes'), container);
    expect(
      container.read(communityLikesSectionProvider),
      CommunityLikesSection.about,
    );
    expect(container.read(desktopWebLocationProvider), '/app/likes');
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
    ProviderContainer opening({
      EventSection section = EventSection.games,
      String? round,
    }) {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final id =
          container
              .read(desktopTabsProvider.notifier)
              .navigateActive(TabKind.eventDetail, title: 'FIDE Cup')!;
      container.read(eventPreviewByTabProvider.notifier).state = {
        id: (
          card: const EventCardData.preview(
            slug: '',
            title: 'FIDE Freestyle Cup 2027',
            state: 'live',
          ),
          opening: (
            from: '/',
            groupId: 'group-1',
            tourHint: null,
            section: section,
            round: round,
          ),
          primaryTour: null,
        ),
      };
      return container;
    }

    test('has its address before the catalog answers', () {
      final cases = {
        (EventSection.games, null):
            '/broadcast/fide-freestyle-cup-2027/group-1',
        (EventSection.games, 'R2'):
            '/broadcast/fide-freestyle-cup-2027/group-1/round/R2',
        (EventSection.about, null):
            '/broadcast/fide-freestyle-cup-2027/group-1?tab=about',
        (EventSection.results, null):
            '/broadcast/fide-freestyle-cup-2027/group-1?tab=standings',
      };
      for (final MapEntry(key: (section, round), value: path)
          in cases.entries) {
        final container = opening(section: section, round: round);
        expect(container.read(desktopWebLocationProvider), path);
      }
    });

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
    test('the start of play replaces Players in the same event visit', () {
      expect(
        shouldReplaceWebHistoryEntry(
          previousKind: TabKind.eventDetail,
          nextKind: TabKind.eventDetail,
          previousPath: '/events/cup/players?tour=open&round=R1',
          nextPath: '/events/cup/standings?tour=open&round=R1',
          previousBoard: null,
          nextBoard: null,
        ),
        isTrue,
      );
    });

    test('another edition of an event gets its own Back step', () {
      bool replaces(String from, String to) => shouldReplaceWebHistoryEntry(
        previousKind: TabKind.eventDetail,
        nextKind: TabKind.eventDetail,
        previousPath: from,
        nextPath: to,
        previousBoard: null,
        nextBoard: null,
      );
      const event = '/events/open';
      expect(
        replaces('$event/games?edition=2025', '$event/games?edition=2024'),
        isFalse,
      );
      expect(replaces('$event/games?edition=2025', '$event/games'), isFalse);
      // The same page, naming its edition or changing its section.
      expect(
        replaces('$event/games', '$event/games?edition=2025&tour=a'),
        isTrue,
      );
      expect(
        replaces('$event/games?edition=2025', '$event/about?edition=2025'),
        isTrue,
      );
    });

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
}
