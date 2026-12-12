import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:chessever/desktop/events/desktop_events.dart';
import 'package:chessever/desktop/events/desktop_events_panes.dart';
import 'package:chessever/desktop/services/desktop_web_location.dart';
import 'package:chessever/desktop/state/active_board_game.dart';
import 'package:chessever/desktop/state/active_tournament.dart';
import 'package:chessever/desktop/state/desktop_tabs.dart';
import 'package:chessever/desktop/panes/tournament_detail_pane.dart';
import 'package:chessever/repository/supabase/group_broadcast/group_broadcast.dart';
import 'package:chessever/repository/supabase/group_broadcast/group_tour_repository.dart';
import 'package:chessever/repository/supabase/tour/tour.dart';
import 'package:chessever/repository/supabase/tour/tour_repository.dart';
import 'package:chessever/screens/group_event/model/tour_event_card_model.dart';
import 'package:chessever/screens/tour_detail/games_tour/providers/live_tour_id_provider.dart';
import 'package:chessever/screens/tour_detail/provider/tour_detail_mode_provider.dart';
import 'package:chessever/widgets/persistent_tab_state.dart';

void main() {
  testWidgets(
    'a Home event opens on its canonical path without a provisional tab',
    (tester) async {
      final response = Completer<http.Response>();
      final container = ProviderContainer(
        overrides: [
          groupBroadcastRepositoryProvider.overrideWithValue(_PrimaryTour()),
          desktopEventsReaderProvider.overrideWithValue(
            DesktopEventsReader(MockClient((_) => response.future)),
          ),
        ],
      );
      addTearDown(container.dispose);
      final locations = <String>[];
      container.listen(
        desktopWebLocationProvider,
        (_, path) => locations.add(path),
      );
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            home: Consumer(
              builder: (context, ref, _) {
                return TextButton(
                  onPressed:
                      () => setActiveTournament(
                        ref,
                        _event(),
                        preferEventRoute: true,
                      ),
                  child: const Text('Open Home event'),
                );
              },
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open Home event'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 3));
      expect(container.read(desktopTabsProvider).activeId, desktopHomeTabId);
      expect(locations, isEmpty);

      response.complete(
        http.Response('{"path":"/events/serbian-cup/games"}', 200),
      );
      await tester.pumpAndSettle();
      expect(
        container.read(desktopTabsProvider).active?.kind,
        TabKind.eventDetail,
      );
      expect(
        container.read(desktopWebLocationProvider),
        '/events/serbian-cup/games',
      );
      expect(locations.where((path) => path.startsWith('/broadcast')), isEmpty);
    },
  );

  for (final (tour, stale) in [
    ('tour-1', false),
    ('redirected', false),
    ('tour-1', true),
  ]) {
    final scenario =
        stale ? 'a group that lost its tour' : 'catalog tour $tour';
    testWidgets('Home resolves the correct group for $scenario', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final repo = _UnavailableCoverage(stale);
      final client = MockClient((request) async {
        if (request.url.path.endsWith('/resolve')) {
          return http.Response('{"path":"/events/serbian-cup/games"}', 200);
        }
        return http.Response(
          jsonEncode({
            'card': {'slug': 'serbian-cup', 'title': 'Cup', 'state': 'live'},
            'sections': ['games'],
            'initialSection': 'games',
            'tour': tour,
          }),
          200,
        );
      });
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            groupBroadcastRepositoryProvider.overrideWithValue(repo),
            tourRepositoryProvider.overrideWithValue(repo),
            liveTourIdProvider.overrideWith((ref) => Stream.value(const [])),
            desktopEventsReaderProvider.overrideWithValue(
              DesktopEventsReader(client),
            ),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: Consumer(
                builder: (_, ref, _) {
                  final active = ref.watch(desktopTabsProvider).active;
                  if (active?.kind == TabKind.eventDetail) {
                    return DesktopEventDetailPane(tabId: active!.id);
                  }
                  return TextButton(
                    onPressed:
                        () => setActiveTournament(
                          ref,
                          _event(),
                          preferEventRoute: true,
                        ),
                    child: const Text('Open'),
                  );
                },
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      // Only an exact match can start with the known group. Missing and
      // stale groups must fall back once to the original tour lookup.
      expect(repo.lookups, [if (tour == 'tour-1') 'event-1', tour]);
      expect(repo.loadedGroups, stale ? ['event-1'] : isEmpty);
      expect(find.text('Game coverage could not be loaded.'), findsOneWidget);
    });
  }

  testWidgets('resolving a broadcast upgrades its existing tab in place', (
    tester,
  ) async {
    final response = Completer<http.Response>();
    final container = ProviderContainer(
      overrides: [
        groupBroadcastRepositoryProvider.overrideWithValue(_PrimaryTour()),
        desktopEventsReaderProvider.overrideWithValue(
          DesktopEventsReader(MockClient((_) => response.future)),
        ),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          home: Consumer(
            builder: (context, ref, _) {
              return TextButton(
                onPressed: () => setActiveTournament(ref, _event()),
                child: const Text('Open broadcast'),
              );
            },
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open broadcast'));
    await tester.pump();
    final provisional = container.read(desktopTabsProvider).active!;
    expect(provisional.kind, TabKind.tournamentDetail);
    response.complete(
      http.Response('{"path":"/events/serbian-cup/games"}', 200),
    );
    await tester.pumpAndSettle();
    final active = container.read(desktopTabsProvider).active!;
    expect(active.id, provisional.id);
    expect(active.kind, TabKind.eventDetail);
    expect(
      container.read(eventLocationByTabProvider)[active.id]!.slug,
      'serbian-cup',
    );
    expect(active.backHistory, provisional.backHistory);
  });

  testWidgets('plain activation from tabless Home opens an event tab', (
    tester,
  ) async {
    late DesktopTabsState tabsState;
    late Map<String, GroupEventCardModel> tournamentByTab;
    late TournamentDetailSegment selectedSegment;

    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: Consumer(
            builder: (context, ref, _) {
              return TextButton(
                onPressed: () {
                  setActiveTournament(ref, _event());
                  tabsState = ref.read(desktopTabsProvider);
                  tournamentByTab = ref.read(tournamentByTabIdProvider);
                  selectedSegment = ref.read(
                    tournamentDetailSegmentByTabIdProvider(tabsState.activeId!),
                  );
                },
                child: const Text('run'),
              );
            },
          ),
        ),
      ),
    );

    await tester.tap(find.text('run'));
    await tester.pump();

    expect(tabsState.activeId, isNot(desktopHomeTabId));
    expect(tabsState.active?.kind, TabKind.tournamentDetail);
    expect(tabsState.active?.title, '12th Serbian Cup');
    expect(tournamentByTab[tabsState.activeId]?.id, 'event-1');
    expect(selectedSegment, TournamentDetailSegment.games);
  });

  testWidgets(
    'event activation ignores stale tournament metadata on board tabs',
    (tester) async {
      late String boardTabId;
      late String overviewTabId;
      late DesktopTabsState tabsState;
      late Map<String, GroupEventCardModel> tournamentByTab;

      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: Consumer(
              builder: (context, ref, _) {
                return TextButton(
                  onPressed: () {
                    final tabs = ref.read(desktopTabsProvider.notifier);
                    setActiveTournament(ref, _event());
                    boardTabId = openBoardGameTab(
                      ref,
                      const BoardTabGameArgs(
                        gameId: 'game-1',
                        pgn: '',
                        label: 'Nestorovic vs Bryakin',
                        whiteName: 'Nestorovic, Dejan',
                        blackName: 'Bryakin, Mikhail',
                        tournamentTitle: '12th Serbian Cup',
                      ),
                      replaceActive: true,
                    );
                    overviewTabId = tabs.open(
                      TabKind.tournaments,
                      title: 'Tournaments',
                      reuseExisting: false,
                    );

                    setActiveTournament(ref, _event());
                    tabsState = ref.read(desktopTabsProvider);
                    tournamentByTab = ref.read(tournamentByTabIdProvider);
                  },
                  child: const Text('run'),
                );
              },
            ),
          ),
        ),
      );

      await tester.tap(find.text('run'));
      await tester.pump();

      expect(boardTabId, isNot(desktopHomeTabId));
      expect(overviewTabId, isNot(boardTabId));
      expect(overviewTabId, desktopHomeTabId);
      expect(tabsState.activeId, isNot(boardTabId));
      expect(tabsState.activeId, isNot(desktopHomeTabId));
      expect(tabsState.active?.kind, TabKind.tournamentDetail);
      expect(tournamentByTab[boardTabId]?.id, 'event-1');
      expect(tournamentByTab[tabsState.activeId]?.id, 'event-1');
      expect(
        tabsState.tabs.firstWhere((tab) => tab.id == boardTabId).kind,
        TabKind.board,
      );
    },
  );

  testWidgets('explicit new-tab tournament activation opens a separate tab', (
    tester,
  ) async {
    late DesktopTabsState tabsState;
    late Map<String, GroupEventCardModel> tournamentByTab;

    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: Consumer(
            builder: (context, ref, _) {
              return TextButton(
                onPressed: () {
                  setActiveTournament(ref, _event(), openInNewTab: true);
                  tabsState = ref.read(desktopTabsProvider);
                  tournamentByTab = ref.read(tournamentByTabIdProvider);
                },
                child: const Text('run'),
              );
            },
          ),
        ),
      ),
    );

    await tester.tap(find.text('run'));
    await tester.pump();

    expect(tabsState.tabs, hasLength(1));
    expect(tabsState.activeId, isNot('tournaments-default'));
    expect(tabsState.active?.kind, TabKind.tournamentDetail);
    expect(tournamentByTab[tabsState.activeId]?.id, 'event-1');
    expect(
      tabsState.tabs.where((tab) => tab.kind == TabKind.tournaments),
      isEmpty,
    );
  });

  testWidgets(
    'retained tournament tab restores its event context on A to B to A',
    (tester) async {
      final tabs = DesktopTabsNotifier();
      final tabA =
          tabs.navigateActive(TabKind.tournamentDetail, title: 'Event A')!;
      final tabB = tabs.open(
        TabKind.tournamentDetail,
        title: 'Event B',
        reuseExisting: false,
        focus: false,
      );
      final eventA = _event(id: 'event-a', title: 'Event A');
      final eventB = _event(id: 'event-b', title: 'Event B');
      late WidgetRef ref;

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            desktopTabsProvider.overrideWith((ref) => tabs),
            tournamentByTabIdProvider.overrideWith(
              (ref) => {tabA: eventA, tabB: eventB},
            ),
          ],
          child: MaterialApp(
            home: Consumer(
              builder: (context, widgetRef, _) {
                ref = widgetRef;
                final state = widgetRef.watch(desktopTabsProvider);
                final activeIndex = state.tabs.indexWhere(
                  (tab) => tab.id == state.activeId,
                );
                return PersistentIndexedStack(
                  index: activeIndex,
                  children: [
                    TournamentDetailContextOwner(tabId: tabA),
                    TournamentDetailContextOwner(tabId: tabB),
                  ],
                );
              },
            ),
          ),
        ),
      );
      await tester.pump();

      expect(ref.read(selectedBroadcastModelProvider)?.id, 'event-a');

      tabs.activate(tabB);
      await tester.pump();
      await tester.pump();
      expect(ref.read(selectedBroadcastModelProvider)?.id, 'event-b');

      tabs.activate(tabA);
      await tester.pump();
      await tester.pump();
      expect(ref.read(selectedBroadcastModelProvider)?.id, 'event-a');

      await tester.pump();
      expect(
        ref.read(selectedBroadcastModelProvider)?.id,
        'event-a',
        reason: 'the retained inactive B owner must not write context back',
      );
    },
  );
}

