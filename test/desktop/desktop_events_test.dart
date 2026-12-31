import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:chessever/desktop/widgets/broadcast_video_toolbar.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:clock/clock.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:chessever/desktop/events/desktop_events.dart';
import 'package:chessever/providers/favorite_events_provider.dart';
import 'package:chessever/repository/favorites/models/favorite_event.dart';
import 'package:chessever/desktop/events/desktop_events_panes.dart';
import 'package:chessever/desktop/events/phone_catalog_header.dart';
import 'package:chessever/desktop/events/phone_event_header.dart';
import 'package:chessever/desktop/events/phone_event_layout.dart';
import 'package:chessever/desktop/shell/compact_web_layout.dart';
import 'package:chessever/desktop/shell/compact_web_chrome.dart'
    show phoneHasAccountProvider;
import 'package:chessever/desktop/shell/phone_web_home.dart'
    show PhoneWorkspaceColumn, PhoneWorkspaceDock;
import 'support/phone_screenshots.dart';
import 'package:chessever/desktop/services/desktop_attachment_location.dart';
import 'package:chessever/desktop/services/broadcast_video_streams.dart';
import 'package:chessever/desktop/state/broadcast_video_streams_provider.dart';
import 'package:chessever/desktop/state/active_tournament.dart';
import 'package:chessever/screens/tour_detail/player_tour/player_tour_screen_provider.dart';
import 'package:chessever/screens/tour_detail/games_tour/providers/knockout_tournament_state_provider.dart';
import 'package:chessever/screens/standings/player_standing_model.dart';
import 'package:chessever/desktop/state/event_aside_state.dart';
import 'package:chessever/desktop/panes/tournament_detail_pane.dart';
import 'package:chessever/desktop/widgets/collapsing_header.dart';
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
import 'package:chessever/screens/tour_detail/provider/tour_detail_repo_provider.dart'
    show SectionPicks, sectionPicksProvider;
