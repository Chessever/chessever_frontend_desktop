import 'dart:async';

import 'package:chessever/desktop/events/phone_event_header.dart';
import 'package:chessever/desktop/widgets/phone_discovery.dart'
    show PhoneDiscoveryPage;
import 'package:chessever/desktop/events/phone_event_swipe.dart';
import 'package:chessever/desktop/widgets/desktop_tappable.dart';
import 'package:chessever/desktop/shell/compact_web_layout.dart';
import 'package:chessever/desktop/shell/phone_web_home.dart';
import 'package:chessever/desktop/rankings/rankings_reader.dart';
import 'package:chessever/desktop/rankings/rankings_location.dart'
    show RankingList, RankingGroup, rankingCategory;
import 'package:chessever/providers/favorite_players_provider.dart';
import 'package:chessever/repository/gamebase/gamebase_repository.dart'
    show gamebaseRepositoryProvider;

import 'package:chessever/desktop/widgets/desktop_scroll_controller.dart';
import 'package:chessever/desktop/auth/desktop_access_admission.dart';
import 'package:chessever/desktop/auth/desktop_access_context.dart';
import 'package:chessever/desktop/auth/desktop_access_decision.dart';
import 'package:chessever/desktop/auth/desktop_access_policy.dart';
import 'package:chessever/desktop/auth/desktop_access_providers.dart';
import 'package:chessever/desktop/auth/web_prep_access.dart';
import 'package:chessever/desktop/auth/web_pgn_access.dart';
import 'package:chessever/desktop/widgets/desktop_paywall_button.dart';
import 'package:chessever/desktop/widgets/desktop_paywall_dialog.dart';

import 'dart:io';
import 'dart:math' as math;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:forui/forui.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/models/player_source_label.dart';
import 'package:chessever/desktop/models/player_stats.dart'
    show PlayerResultTally;
import 'package:chessever/desktop/models/player_workspace_models.dart';
import 'package:chessever/desktop/panes/library_pane.dart'
    show
        DatabaseWorkspaceArgs,
        LocalDatabaseWorkspaceKey,
        openDatabaseWorkspaceTab;
import 'package:chessever/desktop/services/local_chess_drop_zone.dart';
import 'package:chessever/desktop/services/local_chess_database_repository.dart';
import 'package:chessever/desktop/services/local_chess_file_scanner.dart';
import 'package:chessever/desktop/services/local_chess_game_filter.dart';
import 'package:chessever/desktop/services/operation_cancellation.dart';
import 'package:chessever/desktop/services/player_pgn_catalog.dart';
import 'package:chessever/desktop/services/player_opening_tree_builder.dart';
import 'package:chessever/desktop/services/web_file_intake.dart';
import 'package:chessever/desktop/state/active_board_game.dart';
import 'package:chessever/desktop/state/active_player.dart'
    show PlayerProfileArgs, PlayerProfileSection;
import 'package:chessever/desktop/widgets/player_profile_view.dart'
    show PlayerProfileView, PhonePrepProfileContent;
import 'package:chessever/desktop/widgets/phone_profile_sources.dart';
import 'package:chessever/desktop/state/board_explorer_scope.dart';
import 'package:chessever/desktop/state/desktop_tabs.dart';
import 'package:chessever/desktop/utils/player_build_tree_filters.dart';
import 'package:chessever/screens/gamebase/models/gamebase_player.dart';
import 'package:chessever/desktop/state/local_chess_library.dart';
import 'package:chessever/desktop/state/local_library_registry.dart';
import 'package:chessever/desktop/services/import_jobs/import_job_model.dart';
import 'package:chessever/desktop/services/import_jobs/import_progress_copy.dart';
import 'package:chessever/desktop/services/desktop_web_navigation.dart';
import 'package:chessever/desktop/site_pages/site_page_model.dart';
import 'package:chessever/desktop/state/import_jobs.dart';
import 'package:chessever/desktop/widgets/desktop_toast.dart';
import 'package:chessever/desktop/state/known_online_accounts.dart';
import 'package:chessever/desktop/state/player_source_preview.dart';
import 'package:chessever/desktop/models/player_source_preview.dart';
import 'package:chessever/desktop/widgets/import_progress/import_progress_widgets.dart';
import 'package:chessever/desktop/state/player_workspace.dart';
import 'package:chessever/desktop/state/prepare_location.dart';
import 'package:chessever/desktop/widgets/library/local_chess_files_view.dart';
import 'package:chessever/desktop/widgets/page_scaffold.dart';
import 'package:chessever/desktop/widgets/player_source_selector.dart';
import 'package:chessever/desktop/widgets/player_stats_dashboard.dart';
import 'package:chessever/desktop/widgets/collapsed_header_bar.dart';
import 'package:chessever/desktop/widgets/collapsing_header.dart';
import 'package:chessever/desktop/widgets/desktop_dialog_button.dart';
import 'package:chessever/desktop/widgets/desktop_overflow_menu.dart';
import 'package:chessever/desktop/widgets/desktop_player_title_chip.dart';
import 'package:chessever/desktop/widgets/desktop_search_field.dart';
import 'package:chessever/desktop/widgets/desktop_segmented_tabs.dart';
import 'package:chessever/desktop/widgets/desktop_tooltip.dart';
import 'package:chessever/desktop/widgets/desktop_toolbar_pill_button.dart';
import 'package:chessever/desktop/widgets/player_download_options_dialog.dart';
import 'package:chessever/desktop/widgets/library/local_tree_action_button.dart';
import 'package:chessever/desktop/widgets/notation_opening_panel.dart';
import 'package:chessever/screens/favorites/tabs/favorites_players_tab.dart'
    show playerPhotoProvider;
import 'package:chessever/screens/gamebase/models/models.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:chessever/utils/png_asset.dart';
import 'package:chessever/widgets/federation_flag.dart';
import 'package:chessever/widgets/player_initials_avatar.dart';
import 'package:chessever/utils/host_platform.dart';
import 'package:chessever/desktop/widgets/desktop_spinner.dart';
import 'package:chessever/desktop/widgets/desktop_linear_progress.dart';

import '../widgets/motion_translate.dart';

part 'phone_prep_home.dart';
part 'phone_prep_games.dart';
part 'phone_prep_events.dart';
part 'phone_prep_profile.dart';
part 'phone_prep_sources.dart';

const _startingFen = 'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1';

@visibleForTesting
String playerWorkspaceDisplayName(PlayerWorkspacePlayer player) {
  final displayName = player.displayName.trim();
  final title = player.title?.trim();
  if (displayName.isEmpty || title == null || title.isEmpty) {
    return displayName;
  }
  return displayName.replaceFirst(
    RegExp('^${RegExp.escape(title)}\\s+', caseSensitive: false),
    '',
  );
}

/// Canonical order for the player’s accounts and download choices.
///
/// Kept as a single testable value so the generated Combined database cannot
/// silently drift below Manual PGN again when source cards are rearranged.
@visibleForTesting
const playerWorkspaceSourceRailOrder = <PlayerWorkspaceSource>[
  PlayerWorkspaceSource.chessever,
  PlayerWorkspaceSource.lichess,
  PlayerWorkspaceSource.chesscom,
  PlayerWorkspaceSource.combined,
  PlayerWorkspaceSource.manual,
];

final _cachedPlayerWorkspaceTreeIndexProvider = FutureProvider.autoDispose
    .family<PlayerOpeningTreeIndex?, String>((ref, path) async {
      final clean = path.trim();
      if (clean.isEmpty) return null;
      final liveIndex = ref.watch(
        localChessLibraryProvider.select((state) {
          final node = state.source?.nodeForPath(clean);
          if (node is! LocalChessFileNode) return null;
          final index = node.openingTreeIndex;
          return index?.isUsable == true ? index : null;
        }),
      );
      if (liveIndex != null) return liveIndex;
      final index = ref
          .read(localChessDatabaseRepositoryProvider)
          .loadCompactOpeningTreeIndexForDatabase(databasePath: clean);
      return index?.isUsable == true ? index : null;
    });

@visibleForTesting
final playerWorkspaceGamesSourceProvider = FutureProvider.autoDispose
    .family<LocalChessSource, LocalDatabaseWorkspaceKey>((ref, key) async {
      return PlayerPgnCatalog.instance.load(key.path);
    });

@immutable
class _PlayerTreeBuildState {
  const _PlayerTreeBuildState({
    this.progressByPath = const <String, LocalChessTreeBuildProgress>{},
    this.indexByPath = const <String, PlayerOpeningTreeIndex>{},
  });

  final Map<String, LocalChessTreeBuildProgress> progressByPath;
  final Map<String, PlayerOpeningTreeIndex> indexByPath;

  LocalChessTreeBuildProgress? progressFor(String path) =>
      progressByPath[localChessInputPathKey(path)];

  PlayerOpeningTreeIndex? indexFor(String path) =>
      indexByPath[localChessInputPathKey(path)];
}

class _PlayerTreeBuildController extends StateNotifier<_PlayerTreeBuildState> {
  _PlayerTreeBuildController(this._repository)
    : super(const _PlayerTreeBuildState());

  final LocalChessDatabaseRepository _repository;
  final Map<String, OperationCancellationToken> _tokens =
      <String, OperationCancellationToken>{};
  final Map<String, Future<PlayerOpeningTreeIndex?>> _builds =
      <String, Future<PlayerOpeningTreeIndex?>>{};

  Future<PlayerOpeningTreeIndex?> build(String path) {
    final key = localChessInputPathKey(path);
    final active = _builds[key];
    if (active != null) return active;
    final token = OperationCancellationToken();
    _tokens[key] = token;
    _setProgress(
      key,
      LocalChessTreeBuildProgress(
        path: path,
        phase: LocalChessTreeBuildPhase.queued,
        fraction: 0,
        message: 'Preparing PGN tree...',
      ),
    );
    late final Future<PlayerOpeningTreeIndex?> task;
    task = _runBuild(path, key, token).whenComplete(() {
      if (identical(_tokens[key], token)) _tokens.remove(key);
      if (identical(_builds[key], task)) _builds.remove(key);
    });
    _builds[key] = task;
    return task;
  }

  Future<PlayerOpeningTreeIndex?> _runBuild(
    String path,
    String key,
    OperationCancellationToken token,
  ) async {
    final startedAtMs = DateTime.now().millisecondsSinceEpoch;
    try {
      final result = await _repository.rebuildOpeningTreeFromPgnFile(
        databasePath: path,
        cancellationToken: token,
        onProgress: (progress) {
          if (token.isCanceled || !identical(_tokens[key], token)) return;
          final message = progress.message.toLowerCase();
          final phase =
              message.contains('publish') ||
                      message.contains('saving') ||
                      message.contains('finaliz')
                  ? LocalChessTreeBuildPhase.persisting
                  : LocalChessTreeBuildPhase.building;
          _setProgress(
            key,
            LocalChessTreeBuildProgress(
              path: path,
              phase: phase,
              fraction: progress.fraction,
              message: progress.message,
              startedAtMs: startedAtMs,
              updatedAtMs: DateTime.now().millisecondsSinceEpoch,
            ),
          );
        },
      );
      token.throwIfCanceled();
      final index = result?.index;
      if (index?.isUsable != true) {
        throw StateError('Opening tree build did not produce an index.');
      }
      final nextIndexes = Map<String, PlayerOpeningTreeIndex>.of(
        state.indexByPath,
      )..[key] = index!;
      final nextProgress = Map<String, LocalChessTreeBuildProgress>.of(
        state.progressByPath,
      )..remove(key);
      state = _PlayerTreeBuildState(
        progressByPath: Map.unmodifiable(nextProgress),
        indexByPath: Map.unmodifiable(nextIndexes),
      );
      return index;
    } catch (error) {
      if (token.isCanceled || isOperationCanceled(error)) {
        _removeProgress(key);
        return null;
      }
      _setProgress(
        key,
        LocalChessTreeBuildProgress(
          path: path,
          phase: LocalChessTreeBuildPhase.failed,
          fraction: 0,
          message: 'Opening tree rebuild failed. Click Retry Tree.',
          error: localChessOpenErrorMessage(error),
          startedAtMs: startedAtMs,
          updatedAtMs: DateTime.now().millisecondsSinceEpoch,
        ),
      );
      rethrow;
    }
  }

  bool cancel(String path) {
    final key = localChessInputPathKey(path);
    final token = _tokens[key];
    if (token == null) return false;
    token.cancel();
    _removeProgress(key);
    return true;
  }

  void _setProgress(String key, LocalChessTreeBuildProgress progress) {
    final next = Map<String, LocalChessTreeBuildProgress>.of(
      state.progressByPath,
    )..[key] = progress;
    state = _PlayerTreeBuildState(
      progressByPath: Map.unmodifiable(next),
      indexByPath: state.indexByPath,
    );
  }

  void _removeProgress(String key) {
    if (!state.progressByPath.containsKey(key)) return;
    final next = Map<String, LocalChessTreeBuildProgress>.of(
      state.progressByPath,
    )..remove(key);
    state = _PlayerTreeBuildState(
      progressByPath: Map.unmodifiable(next),
      indexByPath: state.indexByPath,
    );
  }

  @override
  void dispose() {
    for (final token in _tokens.values) {
      token.cancel();
    }
    _tokens.clear();
    super.dispose();
  }
}

final _playerTreeBuildProvider =
    StateNotifierProvider<_PlayerTreeBuildController, _PlayerTreeBuildState>((
      ref,
    ) {
      return _PlayerTreeBuildController(
        ref.read(localChessDatabaseRepositoryProvider),
      );
    });

/// Where a pane outside the tab strip keeps its view.
const _untabbedViewId = 'prepare';

class PlayerWorkspacePane extends HookConsumerWidget {
  const PlayerWorkspacePane({
    super.key,
    this.tabId,
    this.pinnedPlayerId,
    this.hostTabId,
  });

  final String? tabId;

  /// Shows only this prep profile, with no Players list to return to. Used
  /// by the user's own profile page, whose Prep tab is one fixed profile.
  final String? pinnedPlayerId;

  /// The desktop tab hosting a pinned workspace. Workspace operations act on
  /// the selected player, so a pinned view selects its player only while
  /// this tab is in front, never over a Players tab the user is working in.
  final String? hostTabId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final players = ref.watch(
      playerWorkspaceProvider.select((state) => state.players),
    );
    final isLoading = ref.watch(
      playerWorkspaceProvider.select((state) => state.isLoading),
    );
    final error = ref.watch(
      playerWorkspaceProvider.select((state) => state.error),
    );
    final requestedPlayerId = ref.watch(
      playerWorkspacePlayerByTabIdProvider.select(
        (targets) => tabId == null ? null : targets[tabId],
      ),
    );
    final routedPlayerId = ref.watch(
      desktopTabsProvider.select((tabs) {
        if (tabId == null) return null;
        for (final tab in tabs.tabs) {
          if (tab.id == tabId) return playerWorkspacePlayerIdFromTab(tab);
        }
        return null;
      }),
    );
    final openedPlayerId = useState<String?>(requestedPlayerId);
    final visiblePlayerId =
        pinnedPlayerId ??
        (tabId == null
            ? requestedPlayerId ?? openedPlayerId.value
            : routedPlayerId);
    final selected = _playerById(players, visiblePlayerId);
    final activeTabId = tabId ?? hostTabId;
    final isActiveTab = ref.watch(
      desktopTabsProvider.select(
        (tabs) => activeTabId == null || tabs.activeId == activeTabId,
      ),
    );
    final navigationGeneration = useRef(0);
    ref.listen(
      desktopTabsProvider.select((tabs) {
        final active = tabs.active;
        return (tabs.activeId, active?.kind, active?.subtitle);
      }),
      (_, __) => navigationGeneration.value++,
    );
    final compact = isCompactWebLayout(context);
    PrepareTab initialProfileTab() {
      final canOpen =
          compact
              ? ref
                  .read(desktopAccessDecisionProvider(webPrepContentAccess))
                  .isAllowed
              : !kIsWeb ||
                  readDesktopAccess(ref.read, webPrepContentAccess).isAllowed;
      return canOpen ? PrepareTab.overview : PrepareTab.accounts;
    }

    // What the page shows lives beside the tab, not in this widget, so the
    // address, Back and Forward and a reload all agree with it.
    final viewId = activeTabId ?? _untabbedViewId;
    final openingTab = useMemoized(initialProfileTab, [visiblePlayerId]);
    final shownTab =
        ref.watch(
          prepareViewByTabIdProvider.select((views) {
            final view = views[viewId];
            return view?.playerId == visiblePlayerId ? view?.tab : null;
          }),
        ) ??
        openingTab;
    void updateView(PrepareView Function(PrepareView view) change) {
      if (visiblePlayerId == null) return;
      updatePrepareView(
        ref.read(prepareViewByTabIdProvider.notifier),
        viewId,
        visiblePlayerId,
        change,
      );
    }

    void showTab(PrepareTab next) => updateView((view) => view.withTab(next));
    // One player's filters never carry over to the next.
    final gamesFilter = useListenable(
      useMemoized(() => ValueNotifier(LocalChessGameFilter()), [
        visiblePlayerId,
      ]),
    );
    final gamesFilterNonce = useListenable(
      useMemoized(() => ValueNotifier(0), [visiblePlayerId]),
    );
    final tabTitle =
        selected == null ? null : playerWorkspaceTabTitle(selected);
    useEffect(() {
      // A tab names its player, also after a rename or when it came back
      // from an earlier session.
      final id = tabId;
      if (id == null || tabTitle == null) return null;
      unawaited(
        Future<void>(() {
          if (!context.mounted) return;
          final shown =
              ref
                  .read(desktopTabsProvider)
                  .tabs
                  .where((tab) => tab.id == id)
                  .firstOrNull;
          if (shown == null ||
              shown.title == tabTitle ||
              playerWorkspacePlayerIdFromTab(shown) != visiblePlayerId) {
            return;
          }
          ref.read(desktopTabsProvider.notifier).rename(id, title: tabTitle);
        }),
      );
      return null;
    }, [tabId, visiblePlayerId, tabTitle]);

    useEffect(() {
      if (!isActiveTab || visiblePlayerId == null) return null;
      unawaited(
        Future<void>(() {
          ref
              .read(playerWorkspaceProvider.notifier)
              .selectPlayer(visiblePlayerId);
        }),
      );
      return null;
    }, [isActiveTab, visiblePlayerId]);

    void openPlayer(String playerId) {
      openedPlayerId.value = playerId;
      final currentTabId = tabId;
      if (currentTabId != null) {
        ref
            .read(playerWorkspacePlayerByTabIdProvider.notifier)
            .update(
              (targets) => <String, String>{...targets, currentTabId: playerId},
            );
        ref
            .read(desktopTabsProvider.notifier)
            .navigateActive(
              TabKind.players,
              title: switch (_playerById(
                ref.read(playerWorkspaceProvider).players,
                playerId,
              )) {
                final player? => playerWorkspaceTabTitle(player),
                null => null,
              },
              subtitle: playerWorkspaceRouteSubtitle(playerId),
            );
      }
      // Opened from the list, a player starts at the top with no filters.
      updatePrepareView(
        ref.read(prepareViewByTabIdProvider.notifier),
        viewId,
        playerId,
        (_) => PrepareView(playerId: playerId),
      );
      unawaited(
        ref.read(playerWorkspaceProvider.notifier).selectPlayer(playerId),
      );
    }

    void applyOverviewFilter(PlayerOverviewFilterRequest request) {
      gamesFilter.value = localChessGameFilterFromOverview(request);
      gamesFilterNonce.value++;
      final path = request.sourcePath;
      updateView((view) {
        final games = view.withTab(PrepareTab.games);
        return path == null || path.isEmpty || selected == null
            ? games
            : games.withSource(prepareSourceKeyForPath(selected, path));
      });
    }

    final body = ColoredBox(
      color: context.chessColors.background,
      child:
          isLoading || (selected == null && pinnedPlayerId != null)
              ? Center(child: DesktopSpinner(color: context.chessColors.accent))
              : selected == null
              ? _PlayerLibraryHome(
                players: players,
                error: error,
                isActive: isActiveTab,
                onAddPlayer:
                    () => unawaited(
                      _showAddPlayerDialog(
                        context,
                        ref,
                        onOpenPlayer: openPlayer,
                      ),
                    ),
                onAddFromSearch: (query, player) async {
                  if (activeTabId != null &&
                      ref.read(desktopTabsProvider).activeId != activeTabId) {
                    return;
                  }
                  final generation = navigationGeneration.value;
                  final notifier = ref.read(playerWorkspaceProvider.notifier);
                  final id =
                      player == null
                          ? await notifier.addManualPlayer(query)
                          : await notifier.addChessEverPlayer(player);
                  if (!context.mounted ||
                      generation != navigationGeneration.value) {
                    return;
                  }
                  await _openAddedPlayer(
                    context,
                    ref,
                    _AddPlayerResult(
                      playerId: id,
                      connectUsernames: player != null,
                    ),
                    openPlayer,
                    navigationGeneration: () => navigationGeneration.value,
                  );
                },
                onOpenPlayer: openPlayer,
                onRenamePlayer:
                    (player) => unawaited(
                      _showRenamePlayerDialog(context, ref, player),
                    ),
                onRemovePlayer:
                    (player) =>
                        unawaited(_confirmRemovePlayer(context, ref, player)),
              )
              : _PrepLayout(
                key: ValueKey(selected.id),
                tabId: activeTabId,
                embedded: pinnedPlayerId != null,
                profile: _PlayerWorkspaceMain(
                  onLocalBack:
                      pinnedPlayerId != null
                          ? null
                          : tabId == null
                          ? () => openedPlayerId.value = null
                          : () {
                            // Up to the list, wherever the page was opened
                            // from; the browser's own Back still retraces.
                            final tabs = ref.read(desktopTabsProvider);
                            if (tabs.activeId != tabId) return;
                            final previous =
                                tabs.active?.backHistory.lastOrNull;
                            final navigation = ref.read(
                              desktopTabsProvider.notifier,
                            );
                            if (!compact) {
                              ref
                                  .read(
                                    playerWorkspacePlayerByTabIdProvider
                                        .notifier,
                                  )
                                  .update(
                                    (targets) => {...targets}..remove(tabId),
                                  );
                              if (previous?.kind == TabKind.players &&
                                  previous?.subtitle == null) {
                                navigation.goBack();
                              } else {
                                navigation.navigateActive(TabKind.players);
                              }
                            } else if (previous?.kind == TabKind.players) {
                              navigation.goBack();
                            } else {
                              (PhoneWebActions.maybeOf(context)?.onBack ??
                                  () =>
                                      ref
                                          .read(desktopTabsProvider.notifier)
                                          .showHome())();
                            }
                          },
                  sources: _PlayerSourceRail(
                    player: selected,
                    onAddAccount:
                        (source) => unawaited(
                          _showAccountConnectFlow(context, ref, source),
                        ),
                    onEditAccount:
                        (account) => unawaited(
                          _showEditAccountDialog(context, ref, account),
                        ),
                    onRefreshAccount:
                        (account) => unawaited(
                          _runRefreshAccountEntry(context, ref, account),
                        ),
                    onRemoveAccount:
                        (account) => unawaited(
                          _confirmRemoveAccountEntry(context, ref, account),
                        ),
                    onSync:
                        (account) =>
                            unawaited(_runAccountSync(context, ref, account)),
                    onReinstall:
                        (account) => unawaited(
                          _confirmReinstallAccount(context, ref, account),
                        ),
                    onCancelOperation:
                        (account) => unawaited(
                          _runCancelAccountOperation(context, ref, account),
                        ),
                  ),
                  viewId: viewId,
                  selectedTab: shownTab,
                  onTabChanged: showTab,
                  player: selected,
                  onGoToAccounts: () => showTab(PrepareTab.accounts),
                  onDownloadAccount:
                      (account) =>
                          unawaited(_runAccountSync(context, ref, account)),
                  gamesFilter: gamesFilter.value,
                  gamesFilterNonce: gamesFilterNonce.value,
                  onOverviewFilter: applyOverviewFilter,
                  onGamesFilterChanged: (next) {
                    gamesFilter.value = next;
                  },
                ),
              ),
    );
    return LocalChessDropZone(
      enabled: selected != null,
      onChessPathsDropped: (paths) async {
        if (selected == null) return;
        try {
          await ref
              .read(playerWorkspaceProvider.notifier)
              .importManualPgnPaths(paths: paths);
        } catch (error) {
          // Already presented as a paywall by the guard: no toast.
          if (error is DesktopPremiumRequiredException) return;
          if (!context.mounted) return;
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(SnackBar(content: Text(error.toString())));
        }
      },
      child: body,
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({
    required this.count,
    required this.summary,
    required this.search,
    required this.add,
  });

  final int count;
  final String summary;
  final Widget search;
  final Widget add;

  @override
  Widget build(BuildContext context) {
    final title = Row(
      children: [
        Flexible(
          child: Text(
            'Players',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: context.chessColors.foreground,
              fontSize: 24,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.5,
            ),
          ),
        ),
        const SizedBox(width: 10),
        if (count > 0)
          DesktopTooltip(
            message: summary,
            child: Text(
              _formatInt(count),
              style: TextStyle(
                color: context.chessColors.hint,
                fontSize: 18,
                fontWeight: FontWeight.w500,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
          ),
      ],
    );
    return Padding(
      padding: const EdgeInsets.only(top: 32, bottom: 22),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final stacked = constraints.maxWidth < 640;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(child: title),
                  if (!stacked) search,
                  const SizedBox(width: 12),
                  add,
                ],
              ),
              if (stacked) ...[const SizedBox(height: 14), search],
            ],
          );
        },
      ),
    );
  }
}

