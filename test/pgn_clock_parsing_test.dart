import 'package:chessever/repository/supabase/game/games.dart';
import 'package:chessever/screens/chessboard/analysis/chess_game.dart';
import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever/utils/pgn_clock_utils.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('pgn clock utils', () {
    test('extracts clock strings from supported PGN clock formats', () {
      expect(extractPgnClockStringFromComment('{ [%clk 1:00:00] }'), '1:00:00');
      expect(extractPgnClockStringFromComment('{ [%clk 12:34] }'), '12:34');
      expect(
        extractPgnClockStringFromComment('{ [%clk 0:00:15.5] }'),
        '0:00:15',
      );
    });

    test('formats raw PGN clock strings for board display', () {
      expect(formatPgnClockForDisplay('0:03:00'), '03:00');
      expect(formatPgnClockForDisplay('12:34'), '12:34');
      expect(formatPgnClockForDisplay('1:00:05'), '1:00:05');
      expect(formatClockDisplayFromSeconds(179), '02:59');
    });

  });

  group('ChessGame.fromPgn', () {
    test('captures MM:SS and fractional clock comments in the mainline', () {
      const pgn =
          '1. d4 { [%clk 0:03:00] } 1... c5 { [%clk 0:02:59.8] } 2. e4 { [%clk 12:34] }';

      final game = ChessGame.fromPgn('game-1', pgn);

      expect(game.mainline, hasLength(3));
      expect(game.mainline[0].clockTime, '0:03:00');
      expect(game.mainline[1].clockTime, '0:02:59');
      expect(game.mainline[2].clockTime, '12:34');
    });
  });

  group('GamesTourModel.fromGame', () {
    test('falls back to PGN clocks when live snapshots are absent', () {
      const pgn =
          '1. d4 { [%clk 0:03:00] } 1... c5 { [%clk 0:03:00] } '
          '2. e4 { [%clk 0:02:58] } 2... cxd4 { [%clk 0:02:59] } '
          '3. c3 { [%clk 0:02:58] }';

      final game = Games(
        id: 'game-1',
        roundId: 'round-1',
        roundSlug: 'round-1',
        tourId: 'tour-1',
        tourSlug: 'tour-1',
        lastMove: 'c2c3',
        status: '*',
        pgn: pgn,
        players: [
          Player(
            name: 'White, Player',
            title: 'GM',
            rating: 2700,
            fideId: 1,
            fed: 'NOR',
            clock: 0,
            team: '',
          ),
          Player(
            name: 'Black, Player',
            title: 'GM',
            rating: 2680,
            fideId: 2,
            fed: 'IND',
            clock: 0,
            team: '',
          ),
        ],
      );

      final model = GamesTourModel.fromGame(game);

      expect(model.whiteClockSeconds, 178);
      expect(model.blackClockSeconds, 179);
      expect(model.whiteTimeDisplay, '02:58');
      expect(model.blackTimeDisplay, '02:59');
    });
  });
}
