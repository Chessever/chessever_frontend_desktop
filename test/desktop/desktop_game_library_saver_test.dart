import 'package:chessever/utils/broadcast_game_date.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:chessever/desktop/services/desktop_game_library_saver.dart';
import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';

void main() {
  group('mergeDesktopGameMetadataForLibrary', () {
    test(
      'does not overwrite PGN black player with placeholder TWIC row data',
      () {
        final metadata = <String, dynamic>{
          'White': 'Grining, Maria',
          'Black': 'Dietrich, Anja',
          'Date': '2026.06.04',
          'ECO': 'C54',
          'Result': '1-0',
        };
        final game = _desktopGame(
          whiteName: 'Grining, Maria',
          blackName: '?',
          result: GameStatus.whiteWins,
          gameDay: DateTime(2026, 6, 4),
        );

        final merged = mergeDesktopGameMetadataForLibrary(metadata, game);

        expect(merged['White'], 'Grining, Maria');
        expect(merged['Black'], 'Dietrich, Anja');
        expect(merged['Date'], '2026.06.04');
        expect(merged['ECO'], 'C54');
        expect(merged['Result'], '1-0');
      },
    );

    test('fills date and ECO from desktop row when copied PGN lacks tags', () {
      final metadata = <String, dynamic>{
        'White': 'GM Caruana, Fabiano',
        'Black': 'GM Sindarov, Javokhir',
        'Result': '1/2-1/2',
      };
      final game = _desktopGame(
        whiteName: 'GM Caruana, Fabiano',
        blackName: 'GM Sindarov, Javokhir',
        whiteRating: 2788,
        blackRating: 2776,
        result: GameStatus.draw,
        gameDay: DateTime(2026, 5, 14),
        eco: 'C54',
      );

      final merged = mergeDesktopGameMetadataForLibrary(metadata, game);

      expect(merged['Date'], '2026.05.14');
      expect(merged['ECO'], 'C54');
      expect(merged['WhiteElo'], '2788');
      expect(merged['BlackElo'], '2776');
    });
  });

  test('a broadcast game carries the day of its round', () {
    String dateOf(String stamped, DateTime start, Duration lastMove) {
      final metadata = <String, dynamic>{'Date': stamped, 'UTCDate': stamped};
      correctBroadcastPgnDate(
        metadata,
        roundStartsAt: start,
        lastMoveTime: start.add(lastMove),
      );
      expect(metadata['UTCDate'], metadata['Date']);
      return metadata['Date'] as String;
    }

    const game = Duration(hours: 4);
    // Groningen, round 9: boards created a week before.
    final start = DateTime.utc(2026, 12, 24, 9);
    expect(dateOf('2026.12.17', start, game), '2026.12.24');
    expect(dateOf('2026.12.23', start, game), '2026.12.24');
    expect(dateOf('2026.12.24', start, game), '2026.12.24');
    // An evening round in the Americas is already the next day in UTC.
    final evening = DateTime.utc(2026, 4, 5, 0, 10);
    expect(dateOf('2026.04.04', evening, game), '2026.04.04');
    // Played off schedule, stamped later, or a classic replayed.
    expect(dateOf('2026.12.17', start, const Duration(days: 2)), '2026.12.17');
    expect(dateOf('2026.12.26', start, game), '2026.12.26');
    expect(dateOf('1972.07.11', start, game), '1972.07.11');
  });
}

GamesTourModel _desktopGame({
  required String whiteName,
  required String blackName,
  int whiteRating = 0,
  int blackRating = 0,
  GameStatus result = GameStatus.unknown,
  DateTime? gameDay,
  String? eco,
}) {
  return GamesTourModel(
    gameId: 'g1',
    source: GameSource.twic,
    whitePlayer: _player(whiteName, rating: whiteRating),
    blackPlayer: _player(blackName, rating: blackRating),
    whiteTimeDisplay: '--:--',
    blackTimeDisplay: '--:--',
    whiteClockCentiseconds: 0,
    blackClockCentiseconds: 0,
    gameStatus: result,
    roundId: 'round1',
    tourId: 'twic',
    gameDay: gameDay,
    eco: eco,
  );
}

PlayerCard _player(String name, {int rating = 0}) {
  return PlayerCard(
    name: name,
    federation: '',
    title: '',
    rating: rating,
    countryCode: '',
    team: null,
  );
}
