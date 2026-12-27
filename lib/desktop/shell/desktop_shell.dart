import 'package:chessever/desktop/services/player_games_location.dart';
import 'package:chessever/desktop/panes/friend_rewards.dart';
import 'package:chessever/web/web_analytics.dart';
import 'package:chessever/desktop/events/web_event_filters.dart';
import 'package:chessever/screens/group_event/widget/filter_popup/filter_popup_provider.dart';
import 'package:chessever/desktop/state/raw_pgn_mode_sync.dart';
import 'package:chessever/desktop/state/toby_enabled.dart'
    show tobyForegroundSyncProvider;
import 'package:chessever/desktop/state/desktop_smart_games.dart';
import 'package:chessever/desktop/state/desktop_account_identity.dart';
import 'package:chessever/providers/favorite_events_provider.dart';
import 'package:chessever/providers/favorite_players_provider.dart';
import 'package:chessever/screens/favorites/favorite_players_provider.dart';
import 'package:chessever/screens/favorites/player_games/provider/favorites_combined_games_provider.dart';
import 'package:chessever/screens/library/providers/library_folders_provider.dart';
import 'package:chessever/desktop/services/mac_app_store.dart';
import 'package:chessever/desktop/services/auth/desktop_guest_upgrade.dart';
import 'package:chessever/desktop/repertoire/repertoire_sync.dart'
    show repertoireSyncProvider;
import 'package:chessever/desktop/services/desktop_web_navigation.dart'
    show desktopAttachmentDeliveryProvider, openDesktopWebLocation;
import 'package:chessever/desktop/state/prep_profiles_cloud.dart';
import 'package:chessever/desktop/services/import_jobs/import_job_model.dart';
import 'package:chessever/desktop/services/import_jobs/import_progress_copy.dart';
import 'package:chessever/desktop/shell/desktop_activity_row.dart';
import 'package:chessever/desktop/services/desktop_shutdown_coordinator.dart';
import 'package:chessever/desktop/services/import_jobs/import_dock.dart';
import 'package:chessever/desktop/state/import_jobs.dart';
import 'package:chessever/desktop/panes/inbox_pane.dart';

import 'dart:async';

import 'package:chessever/desktop/events/desktop_events.dart';
import 'package:chessever/desktop/events/desktop_events_panes.dart';
import 'package:chessever/desktop/auth/desktop_guest_upgrade_dialog.dart';
import 'package:chessever/desktop/auth/visitor_gate.dart';
import 'package:chessever/desktop/state/library_destination.dart';
import 'package:chessever/desktop/widgets/library/my_likes/my_likes_view.dart'
    show kMyLikesDestinationId;
import 'package:chessever/desktop/auth/web_pgn_access.dart';
import 'package:chessever/desktop/auth/web_visitor.dart';

import 'package:chessever/desktop/services/billing/store_collection_purchase.dart';
import 'package:chessever/desktop/services/desktop_global_search_intent.dart';
import 'package:chessever/desktop/auth/desktop_explorer_access.dart';
import 'package:chessever/desktop/shell/browser_safe_shortcuts.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/panes/board_editor_pane.dart';
import 'package:chessever/desktop/panes/board_pane.dart';
import 'package:chessever/desktop/panes/desktop_likes_pane.dart';
import 'package:chessever/desktop/panes/desktop_news_pane.dart';
import 'package:chessever/desktop/panes/desktop_head_to_head_pane.dart';
import 'package:chessever/desktop/panes/desktop_reports_pane.dart';
import 'package:chessever/desktop/panes/repertoire_pane.dart';
import 'package:chessever/desktop/panes/desktop_site_page_pane.dart';
import 'package:chessever/desktop/site_pages/content/directories.dart';
import 'package:chessever/desktop/site_pages/site_page_view.dart';
import 'package:chessever/desktop/site_pages/site_page_model.dart';
import 'package:chessever/desktop/panes/desktop_whats_new_home_pane.dart';

import 'package:chessever/desktop/panes/opening_explorer_pane.dart';
import 'package:chessever/desktop/panes/countrymen_pane.dart';
import 'package:chessever/desktop/panes/favorites_pane.dart';
import 'package:chessever/desktop/setup/account_visitor_pages.dart';
import 'package:chessever/desktop/setup/favorites_visitor_page.dart';
import 'package:chessever/desktop/setup/library_visitor_page.dart';
import 'package:chessever/desktop/setup/repertoire_visitor_page.dart';
import 'package:chessever/desktop/panes/board_settings_pane.dart';
import 'package:chessever/desktop/panes/collections_pane.dart';
import 'package:chessever/desktop/panes/library_pane.dart';
import 'package:chessever/desktop/widgets/collections/collection_actions.dart';
import 'package:chessever/desktop/panes/player_profile_pane.dart';
import 'package:chessever/desktop/panes/player_score_card_pane.dart';
import 'package:chessever/desktop/panes/player_workspace_pane.dart';
import 'package:chessever/desktop/panes/play_pane.dart';
import 'package:chessever/desktop/panes/play_profile_pane.dart';
import 'package:chessever/desktop/panes/players_pane.dart';
import 'package:chessever/desktop/panes/settings_pane.dart';
import 'package:chessever/desktop/panes/desktop_smart_event_pane.dart';
import 'package:chessever/desktop/panes/team_score_card_pane.dart';
import 'package:chessever/desktop/panes/tournament_detail_pane.dart';
import 'package:chessever/desktop/panes/tournaments_pane.dart';
import 'package:chessever/desktop/services/board_unsaved_analysis_guard.dart';
import 'package:chessever/desktop/widgets/desktop_dialog.dart';
import 'package:chessever/desktop/widgets/desktop_dialog_button.dart';
import 'package:chessever/desktop/widgets/desktop_feedback_dialog.dart';
import 'package:chessever/desktop/services/local_chess_drop_zone.dart';
import 'package:chessever/desktop/services/local_chess_file_scanner.dart'
    show localChessDatabaseDisplayNameForPaths;
import 'package:chessever/desktop/widgets/paywall/desktop_billing_issue_dialog.dart';
import 'package:chessever/desktop/services/library_pgn_import_picker.dart';
import 'package:chessever/desktop/services/pgn_file_picker.dart';
import 'package:chessever/desktop/services/play/play_cloud_sync.dart';
import 'package:chessever/desktop/services/play/play_tournament_history_repository.dart';
import 'package:chessever/desktop/shell/command_palette.dart';
import 'package:chessever/desktop/shell/compact_web_chrome.dart';
import 'package:chessever/desktop/shell/compact_web_layout.dart';
import 'package:chessever/desktop/shell/phone_web_home.dart';
import 'package:chessever/desktop/shell/desktop_main_routes.dart';
import 'package:chessever/desktop/shell/desktop_pane.dart';
import 'package:chessever/desktop/shell/desktop_pane_navigation.dart';
import 'package:chessever/desktop/shell/desktop_shell_intents.dart';
import 'package:chessever/desktop/shell/desktop_sidebar.dart';
import 'package:chessever/desktop/shell/desktop_sidebar_layout.dart';
import 'package:chessever/desktop/shell/desktop_tab_bar.dart';
import 'package:chessever/desktop/widgets/board_unsaved_analysis_dialog.dart';
import 'package:chessever/desktop/widgets/botvinnik/botvinnik_dock.dart';
import 'package:chessever/desktop/widgets/botvinnik/botvinnik_floating_button.dart';
import 'package:chessever/desktop/widgets/desktop_toast.dart';
import 'package:chessever/desktop/widgets/desktop_width_breakpoint.dart';
import 'package:chessever/desktop/widgets/editable_aware_shortcut_activator.dart';
import 'package:chessever/desktop/shell/board_split_workspace.dart';
import 'package:chessever/desktop/state/board_split_view.dart';
import 'package:chessever/desktop/widgets/pane_keyboard_scroll.dart';
import 'package:chessever/desktop/state/active_board_game.dart';
import 'package:chessever/desktop/state/library_import_buffer.dart';
import 'package:chessever/desktop/state/active_board_shortcuts.dart';
import 'package:chessever/desktop/state/active_database_workspace_paste.dart';
import 'package:chessever/desktop/state/active_player.dart';
import 'package:chessever/desktop/state/board_explorer_scope.dart';
import 'package:chessever/desktop/state/board_keyboard_shortcuts.dart';
import 'package:chessever/desktop/state/board_focus_mode.dart';
import 'package:chessever/desktop/state/board_pane_session.dart';
import 'package:chessever/desktop/state/current_user_profile.dart';
import 'package:chessever/desktop/state/user_move_nags.dart';
import 'package:chessever/desktop/state/active_tournament.dart';
import 'package:chessever/desktop/state/board_tab_fen.dart';
import 'package:chessever/desktop/state/board_tab_sound_mute.dart';
import 'package:chessever/desktop/state/botvinnik_dock.dart';
import 'package:chessever/desktop/state/web_arrival.dart';
import 'package:chessever/desktop/state/desktop_tabs.dart';
import 'package:chessever/desktop/state/tab_stream_sound.dart';
import 'package:chessever/desktop/state/local_chess_library.dart';
import 'package:chessever/desktop/state/player_workspace.dart';
import 'package:chessever/desktop/state/prepare_location.dart';
import 'package:chessever/desktop/state/play_session.dart';
import 'package:chessever/screens/chessboard/analysis/chess_game.dart';
import 'package:chessever/repository/sqlite/app_database.dart';

