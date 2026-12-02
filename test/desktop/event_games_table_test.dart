import 'package:chessever/desktop/state/desktop_tabs.dart';
import 'package:chessever/desktop/state/board_split_view.dart';
import 'support/desktop_premium_test_overrides.dart';
import 'support/real_tab_fixture.dart';
import 'support/current_broadcast_games.dart';

import 'package:flutter/material.dart';
import 'package:chessever/desktop/services/retained_local_pgn.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/services/gamebase_position_games_loader.dart';
import 'package:chessever/desktop/state/active_board_game.dart';
import 'package:chessever/desktop/state/tournament_games.dart';
import 'package:chessever/desktop/widgets/broadcast_video_dock.dart';
import 'package:chessever/desktop/widgets/event_games_table.dart';
import 'package:chessever/desktop/widgets/live_first_mark.dart';
import 'package:chessever/screens/tour_detail/player_tour/player_tour_screen_provider.dart';
import 'package:chessever/screens/standings/player_standing_model.dart';
import 'package:chessever/repository/gamebase/gamebase_repository.dart';
import 'package:chessever/repository/gamebase/search/gamebase_search_models.dart';
import 'package:chessever/repository/supabase/game/game_repository.dart';
import 'package:chessever/repository/supabase/game/games.dart';
import 'package:chessever/repository/supabase/game/game_stream_repository.dart';
import 'package:chessever/screens/chessboard/provider/game_pgn_stream_provider.dart';
import 'package:chessever/screens/gamebase/models/models.dart';
import 'package:chessever/screens/gamebase/providers/gamebase_providers.dart';
import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever/screens/tour_detail/games_tour/providers/games_tour_provider.dart';
import 'package:chessever/screens/tour_detail/games_tour/providers/knockout_tournament_state_provider.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:chessever/utils/date_time_provider.dart';
import 'package:chessever/utils/time_utils.dart';
import 'package:chessever/widgets/atomic_countdown_text.dart';
import 'package:chessever/widgets/backfilled_federation_flag.dart';
import 'package:dio/dio.dart';

