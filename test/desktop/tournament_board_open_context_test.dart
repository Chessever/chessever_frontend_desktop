import 'dart:async';

import 'support/current_broadcast_games.dart';
import 'support/collections_fakes.dart'
    show FakeSubscription, freeSubscription, premiumSubscription;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:chessever/desktop/auth/desktop_access_providers.dart';
import 'package:chessever/desktop/auth/desktop_entitlement_snapshot.dart';
import 'package:chessever/desktop/rankings/ranking_game_return.dart';
import 'package:chessever/desktop/rankings/rankings_location.dart';
import 'package:chessever/desktop/state/tab_stream_sound.dart';
import 'package:chessever/revenue_cat_service/subscribe_state.dart';
import 'package:chessever/web/web_analytics.dart';

import 'package:chessever/desktop/services/desktop_board_window_payload.dart';
import 'package:chessever/desktop/services/desktop_board_window_service.dart';
import 'package:chessever/desktop/state/active_board_game.dart';
import 'package:chessever/desktop/state/desktop_tabs.dart';
import 'package:chessever/desktop/widgets/game_tab_drag_payload.dart';
import 'package:chessever/desktop/widgets/tournament_games_view.dart';
import 'package:chessever/repository/supabase/game/game_repository.dart';
import 'package:chessever/repository/supabase/game/games.dart';
import 'package:chessever/screens/chessboard/provider/chess_board_screen_provider_new.dart';
import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever/screens/tour_detail/games_tour/widgets/game_card_wrapper/live_game_card_provider.dart';

class _ReturningGame implements GameRepository {
  final opened = <String>[];

  @override
  Future<Games> getEventRailGameById(String gameId) async {
    opened.add(gameId);
    return Games(
      id: gameId,
      tourId: 'open',
      tourSlug: 'open',
      roundId: 'r1',
      roundSlug: 'r1',
      status: '1-0',
      lastMove: 'e7e5',
      pgn: '1. e4 e5 1-0',
      players: [
        for (final fed in ['SCO', 'IND'])
          Player(
            name: fed,
            title: '',
            rating: 2200,
            fideId: 0,
            fed: fed,
            clock: 0,
            team: '',
          ),
      ],
    );
  }

  @override
  Future<Games> getGameWithPGN(String gameId) async =>
      throw StateError('offline');