import 'package:chessever/screens/gamebase/providers/gamebase_providers.dart';
import 'package:chessever/screens/group_event/model/tour_event_card_model.dart';
import 'package:chessever/screens/standings/player_standing_model.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:chessever/utils/host_platform.dart';
import 'package:chessever/web/web_url_sync_lifecycle.dart';
import 'package:chessever/desktop/widgets/desktop_spinner.dart';
import 'package:chessever/desktop/widgets/desktop_linear_progress.dart';

const _sidebarExpandedPreferenceKey = 'desktop_sidebar_expanded_v1';
const _sidebarAutoCollapseBreakpoint = 1500.0;

/// Top-level desktop shell: persistent sidebar + top bar + Chrome-style tab
/// bar + content area for the foreground tab.
///
/// Tabs live in `desktopTabsProvider`. The sidebar is still useful as a
/// category rail — selecting an item navigates the foreground tab, while
/// Cmd/Ctrl-clicking an item opens it in a new tab. Number shortcuts
/// (`Cmd/Ctrl+1..8`) follow the sidebar from Home through Play.
/// `Cmd/Ctrl+Alt+9` jumps to the last open tab.
class DesktopShell extends HookConsumerWidget {
  const DesktopShell({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    useEffect(() {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (context.mounted) {
          ref.read(desktopAttachmentDeliveryProvider).ready();
        }
      });
      return null;
    }, const []);
    if (kIsWeb) {
      // Public tabs survive a session change. Drop account-owned content and
      // invalidate long-lived lists even when the next user signs in directly.
      ref.listen(desktopAccountIdentityProvider, (old, account) {
        if (old?.userId == account.userId &&
            old?.isPermanent == account.isPermanent) {
          return;
        }
        ref.invalidate(favoriteEventsProvider);
        ref.invalidate(favoritePlayersProviderNew);
        ref.invalidate(favoritePlayersNotifierProvider);
        ref.invalidate(favoritesCombinedGamesProvider);
        ref.invalidate(subscribedBooksProvider);
        ref.invalidate(libraryFoldersStreamProvider);
        if (old?.isPermanent != true) return;
        ref.invalidate(eventVideoOnlyProvider);
        ref.invalidate(forYouAppliedFilterProvider);
        ref.invalidate(currentPastAppliedFilterProvider);
        final boards = ref.read(boardTabGameArgsByTabIdProvider);
        final databases = ref.read(databaseWorkspaceArgsByTabIdProvider);
        final smartEvents = ref.read(desktopSmartEventTabStateByTabIdProvider);
        for (final tab in ref.read(desktopTabsProvider).tabs) {
          if (boards[tab.id]?.librarySaveOrigin?.kind ==
                  BoardTabLibrarySaveOriginKind.cloudSavedAnalysis ||
              databases[tab.id]?.source == DatabaseWorkspaceSource.folder ||
              smartEvents[tab.id]?.savedCriteriaKey != null ||
              tab.kind == TabKind.userProfile) {
            ref.read(desktopTabsProvider.notifier).close(tab.id);
          }
        }
      });
    }
    useEffect(() {
      if (kIsWeb && desktopCurrentUserIsPermanent()) {
        unawaited(retryPendingDesktopGuestMerge(ref));
      }
      return null;
    }, const []);
    // Prep profiles in step with the reader's phone (main window only).
    if (!ref.watch(webVisitorProvider)) {
      ref.watch(prepCloudSyncProvider);
      // Repertoire in step with the reader's other ChessEver apps (main window
      // only): saved openings, positions, star and view, per account.
      ref.watch(repertoireSyncProvider);
      // Played Play-mode events uploaded and merged per account.
      ref.watch(playTournamentCloudSyncProvider);
      // Play games, ratings, profile and rewards uploaded and merged per account.
      ref.watch(playCloudSyncProvider);
    }
    // Raw PGN mode in step with the account, as on the phone and the site.
    ref.watch(rawPgnModeSyncProvider);
    ref.watch(tobyForegroundSyncProvider);
    // Mac App Store edition only: a collection purchase the server has not
    // credited yet is claimed once per account, a few seconds after start.
    ref.watch(storeCollectionPurchaseRecoveryProvider);
    // Prep and My Games downloads outlive their pane (main window only):
    // the jobs resume after a quit and tell the reader when they end.
    ref.listen<ImportJobsState>(importJobsProvider, (_, next) {
      // Browser: tab title prefix and the close warning.
      ref.read(importNotificationsProvider).reflectJobs(next.open);
      // macOS Dock and Windows taskbar.
      reflectImportDockProgress(
        importDockFraction(next.open),
        running: next.open.any((job) => job.state == ImportJobState.running),
      );
    });
    useEffect(() {
      final container = ProviderScope.containerOf(context, listen: false);
      final notifications = ref.read(importNotificationsProvider);
      notifications.onOpen = (profileId) {
        final job = container.read(importJobsProvider).forProfile(profileId);
        if (job != null) openImportJobProfile(container, job);
      };
      final subscription = ref
          .read(importJobsProvider.notifier)
          .finished
          .listen((event) {
            if (!context.mounted) return;
            final job = event.job;
            // On the job's own profile the panel shows the moment instead.
            if (importJobIsOnScreen(container, job)) return;
            showDesktopToast(
              context,
              importToastText(job),
              error: job.state != ImportJobState.done,
              duration: const Duration(seconds: 8),
              actionLabel: importToastAction(job),
              onAction: () => openImportJobProfile(container, job),
            );
          });
      // Closing or quitting while games are being received or saved asks
      // first (contract 6.5).
      DesktopShutdownCoordinator.confirmQuitDuringDownload =
          () => showImportQuitConfirm(context);
      return () {
        subscription.cancel();
        notifications.onOpen = null;
        DesktopShutdownCoordinator.confirmQuitDuringDownload = null;
      };
    }, const []);
    // A game against a bot starts without the Botvinnik chat beside it,
    // however it was started (setup, rematch, tournament, Play from here).
    // The player can still open it during the game.
    ref.listen<Map<String, PlaySessionArgs>>(playSessionArgsByTabIdProvider, (
      previous,
      next,
    ) {
      if (botvinnikClosesForNewGame(previous, next)) {
        ref.read(botvinnikDockProvider.notifier).close();
      }
    });
    final tabsState = ref.watch(desktopTabsProvider);
    // Keep a way out on the account gate, local files and import preview.
    final libraryHeader = switch (tabsState.active?.kind) {
      TabKind.library =>
        !ref.watch(webVisitorProvider) &&
            ref.watch(libraryImportBufferProvider) == null,
      TabKind.databaseWorkspace => switch (ref.watch(
        databaseWorkspaceArgsByTabIdProvider.select(
          (args) => args[tabsState.activeId]?.source,
        ),
      )) {
        DatabaseWorkspaceSource.folder => !ref.watch(webVisitorProvider),
        DatabaseWorkspaceSource.twic => true,
        _ => false,
      },
      _ => false,
    };
    final paneHasPhoneHeader =
        (phonePaneHasFloatingSearch(tabsState.active?.kind) ||
            libraryHeader ||
            (tabsState.active?.kind == TabKind.repertoire &&
                !ref.watch(webVisitorProvider)) ||
            tabsState.active?.kind == TabKind.players ||
            tabsState.active?.kind == TabKind.likes ||
            tabsState.active?.kind == TabKind.reports ||
            tabsState.active?.kind == TabKind.collections ||
            tabsState.active?.kind == TabKind.collectionWorkspace ||
            tabsState.active?.kind == TabKind.events ||
            tabsState.active?.kind == TabKind.tournamentDetail ||
            tabsState.active?.kind == TabKind.eventDetail ||
            tabsState.active?.kind == TabKind.playerScoreCard ||
            tabsState.active?.kind == TabKind.board) &&
        !ref.watch(botvinnikDockVisibleProvider);
    final tabsNotifier = ref.read(desktopTabsProvider.notifier);
    // Only whether the active tab holds a game matters here. Watching the
    // whole map rebuilt the shell on every live move of an open game.
    final activeTabHasBoardArgs = ref.watch(
      boardTabGameArgsByTabIdProvider.select(
        (argsByTabId) => argsByTabId.containsKey(tabsState.activeId),
      ),
    );
    final derivedSidebarPane = sidebarPaneForTab(
      tabsState.active,
      hasBoardArgs: activeTabHasBoardArgs,
    );
    final activeSidebarPane =
        !tabsState.isHomeVisible &&
                derivedSidebarPane == DesktopPane.tournaments
            ? null
            : derivedSidebarPane;
    final shellDropZoneEnabled =
        activeSidebarPane != DesktopPane.library &&
        activeSidebarPane != DesktopPane.boardEditor;
    final isLocalPgnLoading = ref.watch(
      localChessLibraryProvider.select((state) => state.isScanning),
    );
    final boardShortcutsActive = tabsState.active?.kind == TabKind.board;
    final boardFocusMode = ref.watch(boardFocusModeProvider);
    final boardFocusActive = boardShortcutsActive && boardFocusMode;
    final activeBoardShortcutDispatcher =
        boardShortcutsActive
            ? ref.watch(activeBoardShortcutDispatcherProvider)
            : null;
    final foregroundBoardShortcutDispatcher =
        activeBoardShortcutDispatcher?.tabId == tabsState.activeId
            ? activeBoardShortcutDispatcher
            : null;
    final activeDatabaseWorkspacePasteDispatcher = ref.watch(
      activeDatabaseWorkspacePasteDispatcherProvider,
    );
    final boardShortcutMap =
        boardShortcutsActive
            ? (ref.watch(keyboardShortcutsProvider).valueOrNull ??
                BoardShortcutMap(defaultBoardShortcuts()))
            : null;
    final sidebarExpandedPreference = useState<bool>(true);
    final compactSidebarExpanded = useState<bool>(false);
    // While boards share the screen the sidebar starts as the icon strip and
    // then stays as the reader left it. The preference for every other page
    // is untouched, so leaving those boards brings it back.
    final boardsShareScreen = ref.watch(
      visibleBoardSplitProvider.select((group) => group != null),
    );
    final sharedScreenSidebarExpanded = useState<bool>(false);
    final sidebarPreferenceTouched = useRef<bool>(false);
    final tabPageStorageBucket = useMemoized(PageStorageBucket.new);
    final feedbackScreenshotKey = useMemoized(GlobalKey.new);
    final closeConfirmationOpen = useRef<bool>(false);

