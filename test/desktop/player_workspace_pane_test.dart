import 'dart:async';
import 'dart:io';

import 'package:chessever/desktop/models/player_workspace_models.dart';
import 'package:chessever/desktop/models/player_download_preferences.dart';
import 'package:chessever/desktop/panes/player_workspace_pane.dart';
import 'package:chessever/desktop/services/local_chess_database_repository.dart';
import 'package:chessever/desktop/services/local_chess_file_scanner.dart';
import 'package:chessever/desktop/services/operation_cancellation.dart';
import 'package:chessever/desktop/services/player_opening_tree_builder.dart';
import 'package:chessever/desktop/services/player_workspace_repository.dart';
import 'package:chessever/desktop/state/active_board_game.dart';
import 'package:chessever/desktop/state/desktop_tabs.dart';
import 'package:chessever/desktop/state/local_chess_library.dart';
import 'package:chessever/desktop/state/local_library_registry.dart';
import 'package:chessever/desktop/state/player_workspace.dart';
import 'package:chessever/desktop/widgets/desktop_toolbar_pill_button.dart';
import 'package:chessever/desktop/widgets/library/local_tree_action_button.dart';
import 'package:chessever/desktop/widgets/notation_opening_panel.dart';
import 'package:chessever/desktop/widgets/desktop_header_action_button.dart';
import 'package:chessever/repository/gamebase/gamebase_repository.dart';
import 'package:chessever/repository/sqlite/app_database.dart';
import 'package:chessever/screens/gamebase/models/models.dart';
import 'package:chessever/utils/responsive_helper.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'support/desktop_premium_test_overrides.dart';
import 'package:chessever/desktop/auth/desktop_access_admission.dart';
import 'package:chessever/desktop/auth/desktop_access_context.dart';
import 'package:chessever/desktop/auth/desktop_access_providers.dart';
import 'package:chessever/desktop/auth/desktop_entitlement_snapshot.dart';
import 'package:chessever/desktop/services/billing/desktop_pricing.dart';
import 'package:chessever/desktop/services/billing/desktop_pricing_provider.dart';
import 'package:chessever/desktop/widgets/desktop_dialog_button.dart';
import 'package:chessever/desktop/widgets/desktop_paywall_dialog.dart';
import 'package:chessever/revenue_cat_service/subscribe_state.dart';
import 'package:forui/forui.dart';
import 'package:chessever/desktop/widgets/desktop_spinner.dart';

