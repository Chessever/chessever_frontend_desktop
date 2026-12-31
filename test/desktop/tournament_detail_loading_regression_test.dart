import 'dart:async';
import 'dart:convert';

import 'package:chessever/providers/auth_state_provider.dart';
import 'package:chessever/repository/local_storage/tournament/games/games_local_storage.dart';
import 'package:chessever/repository/sqlite/app_database.dart';
import 'package:chessever/repository/supabase/game/game_repository.dart';
import 'package:chessever/repository/supabase/game/games.dart';
import 'package:chessever/repository/supabase/group_broadcast/group_broadcast.dart';
import 'package:chessever/repository/supabase/round/round.dart';
import 'package:chessever/repository/supabase/round/round_repository.dart';
import 'package:chessever/repository/supabase/settings/settings.dart';
import 'package:chessever/repository/supabase/settings/settings_repository.dart';
import 'package:chessever/repository/supabase/tour/event_tours_reader.dart';
import 'package:chessever/repository/supabase/tour/tour.dart';
import 'package:chessever/repository/supabase/tour/tour_repository.dart';
import 'package:chessever/screens/group_event/model/tour_detail_view_model.dart';
import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever/screens/tour_detail/games_tour/providers/games_app_bar_provider.dart';
import 'package:chessever/screens/tour_detail/games_tour/providers/games_auto_pin_provider.dart';
import 'package:chessever/screens/tour_detail/games_tour/providers/games_pin_provider.dart';
import 'package:chessever/screens/tour_detail/games_tour/providers/games_tour_grouped_provider.dart';
import 'package:chessever/screens/tour_detail/games_tour/providers/games_tour_provider.dart';
import 'package:chessever/screens/tour_detail/games_tour/providers/games_tour_screen_provider.dart';
import 'package:chessever/screens/tour_detail/games_tour/providers/knockout_tournament_state_provider.dart';
import 'package:chessever/screens/tour_detail/games_tour/providers/live_rounds_id_provider.dart';
import 'package:chessever/screens/tour_detail/games_tour/providers/live_tour_id_provider.dart';
import 'package:chessever/screens/tour_detail/games_tour/providers/on_screen_tours.dart';
import 'package:chessever/screens/tour_detail/player_tour/player_tour_screen_provider.dart';

import 'package:chessever/screens/tour_detail/provider/event_sections_watch.dart';
import 'package:chessever/screens/tour_detail/provider/tour_detail_mode_provider.dart';
import 'package:chessever/screens/tour_detail/provider/tour_detail_screen_provider.dart';