    useEffect(() {
      var disposed = false;
      AppDatabase.instance.getBool(_sidebarExpandedPreferenceKey).then((value) {
        if (disposed || sidebarPreferenceTouched.value || value == null) {
          return;
        }
        sidebarExpandedPreference.value = value;
      });
      return () => disposed = true;
    }, const []);

    final searchRequested = ref.watch(desktopSearchRequestedProvider);
    final searchDialogOpen = useRef(false);
    final helpRequested = ref.watch(desktopHelpRequestedProvider);
    final helpDialogOpen = useRef(false);
    useEffect(() {
      if (helpRequested && !helpDialogOpen.value) {
        WidgetsBinding.instance.addPostFrameCallback((_) async {
          if (!context.mounted || helpDialogOpen.value) return;
          helpDialogOpen.value = true;
          try {
            await showDesktopHowToUseDialog(
              context,
              feedbackScreenshotKey: feedbackScreenshotKey,
            );
          } finally {
            helpDialogOpen.value = false;
            if (context.mounted) {
              ref.read(desktopHelpRequestedProvider.notifier).state = false;
            }
          }
        });
      }
      return null;
    }, [helpRequested]);

    void setSidebarExpandedPreference(bool expanded) {
      sidebarPreferenceTouched.value = true;
      sidebarExpandedPreference.value = expanded;
      unawaited(
        AppDatabase.instance.setBool(_sidebarExpandedPreferenceKey, expanded),
      );
    }

    // Prune per-tab metadata when tabs close so closed Board tab FENs,
    // closed Tournament-Detail tab tournaments, and closed Player-* tab
    // args don't accumulate forever.
    ref.listen<DesktopTabsState>(desktopTabsProvider, (prev, next) {
      if (prev == null) return;

      final liveIds = <String>{for (final t in next.tabs) t.id};
      for (final t in prev.tabs) {
        if (!liveIds.contains(t.id)) {
          ref.read(boardTabFenProvider.notifier).clear(t.id);
          ref
              .read(boardTabWatchPreviewProvider.notifier)
              .update(
                (values) =>
                    values.containsKey(t.id)
                        ? ({...values}..remove(t.id))
                        : values,
              );
          ref.read(boardTabSoundMuteProvider.notifier).clear(t.id);
          ref.read(boardPaneSessionByTabIdProvider.notifier).clear(t.id);
          ref
              .read(boardTabAttachedLibrarySaveOriginByTabIdProvider.notifier)
              .clear(t.id);
          ref
              .read(homeEventSourceByTabProvider.notifier)
              .update(
                (values) =>
                    values.containsKey(t.id)
                        ? ({...values}..remove(t.id))
                        : values,
              );
          ref.read(tournamentByTabIdProvider.notifier).update((m) {
            if (!m.containsKey(t.id)) return m;
            final next = <String, dynamic>{...m}..remove(t.id);
            return Map<String, GroupEventCardModel>.from(next);
          });
          ref
              .read(eventPreviewByTabProvider.notifier)
              .update(
                (values) =>
                    values.containsKey(t.id)
                        ? ({...values}..remove(t.id))
                        : values,
              );
          ref.read(playerScoreCardByTabIdProvider.notifier).update((m) {
            if (!m.containsKey(t.id)) return m;
            final next = <String, dynamic>{...m}..remove(t.id);
            return Map<String, PlayerStandingModel>.from(next);
          });
          ref.read(playerScoreCardContextByTabIdProvider.notifier).update((m) {
            if (!m.containsKey(t.id)) return m;
            final next = <String, dynamic>{...m}..remove(t.id);
            return Map<String, PlayerScoreCardTabContext>.from(next);
          });
          ref.read(playerProfileByTabIdProvider.notifier).update((m) {
            if (!m.containsKey(t.id)) return m;
            final next = <String, dynamic>{...m}..remove(t.id);
            return Map<String, PlayerProfileArgs>.from(next);
          });
          ref.read(playerGamesByTabProvider.notifier).update((m) {
            if (!m.containsKey(t.id)) return m;
            return {...m}..remove(t.id);
          });
          ref.read(playerProfileSectionByTabIdProvider.notifier).update((m) {
            if (!m.containsKey(t.id)) return m;
            return <String, PlayerProfileSection>{...m}..remove(t.id);
          });
          ref.read(playerWorkspacePlayerByTabIdProvider.notifier).update((m) {
            if (!m.containsKey(t.id)) return m;
            return <String, String>{...m}..remove(t.id);
          });
          ref.read(prepareViewByTabIdProvider.notifier).update((m) {
            if (!m.containsKey(t.id)) return m;
            return <String, PrepareView>{...m}..remove(t.id);
          });
          ref.read(boardTabGameArgsByTabIdProvider.notifier).update((m) {
            if (!m.containsKey(t.id)) return m;
            final next = <String, dynamic>{...m}..remove(t.id);
            return Map<String, BoardTabGameArgs>.from(next);
          });
          ref.read(boardTabAdmissionByTabIdProvider.notifier).update((m) {
            if (!m.containsKey(t.id)) return m;
            return <String, String>{...m}..remove(t.id);
          });
          ref.read(boardExplorerScopeByTabIdProvider.notifier).update((m) {
            if (!m.containsKey(t.id)) return m;
            final next = <String, dynamic>{...m}..remove(t.id);
            return Map<String, BoardExplorerScope>.from(next);
          });
          ref.read(databaseWorkspaceArgsByTabIdProvider.notifier).update((m) {
            if (!m.containsKey(t.id)) return m;
            final next = <String, dynamic>{...m}..remove(t.id);
            return Map<String, DatabaseWorkspaceArgs>.from(next);
          });
          ref.read(collectionWorkspaceArgsByTabIdProvider.notifier).update((m) {
            if (!m.containsKey(t.id)) return m;
            return <String, CollectionWorkspaceArgs>{...m}..remove(t.id);
          });
          final treePlayerByTab = ref.read(
            playerOpeningTreePlayerByTabIdProvider,
          );
          final treePlayerId = treePlayerByTab[t.id];
          if (treePlayerId != null && treePlayerId.isNotEmpty) {
            final remainingTreeOwners = <String>[
              for (final entry in treePlayerByTab.entries)
                if (entry.key != t.id && entry.value == treePlayerId) entry.key,
            ];
            ref
                .read(playerOpeningTreePlayerByTabIdProvider.notifier)
                .update((m) => <String, String>{...m}..remove(t.id));
            if (remainingTreeOwners.isEmpty) {
              ref
                  .read(playerOpeningTreeProvider(treePlayerId).notifier)
                  .clear();
              ref.invalidate(playerOpeningTreeProvider(treePlayerId));
            }
          }
          // Closing a Play tab tears down its session — first drop the
          // args entry so any lingering watcher rebuilds without the
          // session, then invalidate the per-tab provider so its
          // notifier's `dispose` runs and the engine subprocess is
          // killed. The family is not autoDispose because Play sessions
          // need to survive tab switches.
          final hadPlayArgs = ref
              .read(playSessionArgsByTabIdProvider)
              .containsKey(t.id);
          if (hadPlayArgs) {
            ref
                .read(playSessionArgsByTabIdProvider.notifier)
                .update((m) => <String, PlaySessionArgs>{...m}..remove(t.id));
            ref.invalidate(playSessionProviderFor(t.id));
          }
          ref.read(userMoveNagsProvider.notifier).clearTab(t.id);
        }
      }
    });

