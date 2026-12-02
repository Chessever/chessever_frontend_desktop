import 'package:chessever/desktop/widgets/notation_ladder_view.dart';
import 'package:chessever/screens/chessboard/analysis/chess_game.dart';
import 'package:chessever/screens/chessboard/utils/chessever_annotation.dart'
    show chesseverAnnotationsFromMainline;
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';

// The notation of a live game whose report the feed rewrites after every
// move: badges appear, change and disappear on any move, and the notation must
// take each write in place, at the same size.

const _head =
    '[Event "WCC"]\n[Round "7"]\n[White "Gukesh, D"]\n[Black "Ding, Liren"]\n'
    '[Result "*"]\n';

ChessGame _live(String movetext, {bool live = true, bool stamped = false}) {
  final game = ChessGame.fromPgn(
    '',
    '$_head${stamped ? '[ChessEverReport "v1 test"]\n' : ''}\n$movetext *',
  );
  return game.copyWith(
    metadata: <String, dynamic>{
      ...game.metadata,
      ChessGame.metadataIsLiveKey: live,
    },
  );
}

const _sans = <String>['d4', 'd5', 'c4', 'e6', 'Nc3', 'Nf6', 'cxd5', 'exd5'];

/// [movetext] with the broadcast's `[%clk]` after every move, as the feed
/// writes it; the clock pill sits after the badge slot.
String _clocked(String movetext) {
  final out = <String>[];
  var ply = 0;
  for (final token in movetext.split(' ')) {
    out.add(token);
    if (_sans.contains(token)) {
      out.add('{ [%clk 1:${(59 - ply).toString().padLeft(2, '0')}:00] }');
      ply++;
    }
  }
  return out.join(' ');
}

Finder _san(String san) => find.byWidgetPredicate(
  (widget) => widget is RichText && widget.text.toPlainText() == san,
);

/// The clock pill (or elapsed-time pill) of [san]'s move.
Finder _clockOf(String san) => find.descendant(
  of: _chip(san),
  matching: find.byWidgetPredicate(
    (widget) => const {
      '_ClockBadge',
      '_ElapsedTimeBadge',
    }.contains(widget.runtimeType.toString()),
  ),
);

Finder _chip(String san) => find.ancestor(
  of: _san(san),
  matching: find.byWidgetPredicate(
    (widget) => widget.runtimeType.toString() == '_LadderChip',
  ),
);

List<String> _qualityMarks() => [
  for (final element in find.byType(SvgPicture).evaluate())
    if ((element.widget as SvgPicture).bytesLoader case final SvgAssetLoader l)
      l.assetName,
  for (final element in find.byType(Text).evaluate())
    if (const {
      '?!',
      '?',
      '??',
      '!',
      '!!',
      '!?',
    }.contains((element.widget as Text).data))
      (element.widget as Text).data!,
];

class _Host extends StatelessWidget {
  const _Host({
    required this.game,
    required this.layout,
    this.userNags = const <int, List<int>>{},
    this.collapse,
    this.width = 300,
    this.serverMoveQualityOnly = false,
  });

  final ValueListenable<ChessGame> game;
  final bool serverMoveQualityOnly;
  final ValueNotifier<NotationLayoutMode> layout;
  final Map<int, List<int>> userNags;
  final NotationVariationCollapseController? collapse;
  final double width;

  @override
  Widget build(BuildContext context) => MaterialApp(
    home: Scaffold(
      body: SizedBox(
        width: width,
        height: 500,
        child: ValueListenableBuilder<ChessGame>(
          valueListenable: game,
          builder:
              (context, value, _) => NotationLadderView(
                game: value,
                activePointer: const <int>[],
                onJump: (_) {},
                serverMoveQualityOnly: serverMoveQualityOnly,
                // What the Board passes for PGN-carried classes.
                lichessAnnotations: chesseverAnnotationsFromMainline(value),
                userNags: userNags,
                layoutModeController: layout,
                variationCollapseController: collapse,
                showHeader: false,
              ),
        ),
      ),
    ),
  );
}