class _PlayerLibraryHome extends HookWidget {
  const _PlayerLibraryHome({
    required this.players,
    required this.error,
    required this.onAddPlayer,
    required this.onAddFromSearch,
    required this.isActive,
    required this.onOpenPlayer,
    required this.onRenamePlayer,
    required this.onRemovePlayer,
  });

  final List<PlayerWorkspacePlayer> players;
  final String? error;
  final VoidCallback onAddPlayer;
  final Future<void> Function(String query, GamebasePlayer? player)
  onAddFromSearch;
  final bool isActive;
  final ValueChanged<String> onOpenPlayer;
  final ValueChanged<PlayerWorkspacePlayer> onRenamePlayer;
  final ValueChanged<PlayerWorkspacePlayer> onRemovePlayer;

  @override
  Widget build(BuildContext context) {
    if (isCompactWebLayout(context)) return _PhonePrepHome(home: this);
    final searchController = useTextEditingController();
    final searchFocus = useFocusNode(debugLabel: 'players-search');
    final query = useState('');
    final adding = useState(false);
    final addError = useState<String?>(null);
    final cleanQuery = query.value.trim();

    Future<void> addFromSearch(GamebasePlayer? player) async {
      if (adding.value) return;
      adding.value = true;
      addError.value = null;
      try {
        await onAddFromSearch(cleanQuery, player);
      } on DesktopPremiumRequiredException {
        // The existing mutation guard presents the paywall.
      } catch (error) {
        if (context.mounted && query.value.trim() == cleanQuery) {
          addError.value = _stageErrorText(error);
        }
      } finally {
        if (context.mounted) adding.value = false;
      }
    }

    final filtered =
        players
            .where((player) => _matchesPlayerQuery(player, query.value))
            .toList()
          ..sort((a, b) => b.createdAtMs.compareTo(a.createdAtMs));

    // Keep library totals available on the count without giving them a
    // second toolbar or walking every account on every search keystroke.
    final summary = useMemoized(() {
      var games = 0;
      var databases = 0;
      var sources = 0;
      for (final player in players) {
        games += player.totalGames;
        databases += _databaseTargets(player).length;
        sources += player.connectedSourceCount;
      }
      return 'Games: ${_formatInt(games)}\nDatabases: ${_formatInt(databases)}'
          '\nSources: ${_formatInt(sources)}';
    }, [players]);
    final add = DesktopToolbarPillButton(
      label: 'Add player',
      icon: Icons.add_rounded,
      tone: DesktopToolbarPillTone.primary,
      onPress: onAddPlayer,
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        final inset = PageGrid.inset(constraints.maxWidth);
        final side = EdgeInsets.symmetric(horizontal: inset);
        return PageInset(
          value: inset,
          child: CollapsingHeaderLayout(
            backgroundColor: context.chessColors.background,
            header: Padding(
              padding: side,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _Header(
                    count: players.length,
                    summary: summary,
                    add: add,
                    search: DesktopSearchField(
                      controller: searchController,
                      focusNode: searchFocus,
                      hintText: 'Search players',
                      hintColor: context.chessColors.hint,
                      onChanged: (value) {
                        addError.value = null;
                        query.value = value;
                      },
                    ),
                  ),
                  for (final message in [error, addError.value])
                    if (message != null) ...[
                      _LibraryErrorBanner(message: message),
                      const SizedBox(height: 12),
                    ],
                ],
              ),
            ),
            collapsedBar: CollapsedHeaderBar(
              title: 'Players',
              horizontalPadding: inset,
              trailing: [add],
              searchFocus: searchFocus,
              searchTooltip: 'Search players',
              revealLabel: 'Show players overview',
            ),
            body:
                filtered.isNotEmpty
                    ? _PlayerLibraryList(
                      players: filtered,
                      onOpenPlayer: onOpenPlayer,
                      onRenamePlayer: onRenamePlayer,
                      onRemovePlayer: onRemovePlayer,
                    )
                    : Padding(
                      padding: side.copyWith(bottom: 24),
                      child:
                          cleanQuery.isEmpty
                              ? _SourcesEmpty(
                                title: 'Prepare for your next opponent',
                                body:
                                    'Find a player on ChessEver or add them by name. Connect Lichess and Chess.com accounts or import a PGN from their profile.',
                                action: DesktopToolbarPillButton(
                                  label: 'Add player',
                                  icon: Icons.add_rounded,
                                  tone: DesktopToolbarPillTone.primary,
                                  onPress: onAddPlayer,
                                ),
                              )
                              : cleanQuery.length < 2
                              ? const _InlineEmpty(
                                icon: Icons.search_outlined,
                                title: 'No saved match',
                                subtitle:
                                    'Type at least two characters to search ChessEver.',
                              )
                              : !isActive
                              ? const SizedBox.shrink()
                              : _ChessEverLibrarySearch(
                                key: ValueKey(cleanQuery),
                                query: cleanQuery,
                                onAdd: adding.value ? null : addFromSearch,
                              ),
                    ),
          ),
        );
      },
    );
  }
}

/// A page with nothing on it yet: where games come from, what to do and one
/// button that does it.
class _SourcesEmpty extends StatelessWidget {
  const _SourcesEmpty({
    required this.title,
    required this.body,
    required this.action,
  });

  final String title;
  final String body;
  final Widget action;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: const Alignment(0, -0.4),
      child: SingleChildScrollView(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                spacing: 18,
                children: [
                  for (final source in playerWorkspaceSourceRailOrder)
                    if (source != PlayerWorkspaceSource.combined)
                      PlayerSourceMark(source: source, size: 34),
                ],
              ),
              const SizedBox(height: PageGrid.space6),
              Text(
                title,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: context.chessColors.foreground,
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.4,
                ),
              ),
              const SizedBox(height: PageGrid.space2),
              Text(
                body,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: context.chessColors.secondary,
                  fontSize: 14,
                  height: 1.5,
                ),
              ),
              const SizedBox(height: PageGrid.space6),
              action,
            ],
          ),
        ),
      ),
    );
  }
}

class _PlayerLibraryList extends StatelessWidget {
  const _PlayerLibraryList({
    required this.players,
    required this.onOpenPlayer,
    required this.onRenamePlayer,
    required this.onRemovePlayer,
  });

  final List<PlayerWorkspacePlayer> players;
  final ValueChanged<String> onOpenPlayer;
  final ValueChanged<PlayerWorkspacePlayer> onRenamePlayer;
  final ValueChanged<PlayerWorkspacePlayer> onRemovePlayer;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Padding(
          padding: EdgeInsets.symmetric(
            horizontal: PageInset.of(context),
            vertical: 12,
          ),
          child: const _LibraryColumns(
            identity: _TableHeaderLabel('Player'),
            sources: _TableHeaderLabel('Sources'),
            score: _TableHeaderLabel('Score'),
            games: _TableHeaderLabel('Games', alignRight: true),
            lastSync: _TableHeaderLabel('Last sync'),
          ),
        ),
        Divider(
          height: 1,
          indent: PageInset.of(context),
          endIndent: PageInset.of(context),
          color: context.chessColors.divider,
        ),
        Expanded(
          child: DesktopScrollHost(
            child: ListView.builder(
              padding: EdgeInsets.fromLTRB(
                PageInset.of(context),
                0,
                PageInset.of(context),
                PageGrid.space6,
              ),
              itemCount: players.length,
              itemBuilder: (context, index) {
                final player = players[index];
                return _PlayerLibraryRow(
                  key: ValueKey('player-row-${player.id}'),
                  player: player,
                  onOpen: () => onOpenPlayer(player.id),
                  onRename: () => onRenamePlayer(player),
                  onRemove: () => onRemovePlayer(player),
                );
              },
            ),
          ),
        ),
      ],
    );
  }
}

/// Keep the headings and all rows on the same grid. In a narrow desktop
/// pane the date sits below the game count, and sources below the player.
class _LibraryColumns extends StatelessWidget {
  const _LibraryColumns({
    required this.identity,
    required this.sources,
    required this.score,
    required this.games,
    required this.lastSync,
    this.actions,
  });

  final Widget identity;
  final Widget sources;

  /// Only in a wide pane, where the row has room for it.
  final Widget score;
  final Widget games;
  final Widget lastSync;
  final Widget? actions;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, bounds) {
        final wide = bounds.maxWidth >= 900;
        final showSync = bounds.maxWidth >= 700;
        final showSources = bounds.maxWidth >= 560;
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Row(
            spacing: wide ? 40 : 12,
            children: [
              Expanded(
                flex: 3,
                child:
                    showSources || actions == null
                        ? identity
                        : Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            identity,
                            const SizedBox(height: 8),
                            sources,
                          ],
                        ),
              ),
              if (showSources) Expanded(flex: 2, child: sources),
              if (bounds.maxWidth >= 1100) SizedBox(width: 160, child: score),
              SizedBox(
                width: 96,
                child:
                    showSync || actions == null
                        ? games
                        : Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            games,
                            const SizedBox(height: 4),
                            lastSync,
                          ],
                        ),
              ),
              if (showSync) SizedBox(width: wide ? 124 : 104, child: lastSync),
              SizedBox(width: 32, child: actions),
            ],
          ),
        );
      },
    );
  }
}

class _TableHeaderLabel extends StatelessWidget {
  const _TableHeaderLabel(this.label, {this.alignRight = false});

  final String label;
  final bool alignRight;

  @override
  Widget build(BuildContext context) {
    return Text(
      label,
      textAlign: alignRight ? TextAlign.right : TextAlign.left,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        color: context.chessColors.hint,
        fontSize: 12,
        fontWeight: FontWeight.w600,
      ),
    );
  }
}

class _PlayerLibraryRow extends StatelessWidget {
  const _PlayerLibraryRow({
    super.key,
    required this.player,
    required this.onOpen,
    required this.onRename,
    required this.onRemove,
  });