    // File intake is available from the Library toolbar, drag-and-drop,
    // database tiles, and shell shortcuts. Report failures at the shell so an
    // unreadable/locked PGN is never silently mistaken for an empty database.
    ref.listen<String?>(
      localChessLibraryProvider.select((state) => state.error),
      (previous, next) {
        final message = next?.trim();
        if (message == null || message.isEmpty || message == previous?.trim()) {
          return;
        }
        showDesktopToast(
          context,
          message,
          error: true,
          duration: const Duration(seconds: 7),
        );
      },
    );
    ref.listen<String?>(
      localChessLibraryProvider.select((state) => state.warning),
      (previous, next) {
        final message = next?.trim();
        if (message == null || message.isEmpty || message == previous?.trim()) {
          return;
        }
        showDesktopToast(
          context,
          message,
          error: true,
          duration: const Duration(seconds: 7),
        );
      },
    );

    /// Sidebar nav handler — plain clicks open or activate the destination's
    /// category tab without rewriting the active tab. Cmd/Ctrl-click forces an
    /// additional destination tab.
    void openPane(DesktopPane pane, {bool inNewTab = false}) {
      openDesktopPaneFromContainer(
        ProviderScope.containerOf(context, listen: false),
        pane,
        inNewTab: inNewTab,
      );
    }

    // Only rebuild the persistent shell when a resize changes its layout.
    final shell = DesktopWidthBreakpoint(
      breakpoint: _sidebarAutoCollapseBreakpoint,
      child: Builder(
        builder: (context) {
          final autoCollapsed = DesktopWidthBreakpoint.isBelow(context);
          final compactWeb = isCompactWebLayout(context);
          // The Scaffold body already consumes the keyboard inset.
          final compactKeyboardVisible =
              compactWeb && MediaQuery.viewInsetsOf(context).bottom > 0;
          final sidebarExpanded =
              boardsShareScreen
                  ? sharedScreenSidebarExpanded.value
                  : autoCollapsed
                  ? compactSidebarExpanded.value
                  : sidebarExpandedPreference.value;

          void setSidebarExpanded(bool expanded) {
            if (boardsShareScreen) {
              sharedScreenSidebarExpanded.value = expanded;
              return;
            }
            if (autoCollapsed) {
              compactSidebarExpanded.value = expanded;
              return;
            }
            setSidebarExpandedPreference(expanded);
          }

          void toggleSidebar() => setSidebarExpanded(!sidebarExpanded);

          // Sidebar tap from the rail. Clicking the icon for the current pane
          // toggles expansion. Other pane selections should not undo the user's
          // manual desktop-width preference; compact widths still collapse after
          // navigation because the rail behaves like a temporary drawer.
          void handleSidebarSelect(DesktopPane pane, {required bool inNewTab}) {
            if (!inNewTab &&
                pane == activeSidebarPane &&
                pane != DesktopPane.tournaments) {
              toggleSidebar();
              return;
            }
            openPane(pane, inNewTab: inNewTab);
            if (shouldCollapseDesktopSidebarAfterPaneSelection(
              autoCollapsed: autoCollapsed,
              sidebarExpanded: sidebarExpanded,
              selectedCurrentPane: pane == activeSidebarPane,
              inNewTab: inNewTab,
            )) {
              setSidebarExpanded(false);
            }
          }

          void showPgnOpenError(String message) {
            showDesktopToast(
              context,
              message,
              error: true,
              duration: const Duration(seconds: 7),
            );
          }

          Future<void> closeTabWithUnsavedAnalysisGuard(String id) async {
            if (boardTabHasUnsavedAnalysis(tabId: id, read: ref.read)) {
              if (closeConfirmationOpen.value) return;
              closeConfirmationOpen.value = true;
              final confirmed = await confirmDiscardBoardAnalysis(
                context,
              ).whenComplete(() => closeConfirmationOpen.value = false);
              if (!context.mounted || !confirmed) return;
            }
            ref.read(desktopTabsProvider.notifier).close(id);
          }

          Future<void> closeActiveTabWithUnsavedAnalysisGuard() async {
            final id = ref.read(desktopTabsProvider).activeId;
            if (id != null) await closeTabWithUnsavedAnalysisGuard(id);
          }

          void openHelp() =>
              ref.read(desktopHelpRequestedProvider.notifier).state = true;

          void closeCompactChat() {
            if (ref.read(botvinnikDockVisibleProvider)) {
              ref.read(botvinnikDockProvider.notifier).close();
            }
          }

          Future<void> openCompactMenu({
            bool profile = false,
            VoidCallback? onTodayOptions,
          }) => showCompactWebMenu(
            context,
            profile: profile,
            onTodayOptions: onTodayOptions,
            currentPane: activeSidebarPane,
            tabs: ref.read(desktopTabsProvider),
            onOpenPane: (pane) {
              closeCompactChat();
              openPane(pane);
            },
            onOpenTab: (id) {
              closeCompactChat();
              WebEvent.tabSelect.track(WebPlacement.tabs);
              tabsNotifier.pick(id);
            },
            onCloseTab: (id) => unawaited(closeTabWithUnsavedAnalysisGuard(id)),
            onProfile: () {
              closeCompactChat();
              openCurrentUserProfileTab(ref);
            },
            onHelp: openHelp,
            onFeedback:
                () => unawaited(
                  DesktopFeedbackDialog.show(
                    context,
                    screenshotKey: feedbackScreenshotKey,
                  ),
                ),
            onBotvinnik: () => toggleBotvinnikDock(ref),
          );

          void goBackFromCompactWorkspace() {
            if (ref.read(botvinnikDockVisibleProvider)) {
              closeCompactChat();
              return;
            }
            if (!goBackFromWebWorkspace()) tabsNotifier.showHome();
          }

          Future<void> openCommandPalette({String initialQuery = ''}) {
            if (compactWeb) closeCompactChat();
            if (searchDialogOpen.value) return Future<void>.value();
            searchDialogOpen.value = true;
            WebEvent.searchOpen.track(WebPlacement.search);
            return CommandPalette.show(
              context,
              initialQuery: initialQuery,
              onSelectPane: openPane,
              onAction: (action) async {
                switch (action) {
                  case CommandAction.toggleSidebar:
                    if (compactWeb) {
                      await openCompactMenu();
                    } else {
                      toggleSidebar();
                    }
                  case CommandAction.openPreferences:
                    openPane(DesktopPane.settings);
                  case CommandAction.importPgn:
                    await PgnFilePicker(
                      ref,
                      onError: showPgnOpenError,
                    ).pickAndLoad();
                  case CommandAction.openLocalChessFiles:
                    final path = await pickAndOpenLibraryPgnDatabase(
                      ref,
                      onError: showPgnOpenError,
                    );
                    if (path != null) openPane(DesktopPane.library);
                  case CommandAction.flipBoard:
                    // Owned by the Board pane via the F shortcut.
                    break;
                }
              },
            ).whenComplete(() => searchDialogOpen.value = false);
          }

          if (searchRequested) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (!context.mounted ||
                  !ref.read(desktopSearchRequestedProvider)) {
                return;
              }
              ref.read(desktopSearchRequestedProvider.notifier).state = false;
              unawaited(openCommandPalette());
            });
          }

          Future<void> pastePgnFromClipboard() async {
            final databasePaste = dispatchActiveDatabaseWorkspacePaste(
              activeTabKind: tabsState.active?.kind,
              activeTabId: tabsState.activeId,
              dispatcher: activeDatabaseWorkspacePasteDispatcher,
            );
            if (databasePaste !=
                DatabaseWorkspacePasteDispatch.notDatabaseWorkspace) {
              return;
            }
            if (tabsState.active?.kind == TabKind.board) {
              foregroundBoardShortcutDispatcher?.invoke(
                BoardActionKey.pastePgn,
              );
              return;
            }
            if (!await ensureWebPgnAccess(context, importing: true) ||
                !context.mounted) {
              return;
            }
            final data = await Clipboard.getData(Clipboard.kTextPlain);
            final text = data?.text?.trim();
            if (text == null || text.isEmpty) return;
            try {
              ChessGame.fromPgn('', text);
            } catch (_) {
              return;
            }
            openDetachedPgnTab(ref, label: 'Clipboard PGN', pgn: text);
            WebEvent.pgnImport.track(WebPlacement.shell);
          }

