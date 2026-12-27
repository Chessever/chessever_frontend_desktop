import 'dart:async';

import 'package:chessever/desktop/auth/desktop_access_admission.dart';
import 'package:chessever/desktop/auth/desktop_access_context.dart';
import 'package:chessever/desktop/auth/desktop_access_decision.dart';
import 'package:chessever/desktop/auth/desktop_access_policy.dart';
import 'package:chessever/desktop/auth/web_prep_access.dart';
import 'package:chessever/desktop/auth/web_pgn_access.dart';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:path/path.dart' as p;

import 'package:chessever/desktop/models/player_source_label.dart';
import 'package:chessever/desktop/models/player_workspace_models.dart';
import 'package:chessever/desktop/models/player_download_preferences.dart';
import 'package:chessever/desktop/services/local_chess_database_repository.dart';
import 'package:chessever/desktop/services/local_chess_diagnostics.dart';
import 'package:chessever/desktop/services/local_chess_file_scanner.dart';
import 'package:chessever/desktop/services/import_jobs/import_job_model.dart';
import 'package:chessever/desktop/services/operation_cancellation.dart';
import 'package:chessever/desktop/services/import_jobs/import_storage_flush.dart';
import 'package:chessever/desktop/services/player_import_reporter.dart';
import 'package:chessever/desktop/services/error_reporter.dart';
import 'package:chessever/desktop/services/player_workspace_repository.dart';
import 'package:chessever/desktop/state/desktop_tabs.dart';
import 'package:chessever/desktop/state/local_library_registry.dart';
import 'package:chessever/repository/gamebase/gamebase_repository.dart';
import 'package:chessever/screens/gamebase/models/models.dart';
import 'package:chessever/utils/host_platform.dart';

const double _standardDownloadPhaseSpan = 0.45;
const double _standardImportPhaseStart = 0.45;
const double _standardImportPhaseSpan = 0.50;
const double _chessEverDownloadPhaseSpan = 0.40;
const double _chessEverImportPhaseStart = 0.40;
const double _chessEverImportPhaseSpan = 0.55;
const Duration _downloadedStatsRepairTimeout = Duration(seconds: 8);
const Duration _playerCleanupQuietPeriod = Duration(milliseconds: 250);

@immutable
class PlayerWorkspaceState {
  const PlayerWorkspaceState({
    this.players = const <PlayerWorkspacePlayer>[],
    this.selectedPlayerId,
    this.isLoading = false,
    this.error,
    this.operations = const <String, PlayerWorkspaceOperation>{},
  });

  final List<PlayerWorkspacePlayer> players;
  final String? selectedPlayerId;
  final bool isLoading;
  final String? error;
  final Map<String, PlayerWorkspaceOperation> operations;

  PlayerWorkspacePlayer? get selectedPlayer {
    final id = selectedPlayerId;
    if (id == null) return null;
    for (final player in players) {
      if (player.id == id) return player;
    }
    return null;
  }

  /// Returns the canonical workspace for [fideId]. FIDE identity is the
  /// stable join between rankings/profile surfaces and the Players workspace;
  /// names are deliberately not used as a fallback here.
  PlayerWorkspacePlayer? playerForFideId(String? fideId) {
    final normalized = _normalizedPlayerFideId(fideId);
    if (normalized == null) return null;
    for (final player in players) {
      if (_normalizedPlayerFideId(player.fideId) == normalized) return player;
    }
    return null;
  }

  PlayerWorkspaceState copyWith({
    List<PlayerWorkspacePlayer>? players,
    String? selectedPlayerId,
    bool clearSelectedPlayerId = false,
    bool? isLoading,
    String? error,
    bool clearError = false,
    Map<String, PlayerWorkspaceOperation>? operations,
  }) {
    return PlayerWorkspaceState(
      players: players ?? this.players,
      selectedPlayerId:
          clearSelectedPlayerId
              ? null
              : (selectedPlayerId ?? this.selectedPlayerId),
      isLoading: isLoading ?? this.isLoading,
      error: clearError ? null : (error ?? this.error),
      operations: operations ?? this.operations,
    );
  }
}

final playerWorkspaceRepositoryProvider = Provider<PlayerWorkspaceRepository>(
  (ref) => PlayerWorkspaceRepository(
    gamebaseRepository: ref.watch(gamebaseRepositoryProvider),
  ),
);

/// The player each Players tab should reveal, keyed by [DesktopTab.id].
///
/// The workspace's persisted selection remains the operation target, while
/// this map lets a newly opened tab render the requested player on its first
/// frame and keeps multiple desktop tabs pointed at their own player.
final playerWorkspacePlayerByTabIdProvider = StateProvider<Map<String, String>>(
  (_) => const <String, String>{},
);

const String _playerWorkspaceRoutePrefix = 'player-workspace:';

String playerWorkspaceRouteSubtitle(String playerId) {
  return '$_playerWorkspaceRoutePrefix${playerId.trim()}';
}

String? playerWorkspacePlayerIdFromTab(DesktopTab? tab) {
  if (tab == null || tab.kind != TabKind.players) return null;
  final subtitle = tab.subtitle;
  if (subtitle == null || !subtitle.startsWith(_playerWorkspaceRoutePrefix)) {
    return null;
  }
  final playerId =
      subtitle.substring(_playerWorkspaceRoutePrefix.length).trim();
  return playerId.isEmpty ? null : playerId;
}

/// The app tab's title while it shows [player].
String playerWorkspaceTabTitle(PlayerWorkspacePlayer player) {
  final name = player.displayName.trim();
  return name.isEmpty ? TabKind.players.defaultTitle : name;
}

/// Opens a Players tab for [player], optionally focusing it. When
/// [reuseExisting] is true, a tab already hosting this workspace is reused.
String openPlayerWorkspaceTab(
  WidgetRef ref,
  PlayerWorkspacePlayer player, {
  bool focus = true,
  bool reuseExisting = true,
}) {
  return openPlayerWorkspaceTabFromContainer(
    ProviderScope.containerOf(ref.context, listen: false),
    player,
    focus: focus,
    reuseExisting: reuseExisting,
  );
}

String openPlayerWorkspaceTabFromContainer(
  ProviderContainer container,
  PlayerWorkspacePlayer player, {
  bool focus = true,
  bool reuseExisting = true,
}) {
  final tabs = container.read(desktopTabsProvider);
  final playerByTab = container.read(playerWorkspacePlayerByTabIdProvider);
  final tabsNotifier = container.read(desktopTabsProvider.notifier);

  String? existingTabId;
  if (reuseExisting) {
    for (final entry in playerByTab.entries) {
      if (entry.value != player.id) continue;
      for (final tab in tabs.tabs) {
        if (tab.id == entry.key && tab.kind == TabKind.players) {
          existingTabId = entry.key;
          break;
        }
      }
      if (existingTabId != null) break;
    }
    // A tab restored from an earlier session knows its player by route only.
    existingTabId ??=
        tabs.tabs
            .where((tab) => playerWorkspacePlayerIdFromTab(tab) == player.id)
            .firstOrNull
            ?.id;
  }

  final title = playerWorkspaceTabTitle(player);
  final routeSubtitle = playerWorkspaceRouteSubtitle(player.id);
  final String tabId;
  if (existingTabId != null) {
    tabId = existingTabId;
    tabsNotifier.rename(tabId, title: title, subtitle: routeSubtitle);
    if (focus) tabsNotifier.activate(tabId);
  } else {
    tabId = tabsNotifier.open(
      TabKind.players,
      title: title,
      subtitle: routeSubtitle,
      reuseExisting: false,
      focus: focus,
    );
  }

  container
      .read(playerWorkspacePlayerByTabIdProvider.notifier)
      .update((current) => <String, String>{...current, tabId: player.id});
  return tabId;
}

typedef PlayerWorkspaceLocalDatabaseRegistrar =
    Future<void> Function(
      List<String> paths, {
      required Map<String, LocalLibraryEntryMetadata> metadataByPath,
    });

typedef PlayerWorkspaceLocalDatabaseUnregistrar =
    Future<void> Function(String path);

typedef PlayerWorkspaceLocalDatabasePlayerUnregistrar =
    Future<void> Function(String playerId, {required Iterable<String> paths});

final playerWorkspaceProvider = StateNotifierProvider<
  PlayerWorkspaceNotifier,
  PlayerWorkspaceState
>((ref) {
  return PlayerWorkspaceNotifier(
    capacityGuard:
        (player, {required ownProfile}) =>
            admitWebPrepCapacity(ref.container, player, ownProfile: ownProfile),
    pgnImportGuard: () => requireWebPgnImport(ref.container),
    // Explicit create/source/compute actions present the decision in the
    // window that owns this container; implicit load-time work asks
    // silently and simply skips.
    accessGuard:
        (action, {required interactive}) => admitDesktopAction(
          ref.container,
          DesktopAccessContext(
            feature: DesktopFeature.prepare,
            action: action,
            origin: DesktopDiscoveryOrigin.localFile,
          ),
          surface: 'prepare_${action.name}',
          interactive: interactive,
        ),
    workspaceRepository: ref.watch(playerWorkspaceRepositoryProvider),
    gamebaseRepository: ref.watch(gamebaseRepositoryProvider),
    localRepository: ref.watch(localChessDatabaseRepositoryProvider),
    localDatabaseRegistrar:
        (paths, {required metadataByPath}) => ref
            .read(localLibraryRegistryProvider.notifier)
            .registerAll(paths, metadataByPath: metadataByPath),
    localDatabaseUnregistrar:
        (path) =>
            ref.read(localLibraryRegistryProvider.notifier).unregister(path),
    localDatabasePlayerUnregistrar:
        (playerId, {required paths}) => ref
            .read(localLibraryRegistryProvider.notifier)
            .unregisterPlayerWorkspace(playerId, paths: paths),
  );
});

class _PlayerWorkspaceOperationScope {
  _PlayerWorkspaceOperationScope({
    required this.playerId,
    required this.key,
    required this.token,
  });

  final String playerId;
  final String key;
  final OperationCancellationToken token;
  final done = Completer<void>();

  void cancel() => token.cancel();

  void complete() {
    if (!done.isCompleted) done.complete();
  }
}

/// Prepare admission for one action. Returns whether it may proceed; when
/// [interactive], a denial has already been presented to the user.
typedef PlayerWorkspaceAccessGuard =
    bool Function(DesktopAction action, {required bool interactive});

typedef PlayerWorkspaceCapacityGuard =
    bool Function(PlayerWorkspacePlayer player, {required bool ownProfile});

/// The line the Players pane shows when the workspace cannot be read.
///
/// In the browser the cause is usually storage the page cannot open (the
/// SQLite module did not load, private mode, blocked site data), never
/// something the reader can act on from the exception text, so the
/// exception goes to [ErrorReporter] and the pane gets plain copy. The
/// desktop apps keep their existing message.
@visibleForTesting
String playerWorkspaceLoadErrorText(
  Object error, {
  StackTrace? stackTrace,
  bool web = kIsWeb,
}) {
  if (!web) return 'Could not load Player workspace: $error';
  ErrorReporter.report(
    error,
    stackTrace: stackTrace,
    tag: 'web.player_workspace.load',
  );
  return "Your prep profiles couldn't be opened in this browser. "
      'Reload the page to try again.';
}

class PlayerWorkspaceNotifier extends StateNotifier<PlayerWorkspaceState> {
  PlayerWorkspaceNotifier({
    PlayerWorkspaceAccessGuard? accessGuard,
    PlayerWorkspaceCapacityGuard? capacityGuard,
    Future<bool> Function()? pgnImportGuard,
    required PlayerWorkspaceRepository workspaceRepository,
    required GamebaseRepository gamebaseRepository,
    required LocalChessDatabaseRepository localRepository,
    PlayerWorkspaceLocalDatabaseRegistrar? localDatabaseRegistrar,
    PlayerWorkspaceLocalDatabaseUnregistrar? localDatabaseUnregistrar,
    PlayerWorkspaceLocalDatabasePlayerUnregistrar?
    localDatabasePlayerUnregistrar,
  }) : _accessGuard = accessGuard,
       _capacityGuard = capacityGuard,
       _pgnImportGuard = pgnImportGuard,
       _workspaceRepository = workspaceRepository,
       _gamebaseRepository = gamebaseRepository,
       _localRepository = localRepository,
       _localDatabaseRegistrar = localDatabaseRegistrar,
       _localDatabaseUnregistrar = localDatabaseUnregistrar,
       _localDatabasePlayerUnregistrar = localDatabasePlayerUnregistrar,
       super(const PlayerWorkspaceState(isLoading: true)) {
    _initialLoadFuture = load();
  }

  /// Null (tests, legacy hosts) admits everything. Prepare semantics:
  /// browsing the roster, rename, remove, export, cancel and recover are
  /// free; creating targets, acquiring sources and computed analysis are
  /// Premium. There is no whole-pane gate.
  final PlayerWorkspaceAccessGuard? _accessGuard;
  final PlayerWorkspaceCapacityGuard? _capacityGuard;
  final Future<bool> Function()? _pgnImportGuard;

  bool _admits(DesktopAction action, {bool interactive = true}) =>
      _accessGuard?.call(action, interactive: interactive) ?? true;

  /// Whether downloading games is allowed, asked without presenting a
  /// paywall: a resume the reader did not start must never open one (hub
  /// import-progress contract 2.1).
  bool get canDownloadSourcesQuietly =>
      _admits(DesktopAction.acquireSource, interactive: false);

  /// The app-level import jobs (`importJobsProvider`) attach here so a
  /// download outlives the pane that started it. Null in tests and in
  /// windows that do not own the jobs.
  PlayerImportReporter? importReporter;

  /// Operation key -> player id of the job row it reports to.
  final Map<String, String> _operationJobIds = <String, String>{};

  final PlayerWorkspaceRepository _workspaceRepository;
  final GamebaseRepository _gamebaseRepository;
  final LocalChessDatabaseRepository _localRepository;
  final PlayerWorkspaceLocalDatabaseRegistrar? _localDatabaseRegistrar;
  final PlayerWorkspaceLocalDatabaseUnregistrar? _localDatabaseUnregistrar;
  final PlayerWorkspaceLocalDatabasePlayerUnregistrar?
  _localDatabasePlayerUnregistrar;
  var _combinedRebuildGeneration = 0;
  final Set<String> _activeAccountSyncOperationKeys = <String>{};
  final Set<String> _pendingCombinedRebuildPlayerIds = <String>{};
  final Set<String> _canceledCombinedPreparationPlayerIds = <String>{};
  final Map<String, Future<void>> _combinedRebuildFutures =
      <String, Future<void>>{};
  // The map owns the operation currently allowed to update each UI slot. Keep
  // every superseded scope separately until its own finally block completes:
  // a canceled network/import operation may ignore cancellation for a while,
  // and player deletion must still wait for that older file owner.
  final Map<String, _PlayerWorkspaceOperationScope> _operationScopes =
      <String, _PlayerWorkspaceOperationScope>{};
  final Set<_PlayerWorkspaceOperationScope> _inFlightOperationScopes =
      <_PlayerWorkspaceOperationScope>{};
  final Set<String> _deletedPlayerIds = <String>{};
  final Map<String, PlayerWorkspacePlayer> _pendingPlayerDeletions =
      <String, PlayerWorkspacePlayer>{};
  final Map<String, Set<String>> _pendingPlayerDeletionExtraPaths =
      <String, Set<String>>{};
  final Map<String, LocalChessCacheDeletionLease> _playerCleanupCacheGuards =
      <String, LocalChessCacheDeletionLease>{};
  final Set<String> _scheduledPlayerCleanupIds = <String>{};
  late final Future<void> _initialLoadFuture;
  bool _rosterLoaded = false;
  Future<void> _playerCleanupQueue = Future<void>.value();
  Future<void> _snapshotWriteQueue = Future<void>.value();
  bool _isDrainingCombinedRebuilds = false;
  int _repairGeneration = 0;
  final List<Timer> _repairTimeoutTimers = <Timer>[];

  @override
  void dispose() {
    _repairGeneration++;
    for (final timer in _repairTimeoutTimers) {
      timer.cancel();
    }
    _repairTimeoutTimers.clear();
    for (final guard in _playerCleanupCacheGuards.values) {
      guard.release();
    }
    _playerCleanupCacheGuards.clear();
    unawaited(cancelAllOperations());
    super.dispose();
  }

