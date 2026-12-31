import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:chessever/desktop/services/desktop_share_actions.dart';
import 'package:chessever/utils/event_time_control.dart';
import 'package:chessever/desktop/events/desktop_events.dart';
import 'package:chessever/desktop/events/desktop_events_panes.dart';
import 'package:chessever/desktop/events/phone_event_header.dart';
import 'package:chessever/desktop/services/desktop_web_location.dart';
import 'package:chessever/desktop/state/active_board_game.dart';
import 'package:chessever/desktop/state/active_tournament.dart';
import 'package:chessever/desktop/state/desktop_tabs.dart';
import 'package:chessever/desktop/state/event_artwork_provider.dart';
import 'package:chessever/widgets/event_card/event_image_provider.dart';
import 'package:chessever/desktop/panes/tournament_detail_pane.dart';
import 'package:chessever/providers/for_you_games_logic.dart';
import 'package:chessever/providers/for_you_games_provider.dart';
import 'package:chessever/repository/supabase/game/games.dart';
import 'package:chessever/repository/supabase/group_broadcast/group_broadcast.dart';
import 'package:chessever/repository/supabase/group_broadcast/group_tour_repository.dart';
import 'package:chessever/repository/local_storage/tournament/games/games_local_storage.dart';
import 'package:chessever/repository/supabase/round/round.dart';
import 'package:chessever/repository/supabase/round/round_repository.dart';
import 'package:chessever/screens/tour_detail/games_tour/providers/live_rounds_id_provider.dart';
import 'package:chessever/repository/supabase/tour/tour.dart';
import 'package:chessever/repository/supabase/tour/tour_repository.dart';
import 'package:chessever/screens/group_event/model/tour_event_card_model.dart';
import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever/screens/tour_detail/games_tour/providers/games_tour_provider.dart';
import 'package:chessever/screens/tour_detail/games_tour/providers/live_tour_id_provider.dart';
import 'package:chessever/screens/tour_detail/provider/tour_detail_mode_provider.dart';
import 'package:chessever/screens/group_event/providers/live_group_broadcast_id_provider.dart';
import 'package:chessever/screens/tour_detail/provider/tour_detail_repo_provider.dart';
import 'package:chessever/screens/tour_detail/provider/tour_selection_logic.dart';
import 'package:chessever/screens/tour_detail/provider/tour_detail_screen_provider.dart';
import 'package:chessever/widgets/persistent_tab_state.dart';

