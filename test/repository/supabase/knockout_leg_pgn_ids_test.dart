// Which summary rows get their PGN filled so a knockout match's games keep
// the order of their `[Round "A.B"]` tags (contract §5).
import 'package:chessever/repository/supabase/game/game_repository.dart';
import 'package:chessever/repository/supabase/game/games.dart';
import 'package:flutter_test/flutter_test.dart';

Games _game(
  String id,
  String roundId,
  String roundName,
  String white,
  String black, {
  String? pgn,
}) => Games(
  id: id,
  roundId: roundId,
  roundSlug: roundId,
  roundName: roundName,
  tourId: 't',
  tourSlug: 't',
  players: [
    Player(
      name: white,
      title: '',
      rating: 0,
      fideId: 0,
      fed: '',
      clock: 0,
      team: '',
    ),
    Player(
      name: black,
      title: '',
      rating: 0,
      fideId: 0,
      fed: '',
      clock: 0,
      team: '',
    ),
  ],
  status: '1-0',
  pgn: pgn,
);

void main() {
  test('a pair playing a tiebreak round gets every game of its match', () {
    final ids = knockoutLegGameIdsNeedingPgn([
      _game('g1', 'r1g1', 'Round 1 | Game 1', 'Zerey', 'Isilak'),
      _game('g2', 'r1g2', 'Round 1 | Game 2', 'Isilak', 'Zerey'),
      _game(
        'tb1',
        'r1tb',
        'Round 1 | Eşitlik Bozma Maçları',
        'Zerey',
        'Isilak',
      ),
      _game(
        'tb2',
        'r1tb',
        'Round 1 | Eşitlik Bozma Maçları',
        'Isilak',
        'Zerey',
      ),
      // One tiebreak game only: its order is the round's.
      _game(
        'other',
        'r1tb',
        'Round 1 | Eşitlik Bozma Maçları',
        'Uzdemir',
        'Deveci',
      ),
      // Already has its PGN.
      _game(
        'done',
        'r1tb',
        'Round 1 | Eşitlik Bozma Maçları',
        'Zerey',
        'Isilak',
        pgn: '[Round "5.1"]',
      ),
      _game('plain', 'r1g1', 'Round 1 | Game 1', 'Okur', 'Bicer'),
    ]);
    expect(ids, ['g1', 'g2', 'tb1', 'tb2']);
  });

  test('a match-play stage round is not a leg round', () {
    expect(
      knockoutLegGameIdsNeedingPgn([
        _game('a', 'qf', 'Quarterfinals', 'Nakamura', 'So'),
        _game('b', 'qf', 'Quarterfinals', 'So', 'Nakamura'),
      ]),
      isEmpty,
    );
  });
}
