import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tessera_chess/src/render/paper_marks.dart';
import 'package:tessera_chess/src/render/surface.dart';
import 'package:tessera_chess/tessera_chess.dart';

RenderTesseraBoard boardOf(WidgetTester tester) =>
    tester.allRenderObjects.whereType<RenderTesseraBoard>().last;

Widget host(Widget board, {bool reduceMotion = false}) => MediaQuery(
  data: MediaQueryData(disableAnimations: reduceMotion),
  child: Directionality(
    textDirection: TextDirection.ltr,
    child: Align(
      alignment: Alignment.topLeft,
      child: SizedBox.square(dimension: 400, child: board),
    ),
  ),
);

Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 60; i++) {
    await tester.pump(const Duration(milliseconds: 20));
  }
}

void main() {
  test('paper pieces build at every level of detail', () {
    // 20 px: one flat cut; 30 px: layers; 90 px: fibres and ridges.
    for (final px in [20.0, 30.0, 90.0]) {
      final atlas = PieceAtlas.of(TesseraPieceSet.kirigami, px);
      expect(atlas.image.width, greaterThan(0));
      expect(atlas.shadow.width, atlas.image.width);
      expect(atlas.shadow.height, atlas.image.height);
    }
  });

  test('paper boards bake without the surface shader', () {
    for (final theme in [
      TesseraBoardTheme.kraft,
      TesseraBoardTheme.sage,
      TesseraBoardTheme.slate,
    ]) {
      final image = SurfaceCache.lookup(theme, 400, 16);
      expect(image, isNotNull, reason: theme.id);
      final marks = PaperMarks.of(theme, 50);
      expect(marks.image.width, greaterThan(marks.cell * 6));
    }
  });

  testWidgets('every paper motion settles and then draws no frames', (
    tester,
  ) async {
    final fen = ValueNotifier(
      'rnbqkbnr/pppp1ppp/8/4p3/3P4/8/PPP1PPPP/RNBQKBNR',
    );
    final last = ValueNotifier<String?>(null);
    final check = ValueNotifier<int?>(null);
    addTearDown(fen.dispose);
    addTearDown(last.dispose);
    addTearDown(check.dispose);
    await tester.pumpWidget(
      host(
        ListenableBuilder(
          listenable: Listenable.merge([fen, last, check]),
          builder:
              (context, _) => TesseraBoard(
                fen: fen.value,
                theme: TesseraTheme.kirigami,
                borderRadius: 12,
                lastMove: TesseraMove.tryUci(last.value),
                checkSquare: check.value,
              ),
        ),
      ),
    );
    await tester.pump();

    // A capture: the corner turns down, the taken pawn folds and slides out.
    fen.value = 'rnbqkbnr/pppp1ppp/8/4P3/8/8/PPP1PPPP/RNBQKBNR';
    last.value = 'd4e5';
    await tester.pump();
    expect(boardOf(tester).debugAnimating, isTrue);
    await settle(tester);
    expect(boardOf(tester).debugAnimating, isFalse);

    // A check: the king's tile is cut open.
    fen.value = 'rnbqkbnr/ppppQppp/8/8/8/8/PPP1PPPP/RNB1KBNR';
    last.value = 'd1e7';
    check.value = TesseraSquare.parse('e8');
    await tester.pump();
    expect(boardOf(tester).debugAnimating, isTrue);
    await settle(tester);
    expect(boardOf(tester).debugAnimating, isFalse);

    // A promotion: the pawn turns over into its new piece.
    check.value = null;
    fen.value = '4k3/P7/8/8/8/8/8/4K3';
    last.value = null;
    await settle(tester);
    fen.value = 'Q3k3/8/8/8/8/8/8/4K3';
    last.value = 'a7a8q';
    await tester.pump();
    await settle(tester);
    expect(boardOf(tester).debugAnimating, isFalse);

    // At rest with every mark showing, no frames are asked for.
    final before = tester.binding.hasScheduledFrame;
    expect(before, isFalse);
  });

  testWidgets('reduced motion shows paper marks at rest at once', (
    tester,
  ) async {
    final fen = ValueNotifier(
      'rnbqkbnr/pppp1ppp/8/4p3/3P4/8/PPP1PPPP/RNBQKBNR',
    );
    addTearDown(fen.dispose);
    await tester.pumpWidget(
      host(
        ValueListenableBuilder<String>(
          valueListenable: fen,
          builder:
              (context, f, _) => TesseraBoard(
                fen: f,
                theme: TesseraTheme.kirigami,
                lastMove:
                    f.startsWith('rnbqkbnr/pppp1ppp/8/4P3')
                        ? TesseraMove.tryUci('d4e5')
                        : null,
                checkSquare: null,
              ),
        ),
        reduceMotion: true,
      ),
    );
    await tester.pump();
    fen.value = 'rnbqkbnr/pppp1ppp/8/4P3/8/8/PPP1PPPP/RNBQKBNR';
    await tester.pump();
    expect(boardOf(tester).debugAnimating, isFalse);
  });
}
