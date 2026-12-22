import 'dart:async';
import 'dart:convert';

import 'package:chessever/desktop/events/desktop_events.dart';
import 'package:chessever/desktop/events/desktop_events_panes.dart';
import 'package:chessever/desktop/events/phone_event_header.dart';
import 'package:chessever/desktop/shell/compact_web_layout.dart';
import 'package:chessever/desktop/state/active_tournament.dart';
import 'package:chessever/repository/local_storage/tournament/games/games_local_storage.dart';
import 'package:chessever/repository/supabase/game/games.dart';
import 'package:chessever/repository/supabase/group_broadcast/group_broadcast.dart';
import 'package:chessever/repository/supabase/group_broadcast/group_tour_repository.dart';
import 'package:chessever/repository/supabase/round/round.dart';
import 'package:chessever/repository/supabase/round/round_repository.dart';
import 'package:chessever/screens/group_event/model/tour_event_card_model.dart';
import 'package:chessever/screens/tour_detail/games_tour/providers/games_tour_provider.dart';
import 'package:chessever/screens/tour_detail/games_tour/providers/live_rounds_id_provider.dart';
import 'package:chessever/screens/tour_detail/games_tour/providers/live_tour_id_provider.dart';
import 'package:chessever/screens/tour_detail/provider/tour_detail_screen_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

GroupBroadcast _group(String id) => GroupBroadcast(
  id: id,
  createdAt: DateTime.utc(2025),
  name: id,
  search: const [],
);

