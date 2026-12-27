import 'package:chessever/screens/chessboard/analysis/chess_game.dart';
import 'package:chessever/screens/chessboard/notation/notation_tree.dart';
import 'package:chessever/screens/chessboard/utils/pgn_external_compat.dart';
import 'package:flutter_test/flutter_test.dart';

const _pgn = '''
[Event "Study"]
[Result "*"]

{Intro is not before-move text} 1. {Before White} e4 {After White}
1... {Before Black} {Second before Black} e5 \$1 {After Black}
(1... {Variation plan} c5 {After c5} 2. {Develop here} Nf3) 2.Nf3 Nc6 *
''';

void main() {
  test(
    'native and external PGN preserve numbered before and after placement',
    () {
      void check(ChessGame game) {
        final first = game.mainline[0];
        final second = game.mainline[1];
        expect(game.rootComments, ['Intro is not before-move text']);
        expect(first.startingComments, ['Before White']);
        expect(first.comments, ['After White']);
        expect(second.startingComments, [
          'Before Black',
          'Second before Black',
        ]);
        expect(second.comments, ['After Black']);
        expect(second.nags, [1]);
        final variation = first.variations!.single;
        expect(variation.first.startingComments, ['Variation plan']);
        expect(variation.first.comments, ['After c5']);
        expect(variation.last.startingComments, ['Develop here']);
      }

      final game = ChessGame.fromPgn('', _pgn);
      check(game);
      final native = exportGameToPgn(game);
      final external = toExternalCompatiblePgn(native);
      for (final pgn in [native, external]) {
        expect(pgn, isNot(contains('CE-before:')));
        expect(
          pgn,
          isNot(matches(RegExp(r'\{ Second before Black \}\s*1\.\.\.'))),
        );
        check(ChessGame.fromPgn('', pgn));
      }
    },
  );
}
