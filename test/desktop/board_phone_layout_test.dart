import 'package:chessever/desktop/panes/board_editor_pane.dart';
import 'package:chessever/desktop/services/play/play_from_here.dart';
import 'package:chessever/desktop/services/play/play_models.dart';
import 'package:chessever/desktop/services/play/play_strength.dart';
import 'package:chessever/desktop/shell/compact_web_layout.dart';
import 'package:chessever/providers/board_settings_provider_new.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forui/forui.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

const _startFen = 'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1';

class _Settings extends BoardSettingsNotifierNew {
  @override
  Future<BoardSettingsNew> build() async => const BoardSettingsNew();
}

Future<void> _pump(
  WidgetTester tester, {
  required Size size,
  required bool compact,
  required Widget Function(WidgetRef ref) child,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [boardSettingsProviderNew.overrideWith(_Settings.new)],
      child: MaterialApp(
        theme: ThemeData(
          fontFamily: FThemes.zinc.dark.typography.defaultFontFamily,
        ),
        home: FTheme(
          data: FThemes.zinc.dark,
          child: CompactWebLayout(
            enabled: compact,
            child: Scaffold(
              body: Consumer(builder: (context, ref, _) => child(ref)),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pump();
}

Widget _setupDialog(WidgetRef ref, {double height = 844 - 120}) {
  return Center(
    child: SizedBox(
      width: 358,
      height: height,
      child: BoardPositionSetupDialog(
        initialFen: _startFen,
        onApply: (_) {},
        onCancel: () {},
      ),
    ),
  );
}

void main() {
  // Real glyph widths: the test font's square glyphs overflow rows that fit
  // on a real phone.
  setUpAll(() async {
    final font = FontLoader(FThemes.zinc.dark.typography.defaultFontFamily);
    for (final weight in ['Regular', 'SemiBold', 'Bold', 'Black']) {
      font.addFont(
        rootBundle.load('packages/forui/assets/fonts/inter/Inter-$weight.ttf'),
      );
    }
    await font.load();
  });

  group('Position Setup on a phone', () {
    testWidgets('stacks a full-width board, a piece strip and the fields', (
      tester,
    ) async {
      await _pump(
        tester,
        size: const Size(390, 844),
        compact: true,
        child: _setupDialog,
      );

      expect(tester.takeException(), isNull);
      expect(find.byKey(const ValueKey('position-setup-compact')), findsOne);

      final board = tester.getSize(
        find.byKey(const ValueKey('position-setup-compact-board')),
      );
      expect(board.width, greaterThan(320));
      expect(board.width, board.height);

      final strip = find.byKey(const ValueKey('position-setup-piece-strip'));
      expect(strip, findsOne);
      expect(
        tester.widget<SingleChildScrollView>(strip).scrollDirection,
        Axis.horizontal,
      );
      final boardRect = tester.getRect(
        find.byKey(const ValueKey('position-setup-compact-board')),
      );
      expect(tester.getRect(strip).top, greaterThanOrEqualTo(boardRect.bottom));

      // The fields scroll below the pieces.
      final fields = find.byKey(
        const ValueKey('position-setup-compact-fields'),
      );
      expect(fields, findsOne);
      expect(
        tester.getRect(fields).top,
        greaterThan(tester.getRect(strip).top),
      );
      expect(
        find.descendant(of: fields, matching: find.text('CASTLING')),
        findsOne,
      );
      expect(find.text('OK'), findsOne);
    });

    for (final size in const [Size(844, 390), Size(667, 375)]) {
      testWidgets('puts the board beside the pieces on a landscape phone '
          '$size', (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(
          ProviderScope(
            overrides: [boardSettingsProviderNew.overrideWith(_Settings.new)],
            child: MaterialApp(
              theme: ThemeData(
                fontFamily: FThemes.zinc.dark.typography.defaultFontFamily,
              ),
              builder:
                  (context, child) => FTheme(
                    data: FThemes.zinc.dark,
                    child: CompactWebLayout(enabled: true, child: child!),
                  ),
              home: Scaffold(
                body: Consumer(
                  builder:
                      (context, ref, _) => GestureDetector(
                        onTap:
                            () => showBoardPositionSetupDialog(
                              context,
                              ref: ref,
                              initialFen: _startFen,
                            ),
                        child: const Text('open'),
                      ),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('open'));
        await tester.pumpAndSettle();

        // Through the real modal (title bar, page-bar clearance): no overflow.
        expect(tester.takeException(), isNull);
        final board = tester.getRect(
          find.byKey(const ValueKey('position-setup-compact-board')),
        );
        final strip = tester.getRect(
          find.byKey(const ValueKey('position-setup-piece-strip')),
        );
        expect(board.width, greaterThan(200));
        expect(strip.left, greaterThanOrEqualTo(board.right));
        expect(find.text('OK'), findsOne);
      });
    }

    testWidgets('desktop keeps the board beside the rail and inspector', (
      tester,
    ) async {
      await _pump(
        tester,
        size: const Size(1400, 1000),
        compact: false,
        child: (ref) {
          return BoardPositionSetupDialog(
            initialFen: _startFen,
            onApply: (_) {},
            onCancel: () {},
          );
        },
      );
      expect(tester.takeException(), isNull);
      expect(
        find.byKey(const ValueKey('position-setup-compact')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey('position-setup-piece-strip')),
        findsNothing,
      );
      expect(find.text('Clear board'), findsOne);
    });

    test('the phone dialog leaves room above for the page bar', () {
      expect(positionSetupCompactMaxHeight(844), 844 - 120);
      expect(positionSetupCompactMaxHeight(300), 320);
    });
  });

  group('Play from here on a phone', () {
    Widget dialog(WidgetRef ref) => debugPlayFromHereDialog(
      seed: const PlayFromHereSeed(
        fen: _startFen,
        inheritedWhiteBaseSeconds: 5577,
        inheritedWhiteIncrementSeconds: 30,
        inheritedBlackBaseSeconds: 4449,
        inheritedBlackIncrementSeconds: 30,
      ),
      animation: const AlwaysStoppedAnimation(1),
    );

    testWidgets('names every bot and colour and speaks plainly', (
      tester,
    ) async {
      await _pump(
        tester,
        size: const Size(390, 844),
        compact: true,
        child: dialog,
      );
      expect(tester.takeException(), isNull);
      for (final label in [
        'Stockfish',
        'Leela',
        'Maia',
        'White',
        'Random',
        'Black',
      ]) {
        expect(find.text(label), findsWidgets, reason: label);
      }
      expect(find.text('Plays like a 1500-rated player.'), findsOne);
      expect(find.textContaining('UCI_Elo'), findsNothing);
      expect(find.text('Independent'), findsOne);
    });

    testWidgets('desktop keeps its engine caption', (tester) async {
      await _pump(
        tester,
        size: const Size(1400, 1000),
        compact: false,
        child: dialog,
      );
      expect(tester.takeException(), isNull);
      expect(
        find.text(playStrengthControlCaption(BotEngineKind.stockfish)),
        findsOne,
      );
    });

    test('plain captions name the rating', () {
      expect(
        playStrengthPlainCaption(BotEngineKind.stockfish, 1800),
        'Plays like a 1800-rated player.',
      );
    });
  });
}
