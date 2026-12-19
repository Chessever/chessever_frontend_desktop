import 'dart:io';

import 'package:flutter/material.dart' show Theme;
import 'package:flutter/widgets.dart';
import 'package:forui/forui.dart' show FIcons;
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/events/phone_event_swipe.dart';
import 'package:chessever/desktop/repertoire/my_repertoire_provider.dart';
import 'package:chessever/desktop/repertoire/repertoire_entry.dart';
import 'package:chessever/desktop/repertoire/repertoire_positions_provider.dart';
import 'package:chessever/desktop/widgets/repertoire/phone_repertoire_saved.dart';
import 'package:chessever/desktop/widgets/repertoire/repertoire_ui.dart';
import 'package:chessever/providers/board_settings_provider_new.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:chessever/utils/chessground_image_cache.dart';
import 'package:chessever/widgets/game_filter/game_filter_model.dart';
import 'package:chessever/widgets/search/opening_search_suggestion.dart';

import 'support/phone_screenshots.dart';

class _Board extends BoardSettingsNotifierNew {
  @override
  Future<BoardSettingsNew> build() async => const BoardSettingsNew();
}

RepertoireEntry _opening(String code, String title, List<String> line) =>
    RepertoireEntry.opening(
      RepertoireOpening(
        OpeningSearchSelection(
          filter: GameEcoFilter.forCode(code),
          hierarchyLabel: title,
          movePath: line,
          isAggregate: false,
        ),
      ),
    );

final _najdorf = _opening('B90', 'Sicilian Defense, Najdorf Variation', [
  'e4',
  'c5',
  'Nf3',
  'd6',
  'd4',
  'cxd4',
  'Nxd4',
  'Nf6',
  'Nc3',
  'a6',
  'Be3',
]);
final _lopez = _opening('C60', 'Ruy Lopez', ['e4', 'e5', 'Nf3', 'Nc6', 'Bb5']);
const _line = ['d4', 'd5', 'c4'];
final _position = RepertoireEntry.position(
  RepertoirePosition(
    fen: repertoireLineBoard(moves: _line).fen!,
    moves: _line,
    title: 'Queen’s Gambit',
  ),
);

Finder _more(RepertoireEntry entry) =>
    find.byKey(ValueKey('repertoire_more_${entry.id}'));

Future<void> _settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 450));
  await tester.pump();
}

Future<void> _shot(WidgetTester tester, String name) async {
  final dir = Platform.environment['PHONE_SHOTS_DIR'];
  if (dir != null && dir.isNotEmpty) await capturePhoneShot(tester, dir, name);
}

Future<void> _show(
  WidgetTester tester, {
  List<RepertoireEntry>? entries,
  bool subscribed = false,
  bool light = false,
  Size size = const Size(390, 760),
  VoidCallback? onAdd,
  ValueChanged<RepertoireEntry>? onSelect,
  ValueChanged<RepertoireEntry>? onRemove,
  ValueChanged<List<RepertoireEntry>>? onRemoveMany,
  VoidCallback? onGames,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);
  if (Platform.environment['PHONE_SHOTS_DIR']?.isNotEmpty == true) {
    await tester.runAsync(
      () => ChessgroundImageCache.preloadPieceSet(
        const BoardSettingsNew().pieceSet,
      ),
    );
  }
  final colors = light ? ChessColors.light : ChessColors.dark;
  final saved = PhoneRepertoireSaved(
    entries: entries ?? [_position, _najdorf, _lopez],
    subscribed: subscribed,
    onAdd: onAdd ?? () {},
    onSelect: onSelect ?? (_) {},
    onRemove: onRemove ?? (_) {},
    onRemoveMany: onRemoveMany ?? (_) {},
  );
  await tester.pumpWidget(
    ProviderScope(
      overrides: [boardSettingsProviderNew.overrideWith(_Board.new)],
      child: WidgetsApp(
        color: colors.background,
        textStyle: const TextStyle(fontFamily: 'Geist'),
        pageRouteBuilder:
            <T>(settings, builder) => PageRouteBuilder<T>(
              settings: settings,
              pageBuilder: (context, _, _) => builder(context),
            ),
        builder:
            (context, child) => Theme(
              data: light ? AppTheme.lightTheme : AppTheme.darkTheme,
              child: RepaintBoundary(key: phoneShotKey, child: child!),
            ),
        home: ColoredBox(
          color: colors.background,
          child:
              onGames == null
                  ? saved
                  : PhoneEventSwipe(
                    tabs: [
                      PhoneEventTab(
                        label: 'Games',
                        selected: false,
                        open: onGames,
                      ),
                      PhoneEventTab(
                        label: 'Saved',
                        selected: true,
                        open: () {},
                      ),
                    ],
                    child: saved,
                  ),
        ),
      ),
    ),
  );
  await _settle(tester);
}

