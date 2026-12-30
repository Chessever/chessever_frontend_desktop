import 'package:chessever/desktop/state/desktop_tabs.dart';
import 'support/real_tab_fixture.dart';
import 'support/current_broadcast_games.dart';

import 'package:chessever/widgets/game_filter/game_filter_model.dart';
import 'dart:async';
import 'dart:math' as math;

import 'package:chessever/desktop/state/active_board_game.dart';
import 'package:chessever/desktop/state/event_rail_games.dart';
import 'package:chessever/desktop/state/tournament_games.dart';
import 'package:chessever/desktop/utils/desktop_smart_game_sections.dart';
import 'package:chessever/desktop/widgets/event_games_table.dart';
import 'package:chessever/providers/live_stream_lifecycle_provider.dart';
import 'package:chessever/repository/supabase/game/game_repository.dart';
import 'package:chessever/repository/supabase/game/game_stream_repository.dart';
import 'package:chessever/repository/supabase/game/games.dart';
import 'package:chessever/repository/supabase/tour/tour.dart';
import 'package:chessever/repository/supabase/tour/tour_repository.dart';
import 'package:chessever/screens/chessboard/provider/game_pgn_stream_provider.dart';
import 'package:chessever/screens/premium_games/providers/premium_games_provider.dart';
import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever/screens/tour_detail/games_tour/providers/games_tour_provider.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'support/desktop_premium_test_overrides.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

class _IdleGames extends StateNotifier<AsyncValue<List<Games>>>
    implements GamesTourNotifier {
  _IdleGames() : super(const AsyncValue.data(<Games>[]));

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);

  @override
  void setDesktopPollingConsumer({
    required String consumerId,
    required bool active,
  }) {}

  @override
  void removeDesktopPollingConsumer(String consumerId) {}
}