GroupEventCardModel _event({String id = 'event-1', String? title}) {
  return GroupEventCardModel(
    id: id,
    title: title ?? '12th Serbian Cup',
    dates: 'May 21 - 24, 2026',
    maxAvgElo: 2351,
    timeUntilStart: 'Ongoing',
    tourEventCategory: TourEventCategory.ongoing,
    timeControl: 'Standard',
    endDate: DateTime.utc(2026, 5, 24),
    startDate: DateTime.utc(2026, 5, 21),
  );
}

class _UnavailableCoverage extends _PrimaryTour implements TourRepository {
  _UnavailableCoverage(this.stale);

  final bool stale;
  final lookups = <String>[];
  final loadedGroups = <String>[];

  @override
  Future<GroupBroadcast> getGroupBroadcastById(String id) async {
    lookups.add(id);
    if (stale && id == 'event-1') {
      return GroupBroadcast(
        id: id,
        createdAt: DateTime.utc(2026),
        name: 'Cup',
        search: const [],
      );
    }
    throw StateError('Group unavailable');
  }

  @override
  Future<List<Tour>> getTourByGroupId(String groupId) async {
    loadedGroups.add(groupId);
    return const [];
  }
}

class _PrimaryTour implements GroupBroadcastRepository {
  @override
  Future<({String id, String slug})?> getPrimaryTourSlugAndId(
    String groupId,
  ) async => (id: 'tour-1', slug: 'serbian-cup');

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
