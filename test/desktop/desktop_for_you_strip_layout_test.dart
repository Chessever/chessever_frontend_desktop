import 'package:chessever/desktop/widgets/desktop_for_you_game_context.dart';
import 'package:chessever/desktop/widgets/desktop_for_you_strip_layout.dart';
import 'package:chessever/desktop/widgets/desktop_game_card.dart';
import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('DesktopForYouStripLayout', () {
    test('Card view fills columns across two rows; List view is one '
        'five-row panel, both inside the event height', () {
      // Card view: 270 px minimum tiles, two rows (Home v3).
      final card = DesktopGameCardsFlow.metricsFor(DesktopCardLayout.compact);
      final cards = DesktopForYouStripLayout.compute(
        available: card.targetWidth * 4 + card.spacing * 3,
        gameCount: 30,
        layout: DesktopCardLayout.compact,
      );
      expect(cards.columns, 4);
      expect(cards.rows, 2);
      expect(cards.visibleCount, 8);
      expect(
        card.tileHeight * 2 + card.spacing,
        DesktopForYouStripLayout.heightFor(DesktopCardLayout.compact),
      );

      // List view: one full-width column of five rows in a padded panel.
      final row = DesktopGameCardsFlow.metricsFor(DesktopCardLayout.list);
      final rows = DesktopForYouStripLayout.compute(
        available: 1100,
        gameCount: 30,
        layout: DesktopCardLayout.list,
      );
      expect(rows.columns, 1);
      expect(rows.rows, 5);
      expect(rows.visibleCount, 5);
      expect(
        row.tileHeight * 5 + kGameListPanelPadding * 2,
        DesktopForYouStripLayout.heightFor(DesktopCardLayout.list),
      );
    });

    test('empty and invalid widths never allocate visible previews', () {
      for (final available in [0.0, -1.0, double.infinity, double.nan]) {
        expect(
          DesktopForYouStripLayout.compute(
            available: available,
            gameCount: 12,
          ).visibleCount,
          0,
        );
      }
      expect(
        DesktopForYouStripLayout.compute(
          available: 1200,
          gameCount: 0,
        ).visibleCount,
        0,
      );
    });

    test('a narrow board preview stays inside its available width', () {
      final layout = DesktopForYouStripLayout.compute(
        available: 180,
        gameCount: 12,
      );
      expect(layout.visibleCount, 1);
      expect(layout.cardWidth, 180);
    });

    test('keeps four boards on ordinary wide rows', () {
      const availableForFour =
          DesktopForYouStripLayout.minCardWidth * 4 +
          DesktopForYouStripLayout.gap * 3;

      final layout = DesktopForYouStripLayout.compute(
        available: availableForFour,
        gameCount: 5,
      );

      expect(layout.visibleCount, 4);
      expect(layout.cardWidth, DesktopForYouStripLayout.minCardWidth);
    });

    test('allows a fifth board when the row is wide enough', () {
      const availableForFive =
          DesktopForYouStripLayout.minCardWidth * 5 +
          DesktopForYouStripLayout.gap * 4;

      final layout = DesktopForYouStripLayout.compute(
        available: availableForFive,
        gameCount: 5,
      );

      expect(layout.visibleCount, 5);
      expect(layout.cardWidth, DesktopForYouStripLayout.minCardWidth);
    });

    test('an event with few games keeps the same board size as a full row', () {
      for (final available in [180.0, 700.0, 980.0, 1218.0, 1800.0]) {
        final full = DesktopForYouStripLayout.compute(
          available: available,
          gameCount: 12,
        );
        for (final count in [1, 2, 3]) {
          final few = DesktopForYouStripLayout.compute(
            available: available,
            gameCount: count,
          );
          expect(few.cardWidth, full.cardWidth, reason: '$available/$count');
          expect(few.visibleCount, count.clamp(1, full.visibleCount));
        }
      }
    });

    test('fills an ultra-wide row with more boards, never wider ones', () {
      final layout = DesktopForYouStripLayout.compute(
        available: 1800,
        gameCount: 12,
      );

      // floor((1800 + 14) / (220 + 14)) = 7 boards of (1800 - 6 * 14) / 7.
      expect(layout.visibleCount, 7);
      expect(layout.cardWidth, closeTo((1800 - 6 * 14) / 7, 0.001));
    });

    test('caps a lone board when only one fits the row', () {
      final layout = DesktopForYouStripLayout.compute(
        available: 400,
        gameCount: 5,
      );

      expect(layout.visibleCount, 1);
      expect(layout.cardWidth, DesktopForYouStripLayout.maxCardWidth);
    });
  });

  test(
    'For You preview stays on the latest round while board context keeps every round',
    () {
      final round1 = _game('game-1', round: 1);
      final round9 = _game('game-9', round: 9);
      final upcomingRound10 = _game(
        'game-10',
        round: 10,
        status: GameStatus.unknown,
      );

      final context = buildDesktopForYouGameContext(
        snapshotGames: [round9],
        fullVisibleGames: [round1, round9],
        fullEventGames: [round1, round9, upcomingRound10],
      );

      expect(context.stripGames.map((game) => game.roundId), ['round-9']);
      expect(context.boardGames.map((game) => game.roundId), [
        'round-1',
        'round-9',
        'round-10',
      ]);
    },
  );

  test('ordinary For You previews never backfill an older round', () {
    final games = [
      _game('r6-g1', round: 6),
      _game('r6-g2', round: 6),
      _game('r5-g1', round: 5),
      _game('r5-g2', round: 5),
    ];

    final selected = selectDesktopForYouPreviewRoundGames(games);

    expect(selected.map((game) => game.gameId), ['r6-g1', 'r6-g2']);
  });

  test('two-player matches backfill up to three recent rounds', () {
    final games = [
      _matchGame('match-r6', round: 6),
      _matchGame('match-r5', round: 5),
      _matchGame('match-r4', round: 4),
      _matchGame('match-r3', round: 3),
    ];

    final selected = selectDesktopForYouPreviewRoundGames(games);

    expect(selected.map((game) => game.gameId), [
      'match-r6',
      'match-r5',
      'match-r4',
    ]);
    expect(
      desktopForYouBackfillRoundLabel(
        game: selected.first,
        currentGame: selected.first,
      ),
      isNull,
    );
    expect(
      desktopForYouBackfillRoundLabel(
        game: selected[1],
        currentGame: selected.first,
      ),
      'R5',
    );
  });
}

