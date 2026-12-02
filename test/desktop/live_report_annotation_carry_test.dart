import 'package:chessever/desktop/panes/board_pane.dart';
import 'package:chessever/screens/chessboard/analysis/chess_game.dart';
import 'package:chessever/desktop/services/engine/game_analysis_report.dart'
    show GameMoveClassification;
import 'package:chessever/screens/chessboard/utils/chessever_annotation.dart'
    hide mergeGameReportAnnotationsForGif;
import 'package:flutter_test/flutter_test.dart';

// The live row alternates between the broadcast ingester's bare write and the
// analysis service's annotated rewrite of the same moves.
const _raw2 =
    '[Event "WCC"]\n[Result "*"]\n\n'
    '1. e4 { [%clk 1:59:50] } e5 { [%clk 1:59:40] } *';
const _annotated2 =
    '[Event "WCC"]\n[Result "*"]\n[ChessEverReport "v1 aaaa"]\n\n'
    '1. e4 \$1 \$242 { [%eval 0.3] [%clk 1:59:50] } '
    'e5 \$6 \$244 { [%eval 0.9] [%clk 1:59:40] } *';
const _raw3 =
    '[Event "WCC"]\n[Result "*"]\n\n'
    '1. e4 { [%clk 1:59:50] } e5 { [%clk 1:59:40] } '
    '2. Nf3 { [%clk 1:59:30] } *';
const _annotated3 =
    '[Event "WCC"]\n[Result "*"]\n[ChessEverReport "v1 bbbb"]\n\n'
    '1. e4 \$241 { [%eval 0.2] [%clk 1:59:50] } '
    'e5 { [%eval 0.4] [%clk 1:59:40] } '
    '2. Nf3 \$1 \$242 { [%eval 0.4] [%clk 1:59:30] } *';

ChessGame _parse(String pgn) => ChessGame.fromPgn('wcc-1', pgn);

Map<int, GameMoveClassification?> _badges(ChessGame game) => {
  for (final entry in chesseverAnnotationsFromMainline(game).entries)
    entry.key: _classOf(game.mainline[entry.key].nags),
};

GameMoveClassification? _classOf(List<int>? nags) {
  for (final nag in <int>[...?nags]) {
    final type = classificationForChesseverNag(nag);
    if (type != null) return type;
  }
  return null;
}

void main() {
  test('annotated then raw with one more move keeps the earlier badges', () {
    final shown = _parse(_annotated2);
    final next = carryForwardLiveReportAnnotations(
      previous: shown,
      incoming: _parse(_raw3),
    );

    expect(next.mainline.map((m) => m.san), ['e4', 'e5', 'Nf3']);
    expect(_badges(next), {
      0: GameMoveClassification.bestMove,
      1: GameMoveClassification.inaccuracy,
    });
    expect(next.mainline[0].nags, containsAll(<int>[1, 242]));
    expect(next.mainline[1].nags, containsAll(<int>[6, 244]));
    expect(next.mainline[0].eval, shown.mainline[0].eval);
    expect(next.mainline[1].eval, shown.mainline[1].eval);
    // The new move has nothing to inherit and the clocks stay the feed's.
    expect(next.mainline[2].nags ?? const <int>[], isEmpty);
    expect(next.mainline[2].eval, isNull);
    expect(next.mainline[2].clockTime, _parse(_raw3).mainline[2].clockTime);
  });

  test('raw then annotated shows the report', () {
    final next = carryForwardLiveReportAnnotations(
      previous: _parse(_raw2),
      incoming: _parse(_annotated2),
    );

    expect(_badges(next), {
      0: GameMoveClassification.bestMove,
      1: GameMoveClassification.inaccuracy,
    });
  });

  test('annotated then annotated replaces the old report', () {
    final next = carryForwardLiveReportAnnotations(
      previous: _parse(_annotated2),
      incoming: _parse(_annotated3),
    );

    // e4 is reclassified, e5 lost its class, Nf3 is new.
    expect(_badges(next), {
      0: GameMoveClassification.goodMove,
      2: GameMoveClassification.bestMove,
    });
    expect(next.mainline[0].nags, isNot(contains(1)));
    expect(next.mainline[1].nags ?? const <int>[], isEmpty);
    expect(next.mainline[1].eval, _parse(_annotated3).mainline[1].eval);
  });

  test('an incoming class on a raw write wins over the old one', () {
    final next = carryForwardLiveReportAnnotations(
      previous: _parse(_annotated2),
      incoming: _parse('[Result "*"]\n\n1. e4 \$2 \$246 e5 *'),
    );

    expect(next.mainline[0].nags, <int>[2, 246]);
    expect(_badges(next)[1], GameMoveClassification.inaccuracy);
  });

  test('moves after a divergence inherit nothing', () {
    final next = carryForwardLiveReportAnnotations(
      previous: _parse(_annotated2),
      incoming: _parse('[Result "*"]\n\n1. e4 c5 2. Nf3 *'),
    );

    expect(_badges(next), {0: GameMoveClassification.bestMove});
    expect(next.mainline[1].eval, isNull);
  });

  test('carried badges do not count as local edits against the raw row', () {
    final carried = carryForwardLiveReportAnnotations(
      previous: _parse(_annotated2),
      incoming: _parse(_raw3),
    ).copyWith(gameId: 'wcc-1');

    expect(
      doesGameTreeMatchBroadcastPgn(game: carried, broadcastPgn: _raw3),
      isTrue,
    );
    final withComment = carried.copyWith(
      mainline: <ChessMove>[
        carried.mainline.first.copyWith(comments: const <String>['mine']),
        ...carried.mainline.skip(1),
      ],
    );
    expect(
      doesGameTreeMatchBroadcastPgn(game: withComment, broadcastPgn: _raw3),
      isFalse,
    );
  });
}