void main() {
  test('production event rail query remains lightweight and deterministic', () {
    final select = eventRailGameSelectColumnsForTesting;

    expect(select, contains('round_schedule:rounds!games_round_id_fkey'));
    expect(select, contains('name,starts_at'));
    expect(select, isNot(contains('\n          pgn,')));
    expect(select, isNot(contains('\n          search,')));
    expect(select, contains('last_clock_white'));
    expect(select, contains('last_clock_black'));
    expect(eventRailTourOrderColumnsForTesting, <String>[
      'round_id',
      'board_nr',
      'id',
    ]);
    expect(eventRailRoundOrderColumnsForTesting, <String>['board_nr', 'id']);
    expect(eventRailPageRangeForTesting(limit: 64, offset: 64), (
      from: 64,
      to: 127,
    ));
    expect(
      () => eventRailPageRangeForTesting(limit: 0, offset: 0),
      throwsArgumentError,
    );
    expect(
      () => eventRailPageRangeForTesting(limit: 64, offset: -1),
      throwsArgumentError,
    );
  });

  test('an older conflicting terminal snapshot cannot replace the result', () {
    expect(
      mergeEventGameStatus(
        current: GameStatus.whiteWins,
        incoming: GameStatus.draw,
        currentSnapshotIsNewer: true,
      ),
      GameStatus.whiteWins,
    );
  });

  test('lightweight rows preserve the canonical round stage name', () {
    final row = Games.fromJson(<String, dynamic>{
      'id': 'game-1',
      'round_id': 'round-1',
      'round_slug': 'round-1',
      'tour_id': 'tour-1',
      'tour_slug': 'tour-1',
      'players': const <Object>[],
      'round_schedule': <String, dynamic>{
        'name': 'Armageddon',
        'starts_at': '2026-07-18T12:00:00.000Z',
      },
    });

    expect(row.roundName, 'Armageddon');
    expect(row.toJson()['round_schedule'], <String, dynamic>{
      'name': 'Armageddon',
      'starts_at': '2026-07-18T12:00:00.000Z',
    });
  });

  testWidgets('event sidebar search loads a match beyond the backend page', (
    tester,
  ) async {
    final firstPage = [
      for (var board = 1; board <= kEventRailGamesPageSize; board++)
        _game(
          id: 'opening-$board',
          roundId: 'round-2',
          boardNumber: board,
          roundName: 'Round 2',
        ),
    ];
    final older = _game(
      id: 'target',
      roundId: 'round-1',
      boardNumber: 1,
      roundName: 'Round 1',
    );
    final repository = _FakeGameRepository(
      firstTourPage: firstPage,
      selectedRoundPage: firstPage,
      selectedGame: firstPage.first,
      totalCount: firstPage.length + 1,
      tourPagesByOffset: {
        kEventRailGamesPageSize: [older],
      },
    );
    final args = BoardTabGameArgs(
      gameId: firstPage.first.id,
      pgn: '1. e4 e5 *',
      label: 'Search event',
      whiteName: 'White opening-1',
      blackName: 'Black opening-1',
      tournamentTitle: 'Search event',
      eventGames: [TournamentGameSummary.fromGame(firstPage.first)],
      eventGamesKey: BoardTabEventGamesKey(
        tourId: 'tour-1',
        selectedGameId: firstPage.first.id,
        selectedRoundId: 'round-2',
        selectedBoardNumber: 1,
      ),
      gameListSelectedId: firstPage.first.id,
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentBroadcastGames,
          gameRepositoryProvider.overrideWithValue(repository),
          gamesTourProvider.overrideWith((ref, id) => _IdleGames()),
          desktopTabsProvider.overrideWith((ref) => realTabFixture()),
          boardTabGameArgsByTabIdProvider.overrideWith(
            (ref) => {'fixture-board': args},
          ),
          gameUpdatesBatchStreamProvider.overrideWith(
            (ref, key) => const Stream<Map<String, LiveGameUpdate>>.empty(),
          ),
        ],
        child: const MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 400,
              child: EventGamesTable(tabId: 'fixture-board'),
            ),
          ),
        ),
      ),
    );
    for (var i = 0; i < 5; i++) {
      await tester.pump();
    }
    expect(repository.tourPageCalls.map((call) => call.offset), [0]);
    await tester.enterText(find.byType(EditableText), 'target');
    await tester.pump();
    expect(find.text('No matching games.'), findsNothing);
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 300));
    }
    expect(find.text('White target'), findsOneWidget);
    expect(repository.tourPageCalls.map((call) => call.offset), [
      0,
      kEventRailGamesPageSize,
    ]);
    await tester.pumpWidget(const SizedBox());
  });

  /// Five played rounds of [boards] games each, beside board 1 of round 4.
  Future<_FakeGameRepository> pumpOpen(
    WidgetTester tester, {
    required int boards,
  }) async {
    final rounds = {
      for (var round = 1; round <= 5; round++)
        round: [
          for (var board = 1; board <= boards; board++)
            _game(
              id: 'r$round-$board',
              roundId: 'round-$round',
              boardNumber: board,
              roundName: 'Round $round',
              roundStartsAt: DateTime.utc(2026, 12, 20 + round),
              status: '1-0',
            ),
        ],
    };
    // The server lists rounds by their ids, in no order a reader would see.
    final tour = [
      for (final round in [2, 3, 5, 4, 1]) ...rounds[round]!,
    ];
    final repository = _FakeGameRepository(
      firstTourPage: tour.take(kEventRailGamesPageSize).toList(),
      selectedRoundPage: rounds[4]!.take(kEventRailGamesPageSize).toList(),
      selectedGame: rounds[4]!.first,
      totalCount: tour.length,
      allRoundGames: tour,
      tourPagesByOffset: {
        for (
          var offset = kEventRailGamesPageSize;
          offset < tour.length + kEventRailGamesPageSize;
          offset += kEventRailGamesPageSize
        )
          offset: tour.skip(offset).take(kEventRailGamesPageSize).toList(),
      },
      roundCatalog: [
        for (final round in rounds.keys)
          EventRailRoundMetadata(
            id: 'round-$round',
            name: 'Round $round',
            startsAt: DateTime.utc(2026, 12, 20 + round),
            createdAt: DateTime.utc(2026, 12, 1),
          ),
      ],
    );
    final selected = TournamentGameSummary.fromGame(rounds[4]!.first);
    final args = BoardTabGameArgs(
      gameId: selected.id,
      pgn: '1. e4 e5 1-0',
      label: 'Big open',
      whiteName: selected.whitePlayer,
      blackName: selected.blackPlayer,
      tournamentTitle: 'Big open',
      eventGames: [selected],
      eventGamesKey: const BoardTabEventGamesKey(
        tourId: 'tour-1',
        selectedGameId: 'r4-1',
        selectedRoundId: 'round-4',
        selectedBoardNumber: 1,
      ),
      gameListSelectedId: selected.id,
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentBroadcastGames,
          gameRepositoryProvider.overrideWithValue(repository),
          gamesTourProvider.overrideWith((ref, id) => _IdleGames()),
          desktopTabsProvider.overrideWith((ref) => realTabFixture()),
          boardTabGameArgsByTabIdProvider.overrideWith(
            (ref) => {'fixture-board': args},
          ),
          gameUpdatesBatchStreamProvider.overrideWith(
            (ref, key) => const Stream<Map<String, LiveGameUpdate>>.empty(),
          ),
        ],
        child: const MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 400,
              child: EventGamesTable(tabId: 'fixture-board'),
            ),
          ),
        ),
      ),
    );
    return repository;
  }

  Future<void> settleRail(WidgetTester tester) async {
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  testWidgets(
    'the list beside a game switches to other sections of its event',
    (tester) async {
      // World Blitz 2026: from the Open's board there was no way to the Women.
      Games game(
        String tour,
        String round,
        int board, {
        String status = '1-0',
      }) => _game(
        id: '$tour-$round-$board',
        roundId: '$tour-$round',
        boardNumber: board,
        roundName: 'Round $round',
        roundStartsAt: DateTime.utc(2026, 12, 20 + int.parse(round)),
        tourId: tour,
        status: status,
      );
      final open = [game('open', '1', 1), game('open', '2', 1)];
      final women = [game('women', '1', 1), game('women', '2', 1)];
      WidgetRef? widgetRef;
      final repository = _SectionsGameRepository({
        'open': open,
        'women': women,
      });
      final selected = TournamentGameSummary.fromGame(open.last);
      final args = BoardTabGameArgs(
        gameId: selected.id,
        pgn: '1. e4 e5 1-0',
        label: 'World Blitz | Open',
        whiteName: selected.whitePlayer,
        blackName: selected.blackPlayer,
        tournamentTitle: 'World Blitz | Open',
        eventGames: [selected],
        eventGamesKey: BoardTabEventGamesKey(
          tourId: 'open',
          selectedGameId: selected.id,
          selectedRoundId: selected.roundId,
          selectedBoardNumber: 1,
        ),
        gameListSelectedId: selected.id,
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            currentBroadcastGames,
            gameRepositoryProvider.overrideWithValue(repository),
            tourRepositoryProvider.overrideWithValue(_SectionsTourRepository()),
            gamesTourProvider.overrideWith((ref, id) => _IdleGames()),
            desktopTabsProvider.overrideWith((ref) => realTabFixture()),
            boardTabGameArgsByTabIdProvider.overrideWith(
              (ref) => {'fixture-board': args},
            ),
            gameUpdatesBatchStreamProvider.overrideWith(
              (ref, key) => const Stream<Map<String, LiveGameUpdate>>.empty(),
            ),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 500,
                child: Consumer(
                  builder: (context, ref, _) {
                    widgetRef = ref;
                    return const EventGamesTable(tabId: 'fixture-board');
                  },
                ),
              ),
            ),
          ),
        ),
      );
      await settleRail(tester);
      final container = ProviderScope.containerOf(
        tester.element(find.byType(EventGamesTable)),
      );
      BoardTabGameArgs? board() =>
          container.read(boardTabGameArgsByTabIdProvider)['fixture-board'];
      Future<void> pick(String section) async {
        await tester.tap(find.byKey(const ValueKey('board-event-section')));
        await settleRail(tester);
        await tester.tap(find.text(section).last);
        await settleRail(tester);
      }

      expect(find.text('White open-2-1'), findsOneWidget);

      // Its newest round opens, and the board keeps its game.
      await pick('Women');
      expect(find.text('White women-2-1'), findsOneWidget);
      expect(find.text('White open-2-1'), findsNothing);
      expect(board()?.gameId, 'open-2-1');

      // Next and previous go by the open game, not by the list on show.
      final step = navigateActiveEventGame(
        widgetRef!,
        context: tester.element(find.byType(EventGamesTable)),
        delta: 1,
      );
      await settleRail(tester);
      await step;
      await settleRail(tester);
      expect(board()?.gameId, 'open-1-1');
      expect(find.text('White women-2-1'), findsOneWidget);

      // A section without games does not take the way back away.
      await pick('Knockout');
      expect(find.text('No games published yet.'), findsOneWidget);
      await pick('Open');
      expect(find.text('White open-1-1'), findsOneWidget);

      // A game opened there makes that section the board's own.
      await pick('Women');
      await tester.tap(find.text('White women-2-1'));
      await settleRail(tester);
      expect(board()?.gameId, 'women-2-1');
      expect(board()?.eventGamesKey?.tourId, 'women');
      expect(find.text('White women-2-1'), findsOneWidget);
      await pick('Open');
      expect(find.text('White open-2-1'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('a round of a big open shows its games when it is opened', (
    tester,
  ) async {
    // World Rapid 2026, 114 boards in every round. The list draws a part of
    // the loaded games, and the closed rounds above used it all up.
    await pumpOpen(tester, boards: 114);
    Future<void> settle() => settleRail(tester);
    await settle();
    expect(find.text('White r4-1'), findsOneWidget);
    await tester.tap(find.text('Round 4'));
    await settle();
    expect(find.text('White r4-1'), findsNothing);
    for (final round in [1, 2, 3]) {
      await tester.tap(find.text('Round $round'));
      await settle();
      expect(
        find.text('White r$round-1'),
        findsOneWidget,
        reason: 'round $round',
      );
      expect(find.text('No games published yet.'), findsNothing);
      expect(find.text('Loading games…'), findsNothing);
      await tester.tap(find.text('Round $round'));
      await settle();
    }
    // The rest follows by scrolling down with the wheel. At the end of the
    // list the wheel moves nothing, unlike a drag, which bounces.
    final wheel = TestPointer(1, PointerDeviceKind.mouse)
      ..hover(tester.getCenter(find.byType(EventGamesTable)));
    Future<void> scroll(double by) async {
      await tester.sendEventToBinding(wheel.scroll(Offset(0, by)));
      await settle();
    }

    for (final round in [1, 3]) {
      await tester.tap(find.text('Round $round'));
      await settle();
      for (var i = 0; i < 40; i++) {
        await scroll(500);
        if (find.text('White r$round-114').evaluate().isNotEmpty) break;
      }
      expect(
        find.text('White r$round-114'),
        findsOneWidget,
        reason: 'round $round',
      );
      for (var i = 0; i < 40; i++) {
        if (find.text('Round $round').hitTestable().evaluate().isNotEmpty) {
          break;
        }
        await scroll(-900);
      }
      await tester.tap(find.text('Round $round'));
      await settle();
    }
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the round open from the start is not cut off either', (
    tester,
  ) async {
    // 60 games of the closed round 5 left room for four of round 4, in a list
    // too short to scroll.
    await pumpOpen(tester, boards: 60);
    await settleRail(tester);
    expect(find.text('White r4-1'), findsOneWidget);
    expect(find.text('White r4-6'), findsOneWidget);
    // The event's first page ended inside round 3, after four games.
    await tester.tap(find.text('Round 4'));
    await settleRail(tester);
    await tester.tap(find.text('Round 3'));
    await settleRail(tester);
    expect(find.text('White r3-1'), findsOneWidget);
    expect(find.text('White r3-6'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('leaving an event ends what it was loading', (tester) async {
    final repository = await pumpOpen(tester, boards: 114);
    await settleRail(tester);
    final wheel = TestPointer(1, PointerDeviceKind.mouse)
      ..hover(tester.getCenter(find.byType(EventGamesTable)));
    Future<void> scrollDown() async {
      for (var i = 0; i < 12; i++) {
        await tester.sendEventToBinding(wheel.scroll(const Offset(0, 900)));
        await settleRail(tester);
      }
    }

    final gate = repository.nextPagesGate = Completer();
    await scrollDown();
    final args = ProviderScope.containerOf(
      tester.element(find.byType(EventGamesTable)),
    ).read(boardTabGameArgsByTabIdProvider.notifier);
    args.state = {
      'fixture-board': args.state['fixture-board']!.copyWith(
        eventGamesKey: const BoardTabEventGamesKey(
          tourId: 'tour-2',
          selectedGameId: 'r4-1',
          selectedRoundId: 'round-4',
          selectedBoardNumber: 1,
        ),
      ),
    };
    await settleRail(tester);
    int asked() =>
        repository.tourPageCalls.where((call) => call.id == 'tour-1').length;
    final before = asked();
    repository.nextPagesGate = null;
    gate.complete();
    await settleRail(tester);
    expect(asked(), before);
    // The new event is not held up by the old one.
    await scrollDown();
    expect(find.text('White r4-114'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a failing server is not asked again with every scroll', (
    tester,
  ) async {
    final repository = await pumpOpen(tester, boards: 114);
    await settleRail(tester);
    final wheel = TestPointer(1, PointerDeviceKind.mouse)
      ..hover(tester.getCenter(find.byType(EventGamesTable)));
    Future<void> scroll(double by) async {
      await tester.sendEventToBinding(wheel.scroll(Offset(0, by)));
      await settleRail(tester);
    }

    int asked() =>
        repository.roundIdsPageCalls.length +
        repository.tourPageCalls.where((call) => call.offset > 0).length;
    repository.offline = true;
    for (var i = 0; i < 12; i++) {
      await scroll(500);
    }
    final before = asked();
    for (var i = 0; i < 10; i++) {
      await scroll(i.isEven ? -20 : 20);
    }
    expect(asked() - before, lessThanOrEqualTo(1));
    // Back online it goes on by itself.
    repository.offline = false;
    await tester.pump(const Duration(seconds: 11));
    for (var i = 0; i < 30; i++) {
      if (find.text('White r4-114').evaluate().isNotEmpty) break;
      await scroll(500);
    }
    expect(find.text('White r4-114'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a selected Source rail does not start the Event session', (
    tester,
  ) async {
    final repository = _FakeGameRepository(
      firstTourPage: <Games>[
        _game(id: 'event-game', roundId: 'round-1', boardNumber: 1),
      ],
      selectedRoundPage: const <Games>[],
      totalCount: 1,
    );
    final source = TournamentGameSummary.fromGame(
      _game(id: 'source-game', roundId: 'round-1', boardNumber: 1),
    );
    final event = TournamentGameSummary.fromGame(
      _game(id: 'event-game', roundId: 'round-1', boardNumber: 1),
    );
    final args = BoardTabGameArgs(
      gameId: source.id,
      pgn: '',
      label: 'Source game',
      whiteName: source.whitePlayer,
      blackName: source.blackPlayer,
      routeTitle: 'Source',
      routeGames: <TournamentGameSummary>[source],
      eventGames: <TournamentGameSummary>[event],
      eventGamesKey: const BoardTabEventGamesKey(
        tourId: 'tour-1',
        selectedGameId: 'event-game',
        selectedRoundId: 'round-1',
        selectedBoardNumber: 1,
      ),
      gameListSelectedId: source.id,
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentBroadcastGames,
          gameRepositoryProvider.overrideWithValue(repository),
          gamesTourProvider.overrideWith((ref, tourId) => _IdleGames()),
          desktopTabsProvider.overrideWith((ref) => realTabFixture()),
          boardTabGameArgsByTabIdProvider.overrideWith(
            (ref) => <String, BoardTabGameArgs>{'fixture-board': args},
          ),
          gameUpdatesBatchStreamProvider.overrideWith(
            (ref, key) => const Stream<Map<String, LiveGameUpdate>>.empty(),
          ),
        ],
        child: const MaterialApp(
          home: SizedBox(
            width: EventGamesTable.width,
            height: 700,
            child: EventGamesTable(tabId: 'fixture-board'),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();

    expect(repository.tourPageCalls, isEmpty);
    expect(repository.roundPageCalls, isEmpty);
    expect(repository.selectedGameCalls, isEmpty);
    expect(repository.countCalls, isEmpty);
  });

  testWidgets('a Source list is shown in the order next takes', (tester) async {
    // As Reports lists them, strongest first; the boards are of three events.
    final games = [
      for (final (id, board) in [('Andreikin', 14), ('Osbo', 25), ('Leiva', 8)])
        TournamentGameSummary.fromGame(
          _smartGmGame(
            id: id,
            boardNumber: board,
            averageRating: 2500,
            whiteName: id,
            blackName: 'Rival of $id',
            day: DateTime(2026, 12, 24),
          ),
        ),
    ];
    WidgetRef? capturedRef;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentBroadcastGames,
          gamesTourProvider.overrideWith((ref, tourId) => _IdleGames()),
          desktopTabsProvider.overrideWith((ref) => realTabFixture()),
          boardTabGameArgsByTabIdProvider.overrideWith(
            (ref) => <String, BoardTabGameArgs>{
              'fixture-board': BoardTabGameArgs(
                gameId: 'Andreikin',
                pgn: '',
                label: '',
                whiteName: 'Andreikin',
                blackName: '',
                routeTitle: 'Reports · Brilliant',
                routeGames: games,
                gameListSelectedId: 'Andreikin',
              ),
            },
          ),
          gameUpdatesBatchStreamProvider.overrideWith(
            (ref, key) => const Stream<Map<String, LiveGameUpdate>>.empty(),
          ),
        ],
        child: MaterialApp(
          home: Consumer(
            builder: (context, ref, _) {
              capturedRef = ref;
              return const SizedBox(
                width: EventGamesTable.width,
                height: 700,
                child: EventGamesTable(tabId: 'fixture-board'),
              );
            },
          ),
        ),
      ),
    );
    await tester.pump();

    double top(String player) => tester.getTopLeft(find.text(player)).dy;
    expect(top('Andreikin'), lessThan(top('Osbo')));
    expect(top('Osbo'), lessThan(top('Leiva')));
    expect(peekActiveEventGame(capturedRef!, delta: 1)?.game?.id, 'Osbo');
  });

  testWidgets('GM Source Ctrl navigation follows the visible Smart order', (
    tester,
  ) async {
    final day = DateTime(2026, 8, 13);
    final rawProviderGames = <Games>[
      _smartGmGame(
        id: 'selected-petrosyan-di-benedetto',
        boardNumber: 2,
        averageRating: 2800,
        whiteName: 'Petrosyan',
        blackName: 'Di Benedetto',
        day: day,
      ),
      _smartGmGame(
        id: 'previous-chasin-sargsyan',
        boardNumber: 1,
        averageRating: 2700,
        whiteName: 'Chasin',
        blackName: 'Sargsyan',
        day: day,
      ),
      _smartGmGame(
        id: 'next-costa-muthaiah',
        boardNumber: 3,
        averageRating: 2600,
        whiteName: 'Costa',
        blackName: 'Muthaiah',
        day: day,
      ),
    ];
    final visibleGames = orderedDesktopSmartGames(
      rawProviderGames.map(GamesTourModel.fromGame).toList(growable: false),
      type: PremiumGamesType.gm,
      now: day,
    ).map(TournamentGameSummary.fromGamesTourModel).toList(growable: false);
    expect(visibleGames.map((game) => game.id), <String>[
      'previous-chasin-sargsyan',
      'selected-petrosyan-di-benedetto',
      'next-costa-muthaiah',
    ]);

    final selected = visibleGames[1];
    final args = BoardTabGameArgs(
      gameId: selected.id,
      pgn: '',
      label: selected.name,
      whiteName: selected.whitePlayer,
      blackName: selected.blackPlayer,
      routeTitle: 'GM',
      routeGames: visibleGames,
      routeGamesContinuation: const BoardTabGamesContinuation.smartGames(
        PremiumGamesType.gm,
      ),
      gameListSelectedId: selected.id,
    );
    final repository = _FakeGameRepository(
      firstTourPage: const <Games>[],
      selectedRoundPage: const <Games>[],
      totalCount: 0,
      smartDay: day,
      smartGames: rawProviderGames,
    );
    WidgetRef? capturedRef;
    BuildContext? capturedContext;

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentBroadcastGames,
          // Stepping through a smart collection's games is Premium content.
          ...desktopPremiumTestOverrides,
          gameRepositoryProvider.overrideWithValue(repository),
          desktopTabsProvider.overrideWith((ref) => realTabFixture()),
          boardTabGameArgsByTabIdProvider.overrideWith(
            (ref) => <String, BoardTabGameArgs>{'fixture-board': args},
          ),
        ],
        child: MaterialApp(
          home: Consumer(
            builder: (context, ref, child) {
              capturedRef = ref;
              capturedContext = context;
              ref.watch(premiumGamesProvider(PremiumGamesType.gm));
              return const SizedBox.shrink();
            },
          ),
        ),
      ),
    );
    final container = ProviderScope.containerOf(capturedContext!);
    for (var attempt = 0; attempt < 10; attempt++) {
      await tester.pump();
      if (container
              .read(premiumGamesProvider(PremiumGamesType.gm))
              .valueOrNull !=
          null) {
        break;
      }
    }

    await navigateActiveEventGame(
      capturedRef!,
      context: capturedContext!,
      delta: 1,
    );
    await tester.pump();
    var opened =
        container.read(boardTabGameArgsByTabIdProvider)['fixture-board'];
    expect(opened?.gameId, 'next-costa-muthaiah');
    expect(opened?.eventGamesKey, isNull);

    container.read(boardTabGameArgsByTabIdProvider.notifier).state = {
      'fixture-board': args,
    };
    await navigateActiveEventGame(
      capturedRef!,
      context: capturedContext!,
      delta: -1,
    );
    await tester.pump();
    opened = container.read(boardTabGameArgsByTabIdProvider)['fixture-board'];
    expect(opened?.gameId, 'previous-chasin-sargsyan');
    expect(opened?.eventGamesKey, isNull);
  });

  testWidgets('keyboard navigation crosses a lazy page without a full fetch', (
    tester,
  ) async {
    final firstPage = List<Games>.generate(
      kEventRailGamesPageSize,
      (index) =>
          _game(id: 'first-$index', roundId: 'round-1', boardNumber: index + 1),
    );
    final secondPage = List<Games>.generate(
      kEventRailGamesPageSize,
      (index) => _game(
        id: 'second-$index',
        roundId: 'round-1',
        boardNumber: index + kEventRailGamesPageSize + 1,
      ),
    );
    final repository = _FakeGameRepository(
      firstTourPage: firstPage,
      selectedRoundPage: const <Games>[],
      totalCount: kEventRailGamesPageSize * 2,
      continuationFuture: Future<List<Games>>.value(secondPage),
    );
    final summaries = <TournamentGameSummary>[
      for (final game in firstPage) TournamentGameSummary.fromGame(game),
    ];
    final selected = summaries.last;
    final args = BoardTabGameArgs(
      gameId: selected.id,
      pgn: '',
      label: selected.name,
      whiteName: selected.whitePlayer,
      blackName: selected.blackPlayer,
      tournamentTitle: 'Huge event',
      eventGames: summaries,
      eventGamesKey: BoardTabEventGamesKey(
        tourId: 'tour-1',
        selectedGameId: selected.id,
        selectedRoundId: selected.roundId,
        selectedBoardNumber: selected.boardNumber,
      ),
      gameListSelectedId: selected.id,
    );
    WidgetRef? capturedRef;
    BuildContext? capturedContext;

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentBroadcastGames,
          gameRepositoryProvider.overrideWithValue(repository),
          gamesTourProvider.overrideWith((ref, tourId) => _IdleGames()),
          desktopTabsProvider.overrideWith((ref) => realTabFixture()),
          boardTabGameArgsByTabIdProvider.overrideWith(
            (ref) => <String, BoardTabGameArgs>{'fixture-board': args},
          ),
        ],
        child: MaterialApp(
          home: Consumer(
            builder: (context, ref, child) {
              capturedRef = ref;
              capturedContext = context;
              return const SizedBox.shrink();
            },
          ),
        ),
      ),
    );

    final container = ProviderScope.containerOf(capturedContext!);
    final provider = eventRailGamesProvider(
      EventRailGamesProviderKey(
        ownerId: 'fixture-board',
        eventKey: args.eventGamesKey!,
      ),
    );
    final subscription = container.listen<AsyncValue<EventRailGamesState>>(
      provider,
      (_, __) {},
      fireImmediately: true,
    );
    addTearDown(subscription.close);
    await container.read(provider.future);

    await navigateActiveEventGame(
      capturedRef!,
      context: capturedContext!,
      delta: 1,
    );
    await tester.pump();

    final opened =
        container.read(boardTabGameArgsByTabIdProvider)['fixture-board'];
    expect(opened?.gameId, 'second-0');
    expect(repository.legacyFullTourCalls, 0);
    expect(repository.tourPageCalls, <_PageCall>[
      const _PageCall(id: 'tour-1', limit: 64, offset: 0),
      const _PageCall(id: 'tour-1', limit: 64, offset: 64),
    ]);
  });

  testWidgets('two rapid navigation commands land two games ahead', (
    tester,
  ) async {
    final games = List<Games>.generate(
      3,
      (index) => _game(
        id: 'game-${index + 1}',
        roundId: 'round-1',
        boardNumber: index + 1,
      ),
      growable: false,
    );
    final repository = _FakeGameRepository(
      firstTourPage: games,
      selectedRoundPage: games,
      selectedGame: games.first,
      totalCount: games.length,
    );
    final summaries = games
        .map(TournamentGameSummary.fromGame)
        .toList(growable: false);
    final selected = summaries.first;
    final args = BoardTabGameArgs(
      gameId: selected.id,
      pgn: '',
      label: selected.name,
      whiteName: selected.whitePlayer,
      blackName: selected.blackPlayer,
      tournamentTitle: 'Rapid navigation event',
      eventGames: summaries,
      eventGamesKey: BoardTabEventGamesKey(
        tourId: 'tour-1',
        selectedGameId: selected.id,
        selectedRoundId: selected.roundId,
        selectedBoardNumber: selected.boardNumber,
      ),
      gameListSelectedId: selected.id,
    );
    WidgetRef? capturedRef;
    BuildContext? capturedContext;

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentBroadcastGames,
          gameRepositoryProvider.overrideWithValue(repository),
          gamesTourProvider.overrideWith((ref, tourId) => _IdleGames()),
          desktopTabsProvider.overrideWith((ref) => realTabFixture()),
          boardTabGameArgsByTabIdProvider.overrideWith(
            (ref) => <String, BoardTabGameArgs>{'fixture-board': args},
          ),
        ],
        child: MaterialApp(
          home: Consumer(
            builder: (context, ref, child) {
              capturedRef = ref;
              capturedContext = context;
              return const SizedBox.shrink();
            },
          ),
        ),
      ),
    );

    final container = ProviderScope.containerOf(capturedContext!);
    final provider = eventRailGamesProvider(
      EventRailGamesProviderKey(
        ownerId: 'fixture-board',
        eventKey: args.eventGamesKey!,
      ),
    );
    final subscription = container.listen<AsyncValue<EventRailGamesState>>(
      provider,
      (_, __) {},
      fireImmediately: true,
    );
    addTearDown(subscription.close);
    await container.read(provider.future);

    final firstCommand = navigateActiveEventGame(
      capturedRef!,
      context: capturedContext!,
      delta: 1,
    );
    final secondCommand = navigateActiveEventGame(
      capturedRef!,
      context: capturedContext!,
      delta: 1,
    );
    await Future.wait(<Future<void>>[firstCommand, secondCommand]);
    await tester.pump();

    final opened =
        container.read(boardTabGameArgsByTabIdProvider)['fixture-board'];
    expect(opened?.gameId, 'game-3');
    expect(opened?.gameListSelectedId, 'game-3');
    expect(repository.tourPageCalls, <_PageCall>[
      const _PageCall(id: 'tour-1', limit: 64, offset: 0),
    ]);
    // The round catalog is lightweight metadata fetched once per event so the
    // rail can list every round at first paint. Navigation must not re-fetch it.
    expect(repository.roundCatalogCalls, <String>['tour-1']);
    expect(repository.legacyFullTourCalls, 0);
  });

  testWidgets(
    'prev/next board game buttons advance when rail hydration is inactive',
    (tester) async {
      // Regression: ensureNavigationAdjacency hard-failed when the rail was
      // backgrounded / lifecycle-paused, so Board << >> and prev/next game
      // shortcuts no-op'd even though the multi-game list was already in
      // memory. Soft-fail adjacency + in-memory neighbor detection must still
      // switch the active board game id in both directions.
      final games = List<Games>.generate(
        3,
        (index) => _game(
          id: 'nav-game-${index + 1}',
          roundId: 'round-1',
          boardNumber: index + 1,
        ),
        growable: false,
      );
      final repository = _FakeGameRepository(
        firstTourPage: games,
        selectedRoundPage: games,
        selectedGame: games.first,
        totalCount: games.length,
      );
      final summaries = games
          .map(TournamentGameSummary.fromGame)
          .toList(growable: false);
      final selected = summaries.first;
      final args = BoardTabGameArgs(
        gameId: selected.id,
        pgn: '',
        label: selected.name,
        whiteName: selected.whitePlayer,
        blackName: selected.blackPlayer,
        tournamentTitle: 'Inactive rail navigation',
        eventGames: summaries,
        eventGamesKey: BoardTabEventGamesKey(
          tourId: 'tour-1',
          selectedGameId: selected.id,
          selectedRoundId: selected.roundId,
          selectedBoardNumber: selected.boardNumber,
        ),
        gameListSelectedId: selected.id,
      );
      WidgetRef? capturedRef;
      BuildContext? capturedContext;

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            currentBroadcastGames,
            gameRepositoryProvider.overrideWithValue(repository),
            desktopTabsProvider.overrideWith((ref) => realTabFixture()),
            boardTabGameArgsByTabIdProvider.overrideWith(
              (ref) => <String, BoardTabGameArgs>{'fixture-board': args},
            ),
          ],
          child: MaterialApp(
            home: Consumer(
              builder: (context, ref, child) {
                capturedRef = ref;
                capturedContext = context;
                return const SizedBox.shrink();
              },
            ),
          ),
        ),
      );

      final container = ProviderScope.containerOf(capturedContext!);
      final provider = eventRailGamesProvider(
        EventRailGamesProviderKey(
          ownerId: 'fixture-board',
          eventKey: args.eventGamesKey!,
        ),
      );
      final subscription = container.listen<AsyncValue<EventRailGamesState>>(
        provider,
        (_, __) {},
        fireImmediately: true,
      );
      addTearDown(subscription.close);
      await container.read(provider.future);

      // Simulate the EventGamesTable background / lifecycle-paused path that
      // previously made ensureNavigationAdjacency return false.
      container.read(provider.notifier).setForeground(false);
      expect(
        await container.read(provider.notifier).ensureNavigationAdjacency(1),
        isTrue,
      );

      await navigateActiveEventGame(
        capturedRef!,
        context: capturedContext!,
        delta: 1,
      );
      await tester.pump();

      var opened =
          container.read(boardTabGameArgsByTabIdProvider)['fixture-board'];
      expect(opened?.gameId, 'nav-game-2');
      expect(opened?.gameListSelectedId, 'nav-game-2');

      await navigateActiveEventGame(
        capturedRef!,
        context: capturedContext!,
        delta: 1,
      );
      await tester.pump();
      opened = container.read(boardTabGameArgsByTabIdProvider)['fixture-board'];
      expect(opened?.gameId, 'nav-game-3');

      await navigateActiveEventGame(
        capturedRef!,
        context: capturedContext!,
        delta: -1,
      );
      await tester.pump();
      opened = container.read(boardTabGameArgsByTabIdProvider)['fixture-board'];
      expect(opened?.gameId, 'nav-game-2');
      expect(opened?.gameListSelectedId, 'nav-game-2');

      // Edge no-op: already at the last game after advancing again.
      await navigateActiveEventGame(
        capturedRef!,
        context: capturedContext!,
        delta: 1,
      );
      await tester.pump();
      opened = container.read(boardTabGameArgsByTabIdProvider)['fixture-board'];
      expect(opened?.gameId, 'nav-game-3');
      await navigateActiveEventGame(
        capturedRef!,
        context: capturedContext!,
        delta: 1,
      );
      await tester.pump();
      opened = container.read(boardTabGameArgsByTabIdProvider)['fixture-board'];
      expect(opened?.gameId, 'nav-game-3');
    },
  );

  testWidgets(
    'prev/next board game advances from multi-game args without rail listen',
    (tester) async {
      // Board << >> must work from the board-tab args map alone when the
      // event-rail provider was never kept alive (autoDispose / no rail
      // listener). This is the real click/keyboard entry: navigateActiveEventGame.
      final games = List<Games>.generate(
        2,
        (index) => _game(
          id: 'seed-game-${index + 1}',
          roundId: 'round-1',
          boardNumber: index + 1,
        ),
        growable: false,
      );
      final repository = _FakeGameRepository(
        firstTourPage: games,
        selectedRoundPage: games,
        selectedGame: games.first,
        totalCount: games.length,
      );
      final summaries = games
          .map(TournamentGameSummary.fromGame)
          .toList(growable: false);
      final selected = summaries.first;
      final args = BoardTabGameArgs(
        gameId: selected.id,
        pgn: '',
        label: selected.name,
        whiteName: selected.whitePlayer,
        blackName: selected.blackPlayer,
        tournamentTitle: 'Seed-only navigation',
        eventGames: summaries,
        eventGamesKey: BoardTabEventGamesKey(
          tourId: 'tour-1',
          selectedGameId: selected.id,
          selectedRoundId: selected.roundId,
          selectedBoardNumber: selected.boardNumber,
        ),
        gameListSelectedId: selected.id,
      );
      WidgetRef? capturedRef;
      BuildContext? capturedContext;

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            currentBroadcastGames,
            gameRepositoryProvider.overrideWithValue(repository),
            desktopTabsProvider.overrideWith((ref) => realTabFixture()),
            boardTabGameArgsByTabIdProvider.overrideWith(
              (ref) => <String, BoardTabGameArgs>{'fixture-board': args},
            ),
          ],
          child: MaterialApp(
            home: Consumer(
              builder: (context, ref, child) {
                capturedRef = ref;
                capturedContext = context;
                return const SizedBox.shrink();
              },
            ),
          ),
        ),
      );

      final container = ProviderScope.containerOf(capturedContext!);

      await navigateActiveEventGame(
        capturedRef!,
        context: capturedContext!,
        delta: 1,
      );
      await tester.pump();

      final opened =
          container.read(boardTabGameArgsByTabIdProvider)['fixture-board'];
      expect(opened?.gameId, 'seed-game-2');
      expect(opened?.gameListSelectedId, 'seed-game-2');

      await navigateActiveEventGame(
        capturedRef!,
        context: capturedContext!,
        delta: -1,
      );
      await tester.pump();
      final retreated =
          container.read(boardTabGameArgsByTabIdProvider)['fixture-board'];
      expect(retreated?.gameId, 'seed-game-1');
      expect(retreated?.gameListSelectedId, 'seed-game-1');
    },
  );

  testWidgets('only a reader who saw the game end is taken to the next round', (
    tester,
  ) async {
    final moved = DateTime.utc(2026, 12, 24, 8);
    TournamentGameSummary row(
      String id,
      String round, {
      GameStatus status = GameStatus.ongoing,
      DateTime? lastMove,
      DateTime? roundStartsAt,
    }) => TournamentGameSummary(
      id: id,
      name: id,
      whitePlayer: 'White $id',
      blackPlayer: 'Black $id',
      hasPgn: false,
      tourId: 'tour-1',
      roundId: round,
      roundName: round,
      boardNumber: 28,
      status: status,
      lastMoveTime: lastMove,
      hasStarted: lastMove != null,
      roundStartsAt: roundStartsAt,
    );
    TournamentGameSummary open(GameStatus status, int minute) => row(
      'open',
      'Round 1',
      status: status,
      lastMove: moved.add(Duration(minutes: minute)),
      roundStartsAt: moved.subtract(const Duration(hours: 2)),
    );
    final now = DateTime.now();
    final pairing = row(
      'next',
      'Round 2',
      roundStartsAt: now.add(const Duration(hours: 1)),
    );
    // The rail does not refresh this row, so the schedule has to tell.
    final due = row(
      'next',
      'Round 2',
      roundStartsAt: now.subtract(const Duration(minutes: 1)),
    );
    final started = row(
      'next',
      'Round 2',
      lastMove: moved.add(const Duration(minutes: 9)),
    );
    final over = open(GameStatus.whiteWins, 1);

    Future<String?> endsOn(List<List<TournamentGameSummary>> looks) async {
      BoardTabGameArgs args(List<TournamentGameSummary> games) =>
          BoardTabGameArgs(
            gameId: 'open',
            pgn: '',
            label: 'open',
            whiteName: 'White',
            blackName: 'Black',
            tournamentTitle: 'Event',
            eventGames: games,
            sourceGame: gamesTourModelFromTournamentSummary(games.first),
            eventGamesKey: const BoardTabEventGamesKey(
              tourId: 'tour-1',
              selectedGameId: 'open',
              selectedRoundId: 'Round 1',
              selectedBoardNumber: 28,
            ),
            gameListSelectedId: 'open',
          );
      final container = ProviderContainer(
        overrides: [
          currentBroadcastGames,
          gameRepositoryProvider.overrideWithValue(
            _FakeGameRepository(
              firstTourPage: const <Games>[],
              selectedRoundPage: const <Games>[],
              totalCount: 2,
              roundCatalog: [
                for (final round in ['Round 1', 'Round 2'])
                  EventRailRoundMetadata(
                    id: round,
                    name: round,
                    startsAt: null,
                    createdAt: null,
                  ),
              ],
            ),
          ),
          gameUpdatesBatchStreamProvider.overrideWith(
            (ref, key) => const Stream<Map<String, LiveGameUpdate>>.empty(),
          ),
          gamesTourProvider.overrideWith((ref, tourId) => _IdleGames()),
          desktopTabsProvider.overrideWith((ref) => realTabFixture()),
          boardTabGameArgsByTabIdProvider.overrideWith(
            (ref) => {'fixture-board': args(looks.first)},
          ),
        ],
      );
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 360,
                child: EventGamesTable(tabId: 'fixture-board'),
              ),
            ),
          ),
        ),
      );
      final tabs = container.read(boardTabGameArgsByTabIdProvider.notifier);
      for (final games in looks) {
        tabs.state = {'fixture-board': args(games)};
        await tester.pump(const Duration(milliseconds: 200));
        await tester.pump(const Duration(milliseconds: 200));
      }
      final gameId = tabs.state['fixture-board']?.gameId;
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(minutes: 1));
      container.dispose();
      return gameId;
    }

    // A cold link: the game first, the rest of the event later.
    expect(
      await endsOn([
        [over],
        [over, pairing],
        [over, due],
        [over, started],
      ]),
      'open',
    );
    // A live watcher stays through the pairing and leaves when it starts.
    final watched = [
      [open(GameStatus.ongoing, 0)],
      [open(GameStatus.ongoing, 1), pairing],
      [over, pairing],
    ];
    expect(await endsOn(watched), 'open');
    for (final start in [due, started]) {
      expect(
        await endsOn([
          ...watched,
          [over, start],
        ]),
        'next',
      );
    }
  });

  testWidgets('the round catalog survives loading more pages', (tester) async {
    // Regression: loadMore rebuilt the state without carrying roundCatalog, so
    // it reset to empty on the first extra page. The rail then fell back to
    // headings derived from loaded rows, which dropped rounds and reshuffled the
    // order while the user was scrolling.
    final allGames = <Games>[
      for (var index = 0; index < kEventRailGamesPageSize * 2; index++)
        _game(id: 'game-$index', roundId: 'round-1', boardNumber: index + 1),
    ];
    final repository = _FakeGameRepository(
      firstTourPage: allGames.take(kEventRailGamesPageSize).toList(),
      selectedRoundPage: const <Games>[],
      selectedGame: allGames.first,
      totalCount: allGames.length,
      tourPagesByOffset: <int, List<Games>>{
        kEventRailGamesPageSize: allGames.sublist(kEventRailGamesPageSize),
      },
      allRoundGames: allGames,
      roundCatalog: <EventRailRoundMetadata>[
        for (var round = 1; round <= 4; round++)
          EventRailRoundMetadata(
            id: 'round-$round',
            name: 'Round $round',
            startsAt: DateTime.utc(2026, 7, round),
            createdAt: DateTime.utc(2026, 7, round),
          ),
      ],
    );

    BuildContext? capturedContext;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentBroadcastGames,
          gameRepositoryProvider.overrideWithValue(repository),
          gamesTourProvider.overrideWith((ref, tourId) => _IdleGames()),
        ],
        child: MaterialApp(
          home: Consumer(
            builder: (context, ref, child) {
              capturedContext = context;
              return const SizedBox.shrink();
            },
          ),
        ),
      ),
    );

    final container = ProviderScope.containerOf(capturedContext!);
    final provider = eventRailGamesProvider(
      EventRailGamesProviderKey(
        ownerId: 'catalog-survives',
        eventKey: const BoardTabEventGamesKey(
          tourId: 'tour-1',
          selectedGameId: 'game-0',
          selectedRoundId: 'round-1',
        ),
      ),
    );
    final subscription = container.listen<AsyncValue<EventRailGamesState>>(
      provider,
      (_, __) {},
      fireImmediately: true,
    );
    addTearDown(subscription.close);

    final first = await container.read(provider.future);
    expect(first.roundCatalog, hasLength(4));

    await container.read(provider.notifier).loadMore();
    await tester.pump();

    final afterLoadMore = container.read(provider).requireValue;
    expect(afterLoadMore.games.length, greaterThan(first.games.length));
    expect(
      afterLoadMore.roundCatalog,
      hasLength(4),
      reason: 'loadMore must not erase the authoritative round catalog',
    );
  });

  testWidgets('navigation waits for an in-flight continuation page', (
    tester,
  ) async {
    final firstPage = List<Games>.generate(
      kEventRailGamesPageSize,
      (index) =>
          _game(id: 'first-$index', roundId: 'round-1', boardNumber: index + 1),
      growable: false,
    );
    final secondPage = List<Games>.generate(
      kEventRailGamesPageSize,
      (index) => _game(
        id: 'second-$index',
        roundId: 'round-1',
        boardNumber: index + kEventRailGamesPageSize + 1,
      ),
      growable: false,
    );
    final continuation = Completer<List<Games>>();
    final repository = _FakeGameRepository(
      firstTourPage: firstPage,
      selectedRoundPage: firstPage,
      selectedGame: firstPage.last,
      totalCount: firstPage.length + secondPage.length,
      continuationFuture: continuation.future,
    );
    final summaries = firstPage
        .map(TournamentGameSummary.fromGame)
        .toList(growable: false);
    final selected = summaries.last;
    final args = BoardTabGameArgs(
      gameId: selected.id,
      pgn: '',
      label: selected.name,
      whiteName: selected.whitePlayer,
      blackName: selected.blackPlayer,
      tournamentTitle: 'Paginated event',
      eventGames: summaries,
      eventGamesKey: BoardTabEventGamesKey(
        tourId: 'tour-1',
        selectedGameId: selected.id,
        selectedRoundId: selected.roundId,
        selectedBoardNumber: selected.boardNumber,
      ),
      gameListSelectedId: selected.id,
    );
    WidgetRef? capturedRef;
    BuildContext? capturedContext;

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentBroadcastGames,
          gameRepositoryProvider.overrideWithValue(repository),
          gamesTourProvider.overrideWith((ref, tourId) => _IdleGames()),
          desktopTabsProvider.overrideWith((ref) => realTabFixture()),
          boardTabGameArgsByTabIdProvider.overrideWith(
            (ref) => <String, BoardTabGameArgs>{'fixture-board': args},
          ),
        ],
        child: MaterialApp(
          home: Consumer(
            builder: (context, ref, child) {
              capturedRef = ref;
              capturedContext = context;
              return const SizedBox.shrink();
            },
          ),
        ),
      ),
    );

    final container = ProviderScope.containerOf(capturedContext!);
    final provider = eventRailGamesProvider(
      EventRailGamesProviderKey(
        ownerId: 'fixture-board',
        eventKey: args.eventGamesKey!,
      ),
    );
    final subscription = container.listen<AsyncValue<EventRailGamesState>>(
      provider,
      (_, __) {},
      fireImmediately: true,
    );
    addTearDown(subscription.close);
    await container.read(provider.future);

    final pageLoad = container.read(provider.notifier).loadMore();
    var navigationCompleted = false;
    final navigation = navigateActiveEventGame(
      capturedRef!,
      context: capturedContext!,
      delta: 1,
    ).whenComplete(() => navigationCompleted = true);
    await tester.pump();

    expect(navigationCompleted, isFalse);
    expect(
      container.read(boardTabGameArgsByTabIdProvider)['fixture-board']?.gameId,
      selected.id,
    );
    expect(container.read(provider).requireValue.isLoadingMore, isTrue);

    continuation.complete(secondPage);
    expect(await pageLoad, isTrue);
    await navigation;
    expect(navigationCompleted, isTrue);
    await tester.pump();

    final opened =
        container.read(boardTabGameArgsByTabIdProvider)['fixture-board'];
    expect(opened?.gameId, 'second-0');
    expect(opened?.gameListSelectedId, 'second-0');
    expect(repository.tourPageCalls, <_PageCall>[
      const _PageCall(id: 'tour-1', limit: 64, offset: 0),
      const _PageCall(id: 'tour-1', limit: 64, offset: 64),
    ]);
    expect(repository.legacyFullTourCalls, 0);
  });

  testWidgets('keyboard navigation re-centers a sparse selected-round window', (
    tester,
  ) async {
    final allGames = List<Games>.generate(
      1092,
      (index) => _game(
        id: 'game-${index + 1}',
        roundId: 'round-1',
        boardNumber: index + 1,
      ),
    );
    final initialWindow = allGames.sublist(467, 531);
    final recenteredWindow = allGames.sublist(435, 499);
    final repository = _FakeGameRepository(
      firstTourPage: allGames.take(kEventRailGamesPageSize).toList(),
      selectedRoundPage: initialWindow,
      roundPagesByOffset: <int, List<Games>>{435: recenteredWindow},
      totalCount: allGames.length,
      selectedGame: allGames[499],
    );
    final selected = TournamentGameSummary.fromGame(allGames[499]);
    final args = BoardTabGameArgs(
      gameId: selected.id,
      pgn: '',
      label: selected.name,
      whiteName: selected.whitePlayer,
      blackName: selected.blackPlayer,
      tournamentTitle: 'Huge event',
      eventGames: <TournamentGameSummary>[
        for (final game in <Games>[
          ...allGames.take(kEventRailGamesPageSize),
          ...initialWindow,
        ])
          TournamentGameSummary.fromGame(game),
      ],
      eventGamesKey: BoardTabEventGamesKey(
        tourId: 'tour-1',
        selectedGameId: selected.id,
        selectedRoundId: selected.roundId,
        selectedBoardNumber: selected.boardNumber,
      ),
      gameListSelectedId: selected.id,
    );
    WidgetRef? capturedRef;
    BuildContext? capturedContext;

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentBroadcastGames,
          gameRepositoryProvider.overrideWithValue(repository),
          gamesTourProvider.overrideWith((ref, tourId) => _IdleGames()),
          desktopTabsProvider.overrideWith((ref) => realTabFixture()),
          boardTabGameArgsByTabIdProvider.overrideWith(
            (ref) => <String, BoardTabGameArgs>{'fixture-board': args},
          ),
        ],
        child: MaterialApp(
          home: Consumer(
            builder: (context, ref, child) {
              capturedRef = ref;
              capturedContext = context;
              return const SizedBox.shrink();
            },
          ),
        ),
      ),
    );

    final container = ProviderScope.containerOf(capturedContext!);
    final provider = eventRailGamesProvider(
      EventRailGamesProviderKey(
        ownerId: 'fixture-board',
        eventKey: args.eventGamesKey!,
      ),
    );
    final subscription = container.listen<AsyncValue<EventRailGamesState>>(
      provider,
      (_, __) {},
      fireImmediately: true,
    );
    addTearDown(subscription.close);
    await container.read(provider.future);

    final boundary = TournamentGameSummary.fromGame(allGames[467]);
    final boundaryKey = BoardTabEventGamesKey(
      tourId: 'tour-1',
      selectedGameId: boundary.id,
      selectedRoundId: boundary.roundId,
      selectedBoardNumber: boundary.boardNumber,
    );
    container.read(boardTabGameArgsByTabIdProvider.notifier).update((tabs) {
      return <String, BoardTabGameArgs>{
        ...tabs,
        'fixture-board': args.copyWith(
          gameId: boundary.id,
          gameListSelectedId: boundary.id,
          eventGamesKey: boundaryKey,
        ),
      };
    });

    await navigateActiveEventGame(
      capturedRef!,
      context: capturedContext!,
      delta: -1,
    );
    await tester.pump();

    final opened =
        container.read(boardTabGameArgsByTabIdProvider)['fixture-board'];
    expect(opened?.gameId, 'game-467');
    expect(repository.legacyFullTourCalls, 0);
    expect(repository.roundPageCalls, <_PageCall>[
      const _PageCall(id: 'round-1', limit: 64, offset: 467),
      const _PageCall(id: 'round-1', limit: 64, offset: 435),
    ]);
  });

  testWidgets(
    'cross-round navigation follows visible rail order and hydrates gaps',
    (tester) async {
      final roundOrderAnchor = DateTime.now().subtract(
        const Duration(minutes: 1),
      );
      final allGames = <Games>[
        for (var round = 1; round <= 6; round++)
          for (var board = 1; board <= 40; board++)
            _game(
              id: 'round-$round-board-$board',
              roundId: 'round-$round',
              roundName: 'Stage ${String.fromCharCode(64 + round)}',
              // Rounds 3, 2 and 1 have started and render newest-first.
              // Rounds 4+ are upcoming and render oldest-first afterward.
              roundStartsAt: roundOrderAnchor.add(Duration(days: round - 3)),
              boardNumber: board,
            ),
      ];
      final roundTwo = allGames
          .where((game) => game.roundId == 'round-2')
          .toList(growable: false);
      final pages = <int, List<Games>>{
        for (
          var offset = kEventRailGamesPageSize;
          offset < allGames.length;
          offset += kEventRailGamesPageSize
        )
          offset: allGames.sublist(
            offset,
            math.min(offset + kEventRailGamesPageSize, allGames.length),
          ),
      };
      final repository = _FakeGameRepository(
        firstTourPage: allGames.take(kEventRailGamesPageSize).toList(),
        selectedRoundPage: roundTwo,
        selectedGame: roundTwo.first,
        totalCount: allGames.length,
        tourPagesByOffset: pages,
        allRoundGames: allGames,
        roundCatalog: <EventRailRoundMetadata>[
          for (var round = 1; round <= 6; round++)
            EventRailRoundMetadata(
              id: 'round-$round',
              name: 'Stage ${String.fromCharCode(64 + round)}',
              startsAt: roundOrderAnchor.add(Duration(days: round - 3)),
              createdAt: DateTime.utc(2026, 7, round),
            ),
        ],
      );
      final selected = TournamentGameSummary.fromGame(roundTwo.first);
      final args = BoardTabGameArgs(
        gameId: selected.id,
        pgn: '',
        label: selected.name,
        whiteName: selected.whitePlayer,
        blackName: selected.blackPlayer,
        tournamentTitle: 'Six-stage event',
        eventGames: <TournamentGameSummary>[
          for (final game in <Games>[
            ...allGames.take(kEventRailGamesPageSize),
            ...roundTwo,
          ])
            TournamentGameSummary.fromGame(game),
        ],
        eventGamesKey: BoardTabEventGamesKey(
          tourId: 'tour-1',
          selectedGameId: selected.id,
          selectedRoundId: selected.roundId,
          selectedBoardNumber: selected.boardNumber,
        ),
        gameListSelectedId: selected.id,
      );
      WidgetRef? capturedRef;
      BuildContext? capturedContext;

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            currentBroadcastGames,
            gameRepositoryProvider.overrideWithValue(repository),
            desktopTabsProvider.overrideWith((ref) => realTabFixture()),
            boardTabGameArgsByTabIdProvider.overrideWith(
              (ref) => <String, BoardTabGameArgs>{'fixture-board': args},
            ),
          ],
          child: MaterialApp(
            home: Consumer(
              builder: (context, ref, child) {
                capturedRef = ref;
                capturedContext = context;
                return const SizedBox.shrink();
              },
            ),
          ),
        ),
      );

      final container = ProviderScope.containerOf(capturedContext!);
      final provider = eventRailGamesProvider(
        EventRailGamesProviderKey(
          ownerId: 'fixture-board',
          eventKey: args.eventGamesKey!,
        ),
      );
      final subscription = container.listen<AsyncValue<EventRailGamesState>>(
        provider,
        (_, __) {},
        fireImmediately: true,
      );
      addTearDown(subscription.close);
      await container.read(provider.future);

      await navigateActiveEventGame(
        capturedRef!,
        context: capturedContext!,
        delta: -1,
      );
      await tester.pump();

      var opened =
          container.read(boardTabGameArgsByTabIdProvider)['fixture-board'];
      // The visible rail is Round 3, Round 2, Round 1, then future rounds.
      expect(opened?.gameId, 'round-3-board-40');
      expect(repository.legacyFullTourCalls, 0);
      expect(repository.tourPageCalls, <_PageCall>[
        const _PageCall(id: 'tour-1', limit: 64, offset: 0),
      ]);
      // Initial rail seed + cross-round adjacency hydration each load the
      // lightweight round catalog once. Navigation must not fall back to a
      // full tour fetch.
      expect(repository.roundCatalogCalls, <String>['tour-1', 'tour-1']);
      expect(repository.roundIdsPageCalls, <_RoundIdsPageCall>[
        const _RoundIdsPageCall(ids: <String>['round-2'], limit: 64, offset: 0),
        const _RoundIdsPageCall(ids: <String>['round-3'], limit: 64, offset: 0),
      ]);

      final lastRoundTwo = TournamentGameSummary.fromGame(roundTwo.last);
      final lastRoundTwoKey = BoardTabEventGamesKey(
        tourId: 'tour-1',
        selectedGameId: lastRoundTwo.id,
        selectedRoundId: lastRoundTwo.roundId,
        selectedBoardNumber: lastRoundTwo.boardNumber,
      );
      container.read(boardTabGameArgsByTabIdProvider.notifier).update((tabs) {
        return <String, BoardTabGameArgs>{
          ...tabs,
          'fixture-board': args.copyWith(
            gameId: lastRoundTwo.id,
            gameListSelectedId: lastRoundTwo.id,
            eventGamesKey: lastRoundTwoKey,
          ),
        };
      });

      await navigateActiveEventGame(
        capturedRef!,
        context: capturedContext!,
        delta: 1,
      );
      await tester.pump();

      opened = container.read(boardTabGameArgsByTabIdProvider)['fixture-board'];
      // The next visible heading after Round 2 is Round 1, not future Round 4.
      expect(opened?.gameId, 'round-1-board-1');
      expect(repository.tourPageCalls, hasLength(1));
      // Seed load + one catalog refresh per cross-round adjacency hydrate.
      expect(repository.roundCatalogCalls, <String>[
        'tour-1',
        'tour-1',
        'tour-1',
      ]);
      expect(
        repository.roundIdsPageCalls.last,
        const _RoundIdsPageCall(ids: <String>['round-1'], limit: 64, offset: 0),
      );
    },
  );

  group('eventRailGamesProvider', () {
    test('loads one bounded metadata seed around the selected board', () async {
      final repository = _FakeGameRepository(
        firstTourPage: List<Games>.generate(
          kEventRailGamesPageSize,
          (index) => _game(
            id: 'tour-first-$index',
            roundId: 'round-first',
            boardNumber: index + 1,
          ),
          growable: false,
        ),
        selectedRoundPage: List<Games>.generate(kEventRailGamesPageSize, (
          index,
        ) {
          final boardNumber = 118 + index;
          return _game(
            id:
                boardNumber == 150
                    ? 'selected-game'
                    : 'selected-round-$boardNumber',
            roundId: 'selected-round',
            boardNumber: boardNumber,
          );
        }, growable: false),
        totalCount: 128,
      );
      final container = _container(repository);
      addTearDown(container.dispose);

      const key = BoardTabEventGamesKey(
        tourId: ' tour-1 ',
        selectedGameId: 'selected-game',
        selectedRoundId: ' selected-round ',
        selectedBoardNumber: 150,
      );
      final state = await container.read(
        eventRailGamesProvider(_providerKey(key)).future,
      );

      expect(repository.tourPageCalls, const <_PageCall>[
        _PageCall(id: 'tour-1', limit: 64, offset: 0),
      ]);
      expect(repository.roundPageCalls, const <_PageCall>[
        _PageCall(id: 'selected-round', limit: 64, offset: 117),
      ]);
      expect(repository.countCalls, const <String>['tour-1']);
      expect(repository.selectedGameCalls, const <String>['selected-game']);

      final selected = state.games.singleWhere(
        (game) => game.id == 'selected-game',
      );
      expect(selected.roundId, 'selected-round');
      expect(selected.boardNumber, 150);
      expect(
        state.games.where((game) => game.roundId == 'selected-round'),
        hasLength(kEventRailGamesPageSize),
      );
      expect(
        state.games,
        everyElement(
          isA<dynamic>()
              .having((game) => game.hasPgn, 'hasPgn', isFalse)
              .having((game) => game.pgn, 'pgn', isNull),
        ),
      );
      expect(state.nextOffset, kEventRailGamesPageSize);
      expect(state.totalCount, 128);
      expect(state.hasMore, isTrue);
      expect(state.isLoadingMore, isFalse);
    });

    test(
      'centers duplicate sparse board numbers by selected id rank',
      () async {
        final roundGames = <Games>[
          for (var index = 0; index < 90; index++)
            _game(
              id: 'sparse-${index.toString().padLeft(3, '0')}',
              roundId: 'selected-round',
              boardNumber: (index + 1) * 10,
            ),
          _game(
            id: 'duplicate-a',
            roundId: 'selected-round',
            boardNumber: 1000,
          ),
          _game(
            id: 'duplicate-b',
            roundId: 'selected-round',
            boardNumber: 1000,
          ),
          _game(
            id: 'duplicate-c',
            roundId: 'selected-round',
            boardNumber: 1000,
          ),
          for (var index = 0; index < 20; index++)
            _game(
              id: 'tail-${index.toString().padLeft(3, '0')}',
              roundId: 'selected-round',
              boardNumber: 1010 + index * 10,
            ),
        ]..sort(_compareFakeEventRailRows);
        final selectedIndex = roundGames.indexWhere(
          (game) => game.id == 'duplicate-b',
        );
        final expectedOffset = selectedIndex - kEventRailGamesPageSize ~/ 2;
        final selectedWindow = roundGames.sublist(
          expectedOffset,
          math.min(expectedOffset + kEventRailGamesPageSize, roundGames.length),
        );
        final repository = _FakeGameRepository(
          firstTourPage: const <Games>[],
          selectedRoundPage: selectedWindow,
          selectedGame: roundGames[selectedIndex],
          totalCount: roundGames.length,
          roundPagesByOffset: <int, List<Games>>{
            expectedOffset: selectedWindow,
          },
          allRoundGames: roundGames,
        );
        final container = _container(repository);
        addTearDown(container.dispose);

        const key = BoardTabEventGamesKey(
          tourId: 'tour-1',
          selectedGameId: 'duplicate-b',
          selectedRoundId: 'selected-round',
          selectedBoardNumber: 1000,
        );
        final provider = eventRailGamesProvider(_providerKey(key));
        final state = await container.read(provider.future);

        expect(selectedIndex, greaterThan(kEventRailGamesPageSize));
        expect(repository.selectedOffsetCalls, const <_SelectedOffsetCall>[
          _SelectedOffsetCall(
            roundId: 'selected-round',
            selectedGameId: 'duplicate-b',
            selectedBoardNumber: 1000,
          ),
        ]);
        expect(repository.roundPageCalls, <_PageCall>[
          _PageCall(
            id: 'selected-round',
            limit: kEventRailGamesPageSize,
            offset: expectedOffset,
          ),
        ]);
        expect(
          state.games.map((game) => game.id),
          containsAll(<String>['duplicate-a', 'duplicate-b', 'duplicate-c']),
        );
        expect(
          await container.read(provider.notifier).ensureNavigationAdjacency(-1),
          isTrue,
        );
        expect(
          await container.read(provider.notifier).ensureNavigationAdjacency(1),
          isTrue,
        );
      },
    );

    test('centers null board numbers by selected id rank', () async {
      final roundGames = <Games>[
        for (var index = 0; index < 100; index++)
          _game(
            id: 'numbered-${index.toString().padLeft(3, '0')}',
            roundId: 'selected-round',
            boardNumber: (index + 1) * 5,
          ),
        for (var index = 0; index < 10; index++)
          _game(
            id: 'null-${index.toString().padLeft(3, '0')}',
            roundId: 'selected-round',
            boardNumber: null,
          ),
      ]..sort(_compareFakeEventRailRows);
      final selectedIndex = roundGames.indexWhere(
        (game) => game.id == 'null-005',
      );
      final expectedOffset = selectedIndex - kEventRailGamesPageSize ~/ 2;
      final selectedWindow = roundGames.sublist(
        expectedOffset,
        math.min(expectedOffset + kEventRailGamesPageSize, roundGames.length),
      );
      final repository = _FakeGameRepository(
        firstTourPage: const <Games>[],
        selectedRoundPage: selectedWindow,
        selectedGame: roundGames[selectedIndex],
        totalCount: roundGames.length,
        roundPagesByOffset: <int, List<Games>>{expectedOffset: selectedWindow},
        allRoundGames: roundGames,
      );
      final container = _container(repository);
      addTearDown(container.dispose);

      const key = BoardTabEventGamesKey(
        tourId: 'tour-1',
        selectedGameId: 'null-005',
        selectedRoundId: 'selected-round',
      );
      final provider = eventRailGamesProvider(_providerKey(key));
      final state = await container.read(provider.future);

      expect(selectedIndex, greaterThan(kEventRailGamesPageSize));
      expect(repository.selectedOffsetCalls, const <_SelectedOffsetCall>[
        _SelectedOffsetCall(
          roundId: 'selected-round',
          selectedGameId: 'null-005',
          selectedBoardNumber: null,
        ),
      ]);
      expect(repository.roundPageCalls, <_PageCall>[
        _PageCall(
          id: 'selected-round',
          limit: kEventRailGamesPageSize,
          offset: expectedOffset,
        ),
      ]);
      expect(
        state.games.map((game) => game.id),
        containsAll(<String>['null-004', 'null-005', 'null-006']),
      );
      expect(
        await container.read(provider.notifier).ensureNavigationAdjacency(-1),
        isTrue,
      );
      expect(
        await container.read(provider.notifier).ensureNavigationAdjacency(1),
        isTrue,
      );
    });

    test(
      'one-round stage hydrates its own missing same-round neighbor',
      () async {
        final roundGames = List<Games>.generate(
          kEventRailGamesPageSize + 1,
          (index) => _game(
            id: 'round-game-${(index + 1).toString().padLeft(3, '0')}',
            roundId: 'round-1',
            boardNumber: index + 1,
          ),
          growable: false,
        );
        final selected = roundGames[kEventRailGamesPageSize - 1];
        final centeredOffset =
            kEventRailGamesPageSize - 1 - kEventRailGamesPageSize ~/ 2;
        final staleWindow = roundGames.take(kEventRailGamesPageSize).toList();
        final repository = _FakeGameRepository(
          firstTourPage: staleWindow,
          selectedRoundPage: staleWindow,
          selectedGame: selected,
          totalCount: roundGames.length,
          roundPagesByOffset: <int, List<Games>>{centeredOffset: staleWindow},
          allRoundGames: roundGames,
          roundCatalog: <EventRailRoundMetadata>[
            EventRailRoundMetadata(
              id: 'round-1',
              name: 'Round 1',
              startsAt: DateTime.utc(2026, 7, 18),
              createdAt: DateTime.utc(2026, 7, 18),
            ),
          ],
        );
        final container = _container(repository);
        addTearDown(container.dispose);

        final key = BoardTabEventGamesKey(
          tourId: 'tour-1',
          selectedGameId: selected.id,
          selectedRoundId: 'round-1',
          selectedBoardNumber: selected.boardNr,
        );
        final provider = eventRailGamesProvider(_providerKey(key));
        await container.read(provider.future);

        expect(
          container.read(provider).requireValue.games.map((game) => game.id),
          isNot(contains(roundGames.last.id)),
        );
        expect(
          await container.read(provider.notifier).ensureNavigationAdjacency(1),
          isTrue,
        );
        expect(repository.roundIdsPageCalls, const <_RoundIdsPageCall>[
          _RoundIdsPageCall(ids: <String>['round-1'], limit: 64, offset: 1),
        ]);
        expect(
          container.read(provider).requireValue.games.map((game) => game.id),
          contains(roundGames.last.id),
        );
      },
    );

    test(
      'publishes no partial initial state in any request completion order',
      () async {
        final tourPage = Completer<List<Games>>();
        final roundPage = Completer<List<Games>>();
        final selectedGame = Completer<Games>();
        final count = Completer<int>();
        final repository = _FakeGameRepository(
          firstTourPage: const <Games>[],
          selectedRoundPage: const <Games>[],
          totalCount: 0,
          initialTourFuture: tourPage.future,
          initialRoundFuture: roundPage.future,
          selectedGameFuture: selectedGame.future,
          countFuture: count.future,
        );
        final container = _container(repository);
        addTearDown(container.dispose);

        const key = BoardTabEventGamesKey(
          tourId: 'tour-1',
          selectedGameId: 'selected-game',
          selectedRoundId: 'selected-round',
          selectedBoardNumber: 7,
        );
        final provider = eventRailGamesProvider(_providerKey(key));
        final publishedLengths = <int>[];
        final subscription = container.listen<AsyncValue<EventRailGamesState>>(
          provider,
          (_, next) {
            final value = next.valueOrNull;
            if (value != null) publishedLengths.add(value.games.length);
          },
          fireImmediately: true,
        );
        addTearDown(subscription.close);
        final initial = container.read(provider.future);
        await Future<void>.delayed(Duration.zero);

        expect(repository.tourPageCalls, hasLength(1));
        expect(repository.roundPageCalls, hasLength(1));
        expect(repository.selectedGameCalls, <String>['selected-game']);
        expect(repository.countCalls, <String>['tour-1']);
        expect(container.read(provider).isLoading, isTrue);
        expect(publishedLengths, isEmpty);

        count.complete(3);
        await container.pump();
        expect(container.read(provider).isLoading, isTrue);
        expect(publishedLengths, isEmpty);

        selectedGame.complete(
          _game(id: 'selected-game', roundId: 'selected-round', boardNumber: 7),
        );
        await container.pump();
        expect(container.read(provider).isLoading, isTrue);
        expect(publishedLengths, isEmpty);

        tourPage.complete(<Games>[
          _game(id: 'tour-game', roundId: 'round-1', boardNumber: 1),
        ]);
        await container.pump();
        expect(container.read(provider).isLoading, isTrue);
        expect(publishedLengths, isEmpty);

        roundPage.complete(<Games>[
          _game(id: 'round-game', roundId: 'selected-round', boardNumber: 8),
        ]);
        final state = await initial;

        expect(state.games.map((game) => game.id), <String>[
          'selected-game',
          'round-game',
          'tour-game',
        ]);
        expect(state.totalCount, 3);
        expect(publishedLengths, <int>[3]);
      },
    );

    test(
      'keeps an exact sparse selected row outside the board-number window',
      () async {
        final selected = _game(
          id: 'selected-sparse-game',
          roundId: 'selected-round',
          boardNumber: null,
        );
        final repository = _FakeGameRepository(
          firstTourPage: List<Games>.generate(
            kEventRailGamesPageSize,
            (index) => _game(
              id: 'tour-first-$index',
              roundId: 'round-first',
              boardNumber: index + 1,
            ),
            growable: false,
          ),
          selectedRoundPage: List<Games>.generate(
            kEventRailGamesPageSize,
            (index) => _game(
              id: 'sparse-round-$index',
              roundId: 'selected-round',
              boardNumber: index.isEven ? null : 1,
            ),
            growable: false,
          ),
          selectedGame: selected,
          totalCount: 130,
        );
        final container = _container(repository);
        addTearDown(container.dispose);

        const key = BoardTabEventGamesKey(
          tourId: 'tour-1',
          selectedGameId: 'selected-sparse-game',
          selectedRoundId: 'selected-round',
        );
        final state = await container.read(
          eventRailGamesProvider(_providerKey(key)).future,
        );

        expect(repository.selectedGameCalls, <String>['selected-sparse-game']);
        expect(
          state.games.where((game) => game.id == 'selected-sparse-game'),
          hasLength(1),
        );
        expect(
          state.games
              .singleWhere((game) => game.id == 'selected-sparse-game')
              .boardNumber,
          isNull,
        );
      },
    );

    test(
      'coalesces concurrent continuation and publishes the complete page once',
      () async {
        final continuationCompleter = Completer<List<Games>>();
        final firstTourPage = List<Games>.generate(
          kEventRailGamesPageSize,
          (index) => _game(
            id: 'tour-first-$index',
            roundId: 'round-first',
            boardNumber: index + 1,
          ),
          growable: false,
        );
        final selectedRoundPage = List<Games>.generate(
          kEventRailGamesPageSize,
          (index) {
            final boardNumber = 118 + index;
            return _game(
              id:
                  boardNumber == 150
                      ? 'selected-game'
                      : 'selected-round-$boardNumber',
              roundId: 'selected-round',
              boardNumber: boardNumber,
            );
          },
          growable: false,
        );
        final repository = _FakeGameRepository(
          firstTourPage: firstTourPage,
          selectedRoundPage: selectedRoundPage,
          totalCount: 128,
          continuationFuture: continuationCompleter.future,
        );
        final container = _container(repository);
        addTearDown(container.dispose);

        const key = BoardTabEventGamesKey(
          tourId: ' tour-1 ',
          selectedGameId: 'selected-game',
          selectedRoundId: 'selected-round',
          selectedBoardNumber: 150,
        );
        final provider = eventRailGamesProvider(_providerKey(key));
        final subscription = container.listen<AsyncValue<EventRailGamesState>>(
          provider,
          (_, __) {},
          fireImmediately: true,
        );
        addTearDown(subscription.close);

        final initial = await container.read(provider.future);
        final publishedGameIds = <List<String>>[];
        final stateSubscription = container
            .listen<AsyncValue<EventRailGamesState>>(provider, (_, next) {
              final value = next.valueOrNull;
              if (value != null) {
                publishedGameIds.add(
                  value.games.map((game) => game.id).toList(growable: false),
                );
              }
            }, fireImmediately: true);
        addTearDown(stateSubscription.close);

        final notifier = container.read(provider.notifier);
        final firstLoadMore = notifier.loadMore();
        final duplicateLoadMore = notifier.loadMore();

        expect(repository.tourPageCalls, const <_PageCall>[
          _PageCall(id: 'tour-1', limit: 64, offset: 0),
          _PageCall(id: 'tour-1', limit: 64, offset: 64),
        ]);
        final pending = container.read(provider).requireValue;
        expect(pending.isLoadingMore, isTrue);
        expect(pending.games, same(initial.games));
        expect(
          pending.games.map((game) => game.id),
          initial.games.map((game) => game.id),
        );
        expect(publishedGameIds.map((ids) => ids.length), <int>[
          initial.games.length,
          initial.games.length,
        ]);

        continuationCompleter.complete(<Games>[
          _game(
            id: 'selected-game',
            roundId: 'selected-round',
            boardNumber: 150,
          ),
          ...List<Games>.generate(
            kEventRailGamesPageSize - 1,
            (index) => _game(
              id: 'tour-second-$index',
              roundId: 'round-second',
              boardNumber: index + 1,
            ),
            growable: false,
          ),
        ]);
        final loadResults = await Future.wait(<Future<bool>>[
          firstLoadMore,
          duplicateLoadMore,
        ]);

        final completed = container.read(provider).requireValue;
        expect(loadResults, <bool>[true, true]);
        final completedIds = completed.games.map((game) => game.id).toList();
        expect(completed.isLoadingMore, isFalse);
        expect(completed.nextOffset, 128);
        expect(completed.totalCount, 128);
        expect(completed.hasMore, isFalse);
        expect(completedIds, hasLength(initial.games.length + 63));
        expect(completedIds.toSet(), hasLength(completedIds.length));
        expect(completedIds.where((id) => id == 'selected-game'), hasLength(1));
        expect(
          completedIds,
          containsAll(
            List<String>.generate(
              kEventRailGamesPageSize - 1,
              (index) => 'tour-second-$index',
            ),
          ),
        );
        expect(publishedGameIds.map((ids) => ids.length), <int>[
          initial.games.length,
          initial.games.length,
          initial.games.length + 63,
        ]);
      },
    );

    test('traverses 1,092 rows without omissions or duplicate ids', () async {
      final allGames = List<Games>.generate(
        1092,
        (index) => _game(
          id: 'huge-$index',
          roundId: 'round-${index ~/ 100}',
          boardNumber: index + 1,
        ),
      );
      final pagesByOffset = <int, List<Games>>{
        for (
          var offset = kEventRailGamesPageSize;
          offset < allGames.length;
          offset += kEventRailGamesPageSize
        )
          offset: allGames.sublist(
            offset,
            math.min(offset + kEventRailGamesPageSize, allGames.length),
          ),
      };
      final repository = _FakeGameRepository(
        firstTourPage: allGames.take(kEventRailGamesPageSize).toList(),
        selectedRoundPage: const <Games>[],
        totalCount: allGames.length,
        tourPagesByOffset: pagesByOffset,
      );
      final container = _container(repository);
      addTearDown(container.dispose);

      const key = BoardTabEventGamesKey(tourId: 'tour-1');
      final provider = eventRailGamesProvider(_providerKey(key));
      final subscription = container.listen<AsyncValue<EventRailGamesState>>(
        provider,
        (_, __) {},
        fireImmediately: true,
      );
      addTearDown(subscription.close);
      await container.read(provider.future);
      final notifier = container.read(provider.notifier);
      while (container.read(provider).requireValue.hasMore) {
        expect(await notifier.loadMore(), isTrue);
      }

      final loaded = container.read(provider).requireValue.games;
      final ids = loaded.map((game) => game.id).toList(growable: false);
      expect(ids, hasLength(1092));
      expect(ids.toSet(), hasLength(1092));
      expect(ids.toSet(), allGames.map((game) => game.id).toSet());
    });

    test('keeps the complete page and reports a failed continuation', () async {
      final continuationCompleter = Completer<List<Games>>();
      final firstTourPage = List<Games>.generate(
        kEventRailGamesPageSize,
        (index) => _game(
          id: 'tour-first-$index',
          roundId: 'round-first',
          boardNumber: index + 1,
        ),
        growable: false,
      );
      final repository = _FakeGameRepository(
        firstTourPage: firstTourPage,
        selectedRoundPage: const <Games>[],
        totalCount: 128,
        continuationFuture: continuationCompleter.future,
      );
      final container = _container(repository);
      addTearDown(container.dispose);

      const key = BoardTabEventGamesKey(tourId: 'tour-1');
      final provider = eventRailGamesProvider(_providerKey(key));
      final subscription = container.listen<AsyncValue<EventRailGamesState>>(
        provider,
        (_, __) {},
        fireImmediately: true,
      );
      addTearDown(subscription.close);

      final initial = await container.read(provider.future);
      final load = container.read(provider.notifier).loadMore();
      continuationCompleter.completeError(StateError('page unavailable'));

      expect(await load, isFalse);
      final failed = container.read(provider).requireValue;
      expect(failed.games, same(initial.games));
      expect(failed.nextOffset, initial.nextOffset);
      expect(failed.hasMore, isTrue);
      expect(failed.isLoadingMore, isFalse);
      expect(failed.loadMoreError, contains('page unavailable'));
    });

    for (final repeats in [true, false]) {
      test(
        repeats
            ? 'a round that repeats a pairing is read whole on refresh'
            : 'a round without repeated pairings keeps its 64-row window',
        () async {
          // Eighty boards; with [repeats] boards 41-80 replay boards 1-40's
          // pairings with colours reversed (match play), else all differ.
          final roundGames = <Games>[
            for (var board = 1; board <= 80; board++)
              _pairGame(
                id: 'scc-$board',
                boardNumber: board,
                white:
                    board <= 40 || !repeats
                        ? 'Seed $board'
                        : 'Challenger ${board - 40}',
                black:
                    board <= 40 || !repeats
                        ? 'Challenger $board'
                        : 'Seed ${board - 40}',
              ),
          ];
          final repository = _FakeGameRepository(
            firstTourPage: roundGames.take(64).toList(),
            selectedRoundPage: roundGames.take(64).toList(),
            selectedGame: roundGames.first,
            totalCount: roundGames.length,
            allRoundGames: roundGames,
          );
          final container = _container(repository);
          addTearDown(container.dispose);
          const key = BoardTabEventGamesKey(
            tourId: 'tour-1',
            selectedGameId: 'scc-1',
            selectedRoundId: 'scc-r16',
            selectedBoardNumber: 1,
          );
          final provider = eventRailGamesProvider(_providerKey(key));
          final subscription = container.listen(provider, (_, __) {});
          addTearDown(subscription.close);
          await container.read(provider.future);
          expect(
            repository.roundPageCalls.last,
            const _PageCall(id: 'scc-r16', limit: 64, offset: 0),
          );

          await container.read(provider.notifier).refreshLoadedMetadata();
          expect(
            repository.roundPageCalls.last,
            repeats
                ? const _PageCall(
                  id: 'scc-r16',
                  limit: kEventRailMatchPlayRoundLimit,
                  offset: 0,
                )
                : const _PageCall(id: 'scc-r16', limit: 64, offset: 0),
          );
        },
      );
    }

    test(
      'refresh publishes new headings without game changes and survives catalog errors',
      () async {
        const firstRound = EventRailRoundMetadata(
          id: 'round-1',
          name: 'Round 1',
          startsAt: null,
          createdAt: null,
        );
        const nextRound = EventRailRoundMetadata(
          id: 'round-2',
          name: 'Round 2',
          startsAt: null,
          createdAt: null,
        );
        final game = _game(id: 'game-1', roundId: 'round-1', boardNumber: 1);
        final repository = _FakeGameRepository(
          firstTourPage: <Games>[game],
          selectedRoundPage: <Games>[game],
          selectedGame: game,
          totalCount: 1,
          roundCatalog: <EventRailRoundMetadata>[firstRound],
        );
        final container = _container(repository);
        addTearDown(container.dispose);
        const key = BoardTabEventGamesKey(
          tourId: 'tour-1',
          selectedGameId: 'game-1',
          selectedRoundId: 'round-1',
          selectedBoardNumber: 1,
        );
        final provider = eventRailGamesProvider(_providerKey(key));
        final subscription = container.listen(provider, (_, __) {});
        addTearDown(subscription.close);
        final initial = await container.read(provider.future);
        repository.roundCatalog = <EventRailRoundMetadata>[
          firstRound,
          nextRound,
        ];
        expect(
          await container.read(provider.notifier).refreshLoadedMetadata(),
          isTrue,
        );
        final refreshed = container.read(provider).requireValue;
        expect(refreshed.roundCatalog.map((round) => round.id), <String>[
          'round-1',
          'round-2',
        ]);
        expect(
          refreshed.games.map((game) => game.id),
          initial.games.map((game) => game.id),
        );
        repository.roundCatalogError = StateError('catalog unavailable');
        expect(
          await container.read(provider.notifier).refreshLoadedMetadata(),
          isTrue,
        );
        expect(
          container.read(provider).requireValue.roundCatalog,
          same(refreshed.roundCatalog),
        );
      },
    );

    test('bounded safety refresh discovers set changes atomically', () async {
      final firstTourPage = List<Games>.generate(
        kEventRailGamesPageSize,
        (index) => _game(
          id: 'tour-first-$index',
          roundId: 'round-first',
          boardNumber: index + 1,
        ),
        growable: false,
      );
      final repository = _FakeGameRepository(
        firstTourPage: firstTourPage,
        selectedRoundPage: const <Games>[],
        totalCount: kEventRailGamesPageSize,
      );
      final container = _container(repository);
      addTearDown(container.dispose);

      const key = BoardTabEventGamesKey(tourId: 'tour-1');
      final provider = eventRailGamesProvider(_providerKey(key));
      final subscription = container.listen<AsyncValue<EventRailGamesState>>(
        provider,
        (_, __) {},
        fireImmediately: true,
      );
      addTearDown(subscription.close);

      final initial = await container.read(provider.future);
      expect(initial.hasMore, isFalse);

      repository
        ..firstTourPage = <Games>[
          _game(id: 'new-game', roundId: 'new-round', boardNumber: 1),
          ...firstTourPage.take(kEventRailGamesPageSize - 1),
        ]
        ..totalCount = kEventRailGamesPageSize + 1;
      final publishedIds = <List<String>>[];
      final stateSubscription = container
          .listen<AsyncValue<EventRailGamesState>>(provider, (_, next) {
            final value = next.valueOrNull;
            if (value != null) {
              publishedIds.add(
                value.games.map((game) => game.id).toList(growable: false),
              );
            }
          });
      addTearDown(stateSubscription.close);

      expect(
        await container.read(provider.notifier).refreshLoadedMetadata(),
        isTrue,
      );

      final refreshed = container.read(provider).requireValue;
      expect(refreshed.games.first.id, 'new-game');
      expect(refreshed.games, hasLength(kEventRailGamesPageSize + 1));
      expect(
        refreshed.games.map((game) => game.id),
        contains('tour-first-${kEventRailGamesPageSize - 1}'),
      );
      expect(refreshed.nextOffset, kEventRailGamesPageSize);
      expect(refreshed.totalCount, kEventRailGamesPageSize + 1);
      expect(refreshed.hasMore, isTrue);
      expect(publishedIds, hasLength(1));
      expect(publishedIds.single.first, 'new-game');
      expect(
        await container.read(provider.notifier).refreshLoadedMetadata(),
        isTrue,
      );
      expect(publishedIds, hasLength(1));
      expect(repository.tourPageCalls, const <_PageCall>[
        _PageCall(id: 'tour-1', limit: 64, offset: 0),
        _PageCall(id: 'tour-1', limit: 64, offset: 0),
        _PageCall(id: 'tour-1', limit: 64, offset: 0),
      ]);
    });

    test(
      'safety refresh follows the newest numeric round as boards arrive',
      () async {
        final roundEightGames = List<Games>.generate(
          kEventRailGamesPageSize,
          (index) => _game(
            id: 'round-8-board-${index + 1}',
            roundId: 'round-8',
            boardNumber: index + 1,
          ),
          growable: false,
        );
        final roundEight = roundEightGames.first;
        final roundNineGames = List<Games>.generate(
          70,
          (index) => _game(
            id: 'round-9-board-${index + 1}',
            roundId: 'round-9',
            boardNumber: index + 1,
          ),
          growable: false,
        );
        final roundNine = roundNineGames.first;
        final repository = _FakeGameRepository(
          firstTourPage: roundEightGames,
          selectedRoundPage: roundEightGames,
          selectedGame: roundEight,
          totalCount: kEventRailGamesPageSize,
          allRoundGames: roundEightGames,
          roundCatalog: <EventRailRoundMetadata>[
            EventRailRoundMetadata(
              id: 'round-8',
              name: 'Round 8',
              startsAt: DateTime.utc(2026, 9, 3, 12),
              createdAt: DateTime.utc(2026, 9, 3, 12),
            ),
          ],
        );
        final container = _container(repository);
        addTearDown(container.dispose);

        const key = BoardTabEventGamesKey(
          tourId: 'tour-1',
          selectedGameId: 'round-8-board-1',
          selectedRoundId: 'round-8',
          selectedBoardNumber: 1,
        );
        final provider = eventRailGamesProvider(_providerKey(key));
        final subscription = container.listen<AsyncValue<EventRailGamesState>>(
          provider,
          (_, __) {},
          fireImmediately: true,
        );
        addTearDown(subscription.close);

        final initial = await container.read(provider.future);
        expect(
          initial.games.map((game) => game.id),
          isNot(contains(roundNine.id)),
        );

        repository.roundCatalog = <EventRailRoundMetadata>[
          ...repository.roundCatalog,
          for (var round = 9; round <= 11; round++)
            EventRailRoundMetadata(
              id: 'round-$round',
              name: 'Round $round',
              startsAt: DateTime.utc(2026, 9, 3, 20 - round),
              createdAt: DateTime.utc(2026, 9, 3, 20 - round),
            ),
        ];
        repository
          ..allRoundGames = <Games>[...roundEightGames, roundNine]
          ..totalCount = kEventRailGamesPageSize + 1;

        expect(
          await container.read(provider.notifier).refreshLoadedMetadata(),
          isTrue,
        );

        final refreshed = container.read(provider).requireValue;
        expect(refreshed.games.map((game) => game.id), contains(roundNine.id));
        expect(refreshed.roundCatalog, hasLength(4));
        expect(repository.roundCatalogCalls, <String>['tour-1', 'tour-1']);
        expect(
          repository.roundIdsPageCalls,
          contains(
            const _RoundIdsPageCall(
              ids: <String>['round-9'],
              limit: kEventRailGamesPageSize,
              offset: 0,
            ),
          ),
        );

        repository
          ..allRoundGames = <Games>[
            ...roundEightGames,
            ...roundNineGames.take(20),
          ]
          ..totalCount = kEventRailGamesPageSize + 20;
        expect(
          await container.read(provider.notifier).refreshLoadedMetadata(),
          isTrue,
        );
        expect(
          container
              .read(provider)
              .requireValue
              .games
              .where((game) => game.roundId == 'round-9'),
          hasLength(20),
        );

        repository
          ..allRoundGames = <Games>[...roundEightGames, ...roundNineGames]
          ..totalCount = kEventRailGamesPageSize + roundNineGames.length;
        expect(
          await container.read(provider.notifier).refreshLoadedMetadata(),
          isTrue,
        );
        expect(
          container
              .read(provider)
              .requireValue
              .games
              .where((game) => game.roundId == 'round-9'),
          hasLength(kEventRailGamesPageSize),
        );

        expect(
          await container.read(provider.notifier).refreshLoadedMetadata(),
          isTrue,
        );
        expect(
          container
              .read(provider)
              .requireValue
              .games
              .where((game) => game.roundId == 'round-9'),
          hasLength(roundNineGames.length),
        );
        expect(repository.roundIdsPageCalls, <_RoundIdsPageCall>[
          const _RoundIdsPageCall(
            ids: <String>['round-9'],
            limit: kEventRailGamesPageSize,
            offset: 0,
          ),
          const _RoundIdsPageCall(
            ids: <String>['round-9'],
            limit: kEventRailGamesPageSize,
            offset: 0,
          ),
          const _RoundIdsPageCall(
            ids: <String>['round-9'],
            limit: kEventRailGamesPageSize,
            offset: 0,
          ),
          const _RoundIdsPageCall(
            ids: <String>['round-9'],
            limit: kEventRailGamesPageSize,
            offset: kEventRailGamesPageSize,
          ),
        ]);
      },
    );

    test('clock-only metadata refresh publishes the trusted pair', () async {
      final initialMoveTime = DateTime.utc(2026, 8, 12, 12);
      final repository = _FakeGameRepository(
        firstTourPage: <Games>[
          _game(
            id: 'clock-game',
            roundId: 'round-12',
            boardNumber: 2,
            lastMoveTime: initialMoveTime,
            lastClockWhite: 1600,
            lastClockBlack: 2100,
          ),
        ],
        selectedRoundPage: const <Games>[],
        totalCount: 1,
      );
      final container = _container(repository);
      addTearDown(container.dispose);
      const key = BoardTabEventGamesKey(tourId: 'tour-1');
      final provider = eventRailGamesProvider(_providerKey(key));
      final subscription = container.listen<AsyncValue<EventRailGamesState>>(
        provider,
        (_, __) {},
        fireImmediately: true,
      );
      addTearDown(subscription.close);

      final initial = await container.read(provider.future);
      expect(initial.games.single.whiteClockSeconds, 1600);
      expect(initial.games.single.blackClockSeconds, 2100);

      repository.firstTourPage = <Games>[
        _game(
          id: 'clock-game',
          roundId: 'round-12',
          boardNumber: 2,
          lastMoveTime: initialMoveTime,
          lastClockWhite: 1570,
          lastClockBlack: 2066,
        ),
      ];

      expect(
        await container.read(provider.notifier).refreshLoadedMetadata(),
        isTrue,
      );
      final refreshed = container.read(provider).requireValue.games.single;
      expect(refreshed.whiteClockSeconds, 1570);
      expect(refreshed.blackClockSeconds, 2066);
    });

    test('metadata refresh cannot regress a known terminal result', () async {
      final repository = _FakeGameRepository(
        firstTourPage: <Games>[
          _game(
            id: 'finished-game',
            roundId: 'round-1',
            boardNumber: 1,
            status: '1-0',
          ),
        ],
        selectedRoundPage: const <Games>[],
        totalCount: 1,
      );
      final container = _container(repository);
      addTearDown(container.dispose);
      const key = BoardTabEventGamesKey(tourId: 'tour-1');
      final provider = eventRailGamesProvider(_providerKey(key));
      final subscription = container.listen<AsyncValue<EventRailGamesState>>(
        provider,
        (_, __) {},
        fireImmediately: true,
      );
      addTearDown(subscription.close);

      await container.read(provider.future);
      repository.firstTourPage = <Games>[
        _game(
          id: 'finished-game',
          roundId: 'round-1',
          boardNumber: 1,
          status: 'future-server-value',
        ),
      ];
      expect(
        await container.read(provider.notifier).refreshLoadedMetadata(),
        isTrue,
      );

      expect(
        container.read(provider).requireValue.games.single.status,
        GameStatus.whiteWins,
      );
    });

    test(
      'safety refresh stays bounded after pagination and keeps later pages',
      () async {
        final firstTourPage = List<Games>.generate(
          kEventRailGamesPageSize,
          (index) => _game(
            id: 'tour-first-$index',
            roundId: 'round-first',
            boardNumber: index + 1,
          ),
          growable: false,
        );
        final secondTourPage = List<Games>.generate(
          kEventRailGamesPageSize,
          (index) => _game(
            id: 'tour-second-$index',
            roundId: 'round-second',
            boardNumber: index + 1,
          ),
          growable: false,
        );
        final repository = _FakeGameRepository(
          firstTourPage: firstTourPage,
          selectedRoundPage: <Games>[
            _game(
              id: 'selected-game',
              roundId: 'selected-round',
              boardNumber: 150,
            ),
          ],
          totalCount: kEventRailGamesPageSize * 3,
          continuationFuture: Future<List<Games>>.value(secondTourPage),
        );
        final container = _container(repository);
        addTearDown(container.dispose);

        const key = BoardTabEventGamesKey(
          tourId: 'tour-1',
          selectedRoundId: 'selected-round',
          selectedBoardNumber: 150,
        );
        final provider = eventRailGamesProvider(_providerKey(key));
        final subscription = container.listen<AsyncValue<EventRailGamesState>>(
          provider,
          (_, __) {},
          fireImmediately: true,
        );
        addTearDown(subscription.close);

        await container.read(provider.future);
        expect(await container.read(provider.notifier).loadMore(), isTrue);
        final paginated = container.read(provider).requireValue;
        expect(paginated.nextOffset, kEventRailGamesPageSize * 2);
        expect(
          paginated.games.map((game) => game.id),
          contains('tour-second-0'),
        );

        repository
          ..tourPageCalls.clear()
          ..roundPageCalls.clear()
          ..countCalls.clear();

        expect(
          await container.read(provider.notifier).refreshLoadedMetadata(),
          isTrue,
        );

        final refreshed = container.read(provider).requireValue;
        expect(repository.tourPageCalls, const <_PageCall>[
          _PageCall(id: 'tour-1', limit: 64, offset: 0),
          _PageCall(id: 'tour-1', limit: 64, offset: 64),
        ]);
        expect(repository.roundPageCalls, const <_PageCall>[
          _PageCall(id: 'selected-round', limit: 64, offset: 117),
        ]);
        expect(repository.countCalls, const <String>['tour-1']);
        expect(refreshed.nextOffset, kEventRailGamesPageSize * 2);
        expect(refreshed.hasMore, isTrue);
        expect(
          refreshed.games.map((game) => game.id),
          contains('tour-second-0'),
        );
      },
    );

    test(
      'count changes reset the cursor before a shifted later page is loaded',
      () async {
        final firstTourPage = List<Games>.generate(
          kEventRailGamesPageSize,
          (index) => _game(
            id: 'tour-first-$index',
            roundId: 'round-first',
            boardNumber: index + 1,
          ),
          growable: false,
        );
        final secondTourPage = List<Games>.generate(
          kEventRailGamesPageSize,
          (index) => _game(
            id: 'tour-second-$index',
            roundId: 'round-second',
            boardNumber: index + 1,
          ),
          growable: false,
        );
        final repository = _FakeGameRepository(
          firstTourPage: firstTourPage,
          selectedRoundPage: const <Games>[],
          totalCount: kEventRailGamesPageSize * 3,
          continuationFuture: Future<List<Games>>.value(secondTourPage),
        );
        final container = _container(repository);
        addTearDown(container.dispose);

        const key = BoardTabEventGamesKey(tourId: 'tour-1');
        final provider = eventRailGamesProvider(_providerKey(key));
        final subscription = container.listen<AsyncValue<EventRailGamesState>>(
          provider,
          (_, __) {},
          fireImmediately: true,
        );
        addTearDown(subscription.close);

        await container.read(provider.future);
        expect(await container.read(provider.notifier).loadMore(), isTrue);
        expect(
          container.read(provider).requireValue.nextOffset,
          kEventRailGamesPageSize * 2,
        );

        repository
          ..totalCount = kEventRailGamesPageSize * 3 + 1
          ..continuationFuture = Future<List<Games>>.value(<Games>[
            _game(
              id: 'new-page-two-game',
              roundId: 'round-second',
              boardNumber: 1,
            ),
            ...secondTourPage.take(kEventRailGamesPageSize - 1),
          ]);

        expect(
          await container.read(provider.notifier).refreshLoadedMetadata(),
          isTrue,
        );
        final reset = container.read(provider).requireValue;
        expect(reset.nextOffset, kEventRailGamesPageSize);
        expect(
          reset.games.map((game) => game.id),
          contains('tour-second-0'),
          reason: 'loaded rows remain represented while the cursor revalidates',
        );
        expect(reset.hasMore, isTrue);

        expect(await container.read(provider.notifier).loadMore(), isTrue);
        final reloaded = container.read(provider).requireValue;
        expect(reloaded.nextOffset, kEventRailGamesPageSize * 2);
        expect(
          reloaded.games.map((game) => game.id),
          contains('new-page-two-game'),
        );
      },
    );

    test(
      'first successful count resets a cursor advanced while count was unknown',
      () async {
        final firstTourPage = List<Games>.generate(
          kEventRailGamesPageSize,
          (index) => _game(
            id: 'tour-first-$index',
            roundId: 'round-first',
            boardNumber: index + 1,
          ),
          growable: false,
        );
        final secondTourPage = List<Games>.generate(
          kEventRailGamesPageSize,
          (index) => _game(
            id: 'tour-second-$index',
            roundId: 'round-second',
            boardNumber: index + 1,
          ),
          growable: false,
        );
        final repository = _FakeGameRepository(
          firstTourPage: firstTourPage,
          selectedRoundPage: const <Games>[],
          totalCount: kEventRailGamesPageSize * 2 + 1,
          continuationFuture: Future<List<Games>>.value(secondTourPage),
        )..countError = StateError('count unavailable');
        final container = _container(repository);
        addTearDown(container.dispose);

        const key = BoardTabEventGamesKey(tourId: 'tour-1');
        final provider = eventRailGamesProvider(_providerKey(key));
        final subscription = container.listen<AsyncValue<EventRailGamesState>>(
          provider,
          (_, __) {},
          fireImmediately: true,
        );
        addTearDown(subscription.close);

        final initial = await container.read(provider.future);
        expect(initial.totalCount, isNull);
        expect(await container.read(provider.notifier).loadMore(), isTrue);
        expect(
          container.read(provider).requireValue.nextOffset,
          kEventRailGamesPageSize * 2,
        );

        repository.countError = null;
        expect(
          await container.read(provider.notifier).refreshLoadedMetadata(),
          isTrue,
        );

        final reset = container.read(provider).requireValue;
        expect(reset.totalCount, kEventRailGamesPageSize * 2 + 1);
        expect(reset.nextOffset, kEventRailGamesPageSize);
        expect(reset.hasMore, isTrue);
      },
    );

    test(
      'same-count later-page replacement resets stale loaded tail rows',
      () async {
        final firstTourPage = List<Games>.generate(
          kEventRailGamesPageSize,
          (index) => _game(
            id: 'tour-first-$index',
            roundId: 'round-first',
            boardNumber: index + 1,
          ),
          growable: false,
        );
        final secondTourPage = List<Games>.generate(
          kEventRailGamesPageSize,
          (index) => _game(
            id: 'tour-second-$index',
            roundId: 'round-second',
            boardNumber: index + 1,
          ),
          growable: false,
        );
        final repository = _FakeGameRepository(
          firstTourPage: firstTourPage,
          selectedRoundPage: const <Games>[],
          totalCount: kEventRailGamesPageSize * 2,
          continuationFuture: Future<List<Games>>.value(secondTourPage),
        );
        final container = _container(repository);
        addTearDown(container.dispose);

        const key = BoardTabEventGamesKey(tourId: 'tour-1');
        final provider = eventRailGamesProvider(_providerKey(key));
        final subscription = container.listen<AsyncValue<EventRailGamesState>>(
          provider,
          (_, __) {},
          fireImmediately: true,
        );
        addTearDown(subscription.close);

        await container.read(provider.future);
        expect(await container.read(provider.notifier).loadMore(), isTrue);
        expect(container.read(provider).requireValue.hasMore, isFalse);

        repository.continuationFuture = Future<List<Games>>.value(<Games>[
          _game(
            id: 'replacement-game',
            roundId: 'round-second',
            boardNumber: 1,
          ),
          ...secondTourPage.take(kEventRailGamesPageSize - 1),
        ]);

        expect(
          await container.read(provider.notifier).refreshLoadedMetadata(),
          isTrue,
        );
        final reset = container.read(provider).requireValue;
        expect(reset.nextOffset, kEventRailGamesPageSize);
        expect(reset.hasMore, isTrue);
        expect(
          reset.games.map((game) => game.id),
          isNot(contains('replacement-game')),
        );
        expect(
          reset.games.map((game) => game.id),
          contains('tour-second-63'),
          reason: 'the old tail stays visible until the full page is replaced',
        );

        expect(await container.read(provider.notifier).loadMore(), isTrue);
        final reloadedIds = container
            .read(provider)
            .requireValue
            .games
            .map((game) => game.id);
        expect(reloadedIds, contains('replacement-game'));
        expect(reloadedIds, contains('tour-second-62'));
        expect(reloadedIds, isNot(contains('tour-second-63')));
      },
    );

    test('failed safety refresh preserves the selected-round window', () async {
      final firstTourPage = List<Games>.generate(
        kEventRailGamesPageSize,
        (index) => _game(
          id: 'tour-first-$index',
          roundId: 'round-first',
          boardNumber: index + 1,
        ),
        growable: false,
      );
      final selectedRoundPage = <Games>[
        _game(id: 'selected-game', roundId: 'selected-round', boardNumber: 150),
      ];
      final repository = _FakeGameRepository(
        firstTourPage: firstTourPage,
        selectedRoundPage: selectedRoundPage,
        totalCount: kEventRailGamesPageSize,
      );
      final container = _container(repository);
      addTearDown(container.dispose);

      const key = BoardTabEventGamesKey(
        tourId: 'tour-1',
        selectedRoundId: 'selected-round',
        selectedBoardNumber: 150,
      );
      final provider = eventRailGamesProvider(_providerKey(key));
      final subscription = container.listen<AsyncValue<EventRailGamesState>>(
        provider,
        (_, __) {},
        fireImmediately: true,
      );
      addTearDown(subscription.close);

      final initial = await container.read(provider.future);
      expect(initial.games.map((game) => game.id), contains('selected-game'));
      repository
        ..roundPageError = StateError('round unavailable')
        ..firstTourPage = <Games>[
          _game(id: 'new-game', roundId: 'new-round', boardNumber: 1),
          ...firstTourPage.take(kEventRailGamesPageSize - 1),
        ];

      expect(
        await container.read(provider.notifier).refreshLoadedMetadata(),
        isFalse,
      );
      expect(container.read(provider).requireValue, same(initial));
    });

    test(
      'does not start the safety timer after initial-load disposal',
      () async {
        final initialCompleter = Completer<List<Games>>();
        final repository = _FakeGameRepository(
          firstTourPage: const <Games>[],
          selectedRoundPage: const <Games>[],
          totalCount: 0,
          initialTourFuture: initialCompleter.future,
        );
        final container = _container(repository);
        addTearDown(container.dispose);

        const key = BoardTabEventGamesKey(tourId: 'tour-1');
        final provider = eventRailGamesProvider(_providerKey(key));
        final subscription = container.listen<AsyncValue<EventRailGamesState>>(
          provider,
          (_, __) {},
          fireImmediately: true,
        );
        final notifier = container.read(provider.notifier);
        final build = container.read(provider.future);

        subscription.close();
        await container.pump();
        initialCompleter.complete(const <Games>[]);
        await build;

        expect(notifier.safetyRefreshScheduled, isFalse);
      },
    );

    test(
      'pauses periodic REST refresh while its Board tab is hidden',
      () async {
        final repository = _FakeGameRepository(
          firstTourPage: <Games>[
            _game(id: 'game-1', roundId: 'round-1', boardNumber: 1),
          ],
          selectedRoundPage: const <Games>[],
          totalCount: 1,
        );
        final container = _container(repository);
        addTearDown(container.dispose);

        const key = BoardTabEventGamesKey(tourId: 'tour-1');
        final provider = eventRailGamesProvider(_providerKey(key));
        final subscription = container.listen<AsyncValue<EventRailGamesState>>(
          provider,
          (_, __) {},
          fireImmediately: true,
        );
        addTearDown(subscription.close);

        final initial = await container.read(provider.future);
        final notifier = container.read(provider.notifier);
        expect(notifier.safetyRefreshScheduled, isTrue);

        final inFlightPage = Completer<List<Games>>();
        repository.initialTourFuture = inFlightPage.future;
        final inFlightRefresh = notifier.refreshLoadedMetadata();
        await Future<void>.delayed(Duration.zero);
        notifier.setForeground(false);
        expect(notifier.safetyRefreshScheduled, isFalse);
        inFlightPage.complete(<Games>[
          _game(id: 'hidden-new-game', roundId: 'round-2', boardNumber: 1),
        ]);
        expect(await inFlightRefresh, isFalse);
        expect(container.read(provider).requireValue, same(initial));
        expect(await notifier.refreshLoadedMetadata(), isFalse);

        repository.initialTourFuture = Future<List<Games>>.value(
          repository.firstTourPage,
        );
        notifier.setForeground(true);
        expect(notifier.safetyRefreshScheduled, isTrue);
      },
    );

    test(
      'app pause stops REST refresh without discarding retained rail rows',
      () async {
        final repository = _FakeGameRepository(
          firstTourPage: <Games>[
            _game(id: 'game-1', roundId: 'round-1', boardNumber: 1),
          ],
          selectedRoundPage: const <Games>[],
          totalCount: 1,
        );
        final container = _container(repository);
        addTearDown(container.dispose);

        const key = BoardTabEventGamesKey(tourId: 'tour-1');
        final provider = eventRailGamesProvider(_providerKey(key));
        final subscription = container.listen<AsyncValue<EventRailGamesState>>(
          provider,
          (_, __) {},
          fireImmediately: true,
        );
        addTearDown(subscription.close);

        final initial = await container.read(provider.future);
        final notifier = container.read(provider.notifier);
        final lifecycle = container.read(
          liveGameStreamingLifecycleProvider.notifier,
        );
        expect(notifier.safetyRefreshScheduled, isTrue);

        lifecycle.didChangeAppLifecycleState(AppLifecycleState.paused);
        await Future<void>.delayed(Duration.zero);

        expect(notifier.safetyRefreshScheduled, isFalse);
        expect(container.read(provider).requireValue, same(initial));
        expect(
          container.read(provider).requireValue.games.map((game) => game.id),
          <String>['game-1'],
        );
        expect(await notifier.refreshLoadedMetadata(), isFalse);

        lifecycle.didChangeAppLifecycleState(AppLifecycleState.resumed);
        await Future<void>.delayed(Duration.zero);

        expect(notifier.safetyRefreshScheduled, isTrue);
        expect(
          container.read(provider).requireValue.games.map((game) => game.id),
          <String>['game-1'],
        );
      },
    );

    test(
      'keeps duplicate Board tabs independent when one tab is hidden',
      () async {
        final repository = _FakeGameRepository(
          firstTourPage: <Games>[
            _game(id: 'game-1', roundId: 'round-1', boardNumber: 1),
          ],
          selectedRoundPage: const <Games>[],
          totalCount: 1,
        );
        final container = _container(repository);
        addTearDown(container.dispose);

        const eventKey = BoardTabEventGamesKey(tourId: 'tour-1');
        final visibleProvider = eventRailGamesProvider(
          _providerKey(eventKey, ownerId: 'visible-tab'),
        );
        final hiddenProvider = eventRailGamesProvider(
          _providerKey(eventKey, ownerId: 'hidden-tab'),
        );
        final visibleSubscription = container
            .listen<AsyncValue<EventRailGamesState>>(
              visibleProvider,
              (_, __) {},
              fireImmediately: true,
            );
        final hiddenSubscription = container
            .listen<AsyncValue<EventRailGamesState>>(
              hiddenProvider,
              (_, __) {},
              fireImmediately: true,
            );
        addTearDown(visibleSubscription.close);
        addTearDown(hiddenSubscription.close);

        await Future.wait([
          container.read(visibleProvider.future),
          container.read(hiddenProvider.future),
        ]);
        final visibleNotifier = container.read(visibleProvider.notifier);
        final hiddenNotifier = container.read(hiddenProvider.notifier);

        hiddenNotifier.setForeground(false);

        expect(visibleNotifier.safetyRefreshScheduled, isTrue);
        expect(hiddenNotifier.safetyRefreshScheduled, isFalse);
        expect(await hiddenNotifier.refreshLoadedMetadata(), isFalse);
      },
    );

    test(
      'discards a pre-hide refresh and publishes the post-resume refresh',
      () async {
        final repository = _FakeGameRepository(
          firstTourPage: <Games>[
            _game(id: 'initial', roundId: 'round-1', boardNumber: 1),
          ],
          selectedRoundPage: const <Games>[],
          totalCount: 1,
        );
        final container = _container(repository);
        addTearDown(container.dispose);

        const key = BoardTabEventGamesKey(tourId: 'tour-1');
        final provider = eventRailGamesProvider(_providerKey(key));
        final subscription = container.listen<AsyncValue<EventRailGamesState>>(
          provider,
          (_, __) {},
          fireImmediately: true,
        );
        addTearDown(subscription.close);
        await container.read(provider.future);
        final notifier = container.read(provider.notifier);

        final hiddenRequest = Completer<List<Games>>();
        repository.initialTourFuture = hiddenRequest.future;
        final staleRefresh = notifier.refreshLoadedMetadata();
        await Future<void>.delayed(Duration.zero);
        notifier.setForeground(false);

        final resumedRequest = Completer<List<Games>>();
        repository.initialTourFuture = resumedRequest.future;
        notifier.setForeground(true);
        hiddenRequest.complete(<Games>[
          _game(id: 'hidden-stale', roundId: 'round-1', boardNumber: 1),
        ]);
        expect(await staleRefresh, isFalse);
        expect(
          container.read(provider).requireValue.games.map((game) => game.id),
          isNot(contains('hidden-stale')),
        );

        resumedRequest.complete(<Games>[
          _game(id: 'resumed-fresh', roundId: 'round-1', boardNumber: 1),
        ]);
        for (var attempt = 0; attempt < 10; attempt++) {
          await container.pump();
          await Future<void>.delayed(Duration.zero);
          if (container.read(provider).requireValue.games.first.id ==
              'resumed-fresh') {
            break;
          }
        }
        expect(
          container.read(provider).requireValue.games.first.id,
          'resumed-fresh',
        );
      },
    );

    test(
      'recovers a failed initial canonical page without losing the seed',
      () async {
        final firstPage = <Games>[
          _game(id: 'recovered', roundId: 'round-1', boardNumber: 1),
        ];
        final repository = _FakeGameRepository(
          firstTourPage: firstPage,
          selectedRoundPage: const <Games>[],
          totalCount: 1,
          initialTourFuture: Future<List<Games>>.error(StateError('offline')),
        );
        final container = _container(repository);
        addTearDown(container.dispose);

        const key = BoardTabEventGamesKey(tourId: 'tour-1');
        final provider = eventRailGamesProvider(_providerKey(key));
        final subscription = container.listen<AsyncValue<EventRailGamesState>>(
          provider,
          (_, __) {},
          fireImmediately: true,
        );
        addTearDown(subscription.close);
        final failed = await container.read(provider.future);
        expect(failed.games, isEmpty);
        expect(failed.hasMore, isTrue);
        expect(failed.loadMoreError, contains('offline'));

        repository.initialTourFuture = Future<List<Games>>.value(firstPage);
        final notifier = container.read(provider.notifier);
        notifier.setForeground(false);
        notifier.setForeground(true);
        for (var attempt = 0; attempt < 10; attempt++) {
          await container.pump();
          await Future<void>.delayed(Duration.zero);
          if (container.read(provider).requireValue.loadMoreError == null) {
            break;
          }
        }

        final recovered = container.read(provider).requireValue;
        expect(recovered.games.map((game) => game.id), contains('recovered'));
        expect(recovered.loadMoreError, isNull);
        expect(recovered.hasMore, isFalse);
      },
    );

    test(
      'stops pagination after an empty page despite a stale count',
      () async {
        final repository = _FakeGameRepository(
          firstTourPage: List<Games>.generate(
            kEventRailGamesPageSize,
            (index) => _game(
              id: 'tour-first-$index',
              roundId: 'round-first',
              boardNumber: index + 1,
            ),
            growable: false,
          ),
          selectedRoundPage: const <Games>[],
          totalCount: kEventRailGamesPageSize + 1,
          continuationFuture: Future<List<Games>>.value(const <Games>[]),
        );
        final container = _container(repository);
        addTearDown(container.dispose);

        const key = BoardTabEventGamesKey(tourId: 'tour-1');
        final provider = eventRailGamesProvider(_providerKey(key));
        final subscription = container.listen<AsyncValue<EventRailGamesState>>(
          provider,
          (_, __) {},
          fireImmediately: true,
        );
        addTearDown(subscription.close);

        await container.read(provider.future);
        final notifier = container.read(provider.notifier);
        await notifier.loadMore();
        await notifier.loadMore();

        final state = container.read(provider).requireValue;
        expect(state.nextOffset, kEventRailGamesPageSize);
        expect(state.hasMore, isFalse);
        expect(repository.tourPageCalls, const <_PageCall>[
          _PageCall(id: 'tour-1', limit: 64, offset: 0),
          _PageCall(id: 'tour-1', limit: 64, offset: 64),
        ]);
      },
    );

    test(
      'same-tab selection changes retain the tour cursor and pages',
      () async {
        final firstPage = List<Games>.generate(
          kEventRailGamesPageSize,
          (index) => _game(
            id: 'first-$index',
            roundId: 'round-1',
            boardNumber: index + 1,
          ),
        );
        final secondPage = List<Games>.generate(
          kEventRailGamesPageSize,
          (index) => _game(
            id: 'second-$index',
            roundId: 'round-2',
            boardNumber: index + 1,
          ),
        );
        final repository = _FakeGameRepository(
          firstTourPage: firstPage,
          selectedRoundPage: const <Games>[],
          totalCount: kEventRailGamesPageSize * 2,
          continuationFuture: Future<List<Games>>.value(secondPage),
        );
        final container = _container(repository);
        addTearDown(container.dispose);

        const firstSelection = BoardTabEventGamesKey(
          tourId: 'tour-1',
          selectedGameId: 'first-1',
          selectedRoundId: 'round-1',
          selectedBoardNumber: 2,
        );
        const secondSelection = BoardTabEventGamesKey(
          tourId: 'tour-1',
          selectedGameId: 'second-3',
          selectedRoundId: 'round-2',
          selectedBoardNumber: 4,
        );
        final firstProvider = eventRailGamesProvider(
          _providerKey(firstSelection),
        );
        final secondProvider = eventRailGamesProvider(
          _providerKey(secondSelection),
        );
        expect(secondProvider, firstProvider);
        final subscription = container.listen<AsyncValue<EventRailGamesState>>(
          firstProvider,
          (_, __) {},
          fireImmediately: true,
        );
        addTearDown(subscription.close);
        await container.read(firstProvider.future);
        final notifier = container.read(firstProvider.notifier);
        expect(await notifier.loadMore(), isTrue);

        notifier.updateSelection(secondSelection);
        await container.pump();
        final retained = container.read(secondProvider).requireValue;
        expect(retained.nextOffset, kEventRailGamesPageSize * 2);
        expect(retained.games.map((game) => game.id), contains('second-3'));
        expect(repository.countCalls, hasLength(1));
        expect(repository.tourPageCalls, <_PageCall>[
          const _PageCall(id: 'tour-1', limit: 64, offset: 0),
          const _PageCall(id: 'tour-1', limit: 64, offset: 64),
        ]);
      },
    );

    test(
      'selection hydration waits for pagination and preserves its completed page',
      () async {
        final firstPage = List<Games>.generate(
          kEventRailGamesPageSize,
          (index) => _game(
            id: 'first-$index',
            roundId: 'round-1',
            boardNumber: index + 1,
          ),
        );
        final secondPage = List<Games>.generate(
          kEventRailGamesPageSize,
          (index) => _game(
            id: 'second-$index',
            roundId: 'round-2',
            boardNumber: index + 1,
          ),
        );
        final continuation = Completer<List<Games>>();
        final roundHydration = Completer<List<Games>>();
        final selectedHydration = Completer<Games>();
        final repository = _FakeGameRepository(
          firstTourPage: firstPage,
          selectedRoundPage: const <Games>[],
          totalCount: kEventRailGamesPageSize * 2,
          continuationFuture: continuation.future,
        );
        final container = _container(repository);
        addTearDown(container.dispose);
        const initialSelection = BoardTabEventGamesKey(tourId: 'tour-1');
        const nextSelection = BoardTabEventGamesKey(
          tourId: 'tour-1',
          selectedGameId: 'second-3',
          selectedRoundId: 'round-2',
          selectedBoardNumber: 4,
        );
        final provider = eventRailGamesProvider(_providerKey(initialSelection));
        final subscription = container.listen<AsyncValue<EventRailGamesState>>(
          provider,
          (_, __) {},
          fireImmediately: true,
        );
        addTearDown(subscription.close);
        await container.read(provider.future);
        final notifier = container.read(provider.notifier);

        final pageLoad = notifier.loadMore();
        repository
          ..initialRoundFuture = roundHydration.future
          ..selectedGameFuture = selectedHydration.future;
        notifier.updateSelection(nextSelection);
        await Future<void>.delayed(Duration.zero);
        expect(repository.selectedGameCalls, isEmpty);

        continuation.complete(secondPage);
        expect(await pageLoad, isTrue);
        for (
          var attempt = 0;
          attempt < 10 && repository.selectedGameCalls.isEmpty;
          attempt++
        ) {
          await Future<void>.delayed(Duration.zero);
        }
        expect(repository.selectedGameCalls, <String>['second-3']);

        roundHydration.complete(<Games>[secondPage[3]]);
        selectedHydration.complete(secondPage[3]);
        for (var attempt = 0; attempt < 10; attempt++) {
          await container.pump();
          if (container
              .read(provider)
              .requireValue
              .games
              .any((game) => game.id == 'second-3')) {
            break;
          }
        }

        final completed = container.read(provider).requireValue;
        expect(completed.nextOffset, kEventRailGamesPageSize * 2);
        expect(completed.isLoadingMore, isFalse);
        expect(completed.games.map((game) => game.id), contains('second-63'));
        expect(completed.games.map((game) => game.id).toSet(), hasLength(128));
      },
    );
  });
}