void main() {
  test('finds an existing player workspace by exact FIDE identity', () {
    const state = PlayerWorkspaceState(
      players: <PlayerWorkspacePlayer>[
        PlayerWorkspacePlayer(
          id: 'carlsen',
          displayName: 'GM Magnus Carlsen',
          createdAtMs: 1,
          fideId: '1503014',
        ),
        PlayerWorkspacePlayer(
          id: 'manual',
          displayName: 'Manual Player',
          createdAtMs: 2,
        ),
      ],
    );

    expect(state.playerForFideId('1503014')?.id, 'carlsen');
    expect(state.playerForFideId(' 1503014 ')?.id, 'carlsen');
    expect(state.playerForFideId('150301'), isNull);
    expect(state.playerForFideId(null), isNull);
  });

  test('places Combined immediately above Manual PGN in the source rail', () {
    expect(playerWorkspaceSourceRailOrder, <PlayerWorkspaceSource>[
      PlayerWorkspaceSource.chessever,
      PlayerWorkspaceSource.lichess,
      PlayerWorkspaceSource.chesscom,
      PlayerWorkspaceSource.combined,
      PlayerWorkspaceSource.manual,
    ]);
  });

  test('overview shows downloaded sources without Combined', () {
    const player = PlayerWorkspacePlayer(
      id: 'overview-sources',
      displayName: 'Prep Target',
      createdAtMs: 1,
      accounts: {
        PlayerWorkspaceSource.chessever: PlayerWorkspaceAccount(
          source: PlayerWorkspaceSource.chessever,
          username: 'Prep Target',
          pgnPath: 'chessever.pgn',
          gameCount: 12,
        ),
        PlayerWorkspaceSource.lichess: PlayerWorkspaceAccount(
          source: PlayerWorkspaceSource.lichess,
          username: 'prep_target',
          pgnPath: 'lichess.pgn',
          gameCount: 8,
        ),
      },
      combinedPgnPath: 'combined.pgn',
      combinedGameCount: 20,
    );

    expect(
      playerOverviewStatsSources(player).map((source) => source.kind),
      <PlayerWorkspaceSource>[
        PlayerWorkspaceSource.chessever,
        PlayerWorkspaceSource.lichess,
      ],
    );
  });

  test('completed ChessEver source uses its imported game count as total', () {
    const chessEver = PlayerWorkspaceAccount(
      source: PlayerWorkspaceSource.chessever,
      username: 'Hikaru Nakamura',
      pgnPath: 'hikaru.pgn',
      availableGameCount: 10638,
      gameCount: 9451,
    );
    const lichess = PlayerWorkspaceAccount(
      source: PlayerWorkspaceSource.lichess,
      username: 'Hikaru Nakamura',
      pgnPath: 'hikaru.pgn',
      availableGameCount: 10638,
      gameCount: 9451,
    );

    expect(playerWorkspaceAccountGamesLabel(chessEver), '9,451/9,451 games');
    expect(playerWorkspaceShowsIdleDownloadProgress(chessEver), isFalse);
    expect(playerWorkspaceAccountGamesLabel(lichess), '9,451 / 10,638 games');
    expect(playerWorkspaceShowsIdleDownloadProgress(lichess), isTrue);
  });

  testWidgets('shell back returns an opened player to the Players list', (
    tester,
  ) async {
    final repository = _PaneFakePlayerWorkspaceRepository();
    final container = ProviderContainer(
      overrides: [
        ...desktopPremiumTestOverrides,
        playerWorkspaceRepositoryProvider.overrideWithValue(repository),
        _playerWorkspaceOverride(repository),
      ],
    );
    addTearDown(container.dispose);
    final tabs = container.read(desktopTabsProvider.notifier);
    final tabId = tabs.open(TabKind.players, reuseExisting: false);

    await tester.binding.setSurfaceSize(const Size(1200, 800));
    addTearDown(() async => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          home: SizedBox(
            width: 1200,
            height: 800,
            child: PlayerWorkspacePane(tabId: tabId),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Prep Target').first);
    await tester.pumpAndSettle();

    expect(container.read(desktopTabsProvider).canGoBack, isTrue);
    expect(find.text('Accounts'), findsOneWidget);

    tabs.goBack();
    await tester.pumpAndSettle();

    expect(
      find.widgetWithText(DesktopHeaderActionButton, 'Add player'),
      findsOneWidget,
    );
    expect(find.text('Accounts'), findsNothing);
  });

  testWidgets('library search falls back to ChessEver only on a saved miss', (
    tester,
  ) async {
    final repository = _PaneFakePlayerWorkspaceRepository(
      chessEverSearchResults: const [
        GamebasePlayer(
          id: 'ce-carlsen',
          fideId: '1503014',
          name: 'Carlsen, Magnus',
          gender: PlayerGender.male,
          fed: 'NOR',
          title: 'GM',
        ),
      ],
    );
    await _pumpPlayerLibrary(tester, repository);
    await tester.enterText(find.byType(TextField), 'Prep Target');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Prep Target'), findsWidgets);
    expect(repository.searchQueries, isEmpty);

    await tester.enterText(find.byType(TextField), 'Carlsen');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    expect(find.text('From ChessEver'), findsOneWidget);
    expect(find.textContaining('Magnus Carlsen'), findsOneWidget);
    expect(find.text('Add & connect'), findsOneWidget);
    expect(repository.searchQueries, ['Carlsen']);
    expect(repository.snapshot.players.single.id, 'manual-1');

    await tester.tap(find.text('Add & connect'));
    await tester.pumpAndSettle();
    expect(
      repository.snapshot.players.map((player) => player.fideId),
      contains('1503014'),
    );
    expect(
      find.text('Choose the source to connect to this player.'),
      findsOneWidget,
    );
  });

  testWidgets('pending inline add does not navigate after switching tabs', (
    tester,
  ) async {
    final repository = _PaneFakePlayerWorkspaceRepository();
    final container = ProviderContainer(overrides: [
      ...desktopPremiumTestOverrides,
      playerWorkspaceRepositoryProvider.overrideWithValue(repository),
      _playerWorkspaceOverride(repository),
    ]);
    addTearDown(container.dispose);
    final tabs = container.read(desktopTabsProvider.notifier);
    final otherId = tabs.open(TabKind.board, reuseExisting: false);
    final playersId = tabs.open(TabKind.players, reuseExisting: false);
    await tester.binding.setSurfaceSize(const Size(1200, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: MaterialApp(home: PlayerWorkspacePane(tabId: playersId)),
    ));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Unlisted Player');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    final save = Completer<void>();
    repository.beforeNextSave = save.future;
    await tester.tap(find.text('Create manual player'));
    await tester.pump();
    expect(repository.beforeNextSave, isNull);
    tabs.activate(otherId);
    await tester.pump();
    save.complete();
    await tester.pump(const Duration(milliseconds: 250));
    await tester.pumpAndSettle();
    final state = container.read(desktopTabsProvider);
    expect(state.activeId, otherId);
    expect(state.active?.kind, TabKind.board);
    expect(repository.snapshot.players.any(
      (player) => player.displayName == 'Unlisted Player',
    ), isTrue);
  });

  testWidgets('empty library can search and create a manual player', (
    tester,
  ) async {
    final repository = _PaneFakePlayerWorkspaceRepository(
      snapshot: const PlayerWorkspaceSnapshot(players: []),
    );
    await _pumpPlayerLibrary(tester, repository);
    await tester.enterText(find.byType(TextField), '  Unlisted Player  ');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    expect(repository.searchQueries, ['Unlisted Player']);
    expect(find.text('No ChessEver match'), findsOneWidget);
    expect(repository.snapshot.players, isEmpty);

    await tester.tap(find.text('Create manual player'));
    await tester.pumpAndSettle();
    expect(repository.snapshot.players.single.displayName, 'Unlisted Player');
  });

  testWidgets('late ChessEver results cannot replace a newer query', (
    tester,
  ) async {
    final oldRequest = Completer<List<GamebasePlayer>>();
    final repository = _PaneFakePlayerWorkspaceRepository(
      searchOverride: (query) async {
        if (query == 'Carlsen') return oldRequest.future;
        return [];
      },
    );
    await _pumpPlayerLibrary(tester, repository);
    final search = find.byType(TextField);
    await tester.enterText(search, 'Carlsen');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.enterText(search, 'Unlisted Player');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    expect(repository.searchQueries, ['Carlsen', 'Unlisted Player']);
    expect(find.text('Create manual player'), findsOneWidget);

    oldRequest.complete(const [
      GamebasePlayer(
        id: 'ce-carlsen',
        fideId: '1503014',
        name: 'Carlsen, Magnus',
        gender: PlayerGender.male,
        fed: 'NOR',
        title: 'GM',
      ),
    ]);
    await tester.pumpAndSettle();
    expect(find.textContaining('Magnus Carlsen'), findsNothing);
    expect(find.text('Create manual player'), findsOneWidget);
  });

  testWidgets('failed ChessEver search offers retry, not manual creation', (
    tester,
  ) async {
    var fail = true;
    final repository = _PaneFakePlayerWorkspaceRepository(
      searchOverride: (_) async {
        if (fail) throw StateError('Offline');
        return [];
      },
    );
    await _pumpPlayerLibrary(tester, repository);
    await tester.enterText(find.byType(TextField), 'Unlisted Player');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    expect(find.text('Could not search ChessEver'), findsOneWidget);
    expect(find.text('Create manual player'), findsNothing);

    fail = false;
    await tester.tap(find.text('Retry'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    expect(repository.searchQueries, ['Unlisted Player', 'Unlisted Player']);
    expect(find.text('Create manual player'), findsOneWidget);
  });

  group('player library row labels', () {
    test('keeps the title chip value out of the white player name', () {
      expect(
        playerWorkspaceDisplayName(
          const PlayerWorkspacePlayer(
            id: 'hikaru',
            displayName: 'GM Hikaru Nakamura',
            createdAtMs: 1,
            title: 'GM',
          ),
        ),
        'Hikaru Nakamura',
      );
      expect(
        playerWorkspaceDisplayName(
          const PlayerWorkspacePlayer(
            id: 'vasif',
            displayName: 'gm Vasif Durarbayli',
            createdAtMs: 1,
            title: 'GM',
          ),
        ),
        'Vasif Durarbayli',
      );
    });

    test('keeps an unprefixed player name unchanged', () {
      expect(
        playerWorkspaceDisplayName(
          const PlayerWorkspacePlayer(
            id: 'judit',
            displayName: 'Judit Polgar',
            createdAtMs: 1,
            title: 'GM',
          ),
        ),
        'Judit Polgar',
      );
    });
  });

  testWidgets('connects a Lichess account without framework exceptions', (
    tester,
  ) async {
    await _expectOnlineAccountConnects(
      tester,
      sourceButtonIndex: 1,
      username: 'DrNykterstein',
    );
  });

  testWidgets('connects a Chess.com account without framework exceptions', (
    tester,
  ) async {
    await _expectOnlineAccountConnects(
      tester,
      sourceButtonIndex: 2,
      username: 'Hikaru',
    );
  });

  testWidgets('shows determinate Lichess download progress while syncing', (
    tester,
  ) async {
    await _expectOnlineDownloadShowsProgress(
      tester,
      sourceButtonIndex: 1,
      username: 'DrNykterstein',
      expectedProgressMessage: 'Receiving Lichess games: 21 of about 42...',
    );
  });

  testWidgets('shows determinate Chess.com download progress while syncing', (
    tester,
  ) async {
    await _expectOnlineDownloadShowsProgress(
      tester,
      sourceButtonIndex: 2,
      username: 'Hikaru',
      expectedProgressMessage:
          'Chess.com: 1/2 archives done; 42 games received...',
    );
  });

  test(
    'Lichess server preparation explains why the game count stays at zero',
    () {
      const operation = PlayerWorkspaceOperation(
        source: PlayerWorkspaceSource.lichess,
        message:
            'Lichess: preparing the complete game history on ChessEver. '
            'This one-time step can take a while for large accounts...',
      );
      const account = PlayerWorkspaceAccount(
        source: PlayerWorkspaceSource.lichess,
        username: 'muisback',
        availableGameCount: 17751,
      );

      expect(playerWorkspaceOperationStatus(operation), 'Preparing online');
      expect(
        playerWorkspaceLichessDownloadNotice(account, operation),
        'ChessEver is preparing your Lichess history on its servers. The '
        'imported count stays at 0 until all 17,751 games are ready. Large '
        'accounts can take 20 minutes or longer; future syncs are faster.',
      );
    },
  );

  testWidgets('renders Lichess server preparation as visibly active', (
    tester,
  ) async {
    const notice =
        'ChessEver is preparing your Lichess history on its servers. The '
        'imported count stays at 0 until all 42 games are ready. Large accounts '
        'can take 20 minutes or longer; future syncs are faster.';
    final repository = _PaneFakePlayerWorkspaceRepository(
      lichessDownloadMessage:
          'Lichess: preparing the complete game history on ChessEver — '
          '8,420 games received so far · 17,751 currently listed by Lichess. '
          'This one-time step can take a while for large accounts...',
      lichessDownloadProgress: null,
    )..holdNextOnlineDownload();
    await _pumpAndConnectOnlineAccount(
      tester,
      repository: repository,
      sourceButtonIndex: 1,
      username: 'muisback',
    );

    await tester.tap(find.text('Download games').first);
    await tester.pumpAndSettle();
    await tester.tap(
      find.widgetWithText(DesktopToolbarPillButton, 'Download games').last,
    );
    await repository.onlineDownloadStarted.future.timeout(
      const Duration(seconds: 5),
    );
    await tester.pump(const Duration(milliseconds: 250));

    expect(find.text('Preparing online'), findsOneWidget);
    expect(find.textContaining('8,420 games received so far'), findsOneWidget);
    expect(
      find.textContaining('17,751 currently listed by Lichess'),
      findsOneWidget,
    );
    expect(find.text(notice), findsOneWidget);
    final noticeWidget = tester.widget<Text>(find.text(notice));
    expect(noticeWidget.maxLines, isNull);
    expect(noticeWidget.overflow, isNull);
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    expect(tester.takeException(), isNull);

    repository.finishOnlineDownload();
    await repository.onlineImportFinished.future.timeout(
      const Duration(seconds: 5),
    );
    await tester.pump(const Duration(milliseconds: 250));
    expect(tester.takeException(), isNull);
  });

  testWidgets('keeps built tree actions when another player source is built', (
    tester,
  ) async {
    final temp = Directory.systemTemp.createTempSync('chessever-player-pane-');
    addTearDown(() {
      if (temp.existsSync()) temp.deleteSync(recursive: true);
    });
    final lichessPath = '${temp.path}/lichess.pgn';
    final chessComPath = '${temp.path}/chesscom.pgn';
    File(lichessPath).writeAsStringSync(_paneTestPgn('lichess_user'));
    File(chessComPath).writeAsStringSync(_paneTestPgn('chesscom_user'));

    final repository = _PaneFakePlayerWorkspaceRepository(
      snapshot: PlayerWorkspaceSnapshot(
        players: [
          PlayerWorkspacePlayer(
            id: 'player-1',
            displayName: 'Prep Target',
            createdAtMs: 1,
            accounts: {
              PlayerWorkspaceSource.lichess: PlayerWorkspaceAccount(
                source: PlayerWorkspaceSource.lichess,
                username: 'lichess_user',
                pgnPath: lichessPath,
                gameCount: 2,
              ),
              PlayerWorkspaceSource.chesscom: PlayerWorkspaceAccount(
                source: PlayerWorkspaceSource.chesscom,
                username: 'chesscom_user',
                pgnPath: chessComPath,
                gameCount: 3,
              ),
            },
          ),
        ],
      ),
    );
    final localRepository = _PaneMutableTreeLocalChessDatabaseRepository({
      lichessPath: 2,
      chessComPath: 3,
    });
    final registry = LocalLibraryRegistryNotifier(_PaneMemoryAppDatabase());

    await tester.binding.setSurfaceSize(const Size(1200, 800));
    addTearDown(() async {
      await tester.binding.setSurfaceSize(null);
    });

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...desktopPremiumTestOverrides,
          playerWorkspaceRepositoryProvider.overrideWithValue(repository),
          _playerWorkspaceOverride(repository),
          localChessDatabaseRepositoryProvider.overrideWithValue(
            localRepository,
          ),
          localLibraryRegistryProvider.overrideWith((ref) => registry),
          localChessLibraryProvider.overrideWith(
            (ref) => LocalChessLibraryNotifier(
              localDatabaseRepository: localRepository,
            ),
          ),
        ],
        child: const MaterialApp(
          home: _ResponsiveTestHost(
            child: SizedBox(
              width: 1200,
              height: 800,
              child: PlayerWorkspacePane(),
            ),
          ),
        ),
      ),
    );

    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    expect(
      find.widgetWithText(DesktopHeaderActionButton, 'Add player'),
      findsOneWidget,
    );
    await tester.tap(find.text('Prep Target').first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    expect(
      find.widgetWithText(DesktopHeaderActionButton, 'All players'),
      findsNothing,
    );
    expect(
      find.widgetWithText(DesktopHeaderActionButton, 'Add player'),
      findsNothing,
    );
    await tester.tap(find.text('Build Tree').first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    await tester.pumpAndSettle();

    expect(find.text('Opening trees'), findsOneWidget);
    expect(
      find.widgetWithText(LocalTreeActionButton, 'Build Tree'),
      findsNWidgets(2),
    );
    final container = ProviderScope.containerOf(
      tester.element(find.byType(PlayerWorkspacePane)),
    );

    await tester.tap(
      find.widgetWithText(LocalTreeActionButton, 'Build Tree').first,
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    await tester.pumpAndSettle();

    expect(localRepository.indexes.keys, hasLength(1));
    final firstBuiltPath = localRepository.indexes.keys.single;
    expect(firstBuiltPath, isIn([lichessPath, chessComPath]));
    expect(find.widgetWithText(LocalTreeActionButton, 'Tree'), findsOneWidget);
    final firstBoardTabs = container
        .read(desktopTabsProvider)
        .tabs
        .where((tab) => tab.kind == TabKind.board)
        .toList(growable: false);
    expect(firstBoardTabs, hasLength(1));
    expect(
      container.read(desktopTabsProvider).activeId,
      firstBoardTabs.single.id,
    );
    final openedTree =
        container
            .read(boardTabGameArgsByTabIdProvider)[firstBoardTabs.single.id]
            ?.localOpeningTreeIndex;
    expect(openedTree?.playerId, firstBuiltPath);
    expect(
      container.read(rightRailActivePageProvider(firstBoardTabs.single.id)),
      1,
    );

    await tester.tap(
      find.widgetWithText(LocalTreeActionButton, 'Build Tree').first,
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    await tester.pumpAndSettle();

    expect(
      localRepository.indexes.keys,
      containsAll([lichessPath, chessComPath]),
    );
    expect(
      find.widgetWithText(LocalTreeActionButton, 'Tree'),
      findsNWidgets(2),
    );
    expect(
      find.widgetWithText(LocalTreeActionButton, 'Build Tree'),
      findsNothing,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('clicking an active player tree build stops its worker', (
    tester,
  ) async {
    final temp = Directory.systemTemp.createTempSync('chessever-tree-stop-');
    addTearDown(() {
      if (temp.existsSync()) temp.deleteSync(recursive: true);
    });
    final lichessPath = '${temp.path}/lichess.pgn';
    File(lichessPath).writeAsStringSync(_paneTestPgn('lichess_user'));
    final repository = _PaneFakePlayerWorkspaceRepository(
      snapshot: PlayerWorkspaceSnapshot(
        players: [
          PlayerWorkspacePlayer(
            id: 'player-stop-tree',
            displayName: 'Stop Tree Player',
            createdAtMs: 1,
            accounts: {
              PlayerWorkspaceSource.lichess: PlayerWorkspaceAccount(
                source: PlayerWorkspaceSource.lichess,
                username: 'lichess_user',
                pgnPath: lichessPath,
                gameCount: 2,
              ),
            },
          ),
        ],
      ),
    );
    final localRepository = _PaneMutableTreeLocalChessDatabaseRepository({
      lichessPath: 2,
    })..holdTreeBuild();

    await tester.binding.setSurfaceSize(const Size(1200, 800));
    addTearDown(() async => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...desktopPremiumTestOverrides,
          playerWorkspaceRepositoryProvider.overrideWithValue(repository),
          _playerWorkspaceOverride(repository),
          localChessDatabaseRepositoryProvider.overrideWithValue(
            localRepository,
          ),
          localChessLibraryProvider.overrideWith(
            (ref) => LocalChessLibraryNotifier(
              localDatabaseRepository: localRepository,
            ),
          ),
        ],
        child: const MaterialApp(
          home: _ResponsiveTestHost(
            child: SizedBox(
              width: 1200,
              height: 800,
              child: PlayerWorkspacePane(),
            ),
          ),
        ),
      ),
    );

    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    await tester.tap(find.text('Stop Tree Player').first);
    await tester.pump(const Duration(milliseconds: 250));
    await tester.tap(find.text('Build Tree').first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    await tester.pumpAndSettle();
    expect(find.text('Opening trees'), findsOneWidget);

    await tester.tap(find.widgetWithText(LocalTreeActionButton, 'Build Tree'));
    await tester.pump();
    expect(
      find.descendant(
        of: find.byType(LocalTreeActionButton),
        matching: find.textContaining('%'),
      ),
      findsOneWidget,
    );

    await tester.tap(find.byType(LocalTreeActionButton));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(localRepository.treeBuildCanceled, isTrue);
    expect(
      find.widgetWithText(LocalTreeActionButton, 'Build Tree'),
      findsOneWidget,
    );
    expect(localRepository.indexes, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'queues a combined tree build while its database is still preparing',
    (tester) async {
      final temp = Directory.systemTemp.createTempSync(
        'chessever-player-combined-queue-',
      );
      addTearDown(() {
        if (temp.existsSync()) temp.deleteSync(recursive: true);
      });
      final sourcePath = '${temp.path}/lichess.pgn';
      final combinedPath = '${temp.path}/combined.pgn';
      File(sourcePath).writeAsStringSync(_paneTestPgn('lichess_user'));
      File(combinedPath).writeAsStringSync(_paneTestPgn('lichess_user'));

      final repository = _PaneFakePlayerWorkspaceRepository(
        combinedRebuildPath: combinedPath,
        snapshot: PlayerWorkspaceSnapshot(
          players: [
            PlayerWorkspacePlayer(
              id: 'player-queued-tree',
              displayName: 'Queued Tree Player',
              createdAtMs: 1,
              accounts: {
                PlayerWorkspaceSource.lichess: PlayerWorkspaceAccount(
                  source: PlayerWorkspaceSource.lichess,
                  username: 'lichess_user',
                  pgnPath: sourcePath,
                  gameCount: 1,
                ),
              },
            ),
          ],
        ),
      )..holdCombinedRebuild();
      final localRepository = _PaneMutableTreeLocalChessDatabaseRepository({
        sourcePath: 1,
        combinedPath: 1,
      });
      final registry = LocalLibraryRegistryNotifier(_PaneMemoryAppDatabase());

      await tester.binding.setSurfaceSize(const Size(1200, 800));
      addTearDown(() async => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            ...desktopPremiumTestOverrides,
            playerWorkspaceRepositoryProvider.overrideWithValue(repository),
            _playerWorkspaceOverride(repository),
            localChessDatabaseRepositoryProvider.overrideWithValue(
              localRepository,
            ),
            localLibraryRegistryProvider.overrideWith((ref) => registry),
            localChessLibraryProvider.overrideWith(
              (ref) => LocalChessLibraryNotifier(
                localDatabaseRepository: localRepository,
              ),
            ),
          ],
          child: const MaterialApp(
            home: _ResponsiveTestHost(
              child: SizedBox(
                width: 1200,
                height: 800,
                child: PlayerWorkspacePane(),
              ),
            ),
          ),
        ),
      );

      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      await tester.tap(find.text('Queued Tree Player').first);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      final container = ProviderScope.containerOf(
        tester.element(find.byType(PlayerWorkspacePane)),
      );
      unawaited(
        container
            .read(playerWorkspaceProvider.notifier)
            .rebuildCombinedDatabase(),
      );
      await tester.pump();
      expect(repository.combinedRebuildCalls, 1);
      await tester.tap(find.text('Build Tree').first);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));

      final queuedBuildButton = find.byKey(
        const ValueKey('queue-combined-tree-build'),
      );
      expect(
        container.read(playerWorkspaceProvider).isLoading,
        isFalse,
        reason: container.read(playerWorkspaceProvider).error,
      );
      expect(queuedBuildButton, findsOneWidget);
      expect(
        find.descendant(
          of:
              find
                  .ancestor(
                    of: queuedBuildButton,
                    matching: find.byType(DecoratedBox),
                  )
                  .first,
          matching: find.byType(DesktopSpinner),
        ),
        findsWidgets,
      );

      await tester.tap(queuedBuildButton);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.text('Tree 0%'), findsOneWidget);
      expect(repository.combinedRebuildCalls, 1);
      expect(localRepository.indexes, isEmpty);

      final activeCombinedButton = tester.widget<DesktopToolbarPillButton>(
        queuedBuildButton,
      );
      expect(activeCombinedButton.onPress, isNotNull);
      expect(activeCombinedButton.tooltip, contains('Click to stop'));

      repository.finishCombinedRebuild();
      await tester.pump();
      for (
        var i = 0;
        i < 20 && !localRepository.indexes.containsKey(combinedPath);
        i++
      ) {
        await tester.pump(const Duration(milliseconds: 50));
      }

      expect(repository.combinedRebuildCalls, 1);
      expect(localRepository.indexes, contains(combinedPath));
      expect(
        find.widgetWithText(LocalTreeActionButton, 'Tree'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('Games keeps Build Tree as a tab and owns compact actions', (
    tester,
  ) async {
    final temp = Directory.systemTemp.createTempSync(
      'chessever-player-games-tree-',
    );
    addTearDown(() {
      if (temp.existsSync()) temp.deleteSync(recursive: true);
    });
    final lichessPath = '${temp.path}/lichess.pgn';
    File(lichessPath).writeAsStringSync(_paneTestPgn('lichess_user'));
    final repository = _PaneFakePlayerWorkspaceRepository(
      snapshot: PlayerWorkspaceSnapshot(
        players: [
          PlayerWorkspacePlayer(
            id: 'player-1',
            displayName: 'Prep Target',
            createdAtMs: 1,
            accounts: {
              PlayerWorkspaceSource.lichess: PlayerWorkspaceAccount(
                source: PlayerWorkspaceSource.lichess,
                username: 'lichess_user',
                pgnPath: lichessPath,
                gameCount: 2,
              ),
            },
          ),
        ],
      ),
    );
    final localRepository = _PaneMutableTreeLocalChessDatabaseRepository({
      lichessPath: 2,
    });
    final registry = LocalLibraryRegistryNotifier(_PaneMemoryAppDatabase());

    await tester.binding.setSurfaceSize(const Size(1200, 800));
    addTearDown(() async {
      await tester.binding.setSurfaceSize(null);
    });
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...desktopPremiumTestOverrides,
          playerWorkspaceRepositoryProvider.overrideWithValue(repository),
          _playerWorkspaceOverride(repository),
          localChessDatabaseRepositoryProvider.overrideWithValue(
            localRepository,
          ),
          localLibraryRegistryProvider.overrideWith((ref) => registry),
          localChessLibraryProvider.overrideWith(
            (ref) => LocalChessLibraryNotifier(
              localDatabaseRepository: localRepository,
            ),
          ),
        ],
        child: const MaterialApp(
          home: _ResponsiveTestHost(
            child: SizedBox(
              width: 1200,
              height: 800,
              child: PlayerWorkspacePane(),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    await tester.tap(find.text('Prep Target').first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    await tester.tap(find.text('Games').last);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    // The top navigation tab remains; the duplicate database action does not.
    expect(find.text('Build Tree'), findsOneWidget);
    expect(
      find.widgetWithText(LocalTreeActionButton, 'Build Tree'),
      findsNothing,
    );
    expect(find.text('Open'), findsOneWidget);
    expect(find.text('Save to cloud'), findsOneWidget);
    expect(find.text('lichess.pgn'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('shows persisted tree actions for multiple player sources', (
    tester,
  ) async {
    final temp = Directory.systemTemp.createTempSync('chessever-player-pane-');
    addTearDown(() {
      if (temp.existsSync()) temp.deleteSync(recursive: true);
    });
    final lichessPath = '${temp.path}/lichess.pgn';
    final chessComPath = '${temp.path}/chesscom.pgn';
    final combinedPath = '${temp.path}/combined.pgn';
    File(lichessPath).writeAsStringSync(_paneTestPgn('lichess_user'));
    File(chessComPath).writeAsStringSync(_paneTestPgn('chesscom_user'));
    File(combinedPath).writeAsStringSync(_paneTestPgn('combined_user'));

    final repository = _PaneFakePlayerWorkspaceRepository(
      snapshot: PlayerWorkspaceSnapshot(
        players: [
          PlayerWorkspacePlayer(
            id: 'player-1',
            displayName: 'Prep Target',
            createdAtMs: 1,
            accounts: {
              PlayerWorkspaceSource.lichess: PlayerWorkspaceAccount(
                source: PlayerWorkspaceSource.lichess,
                username: 'lichess_user',
                pgnPath: lichessPath,
                gameCount: 2,
              ),
              PlayerWorkspaceSource.chesscom: PlayerWorkspaceAccount(
                source: PlayerWorkspaceSource.chesscom,
                username: 'chesscom_user',
                pgnPath: chessComPath,
                gameCount: 3,
              ),
            },
            combinedPgnPath: combinedPath,
            combinedGameCount: 5,
          ),
        ],
      ),
    );
    final localRepository = _PaneFakeLocalChessDatabaseRepository({
      lichessPath: _paneTreeIndex(path: lichessPath, gameCount: 2),
      chessComPath: _paneTreeIndex(path: chessComPath, gameCount: 3),
      combinedPath: _paneTreeIndex(path: combinedPath, gameCount: 5),
    });
    final registry = LocalLibraryRegistryNotifier(_PaneMemoryAppDatabase());

    await tester.binding.setSurfaceSize(const Size(1200, 800));
    addTearDown(() async {
      await tester.binding.setSurfaceSize(null);
    });

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...desktopPremiumTestOverrides,
          playerWorkspaceRepositoryProvider.overrideWithValue(repository),
          _playerWorkspaceOverride(repository),
          localChessDatabaseRepositoryProvider.overrideWithValue(
            localRepository,
          ),
          localLibraryRegistryProvider.overrideWith((ref) => registry),
          localChessLibraryProvider.overrideWith(
            (ref) => LocalChessLibraryNotifier(
              localDatabaseRepository: localRepository,
            ),
          ),
        ],
        child: const MaterialApp(
          home: _ResponsiveTestHost(
            child: SizedBox(
              width: 1200,
              height: 800,
              child: PlayerWorkspacePane(),
            ),
          ),
        ),
      ),
    );

    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    await tester.pump();
    await tester.tap(find.text('Prep Target').first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    await tester.tap(find.text('Build Tree').first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    await tester.pump();

    expect(find.text('Opening trees'), findsOneWidget);
    expect(find.text('Tree'), findsNWidgets(3));
    final persistedContainer = ProviderScope.containerOf(
      tester.element(find.byType(PlayerWorkspacePane)),
    );
    await tester.tap(find.widgetWithText(LocalTreeActionButton, 'Tree').first);
    await tester.pump(const Duration(seconds: 1));
    expect(
      persistedContainer
          .read(desktopTabsProvider)
          .tabs
          .where((tab) => tab.kind == TabKind.board),
      hasLength(1),
    );
    expect(find.text('Prep Target Combined'), findsOneWidget);
    expect(find.text('5 games · Both colours'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('FIDE-locked ChessEver reconnect skips player search', (
    tester,
  ) async {
    final repository = _PaneFakePlayerWorkspaceRepository(
      snapshot: const PlayerWorkspaceSnapshot(
        players: [
          PlayerWorkspacePlayer(
            id: 'player-1',
            displayName: 'GM Vasif Durarbayli',
            createdAtMs: 1,
            fideId: '13402935',
            title: 'GM',
            country: 'AZE',
          ),
        ],
      ),
      chessEverSearchResults: const [
        GamebasePlayer(
          id: 'ce-carlsen',
          fideId: '1503014',
          name: 'Carlsen, Magnus',
          gender: PlayerGender.male,
          fed: 'NOR',
          title: 'GM',
        ),
        GamebasePlayer(
          id: 'ce-vasif',
          fideId: '13402935',
          name: 'Durarbayli, Vasif',
          gender: PlayerGender.male,
          fed: 'AZE',
          title: 'GM',
        ),
      ],
    );

    await tester.binding.setSurfaceSize(const Size(1200, 800));
    addTearDown(() async {
      await tester.binding.setSurfaceSize(null);
    });

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...desktopPremiumTestOverrides,
          playerWorkspaceRepositoryProvider.overrideWithValue(repository),
          _playerWorkspaceOverride(repository),
        ],
        child: const MaterialApp(
          home: SizedBox(
            width: 1200,
            height: 800,
            child: PlayerWorkspacePane(),
          ),
        ),
      ),
    );

    await tester.pumpAndSettle();
    await tester.tap(find.text('Vasif Durarbayli').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Accounts'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add account').first);
    await tester.pumpAndSettle();
    if (find
        .text('Choose the source to connect to this player.')
        .evaluate()
        .isNotEmpty) {
      await tester.tap(find.text('ChessEver').last);
    }
    await repository.onlineImportFinished.future.timeout(
      const Duration(seconds: 5),
    );
    await tester.pumpAndSettle();

    expect(find.text('Connect ChessEver'), findsNothing);
    expect(find.textContaining('Locked to FIDE 13402935'), findsNothing);
    expect(find.byType(TextField), findsNothing);
    expect(repository.fideLookupRequests, <String>['13402935']);
    expect(
      repository.snapshot.players.single
          .account(PlayerWorkspaceSource.chessever)
          ?.gameCount,
      1,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('no-FIDE ChessEver connection keeps the search dialog', (
    tester,
  ) async {
    final repository = _PaneFakePlayerWorkspaceRepository();
    await tester.binding.setSurfaceSize(const Size(1200, 800));
    addTearDown(() async => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...desktopPremiumTestOverrides,
          playerWorkspaceRepositoryProvider.overrideWithValue(repository),
          _playerWorkspaceOverride(repository),
        ],
        child: const MaterialApp(
          home: SizedBox(
            width: 1200,
            height: 800,
            child: PlayerWorkspacePane(),
          ),
        ),
      ),
    );

    await tester.pumpAndSettle();
    await tester.tap(find.text('Prep Target').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Accounts'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add account').first);
    await tester.pumpAndSettle();
    if (find
        .text('Choose the source to connect to this player.')
        .evaluate()
        .isNotEmpty) {
      await tester.tap(find.text('ChessEver').last);
      await tester.pumpAndSettle();
    }

    expect(find.text('Connect ChessEver'), findsOneWidget);
    expect(find.byType(TextField), findsOneWidget);
    expect(repository.fideLookupRequests, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('initial Add Player always exposes manual creation', (
    tester,
  ) async {
    final repository = _PaneFakePlayerWorkspaceRepository();
    await tester.binding.setSurfaceSize(const Size(1200, 800));
    addTearDown(() async => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...desktopPremiumTestOverrides,
          playerWorkspaceRepositoryProvider.overrideWithValue(repository),
          _playerWorkspaceOverride(repository),
        ],
        child: const MaterialApp(
          home: SizedBox(
            width: 1200,
            height: 800,
            child: PlayerWorkspacePane(),
          ),
        ),
      ),
    );

    await tester.pumpAndSettle();
    await tester.tap(find.text('Add player').first);
    await tester.pumpAndSettle();

    expect(find.text('Create manual player'), findsOneWidget);
    expect(find.text('Add & connect'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('adding the same FIDE player reopens its existing workspace', (
    tester,
  ) async {
    const existingPlayerId = 'existing-fide-player';
    const reindexedPlayer = GamebasePlayer(
      id: 'ce-after-reindex',
      fideId: '1503014',
      name: 'Carlsen, Magnus',
      gender: PlayerGender.male,
      fed: 'NOR',
      title: 'GM',
    );
    final repository = _PaneFakePlayerWorkspaceRepository(
      snapshot: const PlayerWorkspaceSnapshot(
        players: [
          PlayerWorkspacePlayer(
            id: existingPlayerId,
            displayName: 'GM Magnus Carlsen',
            createdAtMs: 1,
            fideId: '1503014',
            chesseverPlayerId: 'ce-before-reindex',
            accounts: {
              PlayerWorkspaceSource.chessever: PlayerWorkspaceAccount(
                source: PlayerWorkspaceSource.chessever,
                username: 'Magnus Carlsen',
                externalId: 'ce-before-reindex',
              ),
            },
          ),
        ],
      ),
      chessEverSearchResults: const [reindexedPlayer],
    );
    await tester.binding.setSurfaceSize(const Size(1200, 800));
    addTearDown(() async => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...desktopPremiumTestOverrides,
          playerWorkspaceRepositoryProvider.overrideWithValue(repository),
          _playerWorkspaceOverride(repository),
        ],
        child: const MaterialApp(
          home: SizedBox(
            width: 1200,
            height: 800,
            child: PlayerWorkspacePane(),
          ),
        ),
      ),
    );

    await tester.pumpAndSettle();
    await tester.tap(find.text('Add player').first);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'Magnus');
    await tester.pump(const Duration(milliseconds: 250));
    await tester.pumpAndSettle();
    await tester.tap(find.text('GM Magnus Carlsen').last);
    await tester.pumpAndSettle();

    expect(repository.snapshot.players, hasLength(1));
    expect(repository.snapshot.selectedPlayerId, existingPlayerId);
    expect(
      repository.snapshot.players.single.chesseverPlayerId,
      'ce-before-reindex',
    );
    expect(find.text('Accounts'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('account ownership error identifies the existing player', (
    tester,
  ) async {
    final repository = _PaneFakePlayerWorkspaceRepository(
      snapshot: const PlayerWorkspaceSnapshot(
        players: [
          PlayerWorkspacePlayer(
            id: 'owner',
            displayName: 'GM Existing Owner',
            createdAtMs: 2,
            fideId: '1503014',
            accounts: {
              PlayerWorkspaceSource.lichess: PlayerWorkspaceAccount(
                source: PlayerWorkspaceSource.lichess,
                username: 'SharedHandle',
              ),
            },
          ),
          PlayerWorkspacePlayer(
            id: 'target',
            displayName: 'New Target',
            createdAtMs: 1,
          ),
        ],
      ),
    );
    await tester.binding.setSurfaceSize(const Size(1200, 800));
    addTearDown(() async => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...desktopPremiumTestOverrides,
          playerWorkspaceRepositoryProvider.overrideWithValue(repository),
          _playerWorkspaceOverride(repository),
        ],
        child: const MaterialApp(
          home: SizedBox(
            width: 1200,
            height: 800,
            child: PlayerWorkspacePane(),
          ),
        ),
      ),
    );

    await tester.pumpAndSettle();
    await tester.tap(find.text('New Target').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add account').at(1));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'sharedhandle');
    await tester.pump();
    await tester.tap(find.text('Search').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add 1 username'));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 250));

    expect(
      find.text(
        'The Lichess account "sharedhandle" is already attached to '
        '"GM Existing Owner" (FIDE 1503014). Open that player workspace '
        'to manage it.',
      ),
      findsOneWidget,
    );
    expect(
      repository.snapshot.players
          .singleWhere((player) => player.id == 'target')
          .allAccounts,
      isEmpty,
    );
    expect(find.textContaining('Bad state:'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  group('Prepare access for a free user', () {
    SubscriptionState premium() => SubscriptionState(
      isSubscribed: true,
      expirationDate: DateTime.now().add(const Duration(days: 365)),
    );

    Future<_FlippableSubscription> pumpGuardedPane(
      WidgetTester tester, {
      required SubscriptionState initial,
    }) async {
      desktopWindowIsForeground = () => true;
      final repository = _PaneFakePlayerWorkspaceRepository();
      final subscription = _FlippableSubscription(initial);
      final navigatorKey = GlobalKey<NavigatorState>();
      await tester.binding.setSurfaceSize(const Size(1200, 800));
      addTearDown(() async => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            subscriptionProvider.overrideWith((ref) => subscription),
            desktopEntitlementProvider.overrideWithValue(
              const DesktopEntitlementSnapshot(
                accountId: 'free-user',
                generation: 1,
              ),
            ),
            desktopPricingProvider.overrideWith(
              (ref) async => DesktopPricing.resolveForCountry('US'),
            ),
            playerWorkspaceRepositoryProvider.overrideWithValue(repository),
            _guardedPlayerWorkspaceOverride(repository),
          ],
          child: MaterialApp(
            navigatorKey: navigatorKey,
            builder:
                (context, child) => FTheme(
                  data: FThemes.zinc.dark,
                  child: DesktopPaywallHost(
                    navigatorKey: navigatorKey,
                    child: child!,
                  ),
                ),
            home: const SizedBox(
              width: 1200,
              height: 800,
              child: PlayerWorkspacePane(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      return subscription;
    }

    void expectNoToast(WidgetTester tester) {
      expect(find.byType(SnackBar), findsNothing);
      expect(
        find.textContaining('DesktopPremiumRequiredException'),
        findsNothing,
      );
      expect(find.textContaining('premium_prepare_target'), findsNothing);
    }

    testWidgets('clicking Add player shows only the paywall', (tester) async {
      await pumpGuardedPane(tester, initial: SubscriptionState());

      await tester.tap(find.text('Add player').first);
      await tester.pumpAndSettle();

      expect(find.byType(DesktopPaywallView), findsOneWidget);
      expect(
        find.text('Adding preparation targets is Premium'),
        findsOneWidget,
      );
      expect(find.text('Create manual player'), findsNothing);
      expectNoToast(tester);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a denied add inside the dialog: one paywall, no toast', (
      tester,
    ) async {
      final subscription = await pumpGuardedPane(tester, initial: premium());
      await tester.tap(find.text('Add player').first);
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).last, 'Magnus');
      // Let the 240 ms search debounce run (and rebuild the enabled buttons)
      // while membership still covers it.
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();
      expect(find.text('No ChessEver match'), findsOneWidget);

      // Membership lapses while the dialog is open.
      subscription.set(SubscriptionState());
      await tester.pump();
      await tester.tap(find.text('Create manual player'));
      await tester.pumpAndSettle();

      expect(find.byType(DesktopPaywallView), findsOneWidget);
      expectNoToast(tester);
      expect(tester.takeException(), isNull);
    });

    testWidgets('library fallback respects membership without opening a paywall', (
      tester,
    ) async {
      final subscription = await pumpGuardedPane(
        tester,
        initial: SubscriptionState(),
      );
      final container = ProviderScope.containerOf(
        tester.element(find.byType(PlayerWorkspacePane)),
        listen: false,
      );
      final repository = container.read(playerWorkspaceRepositoryProvider)
          as _PaneFakePlayerWorkspaceRepository;
      await tester.enterText(find.byType(TextField), 'Carlsen');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(repository.searchQueries, isEmpty);
      expect(find.byType(DesktopAccessLockedSurface), findsOneWidget);
      expect(find.byType(DesktopPaywallView), findsNothing);

      subscription.set(premium());
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();
      expect(repository.searchQueries, ['Carlsen']);
      expect(find.byType(DesktopAccessLockedSurface), findsNothing);
    });

    testWidgets('search while denied renders a locked state, not no-match', (
      tester,
    ) async {
      final subscription = await pumpGuardedPane(tester, initial: premium());
      await tester.tap(find.text('Add player').first);
      await tester.pumpAndSettle();

      subscription.set(SubscriptionState());
      await tester.pump();
      await tester.enterText(find.byType(TextField).last, 'Carlsen');
      await tester.pumpAndSettle();

      expect(find.byType(DesktopAccessLockedSurface), findsOneWidget);
      expect(find.text('No ChessEver match'), findsNothing);
      expect(
        find.byType(DesktopPaywallView),
        findsNothing,
        reason: 'rendering the lock never opens the paywall',
      );

      await tester.tap(find.text('See Premium'));
      await tester.pumpAndSettle();
      expect(find.byType(DesktopPaywallView), findsOneWidget);
      expectNoToast(tester);
    });

    testWidgets('the dialog lock follows membership and clears in place', (
      tester,
    ) async {
      final subscription = await pumpGuardedPane(tester, initial: premium());
      await tester.tap(find.text('Add player').first);
      await tester.pumpAndSettle();

      subscription.set(SubscriptionState());
      await tester.pump();
      await tester.enterText(find.byType(TextField).last, 'Carlsen');
      await tester.pumpAndSettle();
      expect(
        find.text('Adding preparation targets is Premium'),
        findsOneWidget,
      );

      VoidCallback? manualAdd() =>
          tester
              .widget<DesktopDialogButton>(
                find.widgetWithText(
                  DesktopDialogButton,
                  'Create manual player',
                ),
              )
              .onPress;
      expect(manualAdd(), isNull);

      // The membership lookup fails: the same lock turns into Retry.
      subscription.set(SubscriptionState(error: 'offline'));
      await tester.pumpAndSettle();
      expect(find.text('Membership could not be verified'), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);

      // Retry or a verified purchase lands while the dialog stays open.
      subscription.set(premium());
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();

      expect(find.byType(DesktopAccessLockedSurface), findsNothing);
      expect(find.text('Membership could not be verified'), findsNothing);
      expect(
        find.text('No ChessEver match'),
        findsOneWidget,
        reason: 'the typed query runs again once it is admitted',
      );
      expect(manualAdd(), isNotNull);
      expect(find.byType(DesktopPaywallView), findsNothing);
      expectNoToast(tester);
      expect(tester.takeException(), isNull);
    });
  });
}

Future<void> _expectOnlineAccountConnects(
  WidgetTester tester, {
  required int sourceButtonIndex,
  required String username,
}) async {
  final repository = _PaneFakePlayerWorkspaceRepository();
  await _pumpAndConnectOnlineAccount(
    tester,
    repository: repository,
    sourceButtonIndex: sourceButtonIndex,
    username: username,
  );

  expect(find.text(username), findsWidgets);
  expect(tester.takeException(), isNull);
}

Future<void> _expectOnlineDownloadShowsProgress(
  WidgetTester tester, {
  required int sourceButtonIndex,
  required String username,
  required String expectedProgressMessage,
}) async {
  final repository =
      _PaneFakePlayerWorkspaceRepository()..holdNextOnlineDownload();
  await _pumpAndConnectOnlineAccount(
    tester,
    repository: repository,
    sourceButtonIndex: sourceButtonIndex,
    username: username,
  );

  await tester.tap(find.text('Download games').first);
  await tester.pumpAndSettle();
  await tester.tap(
    find.widgetWithText(DesktopToolbarPillButton, 'Download games').last,
  );
  await tester.pump(const Duration(milliseconds: 250));
  await repository.onlineDownloadStarted.future.timeout(
    const Duration(seconds: 5),
  );
  await tester.pump();

  expect(find.text(expectedProgressMessage), findsWidgets);
  expect(find.text('23%'), findsWidgets);
  expect(tester.takeException(), isNull);

  repository.finishOnlineDownload();
  await repository.onlineImportFinished.future.timeout(
    const Duration(seconds: 5),
  );
  await tester.pump(const Duration(milliseconds: 250));
  expect(tester.takeException(), isNull);
}

Future<void> _pumpAndConnectOnlineAccount(
  WidgetTester tester, {
  required _PaneFakePlayerWorkspaceRepository repository,
  required int sourceButtonIndex,
  required String username,
}) async {
  await tester.binding.setSurfaceSize(const Size(1200, 800));
  addTearDown(() async {
    await tester.binding.setSurfaceSize(null);
  });

  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        ...desktopPremiumTestOverrides,
        playerWorkspaceRepositoryProvider.overrideWithValue(repository),
        _playerWorkspaceOverride(repository),
      ],
      child: const MaterialApp(
        home: SizedBox(width: 1200, height: 800, child: PlayerWorkspacePane()),
      ),
    ),
  );

  await tester.pumpAndSettle();
  expect(tester.takeException(), isNull);
  expect(find.text('Prep Target'), findsOneWidget);

  await tester.tap(find.text('Prep Target').first);
  await tester.pumpAndSettle();
  expect(tester.takeException(), isNull);

  await tester.tap(find.text('Add account').at(sourceButtonIndex));
  await tester.pumpAndSettle();
  expect(tester.takeException(), isNull);

  await tester.enterText(find.byType(TextField), username);
  await tester.pump();
  expect(tester.takeException(), isNull);

  await tester.tap(find.text('Search').last);
  await tester.pumpAndSettle();
  expect(tester.takeException(), isNull);

  await tester.tap(find.text('Add 1 username'));
  await tester.pumpAndSettle();
}

Future<void> _pumpPlayerLibrary(
  WidgetTester tester,
  _PaneFakePlayerWorkspaceRepository repository,
) async {
  await tester.binding.setSurfaceSize(const Size(1200, 800));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        ...desktopPremiumTestOverrides,
        playerWorkspaceRepositoryProvider.overrideWithValue(repository),
        _playerWorkspaceOverride(repository),
      ],
      child: const MaterialApp(home: PlayerWorkspacePane()),
    ),
  );
  await tester.pumpAndSettle();
}

Override _guardedPlayerWorkspaceOverride(
  _PaneFakePlayerWorkspaceRepository repository,
) {
  return playerWorkspaceProvider.overrideWith(
    (ref) => PlayerWorkspaceNotifier(
      accessGuard:
          (action, {required interactive}) => admitDesktopAction(
            ref.container,
            DesktopAccessContext(
              feature: DesktopFeature.prepare,
              action: action,
              origin: DesktopDiscoveryOrigin.localFile,
            ),
            surface: 'test_prepare',
            interactive: interactive,
          ),
      workspaceRepository: repository,
      gamebaseRepository: ref.watch(gamebaseRepositoryProvider),
      localRepository: ref.watch(localChessDatabaseRepositoryProvider),
    ),
  );
}

class _FlippableSubscription extends SubscriptionNotifier {
  _FlippableSubscription(super.initialState) : super.stub();

  void set(SubscriptionState next) => state = next;
}

Override _playerWorkspaceOverride(
  _PaneFakePlayerWorkspaceRepository repository,
) {
  return playerWorkspaceProvider.overrideWith(
    (ref) => PlayerWorkspaceNotifier(
      workspaceRepository: repository,
      gamebaseRepository: ref.watch(gamebaseRepositoryProvider),
      localRepository: ref.watch(localChessDatabaseRepositoryProvider),
    ),
  );
}

class _ResponsiveTestHost extends StatelessWidget {
  const _ResponsiveTestHost({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    ResponsiveHelper.init(context);
    return child;
  }
}

class _PaneFakePlayerWorkspaceRepository extends PlayerWorkspaceRepository {
  _PaneFakePlayerWorkspaceRepository({
    PlayerWorkspaceSnapshot? snapshot,
    this.chessEverSearchResults = const <GamebasePlayer>[],
    this.searchOverride,
    this.combinedRebuildPath = '/tmp/combined.pgn',
    this.lichessDownloadMessage = 'Receiving Lichess games: 21 of about 42...',
    this.lichessDownloadProgress = 0.5,
  }) : snapshot =
           snapshot ??
           const PlayerWorkspaceSnapshot(
             players: [
               PlayerWorkspacePlayer(
                 id: 'manual-1',
                 displayName: 'Prep Target',
                 createdAtMs: 1,
               ),
             ],
           );

  PlayerWorkspaceSnapshot snapshot;
  final List<GamebasePlayer> chessEverSearchResults;
  final Future<List<GamebasePlayer>> Function(String)? searchOverride;
  final String combinedRebuildPath;
  final String lichessDownloadMessage;
  final double? lichessDownloadProgress;
  final fideLookupRequests = <String>[];
  final searchQueries = <String>[];
  Future<void>? beforeNextSave;
  Completer<void> onlineDownloadStarted = Completer<void>();
  Completer<void> onlineImportFinished = Completer<void>();
  Completer<void> combinedRebuildStarted = Completer<void>();
  Completer<void>? _finishOnlineDownload;
  Completer<void>? _finishCombinedRebuild;
  int combinedRebuildCalls = 0;

  void holdNextOnlineDownload() {
    onlineDownloadStarted = Completer<void>();
    onlineImportFinished = Completer<void>();
    _finishOnlineDownload = Completer<void>();
  }

  void finishOnlineDownload() {
    _finishOnlineDownload?.complete();
    _finishOnlineDownload = null;
  }

  void holdCombinedRebuild() {
    combinedRebuildStarted = Completer<void>();
    _finishCombinedRebuild = Completer<void>();
  }

  void finishCombinedRebuild() {
    _finishCombinedRebuild?.complete();
    _finishCombinedRebuild = null;
  }

  @override
  Future<PlayerWorkspaceSnapshot> loadSnapshot() async => snapshot;

  @override
  Future<void> saveSnapshot(PlayerWorkspaceSnapshot snapshot) async {
    final wait = beforeNextSave;
    beforeNextSave = null;
    if (wait != null) await wait;
    this.snapshot = snapshot;
  }

  @override
  Future<List<GamebasePlayer>> searchChessEverPlayers(
    GamebaseRepository repository,
    String query,
  ) async {
    searchQueries.add(query);
    final search = searchOverride;
    return search == null ? chessEverSearchResults : await search(query);
  }

  @override
  Future<GamebasePlayer?> findChessEverPlayerByFideId(
    GamebaseRepository repository,
    String fideId,
  ) async {
    fideLookupRequests.add(fideId);
    for (final player in chessEverSearchResults) {
      if (player.fideId.trim() == fideId.trim()) return player;
    }
    return null;
  }

  @override
  Future<PlayerWorkspaceAccount> fetchLichessAccount(String username) async {
    return PlayerWorkspaceAccount(
      source: PlayerWorkspaceSource.lichess,
      username: username.trim(),
      displayName: username.trim(),
      availableGameCount: 42,
      ratings: const {'Blitz': 3200},
    );
  }

  @override
  Future<PlayerWorkspaceAccount> fetchChessComAccount(String username) async {
    return PlayerWorkspaceAccount(
      source: PlayerWorkspaceSource.chesscom,
      username: username.trim(),
      displayName: username.trim(),
      availableGameCount: 84,
      ratings: const {'Blitz': 3300},
    );
  }

  @override
  Future<PlayerWorkspaceDownloadedPgn> downloadLichessGames({
    required String username,
    int? sinceMs,
    PlayerDownloadPreferences preferences = const PlayerDownloadPreferences(),
    bool forceRefresh = false,
    int? expectedGameCount,
    PlayerWorkspaceProgress? onProgress,
    OperationCancellationToken? cancellationToken,
  }) {
    expect(expectedGameCount, 42);
    return _downloadOnlineGames(
      source: PlayerWorkspaceSource.lichess,
      message: lichessDownloadMessage,
      progress: lichessDownloadProgress,
      username: username,
      onProgress: onProgress,
    );
  }

  @override
  Future<PlayerWorkspaceDownloadedPgn> downloadChessComGames({
    required String username,
    int? sinceMs,
    PlayerDownloadPreferences preferences = const PlayerDownloadPreferences(),
    bool forceRefresh = false,
    PlayerWorkspaceProgress? onProgress,
    OperationCancellationToken? cancellationToken,
  }) {
    return _downloadOnlineGames(
      source: PlayerWorkspaceSource.chesscom,
      message: 'Chess.com: 1/2 archives done; 42 games received...',
      username: username,
      onProgress: onProgress,
    );
  }

  @override
  Future<PlayerWorkspaceDownloadedPgn> downloadChessEverGames({
    required GamebaseRepository repository,
    required String playerId,
    String? fideId,
    DateTime? sinceDate,
    int? expectedGameCount,
    PlayerWorkspaceProgress? onProgress,
    OperationCancellationToken? cancellationToken,
  }) {
    return _downloadOnlineGames(
      source: PlayerWorkspaceSource.chessever,
      message: 'Downloading ChessEver games...',
      username: 'GM Vasif Durarbayli',
      onProgress: onProgress,
    );
  }

  Future<PlayerWorkspaceDownloadedPgn> _downloadOnlineGames({
    required PlayerWorkspaceSource source,
    required String message,
    required String username,
    double? progress = 0.5,
    PlayerWorkspaceProgress? onProgress,
  }) async {
    onProgress?.call(message, progress);
    if (!onlineDownloadStarted.isCompleted) {
      onlineDownloadStarted.complete();
    }
    final completer = _finishOnlineDownload;
    if (completer != null) await completer.future;
    return PlayerWorkspaceDownloadedPgn(
      source: source,
      pgn: _paneTestPgn(username),
      gameCount: 1,
    );
  }

  @override
  Future<String> sourcePgnPath({
    required String playerId,
    String? playerName,
    String? fideId,
    required PlayerWorkspaceSource source,
    String? username,
  }) async {
    return '/tmp/${source.storageKey}-${username ?? 'source'}.pgn';
  }

  @override
  Future<PlayerWorkspaceImportResult> mergeIntoLocalDatabase({
    required LocalChessDatabaseRepository localRepository,
    required String path,
    required String sourceLabel,
    required String pgn,
    required Iterable<String> playerAliases,
    String? playerFideId,
    bool replaceExisting = false,
    bool invalidateExistingCache = false,
    PlayerWorkspaceProgress? onProgress,
    OperationCancellationToken? cancellationToken,
  }) async {
    onProgress?.call('Importing $sourceLabel...', 0.75);
    return PlayerWorkspaceImportResult(
      path: path,
      stats: const PlayerWorkspaceImportStats(gameCount: 1, newGameCount: 1),
    );
  }

  @override
  Future<PlayerWorkspaceImportResult> rebuildCombinedDatabase({
    required LocalChessDatabaseRepository localRepository,
    required String playerId,
    required String playerName,
    String? playerFideId,
    required Iterable<String> sourcePaths,
    Iterable<PlayerWorkspaceCombinedSource> sources =
        const <PlayerWorkspaceCombinedSource>[],
    required Iterable<String> playerAliases,
    bool invalidateExistingCache = false,
    PlayerWorkspaceProgress? onProgress,
    OperationCancellationToken? cancellationToken,
  }) async {
    combinedRebuildCalls++;
    onProgress?.call('Combining and deduplicating games...', 1);
    if (!onlineImportFinished.isCompleted) {
      onlineImportFinished.complete();
    }
    if (!combinedRebuildStarted.isCompleted) {
      combinedRebuildStarted.complete();
    }
    final completer = _finishCombinedRebuild;
    if (completer != null) await completer.future;
    cancellationToken?.throwIfCanceled();
    return PlayerWorkspaceImportResult(
      path: combinedRebuildPath,
      stats: const PlayerWorkspaceImportStats(gameCount: 1),
    );
  }
}

class _PaneFakeLocalChessDatabaseRepository
    extends LocalChessDatabaseRepository {
  _PaneFakeLocalChessDatabaseRepository(this.indexes)
    : super(database: () async => throw StateError('unused test database'));

  final Map<String, PlayerOpeningTreeIndex> indexes;

  @override
  PlayerOpeningTreeIndex? loadCompactOpeningTreeIndexForDatabase({
    required String databasePath,
  }) => indexes[databasePath];

  @override
  Future<PlayerOpeningTreeIndex?> loadOpeningTreeIndexForDatabase({
    required String databasePath,
  }) async => indexes[databasePath];

  @override
  Future<LocalChessFileNode?> loadFreshFileNode(
    String path, {
    required String rootPath,
    LocalChessScanProgressSink? onProgress,
  }) async {
    final index = indexes[path];
    if (index == null) return null;
    return LocalChessFileNode(
      name: path.split('/').last,
      path: path,
      relativePath: path,
      extension: '.pgn',
      status: LocalChessFileStatus.parsed,
      games: const <LocalChessGame>[],
      gameCount: index.downloadedGameCount,
      sizeBytes: 1,
      modifiedAt: DateTime.fromMillisecondsSinceEpoch(1),
      openingTreeIndex: index,
    );
  }
}

class _PaneMemoryAppDatabase implements AppDatabase {
  final Map<String, Object?> _values = <String, Object?>{};

  @override
  Future<T?> getJson<T>(String key) async => _values[key] as T?;

  @override
  Future<void> setJson(String key, Object value) async {
    _values[key] = value;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _PaneMutableTreeLocalChessDatabaseRepository
    extends LocalChessDatabaseRepository {
  _PaneMutableTreeLocalChessDatabaseRepository(this.gameCountsByPath)
    : super(database: () async => throw StateError('unused test database'));

  final Map<String, int> gameCountsByPath;
  final Map<String, PlayerOpeningTreeIndex> indexes = {};
  Completer<void>? _finishTreeBuild;
  bool treeBuildCanceled = false;

  void holdTreeBuild() {
    _finishTreeBuild = Completer<void>();
  }

  @override
  PlayerOpeningTreeIndex? loadCompactOpeningTreeIndexForDatabase({
    required String databasePath,
  }) => indexes[databasePath];

  @override
  Future<LocalChessDatabaseResultStats> localDatabaseResultStats({
    required String databasePath,
    required Iterable<String> playerAliases,
    String? playerFideId,
    bool preferDirectDatabase = false,
  }) async {
    return LocalChessDatabaseResultStats(
      gameCount: gameCountsByPath[databasePath] ?? 0,
      winCount: 0,
      drawCount: 0,
      lossCount: 0,
    );
  }

  @override
  Future<LocalChessSource?> loadFreshSource(
    List<String> paths, {
    String? sourceLabel,
    LocalChessScanProgressSink? onProgress,
  }) async {
    if (paths.isEmpty) return null;
    final cleanPaths = paths
        .map((path) => path.trim())
        .where((path) => path.isNotEmpty)
        .toList(growable: false);
    if (cleanPaths.isEmpty) return null;
    final rootPath =
        cleanPaths.length == 1
            ? File(cleanPaths.single).parent.path
            : Directory.systemTemp.path;
    return LocalChessSource(
      id: 'pane-source:${cleanPaths.join('|')}',
      label: sourceLabel ?? 'Pane source',
      paths: cleanPaths,
      rootPath: rootPath,
      scannedAt: DateTime.fromMillisecondsSinceEpoch(1),
      root: LocalChessFolderNode.fromChildren(
        name: sourceLabel ?? 'Pane source',
        path: rootPath,
        relativePath: '',
        children: [
          for (final path in cleanPaths) _fileNode(path, rootPath: rootPath),
        ],
      ),
    );
  }

  @override
  Future<LocalChessFileNode?> loadFreshFileNode(
    String path, {
    required String rootPath,
    LocalChessScanProgressSink? onProgress,
  }) async {
    final clean = path.trim();
    if (!gameCountsByPath.containsKey(clean)) return null;
    return _fileNode(clean, rootPath: rootPath);
  }

  @override
  Future<LocalChessOpeningTreeRebuildResult?> rebuildOpeningTreeFromPgnFile({
    required String databasePath,
    LocalChessScanProgressSink? onProgress,
    OperationCancellationToken? cancellationToken,
  }) async {
    final clean = databasePath.trim();
    final gameCount = gameCountsByPath[clean];
    if (gameCount == null) return null;
    onProgress?.call(
      LocalChessScanProgress(fraction: 0.5, message: 'Building tree...'),
    );
    final finish = _finishTreeBuild;
    if (finish != null) {
      final canceled = Completer<void>();
      final removeListener =
          cancellationToken?.addListener(() {
            treeBuildCanceled = true;
            if (!canceled.isCompleted) canceled.complete();
          }) ??
          () {};
      await Future.any(<Future<void>>[finish.future, canceled.future]);
      removeListener();
      cancellationToken?.throwIfCanceled();
    }
    final index = _paneTreeIndex(path: clean, gameCount: gameCount);
    indexes[clean] = index;
    onProgress?.call(
      LocalChessScanProgress(fraction: 1, message: 'Tree ready.'),
    );
    return LocalChessOpeningTreeRebuildResult(index: index, skippedGames: 0);
  }

  LocalChessFileNode _fileNode(String path, {required String rootPath}) {
    return LocalChessFileNode(
      name: path.split('/').last,
      path: path,
      relativePath: path == rootPath ? path.split('/').last : path,
      extension: '.pgn',
      status: LocalChessFileStatus.parsed,
      games: const <LocalChessGame>[],
      gameCount: gameCountsByPath[path] ?? 0,
      sizeBytes: 1,
      modifiedAt: DateTime.fromMillisecondsSinceEpoch(1),
      openingTreeIndex: indexes[path],
    );
  }
}

PlayerOpeningTreeIndex _paneTreeIndex({
  required String path,
  required int gameCount,
}) {
  return PlayerOpeningTreeIndex(
    treeId: 'local:$path',
    playerId: path,
    maxPly: 50,
    rootNodeId: 0,
    generatedAt: DateTime.fromMillisecondsSinceEpoch(1),
    nodesById: const <int, PlayerOpeningTreeNode>{},
    nodesByFenKey: const <String, PlayerOpeningTreeNode>{},
    gamesByFen: const <String, List<PlayerOpeningTreeGameRef>>{},
    gameRowsById: const <String, Map<String, dynamic>>{},
    persistedPositionCount: 1,
    persistedGameCount: gameCount,
  );
}

String _paneTestPgn(String username) {
  return '''
[Event "Pane progress test"]
[Site "https://lichess.org/test"]
[Date "2026.07.07"]
[White "$username"]
[Black "Opponent"]
[Result "1-0"]

1. e4 e5 1-0
''';
}
