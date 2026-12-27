import 'package:chessever/desktop/panes/board_pane.dart';
import 'package:chessever/desktop/widgets/variation_fork_chooser.dart';
import 'package:chessever/screens/chessboard/analysis/chess_game.dart';
import 'package:chessever/screens/chessboard/analysis/chess_game_navigator.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'h6 within a variation offers Nxc4 and Re1 without leaving the line',
    () {
      final game = _h6Game();
      const current = <int>[0, 0, 0];
      final next = manualBoardForwardPointerForTesting(game, current);
      expect(next, [0, 0, 1]);
      final options =
          resolveVariationForkOptions(
            game: game,
            current: current,
            next: next!,
          )!;
      expect(options.map((o) => o.san), ['Nxc4', 'Re1']);
      expect(options.map((o) => o.pointer), [
        [0, 0, 1],
        [0, 0, 0, 0, 0],
      ]);
      expect(
        ChessGameNavigatorState(
          game: game,
          movePointer: options[1].pointer,
        ).currentMove?.uci,
        'f1e1',
      );
      expect(manualBoardForwardPointerForTesting(game, [0, 0, 1]), isNull);
    },
  );
}

// Reduced from the reported game's actual move/FEN tree. No private game,
// player metadata, comments or archive headers are included in this fixture.
ChessGame _h6Game() {
  final continuation = ChessGame.fromPgn('h6-reduced', '''
[SetUp "1"]
[FEN "r2qr1k1/1bp2ppp/pb1p1n2/8/2pPP3/4B2P/PPBN1PP1/RQ3RK1 b - - 1 16"]
[Result "*"]

16... h6 17. Nxc4 *
''');
  final alternative = ChessGame.fromPgn('h6-alternative', '''
[SetUp "1"]
[FEN "r2qr1k1/1bp2pp1/pb1p1n1p/8/2pPP3/4B2P/PPBN1PP1/RQ3RK1 w - - 0 17"]
[Result "*"]

17. Re1 Rb8 *
''');
  final branch = [
    continuation.mainline.first.copyWith(
      variations: [alternative.mainline],
      overrideVariations: true,
    ),
    ...continuation.mainline.skip(1),
  ];
  final parent = ChessGame.fromPgn('h6-parent', '''
[SetUp "1"]
[FEN "r2qr1k1/1bp2ppp/pb1p1n2/8/2pPP3/4B2P/PPBN1PP1/RQ3RK1 b - - 1 16"]
[Result "*"]

16... a5 *
''');
  return parent.copyWith(
    mainline: [
      parent.mainline.first.copyWith(
        variations: [branch],
        overrideVariations: true,
      ),
    ],
  );
}
