import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/widgets/compact_board_workspace.dart';
import 'package:chessever/desktop/widgets/notation_opening_panel.dart';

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
}