  Future<void> cancelAllOperations({
    Duration timeout = const Duration(seconds: 8),
  }) {
    // Quitting pauses downloads (`paused/quit`) instead of cancelling them,
    // so they continue on the next launch.
    importReporter?.shuttingDown();
    final scopes = _inFlightOperationScopes.toList(growable: false);
    for (final scope in scopes) {
      scope.cancel();
    }
    _activeAccountSyncOperationKeys.clear();
    _pendingCombinedRebuildPlayerIds.clear();
    _canceledCombinedPreparationPlayerIds.clear();
    _combinedRebuildGeneration++;
    if (state.operations.isNotEmpty) {
      state = state.copyWith(
        operations: const <String, PlayerWorkspaceOperation>{},
      );
    }
    return _waitForScopes(scopes, timeout: timeout);
  }

  Future<void> cancelAccountOperation(
    PlayerWorkspaceAccount account, {
    String? playerId,
    Duration timeout = const Duration(seconds: 8),
  }) async {
    final player =
        playerId == null ? state.selectedPlayer : _playerById(playerId);
    if (player == null) return;
    final existing = _matchingAccount(player, account);
    if (existing == null) return;
    final operationKey = _accountOperationKey(existing);
    final scopes = _cancelOperation(operationKey);
    _activeAccountSyncOperationKeys.remove(operationKey);
    await _waitForScopes(scopes, timeout: timeout);
  }

  Future<void> load() async {
    state = state.copyWith(isLoading: true, clearError: true);
    try {
      final snapshot = await _workspaceRepository.loadSnapshot();
      if (!mounted) return;
      _pendingPlayerDeletions
        ..clear()
        ..addEntries(
          snapshot.pendingDeletions.map(
            (player) =>
                MapEntry<String, PlayerWorkspacePlayer>(player.id, player),
          ),
        );
      _pendingPlayerDeletionExtraPaths
        ..clear()
        ..addEntries(
          snapshot.pendingDeletionExtraPaths.entries.map(
            (entry) =>
                MapEntry<String, Set<String>>(entry.key, entry.value.toSet()),
          ),
        );
      _deletedPlayerIds.addAll(_pendingPlayerDeletions.keys);
      if (_pendingPlayerDeletions.isNotEmpty) {
        localChessLog.breadcrumb(
          'Player deletion cleanup resumed',
          category: 'player.delete',
          context: <String, Object?>{
            'pendingCount': _pendingPlayerDeletions.length,
          },
        );
      }
      state = PlayerWorkspaceState(
        players: snapshot.players,
        selectedPlayerId: snapshot.selectedPlayerId,
      );
      _rosterLoaded = true;
      for (final player in _pendingPlayerDeletions.values) {
        _schedulePlayerCleanup(
          player,
          const <_PlayerWorkspaceOperationScope>[],
        );
      }
      // Stats repair is computed analysis: a free user's load only reads what
      // is already on disk.
      if (_admits(DesktopAction.recompute, interactive: false)) {
        await _repairPersistedDownloadedStatsBestEffort();
        if (!mounted) return;
      }
      await _registerPlayersGeneratedDatabasesBestEffort(state.players);
      if (!mounted) return;
      await _rebuildSelectedCombinedIfStaleBestEffort();
    } catch (error, stackTrace) {
      // The pane (or its container) can be disposed while a load awaits disk
      // or network work; never write state after that.
      if (!mounted) return;
      state = state.copyWith(
        isLoading: false,
        error: playerWorkspaceLoadErrorText(error, stackTrace: stackTrace),
      );
    }
  }

  /// Denied => no query runs and the future fails with a typed denial, so the
  /// caller renders a locked state instead of a false "no results".
  Future<List<GamebasePlayer>> searchChessEverPlayers(String query) {
    if (!_admits(DesktopAction.create, interactive: false)) {
      return Future<List<GamebasePlayer>>.error(
        DesktopPremiumRequiredException(
          DesktopAccessReason.premiumPrepareTarget.code,
        ),
      );
    }
    return _workspaceRepository.searchChessEverPlayers(
      _gamebaseRepository,
      query,
    );
  }

  /// Adds a free-text prep target and returns its new player id so callers can
  /// open it and chain straight into connecting online usernames.
  Future<String> addManualPlayer(String name, {bool ownProfile = false}) async {
    await _initialLoadFuture;
    if (!_admits(DesktopAction.create)) {
      throw DesktopPremiumRequiredException(
        DesktopAccessReason.premiumPrepareTarget.code,
      );
    }
    final player = _workspaceRepository.manualPlayer(name);
    await _upsertPlayer(player, select: false, ownProfile: ownProfile);
    return player.id;
  }

  /// Adds a ChessEver-indexed player and returns its new player id (see
  /// [addManualPlayer]).
  Future<String> addChessEverPlayer(
    GamebasePlayer gamebasePlayer, {
    bool ownProfile = false,
  }) async {
    await _initialLoadFuture;
    if (!_admits(DesktopAction.create)) {
      throw DesktopPremiumRequiredException(
        DesktopAccessReason.premiumPrepareTarget.code,
      );
    }
    final existing = _canonicalChessEverPlayer(gamebasePlayer);
    if (existing != null) {
      await selectPlayer(existing.id);
      return existing.id;
    }
    final player = _workspaceRepository.playerFromChessEver(gamebasePlayer);
    await _upsertPlayer(player, select: false, ownProfile: ownProfile);
    return player.id;
  }

  /// Creates the own profile and its accounts in one admitted mutation.
  /// A rejected batch leaves no empty profile behind.
  Future<String> addOwnProfileWithAccounts(
    String name,
    List<PlayerWorkspaceAccount> accounts,
  ) async {
    await _initialLoadFuture;
    if (!_admits(DesktopAction.create) ||
        !_admits(DesktopAction.acquireSource)) {
      throw const DesktopPremiumRequiredException('prep_capacity');
    }
    var player = _workspaceRepository.manualPlayer(name);
    final identities = <String>{};
    for (final account in accounts) {
      if (!_isExternalPlayerAccountSource(account.source) ||
          !identities.add(account.identityKey)) {
        continue;
      }
      _ensureExternalAccountCanAttach(account, playerId: player.id);
      player = player.withAccount(account);
    }
    if (identities.isEmpty) {
      throw ArgumentError('Attach at least one account.');
    }
    await _upsertPlayer(player, select: true, ownProfile: true);
    return player.id;
  }

  /// Resolves and creates the canonical Players workspace for [fideId].
  ///
  /// This is the programmatic equivalent of searching ChessEver in the
  /// Add-player dialog and choosing the exact FIDE result. Repeated calls are
  /// idempotent because both the preflight and [addChessEverPlayer] deduplicate
  /// by FIDE ID. An existing FIDE-only workspace is upgraded by attaching its
  /// exact ChessEver source.
  Future<String> ensurePlayerWorkspaceByFideId(String fideId) async {
    if (!_admits(DesktopAction.create)) {
      throw DesktopPremiumRequiredException(
        DesktopAccessReason.premiumPrepareTarget.code,
      );
    }
    await _initialLoadFuture;
    final normalized = _normalizedPlayerFideId(fideId);
    if (normalized == null) {
      throw ArgumentError.value(fideId, 'fideId', 'A FIDE ID is required.');
    }

    final existing = state.playerForFideId(normalized);
    if (existing != null) {
      await selectPlayer(existing.id);
      if (existing.account(PlayerWorkspaceSource.chessever) != null) {
        return existing.id;
      }
    }

    final match = await _workspaceRepository.findChessEverPlayerByFideId(
      _gamebaseRepository,
      normalized,
    );
    if (match == null) {
      throw StateError('No ChessEver player was found for FIDE $normalized.');
    }
    final matchedFideId = _normalizedPlayerFideId(match.fideId);
    if (matchedFideId != normalized) {
      throw StateError(
        'ChessEver returned FIDE ${matchedFideId ?? 'unknown'} while '
        'building FIDE $normalized.',
      );
    }

    if (existing != null) {
      await connectChessEverPlayer(match);
      return existing.id;
    }

    final playerId = await addChessEverPlayer(match);
    await selectPlayer(playerId);
    return playerId;
  }

  /// Attaches one or more already-fetched external accounts (validated up front
  /// by the connect-usernames dialog) to the selected player in a single write.
  ///
  /// This is the batch counterpart to [connectExternalAccount]: the dialog
  /// verifies each username against Lichess/Chess.com as it is typed, so here we
  /// only append the confirmed accounts — no re-fetch, no per-error placeholder.
  /// Sources that can't carry a username ([PlayerWorkspaceSource.chessever],
  /// [PlayerWorkspaceSource.manual], [PlayerWorkspaceSource.combined]) are
  /// skipped. Returns how many accounts were attached.
  Future<int> attachFetchedAccounts(
    List<PlayerWorkspaceAccount> accounts,
  ) async {
    if (!_admits(DesktopAction.acquireSource)) return 0;
    if (accounts.isEmpty) return 0;
    final player = state.selectedPlayer;
    if (player == null) return 0;
    final latest = _latestPlayer(player);
    final knownIdentityKeys = <String>{
      for (final account in latest.allAccounts) account.identityKey,
    };
    final newAccounts = <PlayerWorkspaceAccount>[];
    for (final account in accounts) {
      if (!_isExternalPlayerAccountSource(account.source)) continue;
      _ensureExternalAccountCanAttach(account, playerId: latest.id);
      if (!knownIdentityKeys.add(account.identityKey)) continue;
      newAccounts.add(account);
    }
    if (newAccounts.isEmpty) return 0;
    var updated = latest;
    for (final account in newAccounts) {
      updated = updated.withAccount(account);
    }
    await _upsertPlayer(updated, select: true);
    return newAccounts.length;
  }

  Future<void> connectChessEverPlayer(GamebasePlayer gamebasePlayer) async {
    if (!_admits(DesktopAction.acquireSource)) return;
    final player = state.selectedPlayer;
    if (player == null) return;
    final lockedFideId = _normalizedPlayerFideId(player.fideId);
    final incomingFideId = _normalizedPlayerFideId(gamebasePlayer.fideId);
    if (lockedFideId != null && incomingFideId != lockedFideId) {
      throw StateError(
        'This player workspace is locked to FIDE $lockedFideId. '
        '${gamebasePlayer.titleAndName} has '
        '${incomingFideId == null ? 'no FIDE id' : 'FIDE $incomingFideId'}, '
        'so create a separate player profile instead.',
      );
    }
    final gamebasePlayerWorkspace = _workspaceRepository.playerFromChessEver(
      gamebasePlayer,
    );
    final account = gamebasePlayerWorkspace.account(
      PlayerWorkspaceSource.chessever,
    );
    if (account == null) return;
    await _upsertPlayer(
      player
          .copyWith(
            chesseverPlayerId: gamebasePlayer.id,
            fideId: incomingFideId ?? player.fideId,
            country: gamebasePlayer.fed,
            title: gamebasePlayer.title,
          )
          .withAccount(account),
      select: true,
    );
  }

  /// Reconnects the only ChessEver identity permitted by this workspace and
  /// immediately downloads its games. FIDE-less workspaces intentionally keep
  /// using the searchable connect dialog instead.
  Future<void> reconnectLockedChessEverSource() async {
    if (!_admits(DesktopAction.acquireSource)) return;
    final player = state.selectedPlayer;
    if (player == null) return;
    final lockedFideId = _normalizedPlayerFideId(player.fideId);
    if (lockedFideId == null) {
      throw StateError(
        'ChessEver automatic reconnect requires a locked FIDE ID.',
      );
    }
    final existing = player.account(PlayerWorkspaceSource.chessever);
    if (existing != null) {
      await syncAccount(existing);
      return;
    }

    const source = PlayerWorkspaceSource.chessever;
    final operationKey = _sourceOperationKey(source);
    _setOperation(
      operationKey,
      source,
      'Finding ChessEver player for FIDE $lockedFideId...',
      null,
    );
    try {
      final match = await _workspaceRepository.findChessEverPlayerByFideId(
        _gamebaseRepository,
        lockedFideId,
      );
      if (match == null) {
        throw StateError(
          'No ChessEver player was found for FIDE $lockedFideId.',
        );
      }
      if (state.selectedPlayer?.id != player.id) return;
      await connectChessEverPlayer(match);
    } finally {
      _clearOperation(operationKey);
    }

    if (state.selectedPlayer?.id != player.id) return;
    final connected = state.selectedPlayer?.account(source);
    if (connected == null) {
      throw StateError('ChessEver player could not be connected.');
    }
    await syncAccount(connected);
  }

  Future<void> selectPlayer(String playerId) async {
    if (!state.players.any((player) => player.id == playerId)) return;
    state = state.copyWith(selectedPlayerId: playerId);
    await _persist();
    await _rebuildSelectedCombinedIfStaleBestEffort();
  }

  Future<void> _rebuildSelectedCombinedIfStaleBestEffort() async {
    // Implicit (load, select): never a paywall, never a rebuild for free.
    if (!_admits(DesktopAction.recompute, interactive: false)) return;
    final player = state.selectedPlayer;
    if (player == null) return;
    final combinedPath = player.combinedPgnPath?.trim();
    if (!player.combinedDownloadOptionsChanged) {
      if (combinedPath == null || combinedPath.isEmpty) return;
      if (await _workspaceRepository.isCombinedDatabaseCurrent(combinedPath)) {
        return;
      }
    }
    var hasReadableSource = false;
    for (final account in player.allAccounts) {
      final path = account.pgnPath?.trim();
      if (path == null || path.isEmpty) continue;
      if (await _fileExistsBestEffort(path)) {
        hasReadableSource = true;
        break;
      }
    }
    if (!hasReadableSource) return;
    try {
      await _rebuildCombinedDatabaseForPlayer(player);
    } catch (_) {
      // The rebuild path already exposes its error in state. Keep the last
      // readable Combined file available rather than failing workspace load.
    }
  }

  Future<void> renamePlayer(String playerId, String displayName) async {
    final clean = displayName.trim();
    if (clean.isEmpty) throw ArgumentError('Player name is required.');
    var found = false;
    PlayerWorkspacePlayer? renamedPlayer;
    final players =
        state.players.map((player) {
            if (player.id != playerId) return player;
            found = true;
            renamedPlayer = player.copyWith(displayName: clean);
            return renamedPlayer!;
          }).toList()
          ..sort((a, b) => b.createdAtMs.compareTo(a.createdAtMs));
    if (!found) return;
    state = state.copyWith(
      players: List.unmodifiable(players),
      isLoading: false,
      clearError: true,
    );
    await _persist();
    final updated = renamedPlayer;
    if (updated != null) {
      await _registerPlayerGeneratedDatabasesBestEffort(updated);
    }
  }

  Future<void> removePlayer(String playerId) async {
    final index = state.players.indexWhere((player) => player.id == playerId);
    if (index < 0) return;
    await _queuePlayerDeletion(state.players[index]);
  }

  Future<void> _queuePlayerDeletion(
    PlayerWorkspacePlayer player, {
    Iterable<String> extraPaths = const <String>[],
  }) async {
    final cleanExtraPaths = <String>{
      for (final path in extraPaths)
        if (path.trim().isNotEmpty) path.trim(),
    };
    if (cleanExtraPaths.isNotEmpty) {
      _pendingPlayerDeletionExtraPaths
          .putIfAbsent(player.id, () => <String>{})
          .addAll(cleanExtraPaths);
    }
    if (_isPlayerDeleted(player.id)) return;

    _deletedPlayerIds.add(player.id);
    _pendingPlayerDeletions[player.id] = player;
    _pendingCombinedRebuildPlayerIds.remove(player.id);
    _combinedRebuildGeneration++;
    final canceledScopes = _cancelPlayerOperations(player.id);
    localChessLog.breadcrumb(
      'Player deletion queued',
      category: 'player.delete',
      context: <String, Object?>{
        'sourceCount': _playerDeletionStoredPaths(player).length,
        'activeOperationCount': canceledScopes.length,
        'hasCombined': player.combinedPgnPath?.trim().isNotEmpty == true,
      },
    );
    final remaining = <PlayerWorkspacePlayer>[
      for (final candidate in state.players)
        if (candidate.id != player.id) candidate,
    ];
    if (remaining.length == state.players.length) return;
    final removedSelected = state.selectedPlayerId == player.id;

    state = state.copyWith(
      players: List.unmodifiable(remaining),
      clearSelectedPlayerId: removedSelected,
      isLoading: false,
      clearError: true,
      operations:
          removedSelected
              ? const <String, PlayerWorkspaceOperation>{}
              : _operationsWithoutPlayer(player.id),
    );
    // Give the player list/dialog a chance to repaint before a queued
    // workspace write. The removal still remains durable before this method
    // returns or any physical data is deleted.
    await Future<void>.delayed(Duration.zero);
    await _persist();
    _schedulePlayerCleanup(player, canceledScopes);
  }

