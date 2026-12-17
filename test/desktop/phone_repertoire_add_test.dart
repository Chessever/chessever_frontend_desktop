import 'dart:io';

import 'package:chessever/desktop/repertoire/my_repertoire_provider.dart';
import 'package:chessever/desktop/repertoire/repertoire_match.dart';
import 'package:chessever/desktop/repertoire/repertoire_positions_provider.dart';
import 'package:chessever/desktop/shell/compact_web_layout.dart';
import 'package:chessever/desktop/widgets/desktop_chess_board.dart';
import 'package:chessever/desktop/widgets/desktop_tappable.dart';
import 'package:chessever/desktop/widgets/repertoire/repertoire_add_dialogs.dart';
import 'package:chessever/desktop/widgets/repertoire/repertoire_opening_picker.dart';
import 'package:chessever/providers/board_settings_provider_new.dart';
import 'package:chessever/widgets/search/eco_browse_tree.dart';
import 'package:chessever/widgets/search/opening_search_suggestion.dart';
import 'package:chessground/chessground.dart' show PieceShiftMethod;
import 'package:dartchess/dartchess.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forui/forui.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'support/phone_screenshots.dart';

class _Settings extends BoardSettingsNotifierNew {
  @override
  Future<BoardSettingsNew> build() async => const BoardSettingsNew();
}

class _Result {
  List<OpeningSearchSelection>? openings;
  RepertoirePosition? position;
}

Finder _key(String key) => find.byKey(ValueKey(key));
final _board = find.byType(DesktopChessBoard);

