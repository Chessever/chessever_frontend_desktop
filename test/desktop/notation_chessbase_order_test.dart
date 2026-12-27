import 'dart:io';

import 'package:chessever/desktop/utils/notation_vertical_navigation.dart';
import 'package:chessever/screens/chessboard/analysis/chess_game.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

String get _fixturePath =>
    Platform.environment['CHESSEVER_PRIVATE_NOTATION_FIXTURE'] ??
    'test/fixtures/notation_chessbase_order.pgn';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    final loader = FontLoader('Geist')
      ..addFont(rootBundle.load('assets/fonts/Geist-VariableFont_wght.ttf'));
    await loader.load();
  });
  test('ChessBase ladder rows put the preferred white move before its RAV', () {
    final game = ChessGame.fromPgn(
      'rows',
      File(_fixturePath).readAsStringSync(),
    );
    final order =
        notationNavigationRows(
          game,
        ).expand((row) => row.entries).map((entry) => entry.pointer).toList();
    int index(List<int> p) =>
        order.indexWhere((other) => other.toString() == p.toString());
    expect(index(const [6]), lessThan(index(const [5, 0, 0])));
  });
  test('ChessBase navigation follows the preferred move before its branch', () {
    final game = ChessGame.fromPgn(
      'chessbase-navigation-fixture',
      File(_fixturePath).readAsStringSync(),
    );
    final order = visibleNotationMoveOrder(
      game: game,
      activePointer: const [6],
    );
    int index(List<int> pointer) => order.indexWhere(
      (p) =>
          p.length == pointer.length &&
          List.generate(
            pointer.length,
            (i) => p[i] == pointer[i],
          ).every((v) => v),
    );
    expect(index(const [6]), greaterThanOrEqualTo(0));
    expect(index(const [5, 0, 0]), greaterThan(index(const [6])));
  });
}
