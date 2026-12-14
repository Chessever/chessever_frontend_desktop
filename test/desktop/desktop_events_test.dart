import 'dart:async';
import 'dart:convert';
import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:chessever/desktop/events/desktop_events.dart';
import 'package:chessever/desktop/events/desktop_events_panes.dart';
import 'package:chessever/desktop/events/phone_catalog_header.dart';
import 'package:chessever/desktop/events/phone_event_header.dart';
import 'package:chessever/desktop/shell/compact_web_layout.dart';
import 'package:chessever/desktop/services/desktop_attachment_location.dart';
import 'package:chessever/desktop/services/broadcast_video_streams.dart';
import 'package:chessever/desktop/state/broadcast_video_streams_provider.dart';
import 'package:chessever/desktop/state/active_tournament.dart';
import 'package:chessever/desktop/panes/tournament_detail_pane.dart';
import 'package:chessever/desktop/widgets/phone_standing_row.dart';
import 'package:chessever/desktop/widgets/tournament_games_view.dart';
import 'package:chessever/screens/tour_detail/games_tour/providers/live_tour_id_provider.dart';
import 'package:chessever/desktop/services/desktop_web_location.dart';
import 'package:chessever/desktop/services/desktop_web_navigation.dart';
import 'package:chessever/desktop/state/desktop_page_title.dart';
import 'package:chessever/desktop/state/desktop_tabs.dart';
import 'package:chessever/repository/local_storage/tournament/games/games_local_storage.dart';
import 'package:chessever/repository/supabase/game/games.dart';
import 'package:chessever/repository/supabase/group_broadcast/group_broadcast.dart';
import 'package:chessever/repository/supabase/group_broadcast/group_tour_repository.dart';
import 'package:chessever/repository/supabase/round/round.dart';
import 'package:chessever/repository/supabase/round/round_repository.dart';
import 'package:chessever/repository/supabase/tour/tour.dart';
import 'package:chessever/screens/tour_detail/provider/tour_detail_screen_provider.dart';
import 'package:chessever/screens/tour_detail/games_tour/providers/games_tour_provider.dart';
import 'package:chessever/screens/tour_detail/games_tour/providers/live_rounds_id_provider.dart';