GamesTourModel _game(
  String gameId, {
  required int round,
  GameStatus status = GameStatus.whiteWins,
}) {
  return GamesTourModel(
    gameId: gameId,
    whitePlayer: _player('White $round'),
    blackPlayer: _player('Black $round'),
    whiteTimeDisplay: '',
    blackTimeDisplay: '',
    whiteClockCentiseconds: 0,
    blackClockCentiseconds: 0,
    gameStatus: status,
    roundId: 'round-$round',
    roundSlug: 'round-$round',
    tourId: 'tour-1',
  );
}

PlayerCard _player(String name) {
  return PlayerCard(
    name: name,
    federation: '',
    title: '',
    rating: 0,
    countryCode: '',
    team: null,
  );
}

GamesTourModel _matchGame(String gameId, {required int round}) {
  return GamesTourModel(
    gameId: gameId,
    whitePlayer: _player(round.isEven ? 'Player A' : 'Player B'),
    blackPlayer: _player(round.isEven ? 'Player B' : 'Player A'),
    whiteTimeDisplay: '',
    blackTimeDisplay: '',
    whiteClockCentiseconds: 0,
    blackClockCentiseconds: 0,
    gameStatus: GameStatus.whiteWins,
    roundId: 'round-$round',
    roundSlug: 'round-$round',
    tourId: 'match-tour',
  );
}
