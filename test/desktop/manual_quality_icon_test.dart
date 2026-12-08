import 'package:chessever/desktop/widgets/notation_ladder_view.dart';
import 'package:chessever/desktop/panes/board_pane.dart';
import 'package:chessever/screens/chessboard/analysis/chess_game.dart';
import 'package:chessever/screens/chessboard/notation/notation_tree.dart';
import 'package:chessever/screens/chessboard/game_review/classification_style.dart';
import 'package:chessever/screens/chessboard/widgets/nag_display.dart';
import 'package:chessever/services/lichess_move_annotations_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';

const marks = <(int, String, String, LichessMoveAnnotationType?)>[
  (1, '!', 'good', LichessMoveAnnotationType.goodMove),
  (2, '?', 'mistake', LichessMoveAnnotationType.mistake),
  (3, '!!', 'brilliant', LichessMoveAnnotationType.brilliant),
  (4, '??', 'blunder', LichessMoveAnnotationType.blunder),
  (5, '!?', 'speculative', null),
  (6, '?!', 'inaccuracy', LichessMoveAnnotationType.inaccuracy),
  (7, '□', 'forced_move', LichessMoveAnnotationType.forced),
];

Finder asset(String name) => find.byWidgetPredicate(
  (widget) =>
      widget is SvgPicture &&
      widget.bytesLoader is SvgAssetLoader &&
      (widget.bytesLoader as SvgAssetLoader).assetName ==
          'assets/svgs/$name.svg',
);

Future<void> showGame(
  WidgetTester tester,
  ChessGame game,
  NotationLayoutMode mode, {
  Map<int, List<int>> user = const {},
  Map<int, LichessMoveAnnotation> annotations = const {},
}) async {
  final layout = ValueNotifier(mode);
  addTearDown(layout.dispose);
  await tester.pumpWidget(
    MaterialApp(
      theme: ThemeData.dark(),
      home: Scaffold(
        body: SizedBox(
          width: 780,
          height: 560,
          child: NotationLadderView(
            game: game,
            activePointer: const [],
            onJump: (_) {},
            showHeader: false,
            layoutModeController: layout,
            userNags: user,
            lichessAnnotations: annotations,
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  for (final mode in NotationLayoutMode.values) {
    for (final (nag, glyph, name, _) in marks) {
      testWidgets('$glyph manual override wins over report in ${mode.name}', (
        tester,
      ) async {
        final game = ChessGame.fromPgn('override', r'1. e4 $242 $1 $14 e5 *');
        await showGame(
          tester,
          game,
          mode,
          user: {
            0: [nag],
          },
          annotations: {
            0: const LichessMoveAnnotation(
              type: LichessMoveAnnotationType.bestMove,
              comment: 'Report evidence',
              reportOwnsMoveQuality: true,
              useClassificationIcon: true,
            ),
          },
        );
        expect(asset(name), findsOneWidget);
        expect(asset('best'), findsNothing);
        expect(find.byType(SvgPicture), findsOneWidget);
      });
      testWidgets(
        '$glyph saved manual override retains glyph after reopen in ${mode.name}',
        (tester) async {
          final game = ChessGame.fromPgn(
            'saved',
            '1. e4 \$$nag \$248 \$14 {Kept prose} e5 *',
          );
          final reopened = ChessGame.fromPgn('reopen', exportGameToPgn(game));
          final before = reopened.toJson();
          await showGame(
            tester,
            reopened,
            mode,
            annotations: {
              0: const LichessMoveAnnotation(
                type: LichessMoveAnnotationType.bestMove,
                comment: '',
                reportOwnsMoveQuality: true,
                useClassificationIcon: true,
              ),
            },
          );
          expect(asset(name), findsOneWidget);
          expect(reopened.mainline.first.nags, containsAll([nag, 248, 14]));
          expect(reopened.toJson(), before);
          expect(find.text(r'$248'), findsNothing);
        },
      );
    }
    testWidgets(
      'neutral report still hides stale source quality in ${mode.name}',
      (tester) async {
        await showGame(
          tester,
          ChessGame.fromPgn('neutral', r'1. e4 $1 $14 e5 *'),
          mode,
          annotations: {
            0: const LichessMoveAnnotation(
              type: LichessMoveAnnotationType.goodMove,
              comment: '',
              reportOwnsMoveQuality: true,
              useClassificationIcon: false,
            ),
          },
        );
        expect(find.byType(SvgPicture), findsNothing);
        expect(find.text('!'), findsNothing);
        expect(find.text(getNagDisplay(14)!.symbol), findsOneWidget);
      },
    );
    testWidgets(
      'observation square is not relabelled as forced in ${mode.name}',
      (tester) async {
        await showGame(
          tester,
          ChessGame.fromPgn('singular', r'1. e4 $8 e5 *'),
          mode,
        );
        expect(find.text('□'), findsOneWidget);
        expect(asset('forced_move'), findsNothing);
      },
    );
  }
  test('manual styles do not change Board classification meanings', () {
    for (final (nag, glyph, _, classification) in marks) {
      if (classification == null || nag == 7) continue;
      final resolved = resolveBoardMoveAssessment(
        isOnMainline: false,
        userNags: const [],
        pgnNags: [nag],
        moveAnnotation: null,
      );
      expect(resolved.annotation?.type, classification);
      expect(
        manualQualityIconAsset(glyph),
        moveAnnotationIconAsset(classification),
      );
    }
    expect(manualQualityIconAsset('='), isNull);
    expect(manualQualityIconAsset(r'$248'), isNull);
  });
}
