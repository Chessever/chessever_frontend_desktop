import 'dart:io';
import 'dart:async';
import 'package:chessever/desktop/services/local_chess_game_filter.dart';
import 'package:chessever/desktop/services/local_raw_pgn_catalog.dart';
import 'package:chessever/desktop/services/operation_cancellation.dart';
import 'package:chessever/widgets/game_filter/game_filter_model.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:chessever/desktop/services/local_chess_database_repository.dart';
import 'package:chessever/desktop/services/local_chess_file_scanner.dart';
import 'package:chessever/desktop/state/local_board_games.dart';
import 'package:chessever/screens/chessboard/analysis/chess_game.dart';

class _NoDiskGame extends LocalChessGame {
  _NoDiskGame(int index)
    : super(
        id: 'local-$index',
        game: ChessGame.fromPgn(
          'local-$index',
          '[White "White $index"]\n[Black "Black $index"]\n\n1. e4 e5 *',
        ),
        rawPgn: '',
        sourcePath: 'never-read.pgn',
        sourceRelativePath: 'never-read.pgn',
        fileName: 'never-read.pgn',
        indexInFile: index,
        fileGameCount: 80386,
        hasMoves: true,
        pgnFingerprint: 'fingerprint-$index',
      );
  @override
  String get rawPgn => throw StateError('Paging must not hydrate PGN');
}

class _QueryRepository extends LocalChessDatabaseRepository {
  _QueryRepository()
    : super(database: () => throw StateError('No real storage'));
  int calls = 0;
  String? search;
  LocalChessGameFilter? filter;
  LocalChessGameSortDirection? sortDirection;
  String? playerFideId;
  @override
  Future<LocalChessGameQueryPage?> localDatabaseGamesPage({
    required String databasePath,
    String search = '',
    LocalChessGameSortField sortBy = LocalChessGameSortField.originalOrder,
    LocalChessGameSortDirection sortDirection = LocalChessGameSortDirection.asc,
    LocalChessGameFilter? filter,
    String? playerFideId,
    List<String> playerAliases = const [],
    required int pageNumber,
    required int pageSize,
  }) async {
    calls++;
    this.search = search;
    this.filter = filter;
    this.sortDirection = sortDirection;
    this.playerFideId = playerFideId;
    return LocalChessGameQueryPage(
      games: List.generate(
        (301 - pageNumber * pageSize).clamp(0, pageSize),
        (i) => _NoDiskGame(pageNumber * pageSize + i),
      ),
      totalCount: 301,
      pageNumber: pageNumber,
      pageSize: pageSize,
    );
  }
}

