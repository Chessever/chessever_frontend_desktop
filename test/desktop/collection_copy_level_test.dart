import 'package:chessever/desktop/services/collections_reader.dart';
import 'package:chessever/desktop/services/desktop_board_window_payload.dart';
import 'package:chessever/desktop/state/active_board_game.dart';
import 'package:chessever/desktop/widgets/collections/collection_actions.dart';
import 'package:chessever/desktop/widgets/notation_ladder_view.dart';
import 'package:chessever/repository/gamebase/collections/collection_copy_pgn.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/collections_fakes.dart';

/// CONTRACT §10: what a copy of a collection game holds, per collection and
/// per game.
void main() {
  group('movesOnlyPgn', () {
    const annotated = '''
[Event "Candidates Tournament"]
[White "Fischer, Robert James"]
[Black "Tal, Mikhail"]
[Result "1-0"]
[Annotator "Fischer"]

{A game I am proud of.} 1. e4 {[%clk 1:59:58] [%eval 0.25] Best by test.}
c5 \$2 (1... e5 2. Nf3 {the old way} Nc6) 2. Nf3!? d6 ; a line comment
3. d4?! cxd4 \$14 4. Nxd4 (4. Qxd4 Nc6) 4... Nf6 1-0
''';

    test('keeps the headers and the main line, and nothing else', () {
      final out = movesOnlyPgn(annotated);
      expect(out, '''
[Event "Candidates Tournament"]
[White "Fischer, Robert James"]
[Black "Tal, Mikhail"]
[Result "1-0"]
[Annotator "Fischer"]

1. e4 c5 2. Nf3 d6 3. d4 cxd4 4. Nxd4 Nf6 1-0
''');
      for (final gone in [
        '{',
        '%clk',
        '%eval',
        r'$',
        '(',
        '!',
        '?',
        ';',
        'e5',
        'Qxd4',
      ]) {
        expect(out.split('\n\n').last.contains(gone), isFalse, reason: gone);
      }
    });

    test("drops ChessEver's analysis headers, as the phone does", () {
      final out = movesOnlyPgn(
        '[White "A"]\n[ChessEverReport "v1:abc"]\n'
        '[ChessEverClassification "best,good"]\n\n1. e4 e5 *',
      );
      expect(out, contains('[White "A"]'));
      expect(out, isNot(contains('ChessEver')));
      expect(out, contains('1. e4 e5 *'));
    });

    test('keeps the result, a draw with no Result header included', () {
      expect(
        movesOnlyPgn('1. d4 {x} d5 1/2-1/2'),
        contains('1. d4 d5 1/2-1/2'),
      );
      expect(
        movesOnlyPgn('1. d4 {x} d5 1/2-1/2'),
        contains('[Result "1/2-1/2"]'),
      );
      expect(movesOnlyPgn('1. d4 d5 0-1').trim(), endsWith('0-1'));
      expect(
        movesOnlyPgn('[Result "1/2-1/2"]\n\n1. e4 e5 1/2-1/2').trim(),
        endsWith('1. e4 e5 1/2-1/2'),
      );
      expect(movesOnlyPgn('[Result "*"]\n\n1. e4 e5 *').trim(), endsWith('*'));
    });

    test('a game from a set-up position keeps its FEN and move numbers', () {
      final out = movesOnlyPgn('''
[FEN "8/8/8/8/8/8/k7/K6R b - - 0 1"]
[SetUp "1"]
[Result "*"]

1... Kb3 {only move} 2. Rh3+ \$1 *
''');
      expect(out, contains('[FEN "8/8/8/8/8/8/k7/K6R b - - 0 1"]'));
      expect(out.trim(), endsWith('1... Kb3 2. Rh3+ *'));
    });

    test('a game without moves keeps its headers', () {
      final out = movesOnlyPgn('[White "A"]\n[Result "*"]\n\n{empty} *');
      expect(out, contains('[White "A"]'));
      expect(out, isNot(contains('empty')));
    });

    test('collectionCopyPgn leaves a full copy as published', () {
      expect(collectionCopyPgn(annotated, CollectionCopyLevel.full), annotated);
      expect(
        collectionCopyPgn(annotated, CollectionCopyLevel.moves),
        movesOnlyPgn(annotated),
      );
      // Never more than the moves, should a caller get here at `none`.
      expect(
        collectionCopyPgn(annotated, CollectionCopyLevel.none),
        movesOnlyPgn(annotated),
      );
    });
  });

  group('the level', () {
    test('reads the three wire values and nothing else', () {
      expect(CollectionCopyLevel.tryParse('full'), CollectionCopyLevel.full);
      expect(CollectionCopyLevel.tryParse('moves'), CollectionCopyLevel.moves);
      expect(CollectionCopyLevel.tryParse('none'), CollectionCopyLevel.none);
      expect(
        CollectionCopyLevel.tryParse(' Moves '),
        CollectionCopyLevel.moves,
      );
      expect(CollectionCopyLevel.tryParse('analysis'), isNull);
      expect(CollectionCopyLevel.tryParse(null), isNull);
      expect(CollectionCopyLevel.tryParse(true), isNull);
    });

    test('game, else collection, else full', () {
      expect(
        resolveCollectionCopyLevel(
          game: 'none',
          collection: CollectionCopyLevel.moves,
        ),
        CollectionCopyLevel.none,
      );
      expect(
        resolveCollectionCopyLevel(
          game: 'full',
          collection: CollectionCopyLevel.moves,
        ),
        CollectionCopyLevel.full,
        reason: 'a game entry may widen',
      );
      expect(
        resolveCollectionCopyLevel(
          game: 'odd',
          collection: CollectionCopyLevel.moves,
        ),
        CollectionCopyLevel.moves,
      );
      expect(resolveCollectionCopyLevel(), CollectionCopyLevel.full);
      expect(collectionCopyLevelHeader, 'X-Collection-Copy');
    });

    test('copyRules.analysis is full or moves, full by default', () {
      CollectionCopyLevel analysis(Object? raw) =>
          CollectionCopyRules.tryParse({
            'copy': {'free': true},
            if (raw != null) 'analysis': raw,
          })!.analysis;
      expect(analysis(null), CollectionCopyLevel.full);
      expect(analysis('moves'), CollectionCopyLevel.moves);
      expect(analysis('full'), CollectionCopyLevel.full);
      expect(
        analysis('none'),
        CollectionCopyLevel.full,
        reason: 'none is not a collection level',
      );
      expect(
        Collection.fromJson({
          'id': 'c1',
          'slug': 'tal',
          'title': 'Tal',
          'copyRules': {'analysis': 'moves'},
        }).copyRules!.analysis,
        CollectionCopyLevel.moves,
      );
    });

    test("a game card's copy, else the collection's", () {
      CollectionGameCard card(Object? copy) => CollectionGameCard.fromJson({
        'id': 'g1',
        'white': {'name': 'A'},
        'black': {'name': 'B'},
        if (copy != null) 'copy': copy,
      });
      expect(card('none').copy, CollectionCopyLevel.none);
      expect(card(null).copy, isNull);
      expect(card('weird').copy, isNull);
      expect(
        card(null).copyLevelIn(CollectionCopyLevel.moves),
        CollectionCopyLevel.moves,
      );
      expect(card(null).copyLevelIn(null), CollectionCopyLevel.full);
      expect(
        card('full').copyLevelIn(CollectionCopyLevel.moves),
        CollectionCopyLevel.full,
      );
    });

    test('opening a collection maps every game to its own level', () {
      final games = [
        collectionGameFromCard(sampleCard(0), 0)!,
        collectionGameFromCard(
          sampleCard(1, copy: CollectionCopyLevel.none),
          1,
        )!,
        collectionGameFromCard(
          sampleCard(2, copy: CollectionCopyLevel.full),
          2,
        )!,
      ];
      expect(
        collectionGameCopyLevels(games, collection: CollectionCopyLevel.moves),
        {
          'g0': CollectionCopyLevel.moves,
          'g1': CollectionCopyLevel.none,
          'g2': CollectionCopyLevel.full,
        },
      );
      expect(collectionGameCopyLevels(games), {
        'g0': CollectionCopyLevel.full,
        'g1': CollectionCopyLevel.none,
        'g2': CollectionCopyLevel.full,
      });
    });
  });

  group('the board', () {
    const levels = {
      'g0': CollectionCopyLevel.moves,
      'g1': CollectionCopyLevel.none,
      'g2': CollectionCopyLevel.full,
    };
    const board = BoardTabGameArgs(
      pgn: '1. e4 e5 *',
      label: 'A vs B',
      whiteName: 'A',
      blackName: 'B',
      accessContext: collectionAccessContext,
      allowGameCopy: true,
      allowGameSave: true,
      gameListSelectedId: 'g0',
      gameCopyLevels: levels,
    );

    test('copy and save need the verdict and a level other than none', () {
      expect(board.gameCopyLevel, CollectionCopyLevel.moves);
      expect(board.offersGameCopy, isTrue);
      expect(board.offersGameSave, isTrue);

      final held = board.copyWith(gameListSelectedId: 'g1');
      expect(held.gameCopyLevel, CollectionCopyLevel.none);
      expect(held.offersGameCopy, isFalse);
      expect(held.offersGameSave, isFalse);

      // A full game still needs the verdicts.
      final full = board.copyWith(gameListSelectedId: 'g2');
      expect(full.offersGameCopy, isTrue);
      final refused = const BoardTabGameArgs(
        pgn: '1. e4 *',
        label: 'A vs B',
        whiteName: 'A',
        blackName: 'B',
        accessContext: collectionAccessContext,
        allowGameCopy: false,
        allowGameSave: false,
        gameListSelectedId: 'g2',
        gameCopyLevels: levels,
      );
      expect(refused.offersGameCopy, isFalse);
      expect(refused.offersGameSave, isFalse);
    });

    test('a game the map does not name, and every other board, is full', () {
      expect(board.copyLevelForGame('other'), CollectionCopyLevel.full);
      expect(board.copyLevelForGame(null), CollectionCopyLevel.full);
      const plain = BoardTabGameArgs(
        pgn: '1. e4 *',
        label: 'A vs B',
        whiteName: 'A',
        blackName: 'B',
      );
      expect(plain.gameCopyLevel, CollectionCopyLevel.full);
      expect(plain.offersGameCopy, isTrue);
      expect(plain.offersGameSave, isTrue);
    });

    test('a detached window keeps every game its own level', () {
      final back =
          DesktopBoardWindowPayload.decode(
            DesktopBoardWindowPayload.fromArgs(board).encode(),
          ).args!;
      expect(back.gameCopyLevels, levels);
      expect(back.gameCopyLevel, CollectionCopyLevel.moves);
      expect(back.copyWith(gameListSelectedId: 'g1').offersGameCopy, isFalse);

      // Payloads from builds before the levels carry none: every game full.
      final legacy =
          DesktopBoardWindowPayload.decode(
            DesktopBoardWindowPayload.fromArgs(
              board.copyWith(gameCopyLevels: const {}),
            ).encode(),
          ).args!;
      expect(legacy.gameCopyLevels, isEmpty);
      expect(legacy.gameCopyLevel, CollectionCopyLevel.full);
      expect(
        DesktopBoardWindowPayload.fromArgs(
          legacy,
        ).toJson()['args'].toString().contains('gameCopyLevels'),
        isFalse,
      );
    });
  });

  group('the notation', () {
    testWidgets('its Copy PGN reads the level from the export scope', (
      tester,
    ) async {
      late CollectionCopyLevel inside;
      late CollectionCopyLevel outside;
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: Column(
            children: [
              Builder(
                builder: (context) {
                  outside = NotationExportScope.copyLevelOf(context);
                  return const SizedBox();
                },
              ),
              NotationExportScope(
                allowPgnCopy: true,
                copyLevel: CollectionCopyLevel.moves,
                child: Builder(
                  builder: (context) {
                    inside = NotationExportScope.copyLevelOf(context);
                    return const SizedBox();
                  },
                ),
              ),
            ],
          ),
        ),
      );
      expect(outside, CollectionCopyLevel.full);
      expect(inside, CollectionCopyLevel.moves);
    });
  });
}
