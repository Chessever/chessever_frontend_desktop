import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:chessever/desktop/events/desktop_events.dart';
import 'package:chessever/providers/favorite_events_provider.dart';
import 'package:chessever/providers/event_favorite_players_provider.dart';
import 'package:chessever/repository/favorites/models/favorite_event.dart';
import 'package:chessever/desktop/events/event_month_filter.dart';
import 'package:chessever/desktop/events/desktop_events_panes.dart';
import 'package:chessever/desktop/events/phone_catalog_header.dart';
import 'package:chessever/desktop/events/phone_event_header.dart';
import 'package:chessever/desktop/shell/compact_web_layout.dart';
import 'package:chessever/desktop/shell/phone_web_home.dart';
import 'support/phone_screenshots.dart';
import 'package:chessever/desktop/services/desktop_attachment_location.dart';
import 'package:chessever/desktop/services/broadcast_video_streams.dart';
import 'package:chessever/desktop/state/broadcast_video_streams_provider.dart';
import 'package:chessever/desktop/state/active_tournament.dart';
import 'package:chessever/desktop/panes/tournament_detail_pane.dart';
import 'package:chessever/desktop/widgets/phone_standing_row.dart';
import 'package:chessever/desktop/widgets/desktop_quick_list_toggles.dart';
import 'package:chessever/desktop/widgets/desktop_search_field.dart';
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
import 'package:chessever/screens/group_event/model/tour_event_card_model.dart';
import 'package:chessever/screens/tour_detail/games_tour/providers/games_app_bar_provider.dart';
import 'package:chessever/screens/tour_detail/provider/tour_detail_screen_provider.dart';
import 'package:chessever/screens/tour_detail/games_tour/providers/games_tour_provider.dart';
import 'package:chessever/screens/tour_detail/games_tour/providers/live_rounds_id_provider.dart';
import 'package:chessever/web/web_analytics.dart';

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

class _Stars extends FavoriteEventsNotifier {
  @override
  Future<List<FavoriteEvent>> build() async => [];

  void star(String id) {
    final now = DateTime.utc(2026, 12, 14);
    state = AsyncData([
      FavoriteEvent(
        id: id,
        userId: 'test',
        eventId: id,
        eventName: id,
        metadata: const {},
        createdAt: now,
        updatedAt: now,
      ),
    ]);
  }
}

enum _OpeningHint {
  fresh,
  verifiedSecond,
  unverifiedSecond,
  changedSectionCount,
  duplicateSlug,
  duplicateId,
  mixedGroups,
  mirroredSibling,
  slowGroup,
  selectRound,
  corrected,
  stale,
  noTimestamp,
  wrongTour,
  wrongGroup,
  wrongSlug,
  mirror,
  multipleGroups,
  multipleTours,
  malformed,
  edition,
  betweenRounds,
}