http.Response directoryResponse(
  String title, {
  int? next = 1,
  String slug = 'live-open',
}) => http.Response(
  jsonEncode({
    'groups': [
      {
        'title': 'Live',
        'cards': [
          {'slug': slug, 'title': title, 'state': 'live'},
        ],
      },
    ],
    'nextPage': next,
  }),
  200,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('directory filters and valid calendar dates round trip', () {
    const path =
        '/events?filter=fide&status=past&q=London&date=2024-02-29&page=2';
    expect(
      eventDirectoryUri(parseEventDirectory(Uri.parse(path))).toString(),
      path,
    );
    final invalid = parseEventDirectory(
      Uri.parse('/events?date=2026-02-29&page=-1'),
    );
    expect(invalid, defaultEventDirectory);
  });

  test('website event sections preserve edition, tour, round and coverage', () {
    const path =
        '/events/open~TourId/games?edition=2026&tour=TourId&round=R1&tab=bracket';
    final location = parseEventLocation(Uri.parse(path))!;
    expect(eventLocationUri(location).toString(), path);
    expect(
      eventLocationUri(
        selectEventSection(location, EventSection.results),
      ).toString(),
      '/events/open~TourId/results?edition=2026&tour=TourId',
    );
    expect(parseEventLocation(Uri.parse('/events/open/unknown')), isNull);
  });

  test('page titles follow the active workspace and event section', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final tabs = container.read(desktopTabsProvider.notifier);
    final directory = tabs.open(TabKind.events);
    expect(container.read(desktopPageTitleProvider), 'Chess Events');

    final event = openEventLocation(
      container,
      parseEventLocation(Uri.parse('/events/winter-open/games'))!,
      card: EventCardData.preview(
        slug: 'winter-open',
        title: 'Winter Open',
        state: 'live',
      ),
    );
    expect(container.read(desktopTabsProvider).active?.title, 'Winter Open');
    expect(container.read(desktopPageTitleProvider), 'Winter Open Games');

    openEventLocation(
      container,
      parseEventLocation(Uri.parse('/events/winter-open/schedule'))!,
    );
    expect(container.read(desktopTabsProvider).activeId, event);
    expect(container.read(desktopPageTitleProvider), 'Winter Open Schedule');

    tabs.open(TabKind.players);
    expect(container.read(desktopPageTitleProvider), 'Prepare');
    tabs.activate(directory);
    expect(container.read(desktopPageTitleProvider), 'Chess Events');
    tabs.showHome();
    expect(container.read(desktopPageTitleProvider), isNull);
  });

  test('phone tabs share canonical event links and keep coverage links', () {
    final details = EventDetails({
      'card': {'slug': 'cup', 'title': 'Cup', 'state': 'live'},
      'initialSection': 'games',
      'sections': ['about', 'games', 'players', 'results', 'schedule', 'news'],
      'coverage': ['standings', 'bracket', 'about', 'players', 'board-prizes'],
      'edition': '2026',
    });
    final location =
        parseEventLocation(
          Uri.parse('/events/cup/games?edition=2026&tour=A&round=R1&tab=about'),
        )!;
    late EventLocation next;
    final tabs = phoneCatalogTabs(
      details: details,
      location: location,
      navigate: (value) => next = value,
    );
    expect(tabs.map((tab) => tab.label), [
      'About',
      'Games',
      'Standings',
      'Players',
      'Bracket',
      'Results',
      'Schedule',
      'Board Prizes',
      'News',
    ]);
    expect(tabs.singleWhere((tab) => tab.selected).label, 'About');
    for (final tab in tabs) {
      tab.open();
      expect(parseEventLocation(eventLocationUri(next)), next);
      expect(next.tour, 'A');
      expect(next.edition, '2026');
      expect(next.round, next.section == EventSection.games ? 'R1' : null);
      if (tab.label == 'About') expect(next.section, EventSection.about);
      if (tab.label == 'Players') expect(next.section, EventSection.players);
      if (tab.label == 'Games') expect(next.coverage, isNull);
      if (tab.label == 'Standings') expect(next.coverage, 'standings');
    }
  });

  test(
    'app links open Events and history restores tab-scoped selections',
    () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final tabs = container.read(desktopTabsProvider.notifier);
      tabs.showHome();
      final homeId = container.read(desktopTabsProvider).activeId;
      expect(container.read(desktopWebLocationProvider), startsWith('/home'));

      final directory = Uri.parse(
        'https://app.chessever.com/events?filter=all&status=past',
      );
      expect(await openDesktopWebLocation(directory, container), isTrue);
      final directoryId = container.read(desktopTabsProvider).activeId!;
      expect(directoryId, isNot(homeId));
      final restoreDirectory = captureDesktopWebPage(container);

      final detail = Uri.parse(
        'https://chessever.com/events/titled-tuesday/games?edition=tt-2026-12-01',
      );
      expect(await openDesktopAttachment(detail, container), isTrue);
      final detailId = container.read(desktopTabsProvider).activeId;
      expect(detailId, isNot(directoryId));
      expect(
        container.read(desktopWebLocationProvider),
        detail.path + '?' + detail.query,
      );
      tabs.activate(directoryId);
      await openDesktopWebLocation(Uri.parse('/events?filter=fide'), container);
      restoreDirectory();
      expect(
        container.read(desktopWebLocationProvider),
        '/events?filter=all&status=past',
      );
    },
  );

  test('Chess.com overview opens in-app and edition links use the website', () {
    expect(
      desktopAttachmentLocation(
        Uri.parse('https://chessever.com/events/chesscom'),
      )!.website,
      isFalse,
    );
    expect(
      desktopAttachmentLocation(
        Uri.parse(
          'https://chessever.com/events/chesscom/editions/titled-tuesday',
        ),
      )!.website,
      isTrue,
    );
    expect(
      desktopAttachmentLocation(
        Uri.parse('https://chessever.com/app/events/past'),
      )!.location.path,
      '/events',
    );
  });

  test('legacy broadcast round bookmarks use the website resolver', () async {
    final client = MockClient((request) async {
      expect(request.url.path, '/api/events/resolve');
      expect(request.url.queryParameters, {'slug': 'old-open', 'id': 'TourId'});
      return http.Response(
        '{"path":"/events/new-open/games?edition=2026&tour=TourId"}',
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
    expect(
      await openDesktopWebLocation(
        Uri.parse('/broadcast/old-open/TourId/round/R1?tab=standings'),
        container,
      ),
      isTrue,
    );
    expect(
      container.read(desktopWebLocationProvider),
      '/events/new-open/games?edition=2026&tour=TourId&round=R1&tab=standings',
    );
  });

  testWidgets('a slower older search never overwrites the directory', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1440, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final oldSearch = Completer<http.Response>();
    final newSearch = Completer<http.Response>();
    final client = MockClient((request) async {
      expect(request.url.queryParameters['page'], '0');
      return switch (request.url.queryParameters['q']) {
        'old' => oldSearch.future,
        'new' => newSearch.future,
        _ => directoryResponse('Initial open'),
      };
    });
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          desktopEventsReaderProvider.overrideWithValue(
            DesktopEventsReader(client),
          ),
        ],
        child: const MaterialApp(
          home: Scaffold(body: DesktopEventsPane(tabId: 'directory')),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Initial open'), findsOneWidget);
    await tester.enterText(find.byType(EditableText), 'old');
    await tester.pump(const Duration(milliseconds: 310));
    await tester.enterText(find.byType(EditableText), 'new');
    await tester.pump(const Duration(milliseconds: 310));

    newSearch.complete(directoryResponse('New result'));
    await tester.pumpAndSettle();
    expect(find.text('New result'), findsOneWidget);

    oldSearch.complete(directoryResponse('Old result'));
    await tester.pumpAndSettle();
    expect(find.text('New result'), findsOneWidget);
    expect(find.text('Old result'), findsNothing);
  });
  testWidgets('a FIDE event renders the sections its data supports', (
    tester,
  ) async {
    final roster = Completer<http.Response>();
    final sections = <String?>[];
    final client = MockClient((request) async {
      expect(request.url.path, '/api/events/detail');
      expect(request.url.queryParameters['slug'], 'calendar~fide-123');
      final section = request.url.queryParameters['section'];
      sections.add(section);
      if (section == 'players') return roster.future;
      return http.Response(
        jsonEncode({
          'card': {
            'slug': 'calendar~fide-123',
            'title': 'Autumn Open',
            'state': 'upcoming',
          },
          'sections': ['about', 'players'],
          'initialSection': 'about',
          'entries': [
            {'title': 'Event overview', 'description': 'An open tournament.'},
          ],
        }),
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
    final tabId = openEventLocation(
      container,
      parseEventLocation(Uri.parse('/events/calendar~fide-123'))!,
    );
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          home: Scaffold(body: DesktopEventDetailPane(tabId: tabId)),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Autumn Open'), findsOneWidget);
    expect(container.read(desktopPageTitleProvider), 'Autumn Open');
    expect(find.text('An open tournament.'), findsOneWidget);
    expect(find.text('Players'), findsOneWidget);
    expect(find.text('Games'), findsNothing);
    expect(sections, [null]);
    expect(
      container.read(desktopWebLocationProvider),
      '/events/calendar~fide-123',
    );
    await tester.tap(find.text('Players'));
    await tester.pump();
    expect(sections, [null, 'players']);
    expect(container.read(desktopPageTitleProvider), 'Autumn Open Players');
    expect(find.text('Autumn Open'), findsOneWidget);
    expect(find.text('An open tournament.'), findsNothing);
    roster.complete(
      http.Response(
        jsonEncode({
          'card': {
            'slug': 'calendar~fide-123',
            'title': 'Autumn Open',
            'state': 'upcoming',
          },
          'sections': ['about', 'players'],
          'initialSection': 'about',
          'entries': [
            {'title': 'Player One'},
          ],
        }),
        200,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Player One'), findsOneWidget);
  });
  testWidgets(
    'linked Games starts its requested round while the catalog and group are pending',
    (tester) async {
      final catalog = Completer<http.Response>();
      final group = Completer<GroupBroadcast>();
      final requests = <(String, String?)>[];
      final siblingRequests = <String>[];
      final siblings = Completer<List<Tour>>();
      final roundRepository = _EventRounds();

      final container = ProviderContainer(
        overrides: [
          desktopEventsReaderProvider.overrideWithValue(
            DesktopEventsReader(MockClient((_) => catalog.future)),
          ),
          groupBroadcastRepositoryProvider.overrideWithValue(
            _WaitingEventGroup(group.future),
          ),
          roundRepositoryProvider.overrideWithValue(roundRepository),
          initialGroupToursProvider.overrideWith((_, groupId) {
            siblingRequests.add(groupId);
            return siblings.future;
          }),
          gamesLocalStorage.overrideWith(
            (ref) => _RecordedEventBoards(ref, requests),
          ),
          liveRoundsIdProvider.overrideWith(
            (_) => Stream.value(const <String>[]),
          ),
          shouldStreamProvider.overrideWith((_) => false),
        ],
      );
      addTearDown(container.dispose);
      final tabId = openEventLocation(
        container,
        parseEventLocation(
          Uri.parse('/events/league/games?tour=women&round=first'),
        )!,
      );
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            home: Scaffold(body: DesktopEventDetailPane(tabId: tabId)),
          ),
        ),
      );
      await tester.pump();
      expect(requests, [('women', 'first')]);
      expect(catalog.isCompleted, isFalse);
      expect(group.isCompleted, isFalse);
      final sharedRounds =
          container.read(gamesTourProvider('women').notifier).initialRounds;
      expect((await sharedRounds).map((round) => round.id), [
        'first',
        'latest',
      ]);
      expect(roundRepository.requests, 1);
      group.complete(
        GroupBroadcast(
          id: 'league',
          createdAt: DateTime.utc(2026),
          name: 'League',
          search: const [],
        ),
      );
      await tester.pump();
      expect(catalog.isCompleted, isFalse);
      expect(siblingRequests, ['league']);
      catalog.complete(
        http.Response(
          jsonEncode({
            'card': {'slug': 'league', 'title': 'League', 'state': 'live'},
            'sections': ['games'],
            'initialSection': 'games',
            'tour': 'women',
            'tours': [
              {'id': 'open', 'title': 'Open'},
              {'id': 'women', 'title': 'Women'},
            ],
            'rounds': [
              {'id': 'first', 'slug': 'first', 'title': 'First round'},
              {'id': 'latest', 'slug': 'latest', 'title': 'Latest round'},
            ],
          }),
          200,
        ),
      );
      await tester.pump();
      await tester.pump();
      expect(requests, [('women', 'first')]);
      expect(siblingRequests, ['league']);
      await tester.pumpWidget(const SizedBox.shrink());
      siblings.complete(const []);
      await tester.pump();
    },
  );

  Future<void> verifyEarlyBoards(
    WidgetTester tester, {
    required bool phone,
  }) async {
    await tester.binding.setSurfaceSize(
      phone ? const Size(320, 568) : const Size(1440, 1000),
    );
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final catalog = Completer<http.Response>();
    final group = GroupBroadcast(
      id: 'league-group',
      createdAt: DateTime.utc(2025),
      name: 'League',
      search: const [],
    );
    final tour = Tour(
      id: 'league-open',
      name: 'League Open',
      slug: 'league-open',
      info: const TourInfo(),
      createdAt: DateTime.utc(2025),
      url: '',
      tier: 1,
      dates: [DateTime.utc(2025)],
      players: const [],
      groupBroadcastId: group.id,
    );
    final boards = [
      Games(
        id: 'early-board',
        roundId: 'first',
        roundSlug: 'first',
        tourId: tour.id,
        tourSlug: tour.slug,
        status: '*',
        boardNr: 1,
        lastMove: 'e2e4',
        players: [
          Player.fromJson({'name': 'Early White'}),
          Player.fromJson({'name': 'Early Black'}),
        ],
      ),
    ];
    final container = ProviderContainer(
      overrides: [
        desktopEventsReaderProvider.overrideWithValue(
          DesktopEventsReader(MockClient((_) => catalog.future)),
        ),
        groupBroadcastRepositoryProvider.overrideWithValue(
          _WaitingEventGroup(Future.value(group)),
        ),
        broadcastVideoStreamsClientProvider.overrideWithValue(
          BroadcastVideoStreamsClient(
            httpClient: MockClient(
              (_) async => http.Response(
                jsonEncode({
                  'streams': [],
                  'source': {'scope': 'tour', 'id': tour.id},
                }),
                200,
              ),
            ),
          ),
        ),
        initialGroupToursProvider.overrideWith((_, _) async => [tour]),
        roundRepositoryProvider.overrideWithValue(_EventRounds()),
        gamesLocalStorage.overrideWith(
          (ref) => _RecordedEventBoards(ref, [], boards: boards),
        ),
        liveRoundsIdProvider.overrideWith((_) => Stream.value(const ['first'])),
        liveTourIdProvider.overrideWith((_) => Stream.value([tour.id])),
        shouldStreamProvider.overrideWith((_) => false),
      ],
    );
    addTearDown(container.dispose);
    final location =
        parseEventLocation(Uri.parse('/events/league/games?tour=league-open'))!;
    final tabId = openEventLocation(
      container,
      location,
      card: const EventCardData.preview(
        slug: 'league',
        title: 'League',
        state: 'live',
      ),
    );
    container.read(homeEventSourceByTabProvider.notifier).state = {
      tabId: (
        slug: 'league',
        edition: null,
        tourId: tour.id,
        groupId: group.id,
      ),
    };
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          home: Scaffold(
            body: CompactWebLayout(
              enabled: phone,
              child: DesktopEventDetailPane(tabId: tabId),
            ),
          ),
        ),
      ),
    );
    final shimmer =
        phone
            ? find.byWidgetPredicate((w) => w is PhoneEventHeader && w.loading)
            : find.byKey(const ValueKey('event-tabs-shimmer'));
    final board = find.byWidgetPredicate(
      (widget) =>
          widget is LiveDesktopGameCard && widget.game.gameId == 'early-board',
    );
    for (var frame = 0; frame < 30 && board.evaluate().isEmpty; frame++) {
      await tester.pump(const Duration(milliseconds: 16));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
    }
    expect(catalog.isCompleted, isFalse);
    final gamesPane = find.byType(TournamentDetailPane);
    final mountedGames = tester.element(gamesPane);
    expect(board.hitTestable(), findsOneWidget);
    expect(shimmer, findsOneWidget);
    expect(find.text('About'), findsNothing);
    expect(find.text('News'), findsNothing);

    catalog.complete(
      http.Response(
        jsonEncode({
          'card': {'slug': 'league', 'title': 'League', 'state': 'live'},
          'sections': ['about', 'games'],
          'coverage': ['standings', 'players'],
          'initialSection': 'games',
          'edition': '2026',
          'tour': tour.id,
          'tours': [
            {'id': tour.id, 'title': tour.name},
          ],
          'rounds': [
            {'id': 'first', 'slug': 'first', 'title': 'Round 1'},
          ],
        }),
        200,
      ),
    );
    for (var frame = 0; frame < 12; frame++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(shimmer, findsNothing);
    expect(find.text('About'), findsOneWidget);
    expect(find.text('News'), findsNothing);
    expect(tester.element(gamesPane), same(mountedGames));
    expect(board.hitTestable(), findsOneWidget);
    if (phone) {
      final tabs =
          tester.widget<PhoneEventHeader>(find.byType(PhoneEventHeader)).tabs;
      expect(tabs.map((t) => t.label), [
        'About',
        'Games',
        'Standings',
        'Players',
      ]);
      expect(find.text('About').hitTestable(), findsOneWidget);
      expect(find.text('Players').hitTestable(), findsNothing);
      await tester.dragFrom(const Offset(260, 270), const Offset(-170, 0));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 310));
      // No intermediate frame of the catalog loader after the swipe.
      expect(gamesPane, findsOneWidget);
      expect(find.byType(TournamentGamesView), findsNothing);
      await tester.pump();
      expect(
        container.read(eventLocationByTabProvider)[tabId]?.coverage,
        'standings',
      );
      await tester.pump(const Duration(milliseconds: 190));
      await tester.pump();
      expect(find.text('Players').hitTestable(), findsOneWidget);
      expect(tester.getCenter(find.text('Standings')).dx, closeTo(160, 1));
      final rows = find.byType(PhoneStandingRow);
      expect(rows, findsNWidgets(2));
      expect(find.byType(TextField), findsNothing);
      expect(find.text('SNo'), findsNothing);
      final menu = find.byWidgetPredicate(
        (w) => w is PhoneEventButton && w.label == 'Event menu',
      );
      Future<void> selectView(String name) async {
        await tester.tap(menu);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        await tester.tap(find.text(name));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        await tester.pump();
      }

      await selectView('Detailed table');
      expect(find.text('Pts.'), findsOneWidget);
      expect(rows, findsNothing);
      await selectView('Compact standings');
      expect(rows, findsNWidgets(2));
      final search = find.byKey(const ValueKey('event-search'));
      await tester.tap(search);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));
      final field = find.byType(TextField);
      expect(tester.widget<TextField>(field).focusNode!.hasFocus, isTrue);
      await tester.enterText(field, 'Black');
      await tester.pump();
      final filtered = tester.widget<PhoneStandingRow>(rows);
      expect(filtered.player.name, 'Early Black');
      expect(filtered.rank, 2);
      await tester.enterText(field, 'nobody');
      await tester.pump();
      expect(find.text('No matching players.'), findsOneWidget);
      expect(tester.widget<TextField>(field).focusNode!.hasFocus, isTrue);
      await tester.tap(
        find.byWidgetPredicate(
          (w) => w is PhoneEventButton && w.label == 'Close standings search',
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(rows, findsNWidgets(2));
      expect(search.hitTestable(), findsOneWidget);

      // A drag in the middle of a real row must move the whole page,
      // without opening the scorecard or scrolling a hidden desktop table.
      final left = await tester.startGesture(tester.getCenter(rows.first));
      await left.moveBy(const Offset(-105, 0));
      await tester.pump();
      expect(tester.getCenter(rows.first).dx, closeTo(55, 1));
      await left.cancel();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 310));
      expect(
        container.read(eventLocationByTabProvider)[tabId]?.coverage,
        'standings',
      );
      final rowStart = tester.getCenter(rows.first);
      final drag = await tester.startGesture(rowStart);
      await drag.moveBy(const Offset(120, 2));
      await tester.pump();
      expect(tester.getCenter(rows.first).dx, closeTo(rowStart.dx + 120, 1));
      expect(
        container.read(eventLocationByTabProvider)[tabId]?.coverage,
        'standings',
      );
      await drag.up();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 310));
      expect(board.hitTestable(), findsOneWidget);
      await tester.pump();
      expect(container.read(eventLocationByTabProvider)[tabId], location);
      await tester.pump(const Duration(milliseconds: 190));
      await tester.pump();
      expect(board.hitTestable(), findsOneWidget);
      expect(tester.getCenter(find.text('Games')).dx, closeTo(160, 1));
      expect(find.text('About').hitTestable(), findsOneWidget);
    }
    await tester.pumpWidget(const SizedBox.shrink());
    // Let the round picker finish its existing scroll-attachment retries.
    for (var retry = 0; retry < 10; retry++) {
      await tester.pump(const Duration(seconds: 1));
    }
  }

  testWidgets(
    'verified Home Games is visible during the catalog request',
    (tester) => verifyEarlyBoards(tester, phone: false),
  );
  testWidgets(
    'phone keeps early boards mounted and swipes into event coverage',
    (tester) => verifyEarlyBoards(tester, phone: true),
  );

  testWidgets('event tabs stay on one line above responsive controls', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1280, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    const editionName =
        '2026 International Championship and National Federation Qualifiers';
    const sectionName =
        'Open Championship for National Federation Qualifiers and Invited Players';
    const roundName =
        'Round 1 International Championship and National Federation Qualifiers';
    final client = MockClient(
      (request) async => http.Response(
        jsonEncode({
          'card': {'slug': 'league', 'title': 'League', 'state': 'live'},
          'sections': [
            'about',
            'games',
            'players',
            'results',
            'schedule',
            'news',
          ],
          'initialSection': 'games',
          'coverage': ['standings', 'players', 'board-prizes'],
          'editions': [
            {'id': '2026', 'title': editionName},
          ],
          'tours': [
            {'id': 'open', 'title': sectionName},
            {'id': 'women', 'title': 'Women'},
          ],
          'canCombine': true,
          'tour': request.url.queryParameters['tour'],
          'edition': request.url.queryParameters['edition'],
          'rounds': [
            {'id': 'round-1', 'slug': 'round-1', 'title': roundName},
          ],
        }),
        200,
      ),
    );
    final container = ProviderContainer(
      overrides: [
        desktopEventsReaderProvider.overrideWithValue(
          DesktopEventsReader(client),
        ),
        groupBroadcastRepositoryProvider.overrideWithValue(
          _WaitingEventGroup(
            Future.value(
              GroupBroadcast(
                id: 'league',
                createdAt: DateTime.utc(2026),
                name: 'League',
                search: const [],
              ),
            ),
          ),
        ),
        initialGroupToursProvider.overrideWith((_, _) async => const []),
        roundRepositoryProvider.overrideWithValue(_EventRounds()),
        gamesLocalStorage.overrideWith((ref) => _RecordedEventBoards(ref, [])),
        liveRoundsIdProvider.overrideWith((_) => Stream.value(const [])),
        shouldStreamProvider.overrideWith((_) => false),
      ],
    );
    addTearDown(container.dispose);
    final tabId = openEventLocation(
      container,
      parseEventLocation(Uri.parse('/events/league/games?tab=players'))!,
    );
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          home: Scaffold(body: DesktopEventDetailPane(tabId: tabId)),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Players'), findsNothing);
    expect(find.text('Standings'), findsOneWidget);
    expect(
      container.read(eventLocationByTabProvider)[tabId]?.coverage,
      'players',
    );
    final games = tester.getCenter(find.text('Games'));
    final roundPicker = find.byKey(
      const ValueKey<(String, String?)>(('Round', '')),
    );
    final sectionPicker = find.byKey(
      const ValueKey<(String, String?)>(('Section', null)),
    );
    final editionPicker = find.byKey(
      const ValueKey<(String, String?)>(('Edition', null)),
    );
    void expectBorderLabels() {
      for (final (label, picker) in [
        ('Edition', editionPicker),
        ('Section', sectionPicker),
        ('Round', roundPicker),
      ]) {
        final labelBounds = tester.getRect(find.text(label));
        final pickerBounds = tester.getRect(picker);
        expect(labelBounds.center.dy, closeTo(pickerBounds.top, 2));
        expect(labelBounds.left, greaterThan(pickerBounds.left));
        expect(labelBounds.center.dx, lessThan(pickerBounds.center.dx));
      }
    }

    for (final label in ['Edition', 'Section', 'Round']) {
      expect(tester.getCenter(find.text(label)).dy, greaterThan(games.dy));
    }
    expect(find.text('Selected section'), findsNothing);
    expect(find.text('Combined'), findsNothing);
    expectBorderLabels();
    await tester.binding.setSurfaceSize(const Size(390, 720));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expectBorderLabels();
    final narrowGames = tester.getCenter(find.text('Games'));
    final narrowRound = tester.getCenter(roundPicker);
    expect(narrowRound.dy, greaterThan(narrowGames.dy));
    final news = find.text('News');
    expect(tester.getCenter(news).dy, closeTo(narrowGames.dy, 2));
    expect(news.hitTestable(), findsNothing);
    await tester.ensureVisible(news);
    await tester.pumpAndSettle();
    expect(news.hitTestable(), findsOneWidget);
    expect(tester.getCenter(roundPicker), narrowRound);
    expect(roundPicker.hitTestable(), findsOneWidget);
    void expectFullOption(String title) {
      final option = find.text(title);
      final paragraph = tester.renderObject<RenderParagraph>(option);
      final finalLetter = paragraph.getBoxesForSelection(
        TextSelection(baseOffset: title.length - 1, extentOffset: title.length),
      );
      expect(paragraph.didExceedMaxLines, isFalse);
      expect(finalLetter, hasLength(1));
      expect(finalLetter.single.left, lessThan(paragraph.size.width));
      expect(finalLetter.single.top, greaterThan(0));
      final bounds = tester.getRect(option);
      expect(bounds.left, greaterThanOrEqualTo(0));
      expect(bounds.right, lessThanOrEqualTo(390));
    }

    await tester.tap(editionPicker);
    await tester.pumpAndSettle();
    expectFullOption(editionName);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    await tester.tap(roundPicker);
    await tester.pumpAndSettle();
    expectFullOption(roundName);
    await tester.tap(find.text(roundName));
    await tester.pumpAndSettle();
    expect(
      container.read(desktopWebLocationProvider),
      '/events/league/games?round=round-1&tab=players',
    );
    await tester.tap(sectionPicker);
    await tester.pumpAndSettle();
    expectFullOption(sectionName);
    final combinedOption = find.text('Combined');
    final combinedY = tester.getCenter(combinedOption).dy;
    expect(combinedY, lessThan(tester.getCenter(find.text(sectionName)).dy));
    expect(combinedY, lessThan(tester.getCenter(find.text('Women')).dy));
    await tester.tap(combinedOption);
    await tester.pumpAndSettle();
    expect(
      container.read(desktopWebLocationProvider),
      '/events/league/games?combined=1',
    );
    expect(find.text('Combined'), findsOneWidget);
    expect(roundPicker, findsNothing);

    final combinedPicker = find.byKey(
      const ValueKey<(String, String?)>(('Section', '')),
    );
    await tester.tap(combinedPicker);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Women'));
    await tester.pumpAndSettle();
    expect(container.read(eventLocationByTabProvider)[tabId]?.tour, 'women');
    expect(
      container.read(eventLocationByTabProvider)[tabId]?.combined,
      isFalse,
    );
    await tester.pumpAndSettle();

    container
        .read(eventLocationByTabProvider.notifier)
        .update(
          (locations) => {
            ...locations,
            tabId:
                parseEventLocation(
                  Uri.parse(
                    '/events/league/games?edition=2026&tour=open&round=round-1',
                  ),
                )!,
          },
        );
    await tester.pumpAndSettle();
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: const Offset(2, 2));

    for (final (label, id, name) in [
      ('Edition', '2026', editionName),
      ('Section', 'open', sectionName),
      ('Round', 'round-1', roundName),
    ]) {
      final picker = find.byKey(ValueKey<(String, String?)>((label, id)));
      final text = find.byWidgetPredicate(
        (widget) => widget is Text && widget.data == name,
      );
      expect(text, findsNothing);
      await mouse.moveTo(tester.getCenter(picker));
      await tester.pumpAndSettle(const Duration(milliseconds: 400));
      expect(text, findsOneWidget);
      final bounds = tester.getRect(text);
      expect(bounds.left, greaterThanOrEqualTo(0));
      expect(bounds.right, lessThanOrEqualTo(390));

      await mouse.down(tester.getCenter(picker));
      await mouse.up();
      await tester.pumpAndSettle(const Duration(milliseconds: 400));
      expect(text, findsOneWidget); // The menu option, with the tooltip hidden.
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      await mouse.moveTo(const Offset(2, 2));
      await tester.pumpAndSettle();
      expect(text, findsNothing);
    }
    await mouse.removePointer();
  });

  testWidgets('loading another page appends cards to the directory', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1440, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final requested = <String?>[];
    final client = MockClient((request) async {
      final page = request.url.queryParameters['page'];
      requested.add(page);
      return page == '0'
          ? directoryResponse('First event')
          : directoryResponse('Second event', next: null, slug: 'second-open');
    });
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          desktopEventsReaderProvider.overrideWithValue(
            DesktopEventsReader(client),
          ),
        ],
        child: const MaterialApp(
          home: Scaffold(body: DesktopEventsPane(tabId: 'directory')),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Load more'));
    await tester.pump(const Duration(milliseconds: 250));

    await tester.pumpAndSettle();
    expect(requested, ['0', '1']);
    expect(find.text('First event'), findsOneWidget);
    expect(find.text('Second event'), findsOneWidget);
    expect(find.text('Load more'), findsNothing);
  });
  testWidgets(
    'the website calendar shows seven columns on desktop and narrow layouts',
    (tester) async {
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final client = MockClient(
        (_) async => directoryResponse('League', next: null),
      );
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            desktopEventsReaderProvider.overrideWithValue(
              DesktopEventsReader(client),
            ),
          ],
          child: const MaterialApp(
            home: Scaffold(body: DesktopEventsPane(tabId: 'directory')),
          ),
        ),
      );
      for (final size in const [Size(1440, 900), Size(390, 800)]) {
        await tester.binding.setSurfaceSize(size);
        await tester.pumpAndSettle();
        final monday = tester.getCenter(find.text('Mon'));
        final sunday = tester.getCenter(find.text('Sun'));
        expect(monday.dx, lessThan(sunday.dx));
        expect(monday.dy, sunday.dy);
        expect(sunday.dx, lessThan(size.width));
        expect(tester.takeException(), isNull);
      }
    },
  );
}

