import 'support/current_broadcast_games.dart';

import 'package:chessever/desktop/services/retained_local_pgn.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/services/gamebase_position_games_loader.dart';
import 'package:chessever/desktop/state/tournament_games.dart';
import 'package:chessever/desktop/widgets/event_games_table.dart';
import 'package:chessever/repository/supabase/game/game_repository.dart';
import 'package:chessever/repository/supabase/game/games.dart';
import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';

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

  test('event rail puts an unplayed final game last and equal rounds in '
      'the order they were played', () {
    final now = DateTime(2026, 12, 31);
    EventRailRoundMetadata round(String name, int? startsAt, int createdAt) =>
        EventRailRoundMetadata(
          id: name,
          name: name,
          startsAt:
              startsAt == null
                  ? null
                  : DateTime(2026, 12, 30, 16, startsAt),
          createdAt: DateTime(2026, 12, 30, 16, createdAt),
        );
    // World Blitz 2026: decided after three games.
    expect(
      eventRailCatalogRoundTitlesForTesting(
        roundCatalog: [
          round('Finals | Game 1', 17, 0),
          round('Finals | Game 4', null, 27),
          round('Finals | Game 2', 57, 27),
          round('Finals | Game 3', 92, 27),
        ],
        now: now,
      ),
      ['Finals | Game 3', 'Finals | Game 2', 'Finals | Game 1', 'Finals | Game 4'],
    );
    expect(
      eventRailCatalogRoundTitlesForTesting(
        roundCatalog: [
          round('Round 1 Game 2', 20, 0),
          round('Round 2 Game 1', 40, 0),
          round('Round 1 Game 1', 0, 0),
          round('Round 2 Game 2', 60, 0),
        ],
        now: now,
      ),
      ['Round 2 Game 2', 'Round 2 Game 1', 'Round 1 Game 2', 'Round 1 Game 1'],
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
