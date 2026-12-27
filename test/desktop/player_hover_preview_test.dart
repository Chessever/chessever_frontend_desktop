import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:chessever/desktop/state/tournament_games.dart';
import 'package:chessever/desktop/widgets/player_hover_preview.dart';

void main() {
  const player = PlayerHoverPreviewIdentity(
    name: 'Tiviakov, Sergei',
    federation: 'NED',
    title: 'GM',
    rating: 2530,
    fideId: 1001,
  );

  test('known FIDE-ID mismatch does not fall back to a same-name game', () {
    final mismatched = TournamentGameSummary(
      id: 'mismatch',
      name: 'Wrong identity',
      whitePlayer: player.name,
      blackPlayer: 'Other Player',
      whiteFideId: 9999,
      blackFideId: 8888,
      hasPgn: true,
    );

    expect(playerHoverPreviewGames(player, [mismatched]), isEmpty);
  });

  test('player games are sorted with the latest round first', () {
    final games = [
      _gameAtRound(id: 'round-7', round: '7'),
      _gameAtRound(id: 'round-8', round: '8'),
      _gameAtRound(id: 'round-6', round: '6'),
    ];

    expect(playerHoverPreviewGames(player, games).map((game) => game.id), [
      'round-8',
      'round-7',
      'round-6',
    ]);
  });

  test(
    'dismiss safety zone tolerates nearby movement but rejects far movement',
    () {
      const triggerRect = Rect.fromLTWH(180, 100, 160, 28);
      const cardRect = Rect.fromLTWH(180, 134, 420, 300);

      expect(
        isPlayerHoverPointerNearby(
          pointer: const Offset(618, 280),
          triggerRect: triggerRect,
          cardRect: cardRect,
        ),
        isTrue,
      );
      expect(
        isPlayerHoverPointerNearby(
          pointer: const Offset(40, 40),
          triggerRect: triggerRect,
          cardRect: cardRect,
        ),
        isFalse,
      );
    },
  );
}

TournamentGameSummary _gameAtRound({
  required String id,
  required String round,
}) {
  return TournamentGameSummary(
    id: id,
    name: id,
    whitePlayer: 'Tiviakov, Sergei',
    blackPlayer: 'Opponent $round',
    whiteFideId: 1001,
    blackFideId: 2000 + int.parse(round),
    hasPgn: true,
    roundId: 'round-$round',
    roundSlug: 'round-$round',
    roundLabel: round,
  );
}
