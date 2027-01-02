import 'package:chessever/desktop/services/local_pgn_source.dart';
import 'dart:async';
import 'dart:io';

import 'package:dartchess/dartchess.dart' show Chess;
import 'package:flutter_test/flutter_test.dart';
import 'package:chessever/web/shims/local_sqlite.dart' as localsql;

import 'package:chessever/desktop/services/local_chess_database_repository.dart';
import 'package:chessever/desktop/services/local_chess_file_scanner.dart';
import 'package:chessever/desktop/services/local_chess_pgn_append.dart';
import 'package:chessever/desktop/services/local_chess_pgn_fingerprint.dart';

void main() {

  group('appendPgnTextToLocalChessFile', () {
    test(
      'appends valid clipboard PGNs into an existing PGN database',
      () async {
        final dir = await Directory.systemTemp.createTemp(
          'chessever-local-paste-',
        );
        addTearDown(() => dir.delete(recursive: true));
        final file = File('${dir.path}/local.pgn');
        await file.writeAsString(
          '''
[Event "Existing"]
[White "A"]
[Black "B"]
[Result "1/2-1/2"]

1. c4 c5 1/2-1/2
'''.trim(),
        );

        const pasted = '''
[Event "TWIC"]
[White "Grining, Maria"]
[Black "Dietrich, Anja"]
[Result "1-0"]

1. e4 e5 1-0
''';

        final count = await appendPgnTextToLocalChessFile(
          filePath: file.path,
          text: pasted,
        );

        expect(count, 1);
        final contents = await file.readAsString();
        expect(contents, contains('[Event "Existing"]'));
        expect(contents, contains('[Black "Dietrich, Anja"]'));
        expect(contents, contains('1. e4 e5 1-0'));
      },
    );

    test(
      'skips duplicate PGNs using resqlite fingerprints beyond loaded preview',
      () async {
        final dir = await Directory.systemTemp.createTemp(
          'chessever-local-paste-db-dedupe-',
        );
        addTearDown(() => dir.delete(recursive: true));
        final file = File('${dir.path}/local.pgn');
        await file.writeAsString(
          '${_existingPgn.trim()}\n\n${_secondPgn.trim()}\n',
        );
        final db = await localsql.Database.open('${dir.path}/local_chess.db');
        addTearDown(db.close);
        await db.execute('PRAGMA foreign_keys=ON');
        await createLocalChessCacheDatabaseSchema(db);
        final source = await scanLocalChessPaths(<String>[file.path]);
        final fileNode = source.root.singlePlayableDatabaseInSubtree!;
        final writeRepo = LocalChessDatabaseRepository(
          database: () async => db,
        );
        await writeRepo.persistFileNode(fileNode, sourceLabel: source.label);
        final readRepo = LocalChessDatabaseRepository(
          database: () async => db,
          cachedFileNodeGamePreviewLimit: 1,
        );
        final preview = await readRepo.loadFreshFileNode(
          file.path,
          rootPath: dir.path,
        );
        expect(preview, isNotNull);
        expect(preview!.games, hasLength(1));
        expect(preview.gameCount, 2);

        final count = await appendPgnTextToLocalChessDatabaseFile(
          repository: readRepo,
          filePath: file.path,
          text: _secondPgnWithExtraWhitespace,
          fallbackFingerprints: {
            for (final game in preview.games) game.pgnFingerprint,
          },
        );

        expect(count, 0);
        final contents = await file.readAsString();
        expect(
          RegExp(r'\[Event "Second"\]').allMatches(contents),
          hasLength(1),
        );
      },
    );

    test('serializes overlapping identical database pastes', () async {
      final dir = await Directory.systemTemp.createTemp(
        'chessever-local-paste-overlap-',
      );
      addTearDown(() => dir.delete(recursive: true));
      final file = File('${dir.path}/local.pgn');
      await file.writeAsString('${_existingPgn.trim()}\n');
      final repo = _BlockingPersistRepository();
      final fallback = {localChessPgnFingerprint(_existingPgn)};

      final first = appendPgnTextToLocalChessDatabaseFile(
        repository: repo,
        filePath: file.path,
        text: _secondPgn,
        fallbackFingerprints: fallback,
      );
      await repo.firstPersistStarted.future;
      final second = appendPgnTextToLocalChessDatabaseFile(
        repository: repo,
        filePath: file.path,
        text: _secondPgn,
        fallbackFingerprints: fallback,
      );
      repo.releaseFirstPersist.complete();

      expect(await Future.wait(<Future<int>>[first, second]), [1, 0]);
      final contents = await file.readAsString();
      expect(RegExp(r'\[Event "Second"\]').allMatches(contents), hasLength(1));
    });

    test(
      'ownership expiry before file replacement leaves the PGN unchanged',
      () async {
        final dir = await Directory.systemTemp.createTemp(
          'chessever-local-paste-stale-owner-',
        );
        addTearDown(() => dir.delete(recursive: true));
        final file = File('${dir.path}/local.pgn');
        final original = '${_existingPgn.trim()}\n';
        await file.writeAsString(original);
        final repo = _BlockingFingerprintRepository();
        var isCurrentOwner = true;

        final paste = appendPgnTextToLocalChessDatabaseFile(
          repository: repo,
          filePath: file.path,
          text: _secondPgn,
          isCurrentOwner: () => isCurrentOwner,
        );
        await repo.lookupStarted.future;
        isCurrentOwner = false;
        repo.releaseLookup.complete();

        expect(await paste, 0);
        expect(await file.readAsString(), original);
        expect(repo.persistCalls, 0);
      },
    );

    test('rolls back the file when cache persistence fails', () async {
      final dir = await Directory.systemTemp.createTemp(
        'chessever-local-paste-cache-failure-',
      );
      addTearDown(() => dir.delete(recursive: true));
      final file = File('${dir.path}/local.pgn');
      final original = '${_existingPgn.trim()}\n';
      await file.writeAsString(original);
      final repo = _FailingThenPersistRepository();

      await expectLater(
        appendPgnTextToLocalChessDatabaseFile(
          repository: repo,
          filePath: file.path,
          text: _secondPgn,
        ),
        throwsA(isA<StateError>()),
      );
      expect(await file.readAsString(), original);

      final retryCount = await appendPgnTextToLocalChessDatabaseFile(
        repository: repo,
        filePath: file.path,
        text: _secondPgn,
      );

      expect(retryCount, 1);
      expect(repo.persistCalls, 2);
      expect(
        RegExp(r'\[Event "Second"\]').allMatches(await file.readAsString()),
        hasLength(1),
      );
    });

    test(
      'reconciles the cache when an external edit prevents rollback',
      () async {
        final dir = await Directory.systemTemp.createTemp(
          'chessever-local-paste-rollback-conflict-',
        );
        addTearDown(() => dir.delete(recursive: true));
        final file = File('${dir.path}/local.pgn');
        await file.writeAsString('${_existingPgn.trim()}\n');
        final db = await localsql.Database.open('${dir.path}/local_chess.db');
        addTearDown(db.close);
        await db.execute('PRAGMA foreign_keys=ON');
        await createLocalChessCacheDatabaseSchema(db);
        final source = await scanLocalChessPaths(<String>[file.path]);
        final repo = _RollbackConflictRepository(
          file: file,
          database: () async => db,
        );
        await repo.persistFileNode(
          source.root.singlePlayableDatabaseInSubtree!,
          sourceLabel: source.label,
        );

        final count = await appendPgnTextToLocalChessDatabaseFile(
          repository: repo,
          filePath: file.path,
          text: _secondPgn,
        );

        expect(count, 1);
        final contents = await file.readAsString();
        expect(
          RegExp(r'\[Event "Second"\]').allMatches(contents),
          hasLength(1),
        );
        expect(RegExp(r'\[Event "Third"\]').allMatches(contents), hasLength(1));
        final restored = await repo.loadFreshFileNode(
          file.path,
          rootPath: dir.path,
        );
        expect(restored, isNotNull);
        expect(restored!.gameCount, 3);

        expect(
          await appendPgnTextToLocalChessDatabaseFile(
            repository: repo,
            filePath: file.path,
            text: _secondPgn,
          ),
          0,
        );
        expect(
          RegExp(r'\[Event "Second"\]').allMatches(await file.readAsString()),
          hasLength(1),
        );
      },
    );

    test(
      'reconciles an external edit during successful cache persistence',
      () async {
        final dir = await Directory.systemTemp.createTemp(
          'chessever-local-paste-successful-external-edit-',
        );
        addTearDown(() => dir.delete(recursive: true));
        final file = File('${dir.path}/local.pgn');
        await file.writeAsString('${_existingPgn.trim()}\n');
        final db = await localsql.Database.open('${dir.path}/local_chess.db');
        addTearDown(db.close);
        await db.execute('PRAGMA foreign_keys=ON');
        await createLocalChessCacheDatabaseSchema(db);
        final source = await scanLocalChessPaths(<String>[file.path]);
        final repo = _SuccessfulExternalEditRepository(
          file: file,
          database: () async => db,
        );
        await repo.persistFileNode(
          source.root.singlePlayableDatabaseInSubtree!,
          sourceLabel: source.label,
        );

        final count = await appendPgnTextToLocalChessDatabaseFile(
          repository: repo,
          filePath: file.path,
          text: _secondPgn,
        );

        expect(count, 1);
        final contents = await file.readAsString();
        expect(
          RegExp(r'\[Event "Second"\]').allMatches(contents),
          hasLength(1),
        );
        expect(RegExp(r'\[Event "Third"\]').allMatches(contents), hasLength(1));
        final restored = await repo.loadFreshFileNode(
          file.path,
          rootPath: dir.path,
        );
        expect(restored, isNotNull);
        expect(restored!.gameCount, 3);
        expect(
          restored.games.map((game) => game.game.metadata['Event']),
          containsAll(<String>['Existing', 'Second', 'Third']),
        );
      },
    );

  });
  group('removeLocalPgnGamesFromFile', () {
    test('rewrites a PGN database without the selected game indexes', () async {
      final dir = await Directory.systemTemp.createTemp(
        'chessever-local-delete-',
      );
      addTearDown(() => dir.delete(recursive: true));
      final file = File('${dir.path}/local.pgn');
      const first = '''
[Event "Keep one"]
[White "A"]
[Black "B"]
[Result "1-0"]

1. e4 e5 1-0
''';
      const second = '''
[Event "Delete me"]
[White "C"]
[Black "D"]
[Result "0-1"]

1. d4 Nf6 0-1
''';
      const third = '''
[Event "Keep two"]
[White "E"]
[Black "F"]
[Result "1/2-1/2"]

1. c4 c5 1/2-1/2
''';
      await file.writeAsString(
        '${first.trim()}\n\n${second.trim()}\n\n${third.trim()}\n',
      );

      final removed = await removeLocalPgnGamesFromFile(
        filePath: file.path,
        indexesInFile: {1},
        expectedRecordRevisions: {1: localPgnRecordRevision(second)},
      );

      expect(removed, 1);
      final contents = await file.readAsString();
      expect(contents, contains('[Event "Keep one"]'));
      expect(contents, isNot(contains('[Event "Delete me"]')));
      expect(contents, contains('[Event "Keep two"]'));
    });

    test(
      'replaces cached game in file, metadata rows, and resqlite tree',
      () async {
        final dir = await Directory.systemTemp.createTemp(
          'chessever-local-replace-db-',
        );
        addTearDown(() => dir.delete(recursive: true));
        final file = File('${dir.path}/local.pgn');
        await file.writeAsString(
          '${_existingPgn.trim()}\n\n${_secondPgn.trim()}\n',
        );
        final db = await localsql.Database.open('${dir.path}/local_chess.db');
        addTearDown(db.close);
        await db.execute('PRAGMA foreign_keys=ON');
        await createLocalChessCacheDatabaseSchema(db);
        final source = await scanLocalChessPaths(<String>[file.path]);
        final fileNode = source.root.singlePlayableDatabaseInSubtree!;
        final repo = LocalChessDatabaseRepository(database: () async => db);
        await repo.persistFileNode(fileNode, sourceLabel: source.label);

        final replaced = await repo.replaceLocalPgnGame(
          databasePath: file.path,
          indexInFile: 1,
          rawPgn: _replacementPgn,
          expectedRecordRevision: localPgnRecordRevision(_secondPgn),
        );

        expect(replaced, isTrue);
        final contents = await file.readAsString();
        expect(contents, contains('[Event "Replacement"]'));
        expect(contents, contains('1. Nf3 Nf6'));
        expect(contents, isNot(contains('[Event "Second"]')));
        expect(contents, isNot(contains('1. d4 Nf6')));
        final eventRows = await db.select('''
        SELECT headers_json, index_in_file, file_game_count
        FROM local_chess_games
        ORDER BY index_in_file ASC
        ''');
        expect(eventRows, hasLength(2));
        expect(eventRows.last['headers_json'], contains('Replacement'));
        expect(eventRows.last['index_in_file'], 1);
        expect(eventRows.last['file_game_count'], 2);
        final restored = await repo.loadFreshFileNode(
          file.path,
          rootPath: dir.path,
        );
        expect(restored, isNotNull);
        expect(restored!.gameCount, 2);
        expect(restored.games.last.game.metadata['Event'], 'Replacement');
        final moves = await repo.localMoveAggregatesForFen(
          databasePath: file.path,
          fen: Chess.initial.fen,
        );
        expect(moves.map((move) => move.uci), containsAll(['e2e4', 'g1f3']));
        expect(moves.map((move) => move.uci), isNot(contains('d2d4')));
      },
    );

    test(
      'rejects cached replacement when the indexed game identity changed',
      () async {
        final dir = await Directory.systemTemp.createTemp(
          'chessever-local-replace-stale-',
        );
        addTearDown(() => dir.delete(recursive: true));
        final file = File('${dir.path}/local.pgn');
        await file.writeAsString(
          '${_existingPgn.trim()}\n\n${_secondPgn.trim()}\n',
        );
        final db = await localsql.Database.open('${dir.path}/local_chess.db');
        addTearDown(db.close);
        await db.execute('PRAGMA foreign_keys=ON');
        await createLocalChessCacheDatabaseSchema(db);
        final initialSource = await scanLocalChessPaths(<String>[file.path]);
        final initialNode = initialSource.root.singlePlayableDatabaseInSubtree!;
        final expectedFingerprint = initialNode.games.last.pgnFingerprint;
        final repo = LocalChessDatabaseRepository(database: () async => db);
        await repo.persistFileNode(
          initialNode,
          sourceLabel: initialSource.label,
        );

        await file.writeAsString(
          '${_secondPgn.trim()}\n\n${_existingPgn.trim()}\n',
          flush: true,
        );
        final reorderedSource = await scanLocalChessPaths(<String>[file.path]);
        await repo.persistFileNode(
          reorderedSource.root.singlePlayableDatabaseInSubtree!,
          sourceLabel: reorderedSource.label,
        );
        final before = await file.readAsString();

        final replaced = await repo.replaceLocalPgnGame(
          databasePath: file.path,
          indexInFile: 1,
          expectedFileGameCount: 2,
          expectedPgnFingerprint: expectedFingerprint,
          rawPgn: _replacementPgn,
          expectedRecordRevision: localPgnRecordRevision(_secondPgn),
        );

        expect(replaced, isFalse);
        expect(await file.readAsString(), before);
      },
    );
  });
}

