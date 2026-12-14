@TestOn('browser')
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:web/web.dart' as web;

import 'package:chessever/desktop/events/desktop_events.dart';
import 'package:chessever/desktop/services/desktop_web_navigation.dart';
import 'package:chessever/desktop/state/active_tournament.dart';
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

  test(
    'event Back keeps the filtered directory, browser navigation keeps sections',
    () async {
      const directory =
          '/events?filter=fide&status=past&q=London&date=2025-12-03';
      const games = '/events/cup/games';
      const standings = '/events/cup/games?round=R1&tab=standings';
      const players = '/events/cup/players';
      await start(directory);
      final directoryTab = container.read(desktopTabsProvider).activeId;
      await visit(games);
      await visit(standings);
      await visit(players);
      await traverse(() => history.back());
      expect(path(), standings);
      await traverse(() => history.forward());
      expect(path(), players);
      await headerBack();
      expect(path(), directory);
      expect(container.read(desktopTabsProvider).activeId, directoryTab);
      expect(
        container.read(eventDirectoryByTabProvider)[directoryTab],
        parseEventDirectory(Uri.parse(directory)),
      );
      await traverse(() => history.forward());
      expect(path(), games);
      await traverse(() => history.forward());
      expect(path(), standings);
      await headerBack();
      expect(path(), directory);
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
      expect(path(), destination);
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
      const home = '/home?tab=current';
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

  test('Back while an event loads keeps the current history entry', () async {
    await start('/home');
    const source = '/events?filter=all';
    await visit(source);
    final tabs = container.read(desktopTabsProvider.notifier);
    final id = tabs.navigateActive(TabKind.eventDetail)!;
    container.read(eventPreviewByTabProvider.notifier).state = {
      id: (
        card: const EventCardData.preview(
          slug: '',
          title: 'Cup',
          state: 'live',
        ),
        waitingFrom: source,
        primaryTour: null,
      ),
    };
    await flush();
    expect(path(), source);
    expect(WebUrlSync.goBackFromWorkspace(), isTrue);
    await flush();
    expect(path(), source);
    expect(container.read(desktopTabsProvider).active?.kind, TabKind.events);
    expect(container.read(eventPreviewByTabProvider)[id], isNull);
  });
}
