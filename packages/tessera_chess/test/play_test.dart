import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tessera_chess/tessera_chess.dart';

int sq(String name) => TesseraSquare.parse(name)!;

/// Center of [name] on a 400 px board at the top left, white at the bottom
/// unless [black].
Offset at(String name, {bool black = false}) {
  final s = sq(name);
  final col = black ? 7 - TesseraSquare.file(s) : TesseraSquare.file(s);
  final row = black ? TesseraSquare.rank(s) : 7 - TesseraSquare.rank(s);
  return Offset(col * 50 + 25, row * 50 + 25);
}

/// A board in the top-left 400 px of the screen, with an optional widget
/// below it. Like an app: a tap-region surface (WidgetsApp provides one) over
/// an opaque page, so a press off the board lands somewhere.
Widget host(Widget board, {Widget? below}) => Directionality(
  textDirection: TextDirection.ltr,
  child: TapRegionSurface(
    child: ColoredBox(
      color: const Color(0xFF101010),
      child: Align(
        alignment: Alignment.topLeft,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox.square(dimension: 400, child: board),
            if (below != null) SizedBox(width: 400, height: 40, child: below),
          ],
        ),
      ),
    ),
  ),
);

/// [host] inside a WidgetsApp, for its Tab traversal and default shortcuts.
Widget appHost(Widget board, {Widget? below}) => WidgetsApp(
  color: const Color(0xFF101010),
  builder: (context, _) => host(board, below: below),
);

RenderTesseraBoard boardOf(WidgetTester tester) =>
    tester.allRenderObjects.whereType<RenderTesseraBoard>().last;

List<String> ucis(List<TesseraMove> l) => [for (final m in l) m.uci];

String? focusedLabel() => FocusManager.instance.primaryFocus?.debugLabel;

/// White pawn on e7, about to promote.
const promotingFen = 'k7/4P3/8/8/8/8/8/K7 w - - 0 1';