void main() {
  for (final mode in NotationLayoutMode.values) {
    testWidgets('${mode.name}: live report writes update moves in place, '
        'at the same width and place', (tester) async {
      final layout = ValueNotifier(mode);
      addTearDown(layout.dispose);
      // Raw write, report, next raw write, report that re-judges earlier
      // moves: the badge on Nf6 appears, is dropped, then comes back changed.
      const book = '1. d4 \$247 d5 \$247 2. c4 \$247 e6 \$247 3. Nc3 \$247';
      final writes = <ChessGame>[
        _live(_clocked('1. d4 d5 2. c4 e6 3. Nc3 Nf6')),
        _live(_clocked('$book Nf6 \$1 \$242'), stamped: true),
        _live(_clocked('$book Nf6 \$1 \$242 4. cxd5')),
        _live(_clocked('$book Nf6 4. cxd5 \$1 \$241'), stamped: true),
        _live(_clocked('$book Nf6 4. cxd5 \$1 \$241 exd5')),
        _live(
          _clocked('$book Nf6 \$3 \$240 4. cxd5 exd5 \$4 \$246'),
          stamped: true,
        ),
      ];
      final game = ValueNotifier(writes.first);
      addTearDown(game.dispose);
      await tester.pumpWidget(_Host(game: game, layout: layout));
      await tester.pumpAndSettle();

      final view = tester.state(find.byType(NotationLadderView));
      final states = <String, State>{};
      final sizes = <String, Size>{};
      final places = <String, Offset>{};
      final clocks = <String, Offset>{};
      void record() {
        for (final san in _sans) {
          if (_chip(san).evaluate().isEmpty || states.containsKey(san)) {
            continue;
          }
          states[san] = tester.state(_chip(san));
          sizes[san] = tester.getSize(_chip(san));
          places[san] = tester.getTopLeft(_chip(san));
          clocks[san] = tester.getTopLeft(_clockOf(san));
        }
      }

      record();
      for (var i = 1; i < writes.length; i++) {
        game.value = writes[i];
        await tester.pump();
        expect(
          tester.state(find.byType(NotationLadderView)),
          same(view),
          reason: 'notation remounted on write $i',
        );
        for (final san in states.keys) {
          expect(tester.state(_chip(san)), same(states[san]), reason: san);
          expect(tester.getSize(_chip(san)), sizes[san], reason: san);
          expect(tester.getTopLeft(_chip(san)), places[san], reason: san);
          expect(tester.getTopLeft(_clockOf(san)), clocks[san], reason: san);
        }
        record();
      }
      expect(states.keys, _sans);
      expect(_qualityMarks(), contains('assets/svgs/blunder.svg'));
    });

    testWidgets('${mode.name}: a line the report adds mid-game moves no '
        'later move', (tester) async {
      final layout = ValueNotifier(mode);
      addTearDown(layout.dispose);
      final game = ValueNotifier(
        _live('1. d4 d5 2. c4 e6 3. Nc3 Nf6 \$243 4. cxd5 exd5'),
      );
      addTearDown(game.dispose);
      await tester.pumpWidget(_Host(game: game, layout: layout, width: 600));
      await tester.pumpAndSettle();
      final later = {
        for (final san in const ['cxd5', 'exd5']) san: tester.state(_chip(san)),
      };

      // The report writes the engine's winning line beside a missed win.
      game.value = _live(
        '1. d4 d5 2. c4 e6 3. Nc3 Nf6 \$6 \$243 (3... Be7 4. Nf3) '
        '4. cxd5 exd5',
        stamped: true,
      );
      await tester.pump();

      expect(_san('Be7'), findsOneWidget);
      for (final entry in later.entries) {
        expect(tester.state(_chip(entry.key)), same(entry.value));
      }
    });

    testWidgets('${mode.name}: a live move shows only its report class and '
        'user NAGs', (tester) async {
      final layout = ValueNotifier(mode);
      addTearDown(layout.dispose);
      // A bare `?!` on the feed's write is no ChessEver judgement.
      final game = ValueNotifier(_live('1. d4 d5 \$6 2. c4 \$1 \$242 e6'));
      addTearDown(game.dispose);
      await tester.pumpWidget(_Host(game: game, layout: layout));
      await tester.pumpAndSettle();

      expect(_qualityMarks(), ['assets/svgs/best.svg']);

      // The user's own `?!` is theirs to see.
      await tester.pumpWidget(
        _Host(
          game: game,
          layout: layout,
          userNags: const {
            1: [6],
          },
        ),
      );
      await tester.pump();
      expect(_qualityMarks(), contains('assets/svgs/inaccuracy.svg'));

      // A finished game still shows the verdict its PGN carries.
      game.value = _live('1. d4 d5 \$6 2. c4 e6', live: false);
      await tester.pumpWidget(_Host(game: game, layout: layout));
      await tester.pump();
      expect(_qualityMarks(), contains('assets/svgs/inaccuracy.svg'));
    });

    testWidgets('${mode.name}: a finished broadcast game shows only its '
        'report classes and user NAGs', (tester) async {
      final layout = ValueNotifier(mode);
      addTearDown(layout.dispose);
      final game = ValueNotifier(
        _live('1. d4 d5 \$6 2. c4 \$1 \$242 e6', live: false),
      );
      addTearDown(game.dispose);
      await tester.pumpWidget(
        _Host(game: game, layout: layout, serverMoveQualityOnly: true),
      );
      await tester.pumpAndSettle();
      expect(_qualityMarks(), ['assets/svgs/best.svg']);

      await tester.pumpWidget(
        _Host(
          game: game,
          layout: layout,
          serverMoveQualityOnly: true,
          userNags: const {
            1: [6],
          },
        ),
      );
      await tester.pump();
      expect(_qualityMarks(), contains('assets/svgs/inaccuracy.svg'));
    });

    testWidgets('${mode.name}: the badge slot is reserved for a live game, '
        'and kept when it ends', (tester) async {
      final layout = ValueNotifier(mode);
      addTearDown(layout.dispose);
      final game = ValueNotifier(_live('1. d4 d5', live: false));
      addTearDown(game.dispose);
      await tester.pumpWidget(_Host(game: game, layout: layout));
      await tester.pumpAndSettle();
      final compact = tester.getSize(_chip('d5'));

      game.value = _live('1. d4 d5');
      await tester.pump();
      final live = tester.getSize(_chip('d5'));
      if (mode == NotationLayoutMode.inline) {
        expect(live.width, greaterThan(compact.width));
      }

      game.value = _live('1. d4 d5 \$1 \$242', live: false, stamped: true);
      await tester.pump();
      expect(tester.getSize(_chip('d5')), live);
    });
  }

  testWidgets('a folded line stays folded when the live game moves on', (
    tester,
  ) async {
    final layout = ValueNotifier(NotationLayoutMode.inline);
    addTearDown(layout.dispose);
    final collapse = NotationVariationCollapseController();
    final game = ValueNotifier(_live('1. d4 d5 (1... Nf6 2. Bg5) 2. c4'));
    addTearDown(game.dispose);
    await tester.pumpWidget(
      _Host(game: game, layout: layout, collapse: collapse),
    );
    await tester.pumpAndSettle();
    expect(_san('Bg5'), findsOneWidget);

    collapse.collapseAll();
    await tester.pump();
    expect(_san('Bg5'), findsNothing);

    game.value = _live('1. d4 d5 (1... Nf6 2. Bg5) 2. c4 e6');
    await tester.pump();
    expect(_san('e6'), findsOneWidget);
    expect(_san('Bg5'), findsNothing);
  });
}