import 'package:chessever/screens/tour_detail/provider/tour_detail_screen_provider.dart';
import 'package:chessever/screens/tour_detail/games_tour/providers/games_tour_provider.dart';
import 'package:chessever/screens/tour_detail/games_tour/providers/live_rounds_id_provider.dart';
import 'package:chessever/web/web_analytics.dart';
import 'package:chessever/desktop/widgets/desktop_event_countdown.dart';
import 'package:chessever/widgets/event_card/event_next_round_provider.dart';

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
        expect(find.text('Updated event').hitTestable(), findsOneWidget);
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

  test('Current shows pins once, newest first, ahead of live events', () {
    final now = DateTime.utc(2026, 12, 25);
    EventCardData card(String title, String state, {int? pinDay}) =>
        EventCardData({
          'title': title,
          'slug': title,
          'state': state,
          if (pinDay != null)
            'pinnedAt': DateTime.utc(2026, 12, pinDay).toIso8601String(),
        });
    final groups = currentEventGroups([
      card('live', 'live'),
      card('older', 'live', pinDay: 24),
      card('World Rapid & Blitz', 'current', pinDay: 25),
    ], now);
    expect(groups.keys, ['Pinned', 'Live now']);
    expect(groups['Pinned']!.map((c) => c.title), [
      'World Rapid & Blitz',
      'older',
    ]);
    expect(groups['Live now']!.single.title, 'live');
  });

  test('a late round stays the next one until it begins or 6 hours pass', () {
    // World Rapid 2026: Open round 5, planned 16:25Z, began at 17:31Z. The
    // phone app has the same cases.
    Round round(String id, String name, DateTime startsAt) => Round(
      id: id,
      slug: id,
      tourId: id.split('-').first,
      tourSlug: '',
      name: name,
      createdAt: DateTime.utc(2026, 12),
      startsAt: startsAt,
      url: '',
    );
    final planned = DateTime.utc(2026, 12, 26, 16, 25);
    final rounds = [
      round('open-4', 'Round 4', DateTime.utc(2026, 12, 26, 15, 5)),
      round('open-6', 'Round 6', DateTime.utc(2026, 12, 27, 11, 5)),
      round('open-5', 'Round 5', planned),
      round('women-4', 'Round 4', DateTime.utc(2026, 12, 26, 15, 5)),
      round('women-5', 'Round 5', DateTime.utc(2026, 12, 27, 11, 5)),
    ];
    const played = {'open-4', 'women-4'};
    String? next(DateTime now, [Set<String> begun = const {}]) {
      final info = pickNextRound(
        rounds,
        begunRoundIds: {...played, ...begun},
        now: now,
      );
      return info == null
          ? null
          : desktopRoundStartLabel(
            roundName: info.name,
            startsAt: info.startsAt,
            now: now,
          );
    }

    expect(next(DateTime.utc(2026, 12, 26, 15, 25)), endsWith('in 1h 0m'));
    expect(next(planned), 'Round 5 · starting soon');
    expect(next(DateTime.utc(2026, 12, 26, 17, 20)), 'Round 5 · starting soon');
    // Being played: not next. Two sections start together: the first one.
    expect(
      next(DateTime.utc(2026, 12, 26, 17, 40), {'open-5'}),
      'Round 6 · starts in 17h 25m',
    );
    // Both sections late: the one that has not begun is still next.
    expect(
      next(DateTime.utc(2026, 12, 27, 11, 30), {'open-5', 'open-6'}),
      'Round 5 · starting soon',
    );
    // Never played: gone after 6 hours, and nothing is left at the end.
    expect(next(DateTime.utc(2026, 12, 26, 22, 25)), 'Round 5 · starting soon');
    expect(next(DateTime.utc(2026, 12, 26, 22, 26)), startsWith('Round 6'));
    expect(next(DateTime.utc(2026, 12, 27, 17, 6)), isNull);

    // An answer from before the computer slept is not named for ever.
    final old = NextRoundInfo(name: 'Round 5', startsAt: planned);
    String shown(DateTime now) => desktopRoundStartLabel(
      roundName: old.name,
      startsAt: old.startsAt,
      now: now,
    );
    final last = DateTime.utc(2026, 12, 26, 22, 25);
    expect(old.isNextAt(last), isTrue);
    expect(shown(last), 'Round 5 · starting soon');
    expect(old.isNextAt(last.add(const Duration(seconds: 1))), isFalse);
    expect(shown(last.add(const Duration(seconds: 1))), isEmpty);
  });

  // Zamenhof Memorial, 31 Dec 2026: "Runda 8 · in 1h 1m" stood on an event
  // whose Runda 8 was played the day before and Runda 9 that morning.
  test('a round that was played before its planned start is not next', () async {
    final now = DateTime.utc(2026, 12, 31, 14);
    Round round(int number, Duration untilStart) => Round(
      id: 'r$number',
      slug: 'runda-$number',
      tourId: 'tour',
      tourSlug: 'tour',
      name: 'Runda $number',
      createdAt: now,
      startsAt: now.add(untilStart),
      url: '',
    );
    final asked = <List<String>>[];
    Future<String?> next(List<Round> rounds, Set<String> played) async {
      asked.clear();
      final begun = await begunBeforeNext(
        rounds,
        now: now,
        read: (ids) async {
          asked.add(ids);
          return ids.toSet().intersection(played);
        },
      );
      return pickNextRound(rounds, begunRoundIds: begun!, now: now)?.name;
    }

    final rounds = [
      round(7, const Duration(hours: -24)),
      round(9, const Duration(hours: -5)),
      round(8, const Duration(hours: 1)),
      round(10, const Duration(hours: 20)),
    ];
    expect(await next(rounds, {'r7', 'r8', 'r9'}), 'Runda 10');
    expect(await next(rounds.sublist(0, 3), {'r7', 'r8', 'r9'}), isNull);
    expect(await next(rounds, {'r7', 'r9'}), 'Runda 8');
    expect(asked, [
      ['r9', 'r8'],
    ], reason: 'one read tells of the late round and of the next');
    // Nothing is read for an event that is yet to start.
    expect(await next(rounds.sublist(2), const {}), 'Runda 8');
    expect(asked, isEmpty);
    expect(
      await begunBeforeNext(
        rounds,
        now: now,
        read: (_) async => throw StateError('offline'),
      ),
      isNull,
    );
  });

  test('an event is not over while its last round is late', () {
    // Athens Open 2026: Home said "Completed", Events "Round 9 · starting
    // soon". The planned end of an event is the start of its last round.
    final now = DateTime.utc(2026, 12, 31, 14);
    bool counts(TourEventCategory category, Duration sinceEnd) =>
        canHaveNextRound(
          GroupEventCardModel(
            id: 'athens',
            title: 'Athens Open',
            dates: '',
            maxAvgElo: 0,
            timeUntilStart: '',
            tourEventCategory: category,
            timeControl: '',
            startDate: now.subtract(const Duration(days: 6)),
            endDate: now.subtract(sinceEnd),
          ),
          now,
        );
    const completed = TourEventCategory.completed;
    expect(counts(completed, const Duration(minutes: 30)), isTrue);
    expect(counts(completed, const Duration(hours: 7)), isFalse);
    // A season with a planned end far ahead, in Past.
    expect(counts(completed, const Duration(days: -30)), isFalse);
    expect(
      counts(TourEventCategory.live, const Duration(minutes: 30)),
      isFalse,
    );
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
      event('late', now.subtract(const Duration(hours: 1))),
      event('never played', now.subtract(const Duration(hours: 7))),
      event('later', DateTime(2026, 12, 31, 23, 59)),
      event('new year', DateTime(2027, 1, 1)),
      event('evening', DateTime(2027, 1, 1, 23, 59)),
      event('future', DateTime(2027, 1, 2)),
      event('live', null, live: true),
    ], now.toUtc());
    expect(groups.keys, [
      'Live now',
      'Playing later today',
      'Playing tomorrow',
      'Between rounds',
    ]);
    expect(groups['Playing later today']!.map((c) => c.title), [
      'late',
      'later',
    ]);
    expect(groups['Playing tomorrow']!.map((c) => c.title), [
      'new year',
      'evening',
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
          series: category == EventDirectoryFilter.chesscom ? 'thursday' : null,
          leaderboard: false,
          year: null,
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

    openEventLocation(
      container,
      parseEventLocation(Uri.parse('/events/winter-open/bracket'))!,
    );
    expect(container.read(desktopPageTitleProvider), 'Winter Open Bracket');

    tabs.open(TabKind.players);
    expect(container.read(desktopPageTitleProvider), 'Prep');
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

  testWidgets('countdowns are right at once on returning to the tab', (
    tester,
  ) async {
    late DateTime shown;
    late DateTime now;
    Future<void> tab({required bool inFront}) => tester.pumpWidget(
      TickerMode(
        enabled: inFront,
        child: HookBuilder(
          builder: (_) {
            shown = usePageMinute();
            now = clock.now();
            return const SizedBox();
          },
        ),
      ),
    );
    await tab(inFront: true);
    final opened = shown;
    await tester.pump(const Duration(minutes: 1));
    expect(shown.difference(opened), const Duration(minutes: 1));
    await tab(inFront: false);
    await tester.pump(const Duration(minutes: 19));
    await tab(inFront: true);
    expect(shown, now);
    expect(shown.difference(opened), const Duration(minutes: 20));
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
          sectionPicksProvider.overrideWithValue(SectionPicks(store: null)),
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
        sectionPicksProvider.overrideWithValue(SectionPicks(store: null)),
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
    expect(find.text('About').hitTestable(), findsOneWidget);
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
      for (final pressed in [true, false]) {
        await tester.tap(toggle);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        expect(tester.widget<DesktopLiveGamesButton>(toggle).pressed, pressed);
      }
      await tester.binding.setSurfaceSize(const Size(760, 800));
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
      await tester.binding.setSurfaceSize(const Size(760, 800));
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
    testWidgets(
      'Home boards survive a failed event lookup and retry (phone: $phone)',
      (tester) => verifyEarlyBoards(tester, phone: phone, failCatalog: true),
    );
  }

  testWidgets(
    'Home boards and a selected round survive the URL and catalog handoffs',
    (tester) => verifyEarlyBoards(tester, phone: false),
  );
  testWidgets(
    'entering a game before the URL resolves keeps Back on the event',
    (tester) => verifyEarlyBoards(tester, phone: false, enterGame: true),
  );

  testWidgets('streams play only inside the preview and a whole row selects', (
    tester,
  ) async {
    BroadcastVideoStream stream(String id, String country) =>
        BroadcastVideoStream(
          id: id,
          label: id,
          sourceId: id,
          countryCode: country,
          language: country == 'GB' ? 'en' : 'es',
          provider: BroadcastVideoProvider.youtube,
          url: 'https://example.com/$id',
        );
    final streams = [
      stream('one', 'GB'),
      stream('two', 'GB'),
      stream('solo', 'ES'),
    ];
    final selected = <String>[];
    final pins = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 180,
              child: BroadcastVideoToolbar(
                streams: streams,
                selectedId: 'one',
                visible: true,
                pins: const [],
                openMenusBelow: true,
                onSelect: (s) => selected.add(s.id),
                onToggle: () => fail('hover toggled the main player'),
                onPin: pins.add,
                previewBuilder:
                    (stream, _) =>
                        SizedBox.expand(key: ValueKey('playing-${stream.id}')),
              ),
            ),
          ),
        ),
      ),
    );
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: const Offset(760, 560));
    addTearDown(mouse.removePointer);
    Future<void> move(Offset point) async {
      await mouse.moveTo(point);
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
    }

    Finder keyed(String key) => find.byKey(ValueKey(key));
    Future<void> preview(String id, Offset trigger) async {
      await move(trigger);
      expect(keyed('playing-$id'), findsNothing);
      await move(tester.getCenter(keyed('preview-$id')));
      expect(keyed('playing-$id'), findsOneWidget);
      expect(selected, isEmpty);
      await move(trigger);
      expect(keyed('playing-$id'), findsNothing);
    }

    await preview('solo', tester.getCenter(keyed('solo')));
    final group = toolbarBroadcastVideoGroups(
      streams,
      const [],
      2,
    ).firstWhere((g) => g.streams.length == 2);
    final icon = keyed('desktop-broadcast-video-language-${group.key}');
    await move(tester.getCenter(icon));
    final blank =
        tester.getRect(keyed('two')).centerRight - const Offset(65, 0);
    await preview('two', blank);
    await mouse.down(blank);
    await tester.pump(const Duration(milliseconds: 30));
    await mouse.up();
    await tester.pumpAndSettle();
    expect(selected, ['two']);
    await move(tester.getCenter(icon));
    await tester.tap(
      find.descendant(
        of: keyed('one'),
        matching: find.byIcon(Icons.push_pin_outlined),
      ),
    );
    await tester.pumpAndSettle();
    expect(pins, ['one']);
    expect(selected, ['two']);
    await move(const Offset(760, 560));
    await move(tester.getCenter(icon));
    await move(tester.getCenter(keyed('two')));
    await move(tester.getCenter(keyed('preview-two')));
    expect(keyed('playing-two'), findsOneWidget);
    final watch = tester.getCenter(keyed('watch-preview-two'));
    await move(watch);
    await mouse.down(watch);
    await mouse.up();
    await tester.pumpAndSettle();
    expect(selected, ['two', 'two']);
    expect(keyed('preview-two'), findsNothing);
    await move(const Offset(760, 560));
  });

  testWidgets(
    'mobile event navigation returns on a quick swipe or at the top',
    (tester) async {
      const back = ValueKey('event-back');
      final list = ScrollController();
      addTearDown(list.dispose);
      const tabs = DesktopTabsState(
        tabs: [
          DesktopTab(id: 'event', kind: TabKind.eventDetail, title: 'Event'),
        ],
        activeId: 'event',
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [phoneHasAccountProvider.overrideWithValue(false)],
          child: MaterialApp(
            home: Scaffold(
              body: PhoneWorkspaceColumn(
                tabs: tabs,
                compact: true,
                keyboardVisible: false,
                children: [
                  Expanded(
                    child: PhoneEventLayout(
                      header: GestureDetector(
                        key: back,
                        behavior: HitTestBehavior.opaque,
                        onTap: () {},
                        child: const SizedBox(height: 90),
                      ),
                      body: ListView(
                        controller: list,
                        children: const [SizedBox(height: 4000)],
                      ),
                    ),
                  ),
                  PhoneWorkspaceDock(
                    tabs: tabs,
                    onSearch: () {},
                    onEvents: () {},
                    onProfile: () {},
                    onBotvinnik: () {},
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      final home = find.byKey(const ValueKey('phone-dock-Home')).hitTestable();
      expect(home, findsOneWidget);
      final button = find.byKey(back).hitTestable();
      expect(button, findsOneWidget);
      final touch = await tester.startGesture(
        tester.getCenter(find.byType(ListView)),
      );
      Future<void> move(double dy, int ms) async {
        await touch.moveBy(
          Offset(0, dy),
          timeStamp: Duration(milliseconds: ms),
        );
        await tester.pump();
      }

      await move(-30, 10);
      await move(-350, 100);
      await tester.pumpAndSettle();
      expect(button, findsNothing);
      expect(home, findsNothing);
      await move(40, 600);
      await move(40, 900);
      await tester.pumpAndSettle();
      expect(button, findsNothing);
      // Home brings the dock back even on a slow reverse scroll.
      expect(home, findsOneWidget);
      await move(40, 930);
      await move(40, 960);
      await tester.pumpAndSettle();
      expect(button, findsOneWidget);
      await move(-120, 1200);
      await tester.pumpAndSettle();
      expect(button, findsNothing);
      await touch.cancel();
      list.jumpTo(0);
      await tester.pumpAndSettle();
      expect(button, findsOneWidget);
      expect(home, findsOneWidget);

      // Narrow browser windows can also receive wheel or trackpad input.
      list.position.pointerScroll(300);
      await tester.pumpAndSettle();
      expect(button, findsNothing);
      list.position.pointerScroll(-50);
      await tester.pump(const Duration(milliseconds: 30));
      list.position.pointerScroll(-70);
      await tester.pumpAndSettle();
      expect(button, findsOneWidget);
    },
  );

  // Scrolling the games used to fold a playing stream away with the header.
  testWidgets('a playing stream stays on screen while the games scroll', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1400, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final tail = CollapsingHeaderTailExtent();
    final list = ScrollController();
    addTearDown(list.dispose);
    var players = 0;
    Future<void> show({required bool playing}) => tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CollapsingHeaderLayout.wrap(
            header: CollapsibleHeader(
              collapsed: const SizedBox(height: 60, child: Text('Bar')),
              expanded: Column(
                children: [
                  const SizedBox(height: 200, child: Text('Header')),
                  CollapsingHeaderTail(
                    extent: tail,
                    child: const SizedBox(height: 54, child: Text('Pickers')),
                  ),
                ],
              ),
              aside: CollapsingHeaderAside(
                open: playing,
                widthFor: (_) => 460,
                tail: tail,
                child: _Player(created: () => players++),
              ),
            ),
            body: CustomScrollView(
              controller: list,
              slivers: [
                const CollapsingHeaderSpacer(),
                SliverList.builder(
                  itemCount: 100,
                  itemBuilder:
                      (_, i) => SizedBox(height: 50, child: Text('Game $i')),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    final player = find.byType(_Player);
    bool onScreen(Finder finder) =>
        (Offset.zero & const Size(1400, 800)).contains(
          tester.getRect(finder).topLeft,
        ) &&
        finder.hitTestable().evaluate().isNotEmpty;

    await show(playing: false);
    await tester.pumpAndSettle();
    final header =
        CollapsingHeaderController.maybeOf(
          tester.element(find.byType(CollapsingHeaderSpacer)),
        )!;
    // Passing the old fold threshold without a stream keeps the pickers
    // available until the list has scrolled the whole header away.
    list.jumpTo(40);
    await tester.pumpAndSettle();
    expect(header.collapsed, isFalse);
    list.jumpTo(300);
    await tester.pumpAndSettle();
    expect(header.collapsed, isTrue);
    list.jumpTo(40);
    await tester.pumpAndSettle();
    expect(header.collapsed, isFalse);
    list.jumpTo(0);
    await show(playing: true);
    await tester.pumpAndSettle();
    expect(onScreen(find.text('Game 0')), isTrue);
    // The header leaves with the games, not all at once.
    final game = tester.getTopLeft(find.text('Game 0'));
    list.jumpTo(40);
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.text('Game 0')).dy, game.dy - 40);
    expect(onScreen(find.text('Pickers')), isTrue);
    list.jumpTo(2000);
    await tester.pumpAndSettle();
    expect(onScreen(player), isTrue);
    expect(onScreen(find.text('Bar')), isTrue);
    expect(find.text('Pickers').hitTestable(), findsNothing);
    // Closing the stream keeps the reader at the same game.
    final reading = find.text('Game 40');
    final at = tester.getTopLeft(reading);
    await show(playing: false);
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(reading), at);
    await show(playing: true);
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(reading), at);
    // A player that is built again starts its stream over.
    expect(players, 1);
  });

  test('a failed read keeps a table that was already there', () async {
    final reads = StreamController<List<PlayerStandingModel>>();
    addTearDown(reads.close);
    final container = ProviderContainer(
      overrides: [
        knockoutTournamentStateProvider(
          't',
        ).overrideWith((ref) => const KnockoutTournamentState.empty()),
        tournamentRosterStandingsProvider(
          't',
        ).overrideWith((ref) => reads.stream),
      ],
    );
    addTearDown(container.dispose);
    addTearDown(container.listen(eventHasTableProvider('t'), (_, _) {}).close);
    Future<bool?> after(void Function() read) async {
      read();
      await pumpEventQueue();
      return container.read(eventHasTableProvider('t'));
    }

    expect(await after(() => reads.addError('cut off')), isFalse);
    const row = PlayerStandingModel(
      countryCode: 'NOR',
      name: 'Carlsen, Magnus',
      score: 1,
      scoreChange: 0,
      matchScore: '1/1',
    );
    expect(await after(() => reads.add(const [row])), isTrue);
    expect(await after(() => reads.addError('cut off')), isTrue);
  });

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

class _Player extends StatefulWidget {
  const _Player({required this.created});
  final VoidCallback created;

  @override
  State<_Player> createState() => _PlayerState();
}

class _PlayerState extends State<_Player> {
  @override
  void initState() {
    super.initState();
    widget.created();
  }

  @override
  Widget build(BuildContext context) => const ColoredBox(color: Colors.black);
}