  void _schedulePlayerCleanup(
    PlayerWorkspacePlayer player,
    List<_PlayerWorkspaceOperationScope> canceledScopes,
  ) {
    if (!_scheduledPlayerCleanupIds.add(player.id)) return;
    final cleanupStopwatch = Stopwatch()..start();
    _playerCleanupQueue = _playerCleanupQueue.then((_) async {
      // Let the dialog close and the player row disappear before starting
      // filesystem or SQLite maintenance. Cleanup stays serialized so several
      // quick removals cannot saturate the machine with competing purges.
      await Future<void>.delayed(Duration.zero);
      try {
        await _waitForScopesToFinish(canceledScopes);
        // Give the dialog/list transition a clean frame and let canceled
        // import connections finish closing before maintenance touches the
        // same files and cache rows.
        await Future<void>.delayed(_playerCleanupQuietPeriod);
        localChessLog.breadcrumb(
          'Player deletion physical cleanup started',
          category: 'player.delete',
          context: <String, Object?>{
            'sourceCount': _playerDeletionStoredPaths(player).length,
            'operationWaitMs': cleanupStopwatch.elapsedMilliseconds,
          },
        );
        await _deletePlayerGeneratedData(
          player,
          extraPaths:
              _pendingPlayerDeletionExtraPaths[player.id] ?? const <String>{},
        );
        final removedTombstone = _pendingPlayerDeletions.remove(player.id);
        try {
          await _persist();
        } catch (_) {
          if (removedTombstone != null) {
            _pendingPlayerDeletions[player.id] = removedTombstone;
          }
          rethrow;
        }
        _pendingPlayerDeletionExtraPaths.remove(player.id);
        _playerCleanupCacheGuards.remove(player.id)?.release();
        cleanupStopwatch.stop();
        localChessLog.breadcrumb(
          'Player deletion cleanup finished',
          category: 'player.delete',
          context: <String, Object?>{
            'elapsedMs': cleanupStopwatch.elapsedMilliseconds,
          },
        );
      } catch (error, stackTrace) {
        cleanupStopwatch.stop();
        final failure = error is _PlayerDeletionCleanupFailure ? error : null;
        localChessLog.breadcrumb(
          'Player deletion cleanup deferred for retry',
          category: 'player.delete',
          context: <String, Object?>{
            'elapsedMs': cleanupStopwatch.elapsedMilliseconds,
            'stage': failure?.stage ?? 'queue',
            'failureClass': _playerDeletionFailureClass(
              failure?.error ?? error,
            ),
          },
        );
        _debugPlayerWorkspaceFailure(
          'background player cleanup',
          failure?.error ?? error,
          stackTrace,
        );
      } finally {
        _scheduledPlayerCleanupIds.remove(player.id);
      }
    });
    unawaited(_playerCleanupQueue);
  }

  @visibleForTesting
  Future<void> debugDrainPlayerCleanup() => _playerCleanupQueue;

  Future<void> syncDeletedLibraryPlayerFolder(
    String playerId, {
    Iterable<String> deletedPaths = const <String>[],
  }) async {
    await _waitForInitialLoadIfNeeded();
    final clean = playerId.trim();
    final player =
        clean.isEmpty
            ? _playerForGeneratedPaths(deletedPaths)
            : _playerById(clean) ?? _playerForGeneratedPaths(deletedPaths);
    if (player == null) return;
    await _removePlayerAfterExternalLibraryDelete(
      player,
      deletedPaths: deletedPaths,
    );
  }

  Future<void> syncDeletedLibraryDatabasePath(
    String path, {
    String? playerId,
  }) async {
    await _waitForInitialLoadIfNeeded();
    final cleanPath = path.trim();
    if (cleanPath.isEmpty) return;
    await _unregisterPlayerDatabasePathBestEffort(cleanPath);
    final requestedPlayer =
        playerId == null || playerId.trim().isEmpty
            ? null
            : _playerById(playerId.trim());
    final playerCandidates =
        requestedPlayer == null
            ? state.players
            : <PlayerWorkspacePlayer>[requestedPlayer];
    for (final candidate in playerCandidates) {
      final latest = _latestPlayer(candidate);
      if (_pathMatches(latest.combinedPgnPath, cleanPath)) {
        await _clearCombinedDatabaseAfterExternalLibraryDelete(
          latest,
          cleanPath,
        );
        return;
      }
      final account = _accountForGeneratedPath(latest, cleanPath);
      if (account == null) continue;
      await _removeAccountAfterExternalLibraryDelete(latest, account);
      return;
    }
  }

  Future<void> connectExternalAccount({
    required PlayerWorkspaceSource source,
    required String username,
  }) async {
    if (!_admits(DesktopAction.acquireSource)) return;
    if (source == PlayerWorkspaceSource.chessever ||
        source == PlayerWorkspaceSource.manual ||
        source == PlayerWorkspaceSource.combined) {
      return;
    }
    final player = state.selectedPlayer;
    if (player == null) return;
    _ensureExternalAccountCanAttach(
      PlayerWorkspaceAccount(source: source, username: username.trim()),
      playerId: player.id,
    );
    final operationKey = _sourceOperationKey(source);
    _setOperation(
      operationKey,
      source,
      'Fetching ${source.label} profile...',
      null,
    );
    late final PlayerWorkspaceAccount account;
    try {
      account = switch (source) {
        PlayerWorkspaceSource.lichess => await _workspaceRepository
            .fetchLichessAccount(username),
        PlayerWorkspaceSource.chesscom => await _workspaceRepository
            .fetchChessComAccount(username),
        PlayerWorkspaceSource.chessever ||
        PlayerWorkspaceSource.manual ||
        PlayerWorkspaceSource
            .combined => throw StateError('Unsupported account source.'),
      };
    } catch (error) {
      _clearOperation(operationKey);
      await _upsertPlayer(
        _latestPlayer(player).withAccount(
          PlayerWorkspaceAccount(
            source: source,
            username: username.trim(),
            error: error.toString(),
          ),
        ),
        select: true,
      );
      rethrow;
    }
    try {
      _ensureExternalAccountCanAttach(account, playerId: player.id);
      await _upsertPlayer(
        _latestPlayer(player).withAccount(account),
        select: true,
      );
    } finally {
      _clearOperation(operationKey);
    }
  }

  Future<void> editExternalAccount({
    required PlayerWorkspaceAccount account,
    required String username,
  }) async {
    if (!_admits(DesktopAction.acquireSource)) return;
    if (account.source != PlayerWorkspaceSource.lichess &&
        account.source != PlayerWorkspaceSource.chesscom) {
      throw StateError('Only online usernames can be edited here.');
    }
    final player = state.selectedPlayer;
    if (player == null) return;
    final existing = _matchingAccount(player, account);
    if (existing == null) return;
    _ensureExternalAccountCanAttach(
      PlayerWorkspaceAccount(
        source: existing.source,
        username: username.trim(),
      ),
      playerId: player.id,
    );

    final source = existing.source;
    final operationKey = _accountOperationKey(existing);
    _setOperation(
      operationKey,
      source,
      'Fetching ${source.label} profile...',
      null,
    );
    late final PlayerWorkspaceAccount fetched;
    try {
      fetched = switch (source) {
        PlayerWorkspaceSource.lichess => await _workspaceRepository
            .fetchLichessAccount(username),
        PlayerWorkspaceSource.chesscom => await _workspaceRepository
            .fetchChessComAccount(username),
        PlayerWorkspaceSource.chessever ||
        PlayerWorkspaceSource.manual ||
        PlayerWorkspaceSource
            .combined => throw StateError('Unsupported account source.'),
      };
    } catch (error) {
      _clearOperation(operationKey);
      final latest = state.selectedPlayer ?? player;
      await _upsertPlayer(
        latest.withAccount(existing.copyWith(error: error.toString())),
        select: true,
      );
      rethrow;
    }
    try {
      _ensureExternalAccountCanAttach(fetched, playerId: player.id);
    } catch (_) {
      _clearOperation(operationKey);
      rethrow;
    }
    try {
      final sameIdentity =
          fetched.identityKey == existing.identityKey ||
          fetched.username.trim().toLowerCase() ==
              existing.username.trim().toLowerCase();
      final nextAccount =
          sameIdentity
              ? fetched.copyWith(
                downloadPreferences: existing.downloadPreferences,
                appliedDownloadPreferences: existing.appliedDownloadPreferences,
                pgnPath: existing.pgnPath,
                lastSyncAtMs: existing.lastSyncAtMs,
                availableGameCount: _maxGameCount(<int>[
                  fetched.availableGameCount,
                  existing.availableGameCount,
                  existing.gameCount,
                ]),
                gameCount: existing.gameCount,
                newGameCount: existing.newGameCount,
                winCount: existing.winCount,
                drawCount: existing.drawCount,
                lossCount: existing.lossCount,
                clearError: true,
              )
              : fetched;
      final latestBeforeEdit = _latestPlayer(player);
      if (!sameIdentity) {
        await _deleteCombinedGeneratedData(latestBeforeEdit);
        await _deleteAccountGeneratedData(existing);
      }
      final latest = latestBeforeEdit.withoutAccountEntry(existing);
      await _upsertPlayer(latest.withAccount(nextAccount), select: true);
      _clearOperation(operationKey);
      if (!sameIdentity) await rebuildCombinedDatabase();
    } catch (error) {
      _clearOperation(operationKey);
      final latest = state.selectedPlayer ?? player;
      await _upsertPlayer(
        latest.withAccount(existing.copyWith(error: error.toString())),
        select: true,
      );
      rethrow;
    }
  }

  Future<void> refreshAccount(PlayerWorkspaceSource source) async {
    if (!_admits(DesktopAction.acquireSource)) return;
    final player = state.selectedPlayer;
    if (player == null) return;
    if (source == PlayerWorkspaceSource.combined) {
      await rebuildCombinedDatabase();
      return;
    }
    final account = player.account(source);
    if (account == null) {
      throw StateError('${source.label} is not connected.');
    }
    await refreshAccountEntry(account);
  }

  Future<void> refreshAccountEntry(PlayerWorkspaceAccount account) async {
    if (!_admits(DesktopAction.acquireSource)) return;
    final player = state.selectedPlayer;
    if (player == null) return;
    final existing = _matchingAccount(player, account);
    if (existing == null) return;
    final source = existing.source;
    if (source == PlayerWorkspaceSource.manual) {
      throw StateError('Manual PGN imports do not have online stats.');
    }
    final operationKey = _accountOperationKey(existing);
    _setOperation(
      operationKey,
      source,
      'Refreshing ${source.label} stats...',
      null,
    );
    try {
      final fetched = switch (source) {
        PlayerWorkspaceSource.lichess => await _workspaceRepository
            .fetchLichessAccount(existing.username),
        PlayerWorkspaceSource.chesscom => await _workspaceRepository
            .fetchChessComAccount(existing.username),
        PlayerWorkspaceSource.chessever => await _refreshChessEverAccount(
          player,
          existing,
        ),
        PlayerWorkspaceSource.manual =>
          throw StateError('Manual PGN imports do not have online stats.'),
        PlayerWorkspaceSource.combined =>
          throw StateError('Combined database has no source profile.'),
      };
      final preserveDownloadedStats = existing.pgnPath != null;
      final nextAccount = fetched.copyWith(
        downloadPreferences: existing.downloadPreferences,
        appliedDownloadPreferences: existing.appliedDownloadPreferences,
        pgnPath: existing.pgnPath,
        lastSyncAtMs: existing.lastSyncAtMs,
        availableGameCount: _maxGameCount(<int>[
          fetched.availableGameCount,
          fetched.gameCount,
          existing.availableGameCount,
          existing.gameCount,
        ]),
        gameCount:
            preserveDownloadedStats ? existing.gameCount : fetched.gameCount,
        newGameCount: existing.newGameCount,
        winCount:
            preserveDownloadedStats ? existing.winCount : fetched.winCount,
        drawCount:
            preserveDownloadedStats ? existing.drawCount : fetched.drawCount,
        lossCount:
            preserveDownloadedStats ? existing.lossCount : fetched.lossCount,
        clearError: true,
      );
      final latest = _latestPlayer(player);
      final refreshedPlayer =
          source == PlayerWorkspaceSource.chessever
              ? latest.copyWith(
                chesseverPlayerId:
                    nextAccount.externalId ?? latest.chesseverPlayerId,
                country: nextAccount.country,
                title: nextAccount.title,
              )
              : latest;
      await _upsertPlayer(
        refreshedPlayer.withAccount(nextAccount),
        select: true,
      );
      _clearOperation(operationKey);
    } catch (error) {
      _clearOperation(operationKey);
      final latest = state.selectedPlayer ?? player;
      await _upsertPlayer(
        latest.withAccount(existing.copyWith(error: error.toString())),
        select: true,
      );
      rethrow;
    }
  }

  Future<void> removeAccount(PlayerWorkspaceSource source) async {
    if (source == PlayerWorkspaceSource.combined) return;
    final player = state.selectedPlayer;
    if (player == null) return;
    final accounts = player.accountsFor(source);
    if (accounts.isEmpty) return;
    for (final account in accounts) {
      await removeAccountEntry(account);
    }
  }

  Future<void> removeAccountEntry(PlayerWorkspaceAccount account) async {
    final player = state.selectedPlayer;
    if (player == null) return;
    final existing = _matchingAccount(player, account);
    if (existing == null) return;
    final operationKey = _accountOperationKey(existing);
    final canceledScopes = _cancelOperation(operationKey);
    _setOperation(
      operationKey,
      existing.source,
      'Deleting local source files...',
      null,
    );
    try {
      await _waitForScopes(canceledScopes);
      final latest = _latestPlayer(player);
      await _deleteCombinedGeneratedData(latest);
      await _deleteAccountGeneratedData(existing);
      final nextPlayer = _latestPlayer(player).withoutAccountEntry(existing);
      await _upsertPlayer(nextPlayer, select: true);
      _clearOperation(operationKey);
      if (_playerHasSourcePgns(nextPlayer)) {
        await rebuildCombinedDatabase();
      }
    } catch (_) {
      _clearOperation(operationKey);
      rethrow;
    }
  }

  Future<void> syncSource(PlayerWorkspaceSource source) async {
    if (!_admits(DesktopAction.acquireSource)) return;
    final player = state.selectedPlayer;
    if (player == null) return;
    if (source == PlayerWorkspaceSource.combined) {
      await rebuildCombinedDatabase();
      return;
    }
    final account = player.account(source);
    if (account == null) {
      throw StateError('${source.label} is not connected.');
    }
    await syncAccount(account);
  }

  Future<void> reinstallAccount(PlayerWorkspaceAccount account) {
    return syncAccount(account, reinstall: true);
  }

