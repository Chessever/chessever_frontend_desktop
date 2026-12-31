import 'package:chessever/repository/supabase/tour/published_tiebreak.dart';
import 'dart:async';

import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/state/active_board_game.dart';
import 'package:chessever/desktop/state/active_tournament.dart';
import 'package:chessever/desktop/state/desktop_tabs.dart';
import 'package:chessever/desktop/widgets/collapsing_header.dart';
import 'package:chessever/desktop/widgets/player_name_link.dart';
import 'package:chessever/desktop/widgets/player_score_card_view.dart';
import 'package:chessever/desktop/widgets/tournament_standings_view.dart';
import 'package:chessever/repository/supabase/game/game_repository.dart';
import 'package:chessever/repository/supabase/game/games.dart';
import 'package:chessever/repository/supabase/tour/tour.dart';
import 'package:chessever/repository/supabase/tour/tour_repository.dart';
import 'package:chessever/screens/group_event/model/about_tour_model.dart';
import 'package:chessever/screens/group_event/model/tour_detail_view_model.dart';
import 'package:chessever/screens/group_event/model/tour_event_card_model.dart';
import 'package:chessever/screens/standings/player_standing_model.dart';
import 'package:chessever/screens/standings/score_card_screen.dart'
    show selectedPlayerProvider, scoreCardHasEventContextProvider;
import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever/screens/tour_detail/games_tour/providers/games_tour_provider.dart';
import 'package:chessever/screens/tour_detail/player_tour/player_tour_screen_provider.dart';
import 'package:chessever/utils/round_stage.dart';
import 'support/current_broadcast_games.dart';
import 'package:chessever/services/official_round_results.dart';

final _mergedGamesSourcesStateProvider =
    StateProvider<MergedTournamentGamesSourceState>(
      (ref) => throw UnimplementedError(),
    );

