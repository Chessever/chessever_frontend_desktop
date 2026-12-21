import 'dart:async';
import 'dart:convert';

import 'package:chessever/desktop/widgets/board_3d/board_3d_moves.dart';
import 'package:chessever/desktop/widgets/board_3d/desktop_board_3d.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:chessground/chessground.dart';
import 'package:dartchess/dartchess.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _normal = GameData(
  fen: 'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1',
  sideToMove: Side.white,
  playerSide: PlayerSide.white,
  validMoves: {
    Square.e2: {Square.e3, Square.e4},
  },
);

void main() {
  test('3D move routing uses Flutter legal destinations', () {
    final moves = Board3DMoves(
      _normal,
      readFen(_normal.fen),
      premovesEnabled: true,
    );
    expect(moves.resolve(Square.e2, Square.e4)?.move.uci, 'e2e4');
    expect(moves.resolve(Square.e2, Square.e7), isNull);
    expect(moves.resolve(Square.e7, Square.e5), isNull);
  });

  test(
    '3D promotions wait for a role and premove promotions queue a queen',
    () {
      const fen = '7k/P7/8/8/8/8/8/7K';
      final pieces = readFen(fen);
      final legal = Board3DMoves(
        const GameData(
          fen: fen,
          sideToMove: Side.white,
          playerSide: PlayerSide.white,
          validMoves: {
            Square.a7: {Square.a8},
          },
        ),
        pieces,
        premovesEnabled: true,
      ).resolve(Square.a7, Square.a8);
      expect(legal?.kind, Board3DMoveKind.promotion);
      expect(legal?.move.promotion, isNull);

      const waiting = GameData(
        fen: fen,
        sideToMove: Side.black,
        playerSide: PlayerSide.white,
        validMoves: {},
      );
      final queued = Board3DMoves(
        waiting,
        pieces,
        premovesEnabled: true,
      ).resolve(Square.a7, Square.a8);
      expect(queued?.kind, Board3DMoveKind.premove);
      expect(queued?.move.uci, 'a7a8q');
      expect(
        Board3DMoves(
          waiting,
          pieces,
          premovesEnabled: false,
        ).resolve(Square.a7, Square.a8),
        isNull,
      );
    },
  );

  testWidgets('3D validates bridge revisions, clears premoves and falls back', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final position = ValueNotifier(_normal);
    final premoves = <Move?>[];
    final moves = <Move>[];
    final rendererCommands = <Object?>[];
    final navigation = <String>[];
    var pictureInPictureToggles = 0;
    StreamSubscription<String>? commandSubscription;
    const workspace = 'test-3d';
    final container = ProviderContainer(
      overrides: [
        board3DFrameBuilderProvider.overrideWithValue((
          stateMessage,
          commands,
          onMessage,
          interactive,
        ) {
          commandSubscription ??= commands.listen((command) {
            rendererCommands.add(jsonDecode(command)['type']);
          });
          return _TestFrame(stateMessage, onMessage);
        }),
      ],
    );
    addTearDown(container.dispose);
    addTearDown(position.dispose);
    addTearDown(() => commandSubscription?.cancel());
    final dispatcher = tester.platformDispatcher;
    addTearDown(dispatcher.clearPlatformBrightnessTestValue);
    dispatcher.platformBrightnessTestValue = Brightness.dark;
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          darkTheme: AppTheme.darkTheme,
          home: ValueListenableBuilder(
            valueListenable: position,
            builder:
                (context, game, _) => Center(
                  child: SizedBox.square(
                    dimension: 480,
                    child: DesktopBoardPresentation(
                      workspace: workspace,
                      game: game,
                      pieces: readFen(game.fen),
                      players: const (
                        white: (
                          name: 'White Player',
                          detail: 'GM 2700',
                          clock: '5:00',
                        ),
                        black: (
                          name: 'Black Player',
                          detail: '',
                          clock: '4:59',
                        ),
                      ),
                      orientation: Side.white,
                      premove: const NormalMove(from: Square.d2, to: Square.d4),
                      premovesEnabled: true,
                      shapes: const [],
                      highlights: const {},
                      onMove: (move, {viaDragAndDrop}) => moves.add(move),
                      onPremove: premoves.add,
                      onStep: (step) => navigation.add('step $step'),
                      onJump: (jump) => navigation.add('jump $jump'),
                      onPreviousBoard: () => navigation.add('previous board'),
                      onNextBoard: () => navigation.add('next board'),
                      pictureInPictureControl: (
                        onPress: () {
                          pictureInPictureToggles++;
                        },
                        selected: false,
                      ),
                      flatBoard: const Text('Flat board'),
                    ),
                  ),
                ),
          ),
        ),
      ),
    );
    expect(find.text('Flat board'), findsOneWidget);
    expect(find.byType(_TestFrame), findsNothing);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.tap(find.text('2D'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Immersive'));
    await tester.pumpAndSettle();

    _TestFrame frame() => tester.widget<_TestFrame>(find.byType(_TestFrame));
    int revision() =>
        jsonDecode(frame().stateMessage)['value']['revision'] as int;
    void pick(int revision, String from, String to, {bool drag = false}) {
      frame().onMessage(
        jsonEncode({
          'type': 'square',
          'revision': revision,
          'from': from,
          'to': to,
          'drag': drag,
        }),
      );
    }

    frame().onMessage('{"type":"ready"}');
    await tester.pump();
    expect(jsonDecode(frame().stateMessage)['value']['active'], isTrue);
    expect(jsonDecode(frame().stateMessage)['value']['immersive'], isTrue);
    await tester.tap(find.bySemanticsLabel('Open picture in picture'));
    await tester.pump();
    expect(pictureInPictureToggles, 1);
    expect(jsonDecode(frame().stateMessage)['value']['immersive'], isTrue);
    expect(
      jsonDecode(frame().stateMessage)['value']['players']['white']['name'],
      'White Player',
    );

    Color toolbarSurface() {
      final ancestors = find.ancestor(
        of: find.text('Theme'),
        matching: find.byType(DecoratedBox),
      );
      return (tester.widget<DecoratedBox>(ancestors.first).decoration
              as BoxDecoration)
          .color!;
    }

    final before = jsonDecode(frame().stateMessage)['value']['studio'];
    expect(toolbarSurface(), const Color(0xff202226));
    dispatcher.platformBrightnessTestValue = Brightness.light;
    await tester.pumpAndSettle();
    expect(toolbarSurface(), ChessColors.light.panel);
    expect(
      tester.widget<Text>(find.text('Theme')).style?.color,
      ChessColors.light.secondary,
    );
    expect(jsonDecode(frame().stateMessage)['value']['studio'], before);
    final toolbarTop = tester.getTopLeft(find.text('Lighting')).dy;
    await tester.tap(find.text('Lighting'));
    await tester.pumpAndSettle();
    expect(
      tester.getBottomRight(find.textContaining('Brightness')).dy,
      lessThan(toolbarTop),
    );
    await tester.tap(find.text('Dramatic'));
    await tester.pumpAndSettle();
    expect(
      jsonDecode(frame().stateMessage)['value']['studio']['lighting']['preset'],
      'dramatic',
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.textContaining('Brightness'), findsNothing);
    expect(jsonDecode(frame().stateMessage)['value']['immersive'], isTrue);

    await tester.tap(find.text('Camera'));
    await tester.pumpAndSettle();
    expect(find.text('Virtual Hologram'), findsOneWidget);
    final perspectiveResponse = find.text('Perspective response');
    await tester.ensureVisible(perspectiveResponse);
    await tester.pumpAndSettle();
    expect(find.text('Horizontal response').hitTestable(), findsNothing);
    await tester.tap(perspectiveResponse);
    await tester.pumpAndSettle();
    final horizontal = find.text('Horizontal response');
    await tester.ensureVisible(horizontal);
    await tester.pumpAndSettle();
    expect(horizontal.hitTestable(), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Close camera options'));
    await tester.pumpAndSettle();
    expect(find.text('Virtual Hologram'), findsNothing);

    await tester.tap(find.text('Camera'));
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(40, 40));
    await tester.pumpAndSettle();
    expect(find.text('Virtual Hologram'), findsNothing);

    await tester.tap(find.bySemanticsLabel('Previous board'));
    await tester.tap(find.bySemanticsLabel('First position'));
    await tester.tap(find.bySemanticsLabel('Next move'));
    await tester.tap(find.bySemanticsLabel('Latest position'));
    await tester.tap(find.bySemanticsLabel('Next board'));
    expect(navigation, [
      'previous board',
      'jump -1',
      'step 1',
      'jump 1',
      'next board',
    ]);

    await tester.tap(find.text('Classic'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Halloween'));
    await tester.pumpAndSettle();
    expect(
      jsonDecode(frame().stateMessage)['value']['studio']['theme'],
      'halloween',
    );

    frame().onMessage('{"type":"key","code":"Escape"}');
    await tester.pumpAndSettle();
    expect(jsonDecode(frame().stateMessage)['value']['immersive'], isFalse);
    await tester.tap(find.text('Top View'));
    await tester.pumpAndSettle();
    expect(
      jsonDecode(frame().stateMessage)['value']['studio']['view']['preset'],
      'overhead',
    );

    await tester.tap(find.text('Halloween'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Diwali'));
    await tester.pumpAndSettle();
    expect(
      jsonDecode(frame().stateMessage)['value']['studio']['theme'],
      'diwali',
    );

    await tester.tap(find.text('Diwali'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Christmas'));
    await tester.pumpAndSettle();
    expect(
      jsonDecode(frame().stateMessage)['value']['studio']['theme'],
      'christmas',
    );

    await tester.tap(find.text('Depth View'));
    await tester.pumpAndSettle();
    expect(rendererCommands, isEmpty);
    await tester.tap(find.text('Continue to camera'));
    await tester.pumpAndSettle();
    expect(rendererCommands, ['startCamera']);
    frame().onMessage('{"type":"camera","message":"Tracking active"}');
    await tester.pump();
    expect(find.text('Tracking active'), findsOneWidget);
    await tester.tap(find.text('Depth View'));
    await tester.pumpAndSettle();
    expect(rendererCommands, ['startCamera', 'stopCamera']);

    final exporting = container.read(
      board3DExportingProvider(workspace).notifier,
    );
    exporting.state = true;
    await tester.pump();
    expect(find.text('Flat board'), findsOneWidget);
    expect(find.byType(_TestFrame), findsNothing);
    expect(find.byType(_TestFrame, skipOffstage: false), findsOneWidget);
    exporting.state = false;
    await tester.pump();
    expect(find.byType(_TestFrame), findsOneWidget);

    final oldRevision = revision();
    pick(oldRevision, 'd4', 'd4');
    expect(premoves, [null]);
    // A fast flick whose move events were coalesced away still lands when
    // pointerdown and pointerup fall on different squares.
    pick(oldRevision, 'e2', 'e4', drag: false);
    expect(moves.map((m) => m.uci), ['e2e4']);
    moves.clear();

    position.value = const GameData(
      fen: 'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR b KQkq - 0 1',
      sideToMove: Side.black,
      playerSide: PlayerSide.white,
      validMoves: {},
    );
    await tester.pump();
    expect(revision(), greaterThan(oldRevision));
    pick(oldRevision, 'e2', 'e4', drag: true);
    expect(premoves, [null]);
    expect(moves, isEmpty);
    pick(revision(), 'e2', 'e4', drag: true);
    expect(premoves.last?.uci, 'e2e4');

    position.value = const GameData(
      fen: '7k/P7/8/8/8/8/8/7K w - - 0 1',
      sideToMove: Side.white,
      playerSide: PlayerSide.white,
      validMoves: {
        Square.a7: {Square.a8},
      },
    );
    await tester.pump();
    pick(revision(), 'a7', 'a8', drag: true);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Knight'));
    await tester.pumpAndSettle();
    expect(moves.single.uci, 'a7a8n');

    frame().onMessage('{"type":"error"}');
    await tester.pump();
    expect(find.text('Flat board'), findsOneWidget);
    expect(find.text('Retry 3D'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 250));
    await tester.pump();
  });
}

class _TestFrame extends StatelessWidget {
  const _TestFrame(this.stateMessage, this.onMessage);

  final String stateMessage;
  final ValueChanged<String> onMessage;

  @override
  Widget build(BuildContext context) => const SizedBox.expand();
}