  /// Downloads [account]'s games. [playerId] targets a player other than the
  /// selected one without changing the selection (a background resume from
  /// the import jobs); [interactive] false never presents a paywall.
  Future<void> syncAccount(
    PlayerWorkspaceAccount account, {
    bool reinstall = false,
    PlayerDownloadPreferences? downloadPreferences,
    String? playerId,
    bool interactive = true,
  }) async {
    if (!_admits(DesktopAction.acquireSource, interactive: interactive)) {
      return;
    }
    final player =
        playerId == null ? state.selectedPlayer : _playerById(playerId);
    if (player == null) return;
    final select = playerId == null || state.selectedPlayerId == player.id;
    final storedAccount = _matchingAccount(player, account);
    if (storedAccount == null) return;
    var existing = storedAccount;
    final source = existing.source;
    if (source == PlayerWorkspaceSource.manual) {
      throw StateError('Use Import PGN to add more manual games.');
    }
    final preferences = downloadPreferences ?? existing.downloadPreferences;
    if (preferences.validationError != null) {
      throw ArgumentError(preferences.validationError);
    }
    final preferencesChanged =
        preferences != existing.appliedDownloadPreferences;
    final operationKey = _accountOperationKey(existing);
    _cancelCombinedRebuildForPlayer(player.id);
    final scope = _startOperationScope(player.id, operationKey);
    _activeAccountSyncOperationKeys.add(operationKey);
    _reportSourceStarted(
      player,
      existing,
      operationKey,
      reinstall: reinstall,
      firstDownload:
          reinstall ||
          preferencesChanged ||
          existing.pgnPath?.trim().isNotEmpty != true,
      // A filtered download (dates, time controls) has no known total until
      // the server lists it; the profile count would overstate it.
      expectedGames:
          source == PlayerWorkspaceSource.chessever
              ? _expectedChessEverDownloadGameCount(existing)
              : preferences.isFiltered
              ? null
              : _expectedDownloadGameCount(existing, reinstall: reinstall),
    );
    _setOperation(
      operationKey,
      source,
      reinstall
          ? 'Preparing ${source.label} reinstall...'
          : 'Preparing ${source.label} sync...',
      0,
    );
    var sourceChanged = false;
    Object? caughtError;
    StackTrace? caughtStackTrace;
    StreamSubscription<PlayerWorkspaceSourceSignal>? signalSubscription;
    try {
      scope.token.throwIfCanceled();
      if (preferences != existing.downloadPreferences) {
        existing = existing.copyWith(downloadPreferences: preferences);
        await _upsertPlayer(
          _latestPlayer(player).withAccount(existing),
          select: select,
        );
        scope.token.throwIfCanceled();
      }
      final latestStoredGameDate =
          reinstall || preferencesChanged
              ? null
              : await _latestStoredGameDate(existing);
      scope.token.throwIfCanceled();
      // A resumed run sends the same request as before (contract 4.3).
      final resumeCursor = importReporter?.resumeCursor(
        profileId: player.id,
        accountKey: operationKey,
      );
      final sinceMs =
          resumeCursor != null && resumeCursor.containsKey('sinceMs')
              ? resumeCursor['sinceMs'] as int?
              : importRefreshSinceMs(
                fresh: reinstall || preferencesChanged,
                lastSyncAtMs: existing.lastSyncAtMs,
                hasStoredGames: existing.pgnPath?.trim().isNotEmpty == true,
                latestStoredGameDate: latestStoredGameDate,
              );
      final chessEverDateFrom =
          resumeCursor != null && resumeCursor.containsKey('dateFromMs')
              ? (resumeCursor['dateFromMs'] is int
                  ? DateTime.fromMillisecondsSinceEpoch(
                    resumeCursor['dateFromMs'] as int,
                    isUtc: true,
                  )
                  : null)
              : importChessEverDateFrom(latestStoredGameDate);
      _reportSourceCursor(operationKey, <String, Object?>{
        'sinceMs': sinceMs,
        'dateFromMs': chessEverDateFrom?.millisecondsSinceEpoch,
      });
      // Structured counts, months and queue position while the server
      // prepares, and bytes while the body arrives.
      final signalKey = sourceSignalKey(source, existing.username);
      signalSubscription = _workspaceRepository.sourceSignals
          .where((signal) => signal.key == signalKey)
          .listen((signal) {
            if (_scopeCanUpdateOperation(scope)) {
              _reportSourceSignal(operationKey, signal);
            }
          });
      final downloaded = switch (source) {
        PlayerWorkspaceSource.lichess => await _workspaceRepository
            .downloadLichessGames(
              username: existing.username,
              sinceMs: sinceMs,
              preferences: preferences,
              forceRefresh: reinstall,
              expectedGameCount: _expectedDownloadGameCount(
                existing,
                reinstall: reinstall,
              ),
              onProgress:
                  (message, progress) => _setScopedOperationPhaseProgress(
                    scope,
                    operationKey,
                    source,
                    message,
                    progress,
                    start: 0,
                    span: _standardDownloadPhaseSpan,
                    indeterminateWhenNull: true,
                  ),
              cancellationToken: scope.token,
            ),
        PlayerWorkspaceSource.chesscom => await _workspaceRepository
            .downloadChessComGames(
              username: existing.username,
              sinceMs: sinceMs,
              preferences: preferences,
              forceRefresh: reinstall,
              onProgress:
                  (message, progress) => _setScopedOperationPhaseProgress(
                    scope,
                    operationKey,
                    source,
                    message,
                    progress,
                    start: 0,
                    span: _standardDownloadPhaseSpan,
                    indeterminateWhenNull: true,
                  ),
              cancellationToken: scope.token,
            ),
        PlayerWorkspaceSource.chessever => await _workspaceRepository
            .downloadChessEverGames(
              repository: _gamebaseRepository,
              playerId: existing.externalId ?? player.chesseverPlayerId ?? '',
              fideId: player.fideId,
              sinceDate: chessEverDateFrom,
              expectedGameCount: _expectedChessEverDownloadGameCount(existing),
              onProgress:
                  (message, progress) => _setScopedOperationPhaseProgress(
                    scope,
                    operationKey,
                    source,
                    message,
                    progress,
                    start: 0,
                    span: _chessEverDownloadPhaseSpan,
                  ),
              cancellationToken: scope.token,
            ),
        PlayerWorkspaceSource.manual =>
          throw StateError('Use Import PGN to add more manual games.'),
        PlayerWorkspaceSource.combined =>
          throw StateError('Combined database is built from source databases.'),
      };

      scope.token.throwIfCanceled();
      if (!reinstall &&
          !preferencesChanged &&
          await _canSkipUnchangedRemoteImport(
            existing: existing,
            downloaded: downloaded,
          )) {
        // Nothing to read: close the connection.
        unawaited(downloaded.body?.listen(null).cancel());
        _setScopedOperation(
          scope,
          operationKey,
          source,
          '${source.label} is already current.',
          1,
        );
        final now = DateTime.now().millisecondsSinceEpoch;
        final nextAccount = existing.copyWith(
          lastSyncAtMs: now,
          appliedDownloadPreferences: preferences,
          availableGameCount: _maxGameCount(<int>[
            existing.availableGameCount,
            existing.gameCount,
            downloaded.gameCount,
          ]),
          clearError: true,
        );
        final latest = _latestPlayer(player);
        if (_isPlayerDeleted(player.id)) return;
        final nextPlayer = latest.withAccount(nextAccount);
        await _upsertPlayer(nextPlayer, select: select);
        if (!_scopeCanUpdateOperation(scope) || _isPlayerDeleted(player.id)) {
          return;
        }
        _reportSourceCommitted(
          operationKey,
          gameCount: nextAccount.gameCount,
          newGames: 0,
        );
        _clearOperationForScope(scope);
      } else {
        final importPhaseStart =
            source == PlayerWorkspaceSource.chessever
                ? _chessEverImportPhaseStart
                : _standardImportPhaseStart;
        final importPhaseSpan =
            source == PlayerWorkspaceSource.chessever
                ? _chessEverImportPhaseSpan
                : _standardImportPhaseSpan;
        _setScopedOperation(
          scope,
          operationKey,
          source,
          'Importing ${source.label} games...',
          importPhaseStart,
        );
        final path = await _workspaceRepository.sourcePgnPath(
          playerId: player.id,
          playerName: player.displayName,
          fideId: player.fideId,
          source: source,
          username: existing.username,
        );
        scope.token.throwIfCanceled();
        final body = downloaded.body;
        final replaceSource =
            reinstall || preferencesChanged || downloaded.replaceExistingSource;
        final imported =
            body != null
                ? await _commitStreamedSource(
                  player: player,
                  account: account,
                  existing: existing,
                  operationKey: operationKey,
                  scope: scope,
                  path: path,
                  body: body,
                  downloaded: downloaded,
                  replace: replaceSource,
                  invalidateExistingCache: preferencesChanged,
                  resumeCursor: resumeCursor,
                  select: select,
                )
                : await _workspaceRepository.mergeIntoLocalDatabase(
          localRepository: _localRepository,
          path: path,
          sourceLabel: '${player.displayName} ${source.label}',
          pgn: downloaded.pgn,
          playerAliases: _aliasesFor(player, account),
          playerFideId: player.fideId,
          replaceExisting:
              reinstall ||
              preferencesChanged ||
              downloaded.replaceExistingSource,
          invalidateExistingCache: preferencesChanged,
          onProgress:
              (message, progress) => _setScopedOperationPhaseProgress(
                scope,
                operationKey,
                source,
                message,
                progress,
                start: importPhaseStart,
                span: importPhaseSpan,
              ),
          cancellationToken: scope.token,
        );
        scope.token.throwIfCanceled();
        if (!_scopeCanUpdateOperation(scope) || _isPlayerDeleted(player.id)) {
          return;
        }
        final now = DateTime.now().millisecondsSinceEpoch;
        final nextAccount = existing.copyWith(
          pgnPath: imported.path,
          lastSyncAtMs: now,
          appliedDownloadPreferences: preferences,
          availableGameCount: _maxGameCount(<int>[
            existing.availableGameCount,
            existing.gameCount,
            downloaded.gameCount,
            imported.stats.gameCount,
          ]),
          gameCount: imported.stats.gameCount,
          newGameCount: imported.stats.newGameCount,
          winCount: imported.stats.winCount,
          drawCount: imported.stats.drawCount,
          lossCount: imported.stats.lossCount,
          clearError: true,
        );
        final latest = _latestPlayer(player);
        if (_isPlayerDeleted(player.id)) return;
        final nextPlayer = latest
            .withAccount(nextAccount)
            .copyWith(
              combinedDownloadOptionsChanged:
                  preferencesChanged || latest.combinedDownloadOptionsChanged,
            );
        await _upsertPlayer(nextPlayer, select: select);
        if (!_scopeCanUpdateOperation(scope) || _isPlayerDeleted(player.id)) {
          return;
        }
        await _registerPlayerDatabasePathBestEffort(
          player: nextPlayer,
          source: source,
          path: imported.path,
          gameCount: imported.stats.gameCount,
          indexedAtMs: now,
        );
        _reportSourceCommitted(
          operationKey,
          gameCount: imported.stats.gameCount,
          newGames: imported.stats.newGameCount,
        );
        _clearOperationForScope(scope);
        sourceChanged = true;
      }
    } catch (error, stackTrace) {
      final ownsKey = _scopeOwnsOperationKey(scope);
      _clearOperationForScope(scope);
      if (isOperationCanceled(error) || _isPlayerDeleted(player.id)) {
        if (ownsKey) _reportSourceCancelled(operationKey);
        caughtError = null;
        caughtStackTrace = null;
      } else if (ownsKey && _reportSourceFailed(operationKey, error)) {
        // The import job retries this source itself and shows the wait in
        // its row; keep the error off the account and out of the caller.
        caughtError = null;
        caughtStackTrace = null;
      } else {
        final latest = _latestPlayer(player);
        await _upsertPlayer(
          latest.withAccount(existing.copyWith(error: error.toString())),
          select: select,
        );
        caughtError = error;
        caughtStackTrace = stackTrace;
      }
    } finally {
      // Not awaited: nothing depends on it, and a broadcast cancel answers
      // with a root-zone future.
      unawaited(signalSubscription?.cancel());
      if (_scopeOwnsOperationKey(scope)) {
        _operationJobIds.remove(operationKey);
        _activeAccountSyncOperationKeys.remove(operationKey);
        if (sourceChanged && !_isPlayerDeleted(player.id)) {
          _pendingCombinedRebuildPlayerIds.add(player.id);
        }
      }
      _finishOperationScope(scope);
    }

    if (_activeAccountSyncOperationKeys.isEmpty &&
        !_isPlayerDeleted(player.id)) {
      try {
        await _drainPendingCombinedRebuilds();
      } catch (error, stackTrace) {
        caughtError ??= error;
        caughtStackTrace ??= stackTrace;
      }
    }

    if (caughtError != null) {
      Error.throwWithStackTrace(caughtError, caughtStackTrace!);
    }
  }

  /// Commits a streamed source body batch by batch (hub import-progress
  /// contract 4.2). An append run makes the games readable as they land:
  /// the account's file and count move after every batch. A replace run
  /// fills a staging file and keeps the old games until it swaps.
  Future<PlayerWorkspaceImportResult> _commitStreamedSource({
    required PlayerWorkspacePlayer player,
    required PlayerWorkspaceAccount account,
    required PlayerWorkspaceAccount existing,
    required String operationKey,
    required _PlayerWorkspaceOperationScope scope,
    required String path,
    required Stream<List<int>> body,
    required PlayerWorkspaceDownloadedPgn downloaded,
    required bool replace,
    required bool invalidateExistingCache,
    required Map<String, Object?>? resumeCursor,
    required bool select,
  }) async {
    final sameSnapshot =
        resumeCursor != null &&
        downloaded.etag != null &&
        resumeCursor['etag'] == downloaded.etag;
    final skip =
        sameSnapshot && resumeCursor['gamesConsumed'] is int
            ? resumeCursor['gamesConsumed'] as int
            : 0;
    final resumeStaging =
        replace &&
        resumeCursor != null &&
        resumeCursor['stagingPath'] == '$path.next.pgn';
    _reportSourceReceiving(
      operationKey,
      expected: downloaded.gameCountKnown ? downloaded.gameCount : null,
      gamesRead: skip,
      cursor: <String, Object?>{
        'etag': downloaded.etag,
        'snapshot': downloaded.replaceExistingSource ? 'full' : 'delta',
        'targetPath': path,
        if (replace) 'stagingPath': '$path.next.pgn',
        if (!sameSnapshot) 'gamesConsumed': 0,
      },
    );
    final cacheGuard =
        invalidateExistingCache
            ? _localRepository.acquireCacheDeletionGuard([path])
            : null;
    var lastShownCount = -1;
    try {
      if (invalidateExistingCache) {
        await _localRepository.deleteCachedSourcesAwaitingPurge(
          sourcePaths: [path],
        );
      }
      return await _workspaceRepository.commitStreamedPgn(
        path: path,
        body: body,
        playerAliases: _aliasesFor(player, account),
        playerFideId: player.fideId,
        replace: replace,
        resumeStaging: resumeStaging,
        skipGames: skip,
        persistStorage: persistImportStorage,
        cancellationToken: scope.token,
        onCommit: (commit) async {
          _reportSourceBatch(
            operationKey,
            gamesRead: commit.gamesRead,
            fileGames: commit.fileGames,
            newGames: commit.newGames,
            cursor: <String, Object?>{
              'gamesConsumed': commit.gamesRead,
              'committed': commit.fileGames,
              'targetPath': path,
              'stagingPath': commit.stagingPath,
            },
          );
          // The library fills as batches land: an append run's games are in
          // the account's own file, so its count moves now.
          if (replace ||
              commit.fileGames == lastShownCount ||
              _isPlayerDeleted(player.id) ||
              !_scopeCanUpdateOperation(scope)) {
            return;
          }
          lastShownCount = commit.fileGames;
          final latest = _latestPlayer(player);
          final current = _matchingAccount(latest, existing) ?? existing;
          await _upsertPlayer(
            latest.withAccount(
              current.copyWith(pgnPath: path, gameCount: commit.fileGames),
            ),
            select: select,
          );
        },
      );
    } finally {
      cacheGuard?.release();
    }
  }

  Future<bool> _canSkipUnchangedRemoteImport({
    required PlayerWorkspaceAccount existing,
    required PlayerWorkspaceDownloadedPgn downloaded,
  }) async {
    if (!downloaded.remoteUnchanged) return false;
    final path = existing.pgnPath;
    if (path == null || path.trim().isEmpty) return false;
    if (existing.gameCount < downloaded.gameCount) return false;
    try {
      return await File(path).exists();
    } catch (_) {
      return false;
    }
  }

  Future<void> importManualPgn({
    required String label,
    required String pgn,
  }) async {
    final importAllowed = await (_pgnImportGuard?.call() ?? Future.value(true));
    if (!mounted) return;
    if (!importAllowed) {
      throw DesktopPremiumRequiredException(
        DesktopAccessReason.premiumPgnImport.code,
      );
    }
    if (!_admits(DesktopAction.acquireSource)) return;
    final cleanLabel = label.trim().isEmpty ? 'Manual PGN' : label.trim();
    await _importManualDownloadedPgn(
      label: cleanLabel,
      downloaded: PlayerWorkspaceDownloadedPgn(
        source: PlayerWorkspaceSource.manual,
        pgn: pgn,
        gameCount: countPgnGames(pgn),
      ),
    );
  }

