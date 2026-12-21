import 'package:chessever/desktop/widgets/board_3d/desktop_board_3d.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:chessground/chessground.dart';
import 'package:dartchess/dartchess.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _normal = GameData(
  fen: 'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1',
  sideToMove: Side.white,
  playerSide: PlayerSide.white,
  validMoves: {},
);

void main() {
  testWidgets(
    '3D toolbar menu controls only its board and keeps retry available',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final container = ProviderContainer(
        overrides: [
          board3DFrameBuilderProvider.overrideWithValue(
            (state, commands, receive, interactive) => _TestFrame(receive),
          ),
        ],
      );
      addTearDown(container.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            home: Center(
              child: SizedBox(
                width: 360,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const DesktopBoardViewSelector(
                      workspace: 'board:strip',
                      toolbar: true,
                    ),
                    SizedBox.square(
                      dimension: 360,
                      child: DesktopBoardPresentation(
                        workspace: 'board:strip',
                        showInlineViewSelector: false,
                        game: _normal,
                        pieces: readFen(_normal.fen),
                        orientation: Side.white,
                        premove: null,
                        premovesEnabled: false,
                        shapes: const [],
                        highlights: const {},
                        onMove: (_, {viaDragAndDrop}) {},
                        onPremove: (_) {},
                        flatBoard: const SizedBox.expand(),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.volume_up_outlined), findsNothing);
      expect(find.byIcon(Icons.volume_off_outlined), findsNothing);
      expect(tester.getSize(find.byType(DesktopBoardViewSelector)).width, 58);
      await tester.tap(find.byType(DesktopBoardViewSelector));
      await tester.pumpAndSettle();
      expect(find.text('2D'), findsOneWidget);
      for (final label in ['2D', '3D', 'Immersive']) {
        final option = tester.widget<Text>(find.text(label).last);
        expect(option.style?.color, ChessColors.light.foreground);
      }
      await tester.tap(find.text('3D').last);
      await tester.pumpAndSettle();
      final frame = tester.widget<_TestFrame>(find.byType(_TestFrame));
      frame.onMessage('{"type":"ready"}');
      await tester.pump();
      expect(find.byType(DesktopBoardViewSelector), findsOneWidget);
      expect(find.text('3D'), findsOneWidget);
      await tester.tap(find.text('3D'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Immersive'));
      await tester.pumpAndSettle();
      expect(find.bySemanticsLabel('Close Immersive'), findsOneWidget);
      await tester.tap(find.bySemanticsLabel('Close Immersive'));
      await tester.pumpAndSettle();
      tester
          .widget<_TestFrame>(find.byType(_TestFrame))
          .onMessage('{"type":"error"}');
      await tester.pumpAndSettle();
      await tester.tap(find.byType(DesktopBoardViewSelector));
      await tester.pumpAndSettle();
      expect(find.text('Retry 3D'), findsOneWidget);
      expect(find.byType(_TestFrame), findsNothing);
    },
  );
}

class _TestFrame extends StatelessWidget {
  const _TestFrame(this.onMessage);

  final ValueChanged<String> onMessage;

  @override
  Widget build(BuildContext context) => const SizedBox.expand();
}