  final PlayerWorkspacePlayer player;
  final VoidCallback onOpen;
  final VoidCallback onRename;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    return DesktopTappable(
      onPress: onOpen,
      semanticsLabel: 'Open player',
      hoverColor: context.chessColors.hover,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 14),
        decoration: BoxDecoration(
          border: Border(
            bottom: BorderSide(color: context.chessColors.divider),
          ),
        ),
        child: _LibraryColumns(
          identity: Row(
            children: [
              _PlayerAvatar(player: player, size: 42),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        if (player.title?.isNotEmpty ?? false) ...[
                          DesktopPlayerTitleChip(
                            title: player.title!,
                            compact: true,
                          ),
                          const SizedBox(width: 7),
                        ],
                        Expanded(
                          child: Text(
                            playerWorkspaceDisplayName(player),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: context.chessColors.foreground,
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                    _PlayerFacets(player: player),
                    _PlayerJobLine(playerId: player.id),
                  ],
                ),
              ),
            ],
          ),
          sources: PlayerWorkspaceSourcesCell(player: player),
          score: _LibraryScore(player: player),
          games: Text(
            player.totalGames > 0 ? _formatInt(player.totalGames) : '—',
            semanticsLabel: '${_formatInt(player.totalGames)} games',
            textAlign: TextAlign.right,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color:
                  player.totalGames > 0
                      ? context.chessColors.foreground
                      : context.chessColors.hint,
              fontSize: 14,
              fontWeight: FontWeight.w600,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
          lastSync: _LastSyncCell(
            ms: player.lastSyncAtMs,
            waiting: player.connectedSourceCount > 0,
          ),
          actions: DesktopOverflowMenu(
            tooltip: 'Player actions',
            actions: [
              DesktopOverflowAction(
                label: 'Rename player',
                icon: Icons.edit_outlined,
                onPress: onRename,
              ),
              DesktopOverflowAction(
                label: 'Remove player',
                icon: Icons.delete_outline_rounded,
                destructive: true,
                onPress: onRemove,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Federation, strength and FIDE identity share one line and truncate as
/// a unit if the player column narrows.
class _PlayerFacets extends StatelessWidget {
  const _PlayerFacets({required this.player});

  final PlayerWorkspacePlayer player;

  @override
  Widget build(BuildContext context) {
    final country = player.country?.trim();
    final rating = _playerPrimaryRating(player);
    final fideId = player.fideId?.trim();
    final hasCountry = country != null && country.isNotEmpty;
    final hasFide = fideId != null && fideId.isNotEmpty;
    if (!hasCountry && rating == null && !hasFide) {
      return const SizedBox.shrink();
    }

    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: _IdentityFacets(
        country: country,
        rating: rating == null ? null : '${rating.value}',
        ratingLabel: rating?.label,
        fideId: fideId,
      ),
    );
  }
}

/// `flag NOR · 2839 · FIDE 1503014` on one line.
class _IdentityFacets extends StatelessWidget {
  const _IdentityFacets({
    this.country,
    this.rating,
    this.ratingLabel,
    this.fideId,
  });

  final String? country;
  final String? rating;

  /// The rating's time control, drawn as its mark.
  final String? ratingLabel;
  final String? fideId;

  @override
  Widget build(BuildContext context) {
    final country = this.country ?? '';
    final fideId = this.fideId ?? '';
    final hasCountry = country.isNotEmpty;
    return Text.rich(
      TextSpan(
        children: [
          if (hasCountry) ...[
            WidgetSpan(
              alignment: PlaceholderAlignment.middle,
              child: FederationFlag(
                federation: country,
                width: 17,
                height: 12,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            TextSpan(text: '  ${country.toUpperCase()}'),
          ],
          if (rating != null) ...[
            if (hasCountry) const TextSpan(text: '  ·  '),
            if (ratingLabel case final label?) ...[
              WidgetSpan(
                alignment: PlaceholderAlignment.middle,
                child: _TempoIcon(label: label, size: 13),
              ),
              const TextSpan(text: ' '),
            ],
            TextSpan(text: rating),
          ],
          if (fideId.isNotEmpty)
            TextSpan(
              text:
                  '${hasCountry || rating != null ? '  ·  ' : ''}FIDE $fideId',
              style: TextStyle(color: context.chessColors.hint),
            ),
        ],
      ),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        color: context.chessColors.secondary,
        fontSize: 12,
        fontWeight: FontWeight.w500,
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
    );
  }
}

class _FacetDot extends StatelessWidget {
  const _FacetDot();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: 7),
      child: Text(
        '·',
        style: TextStyle(
          color: context.chessColors.muted,
          fontSize: 11,
          fontWeight: FontWeight.w700,
          height: 1,
        ),
      ),
    );
  }
}

/// The player's results over every downloaded game, as the bar their
/// profile opens with.
class _LibraryScore extends StatelessWidget {
  const _LibraryScore({required this.player});

  final PlayerWorkspacePlayer player;

  @override
  Widget build(BuildContext context) {
    final tally = PlayerResultTally(
      wins: player.winCount,
      draws: player.drawCount,
      losses: player.lossCount,
    );
    if (tally.games == 0) return const SizedBox.shrink();
    return DesktopTooltip(
      message:
          '${_formatInt(tally.wins)} wins\n'
          '${_formatInt(tally.draws)} draws\n'
          '${_formatInt(tally.losses)} losses',
      child: Row(
        children: [
          Expanded(child: PlayerScoreBar(tally: tally, height: 4)),
          SizedBox(
            width: 48,
            child: Text(
              _formatPercent(tally.score),
              textAlign: TextAlign.right,
              style: TextStyle(
                color: context.chessColors.foreground,
                fontSize: 14,
                fontWeight: FontWeight.w600,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _LastSyncCell extends StatelessWidget {
  const _LastSyncCell({required this.ms, this.waiting = false});

  final int? ms;

  /// Accounts are connected, but none of their games are here yet.
  final bool waiting;

  @override
  Widget build(BuildContext context) {
    final synced = (ms ?? 0) > 0;
    final relative =
        !synced && waiting ? 'Not downloaded' : _formatRelativeSync(ms);
    final exact = synced ? _formatDate(ms) : '';
    return DesktopTooltip(
      message: exact == relative ? '' : exact,
      child: Text(
        relative,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          color:
              exact.isEmpty
                  ? context.chessColors.hint
                  : context.chessColors.secondary,
          fontSize: 13,
          fontWeight: FontWeight.w500,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
    );
  }
}

/// The Players list's Sources cell: who the player is on each source, named
/// by `player_source_label.dart` beside the bare platform mark. Two lines at
/// most, the height of the player cell beside it: one account per line, or
/// with three or more, the first account and then the other marks. The full
/// list is the cell's tooltip and screen-reader label.
@visibleForTesting
class PlayerWorkspaceSourcesCell extends StatelessWidget {
  const PlayerWorkspaceSourcesCell({super.key, required this.player});

  final PlayerWorkspacePlayer player;

  /// Bare marks shown on the second line before the rest become `+N`.
  static const int _maxExtraMarks = 5;

  @override
  Widget build(BuildContext context) {
    final accounts = playerWorkspaceListAccounts(player);
    if (accounts.isEmpty) {
      return Text(
        'No accounts',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          color: context.chessColors.hint,
          fontSize: 13,
          fontWeight: FontWeight.w500,
        ),
      );
    }
    final rest = accounts.skip(1).toList(growable: false);
    final hidden = rest.length - _maxExtraMarks;
    final summary = accounts
        .map((account) => account.sourceDescription)
        .join('\n');
    return Semantics(
      container: true,
      label: 'Sources: ${summary.replaceAll('\n', ', ')}',
      excludeSemantics: true,
      child: DesktopTooltip(
        message: summary,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            _SourceAccountLine(account: accounts.first),
            if (rest.length == 1) ...[
              const SizedBox(height: 5),
              _SourceAccountLine(account: rest.single),
            ] else if (rest.length > 1) ...[
              const SizedBox(height: 5),
              SizedBox(
                height: 16,
                child: Row(
                  children: [
                    for (final account in rest.take(_maxExtraMarks)) ...[
                      PlayerSourceBrandMark(kind: account.source, box: 14),
                      const SizedBox(width: 7),
                    ],
                    if (hidden > 0)
                      Flexible(
                        child: Text(
                          '+$hidden',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: context.chessColors.hint,
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                            fontFeatures: [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// One account in the Sources cell: its bare mark and its name.
class _SourceAccountLine extends StatelessWidget {
  const _SourceAccountLine({required this.account});

  final PlayerWorkspaceAccount account;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 16,
      child: Row(
        children: [
          PlayerSourceBrandMark(kind: account.source, box: 14),
          const SizedBox(width: 7),
          Expanded(
            child: Text(
              account.sourceName,
              maxLines: 1,
              softWrap: false,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: context.chessColors.secondary,
                fontSize: 13,
                fontWeight: FontWeight.w500,
                height: 1.0,
                leadingDistribution: TextLeadingDistribution.even,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// A player's accounts in the Players list, in the source rail's order
/// (ChessEver, Lichess, Chess.com, PGN), each platform's accounts in the
/// order they were added. Accounts with nothing connected are left out.
@visibleForTesting
List<PlayerWorkspaceAccount> playerWorkspaceListAccounts(
  PlayerWorkspacePlayer player,
) {
  return <PlayerWorkspaceAccount>[
    for (final source in playerWorkspaceSourceRailOrder)
      if (source != PlayerWorkspaceSource.combined)
        for (final account in player.accountsFor(source))
          if (account.isConnected) account,
  ];
}

class _ChessEverLibrarySearch extends ConsumerWidget {
  const _ChessEverLibrarySearch({super.key, required this.query, this.onAdd});

  final String query;
  final ValueChanged<GamebasePlayer?>? onAdd;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final decision = ref.watch(
      desktopAccessDecisionProvider(_prepareCreateAccess),
    );
    if (!decision.isAllowed) {
      return DesktopAccessLockedSurface(
        decision: decision,
        accessContext: _prepareCreateAccess,
        surface: 'prepare_library_player_search',
      );
    }
    return _ChessEverLibraryMatches(
      onSearch:
          () => ref
              .read(playerWorkspaceProvider.notifier)
              .searchChessEverPlayers(query),
      onAdd: onAdd,
    );
  }
}

class _ChessEverLibraryMatches extends HookWidget {
  const _ChessEverLibraryMatches({required this.onSearch, this.onAdd});

  final Future<List<GamebasePlayer>> Function() onSearch;
  final ValueChanged<GamebasePlayer?>? onAdd;

  @override
  Widget build(BuildContext context) {
    // The parent is keyed by query. Replacing it cancels the debounce and
    // invalidates any response that was already in flight.
    final result = useState<AsyncValue<List<GamebasePlayer>>>(
      const AsyncLoading(),
    );
    final attempt = useState(0);
    useEffect(() {
      var active = true;
      final timer = Timer(const Duration(milliseconds: 240), () async {
        final response = await AsyncValue.guard(onSearch);
        if (active) result.value = response;
      });
      return () {
        active = false;
        timer.cancel();
      };
    }, [attempt.value]);

    final snapshot = result.value;
    if (snapshot.isLoading) {
      return Center(child: DesktopSpinner(color: context.chessColors.accent));
    }
    if (snapshot.hasError) {
      return _InlineEmpty(
        icon: Icons.error_outline_rounded,
        title: 'Could not search ChessEver',
        subtitle: 'Try searching again.',
        actionLabel: 'Retry',
        onAction: () {
          result.value = const AsyncLoading();
          attempt.value++;
        },
      );
    }
    final players = snapshot.requireValue;
    if (players.isEmpty) {
      return _InlineEmpty(
        icon: Icons.person_off_outlined,
        title: 'No ChessEver match',
        subtitle: 'No saved or ChessEver player matched this name.',
        actionLabel: 'Create manual player',
        onAction: onAdd == null ? null : () => onAdd!(null),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
          decoration: BoxDecoration(
            border: Border(
              bottom: BorderSide(color: context.chessColors.divider),
            ),
          ),
          child: const _TableHeaderLabel('From ChessEver'),
        ),
        Expanded(
          child: DesktopScrollHost(
            child: ListView.builder(
              itemCount: players.length,
              itemBuilder: (context, index) {
                final player = players[index];
                return _ChessEverPlayerMatch(
                  player: player,
                  action: DesktopToolbarPillButton(
                    label: 'Add & connect',
                    icon: Icons.add_link_outlined,
                    tone: DesktopToolbarPillTone.primary,
                    onPress: onAdd == null ? null : () => onAdd!(player),
                  ),
                );
              },
            ),
          ),
        ),
      ],
    );
  }
}

class _LibraryErrorBanner extends StatelessWidget {
  const _LibraryErrorBanner({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: context.chessColors.error.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: context.chessColors.error.withValues(alpha: 0.34),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          children: [
            Icon(
              Icons.error_outline_rounded,
              color: context.chessColors.error,
              size: 17,
            ),
            const SizedBox(width: 9),
            Expanded(
              child: Text(
                message,
                style: TextStyle(
                  color: context.chessColors.foreground,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PlayerSourceRail extends ConsumerWidget {
  const _PlayerSourceRail({
    required this.player,
    required this.onAddAccount,
    required this.onEditAccount,
    required this.onRefreshAccount,
    required this.onRemoveAccount,
    required this.onSync,
    required this.onReinstall,
    required this.onCancelOperation,
  });

  final PlayerWorkspacePlayer player;
  final ValueChanged<PlayerWorkspaceSource> onAddAccount;
  final ValueChanged<PlayerWorkspaceAccount> onEditAccount;
  final ValueChanged<PlayerWorkspaceAccount> onRefreshAccount;
  final ValueChanged<PlayerWorkspaceAccount> onRemoveAccount;
  final ValueChanged<PlayerWorkspaceAccount> onSync;
  final ValueChanged<PlayerWorkspaceAccount> onReinstall;
  final ValueChanged<PlayerWorkspaceAccount> onCancelOperation;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final operations = ref.watch(
      playerWorkspaceProvider.select((state) => state.operations),
    );
    if (isCompactWebLayout(context)) {
      return _PhonePrepSources(rail: this, operations: operations);
    }
    return DesktopScrollHost(
      child: ListView(
        padding: EdgeInsets.fromLTRB(
          PageInset.of(context),
          PageGrid.space2,
          PageInset.of(context),
          PageGrid.space8,
        ),
        children: [
          _WorkspaceSectionHeading(
            title: 'Connected accounts',
            action: DesktopToolbarPillButton(
              label: 'Add account',
              icon: Icons.add_rounded,
              tone: DesktopToolbarPillTone.primary,
              onPress:
                  () => unawaited(_showAddAccountChoiceDialog(context, ref)),
            ),
          ),
          for (final source in playerWorkspaceSourceRailOrder)
            if (source != PlayerWorkspaceSource.combined) ...[
              for (final account in player.accountsFor(source))
                _AccountRow(
                  key: ValueKey(account.identityKey),
                  source: source,
                  account: account,
                  operation: _operationForAccount(operations, account),
                  manager: this,
                  onDownload: () => onSync(account),
                  onCancel: () => onCancelOperation(account),
                ),
              if (player.accountsFor(source).isEmpty)
                _AccountRow(
                  source: source,
                  operation: _operationForSource(operations, source),
                  manager: this,
                ),
            ],
        ],
      ),
    );
  }
}

class _WorkspaceSectionHeading extends StatelessWidget {
  const _WorkspaceSectionHeading({
    required this.title,
    this.action,
    this.description,
  });
  final String title;
  final String? description;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.only(bottom: 16),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: context.chessColors.divider)),
      ),
      child: Wrap(
        spacing: 16,
        runSpacing: 12,
        crossAxisAlignment: WrapCrossAlignment.center,
        alignment: WrapAlignment.spaceBetween,
        children: [
          Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w600,
                  color: context.chessColors.foreground,
                  letterSpacing: -0.3,
                ),
              ),
              if (description != null) ...[
                const SizedBox(height: 5),
                Text(
                  description!,
                  style: TextStyle(
                    fontSize: 13,
                    color: context.chessColors.secondary,
                    height: 1.45,
                  ),
                ),
              ],
            ],
          ),
          if (action != null) action!,
        ],
      ),
    );
  }
}

/// Player identity and navigation share one line at desktop widths. In
/// split panes the navigation moves below the name without shrinking it.
class _ProfileHeader extends ConsumerWidget {
  const _ProfileHeader({
    super.key,
    required this.inset,
    required this.player,
    required this.onBack,
    required this.selected,
    required this.onSelect,
  });

  final double inset;

  final PlayerWorkspacePlayer player;
  final VoidCallback? onBack;
  final PrepareTab selected;
  final ValueChanged<PrepareTab> onSelect;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final title = player.title?.trim() ?? '';
    final country = player.country?.trim() ?? '';
    final fide = player.fideId?.trim() ?? '';
    final metrics = _identityMetrics(context, ref, player);
    final details = [
      if (country.isNotEmpty) country.toUpperCase(),
      if (fide.isNotEmpty) 'FIDE $fide',
      for (final m in metrics) m.text,
    ].join('  ·  ');
    final identity = Row(
      children: [
        if (onBack != null) ...[
          DesktopDialogIconButton(
            icon: Icons.arrow_back_rounded,
            tooltip: 'Back to players',
            onPress: onBack,
          ),
          const SizedBox(width: 14),
        ],
        _PlayerAvatar(player: player, size: 52),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  if (title.isNotEmpty) ...[
                    DesktopPlayerTitleChip(title: title),
                    const SizedBox(width: 8),
                  ],
                  Flexible(
                    child: Text(
                      playerWorkspaceDisplayName(player),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: context.chessColors.foreground,
                        fontSize: 24,
                        height: 1.2,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.5,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 5),
              Row(
                children: [
                  if (country.isNotEmpty) ...[
                    FederationFlag(
                      federation: country,
                      width: 16,
                      height: 11,
                      borderRadius: BorderRadius.circular(2),
                    ),
                    const SizedBox(width: 6),
                  ],
                  Flexible(
                    child: DesktopTooltip(
                      message: [
                        details,
                        if (player.winRate != null)
                          'Win rate across all sources  ${_formatPercent(player.winRate)}',
                        for (final m in metrics)
                          if (m.tooltip != null) m.tooltip!,
                      ].join('\n'),
                      child: Text(
                        details,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: context.chessColors.secondary,
                          fontSize: 12,
                          fontFeatures: [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              if (selected != PrepareTab.accounts && player.totalGames > 0)
                _PlayerJobLine(playerId: player.id),
            ],
          ),
        ),
      ],
    );
    final tabs = SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: DesktopSegmentedTabs<PrepareTab>(
        selected: selected,
        onChanged: onSelect,
        tabs: _kPlayerWorkspaceTabs,
      ),
    );
    return Padding(
      padding: EdgeInsets.fromLTRB(
        inset,
        PageGrid.space5,
        inset,
        PageGrid.space5,
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          if (constraints.maxWidth < PageGrid.stackTabsBelow) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                identity,
                const SizedBox(height: PageGrid.space4),
                tabs,
              ],
            );
          }
          return Row(
            children: [
              Expanded(child: identity),
              const SizedBox(width: PageGrid.space6),
              tabs,
            ],
          );
        },
      ),
    );
  }
}

/// Player avatar that prefers the official FIDE photo (resolved by fideId via
/// [playerPhotoProvider] — always available once the ChessEver source is linked),
/// then a linked source avatar (Lichess/Chess.com), then stylized initials.
///
/// Routes the resolved URL through [PlayerInitialsAvatarCompact] so it inherits
/// its cached loading, placeholder-image rejection, and initials fallback.
class _FidePhotoAvatar extends ConsumerWidget {
  const _FidePhotoAvatar({
    required this.fideId,
    required this.initials,
    required this.size,
    this.fallbackAvatarUrl,
    this.borderRadius,
  });

  final int? fideId;
  final String initials;
  final double size;
  final String? fallbackAvatarUrl;
  final double? borderRadius;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final fidePhoto =
        fideId == null
            ? null
            : ref.watch(playerPhotoProvider(fideId)).valueOrNull?.trim();
    final photoUrl =
        (fidePhoto != null && fidePhoto.isNotEmpty)
            ? fidePhoto
            : fallbackAvatarUrl;
    return PlayerInitialsAvatarCompact(
      photoUrl: photoUrl,
      initials: initials,
      size: size,
      borderRadius: borderRadius ?? 8,
    );
  }
}

class _PlayerAvatar extends StatelessWidget {
  const _PlayerAvatar({required this.player, required this.size});

  final PlayerWorkspacePlayer player;
  final double size;

  @override
  Widget build(BuildContext context) {
    return _FidePhotoAvatar(
      fideId: int.tryParse(player.fideId?.trim() ?? ''),
      initials: _initials(playerWorkspaceDisplayName(player)),
      size: size,
      fallbackAvatarUrl: player.bestAvatarUrl,
      borderRadius: size / 2, // circular, matching the previous ClipOval
    );
  }
}

/// The profile summary follows the import lifecycle. Per-source results
/// belong to Overview, where they reflect the selected filters.
typedef _IdentityMetric = ({String text, String? tooltip});

_IdentityMetric _metric(String text, {String? tooltip}) => (
  text: text,
  tooltip: tooltip,
);

List<_IdentityMetric> _identityMetrics(
  BuildContext context,
  WidgetRef ref,
  PlayerWorkspacePlayer player,
) {
  final count = player.connectedSourceCount;
  final sources = _metric('$count ${count == 1 ? 'source' : 'sources'}');
  final downloaded = player.totalGames;
  final jobsRunning = ProviderScope.containerOf(
    context,
    listen: false,
  ).exists(importJobsProvider);
  final job =
      jobsRunning
          ? ref.watch(
            importJobsProvider.select((state) {
              final job = state.forProfile(player.id);
              return job != null && job.isOpen ? job : null;
            }),
          )
          : null;

  // What the sources hold before their games are here.
  var available = 0;
  var estimate = false;
  int? since;
  (int, String)? peak;
  for (final account in player.allAccounts) {
    if (!account.isConnected || account.hasDownloadedGames) continue;
    PlayerSourcePreview? preview;
    if (account.source == PlayerWorkspaceSource.chessever) {
      final id = account.externalId ?? player.chesseverPlayerId;
      if (jobsRunning && id != null && id.trim().isNotEmpty) {
        preview = ref.watch(chessEverSourcePreviewProvider(id)).valueOrNull;
      }
    } else {
      preview = playerSourcePreviewFor(account);
    }
    if (preview == null || preview.isEmpty) {
      if (account.source == PlayerWorkspaceSource.chessever) {
        available += account.effectiveAvailableGameCount;
      }
      continue;
    }
    available += preview.games!;
    estimate = estimate || preview.estimate;
    final year = preview.sinceYear;
    if (year != null && (since == null || year < since)) since = year;
    final p =
        preview.peak ??
        (preview.peakRating == null ? null : (preview.peakRating!, 'game'));
    if (p != null && (peak == null || p.$1 > peak.$1)) peak = p;
  }

  if (job != null) {
    var arriving = 0;
    var total = 0;
    var totalKnown = true;
    for (final task in job.tasks) {
      final c = task.counts;
      arriving +=
          c.committed > 0
              ? c.committed
              : (c.received > 0 ? c.received : (c.prepared ?? 0));
      final expected = c.expected;
      if (expected == null || expected <= 0) {
        totalKnown = false;
      } else {
        total += expected;
      }
    }
    final expected = totalKnown && total > 0;
    return [
      _metric(
        '${_formatInt(arriving)} received',
        tooltip: 'Games received so far in this download',
      ),
      if (expected)
        _metric('${_formatInt(total)} expected')
      else if (available > 0)
        _metric('${estimate ? '~' : ''}${_formatInt(available)} available'),
      sources,
    ];
  }

  if (downloaded <= 0 && available > 0) {
    return [
      _metric(
        '${estimate ? '~' : ''}${playerSourceGameCountLabel(available)} available',
        tooltip: 'Games listed by connected accounts before downloading',
      ),
      sources,
      if (since != null)
        _metric('Since $since', tooltip: 'The oldest account opened in $since')
      else if (peak != null)
        _metric(
          'Peak ${peak.$1}',
          tooltip:
              peak.$2 == 'game'
                  ? 'Highest rating in a stored game'
                  : 'Best ${peak.$2.toLowerCase()} rating',
        ),
    ];
  }

  return [
    if (downloaded > 0) _metric(playerSourceGameCountLabel(downloaded)),
    sources,
  ];
}

/// An unconnected Lichess or Chess.com card for a player ChessEver knows a
/// handle for: `Lichess · @DrNykterstein · ~12,000 games` and one tap to
/// connect it (contract 13). "Not connected" otherwise.
class _KnownAccountOffer extends ConsumerWidget {
  const _KnownAccountOffer({
    required this.fideId,
    required this.source,
    this.showPlaceholder = true,
  });
  final bool showPlaceholder;

  final String fideId;
  final PlayerWorkspaceSource source;

  static Widget _notConnected(BuildContext context) => Text(
    'Not connected',
    maxLines: 1,
    overflow: TextOverflow.ellipsis,
    style: TextStyle(
      color: context.chessColors.muted,
      fontSize: 12,
      fontWeight: FontWeight.w600,
    ),
  );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Read only in the main window, where the shell runs.
    final shellRunning = ProviderScope.containerOf(
      context,
      listen: false,
    ).exists(importJobsProvider);
    if (!shellRunning) {
      return showPlaceholder ? _notConnected(context) : const SizedBox.shrink();
    }
    final known = ref.watch(knownOnlineAccountsProvider(fideId)).valueOrNull;
    final handles = [
      for (final account in known ?? const <KnownOnlineAccount>[])
        if (account.source == source) account.username,
    ];
    if (handles.isEmpty) {
      return showPlaceholder ? _notConnected(context) : const SizedBox.shrink();
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final handle in handles.take(2))
          _KnownAccountLine(source: source, handle: handle),
      ],
    );
  }
}

class _KnownAccountLine extends ConsumerWidget {
  const _KnownAccountLine({required this.source, required this.handle});

  final PlayerWorkspaceSource source;
  final String handle;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profile =
        ref
            .watch(
              knownAccountProfileProvider((source: source, username: handle)),
            )
            .valueOrNull;
    final games = profile?.effectiveAvailableGameCount;
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Row(
        children: [
          Expanded(
            child: Text(
              importKnownAccountLine(source.label, handle, games: games),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: context.chessColors.secondary,
                fontSize: 12,
                fontWeight: FontWeight.w600,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
          ),
          const SizedBox(width: 8),
          ImportQuietButton(
            label: 'Add',
            onPress: () async {
              try {
                await ref
                    .read(playerWorkspaceProvider.notifier)
                    .connectExternalAccount(source: source, username: handle);
              } catch (error) {
                if (context.mounted) {
                  showDesktopToast(context, '$error', error: true);
                }
              }
            },
          ),
        ],
      ),
    );
  }
}

/// The lines under a connected source that has no games here yet.
class _SourcePreviewLines extends ConsumerWidget {
  const _SourcePreviewLines({required this.account, this.fallback});

  final PlayerWorkspaceAccount account;
  final String? fallback;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    PlayerSourcePreview? preview;
    // The ChessEver numbers are fetched only in the main window, where the
    // shell runs (never from a pane in a test or another window).
    final shellRunning = ProviderScope.containerOf(
      context,
      listen: false,
    ).exists(importJobsProvider);
    if (account.source == PlayerWorkspaceSource.chessever) {
      final id = account.externalId;
      if (shellRunning && id != null && id.trim().isNotEmpty) {
        preview = ref.watch(chessEverSourcePreviewProvider(id)).valueOrNull;
      }
    } else {
      preview = playerSourcePreviewFor(account);
    }
    if (preview == null || preview.isEmpty) {
      final headline =
          preview == null ? fallback : playerSourcePreviewHeadline(preview);
      if (headline == null) return const SizedBox.shrink();
      return Text(
        headline,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: _sourceCountStyle(context),
      );
    }
    final details = [
      if (playerSourcePreviewPeak(preview) case final line?) line,
      if (playerSourcePreviewOpenings(preview) case final line?) line,
    ].join('   ·   ');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text.rich(
          TextSpan(
            text:
                '${preview.estimate ? 'About ' : ''}'
                '${playerSourceGameCountLabel(preview.games!)}',
            children: [
              if (preview.sinceYear case final year?)
                TextSpan(
                  text: '   since $year',
                  style: TextStyle(
                    color: context.chessColors.secondary,
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                    letterSpacing: 0,
                  ),
                ),
            ],
          ),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: _sourceCountStyle(context),
        ),
        if (preview.byTimeControl.isNotEmpty) ...[
          const SizedBox(height: 10),
          _TimeControlMix(games: preview.byTimeControl),
        ],
        if (details.isNotEmpty) ...[
          const SizedBox(height: 8),
          Text(
            details,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: context.chessColors.hint,
              fontSize: 12,
              height: 1.4,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ],
    );
  }
}

/// How many games a source holds: the one number its row is read for.
TextStyle _sourceCountStyle(BuildContext context) => TextStyle(
  color: context.chessColors.foreground,
  fontSize: 17,
  height: 1.25,
  fontWeight: FontWeight.w700,
  letterSpacing: -0.2,
  fontFeatures: const [FontFeature.tabularFigures()],
);

/// What a source's games are made of: one bar split by time control, faster
/// games brighter, with each share named and counted under it.
class _TimeControlMix extends StatelessWidget {
  const _TimeControlMix({required this.games});

  final List<(String, int)> games;

  /// One hue by speed, so a time control looks the same on every source.
  static double _strength(String label) => switch (label) {
    'Bullet' => 1,
    'Blitz' => 0.74,
    'Rapid' => 0.5,
    'Classical' => 0.32,
    _ => 0.2,
  };

  @override
  Widget build(BuildContext context) {
    Color colorOf(String label) =>
        context.chessColors.accent.withValues(alpha: _strength(label));
    final total = games.fold<int>(0, (sum, entry) => sum + entry.$2);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 400),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(3),
            child: SizedBox(
              height: 6,
              child: Row(
                spacing: 2,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final (label, count) in games)
                    Expanded(
                      // A sliver still shows at one part in a hundred.
                      flex: math.max(count, (total / 100).ceil()),
                      child: ColoredBox(color: colorOf(label)),
                    ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 16,
          runSpacing: 4,
          children: [
            for (final (label, count) in games)
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      color: colorOf(label),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Text.rich(
                    TextSpan(
                      text: '$label ',
                      children: [
                        TextSpan(
                          text: _formatInt(count),
                          style: TextStyle(
                            color: context.chessColors.foreground,
                          ),
                        ),
                      ],
                    ),
                    style: TextStyle(
                      color: context.chessColors.secondary,
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
          ],
        ),
      ],
    );
  }
}

/// The same source rows provide the first download and the full account
/// manager. Only Accounts exposes the maintenance and unlink actions.
class _AccountRow extends StatelessWidget {
  const _AccountRow({
    super.key,
    required this.source,
    required this.operation,
    this.manager,
    this.account,
    this.onDownload,
    this.onCancel,
  });

  final PlayerWorkspaceSource source;
  final PlayerWorkspaceOperation? operation;
  final _PlayerSourceRail? manager;
  final PlayerWorkspaceAccount? account;
  final VoidCallback? onDownload;
  final VoidCallback? onCancel;

  @override
  Widget build(BuildContext context) {
    final current = account;
    final connected = current != null && current.isConnected;
    final working = operation != null;
    final manual = source == PlayerWorkspaceSource.manual;
    final online =
        source == PlayerWorkspaceSource.lichess ||
        source == PlayerWorkspaceSource.chesscom;
    final downloaded = current?.hasDownloadedGames == true;
    final actions = manager;
    final fide = actions?.player.fideId;
    final operationMessage = operation?.message.toLowerCase() ?? '';
    final showNotice =
        source == PlayerWorkspaceSource.lichess &&
        connected &&
        !downloaded &&
        working &&
        !operationMessage.startsWith('importing') &&
        !operationMessage.contains('already current');
    final detail = TextStyle(
      color: context.chessColors.secondary,
      fontSize: 13,
      height: 1.45,
      fontFeatures: [FontFeature.tabularFigures()],
    );
    final identity = Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _SourceIcon(source: source),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                source.label,
                style: TextStyle(
                  fontSize: 15,
                  color: context.chessColors.foreground,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 4),
              if (connected)
                Text(
                  current.sourceIdentityLine,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: detail,
                )
              else if (online && fide != null)
                _KnownAccountOffer(fideId: fide, source: source)
              else
                Text(
                  manual
                      ? 'Import games from a file or paste PGN.'
                      : 'Not connected',
                  style: detail,
                ),
            ],
          ),
        ),
      ],
    );
    final info = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (connected) ...[
          if (downloaded) ...[
            Text.rich(
              TextSpan(
                text:
                    current.gameCount == current.effectiveAvailableGameCount
                        ? playerSourceGameCountLabel(current.gameCount)
                        : playerWorkspaceAccountGamesLabel(current),
                children: [
                  if (current.lastSyncAtMs != null)
                    TextSpan(
                      text:
                          '   synced ${_formatRelativeSync(current.lastSyncAtMs).toLowerCase()}',
                      style: TextStyle(
                        color: context.chessColors.secondary,
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                        letterSpacing: 0,
                      ),
                    ),
                ],
              ),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: _sourceCountStyle(context),
            ),
            if (!working && playerWorkspaceShowsIdleDownloadProgress(current))
              Padding(
                padding: const EdgeInsets.only(top: 10, bottom: 2),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 400),
                  child: _DownloadProgress(account: current),
                ),
              ),
          ] else if (!working)
            _SourcePreviewLines(
              account: current,
              fallback:
                  current.effectiveAvailableGameCount > 0 &&
                          !current.appliedDownloadPreferences.isFiltered
                      ? '${playerSourceGameCountLabel(current.effectiveAvailableGameCount)} available'
                      : null,
            ),
          if (online &&
              (!working ||
                  downloaded ||
                  current.downloadPreferences.isFiltered))
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                current.downloadPreferences.describe(
                  dailyCorrespondence: source == PlayerWorkspaceSource.chesscom,
                ),
                style: detail.copyWith(
                  fontSize: 12,
                  color: context.chessColors.hint,
                ),
              ),
            ),
          if (online &&
              current.downloadPreferences !=
                  current.appliedDownloadPreferences &&
              current.pgnPath != null)
            Text('New options apply on the next download.', style: detail),
          if (actions != null && current.ratings.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Wrap(
                spacing: 16,
                runSpacing: 4,
                children: [
                  for (final rating in current.ratings.entries.take(8))
                    _InlineRatingFact(
                      rating: _RatingFact(
                        label: rating.key,
                        value: rating.value,
                      ),
                    ),
                ],
              ),
            ),
        ],
      ],
    );
    final (actionLabel, actionIcon) = switch ((connected, downloaded)) {
      _ when manual => (
        connected ? 'Import more PGN' : 'Import PGN',
        Icons.note_add_outlined,
      ),
      (false, _) => ('Add account', Icons.add_rounded),
      (true, true) => ('Sync new games', Icons.sync_rounded),
      (true, false) => ('Download games', Icons.download_rounded),
    };
    final onAction =
        manual || !connected ? () => actions!.onAddAccount(source) : onDownload;
    final controls = Wrap(
      alignment: WrapAlignment.end,
      crossAxisAlignment: WrapCrossAlignment.center,
      runSpacing: 4,
      children: [
        if (!working)
          if (connected && !downloaded)
            DesktopToolbarPillButton(
              label: actionLabel,
              icon: actionIcon,
              tone: DesktopToolbarPillTone.primary,
              onPress: onAction,
            )
          else
            DesktopDialogButton(
              key: !connected ? ValueKey('connect-${source.name}') : null,
              label: actionLabel,
              icon: actionIcon,
              tone: DesktopDialogButtonTone.ghost,
              onPress: onAction,
            ),
        if (actions != null) ...[
          if (connected && !working) ...[
            const SizedBox(width: 8),
            DesktopOverflowMenu(
              tooltip: 'Account actions',
              actions: [
                if (online) ...[
                  DesktopOverflowAction(
                    label: 'Download options',
                    icon: Icons.tune_rounded,
                    onPress: onDownload,
                  ),
                  DesktopOverflowAction(
                    label: 'Edit username',
                    icon: Icons.edit_outlined,
                    onPress: () => actions.onEditAccount(current),
                  ),
                  DesktopOverflowAction(
                    label: 'Add another username',
                    icon: Icons.person_add_alt_rounded,
                    onPress: () => actions.onAddAccount(source),
                  ),
                ],
                if (!manual) ...[
                  DesktopOverflowAction(
                    label: 'Refresh stats',
                    icon: Icons.refresh_rounded,
                    onPress: () => actions.onRefreshAccount(current),
                  ),
                  if (downloaded)
                    DesktopOverflowAction(
                      label: 'Reinstall source',
                      icon: Icons.restart_alt_rounded,
                      onPress: () => actions.onReinstall(current),
                    ),
                ],
                DesktopOverflowAction(
                  label: manual ? 'Remove PGN' : 'Remove account',
                  icon: Icons.link_off_rounded,
                  destructive: true,
                  onPress: () => actions.onRemoveAccount(current),
                ),
              ],
            ),
          ] else
            const SizedBox(width: 40),
        ],
      ],
    );
    Widget progress({required double topGap}) => _SourceImportProgress(
      account: current,
      topGap: topGap,
      fallback:
          operation == null
              ? null
              : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _OperationProgress(operation: operation!),
                  if (showNotice) ...[
                    const SizedBox(height: 7),
                    Text(
                      playerWorkspaceLichessDownloadNotice(current, operation!),
                      style: detail,
                    ),
                  ],
                  if (onCancel != null)
                    DesktopDialogButton(
                      label: 'Stop',
                      icon: Icons.stop_rounded,
                      tone: DesktopDialogButtonTone.ghost,
                      onPress: onCancel,
                    ),
                ],
              ),
    );
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 20),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: context.chessColors.divider)),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final narrow = constraints.maxWidth < 660;
          // A first download has nothing else to show, so its progress takes
          // the place of the numbers it replaces.
          final beside = !narrow && working && !downloaded;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Builder(
                builder: (context) {
                  if (beside) {
                    final share = (constraints.maxWidth - 316) / 9;
                    return Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SizedBox(width: share * 4, child: identity),
                        const SizedBox(width: 16),
                        Expanded(child: progress(topGap: 0)),
                      ],
                    );
                  }
                  if (narrow) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        identity,
                        if (connected)
                          Padding(
                            padding: const EdgeInsets.only(top: 6),
                            child: info,
                          ),
                        if (!working)
                          Padding(
                            padding: const EdgeInsets.only(top: 10),
                            child: controls,
                          ),
                      ],
                    );
                  }
                  return Row(
                    children: [
                      Expanded(flex: 4, child: identity),
                      const SizedBox(width: 16),
                      Expanded(flex: 5, child: info),
                      const SizedBox(width: 16),
                      SizedBox(
                        width: 284,
                        child: Align(
                          alignment: Alignment.centerRight,
                          child: controls,
                        ),
                      ),
                    ],
                  );
                },
              ),
              if (!beside)
                Padding(
                  // Under the account's name, not under its mark.
                  padding: const EdgeInsets.only(left: 42),
                  child: progress(topGap: 12),
                ),
              if (!working && current?.error != null)
                Text(
                  current!.error!,
                  style: TextStyle(
                    color: context.chessColors.error,
                    fontSize: 13,
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

/// The player's running download under the name in the Players list
/// (contract 5.1), from any pane. Nothing while no job runs.
class _PlayerJobLine extends ConsumerWidget {
  const _PlayerJobLine({required this.playerId});

  final String playerId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final jobsRunning = ProviderScope.containerOf(
      context,
      listen: false,
    ).exists(importJobsProvider);
    if (!jobsRunning) return const SizedBox.shrink();
    final job = ref.watch(
      importJobsProvider.select((state) {
        final job = state.forProfile(playerId);
        return job != null && job.isOpen ? job : null;
      }),
    );
    if (job == null) return const SizedBox.shrink();
    return ImportClock(
      active: true,
      builder:
          (context, nowMs) => Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              importJobLine(job, nowMs: nowMs),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: context.chessColors.secondary,
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
          ),
    );
  }
}