  /// Imports PGN files into the selected player (or [playerId], a resume
  /// the import jobs start: quietly, never presenting a paywall). A single
  /// plain `.pgn` file on desktop streams in batches from
  /// [resumeByteOffset], so an import cut by a quit continues where it
  /// stopped (hub import-progress contract 4.3, step 5).
  Future<void> importManualPgnPaths({
    required List<String> paths,
    String? playerId,
    int resumeByteOffset = 0,
  }) async {
    final interactive = playerId == null;
    if (interactive) {
      final importAllowed =
          await (_pgnImportGuard?.call() ?? Future.value(true));
      if (!mounted) return;
      if (!importAllowed) {
        throw DesktopPremiumRequiredException(
          DesktopAccessReason.premiumPgnImport.code,
        );
      }
    }
    if (!_admits(DesktopAction.acquireSource, interactive: interactive)) {
      return;
    }
    final player =
        playerId == null ? state.selectedPlayer : _playerById(playerId);
    if (player == null) return;
    final cleanLabel = localChessDatabaseDisplayNameForPaths(paths);
    const source = PlayerWorkspaceSource.manual;
    final operationKey = _sourceOperationKey(source);
    _cancelCombinedRebuildForPlayer(player.id);
    final scope = _startOperationScope(player.id, operationKey);
    _reportSourceStarted(
      player,
      PlayerWorkspaceAccount(
        source: source,
        username: cleanLabel,
        displayName: cleanLabel,
      ),
      operationKey,
      reinstall: false,
      firstDownload: true,
    );
    _setOperation(operationKey, source, 'Scanning manual PGN...', null);
    try {
      final streamPath = _streamablePgnFile(paths);
      if (streamPath != null) {
        await _importPgnFileStreamed(
          player: player,
          path: streamPath,
          label: cleanLabel,
          scope: scope,
          operationKey: operationKey,
          resumeByteOffset: resumeByteOffset,
          select: interactive || state.selectedPlayerId == player.id,
        );
        return;
      }
      final downloaded = await _workspaceRepository.readManualPgnPaths(
        paths: paths,
        cancellationToken: scope.token,
        onProgress: (message, progress) {
          _reportSourceProgress(operationKey, message, progress);
          _setOperation(operationKey, source, message, progress);
        },
      );
      scope.token.throwIfCanceled();
      await _importManualDownloadedPgn(
        label: cleanLabel,
        downloaded: downloaded,
        existingScope: scope,
      );
    } catch (error) {
      _clearOperation(operationKey);
      if (isOperationCanceled(error)) {
        _reportSourceCancelled(operationKey);
      } else {
        // A file read is not retried: the row says it could not finish.
        _reportSourceFailed(operationKey, error);
        rethrow;
      }
    } finally {
      _operationJobIds.remove(operationKey);
      _finishOperationScope(scope);
      if (!_hasActiveSourceOperations(player.id)) {
        await _drainPendingCombinedRebuilds();
      }
    }
  }

  /// One plain `.pgn` file this machine can read again: it streams, and its
  /// byte offset is a resume point. Archives, databases, folders, several
  /// files and the browser (whose picked files do not outlive the tab) use
  /// the whole-file scan.
  String? _streamablePgnFile(List<String> paths) {
    if (kIsWeb || paths.length != 1) return null;
    final path = paths.single.trim();
    if (!path.toLowerCase().endsWith('.pgn')) return null;
    try {
      return File(path).existsSync() ? path : null;
    } catch (_) {
      return null;
    }
  }

  Future<void> _importPgnFileStreamed({
    required PlayerWorkspacePlayer player,
    required String path,
    required String label,
    required _PlayerWorkspaceOperationScope scope,
    required String operationKey,
    required int resumeByteOffset,
    required bool select,
  }) async {
    const source = PlayerWorkspaceSource.manual;
    final file = File(path);
    final size = await file.length();
    final start = resumeByteOffset.clamp(0, size);
    _reportSourceCursor(operationKey, <String, Object?>{
      'paths': <String>[path],
      'sizeBytes': size,
      'byteOffset': start,
      'fileIndex': 0,
      'fileCount': 1,
    });
    final account = PlayerWorkspaceAccount(
      source: source,
      username: label,
      displayName: label,
    );
    final target = await _workspaceRepository.sourcePgnPath(
      playerId: player.id,
      playerName: player.displayName,
      fideId: player.fideId,
      source: source,
      username: label,
    );
    scope.token.throwIfCanceled();
    var lastShown = -1;
    final imported = await _workspaceRepository.commitStreamedPgn(
      path: target,
      body: file.openRead(start),
      startOffset: start,
      playerAliases: _aliasesFor(player, account),
      playerFideId: player.fideId,
      persistStorage: persistImportStorage,
      cancellationToken: scope.token,
      onCommit: (commit) async {
        _reportSourceBatch(
          operationKey,
          gamesRead: commit.fileGames,
          fileGames: commit.fileGames,
          newGames: commit.newGames,
          cursor: <String, Object?>{
            'byteOffset': commit.byteOffset,
            'committed': commit.fileGames,
            'targetPath': target,
          },
        );
        _setOperation(
          operationKey,
          source,
          'Importing manual PGN...',
          size <= 0 ? null : commit.byteOffset / size,
        );
        if (commit.fileGames == lastShown || _isPlayerDeleted(player.id)) {
          return;
        }
        lastShown = commit.fileGames;
        // The games read so far are already in the library.
        await _upsertPlayer(
          _latestPlayer(player).withAccount(
            (_matchingAccount(_latestPlayer(player), account) ?? account)
                .copyWith(pgnPath: target, gameCount: commit.fileGames),
          ),
          select: select,
        );
      },
    );
    scope.token.throwIfCanceled();
    if (_isPlayerDeleted(player.id)) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    final nextAccount = account.copyWith(
      pgnPath: imported.path,
      lastSyncAtMs: now,
      availableGameCount: imported.stats.gameCount,
      gameCount: imported.stats.gameCount,
      newGameCount: imported.stats.newGameCount,
      winCount: imported.stats.winCount,
      drawCount: imported.stats.drawCount,
      lossCount: imported.stats.lossCount,
      clearError: true,
    );
    final nextPlayer = _latestPlayer(player).withAccount(nextAccount);
    await _upsertPlayer(nextPlayer, select: select);
    await _registerPlayerDatabasePathBestEffort(
      player: nextPlayer,
      source: source,
      path: imported.path,
      gameCount: imported.stats.gameCount,
      indexedAtMs: now,
    );
    _reportSourceCommitted(
      operationKey,
      gameCount: imported.stats.gameCount,
      newGames: imported.stats.newGameCount,
    );
    _clearOperation(operationKey);
    _pendingCombinedRebuildPlayerIds.add(player.id);
  }

  Future<void> _importManualDownloadedPgn({
    required String label,
    required PlayerWorkspaceDownloadedPgn downloaded,
    _PlayerWorkspaceOperationScope? existingScope,
  }) async {
    final player = state.selectedPlayer;
    if (player == null) return;
    const source = PlayerWorkspaceSource.manual;
    final operationKey = _sourceOperationKey(source);
    final scope =
        existingScope ?? _startOperationScope(player.id, operationKey);
    _setOperation(operationKey, source, 'Importing manual PGN...', null);
    final account = PlayerWorkspaceAccount(
      source: source,
      username: label,
      displayName: label,
      availableGameCount: downloaded.gameCount,
    );
    var importedSuccessfully = false;
    try {
      scope.token.throwIfCanceled();
      final path = await _workspaceRepository.sourcePgnPath(
        playerId: player.id,
        playerName: player.displayName,
        fideId: player.fideId,
        source: source,
        username: label,
      );
      scope.token.throwIfCanceled();
      final imported = await _workspaceRepository.mergeIntoLocalDatabase(
        localRepository: _localRepository,
        path: path,
        sourceLabel: '${player.displayName} $label',
        pgn: downloaded.pgn,
        playerAliases: _aliasesFor(player, account),
        playerFideId: player.fideId,
        onProgress: (message, progress) {
          _reportSourceProgress(operationKey, message, progress);
          _setOperation(operationKey, source, message, progress);
        },
        cancellationToken: scope.token,
      );
      scope.token.throwIfCanceled();
      final now = DateTime.now().millisecondsSinceEpoch;
      final nextAccount = account.copyWith(
        pgnPath: imported.path,
        lastSyncAtMs: now,
        availableGameCount: imported.stats.gameCount,
        gameCount: imported.stats.gameCount,
        newGameCount: imported.stats.newGameCount,
        winCount: imported.stats.winCount,
        drawCount: imported.stats.drawCount,
        lossCount: imported.stats.lossCount,
        clearError: true,
      );
      if (_isPlayerDeleted(player.id)) return;
      final nextPlayer = _latestPlayer(player).withAccount(nextAccount);
      await _upsertPlayer(nextPlayer, select: true);
      await _registerPlayerDatabasePathBestEffort(
        player: nextPlayer,
        source: source,
        path: imported.path,
        gameCount: imported.stats.gameCount,
        indexedAtMs: now,
      );
      _reportSourceCommitted(
        operationKey,
        gameCount: imported.stats.gameCount,
        newGames: imported.stats.newGameCount,
      );
      _clearOperation(operationKey);
      _pendingCombinedRebuildPlayerIds.add(player.id);
      importedSuccessfully = true;
    } catch (error) {
      _clearOperation(operationKey);
      if (!isOperationCanceled(error) && !_isPlayerDeleted(player.id)) {
        await _upsertPlayer(
          _latestPlayer(
            player,
          ).withAccount(account.copyWith(error: error.toString())),
          select: true,
        );
        rethrow;
      }
    } finally {
      if (existingScope == null) _finishOperationScope(scope);
    }
    if (importedSuccessfully &&
        !_isPlayerDeleted(player.id) &&
        !_hasActiveSourceOperations(player.id)) {
      await _drainPendingCombinedRebuilds();
    }
  }

  Future<void> rebuildCombinedDatabase() async {
    if (!_admits(DesktopAction.recompute)) return;
    final player = state.selectedPlayer;
    if (player == null) return;
    if (_hasActiveSourceOperations(player.id)) {
      _pendingCombinedRebuildPlayerIds.add(player.id);
      _setOperation(
        _sourceOperationKey(PlayerWorkspaceSource.combined),
        PlayerWorkspaceSource.combined,
        'Waiting for source imports to finish...',
        null,
      );
      return;
    }
    await _rebuildCombinedDatabaseForPlayer(player);
  }

  /// Finishes any source import and Combined rebuild already in flight, or
  /// starts the missing Combined rebuild, then returns its persisted player.
  ///
  /// The Build Tree UI uses this to accept a click while the Combined database
  /// is still being prepared without canceling or duplicating that work.
  Future<PlayerWorkspacePlayer?> prepareCombinedDatabaseForTree(
    String playerId,
  ) async {
    if (!_admits(DesktopAction.recompute)) return null;
    _canceledCombinedPreparationPlayerIds.remove(playerId);
    final inFlightAtClick = _combinedRebuildFutures[playerId];
    if (inFlightAtClick != null) {
      await inFlightAtClick;
      if (_canceledCombinedPreparationPlayerIds.contains(playerId)) return null;
      final readyPlayer = _playerById(playerId);
      return readyPlayer != null && _hasReadyCombinedDatabase(readyPlayer)
          ? readyPlayer
          : null;
    }
    await _initialLoadFuture;
    if (_canceledCombinedPreparationPlayerIds.contains(playerId)) return null;
    while (true) {
      final player = _playerById(playerId);
      if (player == null || _isPlayerDeleted(playerId)) return null;
      if (_hasReadyCombinedDatabase(player)) return player;

      final activeRebuild = _combinedRebuildFutures[playerId];
      if (activeRebuild != null) {
        await activeRebuild;
        if (_canceledCombinedPreparationPlayerIds.contains(playerId)) {
          return null;
        }
        final readyPlayer = _playerById(playerId);
        return readyPlayer != null && _hasReadyCombinedDatabase(readyPlayer)
            ? readyPlayer
            : null;
      }

      final sourceScopes = <_PlayerWorkspaceOperationScope>[
        for (final scope in _inFlightOperationScopes)
          if (scope.playerId == playerId &&
              scope.key != _sourceOperationKey(PlayerWorkspaceSource.combined))
            scope,
      ];
      if (sourceScopes.isNotEmpty) {
        _pendingCombinedRebuildPlayerIds.add(playerId);
        _setOperation(
          _sourceOperationKey(PlayerWorkspaceSource.combined),
          PlayerWorkspaceSource.combined,
          'Waiting for source imports to finish...',
          null,
        );
        await Future.wait(sourceScopes.map((scope) => scope.done.future));
        if (_canceledCombinedPreparationPlayerIds.contains(playerId)) {
          return null;
        }
        continue;
      }

      if (_canceledCombinedPreparationPlayerIds.contains(playerId)) return null;
      _pendingCombinedRebuildPlayerIds.remove(playerId);
      await _rebuildCombinedDatabaseForPlayer(player);
      final readyPlayer = _playerById(playerId);
      return readyPlayer != null && _hasReadyCombinedDatabase(readyPlayer)
          ? readyPlayer
          : null;
    }
  }

  void cancelCombinedDatabasePreparation(String playerId) {
    _canceledCombinedPreparationPlayerIds.add(playerId);
    _pendingCombinedRebuildPlayerIds.remove(playerId);
    _cancelCombinedRebuildForPlayer(playerId);
    _clearOperation(_sourceOperationKey(PlayerWorkspaceSource.combined));
  }

  Future<void> _drainPendingCombinedRebuilds() async {
    if (_isDrainingCombinedRebuilds) return;
    _isDrainingCombinedRebuilds = true;
    try {
      while (_activeAccountSyncOperationKeys.isEmpty &&
          _pendingCombinedRebuildPlayerIds.isNotEmpty) {
        final playerIds = _pendingCombinedRebuildPlayerIds.toList(
          growable: false,
        );
        _pendingCombinedRebuildPlayerIds.clear();
        for (final playerId in playerIds) {
          if (_activeAccountSyncOperationKeys.isNotEmpty) {
            _pendingCombinedRebuildPlayerIds.add(playerId);
            continue;
          }
          final player = _playerById(playerId);
          if (player == null) continue;
          await _rebuildCombinedDatabaseForPlayer(player);
        }
      }
    } finally {
      _isDrainingCombinedRebuilds = false;
    }
  }

  Future<void> _rebuildCombinedDatabaseForPlayer(PlayerWorkspacePlayer player) {
    final active = _combinedRebuildFutures[player.id];
    if (active != null) return active;
    final rebuild = _performCombinedDatabaseRebuild(player);
    _combinedRebuildFutures[player.id] = rebuild;
    return rebuild.whenComplete(() {
      if (identical(_combinedRebuildFutures[player.id], rebuild)) {
        _combinedRebuildFutures.remove(player.id);
      }
    });
  }

  Future<void> _performCombinedDatabaseRebuild(
    PlayerWorkspacePlayer player,
  ) async {
    if (_isPlayerDeleted(player.id)) return;
    if (_hasActiveSourceOperations(player.id)) {
      _pendingCombinedRebuildPlayerIds.add(player.id);
      return;
    }
    final combinedSources = player.allAccounts
        .where((account) => account.pgnPath?.trim().isNotEmpty == true)
        .map(
          (account) => PlayerWorkspaceCombinedSource(
            path: account.pgnPath!.trim(),
            source: account.source,
          ),
        )
        .toList(growable: false);
    if (combinedSources.isEmpty) return;
    const source = PlayerWorkspaceSource.combined;
    final generation = ++_combinedRebuildGeneration;
    final operationKey = _sourceOperationKey(source);
    final scope = _startOperationScope(player.id, operationKey);
    _setOperation(operationKey, source, 'Combining games...', null);
    importReporter?.combining(profileId: player.id, active: true);
    try {
      scope.token.throwIfCanceled();
      final result = await _workspaceRepository.rebuildCombinedDatabase(
        localRepository: _localRepository,
        playerId: player.id,
        playerName: player.displayName,
        playerFideId: player.fideId,
        sourcePaths: combinedSources.map((source) => source.path),
        sources: combinedSources,
        invalidateExistingCache: player.combinedDownloadOptionsChanged,
        playerAliases: _aliasesFor(player, null),
        onProgress: (message, progress) {
          importReporter?.combining(
            profileId: player.id,
            active: true,
            fraction: progress,
          );
          _setOperation(operationKey, source, message, progress);
        },
        cancellationToken: scope.token,
      );
      scope.token.throwIfCanceled();
      if (generation != _combinedRebuildGeneration) return;
      if (_isPlayerDeleted(player.id)) return;
      final latest = state.players.firstWhere(
        (candidate) => candidate.id == player.id,
        orElse: () => player,
      );
      final now = DateTime.now().millisecondsSinceEpoch;
      final nextPlayer = latest.copyWith(
        combinedPgnPath: result.path,
        combinedGameCount: result.stats.gameCount,
        combinedWinCount: result.stats.winCount,
        combinedDrawCount: result.stats.drawCount,
        combinedLossCount: result.stats.lossCount,
        combinedBuiltAtMs: now,
        combinedDownloadOptionsChanged: false,
      );
      // A background rebuild (a resumed import) never moves the selection.
      await _upsertPlayer(
        nextPlayer,
        select:
            state.selectedPlayerId == null ||
            state.selectedPlayerId == player.id,
      );
      await _registerPlayerDatabasePathBestEffort(
        player: nextPlayer,
        source: source,
        path: result.path,
        gameCount: result.stats.gameCount,
        indexedAtMs: now,
      );
      _clearOperation(operationKey);
    } catch (error) {
      if (generation != _combinedRebuildGeneration) return;
      _clearOperation(operationKey);
      if (isOperationCanceled(error) || _isPlayerDeleted(player.id)) return;
      state = state.copyWith(
        error: 'Could not build combined database: $error',
      );
      rethrow;
    } finally {
      importReporter?.combining(profileId: player.id, active: false);
      _finishOperationScope(scope);
    }
  }

