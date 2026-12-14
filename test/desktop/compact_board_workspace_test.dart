import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/widgets/compact_board_workspace.dart';
import 'package:chessever/desktop/widgets/notation_ladder_view.dart';
import 'package:chessever/desktop/widgets/notation_opening_panel.dart';
import 'package:chessever/screens/chessboard/analysis/chess_game.dart';
import 'package:dartchess/dartchess.dart';

void main() {
  for (final viewport in [const Size(320, 568), const Size(667, 375)]) {
    testWidgets(
      'compact board keeps notation and controls visible at $viewport',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = viewport;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        var playerSelected = false;
        var gameId = 'game-1';
        var moveSteps = 0;
        late ValueChanged<bool> reportVideoAvailability;
        await tester.pumpWidget(
          ProviderScope(
            child: MaterialApp(
              home: Scaffold(
                body: StatefulBuilder(
                  builder:
                      (context, setState) => CompactBoardWorkspace(
                        gameId: gameId,
                        board: SizedBox(
                          height: 280,
                          child: Align(
                            alignment: Alignment.topLeft,
                            child: Text('Position of $gameId'),
                          ),
                        ),
                        moves: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            const Expanded(
                              child: Align(
                                alignment: Alignment.topLeft,
                                child: Text('Move notation'),
                              ),
                            ),
                            boardToolbarForTesting(
                              canGoBack: false,
                              canGoForward: true,
                              onFirst: () {},
                              onPrevious: () {},
                              onNext: () => moveSteps++,
                              onLast: () {},
                              onPlayPause: () {},
                            ),
                          ],
                        ),
                        games: Center(
                          child: GestureDetector(
                            onTap: () => setState(() => gameId = 'game-2'),
                            child: const Text('Select game 2'),
                          ),
                        ),
                        buildVideo: (selected, onClose, onAvailabilityChanged) {
                          playerSelected = selected;
                          reportVideoAvailability = onAvailabilityChanged;
                          return GestureDetector(
                            onTap: onClose,
                            child: const Text('Close video'),
                          );
                        },
                      ),
                ),
              ),
            ),
          ),
        );
        final board = find.text('Position of game-1');
        final notation = find.text('Move notation');
        final games = find.byKey(const ValueKey('compact-board-games'));
        final watch = find.byKey(const ValueKey('compact-board-watch'));
        expect(board.hitTestable(), findsOneWidget);
        expect(notation.hitTestable(), findsOneWidget);
        expect(watch, findsNothing);
        expect(find.text('Board'), findsNothing);
        expect(find.text('Moves'), findsNothing);
        if (viewport.width > viewport.height) {
          expect(
            tester.getTopLeft(notation).dx,
            greaterThan(tester.getTopLeft(board).dx),
          );
          expect(tester.getTopLeft(notation).dy, tester.getTopLeft(board).dy);
        } else {
          expect(
            tester.getTopLeft(notation).dy,
            greaterThan(tester.getBottomLeft(board).dy),
          );
        }
        expect(
          tester.getTopLeft(games).dy,
          greaterThan(tester.getBottomLeft(notation).dy),
        );

        await tester.tap(
          find.byIcon(Icons.chevron_right_rounded).hitTestable(),
        );
        expect(moveSteps, 1);

        reportVideoAvailability(true);
        await tester.pump();
        await tester.tap(watch);
        await tester.pump();
        expect(playerSelected, isTrue);
        await tester.tap(find.text('Close video'));
        await tester.pump();
        expect(playerSelected, isFalse);
        expect(board.hitTestable(), findsOneWidget);
        expect(notation.hitTestable(), findsOneWidget);

        await tester.tap(games);
        await tester.pump();
        expect(find.text('Select game 2').hitTestable(), findsOneWidget);
        await tester.tap(find.byIcon(Icons.arrow_back_rounded).hitTestable());
        await tester.pump();
        expect(board.hitTestable(), findsOneWidget);

        await tester.tap(games);
        await tester.pump();
        await tester.tap(find.text('Select game 2'));
        await tester.pump();
        expect(find.text('Position of game-2').hitTestable(), findsOneWidget);
        expect(notation.hitTestable(), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(seconds: 1));
      },
    );
  }
  for (final mode in NotationLayoutMode.values) {
    testWidgets(
      'portrait game scrolls through the board and ${mode.name} notation',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(390, 650);
        addTearDown(tester.view.reset);
        final scroll = ScrollController();
        final layout = ValueNotifier(mode);
        addTearDown(scroll.dispose);
        addTearDown(layout.dispose);
        final moves = List.generate(
          40,
          (i) => '${i * 2 + 1}. Nf3 Nf6 ${i * 2 + 2}. Ng1 Ng8',
        ).join(' ');
        final game = ChessGame.fromPgn('long-game', '$moves *');
        const boardKey = ValueKey('chessboard');
        var gameId = 'first';
        late StateSetter selectGame;
        final activePointer = ValueNotifier<List<int>>(const []);
        addTearDown(activePointer.dispose);
        await tester.pumpWidget(
          ProviderScope(
            child: MaterialApp(
              home: Scaffold(
                body: StatefulBuilder(
                  builder: (context, setState) {
                    selectGame = setState;
                    return CompactBoardWorkspace(
                      gameId: gameId,
                      pageScrollController: scroll,
                      board: const ColoredBox(
                        key: boardKey,
                        color: Colors.black,
                        child: SizedBox(height: 470),
                      ),
                      moves: NotationOpeningPanel(
                        currentFen: Chess.initial.fen,
                        startingFen: Chess.initial.fen,
                        lineUcis: const [],
                        showExplorer: false,
                        onPlayUciMove: (_) {},
                        canGoForward: true,
                        onNextMove: () => activePointer.value = const [149],
                        notationChild: ValueListenableBuilder(
                          valueListenable: activePointer,
                          builder:
                              (context, pointer, _) => NotationLadderView(
                                game: game,
                                activePointer: pointer,
                                useFigurine: false,
                                layoutModeController: layout,
                                scrollController: scroll,
                                onJump: (_) {},
                              ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(scroll.positions, hasLength(1));
        expect(scroll.position.maxScrollExtent, greaterThan(400));

        final board = find.byKey(boardKey);
        final transport = find.byIcon(Icons.chevron_right_rounded);
        final notation = find.byType(NotationLadderView);
        expect(
          tester.getTopLeft(transport).dy,
          greaterThan(tester.getBottomLeft(board).dy),
        );
        expect(
          tester.getTopLeft(notation).dy,
          greaterThan(tester.getBottomLeft(transport).dy),
        );

        // A move selection must not scroll the whole page away from the board.
        await tester.tap(transport);
        await tester.pumpAndSettle();
        expect(scroll.offset, 0);

        await tester.dragFrom(const Offset(195, 425), const Offset(0, -360));
        await tester.pumpAndSettle();
        expect(tester.getTopLeft(board).dy, lessThan(0));
        final fromNotation = scroll.offset;
        final visibleNotation = tester
            .getRect(notation)
            .intersect(const Rect.fromLTWH(0, 0, 390, 650));
        await tester.dragFrom(visibleNotation.center, const Offset(0, -230));
        await tester.pumpAndSettle();
        expect(scroll.offset, greaterThan(fromNotation));

        selectGame(() => gameId = 'second');
        await tester.pumpAndSettle();
        expect(scroll.offset, 0);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(seconds: 1));
      },
    );
  }
}
