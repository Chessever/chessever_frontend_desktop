import 'support/current_broadcast_games.dart';

import 'package:chessever/desktop/state/active_board_game.dart';
import 'package:chessever/desktop/state/desktop_tabs.dart';
import 'package:chessever/desktop/state/event_player_board_games.dart';
import 'package:chessever/desktop/state/tournament_games.dart';
import 'package:chessever/desktop/widgets/tournament_games_view.dart';
import 'package:chessever/screens/chessboard/provider/chess_board_screen_provider_new.dart';
import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

EventPlayerBoardScope scope({String player = 'Player', int fide = 101}) =>
    EventPlayerBoardScope(
      tourIds: ['event-a', 'event-a-page-2'],
      playerName: player,
      fideId: fide,
      eventTitle: 'Event A',
      eventBroadcastId: 'parent-a',
    );

TournamentGameSummary summary(
  int round, {
  String tour = 'event-a',
  int fide = 101,
}) => TournamentGameSummary(
  id: '$tour-$fide-r$round',
  name: 'Round $round',
  whitePlayer: 'Player',
  blackPlayer: 'Opponent',
  whiteFideId: fide,
  hasPgn: true,
  tourId: tour,
  roundId: 'round-$round',
  roundLabel: '$round',
  whiteCustomPoints: 0,
  blackCustomPoints: 1.5,
);

GamesTourModel model(int round) => GamesTourModel(
  gameId: 'event-a-101-r$round',
  whitePlayer: PlayerCard(
    name: 'Player',
    fideId: 101,
    federation: '',
    title: '',
    rating: 2500,
    countryCode: '',
    team: null,
    customPoints: 0,
  ),
  blackPlayer: PlayerCard(
    name: 'Opponent',
    fideId: 202,
    federation: '',
    title: '',
    rating: 2400,
    countryCode: '',
    team: null,
    customPoints: 1.5,
  ),
  whiteTimeDisplay: '',
  blackTimeDisplay: '',
  whiteClockCentiseconds: 0,
  blackClockCentiseconds: 0,
  gameStatus: GameStatus.draw,
  roundId: 'round-$round',
  tourId: 'event-a',
  source: GameSource.supabase,
  pgn: '1. e4 e5 *',
);

void main() {
  test(
    'exact identity and event scope retain all seven rounds, newest first',
    () {
      final rows = eventPlayerBoardGames(scope(), [
        for (var r = 1; r <= 7; r++) summary(r),
        summary(7, fide: 999), // Namesake in the same event.
        summary(8, tour: 'event-b'), // Same player in another event.
        summary(7), // Duplicate from card/current live row.
      ]);
      expect(rows.map((row) => row.roundLabel), [
        '7',
        '6',
        '5',
        '4',
        '3',
        '2',
        '1',
      ]);
      expect(rows.first.whiteCustomPoints, 0);
      expect(rows.first.blackCustomPoints, 1.5);
    },
  );

  test(
    'tab args stay ordinary event viewing and do not create a round rail',
    () {
      final args = buildTournamentBoardTabArgs(
        model(7),
        scope().title,
        eventGames: [for (var r = 7; r >= 1; r--) model(r)],
        eventBroadcastId: 'parent-a',
        eventPlayerScope: scope(),
      );
      expect(args.eventGamesKey, isNull);
      expect(args.viewSource, ChessboardView.tour);
      expect(args.routeGamesContinuation, isNull);
      expect(args.label, 'Player · Event A');
      expect(args.gameListSelectedId, 'event-a-101-r7');
      expect(args.eventGames, hasLength(7));
      expect(args.sourceGame!.whitePlayer.customPoints, 0);
    },
  );

  test('different players and ordinary event tabs do not reuse each other', () {
    final container = ProviderContainer(overrides: [currentBroadcastGames]);
    addTearDown(container.dispose);
    final original = buildTournamentBoardTabArgs(model(7), 'Event A');
    final eventTab = openBoardGameTabFromContainer(
      container,
      original,
      reuseExisting: false,
    );
    final playerArgs = buildTournamentBoardTabArgs(
      model(7),
      scope().title,
      eventPlayerScope: scope(),
    );
    final playerTab = openBoardGameTabFromContainer(
      container,
      playerArgs,
      reuseExisting: true,
    );
    expect(playerTab, isNot(eventTab));
    expect(
      container.read(boardTabGameArgsByTabIdProvider)[eventTab],
      same(original),
    );
    final opponentArgs = playerArgs.copyWith(
      eventPlayerScope: scope(player: 'Opponent', fide: 202),
    );
    final opponentTab = openBoardGameTabFromContainer(
      container,
      opponentArgs,
      reuseExisting: true,
    );
    expect(opponentTab, isNot(playerTab));
    expect(
      container
          .read(desktopTabsProvider)
          .tabs
          .singleWhere((tab) => tab.id == opponentTab)
          .title,
      'Opponent · Event A',
    );
    expect(openBoardGameTabFromContainer(container, original), eventTab);
    expect(
      container
          .read(boardTabGameArgsByTabIdProvider)[playerTab]!
          .eventPlayerScope!
          .playerName,
      'Player',
    );
  });
}
