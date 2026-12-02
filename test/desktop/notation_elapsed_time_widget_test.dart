import 'dart:io';
import 'dart:ui' as ui;
import 'package:chessever/desktop/utils/notation_move_timing.dart';
import 'package:chessever/desktop/widgets/desktop_tooltip.dart';
import 'package:chessever/desktop/widgets/notation_ladder_view.dart';
import 'package:chessever/screens/chessboard/analysis/chess_game.dart';
import 'package:chessever/screens/chessboard/notation/notation_tree.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> showGame(
  WidgetTester tester,
  ChessGame game,
  NotationLayoutMode mode, {
  ValueChanged<List<int>>? onJump,
  List<int> active = const [],
  double width = 780,
}) async {
  final layout = ValueNotifier(mode);
  addTearDown(layout.dispose);
  await tester.pumpWidget(
    MaterialApp(
      theme: ThemeData.dark(),
      home: Scaffold(
        body: SizedBox(
          width: width,
          height: 560,
          child: NotationLadderView(
            game: game,
            activePointer: active,
            onJump: onJump ?? (_) {},
            showHeader: false,
            layoutModeController: layout,
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  for (final mode in NotationLayoutMode.values) {
    testWidgets('${mode.name} shows elapsed across the Game 7 bonus', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1000, 1800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final game = ChessGame.fromPgn('world-championship-game-7', _game7);
      final before = exportGameToPgn(game);
      await showGame(tester, game, mode, active: const [80]);
      for (final (spent, remaining) in const [
        ('6s', '1:44'),
        ('15s', '2:05'),
        ('1m6s', '30:38'),
        ('48s', '31:17'),
        ('5m13s', '25:55'),
        ('16m55s', '14:52'),
        ('21s', '26:04'),
        ('45s', '14:37'),
        ('3s', '26:31'),
        ('2m17s', '12:50'),
      ]) {
        expect(
          find.byWidgetPredicate(
            (w) =>
                w is DesktopTooltip &&
                w.message == 'Time spent: $spent\nTime remaining: $remaining',
          ),
          findsOneWidget,
          reason: 'Expected $spent spent with $remaining left',
        );
      }
      expect(find.text('25:55'), findsNothing);
      expect(game.mainline[80].clockTime, '0:25:55');
      expect(exportGameToPgn(game), before);
      expect(before, contains('[TimeControl "40/7200:1800+30"]'));
      final reopened = ChessGame.fromPgn('reopened-game-7', before);
      final replay = NotationMoveTimingIndex.fromGame(reopened);
      expect(replay.at([78])?.label, '1m6s');
      expect(replay.at([80])?.label, '5m13s');
      expect(replay.at([83])?.label, '45s');
    });
    testWidgets('${mode.name} does not fall back mid-transition', (
      tester,
    ) async {
      final game = ChessGame.fromPgn(
        'ambiguous-period-clock',
        '[TimeControl "2/60:30+2"]\n\n'
            '1. e4 {[%clk 0:00:59]} e5 {[%clk 0:00:58]} '
            '2. Nf3 {[%clk 0:00:57]} Nc6 {[%clk 0:00:56]} '
            '3. Bb5 {[%clk 0:00:48]} a6 {[%clk 0:00:46]} *',
      );
      await showGame(tester, game, mode);
      for (final clock in ['0:57', '0:56', '0:48', '0:46']) {
        expect(find.text(clock), findsNothing);
      }
      expect(game.mainline[2].clockTime, '0:00:57');
    });
    testWidgets('${mode.name} displays time spent instead of remaining clock', (
      tester,
    ) async {
      final game = ChessGame.fromPgn(
        'elapsed',
        '[TimeControl "60+2"]\n\n'
            '1. e4 {[%clk 0:00:59]} e5 {[%clk 0:00:58]} '
            '2. Nf3 {[%clk 0:00:57]} Nc6 {[%clk 0:00:55]} *',
      );
      final before = exportGameToPgn(game);
      await showGame(tester, game, mode);
      expect(find.text('3s'), findsOneWidget);
      expect(find.text('4s'), findsNWidgets(2));
      expect(find.text('5s'), findsOneWidget);
      expect(find.text('0:59'), findsNothing);
      expect(game.mainline.first.clockTime, '0:00:59');
      expect(exportGameToPgn(game), before);
      expect(tester.takeException(), isNull);
    });
    testWidgets(
      '${mode.name} direct EMT wins and raw machine comments stay hidden',
      (tester) async {
        final game = ChessGame.fromPgn(
          'emt',
          '1. e4 {Human prose [%emt 0:00:07.25] [%clk 0:09:00]} *',
        );
        await showGame(tester, game, mode);
        expect(find.text('7.25s'), findsOneWidget);
        expect(find.textContaining('Human prose'), findsWidgets);
        expect(find.textContaining('[%emt'), findsNothing);
        expect(find.text('9:00'), findsNothing);
        expect(
          game.mainline.first.comments!.single,
          contains('[%emt 0:00:07.25]'),
        );
        expect(game.mainline.first.clockTime, '0:09:00');
      },
    );
    testWidgets('${mode.name} unknown control never invents an elapsed label', (
      tester,
    ) async {
      await showGame(
        tester,
        ChessGame.fromPgn(
          'unknown',
          '1. e4 {[%clk 0:00:59]} e5 {[%clk 0:00:58]} *',
        ),
        mode,
      );
      expect(
        find.byWidgetPredicate(
          (w) => w is DesktopTooltip && w.message.startsWith('Time spent:'),
        ),
        findsNothing,
      );
      expect(find.text('0s'), findsNothing);
      // Without a usable elapsed time the remaining clock still shows.
      expect(find.text('0:59'), findsOneWidget);
      expect(find.text('0:58'), findsOneWidget);
    });
    testWidgets(
      '${mode.name} remaining-clock fallback keeps the red under-30s cue',
      (tester) async {
        await showGame(
          tester,
          ChessGame.fromPgn(
            'scramble',
            '1. e4 {[%clk 0:00:45]} e5 {[%clk 0:00:25]} *',
          ),
          mode,
        );
        expect(
          tester.widget<Text>(find.text('0:45')).style!.color,
          isNot(kRedColor),
        );
        final low = tester.widget<Text>(find.text('0:25')).style!;
        expect(low.color, kRedColor);
        expect(low.fontWeight, FontWeight.w700);
      },
    );
    testWidgets(
      '${mode.name} elapsed time is neutral, not a red low-clock warning',
      (tester) async {
        final game = ChessGame.fromPgn(
          'quick',
          '[TimeControl "30"]\n\n1. e4 {[%clk 0:00:29]} *',
        );
        await showGame(tester, game, mode);
        expect(
          tester.widget<Text>(find.text('1s')).style!.color,
          const Color(0xFF8E8E93),
        );
        expect(
          tester.widget<Text>(find.text('1s')).style!.color,
          isNot(kRedColor),
        );
        expect(
          tester.widget<Text>(find.text('1s')).style!.fontWeight,
          FontWeight.w500,
        );
        await showGame(tester, game, mode, active: const [0]);
        expect(
          tester.widget<Text>(find.text('1s')).style!.color,
          kBackgroundColor.withValues(alpha: 0.85),
        );
      },
    );
    testWidgets(
      '${mode.name} passive hover shows both times and click still jumps',
      (tester) async {
        final jumps = <List<int>>[];
        final game = ChessGame.fromPgn(
          'hover',
          '[TimeControl "60+2"]\n\n1. e4 {[%clk 0:00:59]} *',
        );
        await showGame(tester, game, mode, onJump: jumps.add);
        const message = 'Time spent: 3s\nTime remaining: 0:59';
        expect(
          find.byWidgetPredicate(
            (w) => w is DesktopTooltip && w.message == message,
          ),
          findsOneWidget,
        );
        final mouse = await tester.createGesture(
          kind: ui.PointerDeviceKind.mouse,
        );
        await mouse.addPointer(location: Offset.zero);
        addTearDown(mouse.removePointer);
        await mouse.moveTo(tester.getCenter(find.text('3s')));
        await tester.pump(const Duration(milliseconds: 600));
        await tester.pumpAndSettle();
        expect(find.text(message), findsOneWidget);
        expect(jumps, isEmpty);
        await tester.tap(find.text('3s'));
        await tester.pumpAndSettle();
        expect(jumps, [
          <int>[0],
        ]);
        expect(tester.takeException(), isNull);
      },
    );
    testWidgets(
      '${mode.name} variation clocks and jump pointers stay branch-local',
      (tester) async {
        final game = ChessGame.fromPgn(
          'branch',
          '[TimeControl "60+2"]\n\n'
              '1. e4 {[%clk 0:00:59]} e5 {[%clk 0:00:58]} '
              '(1... c5 {[%clk 0:00:54]} 2. Nf3 {[%clk 0:00:56]}) '
              '2. Nf3 {[%clk 0:00:57]} *',
        );
        final jumps = <List<int>>[];
        await showGame(tester, game, mode, onJump: jumps.add);
        expect(find.text('8s'), findsOneWidget);
        expect(find.text('5s'), findsOneWidget);
        await tester.tap(find.text('8s'));
        await tester.pumpAndSettle();
        expect(jumps, [
          <int>[0, 0, 0],
        ]);
      },
    );
    testWidgets(
      '${mode.name} new clock and metadata-only changes invalidate timing cache',
      (tester) async {
        final game = ChessGame.fromPgn(
          'live',
          '[TimeControl "60+2"]\n\n1. e4 {[%clk 0:00:59]} *',
        );
        await showGame(tester, game, mode);
        expect(find.text('3s'), findsOneWidget);
        final updated = game.copyWith(
          mainline: [game.mainline.first.copyWith(clockTime: '0:01:00')],
        );
        await showGame(tester, updated, mode);
        expect(find.text('2s'), findsOneWidget);
        expect(find.text('3s'), findsNothing);
        updated.metadata['TimeControl'] = '60+3';
        await showGame(tester, updated, mode);
        expect(find.text('3s'), findsOneWidget);
        expect(find.text('2s'), findsNothing);
      },
    );
    testWidgets(
      '${mode.name} precise clock correction is authoritative over stale raw annotation',
      (tester) async {
        final game = ChessGame.fromPgn(
          'precise',
          '[TimeControl "60+2"]\n\n1. e4 {[%clk 0:00:58.75]} *',
        );
        await showGame(tester, game, mode);
        expect(find.text('3.25s'), findsOneWidget);
        final updated = game.copyWith(
          mainline: [game.mainline.first.copyWith(clockTime: '0:00:58.25')],
        );
        await showGame(tester, updated, mode);
        expect(find.text('3.75s'), findsOneWidget);
        expect(find.text('3.25s'), findsNothing);
      },
    );
    testWidgets('${mode.name} zero and long labels fit a narrow pane', (
      tester,
    ) async {
      await showGame(
        tester,
        ChessGame.fromPgn(
          'narrow',
          '1. e4 {[%emt 0:00:00]} e5 {[%emt 1:02:03]} *',
        ),
        mode,
        width: 300,
      );
      expect(find.text('0s'), findsOneWidget);
      expect(find.text('1h2m3s'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
  testWidgets('capture elapsed notation source-widget preview', (tester) async {
    final output = Platform.environment['NOTATION_ELAPSED_PREVIEW'];
    if (output == null) return;
    for (final family in ['Geist', 'Roboto', 'Ahem']) {
      final font = FontLoader(family)
        ..addFont(rootBundle.load('assets/fonts/Geist-VariableFont_wght.ttf'));
      await font.load();
    }
    await tester.binding.setSurfaceSize(const Size(1000, 360));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final game = ChessGame.fromPgn(
      'preview',
      '[TimeControl "600+2"]\n\n'
          '1. e4 {[%clk 0:09:34]} e5 {[%clk 0:09:50]} '
          '2. Nf3 {[%clk 0:09:18]} Nc6 {[%clk 0:09:05]} '
          '(2... d6 {[%emt 0:01:12]} 3. d4 {[%emt 0:00:03]}) '
          '3. Bb5 {[%clk 0:09:08]} a6 {[%clk 0:09:03]} *',
    );
    final key = GlobalKey();
    final layout = ValueNotifier(NotationLayoutMode.inline);
    addTearDown(layout.dispose);
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.dark().copyWith(
          textTheme: ThemeData.dark().textTheme.apply(fontFamily: 'Geist'),
        ),
        home: Scaffold(
          body: RepaintBoundary(
            key: key,
            child: Column(
              children: [
                const Padding(
                  padding: EdgeInsets.all(12),
                  child: Text(
                    'Elapsed move time — source-widget preview, not the running Development app',
                  ),
                ),
                Expanded(
                  child: Row(
                    children: [
                      Expanded(
                        child: NotationLadderView(
                          game: game,
                          activePointer: const [2],
                          onJump: (_) {},
                          showHeader: false,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: NotationLadderView(
                          game: game,
                          activePointer: const [2],
                          onJump: (_) {},
                          showHeader: false,
                          layoutModeController: layout,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    // Replace only the headless engine's Ahem fallback, never production fonts.
    InlineSpan previewFont(InlineSpan span) =>
        span is TextSpan
            ? TextSpan(
              text: span.text,
              style: (span.style ?? const TextStyle()).copyWith(
                fontFamily: 'Geist',
              ),
              children: span.children?.map(previewFont).toList(),
            )
            : span;
    for (final element in find.byType(RichText).evaluate()) {
      final render = element.renderObject;
      if (render is RenderParagraph) render.text = previewFont(render.text);
    }
    await tester.pump();
    final boundary =
        key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    await tester.runAsync(() async {
      final image = await boundary.toImage();
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      await File(output).writeAsBytes(bytes!.buffer.asUint8List());
      image.dispose();
    });
    expect(tester.takeException(), isNull);
  });
}

// Lichess broadcast round OZYNuhhF, Game 7 through 43...Ne6.
const _game7 = '''
[TimeControl "120'/40m + 30'/end, 30/move from move 41"]

1. e4 { [%clk 1:59:55] } 1... e6 { [%clk 1:59:54] } 2. d4 { [%clk 1:59:10] } 2... d5 { [%clk 1:59:47] }
3. exd5 { [%clk 1:58:54] } 3... exd5 { [%clk 1:59:40] } 4. Nf3 { [%clk 1:58:14] } 4... Nc6 { [%clk 1:59:34] }
5. Nc3 { [%clk 1:57:40] } 5... Nge7 { [%clk 1:59:26] } 6. h3 { [%clk 1:54:41] } 6... Ng6 { [%clk 1:47:01] }
7. a3 { [%clk 1:34:26] } 7... Bf5 { [%clk 1:46:19] } 8. Bd3 { [%clk 1:31:53] } 8... Qd7 { [%clk 1:45:58] }
9. Qe2+ { [%clk 1:25:45] } 9... Be7 { [%clk 1:45:15] } 10. Be3 { [%clk 1:25:32] } 10... O-O-O { [%clk 1:31:54] }
11. O-O-O { [%clk 1:24:35] } 11... h5 { [%clk 1:30:57] } 12. Bxf5 { [%clk 1:17:28] } 12... Qxf5 { [%clk 1:30:51] }
13. Qd3 { [%clk 1:17:20] } 13... Qd7 { [%clk 1:26:49] } 14. Kb1 { [%clk 1:14:10] } 14... h4 { [%clk 1:21:48] }
15. Rde1 { [%clk 1:07:45] } 15... Bf6 { [%clk 1:13:27] } 16. Nh2 { [%clk 1:01:28] } 16... Nf8 { [%clk 1:00:49] }
17. Ng4 { [%clk 0:57:20] } 17... Be7 { [%clk 1:00:40] } 18. f4 { [%clk 0:47:51] } 18... f5 { [%clk 0:59:22] }
19. Ne5 { [%clk 0:47:23] } 19... Nxe5 { [%clk 0:59:17] } 20. fxe5 { [%clk 0:47:20] } 20... g6 { [%clk 0:58:29] }
21. Ne2 { [%clk 0:47:08] } 21... Qc6 { [%clk 0:44:28] } 22. Reg1 { [%clk 0:38:05] } 22... Qc4 { [%clk 0:36:28] }
23. Qxc4 { [%clk 0:37:13] } 23... dxc4 { [%clk 0:36:25] } 24. g4 { [%clk 0:37:01] } 24... hxg3 { [%clk 0:36:08] }
25. Rxg3 { [%clk 0:36:57] } 25... Rh4 { [%clk 0:35:01] } 26. Rf1 { [%clk 0:35:16] } 26... c5 { [%clk 0:32:55] }
27. dxc5 { [%clk 0:33:25] } 27... Rd5 { [%clk 0:32:24] } 28. e6 { [%clk 0:14:00] } 28... Re5 { [%clk 0:31:09] }
29. Nc3 { [%clk 0:13:10] } 29... a6 { [%clk 0:21:49] } 30. Ka2 { [%clk 0:10:25] } 30... Kd8 { [%clk 0:17:00] }
31. Rd1+ { [%clk 0:07:44] } 31... Ke8 { [%clk 0:16:20] } 32. Nd5 { [%clk 0:07:09] } 32... Nxe6 { [%clk 0:15:46] }
33. Rxg6 { [%clk 0:06:09] } 33... Rxh3 { [%clk 0:15:45] } 34. Bg1 { [%clk 0:05:15] } 34... Rh1 { [%clk 0:10:43] }
35. Rg8+ { [%clk 0:03:50] } 35... Bf8 { [%clk 0:10:03] } 36. Rg2 { [%clk 0:02:25] } 36... f4 { [%clk 0:06:28] }
37. Nf6+ { [%clk 0:01:53] } 37... Kf7 { [%clk 0:06:19] } 38. Nd7 { [%clk 0:01:50] } 38... Rf5 { [%clk 0:02:20] }
39. Nxf8 { [%clk 0:01:44] } 39... Nxf8 { [%clk 0:02:05] } 40. Rg4 { [%clk 0:30:38] } 40... f3 { [%clk 0:31:17] }
41. Rdd4 { [%clk 0:25:55] } 41... f2 { [%clk 0:14:52] } 42. Bxf2 { [%clk 0:26:04] } 42... Rxf2 { [%clk 0:14:37] }
43. Rxc4 { [%clk 0:26:31] } 43... Ne6 { [%clk 0:12:50] } 44. c6 { [%clk 0:26:15] } 44... bxc6 { [%clk 0:12:42] } *
''';