const _existingPgn = '''
[Event "Existing"]
[White "A"]
[Black "B"]
[Result "1-0"]

1. e4 e5 1-0
''';

const _secondPgn = '''
[Event "Second"]
[White "C"]
[Black "D"]
[Result "0-1"]

1. d4 Nf6 0-1
''';

const _secondPgnWithExtraWhitespace = '''
[Event "Second"]
[White "C"]
[Black "D"]
[Result "0-1"]

1.   d4     Nf6      0-1
''';

const _thirdPgn = '''
[Event "Third"]
[White "E"]
[Black "F"]
[Result "1/2-1/2"]

1. c4 c5 1/2-1/2
''';

const _replacementPgn = '''
[Event "Replacement"]
[White "C"]
[Black "D"]
[Result "1-0"]

1. Nf3 Nf6 1-0
''';

class _BlockingPersistRepository extends LocalChessDatabaseRepository {
  _BlockingPersistRepository() : super(database: _unusedDatabase);

  final firstPersistStarted = Completer<void>();
  final releaseFirstPersist = Completer<void>();
  final persistedFingerprints = <String>{};
  var persistCalls = 0;

  @override
  Future<Set<String>?> localDatabaseMatchingPgnFingerprints({
    required String databasePath,
    required Iterable<String> fingerprints,
    bool preferDirectDatabase = false,
  }) async => persistedFingerprints.intersection(fingerprints.toSet());

