import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever/widgets/game_filter/game_filter_model.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'shared finish filter keeps games ending inside the selected move cap',
    () {
      final short = _game(
        'short',
        pgn: '[Result "1-0"]\n\n1. e4 e5 2. Nf3 Nc6 15. Qxf7# 1-0',
      );
      final long = _game(
        'long',
        pgn: '[Result "1-0"]\n\n1. d4 Nf6 20. Rc1 c6 26. Qb3 1-0',
      );

      final filtered = GameFilterHelper.applyFilter([
        short,
        long,
      ], GameFilter(finish: GameFinishFilter.byMove20));

      expect(filtered.map((game) => game.gameId), ['short']);
    },
  );

  test('shared rating filter uses average game rating', () {
    final highTopLowAverage = _game(
      'mixed',
      whiteRating: 2600,
      blackRating: 1800,
    );
    final highAverage = _game(
      'high-average',
      whiteRating: 2400,
      blackRating: 2400,
    );

    final filtered = GameFilterHelper.applyFilter([
      highTopLowAverage,
      highAverage,
    ], GameFilter(minRating: 2300));

    expect(filtered.map((game) => game.gameId), ['high-average']);
  });
}

GamesTourModel _game(
  String id, {
  String? pgn,
  int whiteRating = 2700,
  int blackRating = 2700,
}) {
  return GamesTourModel(
    gameId: id,
    source: GameSource.twic,
    whitePlayer: _player('White', rating: whiteRating),
    blackPlayer: _player('Black', rating: blackRating),
    whiteTimeDisplay: '--:--',
    blackTimeDisplay: '--:--',
    whiteClockCentiseconds: 0,
    blackClockCentiseconds: 0,
    gameStatus: GameStatus.whiteWins,
    roundId: 'round-1',
    tourId: 'event-1',
    pgn: pgn,
    lastMoveTime: DateTime.utc(2026),
  );
}

PlayerCard _player(String name, {required int rating}) {
  return PlayerCard(
    name: name,
    federation: '',
    title: '',
    rating: rating,
    countryCode: '',
    team: null,
  );
}