void main() {
  testWidgets('standings scroll the event header away and back with the rows', (
    tester,
  ) async {
    final header = CollapsingHeaderController();
    addTearDown(header.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          playerTourStandingsSnapshotProvider.overrideWith(
            () => _RowsStandingsNotifier([
              for (var i = 1; i <= 40; i++)
                _standing(name: 'Player $i', fideId: i, rating: 2200, rank: i),
            ]),
          ),
          mergedTournamentGamesProvider.overrideWith((_) => const []),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: CollapsingHeaderLayout(
              controller: header,
              header: const SizedBox(height: 240),
              collapsedBar: const SizedBox(height: 60),
              body: TournamentStandingsView(
                tabId: 'scroll-tab',
                tournamentId: 'event-1',
                photoResolver: (_) async => null,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final rows =
        Scrollable.of(
          tester.element(find.byType(CollapsingHeaderSpacer)),
        ).position;
    rows.jumpTo(40);
    await tester.pumpAndSettle();
    expect(header.collapsed, isFalse);
    rows.jumpTo(240);
    await tester.pumpAndSettle();
    expect(header.collapsed, isTrue);
    rows.jumpTo(40);
    await tester.pumpAndSettle();
    expect(header.collapsed, isFalse);
  });

  test(
    'explicit knockout policy preserves named stages and official-only cells',
    () {
      final player = _standing(
        name: 'Player',
        fideId: 1,
        rating: 2500,
        rank: 1,
      );
      final opponent = _standing(
        name: 'Opponent',
        fideId: 2,
        rating: 2400,
        rank: 2,
      );
      final white = _card(player.name, 1, 2500);
      final black = _card(opponent.name, 2, 2400);
      final games = [
        _game(
          id: 'final-b',
          round: 'Finals',
          white: black,
          black: white,
          status: GameStatus.draw,
        ),
        _game(
          id: 'final-a',
          round: 'Finals',
          white: white,
          black: black,
          status: GameStatus.whiteWins,
        ),
      ];
      for (final input in [games, games.reversed.toList()]) {
        final table = buildTournamentStandingsRoundTable(
          standings: [player, opponent],
          games: input,
          allowMultipleGamesPerStage: true,
          officialResults: [
            OfficialRoundResults(
              roundId: 'round-1',
              roundName: 'Round 1',
              roundNumber: 1,
              tourId: 'event-1',
              results: [
                const OfficialRoundResult(
                  playerName: 'Player',
                  playerFideId: '1',
                  roundId: 'round-1',
                  roundName: 'Round 1',
                  roundNumber: 1,
                  tourId: 'event-1',
                  color: 'white',
                  points: 1,
                  opponentName: 'Opponent',
                  nonPlayed: true,
                ),
              ],
            ),
          ],
        );
        expect(table.columns.map((c) => c.label), [
          '1',
          'Finals · 1',
          'Finals · 2',
        ]);
        expect(table.columns.map((c) => c.round), [1, null, null]);
        expect(table.cellsFor(player).map((c) => c.recordedGame?.gameId), [
          null,
          'final-a',
          'final-b',
        ]);
        expect(table.cellsFor(player).first.nonPlayed, isTrue);
        expect(table.cellsFor(player).first.resultText, '1');
        expect(table.cellsFor(opponent).map((c) => c.game.gameId), [
          'final-a',
          'final-b',
        ]);
        expect(table.cellsFor(player).every((c) => !c.isConflicted), isTrue);
      }
    },
  );

  // World Blitz Championship Knockout, 30 Dec 2026: the "1" of a semifinal, a
  // tiebreak and the final shared one column, with three opponents in it.
  test('knockout games have a column each, in the order they were played', () {
    final player = _standing(name: 'Player', fideId: 1, rating: 2500, rank: 1);
    final white = _card('Player', 1, 2500);
    var minute = 0;
    GamesTourModel played(String slug, String opponent) => _game(
      id: 'game-${30 - minute}',
      round: slug,
      white: white,
      black: _card(opponent, opponent.hashCode, 2400),
      status: GameStatus.whiteWins,
    ).copyWith(lastMoveTime: DateTime.utc(2026, 12, 30, 15, minute++));
    final games = [
      played('semifinals-game-1', 'Semifinalist'),
      played('semifinals-game-2', 'Semifinalist'),
      // The feed gave this one no time: it has its day there, and the start of
      // its round says when it was.
      played('tiebreak-1', 'Semifinalist').copyWith(
        roundStartsAt: DateTime.utc(2026, 12, 30, 15, 2),
        lastMoveTime: DateTime(2026, 12, 30),
        gameDay: DateTime(2026, 12, 30),
      ),
      played('finals-game-1', 'Finalist'),
    ];
    for (final knockout in [true, false]) {
      final table = buildTournamentStandingsRoundTable(
        standings: [player],
        games: games.reversed.toList(),
        allowMultipleGamesPerStage: knockout,
      );
      expect(table.columns.map((column) => column.label), [
        'Semifinals · 1',
        'Semifinals · 2',
        'Tiebreak 1',
        'Finals · 1',
      ]);
      final cells = table.cellsFor(player);
      expect(cells.map((cell) => cell.game.gameId), [
        for (final game in games) game.gameId,
      ]);
      expect(cells.any((cell) => cell.isConflicted), isFalse);
    }
  });

  test('numbered rounds in any language stay numbered, before the playoff', () {
    final stages = [
      for (final slug in [
        'playoff-1',
        'runda-10',
        '3-rodada',
        'round-3-tiebreaks',
        'round-9-1-match-held-early',
        'week-2',
        'game-5',
      ])
        RoundStage(slug),
    ]..sort();
    expect(stages.map((stage) => stage.shortLabel), [
      '2',
      '3',
      '3 TB',
      '5',
      '9',
      '10',
      'TB 1',
    ]);
  });

  test('an unread roster never reads as no standings', () {
    const read = AsyncValue<Object?>.data([]);
    final failed = AsyncValue<Object?>.error('offline', StackTrace.empty);
    expect(
      whyStandingsEmpty([const AsyncValue<Object?>.loading()]),
      EmptyStandings.loading,
    );
    expect(whyStandingsEmpty([read, failed]), EmptyStandings.failed);
    expect(whyStandingsEmpty([read]), EmptyStandings.none);
    expect(whyStandingsEmpty(const []), EmptyStandings.none);
  });

  test('Brazil Round 5 conflicting pairings never synthesize round columns', () {
    final cards = [
      _card('Jardim, Frederico Rodrigues', 22798404, 2306),
      _card('Ribeiro, Matheus Mendes Domingues', 324226923, 2402),
      _card('Silva, Caio Henrique Angelico', 22777210, 2275),
      _card('Filgueiras, Nathan Felipe', 2188562, 2356),
      _card('Petti, Luca Giovanni', 161241, 2387),
      _card('Saiz Rodriguez, Daniel Evelio', 3523420, 2312),
      _card('Silva, Kaua Marques', 22701168, 2336),
      _card('Delgado Ramirez, Neuris', 3503631, 2493),
    ];
    final standings = [
      for (var i = 0; i < cards.length; i++)
        _standing(
          name: cards[i].name,
          fideId: cards[i].fideId!,
          rating: cards[i].rating,
          rank: i + 1,
        ),
    ];
    // Captured production rows: PGN rounds 5.1–5.5 identify boards,
    // while all five records belong to broadcast round mrLSOhHy.
    final games = [
      for (final row in [
        ('3oVrzcCV', 0, 1, 5),
        ('7DAIVRKz', 2, 3, 4),
        ('fB26EfZz', 4, 5, 2),
        ('kZZRILbD', 6, 7, 3),
        ('ZruEO6kC', 7, 4, 1),
      ])
        _game(
          id: row.$1,
          round: 'Round 5',
          white: cards[row.$2],
          black: cards[row.$3],
          status: GameStatus.ongoing,
        ).copyWith(
          tourId: 'eAhfBfzx',
          roundId: 'mrLSOhHy',
          roundSlug: 'round-5',
          boardNr: row.$4,
          pgn: '[Round "5.${row.$4}"]\n*',
        ),
    ];
    for (final input in [games, games.reversed.toList()]) {
      final table = buildTournamentStandingsRoundTable(
        standings: standings,
        games: input,
        officialResults: [
          OfficialRoundResults(
            roundId: 'mrLSOhHy',
            roundName: 'Round 5',
            roundNumber: 5,
            tourId: 'eAhfBfzx',
            results: [
              // Even a verified official result must not hide ambiguous records.
              OfficialRoundResult(
                playerName: cards[4].name,
                playerFideId: '${cards[4].fideId}',
                roundId: 'mrLSOhHy',
                roundName: 'Round 5',
                roundNumber: 5,
                tourId: 'eAhfBfzx',
                color: 'white',
                points: .5,
                opponentName: cards[5].name,
              ),
            ],
          ),
        ],
      );
      expect(table.columns.map((c) => c.label), ['5']);
      expect(table.columns.map((c) => c.id), ['5']);
      expect(table.rounds, [5]);
      for (final index in [4, 7]) {
        final cell = table.cellsFor(standings[index]).single;
        expect(cell.isConflicted, isTrue);
        expect(cell.recordedGame, isNull);
        expect(cell.resultText, '?');
        expect(cell.opponentName, isEmpty);
        expect(cell.opponentRank, isNull);
        expect(cell.opponentRating, isNull);
        expect(cell.nonPlayed, isFalse);
        expect(cell.isOngoing, isFalse);
        expect(cell.tooltipMessage, 'Conflicting game records for this round.');
      }
      // Every unambiguous player's cell keeps its exact source game.
      for (final entry in {0: 0, 1: 0, 2: 1, 3: 1, 5: 2, 6: 3}.entries) {
        expect(
          table.cellsFor(standings[entry.key]).single.isConflicted,
          isFalse,
        );
        expect(
          table.cellsFor(standings[entry.key]).single.recordedGame,
          same(games[entry.value]),
        );
      }
    }
  });

  test('double forfeits replace live rows and show zero for both players', () {
    final white = _standing(name: 'White', fideId: 1, rating: 2000, rank: 1);
    final black = _standing(name: 'Black', fideId: 2, rating: 2000, rank: 2);
    final live = _game(
      id: 'adjudicated',
      round: 'Round 1',
      white: _card('White', 1, 2000),
      black: _card('Black', 2, 2000),
      status: GameStatus.ongoing,
    );
    final adjudicated = live.copyWith(
      gameStatus: GameStatus.unknown,
      isDoubleForfeit: true,
    );
    for (final games in [
      [live, adjudicated],
      [adjudicated, live],
    ]) {
      final table = buildTournamentStandingsRoundTable(
        standings: [white, black],
        games: games,
      );
      for (final player in [white, black]) {
        final cell = table.cellsFor(player).single;
        expect(cell.resultText, '0');
        expect(cell.isOngoing, isFalse);
      }
    }
  });

  test(
    'maps round results and opponent tooltip from the player perspective',
    () {
      final standings = [
        _standing(
          name: 'Carlsen, Magnus',
          fideId: 1503014,
          rating: 2830,
          rank: 1,
        ),
        _standing(name: 'Gukesh D', fideId: 46616543, rating: 2750, rank: 12),
      ];
      final table = buildTournamentStandingsRoundTable(
        standings: standings,
        games: [
          _game(
            id: 'game-1',
            round: 'Round 1',
            white: _card('Carlsen, Magnus', 1503014, 2830),
            black: _card('Gukesh D', 46616543, 2750),
            status: GameStatus.blackWins,
          ),
        ],
      );

      expect(table.rounds, [1]);
      final carlsen = table.cellsFor(standings.first).single;
      expect(carlsen.resultText, '0');
      expect(carlsen.playedWhite, isTrue);
      expect(carlsen.opponentName, 'Gukesh D');
      expect(carlsen.tooltipMessage, '#12 Gukesh D · 2750');

      final gukesh = table.cellsFor(standings.last).single;
      expect(gukesh.resultText, '1');
      expect(gukesh.playedWhite, isFalse);
      expect(gukesh.tooltipMessage, '#1 Carlsen, Magnus · 2830');
    },
  );

  test(
    'keeps named stages but flags repeated round games deterministically',
    () {
      final player = _standing(
        name: 'Carlsen, Magnus',
        fideId: 1503014,
        rating: 2830,
        rank: 1,
      );
      final opponent = _standing(
        name: 'Opponent',
        fideId: 46616543,
        rating: 2750,
        rank: 2,
      );
      final white = _card(player.name, player.fideId!, player.score);
      final black = _card(opponent.name, opponent.fideId!, opponent.score);
      final games = [
        _game(
          id: 'round-1-b',
          round: 'Round 1',
          white: white,
          black: black,
          status: GameStatus.draw,
        ),
        _game(
          id: 'armageddon',
          round: 'Armageddon',
          white: black,
          black: white,
          status: GameStatus.blackWins,
        ),
        _game(
          id: 'finals',
          round: 'Finals',
          white: white,
          black: black,
          status: GameStatus.whiteWins,
        ),
        _game(
          id: 'round-1-a',
          round: 'Round 1',
          white: black,
          black: white,
          status: GameStatus.whiteWins,
        ),
        _game(
          id: 'tiebreak',
          round: 'Tiebreak',
          white: white,
          black: black,
          status: GameStatus.draw,
        ),
      ];

      final table = buildTournamentStandingsRoundTable(
        standings: [player, opponent],
        games: games,
      );
      final reversed = buildTournamentStandingsRoundTable(
        standings: [player, opponent],
        games: games.reversed.toList(),
      );

      expect(table.columns.map((column) => column.label), [
        '1',
        'Finals',
        'Tiebreak',
        'Armageddon',
      ]);
      expect(table.columns.map((column) => column.round), [
        1,
        null,
        null,
        null,
      ]);
      expect(table.cellsFor(player).first.isConflicted, isTrue);
      expect(table.cellsFor(player).first.recordedGame, isNull);
      expect(table.cellsFor(player).skip(1).map((cell) => cell.game.gameId), [
        'finals',
        'tiebreak',
        'armageddon',
      ]);
      expect(
        reversed.cellsFor(player).map((cell) => cell.recordedGame?.gameId),
        table.cellsFor(player).map((cell) => cell.recordedGame?.gameId),
      );
    },
  );

  test('retains scoped games through loading and error then accepts empty', () {
    final game = _game(
      id: 'retained-game',
      round: 'Round 1',
      white: _card('Carlsen, Magnus', 1503014, 2830),
      black: _card('Opponent', 46616543, 2750),
      status: GameStatus.whiteWins,
    );
    const detail = TourDetailViewModel(
      aboutTourModel: AboutTourModel(
        id: 'event-1',
        slug: 'event-1',
        name: 'Event',
        description: '',
        imageUrl: '',
        players: [],
        timeControl: '',
        date: '',
        location: '',
        websiteUrl: '',
        standingsUrl: '',
        tourUrl: '',
      ),
      liveTourIds: [],
      tours: [],
    );
    final dataSources = (
      tourDetail: const AsyncValue.data(detail),
      gamesTour: AsyncValue.data(
        GamesScreenModel(gamesTourModels: [game], pinnedGamedIs: const []),
      ),
    );
    final container = ProviderContainer(
      overrides: [
        _mergedGamesSourcesStateProvider.overrideWith((ref) => dataSources),
        completeGamesTourProvider('event-1').overrideWith((ref) {
          return ref
              .watch(_mergedGamesSourcesStateProvider)
              .gamesTour
              .whenData(
                (screen) => [
                  for (final model in screen.gamesTourModels)
                    Games(
                      id: model.gameId,
                      roundId: model.roundId,
                      roundSlug: model.roundSlug ?? model.roundId,
                      tourId: 'event-1',
                      tourSlug: 'event-1',
                    ),
                ],
              );
        }),
        mergedTournamentGamesSourceProvider.overrideWith(
          (ref) => ref.watch(_mergedGamesSourcesStateProvider),
        ),
      ],
    );
    addTearDown(container.dispose);
    final subscription = container.listen(
      mergedTournamentGamesProvider,
      (previous, next) {},
      fireImmediately: true,
    );
    addTearDown(subscription.close);

    expect(container.read(mergedTournamentGamesProvider), [same(game)]);

    container.read(_mergedGamesSourcesStateProvider.notifier).state = (
      tourDetail: const AsyncValue<TourDetailViewModel>.loading(),
      gamesTour: dataSources.gamesTour,
    );
    expect(container.read(mergedTournamentGamesProvider), [same(game)]);

    container.read(_mergedGamesSourcesStateProvider.notifier).state = (
      tourDetail: AsyncValue<TourDetailViewModel>.error(
        StateError('refresh failed'),
        StackTrace.empty,
      ),
      gamesTour: dataSources.gamesTour,
    );
    expect(container.read(mergedTournamentGamesProvider), [same(game)]);

    container.read(_mergedGamesSourcesStateProvider.notifier).state = (
      tourDetail: const AsyncValue.data(detail),
      gamesTour: AsyncValue.data(
        GamesScreenModel(gamesTourModels: const [], pinnedGamedIs: const []),
      ),
    );
    expect(container.read(mergedTournamentGamesProvider), isEmpty);
  });

  test('scopes round games to the standings snapshot tour IDs', () {
    const snapshot = PlayerTourStandingsSnapshot(
      broadcastId: 'event-a',
      selectedTourId: 'tour-a',
      tourIds: {'tour-a'},
      standings: <PlayerStandingModel>[],
    );
    final tourA = _game(
      id: 'game-a',
      round: 'Round 1',
      tourId: 'tour-a',
      white: _card('Player A', 1, 2500),
      black: _card('Player B', 2, 2450),
      status: GameStatus.draw,
    );
    final tourB = _game(
      id: 'game-b',
      round: 'Round 1',
      tourId: 'tour-b',
      white: _card('Player A', 1, 2500),
      black: _card('Player B', 2, 2450),
      status: GameStatus.whiteWins,
    );

    expect(scopeTournamentStandingsGames(snapshot, [tourA, tourB]), [tourA]);
  });

  test('authoritative FIDE-ID conflicts never fall back to player names', () {
    final first = _standing(
      name: 'Same Player',
      fideId: 111,
      rating: 2500,
      rank: 1,
    );
    final second = _standing(
      name: 'Same Player',
      fideId: 222,
      rating: 2450,
      rank: 2,
    );
    final table = buildTournamentStandingsRoundTable(
      standings: [first, second],
      games: [
        _game(
          id: 'conflicting-game',
          round: 'Round 1',
          white: _card('Same Player', 333, 2400),
          black: _card('Opponent', 444, 2350),
          status: GameStatus.whiteWins,
        ),
      ],
    );

    expect(table.cellsFor(first), isEmpty);
    expect(table.cellsFor(second), isEmpty);
  });

  testWidgets("a click on the opponent's name does not open the game", (
    tester,
  ) async {
    final opened = <String>[];
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: Scaffold(
            body: buildPlayerGameRowForTesting(
              game: _game(
                id: 'game',
                round: 'Round 1',
                white: _card('Muradli, Mahammad', 13409301, 2559),
                black: _card('Niemann, Hans Moke', 2093596, 2712),
                status: GameStatus.whiteWins,
              ),
              onOpenGame: () => opened.add('game'),
              onOpenOpponent: () => opened.add('opponent'),
            ),
          ),
        ),
      ),
    );
    final name = find.byType(PlayerNameLink);
    await tester.tap(name, kind: PointerDeviceKind.mouse);
    await tester.pump();
    expect(opened, ['opponent']);

    opened.clear();
    await tester.tapAt(
      tester.getCenter(name) + const Offset(300, 0),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();
    expect(opened, ['game']);
  });

  testWidgets('opens the exact game represented by a clicked round result', (
    tester,
  ) async {
    GamesTourModel? openedGame;
    List<GamesTourModel>? openedEventGames;
    void captureOpen(GamesTourModel game, List<GamesTourModel> eventGames) {
      openedGame = game;
      openedEventGames = eventGames;
    }

    final roundOne = _game(
      id: 'game-click-1',
      round: 'Round 1',
      white: _card('Carlsen, Magnus', 1503014, 2830),
      black: _card(
        'A Very Long Opponent Name That Must Not Move Rating',
        46616543,
        2750,
      ),
      status: GameStatus.whiteWins,
      source: GameSource.gamebase,
    );
    final roundTwo = _game(
      id: 'game-click-2',
      round: 'Round 2',
      white: _card(
        'A Very Long Opponent Name That Must Not Move Rating',
        46616543,
        2750,
      ),
      black: _card('Carlsen, Magnus', 1503014, 2830),
      status: GameStatus.draw,
      source: GameSource.gamebase,
    );
    final container = ProviderContainer(
      overrides: [
        playerTourStandingsSnapshotProvider.overrideWith(
          _LayoutStandingsNotifier.new,
        ),
        mergedTournamentGamesProvider.overrideWith(
          (ref) => [roundOne, roundTwo],
        ),
      ],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 840,
              height: 480,
              child: TournamentStandingsView(
                tabId: 'click-tab',
                tournamentId: 'event-1',
                photoResolver: (_) async => null,
                gameOpener: captureOpen,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('standings-round-1503014-2')));
    await tester.pumpAndSettle();

    expect(openedGame, same(roundTwo));
    expect(openedGame?.gameId, 'game-click-2');
    expect(openedEventGames, [same(roundOne), same(roundTwo)]);
  });

  testWidgets('newer delayed round click owns the in-place board destination', (
    tester,
  ) async {
    final repository = _ControlledGameHydrationRepository();
    final roundOne = _game(
      id: 'delayed-a',
      round: 'Round 1',
      white: _card('Carlsen, Magnus', 1503014, 2830),
      black: _card('Opponent', 46616543, 2750),
      status: GameStatus.whiteWins,
    );
    final roundTwo = _game(
      id: 'delayed-b',
      round: 'Round 2',
      white: _card('Opponent', 46616543, 2750),
      black: _card('Carlsen, Magnus', 1503014, 2830),
      status: GameStatus.draw,
    );
    final container = _roundOpenContainer(repository, [roundOne, roundTwo]);
    addTearDown(container.dispose);
    final tabId = _seedStandingsTabContext(container);

    await tester.pumpWidget(_standingsHarness(container, tabId: tabId));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('standings-round-1503014-1')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('standings-round-1503014-2')));
    await tester.pump();
    expect(repository.requests.map((request) => request.gameId), [
      'delayed-a',
      'delayed-b',
    ]);

    repository.complete('delayed-b', roundTwo);
    await tester.pumpAndSettle();

    expect(
      container.read(boardTabGameArgsByTabIdProvider)[tabId]?.gameId,
      'delayed-b',
    );

    repository.complete('delayed-a', roundOne);
    await tester.pumpAndSettle();
    expect(
      container.read(boardTabGameArgsByTabIdProvider)[tabId]?.gameId,
      'delayed-b',
    );
  });

  testWidgets('delayed round click cannot replace a changed tab context', (
    tester,
  ) async {
    final repository = _ControlledGameHydrationRepository();
    final game = _game(
      id: 'delayed-context',
      round: 'Round 1',
      white: _card('Carlsen, Magnus', 1503014, 2830),
      black: _card('Opponent', 46616543, 2750),
      status: GameStatus.whiteWins,
    );
    final container = _roundOpenContainer(repository, [game]);
    addTearDown(container.dispose);
    final tabId = _seedStandingsTabContext(container);

    await tester.pumpWidget(_standingsHarness(container, tabId: tabId));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('standings-round-1503014-1')));
    await tester.pump();
    expect(repository.requests, hasLength(1));

    container
        .read(desktopTabsProvider.notifier)
        .navigateActive(TabKind.library, title: 'Library');
    repository.complete('delayed-context', game);
    await tester.pumpAndSettle();

    expect(container.read(desktopTabsProvider).active?.kind, TabKind.library);
    expect(
      container.read(boardTabGameArgsByTabIdProvider),
      isNot(contains('tournaments-default')),
    );
  });

  testWidgets(
    'phone standings keep event rank through a search and open the scorecard',
    (tester) async {
      const player = PlayerStandingModel(
        countryCode: 'ESP',
        title: 'GM',
        name: 'García, María',
        score: 2512,
        scoreChange: 4,
        matchScore: '6.5 / 9',
        startNumber: 45,
        club: 'Chess Club',
        overallRank: 7,
        fideId: 1024,
      );
      final container = ProviderContainer(
        overrides: [
          playerTourStandingsSnapshotProvider.overrideWith(
            () => _RowsStandingsNotifier([
              _standing(
                name: 'Another player',
                fideId: 999,
                rating: 2700,
                rank: 1,
              ),
              player,
            ]),
          ),
        ],
      );
      addTearDown(container.dispose);
      final tabId = _seedStandingsTabContext(container);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 320,
                height: 480,
                child: TournamentStandingsView(
                  tabId: tabId,
                  tournamentId: 'event-1',
                  phoneQuery: 'garcia ESP',
                  photoResolver: (_) async => null,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('7'), findsOneWidget);
      expect(find.text('6½').hitTestable(), findsOneWidget);
      expect(find.text('2512'), findsOneWidget);
      expect(find.text('Another player'), findsNothing);
      expect(find.text('Chess Club'), findsNothing);
      expect(find.text('SNo'), findsNothing);
      await tester.tap(find.text('6½'));
      await tester.pump(const Duration(milliseconds: 250));
      await tester.pumpAndSettle();
      expect(
        container.read(desktopTabsProvider).active?.kind,
        TabKind.playerScoreCard,
      );
      expect(container.read(selectedPlayerProvider)?.name, player.name);
      expect(container.read(scoreCardHasEventContextProvider), isTrue);
    },
  );
}

