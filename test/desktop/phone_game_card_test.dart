import 'package:chessever/desktop/widgets/desktop_game_card.dart';
import 'package:chessever/providers/board_settings_provider_new.dart';
import 'package:chessever/screens/tour_detail/games_tour/providers/games_list_view_mode_provider.dart';
import 'package:dartchess/dartchess.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'phone previews use grey until a theme is selected, without changing desktop',
    () {
      const settings = BoardSettingsNew();
      expect(settings.boardThemeIndex, 1);
      expect(phonePreviewSettings(settings).boardThemeIndex, 9);
      final list = settings.copyWith(
        gamesListViewModeIndex: 2,
        pieceStyleIndex: 3,
      );
      expect(phonePreviewSettings(list).boardThemeIndex, 9);
      expect(phonePreviewSettings(list).pieceStyleIndex, 3);
      final blue = list
          .copyWith(boardThemeIndex: 1)
          .copyWith(showEvaluationBar: false);
      expect(phonePreviewSettings(blue), same(blue));
      expect(phonePreviewSettings(blue).boardThemeIndex, 1);
      expect(
        phonePreviewSettings(
          const BoardSettingsNew(boardThemeIndex: 8),
        ).boardThemeIndex,
        8,
      );
    },
  );

  test('phone geometry fits two boards at 320 and caps landscape widths', () {
    const mini = GamesListViewMode.chessBoardGrid;
    const full = GamesListViewMode.chessBoard;
    expect(PhoneCardMetrics.columnsFor(mini, 296), 2);
    expect(PhoneCardMetrics.columnsFor(mini, 250), 1);
    expect(PhoneCardMetrics.columnsFor(full, 400), 1);
    expect(full.desktopLayout, DesktopCardLayout.list);
    expect(full.phoneLayout, DesktopCardLayout.grid);
    for (final width in [296.0, 366.0, 406.0, 820.0]) {
      for (final mode in GamesListViewMode.values) {
        final columns = PhoneCardMetrics.columnsFor(mode, width);
        final metrics = PhoneCardMetrics.fit(
          available: width,
          screenHeight: width > 500 ? 390 : 740,
          layout: mode.phoneLayout,
          columns: columns,
        );
        expect(
          columns * metrics.width + (columns - 1) * PhoneCardMetrics.gap,
          lessThanOrEqualTo(width),
        );
        if (mode == GamesListViewMode.gamesCard) {
          expect(metrics.height, PhoneCardMetrics.pairingHeight);
        } else {
          expect(metrics.height, greaterThan(metrics.width));
          if (width > 500) expect(metrics.width, lessThanOrEqualTo(302));
        }
      }
    }
  });

  test(
    'phone pairing labels use the move number and the piece at destination',
    () {
      Position position = Chess.initial;
      for (final san
          in 'e4 e5 Nf3 Nc6 Bb5 a6 Ba4 Nf6 O-O Be7 Re1 b5 Bb3 d6 c3 O-O h3 Nb8 d4 Nbd7 c4 c6 Nc3 Bb7 a3 Re8 Be3 Bf8 Qd2 h6 Rad1 Qc7'
              .split(' ')) {
        final move = position.parseSan(san)!;
        position = position.play(move);
        final white = position.turn == Side.black;
        final number = position.fullmoves - (white ? 0 : 1);
        expect(
          phoneCardMoveLabel(move.uci, position.fen),
          '$number${white ? '.' : '...'}$san',
        );
      }
      expect(phoneCardMoveLabel('d8c7', position.fen), '16...Qc7');
    },
  );

  test('phone pairing labels handle special and incomplete positions', () {
    expect(
      phoneCardMoveLabel('e1g1', '4k3/8/8/8/8/8/8/5RK1 b - - 1 9'),
      '9.O-O',
    );
    expect(
      phoneCardMoveLabel('a7a8q', 'Q3k3/8/8/8/8/8/8/4K3 b - - 0 45'),
      '45.a8=Q+',
    );
    expect(
      phoneCardMoveLabel('e4d5', '4k3/8/8/3P4/8/8/8/4K3 b - - 0 4'),
      '4.exd5',
    );
    expect(phoneCardMoveLabel('e2e4', 'broken'), 'e2e4');
    expect(phoneCardMoveLabel('Qxh7#', null), 'Qxh7#');
    expect(phoneCardMoveLabel(null, null), isEmpty);
  });
}