class _IdleSearchGames extends StateNotifier<AsyncValue<List<Games>>>
    implements GamesTourNotifier {
  _IdleSearchGames() : super(const AsyncData(<Games>[]));

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  group('local game PGN copy', () {
    final localRow = _summary(
      id: 'local-file-game-1',
      roundLabel: '',
      pgn: '[White "White Player"]\n[Black "Black Player"]\n\n*',
      localPgnSource: const TournamentGameLocalPgnSource(
        sourcePath: 'imported.pgn',
        sourceIndex: 0,
        sourceFileGameCount: 4,
        pgnFingerprint: 'verified-game',
        title: 'Imported game',
      ),
    );

    testWidgets(
      'copy shortcut exports every selected local game with its moves',
      (tester) async {
        String? clipboard;
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        messenger.setMockMethodCallHandler(SystemChannels.platform, (
          call,
        ) async {
          if (call.method == 'Clipboard.setData') {
            clipboard = (call.arguments as Map)['text'] as String;
          }
          return null;
        });
        addTearDown(
          () =>
              messenger.setMockMethodCallHandler(SystemChannels.platform, null),
        );
        final rows = [
          for (var i = 0; i < 4; i++)
            _summary(
              id: 'local-$i',
              roundLabel: '',
              whitePlayer: 'Local White $i',
              pgn: '[White "Local White $i"]\n[Black "Opponent"]\n\n*',
              localPgnSource: TournamentGameLocalPgnSource(
                sourcePath: 'imported.pgn',
                sourceIndex: i,
                sourceFileGameCount: 4,
                pgnFingerprint: 'record-$i',
                title: 'Local $i',
              ),
            ),
        ];
        await tester.pumpWidget(
          _wrap(
            BoardTabGameArgs(
              pgn: '1. e4 e5 *',
              label: 'Local games',
              whiteName: 'Local White 0',
              blackName: 'Opponent',
              databaseTitle: 'Imported PGN',
              databaseGames: rows,
              gameListSelectedId: rows.first.id,
            ),
            overrides: [
              currentBroadcastGames,
              retainedLocalPgnHydratorProvider.overrideWithValue(
                (row) async => row.copyWith(
                  pgn:
                      '[White "${row.whitePlayer}"]\n[Black "Opponent"]\n\n1. e4 {A saved annotation} e5 *',
                ),
              ),
            ],
          ),
        );
        await tester.pump();
        await tester.tap(
          find.byKey(const ValueKey('database-player-white-local-0')),
        );
        await tester.pump(const Duration(milliseconds: 400));
        await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
        await tester.tap(
          find.byKey(const ValueKey('database-player-white-local-3')),
        );
        await tester.pump(const Duration(milliseconds: 400));
        await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.keyC);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await tester.pump();
        expect(clipboard, isNotNull);
        for (var i = 0; i < 4; i++) {
          expect(clipboard, contains('[White "Local White $i"]'));
        }
        expect('1. e4'.allMatches(clipboard!), hasLength(4));
        expect('A saved annotation'.allMatches(clipboard!), hasLength(4));
      },
    );

    test(
      'header-only local rows copy their source moves and annotations',
      () async {
        const fullPgn =
            '[White "White Player"]\n[Black "Black Player"]\n\n'
            '1. e4 {My note} e5 2. Nf3 (2. Bc4) Nc6 *';
        final container = ProviderContainer(
          overrides: [
            currentBroadcastGames,
            retainedLocalPgnHydratorProvider.overrideWithValue((row) async {
              expect(identical(row, localRow), isTrue);
              return row.copyWith(pgn: fullPgn);
            }),
          ],
        );
        addTearDown(container.dispose);

        expect(await resolveEventGameSummaryPgn(container, localRow), fullPgn);
      },
    );

    test(
      'local copies refresh stale inline annotations before exporting',
      () async {
        final row = localRow.copyWith(pgn: '1. e4 {old note} e5 *');
        final container = ProviderContainer(
          overrides: [
            currentBroadcastGames,
            retainedLocalPgnHydratorProvider.overrideWithValue(
              (row) async => row.copyWith(pgn: '1. e4 {current note} e5 *'),
            ),
          ],
        );
        addTearDown(container.dispose);

        expect(
          await resolveEventGameSummaryPgn(container, row),
          '1. e4 {current note} e5 *',
        );
      },
    );

    test(
      'a missing local source never exports the stale inline game',
      () async {
        final failure = StateError('Source is unavailable');
        final container = ProviderContainer(
          overrides: [
            currentBroadcastGames,
            retainedLocalPgnHydratorProvider.overrideWithValue(
              (_) async => throw failure,
            ),
          ],
        );
        addTearDown(container.dispose);

        await expectLater(
          resolveEventGameSummaryPgn(
            container,
            localRow.copyWith(pgn: '1. e4 e5 *'),
          ),
          throwsA(same(failure)),
        );
      },
    );
  });

  test('gamebase result parsing accepts unicode dashes', () {
    expect(gamebaseStatusFromResult('0–1'), GameStatus.blackWins);
    expect(gamebaseStatusFromResult('1—0'), GameStatus.whiteWins);
    expect(gamebaseStatusFromResult('½–½'), GameStatus.draw);
  });

  test('keyboard navigation expands its round without collapsing others', () {
    expect(
      eventRailExpandedRoundIdsAfterNavigation(
        stored: const <String>{'round-3', 'round-2'},
        orderedRoundIds: const <String>['round-3', 'round-2', 'round-1'],
        destinationRoundId: 'round-1',
      ),
      const <String>{'round-3', 'round-2', 'round-1'},
    );
  });

  test('Combined rail separates Blitz and Group Stage Round 8 by UTC day', () {
    final today = DateTime.utc(2026, 11, 14, 17, 30);
    final blitz = DateTime.utc(2026, 11, 10, 19, 25);
    final games = [
      _summary(
        id: 'today-b',
        roundLabel: 'R8',
        roundName: 'Round 8',
        roundId: 'moXX8O1P',
        tourId: 'h7DnvIHQ',
        roundStartsAt: today,
        startsAt: blitz,
        boardNumber: 2,
      ),
      _summary(
        id: 'today-a',
        roundLabel: 'R8',
        roundName: 'Round 8',
        roundId: 'group-a-r8',
        tourId: '9lqCcStZ',
        roundStartsAt: today,
        boardNumber: 1,
      ),
      _summary(
        id: 'old-blitz',
        roundLabel: 'R8',
        roundName: 'Round 8',
        roundId: 'blitz-r8',
        tourId: 'WbAxpbqH',
        roundStartsAt: blitz,
        boardNumber: 1,
      ),
    ];
    final groups = eventRailRoundGroupsForTesting(games);
    expect(groups.map((group) => group.gameIds).toList(), [
      ['today-a', 'today-b'],
      ['old-blitz'],
    ]);
    expect(groups.map((group) => group.startsAt), [today, blitz]);
    final page = eventRailRoundGroupsForTesting(
      [games.first],
      combinedSources: true,
      preserveInputOrder: true,
    );
    expect(page.single.id, groups.first.id);
    expect(page.single.startsAt, today);
    expect(eventRailOrderedIdsForTesting(games, preserveInputOrder: true), [
      'today-b',
      'today-a',
      'old-blitz',
    ]);
  });

  test('Combined rail normalizes UTC day and inherits real-round metadata', () {
    final at = DateTime.utc(2026, 11, 14, 23, 30);
    final games = [
      _summary(
        id: 'a',
        roundLabel: 'R8',
        roundName: 'Round 8',
        roundId: 'a-r8',
        tourId: 'a',
        roundStartsAt: at,
      ),
      _summary(
        id: 'b',
        roundLabel: 'R8',
        roundName: ' round  8 ',
        roundId: 'b-r8',
        tourId: 'b',
        roundStartsAt: DateTime.parse('2026-11-15T01:30:00+02:00'),
      ),
      _summary(id: 'fresh', roundLabel: 'R8', roundId: 'b-r8', tourId: 'b'),
    ];
    final groups = eventRailRoundGroupsForTesting(
      games,
      preserveInputOrder: true,
    );
    expect(groups.single.gameIds, ['a', 'b', 'fresh']);
    expect(groups.single.startsAt, at);
  });

  test('Combined rail keeps undated source rounds separate', () {
    final groups = eventRailRoundGroupsForTesting([
      _summary(
        id: 'a',
        roundLabel: 'R8',
        roundName: 'Round 8',
        roundId: 'a-r8',
        tourId: 'a',
      ),
      _summary(
        id: 'b',
        roundLabel: 'R8',
        roundName: 'Round 8',
        roundId: 'b-r8',
        tourId: 'b',
      ),
    ], preserveInputOrder: true);
    expect(groups.map((group) => group.gameIds), [
      ['a'],
      ['b'],
    ]);
  });

  test('event rail keeps Round 10 through 1 linear while Round 7 is live', () {
    final now = DateTime(2026, 11, 14, 12);
    final catalog = <EventRailRoundMetadata>[
      for (var round = 1; round <= 10; round++)
        EventRailRoundMetadata(
          id: 'round-$round',
          name: 'Round $round',
          // Round 10 is scheduled for tomorrow; earlier timestamps can also
          // be placeholders. Neither may break the numeric sequence.
          startsAt:
              round == 10
                  ? now.add(const Duration(days: 1))
                  : now.subtract(Duration(minutes: 11 - round)),
          createdAt: now,
        ),
    ];
    TournamentGameSummary game(int round) => _summary(
      id: 'round-$round-board-1',
      roundId: 'round-$round',
      roundName: 'Round $round',
      roundLabel: 'R$round',
      status: GameStatus.ongoing,
      lastMoveTime: now,
    );
    final expected = [for (var round = 10; round >= 1; round--) 'Round $round'];

    for (final games in <List<TournamentGameSummary>>[
      [],
      [game(7)],
      [game(7), game(8), game(9)],
    ]) {
      expect(
        eventRailCatalogRoundTitlesForTesting(
          roundCatalog: catalog.reversed.toList(),
          games: games,
          now: now,
        ),
        expected,
      );
      expect(
        eventRailCatalogRoundTitlesForTesting(
          roundCatalog: catalog,
          games: games,
          now: now.add(const Duration(days: 2)),
        ),
        expected,
      );
    }
  });

  test('event rail orders undated numbered catalog rounds numerically', () {
    expect(
      eventRailCatalogRoundTitlesForTesting(
        roundCatalog: const [
          EventRailRoundMetadata(
            id: 'r2',
            name: 'Round 2',
            startsAt: null,
            createdAt: null,
          ),
          EventRailRoundMetadata(
            id: 'r10',
            name: 'Round 10',
            startsAt: null,
            createdAt: null,
          ),
          EventRailRoundMetadata(
            id: 'r1',
            name: 'Round 1',
            startsAt: null,
            createdAt: null,
          ),
        ],
        now: DateTime(2026, 11, 14),
      ),
      ['Round 10', 'Round 2', 'Round 1'],
    );
  });

  test('event rail recognizes the web rail numbered-round labels', () {
    expect(
      eventRailCatalogRoundTitlesForTesting(
        roundCatalog: const [
          EventRailRoundMetadata(
            id: 'r2',
            name: 'Rd. 2',
            startsAt: null,
            createdAt: null,
          ),
          EventRailRoundMetadata(
            id: 'r10',
            name: '10',
            startsAt: null,
            createdAt: null,
          ),
          EventRailRoundMetadata(
            id: 'r9',
            name: 'R9',
            startsAt: null,
            createdAt: null,
          ),
        ],
        now: DateTime(2026, 11, 14),
      ),
      ['10', 'R9', 'Rd. 2'],
    );
  });

  test('event rail orders named stages by start then creation time', () {
    final now = DateTime(2026, 11, 14);
    expect(
      eventRailCatalogRoundTitlesForTesting(
        roundCatalog: [
          EventRailRoundMetadata(
            id: 'final',
            name: 'Final',
            startsAt: now.add(const Duration(days: 1)),
            createdAt: now,
          ),
          EventRailRoundMetadata(
            id: 'semi',
            name: 'Semifinal',
            startsAt: now,
            createdAt: now.add(const Duration(hours: 1)),
          ),
          EventRailRoundMetadata(
            id: 'quarter',
            name: 'Quarterfinal',
            startsAt: null,
            createdAt: now.subtract(const Duration(days: 1)),
          ),
        ],
        now: now,
      ),
      ['Final', 'Semifinal', 'Quarterfinal'],
    );
  });

  test('event rail loads its catalog without live streaming', () {
    // Streaming can be paused by browser lifecycle or a non-streaming
    // surface. Round headings are presentation data, not a stream: the
    // catalog must still load so completed rounds like Round 1 are present.
    expect(
      shouldLoadEventRailCatalog(
        isForegroundTab: true,
        hasFallbackRail: true,
        fallbackIsEvent: true,
      ),
      isTrue,
    );
    expect(
      shouldLoadEventRailCatalog(
        isForegroundTab: true,
        hasFallbackRail: false,
        fallbackIsEvent: false,
      ),
      isTrue,
    );
    expect(
      shouldLoadEventRailCatalog(
        isForegroundTab: false,
        hasFallbackRail: true,
        fallbackIsEvent: true,
      ),
      isFalse,
    );
  });

  test('event rail places later numbered rounds first even before play', () {
    final now = DateTime(2026, 9, 1, 11, 59);
    final catalog = <EventRailRoundMetadata>[
      EventRailRoundMetadata(
        id: 'round-2',
        name: 'Round 2',
        startsAt: now.subtract(const Duration(hours: 1)),
        createdAt: now.subtract(const Duration(hours: 2)),
      ),
      EventRailRoundMetadata(
        id: 'round-3',
        name: 'Round 3',
        startsAt: now.add(const Duration(minutes: 1)),
        createdAt: now.subtract(const Duration(hours: 1)),
      ),
    ];

    expect(
      eventRailCatalogRoundTitlesForTesting(
        roundCatalog: catalog,
        games: [
          _summary(
            id: 'round-3-board-1',
            roundId: 'round-3',
            roundName: 'Round 3',
            roundLabel: 'R3',
            status: GameStatus.ongoing,
            lastMoveTime: now,
          ),
        ],
        now: now,
      ),
      ['Round 3', 'Round 2'],
    );
  });

  test('event rail schedules the nearest future round start', () {
    final now = DateTime(2026, 9, 1, 11, 59);
    final nextStart = now.add(const Duration(minutes: 1));

    expect(
      eventRailNextRoundAdvanceAtForTesting(
        roundCatalog: <EventRailRoundMetadata>[
          EventRailRoundMetadata(
            id: 'round-2',
            name: 'Round 2',
            startsAt: now.subtract(const Duration(hours: 1)),
            createdAt: now.subtract(const Duration(hours: 2)),
          ),
          EventRailRoundMetadata(
            id: 'round-4',
            name: 'Round 4',
            startsAt: now.add(const Duration(minutes: 31)),
            createdAt: now,
          ),
          EventRailRoundMetadata(
            id: 'round-3',
            name: 'Round 3',
            startsAt: nextStart,
            createdAt: now.subtract(const Duration(hours: 1)),
          ),
        ],
        now: now,
      ),
      nextStart,
    );
  });

  testWidgets(
    'round advance timer follows catalog replacement and cancels on dispose',
    (tester) async {
      final now = DateTime(2026, 9, 1, 12);
      var callbackCount = 0;
      var selectedGameId = 'round-2-game';
      String? selectionObservedAtAdvance;
      final controller = EventRailRoundAdvanceController(
        onAdvance: () {
          callbackCount++;
          selectionObservedAtAdvance = selectedGameId;
        },
      );

      controller.update(<EventRailRoundMetadata>[
        EventRailRoundMetadata(
          id: 'round-3',
          name: 'Round 3',
          startsAt: now.add(const Duration(seconds: 1)),
          createdAt: now,
        ),
      ], now: now);
      controller.update(<EventRailRoundMetadata>[
        EventRailRoundMetadata(
          id: 'round-4',
          name: 'Round 4',
          startsAt: now.add(const Duration(seconds: 2)),
          createdAt: now,
        ),
      ], now: now);

      await tester.pump(const Duration(milliseconds: 1001));
      expect(callbackCount, 0);
      await tester.pump(const Duration(seconds: 1));
      expect(callbackCount, 1);
      expect(selectedGameId, 'round-2-game');
      expect(selectionObservedAtAdvance, 'round-2-game');

      selectedGameId = 'round-2-game';
      controller.update(<EventRailRoundMetadata>[
        EventRailRoundMetadata(
          id: 'round-5',
          name: 'Round 5',
          startsAt: now.add(const Duration(seconds: 3)),
          createdAt: now,
        ),
      ], now: now.add(const Duration(seconds: 2)));
      controller.dispose();
      await tester.pump(const Duration(seconds: 2));
      expect(callbackCount, 1);
      expect(selectedGameId, 'round-2-game');
    },
  );

  test('event rail summaries prefer canonical round start from game rows', () {
    final game = Games.fromJson({
      'id': 'game-1',
      'round_id': 'round-7',
      'round_slug': 'round-7',
      'tour_id': 'tour-1',
      'tour_slug': 'naroditsky-2026',
      'players': [
        {'name': 'Aravindh,C', 'title': 'GM', 'fed': 'IND', 'rating': 2584},
        {'name': 'Sindarov,J', 'title': 'GM', 'fed': 'UZB', 'rating': 2718},
      ],
      'date_start': '2026-07-03',
      'rounds': {'starts_at': '2026-07-03T16:52:00Z'},
      'status': 'ONGOING',
      'pgn': '1. e4 e5 *',
      'last_move': 'e5',
      'last_move_time': '2026-07-03T16:55:00Z',
    });

    final summary = TournamentGameSummary.fromGame(game);

    expect(summary.startsAt, DateTime.parse('2026-07-03'));
    expect(summary.roundStartsAt, DateTime.parse('2026-07-03T16:52:00Z'));
  });

  test(
    'round start survives the GamesTourModel hop so headers avoid 00:00',
    () {
      // Regression: board-pane rails seed summaries via GamesTourModel, which
      // used to drop `roundStartsAt`. `_roundHeaderStartsAt` then fell back to
      // the date-only `date_start`, rendering every round header at midnight.
      final game = Games.fromJson({
        'id': 'game-1',
        'round_id': 'round-1',
        'round_slug': 'round-1',
        'tour_id': 'tour-1',
        'tour_slug': 'biel-2026',
        'players': [
          {'name': 'Aronian,L', 'title': 'GM', 'fed': 'USA', 'rating': 2735},
          {'name': 'Finek,V', 'title': 'IM', 'fed': 'CZE', 'rating': 2454},
        ],
        'date_start': '2026-07-11',
        'rounds': {'starts_at': '2026-07-11T12:00:00Z'},
        'status': 'ONGOING',
        'pgn': '1. e4 e5 *',
        'last_move': 'e5',
      });

      final model = GamesTourModel.fromGame(game);
      expect(model.roundStartsAt, DateTime.parse('2026-07-11T12:00:00Z'));

      // No explicit round map (the board-pane path) — the model's own value
      // must carry through instead of collapsing to midnight `date_start`.
      final summary = TournamentGameSummary.fromGamesTourModel(model);
      expect(summary.roundStartsAt, DateTime.parse('2026-07-11T12:00:00Z'));
      expect(summary.roundStartsAt!.toUtc().hour, 12);
    },
  );

  test('event summaries preserve both live clock values', () {
    final live = GamesTourModel(
      gameId: 'clock-game-1',
      whitePlayer: PlayerCard(
        name: 'White',
        federation: 'USA',
        title: 'GM',
        rating: 2600,
        countryCode: 'USA',
        team: null,
      ),
      blackPlayer: PlayerCard(
        name: 'Black',
        federation: 'IND',
        title: 'GM',
        rating: 2590,
        countryCode: 'IND',
        team: null,
      ),
      whiteTimeDisplay: '07:39',
      blackTimeDisplay: '06:57',
      whiteClockCentiseconds: 45900,
      blackClockCentiseconds: 41700,
      whiteClockSeconds: 459,
      blackClockSeconds: 417,
      gameStatus: GameStatus.ongoing,
      fen: 'rnbqkbnr/pppp1ppp/8/4p3/4P3/8/PPPP1PPP/RNBQKBNR w KQkq - 0 2',
      roundId: 'round-1',
      tourId: 'tour-1',
    );

    final summary = TournamentGameSummary.fromGamesTourModel(live);
    final roundTrip = gamesTourModelFromTournamentSummary(summary);

    expect(summary.whiteClockSeconds, 459);
    expect(summary.blackClockSeconds, 417);
    expect(roundTrip.whiteClockSeconds, 459);
    expect(roundTrip.blackClockSeconds, 417);
  });

  test('event summaries preserve an explicit zero recorded clock', () {
    final game = Games.fromJson({
      'id': 'zero-clock-game',
      'round_id': 'round-12',
      'round_slug': 'round-12',
      'tour_id': 'tour-1',
      'tour_slug': 'turkish-league-2026',
      'players': [
        {'name': 'White', 'clock': 0},
        {'name': 'Black', 'clock': 0},
      ],
      'last_move': 'e5',
      'last_clock_white': 0,
      'last_clock_black': 41,
      'status': 'ONGOING',
    });

    final summary = TournamentGameSummary.fromGame(game);

    expect(summary.whiteClockSeconds, 0);
    expect(summary.blackClockSeconds, 41);
  });

  test('partial live overlay preserves the structural clock pair', () {
    final structural = _summary(
      id: 'clock-game',
      roundLabel: 'Round 12',
      status: GameStatus.ongoing,
      whiteClockSeconds: 99,
      blackClockSeconds: 43,
    );
    final partialLive = GamesTourModel.fromGame(
      Games.fromJson({
        'id': 'clock-game',
        'round_id': 'round-12',
        'round_slug': 'round-12',
        'tour_id': 'tour-1',
        'tour_slug': 'tour-1',
        'players': [
          {'name': 'White'},
          {'name': 'Black'},
        ],
        'last_move': 'e5',
        'status': 'ONGOING',
      }),
    );

    final overlaid = tournamentSummaryWithArbitratedLiveGame(
      structuralSummary: structural,
      liveGame: partialLive,
    );

    expect(overlaid.whiteClockSeconds, 99);
    expect(overlaid.blackClockSeconds, 43);
  });

  test(
    'event rail board opens keep newer live summaries over stale fetches',
    () {
      final liveTime = DateTime.utc(2026, 7, 7, 15, 2);
      final staleTime = DateTime.utc(2026, 7, 7, 15);
      final current = _summary(
        id: 'game-1',
        roundLabel: 'Round 1',
        fen: 'rnbqkbnr/pppp1ppp/8/4p3/4P3/8/PPPP1PPP/RNBQKBNR w KQkq - 0 2',
        pgn: '[Event "Test"]\n\n1. e4 e5 *',
        status: GameStatus.ongoing,
        lastMoveTime: liveTime,
      );
      final fetched = _summary(
        id: 'game-1',
        roundLabel: 'Round 1',
        fen: 'rnbqkbnr/pppppppp/8/8/4P3/8/PPPP1PPP/RNBQKBNR b KQkq - 0 1',
        pgn: '[Event "Test"]\n\n1. e4 *',
        status: GameStatus.ongoing,
        lastMoveTime: staleTime,
      );

      final selected = selectFreshestEventSummaryForOpen(
        current: current,
        incoming: fetched,
      );

      expect(selected, same(current));
    },
  );

  test('event rail board opens accept richer PGN at the same position', () {
    final moveTime = DateTime.utc(2026, 7, 7, 15, 2);
    const fen = 'rnbqkbnr/pppp1ppp/8/4p3/4P3/8/PPPP1PPP/RNBQKBNR w KQkq - 0 2';
    final current = _summary(
      id: 'game-1',
      roundLabel: 'Round 1',
      fen: fen,
      pgn: '1. e4 e5 *',
      status: GameStatus.ongoing,
      lastMoveTime: moveTime,
    );
    final fetched = _summary(
      id: 'game-1',
      roundLabel: 'Round 1',
      fen: fen,
      pgn: '''
[Event "Test"]
[White "White"]
[Black "Black"]

1. e4 e5 *
''',
      status: GameStatus.ongoing,
      lastMoveTime: moveTime,
    );

    final selected = selectFreshestEventSummaryForOpen(
      current: current,
      incoming: fetched,
    );

    expect(selected.pgn, fetched.pgn);
    expect(selected.fen, fetched.fen);
  });

  test('richer stale PGN cannot regress a terminal result', () {
    final moveTime = DateTime.utc(2026, 7, 7, 15, 2);
    final current = _summary(
      id: 'game-1',
      roundLabel: 'Round 1',
      pgn: '1. e4 e5 1-0',
      status: GameStatus.whiteWins,
      lastMoveTime: moveTime,
    );
    final fetched = _summary(
      id: 'game-1',
      roundLabel: 'Round 1',
      pgn: '[Event "Test"]\n[White "White"]\n\n1. e4 e5 *',
      status: GameStatus.ongoing,
      lastMoveTime: moveTime,
    );

    final selected = selectFreshestEventSummaryForOpen(
      current: current,
      incoming: fetched,
    );

    expect(selected, same(current));
    expect(selected.status, GameStatus.whiteWins);
  });

  test('authoritative event-open row accepts a reopen and takeback', () {
    final current = _summary(
      id: 'game-1',
      roundLabel: 'Round 7',
      fen: 'rnbqkbnr/pppp1ppp/8/4p3/4P3/8/PPPP1PPP/RNBQKBNR w KQkq - 0 2',
      pgn: '1. e4 e5 1-0',
      status: GameStatus.whiteWins,
      lastMoveTime: DateTime.utc(2026, 7, 7, 15, 2),
    );
    final exact = GamesTourModel.fromGame(
      Games.fromJson({
        'id': 'game-1',
        'round_id': 'round-7',
        'round_slug': 'round-7',
        'tour_id': 'tour-1',
        'tour_slug': 'tour-1',
        'players': [
          {'name': 'Corrected White', 'rating': 2512},
          {'name': 'Corrected Black', 'rating': 2498},
        ],
        'status': 'ONGOING',
        'pgn': '1. e4 *',
        'fen': 'rnbqkbnr/pppppppp/8/8/4P3/8/PPPP1PPP/RNBQKBNR b KQkq - 0 1',
        'last_move_time': '2026-07-07T15:01:00Z',
      }),
    );

    final selected = tournamentSummaryWithArbitratedLiveGame(
      structuralSummary: current,
      liveGame: exact,
    );

    expect(selected.status, GameStatus.ongoing);
    expect(selected.pgn, '1. e4 *');
    expect(selected.fen, exact.fen);
    expect(selected.whitePlayer, 'Corrected White');
    expect(selected.roundLabel, 'Round 7');
    expect(selected.hasStarted, isTrue);
  });

  test(
    'continuation rail window centers provider games on the selected row',
    () {
      final providerGames = [
        for (var i = 0; i < 100; i++)
          _summary(id: 'game-$i', roundLabel: 'Round 1'),
      ];

      final visible = eventRailWindowContinuationGamesForTesting(
        fallbackGames: const <TournamentGameSummary>[],
        providerGames: providerGames,
        selectedGameId: 'game-50',
        visibleLimit: 61,
      );

      expect(visible.length, 61);
      expect(visible.first.id, 'game-20');
      expect(visible.last.id, 'game-80');
    },
  );

  test(
    'live-first ordering restores finished boards to canonical positions',
    () {
      final now = DateTime.now();
      TournamentGameSummary board(int number, {required GameStatus status}) =>
          _summary(
            id: 'dynamic-board-$number',
            roundLabel: 'Round 11',
            boardNumber: number,
            status: status,
            hasStarted: true,
            lastMoveTime: now,
          );

      final board45Finished = orderEventRailGamesForDisplay([
        board(45, status: GameStatus.draw),
        board(44, status: GameStatus.ongoing),
        board(43, status: GameStatus.ongoing),
        board(42, status: GameStatus.draw),
        board(1, status: GameStatus.draw),
      ], liveFirst: true);
      expect(board45Finished.map((game) => game.boardNumber), [
        43,
        44,
        1,
        42,
        45,
      ]);

      final allFinished = orderEventRailGamesForDisplay([
        for (final number in [45, 44, 43, 42, 1])
          board(number, status: GameStatus.draw),
      ], liveFirst: true);
      expect(allFinished.map((game) => game.boardNumber), [1, 42, 43, 44, 45]);
    },
  );

  testWidgets(
    'event sidebar search finds a late game and carries into standings',
    (tester) async {
      const needle = 'Jules Noël';
      final games = [
        for (var board = 1; board <= 220; board++)
          _summary(
            id: 'search-$board',
            roundLabel: board == 220 ? 'Round 1' : 'Round 2',
            roundId: board == 220 ? 'search-r1' : 'search-r2',
            tourId: 'search-event',
            boardNumber: board,
            blackPlayer: board == 220 ? needle : 'Opponent $board',
          ),
      ];
      await tester.pumpWidget(
        _wrap(
          BoardTabGameArgs(
            gameId: 'search-1',
            pgn: '1. e4 e5 *',
            label: 'Event search',
            whiteName: 'White',
            blackName: 'Black',
            tournamentTitle: 'Event search',
            eventGames: games,
            gameListSelectedId: 'search-1',
          ),
          overrides: [
            isTeamEventProvider.overrideWith((ref, id) => false),
            gamesTourProvider.overrideWith((ref, id) => _IdleSearchGames()),
            tournamentRosterStandingsProvider('search-event').overrideWith(
              (ref) => Stream.value(const [
                PlayerStandingModel(
                  countryCode: '',
                  name: 'Ranking Leader',
                  score: 2400,
                  scoreChange: 0,
                  matchScore: '7',
                  overallRank: 1,
                ),
                PlayerStandingModel(
                  countryCode: '',
                  name: 'Jules Noël',
                  score: 2100,
                  scoreChange: 0,
                  matchScore: '4',
                  overallRank: 42,
                ),
              ]),
            ),
          ],
        ),
      );
      await tester.pump();
      final field = find.byType(EditableText);
      expect(field, findsOneWidget);
      expect(find.text(needle), findsNothing);
      await tester.enterText(field, 'noel jules');
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.text(needle), findsOneWidget);
      expect(find.text('Opponent 1'), findsNothing);
      await tester.tap(find.text('Standings'));
      await tester.pump(const Duration(milliseconds: 250));
      expect(tester.widget<EditableText>(field).controller.text, 'noel jules');
      await tester.pump();
      expect(find.text(needle), findsOneWidget);
      expect(find.text('42'), findsOneWidget);
      expect(find.text('Ranking Leader'), findsNothing);
      await tester.tap(find.text('Games'));
      await tester.pump();
      expect(find.text(needle), findsOneWidget);
      await tester.enterText(field, 'no such player');
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.text('No matching games.'), findsOneWidget);
      await tester.enterText(field, '');
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.text('Opponent 1'), findsOneWidget);
      expect(find.text(needle), findsNothing);
    },
  );

  testWidgets('Combined rail keeps every round header beyond its row window', (
    tester,
  ) async {
    final games = <TournamentGameSummary>[
      for (final round in [8, 7, 6, 5, 4, 3, 2, 1, 9, 10])
        for (var board = 1; board <= 12; board++)
          _summary(
            id: 'group-$round-$board',
            roundLabel: 'R$round',
            roundName: 'Round $round',
            roundId: 'group-${board % 4}-$round',
            tourId: 'group-${board % 4}',
            boardNumber: board,
            roundStartsAt: DateTime.utc(
              2026,
              11,
              11 + (round - 1) ~/ 2,
              round.isEven ? 17 : 14,
            ),
            blackPlayer: 'Group Round $round Board $board',
          ),
      for (var round = 9; round >= 1; round--)
        for (var board = 1; board <= 12; board++)
          _summary(
            id: 'blitz-$round-$board',
            roundLabel: 'R$round',
            roundName: 'Round $round',
            roundId: 'blitz-$round',
            tourId: 'blitz',
            boardNumber: board,
            roundStartsAt: DateTime.utc(2026, 11, 10, 18, round * 5),
            blackPlayer: 'Blitz Round $round Board $board',
          ),
    ];
    await tester.pumpWidget(
      _wrap(
        BoardTabGameArgs(
          gameId: 'group-8-1',
          pgn: '1. e4 e5 *',
          label: 'Combined',
          whiteName: 'White',
          blackName: 'Black',
          tournamentTitle: 'Combined',
          eventGames: games,
          gameListSelectedId: 'group-8-1',
        ),
        overrides: [isTeamEventProvider.overrideWith((ref, id) => false)],
      ),
    );
    await tester.pump();
    await tester.tap(find.text('Round 8').first);
    await tester.pump();
    expect(
      tester
          .widget<Scrollbar>(find.byType(Scrollbar).first)
          .controller!
          .position
          .maxScrollExtent,
      greaterThan(0),
    );
    final firstRound = find.byKey(
      const ValueKey<String>('rail-header-round-name:round 1@2026-11-11'),
    );
    await tester.scrollUntilVisible(
      firstRound,
      200,
      scrollable: _roundRailScroll(),
      maxScrolls: 10,
    );
    expect(firstRound, findsOneWidget);
    await tester.tap(
      find.descendant(of: firstRound, matching: find.text('Round 1')),
    );
    await tester.pump();
    await tester.scrollUntilVisible(
      find.text('Group Round 1 Board 1'),
      150,
      scrollable: _roundRailScroll(),
      maxScrolls: 10,
    );
    expect(find.text('Group Round 1 Board 1'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Round 10'),
      200,
      scrollable: _roundRailScroll(),
      maxScrolls: 15,
    );
    expect(find.text('Round 10'), findsOneWidget);
    final lastBlitz = find.byKey(
      const ValueKey<String>('rail-header-round-name:round 1@2026-11-10'),
    );
    await tester.scrollUntilVisible(
      lastBlitz,
      200,
      scrollable: _roundRailScroll(),
      maxScrolls: 15,
    );
    expect(lastBlitz, findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'event rail replaces repeated title with Games and Standings tabs',
    (tester) async {
      await tester.pumpWidget(
        _wrap(
          BoardTabGameArgs(
            gameId: 'rail-tab-game',
            pgn: '1. e4 e5 *',
            label: 'Rail tab game',
            whiteName: 'White',
            blackName: 'Black',
            tournamentTitle: 'Repeated Event Title',
            eventGames: [
              _summary(
                id: 'rail-tab-game',
                roundLabel: 'Round 11',
                boardNumber: 45,
                status: GameStatus.ongoing,
                hasStarted: true,
                lastMoveTime: DateTime.now(),
              ),
            ],
            gameListSelectedId: 'rail-tab-game',
          ),
        ),
      );
      await tester.pump();

      expect(find.text('Games'), findsOneWidget);
      expect(find.text('Standings'), findsOneWidget);
      expect(find.text('Repeated Event Title'), findsNothing);
      expect(
        find.byKey(const Key('event-rail-live-first-toggle')),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(const Key('event-rail-live-first-toggle')),
          matching: find.byType(LiveFirstMark),
        ),
        findsOneWidget,
        reason: 'The rail wears the same Live first mark as every list.',
      );

      await tester.tap(find.text('Standings'));
      await tester.pump(const Duration(milliseconds: 250));

      expect(find.text('No standings published yet.'), findsOneWidget);
      expect(find.text('Round 11'), findsNothing);
    },
  );

  test(
    'event rail standings use team rows when the boards are a team event',
    () {
      expect(
        eventRailShowsTeamStandings(
          officialTeamEvent: true,
          games: const <TournamentGameSummary>[],
        ),
        isTrue,
      );
      expect(
        eventRailShowsTeamStandings(
          officialTeamEvent: false,
          games: [
            _summary(
              id: 'board-1',
              roundLabel: 'Round 1',
              whiteTeam: 'India',
              blackTeam: 'Norway',
            ),
            _summary(
              id: 'board-2',
              roundLabel: 'Round 1',
              whiteTeam: 'Norway',
              blackTeam: 'India',
            ),
          ],
        ),
        isTrue,
      );
      expect(
        eventRailGamesLookLikeTeamEvent([
          _summary(id: 'board-1', roundLabel: 'Round 1'),
          _summary(id: 'board-2', roundLabel: 'Round 1'),
          _summary(
            id: 'board-3',
            roundLabel: 'Round 1',
            whiteTeam: 'India',
            blackTeam: 'Norway',
          ),
        ]),
        isFalse,
      );
      expect(
        eventRailShowsTeamStandings(
          officialTeamEvent: false,
          games: [_summary(id: 'board-1', roundLabel: 'Round 1')],
        ),
        isFalse,
      );
    },
  );

  testWidgets('video is separate and above the Games and Standings tabs', (
    tester,
  ) async {
    final playerHeight = ValueNotifier<double>(50);
    addTearDown(playerHeight.dispose);
    const playerKey = ValueKey('fixture-dock-player');
    await tester.pumpWidget(
      _wrap(
        BoardTabGameArgs(
          gameId: 'game-14',
          pgn: '1. e4 e5 *',
          label: 'Game 14',
          whiteName: 'White Player',
          blackName: 'Black Player',
          tournamentTitle: 'Dock event',
          eventGames: [
            for (var i = 1; i <= 20; i++)
              _summary(
                id: 'game-$i',
                roundLabel: 'Round $i',
                whitePlayer: 'Player $i',
              ),
          ],
          gameListSelectedId: 'game-14',
        ),
        buildPlayer: (heightBudget) {
          expect(heightBudget, 310);
          return ValueListenableBuilder<double>(
            valueListenable: playerHeight,
            builder: (_, height, _) => SizedBox(key: playerKey, height: height),
          );
        },
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    final player = find.byKey(playerKey);
    final selected = find.text('Player 14');
    expect(
      player,
      findsOneWidget,
      reason: 'only the left dock owns the player',
    );
    expect(
      tester.getRect(player).bottom,
      lessThan(tester.getRect(find.text('Standings')).top),
    );
    final scroll = _roundRailScroll();
    final initialScroll = tester.getRect(scroll);
    expect(tester.getRect(player).bottom, lessThanOrEqualTo(initialScroll.top));
    final originalPlayer = tester.element(player);

    playerHeight.value = 250;
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.getRect(scroll).top, greaterThan(initialScroll.top));
    expect(tester.getRect(scroll).height, greaterThan(250));
    await tester.pump(const Duration(milliseconds: 300));
    expect(
      selected.hitTestable(),
      findsOneWidget,
      reason: tester
          .widgetList<Text>(find.byType(Text))
          .map((text) => text.data)
          .whereType<String>()
          .join(' / '),
    );

    await tester.tap(find.text('Standings'));
    await tester.pump(const Duration(milliseconds: 250));
    expect(tester.element(player), same(originalPlayer));
  });

  testWidgets('event rail Standings tab shows team standings for team events', (
    tester,
  ) async {
    await tester.pumpWidget(
      _wrap(
        BoardTabGameArgs(
          gameId: 'team-board-1',
          pgn: '1. e4 e5 *',
          label: 'Team board',
          whiteName: 'Gukesh D',
          blackName: 'Carlsen, Magnus',
          tournamentTitle: 'Olympiad Open',
          eventGames: [
            _summary(
              id: 'team-board-1',
              roundLabel: 'Round 1',
              whitePlayer: 'Gukesh D',
              blackPlayer: 'Carlsen, Magnus',
              whiteTeam: 'India',
              blackTeam: 'Norway',
              boardNumber: 1,
              status: GameStatus.ongoing,
              hasStarted: true,
              lastMoveTime: DateTime.now(),
            ),
            _summary(
              id: 'team-board-2',
              roundLabel: 'Round 1',
              whitePlayer: 'Erigaisi',
              blackPlayer: 'Caruana',
              whiteTeam: 'India',
              blackTeam: 'USA',
              boardNumber: 2,
              status: GameStatus.draw,
              hasStarted: true,
              lastMoveTime: DateTime.now(),
            ),
          ],
          gameListSelectedId: 'team-board-1',
        ),
      ),
    );
    await tester.pump();

    await tester.tap(find.text('Standings'));
    await tester.pump(const Duration(milliseconds: 250));

    expect(find.text('Gukesh D'), findsNothing);
    expect(find.text('No standings published yet.'), findsNothing);
    expect(
      find.text('Team standings appear here once pairings are published.'),
      findsOneWidget,
    );
  });

  testWidgets(
    'live-first toggle keeps live boards above finished board order',
    (tester) async {
      final now = DateTime.now();
      TournamentGameSummary board(int number, {required GameStatus status}) =>
          _summary(
            id: 'board-$number',
            roundLabel: 'Round 11',
            boardNumber: number,
            whitePlayer: 'White $number',
            blackPlayer: 'Black $number',
            status: status,
            hasStarted: true,
            lastMoveTime: now,
          );

      await tester.pumpWidget(
        _wrap(
          BoardTabGameArgs(
            gameId: 'board-43',
            pgn: '1. e4 e5 *',
            label: 'Board 43',
            whiteName: 'White 43',
            blackName: 'Black 43',
            tournamentTitle: 'Event',
            eventGames: [
              board(45, status: GameStatus.draw),
              board(44, status: GameStatus.ongoing),
              board(43, status: GameStatus.ongoing),
              board(42, status: GameStatus.draw),
              board(1, status: GameStatus.draw),
            ],
            gameListSelectedId: 'board-43',
          ),
        ),
      );
      await tester.pump();

      await tester.tap(find.byKey(const Key('event-rail-live-first-toggle')));
      await tester.pump(const Duration(milliseconds: 400));

      final orderedWhites = <String>[
        'White 43',
        'White 44',
        'White 1',
        'White 42',
        'White 45',
      ];
      final yPositions = [
        for (final name in orderedWhites) tester.getCenter(find.text(name)).dy,
      ];
      expect(yPositions, orderedEquals(yPositions.toList()..sort()));
    },
  );

  testWidgets('event rail stacks players and replaces LIVE with both clocks', (
    tester,
  ) async {
    await tester.pumpWidget(
      _wrap(
        BoardTabGameArgs(
          gameId: 'live-game-1',
          pgn: '1. e4 e5 *',
          label: 'Live game',
          whiteName: 'White',
          blackName: 'Black',
          tournamentTitle: 'Brasov Grand Prix Classic 2026',
          eventGames: [
            _summary(
              id: 'live-game-1',
              roundLabel: 'Round 5',
              whitePlayer: 'White',
              blackPlayer: 'Black',
              roundStartsAt: DateTime.now().subtract(const Duration(hours: 2)),
              lastMoveTime: DateTime.now().subtract(const Duration(minutes: 1)),
              status: GameStatus.ongoing,
              fen:
                  'rnbqkbnr/pppp1ppp/8/4p3/4P3/8/PPPP1PPP/RNBQKBNR w KQkq - 0 2',
              whiteClockSeconds: 459,
              blackClockSeconds: 417,
            ),
          ],
          gameListSelectedId: 'live-game-1',
        ),
      ),
    );
    await tester.pump();

    expect(find.text('LIVE'), findsNothing);
    expect(find.text('06:57'), findsOneWidget);
    final clocks =
        tester
            .widgetList<AtomicCountdownText>(find.byType(AtomicCountdownText))
            .toList();
    expect(clocks, hasLength(2));
    expect(clocks.map((clock) => clock.clockSeconds), [459, 417]);
    expect(clocks.where((clock) => clock.isActive), hasLength(1));
    expect(
      find.ancestor(
        of: find.byType(AtomicCountdownText),
        matching: find.byWidgetPredicate(
          (widget) =>
              widget is Align && widget.alignment == Alignment.centerRight,
        ),
      ),
      findsNWidgets(2),
    );
    expect(
      tester
          .getCenter(find.byKey(const Key('event-game-live-game-1-white-line')))
          .dy,
      lessThan(
        tester
            .getCenter(
              find.byKey(const Key('event-game-live-game-1-black-line')),
            )
            .dy,
      ),
    );

    final liveDots =
        tester.widgetList<Container>(find.byType(Container)).where((container) {
          final decoration = container.decoration;
          final constraints = container.constraints;
          if (decoration is! BoxDecoration || constraints == null) {
            return false;
          }
          final size = constraints.biggest;
          return decoration.shape == BoxShape.circle &&
              size.width == size.height &&
              (size.width == 5 || size.width == 6);
        }).toList();
    expect(liveDots, isEmpty);
  });

  testWidgets(
    'event rail keeps trusted clocks visible outside the live activity window',
    (tester) async {
      await tester.pumpWidget(
        _wrap(
          BoardTabGameArgs(
            gameId: 'quiet-live-game',
            pgn: '1. e4 e5 *',
            label: 'Quiet live game',
            whiteName: 'Cieslak, P',
            blackName: 'Sanal, V',
            tournamentTitle: 'Turkish League 2026',
            eventGames: [
              _summary(
                id: 'quiet-live-game',
                roundLabel: 'Round 12',
                whitePlayer: 'Cieslak, P',
                blackPlayer: 'Sanal, V',
                lastMoveTime: DateTime.now().subtract(const Duration(hours: 3)),
                status: GameStatus.ongoing,
                fen:
                    'rnbqkbnr/pppp1ppp/8/4p3/4P3/8/PPPP1PPP/RNBQKBNR w KQkq - 0 2',
                whiteClockSeconds: 591,
                blackClockSeconds: 1353,
              ),
            ],
            gameListSelectedId: 'quiet-live-game',
          ),
        ),
      );
      await tester.pump();

      expect(find.text('09:51'), findsOneWidget);
      expect(find.text('22:33'), findsOneWidget);
      final clocks =
          tester
              .widgetList<AtomicCountdownText>(find.byType(AtomicCountdownText))
              .toList();
      expect(clocks, hasLength(2));
      expect(clocks.map((clock) => clock.clockSeconds), [591, 1353]);
      expect(clocks.where((clock) => clock.isActive), isEmpty);
    },
  );

  testWidgets(
    'event rail shows trusted clocks when list-row live metadata is incomplete',
    (tester) async {
      await tester.pumpWidget(
        _wrap(
          BoardTabGameArgs(
            gameId: 'incomplete-live-metadata',
            pgn: '1. e4 e5 *',
            label: 'Hydrated board game',
            whiteName: 'Cieslak, P',
            blackName: 'Sanal, V',
            tournamentTitle: 'Turkish League 2026',
            eventGames: [
              _summary(
                id: 'incomplete-live-metadata',
                roundLabel: 'Round 12',
                whitePlayer: 'Cieslak, P',
                blackPlayer: 'Sanal, V',
                status: GameStatus.unknown,
                hasStarted: false,
                lastMoveTime: null,
                pgn: '1. e4 e5 *',
                fen:
                    'rnbqkbnr/pppp1ppp/8/4p3/4P3/8/PPPP1PPP/RNBQKBNR w KQkq - 0 2',
                whiteClockSeconds: 591,
                blackClockSeconds: 1353,
              ),
            ],
            gameListSelectedId: 'incomplete-live-metadata',
          ),
        ),
      );
      await tester.pump();

      expect(find.text('09:51'), findsOneWidget);
      expect(find.text('22:33'), findsOneWidget);
      final clocks = tester.widgetList<AtomicCountdownText>(
        find.byType(AtomicCountdownText),
      );
      expect(clocks, hasLength(2));
      expect(clocks.where((clock) => clock.isActive), isEmpty);
    },
  );

  testWidgets('event rail keeps hour clocks on one right-aligned line', (
    tester,
  ) async {
    await tester.pumpWidget(
      _wrap(
        BoardTabGameArgs(
          gameId: 'hour-clock-game',
          pgn: '1. e4 e5 *',
          label: 'Hour clock game',
          whiteName: 'White',
          blackName: 'Black',
          tournamentTitle: 'Event',
          eventGames: [
            _summary(
              id: 'hour-clock-game',
              roundLabel: 'Round 1',
              status: GameStatus.ongoing,
              whiteClockSeconds: 3758,
              blackClockSeconds: 3661,
            ),
          ],
          gameListSelectedId: 'hour-clock-game',
        ),
      ),
    );
    await tester.pump();

    final clockText = find.text('01:02:38');
    final trailing = find.byKey(
      const Key('event-game-hour-clock-game-white-trailing'),
    );
    expect(clockText, findsOneWidget);
    expect(tester.getSize(clockText).height, lessThan(20));
    expect(tester.getSize(trailing).width, 64);
    expect(
      tester.getTopRight(clockText).dx,
      closeTo(tester.getTopRight(trailing).dx, 0.5),
    );
  });

  testWidgets(
    'narrow event rail keeps result visible and shrinks player name',
    (tester) async {
      await tester.pumpWidget(
        _wrap(
          BoardTabGameArgs(
            gameId: 'narrow-result-game',
            pgn: '1. e4 e5 1-0',
            label: 'Narrow result game',
            whiteName: 'Very Long White Player Name',
            blackName: 'Very Long Black Player Name',
            tournamentTitle: 'Event',
            eventGames: [
              _summary(
                id: 'narrow-result-game',
                roundLabel: 'Round 1',
                whitePlayer: 'Very Long White Player Name',
                blackPlayer: 'Very Long Black Player Name',
                whiteRating: 2875,
                blackRating: 2764,
                status: GameStatus.whiteWins,
              ),
            ],
            gameListSelectedId: 'narrow-result-game',
          ),
          railWidth: 220,
        ),
      );
      await tester.pump();

      final trailing = find.byKey(
        const Key('event-game-narrow-result-game-white-trailing'),
      );
      expect(find.text('1'), findsOneWidget);
      expect(find.text('Very Long White Player Name'), findsOneWidget);
      expect(find.text('2875'), findsNothing);
      expect(find.text('2764'), findsNothing);
      expect(tester.getSize(trailing).width, 64);
      expect(tester.getTopRight(trailing).dx, lessThanOrEqualTo(220));
    },
  );

  testWidgets('event rail title has no decorative primary bar', (tester) async {
    await tester.pumpWidget(
      _wrap(
        BoardTabGameArgs(
          gameId: 'event-game-1',
          pgn: '1. e4 e5 ½-½',
          label: 'Event game',
          whiteName: 'White',
          blackName: 'Black',
          tournamentTitle: 'Esports World Cup 2026',
          eventGames: [_summary(id: 'event-game-1', roundLabel: 'Round 1')],
          gameListSelectedId: 'event-game-1',
        ),
      ),
    );
    await tester.pump();

    final accentBars = tester
        .widgetList<Container>(find.byType(Container))
        .where((container) {
          final decoration = container.decoration;
          final constraints = container.constraints;
          if (decoration is! BoxDecoration || constraints == null) return false;
          return constraints.biggest == const Size(4, 20) &&
              decoration.color == kPrimaryColor;
        });
    expect(accentBars, isEmpty);
  });

  testWidgets('event rail draws a thin divider between games', (tester) async {
    await tester.pumpWidget(
      _wrap(
        BoardTabGameArgs(
          gameId: 'divider-game-1',
          pgn: '1. e4 e5 *',
          label: 'Event game',
          whiteName: 'White 1',
          blackName: 'Black 1',
          tournamentTitle: 'Event',
          eventGames: [
            _summary(
              id: 'divider-game-1',
              roundLabel: 'Round 1',
              whitePlayer: 'White 1',
              blackPlayer: 'Black 1',
            ),
            _summary(
              id: 'divider-game-2',
              roundLabel: 'Round 1',
              whitePlayer: 'White 2',
              blackPlayer: 'Black 2',
            ),
          ],
          gameListSelectedId: 'divider-game-1',
        ),
      ),
    );
    await tester.pump();

    final gameTable = tester.widget<Table>(
      find.ancestor(
        of: find.byKey(const Key('event-game-divider-game-1-white-line')),
        matching: find.byType(Table),
      ),
    );
    final firstDecoration =
        gameTable.children.first.decoration! as BoxDecoration;
    final firstBorder = firstDecoration.border! as Border;
    expect(firstDecoration.gradient, isA<LinearGradient>());
    expect(firstBorder.left, BorderSide.none);
    expect(firstBorder.bottom.color, kDividerColor);
    expect(firstBorder.bottom.width, 1);

    final lastDecoration = gameTable.children.last.decoration! as BoxDecoration;
    final lastBorder = lastDecoration.border! as Border;
    expect(lastBorder.bottom, BorderSide.none);
  });

  testWidgets('event rail player identity uses readable compact sizing', (
    tester,
  ) async {
    await tester.pumpWidget(
      _wrap(
        BoardTabGameArgs(
          gameId: 'event-game-1',
          pgn: '1. e4 e5 ½-½',
          label: 'Event game',
          whiteName: 'Abdusattorov, Nodirbek',
          blackName: 'Praggnanandhaa, R',
          tournamentTitle: 'Event',
          eventGames: [
            _summary(
              id: 'event-game-1',
              roundLabel: 'Round 1',
              whitePlayer: 'Abdusattorov, Nodirbek',
              blackPlayer: 'Praggnanandhaa, R',
              whiteFederation: 'UZB',
              blackFederation: 'IND',
              whiteTitle: 'GM',
              blackTitle: 'GM',
              whiteRating: 2762,
              blackRating: 2673,
            ),
          ],
          gameListSelectedId: 'event-game-1',
        ),
      ),
    );
    await tester.pump();

    final flags =
        tester
            .widgetList<BackfilledFederationFlag>(
              find.byType(BackfilledFederationFlag),
            )
            .toList();
    expect(flags, hasLength(2));
    expect(flags.map((flag) => flag.width), everyElement(16));
    expect(flags.map((flag) => flag.height), everyElement(11));
    expect(
      tester.widget<Text>(find.text('Abdusattorov,N')).style?.fontSize,
      12.5,
    );
    expect(tester.widget<Text>(find.text('2762')).style?.fontSize, 11);
    expect(
      tester
          .widgetList<Text>(find.text('GM'))
          .map((text) => text.style?.fontSize),
      everyElement(10.5),
    );
  });

  testWidgets(
    'event rail uses neutral placeholders when clocks are unavailable',
    (tester) async {
      await tester.pumpWidget(
        _wrap(
          BoardTabGameArgs(
            gameId: 'event-game-1',
            pgn: '1. e4 e5 *',
            label: 'Event game',
            whiteName: 'White',
            blackName: 'Black',
            tournamentTitle: 'Event',
            eventGames: [
              _summary(
                id: 'event-game-1',
                roundLabel: 'Round 1',
                status: GameStatus.ongoing,
              ),
            ],
            gameListSelectedId: 'event-game-1',
          ),
        ),
      );
      await tester.pump();

      expect(find.text('--:--'), findsNWidgets(2));
      expect(find.text('1'), findsNothing);
      expect(find.text('0'), findsNothing);
      final clocks =
          tester
              .widgetList<AtomicCountdownText>(find.byType(AtomicCountdownText))
              .toList();
      expect(clocks, hasLength(2));
      expect(clocks.map((clock) => clock.clockSeconds), everyElement(isNull));
      expect(clocks.where((clock) => clock.isActive), isEmpty);
    },
  );

  testWidgets(
    'event rail shows results instead of clocks after the game finishes',
    (tester) async {
      await tester.pumpWidget(
        _wrap(
          BoardTabGameArgs(
            gameId: 'finished-clock-game',
            pgn: '1. e4 e5 1-0',
            label: 'Finished clock game',
            whiteName: 'White',
            blackName: 'Black',
            tournamentTitle: 'Event',
            eventGames: [
              _summary(
                id: 'finished-clock-game-white',
                roundLabel: 'Round 1',
                status: GameStatus.whiteWins,
                whiteClockSeconds: 99,
                blackClockSeconds: 43,
              ),
              _summary(
                id: 'finished-clock-game-black',
                roundLabel: 'Round 1',
                status: GameStatus.blackWins,
                whiteClockSeconds: 88,
                blackClockSeconds: 32,
              ),
              _summary(
                id: 'finished-clock-game-draw',
                roundLabel: 'Round 1',
                status: GameStatus.draw,
                whiteClockSeconds: 77,
                blackClockSeconds: 21,
              ),
            ],
            gameListSelectedId: 'finished-clock-game-white',
          ),
        ),
      );
      await tester.pump();

      expect(find.text('01:39'), findsNothing);
      expect(find.text('00:43'), findsNothing);
      expect(find.text('1'), findsNWidgets(2));
      expect(find.text('0'), findsNWidgets(2));
      expect(find.text('½'), findsNWidgets(2));
      expect(find.byType(AtomicCountdownText), findsNothing);

      Color resultColor(String gameId, String side, String result) {
        final resultText = find.descendant(
          of: find.byKey(Key('event-game-$gameId-$side-line')),
          matching: find.text(result),
        );
        expect(resultText, findsOneWidget);
        return tester.widget<Text>(resultText).style!.color!;
      }

      expect(
        resultColor('finished-clock-game-white', 'white', '1'),
        kPrimaryColor,
      );
      expect(resultColor('finished-clock-game-white', 'black', '0'), kRedColor);
      expect(resultColor('finished-clock-game-black', 'white', '0'), kRedColor);
      expect(
        resultColor('finished-clock-game-black', 'black', '1'),
        kPrimaryColor,
      );
      expect(
        resultColor('finished-clock-game-draw', 'white', '½'),
        kLightGreyColor,
      );
      expect(
        resultColor('finished-clock-game-draw', 'black', '½'),
        kLightGreyColor,
      );
    },
  );

  testWidgets('live round shows canonical start time without status chip', (
    tester,
  ) async {
    final startsAt = DateTime.now().subtract(const Duration(hours: 2));
    await tester.pumpWidget(
      _wrap(
        BoardTabGameArgs(
          gameId: 'live-game-1',
          pgn: '1. e4 e5 *',
          label: 'Live game',
          whiteName: 'White',
          blackName: 'Black',
          tournamentTitle: 'Event',
          eventGames: [
            _summary(
              id: 'live-game-1',
              roundLabel: 'Round 1',
              roundStartsAt: startsAt,
              lastMoveTime: DateTime.now().subtract(const Duration(minutes: 1)),
              status: GameStatus.ongoing,
            ),
          ],
          gameListSelectedId: 'live-game-1',
        ),
      ),
    );
    await tester.pump();

    expect(find.text('LIVE'), findsNothing);
    expect(find.text(TimeUtils.formatRoundDateTime(startsAt)), findsOneWidget);
  });

  testWidgets('upcoming round uses the canonical start time', (tester) async {
    final startsAt = DateTime(2030, 8, 12, 9, 40);
    await tester.pumpWidget(
      _wrap(
        BoardTabGameArgs(
          gameId: 'upcoming-game-1',
          pgn: '*',
          label: 'Upcoming game',
          whiteName: 'White',
          blackName: 'Black',
          tournamentTitle: 'Event',
          eventGames: [
            _summary(
              id: 'upcoming-game-1',
              roundLabel: 'Round 2',
              pgn: '*',
              status: GameStatus.unknown,
              hasStarted: false,
              roundStartsAt: startsAt,
            ),
          ],
          gameListSelectedId: 'upcoming-game-1',
        ),
      ),
    );
    await tester.pump();

    expect(find.text('SOON'), findsNothing);
    expect(find.text(TimeUtils.formatRoundDateTime(startsAt)), findsOneWidget);
  });

  testWidgets('event rail omits ongoing status chip text', (tester) async {
    await tester.pumpWidget(
      _wrap(
        BoardTabGameArgs(
          gameId: 'event-game-1',
          pgn: '1. e4 e5 *',
          label: 'Event game',
          whiteName: 'White',
          blackName: 'Black',
          tournamentTitle: 'Naroditsky Memorial',
          eventGames: [
            _summary(
              id: 'event-game-1',
              roundLabel: 'Round 7',
              // Started ~2h ago so the derived round status is deterministically
              // `ongoing` (within the rolling 24h window); a fixed past date
              // would age into `completed` and stop exercising the suppression.
              roundStartsAt: DateTime.now().subtract(const Duration(hours: 2)),
              status: GameStatus.unknown,
              hasStarted: false,
              pgn: '1. e4 e5 *',
            ),
          ],
          gameListSelectedId: 'event-game-1',
        ),
      ),
    );
    await tester.pump();

    expect(find.text('Round 7'), findsOneWidget);
    expect(find.text('ONGOING'), findsNothing);
  });

  test('event rail range selection follows visible row order', () {
    final games = [
      _summary(id: 'game-1', roundLabel: 'R1'),
      _summary(id: 'game-2', roundLabel: 'R1'),
      _summary(id: 'game-3', roundLabel: 'R1'),
      _summary(id: 'game-4', roundLabel: 'R1'),
    ];

    expect(
      eventRailRangeSelectionIds(
        orderedGames: games,
        anchorGameId: 'game-2',
        targetGameId: 'game-4',
      ),
      ['game-2', 'game-3', 'game-4'],
    );
    expect(
      eventRailRangeSelectionIds(
        orderedGames: games,
        anchorGameId: 'game-3',
        targetGameId: 'game-1',
      ),
      ['game-1', 'game-2', 'game-3'],
    );
    expect(
      eventRailRangeSelectionIds(
        orderedGames: [games[0], games[3]],
        anchorGameId: 'game-1',
        targetGameId: 'game-4',
      ),
      ['game-1', 'game-4'],
    );

    final gamesAcrossRounds = [
      _summary(id: 'round-1-game-1', roundLabel: 'Round 1'),
      _summary(id: 'round-1-game-2', roundLabel: 'Round 1'),
      _summary(id: 'round-2-game-1', roundLabel: 'Round 2'),
      _summary(id: 'round-2-game-2', roundLabel: 'Round 2'),
    ];
    expect(
      eventRailRangeSelectionIds(
        orderedGames: gamesAcrossRounds,
        anchorGameId: 'round-1-game-2',
        targetGameId: 'round-2-game-2',
      ),
      ['round-1-game-2', 'round-2-game-1', 'round-2-game-2'],
    );
  });

  test('event rail copy selection preserves highlighted row order', () {
    final games = [
      _summary(id: 'game-1', roundLabel: 'R1'),
      _summary(id: 'game-2', roundLabel: 'R1'),
      _summary(id: 'game-3', roundLabel: 'R1'),
    ];

    expect(
      eventRailGamesForCopy(
        orderedGames: games,
        selectedIds: {'game-1', 'game-3'},
        highlightedGameId: 'game-3',
        selectedGameId: 'game-1',
      ).map((game) => game.id),
      ['game-1', 'game-3'],
    );

    expect(
      eventRailGamesForCopy(
        orderedGames: games,
        selectedIds: const <String>{},
        highlightedGameId: 'game-2',
        selectedGameId: 'game-1',
      ).map((game) => game.id),
      ['game-2'],
    );
  });

  test('player event card rail can preserve source game order', () {
    final sourceOrder = [1, 2, 3, 4, 5, 6, 7, 8, 9, 10];
    final timestampOrder = [8, 5, 3, 1, 10, 9, 7, 6, 4, 2];
    final rankByRound = <int, int>{
      for (var i = 0; i < timestampOrder.length; i++)
        timestampOrder[i]: timestampOrder.length - i,
    };
    final games = [
      for (final round in sourceOrder)
        _summary(
          id: 'round-$round',
          roundLabel: 'Round $round',
          roundStartsAt: DateTime.now().subtract(
            Duration(days: 30, hours: 24 - rankByRound[round]!),
          ),
        ),
    ];

    expect(eventRailOrderedIdsForTesting(games, preserveInputOrder: true), [
      for (final round in sourceOrder) 'round-$round',
    ]);
    // Mobile `sortRoundsForDisplay` parity: all rounds completed and named
    // "Round N", so the started rounds order by round number descending
    // (focus round = most recent by that same order).
    expect(eventRailOrderedIdsForTesting(games), [
      for (final round in sourceOrder.reversed) 'round-$round',
    ]);
  });

  test('event rail orders rounds like the web games rail', () {
    final now = DateTime.now();
    final games = [
      // Round 5 — tomorrow, resolved pairings without moves → pairing-only,
      // pinned to the top with boards ascending.
      _summary(
        id: 'r5-g1',
        roundLabel: 'Round 5',
        roundStartsAt: now.add(const Duration(days: 1)),
        pgn: '',
        status: GameStatus.ongoing,
        hasStarted: true,
        lastMoveTime: now.add(const Duration(days: 1)),
        boardNumber: 2,
      ),
      _summary(
        id: 'r5-g2',
        roundLabel: 'Round 5',
        roundStartsAt: now.add(const Duration(days: 1)),
        pgn: '',
        status: GameStatus.ongoing,
        hasStarted: true,
        lastMoveTime: now.add(const Duration(days: 1)),
        boardNumber: 1,
      ),
      // Round 6 — later this week but all "?" placeholder pairings → hidden,
      // even though the pre-created rows claim to be ongoing.
      _summary(
        id: 'r6-g1',
        roundLabel: 'Round 6',
        roundStartsAt: now.add(const Duration(days: 2)),
        whitePlayer: '?',
        blackPlayer: '?',
        pgn: '',
        status: GameStatus.ongoing,
        hasStarted: true,
      ),
      // Round 4 — live right now → first started round beneath Round 5.
      _summary(
        id: 'r4-g1',
        roundLabel: 'Round 4',
        roundStartsAt: now.subtract(const Duration(hours: 1)),
        status: GameStatus.ongoing,
        hasStarted: true,
        lastMoveTime: now.subtract(const Duration(minutes: 5)),
      ),
      // Rounds 3, 2, and 1 — played, newest first below the focus round.
      _summary(
        id: 'r3-g1',
        roundLabel: 'Round 3',
        roundStartsAt: now.subtract(const Duration(days: 1)),
        status: GameStatus.whiteWins,
      ),
      _summary(
        id: 'r2-g1',
        roundLabel: 'Round 2',
        roundStartsAt: now.subtract(const Duration(days: 2)),
        status: GameStatus.draw,
      ),
      _summary(
        id: 'r1-g1',
        roundLabel: 'Round 1',
        roundStartsAt: now.subtract(const Duration(days: 3)),
        status: GameStatus.whiteWins,
      ),
    ];

    final groups = eventRailRoundGroupsForTesting(games);

    expect(groups.map((group) => group.title).toList(), [
      'Round 5',
      'Round 4',
      'Round 3',
      'Round 2',
      'Round 1',
    ]);
    expect(groups[1].status, 'live');
    expect(groups.first.status, 'upcoming');
    expect(groups.first.pairingOnly, isTrue);
    expect(groups.first.gameIds, ['r5-g2', 'r5-g1']);
    expect(
      groups.skip(2).map((group) => group.status),
      everyElement('completed'),
    );
  });

  test('event rail groups team rounds into matchups with running scores', () {
    final started = DateTime.now().subtract(const Duration(hours: 2));
    final games = [
      _summary(
        id: 'ab-b1',
        roundLabel: 'Round 1',
        roundStartsAt: started,
        whitePlayer: 'Player A1',
        blackPlayer: 'Player B1',
        whiteTeam: 'Alpha',
        blackTeam: 'Beta',
        status: GameStatus.whiteWins,
        boardNumber: 1,
      ),
      // Colors swap on board 2; the matchup still folds into Alpha vs Beta.
      _summary(
        id: 'ab-b2',
        roundLabel: 'Round 1',
        roundStartsAt: started,
        whitePlayer: 'Player B2',
        blackPlayer: 'Player A2',
        whiteTeam: 'Beta',
        blackTeam: 'Alpha',
        status: GameStatus.draw,
        boardNumber: 2,
      ),
      _summary(
        id: 'cd-b1',
        roundLabel: 'Round 1',
        roundStartsAt: started,
        whitePlayer: 'Player C1',
        blackPlayer: 'Player D1',
        whiteTeam: 'Gamma',
        blackTeam: 'Delta',
        status: GameStatus.blackWins,
        boardNumber: 1,
      ),
      _summary(
        id: 'cd-b2',
        roundLabel: 'Round 1',
        roundStartsAt: started,
        whitePlayer: 'Player C2',
        blackPlayer: 'Player D2',
        whiteTeam: 'Gamma',
        blackTeam: 'Delta',
        status: GameStatus.ongoing,
        hasStarted: true,
        boardNumber: 2,
      ),
    ];

    final segments = eventRailRoundSegmentsForTesting(games);

    expect(segments.map((segment) => segment.title).toList(), [
      'Alpha vs Beta',
      'Gamma vs Delta',
    ]);
    expect(segments[0].score, '1½–½');
    expect(segments[0].gameIds, ['ab-b1', 'ab-b2']);
    expect(segments[1].score, '0–1');
    expect(segments[1].gameIds, ['cd-b1', 'cd-b2']);
  });

  test('event rail collapse-all also collapses matchups loaded later', () {
    const initial = (collapseNewMatchups: false, exceptions: <String>{});
    final collapsed = eventRailMatchupStateAfterToggleAll(
      state: initial,
      matchupIds: const ['round-1:alpha|beta', 'round-1:gamma|delta'],
    );
    expect(collapsed.collapseNewMatchups, isTrue);
    expect(
      eventRailMatchupIsExpanded(
        state: collapsed,
        matchupId: 'round-1:newly-loaded',
      ),
      isFalse,
    );

    final expanded = eventRailMatchupStateAfterToggleAll(
      state: collapsed,
      matchupIds: const ['round-1:alpha|beta', 'round-1:gamma|delta'],
    );
    expect(expanded.collapseNewMatchups, isFalse);
    expect(
      eventRailMatchupIsExpanded(
        state: expanded,
        matchupId: 'round-1:another-new-matchup',
      ),
      isTrue,
    );
  });

  test('event rail groups knockout stages into per-matchup game lists', () {
    final started = DateTime.now().subtract(const Duration(days: 1));
    TournamentGameSummary stageGame({
      required String id,
      required String roundId,
      required String roundSlug,
      required String white,
      required String black,
      required GameStatus status,
    }) => _summary(
      id: id,
      roundId: roundId,
      roundSlug: roundSlug,
      roundLabel: roundSlug,
      roundName: 'Quarterfinals',
      roundStartsAt: started,
      whitePlayer: white,
      blackPlayer: black,
      status: status,
    );

    final games = [
      stageGame(
        id: 'ab-g2',
        roundId: 'round-qf-2',
        roundSlug: 'game-2',
        white: 'Beck',
        black: 'Adams',
        status: GameStatus.draw,
      ),
      stageGame(
        id: 'ab-g1',
        roundId: 'round-qf-1',
        roundSlug: 'game-1',
        white: 'Adams',
        black: 'Beck',
        status: GameStatus.whiteWins,
      ),
      stageGame(
        id: 'cd-g1',
        roundId: 'round-qf-1',
        roundSlug: 'game-1',
        white: 'Card',
        black: 'Dole',
        status: GameStatus.draw,
      ),
      stageGame(
        id: 'cd-g2',
        roundId: 'round-qf-2',
        roundSlug: 'game-2',
        white: 'Dole',
        black: 'Card',
        status: GameStatus.draw,
      ),
    ];

    final groups = eventRailRoundGroupsForTesting(games);
    expect(groups, hasLength(1));
    expect(groups.single.title, 'Quarterfinals');

    final segments = eventRailRoundSegmentsForTesting(games);
    expect(segments, hasLength(2));
    expect(segments[0].title, 'Adams vs Beck');
    expect(segments[0].score, '1½–½');
    expect(segments[0].gameIds, ['ab-g1', 'ab-g2']);
    expect(segments[1].title, 'Card vs Dole');
    expect(segments[1].score, '1–1');
    expect(segments[1].gameIds, ['cd-g1', 'cd-g2']);
  });

  test(
    'event rail merges fresh live tournament games into existing rounds',
    () {
      final cachedRoundStart = DateTime.utc(2026, 6, 20, 12);
      final cached = [
        _summary(
          id: 'round-3-game-1',
          roundLabel: 'R3',
          roundName: 'Round 3',
          roundStartsAt: cachedRoundStart,
        ),
        _summary(
          id: 'round-4-game-1',
          roundLabel: 'R4',
          roundName: 'Round 4',
          roundStartsAt: cachedRoundStart.add(const Duration(hours: 2)),
          status: GameStatus.unknown,
          hasStarted: false,
        ),
      ];
      final fresh = [
        _summary(
          id: 'round-4-game-1',
          roundLabel: 'R4',
          status: GameStatus.ongoing,
          hasStarted: true,
          whiteClockSeconds: 1570,
          blackClockSeconds: 2066,
        ),
        _summary(
          id: 'round-4-game-2',
          roundLabel: 'R4',
          status: GameStatus.ongoing,
          hasStarted: true,
        ),
      ];

      final merged = eventRailMergeFreshEventGamesForTesting(cached, fresh);

      expect(merged.map((game) => game.id), [
        'round-3-game-1',
        'round-4-game-1',
        'round-4-game-2',
      ]);
      final updatedRound4 = merged.singleWhere(
        (game) => game.id == 'round-4-game-1',
      );
      expect(updatedRound4.status, GameStatus.ongoing);
      expect(updatedRound4.hasStarted, isTrue);
      expect(updatedRound4.whiteClockSeconds, 1570);
      expect(updatedRound4.blackClockSeconds, 2066);
      expect(updatedRound4.roundName, 'Round 4');
      expect(
        updatedRound4.roundStartsAt,
        cachedRoundStart.add(const Duration(hours: 2)),
      );
    },
  );

  test(
    'event rail folds completed rounds from the tournament cache into context',
    () {
      final cached = [
        _summary(
          id: 'round-5-game-1',
          roundLabel: 'R5',
          roundName: 'Round 5',
          tourId: 'tour-1',
          status: GameStatus.ongoing,
        ),
      ];
      final fresh = [
        Games(
          id: 'round-5-game-1',
          roundId: 'round-5',
          roundSlug: 'round-5',
          tourId: 'tour-1',
          tourSlug: 'event-2026',
          status: 'D',
          pgn: '1. e4 e5 1/2-1/2',
        ),
        Games(
          id: 'round-6-game-1',
          roundId: 'round-6',
          roundSlug: 'round-6',
          tourId: 'tour-1',
          tourSlug: 'event-2026',
          status: '1-0',
          pgn: '1. d4 d5 2. c4 1-0',
        ),
      ];

      final merged = eventRailMergeTournamentProviderGamesForTesting(
        cached,
        fresh,
      );

      expect(merged.map((game) => game.id), [
        'round-5-game-1',
        'round-6-game-1',
      ]);
      expect(merged[0].status, GameStatus.draw);
      expect(merged[0].roundName, 'Round 5');
      expect(merged[1].status, GameStatus.whiteWins);
      expect(merged[1].roundLabel, 'R6');
    },
  );

  test('event rail uses shown game ids for realtime tournament rows', () {
    final games = [
      _summary(
        id: 'round-5-board-1',
        roundLabel: 'R5',
        tourId: 'tour-1',
        status: GameStatus.ongoing,
      ),
      _summary(
        id: 'round-5-board-2',
        roundLabel: 'R5',
        tourId: 'tour-1',
        status: GameStatus.ongoing,
      ),
    ];

    final keys = eventRailLiveBatchKeysForTesting(
      activeTabId: 'fixture-board',
      games: games,
      isEventRail: true,
      isDatabaseRail: false,
    );

    expect(keys, hasLength(1));
    final key = keys.single;
    expect(key.tourId, isNull);
    expect(key.gameIds, ['round-5-board-1', 'round-5-board-2']);
    expect(key.contains('new-round-board-1'), isFalse);
  });

  test('database rail does not subscribe to live tournament updates', () {
    final keys = eventRailLiveBatchKeysForTesting(
      activeTabId: 'fixture-board',
      games: [_summary(id: 'local-game-1', roundLabel: '2026')],
      isEventRail: false,
      isDatabaseRail: true,
    );

    expect(keys, isEmpty);
  });

  test('event rail chunks ids without shifting membership on finish', () {
    final games = [
      for (var i = 0; i < 26; i++)
        _summary(
          id: 'live-${i.toString().padLeft(2, '0')}',
          roundLabel: 'R5',
          status: GameStatus.ongoing,
        ),
      _summary(id: 'finished-1', roundLabel: 'R5', status: GameStatus.draw),
    ];

    final keys = eventRailLiveBatchKeysForTesting(
      activeTabId: 'fixture-board',
      games: games,
      isEventRail: true,
      isDatabaseRail: false,
    );

    expect(keys, hasLength(2));
    expect(keys[0].gameIds.length, 25);
    expect(keys[1].gameIds, ['finished-1', 'live-25']);
    expect(keys.any((key) => key.contains('finished-1')), isTrue);
  });

  test('event rail copy selection can span rounds', () {
    final games = [
      _summary(id: 'round-1-game-1', roundLabel: 'Round 1'),
      _summary(id: 'round-1-game-2', roundLabel: 'Round 1'),
      _summary(id: 'round-2-game-1', roundLabel: 'Round 2'),
      _summary(id: 'round-2-game-2', roundLabel: 'Round 2'),
    ];

    expect(
      eventRailGamesForCopy(
        orderedGames: games,
        selectedIds: {'round-1-game-2', 'round-2-game-1', 'round-2-game-2'},
        highlightedGameId: 'round-2-game-2',
        selectedGameId: 'round-1-game-2',
      ).map((game) => game.id),
      ['round-1-game-2', 'round-2-game-1', 'round-2-game-2'],
    );
  });

  testWidgets('unnamed database studies have labels and retain row identity', (
    tester,
  ) async {
    final rows = [
      for (var i = 0; i < 2; i++)
        TournamentGameSummary(
          id: 'unnamed-$i',
          name: 'White ? vs Black ?',
          whitePlayer: '?',
          blackPlayer: '?',
          hasPgn: true,
          pgn:
              '[Event "?"]\n[White "?"]\n[Black "?"]\n[Result "*"]\n[ECO "${i == 0 ? 'A18' : 'A68'}"]\n\n1. ${i == 0 ? 'c4' : 'd4'} Nf6 *',
          openingName: i == 0 ? 'A18' : 'A68',
          localPgnSource: TournamentGameLocalPgnSource(
            sourcePath: 'studies.pgn',
            sourceIndex: 1424 + i,
            sourceFileGameCount: 1436,
            title: 'White ? vs Black ?',
          ),
        ),
    ];
    await tester.pumpWidget(
      _wrap(
        BoardTabGameArgs(
          pgn: rows.first.pgn!,
          label: rows.first.name,
          whiteName: '?',
          blackName: '?',
          databaseTitle: 'Studies',
          databaseGames: rows,
          gameListSelectedId: rows.first.id,
        ),
        overrides: [
          currentBroadcastGames,
          retainedLocalPgnHydratorProvider.overrideWithValue(
            (row) async => row,
          ),
        ],
      ),
    );
    await tester.pump();
    expect(find.text('White ?'), findsNWidgets(2));
    expect(find.text('Black ?'), findsNWidgets(2));
    expect(find.textContaining('· Game #'), findsNothing);
    await tester.tap(
      find.byKey(const ValueKey('database-player-white-unnamed-1')),
    );
    await tester.pump(const Duration(milliseconds: 400));
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    final container = ProviderScope.containerOf(
      tester.element(find.byType(EventGamesTable)),
    );
    final opened =
        container.read(boardTabGameArgsByTabIdProvider).values.single;
    expect(opened.gameListSelectedId, rows.last.id);
    expect(opened.librarySaveOrigin?.sourceIndex, 1425);
    expect(opened.librarySaveOrigin?.sourceFileGameCount, 1436);
    expect(opened.whiteName, '?');
    expect(opened.blackName, '?');
    expect(opened.pgn, rows.last.pgn);
    expect(opened.databaseGames.map((e) => e.id), rows.map((e) => e.id));
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    final previous =
        container.read(boardTabGameArgsByTabIdProvider).values.single;
    expect(previous.gameListSelectedId, rows.first.id);
    expect(previous.librarySaveOrigin?.sourceIndex, 1424);
    expect(previous.pgn, rows.first.pgn);
  });

  testWidgets('database games hide the board and round column', (tester) async {
    await tester.pumpWidget(
      _wrap(
        BoardTabGameArgs(
          pgn: '1. d4 d5 *',
          label: 'Database game',
          whiteName: 'White',
          blackName: 'Black',
          databaseTitle: 'My Database',
          databaseGames: [_summary(id: 'db-game-1', roundLabel: 'R9')],
          gameListSelectedId: 'db-game-1',
        ),
      ),
    );
    await tester.pump();

    expect(find.text('My Database'), findsOneWidget);
    expect(find.text('DATABASE GAMES'), findsNothing);
    expect(find.text('BD'), findsNothing);
    expect(find.text('R9'), findsNothing);
    expect(find.text('White Player'), findsOneWidget);
    expect(find.text('Black Player'), findsOneWidget);
  });

  testWidgets('database game rows show result instead of vs fallback', (
    tester,
  ) async {
    await tester.pumpWidget(
      _wrap(
        BoardTabGameArgs(
          pgn: '1. e4 e5 0-1',
          label: 'Database game',
          whiteName: 'White',
          blackName: 'Black',
          databaseTitle: 'Continuation after 1.e4 e5',
          databaseGames: [
            _summary(
              id: 'db-game-1',
              roundLabel: '2026',
              whitePlayer: 'Esipenko,A',
              blackPlayer: 'Radjabov,T',
              status: GameStatus.blackWins,
            ),
          ],
          gameListSelectedId: 'db-game-1',
        ),
      ),
    );
    await tester.pump();

    expect(find.text('vs'), findsNothing);
    expect(
      find.byWidgetPredicate(
        (widget) => widget is Text && widget.textSpan?.toPlainText() == '0–1',
      ),
      findsOneWidget,
    );
  });

  testWidgets('database games rail virtualizes large local lists', (
    tester,
  ) async {
    await tester.pumpWidget(
      _wrap(
        BoardTabGameArgs(
          pgn: '1. d4 d5 *',
          label: 'Local database game',
          whiteName: 'Local White 0',
          blackName: 'Local Black 0',
          databaseTitle: 'Huge Local Database',
          databaseGames: [
            for (var i = 0; i < 1000; i++)
              _summary(
                id: 'local-game-$i',
                roundLabel: 'Local',
                whitePlayer: 'Local White $i',
                blackPlayer: 'Local Black $i',
              ),
          ],
          gameListSelectedId: 'local-game-0',
        ),
      ),
    );
    await tester.pump();

    expect(find.text('Huge Local Database'), findsOneWidget);
    expect(find.text('Local White 0'), findsOneWidget);
    expect(find.text('Local White 999'), findsNothing);
  });

  testWidgets(
    'opening a database row with header-only PGN keeps hydration id',
    (tester) async {
      const headerOnlyPgn = '[White "Header"]\n[Black "Only"]\n\n*';

      await tester.pumpWidget(
        _wrap(
          BoardTabGameArgs(
            gameId: 'db-game-1',
            pgn: headerOnlyPgn,
            label: 'Database game',
            whiteName: 'White',
            blackName: 'Black',
            databaseTitle: 'TWIC Database',
            databaseGames: [
              _summary(
                id: 'db-game-1',
                roundLabel: '2026',
                whitePlayer: 'Header One',
                blackPlayer: 'Only One',
                pgn: headerOnlyPgn,
              ),
              _summary(
                id: 'db-game-2',
                roundLabel: '2026',
                whitePlayer: 'Header Two',
                blackPlayer: 'Only Two',
                pgn: headerOnlyPgn,
              ),
            ],
            gameListSelectedId: 'db-game-1',
          ),
        ),
      );
      await tester.pump();

      await tester.tap(find.text('Only Two'));
      await tester.pump();

      var container = ProviderScope.containerOf(
        tester.element(find.byType(EventGamesTable)),
      );
      var args = container.read(boardTabGameArgsByTabIdProvider).values.single;
      expect(args.gameId, 'db-game-1');
      expect(args.gameListSelectedId, 'db-game-1');

      await tester.tap(find.text('Only Two'));
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tap(find.text('Only Two'));
      await tester.pump(const Duration(milliseconds: 100));

      container = ProviderScope.containerOf(
        tester.element(find.byType(EventGamesTable)),
      );
      args = container.read(boardTabGameArgsByTabIdProvider).values.single;
      expect(args.gameId, 'db-game-2');
      expect(args.gameListSelectedId, 'db-game-2');
      expect(args.pgn, headerOnlyPgn);
    },
  );

  testWidgets('opening a local database row preserves its PGN update target', (
    tester,
  ) async {
    const firstSource = TournamentGameLocalPgnSource(
      sourcePath: '/tmp/local-library.pgn',
      sourceIndex: 2,
      sourceFileGameCount: 6,
      title: 'Local One vs Local Two',
    );
    const secondSource = TournamentGameLocalPgnSource(
      sourcePath: '/tmp/local-library.pgn',
      sourceIndex: 3,
      sourceFileGameCount: 6,
      title: 'Local Three vs Local Four',
    );
    final first = _summary(
      id: 'local-game-1',
      roundLabel: 'Local',
      whitePlayer: 'Local One',
      blackPlayer: 'Local Two',
      localPgnSource: firstSource,
    );
    final second = _summary(
      id: 'local-game-2',
      roundLabel: 'Local',
      whitePlayer: 'Local Three',
      blackPlayer: 'Local Four',
      localPgnSource: secondSource,
    );

    await tester.pumpWidget(
      _wrap(
        BoardTabGameArgs(
          pgn: first.pgn!,
          label: first.name,
          whiteName: first.whitePlayer,
          blackName: first.blackPlayer,
          databaseTitle: 'Local Library',
          databaseGames: [first, second],
          gameListSelectedId: first.id,
          librarySaveOrigin: const BoardTabLibrarySaveOrigin.localPgnFile(
            sourcePath: '/tmp/local-library.pgn',
            sourceIndex: 2,
            sourceFileGameCount: 6,
            title: 'Local One vs Local Two',
          ),
        ),
        overrides: [
          currentBroadcastGames,
          // This test isolates the opening payload contract; physical read
          // refresh is covered by retained_local_pgn_test.dart.
          retainedLocalPgnHydratorProvider.overrideWithValue(
            (row) async => row,
          ),
        ],
      ),
    );
    await tester.pump();

    await tester.tap(find.text('Local Three'));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();

    final container = ProviderScope.containerOf(
      tester.element(find.byType(EventGamesTable)),
    );
    final args = container.read(boardTabGameArgsByTabIdProvider).values.single;
    expect(args.gameId, isNull);
    expect(args.gameListSelectedId, second.id);
    expect(
      args.librarySaveOrigin?.kind,
      BoardTabLibrarySaveOriginKind.localPgnFile,
    );
    expect(args.librarySaveOrigin?.sourcePath, secondSource.sourcePath);
    expect(args.librarySaveOrigin?.sourceIndex, secondSource.sourceIndex);
    expect(
      args.librarySaveOrigin?.sourceFileGameCount,
      secondSource.sourceFileGameCount,
    );
    expect(args.librarySaveOrigin?.title, secondSource.title);
  });

  testWidgets('database games rail loads the next page only after scroll', (
    tester,
  ) async {
    final repository = _FakeGamebaseRepository();
    const fen = 'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1';
    final seedGames = [
      for (var i = 0; i < 24; i++)
        _summary(
          id: 'seed-$i',
          roundLabel: '2025',
          whitePlayer: 'Seed White $i',
          blackPlayer: 'Seed Black $i',
        ),
    ];

    await tester.pumpWidget(
      _wrap(
        BoardTabGameArgs(
          pgn: '',
          label: 'Database game',
          whiteName: 'White',
          blackName: 'Black',
          initialFen: fen,
          databaseTitle: 'Continuation after 1.e4',
          databaseGames: seedGames,
          databaseGamesPagination: const BoardTabDatabaseGamesPagination(
            query: GamebasePositionGamesQuery(
              fen: fen,
              pageNumber: 0,
              pageSize: 1,
              notationPlies: 12,
            ),
            nextPageNumber: 1,
            hasMore: true,
            exactFenSearch: false,
            totalCount: 2,
          ),
          gameListSelectedId: 'seed-0',
        ),
        overrides: [
          currentBroadcastGames,
          gamebaseRepositoryProvider.overrideWithValue(repository),
        ],
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 20));
    await tester.pump();

    expect(repository.requestedPages, isEmpty);

    await tester.drag(find.byType(ListView), const Offset(0, -1200));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 20));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    final container = ProviderScope.containerOf(
      tester.element(find.byType(EventGamesTable)),
    );
    final args = container.read(boardTabGameArgsByTabIdProvider).values.single;

    expect(repository.requestedPages, [1]);
    expect(args.databaseGames.map((game) => game.id), [
      ...seedGames.map((game) => game.id),
      'gamebase-2',
    ]);
    expect(args.databaseGamesPagination!.nextPageNumber, 2);
    expect(args.databaseGamesPagination!.hasMore, isFalse);
  });

  testWidgets('database games rail checks a saved page 0 before stacking the '
      'next page on it', (tester) async {
    const fen = 'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1';
    final repository =
        _FakeGamebaseRepository()
          ..pages[0] = GamebaseSearchQueryResponse(
            status: 'success',
            data: [
              for (var i = 0; i < 24; i++)
                {
                  'id': 'fresh-$i',
                  'white': 'Fresh White $i',
                  'black': 'Fresh Black $i',
                  'result': '1-0',
                  'date': '2026-09-01',
                },
            ],
            metadata: const GamebasePaginationMetadata(
              pageNumber: 0,
              pageSize: 24,
              totalCount: 25,
              hasMoreValue: true,
            ),
          );
    final savedGames = [
      for (var i = 0; i < 24; i++)
        _summary(
          id: 'saved-$i',
          roundLabel: '2025',
          whitePlayer: 'Saved White $i',
          blackPlayer: 'Saved Black $i',
        ),
    ];

    await tester.pumpWidget(
      _wrap(
        BoardTabGameArgs(
          pgn: '',
          label: 'Database game',
          whiteName: 'White',
          blackName: 'Black',
          initialFen: fen,
          databaseTitle: 'Start position games',
          databaseGames: savedGames,
          databaseGamesPagination: BoardTabDatabaseGamesPagination(
            query: const GamebasePositionGamesQuery(
              fen: fen,
              pageNumber: 0,
              pageSize: 24,
              notationPlies: 12,
            ),
            nextPageNumber: 1,
            hasMore: true,
            exactFenSearch: false,
            totalCount: 25,
            // Opened from a copy saved days ago, still being checked.
            firstPageAskedAt: DateTime.now().subtract(const Duration(days: 3)),
            firstPageIsSavedCopy: true,
          ),
          gameListSelectedId: 'saved-0',
        ),
        overrides: [
          currentBroadcastGames,
          gamebaseRepositoryProvider.overrideWithValue(repository),
        ],
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 20));
    await tester.pump();
    expect(repository.requestedPages, isEmpty);

    await tester.drag(find.byType(ListView), const Offset(0, -1200));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 20));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    final container = ProviderScope.containerOf(
      tester.element(find.byType(EventGamesTable)),
    );
    final args = container.read(boardTabGameArgsByTabIdProvider).values.single;

    // Page 0 first, then the next page stacked on that answer.
    expect(repository.requestedPages, [0, 1]);
    expect(args.databaseGames.map((game) => game.id), [
      for (var i = 0; i < 24; i++) 'fresh-$i',
      'gamebase-2',
    ]);
    final pagination = args.databaseGamesPagination!;
    expect(pagination.firstPageIsSavedCopy, isFalse);
    expect(pagination.nextPageNumber, 2);
    expect(pagination.hasMore, isFalse);
  });

  testWidgets('Enter opens the highlighted source game from the rail', (
    tester,
  ) async {
    await tester.pumpWidget(
      _wrap(
        BoardTabGameArgs(
          gameId: 'source-game-1',
          pgn: '1. e4 e5 *',
          label: 'Source game',
          whiteName: 'White One',
          blackName: 'Black One',
          routeTitle: 'Player games',
          routeGames: [
            _summary(
              id: 'source-game-1',
              roundLabel: '2026',
              whitePlayer: 'White One',
              blackPlayer: 'Black One',
            ),
            _summary(
              id: 'source-game-2',
              roundLabel: '2026',
              whitePlayer: 'White Two',
              blackPlayer: 'Black Two',
            ),
          ],
          gameListSelectedId: 'source-game-1',
        ),
      ),
    );
    await tester.pump();

    await tester.tap(find.text('White One'));
    await tester.pump(const Duration(milliseconds: 80));
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();

    final container = ProviderScope.containerOf(
      tester.element(find.byType(EventGamesTable)),
    );
    final args = container.read(boardTabGameArgsByTabIdProvider).values.single;
    expect(args.gameId, 'source-game-2');
    expect(args.gameListSelectedId, 'source-game-2');
    expect(args.routeGames.map((game) => game.id), [
      'source-game-1',
      'source-game-2',
    ]);
  });

  testWidgets(
    'source rail highlight follows an externally selected active game',
    (tester) async {
      final sourceGames = [
        _summary(
          id: 'source-game-1',
          roundLabel: '2026',
          whitePlayer: 'White One',
          blackPlayer: 'Black One',
        ),
        _summary(
          id: 'source-game-2',
          roundLabel: '2026',
          whitePlayer: 'White Two',
          blackPlayer: 'Black Two',
        ),
      ];
      final initialArgs = BoardTabGameArgs(
        gameId: 'source-game-1',
        pgn: '1. e4 e5 *',
        label: 'Source game',
        whiteName: 'White One',
        blackName: 'Black One',
        routeTitle: 'Player games',
        routeGames: sourceGames,
        gameListSelectedId: 'source-game-1',
      );

      await tester.pumpWidget(_wrap(initialArgs));
      await tester.pump();

      // Give the rail its own local highlight, then simulate Cmd/Ctrl+Down
      // changing the canonical board selection outside the rail.
      await tester.tap(find.text('White One'));
      await tester.pump(const Duration(milliseconds: 400));
      final container = ProviderScope.containerOf(
        tester.element(find.byType(EventGamesTable)),
      );
      container.read(boardTabGameArgsByTabIdProvider.notifier).state = {
        'fixture-board': initialArgs.copyWith(
          gameId: 'source-game-2',
          gameListSelectedId: 'source-game-2',
        ),
      };
      await tester.pump();
      await tester.pump();

      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();

      final args =
          container.read(boardTabGameArgsByTabIdProvider).values.single;
      expect(args.gameId, 'source-game-2');
      expect(args.gameListSelectedId, 'source-game-2');
    },
  );

  testWidgets(
    'event rail highlight follows an externally selected active game',
    (tester) async {
      final eventGames = [
        _summary(
          id: 'event-game-1',
          roundLabel: 'R5',
          whitePlayer: 'White One',
          blackPlayer: 'Black One',
        ),
        _summary(
          id: 'event-game-2',
          roundLabel: 'R5',
          whitePlayer: 'White Two',
          blackPlayer: 'Black Two',
        ),
      ];
      final initialArgs = BoardTabGameArgs(
        gameId: 'event-game-1',
        pgn: '1. e4 e5 *',
        label: 'Event game',
        whiteName: 'White One',
        blackName: 'Black One',
        tournamentTitle: 'Event',
        eventGames: eventGames,
        gameListSelectedId: 'event-game-1',
      );

      await tester.pumpWidget(_wrap(initialArgs));
      await tester.pump();

      // Give the rail its own click highlight, then simulate Cmd/Ctrl+Down
      // changing the canonical Board selection outside the rail.
      await tester.tap(find.text('White One'));
      await tester.pump(const Duration(milliseconds: 400));
      var table = tester.widget<Table>(find.byType(Table));
      expect(
        (table.children[0].decoration as BoxDecoration).color,
        isNot(Colors.transparent),
      );
      expect(
        (table.children[1].decoration as BoxDecoration).color,
        Colors.transparent,
      );

      final container = ProviderScope.containerOf(
        tester.element(find.byType(EventGamesTable)),
      );
      container.read(boardTabGameArgsByTabIdProvider.notifier).state = {
        'fixture-board': initialArgs.copyWith(
          gameId: 'event-game-2',
          gameListSelectedId: 'event-game-2',
        ),
      };
      await tester.pump();
      await tester.pump();

      table = tester.widget<Table>(find.byType(Table));
      expect(
        (table.children[0].decoration as BoxDecoration).color,
        Colors.transparent,
      );
      expect(
        (table.children[1].decoration as BoxDecoration).color,
        isNot(Colors.transparent),
      );
    },
  );

  testWidgets('event games omit the repeated title and board column', (
    tester,
  ) async {
    await tester.pumpWidget(
      _wrap(
        BoardTabGameArgs(
          gameId: 'event-game-1',
          pgn: '1. e4 e5 *',
          label: 'Event game',
          whiteName: 'White',
          blackName: 'Black',
          tournamentTitle: 'Event',
          eventGames: [_summary(id: 'event-game-1', roundLabel: 'R5')],
          gameListSelectedId: 'event-game-1',
        ),
      ),
    );
    await tester.pump();

    expect(find.text('Event'), findsNothing);
    expect(find.text('Games'), findsOneWidget);
    expect(find.text('Standings'), findsOneWidget);
    expect(find.text('EVENT GAMES'), findsNothing);
    expect(find.text('BD'), findsNothing);
    expect(find.text('R5'), findsNothing);
  });

  testWidgets('event game title labels use the primary table color', (
    tester,
  ) async {
    await tester.pumpWidget(
      _wrap(
        BoardTabGameArgs(
          gameId: 'event-game-1',
          pgn: '1. e4 e5 *',
          label: 'Event game',
          whiteName: 'White',
          blackName: 'Black',
          tournamentTitle: 'Event',
          eventGames: [
            _summary(
              id: 'event-game-1',
              roundLabel: 'R5',
              whiteTitle: 'GM',
              blackTitle: 'FM',
            ),
          ],
          gameListSelectedId: 'event-game-1',
        ),
      ),
    );
    await tester.pump();

    expect(tester.widget<Text>(find.text('GM')).style?.color, kPrimaryColor);
    expect(tester.widget<Text>(find.text('FM')).style?.color, kPrimaryColor);
  });

  testWidgets('event round header preserves Armageddon round name', (
    tester,
  ) async {
    await tester.pumpWidget(
      _wrap(
        BoardTabGameArgs(
          gameId: 'armageddon-1',
          pgn: '1. e4 e5 *',
          label: 'Armageddon game',
          whiteName: 'White',
          blackName: 'Black',
          tournamentTitle: 'Norway Chess 2026',
          eventGames: [
            _summary(
              id: 'armageddon-1',
              roundLabel: 'R1',
              roundName: 'Round 1 / Armageddon',
            ),
          ],
          gameListSelectedId: 'armageddon-1',
        ),
      ),
    );
    await tester.pump();

    expect(find.text('Round 1 / Armageddon'), findsOneWidget);
    expect(find.text('Round 1'), findsNothing);
  });

  testWidgets('event rounds sort by descending start datetime', (tester) async {
    await tester.pumpWidget(
      _wrap(
        BoardTabGameArgs(
          gameId: 'round-2-game',
          pgn: '1. e4 e5 *',
          label: 'Event game',
          whiteName: 'White',
          blackName: 'Black',
          tournamentTitle: 'Event',
          eventGames: [
            _summary(
              id: 'round-1-game',
              roundLabel: 'R1',
              startsAt: DateTime(2026, 1, 1, 10),
            ),
            _summary(
              id: 'round-3-game',
              roundLabel: 'R3',
              startsAt: DateTime(2026, 1, 3, 10),
            ),
            _summary(
              id: 'round-2-game',
              roundLabel: 'R2',
              startsAt: DateTime(2026, 1, 2, 10),
            ),
          ],
          gameListSelectedId: 'round-2-game',
        ),
      ),
    );
    await tester.pump();

    final round3Top = tester.getTopLeft(find.text('Round 3')).dy;
    final round2Top = tester.getTopLeft(find.text('Round 2')).dy;
    final round1Top = tester.getTopLeft(find.text('Round 1')).dy;

    expect(round3Top, lessThan(round2Top));
    expect(round2Top, lessThan(round1Top));
  });

  testWidgets('upcoming round header prefers canonical round start time', (
    tester,
  ) async {
    await tester.pumpWidget(
      _wrap(
        BoardTabGameArgs(
          gameId: 'round-1-game',
          pgn: '*',
          label: 'Event game',
          whiteName: 'White',
          blackName: 'Black',
          tournamentTitle: 'Event',
          eventGames: [
            _summary(
              id: 'round-1-game',
              roundLabel: 'R1',
              pgn: '*',
              status: GameStatus.unknown,
              hasStarted: false,
              startsAt: DateTime(2030, 5, 22),
              roundStartsAt: DateTime(2030, 5, 25, 11),
            ),
          ],
          gameListSelectedId: 'round-1-game',
        ),
      ),
    );
    await tester.pump();

    expect(
      find.text(TimeUtils.formatRoundDateTime(DateTime(2030, 5, 25, 11))),
      findsOneWidget,
    );
    expect(
      find.text(TimeUtils.formatRoundDateTime(DateTime(2030, 5, 22))),
      findsNothing,
    );
  });

  testWidgets('selected top event round stays collapsed after header tap', (
    tester,
  ) async {
    await tester.pumpWidget(
      _wrap(
        BoardTabGameArgs(
          gameId: 'round-2-game',
          pgn: '1. e4 e5 *',
          label: 'Event game',
          whiteName: 'White',
          blackName: 'Black',
          tournamentTitle: 'Event',
          eventGames: [
            _summary(
              id: 'round-1-game',
              roundLabel: 'R1',
              whitePlayer: 'Round One White',
              blackPlayer: 'Round One Black',
              startsAt: DateTime(2026, 1, 1, 10),
            ),
            _summary(
              id: 'round-2-game',
              roundLabel: 'R2',
              whitePlayer: 'Selected White',
              blackPlayer: 'Selected Black',
              startsAt: DateTime(2026, 1, 2, 10),
            ),
          ],
          gameListSelectedId: 'round-2-game',
        ),
      ),
    );
    await tester.pump();

    expect(find.text('Round 2'), findsOneWidget);
    expect(find.text('Selected White'), findsOneWidget);

    await tester.tap(find.text('Round 2'));
    await tester.pump();
    await tester.pump();

    // One round is open at a time, so collapsing the open round leaves the rail
    // fully collapsed rather than handing the expansion to a neighbour. Both
    // headings stay listed so nothing becomes unreachable.
    expect(find.text('Round 2'), findsOneWidget);
    expect(find.text('Round 1'), findsOneWidget);
    expect(find.text('Selected White'), findsNothing);
    expect(find.text('Round One White'), findsNothing);
  });

  testWidgets('event games within a round sort by board number ascending', (
    tester,
  ) async {
    await tester.pumpWidget(
      _wrap(
        BoardTabGameArgs(
          gameId: 'board-1-game',
          pgn: '1. e4 e5 *',
          label: 'Event game',
          whiteName: 'White',
          blackName: 'Black',
          tournamentTitle: 'Event',
          eventGames: [
            _summary(
              id: 'board-10-game',
              roundLabel: 'R1',
              whitePlayer: 'Board Ten White',
              blackPlayer: 'Board Ten Black',
              boardNumber: 10,
              startsAt: DateTime(2026, 1, 1, 11),
            ),
            _summary(
              id: 'board-1-game',
              roundLabel: 'R1',
              whitePlayer: 'Board One White',
              blackPlayer: 'Board One Black',
              boardNumber: 1,
              startsAt: DateTime(2026, 1, 1, 9),
            ),
            _summary(
              id: 'board-2-game',
              roundLabel: 'R1',
              whitePlayer: 'Board Two White',
              blackPlayer: 'Board Two Black',
              boardNumber: 2,
              startsAt: DateTime(2026, 1, 1, 10),
            ),
          ],
          gameListSelectedId: 'board-1-game',
        ),
      ),
    );
    await tester.pump();

    final board1Top = tester.getTopLeft(find.text('Board One White')).dy;
    final board2Top = tester.getTopLeft(find.text('Board Two White')).dy;
    final board10Top = tester.getTopLeft(find.text('Board Ten White')).dy;

    expect(board1Top, lessThan(board2Top));
    expect(board2Top, lessThan(board10Top));
  });

  testWidgets('event rounds expand and collapse independently', (tester) async {
    final now = DateTime.now();
    await tester.pumpWidget(
      _wrap(
        BoardTabGameArgs(
          gameId: 'round-2-game',
          pgn: '1. e4 e5 *',
          label: 'Event game',
          whiteName: 'White',
          blackName: 'Black',
          tournamentTitle: 'Event',
          eventGames: [
            _summary(
              id: 'round-2-game',
              roundLabel: 'R2',
              whitePlayer: 'Live White',
              blackPlayer: 'Live Black',
              status: GameStatus.ongoing,
              hasStarted: true,
              roundStartsAt: now.subtract(const Duration(hours: 1)),
              lastMoveTime: now.subtract(const Duration(minutes: 1)),
            ),
            _summary(
              id: 'round-4-game',
              roundLabel: 'R4',
              whitePlayer: 'Future White',
              blackPlayer: 'Future Black',
              status: GameStatus.ongoing,
              hasStarted: false,
              roundStartsAt: now.add(const Duration(days: 1)),
            ),
          ],
          gameListSelectedId: 'round-2-game',
        ),
      ),
    );
    await tester.pump();

    expect(find.text('Round 2'), findsOneWidget);
    expect(find.text('Round 4'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('Round 4')).dy,
      lessThan(tester.getTopLeft(find.text('Round 2')).dy),
    );
    expect(find.text('Live White'), findsOneWidget);
    expect(find.text('Future White'), findsNothing);

    await tester.tap(find.text('Round 4'));
    await tester.pump();

    expect(find.text('Live White'), findsOneWidget);
    expect(find.text('Future White'), findsOneWidget);

    await tester.tap(find.text('Round 2'));
    await tester.pump();

    expect(find.text('Live White'), findsNothing);
    expect(find.text('Future White'), findsOneWidget);
  });

  testWidgets('an upcoming round is listed and reveals pairings on expand', (
    tester,
  ) async {
    final now = DateTime.now();
    await tester.pumpWidget(
      _wrap(
        BoardTabGameArgs(
          gameId: 'round-2-game',
          pgn: '1. e4 e5 *',
          label: 'Event game',
          whiteName: 'Finished White',
          blackName: 'Finished Black',
          tournamentTitle: 'Event',
          eventGames: [
            _summary(
              id: 'round-2-game',
              roundLabel: 'R2',
              whitePlayer: 'Finished White',
              blackPlayer: 'Finished Black',
              status: GameStatus.draw,
              roundStartsAt: now.subtract(const Duration(days: 1)),
            ),
            _summary(
              id: 'round-3-game',
              roundLabel: 'R3',
              whitePlayer: 'Next White',
              blackPlayer: 'Next Black',
              pgn: '',
              status: GameStatus.unknown,
              hasStarted: false,
              roundStartsAt: now.add(const Duration(days: 1)),
            ),
          ],
          gameListSelectedId: 'round-2-game',
        ),
      ),
    );
    await tester.pump();

    // The selected game's round stays open below the upcoming round, whose
    // pairings remain collapsed until the user asks for them.
    expect(find.text('Round 3'), findsOneWidget);
    expect(find.text('Next White'), findsNothing);

    await tester.tap(find.text('Round 3'));
    await tester.pump();
    await tester.pump();

    expect(find.text('Next White'), findsOneWidget);
    expect(find.text('Finished White'), findsOneWidget);
  });

  testWidgets('event game rows are tappable in the fixed table rail', (
    tester,
  ) async {
    await tester.pumpWidget(
      _wrap(
        BoardTabGameArgs(
          gameId: 'event-game-1',
          pgn: '1. e4 e5 *',
          label: 'Event game',
          whiteName: 'White',
          blackName: 'Black',
          tournamentTitle: 'Event',
          eventGames: [
            _summary(
              id: 'event-game-1',
              roundLabel: 'R5',
              whitePlayer: 'White One',
              blackPlayer: 'Black One',
            ),
            _summary(
              id: 'event-game-2',
              roundLabel: 'R5',
              whitePlayer: 'White Two',
              blackPlayer: 'Black Two',
            ),
          ],
          gameListSelectedId: 'event-game-1',
        ),
      ),
    );
    await tester.pump();

    await tester.tap(find.text('Black Two'));
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(find.text('Black Two'));
    await tester.pump(const Duration(milliseconds: 100));

    final container = ProviderScope.containerOf(
      tester.element(find.byType(EventGamesTable)),
    );
    final args = container.read(boardTabGameArgsByTabIdProvider).values.single;
    expect(args.gameId, 'event-game-2');
    expect(args.gameListSelectedId, 'event-game-2');
    expect(args.pgn, '1. e4 e5 *');
  });

  testWidgets('opening a watched rail row promotes its existing board', (
    tester,
  ) async {
    const first = 'main-game';
    const second = 'watched-game';
    await tester.pumpWidget(
      _wrap(
        BoardTabGameArgs(
          gameId: first,
          pgn: '1. e4 e5 *',
          label: 'Main game',
          whiteName: 'White One',
          blackName: 'Black One',
          eventGames: [
            _summary(id: first, roundLabel: 'R5', whitePlayer: 'White One'),
            _summary(
              id: second,
              roundLabel: 'R5',
              whitePlayer: 'White Two',
              blackPlayer: 'Black Two',
            ),
          ],
          gameListSelectedId: first,
        ),
        overrides: desktopPremiumTestOverrides,
      ),
    );
    await tester.pump();
    final container = ProviderScope.containerOf(
      tester.element(find.byType(EventGamesTable)),
    );
    final watched = openBoardGameTabFromContainer(
      container,
      const BoardTabGameArgs(
        gameId: second,
        pgn: '1. d4 d5 *',
        label: 'Watched game',
        whiteName: 'White Two',
        blackName: 'Black Two',
      ),
      focus: false,
      reuseExisting: false,
    );
    final split = container.read(boardSplitProvider.notifier);
    expect(
      split.watch(targetTabId: 'fixture-board', incomingTabId: watched),
      isTrue,
    );
    await tester.pump();

    await tester.tap(find.text('Black Two'));
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(find.text('Black Two'));
    await tester.pump(const Duration(milliseconds: 100));

    final args = container.read(boardTabGameArgsByTabIdProvider);
    expect(container.read(desktopTabsProvider).activeId, watched);
    expect(args['fixture-board']?.gameId, first);
    expect(args[watched]?.pgn, '1. d4 d5 *');
    expect(split.layoutFor(watched).watchedTabIds, ['fixture-board']);
  });

  testWidgets('selected event game keeps its quiet primary gradient edge', (
    tester,
  ) async {
    await tester.pumpWidget(
      _wrap(
        BoardTabGameArgs(
          gameId: 'event-game-1',
          pgn: '1. e4 e5 *',
          label: 'Event game',
          whiteName: 'White',
          blackName: 'Black',
          tournamentTitle: 'Event',
          eventGames: [_summary(id: 'event-game-1', roundLabel: 'R5')],
          gameListSelectedId: 'event-game-1',
        ),
      ),
    );
    await tester.pump();

    final table = tester.widget<Table>(find.byType(Table));
    final selectedDecoration = table.children[0].decoration as BoxDecoration;
    expect(selectedDecoration.color, isNull);
    final gradient = selectedDecoration.gradient! as LinearGradient;
    expect(gradient.colors.first, kPrimaryColor);
    expect(gradient.colors.last, kPrimaryColor.withValues(alpha: 0.11));
    expect(gradient.stops, const <double>[0, 0.007, 0.007, 1]);
    expect(selectedDecoration.boxShadow, isNull);
  });

  testWidgets('single click moves the only highlighted game row', (
    tester,
  ) async {
    await tester.pumpWidget(
      _wrap(
        BoardTabGameArgs(
          gameId: 'event-game-1',
          pgn: '1. e4 e5 *',
          label: 'Event game',
          whiteName: 'White One',
          blackName: 'Black One',
          tournamentTitle: 'Event',
          eventGames: [
            _summary(
              id: 'event-game-1',
              roundLabel: 'R5',
              whitePlayer: 'White One',
              blackPlayer: 'Black One',
            ),
            _summary(
              id: 'event-game-2',
              roundLabel: 'R5',
              whitePlayer: 'White Two',
              blackPlayer: 'Black Two',
            ),
          ],
          gameListSelectedId: 'event-game-1',
        ),
      ),
    );
    await tester.pump();

    var table = tester.widget<Table>(find.byType(Table));
    var firstDecoration = table.children[0].decoration as BoxDecoration;
    var secondDecoration = table.children[1].decoration as BoxDecoration;
    expect(firstDecoration.color, isNot(Colors.transparent));
    expect(secondDecoration.color, Colors.transparent);

    await tester.tap(find.text('Black Two'));
    await tester.pump(const Duration(milliseconds: 350));

    table = tester.widget<Table>(find.byType(Table));
    firstDecoration = table.children[0].decoration as BoxDecoration;
    secondDecoration = table.children[1].decoration as BoxDecoration;
    expect(firstDecoration.color, Colors.transparent);
    expect(secondDecoration.color, isNot(Colors.transparent));

    final container = ProviderScope.containerOf(
      tester.element(find.byType(EventGamesTable)),
    );
    final args = container.read(boardTabGameArgsByTabIdProvider).values.single;
    expect(args.gameId, 'event-game-1');
    expect(args.gameListSelectedId, 'event-game-1');
  });

  testWidgets('Shift click ranges from the active event game in the open round', (
    tester,
  ) async {
    await tester.pumpWidget(
      _wrap(
        BoardTabGameArgs(
          gameId: 'round-2-game-1',
          pgn: '1. e4 e5 *',
          label: 'Event game',
          whiteName: 'Round Two White One',
          blackName: 'Round Two Black One',
          tournamentTitle: 'Event',
          eventGames: [
            _summary(
              id: 'round-2-game-1',
              roundLabel: 'R2',
              roundName: 'Round 2',
              whitePlayer: 'Round Two White One',
              blackPlayer: 'Round Two Black One',
              boardNumber: 1,
              startsAt: DateTime(2026, 1, 2, 10),
            ),
            _summary(
              id: 'round-2-game-2',
              roundLabel: 'R2',
              roundName: 'Round 2',
              whitePlayer: 'Round Two White Two',
              blackPlayer: 'Round Two Black Two',
              boardNumber: 2,
              startsAt: DateTime(2026, 1, 2, 10),
            ),
            _summary(
              id: 'round-1-game-1',
              roundLabel: 'R1',
              roundName: 'Round 1',
              whitePlayer: 'Round One White One',
              blackPlayer: 'Round One Black One',
              boardNumber: 1,
              startsAt: DateTime(2026, 1, 1, 10),
            ),
          ],
          gameListSelectedId: 'round-2-game-1',
        ),
      ),
    );
    await tester.pump();

    // Round 2 is the open round; Round 1 is listed but collapsed, so a range can
    // only span the rows the user can actually see.
    expect(find.byType(Table), findsOneWidget);
    var openRoundTable = tester.widget<Table>(find.byType(Table).at(0));
    expect(
      (openRoundTable.children[0].decoration as BoxDecoration).color,
      isNot(Colors.transparent),
    );
    expect(
      (openRoundTable.children[1].decoration as BoxDecoration).color,
      Colors.transparent,
    );

    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.ensureVisible(find.text('Round Two Black Two'));
    await tester.tap(find.text('Round Two Black Two'));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);

    openRoundTable = tester.widget<Table>(
      find
          .ancestor(
            of: find.text('Round Two Black Two'),
            matching: find.byType(Table),
          )
          .first,
    );
    // Both boards of the open round are now in the range.
    expect(
      (openRoundTable.children[0].decoration as BoxDecoration).color,
      isNot(Colors.transparent),
    );
    expect(
      (openRoundTable.children[1].decoration as BoxDecoration).color,
      isNot(Colors.transparent),
    );
  });

  testWidgets('Ctrl click opens a game row in a new tab', (tester) async {
    await tester.pumpWidget(
      _wrap(
        BoardTabGameArgs(
          gameId: 'event-game-1',
          pgn: '1. e4 e5 *',
          label: 'Event game',
          whiteName: 'White One',
          blackName: 'Black One',
          tournamentTitle: 'Event',
          eventGames: [
            _summary(
              id: 'event-game-1',
              roundLabel: 'R5',
              whitePlayer: 'White One',
              blackPlayer: 'Black One',
            ),
            _summary(
              id: 'event-game-2',
              roundLabel: 'R5',
              whitePlayer: 'White Two',
              blackPlayer: 'Black Two',
            ),
          ],
          gameListSelectedId: 'event-game-1',
        ),
      ),
    );
    await tester.pump();

    await tester.sendKeyDownEvent(LogicalKeyboardKey.control);
    final ctrlClick = await tester.startGesture(
      tester.getCenter(find.text('Black Two')),
    );
    await tester.pump(const Duration(milliseconds: 200));
    await ctrlClick.up();
    await tester.sendKeyUpEvent(LogicalKeyboardKey.control);
    await tester.pump(const Duration(milliseconds: 350));

    final container = ProviderScope.containerOf(
      tester.element(find.byType(EventGamesTable)),
    );
    final gamesByTab = container.read(boardTabGameArgsByTabIdProvider);
    expect(
      gamesByTab.values.map((args) => args.gameId),
      contains('event-game-1'),
    );
    expect(
      gamesByTab.values.map((args) => args.gameId),
      contains('event-game-2'),
    );
    expect(gamesByTab.length, 2);
  });

  testWidgets('event games show loading shimmer while context hydrates', (
    tester,
  ) async {
    await tester.pumpWidget(
      _wrap(
        BoardTabGameArgs(
          gameId: 'event-game-1',
          pgn: '1. e4 e5 *',
          label: 'Event game',
          whiteName: 'White',
          blackName: 'Black',
          tournamentTitle: 'Event',
          eventGames: [_summary(id: 'event-game-1', roundLabel: 'R5')],
          eventGamesLoading: true,
          gameListSelectedId: 'event-game-1',
        ),
      ),
    );
    await tester.pump();

    expect(find.text('Loading…'), findsNothing);
    expect(find.byType(AnimatedBuilder), findsWidgets);
  });

  testWidgets(
    'route context is the default rail when event context also exists',
    (tester) async {
      await tester.pumpWidget(
        _wrap(
          BoardTabGameArgs(
            gameId: 'route-game-1',
            pgn: '1. e4 e5 *',
            label: 'Profile game',
            whiteName: 'White',
            blackName: 'Black',
            tournamentTitle: 'Tournament context',
            eventGames: [
              _summary(
                id: 'event-game-1',
                roundLabel: 'R5',
                whitePlayer: 'Event White',
                blackPlayer: 'Event Black',
              ),
            ],
            routeTitle: 'Player games',
            routeGames: [
              _summary(
                id: 'route-game-1',
                roundLabel: 'R1',
                whitePlayer: 'Route White',
                blackPlayer: 'Route Black',
              ),
              _summary(
                id: 'route-game-2',
                roundLabel: 'R2',
                whitePlayer: 'Route Two',
                blackPlayer: 'Route Opponent',
              ),
            ],
            gameListSelectedId: 'route-game-1',
          ),
        ),
      );
      await tester.pump();

      expect(find.text('Player games'), findsOneWidget);
      expect(find.text('SOURCE GAMES'), findsNothing);
      expect(find.text('Player games'), findsOneWidget);
      expect(find.text('Source'), findsOneWidget);
      expect(find.text('Event'), findsOneWidget);
      expect(find.text('Route Two'), findsOneWidget);
      expect(find.text('Event White'), findsNothing);

      await tester.tap(find.text('Event'));
      await tester.pump(const Duration(milliseconds: 220));

      expect(find.text('EVENT GAMES'), findsNothing);
      expect(find.text('Tournament context'), findsNothing);
      expect(find.text('Games'), findsOneWidget);
      expect(find.text('Standings'), findsOneWidget);
      expect(find.text('Event White'), findsOneWidget);
      expect(find.text('Route Two'), findsNothing);
    },
  );

  testWidgets('opening a route row preserves the source game list', (
    tester,
  ) async {
    await tester.pumpWidget(
      _wrap(
        BoardTabGameArgs(
          gameId: 'route-game-1',
          pgn: '1. e4 e5 *',
          label: 'Profile game',
          whiteName: 'White',
          blackName: 'Black',
          tournamentTitle: 'Tournament context',
          eventGames: [_summary(id: 'event-game-1', roundLabel: 'R5')],
          routeTitle: 'Player games',
          routeGames: [
            _summary(
              id: 'route-game-1',
              roundLabel: 'R1',
              whitePlayer: 'Route White',
              blackPlayer: 'Route Black',
            ),
            _summary(
              id: 'route-game-2',
              roundLabel: 'R2',
              whitePlayer: 'Route Two',
              blackPlayer: 'Route Opponent',
            ),
          ],
          gameListSelectedId: 'route-game-1',
        ),
      ),
    );
    await tester.pump();

    await tester.tap(find.text('Route Two'));
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(find.text('Route Two'));
    await tester.pump(const Duration(milliseconds: 100));

    final container = ProviderScope.containerOf(
      tester.element(find.byType(EventGamesTable)),
    );
    final args = container.read(boardTabGameArgsByTabIdProvider).values.single;
    expect(args.gameId, 'route-game-2');
    expect(args.gameListSelectedId, 'route-game-2');
    expect(args.routeTitle, 'Player games');
    expect(args.routeGames.map((game) => game.id), [
      'route-game-1',
      'route-game-2',
    ]);
  });

  testWidgets('tabs without local context ignore stale tournament state', (
    tester,
  ) async {
    await tester.pumpWidget(
      _wrap(
        const BoardTabGameArgs(
          pgn: '1. c4 e5 *',
          label: 'Scratch analysis',
          whiteName: 'White',
          blackName: 'Black',
        ),
        legacy: TournamentGamesState(
          tournamentTitle: 'Wrong Event',
          games: [_summary(id: 'stale-game-1', roundLabel: 'R1')],
          activeGameId: 'stale-game-1',
        ),
      ),
    );
    await tester.pump();

    expect(find.text('EVENT GAMES'), findsNothing);
    expect(find.text('Wrong Event'), findsNothing);
    expect(find.text('White Player'), findsNothing);
  });
}

