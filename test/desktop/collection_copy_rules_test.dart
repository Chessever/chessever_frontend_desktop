import 'package:chessever/desktop/auth/desktop_access_context.dart';
import 'package:chessever/desktop/services/desktop_board_window_payload.dart';
import 'package:chessever/desktop/state/active_board_game.dart';
import 'package:chessever/desktop/state/tournament_games.dart';
import 'package:chessever/desktop/widgets/board_context_menu.dart';
import 'package:chessever/desktop/widgets/collections/collection_actions.dart';
import 'package:chessever/desktop/widgets/event_games_table.dart';
import 'package:chessever/repository/gamebase/collections/collections_models.dart';
import 'package:chessever/revenue_cat_service/subscribe_state.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/collections_fakes.dart';

/// CONTRACT §8: who may copy and who may save a collection's games.
void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Map<String, dynamic> detail([Map<String, dynamic> extra = const {}]) => {
    'id': 'id-tal',
    'slug': 'tal-games',
    'kind': 'book',
    'title': 'Tal',
    'access': 'premium',
    ...extra,
  };

  group('the model', () {
    test('a detail from an older server: no rules, no copy, no save', () {
      final c = Collection.fromJson(detail());
      expect(c.copyRules, isNull);
      expect(c.canCopy, isFalse);
      expect(c.canSave, isFalse);
    });

    test('null and false verdicts are false; only true allows', () {
      expect(
        Collection.fromJson(detail({'canCopy': null, 'canSave': null})).canCopy,
        isFalse,
      );
      final mixed = Collection.fromJson(
        detail({'canCopy': true, 'canSave': false}),
      );
      expect(mixed.canCopy, isTrue);
      expect(mixed.canSave, isFalse);
      // A string is not the server's boolean.
      expect(Collection.fromJson(detail({'canCopy': 'true'})).canCopy, isFalse);
    });

    test('copyRules reads all six flags', () {
      final c = Collection.fromJson(
        detail({
          'copyRules': {
            'copy': {'free': true, 'premium': true, 'buyers': true},
            'save': {'free': false, 'premium': true, 'buyers': false},
          },
        }),
      );
      expect(
        c.copyRules,
        const CollectionCopyRules(
          copy: CollectionActionGroups(free: true, premium: true, buyers: true),
          save: CollectionActionGroups(
            free: false,
            premium: true,
            buyers: false,
          ),
        ),
      );
      expect(c.copyRules!.toJson(), {
        'copy': {'free': true, 'premium': true, 'buyers': true},
        'save': {'free': false, 'premium': true, 'buyers': false},
        // CONTRACT §10: a collection without a level copies everything.
        'analysis': 'full',
        // CONTRACT §12: no `access` on the wire reads as restricted, and
        // the scope defaults to the whole collection.
        'access': 'restricted',
        'scope': 'collection',
      });
    });

    test('a partial object is completed from the defaults (nobody)', () {
      final rules = CollectionCopyRules.tryParse({
        'copy': {'premium': true},
      });
      expect(
        rules!.copy,
        const CollectionActionGroups(free: false, premium: true, buyers: false),
      );
      expect(rules.save, CollectionActionGroups.nobody);
      expect(CollectionCopyRules.tryParse('nope'), isNull);
      expect(
        CollectionCopyRules.defaults.copy,
        const CollectionActionGroups(
          free: false,
          premium: false,
          buyers: false,
        ),
      );
      expect(CollectionCopyRules.defaults.save, CollectionActionGroups.nobody);
      expect(
        CollectionCopyRules.defaults.access,
        CollectionPgnAccess.restricted,
      );
    });

    test('a summary without the fields reads as before', () {
      final c = Collection.fromJson({
        'id': 'id-tal',
        'slug': 'tal-games',
        'kind': 'book',
        'title': 'Tal',
        'access': 'free',
      });
      expect(c.mode, CollectionMode.free);
      expect(c.canCopy, isFalse);
      expect(c.canSave, isFalse);
    });
  });

  group('restricted by default (CONTRACT §12)', () {
    test('access: only open opens; missing, null and unknown restrict', () {
      CollectionPgnAccess access(Object? raw) =>
          CollectionCopyRules.tryParse({'access': raw})!.access;
      expect(access('open'), CollectionPgnAccess.open);
      expect(access('Open'), CollectionPgnAccess.open);
      expect(access('restricted'), CollectionPgnAccess.restricted);
      expect(access(null), CollectionPgnAccess.restricted);
      expect(access('ajar'), CollectionPgnAccess.restricted);
      expect(access(true), CollectionPgnAccess.restricted);
      expect(access('open').wireName, 'open');
      expect(access(null).wireName, 'restricted');
    });

    test('scope: perGame only, read case-insensitively', () {
      CollectionCopyScope scope(Object? raw) =>
          CollectionCopyRules.tryParse({'scope': raw})!.scope;
      expect(scope('perGame'), CollectionCopyScope.perGame);
      expect(scope('pergame'), CollectionCopyScope.perGame);
      expect(scope('PERGAME'), CollectionCopyScope.perGame);
      expect(scope('collection'), CollectionCopyScope.collection);
      expect(scope(null), CollectionCopyScope.collection);
      expect(scope('each'), CollectionCopyScope.collection);
      expect(
        CollectionCopyScope.perGame.wireName,
        'perGame',
        reason: 'the canonical writer value',
      );
    });

    test('per-game access reads its three wire values and nothing else', () {
      expect(
        CollectionGameAccess.tryParse('restricted'),
        CollectionGameAccess.restricted,
      );
      expect(
        CollectionGameAccess.tryParse('buyers'),
        CollectionGameAccess.buyers,
      );
      expect(
        CollectionGameAccess.tryParse('Everyone'),
        CollectionGameAccess.everyone,
      );
      expect(CollectionGameAccess.tryParse('open'), isNull);
      expect(CollectionGameAccess.tryParse(null), isNull);
    });

    test(
      'an older server\u2019s canCopy true cannot open a restricted PGN',
      () {
        // Rules without `access` (a server from before §12): the verdicts say
        // yes, the effective gate still says no.
        final c = Collection.fromJson(
          detail({
            'copyRules': {
              'copy': {'free': true, 'premium': true, 'buyers': true},
              'save': {'free': true, 'premium': true, 'buyers': true},
              'analysis': 'full',
            },
            'canCopy': true,
            'canSave': true,
          }),
        );
        expect(c.canCopy, isTrue);
        expect(c.pgnRestricted, isTrue);
        expect(c.effectiveCanCopy, isFalse);
        expect(c.effectiveCanSave, isFalse);
      },
    );

    test('open: the server verdicts count, each on its own', () {
      Collection open({required bool canCopy, required bool canSave}) =>
          Collection.fromJson(
            detail({
              'copyRules': {'access': 'open'},
              'canCopy': canCopy,
              'canSave': canSave,
            }),
          );
      expect(open(canCopy: true, canSave: true).effectiveCanCopy, isTrue);
      expect(open(canCopy: true, canSave: true).effectiveCanSave, isTrue);
      expect(open(canCopy: false, canSave: true).effectiveCanCopy, isFalse);
      // Save keeps its own verdict while open (CONTRACT §8); only the top
      // switch and, per game, the level close it.
      expect(open(canCopy: false, canSave: true).effectiveCanSave, isTrue);
      expect(open(canCopy: true, canSave: false).effectiveCanSave, isFalse);
    });

    test('no rules at all fails closed', () {
      final c = Collection.fromJson(detail({'canCopy': true, 'canSave': true}));
      expect(c.copyRules, isNull);
      expect(c.effectiveCanCopy, isFalse);
      expect(c.effectiveCanSave, isFalse);
    });

    test('the effective level: restricted wins over the card\u2019s own', () {
      CollectionGameCard card(Object? copy) => CollectionGameCard.fromJson({
        'id': 'g1',
        'white': {'name': 'A'},
        'black': {'name': 'B'},
        if (copy != null) 'copy': copy,
      });
      Collection withRules(Map<String, Object?> rules) =>
          Collection.fromJson(detail({'copyRules': rules}));

      final restricted = withRules({
        'access': 'restricted',
        'analysis': 'full',
      });
      expect(
        collectionGameCopyLevel(card('full'), restricted),
        CollectionCopyLevel.none,
      );
      final perGame = withRules({'access': 'open', 'scope': 'perGame'});
      expect(
        collectionGameCopyLevel(card(null), perGame),
        CollectionCopyLevel.none,
        reason: 'no level of its own under a per-game scope fails closed',
      );
      expect(
        collectionGameCopyLevel(card('moves'), perGame),
        CollectionCopyLevel.moves,
      );
      final whole = withRules({
        'access': 'open',
        'scope': 'collection',
        'analysis': 'moves',
      });
      expect(
        collectionGameCopyLevel(card(null), whole),
        CollectionCopyLevel.moves,
      );
      expect(
        collectionGameCopyLevel(card('full'), whole),
        CollectionCopyLevel.full,
      );
      expect(
        collectionGameCopyLevel(card(null), Collection.fromJson(detail())),
        CollectionCopyLevel.full,
        reason: 'no rules: the old fallback (effectiveCanCopy still decides)',
      );
    });
  });

  group('the board', () {
    const plain = BoardTabGameArgs(
      pgn: '1. e4 e5 *',
      label: 'A vs B',
      whiteName: 'A',
      blackName: 'B',
    );
    const fromCollection = BoardTabGameArgs(
      pgn: '1. e4 e5 *',
      label: 'A vs B',
      whiteName: 'A',
      blackName: 'B',
      accessContext: collectionAccessContext,
    );

    test('every other board keeps copy and save, as before', () {
      expect(plain.offersGameCopy, isTrue);
      expect(plain.offersGameSave, isTrue);
      final broadcast = plain.copyWith(
        accessContext: const DesktopAccessContext(
          feature: DesktopFeature.broadcast,
          action: DesktopAction.openContent,
          origin: DesktopDiscoveryOrigin.broadcast,
        ),
      );
      expect(broadcast.offersGameCopy, isTrue);
      expect(broadcast.offersGameSave, isTrue);
    });

    test('a collection board without verdicts offers neither', () {
      expect(fromCollection.offersGameCopy, isFalse);
      expect(fromCollection.offersGameSave, isFalse);
    });

    test('a collection board follows each verdict on its own', () {
      final copyOnly = fromCollection.copyWith(
        allowGameCopy: true,
        allowGameSave: false,
      );
      expect(copyOnly.offersGameCopy, isTrue);
      expect(copyOnly.offersGameSave, isFalse);
      final saveOnly = fromCollection.copyWith(
        allowGameCopy: false,
        allowGameSave: true,
      );
      expect(saveOnly.offersGameCopy, isFalse);
      expect(saveOnly.offersGameSave, isTrue);
    });

    test('a copy keeps the verdicts', () {
      final args = fromCollection.copyWith(allowGameCopy: true);
      final moved = args.copyWith(pgn: '1. d4 d5 *', initialFen: 'x');
      expect(moved.allowGameCopy, isTrue);
      expect(moved.allowGameSave, isNull);
      expect(moved.offersGameSave, isFalse);
    });

    test('a detached window keeps the verdicts; old payloads keep none', () {
      final payload = DesktopBoardWindowPayload.fromArgs(
        fromCollection.copyWith(allowGameCopy: true, allowGameSave: false),
      );
      final back = DesktopBoardWindowPayload.decode(payload.encode()).args!;
      expect(back.allowGameCopy, isTrue);
      expect(back.allowGameSave, isFalse);
      expect(back.accessContext?.isCollectionContent, isTrue);

      final legacy =
          DesktopBoardWindowPayload.decode(
            DesktopBoardWindowPayload.fromArgs(fromCollection).encode(),
          ).args!;
      expect(legacy.allowGameCopy, isNull);
      expect(legacy.offersGameCopy, isFalse);
      expect(
        DesktopBoardWindowPayload.fromArgs(
          plain,
        ).toJson()['args'].toString().contains('allowGame'),
        isFalse,
      );
    });

    test('the rail copies a collection game only with canCopy', () {
      const game = TournamentGameSummary(
        id: 'g1',
        name: 'A vs B',
        whitePlayer: 'A',
        blackPlayer: 'B',
        hasPgn: true,
      );
      final container = ProviderContainer(
        overrides: [
          subscriptionProvider.overrideWith(
            (ref) => FakeSubscription(freeSubscription),
          ),
        ],
      );
      addTearDown(container.dispose);
      bool admit(BoardTabGameArgs args, DesktopAction action) =>
          admitEventRailContentAction(
            container,
            activeArgs: args,
            games: const [game],
            action: action,
            surface: 'test',
          );

      final canCopy = fromCollection.copyWith(allowGameCopy: true);
      expect(admit(canCopy, DesktopAction.copy), isTrue);
      expect(
        admit(canCopy, DesktopAction.insertMove),
        isFalse,
        reason: 'inserting into another game is never offered',
      );
      expect(
        admit(fromCollection.copyWith(allowGameSave: true), DesktopAction.copy),
        isFalse,
        reason: 'saving does not allow copying',
      );
      expect(admit(fromCollection, DesktopAction.copy), isFalse);
    });
  });

  group('the board menu', () {
    Future<Map<String, int>> openMenu(
      WidgetTester tester, {
      required bool canCopyOrSavePgn,
      bool? canSaveGameToLibrary,
    }) async {
      final calls = <String, int>{};
      void hit(String name) => calls[name] = (calls[name] ?? 0) + 1;
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: Scaffold(
              body: Consumer(
                builder:
                    (context, ref, _) => TextButton(
                      onPressed:
                          () => showBoardContextMenu(
                            ref,
                            context,
                            position: const Offset(20, 20),
                            onShareGame: () => hit('share'),
                            onFlipBoard: () {},
                            onToggleBoardFocus: () {},
                            onCopyPgn: () => hit('copy'),
                            onCopyFen: () {},
                            onSavePgn: () => hit('file'),
                            onSaveGameToLibrary: () => hit('library'),
                            onOpenBoardSettings: () {},
                            onOpenPositionSetup: () {},
                            canCopyOrSavePgn: canCopyOrSavePgn,
                            canSaveGameToLibrary: canSaveGameToLibrary,
                            boardFocusMode: false,
                          ),
                      child: const Text('menu'),
                    ),
              ),
            ),
          ),
        ),
      );
      Future<void> pick(String label) async {
        await tester.tap(find.text('menu'));
        await tester.pumpAndSettle();
        await tester.tap(find.text(label));
        await tester.pumpAndSettle();
        // A disabled row leaves the menu open: close it.
        if (find.text('Flip board').evaluate().isNotEmpty) {
          await tester.tapAt(const Offset(700, 560));
          await tester.pumpAndSettle();
        }
      }

      await pick('Copy PGN');
      await pick('Save to library…');
      await pick('Save PGN to file...');
      // Let the menu's closing timers run out.
      await tester.pump(const Duration(seconds: 2));
      return calls;
    }

    testWidgets('save only: Save to library works, the copies do not', (
      tester,
    ) async {
      final calls = await openMenu(
        tester,
        canCopyOrSavePgn: false,
        canSaveGameToLibrary: true,
      );
      expect(calls, {'library': 1});
    });

    testWidgets('copy only: Copy PGN and the file work, the library not', (
      tester,
    ) async {
      final calls = await openMenu(
        tester,
        canCopyOrSavePgn: true,
        canSaveGameToLibrary: false,
      );
      expect(calls, {'copy': 1, 'file': 1});
    });

    testWidgets('without the new flag the menu reads as before', (
      tester,
    ) async {
      expect(await openMenu(tester, canCopyOrSavePgn: true), {
        'copy': 1,
        'library': 1,
        'file': 1,
      });
      expect(await openMenu(tester, canCopyOrSavePgn: false), isEmpty);
    });
  });
}
