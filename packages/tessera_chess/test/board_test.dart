import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tessera_chess/src/render/surface.dart';
import 'package:tessera_chess/tessera_chess.dart';

int sq(String name) => TesseraSquare.parse(name)!;

/// Center of [name] on a 400 px board with white at the bottom.
Offset at(String name) {
  final s = sq(name);
  return Offset(
    TesseraSquare.file(s) * 50 + 25,
    (7 - TesseraSquare.rank(s)) * 50 + 25,
  );
}

Widget host(Widget board) => Directionality(
  textDirection: TextDirection.ltr,
  child: Align(
    alignment: Alignment.topLeft,
    child: SizedBox.square(dimension: 400, child: board),
  ),
);

void main() {
  final dests = {
    sq('e2'): [sq('e3'), sq('e4')],
    sq('g1'): [sq('f3'), sq('h3')],
  };

  testWidgets('drag and drop plays a legal move', (tester) async {
    TesseraMove? played;
    await tester.pumpWidget(
      host(
        TesseraPlayableBoard(
          fen: TesseraPosition.initialFen,
          sideToMove: TesseraSide.white,
          dests: dests,
          onMove: (m) => played = m,
        ),
      ),
    );
    final g = await tester.startGesture(
      at('e2'),
      kind: PointerDeviceKind.mouse,
    );
    await g.moveTo(at('e3'));
    await g.moveTo(at('e4'));
    await g.up();
    await tester.pump();
    expect(played?.uci, 'e2e4');
  });

  testWidgets('click, click plays a move; illegal drops do nothing', (
    tester,
  ) async {
    final played = <String>[];
    await tester.pumpWidget(
      host(
        TesseraPlayableBoard(
          fen: TesseraPosition.initialFen,
          sideToMove: TesseraSide.white,
          dests: dests,
          onMove: (m) => played.add(m.uci),
        ),
      ),
    );
    await tester.tapAt(at('g1'), kind: PointerDeviceKind.mouse);
    await tester.pump();
    await tester.tapAt(at('f3'), kind: PointerDeviceKind.mouse);
    await tester.pump();
    expect(played, ['g1f3']);

    // e2 to e5 is not in dests: the piece springs back.
    final g = await tester.startGesture(
      at('e2'),
      kind: PointerDeviceKind.mouse,
    );
    await g.moveTo(at('e5'));
    await g.up();
    await tester.pumpAndSettle();
    expect(played, ['g1f3']);
    // Black pieces cannot be picked up on white's turn.
    await tester.tapAt(at('e7'), kind: PointerDeviceKind.mouse);
    await tester.tapAt(at('e5'), kind: PointerDeviceKind.mouse);
    await tester.pump();
    expect(played, ['g1f3']);
  });

  testWidgets('right-drag draws arrows, redrawing erases, right-click rings', (
    tester,
  ) async {
    var shapes = <TesseraShape>[];
    await tester.pumpWidget(
      host(
        TesseraPlayableBoard(
          fen: TesseraPosition.initialFen,
          onMove: (_) {},
          onShapesChanged: (s) => shapes = s,
        ),
      ),
    );
    Future<void> rightDrag(String from, String to) async {
      final g = await tester.startGesture(
        at(from),
        kind: PointerDeviceKind.mouse,
        buttons: kSecondaryMouseButton,
      );
      await g.moveTo(at(to));
      await g.up();
      await tester.pump();
    }

    await rightDrag('g1', 'f3');
    expect(shapes, [TesseraArrow(sq('g1'), sq('f3'))]);
    await rightDrag('d4', 'd4');
    expect(shapes, [TesseraArrow(sq('g1'), sq('f3')), TesseraRing(sq('d4'))]);
    await rightDrag('g1', 'f3');
    expect(shapes, [TesseraRing(sq('d4'))]);
  });

  testWidgets('a settled board schedules no frames', (tester) async {
    Set<TesseraBoardEvent>? events;
    final fen = ValueNotifier(
      'rnbqkbnr/pppp1ppp/8/4p3/3P4/8/PPP1PPPP/RNBQKBNR',
    );
    await tester.pumpWidget(
      host(
        ValueListenableBuilder<String>(
          valueListenable: fen,
          builder:
              (_, f, _) => TesseraBoard(fen: f, onEvent: (e) => events = e),
        ),
      ),
    );
    await tester.pump();
    expect(tester.binding.hasScheduledFrame, isFalse);

    // dxe5: an animated capture.
    fen.value = 'rnbqkbnr/pppp1ppp/8/4P3/8/8/PPP1PPPP/RNBQKBNR';
    await tester.pump();
    expect(events, {TesseraBoardEvent.move, TesseraBoardEvent.capture});
    await tester.pump(const Duration(milliseconds: 16));
    expect(tester.binding.hasScheduledFrame, isTrue, reason: 'animating');
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump(const Duration(milliseconds: 16));
    expect(tester.binding.hasScheduledFrame, isFalse, reason: 'settled');
  });

  // ------------------------------------------------- review regressions

  // A playable board's TesseraBoard is configuration, not a widget in the
  // tree, so look for the render object itself.
  RenderTesseraBoard boardOf(WidgetTester tester) =>
      tester.allRenderObjects.whereType<RenderTesseraBoard>().last;

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 60; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
  }

  testWidgets('a reply that moves the held piece ends the drag cleanly', (
    tester,
  ) async {
    final fen = ValueNotifier(TesseraPosition.initialFen);
    await tester.pumpWidget(
      host(
        ValueListenableBuilder<String>(
          valueListenable: fen,
          builder: (_, f, _) => TesseraPlayableBoard(fen: f, onMove: (_) {}),
        ),
      ),
    );
    final g = await tester.startGesture(
      at('g1'),
      kind: PointerDeviceKind.mouse,
    );
    await g.moveTo(at('g2'));
    await tester.pump();
    expect(boardOf(tester).dragSquare, sq('g1'));

    // Something else (a live update) moves the knight out from under it.
    fen.value = 'rnbqkbnr/pppppppp/8/8/8/5N2/PPPPPPPP/RNBQKB1R';
    await tester.pump();
    expect(boardOf(tester).dragSquare, isNull);

    await g.moveTo(at('e4'));
    await g.up();
    await settle(tester);
    expect(boardOf(tester).debugAnimating, isFalse);
    expect(tester.binding.hasScheduledFrame, isFalse);
  });

  testWidgets('a parent rebuild with a fresh dests map keeps the selection', (
    tester,
  ) async {
    final played = <String>[];
    final tick = ValueNotifier(0);
    await tester.pumpWidget(
      host(
        ValueListenableBuilder<int>(
          valueListenable: tick,
          // A live board rebuilds every clock tick and builds dests anew.
          builder:
              (_, _, _) => TesseraPlayableBoard(
                fen: TesseraPosition.initialFen,
                sideToMove: TesseraSide.white,
                dests: {
                  sq('g1'): [sq('f3'), sq('h3')],
                },
                onMove: (m) => played.add(m.uci),
              ),
        ),
      ),
    );
    await tester.tapAt(at('g1'), kind: PointerDeviceKind.mouse);
    await tester.pump();
    tick.value++;
    await tester.pump();
    await tester.tapAt(at('f3'), kind: PointerDeviceKind.mouse);
    await tester.pump();
    expect(played, ['g1f3']);
  });

  testWidgets('a reply elsewhere keeps the piece in hand', (tester) async {
    final fen = ValueNotifier(TesseraPosition.initialFen);
    final played = <String>[];
    await tester.pumpWidget(
      host(
        ValueListenableBuilder<String>(
          valueListenable: fen,
          builder:
              (_, f, _) => TesseraPlayableBoard(
                fen: f,
                onMove: (m) => played.add(m.uci),
              ),
        ),
      ),
    );
    final g = await tester.startGesture(
      at('g1'),
      kind: PointerDeviceKind.mouse,
    );
    await g.moveTo(at('g2'));
    await tester.pump();
    fen.value = 'rnbqkbnr/pppp1ppp/8/4p3/8/8/PPPPPPPP/RNBQKBNR';
    await tester.pump();
    expect(boardOf(tester).dragSquare, sq('g1'));
    await g.moveTo(at('f3'));
    await g.up();
    await tester.pump();
    expect(played, ['g1f3']);
  });

  testWidgets('a second finger neither steals nor ends a drag', (tester) async {
    final played = <String>[];
    await tester.pumpWidget(
      host(
        TesseraPlayableBoard(
          fen: TesseraPosition.initialFen,
          sideToMove: TesseraSide.white,
          dests: dests,
          onMove: (m) => played.add(m.uci),
        ),
      ),
    );
    // Real platforms give every finger its own device id (Android: the
    // pointer id, iOS: the UITouch, web: pointerId); flutter_test's
    // startGesture does not, so the fingers are built by hand.
    final first = TestPointer(1, PointerDeviceKind.touch, 1);
    final second = TestPointer(2, PointerDeviceKind.touch, 2);
    await tester.sendEventToBinding(first.down(at('e2')));
    await tester.sendEventToBinding(first.move(at('e3')));
    await tester.sendEventToBinding(second.down(at('g1')));
    await tester.sendEventToBinding(second.move(at('h3')));
    await tester.sendEventToBinding(second.up());
    await tester.pump();
    expect(played, isEmpty);
    expect(boardOf(tester).dragSquare, sq('e2'));
    await tester.sendEventToBinding(first.move(at('e4')));
    await tester.sendEventToBinding(first.up());
    await tester.pump();
    expect(played, ['e2e4']);
  });

  testWidgets('dropping the king on its rook castles and settles', (
    tester,
  ) async {
    const start = 'r3k2r/8/8/8/8/8/8/R3K2R';
    final fen = ValueNotifier(start);
    await tester.pumpWidget(
      host(
        ValueListenableBuilder<String>(
          valueListenable: fen,
          builder:
              (_, f, _) => TesseraPlayableBoard(
                fen: f,
                sideToMove: TesseraSide.white,
                // dartchess reports castling both as e1g1 and as e1h1.
                dests: {
                  sq('e1'): [sq('g1'), sq('h1'), sq('c1'), sq('a1')],
                },
                onMove:
                    (m) =>
                        fen.value =
                            TesseraPosition.fromFen(
                              f,
                            ).play(m.from, m.to).boardFen,
              ),
        ),
      ),
    );
    final g = await tester.startGesture(
      at('e1'),
      kind: PointerDeviceKind.mouse,
    );
    await g.moveTo(at('g1'));
    await g.moveTo(at('h1'));
    await g.up();
    await tester.pump();
    expect(fen.value, 'r3k2r/8/8/8/8/8/8/R4RK1');
    await settle(tester);
    expect(boardOf(tester).debugAnimating, isFalse);
  });

  testWidgets('a drop the app never plays springs home and stops', (
    tester,
  ) async {
    await tester.pumpWidget(
      host(
        TesseraPlayableBoard(
          fen: TesseraPosition.initialFen,
          sideToMove: TesseraSide.white,
          dests: dests,
          onMove: (_) {}, // rejected: the position never changes
        ),
      ),
    );
    final g = await tester.startGesture(
      at('e2'),
      kind: PointerDeviceKind.mouse,
    );
    await g.moveTo(at('e3'));
    await g.moveTo(at('e4'));
    await g.up();
    await tester.pump();
    expect(boardOf(tester).debugAnimating, isTrue, reason: 'held at release');
    await settle(tester);
    expect(boardOf(tester).debugAnimating, isFalse);
    expect(tester.binding.hasScheduledFrame, isFalse);
  });

  testWidgets('holding a piece still stops drawing frames', (tester) async {
    await tester.pumpWidget(
      host(
        TesseraPlayableBoard(fen: TesseraPosition.initialFen, onMove: (_) {}),
      ),
    );
    final g = await tester.startGesture(
      at('b1'),
      kind: PointerDeviceKind.mouse,
    );
    await g.moveTo(at('b2'));
    await g.moveTo(at('c3'));
    await settle(tester);
    expect(boardOf(tester).dragSquare, sq('b1'));
    expect(boardOf(tester).debugAnimating, isFalse);
    expect(tester.binding.hasScheduledFrame, isFalse);
    await g.up();
  });

  testWidgets('dragging a piece on a touch screen does not scroll the list', (
    tester,
  ) async {
    final played = <String>[];
    final controller = ScrollController();
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: ListView(
          controller: controller,
          children: [
            SizedBox.square(
              dimension: 400,
              child: TesseraPlayableBoard(
                fen: TesseraPosition.initialFen,
                sideToMove: TesseraSide.white,
                dests: dests,
                onMove: (m) => played.add(m.uci),
              ),
            ),
            const SizedBox(height: 2000),
          ],
        ),
      ),
    );
    // Pick up e2 and pull it up two squares: the board, not the list, moves.
    final g = await tester.startGesture(at('e2'));
    await g.moveTo(at('e3'));
    await g.moveTo(at('e4'));
    await g.up();
    await tester.pumpAndSettle();
    expect(controller.offset, 0);
    expect(played, ['e2e4']);

    // A drag that starts on an empty square still scrolls.
    await tester.drag(find.byType(TesseraPlayableBoard), const Offset(0, -150));
    await tester.pumpAndSettle();
    expect(controller.offset, greaterThan(0));
  });

  testWidgets('a zero-sized board paints nothing and breaks nothing', (
    tester,
  ) async {
    await tester.pumpWidget(
      const Directionality(
        textDirection: TextDirection.ltr,
        child: Row(
          children: [
            SizedBox.shrink(
              child: TesseraBoard(
                fen: TesseraPosition.initialFen,
                effects: TesseraEffects.full,
                borderRadius: 6,
              ),
            ),
            SizedBox.square(
              dimension: 200,
              child: TesseraBoard(fen: TesseraPosition.initialFen),
            ),
          ],
        ),
      ),
    );
    await tester.pump();
    expect(tester.takeException(), isNull);
    final boards = tester.renderObjectList<RenderTesseraBoard>(
      find.byType(TesseraBoard),
    );
    expect(boards.every((b) => !b.debugEffectsFailed), isTrue);
  });

  testWidgets('a board reports a square intrinsic size', (tester) async {
    await tester.pumpWidget(
      const Directionality(
        textDirection: TextDirection.ltr,
        child: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 240,
            child: IntrinsicHeight(
              child: TesseraBoard(fen: TesseraPosition.initialFen),
            ),
          ),
        ),
      ),
    );
    expect(tester.getSize(find.byType(TesseraBoard)), const Size(240, 240));
  });

  testWidgets('an equal position parsed again replays nothing', (tester) async {
    var events = 0;
    const fen = 'rnbqkbnr/pppp1ppp/8/4p3/4P3/8/PPPP1PPP/RNBQKBNR w KQkq - 0 2';
    final value = ValueNotifier(fen);
    await tester.pumpWidget(
      host(
        ValueListenableBuilder<String>(
          valueListenable: value,
          builder: (_, f, _) => TesseraBoard(fen: f, onEvent: (_) => events++),
        ),
      ),
    );
    await tester.pump();
    // Push the position out of the intern cache, then send it again as a
    // different string (new clocks) that parses to an equal, new object.
    for (var w = 0; w < 64; w++) {
      for (var b = 0; b < 64; b += 7) {
        if (w == b) continue;
        TesseraPosition.tryParse(_kings(w, b));
      }
    }
    value.value = fen.replaceFirst('0 2', '3 9');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    expect(events, 0);
    expect(boardOf(tester).debugAnimating, isFalse);
  });

  // --------------------------------------- second review round regressions

  testWidgets('flipping the board mid-drag keeps the piece in hand', (
    tester,
  ) async {
    final side = ValueNotifier(TesseraSide.white);
    final played = <String>[];
    await tester.pumpWidget(
      host(
        ValueListenableBuilder<TesseraSide>(
          valueListenable: side,
          builder:
              (_, s, _) => TesseraPlayableBoard(
                fen: TesseraPosition.initialFen,
                orientation: s,
                onMove: (m) => played.add(m.uci),
              ),
        ),
      ),
    );
    final g = await tester.startGesture(
      at('e2'),
      kind: PointerDeviceKind.mouse,
    );
    await g.moveTo(at('e3'));
    await tester.pump();
    side.value = TesseraSide.black;
    await tester.pump();
    // The render object and the widget agree: the pawn is still in hand.
    expect(boardOf(tester).dragSquare, sq('e2'));
    // Dropped where e4 sits on the flipped board.
    const flippedE4 = Offset(3 * 50 + 25, 3 * 50 + 25);
    await g.moveTo(flippedE4);
    await g.up();
    await tester.pump();
    expect(played, ['e2e4']);
  });

  testWidgets('a touch scroll that starts on a destination plays nothing', (
    tester,
  ) async {
    final played = <String>[];
    final controller = ScrollController();
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: ListView(
          controller: controller,
          children: [
            SizedBox.square(
              dimension: 400,
              child: TesseraPlayableBoard(
                fen: TesseraPosition.initialFen,
                sideToMove: TesseraSide.white,
                dests: dests,
                onMove: (m) => played.add(m.uci),
              ),
            ),
            const SizedBox(height: 2000),
          ],
        ),
      ),
    );
    await tester.tapAt(at('g1'));
    await tester.pump();
    // Swipe up starting on f3, a legal destination of the selected knight.
    final g = await tester.startGesture(at('f3'));
    await g.moveBy(const Offset(0, -40));
    await g.moveBy(const Offset(0, -80));
    await g.up();
    await tester.pumpAndSettle();
    expect(played, isEmpty);
    expect(controller.offset, greaterThan(0));

    // The scroll left the knight selected; a plain tap on the destination
    // plays the move.
    controller.jumpTo(0);
    await tester.pump();
    await tester.tapAt(at('f3'));
    await tester.pump();
    expect(played, ['g1f3']);
  });

  testWidgets('a slightly wobbly tap on the selected piece puts it down', (
    tester,
  ) async {
    await tester.pumpWidget(
      host(
        TesseraPlayableBoard(fen: TesseraPosition.initialFen, onMove: (_) {}),
      ),
    );
    await tester.tapAt(at('b1'));
    await tester.pump();
    expect(boardOf(tester).dragSquare, isNull);
    // Second tap wobbles 6 px: a tap on a finger, not a drag.
    final g = await tester.startGesture(at('b1'));
    await g.moveBy(const Offset(4, 4));
    await g.up();
    await settle(tester);
    expect(boardOf(tester).dragSquare, isNull);
    expect(boardOf(tester).debugAnimating, isFalse);
  });

  testWidgets('an arrow released off the board draws nothing', (tester) async {
    var shapes = <TesseraShape>[];
    await tester.pumpWidget(
      host(
        TesseraPlayableBoard(
          fen: TesseraPosition.initialFen,
          onMove: (_) {},
          onShapesChanged: (s) => shapes = s,
        ),
      ),
    );
    final g = await tester.startGesture(
      at('g1'),
      kind: PointerDeviceKind.mouse,
      buttons: kSecondaryMouseButton,
    );
    await g.moveTo(at('f3'));
    await g.moveTo(const Offset(460, 200)); // right of the 400 px board
    await g.up();
    await tester.pump();
    expect(shapes, isEmpty);
    expect(boardOf(tester).previewShape, isNull);
  });

  testWidgets('events are not saved up for a listener that arrives later', (
    tester,
  ) async {
    var events = 0;
    final fen = ValueNotifier(TesseraPosition.initialFen);
    final listening = ValueNotifier(false);
    await tester.pumpWidget(
      host(
        ValueListenableBuilder<bool>(
          valueListenable: listening,
          builder:
              (_, l, _) => ValueListenableBuilder<String>(
                valueListenable: fen,
                builder:
                    (_, f, _) => TesseraBoard(
                      fen: f,
                      onEvent: l ? (_) => events++ : null,
                    ),
              ),
        ),
      ),
    );
    await tester.pump();
    fen.value = 'rnbqkbnr/pppppppp/8/8/4P3/8/PPPP1PPP/RNBQKBNR';
    await tester.pump();
    await settle(tester);
    listening.value = true;
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    expect(events, 0);
  });

  testWidgets('the flat theme is baked like the others', (tester) async {
    await tester.runAsync(() async {
      final image = SurfaceCache.lookup(TesseraBoardTheme.tideFlat, 400, 8);
      expect(image, isNotNull);
      expect(image!.width, greaterThanOrEqualTo(400));
    });
  });
}

/// A board field with only a white king on [w] and a black king on [b].
String _kings(int w, int b) {
  final squares = List.filled(64, '1');
  squares[w] = 'K';
  squares[b] = 'k';
  final ranks = <String>[];
  for (var r = 7; r >= 0; r--) {
    ranks.add(squares.sublist(r * 8, r * 8 + 8).join());
  }
  return ranks.join('/');
}
