import 'dart:async';
import 'package:chessever/desktop/widgets/collapsing_header.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:flutter/rendering.dart';
import 'package:chessever/repository/sqlite/app_database.dart';
import 'package:chessever/desktop/state/local_game_grid_layout.dart';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:forui/forui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'support/desktop_premium_test_overrides.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/services/local_chess_database_repository.dart';
import 'package:chessever/desktop/services/local_chess_file_scanner.dart';
import 'package:chessever/desktop/services/local_chess_game_filter.dart';
import 'package:chessever/desktop/services/local_opening_tree_builder.dart';
import 'package:chessever/desktop/services/operation_cancellation.dart';
import 'package:chessever/desktop/services/player_opening_tree_builder.dart';
import 'package:chessever/desktop/state/active_board_game.dart';
import 'package:chessever/desktop/state/desktop_tabs.dart';
import 'package:chessever/desktop/state/local_chess_library.dart';
import 'package:chessever/desktop/widgets/library/local_chess_files_view.dart';
import 'package:chessever/desktop/widgets/library/local_tree_action_button.dart';
import 'package:chessever/desktop/widgets/notation_opening_panel.dart';
import 'package:chessever/screens/chessboard/analysis/chess_game.dart';
import 'package:chessever/desktop/widgets/desktop_spinner.dart';