Finder _roundRailScroll() => find.descendant(
  of: find.byType(ListView),
  matching: find.byType(Scrollable),
).first;

Widget _wrap(
  BoardTabGameArgs args, {
  TournamentGamesState? legacy,
  List<Override> overrides = const [],
  double railWidth = EventGamesTable.width,
  Widget Function(double?)? buildPlayer,
}) {
  return ProviderScope(
    overrides: [
      currentBroadcastGames,
      ...overrides,
      desktopTabsProvider.overrideWith((ref) => realTabFixture()),
      boardTabGameArgsByTabIdProvider.overrideWith(
        (ref) => {'fixture-board': args},
      ),
      if (legacy != null)
        tournamentGamesProvider.overrideWith((ref) {
          final notifier = TournamentGamesNotifier();
          notifier.setLoaded(
            tournamentTitle: legacy.tournamentTitle,
            games: legacy.games,
          );
          if (legacy.activeGameId != null) {
            notifier.markActive(legacy.activeGameId!);
          }
          return notifier;
        }),
      gameUpdatesStreamProvider.overrideWith(
        (ref, gameId) => const Stream<Map<String, dynamic>?>.empty(),
      ),
      gameUpdatesBatchStreamProvider.overrideWith(
        (ref, key) => const Stream<Map<String, LiveGameUpdate>>.empty(),
      ),
      dateTimeProvider.overrideWith((ref) => Stream.value(DateTime.now())),
    ],
    child: MaterialApp(
      home: Scaffold(
        body:
            buildPlayer == null
                ? SizedBox(
                  width: railWidth,
                  child: const EventGamesTable(tabId: 'fixture-board'),
                )
                : BroadcastVideoDock(
                  inGamesRail: true,
                  railHeight: 600,
                  buildPlayer: buildPlayer,
                  child: Row(
                    children: [
                      SizedBox(
                        width: railWidth,
                        child: const BroadcastVideoGamesColumn(
                          games: EventGamesTable(tabId: 'fixture-board'),
                        ),
                      ),
                      const Expanded(
                        child: BroadcastVideoDockSlot(inGamesRail: false),
                      ),
                    ],
                  ),
                ),
      ),
    ),
  );
}