Future<_Result> _open(
  WidgetTester tester, {
  bool position = false,
  String? fen,
  Set<String> saved = const {},
  int? room,
  Size size = const Size(390, 760),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final result = _Result();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [boardSettingsProviderNew.overrideWith(_Settings.new)],
      child: MaterialApp(
        builder: (_, child) => RepaintBoundary(key: phoneShotKey, child: child),
        home: CompactWebLayout(
          enabled: true,
          child: Scaffold(
            body: Builder(
              builder:
                  (context) => DesktopTappable(
                    child: const Text('Open'),
                    onPress: () async {
                      if (position) {
                        result.position = await showRepertoirePositionDialog(
                          context,
                          fen: fen,
                          suggestedTitle: fen == null ? null : 'From board',
                        );
                      } else {
                        result.openings = await showRepertoireOpeningPicker(
                          context,
                          room: room,
                          savedIds: saved,
                        );
                      }
                    },
                  ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Open'));
  await tester.pumpAndSettle();
  return result;
}

Future<void> _tap(WidgetTester tester, Finder target) async {
  if (target.hitTestable().evaluate().isEmpty) {
    await Scrollable.ensureVisible(tester.element(target), alignment: .6);
  }
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pumpAndSettle();
}

Future<void> _play(WidgetTester tester, Square from, Square to) async {
  final rect = tester.getRect(_board);
  for (final square in [from, to]) {
    await tester.tapAt(
      rect.topLeft +
          Offset(
            (square.file + .5) * rect.width / 8,
            (7.5 - square.rank) * rect.height / 8,
          ),
    );
    await tester.pumpAndSettle();
  }
}

Future<void> _shot(WidgetTester tester, String name) async {
  final directory = Platform.environment['PHONE_SHOTS_DIR'];
  if (directory != null) await capturePhoneShot(tester, directory, name);
}

void main() {
  setUpAll(loadPhoneFonts);

  test('opening matches include continuations and survive transpositions', () {
    OpeningLineMatches at(List<String> moves) =>
        OpeningLineMatches.atPosition(repertoireLineEnd(moves)!);
    final king = at(['e4']);
    final sicilian = at(['e4', 'c5']);
    expect(king.length, greaterThan(sicilian.length));
    expect(sicilian.endingCount, greaterThan(0));
    expect(sicilian[0].hierarchyLabel.toLowerCase(), contains('sicilian'));
    final first = at(['d4', 'Nf6', 'c4', 'g6']);
    final second = at(['c4', 'g6', 'd4', 'Nf6']);
    expect(first.length, greaterThan(0));
    expect(first.length, second.length);
    expect(first[0].id, second[0].id);
  });

  testWidgets('Add Opening finds and saves the played opening', (tester) async {
    final result = await _open(tester);
    expect(find.text('All openings'), findsOneWidget);
    expect(
      tester.widget<DesktopChessBoard>(_board).pieceShiftMethod,
      PieceShiftMethod.tapTwoSquares,
    );
    await _shot(tester, 'repertoire-add-opening');
    await _play(tester, Square.e2, Square.e4);
    expect(find.text('Matching openings'), findsOneWidget);
    await _play(tester, Square.c7, Square.c5);
    await _shot(tester, 'repertoire-opening-matches');
    final match =
        OpeningLineMatches.atPosition(repertoireLineEnd(['e4', 'c5'])!)[0];
    await _tap(tester, _key('repertoire-match-${match.id}'));
    expect(find.text('Add 1 opening'), findsOneWidget);
    await _shot(tester, 'repertoire-opening-selected');
    await _tap(tester, _key('repertoire-save-opening'));
    expect(result.openings!.single.hierarchyLabel, match.hierarchyLabel);
  });

  testWidgets(
    'search keeps previous picks and respects free slots and saved IDs',
    (tester) async {
      final roots = ecoFilterBrowseTree()['A']!;
      final saved = roots.first.suggestion;
      final pick = roots[1].suggestion;
      final result = await _open(
        tester,
        saved: {RepertoireOpening(saved.selection).id},
        room: 2,
      );
      expect(
        tester
            .widget<FCheckbox>(_key('repertoire-opening-check-${saved.id}'))
            .enabled,
        isFalse,
      );
      await _tap(tester, _key('repertoire-opening-${pick.id}'));
      await tester.enterText(find.byType(TextField), 'Najdorf');
      await tester.pumpAndSettle();
      final item = searchOpeningSuggestions('Najdorf', limit: 24).first;
      await _tap(tester, _key('repertoire-opening-check-${item.id}'));
      expect(find.text('Add 2 openings'), findsOneWidget);
      await _shot(tester, 'repertoire-opening-search');
      final third = searchOpeningSuggestions('Najdorf', limit: 24)[1];
      await _tap(tester, _key('repertoire-opening-${third.id}'));
      expect(find.textContaining('The free plan keeps'), findsOneWidget);
      await _tap(tester, _key('repertoire-save-opening'));
      expect(result.openings!.map((s) => s.hierarchyLabel), [
        pick.hierarchyLabel,
        item.hierarchyLabel,
      ]);
    },
  );

  testWidgets('Add Position plays, rewinds, resets, flips and saves a line', (
    tester,
  ) async {
    final result = await _open(tester, position: true);
    final save = _key('repertoire-save-position');
    expect(tester.widget<DesktopTappable>(save).onPress, isNull);
    await _shot(tester, 'repertoire-add-position');
    await _play(tester, Square.e2, Square.e4);
    await _tap(tester, find.byIcon(Icons.undo_rounded));
    expect(tester.widget<DesktopTappable>(save).onPress, isNull);
    await _tap(tester, find.byIcon(Icons.restart_alt_rounded));
    await _play(tester, Square.e2, Square.e4);
    await _play(tester, Square.c7, Square.c5);
    await _shot(tester, 'repertoire-position-ready');
    await _tap(tester, find.byIcon(Icons.swap_vert_rounded));
    expect(tester.widget<DesktopChessBoard>(_board).orientation, Side.black);
    await _tap(tester, save);
    expect(result.position?.moves, ['e4', 'c5']);
    expect(result.position?.title.toLowerCase(), contains('sicilian'));
    expect(result.position?.fen, repertoireLineEnd(['e4', 'c5'])?.fen);
  });

  testWidgets(
    'manual FEN or moves use web validation and support a custom title',
    (tester) async {
      final result = await _open(tester, position: true);
      await _tap(tester, _key('repertoire-position-input'));
      final field = find.descendant(
        of: _key('repertoire-position-fen'),
        matching: find.byType(TextField),
      );
      await tester.enterText(field, '1.e5');
      await tester.pumpAndSettle();
      expect(find.textContaining('Those moves do not play'), findsOneWidget);
      await tester.enterText(field, '1.d4 Nf6');
      await tester.pumpAndSettle();
      await tester.enterText(
        find.descendant(
          of: _key('repertoire-position-title'),
          matching: find.byType(TextField),
        ),
        'My line',
      );
      await tester.pumpAndSettle();
      await _shot(tester, 'repertoire-position-input');
      await _tap(tester, _key('repertoire-save-position'));
      expect(result.position?.moves, ['d4', 'Nf6']);
      expect(result.position?.title, 'My line');
    },
  );

  testWidgets(
    'a pasted FEN can continue from Black to move without a false starting line',
    (tester) async {
      final result = await _open(tester, position: true);
      await _tap(tester, _key('repertoire-position-input'));
      await tester.enterText(
        find.byType(TextField),
        repertoireLineEnd(['e4'])!.fen,
      );
      await tester.pumpAndSettle();
      await _play(tester, Square.c7, Square.c5);
      expect(find.text('1...c5'), findsOneWidget);
      await _tap(tester, _key('repertoire-save-position'));
      expect(result.position?.fen, repertoireLineEnd(['e4', 'c5'])?.fen);
      expect(result.position?.moves, isEmpty);
    },
  );

  testWidgets('keyboard can enter the phone tree, tick a row and save', (
    tester,
  ) async {
    final result = await _open(tester);
    await tester.tap(find.byType(TextField));
    await tester.pump();
    for (final key in [
      LogicalKeyboardKey.arrowDown,
      LogicalKeyboardKey.space,
      LogicalKeyboardKey.enter,
    ]) {
      await tester.sendKeyEvent(key);
      await tester.pumpAndSettle();
    }
    expect(
      result.openings?.single.filter.code,
      ecoFilterBrowseTree()['A']!.first.suggestion.filter.code,
    );
  });

  testWidgets('a position from a game keeps the FEN and suggested title', (
    tester,
  ) async {
    final fen = repertoireLineEnd(['e4', 'c5'])!.fen;
    final result = await _open(tester, position: true, fen: fen);
    expect(_board, findsNothing);
    expect(_key('repertoire-position-input'), findsNothing);
    await _tap(tester, _key('repertoire-save-position'));
    expect(result.position?.fen, fen);
    expect(result.position?.title, 'From board');
  });

  for (final size in [const Size(320, 568), const Size(740, 360)]) {
    testWidgets('opening list, keyboard and Back fit $size', (tester) async {
      final result = await _open(tester, size: size);
      await tester.drag(find.byType(CustomScrollView), const Offset(0, -135));
      await tester.pumpAndSettle();
      await _tap(tester, _key('repertoire-volume-A'));
      await tester.enterText(find.byType(TextField), 'B90');
      tester.view.viewInsets = const FakeViewPadding(bottom: 230);
      addTearDown(tester.view.resetViewInsets);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      tester.view.resetViewInsets();
      await tester.pumpAndSettle();
      await _tap(tester, find.byIcon(FIcons.chevronLeft));
      expect(result.openings, isEmpty);
    });
  }

  testWidgets('a wide browser uses the desktop playable position dialog', (
    tester,
  ) async {
    await _open(tester, position: true, size: const Size(1350, 840));
    expect(find.text('Add a position'), findsOneWidget);
    expect(
      tester.widget<DesktopChessBoard>(_board).pieceShiftMethod,
      PieceShiftMethod.either,
    );
    expect(find.byType(TextField), findsNWidgets(2));
  });
}