  @override
  Future<bool> persistAppendedPgnGames({
    required String databasePath,
    required List<LocalChessAppendedPgn> appendedPgns,
    required String expectedPreviousFileText,
    required String expectedFileText,
  }) async {
    persistCalls++;
    if (persistCalls == 1) {
      firstPersistStarted.complete();
      await releaseFirstPersist.future;
    }
    persistedFingerprints.addAll(
      appendedPgns.map((entry) => localChessPgnFingerprint(entry.rawPgn)),
    );
    return true;
  }
}

class _BlockingFingerprintRepository extends LocalChessDatabaseRepository {
  _BlockingFingerprintRepository() : super(database: _unusedDatabase);

  final lookupStarted = Completer<void>();
  final releaseLookup = Completer<void>();
  var persistCalls = 0;

  @override
  Future<Set<String>?> localDatabaseMatchingPgnFingerprints({
    required String databasePath,
    required Iterable<String> fingerprints,
    bool preferDirectDatabase = false,
  }) async {
    lookupStarted.complete();
    await releaseLookup.future;
    return <String>{};
  }

  @override
  Future<bool> persistAppendedPgnGames({
    required String databasePath,
    required List<LocalChessAppendedPgn> appendedPgns,
    required String expectedPreviousFileText,
    required String expectedFileText,
  }) async {
    persistCalls++;
    return true;
  }
}