ProviderContainer _roundOpenContainer(
  _ControlledGameHydrationRepository gameRepository,
  List<GamesTourModel> games,
) {
  return ProviderContainer(
    overrides: [
      currentBroadcastGames,
      gameRepositoryProvider.overrideWithValue(gameRepository),
      tourRepositoryProvider.overrideWithValue(_StaticLayoutRosterRepository()),
      playerTourStandingsSnapshotProvider.overrideWith(
        _LayoutStandingsNotifier.new,
      ),
      mergedTournamentGamesProvider.overrideWith((ref) => games),
      tournamentRosterRefreshIntervalProvider.overrideWithValue(
        const Duration(days: 1),
      ),
    ],
  );
}

String _seedStandingsTabContext(ProviderContainer container) {
  final tabId =
      container
          .read(desktopTabsProvider.notifier)
          .navigateActive(TabKind.tournamentDetail, title: 'Event')!;
  container.read(tournamentByTabIdProvider.notifier).state = {
    tabId: const GroupEventCardModel(
      id: 'event-1',
      title: 'Event',
      dates: '',
      maxAvgElo: 0,
      timeUntilStart: '',
      tourEventCategory: TourEventCategory.completed,
      timeControl: 'Standard',
      endDate: null,
      startDate: null,
    ),
  };
  container.read(tournamentDetailSegmentByTabIdProvider(tabId).notifier).state =
      TournamentDetailSegment.standings;
  return tabId;
}

