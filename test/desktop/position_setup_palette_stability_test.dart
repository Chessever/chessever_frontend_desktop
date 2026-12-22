import 'package:chessever/desktop/panes/board_editor_pane.dart';
import 'package:chessever/providers/board_settings_provider_new.dart';
import 'package:chessever/screens/board_editor/board_editor_state.dart';
import 'package:chessground/chessground.dart';
import 'package:dartchess/dartchess.dart' hide Board;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forui/forui.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

const _startFen = 'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1';

class _Settings extends BoardSettingsNotifierNew {
  @override
  Future<BoardSettingsNew> build() async => const BoardSettingsNew();
}

final _tiles = find.byWidgetPredicate(
  (w) => w.runtimeType.toString() == '_RailPalettePiece',
);
final _eraser = find.byWidgetPredicate(
  (w) => w.runtimeType.toString() == '_PaletteDeleteButton',
);

Future<ProviderContainer> _pump(WidgetTester tester) async {
  tester.view.physicalSize = const Size(1400, 1000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [boardSettingsProviderNew.overrideWith(_Settings.new)],
      child: MaterialApp(
        home: FTheme(
          data: FThemes.zinc.dark,
          child: Scaffold(
            body: BoardPositionSetupDialog(
              initialFen: _startFen,
              onApply: (_) {},
              onCancel: () {},
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return ProviderScope.containerOf(
    tester.element(find.byType(BoardPositionSetupDialog)),
  );
}

/// Where every palette control is, and where its painted button is.
List<Rect> _rects(WidgetTester tester) => [
  for (final control in [_tiles, _eraser])
    for (var i = 0; i < control.evaluate().length; i++) ...[
      tester.getRect(control.at(i)),
      tester.getRect(
        find.descendant(of: control.at(i), matching: find.byType(FButton)),
      ),
    ],
];

Future<void> _expectSteady(WidgetTester tester, List<Rect> idle) async {
  for (var frame = 0; frame < 20; frame++) {
    await tester.pump(const Duration(milliseconds: 16));
    expect(_rects(tester), idle, reason: 'frame $frame');
  }
}

void main() {
  // The outermost pixel on each edge: a hit area that shrinks or grows shows
  // up here first.
  final edges = <String, Offset Function(Rect)>{
    'left': (r) => r.centerLeft + const Offset(0.5, 0),
    'right': (r) => r.centerRight - const Offset(0.5, 0),
    'top': (r) => r.topCenter + const Offset(0, 0.5),
    'bottom': (r) => r.bottomCenter - const Offset(0, 0.5),
  };

  for (final MapEntry(key: name, value: edge) in edges.entries) {
    testWidgets('hover, hold and drag at the $name edge move nothing', (
      tester,
    ) async {
      await _pump(tester);
      final idle = _rects(tester);
      expect(idle, hasLength(26));

      final tile = _tiles.at(2);
      final at = edge(tester.getRect(tile));
      final button = tester.widget<FButton>(
        find.descendant(of: tile, matching: find.byType(FButton)),
      );
      expect(button.onPress, isNotNull);

      // Count hover changes on the tile's own mouse region.
      var enters = 0;
      var exits = 0;
      final region = tester.renderObject<RenderMouseRegion>(
        find.descendant(of: tile, matching: find.byType(MouseRegion)).first,
      );
      final onEnter = region.onEnter;
      final onExit = region.onExit;
      region.onEnter = (e) {
        enters++;
        onEnter?.call(e);
      };
      region.onExit = (e) {
        exits++;
        onExit?.call(e);
      };

      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: Offset.zero);
      await mouse.moveTo(at);
      await _expectSteady(tester, idle);
      expect(exits, 0, reason: 'hover flickered');
      expect(enters, lessThanOrEqualTo(1));

      await mouse.down(at);
      await _expectSteady(tester, idle);
      expect(exits, 0, reason: 'hold flickered');

      // The hand tremor that starts a drag.
      final inward = (tester.getRect(tile).center - at) / 5;
      await mouse.moveBy(inward);
      await mouse.moveBy(inward);
      await _expectSteady(tester, idle);
      expect(find.byType(PieceDragFeedback), findsOne);

      await mouse.up();
      await _expectSteady(tester, idle);
      expect(find.byType(PieceDragFeedback), findsNothing);
      await mouse.removePointer();
    });
  }

  testWidgets('the eraser stays put while hovered, held and selected', (
    tester,
  ) async {
    final container = await _pump(tester);
    final idle = _rects(tester);
    final at = tester.getRect(_eraser).centerLeft + const Offset(0.5, 0);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    await mouse.moveTo(at);
    await _expectSteady(tester, idle);
    await mouse.down(at);
    await _expectSteady(tester, idle);
    await mouse.up();
    await _expectSteady(tester, idle);
    expect(container.read(boardEditorProvider).isDeleteMode, isTrue);
    await mouse.removePointer();
    await tester.pumpAndSettle();
  });

  testWidgets('a dragged piece is centred on the pointer and drops there', (
    tester,
  ) async {
    final container = await _pump(tester);
    final board = tester.getRect(find.byType(ChessboardEditor));
    final square = board.width / 8;
    final e4 = board.topLeft + Offset(square * 4.5, square * 4.5);

    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    final from = tester.getRect(_tiles.at(2)).bottomRight - const Offset(3, 3);
    await mouse.moveTo(from);
    await mouse.down(from);
    await mouse.moveBy(const Offset(-6, 0));
    await tester.pump();
    await mouse.moveTo(e4);
    await tester.pump();

    final held = tester.getRect(
      find.descendant(
        of: find.byType(PieceDragFeedback),
        matching: find.byType(PieceWidget),
      ),
    );
    expect(held.center.dx, moreOrLessEquals(e4.dx, epsilon: 0.5));
    // The board does not move under the held piece.
    expect(tester.getRect(find.byType(ChessboardEditor)), board);

    await mouse.up();
    await tester.pumpAndSettle();
    expect(
      container.read(boardEditorProvider).pieces[Square.e4],
      const Piece(color: Side.black, role: Role.bishop),
    );
    await mouse.removePointer();
  });

  testWidgets('an unavailable castling right is disabled', (tester) async {
    final container = await _pump(tester);
    final notifier = container.read(boardEditorProvider.notifier);
    notifier.onDiscardedPiece(Square.h1);
    await tester.pumpAndSettle();

    String rights() =>
        container.read(boardEditorProvider).fullFen.split(' ')[2];
    expect(rights(), 'Qkq');
    // White O-O comes first.
    await tester.tap(find.text('O-O').first);
    await tester.pumpAndSettle();
    expect(rights(), 'Qkq');
    // An available one still toggles.
    await tester.tap(find.text('O-O').last);
    await tester.pumpAndSettle();
    expect(rights(), 'Qq');
  });
}