class _FakeGamebaseRepository extends GamebaseRepository {
  _FakeGamebaseRepository() : super(Dio(), baseUrl: 'http://localhost');

  final List<int> requestedPages = <int>[];

  /// Answers by page number, in place of the single default row.
  final Map<int, GamebaseSearchQueryResponse> pages =
      <int, GamebaseSearchQueryResponse>{};

  @override
  Future<GamebaseSearchQueryResponse> getPositionGames({
    required String fen,
    List<String> moves = const [],
    String? uci,
    TimeControl? timeControl,
    String? playerId,
    String? color,
    String? result,
    int? minRating,
    int? maxRating,
    int? yearFrom,
    int? yearTo,
    GamebaseSortField? sortBy,
    GamebaseSortDirection? sortDirection,
    bool? isOnline,
    int pageNumber = 0,
    int pageSize = 20,
    int notationPlies = 0,
  }) async {
    requestedPages.add(pageNumber);
    final page = pages[pageNumber];
    if (page != null) return page;
    return GamebaseSearchQueryResponse(
      status: 'success',
      data: const [
        {
          'id': 'gamebase-2',
          'white': 'Caruana',
          'black': 'Giri',
          'whiteFed': 'USA',
          'blackFed': 'NED',
          'whiteTitle': 'GM',
          'blackTitle': 'GM',
          'whiteElo': 2800,
          'blackElo': 2760,
          'result': '1/2-1/2',
          'date': '2024-01-01',
          'event': 'Wijk aan Zee',
          'opening': 'Open Game',
          'eco': 'C20',
        },
      ],
      metadata: GamebasePaginationMetadata(
        pageNumber: pageNumber,
        pageSize: pageSize,
        totalCount: 2,
        hasMoreValue: false,
      ),
    );
  }
}