EventRailGamesProviderKey _providerKey(
  BoardTabEventGamesKey eventKey, {
  String ownerId = 'test-board-tab',
}) {
  return EventRailGamesProviderKey(ownerId: ownerId, eventKey: eventKey);
}

ProviderContainer _container(_FakeGameRepository repository) {
  return ProviderContainer(
    overrides: [
      currentBroadcastGames,
      gameRepositoryProvider.overrideWithValue(repository),
    ],
  );
}

/// The games of several sections, each by its tour.
class _SectionsGameRepository extends _FakeGameRepository {
  _SectionsGameRepository(this.byTour)
    : super(
        firstTourPage: const [],
        selectedRoundPage: const [],
        totalCount: 0,
        allRoundGames: [for (final games in byTour.values) ...games],
      );

  final Map<String, List<Games>> byTour;

  @override
  Future<List<Games>> getEventRailGamesByTourId(
    String tourId, {
    required int limit,
    required int offset,
  }) async => [...?byTour[tourId]?.skip(offset).take(limit)];

  @override
  Future<List<Games>> getEventRailGamesByRoundId(
    String roundId, {
    required int limit,
    required int offset,
  }) async => [
    for (final game in allRoundGames)
      if (game.roundId == roundId) game,
  ];

  @override
  Future<int> countGamesByTourId(String tourId) async =>
      byTour[tourId]?.length ?? 0;