Widget _standingsHarness(ProviderContainer container, {required String tabId}) {
  return UncontrolledProviderScope(
    container: container,
    child: MaterialApp(
      home: Scaffold(
        body: SizedBox(
          width: 840,
          height: 480,
          child: TournamentStandingsView(
            tabId: tabId,
            tournamentId: 'event-1',
            tournamentTitle: 'Event',
            photoResolver: (_) async => null,
          ),
        ),
      ),
    ),
  );
}

PlayerStandingModel _standing({
  required String name,
  required int fideId,
  required int rating,
  required int rank,
}) {
  return PlayerStandingModel(
    countryCode: 'FID',
    title: 'GM',
    name: name,
    score: rating,
    scoreChange: 0,
    matchScore: '0 / 0',
    fideId: fideId,
    overallRank: rank,
  );
}

PlayerCard _card(String name, int fideId, int rating) {
  return PlayerCard(
    name: name,
    federation: 'FID',
    title: 'GM',
    rating: rating,
    countryCode: 'FID',
    team: null,
    fideId: fideId,
  );
}

GamesTourModel _game({
  required String id,
  required String round,
  required PlayerCard white,
  required PlayerCard black,
  required GameStatus status,
  GameSource source = GameSource.supabase,
  String tourId = 'event-1',
}) {
  return GamesTourModel(
    gameId: id,
    source: source,
    whitePlayer: white,
    blackPlayer: black,
    whiteTimeDisplay: '--:--',
    blackTimeDisplay: '--:--',
    whiteClockCentiseconds: 0,
    blackClockCentiseconds: 0,
    gameStatus: status,
    roundId: 'round-id-$round',
    roundSlug: round,
    tourId: tourId,
  );
}

