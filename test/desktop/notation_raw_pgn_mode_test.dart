import 'package:chessever/desktop/widgets/notation_ladder_view.dart';
import 'package:chessever/screens/chessboard/analysis/chess_game.dart';
import 'package:chessever/services/lichess_move_annotations_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _host({
  required ChessGame game,
  required bool rawPgnMode,
  ValueNotifier<NotationLayoutMode>? layoutModeController,
}) {
  final notation = NotationLadderView(
    game: game,
    activePointer: const [],
    onJump: (_) {},
    rawPgnMode: rawPgnMode,
    layoutModeController: layoutModeController,
    lichessAnnotations: const {
      0: LichessMoveAnnotation(
        type: LichessMoveAnnotationType.inaccuracy,
        comment: 'Lichess advice should hide',
      ),
    },
  );
  return MaterialApp(
    home: Scaffold(
      body: SizedBox(width: 360, height: 420, child: notation),
    ),
  );
}

void main() {
  for (final mode in NotationLayoutMode.values) {
    testWidgets('raw PGN mode shows mainline moves only in ${mode.name}', (
      tester,
    ) async {
      final game = ChessGame.fromPgn(
        'raw-pgn-mode',
        r'1. e4 {secret comment} $1 (1. d4 d5) e5 2. Nf3 1-0',
      );
      final layout = ValueNotifier(mode);
      addTearDown(layout.dispose);
      await tester.pumpWidget(
        _host(game: game, rawPgnMode: true, layoutModeController: layout),
      );
      await tester.pumpAndSettle();

      // Mainline moves stay.
      expect(find.text('e4', findRichText: true), findsOneWidget);
      expect(find.text('e5', findRichText: true), findsOneWidget);
      expect(find.text('Nf3', findRichText: true), findsOneWidget);
      // The variation, the PGN comment and the Lichess advice are hidden.
      expect(find.text('d4', findRichText: true), findsNothing);
      expect(
        find.textContaining('secret comment', findRichText: true),
        findsNothing,
      );
      expect(
        find.textContaining('Lichess advice should hide', findRichText: true),
        findsNothing,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('without raw PGN mode the same game shows them in ${mode.name}', (
      tester,
    ) async {
      final game = ChessGame.fromPgn(
        'raw-pgn-mode-off',
        r'1. e4 {secret comment} $1 (1. d4 d5) e5 2. Nf3 1-0',
      );
      final layout = ValueNotifier(mode);
      addTearDown(layout.dispose);
      await tester.pumpWidget(
        _host(game: game, rawPgnMode: false, layoutModeController: layout),
      );
      await tester.pumpAndSettle();

      expect(find.text('d4', findRichText: true), findsOneWidget);
      expect(
        find.textContaining('secret comment', findRichText: true),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });
  }
}