  @override
  Future<Games> getEventRailGameById(String gameId) async =>
      allRoundGames.firstWhere((game) => game.id == gameId);

  @override
  Future<List<EventRailRoundMetadata>> getEventRailRoundsByTourId(
    String tourId,
  ) async => [
    for (final game in byTour[tourId] ?? const <Games>[])
      EventRailRoundMetadata(
        id: game.roundId,
        name: game.roundName!,
        startsAt: game.roundStartsAt,
        createdAt: DateTime.utc(2026, 12),
      ),
  ];
}

class _SectionsTourRepository implements TourRepository {
  @override
  Future<({String name, List<Tour> tours})?> getEventSections(
    String tourId,
  ) async => (
    name: 'World Blitz',
    tours: [
      for (final (index, section) in ['Open', 'Women', 'Knockout'].indexed)
        Tour(
          id: section.toLowerCase(),
          name: 'World Blitz | $section',
          slug: section.toLowerCase(),
          info: const TourInfo(),
          createdAt: DateTime.utc(2026),
          url: '',
          tier: 0,
          dates: [DateTime.utc(2026, 12, 21 + index)],
          players: const [],
        ),
    ],
  );

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeGameRepository implements GameRepository {
  _FakeGameRepository({
    required this.firstTourPage,
    required this.selectedRoundPage,
    required this.totalCount,
    this.selectedGame,
    this.initialTourFuture,
    this.initialRoundFuture,
    this.selectedGameFuture,
    this.countFuture,
    this.continuationFuture,
    this.tourPagesByOffset = const <int, List<Games>>{},
    this.roundPagesByOffset = const <int, List<Games>>{},
    this.roundCatalog = const <EventRailRoundMetadata>[],
    this.allRoundGames = const <Games>[],
    this.smartDay,
    this.smartGames = const <Games>[],
  });

  List<Games> firstTourPage;
  List<Games> selectedRoundPage;
  Games? selectedGame;
  int totalCount;
  Future<List<Games>>? initialTourFuture;
  Future<List<Games>>? initialRoundFuture;
  Future<Games>? selectedGameFuture;
  Future<int>? countFuture;
  Future<List<Games>>? continuationFuture;
  Map<int, List<Games>> tourPagesByOffset;
  Map<int, List<Games>> roundPagesByOffset;
  List<EventRailRoundMetadata> roundCatalog;
  List<Games> allRoundGames;
  DateTime? smartDay;
  List<Games> smartGames;
  Object? roundPageError;
  Object? countError;
  Object? roundCatalogError;

  bool offline = false;
  Completer<void>? nextPagesGate;
  final List<_PageCall> tourPageCalls = <_PageCall>[];
  final List<_PageCall> roundPageCalls = <_PageCall>[];
  final List<String> selectedGameCalls = <String>[];
  final List<String> countCalls = <String>[];
  final List<String> roundCatalogCalls = <String>[];
  final List<_RoundIdsPageCall> roundIdsPageCalls = <_RoundIdsPageCall>[];
  final List<_SelectedOffsetCall> selectedOffsetCalls = <_SelectedOffsetCall>[];
  int legacyFullTourCalls = 0;

  @override
  Future<List<Games>> getGamesByTourId(
    String tourId, {
    int? limit,
    int offset = 0,
  }) async {
    legacyFullTourCalls++;
    return const <Games>[];
  }

  @override
  Future<List<Games>> getEventRailGamesByTourId(
    String tourId, {
    required int limit,
    required int offset,
  }) {
    tourPageCalls.add(_PageCall(id: tourId, limit: limit, offset: offset));
    if (offset == 0) {
      return initialTourFuture ?? Future<List<Games>>.value(firstTourPage);
    }
    if (offline) return Future.error(Exception('offline'));
    final continuation = continuationFuture;
    if (offset == kEventRailGamesPageSize && continuation != null) {
      return continuation;
    }
    final page = tourPagesByOffset[offset];
    if (page != null) {
      return nextPagesGate?.future.then((_) => page) ?? Future.value(page);
    }
    throw StateError('Unexpected tour page offset: $offset');
  }

  @override
  Future<List<Games>> getEventRailGamesByRoundId(
    String roundId, {
    required int limit,
    required int offset,
  }) {
    roundPageCalls.add(_PageCall(id: roundId, limit: limit, offset: offset));
    final error = roundPageError;
    if (error != null) return Future<List<Games>>.error(error);
    final page = roundPagesByOffset[offset];
    if (page != null) return Future<List<Games>>.value(page);
    return initialRoundFuture ?? Future<List<Games>>.value(selectedRoundPage);
  }

  @override
  Future<int> countEventRailGamesBeforeSelectedInRound({
    required String roundId,
    required String selectedGameId,
    required int? selectedBoardNumber,
  }) async {
    selectedOffsetCalls.add(
      _SelectedOffsetCall(
        roundId: roundId,
        selectedGameId: selectedGameId,
        selectedBoardNumber: selectedBoardNumber,
      ),
    );
    final completeRound = allRoundGames
      .where((game) => game.roundId == roundId)
      .toList(growable: false)..sort(_compareFakeEventRailRows);
    final exactIndex = completeRound.indexWhere(
      (game) => game.id == selectedGameId,
    );
    if (exactIndex >= 0) return exactIndex;

    // Existing tests that provide only a pre-sliced response keep their
    // historical fixture offset. New rank regressions provide an explicit
    // offset or a complete round and therefore exercise the exact ordering.
    return math.max(0, (selectedBoardNumber ?? 1) - 1);
  }

  @override
  Future<List<EventRailRoundMetadata>> getEventRailRoundsByTourId(
    String tourId,
  ) async {
    roundCatalogCalls.add(tourId);
    if (roundCatalogError != null) throw roundCatalogError!;
    return roundCatalog;
  }

  @override
  Future<int> countEventRailGamesByRoundIds(List<String> roundIds) async {
    final ids = roundIds.toSet();
    return allRoundGames.where((game) => ids.contains(game.roundId)).length;
  }

  @override
  Future<List<Games>> getEventRailGamesByRoundIds(
    List<String> roundIds, {
    required int limit,
    required int offset,
  }) async {
    final ids = roundIds.toSet();
    roundIdsPageCalls.add(
      _RoundIdsPageCall(
        ids: List<String>.of(roundIds),
        limit: limit,
        offset: offset,
      ),
    );
    if (offline) throw Exception('offline');
    await nextPagesGate?.future;
    final matching = allRoundGames
        .where((game) => ids.contains(game.roundId))
        .toList(growable: false);
    if (offset >= matching.length) return const <Games>[];
    return matching.sublist(offset, math.min(offset + limit, matching.length));
  }

  @override
  Future<Games> getEventRailGameById(String gameId) async {
    selectedGameCalls.add(gameId);
    final future = selectedGameFuture;
    if (future != null) return await future;
    final exact = selectedGame;
    if (exact != null && exact.id == gameId) return exact;
    for (final game in <Games>[...selectedRoundPage, ...firstTourPage]) {
      if (game.id == gameId) return game;
    }
    throw StateError('Unexpected selected game id: $gameId');
  }

  @override
  Future<int> countGamesByTourId(String tourId) {
    countCalls.add(tourId);
    final error = countError;
    if (error != null) return Future<int>.error(error);
    return countFuture ?? Future<int>.value(totalCount);
  }

  @override
  Future<DateTime?> getCurrentSmartEventDay({
    bool liveOnly = false,
    bool requiresMove = false,
    bool completedOnly = false,
    int? minGameAverageElo,
    DateTime? before,
    String? searchQuery,
    GameFilter? extraFilter,
  }) async {
    if (before != null) return null;
    return smartDay;
  }

  @override
  Future<CurrentSmartEventDayPage> getCurrentSmartEventGamesOnDay({
    required DateTime day,
    bool liveOnly = false,
    bool requiresMove = false,
    bool completedOnly = false,
    int? minGameAverageElo,
    int? maxGameAverageElo,
    List<String>? eventTimeControls,
    String? searchQuery,
    GameFilter? extraFilter,
    bool withBroadcastIdentity = false,
  }) async {
    return CurrentSmartEventDayPage(day: day, games: smartGames, nextDay: null);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) {
    throw UnsupportedError('Unexpected repository call: $invocation');
  }
}

class _PageCall {
  const _PageCall({
    required this.id,
    required this.limit,
    required this.offset,
  });