void main() {
  group('Event recovery', () {
    setUpAll(loadPhoneFonts);
    const path = '/events/fide-world-rapid-blitz-2026/about';
    final location = parseEventLocation(Uri.parse(path))!;
    final details = eventDetailsProvider(detailsForEvent(location));
    final shots = Platform.environment['EVENT_SHOTS_DIR'];

    http.Response page({
      String title = 'FIDE World Rapid & Blitz 2026',
      String state = 'upcoming',
    }) => http.Response(
      jsonEncode({
        'card': {
          'slug': location.slug,
          'title': title,
          'state': state,
          'start': '2026-12-26',
          'end': '2026-12-30',
        },
        'sections': ['about', 'players', 'schedule', 'news'],
        'initialSection': 'about',
        'entries': [
          {
            'title': 'Event overview',
            'description':
                'The world championships bring the top rapid and blitz players together for five days of chess.',
          },
          {
            'group': 'facts',
            'title': 'Format',
            'description': 'Rapid and blitz',
          },
          {
            'group': 'facts',
            'title': 'Dates',
            'description': 'December 26–30, 2026',
          },
        ],
      }),
      200,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );

    late List<Completer<http.Response>> requests;
    late ProviderContainer container;
    void createContainer() {
      requests = [];
      final client = MockClient((_) {
        final response = Completer<http.Response>();
        requests.add(response);
        return response.future;
      });
      container = ProviderContainer(
        overrides: [
          desktopEventsReaderProvider.overrideWithValue(
            DesktopEventsReader(client),
          ),
        ],
      );
    }

    Future<void> mount(WidgetTester tester, Size size) async {
      createContainer();
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = size;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final id = openEventLocation(container, location);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: ThemeData.dark().copyWith(
              textTheme: ThemeData.dark().textTheme.apply(fontFamily: 'Geist'),
            ),
            home: Scaffold(
              body: RepaintBoundary(
                key: phoneShotKey,
                child: ColoredBox(
                  color: const Color(0xff141416),
                  child: CompactWebLayout(
                    enabled: isCompactWebViewport(size),
                    child: DesktopEventDetailPane(tabId: id),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
    }

    for (final size in const [
      Size(320, 568),
      Size(390, 760),
      Size(1280, 800),
    ]) {
      final width = size.width.toInt();
      testWidgets('late details and failed refresh at ${width}px', (
        tester,
      ) async {
        Future<void> capture(String state) async {
          if (shots != null) {
            await capturePhoneShot(tester, shots, '$width-$state');
          }
        }

        await mount(tester, size);
        expect(requests, hasLength(1));
        expect(find.textContaining('Still loading'), findsNothing);
        await tester.pump(const Duration(seconds: 4));
        expect(find.textContaining('Still loading'), findsOneWidget);
        await capture('slow');
        await tester.pump(const Duration(seconds: 9));
        expect(requests, hasLength(2));
        expect(find.textContaining('Trying again'), findsOneWidget);
        await capture('retry');
        requests.last.complete(http.Response('', 503));
        await tester.pump(const Duration(seconds: 9));
        expect(find.text('Try again'), findsOneWidget);
        await capture('waiting');
        await tester.pump(const Duration(seconds: 22));
        requests.first.complete(page());
        await tester.pumpAndSettle();
        expect(find.text('Event overview'), findsOneWidget);
        expect(find.text('Try again'), findsNothing);
        await capture('loaded');

        container.invalidate(details);
        container.read(details);
        await tester.pump();
        expect(requests, hasLength(3));
        requests.last.complete(http.Response('', 502));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 1550));
        expect(requests, hasLength(4));
        requests.last.complete(http.Response('', 503));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 4050));
        expect(requests, hasLength(5));
        expect(find.text('Event overview'), findsOneWidget);
        requests.last.complete(http.Response('', 500));
        await tester.pumpAndSettle();
        expect(find.text('Event overview'), findsOneWidget);
        expect(find.textContaining('out of date'), findsOneWidget);
        await capture('stale');
        await tester.tap(find.text('Try again'));
        await tester.pump();
        expect(requests, hasLength(6));
        expect(find.text('Event overview'), findsOneWidget);
        requests.last.complete(page(title: 'Updated event'));
        await tester.pumpAndSettle();
        expect(find.text('Updated event'), findsOneWidget);
        expect(find.textContaining('out of date'), findsNothing);
        expect(container.read(desktopWebLocationProvider), path);
        container.invalidate(details);
        container.read(details);
        await tester.pump();
        requests.last.complete(http.Response('', 404));
        await tester.pumpAndSettle();
        expect(find.text('Event not found.'), findsOneWidget);
        expect(find.text('Updated event'), findsNothing);
        expect(find.text('Event overview'), findsNothing);
        expect(find.text('Try again'), findsNothing);
        await tester.pumpWidget(const SizedBox());
        container.dispose();
      });

      testWidgets('restart and timeout recovery at ${width}px', (tester) async {
        await mount(tester, size);
        await tester.pump(const Duration(seconds: 21));
        await tester.tap(find.text('Try again'));
        await tester.pump();
        expect(find.text('Try again'), findsNothing);
        expect(requests, hasLength(3));
        requests.first.complete(page(title: 'Obsolete'));
        await tester.pump(const Duration(seconds: 49));
        await tester.pumpAndSettle();
        expect(find.text('Obsolete'), findsNothing);
        expect(find.text('This event is taking a moment'), findsOneWidget);
        expect(find.textContaining('Timeout'), findsNothing);
        expect(find.text('Back to Events'), findsOneWidget);
        if (shots != null) {
          await capturePhoneShot(tester, shots, '$width-timeout');
        }
        await tester.tap(find.text('Try again'));
        await tester.pump();
        expect(requests, hasLength(5));
        expect(find.text('Try again'), findsNothing);
        expect(find.text('This event is taking a moment'), findsNothing);
        expect(find.bySemanticsLabel('Loading event details'), findsWidgets);
        requests.last.complete(page());
        await tester.pumpAndSettle();
        expect(find.text('Event overview'), findsOneWidget);
        expect(container.read(desktopWebLocationProvider), path);
        await tester.pumpWidget(const SizedBox());
        container.dispose();
      });
    }

    testWidgets('abandoned detail requests stop before retrying', (
      tester,
    ) async {
      createContainer();
      final subscription = container.listen(details, (_, _) {});
      await tester.pump();
      subscription.close();
      await tester.pump(const Duration(seconds: 15));
      expect(container.exists(details), isFalse);
      expect(requests, hasLength(1));
      final next = container.listen(details, (_, _) {});
      await tester.pump();
      expect(requests, hasLength(2));
      requests.first.complete(page(title: 'Old event'));
      await tester.pump();
      expect(next.read().isLoading, isTrue);
      requests.last.complete(http.Response('', 404));
      await tester.pump();
      expect(next.read().requireValue, isNull);
      next.close();
      await tester.pump(Duration.zero);
      expect(container.exists(details), isFalse);
      container.dispose();
    });

    testWidgets('only the same information page survives a short return', (
      tester,
    ) async {
      createContainer();
      final schedule = eventDetailsProvider(
        detailsForEvent(
          parseEventLocation(Uri.parse('/events/${location.slug}/schedule'))!,
        ),
      );
      final players = eventDetailsProvider(
        detailsForEvent(
          parseEventLocation(Uri.parse('/events/${location.slug}/players'))!,
        ),
      );
      final other = eventDetailsProvider(
        detailsForEvent(parseEventLocation(Uri.parse('$path?edition=2025'))!),
      );
      final original = container.listen(details, (_, _) {});
      await tester.pump();
      original.close();
      await tester.pump(const Duration(milliseconds: 300));
      final next = container.listen(details, (_, _) {});
      expect(requests, hasLength(1));
      requests.single.complete(page());
      await tester.pump();
      next.close();
      await tester.pump(const Duration(seconds: 2));
      expect(container.read(details).hasValue, isTrue);
      for (final family in [other, schedule, players]) {
        final subscription = container.listen(family, (_, _) {});
        await tester.pump();
        expect(subscription.read().isLoading, isTrue);
        requests.last.complete(page(state: 'live'));
        await tester.pump();
        subscription.close();
        await tester.pump(Duration.zero);
      }
      expect(requests, hasLength(4));
      expect(container.exists(schedule), isTrue);
      expect(container.exists(players), isFalse);
      await tester.pump(const Duration(seconds: 11));
      await tester.pump();
      expect(container.exists(schedule), isFalse);
      expect(container.exists(details), isTrue);
      await tester.pump(const Duration(seconds: 18));
      await tester.pump();
      expect(container.exists(details), isFalse);
      container.dispose();
    });
  });

  TestWidgetsFlutterBinding.ensureInitialized();

  test('a first visit between rounds uses recorded moves', () async {
    final container = ProviderContainer(
      overrides: [
        liveTourIdProvider.overrideWith((_) => Stream.value(const [])),
        roundRepositoryProvider.overrideWithValue(_EventRounds(played: true)),
      ],
    );
    addTearDown(container.dispose);
    expect(
      await container.read(eventTourStartedProvider('open').future),
      isTrue,
    );
  });

  testWidgets('upcoming standings keeps its URL and Players opens the field', (
    tester,
  ) async {
    final container = ProviderContainer(
      overrides: [
        eventDetailsProvider.overrideWith(
          (_, request) async => EventDetails({
            'card': {'slug': 'cup', 'title': 'Cup', 'state': 'upcoming'},
            'edition': request.edition,
            'sections': ['about', 'games', 'players'],
            'initialSection': 'about',
            'coverage': ['standings'],
            'entries': [
              {'title': 'Announced field'},
            ],
          }),
        ),
      ],
    );
    addTearDown(container.dispose);
    const address = '/events/cup/standings?edition=2026';
    final id = openEventLocation(
      container,
      parseEventLocation(Uri.parse(address))!,
    );
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          home: Scaffold(body: DesktopEventDetailPane(tabId: id)),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(container.read(desktopWebLocationProvider), address);
    expect(container.read(desktopPageTitleProvider), 'Cup Standings');
    expect(find.text('Standings'), findsNothing);
    expect(
      find.text('Standings will be available after the event starts.'),
      findsOneWidget,
    );
    expect(find.byIcon(Icons.schedule_rounded), findsOneWidget);
    await tester.tap(find.text('Players'));
    await tester.pumpAndSettle();
    expect(
      container.read(desktopWebLocationProvider),
      '/events/cup/players?edition=2026',
    );
    expect(find.text('Announced field'), findsOneWidget);
  });

  testWidgets('the Players tab picks up a newly linked live broadcast', (
    tester,
  ) async {
    var calls = 0;
    final container = ProviderContainer(
      overrides: [
        groupBroadcastRepositoryProvider.overrideWithValue(
          _WaitingEventGroup(Completer<GroupBroadcast>().future),
        ),
        eventDetailsProvider.overrideWith((_, request) async {
          calls++;
          if (calls == 2) throw StateError('temporary catalog failure');
          final linked = calls >= 3;
          return EventDetails({
            'card': {
              'slug': 'open',
              'title': 'Open',
              'state': linked ? 'live' : 'upcoming',
            },
            'sections': ['about', if (linked) 'games', 'players'],
            'initialSection': 'about',
            'entries': [
              {'title': 'Announced field'},
            ],
            if (linked) 'tour': 'league-open',
            if (linked)
              'rounds': [
                {'id': 'first', 'title': 'Round 1'},
              ],
          });
        }),
      ],
    );
    addTearDown(container.dispose);
    const address = '/events/open/players';
    final id = openEventLocation(
      container,
      selectEventSection(
        parseEventLocation(Uri.parse('/events/open'))!,
        EventSection.players,
      ),
    );
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          home: Scaffold(body: DesktopEventDetailPane(tabId: id)),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Players'), findsOneWidget);
    expect(container.read(desktopWebLocationProvider), address);
    await tester.pump(const Duration(minutes: 1));
    await tester.pump();
    expect(find.text('Announced field'), findsOneWidget);
    await tester.pump(const Duration(minutes: 1));
    await tester.pump();
    expect(find.text('Standings'), findsOneWidget);
    expect(
      container.read(desktopWebLocationProvider),
      '/events/open/standings',
    );
    await tester.pumpWidget(const SizedBox());
    // Let the deliberately pending broadcast lookup time out after unmount.
    await tester.pump(const Duration(seconds: 11));
  });

  test('round buckets use local midnight and include the entire next day', () {
    final now = DateTime(2026, 12, 31, 22);
    EventCardData event(String title, DateTime? next, {bool live = false}) =>
        EventCardData({
          'title': title,
          'slug': title,
          'state': live ? 'live' : 'current',
          'nextRoundAt': next?.toUtc().toIso8601String(),
        });
    final groups = currentEventGroups([
      event('rest', null),
      event('expired', now),
      event('later', DateTime(2026, 12, 31, 23, 59)),
      event('new year', DateTime(2027, 1, 1)),
      event('late', DateTime(2027, 1, 1, 23, 59)),
      event('future', DateTime(2027, 1, 2)),
      event('live', null, live: true),
    ], now.toUtc());
    expect(groups.keys, [
      'Live now',
      'Playing later today',
      'Playing tomorrow',
      'Between rounds',
    ]);
    expect(groups['Playing later today']!.single.title, 'later');
    expect(groups['Playing tomorrow']!.map((c) => c.title), [
      'new year',
      'late',
    ]);
    expect(groups['Between rounds']!.length, 3);
  });

  test(
    'schedule converts UTC dates and times together, preserving editorial text',
    () {
      final local = DateTime(2026, 12, 14, 23, 45);
      final utc = local.toUtc().toIso8601String();
      expect(
        localScheduleCells([
          utc.substring(0, 10),
          '${utc.substring(11, 16)} UTC',
          'Round 4',
        ]),
        ['2026-12-14', '23:45', 'Round 4'],
      );
      for (final entry in [
        ['2026-12-15', '15:00 CET', 'Opening'],
        ['2026-12-15', '', 'TBD'],
        ['', '', 'Round 3'],
      ]) {
        expect(localScheduleCells(entry), same(entry));
      }
    },
  );

  test('all categories and periods retain filters, search, day and page', () {
    expect(parseEventDirectory(Uri.parse('/events')), defaultEventDirectory);
    expect(defaultEventDirectory.filter, EventDirectoryFilter.all);
    expect(defaultEventDirectory.period, EventPeriod.current);
    for (final period in EventPeriod.values) {
      for (final category in EventDirectoryFilter.values) {
        final selection = (
          filter: category,
          period: period,
          query: 'São Paulo',
          date: '2026-12-14',
          month: null,
          page: 2,
        );
        expect(parseEventDirectory(eventDirectoryUri(selection)), selection);
      }
    }
  });

  test('old directory responses distinguish rest days and future starts', () {
    final noon = DateTime.utc(2026, 12, 14, 12);
    final data = {
      'groups': [
        {
          'title': 'Upcoming',
          'cards': [
            {
              'slug': 'rest',
              'title': 'Rest',
              'state': 'upcoming',
              'start': '2000-01-01',
              'end': '2999-01-01',
            },
            {
              'slug': 'future',
              'title': 'Future',
              'state': 'upcoming',
              'start': '2026-12-14',
              'startsAt': '2026-12-14T13:00:00Z',
            },
          ],
        },
      ],
    };
    expect(
      EventDirectoryPage.forPeriod(
        data,
        EventPeriod.current,
        now: noon,
      ).groups.values.single.single.slug,
      'rest',
    );
    expect(
      EventDirectoryPage.forPeriod(
        data,
        EventPeriod.upcoming,
        now: noon,
      ).groups.values.single.single.slug,
      'future',
    );
  });

  group('Events directory', () {
    setUpAll(loadPhoneFonts);
    final shots = Platform.environment['PHONE_SHOTS_DIR'];
    late List<Uri> requests;
    Future<ProviderContainer> mount(WidgetTester tester, Size size) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = size;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      requests = [];
      final client = MockClient((request) async {
        requests.add(request.url);
        final period = request.url.queryParameters['status'];
        final filter = request.url.queryParameters['filter'];
        final current = period == 'current';
        final upcoming = period == 'upcoming';
        Map<String, Object?> card(
          String name,
          String venue, {
          bool live = false,
          String? round,
          int? hours,
        }) => {
          'slug': name.toLowerCase().replaceAll(' ', '-'),
          'title': name,
          if (current) ...{
            'groupIds': [name, if (name == 'Zurich Open') 'zurich-b'],
            'maxAvgElo': switch (name) {
              'Norway Chess' => 2760,
              'Tata Steel Chess' => 2740,
              'London Chess Classic' => 2600,
              'Saint Louis Masters' => 2660,
              'Zurich Open' => 2400,
              'FIDE Open' => 2700,
              _ => 0,
            },
          },
          'state': live ? 'live' : period,
          'location': venue,
          'start':
              current
                  ? '2026-12-10'
                  : upcoming
                  ? '2026-12-20'
                  : '2026-11-16',
          'end':
              current
                  ? '2026-12-18'
                  : upcoming
                  ? '2026-12-26'
                  : '2026-11-25',
          'round': round,
          if (hours != null)
            'nextRoundAt':
                DateTime.now()
                    .toUtc()
                    .add(Duration(hours: hours, minutes: 26))
                    .toIso8601String(),
        };
        return http.Response(
          jsonEncode({
            'view': 'timeline',
            'groups': [
              if (current) ...[
                {
                  'title': 'Live now',
                  'cards': [
                    card(
                      filter == 'fide' ? 'FIDE Open' : 'Norway Chess',
                      'Stavanger, Norway',
                      live: true,
                      round: 'Round 6',
                    ),
                    card(
                      'London Chess Classic',
                      'London, England',
                      live: true,
                      round: 'Round 4',
                    ),
                  ],
                },
                {
                  'title': 'Playing later today',
                  'cards': [
                    card(
                      'Saint Louis Masters',
                      'St. Louis, USA',
                      round: 'Round 5',
                      hours: 2,
                    ),
                  ],
                },
                {
                  'title': 'Between rounds',
                  'cards': [
                    card(
                      'Tata Steel Chess',
                      'Wijk aan Zee, Netherlands',
                      round: 'Round 8',
                      hours: 17,
                    ),
                    card('Zurich Open', 'Zurich, Switzerland'),
                    for (int i = 1; i <= 10; i++)
                      card('Open ${i + 1}', 'Warsaw, Poland'),
                  ],
                },
              ] else if (upcoming)
                {
                  'title': 'Upcoming',
                  'cards': [
                    card('Prague Masters', 'Prague, Czechia'),
                    {
                      ...card('European Open', 'Madrid, Spain'),
                      'start': '2027-01-01',
                      'end': '2027-01-12',
                    },
                  ],
                }
              else
                {
                  'title': 'Past',
                  'cards': [
                    {
                      ...card('Paris Rapid', 'Paris, France'),
                      'end': '2026-12-03',
                    },
                    if (request.url.queryParameters['month'] == null)
                      card('Grand Swiss', 'Douglas, Isle of Man'),
                  ],
                },
            ],
          }),
          200,
        );
      });
      final container = ProviderContainer(
        overrides: [
          favoriteEventsProvider.overrideWith(_Stars.new),
          desktopEventsReaderProvider.overrideWithValue(
            DesktopEventsReader(client),
          ),
        ],
      );
      addTearDown(container.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: ThemeData.dark().copyWith(
              textTheme: ThemeData.dark().textTheme.apply(fontFamily: 'Geist'),
            ),
            home: Scaffold(
              backgroundColor: const Color(0xff090909),
              body: RepaintBoundary(
                key: phoneShotKey,
                child: CompactWebLayout(
                  enabled: true,
                  child: Column(
                    children: [
                      const Expanded(
                        child: DesktopEventsPane(tabId: 'directory'),
                      ),
                      if (isCompactWebViewport(size))
                        PhoneDock(
                          section: PhoneDockSection.events,
                          onHome: () {},
                          onEvents: () {},
                          onBotvinnik: () {},
                          onProfile: () {},
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      return container;
    }

    testWidgets(
      'phone swipes follow the finger, cancel, commit and keep scroll offsets',
      (tester) async {
        final container = await mount(tester, const Size(390, 664));
        expect(requests.single.queryParameters, {
          'view': 'timeline',
          'page': '0',
          'filter': 'all',
          'status': 'current',
        });
        expect(find.text('Norway Chess').hitTestable(), findsOneWidget);
        expect(find.text('Mon'), findsNothing);
        if (shots != null) {
          await capturePhoneShot(tester, shots, 'phone-current');
        }
        final original = tester.getCenter(find.text('Norway Chess'));
        final drag = await tester.startGesture(original);
        await drag.moveBy(const Offset(-78, 0));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 25));
        expect(
          tester.getCenter(find.text('Norway Chess')).dx,
          closeTo(original.dx - 78, 1),
        );
        expect(find.text('Prague Masters'), findsOneWidget);
        expect(
          container.read(eventDirectoryByTabProvider)['directory'],
          isNull,
        );
        await drag.moveBy(const Offset(65, 0));
        await drag.up();
        await tester.pumpAndSettle();
        expect(
          tester.getCenter(find.text('Norway Chess')).dx,
          closeTo(original.dx, 1),
        );
        await tester.drag(find.byType(CustomScrollView), const Offset(0, -355));
        await tester.pumpAndSettle();
        double offset() =>
            tester
                .state<ScrollableState>(find.byType(Scrollable).first)
                .position
                .pixels;
        final saved = offset();
        expect(saved, greaterThan(0));
        await tester.dragFrom(const Offset(305, 258), const Offset(-191, 0));
        await tester.pumpAndSettle();
        expect(find.text('Prague Masters').hitTestable(), findsOneWidget);
        expect(
          requests.where((r) => r.queryParameters['status'] == 'upcoming'),
          hasLength(1),
        );
        await tester.tap(find.text('Current'));
        await tester.pumpAndSettle();
        expect(offset(), closeTo(saved, 1));
        await tester.tap(find.text('Past'));
        await tester.pumpAndSettle();
        expect(find.text('Paris Rapid').hitTestable(), findsOneWidget);
        await tester.tap(find.text('Paris Rapid'));
        await tester.pump(const Duration(milliseconds: 240));
        await tester.pumpAndSettle();
        expect(
          container.read(desktopTabsProvider).active?.kind,
          TabKind.eventDetail,
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'phone Live first groups all events and keeps search, category and archive',
      (tester) async {
        final container = await mount(tester, const Size(320, 568));
        if (shots != null) await capturePhoneShot(tester, shots, 'phone-small');
        Finder action(String label) => find.byWidgetPredicate(
          (w) => w is PhoneGlassButton && w.label == label,
        );
        expect(find.text('Live now'), findsOneWidget);
        expect(action('Turn off Live first'), findsOneWidget);
        double top(String name) => tester.getTopLeft(find.text(name)).dy;
        final next = DateTime.now().add(const Duration(hours: 2, minutes: 26));
        final localHeading =
            next.day == DateTime.now().day
                ? 'Playing later today'
                : 'Playing tomorrow';
        expect(find.text(localHeading), findsOneWidget);
        expect(find.text('Norway Chess'), findsOneWidget);
        await tester.tap(find.text('Upcoming'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Current'));
        await tester.pumpAndSettle();
        expect(find.text(localHeading), findsOneWidget);
        expect(find.text('Live now'), findsOneWidget);
        // The last group can be below the small phone's layout cache.
        expect(find.textContaining('(UTC)'), findsNothing);
        if (shots != null) {
          await capturePhoneShot(tester, shots, 'phone-live');
        }
        // The fourth card starts below the viewport on the small phone.
        await tester.dragFrom(const Offset(155, 305), const Offset(0, -100));
        await tester.pumpAndSettle();
        expect(
          top('Tata Steel Chess'),
          greaterThan(top('London Chess Classic')),
        );
        expect(action('Search events').hitTestable(), findsNothing);
        expect(action('Turn off Live first').hitTestable(), findsNothing);
        await tester.dragFrom(const Offset(155, 305), const Offset(0, 60));
        await tester.pumpAndSettle();
        expect(action('Search events').hitTestable(), findsOneWidget);
        await tester.tap(action('Turn off Live first'));
        await tester.pumpAndSettle();
        expect(find.text('Live now'), findsNothing);
        expect(top('Tata Steel Chess'), lessThan(top('London Chess Classic')));
        await tester.tap(action('Search events'));
        await tester.pumpAndSettle();
        // The field opens ready to type: one tap, not two.
        expect(
          tester
              .widget<EditableText>(find.byType(EditableText))
              .focusNode
              .hasFocus,
          isTrue,
        );
        await tester.enterText(find.byType(EditableText), 'London');
        await tester.pump(const Duration(milliseconds: 340));
        await tester.pumpAndSettle();
        expect(requests.last.queryParameters['q'], 'London');
        await tester.tap(
          find.byWidgetPredicate(
            (w) => w is PhoneEventButton && w.label == 'Close search',
          ),
        );
        await tester.pumpAndSettle();
        expect(
          container.read(eventDirectoryByTabProvider)['directory']?.query,
          isEmpty,
        );
        expect(find.byType(EditableText), findsNothing);
        await tester.tap(find.text('Major Events'));
        await tester.pumpAndSettle();
        expect(find.text('Event Hub'), findsNothing);
        await tester.tap(find.text('All Events'));
        await tester.pumpAndSettle();
        expect(requests.last.queryParameters['filter'], 'fide');
        expect(requests.last.queryParameters['include'], 'broadcasts');
        expect(find.text('FIDE Open'), findsOneWidget);
        await tester.tap(find.text('Chess.com'));
        await tester.pump(const Duration(milliseconds: 240));
        await tester.pumpAndSettle();
        expect(container.read(desktopWebLocationProvider), '/events/chesscom');
      },
    );

    testWidgets(
      'Past and Upcoming have separate months while Current stays unfiltered',
      (tester) async {
        await mount(tester, const Size(320, 568));
        final picker = find.byType(EventMonthFilter);
        expect(picker, findsNothing);
        expect(find.text('Date'), findsNothing);
        Future<void> press(Finder target) async {
          await tester.tap(target);
          await tester.pumpAndSettle();
        }

        final now = DateTime.now().toUtc();
        final month = now.toIso8601String().substring(0, 7);
        const short = [
          'Jan',
          'Feb',
          'Mar',
          'Apr',
          'May',
          'Jun',
          'Jul',
          'Aug',
          'Sep',
          'Oct',
          'Nov',
          'Dec',
        ];
        await press(find.text('Past'));
        expect(
          tester.getTopLeft(find.text('December 2026')).dy,
          lessThan(tester.getTopLeft(find.text('November 2026')).dy),
        );
        expect(find.text('Paris Rapid'), findsOneWidget);
        if (shots != null) await capturePhoneShot(tester, shots, 'phone-past');
        await press(picker);
        expect(find.text('Today'), findsNothing);
        await press(find.text(short[now.month - 1]));
        expect(requests.last.queryParameters['month'], month);
        expect(requests.last.queryParameters['date'], isNull);
        expect(requests.last.queryParameters['status'], 'past');
        expect(find.text('Grand Swiss'), findsNothing);
        if (shots != null) {
          await capturePhoneShot(tester, shots, 'phone-past-selected');
        }
        await press(find.text('Current'));
        expect(picker, findsNothing);
        expect(find.text('Norway Chess'), findsOneWidget);
        await press(find.text('Upcoming'));
        expect(find.text('Month'), findsOneWidget);
        expect(requests.last.queryParameters['month'], isNull);
        expect(
          tester.getTopLeft(find.text('December 2026')).dy,
          lessThan(tester.getTopLeft(find.text('January 2027')).dy),
        );
        await press(find.text('Past'));
        expect(tester.widget<EventMonthFilter>(picker).month, month);
        await press(picker);
        await press(find.text('All months'));
        expect(tester.widget<EventMonthFilter>(picker).month, isNull);
        expect(find.text('November 2026'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('active events update at the top and leave a reader in place', (
      tester,
    ) async {
      await mount(tester, const Size(390, 664));
      await tester.pump(const Duration(minutes: 1));
      await tester.pumpAndSettle();
      expect(requests, hasLength(2));
      await tester.drag(find.byType(CustomScrollView), const Offset(0, -300));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(minutes: 1));
      await tester.pumpAndSettle();
      expect(requests, hasLength(2));
      // Scrolled, the periods sit in the folded bar.
      await tester.tap(find.text('Past').hitTestable());
      await tester.pumpAndSettle();
      await tester.pump(const Duration(minutes: 1));
      await tester.pumpAndSettle();
      expect(requests, hasLength(3));
    });
    testWidgets(
      'a wide search is still visible when compact and with the keyboard',
      (tester) async {
        await mount(tester, const Size(1140, 720));
        await tester.enterText(find.byType(EditableText), 'Winter');
        await tester.pump(const Duration(milliseconds: 320));
        await tester.pumpAndSettle();
        tester.view.physicalSize = const Size(670, 340);
        await tester.pumpAndSettle();
        expect(find.text('Winter'), findsOneWidget);
        await tester.tap(find.byType(EditableText));
        await tester.pump();
        tester.view.viewInsets = const FakeViewPadding(bottom: 160);
        addTearDown(tester.view.resetViewInsets);
        await tester.pumpAndSettle();
        expect(find.text('Winter'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
    testWidgets(
      'stars and favorite players rank ahead of live broadcasts without a refetch',
      (tester) async {
        final container = await mount(tester, const Size(390, 760));
        await tester.tap(
          find.byWidgetPredicate(
            (w) => w is PhoneGlassButton && w.label == 'Turn off Live first',
          ),
        );
        await tester.pumpAndSettle();
        double top(String name) => tester.getTopLeft(find.text(name)).dy;
        expect(top('Norway Chess'), lessThan(top('Zurich Open')));
        container
            .read(eventFavoritePlayersCacheProvider.notifier)
            .updateCache(
              'London Chess Classic',
              const EventFavoritePlayers(count: 1, fideIds: [1]),
            );
        await tester.pumpAndSettle();
        expect(top('London Chess Classic'), lessThan(top('Norway Chess')));
        (container.read(favoriteEventsProvider.notifier) as _Stars).star(
          'zurich-b',
        );
        await tester.pumpAndSettle();
        expect(top('Zurich Open'), lessThan(top('London Chess Classic')));
        expect(requests, hasLength(1));
      },
    );
    testWidgets('wide categories and periods work independently', (
      tester,
    ) async {
      final container = await mount(tester, const Size(1280, 800));
      if (shots != null) await capturePhoneShot(tester, shots, 'wide-current');
      expect(find.text('Live now'), findsOneWidget);
      expect(find.text('Between rounds'), findsOneWidget);
      await tester.tap(find.text('Live first'));
      await tester.pumpAndSettle();
      expect(find.text('Between rounds'), findsNothing);
      expect(requests, hasLength(1));
      expect(find.text('Major Events'), findsOneWidget);
      expect(find.text('All Events'), findsOneWidget);
      expect(find.text('Event Hub'), findsNothing);
      expect(find.text('Date'), findsNothing);
      expect(find.byType(EventMonthFilter), findsNothing);
      await tester.tap(find.text('All Events'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Upcoming'));
      await tester.pumpAndSettle();
      expect(find.byType(EventMonthFilter), findsOneWidget);
      expect(find.text('January 2027'), findsOneWidget);
      expect(requests.last.queryParameters['filter'], 'fide');
      expect(requests.last.queryParameters['include'], 'broadcasts');
      expect(requests.last.queryParameters['status'], 'upcoming');
      expect(
        container.read(eventDirectoryByTabProvider)['directory']?.period,
        EventPeriod.upcoming,
      );
      expect(find.text('Prague Masters'), findsOneWidget);
      expect(find.text('Norway Chess'), findsNothing);
    });
  });

  test(
    'directory months round trip, malformed values and Current are unfiltered',
    () {
      const path =
          '/events?filter=hubs&status=past&q=Open&month=2024-02&page=2';
      expect(
        eventDirectoryUri(parseEventDirectory(Uri.parse(path))).toString(),
        path.replaceFirst('filter=hubs', 'filter=all'),
      );
      for (final month in [
        '2024-13',
        '2024-00',
        '0000-07',
        '2024-1',
        '2024-10-01',
      ]) {
        expect(
          parseEventDirectory(Uri.parse('/events?month=$month')),
          defaultEventDirectory,
        );
      }
      expect(
        parseEventDirectory(Uri.parse('/events?status=current&month=2024-01')),
        defaultEventDirectory,
      );
      final old = parseEventDirectory(
        Uri.parse('/events?date=2001-11-08&month=2024-01'),
      );
      expect(old.month, isNull);
      expect(old.date, '2001-11-08');
    },
  );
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

  test('roster aliases open the same player list and share /players', () {
    const path = '/events/cup/players?edition=2026&tour=A';
    final players = parseEventLocation(Uri.parse(path))!;
    for (final alias in [
      '/events/cup/roster?edition=2026&tour=A',
      '$path&tab=roster',
    ]) {
      final location = parseEventLocation(Uri.parse(alias))!;
      expect(location, players);
      expect(location.isPlayerList, isTrue);
      expect(eventLocationUri(location).toString(), path);
    }
  });

  test('dedicated event paths reopen the same panel as old query links', () {
    for (final (section, tab) in [
      ('games', 'board-prizes'),
      ('games', 'players'),
      ('games', 'standings'),
      ('games', 'bracket'),
    ]) {
      const filters = 'edition=2026&tour=A&round=R1&combined=1';
      final legacy =
          parseEventLocation(
            Uri.parse('/events/cup/$section?$filters&tab=$tab'),
          )!;
      final view = tab == 'players' ? 'player-standings' : tab;
      final canonical = '/events/cup/$view?$filters';
      expect(eventLocationUri(legacy).toString(), canonical);
      expect(parseEventLocation(Uri.parse(canonical)), legacy);
      expect(parseEventLocation(Uri.parse('$canonical&tab=players')), legacy);
    }
  });

  test('website event sections preserve edition, tour, round and coverage', () {
    const path =
        '/events/open~TourId/games?edition=2026&tour=TourId&round=R1&tab=bracket';
    final location = parseEventLocation(Uri.parse(path))!;
    const canonical =
        '/events/open~TourId/bracket?edition=2026&tour=TourId&round=R1';
    expect(eventLocationUri(location).toString(), canonical);
    expect(parseEventLocation(Uri.parse(canonical)), location);
    final games = selectEventSection(location, EventSection.games);
    expect(eventCoverageLocation(games, 'bracket'), location);
    expect(eventLocationUri(games).path, '/events/open~TourId/games');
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
      'Bracket',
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
      expect(
        next.round,
        {EventSection.games, EventSection.players}.contains(next.section)
            ? 'R1'
            : null,
      );
      if (tab.label == 'Board Prizes') {
        expect(eventLocationUri(next).path, '/events/cup/board-prizes');
      }
      if (tab.label == 'About') expect(next.section, EventSection.about);
      if (tab.label == 'Games') expect(next.coverage, isNull);
      if (tab.label == 'Standings') {
        expect(next.section, EventSection.players);
        expect(eventLocationUri(next).path, '/events/cup/standings');
      }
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
      expect(container.read(desktopWebLocationProvider), '/');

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

  test('Chess.com overview and supported editions open in the app', () {
    expect(
      desktopAttachmentLocation(
        Uri.parse('https://chessever.com/events/chesscom'),
      )!.website,
      isFalse,
    );
    expect(
      desktopAttachmentLocation(
        Uri.parse(
          'https://chessever.com/events/chesscom/editions/titled-tuesday-2026-12-01',
        ),
      )!.website,
      isFalse,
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
        Uri.parse('/broadcast/old-open/TourId?tab=standings'),
        container,
      ),
      isTrue,
    );
    expect(
      container.read(desktopWebLocationProvider),
      '/events/new-open/standings?edition=2026&tour=TourId',
    );
    expect(
      await openDesktopWebLocation(
        Uri.parse('/broadcast/old-open/TourId/round/R1?tab=standings'),
        container,
      ),
      isTrue,
    );
    expect(
      container.read(desktopWebLocationProvider),
      '/events/new-open/standings?edition=2026&tour=TourId&round=R1',
    );
  });

  testWidgets('a failed Major Events query can continue in All Events', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1440, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final client = MockClient((request) async {
      final params = request.url.queryParameters;
      if (params['filter'] == 'fide') {
        expect(params['q'], 'Winter');
        expect(params['status'], 'current');
        return directoryResponse('Winter open');
      }
      return http.Response('', 503);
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
    await tester.enterText(find.byType(EditableText), 'Winter');
    await tester.pump(const Duration(milliseconds: 310));
    await tester.pumpAndSettle();
    expect(find.text('Try again'), findsOneWidget);
    await tester.tap(find.text('Browse All Events'));
    await tester.pumpAndSettle();
    expect(find.text('Winter open'), findsOneWidget);
    expect(find.text('Browse All Events'), findsNothing);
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
    bool enterGame = false,
    bool startBroadcast = false,
    EventSection? openEarly,
    bool slowStandings = false,
    bool failCatalog = false,
    List<String>? directoryGroups,
    _OpeningHint? hint,
    Duration catalogDelay = const Duration(milliseconds: 240),
    bool holdPrimary = false,
  }) async {
    await tester.binding.setSurfaceSize(
      phone ? const Size(320, 568) : const Size(1440, 1000),
    );
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final live = StreamController<List<String>>.broadcast();
    addTearDown(live.close);
    final resolver = Completer<http.Response>();
    var catalog = Completer<http.Response>();
    final scores = Completer<http.Response>();
    final requests = <(String, String?)>[];
    final detailQueries = <Map<String, String>>[];
    final groupRequests = <String>[];
    final tourRequests = <String>[];
    final directory = directoryGroups != null;
    const delay = Duration(milliseconds: 240);
    final slowCatalog = catalogDelay > delay;
    final rounds = _EventRounds(delay: slowCatalog ? delay : null);
    final primary = holdPrimary ? Completer<void>() : null;
    final shots = Platform.environment['EVENT_BOARD_SHOTS_DIR'];
    if (shots != null) await tester.runAsync(loadPhoneFonts);
    Future<void> unmountBoards() async {
      await tester.pumpWidget(const SizedBox.shrink());
      // Let the round picker finish its existing scroll-attachment retries.
      for (var retry = 0; retry < 10; retry++) {
        await tester.pump(const Duration(seconds: 1));
      }
    }

    final group = GroupBroadcast(
      id: 'league-group',
      createdAt: DateTime.utc(2025),
      dateStart: startBroadcast ? DateTime.utc(2100) : null,
      name: 'League',
      search: const [],
    );
    final alternate = GroupBroadcast(
      id: 'official-tour',
      createdAt: group.createdAt,
      name: 'Official',
      search: const [],
    );
    Tour membership(String id, String groupId, {bool sibling = false}) => Tour(
      id: id,
      name: sibling ? 'League Masters' : 'League Open',
      slug:
          sibling && hint != _OpeningHint.duplicateSlug
              ? 'league-masters'
              : hint == null || hint == _OpeningHint.wrongSlug
              ? id
              : 'league',
      avgElo: sibling ? 2600 : 2100,
      info: const TourInfo(format: 'Double round robin', tc: '10+5'),
      createdAt: DateTime.utc(2025),
      url: '',
      tier: 1,
      dates: [DateTime.utc(2025)],
      players: const [],
      groupBroadcastId: groupId,
      isMirror:
          hint == _OpeningHint.mirror ||
          (sibling && hint == _OpeningHint.mirroredSibling),
    );
    final multi = const {
      _OpeningHint.verifiedSecond,
      _OpeningHint.unverifiedSecond,
      _OpeningHint.changedSectionCount,
      _OpeningHint.duplicateSlug,
      _OpeningHint.duplicateId,
      _OpeningHint.mixedGroups,
      _OpeningHint.mirroredSibling,
    }.contains(hint);
    final tour = membership('league-open', group.id);
    final correction = hint == _OpeningHint.corrected;
    final selectRound = hint == _OpeningHint.selectRound;
    final selected = correction ? membership(alternate.id, alternate.id) : tour;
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
    if (selectRound) {
      boards.add(
        boards.first.copyWith(
          id: 'latest-board',
          roundId: 'latest',
          roundSlug: 'latest',
        ),
      );
    }
    if (correction) {
      boards.add(
        boards.first.copyWith(
          id: 'official-board',
          tourId: selected.id,
          tourSlug: selected.slug,
        ),
      );
    }
    final container = ProviderContainer(
      overrides: [
        if (directory) favoriteEventsProvider.overrideWith(_Stars.new),
        desktopEventsReaderProvider.overrideWithValue(
          DesktopEventsReader(
            MockClient((request) {
              if (request.url.path.endsWith('/resolve')) return resolver.future;
              if (request.url.path.endsWith('/directory')) {
                final age = hint == _OpeningHint.stale ? 61 : 0;
                return Future.value(
                  http.Response(
                    jsonEncode({
                      'view': 'timeline',
                      if (hint != null && hint != _OpeningHint.noTimestamp)
                        'renderedAt':
                            DateTime.now()
                                .subtract(Duration(seconds: age))
                                .millisecondsSinceEpoch,
                      'groups': [
                        {
                          'title': 'Live now',
                          'cards': [
                            {
                              'title': 'League',
                              'slug': 'league',
                              'state':
                                  hint == _OpeningHint.betweenRounds
                                      ? 'current'
                                      : 'live',
                              'groupIds': directoryGroups,
                              if (hint == _OpeningHint.edition)
                                'editionId': 'old',
                              if (multi &&
                                  hint != _OpeningHint.unverifiedSecond)
                                'openingGroupSize': 2,
                              if (hint != null &&
                                  hint != _OpeningHint.unverifiedSecond)
                                'openingTourId': switch (hint) {
                                  _OpeningHint.wrongTour => alternate.id,
                                  _OpeningHint.malformed => [tour.id],
                                  _ => tour.id,
                                },
                            },
                          ],
                        },
                      ],
                    }),
                    200,
                  ),
                );
              }
              final query = request.url.queryParameters;
              detailQueries.add(query);
              return slowStandings && query['section'] == 'players'
                  ? scores.future
                  : catalog.future;
            }),
          ),
        ),
        groupBroadcastRepositoryProvider.overrideWithValue(
          _WaitingEventGroup(
            Future.value(group),
            onLookup: directory ? groupRequests.add : null,
            primary: primary?.future,
            alternate: correction ? alternate : null,
            lookupDelay:
                hint == _OpeningHint.slowGroup
                    ? const Duration(milliseconds: 1200)
                    : delay,
          ),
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
        initialGroupToursProvider.overrideWith((_, id) async {
          tourRequests.add(id);
          if (directory) await Future<void>.delayed(delay);
          if (id == alternate.id && correction) return [selected];
          if (id != group.id) return <Tour>[];
          return [
            // A different section leads by rating. Its boards must never
            // be requested just because it appears first.
            if (multi && hint != _OpeningHint.changedSectionCount)
              membership(
                hint == _OpeningHint.duplicateId ? tour.id : alternate.id,
                hint == _OpeningHint.mixedGroups ? alternate.id : group.id,
                sibling: true,
              ),
            hint == _OpeningHint.wrongGroup
                ? membership(tour.id, alternate.id)
                : tour,
            if (hint == _OpeningHint.multipleTours)
              membership(alternate.id, group.id),
          ];
        }),
        roundRepositoryProvider.overrideWithValue(rounds),
        gamesLocalStorage.overrideWith(
          (ref) => _RecordedEventBoards(
            ref,
            requests,
            boards: boards,
            delay: directory ? delay : null,
          ),
        ),
        liveRoundsIdProvider.overrideWith((_) => Stream.value(const ['first'])),
        liveTourIdProvider.overrideWith(
          (_) => startBroadcast ? live.stream : Stream.value([tour.id]),
        ),
        shouldStreamProvider.overrideWith((_) => false),
      ],
    );
    addTearDown(container.dispose);
    final location =
        parseEventLocation(Uri.parse('/events/league/games?tour=league-open'))!;
    final origin = container.read(desktopWebLocationProvider);
    const provisional = '/broadcast/league/league-group';
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme:
              shots == null
                  ? null
                  : ThemeData.dark().copyWith(
                    textTheme: ThemeData.dark().textTheme.apply(
                      fontFamily: 'Geist',
                    ),
                  ),
          home: Scaffold(
            body: CompactWebLayout(
              enabled: phone,
              child: Consumer(
                builder: (_, ref, _) {
                  final tab = ref.watch(desktopTabsProvider).active;
                  if (tab?.kind == TabKind.eventDetail) {
                    final pane = DesktopEventDetailPane(tabId: tab!.id);
                    if (shots == null) return pane;
                    return RepaintBoundary(
                      key: phoneShotKey,
                      child: ColoredBox(
                        color: const Color(0xff141416),
                        child: pane,
                      ),
                    );
                  }
                  if (directory) {
                    return const DesktopEventsPane(tabId: 'directory');
                  }
                  return TextButton(
                    onPressed: () {
                      setActiveTournament(
                        ref,
                        GroupEventCardModel.fromGroupBroadcast(group, [
                          if (!startBroadcast) group.id,
                        ]),
                      );
                    },
                    child: const Text('Open from Home'),
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
    if (directory) await tester.pumpAndSettle();
    final start = tester.binding.clock.now();
    final signals = <WebBoardSignal>[];
    Duration? firstPaint;
    if (slowCatalog) {
      WebBoardSignal.debugSink = (signal) {
        signals.add(signal);
        if (signal == WebBoardSignal.ready) {
          firstPaint = tester.binding.clock.now().difference(start);
        }
        return true;
      };
      addTearDown(() => WebBoardSignal.debugSink = null);
    }
    await tester.tap(find.text(directory ? 'League' : 'Open from Home'));
    final tabId = container.read(desktopTabsProvider).activeId!;
    final shimmer =
        phone
            ? find.byWidgetPredicate((w) => w is PhoneEventHeader && w.loading)
            : find.byKey(const ValueKey('event-tabs-shimmer'));
    final board = find.byWidgetPredicate(
      (widget) =>
          widget is LiveDesktopGameCard && widget.game.gameId == 'early-board',
    );
    if (primary != null) {
      await tester.pump();
      await tester.pump();
      expect(
        rounds.requests,
        1,
        reason: 'A single section can prepare its rounds',
      );
      expect(requests, isEmpty, reason: 'Games wait for the primary tour');
      primary.complete();
    }
    if (directory) {
      final early =
          hint == _OpeningHint.fresh ||
          hint == _OpeningHint.verifiedSecond ||
          hint == _OpeningHint.slowGroup ||
          selectRound ||
          correction;
      const frame = Duration(milliseconds: 16);
      http.Response directoryDetails() => http.Response(
        jsonEncode({
          'card': {'slug': 'league', 'title': 'League', 'state': 'live'},
          'sections': ['about', 'games'],
          'initialSection': 'games',
          'tour': selected.id,
          'tours': [
            if (multi) {'id': alternate.id, 'title': 'League Masters'},
            {'id': selected.id, 'title': selected.name},
          ],
          'rounds': [
            {'id': 'first', 'slug': 'first', 'title': 'Round 1'},
            if (selectRound)
              {'id': 'latest', 'slug': 'latest', 'title': 'Round 2'},
          ],
        }),
        200,
      );

      Future<void> waitForBoard(Finder card) async {
        for (var i = 0; i < 100 && card.hitTestable().evaluate().isEmpty; i++) {
          await tester.pump(frame);
          if (requests.isNotEmpty) {
            await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 10)),
            );
          }
        }
        expect(card.hitTestable(), findsOneWidget);
      }

      await tester.pump();
      if (early) {
        // The card alone cannot trigger a games read before membership.
        await tester.pump(delay - frame);
        expect(requests, isEmpty);
        await tester.pump(frame);
      } else {
        await tester.pump(delay);
      }
      Element? earlyPane;
      if (early) {
        // Hold the catalog open past the usual slow loading message.
        if (hint == _OpeningHint.slowGroup) {
          for (var i = 0; i < 32; i++) {
            await tester.pump(frame);
          }
          expect(requests, [
            (tour.id, 'first'),
          ], reason: 'The group title should not block reading games');
        }
        await waitForBoard(board);
        final elapsed = tester.binding.clock.now().difference(start);
        expect(firstPaint, elapsed);
        expect(
          elapsed,
          lessThan(delay * (hint == _OpeningHint.slowGroup ? 7 : 4)),
        );
        debugPrint(
          'Events opening hint ${hint!.name} (${catalogDelay.inMilliseconds}ms catalog, '
          'phone: $phone) ${elapsed.inMilliseconds}ms to playable board',
        );
        earlyPane = tester.element(find.byType(TournamentDetailPane));
        if (shots != null && hint == _OpeningHint.verifiedSecond) {
          await capturePhoneShot(
            tester,
            shots,
            phone ? 'phone-multi' : 'desktop-multi',
          );
        }
        await tester.pump(catalogDelay - elapsed);
        expect(catalog.isCompleted, isFalse);
        expect(board.hitTestable(), findsOneWidget);
        expect(signals, [WebBoardSignal.start, WebBoardSignal.ready]);
        expect(requests, [(tour.id, 'first')]);
        expect(container.read(desktopWebLocationProvider), '/events/league');
        expect(container.read(eventCanonicalizationProvider), isNull);
        expect(detailQueries, [
          {'slug': 'league'},
        ]);
        if (selectRound) {
          final original = catalog;
          catalog = Completer<http.Response>();
          final picker = container.read(gamesAppBarProvider).requireValue;
          final latest = picker.gamesAppBarModels.singleWhere(
            (round) => round.id == 'latest',
          );
          container.read(gamesAppBarProvider.notifier).select(latest);
          const url = '/events/league/games?round=latest';
          for (var i = 0; i < 4; i++) {
            await tester.pump(frame);
            expect(
              tester.element(find.byType(TournamentDetailPane)),
              same(earlyPane),
            );
          }
          expect(container.read(desktopWebLocationProvider), url);
          expect(detailQueries, [
            {'slug': 'league'},
            {'slug': 'league', 'section': 'games', 'round': 'latest'},
          ]);
          original.complete(http.Response('', 404));
          await tester.pump(frame);
          expect(
            tester.element(find.byType(TournamentDetailPane)),
            same(earlyPane),
          );
          catalog.complete(directoryDetails());
          for (var i = 0; i < 6; i++) {
            await tester.pump(frame);
            expect(
              tester.element(find.byType(TournamentDetailPane)),
              same(earlyPane),
            );
          }
          expect(container.read(desktopWebLocationProvider), url);
          expect(container.read(userSelectedRoundProvider)?.id, 'latest');
          expect(
            container.read(gamesAppBarProvider).valueOrNull?.selectedId,
            'latest',
          );
          expect(requests, [(tour.id, 'first')]);
          expect(signals, [WebBoardSignal.start, WebBoardSignal.ready]);
          await unmountBoards();
          return;
        }
      } else if (hint != null && hint != _OpeningHint.unverifiedSecond) {
        // Reject untrusted hints after allowing membership, metadata and
        // rounds to resolve, even when the only available tour is live.
        for (var i = 0; i < 8; i++) {
          await tester.pump(delay);
        }
        expect(detailQueries, [
          {
            'slug': 'league',
            if (hint == _OpeningHint.edition) 'edition': 'old',
          },
        ]);
        expect(signals, [WebBoardSignal.start]);
        expect(requests, isEmpty);
        expect(board, findsNothing);
        catalog.complete(http.Response('', 404));
        await tester.pump();
        await tester.pump();
        expect(find.text('Event not found.'), findsOneWidget);
        expect(requests, isEmpty);
        await unmountBoards();
        return;
      } else if (slowCatalog) {
        // Give the 240 ms membership and round lookups enough frames to
        // complete while the server is still deciding which tour to show.
        final remaining = catalogDelay - delay;
        for (var frame = 0; frame < remaining.inMilliseconds ~/ 16; frame++) {
          await tester.pump(const Duration(milliseconds: 16));
        }
        expect(rounds.requests, multi ? 0 : 1);
        expect(groupRequests, [group.id]);
        expect(signals, [WebBoardSignal.start]);
      }
      if (!early) {
        expect(requests, isEmpty, reason: 'Only the catalog can pick the tour');
      }
      catalog.complete(directoryDetails());
      if (early) {
        for (var i = 0; i < 8; i++) {
          await tester.pump(frame);
          if (!correction) {
            expect(board.hitTestable(), findsOneWidget);
            expect(
              tester.element(find.byType(TournamentDetailPane)),
              same(earlyPane),
            );
          }
        }
        if (correction) {
          await waitForBoard(
            find.byWidgetPredicate(
              (widget) =>
                  widget is LiveDesktopGameCard &&
                  widget.game.gameId == 'official-board',
            ),
          );
          expect(board, findsNothing);
        } else {
          expect(rounds.requests, 1);
        }
        expect(signals, [WebBoardSignal.start, WebBoardSignal.ready]);
        expect(container.read(eventCanonicalizationProvider), (
          tabId: tabId,
          from: '/events/league',
          to: '/events/league/games',
        ));
      } else {
        await waitForBoard(board);
      }
      final elapsed = tester.binding.clock.now().difference(start);
      if (!early) {
        debugPrint(
          'Events to playable board (${catalogDelay.inMilliseconds}ms catalog, '
          'phone: $phone, groups: $directoryGroups) '
          '${elapsed.inMilliseconds}ms, groups $groupRequests, tours $tourRequests, games $requests',
        );
      }
      expect(requests, [
        (tour.id, 'first'),
        if (correction) (selected.id, 'first'),
      ]);
      expect(tourRequests.where((id) => id == group.id), hasLength(1));
      final verified = directoryGroups.singleOrNull == group.id;
      expect(groupRequests, [
        verified ? group.id : tour.id,
        if (correction) selected.id,
      ]);
      // Count virtual frames only. Allow time to mount and lay out the
      // board, but never an additional serial network stage.
      if (slowCatalog && !early) {
        expect(rounds.requests, 1);
        expect(elapsed, lessThan(catalogDelay + delay * (multi ? 3 : 2)));
        if (catalogDelay < const Duration(seconds: 2)) {
          expect(elapsed, lessThan(const Duration(seconds: 2)));
        }
        expect(signals, [
          WebBoardSignal.start,
          WebBoardSignal.details,
          WebBoardSignal.ready,
        ]);
        expect(
          firstPaint,
          elapsed,
          reason: 'Only the first tappable board counts',
        );
      } else if (!slowCatalog) {
        expect(elapsed, lessThan(delay * (verified ? 3 : 4)));
      }
      if (shots != null && verified && !slowCatalog) {
        await tester.pump(const Duration(milliseconds: 450));
        await capturePhoneShot(
          tester,
          shots,
          phone ? 'phone-board' : 'desktop-board',
        );
      }
      expect(
        container.read(desktopWebLocationProvider),
        '/events/league/games',
      );
      expect(detailQueries, [
        {'slug': 'league'},
      ], reason: 'Normalizing the URL to Games must reuse the event response');
      if (slowCatalog && !early) {
        catalog = Completer<http.Response>();
        openEventLocation(
          container,
          parseEventLocation(Uri.parse('/events/league/games?round=latest'))!,
        );
        await tester.pump();
        await tester.pump();
        expect(detailQueries, hasLength(2));
        expect(detailQueries.last, {
          'slug': 'league',
          'section': 'games',
          'round': 'latest',
        }, reason: 'An explicit round needs its own response');
        expect(
          container.read(desktopWebLocationProvider),
          '/events/league/games?round=latest',
        );
        catalog.complete(http.Response('', 404));
        await tester.pump();
        await tester.pump();
        expect(board, findsNothing);
        expect(find.text('Event not found.'), findsOneWidget);
        expect(detailQueries, hasLength(2));
        expect(signals, hasLength(3));
      }
      await unmountBoards();
      return;
    }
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
    expect(shimmer, findsNothing);
    expect(find.text('About').hitTestable(), findsOneWidget);
    expect(
      find.text(startBroadcast ? 'Players' : 'Standings').hitTestable(),
      findsOneWidget,
    );
    expect(find.text('News'), findsNothing);

    expect(resolver.isCompleted, isFalse);
    // The address bar shows the event with the click, before either
    // website response: the group's broadcast link, replaced later.
    expect(origin, isNot(startsWith('/broadcast/')));
    expect(container.read(desktopWebLocationProvider), provisional);
    expect(container.read(eventLocationByTabProvider)[tabId], isNull);
    if (openEarly != null) {
      Future<void> render() async {
        for (var frame = 0; frame < 15; frame++) {
          await tester.pump(const Duration(milliseconds: 40));
        }
      }

      final standings = openEarly == EventSection.players;
      if (phone && standings) {
        await tester.dragFrom(const Offset(260, 270), const Offset(-170, 0));
      } else {
        await tester.tap(find.text(standings ? 'Standings' : openEarly.label));
      }
      await render();
      void checkContent() {
        expect(shimmer, findsNothing);
        if (standings) {
          expect(find.byType(TournamentGamesView), findsNothing);
          if (phone) expect(find.byType(PhoneStandingRow), findsNWidgets(2));
          expect(
            container.read(tournamentDetailSegmentByTabIdProvider(tabId)),
            TournamentDetailSegment.standings,
          );
        } else {
          expect(
            find.text(
              openEarly == EventSection.about ? 'Double round robin' : 'latest',
            ),
            findsWidgets,
          );
        }
      }

      checkContent();
      expect(container.read(desktopWebLocationProvider), switch (openEarly) {
        EventSection.about => '$provisional?tab=about',
        EventSection.players ||
        EventSection.results => '$provisional?tab=standings',
        EventSection.schedule => '$provisional?tab=schedule',
        _ => startsWith(provisional),
      });
      resolver.complete(
        http.Response('{"path":"/events/league/games?tour=league-open"}', 200),
      );
      await render();
      checkContent();
      final path =
          '/events/league/${standings ? 'standings' : openEarly.name}?tour=league-open';
      expect(container.read(desktopWebLocationProvider), path);
      catalog.complete(
        http.Response(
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
            'tour': tour.id,
            'rounds': [
              {'id': 'first', 'slug': 'first', 'title': 'First'},
            ],
            'entries': [
              {'title': 'From catalog'},
            ],
          }),
          200,
        ),
      );
      await render();
      expect(container.read(desktopWebLocationProvider), path);
      if (standings) {
        checkContent();
      } else {
        expect(find.text('From catalog'), findsOneWidget);
      }
      expect(requests, [(tour.id, 'first')]);
      await unmountBoards();
      return;
    }
    if (enterGame) {
      expect(preserveOpeningEventForBack(container, 'another-tour'), isFalse);
      expect(preserveOpeningEventForBack(container, tour.id), isTrue);
      await Future<void>.value();
      final tabs = container.read(desktopTabsProvider.notifier);
      tabs.navigateActive(TabKind.board);
      resolver.complete(http.Response('{"path":"/events/league/games"}', 200));
      await tester.pump();
      expect(container.read(desktopTabsProvider).active?.kind, TabKind.board);
      tabs.goBack();
      expect(container.read(eventPreviewByTabProvider)[tabId], isNull);
      expect(
        container.read(desktopWebLocationProvider),
        '/events/league-open~league-open/games?tour=league-open',
      );
      await unmountBoards();
      return;
    }
    if (!phone) {
      container.read(userSelectedRoundProvider.notifier).state = (
        id: 'first',
        userSelected: true,
      );
      await tester.pump();
      expect(
        container.read(desktopWebLocationProvider),
        '$provisional/round/first',
      );
    }
    resolver.complete(
      http.Response('{"path":"/events/league/games?tour=league-open"}', 200),
    );
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      expect(tester.element(gamesPane), same(mountedGames));
      expect(board.hitTestable(), findsOneWidget);
    }
    expect(
      container.read(eventLocationByTabProvider)[tabId]?.round,
      phone ? isNull : 'first',
    );
    expect(requests, [(tour.id, 'first')]);

    if (failCatalog) {
      catalog.complete(http.Response('', 503));
      await tester.pump();
      // Both automatic retries (after 1.5s, then 4s) fail too.
      await tester.pump(const Duration(milliseconds: 1550));
      await tester.pump(const Duration(milliseconds: 4050));
      await tester.pump();
      expect(tester.element(gamesPane), same(mountedGames));
      expect(board.hitTestable(), findsOneWidget);
      expect(find.textContaining('out of date'), findsOneWidget);
      catalog = Completer<http.Response>();
      await tester.tap(find.text('Try again'));
      await tester.pump();
      expect(tester.element(gamesPane), same(mountedGames));
    }
    catalog.complete(
      http.Response(
        jsonEncode({
          'card': {
            'slug': 'league',
            'title': 'League',
            'state': startBroadcast ? 'upcoming' : 'live',
          },
          if (startBroadcast)
            'entries': [
              {'title': 'Announced field', 'description': 'Invitation'},
            ],
          'sections': ['about', 'games', 'players', 'results', 'schedule'],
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
    if (slowStandings) {
      await tester.tap(find.text('Standings'));
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(scores.isCompleted, isFalse);
      expect(find.byType(PhoneStandingRow), findsNWidgets(2));
      final mounted = tester.element(gamesPane);
      scores.complete(await catalog.future);
      await tester.pump();
      await tester.pump();
      expect(tester.element(gamesPane), same(mounted));
      expect(find.byType(PhoneStandingRow), findsNWidgets(2));
      await unmountBoards();
      return;
    }
    if (startBroadcast) {
      expect(find.text('Standings'), findsNothing);
      expect(find.text('Players'), findsOneWidget);
      await tester.tap(find.text('Players'));
      Future<void> render() async {
        for (var i = 0; i < 15; i++) {
          await tester.pump(const Duration(milliseconds: 40));
        }
      }

      await render();
      final address = container.read(desktopWebLocationProvider);
      expect(
        address,
        phone
            ? '/events/league/players?tour=league-open'
            : '/events/league/players?tour=league-open&round=first',
      );
      expect(find.text('Announced field'), findsOneWidget);
      expect(container.read(desktopPageTitleProvider), 'League Players');
      live.add(['another-section']);
      await render();
      expect(find.text('Standings'), findsNothing);
      live.add([tour.id]);
      await render();
      expect(find.text('Announced field'), findsNothing);
      expect(find.text('Standings'), findsOneWidget);
      expect(find.text('Players'), findsNothing);
      expect(container.read(desktopPageTitleProvider), 'League Standings');
      final scoresUrl = address.replaceFirst('/players', '/standings');
      expect(container.read(desktopWebLocationProvider), scoresUrl);
      if (phone) expect(find.byType(PhoneStandingRow), findsNWidgets(2));
      live.add([]);
      await render();
      expect(find.text('Standings'), findsOneWidget);
      expect(container.read(desktopWebLocationProvider), scoresUrl);
      await unmountBoards();
      return;
    }
    if (phone) {
      final tabs =
          tester.widget<PhoneEventHeader>(find.byType(PhoneEventHeader)).tabs;
      expect(tabs.map((t) => t.label), [
        'About',
        'Games',
        'Standings',
        'Schedule',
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
        container.read(eventLocationByTabProvider)[tabId]?.section,
        EventSection.players,
      );
      await tester.pump(const Duration(milliseconds: 190));
      await tester.pump();
      expect(find.text('Schedule').hitTestable(), findsOneWidget);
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
        container.read(eventLocationByTabProvider)[tabId]?.section,
        EventSection.players,
      );
      final rowStart = tester.getCenter(rows.first);
      final drag = await tester.startGesture(rowStart);
      await drag.moveBy(const Offset(120, 2));
      await tester.pump();
      expect(tester.getCenter(rows.first).dx, closeTo(rowStart.dx + 120, 1));
      expect(
        container.read(eventLocationByTabProvider)[tabId]?.section,
        EventSection.players,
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
    } else {
      final toggle = find.byType(DesktopLiveGamesButton);
      final field = find.byType(DesktopSearchField);
      final magnifier = find.byKey(const ValueKey('event-games-search'));
      expect(find.text('All'), findsNothing);
      expect(find.text('Players'), findsNothing);
      expect(find.text('Results'), findsNothing);
      expect(field, findsOneWidget);
      expect(
        tester.getCenter(toggle).dy,
        lessThan(tester.getTopLeft(find.text('Games')).dy),
      );
      expect(
        tester.getCenter(toggle).dx,
        greaterThan(tester.getCenter(find.text('League')).dx),
      );
      for (final pressed in [true, false]) {
        await tester.tap(toggle);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        expect(tester.widget<DesktopLiveGamesButton>(toggle).pressed, pressed);
      }
      await tester.binding.setSurfaceSize(const Size(1060, 800));
      await tester.pump();
      expect(magnifier, findsOneWidget);
      await tester.tap(magnifier);
      await tester.pump();
      await tester.pump();
      expect(
        tester.widget<DesktopSearchField>(field).focusNode!.hasFocus,
        isTrue,
      );
      final input = find.descendant(
        of: field,
        matching: find.byType(TextField),
      );
      await tester.enterText(input, 'Early');
      await tester.binding.setSurfaceSize(const Size(1440, 900));
      await tester.pump();
      await tester.binding.setSurfaceSize(const Size(1060, 800));
      await tester.pump();
      expect(tester.widget<DesktopSearchField>(field).controller.text, 'Early');
      await tester.enterText(input, '');
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      await tester.pump();
      expect(magnifier, findsOneWidget);
    }
    await unmountBoards();
  }

  for (final phone in [false, true]) {
    for (final hint in _OpeningHint.values) {
      testWidgets(
        'Events opening hint ${hint.name} (phone: $phone)',
        (tester) => verifyEarlyBoards(
          tester,
          phone: phone,
          hint: hint,
          directoryGroups: [
            'league-group',
            if (hint == _OpeningHint.multipleGroups) 'other',
          ],
          catalogDelay: const Duration(milliseconds: 3200),
        ),
      );
    }
    for (final ms in [720, 1440, 3200]) {
      testWidgets(
        'Events prepare rounds during a slow catalog read (${ms}ms, phone: $phone)',
        (tester) => verifyEarlyBoards(
          tester,
          phone: phone,
          directoryGroups: ['league-group'],
          catalogDelay: Duration(milliseconds: ms),
        ),
      );
    }
    testWidgets(
      'Home prepares the sole section while verifying the primary tour (phone: $phone)',
      (tester) => verifyEarlyBoards(tester, phone: phone, holdPrimary: true),
    );
    for (final groups in [
      <String>[],
      ['league-group'],
      ['other', 'league-group'],
      ['stale'],
    ]) {
      testWidgets(
        'Events to playable board (phone: $phone, groups: $groups)',
        (tester) =>
            verifyEarlyBoards(tester, phone: phone, directoryGroups: groups),
      );
    }
    testWidgets(
      'Home boards survive a failed event lookup and retry (phone: $phone)',
      (tester) => verifyEarlyBoards(tester, phone: phone, failCatalog: true),
    );
    for (final section in [
      EventSection.about,
      EventSection.players,
      if (!phone) EventSection.schedule,
    ]) {
      testWidgets(
        'early ${section.name} before both website responses (phone: $phone)',
        (tester) => verifyEarlyBoards(tester, phone: phone, openEarly: section),
      );
    }
    testWidgets(
      'Players becomes Standings in place on broadcast start (phone: $phone)',
      (tester) => verifyEarlyBoards(tester, phone: phone, startBroadcast: true),
    );
  }

  testWidgets(
    'phone opens loaded standings while the player catalog is pending',
    (tester) => verifyEarlyBoards(tester, phone: true, slowStandings: true),
  );
  testWidgets(
    'Home boards and a selected round survive the URL and catalog handoffs',
    (tester) => verifyEarlyBoards(tester, phone: false),
  );
  testWidgets(
    'entering a game before the URL resolves keeps Back on the event',
    (tester) => verifyEarlyBoards(tester, phone: false, enterGame: true),
  );
  testWidgets(
    'phone keeps early boards mounted and swipes into event coverage',
    (tester) => verifyEarlyBoards(tester, phone: true),
  );

  testWidgets('changing sections keeps the desktop tournament heading height', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1440, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    Future<double> height({required bool games}) async {
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 1318,
              child: DesktopEventHero(
                title: '2026 North American Junior Championship',
                gameSelectorCount: 1,
                artwork: (width) => SizedBox(width: width, height: 99),
                details: const [SizedBox(height: 73)],
                selectors: [if (games) const SizedBox(width: 195, height: 44)],
                gamesControls:
                    games ? const SizedBox(width: 440, height: 38) : null,
              ),
            ),
          ),
        ),
      );
      return tester.getSize(find.byType(DesktopEventHero)).height;
    }

    final onGames = await height(games: true);
    expect(await height(games: false), onGames);
  });

  testWidgets('event selectors share the hero and tabs stay on one line', (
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
    expect(find.text('Results'), findsNothing);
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
        final input = find.descendant(
          of: picker,
          matching: find.byType(EditableText),
        );
        final field = tester.getSemantics(input).getSemanticsData();
        expect(field.label, contains(label));
        if (label == 'Round') expect(field.value, 'All rounds');
        final labelBounds = tester.getRect(find.text(label));
        final pickerBounds = tester.getRect(picker);
        expect(labelBounds.center.dy, closeTo(pickerBounds.top, 2));
        expect(labelBounds.left, greaterThan(pickerBounds.left));
        expect(labelBounds.center.dx, lessThan(pickerBounds.center.dx));
      }
    }

    for (final label in ['Edition', 'Section', 'Round']) {
      expect(tester.getCenter(find.text(label)).dy, lessThan(games.dy));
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
    expect(narrowRound.dy, lessThan(narrowGames.dy));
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
    final features = tester.binding.platformDispatcher;
    features.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(
      disableAnimations: true,
    );
    addTearDown(features.clearAccessibilityFeaturesTestValue);
    await tester.pumpAndSettle();
    expectBorderLabels();
    expect(tester.getCenter(roundPicker), narrowRound);
    await tester.tap(roundPicker);
    await tester.pumpAndSettle();
    expectFullOption(roundName);
    await tester.tap(find.text(roundName));
    await tester.pumpAndSettle();
    expect(
      container.read(desktopWebLocationProvider),
      '/events/league/player-standings?round=round-1',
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

  for (final phone in [false, true]) {
    testWidgets(
      'a shared Games link draws its header and sections before the catalog '
      '(phone: $phone)',
      (tester) async {
        await tester.binding.setSurfaceSize(
          phone ? const Size(375, 812) : const Size(1280, 800),
        );
        addTearDown(() => tester.binding.setSurfaceSize(null));
        resetEventStandingsMemory();
        var catalog = Completer<http.Response>();
        final client = MockClient((request) async {
          if (request.url.path.endsWith('/directory')) {
            return http.Response(
              jsonEncode({
                'groups': [
                  {
                    'title': 'Between rounds',
                    'cards': [
                      {
                        'slug': 'league',
                        'title': 'League Memorial',
                        'state': 'current',
                        'start': '2025-01-01',
                        'end': '2025-01-09',
                        'groupIds': ['league'],
                      },
                    ],
                  },
                ],
              }),
              200,
            );
          }
          return catalog.future;
        });
        Tour section(String id, String name) => Tour(
          id: id,
          name: name,
          slug: id,
          avgElo: 2500,
          info: const TourInfo(format: 'Swiss', tc: '15+10'),
          createdAt: DateTime.utc(2025),
          url: '',
          tier: 1,
          dates: [DateTime.utc(2025)],
          players: const [],
          groupBroadcastId: 'league',
        );
        late final _HeldEventGroup groups;
        final container = ProviderContainer(
          overrides: [
            desktopEventsReaderProvider.overrideWithValue(
              DesktopEventsReader(client),
            ),
            groupBroadcastRepositoryProvider.overrideWithValue(
              groups = _HeldEventGroup(
                Future.value(
                  GroupBroadcast(
                    id: 'league',
                    createdAt: DateTime.utc(2025),
                    name: 'League',
                    search: const [],
                  ),
                ),
                lookupDelay: Duration.zero,
              ),
            ),
            initialGroupToursProvider.overrideWith(
              (_, _) async => [
                section('blitz', 'League | Blitz'),
                section('rapid', 'League | Rapid'),
              ],
            ),
            roundRepositoryProvider.overrideWithValue(
              _EventRounds(played: true),
            ),
            gamesLocalStorage.overrideWith(
              (ref) => _RecordedEventBoards(ref, []),
            ),
            liveRoundsIdProvider.overrideWith((_) => Stream.value(const [])),
            shouldStreamProvider.overrideWith((_) => false),
          ],
        );
        addTearDown(container.dispose);
        const link = '/events/league/games?tour=rapid';
        final tabId = openEventLocation(
          container,
          parseEventLocation(Uri.parse(link))!,
        );
        final addresses = <String>[];
        container.listen(
          desktopWebLocationProvider,
          (_, next) => addresses.add(next),
          fireImmediately: true,
        );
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
        for (var i = 0; i < 6; i++) {
          await tester.pump(const Duration(milliseconds: 50));
        }
        // The catalog is still loading. The website's title, the Section
        // picker on the linked tour and the final tab labels are in place.
        expect(catalog.isCompleted, isFalse);
        final heading = find.text(phone ? 'Rapid' : 'League Memorial');
        expect(heading, findsWidgets);
        expect(find.text('Standings'), findsWidgets);
        expect(find.text('Players'), findsNothing);
        final picker = find.byKey(
          const ValueKey<(String, String?)>(('Section', 'rapid')),
        );
        if (!phone) {
          expect(picker, findsOneWidget);
          expect(find.bySemanticsLabel('Loading event tabs'), findsNothing);
        }
        final before = phone ? null : tester.getRect(picker);
        final title = tester.getRect(heading.first);
        final tabs = tester.getRect(find.text('Standings').first);

        catalog.complete(
          http.Response(
            jsonEncode({
              'card': {
                'slug': 'league',
                'title': 'League Memorial',
                'state': 'current',
                'start': '2025-01-01',
                'end': '2025-01-09',
              },
              'sections': ['about', 'games', 'players', 'schedule'],
              'initialSection': 'games',
              'coverage': ['standings'],
              'tours': [
                {'id': 'blitz', 'slug': 'blitz', 'title': 'League | Blitz'},
                {'id': 'rapid', 'slug': 'rapid', 'title': 'League | Rapid'},
              ],
              'canCombine': true,
              'tour': 'rapid',
              'rounds': [
                {'id': 'first', 'slug': 'first', 'title': 'first'},
              ],
            }),
            200,
          ),
        );
        await tester.pumpAndSettle();
        // Nothing moves, relabels or rewrites the address once it lands.
        expect(heading, findsWidgets);
        expect(find.text('Standings'), findsWidgets);
        expect(find.text('Players'), findsNothing);
        expect(tester.getRect(heading.first), title);
        expect(tester.getRect(find.text('Standings').first), tabs);
        if (!phone) expect(tester.getRect(picker), before);
        expect(addresses.toSet(), {link});
        expect(
          container.read(eventLocationByTabProvider)[tabId]?.tour,
          'rapid',
        );

        // Another section of the same event: the header and its tabs stay
        // while that section's catalog loads.
        catalog = Completer<http.Response>();
        // The page being left is enough: no lookup may hold the header.
        groups.held = true;
        container
            .read(eventLocationByTabProvider.notifier)
            .update(
              (values) => {
                ...values,
                tabId:
                    parseEventLocation(
                      Uri.parse('/events/league/games?tour=blitz'),
                    )!,
              },
            );
        await tester.pump();
        expect(find.text('Schedule'), findsWidgets);
        for (var i = 0; i < 6; i++) {
          await tester.pump(const Duration(milliseconds: 50));
          expect(find.text('Schedule'), findsWidgets);
        }
        expect(catalog.isCompleted, isFalse);
        // The phone heading names the section, which is now Blitz.
        final switched = find.text(phone ? 'Blitz' : 'League Memorial');
        expect(switched, findsWidgets);
        // A different section name is a different width, never a new row.
        final moved = tester.getRect(switched.first);
        expect((moved.top, moved.bottom), (title.top, title.bottom));
        if (!phone) expect(moved, title);
        expect(find.text('Standings'), findsWidgets);
        if (!phone) {
          expect(
            find.byKey(const ValueKey<(String, String?)>(('Section', 'blitz'))),
            findsOneWidget,
          );
        }
        catalog.complete(http.Response('', 404));
        await tester.pumpAndSettle();
        await tester.pumpWidget(const SizedBox.shrink());
        // Let the boards' storage reads and the list's keep-alive finish.
        for (var second = 0; second < 150; second++) {
          await tester.pump(const Duration(seconds: 1));
        }
      },
    );
  }

  test('only an event that began two UTC days ago is started by date', () {
    EventCardData card(String? start) => EventCardData.preview(
      slug: 'event',
      title: 'Event',
      state: 'current',
      start: start,
    );
    final now = DateTime.utc(2026, 12, 22, 1);
    expect(eventBegunBefore(card('2026-12-18'), now), isTrue);
    expect(eventBegunBefore(card('2026-12-20T09:00:00Z'), now), isTrue);
    expect(eventBegunBefore(card('2026-12-21'), now), isFalse);
    expect(eventBegunBefore(card('2026-12-22'), now), isFalse);
    expect(eventBegunBefore(card(null), now), isFalse);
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
  testWidgets('Current shows the list without a calendar on both layouts', (
    tester,
  ) async {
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
      expect(find.text('Mon'), findsNothing);
      expect(find.text('Past'), findsOneWidget);
      expect(find.text('Current'), findsOneWidget);
      expect(find.text('Upcoming'), findsOneWidget);
      expect(find.text('League').hitTestable(), findsOneWidget);
      expect(find.text('Chess.com'), findsOneWidget);
      expect(tester.takeException(), isNull);
    }
  });
}

class _WaitingEventGroup implements GroupBroadcastRepository {
  const _WaitingEventGroup(
    this.result, {
    this.onLookup,
    this.primary,
    this.alternate,
    this.lookupDelay = const Duration(milliseconds: 240),
  });
  final Future<GroupBroadcast> result;
  final ValueChanged<String>? onLookup;
  final Future<void>? primary;
  final GroupBroadcast? alternate;
  final Duration lookupDelay;

  @override
  Future<({String id, String slug})?> getPrimaryTourSlugAndId(String id) async {
    if (primary != null) await primary;
    return (id: 'league-open', slug: 'league-open');
  }

  @override
  Future<GroupBroadcast> getGroupBroadcastById(String id) async {
    if (onLookup != null) {
      onLookup!(id);
      await Future<void>.delayed(lookupDelay);
    }
    if (alternate?.id == id) return alternate!;
    return result;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _HeldEventGroup extends _WaitingEventGroup {
  _HeldEventGroup(super.result, {super.lookupDelay});
  bool held = false;

  @override
  Future<GroupBroadcast> getGroupBroadcastById(String id) =>
      held
          ? Completer<GroupBroadcast>().future
          : super.getGroupBroadcastById(id);
}

class _EventRounds implements RoundRepository {
  _EventRounds({this.played = false, this.delay});
  final Duration? delay;
  final bool played;
  int requests = 0;

  @override
  Future<Round?> getLatestRoundByLastMove(String tourId) async =>
      played ? (await getRoundsByTourId(tourId)).first : null;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);

  @override
  Future<List<Round>> getRoundsByTourId(String tourId) async {
    requests++;
    if (delay != null) await Future<void>.delayed(delay!);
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
  _RecordedEventBoards(
    super.ref,
    this.requests, {
    this.boards = const [],
    this.delay,
  });
  final Duration? delay;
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
    if (delay != null) await Future<void>.delayed(delay!);
    return boards.where((game) => game.tourId == tourId).toList();
  }
}