          final shellShortcuts = <ShortcutActivator, Intent>{
            // Backspace route navigation is handled by the outer Focus below,
            // not by Shortcuts. Registering Backspace here consumes the key
            // before focused search/text fields can delete their text.
            const SingleActivator(LogicalKeyboardKey.keyK, meta: true):
                const DesktopGlobalSearchIntent(),
            const SingleActivator(LogicalKeyboardKey.keyK, control: true):
                const DesktopGlobalSearchIntent(),
            const SingleActivator(LogicalKeyboardKey.keyO, meta: true):
                const _ImportPgnIntent(),
            const SingleActivator(LogicalKeyboardKey.keyO, control: true):
                const _ImportPgnIntent(),
            const SingleActivator(
              LogicalKeyboardKey.f1,
            ): const SwitchPaneIntent(DesktopPane.settings),
            const SingleActivator(
              LogicalKeyboardKey.f12,
              control: true,
            ): const SwitchPaneIntent(DesktopPane.library),
            const SingleActivator(
              LogicalKeyboardKey.f2,
              control: true,
            ): const SwitchPaneIntent(DesktopPane.players),
            const SingleActivator(LogicalKeyboardKey.keyF, meta: true):
                const DesktopGlobalSearchIntent(),
            const SingleActivator(LogicalKeyboardKey.keyF, control: true):
                const DesktopGlobalSearchIntent(),
            const SingleActivator(
              LogicalKeyboardKey.keyL,
              control: true,
            ): const SwitchPaneIntent(DesktopPane.library),
            const SingleActivator(
              LogicalKeyboardKey.keyP,
              control: true,
            ): const SwitchPaneIntent(DesktopPane.players),
            const SingleActivator(
              LogicalKeyboardKey.keyT,
              control: true,
            ): const SwitchPaneIntent(DesktopPane.tournaments),
            const SingleActivator(LogicalKeyboardKey.keyN, control: true):
                const _NewTabIntent(),
            const SingleActivator(LogicalKeyboardKey.keyV, meta: true):
                const _PastePgnIntent(),
            const SingleActivator(LogicalKeyboardKey.keyV, control: true):
                const _PastePgnIntent(),
            const SingleActivator(
                  LogicalKeyboardKey.digit9,
                  meta: true,
                  alt: true,
                ):
                const _SwitchLastTabIntent(),
            const SingleActivator(
                  LogicalKeyboardKey.digit9,
                  control: true,
                  alt: true,
                ):
                const _SwitchLastTabIntent(),
            const SingleActivator(LogicalKeyboardKey.tab, control: true):
                const _NextTabIntent(),
            const SingleActivator(
                  LogicalKeyboardKey.tab,
                  control: true,
                  shift: true,
                ):
                const _PreviousTabIntent(),
            const SingleActivator(
                  LogicalKeyboardKey.bracketRight,
                  meta: true,
                  shift: true,
                ):
                const _NextTabIntent(),
            const SingleActivator(
                  LogicalKeyboardKey.bracketLeft,
                  meta: true,
                  shift: true,
                ):
                const _PreviousTabIntent(),
            const SingleActivator(
                  LogicalKeyboardKey.arrowRight,
                  meta: true,
                  alt: true,
                ):
                const _NextTabIntent(),
            const SingleActivator(
                  LogicalKeyboardKey.arrowLeft,
                  meta: true,
                  alt: true,
                ):
                const _PreviousTabIntent(),
            const SingleActivator(
              LogicalKeyboardKey.comma,
              meta: true,
            ): const SwitchPaneIntent(DesktopPane.settings),
            const SingleActivator(LogicalKeyboardKey.keyW, meta: true):
                const _CloseTabIntent(),
            const SingleActivator(LogicalKeyboardKey.keyW, control: true):
                const _CloseTabIntent(),
            // Esc closes the active tab from any pane. The Board pane also
            // maps `closeWindow` (BoardActionKey) to Esc — that mapping is
            // applied later in this builder so the board's path takes
            // precedence when a board tab is active. Both paths route to
            // the same `desktopTabsProvider.close(activeTabId)` call. Not in
            // a browser, where Esc means "dismiss" (it closed a profile tab
            // mid-edit); Alt+W closes a tab there.
            if (!kIsWeb)
              const SingleActivator(LogicalKeyboardKey.escape):
                  const _CloseTabIntent(),
            const SingleActivator(LogicalKeyboardKey.keyT, meta: true):
                const _NewTabIntent(),
            const SingleActivator(LogicalKeyboardKey.keyB, meta: true):
                const _ToggleSidebarIntent(),
            const SingleActivator(LogicalKeyboardKey.keyB, control: true):
                const _ToggleSidebarIntent(),
          };
          if (kIsWeb) {
            shellShortcuts.addAll(
              browserSafeTabShortcuts(
                closeTab: const _CloseTabIntent(),
                newTab: const _NewTabIntent(),
                nextTab: const _NextTabIntent(),
                previousTab: const _PreviousTabIntent(),
              ),
            );
          }
          for (final binding in desktopMainRouteShortcutBindings()) {
            final intent =
                binding.page != null
                    ? _OpenSitePageIntent(binding.page!)
                    : SwitchPaneIntent(binding.pane!);
            shellShortcuts[SingleActivator(binding.key, meta: true)] = intent;
            shellShortcuts[SingleActivator(binding.key, control: true)] =
                intent;
          }
          final dispatcher = foregroundBoardShortcutDispatcher;
          final boardBindings = boardShortcutMap;
          if (dispatcher != null && boardBindings != null) {
            for (final action in BoardActionKey.values) {
              // Play's help keys are read by the Play pane alone.
              if (action.isPlayHelp) continue;
              for (final chord in boardBindings.chordsFor(action)) {
                // Match the shell's dual meta/control registration for pane
                // shortcuts: cross-platform board chords (prev/next game, …)
                // must fire for both Cmd and Ctrl on every desktop host.
                for (final activator in chord.toAllPlatformActivators()) {
                  if (isReservedDesktopGlobalSearchShortcut(activator)) {
                    continue;
                  }
                  // Board bindings intentionally override matching shell
                  // bindings outside editors. Remove the raw activator so the
                  // guarded replacement is also the only candidate while a
                  // text field owns focus.
                  shellShortcuts.remove(activator);
                  shellShortcuts[EditableAwareShortcutActivator(
                    activator,
                  )] = _BoardShortcutIntent(action);
                }
              }
            }
          }
          // Global search must win everywhere, including Board tabs with custom
          // keymaps. Re-apply after board bindings so Ctrl/Cmd+F always opens
          // the compact shell search instead of being swallowed by a pane.
          shellShortcuts[const SingleActivator(
                LogicalKeyboardKey.keyF,
                meta: true,
              )] =
              const DesktopGlobalSearchIntent();
          shellShortcuts[const SingleActivator(
                LogicalKeyboardKey.keyF,
                control: true,
              )] =
              const DesktopGlobalSearchIntent();

