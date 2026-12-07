import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tessera_chess/src/art/paper.dart';
import 'package:tessera_chess/tessera_chess.dart';

RenderTesseraBoard boardOf(WidgetTester tester) =>
    tester.allRenderObjects.whereType<RenderTesseraBoard>().last;

/// Plays a capture (with a check) and a promotion on a board whose pieces
/// move in [motion]'s way, and expects every motion to finish.
Future<void> playThrough(WidgetTester tester, TesseraMotion motion) async {
  final pieces = TesseraPieceSet.custom(
    id: 'motion-${motion.hashCode}',
    painter: paintPaperPiece,
    motion: motion,
  );
  final fen = ValueNotifier('rnbqkbnr/pppp1ppp/8/4p3/3P4/8/PPP1PPPP/RNBQKBNR');
  final last = ValueNotifier<String?>(null);
  addTearDown(fen.dispose);
  addTearDown(last.dispose);
  await tester.pumpWidget(
    Directionality(
      textDirection: TextDirection.ltr,
      child: Align(
        alignment: Alignment.topLeft,
        child: SizedBox.square(
          dimension: 400,
          child: ListenableBuilder(
            listenable: Listenable.merge([fen, last]),
            builder:
                (context, _) => TesseraBoard(
                  fen: fen.value,
                  theme: TesseraTheme(
                    board: TesseraBoardTheme.kraft,
                    pieces: pieces,
                  ),
                  lastMove: TesseraMove.tryUci(last.value),
                ),
          ),
        ),
      ),
    ),
  );
  await tester.pump();

  Future<void> settle() async {
    for (var i = 0; i < 80; i++) {
      await tester.pump(const Duration(milliseconds: 20));
    }
  }

  // Sets up [before] (cut, not animated), then plays [after] and expects it
  // to animate and finish.
  Future<void> play(
    String before,
    String after,
    String uci,
    String what,
  ) async {
    if (fen.value != before) {
      fen.value = before;
      last.value = null;
      await settle();
    }
    fen.value = after;
    last.value = uci;
    await tester.pump();
    expect(boardOf(tester).debugAnimating, isTrue, reason: '$motion $what');
    await settle();
    expect(boardOf(tester).debugAnimating, isFalse, reason: '$motion $what');
  }

  // Long moves along the back rank and up an edge file (the step flight
  // counts squares, the spring's overshoot is held, a sweep must bow onto
  // the board).
  await play('4k3/8/8/8/8/8/8/R3K3', '4k3/8/8/8/8/8/8/4K2R', 'a1h1', 'long');
  await play('4k3/8/8/8/8/8/8/4K2R', '4k2R/8/8/8/8/8/8/4K3', 'h1h8', 'file');
  // A capture, and one on the edge file from straight below.
  await play(
    'rnbqkbnr/pppp1ppp/8/4p3/3P4/8/PPP1PPPP/RNBQKBNR',
    'rnbqkbnr/pppp1ppp/8/4P3/8/8/PPP1PPPP/RNBQKBNR',
    'd4e5',
    'capture',
  );
  await play('4k3/r7/8/8/8/8/8/R3K3', '4k3/R7/8/8/8/8/8/4K3', 'a1a7', 'edge');
  // Castling moves two pieces.
  await play('4k3/8/8/8/8/8/8/4K2R', '4k3/8/8/8/8/8/8/5RK1', 'e1g1', 'castle');
  // Promotions: straight, and capturing diagonally.
  await play('4k3/P7/8/8/8/8/8/4K3', 'Q3k3/8/8/8/8/8/8/4K3', 'a7a8q', 'promo');
  await play(
    '1r2k3/P7/8/8/8/8/8/4K3',
    '1Q2k3/8/8/8/8/8/8/4K3',
    'a7b8q',
    'xpromo',
  );
  expect(tester.binding.hasScheduledFrame, isFalse, reason: '$motion idle');
}