  bool _hasReadyCombinedDatabase(PlayerWorkspacePlayer player) {
    final path = player.combinedPgnPath?.trim();
    return path != null &&
        path.isNotEmpty &&
        !player.combinedDownloadOptionsChanged &&
        player.combinedGameCount > 0 &&
        File(path).existsSync();
  }

  Future<PlayerWorkspaceAccount> _refreshChessEverAccount(
    PlayerWorkspacePlayer owner,
    PlayerWorkspaceAccount account,
  ) async {
    final playerId = account.externalId?.trim();
    if (playerId == null || playerId.isEmpty) {
      throw StateError('ChessEver player id is unavailable.');
    }
    final player = await _gamebaseRepository.getPlayerById(playerId);
    if (player == null) {
      throw StateError('ChessEver player was not found.');
    }
    final lockedFideId = _normalizedPlayerFideId(owner.fideId);
    final fetchedFideId = _normalizedPlayerFideId(player.fideId);
    if (lockedFideId != null && fetchedFideId != lockedFideId) {
      throw StateError(
        'This player workspace is locked to FIDE $lockedFideId. '
        '${player.titleAndName} resolved from ChessEver as '
        '${fetchedFideId == null ? 'no FIDE id' : 'FIDE $fetchedFideId'}, '
        'so refresh was blocked to protect this player profile.',
      );
    }
    final workspacePlayer = _workspaceRepository.playerFromChessEver(player);
    final refreshed = workspacePlayer.account(PlayerWorkspaceSource.chessever);
    if (refreshed == null) {
      throw StateError('ChessEver profile could not be refreshed.');
    }
    return refreshed;
  }

  // ------------------------------------------------------------------ sync
  //
  // Prep profiles are kept in step with the reader's other devices and the
  // mobile app (`prep_profiles_cloud.dart`). These are the only ways that
  // sync changes the roster. None of them asks the access or capacity
  // guards: they bring over profiles the reader already made, and browsing
  // the roster is free. Downloading their games stays behind the guards.

  /// Whether the saved roster is in [state]. Until it is, an empty list
  /// means "not read yet", never "the reader has no players".
  bool get isRosterLoaded => _rosterLoaded;

  /// Completes when the first load has finished, whether or not it could
  /// read the roster ([isRosterLoaded] says which).
  Future<void> get rosterReady => _initialLoadFuture;

  /// Adds [player], made on another device, with its sources connected and
  /// nothing downloaded. False when it was not added: the roster is not
  /// loaded, the id is taken or still being deleted, or one of its accounts
  /// belongs to a player here.
  Future<bool> addSyncedPlayer(PlayerWorkspacePlayer player) async {
    await _initialLoadFuture;
    if (!mounted || !_rosterLoaded) return false;
    if (_isPlayerDeleted(player.id) || _playerById(player.id) != null) {
      return false;
    }
    for (final account in player.allAccounts) {
      if (_syncedAccountOwner(account, except: player.id) != null) return false;
    }
    await _replaceSyncedPlayer(player, add: true);
    return true;
  }

  /// Replaces player [playerId] with [change] applied to its newest copy: a
  /// rename, a source added, or download options changed on another device.
  /// Sources are removed with [removeSyncedAccount], which also deletes
  /// their files.
  Future<void> updateSyncedPlayer(
    String playerId,
    PlayerWorkspacePlayer Function(PlayerWorkspacePlayer player) change,
  ) async {
    final player = _playerById(playerId);
    if (!mounted || player == null || _isPlayerDeleted(playerId)) return;
    final next = change(player);
    if (identical(next, player)) return;
    for (final account in next.allAccounts) {
      if (_syncedAccountOwner(account, except: playerId) != null) return;
    }
    await _replaceSyncedPlayer(next);
    await _registerPlayerGeneratedDatabasesBestEffort(next);
  }

  /// Removes [account] from player [playerId], whichever player is
  /// selected: a source removed on another device. Its downloaded games and
  /// the Combined database built from them are deleted, as when the reader
  /// removes it here.
  Future<void> removeSyncedAccount(
    String playerId,
    PlayerWorkspaceAccount account,
  ) async {
    final player = _playerById(playerId);
    if (!mounted || player == null || _isPlayerDeleted(playerId)) return;
    if (state.selectedPlayerId == playerId) {
      await removeAccountEntry(account);
      return;
    }
    final existing = _matchingAccount(player, account);
    if (existing == null) return;
    final canceledScopes = _cancelOperation(_accountOperationKey(existing));
    await _waitForScopes(canceledScopes);
    await _deleteCombinedGeneratedData(_latestPlayer(player));
    await _deleteAccountGeneratedData(existing);
    // Its Combined database is rebuilt when the player is next opened.
    await _replaceSyncedPlayer(
      _latestPlayer(player).withoutAccountEntry(existing),
    );
  }

  PlayerWorkspacePlayer? _syncedAccountOwner(
    PlayerWorkspaceAccount account, {
    required String except,
  }) {
    for (final candidate in state.players) {
      if (candidate.id == except) continue;
      if (candidate
          .accountsFor(account.source)
          .any((existing) => existing.identityKey == account.identityKey)) {
        return candidate;
      }
    }
    return null;
  }

  Future<void> _replaceSyncedPlayer(
    PlayerWorkspacePlayer player, {
    bool add = false,
  }) async {
    if (_isPlayerDeleted(player.id)) return;
    if (!add && _playerById(player.id) == null) return;
    final players = <PlayerWorkspacePlayer>[
      for (final existing in state.players)
        if (existing.id != player.id) existing,
      player,
    ]..sort((a, b) => b.createdAtMs.compareTo(a.createdAtMs));
    state = state.copyWith(players: List.unmodifiable(players));
    await _persist();
  }

  Future<void> _upsertPlayer(
    PlayerWorkspacePlayer player, {
    required bool select,
    bool ownProfile = false,
  }) async {
    if (_isPlayerDeleted(player.id)) return;
    if (!(_capacityGuard?.call(player, ownProfile: ownProfile) ?? true)) {
      throw const DesktopPremiumRequiredException('prep_capacity');
    }
    final players = <PlayerWorkspacePlayer>[
      for (final existing in state.players)
        if (existing.id != player.id) existing,
      player,
    ]..sort((a, b) => b.createdAtMs.compareTo(a.createdAtMs));
    state = state.copyWith(
      players: List.unmodifiable(players),
      selectedPlayerId: select ? player.id : state.selectedPlayerId,
      isLoading: false,
      clearError: true,
    );
    await _persist();
  }

  Future<void> _persist() async {
    final snapshot = PlayerWorkspaceSnapshot(
      players: state.players,
      pendingDeletions: List<PlayerWorkspacePlayer>.unmodifiable(
        _pendingPlayerDeletions.values,
      ),
      pendingDeletionExtraPaths:
          Map<String, List<String>>.unmodifiable(<String, List<String>>{
            for (final entry in _pendingPlayerDeletionExtraPaths.entries)
              if (_pendingPlayerDeletions.containsKey(entry.key) &&
                  entry.value.isNotEmpty)
                entry.key: List<String>.unmodifiable(entry.value),
          }),
      selectedPlayerId: state.selectedPlayerId,
    );
    final previousWrite = _snapshotWriteQueue;
    final write = () async {
      try {
        await previousWrite;
      } catch (_) {
        // A later state must still get a chance to persist after an earlier
        // storage failure. The caller of that earlier write already receives
        // its original error.
      }
      await _workspaceRepository.saveSnapshot(snapshot);
    }();
    _snapshotWriteQueue = write;
    await write;
  }

  PlayerWorkspacePlayer _latestPlayer(PlayerWorkspacePlayer fallback) {
    return _playerById(fallback.id) ?? fallback;
  }

  PlayerWorkspacePlayer? _canonicalChessEverPlayer(GamebasePlayer player) {
    final fideId = _normalizedPlayerFideId(player.fideId);
    if (fideId != null) {
      for (final candidate in state.players) {
        if (_normalizedPlayerFideId(candidate.fideId) == fideId) {
          return candidate;
        }
      }
    }

    final chessEverPlayerId = _normalizedPlayerExternalId(player.id);
    if (chessEverPlayerId == null) return null;
    for (final candidate in state.players) {
      if (_normalizedPlayerExternalId(candidate.chesseverPlayerId) ==
          chessEverPlayerId) {
        return candidate;
      }
      for (final account in candidate.accountsFor(
        PlayerWorkspaceSource.chessever,
      )) {
        if (_normalizedPlayerExternalId(account.externalId) ==
            chessEverPlayerId) {
          return candidate;
        }
      }
    }
    return null;
  }

  void _ensureExternalAccountCanAttach(
    PlayerWorkspaceAccount account, {
    required String playerId,
  }) {
    if (!_isExternalPlayerAccountSource(account.source)) return;
    for (final candidate in state.players) {
      if (candidate.id == playerId) continue;
      final ownsIdentity = candidate
          .accountsFor(account.source)
          .any((existing) => existing.identityKey == account.identityKey);
      if (!ownsIdentity) continue;
      final username = account.username.trim();
      final accountDescription =
          username.isEmpty
              ? '${account.source.label} account'
              : '${account.source.label} account "$username"';
      final ownerFideId = _normalizedPlayerFideId(candidate.fideId);
      final ownerDescription =
          '"${candidate.displayName}"'
          '${ownerFideId == null ? '' : ' (FIDE $ownerFideId)'}';
      throw StateError(
        'The $accountDescription is already attached to $ownerDescription. '
        'Open that player workspace to manage it.',
      );
    }
  }

  PlayerWorkspacePlayer? _playerById(String playerId) {
    for (final candidate in state.players) {
      if (candidate.id == playerId) return candidate;
    }
    return null;
  }

  bool _isPlayerDeleted(String playerId) =>
      _deletedPlayerIds.contains(playerId);

  bool _hasActiveSourceOperations(String playerId) {
    return _inFlightOperationScopes.any(
      (scope) =>
          scope.playerId == playerId &&
          scope.key != _sourceOperationKey(PlayerWorkspaceSource.combined),
    );
  }

  void _cancelCombinedRebuildForPlayer(String playerId) {
    // A source change must be allowed to schedule a fresh Combined rebuild
    // even while the canceled rebuild is still unwinding.
    _combinedRebuildFutures.remove(playerId);
    final key = _sourceOperationKey(PlayerWorkspaceSource.combined);
    final scopes = <_PlayerWorkspaceOperationScope>[
      for (final scope in _inFlightOperationScopes)
        if (scope.key == key && scope.playerId == playerId) scope,
    ];
    if (scopes.isEmpty) return;
    _combinedRebuildGeneration++;
    for (final scope in scopes) {
      scope.cancel();
      _clearOperationForScope(scope);
    }
  }

  _PlayerWorkspaceOperationScope _startOperationScope(
    String playerId,
    String key,
  ) {
    final previous = _operationScopes[key];
    previous?.cancel();
    final scope = _PlayerWorkspaceOperationScope(
      playerId: playerId,
      key: key,
      token: OperationCancellationToken(),
    );
    _operationScopes[key] = scope;
    _inFlightOperationScopes.add(scope);
    return scope;
  }

  void _finishOperationScope(_PlayerWorkspaceOperationScope scope) {
    _inFlightOperationScopes.remove(scope);
    if (identical(_operationScopes[scope.key], scope)) {
      _operationScopes.remove(scope.key);
    }
    scope.complete();
  }

  List<_PlayerWorkspaceOperationScope> _cancelPlayerOperations(
    String playerId,
  ) {
    final scopes = <_PlayerWorkspaceOperationScope>[
      for (final scope in _inFlightOperationScopes)
        if (scope.playerId == playerId) scope,
    ];
    for (final scope in scopes) {
      scope.cancel();
      _clearOperationForScope(scope);
    }
    return scopes;
  }

  List<_PlayerWorkspaceOperationScope> _cancelOperation(String key) {
    final scopes = <_PlayerWorkspaceOperationScope>[
      for (final scope in _inFlightOperationScopes)
        if (scope.key == key) scope,
    ];
    if (scopes.isEmpty) return const <_PlayerWorkspaceOperationScope>[];
    for (final scope in scopes) {
      scope.cancel();
    }
    _clearOperation(key);
    return scopes;
  }

  Future<void> _waitForScopes(
    List<_PlayerWorkspaceOperationScope> scopes, {
    Duration timeout = const Duration(seconds: 8),
  }) async {
    if (scopes.isEmpty) return;
    try {
      await Future.wait<void>(
        scopes.map((scope) => scope.done.future),
      ).timeout(timeout);
    } on TimeoutException {
      // Deletion and app close must continue even if a third-party request does
      // not observe cancellation promptly. Late writes are still ignored by the
      // deleted-player guard.
    }
  }

  Future<void> _waitForScopesToFinish(
    List<_PlayerWorkspaceOperationScope> scopes,
  ) async {
    if (scopes.isEmpty) return;
    final stopwatch = Stopwatch()..start();
    var reportedWaiting = false;
    final timer = Timer.periodic(const Duration(seconds: 2), (_) {
      reportedWaiting = true;
      localChessLog.breadcrumb(
        'Player deletion waiting for active operations',
        category: 'player.delete',
        context: <String, Object?>{
          'operationCount': scopes.length,
          'elapsedMs': stopwatch.elapsedMilliseconds,
        },
      );
    });
    try {
      await Future.wait<void>(scopes.map((scope) => scope.done.future));
    } finally {
      timer.cancel();
      stopwatch.stop();
      if (reportedWaiting) {
        localChessLog.breadcrumb(
          'Player deletion active operations finished',
          category: 'player.delete',
          context: <String, Object?>{
            'operationCount': scopes.length,
            'elapsedMs': stopwatch.elapsedMilliseconds,
          },
        );
      }
    }
  }

  Map<String, PlayerWorkspaceOperation> _operationsWithoutPlayer(
    String playerId,
  ) {
    if (state.operations.isEmpty) return state.operations;
    final blockedKeys = <String>{
      for (final scope in _operationScopes.values)
        if (scope.playerId == playerId) scope.key,
    };
    if (blockedKeys.isEmpty) return state.operations;
    return Map.unmodifiable(<String, PlayerWorkspaceOperation>{
      for (final entry in state.operations.entries)
        if (!blockedKeys.contains(entry.key)) entry.key: entry.value,
    });
  }

  PlayerWorkspaceAccount? _matchingAccount(
    PlayerWorkspacePlayer player,
    PlayerWorkspaceAccount account,
  ) {
    for (final candidate in _latestPlayer(player).accountsFor(account.source)) {
      if (candidate.identityKey == account.identityKey) return candidate;
    }
    return null;
  }

  PlayerWorkspaceAccount? _accountForGeneratedPath(
    PlayerWorkspacePlayer player,
    String path,
  ) {
    for (final account in _latestPlayer(player).allAccounts) {
      if (_pathMatches(account.pgnPath, path)) return account;
    }
    return null;
  }

  PlayerWorkspacePlayer? _playerForGeneratedPaths(Iterable<String> paths) {
    final canonicalPaths =
        paths
            .map(_canonicalWorkspacePath)
            .where((path) => path.isNotEmpty)
            .toSet();
    if (canonicalPaths.isEmpty) return null;
    for (final player in state.players) {
      for (final path in _generatedDatabasePaths(player)) {
        if (canonicalPaths.contains(_canonicalWorkspacePath(path))) {
          return player;
        }
      }
    }
    return null;
  }

