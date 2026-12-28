// CONTRACT §8 and §10: everything that leaves a board opened from a
// published collection (GIF, Play from here, Save, Like, the comment
// editor's text) follows the reader's verdicts and the game's copy level.
import 'package:chessever/desktop/panes/board_pane.dart'
    show PlayFromHereSeedKind, collectionPlayFromHereSeed;
import 'package:chessever/desktop/shell/side_boards.dart';
import 'package:chessever/desktop/state/active_board_game.dart';
import 'package:chessever/desktop/widgets/board_share_dialog.dart';
import 'package:chessever/desktop/widgets/collections/collection_actions.dart';
import 'package:chessever/repository/gamebase/collections/collection_copy_pgn.dart';
import 'package:chessever/repository/gamebase/collections/collections_models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Generate GIF', () {
    test('only where the PGN may be copied and the level is not none', () {
      expect(
        boardShareOffersGif(
          allowPgnCopy: true,
          copyLevel: CollectionCopyLevel.full,
        ),
        isTrue,
      );
      expect(
        boardShareOffersGif(
          allowPgnCopy: true,
          copyLevel: CollectionCopyLevel.moves,
        ),
        isTrue,
      );
      expect(
        boardShareOffersGif(
          allowPgnCopy: true,
          copyLevel: CollectionCopyLevel.none,
        ),
        isFalse,
      );
      expect(
        boardShareOffersGif(
          allowPgnCopy: false,
          copyLevel: CollectionCopyLevel.full,
        ),
        isFalse,
      );
    });

    test('a refused game keeps the still image and nothing else', () {
      expect(
        boardShareActions(
          allowPgnCopy: false,
          copyLevel: CollectionCopyLevel.none,
        ),
        {BoardShareAction.image},
      );
    });
  });

  group('Play from here', () {
    PlayFromHereSeedKind seed({
      bool collection = true,
      bool copy = true,
      bool save = true,
      CollectionCopyLevel level = CollectionCopyLevel.full,
      bool inVariation = false,
    }) => collectionPlayFromHereSeed(
      isCollectionBoard: collection,
      allowGameCopy: copy,
      allowGameSave: save,
      copyLevel: level,
      inVariation: inVariation,
    );

    test('every other board plays from the line, as before', () {
      expect(
        seed(collection: false, copy: false, save: false, inVariation: true),
        PlayFromHereSeedKind.line,
      );
    });

    test('a collection game needs both copy and save', () {
      expect(seed(copy: false), PlayFromHereSeedKind.none);
      expect(seed(save: false), PlayFromHereSeedKind.none);
      expect(seed(level: CollectionCopyLevel.none), PlayFromHereSeedKind.none);
      expect(seed(), PlayFromHereSeedKind.line);
      expect(seed(inVariation: true), PlayFromHereSeedKind.line);
    });

    test('at moves, a line through a variation starts from the FEN', () {
      expect(seed(level: CollectionCopyLevel.moves), PlayFromHereSeedKind.line);
      expect(
        seed(level: CollectionCopyLevel.moves, inVariation: true),
        PlayFromHereSeedKind.fen,
      );
    });
  });

  group('a restricted PGN (CONTRACT §12)', () {
    // An older server answered canCopy/canSave true from the groups and
    // sent no `access`: the effective gate still closes every egress.
    final collection = Collection.fromJson({
      'id': 'c1',
      'slug': 'tal',
      'kind': 'book',
      'title': 'Tal',
      'copyRules': {
        'copy': {'free': true, 'premium': true, 'buyers': true},
        'save': {'free': true, 'premium': true, 'buyers': true},
        'analysis': 'full',
      },
      'canCopy': true,
      'canSave': true,
    });
    final card = CollectionGameCard.fromJson({
      'id': 'g1',
      'white': {'name': 'A'},
      'black': {'name': 'B'},
      'copy': 'full',
    });
    test('the effective gate and level close copy, save, GIF and play', () {
      expect(collection.canCopy, isTrue);
      expect(collection.effectiveCanCopy, isFalse);
      expect(collection.effectiveCanSave, isFalse);
      final level = collectionGameCopyLevel(card, collection);
      expect(level, CollectionCopyLevel.none);
      expect(
        boardShareOffersGif(
          allowPgnCopy: collection.effectiveCanCopy,
          copyLevel: level,
        ),
        isFalse,
      );
      expect(
        collectionPlayFromHereSeed(
          isCollectionBoard: true,
          allowGameCopy: collection.effectiveCanCopy,
          allowGameSave: collection.effectiveCanSave,
          copyLevel: level,
          inVariation: false,
        ),
        PlayFromHereSeedKind.none,
      );
      expect(
        collectionTextMayLeave(
          allowCopy: collection.effectiveCanCopy,
          level: level,
        ),
        isFalse,
      );
    });

    test('a board opened under the gate offers neither copy nor save', () {
      const args = BoardTabGameArgs(
        pgn: '1. e4 *',
        label: 'A vs B',
        whiteName: 'A',
        blackName: 'B',
        accessContext: collectionAccessContext,
        allowGameCopy: false,
        allowGameSave: false,
        gameListSelectedId: 'g1',
        gameCopyLevels: {'g1': CollectionCopyLevel.none},
      );
      expect(args.offersGameCopy, isFalse);
      expect(args.offersGameSave, isFalse);
    });
  });

  // Its card would otherwise save, like or share what the board refuses.
  test('a protected collection game gets no saving card beside a board', () {
    BoardTabGameArgs args(CollectionCopyLevel level, {required bool may}) =>
        BoardTabGameArgs(
          pgn: '1. e4 *',
          label: 'A vs B',
          whiteName: 'A',
          blackName: 'B',
          accessContext: collectionAccessContext,
          allowGameCopy: may,
          allowGameSave: may,
          gameListSelectedId: 'g1',
          gameCopyLevels: {'g1': level},
        );
    expect(
      sideCardMayLeave(args(CollectionCopyLevel.none, may: false)),
      isFalse,
    );
    expect(
      sideCardMayLeave(args(CollectionCopyLevel.moves, may: true)),
      isFalse,
    );
    expect(sideCardMayLeave(args(CollectionCopyLevel.full, may: true)), isTrue);
    const plain = BoardTabGameArgs(
      pgn: '1. e4 *',
      label: 'A vs B',
      whiteName: 'A',
      blackName: 'B',
    );
    expect(sideCardMayLeave(plain), isTrue);
  });

  group('Like and Save', () {
    test('a collection game with no save verdict offers neither', () {
      const unanswered = BoardTabGameArgs(
        pgn: '1. e4 *',
        label: 'A vs B',
        whiteName: 'A',
        blackName: 'B',
        accessContext: collectionAccessContext,
      );
      expect(unanswered.allowGameSave, isNull);
      expect(unanswered.offersGameSave, isFalse);
      expect(unanswered.offersGameCopy, isFalse);
    });
  });

  group('a board with no args (no verdict)', () {
    test('offers no copy, no save, and no copyable level', () {
      final egress = boardPaneEgress(null);
      expect(egress.offersCopy, isFalse);
      expect(egress.offersSave, isFalse);
      expect(egress.copyLevel, CollectionCopyLevel.none);
    });

    test('a proven clipboard draft can copy the full PGN and save', () {
      final owned = boardPaneEgress(null, ownsClipboardPgn: true);
      expect(owned.offersCopy, isTrue);
      expect(owned.offersSave, isTrue);
      expect(owned.copyLevel, CollectionCopyLevel.full);
    });

    test('source args take precedence even with clipboard provenance', () {
      const gated = BoardTabGameArgs(
        pgn: '1. e4 *',
        label: 'A vs B',
        whiteName: 'A',
        blackName: 'B',
        accessContext: collectionAccessContext,
        allowGameCopy: false,
        allowGameSave: true,
      );
      final denied = boardPaneEgress(gated, ownsClipboardPgn: true);
      expect(denied.offersCopy, isFalse);
      const moves = BoardTabGameArgs(
        pgn: '1. e4 *',
        label: 'A vs B',
        whiteName: 'A',
        blackName: 'B',
        accessContext: collectionAccessContext,
        allowGameCopy: true,
        allowGameSave: true,
        gameListSelectedId: 'g1',
        gameCopyLevels: {'g1': CollectionCopyLevel.moves},
      );
      final allowed = boardPaneEgress(moves, ownsClipboardPgn: true);
      expect(allowed.offersCopy, isTrue);
      expect(allowed.offersSave, isTrue);
      expect(allowed.copyLevel, CollectionCopyLevel.moves);
    });
  });

  group('the comment editor', () {
    test("opens empty over the author's comment unless a copy carries it", () {
      for (final (copy, level, mayLeave) in [
        (true, CollectionCopyLevel.full, true),
        (true, CollectionCopyLevel.moves, false),
        (true, CollectionCopyLevel.none, false),
        (false, CollectionCopyLevel.full, false),
      ]) {
        final leaves = collectionTextMayLeave(allowCopy: copy, level: level);
        expect(leaves, mayLeave, reason: '$copy $level');
        expect(
          moveCommentEditorSeed('Best by test', textMayLeave: leaves),
          mayLeave ? 'Best by test' : '',
        );
      }
      expect(moveCommentEditorSeed(null, textMayLeave: true), '');
    });
  });
}