  final String id;
  final int limit;
  final int offset;

  @override
  bool operator ==(Object other) {
    return other is _PageCall &&
        other.id == id &&
        other.limit == limit &&
        other.offset == offset;
  }

  @override
  int get hashCode => Object.hash(id, limit, offset);

  @override
  String toString() => '_PageCall($id, limit: $limit, offset: $offset)';
}

class _RoundIdsPageCall {
  const _RoundIdsPageCall({
    required this.ids,
    required this.limit,
    required this.offset,
  });

  final List<String> ids;
  final int limit;
  final int offset;

  @override
  bool operator ==(Object other) {
    return other is _RoundIdsPageCall &&
        listEquals(other.ids, ids) &&
        other.limit == limit &&
        other.offset == offset;
  }

  @override
  int get hashCode => Object.hash(Object.hashAll(ids), limit, offset);

  @override
  String toString() =>
      '_RoundIdsPageCall($ids, limit: $limit, offset: $offset)';
}

class _SelectedOffsetCall {
  const _SelectedOffsetCall({
    required this.roundId,
    required this.selectedGameId,
    required this.selectedBoardNumber,
  });

  final String roundId;
  final String selectedGameId;
  final int? selectedBoardNumber;

  @override
  bool operator ==(Object other) {
    return other is _SelectedOffsetCall &&
        other.roundId == roundId &&
        other.selectedGameId == selectedGameId &&
        other.selectedBoardNumber == selectedBoardNumber;
  }