import 'package:clock/clock.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('sections added to an open event', () {
    test('an unchanged event costs one list of ids and no new state', () async {
      final event = await _OpenEvent.load(['open']);
      await event.look();
      expect(event.repository.idReads, 1);
      expect(event.repository.rowReads, isEmpty);
      expect(event.states, isEmpty);
    });

    test('only new rows are read, and the chosen section stays', () async {
      final event = await _OpenEvent.load(['open']);
      event.repository.add('knockout');
      event.repository.add('women');
      await event.look();
      expect(event.ids, ['open', 'knockout', 'women']);
      expect(event.repository.rowReads, [
        ['knockout', 'women'],
      ]);
      expect(event.detail.aboutTourModel.id, 'open');
      expect(event.states, hasLength(1));
      expect(
        event.container.read(addedSectionsProvider('open')).map((t) => t.id),
        ['knockout', 'women'],
      );
      expect(event.container.read(addedSectionsProvider('other')), isEmpty);

      await event.notifier.updateSelection('women', remember: false);
      event.repository.add('final');
      await event.look();
      expect(event.detail.aboutTourModel.id, 'women');
      expect(event.repository.rowReads.last, ['final']);
    });

    test('a section goes only when two answers in a row miss it', () async {
      final event = await _OpenEvent.load(['open', 'women']);
      final selected = event.detail.aboutTourModel.id;
      final other = event.ids.firstWhere((id) => id != selected);
      event.repository.remove(other);
      await event.look();
      expect(event.ids, hasLength(2));
      await event.look();
      expect(event.ids, [selected]);
      expect(event.detail.aboutTourModel.id, selected);
      expect(event.repository.rowReads, isEmpty);

      event.repository.add('final');
      event.repository.remove(selected);
      await event.look();
      expect(event.detail.aboutTourModel.id, selected);
      await event.look();
      expect(event.detail.aboutTourModel.id, 'final');
    });

    test('a failed or empty look leaves the page alone', () async {
      final event = await _OpenEvent.load(['open', 'women']);
      event.repository.failing = true;
      await event.look();
      event.repository.failing = false;
      event.repository.tours.clear();
      await event.look();
      await event.look();
      expect(event.ids, ['open', 'women']);
      expect(event.states, isEmpty);
    });

    test('looks are spaced out, never overlap and skip past events', () async {
      final event = await _OpenEvent.load(['open']);
      var now = DateTime.now();
      Future<void> look(Duration minAge) => withClock(
        Clock(() => now),
        () => event.notifier.refreshTourDetails(minAge: minAge),
      );
      await look(kSectionsAgeOnOpen);
      expect(event.repository.idReads, 0);
      now = now.add(const Duration(seconds: 31));
      await Future.wait([look(kSectionsAgeOnOpen), look(kSectionsAgeOnOpen)]);
      expect(event.repository.idReads, 1);
      now = now.add(const Duration(seconds: 31));
      await look(kSectionsAgeByItself);
      expect(event.repository.idReads, 1);
      await look(kSectionsAgeOnOpen);
      expect(event.repository.idReads, 2);
      now = now.add(const Duration(days: 2));
      await look(kSectionsAgeOnOpen);
      expect(event.repository.idReads, 2);
    });

    test('the shared edge answers first, and its failure is not passed on '
        'to the database', () async {
      final repository = _SectionsRepository(['open', 'final']);
      var status = 200;
      var body = '{"ids":["open","final"]}';
      final asked = <Uri>[];
      final reader = EventToursReader(
        MockClient((request) async {
          asked.add(request.url);
          return http.Response(body, status);
        }),
        () => repository,
      );
      expect(await reader.ids('event'), ['open', 'final']);
      expect(asked.single.path, '/api/event-tours');
      expect(asked.single.queryParameters, {'group': 'event'});
      body = jsonEncode({
        'tours': [repository.tours.last.toJson()],
      });
      expect((await reader.tours('event', ['final'])).single.id, 'final');
      body = '{"off":true}';
      expect(await reader.ids('event'), isNull);
      status = 503;
      await expectLater(reader.ids('event'), throwsA(anything));
      expect(repository.idReads, 0);
      status = 404;
      expect(await reader.ids('event'), ['open', 'final']);
      expect(repository.idReads, 1);
    });

    test('an open page looks every 3 minutes, soon after an unknown section '
        'goes live, and never once it is hidden', () {
      fakeAsync((time) {
        final looks = <Duration>[];
        var mayChange = true;
        var wait = Duration.zero;
        final watch = EventSectionsWatch(
          look: (_) => looks.add(time.elapsed),
          waitFor: (_) => wait,
          mayChangeNow: () => mayChange,
        )..start();
        expect(looks, [Duration.zero]);
        time.elapse(const Duration(seconds: 149));
        expect(looks, hasLength(1));
        time.elapse(const Duration(seconds: 62));
        expect(looks, hasLength(2));

        wait = const Duration(seconds: 40);
        watch.unknownTourWentLive();
        watch.unknownTourWentLive();
        time.elapse(const Duration(seconds: 41));
        expect(looks, hasLength(2));
        time.elapse(const Duration(seconds: 8));
        expect(looks, hasLength(3));

        watch.unknownTourWentLive();
        watch.stop();
        expect(time.pendingTimers, isEmpty);

        mayChange = false;
        watch.start();
        expect(time.pendingTimers, isEmpty);
      });
    });
  });

  group('a knockout page left open', () {
    final next = _round(
      id: 'beside-2',
      tourId: 'beside',
      startsAt: DateTime.utc(2026, 12, 30, 16, 5),
    );

    test('shows the next game of a stage beside the selected one', () {
      fakeAsync((async) {
        final page = _openKnockout(
          async,
          selected: 'Event | Semifinals',
          beside: 'Event | Finals',
        );
        expect(page.shown, {'h0', 'b1'});

        // The round and its pairing come first, the first move minutes later.
        page.rounds['beside']!.add(next);
        page.put(_pairing('b2', 'beside', 'beside-2'));
        page.wait(120);
        expect(page.shown, isNot(contains('b2')));

        page.put(_begun(page.games['b2']!));
        page.reads.clear();
        page.goLive(['here-1', 'beside-1', 'beside-2']);
        page.wait(6);
        expect(page.shown, contains('b2'));
        // One look at that round alone; the row itself is not read again.
        expect(page.readsOf('beside'), ['updates beside: beside-2']);

        // The move was a mistake and is taken back.
        page.put(_pairing('b2', 'beside', 'beside-2'));
        page.wait(100);
        expect(page.shown, isNot(contains('b2')));
        page.close();
      });
    });

    test('looks three times at most for a round without a move', () {
      fakeAsync((async) {
        final page = _openKnockout(
          async,
          selected: 'Event | Semifinals',
          beside: 'Event | Finals',
        );
        page.wait(5);
        page.reads.clear();
        // Live before the page has heard of the round.
        page.goLive(['here-1', 'beside-1', 'beside-2']);
        page.rounds['beside']!.add(next);
        page.wait(600);
        expect(
          page.readsOf('beside').where((read) => read.endsWith(': beside-2')),
          hasLength(3),
        );
        // Else the usual quiet cadence: once in 45 seconds.
        expect(page.readsOf('beside').length, lessThanOrEqualTo(3 + 14));

        page.registry.setAppVisible(false);
        page.reads.clear();
        page.rounds['beside']!.add(
          _round(
            id: 'beside-3',
            tourId: 'beside',
            startsAt: DateTime.utc(2026, 12, 30, 16, 20),
          ),
        );
        page.goLive(['beside-3']);
        page.wait(600);
        expect(page.readsOf('beside'), isEmpty);
        page.close();
      });
    });

    Iterable<String> looksAt(_OpenKnockoutPage page, String round) =>
        page.readsOf('beside').where((read) => read.endsWith(': $round'));

    test('a slow look costs no round one of its looks', () {
      fakeAsync((async) {
        final page = _openKnockout(
          async,
          selected: 'Event | Semifinals',
          beside: 'Event | Finals',
        );
        page.wait(5);
        page.readTakes = const Duration(seconds: 8);
        page.rounds['beside']!.add(next);
        page.goLive(['here-1', 'beside-1', 'beside-2']);
        while (looksAt(page, 'beside-2').isEmpty) {
          page.wait(1);
        }
        // Another round goes live while the first look is on its way.
        page.rounds['beside']!.add(
          _round(
            id: 'beside-3',
            tourId: 'beside',
            startsAt: DateTime.utc(2026, 12, 30, 16, 6),
          ),
        );
        page.goLive(['here-1', 'beside-1', 'beside-2', 'beside-3']);
        page.wait(300);
        final looks = [
          for (final read in page.readsOf('beside'))
            if (read.startsWith('updates') && !read.contains('beside-1')) read,
        ];
        for (final round in ['beside-2', 'beside-3']) {
          expect(looks.where((read) => read.contains(round)), hasLength(3));
        }
        page.close();
      });
    });

    test('a pause after failed reads costs no look either', () {
      fakeAsync((async) {
        final page = _openKnockout(
          async,
          selected: 'Event | Semifinals',
          beside: 'Event | Finals',
        );
        page.wait(5);
        page.failing = 'beside';
        int failed() =>
            page
                .readsOf('beside')
                .where((read) => read.startsWith('updates'))
                .length;
        // From the fifth failure on the pause is 45 seconds and more.
        for (var s = 0; s < 1200 && failed() < 5; s++) {
          page.wait(1);
        }
        expect(failed(), 5);
        page.failing = null;
        page.rounds['beside']!.add(next);
        page.goLive(['here-1', 'beside-1', 'beside-2']);
        page.wait(40);
        expect(looksAt(page, 'beside-2'), isEmpty);
        page.wait(120);
        expect(looksAt(page, 'beside-2'), hasLength(3));
        page.close();
      });
    });

    test('a round that went live just before the page was hidden is looked '
        'at on return', () {
      fakeAsync((async) {
        final page = _openKnockout(
          async,
          selected: 'Event | Semifinals',
          beside: 'Event | Finals',
        );
        page.rounds['beside']!.add(next);
        page.put(_pairing('b2', 'beside', 'beside-2'));
        page.wait(120);
        page.put(_begun(page.games['b2']!));
        page.goLive(['here-1', 'beside-1', 'beside-2']);
        page.wait(1);
        page.registry.setAppVisible(false);
        page.reads.clear();
        page.wait(60);
        expect(page.reads, isEmpty);

        page.registry.setAppVisible(true);
        page.wait(6);
        expect(page.shown, contains('b2'));
        expect(page.readsOf('beside'), ['updates beside: beside-2']);
        page.close();
      });
    });

    test('keeps the Open and the Women apart', () {
      fakeAsync((async) {
        final page = _openKnockout(
          async,
          selected: 'Event Open & Women | Open Knockout',
          beside: 'Event Open & Women | Women Knockout',
        );
        Round stage(String id, String name, DateTime start) => Round(
          id: id,
          slug: name.toLowerCase().replaceAll(' | ', '-').replaceAll(' ', '-'),
          tourId: 'here',
          tourSlug: 'here',
          name: name,
          createdAt: start,
          startsAt: start,
          url: '',
        );
        final soon = DateTime.now().add(const Duration(hours: 1));
        page.rounds['here'] = [
          stage('here-0', 'Quarterfinals | Game 1', DateTime.utc(2020)),
          stage('here-1', 'Semifinals | Game 1', DateTime.utc(2020)),
          stage('here-2', 'Finals | Game 1', soon),
          stage('here-3', 'Finals | Game 2', soon),
        ];
        page
          ..put(_begun(_pairing('q1', 'here', 'here-0'), status: '1-0'))
          // Never played: the match was decided without it.
          ..put(_pairing('q2', 'here', 'here-0'))
          ..put(_pairing('f1', 'here', 'here-2'))
          ..put(_unknownPairing('f2', 'here', 'here-3'));
        page.wait(120);
        final grouped = page.container.read(gamesTourGroupedProvider);
        expect(
          {
            for (final round in grouped.rounds)
              round.name: [
                for (final game in grouped.gamesByRound[round.id]!) game.gameId,
              ],
          },
          {
            'Quarterfinals': ['q1'],
            'Semifinals': ['h0'],
            'Finals': ['f1'],
          },
        );
        expect(page.reads.where((read) => read.contains('beside')), isEmpty);
        page.close();
      });
    });

    test('a stage of several tours shows no board without players', () {
      fakeAsync((async) {
        final page = _openKnockout(
          async,
          selected: 'Event | Semifinals',
          beside: 'Event | Finals',
        );
        page
          ..put(_pairing('h1', 'here', 'here-1'))
          ..put(_unknownPairing('h2', 'here', 'here-1'));
        page.wait(120);
        expect(page.shown, {'h0', 'h1', 'b1'});
        // Only the other stage is asked for beside the selected one.
        expect(page.reads.where((read) => read.startsWith('rounds')).toSet(), {
          'rounds here',
          'rounds beside',
        });
        page.close();
      });
    });

    test('knows which knockouts are stages of one section', () {
      Tour tour(String name) =>
          _tour(id: name, name: name, startsAt: DateTime.utc(2026));
      for (final (a, b, together) in [
        (
          'Event Open & Women | Open KO',
          'Event Open & Women | Women KO',
          false,
        ),
        ('Event | Women | Semifinals', 'Event | Finals', false),
        ('Event | Girls | Finals', 'Event | Boys | Finals', false),
        ('Cup - Women', 'Cup - Men', false),
        (
          'Event Open & Women | Semifinals',
          'Event Open & Women | Finals',
          true,
        ),
        ("Women's Cup | Semifinals", "Women's Cup | Women Final", true),
        ('Event | Preliminary', 'Event | Main Event', true),
        ('Event | Semifinals', 'Event | Finals', true),
      ]) {
        expect(
          isKnockoutStageOfSection(tour(a), tour(b)),
          together,
          reason: '$a, $b',
        );
        expect(isKnockoutStageOfSection(tour(b), tour(a)), together);
      }
    });
  });

  test('event games sort once per distinct pin order', () async {
    final now = DateTime.utc(2026, 7, 16, 12);
    final tour = _tour(id: 'open', name: 'Open', startsAt: now);
    final pins = _PinDatabase()..ids = ['a', 'b'];
    Games game(String id, String slug, int board) => _game(
      id: id,
      tourId: tour.id,
      roundId: slug,
    ).copyWith(roundSlug: slug, boardNr: board);
    final games = [
      game('a', 'round-1', 1),
      game('b', 'round-1', 2),
      game('c', 'stage-9', 1),
      game('d', 'Round10-Game1', 1),
      game('e', 'round-10-game-2', 2),
      game('f', 'round-10-game-2', 1),
    ];
    final container = ProviderContainer(
      overrides: [
        currentUserProvider.overrideWithValue(null),
        tournamentFavoritePlayersProvider.overrideWith((_) async => []),
        appDatabaseProvider.overrideWithValue(pins),
        tourRepositoryProvider.overrideWithValue(
          _TournamentDetailTourRepository([tour]),
        ),
        roundRepositoryProvider.overrideWithValue(
          _BlockingSiblingRoundRepository(
            primaryTourId: tour.id,
            roundsByTourId: const {},
          ),
        ),
        settingsRepositoryProvider.overrideWithValue(
          _SilentSettingsRepository(),
        ),
        gamesLocalStorage.overrideWith(
          (ref) => _FixtureGamesLocalStorage(ref, {tour.id: games}),
        ),
        shouldStreamProvider.overrideWith((_) => false),
      ],
    );
    addTearDown(container.dispose);
    container
        .read(selectedBroadcastModelProvider.notifier)
        .state = GroupBroadcast(
      id: 'titled-tuesday',
      createdAt: now,
      name: 'Open',
      search: const [],
    );
    final screen = container.listen(gamesTourScreenProvider, (_, _) {});
    Iterable<String> order() =>
        screen.read().requireValue.gamesTourModels.map((g) => g.gameId);
    await _waitUntil(
      () => screen.read().valueOrNull?.pinnedGamedIs.length == 2,
    );
    final first = screen.read().requireValue;
    expect(order(), ['a', 'b', 'f', 'e', 'd', 'c']);

    final controller = container.read(gamesPinprovider(tour.id).notifier);
    await controller.computeAutoPins();
    await _pumpEventQueue();
    expect(screen.read().requireValue, same(first));

    pins.ids = ['b', 'a'];
    await controller.computeAutoPins();
    await _waitUntil(() => order().first == 'b');
    expect(order(), ['b', 'a', 'f', 'e', 'd', 'c']);
  });

  test(
    '21-stage tournament detail uses bounded metadata loading and exits spinner',
    () async {
      final now = DateTime.utc(2026, 7, 16, 12);
      final primary = _tour(
        id: 'stage-primary',
        name: 'Titled Tuesday | Stage 2',
        startsAt: now.subtract(const Duration(hours: 4)),
      );
      final sibling = _tour(
        id: 'stage-sibling',
        name: 'Titled Tuesday | Stage 1',
        startsAt: now.subtract(const Duration(days: 1)),
      );
      final primaryRound = _round(
        id: 'primary-round',
        tourId: primary.id,
        startsAt: now.subtract(const Duration(hours: 4)),
      );
      final siblingRound = _round(
        id: 'sibling-round',
        tourId: sibling.id,
        startsAt: now.subtract(const Duration(days: 1)),
      );
      final extraTours = <Tour>[
        for (var index = 3; index <= 21; index++)
          _tour(
            id: 'stage-$index',
            name: 'Titled Tuesday | Stage $index',
            startsAt: now.subtract(Duration(days: index)),
          ),
      ];
      final allTours = <Tour>[primary, sibling, ...extraTours];
      final roundsByTourId = <String, List<Round>>{
        primary.id: <Round>[primaryRound],
        sibling.id: <Round>[siblingRound],
        for (final tour in extraTours)
          tour.id: <Round>[
            _round(
              id: '${tour.id}-round',
              tourId: tour.id,
              startsAt: tour.dates.first,
            ),
          ],
      };
      final roundRepository = _BlockingSiblingRoundRepository(
        primaryTourId: primary.id,
        roundsByTourId: roundsByTourId,
      );

      final container = ProviderContainer(
        overrides: <Override>[
          tourRepositoryProvider.overrideWithValue(
            _TournamentDetailTourRepository(allTours),
          ),
          roundRepositoryProvider.overrideWithValue(roundRepository),
          gameRepositoryProvider.overrideWithValue(
            _TournamentDetailGameRepository(primary.id),
          ),
          settingsRepositoryProvider.overrideWithValue(
            _SilentSettingsRepository(),
          ),
          gamesLocalStorage.overrideWith(
            (ref) => _FixtureGamesLocalStorage(ref, <String, List<Games>>{
              for (final tour in allTours)
                tour.id: <Games>[
                  _game(
                    id: '${tour.id}-game',
                    tourId: tour.id,
                    roundId: roundsByTourId[tour.id]!.single.id,
                  ),
                ],
            }),
          ),
          shouldStreamProvider.overrideWith((ref) => false),
        ],
      );
      addTearDown(container.dispose);

      container
          .read(selectedBroadcastModelProvider.notifier)
          .state = GroupBroadcast(
        id: 'titled-tuesday',
        createdAt: now,
        name: 'Titled Tuesday',
        search: const <String>[],
      );
      final subscription = container.listen(
        gamesAppBarProvider,
        (_, __) {},
        fireImmediately: true,
      );
      addTearDown(subscription.close);
      final groupedSubscription = container.listen(
        gamesTourGroupedProvider,
        (_, __) {},
        fireImmediately: true,
      );
      addTearDown(groupedSubscription.close);

      await _pumpEventQueue();
      await _waitUntil(() {
        final grouped = container.read(gamesTourGroupedProvider);
        return !grouped.isLoading &&
            grouped.filteredRounds.isNotEmpty &&
            grouped.allGames.isNotEmpty;
      });

      // Pinning can start background sibling-stage reads. Those requests are
      // deliberately blocked here and must never hold up the app bar.
      final appBarState = container.read(gamesAppBarProvider);
      expect(
        appBarState.isLoading,
        isFalse,
        reason:
            'TournamentGamesView shows its indefinite spinner while this '
            'provider remains loading. A ready selected stage must not wait '
            'for an unrelated sibling-stage request.',
      );
      expect(
        appBarState.hasError,
        isFalse,
        reason: '${appBarState.error}\n${appBarState.stackTrace}',
      );
      expect(
        appBarState.valueOrNull?.gamesAppBarModels.map((round) => round.id),
        contains('knockout-stage-${primary.id}'),
      );
      expect(appBarState.valueOrNull?.gamesAppBarModels, hasLength(21));
      expect(container.read(pinSiblingStageIdsProvider(primary.id)), {
        sibling.id,
        for (final tour in extraTours) tour.id,
      }, reason: 'Each visible knockout stage must participate in pinning.');
      expect(
        appBarState.requireValue.selectedId,
        'knockout-stage-${primary.id}',
      );

      final grouped = container.read(gamesTourGroupedProvider);
      expect(
        grouped.isLoading,
        isFalse,
        reason:
            'this is the exact loading flag consumed by TournamentGamesView',
      );
      expect(grouped.filteredRounds, isNotEmpty);
      expect(grouped.allGames, isNotEmpty);

      expect(
        roundRepository.bulkFetches,
        lessThanOrEqualTo(2),
        reason:
            'the initial request plus one coalesced catch-up is the maximum',
      );
      expect(
        roundRepository.maxConcurrentBulkFetches,
        1,
        reason: 'multi-stage metadata loads must never overlap',
      );

      final stableRoundIds = appBarState.valueOrNull!.gamesAppBarModels
          .map((round) => round.id)
          .toList(growable: false);
      roundRepository.failBulkFetches = true;
      await container.read(gamesAppBarProvider.notifier).refresh();

      final afterFailedRefresh = container.read(gamesAppBarProvider);
      expect(afterFailedRefresh.isLoading, isFalse);
      expect(afterFailedRefresh.hasError, isFalse);
      expect(
        afterFailedRefresh.valueOrNull?.gamesAppBarModels.map(
          (round) => round.id,
        ),
        orderedEquals(stableRoundIds),
        reason:
            'a failed metadata refresh must retain the rendered tournament '
            'instead of returning to an indefinite spinner',
      );
    },
  );

  test(
    'a linked tour skips the default tour lookup in a multi-tour group',
    () async {
      final now = DateTime.utc(2026, 7, 24, 12);
      final primary = _tour(id: 'default-tour', name: 'Open', startsAt: now);
      final linked = _tour(id: 'linked-tour', name: 'Women', startsAt: now);
      final gameRepository = _StalledSelectionGameRepository();
      final container = ProviderContainer(
        overrides: [
          tourRepositoryProvider.overrideWithValue(
            _TournamentDetailTourRepository([primary, linked]),
          ),
          gameRepositoryProvider.overrideWithValue(gameRepository),
          settingsRepositoryProvider.overrideWithValue(
            _SilentSettingsRepository(),
          ),
        ],
      );
      addTearDown(container.dispose);
      container
          .read(selectedBroadcastModelProvider.notifier)
          .state = GroupBroadcast(
        id: primary.groupBroadcastId!,
        createdAt: now,
        name: 'Tournament',
        search: const [],
      );

      container
          .read(tourDetailScreenProvider.notifier)
          .selectLinkedTour(linked.id);
      await _waitUntil(() => container.read(tourDetailScreenProvider).hasValue);

      final detail = container.read(tourDetailScreenProvider).requireValue;
      expect(detail.aboutTourModel.id, linked.id);
      expect(detail.tours.map((model) => model.tour.id), [
        primary.id,
        linked.id,
      ]);
      expect(gameRepository.selectionLookupStarted, isFalse);
    },
  );

  for (final gamesFirst in [false, true]) {
    test('first boards are selectable without a second read '
        'when ${gamesFirst ? "games" : "rounds"} arrive first', () async {
      final now = DateTime.utc(2026, 7, 24);
      final tour = _tour(
        id: 'swiss',
        name: 'Open',
        startsAt: now,
        format: 'Swiss',
      );
      final rounds = [
        _round(id: 'one', tourId: tour.id, startsAt: now),
        _round(
          id: 'two',
          tourId: tour.id,
          startsAt: now.add(const Duration(hours: 1)),
        ),
      ];
      final repository = _StalledRoundRefresh(rounds);
      final first = _game(id: 'first', tourId: tour.id, roundId: 'one');
      final second = _game(id: 'second', tourId: tour.id, roundId: 'two');
      final preview = Completer<List<Games>>();
      final catalog = Completer<List<Games>>();
      final live = StreamController<List<String>>.broadcast();
      addTearDown(live.close);
      final container = ProviderContainer(
        overrides: [
          currentUserProvider.overrideWithValue(null),
          tournamentFavoritePlayersProvider.overrideWith((_) async => []),
          appDatabaseProvider.overrideWithValue(_PinDatabase()),
          liveRoundsIdProvider.overrideWith((_) async* {
            yield ['two'];
            yield* live.stream;
          }),
          tourRepositoryProvider.overrideWithValue(
            _TournamentDetailTourRepository([tour]),
          ),
          roundRepositoryProvider.overrideWithValue(repository),
          settingsRepositoryProvider.overrideWithValue(
            _SilentSettingsRepository(),
          ),
          gamesLocalStorage.overrideWith(
            (ref) => _PreviewStorage(ref, preview.future, catalog.future),
          ),
          shouldStreamProvider.overrideWith((_) => false),
        ],
      );
      addTearDown(container.dispose);
      container
          .read(selectedBroadcastModelProvider.notifier)
          .state = GroupBroadcast(
        id: tour.groupBroadcastId!,
        createdAt: now,
        name: tour.name,
        search: const [],
      );
      await _waitUntil(() => container.read(tourDetailScreenProvider).hasValue);
      final games = gamesTourProvider(tour.id);
      if (gamesFirst) {
        container.read(userSelectedRoundProvider.notifier).state = (
          id: 'one',
          userSelected: true,
        );
        container.listen(games, (_, _) {});
        preview.complete([second]);
        await _waitUntil(() => container.read(games).hasValue);
      }
      container.listen(gamesTourGroupedProvider, (_, _) {});
      if (!gamesFirst) {
        await _waitUntil(() => container.read(gamesAppBarProvider).hasValue);
        expect(container.read(gamesAppBarProvider).requireValue.selectedId, '');
        preview.complete([second]);
      }
      await _waitUntil(() {
        final grouped = container.read(gamesTourGroupedProvider);
        return !grouped.isLoading && grouped.allGames.isNotEmpty;
      });
      expect(
        container.read(gamesAppBarProvider).requireValue.selectedId,
        'two',
      );
      expect(
        container.read(completeGamesTourProvider(tour.id)).isLoading,
        isTrue,
      );
      // A live round without boards must not preempt the loaded round.
      // A linked round, once available, must take precedence even over live.
      if (!gamesFirst) {
        live.add(['one']);
        await _waitUntil(
          () =>
              container.read(liveRoundsIdProvider).valueOrNull?.single == 'one',
        );
      }
      expect(
        container.read(gamesAppBarProvider).requireValue.selectedId,
        'two',
      );
      catalog.complete([first, second]);
      await _waitUntil(
        () =>
            container.read(gamesAppBarProvider).valueOrNull?.selectedId ==
            'one',
      );
      expect(
        container.read(gamesAppBarProvider).requireValue.userSelectedId,
        gamesFirst,
      );
      expect(repository.activityReads, 0);
      expect(repository.roundReads, 1);
      // A genuinely new live ID still asks for fresh round metadata.
      live.add(['three']);
      await _waitUntil(() => repository.roundReads == 2);
      expect(
        container.read(gamesAppBarProvider).requireValue.selectedId,
        'one',
      );
    });
  }

  group('tour selection', () {
    Future<void> loadGames({required bool multipleTours}) async {
      final now = DateTime.utc(2026, 7, 24, 12);
      final tour = _tour(
        id: 'stalled-selection-tour',
        name: 'Dole Open',
        startsAt: now.subtract(const Duration(hours: 4)),
      );
      final round = _round(
        id: 'stalled-selection-round',
        tourId: tour.id,
        startsAt: tour.dates.first,
      );
      final roundRepository = _BlockingSiblingRoundRepository(
        primaryTourId: tour.id,
        roundsByTourId: <String, List<Round>>{
          tour.id: <Round>[round],
        },
      );
      final gameRepository = _StalledSelectionGameRepository();

      final container = ProviderContainer(
        overrides: <Override>[
          tourRepositoryProvider.overrideWithValue(
            _TournamentDetailTourRepository(<Tour>[
              tour,
              if (multipleTours)
                _tour(
                  id: 'earlier-tour',
                  name: 'Earlier stage',
                  startsAt: now.subtract(const Duration(days: 2)),
                ),
            ]),
          ),
          roundRepositoryProvider.overrideWithValue(roundRepository),
          gameRepositoryProvider.overrideWithValue(gameRepository),
          settingsRepositoryProvider.overrideWithValue(
            _SilentSettingsRepository(),
          ),
          gamesLocalStorage.overrideWith(
            (ref) => _FixtureGamesLocalStorage(ref, <String, List<Games>>{
              tour.id: <Games>[
                _game(id: 'stalled-game', tourId: tour.id, roundId: round.id),
              ],
            }),
          ),
          shouldStreamProvider.overrideWith((ref) => false),
          tourDetailSelectionLookupTimeoutProvider.overrideWith(
            (ref) => const Duration(milliseconds: 20),
          ),
        ],
      );
      addTearDown(container.dispose);

      container
          .read(selectedBroadcastModelProvider.notifier)
          .state = GroupBroadcast(
        id: 'titled-tuesday',
        createdAt: now,
        name: 'Dole Open',
        search: const <String>[],
      );
      final subscription = container.listen(
        gamesTourGroupedProvider,
        (_, __) {},
        fireImmediately: true,
      );
      addTearDown(subscription.close);

      await _waitUntil(() {
        final grouped = container.read(gamesTourGroupedProvider);
        return !grouped.isLoading && grouped.allGames.isNotEmpty;
      });

      expect(gameRepository.selectionLookupStarted, multipleTours);
      final grouped = container.read(gamesTourGroupedProvider);
      expect(grouped.isLoading, isFalse);
      expect(
        grouped.allGames.map((game) => game.gameId),
        contains('stalled-game'),
      );
    }

    test(
      'a single tour loads games without any selection lookup',
      () => loadGames(multipleTours: false),
    );
    test(
      'stalled optional selection lookup falls back and exits games spinner',
      () => loadGames(multipleTours: true),
    );
  });
}