class _WaitingEventGroup implements GroupBroadcastRepository {
  const _WaitingEventGroup(this.result);
  final Future<GroupBroadcast> result;

  @override
  Future<GroupBroadcast> getGroupBroadcastById(String id) => result;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _EventRounds implements RoundRepository {
  int requests = 0;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);

  @override
  Future<List<Round>> getRoundsByTourId(String tourId) async {
    requests++;
    return [
      for (final (id, month) in [('first', 1), ('latest', 2)])
        Round(
          id: id,
          slug: id,
          tourId: tourId,
          tourSlug: tourId,
          name: id,
          createdAt: DateTime.utc(2025, month),
          startsAt: DateTime.utc(2025, month),
          url: '',
        ),
    ];
  }
}

class _RecordedEventBoards extends GamesLocalStorage {
  _RecordedEventBoards(super.ref, this.requests, {this.boards = const []});
  final List<Games> boards;
  final List<(String, String?)> requests;

  @override
  Future<List<Games>> getCachedGames(String tourId) async => const [];

  @override
  Future<List<Games>> fetchAndSaveGames(
    String tourId, {
    bool forceRefresh = false,
    String? priorityRoundId,
    void Function(List<Games>)? onPriorityRound,
    Future<void> Function()? afterPriorityRound,
  }) async {
    requests.add((tourId, priorityRoundId));
    return boards;
  }
}
