import 'package:chessever/screens/standings/utils/fide_rating_change.dart';
import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:flutter_test/flutter_test.dart';

// The phone's tests of the same two functions
// (chessever-frontend test/standings/fide_rating_change_test.dart), on the
// desktop's models. Keep the cases in step with that file.

PlayerCard _card(String name, int rating) => PlayerCard(
  name: name,
  federation: '',
  title: '',
  rating: rating,
  countryCode: '',
  team: null,
);

/// One game of IM Atilla Kuru (2523; K 10 classical, K 40 rapid) in the
/// Croatian Team Championship 2026, as a tournament list holds it: no PGN,
/// the event labelled rapid, the section classical.
GamesTourModel _kuruGame(
  int round,
  int opponent,
  GameStatus status, {
  required bool white,
  String? fen,
  String? lastMove = 'e2e4',
  String? clockText = '90/40 + 30 min + 30 sec/move',
  String? declared = 'standard',
}) {
  final kuru = _card('Kuru, Atilla', 2523);
  final other = _card('Opponent $round', opponent);
  return GamesTourModel(
    gameId: 'r$round',
    roundId: 'r$round',
    roundSlug: 'round-$round',
    tourId: 'EkpniHMl',
    whitePlayer: white ? kuru : other,
    blackPlayer: white ? other : kuru,
    whiteTimeDisplay: '',
    blackTimeDisplay: '',
    whiteClockCentiseconds: 0,
    blackClockCentiseconds: 0,
    gameStatus: status,
    fen: fen ?? '8/8/8/4k3/8/4K3/8/8 w - - 0 60',
    lastMove: lastMove,
    timeControl: 'rapid',
    timeControlText: clockText,
    fideTimeControl: declared,
  );
}

final _kuruEvent = [
  _kuruGame(1, 2615, GameStatus.whiteWins, white: false),
  // Black never moved: a forfeit recorded after 1. d4.
  _kuruGame(
    2,
    2550,
    GameStatus.whiteWins,
    white: true,
    fen: 'rnbqkbnr/pppppppp/8/8/3P4/8/PPP1PPPP/RNBQKBNR b KQkq - 0 1',
    lastMove: 'd2d4',
  ),
  _kuruGame(3, 2630, GameStatus.whiteWins, white: false),
  _kuruGame(4, 2526, GameStatus.draw, white: false),
  _kuruGame(5, 2585, GameStatus.draw, white: true),
  _kuruGame(6, 2523, GameStatus.draw, white: false),
  _kuruGame(7, 2648, GameStatus.draw, white: true),
  _kuruGame(8, 2608, GameStatus.whiteWins, white: false),
  _kuruGame(9, 2566, GameStatus.whiteWins, white: true),
];