  @override
  int get hashCode => Object.hash(roundId, selectedGameId, selectedBoardNumber);

  @override
  String toString() {
    return '_SelectedOffsetCall($roundId, $selectedGameId, '
        'board: $selectedBoardNumber)';
  }
}

int _compareFakeEventRailRows(Games a, Games b) {
  final aBoard = a.boardNr;
  final bBoard = b.boardNr;
  if (aBoard != null && bBoard != null) {
    final boardCompare = aBoard.compareTo(bBoard);
    if (boardCompare != 0) return boardCompare;
  } else if (aBoard != null) {
    return -1;
  } else if (bBoard != null) {
    return 1;
  }
  return a.id.compareTo(b.id);
}

Games _game({
  required String id,
  required String roundId,
  required int? boardNumber,
  String? roundName,
  DateTime? roundStartsAt,
  DateTime? lastMoveTime,
  int? lastClockWhite,
  int? lastClockBlack,
  String status = 'started',
  String tourId = 'tour-1',
}) {
  return Games(
    id: id,
    roundId: roundId,
    roundSlug: roundId,
    tourId: tourId,
    tourSlug: tourId,
    name: 'Game $id',
    fen: 'fen-$id',
    players: <Player>[
      Player(
        name: 'White $id',
        title: '',
        rating: 2500,
        fideId: (boardNumber ?? 0) * 2,
        fed: 'TUR',
        clock: 0,
        team: '',
      ),
      Player(
        name: 'Black $id',
        title: '',
        rating: 2490,
        fideId: (boardNumber ?? 0) * 2 + 1,
        fed: 'TUR',
        clock: 0,
        team: '',
      ),
    ],
    status: status,
    lastMoveTime: lastMoveTime,
    lastClockWhite: lastClockWhite,
    lastClockBlack: lastClockBlack,
    pgn: null,
    boardNr: boardNumber,
    roundName: roundName,
    roundStartsAt: roundStartsAt,
  );
}

Games _smartGmGame({
  required String id,
  required int boardNumber,
  required int averageRating,
  required String whiteName,
  required String blackName,
  required DateTime day,
}) {
  return Games(
    id: id,
    roundId: 'smart-round',
    roundSlug: 'smart-round',
    tourId: 'smart-tour-$boardNumber',
    tourSlug: 'smart-tour-$boardNumber',
    name: '$whiteName - $blackName',
    players: <Player>[
      Player(
        name: whiteName,
        title: 'GM',
        rating: averageRating,
        fideId: boardNumber * 2,
        fed: 'TUR',
        clock: 0,
        team: '',
      ),
      Player(
        name: blackName,
        title: 'GM',
        rating: averageRating,
        fideId: boardNumber * 2 + 1,
        fed: 'TUR',
        clock: 0,
        team: '',
      ),
    ],
    status: '*',
    lastMove: 'e2e4',
    lastMoveTime: day.add(Duration(minutes: boardNumber)),
    gameDay: day,
    boardNr: boardNumber,
  );
}

Games _pairGame({
  required String id,
  required int boardNumber,
  required String white,
  required String black,
}) {
  return Games(
    id: id,
    roundId: 'scc-r16',
    roundSlug: 'round-of-16',
    tourId: 'tour-1',
    tourSlug: 'tour-1',
    name: '$white - $black',
    fen: null,
    players: <Player>[
      Player(
        name: white,
        title: 'GM',
        rating: 2700,
        fideId: 0,
        fed: 'USA',
        clock: 0,
        team: '',
      ),
      Player(
        name: black,
        title: 'GM',
        rating: 2700,
        fideId: 0,
        fed: 'USA',
        clock: 0,
        team: '',
      ),
    ],
    status: '*',
    boardNr: boardNumber,
  );
}