void main() {
  testWidgets('every flight and landing finishes', (tester) async {
    for (final flight in TesseraFlight.values) {
      for (final landing in TesseraLanding.values) {
        await playThrough(
          tester,
          TesseraMotion(flight: flight, landing: landing),
        );
      }
    }
  });

  testWidgets('every capture finishes', (tester) async {
    for (final capture in TesseraCapture.values) {
      await playThrough(tester, TesseraMotion(capture: capture));
    }
  });

  testWidgets('every promotion finishes', (tester) async {
    for (final promotion in TesseraPromotion.values) {
      await playThrough(tester, TesseraMotion(promotion: promotion));
    }
  });

  testWidgets('a turning piece never snaps its tilt', (tester) async {
    const sq = TesseraSquare.parse;
    for (final motion in const [
      TesseraMotion(flight: TesseraFlight.swing, landing: TesseraLanding.sway),
      TesseraMotion(flight: TesseraFlight.swing, landing: TesseraLanding.click),
      TesseraMotion(flight: TesseraFlight.drag, landing: TesseraLanding.sway),
      TesseraMotion(flight: TesseraFlight.drag, landing: TesseraLanding.squash),
      TesseraMotion(flight: TesseraFlight.sweep),
    ]) {
      final pieces = TesseraPieceSet.custom(
        id: 'turn-${motion.hashCode}',
        painter: paintPaperPiece,
        motion: motion,
      );
      final fen = ValueNotifier('4k3/8/8/8/8/8/8/R7');
      addTearDown(fen.dispose);
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: Align(
            alignment: Alignment.topLeft,
            child: SizedBox.square(
              dimension: 400,
              child: ValueListenableBuilder<String>(
                valueListenable: fen,
                builder:
                    (context, value, _) => TesseraBoard(
                      fen: value,
                      theme: TesseraTheme(
                        board: TesseraBoardTheme.kraft,
                        pieces: pieces,
                      ),
                    ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      // Follows the rook's tilt frame by frame, wherever it is headed.
      // The tilt last seen, carried across position changes: a snap at the
      // moment a flight is retargeted is the thing to catch.
      var before = 0.0;
      Future<void> watch(int frames, String what) async {
        final board = boardOf(tester);
        for (var i = 0; i < frames; i++) {
          await tester.pump(const Duration(milliseconds: 8));
          final now =
              board.debugTurnOf(sq('a1')!) + board.debugTurnOf(sq('e1')!);
          expect(
            (now - before).abs(),
            lessThan(0.065),
            reason:
                '${motion.flight}/${motion.landing} $what, frame $i: $before -> $now',
          );
          before = now;
        }
      }

      // Out to e1, through its landing.
      fen.value = '4k3/8/8/8/8/8/8/4R3';
      await tester.pump();
      await watch(120, 'out');
      // Out again, and sent back mid-flight.
      fen.value = '4k3/8/8/8/8/8/8/R7';
      await tester.pump();
      await watch(120, 'reset');
      fen.value = '4k3/8/8/8/8/8/8/4R3';
      await tester.pump();
      await watch(14, 'out again');
      fen.value = '4k3/8/8/8/8/8/8/R7';
      await tester.pump();
      await watch(120, 'retargeted');
    }
  });

  testWidgets('a swing into a promotion arrives upright', (tester) async {
    final pieces = TesseraPieceSet.custom(
      id: 'swing-promo',
      painter: paintPaperPiece,
      motion: const TesseraMotion(
        flight: TesseraFlight.swing,
        landing: TesseraLanding.sway,
        promotion: TesseraPromotion.rise,
      ),
    );
    final fen = ValueNotifier('1r2k3/P7/8/8/8/8/8/4K3');
    addTearDown(fen.dispose);
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Align(
          alignment: Alignment.topLeft,
          child: SizedBox.square(
            dimension: 400,
            child: ValueListenableBuilder<String>(
              valueListenable: fen,
              builder:
                  (context, value, _) => TesseraBoard(
                    fen: value,
                    theme: TesseraTheme(
                      board: TesseraBoardTheme.kraft,
                      pieces: pieces,
                    ),
                  ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    fen.value = '1Q2k3/8/8/8/8/8/8/4K3';
    await tester.pump();
    final board = boardOf(tester);
    final b8 = TesseraSquare.parse('b8')!;
    var before = board.debugTurnOf(b8);
    for (var i = 0; i < 100; i++) {
      await tester.pump(const Duration(milliseconds: 8));
      final now = board.debugTurnOf(b8);
      expect((now - before).abs(), lessThan(0.065), reason: 'frame $i');
      before = now;
    }
    expect(board.debugAnimating, isFalse);
  });

  testWidgets('a slow tempo still finishes', (tester) async {
    await playThrough(
      tester,
      const TesseraMotion(
        flight: TesseraFlight.heavy,
        landing: TesseraLanding.settle,
        capture: TesseraCapture.shatter,
        tempo: 1.6,
      ),
    );
  });
}