class _Groups implements GroupBroadcastRepository {
  @override
  Future<GroupBroadcast> getGroupBroadcastById(String id) async =>
      _group('group-$id');

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Rounds implements RoundRepository {
  /// Section B's rounds, answered when the test says so.
  final later = Completer<List<Round>>();

  Round round(String tour, String name) => Round(
    id: '$tour-1',
    slug: '$tour-1',
    tourId: tour,
    tourSlug: tour,
    name: name,
    createdAt: DateTime.utc(2025),
    startsAt: DateTime.utc(2025, 2, 1, 14),
    url: '',
  );

  @override
  Future<List<Round>> getRoundsByTourId(String tourId) async =>
      tourId == 'b' ? later.future : [round(tourId, 'Round of $tourId')];

  @override
  Future<Round?> getLatestRoundByLastMove(String tourId) async =>
      round(tourId, 'Round of $tourId');

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _NoGames extends GamesLocalStorage {
  _NoGames(super.ref);

  @override
  Future<List<Games>> getCachedGames(String tourId) async => const [];

  @override
  Future<List<Games>> fetchAndSaveGames(
    String tourId, {
    bool forceRefresh = false,
    String? priorityRoundId,
    void Function(List<Games>)? onPriorityRound,
    Future<void> Function()? afterPriorityRound,
  }) async => const [];
}

void main() {
  setUp(() {
    resetEventStandingsMemory();
    SharedPreferences.setMockInitialValues(const {});
  });

  late _Rounds rounds;

  /// The website's answer for section B, held until the test completes it.
  late Completer<http.Response> catalogB;

  Map<String, Object?> catalog(String tour, {String state = 'current'}) => {
    'card': {
      'slug': 'cup',
      'title': 'Cup',
      'state': state,
      'start': '2025-01-01',
    },
    'sections': ['about', 'games', 'schedule'],
    'initialSection': 'about',
    if (tour == 'a') 'coverage': ['standings'],
    'tour': tour,
    'tours': [
      {'id': 'a', 'title': 'Section A'},
      {'id': 'b', 'title': 'Section B'},
    ],
  };

  Future<(ProviderContainer, String)> open(
    WidgetTester tester,
    String path, {
    String state = 'current',
    bool phone = false,
  }) async {
    rounds = _Rounds();
    catalogB = Completer();
    final container = ProviderContainer(
      overrides: [
        groupBroadcastRepositoryProvider.overrideWithValue(_Groups()),
        initialGroupToursProvider.overrideWith((_, _) async => const []),
        roundRepositoryProvider.overrideWithValue(rounds),
        gamesLocalStorage.overrideWith(_NoGames.new),
        shouldStreamProvider.overrideWith((_) => false),
        liveTourIdProvider.overrideWith((_) => Stream.value(const [])),
        liveRoundsIdProvider.overrideWith((_) => Stream.value(const [])),
        desktopEventsReaderProvider.overrideWithValue(
          DesktopEventsReader(
            MockClient((request) async {
              if (request.url.path.endsWith('/directory')) {
                return http.Response('{"groups":[]}', 200);
              }
              return request.url.queryParameters['tour'] == 'b'
                  ? catalogB.future
                  : http.Response(jsonEncode(catalog('a', state: state)), 200);
            }),
          ),
        ),
      ],
    );
    addTearDown(container.dispose);
    await tester.binding.setSurfaceSize(
      phone ? const Size(375, 812) : const Size(1280, 800),
    );
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final tab = openEventLocation(
      container,
      parseEventLocation(Uri.parse(path))!,
    );
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          home: Scaffold(
            body: CompactWebLayout(
              enabled: phone,
              child: DesktopEventDetailPane(tabId: tab),
            ),
          ),
        ),
      ),
    );
    return (container, tab);
  }

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 20));
    }
  }

  void go(ProviderContainer container, String tab, String path) => container
      .read(eventLocationByTabProvider.notifier)
      .update(
        (values) => {...values, tab: parseEventLocation(Uri.parse(path))!},
      );

  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    for (var second = 0; second < 60; second++) {
      await tester.pump(const Duration(seconds: 1));
    }
  }

  String? selectedTab(WidgetTester tester) =>
      tester
          .widgetList<DesktopEventTab>(find.byType(DesktopEventTab))
          .where((tab) => tab.selected)
          .map((tab) => tab.label)
          .firstOrNull;

  testWidgets('changing section on Standings never shows About', (
    tester,
  ) async {
    final (container, tab) = await open(tester, '/events/cup/standings?tour=a');
    await settle(tester);
    expect(selectedTab(tester), 'Standings');
    go(container, tab, '/events/cup/standings?tour=b');
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 20));
      expect(selectedTab(tester), 'Standings', reason: 'frame $i');
    }
    rounds.later.complete([rounds.round('b', 'Round of b')]);
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 20));
      expect(selectedTab(tester), 'Standings', reason: 'loaded, frame $i');
    }
    await close(tester);
  });

  testWidgets('Schedule shows a section’s loaded rounds without the website', (
    tester,
  ) async {
    final (container, tab) = await open(tester, '/events/cup/schedule?tour=a');
    await settle(tester);
    go(container, tab, '/events/cup/schedule?tour=b');
    rounds.later.complete([rounds.round('b', 'Round of b')]);
    await settle(tester);
    expect(selectedTab(tester), 'Schedule');
    expect(find.text('Round of b'), findsOneWidget);
    // A website failure does not take them away.
    catalogB.complete(http.Response('', 400));
    await settle(tester);
    expect(find.text('Round of b'), findsOneWidget);
    await close(tester);
  });

  testWidgets('a live event’s section without rounds has no Players tab', (
    tester,
  ) async {
    final (container, tab) = await open(
      tester,
      '/events/cup/games?tour=a',
      state: 'live',
    );
    await settle(tester);
    expect(find.text('Standings'), findsOneWidget);
    go(container, tab, '/events/cup/about?tour=b');
    rounds.later.complete(const []);
    catalogB.complete(
      http.Response(jsonEncode(catalog('b', state: 'live')), 200),
    );
    await settle(tester);
    expect(find.text('Players'), findsNothing);
    expect(find.text('Standings'), findsNothing);
    await close(tester);
  });

  testWidgets('phones star the edition on screen, not the one before', (
    tester,
  ) async {
    final (container, tab) = await open(
      tester,
      '/events/cup/about?tour=a',
      phone: true,
    );
    // Left by the edition shown before in this tab.
    container.read(tournamentByTabIdProvider.notifier).state = {
      tab: GroupEventCardModel.fromGroupBroadcast(_group('older'), const []),
    };
    PhoneEventHeader header() =>
        tester.widget<PhoneEventHeader>(find.byType(PhoneEventHeader));
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 20));
      expect(header().event?.id, isNot('older'), reason: 'frame $i');
    }
    expect(header().event?.id, 'group-a');
    // The player list has no Games pane to name the event.
    go(container, tab, '/events/cup/players?tour=a&tab=roster');
    await settle(tester);
    expect(header().event?.id, 'group-a');
    await close(tester);
  });
}