/// A source's import task (contract 5.1: the source card's progress is the
/// task row), so a wait, retry or failure stays visible on the card after
/// the request itself has ended. Falls back to [fallback] (the workspace's
/// own operation line) where no job owns the work, as in tests or a window
/// that does not run the jobs.
class _SourceImportProgress extends ConsumerWidget {
  const _SourceImportProgress({
    required this.account,
    required this.topGap,
    this.fallback,
  });

  final PlayerWorkspaceAccount? account;
  final double topGap;
  final Widget? fallback;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final current = account;
    // Only the main window's shell runs the jobs; never start them from a
    // pane (tests, other windows), where the workspace line stays.
    final jobsRunning = ProviderScope.containerOf(
      context,
      listen: false,
    ).exists(importJobsProvider);
    final key =
        current == null || !jobsRunning
            ? null
            : playerWorkspaceAccountOperationKey(current);
    final found =
        key == null
            ? null
            : ref.watch(
              importJobsProvider.select((state) {
                for (final job in state.jobs) {
                  if (!job.isOpen && job.seen) continue;
                  final task = job.task(key);
                  if (task != null) return (job: job, task: task);
                }
                return null;
              }),
            );
    if (found == null) {
      final fallbackWidget = fallback;
      if (fallbackWidget == null) return const SizedBox.shrink();
      return Padding(
        padding: EdgeInsets.only(top: topGap),
        child: fallbackWidget,
      );
    }
    final notifier = ref.read(importJobsProvider.notifier);
    final job = found.job;
    final task = found.task;
    return Padding(
      padding: EdgeInsets.only(top: topGap),
      child: ImportClock(
        active: task.phase.isOpen || job.building,
        builder:
            (context, nowMs) => ImportTaskRow(
              task: task,
              nowMs: nowMs,
              eta: notifier.etaFor(job.profileId, task.accountKey),
              building: job.building && task.phase == ImportPhase.done,
              buildFraction: job.buildFraction,
              showTitle: false,
              onAction: (action) {
                switch (action) {
                  case ImportTaskAction.stop:
                    unawaited(notifier.stop(job.id, task.accountKey));
                  case ImportTaskAction.tryNow:
                  case ImportTaskAction.tryAgain:
                  case ImportTaskAction.downloadTheRest:
                    unawaited(notifier.tryNow(job.id, task.accountKey));
                  case ImportTaskAction.seePremium:
                    unawaited(
                      openDesktopWebLocation(
                        SitePage.premium.webAppUri,
                        ProviderScope.containerOf(context, listen: false),
                      ),
                    );
                  case ImportTaskAction.downloadOptions:
                    // The options dialog, then a new download with them.
                    if (current != null) {
                      unawaited(_runAccountSync(context, ref, current));
                    }
                  case ImportTaskAction.none:
                    break;
                }
              },
            ),
      ),
    );
  }
}

class _OperationProgress extends StatelessWidget {
  const _OperationProgress({required this.operation});

  final PlayerWorkspaceOperation operation;

  @override
  Widget build(BuildContext context) {
    final status = playerWorkspaceOperationStatus(operation);
    final phone = isCompactWebLayout(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            if (phone)
              Text(
                operation.source.label,
                style: TextStyle(
                  color: _sourceLabelColor(context, operation.source),
                  fontSize: 10,
                  fontWeight: FontWeight.w900,
                ),
              ),
            if (phone)
              const Spacer()
            else
              Expanded(
                child: Text(
                  operation.message,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    color: context.chessColors.secondary,
                  ),
                ),
              ),
            const SizedBox(width: 12),
            Text(
              status,
              maxLines: 1,
              overflow: TextOverflow.clip,
              style: TextStyle(
                color: context.chessColors.foreground,
                fontSize: 11,
                fontWeight: FontWeight.w800,
                fontFeatures: [FontFeature.tabularFigures()],
                height: 1.25,
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        if (phone)
          DesktopTooltip(
            message: operation.message,
            child: SizedBox(
              height: 30,
              child: Align(
                alignment: Alignment.topLeft,
                child: Text(
                  operation.message,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: context.chessColors.accent,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    height: 1.25,
                  ),
                ),
              ),
            ),
          ),
        const SizedBox(height: 7),
        ClipRRect(
          borderRadius: BorderRadius.circular(999),
          child: DesktopLinearProgress(
            value: operation.progress,
            minHeight: 4,
            valueColor: AlwaysStoppedAnimation(context.chessColors.accent),
            backgroundColor: context.chessColors.divider,
          ),
        ),
      ],
    );
  }
}

class _DownloadProgress extends StatelessWidget {
  const _DownloadProgress({required this.account});

  final PlayerWorkspaceAccount account;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(999),
      child: DesktopLinearProgress(
        value: account.downloadProgress,
        minHeight: 3,
        valueColor: AlwaysStoppedAnimation(context.chessColors.accent),
        backgroundColor: context.chessColors.divider,
      ),
    );
  }
}

class _SourceIcon extends StatelessWidget {
  const _SourceIcon({required this.source});

  final PlayerWorkspaceSource source;

  @override
  Widget build(BuildContext context) {
    return SizedBox.square(
      dimension: 28,
      child: Center(child: PlayerSourceBrandMark(kind: source, box: 20)),
    );
  }
}

class _SourceBrandMark extends StatelessWidget {
  const _SourceBrandMark({
    required this.source,
    required this.size,
    this.color,
  });

  final PlayerWorkspaceSource source;
  final double size;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: switch (source) {
        PlayerWorkspaceSource.lichess => SvgPicture.asset(
          'assets/svgs/lichess_logo.svg',
          width: size,
          height: size,
          colorFilter:
              color == null ? null : ColorFilter.mode(color!, BlendMode.srcIn),
        ),
        PlayerWorkspaceSource.chesscom => Image.asset(
          'assets/pngs/chesscom_pawn.png',
          width: size,
          height: size,
          fit: BoxFit.contain,
          filterQuality: FilterQuality.high,
        ),
        PlayerWorkspaceSource.chessever => ClipRRect(
          borderRadius: BorderRadius.circular(size * 0.28),
          child: Image.asset(
            'assets/pngs/new_app_logo.png',
            width: size,
            height: size,
            fit: BoxFit.cover,
            filterQuality: FilterQuality.high,
          ),
        ),
        PlayerWorkspaceSource.manual || PlayerWorkspaceSource.combined => Icon(
          _sourceFallbackIcon(source),
          size: size,
          color: _sourceAccentColor(context, source),
        ),
      },
    );
  }
}

IconData _sourceFallbackIcon(PlayerWorkspaceSource source) {
  return switch (source) {
    PlayerWorkspaceSource.chessever => Icons.diamond_outlined,
    PlayerWorkspaceSource.lichess => Icons.flash_on_outlined,
    PlayerWorkspaceSource.chesscom => Icons.public_outlined,
    PlayerWorkspaceSource.manual => Icons.note_add_outlined,
    PlayerWorkspaceSource.combined => Icons.hub_outlined,
  };
}

Color _sourceAccentColor(BuildContext? context, PlayerWorkspaceSource source) {
  return switch (source) {
    PlayerWorkspaceSource.lichess =>
      (context?.chessColors ?? ChessColors.dark).foreground,
    PlayerWorkspaceSource.chesscom =>
      context?.chessColors.isLight == true
          ? const Color(0xFF3C6119)
          : const Color(0xFF81B64C),
    PlayerWorkspaceSource.chessever ||
    PlayerWorkspaceSource.manual ||
    PlayerWorkspaceSource
        .combined => (context?.chessColors ?? ChessColors.dark).accent,
  };
}

Color _sourceLabelColor(BuildContext context, PlayerWorkspaceSource source) {
  return switch (source) {
    PlayerWorkspaceSource.lichess => context.chessColors.foreground,
    PlayerWorkspaceSource.chesscom =>
      context.chessColors.isLight
          ? const Color(0xFF335517)
          : const Color(0xFFD6F3B0),
    PlayerWorkspaceSource.chessever ||
    PlayerWorkspaceSource.manual ||
    PlayerWorkspaceSource.combined => context.chessColors.highlight,
  };
}

class _PlayerWorkspaceMain extends HookConsumerWidget {
  const _PlayerWorkspaceMain({
    required this.onLocalBack,
    required this.sources,
    required this.selectedTab,
    required this.onTabChanged,
    required this.player,
    required this.onGoToAccounts,
    required this.onDownloadAccount,
    required this.gamesFilter,
    required this.viewId,
    required this.gamesFilterNonce,
    required this.onOverviewFilter,
    required this.onGamesFilterChanged,
  });

  final VoidCallback? onLocalBack;
  final _PlayerSourceRail sources;
  final PrepareTab selectedTab;
  final ValueChanged<PrepareTab> onTabChanged;
  final PlayerWorkspacePlayer player;
  final VoidCallback onGoToAccounts;
  final ValueChanged<PlayerWorkspaceAccount> onDownloadAccount;
  final LocalChessGameFilter gamesFilter;

  /// The key of this page's [PrepareView].
  final String viewId;
  final int gamesFilterNonce;
  final ValueChanged<PlayerOverviewFilterRequest> onOverviewFilter;
  final ValueChanged<LocalChessGameFilter> onGamesFilterChanged;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final decision =
        kIsWeb
            ? ref.watch(desktopAccessDecisionProvider(webPrepContentAccess))
            : null;
    final contentLocked =
        selectedTab != PrepareTab.accounts &&
        decision != null &&
        !decision.isAllowed;
    Future<void> select(PrepareTab next) async {
      if (kIsWeb &&
          next != PrepareTab.accounts &&
          !await showDesktopPremiumPaywall(
            context,
            accessContext: webPrepContentAccess,
            surface: 'prep_${next.name}',
          )) {
        return;
      }
      if (context.mounted) onTabChanged(next);
    }

    // The tab strip keeps its element (and the focus of a tab chosen with
    // the keyboard) when the Games tab moves it into its folding header.
    final tabStripKey = useMemoized(GlobalKey.new);
    return LayoutBuilder(
      builder: (context, constraints) {
        // Every list spans the pane and takes this as its own padding: the
        // wheel works over the margins and the scrollbar sits at the edge.
        final inset = PageGrid.inset(constraints.maxWidth);
        final tabStrip = _ProfileHeader(
          key: tabStripKey,
          inset: inset,
          player: player,
          onBack: onLocalBack,
          selected: selectedTab,
          onSelect: select,
        );
        final bar = CollapsedHeaderBar(
          title: playerWorkspaceDisplayName(player),
          leading: _PlayerAvatar(player: player, size: 24),
          // Its own height, not the bar's.
          navigation: Center(
            widthFactor: 1,
            child: DesktopSegmentedTabs<PrepareTab>(
              selected: selectedTab,
              onChanged: select,
              tabs: _kPlayerWorkspaceTabs,
            ),
          ),
          horizontalPadding: inset,
          titleMaxWidth: 240,
          revealLabel: 'Show full header',
        );
        final Widget content;
        if (!contentLocked && selectedTab == PrepareTab.games) {
          // Games folds its source row along with the tabs; the table's own
          // search row stays.
          content = _GamesTab(
            viewId: viewId,
            player: player,
            gamesFilter: gamesFilter,
            filterNonce: gamesFilterNonce,
            onFilterChanged: onGamesFilterChanged,
            onGoToAccounts: onGoToAccounts,
            onDownloadAccount: onDownloadAccount,
            header: tabStrip,
            collapsedBar: bar,
          );
        } else {
          content = CollapsingHeaderLayout(
            resetKey: selectedTab,
            backgroundColor: context.chessColors.background,
            header: tabStrip,
            collapsedBar: bar,
            body:
                contentLocked
                    ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: DesktopPaywallButton(
                          label:
                              decision.mayOfferPurchase
                                  ? 'Unlock preparation with Premium'
                                  : 'Check membership',
                          onPress:
                              () => showDesktopPremiumPaywall(
                                context,
                                accessContext: webPrepContentAccess,
                                surface: 'prep_${selectedTab.name}',
                              ),
                        ),
                      ),
                    )
                    : switch (selectedTab) {
                      PrepareTab.accounts => sources,
                      PrepareTab.buildTree => _BuildTreeTab(
                        player: player,
                        onGoToAccounts: onGoToAccounts,
                      ),
                      PrepareTab.overview || PrepareTab.games => _OverviewTab(
                        viewId: viewId,
                        player: player,
                        onGoToAccounts: onGoToAccounts,
                        onDownloadAccount: onDownloadAccount,
                        onOverviewFilter: onOverviewFilter,
                      ),
                    },
          );
        }
        return PageInset(value: inset, child: content);
      },
    );
  }
}

const _kPlayerWorkspaceTabs = [
  DesktopSegmentedTab(
    value: PrepareTab.overview,
    label: 'Overview',
    icon: Icons.dashboard_outlined,
  ),
  DesktopSegmentedTab(
    value: PrepareTab.accounts,
    label: 'Accounts',
    icon: Icons.link_outlined,
  ),
  DesktopSegmentedTab(
    value: PrepareTab.games,
    label: 'Games',
    icon: Icons.table_chart_outlined,
  ),
  DesktopSegmentedTab(
    value: PrepareTab.buildTree,
    label: 'Build Tree',
    icon: Icons.account_tree_outlined,
  ),
];

/// Landing tab: the rich, locally-computed statistics dashboard. Pulls metrics
/// from the selected source database via fast GROUP BY aggregates and renders
/// them in the Play-profile visual language.
class _OverviewTab extends ConsumerWidget {
  const _OverviewTab({
    required this.viewId,
    required this.player,
    required this.onGoToAccounts,
    this.onDownloadAccount,
    required this.onOverviewFilter,
  });

  final String viewId;
  final PlayerWorkspacePlayer player;
  final VoidCallback onGoToAccounts;
  final ValueChanged<PlayerWorkspaceAccount>? onDownloadAccount;
  final ValueChanged<PlayerOverviewFilterRequest> onOverviewFilter;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sources = playerOverviewStatsSources(player, context: context);
    if (sources.isEmpty) {
      if (isCompactWebLayout(context)) {
        return _PrepNeedsGames(onSources: onGoToAccounts);
      }
      return _DownloadGamesView(
        player: player,
        onGoToAccounts: onGoToAccounts,
        onDownloadAccount: onDownloadAccount,
      );
    }
    return PlayerStatsDashboard(
      sources: sources,
      aliases: _statsAliases(player),
      playerFideId: player.fideId,
      revision: player.lastSyncAtMs ?? player.totalGames,
      onDownloadGames: onGoToAccounts,
      onOverviewFilter: onOverviewFilter,
      scope: _watchStatsScope(ref, viewId, player),
      onScope: (scope) => _setStatsScope(ref, viewId, player, scope),
    );
  }
}

PlayerStatsScope _watchStatsScope(
  WidgetRef ref,
  String viewId,
  PlayerWorkspacePlayer player,
) {
  final view = ref.watch(
    prepareViewByTabIdProvider.select((views) => views[viewId]),
  );
  if (view == null || view.playerId != player.id) {
    return const PlayerStatsScope();
  }
  return PlayerStatsScope(
    sourcePath: prepareSourceKeys(player)[view.source],
    window: view.window,
    timeControl: view.timeControl,
  );
}

void _setStatsScope(
  WidgetRef ref,
  String viewId,
  PlayerWorkspacePlayer player,
  PlayerStatsScope scope,
) => updatePrepareView(
  ref.read(prepareViewByTabIdProvider.notifier),
  viewId,
  player.id,
  (view) => view
      .withSource(
        scope.sourcePath == null
            ? null
            : prepareSourceKeyForPath(player, scope.sourcePath!),
      )
      .withFilters(window: scope.window, timeControl: scope.timeControl),
);

class _DownloadGamesView extends ConsumerWidget {
  const _DownloadGamesView({
    required this.player,
    required this.onGoToAccounts,
    required this.onDownloadAccount,
  });

  final PlayerWorkspacePlayer player;
  final VoidCallback? onGoToAccounts;
  final ValueChanged<PlayerWorkspaceAccount>? onDownloadAccount;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final accounts = [
      for (final source in playerWorkspaceSourceRailOrder)
        if (source != PlayerWorkspaceSource.combined &&
            source != PlayerWorkspaceSource.manual)
          for (final account in player.accountsFor(source))
            if (account.isConnected && !account.hasDownloadedGames) account,
    ];
    final operations = ref.watch(
      playerWorkspaceProvider.select((s) => s.operations),
    );
    final active = accounts.any(
      (a) => _operationForAccount(operations, a) != null,
    );
    if (accounts.isEmpty) {
      return Padding(
        padding: const EdgeInsets.all(PageGrid.space6),
        child: _SourcesEmpty(
          title: 'Add games to this profile',
          body:
              'Connect an account or import a PGN to see openings, results and ratings.',
          action: DesktopToolbarPillButton(
            label: 'Go to Accounts',
            icon: Icons.arrow_forward_rounded,
            tone: DesktopToolbarPillTone.primary,
            onPress: onGoToAccounts,
          ),
        ),
      );
    }
    return DesktopScrollHost(
      child: ListView(
        padding: EdgeInsets.fromLTRB(
          PageInset.of(context),
          PageGrid.space2,
          PageInset.of(context),
          PageGrid.space8,
        ),
        children: [
          _WorkspaceSectionHeading(
            title: active ? 'Downloading games' : 'Choose games to download',
            description:
                active
                    ? 'Games will appear here as soon as they’re ready.'
                    : 'Download games to see openings, results and ratings on this device.',
            action: DesktopDialogButton(
              label: 'Manage accounts',
              icon: Icons.arrow_forward_rounded,
              tone: DesktopDialogButtonTone.ghost,
              onPress: onGoToAccounts,
            ),
          ),
          if (!active && accounts.length > 1)
            Padding(
              padding: const EdgeInsets.only(top: PageGrid.space5),
              child: IntrinsicHeight(
                child: Row(
                  spacing: PageGrid.space4,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final account in accounts)
                      Expanded(
                        child: Container(
                          padding: const EdgeInsets.all(PageGrid.space5),
                          decoration: BoxDecoration(
                            color: context.chessColors.panel,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: context.chessColors.divider,
                            ),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  _SourceIcon(source: account.source),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          account.source.label,
                                          style: TextStyle(
                                            fontSize: 15,
                                            color:
                                                context.chessColors.foreground,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                        Text(
                                          account.sourceIdentityLine,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 13,
                                            color:
                                                context.chessColors.secondary,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: PageGrid.space5),
                              _SourcePreviewLines(account: account),
                              const Spacer(),
                              const SizedBox(height: PageGrid.space5),
                              DesktopToolbarPillButton(
                                label: 'Download games',
                                icon: Icons.download_rounded,
                                tone: DesktopToolbarPillTone.primary,
                                onPress:
                                    onDownloadAccount == null
                                        ? null
                                        : () => onDownloadAccount!(account),
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            )
          else
            for (final account in accounts)
              _AccountRow(
                key: ValueKey(account.identityKey),
                source: account.source,
                account: account,
                operation: _operationForAccount(operations, account),
                onDownload:
                    onDownloadAccount == null
                        ? null
                        : () => onDownloadAccount!(account),
                onCancel:
                    () => unawaited(
                      _runCancelAccountOperation(context, ref, account),
                    ),
              ),
        ],
      ),
    );
  }
}

@visibleForTesting
List<PlayerStatsSource> playerOverviewStatsSources(
  PlayerWorkspacePlayer player, {
  BuildContext? context,
}) {
  return _statsSources(context, player)
      .where((source) => source.kind != PlayerWorkspaceSource.combined)
      .toList(growable: false);
}

/// Selectable local databases, named by `player_source_label.dart`: the
/// `@handle` for an online account (so two Lichess usernames are told apart
/// by name), `ChessEver`, a PGN's clean name, and `All` for Combined.
/// Combined remains available to Games and Build Tree, but the Overview
/// intentionally uses only real source databases.
@visibleForTesting
List<PlayerStatsSource> playerWorkspaceStatsSources(
  PlayerWorkspacePlayer player, {
  BuildContext? context,
}) => _statsSources(context, player);

List<PlayerStatsSource> _statsSources(
  BuildContext? context,
  PlayerWorkspacePlayer player,
) {
  final targets = _databaseTargets(player);
  return <PlayerStatsSource>[
    for (final target in targets)
      PlayerStatsSource(
        label: target.account?.sourceName ?? kPlayerSourceAllLabel,
        description:
            target.account?.sourceDescription ?? playerSourceAllDescription,
        accent: _sourceAccentColor(context, target.source),
        path: target.path,
        gameCount: target.gameCount,
        kind: target.source,
        // Online sources default overview/rating to blitz; Combined /
        // ChessEver / manual default to classical.
        preferredTimeControl:
            target.source == PlayerWorkspaceSource.lichess ||
                    target.source == PlayerWorkspaceSource.chesscom
                ? 'blitz'
                : 'classical',
        unclassifiedTimeControlCategory:
            target.source == PlayerWorkspaceSource.chessever
                ? 'classical'
                : null,
      ),
  ];
}

/// Games tab: an inline, keyboard-navigable table of the selected source's
/// games. Reuses the Library's local-database view (search, sort, pagination,
/// filters, arrow-key selection, on-demand title/flag enrichment) scoped to
/// one source or the merged combined set.
class _GamesTab extends HookConsumerWidget {
  const _GamesTab({
    this.onGoToAccounts,
    this.onChooseSource,
    this.event,
    this.clearEvent,
    this.viewId,
    required this.player,
    required this.gamesFilter,
    this.preferredSourcePath,
    required this.filterNonce,
    required this.onFilterChanged,
    this.onDownloadAccount,
    this.header,
    this.collapsedBar,
  });

  final PlayerWorkspacePlayer player;
  final LocalChessGameFilter gamesFilter;

  /// The profile's tab strip. Given, it sits above the source row and both
  /// fold into [collapsedBar] while the games table scrolls.
  final Widget? header;
  final Widget? collapsedBar;
  final VoidCallback? onGoToAccounts;
  final ValueChanged<PlayerWorkspaceAccount>? onDownloadAccount;
  final ValueChanged<String>? onChooseSource;
  final String? event;
  final VoidCallback? clearEvent;

  /// The phone names its source; on desktop it is [viewId]'s.
  final String? preferredSourcePath;
  final String? viewId;
  final int filterNonce;
  final ValueChanged<LocalChessGameFilter> onFilterChanged;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (isCompactWebLayout(context)) return _PhonePrepGames(tab: this);
    final sources = _statsSources(context, player);
    if (sources.isEmpty) {
      final empty = _DownloadGamesView(
        player: player,
        onGoToAccounts: onGoToAccounts,
        onDownloadAccount: onDownloadAccount,
      );
      final header = this.header;
      if (header == null) return empty;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [header, Expanded(child: empty)],
      );
    }
    final viewId = this.viewId ?? _untabbedViewId;
    final path = _watchStatsScope(ref, viewId, player).sourcePath;
    final index = math.max(0, sources.indexWhere((s) => s.path == path));
    final source = sources[index];
    final saveController = useMemoized(LocalChessFilesViewController.new, [
      source.path,
    ]);
    useEffect(() => saveController.dispose, [saveController]);
    final aliases = _statsAliases(player);
    final sourceRow = Padding(
      padding: EdgeInsets.symmetric(horizontal: PageInset.of(context)),
      child: Row(
        children: [
          Expanded(
            child: Align(
              alignment: Alignment.centerLeft,
              child: PlayerSourceTabs(
                sources: sources,
                selectedIndex: index,
                onSelected:
                    (i) => updatePrepareView(
                      ref.read(prepareViewByTabIdProvider.notifier),
                      viewId,
                      player.id,
                      (view) => view.withSource(
                        prepareSourceKeyForPath(player, sources[i].path),
                      ),
                    ),
              ),
            ),
          ),
          const SizedBox(width: 12),
          DesktopToolbarPillButton(
            label: 'Open',
            icon: Icons.open_in_new_rounded,
            onPress:
                () => openDatabaseWorkspaceTab(
                  ref,
                  DatabaseWorkspaceArgs.local(
                    localPath: source.path,
                    title: source.description,
                  ),
                ),
          ),
          const SizedBox(width: 8),
          DesktopToolbarPillButton(
            label: 'Save to cloud',
            icon: Icons.library_add_outlined,
            tone: DesktopToolbarPillTone.primary,
            onPress:
                source.gameCount <= 0
                    ? null
                    : saveController.saveVisibleGamesToCloud,
          ),
        ],
      ),
    );
    final games = _EmbeddedLocalGames(
      key: ValueKey<String>('${source.path}#$filterNonce'),
      path: source.path,
      revision: source.gameCount,
      initialFilter: gamesFilter,
      onFilterChanged: onFilterChanged,
      playerFideId: player.fideId,
      playerAliases: aliases,
      controller: saveController,
    );
    final header = this.header;
    if (header == null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [sourceRow, Expanded(child: games)],
      );
    }
    return CollapsingHeaderLayout(
      // Another source is a new table, read from its top.
      resetKey: source.path,
      backgroundColor: context.chessColors.background,
      header: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [header, sourceRow],
      ),
      collapsedBar: collapsedBar,
      body: games,
    );
  }
}