Future<void> _pumpEventQueue() async {
  for (var i = 0; i < 20; i++) {
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
}

/// An event whose sections are loaded and whose edge does not know them, so
/// every look is counted at the database.
class _OpenEvent {
  _OpenEvent._(this.container, this.repository);

  final ProviderContainer container;
  final _SectionsRepository repository;
  final List<AsyncValue<TourDetailViewModel>> states = [];

  static Future<_OpenEvent> load(List<String> ids) async {
    final repository = _SectionsRepository(ids);
    final container = ProviderContainer(
      overrides: [
        tourRepositoryProvider.overrideWithValue(repository),
        eventToursReaderProvider.overrideWithValue(
          EventToursReader(
            MockClient((_) async => http.Response('', 404)),
            () => repository,
          ),
        ),
        gameRepositoryProvider.overrideWithValue(
          _TournamentDetailGameRepository(ids.first),
        ),
        settingsRepositoryProvider.overrideWithValue(
          _SilentSettingsRepository(),
        ),
        tourDetailSelectionLookupTimeoutProvider.overrideWithValue(
          const Duration(milliseconds: 20),
        ),
      ],
    );
    addTearDown(container.dispose);
    container
        .read(selectedBroadcastModelProvider.notifier)
        .state = GroupBroadcast(
      id: 'titled-tuesday',
      createdAt: DateTime.now(),
      name: 'Tournament',
      search: const [],
    );
    container
        .read(tourDetailScreenProvider.notifier)
        .selectLinkedTour(ids.first);
    await _waitUntil(() => container.read(tourDetailScreenProvider).hasValue);
    final event = _OpenEvent._(container, repository);
    container.listen(
      tourDetailScreenProvider,
      (_, next) => event.states.add(next),
    );
    return event;
  }

  TourDetailViewModel get detail =>
      container.read(tourDetailScreenProvider).requireValue;
  List<String> get ids => [for (final model in detail.tours) model.tour.id];
  dynamic get notifier => container.read(tourDetailScreenProvider.notifier);
  Future<void> look() async => notifier.refreshTourDetails();
}

class _SectionsRepository extends _TournamentDetailTourRepository {
  _SectionsRepository(List<String> ids) : super([]) {
    ids.forEach(add);
  }

  int idReads = 0;
  final List<List<String>> rowReads = [];
  bool failing = false;

  void add(String id) =>
      tours.add(_tour(id: id, name: id, startsAt: DateTime.now()));
  void remove(String id) => tours.removeWhere((tour) => tour.id == id);

  @override
  Future<List<Tour>> getTourByGroupId(String groupId) async => [...tours];

  @override
  Future<List<String>> getTourIdsByGroupId(String groupId) async {
    idReads++;
    if (failing) throw StateError('unavailable');
    return [for (final tour in tours) tour.id];
  }

  @override
  Future<List<Tour>> getToursByIds(List<String> tourIds) async {
    rowReads.add(tourIds);
    return [
      for (final tour in tours)
        if (tourIds.contains(tour.id)) tour,
    ];
  }
}

Future<void> _waitUntil(bool Function() predicate) async {
  for (var i = 0; i < 100; i++) {
    if (predicate()) return;
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
  fail('condition was not reached');
}

Tour _tour({
  required String id,
  required String name,
  required DateTime startsAt,
  String format = 'Knockout',
}) {
  return Tour(
    id: id,
    name: name,
    slug: id,
    info: TourInfo(format: format, tc: '3+1'),
    createdAt: startsAt.subtract(const Duration(hours: 1)),
    url: 'https://example.com/$id',
    tier: 1,
    dates: <DateTime>[startsAt, startsAt.add(const Duration(hours: 6))],
    players: const <TournamentPlayer>[],
    groupBroadcastId: 'titled-tuesday',
  );
}

Round _round({
  required String id,
  required String tourId,
  required DateTime startsAt,
}) {
  return Round(
    id: id,
    slug: 'game-1',
    tourId: tourId,
    tourSlug: tourId,
    name: 'Game 1',
    createdAt: startsAt,
    startsAt: startsAt,
    url: 'https://example.com/$tourId/$id',
  );
}

Games _game({
  required String id,
  required String tourId,
  required String roundId,
}) {
  return Games(
    id: id,
    roundId: roundId,
    roundSlug: 'game-1',
    tourId: tourId,
    tourSlug: tourId,
    status: '*',
    boardNr: 1,
    lastMove: 'e2e4',
    players: <Player>[
      Player(
        name: 'White $id',
        title: 'GM',
        rating: 2700,
        fideId: 1,
        fed: 'USA',
        clock: 300,
        team: '',
      ),
      Player(
        name: 'Black $id',
        title: 'GM',
        rating: 2700,
        fideId: 2,
        fed: 'NOR',
        clock: 300,
        team: '',
      ),
    ],
  );
}

class _TournamentDetailTourRepository implements TourRepository {
  _TournamentDetailTourRepository(this.tours);

  final List<Tour> tours;

  @override
  Future<List<Tour>> getTourByGroupId(String groupId) async => tours;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _TournamentDetailGameRepository implements GameRepository {
  _TournamentDetailGameRepository(this.primaryTourId);

  final String primaryTourId;

  @override
  Future<String?> getMostRelevantTourId({required List<String> tourIds}) async {
    return primaryTourId;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _StalledSelectionGameRepository implements GameRepository {
  final Completer<String?> _selectionLookup = Completer<String?>();
  bool selectionLookupStarted = false;

  @override
  Future<String?> getMostRelevantTourId({required List<String> tourIds}) {
    selectionLookupStarted = true;
    return _selectionLookup.future;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _BlockingSiblingRoundRepository implements RoundRepository {
  _BlockingSiblingRoundRepository({
    required this.primaryTourId,
    required this.roundsByTourId,
  });

  final String primaryTourId;
  final Map<String, List<Round>> roundsByTourId;
  final Completer<List<Round>> _blockedSibling = Completer<List<Round>>();

  int bulkFetches = 0;
  int _activeBulkFetches = 0;
  int maxConcurrentBulkFetches = 0;
  bool failBulkFetches = false;

  @override
  Future<List<Round>> getRoundsByTourId(String tourId) {
    if (tourId == primaryTourId) {
      return Future<List<Round>>.value(roundsByTourId[tourId] ?? const []);
    }
    return _blockedSibling.future;
  }

  @override
  Future<Map<String, List<Round>>> getRoundsByTourIds(
    List<String> tourIds,
  ) async {
    bulkFetches++;
    _activeBulkFetches++;
    if (_activeBulkFetches > maxConcurrentBulkFetches) {
      maxConcurrentBulkFetches = _activeBulkFetches;
    }
    try {
      await Future<void>.delayed(const Duration(milliseconds: 5));
      if (failBulkFetches) {
        throw StateError('transient bulk round metadata failure');
      }
      return <String, List<Round>>{
        for (final tourId in tourIds)
          tourId: roundsByTourId[tourId] ?? const <Round>[],
      };
    } finally {
      _activeBulkFetches--;
    }
  }

  @override
  Future<Map<String, DateTime>> getLatestPlayedRoundTimesByTourIds(
    List<String> tourIds, {
    DateTime? now,
  }) async => const <String, DateTime>{};

  @override
  Future<Round?> getLatestRoundByLastMove(String tourId) async => null;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _StalledRoundRefresh implements RoundRepository {
  _StalledRoundRefresh(this.rounds);

  final List<Round> rounds;
  int roundReads = 0;
  int activityReads = 0;

  @override
  Future<List<Round>> getRoundsByTourId(String tourId) =>
      ++roundReads == 1
          ? Future(() => rounds)
          : Completer<List<Round>>().future;

  @override
  Future<Round?> getLatestRoundByLastMove(String tourId) {
    activityReads++;
    return Completer<Round?>().future;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _PreviewStorage extends GamesLocalStorage {
  _PreviewStorage(super.ref, this.preview, this.catalog);

  final Future<List<Games>> preview;
  final Future<List<Games>> catalog;

  @override
  Future<List<Games>> getCachedGames(String tourId) async => [];

  @override
  Future<List<Games>> fetchAndSaveGames(
    String tourId, {
    bool forceRefresh = false,
    String? priorityRoundId,
    void Function(List<Games>)? onPriorityRound,
    Future<void> Function()? afterPriorityRound,
  }) async {
    onPriorityRound!(await preview);
    return catalog;
  }
}

class _FixtureGamesLocalStorage extends GamesLocalStorage {
  _FixtureGamesLocalStorage(super.ref, this.gamesByTourId);

  final Map<String, List<Games>> gamesByTourId;

  @override
  Future<List<Games>> fetchAndSaveGames(
    String tourId, {
    bool forceRefresh = false,
    String? priorityRoundId,
    void Function(List<Games>)? onPriorityRound,
    Future<void> Function()? afterPriorityRound,
  }) async => gamesByTourId[tourId] ?? const <Games>[];
}

class _PinDatabase extends Fake implements AppDatabase {
  List<String> ids = [];

  @override
  Future<List<String>> getList({required String key, String? userId}) async =>
      key.startsWith('pinned_games_') ? ids : const [];
}

class _SilentSettingsRepository implements SettingsRepository {
  @override
  Future<Settings?> getSettings() async => null;

  @override
  Stream<Settings?> subscribeToSettings() => const Stream<Settings?>.empty();

  @override
  Stream<List<String>> subscribeToLiveGroupBroadcastIds() =>
      const Stream<List<String>>.empty();

  @override
  Stream<List<String>> subscribeToLiveRoundIds() =>
      const Stream<List<String>>.empty();

  @override
  Stream<List<String>> subscribeToLiveTourIds() =>
      const Stream<List<String>>.empty();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// An event page left open, on fake time, with every read counted.
class _OpenKnockoutPage {
  _OpenKnockoutPage(
    this.async, {
    required this.tours,
    required this.selected,
    required this.rounds,
    required this.games,
    required List<String> liveTours,
    required List<String> liveRounds,
  }) {
    final start = DateTime.utc(2026, 12, 30, 16);
    container = ProviderContainer(
      overrides: [
        currentUserProvider.overrideWithValue(null),
        tournamentFavoritePlayersProvider.overrideWith((_) async => []),
        appDatabaseProvider.overrideWithValue(_PinDatabase()),
        onScreenTourRegistryProvider.overrideWithValue(registry),
        tournamentGamesClockProvider.overrideWithValue(
          () => start.add(async.elapsed),
        ),
        liveRoundsIdProvider.overrideWith((_) async* {
          channels++;
          yield liveRounds;
          yield* live.stream;
        }),
        liveTourIdProvider.overrideWith((_) async* {
          channels++;
          yield liveTours;
          yield* liveTourChanges.stream;
        }),
        settingsRepositoryProvider.overrideWithValue(
          _SilentSettingsRepository(),
        ),
        tourRepositoryProvider.overrideWithValue(
          _TournamentDetailTourRepository(tours),
        ),
        gameRepositoryProvider.overrideWithValue(
          _TournamentDetailGameRepository(selected),
        ),
        roundRepositoryProvider.overrideWithValue(_CountedRounds(this)),
        gamesLocalStorage.overrideWith((ref) => _CountedGames(ref, this)),
        // The real one sorts in an isolate, which fake time cannot wait for.
        gamesTourScreenProvider.overrideWith((ref) => _ScreenOf(ref, this)),
      ],
    );
    container
        .read(selectedBroadcastModelProvider.notifier)
        .state = GroupBroadcast(
      id: 'titled-tuesday',
      createdAt: start,
      name: 'Event',
      search: const [],
    );
    container
        .read(tourDetailScreenProvider.notifier)
        .selectLinkedTour(selected);
    registry.show('event:tab', [for (final tour in tours) tour.id]);
    container.listen(gamesTourGroupedProvider, (_, _) => rebuilds++);
    async.elapse(const Duration(seconds: 1));
  }

  final FakeAsync async;
  final List<Tour> tours;
  final String selected;
  final Map<String, List<Round>> rounds;
  final Map<String, Games> games;
  final registry = OnScreenTourRegistry();
  final live = StreamController<List<String>>.broadcast();
  final liveTourChanges = StreamController<List<String>>.broadcast();
  late final ProviderContainer container;
  int channels = 0;
  int rebuilds = 0;

  Duration readTakes = Duration.zero;

  /// The tour whose refresh is cut off.
  String? failing;

  /// What was asked: `rounds a`, `rounds a,b`, `load a`, `whole a`,
  /// `updates a: r1,r2` or `new a: g1`.
  final List<String> reads = [];

  void wait(int seconds) => async.elapse(Duration(seconds: seconds));

  void put(Games game) => games[game.id] = game;

  /// The server's live list changes for every reader at once.
  void goLive(List<String> roundIds) => live.add(roundIds);

  /// The boards the Games tab lists.
  Set<String> get shown => {
    for (final games
        in container.read(gamesTourGroupedProvider).gamesByRound.values)
      for (final game in games) game.gameId,
  };

  List<String> readsOf(String tour) => [
    for (final read in reads)
      if (read.split(' ')[1].replaceAll(':', '') == tour &&
          !read.startsWith('rounds'))
        read,
  ];

  void close() {
    container.dispose();
    async.flushMicrotasks();
    unawaited(live.close());
    unawaited(liveTourChanges.close());
  }
}

class _CountedRounds implements RoundRepository {
  _CountedRounds(this.page);

  final _OpenKnockoutPage page;

  @override
  Future<List<Round>> getRoundsByTourId(String tourId) async {
    page.reads.add('rounds $tourId');
    return [...?page.rounds[tourId]];
  }

  @override
  Future<Map<String, List<Round>>> getRoundsByTourIds(
    List<String> tourIds,
  ) async {
    page.reads.add('rounds ${tourIds.join(',')}');
    return {
      for (final id in tourIds) id: [...?page.rounds[id]],
    };
  }

  @override
  Future<Map<String, DateTime>> getLatestPlayedRoundTimesByTourIds(
    List<String> tourIds, {
    DateTime? now,
  }) async => const {};

  @override
  Future<Round?> getLatestRoundByLastMove(String tourId) async => null;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _CountedGames extends GamesLocalStorage {
  _CountedGames(super.ref, this.page);

  final _OpenKnockoutPage page;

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
    page.reads.add('load $tourId');
    return [
      for (final game in page.games.values)
        if (game.tourId == tourId) game,
    ];
  }

  /// Without positions, like the real one.
  @override
  Future<List<Games>> fetchGameUpdates(
    String tourId, {
    Iterable<String>? roundIds,
  }) async {
    page.reads.add(
      roundIds == null
          ? 'whole $tourId'
          : 'updates $tourId: ${(roundIds.toList()..sort()).join(',')}',
    );
    if (page.failing == tourId) throw StateError('statement timeout');
    if (page.readTakes > Duration.zero) {
      await Future<void>.delayed(page.readTakes);
    }
    return [
      for (final game in page.games.values)
        if (game.tourId == tourId &&
            (roundIds == null || roundIds.contains(game.roundId)))
          Games(
            id: game.id,
            roundId: game.roundId,
            roundSlug: game.roundSlug,
            tourId: game.tourId,
            tourSlug: game.tourSlug,
            boardNr: game.boardNr,
            status: game.status,
            lastMoveTime: game.lastMoveTime,
          ),
    ];
  }

  @override
  Future<List<Games>> addNewGames(
    String tourId,
    List<Games> loaded,
    List<String> newIds,
  ) async {
    page.reads.add('new $tourId: ${newIds.join(',')}');
    return [...loaded, for (final id in newIds) page.games[id]!];
  }

  @override
  void saveRefreshedGames(String tourId, List<Games> games) {}
}

class _ScreenOf extends GamesTourScreenProvider {
  _ScreenOf(Ref ref, _OpenKnockoutPage page) : super.loading(ref: ref) {
    ref.listen(gamesTourProvider(page.selected), (_, next) {
      final games = next.valueOrNull;
      if (games == null) return;
      state = AsyncValue.data(
        GamesScreenModel(
          gamesTourModels: games.map(GamesTourModel.fromGame).toList(),
          sourceGameCount: games.length,
          sourceGamesFingerprint: tournamentGamesSourceFingerprint(games),
          pinnedGamedIs: const [],
        ),
      );
    }, fireImmediately: true);
  }
}

/// A published pairing: named players, no move.
Games _pairing(String id, String tour, String round) {
  final game = _game(id: id, tourId: tour, roundId: round);
  return Games(
    id: id,
    roundId: round,
    roundSlug: round,
    tourId: tour,
    tourSlug: tour,
    status: '*',
    boardNr: 1,
    fen: 'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1',
    players: game.players,
  );
}

/// A place in the bracket that nobody has reached yet.
Games _unknownPairing(String id, String tour, String round) {
  final pairing = _pairing(id, tour, round);
  return pairing.copyWith(
    players: [
      for (final player in pairing.players!)
        Player(
          name: '?',
          title: '',
          rating: 0,
          fideId: 0,
          fed: '',
          clock: player.clock,
          team: '',
        ),
    ],
  );
}

Games _begun(Games pairing, {String status = '*'}) => pairing.copyWith(
  status: status,
  lastMove: 'e2e4',
  lastMoveTime: DateTime.utc(2026, 12, 30, 16, 5),
  fen: 'rnbqkbnr/pppppppp/8/8/4P3/8/PPPP1PPP/RNBQKBNR b KQkq - 0 1',
);

/// The knockout as it stood on December 30, 2026: a page open on [selected]
/// while the stage beside it plays its first game.
_OpenKnockoutPage _openKnockout(
  FakeAsync async, {
  required String selected,
  required String beside,
  List<Tour> more = const [],
  bool selectedLive = true,
  bool besideLive = true,
}) {
  final start = DateTime.utc(2026, 12, 30, 15);
  final tours = [
    _tour(id: 'here', name: selected, startsAt: start),
    _tour(id: 'beside', name: beside, startsAt: start),
    ...more,
  ];
  final done = _begun(_pairing('h0', 'here', 'here-1'), status: '1-0');
  return _OpenKnockoutPage(
    async,
    tours: tours,
    selected: 'here',
    rounds: {
      for (final tour in tours)
        tour.id: [_round(id: '${tour.id}-1', tourId: tour.id, startsAt: start)],
    },
    games: {
      'h0': selectedLive ? _begun(_pairing('h0', 'here', 'here-1')) : done,
      'b1': _begun(
        _pairing('b1', 'beside', 'beside-1'),
        status: besideLive ? '*' : '1-0',
      ),
    },
    liveTours: [if (selectedLive) 'here', if (besideLive) 'beside'],
    liveRounds: [if (selectedLive) 'here-1', if (besideLive) 'beside-1'],
  );
}