void main() {
  testWidgets('pending cache preview cannot become a truncated Board source', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final game = _localGame(
      id: 'preview',
      white: 'Preview',
      black: 'Opponent',
      sourcePath: '/tmp/view.pgn',
    );
    final source = _sourceWithGame(game, gameCount: 301);
    final pending = Completer<LocalChessGameQueryPage>();
    final repository = _FakeLocalChessDatabaseRepository(
      pageForQuery: (_) => pending.future,
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(_GridPreferences()),
          ...desktopPremiumTestOverrides,
          localChessDatabaseRepositoryProvider.overrideWithValue(repository),
        ],
        child: FTheme(
          data: FThemes.zinc.dark,
          child: FToaster(
            child: MaterialApp(
              home: Scaffold(
                body: LocalChessFilesView(
                  selectedPath: source.root.files.single.path,
                  onSelectPath: (_) {},
                  stateOverride: LocalChessLibraryState(
                    source: source,
                    selectedPath: source.root.files.single.path,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    final row = find.byKey(const ValueKey('local-game-table-preview'));
    await tester.tap(row);
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(row);
    await tester.pump(const Duration(milliseconds: 250));
    final c = ProviderScope.containerOf(
      tester.element(find.byType(LocalChessFilesView)),
    );
    expect(c.read(boardTabGameArgsByTabIdProvider), isEmpty);
    expect(
      find.text(
        'The full database list is still loading. Please try again shortly.',
      ),
      findsOneWidget,
    );
    // Opening a local game starts a 15s debug frame timing window.
    await tester.pump(const Duration(seconds: 16));
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('local grid gestures preserve sparse cells, order and geometry', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1900, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final game = _localGame(
      id: 'grid',
      sourcePath: '/tmp/view.pgn',
      white: 'Karo',
      black: '5.Vg4!?',
      metadataOverrides: {
        'WhiteElo': '',
        'BlackElo': '',
        'Event': '',
        'Date': '2020.02.24',
        'Annotator': 'Durarbayli Vasif',
      },
    );
    final source = _sourceWithGame(game, gameCount: 3);
    final repo = _FakeLocalChessDatabaseRepository(
      page: LocalChessGameQueryPage(
        games: [game],
        totalCount: 3,
        pageNumber: 0,
        pageSize: 200,
      ),
    );
    final db = _GridPreferences();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          localChessDatabaseRepositoryProvider.overrideWithValue(repo),
          localChessLibraryProvider.overrideWith(
            (ref) => LocalChessLibraryNotifier(),
          ),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: LocalChessFilesView(
              selectedPath: source.root.path,
              onSelectPath: (_) {},
              stateOverride: LocalChessLibraryState(
                source: source,
                selectedPath: source.root.path,
              ),
              onRefreshOverride: () async {},
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));
    final container = ProviderScope.containerOf(
      tester.element(find.byType(LocalChessFilesView)),
    );
    void geometry() {
      final tables = tester.widgetList<Table>(find.byType(Table)).toList();
      final headers = tables.first.children.single.children;
      for (final row in tables.skip(1)) {
        expect(row.children.single.children.length, headers.length);
        for (var i = 0; i < headers.length; i++) {
          final h = tester.getRect(find.byWidget(headers[i]));
          final r = tester.getRect(
            find.byWidget(row.children.single.children[i]),
          );
          expect(r.left, closeTo(h.left, .1));
          expect(r.width, closeTo(h.width, .1));
        }
      }
      expect(tester.takeException(), isNull);
    }

    expect(
      tester
          .getSize(
            find.byWidget(
              tester
                  .widget<Table>(find.byType(Table).first)
                  .children
                  .single
                  .children[3],
            ),
          )
          .width,
      greaterThanOrEqualTo(72),
    );
    expect(
      tester
          .getSize(find.byKey(const ValueKey('local-column-resizer-white')))
          .height,
      42,
    );
    expect(find.text('Durarbayli Vasif'), findsOneWidget);
    expect(find.text('5.Vg4!?'), findsOneWidget);
    geometry();
    for (final id in localGameGridColumns) {
      final handle = find.byKey(ValueKey('local-column-resizer-$id'));
      await tester.ensureVisible(handle);
      await tester.drag(handle, const Offset(35, 0));
      await tester.pump();
      geometry();
    }
    // A saved width is not an active resize. Real mouse enter/exit and
    // dragging outside the header must be the only edge highlights.
    Color edgeColor(String id) =>
        (tester
                    .widget<AnimatedContainer>(
                      find.descendant(
                        of: find.byKey(ValueKey('local-column-resizer-$id')),
                        matching: find.byType(AnimatedContainer),
                      ),
                    )
                    .decoration!
                as BoxDecoration)
            .color!;
    final whiteEdge = find.byKey(const ValueKey('local-column-resizer-white'));
    await tester.ensureVisible(whiteEdge);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: const Offset(1, 1));
    await tester.pumpAndSettle();
    expect(edgeColor('white'), kDividerColor);
    await mouse.moveTo(tester.getCenter(whiteEdge));
    await tester.pumpAndSettle();
    expect(edgeColor('white'), kPrimaryColor);
    expect(edgeColor('black'), kDividerColor);
    await mouse.moveTo(const Offset(1, 1));
    await tester.pumpAndSettle();
    expect(edgeColor('white'), kDividerColor);
    await mouse.down(tester.getCenter(whiteEdge));
    await mouse.moveBy(const Offset(30, 0));
    await tester.pump();
    await mouse.moveBy(const Offset(20, 80));
    await tester.pumpAndSettle();
    expect(edgeColor('white'), kPrimaryColor);
    await mouse.up();
    await tester.pumpAndSettle();
    expect(edgeColor('white'), kDividerColor);
    await mouse.removePointer();
    final queriesBefore = repo.queries.length;
    await tester.ensureVisible(find.text('WHITE'));
    final from = tester.getCenter(find.text('WHITE'));
    final to = tester.getCenter(find.text('BLACK'));
    await tester.dragFrom(from, to - from);
    await tester.pump();
    expect(
      container.read(localGameGridLayoutProvider).order.indexOf('white'),
      greaterThan(
        container.read(localGameGridLayoutProvider).order.indexOf('black'),
      ),
    );
    expect(repo.queries.length, queriesBefore, reason: 'drag must not sort');
    geometry();
    // Put Date before Opening, as in the reported customized layout.
    await tester.dragFrom(
      tester.getCenter(find.text('DATE')),
      tester.getCenter(find.text('OPENING')) -
          tester.getCenter(find.text('DATE')),
    );
    await tester.pump();
    geometry();
    double glyphX(Finder text) {
      final paragraph = tester.renderObject<RenderParagraph>(
        find.descendant(of: text, matching: find.byType(RichText)).first,
      );
      return paragraph
          .localToGlobal(
            paragraph
                .getBoxesForSelection(
                  const TextSelection(baseOffset: 0, extentOffset: 1),
                )
                .first
                .toRect()
                .topLeft,
          )
          .dx;
    }

    final dateX = glyphX(find.text('2020.02.24'));
    final headerX = glyphX(find.text('DATE'));
    final openingX = glyphX(find.text('OPENING'));
    expect(dateX, closeTo(headerX, .5)); // Header letter spacing adds .2px.
    final dateEdge = find.byKey(const ValueKey('local-column-resizer-date'));
    await tester.drag(dateEdge, const Offset(150, 0));
    await tester.pumpAndSettle();
    expect(glyphX(find.text('2020.02.24')), closeTo(dateX, .1));
    expect(glyphX(find.text('DATE')), closeTo(headerX, .1));
    expect(glyphX(find.text('OPENING')), greaterThan(openingX + 100));
    await tester.tap(find.text('DATE'));
    await tester.pumpAndSettle();
    expect(tester.widget<Text>(find.text('DATE')).style!.color, kPrimaryColor);
    expect(tester.widget<Text>(find.text('#')).style!.color, kLightGreyColor);
    expect(find.byIcon(Icons.arrow_drop_down), findsOneWidget);
    expect(
      tester.widget<Icon>(find.byIcon(Icons.arrow_drop_down)).color,
      kPrimaryColor,
    );
    await tester.tap(find.text('DATE'));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.arrow_drop_up), findsOneWidget);
    expect(find.byIcon(Icons.arrow_drop_down), findsNothing);
    await tester.tap(find.text('WHITE'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<Text>(find.text('DATE')).style!.color,
      kLightGreyColor,
    );
    expect(tester.widget<Text>(find.text('WHITE')).style!.color, kPrimaryColor);
    expect(find.byIcon(Icons.arrow_drop_up), findsOneWidget);
    geometry();
    final handle = find.byKey(const ValueKey('local-column-resizer-white'));
    await tester.ensureVisible(handle);
    await tester.tap(handle);
    await tester.pump(const Duration(milliseconds: 60));
    await tester.tap(handle);
    await tester.pump();
    expect(
      container.read(localGameGridLayoutProvider).widths['white'],
      lessThan(200),
    );
    geometry();
    await tester.tap(find.text('Columns'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Event'));
    await tester.pumpAndSettle();
    expect(find.text('EVENT'), findsNothing);
    geometry();
    tester.view.physicalSize = const Size(700, 900);
    await tester.pump();
    await tester.ensureVisible(find.text('ANNOTATOR'));
    await tester.pump();
    geometry();
    expect(tester.getRect(find.text('ANNOTATOR')).right, lessThan(701));
    final saved = LocalGameGridLayout.fromJson(db.value);
    expect(saved.hidden, contains('event'));
    expect(
      saved.widths['white'],
      container.read(localGameGridLayoutProvider).widths['white'],
    );
    final mountedGrid = tester.widget<ProviderScope>(
      find.byType(ProviderScope).first,
    );
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(mountedGrid);
    await tester.pumpAndSettle();
    final reopened = ProviderScope.containerOf(
      tester.element(find.byType(LocalChessFilesView)),
    );
    expect(reopened.read(localGameGridLayoutProvider).order, saved.order);
    expect(reopened.read(localGameGridLayoutProvider).widths, saved.widths);
    expect(reopened.read(localGameGridLayoutProvider).hidden, saved.hidden);
    expect(edgeColor('date'), kDividerColor);
    geometry();
    await tester.tap(find.text('Columns'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Reset columns'));
    await tester.pumpAndSettle();
    expect(
      reopened.read(localGameGridLayoutProvider).order,
      localGameGridColumns,
    );
    expect(reopened.read(localGameGridLayoutProvider).widths, isEmpty);
    expect(find.text('EVENT'), findsOneWidget);
    geometry();
  });

  test('header-only player games preserve Overview filters without SQLite', () {
    final game = _localGame(
      id: 'direct-filter',
      white: 'Hikaru',
      black: 'Opponent',
      sourcePath: '/tmp/direct.pgn',
      metadataOverrides: const <String, String>{
        'WhiteFideId': '2016192',
        'Result': '1-0',
        'Site': 'https://chess.com/game/1',
        'TimeControl': '180+2',
        'ECO': 'B90',
      },
    );
    const fideId = '2016192';
    const aliases = <String>['Hikaru Nakamura', 'Hikaru'];

    expect(
      localChessGameMatchesFilter(
        game,
        localChessGameFilterFromOverview(
          const PlayerOverviewFilterRequest(
            facet: PlayerOverviewFilterFacet.wins,
          ),
        ),
        playerFideId: fideId,
        playerAliases: aliases,
      ),
      isTrue,
    );
    expect(
      localChessGameMatchesFilter(
        game,
        localChessGameFilterFromOverview(
          const PlayerOverviewFilterRequest(
            facet: PlayerOverviewFilterFacet.asBlack,
          ),
        ),
        playerFideId: fideId,
        playerAliases: aliases,
      ),
      isFalse,
    );
    expect(
      localChessGameMatchesFilter(
        game,
        localChessGameFilterFromOverview(
          const PlayerOverviewFilterRequest(
            facet: PlayerOverviewFilterFacet.timeControl,
            timeControlCategory: 'blitz',
          ),
        ),
        playerFideId: fideId,
        playerAliases: aliases,
      ),
      isTrue,
    );
  });

  testWidgets('selected local database renders repository-backed game rows', (
    tester,
  ) async {
    final fallbackGame = _localGame(
      id: 'fallback',
      white: 'Hou, Yifan',
      black: 'Gukesh, D',
      sourcePath: '/tmp/view.pgn',
    );
    final databaseGame = _localGame(
      id: 'database',
      white: 'Database Only',
      black: 'Gukesh, D',
      sourcePath: '/tmp/view.pgn',
    );
    final source = _sourceWithGame(fallbackGame, gameCount: 42);
    final repository = _FakeLocalChessDatabaseRepository(
      page: LocalChessGameQueryPage(
        games: <LocalChessGame>[databaseGame],
        totalCount: 1,
        pageNumber: 0,
        pageSize: 1,
      ),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(_GridPreferences()),
          localChessDatabaseRepositoryProvider.overrideWithValue(repository),
          localChessLibraryProvider.overrideWith(
            (ref) => LocalChessLibraryNotifier(),
          ),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 1100,
              height: 700,
              child: LocalChessFilesView(
                selectedPath: source.root.path,
                onSelectPath: (_) {},
                showLatestGamesFirst: true,
                stateOverride: LocalChessLibraryState(
                  source: source,
                  selectedPath: source.root.path,
                ),
                onRefreshOverride: () async {},
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(repository.queries, hasLength(1));
    expect(repository.queries.single.search, isEmpty);
    expect(repository.queries.single.sortBy, LocalChessGameSortField.date);
    expect(
      repository.queries.single.sortDirection,
      LocalChessGameSortDirection.desc,
    );
    expect(repository.queries.single.pageSize, 200);
    expect(find.byIcon(Icons.unfold_more_rounded), findsNothing);
    expect(find.byIcon(Icons.arrow_upward_rounded), findsNothing);
    expect(find.byIcon(Icons.arrow_downward_rounded), findsNothing);
    expect(
      find.byKey(const ValueKey<String>('local-column-resizer-date')),
      findsOneWidget,
    );
    expect(find.text('ANNOTATOR'), findsOneWidget);
    // Every formerly flexible column must keep the header and rows aligned.
    for (final name in ['white', 'black', 'event', 'opening']) {
      final handle = find.byKey(ValueKey('local-column-resizer-$name'));
      await tester.ensureVisible(handle);
      await tester.drag(handle, const Offset(75, 0));
      await tester.pump();
      final tables = find.byType(Table);
      final header = tester.getRect(tables.first);
      final row = tester.getRect(tables.at(1));
      expect(header.left, closeTo(row.left, 0.1));
      expect(header.width, closeTo(row.width, 0.1));
    }

    // Local PGN player labels retain their source spelling.
    expect(find.text('Database Only'), findsOneWidget);
    expect(find.text('Hou, Yifan'), findsNothing);

    await tester.ensureVisible(find.text('WHITE'));
    await tester.tap(find.text('WHITE'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(repository.queries.last.sortBy, LocalChessGameSortField.white);
    expect(
      repository.queries.last.sortDirection,
      LocalChessGameSortDirection.asc,
    );

    await tester.ensureVisible(find.text('DATE'));
    await tester.tap(find.text('DATE'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(repository.queries.last.sortBy, LocalChessGameSortField.date);
    expect(
      repository.queries.last.sortDirection,
      LocalChessGameSortDirection.desc,
    );

    await tester.enterText(find.byType(TextField), 'database only');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(repository.queries.last.search, 'database only');
    expect(find.text('Database Only'), findsOneWidget);
    expect(find.text('1 / 42 entries'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 250));
  });

  testWidgets('Shift-click selects an inclusive local database range', (
    tester,
  ) async {
    final games = List<LocalChessGame>.generate(
      3,
      (index) => _localGame(
        id: 'database-$index',
        white: 'Database Player $index',
        black: 'Opponent $index',
        sourcePath: '/tmp/view.pgn',
        indexInFile: index,
      ),
    );
    final source = _sourceWithGame(games.first, gameCount: games.length);
    final repository = _FakeLocalChessDatabaseRepository(
      page: LocalChessGameQueryPage(
        games: games,
        totalCount: games.length,
        pageNumber: 0,
        pageSize: games.length,
      ),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(_GridPreferences()),
          localChessDatabaseRepositoryProvider.overrideWithValue(repository),
          localChessLibraryProvider.overrideWith(
            (ref) => LocalChessLibraryNotifier(),
          ),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 1100,
              height: 700,
              child: LocalChessFilesView(
                selectedPath: source.root.path,
                onSelectPath: (_) {},
                stateOverride: LocalChessLibraryState(
                  source: source,
                  selectedPath: source.root.path,
                ),
                onRefreshOverride: () async {},
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    final firstRow = find.byKey(
      const ValueKey<String>('local-game-table-database-0'),
    );
    final middleRow = find.byKey(
      const ValueKey<String>('local-game-table-database-1'),
    );
    final lastRow = find.byKey(
      const ValueKey<String>('local-game-table-database-2'),
    );
    tester
        .widget<GestureDetector>(
          find.descendant(of: firstRow, matching: find.byType(GestureDetector)),
        )
        .onTapDown!(TapDownDetails());
    await tester.pump();
    expect((tester.widget(firstRow) as dynamic).selected, isTrue);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    expect(
      HardwareKeyboard.instance.logicalKeysPressed,
      contains(LogicalKeyboardKey.shiftLeft),
    );
    tester
        .widget<GestureDetector>(
          find.descendant(of: lastRow, matching: find.byType(GestureDetector)),
        )
        .onTapDown!(TapDownDetails());
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pump();

    expect((tester.widget(firstRow) as dynamic).selected, isTrue);
    expect((tester.widget(middleRow) as dynamic).selected, isTrue);
    expect((tester.widget(lastRow) as dynamic).selected, isTrue);
  });

  testWidgets('Ctrl-click additively selects local database rows', (
    tester,
  ) async {
    final games = List<LocalChessGame>.generate(
      3,
      (index) => _localGame(
        id: 'database-$index',
        white: 'Database Player $index',
        black: 'Opponent $index',
        sourcePath: '/tmp/view.pgn',
        indexInFile: index,
      ),
    );
    final source = _sourceWithGame(games.first, gameCount: games.length);
    final repository = _FakeLocalChessDatabaseRepository(
      page: LocalChessGameQueryPage(
        games: games,
        totalCount: games.length,
        pageNumber: 0,
        pageSize: games.length,
      ),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(_GridPreferences()),
          localChessDatabaseRepositoryProvider.overrideWithValue(repository),
          localChessLibraryProvider.overrideWith(
            (ref) => LocalChessLibraryNotifier(),
          ),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 1100,
              height: 700,
              child: LocalChessFilesView(
                selectedPath: source.root.path,
                onSelectPath: (_) {},
                stateOverride: LocalChessLibraryState(
                  source: source,
                  selectedPath: source.root.path,
                ),
                onRefreshOverride: () async {},
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    Finder row(String id) =>
        find.byKey(ValueKey<String>('local-game-table-$id'));
    void tapRow(Finder finder) {
      tester
          .widget<GestureDetector>(
            find.descendant(of: finder, matching: find.byType(GestureDetector)),
          )
          .onTapDown!(TapDownDetails());
    }

    final firstRow = row('database-0');
    final middleRow = row('database-1');
    final lastRow = row('database-2');
    tapRow(firstRow);
    await tester.pump();

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    tapRow(lastRow);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();

    expect((tester.widget(firstRow) as dynamic).selected, isTrue);
    expect((tester.widget(middleRow) as dynamic).selected, isFalse);
    expect((tester.widget(lastRow) as dynamic).selected, isTrue);
  });

  testWidgets('idle large jump resolves both sides of page boundary', (
    tester,
  ) async {
    final source = _sourceWithGame(
      _localGame(
        id: 'fallback',
        white: 'Fallback',
        black: 'Player',
        sourcePath: '/tmp/view.pgn',
      ),
      gameCount: 2691,
    );
    final pending = <int, Completer<LocalChessGameQueryPage>>{};
    LocalChessGameQueryPage page(int number) => LocalChessGameQueryPage(
      games: List.generate((2691 - number * 200).clamp(0, 200), (i) {
        final index = number * 200 + i;
        return _localGame(
          id: 'database-$index',
          white: 'Database $index',
          black: 'Player',
          sourcePath: '/tmp/view.pgn',
          indexInFile: index,
        );
      }),
      totalCount: 2691,
      pageNumber: number,
      pageSize: 200,
    );
    final repository = _FakeLocalChessDatabaseRepository(
      pageForQuery: (q) {
        if (q.pageNumber == 0) return page(0);
        return pending
            .putIfAbsent(q.pageNumber, Completer<LocalChessGameQueryPage>.new)
            .future;
      },
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(_GridPreferences()),
          localChessDatabaseRepositoryProvider.overrideWithValue(repository),
          localChessLibraryProvider.overrideWith(
            (ref) => LocalChessLibraryNotifier(),
          ),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: LocalChessFilesView(
              selectedPath: source.root.path,
              onSelectPath: (_) {},
              stateOverride: LocalChessLibraryState(
                source: source,
                selectedPath: source.root.path,
              ),
              onRefreshOverride: () async {},
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    final scroll = tester.state<ScrollableState>(
      find.descendant(
        of: find.byKey(const ValueKey('local-games-table-list')),
        matching: find.byType(Scrollable),
      ),
    );
    scroll.position.jumpTo(1995 * 44);
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 20));
    }
    expect(
      pending.keys,
      containsAll([9, 10]),
      reason:
          'every visible page must be requested, not just last itemBuilder callback',
    );
    pending[10]!.complete(page(10));
    await tester.pump();
    pending[9]!.complete(page(9));
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 20));
    }
    expect(
      find.byKey(const ValueKey('local-game-table-database-2000')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('local-game-table-database-1995')),
      findsOneWidget,
    );
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('rapid jumps errors retry and sort reject stale completions', (
    tester,
  ) async {
    final source = _sourceWithGame(
      _localGame(
        id: 'fallback',
        white: 'Fallback',
        black: 'Player',
        sourcePath: '/tmp/view.pgn',
      ),
      gameCount: 2691,
    );
    final pending = <String, Completer<LocalChessGameQueryPage>>{};
    String key(_QueryCall q) =>
        '${q.sortBy.name}-${q.sortDirection.name}-${q.pageNumber}';
    LocalChessGameQueryPage page(int number, String prefix) =>
        LocalChessGameQueryPage(
          games: List.generate((2691 - number * 200).clamp(0, 200), (i) {
            final index = number * 200 + i;
            return _localGame(
              id: '$prefix-$index',
              white: '$prefix $index',
              black: 'Player',
              sourcePath: '/tmp/view.pgn',
              indexInFile: index,
            );
          }),
          totalCount: 2691,
          pageNumber: number,
          pageSize: 200,
        );
    final repository = _FakeLocalChessDatabaseRepository(
      pageForQuery: (q) {
        if (q.pageNumber == 0) return page(0, q.sortBy.name);
        return pending
            .putIfAbsent(key(q), Completer<LocalChessGameQueryPage>.new)
            .future;
      },
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(_GridPreferences()),
          localChessDatabaseRepositoryProvider.overrideWithValue(repository),
          localChessLibraryProvider.overrideWith(
            (ref) => LocalChessLibraryNotifier(),
          ),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: LocalChessFilesView(
              selectedPath: source.root.path,
              onSelectPath: (_) {},
              stateOverride: LocalChessLibraryState(
                source: source,
                selectedPath: source.root.path,
              ),
              onRefreshOverride: () async {},
            ),
          ),
        ),
      ),
    );
    Future<void> frames() async {
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 20));
      }
    }

    await frames();
    ScrollPosition position() =>
        tester
            .state<ScrollableState>(
              find.descendant(
                of: find.byKey(const ValueKey('local-games-table-list')),
                matching: find.byType(Scrollable),
              ),
            )
            .position;
    position().jumpTo(650 * 44);
    await frames();
    position().jumpTo(1250 * 44);
    await frames();
    position().jumpTo(2010 * 44);
    await frames();
    expect(
      pending.keys,
      containsAll(['originalOrder-asc-3', 'originalOrder-asc-6']),
    );
    pending['originalOrder-asc-3']!.complete(page(3, 'originalOrder'));
    await frames();
    expect(pending.keys, contains('originalOrder-asc-10'));
    pending
        .remove('originalOrder-asc-10')!
        .completeError(StateError('read failed'));
    await frames();
    expect(find.text('Retry'), findsWidgets);
    final callsBeforeRetry = repository.queries.length;
    await frames();
    expect(repository.queries.length, callsBeforeRetry);
    await tester.tap(find.text('Retry').first);
    await frames();
    pending['originalOrder-asc-10']!.complete(page(10, 'originalOrder'));
    await frames();
    expect(
      find.byKey(const ValueKey('local-game-table-originalOrder-2010')),
      findsOneWidget,
    );
    await tester.tap(find.text('ELO W'));
    await frames();
    // The old page 6 fails after the new sort has already published.
    pending['originalOrder-asc-6']!.completeError(StateError('obsolete'));
    await frames();
    expect(find.text('Retry'), findsNothing);
    expect(repository.queries.last.sortBy, LocalChessGameSortField.whiteElo);
    position().jumpTo(2010 * 44);
    await frames();
    final currentKey = pending.keys.firstWhere(
      (k) => k.startsWith('whiteElo-') && k.endsWith('-10'),
    );
    pending[currentKey]!.complete(page(10, 'whiteElo'));
    await frames();
    expect(
      find.byKey(const ValueKey('local-game-table-whiteElo-2010')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('local-game-table-originalOrder-2010')),
      findsNothing,
    );
    // Sort direction flips with old pages in flight, then unmount safely.
    position().jumpTo(650 * 44);
    await frames();
    await tester.tap(find.text('ELO W'));
    await frames();
    for (final c in pending.values.where((c) => !c.isCompleted)) {
      c.completeError(StateError('late'));
    }
    await tester.pumpWidget(const SizedBox.shrink());
    await frames();
    expect(tester.takeException(), isNull);
  });

  testWidgets('selected local database exposes its full virtual scroll range', (
    tester,
  ) async {
    final source = _sourceWithGame(
      _localGame(
        id: 'fallback',
        white: 'Fallback',
        black: 'Player',
        sourcePath: '/tmp/view.pgn',
      ),
      gameCount: 2500,
    );
    final repository = _FakeLocalChessDatabaseRepository(
      pageForQuery: (query) {
        final start = query.pageNumber * query.pageSize;
        final count = (2500 - start).clamp(0, query.pageSize);
        return LocalChessGameQueryPage(
          games: List<LocalChessGame>.generate(count, (i) {
            final index = start + i;
            return _localGame(
              id: 'database-$index',
              white: 'Database $index',
              black: 'Player',
              sourcePath: '/tmp/view.pgn',
              indexInFile: index,
            );
          }),
          totalCount: 2500,
          pageNumber: query.pageNumber,
          pageSize: query.pageSize,
        );
      },
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(_GridPreferences()),
          localChessDatabaseRepositoryProvider.overrideWithValue(repository),
          localChessLibraryProvider.overrideWith(
            (ref) => LocalChessLibraryNotifier(),
          ),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 1100,
              height: 700,
              child: LocalChessFilesView(
                selectedPath: source.root.path,
                onSelectPath: (_) {},
                stateOverride: LocalChessLibraryState(
                  source: source,
                  selectedPath: source.root.path,
                ),
                onRefreshOverride: () async {},
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(repository.queries.single.pageSize, 200);
    expect(repository.queries.single.pageNumber, 0);
    expect(find.text('Load more'), findsNothing);
    expect(find.text('2500 entries'), findsWidgets);

    final tableScrollable = tester.state<ScrollableState>(
      find.descendant(
        of: find.byKey(const ValueKey('local-games-table-list')),
        matching: find.byType(Scrollable),
      ),
    );
    tableScrollable.position.jumpTo(tableScrollable.position.maxScrollExtent);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump(const Duration(milliseconds: 250));

    expect(repository.queries.last.pageNumber, 12);
    expect(repository.queries.last.pageSize, 200);
    expect(find.text('Load more'), findsNothing);
    expect(find.text('2500 entries'), findsWidgets);

    // Scrolled to the end, the header has folded into its bar; the bar's
    // search button brings the search field back.
    await tester.tap(find.byKey(const ValueKey('collapsed-header-search')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'database 2');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(repository.queries.last.search, 'database 2');
    expect(repository.queries.last.pageNumber, 0);
    expect(repository.queries.last.pageSize, 200);
  });

  testWidgets(
    'local database header folds into a bar with search and Filters while the table scrolls',
    (tester) async {
      final source = _sourceWithGame(
        _localGame(
          id: 'fallback',
          white: 'Fallback',
          black: 'Player',
          sourcePath: '/tmp/view.pgn',
        ),
        gameCount: 300,
      );
      final repository = _FakeLocalChessDatabaseRepository(
        pageForQuery: (query) {
          final start = query.pageNumber * query.pageSize;
          final count = (300 - start).clamp(0, query.pageSize);
          return LocalChessGameQueryPage(
            games: List<LocalChessGame>.generate(count, (i) {
              final index = start + i;
              return _localGame(
                id: 'database-$index',
                white: 'Database $index',
                black: 'Player',
                sourcePath: '/tmp/view.pgn',
                indexInFile: index,
              );
            }),
            totalCount: 300,
            pageNumber: query.pageNumber,
            pageSize: query.pageSize,
          );
        },
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appDatabaseProvider.overrideWithValue(_GridPreferences()),
            localChessDatabaseRepositoryProvider.overrideWithValue(repository),
            localChessLibraryProvider.overrideWith(
              (ref) => LocalChessLibraryNotifier(),
            ),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 1100,
                height: 700,
                child: LocalChessFilesView(
                  selectedPath: source.root.path,
                  onSelectPath: (_) {},
                  stateOverride: LocalChessLibraryState(
                    source: source,
                    selectedPath: source.root.path,
                  ),
                  onRefreshOverride: () async {},
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      final list = find.byKey(const ValueKey('local-games-table-list'));
      CollapsingHeaderPhase phase() =>
          CollapsingHeaderController.maybeOf(tester.element(list))!.phase;
      final barFilters = find.byKey(
        const ValueKey<String>('local-chess-files-bar-filter-button'),
      );
      expect(find.byType(CollapsingHeaderLayout), findsOneWidget);
      expect(phase(), CollapsingHeaderPhase.expanded);
      expect(barFilters, findsNothing);
      final openTop = tester.getTopLeft(list).dy;

      final table = tester.state<ScrollableState>(
        find.descendant(of: list, matching: find.byType(Scrollable)),
      );
      table.position.jumpTo(600);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(phase(), CollapsingHeaderPhase.collapsed);
      expect(barFilters.hitTestable(), findsOneWidget);
      expect(
        find.byKey(const ValueKey('collapsed-header-search')).hitTestable(),
        findsOneWidget,
      );
      // The table gains the room the header and search row gave up.
      expect(tester.getTopLeft(list).dy, lessThan(openTop - 30));

      table.position.jumpTo(0);
      await tester.pump();
      await tester.pumpAndSettle();
      expect(phase(), CollapsingHeaderPhase.expanded);
      expect(barFilters, findsNothing);
    },
  );

  testWidgets(
    'Tree button opens a board tab scoped to the local database tree',
    (tester) async {
      final index = _usableTreeIndex();
      final source = _sourceWithGame(
        _localGame(
          id: 'database',
          white: 'Database Only',
          black: 'Gukesh, D',
          sourcePath: '/tmp/view.pgn',
        ),
        gameCount: 1,
        openingTreeIndex: index,
      );
      final repository = _FakeLocalChessDatabaseRepository(
        page: LocalChessGameQueryPage(
          games: source.root.files.single.games,
          totalCount: 1,
          pageNumber: 0,
          pageSize: 200,
        ),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appDatabaseProvider.overrideWithValue(_GridPreferences()),
            localChessDatabaseRepositoryProvider.overrideWithValue(repository),
            localChessLibraryProvider.overrideWith(
              (ref) => LocalChessLibraryNotifier(),
            ),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 1100,
                height: 700,
                child: LocalChessFilesView(
                  selectedPath: source.root.path,
                  onSelectPath: (_) {},
                  stateOverride: LocalChessLibraryState(
                    source: source,
                    selectedPath: source.root.path,
                  ),
                  onRefreshOverride: () async {},
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.text('Tree'), findsOneWidget);
      await tester.tap(find.text('Tree'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));

      final container = ProviderScope.containerOf(
        tester.element(find.byType(LocalChessFilesView)),
        listen: false,
      );
      final tabs = container.read(desktopTabsProvider);
      final activeId = tabs.activeId!;
      expect(tabs.active!.kind, TabKind.board);
      expect(tabs.active!.title, 'view.pgn Tree');
      final args = container.read(boardTabGameArgsByTabIdProvider)[activeId]!;
      expect(args.localOpeningTreeIndex, isNot(same(index)));
      expect(args.localOpeningTreeIndex!.treeId, index.treeId);
      expect(args.localOpeningTreeIndex!.playerId, index.playerId);
      expect(args.localOpeningTreeIndex!.positionCount, index.positionCount);
      expect(
        args.localOpeningTreeIndex!.downloadedGameCount,
        index.downloadedGameCount,
      );
      expect(args.localOpeningTreeIndex!.nodesById, isEmpty);
      expect(args.localOpeningTreeIndex!.nodesByFenKey, isEmpty);
      expect(args.localOpeningTreeIndex!.gamesByFen, isEmpty);
      expect(args.localOpeningTreeIndex!.gameRowsById, isEmpty);
      expect(args.localOpeningTreeTitle, 'view.pgn');
      expect(container.read(rightRailActivePageProvider(activeId)), 1);
    },
  );

  testWidgets('Tree button builds when the cached local tree index is empty', (
    tester,
  ) async {
    final source = _sourceWithGame(
      _localGame(
        id: 'database',
        white: 'Database Only',
        black: 'Gukesh, D',
        sourcePath: '/tmp/view.pgn',
      ),
      gameCount: 1,
      openingTreeIndex: const PlayerOpeningTreeIndex.empty(),
    );
    final repository = _FakeLocalChessDatabaseRepository(
      page: LocalChessGameQueryPage(
        games: source.root.files.single.games,
        totalCount: 1,
        pageNumber: 0,
        pageSize: 200,
      ),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(_GridPreferences()),
          localChessDatabaseRepositoryProvider.overrideWithValue(repository),
          localChessLibraryProvider.overrideWith(
            (ref) => LocalChessLibraryNotifier(),
          ),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 1100,
              height: 700,
              child: LocalChessFilesView(
                selectedPath: source.root.path,
                onSelectPath: (_) {},
                stateOverride: LocalChessLibraryState(
                  source: source,
                  selectedPath: source.root.path,
                ),
                onRefreshOverride: () async {},
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.text('Build Tree'), findsOneWidget);
    expect(find.text('Tree'), findsNothing);

    await tester.tap(find.text('Build Tree'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));

    final container = ProviderScope.containerOf(
      tester.element(find.byType(LocalChessFilesView)),
      listen: false,
    );
    expect(container.read(boardTabGameArgsByTabIdProvider), isEmpty);
  });

  testWidgets('opening a local PGN row carries title flag and FIDE metadata', (
    tester,
  ) async {
    final index = _usableTreeIndex();
    final source = _sourceWithGame(
      _localGame(
        id: 'metadata-game',
        white: 'Metadata White',
        black: 'Metadata Black',
        sourcePath: '/tmp/view.pgn',
        metadataOverrides: const <String, String>{
          'WhiteCountry': 'NOR',
          'BlackTeamCountry': 'USA',
          'WhiteTitle': 'GM',
          'BlackTitle': 'IM',
          'WhiteFideId': '1503014',
          'BlackFideId': '2016192',
          'CustomHeader': 'Preserved',
        },
      ),
      gameCount: 1,
      openingTreeIndex: index,
    );
    final repository = _FakeLocalChessDatabaseRepository(
      page: LocalChessGameQueryPage(
        games: source.root.files.single.games,
        totalCount: 1,
        pageNumber: 0,
        pageSize: 200,
      ),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(_GridPreferences()),
          localChessDatabaseRepositoryProvider.overrideWithValue(repository),
          localChessLibraryProvider.overrideWith(
            (ref) => LocalChessLibraryNotifier(),
          ),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 1100,
              height: 700,
              child: LocalChessFilesView(
                selectedPath: source.root.path,
                onSelectPath: (_) {},
                stateOverride: LocalChessLibraryState(
                  source: source,
                  selectedPath: source.root.path,
                ),
                onRefreshOverride: () async {},
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    final rowFinder = find.text('Metadata White');
    expect(rowFinder, findsOneWidget);
    await tester.tap(rowFinder);
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(rowFinder);
    await tester.pump(const Duration(milliseconds: 250));

    final container = ProviderScope.containerOf(
      tester.element(find.byType(LocalChessFilesView)),
      listen: false,
    );
    final tabs = container.read(desktopTabsProvider);
    final activeId = tabs.activeId!;
    expect(tabs.active!.kind, TabKind.board);
    final args = container.read(boardTabGameArgsByTabIdProvider)[activeId]!;
    expect(args.whiteFederation, 'NOR');
    expect(args.blackFederation, 'USA');
    expect(args.whiteTitle, 'GM');
    expect(args.blackTitle, 'IM');
    expect(args.whiteFideId, 1503014);
    expect(args.blackFideId, 2016192);
    expect(args.databaseGames.single.whiteFederation, 'NOR');
    expect(args.databaseGames.single.blackFederation, 'USA');
    expect(args.pgn, contains('[CustomHeader "Preserved"]'));
    expect(args.localOpeningTreeIndex, isNot(same(index)));
    expect(args.localOpeningTreeIndex!.treeId, index.treeId);
    expect(args.localOpeningTreeIndex!.nodesById, isEmpty);
    expect(args.localOpeningTreeIndex!.gameRowsById, isEmpty);
    // Finish the debug frame timing window before teardown.
    await tester.pump(const Duration(seconds: 16));
  });

  testWidgets(
    'database workspace shows live tree progress and can stop the build',
    (tester) async {
      final source = _sourceWithGame(
        _localGame(
          id: 'database',
          white: 'Database Only',
          black: 'Gukesh, D',
          sourcePath: '/tmp/view.pgn',
        ),
        gameCount: 1,
      );
      final releaseBuild = Completer<void>();
      final repository = _HoldingTreeBuildRepository(
        page: LocalChessGameQueryPage(
          games: source.root.files.single.games,
          totalCount: 1,
          pageNumber: 0,
          pageSize: 200,
        ),
        releaseBuild: releaseBuild,
      );
      final notifier = _SeededLocalChessLibraryNotifier(
        source: source,
        repository: repository,
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appDatabaseProvider.overrideWithValue(_GridPreferences()),
            // Building an opening tree is Premium.
            ...desktopPremiumTestOverrides,
            localChessDatabaseRepositoryProvider.overrideWithValue(repository),
            localChessLibraryProvider.overrideWith((ref) => notifier),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 1100,
                height: 700,
                child: LocalChessFilesView(
                  selectedPath: source.root.path,
                  onSelectPath: (_) {},
                  stateOverride: LocalChessLibraryState(
                    source: source,
                    selectedPath: source.root.path,
                  ),
                  onRefreshOverride: () async {},
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      await tester.tap(find.text('Build Tree'));
      await tester.pump();

      expect(find.text('Tree 0%'), findsOneWidget);
      expect(find.byType(DesktopSpinner), findsOneWidget);

      await tester.tap(find.text('Tree 0%'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.text('Build Tree'), findsOneWidget);
      expect(repository.buildWasCanceled, isTrue);
      if (!releaseBuild.isCompleted) releaseBuild.complete();
    },
  );

  testWidgets('tree cache check cannot accidentally start a rebuild', (
    tester,
  ) async {
    var built = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: LocalTreeActionButton(
            checkingCache: true,
            onBuild: () => built = true,
          ),
        ),
      ),
    );

    expect(find.text('Tree'), findsOneWidget);
    expect(find.byType(DesktopSpinner), findsOneWidget);
    await tester.tap(find.byType(LocalTreeActionButton));
    await tester.pump(const Duration(seconds: 1));
    expect(built, isFalse);
  });
}

class _FakeLocalChessDatabaseRepository extends LocalChessDatabaseRepository {
  _FakeLocalChessDatabaseRepository({this.page, this.pageForQuery})
    : super(database: () async => throw UnsupportedError('unused'));

  final LocalChessGameQueryPage? page;
  final FutureOr<LocalChessGameQueryPage> Function(_QueryCall query)?
  pageForQuery;
  final List<_QueryCall> queries = <_QueryCall>[];

  @override
  Future<LocalChessGameQueryPage?> localDatabaseGamesPage({
    required String databasePath,
    String search = '',
    LocalChessGameSortField sortBy = LocalChessGameSortField.originalOrder,
    LocalChessGameSortDirection sortDirection = LocalChessGameSortDirection.asc,
    LocalChessGameFilter? filter,
    String? playerFideId,
    List<String> playerAliases = const <String>[],
    required int pageNumber,
    required int pageSize,
  }) async {
    final query = _QueryCall(
      databasePath: databasePath,
      search: search,
      sortBy: sortBy,
      sortDirection: sortDirection,
      pageNumber: pageNumber,
      pageSize: pageSize,
    );
    queries.add(query);
    final response = pageForQuery?.call(query) ?? page;
    if (response == null) {
      throw StateError('No fake local database page configured.');
    }
    return response;
  }
}

class _HoldingTreeBuildRepository extends _FakeLocalChessDatabaseRepository {
  _HoldingTreeBuildRepository({
    required super.page,
    required this.releaseBuild,
  });

  final Completer<void> releaseBuild;
  bool buildWasCanceled = false;

  @override
  Future<LocalChessOpeningTreeRebuildResult?> rebuildOpeningTreeFromPgnFile({
    required String databasePath,
    void Function(LocalChessScanProgress progress)? onProgress,
    OperationCancellationToken? cancellationToken,
  }) async {
    try {
      await Future.any<void>([
        releaseBuild.future,
        if (cancellationToken != null) cancellationToken.whenCanceled,
      ]);
      cancellationToken?.throwIfCanceled();
      return LocalChessOpeningTreeRebuildResult(
        index: _usableTreeIndex(),
        skippedGames: 0,
      );
    } catch (error) {
      if (isOperationCanceled(error)) buildWasCanceled = true;
      rethrow;
    }
  }
}

class _SeededLocalChessLibraryNotifier extends LocalChessLibraryNotifier {
  _SeededLocalChessLibraryNotifier({
    required LocalChessSource source,
    required LocalChessDatabaseRepository repository,
  }) : super(localDatabaseRepository: repository) {
    state = LocalChessLibraryState(
      source: source,
      selectedPath: source.root.path,
    );
  }
}

class _QueryCall {
  const _QueryCall({
    required this.databasePath,
    required this.search,
    required this.sortBy,
    required this.sortDirection,
    required this.pageNumber,
    required this.pageSize,
  });

  final String databasePath;
  final String search;
  final LocalChessGameSortField sortBy;
  final LocalChessGameSortDirection sortDirection;
  final int pageNumber;
  final int pageSize;
}

LocalChessSource _sourceWithGame(
  LocalChessGame game, {
  required int gameCount,
  PlayerOpeningTreeIndex? openingTreeIndex,
}) {
  const filePath = '/tmp/view.pgn';
  final root = LocalChessFolderNode.fromChildren(
    name: 'view.pgn',
    path: 'local-file:view',
    relativePath: '',
    children: <LocalChessNode>[
      LocalChessFileNode(
        name: 'view.pgn',
        path: filePath,
        relativePath: 'view.pgn',
        extension: 'pgn',
        status: LocalChessFileStatus.parsed,
        games: <LocalChessGame>[game],
        gameCount: gameCount,
        sizeBytes: 128,
        modifiedAt: DateTime(2026),
        openingTreeIndex: openingTreeIndex,
      ),
    ],
  );
  return LocalChessSource(
    id: 'local',
    label: 'view.pgn',
    paths: const <String>[filePath],
    rootPath: '/tmp',
    scannedAt: DateTime(2026),
    root: root,
  );
}

PlayerOpeningTreeIndex _usableTreeIndex() {
  return buildLocalOpeningTreeIndex(
    treeId: 'local:view',
    databaseId: '/tmp/view.pgn',
    games: <LocalOpeningTreeGameInput>[
      LocalOpeningTreeGameInput(
        id: 'database',
        rawPgn:
            '[Event "Fast tree"]\n'
            '[Site "Local"]\n'
            '[Date "2024.01.03"]\n'
            '[White "Database Only"]\n'
            '[Black "Gukesh, D"]\n'
            '[Result "1/2-1/2"]\n\n'
            '1. d4 d5 1/2-1/2',
        sourcePath: '/tmp/view.pgn',
        sourceRelativePath: 'view.pgn',
        fileName: 'view.pgn',
        indexInFile: 0,
        fileGameCount: 1,
      ),
    ],
  );
}

LocalChessGame _localGame({
  required String id,
  required String white,
  required String black,
  required String sourcePath,
  int indexInFile = 0,
  Map<String, String> metadataOverrides = const <String, String>{},
}) {
  final metadata = <String, String>{
    'Event': 'Fast tree',
    'Site': 'Local',
    'Date': '2024.01.03',
    'White': white,
    'Black': black,
    'WhiteElo': '2650',
    'BlackElo': '2760',
    'ECO': 'D06',
    'Result': '1/2-1/2',
    ...metadataOverrides,
  };
  final rawPgn = [
    for (final entry in metadata.entries) '[${entry.key} "${entry.value}"]',
    '',
    '1. d4 d5 1/2-1/2',
  ].join('\n');
  return LocalChessGame(
    id: id,
    game: ChessGame(
      gameId: id,
      startingFen: 'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1',
      metadata: metadata,
      mainline: const [],
    ),
    rawPgn: rawPgn,
    sourcePath: sourcePath,
    sourceRelativePath: 'view.pgn',
    fileName: 'view.pgn',
    indexInFile: indexInFile,
    fileGameCount: 1,
    hasMoves: true,
  );
}

class _GridPreferences implements AppDatabase {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
  Object? value;
  @override
  Future<T?> getJson<T>(String key) async => value as T?;
  @override
  Future<void> setJson(String key, Object value) async {
    this.value = value;
  }
}