/// Loads a header-only PGN catalog and renders one local database's games via
/// the shared [LocalChessFilesView]. No SQLite import is needed just to browse.
class _EmbeddedLocalGames extends ConsumerWidget {
  const _EmbeddedLocalGames({
    super.key,
    this.phonePrep,
    required this.path,
    required this.controller,
    this.revision = 0,
    this.initialFilter,
    this.onFilterChanged,
    this.playerFideId,
    this.playerAliases = const <String>[],
  });

  final String path;
  final PhonePrepToolbar? phonePrep;
  final LocalChessFilesViewController controller;
  final int revision;
  final LocalChessGameFilter? initialFilter;
  final ValueChanged<LocalChessGameFilter>? onFilterChanged;
  final String? playerFideId;
  final List<String> playerAliases;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final key = LocalDatabaseWorkspaceKey(path, revision: revision);
    final treeIndex =
        ref.watch(_cachedPlayerWorkspaceTreeIndexProvider(path)).valueOrNull;
    final async = ref.watch(playerWorkspaceGamesSourceProvider(key));
    return async.when(
      loading:
          () => Center(
            child: SizedBox(
              width: 22,
              height: 22,
              child: DesktopSpinner(
                strokeWidth: 2,
                color: context.chessColors.accent,
              ),
            ),
          ),
      error:
          (error, _) =>
              phonePrep == null
                  ? _InlineEmpty(
                    icon: Icons.error_outline_rounded,
                    title: 'Could not open games',
                    subtitle: '$error',
                  )
                  : SingleChildScrollView(
                    padding: const EdgeInsets.all(16),
                    child: _InlineEmpty(
                      icon: Icons.error_outline_rounded,
                      title: 'Could not open games',
                      subtitle:
                          'Download the games again from Sources or choose another account.',
                      actionLabel: 'Choose source',
                      onAction: phonePrep!.chooseSource,
                    ),
                  ),
      data:
          (source) => LocalChessFilesView(
            key: phonePrep == null ? ValueKey<Object?>(initialFilter) : null,
            phonePrep: phonePrep,
            selectedPath: path,
            onSelectPath: (_) {},
            stateOverride: LocalChessLibraryState(
              source: source,
              selectedPath: path,
            ),
            onRefreshOverride: () async {
              PlayerPgnCatalog.instance.invalidate(path);
              ref.invalidate(playerWorkspaceGamesSourceProvider(key));
              await ref.read(playerWorkspaceGamesSourceProvider(key).future);
            },
            initialFilter: initialFilter,
            onFilterChanged: onFilterChanged,
            playerFideId: playerFideId,
            playerAliases: playerAliases,
            openingTreeIndexOverride: treeIndex,
            controller: controller,
            // The Players Games tab already owns the source identity and
            // actions, so the local database filename strip is redundant.
            showCountMeta: false,
            showDatabaseHeader: false,
            compactTablePadding: true,
            showLatestGamesFirst: true,
          ),
    );
  }
}

/// Names that identify the player in PGN White/Black tags. Mirrors
/// `_aliasesFor` in player_workspace.dart so the stats agree with import stats.
List<String> _statsAliases(PlayerWorkspacePlayer player) {
  final aliases = <String>{
    player.displayName,
    if (player.title != null) '${player.title} ${player.displayName}',
    for (final account in player.allAccounts) ...[
      account.username,
      if (account.displayName != null) account.displayName!,
    ],
  };
  return aliases
      .where((alias) => alias.trim().isNotEmpty)
      .toList(growable: false);
}

class _BuildTreeTab extends HookConsumerWidget {
  const _BuildTreeTab({required this.player, required this.onGoToAccounts});

  final PlayerWorkspacePlayer player;
  final VoidCallback onGoToAccounts;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(_playerTreeBuildProvider);
    final workspaceState = ref.watch(playerWorkspaceProvider);
    final choices = _treeChoices(player);
    final side = useState(PlayerBuildTreePreparationSide.both);
    final combinedBuildQueued = useState(false);
    final combinedBuildCancellation = useRef<OperationCancellationToken?>(null);
    final combinedChoice = choices.first;
    final combinedOperation = _operationForSource(
      workspaceState.operations,
      PlayerWorkspaceSource.combined,
    );
    final sourcePreparationOperation = _firstSourcePreparationOperation(
      workspaceState.operations,
    );
    final preparationOperation =
        combinedOperation ?? sourcePreparationOperation;
    final hasSourceGames = _hasDownloadedSourceGames(player);
    final canPrepareCombined =
        combinedChoice.target == null &&
        (hasSourceGames || preparationOperation != null);
    final hasAnyGames =
        choices.any((choice) => choice.target != null) || canPrepareCombined;

    void queueCombinedTreeBuild() {
      if (combinedBuildQueued.value) return;
      final cancellationToken = OperationCancellationToken();
      combinedBuildCancellation.value = cancellationToken;
      combinedBuildQueued.value = true;
      unawaited(
        _prepareAndBuildCombinedTree(
          context,
          ref,
          player,
          preparationSide: side.value,
          cancellationToken: cancellationToken,
          onPreparationFinished: () {
            if (context.mounted &&
                identical(combinedBuildCancellation.value, cancellationToken)) {
              combinedBuildCancellation.value = null;
              combinedBuildQueued.value = false;
            }
          },
        ),
      );
    }

    void stopCombinedTreeBuild() {
      combinedBuildCancellation.value?.cancel();
      combinedBuildCancellation.value = null;
      combinedBuildQueued.value = false;
      ref
          .read(playerWorkspaceProvider.notifier)
          .cancelCombinedDatabasePreparation(player.id);
    }

    final phone = isCompactWebLayout(context);
    if (phone && !hasAnyGames) {
      return _PrepNeedsGames(onSources: onGoToAccounts);
    }
    final targets = <Widget>[
      for (final choice in choices) ...[
        if (choice.source == PlayerWorkspaceSource.combined &&
            (combinedBuildQueued.value ||
                (choice.target == null && canPrepareCombined)))
          _PreparingCombinedTreeTargetCard(
            choice: choice,
            operation: preparationOperation,
            queued: combinedBuildQueued.value,
            onBuild: queueCombinedTreeBuild,
            onStop: stopCombinedTreeBuild,
          )
        else if (choice.target case final target?)
          _TreeTargetCard(
            target: target,
            preparationSide: side.value,
            player: player,
          )
        else if (choice.needsSync)
          _DisabledTreeTargetCard(
            choice: choice,
            onGoToAccounts: onGoToAccounts,
          ),
        if (phone) const SizedBox(height: 10),
      ],
    ];
    if (phone) {
      return _PhoneTrees(
        side: side.value,
        onChanged: (value) => side.value = value,
        onSources: onGoToAccounts,
        targets: targets,
      );
    }

    return DesktopScrollHost(
      child: ListView(
        padding: EdgeInsets.fromLTRB(
          PageInset.of(context),
          PageGrid.space2,
          PageInset.of(context),
          PageGrid.space8,
        ),
        children: [
          _WorkspaceSectionHeading(
            title: 'Opening trees',
            description:
                hasAnyGames
                    ? null
                    : 'Download games or import a PGN to build an opening tree.',
            action:
                hasAnyGames
                    ? DesktopSegmentedTabs<PlayerBuildTreePreparationSide>(
                      selected: side.value,
                      onChanged: (value) => side.value = value,
                      tabs: [
                        for (final option
                            in PlayerBuildTreePreparationSide.values)
                          DesktopSegmentedTab(
                            value: option,
                            label: _prepSideLabel(option),
                          ),
                      ],
                    )
                    : DesktopToolbarPillButton(
                      label: 'Go to Accounts',
                      icon: Icons.arrow_forward_rounded,
                      onPress: onGoToAccounts,
                      tone: DesktopToolbarPillTone.primary,
                    ),
          ),
          if (hasAnyGames) ...targets,
        ],
      ),
    );
  }
}

String _prepSideLabel(PlayerBuildTreePreparationSide side) {
  return switch (side) {
    PlayerBuildTreePreparationSide.white => 'vs White',
    PlayerBuildTreePreparationSide.black => 'vs Black',
    PlayerBuildTreePreparationSide.both => 'Both colours',
  };
}

class _TreeTargetCard extends HookConsumerWidget {
  const _TreeTargetCard({
    required this.target,
    required this.preparationSide,
    required this.player,
  });

  final _DatabaseTarget target;
  final PlayerBuildTreePreparationSide preparationSide;
  final PlayerWorkspacePlayer player;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final startingBuild = useState(false);
    final startCancellation = useRef<OperationCancellationToken?>(null);
    final buildState = ref.watch(_playerTreeBuildProvider);
    final progress = buildState.progressFor(target.path);
    final builtIndex = buildState.indexFor(target.path);
    final localSource = ref.watch(
      localChessLibraryProvider.select((state) => state.source),
    );
    final node = localSource?.nodeForPath(target.path);
    final liveIndex =
        node is LocalChessFileNode && node.openingTreeIndex?.isUsable == true
            ? node.openingTreeIndex
            : null;
    final cachedIndexState = ref.watch(
      _cachedPlayerWorkspaceTreeIndexProvider(target.path),
    );
    final cachedIndex = cachedIndexState.valueOrNull;
    final openingTreeIndex = liveIndex ?? builtIndex ?? cachedIndex;

    void startBuild() {
      if (startingBuild.value || progress?.isActive == true) return;
      final cancellationToken = OperationCancellationToken();
      startCancellation.value = cancellationToken;
      startingBuild.value = true;
      unawaited(() async {
        try {
          await _openOrBuildLocalTreeTarget(
            context,
            ref,
            target,
            player,
            preparationSide: preparationSide,
            cancellationToken: cancellationToken,
          );
        } catch (error) {
          // Already presented as a paywall by the guard: no toast.
          if (error is DesktopPremiumRequiredException) return;
          if (!context.mounted ||
              cancellationToken.isCanceled ||
              isOperationCanceled(error)) {
            return;
          }
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(SnackBar(content: Text(error.toString())));
        } finally {
          if (context.mounted &&
              identical(startCancellation.value, cancellationToken)) {
            startCancellation.value = null;
            startingBuild.value = false;
          }
        }
      }());
    }

    void stopBuild() {
      startCancellation.value?.cancel();
      startCancellation.value = null;
      startingBuild.value = false;
      ref.read(_playerTreeBuildProvider.notifier).cancel(target.path);
      ref
          .read(localChessLibraryProvider.notifier)
          .cancelOpeningTreeBuild(target.path);
    }

    final action = LocalTreeActionButton(
      progress: progress,
      preparingBuild: startingBuild.value && progress?.isActive != true,
      checkingCache: liveIndex == null && cachedIndexState.isLoading,
      onOpen:
          openingTreeIndex != null
              ? () => _openLocalTree(
                ref,
                target,
                openingTreeIndex,
                preparationSide: preparationSide,
                player: player,
              )
              : null,
      onBuild: startBuild,
      onCancel:
          startingBuild.value || progress?.isActive == true ? stopBuild : null,
    );
    if (isCompactWebLayout(context)) {
      return _PhoneTreeCard(
        source: target.source,
        title: target.account?.sourceName ?? 'All sources',
        subtitle: '${_formatInt(target.gameCount)} games',
        action: action,
      );
    }
    return _TreeRow(
      source: target.source,
      title: target.title,
      subtitle: playerSourceGameCountLabel(target.gameCount),
      action: action,
    );
  }
}

class _TreeRow extends StatelessWidget {
  const _TreeRow({
    required this.source,
    required this.title,
    required this.subtitle,
    required this.action,
  });
  final PlayerWorkspaceSource source;
  final String title;
  final String subtitle;
  final Widget action;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 18),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: context.chessColors.divider)),
      ),
      child: Row(
        children: [
          _SourceIcon(source: source),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: context.chessColors.foreground,
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  subtitle,
                  style: TextStyle(
                    color: context.chessColors.secondary,
                    fontSize: 13,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          action,
        ],
      ),
    );
  }
}

class _DisabledTreeTargetCard extends StatelessWidget {
  const _DisabledTreeTargetCard({
    required this.choice,
    required this.onGoToAccounts,
  });
  final _TreeChoice choice;
  final VoidCallback onGoToAccounts;

  @override
  Widget build(BuildContext context) => _TreeRow(
    source: choice.source,
    title: choice.title,
    subtitle: choice.disabledReason,
    action: DesktopDialogButton(
      label: 'Go to Accounts',
      onPress: onGoToAccounts,
      icon: Icons.arrow_forward_rounded,
    ),
  );
}

class _PreparingCombinedTreeTargetCard extends StatelessWidget {
  const _PreparingCombinedTreeTargetCard({
    required this.choice,
    required this.operation,
    required this.queued,
    required this.onBuild,
    required this.onStop,
  });

  final _TreeChoice choice;
  final PlayerWorkspaceOperation? operation;
  final bool queued;
  final VoidCallback onBuild;
  final VoidCallback onStop;

  @override
  Widget build(BuildContext context) {
    if (isCompactWebLayout(context)) {
      return _PhoneTreeCard(
        source: choice.source,
        title: 'All sources',
        subtitle:
            queued || operation != null
                ? operation?.message ?? 'Preparing games…'
                : 'Combine downloaded games',
        action: DesktopDialogButton(
          key: const ValueKey('queue-combined-tree-build'),
          label: queued ? 'Stop' : 'Build tree',
          icon: queued ? Icons.stop_rounded : Icons.account_tree_outlined,
          onPress: queued ? onStop : onBuild,
        ),
      );
    }
    final preparationPercent = operation?.percent;
    final message =
        queued
            ? '${operation?.message ?? 'Preparing combined database...'}'
                '${preparationPercent == null ? '' : ' · $preparationPercent%'}'
            : operation?.message ??
                'Combine games from all downloaded sources.';
    return _TreeRow(
      source: choice.source,
      title: choice.title,
      subtitle: message,
      action: DesktopToolbarPillButton(
        key: const ValueKey('queue-combined-tree-build'),
        label: queued ? 'Tree 0%' : 'Build Tree',
        icon: Icons.account_tree_outlined,
        leading:
            queued || operation != null
                ? SizedBox(
                  width: 14,
                  height: 14,
                  child: DesktopSpinner(
                    strokeWidth: 2,
                    valueColor: AlwaysStoppedAnimation(
                      context.chessColors.accent,
                    ),
                  ),
                )
                : null,
        onPress: queued ? onStop : onBuild,
        busy: queued,
        tooltip:
            queued
                ? 'Preparing the combined database. Click to stop.'
                : 'Build the tree after preparing the combined database',
      ),
    );
  }
}

class _InlineEmpty extends StatelessWidget {
  const _InlineEmpty({
    required this.icon,
    required this.title,
    required this.subtitle,
    this.actionLabel,
    this.onAction,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.topCenter,
      child: Container(
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          color: context.chessColors.background.withValues(alpha: 0.45),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: context.chessColors.divider),
        ),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final message = Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(icon, color: context.chessColors.muted, size: 20),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: TextStyle(
                          color: context.chessColors.foreground,
                          fontSize: 14,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        subtitle,
                        style: TextStyle(
                          color: context.chessColors.secondary,
                          fontSize: 12,
                          height: 1.35,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            );
            final action =
                actionLabel == null
                    ? null
                    : DesktopToolbarPillButton(
                      label: actionLabel!,
                      icon: Icons.arrow_forward_rounded,
                      tone: DesktopToolbarPillTone.primary,
                      onPress: onAction,
                    );

            if (action == null) return message;
            if (constraints.maxWidth < 520) {
              return Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  message,
                  const SizedBox(height: 14),
                  Align(alignment: Alignment.centerRight, child: action),
                ],
              );
            }

            return Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(child: message),
                const SizedBox(width: 12),
                action,
              ],
            );
          },
        ),
      ),
    );
  }
}

class _DatabaseTarget {
  const _DatabaseTarget({
    required this.source,
    required this.title,
    required this.path,
    required this.gameCount,
    this.account,
  });

  final PlayerWorkspaceSource source;
  final String title;
  final String path;
  final int gameCount;

  /// The account this database was downloaded for; null for Combined.
  final PlayerWorkspaceAccount? account;
}

class _TreeChoice {
  const _TreeChoice({
    this.needsSync = false,
    required this.source,
    required this.title,
    required this.disabledReason,
    this.target,
  });

  final PlayerWorkspaceSource source;
  final String title;
  final String disabledReason;
  final bool needsSync;
  final _DatabaseTarget? target;
}

PlayerWorkspacePlayer? _playerById(
  List<PlayerWorkspacePlayer> players,
  String? id,
) {
  if (id == null) return null;
  for (final player in players) {
    if (player.id == id) return player;
  }
  return null;
}

bool _matchesPlayerQuery(PlayerWorkspacePlayer player, String query) {
  final clean = query.trim().toLowerCase();
  if (clean.isEmpty) return true;
  final searchable =
      <String>[
        player.displayName,
        if (player.title != null) player.title!,
        if (player.country != null) player.country!,
        if (player.fideId != null) player.fideId!,
        for (final account in player.allAccounts) ...[
          account.username,
          if (account.displayName != null) account.displayName!,
          account.source.label,
        ],
      ].join(' ').toLowerCase();
  return searchable.contains(clean);
}

@immutable
class _RatingFact {
  const _RatingFact({required this.label, required this.value});

  final String label;
  final int value;
}

/// Best available player rating, read from a linked source profile. Classical
/// is preferred, then rapid/blitz/bullet, then any other source rating.
_RatingFact? _playerPrimaryRating(PlayerWorkspacePlayer player) {
  for (final source in const [
    PlayerWorkspaceSource.chessever,
    PlayerWorkspaceSource.chesscom,
    PlayerWorkspaceSource.lichess,
  ]) {
    for (final account in player.accountsFor(source)) {
      final ratings = account.ratings;
      for (final label in const ['Classical', 'Rapid', 'Blitz', 'Bullet']) {
        final value = ratings[label];
        if (value != null && value > 0) {
          return _RatingFact(label: label, value: value);
        }
      }
      for (final entry in ratings.entries) {
        if (entry.value > 0) {
          return _RatingFact(label: entry.key, value: entry.value);
        }
      }
    }
  }
  return null;
}

_RatingFact? _strongestAccountRating(PlayerWorkspaceAccount account) {
  MapEntry<String, int>? top;
  for (final entry in account.ratings.entries) {
    if (entry.value <= 0) continue;
    if (top == null || entry.value > top.value) top = entry;
  }
  return top == null ? null : _RatingFact(label: top.key, value: top.value);
}

String? _tempoIconAssetForLabel(String label) {
  final normalized = label.trim().toLowerCase();
  if (normalized.contains('classical') || normalized.contains('standard')) {
    return PngAsset.classicalIcon;
  }
  if (normalized.contains('rapid')) return PngAsset.rapidIcon;
  if (normalized.contains('ultra')) return PngAsset.ultraBulletIcon;
  if (normalized.contains('bullet')) return PngAsset.bulletIcon;
  if (normalized.contains('blitz')) return PngAsset.blitzIcon;
  return null;
}

class _TempoIcon extends StatelessWidget {
  const _TempoIcon({required this.label, this.size = 14});

  final String label;
  final double size;

  @override
  Widget build(BuildContext context) {
    final asset = _tempoIconAssetForLabel(label);
    if (asset == null) {
      return Icon(
        Icons.equalizer_rounded,
        size: size,
        color: context.chessColors.accent,
      );
    }
    final pixelRatio = MediaQuery.devicePixelRatioOf(context);
    return Image.asset(
      asset,
      color: context.chessColors.tempoAssetTint(asset),
      width: size,
      height: size,
      cacheWidth: (size * pixelRatio).round(),
      cacheHeight: (size * pixelRatio).round(),
      filterQuality: FilterQuality.medium,
    );
  }
}

class _InlineRatingFact extends StatelessWidget {
  const _InlineRatingFact({required this.rating});

  final _RatingFact rating;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _TempoIcon(label: rating.label, size: 13),
        const SizedBox(width: 4),
        Text(
          '${rating.label} ${rating.value}',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: context.chessColors.secondary,
            fontSize: 12,
            fontWeight: FontWeight.w500,
            height: 1.2,
            fontFeatures: [FontFeature.tabularFigures()],
          ),
        ),
      ],
    );
  }
}

String _formatRelativeSync(int? ms) {
  if (ms == null || ms <= 0) return 'Never';
  final date = DateTime.fromMillisecondsSinceEpoch(ms);
  final days =
      DateUtils.dateOnly(
        DateTime.now(),
      ).difference(DateUtils.dateOnly(date)).inDays;
  if (days <= 0) return 'Today';
  if (days == 1) return 'Yesterday';
  if (days < 7) return '$days days ago';
  if (days < 14) return 'Last week';
  return _formatDate(ms);
}

List<_DatabaseTarget> _databaseTargets(PlayerWorkspacePlayer player) {
  return <_DatabaseTarget>[
    if (player.combinedPgnPath != null && player.combinedGameCount > 0)
      _DatabaseTarget(
        source: PlayerWorkspaceSource.combined,
        title: '${player.displayName} Combined',
        path: player.combinedPgnPath!,
        gameCount: player.combinedGameCount,
      ),
    for (final account in player.allAccounts)
      if (account.pgnPath != null && account.gameCount > 0)
        _DatabaseTarget(
          source: account.source,
          title: _databaseTargetTitle(player, account),
          path: account.pgnPath!,
          gameCount: account.gameCount,
          account: account,
        ),
  ];
}

List<_TreeChoice> _treeChoices(PlayerWorkspacePlayer player) {
  final targets = _databaseTargets(player);
  final combinedTarget = _firstDatabaseTarget(
    targets,
    PlayerWorkspaceSource.combined,
  );
  final hasSourceGames = player.allAccounts.any(
    (account) => account.hasDownloadedGames,
  );
  return <_TreeChoice>[
    _treeChoiceFor(
      source: PlayerWorkspaceSource.combined,
      title: 'Combined database',
      target: combinedTarget,
      fallbackReason:
          hasSourceGames ? 'Build combined first.' : 'Download games first.',
    ),
    for (final source in const [
      PlayerWorkspaceSource.chessever,
      PlayerWorkspaceSource.chesscom,
      PlayerWorkspaceSource.lichess,
      PlayerWorkspaceSource.manual,
    ])
      ..._treeChoicesForSource(source, targets),
  ];
}

bool _hasDownloadedSourceGames(PlayerWorkspacePlayer player) {
  return player.allAccounts.any((account) => account.hasDownloadedGames);
}

PlayerWorkspaceOperation? _firstSourcePreparationOperation(
  Map<String, PlayerWorkspaceOperation> operations,
) {
  for (final operation in operations.values) {
    if (operation.source != PlayerWorkspaceSource.combined) return operation;
  }
  return null;
}

_DatabaseTarget? _firstDatabaseTarget(
  List<_DatabaseTarget> targets,
  PlayerWorkspaceSource source,
) {
  for (final target in targets) {
    if (target.source == source) return target;
  }
  return null;
}

/// A source database's title in Build Tree and on the board tabs it opens:
/// `Lichess · @hikaru`, `ChessEver · GM Magnus Carlsen`, `sadler games`.
/// Never a raw stored label (see `player_source_label.dart`).
String _databaseTargetTitle(
  PlayerWorkspacePlayer player,
  PlayerWorkspaceAccount account,
) {
  return switch (account.source) {
    PlayerWorkspaceSource.lichess || PlayerWorkspaceSource.chesscom =>
      account.username.trim().isEmpty
          ? '${player.displayName} · ${account.source.label}'
          : '${account.source.label} · ${account.sourceName}',
    PlayerWorkspaceSource.chessever =>
      'ChessEver · ${account.sourceIdentityLine}',
    PlayerWorkspaceSource.manual => account.sourceName,
    PlayerWorkspaceSource.combined => '${player.displayName} Combined',
  };
}

List<_TreeChoice> _treeChoicesForSource(
  PlayerWorkspaceSource source,
  List<_DatabaseTarget> targets,
) {
  final sourceTargets = targets
      .where((target) => target.source == source)
      .toList(growable: false);
  if (sourceTargets.isEmpty) {
    return <_TreeChoice>[
      _treeChoiceFor(
        source: source,
        title: source.label,
        target: null,
        fallbackReason: 'Download games first.',
      ),
    ];
  }
  return <_TreeChoice>[
    for (final target in sourceTargets)
      _treeChoiceFor(
        source: source,
        title: target.title,
        target: target,
        fallbackReason: 'Download games first.',
      ),
  ];
}

