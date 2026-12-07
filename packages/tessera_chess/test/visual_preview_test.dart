// Renders previews of the piece sets and board themes to PNG files, for
// reviewing the art without launching an app. Skipped unless
// TESSERA_PREVIEW_DIR is set:
//
//   TESSERA_PREVIEW_DIR=/tmp/tessera flutter test test/visual_preview_test.dart
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tessera_chess/tessera_chess.dart';

final String? _out = Platform.environment['TESSERA_PREVIEW_DIR'];

Future<void> _savePng(ui.Image image, String name) async {
  final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
  File('$_out/$name.png').writeAsBytesSync(bytes!.buffer.asUint8List());
}

const _middlegame =
    'r1bq1rk1/pp2bppp/2n1pn2/3p4/2PP4/2N1PN2/PP1B1PPP/R2QKB1R w KQ - 0 9';
const _foolsMate =
    'rnb1kbnr/pppp1ppp/8/4p3/6Pq/5P2/PPPPP2P/RNBQKBNR w KQkq - 1 3';

void main() {
  testWidgets('render previews', skip: _out == null, (tester) async {
    Directory(_out!).createSync(recursive: true);
    await tester.runAsync(() async {
      final font = File('../../assets/fonts/Geist-VariableFont_wght.ttf');
      if (font.existsSync()) {
        final bytes = font.readAsBytesSync();
        final loader = FontLoader('Roboto')
          ..addFont(Future.value(ByteData.sublistView(bytes)));
        await loader.load();
      }
      await TesseraShaders.load();
    });

    // Atlases at a large and a card size, both sets.
    await tester.runAsync(() async {
      for (final set in TesseraPieceSet.all) {
        for (final px in [256.0, 48.0, 22.0]) {
          await _savePng(
            PieceAtlas.of(set, px).image,
            'atlas_${set.id}_${px.toInt()}',
          );
        }
      }
    });

    tester.view.physicalSize = const Size(2400, 1800);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);

    final key = GlobalKey();
    final themes = [
      TesseraTheme.tide,
      TesseraTheme.terrazzo,
      TesseraTheme.ink,
      TesseraTheme.tide.copyWith(board: TesseraBoardTheme.tideFlat),
    ];
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: RepaintBoundary(
          key: key,
          child: ColoredBox(
            color: const Color(0xFF0C0C0E),
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      for (final (i, theme) in themes.indexed)
                        Padding(
                          padding: const EdgeInsets.only(right: 20),
                          child: SizedBox.square(
                            dimension: 250,
                            child: TesseraBoard(
                              fen: i.isEven ? _middlegame : _foolsMate,
                              theme: theme,
                              borderRadius: 6,
                              coordinates: true,
                              lastMove: TesseraMove.tryUci(
                                i.isEven ? 'c1d2' : 'd8h4',
                              ),
                              checkSquare:
                                  i.isEven ? null : TesseraSquare.parse('e1'),
                              shapes: const [
                                TesseraArrow(12, 28),
                                TesseraArrow(6, 21, color: 1),
                                TesseraRing(35, color: 2),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 24),
                  Row(
                    children: [
                      for (final theme in themes)
                        for (final side in [120.0, 88.0])
                          Padding(
                            padding: const EdgeInsets.only(right: 16),
                            child: SizedBox.square(
                              dimension: side,
                              child: TesseraBoard(
                                fen: _middlegame,
                                theme: theme,
                                borderRadius: 4,
                                lastMove: TesseraMove.tryUci('c1d2'),
                              ),
                            ),
                          ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.runAsync(() async {
      final boundary =
          key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      await _savePng(await boundary.toImage(pixelRatio: 2), 'boards');
    });

    // Close-up of the materials.
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: RepaintBoundary(
          key: key,
          child: ColoredBox(
            color: const Color(0xFF0C0C0E),
            child: Row(
              children: [
                for (final theme in themes.take(3))
                  Padding(
                    padding: const EdgeInsets.all(8),
                    child: SizedBox.square(
                      dimension: 370,
                      child: TesseraBoard(
                        fen: _foolsMate,
                        theme: theme,
                        borderRadius: 8,
                        checkSquare: TesseraSquare.parse("e1"),
                        lastMove: TesseraMove.tryUci("d8h4"),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.runAsync(() async {
      final boundary =
          key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      await _savePng(await boundary.toImage(pixelRatio: 2), "zoom");
    });

    // Effects, frozen mid-animation: capture, capture with check, promotion.
    final scenes = [
      (
        'rnbqkbnr/pppp1ppp/8/4p3/3P4/8/PPP1PPPP/RNBQKBNR',
        'rnbqkbnr/pppp1ppp/8/4P3/8/8/PPP1PPPP/RNBQKBNR',
        'd4e5',
        null,
      ),
      (
        'rnbqkbnr/pppp1ppp/8/4p3/4P3/5Q2/PPPP1PPP/RNB1KBNR',
        'rnbqkbnr/pppp1Qpp/8/4p3/4P3/8/PPPP1PPP/RNB1KBNR',
        'f3f7',
        TesseraSquare.parse('e8'),
      ),
      ('4k3/P7/8/8/8/8/8/4K3', 'Q3k3/8/8/8/8/8/8/4K3', 'a7a8', null),
    ];
    final after = ValueNotifier(false);
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: RepaintBoundary(
          key: key,
          child: ColoredBox(
            color: const Color(0xFF0C0C0E),
            child: ValueListenableBuilder<bool>(
              valueListenable: after,
              builder:
                  (context, done, _) => Row(
                    children: [
                      for (final (before, next, uci, check) in scenes)
                        Padding(
                          padding: const EdgeInsets.all(8),
                          child: SizedBox.square(
                            dimension: 360,
                            child: TesseraBoard(
                              fen: done ? next : before,
                              lastMove: done ? TesseraMove.tryUci(uci) : null,
                              checkSquare: done ? check : null,
                              effects: TesseraEffects.full,
                              borderRadius: 8,
                            ),
                          ),
                        ),
                    ],
                  ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    after.value = true;
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    for (var t = 0; t < 24; t++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    await tester.runAsync(() async {
      final boundary =
          key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      await _savePng(await boundary.toImage(pixelRatio: 2), 'fx');
    });

    // Play states: the promotion picker hanging from the top and rising from
    // the bottom, and the keyboard cursor over a selection.
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: RepaintBoundary(
          key: key,
          child: ColoredBox(
            color: const Color(0xFF0C0C0E),
            child: Row(
              children: [
                for (final (theme, fen) in [
                  (TesseraTheme.tide, 'r3k2r/1P3ppp/2n5/8/8/8/PPP2PPP/R3K2R'),
                  (TesseraTheme.ink, 'r3k2r/ppp2ppp/8/8/8/2N5/PP1p1PPP/R3K2R'),
                  (TesseraTheme.terrazzo, _middlegame),
                ])
                  Padding(
                    padding: const EdgeInsets.all(8),
                    child: SizedBox.square(
                      dimension: 360,
                      child: TesseraBoard(
                        fen: fen,
                        theme: theme,
                        borderRadius: 8,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    final play =
        tester.allRenderObjects.whereType<RenderTesseraBoard>().toList();
    final sq = TesseraSquare.parse;
    play[0]
      ..showPromotion(sq('b7')!, sq('a8')!)
      ..promotionHover = 1;
    play[1].showPromotion(sq('d2')!, sq('d1')!);
    play[2]
      ..selection = (sq('f3'), [sq('e5')!, sq('g5')!, sq('h4')!, sq('g1')!])
      ..keyboardCursor = sq('g5')
      ..premoves = [TesseraMove(sq('d1')!, sq('b3')!)];
    for (var t = 0; t < 4; t++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    await tester.runAsync(() async {
      final boundary =
          key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      await _savePng(await boundary.toImage(pixelRatio: 2), 'play');
    });
  });
}
