import 'package:chessever/desktop/services/local_pgn_source.dart'
    show localPgnRecordRevision, localPgnRecordFromSnapshot;
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:chessever/desktop/services/local_chess_pgn_fingerprint.dart';
import 'package:chessever/desktop/services/local_library_game_updater.dart';
import 'package:chessever/screens/chessboard/analysis/chess_game.dart';

void main() {
  group('local library game updater', () {
    test('updates only the selected PGN game in place', () async {
      final dir = await Directory.systemTemp.createTemp(
        'chessever-local-update-',
      );
      addTearDown(() => dir.delete(recursive: true));
      final file = File('${dir.path}/database.pgn');
      await file.writeAsString(
        '[Event "One"]\n[White "A"]\n[Black "B"]\n\n1. e4 e5 *\n\n'
        '[Event "Two"]\n[White "C"]\n[Black "D"]\n\n1. d4 d5 *\n',
      );
      final replacement = ChessGame.fromPgn(
        'replacement',
        '[Event "Two"]\n[White "C"]\n[Black "D"]\n\n1. Nf3 Nf6 *',
      );

      await updateLocalLibraryPgnGame(
        target: LocalLibraryGameUpdateTarget(
          sourcePath: file.path,
          indexInFile: 1,
          fileGameCount: 2,
          recordRevision: localPgnRecordRevision(
            localPgnRecordFromSnapshot(
              text: await file.readAsString(),
              indexInFile: 1,
            ),
          ),
        ),
        game: replacement,
      );

      final updated = await file.readAsString();
      expect(updated, contains('[Event "One"]'));
      expect(updated, contains('1. e4 e5'));
      expect(updated, contains('[Event "Two"]'));
      expect(updated, contains('1. Nf3 Nf6'));
      expect(updated, isNot(contains('1. d4 d5')));
    });

    test(
      'successful update returns an identity that supports another update',
      () async {
        final dir = await Directory.systemTemp.createTemp(
          'chessever-local-repeat-update-',
        );
        addTearDown(() => dir.delete(recursive: true));
        final file = File('${dir.path}/database.pgn');
        const original =
            '[Event "Preparation"]\n[White "Original"]\n[Black "Opponent"]\n\n1. e4 e5 *';
        await file.writeAsString('$original\n');

        final firstUpdate = ChessGame.fromPgn(
          'first-update',
          '[Event "Preparation"]\n[White "First name"]\n[Black "Opponent"]\n\n1. e4 e5 2. Nf3 *',
        );
        final firstOutcome = await updateLocalLibraryPgnGame(
          target: LocalLibraryGameUpdateTarget(
            sourcePath: file.path,
            indexInFile: 0,
            fileGameCount: 1,
            pgnFingerprint: localChessPgnFingerprint(original),
            recordRevision: localPgnRecordRevision(original),
          ),
          game: firstUpdate,
        );
        final afterFirstUpdate = await file.readAsString();
        final firstRange = pgnGameRanges(afterFirstUpdate).single;
        final firstSavedPgn =
            afterFirstUpdate.substring(firstRange.start, firstRange.end).trim();
        expect(
          firstOutcome.updateTarget.pgnFingerprint,
          localChessPgnFingerprint(firstSavedPgn),
        );

        final renamedAgain = ChessGame.fromPgn(
          'second-update',
          '[Event "Preparation"]\n[White "Final name"]\n[Black "Opponent"]\n\n1. e4 e5 2. Nf3 *',
        );
        await updateLocalLibraryPgnGame(
          target: firstOutcome.updateTarget,
          game: renamedAgain,
        );

        final finalText = await file.readAsString();
        expect(finalText, contains('[White "Final name"]'));
        expect(finalText, isNot(contains('[White "First name"]')));
      },
    );

    test('refreshed identity still rejects a later external edit', () async {
      final dir = await Directory.systemTemp.createTemp(
        'chessever-local-repeat-update-conflict-',
      );
      addTearDown(() => dir.delete(recursive: true));
      final file = File('${dir.path}/database.pgn');
      const original =
          '[Event "Preparation"]\n[White "Original"]\n[Black "Opponent"]\n\n1. e4 e5 *';
      await file.writeAsString('$original\n');

      final firstOutcome = await updateLocalLibraryPgnGame(
        target: LocalLibraryGameUpdateTarget(
          sourcePath: file.path,
          indexInFile: 0,
          fileGameCount: 1,
          pgnFingerprint: localChessPgnFingerprint(original),
          recordRevision: localPgnRecordRevision(original),
        ),
        game: ChessGame.fromPgn(
          'first-update',
          '[Event "Preparation"]\n[White "First name"]\n[Black "Opponent"]\n\n1. e4 e5 *',
        ),
      );
      const externalEdit =
          '[Event "Externally changed"]\n[White "Other editor"]\n[Black "Opponent"]\n\n1. d4 d5 *\n';
      await file.writeAsString(externalEdit);

      expect(
        () => updateLocalLibraryPgnGame(
          target: firstOutcome.updateTarget,
          game: ChessGame.fromPgn(
            'second-update',
            '[Event "Preparation"]\n[White "Final name"]\n[Black "Opponent"]\n\n1. e4 e5 *',
          ),
        ),
        throwsA(isA<StateError>()),
      );
      expect(await file.readAsString(), externalEdit);
    });

    test(
      'rejects in-place updates when the source PGN game count changed',
      () async {
        final dir = await Directory.systemTemp.createTemp(
          'chessever-local-update-stale-',
        );
        addTearDown(() => dir.delete(recursive: true));
        final file = File('${dir.path}/database.pgn');
        const currentPgn =
            '[Event "One"]\n[White "A"]\n[Black "B"]\n\n1. e4 e5 *\n\n'
            '[Event "Two"]\n[White "C"]\n[Black "D"]\n\n1. d4 d5 *\n\n'
            '[Event "Three"]\n[White "E"]\n[Black "F"]\n\n1. c4 c5 *\n';
        await file.writeAsString(currentPgn);
        final replacement = ChessGame.fromPgn(
          'replacement',
          '[Event "Two"]\n[White "C"]\n[Black "D"]\n\n1. Nf3 Nf6 *',
        );

        expect(
          () => updateLocalLibraryPgnGame(
            target: LocalLibraryGameUpdateTarget(
              sourcePath: file.path,
              indexInFile: 1,
              fileGameCount: 2,
              recordRevision: localPgnRecordRevision(
                localPgnRecordFromSnapshot(text: currentPgn, indexInFile: 1),
              ),
            ),
            game: replacement,
          ),
          throwsA(isA<StateError>()),
        );
        expect(await file.readAsString(), currentPgn);
      },
    );

    test(
      'rejects in-place updates when the indexed game fingerprint changed',
      () async {
        final dir = await Directory.systemTemp.createTemp(
          'chessever-local-update-reordered-',
        );
        addTearDown(() => dir.delete(recursive: true));
        final file = File('${dir.path}/database.pgn');
        const first = '[Event "One"]\n[White "A"]\n[Black "B"]\n\n1. e4 e5 *';
        const second = '[Event "Two"]\n[White "C"]\n[Black "D"]\n\n1. d4 d5 *';
        await file.writeAsString('$second\n\n$first\n');
        final replacement = ChessGame.fromPgn(
          'replacement',
          '[Event "Two"]\n[White "C"]\n[Black "D"]\n\n1. Nf3 Nf6 *',
        );

        expect(
          () => updateLocalLibraryPgnGame(
            target: LocalLibraryGameUpdateTarget(
              sourcePath: file.path,
              indexInFile: 1,
              fileGameCount: 2,
              pgnFingerprint: localChessPgnFingerprint(second),
              recordRevision: localPgnRecordRevision(second),
            ),
            game: replacement,
          ),
          throwsA(isA<StateError>()),
        );
        expect(await file.readAsString(), '$second\n\n$first\n');
      },
    );
  });
}