_TreeChoice _treeChoiceFor({
  required PlayerWorkspaceSource source,
  required String title,
  required _DatabaseTarget? target,
  required String fallbackReason,
}) {
  if (target == null || target.gameCount <= 0) {
    return _TreeChoice(
      source: source,
      title: title,
      disabledReason: fallbackReason,
    );
  }
  if (!File(target.path).existsSync()) {
    return _TreeChoice(
      source: source,
      title: title,
      disabledReason: 'Re-sync games first.',
      needsSync: true,
    );
  }
  return _TreeChoice(
    source: source,
    title: title,
    disabledReason: '',
    target: target,
  );
}

/// Opens the same per-source tree used by the Players Build Tree tab, building
/// its local index first when needed. If the source has not been downloaded
/// yet, it is synced through [PlayerWorkspaceNotifier] before tree generation.
/// Opening trees: tree files are kept and stay exportable and removable;
/// building a tree and exploring one interactively are Premium.
const DesktopAccessContext _openingTreeExplore = DesktopAccessContext(
  feature: DesktopFeature.openingTree,
  action: DesktopAction.previewNavigate,
  origin: DesktopDiscoveryOrigin.localFile,
);

bool _admitOpeningTree(BuildContext context, DesktopAction action) =>
    admitDesktopAction(
      ProviderScope.containerOf(context, listen: false),
      _openingTreeExplore.copyWith(action: action),
      surface: 'opening_tree_${action.name}',
    );

Future<void> openOrBuildPlayerWorkspaceSourceTree({
  required BuildContext context,
  required WidgetRef ref,
  required PlayerWorkspacePlayer player,
  required PlayerWorkspaceSource source,
  required PlayerBuildTreePreparationSide preparationSide,
}) async {
  // Denied => no player selection side effects, no combined rebuild, no build.
  if (!_admitOpeningTree(context, DesktopAction.previewNavigate)) return;
  final workspaceNotifier = ref.read(playerWorkspaceProvider.notifier);
  await workspaceNotifier.selectPlayer(player.id);

  var currentPlayer =
      _playerById(ref.read(playerWorkspaceProvider).players, player.id) ??
      player;
  var choice = _treeChoiceForSource(currentPlayer, source);
  if (choice.target == null) {
    final account = currentPlayer.account(source);
    if (account == null) {
      throw StateError('${source.label} is not connected.');
    }
    if (account.source == PlayerWorkspaceSource.lichess ||
        account.source == PlayerWorkspaceSource.chesscom) {
      if (!context.mounted) return;
      final preferences = await showPlayerDownloadOptionsDialog(
        context,
        account: account,
      );
      if (preferences == null || !context.mounted) return;
      await workspaceNotifier.syncAccount(
        account,
        downloadPreferences: preferences,
      );
    } else {
      await workspaceNotifier.syncAccount(account);
    }
    currentPlayer =
        _playerById(ref.read(playerWorkspaceProvider).players, player.id) ??
        currentPlayer;
    choice = _treeChoiceForSource(currentPlayer, source);
  }

  final target = choice.target;
  if (target == null) {
    throw StateError(
      'No ${source.label} games were available to build a tree.',
    );
  }
  if (!context.mounted) return;

  final cachedIndex = await ref.read(
    _cachedPlayerWorkspaceTreeIndexProvider(target.path).future,
  );
  if (!context.mounted) return;
  if (cachedIndex?.isUsable == true) {
    _openLocalTree(
      ref,
      target,
      cachedIndex!,
      preparationSide: preparationSide,
      player: currentPlayer,
    );
    return;
  }

  await _buildLocalTree(
    context,
    ref,
    target,
    currentPlayer,
    preparationSide: preparationSide,
  );
}

_TreeChoice _treeChoiceForSource(
  PlayerWorkspacePlayer player,
  PlayerWorkspaceSource source,
) {
  final choices = _treeChoicesForSource(source, _databaseTargets(player));
  return choices.first;
}

Future<void> _prepareAndBuildCombinedTree(
  BuildContext context,
  WidgetRef ref,
  PlayerWorkspacePlayer player, {
  required PlayerBuildTreePreparationSide preparationSide,
  required OperationCancellationToken cancellationToken,
  required VoidCallback onPreparationFinished,
}) async {
  var preparationFinished = false;
  void finishPreparation() {
    if (preparationFinished) return;
    preparationFinished = true;
    onPreparationFinished();
  }

  try {
    cancellationToken.throwIfCanceled();
    final readyPlayer = await ref
        .read(playerWorkspaceProvider.notifier)
        .prepareCombinedDatabaseForTree(player.id);
    cancellationToken.throwIfCanceled();
    if (!context.mounted) return;
    if (readyPlayer == null) {
      throw StateError(
        'No downloaded games are available for a combined tree.',
      );
    }
    final choice = _treeChoiceForSource(
      readyPlayer,
      PlayerWorkspaceSource.combined,
    );
    final target = choice.target;
    if (target == null) {
      throw StateError('The combined database could not be prepared.');
    }
    finishPreparation();
    await _buildLocalTree(
      context,
      ref,
      target,
      readyPlayer,
      preparationSide: preparationSide,
      cancellationToken: cancellationToken,
    );
  } catch (error) {
    if (!context.mounted) return;
    finishPreparation();
    if (isOperationCanceled(error)) return;
    // Already presented as a paywall by the guard: no toast.
    if (error is DesktopPremiumRequiredException) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(error.toString())));
  }
}

Future<void> _buildLocalTree(
  BuildContext context,
  WidgetRef ref,
  _DatabaseTarget target,
  PlayerWorkspacePlayer player, {
  required PlayerBuildTreePreparationSide preparationSide,
  OperationCancellationToken? cancellationToken,
}) async {
  if (!_admitOpeningTree(context, DesktopAction.recompute)) return;
  cancellationToken?.throwIfCanceled();
  final index = await ref
      .read(_playerTreeBuildProvider.notifier)
      .build(target.path);
  cancellationToken?.throwIfCanceled();
  if (!context.mounted || index?.isUsable != true) return;
  ref.invalidate(_cachedPlayerWorkspaceTreeIndexProvider(target.path));
  _openLocalTree(
    ref,
    target,
    index!,
    preparationSide: preparationSide,
    player: player,
  );
}

Future<void> _openOrBuildLocalTreeTarget(
  BuildContext context,
  WidgetRef ref,
  _DatabaseTarget target,
  PlayerWorkspacePlayer player, {
  required PlayerBuildTreePreparationSide preparationSide,
  OperationCancellationToken? cancellationToken,
}) async {
  if (!_admitOpeningTree(context, DesktopAction.previewNavigate)) return;
  cancellationToken?.throwIfCanceled();
  PlayerOpeningTreeIndex? cachedIndex;
  try {
    cachedIndex = await ref.read(
      _cachedPlayerWorkspaceTreeIndexProvider(target.path).future,
    );
  } catch (_) {
    // Cache lookup is best-effort. A real miss still needs to build normally.
  }
  cancellationToken?.throwIfCanceled();
  if (!context.mounted) return;
  if (cachedIndex?.isUsable == true) {
    _openLocalTree(
      ref,
      target,
      cachedIndex!,
      preparationSide: preparationSide,
      player: player,
    );
    return;
  }
  cancellationToken?.throwIfCanceled();
  await _buildLocalTree(
    context,
    ref,
    target,
    player,
    preparationSide: preparationSide,
    cancellationToken: cancellationToken,
  );
}

void _openLocalTree(
  WidgetRef ref,
  _DatabaseTarget target,
  PlayerOpeningTreeIndex index, {
  required PlayerBuildTreePreparationSide preparationSide,
  required PlayerWorkspacePlayer player,
}) {
  final tabId = openBoardGameTab(
    ref,
    BoardTabGameArgs(
      pgn: '',
      label: target.title,
      whiteName: '',
      blackName: '',
      fenSeed: _startingFen,
      initialFen: _startingFen,
      databaseTitle: target.title,
      localOpeningTreeIndex: index,
      localOpeningTreeTitle: target.title,
      // A Player tree is intentionally fixed to the selected source. The
      // library keeps its picker, but switching to Global or another tree here
      // would silently break the player's prep scope.
      hideLocalOpeningTreePicker: true,
      accessContext: _openingTreeExplore,
    ),
    reuseExisting: false,
  );
  if (tabId.isEmpty) return;
  // Seed the opening explorer with the chosen prep colour. Local trees carry
  // per-colour buckets, so this filters the tree by side via the same
  // BoardExplorerScope → gamebase filter seam used by Players tree actions
  // (NotationOpeningPanel applies scope.playerColor on open).
  final color = preparationSide.targetPlayerColor;
  ref
      .read(boardExplorerScopeByTabIdProvider.notifier)
      .update(
        (scopes) => <String, BoardExplorerScope>{
          ...scopes,
          tabId: buildPlayerTreeExplorerScope(
            player: _workspaceGamebasePlayer(player),
            playerAliases: _workspaceGamebasePlayerAliases(player),
            playerColor: color,
          ),
        },
      );
  ref.read(rightRailActivePageProvider(tabId).notifier).state = 1;
  try {
    unawaited(
      ref
          .read(localLibraryRegistryProvider.notifier)
          .registerAll(
            <String>[target.path],
            metadataByPath: <String, LocalLibraryEntryMetadata>{
              target.path: LocalLibraryEntryMetadata.playerWorkspace(
                playerId: player.id,
                playerName: player.displayName,
                gameCount: target.gameCount,
                indexedAt: index.generatedAt,
                playerWorkspaceSource: target.source.storageKey,
              ),
            },
          )
          .then<void>((_) {}, onError: (Object _, StackTrace __) {}),
    );
  } catch (_) {
    // Registry metadata is best-effort and must never block opening the tree.
  }
}

/// Minimal [GamebasePlayer] from a workspace player, used only to carry the
/// prep-colour scope into the opening explorer for a locally-built tree.
GamebasePlayer _workspaceGamebasePlayer(PlayerWorkspacePlayer player) {
  return GamebasePlayer(
    id: player.chesseverPlayerId ?? player.fideId ?? player.id,
    fideId: player.fideId ?? '',
    name: player.displayName,
    gender: PlayerGender.male,
    fed: player.country ?? '',
    title: player.title,
  );
}

List<GamebasePlayer> _workspaceGamebasePlayerAliases(
  PlayerWorkspacePlayer player,
) {
  final seenNames = <String>{_treePlayerAliasKey(player.displayName)};
  final aliases = <GamebasePlayer>[];

  void addAlias(PlayerWorkspaceAccount account, String? name) {
    final trimmed = name?.trim() ?? '';
    final key = _treePlayerAliasKey(trimmed);
    if (key.isEmpty || !seenNames.add(key)) return;
    aliases.add(
      GamebasePlayer(
        // This ID is deliberately local-only. BoardExplorerScope keeps the
        // canonical ChessEver ID in playerIds for any remote fallback.
        id: 'workspace-${account.identityKey}',
        fideId: '',
        name: trimmed,
        gender: PlayerGender.male,
        fed: player.country ?? '',
      ),
    );
  }

  for (final account in player.allAccounts) {
    addAlias(account, account.username);
    addAlias(account, account.displayName);
  }
  return List<GamebasePlayer>.unmodifiable(aliases);
}

String _treePlayerAliasKey(String value) =>
    value.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');

Future<void> _runAccountSync(
  BuildContext context,
  WidgetRef ref,
  PlayerWorkspaceAccount account,
) async {
  try {
    final external =
        account.source == PlayerWorkspaceSource.lichess ||
        account.source == PlayerWorkspaceSource.chesscom;
    final preferences =
        external
            ? await showPlayerDownloadOptionsDialog(context, account: account)
            : null;
    if (!context.mounted || (external && preferences == null)) return;
    await ref
        .read(playerWorkspaceProvider.notifier)
        .syncAccount(account, downloadPreferences: preferences);
  } catch (error) {
    // Already presented as a paywall by the guard: no toast.
    if (error is DesktopPremiumRequiredException) return;
    if (!context.mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(error.toString())));
  }
}

Future<void> _confirmReinstallAccount(
  BuildContext context,
  WidgetRef ref,
  PlayerWorkspaceAccount account,
) async {
  final confirmed = await showFDialog<bool>(
    context: context,
    builder:
        (context, _, animation) => _ConfirmReinstallAccountDialog(
          account: account,
          animation: animation,
        ),
  );
  if (confirmed != true || !context.mounted) return;
  await _runAccountReinstall(context, ref, account);
}

Future<void> _runAccountReinstall(
  BuildContext context,
  WidgetRef ref,
  PlayerWorkspaceAccount account,
) async {
  try {
    await ref.read(playerWorkspaceProvider.notifier).reinstallAccount(account);
  } catch (error) {
    // Already presented as a paywall by the guard: no toast.
    if (error is DesktopPremiumRequiredException) return;
    if (!context.mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(error.toString())));
  }
}

Future<void> _runCancelAccountOperation(
  BuildContext context,
  WidgetRef ref,
  PlayerWorkspaceAccount account,
) async {
  try {
    await ref
        .read(playerWorkspaceProvider.notifier)
        .cancelAccountOperation(account);
  } catch (error) {
    if (!context.mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(error.toString())));
  }
}

Future<void> _runRefreshAccountEntry(
  BuildContext context,
  WidgetRef ref,
  PlayerWorkspaceAccount account,
) async {
  try {
    await ref
        .read(playerWorkspaceProvider.notifier)
        .refreshAccountEntry(account);
  } catch (error) {
    // Already presented as a paywall by the guard: no toast.
    if (error is DesktopPremiumRequiredException) return;
    if (!context.mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(error.toString())));
  }
}

Future<void> _confirmRemoveAccountEntry(
  BuildContext context,
  WidgetRef ref,
  PlayerWorkspaceAccount account,
) async {
  final confirmed = await showFDialog<bool>(
    context: context,
    builder:
        (context, _, animation) => _ConfirmRemoveAccountDialog(
          source: account.source,
          account: account,
          animation: animation,
        ),
  );
  if (confirmed != true || !context.mounted) return;
  try {
    await ref
        .read(playerWorkspaceProvider.notifier)
        .removeAccountEntry(account);
  } catch (error) {
    if (!context.mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(error.toString())));
  }
}

Future<void> _showRenamePlayerDialog(
  BuildContext context,
  WidgetRef ref,
  PlayerWorkspacePlayer player,
) {
  return showFDialog<void>(
    context: context,
    builder:
        (context, _, animation) => _RenamePlayerDialog(
          player: player,
          animation: animation,
          onRename:
              (name) => ref
                  .read(playerWorkspaceProvider.notifier)
                  .renamePlayer(player.id, name),
        ),
  );
}

Future<void> _confirmRemovePlayer(
  BuildContext context,
  WidgetRef ref,
  PlayerWorkspacePlayer player,
) async {
  final confirmed = await showFDialog<bool>(
    context: context,
    builder:
        (context, _, animation) =>
            _ConfirmRemovePlayerDialog(player: player, animation: animation),
  );
  if (confirmed != true || !context.mounted) return;
  try {
    await ref.read(playerWorkspaceProvider.notifier).removePlayer(player.id);
  } catch (error) {
    if (!context.mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(error.toString())));
  }
}

Future<void> _showAddAccountChoiceDialog(
  BuildContext context,
  WidgetRef ref,
) async {
  final source = await showFDialog<PlayerWorkspaceSource>(
    context: context,
    builder:
        (context, _, animation) =>
            _AddAccountChoiceDialog(animation: animation),
  );
  if (source == null || !context.mounted) return;
  await _showAccountConnectFlow(context, ref, source);
}

Future<void> _showAccountConnectFlow(
  BuildContext context,
  WidgetRef ref,
  PlayerWorkspaceSource source,
) async {
  if (source == PlayerWorkspaceSource.chessever) {
    final lockedFideId = _normalizedDialogFideId(
      ref.read(playerWorkspaceProvider).selectedPlayer?.fideId,
    );
    if (lockedFideId != null) {
      try {
        await ref
            .read(playerWorkspaceProvider.notifier)
            .reconnectLockedChessEverSource();
      } catch (error) {
        // Already presented as a paywall by the guard: no toast.
        if (error is DesktopPremiumRequiredException) return;
        if (!context.mounted) return;
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(_stageErrorText(error))));
      }
      return;
    }
    await _showConnectChessEverDialog(context, ref);
    return;
  }
  if (source == PlayerWorkspaceSource.manual) {
    await _showManualPgnDialog(context, ref);
    return;
  }
  if (source == PlayerWorkspaceSource.lichess ||
      source == PlayerWorkspaceSource.chesscom) {
    await _showConnectAccountsDialog(context, ref, source);
  }
}

/// Opens the multi-username connect dialog for an online platform. One dialog
/// stages several usernames — each verified against Lichess/Chess.com as it is
/// added — then attaches every confirmed account to the selected player in a
/// single write. Reached from the source rail, the Accounts tab, the "Add
/// another username" button, and the add-player flow, so all four routes share
/// the same "add one or many" surface.
Future<void> _showConnectAccountsDialog(
  BuildContext context,
  WidgetRef ref,
  PlayerWorkspaceSource source,
) {
  final player = ref.read(playerWorkspaceProvider).selectedPlayer;
  final existing = <String>[
    if (player != null)
      for (final account in player.accountsFor(source)) account.username,
  ];
  final repository = ref.read(playerWorkspaceRepositoryProvider);
  return showFDialog<void>(
    context: context,
    builder:
        (context, _, animation) => _ConnectAccountsDialog(
          source: source,
          animation: animation,
          existingUsernames: existing,
          onValidate:
              (username) => switch (source) {
                PlayerWorkspaceSource.lichess => repository.fetchLichessAccount(
                  username,
                ),
                PlayerWorkspaceSource.chesscom => repository
                    .fetchChessComAccount(username),
                _ => throw StateError('Unsupported account source.'),
              },
          onConnect:
              (accounts) => ref
                  .read(playerWorkspaceProvider.notifier)
                  .attachFetchedAccounts(accounts),
        ),
  );
}

Future<void> _showEditAccountDialog(
  BuildContext context,
  WidgetRef ref,
  PlayerWorkspaceAccount account,
) {
  if (account.source != PlayerWorkspaceSource.lichess &&
      account.source != PlayerWorkspaceSource.chesscom) {
    return Future<void>.value();
  }
  return showFDialog<void>(
    context: context,
    builder:
        (context, _, animation) => _ConnectAccountDialog(
          source: account.source,
          animation: animation,
          initialUsername: account.username,
          title: 'Edit ${account.source.label}',
          submitLabel: 'Save',
          submitIcon: Icons.check_rounded,
          onConnect: (username) async {
            await ref
                .read(playerWorkspaceProvider.notifier)
                .editExternalAccount(account: account, username: username);
          },
        ),
  );
}

Future<void> _showManualPgnDialog(BuildContext context, WidgetRef ref) {
  return showFDialog<void>(
    context: context,
    builder:
        (context, _, animation) => _ManualPgnDialog(
          animation: animation,
          onImportPgn:
              (label, pgn) => ref
                  .read(playerWorkspaceProvider.notifier)
                  .importManualPgn(label: label, pgn: pgn),
          onImportPaths:
              (paths) => ref
                  .read(playerWorkspaceProvider.notifier)
                  .importManualPgnPaths(paths: paths),
        ),
  );
}

/// forui paints a dialog in the page's own colour, darker than the dimmed page
/// behind it. The panel colour and a hairline give it an edge.
FDialogStyle _prepDialogStyle(BuildContext context, FDialogStyle style) =>
    style.copyWith(
      decoration: BoxDecoration(
        color: context.chessColors.panel,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: context.chessColors.divider),
      ),
    );

class _AddAccountChoiceDialog extends StatelessWidget {
  const _AddAccountChoiceDialog({
    required this.animation,
    this.title = 'Add account',
    this.body = 'Choose the source to connect to this player.',
    this.sources = const [
      PlayerWorkspaceSource.chessever,
      PlayerWorkspaceSource.chesscom,
      PlayerWorkspaceSource.lichess,
      PlayerWorkspaceSource.manual,
    ],
  });

  final Animation<double> animation;
  final String title;
  final String body;
  final List<PlayerWorkspaceSource> sources;

