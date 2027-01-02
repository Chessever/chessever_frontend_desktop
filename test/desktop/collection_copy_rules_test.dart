import 'package:chessever/desktop/auth/desktop_access_context.dart';
import 'package:chessever/desktop/services/desktop_board_window_payload.dart';
import 'package:chessever/desktop/state/active_board_game.dart';
import 'package:chessever/desktop/widgets/collections/collection_actions.dart';
import 'package:chessever/repository/gamebase/collections/collections_models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';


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

    test('no rules at all fails closed', () {
      final c = Collection.fromJson(detail({'canCopy': true, 'canSave': true}));
      expect(c.copyRules, isNull);
      expect(c.effectiveCanCopy, isFalse);
      expect(c.effectiveCanSave, isFalse);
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

  });
}