  @override
  Future<List<DateTime>> getDistinctDatesForCountry({
    required String countryCode,
    int minElo = 2000,
    int limit = 30,
    int offset = 0,
    DateTime? before,
  }) async => [];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _DelayedGameRepository implements GameRepository {
  final Completer<Games> hydration = Completer<Games>();

  @override
  Future<Games> getGameWithPGN(String gameId) => hydration.future;

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _OrderedHydrationGameRepository implements GameRepository {
  final Map<String, Completer<Games>> _completers = {};

  @override
  Future<Games> getGameWithPGN(String gameId) =>
      (_completers[gameId] ??= Completer<Games>()).future;

  void complete(String gameId, {required String tourId}) {
    final completer = _completers[gameId] ??= Completer<Games>();
    if (completer.isCompleted) return;
    completer.complete(
      Games(
        id: gameId,
        roundId: 'round-1',
        roundSlug: 'round-1',
        tourId: tourId,
        tourSlug: tourId,
        status: 'started',
        lastMove: 'e7e5',
        pgn: '1. e4 e5 *',
        players: [
          Player(
            name: 'White',
            title: '',
            rating: 0,
            fideId: 0,
            fed: '',
            clock: 0,
            team: '',
          ),
          Player(
            name: 'Black',
            title: '',
            rating: 0,
            fideId: 0,
            fed: '',
            clock: 0,
            team: '',
          ),
        ],
      ),
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

void main() {
  testWidgets(
    'returning to a mounted country tab waits for membership and opens the chosen game once',
    (tester) async {
      final repository = _ReturningGame();
      final subscription = FakeSubscription(freeSubscription);
      final container = ProviderContainer(
        overrides: [
          currentBroadcastGames,
          subscriptionProvider.overrideWith((_) => subscription),
          desktopEntitlementProvider.overrideWithValue(
            const DesktopEntitlementSnapshot(accountId: 'buyer'),
          ),
          gameRepositoryProvider.overrideWithValue(repository),
        ],
      );
      addTearDown(container.dispose);
      final tabs = container.read(desktopTabsProvider.notifier);
      final rankings = tabs.open(TabKind.rankings);
      final page = Uri.parse('/chess-players/country/scotland/games');
      setRankingsLocation(container, rankings, parseRankingsLocation(page)!);
      tabs.open(TabKind.sitePage);
      var pending = true;
      final events = <WebEvent>[];
      WebEvent.debugSink = (event, _) => events.add(event);
      addTearDown(() => WebEvent.debugSink = null);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: DesktopTabScope(
            tabId: rankings,
            child: HookConsumer(
              builder: (context, ref, _) {
                useRankingGameReturn(
                  ref,
                  federation: 'SCO',
                  routeTitle: 'Scotland games',
                  takeReturn: (code, {activePage}) {
                    if (!pending || code != 'SCO' || activePage != page) {
                      return null;
                    }
                    pending = false;
                    return (
                      game: (gameId: 'selected-game', federation: code),
                      account: 'buyer',
                    );
                  },
                );
                return const SizedBox.shrink();
              },
            ),
          ),
        ),
      );
      expect(pending, isTrue);
      tabs.activate(rankings);
      await tester.pump();
      expect(repository.opened, isEmpty);
      subscription.set(premiumSubscription);
      await tester.pumpAndSettle();
      expect(repository.opened, ['selected-game']);
      final id = container.read(desktopTabsProvider).activeId;
      final args = container.read(boardTabGameArgsByTabIdProvider)[id];
      expect(args?.gameId, 'selected-game');
      expect(args?.routeGamesContinuation?.argument, 'SCO');
      expect(events, isNot(contains(WebEvent.gameSelect)));
      tabs.activate(rankings);
      await tester.pumpAndSettle();
      expect(repository.opened, hasLength(1));
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('a delayed board cannot take over a different country ranking', (
    tester,
  ) async {
    final repository = _DelayedGameRepository();
    final container = ProviderContainer(
      overrides: [
        currentBroadcastGames,
        subscriptionProvider.overrideWith(
          (_) => FakeSubscription(premiumSubscription),
        ),
        desktopEntitlementProvider.overrideWithValue(
          const DesktopEntitlementSnapshot(accountId: 'member'),
        ),
        gameRepositoryProvider.overrideWithValue(repository),
      ],
    );
    addTearDown(container.dispose);
    final id = container
        .read(desktopTabsProvider.notifier)
        .open(TabKind.rankings);
    void show(String slug) => setRankingsLocation(
      container,
      id,
      rankingsLocation(RankingsPage.countryGames, slug: slug),
    );
    show('united-states');
    late WidgetRef current;
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: Consumer(
          builder: (_, ref, _) {
            current = ref;
            return const SizedBox.shrink();
          },
        ),
      ),
    );
    final open = openTournamentGameTab(
      current,
      _tournamentGame('game-1', 'open'),
      'Open',
      viewSource: ChessboardView.countryman,
      routeGamesContinuation: const BoardTabGamesContinuation.countrymen('USA'),
    );
    await tester.pump();
    show('india');
    repository.hydration.completeError(StateError('offline'));
    await open;
    await tester.pump();
    expect(container.read(desktopTabsProvider).activeId, id);
    expect(container.read(boardTabGameArgsByTabIdProvider), isEmpty);
  });

  testWidgets(
    'For You Board open keeps parent event context on every tab path',
    (tester) async {
      late BoardTabGameArgs args;
      late GameTabDragPayload dragPayload;
      final game = GamesTourModel(
        gameId: 'game-1',
        whitePlayer: _player('White'),
        blackPlayer: _player('Black'),
        whiteTimeDisplay: '05:00',
        blackTimeDisplay: '05:00',
        whiteClockCentiseconds: 30000,
        blackClockCentiseconds: 30000,
        gameStatus: GameStatus.ongoing,
        roundId: 'round-1',
        tourId: 'child-tour',
        tourSlug: 'event',
      );

      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: Consumer(
              builder: (context, ref, child) {
                args = buildTournamentBoardTabArgs(
                  game,
                  'Event',
                  eventBroadcastId: 'parent-event',
                );
                dragPayload = tournamentGameDragPayload(
                  game,
                  'Event',
                  eventBroadcastId: 'parent-event',
                );
                return const SizedBox.shrink();
              },
            ),
          ),
        ),
      );

      expect(args.eventBroadcastId, 'parent-event');
      expect(args.copyWith(label: 'Updated').eventBroadcastId, 'parent-event');
      expect(dragPayload.eventBroadcastId, 'parent-event');
      expect(
        forYouEventBroadcastIdFromScopeId(
          'for_you:parent-event:child-tour:batch',
        ),
        'parent-event',
      );
      expect(
        forYouEventBroadcastIdFromScopeId('desktop_context:game-1'),
        isNull,
      );
    },
  );