  @override
  Widget build(BuildContext context) {
    return FDialog.raw(
      style: (style) => _prepDialogStyle(context, style),
      animation: animation,
      constraints: const BoxConstraints(maxWidth: 460),
      builder: (context, _) {
        return _PrepDialogBody(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                title,
                style: TextStyle(
                  color: context.chessColors.foreground,
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                body,
                style: TextStyle(
                  color: context.chessColors.secondary,
                  fontSize: 12,
                  height: 1.35,
                ),
              ),
              const SizedBox(height: 16),
              for (final source in sources) ...[
                _SourceChoiceButton(
                  source: source,
                  onPress: () => Navigator.of(context).pop(source),
                ),
                const SizedBox(height: 8),
              ],
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerRight,
                child: DesktopDialogButton(
                  label: 'Cancel',
                  icon: Icons.close_rounded,
                  onPress: () => Navigator.of(context).pop(),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _SourceChoiceButton extends StatelessWidget {
  const _SourceChoiceButton({required this.source, required this.onPress});

  final PlayerWorkspaceSource source;
  final VoidCallback onPress;

  @override
  Widget build(BuildContext context) {
    return DesktopDialogButton(
      label: source.label,
      fillWidth: true,
      prefix: _SourceIcon(source: source),
      onPress: onPress,
      child: Align(
        alignment: Alignment.centerLeft,
        child: Text(source.accountLabel),
      ),
    );
  }
}

class _ManualPgnDialog extends StatefulWidget {
  const _ManualPgnDialog({
    required this.animation,
    required this.onImportPgn,
    required this.onImportPaths,
  });

  final Animation<double> animation;
  final Future<void> Function(String label, String pgn) onImportPgn;
  final Future<void> Function(List<String> paths) onImportPaths;

  @override
  State<_ManualPgnDialog> createState() => _ManualPgnDialogState();
}

class _ManualPgnDialogState extends State<_ManualPgnDialog> {
  late final TextEditingController _labelController;
  late final TextEditingController _pgnController;
  bool _working = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _labelController = TextEditingController(text: 'Manual PGN');
    _pgnController = TextEditingController();
  }

  @override
  void dispose() {
    _labelController.dispose();
    _pgnController.dispose();
    super.dispose();
  }

  Future<void> _pickFiles() async {
    if (_working) return;
    if (!await ensureWebPgnAccess(context, importing: true)) return;
    if (kIsWeb) {
      try {
        final paths = await pickWebChessFilesIntoAppStorage(
          dialogTitle: 'Import player PGN',
          allowedExtensions: localChessPickerExtensions,
        );
        if (paths != null) await _importPaths(paths);
      } catch (error) {
        if (mounted) setState(() => _error = localChessOpenErrorMessage(error));
      }
      return;
    }
    final files = await FilePicker.pickFiles(
      dialogTitle: 'Import player PGN',
      type: FileType.custom,
      allowedExtensions: localChessPickerExtensions,
      windowsOptions: const WindowsOptions(lockParentWindow: true),
      linuxOptions: const LinuxOptions(lockParentWindow: true),
    );
    final paths = files
        .map((file) => file.path)
        .whereType<String>()
        .where((path) => path.trim().isNotEmpty)
        .toList(growable: false);
    if (paths.isEmpty) return;
    await _importPaths(paths);
  }

  Future<void> _pickFolder() async {
    if (_working) return;
    if (!await ensureWebPgnAccess(context, importing: true)) return;
    if (kIsWeb) {
      try {
        final picked = await pickWebChessFolderIntoAppStorage();
        if (picked != null) await _importPaths([picked.directory]);
      } catch (error) {
        if (mounted) setState(() => _error = localChessOpenErrorMessage(error));
      }
      return;
    }
    final directoryUri = await FilePicker.pickDirectory(
      dialogTitle: 'Import player PGN folder',
      windowsOptions: const WindowsOptions(lockParentWindow: true),
      linuxOptions: const LinuxOptions(lockParentWindow: true),
    );
    final path = directoryUri?.toFilePath();
    if (path == null || path.trim().isEmpty) return;
    await _importPaths(<String>[path]);
  }

  Future<void> _importPaths(List<String> paths) async {
    if (!mounted) return;
    setState(() {
      _working = true;
      _error = null;
    });
    try {
      await widget.onImportPaths(paths);
      if (!mounted) return;
      Navigator.of(context).pop();
    } catch (error) {
      // Already presented as a paywall by the guard: no error row.
      if (error is DesktopPremiumRequiredException) {
        if (mounted) setState(() => _working = false);
        return;
      }
      if (!mounted) return;
      setState(() {
        _working = false;
        _error = error.toString();
      });
    }
  }

  Future<void> _submitPgn() async {
    final pgn = _pgnController.text.trim();
    if (pgn.isEmpty || _working) return;
    setState(() {
      _working = true;
      _error = null;
    });
    try {
      await widget.onImportPgn(_labelController.text, pgn);
      if (!mounted) return;
      Navigator.of(context).pop();
    } catch (error) {
      // Already presented as a paywall by the guard: no error row.
      if (error is DesktopPremiumRequiredException) {
        if (mounted) setState(() => _working = false);
        return;
      }
      if (!mounted) return;
      setState(() {
        _working = false;
        _error = error.toString();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return FDialog.raw(
      style: (style) => _prepDialogStyle(context, style),
      animation: widget.animation,
      constraints: const BoxConstraints(maxWidth: 620, maxHeight: 720),
      builder: (context, _) {
        return _PrepDialogBody(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(
                    Icons.note_add_outlined,
                    color: context.chessColors.accent,
                    size: 22,
                  ),
                  SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      'Import manual PGN',
                      style: TextStyle(
                        color: context.chessColors.foreground,
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              DesktopSearchField(
                controller: _labelController,
                hintText: 'Source label',
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: 12),
              FTheme(
                data: context.chessColors.forui,
                child: FTextField(
                  controller: _pgnController,
                  hint: 'Paste one or more PGN games',
                  minLines: 8,
                  maxLines: 12,
                  onChange: (_) => setState(() {}),
                ),
              ),
              if (_error != null) ...[
                const SizedBox(height: 10),
                Text(
                  _error!,
                  style: TextStyle(
                    color: context.chessColors.error,
                    fontSize: 12,
                  ),
                ),
              ],
              const SizedBox(height: 18),
              Wrap(
                alignment: WrapAlignment.end,
                spacing: 8,
                runSpacing: 8,
                children: [
                  DesktopDialogButton(
                    label: 'Choose files',
                    icon: Icons.file_open_outlined,
                    onPress: _working ? null : () => unawaited(_pickFiles()),
                  ),
                  DesktopDialogButton(
                    label: 'Choose folder',
                    icon: Icons.folder_open_outlined,
                    onPress: _working ? null : () => unawaited(_pickFolder()),
                  ),
                  DesktopDialogButton(
                    label: 'Cancel',
                    icon: Icons.close_rounded,
                    onPress:
                        _working ? null : () => Navigator.of(context).pop(),
                  ),
                  DesktopToolbarPillButton(
                    label: _working ? 'Importing' : 'Import pasted PGN',
                    icon: Icons.note_add_outlined,
                    tone: DesktopToolbarPillTone.primary,
                    onPress:
                        !_working && _pgnController.text.trim().isNotEmpty
                            ? () => unawaited(_submitPgn())
                            : null,
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}

class _ConfirmRemoveAccountDialog extends StatelessWidget {
  const _ConfirmRemoveAccountDialog({
    required this.source,
    required this.animation,
    this.account,
  });

  final PlayerWorkspaceSource source;
  final Animation<double> animation;
  final PlayerWorkspaceAccount? account;

  @override
  Widget build(BuildContext context) {
    final currentAccount = account;
    final title =
        currentAccount == null
            ? 'Remove ${source.label}'
            : 'Remove ${currentAccount.sourceIdentityLine}';
    return FDialog.raw(
      style: (style) => _prepDialogStyle(context, style),
      animation: animation,
      constraints: const BoxConstraints(maxWidth: 430),
      builder: (context, _) {
        return _PrepDialogBody(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  _SourceIcon(source: source),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      title,
                      style: TextStyle(
                        color: context.chessColors.foreground,
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                source == PlayerWorkspaceSource.manual
                    ? 'This removes the manual PGN from this player, deletes the generated PGN file and local cache, and rebuilds the combined database.'
                    : 'This disconnects the account, deletes its generated PGN files and local cache, and rebuilds the combined database.',
                style: TextStyle(
                  color: context.chessColors.secondary,
                  fontSize: 12,
                  height: 1.4,
                ),
              ),
              const SizedBox(height: 18),
              _PrepDialogActions(
                children: [
                  DesktopDialogButton(
                    label: 'Cancel',
                    icon: Icons.close_rounded,
                    onPress: () => Navigator.of(context).pop(false),
                  ),
                  const SizedBox(width: 8),
                  DesktopDialogButton(
                    label:
                        source == PlayerWorkspaceSource.manual
                            ? 'Remove PGN'
                            : 'Remove',
                    icon:
                        source == PlayerWorkspaceSource.manual
                            ? Icons.delete_outline_rounded
                            : Icons.link_off_rounded,
                    tone: DesktopDialogButtonTone.danger,
                    onPress: () => Navigator.of(context).pop(true),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}

class _ConfirmReinstallAccountDialog extends StatelessWidget {
  const _ConfirmReinstallAccountDialog({
    required this.account,
    required this.animation,
  });

  final PlayerWorkspaceAccount account;
  final Animation<double> animation;

  @override
  Widget build(BuildContext context) {
    final label =
        account.displayName?.trim().isNotEmpty == true
            ? account.displayName!.trim()
            : account.username.trim();
    return FDialog.raw(
      style: (style) => _prepDialogStyle(context, style),
      animation: animation,
      constraints: const BoxConstraints(maxWidth: 450),
      builder: (context, _) {
        return _PrepDialogBody(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  _SourceIcon(source: account.source),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      'Reinstall ${account.source.label}',
                      style: TextStyle(
                        color: context.chessColors.foreground,
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                'This redownloads every game for $label and replaces this '
                'source database from scratch. The account stays connected, '
                'and the combined database will be rebuilt afterward.',
                style: TextStyle(
                  color: context.chessColors.secondary,
                  fontSize: 12,
                  height: 1.4,
                ),
              ),
              const SizedBox(height: 18),
              _PrepDialogActions(
                children: [
                  DesktopDialogButton(
                    label: 'Cancel',
                    icon: Icons.close_rounded,
                    onPress: () => Navigator.of(context).pop(false),
                  ),
                  const SizedBox(width: 8),
                  DesktopDialogButton(
                    label: 'Reinstall',
                    icon: Icons.restart_alt_rounded,
                    tone: DesktopDialogButtonTone.danger,
                    onPress: () => Navigator.of(context).pop(true),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}

class _RenamePlayerDialog extends StatefulWidget {
  const _RenamePlayerDialog({
    required this.player,
    required this.animation,
    required this.onRename,
  });

  final PlayerWorkspacePlayer player;
  final Animation<double> animation;
  final Future<void> Function(String name) onRename;

  @override
  State<_RenamePlayerDialog> createState() => _RenamePlayerDialogState();
}

class _RenamePlayerDialogState extends State<_RenamePlayerDialog> {
  late final TextEditingController _controller;
  bool _working = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.player.displayName);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final name = _controller.text.trim();
    if (name.isEmpty || _working) return;
    setState(() {
      _working = true;
      _error = null;
    });
    try {
      await widget.onRename(name);
      if (!mounted) return;
      Navigator.of(context).pop();
    } catch (error) {
      // Already presented as a paywall by the guard: no error row.
      if (error is DesktopPremiumRequiredException) {
        if (mounted) setState(() => _working = false);
        return;
      }
      if (!mounted) return;
      setState(() {
        _working = false;
        _error = error.toString();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return FDialog.raw(
      style: (style) => _prepDialogStyle(context, style),
      animation: widget.animation,
      constraints: const BoxConstraints(maxWidth: 480),
      builder: (context, _) {
        return _PrepDialogBody(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(
                    Icons.edit_outlined,
                    color: context.chessColors.accent,
                    size: 21,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      'Rename player',
                      style: TextStyle(
                        color: context.chessColors.foreground,
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              DesktopSearchField(
                controller: _controller,
                autofocus: true,
                hintText: 'Player name',
                onChanged: (_) => setState(() {}),
              ),
              if (_error != null) ...[
                const SizedBox(height: 10),
                Text(
                  _error!,
                  style: TextStyle(
                    color: context.chessColors.error,
                    fontSize: 12,
                  ),
                ),
              ],
              const SizedBox(height: 18),
              _PrepDialogActions(
                children: [
                  DesktopDialogButton(
                    label: 'Cancel',
                    icon: Icons.close_rounded,
                    onPress:
                        _working ? null : () => Navigator.of(context).pop(),
                  ),
                  const SizedBox(width: 8),
                  DesktopToolbarPillButton(
                    label: _working ? 'Renaming' : 'Rename',
                    icon: Icons.check_rounded,
                    tone: DesktopToolbarPillTone.primary,
                    onPress:
                        !_working && _controller.text.trim().isNotEmpty
                            ? () => unawaited(_submit())
                            : null,
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}

class _ConfirmRemovePlayerDialog extends StatelessWidget {
  const _ConfirmRemovePlayerDialog({
    required this.player,
    required this.animation,
  });

  final PlayerWorkspacePlayer player;
  final Animation<double> animation;

  @override
  Widget build(BuildContext context) {
    return FDialog.raw(
      style: (style) => _prepDialogStyle(context, style),
      animation: animation,
      constraints: const BoxConstraints(maxWidth: 450),
      builder: (context, _) {
        return _PrepDialogBody(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(
                    Icons.delete_outline_rounded,
                    color: context.chessColors.error,
                    size: 21,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      'Remove ${player.displayName}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: context.chessColors.foreground,
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                'This removes the player from the Players workspace and deletes generated PGN files, combined databases, and local cache from $hostLocalStorageName.',
                style: TextStyle(
                  color: context.chessColors.secondary,
                  fontSize: 12,
                  height: 1.4,
                ),
              ),
              const SizedBox(height: 18),
              _PrepDialogActions(
                children: [
                  DesktopDialogButton(
                    label: 'Cancel',
                    icon: Icons.close_rounded,
                    onPress: () => Navigator.of(context).pop(false),
                  ),
                  const SizedBox(width: 8),
                  DesktopDialogButton(
                    label: 'Remove',
                    icon: Icons.delete_outline_rounded,
                    tone: DesktopDialogButtonTone.danger,
                    onPress: () => Navigator.of(context).pop(true),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}

class _ConnectAccountDialog extends StatefulWidget {
  const _ConnectAccountDialog({
    required this.source,
    required this.animation,
    required this.onConnect,
    this.initialUsername,
    this.title,
    this.submitLabel,
    this.submitIcon = Icons.add_link_outlined,
  });

  final PlayerWorkspaceSource source;
  final Animation<double> animation;
  final Future<void> Function(String username) onConnect;
  final String? initialUsername;
  final String? title;
  final String? submitLabel;
  final IconData submitIcon;

  @override
  State<_ConnectAccountDialog> createState() => _ConnectAccountDialogState();
}

class _ConnectAccountDialogState extends State<_ConnectAccountDialog> {
  late final TextEditingController _controller;
  bool _working = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialUsername ?? '');
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final username = _controller.text.trim();
    if (username.isEmpty || _working) return;
    setState(() {
      _working = true;
      _error = null;
    });
    try {
      await widget.onConnect(username);
      if (!mounted) return;
      Navigator.of(context).pop();
    } catch (error) {
      // Already presented as a paywall by the guard: no error row.
      if (error is DesktopPremiumRequiredException) {
        if (mounted) setState(() => _working = false);
        return;
      }
      if (!mounted) return;
      setState(() {
        _working = false;
        _error = error.toString();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return FDialog.raw(
      style: (style) => _prepDialogStyle(context, style),
      animation: widget.animation,
      constraints: const BoxConstraints(maxWidth: 480),
      builder: (context, _) {
        return _PrepDialogBody(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  _SourceIcon(source: widget.source),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      widget.title ?? 'Connect ${widget.source.label}',
                      style: TextStyle(
                        color: context.chessColors.foreground,
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              DesktopSearchField(
                controller: _controller,
                autofocus: true,
                hintText: widget.source.accountLabel,
                onChanged: (_) => setState(() {}),
              ),
              if (_error != null) ...[
                const SizedBox(height: 10),
                Text(
                  _error!,
                  style: TextStyle(
                    color: context.chessColors.error,
                    fontSize: 12,
                  ),
                ),
              ],
              const SizedBox(height: 18),
              _PrepDialogActions(
                children: [
                  DesktopDialogButton(
                    label: 'Cancel',
                    icon: Icons.close_rounded,
                    onPress:
                        _working ? null : () => Navigator.of(context).pop(),
                  ),
                  const SizedBox(width: 8),
                  DesktopToolbarPillButton(
                    label:
                        _working
                            ? 'Working'
                            : (widget.submitLabel ?? 'Connect'),
                    icon: widget.submitIcon,
                    tone: DesktopToolbarPillTone.primary,
                    onPress:
                        !_working && _controller.text.trim().isNotEmpty
                            ? () => unawaited(_submit())
                            : null,
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}

enum _UsernameStageStatus { validating, ok, error }

/// One username the user has staged in the multi-connect dialog, together with
/// its live verification status. Distinct from [PlayerWorkspaceAccount] because
/// it also carries the in-flight ("validating") and failed ("error") states
/// that never reach the player model.
class _StagedUsername {
  _StagedUsername(this.input);

  final String input;
  _UsernameStageStatus status = _UsernameStageStatus.validating;
  PlayerWorkspaceAccount? account;
  String? error;

  String get key => input.trim().toLowerCase();
}

/// Connect one *or several* usernames for a single online platform in one pass.
///
/// Each username is verified against Lichess/Chess.com the moment it is added
/// (staged as a pill that resolves to the real profile name + rating, or shows
/// why it failed), so the player model is only touched on "Add" — with every
/// confirmed account attached in a single write. This is the surface the
/// add-player flow, the source rail, and "Add another username" all open, which
/// is what makes "add multiple usernames per platform" a first-class flow rather
/// than a repeated one-at-a-time loop.
class _ConnectAccountsDialog extends StatefulWidget {
  const _ConnectAccountsDialog({
    required this.source,
    required this.animation,
    required this.existingUsernames,
    required this.onValidate,
    required this.onConnect,
  });

  final PlayerWorkspaceSource source;
  final Animation<double> animation;

  /// Usernames already attached to this player for [source] — used to reject
  /// duplicates before a needless network round-trip.
  final List<String> existingUsernames;
  final Future<PlayerWorkspaceAccount> Function(String username) onValidate;
  final Future<void> Function(List<PlayerWorkspaceAccount> accounts) onConnect;

  @override
  State<_ConnectAccountsDialog> createState() => _ConnectAccountsDialogState();
}

class _ConnectAccountsDialogState extends State<_ConnectAccountsDialog> {
  final TextEditingController _controller = TextEditingController();
  final FocusNode _focusNode = FocusNode();
  final List<_StagedUsername> _staged = <_StagedUsername>[];
  late final Set<String> _existingKeys;
  String? _inputError;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _existingKeys = <String>{
      for (final username in widget.existingUsernames)
        username.trim().toLowerCase(),
    };
  }

  @override
  void dispose() {
    _controller.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  int get _okCount =>
      _staged.where((s) => s.status == _UsernameStageStatus.ok).length;

  bool get _anyValidating =>
      _staged.any((s) => s.status == _UsernameStageStatus.validating);

  void _add() {
    if (_saving) return;
    final raw = _controller.text.trim();
    if (raw.isEmpty) return;
    final key = raw.toLowerCase();
    if (_existingKeys.contains(key)) {
      setState(() => _inputError = '"$raw" is already connected.');
      return;
    }
    if (_staged.any((s) => s.key == key)) {
      setState(() => _inputError = '"$raw" is already in the list.');
      return;
    }
    final staged = _StagedUsername(raw);
    setState(() {
      _staged.insert(0, staged);
      _controller.clear();
      _inputError = null;
    });
    _focusNode.requestFocus();
    unawaited(_validate(staged));
  }

  Future<void> _validate(_StagedUsername staged) async {
    try {
      final account = await widget.onValidate(staged.input);
      if (!mounted) return;
      setState(() {
        staged.status = _UsernameStageStatus.ok;
        staged.account = account;
        staged.error = null;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        staged.status = _UsernameStageStatus.error;
        staged.error = _stageErrorText(error);
      });
    }
  }

  void _remove(_StagedUsername staged) {
    setState(() => _staged.remove(staged));
  }

  void _retry(_StagedUsername staged) {
    setState(() {
      staged.status = _UsernameStageStatus.validating;
      staged.error = null;
    });
    unawaited(_validate(staged));
  }

  Future<void> _submit() async {
    // Preserve the order in which usernames were typed (newest is inserted at
    // the top, so read the staged list in reverse when handing accounts over).
    final accounts = <PlayerWorkspaceAccount>[
      for (final staged in _staged.reversed)
        if (staged.status == _UsernameStageStatus.ok && staged.account != null)
          staged.account!,
    ];
    if (accounts.isEmpty || _saving) return;
    setState(() => _saving = true);
    try {
      await widget.onConnect(accounts);
      if (!mounted) return;
      Navigator.of(context).pop();
    } catch (error) {
      // Already presented as a paywall by the guard: no error row.
      if (error is DesktopPremiumRequiredException) {
        if (mounted) setState(() => _saving = false);
        return;
      }
      if (!mounted) return;
      setState(() {
        _saving = false;
        _inputError = _stageErrorText(error);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final canAdd = _controller.text.trim().isNotEmpty && !_saving;
    final okCount = _okCount;
    final canSubmit = okCount > 0 && !_anyValidating && !_saving;
    return FDialog.raw(
      style: (style) => _prepDialogStyle(context, style),
      animation: widget.animation,
      constraints: const BoxConstraints(maxWidth: 460),
      builder: (context, _) {
        return _PrepDialogBody(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _SourceIcon(source: widget.source),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Connect ${widget.source.label}',
                          style: TextStyle(
                            color: context.chessColors.foreground,
                            fontSize: 18,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          'Add one or more usernames — each is verified as you go.',
                          style: TextStyle(
                            color: context.chessColors.muted,
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                            height: 1.25,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              _buildInput(canAdd),
              if (_inputError != null) ...[
                const SizedBox(height: 8),
                Text(
                  _inputError!,
                  style: TextStyle(
                    color: context.chessColors.error,
                    fontSize: 12,
                  ),
                ),
              ],
              const SizedBox(height: 14),
              _buildStaged(),
              const SizedBox(height: 16),
              _PrepDialogActions(
                children: [
                  DesktopDialogButton(
                    label: 'Cancel',
                    icon: Icons.close_rounded,
                    onPress: _saving ? null : () => Navigator.of(context).pop(),
                  ),
                  const SizedBox(width: 8),
                  DesktopToolbarPillButton(
                    label:
                        _saving
                            ? 'Connecting'
                            : okCount > 0
                            ? (okCount == 1
                                ? 'Add 1 username'
                                : 'Add $okCount usernames')
                            : 'Add usernames',
                    icon: Icons.add_link_outlined,
                    tone: DesktopToolbarPillTone.primary,
                    onPress: canSubmit ? () => unawaited(_submit()) : null,
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildInput(bool canAdd) {
    return Row(
      children: [
        Expanded(
          child: Container(
            height: 38,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(
              color: context.chessColors.panel,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: context.chessColors.divider),
            ),
            child: Row(
              children: [
                Icon(
                  Icons.alternate_email_rounded,
                  size: 16,
                  color: context.chessColors.muted,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Material(
                    type: MaterialType.transparency,
                    child: TextField(
                      controller: _controller,
                      focusNode: _focusNode,
                      autofocus: true,
                      cursorColor: context.chessColors.accent,
                      textInputAction: TextInputAction.done,
                      onChanged: (_) => setState(() => _inputError = null),
                      onSubmitted: (_) => _add(),
                      style: TextStyle(
                        color: context.chessColors.foreground,
                        fontSize: 13,
                      ),
                      decoration: InputDecoration(
                        isCollapsed: true,
                        border: InputBorder.none,
                        hintText: widget.source.accountLabel,
                        hintStyle: TextStyle(
                          color: context.chessColors.muted,
                          fontSize: 13,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(width: 8),
        DesktopDialogButton(
          label: 'Search',
          icon: Icons.search_rounded,
          onPress: canAdd ? _add : null,
        ),
      ],
    );
  }

  Widget _buildStaged() {
    if (_staged.isEmpty) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(vertical: 22, horizontal: 16),
        decoration: BoxDecoration(
          color: context.chessColors.background.withValues(alpha: 0.4),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: context.chessColors.divider.withValues(alpha: 0.6),
          ),
        ),
        child: Column(
          children: [
            Icon(
              Icons.person_add_alt_1_outlined,
              size: 22,
              color: context.chessColors.muted,
            ),
            SizedBox(height: 8),
            Text(
              'No usernames yet',
              style: TextStyle(
                color: context.chessColors.secondary,
                fontSize: 13,
                fontWeight: FontWeight.w700,
              ),
            ),
            SizedBox(height: 3),
            Text(
              'Type a username and press Enter to add it. '
              'Repeat for as many as you like.',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: context.chessColors.muted,
                fontSize: 11.5,
                height: 1.3,
              ),
            ),
          ],
        ),
      );
    }
    return ConstrainedBox(
      constraints: const BoxConstraints(maxHeight: 264),
      child: DesktopScrollHost(
        child: ListView.separated(
          shrinkWrap: true,
          padding: EdgeInsets.zero,
          itemCount: _staged.length,
          separatorBuilder: (_, __) => const SizedBox(height: 8),
          itemBuilder: (context, index) {
            final staged = _staged[index];
            return _StagedUsernameRow(
              key: ValueKey(staged.key),
              staged: staged,
              onRemove: () => _remove(staged),
              onRetry: () => _retry(staged),
            );
          },
        ),
      ),
    );
  }
}

class _StagedUsernameRow extends StatelessWidget {
  const _StagedUsernameRow({
    super.key,
    required this.staged,
    required this.onRemove,
    required this.onRetry,
  });

  final _StagedUsername staged;
  final VoidCallback onRemove;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final account = staged.account;
    final ok = staged.status == _UsernameStageStatus.ok;
    final error = staged.status == _UsernameStageStatus.error;
    final borderColor =
        ok
            ? context.chessColors.accent.withValues(alpha: 0.30)
            : error
            ? context.chessColors.error.withValues(alpha: 0.34)
            : context.chessColors.divider;
    final title = ok && account != null ? account.username : staged.input;
    final secondary =
        error
            ? (staged.error ?? 'Could not verify this username.')
            : ok
            ? 'Verified'
            : 'Verifying…';

    final row = Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: context.chessColors.panel.withValues(alpha: 0.75),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: borderColor),
      ),
      child: Row(
        children: [
          _StageStatusDot(status: staged.status),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: context.chessColors.foreground,
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 2),
                if (ok && account != null)
                  _AccountSummaryLine(account: account)
                else
                  Text(
                    secondary,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color:
                          error
                              ? context.chessColors.error
                              : context.chessColors.muted,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w500,
                      height: 1.2,
                    ),
                  ),
              ],
            ),
          ),
          if (error) ...[
            const SizedBox(width: 6),
            DesktopDialogIconButton(
              icon: Icons.refresh_rounded,
              tooltip: 'Try again',
              onPress: onRetry,
            ),
          ],
          const SizedBox(width: 2),
          DesktopDialogIconButton(
            icon: Icons.close_rounded,
            tooltip: 'Remove',
            tone: DesktopDialogButtonTone.danger,
            onPress: onRemove,
          ),
        ],
      ),
    );

    if (MediaQuery.disableAnimationsOf(context)) return row;
    // Each pill slides + fades in once, when it is first staged. The tween end
    // is fixed at 1, so later rebuilds (status resolving) don't re-trigger it.
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0, end: 1),
      duration: const Duration(milliseconds: 190),
      curve: Curves.easeOutCubic,
      builder: (context, t, child) {
        return Opacity(
          opacity: t.clamp(0.0, 1.0),
          child: MotionTranslate(offset: Offset(0, (1 - t) * 8), child: child),
        );
      },
      child: row,
    );
  }
}

class _AccountSummaryLine extends StatelessWidget {
  const _AccountSummaryLine({required this.account});

  final PlayerWorkspaceAccount account;

  @override
  Widget build(BuildContext context) {
    final username = account.username.trim();
    final display = account.displayName?.trim();
    final title = account.title?.trim();
    final rating = _strongestAccountRating(account);
    final identity = <String>[
      if (title != null && title.isNotEmpty) title,
      if (display != null &&
          display.isNotEmpty &&
          display.toLowerCase() != username.toLowerCase())
        display,
    ].join(' · ');

    if (identity.isEmpty && rating == null) {
      return Text(
        'Verified',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          color: context.chessColors.muted,
          fontSize: 11.5,
          fontWeight: FontWeight.w500,
          height: 1.2,
        ),
      );
    }

    return Row(
      children: [
        if (identity.isNotEmpty)
          Flexible(
            child: Text(
              identity,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: context.chessColors.muted,
                fontSize: 11.5,
                fontWeight: FontWeight.w500,
                height: 1.2,
              ),
            ),
          ),
        if (identity.isNotEmpty && rating != null) const _FacetDot(),
        if (rating != null) _InlineRatingFact(rating: rating),
      ],
    );
  }
}

class _StageStatusDot extends StatelessWidget {
  const _StageStatusDot({required this.status});

  final _UsernameStageStatus status;

  @override
  Widget build(BuildContext context) {
    switch (status) {
      case _UsernameStageStatus.validating:
        return SizedBox(
          width: 16,
          height: 16,
          child: DesktopSpinner(
            strokeWidth: 2,
            color: context.chessColors.accent,
          ),
        );
      case _UsernameStageStatus.ok:
        return Icon(
          Icons.check_circle_rounded,
          size: 17,
          color: context.chessColors.accent,
        );
      case _UsernameStageStatus.error:
        return Icon(
          Icons.error_outline_rounded,
          size: 17,
          color: context.chessColors.error,
        );
    }
  }
}

/// Strips Dart's exception-type prefixes so the raw thrown message (e.g.
/// `Lichess user "x" was not found.`) reads cleanly inside a pill.
String _stageErrorText(Object error) {
  final text = error.toString();
  for (final prefix in const <String>[
    'Bad state: ',
    'Invalid argument(s): ',
    'Invalid argument: ',
    'Exception: ',
  ]) {
    if (text.startsWith(prefix)) return text.substring(prefix.length);
  }
  return text;
}

String? _normalizedDialogFideId(String? fideId) {
  final clean = fideId?.trim();
  if (clean == null || clean.isEmpty || clean == '?') return null;
  return clean;
}

/// Result of the add-player dialog: which player was created, and whether the
/// user asked to jump straight into connecting online usernames afterwards.
class _AddPlayerResult {
  const _AddPlayerResult({
    required this.playerId,
    required this.connectUsernames,
  });

  final String playerId;
  final bool connectUsernames;
}

/// Adding a preparation target (and searching the index to pick one) is
/// Premium. Retained roster browsing, rename, remove and export are not.
const DesktopAccessContext _prepareCreateAccess = DesktopAccessContext(
  feature: DesktopFeature.prepare,
  action: DesktopAction.create,
  origin: DesktopDiscoveryOrigin.localFile,
);

/// Connecting a source to an existing target is Premium.
const DesktopAccessContext _prepareSourceAccess = DesktopAccessContext(
  feature: DesktopFeature.prepare,
  action: DesktopAction.acquireSource,
  origin: DesktopDiscoveryOrigin.localFile,
);

/// The sources a player's own prep profile starts from, in the order the
/// phone app's My Prep offers them.
const List<PlayerWorkspaceSource> kOwnPrepSources = [
  PlayerWorkspaceSource.lichess,
  PlayerWorkspaceSource.chessever,
  PlayerWorkspaceSource.chesscom,
];

/// The user's own prep profile, set up the way the phone app's My Prep does
/// it: pick where you play, attach your username(s), and the profile is
/// created from them and named after the first one. Nothing is created until
/// an account is attached, so cancelling leaves no empty player behind.
/// [source] skips the source choice when the caller already knows it.
Future<void> showAttachOwnUsernamesFlow(
  BuildContext context,
  WidgetRef ref, {
  required void Function(String playerId) onCreated,
  PlayerWorkspaceSource? source,
}) async {
  if (!admitDesktopAction(
    ProviderScope.containerOf(context, listen: false),
    _prepareCreateAccess,
    surface: 'prepare_own_profile',
  )) {
    return;
  }
  final picked =
      source ??
      await showFDialog<PlayerWorkspaceSource>(
        context: context,
        builder:
            (context, _, animation) => _AddAccountChoiceDialog(
              animation: animation,
              title: 'Attach your username',
              body: 'Where do you play? You can attach more accounts later.',
              sources: kOwnPrepSources,
            ),
      );
  if (picked == null || !context.mounted) return;
  final notifier = ref.read(playerWorkspaceProvider.notifier);
  if (picked == PlayerWorkspaceSource.chessever) {
    final result = await showFDialog<_AddPlayerResult>(
      context: context,
      builder:
          (context, _, animation) => _AddPlayerDialog(
            title: 'Find yourself on ChessEver',
            animation: animation,
            offerConnect: true,
            searchAccess: _prepareCreateAccess,
            onSearch: notifier.searchChessEverPlayers,
            onAddChessEver:
                (player) =>
                    notifier.addChessEverPlayer(player, ownProfile: true),
          ),
    );
    if (result != null) onCreated(result.playerId);
    return;
  }
  if (picked != PlayerWorkspaceSource.lichess &&
      picked != PlayerWorkspaceSource.chesscom) {
    return;
  }
  final repository = ref.read(playerWorkspaceRepositoryProvider);
  await showFDialog<void>(
    context: context,
    builder:
        (context, _, animation) => _ConnectAccountsDialog(
          source: picked,
          animation: animation,
          existingUsernames: const [],
          onValidate:
              (username) =>
                  picked == PlayerWorkspaceSource.lichess
                      ? repository.fetchLichessAccount(username)
                      : repository.fetchChessComAccount(username),
          onConnect: (accounts) async {
            if (accounts.isEmpty) return;
            final first = accounts.first;
            final name = first.displayName?.trim();
            final playerId = await notifier.addOwnProfileWithAccounts(
              name == null || name.isEmpty ? first.username : name,
              accounts,
            );
            onCreated(playerId);
          },
        ),
  );
}

/// A source's brand mark (Lichess, Chess.com, ChessEver) at [size], bare.
class PlayerSourceMark extends StatelessWidget {
  const PlayerSourceMark({super.key, required this.source, this.size = 32});

  final PlayerWorkspaceSource source;
  final double size;

  // Sits on the dark shell, where the stock black Lichess knight vanishes.
  @override
  Widget build(BuildContext context) => _SourceBrandMark(
    source: source,
    size: size,
    color:
        source == PlayerWorkspaceSource.lichess
            ? context.chessColors.foreground
            : null,
  );
}

Future<void> _showAddPlayerDialog(
  BuildContext context,
  WidgetRef ref, {
  required void Function(String playerId) onOpenPlayer,
  String title = 'Add player',
}) async {
  // The click is the explicit action: a free user gets the paywall here and
  // no dialog, so no search can run and no control pretends to be live.
  if (!admitDesktopAction(
    ProviderScope.containerOf(context, listen: false),
    _prepareCreateAccess,
    surface: 'prepare_add_player',
  )) {
    return;
  }
  final result = await showFDialog<_AddPlayerResult>(
    context: context,
    builder:
        (context, _, animation) => _AddPlayerDialog(
          title: title,
          animation: animation,
          offerConnect: true,
          searchAccess: _prepareCreateAccess,
          onSearch:
              (query) => ref
                  .read(playerWorkspaceProvider.notifier)
                  .searchChessEverPlayers(query),
          onAddManual:
              (name) => ref
                  .read(playerWorkspaceProvider.notifier)
                  .addManualPlayer(name),
          onAddChessEver:
              (player) => ref
                  .read(playerWorkspaceProvider.notifier)
                  .addChessEverPlayer(player),
        ),
  );
  if (result == null || !context.mounted) return;
  await _openAddedPlayer(context, ref, result, onOpenPlayer);
}

Future<void> _openAddedPlayer(
  BuildContext context,
  WidgetRef ref,
  _AddPlayerResult result,
  ValueChanged<String> onOpenPlayer, {
  int Function()? navigationGeneration,
}) async {
  onOpenPlayer(result.playerId);
  if (!result.connectUsernames || !context.mounted) return;
  final generation = navigationGeneration?.call();
  // Make sure the just-created player is the selected one before the connect
  // dialog attaches usernames to it.
  await ref
      .read(playerWorkspaceProvider.notifier)
      .selectPlayer(result.playerId);
  if (!context.mounted ||
      generation != navigationGeneration?.call() ||
      ref.read(playerWorkspaceProvider).selectedPlayer?.id != result.playerId) {
    return;
  }
  await _showAddAccountChoiceDialog(context, ref);
}

Future<void> _showConnectChessEverDialog(BuildContext context, WidgetRef ref) {
  if (!admitDesktopAction(
    ProviderScope.containerOf(context, listen: false),
    _prepareSourceAccess,
    surface: 'prepare_connect_chessever',
  )) {
    return Future<void>.value();
  }
  final lockedFideId = _normalizedDialogFideId(
    ref.read(playerWorkspaceProvider).selectedPlayer?.fideId,
  );
  return showFDialog<void>(
    context: context,
    builder:
        (context, _, animation) => _AddPlayerDialog(
          title: 'Connect ChessEver',
          animation: animation,
          lockedFideId: lockedFideId,
          searchAccess: _prepareSourceAccess,
          onSearch:
              (query) => ref
                  .read(playerWorkspaceProvider.notifier)
                  .searchChessEverPlayers(query),
          onAddChessEver: (player) async {
            await ref
                .read(playerWorkspaceProvider.notifier)
                .connectChessEverPlayer(player);
            return null;
          },
        ),
  );
}

class _AddPlayerDialog extends ConsumerStatefulWidget {
  const _AddPlayerDialog({
    required this.title,
    required this.animation,
    required this.onSearch,
    required this.onAddChessEver,
    required this.searchAccess,
    this.onAddManual,
    this.lockedFideId,
    this.offerConnect = false,
  });

  /// The request searching (and adding from) this dialog makes. Checked
  /// before every query; a denial renders a locked state, never "no match".
  final DesktopAccessContext searchAccess;

  final String title;
  final Animation<double> animation;
  final Future<List<GamebasePlayer>> Function(String query) onSearch;

  /// Returns the new player's id when adding, or null when this dialog is being
  /// reused to connect a ChessEver source to an already-open player.
  final Future<String?> Function(GamebasePlayer player) onAddChessEver;
  final Future<String?> Function(String name)? onAddManual;

  /// When true, a successful add offers "Add & connect", which closes with a
  /// request to open the connect-usernames flow for the new player.
  final bool offerConnect;

  /// When present, this dialog is connecting ChessEver to an existing
  /// FIDE-backed workspace and must not offer other ChessEver players.
  final String? lockedFideId;

  @override
  ConsumerState<_AddPlayerDialog> createState() => _AddPlayerDialogState();
}

class _AddPlayerDialogState extends ConsumerState<_AddPlayerDialog> {
  late final TextEditingController _controller;
  Timer? _debounce;
  Future<List<GamebasePlayer>>? _results;
  bool _working = false;
  String? _error;

  /// Set when membership no longer covers this dialog's search or add. The
  /// results area then shows the locked surface; its button is the only way
  /// the paywall opens from here.
  DesktopAccessDecision? _locked;

  DesktopAccessDecision _searchDecision() => readDesktopAccess(
    ProviderScope.containerOf(context, listen: false).read,
    widget.searchAccess,
  );

  /// Whether a query may run now. Updates [_locked] either way.
  bool _searchAdmitted() {
    final decision = _searchDecision();
    final locked = decision.isAllowed ? null : decision;
    if (locked != _locked) setState(() => _locked = locked);
    return locked == null;
  }

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _controller.dispose();
    super.dispose();
  }

  void _onQueryChanged(String value) {
    _debounce?.cancel();
    final query = value.trim();
    if (query.length < 2) {
      setState(() => _results = null);
      return;
    }
    if (!_searchAdmitted()) {
      setState(() => _results = null);
      return;
    }
    _debounce = Timer(const Duration(milliseconds: 240), () {
      if (!mounted) return;
      if (!_searchAdmitted()) {
        setState(() => _results = null);
        return;
      }
      setState(() {
        _results = _searchChessEver(query);
        _error = null;
      });
    });
  }

  Future<List<GamebasePlayer>> _searchChessEver(String query) async {
    final List<GamebasePlayer> players;
    try {
      players = await widget.onSearch(query);
    } on DesktopPremiumRequiredException {
      // Hand the denial to [_locked] so this lock also follows membership.
      if (mounted) _searchAdmitted();
      rethrow;
    }
    final lockedFideId = _lockedFideId;
    if (lockedFideId == null) return players;
    return players
        .where(
          (player) => _normalizedDialogFideId(player.fideId) == lockedFideId,
        )
        .toList(growable: false);
  }

  Future<void> _addManual({required bool connect}) async {
    final addManual = widget.onAddManual;
    if (addManual == null) return;
    final name = _controller.text.trim();
    if (name.isEmpty || _working) return;
    setState(() => _working = true);
    try {
      final id = await addManual(name);
      if (!mounted) return;
      Navigator.of(context).pop(
        id == null
            ? null
            : _AddPlayerResult(
              playerId: id,
              connectUsernames: connect && widget.offerConnect,
            ),
      );
    } catch (error) {
      if (!mounted) return;
      if (error is DesktopPremiumRequiredException) {
        // The guard already presented the paywall. No error text on top of
        // it; the results area shows the locked state instead.
        setState(() {
          _working = false;
          _results = null;
        });
        _searchAdmitted();
        return;
      }
      setState(() {
        _working = false;
        _error = _stageErrorText(error);
      });
    }
  }

  Future<void> _addChessEver(GamebasePlayer player) async {
    if (_working) return;
    setState(() => _working = true);
    try {
      final id = await widget.onAddChessEver(player);
      if (!mounted) return;
      Navigator.of(context).pop(
        widget.offerConnect && id != null
            ? _AddPlayerResult(playerId: id, connectUsernames: false)
            : null,
      );
    } catch (error) {
      if (!mounted) return;
      if (error is DesktopPremiumRequiredException) {
        setState(() {
          _working = false;
          _results = null;
        });
        _searchAdmitted();
        return;
      }
      setState(() {
        _working = false;
        _error = _stageErrorText(error);
      });
    }
  }

  String? get _lockedFideId => _normalizedDialogFideId(widget.lockedFideId);

  @override
  Widget build(BuildContext context) {
    // The lock follows live membership: a successful Retry, a verified
    // purchase or a lapse updates it in place, and an unlock re-runs the
    // query that was typed, instead of waiting for the user to edit it.
    ref.listen<DesktopAccessDecision>(
      desktopAccessDecisionProvider(widget.searchAccess),
      (_, __) {
        if (_locked == null) return;
        if (_searchAdmitted()) _onQueryChanged(_controller.text);
      },
    );
    final lockedFideId = _lockedFideId;
    return FDialog.raw(
      style: (style) => _prepDialogStyle(context, style),
      animation: widget.animation,
      constraints: const BoxConstraints(maxWidth: 620, maxHeight: 640),
      builder: (context, _) {
        return _PrepDialogBody(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(
                    Icons.person_add_alt_1_outlined,
                    color: context.chessColors.accent,
                    size: 22,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      widget.title,
                      style: TextStyle(
                        color: context.chessColors.foreground,
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              DesktopSearchField(
                controller: _controller,
                autofocus: true,
                hintText:
                    lockedFideId == null
                        ? isCompactWebLayout(context)
                            ? 'Search or enter a name'
                            : 'Search ChessEver player or type a name'
                        : 'Search ChessEver FIDE $lockedFideId',
                onChanged: _onQueryChanged,
              ),
              if (lockedFideId != null) ...[
                const SizedBox(height: 8),
                Text(
                  'Locked to FIDE $lockedFideId. Only this ChessEver player can be connected here.',
                  style: TextStyle(
                    color: context.chessColors.secondary,
                    fontSize: 11,
                    height: 1.3,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
              if (_error != null) ...[
                const SizedBox(height: 10),
                Text(
                  _error!,
                  style: TextStyle(
                    color: context.chessColors.error,
                    fontSize: 12,
                  ),
                ),
              ],
              const SizedBox(height: 12),
              SizedBox(
                height:
                    isCompactWebLayout(context)
                        ? (MediaQuery.sizeOf(context).height * 0.31).clamp(
                          144.0,
                          240.0,
                        )
                        : 330,
                child:
                    _locked != null
                        ? DesktopAccessLockedSurface(
                          decision: _locked!,
                          accessContext: widget.searchAccess,
                          surface: 'prepare_player_search',
                        )
                        : _results == null
                        ? _InlineEmpty(
                          icon: Icons.search_outlined,
                          title: 'Search ChessEver',
                          subtitle:
                              lockedFideId == null
                                  ? 'Use the global player index first, or add a manual prep target.'
                                  : 'This workspace only accepts ChessEver result with FIDE $lockedFideId.',
                        )
                        : FutureBuilder<List<GamebasePlayer>>(
                          future: _results,
                          builder: (context, snapshot) {
                            if (snapshot.connectionState !=
                                ConnectionState.done) {
                              return Center(
                                child: DesktopSpinner(
                                  color: context.chessColors.accent,
                                ),
                              );
                            }
                            if (snapshot.error
                                is DesktopPremiumRequiredException) {
                              return DesktopAccessLockedSurface(
                                decision: _searchDecision(),
                                accessContext: widget.searchAccess,
                                surface: 'prepare_player_search',
                              );
                            }
                            final players =
                                snapshot.data ?? const <GamebasePlayer>[];
                            if (players.isEmpty) {
                              return _InlineEmpty(
                                icon: Icons.person_off_outlined,
                                title: 'No ChessEver match',
                                subtitle:
                                    lockedFideId == null
                                        ? 'Add this name manually and connect online accounts next.'
                                        : 'No result matched the locked FIDE $lockedFideId.',
                              );
                            }
                            return DesktopScrollHost(
                              child: ListView.builder(
                                itemCount: players.length,
                                itemBuilder: (context, index) {
                                  final player = players[index];
                                  return _ChessEverPlayerMatch(
                                    player: player,
                                    onTap:
                                        () => unawaited(_addChessEver(player)),
                                  );
                                },
                              ),
                            );
                          },
                        ),
              ),
              const SizedBox(height: 16),
              Wrap(
                alignment: WrapAlignment.end,
                spacing: 8,
                runSpacing: 8,
                children: [
                  DesktopDialogButton(
                    label: 'Cancel',
                    icon: Icons.close_rounded,
                    onPress:
                        _working ? null : () => Navigator.of(context).pop(),
                  ),
                  if (widget.onAddManual != null) ...[
                    DesktopDialogButton(
                      label:
                          widget.offerConnect
                              ? 'Create manual player'
                              : 'Add manually',
                      icon: Icons.person_add_alt_1_outlined,
                      tone:
                          widget.offerConnect
                              ? DesktopDialogButtonTone.secondary
                              : DesktopDialogButtonTone.primary,
                      onPress:
                          !_working &&
                                  _locked == null &&
                                  _controller.text.trim().isNotEmpty
                              ? () => unawaited(_addManual(connect: false))
                              : null,
                    ),
                    if (widget.offerConnect) ...[
                      DesktopToolbarPillButton(
                        label: 'Add & connect',
                        icon: Icons.add_link_outlined,
                        tone: DesktopToolbarPillTone.primary,
                        tooltip:
                            'Add this player, then connect lichess.org / '
                            'chess.com usernames',
                        onPress:
                            !_working &&
                                    _locked == null &&
                                    _controller.text.trim().isNotEmpty
                                ? () => unawaited(_addManual(connect: true))
                                : null,
                      ),
                    ],
                  ],
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}

/// A ChessEver match in the Players list, on the same grid as a saved player.
class _ChessEverPlayerMatch extends StatelessWidget {
  const _ChessEverPlayerMatch({required this.player, this.action, this.onTap});

  final GamebasePlayer player;
  final Widget? action;

  /// Picks the player when the row has no button of its own.
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final title = player.title?.trim() ?? '';
    final country = player.fed.trim();
    final fide = player.fideId.trim();
    final rating = player.highestRating;
    final row = Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: context.chessColors.divider)),
      ),
      child: Row(
        children: [
          _FidePhotoAvatar(
            fideId: int.tryParse(fide),
            initials: _initials(player.displayName),
            size: 42,
            borderRadius: 21,
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    if (title.isNotEmpty) ...[
                      DesktopPlayerTitleChip(title: title, compact: true),
                      const SizedBox(width: 7),
                    ],
                    Flexible(
                      child: Text(
                        player.displayName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: context.chessColors.foreground,
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                _IdentityFacets(
                  country: country,
                  rating: rating == null ? null : '$rating',
                  fideId: fide,
                ),
              ],
            ),
          ),
          if (action case final action?) ...[const SizedBox(width: 12), action],
        ],
      ),
    );
    if (onTap == null) return row;
    return DesktopTappable(
      onPress: onTap,
      semanticsLabel: 'Add ${player.titleAndName}',
      hoverColor: context.chessColors.hover,
      child: row,
    );
  }
}

PlayerWorkspaceOperation? _operationForAccount(
  Map<String, PlayerWorkspaceOperation> operations,
  PlayerWorkspaceAccount account,
) {
  return operations[playerWorkspaceAccountOperationKey(account)];
}

PlayerWorkspaceOperation? _operationForSource(
  Map<String, PlayerWorkspaceOperation> operations,
  PlayerWorkspaceSource source,
) {
  return operations[playerWorkspaceSourceOperationKey(source)];
}

String _formatInt(int value) {
  final text = value.toString();
  final buffer = StringBuffer();
  for (var i = 0; i < text.length; i++) {
    final remaining = text.length - i;
    buffer.write(text[i]);
    if (remaining > 1 && remaining % 3 == 1) buffer.write(',');
  }
  return buffer.toString();
}

String _formatPercent(double? value) {
  if (value == null) return '—';
  return '${(value * 100).round()}%';
}

bool _isPreparingExternalHistory(PlayerWorkspaceOperation operation) {
  if ((operation.source != PlayerWorkspaceSource.lichess &&
          operation.source != PlayerWorkspaceSource.chesscom) ||
      operation.progress != null) {
    return false;
  }
  final message = operation.message.toLowerCase();
  return message.contains('preparing the complete game history on chessever') ||
      message.contains('preparing selected games');
}

@visibleForTesting
String playerWorkspaceOperationStatus(PlayerWorkspaceOperation operation) {
  if (_isPreparingExternalHistory(operation)) return 'Preparing online';
  final percent = operation.percent;
  return percent == null ? 'Working' : '$percent%';
}

@visibleForTesting
String playerWorkspaceLichessDownloadNotice(
  PlayerWorkspaceAccount account,
  PlayerWorkspaceOperation operation,
) {
  if (account.downloadPreferences.isFiltered) {
    return 'Only games matching your download options are being prepared. '
        'Larger selections can take a while; future syncs are faster.';
  }
  if (_isPreparingExternalHistory(operation)) {
    final available = account.effectiveAvailableGameCount;
    final readyCopy =
        available > 0
            ? 'all ${_formatInt(available)} games are ready'
            : 'the full history is ready';
    return 'ChessEver is preparing your Lichess history on its servers. The '
        'imported count stays at 0 until $readyCopy. Large accounts can take '
        '20 minutes or longer; future syncs are faster.';
  }
  return 'Lichess limits full-history downloads, so large accounts may take '
      'several minutes. Future syncs will be faster.';
}

@visibleForTesting
String playerWorkspaceAccountGamesLabel(PlayerWorkspaceAccount account) {
  if (account.appliedDownloadPreferences.isFiltered) {
    return '${_formatInt(account.gameCount)} downloaded games';
  }
  if (account.source == PlayerWorkspaceSource.chessever &&
      account.hasDownloadedGames) {
    final imported = _formatInt(account.gameCount);
    return '$imported/$imported games';
  }
  final available = account.effectiveAvailableGameCount;
  if (available > account.gameCount) {
    return '${_formatInt(account.gameCount)} / ${_formatInt(available)} games';
  }
  if (account.gameCount > 0) return '${_formatInt(account.gameCount)} games';
  if (available > 0) return '${_formatInt(available)} available';
  return '0 games';
}

@visibleForTesting
bool playerWorkspaceShowsIdleDownloadProgress(PlayerWorkspaceAccount account) {
  if (account.downloadPreferences.isFiltered ||
      account.appliedDownloadPreferences.isFiltered) {
    return false;
  }
  if (account.source == PlayerWorkspaceSource.chessever &&
      account.hasDownloadedGames) {
    return false;
  }
  return account.downloadProgress != null && account.remainingGameCount > 0;
}

String? _sourceGameCountLine(PlayerWorkspaceAccount account) {
  if (account.appliedDownloadPreferences.isFiltered) {
    return '${playerWorkspaceAccountGamesLabel(account)} · ${_formatDate(account.lastSyncAtMs)}';
  }
  final available = account.effectiveAvailableGameCount;
  if (available <= 0) return null;
  final label = playerWorkspaceAccountGamesLabel(account);
  if (account.hasDownloadedGames) {
    return '$label · ${_formatDate(account.lastSyncAtMs)}';
  }
  return '$label · not downloaded';
}

String _formatDate(int? ms) {
  if (ms == null || ms <= 0) return 'Never';
  final date = DateTime.fromMillisecondsSinceEpoch(ms);
  return '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
}

String _initials(String name) {
  final parts = name
      .replaceAll(',', ' ')
      .split(RegExp(r'\s+'))
      .map((part) => part.trim())
      .where((part) => part.isNotEmpty)
      .toList(growable: false);
  if (parts.isEmpty) return '?';
  if (parts.length == 1) {
    return parts.single.characters.take(2).toString().toUpperCase();
  }
  return '${parts.first.characters.first}${parts.last.characters.first}'
      .toUpperCase();
}