class _FailingThenPersistRepository extends LocalChessDatabaseRepository {
  _FailingThenPersistRepository() : super(database: _unusedDatabase);

  var persistCalls = 0;

  @override
  Future<Set<String>?> localDatabaseMatchingPgnFingerprints({
    required String databasePath,
    required Iterable<String> fingerprints,
    bool preferDirectDatabase = false,
  }) async => <String>{};

  @override
  Future<bool> persistAppendedPgnGames({
    required String databasePath,
    required List<LocalChessAppendedPgn> appendedPgns,
    required String expectedPreviousFileText,
    required String expectedFileText,
  }) async {
    persistCalls++;
    if (persistCalls == 1) {
      throw StateError('simulated cache persistence failure');
    }
    return true;
  }
}

class _RollbackConflictRepository extends LocalChessDatabaseRepository {
  _RollbackConflictRepository({required this.file, required super.database});

  final File file;
  var persistCalls = 0;

  @override
  Future<bool> persistAppendedPgnGames({
    required String databasePath,
    required List<LocalChessAppendedPgn> appendedPgns,
    required String expectedPreviousFileText,
    required String expectedFileText,
  }) async {
    persistCalls++;
    if (persistCalls == 1) {
      final current = await file.readAsString();
      await file.writeAsString(
        '${current.trim()}\n\n${_thirdPgn.trim()}\n',
        flush: true,
      );
      throw StateError('simulated cache persistence failure');
    }
    return super.persistAppendedPgnGames(
      databasePath: databasePath,
      appendedPgns: appendedPgns,
      expectedPreviousFileText: expectedPreviousFileText,
      expectedFileText: expectedFileText,
    );
  }
}

class _SuccessfulExternalEditRepository extends LocalChessDatabaseRepository {
  _SuccessfulExternalEditRepository({
    required this.file,
    required super.database,
  });

  final File file;
  var persistCalls = 0;

  @override
  Future<bool> persistAppendedPgnGames({
    required String databasePath,
    required List<LocalChessAppendedPgn> appendedPgns,
    required String expectedPreviousFileText,
    required String expectedFileText,
  }) async {
    persistCalls++;
    if (persistCalls == 1) {
      final current = await file.readAsString();
      await file.writeAsString(
        '${current.trim()}\n\n${_thirdPgn.trim()}\n',
        flush: true,
      );
    }
    return super.persistAppendedPgnGames(
      databasePath: databasePath,
      appendedPgns: appendedPgns,
      expectedPreviousFileText: expectedPreviousFileText,
      expectedFileText: expectedFileText,
    );
  }
}

Future<localsql.Database> _unusedDatabase() async {
  throw StateError('test repository does not open a database');
}
