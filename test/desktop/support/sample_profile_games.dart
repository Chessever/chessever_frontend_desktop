import 'package:chessever/screens/player_profile/provider/player_profile_provider.dart';
import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever/widgets/game_filter/game_filter_model.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

class SampleProfileGames extends StateNotifier<PlayerProfileGamesState>
    implements PlayerProfileGamesNotifier {
  SampleProfileGames(PlayerProfileKey key, {required bool empty})
    : super(
        PlayerProfileGamesState(
          playerKey: key,
          allGames: [
            for (final (index, (opponent, country, code))
                in [
                  if (!empty) ...[
                    ('Caruana, Fabiano', 'USA', 'US'),
                    ('Caruana, Fabiano', 'USA', 'US'),
                    ('So, Wesley', 'USA', 'US'),
                    ('Giri, Anish', 'NED', 'NL'),
                    ('Nakamura, Hikaru', 'USA', 'US'),
                  ],
                ].indexed)
              GamesTourModel(
                gameId: 'game-$index',
                gameDay: DateTime(2026, 1, 26 - index),
                eco: index == 0 ? 'B90' : 'C88',
                source: GameSource.twic,
                whitePlayer: PlayerCard(
                  name: key.playerName,
                  title: 'GM',
                  federation: 'NOR',
                  countryCode: 'NO',
                  rating: 2800,
                  team: null,
                ),
                blackPlayer: PlayerCard(
                  name: opponent,
                  title: 'GM',
                  federation: country,
                  countryCode: code,
                  rating: 2770,
                  team: null,
                ),
                whiteTimeDisplay: '--:--',
                blackTimeDisplay: '--:--',
                whiteClockCentiseconds: 0,
                blackClockCentiseconds: 0,
                gameStatus:
                    [
                      GameStatus.whiteWins,
                      GameStatus.draw,
                      GameStatus.blackWins,
                    ][index % 3],
                roundId: 'round',
                tourId: 'event',
                eventName: 'Invitational',
              ),
          ],
        ),
      );

  // The public endpoint scopes the returned page to the player's result.
  late final _unfiltered = state.allGames;
  @override
  void mergeFilter({
    GameTimeControlFilter? timeControl,
    GameColorFilter? color,
    GameEcoFilter? eco,
    GameOnlineFilter? online,
    GameResultFilter? result,
    PlayerResultFilter? playerResultFilter,
    String? searchQuery,
  }) {
    final resultScope = playerResultFilter ?? state.playerResultFilter;
    state = state.copyWith(
      allGames:
          _unfiltered
              .where(
                (game) => switch (resultScope) {
                  PlayerResultFilter.win =>
                    game.gameStatus == GameStatus.whiteWins,
                  PlayerResultFilter.loss =>
                    game.gameStatus == GameStatus.blackWins,
                  PlayerResultFilter.draw => game.gameStatus == GameStatus.draw,
                  PlayerResultFilter.all => true,
                },
              )
              .toList(),
      filter: state.filter.copyWith(
        timeControl: timeControl,
        color: color,
        eco: eco,
      ),
      playerResultFilter: playerResultFilter ?? state.playerResultFilter,
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

const sampleProfileAnalytics = PlayerAnalytics(
  openingStats: [
    OpeningStatistic(
      eco: 'C88',
      openingName: 'Ruy Lopez',
      count: 128,
      wins: 65,
      draws: 45,
      losses: 18,
    ),
  ],
  colorStats: ColorStatistics(
    whiteGames: 1500,
    whiteWins: 750,
    whiteDraws: 610,
    whiteLosses: 140,
    blackGames: 1500,
    blackWins: 460,
    blackDraws: 820,
    blackLosses: 220,
  ),
  resultStats: ResultStatistics(
    totalGames: 3000,
    wins: 1210,
    draws: 1430,
    losses: 360,
  ),
  recentForm: [1, 0.5, 0, 1, 1, 1, 0.5, 1, 0.5, 0.5],
  avgOpponentRating: 2679,
);