  Future<void> _removePlayerAfterExternalLibraryDelete(
    PlayerWorkspacePlayer player, {
    Iterable<String> deletedPaths = const <String>[],
  }) async {
    await _queuePlayerDeletion(player, extraPaths: deletedPaths);
  }

  Future<void> _removeAccountAfterExternalLibraryDelete(
    PlayerWorkspacePlayer player,
    PlayerWorkspaceAccount account,
  ) async {
    final latest = _latestPlayer(player);
    final existing = _matchingAccount(latest, account);
    if (existing == null) return;
    _pendingCombinedRebuildPlayerIds.remove(latest.id);
    _combinedRebuildGeneration++;
    _cancelCombinedRebuildForPlayer(latest.id);
    final canceledScopes = _cancelOperation(_accountOperationKey(existing));
    await _waitForScopes(canceledScopes);
    final combinedPath = latest.combinedPgnPath?.trim();
    if (combinedPath != null && combinedPath.isNotEmpty) {
      await _deleteGeneratedDatabasePathBestEffort(combinedPath);
    }
    final nextPlayer =
        _latestPlayer(
          latest,
        ).withoutAccountEntry(existing).withoutCombinedDatabase();
    await _upsertPlayer(
      nextPlayer,
      select: state.selectedPlayerId == latest.id,
    );
  }

  Future<void> _clearCombinedDatabaseAfterExternalLibraryDelete(
    PlayerWorkspacePlayer player,
    String deletedPath,
  ) async {
    final latest = _latestPlayer(player);
    if (!_pathMatches(latest.combinedPgnPath, deletedPath)) {
      return;
    }
    _pendingCombinedRebuildPlayerIds.remove(latest.id);
    _combinedRebuildGeneration++;
    _cancelCombinedRebuildForPlayer(latest.id);
    final nextPlayer = latest.withoutCombinedDatabase();
    if (identical(nextPlayer, latest)) return;
    await _upsertPlayer(
      nextPlayer,
      select: state.selectedPlayerId == latest.id,
    );
  }

  Future<DateTime?> _latestStoredGameDate(
    PlayerWorkspaceAccount account,
  ) async {
    final path = account.pgnPath?.trim();
    if (path == null || path.isEmpty) return null;
    return _workspaceRepository.latestPgnGameDate(path);
  }

  Set<String> _playerDeletionStoredPaths(PlayerWorkspacePlayer player) =>
      <String>{
        ..._generatedDatabasePaths(player),
        ...?_pendingPlayerDeletionExtraPaths[player.id],
      };

  Future<void> _deletePlayerGeneratedData(
    PlayerWorkspacePlayer player, {
    Iterable<String> extraPaths = const <String>[],
  }) async {
    var stage = 'resolve_targets';
    try {
      final storedPaths = <String>{
        for (final account in player.allAccounts)
          if (account.pgnPath?.trim().isNotEmpty == true)
            account.pgnPath!.trim(),
        if (player.combinedPgnPath?.trim().isNotEmpty == true)
          player.combinedPgnPath!.trim(),
        for (final path in extraPaths)
          if (path.trim().isNotEmpty) path.trim(),
      };
      final cleanup = await _workspaceRepository.playerWorkspaceCleanupTargets(
        player.id,
        storedPaths: storedPaths,
      );
      final paths = cleanup.sourcePaths;
      final cacheScopes = cleanup.cacheScopes;
      _playerCleanupCacheGuards.putIfAbsent(
        player.id,
        () => _localRepository.acquireCacheDeletionGuard(cacheScopes),
      );
      if (cleanup.rejectedPathCount > 0) {
        localChessLog.breadcrumb(
          'Player deletion rejected unowned stored paths',
          category: 'player.delete',
          context: <String, Object?>{
            'rejectedPathCount': cleanup.rejectedPathCount,
          },
        );
      }
      // Hide every owned local database before removing files. Marking is cheap,
      // idempotent, and serialized through the shared cache writer queue. A
      // persisted pending deletion retries this sequence after a restart.
      stage = 'mark_cache';
      await _localRepository.markCachedSourcesDeleted(cacheScopes);
      stage = 'unregister_library';
      await _unregisterPlayerWorkspaceForDeletion(player, extraPaths: paths);
      stage = 'delete_files';
      for (final path in paths) {
        await _deleteGeneratedSourceFile(path);
      }
      stage = 'delete_folder';
      await _workspaceRepository.deleteStoredPlayerWorkspaceDirectories(
        player.id,
        storedPaths: paths,
      );
      await _workspaceRepository.deletePlayerWorkspaceDirectory(player.id);
      // Purge exactly this player's tombstoned sources in one connection.
      // Batches start small and grow only while each stays a few ms long, so
      // other queued cache writes keep interleaving with the purge.
      stage = 'purge_cache';
      await _localRepository.deleteCachedSourcesAwaitingPurge(
        sourcePaths: cacheScopes,
        batchSize: 128,
        cleanupOrphanMetadata: false,
        checkpoint: false,
      );
    } catch (error, stackTrace) {
      Error.throwWithStackTrace(
        _PlayerDeletionCleanupFailure(stage, error),
        stackTrace,
      );
    }
  }

  Future<void> _deleteGeneratedSourceFile(String? path) async {
    final clean = path?.trim();
    if (clean == null || clean.isEmpty) return;
    try {
      await _workspaceRepository.deleteSourcePgnFile(clean);
    } finally {
      await _unregisterPlayerDatabasePathBestEffort(clean);
    }
  }

  Future<void> _deleteAccountGeneratedData(
    PlayerWorkspaceAccount account,
  ) async {
    await _deleteGeneratedDatabasePath(account.pgnPath);
  }

  Future<void> _deleteCombinedGeneratedData(
    PlayerWorkspacePlayer player,
  ) async {
    await _deleteGeneratedDatabasePath(player.combinedPgnPath);
  }

  Future<void> _deleteGeneratedDatabasePath(String? path) async {
    final clean = path?.trim();
    if (clean == null || clean.isEmpty) return;
    try {
      await _workspaceRepository.deleteSourcePgnFile(clean);
      // Account removal may immediately rebuild Combined at the same path.
      // Finish the exact cache delete first so its deletion guard cannot cancel
      // that replacement import after it has already started.
      await _localRepository.deleteCachedSource(clean);
    } finally {
      await _unregisterPlayerDatabasePathBestEffort(clean);
    }
  }

  Future<void> _deleteGeneratedDatabasePathBestEffort(String? path) async {
    final clean = path?.trim();
    if (clean == null || clean.isEmpty) return;
    try {
      await _workspaceRepository.deleteSourcePgnFile(clean);
      _localRepository.scheduleCachedSourceDelete(sourcePath: clean);
    } catch (error, stackTrace) {
      _debugPlayerWorkspaceFailure(
        'delete generated player database',
        error,
        stackTrace,
      );
    } finally {
      await _unregisterPlayerDatabasePathBestEffort(clean);
    }
  }

  Future<void> _waitForInitialLoadIfNeeded() async {
    if (!state.isLoading) return;
    try {
      await _initialLoadFuture;
    } catch (_) {
      // load() records the visible error in state. External Library sync should
      // then no-op against the current state instead of throwing from a delete.
    }
  }

  bool _playerHasSourcePgns(PlayerWorkspacePlayer player) {
    return player.allAccounts.any(
      (account) => account.pgnPath?.trim().isNotEmpty == true,
    );
  }

  Iterable<String> _generatedDatabasePaths(PlayerWorkspacePlayer player) sync* {
    for (final account in player.allAccounts) {
      final path = account.pgnPath?.trim();
      if (path != null && path.isNotEmpty) yield path;
    }
    final combinedPath = player.combinedPgnPath?.trim();
    if (combinedPath != null && combinedPath.isNotEmpty) yield combinedPath;
  }

  void _reportSourceStarted(
    PlayerWorkspacePlayer player,
    PlayerWorkspaceAccount account,
    String key, {
    required bool reinstall,
    bool? firstDownload,
    int? expectedGames,
    ImportExpectedKind expectedKind = ImportExpectedKind.about,
  }) {
    final reporter = importReporter;
    final source = importSourceFor(account.source);
    if (reporter == null || source == null) return;
    _operationJobIds[key] = player.id;
    // The same name every other surface shows for this source.
    final label = account.sourceIdentityLine;
    reporter.taskStarted(
      profileId: player.id,
      profileName: player.displayName,
      accountKey: key,
      source: source,
      label: label,
      reinstall: reinstall,
      firstDownload:
          firstDownload ?? (account.pgnPath?.trim().isNotEmpty != true),
      expectedGames:
          expectedGames != null && expectedGames > 0 ? expectedGames : null,
      expectedKind: expectedKind,
    );
  }

  void _reportSourceProgress(String key, String message, double? fraction) {
    final profileId = _operationJobIds[key];
    if (profileId == null) return;
    importReporter?.taskProgress(
      profileId: profileId,
      accountKey: key,
      message: message,
      fraction: fraction,
    );
  }

  void _reportSourceCommitted(
    String key, {
    required int gameCount,
    required int newGames,
  }) {
    final profileId = _operationJobIds[key];
    if (profileId == null) return;
    importReporter?.taskCommitted(
      profileId: profileId,
      accountKey: key,
      gameCount: gameCount,
      newGames: newGames,
    );
  }

  void _reportSourceCursor(String key, Map<String, Object?> fields) {
    final profileId = _operationJobIds[key];
    if (profileId == null) return;
    importReporter?.taskCursor(
      profileId: profileId,
      accountKey: key,
      fields: fields,
    );
  }

  void _reportSourceSignal(String key, PlayerWorkspaceSourceSignal signal) {
    final profileId = _operationJobIds[key];
    if (profileId == null) return;
    importReporter?.taskSignal(
      profileId: profileId,
      accountKey: key,
      signal: signal,
    );
  }

  void _reportSourceReceiving(
    String key, {
    required int? expected,
    required int gamesRead,
    required Map<String, Object?> cursor,
  }) {
    final profileId = _operationJobIds[key];
    if (profileId == null) return;
    importReporter?.taskReceiving(
      profileId: profileId,
      accountKey: key,
      expected: expected,
      gamesRead: gamesRead,
      cursor: cursor,
    );
  }

  void _reportSourceBatch(
    String key, {
    required int gamesRead,
    required int fileGames,
    required int newGames,
    required Map<String, Object?> cursor,
  }) {
    final profileId = _operationJobIds[key];
    if (profileId == null) return;
    importReporter?.taskBatchCommitted(
      profileId: profileId,
      accountKey: key,
      gamesRead: gamesRead,
      fileGames: fileGames,
      newGames: newGames,
      cursor: cursor,
    );
  }

  void _reportSourceCancelled(String key) {
    final profileId = _operationJobIds[key];
    if (profileId == null) return;
    importReporter?.taskCancelled(profileId: profileId, accountKey: key);
  }

  bool _reportSourceFailed(String key, Object error) {
    final profileId = _operationJobIds[key];
    if (profileId == null) return false;
    return importReporter?.taskFailed(
          profileId: profileId,
          accountKey: key,
          error: error,
        ) ??
        false;
  }

  void _setOperation(
    String key,
    PlayerWorkspaceSource source,
    String message,
    double? progress,
  ) {
    final displayMessage = _operationMessageForDisplay(source, message);
    final current = state.operations[key];
    if (current != null &&
        current.source == source &&
        current.message == displayMessage &&
        current.progress == progress) {
      return;
    }
    final next = Map<String, PlayerWorkspaceOperation>.of(state.operations);
    next[key] = PlayerWorkspaceOperation(
      source: source,
      message: displayMessage,
      progress: progress,
    );
    state = state.copyWith(operations: Map.unmodifiable(next));
  }

  void _setScopedOperation(
    _PlayerWorkspaceOperationScope scope,
    String key,
    PlayerWorkspaceSource source,
    String message,
    double? progress,
  ) {
    if (!_scopeCanUpdateOperation(scope)) return;
    _setOperation(key, source, message, progress);
  }

  void _setOperationPhaseProgress(
    String key,
    PlayerWorkspaceSource source,
    String message,
    double? progress, {
    required double start,
    required double span,
  }) {
    final mapped =
        progress == null
            ? start.clamp(0.0, 1.0).toDouble()
            : (start + (progress.clamp(0.0, 1.0) * span))
                .clamp(0.0, 1.0)
                .toDouble();
    final currentProgress = state.operations[key]?.progress;
    final nextProgress =
        currentProgress == null || mapped > currentProgress
            ? mapped
            : currentProgress;
    _setOperation(key, source, message, nextProgress);
  }

  void _setScopedOperationPhaseProgress(
    _PlayerWorkspaceOperationScope scope,
    String key,
    PlayerWorkspaceSource source,
    String message,
    double? progress, {
    required double start,
    required double span,
    bool indeterminateWhenNull = false,
  }) {
    if (!_scopeCanUpdateOperation(scope)) return;
    _reportSourceProgress(key, message, progress);
    if (progress == null && indeterminateWhenNull) {
      _setOperation(key, source, message, null);
      return;
    }
    _setOperationPhaseProgress(
      key,
      source,
      message,
      progress,
      start: start,
      span: span,
    );
  }

  void _clearOperation(String key) {
    if (!state.operations.containsKey(key)) return;
    final next = Map<String, PlayerWorkspaceOperation>.of(state.operations)
      ..remove(key);
    state = state.copyWith(operations: Map.unmodifiable(next));
  }

  void _clearOperationForScope(_PlayerWorkspaceOperationScope scope) {
    if (!_scopeOwnsOperationKey(scope)) return;
    _clearOperation(scope.key);
  }

  bool _scopeCanUpdateOperation(_PlayerWorkspaceOperationScope scope) {
    return _scopeOwnsOperationKey(scope) && !scope.token.isCanceled;
  }

  bool _scopeOwnsOperationKey(_PlayerWorkspaceOperationScope scope) {
    return identical(_operationScopes[scope.key], scope);
  }

  Future<void> _registerPlayersGeneratedDatabasesBestEffort(
    Iterable<PlayerWorkspacePlayer> players,
  ) async {
    for (final player in players) {
      await _registerPlayerGeneratedDatabasesBestEffort(player);
    }
  }

  Future<void> _registerPlayerGeneratedDatabasesBestEffort(
    PlayerWorkspacePlayer player,
  ) async {
    final metadataByPath = <String, LocalLibraryEntryMetadata>{};
    for (final account in player.allAccounts) {
      final path = account.pgnPath?.trim();
      if (path == null || path.isEmpty) continue;
      metadataByPath[path] = _playerRegistryMetadata(
        player: player,
        source: account.source,
        gameCount: account.gameCount,
        indexedAtMs: account.lastSyncAtMs,
      );
    }
    final combinedPath = player.combinedPgnPath?.trim();
    if (combinedPath != null && combinedPath.isNotEmpty) {
      metadataByPath[combinedPath] = _playerRegistryMetadata(
        player: player,
        source: PlayerWorkspaceSource.combined,
        gameCount: player.combinedGameCount,
        indexedAtMs: player.combinedBuiltAtMs,
      );
    }
    await _registerPlayerDatabaseMetadataBestEffort(metadataByPath);
  }

  Future<void> _repairPersistedDownloadedStatsBestEffort() async {
    var changed = false;
    final repairedPlayers = <PlayerWorkspacePlayer>[];
    for (final player in state.players) {
      var nextPlayer = player;
      for (final account in player.allAccounts) {
        final repaired = await _repairedDownloadedAccountStats(
          nextPlayer,
          account,
        );
        if (repaired == null) continue;
        nextPlayer = nextPlayer.withAccount(repaired);
        changed = true;
      }
      final repairedCombined = await _repairedCombinedStats(nextPlayer);
      if (!identical(repairedCombined, nextPlayer)) {
        nextPlayer = repairedCombined;
        changed = true;
      }
      repairedPlayers.add(nextPlayer);
    }
    if (!changed) return;
    state = state.copyWith(players: List.unmodifiable(repairedPlayers));
    await _persist();
  }

