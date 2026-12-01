import 'package:chessground/chessground.dart' show PieceAssets;
import 'package:chessever/desktop/panes/board_pane.dart';
import 'package:chessever/desktop/widgets/desktop_tooltip.dart';
import 'package:chessever/desktop/widgets/move_hover_preview.dart';
import 'package:chessever/desktop/widgets/notation_ladder_view.dart';
import 'package:chessever/providers/board_settings_provider_new.dart';
import 'package:chessever/screens/chessboard/analysis/chess_game.dart';
import 'package:chessever/screens/chessboard/analysis/chess_game_navigator.dart';
import 'package:chessever/services/lichess_move_annotations_service.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:dartchess/dartchess.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/gestures.dart'
    show PointerDeviceKind, kSecondaryMouseButton;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final mode in NotationLayoutMode.values) {
    testWidgets('shows Lichess advice alongside variations in ${mode.name}', (
      tester,
    ) async {
      const whiteAdvice = 'Inaccuracy. d4 was best.';
      const blackAdvice = 'Mistake. c5 was best.';
      final game = ChessGame.fromPgn(
        'lichess-advice',
        '1. e4 {[%clk 1:00] $whiteAdvice} (1. d4 d5) '
        'e5 (1... c5 2. Nf3) 2. Nf3 1-0',
      );
      final layout = ValueNotifier(mode);
      final collapse = NotationVariationCollapseController();
      addTearDown(layout.dispose);
      await tester.pumpWidget(
        _host(
          game: game,
          onJump: (_) {},
          activePointer: const [],
          layoutModeController: layout,
          variationCollapseController: collapse,
          onSetMoveComment: (_, _) {},
          lichessAnnotations: const {
            0: LichessMoveAnnotation(
              type: LichessMoveAnnotationType.inaccuracy,
              comment: whiteAdvice,
            ),
            1: LichessMoveAnnotation(
              type: LichessMoveAnnotationType.mistake,
              comment: blackAdvice,
            ),
          },
        ),
      );
      await tester.pumpAndSettle();

      final whiteText = find.textContaining(whiteAdvice, findRichText: true);
      final blackText = find.textContaining(blackAdvice, findRichText: true);
      final blackMove = find.text('e5', findRichText: true);
      final whiteAlternative = find.text('d4', findRichText: true);
      final blackAlternative = find.text('c5', findRichText: true);
      expect(whiteText, findsOneWidget);
      expect(blackText, findsOneWidget);
      expect(whiteAlternative, findsOneWidget);
      expect(blackAlternative, findsOneWidget);
      final whiteLabel = tester.widget<RichText>(whiteText);
      expect(
        whiteAdvice.allMatches(whiteLabel.text.toPlainText()),
        hasLength(1),
      );
      if (mode == NotationLayoutMode.ladder) {
        expect(
          tester.getTopLeft(whiteText).dy,
          lessThan(tester.getTopLeft(whiteAlternative).dy),
        );
        expect(
          tester.getTopLeft(blackText).dy,
          lessThan(tester.getTopLeft(blackAlternative).dy),
        );
      }

      collapse.collapseAll();
      await tester.pumpAndSettle();
      expect(blackText, findsOneWidget);
      await tester.tapAt(
        tester.getCenter(blackMove),
        buttons: kSecondaryMouseButton,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Hide All Annotations'));
      await tester.pumpAndSettle();
      expect(whiteText, findsNothing);
      expect(blackText, findsNothing);
      expect(blackAlternative, findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  for (final mode in NotationLayoutMode.values) {
    testWidgets('evp stays hidden in root mainline and variation ${mode.name}', (
      tester,
    ) async {
      const profile = '[%evp 0,51,16,32767,-34]';
      final game = ChessGame.fromPgn(
        'evp-ui-fixture',
        '[Result "*"]\n\n{Root note $profile} 1. d4 {Main note $profile} d5 (1... Nf6 {Variation note $profile}) *',
      );
      final before = game.toJson();
      final layout = ValueNotifier(mode);
      addTearDown(layout.dispose);
      await tester.pumpWidget(
        _host(
          game: game,
          onJump: (_) {},
          width: 780,
          height: 560,
          layoutModeController: layout,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('%evp', findRichText: true), findsNothing);
      expect(
        find.textContaining('Root note', findRichText: true),
        findsOneWidget,
      );
      expect(
        find.textContaining('Main note', findRichText: true),
        findsOneWidget,
      );
      expect(
        find.textContaining('Variation note', findRichText: true),
        findsOneWidget,
      );
      expect(
        game.toJson(),
        before,
        reason: 'Rendering must not rewrite raw comments or the game tree',
      );
      expect(game.rootComments.single, contains(profile));
    });
  }
  for (final mode in NotationLayoutMode.values) {
    testWidgets('large PGN starts fully expanded in ${mode.name}', (
      tester,
    ) async {
      final cycle = List.generate(
        80,
        (i) => '${i * 2 + 4}. Nf3 Nc6 ${i * 2 + 5}. Ng1 Nb8',
      ).join(' ');
      final game = ChessGame.fromPgn(
        'large-expanded-default',
        '[Result "*"]\n\n1. e4 e5 (1... c5 2. Nf3 Nc6 (2... d6 3. d4 cxd4) 3. Ng1 Nb8 $cycle) 2. Nf3 *',
      );
      final layout = ValueNotifier(mode);
      final collapse = NotationVariationCollapseController();
      final jumps = <ChessMovePointer>[];
      addTearDown(layout.dispose);
      await tester.pumpWidget(
        _host(
          game: game,
          onJump: jumps.add,
          activePointer: const [],
          width: 780,
          height: 560,
          layoutModeController: layout,
          variationCollapseController: collapse,
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('c5', findRichText: true), findsOneWidget);
      expect(find.text('d6', findRichText: true), findsOneWidget);
      expect(find.text('d4', findRichText: true), findsOneWidget);
      await tester.tap(find.text('d6', findRichText: true));
      await tester.pump();
      expect(jumps, isNotEmpty);
      expect(jumps.single.length, greaterThan(3));
      collapse.collapseAll();
      await tester.pumpAndSettle();
      expect(find.text('d6', findRichText: true), findsNothing);
      collapse.expandAll();
      await tester.pumpAndSettle();
      expect(find.text('d6', findRichText: true), findsOneWidget);
    });
  }

  testWidgets('canonical correction renders no displaced feed variation', (
    tester,
  ) async {
    final stale = ChessGame.fromPgn(
      'game-1',
      '[Result "*"]\n\n1. e4 e5 2. Nf3 *',
    );
    final canonical = ChessGame.fromPgn(
      'game-1',
      '[Result "*"]\n\n1. e4 c5 2. Nf3 *',
    );
    final corrected = mergeBroadcastUpdateForTesting(stale, canonical);
    final layoutMode = ValueNotifier(NotationLayoutMode.inline);
    addTearDown(layoutMode.dispose);

    await tester.pumpWidget(
      _host(game: corrected, onJump: (_) {}, layoutModeController: layoutMode),
    );
    await tester.pumpAndSettle();

    expect(find.text('c5', findRichText: true), findsOneWidget);
    expect(find.text('e5', findRichText: true), findsNothing);
  });

  testWidgets('can render notation moves without mini-board hover previews', (
    tester,
  ) async {
    await tester.pumpWidget(_host(game: _sampleGame(), onJump: (_) {}));

    expect(find.text('e4', findRichText: true), findsOneWidget);
    expect(find.byType(MoveHoverPreview), findsNothing);
  });

  testWidgets('shows a compact board-marks badge on annotated positions', (
    tester,
  ) async {
    final game = _sampleGame();
    final e4Key = game.mainline.first.fen
        .split(RegExp(r'\s+'))
        .take(4)
        .join(' ');

    await tester.pumpWidget(
      _host(game: game, onJump: (_) {}, positionArrowKeys: {e4Key}),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('board-marks-badge')), findsOneWidget);
    expect(find.byIcon(Icons.trending_flat_rounded), findsNothing);
  });

  testWidgets('a notation that may not hand out its PGN offers no Copy PGN', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(
        game: _sampleGame(),
        onJump: (_) {},
        width: 900,
        allowPgnCopy: false,
      ),
    );

    final move = find.text('Nf3', findRichText: true);
    await tester.tapAt(tester.getCenter(move), buttons: kSecondaryMouseButton);
    await tester.pumpAndSettle();

    expect(find.text('Copy PGN'), findsNothing);
    // The position is not the author's text: it can still be copied.
    expect(find.text('Copy FEN'), findsOneWidget);
  });

  testWidgets('Tr marker jumps to the next occurrence of the same position', (
    tester,
  ) async {
    final jumps = <ChessMovePointer>[];

    await tester.pumpWidget(
      _host(game: _transpositionMarkerGame(), onJump: jumps.add),
    );
    await tester.pumpAndSettle();

    expect(find.text('Tr'), findsNWidgets(2));
    await tester.tap(find.text('Tr').first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1));

    expect(jumps, [
      [1],
    ]);
  });

  testWidgets(
    'switches to inline notation and keeps variation moves clickable',
    (tester) async {
      final jumps = <ChessMovePointer>[];
      final layoutMode = ValueNotifier(NotationLayoutMode.ladder);
      addTearDown(layoutMode.dispose);

      await tester.pumpWidget(
        _host(
          game: _sampleGame(),
          onJump: jumps.add,
          layoutModeController: layoutMode,
        ),
      );

      expect(find.text('c5', findRichText: true), findsOneWidget);

      layoutMode.value = NotationLayoutMode.inline;
      await tester.pumpAndSettle();

      expect(find.text('c5', findRichText: true), findsOneWidget);
      // The principal e5 now follows e4 directly; only the c5 RAV needs 1....
      expect(find.text('1...'), findsOneWidget);
      expect(find.text('c5', findRichText: true), findsOneWidget);

      await tester.tap(find.text('c5', findRichText: true));
      await tester.pump();

      expect(jumps, [
        [0, 0, 0],
      ]);
    },
  );

  testWidgets(
    'right-click menu supports sideline quality NAGs without visible toolbar',
    (tester) async {
      ChessMovePointer? toggledPointer;
      int? toggledNag;

      await tester.pumpWidget(
        _host(
          game: _sampleGame(),
          activePointer: const [0, 0, 0],
          onJump: (_) {},
          onToggleMoveNag: (pointer, nag) {
            toggledPointer = List<int>.from(pointer);
            toggledNag = nag;
          },
          onSetMoveComment: (_, _) {},
          onPromoteVariation: (_) {},
          onDeleteVariation: (_) {},
          width: 760,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.add_comment_outlined), findsNothing);
      expect(find.byIcon(Icons.grid_view_rounded), findsNothing);

      final sidelineMove = find.text('c5', findRichText: true);
      await tester.tapAt(
        tester.getCenter(sidelineMove),
        buttons: kSecondaryMouseButton,
      );
      await tester.pumpAndSettle();

      expect(find.text('Add comment'), findsOneWidget);
      expect(find.text('Promote to mainline'), findsOneWidget);
      expect(find.text('Delete'), findsOneWidget);
      expect(find.text('!, ?, ...'), findsNothing);
      expect(find.text('+-'), findsOneWidget);
      expect(find.text('N'), findsOneWidget);

      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();
      expect(find.text('Delete Variation'), findsOneWidget);
      expect(find.text('Delete Remaining Moves'), findsOneWidget);
      expect(find.text('Delete Previous Moves'), findsOneWidget);
      expect(find.text('Delete All Commentary'), findsOneWidget);
      expect(find.text('Delete Text Commentary'), findsOneWidget);

      await tester.tap(find.text('!'));
      await tester.pumpAndSettle();

      expect(toggledPointer, const [0, 0, 0]);
      expect(toggledNag, 1);
    },
  );

  testWidgets(
    'classification icons use the bottom row and initiative uses the up arrow',
    (tester) async {
      ChessMovePointer? toggledPointer;
      int? toggledNag;
      await tester.pumpWidget(
        _host(
          game: _sampleGame(),
          activePointer: const [0, 0, 0],
          onJump: (_) {},
          onToggleMoveNag: (pointer, nag) {
            toggledPointer = List<int>.from(pointer);
            toggledNag = nag;
          },
          width: 760,
        ),
      );
      await tester.pumpAndSettle();

      final sidelineMove = find.text('c5', findRichText: true);
      await tester.tapAt(
        tester.getCenter(sidelineMove),
        buttons: kSecondaryMouseButton,
      );
      await tester.pumpAndSettle();

      final brilliant = find.text('!!');
      final good = find.text('!');
      final interesting = find.text('!?');
      final dubious = find.text('?!');
      final mistake = find.text('?');
      final blunder = find.text('??');
      final initiative = find.byKey(const ValueKey('notation-nag-32'));
      final best = find.byKey(const ValueKey('notation-nag-242'));
      final book = find.byKey(const ValueKey('notation-nag-247'));
      final missed = find.byKey(const ValueKey('notation-nag-243'));

      for (final finder in <Finder>[
        brilliant,
        good,
        interesting,
        dubious,
        mistake,
        blunder,
        initiative,
        best,
        book,
        missed,
      ]) {
        expect(finder, findsOneWidget);
      }
      expect(
        find.descendant(of: initiative, matching: find.text('↑')),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('notation-nag-40')), findsNothing);
      expect(find.text('⟳'), findsNothing);

      final qualityCenters = <Finder>[
        brilliant,
        good,
        interesting,
        dubious,
        mistake,
        blunder,
      ].map((finder) => tester.getCenter(finder)).toList(growable: false);
      expect(qualityCenters.map((center) => center.dy).toSet(), hasLength(1));
      for (var index = 1; index < qualityCenters.length; index++) {
        expect(
          qualityCenters[index].dx,
          greaterThan(qualityCenters[index - 1].dx),
        );
      }

      final bottomCenters = <Finder>[
        best,
        book,
        missed,
        find.text('□'),
        find.text('N'),
        find.text('∆'),
        find.text('⏱'),
      ].map((finder) => tester.getCenter(finder)).toList(growable: false);
      expect(bottomCenters.map((center) => center.dy).toSet(), hasLength(1));
      for (var index = 1; index < bottomCenters.length; index++) {
        expect(
          bottomCenters[index].dx,
          greaterThan(bottomCenters[index - 1].dx),
        );
      }
      expect(
        bottomCenters.first.dy,
        greaterThan(tester.getCenter(initiative).dy),
      );

      await tester.tap(best);
      await tester.pumpAndSettle();
      expect(toggledPointer, const [0, 0, 0]);
      expect(toggledNag, 242);
    },
  );

  testWidgets('main notation moves do not install hover preview boards', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(game: _sampleGame(), onJump: (_) {}, activePointer: const [0]),
    );
    await tester.pumpAndSettle();

    expect(find.byType(MoveHoverPreview), findsNothing);

    await tester.tap(find.text('e5', findRichText: true));
    await tester.pump();

    expect(find.byType(MoveHoverPreview), findsNothing);
  });

  testWidgets('saved Book move NAG renders an SVG next to notation', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(
        game: _sampleGameWithMainlineNags(<int>[247]),
        activePointer: const <int>[2],
        onJump: (_) {},
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(SvgPicture), findsOneWidget);
    expect(
      find.byWidgetPredicate(
        (widget) => widget is DesktopTooltip && widget.message == 'Book move',
      ),
      findsOneWidget,
    );
  });

  testWidgets('manual Best NAG overrides report icon but keeps evaluation', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(
        game: _sampleGameWithMainlineNags(<int>[16]),
        activePointer: const <int>[2],
        onJump: (_) {},
        userNags: const <int, List<int>>{
          2: <int>[242],
        },
        lichessAnnotations: const <int, LichessMoveAnnotation>{
          2: LichessMoveAnnotation(
            type: LichessMoveAnnotationType.blunder,
            comment: '',
            useClassificationIcon: true,
            reportOwnsMoveQuality: true,
          ),
        },
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(SvgPicture), findsOneWidget);
    expect(find.text('±'), findsOneWidget);
    expect(
      find.byWidgetPredicate(
        (widget) => widget is DesktopTooltip && widget.message == 'Best move',
      ),
      findsOneWidget,
    );
  });

  testWidgets('user quality assessment replaces the generated report icon', (
    tester,
  ) async {
    final game = _sampleGameWithMainlineNags(<int>[6, 16]);

    await tester.pumpWidget(
      _host(
        game: game,
        activePointer: const <int>[2],
        onJump: (_) {},
        lichessAnnotations: const <int, LichessMoveAnnotation>{
          2: LichessMoveAnnotation(
            type: LichessMoveAnnotationType.inaccuracy,
            comment: '',
            useClassificationIcon: true,
            reportOwnsMoveQuality: true,
          ),
        },
        userNags: const <int, List<int>>{
          2: <int>[4],
        },
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('?!'), findsNothing);
    expect(find.text('?'), findsNothing);
    expect(find.text('??'), findsNothing);
    expect(_qualityBadge('Blunder'), findsOneWidget);
    expect(_qualityBadge('Inaccuracy'), findsNothing);
    expect(find.text('±'), findsOneWidget);
    expect(find.byType(SvgPicture), findsOneWidget);

    await tester.pumpWidget(
      _host(
        game: game,
        activePointer: const <int>[2],
        onJump: (_) {},
        lichessAnnotations: const <int, LichessMoveAnnotation>{
          2: LichessMoveAnnotation(
            type: LichessMoveAnnotationType.inaccuracy,
            comment: '',
            useClassificationIcon: true,
            reportOwnsMoveQuality: true,
          ),
        },
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('??'), findsNothing);
    expect(find.text('±'), findsOneWidget);
    expect(find.byType(SvgPicture), findsOneWidget);
  });

  testWidgets('reopened user quality marker still overrides report icon', (
    tester,
  ) async {
    final game = _sampleGameWithMainlineNags(<int>[4, 16, 248]);

    await tester.pumpWidget(
      _host(
        game: game,
        activePointer: const <int>[2],
        onJump: (_) {},
        lichessAnnotations: const <int, LichessMoveAnnotation>{
          2: LichessMoveAnnotation(
            type: LichessMoveAnnotationType.inaccuracy,
            comment: '',
            useClassificationIcon: true,
            reportOwnsMoveQuality: true,
          ),
        },
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('??'), findsNothing);
    expect(_qualityBadge('Blunder'), findsOneWidget);
    expect(_qualityBadge('Inaccuracy'), findsNothing);
    expect(find.text('±'), findsOneWidget);
    expect(find.byType(SvgPicture), findsOneWidget);
  });

  testWidgets(
    'neutral generated report assessment clears prior quality evaluations',
    (tester) async {
      final game = _sampleGameWithMainlineNags(<int>[6, 16]);

      await tester.pumpWidget(
        _host(
          game: game,
          activePointer: const <int>[2],
          onJump: (_) {},
          lichessAnnotations: const <int, LichessMoveAnnotation>{
            2: LichessMoveAnnotation(
              type: LichessMoveAnnotationType.inaccuracy,
              comment: 'Incoming commentary stays.',
              reportOwnsMoveQuality: true,
            ),
          },
          userNags: const <int, List<int>>{
            2: <int>[16],
          },
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('?!', findRichText: true), findsNothing);
      expect(find.text('?'), findsNothing);
      expect(find.text('±'), findsOneWidget);
      expect(find.byType(SvgPicture), findsNothing);
      expect(find.text('Incoming commentary stays.'), findsOneWidget);
    },
  );

  testWidgets(
    'inline notation exposes collapse and reopen controls for variations',
    (tester) async {
      final layoutMode = ValueNotifier(NotationLayoutMode.inline);
      addTearDown(layoutMode.dispose);

      await tester.pumpWidget(
        _host(
          game: _sampleGame(),
          onJump: (_) {},
          layoutModeController: layoutMode,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('c5', findRichText: true), findsOneWidget);
    },
  );

  testWidgets(
    'external collapse controller collapses and expands inline variations',
    (tester) async {
      final layoutMode = ValueNotifier(NotationLayoutMode.inline);
      final collapseController = NotationVariationCollapseController();
      addTearDown(layoutMode.dispose);

      await tester.pumpWidget(
        _host(
          game: _sampleGame(),
          onJump: (_) {},
          layoutModeController: layoutMode,
          variationCollapseController: collapseController,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('c5', findRichText: true), findsOneWidget);

      collapseController.collapseAll();
      await tester.pumpAndSettle();

      collapseController.expandAll();
      await tester.pumpAndSettle();

      expect(find.text('c5', findRichText: true), findsOneWidget);
    },
  );

  testWidgets('large game opens with variations expanded by default', (
    tester,
  ) async {
    final layoutMode = ValueNotifier(NotationLayoutMode.inline);
    addTearDown(layoutMode.dispose);

    await tester.pumpWidget(
      _host(
        game: _largeGameWithVariation(),
        onJump: (_) {},
        layoutModeController: layoutMode,
      ),
    );
    await tester.pumpAndSettle();

    // The second move of the variation is only rendered when the
    // variation is expanded; a collapsed variation shows its head
    // move plus a `+N` remainder count instead.
    expect(find.text('Bb5', findRichText: true), findsOneWidget);
    expect(find.text('[+]', findRichText: true), findsNothing);
  });

  testWidgets('keeps expanded variation closing bracket inline with moves', (
    tester,
  ) async {
    final layoutMode = ValueNotifier(NotationLayoutMode.inline);
    addTearDown(layoutMode.dispose);

    await tester.pumpWidget(
      _host(
        game: _sampleGame(),
        onJump: (_) {},
        layoutModeController: layoutMode,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('c5', findRichText: true), findsOneWidget);
    expect(
      find.byWidgetPredicate((widget) => widget is Text && widget.data == ']'),
      findsNothing,
    );
  });

  testWidgets('keeps selected inline move-number prefixes contextual', (
    tester,
  ) async {
    final layoutMode = ValueNotifier(NotationLayoutMode.inline);
    addTearDown(layoutMode.dispose);

    await tester.pumpWidget(
      _host(
        game: _sampleGame(),
        activePointer: const [2],
        onJump: (_) {},
        layoutModeController: layoutMode,
      ),
    );

    final selectedWhitePrefix = tester.widget<Text>(find.text('2.'));
    expect(selectedWhitePrefix.style?.color, kPrimaryColor);

    await tester.pumpWidget(
      _host(
        game: _sampleGame(),
        activePointer: const [3],
        onJump: (_) {},
        layoutModeController: layoutMode,
      ),
    );
    await tester.pump();

    expect(find.text('2...'), findsNothing);
    expect(find.text('Nc6', findRichText: true), findsOneWidget);

    await tester.pumpWidget(
      _host(
        game: _sampleGame(),
        activePointer: const [0, 0, 0],
        onJump: (_) {},
        layoutModeController: layoutMode,
      ),
    );
    await tester.pump();

    final selectedVariationPrefixes = tester.widgetList<Text>(
      find.text('1...'),
    );
    expect(
      selectedVariationPrefixes.any(
        (text) => text.style?.color == kPrimaryColor,
      ),
      isTrue,
    );
  });

  testWidgets(
    'restores black move prefix when an inline variation separates the reply',
    (tester) async {
      final layoutMode = ValueNotifier(NotationLayoutMode.inline);
      addTearDown(layoutMode.dispose);

      await tester.pumpWidget(
        _host(
          game: _separatedInlineContextGame(),
          activePointer: const [1],
          onJump: (_) {},
          layoutModeController: layoutMode,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('12.'), findsNWidgets(2));
      expect(find.text('Be2', findRichText: true), findsOneWidget);
      expect(find.text('12...'), findsOneWidget);
      expect(find.text('Qg4', findRichText: true), findsOneWidget);
      expect(find.text('11...'), findsNothing);
    },
  );

  testWidgets(
    'uses explicit black prefixes when white variations break adjacency',
    (tester) async {
      final layoutMode = ValueNotifier(NotationLayoutMode.inline);
      final collapseController = NotationVariationCollapseController();
      addTearDown(layoutMode.dispose);

      await tester.pumpWidget(
        _host(
          game: _najdorfInlineVariationContextGame(),
          activePointer: const [3],
          onJump: (_) {},
          layoutModeController: layoutMode,
          variationCollapseController: collapseController,
          width: 520,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('7.'), findsNWidgets(2));
      expect(find.text('Bc4', findRichText: true), findsOneWidget);
      expect(find.text('h5', findRichText: true), findsOneWidget);
      expect(find.text('7...'), findsNWidgets(2));
      expect(find.text('e6', findRichText: true), findsOneWidget);
      expect(find.text('Nc6', findRichText: true), findsOneWidget);
      expect(find.text('7…'), findsNothing);

      collapseController.collapseAll();
      await tester.pumpAndSettle();

      expect(find.text('7.'), findsNWidgets(2));
      expect(find.text('7...'), findsNWidgets(2));
      expect(find.text('7…'), findsNothing);
      expect(find.text('h5', findRichText: true), findsOneWidget);
      expect(find.text('Nc6', findRichText: true), findsOneWidget);
    },
  );

  testWidgets(
    'places inline alternative variation after the existing sibling move',
    (tester) async {
      final layoutMode = ValueNotifier(NotationLayoutMode.inline);
      addTearDown(layoutMode.dispose);

      await tester.pumpWidget(
        _host(
          game: _inlineSiblingVariationOrderGame(),
          activePointer: const [20],
          onJump: (_) {},
          layoutModeController: layoutMode,
          width: 1000,
        ),
      );
      await tester.pumpAndSettle();

      final qxd3 = tester.getTopLeft(find.text('Qxd3', findRichText: true));
      final qe2 = tester.getTopLeft(find.text('Qe2', findRichText: true));
      expect(
        qe2.dy > qxd3.dy + 4 ||
            ((qe2.dy - qxd3.dy).abs() <= 4 && qe2.dx > qxd3.dx),
        isTrue,
        reason: 'White alternative 11.Qe2 must render after 11.Qxd3.',
      );
      expect(find.text('11.'), findsNWidgets(2));

      final rc8 = tester.getTopLeft(find.text('Rc8', findRichText: true));
      final e5 = tester.getTopLeft(find.text('e5', findRichText: true));
      expect(
        e5.dy > rc8.dy + 4 ||
            ((e5.dy - rc8.dy).abs() <= 4 && e5.dx > rc8.dx),
        isTrue,
        reason: 'Black alternative 11...e5 must render after 11...Rc8.',
      );
      expect(find.text('11...'), findsNWidgets(2));
    },
  );

  testWidgets('renders figurine piece assets when enabled', (tester) async {
    await tester.pumpWidget(
      _host(game: _sampleGame(), onJump: (_) {}, useFigurine: false),
    );

    expect(find.text('Nf3', findRichText: true), findsOneWidget);
    expect(find.byType(Image), findsNothing);

    await tester.pumpWidget(
      _host(
        game: _sampleGame(),
        onJump: (_) {},
        useFigurine: true,
        pieceAssets: const BoardSettingsNew().pieceAssets,
      ),
    );
    await tester.pump();

    expect(find.text('Nf3', findRichText: true), findsNothing);
    expect(find.byType(Image), findsWidgets);
  });

  testWidgets(
    'renders full inserted source credit in ladder and inline notation',
    (tester) async {
      final layoutMode = ValueNotifier(NotationLayoutMode.ladder);
      addTearDown(layoutMode.dispose);
      const sourceLabel = 'Alpha0 vs Beta0, Keyboard UX Test, 2025-02-01';

      await tester.pumpWidget(
        _host(
          game: _sampleGameWithSourceMetadata(),
          onJump: (_) {},
          layoutModeController: layoutMode,
        ),
      );

      expect(find.textContaining(sourceLabel, findRichText: true), findsOneWidget);
      expect(find.textContaining('[%src', findRichText: true), findsNothing);

      layoutMode.value = NotationLayoutMode.inline;
      await tester.pumpAndSettle();

      expect(find.textContaining(sourceLabel, findRichText: true), findsOneWidget);
      expect(find.textContaining('[%src', findRichText: true), findsNothing);
    },
  );

  testWidgets(
    'scrolls notation to the top when active pointer returns to root',
    (tester) async {
      final scrollController = ScrollController();
      addTearDown(scrollController.dispose);

      await tester.pumpWidget(
        _host(
          game: _longGame(),
          activePointer: const [47],
          onJump: (_) {},
          scrollController: scrollController,
          height: 180,
        ),
      );
      await tester.pumpAndSettle();

      expect(scrollController.hasClients, isTrue);
      scrollController.jumpTo(scrollController.position.maxScrollExtent);
      await tester.pump();
      expect(scrollController.offset, greaterThan(0));

      await tester.pumpWidget(
        _host(
          game: _longGame(),
          activePointer: const <int>[],
          onJump: (_) {},
          scrollController: scrollController,
          height: 180,
        ),
      );
      await tester.pumpAndSettle();

      expect(
        scrollController.offset,
        moreOrLessEquals(scrollController.position.minScrollExtent),
      );
    },
  );

  testWidgets(
    'annotation controls are only exposed through right-click menus',
    (tester) async {
      await tester.pumpWidget(
        _host(
          game: _sampleGame(),
          onJump: (_) {},
          width: 1100,
          onToggleUserNag: (_, _) {},
        ),
      );

      expect(find.text('MOVE'), findsNothing);
      expect(find.text('EVAL'), findsNothing);
      expect(find.text('IDEA'), findsNothing);
      expect(find.text('!!'), findsNothing);
      expect(find.text('±'), findsNothing);
      expect(find.byIcon(Icons.add_comment_outlined), findsNothing);
    },
  );

  testWidgets('hovering an annotation glyph does not jump to that move', (
    tester,
  ) async {
    final jumps = <ChessMovePointer>[];

    await tester.pumpWidget(
      _host(
        game: _sampleGameWithSidelineNag(),
        activePointer: const [],
        onJump: (pointer) => jumps.add(List<int>.from(pointer)),
        width: 760,
      ),
    );
    await tester.pumpAndSettle();

    final glyph = _qualityBadge('Good Move').last;
    final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await gesture.addPointer();
    await gesture.moveTo(tester.getCenter(glyph));
    await tester.pump();

    expect(jumps, isEmpty);

    await tester.tap(glyph);
    await tester.pump();

    expect(jumps, [
      const [0, 0, 0],
    ]);
    await gesture.removePointer();
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
  });

  testWidgets('right-click move menu folds/unfolds and copies PGN', (
    tester,
  ) async {
    final clipboardWrites = <String>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
          if (call.method == 'Clipboard.setData') {
            final data = Map<Object?, Object?>.from(call.arguments as Map);
            clipboardWrites.add(data['text'] as String);
          }
          return null;
        });
    addTearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null),
    );

    await tester.pumpWidget(
      _host(game: _sampleGame(), onJump: (_) {}, width: 900),
    );

    final move = find.text('Nf3', findRichText: true);
    await tester.tapAt(tester.getCenter(move), buttons: kSecondaryMouseButton);
    await tester.pumpAndSettle();

    expect(find.text('Jump to move'), findsNothing);
    expect(find.text('Copy SAN'), findsNothing);
    expect(find.text('Fold all'), findsOneWidget);
    expect(find.text('Copy PGN'), findsOneWidget);
    expect(find.text('Copy FEN'), findsOneWidget);

    await tester.tap(find.text('Fold all'));
    await tester.pumpAndSettle();
    expect(find.text('c5', findRichText: true), findsOneWidget);

    await tester.tapAt(tester.getCenter(move), buttons: kSecondaryMouseButton);
    await tester.pumpAndSettle();
    expect(find.text('Unfold all'), findsOneWidget);

    await tester.tap(find.text('Unfold all'));
    await tester.pumpAndSettle();
    expect(find.text('c5', findRichText: true), findsOneWidget);

    await tester.tapAt(tester.getCenter(move), buttons: kSecondaryMouseButton);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Copy PGN'));
    await tester.pumpAndSettle();

    expect(clipboardWrites.single, contains('1. e4'));
    expect(clipboardWrites.single, contains('1... c5'));
  });

  testWidgets('right-click move menu shows direct annotation palette', (
    tester,
  ) async {
    final qualityCalls = <int?>[];
    final toggleCalls = <String>[];

    await tester.pumpWidget(
      _host(
        game: _sampleGame(),
        onJump: (_) {},
        width: 900,
        onSetUserQualityNag: (_, nag) => qualityCalls.add(nag),
        onToggleUserNag: (ply, nag) => toggleCalls.add('$ply:$nag'),
      ),
    );

    final move = find.text('Nf3', findRichText: true);
    await tester.tapAt(tester.getCenter(move), buttons: kSecondaryMouseButton);
    await tester.pumpAndSettle();
    expect(find.text('!, ?, ...'), findsNothing);
    expect(find.text('+-, =, ...'), findsNothing);
    expect(find.text('Special annotations'), findsNothing);
    expect(find.text('+-'), findsOneWidget);
    expect(find.text('N'), findsOneWidget);

    final brilliant = find.byKey(const ValueKey('notation-nag-3'));
    if (kIsWeb) {
      const qualityAssets = {
        1: 'good',
        2: 'mistake',
        3: 'brilliant',
        4: 'blunder',
        5: 'speculative',
        6: 'inaccuracy',
        7: 'forced_move',
        242: 'best',
        243: 'missed_win',
        247: 'book',
      };
      for (final MapEntry(key: nag, value: name) in qualityAssets.entries) {
        final icon = find.descendant(
          of: find.byKey(ValueKey('notation-nag-$nag')),
          matching: find.byType(SvgPicture),
        );
        expect(
          (tester.widget<SvgPicture>(icon).bytesLoader as SvgAssetLoader)
              .assetName,
          'assets/svgs/$name.svg',
        );
      }
    } else {
      expect(find.text('!!'), findsOneWidget);
    }

    await tester.tap(brilliant);
    await tester.pumpAndSettle();
    expect(qualityCalls, [3]);

    await tester.tapAt(tester.getCenter(move), buttons: kSecondaryMouseButton);
    await tester.pumpAndSettle();
    await tester.tap(find.text('+-'));
    await tester.pumpAndSettle();
    expect(toggleCalls, ['2:18']);

    await tester.tapAt(tester.getCenter(move), buttons: kSecondaryMouseButton);
    await tester.pumpAndSettle();
    await tester.tap(find.text('N'));
    await tester.pumpAndSettle();
    expect(toggleCalls, ['2:18', '2:146']);
  });

  testWidgets(
    'right-click annotation palette includes compensation and time trouble',
    (tester) async {
      final toggleCalls = <String>[];

      await tester.pumpWidget(
        _host(
          game: _sampleGame(),
          onJump: (_) {},
          width: 900,
          onSetUserQualityNag: (_, _) {},
          onToggleUserNag: (ply, nag) => toggleCalls.add('$ply:$nag'),
        ),
      );

      final move = find.text('Nf3', findRichText: true);
      await tester.tapAt(
        tester.getCenter(move),
        buttons: kSecondaryMouseButton,
      );
      await tester.pumpAndSettle();

      expect(find.text('=/∞'), findsOneWidget);
      expect(find.text('⏱'), findsOneWidget);
      expect(find.text('⨀'), findsNothing);

      await tester.tap(find.text('=/∞'));
      await tester.pumpAndSettle();
      expect(toggleCalls, ['2:44']);

      await tester.tapAt(
        tester.getCenter(move),
        buttons: kSecondaryMouseButton,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('⏱'));
      await tester.pumpAndSettle();
      expect(toggleCalls, ['2:44', '2:138']);
    },
  );

  for (final layout in NotationLayoutMode.values) {
    testWidgets('clear move symbol works for a fetched-only mark in $layout', (
      tester,
    ) async {
      final controller = ValueNotifier(layout);
      addTearDown(controller.dispose);
      final clearedPointers = <ChessMovePointer>[];
      const incoming = <int, LichessMoveAnnotation>{
        1: LichessMoveAnnotation(
          type: LichessMoveAnnotationType.inaccuracy,
          comment: 'Inaccuracy. Rc8 was best.',
        ),
      };
      var game = ChessGame.fromPgn(
        'clear-fetched',
        '[SetUp "1"]\n[FEN "r5k1/pp2p1bp/1nq3p1/n2b4/3pNB2/P2B1Q2/1PP2PPP/2KR3R w - - 7 21"]\n\n21. Qe2 Nac4 *',
      );
      Widget view() => StatefulBuilder(
        builder: (context, setState) => _host(
          game: game,
          onJump: (_) {},
          activePointer: const [1],
          width: 760,
          layoutModeController: controller,
          lichessAnnotations: incoming,
          onClearMoveQualityAnnotation: (pointer) {
            clearedPointers.add(pointer);
            setState(() {
              game = clearBoardMoveQualityAnnotationAtPointer(game, pointer);
            });
          },
        ),
      );
      final move = find.text('Nac4', findRichText: true);
      Future<void> openMenu() async {
        await tester.tapAt(tester.getCenter(move), buttons: kSecondaryMouseButton);
        await tester.pumpAndSettle();
      }

      await tester.pumpWidget(view());
      expect(find.byType(SvgPicture), findsOneWidget);
      await openMenu();
      expect(find.text('Clear move symbol'), findsOneWidget);
      await tester.tap(find.text('Clear move symbol'));
      await tester.pumpAndSettle();
      expect(clearedPointers, [const <int>[1]]);

      expect(game.mainline[1].nags, const [0]);
      expect(find.byType(SvgPicture), findsNothing);
      await openMenu();
      expect(find.text('Clear move symbol'), findsNothing);
    });
  }

  testWidgets('clear move symbol reaches imported mainline quality NAGs', (
    tester,
  ) async {
    final clearedPointers = <ChessMovePointer>[];

    await tester.pumpWidget(
      _host(
        game: _sampleGameWithMainlineNag(),
        onJump: (_) {},
        width: 900,
        onClearMoveQualityAnnotation: (pointer) {
          clearedPointers.add(List<int>.from(pointer));
        },
      ),
    );

    final move = find.text('Nf3', findRichText: true);
    await tester.tapAt(tester.getCenter(move), buttons: kSecondaryMouseButton);
    await tester.pumpAndSettle();

    expect(find.text('Clear move symbol'), findsOneWidget);
    await tester.tap(find.text('Clear move symbol'));
    await tester.pumpAndSettle();

    expect(clearedPointers, [
      const <int>[2],
    ]);
  });

  testWidgets('clear move symbol reaches imported variation quality NAGs', (
    tester,
  ) async {
    final clearedPointers = <ChessMovePointer>[];

    await tester.pumpWidget(
      _host(
        game: _sampleGameWithSidelineNag(),
        onJump: (_) {},
        width: 900,
        onClearMoveQualityAnnotation: (pointer) {
          clearedPointers.add(List<int>.from(pointer));
        },
      ),
    );

    final move = find.text('c5', findRichText: true);
    await tester.tapAt(tester.getCenter(move), buttons: kSecondaryMouseButton);
    await tester.pumpAndSettle();

    expect(find.text('Clear move symbol'), findsOneWidget);
    await tester.tap(find.text('Clear move symbol'));
    await tester.pumpAndSettle();

    expect(clearedPointers, [
      const <int>[0, 0, 0],
    ]);
  });

  testWidgets('move menu toggles hide and show all annotations', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(
        game: _sampleGame(),
        onJump: (_) {},
        width: 900,
        userNags: const <int, List<int>>{
          2: <int>[1],
        },
        onSetUserQualityNag: (_, _) {},
        onToggleUserNag: (_, _) {},
      ),
    );

    final move = find.text('Nf3', findRichText: true);
    expect(_qualityBadge('Good Move'), findsOneWidget);

    await tester.tapAt(tester.getCenter(move), buttons: kSecondaryMouseButton);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Hide All Annotations'));
    await tester.pumpAndSettle();

    expect(_qualityBadge('Good Move'), findsNothing);

    await tester.tapAt(tester.getCenter(move), buttons: kSecondaryMouseButton);
    await tester.pumpAndSettle();
    expect(find.text('Show All Annotations'), findsOneWidget);
  });

  testWidgets('delete all commentary clears every move NAG category', (
    tester,
  ) async {
    final clearCalls = <int>[];
    final clearMoveCalls = <ChessMovePointer>[];
    var clearAllCalls = 0;

    await tester.pumpWidget(
      _host(
        game: _sampleGame(),
        onJump: (_) {},
        width: 900,
        userNags: const <int, List<int>>{
          2: <int>[1, 44, 138],
        },
        onSetUserQualityNag: (_, _) {},
        onToggleUserNag: (_, _) {},
        onClearUserNags: clearCalls.add,
        onClearMoveNags: clearMoveCalls.add,
        onClearAllCommentary: () => clearAllCalls += 1,
        onSetMoveComment: (_, _) {},
      ),
    );

    final move = find.text('Nf3', findRichText: true);
    await tester.tapAt(tester.getCenter(move), buttons: kSecondaryMouseButton);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete All Commentary'));
    await tester.pumpAndSettle();

    expect(clearAllCalls, 1);
    expect(clearCalls, isEmpty);
    expect(clearMoveCalls, isEmpty);
  });
}

ChessGame _sampleGameWithSourceMetadata() {
  final game = _sampleGame();
  final firstMove = game.mainline.first;
  final variations = firstMove.variations!;
  final sourceMove = variations.first.first.copyWith(
    comments: const <String>[
      '[%src Alpha0 vs Beta0, Keyboard UX Test, 2025-02-01]',
    ],
  );
  return game.copyWith(
    mainline: <ChessMove>[
      firstMove.copyWith(
        variations: <ChessLine>[
          <ChessMove>[sourceMove],
        ],
        overrideVariations: true,
      ),
      ...game.mainline.skip(1),
    ],
  );
}

ChessGame _separatedInlineContextGame() {
  return ChessGame(
    gameId: 'inline-separated-context-test',
    startingFen: '8/8/8/8/8/8/8/8 w - - 0 12',
    metadata: const <String, dynamic>{},
    mainline: [
      ChessMove(
        num: 12,
        fen: '8/8/8/8/8/8/8/8 b - - 0 12',
        san: 'g3',
        uci: 'g2g3',
        turn: ChessColor.white,
        variations: [
          [
            ChessMove(
              num: 12,
              fen: '8/8/8/8/8/8/8/8 b - - 0 12',
              san: 'Be2',
              uci: 'c4e2',
              turn: ChessColor.white,
            ),
            ChessMove(
              num: 12,
              fen: '8/8/8/8/8/8/8/8 w - - 1 13',
              san: 'Bd7',
              uci: 'c8d7',
              turn: ChessColor.black,
            ),
            ChessMove(
              num: 13,
              fen: '8/8/8/8/8/8/8/8 b - - 0 13',
              san: 'g3',
              uci: 'g2g3',
              turn: ChessColor.white,
            ),
            ChessMove(
              num: 13,
              fen: '8/8/8/8/8/8/8/8 w - - 1 14',
              san: 'Qe7',
              uci: 'd8e7',
              turn: ChessColor.black,
            ),
          ],
        ],
      ),
      ChessMove(
        num: 12,
        fen: '8/8/8/8/8/8/8/8 w - - 1 13',
        san: 'Qg4',
        uci: 'd8g4',
        turn: ChessColor.black,
      ),
    ],
  );
}

ChessGame _najdorfInlineVariationContextGame() {
  return ChessGame(
    gameId: 'najdorf-inline-variation-context-test',
    startingFen: '8/8/8/8/8/8/8/8 w - - 0 6',
    metadata: const <String, dynamic>{},
    mainline: [
      ChessMove(
        num: 6,
        fen: '8/8/8/8/8/8/8/8 b - - 0 6',
        san: 'h4',
        uci: 'h2h4',
        turn: ChessColor.white,
      ),
      ChessMove(
        num: 6,
        fen: '8/8/8/8/8/8/8/8 w - - 0 7',
        san: 'h6',
        uci: 'h7h6',
        turn: ChessColor.black,
      ),
      ChessMove(
        num: 7,
        fen: '8/8/8/8/8/8/8/8 b - - 1 7',
        san: 'Bc4',
        uci: 'f1c4',
        turn: ChessColor.white,
        variations: [
          [
            ChessMove(
              num: 7,
              fen: '8/8/8/8/8/8/8/8 b - - 1 7',
              san: 'h5',
              uci: 'h4h5',
              turn: ChessColor.white,
            ),
          ],
        ],
      ),
      ChessMove(
        num: 7,
        fen: '8/8/8/8/8/8/8/8 w - - 0 8',
        san: 'e6',
        uci: 'e7e6',
        turn: ChessColor.black,
        variations: [
          [
            ChessMove(
              num: 7,
              fen: '8/8/8/8/8/8/8/8 w - - 0 8',
              san: 'Nc6',
              uci: 'b8c6',
              turn: ChessColor.black,
            ),
          ],
        ],
      ),
    ],
  );
}

ChessGame _inlineSiblingVariationOrderGame() {
  final game = ChessGame.fromPgn(
    'inline-sibling-order-test',
    '1. Nf3 Nf6 2. c4 c6 3. Nc3 d5 4. d4 g6 5. cxd5 cxd5 '
        '6. Bf4 Nc6 7. h3 Bg7 8. e3 O-O 9. Bd3 Bf5 10. O-O Bxd3 '
        '11. Qxd3 Rc8',
  );

  final mainline = List<ChessMove>.of(game.mainline);
  mainline[19] = mainline[19].copyWith(
    variations: <ChessLine>[
      <ChessMove>[mainline[20].copyWith(san: 'Qe2', uci: 'd1e2')],
    ],
    overrideVariations: true,
  );
  mainline[20] = mainline[20].copyWith(
    variations: <ChessLine>[
      <ChessMove>[mainline[21].copyWith(san: 'e5', uci: 'e7e5')],
    ],
    overrideVariations: true,
  );
  return game.copyWith(mainline: mainline);
}

ChessGame _sampleGameWithSidelineNag() {
  final game = _sampleGame();
  final mainline = List<ChessMove>.of(game.mainline);
  final first = mainline.first;
  final variations = List<ChessLine>.of(
    first.variations ?? const <ChessLine>[],
  );
  final sideline = List<ChessMove>.of(variations.first);
  sideline[0] = sideline[0].copyWith(nags: const <int>[1]);
  variations[0] = sideline;
  mainline[0] = first.copyWith(
    variations: variations,
    overrideVariations: true,
  );
  return game.copyWith(mainline: mainline);
}

ChessGame _sampleGameWithMainlineNag() =>
    _sampleGameWithMainlineNags(const <int>[2]);

ChessGame _sampleGameWithMainlineNags(List<int> nags) {
  final game = _sampleGame();
  final mainline = List<ChessMove>.of(game.mainline);
  mainline[2] = mainline[2].copyWith(nags: List<int>.unmodifiable(nags));
  return game.copyWith(mainline: mainline);
}

Widget _host({
  required ChessGame game,
  required ValueChanged<ChessMovePointer> onJump,
  ChessMovePointer activePointer = const [2],
  ScrollController? scrollController,
  bool useFigurine = false,
  PieceAssets? pieceAssets,
  double width = 360,
  double height = 420,
  Map<int, LichessMoveAnnotation> lichessAnnotations =
      const <int, LichessMoveAnnotation>{},
  Map<int, List<int>> userNags = const <int, List<int>>{},
  void Function(int ply, int? nag)? onSetUserQualityNag,
  void Function(int ply, int nag)? onToggleUserNag,
  void Function(int ply)? onClearUserNags,
  void Function(ChessMovePointer pointer, int nag)? onToggleMoveNag,
  void Function(ChessMovePointer pointer)? onClearMoveNags,
  void Function(ChessMovePointer pointer)? onClearMoveQualityAnnotation,
  VoidCallback? onClearAllCommentary,
  void Function(ChessMovePointer pointer, String? comment)? onSetMoveComment,
  void Function(ChessMovePointer pointer)? onPromoteVariation,
  void Function(ChessMovePointer pointer)? onDeleteVariation,
  ValueNotifier<NotationLayoutMode>? layoutModeController,
  NotationVariationCollapseController? variationCollapseController,
  Set<String> positionArrowKeys = const <String>{},
  bool allowPgnCopy = true,
}) {
  final notation = NotationLadderView(
    game: game,
    activePointer: activePointer,
    onJump: onJump,
    scrollController: scrollController,
    lichessAnnotations: lichessAnnotations,
    userNags: userNags,
    onSetUserQualityNag: onSetUserQualityNag,
    onToggleUserNag: onToggleUserNag,
    onClearUserNags: onClearUserNags,
    onToggleMoveNag: onToggleMoveNag,
    onClearMoveNags: onClearMoveNags,
    onClearMoveQualityAnnotation: onClearMoveQualityAnnotation,
    onClearAllCommentary: onClearAllCommentary,
    onSetMoveComment: onSetMoveComment,
    onPromoteVariation: onPromoteVariation,
    onDeleteVariation: onDeleteVariation,
    layoutModeController: layoutModeController,
    variationCollapseController: variationCollapseController,
    positionArrowKeys: positionArrowKeys,
    useFigurine: useFigurine,
    pieceAssets: pieceAssets,
  );

  return MaterialApp(
    home: Scaffold(
      body: SizedBox(
        width: width,
        height: height,
        child:
            allowPgnCopy
                ? notation
                : NotationExportScope(allowPgnCopy: false, child: notation),
      ),
    ),
  );
}

ChessGame _longGame() {
  return ChessGame(
    gameId: 'notation-long-test',
    startingFen: Chess.initial.fen,
    metadata: const <String, dynamic>{},
    mainline: List<ChessMove>.generate(48, (index) {
      final whiteToMove = index.isEven;
      return ChessMove(
        num: index ~/ 2 + 1,
        fen: Chess.initial.fen,
        san: whiteToMove ? 'e4' : 'e5',
        uci: whiteToMove ? 'e2e4' : 'e7e5',
        turn: whiteToMove ? ChessColor.white : ChessColor.black,
      );
    }),
  );
}

ChessGame _largeGameWithVariation() {
  ChessMove move(int index, {List<ChessLine>? variations}) {
    final whiteToMove = index.isEven;
    return ChessMove(
      num: index ~/ 2 + 1,
      fen: Chess.initial.fen,
      san: whiteToMove ? 'e4' : 'e5',
      uci: whiteToMove ? 'e2e4' : 'e7e5',
      turn: whiteToMove ? ChessColor.white : ChessColor.black,
      variations: variations,
    );
  }

  return ChessGame(
    gameId: 'notation-large-expanded-test',
    startingFen: Chess.initial.fen,
    metadata: const <String, dynamic>{},
    mainline: List<ChessMove>.generate(320, (index) {
      if (index != 0) return move(index);
      return move(
        index,
        variations: [
          [
            ChessMove(
              num: 1,
              fen: Chess.initial.fen,
              san: 'c5',
              uci: 'c7c5',
              turn: ChessColor.black,
            ),
            ChessMove(
              num: 2,
              fen: Chess.initial.fen,
              san: 'Bb5',
              uci: 'f1b5',
              turn: ChessColor.white,
            ),
          ],
        ],
      );
    }),
  );
}

ChessGame _transpositionMarkerGame() {
  final e4 = Chess.initial.play(NormalMove.fromUci('e2e4'));
  return ChessGame(
    gameId: 'notation-transposition-marker-test',
    startingFen: Chess.initial.fen,
    metadata: const <String, dynamic>{},
    mainline: [
      ChessMove(
        num: 1,
        fen: e4.fen,
        san: 'e4',
        uci: 'e2e4',
        turn: ChessColor.white,
      ),
      ChessMove(
        num: 1,
        fen: e4.fen,
        san: 'e5',
        uci: 'e7e5',
        turn: ChessColor.black,
      ),
    ],
  );
}

Finder _qualityBadge(String label) => find.byWidgetPredicate(
  (widget) => widget is DesktopTooltip && widget.message == label,
);

ChessGame _sampleGame() {
  final e4 = Chess.initial.play(NormalMove.fromUci('e2e4'));
  final e5 = e4.play(NormalMove.fromUci('e7e5'));
  final nf3 = e5.play(NormalMove.fromUci('g1f3'));
  final nc6 = nf3.play(NormalMove.fromUci('b8c6'));
  final c5 = e4.play(NormalMove.fromUci('c7c5'));

  return ChessGame(
    gameId: 'notation-test',
    startingFen: Chess.initial.fen,
    metadata: const <String, dynamic>{},
    mainline: [
      ChessMove(
        num: 1,
        fen: e4.fen,
        san: 'e4',
        uci: 'e2e4',
        turn: ChessColor.white,
        variations: [
          [
            ChessMove(
              num: 1,
              fen: c5.fen,
              san: 'c5',
              uci: 'c7c5',
              turn: ChessColor.black,
            ),
          ],
        ],
      ),
      ChessMove(
        num: 1,
        fen: e5.fen,
        san: 'e5',
        uci: 'e7e5',
        turn: ChessColor.black,
      ),
      ChessMove(
        num: 2,
        fen: nf3.fen,
        san: 'Nf3',
        uci: 'g1f3',
        turn: ChessColor.white,
      ),
      ChessMove(
        num: 2,
        fen: nc6.fen,
        san: 'Nc6',
        uci: 'b8c6',
        turn: ChessColor.black,
      ),
    ],
  );
}
