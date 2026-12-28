import 'package:chessever/repository/supabase/game/game_repository.dart'
    show UnplayedCheckRow;
import 'package:chessever/repository/supabase/game/games.dart';
import 'package:chessever/screens/standings/team_avg_elo.dart';
import 'package:chessever/screens/standings/utils/fide_rating_change.dart';
import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever/screens/tour_detail/player_tour/player_tour_screen_provider.dart';
import 'package:chessever/services/official_round_results.dart';
import 'package:flutter_test/flutter_test.dart';

// The standings' own estimate of a rating change, for a source that
// publishes none, and the team average. Both read the event's one label
// before; both ask the game's (or the team's) own section now.
//
// The rows are tournament list rows: the summary select, no PGN.

const _kuru = 51607948;

Map<String, dynamic> _row(
  int round,
  int opponentRating,
  String status, {
  required bool white,
  String fen = '8/8/8/4k3/8/4K3/8/8 w - - 0 60',
  String? lastMove = 'e2e4',
  String eventLabel = 'rapid',
  String? clock = '90/40 + 30 min + 30 sec/move',
  String roundSlug = '',
}) {
  final kuru = {'name': 'Kuru, Atilla', 'rating': 2523, 'fideId': _kuru};
  final other = {
    'name': 'Opponent $round',
    'rating': opponentRating,
    'fideId': 1000 + round,
  };
  return {
    'id': 'r$round',
    'round_id': 'round$round',
    'round_slug': roundSlug.isEmpty ? 'round-$round' : roundSlug,
    'tour_id': 'EkpniHMl',
    'tour_slug': 'croatian-team-championship-1-a-hsl',
    'status': status,
    'fen': fen,
    'last_move': lastMove,
    'players': white ? [kuru, other] : [other, kuru],
    'tours': {
      'name': 'Croatian Team Championship 2026 - 1. A HŠL',
      'tc': clock,
      'fide_tc': 'standard',
      'section_name': 'Croatian Team Championship 2026 - 1. A HŠL',
      'group_broadcasts': {'time_control': eventLabel},
    },
  };
}

const _forfeitFen =
    'rnbqkbnr/pppppppp/8/8/3P4/8/PPP1PPPP/RNBQKBNR b KQkq - 0 1';

List<Map<String, dynamic>> _kuruRows() => [
  _row(1, 2615, '1-0', white: false),
  // Black never moved: a forfeit recorded after 1. d4.
  _row(2, 2550, '1-0', white: true, fen: _forfeitFen, lastMove: 'd2d4'),
  _row(3, 2630, '1-0', white: false),
  _row(4, 2526, '1/2-1/2', white: false),
  _row(5, 2585, '1/2-1/2', white: true),
  _row(6, 2523, '1/2-1/2', white: false),
  _row(7, 2648, '1/2-1/2', white: true),
  _row(8, 2608, '1-0', white: false),
  _row(9, 2566, '1-0', white: true),
];

List<({GamesTourModel game, bool isWhite})> _refs(
  List<Map<String, dynamic>> rows,
) => [
  for (final row in rows)
    () {
      final game = GamesTourModel.fromGame(Games.fromJson(row));
      return (game: game, isWhite: game.whitePlayer.fideId == _kuru);
    }(),
];

// What `chess_players` holds for him.
const _fide = {
  _kuru: StandingsFideElo(
    standard: 2523,
    rapid: 2201,
    blitz: 2351,
    standardK: 10,
    rapidK: 40,
    blitzK: 20,
  ),
};

// The forfeit as the server has it (games NeXnQ8DP): one move, and a PGN
// that says so.
const UnplayedCheckRow _servedForfeit = (
  id: 'r2',
  status: '1-0',
  fen: _forfeitFen,
  lastMove: 'd2d4',
  pgn:
      '[Result "1-0"]\n[Termination "Unplayed"]\n\n'
      '1. d4 \$247 { [%eval 0.43] [%clk 1:30:58] } 1-0',
);

