import 'package:chessever/desktop/widgets/desktop_broadcast_position.dart';
import 'package:chessever/desktop/widgets/notation_ladder_view.dart';
import 'package:chessever/desktop/widgets/notation_opening_panel.dart';
import 'package:chessever/screens/chessboard/analysis/chess_game.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _StepIntent extends Intent {
  const _StepIntent();
}

void main() {
  Widget harness(
    double width, {
    bool playing = false,
    bool canBack = true,
    bool canForward = true,
    bool? canStep,
    VoidCallback? onReturnLive,
    ValueChanged<String>? onAction,
  }) => ProviderScope(
    child: MaterialApp(
      home: Align(
        alignment: Alignment.topLeft,
        child: SizedBox(
          width: width,
          child: boardToolbarForTesting(
            canGoBack: canBack,
            canGoForward: canForward,
            canStepForward: canStep,
            onFirst: () => onAction?.call('first'),
            onPrevious: () => onAction?.call('previous'),
            onNext: () => onAction?.call('next'),
            onLast: () => onAction?.call('last'),
            onReturnLive: onReturnLive,
            onPlayPause: () => onAction?.call('replay'),
            isPlaying: playing,
            onPreviousGame: () => onAction?.call('previous-game'),
            onNextGame: () => onAction?.call('next-game'),
            trailingActions: const [
              SizedBox(key: ValueKey('game-actions'), width: 156, height: 40),
            ],
          ),
        ),
      ),
    ),
  );

  testWidgets('broadcast position keeps its place when returning to live', (
    tester,
  ) async {
    var jumps = 0;
    Future<Rect> render(bool replay, {String position = ''}) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Center(
            child: DesktopBroadcastPosition(
              position: position,
              onReturnLive: replay ? () => jumps++ : null,
            ),
          ),
        ),
      );
      return tester.getRect(find.byType(DesktopBroadcastPosition));
    }

    final live = await render(false);
    expect(find.text('Live'), findsOneWidget);
    expect(await render(true), live);
    expect(find.text('Replay'), findsOneWidget);
    await tester.pumpAndSettle();
    expect(await render(true, position: '0.0'), live);
    await tester.pump(const Duration(milliseconds: 40));
    expect(await render(true, position: '0'), live);
    expect(find.text('Replay'), findsOneWidget);
    await tester.tap(find.text('Go live'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(jumps, 1);
    expect(await render(false), live);
    expect(find.text('Go live'), findsNothing);
  });

  testWidgets(
    'live header leaves room for the opening and retains the layout toggle',
    (tester) async {
      final sample = ChessGame.fromPgn('broadcast', '1. e4 e5 2. Nf3 Nc6 *');
      final game = sample.copyWith(
        metadata: {
          ...sample.metadata,
          'Event': 'Winter Masters',
          'Round': '3.5',
          'Date': '2026.12.15',
          'ECO': 'C50',
          ChessGame.metadataIsLiveKey: true,
        },
      );
      final layout = ValueNotifier(NotationLayoutMode.inline);
      addTearDown(layout.dispose);
      List<int> pointer = [1];
      Widget harness(double width) => MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: width,
            height: 160,
            child: NotationLadderView(
              game: game,
              activePointer: pointer,
              onJump: (target) => pointer = target,
              layoutModeController: layout,
              onSwitchLayout: () => layout.value = NotationLayoutMode.ladder,
            ),
          ),
        ),
      );
      await tester.pumpWidget(harness(280));
      await tester.pumpAndSettle();
      expect(find.text('Rd 3'), findsOneWidget);
      expect(find.byIcon(Icons.sensors_rounded), findsNothing);
      await tester.tap(find.byKey(const ValueKey('notation-layout-toggle')));
      await tester.pumpAndSettle();
      expect(layout.value, NotationLayoutMode.ladder);
      await tester.pumpWidget(harness(450));
      await tester.pumpAndSettle();
      expect(find.text('Italian Game'), findsOneWidget);
      expect(pointer, [1]);
      expect(find.text('Back to live'), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 1));
    },
  );

  testWidgets(
    'return to live reuses the last button at the end of a variation',
    (tester) async {
      final actions = <String>[];
      for (final width in [240.0, 440.0]) {
        await tester.pumpWidget(harness(width, onAction: actions.add));
        final last = find.byKey(const ValueKey('board-last-or-live'));
        final originalBounds = tester.getRect(last);
        await tester.pumpWidget(
          harness(
            width,
            canForward: false,
            onReturnLive: () => actions.add('live'),
            onAction: actions.add,
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.getRect(last), originalBounds);
        expect(
          find.byIcon(Icons.sensors_rounded).hitTestable(),
          findsOneWidget,
        );
        await tester.tap(last);
        await tester.pump();
        await tester.pumpWidget(harness(width, onAction: actions.add));
        await tester.pumpAndSettle();
        expect(find.byIcon(Icons.sensors_rounded), findsNothing);
        await tester.tap(last);
        await tester.pump();
      }
      expect(actions, ['live', 'last', 'live', 'last']);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 1));
    },
  );

  testWidgets(
    'five move controls stay equal and above separate game navigation',
    (tester) async {
      final actions = <String>[];
      for (final width in [700.0, 580.0, 400.0, 320.0, 240.0, 220.0, 700.0]) {
        await tester.pumpWidget(harness(width, onAction: actions.add));
        final icons = [
          Icons.first_page_rounded,
          Icons.chevron_left_rounded,
          Icons.play_arrow_rounded,
          Icons.chevron_right_rounded,
          Icons.last_page_rounded,
        ];
        final rects =
            icons
                .map(
                  (icon) => tester.getRect(
                    find
                        .ancestor(
                          of: find.byIcon(icon),
                          matching: find.byType(GestureDetector),
                        )
                        .first,
                  ),
                )
                .toList();
        for (final rect in rects) {
          expect(rect.height, 40);
          expect(rect.width, closeTo(rects.first.width, 0.01));
          expect(rect.width, greaterThan(20));
          expect(rect.top, rects.first.top);
          expect(rect.left, greaterThanOrEqualTo(0));
          expect(rect.right, lessThanOrEqualTo(width));
        }
        final previousGame = find.byIcon(
          Icons.keyboard_double_arrow_left_rounded,
        );
        expect(
          tester.getTopLeft(previousGame).dy,
          greaterThan(rects.first.bottom),
        );
        expect(
          tester.getCenter(find.byIcon(Icons.menu_book_outlined)).dy,
          closeTo(rects.first.center.dy, .01),
        );
        expect(
          tester
              .getCenter(find.byIcon(Icons.keyboard_double_arrow_right_rounded))
              .dy,
          closeTo(tester.getCenter(previousGame).dy, .01),
        );
        for (final icon in [
          ...icons,
          Icons.keyboard_double_arrow_left_rounded,
          Icons.keyboard_double_arrow_right_rounded,
        ]) {
          await tester.tap(find.byIcon(icon));
          await tester.pump();
        }
        expect(tester.takeException(), isNull);
      }
      expect(actions.length, 49);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 1));
    },
  );

  testWidgets(
    'terminal variation disables only manual next, not replay or last',
    (tester) async {
      final actions = <String>[];
      await tester.pumpWidget(
        harness(700, canStep: false, onAction: actions.add),
      );
      await tester.tap(find.byIcon(Icons.chevron_right_rounded));
      await tester.tap(find.byIcon(Icons.play_arrow_rounded));
      await tester.tap(find.byIcon(Icons.last_page_rounded));
      expect(actions, ['replay', 'last']);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();
    },
  );

  testWidgets(
    'end state preserves a working pause button during active replay',
    (tester) async {
      final actions = <String>[];
      await tester.pumpWidget(
        harness(700, playing: true, canForward: false, onAction: actions.add),
      );
      expect(find.byIcon(Icons.play_arrow_rounded), findsNothing);
      await tester.tap(find.byIcon(Icons.pause_rounded));
      await tester.tap(find.byIcon(Icons.chevron_right_rounded));
      await tester.tap(find.byIcon(Icons.last_page_rounded));
      expect(actions, ['replay']);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();
    },
  );

  testWidgets(
    'start and end controls are inert at their respective boundaries',
    (tester) async {
      final actions = <String>[];
      await tester.pumpWidget(
        harness(700, canBack: false, canForward: false, onAction: actions.add),
      );
      for (final icon in [
        Icons.first_page_rounded,
        Icons.chevron_left_rounded,
        Icons.play_arrow_rounded,
        Icons.chevron_right_rounded,
        Icons.last_page_rounded,
      ]) {
        await tester.tap(find.byIcon(icon));
        await tester.pump();
      }
      expect(actions, isEmpty);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();
    },
  );

  testWidgets(
    'focused replay buttons activate without owning arrow navigation',
    (tester) async {
      var arrows = 0;
      var replay = 0;
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: Shortcuts(
              shortcuts: const {
                SingleActivator(LogicalKeyboardKey.arrowRight): _StepIntent(),
              },
              child: Actions(
                actions: {
                  _StepIntent: CallbackAction<_StepIntent>(
                    onInvoke: (_) {
                      arrows++;
                      return null;
                    },
                  ),
                },
                child: Align(
                  alignment: Alignment.topLeft,
                  child: SizedBox(
                    width: 700,
                    child: boardToolbarForTesting(
                      canGoBack: true,
                      canGoForward: true,
                      onFirst: () {},
                      onPrevious: () {},
                      onNext: () {},
                      onLast: () {},
                      onPlayPause: () => replay++,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      Focus.of(
        tester.element(find.byIcon(Icons.play_arrow_rounded)),
      ).requestFocus();
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      expect(replay, 1);
      expect(arrows, 1);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 1));
    },
  );
}