void main() {
  setUp(debugCloseLocalRawPgnCatalogs);
  tearDown(debugCloseLocalRawPgnCatalogs);

  test(
    'raw PGN catalog source keeps full headers in worker and pages after reopen',
    () async {
      final dir = await Directory.systemTemp.createTemp('raw-pgn-catalog-');
      try {
        final file = File('${dir.path}/catalog.pgn');
        await file.writeAsString(
          [
            _catalogPgn('Zurich', 'Carlsen', 'Nakamura', '1-0', '2024.01.01'),
            _catalogPgn('London', 'Aronian', 'Caruana', '0-1', '2023.02.02'),
            _catalogPgn(
              'Wijk',
              'Gukesh',
              'Praggnanandhaa',
              '1/2-1/2',
              '2025.03.03',
            ),
            _catalogPgn('Oslo', 'Nakamura', 'So', '*', '2022.04.04'),
            _catalogPgn('Paris', 'Ju', 'Hou', '1-0', '2021.05.05'),
          ].join('\n\n'),
        );

        final handle = await openLocalRawPgnCatalog(file.path);
        expect(handle.descriptor.totalGames, 5);
        final database = selectedLocalChessDatabaseFile(handle.source.root)!;
        expect(database.gameCount, 5);
        expect(database.games, isEmpty);
        expect(database.rawPgnCatalog, isNotNull);

        final page = await localRawPgnCatalogPage(
          LocalRawPgnCatalogPageQuery(
            descriptor: handle.descriptor,
            search: 'naka',
            sortBy: LocalChessGameSortField.date,
            sortDirection: LocalChessGameSortDirection.desc,
            pageNumber: 0,
            pageSize: 100,
          ),
        );
        expect(page, isNotNull);
        expect(page!.totalCount, 2);
        expect(page.games.map((game) => game.indexInFile), [0, 3]);
        expect(page.games.every((game) => !game.hasInlineRawPgn), isTrue);

        final source = LocalBoardGamesSource.query(
          path: file.path,
          totalCount: 2,
          rawPgnCatalog: handle.descriptor,
          search: 'naka',
          sortBy: LocalChessGameSortField.date,
          sortDirection: LocalChessGameSortDirection.desc,
          filter: LocalChessGameFilter(),
        );
        final restored = LocalBoardGamesSource.fromJson(source.toJson());
        handle.release();

        final boardPage = await restored.page(
          LocalChessDatabaseRepository(
            database:
                () => throw StateError('Raw PGN board paging must not import'),
          ),
          0,
        );
        expect(boardPage.map((game) => game.localPgnSource!.sourceIndex), [
          0,
          3,
        ]);
        expect(boardPage.every((game) => game.pgn == null), isTrue);
      } finally {
        await dir.delete(recursive: true);
      }
    },
  );

  test(
    'raw PGN catalog open cancellation is per waiter and retryable',
    () async {
      final dir = await Directory.systemTemp.createTemp('raw-pgn-cancel-');
      try {
        final file = File('${dir.path}/catalog.pgn');
        await file.writeAsString(
          [
            _catalogPgn('A', 'One', 'Two', '1-0', '2024.01.01'),
            _catalogPgn('B', 'Three', 'Four', '0-1', '2024.01.02'),
          ].join('\n\n'),
        );

        final first = OperationCancellationToken();
        final second = OperationCancellationToken();
        final canceledOpen = openLocalRawPgnCatalog(
          file.path,
          cancellationToken: first,
          debugWorkerStartDelay: const Duration(milliseconds: 80),
        );
        final survivingOpen = openLocalRawPgnCatalog(
          file.path,
          cancellationToken: second,
          debugWorkerStartDelay: const Duration(milliseconds: 80),
        );
        first.cancel();
        await expectLater(
          canceledOpen,
          throwsA(isA<OperationCanceledException>()),
        );
        final surviving = await survivingOpen;
        expect(surviving.descriptor.totalGames, 2);
        surviving.release();

        final only = OperationCancellationToken();
        final doomed = openLocalRawPgnCatalog(
          file.path,
          cancellationToken: only,
          debugWorkerStartDelay: const Duration(milliseconds: 120),
        );
        only.cancel();
        await expectLater(doomed, throwsA(isA<OperationCanceledException>()));

        final retried = await openLocalRawPgnCatalog(file.path);
        expect(retried.descriptor.totalGames, 2);
        retried.release();
      } finally {
        await dir.delete(recursive: true);
      }
    },
  );

  test(
    'raw PGN catalog releases retained session when canceled during validation',
    () async {
      final dir = await Directory.systemTemp.createTemp(
        'raw-pgn-validate-cancel-',
      );
      try {
        final file = File('${dir.path}/catalog.pgn');
        await file.writeAsString(
          [
            _catalogPgn('A', 'One', 'Two', '1-0', '2024.01.01'),
            _catalogPgn('B', 'Three', 'Four', '0-1', '2024.01.02'),
          ].join('\n\n'),
        );

        final first = await openLocalRawPgnCatalog(
          file.path,
          debugValidationDelay: const Duration(milliseconds: 80),
        );
        first.release();
        expect(debugLocalRawPgnCatalogState(file.path)['refCount'], 0);

        final token = OperationCancellationToken();
        final canceled = openLocalRawPgnCatalog(
          file.path,
          cancellationToken: token,
        );
        await Future<void>.delayed(const Duration(milliseconds: 10));
        token.cancel();

        await expectLater(canceled, throwsA(isA<OperationCanceledException>()));
        expect(debugLocalRawPgnCatalogState(file.path)['refCount'], 0);
        expect(debugLocalRawPgnCatalogState(file.path)['isIdle'], isTrue);
      } finally {
        await dir.delete(recursive: true);
      }
    },
  );

  test(
    'raw PGN catalog idle LRU, TTL and source-byte budget close sessions',
    () async {
      final dir = await Directory.systemTemp.createTemp('raw-pgn-evict-');
      try {
        final files = <File>[];
        for (var i = 0; i < 3; i++) {
          final file = File('${dir.path}/catalog-$i.pgn');
          await file.writeAsString(
            _catalogPgn('E$i', 'W$i', 'B$i', '*', '2024.01.0${i + 1}'),
          );
          files.add(file);
        }

        for (final file in files) {
          final handle = await openLocalRawPgnCatalog(
            file.path,
            inactivityTimeout: const Duration(minutes: 5),
          );
          handle.release();
        }
        expect(debugLocalRawPgnCatalogState(files[0].path)['sessionCount'], 2);
        expect(
          debugLocalRawPgnCatalogState(files[0].path)['hasSession'],
          isFalse,
        );
        expect(
          debugLocalRawPgnCatalogState(files[2].path)['hasSession'],
          isTrue,
        );

        debugCloseLocalRawPgnCatalogs();
        final ttl = await openLocalRawPgnCatalog(
          files[0].path,
          inactivityTimeout: const Duration(milliseconds: 20),
        );
        ttl.release();
        await Future<void>.delayed(const Duration(milliseconds: 80));
        expect(debugLocalRawPgnCatalogState(files[0].path)['sessionCount'], 0);

        debugConfigureLocalRawPgnCatalogLimits(maxIdleSourceBytes: 1);
        final budget = await openLocalRawPgnCatalog(
          files[1].path,
          inactivityTimeout: const Duration(minutes: 5),
        );
        budget.release();
        expect(debugLocalRawPgnCatalogState(files[1].path)['sessionCount'], 0);
      } finally {
        debugConfigureLocalRawPgnCatalogLimits();
        await dir.delete(recursive: true);
      }
    },
  );

  test('raw PGN catalog pages cap size and reject stale descriptors', () async {
    final dir = await Directory.systemTemp.createTemp('raw-pgn-stale-');
    try {
      final file = File('${dir.path}/catalog.pgn');
      await file.writeAsString(
        List.generate(
          6,
          (i) => _catalogPgn('E$i', 'W$i', 'B$i', '*', '2024.01.0${i + 1}'),
        ).join('\n\n'),
      );
      final handle = await openLocalRawPgnCatalog(file.path);
      final capped = await localRawPgnCatalogPage(
        LocalRawPgnCatalogPageQuery(
          descriptor: handle.descriptor,
          pageNumber: 0,
          pageSize: 500,
        ),
      );
      expect(capped, isNotNull);
      expect(capped!.pageSize, 200);
      expect(capped.games.length, 6);

      await Future<void>.delayed(const Duration(milliseconds: 5));
      await file.writeAsString(
        '${await file.readAsString()}\n\n${_catalogPgn('New', 'A', 'B', '*', '2024.01.09')}',
      );
      final stale = await localRawPgnCatalogPage(
        LocalRawPgnCatalogPageQuery(
          descriptor: handle.descriptor,
          pageNumber: 0,
          pageSize: 100,
        ),
      );
      expect(stale, isNull);
      handle.release();
    } finally {
      await dir.delete(recursive: true);
    }
  });

  test(
    'raw PGN catalog refuses old Board descriptor after same-size unsampled mutation',
    () async {
      final dir = await Directory.systemTemp.createTemp(
        'raw-pgn-strong-stale-',
      );
      try {
        final file = File('${dir.path}/catalog.pgn');
        await file.writeAsString(_largeCatalogPgn());
        final handle = await openLocalRawPgnCatalog(file.path);
        final descriptor = handle.descriptor;
        final source = LocalBoardGamesSource.query(
          path: file.path,
          totalCount: descriptor.totalGames,
          rawPgnCatalog: descriptor,
          search: '',
          sortBy: LocalChessGameSortField.originalOrder,
          sortDirection: LocalChessGameSortDirection.asc,
          filter: LocalChessGameFilter(),
        );
        handle.release();

        final originalStat = await file.stat();
        final bytes = await file.readAsBytes();
        bytes[100 * 1024] = 'b'.codeUnitAt(0);
        await file.writeAsBytes(bytes, flush: true);
        await file.setLastModified(originalStat.modified);
        expect((await file.stat()).size, originalStat.size);

        final direct = await localRawPgnCatalogPage(
          LocalRawPgnCatalogPageQuery(
            descriptor: descriptor,
            pageNumber: 0,
            pageSize: 100,
          ),
        );
        expect(direct, isNull);

        await expectLater(
          source.page(
            LocalChessDatabaseRepository(
              database:
                  () =>
                      throw StateError('Raw PGN board paging must not import'),
            ),
            0,
          ),
          throwsA(isA<StateError>()),
        );

        final replacement = await openLocalRawPgnCatalog(file.path);
        expect(replacement.descriptor.sessionId, isNot(descriptor.sessionId));
        replacement.release();
      } finally {
        await dir.delete(recursive: true);
      }
    },
  );

  test(
    'indexed source keeps query scope and single-flight bounded pages',
    () async {
      final repository = _QueryRepository();
      final filter = LocalChessGameFilter(
        opponentName: 'Opponent',
        base: GameFilter(result: GameResultFilter.draw),
      );
      final source = LocalBoardGamesSource.query(
        path: 'query.pgn',
        totalCount: 301,
        search: 'needle',
        sortBy: LocalChessGameSortField.date,
        sortDirection: LocalChessGameSortDirection.desc,
        filter: filter,
        playerFideId: '123',
        playerAliases: ['Player'],
      );
      final restored = LocalBoardGamesSource.fromJson(source.toJson());
      expect(restored.filter, filter);
      final pages = await Future.wait([
        restored.page(repository, 2),
        restored.page(repository, 2),
      ]);
      expect(repository.calls, 1);
      expect(pages.first.length, 100);
      expect(repository.search, 'needle');
      expect(repository.filter, filter);
      expect(repository.sortDirection, LocalChessGameSortDirection.desc);
      expect(repository.playerFideId, '123');
      expect(restored.rankOf('local-299'), 299);
    },
  );

  test(
    'catalog pages preserve physical identity and filtered reverse order without PGN reads',
    () async {
      final games =
          List.generate(301, (i) => _NoDiskGame(i * 2)).reversed.toList();
      final source = LocalBoardGamesSource.catalog(games);
      final repository = LocalChessDatabaseRepository(
        database: () => throw StateError('Catalog must not use cache'),
      );
      source.rememberSelection(games[150].id, 150);
      expect(source.totalCount, 301);
      for (final number in [0, 1, 3, 2, 0]) {
        final page = await source.page(repository, number);
        expect(page.length, number == 3 ? 1 : 100);
        expect(page.first.id, games[number * 100].id);
        expect(page.every((row) => row.pgn == null), isTrue);
        expect(
          page.first.localPgnSource!.sourceIndex,
          games[number * 100].indexInFile,
        );
        expect(page.first.localPgnSource!.sourceFileGameCount, 80386);
      }
      expect(source.rankOf(games[150].id), 150);
      final restored = LocalBoardGamesSource.fromJson(source.toJson());
      expect(restored.totalCount, 301);
      expect(restored.physicalOrder, games.map((g) => g.indexInFile));
      expect(restored.rankOf(games[150].id), 150);
    },
  );
}

String _catalogPgn(
  String event,
  String white,
  String black,
  String result,
  String date,
) {
  return '''
[Event "$event"]
[Site "?"]
[Date "$date"]
[Round "?"]
[White "$white"]
[Black "$black"]
[Result "$result"]

1. e4 e5 $result
'''.trim();
}

String _largeCatalogPgn() {
  final padding = 'a' * (420 * 1024);
  return '''
[Event "Large"]
[Site "?"]
[Date "2024.01.01"]
[Round "?"]
[White "Alpha"]
[Black "Beta"]
[Result "*"]

1. e4 {$padding} e5 *

${_catalogPgn('Second', 'Gamma', 'Delta', '*', '2024.01.02')}
'''.trim();
}
