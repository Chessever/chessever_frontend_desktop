import 'dart:async';
import 'package:flutter/rendering.dart';
import 'package:chessever/repository/sqlite/app_database.dart';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:forui/forui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'support/desktop_premium_test_overrides.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/services/local_chess_database_repository.dart';
import 'package:chessever/desktop/services/local_chess_file_scanner.dart';
import 'package:chessever/desktop/services/local_chess_game_filter.dart';
import 'package:chessever/desktop/services/local_opening_tree_builder.dart';
import 'package:chessever/desktop/services/player_opening_tree_builder.dart';
import 'package:chessever/desktop/state/active_board_game.dart';
import 'package:chessever/desktop/state/desktop_tabs.dart';
import 'package:chessever/desktop/state/local_chess_library.dart';
import 'package:chessever/desktop/widgets/library/local_chess_files_view.dart';
import 'package:chessever/desktop/widgets/library/local_tree_action_button.dart';
import 'package:chessever/screens/chessboard/analysis/chess_game.dart';
import 'package:chessever/desktop/widgets/desktop_spinner.dart';

void main() {
  testWidgets('pending cache preview cannot become a truncated Board source', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final game = _localGame(
      id: 'preview',
      white: 'Preview',
      black: 'Opponent',
      sourcePath: '/tmp/view.pgn',
    );
    final source = _sourceWithGame(game, gameCount: 301);
    final pending = Completer<LocalChessGameQueryPage>();
    final repository = _FakeLocalChessDatabaseRepository(
      pageForQuery: (_) => pending.future,
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(_GridPreferences()),
          ...desktopPremiumTestOverrides,
          localChessDatabaseRepositoryProvider.overrideWithValue(repository),
        ],
        child: FTheme(
          data: FThemes.zinc.dark,
          child: FToaster(
            child: MaterialApp(
              home: Scaffold(
                body: LocalChessFilesView(
                  selectedPath: source.root.files.single.path,
                  onSelectPath: (_) {},
                  stateOverride: LocalChessLibraryState(
                    source: source,
                    selectedPath: source.root.files.single.path,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    final row = find.byKey(const ValueKey('local-game-table-preview'));
    await tester.tap(row);
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(row);
    await tester.pump(const Duration(milliseconds: 250));
    final c = ProviderScope.containerOf(
      tester.element(find.byType(LocalChessFilesView)),
    );
    expect(c.read(boardTabGameArgsByTabIdProvider), isEmpty);
    expect(
      find.text(
        'The full database list is still loading. Please try again shortly.',
      ),
      findsOneWidget,
    );
    // Opening a local game starts a 15s debug frame timing window.
    await tester.pump(const Duration(seconds: 16));
    await tester.pumpWidget(const SizedBox.shrink());
  });

  test('header-only player games preserve Overview filters without SQLite', () {
    final game = _localGame(
      id: 'direct-filter',
      white: 'Hikaru',
      black: 'Opponent',
      sourcePath: '/tmp/direct.pgn',
      metadataOverrides: const <String, String>{
        'WhiteFideId': '2016192',
        'Result': '1-0',
        'Site': 'https://chess.com/game/1',
        'TimeControl': '180+2',
        'ECO': 'B90',
      },
    );
    const fideId = '2016192';
    const aliases = <String>['Hikaru Nakamura', 'Hikaru'];

    expect(
      localChessGameMatchesFilter(
        game,
        localChessGameFilterFromOverview(
          const PlayerOverviewFilterRequest(
            facet: PlayerOverviewFilterFacet.wins,
          ),
        ),
        playerFideId: fideId,
        playerAliases: aliases,
      ),
      isTrue,
    );
    expect(
      localChessGameMatchesFilter(
        game,
        localChessGameFilterFromOverview(
          const PlayerOverviewFilterRequest(
            facet: PlayerOverviewFilterFacet.asBlack,
          ),
        ),
        playerFideId: fideId,
        playerAliases: aliases,
      ),
      isFalse,
    );
    expect(
      localChessGameMatchesFilter(
        game,
        localChessGameFilterFromOverview(
          const PlayerOverviewFilterRequest(
            facet: PlayerOverviewFilterFacet.timeControl,
            timeControlCategory: 'blitz',
          ),
        ),
        playerFideId: fideId,
        playerAliases: aliases,
      ),
      isTrue,
    );
  });

  testWidgets('selected local database renders repository-backed game rows', (
    tester,
  ) async {
    final fallbackGame = _localGame(
      id: 'fallback',
      white: 'Hou, Yifan',
      black: 'Gukesh, D',
      sourcePath: '/tmp/view.pgn',
    );
    final databaseGame = _localGame(
      id: 'database',
      white: 'Database Only',
      black: 'Gukesh, D',
      sourcePath: '/tmp/view.pgn',
    );
    final source = _sourceWithGame(fallbackGame, gameCount: 42);
    final repository = _FakeLocalChessDatabaseRepository(
      page: LocalChessGameQueryPage(
        games: <LocalChessGame>[databaseGame],
        totalCount: 1,
        pageNumber: 0,
        pageSize: 1,
      ),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(_GridPreferences()),
          localChessDatabaseRepositoryProvider.overrideWithValue(repository),
          localChessLibraryProvider.overrideWith(
            (ref) => LocalChessLibraryNotifier(),
          ),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 1100,
              height: 700,
              child: LocalChessFilesView(
                selectedPath: source.root.path,
                onSelectPath: (_) {},
                showLatestGamesFirst: true,
                stateOverride: LocalChessLibraryState(
                  source: source,
                  selectedPath: source.root.path,
                ),
                onRefreshOverride: () async {},
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(repository.queries, hasLength(1));
    expect(repository.queries.single.search, isEmpty);
    expect(repository.queries.single.sortBy, LocalChessGameSortField.date);
    expect(
      repository.queries.single.sortDirection,
      LocalChessGameSortDirection.desc,
    );
    expect(repository.queries.single.pageSize, 200);
    expect(find.byIcon(Icons.unfold_more_rounded), findsNothing);
    expect(find.byIcon(Icons.arrow_upward_rounded), findsNothing);
    expect(find.byIcon(Icons.arrow_downward_rounded), findsNothing);
    expect(
      find.byKey(const ValueKey<String>('local-column-resizer-date')),
      findsOneWidget,
    );
    expect(find.text('ANNOTATOR'), findsOneWidget);
    // Every formerly flexible column must keep the header and rows aligned.
    for (final name in ['white', 'black', 'event', 'opening']) {
      final handle = find.byKey(ValueKey('local-column-resizer-$name'));
      await tester.ensureVisible(handle);
      await tester.drag(handle, const Offset(75, 0));
      await tester.pump();
      final tables = find.byType(Table);
      final header = tester.getRect(tables.first);
      final row = tester.getRect(tables.at(1));
      expect(header.left, closeTo(row.left, 0.1));
      expect(header.width, closeTo(row.width, 0.1));
    }

    // Local PGN player labels retain their source spelling.
    expect(find.text('Database Only'), findsOneWidget);
    expect(find.text('Hou, Yifan'), findsNothing);

    await tester.ensureVisible(find.text('WHITE'));
    await tester.tap(find.text('WHITE'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(repository.queries.last.sortBy, LocalChessGameSortField.white);
    expect(
      repository.queries.last.sortDirection,
      LocalChessGameSortDirection.asc,
    );

    await tester.ensureVisible(find.text('DATE'));
    await tester.tap(find.text('DATE'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(repository.queries.last.sortBy, LocalChessGameSortField.date);
    expect(
      repository.queries.last.sortDirection,
      LocalChessGameSortDirection.desc,
    );

    await tester.enterText(find.byType(TextField), 'database only');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(repository.queries.last.search, 'database only');
    expect(find.text('Database Only'), findsOneWidget);
    expect(find.text('1 / 42 entries'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 250));
  });

  testWidgets('opening a local PGN row carries title flag and FIDE metadata', (
    tester,
  ) async {
    final index = _usableTreeIndex();
    final source = _sourceWithGame(
      _localGame(
        id: 'metadata-game',
        white: 'Metadata White',
        black: 'Metadata Black',
        sourcePath: '/tmp/view.pgn',
        metadataOverrides: const <String, String>{
          'WhiteCountry': 'NOR',
          'BlackTeamCountry': 'USA',
          'WhiteTitle': 'GM',
          'BlackTitle': 'IM',
          'WhiteFideId': '1503014',
          'BlackFideId': '2016192',
          'CustomHeader': 'Preserved',
        },
      ),
      gameCount: 1,
      openingTreeIndex: index,
    );
    final repository = _FakeLocalChessDatabaseRepository(
      page: LocalChessGameQueryPage(
        games: source.root.files.single.games,
        totalCount: 1,
        pageNumber: 0,
        pageSize: 200,
      ),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(_GridPreferences()),
          localChessDatabaseRepositoryProvider.overrideWithValue(repository),
          localChessLibraryProvider.overrideWith(
            (ref) => LocalChessLibraryNotifier(),
          ),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 1100,
              height: 700,
              child: LocalChessFilesView(
                selectedPath: source.root.path,
                onSelectPath: (_) {},
                stateOverride: LocalChessLibraryState(
                  source: source,
                  selectedPath: source.root.path,
                ),
                onRefreshOverride: () async {},
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    final rowFinder = find.text('Metadata White');
    expect(rowFinder, findsOneWidget);
    await tester.tap(rowFinder);
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(rowFinder);
    await tester.pump(const Duration(milliseconds: 250));

    final container = ProviderScope.containerOf(
      tester.element(find.byType(LocalChessFilesView)),
      listen: false,
    );
    final tabs = container.read(desktopTabsProvider);
    final activeId = tabs.activeId!;
    expect(tabs.active!.kind, TabKind.board);
    final args = container.read(boardTabGameArgsByTabIdProvider)[activeId]!;
    expect(args.whiteFederation, 'NOR');
    expect(args.blackFederation, 'USA');
    expect(args.whiteTitle, 'GM');
    expect(args.blackTitle, 'IM');
    expect(args.whiteFideId, 1503014);
    expect(args.blackFideId, 2016192);
    expect(args.databaseGames.single.whiteFederation, 'NOR');
    expect(args.databaseGames.single.blackFederation, 'USA');
    expect(args.pgn, contains('[CustomHeader "Preserved"]'));
    expect(args.localOpeningTreeIndex, isNot(same(index)));
    expect(args.localOpeningTreeIndex!.treeId, index.treeId);
    expect(args.localOpeningTreeIndex!.nodesById, isEmpty);
    expect(args.localOpeningTreeIndex!.gameRowsById, isEmpty);
    // Finish the debug frame timing window before teardown.
    await tester.pump(const Duration(seconds: 16));
  });

  testWidgets('tree cache check cannot accidentally start a rebuild', (
    tester,
  ) async {
    var built = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: LocalTreeActionButton(
            checkingCache: true,
            onBuild: () => built = true,
          ),
        ),
      ),
    );

    expect(find.text('Tree'), findsOneWidget);
    expect(find.byType(DesktopSpinner), findsOneWidget);
    await tester.tap(find.byType(LocalTreeActionButton));
    await tester.pump(const Duration(seconds: 1));
    expect(built, isFalse);
  });
}

class _FakeLocalChessDatabaseRepository extends LocalChessDatabaseRepository {
  _FakeLocalChessDatabaseRepository({this.page, this.pageForQuery})
    : super(database: () async => throw UnsupportedError('unused'));

  final LocalChessGameQueryPage? page;
  final FutureOr<LocalChessGameQueryPage> Function(_QueryCall query)?
  pageForQuery;
  final List<_QueryCall> queries = <_QueryCall>[];

  @override
  Future<LocalChessGameQueryPage?> localDatabaseGamesPage({
    required String databasePath,
    String search = '',
    LocalChessGameSortField sortBy = LocalChessGameSortField.originalOrder,
    LocalChessGameSortDirection sortDirection = LocalChessGameSortDirection.asc,
    LocalChessGameFilter? filter,
    String? playerFideId,
    List<String> playerAliases = const <String>[],
    required int pageNumber,
    required int pageSize,
  }) async {
    final query = _QueryCall(
      databasePath: databasePath,
      search: search,
      sortBy: sortBy,
      sortDirection: sortDirection,
      pageNumber: pageNumber,
      pageSize: pageSize,
    );
    queries.add(query);
    final response = pageForQuery?.call(query) ?? page;
    if (response == null) {
      throw StateError('No fake local database page configured.');
    }
    return response;
  }
}

class _QueryCall {
  const _QueryCall({
    required this.databasePath,
    required this.search,
    required this.sortBy,
    required this.sortDirection,
    required this.pageNumber,
    required this.pageSize,
  });

  final String databasePath;
  final String search;
  final LocalChessGameSortField sortBy;
  final LocalChessGameSortDirection sortDirection;
  final int pageNumber;
  final int pageSize;
}

LocalChessSource _sourceWithGame(
  LocalChessGame game, {
  required int gameCount,
  PlayerOpeningTreeIndex? openingTreeIndex,
}) {
  const filePath = '/tmp/view.pgn';
  final root = LocalChessFolderNode.fromChildren(
    name: 'view.pgn',
    path: 'local-file:view',
    relativePath: '',
    children: <LocalChessNode>[
      LocalChessFileNode(
        name: 'view.pgn',
        path: filePath,
        relativePath: 'view.pgn',
        extension: 'pgn',
        status: LocalChessFileStatus.parsed,
        games: <LocalChessGame>[game],
        gameCount: gameCount,
        sizeBytes: 128,
        modifiedAt: DateTime(2026),
        openingTreeIndex: openingTreeIndex,
      ),
    ],
  );
  return LocalChessSource(
    id: 'local',
    label: 'view.pgn',
    paths: const <String>[filePath],
    rootPath: '/tmp',
    scannedAt: DateTime(2026),
    root: root,
  );
}

PlayerOpeningTreeIndex _usableTreeIndex() {
  return buildLocalOpeningTreeIndex(
    treeId: 'local:view',
    databaseId: '/tmp/view.pgn',
    games: <LocalOpeningTreeGameInput>[
      LocalOpeningTreeGameInput(
        id: 'database',
        rawPgn:
            '[Event "Fast tree"]\n'
            '[Site "Local"]\n'
            '[Date "2024.01.03"]\n'
            '[White "Database Only"]\n'
            '[Black "Gukesh, D"]\n'
            '[Result "1/2-1/2"]\n\n'
            '1. d4 d5 1/2-1/2',
        sourcePath: '/tmp/view.pgn',
        sourceRelativePath: 'view.pgn',
        fileName: 'view.pgn',
        indexInFile: 0,
        fileGameCount: 1,
      ),
    ],
  );
}

LocalChessGame _localGame({
  required String id,
  required String white,
  required String black,
  required String sourcePath,
  int indexInFile = 0,
  Map<String, String> metadataOverrides = const <String, String>{},
}) {
  final metadata = <String, String>{
    'Event': 'Fast tree',
    'Site': 'Local',
    'Date': '2024.01.03',
    'White': white,
    'Black': black,
    'WhiteElo': '2650',
    'BlackElo': '2760',
    'ECO': 'D06',
    'Result': '1/2-1/2',
    ...metadataOverrides,
  };
  final rawPgn = [
    for (final entry in metadata.entries) '[${entry.key} "${entry.value}"]',
    '',
    '1. d4 d5 1/2-1/2',
  ].join('\n');
  return LocalChessGame(
    id: id,
    game: ChessGame(
      gameId: id,
      startingFen: 'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1',
      metadata: metadata,
      mainline: const [],
    ),
    rawPgn: rawPgn,
    sourcePath: sourcePath,
    sourceRelativePath: 'view.pgn',
    fileName: 'view.pgn',
    indexInFile: indexInFile,
    fileGameCount: 1,
    hasMoves: true,
  );
}

class _GridPreferences implements AppDatabase {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
  Object? value;
  @override
  Future<T?> getJson<T>(String key) async => value as T?;
  @override
  Future<void> setJson(String key, Object value) async {
    this.value = value;
  }
}