void main() {
  final promoDests = {
    sq('e7'): [sq('e8')],
  };

  Widget promoBoard(
    List<TesseraMove> played, {
    String fen = promotingFen,
    Map<int, List<int>>? dests,
    bool autoQueen = false,
    Widget? below,
  }) => appHost(
    TesseraPlayableBoard(
      fen: fen,
      sideToMove: TesseraSide.white,
      dests: dests ?? promoDests,
      autoQueen: autoQueen,
      onMove: played.add,
    ),
    below: below ?? const _Start(),
  );

  /// Tabs onto the board, as a keyboard user would: the picker's keys only
  /// reach a board that has keyboard focus.
  Future<void> focusBoard(WidgetTester tester) async {
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    expect(focusedLabel(), 'TesseraPlayableBoard');
  }

  Future<void> clickAt(WidgetTester tester, Offset point) async {
    await tester.tapAt(point, kind: PointerDeviceKind.mouse);
    await tester.pump();
  }

  Future<void> openPicker(WidgetTester tester) async {
    await clickAt(tester, at('e7'));
    await clickAt(tester, at('e8'));
    expect(boardOf(tester).promotion, (from: sq('e7'), to: sq('e8')));
  }

  /// Lets every flight and spring finish.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 40; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  group('promotion picker', () {
    testWidgets('a click on a cell promotes to that piece', (tester) async {
      final played = <TesseraMove>[];
      await tester.pumpWidget(promoBoard(played));
      await openPicker(tester);
      // The choice is asked before anything is played.
      expect(played, isEmpty);

      // Queen on e8, knight e7, rook e6, bishop e5.
      await clickAt(tester, at('e6'));
      expect(played.map((m) => m.uci), ['e7e8r']);
      expect(boardOf(tester).promotion, isNull);
    });

    testWidgets('a drag onto the last rank asks too', (tester) async {
      final played = <TesseraMove>[];
      await tester.pumpWidget(promoBoard(played));
      final g = await tester.startGesture(
        at('e7'),
        kind: PointerDeviceKind.mouse,
      );
      await g.moveTo(at('e8'));
      await g.up();
      await tester.pump();
      expect(played, isEmpty);
      expect(boardOf(tester).promotion, isNotNull);

      await clickAt(tester, at('e8'));
      expect(played.map((m) => m.uci), ['e7e8q']);
    });

    testWidgets('a finger chooses where it lifts, not where it lands', (
      tester,
    ) async {
      final played = <TesseraMove>[];
      await tester.pumpWidget(promoBoard(played));
      await tester.tapAt(at('e7'));
      await tester.pump();
      await tester.tapAt(at('e8'));
      await tester.pump();
      expect(boardOf(tester).promotion, isNotNull);

      final g = await tester.startGesture(at('e8'));
      expect(boardOf(tester).promotionHover, 0);
      await g.moveTo(at('e7'));
      expect(boardOf(tester).promotionHover, 1);
      await g.up();
      await tester.pump();
      expect(played.map((m) => m.uci), ['e7e8n']);
    });

    testWidgets('each letter key chooses its piece', (tester) async {
      final played = <TesseraMove>[];
      await tester.pumpWidget(promoBoard(played));
      await focusBoard(tester);
      for (final key in [
        LogicalKeyboardKey.keyQ,
        LogicalKeyboardKey.keyN,
        LogicalKeyboardKey.keyR,
        LogicalKeyboardKey.keyB,
      ]) {
        // The app never plays the move, so the same position asks again.
        await settle(tester);
        await openPicker(tester);
        await tester.sendKeyEvent(key);
        await tester.pump();
      }
      expect(played.map((m) => m.uci), ['e7e8q', 'e7e8n', 'e7e8r', 'e7e8b']);
    });

    testWidgets('Up and Down walk away from the edge the strip stands on', (
      tester,
    ) async {
      final played = <TesseraMove>[];
      await tester.pumpWidget(promoBoard(played));
      await focusBoard(tester);
      await openPicker(tester);
      // White on e8 hangs from the top: Down walks into the board.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown); // queen
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown); // knight
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown); // rook
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp); // knight
      expect(boardOf(tester).promotionHover, 1);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      expect(played.map((m) => m.uci), ['e7e8n']);

      // Black on d1 rises from the bottom: Up walks into the board.
      final black = <TesseraMove>[];
      await tester.pumpWidget(
        appHost(
          TesseraPlayableBoard(
            fen: '7k/8/8/8/8/8/3p4/K7 b - - 0 1',
            sideToMove: TesseraSide.black,
            dests: {
              sq('d2'): [sq('d1')],
            },
            onMove: black.add,
          ),
          below: const _Start(),
        ),
      );
      expect(focusedLabel(), 'TesseraPlayableBoard');
      await clickAt(tester, at('d2'));
      await clickAt(tester, at('d1'));
      expect(boardOf(tester).promotion, isNotNull);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp); // queen
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp); // knight
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp); // rook
      expect(boardOf(tester).promotionHover, 2);
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pump();
      expect(black.map((m) => m.uci), ['d2d1r']);
    });

    testWidgets('the open picker keeps navigation keys from the app', (
      tester,
    ) async {
      final played = <TesseraMove>[];
      await tester.pumpWidget(promoBoard(played));
      await focusBoard(tester);
      await openPicker(tester);
      for (final key in [
        LogicalKeyboardKey.arrowLeft,
        LogicalKeyboardKey.arrowRight,
        LogicalKeyboardKey.home,
        LogicalKeyboardKey.end,
        LogicalKeyboardKey.pageUp,
        LogicalKeyboardKey.pageDown,
      ]) {
        expect(await tester.sendKeyEvent(key), isTrue, reason: '$key');
      }
      // Anything else is left alone.
      expect(await tester.sendKeyEvent(LogicalKeyboardKey.keyA), isFalse);
      expect(boardOf(tester).promotion, isNotNull);
      expect(played, isEmpty);
    });

    testWidgets('the mouse leaving the strip keeps a choice made with keys', (
      tester,
    ) async {
      final played = <TesseraMove>[];
      await tester.pumpWidget(promoBoard(played));
      await focusBoard(tester);
      await openPicker(tester);
      // The clicks above already added the mouse: just move it.
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.moveTo(at('e7'));
      await tester.pump();
      expect(boardOf(tester).promotionHover, 1);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      expect(boardOf(tester).promotionHover, 3);
      await mouse.moveTo(at('b4'));
      await tester.pump();
      expect(boardOf(tester).promotionHover, 3);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      expect(played.map((m) => m.uci), ['e7e8b']);
    });

    testWidgets('Escape sends the pawn home and plays nothing', (tester) async {
      final played = <TesseraMove>[];
      await tester.pumpWidget(promoBoard(played));
      await focusBoard(tester);
      await openPicker(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      expect(boardOf(tester).promotion, isNull);
      await settle(tester);
      expect(played, isEmpty);
      expect(boardOf(tester).debugAnimating, isFalse);
    });

    testWidgets('a press off the board or off the strip cancels', (
      tester,
    ) async {
      final played = <TesseraMove>[];
      await tester.pumpWidget(promoBoard(played));
      await openPicker(tester);

      // Off the board entirely.
      await clickAt(tester, const Offset(600, 200));
      expect(boardOf(tester).promotion, isNull);

      // On the board but not on the strip.
      await openPicker(tester);
      await clickAt(tester, at('a4'));
      expect(boardOf(tester).promotion, isNull);
      expect(played, isEmpty);
    });

    testWidgets('a rebuild that changes nothing it asked about keeps it open', (
      tester,
    ) async {
      final played = <TesseraMove>[];
      final fen = ValueNotifier(promotingFen);
      final tick = ValueNotifier(0);
      addTearDown(fen.dispose);
      addTearDown(tick.dispose);
      // A live board: the parent rebuilds every clock tick and builds a
      // fresh dests map each time.
      await tester.pumpWidget(
        ListenableBuilder(
          listenable: Listenable.merge([fen, tick]),
          builder:
              (context, _) => promoBoard(
                played,
                fen: fen.value,
                dests: {
                  sq('e7'): [sq('e8')],
                },
              ),
        ),
      );
      await openPicker(tester);
      tick.value++;
      await tester.pump();
      expect(boardOf(tester).promotion, isNotNull);

      // Another position with the same pawn and move: still the question.
      fen.value = 'k7/4P3/8/8/8/8/1K6/8 w - - 0 1';
      await tester.pump();
      expect(boardOf(tester).promotion, isNotNull);
      await clickAt(tester, at('e6'));
      expect(played.map((m) => m.uci), ['e7e8r']);
    });

    testWidgets('a position without the pawn or its move closes it', (
      tester,
    ) async {
      final played = <TesseraMove>[];
      await tester.pumpWidget(promoBoard(played));
      await openPicker(tester);
      // The app took the move back: the pawn is gone from e7.
      await tester.pumpWidget(
        promoBoard(played, fen: 'k7/8/4P3/8/8/8/8/K7 w - - 0 1'),
      );
      expect(boardOf(tester).promotion, isNull);
      await settle(tester);

      // The pawn is there but e8 is no longer allowed.
      await tester.pumpWidget(promoBoard(played));
      await openPicker(tester);
      await tester.pumpWidget(promoBoard(played, dests: const {}));
      expect(boardOf(tester).promotion, isNull);
      expect(played, isEmpty);
    });

    testWidgets('autoQueen plays the queen without asking', (tester) async {
      final played = <TesseraMove>[];
      await tester.pumpWidget(promoBoard(played, autoQueen: true));
      await clickAt(tester, at('e7'));
      await clickAt(tester, at('e8'));
      expect(played.map((m) => m.uci), ['e7e8q']);
      expect(boardOf(tester).promotion, isNull);
    });

    testWidgets('a mouse picker never moves focus', (tester) async {
      final played = <TesseraMove>[];
      final app = FocusNode(debugLabel: 'app');
      addTearDown(app.dispose);
      await tester.pumpWidget(
        promoBoard(
          played,
          below: Focus(focusNode: app, child: const SizedBox.expand()),
        ),
      );
      app.requestFocus();
      await tester.pump();

      await openPicker(tester);
      expect(focusedLabel(), 'app');
      // The app's keys stay the app's: R chooses nothing here.
      await tester.sendKeyEvent(LogicalKeyboardKey.keyR);
      await tester.pump();
      expect(played, isEmpty);
      expect(boardOf(tester).promotion, isNotNull);
      await clickAt(tester, at('e6'));
      expect(played.map((m) => m.uci), ['e7e8r']);
      expect(focusedLabel(), 'app');
    });

    testWidgets('the keyboard alone can promote', (tester) async {
      final played = <TesseraMove>[];
      await tester.pumpWidget(promoBoard(played));
      await focusBoard(tester);
      // The cursor starts on e2; walk it up to the pawn.
      expect(boardOf(tester).keyboardCursor, sq('e2'));
      for (var i = 0; i < 5; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      }
      await tester.pump();
      expect(boardOf(tester).keyboardCursor, sq('e7'));
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      expect(boardOf(tester).promotion, (from: sq('e7'), to: sq('e8')));
      await tester.sendKeyEvent(LogicalKeyboardKey.keyN);
      await tester.pump();
      expect(played.map((m) => m.uci), ['e7e8n']);
    });

    testWidgets('a field being typed in keeps its focus', (tester) async {
      final played = <TesseraMove>[];
      final field = FocusNode();
      final controller = TextEditingController();
      addTearDown(field.dispose);
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        promoBoard(
          played,
          below: EditableText(
            controller: controller,
            focusNode: field,
            style: const TextStyle(fontSize: 14),
            cursorColor: const Color(0xFF000000),
            backgroundCursorColor: const Color(0xFF888888),
            // Like a chat box: a press elsewhere does not end the typing.
            // (By default a field gives up focus on any mouse press outside
            // it, before the board could take anything.)
            onTapOutside: (_) {},
          ),
        ),
      );
      Future<void> touchPromote() async {
        await tester.tapAt(at('e7'));
        await tester.pump();
        await tester.tapAt(at('e8'));
        await tester.pump();
        expect(boardOf(tester).promotion, isNotNull);
      }

      // With nothing focused, a touch still leaves focus alone: on a phone,
      // focusing the board would hide the soft keyboard.
      await touchPromote();
      expect(focusedLabel(), isNot('TesseraPlayableBoard'));
      await tester.tapAt(at('a4'));
      await tester.pump();
      expect(boardOf(tester).promotion, isNull);

      // A mouse opening the picker does not take a text field's focus.
      field.requestFocus();
      await tester.pump();
      await openPicker(tester);
      expect(field.hasFocus, isTrue);
      await clickAt(tester, at('a4'));
      await touchPromote();
      expect(field.hasFocus, isTrue);
    });

    testWidgets('a strip in a rounded corner stays inside the board', (
      tester,
    ) async {
      final key = GlobalKey();
      await tester.pumpWidget(
        host(
          RepaintBoundary(
            key: key,
            child: TesseraPlayableBoard(
              fen: '7k/P7/8/8/8/8/8/K7 w - - 0 1',
              sideToMove: TesseraSide.white,
              dests: {
                sq('a7'): [sq('a8')],
              },
              borderRadius: 20,
              coordinates: false,
              onMove: (_) {},
            ),
          ),
        ),
      );

      Future<int> alphaAt(int x, int y) async {
        late int alpha;
        await tester.runAsync(() async {
          final boundary =
              key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
          final image = await boundary.toImage();
          final data = await image.toByteData(
            format: ui.ImageByteFormat.rawRgba,
          );
          alpha = data!.getUint8((y * image.width + x) * 4 + 3);
          image.dispose();
        });
        return alpha;
      }

      // (3, 3) lies outside a 20 px corner radius.
      expect(await alphaAt(3, 3), 0);
      await clickAt(tester, at('a7'));
      await clickAt(tester, at('a8'));
      expect(boardOf(tester).promotion, isNotNull);
      expect(await alphaAt(3, 3), 0);
      // The strip itself is painted: the middle of a8 is opaque.
      expect(await alphaAt(25, 25), 255);
    });
  });

  testWidgets('the strip has no seams between its cells', (tester) async {
    // 437 px: squares of 54.625 px, so cell edges fall between pixels.
    final key = GlobalKey();
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: TapRegionSurface(
          child: Align(
            alignment: Alignment.topLeft,
            child: RepaintBoundary(
              key: key,
              child: SizedBox.square(
                dimension: 437,
                child: TesseraPlayableBoard(
                  fen: '7k/P7/8/8/8/8/8/K7 w - - 0 1',
                  sideToMove: TesseraSide.white,
                  dests: {
                    sq('a7'): [sq('a8')],
                  },
                  theme: TesseraTheme.tide.copyWith(
                    board: TesseraBoardTheme.tideFlat,
                  ),
                  coordinates: false,
                  effects: TesseraEffects.none,
                  onMove: (_) {},
                ),
              ),
            ),
          ),
        ),
      ),
    );
    const step = 437 / 8;
    await tester.tapAt(
      const Offset(step / 2, step * 1.5),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();
    await tester.tapAt(
      const Offset(step / 2, step / 2),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();
    expect(boardOf(tester).promotion, isNotNull);

    late List<List<int>> column;
    await tester.runAsync(() async {
      final boundary =
          key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final image = await boundary.toImage();
      final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      List<int> at(int x, int y) {
        final i = (y * image.width + x) * 4;
        return [data!.getUint8(i), data.getUint8(i + 1), data.getUint8(i + 2)];
      }

      // Down the a-file strip, left of the pieces: inside a cell and across
      // each boundary between cells.
      column = [
        for (final y in [30, 54, 109, 163]) at(4, y),
      ];
      image.dispose();
    });
    // Every probe is the light square colour (tideFlat 0xFFDCE4E2).
    const inside = [0xDC, 0xE4, 0xE2];
    for (final pixel in column) {
      for (var c = 0; c < 3; c++) {
        expect((pixel[c] - inside[c]).abs(), lessThan(6), reason: '$column');
      }
    }
  });

  group('keyboard', () {
    final dests = {
      sq('e2'): [sq('e3'), sq('e4')],
      sq('g1'): [sq('f3'), sq('h3')],
    };

    Widget openingBoard(
      List<TesseraMove> played, {
      TesseraSide orientation = TesseraSide.white,
      bool keyboard = true,
    }) => appHost(
      TesseraPlayableBoard(
        fen: TesseraPosition.initialFen,
        sideToMove: TesseraSide.white,
        orientation: orientation,
        dests: dests,
        keyboard: keyboard,
        onMove: played.add,
      ),
      below: const _Start(),
    );

    Future<void> tab(WidgetTester tester) async {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
    }

    testWidgets('Tab shows the cursor; Enter selects, then plays', (
      tester,
    ) async {
      final played = <TesseraMove>[];
      await tester.pumpWidget(openingBoard(played));
      await tab(tester);
      expect(focusedLabel(), 'TesseraPlayableBoard');
      // The cursor starts on the king's pawn of the side to move.
      expect(boardOf(tester).keyboardCursor, sq('e2'));

      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      expect(boardOf(tester).selection.$1, sq('e2'));
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pump();
      expect(boardOf(tester).keyboardCursor, sq('e4'));
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pump();
      expect(played.map((m) => m.uci), ['e2e4']);
    });

    testWidgets('arrows follow the screen when black is at the bottom', (
      tester,
    ) async {
      final played = <TesseraMove>[];
      await tester.pumpWidget(
        openingBoard(played, orientation: TesseraSide.black),
      );
      await tab(tester);
      expect(boardOf(tester).keyboardCursor, sq('e2'));
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
      // Up the screen is toward rank 1, right is toward the a-file.
      expect(boardOf(tester).keyboardCursor, sq('d1'));

      // The cursor stops at the edge.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pump();
      expect(boardOf(tester).keyboardCursor, sq('d1'));
    });

    testWidgets('modified keys are left to the app', (tester) async {
      final played = <TesseraMove>[];
      await tester.pumpWidget(openingBoard(played));
      await tab(tester);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      final result = await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pump();
      expect(result, isFalse, reason: 'Shift+Up must not be handled');
      expect(boardOf(tester).keyboardCursor, sq('e2'));
    });

    testWidgets('a click never takes the app\'s arrow keys', (tester) async {
      final played = <TesseraMove>[];
      var back = 0;
      await tester.pumpWidget(
        WidgetsApp(
          color: const Color(0xFF101010),
          builder:
              (context, _) => Shortcuts(
                shortcuts: const {
                  SingleActivator(LogicalKeyboardKey.arrowLeft): _BackIntent(),
                },
                child: Actions(
                  actions: {
                    _BackIntent: CallbackAction<_BackIntent>(
                      onInvoke: (_) => back++,
                    ),
                  },
                  child: host(
                    TesseraPlayableBoard(
                      fen: TesseraPosition.initialFen,
                      sideToMove: TesseraSide.white,
                      dests: dests,
                      onMove: played.add,
                    ),
                    below: const _Start(),
                  ),
                ),
              ),
        ),
      );
      // Select a piece, put it down, select another, play a move.
      await clickAt(tester, at('e2'));
      await clickAt(tester, at('e2'));
      await clickAt(tester, at('g1'));
      await clickAt(tester, at('f3'));
      expect(played.map((m) => m.uci), ['g1f3']);
      expect(focusedLabel(), 'start');
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      expect(back, 1);
    });

    testWidgets('Escape puts the selection down; a click hides the cursor', (
      tester,
    ) async {
      final played = <TesseraMove>[];
      await tester.pumpWidget(openingBoard(played));
      await tab(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      expect(boardOf(tester).selection.$1, sq('e2'));
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      expect(boardOf(tester).selection.$1, isNull);

      await clickAt(tester, at('d5'));
      expect(boardOf(tester).keyboardCursor, isNull);
    });

    testWidgets('Enter on a hidden cursor shows it before acting', (
      tester,
    ) async {
      final played = <TesseraMove>[];
      await tester.pumpWidget(openingBoard(played));
      await tab(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pump();
      expect(boardOf(tester).keyboardCursor, sq('e4'));
      // The mouse selects e2 and hides the cursor, which stood on e4.
      await clickAt(tester, at('e2'));
      expect(boardOf(tester).keyboardCursor, isNull);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      // Nothing is played or put down on a square the user could not see;
      // the cursor comes back on the selected piece.
      expect(played, isEmpty);
      expect(boardOf(tester).selection.$1, sq('e2'));
      expect(boardOf(tester).keyboardCursor, sq('e2'));
    });

    testWidgets('a window coming back after a click shows no cursor', (
      tester,
    ) async {
      // The variant set the platform after the focus manager was built, so
      // its desktop lifecycle handling has to be switched on here.
      tester.binding.focusManager
          .listenToApplicationLifecycleChangesIfSupported();
      final played = <TesseraMove>[];
      await tester.pumpWidget(openingBoard(played));
      await tab(tester);
      await clickAt(tester, at('d5'));
      expect(boardOf(tester).keyboardCursor, isNull);
      // Desktop focus is parked while the app is inactive and restored after.
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pump();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      // Focus comes back in a microtask after this frame: build once more.
      await tester.pump();
      await tester.pump();
      expect(focusedLabel(), 'TesseraPlayableBoard');
      expect(boardOf(tester).keyboardCursor, isNull);
    }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

    testWidgets('keyboard: false keeps the board out of focus', (tester) async {
      final played = <TesseraMove>[];
      await tester.pumpWidget(openingBoard(played, keyboard: false));
      await tab(tester);
      expect(focusedLabel(), isNot('TesseraPlayableBoard'));
      expect(boardOf(tester).keyboardCursor, isNull);
    });
  });

  group('premoves', () {
    // 1. e4 played; black to move, the user plays white.
    const afterE4 =
        'rnbqkbnr/pppppppp/8/8/4P3/8/PPPP1PPP/RNBQKBNR b KQkq - 0 1';

    Widget premoveBoard(
      List<TesseraMove> played,
      List<List<TesseraMove>> queued, {
      List<TesseraMove> premoves = const [],
      String fen = afterE4,
      bool enabled = true,
    }) => appHost(
      TesseraPlayableBoard(
        fen: fen,
        sideToMove: TesseraSide.black,
        dests: const {},
        premoves: premoves,
        onPremovesChanged: enabled ? queued.add : null,
        onMove: played.add,
      ),
      below: const _Start(),
    );

    testWidgets('a drag in the opponent\'s turn queues, never plays', (
      tester,
    ) async {
      final played = <TesseraMove>[];
      final queued = <List<TesseraMove>>[];
      await tester.pumpWidget(premoveBoard(played, queued));
      final g = await tester.startGesture(
        at('g1'),
        kind: PointerDeviceKind.mouse,
      );
      await g.moveTo(at('g2'));
      await g.moveTo(at('f3'));
      await g.up();
      await tester.pump();
      expect(played, isEmpty);
      expect(queued.map(ucis), [
        ['g1f3'],
      ]);
      // The knight goes home at once instead of waiting on f3 for a move.
      await settle(tester);
      expect(boardOf(tester).debugAnimating, isFalse);

      // Through the d2 pawn: the reply may take it, so the queen may aim
      // past it. Whether d1-d3 is legal then is the app's call.
      await clickAt(tester, at('d1'));
      expect(boardOf(tester).selection.$2, contains(sq('d3')));
      await clickAt(tester, at('d3'));
      expect(ucis(queued.last), ['d1d3']);
      expect(played, isEmpty);
    });

    testWidgets('premoves chain: a piece moves on from where it will be', (
      tester,
    ) async {
      final played = <TesseraMove>[];
      final queued = <List<TesseraMove>>[];
      final first = [TesseraMove(sq('g1'), sq('f3'))];
      await tester.pumpWidget(premoveBoard(played, queued, premoves: first));
      // The knight is shown on f3 and is picked up there.
      await clickAt(tester, at('f3'));
      expect(boardOf(tester).selection.$1, sq('f3'));
      await clickAt(tester, at('e5'));
      expect(ucis(queued.last), ['g1f3', 'f3e5']);

      // And again, a third step, then another piece.
      await tester.pumpWidget(
        premoveBoard(played, queued, premoves: queued.last),
      );
      await clickAt(tester, at('e5'));
      await clickAt(tester, at('f7'));
      expect(ucis(queued.last), ['g1f3', 'f3e5', 'e5f7']);
      await tester.pumpWidget(
        premoveBoard(played, queued, premoves: queued.last),
      );
      await clickAt(tester, at('d1'));
      await clickAt(tester, at('h5'));
      expect(ucis(queued.last), ['g1f3', 'f3e5', 'e5f7', 'd1h5']);
      expect(played, isEmpty);
      // Every queued square is tinted.
      expect(boardOf(tester).premoves.length, 3);
    });

    testWidgets('a broken chain is cut where it breaks, and reported', (
      tester,
    ) async {
      final played = <TesseraMove>[];
      final queued = <List<TesseraMove>>[];
      final chain = [
        TesseraMove(sq('g1'), sq('f3')),
        TesseraMove(sq('f1'), sq('c4')),
        TesseraMove(sq('c4'), sq('f7')),
      ];
      await tester.pumpWidget(
        premoveBoard(
          played,
          queued,
          premoves: chain,
          fen: 'k4r2/8/8/8/8/8/8/K4BN1 b - - 0 1',
        ),
      );
      expect(queued, isEmpty);
      // Black takes the bishop the second premove was going to move: the
      // knight's move still stands, the rest is void.
      await tester.pumpWidget(
        premoveBoard(
          played,
          queued,
          premoves: chain,
          fen: 'k7/8/8/8/8/8/8/K4rN1 b - - 0 1',
        ),
      );
      await tester.pump();
      expect(queued.map(ucis), [
        ['g1f3'],
      ]);

      // A chain whose first piece is captured is void entirely.
      final knight = [TesseraMove(sq('g1'), sq('f3'))];
      await tester.pumpWidget(
        premoveBoard(
          played,
          queued,
          premoves: knight,
          fen: 'k7/8/8/8/8/8/8/K4rN1 b - - 0 1',
        ),
      );
      await tester.pumpWidget(
        premoveBoard(
          played,
          queued,
          premoves: knight,
          fen: 'k7/8/8/8/8/8/8/K5r1 b - - 0 1',
        ),
      );
      await tester.pump();
      expect(queued.last, isEmpty);
    });

    testWidgets('the queued premove is shown, then cleared on cancel', (
      tester,
    ) async {
      final played = <TesseraMove>[];
      final queued = <List<TesseraMove>>[];
      final premove = TesseraMove(sq('g1'), sq('f3'));
      await tester.pumpWidget(
        premoveBoard(played, queued, premoves: [premove]),
      );
      expect(boardOf(tester).premoves, [premove]);

      // A click that picks nothing up cancels it.
      await clickAt(tester, at('d5'));
      expect(queued.map((l) => l.length), [0]);

      // So does a right-click, which still rings the square.
      final right = await tester.startGesture(
        at('a4'),
        kind: PointerDeviceKind.mouse,
        buttons: kSecondaryMouseButton,
      );
      await right.up();
      await tester.pump();
      expect(queued.map((l) => l.length), [0, 0]);

      // And Escape, from the keyboard.
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      expect(await tester.sendKeyEvent(LogicalKeyboardKey.escape), isTrue);
      expect(queued.map((l) => l.length), [0, 0, 0]);
      expect(played, isEmpty);
    });

    testWidgets('a premove to the last rank promotes to a queen, unasked', (
      tester,
    ) async {
      final played = <TesseraMove>[];
      final queued = <List<TesseraMove>>[];
      await tester.pumpWidget(
        premoveBoard(played, queued, fen: 'k7/4P3/8/8/8/8/8/K7 b - - 0 1'),
      );
      await clickAt(tester, at('e7'));
      await clickAt(tester, at('e8'));
      expect(boardOf(tester).promotion, isNull);
      expect(queued.map(ucis), [
        ['e7e8q'],
      ]);
    });

    testWidgets('a held selection survives the turn change and its dests', (
      tester,
    ) async {
      final played = <TesseraMove>[];
      final queued = <List<TesseraMove>>[];
      await tester.pumpWidget(premoveBoard(played, queued));
      await clickAt(tester, at('g1'));
      expect(boardOf(tester).selection.$1, sq('g1'));

      // A clock tick: same position, a fresh (empty) dests map.
      await tester.pumpWidget(
        appHost(
          TesseraPlayableBoard(
            fen: afterE4,
            sideToMove: TesseraSide.black,
            dests: <int, List<int>>{},
            onPremovesChanged: queued.add,
            onMove: played.add,
          ),
          below: const _Start(),
        ),
      );
      expect(boardOf(tester).selection.$1, sq('g1'));

      // Black replies e5: white to move, and the app's legal moves apply.
      await tester.pumpWidget(
        appHost(
          TesseraPlayableBoard(
            fen: 'rnbqkbnr/pppp1ppp/8/4p3/4P3/8/PPPP1PPP/RNBQKBNR w KQkq - 0 2',
            sideToMove: TesseraSide.white,
            dests: {
              sq('g1'): [sq('f3'), sq('h3'), sq('e2')],
            },
            onPremovesChanged: queued.add,
            onMove: played.add,
          ),
          below: const _Start(),
        ),
      );
      final (selected, legal) = boardOf(tester).selection;
      expect(selected, sq('g1'));
      expect(legal, [sq('f3'), sq('h3'), sq('e2')]);
      await clickAt(tester, at('f3'));
      expect(played.map((m) => m.uci), ['g1f3']);
      expect(queued, isEmpty);
    });

    testWidgets('without onPremove the waiting side cannot pick up', (
      tester,
    ) async {
      final played = <TesseraMove>[];
      final queued = <List<TesseraMove>>[];
      await tester.pumpWidget(premoveBoard(played, queued, enabled: false));
      await clickAt(tester, at('g1'));
      expect(boardOf(tester).selection.$1, isNull);
      await clickAt(tester, at('f3'));
      expect(played, isEmpty);
    });
  });

  group('semantics', () {
    String labelOf(WidgetTester tester) =>
        tester.getSemantics(find.byType(TesseraBoard)).label;

    Widget described(String fen, String uci) =>
        host(TesseraBoard(fen: fen, lastMove: TesseraMove.tryUci(uci)));

    testWidgets('the board describes its position to a screen reader', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(
        described(
          'rnbqkbnr/pppppppp/8/8/8/5N2/PPPPPPPP/RNBQKB1R b KQkq - 1 1',
          'g1f3',
        ),
      );
      final label = labelOf(tester);
      expect(label, startsWith('Chessboard. Last move: knight g1 to f3.'));
      expect(label, contains('White: king e1; queen d1; rooks a1, h1'));
      expect(label, contains('knights b1, f3'));
      expect(label, contains('Black: king e8'));
      handle.dispose();
    });

    testWidgets('promotions and castling are spoken as what happened', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(described('k3Q3/8/8/8/8/8/8/K7', 'e7e8q'));
      expect(
        labelOf(tester),
        startsWith('Chessboard. Last move: pawn e7 to e8, promotes to queen.'),
      );
      // Castling written as king onto rook (dartchess) or two files over.
      await tester.pumpWidget(described('r3k2r/8/8/8/8/8/8/R4RK1', 'e1h1'));
      expect(labelOf(tester), contains('Last move: White castles kingside.'));
      await tester.pumpWidget(described('2kr3r/8/8/8/8/8/8/R3K2R', 'e8c8'));
      expect(labelOf(tester), contains('Last move: Black castles queenside.'));
      // Chess960 written as the king's destination, three files over.
      await tester.pumpWidget(described('k7/8/8/8/8/8/8/5RK1', 'b1g1'));
      expect(labelOf(tester), contains('Last move: White castles kingside.'));
      // A rook joining a castled king is just a rook move.
      await tester.pumpWidget(described('k7/8/8/8/8/8/8/5RK1', 'a1f1'));
      expect(labelOf(tester), contains('Last move: rook a1 to f1.'));
      handle.dispose();
    });

    testWidgets(
      'a board that was there before the reader starts speaks',
      semanticsEnabled: false,
      (tester) async {
        // A View built without the binding's own render view (as a second
        // window is): unlike the main window's, its render view does not
        // clear cached semantics when a reader starts, so the board must ask.
        await tester.pumpWidget(
          wrapWithView: false,
          View(
            view: tester.view,
            child: host(
              const TesseraBoard(fen: '4k3/8/8/8/8/8/8/4K3 w - - 0 1'),
            ),
          ),
        );
        final handle = tester.ensureSemantics();
        await tester.pump();
        await tester.pump();
        expect(labelOf(tester), 'Chessboard. White: king e1. Black: king e8.');
        handle.dispose();
      },
    );

    testWidgets('an app label replaces the description', (tester) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(
        host(
          TesseraPlayableBoard(
            fen: TesseraPosition.initialFen,
            onMove: (_) {},
            semanticsLabel: 'Schachbrett',
          ),
        ),
      );
      expect(find.bySemanticsLabel('Schachbrett'), findsOneWidget);
      handle.dispose();
    });

    testWidgets('keyboard focus is reported on the board itself', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(
        appHost(
          TesseraPlayableBoard(
            fen: TesseraPosition.initialFen,
            onMove: (_) {},
            semanticsLabel: 'Board',
          ),
          below: const _Start(),
        ),
      );
      final board = find.bySemanticsLabel('Board');
      expect(
        tester.getSemantics(board),
        isSemantics(isFocusable: true, isFocused: false),
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      expect(
        tester.getSemantics(board),
        isSemantics(isFocusable: true, isFocused: true),
      );
      // One focused node, the board's: no unlabelled wrapper around it.
      final focused = <String>[];
      void visit(SemanticsNode node) {
        final flags = node.getSemanticsData().flagsCollection;
        if (flags.isFocused == ui.Tristate.isTrue) focused.add(node.label);
        node.visitChildren((child) {
          visit(child);
          return true;
        });
      }

      visit(
        RendererBinding
            .instance
            .renderViews
            .first
            .owner!
            .semanticsOwner!
            .rootSemanticsNode!,
      );
      expect(focused, ['Board']);
      handle.dispose();
    });
  });
}

class _BackIntent extends Intent {
  const _BackIntent();
}

/// Where focus starts, so Tab has somewhere to move from (an app's first
/// focused control).
class _Start extends StatelessWidget {
  const _Start();

  @override
  Widget build(BuildContext context) => const Focus(
    autofocus: true,
    debugLabel: 'start',
    child: SizedBox.expand(),
  );
}