int? _diff(
  List<({GamesTourModel game, bool isWhite})> games, {
  Map<String, GamesTourModel> fresh = const {},
  Map<int, StandingsFideElo> fide = _fide,
}) => standingsFallbackRatingDiff(
  games: games,
  playerFideId: _kuru,
  rosterRating: 2523,
  fideEloByFideId: fide,
  isUnplayed: (game) => isUnplayedListGame(game, fresh: fresh[game.gameId]),
);

void main() {
  group('a classical section under an event labelled rapid', () {
    final games = _refs(_kuruRows());
    final forfeit = games[1].game;

    test('the list rows are on the classical list', () {
      expect(
        {for (final ref in games) ratingPoolForGame(ref.game)},
        {'standard'},
      );
      expect(forfeit.timeControl, 'rapid');
      expect(forfeit.pgn, isNull);
    });

    test('with the forfeit read again: -3, at K 10', () {
      final fresh = {'r2': gameWithUnplayedCheckRow(forfeit, _servedForfeit)};
      expect(_diff(games, fresh: fresh), -3);
    });

    test('unread, the forfeit is rated as every result was before', () {
      // The read failed or timed out. The list is the right one all the
      // same: K 10, and his classical rating.
      expect(unplayedCheckNeedsFreshRow(forfeit), isTrue);
      expect(_diff(games), 3);
    });

    test('what the label alone gave: his rapid rating and K 40', () {
      // 2201 against opponents some 400 points higher, at K 40, the forfeit
      // among them: the list is the number, not a detail of it.
      final labelOnly = _refs([
        for (final row in _kuruRows())
          {
            ...row,
            'tours': {
              'group_broadcasts': {'time_control': 'rapid'},
            },
          },
      ]);
      expect(
        {for (final ref in labelOnly) ratingPoolForGame(ref.game)},
        {'rapid'},
      );
      expect(_diff(labelOnly), greaterThan(60));
    });

    test('without chess_players the published ratings and K 10 stand', () {
      final fresh = {'r2': gameWithUnplayedCheckRow(forfeit, _servedForfeit)};
      expect(_diff(games, fresh: fresh, fide: const {}), -3);
    });
  });

  group('a row read again for the unplayed check', () {
    final games = _refs(_kuruRows());
    final forfeit = games[1].game;

    test('takes the server\'s position, result and PGN', () {
      final fresh = gameWithUnplayedCheckRow(forfeit, _servedForfeit);
      expect(fresh.gameId, forfeit.gameId);
      expect(fresh.pgn, contains('[Termination "Unplayed"]'));
      expect(isUnplayedGame(fresh), isTrue);
      expect(fresh.timeControlText, forfeit.timeControlText);
    });

    test('a row the list loaded after 1. d4 and patched a result into', () {
      // The server's row is a played game: the list row held an old position.
      const UnplayedCheckRow played = (
        id: 'r2',
        status: '1-0',
        fen:
            'r4rk1/2q2pbp/ppn3p1/3npb2/1PP1N3/1Q1P1NPP/1B3PB1/R3R1K1 b - - 0 18',
        lastMove: 'c3c4',
        pgn: '[Result "1-0"]\n\n1. d4 d5 2. c4 e6 1-0',
      );
      final fresh = gameWithUnplayedCheckRow(forfeit, played);
      expect(isUnplayedListGame(forfeit, fresh: fresh), isFalse);
      expect(_diff(games, fresh: {'r2': fresh}), 3);
    });

    test('a no-show with no move at all', () {
      final noMove = GamesTourModel.fromGame(
        Games.fromJson(
          _row(
            2,
            2550,
            '1-0',
            white: true,
            fen: 'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1',
            lastMove: null,
          ),
        ),
      );
      expect(unplayedCheckNeedsFreshRow(noMove), isTrue);
      GamesTourModel served(String pgn) => gameWithUnplayedCheckRow(noMove, (
        id: 'r2',
        status: '1-0',
        fen: noMove.fen,
        lastMove: null,
        pgn: pgn,
      ));
      expect(
        isUnplayedListGame(
          noMove,
          fresh: served('[Termination "Unplayed"]\n\n1-0'),
        ),
        isTrue,
      );
      // A board that was not relayed: a result and nothing else.
      expect(
        isUnplayedListGame(noMove, fresh: served('[Result "1-0"]\n\n1-0')),
        isFalse,
      );
      expect(isUnplayedListGame(noMove, fresh: served('')), isFalse);
    });

    test('a double forfeit', () {
      final fresh = gameWithUnplayedCheckRow(forfeit, (
        id: 'r2',
        status: '0-0',
        fen: null,
        lastMove: null,
        pgn: null,
      ));
      expect(fresh.isDoubleForfeit, isTrue);
      expect(fresh.fen, isNull);
      expect(fresh.pgn, isNull);
      expect(isUnplayedGame(fresh), isTrue);
    });

    test(
      'verified pairing counts a result-only board after the PGN refresh',
      () {
        final game = forfeit.copyWith(
          clearLastMove: true,
          fen: 'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1',
        );
        final fresh = gameWithUnplayedCheckRow(game, (
          id: game.gameId,
          status: '1-0',
          fen: game.fen,
          lastMove: null,
          pgn: '[Termination "Unplayed"]\n\n1-0',
        ));
        int? estimate(bool nonPlayed) => standingsFallbackRatingDiff(
          games: [(game: game, isWhite: true)],
          playerFideId: _kuru,
          rosterRating: 2523,
          fideEloByFideId: _fide,
          isUnplayed:
              (row) =>
                  tournamentGameRecord(
                    row,
                    fresh: fresh,
                    official: OfficialRoundResult(
                      tourId: game.tourId,
                      roundId: game.roundId,
                      roundName: 'Round 2',
                      roundNumber: 2,
                      playerName: game.whitePlayer.name,
                      opponentName: game.blackPlayer.name,
                      color: 'white',
                      points: 1,
                      nonPlayed: nonPlayed,
                    ),
                  ) ==
                  TournamentGameRecord.unplayed,
        );
        expect(estimate(false), 5);
        expect(estimate(true), isNull);
      },
    );
  });

  group('games on more than one list', () {
    test('have no single change', () {
      final rows = _kuruRows().take(3).toList();
      rows[1] = _row(2, 2550, '1-0', white: true);
      rows[2] = _row(
        3,
        2630,
        '1-0',
        white: false,
        roundSlug: 'tiebreak-1-rapid-1',
      );
      final games = _refs(rows);
      expect(
        [for (final ref in games) ratingPoolForGame(ref.game)],
        ['standard', 'standard', 'rapid'],
      );
      expect(_diff(games), isNull);
      // The two classical games alone: -3.71 + 5.39.
      expect(_diff(games.take(2).toList()), 2);
    });

    test('nothing finished, nothing rated', () {
      expect(_diff(_refs([_row(1, 2615, '*', white: false)])), isNull);
      expect(_diff(const []), isNull);
    });
  });

  group('teamRatingPool', () {
    test('a classical section under an event labelled rapid', () {
      // Croatian Team Championship 2026: the average was taken from rapid
      // ratings (Kuru 2201 for 2523).
      expect(
        teamRatingPool(
          declared: 'standard',
          clockText: '90/40 + 30 min + 30 sec/move',
          eventTimeControl: 'rapid',
        ),
        'standard',
      );
    });

    test('a rapid section of a classical festival', () {
      expect(
        teamRatingPool(
          declared: 'rapid',
          clockText: '15 min + 10 sec / move',
          eventTimeControl: 'standard',
        ),
        'rapid',
      );
    });

    test('a section cloned with the wrong clock goes by its name', () {
      expect(
        teamRatingPool(
          declared: 'standard',
          clockText: '10 minutes + 5 seconds increment per move',
          eventTimeControl: 'standard',
          sectionName: 'Team Triathlon 2026 | Standard',
        ),
        'standard',
      );
    });

    test('with no section loaded, the event label as before', () {
      expect(teamRatingPool(eventTimeControl: 'rapid'), 'rapid');
      expect(teamRatingPool(eventTimeControl: '3+2 Blitz'), 'blitz');
      expect(teamRatingPool(eventTimeControl: null), 'standard');
      expect(teamRatingPool(eventTimeControl: ' '), 'standard');
    });
  });
}
