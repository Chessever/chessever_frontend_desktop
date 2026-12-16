import 'package:chessever/desktop/events/desktop_events.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:chessever/desktop/state/board_pane_session.dart';
import 'package:chessever/desktop/state/desktop_web_board_position.dart';

import 'package:chessever/screens/chessboard/analysis/chess_game.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/auth/desktop_access_context.dart';
import 'package:chessever/desktop/reports/report_game_type.dart';
import 'package:chessever/desktop/reports/reports_providers.dart';
import 'package:chessever/desktop/services/desktop_attachment_location.dart';
import 'package:chessever/desktop/services/desktop_deep_link_router.dart';
import 'package:chessever/desktop/services/desktop_web_location.dart';
import 'package:chessever/desktop/services/desktop_web_navigation.dart';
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

  test('Reports history restores or clears both type and day', () async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    const shared = '/app/reports/brilliant?date=2026-10-20';
    await openDesktopWebLocation(Uri.parse(shared), container);
    final filtered = captureDesktopWebPage(container);
    container.read(reportsGameTypeProvider.notifier).state = null;
    container.read(reportsDateProvider.notifier).state = null;
    final all = captureDesktopWebPage(container);

    filtered();
    expect(container.read(reportsGameTypeProvider), ReportGameType.brilliant);
    expect(container.read(reportsDateProvider), DateTime.utc(2026, 10, 20));
    expect(container.read(desktopWebLocationProvider), shared);
    all();
    expect(container.read(reportsGameTypeProvider), isNull);
    expect(container.read(reportsDateProvider), isNull);
    expect(container.read(desktopWebLocationProvider), '/app/reports');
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

  test(
    'Miniatures web addresses land on Home, never a Miniatures tab',
    () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      for (final path in [
        '/app/miniatures',
        '/app/miniatures/games?date=2026-10-10',
        '/app/miniatures/players',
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

  test('board cursor and orientation use the public game query format', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final id = container.read(desktopTabsProvider.notifier).open(TabKind.board);
    container.read(boardTabGameArgsByTabIdProvider.notifier).state = {
      id: game('EjfscMGB-1ct01mo'),
    };
    final chess = ChessGame.fromPgn('EjfscMGB-1ct01mo', '1. e4 e5 2. Nf3 *');
    container.read(boardPaneSessionByTabIdProvider.notifier).state = {
      id: BoardPaneSession(
        game: chess,
        pointer: [0],
        pgnHeaders: {},
        flipped: true,
        loadedFrom: null,
        lastAppliedPgn: null,
        lastAppliedGameId: 'EjfscMGB-1ct01mo',
        lastAppliedInitialFenKey: null,
        dirtySinceLoad: false,
        hasUnseenMoves: false,
        undoStack: [],
      ),
    };
    expect(
      container.read(desktopWebLocationProvider),
      '/games/EjfscMGB-1ct01mo?ply=1&flip=1',
    );
    final back = captureDesktopWebPage(container);
    back();
    expect(
      container.read(desktopWebBoardPositionByTabIdProvider)[id]?.fen,
      chess.mainline.first.fen,
    );
  });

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
}
