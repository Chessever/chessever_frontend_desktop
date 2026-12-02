import 'package:chessever/desktop/auth/desktop_access_providers.dart';
import 'package:chessever/desktop/auth/desktop_entitlement_snapshot.dart';
import 'package:chessever/desktop/state/active_board_game.dart';
import 'package:chessever/desktop/state/board_keyboard_shortcuts.dart';
import 'package:chessever/desktop/utils/notation_vertical_navigation.dart';
import 'package:chessever/desktop/services/local_opening_tree_builder.dart';
import 'package:chessever/desktop/services/player_opening_tree_builder.dart';
import 'package:chessever/desktop/widgets/adaptive_games_table.dart';
import 'package:chessever/desktop/widgets/desktop_opening_explorer.dart';
import 'package:chessever/desktop/widgets/desktop_explorer_filters.dart';
import 'package:chessever/desktop/widgets/desktop_paywall_dialog.dart';
import 'package:chessever/desktop/widgets/desktop_position_games_table.dart';
import 'package:chessever/desktop/widgets/desktop_tooltip.dart';
import 'package:chessever/desktop/widgets/engine_panel.dart' show EnginePanel;
import 'package:chessever/desktop/widgets/notation_opening_panel.dart';
import 'package:chessever/desktop/widgets/resizable_split_view.dart';
import 'package:chessever/providers/board_settings_provider_new.dart';
import 'package:chessever/revenue_cat_service/subscribe_state.dart';
import 'package:chessever/repository/gamebase/gamebase_repository.dart';
import 'package:chessever/repository/gamebase/search/gamebase_search_models.dart';
import 'package:chessever/screens/gamebase/models/models.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:chessever/utils/responsive_helper.dart';
import 'package:dartchess/dartchess.dart';
import 'package:dio/dio.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'support/desktop_premium_test_overrides.dart';

const _initialFen = 'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1';

BoardShortcutMap? _shortcutMapOverride;