  testWidgets(
    'detached-window open survives card disposal and keeps parent event context',
    (tester) async {
      final repository = _DelayedGameRepository();
      final showCard = ValueNotifier<bool>(true);
      addTearDown(showCard.dispose);
      late Future<void> openFuture;
      DesktopBoardWindowPayload? openedPayload;
      final game = GamesTourModel(
        gameId: 'game-window',
        source: GameSource.supabase,
        whitePlayer: _player('White'),
        blackPlayer: _player('Black'),
        whiteTimeDisplay: '05:00',
        blackTimeDisplay: '05:00',
        whiteClockCentiseconds: 30000,
        blackClockCentiseconds: 30000,
        gameStatus: GameStatus.ongoing,
        roundId: 'round-1',
        tourId: 'child-tour',
        tourSlug: 'event',
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            currentBroadcastGames,
            gameRepositoryProvider.overrideWithValue(repository),
            desktopBoardWindowServiceProvider.overrideWithValue(
              DesktopBoardWindowService(
                createWindow: (payload) async => openedPayload = payload,
              ),
            ),
          ],
          child: MaterialApp(
            home: ValueListenableBuilder<bool>(
              valueListenable: showCard,
              builder:
                  (context, visible, child) =>
                      visible
                          ? Consumer(
                            builder: (context, ref, child) {
                              final container = ProviderScope.containerOf(
                                context,
                                listen: false,
                              );
                              return TextButton(
                                onPressed: () {
                                  openFuture = openTournamentGameWindow(
                                    container: container,
                                    game: game,
                                    tournamentTitle: 'Event',
                                    eventBroadcastId: 'parent-event',
                                  );
                                },
                                child: const Text('Open window'),
                              );
                            },
                          )
                          : const SizedBox.shrink(),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open window'));
      await tester.pump();
      showCard.value = false;
      await tester.pump();
      repository.hydration.completeError(StateError('offline'));
      await openFuture;

      expect(openedPayload?.args?.gameId, 'game-window');
      expect(openedPayload?.args?.eventBroadcastId, 'parent-event');
    },
  );

  testWidgets('older tournament hydration cannot commit after a newer open', (
    tester,
  ) async {
    final repository = _OrderedHydrationGameRepository();
    late ProviderContainer container;
    late Future<void> openA;
    late Future<void> openB;
    var commandEpoch = 0;

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentBroadcastGames,
          gameRepositoryProvider.overrideWithValue(repository),
        ],
        child: MaterialApp(
          home: Consumer(
            builder: (context, ref, child) {
              container = ProviderScope.containerOf(context, listen: false);
              return Row(
                children: [
                  TextButton(
                    onPressed: () {
                      final expectedEpoch = ++commandEpoch;
                      openA = openTournamentGameTab(
                        ref,
                        _tournamentGame('game-a', 'tour-a'),
                        'Event A',
                        viewSource: ChessboardView.countryman,
                        canCommitOpen: (_) => commandEpoch == expectedEpoch,
                      );
                    },
                    child: const Text('Open A'),
                  ),
                  TextButton(
                    onPressed: () {
                      final expectedEpoch = ++commandEpoch;
                      openB = openTournamentGameTab(
                        ref,
                        _tournamentGame('game-b', 'tour-b'),
                        'Event B',
                        viewSource: ChessboardView.tour,
                        canCommitOpen: (_) => commandEpoch == expectedEpoch,
                      );
                    },
                    child: const Text('Open B'),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );

    final aSeed = container.listen(baseGameProvider('game-a'), (_, __) {});
    final bSeed = container.listen(baseGameProvider('game-b'), (_, __) {});
    addTearDown(aSeed.close);
    addTearDown(bSeed.close);

    await tester.tap(find.text('Open A'));
    await tester.pump();
    await tester.tap(find.text('Open B'));
    await tester.pump();

    repository.complete('game-b', tourId: 'tour-b');
    await openB;
    await tester.pump();

    final committedTabId = container.read(desktopTabsProvider).activeId;
    expect(committedTabId, isNotNull);
    expect(
      container.read(boardTabGameArgsByTabIdProvider)[committedTabId]?.gameId,
      'game-b',
    );
    expect(container.read(chessboardViewFromProviderNew), ChessboardView.tour);
    expect(container.read(baseGameProvider('game-b'))?.gameId, 'game-b');
    expect(container.read(baseGameProvider('game-a')), isNull);

    repository.complete('game-a', tourId: 'tour-a');
    await openA;
    await tester.pump();

    expect(container.read(desktopTabsProvider).activeId, committedTabId);
    expect(
      container.read(boardTabGameArgsByTabIdProvider)[committedTabId]?.gameId,
      'game-b',
    );
    expect(container.read(chessboardViewFromProviderNew), ChessboardView.tour);
    expect(container.read(baseGameProvider('game-a')), isNull);
  });
}

GamesTourModel _tournamentGame(String gameId, String tourId) {
  return GamesTourModel(
    gameId: gameId,
    source: GameSource.supabase,
    whitePlayer: _player('White'),
    blackPlayer: _player('Black'),
    whiteTimeDisplay: '05:00',
    blackTimeDisplay: '05:00',
    whiteClockCentiseconds: 30000,
    blackClockCentiseconds: 30000,
    gameStatus: GameStatus.ongoing,
    lastMove: 'e7e5',
    roundId: 'round-1',
    tourId: tourId,
  );
}

PlayerCard _player(String name) {
  return PlayerCard(
    name: name,
    federation: 'USA',
    title: 'GM',
    rating: 2700,
    countryCode: 'USA',
    team: null,
  );
}
