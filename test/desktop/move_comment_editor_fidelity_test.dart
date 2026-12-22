import 'package:chessever/screens/chessboard/analysis/chess_game.dart';
import 'package:chessever/screens/chessboard/notation/notation_tree.dart';
import 'package:chessever/screens/chessboard/utils/pgn_external_compat.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null);
  });

  test(
    'long commentary preserves tree clocks and evaluation in PGN round trips',
    () {
      _expectPgnRoundTrip(
        List.filled(100, 'Long analytical commentary ♞.').join('\n\n'),
      );
    },
  );
}

void _expectPgnRoundTrip(String note) {
  final base = ChessGame.fromPgn(
    'comment-round-trip',
    r'[Result "*"]'
        '\n\n'
        r'1. e4 $18 {[%clk 0:05:00]} e5 (1... c5 {Untouched variation}) *',
  );
  final before = base.toJson();
  final edited = base.copyWith(
    mainline: [
      base.mainline.first.copyWith(
        comments: [...?base.mainline.first.comments, note],
      ),
      ...base.mainline.skip(1),
    ],
  );
  final native = exportGameToPgn(edited);
  final outputs = [native, toExternalCompatiblePgn(native)];
  String normalize(String s) => s.replaceAll(RegExp(r'\s+'), ' ').trim();
  for (final pgn in outputs) {
    final reopened = ChessGame.fromPgn('reopened-comment', pgn);
    final comments = reopened.mainline.first.comments ?? const <String>[];
    expect(comments.map(normalize).join(' '), contains(normalize(note)));
    expect(comments.join(' '), contains('[%clk 0:05:00]'));
    expect(reopened.mainline.first.nags, contains(18));
    final variations =
        reopened.mainline
            .expand((move) => move.variations ?? const <ChessLine>[])
            .toList();
    expect(variations, hasLength(1));
    expect(variations.single.single.comments, ['Untouched variation']);
    expect(
      reopened.mainline.map((m) => m.uci),
      edited.mainline.map((m) => m.uci),
    );
  }
  expect(base.toJson(), before);
}