void main() {
  group('a classical section under an event labelled rapid', () {
    test('every game is on the classical list', () {
      expect(_kuruEvent.map(ratingPoolForGame).toSet(), {'standard'});
    });

    test('a row cached before the section label was read', () {
      // The disk cache holds the clock text and the event label, not the
      // section's own label: the clock is enough.
      expect(
        ratingPoolForGame(
          _kuruGame(
            1,
            2615,
            GameStatus.whiteWins,
            white: false,
            declared: null,
          ),
        ),
        'standard',
      );
    });

    test('with nothing from the section, the event label stands', () {
      expect(
        ratingPoolForGame(
          _kuruGame(
            1,
            2615,
            GameStatus.whiteWins,
            white: false,
            declared: null,
            clockText: null,
          ),
        ),
        'rapid',
      );
    });
  });

  group('isUnplayedGame', () {
    final played = _kuruEvent.first;
    final forfeit = _kuruEvent[1];

    test('a result after one move, Black still to reply', () {
      expect(isUnplayedGame(forfeit), isTrue);
      expect(isUnplayedGame(played), isFalse);
    });

    test('a game still being played after one move is not a forfeit', () {
      expect(
        isUnplayedGame(forfeit.copyWith(gameStatus: GameStatus.ongoing)),
        isFalse,
      );
    });

    test('both sides moved', () {
      expect(
        isUnplayedGame(
          forfeit.copyWith(
            fen: 'rnbqkbnr/pppp1ppp/8/4p3/3P4/8/PPP1PPPP/RNBQKBNR w KQkq - 0 2',
            lastMove: 'e7e5',
          ),
        ),
        isFalse,
      );
    });

    test('a result with no move at all is not decided here', () {
      // A board that was not relayed looks the same as a no-show.
      final noMoves = GamesTourModel(
        gameId: 'g',
        roundId: 'r',
        tourId: 't',
        whitePlayer: _card('A', 2400),
        blackPlayer: _card('B', 2400),
        whiteTimeDisplay: '',
        blackTimeDisplay: '',
        whiteClockCentiseconds: 0,
        blackClockCentiseconds: 0,
        gameStatus: GameStatus.blackWins,
        fen: 'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1',
      );
      expect(isUnplayedGame(noMoves), isFalse);
    });

    // A no-show with no move at all: 0-1, the start position, no last move.
    GamesTourModel noShow({String? pgn}) => GamesTourModel(
      gameId: 'wxD4860L',
      roundId: 'r',
      tourId: 'EkpniHMl',
      whitePlayer: _card('Motylev, Alexander', 2550),
      blackPlayer: _card('Opponent', 2600),
      whiteTimeDisplay: '',
      blackTimeDisplay: '',
      whiteClockCentiseconds: 0,
      blackClockCentiseconds: 0,
      gameStatus: GameStatus.blackWins,
      fen: 'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1',
      pgn: pgn,
    );

    test('the PGN says so, and a double forfeit', () {
      expect(
        isUnplayedGame(noShow(pgn: '[Termination "Unplayed"]\n\n0-1')),
        isTrue,
      );
      expect(
        isUnplayedGame(noShow(pgn: '[Termination "White wins by forfeit"]')),
        isTrue,
      );
      expect(isUnplayedGame(noShow(pgn: '[Termination "Walkover"]')), isTrue);
      expect(isUnplayedGame(played.copyWith(isDoubleForfeit: true)), isTrue);
      // The same row from a board that was not relayed.
      expect(isUnplayedGame(noShow(pgn: '[Result "0-1"]\n\n0-1')), isFalse);
      expect(isUnplayedGame(noShow()), isFalse);
    });

    test('a no-show on chess.com has no move and says how it ended', () {
      // Freestyle Friday: White never moved and lost on time. The same
      // round has "1. f4" and then a timeout, unplayed by position.
      expect(
        isUnplayedGame(noShow(pgn: '[Termination "timeout"]\n\n0-1')),
        isTrue,
      );
      expect(
        isUnplayedGame(noShow(pgn: '[Termination "aborted"]\n\n0-1')),
        isTrue,
      );
      // A game with moves that ended on time is a game.
      expect(
        isUnplayedGame(
          noShow(pgn: '[Termination "timeout"]\n\n1. e4 e5 2. Nf3 0-1'),
        ),
        isFalse,
      );
    });

    test('a played game whose stored position never left move 1', () {
      // Marshall August Premier Open 2026, R5KKecYu: nine plies in the PGN,
      // the row's position still after 1. e4. Lichess rated it.
      final stuck = forfeit.copyWith(
        pgn:
            '[White "Jain"]\n[Black "Shevelenko"]\n[Result "1-0"]\n\n'
            '1. e4 { [%clk 1:30:00] } 1... c5 { [%clk 1:30:00] } 2. Nf3 d6 '
            '3. d4 cxd4 4. Nxd4 Nf6 5. Nb5 1-0',
      );
      expect(isUnplayedGame(stuck), isFalse);
      // A header that looks like a move is not one.
      expect(
        isUnplayedGame(
          forfeit.copyWith(
            pgn: '[White "Nf3 Club"]\n[Black "e5 e4"]\n\n1. d4 1-0',
          ),
        ),
        isTrue,
      );
    });

    test('a loss on the clock is a played game', () {
      // PGN's word for it is "Time forfeit" (11 games in 30 days, each of
      // them longer than three moves).
      expect(
        isUnplayedGame(played.copyWith(pgn: '[Termination "Time forfeit"]')),
        isFalse,
      );
      expect(
        isUnplayedGame(noShow(pgn: '[Termination "time forfeit"]')),
        isFalse,
      );
    });

    test('both sides moved: rated, whatever the termination says', () {
      // A forfeit for a ringing phone on move 20 is a rated game.
      expect(
        isUnplayedGame(played.copyWith(pgn: '[Termination "Forfeit"]')),
        isFalse,
      );
    });

    test('a row loaded after 1. e4 and finished in the same session', () {
      // A list patches in the result of a live game and keeps the position
      // and PGN it loaded. That position is not the final one.
      for (final pgn in [
        '[Result "*"]\n\n1. e4 *',
        '[White "A"]\n\n1. e4 { [%clk 1:30:00] } *\n',
      ]) {
        expect(
          isUnplayedGame(forfeit.copyWith(pgn: pgn)),
          isFalse,
          reason: pgn,
        );
      }
      // The forfeit itself, with its own PGN.
      expect(
        isUnplayedGame(forfeit.copyWith(pgn: '[Result "1-0"]\n\n1. d4 1-0')),
        isTrue,
      );
    });
  });

  group('a tournament list row cannot say on its own', () {
    // The desktop list loads no PGN, and its safety refresh patches a result
    // into a row that keeps the position it was loaded with.
    final forfeit = _kuruEvent[1];
    final played = _kuruEvent.first;
    // The row as production has it (games NeXnQ8DP).
    final served = forfeit.copyWith(
      pgn:
          '[Result "1-0"]\n[WhiteElo "2523"]\n[BlackElo "2550"]\n'
          '[Termination "Unplayed"]\n\n'
          '1. d4 \$247 { [%eval 0.43] [%clk 1:30:58] } 1-0',
    );

    test('which rows need their PGN', () {
      expect(unplayedCheckNeedsFreshRow(forfeit), isTrue);
      expect(unplayedCheckNeedsFreshRow(played), isFalse);
      // The score card's own rows carry their PGN.
      expect(unplayedCheckNeedsFreshRow(served), isFalse);
      // A result with no move: a no-show or a board that was not relayed.
      expect(
        unplayedCheckNeedsFreshRow(
          played.copyWith(
            clearLastMove: true,
            fen: 'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1',
          ),
        ),
        isTrue,
      );
      // Still being played, already a double forfeit, or not a broadcast.
      expect(
        unplayedCheckNeedsFreshRow(
          forfeit.copyWith(gameStatus: GameStatus.ongoing),
        ),
        isFalse,
      );
      expect(
        unplayedCheckNeedsFreshRow(forfeit.copyWith(isDoubleForfeit: true)),
        isFalse,
      );
      expect(
        unplayedCheckNeedsFreshRow(
          forfeit.copyWith(source: GameSource.gamebase),
        ),
        isFalse,
      );
    });

    test('unread, it is taken as played, as before', () {
      expect(isUnplayedListGame(forfeit), isFalse);
      expect(isUnplayedListGame(played), isFalse);
      expect(
        isUnplayedListGame(played.copyWith(isDoubleForfeit: true)),
        isTrue,
      );
    });

    test('read again, its PGN decides', () {
      expect(isUnplayedListGame(forfeit, fresh: served), isTrue);
      expect(isUnplayedListGame(served), isTrue);
      // The row held the position after 1. e4 while the game went on.
      final wasLive = forfeit.copyWith(
        fen:
            'r4rk1/2q2pbp/ppn3p1/3npb2/1PP1N3/1Q1P1NPP/1B3PB1/R3R1K1 b - - 0 18',
        lastMove: 'c3c4',
        pgn: '[Result "1-0"]\n\n1. e4 c5 2. Nf3 d6 1-0',
      );
      expect(isUnplayedListGame(forfeit, fresh: wasLive), isFalse);
    });
  });

  group('ratingPoolForGame precedence', () {
    final classical = _kuruEvent.first.copyWith(timeControl: 'standard');

    test('a list row and the same game with its PGN agree', () {
      // "90+30" is minutes. Read as seconds it made the rows that carry PGN
      // rapid and the rest classical: two lists in one classical section.
      final withPgn = classical.copyWith(
        pgn: '[TimeControl "90+30"]\n\n1. e4 e5',
      );
      expect(ratingPoolForGame(withPgn), ratingPoolForGame(classical));
      expect(ratingPoolForGame(withPgn), 'standard');
    });

    test('a tag that reads two ways is left to the section', () {
      expect(
        ratingPoolForGame(classical.copyWith(pgn: '[TimeControl "60+30"]')),
        'standard',
      );
      expect(
        ratingPoolForGame(
          classical.copyWith(
            pgn: '[TimeControl "120"]',
            timeControlText: '3 min + 2 sec / move',
            fideTimeControl: 'blitz',
            timeControl: 'blitz',
          ),
        ),
        'blitz',
      );
    });

    test('a tiebreak inside a classical section keeps its own list', () {
      expect(
        ratingPoolForGame(classical.copyWith(pgn: '[TimeControl "900+10"]')),
        'rapid',
      );
      expect(
        ratingPoolForGame(classical.copyWith(pgn: '[TimeControl "15+10"]')),
        'rapid',
      );
      expect(
        ratingPoolForGame(classical.copyWith(pgn: '[TimeControl "180+2"]')),
        'blitz',
      );
      expect(
        ratingPoolForGame(classical.copyWith(roundSlug: 'tiebreak-1-rapid-1')),
        'rapid',
      );
      expect(
        ratingPoolForGame(classical, roundName: 'Game 1 | Blitz'),
        'blitz',
      );
      expect(ratingPoolForGame(classical, stageName: 'Blitz'), 'blitz');
    });

    test('the default "standard" of a section does not hide a fast clock', () {
      final rapidSection = classical.copyWith(
        timeControl: 'rapid',
        timeControlText: '15 min + 10 sec',
      );
      expect(ratingPoolForGame(rapidSection), 'rapid');
      // A clock that cannot be read: the event's label, as before.
      expect(
        ratingPoolForGame(
          rapidSection.copyWith(
            timeControl: 'blitz',
            timeControlText: 'R1-4: 15+5, R5-8: 90+30',
          ),
        ),
        'blitz',
      );
    });

    test('ten minutes flat follows its section', () {
      const tag = '[TimeControl "600"]';
      // Russian Rapid Championship 2026 carries it on a 15+10 section.
      expect(
        ratingPoolForGame(
          classical.copyWith(
            pgn: tag,
            timeControl: 'rapid',
            timeControlText: '15 min + 10 sec / move',
            fideTimeControl: 'rapid',
          ),
        ),
        'rapid',
      );
      // Esports World Cup: the text reader declines, the label says rapid.
      expect(
        ratingPoolForGame(
          classical.copyWith(
            pgn: tag,
            timeControl: 'rapid',
            timeControlText: '10 min, no increment',
          ),
        ),
        'rapid',
      );
      // A ten-minute tiebreak inside a classical section is never classical.
      expect(ratingPoolForGame(classical.copyWith(pgn: tag)), 'blitz');
    });

    test('a lone "30" is an increment, not a thirty-minute game', () {
      expect(
        ratingPoolForGame(classical.copyWith(pgn: '[TimeControl "30"]')),
        'standard',
      );
    });

    test('a section cloned with the wrong clock goes by its name', () {
      // Biel 2026 Triathlon, classical section: the rapid section's text.
      final biel = classical.copyWith(
        timeControlText: '10 minutes + 5 seconds increment per move',
        sectionName: 'Biel 2026 | Biel Hospital Center(TRI)|Standard',
      );
      expect(ratingPoolForGame(biel), 'standard');
      // London Chess Classic 2026: Super Rapidplay under the Masters clock.
      final rapidplay = classical.copyWith(
        timeControl: 'rapid',
        timeControlText:
            '40 moves in 90 min f.b. 30 minutes with 30 seconds added per move',
        sectionName: 'London Chess Classic 2026: Super Rapidplay',
      );
      expect(ratingPoolForGame(rapidplay), 'rapid');
      expect(
        ratingPoolForGame(
          rapidplay.copyWith(sectionName: 'London Chess Classic 2026: Masters'),
        ),
        'standard',
      );
    });

    test('an imported PGN is not read as a section', () {
      // A file intake keeps the PGN header as the clock text. A Lichess
      // export writes seconds: "60+0" is one minute, not sixty.
      final imported = GamesTourModel(
        gameId: 'import',
        source: GameSource.boardEditor,
        roundId: 'import_preview',
        tourId: 'import_preview',
        whitePlayer: _card('A', 2400),
        blackPlayer: _card('B', 2400),
        whiteTimeDisplay: '',
        blackTimeDisplay: '',
        whiteClockCentiseconds: 0,
        blackClockCentiseconds: 0,
        gameStatus: GameStatus.draw,
        pgn: '[TimeControl "60+0"]\n\n1. e4 e5',
        timeControl: 'blitz',
        timeControlText: '60+0',
      );
      expect(ratingPoolForGame(imported), 'blitz');
    });

    test('a blitz side event of a classical festival', () {
      expect(
        ratingPoolForGame(
          classical.copyWith(timeControlText: '3 min + 2 sec / move'),
        ),
        'blitz',
      );
    });
  });

  test(
    'a PGN tiebreak time control overrides the enclosing classical event',
    () {
      final game = GamesTourModel(
        gameId: 'g',
        roundId: 'r',
        tourId: 't',
        whitePlayer: _card('A', 2400),
        blackPlayer: _card('B', 2400),
        whiteTimeDisplay: '',
        blackTimeDisplay: '',
        whiteClockCentiseconds: 0,
        blackClockCentiseconds: 0,
        gameStatus: GameStatus.draw,
        timeControl: 'standard',
      );
      String pool(String tag) =>
          ratingPoolForGame(game.copyWith(pgn: '[TimeControl "$tag"]'));
      expect(pool('900+10'), 'rapid');
      expect(pool('300+3'), 'blitz');
      expect(pool('5400+30'), 'standard');
      expect(pool('600'), 'blitz');
      expect(pool('600+1'), 'rapid');
      expect(
        ratingPoolForGame(game.copyWith(timeControl: 'classical')),
        'standard',
      );
      expect(
        ratingPoolForGame(game.copyWith(roundSlug: 'game-1-blitz')),
        'blitz',
      );
      expect(
        ratingPoolForGame(game.copyWith(roundSlug: 'game-5-rapid')),
        'rapid',
      );
      expect(
        ratingPoolForGame(
          game.copyWith(
            roundSlug: 'game-7-fast-classic',
            pgn: '[TimeControl "2700+10"]',
          ),
        ),
        'standard',
      );
      expect(
        ratingPoolForGame(
          game.copyWith(roundSlug: 'semifinals-game-1-blitz-2'),
        ),
        'blitz',
      );
      expect(
        ratingPoolForGame(
          game,
          roundName: 'Game 7 | Fast Classic',
          stageName: 'Blitz Tiebreak',
        ),
        'standard',
      );
    },
  );

  test('a label the three lists do not have counts as classical', () {
    expect(normalizedRatingPool('rapid'), 'rapid');
    expect(normalizedRatingPool('classical'), 'standard');
    expect(normalizedRatingPool('bullet'), 'standard');
  });
}
