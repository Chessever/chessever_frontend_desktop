import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:chessever/desktop/widgets/compact_board_workspace.dart';

void main() {
  for (final viewport in [const Size(320, 568), const Size(667, 375)]) {
    testWidgets('compact board views fit and respond at $viewport', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = viewport;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      var playerSelected = false;
      var gameId = 'game-1';
      late ValueChanged<bool> reportVideoAvailability;
      late StateSetter updateGame;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) {
                updateGame = setState;
                return CompactBoardWorkspace(
                  gameId: gameId,
                  board: Text('Position of $gameId'),
                  moves: const Text('Move notation'),
                  games: const Text('Event games'),
                  buildVideo: (selected, onClose, onAvailabilityChanged) {
                    playerSelected = selected;
                    reportVideoAvailability = onAvailabilityChanged;
                    return GestureDetector(
                      onTap: onClose,
                      child: const Text('Close video'),
                    );
                  },
                );
              },
            ),
          ),
        ),
      );
      expect(find.text('Position of game-1').hitTestable(), findsOneWidget);
      expect(find.text('Watch'), findsNothing);

      reportVideoAvailability(true);
      await tester.pump();
      final board = find.byKey(const ValueKey('compact-board-board'));
      final moves = find.byKey(const ValueKey('compact-board-moves'));
      final watch = find.byKey(const ValueKey('compact-board-watch'));
      for (final button in [board, moves, watch]) {
        expect(tester.getSize(button).height, 44);
        expect(tester.getSize(button).width, greaterThanOrEqualTo(44));
      }
      if (viewport.width > viewport.height) {
        expect(tester.getTopLeft(board).dx, tester.getTopLeft(moves).dx);
      } else {
        expect(tester.getTopLeft(board).dy, tester.getTopLeft(moves).dy);
      }
      await tester.tap(moves);
      await tester.pump();
      expect(find.text('Move notation').hitTestable(), findsOneWidget);
      expect(find.text('Position of game-1').hitTestable(), findsNothing);

      await tester.tap(watch);
      await tester.pump();
      expect(playerSelected, isTrue);
      await tester.tap(find.text('Close video'));
      await tester.pump();
      expect(playerSelected, isFalse);
      expect(find.text('Position of game-1').hitTestable(), findsOneWidget);

      await tester.tap(find.text('Games'));
      await tester.pump();
      expect(find.text('Event games').hitTestable(), findsOneWidget);
      updateGame(() => gameId = 'game-2');
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.text('Position of game-2').hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