          return Focus(
            onKeyEvent: (node, event) {
              final searchResult = handleDesktopShellSearchKeyEvent(
                event: event,
                onSearch: () => unawaited(openCommandPalette()),
              );
              if (searchResult == KeyEventResult.handled) {
                return KeyEventResult.handled;
              }
              if (kIsWeb) return KeyEventResult.ignored;
              return handleDesktopShellBackspaceKeyEvent(
                event: event,
                canGoBack: tabsState.canGoBack,
                primaryFocus: FocusManager.instance.primaryFocus,
                onBack: tabsNotifier.goBack,
              );
            },
            child: FocusableActionDetector(
              autofocus: true,
              shortcuts: editableAwareShortcuts(
                shellShortcuts,
                allowedWhileEditing: isReservedDesktopGlobalSearchShortcut,
              ),
              actions: <Type, Action<Intent>>{
                _OpenSitePageIntent: CallbackAction<_OpenSitePageIntent>(
                  onInvoke: (intent) {
                    unawaited(
                      openDesktopWebLocation(
                        intent.page.webAppUri,
                        ProviderScope.containerOf(context, listen: false),
                      ),
                    );
                    return null;
                  },
                ),
                SwitchPaneIntent: CallbackAction<SwitchPaneIntent>(
                  onInvoke: (intent) {
                    openPane(intent.pane);
                    return null;
                  },
                ),
                _ToggleSidebarIntent: CallbackAction<_ToggleSidebarIntent>(
                  onInvoke: (_) {
                    if (compactWeb) {
                      unawaited(openCompactMenu());
                    } else {
                      toggleSidebar();
                    }
                    return null;
                  },
                ),
                DesktopGlobalSearchIntent:
                    CallbackAction<DesktopGlobalSearchIntent>(
                      onInvoke: (intent) {
                        unawaited(
                          openCommandPalette(initialQuery: intent.initialQuery),
                        );
                        return null;
                      },
                    ),
                _ImportPgnIntent: CallbackAction<_ImportPgnIntent>(
                  onInvoke: (_) {
                    () async {
                      await PgnFilePicker(
                        ref,
                        onError: showPgnOpenError,
                      ).pickAndLoad();
                    }();
                    return null;
                  },
                ),
                _PastePgnIntent: CallbackAction<_PastePgnIntent>(
                  onInvoke: (_) {
                    unawaited(pastePgnFromClipboard());
                    return null;
                  },
                ),
                _CloseTabIntent: CallbackAction<_CloseTabIntent>(
                  onInvoke: (_) {
                    unawaited(closeActiveTabWithUnsavedAnalysisGuard());
                    return null;
                  },
                ),
                _NewTabIntent: CallbackAction<_NewTabIntent>(
                  onInvoke: (_) {
                    tabsNotifier.open(
                      TabKind.board,
                      reuseExisting: false,
                      focus: true,
                    );
                    return null;
                  },
                ),
                _SwitchLastTabIntent: CallbackAction<_SwitchLastTabIntent>(
                  onInvoke: (_) {
                    tabsNotifier.activateLast();
                    return null;
                  },
                ),
                _NextTabIntent: CallbackAction<_NextTabIntent>(
                  onInvoke: (_) {
                    WebEvent.tabSelect.track(WebPlacement.tabs);
                    tabsNotifier.activateNext();
                    return null;
                  },
                ),
                _PreviousTabIntent: CallbackAction<_PreviousTabIntent>(
                  onInvoke: (_) {
                    WebEvent.tabSelect.track(WebPlacement.tabs);
                    tabsNotifier.activatePrevious();
                    return null;
                  },
                ),
                _BoardShortcutIntent: CallbackAction<_BoardShortcutIntent>(
                  onInvoke: (intent) {
                    if (tabsState.active?.kind != TabKind.board) return null;
                    foregroundBoardShortcutDispatcher?.invoke(intent.action);
                    return null;
                  },
                ),
              },
              child: Scaffold(
                backgroundColor: context.chessColors.background,
                body: DesktopBillingIssueGate(
                  child: Stack(
                    children: [
                      RepaintBoundary(
                        key: feedbackScreenshotKey,
                        child: LocalChessDropZone(
                          enabled: shellDropZoneEnabled,
                          onChessPathsDropped: (paths) async {
                            // The Library and Board Editor panes wrap their own drop
                            // zones with pane-specific local-file handling.
                            // desktop_drop's nested targets *both* fire, so when
                            // either is foreground we leave handling to the pane.
                            final activePane = ref.read(desktopPaneProvider);
                            if (activePane == DesktopPane.library ||
                                activePane == DesktopPane.boardEditor) {
                              return;
                            }
                            final opened = await ref
                                .read(localChessLibraryProvider.notifier)
                                .openPaths(
                                  paths,
                                  sourceLabel:
                                      localChessDatabaseDisplayNameForPaths(
                                        paths,
                                      ),
                                );
                            if (!opened) return;
                            ref
                                .read(desktopTabsProvider.notifier)
                                .open(TabKind.library);
                          },
                          // The "Update" chip used to float here as a Positioned overlay
                          // at top:8, left:8 — that landed on top of the sidebar's brand
                          // header and looked misaligned. It now lives inside DesktopTopBar
                          // (right after the sidebar-toggle button) so it aligns to the
                          // top bar's baseline like a real toolbar chip.
                          // The sidebar animates over the content, which
                          // is re-laid out once per toggle rather than on
                          // every frame of the width animation.
                          child: SafeArea(
                            left: compactWeb,
                            top: compactWeb,
                            right: compactWeb,
                            bottom: compactWeb,
                            child: DesktopSidebarLayout(
                              showSidebar: !compactWeb && !boardFocusActive,
                              expanded: sidebarExpanded,
                              // Own layers: sidebar hovers and tab-bar changes
                              // must not re-record the pane beside them.
                              sidebar: RepaintBoundary(
                                child: DesktopSidebar(
                                  current: activeSidebarPane,
                                  expanded: sidebarExpanded,
                                  autoCollapsed: autoCollapsed,
                                  onToggleExpanded: toggleSidebar,
                                  onSearch:
                                      () => unawaited(openCommandPalette()),
                                  onHowToUse: openHelp,
                                  onOpenUserProfile:
                                      () => openCurrentUserProfileTab(ref),
                                  onSelect: handleSidebarSelect,
                                  feedbackScreenshotKey: feedbackScreenshotKey,
                                ),
                              ),
                              content: PhoneWorkspaceColumn(
                                tabs: tabsState,
                                compact: compactWeb,
                                keyboardVisible: compactKeyboardVisible,
                                children: [
                                  // These panes have their own Back button,
                                  // including while loading or awaiting access.
                                  if (compactWeb &&
                                      !tabsState.isHomeVisible &&
                                      !paneHasPhoneHeader)
                                    CompactWebToolbar(
                                      title:
                                          tabsState.active?.title ??
                                          'ChessEver',
                                      onBack: goBackFromCompactWorkspace,
                                      onSearch:
                                          () => unawaited(openCommandPalette()),
                                      onMenu:
                                          () => unawaited(openCompactMenu()),
                                    )
                                  else if (!compactWeb && !boardFocusActive)
                                    RepaintBoundary(
                                      child: DesktopTabBar(
                                        showSidebarToggle:
                                            hostIsMacOS && !sidebarExpanded,
                                        sidebarAutoCollapsed: autoCollapsed,
                                        onToggleSidebar: toggleSidebar,
                                      ),
                                    ),
                                  Expanded(
                                    key: const ValueKey('shell-workspaces'),
                                    child: PhoneWebActions(
                                      onBack: goBackFromCompactWorkspace,
                                      keyboardVisible: compactKeyboardVisible,
                                      onPane: (pane) => openPane(pane),
                                      onProfile:
                                          ({onTodayOptions}) => unawaited(
                                            openCompactMenu(
                                              profile: true,
                                              onTodayOptions: onTodayOptions,
                                            ),
                                          ),
                                      onBotvinnik:
                                          () => toggleBotvinnikDock(ref),
                                      onSearch:
                                          () => unawaited(openCommandPalette()),
                                      child: _ShellWorkspaces(
                                        tabs: tabsState,
                                        pageStorageBucket: tabPageStorageBucket,
                                        feedbackScreenshotKey:
                                            feedbackScreenshotKey,
                                        compact: compactWeb,
                                        boardFocus: boardFocusActive,
                                        onActivate: tabsNotifier.pick,
                                      ),
                                    ),
                                  ),
                                  if (compactWeb)
                                    PhoneWorkspaceDock(
                                      tabs: tabsState,
                                      keyboardVisible: compactKeyboardVisible,
                                      onSearch:
                                          () => unawaited(openCommandPalette()),
                                      onEvents:
                                          () => openPane(DesktopPane.events),
                                      onBotvinnik:
                                          () => toggleBotvinnikDock(ref),
                                      onProfile:
                                          () => unawaited(
                                            openCompactMenu(profile: true),
                                          ),
                                    ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                      if (isLocalPgnLoading) const _DesktopPgnLoadingOverlay(),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
    return CompactWebLayout(child: shell);
  }
}

class _ShellWorkspaces extends ConsumerWidget {
  const _ShellWorkspaces({
    required this.tabs,
    required this.pageStorageBucket,
    required this.feedbackScreenshotKey,
    required this.compact,
    required this.boardFocus,
    required this.onActivate,
  });

  final DesktopTabsState tabs;
  final PageStorageBucket pageStorageBucket;
  final GlobalKey feedbackScreenshotKey;
  final bool compact;
  final bool boardFocus;
  final ValueChanged<String> onActivate;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final chatInForeground = compact && ref.watch(botvinnikDockVisibleProvider);
    final activeTabInPlayGame =
        tabs.active?.kind == TabKind.play &&
        ref.watch(
          playSessionArgsByTabIdProvider.select(
            (args) => args.containsKey(tabs.activeId),
          ),
        );
    final workspace = PageStorage(
      bucket: pageStorageBucket,
      child: BoardSplitDropLayer(
        child: BoardSplitWorkspaceHost(
          builder:
              (context, split) => DesktopWorkspaceStack(
                tabs: tabs.tabs,
                activeId: tabs.activeId,
                arrivalPending: ref.watch(webArrivalPendingProvider),
                feedbackScreenshotKey: feedbackScreenshotKey,
                split: compact ? null : split,
              ),
        ),
      ),
    );
    return Stack(
      fit: StackFit.expand,
      children: [
        ExcludeFocus(
          excluding: chatInForeground,
          child: ExcludeSemantics(
            excluding: chatInForeground,
            child: NotificationListener<ScrollUpdateNotification>(
              onNotification:
                  (notification) => trackBotvinnikLauncherScroll(
                    ref,
                    notification,
                    tabId: tabs.activeId,
                  ),
              child: workspace,
            ),
          ),
        ),
        if (!compact)
          Positioned(
            right: 16,
            bottom: 16,
            child: BotvinnikFloatingLauncherHost(
              tabId: tabs.activeId,
              activeTabKind: tabs.active?.kind,
              activeTabInPlayGame: activeTabInPlayGame,
              boardFocus: boardFocus,
            ),
          ),
        if (!compact) BotvinnikDockHost(visible: !boardFocus),
        if (compact &&
            !chatInForeground &&
            !tabs.isHomeVisible &&
            phonePaneHasFloatingSearch(tabs.active?.kind))
          const PhoneWorkspaceSearch(),
        if (compact) const BotvinnikDockHost(compact: true),
      ],
    );
  }
}

/// Watches the scan progress itself, so a progress tick repaints this card
/// and not the whole shell.
class _DesktopPgnLoadingOverlay extends ConsumerWidget {
  const _DesktopPgnLoadingOverlay();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final progress = ref.watch(
      localChessLibraryProvider.select((state) => state.scanProgress),
    );
    final fraction = progress?.fraction;
    final percentLabel =
        progress == null ? null : '${progress.percent.clamp(0, 100)}%';
    final phase = progress?.message.trim();
    final title = _localProgressTitle(phase);
    return Positioned.fill(
      child: ColoredBox(
        color: context.chessColors.background.withValues(alpha: 0.72),
        child: Center(
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: context.chessColors.panel.withValues(alpha: 0.96),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: context.chessColors.accent.withValues(alpha: 0.28),
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.28),
                  blurRadius: 28,
                  offset: const Offset(0, 14),
                ),
              ],
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 24),
              child: ConstrainedBox(
                constraints: const BoxConstraints.tightFor(width: 280),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SizedBox(
                      width: 24,
                      height: 24,
                      child: DesktopSpinner(
                        value: fraction,
                        strokeWidth: 2.5,
                        valueColor: AlwaysStoppedAnimation(
                          context.chessColors.accent,
                        ),
                        backgroundColor: context.chessColors.foreground
                            .withValues(alpha: 0.12),
                      ),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            percentLabel == null
                                ? title
                                : '$title $percentLabel',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: context.chessColors.foreground,
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          if (phase != null && phase.isNotEmpty) ...[
                            const SizedBox(height: 8),
                            Text(
                              phase,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: context.chessColors.foreground
                                    .withValues(alpha: 0.72),
                                fontSize: 12,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ],
                          const SizedBox(height: 12),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(999),
                            child: DesktopLinearProgress(
                              value: fraction,
                              minHeight: 4,
                              valueColor: AlwaysStoppedAnimation(
                                context.chessColors.accent,
                              ),
                              backgroundColor: context.chessColors.foreground
                                  .withValues(alpha: 0.12),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

String _localProgressTitle(String? phase) {
  final lower = phase?.toLowerCase() ?? '';
  if (lower.contains('waiting')) {
    return 'Waiting for local database...';
  }
  if (lower.contains('cache') ||
      lower.contains('migrat') ||
      lower.contains('local database')) {
    return 'Preparing local database...';
  }
  if (lower.contains('importing file') || lower.startsWith('file ')) {
    return 'Importing PGN...';
  }
  return 'Loading PGN...';
}

/// Home is a retained sibling of real tabs, never an item in their strip.
class DesktopWorkspaceStack extends StatefulWidget {
  const DesktopWorkspaceStack({
    super.key,
    required this.tabs,
    required this.activeId,
    required this.feedbackScreenshotKey,
    this.contentBuilder,
    this.split,
    this.arrivalPending = false,
  });

  /// The browser has not routed the address it opened yet: no page is shown,
  /// so the default (Home) never builds behind the page the visitor asked for.
  final bool arrivalPending;
  final List<DesktopTab> tabs;
  final String? activeId;
  final GlobalKey feedbackScreenshotKey;
  final Widget Function(DesktopTab tab)? contentBuilder;

  /// The boards sharing the active board's screen, all of them open tabs.
  final BoardSplitLayout? split;

  @override
  State<DesktopWorkspaceStack> createState() => _DesktopWorkspaceStackState();
}

class _DesktopWorkspaceStackState extends State<DesktopWorkspaceStack> {
  /// The page widget of every open tab, made from the tab's id and kind
  /// alone. Handing back the same instance when the shell rebuilds makes
  /// Flutter skip the page. With new instances, one tab switch rebuilt every
  /// open tab, hidden ones included, in the frame that shows the new one.
  final _pages = <String, ({TabKind kind, GlobalKey key, Widget page})>{};

  @override
  void didUpdateWidget(DesktopWorkspaceStack oldWidget) {
    super.didUpdateWidget(oldWidget);
    // The tab being shown gets a new page widget, so it still rebuilds once:
    // the score cards claim the shared selected player and event in build.
    if (oldWidget.activeId != widget.activeId) {
      _pages.remove(widget.activeId ?? desktopHomeTabId);
    }
  }

  @override
  void reassemble() {
    super.reassemble();
    // Hot reload: edited pages rebuild with their new code.
    _pages.clear();
  }

  Widget _page(DesktopTab tab) {
    final builder = widget.contentBuilder;
    if (builder != null) return builder(tab);
    final key = widget.feedbackScreenshotKey;
    final kept = _pages[tab.id];
    if (kept != null && kept.kind == tab.kind && kept.key == key) {
      return kept.page;
    }
    final page = resolveDesktopTabContent(tab, feedbackScreenshotKey: key);
    _pages[tab.id] = (kind: tab.kind, key: key, page: page);
    return page;
  }

  @override
  Widget build(BuildContext context) {
    final tabs = widget.tabs;
    final activeId = widget.activeId;
    final activeIndex = tabs.indexWhere((tab) => tab.id == activeId);
    const home = DesktopTab(
      id: desktopHomeTabId,
      kind: TabKind.tournaments,
      title: 'Home',
      closable: false,
    );
    final pages = [home, ...tabs];
    final openIds = {for (final tab in tabs) tab.id};
    _pages.removeWhere(
      (id, _) => id != desktopHomeTabId && !openIds.contains(id),
    );
    final candidate = widget.split;
    final visibleSplit =
        candidate != null &&
                candidate.isSplit &&
                candidate.contains(activeId ?? '') &&
                candidate.tabIds.every(openIds.contains)
            ? candidate
            : null;
    return DesktopWorkspaceSlots(
      activeIndex:
          widget.arrivalPending
              ? -1
              : activeIndex < 0
              ? 0
              : activeIndex + 1,
      split: visibleSplit,
      pages: [
        for (final tab in pages)
          DesktopWorkspacePage(
            slotId: 'desktop-tab:${tab.id}:${tab.kind.name}',
            tabId: tab.id,
            lazy: identical(tab, home),
            child: DesktopTabScope(
              tabId: tab.id,
              child: PaneKeyboardScroll(
                // In a split several panes run tickers at once; only the
                // focused one keeps the keyboard scroll fallback.
                active:
                    visibleSplit != null && visibleSplit.contains(tab.id)
                        ? tab.id == activeId
                        : null,
                child: _page(tab),
              ),
            ),
          ),
      ],
    );
  }
}

Future<void> showDesktopHowToUseDialog(
  BuildContext context, {
  required GlobalKey feedbackScreenshotKey,
}) {
  final size = MediaQuery.sizeOf(context);
  return showDesktopDialog<void>(
    context,
    builder:
        (dialogContext) => Center(
          child: Container(
            width: size.width > 1000 ? 1000 : size.width - 32,
            height: size.height * 0.88,
            decoration: BoxDecoration(
              color: dialogContext.chessColors.panel,
              border: Border.all(color: dialogContext.chessColors.divider),
              borderRadius: BorderRadius.circular(12),
            ),
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 12, 12, 8),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          'How to use',
                          style: TextStyle(
                            color: dialogContext.chessColors.foreground,
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      DesktopDialogButton(
                        label: 'Close',
                        onPress: () => Navigator.of(dialogContext).pop(),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: DesktopWhatsNewHomePane(
                    feedbackScreenshotKey: feedbackScreenshotKey,
                  ),
                ),
              ],
            ),
          ),
        ),
  );
}

Widget resolveDesktopTabContent(
  DesktopTab? tab, {
  GlobalKey? feedbackScreenshotKey,
}) {
  if (tab == null) {
    return const TournamentsPane(tabId: desktopHomeTabId);
  }
  switch (tab.kind) {
    case TabKind.inbox:
      return WebAccountSignInPane(
        action: 'view your inbox',
        gate: VisitorGateAction.viewInbox,
        preview: const InboxVisitorPage(),
        child: InboxPane(tabId: tab.id),
      );
    case TabKind.board:
      // Keep one mounted BoardPane per tab across browser Back/Forward so the
      // games rail, engine, and live video iframe survive history jumps;
      // BoardPane observes desktopWebBoardRestorationEpochProvider in place.
      return BoardPane(key: ValueKey('desktop-board:${tab.id}'), tabId: tab.id);
    case TabKind.tournaments:
      return TournamentsPane(tabId: tab.id);
    case TabKind.events:
      return DesktopEventsPane(tabId: tab.id);
    case TabKind.eventDetail:
      return DesktopEventDetailPane(tabId: tab.id);
    case TabKind.tournamentDetail:
      return TournamentDetailPane(tabId: tab.id);
    case TabKind.smartGames:
      return DesktopSmartGamesTabContent(tabId: tab.id);
    case TabKind.likes:
      return DesktopLikesPane(tabId: tab.id);
    case TabKind.news:
      return DesktopNewsPane(tabId: tab.id);
    case TabKind.reports:
      return DesktopReportsPane(tabId: tab.id);
    case TabKind.headToHead:
      return DesktopHeadToHeadPane(tabId: tab.id);
    case TabKind.repertoire:
      return WebAccountSignInPane(
        action: 'open your repertoire',
        gate: VisitorGateAction.openRepertoire,
        preview: const RepertoireVisitorPage(),
        child: RepertoirePane(tabId: tab.id),
      );
    case TabKind.sitePage:
      return DesktopSitePagePane(tabId: tab.id);
    case TabKind.library:
      // /my-likes opens the Library on My Likes: a visitor sees the My Likes
      // preview, not the Library one.
      return Consumer(
        builder: (context, ref, child) {
          final likes = ref.watch(
            libraryDestinationRequestProvider.select(
              (request) => request?.$2 == kMyLikesDestinationId,
            ),
          );
          return WebAccountSignInPane(
            action: likes ? 'see your liked games' : 'open your library',
            gate:
                likes
                    ? VisitorGateAction.myLikes
                    : VisitorGateAction.openLibrary,
            preview: likes ? null : const LibraryVisitorPage(),
            child: child!,
          );
        },
        child: const LibraryPane(),
      );
    case TabKind.databaseWorkspace:
      return Consumer(
        builder: (context, ref, child) {
          final cloudFolder = ref.watch(
            databaseWorkspaceArgsByTabIdProvider.select(
              (args) => args[tab.id]?.source == DatabaseWorkspaceSource.folder,
            ),
          );
          return cloudFolder
              ? WebAccountSignInPane(
                action: 'open your cloud library',
                gate: VisitorGateAction.openCloudLibrary,
                child: child!,
              )
              : child!;
        },
        child: DatabaseWorkspacePane(tabId: tab.id),
      );
    case TabKind.teamScoreCard:
      return TeamScoreCardPane(tabId: tab.id);
    case TabKind.favorites:
      return const WebAccountSignInPane(
        action: 'view your favorites',
        gate: VisitorGateAction.viewFavorites,
        preview: FavoritesVisitorPage(),
        child: FavoritesPane(),
      );
    case TabKind.players:
      return PlayerWorkspacePane(tabId: tab.id);
    case TabKind.rankings:
      return RankingsPane(tabId: tab.id);
    case TabKind.calendar:
      // Compatibility-only route: Calendar is disabled in the workspace.
      return const TournamentsPane(tabId: desktopHomeTabId);
    case TabKind.countrymen:
      return const CountrymenPane();
    case TabKind.settings:
      return const SettingsPane();
    case TabKind.howToUse:
      return const TournamentsPane(tabId: desktopHomeTabId);
    case TabKind.openingExplorer:
      // Desktop-native master/detail layout — board on the left,
      // move-stats table in the middle, persistent filter panel on the
      // right. Replaces embedding the mobile screen (which spawned
      // bottom sheets for filters / sort / position-games).
      return ProviderScope(
        key: ValueKey('opening-explorer-scope-${tab.id}'),
        overrides: [
          gamebaseExplorerProvider.overrideWith(
            (ref) => GamebaseExplorerNotifier(
              ref,
              accessCheck:
                  (state, advance) =>
                      desktopExplorerFetchAllowed(ref.read, state, advance),
            ),
          ),
        ],
        child: OpeningExplorerPane(tabId: tab.id),
      );
    case TabKind.boardEditor:
      return const BoardEditorPane();
    case TabKind.watch:
      return const SitePageView(document: kWatchPage);
    case TabKind.playerScoreCard:
      return PlayerScoreCardPane(tabId: tab.id);
    case TabKind.playerProfile:
      return PlayerProfilePane(tabId: tab.id);
    case TabKind.referralContest:
      // The installed apps have no contest page; a link may still name it.
      if (!kIsWeb) return const SitePageUnavailable();
      if (!contestWebEnabled) return const SizedBox.shrink();
      return const WebAccountSignInPane(
        action: 'join the referral contest',
        gate: VisitorGateAction.openProfile,
        preview: ReferralContest(visitor: true),
        child: ReferralContest(),
      );
    case TabKind.referrals:
    case TabKind.points:
      if (!kIsWeb && isMacAppStore) return const SitePageUnavailable();
      return WebAccountSignInPane(
        action: 'view your referrals and points',
        gate: VisitorGateAction.openProfile,
        child: RewardDetails(points: tab.kind == TabKind.points),
      );
    case TabKind.userProfile:
      return WebAccountSignInPane(
        action: 'open your profile',
        gate: VisitorGateAction.openProfile,
        preview: const ProfileVisitorPage(),
        child: PlayProfilePane(hostTabId: tab.id),
      );
    case TabKind.boardSettings:
      return const BoardSettingsPane();
    case TabKind.play:
      return PlayPane(tabId: tab.id);
    case TabKind.collections:
      return const CollectionsPane();
    case TabKind.collectionWorkspace:
      return CollectionWorkspacePane(tabId: tab.id);
  }
}

@visibleForTesting
bool shouldCollapseDesktopSidebarAfterPaneSelection({
  required bool autoCollapsed,
  required bool sidebarExpanded,
  required bool selectedCurrentPane,
  required bool inNewTab,
}) {
  if (!autoCollapsed || !sidebarExpanded || selectedCurrentPane || inNewTab) {
    return false;
  }
  return true;
}

@visibleForTesting
KeyEventResult handleDesktopShellSearchKeyEvent({
  required KeyEvent event,
  required VoidCallback onSearch,
}) {
  if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
    return KeyEventResult.ignored;
  }
  if (event.logicalKey != LogicalKeyboardKey.keyF) {
    return KeyEventResult.ignored;
  }

  final pressed = HardwareKeyboard.instance.logicalKeysPressed;
  final hasSearchModifier =
      pressed.contains(LogicalKeyboardKey.control) ||
      pressed.contains(LogicalKeyboardKey.controlLeft) ||
      pressed.contains(LogicalKeyboardKey.controlRight) ||
      pressed.contains(LogicalKeyboardKey.meta) ||
      pressed.contains(LogicalKeyboardKey.metaLeft) ||
      pressed.contains(LogicalKeyboardKey.metaRight);
  if (!hasSearchModifier) return KeyEventResult.ignored;

  onSearch();
  return KeyEventResult.handled;
}

@visibleForTesting
KeyEventResult handleDesktopShellBackspaceKeyEvent({
  required KeyEvent event,
  required bool canGoBack,
  required FocusNode? primaryFocus,
  required VoidCallback onBack,
}) {
  if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
    return KeyEventResult.ignored;
  }
  if (event.logicalKey != LogicalKeyboardKey.backspace) {
    return KeyEventResult.ignored;
  }
  final pressed = HardwareKeyboard.instance.logicalKeysPressed;
  final hasModifier =
      pressed.contains(LogicalKeyboardKey.control) ||
      pressed.contains(LogicalKeyboardKey.controlLeft) ||
      pressed.contains(LogicalKeyboardKey.controlRight) ||
      pressed.contains(LogicalKeyboardKey.meta) ||
      pressed.contains(LogicalKeyboardKey.metaLeft) ||
      pressed.contains(LogicalKeyboardKey.metaRight) ||
      pressed.contains(LogicalKeyboardKey.alt) ||
      pressed.contains(LogicalKeyboardKey.altLeft) ||
      pressed.contains(LogicalKeyboardKey.altRight) ||
      pressed.contains(LogicalKeyboardKey.shift) ||
      pressed.contains(LogicalKeyboardKey.shiftLeft) ||
      pressed.contains(LogicalKeyboardKey.shiftRight);
  if (hasModifier) return KeyEventResult.ignored;

  if (!shouldHandleDesktopBackspaceNavigation(
    canGoBack: canGoBack,
    primaryFocus: primaryFocus,
  )) {
    return KeyEventResult.ignored;
  }

  onBack();
  return KeyEventResult.handled;
}

@visibleForTesting
bool shouldHandleDesktopBackspaceNavigation({
  required bool canGoBack,
  required FocusNode? primaryFocus,
}) {
  if (!canGoBack) return false;
  return !focusIsEditingText(primaryFocus);
}

@visibleForTesting
bool isReservedDesktopGlobalSearchShortcut(ShortcutActivator activator) {
  return activator ==
          const SingleActivator(LogicalKeyboardKey.keyF, meta: true) ||
      activator ==
          const SingleActivator(LogicalKeyboardKey.keyF, control: true);
}

class _OpenSitePageIntent extends Intent {
  const _OpenSitePageIntent(this.page);
  final SitePage page;
}

class _ToggleSidebarIntent extends Intent {
  const _ToggleSidebarIntent();
}

class _ImportPgnIntent extends Intent {
  const _ImportPgnIntent();
}

class _PastePgnIntent extends Intent {
  const _PastePgnIntent();
}

class _CloseTabIntent extends Intent {
  const _CloseTabIntent();
}

class _NewTabIntent extends Intent {
  const _NewTabIntent();
}

class _SwitchLastTabIntent extends Intent {
  const _SwitchLastTabIntent();
}

class _NextTabIntent extends Intent {
  const _NextTabIntent();
}

class _PreviousTabIntent extends Intent {
  const _PreviousTabIntent();
}

class _BoardShortcutIntent extends Intent {
  const _BoardShortcutIntent(this.action);

  final BoardActionKey action;
}
