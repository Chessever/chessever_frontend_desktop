import 'package:chessever/desktop/state/board_tab_sound_mute.dart';
import 'package:chessever/desktop/widgets/board_3d/desktop_board_3d.dart';
import 'package:chessever/desktop/widgets/board_game_info_strip.dart';
import 'package:chessever/providers/board_settings_provider_new.dart';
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
  testWidgets('game strip controls its own board view and sound', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final container = ProviderContainer(
      overrides: [
        boardSettingsProviderNew.overrideWith(_BoardSettingsForStrip.new),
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
          home: Center(
            child: SizedBox(
              width: 360,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const BoardGameInfoStrip(
                    tabId: 'strip',
                    title: 'World Championship',
                    round: 'Game 12',
                    boardNumber: 1,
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
    expect(
      find.text('World Championship  /  Game 12  /  Board 1'),
      findsOneWidget,
    );
    await tester.tap(find.byIcon(Icons.volume_up_outlined));
    await tester.pumpAndSettle();
    expect(container.read(isBoardTabSoundMutedProvider('strip')), isTrue);
    expect(container.read(isBoardTabSoundMutedProvider('another')), isFalse);
    await tester.tap(find.byIcon(Icons.volume_off_outlined));
    await tester.pumpAndSettle();
    expect(container.read(isBoardTabSoundMutedProvider('strip')), isFalse);

    await tester.tap(find.text('2D'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('3D'));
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
    expect(find.text('Retry 3D'), findsOneWidget);
    expect(find.byType(_TestFrame), findsNothing);
  });
}

class _BoardSettingsForStrip extends BoardSettingsNotifierNew {
  @override
  Future<BoardSettingsNew> build() async => const BoardSettingsNew();
}

class _TestFrame extends StatelessWidget {
  const _TestFrame(this.onMessage);

  final ValueChanged<String> onMessage;

  @override
  Widget build(BuildContext context) => const SizedBox.expand();
}