TournamentGameSummary _summary({
  required String id,
  required String roundLabel,
  String whitePlayer = 'White Player',
  String blackPlayer = 'Black Player',
  String pgn = '1. e4 e5 *',
  String? fen,
  GameStatus status = GameStatus.draw,
  bool hasStarted = true,
  DateTime? startsAt,
  DateTime? roundStartsAt,
  DateTime? lastMoveTime,
  String roundId = '',
  String roundSlug = '',
  String roundName = '',
  int? boardNumber,
  String whiteFederation = '',
  String blackFederation = '',
  String whiteTitle = '',
  String blackTitle = '',
  int whiteRating = 0,
  int blackRating = 0,
  int? whiteClockSeconds,
  int? blackClockSeconds,
  String whiteTeam = '',
  String blackTeam = '',
  String tourId = '',
  TournamentGameLocalPgnSource? localPgnSource,
}) {
  return TournamentGameSummary(
    id: id,
    name: '$whitePlayer vs $blackPlayer',
    whitePlayer: whitePlayer,
    blackPlayer: blackPlayer,
    whiteFederation: whiteFederation,
    blackFederation: blackFederation,
    tourId: tourId,
    whiteTitle: whiteTitle,
    blackTitle: blackTitle,
    whiteRating: whiteRating,
    blackRating: blackRating,
    whiteClockSeconds: whiteClockSeconds,
    blackClockSeconds: blackClockSeconds,
    hasPgn: true,
    pgn: pgn,
    fen: fen,
    roundId: roundId,
    roundSlug: roundSlug,
    roundLabel: roundLabel,
    roundName: roundName,
    boardNumber: boardNumber,
    status: status,
    lastMoveTime: lastMoveTime,
    startsAt: startsAt,
    roundStartsAt: roundStartsAt,
    hasStarted: hasStarted,
    whiteTeam: whiteTeam,
    blackTeam: blackTeam,
    localPgnSource: localPgnSource,
  );
}
