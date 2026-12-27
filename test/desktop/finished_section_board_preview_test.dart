import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever/screens/tour_detail/games_tour/widgets/game_card_wrapper/live_game_card_provider.dart';
import 'package:flutter_test/flutter_test.dart';

const _startFen = 'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1';
final _moveTime = DateTime.utc(2026, 10, 16, 17);

// Played positions captured from the public U.S. Championship round-7 rows.
// Tournament preview payloads intentionally omit PGN; FEN must stand alone.
final _women = <GamesTourModel>[
  _game(
    'women-1',
    '8/8/2nk4/8/R2p1PP1/3BbK2/8/8 b - - 0 60',
    'g3g4',
    GameStatus.whiteWins,
    'women',
  ),
  _game(
    'women-2',
    '1r6/6k1/p2R1B2/2K2bP1/2P5/1P6/P7/8 b - - 9 53',
    'd8f6',
    GameStatus.whiteWins,
    'women',
  ),
  _game(
    'women-3',
    '6k1/p5p1/8/7R/Pq5P/2p5/2P1R3/1K6 w - - 1 48',
    'd4b4',
    GameStatus.blackWins,
    'women',
  ),
  _game(
    'women-4',
    '7k/6pp/4b3/p3P3/Pp3P1q/2p1nQ2/3rB2P/B5RK w - - 0 47',
    'f5e3',
    GameStatus.blackWins,
    'women',
  ),
  _game(
    'women-5',
    '8/1q3pk1/5p1p/8/p5P1/P3QK1P/5P2/8 w - - 28 49',
    'b3b7',
    GameStatus.draw,
    'women',
  ),
  _game(
    'women-6',
    '8/8/p4p1p/Pp5P/1P3Pk1/R1n5/1Nrr4/K6R w - - 8 51',
    'g2d2',
    GameStatus.blackWins,
    'women',
  ),
];

GamesTourModel _game(
  String id,
  String fen,
  String lastMove,
  GameStatus status,
  String tour,
) {
  PlayerCard player(String side) => PlayerCard(
    name: '$side $id',
    federation: 'USA',
    title: '',
    rating: 2400,
    countryCode: 'USA',
    team: null,
  );
  return GamesTourModel(
    gameId: id,
    whitePlayer: player('White'),
    blackPlayer: player('Black'),
    whiteTimeDisplay: '--:--',
    blackTimeDisplay: '--:--',
    whiteClockCentiseconds: 0,
    blackClockCentiseconds: 0,
    gameStatus: status,
    roundId: '$tour-round-7',
    tourId: tour,
    fen: fen,
    lastMove: lastMove,
    lastMoveTime: _moveTime,
  );
}

void main() {
  test(
    'finished-position recovery is restricted to incomplete same-game seeds',
    () {
      final finished = _women.first;
      final placeholder = finished.copyWith(
        fen: _startFen,
        clearLastMove: true,
        lastMoveTime: _moveTime.add(const Duration(minutes: 1)),
      );
      for (final seed in [
        placeholder,
        placeholder.copyWith(clearFen: true),
        placeholder.copyWith(pgn: '[Event "Header only"]\n\n*'),
      ]) {
        expect(shouldReplaceBaseGame(seed, finished), isTrue);
        expect(
          shouldReplaceBaseGame(
            seed,
            finished.copyWith(clearLastMoveTime: true),
          ),
          isTrue,
        );
      }
      expect(
        shouldReplaceBaseGame(
          placeholder.copyWith(pgn: '[SetUp "1"]\n[FEN "$_startFen"]\n\n*'),
          finished,
        ),
        isFalse,
        reason: 'An explicit zero-move reset is not a placeholder.',
      );
      expect(
        shouldReplaceBaseGame(
          finished.copyWith(
            lastMoveTime: _moveTime.add(const Duration(minutes: 1)),
          ),
          finished,
        ),
        isFalse,
        reason: 'A played position retains ordinary freshness arbitration.',
      );
      expect(
        shouldReplaceBaseGame(
          placeholder,
          finished.copyWith(gameStatus: GameStatus.ongoing),
        ),
        isFalse,
      );
      expect(
        shouldReplaceBaseGame(
          placeholder,
          finished.copyWith(gameId: 'other-game'),
        ),
        isFalse,
      );
      expect(
        shouldReplaceBaseGame(
          placeholder,
          finished.copyWith(source: GameSource.gamebase),
        ),
        isFalse,
      );
      expect(
        shouldReplaceBaseGame(
          placeholder,
          finished.copyWith(fen: _startFen.replaceAll('0 1', '0 99')),
        ),
        isFalse,
        reason: 'A move counter alone does not prove played-position recovery.',
      );
      expect(
        shouldReplaceBaseGame(
          placeholder,
          finished.copyWith(fen: _startFen, clearLastMove: true),
        ),
        isFalse,
        reason: 'A genuine unplayed result must not invent a played position.',
      );
      expect(
        shouldReplaceBaseGame(
          placeholder,
          finished.copyWith(
            fen: _startFen,
            pgn: '1. Nf3 Nf6 2. Ng1 Ng8 1/2-1/2',
            lastMove: 'f6g8',
            gameStatus: GameStatus.draw,
          ),
        ),
        isTrue,
        reason: 'A real PGN can finish with the initial piece arrangement.',
      );
    },
  );
}
