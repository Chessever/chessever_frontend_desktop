import 'package:chessever/desktop/widgets/variation_fork_chooser.dart';
import 'package:chessever/screens/chessboard/analysis/chess_game.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('resolveVariationForkOptions', () {
    test(
      'renders mainline and variation continuations as one-line previews',
      () {
        final mainline = _line(12);
        final variation = _line(12, whitePrefix: 'Vw', blackPrefix: 'Vb');
        final game = _gameWithFork(mainline: mainline, variations: [variation]);

        final options = resolveVariationForkOptions(
          game: game,
          next: const [0],
        );

        expect(options, isNotNull);
        expect(options, hasLength(2));
        expect(options![0].label, 'Mainline');
        expect(options[0].san, 'W1');
        expect(options[0].previewLine, _expectedLine(10));
        expect(options[1].label, 'Variation');
        expect(options[1].san, 'Vw1');
        expect(
          options[1].previewLine,
          _expectedLine(10, whitePrefix: 'Vw', blackPrefix: 'Vb'),
        );
      },
    );

    test(
      'does not offer a black continuation before entering a white move',
      () {
        final game = ChessGame(
          gameId: 'continuation-before-white',
          startingFen: 'start',
          metadata: const {},
          mainline: [
            _move(
              10,
              'Qd2',
              ChessColor.white,
              variations: [
                [_move(10, 'a5', ChessColor.black)],
              ],
            ),
            _move(10, 'Be6', ChessColor.black),
          ],
        );

        final options = resolveVariationForkOptions(
          game: game,
          current: const [],
          next: const [0],
        );

        expect(options, isNull);
      },
    );

    test(
      'offers black continuation choices after the white move is active',
      () {
        final game = ChessGame(
          gameId: 'continuation-after-white',
          startingFen: 'start',
          metadata: const {},
          mainline: [
            _move(
              10,
              'Qd2',
              ChessColor.white,
              variations: [
                [
                  _move(10, 'a5', ChessColor.black),
                  _move(11, 'Nc4', ChessColor.white),
                ],
              ],
            ),
            _move(10, 'Be6', ChessColor.black),
            _move(11, 'Rc1', ChessColor.white),
          ],
        );

        final options = resolveVariationForkOptions(
          game: game,
          current: const [0],
          next: const [1],
        );

        expect(options, isNotNull);
        expect(options, hasLength(2));
        expect(options![0].san, 'Be6');
        expect(options[0].pointer, const [1]);
        expect(options[0].previewLine, '10... Be6 11.Rc1');
        expect(options[1].san, 'a5');
        expect(options[1].pointer, const [0, 0, 0]);
        expect(options[1].previewLine, '10... a5 11.Nc4');
      },
    );
  });
}

ChessGame _gameWithFork({
  required ChessLine mainline,
  required List<ChessLine> variations,
}) {
  return ChessGame(
    gameId: 'variation-fork-test',
    startingFen: 'start',
    metadata: const {},
    mainline: [
      mainline.first.copyWith(variations: variations, overrideVariations: true),
      ...mainline.skip(1),
    ],
  );
}

ChessLine _line(
  int fullMoves, {
  String whitePrefix = 'W',
  String blackPrefix = 'B',
}) {
  return [
    for (var num = 1; num <= fullMoves; num++) ...[
      _move(num, '$whitePrefix$num', ChessColor.white),
      _move(num, '$blackPrefix$num', ChessColor.black),
    ],
  ];
}

ChessMove _move(
  int num,
  String san,
  ChessColor turn, {
  List<ChessLine>? variations,
}) {
  return ChessMove(
    num: num,
    fen: 'fen-$san',
    san: san,
    uci: san,
    turn: turn,
    variations: variations,
  );
}

String _expectedLine(
  int fullMoves, {
  String whitePrefix = 'W',
  String blackPrefix = 'B',
}) {
  return [
    for (var num = 1; num <= fullMoves; num++)
      '$num.$whitePrefix$num $blackPrefix$num',
  ].join(' ');
}
