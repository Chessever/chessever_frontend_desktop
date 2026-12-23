@TestOn('browser')
library;

// test-bundle: alone (Chrome keeps 50 history entries per page, and this uses most)

import 'dart:ui' show Size;

import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:web/web.dart' as web;

import 'package:chessever/desktop/events/desktop_events.dart';
import 'package:chessever/desktop/reports/reports_providers.dart';
import 'package:chessever/desktop/reports/reports_query.dart';
import 'package:chessever/desktop/services/desktop_web_navigation.dart';
import 'package:chessever/desktop/state/active_tournament.dart';
import 'package:chessever/desktop/state/active_board_game.dart';
import 'package:chessever/desktop/state/active_player.dart';
import 'package:chessever/desktop/state/board_pane_session.dart';
import 'package:chessever/desktop/state/community_likes_providers.dart';
import 'package:chessever/desktop/widgets/collections/collection_actions.dart';
import 'package:chessever/screens/chessboard/analysis/chess_game.dart';
import 'package:chessever/desktop/state/desktop_tabs.dart';
import 'package:chessever/screens/group_event/model/tour_event_card_model.dart';
import 'package:chessever/web/auth_return_location.dart';
import 'package:chessever/web/web_url_sync.dart';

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

  Future<void> start(String path) async {
    history.replaceState(null, '', path);
    await WebUrlSync.start(container);
  }

  Future<void> traverse(void Function() navigate) async {
    final pop = web.window.onPopState.first;
    navigate();
    await pop.timeout(const Duration(seconds: 4));
    await flush();
  }

  Future<void> headerBack() => traverse(() {
    expect(WebUrlSync.goBackFromWorkspace(), isTrue);
  });

  Future<void> visit(String url) async {
    expect(await openDesktopWebLocation(Uri.parse(url), container), isTrue);
    await flush();
    expect(path(), url);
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

  test(
    'referral and points tabs preserve Settings in browser history',
    () async {
      await start('/app/settings');
      await visit('/app/referrals');
      await visit('/app/points');
      await traverse(() => history.back());
      expect(path(), '/app/referrals');
      await traverse(() => history.back());
      expect(path(), '/app/settings');
      await traverse(() => history.forward());
      expect(
        container.read(desktopTabsProvider).active?.kind,
        TabKind.referrals,
      );
    },
  );

  test(
    'game moves keep clean URLs and one Back returns to the calling round',
    () async {
      const directory = '/events?filter=fide&status=past&q=London';
      const event = '/events/cup/games?round=R7';
      history.replaceState(null, '', directory);
      await WebUrlSync.start(container, viewport: () => const Size(390, 664));
      await visit(event);
      final tab = await showGame('EjfscMGB-1ct01mo');
      await play(tab, 0);
      await play(tab, 1);
      await play(tab, 2, flip: true);
      const first = '/games/EjfscMGB-1ct01mo';
      expect(path(), first);
      await showGame('UKMTO5qg', tab: tab);
      await play(tab, 2);
      await play(tab, 1);
      const second = '/games/UKMTO5qg';
      expect(path(), second);
      await traverse(() => history.back());
      expect(path(), first);
      expect(
        container.read(boardTabGameArgsByTabIdProvider)[tab]?.gameId,
        'EjfscMGB-1ct01mo',
      );
      await traverse(() => history.back());
      expect(path(), event);
      await traverse(() => history.forward());
      expect(path(), first);
      await traverse(() => history.forward());
      expect(path(), second);
      // The in-app arrow leaves the whole board, including any swiped games.
      await headerBack();
      expect(path(), event);
      await headerBack();
      expect(path(), directory);
    },
  );

  test(
    'direct rating-list entry survives a player, game, and Home visit',
    () async {
      const ranking = '/chess-players/country/norway?list=rapid&scope=all';
      const player = '/player/magnus-carlsen/1503014/games';
      history.replaceState(null, '', ranking);
      await WebUrlSync.start(container, viewport: () => const Size(390, 664));
      expect(path(), ranking);
      final origin = container.read(desktopTabsProvider).activeId;
      // A row already carries the player's FIDE identity. Keep the test
      // independent of the live link resolver and use the row's action.
      final profile = openPlayerProfileFromContainer(
        container,
        const PlayerProfileArgs(playerName: 'Carlsen, Magnus', fideId: 1503014),
      );
      container.read(playerProfileSectionByTabIdProvider.notifier).state = {
        profile: PlayerProfileSection.games,
      };
      await flush();
      expect(path(), player);
      final tab = await showGame('UKMTO5qg');
      await play(tab, 1);
      await play(tab, 3, flip: true);
      expect(path(), '/games/UKMTO5qg');
      await headerBack();
      expect(path(), player);
      await headerBack();
      expect(path(), ranking);
      expect(container.read(desktopTabsProvider).activeId, origin);
      await traverse(() => history.forward());
      expect(path(), player);
      await traverse(() => history.forward());
      expect(path(), '/games/UKMTO5qg');
      await headerBack();
      await headerBack();
      container.read(desktopTabsProvider.notifier).showHome();
      await flush();
      expect(container.read(desktopTabsProvider).isHomeVisible, isTrue);
      await traverse(() => history.back());
      expect(path(), ranking);
      expect(container.read(desktopTabsProvider).activeId, origin);
    },
  );

  // One size: the page's 50 history entries have to last for the whole file.
  for (final size in [const Size(390, 664)]) {
    test(
      'country profile keeps its canonical slug across game and event Back at $size',
      () async {
        const ranking = '/chess-players/country/poland';
        const player = '/player/jose-garcia/42';
        history.replaceState(null, '', ranking);
        await WebUrlSync.start(container, viewport: () => size);
        final profile = openPlayerProfileFromContainer(
          container,
          const PlayerProfileArgs(
            playerName: 'García, José',
            fideId: 42,
            canonicalPath: player,
          ),
        );
        await flush();
        expect(path(), '$player/overview');
        container.read(playerProfileSectionByTabIdProvider.notifier).state = {
          profile: PlayerProfileSection.games,
        };
        await flush();
        expect(path(), '$player/games');
        final game = await showGame('UKMTO5qg');
        await play(game, 1);
        await headerBack();
        expect(path(), '$player/games');
        container.read(playerProfileSectionByTabIdProvider.notifier).state = {
          profile: PlayerProfileSection.events,
        };
        await flush();
        expect(path(), '$player/events');
        await visit('/events/cup/games?round=R7');
        await headerBack();
        expect(path(), '$player/events');
        await headerBack();
        expect(path(), ranking);
      },
    );
  }

  test('wide search opening keeps one clean game entry across moves', () async {
    final search =
        Uri(
          path: '/games/search',
          queryParameters: {
            'fen':
                'rnbqkbnr/pppppppp/8/8/4P3/8/PPPP1PPP/RNBQKBNR b KQkq e3 0 1',
          },
        ).toString();
    history.replaceState(null, '', search);
    await WebUrlSync.start(container, viewport: () => const Size(1400, 900));
    final tab = await showGame('UKMTO5qg');
    await play(tab, 1);
    await play(tab, 2);
    expect(path(), '/games/UKMTO5qg');
    await traverse(() => history.back());
    expect(path(), search);
    await traverse(() => history.forward());
    expect(path(), '/games/UKMTO5qg');
  });

  test('resize across viewports never pushes move-by-move history', () async {
    history.replaceState(null, '', '/events');
    var viewport = const Size(740, 360);
    await WebUrlSync.start(container, viewport: () => viewport);
    final tab = await showGame('UKMTO5qg');
    await play(tab, 1);
    viewport = const Size(1400, 900);
    await play(tab, 2);
    await play(tab, 3);
    expect(path(), '/games/UKMTO5qg');
    await traverse(() => history.back());
    // The app opens Major Events. Preserve that category explicitly when
    // the same URL is shared with the website, which defaults to Event Hub.
    expect(path(), '/events?filter=all');
    expect(parseEventDirectory(Uri.parse(path())), defaultEventDirectory);
  });

  test(
    'Likes and Reports filters replace in place so Back leaves cleanly',
    () async {
      await start('/collections');
      final tabs = container.read(desktopTabsProvider.notifier);
      tabs.open(TabKind.likes);
      await flush();
      container.read(communityLikesSectionProvider.notifier).state =
          CommunityLikesSection.players;
      await flush();
      const players = '/app/likes/week?view=players';
      expect(path(), players);
      await visit('/app/reports/brilliant?date=2026-10-20');
      container.read(reportsQueryProvider.notifier).state = ReportsQuery.empty;
      await flush();
      expect(path(), '/app/reports');
      await traverse(() => history.back());
      expect(path(), players);
      await traverse(() => history.forward());
      expect(path(), '/app/reports');
      expect(container.read(reportsQueryProvider).isDefault, isTrue);
      await headerBack();
      expect(path(), players);
      await headerBack();
      expect(path(), '/collections');
      await traverse(() => history.forward());
      expect(path(), players);
    },
  );

  test(
    'a collection replaces sections in place and pushes for a different book',
    () async {
      await start('/collections');
      final tab = openCollectionWorkspaceTabFromContainer(
        container,
        slug: 'classics',
        title: 'Classics',
      );
      await flush();
      final section = container.read(
        collectionWorkspaceSectionProvider(tab).notifier,
      );
      section.state = CollectionWorkspaceSection.players;
      await flush();
      expect(path(), '/collections/classics?tab=players');
      container.read(collectionWorkspaceArgsByTabIdProvider.notifier).state = {
        tab: const CollectionWorkspaceArgs(slug: 'endgames', title: 'Endgames'),
      };
      section.state = CollectionWorkspaceSection.about;
      await flush();
      expect(path(), '/collections/endgames?tab=about');
      await traverse(() => history.back());
      expect(path(), '/collections/classics?tab=players');
      await traverse(() => history.back());
      expect(path(), '/collections');
    },
  );

  test(
    'a shared report still has a Home fallback after changing filters',
    () async {
      await start('/app/reports/brilliant?date=2026-10-20');
      container.read(reportsQueryProvider.notifier).state = ReportsQuery(
        types: const ['brilliant'],
      );
      await flush();
      expect(path(), '/app/reports/brilliant');
      expect(WebUrlSync.goBackFromWorkspace(), isFalse);
    },
  );

  for (final filter in ['date=2025-12-03', 'month=2025-12']) {
    test('event Back keeps $filter while sections replace in place', () async {
      final directory = '/events?filter=fide&status=past&q=London&$filter';
      const games = '/events/cup/games';
      const panel = '/events/cup/board-prizes?round=R1';
      const players = '/events/cup/players';
      await start(directory);
      final directoryTab = container.read(desktopTabsProvider).activeId;
      await visit(games);
      await visit(panel);
      final link = filter.startsWith('date') ? players : '/events/cup/roster';
      expect(await openDesktopWebLocation(Uri.parse(link), container), isTrue);
      await flush();
      expect(path(), players);
      // Switching sections inside one event does not trap Back.
      await traverse(() => history.back());
      expect(path(), directory);
      expect(container.read(desktopTabsProvider).activeId, directoryTab);
      expect(
        container.read(eventDirectoryByTabProvider)[directoryTab],
        parseEventDirectory(Uri.parse(directory)),
      );
      await traverse(() => history.forward());
      expect(path(), players);
      await headerBack();
      expect(path(), directory);
    });
  }

  test(
    'opening a different event pushes a new entry while sections replace',
    () async {
      await start('/events?filter=all');
      await visit('/events/cup/games');
      await visit('/events/cup/players');
      await visit('/events/grand-swiss/games');
      await traverse(() => history.back());
      expect(path(), '/events/cup/players');
      await traverse(() => history.back());
      expect(path(), '/events?filter=all');
    },
  );

  test(
    'OAuth return restores the shared tournament section and round before sync',
    () async {
      const destination =
          '/events/cup/games?edition=2026&tour=open&round=R1&tab=standings&combined=1';
      history.replaceState(null, '', destination);
      rememberWebAuthReturnLocation();
      addTearDown(clearWebAuthReturnLocation);
      history.replaceState(null, '', '/auth/callback?code=discard');
      restoreWebAuthReturnLocation();
      expect(path(), destination);
      await WebUrlSync.start(container);
      await flush();
      expect(
        path(),
        '/events/cup/standings?edition=2026&tour=open&round=R1&combined=1',
      );
      final id = container.read(desktopTabsProvider).activeId;
      expect(
        container.read(eventLocationByTabProvider)[id],
        parseEventLocation(Uri.parse(destination)),
      );
    },
  );

  test(
    'an event deep link keeps the Home fallback after section changes',
    () async {
      await start('/events/cup/games');
      await visit('/events/cup/about');
      await visit('/events/cup/schedule');
      // The shell uses showHome() when no in-app predecessor exists.
      expect(WebUrlSync.goBackFromWorkspace(), isFalse);
      container.read(desktopTabsProvider.notifier).showHome();
      await flush();
      expect(container.read(desktopTabsProvider).isHomeVisible, isTrue);
    },
  );

  test(
    'a new broadcast from search starts a new visit in the same tab',
    () async {
      const home = '/?tab=current';
      await start(home);
      final tabs = container.read(desktopTabsProvider.notifier);
      final id = tabs.open(TabKind.tournamentDetail);
      Future<void> broadcast(String event) async {
        container.read(tournamentByTabIdProvider.notifier).state = {
          id: GroupEventCardModel(
            id: event,
            title: event,
            dates: '',
            maxAvgElo: 0,
            timeUntilStart: '',
            tourEventCategory: TourEventCategory.live,
            timeControl: '',
            endDate: null,
            startDate: null,
          ),
        };
        container
            .read(tournamentDetailSegmentByTabIdProvider(id).notifier)
            .state = TournamentDetailSegment.games;
        await flush();
        container.read(desktopWebRoundByTabIdProvider.notifier).state = {
          id: (eventId: event, roundId: 'round-1'),
        };
        await flush();
        container
            .read(tournamentDetailSegmentByTabIdProvider(id).notifier)
            .state = TournamentDetailSegment.standings;
        await flush();
      }

      await broadcast('first');
      final origin = path();
      expect(origin, contains('/round/round-1?tab=standings'));
      await broadcast('second');
      expect(path(), isNot(origin));
      await headerBack();
      expect(path(), origin);
      expect(container.read(tournamentByTabIdProvider)[id]?.id, 'first');
      await headerBack();
      expect(path(), home);
      expect(container.read(desktopTabsProvider).isHomeVisible, isTrue);
    },
  );

  void beginOpening(String id, {EventSection section = EventSection.games}) {
    container.read(eventPreviewByTabProvider.notifier).state = {
      id: (
        card: const EventCardData.preview(
          slug: '',
          title: 'Cup',
          state: 'live',
        ),
        opening: (
          from: '/events?filter=all',
          groupId: 'cup',
          tourHint: null,
          section: section,
          round: null,
        ),
        primaryTour: null,
      ),
    };
  }

  test('an event opening shows its address with the click', () async {
    await start('/home');
    const source = '/events?filter=all';
    await visit(source);
    final length = history.length;
    final tabs = container.read(desktopTabsProvider.notifier);
    final id = tabs.navigateActive(TabKind.eventDetail)!;
    beginOpening(id);
    await flush();
    expect(path(), '/broadcast/cup/cup');
    expect(history.length, length + 1);
    // A section picked while it resolves refines the same entry.
    beginOpening(id, section: EventSection.about);
    await flush();
    expect(path(), '/broadcast/cup/cup?tab=about');
    expect(history.length, length + 1);
    // The canonical address replaces the provisional one in place.
    const canonical = '/events/cup/about';
    container.read(eventCanonicalizationProvider.notifier).state = (
      tabId: id,
      from: '/broadcast/cup/cup?tab=about',
      to: canonical,
    );
    container.read(eventLocationByTabProvider.notifier).state = {
      id: parseEventLocation(Uri.parse(canonical))!,
    };
    container.read(eventPreviewByTabProvider.notifier).state = {
      id: (
        card: const EventCardData.preview(
          slug: 'cup',
          title: 'Cup',
          state: 'live',
        ),
        opening: null,
        primaryTour: null,
      ),
    };
    await flush();
    expect(path(), canonical);
    expect(history.length, length + 1);
    await headerBack();
    expect(path(), source);
    expect(container.read(desktopTabsProvider).active?.kind, TabKind.events);
    await traverse(() => history.forward());
    expect(path(), canonical);
    expect(
      container.read(desktopTabsProvider).active?.kind,
      TabKind.eventDetail,
    );
  });

  test('Back while an event loads returns to the page before it', () async {
    await start('/home');
    const source = '/events?filter=all';
    await visit(source);
    final tabs = container.read(desktopTabsProvider.notifier);
    final id = tabs.navigateActive(TabKind.eventDetail)!;
    beginOpening(id);
    await flush();
    expect(path(), '/broadcast/cup/cup');
    await headerBack();
    expect(path(), source);
    expect(container.read(desktopTabsProvider).active?.kind, TabKind.events);
    expect(container.read(eventPreviewByTabProvider)[id], isNull);
  });

  test('Forward to a loading event returns to its tab, not a copy', () async {
    await start('/collections');
    const source = '/collections';
    final tabs = container.read(desktopTabsProvider.notifier);
    tabs.showHome();
    await flush();
    final home = path();
    final id = tabs.navigateActive(TabKind.eventDetail)!;
    beginOpening(id);
    await flush();
    expect(path(), '/broadcast/cup/cup');
    final count = container.read(desktopTabsProvider).tabs.length;
    await traverse(() => history.back());
    expect(path(), home);
    await traverse(() => history.forward());
    expect(path(), '/broadcast/cup/cup');
    expect(container.read(desktopTabsProvider).activeId, id);
    expect(container.read(desktopTabsProvider).tabs.length, count);
    expect(home, isNot(source));
  });

  test('an event that falls back to its broadcast keeps one visit', () async {
    await start('/home');
    const source = '/events?filter=all';
    await visit(source);
    final tabs = container.read(desktopTabsProvider.notifier);
    final id = tabs.navigateActive(TabKind.eventDetail)!;
    beginOpening(id);
    await flush();
    expect(path(), '/broadcast/cup/cup');
    final length = history.length;
    // The catalog did not answer: the broadcast workspace takes over.
    container.read(tournamentByTabIdProvider.notifier).state = {
      id: GroupEventCardModel(
        id: 'cup',
        title: 'Cup',
        dates: '',
        maxAvgElo: 0,
        timeUntilStart: '',
        tourEventCategory: TourEventCategory.live,
        timeControl: '',
        endDate: null,
        startDate: null,
      ),
    };
    tabs.restoreBrowserRoute(
      id,
      const DesktopTabRoute(kind: TabKind.tournamentDetail, title: 'Cup'),
      activate: false,
    );
    container
        .read(eventPreviewByTabProvider.notifier)
        .update((values) => {...values}..remove(id));
    await flush();
    expect(path(), '/broadcast/cup/cup');
    expect(history.length, length);
    container.read(desktopWebRoundByTabIdProvider.notifier).state = {
      id: (eventId: 'cup', roundId: 'R1'),
    };
    await flush();
    expect(path(), '/broadcast/cup/cup/round/R1');
    expect(history.length, length);
    // Changing a round refines the event entry in place; Back leaves it.
    await traverse(() => history.back());
    expect(path(), source);
    await traverse(() => history.forward());
    expect(path(), '/broadcast/cup/cup/round/R1');
    expect(container.read(desktopTabsProvider).activeId, id);
    expect(
      container.read(desktopTabsProvider).active?.kind,
      TabKind.tournamentDetail,
    );
    // The header arrow also leaves the whole event visit.
    await headerBack();
    expect(path(), source);
  });
}
