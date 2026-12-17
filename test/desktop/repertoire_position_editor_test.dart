import 'package:chessever/desktop/repertoire/repertoire_match.dart';
import 'package:chessever/desktop/repertoire/repertoire_positions_provider.dart';
import 'package:chessever/desktop/widgets/desktop_chess_board.dart';
import 'package:chessever/desktop/widgets/desktop_dialog_button.dart';
import 'package:chessever/desktop/widgets/repertoire/repertoire_add_dialogs.dart';
import 'package:chessever/providers/board_settings_provider_new.dart';
import 'package:dartchess/dartchess.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'support/phone_screenshots.dart';

class _Settings extends BoardSettingsNotifierNew {
  @override
  Future<BoardSettingsNew> build() async => const BoardSettingsNew();
}

final _board = find.byType(DesktopChessBoard);
final _save = find.byKey(const ValueKey('repertoire-save-position'));
Finder _field(String key) => find.descendant(
  of: find.byKey(ValueKey('repertoire-position-$key')),
  matching: find.byType(TextField),
);

Future<RepertoirePosition? Function()> _open(
  WidgetTester tester, {
  String? fen,
  Size size = const Size(1280, 800),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  RepertoirePosition? result;
  await tester.pumpWidget(
    ProviderScope(
      overrides: [boardSettingsProviderNew.overrideWith(_Settings.new)],
      child: MaterialApp(
        home: Builder(
          builder:
              (context) => Scaffold(
                body: DesktopDialogButton(
                  label: 'Open',
                  onPress: () async {
                    result = await showRepertoirePositionDialog(
                      context,
                      fen: fen,
                      suggestedTitle: fen == null ? null : 'Game position',
                    );
                  },
                ),
              ),
        ),
      ),
    ),
  );
  await _tap(tester, find.text('Open'));
  return () => result;
}

Future<void> _tap(WidgetTester tester, Finder target) async {
  await tester.tap(target);
  await tester.pumpAndSettle();
}

Future<void> _move(
  WidgetTester tester,
  Square from,
  Square to, {
  bool drag = false,
}) async {
  final rect = tester.getRect(_board);
  Offset point(Square square) =>
      rect.topLeft +
      Offset(
        (square.file + .5) * rect.width / 8,
        (7.5 - square.rank) * rect.height / 8,
      );
  if (drag) {
    final start = point(from);
    await tester.dragFrom(
      start,
      point(to) - start,
      kind: PointerDeviceKind.mouse,
    );
  } else {
    await tester.tapAt(point(from));
    await tester.pumpAndSettle();
    await tester.tapAt(point(to));
  }
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(loadPhoneFonts);

  testWidgets(
    'play a line, navigate its moves and save the recognized position',
    (tester) async {
      final result = await _open(tester);
      expect(tester.widget<DesktopDialogButton>(_save).onPress, isNull);
      await _move(tester, Square.e2, Square.e4, drag: true);
      expect(find.text('1.e4'), findsOneWidget);
      await _move(tester, Square.c7, Square.c5);
      final after = repertoireLineEnd(['e4', 'c5'])!.fen;
      expect(tester.widget<DesktopChessBoard>(_board).fen, after);
      await _tap(tester, find.byIcon(Icons.undo_rounded));
      expect(
        tester.widget<DesktopChessBoard>(_board).fen,
        repertoireLineEnd(['e4'])!.fen,
      );
      await _tap(tester, find.byIcon(Icons.redo_rounded));
      expect(tester.widget<DesktopChessBoard>(_board).fen, after);
      await _tap(tester, find.byIcon(Icons.swap_vert_rounded));
      expect(tester.widget<DesktopChessBoard>(_board).orientation, Side.black);
      await _tap(tester, _save);
      expect(result()?.title.toLowerCase(), contains('sicilian'));
      expect(result()?.fen, after);
      expect(result()?.moves, ['e4', 'c5']);
    },
  );

  testWidgets(
    'a different move replaces the continuation and reset clears the draft',
    (tester) async {
      await _open(tester, size: const Size(1024, 720));
      await tester.enterText(_field('fen'), '1.e4 c5 2.Nf3 d6');
      await tester.pumpAndSettle();
      await _tap(tester, find.text('1.e4'));
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pumpAndSettle();
      expect(
        tester.widget<DesktopChessBoard>(_board).fen,
        repertoireLineEnd(['e4', 'c5'])!.fen,
      );
      await _move(tester, Square.b1, Square.c3);
      expect(find.text('2.Nc3'), findsOneWidget);
      expect(find.text('2.Nf3'), findsNothing);
      await _tap(tester, find.byIcon(Icons.restart_alt_rounded));
      expect(tester.widget<DesktopChessBoard>(_board).fen, Chess.initial.fen);
      expect(tester.widget<DesktopDialogButton>(_save).onPress, isNull);
    },
  );

  testWidgets('invalid input blocks saving and a legal FEN can be continued', (
    tester,
  ) async {
    final result = await _open(tester);
    final input = _field('fen');
    await tester.enterText(input, '1.d4 d5');
    await tester.pumpAndSettle();
    await tester.enterText(input, '1.d4 d5 2.e5');
    await tester.pumpAndSettle();
    expect(find.textContaining('Those moves do not play'), findsOneWidget);
    expect(tester.widget<DesktopDialogButton>(_save).onPress, isNull);
    expect(
      tester.widget<DesktopChessBoard>(_board).fen,
      repertoireLineEnd(['d4', 'd5'])!.fen,
    );
    await tester.enterText(input, repertoireLineEnd(['e4'])!.fen);
    await tester.pumpAndSettle();
    await _move(tester, Square.c7, Square.c5);
    expect(find.text('1...c5'), findsOneWidget);
    await tester.enterText(_field('title'), 'My Sicilian');
    await _tap(tester, _save);
    expect(result()?.title, 'My Sicilian');
    expect(result()?.fen, repertoireLineEnd(['e4', 'c5'])!.fen);
    expect(result()?.moves, isEmpty);
  });

  testWidgets('saving from an existing game keeps its fixed board', (
    tester,
  ) async {
    final fen = repertoireLineEnd(['d4', 'Nf6'])!.fen;
    final result = await _open(tester, fen: fen);
    expect(_board, findsNothing);
    expect(_field('fen'), findsNothing);
    await _tap(tester, _save);
    expect(result()?.title, 'Game position');
    expect(result()?.fen, fen);
  });
}