class _RowsStandingsNotifier extends PlayerTourScreenNotifier {
  _RowsStandingsNotifier(this.rows);

  final List<PlayerStandingModel> rows;

  @override
  Future<PlayerTourStandingsSnapshot> build() async {
    return PlayerTourStandingsSnapshot(
      tourIds: const {'event-1'},
      standings: rows,
    );
  }
}

class _LayoutStandingsNotifier extends PlayerTourScreenNotifier {
  @override
  Future<PlayerTourStandingsSnapshot> build() async {
    return PlayerTourStandingsSnapshot(
      tourIds: const {'event-1'},
      standings: [
        _standing(
          name: 'Carlsen, Magnus',
          fideId: 1503014,
          rating: 2830,
          rank: 1,
        ).copyWith(
          matchScore: '1 / 1',
          tiebreaks: const [
            PublishedTiebreak(
              points: 9.5,
              description: 'Buchholz Cut-1',
              extendedCode: 'TB1',
            ),
          ],
        ),
        _standing(
          name: 'A Very Long Opponent Name That Must Not Move Rating',
          fideId: 46616543,
          rating: 2750,
          rank: 2,
        ).copyWith(matchScore: '0 / 1'),
      ],
    );
  }
}

class _StaticLayoutRosterRepository implements TourRepository {
  @override
  Future<List<TournamentPlayer>> getTourPlayers(String tourId) async {
    expect(tourId, 'event-1');
    return [
      TournamentPlayer(
        federation: 'FID',
        name: 'Carlsen, Magnus',
        title: 'GM',
        fideId: 1503014,
        played: 2,
        rating: 2830,
        score: 1.5,
      ),
      TournamentPlayer(
        federation: 'FID',
        name: 'Opponent',
        title: 'GM',
        fideId: 46616543,
        played: 2,
        rating: 2750,
        score: 0.5,
      ),
    ];
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _ControlledGameHydrationRepository implements GameRepository {
  final requests = <({String gameId, Completer<Games> completer})>[];

  @override
  Future<Games> getGameWithPGN(String gameId) {
    final completer = Completer<Games>();
    requests.add((gameId: gameId, completer: completer));
    return completer.future;
  }

  void complete(String gameId, GamesTourModel game) {
    requests
        .singleWhere((request) => request.gameId == gameId)
        .completer
        .complete(_hydratedGame(game));
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

Games _hydratedGame(GamesTourModel game) {
  Player toPlayer(PlayerCard card) {
    return Player(
      name: card.name,
      title: card.title,
      rating: card.rating,
      fideId: card.fideId ?? 0,
      fed: card.federation,
      clock: 0,
      team: card.team ?? '',
    );
  }

  return Games(
    id: game.gameId,
    roundId: game.roundId,
    roundSlug: game.roundSlug ?? '',
    tourId: game.tourId,
    tourSlug: game.tourSlug ?? '',
    players: [toPlayer(game.whitePlayer), toPlayer(game.blackPlayer)],
    status: game.gameStatus.displayText,
    pgn: '1. e4 e5 ${game.gameStatus.displayText}',
  );
}