void main() {
  test(
    'a bare event link follows play to Blitz and a Rapid link stays there',
    () async {
      const path = '/events/fide-world-rapid-blitz-2026/games';
      final client = MockClient((request) async {
        final tour = request.url.queryParameters['tour'] ?? 'rapid';
        return http.Response(
          jsonEncode({
            'card': {
              'slug': 'fide-world-rapid-blitz-2026',
              'title': 'World Rapid & Blitz',
              'state': 'live',
            },
            'sections': ['about', 'games', 'players'],
            'initialSection': 'games',
            'tours': [
              {'id': 'rapid'},
              {'id': 'blitz'},
            ],
            'tour': tour,
            'rounds': [
              {'id': '$tour-1'},
            ],
          }),
          200,
        );
      });
      final container = ProviderContainer(
        overrides: [
          sectionPicksProvider.overrideWithValue(SectionPicks(store: null)),
          groupBroadcastRepositoryProvider.overrideWithValue(_RapidThenBlitz()),
          desktopEventsReaderProvider.overrideWithValue(
            DesktopEventsReader(client),
          ),
        ],
      );
      addTearDown(container.dispose);
      Future<EventDetails?> open(String suffix, {String path = path}) {
        final location = parseEventLocation(Uri.parse('$path$suffix'))!;
        return container.read(
          eventDetailsProvider(detailsForEvent(location)).future,
        );
      }

      final games = await open('');
      expect(games?.tour, 'blitz');
      expect(games?.rounds.single['id'], 'blitz-1');
      // Standings opened the first section while Games opened this one.
      final standings = path.replaceFirst('games', 'standings');
      expect((await open('', path: standings))?.tour, 'blitz');
      expect(
        (await open(
          '',
          path: '${path.replaceFirst('/games', '')}?tab=home',
        ))?.tour,
        'blitz',
      );
      expect((await open('?tour=rapid'))?.tour, 'rapid');
      expect((await open('?round=rapid-1'))?.tour, 'rapid');
    },
  );

  testWidgets(
    'Home shows an event and its address immediately, then replaces it with the canonical path',
    (tester) async {
      final response = Completer<http.Response>();
      final detail = Completer<http.Response>();
      var resolverCalls = 0;
      final rounds = _HomeRounds();
      final container = ProviderContainer(
        overrides: [
          sectionPicksProvider.overrideWithValue(SectionPicks(store: null)),
          groupBroadcastRepositoryProvider.overrideWithValue(_PrimaryTour()),
          initialGroupToursProvider.overrideWith((_, _) async => const []),
          roundRepositoryProvider.overrideWithValue(rounds),
          gamesLocalStorage.overrideWith(_HomeGames.new),
          shouldStreamProvider.overrideWith((_) => false),
          liveRoundsIdProvider.overrideWith((_) => Stream.value(const [])),
          desktopEventsReaderProvider.overrideWithValue(
            DesktopEventsReader(
              MockClient((request) {
                if (request.url.path.endsWith('/resolve')) {
                  resolverCalls++;
                  return response.future;
                }
                return detail.future;
              }),
            ),
          ),
        ],
      );
      addTearDown(container.dispose);
      final home = container.read(desktopWebLocationProvider);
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
                final active = ref.watch(desktopTabsProvider).active;
                if (active?.kind == TabKind.eventDetail) {
                  return Scaffold(
                    body: DesktopEventDetailPane(tabId: active!.id),
                  );
                }
                return TextButton(
                  onPressed: () => setActiveTournament(ref, _event()),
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
      final preview = container.read(desktopTabsProvider).active!;
      expect(preview.kind, TabKind.eventDetail);
      expect(
        container.read(eventPreviewByTabProvider)[preview.id]?.primaryTour,
        'tour-1',
      );
      expect(response.isCompleted, isFalse);
      expect(rounds.requestedTours, ['tour-1']);
      expect(find.text('12th Serbian Cup'), findsOneWidget);
      // The address changes with the click: the group's broadcast link,
      // which the phone and the website both open on this event.
      const provisional = '/broadcast/12th-serbian-cup/event-1';
      expect(container.read(desktopWebLocationProvider), provisional);
      expect(home, isNot(provisional));

      response.complete(
        http.Response('{"path":"/events/serbian-cup/games"}', 200),
      );
      await tester.pump();
      expect(container.read(desktopTabsProvider).activeId, preview.id);
      expect(find.text('12th Serbian Cup'), findsOneWidget);
      expect(
        container.read(desktopTabsProvider).active?.kind,
        TabKind.eventDetail,
      );
      expect(
        container.read(desktopWebLocationProvider),
        '/events/serbian-cup/games',
      );
      // Only the provisional address precedes the canonical one, and the
      // canonical one replaces it in place.
      expect(locations.where((path) => path.startsWith('/broadcast')), [
        provisional,
      ]);
      expect(container.read(eventCanonicalizationProvider), (
        tabId: preview.id,
        from: provisional,
        to: '/events/serbian-cup/games',
      ));
      detail.complete(
        http.Response(
          '{"card":{"slug":"serbian-cup","title":"Official Serbian Cup","state":"live"},"sections":["games"],"initialSection":"games"}',
          200,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Official Serbian Cup'), findsOneWidget);
      container.read(desktopTabsProvider.notifier).showHome();
      await tester.pump();
      await tester.tap(find.text('Open Home event'));
      expect(
        container.read(desktopWebLocationProvider),
        '/events/serbian-cup/games',
      );
      await tester.pumpAndSettle();
      expect(resolverCalls, 1);
    },
  );

  for (final (id, slug, previewFails) in [
    ('tour-1', 'serbian-cup', false),
    ('tour-2', 'serbian-cup', false),
    ('tour-1', 'renamed', false),
    ('tour-2', 'serbian-cup', true),
    ('tour-1', 'serbian-cup', true),
  ]) {
    final preview = previewFails ? 'failed preview' : 'preview';
    testWidgets('Home verifies $preview against primary $id / $slug', (
      tester,
    ) async {
      final repo = _DelayedPrimary();
      final calls = <(String?, String?)>[];
      final reader = DesktopEventsReader(
        MockClient((request) async {
          final q = request.url.queryParameters;
          calls.add((q['id'], q['slug']));
          if (previewFails && calls.length == 1) {
            throw http.ClientException('Preview no longer resolves');
          }
          final target =
              q['id'] == id && q['slug'] == slug ? 'correct' : 'wrong';
          return http.Response('{"path":"/events/$target/games"}', 200);
        }),
      );
      final container = ProviderContainer(
        overrides: [
          sectionPicksProvider.overrideWithValue(SectionPicks(store: null)),
          groupBroadcastRepositoryProvider.overrideWithValue(repo),
          desktopEventsReaderProvider.overrideWithValue(reader),
          eventArtworkProvider.overrideWith(
            (_, key) async => EventImageData(
              imageUrl: 'https://example.org/$key.webp',
              location: 'Belgrade',
            ),
          ),
        ],
      );
      addTearDown(container.dispose);
      final cover = container.listen(
        eventArtworkProvider('event-1'),
        (_, _) {},
      );
      addTearDown(cover.close);
      await container.read(eventArtworkProvider('event-1').future);
      container.read(forYouTopGamesSnapshotCacheProvider.notifier).state = {
        'event-1': ForYouEventGamesSnapshot(
          eventId: 'event-1',
          tourId: 'tour-1',
          visibleGames: [_PreviewGame()],
          pinnedIds: const [],
        ),
      };
      late WidgetRef ref;
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: Consumer(
            builder: (_, value, _) {
              ref = value;
              return const SizedBox();
            },
          ),
        ),
      );
      final home = container.read(desktopWebLocationProvider);
      final opening = setActiveTournament(ref, _event());
      final activeId = container.read(desktopTabsProvider).activeId!;
      final card = container.read(eventPreviewByTabProvider)[activeId]!.card;
      expect(card.image, 'https://example.org/event-1.webp');
      expect(card.location, 'Belgrade');
      await tester.pump();
      expect(
        container.read(desktopTabsProvider).active?.kind,
        TabKind.eventDetail,
      );
      expect(home, isNot('/broadcast/12th-serbian-cup/event-1'));
      expect(
        container.read(desktopWebLocationProvider),
        '/broadcast/12th-serbian-cup/event-1',
      );
      final early = calls.toList();
      repo.primary.complete((id: id, slug: slug));
      await opening;
      await tester.pump();
      expect(early, [('tour-1', 'serbian-cup')]);
      expect(calls, [
        ('tour-1', 'serbian-cup'),
        if (id != 'tour-1' || slug != 'serbian-cup') (id, slug),
      ]);
      if (previewFails && calls.length == 1) {
        final active = container.read(desktopTabsProvider).active;
        expect(active?.kind, TabKind.tournamentDetail);
        expect(
          container.read(tournamentByTabIdProvider)[active!.id]?.id,
          'event-1',
        );
        // The broadcast workspace keeps the address the click wrote.
        expect(
          container.read(desktopWebLocationProvider),
          '/broadcast/12th-serbian-cup/event-1',
        );
      } else {
        expect(
          container.read(desktopWebLocationProvider),
          '/events/correct/games',
        );
      }
    });
  }

  for (final (tour, stale, multiple) in [
    ('tour-1', false, false),
    ('redirected', false, false),
    ('tour-1', true, false),
    ('tour-1', false, true),
  ]) {
    final scenario =
        stale
            ? 'a group that lost its tour'
            : multiple
            ? 'a multi-tour event'
            : 'catalog tour $tour';
    testWidgets('Home resolves the correct group for $scenario', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final waitForGroup = multiple ? Completer<void>() : null;
      final repo = _UnavailableCoverage(stale, waitForGroup?.future);
      final startedGames = <String>[];
      final disposedGames = <String>[];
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
            'tours': [
              {'id': tour, 'title': 'Cup'},
              if (multiple) {'id': 'other-tour', 'title': 'Open'},
            ],
          }),
          200,
        );
      });
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sectionPicksProvider.overrideWithValue(SectionPicks(store: null)),
            groupBroadcastRepositoryProvider.overrideWithValue(repo),
            tourRepositoryProvider.overrideWithValue(repo),
            liveRoundsIdProvider.overrideWith((_) => Stream.value(const [])),
            gamesTourProvider.overrideWith((ref, id) {
              startedGames.add(id);
              ref.onDispose(() => disposedGames.add(id));
              return _PendingGames();
            }),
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
                    onPressed: () => setActiveTournament(ref, _event()),
                    child: const Text('Open'),
                  );
                },
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      if (waitForGroup != null) {
        // A multi-section catalog can arrive before the group. The verified
        // tour's request must stay subscribed across that transition.
        for (var i = 0; i < 6; i++) {
          await tester.pump(const Duration(milliseconds: 16));
        }
        expect(find.text('Cup'), findsWidgets); // Title and section selector.
        expect(startedGames, ['tour-1']);
        expect(disposedGames, isEmpty);
        waitForGroup.complete();
      }
      await tester.pumpAndSettle();
      // Start with Home's verified group while the catalog is pending.
      // A redirect or an unavailable group still resolves the final tour once.
      expect(repo.lookups, ['event-1', tour]);
      // Both reads begin on Home. A failed or stale group never causes
      // a second load of its sections or a second games request.
      expect(repo.loadedGroups, ['event-1']);
      expect(startedGames, ['tour-1']);
      expect(disposedGames, startedGames);
      expect(find.text('Game coverage could not be loaded.'), findsOneWidget);
    });
  }

  testWidgets('a broadcast opens the Events page and resolves it in place', (
    tester,
  ) async {
    final response = Completer<http.Response>();
    final container = ProviderContainer(
      overrides: [
        sectionPicksProvider.overrideWithValue(SectionPicks(store: null)),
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
    // Every caller lands on the Events page, never the broadcast workspace.
    expect(provisional.kind, TabKind.eventDetail);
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

  group('tab history', () {
    late ProviderContainer container;
    late Map<String, Completer<http.Response>> answers;
    late WidgetRef ref;
    DesktopTabsNotifier tabs() => container.read(desktopTabsProvider.notifier);
    DesktopTab active() => container.read(desktopTabsProvider).active!;
    EventLocation? location() =>
        container.read(eventLocationByTabProvider)[active().id];
    EventPagePreview? preview() =>
        container.read(eventPreviewByTabProvider)[active().id];
    void answer(String slug) => answers[slug]!.complete(
      http.Response('{"path":"/events/$slug/games"}', 200),
    );

    Future<void> mount(
      WidgetTester tester, {
      GroupBroadcastRepository? groups,
    }) async {
      answers = {
        for (final slug in ['event-a', 'event-b']) slug: Completer(),
      };
      container = ProviderContainer(
        overrides: [
          sectionPicksProvider.overrideWithValue(SectionPicks(store: null)),
          groupBroadcastRepositoryProvider.overrideWithValue(
            groups ?? _OwnPrimaryTour(),
          ),
          desktopEventsReaderProvider.overrideWithValue(
            DesktopEventsReader(
              MockClient(
                (request) =>
                    answers[request.url.queryParameters['slug']]!.future,
              ),
            ),
          ),
        ],
      );
      addTearDown(container.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: Consumer(
            builder: (_, widgetRef, _) {
              ref = widgetRef;
              return const SizedBox();
            },
          ),
        ),
      );
    }

    testWidgets('Back and Forward show the event each entry names', (
      tester,
    ) async {
      await mount(tester);
      unawaited(
        setActiveTournament(ref, _event(id: 'event-a', title: 'Event A')),
      );
      answer('event-a');
      await tester.pump();
      final tab = active().id;
      unawaited(
        setActiveTournament(ref, _event(id: 'event-b', title: 'Event B')),
      );
      answer('event-b');
      await tester.pump();
      expect(active().id, tab);
      expect(location()?.slug, 'event-b');

      tabs().goBack();
      expect(active().title, 'Event A');
      expect(location()?.slug, 'event-a');
      expect(preview()?.card.title, 'Event A');
      expect(
        container.read(homeEventSourceByTabProvider)[tab]?.groupId,
        'event-a',
      );
      expect(
        container.read(desktopWebLocationProvider),
        '/events/event-a/games',
      );

      tabs().goForward();
      expect(active().title, 'Event B');
      expect(location()?.slug, 'event-b');
      expect(preview()?.card.title, 'Event B');
    });

    testWidgets('an event opening over another never answers for it', (
      tester,
    ) async {
      await mount(tester);
      unawaited(
        setActiveTournament(ref, _event(id: 'event-a', title: 'Event A')),
      );
      answer('event-a');
      await tester.pump();
      final tab = active().id;
      final first = location()!;
      unawaited(
        setActiveTournament(ref, _event(id: 'event-b', title: 'Event B')),
      );
      await tester.pump();
      expect(active().id, tab);
      expect(preview()?.opening, isNotNull);
      expect(location(), isNull);
      expect(container.read(homeEventSourceByTabProvider)[tab], isNull);

      // Opening the first event again must not take this page's place.
      expect(openEventLocation(container, first), isNot(tab));
      expect(location()?.slug, 'event-a');
      tabs().activate(tab);
      expect(active().title, 'Event B');
      expect(preview()?.opening, isNotNull);

      tabs().goBack();
      expect(active().title, 'Event A');
      expect(location()?.slug, 'event-a');
      answer('event-b');
      await tester.pump();
      expect(location()?.slug, 'event-a');
    });

    for (final from in [TabKind.eventDetail, TabKind.playerProfile]) {
      testWidgets(
        'an event that resolves after Back to ${from.name} is ready on Forward',
        (tester) async {
          await mount(tester);
          if (from == TabKind.eventDetail) {
            unawaited(
              setActiveTournament(ref, _event(id: 'event-a', title: 'Event A')),
            );
            answer('event-a');
            await tester.pump();
          } else {
            tabs().open(from, title: 'Player');
          }
          unawaited(
            setActiveTournament(ref, _event(id: 'event-b', title: 'Event B')),
          );
          await tester.pump();
          expect(preview()?.opening, isNotNull);
          tabs().goBack();
          expect(active().kind, from);

          answer('event-b');
          await tester.pump();
          // The late answer never touches the page the reader went back to.
          expect(active().kind, from);
          if (from == TabKind.eventDetail) {
            expect(location()?.slug, 'event-a');
          }

          tabs().goForward();
          expect(active().kind, TabKind.eventDetail);
          expect(preview()?.opening, isNull);
          expect(preview()?.primaryTour, 'event-b');
          expect(
            container.read(desktopWebLocationProvider),
            '/events/event-b/games',
          );
        },
      );
    }

    testWidgets('a primary tour found after Back is kept for Forward', (
      tester,
    ) async {
      final groups = _DelayedPrimary();
      await mount(tester, groups: groups);
      tabs().open(TabKind.playerProfile, title: 'Player');
      unawaited(
        setActiveTournament(ref, _event(id: 'event-b', title: 'Event B')),
      );
      tabs().goBack();
      groups.primary.complete((id: 'event-b', slug: 'event-b'));
      await tester.pump();
      tabs().goForward();
      expect(preview()?.opening, isNotNull);
      expect(preview()?.primaryTour, 'event-b');
      // Back on the page before the address: it resolves in place.
      answer('event-b');
      await tester.pump();
      expect(preview()?.opening, isNull);
      expect(location()?.slug, 'event-b');
    });

    testWidgets('an event without an address opens its broadcast on Forward', (
      tester,
    ) async {
      await mount(tester);
      tabs().open(TabKind.playerProfile, title: 'Player');
      unawaited(
        setActiveTournament(ref, _event(id: 'event-b', title: 'Event B')),
      );
      await tester.pump();
      tabs().goBack();
      answers['event-b']!.complete(http.Response('', 404));
      await tester.pump();
      expect(active().kind, TabKind.playerProfile);
      tabs().goForward();
      expect(active().kind, TabKind.tournamentDetail);
      expect(
        container.read(tournamentByTabIdProvider)[active().id]?.id,
        'event-b',
      );
    });
  });

  group('address warmup', () {
    late ProviderContainer container;
    late List<String> asked;
    late Map<String, Completer<http.Response>> answers;
    late WidgetRef ref;
    EventAddressWarmup warmup() => container.read(eventAddressWarmupProvider);
    void answer(String id) => answers[id]!.complete(
      http.Response('{"path":"/events/$id/games?tour=$id"}', 200),
    );

    Future<void> mount(
      WidgetTester tester, {
      GroupBroadcastRepository? groups,
    }) async {
      asked = [];
      answers = {};
      container = ProviderContainer(
        overrides: [
          sectionPicksProvider.overrideWithValue(SectionPicks(store: null)),
          groupBroadcastRepositoryProvider.overrideWithValue(
            groups ?? _OwnPrimaryTour(),
          ),
          desktopEventsReaderProvider.overrideWithValue(
            DesktopEventsReader(
              MockClient((request) {
                final id = request.url.queryParameters['id']!;
                asked.add(id);
                return (answers[id] ??= Completer()).future;
              }),
            ),
          ),
        ],
      );
      addTearDown(container.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: Consumer(
            builder: (_, widgetRef, _) {
              ref = widgetRef;
              return const SizedBox();
            },
          ),
        ),
      );
    }

    testWidgets('a warmed event opens on its final address', (tester) async {
      await mount(tester);
      warmup().request(_event(id: 'a'), () => true);
      await tester.pump();
      answer('a');
      await tester.pump();
      final addresses = <String>[];
      container.listen(
        desktopWebLocationProvider,
        (_, next) => addresses.add(next),
      );
      unawaited(setActiveTournament(ref, _event(id: 'a')));
      await tester.pump();
      expect(addresses.toSet(), {'/events/a/games?tour=a'});
      expect(asked, ['a']);
    });

    testWidgets('a tap, the card and a link follow play and the pick', (
      tester,
    ) async {
      await mount(tester, groups: _RapidThenBlitz());
      final live = container.read(knownLiveTourIdsProvider.notifier);
      String speed() => container.read(
        eventCardSpeedProvider((
          id: 'a',
          title: 'World Rapid & Blitz',
          timeControl: 'Rapid',
        )),
      );
      Future<String?> link() =>
          resolveDesktopEventShareUrl(ref: ref, event: _event(id: 'a'));
      Future<void> tap() async {
        unawaited(setActiveTournament(ref, _event(id: 'a')));
        await tester.pump();
      }

      expect(speed(), '', reason: 'the event stores only one of its two');
      live.state = {'rapid'};
      warmup().request(_event(id: 'a'), () => true);
      await tester.pump();
      answer('rapid');
      await tester.pump();
      expect(speed(), 'Rapid');

      // The address remembered during the Rapid does not outlive it.
      live.state = {'blitz'};
      expect(speed(), 'Blitz');
      await tap();
      answer('blitz');
      await tester.pump();
      expect(asked, ['rapid', 'blitz']);
      final location = container.read(desktopWebLocationProvider);
      expect(location, '/events/blitz/games?tour=blitz');

      // A pick is the reader's own: the card and a link keep to the play.
      container.read(sectionPicksProvider).save('rapid');
      await tap();
      await tester.pump();
      expect(
        container.read(desktopWebLocationProvider),
        '/events/rapid/games?tour=rapid',
      );
      expect(speed(), 'Blitz');
      expect(await link(), 'https://chessever.com$location');
    });

    testWidgets('opening an event joins the lookup already running', (
      tester,
    ) async {
      await mount(tester);
      warmup().request(_event(id: 'a'), () => true);
      await tester.pump();
      unawaited(setActiveTournament(ref, _event(id: 'a')));
      await tester.pump();
      final tab = container.read(desktopTabsProvider).activeId;
      expect(container.read(eventPreviewByTabProvider)[tab]?.primaryTour, 'a');
      answer('a');
      await tester.pump();
      expect(asked, ['a']);
      expect(
        container.read(desktopWebLocationProvider),
        '/events/a/games?tour=a',
      );
    });

    testWidgets('looks up two cards at a time and skips those gone', (
      tester,
    ) async {
      await mount(tester);
      var visible = true;
      for (final id in ['a', 'b', 'c', 'd']) {
        warmup().request(_event(id: id), () => id != 'c' || visible);
      }
      warmup().request(_communityEvent(), () => true);
      await tester.pump();
      expect(asked, ['a', 'b']);
      visible = false;
      answer('a');
      await tester.pump();
      expect(asked, ['a', 'b', 'd']);
      // A failed lookup frees its place and is asked again on opening.
      answers['b']!.complete(http.Response('', 503));
      answer('d');
      await tester.pump();
      warmup().request(_event(id: 'b'), () => true);
      warmup().request(_event(id: 'd'), () => true);
      await tester.pump();
      expect(asked, ['a', 'b', 'd', 'b']);
      answers['b'] = Completer();
    });
  });

  for (final (sections, completed) in [(1, false), (2, false), (2, true)]) {
    testWidgets('an opening event with $sections section(s) names its tab once '
        '(completed on Home: $completed)', (tester) async {
      resetEventStandingsMemory();
      final response = Completer<http.Response>();
      final container = ProviderContainer(
        overrides: [
          sectionPicksProvider.overrideWithValue(SectionPicks(store: null)),
          groupBroadcastRepositoryProvider.overrideWithValue(
            _UnavailableCoverage(true, null),
          ),
          initialGroupToursProvider.overrideWith(
            (_, group) async => [
              for (var i = 1; i <= sections; i++)
                Tour(
                  id: 'tour-$i',
                  name: 'Section $i',
                  slug: 'section-$i',
                  info: const TourInfo(),
                  createdAt: DateTime.utc(2026, 5),
                  url: '',
                  tier: 1,
                  dates: const [],
                  players: const [],
                  groupBroadcastId: group,
                ),
            ],
          ),
          // Scheduled, with nothing played yet.
          roundRepositoryProvider.overrideWithValue(_ScheduledRounds()),
          gamesLocalStorage.overrideWith(_HomeGames.new),
          shouldStreamProvider.overrideWith((_) => false),
          liveTourIdProvider.overrideWith((_) => Stream.value(const [])),
          liveRoundsIdProvider.overrideWith((_) => Stream.value(const [])),
          desktopEventsReaderProvider.overrideWithValue(
            DesktopEventsReader(
              MockClient((request) async {
                final path = request.url.path;
                if (path.endsWith('/resolve')) return response.future;
                if (path.endsWith('/directory')) {
                  // The Events list still calls it current.
                  return http.Response(
                    jsonEncode({
                      'view': 'timeline',
                      'groups': [
                        {
                          'title': 'Between rounds',
                          'cards': [
                            {
                              'slug': 'serbian-cup',
                              'title': 'Serbian Cup in the list',
                              'state': 'current',
                              'start': '2026-05-21',
                            },
                          ],
                        },
                      ],
                    }),
                    200,
                  );
                }
                return Completer<http.Response>().future;
              }),
            ),
          ),
        ],
      );
      addTearDown(container.dispose);
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            home: Consumer(
              builder: (context, ref, _) {
                final active = ref.watch(desktopTabsProvider).active;
                return active?.kind == TabKind.eventDetail
                    ? Scaffold(body: DesktopEventDetailPane(tabId: active!.id))
                    : TextButton(
                      onPressed:
                          () => setActiveTournament(
                            ref,
                            _event().copyWith(
                              tourEventCategory:
                                  completed
                                      ? TourEventCategory.completed
                                      : null,
                            ),
                          ),
                      child: const Text('Open'),
                    );
              },
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      final labels = <String>{};
      Future<void> watch() async {
        for (var i = 0; i < 8; i++) {
          await tester.pump(const Duration(milliseconds: 20));
          for (final label in ['Players', 'Standings']) {
            if (find.text(label).evaluate().isNotEmpty) labels.add(label);
          }
        }
      }

      await watch();
      final expected = {sections == 1 || completed ? 'Standings' : 'Players'};
      expect(labels, expected);
      response.complete(
        http.Response('{"path":"/events/serbian-cup/games"}', 200),
      );
      await watch();
      expect(find.text('Serbian Cup in the list'), findsOneWidget);
      expect(labels, expected);
      await tester.pumpWidget(const SizedBox.shrink());
      for (var second = 0; second < 60; second++) {
        await tester.pump(const Duration(seconds: 1));
      }
    });
  }

  for (final played in [true, false]) {
    testWidgets(
      'a tab has no name until its tour is checked (played: $played)',
      (tester) async {
        resetEventStandingsMemory();
        final rounds = _CheckedRounds();
        final container = ProviderContainer(
          overrides: [
            sectionPicksProvider.overrideWithValue(SectionPicks(store: null)),
            groupBroadcastRepositoryProvider.overrideWithValue(
              _UnavailableCoverage(true, null),
            ),
            initialGroupToursProvider.overrideWith((_, _) async => const []),
            roundRepositoryProvider.overrideWithValue(rounds),
            gamesLocalStorage.overrideWith(_HomeGames.new),
            shouldStreamProvider.overrideWith((_) => false),
            liveTourIdProvider.overrideWith((_) => Stream.value(const [])),
            liveRoundsIdProvider.overrideWith((_) => Stream.value(const [])),
            desktopEventsReaderProvider.overrideWithValue(
              DesktopEventsReader(
                MockClient(
                  (_) async => http.Response(
                    jsonEncode({
                      'card': {
                        'slug': 'cup',
                        'title': 'Cup',
                        'state': 'current',
                        'start': '2026-05-21',
                      },
                      'sections': ['about', 'games', 'schedule'],
                      'initialSection': 'games',
                      'coverage': ['standings'],
                      'tour': 'tour-1',
                      'tours': [
                        {'id': 'tour-1', 'title': 'One'},
                        {'id': 'tour-2', 'title': 'Two'},
                      ],
                    }),
                    200,
                  ),
                ),
              ),
            ),
          ],
        );
        addTearDown(container.dispose);
        await tester.binding.setSurfaceSize(const Size(1280, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        final tab = openEventLocation(
          container,
          parseEventLocation(Uri.parse('/events/cup/games?tour=tour-1'))!,
        );
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              home: Scaffold(body: DesktopEventDetailPane(tabId: tab)),
            ),
          ),
        );
        for (var i = 0; i < 6; i++) {
          await tester.pump(const Duration(milliseconds: 20));
        }
        expect(find.text('Schedule'), findsOneWidget);
        expect(find.byType(EventTabNamePending), findsOneWidget);
        expect(find.text('Players'), findsNothing);
        expect(find.text('Standings'), findsNothing);
        rounds.latest.complete(
          played
              ? (await _ScheduledRounds().getRoundsByTourId('x')).first
              : null,
        );
        for (var i = 0; i < 4; i++) {
          await tester.pump(const Duration(milliseconds: 20));
        }
        expect(find.byType(EventTabNamePending), findsNothing);
        expect(find.text(played ? 'Standings' : 'Players'), findsOneWidget);
        await tester.pumpWidget(const SizedBox.shrink());
        for (var second = 0; second < 60; second++) {
          await tester.pump(const Duration(seconds: 1));
        }
      },
    );
  }

  testWidgets('a community event from tabless Home opens an event tab', (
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
                  setActiveTournament(ref, _communityEvent());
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
                    setActiveTournament(ref, _communityEvent());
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

                    setActiveTournament(ref, _communityEvent());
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

  testWidgets(
    'explicit new-tab community event activation opens a separate tab',
    (tester) async {
      late DesktopTabsState tabsState;
      late Map<String, GroupEventCardModel> tournamentByTab;

      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: Consumer(
              builder: (context, ref, _) {
                return TextButton(
                  onPressed: () {
                    setActiveTournament(
                      ref,
                      _communityEvent(),
                      openInNewTab: true,
                    );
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
    },
  );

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

/// A calendar (community) event has no Events page, so it keeps the
/// Tournament-Detail pane. Broadcasts always open the Events page.
GroupEventCardModel _communityEvent() =>
    _event().copyWith(eventSource: EventSource.communityEvent);

/// Each group's primary tour is named after the group.
class _OwnPrimaryTour extends _PrimaryTour {
  @override
  Future<({String id, String slug})?> getPrimaryTourSlugAndId(
    String groupId,
  ) async => (id: groupId, slug: groupId);
}

/// Two sections that both play today, on different days otherwise.
class _RapidThenBlitz extends _PrimaryTour {
  @override
  Future<List<OpenableSection>> getEventSections(List<String> ids) =>
      getOpenableSections('world');

  @override
  Future<List<OpenableSection>> getOpenableSections(String groupId) async {
    final now = DateTime.now();
    OpenableSection section(String id, int from, int to) => (
      id: id,
      slug: id,
      name: id,
      dates: [now.add(Duration(days: from)), now.add(Duration(days: to))],
      avgElo: 2700,
      isMirror: false,
      speed: timeControlBucketFor(id),
    );
    return [section('rapid', -2, 0), section('blitz', -1, 1)];
  }
}

class _ScheduledRounds extends _HomeRounds {
  @override
  Future<List<Round>> getRoundsByTourId(String tourId) async => [
    Round(
      id: 'round-1',
      slug: 'round-1',
      tourId: tourId,
      tourSlug: tourId,
      name: 'Round 1',
      createdAt: DateTime.utc(2026, 5),
      startsAt: DateTime.utc(2100),
      url: '',
    ),
  ];
}

class _CheckedRounds extends _HomeRounds {
  final latest = Completer<Round?>();
  @override
  Future<Round?> getLatestRoundByLastMove(String tourId) => latest.future;
}

class _DelayedPrimary extends _PrimaryTour {
  final primary = Completer<({String id, String slug})?>();
  @override
  Future<({String id, String slug})?> getPrimaryTourSlugAndId(String groupId) =>
      primary.future;
}

class _PreviewGame extends Fake implements GamesTourModel {
  @override
  String get tourId => 'tour-1';
  @override
  String get tourSlug => 'serbian-cup';
}

class _PendingGames extends StateNotifier<AsyncValue<List<Games>>>
    implements GamesTourNotifier {
  _PendingGames() : super(const AsyncLoading());

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _UnavailableCoverage extends _PrimaryTour implements TourRepository {
  _UnavailableCoverage(this.stale, this.waitForGroup);

  final bool stale;
  final Future<void>? waitForGroup;
  final lookups = <String>[];
  final loadedGroups = <String>[];

  @override
  Future<GroupBroadcast> getGroupBroadcastById(String id) async {
    lookups.add(id);
    if (waitForGroup != null) await waitForGroup;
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

  // Both repositories have one, with different answers. This one has none.
  @override
  Future<Never> getEventSections(Object id) async =>
      throw StateError('Sections unavailable');
}

class _PrimaryTour implements GroupBroadcastRepository {
  @override
  Future<({String id, String slug})?> getPrimaryTourSlugAndId(
    String groupId,
  ) async => (id: 'tour-1', slug: 'serbian-cup');

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _HomeRounds implements RoundRepository {
  final requestedTours = <String>[];

  @override
  Future<List<Round>> getRoundsByTourId(String tourId) async {
    requestedTours.add(tourId);
    return [];
  }

  @override
  Future<Round?> getLatestRoundByLastMove(String tourId) async => null;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _HomeGames extends GamesLocalStorage {
  _HomeGames(super.ref);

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
