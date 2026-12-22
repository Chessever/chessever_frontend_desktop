import 'package:chessever/desktop/services/store_ratings.dart';
import 'dart:async';

import 'package:chessever/desktop/models/player_workspace_models.dart';
import 'package:chessever/desktop/models/player_download_preferences.dart';
import 'package:chessever/desktop/panes/player_workspace_pane.dart';
import 'package:chessever/desktop/services/local_chess_database_repository.dart';
import 'package:chessever/desktop/services/operation_cancellation.dart';
import 'package:chessever/desktop/services/player_workspace_repository.dart';
import 'package:chessever/desktop/state/player_workspace.dart';
import 'package:chessever/repository/gamebase/gamebase_repository.dart';
import 'package:chessever/screens/gamebase/models/models.dart';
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
import 'package:chessever/desktop/widgets/desktop_paywall_dialog.dart';
import 'package:chessever/revenue_cat_service/subscribe_state.dart';
import 'package:forui/forui.dart';
import 'package:chessever/desktop/widgets/paywall/premium_showcase.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadPremiumSerif);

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
          // The paywall reads the stores' ratings over the network.
          storeRatingsProvider.overrideWith(
            (_) async => (ios: null, android: null),
          ),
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
          // The paywall reads the stores' ratings over the network.
          storeRatingsProvider.overrideWith(
            (_) async => (ios: null, android: null),
          ),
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
    await tester.tap(find.text('Accounts'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('connect-lichess')));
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
            // The paywall reads the stores' ratings over the network.
            storeRatingsProvider.overrideWith(
              (_) async => (ios: null, android: null),
            ),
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

    testWidgets(
      'library fallback respects membership without opening a paywall',
      (tester) async {
        final subscription = await pumpGuardedPane(
          tester,
          initial: SubscriptionState(),
        );
        final container = ProviderScope.containerOf(
          tester.element(find.byType(PlayerWorkspacePane)),
          listen: false,
        );
        final repository =
            container.read(playerWorkspaceRepositoryProvider)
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
      },
    );
  });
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
        // The paywall reads the stores' ratings over the network.
        storeRatingsProvider.overrideWith(
          (_) async => (ios: null, android: null),
        ),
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
