import 'dart:ui' as ui;

import 'package:chessground/chessground.dart' as cg;
import 'package:chessground/src/widgets/board_painter.dart';
import 'package:dartchess/dartchess.dart';
import 'package:fast_immutable_collections/fast_immutable_collections.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/widgets/desktop_chess_board.dart';
import 'package:chessever/providers/board_settings_provider_new.dart';

const _fen = '6k1/3R1ppp/1p2p3/4P3/8/1NP2q2/P4P1P/5R1K w - - 0 1';
const _size = 400.0;
const _mint = cg.SquareHighlight(
  details: cg.HighlightDetails(solidColor: Color(0xCCADE1CD)),
);
const _draw = IMapConst<Square, cg.SquareHighlight>({
  Square.g8: _mint,
  Square.h1: _mint,
});

void main() {
  testWidgets('draw tint updates in place and clears on replay', (
    tester,
  ) async {
    final key = GlobalKey();
    await _render(
      tester,
      Side.white,
      draw: false,
      under: false,
      boundaryKey: key,
    );
    final controller =
        tester.widget<cg.Chessboard>(find.byType(cg.Chessboard)).controller;
    await _render(
      tester,
      Side.white,
      draw: true,
      under: true,
      boundaryKey: key,
    );
    expect(
      tester.widget<cg.Chessboard>(find.byType(cg.Chessboard)).controller,
      same(controller),
    );
    expect(_highlights(tester).squareHighlights, hasLength(2));
    await _render(
      tester,
      Side.white,
      draw: false,
      under: false,
      boundaryKey: key,
    );
    expect(
      tester.widget<cg.Chessboard>(find.byType(cg.Chessboard)).controller,
      same(controller),
    );
    expect(_highlights(tester).squareHighlights, isEmpty);
  });
}

HighlightsPainter _highlights(WidgetTester tester) =>
    tester
        .widgetList<CustomPaint>(find.byType(CustomPaint))
        .map((w) => w.painter)
        .whereType<HighlightsPainter>()
        .single;

Future<({Uint8List rgba, Uint8List png})> _render(
  WidgetTester tester,
  Side orientation, {
  required bool draw,
  required bool under,
  GlobalKey? boundaryKey,
}) async {
  final key = boundaryKey ?? GlobalKey();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [boardSettingsProviderNew.overrideWith(_Settings.new)],
      child: MaterialApp(
        theme: ThemeData(fontFamily: 'Geist'),
        home: Align(
          alignment: Alignment.topLeft,
          child: RepaintBoundary(
            key: key,
            child: SizedBox.square(
              dimension: _size,
              child: DesktopChessBoard(
                size: _size,
                fen: _fen,
                orientation: orientation,
                playerSide: cg.PlayerSide.none,
                sideToMove: Side.white,
                validMoves: const {},
                onMove: (_, {viaDragAndDrop}) {},
                lastMove: const NormalMove(from: Square.g4, to: Square.f3),
                squareHighlights: draw ? _draw : const IMapConst({}),
                squareHighlightsUnderPieces: under,
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  final boundary =
      key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  final result = await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: 1);
    final rgba =
        (await image.toByteData(
          format: ui.ImageByteFormat.rawRgba,
        ))!.buffer.asUint8List();
    final png =
        (await image.toByteData(
          format: ui.ImageByteFormat.png,
        ))!.buffer.asUint8List();
    image.dispose();
    return (rgba: rgba, png: png);
  });
  return result!;
}

class _Settings extends BoardSettingsNotifierNew {
  @override
  Future<BoardSettingsNew> build() async {
    const value = BoardSettingsNew();
    state = const AsyncValue.data(value);
    return value;
  }
}