void main() {
  setUpAll(loadPhoneFonts);

  testWidgets('empty list previews the Ruy Lopez and offers the add action', (
    tester,
  ) async {
    var added = false;
    await _show(tester, entries: [], onAdd: () => added = true);
    expect(find.text('Follow your openings'), findsOneWidget);
    expect(find.text('Only you can see your repertoire'), findsOneWidget);
    expect(find.byKey(const ValueKey('repertoire_free_count')), findsNothing);
    final board = tester.widget<RepertoireBoard>(find.byType(RepertoireBoard));
    expect(board.size, 132);
    expect(board.fen, _lopez.boardFen);
    expect(board.lastMove, _lopez.lastMove);
    await _shot(tester, 'empty');
    await tester.tap(find.byType(RepertoireBoard));
    await _settle(tester);
    expect(added, isTrue);
  });

  testWidgets(
    'groups boards, shows their precise lines and opens the tapped entry',
    (tester) async {
      final opened = <RepertoireEntry>[];
      await _show(tester, onSelect: opened.add);
      final boards = tester.widgetList<RepertoireBoard>(
        find.byType(RepertoireBoard),
      );
      expect(boards.map((b) => b.fen), [
        _najdorf.boardFen,
        _lopez.boardFen,
        _position.boardFen,
      ]);
      expect(boards.first.lastMove, _najdorf.lastMove);
      expect(boards.first.size, 88);
      expect(find.text('Openings'), findsOneWidget);
      expect(find.text('Positions'), findsOneWidget);
      expect(find.text('B90 · After 6.Be3'), findsOneWidget);
      expect(find.text('After 2.c4'), findsOneWidget);
      expect(find.text('3 of 4 free'), findsOneWidget);
      await _shot(tester, 'saved');
      await tester.tap(find.text(_position.title));
      await _settle(tester);
      expect(opened, [_position]);
      await tester.tap(_more(_najdorf));
      await _settle(tester);
      expect(find.text('Remove opening'), findsOneWidget);
      await _shot(tester, 'saved-menu');
      await tester.tap(find.text('See games'));
      await _settle(tester);
      expect(opened, [_position, _najdorf]);
    },
  );

  testWidgets(
    'long press removes only the chosen position, no allowance for paid readers',
    (tester) async {
      final removed = <RepertoireEntry>[];
      await _show(
        tester,
        subscribed: true,
        onRemove: removed.add,
        size: const Size(320, 568),
      );
      expect(find.byKey(const ValueKey('repertoire_free_count')), findsNothing);
      await tester.longPress(find.text(_position.title));
      await _settle(tester);
      await tester.tap(find.text('Remove position'));
      await _settle(tester);
      expect(removed, [_position]);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('bulk selection spans both groups and leaves selection mode', (
    tester,
  ) async {
    final removed = <RepertoireEntry>[];
    await _show(tester, onRemoveMany: removed.addAll);
    await tester.tap(_more(_lopez));
    await _settle(tester);
    await tester.tap(find.text('Select multiple'));
    await _settle(tester);
    expect(find.text('Remove 1'), findsOneWidget);
    await tester.tap(find.text('All'));
    await _settle(tester);
    await tester.tap(find.text('None'));
    await _settle(tester);
    await tester.tap(find.text('Remove 0'));
    await _settle(tester);
    expect(removed, isEmpty);
    await tester.tap(find.text(_position.title));
    await _settle(tester);
    await tester.tap(find.text(_najdorf.title));
    await _settle(tester);
    await _shot(tester, 'saved-select');
    await tester.tap(find.text('Remove 2'));
    await _settle(tester);
    expect(removed, unorderedEquals([_najdorf, _position]));
    expect(find.text('Done'), findsNothing);
  });

  testWidgets('a light swipe action shows a contrasting delete icon', (
    tester,
  ) async {
    await _show(tester, light: true);
    final row = find.byKey(ValueKey('repertoire_row:${_lopez.id}'));
    final gesture = await tester.startGesture(tester.getCenter(row));
    await gesture.moveBy(const Offset(-40, 0));
    await gesture.moveBy(const Offset(-50, 0));
    await tester.pump();
    final icon = find.descendant(of: row, matching: find.byIcon(FIcons.trash2));
    expect(tester.widget<Icon>(icon).color, ChessColors.light.background);
    await gesture.cancel();
    await _settle(tester);
  });

  testWidgets(
    'left swipe removes past threshold, right swipe returns to Games',
    (tester) async {
      var games = 0;
      final removed = <RepertoireEntry>[];
      await _show(tester, onGames: () => games++, onRemove: removed.add);
      final row = find.byKey(ValueKey('repertoire_row:${_lopez.id}'));
      await tester.drag(row, const Offset(-65, 0));
      await _settle(tester);
      expect(removed, isEmpty);
      final center = tester.getCenter(row);
      final swipe = await tester.startGesture(center);
      await swipe.moveBy(const Offset(-140, 0));
      await tester.pump();
      final pinch = await tester.startGesture(center + const Offset(80, 0));
      await pinch.up();
      await swipe.up();
      await _settle(tester);
      expect(removed, isEmpty);
      await tester.dragFrom(
        Offset(371, tester.getCenter(row).dy),
        const Offset(-200, 0),
      );
      await _settle(tester);
      expect(removed, isEmpty);
      await tester.drag(row, const Offset(-165, 0));
      await _settle(tester);
      expect(removed, [_lopez]);
      expect(games, 0);
      await tester.drag(row, const Offset(260, 0));
      await _settle(tester);
      expect(games, 1);
      expect(removed, [_lopez]);
    },
  );
}