  Future<PlayerWorkspaceAccount?> _repairedDownloadedAccountStats(
    PlayerWorkspacePlayer player,
    PlayerWorkspaceAccount account,
  ) async {
    final path = account.pgnPath?.trim();
    if (path == null || path.isEmpty) return null;
    if (!await _fileExistsBestEffort(path)) return null;
    final gen = _repairGeneration;
    try {
      final stats = await _awaitWithRepairTimeout(
        analyzePgnFileHeaderStats(
          path: path,
          aliases: _aliasesFor(player, account),
          playerFideId: player.fideId,
        ),
      );
      if (gen != _repairGeneration || stats == null) return null;
      if (stats.gameCount <= 0) return null;
      if (stats.gameCount == account.gameCount &&
          stats.winCount == account.winCount &&
          stats.drawCount == account.drawCount &&
          stats.lossCount == account.lossCount) {
        return null;
      }
      return account.copyWith(
        availableGameCount: _maxGameCount(<int>[
          account.availableGameCount,
          stats.gameCount,
        ]),
        gameCount: stats.gameCount,
        winCount: stats.winCount,
        drawCount: stats.drawCount,
        lossCount: stats.lossCount,
        clearError: true,
      );
    } catch (_) {
      return null;
    }
  }

  Future<PlayerWorkspacePlayer> _repairedCombinedStats(
    PlayerWorkspacePlayer player,
  ) async {
    // The previous Combined file/cache can still contain excluded games after
    // an interrupted options change. Rebuild it from the new sources first.
    if (player.combinedDownloadOptionsChanged) return player;
    final combinedPath = player.combinedPgnPath?.trim();
    if (combinedPath == null || combinedPath.isEmpty) return player;
    if (!await _fileExistsBestEffort(combinedPath)) return player;
    final gen = _repairGeneration;
    try {
      final stats = await _awaitWithRepairTimeout(
        _localRepository.localDatabaseResultStats(
          databasePath: combinedPath,
          playerAliases: _aliasesFor(player, null),
          playerFideId: player.fideId,
          preferDirectDatabase: true,
        ),
      );
      if (gen != _repairGeneration || stats == null) return player;
      if (stats.gameCount <= 0) return player;
      if (stats.gameCount == player.combinedGameCount &&
          stats.winCount == player.combinedWinCount &&
          stats.drawCount == player.combinedDrawCount &&
          stats.lossCount == player.combinedLossCount) {
        return player;
      }
      return player.copyWith(
        combinedGameCount: stats.gameCount,
        combinedWinCount: stats.winCount,
        combinedDrawCount: stats.drawCount,
        combinedLossCount: stats.lossCount,
      );
    } catch (_) {
      return player;
    }
  }

  /// Soft timeout for stats repair that cancels its timer on [dispose] so
  /// widget tests with FakeAsync never leave a pending 8s timer.
  Future<T?> _awaitWithRepairTimeout<T>(Future<T> future) {
    final completer = Completer<T?>();
    late final Timer timer;
    timer = Timer(_downloadedStatsRepairTimeout, () {
      if (!completer.isCompleted) completer.complete(null);
    });
    _repairTimeoutTimers.add(timer);

    future.then(
      (value) {
        if (!completer.isCompleted) completer.complete(value);
      },
      onError: (Object _, StackTrace __) {
        if (!completer.isCompleted) completer.complete(null);
      },
    );

    return completer.future.whenComplete(() {
      timer.cancel();
      _repairTimeoutTimers.remove(timer);
    });
  }

  Future<bool> _fileExistsBestEffort(String path) async {
    try {
      return await File(path).exists();
    } catch (_) {
      return false;
    }
  }

  Future<void> _registerPlayerDatabasePathBestEffort({
    required PlayerWorkspacePlayer player,
    required PlayerWorkspaceSource source,
    required String path,
    required int gameCount,
    required int? indexedAtMs,
  }) {
    final clean = path.trim();
    if (clean.isEmpty) return Future<void>.value();
    return _registerPlayerDatabaseMetadataBestEffort(
      <String, LocalLibraryEntryMetadata>{
        clean: _playerRegistryMetadata(
          player: player,
          source: source,
          gameCount: gameCount,
          indexedAtMs: indexedAtMs,
        ),
      },
    );
  }

  Future<void> _registerPlayerDatabaseMetadataBestEffort(
    Map<String, LocalLibraryEntryMetadata> metadataByPath,
  ) async {
    final registrar = _localDatabaseRegistrar;
    if (registrar == null || metadataByPath.isEmpty) return;
    try {
      await registrar(
        metadataByPath.keys.toList(growable: false),
        metadataByPath: metadataByPath,
      );
    } catch (error, stackTrace) {
      _debugPlayerWorkspaceRegistryFailure(
        'register generated player databases',
        error,
        stackTrace,
      );
    }
  }

  Future<void> _unregisterPlayerDatabasePathBestEffort(String path) async {
    final unregistrar = _localDatabaseUnregistrar;
    if (unregistrar == null) return;
    try {
      await unregistrar(path);
    } catch (error, stackTrace) {
      _debugPlayerWorkspaceRegistryFailure(
        'unregister generated player database',
        error,
        stackTrace,
      );
    }
  }

  Future<void> _unregisterPlayerWorkspaceForDeletion(
    PlayerWorkspacePlayer player, {
    Iterable<String> extraPaths = const <String>[],
  }) async {
    final unregistrar = _localDatabasePlayerUnregistrar;
    if (unregistrar == null) return;
    final paths = <String>{
      ..._generatedDatabasePaths(player),
      for (final path in extraPaths)
        if (path.trim().isNotEmpty) path.trim(),
    };
    try {
      await unregistrar(player.id, paths: paths);
    } catch (error, stackTrace) {
      _debugPlayerWorkspaceRegistryFailure(
        'unregister generated player workspace for deletion',
        error,
        stackTrace,
      );
      rethrow;
    }
  }
}

class _PlayerDeletionCleanupFailure implements Exception {
  const _PlayerDeletionCleanupFailure(this.stage, this.error);

  final String stage;
  final Object error;

  @override
  String toString() => 'Player deletion cleanup failed at $stage.';
}

String _playerDeletionFailureClass(Object error) {
  if (error is FileSystemException) return 'filesystem';
  if (isOperationCanceled(error)) return 'cancellation';
  if (error is StateError) return 'state';
  if (error is TimeoutException) return 'timeout';
  return 'other';
}

LocalLibraryEntryMetadata _playerRegistryMetadata({
  required PlayerWorkspacePlayer player,
  required PlayerWorkspaceSource source,
  required int gameCount,
  required int? indexedAtMs,
}) {
  return LocalLibraryEntryMetadata.playerWorkspace(
    playerId: player.id,
    playerName: player.displayName,
    playerWorkspaceSource: source.storageKey,
    gameCount: gameCount > 0 ? gameCount : null,
    indexedAt:
        indexedAtMs == null
            ? null
            : DateTime.fromMillisecondsSinceEpoch(indexedAtMs),
  );
}

void _debugPlayerWorkspaceRegistryFailure(
  String operation,
  Object error,
  StackTrace stackTrace,
) {
  _debugPlayerWorkspaceFailure(operation, error, stackTrace);
}

void _debugPlayerWorkspaceFailure(
  String operation,
  Object error,
  StackTrace stackTrace,
) {
  if (!kDebugMode) return;
  debugPrint('Player workspace $operation failed: $error\n$stackTrace');
}

String playerWorkspaceSourceOperationKey(PlayerWorkspaceSource source) =>
    _sourceOperationKey(source);

String _operationMessageForDisplay(
  PlayerWorkspaceSource source,
  String message,
) {
  final trimmed = message.trim();
  if (trimmed.isEmpty) return 'Working...';
  final lower = message.toLowerCase();
  if (source == PlayerWorkspaceSource.chessever) {
    return _chessEverOperationMessageForDisplay(trimmed);
  }
  if (lower.contains('delet')) {
    return 'Deleting local source files...';
  }
  if (source == PlayerWorkspaceSource.combined) {
    if (lower.contains('waiting')) return trimmed;
    return 'Building combined database...';
  }
  if (source == PlayerWorkspaceSource.manual) {
    if (lower.contains('scan')) return 'Scanning manual PGN...';
    return 'Importing manual PGN...';
  }
  if (lower.startsWith('preparing') && lower.contains('reinstall')) {
    return 'Preparing ${source.label} reinstall...';
  }
  if (lower.startsWith('preparing') && lower.contains('sync')) {
    return 'Preparing ${source.label} sync...';
  }
  // Only collapse true cache/snapshot noise. Detailed Lichess/Chess.com
  // progress ("Chess.com: 1/2 archives done; 42 games received...") must
  // pass through so determinate download UI can show archive progress.
  if (lower.contains('source cache') || lower.contains('source snapshot')) {
    if (source == PlayerWorkspaceSource.chesscom) {
      return 'Checking Chess.com source cache...';
    }
    return 'Downloading ${source.label} games...';
  }
  if (lower.startsWith('importing') ||
      lower.startsWith('reinstalling') ||
      lower.startsWith('saving') ||
      lower.startsWith('merging') ||
      lower.startsWith('preparing downloaded') ||
      lower.contains('downloaded pgn') ||
      lower.contains('local database') ||
      lower.contains('local cache') ||
      lower.contains('scan') ||
      lower.contains('finaliz')) {
    return 'Importing ${source.label} games...';
  }
  return trimmed;
}

String _chessEverOperationMessageForDisplay(String message) {
  final lower = message.toLowerCase();
  if (lower.contains('delet')) {
    return 'Deleting local source files...';
  }
  if (lower.startsWith('preparing') && lower.contains('reinstall')) {
    return 'Preparing ChessEver reinstall...';
  }
  if (lower.startsWith('preparing') && lower.contains('sync')) {
    return 'Preparing ChessEver sync...';
  }
  // Post-download local work: saving PGN, opening/migrating the local cache,
  // scanning, and finalizing. Keep these under "Importing..." so the UI does
  // not flip back to "Downloading..." while the bar is past the download phase.
  if (lower.startsWith('importing') ||
      lower.startsWith('reinstalling') ||
      lower.startsWith('saving') ||
      lower.startsWith('merging') ||
      lower.startsWith('preparing downloaded') ||
      lower.contains('downloaded pgn') ||
      lower.contains('local database') ||
      lower.contains('cache') ||
      lower.contains('scan') ||
      lower.contains('finaliz')) {
    return 'Importing ChessEver games...';
  }
  return 'Downloading ChessEver games...';
}

String playerWorkspaceAccountOperationKey(PlayerWorkspaceAccount account) =>
    _accountOperationKey(account);

String _sourceOperationKey(PlayerWorkspaceSource source) =>
    'source:${source.storageKey}';

String _accountOperationKey(PlayerWorkspaceAccount account) =>
    'account:${account.identityKey}';

bool _pathMatches(String? left, String right) {
  final a = _canonicalWorkspacePath(left);
  final b = _canonicalWorkspacePath(right);
  return a.isNotEmpty && a == b;
}

String _canonicalWorkspacePath(String? path) {
  final clean = path?.trim();
  if (clean == null || clean.isEmpty) return '';
  final normalized = p.normalize(clean);
  return hostIsWindows ? normalized.toLowerCase() : normalized;
}

String? _normalizedPlayerFideId(String? fideId) {
  final clean = fideId?.trim();
  if (clean == null || clean.isEmpty || clean == '?') return null;
  return clean;
}

String? _normalizedPlayerExternalId(String? externalId) {
  final clean = externalId?.trim().toLowerCase();
  if (clean == null || clean.isEmpty) return null;
  return clean;
}

bool _isExternalPlayerAccountSource(PlayerWorkspaceSource source) {
  return source == PlayerWorkspaceSource.lichess ||
      source == PlayerWorkspaceSource.chesscom;
}

int? _sinceMsFromGameDate(DateTime? date) {
  if (date == null) return null;
  return DateTime.utc(date.year, date.month, date.day).millisecondsSinceEpoch;
}

/// `since` for a Lichess or Chess.com refresh (hub import-progress contract
/// 4.6): an hour before the last sync when the scope is unchanged and the
/// account already has its file; the newest stored game's UTC day when the
/// last sync time is missing; nothing for a first download, a reinstall or
/// changed options.
@visibleForTesting
int? importRefreshSinceMs({
  required bool fresh,
  required int? lastSyncAtMs,
  required bool hasStoredGames,
  required DateTime? latestStoredGameDate,
}) {
  if (fresh) return null;
  if (hasStoredGames && lastSyncAtMs != null && lastSyncAtMs > 0) {
    return lastSyncAtMs - const Duration(hours: 1).inMilliseconds;
  }
  return _sinceMsFromGameDate(latestStoredGameDate);
}

/// `dateFrom` for a ChessEver refresh (contract 4.6): 1 January (UTC) of
/// the newest stored game's year, because Gamebase can store a year-only
/// date as 1 January and a day bound would skip such a game for good.
@visibleForTesting
DateTime? importChessEverDateFrom(DateTime? latestStoredGameDate) {
  if (latestStoredGameDate == null) return null;
  return DateTime.utc(latestStoredGameDate.year);
}

int? _expectedDownloadGameCount(
  PlayerWorkspaceAccount account, {
  required bool reinstall,
}) {
  if (reinstall) {
    final available = account.effectiveAvailableGameCount;
    return available > 0 ? available : null;
  }
  final remaining = account.remainingGameCount;
  if (remaining > 0) return remaining;
  if (account.gameCount <= 0 && account.effectiveAvailableGameCount > 0) {
    return account.effectiveAvailableGameCount;
  }
  return null;
}

int? _expectedChessEverDownloadGameCount(PlayerWorkspaceAccount account) {
  final available = account.effectiveAvailableGameCount;
  return available > 0 ? available : null;
}

int _maxGameCount(Iterable<int> counts) {
  var max = 0;
  for (final count in counts) {
    if (count > max) max = count;
  }
  return max;
}

List<String> _aliasesFor(
  PlayerWorkspacePlayer player,
  PlayerWorkspaceAccount? account,
) {
  final aliases = <String>{};

  void addAlias(String alias) {
    for (final variant in _playerNameAliasVariants(alias)) {
      aliases.add(variant);
    }
  }

  addAlias(player.displayName);
  if (player.title != null) addAlias('${player.title} ${player.displayName}');
  for (final sourceAccount in player.allAccounts) {
    addAlias(sourceAccount.username);
    final displayName = sourceAccount.displayName;
    if (displayName != null) addAlias(displayName);
  }
  if (account != null) {
    addAlias(account.username);
    final displayName = account.displayName;
    if (displayName != null) addAlias(displayName);
  }

  return aliases
      .where((alias) => alias.trim().isNotEmpty)
      .toList(growable: false);
}

Iterable<String> _playerNameAliasVariants(String raw) sync* {
  final clean = raw.trim();
  if (clean.isEmpty) return;

  final withoutTitle = _stripLeadingChessTitles(clean);
  final bases = <String>{clean, withoutTitle};
  for (final base in bases) {
    if (base.trim().isEmpty) continue;
    yield base;

    final commaInverted = _invertCommaName(base);
    if (commaInverted != null) yield commaInverted;

    final plainInverted = _invertPlainName(base);
    if (plainInverted != null) yield plainInverted;
  }
}

String _stripLeadingChessTitles(String raw) {
  var clean = raw.trim();
  final titlePattern = RegExp(
    r'^(?:GM|WGM|IM|WIM|FM|WFM|CM|WCM|NM|WNM|AGM|AIM|AFM|ACM)\.?\s+',
    caseSensitive: false,
  );
  while (true) {
    final next = clean.replaceFirst(titlePattern, '').trim();
    if (next == clean) return clean;
    clean = next;
  }
}

String? _invertCommaName(String raw) {
  final parts = raw
      .split(',')
      .map((part) => part.trim())
      .where((part) => part.isNotEmpty)
      .toList(growable: false);
  if (parts.length < 2) return null;
  final last = parts.first;
  final first = parts.skip(1).join(' ');
  if (first.isEmpty || last.isEmpty) return null;
  return '$first $last';
}

String? _invertPlainName(String raw) {
  if (raw.contains(',')) return null;
  final parts = raw
      .split(RegExp(r'\s+'))
      .map((part) => part.trim())
      .where((part) => part.isNotEmpty)
      .toList(growable: false);
  if (parts.length < 2) return null;
  return '${parts.last} ${parts.take(parts.length - 1).join(' ')}';
}

/// The import-progress contract's source for a workspace source; null for
/// Combined, which is the job's own Build step, not a source.
ImportSource? importSourceFor(PlayerWorkspaceSource source) =>
    switch (source) {
      PlayerWorkspaceSource.lichess => ImportSource.lichess,
      PlayerWorkspaceSource.chesscom => ImportSource.chesscom,
      PlayerWorkspaceSource.chessever => ImportSource.chessever,
      PlayerWorkspaceSource.manual => ImportSource.pgnFile,
      PlayerWorkspaceSource.combined => null,
    };