void main() {
  tearDown(() => _shortcutMapOverride = null);

  testWidgets('wide Board opens Explorer without taking notation focus', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final steps = <int>[];
    await tester.pumpWidget(
      _harness(
        repository: _FakeExplorerRepository(),
        explorerOpenByDefault: true,
        height: 550,
        onNotationStep: (step) {
          steps.add(step);
          return true;
        },
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(DesktopOpeningExplorer), findsOneWidget);
    expect(find.byType(DesktopPositionGamesTable), findsOneWidget);
    expect(find.text('Notation'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    expect(steps, [1]);
  });

  testWidgets('Board Explorer filter is an aligned unboxed toolbar control', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(
      _harness(
        repository: _FakeExplorerRepository(),
        explorerOpenByDefault: true,
        height: 550,
      ),
    );
    await tester.pumpAndSettle();
    final filter = find.byKey(const ValueKey('board-explorer-filters'));
    final book = find.byIcon(Icons.menu_book_outlined).first;
    final tune = find.descendant(
      of: filter,
      matching: find.byIcon(Icons.tune_rounded),
    );
    expect(tester.getCenter(tune).dy, closeTo(tester.getCenter(book).dy, .5));
    expect(tester.widget<Icon>(tune).size, tester.widget<Icon>(book).size);
    final surface = tester.widget<AnimatedContainer>(
      find
          .descendant(of: filter, matching: find.byType(AnimatedContainer))
          .first,
    );
    final decoration = surface.decoration! as BoxDecoration;
    expect(decoration.border, isNull);
    expect(decoration.color, Colors.transparent);
    ResponsiveHelper.init(tester.element(find.byType(NotationOpeningPanel)));
    await tester.tap(tune);
    await tester.pumpAndSettle();
    expect(find.byType(DesktopExplorerFilters), findsOneWidget);
  });

  testWidgets('closing default Board Explorer survives a fresh app scope', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final repository = _FakeExplorerRepository();
    Widget app() => _harness(
      repository: repository,
      height: 540,
      explorerOpenByDefault: true,
    );
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();
    expect(find.byType(DesktopOpeningExplorer), findsOneWidget);
    await tester.tap(find.byIcon(Icons.menu_book_outlined).first);
    await tester.pumpAndSettle();
    expect(find.byType(DesktopOpeningExplorer), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();
    expect(find.byType(DesktopOpeningExplorer), findsNothing);
    await tester.tap(find.byIcon(Icons.menu_book_outlined).first);
    await tester.pumpAndSettle();
    expect(find.byType(DesktopOpeningExplorer), findsOneWidget);
  });

  test(
    'right rail primary arrow chords map to macOS and Windows modifiers',
    () {
      expect(
        debugIsRightRailNextTabChord(
          key: LogicalKeyboardKey.arrowRight,
          isMac: true,
          meta: true,
        ),
        isTrue,
      );
      expect(
        debugIsRightRailPreviousTabChord(
          key: LogicalKeyboardKey.arrowLeft,
          isMac: true,
          meta: true,
        ),
        isTrue,
      );
      expect(
        debugIsRightRailNextTabChord(
          key: LogicalKeyboardKey.arrowRight,
          isMac: true,
          ctrl: true,
        ),
        isFalse,
      );
      expect(
        debugIsRightRailNextTabChord(
          key: LogicalKeyboardKey.arrowRight,
          isMac: false,
          ctrl: true,
        ),
        isTrue,
      );
      expect(
        debugIsRightRailPreviousTabChord(
          key: LogicalKeyboardKey.arrowLeft,
          isMac: false,
          ctrl: true,
        ),
        isTrue,
      );
    },
  );

  test('local Explorer games pane activates while Explorer is visible', () {
    expect(debugShouldActivateExplorerGamesPanel(pageActive: false), isFalse);
    expect(debugShouldActivateExplorerGamesPanel(pageActive: true), isTrue);
  });

  testWidgets(
    'engine off keeps its compact header without a collapsed engine symbol',
    (tester) async {
      final repository = _FakeExplorerRepository();

      await tester.pumpWidget(
        _harness(
          repository: repository,
          enginePanel: const SizedBox(
            key: ValueKey<String>('engine-panel'),
            height: 52,
          ),
          showEngine: false,
          height: 720,
        ),
      );
      await tester.pumpAndSettle();

      final engineSplit = find.byWidgetPredicate(
        (widget) =>
            widget is ResizableSplitView &&
            widget.storageKey == desktopEngineRightRailSplitStorageKey,
      );
      expect(engineSplit, findsNothing);
      expect(
        find.byKey(const ValueKey<String>('engine-panel')),
        findsOneWidget,
      );
      expect(find.byIcon(Icons.memory_rounded), findsNothing);
    },
  );

  testWidgets(
    'engine rail uses the compact resettable default with a visible gutter',
    (tester) async {
      final repository = _FakeExplorerRepository();

      await tester.pumpWidget(
        _harness(
          repository: repository,
          enginePanel: const SizedBox(key: ValueKey<String>('engine-panel')),
          height: 720,
        ),
      );

      final splitFinder = find.byWidgetPredicate(
        (widget) =>
            widget is ResizableSplitView &&
            widget.storageKey == desktopEngineRightRailSplitStorageKey,
      );
      expect(splitFinder, findsOneWidget);

      final split = tester.widget<ResizableSplitView>(splitFinder);
      expect(split.axis, Axis.vertical);
      expect(split.gutterThickness, desktopEngineRightRailGutterThickness);
      expect(split.gutterColor, kDividerColor);
      expect(
        split.children.first.initialWeight,
        desktopEngineRightRailInitialWeight,
      );
      expect(
        split.children.last.initialWeight,
        1 - desktopEngineRightRailInitialWeight,
      );
      expect(split.children.first.minSize, 120);
      expect(split.children.last.minSize, 120);
    },
  );

  testWidgets(
    'a rail too short for both minimums keeps the engine pane readable: '
    'the notation yields first',
    (tester) async {
      final repository = _FakeExplorerRepository();
      final engine = find.byKey(const ValueKey<String>('engine-panel'));
      final splitFinder = find.byWidgetPredicate(
        (widget) =>
            widget is ResizableSplitView &&
            widget.storageKey == desktopEngineRightRailSplitStorageKey,
      );

      Future<double> pumpTrack(double track) async {
        await tester.pumpWidget(
          _harness(
            repository: repository,
            enginePanel: const SizedBox(key: ValueKey<String>('engine-panel')),
            height: 720,
          ),
        );
        await tester.pump();
        // Everything in the panel that is not the split: the strip under it.
        final strip =
            tester.getSize(find.byType(NotationOpeningPanel)).height -
            tester.getSize(splitFinder).height;
        await tester.pumpWidget(
          _harness(
            repository: repository,
            enginePanel: const SizedBox(key: ValueKey<String>('engine-panel')),
            height: strip + desktopEngineRightRailGutterThickness + track,
          ),
        );
        await tester.pump();
        expect(
          tester.getSize(splitFinder).height -
              desktopEngineRightRailGutterThickness,
          moreOrLessEquals(track),
        );
        return tester.getSize(engine).height;
      }

      // Room for both minimums: each keeps 120.
      expect(await pumpTrack(260), greaterThanOrEqualTo(120));
      // 40 px short: the notation gives them up, the engine pane keeps 120.
      expect(await pumpTrack(200), moreOrLessEquals(120));
      var split = tester.widget<ResizableSplitView>(splitFinder);
      expect(split.children.first.minSize, 120);
      expect(split.children.last.minSize, 80);
      // Shorter than the notation's floor allows: the engine pane goes down
      // to the least it reads at, and no further.
      final least = EnginePanel.leastHeight(
        tester.element(find.byType(NotationOpeningPanel)),
      );
      expect(least, lessThan(120));
      expect(
        await pumpTrack(least + desktopNotationRailFloor - 20),
        moreOrLessEquals(least),
      );
      split = tester.widget<ResizableSplitView>(splitFinder);
      expect(split.children.first.minSize, moreOrLessEquals(least));
    },
  );

  testWidgets('PageDown from Explorer focuses the games table after load', (
    tester,
  ) async {
    final repository = _FakeExplorerRepository();

    await tester.pumpWidget(_harness(repository: repository));
    await _openExplorerTab(tester);

    await tester.sendKeyEvent(LogicalKeyboardKey.pageDown);
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();

    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();

    final container = ProviderScope.containerOf(
      tester.element(find.byType(NotationOpeningPanel)),
    );
    final argsByTab = container.read(boardTabGameArgsByTabIdProvider);

    expect(argsByTab.values.single.gameId, 'gamebase-0');
  });

  testWidgets('Explorer warms no games and its table waits while the board '
      'auto-replays', (tester) async {
    for (final replaying in [false, true]) {
      await tester.pumpWidget(
        _harness(
          repository: _FakeExplorerRepository(),
          positionAutoplaying: replaying,
        ),
      );
      await _openExplorerTab(tester);

      final moves = tester.widget<DesktopOpeningExplorer>(
        find.byType(DesktopOpeningExplorer),
      );
      final games = tester.widget<DesktopPositionGamesTable>(
        find.byType(DesktopPositionGamesTable),
      );
      expect(moves.warmPositionGames, !replaying);
      expect(games.positionAutoplaying, replaying);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
    }
  });

  testWidgets('local Explorer source button switches to global', (
    tester,
  ) async {
    final repository = _FakeExplorerRepository();
    final localIndex = _testLocalOpeningTreeIndex();

    await tester.pumpWidget(
      _harness(
        repository: repository,
        localOpeningTreeIndex: localIndex,
        localOpeningTreeTitle: 'Hikaru Chesscom',
      ),
    );
    await tester.pump();
    final container = ProviderScope.containerOf(
      tester.element(find.byType(NotationOpeningPanel)),
    );
    container.read(rightRailActivePageProvider('__none__').notifier).state = 1;
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 250));

    expect(
      find.byKey(const ValueKey('opening-explorer-source-button')),
      findsOneWidget,
    );
    expect(tester.getSize(find.byKey(const ValueKey('opening-explorer-source-button'))).height, 40);
    expect(tester.getSize(find.byKey(const ValueKey('board-explorer-filters'))).height, 40);
    expect(find.text('Hikaru Chesscom'), findsOneWidget);
    expect(find.text('Both'), findsNothing);
    expect(find.text('W'), findsNothing);
    expect(find.text('B'), findsNothing);
    expect(
      tester
          .widget<DesktopOpeningExplorer>(find.byType(DesktopOpeningExplorer))
          .localOpeningTreeIndex,
      same(localIndex),
    );
    expect(
      tester
          .widget<DesktopPositionGamesTable>(
            find.byType(DesktopPositionGamesTable),
          )
          .localOpeningTreeIndex,
      same(localIndex),
    );

    await tester.tap(
      find.byKey(const ValueKey('opening-explorer-source-button')),
    );
    await tester.pumpAndSettle();
    expect(find.text('Global'), findsOneWidget);
    expect(find.textContaining('Hikaru Chesscom'), findsWidgets);
    await tester.tap(find.text('Global'));
    await tester.pumpAndSettle();

    expect(find.text('Global'), findsOneWidget);

    expect(
      tester
          .widget<DesktopOpeningExplorer>(find.byType(DesktopOpeningExplorer))
          .localOpeningTreeIndex,
      isNull,
    );
    expect(
      tester
          .widget<DesktopPositionGamesTable>(
            find.byType(DesktopPositionGamesTable),
          )
          .localOpeningTreeIndex,
      isNull,
    );
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
  });

  testWidgets('fixed local Explorer tree hides the source chooser', (
    tester,
  ) async {
    final repository = _FakeExplorerRepository();
    final localIndex = _testLocalOpeningTreeIndex();

    await tester.pumpWidget(
      _harness(
        repository: repository,
        localOpeningTreeIndex: localIndex,
        localOpeningTreeTitle: 'Hikaru Chesscom',
        hideLocalOpeningTreePicker: true,
      ),
    );
    await tester.pump();
    final container = ProviderScope.containerOf(
      tester.element(find.byType(NotationOpeningPanel)),
    );
    container.read(rightRailActivePageProvider('__none__').notifier).state = 1;
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 250));

    expect(
      find.byKey(const ValueKey('opening-explorer-source-button')),
      findsNothing,
    );
    expect(
      tester
          .widget<DesktopOpeningExplorer>(find.byType(DesktopOpeningExplorer))
          .localOpeningTreeIndex,
      same(localIndex),
    );
    expect(
      tester
          .widget<DesktopPositionGamesTable>(
            find.byType(DesktopPositionGamesTable),
          )
          .localOpeningTreeIndex,
      same(localIndex),
    );
  });

  testWidgets('a locked local tree keeps the Global source switch', (
    tester,
  ) async {
    final repository = _FakeExplorerRepository();
    final localIndex = _testLocalOpeningTreeIndex();

    await tester.pumpWidget(
      _harness(
        repository: repository,
        localOpeningTreeIndex: localIndex,
        localOpeningTreeTitle: 'Hikaru Chesscom',
        accessOverrides: [
          subscriptionProvider.overrideWith(
            (ref) => SubscriptionNotifier.stub(SubscriptionState()),
          ),
          desktopEntitlementProvider.overrideWithValue(
            const DesktopEntitlementSnapshot(
              accountId: 'free-user',
              generation: 1,
            ),
          ),
        ],
      ),
    );
    await tester.pump();
    final container = ProviderScope.containerOf(
      tester.element(find.byType(NotationOpeningPanel)),
    );
    container.read(rightRailActivePageProvider('__none__').notifier).state = 1;
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 250));

    expect(find.text('Exploring opening trees is Premium'), findsOneWidget);
    expect(find.byType(DesktopOpeningExplorer), findsNothing);
    expect(
      find.byKey(const ValueKey('opening-explorer-source-button')),
      findsOneWidget,
      reason: 'the lock must not remove the free way out',
    );

    await tester.tap(
      find.byKey(const ValueKey('opening-explorer-source-button')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Global'));
    await tester.pumpAndSettle();

    expect(find.byType(DesktopAccessLockedSurface), findsNothing);
    expect(
      tester
          .widget<DesktopOpeningExplorer>(find.byType(DesktopOpeningExplorer))
          .localOpeningTreeIndex,
      isNull,
    );
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
  });

  for (final (panelHeight, moveCount, expectedMoveHeight) in [
    (500.0, 20, 111.0),
    (780.0, 20, 139.0),
    (780.0, 2, 83.0),
  ]) {
    testWidgets('compact Explorer: $moveCount moves at $panelHeight px', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1100, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      SharedPreferences.setMockInitialValues({});
      final repository = _FakeExplorerRepository(moveCount: moveCount);
      var nextMoves = 0;
      await tester.pumpWidget(
        _harness(
          repository: repository,
          height: panelHeight,
          explorerOpenByDefault: true,
          showEngine: false,
          canGoForward: true,
          onNextMove: () => nextMoves++,
        ),
      );
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();
      final moves = find.byType(DesktopOpeningExplorer);
      expect(tester.getSize(moves).height, closeTo(expectedMoveHeight, 0.5));
      final topTotals = [for (var i = 0; i < 2; i++) '${99 + moveCount - i}'];
      Finder total(String text) =>
          find.descendant(of: moves, matching: find.text(text));
      expect(
        tester.getCenter(total(topTotals[1])).dy -
            tester.getCenter(total(topTotals[0])).dy,
        closeTo(28, 0.5),
      );
      expect(find.text('Notation'), findsOneWidget);
      expect(
        tester.getCenter(find.text('Alpha1')).dy -
            tester.getCenter(find.text('Alpha0')).dy,
        closeTo(28, 0.5),
      );
      final next = find.byIcon(Icons.chevron_right_rounded).last;
      expect(tester.widget<Icon>(next).size, 16);
      await tester.tapAt(tester.getCenter(next) + const Offset(28, 0));
      expect(nextMoves, 1);
      if (moveCount > 4) {
        final list = find.descendant(
          of: moves,
          matching: find.byType(ListView),
        );
        final controller = tester.widget<ListView>(list).controller!;
        expect(controller.position.maxScrollExtent, greaterThan(0));
        await tester.drag(list, const Offset(0, -57));
        await tester.pumpAndSettle();
        expect(controller.position.pixels, greaterThan(0));
      }
      await _drainStripTestTimers(tester);
    });
  }

  testWidgets('compact Explorer game columns save room for names and event', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1100, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(
      _harness(
        repository: _FakeExplorerRepository(),
        height: 740,
        showEngine: false,
      ),
    );
    await _openExplorerFromStripIcon(tester);
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();
    final table = tester.widget<AdaptiveGamesTable<Map<String, dynamic>>>(
      find.byType(AdaptiveGamesTable<Map<String, dynamic>>),
    );
    final columns = {for (final column in table.columns) column.id: column};
    expect(find.text('ELO'), findsNWidgets(2));
    expect(columns['whiteElo']?.sortField, GamebaseSortField.whiteElo);
    expect(columns['blackElo']?.sortField, GamebaseSortField.blackElo);
    expect(columns['year']?.sortField, GamebaseSortField.date);
    expect(table.lazyColumnWidths?['whiteElo'], 54);
    expect(table.lazyColumnWidths?['blackElo'], 54);
    expect(table.lazyColumnWidths?['year'], 64);
    expect(find.text('2025'), findsWidgets);
    await _drainStripTestTimers(tester);
  });

  testWidgets('compact Explorer restores a manually enlarged move pane', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1100, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    SharedPreferences.setMockInitialValues({});
    addTearDown(() => SharedPreferences.setMockInitialValues({}));
    final repository = _FakeExplorerRepository();
    Future<void> open() async {
      await tester.pumpWidget(
        _harness(repository: repository, height: 780, showEngine: false),
      );
      await _openExplorerFromStripIcon(tester);
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();
    }

    await open();
    final moves = find.byType(DesktopOpeningExplorer);
    expect(tester.getSize(moves).height, closeTo(139, 0.5));
    await tester.dragFrom(
      tester.getBottomLeft(moves) + const Offset(180, 3),
      const Offset(0, 56),
    );
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    final largerSize = tester.getSize(moves).height;
    expect(largerSize, greaterThan(165));
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    await open();
    expect(tester.getSize(moves).height, closeTo(largerSize, 0.5));
  });

  testWidgets('local Explorer game rows show year and notation', (
    tester,
  ) async {
    final repository = _FakeExplorerRepository();

    await tester.pumpWidget(
      _harness(
        repository: repository,
        localOpeningTreeIndex: _testLocalOpeningTreeIndex(),
        localOpeningTreeTitle: 'Hikaru Chesscom',
      ),
    );
    await tester.pump();
    final container = ProviderScope.containerOf(
      tester.element(find.byType(NotationOpeningPanel)),
    );
    container.read(rightRailActivePageProvider('__none__').notifier).state = 1;
    await tester.pumpAndSettle();

    expect(find.text('2026'), findsOneWidget);
    expect(
      find.byWidgetPredicate(
        (widget) => widget is RichText && widget.text.toPlainText() == '1.e4',
      ),
      findsOneWidget,
    );
  });

  testWidgets('Explorer bottom strip navigation controls are always visible', (
    tester,
  ) async {
    _ignoreExplorerEmptyStateOverflowForTest();
    final repository = _FakeExplorerRepository();

    await tester.pumpWidget(
      _harness(
        repository: repository,
        canGoBack: true,
        canGoForward: true,
        onFirstMove: () {},
        onPreviousMove: () {},
        onNextMove: () {},
        onLastMove: () {},
        onPreviousGame: () {},
        onNextGame: () {},
        height: 1000,
      ),
    );
    await tester.pump();

    expect(
      find.byIcon(Icons.keyboard_double_arrow_left_rounded),
      findsOneWidget,
    );
    expect(find.byIcon(Icons.first_page_rounded), findsOneWidget);
    expect(find.byIcon(Icons.chevron_left_rounded), findsOneWidget);
    expect(find.byIcon(Icons.chevron_right_rounded), findsOneWidget);
    expect(find.byIcon(Icons.last_page_rounded), findsOneWidget);
    expect(
      find.byIcon(Icons.keyboard_double_arrow_right_rounded),
      findsOneWidget,
    );

    await _openExplorerFromStripIcon(tester);

    expect(
      find.byIcon(Icons.keyboard_double_arrow_left_rounded),
      findsOneWidget,
    );
    expect(find.byIcon(Icons.first_page_rounded), findsOneWidget);
    expect(find.byIcon(Icons.chevron_left_rounded), findsOneWidget);
    expect(find.byIcon(Icons.chevron_right_rounded), findsOneWidget);
    expect(find.byIcon(Icons.last_page_rounded), findsOneWidget);
    expect(
      find.byIcon(Icons.keyboard_double_arrow_right_rounded),
      findsOneWidget,
    );
    await _drainStripTestTimers(tester);
  });

  testWidgets('two-row bottom strip reports only the replay minimum width', (
    tester,
  ) async {
    _ignoreExplorerEmptyStateOverflowForTest();
    final repository = _FakeExplorerRepository();
    double? reported;
    Widget strip(double width) => _harness(
      repository: repository,
      canGoBack: true,
      canGoForward: true,
      onFirstMove: () {},
      onPreviousMove: () {},
      onNextMove: () {},
      onLastMove: () {},
      onPreviousGame: () {},
      onNextGame: () {},
      // Stands in for the board's Like / Save / Play / Info cluster.
      trailingActions: const SizedBox(width: 156, height: 36),
      onFullToolbarWidthChanged: (width) => reported = width,
      width: width,
      height: 1000,
    );

    await tester.pumpWidget(strip(760));
    await tester.pump();

    // Five 44px replay buttons, four 6px gaps and 20px outer padding.
    // Utilities adapt below rather than forcing the board rail wider.
    final fullWidth = reported!;
    expect(fullWidth, 264);

    final navigationIcons = [
      Icons.keyboard_double_arrow_left_rounded,
      Icons.first_page_rounded,
      Icons.chevron_left_rounded,
      Icons.chevron_right_rounded,
      Icons.last_page_rounded,
      Icons.keyboard_double_arrow_right_rounded,
    ];

    await tester.pumpWidget(strip(fullWidth));
    await tester.pump();
    for (final icon in navigationIcons) {
      expect(find.byIcon(icon), findsOneWidget);
    }
    expect(reported, fullWidth);

    await tester.pumpWidget(strip(fullWidth - 2));
    await tester.pump();
    for (final icon in navigationIcons) {
      expect(find.byIcon(icon), findsOneWidget);
    }
    expect(
      tester.getCenter(find.byIcon(Icons.chevron_left_rounded)).dy,
      lessThan(tester.getCenter(find.byIcon(Icons.menu_book_outlined)).dy),
    );
    // Measured from the fixed-width controls, so it does not follow the pane.
    expect(reported, fullWidth);
    await _drainStripTestTimers(tester);
  });

  testWidgets('narrow bottom strips keep every navigation target clickable', (
    tester,
  ) async {
    final repository = _FakeExplorerRepository();
    var taps = 0;
    final icons = [
      Icons.keyboard_double_arrow_left_rounded,
      Icons.first_page_rounded,
      Icons.chevron_left_rounded,
      Icons.chevron_right_rounded,
      Icons.last_page_rounded,
      Icons.keyboard_double_arrow_right_rounded,
    ];
    for (final width in [280.0, 320.0, 507.0, 760.0]) {
      await tester.pumpWidget(
        _harness(
          repository: repository,
          canGoBack: true,
          canGoForward: true,
          onFirstMove: () => taps++,
          onPreviousMove: () => taps++,
          onNextMove: () => taps++,
          onLastMove: () => taps++,
          onPreviousGame: () => taps++,
          onNextGame: () => taps++,
          trailingActions: const SizedBox(width: 156, height: 36),
          width: width,
        ),
      );
      await tester.pump();
      final bounds = tester.getRect(find.byType(NotationOpeningPanel));
      for (final icon in icons) {
        final target = find.byIcon(icon);
        expect(target.hitTestable(), findsOneWidget);
        final rect = tester.getRect(target);
        expect(bounds.contains(rect.topLeft), isTrue);
        expect(bounds.contains(rect.bottomRight), isTrue);
        await tester.tap(target);
      }
      expect(tester.takeException(), isNull);
    }
    expect(taps, 24);
    await _drainStripTestTimers(tester);
  });

  testWidgets('Explorer strip tooltips include supplied shortcut labels', (
    tester,
  ) async {
    _ignoreExplorerEmptyStateOverflowForTest();
    final repository = _FakeExplorerRepository();

    await tester.pumpWidget(
      _harness(
        repository: repository,
        canGoBack: true,
        canGoForward: true,
        onFirstMove: () {},
        onPreviousMove: () {},
        onNextMove: () {},
        onLastMove: () {},
        onPreviousGame: () {},
        onNextGame: () {},
        openExplorerShortcutLabel: '↵',
        firstMoveShortcutLabel: 'Home',
        previousMoveShortcutLabel: '←',
        nextMoveShortcutLabel: '→',
        lastMoveShortcutLabel: 'End',
        previousGameShortcutLabel: 'Ctrl + F10',
        nextGameShortcutLabel: 'F10',
        height: 1000,
      ),
    );
    await tester.pump();

    expect(_byDesktopTooltip('Open Explorer (↵)'), findsOneWidget);
    expect(_byDesktopTooltip('Previous game (Ctrl + F10)'), findsOneWidget);
    expect(_byDesktopTooltip('First move (Home)'), findsOneWidget);
    expect(_byDesktopTooltip('Previous move (←)'), findsOneWidget);
    expect(_byDesktopTooltip('Next move (→)'), findsOneWidget);
    expect(_byDesktopTooltip('Last move (End)'), findsOneWidget);
    expect(_byDesktopTooltip('Next game (F10)'), findsOneWidget);

    await _openExplorerFromStripIcon(tester);
    expect(_byDesktopTooltip('Hide Explorer (↵)'), findsOneWidget);
    await _drainStripTestTimers(tester);
  });

  testWidgets('Explorer bottom strip disables unavailable move controls', (
    tester,
  ) async {
    _ignoreExplorerEmptyStateOverflowForTest();
    final repository = _FakeExplorerRepository();
    var firstMoves = 0;
    var previousMoves = 0;
    var nextMoves = 0;
    var lastMoves = 0;

    await tester.pumpWidget(
      _harness(
        repository: repository,
        canGoBack: false,
        canGoForward: false,
        onFirstMove: () => firstMoves += 1,
        onPreviousMove: () => previousMoves += 1,
        onNextMove: () => nextMoves += 1,
        onLastMove: () => lastMoves += 1,
        height: 1000,
      ),
    );
    await _openExplorerFromStripIcon(tester);

    await tester.tap(find.byIcon(Icons.first_page_rounded));
    await tester.tap(find.byIcon(Icons.chevron_left_rounded));
    await tester.tap(find.byIcon(Icons.chevron_right_rounded));
    await tester.tap(find.byIcon(Icons.last_page_rounded));
    await tester.pump();

    expect(firstMoves, 0);
    expect(previousMoves, 0);
    expect(nextMoves, 0);
    expect(lastMoves, 0);
    await _drainStripTestTimers(tester);
  });

  testWidgets('Explorer bottom strip invokes enabled navigation callbacks', (
    tester,
  ) async {
    _ignoreExplorerEmptyStateOverflowForTest();
    final repository = _FakeExplorerRepository();
    var firstMoves = 0;
    var previousMoves = 0;
    var nextMoves = 0;
    var lastMoves = 0;
    var previousGames = 0;
    var nextGames = 0;

    await tester.pumpWidget(
      _harness(
        repository: repository,
        canGoBack: true,
        canGoForward: true,
        onFirstMove: () => firstMoves += 1,
        onPreviousMove: () => previousMoves += 1,
        onNextMove: () => nextMoves += 1,
        onLastMove: () => lastMoves += 1,
        onPreviousGame: () => previousGames += 1,
        onNextGame: () => nextGames += 1,
        height: 1000,
      ),
    );
    await _openExplorerFromStripIcon(tester);

    await tester.tap(find.byIcon(Icons.keyboard_double_arrow_left_rounded));
    await tester.tap(find.byIcon(Icons.first_page_rounded));
    await tester.tap(find.byIcon(Icons.chevron_left_rounded));
    await tester.tap(find.byIcon(Icons.chevron_right_rounded));
    await tester.tap(find.byIcon(Icons.last_page_rounded));
    await tester.tap(find.byIcon(Icons.keyboard_double_arrow_right_rounded));
    await tester.pump();

    expect(previousGames, 1);
    expect(firstMoves, 1);
    expect(previousMoves, 1);
    expect(nextMoves, 1);
    expect(lastMoves, 1);
    expect(nextGames, 1);
    await _drainStripTestTimers(tester);
  });

  testWidgets(
    'ArrowDown inside Explorer games keeps the selected game visible',
    (tester) async {
      final repository = _FakeExplorerRepository();

      await tester.pumpWidget(_harness(repository: repository));
      await _openExplorerTab(tester);
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();

      await tester.sendKeyEvent(LogicalKeyboardKey.pageDown);
      await tester.pumpAndSettle();

      for (var i = 0; i < 12; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await tester.pump(const Duration(milliseconds: 30));
      }
      await tester.pumpAndSettle();

      expect(find.text('Alpha12').hitTestable(), findsOneWidget);

      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();

      final container = ProviderScope.containerOf(
        tester.element(find.byType(NotationOpeningPanel)),
      );
      final argsByTab = container.read(boardTabGameArgsByTabIdProvider);
      expect(argsByTab.values.single.gameId, 'gamebase-12');
    },
  );

  testWidgets('Explorer moves table right arrow plays the focused move', (
    tester,
  ) async {
    final repository = _FakeExplorerRepository();
    final playedMoves = <String>[];

    await tester.pumpWidget(
      _harness(repository: repository, onPlayUciMove: playedMoves.add),
    );
    await _openExplorerTab(tester);
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();

    final rightHandled = await tester.sendKeyEvent(
      LogicalKeyboardKey.arrowRight,
    );
    await tester.pump();
    expect(rightHandled, isTrue);
    expect(playedMoves, [_legalFirstMoves.last]);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    final secondRightHandled = await tester.sendKeyEvent(
      LogicalKeyboardKey.arrowRight,
    );
    await tester.pump();
    expect(secondRightHandled, isTrue);
    expect(playedMoves, [
      _legalFirstMoves.last,
      _legalFirstMoves[_legalFirstMoves.length - 2],
    ]);

    final container = ProviderScope.containerOf(
      tester.element(find.byType(NotationOpeningPanel)),
    );
    expect(container.read(boardTabGameArgsByTabIdProvider), isEmpty);
    expect(container.read(rightRailActivePageProvider('__none__')), 1);
  });

  testWidgets(
    'Explorer moves table right arrow keeps Explorer after board updates',
    (tester) async {
      final repository = _FakeExplorerRepository();
      final playedMoves = <String>[];

      await tester.pumpWidget(
        _statefulHarness(
          repository: repository,
          playedMoves: playedMoves,
          tabId: 'board-tab',
          recreatePanelOnPlay: true,
        ),
      );
      await _openExplorerTab(tester);
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();

      final handled = await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));
      await tester.pumpAndSettle();

      expect(handled, isTrue);
      expect(playedMoves, [_legalFirstMoves.last]);
      final container = ProviderScope.containerOf(
        tester.element(find.byType(NotationOpeningPanel)),
      );
      expect(container.read(rightRailActivePageProvider('board-tab')), 1);
    },
  );

  testWidgets('Explorer games table left arrow steps notation back', (
    tester,
  ) async {
    final repository = _FakeExplorerRepository();
    final playedMoves = <String>[];
    final notationSteps = <int>[];

    await tester.pumpWidget(
      _harness(
        repository: repository,
        onPlayUciMove: playedMoves.add,
        onNotationStep: (delta) {
          notationSteps.add(delta);
          return false;
        },
      ),
    );
    await _openExplorerTab(tester);
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();

    await tester.sendKeyEvent(LogicalKeyboardKey.pageDown);
    await tester.pumpAndSettle();

    final leftHandled = await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pump();
    expect(leftHandled, isTrue);
    expect(notationSteps, [-1]);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();

    final container = ProviderScope.containerOf(
      tester.element(find.byType(NotationOpeningPanel)),
    );
    expect(container.read(rightRailActivePageProvider('__none__')), 1);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();

    final argsByTab = container.read(boardTabGameArgsByTabIdProvider);
    expect(argsByTab.values.single.gameId, 'gamebase-1');
    expect(playedMoves, isEmpty);
  });

  testWidgets('Explorer Shift+ArrowRight switches from moves to games', (
    tester,
  ) async {
    // Empty custom map proves the Moves ⇄ Games switch is local to the
    // Explorer surface and does not depend on any default shortcut entry.
    _shortcutMapOverride = const BoardShortcutMap({});
    final repository = _FakeExplorerRepository();
    final playedMoves = <String>[];

    await tester.pumpWidget(
      _harness(repository: repository, onPlayUciMove: playedMoves.add),
    );
    await _openExplorerTab(tester);
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();

    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    final handled = await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pump();
    expect(handled, isTrue);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();

    final container = ProviderScope.containerOf(
      tester.element(find.byType(NotationOpeningPanel)),
    );
    final argsByTab = container.read(boardTabGameArgsByTabIdProvider);
    expect(argsByTab.values.single.gameId, 'gamebase-1');
    expect(playedMoves, isEmpty);
  });

  testWidgets('Explorer Shift+ArrowLeft switches from games to moves', (
    tester,
  ) async {
    // Empty custom map proves the Moves ⇄ Games switch is local to the
    // Explorer surface and does not depend on any default shortcut entry.
    _shortcutMapOverride = const BoardShortcutMap({});
    final repository = _FakeExplorerRepository();
    final playedMoves = <String>[];

    await tester.pumpWidget(
      _harness(repository: repository, onPlayUciMove: playedMoves.add),
    );
    await _openExplorerTab(tester);
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();

    await tester.sendKeyEvent(LogicalKeyboardKey.pageDown);
    await tester.pumpAndSettle();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    final handled = await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pump();
    expect(handled, isTrue);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();

    final container = ProviderScope.containerOf(
      tester.element(find.byType(NotationOpeningPanel)),
    );
    expect(container.read(boardTabGameArgsByTabIdProvider), isEmpty);
    expect(playedMoves, [_legalFirstMoves[_legalFirstMoves.length - 2]]);
  });

  testWidgets('Explorer tab lets Space bubble to the board shortcut', (
    tester,
  ) async {
    final repository = _FakeExplorerRepository();
    final playedMoves = <String>[];
    final previewedLines = <_PreviewLineCall>[];

    await tester.pumpWidget(
      _harness(
        repository: repository,
        onPlayUciMove: playedMoves.add,
        onPreviewUciLine:
            (ucis, {autoplay = true, step}) =>
                previewedLines.add(_PreviewLineCall(ucis, autoplay, step)),
      ),
    );
    await _openExplorerTab(tester);
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();

    final movesHandled = await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pump(const Duration(milliseconds: 40));
    expect(movesHandled, isFalse);
    expect(playedMoves, isEmpty);

    await tester.sendKeyEvent(LogicalKeyboardKey.pageDown);
    await tester.pumpAndSettle();

    final gamesHandled = await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pump(const Duration(milliseconds: 40));
    expect(gamesHandled, isFalse);
    expect(previewedLines, isEmpty);
  });

  testWidgets('Space plays the engine move from every right rail tab', (
    tester,
  ) async {
    final repository = _FakeExplorerRepository();
    var engineMovePlays = 0;

    await tester.pumpWidget(
      _harness(
        repository: repository,
        onPlayEngineMove: () => engineMovePlays += 1,
      ),
    );
    await tester.pump();

    final notationHandled = await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pump();
    expect(notationHandled, isTrue);
    expect(engineMovePlays, 1);

    await _openExplorerTab(tester);
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();
    final explorerHandled = await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pump();
    expect(explorerHandled, isTrue);
    expect(engineMovePlays, 2);

    await _openGamesTab(tester);
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();
    final gamesHandled = await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pump();
    expect(gamesHandled, isTrue);
    expect(engineMovePlays, 3);
  });

  testWidgets(
    'Explorer move activation keeps focus after board position changes',
    (tester) async {
      final repository = _FakeExplorerRepository();
      final playedMoves = <String>[];

      await tester.pumpWidget(
        _statefulHarness(repository: repository, playedMoves: playedMoves),
      );
      await _openExplorerTab(tester);
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();

      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      expect(playedMoves, hasLength(1));

      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();
      expect(find.text('MOVE'), findsOneWidget);

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));
      await tester.pumpAndSettle();

      expect(playedMoves, hasLength(2));
      final container = ProviderScope.containerOf(
        tester.element(find.byType(NotationOpeningPanel)),
      );
      expect(container.read(rightRailActivePageProvider('__none__')), 1);
    },
  );

  testWidgets('Alt+Arrow switches the right rail top-level tab', (
    tester,
  ) async {
    final repository = _FakeExplorerRepository();

    await tester.pumpWidget(_harness(repository: repository));
    await _openExplorerTab(tester);
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();
    expect(find.text('MOVE'), findsOneWidget);
    expect(find.text('Opening Explorer'), findsNothing);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
    await tester.pumpAndSettle();

    final container = ProviderScope.containerOf(
      tester.element(find.byType(NotationOpeningPanel)),
    );
    expect(container.read(rightRailActivePageProvider('__none__')), 2);
  });

  testWidgets('Meta+Arrow switches the right rail top-level tab', (
    tester,
  ) async {
    final repository = _FakeExplorerRepository();

    await tester.pumpWidget(_harness(repository: repository));
    await _openExplorerTab(tester);
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();
    expect(find.text('MOVE'), findsOneWidget);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
    await tester.pumpAndSettle();

    var container = ProviderScope.containerOf(
      tester.element(find.byType(NotationOpeningPanel)),
    );
    expect(container.read(rightRailActivePageProvider('__none__')), 2);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
    await tester.pumpAndSettle();

    container = ProviderScope.containerOf(
      tester.element(find.byType(NotationOpeningPanel)),
    );
    expect(container.read(rightRailActivePageProvider('__none__')), 1);
  });

  testWidgets('Meta+Arrow cycles between all right rail tabs', (tester) async {
    final repository = _FakeExplorerRepository();

    await tester.pumpWidget(_harness(repository: repository));
    await tester.pumpAndSettle();
    final container = ProviderScope.containerOf(
      tester.element(find.byType(NotationOpeningPanel)),
    );
    expect(container.read(rightRailActivePageProvider('__none__')), 0);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
    await tester.pumpAndSettle();
    expect(container.read(rightRailActivePageProvider('__none__')), 1);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
    await tester.pumpAndSettle();
    expect(container.read(rightRailActivePageProvider('__none__')), 2);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
    await tester.pumpAndSettle();
    expect(container.read(rightRailActivePageProvider('__none__')), 1);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
    await tester.pumpAndSettle();
    expect(container.read(rightRailActivePageProvider('__none__')), 0);
  });

  testWidgets('Meta+Greater switches from Notation to Explorer', (
    tester,
  ) async {
    final repository = _FakeExplorerRepository();
    _shortcutMapOverride = BoardShortcutMap({
      ...defaultBoardShortcuts(),
      BoardActionKey.rightRailNextTab: [
        KeyChord(
          keyId: LogicalKeyboardKey.arrowRight.keyId,
          meta: true,
          crossPlatform: true,
        ),
      ],
    });

    await tester.pumpWidget(_harness(repository: repository));
    await tester.pump();
    await tester.pumpAndSettle();

    await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.period);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
    await tester.pumpAndSettle();

    final container = ProviderScope.containerOf(
      tester.element(find.byType(NotationOpeningPanel)),
    );
    expect(container.read(rightRailActivePageProvider('__none__')), 1);
    expect(find.text('MOVE'), findsOneWidget);
  });

  testWidgets('Right rail tab labels stay stable in compact width', (
    tester,
  ) async {
    final repository = _FakeExplorerRepository();

    await tester.pumpWidget(_harness(repository: repository, width: 480));
    await tester.pump();
    await tester.pumpAndSettle();

    expect(find.text('Notation'), findsWidgets);
    expect(find.text('Explorer'), findsOneWidget);
    expect(find.text('Games'), findsOneWidget);
    expect(find.text('Moves'), findsNothing);
    expect(find.text('Book'), findsNothing);
  });

  testWidgets('Meta+Period also switches from Notation to Explorer', (
    tester,
  ) async {
    final repository = _FakeExplorerRepository();

    await tester.pumpWidget(_harness(repository: repository));
    await tester.pump();
    await tester.pumpAndSettle();

    await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.period);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
    await tester.pumpAndSettle();

    final container = ProviderScope.containerOf(
      tester.element(find.byType(NotationOpeningPanel)),
    );
    expect(container.read(rightRailActivePageProvider('__none__')), 1);
    expect(find.text('MOVE'), findsOneWidget);
  });

  testWidgets('Notation plain horizontal arrows never switch right rail tabs', (
    tester,
  ) async {
    final repository = _FakeExplorerRepository();
    final steps = <int>[];

    await tester.pumpWidget(
      _harness(
        repository: repository,
        onNotationStep: (delta) {
          steps.add(delta);
          return false;
        },
      ),
    );
    await tester.pump();
    await tester.pumpAndSettle();

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();

    final container = ProviderScope.containerOf(
      tester.element(find.byType(NotationOpeningPanel)),
    );
    expect(steps, [1]);
    expect(container.read(rightRailActivePageProvider('__none__')), 0);
    expect(find.text('MOVE'), findsNothing);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pumpAndSettle();

    expect(steps, [1, -1]);
    expect(container.read(rightRailActivePageProvider('__none__')), 0);
    expect(find.text('MOVE'), findsNothing);
  });

  testWidgets('Notation non-tab modified horizontal arrows stay in Notation', (
    tester,
  ) async {
    final repository = _FakeExplorerRepository();

    await tester.pumpWidget(_harness(repository: repository));
    await tester.pump();
    await tester.pumpAndSettle();

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();

    final container = ProviderScope.containerOf(
      tester.element(find.byType(NotationOpeningPanel)),
    );
    expect(container.read(rightRailActivePageProvider('__none__')), 0);
    expect(find.text('MOVE'), findsNothing);
  });

  testWidgets('Notation Meta+Arrow switches to Explorer', (tester) async {
    final repository = _FakeExplorerRepository();

    await tester.pumpWidget(_harness(repository: repository));
    await tester.pump();
    await tester.pumpAndSettle();

    await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
    await tester.pumpAndSettle();

    final container = ProviderScope.containerOf(
      tester.element(find.byType(NotationOpeningPanel)),
    );
    expect(container.read(rightRailActivePageProvider('__none__')), 1);
    expect(find.text('MOVE'), findsOneWidget);
  });

  testWidgets('Notation stays selected when board position changes', (
    tester,
  ) async {
    final repository = _FakeExplorerRepository();

    await tester.pumpWidget(_positionChangingHarness(repository: repository));
    await tester.pump();
    await tester.pumpAndSettle();

    await tester.tap(find.text('Advance'));
    await tester.pumpAndSettle();

    final container = ProviderScope.containerOf(
      tester.element(find.byType(NotationOpeningPanel)),
    );
    expect(container.read(rightRailActivePageProvider('__none__')), 0);
    expect(find.text('MOVE'), findsNothing);
  });

  testWidgets(
    'Plain Notation arrow stays in Notation after visiting Explorer',
    (tester) async {
      final repository = _FakeExplorerRepository();
      final steps = <int>[];
      final notationLines = <NotationVerticalDirection>[];
      final previewedMoves = <String>[];

      await tester.pumpWidget(
        _harness(
          repository: repository,
          onPreviewUciMove: previewedMoves.add,
          onNotationVertical: notationLines.add,
          onNotationStep: (delta) {
            steps.add(delta);
            return false;
          },
        ),
      );
      await _openExplorerTab(tester);
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();
      expect(find.text('MOVE'), findsOneWidget);

      await tester.tap(find.text('Notation'));
      await tester.pumpAndSettle();

      previewedMoves.clear();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pumpAndSettle();

      final container = ProviderScope.containerOf(
        tester.element(find.byType(NotationOpeningPanel)),
      );
      expect(steps, [1]);
      expect(container.read(rightRailActivePageProvider('__none__')), 0);
      expect(find.text('MOVE'), findsNothing);

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();

      expect(notationLines, [NotationVerticalDirection.down]);
      expect(previewedMoves, isEmpty);
      expect(container.read(rightRailActivePageProvider('__none__')), 0);
    },
  );

  testWidgets('Inactive Explorer does not reactivate after notation changes', (
    tester,
  ) async {
    final repository = _FakeExplorerRepository();

    await tester.pumpWidget(_positionChangingHarness(repository: repository));
    await _openExplorerTab(tester);
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();
    expect(find.text('MOVE'), findsOneWidget);

    await tester.tap(find.text('Notation'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Advance'));
    await tester.pumpAndSettle();

    final container = ProviderScope.containerOf(
      tester.element(find.byType(NotationOpeningPanel)),
    );
    expect(container.read(rightRailActivePageProvider('__none__')), 0);
    expect(find.text('MOVE'), findsNothing);
  });

  testWidgets('Clicking notation content stays in the Notation tab', (
    tester,
  ) async {
    final repository = _FakeExplorerRepository();
    final taps = <int>[];

    await tester.pumpWidget(
      _notationTapHarness(repository: repository, taps: taps),
    );
    await tester.pump();
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey<String>('notation-move')));
    await tester.pumpAndSettle();

    final container = ProviderScope.containerOf(
      tester.element(find.byType(NotationOpeningPanel)),
    );
    expect(taps, [1]);
    expect(container.read(rightRailActivePageProvider('__none__')), 0);
    expect(find.text('MOVE'), findsNothing);
  });

  testWidgets('Explorer move focus waits for explicit activation', (
    tester,
  ) async {
    final repository = _FakeExplorerRepository();
    final playedMoves = <String>[];
    final previewedMoves = <String>[];

    await tester.pumpWidget(
      _harness(
        repository: repository,
        onPlayUciMove: playedMoves.add,
        onPreviewUciMove: previewedMoves.add,
      ),
    );
    await _openExplorerTab(tester);
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();
    previewedMoves.clear();

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();

    expect(playedMoves, isEmpty);
    expect(previewedMoves, isEmpty);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();

    expect(playedMoves, isEmpty);
    expect(previewedMoves, isEmpty);

    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();

    expect(playedMoves, [_legalFirstMoves[_legalFirstMoves.length - 3]]);
    expect(previewedMoves, isEmpty);
  });

  testWidgets('Explorer moves table left arrow steps notation back', (
    tester,
  ) async {
    final repository = _FakeExplorerRepository();
    final playedMoves = <String>[];
    final previewedMoves = <String>[];
    final notationSteps = <int>[];

    await tester.pumpWidget(
      _harness(
        repository: repository,
        onPlayUciMove: playedMoves.add,
        onPreviewUciMove: previewedMoves.add,
        onNotationStep: (delta) {
          notationSteps.add(delta);
          return false;
        },
      ),
    );
    await _openExplorerTab(tester);
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();

    previewedMoves.clear();

    final handled = await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pump(const Duration(milliseconds: 40));

    expect(handled, isTrue);
    expect(notationSteps, [-1]);
    expect(playedMoves, isEmpty);
    expect(previewedMoves, isEmpty);
  });

  testWidgets('Explorer games hover stays passive until click selection', (
    tester,
  ) async {
    final repository = _FakeExplorerRepository();
    final previewedMoves = <String>[];
    final previewedLines = <_PreviewLineCall>[];

    await tester.pumpWidget(
      _harness(
        repository: repository,
        onPreviewUciMove: previewedMoves.add,
        onPreviewUciLine:
            (ucis, {autoplay = true, step}) =>
                previewedLines.add(_PreviewLineCall(ucis, autoplay, step)),
      ),
    );
    await _openExplorerTab(tester);
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    expect(previewedMoves, isEmpty);

    final pointer = TestPointer(1, PointerDeviceKind.mouse);
    await tester.sendEventToBinding(
      pointer.hover(tester.getCenter(find.text('Alpha0'))),
    );
    await tester.pump(const Duration(milliseconds: 40));

    expect(previewedLines, isEmpty);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump(const Duration(milliseconds: 40));
    expect(previewedLines, isEmpty);

    await tester.tap(find.text('Alpha0'));
    await tester.pump(const Duration(milliseconds: 40));
    expect(previewedLines, isEmpty);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump(const Duration(milliseconds: 40));

    expect(previewedLines, isNotEmpty);
    expect(previewedLines.last.autoplay, isFalse);
    expect(previewedLines.last.step, 0);
    expect(previewedLines.last.ucis.first, 'e2e4');

    await tester.sendEventToBinding(pointer.hover(const Offset(-1000, -1000)));
    await tester.pump(const Duration(milliseconds: 400));
  });

  testWidgets('Games tab keyboard selection waits for move focus', (
    tester,
  ) async {
    final repository = _FakeExplorerRepository();
    final previewedLines = <_PreviewLineCall>[];
    const firstMoveKey = ValueKey<String>(
      'position-game-notation-active-games-gamebase-1-0',
    );
    const secondMoveKey = ValueKey<String>(
      'position-game-notation-active-games-gamebase-1-1',
    );

    await tester.pumpWidget(
      _harness(
        repository: repository,
        onPreviewUciLine:
            (ucis, {autoplay = true, step}) =>
                previewedLines.add(_PreviewLineCall(ucis, autoplay, step)),
      ),
    );
    await _openGamesTab(tester);
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump(const Duration(milliseconds: 40));

    expect(previewedLines, isEmpty);

    final spaceHandled = await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pump(const Duration(milliseconds: 40));

    expect(spaceHandled, isFalse);
    expect(previewedLines, isEmpty);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump(const Duration(milliseconds: 40));

    expect(previewedLines, isNotEmpty);
    expect(previewedLines.last.autoplay, isFalse);
    expect(previewedLines.last.step, 0);
    expect(find.byKey(firstMoveKey), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump(const Duration(milliseconds: 40));

    expect(previewedLines.last.autoplay, isFalse);
    expect(previewedLines.last.step, 1);
    expect(find.byKey(secondMoveKey), findsOneWidget);

    await _openExplorerTab(tester);
    await tester.pumpAndSettle();
    await _openGamesTab(tester);
    await tester.pumpAndSettle();

    expect(find.byKey(secondMoveKey).hitTestable(), findsOneWidget);
  });

  testWidgets('Games tab defaults to first row without autoplaying', (
    tester,
  ) async {
    final repository = _FakeExplorerRepository();
    final previewedLines = <_PreviewLineCall>[];

    await tester.pumpWidget(
      _harness(
        repository: repository,
        onPreviewUciLine:
            (ucis, {autoplay = true, step}) =>
                previewedLines.add(_PreviewLineCall(ucis, autoplay, step)),
      ),
    );
    await _openGamesTab(tester);
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();

    expect(previewedLines, isEmpty);

    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();

    final container = ProviderScope.containerOf(
      tester.element(find.byType(NotationOpeningPanel)),
    );
    final argsByTab = container.read(boardTabGameArgsByTabIdProvider);

    expect(argsByTab.values.single.gameId, 'gamebase-0');
  });

  testWidgets('Games tab shows bottom filters and applies them', (
    tester,
  ) async {
    final repository = _FakeExplorerRepository();

    await tester.pumpWidget(_harness(repository: repository));
    await _openGamesTab(tester);
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();

    expect(find.text('LV'), findsOneWidget);
    expect(find.text('Rapid'), findsOneWidget);

    await tester.tap(find.text('Rapid'));
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();

    expect(repository.positionGameCalls.last.timeControl, TimeControl.rapid);
  });

  testWidgets('Games tab left arrow at row boundary steps notation back', (
    tester,
  ) async {
    final repository = _FakeExplorerRepository();
    final previewedLines = <_PreviewLineCall>[];
    final notationSteps = <int>[];

    await tester.pumpWidget(
      _harness(
        repository: repository,
        onPreviewUciLine:
            (ucis, {autoplay = true, step}) =>
                previewedLines.add(_PreviewLineCall(ucis, autoplay, step)),
        onNotationStep: (delta) {
          notationSteps.add(delta);
          return false;
        },
      ),
    );
    await _openGamesTab(tester);
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();

    final handled = await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pump(const Duration(milliseconds: 40));

    expect(handled, isTrue);
    expect(notationSteps, [-1]);
    expect(previewedLines, isEmpty);
    final container = ProviderScope.containerOf(
      tester.element(find.byType(NotationOpeningPanel)),
    );
    expect(container.read(rightRailActivePageProvider('__none__')), 2);
  });

  testWidgets('Games tab exits inline notation before row navigation', (
    tester,
  ) async {
    final repository = _FakeExplorerRepository();
    const firstMoveKey = ValueKey<String>(
      'position-game-notation-active-games-gamebase-0-0',
    );

    await tester.pumpWidget(_harness(repository: repository));
    await _openGamesTab(tester);
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();

    expect(find.byKey(firstMoveKey), findsNothing);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump(const Duration(milliseconds: 40));
    expect(find.byKey(firstMoveKey), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pump(const Duration(milliseconds: 40));
    expect(find.byKey(firstMoveKey), findsNothing);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump(const Duration(milliseconds: 40));
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();

    final container = ProviderScope.containerOf(
      tester.element(find.byType(NotationOpeningPanel)),
    );
    final argsByTab = container.read(boardTabGameArgsByTabIdProvider);
    expect(argsByTab.values.single.gameId, 'gamebase-1');
  });

  testWidgets('Games tab hover focuses without previewing or catching Space', (
    tester,
  ) async {
    final repository = _FakeExplorerRepository();
    final previewedLines = <_PreviewLineCall>[];
    const autoplayMoveKey = ValueKey<String>(
      'position-game-notation-active-games-gamebase-0-2',
    );

    await tester.pumpWidget(
      _harness(
        repository: repository,
        previewLineStep: 2,
        previewLineAutoplay: true,
        onPreviewUciLine:
            (ucis, {autoplay = true, step}) =>
                previewedLines.add(_PreviewLineCall(ucis, autoplay, step)),
      ),
    );
    await _openGamesTab(tester);
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();

    final pointer = TestPointer(2, PointerDeviceKind.mouse);
    await tester.sendEventToBinding(
      pointer.hover(tester.getCenter(find.text('Alpha0'))),
    );
    await tester.pump(const Duration(milliseconds: 40));

    expect(previewedLines, isEmpty);
    expect(find.byKey(autoplayMoveKey), findsNothing);

    final spaceHandled = await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pump(const Duration(milliseconds: 40));

    expect(spaceHandled, isFalse);
    expect(previewedLines, isEmpty);
    expect(find.byKey(autoplayMoveKey), findsNothing);
  });

  testWidgets('Games tab notation moves are clickable embedded targets', (
    tester,
  ) async {
    final repository = _FakeExplorerRepository();
    final previewedLines = <_PreviewLineCall>[];
    const secondTokenKey = ValueKey<String>(
      'position-game-notation-token-games-gamebase-0-1',
    );
    const secondActiveKey = ValueKey<String>(
      'position-game-notation-active-games-gamebase-0-1',
    );
    const thirdActiveKey = ValueKey<String>(
      'position-game-notation-active-games-gamebase-0-2',
    );

    await tester.pumpWidget(
      _harness(
        repository: repository,
        onPreviewUciLine:
            (ucis, {autoplay = true, step}) =>
                previewedLines.add(_PreviewLineCall(ucis, autoplay, step)),
      ),
    );
    await _openGamesTab(tester);
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(secondTokenKey));
    await tester.pump(const Duration(milliseconds: 40));

    expect(previewedLines, isNotEmpty);
    expect(previewedLines.last.autoplay, isFalse);
    expect(previewedLines.last.step, 1);
    expect(find.byKey(secondActiveKey), findsOneWidget);

    final container = ProviderScope.containerOf(
      tester.element(find.byType(NotationOpeningPanel)),
    );
    expect(container.read(boardTabGameArgsByTabIdProvider), isEmpty);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump(const Duration(milliseconds: 40));

    expect(previewedLines.last.autoplay, isFalse);
    expect(previewedLines.last.step, 2);
    expect(find.byKey(thirdActiveKey), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();

    final args = container.read(boardTabGameArgsByTabIdProvider).values.single;
    expect(args.gameId, 'gamebase-0');
    expect(args.initialFen, _fenAfterUcis(['e2e4', 'e7e5', 'g1f3']));
  });

  testWidgets(
    'Games tab Enter on inline notation asks before inserting moves',
    (tester) async {
      final repository = _FakeExplorerRepository();
      final insertedLines = <ExplorerContinuationInsertion>[];
      const secondTokenKey = ValueKey<String>(
        'position-game-notation-token-games-gamebase-0-1',
      );

      await tester.pumpWidget(
        _harness(repository: repository, onPlayUciLine: insertedLines.add),
      );
      await _openGamesTab(tester);
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(secondTokenKey));
      await tester.pump(const Duration(milliseconds: 40));
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump(const Duration(milliseconds: 240));

      expect(find.text('Use continuation…'), findsOneWidget);
      expect(find.text('Insert moves'), findsOneWidget);
      expect(find.text('Open game'), findsOneWidget);

      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();

      expect(insertedLines.map((line) => line.ucis), [
        ['e2e4', 'e7e5'],
      ]);
      expect(
        insertedLines.single.sourceLabel,
        'Alpha0 vs Beta0, Keyboard UX Test, 2025-02-01',
      );
      final container = ProviderScope.containerOf(
        tester.element(find.byType(NotationOpeningPanel)),
      );
      expect(container.read(boardTabGameArgsByTabIdProvider), isEmpty);
      expect(container.read(rightRailActivePageProvider('__none__')), 2);
    },
  );

  testWidgets('Games tab insertion keeps Games after parent board updates', (
    tester,
  ) async {
    final repository = _FakeExplorerRepository();
    final insertedLines = <ExplorerContinuationInsertion>[];
    const secondTokenKey = ValueKey<String>(
      'position-game-notation-token-games-gamebase-0-1',
    );

    await tester.pumpWidget(
      _statefulLineInsertionHarness(
        repository: repository,
        insertedLines: insertedLines,
        tabId: 'board-tab',
        recreatePanelOnInsert: true,
      ),
    );
    await _openGamesTab(tester);
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(secondTokenKey));
    await tester.pump(const Duration(milliseconds: 40));
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump(const Duration(milliseconds: 240));
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();

    expect(insertedLines.map((line) => line.ucis), [
      ['e2e4', 'e7e5'],
    ]);
    final container = ProviderScope.containerOf(
      tester.element(find.byType(NotationOpeningPanel)),
    );
    expect(container.read(rightRailActivePageProvider('board-tab')), 2);
  });

  testWidgets(
    'Games tab vertical arrows start the next card at first inline move',
    (tester) async {
      final repository = _FakeExplorerRepository();
      final previewedLines = <_PreviewLineCall>[];
      const secondTokenKey = ValueKey<String>(
        'position-game-notation-token-games-gamebase-0-1',
      );
      const row0ActiveKey = ValueKey<String>(
        'position-game-notation-active-games-gamebase-0-1',
      );
      const row1ActiveKey = ValueKey<String>(
        'position-game-notation-active-games-gamebase-1-0',
      );
      const row1SecondMoveKey = ValueKey<String>(
        'position-game-notation-active-games-gamebase-1-1',
      );

      await tester.pumpWidget(
        _harness(
          repository: repository,
          onPreviewUciLine:
              (ucis, {autoplay = true, step}) =>
                  previewedLines.add(_PreviewLineCall(ucis, autoplay, step)),
        ),
      );
      await _openGamesTab(tester);
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(secondTokenKey));
      await tester.pump(const Duration(milliseconds: 40));

      expect(previewedLines.last.step, 1);
      expect(find.byKey(row0ActiveKey), findsOneWidget);

      previewedLines.clear();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump(const Duration(milliseconds: 40));

      expect(previewedLines, isNotEmpty);
      expect(previewedLines.last.autoplay, isFalse);
      expect(previewedLines.last.step, 0);
      expect(find.byKey(row0ActiveKey), findsNothing);
      expect(find.byKey(row1ActiveKey), findsOneWidget);
      expect(find.byKey(row1SecondMoveKey), findsNothing);

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pump(const Duration(milliseconds: 40));
      expect(find.byKey(row0ActiveKey), findsNothing);
      expect(find.byKey(row1ActiveKey), findsNothing);
      expect(
        find.byKey(
          const ValueKey<String>(
            'position-game-notation-active-games-gamebase-0-0',
          ),
        ),
        findsOneWidget,
      );

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump(const Duration(milliseconds: 40));
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();

      final container = ProviderScope.containerOf(
        tester.element(find.byType(NotationOpeningPanel)),
      );
      final args =
          container.read(boardTabGameArgsByTabIdProvider).values.single;
      expect(args.gameId, 'gamebase-1');
      expect(args.initialFen, _fenAfterUcis(['e2e4']));
    },
  );

  testWidgets('Games tab lets Space bubble to the board shortcut', (
    tester,
  ) async {
    final repository = _FakeExplorerRepository();
    final previewedLines = <_PreviewLineCall>[];

    await tester.pumpWidget(
      _previewFeedbackHarness(
        repository: repository,
        previewedLines: previewedLines,
      ),
    );
    await _openGamesTab(tester);
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();

    final spaceHandled = await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pump(const Duration(milliseconds: 40));

    expect(spaceHandled, isFalse);
    expect(previewedLines, isEmpty);
  });

  testWidgets('Explorer games Enter opens at active inline move', (
    tester,
  ) async {
    final repository = _FakeExplorerRepository();
    final previewedLines = <_PreviewLineCall>[];

    await tester.pumpWidget(
      _harness(
        repository: repository,
        onPreviewUciLine:
            (ucis, {autoplay = true, step}) =>
                previewedLines.add(_PreviewLineCall(ucis, autoplay, step)),
      ),
    );
    await _openExplorerTab(tester);
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();

    await tester.sendKeyEvent(LogicalKeyboardKey.pageDown);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump(const Duration(milliseconds: 40));
    expect(previewedLines.last.step, 0);

    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();

    final container = ProviderScope.containerOf(
      tester.element(find.byType(NotationOpeningPanel)),
    );
    final args = container.read(boardTabGameArgsByTabIdProvider).values.single;

    expect(args.gameId, 'gamebase-0');
    expect(args.initialFen, _fenAfterUcis(['e2e4']));
  });

  testWidgets('Explorer games Enter on inline notation asks before inserting', (
    tester,
  ) async {
    final repository = _FakeExplorerRepository();
    final insertedLines = <ExplorerContinuationInsertion>[];

    await tester.pumpWidget(
      _harness(repository: repository, onPlayUciLine: insertedLines.add),
    );
    await _openExplorerTab(tester);
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();

    await tester.sendKeyEvent(LogicalKeyboardKey.pageDown);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump(const Duration(milliseconds: 40));
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump(const Duration(milliseconds: 240));

    expect(find.text('Use continuation…'), findsOneWidget);
    expect(find.text('Insert moves'), findsOneWidget);
    expect(find.text('Open game'), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();

    expect(insertedLines.map((line) => line.ucis), [
      ['e2e4'],
    ]);
    expect(
      insertedLines.single.sourceLabel,
      'Alpha0 vs Beta0, Keyboard UX Test, 2025-02-01',
    );
    final container = ProviderScope.containerOf(
      tester.element(find.byType(NotationOpeningPanel)),
    );
    expect(container.read(boardTabGameArgsByTabIdProvider), isEmpty);
    expect(container.read(rightRailActivePageProvider('__none__')), 1);
  });

  testWidgets(
    'Explorer games insertion keeps Explorer after parent board updates',
    (tester) async {
      final repository = _FakeExplorerRepository();
      final insertedLines = <ExplorerContinuationInsertion>[];

      await tester.pumpWidget(
        _statefulLineInsertionHarness(
          repository: repository,
          insertedLines: insertedLines,
          tabId: 'board-tab',
          recreatePanelOnInsert: true,
        ),
      );
      await _openExplorerTab(tester);
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();

      await tester.sendKeyEvent(LogicalKeyboardKey.pageDown);
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump(const Duration(milliseconds: 40));
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump(const Duration(milliseconds: 240));
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();

      expect(insertedLines.map((line) => line.ucis), [
        ['e2e4'],
      ]);
      final container = ProviderScope.containerOf(
        tester.element(find.byType(NotationOpeningPanel)),
      );
      expect(container.read(rightRailActivePageProvider('board-tab')), 1);
    },
  );

  testWidgets('Explorer games row has an embedded continuation cursor', (
    tester,
  ) async {
    final repository = _FakeExplorerRepository();
    final previewedMoves = <String>[];
    final previewedLines = <_PreviewLineCall>[];
    const explorerMoveKey = ValueKey<String>(
      'position-game-notation-active-explorer-gamebase-1-0',
    );
    const nextExplorerMoveKey = ValueKey<String>(
      'position-game-notation-active-explorer-gamebase-2-0',
    );

    await tester.pumpWidget(
      _harness(
        repository: repository,
        onPreviewUciMove: previewedMoves.add,
        onPreviewUciLine:
            (ucis, {autoplay = true, step}) =>
                previewedLines.add(_PreviewLineCall(ucis, autoplay, step)),
      ),
    );
    await _openExplorerTab(tester);
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();

    await tester.sendKeyEvent(LogicalKeyboardKey.pageDown);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    expect(previewedLines, isEmpty);
    expect(find.byKey(explorerMoveKey), findsNothing);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump(const Duration(milliseconds: 40));
    expect(previewedLines.last.autoplay, isFalse);
    expect(previewedLines.last.step, 0);
    expect(find.byKey(explorerMoveKey), findsOneWidget);
    final embeddedPreviewCount = previewedLines.length;

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump(const Duration(milliseconds: 40));
    expect(previewedLines.length, greaterThan(embeddedPreviewCount));
    expect(previewedLines.last.autoplay, isFalse);
    expect(previewedLines.last.step, 0);
    expect(find.byKey(explorerMoveKey), findsNothing);
    expect(find.byKey(nextExplorerMoveKey), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pump(const Duration(milliseconds: 40));
    expect(find.byKey(nextExplorerMoveKey), findsNothing);

    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();

    final container = ProviderScope.containerOf(
      tester.element(find.byType(NotationOpeningPanel)),
    );
    final argsByTab = container.read(boardTabGameArgsByTabIdProvider);

    expect(previewedMoves, isEmpty);
    expect(argsByTab.values.single.gameId, 'gamebase-2');
  });

  testWidgets(
    'Explorer games vertical arrows start the next card at first inline move',
    (tester) async {
      final repository = _FakeExplorerRepository();
      final previewedLines = <_PreviewLineCall>[];
      const row0FirstMoveKey = ValueKey<String>(
        'position-game-notation-active-explorer-gamebase-0-0',
      );
      const row0SecondMoveKey = ValueKey<String>(
        'position-game-notation-active-explorer-gamebase-0-1',
      );
      const row1FirstMoveKey = ValueKey<String>(
        'position-game-notation-active-explorer-gamebase-1-0',
      );
      const row1SecondMoveKey = ValueKey<String>(
        'position-game-notation-active-explorer-gamebase-1-1',
      );

      await tester.pumpWidget(
        _harness(
          repository: repository,
          onPreviewUciLine:
              (ucis, {autoplay = true, step}) =>
                  previewedLines.add(_PreviewLineCall(ucis, autoplay, step)),
        ),
      );
      await _openExplorerTab(tester);
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();

      await tester.sendKeyEvent(LogicalKeyboardKey.pageDown);
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump(const Duration(milliseconds: 40));
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump(const Duration(milliseconds: 40));

      expect(previewedLines.last.step, 1);
      expect(find.byKey(row0SecondMoveKey), findsOneWidget);

      previewedLines.clear();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump(const Duration(milliseconds: 40));

      expect(previewedLines, isNotEmpty);
      expect(previewedLines.last.autoplay, isFalse);
      expect(previewedLines.last.step, 0);
      expect(find.byKey(row0SecondMoveKey), findsNothing);
      expect(find.byKey(row1FirstMoveKey), findsOneWidget);
      expect(find.byKey(row1SecondMoveKey), findsNothing);

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump(const Duration(milliseconds: 40));
      expect(find.byKey(row1SecondMoveKey), findsOneWidget);

      previewedLines.clear();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pump(const Duration(milliseconds: 40));

      expect(previewedLines, isNotEmpty);
      expect(previewedLines.last.autoplay, isFalse);
      expect(previewedLines.last.step, 0);
      expect(find.byKey(row0FirstMoveKey), findsOneWidget);
      expect(find.byKey(row0SecondMoveKey), findsNothing);
    },
  );

  testWidgets('modified vertical arrows bubble out of Notation tab', (
    tester,
  ) async {
    final repository = _FakeExplorerRepository();
    final notationSteps = <NotationVerticalDirection>[];

    await tester.pumpWidget(
      _harness(repository: repository, onNotationVertical: notationSteps.add),
    );
    await tester.pumpAndSettle();

    await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
    await tester.pump();

    expect(notationSteps, isEmpty);
  });

  testWidgets('Explorer stays selected when board position changes', (
    tester,
  ) async {
    final repository = _FakeExplorerRepository();

    await tester.pumpWidget(_positionChangingHarness(repository: repository));
    await _openExplorerTab(tester);
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();

    final container = ProviderScope.containerOf(
      tester.element(find.byType(NotationOpeningPanel)),
    );
    expect(container.read(rightRailActivePageProvider('__none__')), 1);

    await tester.tap(find.text('Advance'));
    await tester.pumpAndSettle();

    expect(container.read(rightRailActivePageProvider('__none__')), 1);
  });

  testWidgets(
    'Explorer survives external board move when board pane has focus',
    (tester) async {
      final repository = _FakeExplorerRepository();

      await tester.pumpWidget(
        _externalBoardMoveHarness(repository: repository),
      );
      await _openExplorerTab(tester);
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();

      final container = ProviderScope.containerOf(
        tester.element(find.byType(NotationOpeningPanel)),
      );
      expect(container.read(rightRailActivePageProvider('board-tab')), 1);

      await tester.tap(find.text('Focus board'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Apply move'));
      await tester.pumpAndSettle();

      expect(container.read(rightRailActivePageProvider('board-tab')), 1);
    },
  );

  testWidgets('Explorer keeps the right side as a games table', (tester) async {
    final repository = _FakeExplorerRepository();

    await tester.pumpWidget(_harness(repository: repository));
    await _openExplorerTab(tester);
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();

    expect(find.text('MOVE'), findsOneWidget);
    expect(find.text('Opening Explorer'), findsNothing);
    expect(find.text('Alpha0'), findsOneWidget);
    expect(find.text('Explorer notation'), findsNothing);
    expect(find.text('SCORE'), findsOneWidget);
    expect(find.text('NOTATION'), findsOneWidget);
    expect(find.text('ECO'), findsOneWidget);
    expect(find.text('EVENT'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('EVENT')).dx,
      lessThan(tester.getTopLeft(find.text('NOTATION')).dx),
    );
    expect(find.text('RESULT'), findsNothing);
  });
}

Widget _harness({
  required _FakeExplorerRepository repository,
  void Function(String uci)? onPlayUciMove,
  VoidCallback? onPlayEngineMove,
  void Function(ExplorerContinuationInsertion insertion)? onPlayUciLine,
  void Function(String uci)? onPreviewUciMove,
  void Function(List<String> ucis, {bool autoplay, int? step})?
  onPreviewUciLine,
  ValueChanged<NotationVerticalDirection>? onNotationVertical,
  bool Function(int delta)? onNotationStep,
  bool canGoBack = false,
  bool canGoForward = false,
  VoidCallback? onFirstMove,
  VoidCallback? onPreviousMove,
  VoidCallback? onNextMove,
  VoidCallback? onLastMove,
  VoidCallback? onPreviousGame,
  VoidCallback? onNextGame,
  String? openExplorerShortcutLabel,
  String? firstMoveShortcutLabel,
  String? previousMoveShortcutLabel,
  String? nextMoveShortcutLabel,
  String? lastMoveShortcutLabel,
  String? previousGameShortcutLabel,
  String? nextGameShortcutLabel,
  int previewLineStep = 0,
  bool previewLineAutoplay = false,
  bool positionAutoplaying = false,
  double width = 760,
  double height = 360,
  PlayerOpeningTreeIndex? localOpeningTreeIndex,
  String localOpeningTreeTitle = '',
  bool hideLocalOpeningTreePicker = false,
  Widget? enginePanel,
  bool showEngine = true,
  bool explorerOpenByDefault = false,
  bool reportSelected = false,
  List<Override>? accessOverrides,
  Widget? trailingActions,
  ValueChanged<double>? onFullToolbarWidthChanged,
}) {
  return ProviderScope(
    overrides: [
      ...(accessOverrides ?? desktopPremiumTestOverrides),
      gamebaseRepositoryProvider.overrideWithValue(repository),
      boardSettingsProviderNew.overrideWith(_TestBoardSettingsNotifier.new),
      keyboardShortcutsProvider.overrideWith(
        _TestKeyboardShortcutsNotifier.new,
      ),
    ],
    child: MaterialApp(
      home: Scaffold(
        backgroundColor: kBackgroundColor,
        body: SizedBox(
          width: width,
          height: height,
          child: NotationOpeningPanel(
            notationChild: const Center(child: Text('Notation')),
            currentFen: _initialFen,
            startingFen: _initialFen,
            lineUcis: const <String>[],
            onPlayUciMove: onPlayUciMove ?? (_) {},
            onPlayEngineMove: onPlayEngineMove,
            onPlayUciLine: onPlayUciLine,
            onPreviewUciMove: onPreviewUciMove,
            onPreviewUciLine: onPreviewUciLine,
            previewLineStep: previewLineStep,
            previewLineAutoplay: previewLineAutoplay,
            positionAutoplaying: positionAutoplaying,
            onNotationVertical: onNotationVertical,
            onNotationStep: onNotationStep,
            canGoBack: canGoBack,
            canGoForward: canGoForward,
            onFirstMove: onFirstMove,
            onPreviousMove: onPreviousMove,
            onNextMove: onNextMove,
            onLastMove: onLastMove,
            onPreviousGame: onPreviousGame,
            onNextGame: onNextGame,
            openExplorerShortcutLabel: openExplorerShortcutLabel,
            firstMoveShortcutLabel: firstMoveShortcutLabel,
            previousMoveShortcutLabel: previousMoveShortcutLabel,
            nextMoveShortcutLabel: nextMoveShortcutLabel,
            lastMoveShortcutLabel: lastMoveShortcutLabel,
            previousGameShortcutLabel: previousGameShortcutLabel,
            nextGameShortcutLabel: nextGameShortcutLabel,
            localOpeningTreeIndex: localOpeningTreeIndex,
            localOpeningTreeTitle: localOpeningTreeTitle,
            hideLocalOpeningTreePicker: hideLocalOpeningTreePicker,
            enginePanel: enginePanel,
            showEngine: showEngine,
            explorerOpenByDefault: explorerOpenByDefault,
            reportSelected: reportSelected,
            trailingActions: trailingActions,
            onFullToolbarWidthChanged: onFullToolbarWidthChanged,
          ),
        ),
      ),
    ),
  );
}

void _ignoreExplorerEmptyStateOverflowForTest() {
  final previous = FlutterError.onError;
  FlutterError.onError = (details) {
    if (details.exceptionAsString().contains('A RenderFlex overflowed')) {
      return;
    }
    previous?.call(details);
  };
  addTearDown(() => FlutterError.onError = previous);
}

Future<void> _drainStripTestTimers(WidgetTester tester) async {
  await tester.pump(const Duration(milliseconds: 100));
}

class _PreviewLineCall {
  const _PreviewLineCall(this.ucis, this.autoplay, this.step);

  final List<String> ucis;
  final bool autoplay;
  final int? step;
}

Widget _statefulHarness({
  required _FakeExplorerRepository repository,
  required List<String> playedMoves,
  String? tabId,
  bool recreatePanelOnPlay = false,
}) {
  return _StatefulExplorerHarness(
    repository: repository,
    playedMoves: playedMoves,
    tabId: tabId,
    recreatePanelOnPlay: recreatePanelOnPlay,
  );
}

Widget _statefulLineInsertionHarness({
  required _FakeExplorerRepository repository,
  required List<ExplorerContinuationInsertion> insertedLines,
  String? tabId,
  bool recreatePanelOnInsert = false,
}) {
  return _StatefulLineInsertionHarness(
    repository: repository,
    insertedLines: insertedLines,
    tabId: tabId,
    recreatePanelOnInsert: recreatePanelOnInsert,
  );
}

Widget _previewFeedbackHarness({
  required _FakeExplorerRepository repository,
  required List<_PreviewLineCall> previewedLines,
}) {
  return _PreviewFeedbackHarness(
    repository: repository,
    previewedLines: previewedLines,
  );
}

Widget _positionChangingHarness({required _FakeExplorerRepository repository}) {
  return _PositionChangingHarness(repository: repository);
}

Widget _externalBoardMoveHarness({
  required _FakeExplorerRepository repository,
}) {
  return _ExternalBoardMoveHarness(repository: repository);
}

Widget _notationTapHarness({
  required _FakeExplorerRepository repository,
  required List<int> taps,
}) {
  return _NotationTapHarness(repository: repository, taps: taps);
}

class _PositionChangingHarness extends StatefulWidget {
  const _PositionChangingHarness({required this.repository});

  final _FakeExplorerRepository repository;

  @override
  State<_PositionChangingHarness> createState() =>
      _PositionChangingHarnessState();
}

class _PositionChangingHarnessState extends State<_PositionChangingHarness> {
  List<String> _lineUcis = const <String>[];

  @override
  Widget build(BuildContext context) {
    return ProviderScope(
      overrides: [
        ...desktopPremiumTestOverrides,
        gamebaseRepositoryProvider.overrideWithValue(widget.repository),
        boardSettingsProviderNew.overrideWith(_TestBoardSettingsNotifier.new),
        keyboardShortcutsProvider.overrideWith(
          _TestKeyboardShortcutsNotifier.new,
        ),
      ],
      child: MaterialApp(
        home: Scaffold(
          backgroundColor: kBackgroundColor,
          body: Column(
            children: [
              TextButton(
                onPressed: () {
                  setState(() => _lineUcis = const <String>['e2e4']);
                },
                child: const Text('Advance'),
              ),
              SizedBox(
                width: 760,
                height: 360,
                child: NotationOpeningPanel(
                  notationChild: const Center(child: Text('Notation')),
                  currentFen: _initialFen,
                  startingFen: _initialFen,
                  lineUcis: _lineUcis,
                  onPlayUciMove: (_) {},
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ExternalBoardMoveHarness extends StatefulWidget {
  const _ExternalBoardMoveHarness({required this.repository});

  final _FakeExplorerRepository repository;

  @override
  State<_ExternalBoardMoveHarness> createState() =>
      _ExternalBoardMoveHarnessState();
}

class _ExternalBoardMoveHarnessState extends State<_ExternalBoardMoveHarness> {
  String _fen = _initialFen;
  List<String> _lineUcis = const <String>[];
  final FocusNode _boardFocus = FocusNode(debugLabel: 'fake-board');

  void _applyMove() {
    setState(() {
      _fen = 'rnbqkbnr/pppppppp/8/8/4P3/8/PPPP1PPP/RNBQKBNR b KQkq - 0 1';
      _lineUcis = const <String>['e2e4'];
    });
    _boardFocus.requestFocus();
  }

  @override
  void dispose() {
    _boardFocus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ProviderScope(
      overrides: [
        ...desktopPremiumTestOverrides,
        gamebaseRepositoryProvider.overrideWithValue(widget.repository),
        boardSettingsProviderNew.overrideWith(_TestBoardSettingsNotifier.new),
        keyboardShortcutsProvider.overrideWith(
          _TestKeyboardShortcutsNotifier.new,
        ),
      ],
      child: MaterialApp(
        home: Scaffold(
          backgroundColor: kBackgroundColor,
          body: Column(
            children: [
              Focus(
                focusNode: _boardFocus,
                child: Row(
                  children: [
                    TextButton(
                      onPressed: () => _boardFocus.requestFocus(),
                      child: const Text('Focus board'),
                    ),
                    TextButton(
                      onPressed: _applyMove,
                      child: const Text('Apply move'),
                    ),
                  ],
                ),
              ),
              SizedBox(
                width: 760,
                height: 360,
                child: NotationOpeningPanel(
                  tabId: 'board-tab',
                  notationChild: const Center(child: Text('Notation')),
                  currentFen: _fen,
                  startingFen: _initialFen,
                  lineUcis: _lineUcis,
                  onPlayUciMove: (_) {},
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PreviewFeedbackHarness extends StatefulWidget {
  const _PreviewFeedbackHarness({
    required this.repository,
    required this.previewedLines,
  });

  final _FakeExplorerRepository repository;
  final List<_PreviewLineCall> previewedLines;

  @override
  State<_PreviewFeedbackHarness> createState() =>
      _PreviewFeedbackHarnessState();
}

class _PreviewFeedbackHarnessState extends State<_PreviewFeedbackHarness> {
  int _previewLineStep = 0;
  bool _previewLineAutoplay = false;

  @override
  Widget build(BuildContext context) {
    return ProviderScope(
      overrides: [
        ...desktopPremiumTestOverrides,
        gamebaseRepositoryProvider.overrideWithValue(widget.repository),
        boardSettingsProviderNew.overrideWith(_TestBoardSettingsNotifier.new),
        keyboardShortcutsProvider.overrideWith(
          _TestKeyboardShortcutsNotifier.new,
        ),
      ],
      child: MaterialApp(
        home: Scaffold(
          backgroundColor: kBackgroundColor,
          body: SizedBox(
            width: 760,
            height: 360,
            child: NotationOpeningPanel(
              notationChild: const Center(child: Text('Notation')),
              currentFen: _initialFen,
              startingFen: _initialFen,
              lineUcis: const <String>[],
              previewLineStep: _previewLineStep,
              previewLineAutoplay: _previewLineAutoplay,
              onPlayUciMove: (_) {},
              onPreviewUciLine: (ucis, {autoplay = true, step}) {
                widget.previewedLines.add(
                  _PreviewLineCall(ucis, autoplay, step),
                );
                setState(() {
                  _previewLineStep = step ?? 0;
                  _previewLineAutoplay = autoplay;
                });
              },
            ),
          ),
        ),
      ),
    );
  }
}

class _NotationTapHarness extends StatefulWidget {
  const _NotationTapHarness({required this.repository, required this.taps});

  final _FakeExplorerRepository repository;
  final List<int> taps;

  @override
  State<_NotationTapHarness> createState() => _NotationTapHarnessState();
}

class _NotationTapHarnessState extends State<_NotationTapHarness> {
  List<String> _lineUcis = const <String>[];

  @override
  Widget build(BuildContext context) {
    return ProviderScope(
      overrides: [
        ...desktopPremiumTestOverrides,
        gamebaseRepositoryProvider.overrideWithValue(widget.repository),
        boardSettingsProviderNew.overrideWith(_TestBoardSettingsNotifier.new),
        keyboardShortcutsProvider.overrideWith(
          _TestKeyboardShortcutsNotifier.new,
        ),
      ],
      child: MaterialApp(
        home: Scaffold(
          backgroundColor: kBackgroundColor,
          body: SizedBox(
            width: 760,
            height: 360,
            child: NotationOpeningPanel(
              notationChild: Center(
                child: GestureDetector(
                  key: const ValueKey<String>('notation-move'),
                  behavior: HitTestBehavior.opaque,
                  onTap: () {
                    widget.taps.add(1);
                    setState(() {
                      _lineUcis = const <String>['e2e4'];
                    });
                  },
                  child: const Text('Notation move'),
                ),
              ),
              currentFen: _initialFen,
              startingFen: _initialFen,
              lineUcis: _lineUcis,
              onPlayUciMove: (_) {},
            ),
          ),
        ),
      ),
    );
  }
}

class _StatefulExplorerHarness extends StatefulWidget {
  const _StatefulExplorerHarness({
    required this.repository,
    required this.playedMoves,
    this.tabId,
    this.recreatePanelOnPlay = false,
  });

  final _FakeExplorerRepository repository;
  final List<String> playedMoves;
  final String? tabId;
  final bool recreatePanelOnPlay;

  @override
  State<_StatefulExplorerHarness> createState() =>
      _StatefulExplorerHarnessState();
}

class _StatefulExplorerHarnessState extends State<_StatefulExplorerHarness> {
  String _fen = _initialFen;
  List<String> _lineUcis = const <String>[];
  int _panelGeneration = 0;

  void _play(String uci) {
    widget.playedMoves.add(uci);
    setState(() {
      _fen = _initialFen;
      _lineUcis = List<String>.unmodifiable([..._lineUcis, uci]);
      if (widget.recreatePanelOnPlay) _panelGeneration++;
    });
  }

  @override
  Widget build(BuildContext context) {
    return ProviderScope(
      overrides: [
        ...desktopPremiumTestOverrides,
        gamebaseRepositoryProvider.overrideWithValue(widget.repository),
        boardSettingsProviderNew.overrideWith(_TestBoardSettingsNotifier.new),
        keyboardShortcutsProvider.overrideWith(
          _TestKeyboardShortcutsNotifier.new,
        ),
      ],
      child: MaterialApp(
        home: Scaffold(
          backgroundColor: kBackgroundColor,
          body: SizedBox(
            width: 760,
            height: 360,
            child: NotationOpeningPanel(
              key:
                  widget.recreatePanelOnPlay
                      ? ValueKey<String>('right-rail-$_panelGeneration')
                      : null,
              tabId: widget.tabId,
              notationChild: const Center(child: Text('Notation')),
              currentFen: _fen,
              startingFen: _initialFen,
              lineUcis: _lineUcis,
              onPlayUciMove: _play,
            ),
          ),
        ),
      ),
    );
  }
}

class _StatefulLineInsertionHarness extends StatefulWidget {
  const _StatefulLineInsertionHarness({
    required this.repository,
    required this.insertedLines,
    this.tabId,
    this.recreatePanelOnInsert = false,
  });

  final _FakeExplorerRepository repository;
  final List<ExplorerContinuationInsertion> insertedLines;
  final String? tabId;
  final bool recreatePanelOnInsert;

  @override
  State<_StatefulLineInsertionHarness> createState() =>
      _StatefulLineInsertionHarnessState();
}

class _StatefulLineInsertionHarnessState
    extends State<_StatefulLineInsertionHarness> {
  List<String> _lineUcis = const <String>[];
  int _panelGeneration = 0;

  void _insert(ExplorerContinuationInsertion insertion) {
    widget.insertedLines.add(insertion);
    setState(() {
      _lineUcis = List<String>.unmodifiable([..._lineUcis, ...insertion.ucis]);
      if (widget.recreatePanelOnInsert) _panelGeneration++;
    });
  }

  @override
  Widget build(BuildContext context) {
    return ProviderScope(
      overrides: [
        ...desktopPremiumTestOverrides,
        gamebaseRepositoryProvider.overrideWithValue(widget.repository),
        boardSettingsProviderNew.overrideWith(_TestBoardSettingsNotifier.new),
        keyboardShortcutsProvider.overrideWith(
          _TestKeyboardShortcutsNotifier.new,
        ),
      ],
      child: MaterialApp(
        home: Scaffold(
          backgroundColor: kBackgroundColor,
          body: SizedBox(
            width: 760,
            height: 360,
            child: NotationOpeningPanel(
              key:
                  widget.recreatePanelOnInsert
                      ? ValueKey<String>('right-rail-$_panelGeneration')
                      : null,
              tabId: widget.tabId,
              notationChild: const Center(child: Text('Notation')),
              currentFen: _fenAfterUcis(_lineUcis),
              startingFen: _initialFen,
              lineUcis: _lineUcis,
              onPlayUciMove: (_) {},
              onPlayUciLine: _insert,
            ),
          ),
        ),
      ),
    );
  }
}

Future<void> _openExplorerTab(WidgetTester tester) async {
  await tester.pump();
  final panel = tester.widget<NotationOpeningPanel>(
    find.byType(NotationOpeningPanel),
  );
  final container = ProviderScope.containerOf(
    tester.element(find.byType(NotationOpeningPanel)),
  );
  container
      .read(rightRailActivePageProvider(panel.tabId ?? '__none__').notifier)
      .state = 1;
  await tester.pumpAndSettle();
}

Finder _byDesktopTooltip(String message) => find.byWidgetPredicate(
  (widget) => widget is DesktopTooltip && widget.message == message,
);

Future<void> _openExplorerFromStripIcon(WidgetTester tester) async {
  await tester.pump();
  await tester.tap(find.byIcon(Icons.menu_book_outlined).first);
  await tester.pump();
}

Future<void> _openGamesTab(WidgetTester tester) async {
  await tester.pump();
  final panel = tester.widget<NotationOpeningPanel>(
    find.byType(NotationOpeningPanel),
  );
  final container = ProviderScope.containerOf(
    tester.element(find.byType(NotationOpeningPanel)),
  );
  container
      .read(rightRailActivePageProvider(panel.tabId ?? '__none__').notifier)
      .state = 2;
  await tester.pumpAndSettle();
}

String _fenAfterUcis(List<String> ucis) {
  Position position = Chess.initial;
  for (final uci in ucis) {
    position = position.play(NormalMove.fromUci(uci));
  }
  return position.fen;
}

PlayerOpeningTreeIndex _testLocalOpeningTreeIndex() {
  return buildLocalOpeningTreeIndex(
    treeId: 'local:test-notation',
    databaseId: '/tmp/test-notation.pgn',
    games: <LocalOpeningTreeGameInput>[
      LocalOpeningTreeGameInput(
        id: 'local-notation-1',
        rawPgn: '''
[Event "Local Notation"]
[Site "ChessEver"]
[Date "2026.06.28"]
[Round "1"]
[White "Local White"]
[Black "Local Black"]
[Result "1-0"]

1. e4 e5 2. Nf3 Nc6 1-0
''',
        sourcePath: '/tmp/test-notation.pgn',
        sourceRelativePath: 'test-notation.pgn',
        fileName: 'test-notation.pgn',
        indexInFile: 0,
        fileGameCount: 1,
      ),
    ],
  );
}

class _FakeExplorerRepository extends GamebaseRepository {
  _FakeExplorerRepository({this.moveCount = 20})
    : super(Dio(), baseUrl: 'http://localhost');

  final int moveCount;

  final List<_CapturedPositionGamesQuery> positionGameCalls = [];

  @override
  Future<GamebaseResponse> getMoveAggregates({
    required String fen,
    List<String> moves = const [],
    String? playerId,
    TimeControl? timeControl,
    int? minRating,
    int? maxRating,
    String? color,
    String? result,
    int? yearFrom,
    int? yearTo,
    bool? isOnline,
  }) async {
    await Future<void>.delayed(const Duration(milliseconds: 40));
    return GamebaseResponse(
      status: 'success',
      data: GamebaseData(
        moves: [
          for (final (i, uci) in _legalFirstMoves.take(moveCount).indexed)
            MoveAggregate(
              uci: uci,
              white: 40 + i,
              black: 25,
              draws: 35,
              total: 100 + i,
              lastPlayed: DateTime(2025, 1, 1 + (i % 20)),
            ),
        ],
      ),
    );
  }

  @override
  Future<GamebaseSearchQueryResponse> getPositionGames({
    required String fen,
    List<String> moves = const [],
    String? uci,
    TimeControl? timeControl,
    String? playerId,
    String? color,
    String? result,
    int? minRating,
    int? maxRating,
    int? yearFrom,
    int? yearTo,
    GamebaseSortField? sortBy,
    GamebaseSortDirection? sortDirection,
    bool? isOnline,
    int pageNumber = 0,
    int pageSize = 20,
    int notationPlies = 0,
  }) async {
    await Future<void>.delayed(const Duration(milliseconds: 40));
    positionGameCalls.add(
      _CapturedPositionGamesQuery(timeControl: timeControl),
    );
    return GamebaseSearchQueryResponse(
      status: 'success',
      data: [
        for (var i = 0; i < 25; i++)
          {
            'id': 'gamebase-$i',
            'white': 'Alpha$i',
            'black': 'Beta$i',
            'whiteFed': 'NOR',
            'blackFed': 'USA',
            'whiteTitle': 'GM',
            'blackTitle': 'GM',
            'whiteElo': 2800 - i,
            'blackElo': 2700 + i,
            'result': i.isEven ? '1-0' : '0-1',
            'date': '2025-02-${((i % 20) + 1).toString().padLeft(2, '0')}',
            'event': 'Keyboard UX Test',
            'site': 'Test Site',
            'timeControl': 'BLITZ',
            'isOnline': i.isEven,
            'opening': 'English Opening',
            'variation': 'Symmetrical',
            'eco': 'A29',
            'continuation': const ['e2e4', 'e7e5', 'g1f3'],
          },
      ],
      metadata: GamebasePaginationMetadata(
        pageNumber: pageNumber,
        pageSize: pageSize,
        hasMoreValue: false,
      ),
    );
  }

  @override
  Future<GamebaseGameWithPgn?> getGameWithPgn(String id) async {
    return GamebaseGameWithPgn(
      id: id,
      date: DateTime(2025, 2, 1),
      result: GameResult.whiteWins,
      timeControl: TimeControl.blitz,
      whiteName: 'Alpha',
      blackName: 'Beta',
      pgn:
          '[Event "Keyboard UX Test"]\n'
          '[Site "Test"]\n'
          '[Date "2025.02.01"]\n'
          '[White "Alpha"]\n'
          '[Black "Beta"]\n'
          '[Result "1-0"]\n\n'
          '1. e4 e5 2. Nf3 Nc6 3. Bb5 a6 1-0',
    );
  }
}

class _CapturedPositionGamesQuery {
  const _CapturedPositionGamesQuery({this.timeControl});

  final TimeControl? timeControl;
}

const _legalFirstMoves = [
  'a2a3',
  'a2a4',
  'b2b3',
  'b2b4',
  'c2c3',
  'c2c4',
  'd2d3',
  'd2d4',
  'e2e3',
  'e2e4',
  'f2f3',
  'f2f4',
  'g2g3',
  'g2g4',
  'h2h3',
  'h2h4',
  'b1a3',
  'b1c3',
  'g1f3',
  'g1h3',
];

class _TestBoardSettingsNotifier extends BoardSettingsNotifierNew {
  @override
  Future<BoardSettingsNew> build() async {
    const settings = BoardSettingsNew(useFigurine: false);
    state = const AsyncValue.data(settings);
    return settings;
  }
}

class _TestKeyboardShortcutsNotifier extends KeyboardShortcutsNotifier {
  @override
  Future<BoardShortcutMap> build() async {
    return _shortcutMapOverride ?? BoardShortcutMap(defaultBoardShortcuts());
  }
}
