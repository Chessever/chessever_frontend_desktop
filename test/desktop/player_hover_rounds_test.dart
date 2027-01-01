import 'package:flutter_test/flutter_test.dart';
import 'package:chessever/desktop/state/player_hover_rounds.dart';
import 'package:chessever/desktop/state/tournament_games.dart';
import 'package:chessever/desktop/widgets/player_hover_preview.dart';

PlayerHoverRound round(String id, String name, [String? start]) =>
    PlayerHoverRound(
      id: id,
      name: name,
      startsAt: start == null ? null : DateTime.parse(start),
    );

TournamentGameSummary game(
  String id,
  String roundId,
  String name, {
  String white = 'Carlsen, Magnus',
  String label = '',
}) => TournamentGameSummary(
  id: id,
  name: id,
  whitePlayer: white,
  blackPlayer: 'Nepomniachtchi, Ian',
  hasPgn: true,
  roundId: roundId,
  roundName: name,
  roundLabel: label,
);

void main() {
  test('schedule identity is event-wide and stable across player requests', () {
    expect(
      playerHoverRoundsKey(['b', 'a', 'a']),
      playerHoverRoundsKey(['a', 'b']),
    );
    expect(playerHoverRoundsKey(['a']), isNot(playerHoverRoundsKey(['b'])));
  });
  test('explicit rounds only; years/team digits are not official numbers', () {
    expect(explicitPlayerHoverRoundNumber('Round 11'), 11);
    expect(explicitPlayerHoverRoundNumber('r 02'), 2);
    expect(explicitPlayerHoverRoundNumber('0'), isNull);
    expect(explicitPlayerHoverRoundNumber('Championship 2026'), isNull);
    expect(explicitPlayerHoverRoundNumber('Team 2 semifinal'), isNull);
    expect(
      playerHoverRoundLabels([
        round('named', 'Semifinal'),
        round('r1', 'Round 1'),
      ]),
      {'named': 'R2', 'r1': 'R1'},
    );
  });

  test(
    'complete schedule maps championship after semifinals for every player',
    () {
      final rounds = [
        round('final2', 'Championship game 2', '2026-09-12T18:00:00Z'),
        round('semi', 'Semifinal', '2026-09-10T18:00:00Z'),
        round('final1', 'Championship game 1', '2026-09-12T17:00:00Z'),
      ];
      final labels = playerHoverRoundLabels(rounds);
      expect(labels, {'semi': 'R1', 'final1': 'R2', 'final2': 'R3'});
      final games = [
        game('a', 'final2', 'Championship game 2'),
        game('b', 'final1', 'Championship game 1'),
      ];
      for (final player in ['Carlsen, Magnus', 'Nepomniachtchi, Ian']) {
        final selected = playerHoverPreviewGames(
          PlayerHoverPreviewIdentity(name: player),
          games,
        );
        expect(selected.map((g) => labels[g.roundId]), ['R3', 'R2']);
      }
      expect(games.first.roundName, 'Championship game 2');
    },
  );

  test('the final comes before the semifinal and the numbered rounds', () {
    TournamentGameSummary played(String slug, int minute) =>
        TournamentGameSummary(
          id: slug,
          name: slug,
          whitePlayer: 'Carlsen, Magnus',
          blackPlayer: 'Nepomniachtchi, Ian',
          hasPgn: true,
          roundId: slug,
          roundSlug: slug,
          roundLabel: slug,
          lastMoveTime: DateTime.utc(2026, 12, 30, 15, minute),
        );
    final newestFirst = playerHoverPreviewGames(
      const PlayerHoverPreviewIdentity(name: 'Carlsen, Magnus'),
      [
        played('semifinals-game-2', 40),
        played('finals-game-1', 50),
        played('round-13', 10),
        played('semifinals-game-1', 30),
        played('round-2', 0),
      ],
    );
    expect(newestFirst.map((game) => game.id), [
      'finals-game-1',
      'semifinals-game-2',
      'semifinals-game-1',
      'round-13',
      'round-2',
    ]);
  });

  test(
    'only exact scheduled names share ordinals, never fuzzy/missing dates',
    () {
      final labels = playerHoverRoundLabels([
        round('a', 'Championship', '2026-09-12T18:00:00Z'),
        round('b', 'Championship', '2026-09-12T18:00:00Z'),
        round('case', 'championship', '2026-09-12T18:00:00Z'),
        round('space', 'Championship ', '2026-09-12T18:00:00Z'),
        round('missing1', 'Semifinal'),
        round('missing2', 'Semifinal'),
      ]);
      expect(labels, {
        'a': 'R1',
        'b': 'R1',
        'case': 'R2',
        'space': 'R3',
        'missing1': 'R4',
        'missing2': 'R5',
      });
    },
  );

  test(
    'pagination continues past short server pages; no partial publication',
    () async {
      final offsets = <int>[];
      final result = await loadPlayerHoverRounds((offset, size) async {
        offsets.add(offset);
        return offset < 3
            ? [
              {'id': '$offset', 'name': 'Match $offset'},
            ]
            : [];
      });
      expect(offsets, [0, 1, 2, 3]);
      expect(playerHoverRoundLabels(result)['2'], 'R3');
      await expectLater(
        loadPlayerHoverRounds((offset, size) async {
          if (offset > 0) throw StateError('page failed');
          return [
            {'id': 'first', 'name': 'Semifinal'},
          ];
        }),
        throwsStateError,
      );
    },
  );
}
