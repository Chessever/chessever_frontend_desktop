import 'package:chessever/desktop/widgets/drag_escape.dart';
import 'package:chessever/utils/event_dates.dart';
import 'package:chessever/desktop/widgets/page_scaffold.dart';
import 'package:chessever/web/web_analytics.dart';
import 'package:chessever/desktop/auth/web_account.dart';
import 'package:chessever/desktop/auth/desktop_guest_upgrade_dialog.dart'
    show WebAccountSignInPane;
import 'package:chessever/desktop/widgets/desktop_toolbar_metrics.dart';
import 'package:chessever/desktop/widgets/collapsed_header_bar.dart';
import 'package:chessever/desktop/widgets/collapsing_header.dart';
import 'package:chessever/desktop/widgets/desktop_compact_player_identity.dart';
import 'package:chessever/desktop/widgets/desktop_scroll_controller.dart';
import 'package:chessever/desktop/auth/web_pgn_access.dart';
import 'package:chessever/desktop/auth/web_prep_source_access.dart';
import 'package:chessever/desktop/widgets/web_prep_source_access_gate.dart';
import '../services/converted_database_names.dart';
import 'package:chessever/desktop/state/library_destination.dart';
import 'package:chessever/desktop/services/board_opening_metadata.dart';
import 'package:chessever/desktop/services/shared_books.dart';
import 'package:chessever/desktop/services/library_book_publication.dart';
import 'package:chessever/desktop/services/desktop_env.dart';
import 'package:chessever/desktop/widgets/bucketed_layout_builder.dart';
import 'package:chessever/widgets/persistent_tab_state.dart';
import 'package:chessever/desktop/widgets/library/library_book_dialog.dart';
import 'package:chessever/desktop/widgets/library/shared_book_dialogs.dart';
import 'package:chessever/desktop/services/local_pgn_source.dart';
import 'dart:async';
import 'package:desktop_multi_window/desktop_multi_window.dart';
import 'package:chessever/desktop/services/local_pgn_rename.dart';
import 'package:chessever/desktop/services/local_raw_pgn_catalog.dart';
import 'package:chessever/desktop/services/operation_cancellation.dart';
import 'package:chessever/desktop/widgets/library/local_database_rename_dialog.dart';

import 'package:chessever/desktop/auth/desktop_access_admission.dart';
import 'package:chessever/desktop/auth/desktop_access_context.dart';
import 'package:chessever/desktop/auth/desktop_access_providers.dart';
import 'package:chessever/desktop/auth/desktop_collection_game_access.dart';
import 'package:chessever/desktop/auth/desktop_past_event_access.dart';
import 'package:chessever/desktop/widgets/collections/collection_preview_access_gate.dart';
import 'dart:io' as io;
import 'dart:math' as math;

import 'package:chessground/chessground.dart' as cg;
import 'package:collection/collection.dart';
import 'package:dartchess/dartchess.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:chessever/utils/svg_asset.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:forui/forui.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:motor/motor.dart';
import 'package:path/path.dart' as p;

import 'package:chessever/providers/board_settings_provider_new.dart';

import 'package:chessever/desktop/services/desktop_game_library_saver.dart';
import 'package:chessever/desktop/services/desktop_board_window_service.dart';
import 'package:chessever/desktop/services/desktop_share_actions.dart';
import 'package:chessever/desktop/services/board_tab_pgn_resolver.dart';
import 'package:chessever/desktop/services/error_reporter.dart';
import 'package:chessever/desktop/services/library_folder_create_guard.dart';
import 'package:chessever/desktop/services/library_pgn_export.dart';
import 'package:chessever/desktop/services/library_quick_import.dart';
import 'package:chessever/desktop/services/local_chess_diagnostics.dart';
import 'package:chessever/desktop/services/local_chess_drop_zone.dart';
import 'package:chessever/desktop/services/local_chess_database_repository.dart';
import 'package:chessever/desktop/services/local_chess_game_filter.dart';
import 'package:chessever/desktop/services/local_player_enrichment_service.dart';
import 'package:chessever/desktop/services/local_chess_file_scanner.dart';
import 'package:chessever/desktop/services/local_source_deletion.dart';
import 'package:chessever/desktop/services/library_pgn_import_picker.dart';
import 'package:chessever/desktop/services/player_opening_tree_builder.dart';
import 'package:chessever/desktop/state/active_board_game.dart';
import 'package:chessever/desktop/state/active_database_workspace_paste.dart';
import 'package:chessever/desktop/state/active_player.dart';
import 'package:chessever/desktop/state/cloud_library_refresh.dart';
import 'package:chessever/desktop/state/database_game_search.dart';
import 'package:chessever/screens/gamebase/models/gamebase_player.dart';
import 'package:chessever/screens/library/providers/library_cloud_changes_provider.dart';
import 'package:chessever/desktop/state/desktop_tabs.dart';
import 'package:chessever/desktop/state/library_import_buffer.dart';
import 'package:chessever/desktop/state/local_chess_library.dart';
import 'package:chessever/desktop/state/local_library_registry.dart';
import 'package:chessever/desktop/state/my_databases_focus.dart';
import 'package:chessever/desktop/state/my_likes_provider.dart';
import 'package:chessever/desktop/state/player_workspace.dart';
import 'package:chessever/desktop/state/tournament_games.dart';
import 'package:chessever/desktop/utils/library_multi_select.dart';
import 'package:chessever/desktop/utils/library_folder_tree.dart';
import 'package:chessever/repository/freemium/freemium_quota.dart';
import 'package:chessever/utils/freemium_quota_guard.dart';
import 'package:chessever/desktop/widgets/cursor_mode.dart';
import 'package:chessever/desktop/widgets/deferred_pointer_state.dart';
import 'package:chessever/desktop/widgets/desktop_context_menu.dart';
import 'package:chessever/desktop/widgets/library/my_likes/my_likes_view.dart';
import 'package:chessever/desktop/widgets/desktop_dialog.dart';
import 'package:chessever/desktop/widgets/desktop_dialog_button.dart';
import 'package:chessever/desktop/widgets/library/phone_library_heart.dart';
import 'package:chessever/desktop/shell/compact_web_layout.dart';
import 'package:chessever/desktop/shell/phone_web_home.dart';
import 'package:chessever/desktop/events/phone_event_header.dart';
import 'package:chessever/desktop/widgets/phone_discovery.dart';
import 'package:chessever/desktop/widgets/desktop_tappable.dart';
import 'package:chessever/desktop/widgets/library/phone_library_game_card.dart';
import 'package:chessever/desktop/widgets/desktop_game_filter_dialog.dart';
import 'package:chessever/widgets/game_filter/game_filter_model.dart';
import 'package:chessever/screens/library/utils/saved_analysis_converters.dart'
    show savedAnalysisToCardGame;
import 'package:chessever/screens/chessboard/models/like_tag.dart';
import 'package:chessever/desktop/widgets/desktop_game_card.dart';

import 'package:chessever/desktop/widgets/desktop_header_action_button.dart';
import 'package:chessever/desktop/widgets/desktop_header_icon_button.dart'
    as library_ui;
import 'package:chessever/desktop/widgets/desktop_search_field.dart';
import 'package:chessever/desktop/widgets/desktop_tooltip.dart';
import 'package:chessever/desktop/widgets/desktop_toast.dart';
import 'package:chessever/desktop/widgets/desktop_toolbar_pill_button.dart';
import 'package:chessever/desktop/widgets/list_keyboard_scroll.dart';
import 'package:chessever/desktop/widgets/game_card_data.dart';
import 'package:chessever/desktop/widgets/game_tab_drag_payload.dart';
import 'package:chessever/desktop/widgets/notation_ladder_view.dart';
import 'package:chessever/desktop/widgets/notation_opening_panel.dart'
    show BoardMoveNavigationStrip;
import 'package:chessever/desktop/widgets/library/database_game_search_controls.dart';
import 'package:chessever/desktop/widgets/library/folder_drop_target.dart';
import 'package:chessever/desktop/widgets/library/library_actions_toolbar.dart';
import 'package:chessever/desktop/widgets/library/library_chrome_bar.dart';
import 'package:chessever/desktop/widgets/library/library_cloud_rows.dart';
import 'package:chessever/desktop/widgets/library/local_database_show_in_folder.dart';
import 'package:chessever/desktop/widgets/library/library_folder_context_menu.dart';
import 'package:chessever/desktop/widgets/library/library_folder_dialogs.dart';
import 'package:chessever/desktop/widgets/library/library_publish_button.dart';
import 'package:chessever/desktop/widgets/library/library_game_context_menu.dart';
import 'package:chessever/desktop/widgets/library/library_game_dialogs.dart';
import 'package:chessever/desktop/widgets/library/library_global_search_fallback.dart';
import 'package:chessever/desktop/widgets/library/library_database_drag_payload.dart';
import 'package:chessever/desktop/widgets/library/library_save_to_folder_dialog.dart';
import 'package:chessever/desktop/widgets/library/library_catalog_row.dart';
import 'package:chessever/desktop/widgets/library/library_new_menu.dart';
import 'package:chessever/desktop/widgets/library/library_pinned_card.dart';
import 'package:chessever/desktop/widgets/library/library_table_row_style.dart';
export 'package:chessever/desktop/widgets/library/library_table_row_style.dart'
    show librarySelectedRowDecoration;
import 'package:chessever/desktop/widgets/library/local_chess_files_view.dart';
import 'package:chessever/desktop/widgets/library/local_game_player_cell.dart';

import 'package:chessever/desktop/widgets/library/library_pgn_preview_panel.dart';
import 'package:chessever/desktop/widgets/library/twic_filter_dialog.dart';
import 'package:chessever/desktop/widgets/motion_card.dart';
import 'package:chessever/desktop/widgets/new_tab_modifier.dart';

import 'package:chessever/desktop/widgets/resizable_split_view.dart';
import 'package:chessever/desktop/widgets/spring_scroll_physics.dart';
import 'package:chessever/desktop/widgets/spring_tokens.dart';
import 'package:chessever/desktop/widgets/table_display_value.dart';
import 'package:chessever/repository/library/library_repository.dart';
import 'package:chessever/repository/library/models/library_folder.dart';
import 'package:chessever/repository/library/models/saved_analysis.dart';
import 'package:chessever/repository/gamebase/gamebase_repository.dart';
import 'package:chessever/repository/supabase/game/game_repository.dart';
import 'package:chessever/desktop/utils/notation_vertical_navigation.dart';
import 'package:chessever/screens/chessboard/analysis/chess_game.dart';
import 'package:chessever/screens/chessboard/analysis/chess_game_navigator.dart';
import 'package:chessever/screens/chessboard/notation/notation_tree.dart';
import 'package:chessever/screens/chessboard/utils/pgn_external_compat.dart';
import 'package:chessever/screens/library/providers/gamebase_database_games_provider.dart';
import 'package:chessever/screens/library/providers/gamebase_filter_provider.dart';
import 'package:chessever/screens/library/providers/library_folders_provider.dart';
import 'package:chessever/screens/library/providers/twic_event_aggregates_provider.dart';
import 'package:chessever/screens/library/utils/gamebase_pgn_builder.dart';
import 'package:chessever/screens/library/widgets/library_gamebase_filter_dialog.dart'
    show GamebaseFilter;
import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:chessever/utils/audio_player_service.dart';
import 'package:chessever/utils/number_format_utils.dart';
import 'package:chessever/utils/pgn_multi_parser.dart';
import 'package:chessever/utils/host_platform.dart';
import 'package:chessever/desktop/widgets/desktop_spinner.dart';
import 'package:chessever/desktop/widgets/desktop_linear_progress.dart';
import '../widgets/motion_translate.dart';

part 'desktop_library_home.dart';
part 'phone_library.dart';
part 'phone_library_games.dart';
part 'phone_library_master.dart';

/// Desktop library: complete cloud navigation in the rail plus a mixed local
/// and selected-cloud working catalog on Library Home.
///
/// The redesign collapses what was previously two stacked search fields and
/// a tall folder header with inline buttons into a single search inside the
/// content pane, a richer folder card header, and a sortable table view as
/// the default. The folder rail is now sectioned (My folders / Subscribed)
/// like a desktop mail client so the read-only "books" don't visually
/// compete with the user's own folders.
///
/// All cross-platform contracts (`LibraryRepository`, `libraryFoldersStreamProvider`,
/// PGN parsing) are reused unchanged so anything saved here remains visible
/// to the mobile build and vice-versa.
class LibraryPane extends HookConsumerWidget {
  const LibraryPane({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final visitor = ref.watch(webVisitorProvider);
    const empty = AsyncValue.data(<LibraryFolder>[]);
    final foldersAsync =
        visitor ? empty : ref.watch(libraryFoldersStreamProvider);
    final subscribedAsync =
        visitor ? empty : ref.watch(subscribedBooksProvider);
    // The Likes collection is its own destination with its own access policy
    // (the seven-day window), so it never appears as a generic cloud folder,
    // database tile or preview. Identified by flag, never by name.
    final ownedFolders = useMemoized(
      () => <LibraryFolder>[
        for (final folder
            in foldersAsync.valueOrNull ?? const <LibraryFolder>[])
          if (!folder.isLikedGames) folder,
      ],
      [foldersAsync.valueOrNull],
    );
    final subscribedFolders =
        subscribedAsync.valueOrNull ?? const <LibraryFolder>[];

    final ownedSorted = useMemoized(() => _hierarchical(ownedFolders), [
      ownedFolders,
    ]);
    final subscribedSorted = useMemoized(
      () => _hierarchical(subscribedFolders),
      [subscribedFolders],
    );
    // The synthetic TWIC database is part of the complete cloud navigator and
    // is not part of any user-owned/subscribed list.
    final allFolders = useMemoized(
      () => [kTwicFolder, ...ownedSorted, ...subscribedSorted],
      [ownedSorted, subscribedSorted],
    );

    // The rail and the catalog must agree on legacy folders whose icon
    // predates node_type. Keep one count snapshot across navigation changes.
    final cloudRevision = ref.watch(libraryCloudRevisionProvider);
    final cloudCountsAsync = useFuture(
      useMemoized(
        () async {
          final repo = ref.read(libraryRepositoryProvider);
          final entries = <String, int>{};
          // A missing aggregate must not suppress the counts of personal games.
          try {
            entries[kTwicBookId] = await ref.read(
              twicDatabaseTotalGamesProvider.future,
            );
          } catch (_) {
            // The master collection can still be opened.
          }
          for (final folder in allFolders.where((f) => f.id != kTwicBookId)) {
            if (!context.mounted) break;
            try {
              entries[folder.id] = await repo.getAnalysisCountInFolder(
                folder.id,
              );
            } catch (_) {
              entries[folder.id] = 0;
            }
          }
          return entries;
        },
        [
          allFolders
              .map((f) => '${f.id}:${f.updatedAt.millisecondsSinceEpoch}')
              .join('|'),
          cloudRevision,
        ],
      ),
    );
    final counts = cloudCountsAsync.data ?? const <String, int>{};
    bool isDatabase(LibraryFolder folder) => libraryFolderIsDatabase(
      folder,
      allFolders,
      gameCount: counts[folder.id],
    );

    // Regular databases a like can be copied or moved into.
    final likesDatabaseTargets = useMemoized(
      () => <LibraryFolder>[
        for (final folder in ownedSorted)
          if (isDatabase(folder)) folder,
      ],
      [ownedSorted, allFolders, counts],
    );

    final import = ref.watch(libraryImportBufferProvider);
    // Only the opened source and its selected path steer this pane. A full
    // watch rebuilt the whole Library on every import progress tick.
    final (localSource, localSelectedPath) = ref.watch(
      localChessLibraryProvider.select(
        (state) => (state.source, state.selectedPath),
      ),
    );
    final mainSplitController = useMemoized(ResizableSplitViewController.new);
    final currentLibraryFolderId = useState<String?>(null);
    final libraryHomeSelected = useState(true);
    final recent = useState(false);
    final libraryHomeRevision = useState(0);
    final selectedFolderId = useState<String?>(null);
    final selectedLocalPath = useState<String?>(null);
    final localFullViewPath = useState<String?>(null);
    // A fresh catalog has no implicit selection. Starting a preview is an
    // explicit action and must not fetch the master database on every visit.
    useEffect(() {
      syncLibraryLocalSelection(
        localState: ref.read(localChessLibraryProvider),
        currentSelectedLocalPath: selectedLocalPath.value,
        selectLocalPath: (path) => selectedLocalPath.value = path,
        clearFolderSelection: () => selectedFolderId.value = null,
        hasImportPreview: ref.read(libraryImportBufferProvider) != null,
        clearImportPreview:
            () => ref.read(libraryImportBufferProvider.notifier).clear(),
      );
      return null;
    }, [localSource, localSelectedPath]);

    void activateLocalPath(String path) {
      selectedLocalPath.value = path;
      selectedFolderId.value = null;
      localFullViewPath.value = null;
      if (ref.read(libraryImportBufferProvider) != null) {
        ref.read(libraryImportBufferProvider.notifier).clear();
      }
    }

    Future<void> openClipboardPgnDatabase() async {
      if (!await ensureWebPgnAccess(context, importing: true) ||
          !context.mounted) {
        return;
      }
      try {
        final clipboard = await Clipboard.getData(Clipboard.kTextPlain);
        if (!context.mounted) return;
        final rawPgn = clipboard?.text;
        if (rawPgn == null || rawPgn.trim().isEmpty) {
          if (context.mounted) {
            showDesktopToast(
              context,
              'Clipboard is empty — copy a PGN first.',
              error: true,
            );
          }
          return;
        }

        final parsed = await parsePgnsToChessGamesAsync(rawPgn);
        if (!context.mounted) return;
        if (parsed.isEmpty) {
          if (context.mounted) {
            showDesktopToast(
              context,
              'Clipboard does not contain a valid PGN.',
              error: true,
            );
          }
          return;
        }

        final directory = io.Directory(
          p.join(io.Directory.systemTemp.path, 'chessever_clipboard_databases'),
        );
        await directory.create(recursive: true);
        if (!context.mounted) return;
        final file = io.File(
          p.join(
            directory.path,
            'clipboard_${DateTime.now().microsecondsSinceEpoch}.pgn',
          ),
        );
        await file.writeAsString(rawPgn, flush: true);
        if (!context.mounted) return;

        openDatabaseWorkspaceTab(
          ref,
          DatabaseWorkspaceArgs.local(
            localPath: file.path,
            title: 'Clipboard PGN',
          ),
        );
      } catch (error, stackTrace) {
        ErrorReporter.report(
          error,
          stackTrace: stackTrace,
          tag: 'library.open_clipboard_database',
        );
        if (context.mounted) {
          showDesktopToast(
            context,
            'Could not open the clipboard PGN.',
            error: true,
          );
        }
      }
    }

    void openLocalFullView(String path) {
      selectedLocalPath.value = path;
      selectedFolderId.value = null;
      localFullViewPath.value = null;
      ref.read(localChessLibraryProvider.notifier).selectPath(path);
      if (ref.read(libraryImportBufferProvider) != null) {
        ref.read(libraryImportBufferProvider.notifier).clear();
      }
      final source = ref.read(localChessLibraryProvider).source;
      final workspacePath = localDatabaseWorkspacePath(source, path);
      openDatabaseWorkspaceTab(
        ref,
        DatabaseWorkspaceArgs.local(
          localPath: workspacePath,
          title: localDatabaseWorkspaceTitle(source, workspacePath),
        ),
      );
      unawaited(
        ref
            .read(myDatabasesFocusProvider.notifier)
            .recordSuccessfulOpen(libraryLocalDatabasePinKey(path))
            .catchError((Object error) {
              if (kDebugMode) {
                debugPrint('Library Home local recency persist failed: $error');
              }
            }),
      );
    }

    void openCloudDatabase(LibraryFolder folder) {
      if (folder.id == kTwicBookId) {
        openDatabaseWorkspaceTab(ref, const DatabaseWorkspaceArgs.twic());
      } else {
        openDatabaseWorkspaceTab(
          ref,
          DatabaseWorkspaceArgs.folder(
            folderId: folder.id,
            title: folder.name,
            isSubscribed: folder.isSubscribed,
          ),
        );
      }
      unawaited(
        ref
            .read(myDatabasesFocusProvider.notifier)
            .recordSuccessfulOpen(libraryCloudDatabasePinKey(folder.id))
            .catchError((Object error) {
              if (kDebugMode) {
                debugPrint('Library Home cloud recency persist failed: $error');
              }
            }),
      );
    }

    void selectCloudFolder(LibraryFolder folder) {
      selectedFolderId.value = folder.id;
      selectedLocalPath.value = null;
      localFullViewPath.value = null;
      if (ref.read(libraryImportBufferProvider) != null) {
        ref.read(libraryImportBufferProvider.notifier).clear();
      }
    }

    void enterCloudFolder(LibraryFolder folder) {
      if (folder.id == kTwicBookId || isDatabase(folder)) {
        openCloudDatabase(folder);
        return;
      }
      recent.value = false;
      libraryHomeSelected.value = false;
      currentLibraryFolderId.value = folder.id;
      selectCloudFolder(folder);
    }

    void navigateToLibraryFolder(String? folderId) {
      libraryHomeSelected.value = folderId == null;
      currentLibraryFolderId.value = folderId;
      recent.value = false;
      selectedFolderId.value = folderId;
      selectedLocalPath.value = null;
      localFullViewPath.value = null;
      if (ref.read(libraryImportBufferProvider) != null) {
        ref.read(libraryImportBufferProvider.notifier).clear();
      }
    }

    // A link or the community heart enters My Likes from outside Library.
    // In that case the shell owns Back, just as it does for other deep links.
    final externalLikes = useState(false);
    final requestedDestination = ref.watch(libraryDestinationRequestProvider);
    useEffect(() {
      if (requestedDestination == null) return null;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!context.mounted ||
            ref.read(libraryDestinationRequestProvider) !=
                requestedDestination) {
          return;
        }
        navigateToLibraryFolder(null);
        externalLikes.value = requestedDestination.$2 == kMyLikesDestinationId;
        if (requestedDestination.$2 == null) {
          libraryHomeRevision.value++;
        } else {
          libraryHomeSelected.value = false;
          selectedFolderId.value = requestedDestination.$2;
        }
        ref.read(libraryDestinationRequestProvider.notifier).state = null;
      });
      return null;
    }, [requestedDestination]);

    Future<void> importLocalPgnFiles() async {
      if (!await ensureWebPgnAccess(context, importing: true) ||
          !context.mounted) {
        return;
      }
      final List<String>? paths;
      try {
        paths = await pickLibraryPgnDatabasePathsWithRecovery(context);
      } catch (error) {
        if (context.mounted) {
          showDesktopToast(
            context,
            localChessOpenErrorMessage(error),
            error: true,
          );
        }
        return;
      }
      if (paths == null) return;
      if (!context.mounted) return;

      showDesktopToast(
        context,
        paths.length == 1
            ? 'Importing chess file…'
            : 'Importing ${paths.length} chess files…',
      );

      final path = await openLibraryPgnDatabasePaths(ref, paths);
      if (!context.mounted) return;
      if (path != null) {
        WebEvent.pgnImport.track(WebPlacement.library);
        openLocalFullView(path);
        return;
      }

      final error = ref.read(localChessLibraryProvider).error?.trim();
      if (error != null && error.isNotEmpty) {
        showDesktopToast(context, error, error: true);
      }
    }

    /// PGN files into a new cloud database of the open folder. The name is
    /// the file's until the reader changes it.
    Future<void> importIntoCurrentFolder() async {
      if (!await ensureWebPgnAccess(context, importing: true) ||
          !context.mounted) {
        return;
      }
      final paths = await _pickPgnsForCloud(context);
      if (paths == null || !context.mounted) return;
      final database = await _onCreateFolder(
        context: context,
        ref: ref,
        folders: allFolders,
        lockedParent: libraryCurrentChildCreateParent(
          currentLibraryFolderId.value,
          allFolders,
        ),
        kind: LibraryFolderCreateKind.database,
        suggestedName: p.basenameWithoutExtension(paths.first),
      );
      if (database == null || !context.mounted) return;
      final saved = await quickImportPathsToFolder(
        context: context,
        ref: ref,
        folder: database,
        paths: paths,
      );
      if (saved > 0 && context.mounted) openCloudDatabase(database);
    }

    Future<void> addDatabaseDragShortcut(
      LibraryDatabaseDragPayload payload,
    ) async {
      if (payload.localPath != null) {
        final registered = await ref
            .read(localLibraryRegistryProvider.notifier)
            .register(payload.localPath!);
        final opened = await ref
            .read(localChessLibraryProvider.notifier)
            .openPaths(<String>[registered], sourceLabel: payload.title);
        if (opened && context.mounted) openLocalFullView(registered);
        return;
      }

      final folderId = payload.folderId;
      if (folderId == null) return;
      final folder = allFolders.firstWhereOrNull((f) => f.id == folderId);
      if (folder != null) {
        selectedFolderId.value = folder.id;
        selectedLocalPath.value = null;
        localFullViewPath.value = null;
      }
    }

    final arbiter = useMemoized(LibraryDropArbiter.new);

    Future<void> handleOuterDrop(List<String> paths) async {
      // desktop_drop sends onDragDone to nested and outer targets for the same
      // OS drop. Give the nested FolderDropTarget/body target a short window
      // to claim the drop before the outer fallback opens a local browse flow.
      await Future<void>.delayed(const Duration(milliseconds: 50));
      if (arbiter.consumeClaim()) return;

      // No inner target claimed the drop. The safe default for large PGNs is
      // local-database open; folder import remains available on folder targets.
      final opened = await ref
          .read(localChessLibraryProvider.notifier)
          .openPaths(
            paths,
            sourceLabel: localChessDatabaseDisplayNameForPaths(paths),
          );
      if (!context.mounted) return;
      if (!opened) {
        final error = ref.read(localChessLibraryProvider).error;
        if (error != null) showDesktopToast(context, error, error: true);
        return;
      }
      final path = ref.read(localChessLibraryProvider).selectedPath;
      if (path != null) openLocalFullView(path);
    }

    // Read without a MediaQuery dependency, as the board pane does: it only
    // picks the starting layout. A phone-width window starts with the
    // folder rail closed so the databases get the width.
    final narrowWindow =
        (context.getInheritedWidgetOfExactType<MediaQuery>()?.data.size.width ??
            double.infinity) <
        700;
    final compact = isCompactWebLayout(context);

    final content =
        import != null
            ? LibraryPgnPreviewPanel(buffer: import)
            : localFullViewPath.value != null
            ? LocalChessFilesView(
              selectedPath: localFullViewPath.value!,
              onSelectPath: openLocalFullView,
            )
            : selectedFolderId.value == kMyLikesDestinationId
            ? visitor
                ? const WebAccountSignInPane(
                  action: 'see your liked games',
                  gate: VisitorGateAction.myLikes,
                  child: SizedBox.shrink(),
                )
                : MyLikesView(
                  databaseTargets: likesDatabaseTargets,
                  onPhoneBack:
                      externalLikes.value
                          ? null
                          : () => navigateToLibraryFolder(null),
                  onOpen:
                      (analysis, openable, {newWindow = false}) =>
                          openLibraryLikedAnalysis(
                            ref,
                            analysis,
                            openable: openable,
                            newWindow: newWindow,
                          ),
                )
            : _MyDatabasesHomeView(
              onMyLikes: () {
                externalLikes.value = false;
                libraryHomeSelected.value = false;
                selectedFolderId.value = kMyLikesDestinationId;
                selectedLocalPath.value = null;
              },
              key: ValueKey(libraryHomeRevision.value),
              cloudCountsAsync: cloudCountsAsync,
              recent: recent.value,
              folders: allFolders,
              cloudCatalogReady:
                  !foldersAsync.isLoading &&
                  foldersAsync.asData != null &&
                  !subscribedAsync.isLoading &&
                  subscribedAsync.asData != null,
              onPastePgn: () {
                unawaited(openClipboardPgnDatabase());
              },
              currentFolderId: currentLibraryFolderId.value,
              selectedFolderId: selectedFolderId.value,
              selectedLocalPath: selectedLocalPath.value,
              onSelectFolder: selectCloudFolder,
              onOpenFolder: enterCloudFolder,
              onOpenDatabase: openCloudDatabase,
              onNavigateToFolder: navigateToLibraryFolder,
              onSelectLocalPath: activateLocalPath,
              onOpenLocalPath: openLocalFullView,
              onImportPgnFiles: importLocalPgnFiles,
              onImportIntoFolder: () => unawaited(importIntoCurrentFolder()),
              onDropDatabase: addDatabaseDragShortcut,
              onNewFolder:
                  () => _onCreateFolder(
                    context: context,
                    ref: ref,
                    folders: allFolders,
                    lockedParent: libraryCurrentChildCreateParent(
                      currentLibraryFolderId.value,
                      allFolders,
                    ),
                    kind: LibraryFolderCreateKind.folder,
                  ),
              onNewDatabase:
                  () => _onCreateFolder(
                    context: context,
                    ref: ref,
                    folders: allFolders,
                    lockedParent: libraryCurrentChildCreateParent(
                      currentLibraryFolderId.value,
                      allFolders,
                    ),
                    kind: LibraryFolderCreateKind.database,
                  ),
            );

    return FTheme(
      data: context.chessColors.forui,
      child: Container(
        color: context.chessColors.background,
        child: LibraryDropArbiterScope(
          arbiter: arbiter,
          child: LocalChessDropZone(
            onChessPathsDropped: handleOuterDrop,
            child:
                compact
                    ? content
                    : ResizableSplitView(
                      axis: Axis.horizontal,
                      storageKey: 'library_pane.main',
                      controller: mainSplitController,
                      children: [
                        SplitChild(
                          minSize: 200,
                          maxSize: 360,
                          initialWeight: 0.16,
                          label: 'Cloud Library',
                          collapsedIcon: Icons.view_sidebar_outlined,
                          initialCollapsed: narrowWindow,
                          child: _FolderRail(
                            counts: counts,
                            ownedFolders: ownedSorted,
                            subscribedFolders: subscribedSorted,
                            isLoading:
                                foldersAsync.isLoading &&
                                !foldersAsync.hasValue,
                            error: foldersAsync.asError?.error,
                            selectedId:
                                selectedFolderId.value == kMyLikesDestinationId
                                    ? kMyLikesDestinationId
                                    : currentLibraryFolderId.value ??
                                        (libraryHomeSelected.value
                                            ? null
                                            : selectedFolderId.value),
                            selectedLocalPath: selectedLocalPath.value,
                            homeSelected:
                                libraryHomeSelected.value && !recent.value,
                            recent: recent.value,
                            onRecent: () {
                              navigateToLibraryFolder(null);
                              recent.value = true;
                              libraryHomeRevision.value++;
                            },
                            onHome: () {
                              navigateToLibraryFolder(null);
                              // Reset local folder/search/source scope as well as the
                              // parent cloud destination. Keep saved split sizes.
                              libraryHomeRevision.value++;
                            },
                            onSelect: (id) {
                              externalLikes.value = false;
                              final target = allFolders.firstWhereOrNull(
                                (f) => f.id == id,
                              );
                              if (target != null) {
                                if (target.id == kTwicBookId ||
                                    isDatabase(target)) {
                                  openCloudDatabase(target);
                                  return;
                                }
                                enterCloudFolder(target);
                              } else {
                                navigateToLibraryFolder(null);
                                libraryHomeSelected.value = false;
                                selectedFolderId.value = id;
                              }
                              libraryHomeRevision.value++;
                            },
                            onOpen: enterCloudFolder,
                            onAction:
                                (folder, action) => _onFolderAction(
                                  context: context,
                                  ref: ref,
                                  folder: folder,
                                  action: action,
                                  allFolders: allFolders,
                                ),
                            onCollapse: () => mainSplitController.collapse(0),
                          ),
                        ),
                        SplitChild(
                          minSize: 480,
                          initialWeight: 0.80,
                          label: 'Content',
                          dismissible: false,
                          child: content,
                        ),
                      ],
                    ),
          ),
        ),
      ),
    );
  }
}

@visibleForTesting
void syncLibraryLocalSelection({
  required LocalChessLibraryState localState,
  required String? currentSelectedLocalPath,
  required ValueChanged<String> selectLocalPath,
  required VoidCallback clearFolderSelection,
  required bool hasImportPreview,
  required VoidCallback clearImportPreview,
}) {
  final path = localState.selectedPath;
  if (path == null) return;
  if (currentSelectedLocalPath != path) {
    selectLocalPath(path);
    clearFolderSelection();
  }
  if (hasImportPreview) clearImportPreview();
}

final _twicPreviewPgnProvider = FutureProvider.autoDispose
    .family<String?, String>((ref, gameId) async {
      final normalized = gameId.trim();
      if (normalized.isEmpty) return null;

      final resolved = await resolveBoardTabPgn(
        gameId: normalized,
        fetchSupabasePgn:
            (id) => ref.read(gameRepositoryProvider).getGamePgn(id),
        fetchGamebaseGameWithPgn:
            (id) => ref.read(gamebaseRepositoryProvider).getGameWithPgn(id),
      );
      if (!pgnHasMoves(resolved)) return null;
      return resolved!.trim();
    });

({ChessGame? game, bool isLoading}) _watchTwicPreviewGame(
  WidgetRef ref,
  GamesTourModel? selected,
) {
  if (selected == null) return (game: null, isLoading: false);

  // The static teaser is free; fetching the game's PGN is a content action.
  // A free user's selection never starts the fetch.
  final canFetchPgn =
      ref
          .watch(
            desktopAccessDecisionProvider(
              _twicAccessContext.copyWith(action: DesktopAction.fetchPgn),
            ),
          )
          .isAllowed;
  final hasInitialMoves = pgnHasMoves(selected.pgn);
  final hydratedPgnAsync =
      hasInitialMoves || !canFetchPgn
          ? null
          : ref.watch(_twicPreviewPgnProvider(selected.gameId));
  final hydratedPgn = hydratedPgnAsync?.valueOrNull;
  final previewSource =
      pgnHasMoves(hydratedPgn) ? selected.copyWith(pgn: hydratedPgn) : selected;

  return (
    game: _previewChessGameFromTourGame(previewSource),
    isLoading: hydratedPgnAsync?.isLoading ?? false,
  );
}

// =====================================================================
// Cloud Library rail (complete synced cloud collection)
// =====================================================================

class _FolderRail extends StatelessWidget {
  const _FolderRail({
    required this.ownedFolders,
    required this.subscribedFolders,
    required this.isLoading,
    required this.error,
    this.counts = const {},
    required this.selectedId,
    required this.selectedLocalPath,
    required this.onSelect,
    required this.onOpen,
    required this.onAction,
    required this.onCollapse,
    required this.onHome,
    required this.homeSelected,
    this.recent = false,
    this.onRecent,
  });

  final VoidCallback onHome;
  final bool homeSelected;
  final bool recent;
  final VoidCallback? onRecent;
  final List<LibraryFolder> ownedFolders;
  final List<LibraryFolder> subscribedFolders;
  final bool isLoading;
  final Object? error;
  final Map<String, int> counts;
  final String? selectedId;
  final String? selectedLocalPath;
  final ValueChanged<String> onSelect;
  final ValueChanged<LibraryFolder> onOpen;
  final void Function(LibraryFolder folder, LibraryFolderAction action)
  onAction;
  final VoidCallback onCollapse;

  @override
  Widget build(BuildContext context) {
    return Container(
      color: context.chessColors.background,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            height: _kLibraryTopBarHeight,
            decoration: BoxDecoration(
              border: Border(
                bottom: BorderSide(color: context.chessColors.divider),
              ),
            ),
            child: Row(
              children: [
                Expanded(
                  child: FocusableActionDetector(
                    shortcuts: const {
                      SingleActivator(LogicalKeyboardKey.enter):
                          ActivateIntent(),
                      SingleActivator(LogicalKeyboardKey.space):
                          ActivateIntent(),
                    },
                    actions: {
                      ActivateIntent: CallbackAction<ActivateIntent>(
                        onInvoke: (_) {
                          onHome();
                          return null;
                        },
                      ),
                    },
                    child: Semantics(
                      button: true,
                      selected: homeSelected,
                      child: _PinnedSystemFolderRow(
                        label: 'Library Home',
                        icon: Icons.library_books_outlined,
                        selected: homeSelected,
                        onTap: onHome,
                      ),
                    ),
                  ),
                ),
                DesktopHeaderIconButton(
                  icon: Icons.view_sidebar_outlined,
                  tooltip: 'Collapse sidebar',
                  onPress: onCollapse,
                ),
                const SizedBox(width: 8),
              ],
            ),
          ),
          Expanded(child: _body(context)),
        ],
      ),
    );
  }

  Widget _body(BuildContext context) {
    if (isLoading) return const _RailLoading();
    final folders = [kTwicFolder, ...ownedFolders, ...subscribedFolders];
    return DesktopScrollHost(
      child: ListView(
        physics: const DesktopScrollPhysics(),
        padding: const EdgeInsets.symmetric(vertical: 12),
        children: [
          if (error != null) _RailSyncWarning(error: error!),
          if (onRecent != null)
            _PinnedSystemFolderRow(
              label: 'Recent',
              icon: Icons.history_rounded,
              selected: recent,
              onTap: onRecent!,
            ),
          _PinnedSystemFolderRow(
            label: 'My Likes',
            icon: Icons.favorite_border_rounded,
            selected: kMyLikesDestinationId == selectedId,
            onTap: () => onSelect(kMyLikesDestinationId),
          ),
          _PinnedSystemFolderRow(
            label: kTwicFolder.name,
            icon: Icons.public_rounded,
            trailingIcon: Icons.lock_outline_rounded,
            trailingTooltip: 'System database (read-only)',
            selected: !homeSelected && kTwicBookId == selectedId,
            onTap: () => onSelect(kTwicBookId),
          ),
          Padding(
            padding: EdgeInsets.fromLTRB(24, 12, 18, 0),
            child: ColoredBox(
              color: context.chessColors.divider,
              child: SizedBox(height: 1, width: double.infinity),
            ),
          ),
          if (ownedFolders.isNotEmpty) ...[
            const SizedBox(height: 14),
            _RailGroupHeader(
              label: 'Cloud library',
              count: ownedFolders.length,
            ),
            _RailFolderTree(
              counts: counts,
              group: ownedFolders,
              folders: folders,
              selectedId: selectedId,
              onSelect: onSelect,
              onOpen: onOpen,
              onAction: onAction,
            ),
          ] else if (subscribedFolders.isEmpty) ...[
            const SizedBox(height: 14),
            const _RailEmptyHint(),
          ],
          if (subscribedFolders.isNotEmpty) ...[
            const SizedBox(height: 14),
            _RailGroupHeader(
              label: 'Subscribed',
              count: subscribedFolders.length,
            ),
            _RailFolderTree(
              counts: counts,
              group: subscribedFolders,
              folders: folders,
              selectedId: selectedId,
              onSelect: onSelect,
              onOpen: onOpen,
              onAction: onAction,
            ),
          ],
        ],
      ),
    );
  }
}

/// One rail group as a tree: children sit under their parent, indented, and a
/// folder's children show while it is expanded.
///
/// Only this part of the rail reads the saved expansion, so the rail's empty,
/// loading and error states need no provider and rebuild for nothing.
class _RailFolderTree extends ConsumerWidget {
  const _RailFolderTree({
    required this.group,
    required this.folders,
    required this.counts,
    required this.selectedId,
    required this.onSelect,
    required this.onOpen,
    required this.onAction,
  });

  final List<LibraryFolder> group;
  final List<LibraryFolder> folders;
  final Map<String, int> counts;
  final String? selectedId;
  final ValueChanged<String> onSelect;
  final ValueChanged<LibraryFolder> onOpen;
  final void Function(LibraryFolder folder, LibraryFolderAction action)
  onAction;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final expansion = ref.watch(
      myDatabasesFocusProvider.select((state) => state.folderExpansion),
    );
    final byParent = <String?, List<LibraryFolder>>{};
    for (final folder in group) {
      byParent
          .putIfAbsent(folder.parentId, () => <LibraryFolder>[])
          .add(folder);
    }
    final rows = projectLibraryFolderTree<LibraryFolder>(
      roots: libraryFolderTreeRoots(
        items: group,
        keyOf: (folder) => folder.id,
        parentKeyOf: (folder) => folder.parentId,
      ),
      keyOf: (folder) => folder.id,
      childrenOf: (folder) => byParent[folder.id] ?? const <LibraryFolder>[],
      isExpanded: (folder) => expansion['rail:cloud:${folder.id}'] ?? false,
    );
    final tiles = rows.map((row) {
      final folder = row.item;
      final kind = _cloudFolderIconKind(
        folder,
        folders,
        gameCount: counts[folder.id],
      );
      final isFolder = kind == _DatabaseBoardIconKind.folder;
      final key = 'rail:cloud:${folder.id}';
      return _FolderRow(
        key: ValueKey('library-rail:${folder.id}'),
        folder: folder,
        iconKind: kind,
        depth: row.depth,
        expanded:
            isFolder && byParent.containsKey(folder.id) ? row.expanded : null,
        onToggleExpanded:
            isFolder && byParent.containsKey(folder.id)
                ? () =>
                    unawaited(_changeLibraryFolderExpansion(context, ref, key))
                : null,
        onSetExpanded:
            isFolder && byParent.containsKey(folder.id)
                ? (value) => unawaited(
                  _changeLibraryFolderExpansion(
                    context,
                    ref,
                    key,
                    expanded: value,
                  ),
                )
                : null,
        selected: folder.id == selectedId,
        onTap: () => onSelect(folder.id),
        onOpen: () => onOpen(folder),
        onAction: (action) => onAction(folder, action),
      );
    });
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: tiles.toList(growable: false),
    );
  }
}

@visibleForTesting
Widget buildLibraryFolderRailForTest({
  List<LibraryFolder> ownedFolders = const <LibraryFolder>[],
  List<LibraryFolder> subscribedFolders = const <LibraryFolder>[],
  bool isLoading = false,
  Object? error,
  String? selectedId,
  String? selectedLocalPath,
  bool homeSelected = true,
  VoidCallback? onHome,
}) {
  return SizedBox(
    width: 260,
    height: 420,
    child: _FolderRail(
      ownedFolders: ownedFolders,
      subscribedFolders: subscribedFolders,
      isLoading: isLoading,
      error: error,
      selectedId: selectedId,
      selectedLocalPath: selectedLocalPath,
      homeSelected: homeSelected,
      onHome: onHome ?? () {},
      onSelect: (_) {},
      onOpen: (_) {},
      onAction: (_, _) {},
      onCollapse: () {},
    ),
  );
}

class _RailHeader extends StatelessWidget {
  const _RailHeader({required this.onCollapse, this.title = 'Cloud Library'});

  final VoidCallback onCollapse;
  final String title;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 42,
      padding: const EdgeInsets.fromLTRB(24, 8, 8, 6),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: context.chessColors.divider)),
      ),
      child: Row(
        children: [
          Icon(
            Icons.view_sidebar_outlined,
            color: context.chessColors.muted,
            size: 16,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              title,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: context.chessColors.secondary,
                fontSize: 12,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          DesktopTooltip(
            message: 'Collapse sidebar',
            child: FButton.icon(
              style: FButtonStyle.ghost(),
              onPress: onCollapse,
              child: const Icon(Icons.close_rounded, size: 16),
            ),
          ),
        ],
      ),
    );
  }
}

/// Rail row for a pinned system destination (TWIC, My Likes). No right-click
/// menu: neither is deletable or renamable.
class _PinnedSystemFolderRow extends StatefulWidget {
  const _PinnedSystemFolderRow({
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
    this.onOpen,
    this.trailingIcon,
    this.trailingTooltip,
    this.leading,
    this.trailingLabel,
  });
  final String label;
  final IconData icon;
  final IconData? trailingIcon;
  final String? trailingTooltip;

  /// Drawn in place of [icon] (an author's photo, say).
  final Widget? leading;

  /// A quiet count at the row's end.
  final String? trailingLabel;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback? onOpen;

  @override
  State<_PinnedSystemFolderRow> createState() => _PinnedSystemFolderRowState();
}

class _PinnedSystemFolderRowState extends State<_PinnedSystemFolderRow>
    with DeferredPointerStateMixin<_PinnedSystemFolderRow> {
  bool _hovered = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final fg =
        widget.selected
            ? context.chessColors.accent
            : (_hovered
                ? context.chessColors.foreground
                : context.chessColors.secondary);
    final bg =
        widget.selected
            ? context.chessColors.accent.withValues(alpha: 0.12)
            : (_hovered ? context.chessColors.hover : Colors.transparent);
    final nudgeX = _pressed ? -1.5 : (_hovered ? 3.0 : 0.0);
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 1, 8, 1),
      child: ClickCursor(
        child: MouseRegion(
          onEnter: (_) => setStateAfterPointerEvent(() => _hovered = true),
          onExit:
              (_) => setStateAfterPointerEvent(() {
                _hovered = false;
                _pressed = false;
              }),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: widget.onTap,
            onDoubleTap: widget.onOpen,
            onTapDown: (_) => setStateAfterPointerEvent(() => _pressed = true),
            onTapUp: (_) => setStateAfterPointerEvent(() => _pressed = false),
            onTapCancel:
                () => setStateAfterPointerEvent(() => _pressed = false),
            child: AnimatedContainer(
              duration: _kLibraryHoverColorDuration,
              curve: _kLibraryHoverColorCurve,
              padding: const EdgeInsets.fromLTRB(16, 8, 10, 8),
              decoration: BoxDecoration(
                color: bg,
                borderRadius: BorderRadius.circular(6),
                border: Border.all(
                  color:
                      widget.selected
                          ? context.chessColors.accent.withValues(alpha: 0.45)
                          : Colors.transparent,
                ),
              ),
              child: SingleMotionBuilder(
                value: nudgeX,
                motion: _pressed ? DesktopMotion.tap : DesktopMotion.hover,
                builder:
                    (context, x, child) =>
                        MotionTranslate(offset: Offset(x, 0), child: child),
                // The label/icon colour eases on the fill's timeline instead
                // of snapping beside a fading background.
                child: _EasedColor(
                  color: fg,
                  builder:
                      (context, fg, _) => Row(
                        children: [
                          widget.leading ??
                              Icon(widget.icon, size: 14, color: fg),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              widget.label,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: fg,
                                fontSize: 13,
                                fontWeight:
                                    widget.selected
                                        ? FontWeight.w600
                                        : FontWeight.w500,
                              ),
                            ),
                          ),
                          if (widget.trailingLabel != null) ...[
                            const SizedBox(width: 8),
                            Text(
                              widget.trailingLabel!,
                              style: TextStyle(
                                color: context.chessColors.muted.withValues(
                                  alpha: 0.85,
                                ),
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                          ],
                          if (widget.trailingIcon != null)
                            DesktopTooltip(
                              message: widget.trailingTooltip ?? '',
                              child: Icon(
                                widget.trailingIcon,
                                size: 11,
                                color: context.chessColors.muted,
                              ),
                            ),
                        ],
                      ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _RailEmptyHint extends StatelessWidget {
  const _RailEmptyHint();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'YOUR FOLDERS',
            style: TextStyle(
              color: context.chessColors.muted,
              fontSize: 10,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.7,
            ),
          ),
          SizedBox(height: 6),
          Text(
            'Create a cloud folder or database from Library Home.',
            style: TextStyle(
              color: context.chessColors.secondary,
              fontSize: 12,
              height: 1.4,
            ),
          ),
        ],
      ),
    );
  }
}

class _RailGroupHeader extends StatelessWidget {
  const _RailGroupHeader({required this.label, required this.count});

  final String label;
  final int count;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 4, 18, 6),
      child: Row(
        children: [
          Text(
            label.toUpperCase(),
            style: TextStyle(
              color: context.chessColors.secondary,
              fontSize: 10,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.7,
            ),
          ),
          const SizedBox(width: 8),
          Text(
            '$count',
            style: TextStyle(
              color: context.chessColors.secondary,
              fontSize: 10,
              fontWeight: FontWeight.w600,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}

class _RailLoading extends StatelessWidget {
  const _RailLoading();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: SizedBox(
        width: 16,
        height: 16,
        child: DesktopSpinner(
          strokeWidth: 2,
          valueColor: AlwaysStoppedAnimation(context.chessColors.accent),
        ),
      ),
    );
  }
}

class _RailSyncWarning extends StatelessWidget {
  const _RailSyncWarning({required this.error});

  final Object error;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 2, 14, 12),
      child: Container(
        padding: const EdgeInsets.fromLTRB(10, 9, 10, 10),
        decoration: BoxDecoration(
          color: context.chessColors.hover.withValues(alpha: 0.65),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: const Color(0xFFFFC857).withValues(alpha: 0.26),
          ),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: EdgeInsets.only(top: 1),
              child: Icon(
                Icons.cloud_off_rounded,
                size: 14,
                color:
                    context.chessColors.isLight
                        ? context.chessColors.warning
                        : const Color(0xFFFFC857),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Cloud folders unavailable',
                    style: TextStyle(
                      color: context.chessColors.foreground,
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    libraryFolderSyncErrorMessage(error),
                    style: TextStyle(
                      color: context.chessColors.secondary,
                      fontSize: 11,
                      height: 1.25,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

@visibleForTesting
String libraryFolderSyncErrorMessage(Object error) {
  final message = error.toString().toLowerCase();
  if (message.contains('realtimesubscribestatus.timedout') ||
      message.contains('timedout') ||
      message.contains('timed out')) {
    return 'Sync timed out. Local databases are still available.';
  }
  if (message.contains('not authenticated') ||
      message.contains('sign in') ||
      message.contains('signin')) {
    return 'Sign in to sync cloud folders. Local databases are still available.';
  }
  return 'Cloud sync is unavailable. Local databases are still available.';
}

class _FolderRow extends ConsumerStatefulWidget {
  const _FolderRow({
    super.key,
    this.depth = 0,
    this.expanded,
    this.onToggleExpanded,
    this.onSetExpanded,
    required this.folder,
    required this.iconKind,
    required this.selected,
    required this.onTap,
    required this.onOpen,
    required this.onAction,
  });

  final LibraryFolder folder;
  final _DatabaseBoardIconKind iconKind;
  final int depth;
  final bool? expanded;
  final VoidCallback? onToggleExpanded;
  final ValueChanged<bool>? onSetExpanded;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback onOpen;
  final ValueChanged<LibraryFolderAction> onAction;

  @override
  ConsumerState<_FolderRow> createState() => _FolderRowState();
}

class _FolderRowState extends ConsumerState<_FolderRow>
    with DeferredPointerStateMixin<_FolderRow> {
  bool _hovered = false;
  bool _pressed = false;
  final FocusNode _focusNode = FocusNode(debugLabel: 'library-folder-rail-row');

  @override
  void dispose() {
    _focusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final chrome = _LibraryKindChrome.forKind(
      widget.iconKind,
      context.chessColors,
    );
    final isFolder = widget.iconKind == _DatabaseBoardIconKind.folder;
    final focusState = ref.watch(myDatabasesFocusProvider);
    final isShownOnLibraryHome =
        !focusState.hiddenCloudFolderIds.contains(widget.folder.id);
    final fg =
        widget.selected
            ? chrome.accent
            : (_hovered
                ? context.chessColors.foreground
                : context.chessColors.secondary);
    final bg =
        widget.selected
            ? chrome.accent.withValues(alpha: 0.12)
            : (_hovered ? context.chessColors.hover : Colors.transparent);
    final nudgeX = _pressed ? -1.5 : (_hovered ? 3.0 : 0.0);
    final depth = widget.depth;
    return FolderDropTarget(
      enabled: isWritableLibraryFolder(widget.folder),
      folderName: widget.folder.name,
      onAcceptPaths:
          (paths) => quickImportPathsToFolder(
            context: context,
            ref: ref,
            folder: widget.folder,
            paths: paths,
          ),
      child: LibraryFolderContextMenu(
        folder: widget.folder,
        canCreateDatabase: !widget.folder.isSubscribed && isFolder,
        canShare: libraryFolderIsShareable(
          widget.folder,
          isDatabase: !isFolder,
        ),
        hasGames: true, // count is unknown at rail level; menu still useful.
        includeLibraryHomeAction: !widget.folder.isPermanentLibraryFolder,
        isShownOnLibraryHome: isShownOnLibraryHome,
        onAction: widget.onAction,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(8, 1, 8, 1),
          child: DesktopTooltip(
            message: widget.folder.name,
            child: ClickCursor(
              child: MouseRegion(
                onEnter:
                    (_) => setStateAfterPointerEvent(() => _hovered = true),
                onExit:
                    (_) => setStateAfterPointerEvent(() {
                      _hovered = false;
                      _pressed = false;
                    }),
                child: Focus(
                  focusNode: _focusNode,
                  canRequestFocus: true,
                  onKeyEvent: (_, event) {
                    if (event is! KeyDownEvent) return KeyEventResult.ignored;
                    if (event.logicalKey == LogicalKeyboardKey.enter ||
                        event.logicalKey == LogicalKeyboardKey.numpadEnter) {
                      widget.onOpen();
                      return KeyEventResult.handled;
                    }
                    if (widget.onToggleExpanded != null &&
                        event.logicalKey == LogicalKeyboardKey.space) {
                      widget.onToggleExpanded!();
                      return KeyEventResult.handled;
                    }
                    if (widget.onSetExpanded != null &&
                        (event.logicalKey == LogicalKeyboardKey.arrowRight ||
                            event.logicalKey == LogicalKeyboardKey.arrowLeft)) {
                      widget.onSetExpanded!(
                        event.logicalKey == LogicalKeyboardKey.arrowRight,
                      );
                      return KeyEventResult.handled;
                    }
                    return KeyEventResult.ignored;
                  },
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () {
                      _focusNode.requestFocus();
                      widget.onTap();
                      widget.onToggleExpanded?.call();
                    },
                    onDoubleTap:
                        widget.iconKind != _DatabaseBoardIconKind.folder
                            ? null
                            : () {
                              _focusNode.requestFocus();
                              widget.onOpen();
                            },
                    onTapDown:
                        (_) => setStateAfterPointerEvent(() => _pressed = true),
                    onTapUp:
                        (_) =>
                            setStateAfterPointerEvent(() => _pressed = false),
                    onTapCancel:
                        () => setStateAfterPointerEvent(() => _pressed = false),
                    child: AnimatedContainer(
                      duration: _kLibraryHoverColorDuration,
                      curve: _kLibraryHoverColorCurve,
                      padding: EdgeInsets.fromLTRB(16 + depth * 14, 7, 8, 7),
                      decoration: BoxDecoration(
                        color: bg,
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(
                          color:
                              widget.selected
                                  ? chrome.accent.withValues(alpha: 0.48)
                                  : Colors.transparent,
                        ),
                      ),
                      child: SingleMotionBuilder(
                        value: nudgeX,
                        motion:
                            _pressed ? DesktopMotion.tap : DesktopMotion.hover,
                        builder:
                            (context, x, child) => MotionTranslate(
                              offset: Offset(x, 0),
                              child: child,
                            ),
                        child: Row(
                          children: [
                            _DatabaseBoardIcon(
                              kind: widget.iconKind,
                              color: chrome.accent,
                              size: 17,
                            ),
                            const SizedBox(width: 9),
                            if (widget.expanded != null)
                              _LibraryFolderDisclosure(
                                expanded: widget.expanded!,
                              ),
                            Expanded(
                              // Label colour eases with the row fill instead
                              // of snapping beside it.
                              child: _EasedColor(
                                color: fg,
                                builder:
                                    (context, fg, _) => Text(
                                      widget.folder.name,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: fg,
                                        fontSize: 13,
                                        fontWeight:
                                            widget.selected
                                                ? FontWeight.w600
                                                : FontWeight.w500,
                                      ),
                                    ),
                              ),
                            ),
                            if (widget.folder.isSubscribed)
                              Icon(
                                Icons.lock_outline_rounded,
                                size: 11,
                                color: context.chessColors.muted,
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// =====================================================================
// Folder content view (right side when no import is staged)
// =====================================================================

/// Library has one extra mode the rest of the panes don't: a sortable
/// data table (per-column sort, dense rows, no eval bar). The other three
/// match the global game-card toggle (compact / list / grid) so users get
/// the same visuals here as in Tournaments and Countrymen.
enum _GamesViewMode { table, compact, list, grid }

enum DatabaseWorkspaceSource { twic, folder, local }

@immutable
class DatabaseWorkspaceArgs {
  const DatabaseWorkspaceArgs.folder({
    required this.folderId,
    required String title,
    required this.isSubscribed,
  }) : _title = title,
       source = DatabaseWorkspaceSource.folder,
       localPath = null;

  const DatabaseWorkspaceArgs.twic()
    : source = DatabaseWorkspaceSource.twic,
      folderId = kTwicBookId,
      _title = 'ChessEver',
      isSubscribed = true,
      localPath = null;

  const DatabaseWorkspaceArgs.local({
    required this.localPath,
    required String title,
  }) : _title = title,
       source = DatabaseWorkspaceSource.local,
       folderId = '',
       isSubscribed = false;

  final DatabaseWorkspaceSource source;
  final String folderId;
  final String _title;
  String get title =>
      localPath != null
          ? convertedDatabaseDisplayLabel(localPath!, _title)
          : _title;
  final bool isSubscribed;
  final String? localPath;

  bool sameDatabase(DatabaseWorkspaceArgs other) =>
      source == other.source &&
      folderId == other.folderId &&
      isSubscribed == other.isSubscribed &&
      localPath == other.localPath;
}

final databaseWorkspaceArgsByTabIdProvider =
    StateProvider<Map<String, DatabaseWorkspaceArgs>>(
      (_) => const <String, DatabaseWorkspaceArgs>{},
    );

@immutable
class _TwicWorkspaceGamesQuery {
  const _TwicWorkspaceGamesQuery({
    required this.searchQuery,
    required this.filter,
  });

  final String searchQuery;
  final GamebaseFilter filter;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is _TwicWorkspaceGamesQuery &&
          other.searchQuery == searchQuery &&
          other.filter == filter;

  @override
  int get hashCode => Object.hash(searchQuery, filter);
}

final _twicWorkspaceGamesProvider = StateNotifierProvider.autoDispose.family<
  DatabaseGamesPaginationNotifier,
  DatabaseGamesPaginationState,
  _TwicWorkspaceGamesQuery
>((ref, query) {
  return DatabaseGamesPaginationNotifier(
    ref,
    query.searchQuery,
    query.filter,
    null,
  );
});

/// Open the database in its own tab without first scanning it in Library.
Future<void> activateLibraryLocalEntry(
  LocalLibraryEntry entry,
  ValueChanged<String> onOpenLocalPath,
) async {
  // Route from the activation's immutable identity before any disk/cache work.
  // The workspace's path-keyed provider owns hydration, errors and disposal.
  onOpenLocalPath(entry.path);
}

String openDatabaseWorkspaceTab(WidgetRef ref, DatabaseWorkspaceArgs args) {
  return _openDatabaseWorkspaceTab(ref.read, args);
}

String openDatabaseWorkspaceTabForContainer(
  ProviderContainer container,
  DatabaseWorkspaceArgs args,
) {
  return _openDatabaseWorkspaceTab(container.read, args);
}

String _openDatabaseWorkspaceTab(
  T Function<T>(ProviderListenable<T> provider) read,
  DatabaseWorkspaceArgs args,
) {
  final tabs = read(desktopTabsProvider);
  final argsByTabId = read(databaseWorkspaceArgsByTabIdProvider);
  final existing = tabs.tabs.firstWhereOrNull((tab) {
    if (tab.kind != TabKind.databaseWorkspace) return false;
    final tabArgs = argsByTabId[tab.id];
    return tabArgs != null && tabArgs.sameDatabase(args);
  });
  if (existing != null) {
    read(desktopTabsProvider.notifier).activate(existing.id);
    return existing.id;
  }

  final tabId = read(desktopTabsProvider.notifier).open(
    TabKind.databaseWorkspace,
    title: args.title,
    subtitle: switch (args.source) {
      DatabaseWorkspaceSource.twic => 'System database',
      DatabaseWorkspaceSource.folder => 'Database',
      DatabaseWorkspaceSource.local => 'Local database',
    },
    reuseExisting: false,
  );
  read(databaseWorkspaceArgsByTabIdProvider.notifier).update((existing) {
    return <String, DatabaseWorkspaceArgs>{...existing, tabId: args};
  });
  return tabId;
}

enum _SortKey {
  number,
  white,
  whiteElo,
  result,
  black,
  blackElo,
  event,
  eco,
  date,
  saved,
}

enum _SortDir { asc, desc }

@immutable
class _SortConfig {
  const _SortConfig(this.key, this.dir);
  final _SortKey key;
  final _SortDir dir;

  _SortConfig _toggleOrSet(_SortKey k) {
    if (k == key) {
      return _SortConfig(k, dir == _SortDir.asc ? _SortDir.desc : _SortDir.asc);
    }
    // Saved + Date default to descending (most-recent first), text columns
    // to ascending (alphabetical) — same defaults a desktop file browser
    // gives you when you first click each column.
    final d =
        (k == _SortKey.saved ||
                k == _SortKey.date ||
                k == _SortKey.whiteElo ||
                k == _SortKey.blackElo)
            ? _SortDir.desc
            : _SortDir.asc;
    return _SortConfig(k, d);
  }
}

/// How a cloud database opens: `#` counting up.
const _databaseOrder = _SortConfig(_SortKey.number, _SortDir.asc);

enum LibraryDatabaseCatalogSource { cloud, local }

enum LibraryDatabaseCatalogSourceFilter { all, cloud, local }

@immutable
class LibraryDatabaseCatalogColumns {
  const LibraryDatabaseCatalogColumns({
    required this.showSource,
    required this.showLastOpened,
    this.nameWidth = 320,
    this.gamesWidth = 110,
    this.sourceWidth = 82,
    this.lastOpenedWidth = 108,
  });

  final bool showSource;
  final bool showLastOpened;
  final double nameWidth;
  final double gamesWidth;
  final double sourceWidth;
  final double lastOpenedWidth;

  @override
  bool operator ==(Object other) {
    return other is LibraryDatabaseCatalogColumns &&
        showSource == other.showSource &&
        showLastOpened == other.showLastOpened &&
        nameWidth == other.nameWidth &&
        gamesWidth == other.gamesWidth &&
        sourceWidth == other.sourceWidth &&
        lastOpenedWidth == other.lastOpenedWidth;
  }

  @override
  int get hashCode => Object.hash(
    showSource,
    showLastOpened,
    nameWidth,
    gamesWidth,
    sourceWidth,
    lastOpenedWidth,
  );
}

@visibleForTesting
double libraryDatabaseCatalogRequiredWidth(
  LibraryDatabaseCatalogColumns columns,
) {
  return 39 +
      5 +
      columns.nameWidth +
      12 +
      columns.gamesWidth +
      (columns.showSource ? 12 + columns.sourceWidth : 0) +
      (columns.showLastOpened ? 12 + columns.lastOpenedWidth : 0) +
      8 +
      32 +
      20;
}

@visibleForTesting
LibraryDatabaseCatalogColumns libraryDatabaseCatalogColumns(
  double width, {
  Map<String, double> savedWidths = const <String, double>{},
}) {
  double saved(String key, double fallback, double min, double max) {
    return (savedWidths[key] ?? fallback).clamp(min, max).toDouble();
  }

  var showSource = width >= 560;
  var showLastOpened = width >= 760;
  final gamesWidth = saved('games', math.max(110, width * .14), 72, 190);
  final sourceWidth = saved('source', math.max(82, width * .14), 70, 160);
  final lastOpenedWidth = saved(
    'lastOpened',
    math.max(108, width * .15),
    88,
    200,
  );

  double fixedWidth() {
    return 39 +
        5 +
        12 +
        gamesWidth +
        (showSource ? 12 + sourceWidth : 0) +
        (showLastOpened ? 12 + lastOpenedWidth : 0) +
        8 +
        32 +
        20;
  }

  if (showLastOpened && fixedWidth() + 160 > width) {
    showLastOpened = false;
  }
  if (showSource && fixedWidth() + 160 > width) {
    showSource = false;
  }
  final availableNameWidth = math.max(160.0, width - fixedWidth());
  return LibraryDatabaseCatalogColumns(
    showSource: showSource,
    showLastOpened: showLastOpened,
    nameWidth: saved('name', availableNameWidth, 160, availableNameWidth),
    gamesWidth: gamesWidth,
    sourceWidth: sourceWidth,
    lastOpenedWidth: lastOpenedWidth,
  );
}

@visibleForTesting
bool libraryDatabaseCatalogMatches({
  required String title,
  required String details,
  required LibraryDatabaseCatalogSource source,
  required LibraryDatabaseCatalogSourceFilter filter,
  required String query,
}) {
  final matchesSource = switch (filter) {
    LibraryDatabaseCatalogSourceFilter.all => true,
    LibraryDatabaseCatalogSourceFilter.cloud =>
      source == LibraryDatabaseCatalogSource.cloud,
    LibraryDatabaseCatalogSourceFilter.local =>
      source == LibraryDatabaseCatalogSource.local,
  };
  if (!matchesSource) return false;
  final normalizedQuery = query.trim().toLowerCase();
  if (normalizedQuery.isEmpty) return true;
  return '$title $details'.toLowerCase().contains(normalizedQuery);
}

@visibleForTesting
List<String> libraryCatalogReorderedKeys(
  List<String> keys, {
  required String draggedKey,
  required String targetKey,
}) {
  final oldIndex = keys.indexOf(draggedKey);
  final targetIndex = keys.indexOf(targetKey);
  if (oldIndex < 0 || targetIndex < 0 || oldIndex == targetIndex) {
    return List<String>.of(keys);
  }
  final reordered = List<String>.of(keys)..removeAt(oldIndex);
  reordered.insert(targetIndex.clamp(0, reordered.length), draggedKey);
  return reordered;
}

enum _LibraryDatabaseKind { cloud, local }

enum _DatabaseBoardView { list, grid }

enum _CatalogOrder { name, games, source, opened }

enum _CloudDatabaseBoardAction {
  preview,
  open,
  share,
  publishBook,
  pin,
  unpin,
  remove,
  unsubscribe,
}

enum _LocalGroupBoardAction {
  open,
  showInFolder,
  pin,
  unpin,
  removeFromLibraryHome,
  deleteFromComputer,
}

enum _LocalDatabaseBoardAction {
  rename,
  preview,
  open,
  showInFolder,
  pin,
  unpin,
  removeFromLibraryHome,
  deleteFromComputer,
}

enum _LibraryHomeSection { databases, preview }

class _MyDatabasesHomeView extends HookConsumerWidget {
  const _MyDatabasesHomeView({
    super.key,
    required this.folders,
    required this.cloudCountsAsync,
    required this.recent,
    required this.onMyLikes,
    required this.cloudCatalogReady,
    required this.onPastePgn,
    required this.currentFolderId,
    required this.selectedFolderId,
    required this.selectedLocalPath,
    required this.onSelectFolder,
    required this.onOpenFolder,
    required this.onOpenDatabase,
    required this.onNavigateToFolder,
    required this.onSelectLocalPath,
    required this.onOpenLocalPath,
    required this.onImportPgnFiles,
    required this.onImportIntoFolder,
    required this.onDropDatabase,
    required this.onNewFolder,
    required this.onNewDatabase,
  });

  final List<LibraryFolder> folders;
  final AsyncSnapshot<Map<String, int>> cloudCountsAsync;
  final bool recent;
  final VoidCallback onMyLikes;
  final bool cloudCatalogReady;
  final VoidCallback onPastePgn;
  final String? currentFolderId;
  final String? selectedFolderId;
  final String? selectedLocalPath;
  final ValueChanged<LibraryFolder> onSelectFolder;
  final ValueChanged<LibraryFolder> onOpenFolder;
  final ValueChanged<LibraryFolder> onOpenDatabase;
  final ValueChanged<String?> onNavigateToFolder;
  final ValueChanged<String> onSelectLocalPath;
  final ValueChanged<String> onOpenLocalPath;
  final VoidCallback onImportPgnFiles;

  /// Files into a new cloud database of the open folder.
  final VoidCallback onImportIntoFolder;
  final Future<void> Function(LibraryDatabaseDragPayload payload)
  onDropDatabase;
  final VoidCallback onNewFolder;
  final VoidCallback onNewDatabase;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final compact = isCompactWebLayout(context);
    final section = useState(_LibraryHomeSection.databases);
    final boardView = useState(_DatabaseBoardView.list);
    final previewOpened = useState(false);
    void changeSection(_LibraryHomeSection value) {
      section.value = value;
      if (value == _LibraryHomeSection.preview) previewOpened.value = true;
    }

    final catalogSearchController = useTextEditingController();
    final catalogSearchFocus = useFocusNode();
    final catalogSubmit = useValueNotifier(0);
    final catalogQuery = useState('');
    final catalogSourceFilter = useState(
      LibraryDatabaseCatalogSourceFilter.all,
    );
    final localSource = ref.watch(
      localChessLibraryProvider.select((state) => state.source),
    );
    final selectedFolder = folders.firstWhereOrNull(
      (folder) => folder.id == selectedFolderId,
    );
    final selectedLocalNode = localSource?.nodeForPath(selectedLocalPath);
    final selectedKind =
        selectedLocalPath != null
            ? _LibraryDatabaseKind.local
            : _LibraryDatabaseKind.cloud;
    final deleteProgress = useState<LocalChessScanProgress?>(null);
    final currentLocalGroupId = useState<String?>(null);
    final selectedLocalGroupId = useState<String?>(null);
    final registry = ref.watch(localLibraryRegistryProvider);
    final (localEntries, localGroups) = useMemoized(() {
      final entries = libraryCatalogLocalEntries(registry.entries);
      return (entries, _localLibraryEntryGroups(entries));
    }, [registry.entries]);
    final currentLocalGroup = localGroups.firstWhereOrNull(
      (group) => group.id == currentLocalGroupId.value,
    );
    final localGroupIdsKey = localGroups.map((group) => group.id).join('|');

    void setDeleteProgress(LocalChessScanProgress? progress) {
      if (!context.mounted) return;
      deleteProgress.value = progress;
    }

    useEffect(() {
      if (currentFolderId != null && currentLocalGroupId.value != null) {
        currentLocalGroupId.value = null;
        selectedLocalGroupId.value = null;
      }
      return null;
    }, [currentFolderId]);

    useEffect(() {
      if (currentLocalGroupId.value != null && currentLocalGroup == null) {
        currentLocalGroupId.value = null;
      }
      if (selectedLocalGroupId.value != null &&
          !localGroups.any((group) => group.id == selectedLocalGroupId.value)) {
        selectedLocalGroupId.value = null;
      }
      return null;
    }, [currentLocalGroupId.value, localGroupIdsKey]);

    void clearCatalogSearch() {
      catalogSearchFocus.unfocus();
      catalogSearchController.clear();
      catalogQuery.value = '';
    }

    final catalog = _MyDatabasesBoard(
      cloudCountsAsync: cloudCountsAsync,
      recent: recent,
      onSourceFilterChanged: (value) => catalogSourceFilter.value = value,
      onViewChanged: (value) => boardView.value = value,
      onBack: () {
        clearCatalogSearch();
        catalogSourceFilter.value = LibraryDatabaseCatalogSourceFilter.all;
        currentLocalGroupId.value = null;
        onNavigateToFolder(
          folders.firstWhereOrNull((f) => f.id == currentFolderId)?.parentId,
        );
      },
      onMyLikes: onMyLikes,
      folders: folders,
      currentFolderId: currentFolderId,
      currentLocalGroupId: currentLocalGroupId.value,
      selectedLocalGroupId: selectedLocalGroupId.value,
      localSource: localSource,
      registryLoaded: registry.loaded,
      localEntries: localEntries,
      localGroups: localGroups,
      selectedFolderId: selectedFolderId,
      selectedLocalPath: selectedLocalPath,
      isDeletingLocalDatabase: deleteProgress.value != null,
      onDeleteProgress: setDeleteProgress,
      onSelectFolder: onSelectFolder,
      onOpenFolder: (folder) {
        clearCatalogSearch();
        catalogSourceFilter.value = LibraryDatabaseCatalogSourceFilter.all;
        onOpenFolder(folder);
      },
      onOpenDatabase: onOpenDatabase,
      onCurrentLocalGroupChanged: (value) {
        clearCatalogSearch();
        catalogSourceFilter.value = LibraryDatabaseCatalogSourceFilter.all;
        currentLocalGroupId.value = value;
        if (value != null) selectedLocalGroupId.value = value;
      },
      onSelectLocalGroup: (value) => selectedLocalGroupId.value = value,
      onSelectLocalPath: onSelectLocalPath,
      onOpenLocalPath: onOpenLocalPath,
      onPreviewSelected:
          compact ? () => changeSection(_LibraryHomeSection.preview) : null,
      onDropDatabase: onDropDatabase,
      onNewDatabase: onNewDatabase,
      onNewFolder: onNewFolder,
      onImport: currentFolderId == null ? onImportPgnFiles : onImportIntoFolder,
      query: catalogQuery.value,
      searchController: catalogSearchController,
      searchFocusNode: catalogSearchFocus,
      searchSubmit: catalogSubmit,
      cloudCatalogReady: cloudCatalogReady,
      sourceFilter: catalogSourceFilter.value,
      view: compact ? _DatabaseBoardView.list : boardView.value,
    );
    Widget phonePreview() => switch (selectedKind) {
      _LibraryDatabaseKind.local => _LocalDatabaseMiniPreview(
        source: localSource,
        selectedNode: selectedLocalNode,
        selectedPath: selectedLocalPath,
      ),
      _LibraryDatabaseKind.cloud => _CloudDatabaseMiniPreview(
        folder: selectedFolder,
      ),
    };

    return Stack(
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (compact && section.value == _LibraryHomeSection.preview)
              _PhoneLibraryPreviewBar(
                title:
                    selectedLocalNode?.name ??
                    selectedFolder?.displayName ??
                    'Preview',
                onBack: () => changeSection(_LibraryHomeSection.databases),
              )
            else
              _MyDatabasesHeader(
                folders: folders,
                onPastePgn: onPastePgn,
                currentFolderId:
                    currentLocalGroup == null ? currentFolderId : null,
                localGroupLabel: currentLocalGroup?.label,
                onNavigate: (folderId) {
                  if (compact) clearCatalogSearch();
                  currentLocalGroupId.value = null;
                  onNavigateToFolder(folderId);
                },
                onNavigateLocalRoot:
                    currentLocalGroup == null
                        ? null
                        : () => currentLocalGroupId.value = null,
                onNewFolder: onNewFolder,
                onImportPgnFiles: onImportPgnFiles,
                searchController: catalogSearchController,
                searchFocusNode: catalogSearchFocus,
                onSearchSubmit: () => catalogSubmit.value++,
                sourceFilter: catalogSourceFilter.value,
                onQueryChanged: (value) => catalogQuery.value = value,
                onSourceFilterChanged:
                    (value) => catalogSourceFilter.value = value,
                onNewDatabase: onNewDatabase,
                // A local database is selected by path; only a cloud item can
                // be published.
                publishTarget:
                    selectedKind == _LibraryDatabaseKind.cloud &&
                            currentFolderId != null
                        ? selectedFolder
                        : null,
                onPublish:
                    (folder) => unawaited(
                      showLibraryBookDialog(context, folder: folder),
                    ),
              ),
            Expanded(
              child:
                  compact
                      ? PersistentIndexedStack(
                        index: section.value.index,
                        sizing: StackFit.expand,
                        children: [
                          catalog,
                          if (previewOpened.value)
                            phonePreview()
                          else
                            const SizedBox.shrink(),
                        ],
                      )
                      : catalog,
            ),
          ],
        ),
        if (deleteProgress.value != null)
          Positioned.fill(
            child: _LibraryBlockingProgressOverlay(
              title: 'Deleting local data',
              progress: deleteProgress.value!,
            ),
          ),
      ],
    );
  }
}

/// Library Home's top bar and the sidebar's, side by side: one height, so
/// the line under them runs straight across.
const double _kLibraryTopBarHeight = 64.0;

class _MyDatabasesHeader extends StatelessWidget {
  const _MyDatabasesHeader({
    required this.folders,
    required this.onPastePgn,
    required this.currentFolderId,
    required this.localGroupLabel,
    required this.onNavigate,
    required this.onNavigateLocalRoot,
    required this.onNewFolder,
    required this.onImportPgnFiles,
    required this.onNewDatabase,
    required this.publishTarget,
    required this.onPublish,
    required this.searchController,
    required this.searchFocusNode,
    required this.onSearchSubmit,
    required this.sourceFilter,
    required this.onQueryChanged,
    required this.onSourceFilterChanged,
  });

  final List<LibraryFolder> folders;
  final VoidCallback onPastePgn;
  final String? currentFolderId;
  final String? localGroupLabel;
  final ValueChanged<String?> onNavigate;
  final VoidCallback? onNavigateLocalRoot;
  final VoidCallback? onNewFolder;
  final VoidCallback onImportPgnFiles;
  final VoidCallback onNewDatabase;
  final LibraryFolder? publishTarget;
  final ValueChanged<LibraryFolder> onPublish;
  final TextEditingController searchController;
  final FocusNode searchFocusNode;
  final VoidCallback onSearchSubmit;
  final LibraryDatabaseCatalogSourceFilter sourceFilter;
  final ValueChanged<String> onQueryChanged;
  final ValueChanged<LibraryDatabaseCatalogSourceFilter> onSourceFilterChanged;

  @override
  Widget build(BuildContext context) {
    if (isCompactWebLayout(context)) {
      final folder = folders.firstWhereOrNull((f) => f.id == currentFolderId);
      final localLabel = localGroupLabel?.trim();
      final title =
          localLabel?.isNotEmpty == true ? localLabel : folder?.name.trim();
      return _PhoneLibraryBar(
        title: title == 'Library' || title == '' ? null : title,
        onBack:
            localGroupLabel != null || currentFolderId != null
                ? () {
                  onNavigateLocalRoot?.call();
                  onNavigate(folder?.parentId);
                }
                : null,
        search: searchController,
        focus: searchFocusNode,
        onSearch: onQueryChanged,
        onSubmit: onSearchSubmit,
        onNewFolder: onNewFolder,
        onNewDatabase: onNewDatabase,
        onPaste: onPastePgn,
        onImport: onImportPgnFiles,
        source: sourceFilter,
        onSource: onSourceFilterChanged,
        folders: folders,
      );
    }

    final target = publishTarget;
    final canPublish = target != null && libraryFolderCanPublish(target);
    const importHint = 'Import PGN, compressed PGN, or ChessBase files';
    return Container(
      height: _kLibraryTopBarHeight,
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: context.chessColors.divider)),
      ),
      child: BucketedLayoutBuilder<bool>(
        bucket:
            (constraints) => constraints.maxWidth < (canPublish ? 560 : 450),
        builder: (context, narrow) {
          final gap = SizedBox(width: narrow ? 6 : 10);
          return Padding(
            padding: EdgeInsets.symmetric(
              horizontal: narrow ? 12 : PageGrid.gutter,
            ),
            child: Row(
              children: [
                Expanded(
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: DesktopSearchField(
                      controller: searchController,
                      focusNode: searchFocusNode,
                      onEditingComplete: onSearchSubmit,
                      hintText: 'Search library',
                      onChanged: onQueryChanged,
                      onDismissEmpty: searchFocusNode.unfocus,
                    ),
                  ),
                ),
                gap,
                if (canPublish) ...[
                  LibraryPublishButton(
                    folder: target,
                    onPublish: onPublish,
                    height: DesktopButtonMetrics.height,
                    compact: narrow,
                  ),
                  gap,
                ],
                // Publish, Import and New share the one button size.
                SizedBox(
                  height: DesktopButtonMetrics.height,
                  child: ValueListenableBuilder<bool>(
                    valueListenable: pickingLibraryFiles,
                    builder: (context, picking, _) {
                      if (narrow) {
                        return DesktopHeaderIconButton(
                          icon: picking ? FIcons.hourglass : FIcons.upload,
                          tooltip: importHint,
                          onPress: picking ? null : onImportPgnFiles,
                        );
                      }
                      return DesktopHeaderActionButton(
                        label: 'Import',
                        icon: FIcons.upload,
                        tooltip: importHint,
                        loading: picking,
                        onPress: onImportPgnFiles,
                      );
                    },
                  ),
                ),
                gap,
                LibraryNewMenu(
                  compact: narrow,
                  onNewFolder: onNewFolder,
                  onNewDatabase: onNewDatabase,
                  onPastePgn: onPastePgn,
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _MyDatabasesBoard extends HookConsumerWidget {
  const _MyDatabasesBoard({
    required this.onMyLikes,
    required this.folders,
    required this.cloudCountsAsync,
    required this.recent,
    required this.currentFolderId,
    required this.currentLocalGroupId,
    required this.selectedLocalGroupId,
    required this.localSource,
    required this.registryLoaded,
    required this.localEntries,
    required this.localGroups,
    required this.selectedFolderId,
    required this.selectedLocalPath,
    required this.isDeletingLocalDatabase,
    required this.onDeleteProgress,
    required this.onSelectFolder,
    required this.onOpenFolder,
    required this.onOpenDatabase,
    required this.onCurrentLocalGroupChanged,
    required this.onSelectLocalGroup,
    required this.onSelectLocalPath,
    required this.onOpenLocalPath,
    this.onPreviewSelected,
    required this.onDropDatabase,
    required this.onNewDatabase,
    required this.onNewFolder,
    required this.onImport,
    required this.query,
    required this.searchController,
    required this.searchFocusNode,
    required this.searchSubmit,
    required this.cloudCatalogReady,
    required this.sourceFilter,
    required this.view,
    required this.onSourceFilterChanged,
    required this.onViewChanged,
    required this.onBack,
  });

  final VoidCallback onMyLikes;
  final List<LibraryFolder> folders;
  final AsyncSnapshot<Map<String, int>> cloudCountsAsync;
  final bool recent;
  final String? currentFolderId;
  final String? currentLocalGroupId;
  final String? selectedLocalGroupId;
  final LocalChessSource? localSource;
  final bool registryLoaded;
  final List<LocalLibraryEntry> localEntries;
  final List<_LocalLibraryEntryGroup> localGroups;
  final String? selectedFolderId;
  final String? selectedLocalPath;
  final bool isDeletingLocalDatabase;
  final ValueChanged<LocalChessScanProgress?> onDeleteProgress;
  final ValueChanged<LibraryFolder> onSelectFolder;
  final ValueChanged<LibraryFolder> onOpenFolder;
  final ValueChanged<LibraryFolder> onOpenDatabase;
  final ValueChanged<String?> onCurrentLocalGroupChanged;
  final ValueChanged<String?> onSelectLocalGroup;
  final ValueChanged<String> onSelectLocalPath;
  final ValueChanged<String> onOpenLocalPath;
  final VoidCallback? onPreviewSelected;
  final Future<void> Function(LibraryDatabaseDragPayload payload)
  onDropDatabase;
  final VoidCallback onNewDatabase;
  final VoidCallback onNewFolder;

  /// Files into the open folder, or into this device's list at the root.
  final VoidCallback onImport;
  final String query;
  final TextEditingController searchController;
  final FocusNode searchFocusNode;
  final Listenable searchSubmit;
  final bool cloudCatalogReady;
  final LibraryDatabaseCatalogSourceFilter sourceFilter;
  final _DatabaseBoardView view;
  final ValueChanged<LibraryDatabaseCatalogSourceFilter> onSourceFilterChanged;
  final ValueChanged<_DatabaseBoardView> onViewChanged;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final phone = isCompactWebLayout(context);
    final browseFolders = useState(false);
    // Keep the user's collapse choice while search, folder navigation or a
    // short window temporarily hides the shelf.
    final pinsCollapsed = useState(false);
    final sortBy = useState<_CatalogOrder?>(null);
    final ascending = useState(false);
    // Column widths while a header drag is in flight, keyed by column. Kept
    // out of the focus state so a drag does not write it on every pointer
    // move; the final width is saved once on drag end.
    final liveColumnWidths = useValueNotifier<Map<String, double>>(const {});
    final counts = cloudCountsAsync.data ?? const <String, int>{};
    final focusState = ref.watch(myDatabasesFocusProvider);
    final hiddenCloudFolderIds = focusState.hiddenCloudFolderIds;
    final pinnedDatabaseKeys = focusState.pinnedDatabaseKeys;
    final localCatalogScanning = ref.watch(
      localChessLibraryProvider.select((state) => state.isScanning),
    );

    int? localGameCount(LocalLibraryEntry entry) {
      final source = localSource;
      if (source == null) return entry.gameCount;
      final node = source.root.find(entry.path);
      return switch (node) {
        LocalChessFolderNode(:final gameCount) => gameCount,
        LocalChessFileNode(:final gameCount) => gameCount,
        _ =>
          source.paths.length == 1 && source.paths.contains(entry.path)
              ? source.root.gameCount
              : entry.gameCount,
      };
    }

    final currentLocalGroup = localGroups.firstWhereOrNull(
      (group) => group.id == currentLocalGroupId,
    );
    final groupedEntryPaths = <String>{
      for (final group in localGroups)
        for (final entry in group.entries) entry.path,
    };
    final visibleLocalEntries =
        currentLocalGroup != null
            ? currentLocalGroup.entries
            : localEntries
                .where((entry) => !groupedEntryPaths.contains(entry.path))
                .toList(growable: false);
    final visibleCloudFolders = libraryVisibleCloudFolders(
      folders: folders,
      parentId: currentLocalGroup == null ? currentFolderId : null,
      hiddenIds: hiddenCloudFolderIds,
      pinnedIds:
          currentFolderId == null && currentLocalGroup == null
              ? <String>{
                for (final folder in folders)
                  if (pinnedDatabaseKeys.contains(
                    libraryCloudDatabasePinKey(folder.id),
                  ))
                    folder.id,
              }
              : const <String>{},
    );
    final items = <_DatabaseBoardItem>[
      if (currentFolderId == null && currentLocalGroup == null)
        _DatabaseBoardItem.cloud(
          folder: kTwicFolder,
          count: counts[kTwicBookId],
        ),
      if (currentLocalGroup == null)
        for (final folder in visibleCloudFolders)
          _DatabaseBoardItem.cloud(
            folder: folder,
            count: counts[folder.id],
            userPinned: pinnedDatabaseKeys.contains(
              libraryCloudDatabasePinKey(folder.id),
            ),
          ),
      if (currentFolderId == null && currentLocalGroup == null)
        for (final group in localGroups)
          _DatabaseBoardItem.localGroup(
            localGroup: group,
            count: group.gameCount,
            userPinned: pinnedDatabaseKeys.contains('group:${group.id}'),
          ),
      if (currentFolderId == null)
        for (final entry in visibleLocalEntries)
          _DatabaseBoardItem.local(
            entry: entry,
            count: localGameCount(entry),
            userPinned: pinnedDatabaseKeys.contains(
              libraryLocalDatabasePinKey(entry.path),
            ),
          ),
    ];

    int persistedIndex(List<String> order, String key) {
      final index = order.indexOf(key);
      return index < 0 ? 1 << 30 : index;
    }

    int compareItems(_DatabaseBoardItem a, _DatabaseBoardItem b) {
      final byPin = compareLibraryDatabaseCatalogPinState(
        a.isPinned,
        b.isPinned,
      );
      if (byPin != 0) return byPin;
      if (currentFolderId == null && currentLocalGroup == null) {
        final bySection = a
            .sectionRank(folders)
            .compareTo(b.sectionRank(folders));
        if (bySection != 0) return bySection;
      }
      final section = a.sectionRank(folders);
      if (section == 0) {
        if (a.isTwic != b.isTwic) return a.isTwic ? -1 : 1;
        final aPermanent = a.folder?.isPermanentLibraryFolder ?? false;
        final bPermanent = b.folder?.isPermanentLibraryFolder ?? false;
        if (aPermanent != bPermanent) return aPermanent ? -1 : 1;
        if (focusState.pinnedOrderCustomized) {
          final byManualOrder = persistedIndex(
            focusState.orderedPinnedDatabaseKeys,
            a.stableKey,
          ).compareTo(
            persistedIndex(focusState.orderedPinnedDatabaseKeys, b.stableKey),
          );
          if (byManualOrder != 0) return byManualOrder;
        }
      } else if (section == 1) {
        final folderOrder = focusState.orderedFolderKeys;
        if (folderOrder.isNotEmpty) {
          final byManualOrder = persistedIndex(
            folderOrder,
            a.stableKey,
          ).compareTo(persistedIndex(folderOrder, b.stableKey));
          if (byManualOrder != 0) return byManualOrder;
        }
      } else {
        final aOpened = focusState.lastOpenedAtByItemKey[a.stableKey];
        final bOpened = focusState.lastOpenedAtByItemKey[b.stableKey];
        if (aOpened != null || bOpened != null) {
          if (aOpened == null) return 1;
          if (bOpened == null) return -1;
          final byOpened = bOpened.compareTo(aOpened);
          if (byOpened != 0) return byOpened;
        }
      }
      final byGames = (b.count ?? -1).compareTo(a.count ?? -1);
      if (byGames != 0) return byGames;
      if (a.isTwic != b.isTwic) return a.isTwic ? -1 : 1;
      final byTitle = a.title.toLowerCase().compareTo(b.title.toLowerCase());
      if (byTitle != 0) return byTitle;
      return a.stableKey.compareTo(b.stableKey);
    }

    items.sort(compareItems);
    final rootKeys = items.map((item) => item.stableKey).toSet();
    List<_DatabaseBoardItem> childrenOfItem(_DatabaseBoardItem item) {
      final folder = item.folder;
      final group = item.localGroup;
      final children = <_DatabaseBoardItem>[
        if (folder != null &&
            item.iconKind(folders) == _DatabaseBoardIconKind.folder)
          for (final child in libraryVisibleCloudFolders(
            folders: folders,
            parentId: folder.id,
            hiddenIds: hiddenCloudFolderIds,
          ))
            _DatabaseBoardItem.cloud(
              folder: child,
              count: counts[child.id],
              userPinned: pinnedDatabaseKeys.contains(
                libraryCloudDatabasePinKey(child.id),
              ),
            ),
        if (group != null)
          for (final entry in group.entries)
            _DatabaseBoardItem.local(
              entry: entry,
              count: localGameCount(entry),
              userPinned: pinnedDatabaseKeys.contains(
                libraryLocalDatabasePinKey(entry.path),
              ),
            ),
      ];
      children.sort(compareItems);
      return children;
    }

    String displayTitle(_DatabaseBoardItem item) =>
        phone && item.isTwic ? 'ChessEver Database' : item.title;

    bool matchesItem(_DatabaseBoardItem item) {
      final kind = item.iconKind(folders);
      return libraryDatabaseCatalogMatches(
        title: displayTitle(item),
        details: '${item.catalogDetails(kind)} ${item.sourceLabel}',
        source: item.catalogSource,
        filter: sourceFilter,
        query: query,
      );
    }

    final catalogFiltered =
        query.trim().isNotEmpty ||
        sourceFilter != LibraryDatabaseCatalogSourceFilter.all;
    // Source selection keeps the current folder level on phones. Only text
    // search should reveal databases inside unopened folders.
    final filterLevel = phone && catalogFiltered && query.trim().isEmpty;
    final atRoot = currentFolderId == null && currentLocalGroup == null;
    final searching = query.trim().isNotEmpty;
    final foldersOnly = atRoot && browseFolders.value && !searching && !recent;
    final roots = filterLevel ? items.where(matchesItem).toList() : items;
    // Use the original traversal for hidden subtrees, grouped imports and
    // nested pins. Only the rail expands branches on desktop. Home presents
    // one searchable row per database regardless of its folder depth.
    final tree = projectLibraryFolderTree<_DatabaseBoardItem>(
      roots: roots,
      keyOf: (item) => item.stableKey,
      childrenOf: childrenOfItem,
      // Keep nested pins in the shelf in both modes. Only the rows below
      // the toolbar change when switching between databases and folders.
      isExpanded: (_) => !phone && atRoot,
      matches: searching ? matchesItem : null,
    );
    bool showItem(LibraryFolderTreeRow<_DatabaseBoardItem> row) {
      if (phone) return true;
      final item = row.item;
      if (catalogFiltered && !matchesItem(item)) return false;
      final isFolder = item.iconKind(folders) == _DatabaseBoardIconKind.folder;
      if (recent) {
        return !isFolder &&
            focusState.lastOpenedAtByItemKey.containsKey(item.stableKey);
      }
      if (searching) return true;
      if (!atRoot) return row.depth == 0;
      if (foldersOnly) return isFolder && row.depth == 0;
      return !isFolder;
    }

    final visibleItems = tree.where(showItem).map((row) => row.item).toList();
    final order =
        sortBy.value ??
        (!phone && atRoot && !foldersOnly ? _CatalogOrder.opened : null);
    if (!phone && order != null) {
      int compareValues<T extends Comparable<dynamic>>(T? a, T? b) {
        if (a == null) return b == null ? 0 : 1;
        if (b == null) return -1;
        return ascending.value ? a.compareTo(b) : b.compareTo(a);
      }

      visibleItems.sort((a, b) {
        final result = switch (order) {
          _CatalogOrder.name => compareValues(
            a.title.toLowerCase(),
            b.title.toLowerCase(),
          ),
          _CatalogOrder.games => compareValues(a.count, b.count),
          _CatalogOrder.source => compareValues(a.sourceLabel, b.sourceLabel),
          _CatalogOrder.opened => compareValues(
            focusState.lastOpenedAtByItemKey[a.stableKey],
            focusState.lastOpenedAtByItemKey[b.stableKey],
          ),
        };
        if (result != 0) return result;
        if (a.isTwic != b.isTwic) return a.isTwic ? 1 : -1;
        return compareItems(a, b);
      });
    }
    final pins =
        !phone && atRoot && !recent && !searching
            ? (tree
                .map((row) => row.item)
                .where((item) => item.isPinned)
                .toList()
              ..sort(compareItems))
            : const <_DatabaseBoardItem>[];
    final includesCloud =
        currentLocalGroupId == null &&
        sourceFilter != LibraryDatabaseCatalogSourceFilter.local;
    final includesLocal =
        currentFolderId == null &&
        sourceFilter != LibraryDatabaseCatalogSourceFilter.cloud;
    final showLikes =
        phone &&
        currentFolderId == null &&
        currentLocalGroupId == null &&
        libraryDatabaseCatalogMatches(
          title: 'My Likes',
          details: 'Liked games Cloud',
          source: LibraryDatabaseCatalogSource.cloud,
          filter: sourceFilter,
          query: query,
        );
    useLibraryGlobalSearchFallback(
      controller: searchController,
      focusNode: searchFocusNode,
      query: query,
      catalogReady:
          focusState.loaded &&
          (!includesLocal || (registryLoaded && !localCatalogScanning)) &&
          (!includesCloud ||
              (cloudCatalogReady &&
                  cloudCountsAsync.connectionState == ConnectionState.done)),
      hasMatches: visibleItems.isNotEmpty || showLikes,
      submit: searchSubmit,
      scope: (currentFolderId, currentLocalGroupId, sourceFilter),
      // A pause between taps on a phone keyboard must not send the rest of
      // the word to global search; its Search key still does.
      forwardWhileTyping: !phone,
    );
    final reorderingEnabled =
        !recent &&
        currentFolderId == null &&
        currentLocalGroup == null &&
        query.trim().isEmpty &&
        sourceFilter == LibraryDatabaseCatalogSourceFilter.all;

    bool canReorderItem(_DatabaseBoardItem item) {
      if (!reorderingEnabled || !rootKeys.contains(item.stableKey)) {
        return false;
      }
      final section = item.sectionRank(folders);
      return section == 1 || (section == 0 && item.userPinned);
    }

    Future<void> moveItemBefore(
      String draggedKey,
      _DatabaseBoardItem target,
    ) async {
      if (!canReorderItem(target) || draggedKey == target.stableKey) return;
      final section = target.sectionRank(folders);
      final keys = items
          .where(
            (item) =>
                item.sectionRank(folders) == section && canReorderItem(item),
          )
          .map((item) => item.stableKey)
          .toList(growable: false);
      final reordered = libraryCatalogReorderedKeys(
        keys,
        draggedKey: draggedKey,
        targetKey: target.stableKey,
      );
      if (listEquals(keys, reordered)) return;
      try {
        final notifier = ref.read(myDatabasesFocusProvider.notifier);
        if (section == 0) {
          await notifier.setPinnedDatabaseOrder(reordered);
        } else {
          await notifier.setFolderOrder(reordered);
        }
      } catch (error) {
        if (!context.mounted) return;
        showDesktopToast(
          context,
          'Could not save the Library Home order.',
          error: true,
        );
      }
    }

    Future<void> previewLocalEntry(LocalLibraryEntry entry) async {
      if (!await requireWebPrepSourceAccess(
            ProviderScope.containerOf(context, listen: false),
            entry.path,
          ) ||
          !context.mounted) {
        return;
      }
      final opened = await ref
          .read(localChessLibraryProvider.notifier)
          .openPaths(<String>[entry.path], sourceLabel: entry.displayName);
      if (!opened) return;
      final selected = ref.read(localChessLibraryProvider).selectedPath;
      if (selected != null && context.mounted) {
        onSelectLocalPath(selected);
        onPreviewSelected?.call();
      }
    }

    Future<void> openLocalEntry(LocalLibraryEntry entry) async {
      if (!await requireWebPrepSourceAccess(
            ProviderScope.containerOf(context, listen: false),
            entry.path,
          ) ||
          !context.mounted) {
        return;
      }
      await activateLibraryLocalEntry(entry, onOpenLocalPath);
    }

    Future<({bool sourceDeleted})> deleteLocalEntryData(
      LocalLibraryEntry entry, {
      required ValueChanged<LocalChessScanProgress> onProgress,
      bool syncPlayerWorkspace = true,
    }) async {
      final repository = ref.read(localChessDatabaseRepositoryProvider);
      onProgress(
        LocalChessScanProgress(
          fraction: 0.20,
          message: 'Deleting source files...',
        ),
      );
      final sourceDeleted = await deleteLocalSourcePath(entry.path);
      repository.scheduleCachedSourceDelete(sourcePath: entry.path);
      onProgress(
        LocalChessScanProgress(fraction: 0.82, message: 'Updating library...'),
      );
      await ref
          .read(localLibraryRegistryProvider.notifier)
          .unregister(entry.path);
      if (syncPlayerWorkspace) {
        await ref
            .read(playerWorkspaceProvider.notifier)
            .syncDeletedLibraryDatabasePath(
              entry.path,
              playerId: playerWorkspaceIdFromLocalLibraryGroupId(entry.groupId),
            );
      }
      onProgress(
        LocalChessScanProgress(fraction: 1, message: 'Delete complete.'),
      );
      return (sourceDeleted: sourceDeleted);
    }

    void clearOpenLocalSourceIfNeeded(Set<String> deletedPaths) {
      final activeSource = ref.read(localChessLibraryProvider).source;
      if (activeSource == null) return;
      if (activeSource.paths.any(deletedPaths.contains)) {
        ref.read(localChessLibraryProvider.notifier).clear();
      }
    }

    Future<void> removeLocalEntry(LocalLibraryEntry entry) async {
      if (isDeletingLocalDatabase) return;
      void updateDeleteProgress(LocalChessScanProgress progress) {
        onDeleteProgress(progress);
      }

      try {
        updateDeleteProgress(
          LocalChessScanProgress(fraction: 0, message: 'Preparing delete...'),
        );
        localChessLog.info(
          'Local database remove requested',
          context: <String, Object?>{
            'path': entry.path,
            'label': entry.displayName,
          },
        );
        final result = await deleteLocalEntryData(
          entry,
          onProgress: updateDeleteProgress,
        );
        clearOpenLocalSourceIfNeeded(<String>{entry.path});
        localChessLog.info(
          'Local database remove finished',
          context: <String, Object?>{
            'path': entry.path,
            'label': entry.displayName,
            'cacheDeleteQueued': true,
            'sourceDeleted': result.sourceDeleted,
          },
        );
        if (context.mounted) {
          showDesktopToast(
            context,
            result.sourceDeleted
                ? 'Local database deleted from $hostLocalStorageName.'
                : 'Local database removed. Source files were already gone.',
          );
        }
      } catch (e, st) {
        localChessLog.error(
          'Local database remove failed',
          e,
          st,
          tag: 'library.remove_local_database',
          context: <String, Object?>{
            'path': entry.path,
            'label': entry.displayName,
          },
        );
        if (context.mounted) {
          showDesktopToast(
            context,
            'Could not delete local database from $hostLocalStorageName. Please try again.',
            error: true,
          );
        }
        return;
      } finally {
        onDeleteProgress(null);
      }
    }

    Future<void> removeLocalEntryFromMyDatabases(
      LocalLibraryEntry entry,
    ) async {
      if (isDeletingLocalDatabase) return;

      try {
        localChessLog.info(
          'Local database library removal requested',
          context: <String, Object?>{
            'path': entry.path,
            'label': entry.displayName,
          },
        );
        await ref
            .read(myDatabasesFocusProvider.notifier)
            .unpinDatabase(libraryLocalDatabasePinKey(entry.path));
        await ref
            .read(localLibraryRegistryProvider.notifier)
            .unregister(entry.path);
        clearOpenLocalSourceIfNeeded(<String>{entry.path});
        localChessLog.info(
          'Local database library removal finished',
          context: <String, Object?>{
            'path': entry.path,
            'label': entry.displayName,
            'sourceDeleted': false,
            'cacheDeleted': false,
          },
        );
        if (context.mounted) {
          showDesktopToast(
            context,
            'Removed from Library Home. The original files were not deleted.',
          );
        }
      } catch (e, st) {
        localChessLog.error(
          'Local database library removal failed',
          e,
          st,
          tag: 'library.remove_local_database_reference',
          context: <String, Object?>{
            'path': entry.path,
            'label': entry.displayName,
          },
        );
        if (context.mounted) {
          showDesktopToast(
            context,
            'Could not remove the database from Library Home. Please try again.',
            error: true,
          );
        }
      }
    }

    Future<void> confirmRemoveLocalEntryFromMyDatabases(
      LocalLibraryEntry entry,
    ) async {
      if (isDeletingLocalDatabase) return;
      final confirmed = await showDesktopDialog<bool>(
        context,
        barrierDismissible: true,
        builder: (_) => _ConfirmRemoveLocalDatabaseDialog(entry: entry),
      );
      if (confirmed != true || !context.mounted) return;
      await removeLocalEntryFromMyDatabases(entry);
    }

    Future<void> confirmRemoveLocalEntry(LocalLibraryEntry entry) async {
      if (isDeletingLocalDatabase) return;
      final confirmed = await showDesktopDialog<bool>(
        context,
        barrierDismissible: true,
        builder: (_) => _ConfirmDeleteLocalDatabaseDialog(entry: entry),
      );
      if (confirmed != true || !context.mounted) return;
      await removeLocalEntry(entry);
    }

    Future<void> removeLocalGroup(_LocalLibraryEntryGroup group) async {
      if (isDeletingLocalDatabase || group.entries.isEmpty) return;
      final entries = group.entries.toList(growable: false);
      final playerWorkspaceId = playerWorkspaceIdFromLocalLibraryGroupId(
        group.id,
      );
      final deletedPaths = <String>{};
      final parentDirs = <String>{};
      var sourceDeleted = 0;

      void updateDeleteProgress(LocalChessScanProgress progress) {
        onDeleteProgress(progress);
      }

      try {
        updateDeleteProgress(
          LocalChessScanProgress(
            fraction: 0,
            message: 'Preparing folder delete...',
          ),
        );
        localChessLog.info(
          'Local database folder remove requested',
          context: <String, Object?>{
            'groupId': group.id,
            'label': group.label,
            'databases': entries.length,
          },
        );
        for (var i = 0; i < entries.length; i++) {
          final entry = entries[i];
          deletedPaths.add(entry.path);
          parentDirs.add(p.dirname(entry.path));
          final start = i / entries.length;
          final span = 0.92 / entries.length;
          final result = await deleteLocalEntryData(
            entry,
            syncPlayerWorkspace: false,
            onProgress:
                (progress) => updateDeleteProgress(
                  LocalChessScanProgress(
                    fraction:
                        (start + progress.fraction * span)
                            .clamp(0.0, 0.94)
                            .toDouble(),
                    message:
                        entries.length == 1
                            ? progress.message
                            : '${i + 1}/${entries.length}: ${progress.message}',
                  ),
                ),
          );
          if (result.sourceDeleted) sourceDeleted++;
        }
        updateDeleteProgress(
          LocalChessScanProgress(
            fraction: 0.96,
            message: 'Removing empty player folder...',
          ),
        );
        for (final directory in parentDirs) {
          await deleteLocalSourcePath(directory);
        }
        await ref
            .read(playerWorkspaceProvider.notifier)
            .syncDeletedLibraryPlayerFolder(
              playerWorkspaceId ?? '',
              deletedPaths: deletedPaths,
            );
        clearOpenLocalSourceIfNeeded(deletedPaths);
        if (currentLocalGroupId == group.id) {
          onCurrentLocalGroupChanged(null);
        }
        localChessLog.info(
          'Local database folder remove finished',
          context: <String, Object?>{
            'groupId': group.id,
            'label': group.label,
            'databases': entries.length,
            'cacheDeleteQueued': true,
            'sourceDeleted': sourceDeleted,
          },
        );
        if (context.mounted) {
          showDesktopToast(
            context,
            'Folder "${group.label}" deleted from $hostLocalStorageName.',
          );
        }
      } catch (e, st) {
        localChessLog.error(
          'Local database folder remove failed',
          e,
          st,
          tag: 'library.remove_local_database_folder',
          context: <String, Object?>{
            'groupId': group.id,
            'label': group.label,
            'databases': entries.length,
          },
        );
        if (context.mounted) {
          showDesktopToast(
            context,
            'Could not delete local folder from $hostLocalStorageName. Please try again.',
            error: true,
          );
        }
      } finally {
        onDeleteProgress(null);
      }
    }

    Future<void> confirmRemoveLocalGroup(_LocalLibraryEntryGroup group) async {
      if (isDeletingLocalDatabase) return;
      final confirmed = await showDesktopDialog<bool>(
        context,
        barrierDismissible: true,
        builder: (_) => _ConfirmDeleteLocalFolderDialog(group: group),
      );
      if (confirmed != true || !context.mounted) return;
      await removeLocalGroup(group);
    }

    Future<void> updateDatabasePin({
      required String key,
      required String title,
      required bool pinned,
    }) async {
      final notifier = ref.read(myDatabasesFocusProvider.notifier);
      try {
        if (pinned) {
          await notifier.pinDatabase(key);
        } else {
          await notifier.unpinDatabase(key);
        }
      } catch (_) {
        if (!context.mounted) return;
        showDesktopToast(
          context,
          pinned ? 'Could not pin "$title".' : 'Could not unpin "$title".',
          error: true,
        );
        return;
      }
      if (!context.mounted) return;
      showDesktopToast(
        context,
        pinned ? 'Pinned "$title".' : 'Unpinned "$title".',
      );
    }

    Future<void> renameLocalEntry(LocalLibraryEntry entry) async {
      final container = ProviderScope.containerOf(context, listen: false);
      final library = container.read(localChessLibraryProvider.notifier);
      final focus = container.read(myDatabasesFocusProvider.notifier);

      void ensureUnused() {
        if (!context.mounted) throw StateError('The Library was closed.');
        final local = container.read(localChessLibraryProvider);
        if (local.isScanning ||
            local.backgroundImports.isNotEmpty ||
            local.treeBuilds.values.any((build) => build.isActive)) {
          throw StateError(
            'Wait for local database imports and tree builds to finish.',
          );
        }
        // Retained rails, route history and scratch save origins also own file
        // coordinates. Do not retarget dirty editors or detach payloads behind
        // their back: ask for a guarded close instead of clearing their state.
        final boards = container.read(boardTabGameArgsByTabIdProvider).values;
        final attached =
            container
                .read(boardTabAttachedLibrarySaveOriginByTabIdProvider)
                .values;
        final workspaces =
            container.read(databaseWorkspaceArgsByTabIdProvider).values;
        if (boards.any(
              (args) =>
                  args.librarySaveOrigin?.sourcePath != null ||
                  args.databaseTitle.isNotEmpty ||
                  args.localOpeningTreeIndex != null ||
                  args.enableLocalOpeningTreePicker,
            ) ||
            attached.any((origin) => origin.sourcePath != null) ||
            workspaces.any(
              (args) => args.source == DatabaseWorkspaceSource.local,
            )) {
          throw StateError(
            'Save and close your local database and local-game Board tabs before renaming. Your open work has not been changed.',
          );
        }
      }

      final renamed = await showDesktopDialog<String>(
        context,
        barrierDismissible: false,
        child: LocalDatabaseRenameDialog(
          path: entry.path,
          onRename: (name) async {
            final target = localPgnRenameDestination(entry.path, name);
            if (p.normalize(target) == p.normalize(entry.path)) {
              return entry.path;
            }
            ensureUnused();
            final windows = await WindowController.getAll();
            if (windows.any((window) => window.arguments.trim().isNotEmpty)) {
              throw StateError(
                'Save and close detached Board windows before renaming a database.',
              );
            }
            final result = await library.renameRegisteredPgn(
              entry.path,
              name,
              ensureUnused: ensureUnused,
            );
            try {
              await focus.renameLocalDatabase(entry.path, result);
            } catch (_) {
              // The file and registry already committed. Never invite a retry
              // of the durable operation for optional pin/recency bookkeeping.
              if (context.mounted) {
                showDesktopToast(
                  context,
                  'Database renamed. Please pin it again if needed.',
                  error: true,
                );
              }
            }
            return result;
          },
        ),
      );
      if (renamed != null && renamed != entry.path && context.mounted) {
        showDesktopToast(context, 'Renamed to "${p.basename(renamed)}".');
      }
    }

    Future<void> showLocalContextMenu(
      LocalLibraryEntry entry,
      Offset position,
    ) async {
      final pinKey = libraryLocalDatabasePinKey(entry.path);
      final isPinned = pinnedDatabaseKeys.contains(pinKey);
      // The shared builder is the single authority for the action, so a local
      // row without a usable file path omits it instead of offering a broken
      // one; cloud rows never reach this menu at all.
      final showInFolder =
          localDatabaseShowInFolderMenuItem<_LocalDatabaseBoardAction>(
            value: _LocalDatabaseBoardAction.showInFolder,
            localPath: entry.path,
          );
      final picked = await showDesktopContextMenu<_LocalDatabaseBoardAction>(
        context: context,
        position: position,
        width: 260,
        entries: [
          if (phone)
            const DesktopContextMenuItem(
              value: _LocalDatabaseBoardAction.preview,
              icon: Icons.table_rows_outlined,
              label: 'Preview database',
            ),
          const DesktopContextMenuItem(
            value: _LocalDatabaseBoardAction.open,
            icon: Icons.open_in_new_rounded,
            label: 'Open full database',
          ),
          if (showInFolder != null) showInFolder,
          if (p.extension(entry.path).toLowerCase() == '.pgn' &&
              entry.groupId == null &&
              entry.playerWorkspaceSource == null)
            const DesktopContextMenuItem(
              value: _LocalDatabaseBoardAction.rename,
              icon: Icons.edit_outlined,
              label: 'Rename',
            ),
          const DesktopContextMenuDivider(),
          DesktopContextMenuItem(
            value:
                isPinned
                    ? _LocalDatabaseBoardAction.unpin
                    : _LocalDatabaseBoardAction.pin,
            icon: isPinned ? Icons.push_pin_rounded : Icons.push_pin_outlined,
            label: isPinned ? 'Unpin database' : 'Pin database',
          ),
          const DesktopContextMenuDivider(),
          const DesktopContextMenuItem(
            value: _LocalDatabaseBoardAction.removeFromLibraryHome,
            icon: Icons.remove_circle_outline_rounded,
            label: 'Remove from Library Home',
          ),
          const DesktopContextMenuDivider(),
          DesktopContextMenuItem(
            value: _LocalDatabaseBoardAction.deleteFromComputer,
            icon: Icons.delete_forever_outlined,
            label: kIsWeb ? 'Delete from this browser' : 'Delete from computer',
            destructive: true,
          ),
        ],
      );
      if (picked == null || !context.mounted) return;
      switch (picked) {
        case _LocalDatabaseBoardAction.rename:
          await renameLocalEntry(entry);
        case _LocalDatabaseBoardAction.preview:
          await previewLocalEntry(entry);
        case _LocalDatabaseBoardAction.open:
          await openLocalEntry(entry);
        case _LocalDatabaseBoardAction.showInFolder:
          // A record that points at a folder opens that folder; a record that
          // points at a file keeps the shipped "folder + file selected" reveal.
          await revealLocalRecordPath(context, entry.path);
        case _LocalDatabaseBoardAction.pin:
          await updateDatabasePin(
            key: pinKey,
            title: entry.displayName,
            pinned: true,
          );
        case _LocalDatabaseBoardAction.unpin:
          await updateDatabasePin(
            key: pinKey,
            title: entry.displayName,
            pinned: false,
          );
        case _LocalDatabaseBoardAction.removeFromLibraryHome:
          await confirmRemoveLocalEntryFromMyDatabases(entry);
        case _LocalDatabaseBoardAction.deleteFromComputer:
          await confirmRemoveLocalEntry(entry);
      }
    }

    Future<void> removeLocalGroupFromLibraryHome(
      _LocalLibraryEntryGroup group,
    ) async {
      if (isDeletingLocalDatabase) return;
      try {
        await ref
            .read(myDatabasesFocusProvider.notifier)
            .unpinDatabase('group:${group.id}');
        for (final entry in group.entries) {
          await ref
              .read(localLibraryRegistryProvider.notifier)
              .unregister(entry.path);
        }
        clearOpenLocalSourceIfNeeded(
          group.entries.map((entry) => entry.path).toSet(),
        );
        if (currentLocalGroupId == group.id) {
          onCurrentLocalGroupChanged(null);
        }
        if (context.mounted) {
          showDesktopToast(
            context,
            'Removed "${group.label}" from Library Home. Files were not deleted.',
          );
        }
      } catch (error) {
        if (context.mounted) {
          showDesktopToast(
            context,
            'Could not remove "${group.label}" from Library Home.',
            error: true,
          );
        }
      }
    }

    Future<void> showLocalGroupContextMenu(
      _LocalLibraryEntryGroup group,
      Offset position,
    ) async {
      final pinKey = 'group:${group.id}';
      final isPinned = pinnedDatabaseKeys.contains(pinKey);
      // The folder this group's records live in is derived from those records'
      // own stored paths. A group whose records do not share one folder omits
      // the action instead of opening an arbitrary location.
      final groupFolder = localLibraryGroupFolderPath(
        group.entries.map((entry) => entry.path),
      );
      final showInFolder =
          groupFolder == null
              ? null
              : localFolderShowInFolderMenuItem<_LocalGroupBoardAction>(
                value: _LocalGroupBoardAction.showInFolder,
                localPath: groupFolder,
              );
      final picked = await showDesktopContextMenu<_LocalGroupBoardAction>(
        context: context,
        position: position,
        width: 260,
        entries: [
          const DesktopContextMenuItem(
            value: _LocalGroupBoardAction.open,
            icon: Icons.folder_open_outlined,
            label: 'Open folder',
          ),
          if (showInFolder != null) showInFolder,
          const DesktopContextMenuDivider(),
          DesktopContextMenuItem(
            value:
                isPinned
                    ? _LocalGroupBoardAction.unpin
                    : _LocalGroupBoardAction.pin,
            icon: isPinned ? Icons.push_pin_rounded : Icons.push_pin_outlined,
            label: isPinned ? 'Unpin folder' : 'Pin folder',
          ),
          const DesktopContextMenuDivider(),
          DesktopContextMenuItem(
            value: _LocalGroupBoardAction.removeFromLibraryHome,
            icon: Icons.remove_circle_outline_rounded,
            label: 'Remove from Library Home',
          ),
          const DesktopContextMenuDivider(),
          DesktopContextMenuItem(
            value: _LocalGroupBoardAction.deleteFromComputer,
            icon: Icons.delete_forever_outlined,
            label: kIsWeb ? 'Delete from this browser' : 'Delete from computer',
            destructive: true,
          ),
        ],
      );
      if (picked == null || !context.mounted) return;
      switch (picked) {
        case _LocalGroupBoardAction.open:
          onCurrentLocalGroupChanged(group.id);
        case _LocalGroupBoardAction.showInFolder:
          if (groupFolder != null) {
            await revealLocalFolderPath(context, groupFolder);
          }
        case _LocalGroupBoardAction.pin:
          await updateDatabasePin(
            key: pinKey,
            title: group.label,
            pinned: true,
          );
        case _LocalGroupBoardAction.unpin:
          await updateDatabasePin(
            key: pinKey,
            title: group.label,
            pinned: false,
          );
        case _LocalGroupBoardAction.removeFromLibraryHome:
          await removeLocalGroupFromLibraryHome(group);
        case _LocalGroupBoardAction.deleteFromComputer:
          await confirmRemoveLocalGroup(group);
      }
    }

    Future<void> removeCloudFolderFromBoard(LibraryFolder folder) async {
      if (!libraryCanRemoveCloudFolderFromBoard(folder)) return;
      try {
        await ref
            .read(myDatabasesFocusProvider.notifier)
            .hideCloudFolder(folder.id);
        if (selectedFolderId == folder.id && selectedLocalPath == null) {
          onSelectFolder(kTwicFolder);
        }
        if (context.mounted) {
          showDesktopToast(
            context,
            'Removed "${folder.name}" from Library Home.',
          );
        }
      } catch (error, stackTrace) {
        ErrorReporter.report(
          error,
          stackTrace: stackTrace,
          tag: 'library.remove_database_from_home',
        );
        if (context.mounted) {
          showDesktopToast(
            context,
            'Could not remove "${folder.name}" from Library Home.',
            error: true,
          );
        }
      }
    }

    Future<void> showCloudContextMenu(
      LibraryFolder folder,
      Offset position,
    ) async {
      if (folder.id == kTwicBookId) return;
      final pinKey = libraryCloudDatabasePinKey(folder.id);
      final isPinned = pinnedDatabaseKeys.contains(pinKey);
      final canChangePin = !folder.isPermanentLibraryFolder;
      final canRemove = libraryCanRemoveCloudFolderFromBoard(folder);
      final canShare = libraryFolderIsShareable(
        folder,
        isDatabase: libraryFolderIsDatabase(
          folder,
          folders,
          gameCount: counts[folder.id],
        ),
      );
      final picked = await showDesktopContextMenu<_CloudDatabaseBoardAction>(
        context: context,
        position: position,
        width: 260,
        entries: [
          if (phone)
            const DesktopContextMenuItem(
              value: _CloudDatabaseBoardAction.preview,
              icon: Icons.table_rows_outlined,
              label: 'Preview database',
            ),
          const DesktopContextMenuItem(
            value: _CloudDatabaseBoardAction.open,
            icon: Icons.open_in_new_rounded,
            label: 'Open full database',
          ),
          if (libraryFolderCanPublish(folder))
            const DesktopContextMenuItem(
              value: _CloudDatabaseBoardAction.publishBook,
              icon: Icons.publish_rounded,
              label: 'Publish / edit collection...',
            ),
          if (canShare)
            const DesktopContextMenuItem(
              value: _CloudDatabaseBoardAction.share,
              icon: Icons.link_rounded,
              label: 'Share database...',
            ),
          if (canChangePin) ...[
            const DesktopContextMenuDivider(),
            DesktopContextMenuItem(
              value:
                  isPinned
                      ? _CloudDatabaseBoardAction.unpin
                      : _CloudDatabaseBoardAction.pin,
              icon: isPinned ? Icons.push_pin_rounded : Icons.push_pin_outlined,
              label: isPinned ? 'Unpin database' : 'Pin database',
            ),
          ],
          if (canRemove) ...[
            const DesktopContextMenuDivider(),
            const DesktopContextMenuItem(
              value: _CloudDatabaseBoardAction.remove,
              icon: Icons.delete_outline_rounded,
              label: 'Remove from Library Home',
            ),
          ],
          if (folder.isSubscribed) ...[
            const DesktopContextMenuDivider(),
            const DesktopContextMenuItem(
              value: _CloudDatabaseBoardAction.unsubscribe,
              icon: Icons.remove_circle_outline_rounded,
              label: 'Remove from my library',
              destructive: true,
            ),
          ],
        ],
      );
      if (picked == null || !context.mounted) return;
      switch (picked) {
        case _CloudDatabaseBoardAction.preview:
          onSelectFolder(folder);
          if (phone) onPreviewSelected?.call();
        case _CloudDatabaseBoardAction.open:
          onOpenDatabase(folder);
        case _CloudDatabaseBoardAction.publishBook:
          await showLibraryBookDialog(context, folder: folder);
        case _CloudDatabaseBoardAction.share:
          await showShareDatabaseDialog(context, folder: folder);
        case _CloudDatabaseBoardAction.unsubscribe:
          await _onUnsubscribe(context: context, ref: ref, folder: folder);
        case _CloudDatabaseBoardAction.pin:
          await updateDatabasePin(
            key: pinKey,
            title: folder.name,
            pinned: true,
          );
        case _CloudDatabaseBoardAction.unpin:
          await updateDatabasePin(
            key: pinKey,
            title: folder.name,
            pinned: false,
          );
        case _CloudDatabaseBoardAction.remove:
          await removeCloudFolderFromBoard(folder);
      }
    }

    void showCloudFolderContextMenu(LibraryFolder folder, Offset position) {
      final pinKey = libraryCloudDatabasePinKey(folder.id);
      showLibraryFolderActionsMenu(
        context: context,
        anchor: position,
        folder: folder,
        canCreateDatabase:
            !folder.isSubscribed &&
            !libraryFolderIsDatabase(
              folder,
              folders,
              gameCount: counts[folder.id],
            ),
        hasGames: (counts[folder.id] ?? 0) > 0,
        canShare: libraryFolderIsShareable(
          folder,
          isDatabase: libraryFolderIsDatabase(
            folder,
            folders,
            gameCount: counts[folder.id],
          ),
        ),
        includeLibraryHomeAction: true,
        isShownOnLibraryHome: true,
        isPinned: pinnedDatabaseKeys.contains(pinKey),
        onPinnedChanged:
            (pinned) => unawaited(
              updateDatabasePin(
                key: pinKey,
                title: folder.name,
                pinned: pinned,
              ),
            ),
        onAction:
            (action) => unawaited(
              _onFolderAction(
                context: context,
                ref: ref,
                folder: folder,
                action: action,
                allFolders: folders,
              ),
            ),
      );
    }

    Widget buildBoardRow(
      _DatabaseBoardItem item,
      LibraryDatabaseCatalogColumns? columns, {
      bool pinnedCard = false,
    }) {
      final folder = item.folder;
      final entry = item.entry;
      final localGroup = item.localGroup;
      final iconKind = item.iconKind(folders);
      final isFolder = iconKind == _DatabaseBoardIconKind.folder;
      final lastOpened = focusState.lastOpenedAtByItemKey[item.stableKey];
      // A context click can focus a row but must not scan a file or open a tab.
      void selectItem() {
        if (folder != null) {
          onSelectFolder(folder);
        } else if (localGroup != null) {
          onSelectLocalGroup(localGroup.id);
        } else {
          onSelectLocalPath(entry!.path);
        }
      }

      final VoidCallback openItem =
          folder != null
              ? () {
                if (isFolder) {
                  onOpenFolder(folder);
                } else {
                  onOpenDatabase(folder);
                }
              }
              : localGroup != null
              ? () => onCurrentLocalGroupChanged(localGroup.id)
              : () => unawaited(openLocalEntry(entry!));
      final ValueChanged<Offset>? actions =
          folder != null
              ? (folder.id == kTwicBookId
                  ? null
                  : isFolder
                  ? (position) => showCloudFolderContextMenu(folder, position)
                  : (position) =>
                      unawaited(showCloudContextMenu(folder, position)))
              : localGroup != null
              ? (position) =>
                  unawaited(showLocalGroupContextMenu(localGroup, position))
              : (position) => unawaited(showLocalContextMenu(entry!, position));
      final selected =
          folder != null
              ? folder.id == selectedFolderId && selectedLocalPath == null
              : localGroup != null
              ? selectedLocalGroupId == localGroup.id
              : selectedLocalPath == entry!.path ||
                  (localSource?.paths.contains(entry.path) == true &&
                      selectedLocalPath == localSource?.root.path);
      Widget shortcut(BuildContext cardContext) {
        final count = isFolder ? childrenOfItem(item).length : null;
        final subtitle =
            count != null
                ? '$count ${count == 1 ? 'item' : 'items'}'
                : '${item.sourceLabel} database';
        final card = GestureDetector(
          onSecondaryTapUp:
              actions == null
                  ? null
                  : (details) => actions(details.globalPosition),
          child: LibraryPinnedCard(
            title: item.title,
            subtitle: subtitle,
            icon:
                isFolder
                    ? Icons.folder_outlined
                    : item.isTwic
                    ? Icons.public_rounded
                    : folder != null
                    ? Icons.cloud_outlined
                    : FIcons.hardDrive,
            isFolder: isFolder,
            selected: selected,
            onOpen: openItem,
            unpinTooltip: 'Unpin ${item.title}',
            moreTooltip: 'More actions',
            onUnpin:
                item.userPinned && folder?.isPermanentLibraryFolder != true
                    ? () => unawaited(
                      updateDatabasePin(
                        key: item.stableKey,
                        title: item.title,
                        pinned: false,
                      ),
                    )
                    : null,
            onMore:
                actions == null
                    ? null
                    : () {
                      final box = cardContext.findRenderObject() as RenderBox;
                      actions(
                        box.localToGlobal(Offset(box.size.width - 30, 38)),
                      );
                    },
          ),
        );
        if (!canReorderItem(item)) return card;
        return DragTarget<String>(
          onWillAcceptWithDetails: (details) => details.data != item.stableKey,
          onAcceptWithDetails:
              (details) => unawaited(moveItemBefore(details.data, item)),
          builder:
              (context, candidates, _) => EscapableDraggable<String>(
                data: item.stableKey,
                feedback: Icon(
                  Icons.push_pin_rounded,
                  color: context.chessColors.accent,
                ),
                child: Opacity(
                  opacity: candidates.isEmpty ? 1 : .65,
                  child: card,
                ),
              ),
        );
      }

      final row =
          phone
              ? _PhoneLibraryCard(
                key: ValueKey('library-home:${item.stableKey}'),
                title: displayTitle(item),
                subtitle:
                    item.folder != null && isFolder
                        ? _phoneChildCount(childrenOfItem(item).length)
                        : item.subtitleForKind(iconKind) ??
                            (item.isTwic ? 'Master games' : 'Database'),
                secondary:
                    folder?.isSubscribed == true
                        ? folder?.ownerDisplayName
                        : null,
                kind: iconKind,
                pinned: item.userPinned,
                onTap: openItem,
                onMore: actions,
                onPreview:
                    item.isTwic
                        ? () {
                          onSelectFolder(kTwicFolder);
                          onPreviewSelected?.call();
                        }
                        : null,
              )
              : pinnedCard
              ? Builder(
                key: ValueKey('library-pin:${item.stableKey}'),
                builder: shortcut,
              )
              : view == _DatabaseBoardView.grid
              ? _DatabaseBoardTile(
                key: ValueKey('library-tile:${item.stableKey}'),
                title: item.title,
                subtitle: item.subtitleForKind(iconKind),
                iconKind: iconKind,
                pinned: item.isPinned,
                selected: selected,
                source: item.sourceLabel,
                onOpen: openItem,
                onContextMenu: actions,
              )
              : _DatabaseBoardRow(
                key: ValueKey('library-home:${item.stableKey}'),
                title: item.title,
                details:
                    item.count != null && !isFolder
                        ? formatCompactCount(item.count!)
                        : item.catalogDetails(iconKind),
                source: item.sourceLabel,
                lastOpened:
                    lastOpened == null ? 'Never' : _relativeTime(lastOpened),
                iconKind: iconKind,
                columns: columns!,
                pinned: item.isPinned,
                selected: selected,
                onSelect: selectItem,
                onOpen: openItem,
                onContextMenu: actions,
                reorderKey: canReorderItem(item) ? item.stableKey : null,
                onMoveBefore:
                    canReorderItem(item)
                        ? (draggedKey) =>
                            unawaited(moveItemBefore(draggedKey, item))
                        : null,
              );
      if (folder == null) return row;
      return FolderDropTarget(
        enabled: isWritableLibraryFolder(folder),
        folderName: folder.name,
        onAcceptPaths:
            (paths) => quickImportPathsToFolder(
              context: context,
              ref: ref,
              folder: folder,
              paths: paths,
            ),
        child: row,
      );
    }

    final localHome =
        !phone &&
        atRoot &&
        !searching &&
        !foldersOnly &&
        !recent &&
        sourceFilter == LibraryDatabaseCatalogSourceFilter.local;
    final filteredOut = catalogFiltered && visibleItems.isEmpty && !localHome;
    final openFolder = folders.firstWhereOrNull((f) => f.id == currentFolderId);
    // Where new databases can go: the root and the reader's own folders.
    final canAdd =
        !recent &&
        !searching &&
        !foldersOnly &&
        currentLocalGroup == null &&
        (openFolder == null || isWritableLibraryFolder(openFolder));
    final addActions = _LibraryEmptyActions(
      primaryLabel: 'Create database',
      primaryIcon: Icons.add_rounded,
      onPrimary: onNewDatabase,
      onImport: onImport,
    );
    final empty = _LibraryEmpty(
      icon: filteredOut ? Icons.search_off_rounded : Icons.folder_open_outlined,
      action: canAdd && !filteredOut && !localHome ? addActions : null,
      title:
          localHome
              ? 'No local databases yet'
              : filteredOut
              ? 'No matching databases'
              : recent
              ? 'No recent databases'
              : foldersOnly
              ? 'No folders yet'
              : openFolder != null
              ? 'This folder is empty'
              : currentLocalGroup != null
              ? 'This section is empty'
              : 'No databases yet',
      message:
          localHome
              ? 'Use Import to add a chess file from this device.'
              : filteredOut
              ? 'Try another search or source filter.'
              : recent
              ? 'Databases you open will appear here.'
              : foldersOnly
              ? 'Choose New to create a folder.'
              : currentLocalGroup != null
              ? 'Import PGN files here.'
              : !canAdd
              ? 'Nothing has been added here yet.'
              : openFolder == null
              ? 'Create a database for your games, or import chess files.'
              : 'Create a database for your games, or import PGN files.',
    );

    Future<void> openBlankMenu(Offset position) async {
      final action = await showDesktopContextMenu<VoidCallback>(
        context: context,
        position: position,
        width: 220,
        entries: [
          DesktopContextMenuItem(
            value: onNewDatabase,
            icon: Icons.add_rounded,
            label: 'Create database',
          ),
          DesktopContextMenuItem(
            value: onNewFolder,
            icon: Icons.create_new_folder_outlined,
            label: 'New folder',
          ),
          DesktopContextMenuItem(
            value: onImport,
            icon: Icons.file_upload_outlined,
            label: 'Import files',
          ),
        ],
      );
      if (context.mounted) action?.call();
    }

    // Built outside the LayoutBuilder below: the grid never reads the width,
    // so a resize frame hands back this same instance and no tile rebuilds.
    final Widget? gridBody =
        view == _DatabaseBoardView.grid
            ? DesktopScrollHost(
              child: ListView(
                physics: const DesktopScrollPhysics(),
                padding: const EdgeInsets.only(bottom: 16),
                children: [
                  if (visibleItems.isNotEmpty)
                    Wrap(
                      spacing: 10,
                      runSpacing: 10,
                      children: [
                        for (final item in visibleItems)
                          buildBoardRow(item, null),
                      ],
                    )
                  else
                    Padding(
                      padding: const EdgeInsets.only(top: 28),
                      child: empty,
                    ),
                ],
              ),
            )
            : null;

    Widget listBody() => ValueListenableBuilder<Map<String, double>>(
      valueListenable: liveColumnWidths,
      builder:
          (context, liveWidths, _) => LayoutBuilder(
            builder: (context, constraints) {
              final columns = libraryDatabaseCatalogColumns(
                constraints.maxWidth,
                savedWidths:
                    liveWidths.isEmpty
                        ? focusState.catalogColumnWidths
                        : {...focusState.catalogColumnWidths, ...liveWidths},
              );
              return Column(
                children: [
                  _DatabaseBoardListHeader(
                    order: order,
                    ascending: ascending.value,
                    onSort: (next) {
                      ascending.value =
                          order == next
                              ? !ascending.value
                              : next == _CatalogOrder.name ||
                                  next == _CatalogOrder.source;
                      sortBy.value = next;
                    },
                    columns: columns,
                    onResetWidths:
                        focusState.catalogColumnWidths.isNotEmpty
                            ? () {
                              unawaited(
                                ref
                                    .read(myDatabasesFocusProvider.notifier)
                                    .resetCatalogColumnWidths()
                                    .catchError((Object error) {
                                      if (kDebugMode) {
                                        debugPrint(
                                          'Library Home column reset '
                                          'failed: $error',
                                        );
                                      }
                                    }),
                              );
                            }
                            : null,
                    // A drag only moves the live width; the
                    // saved width (a full focus-state write)
                    // lands once, when the drag ends.
                    onColumnWidthChanged: (key, width) {
                      liveColumnWidths.value = {
                        ...liveColumnWidths.value,
                        key: width,
                      };
                    },
                    onColumnWidthCommitted: (key, width) {
                      unawaited(
                        ref
                            .read(myDatabasesFocusProvider.notifier)
                            .setCatalogColumnWidth(key, width)
                            .catchError((Object error) {
                              if (kDebugMode) {
                                debugPrint(
                                  'Library Home column width '
                                  'persist failed: $error',
                                );
                              }
                            })
                            .whenComplete(() {
                              // Cleared after the saved width
                              // lands so the column does not
                              // flash back for a frame.
                              final live = {...liveColumnWidths.value}
                                ..remove(key);
                              liveColumnWidths.value = live;
                            }),
                      );
                    },
                  ),

                  Expanded(
                    child:
                        visibleItems.isEmpty
                            ? Center(child: empty)
                            : DesktopScrollHost(
                              child: ListView.builder(
                                key: ValueKey((
                                  currentFolderId,
                                  currentLocalGroupId,
                                  sourceFilter,
                                  foldersOnly,
                                  searching,
                                )),
                                physics: const DesktopScrollPhysics(),
                                itemExtent: 48,
                                itemCount: visibleItems.length,
                                itemBuilder:
                                    (context, index) => buildBoardRow(
                                      visibleItems[index],
                                      columns,
                                    ),
                              ),
                            ),
                  ),
                ],
              );
            },
          ),
    );
    final title =
        recent
            ? 'Recent'
            : searching
            ? 'Search results'
            : foldersOnly
            ? 'Folders'
            : currentLocalGroup?.label ??
                folders
                    .firstWhereOrNull((f) => f.id == currentFolderId)
                    ?.name ??
                switch (sourceFilter) {
                  LibraryDatabaseCatalogSourceFilter.all => 'Databases',
                  LibraryDatabaseCatalogSourceFilter.cloud => 'Cloud databases',
                  LibraryDatabaseCatalogSourceFilter.local => 'Local databases',
                };
    Widget desktopBody() => LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxWidth < 620;
        final showPins = pins.isNotEmpty && constraints.maxHeight >= 350;
        return Padding(
          padding: EdgeInsets.fromLTRB(
            compact ? 12 : 24,
            showPins ? 18 : 12,
            compact ? 12 : 24,
            8,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (showPins) ...[
                _LibraryShelf(
                  count: pins.length,
                  collapsed: pinsCollapsed.value,
                  onToggle: () => pinsCollapsed.value = !pinsCollapsed.value,
                  card: (i) => buildBoardRow(pins[i], null, pinnedCard: true),
                ),
                const SizedBox(height: 14),
              ],
              _CatalogControls(
                title: title,
                count: visibleItems.length,
                filter: sourceFilter,
                view: view,
                onFilter: onSourceFilterChanged,
                onView: onViewChanged,
                onBack: (!atRoot || recent) ? onBack : null,
                showSources: atRoot,
                browseFolders: foldersOnly,
                onBrowseFolders:
                    atRoot && !recent && !searching
                        ? () => browseFolders.value = !browseFolders.value
                        : null,
              ),
              const SizedBox(height: 12),
              Expanded(
                child: _BlankAreaMenu(
                  onOpen: canAdd ? openBlankMenu : null,
                  child: gridBody ?? listBody(),
                ),
              ),
            ],
          ),
        );
      },
    );

    return DragTarget<LibraryDatabaseDragPayload>(
      onWillAcceptWithDetails: (_) => true,
      onAcceptWithDetails: (details) => onDropDatabase(details.data),
      builder: (context, candidates, _) {
        final isHovering = candidates.isNotEmpty;
        return AnimatedContainer(
          duration: _kLibraryHoverColorDuration,
          curve: _kLibraryHoverColorCurve,
          color:
              phone
                  ? context.chessColors.background
                  : context.chessColors.panel,
          foregroundDecoration:
              isHovering
                  ? BoxDecoration(
                    border: Border.all(
                      color: context.chessColors.accent.withValues(alpha: 0.70),
                      width: 2,
                    ),
                  )
                  : null,
          child:
              phone
                  ? _PhoneLibraryList(
                    key: ValueKey((currentFolderId, currentLocalGroupId)),
                    count: visibleItems.length,
                    showLikes: showLikes,
                    onMyLikes: onMyLikes,
                    loading: includesCloud && !cloudCatalogReady,
                    filtered: catalogFiltered,
                    emptyActions:
                        canAdd && !catalogFiltered ? addActions : null,
                    itemBuilder:
                        (context, index) =>
                            buildBoardRow(visibleItems[index], null),
                  )
                  : desktopBody(),
        );
      },
    );
  }
}

class _LibraryBlockingProgressOverlay extends StatelessWidget {
  const _LibraryBlockingProgressOverlay({
    required this.title,
    required this.progress,
  });

  final String title;
  final LocalChessScanProgress progress;

  @override
  Widget build(BuildContext context) {
    return AbsorbPointer(
      child: ColoredBox(
        color: kBlackColor.withValues(alpha: 0.72),
        child: Center(
          child: Container(
            width: 340,
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: context.chessColors.hover,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: context.chessColors.divider),
              boxShadow: [
                BoxShadow(
                  color: kBlackColor.withValues(alpha: 0.35),
                  blurRadius: 24,
                  offset: const Offset(0, 12),
                ),
              ],
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    SizedBox(
                      width: 22,
                      height: 22,
                      child: DesktopSpinner(
                        strokeWidth: 2.4,
                        value:
                            progress.fraction <= 0 || progress.fraction >= 1
                                ? null
                                : progress.fraction,
                        valueColor: AlwaysStoppedAnimation(
                          context.chessColors.accent,
                        ),
                        backgroundColor: context.chessColors.foreground
                            .withValues(alpha: 0.10),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        title,
                        style: TextStyle(
                          color: context.chessColors.foreground,
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    Text(
                      '${progress.percent}%',
                      style: TextStyle(
                        color: context.chessColors.secondary,
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                ClipRRect(
                  borderRadius: BorderRadius.circular(999),
                  child: LinearProgressIndicator(
                    minHeight: 4,
                    value: progress.fraction,
                    backgroundColor: context.chessColors.foreground.withValues(
                      alpha: 0.10,
                    ),
                    valueColor: AlwaysStoppedAnimation(
                      context.chessColors.accent,
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  progress.message,
                  style: TextStyle(
                    color: context.chessColors.secondary,
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ConfirmDeleteLocalDatabaseDialog extends StatelessWidget {
  const _ConfirmDeleteLocalDatabaseDialog({required this.entry});

  final LocalLibraryEntry entry;

  @override
  Widget build(BuildContext context) {
    final isPlayerDatabase = localLibraryEntryBelongsToPlayerWorkspace(entry);
    final playerLabel = entry.groupLabel?.trim();
    final details =
        isPlayerDatabase
            ? 'This deletes the local database source and its generated cache from $hostLocalStorageName. It also removes this source from ${playerLabel == null || playerLabel.isEmpty ? 'the player' : playerLabel} in Players.\n\nDeleting sources one by one leaves the player in Players. Only deleting the whole player folder removes the player.\n\n${entry.path}'
            : 'This deletes the local database source and its generated cache from $hostLocalStorageName. This cannot be undone.\n\n${entry.path}';
    return Center(
      child: Container(
        width: 440,
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
        decoration: BoxDecoration(
          color: context.chessColors.panel,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: context.chessColors.divider),
          boxShadow: [
            BoxShadow(
              color: kBlackColor.withValues(alpha: 0.42),
              blurRadius: 24,
              offset: const Offset(0, 8),
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(
                  Icons.delete_forever_outlined,
                  color: context.chessColors.error,
                  size: 20,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Delete ${entry.displayName} from computer?',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: context.chessColors.foreground,
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Text(
              details,
              style: TextStyle(
                color: context.chessColors.secondary,
                fontSize: 12,
                height: 1.45,
              ),
            ),
            const SizedBox(height: 18),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                DesktopDialogButton(
                  label: 'Cancel',
                  icon: Icons.close_rounded,
                  onPress: () => Navigator.of(context).pop(false),
                ),
                const SizedBox(width: 8),
                DesktopDialogButton(
                  label: 'Delete',
                  icon: Icons.delete_outline_rounded,
                  tone: DesktopDialogButtonTone.danger,
                  onPress: () => Navigator.of(context).pop(true),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _ConfirmRemoveLocalDatabaseDialog extends StatelessWidget {
  const _ConfirmRemoveLocalDatabaseDialog({required this.entry});

  final LocalLibraryEntry entry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Container(
        width: 440,
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
        decoration: BoxDecoration(
          color: context.chessColors.panel,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: context.chessColors.divider),
          boxShadow: [
            BoxShadow(
              color: kBlackColor.withValues(alpha: 0.42),
              blurRadius: 24,
              offset: const Offset(0, 8),
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(
                  Icons.remove_circle_outline_rounded,
                  color: context.chessColors.accent,
                  size: 20,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Remove ${entry.displayName}?',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: context.chessColors.foreground,
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Text(
              'This removes the database from Library Home only. The original '
              'files stay on your computer and can be added again later.\n\n'
              '${entry.path}',
              style: TextStyle(
                color: context.chessColors.secondary,
                fontSize: 12,
                height: 1.45,
              ),
            ),
            const SizedBox(height: 18),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                DesktopDialogButton(
                  label: 'Cancel',
                  icon: Icons.close_rounded,
                  onPress: () => Navigator.of(context).pop(false),
                ),
                const SizedBox(width: 8),
                DesktopDialogButton(
                  label: 'Remove',
                  icon: Icons.remove_circle_outline_rounded,
                  onPress: () => Navigator.of(context).pop(true),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _ConfirmDeleteLocalFolderDialog extends StatelessWidget {
  const _ConfirmDeleteLocalFolderDialog({required this.group});

  final _LocalLibraryEntryGroup group;

  @override
  Widget build(BuildContext context) {
    final count = group.entries.length;
    final databaseLabel = count == 1 ? 'database' : 'databases';
    final isPlayerFolder = localLibraryGroupBelongsToPlayerWorkspace(
      groupId: group.id,
      entries: group.entries,
    );
    final details =
        isPlayerFolder
            ? 'This is a Players folder. Deleting it removes ${group.label} from Players and deletes all $count local $databaseLabel, generated cache, and PGN files from $hostLocalStorageName. This cannot be undone.'
            : 'This deletes all $count local $databaseLabel in this folder, '
                'their generated cache, and their PGN files from $hostLocalStorageName. '
                'This cannot be undone.';
    return Center(
      child: Container(
        width: 460,
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
        decoration: BoxDecoration(
          color: context.chessColors.panel,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: context.chessColors.divider),
          boxShadow: [
            BoxShadow(
              color: kBlackColor.withValues(alpha: 0.42),
              blurRadius: 24,
              offset: const Offset(0, 8),
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(
                  Icons.delete_forever_outlined,
                  color: context.chessColors.error,
                  size: 20,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Delete ${group.label}?',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: context.chessColors.foreground,
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Text(
              details,
              style: TextStyle(
                color: context.chessColors.secondary,
                fontSize: 12,
                height: 1.45,
              ),
            ),
            const SizedBox(height: 18),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                DesktopDialogButton(
                  label: 'Cancel',
                  icon: Icons.close_rounded,
                  onPress: () => Navigator.of(context).pop(false),
                ),
                const SizedBox(width: 8),
                DesktopDialogButton(
                  label: 'Delete folder',
                  icon: Icons.delete_outline_rounded,
                  tone: DesktopDialogButtonTone.danger,
                  onPress: () => Navigator.of(context).pop(true),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _DatabaseBoardItem {
  const _DatabaseBoardItem.cloud({
    required this.folder,
    required this.count,
    this.userPinned = false,
  }) : entry = null,
       localGroup = null;

  const _DatabaseBoardItem.local({
    required this.entry,
    required this.count,
    this.userPinned = false,
  }) : folder = null,
       localGroup = null;

  const _DatabaseBoardItem.localGroup({
    required this.localGroup,
    required this.count,
    this.userPinned = false,
  }) : folder = null,
       entry = null;

  final LibraryFolder? folder;
  final LocalLibraryEntry? entry;
  final _LocalLibraryEntryGroup? localGroup;
  final int? count;
  final bool userPinned;

  bool get isTwic => folder?.id == kTwicBookId;

  bool get isPinned =>
      userPinned || isTwic || (folder?.isPermanentLibraryFolder ?? false);

  String get stableKey {
    final cloudFolder = folder;
    if (cloudFolder != null) return 'cloud:${cloudFolder.id}';
    final localEntry = entry;
    if (localEntry != null) return libraryLocalDatabasePinKey(localEntry.path);
    return 'group:${localGroup!.id}';
  }

  LibraryDatabaseCatalogSource get catalogSource {
    return folder == null
        ? LibraryDatabaseCatalogSource.local
        : LibraryDatabaseCatalogSource.cloud;
  }

  String get sourceLabel {
    return catalogSource == LibraryDatabaseCatalogSource.cloud
        ? 'Cloud'
        : 'Local';
  }

  String get title => folder?.name ?? localGroup?.label ?? entry!.displayName;

  String catalogDetails(_DatabaseBoardIconKind kind) {
    final group = localGroup;
    if (group != null) {
      final databaseCount = group.entries.length;
      final databaseLabel = databaseCount == 1 ? 'database' : 'databases';
      final games = count;
      if (games == null) return '$databaseCount $databaseLabel';
      return '$databaseCount $databaseLabel · '
          '${formatCompactCount(games)} ${games == 1 ? 'game' : 'games'}';
    }
    final games = count;
    final gamesLabel =
        games == null
            ? (entry == null ? '' : 'Not indexed')
            : '${formatCompactCount(games)} ${games == 1 ? 'game' : 'games'}';
    if (kind == _DatabaseBoardIconKind.subscribedDatabase &&
        gamesLabel.isNotEmpty) {
      return '$gamesLabel · read-only';
    }
    return gamesLabel;
  }

  int sectionRank(List<LibraryFolder> folders) {
    if (isPinned) return 0;
    if (iconKind(folders) == _DatabaseBoardIconKind.folder) return 1;
    return 2;
  }

  String sectionLabel(List<LibraryFolder> folders) {
    return switch (sectionRank(folders)) {
      0 => 'Pinned',
      1 => 'Folders',
      _ => 'Databases',
    };
  }

  String? get subtitle {
    final group = localGroup;
    if (group != null) {
      final databases = group.entries.length;
      final databaseLabel = databases == 1 ? 'database' : 'databases';
      final games = count;
      if (games == null) return '$databases $databaseLabel';
      final gameLabel = games == 1 ? 'game' : 'games';
      return '$databases $databaseLabel · ${formatCompactCount(games)} $gameLabel';
    }
    final localEntry = entry;
    if (localEntry != null) {
      return localLibraryEntryStatusLine(localEntry, count: count);
    }
    return null;
  }

  /// Kind-aware fallback when [subtitle] is null (typical cloud folders).
  String? subtitleForKind(_DatabaseBoardIconKind kind) {
    final existing = subtitle;
    if (existing != null && existing.isNotEmpty) return existing;
    final games = count;
    final gamesLabel =
        games == null
            ? null
            : '${formatCompactCount(games)} ${games == 1 ? 'game' : 'games'}';
    return switch (kind) {
      _DatabaseBoardIconKind.folder => gamesLabel,
      _DatabaseBoardIconKind.twic => gamesLabel,
      _DatabaseBoardIconKind.subscribedDatabase =>
        gamesLabel == null ? 'Read-only' : '$gamesLabel · read-only',
      _DatabaseBoardIconKind.localDatabase => gamesLabel,
      _DatabaseBoardIconKind.cloudDatabase => gamesLabel,
    };
  }

  _DatabaseBoardIconKind iconKind(List<LibraryFolder> folders) {
    final f = folder;
    if (localGroup != null) return _DatabaseBoardIconKind.folder;
    if (f == null) return _DatabaseBoardIconKind.localDatabase;
    return _cloudFolderIconKind(f, folders, gameCount: count);
  }
}

/// Stable database ordering inside a Players-generated Library folder.
///
/// Kept as a public test seam because this ordering is part of the
/// Players↔Library synchronization contract.
@visibleForTesting
int comparePlayerWorkspaceLibraryEntries(
  LocalLibraryEntry a,
  LocalLibraryEntry b,
) {
  final aCombined = localLibraryEntryIsPlayerWorkspaceCombined(a);
  final bCombined = localLibraryEntryIsPlayerWorkspaceCombined(b);
  if (aCombined != bCombined) return aCombined ? -1 : 1;
  final byName = a.displayName.toLowerCase().compareTo(
    b.displayName.toLowerCase(),
  );
  if (byName != 0) return byName;
  return a.path.toLowerCase().compareTo(b.path.toLowerCase());
}

class _LocalLibraryEntryGroup {
  const _LocalLibraryEntryGroup({
    required this.id,
    required this.label,
    required this.entries,
  });

  final String id;
  final String label;
  final List<LocalLibraryEntry> entries;

  int? get gameCount {
    var total = 0;
    var hasAny = false;
    for (final entry in entries) {
      final count = entry.gameCount;
      if (count == null) continue;
      total += count;
      hasAny = true;
    }
    return hasAny ? total : null;
  }
}

List<_LocalLibraryEntryGroup> _localLibraryEntryGroups(
  List<LocalLibraryEntry> entries,
) {
  final byId = <String, List<LocalLibraryEntry>>{};
  final labels = <String, String>{};
  for (final entry in entries) {
    final groupId = entry.groupId?.trim();
    if (groupId == null || groupId.isEmpty) continue;
    byId.putIfAbsent(groupId, () => <LocalLibraryEntry>[]).add(entry);
    final label = entry.groupLabel?.trim();
    if (label != null && label.isNotEmpty) labels[groupId] = label;
  }
  final groups = <_LocalLibraryEntryGroup>[
    for (final item in byId.entries)
      _LocalLibraryEntryGroup(
        id: item.key,
        label: labels[item.key] ?? 'Local databases',
        entries: item.value,
      ),
  ];
  groups.sort((a, b) => a.label.toLowerCase().compareTo(b.label.toLowerCase()));
  return groups;
}

@visibleForTesting
bool localLibraryGroupBelongsToPlayerWorkspace({
  required String groupId,
  required List<LocalLibraryEntry> entries,
}) {
  if (playerWorkspaceIdFromLocalLibraryGroupId(groupId) != null) {
    return true;
  }
  return entries.any(localLibraryEntryBelongsToPlayerWorkspace);
}

_DatabaseBoardIconKind _cloudFolderIconKind(
  LibraryFolder folder,
  List<LibraryFolder> folders, {
  int? gameCount,
}) {
  if (folder.id == kTwicBookId) return _DatabaseBoardIconKind.twic;
  if (!libraryFolderIsDatabase(folder, folders, gameCount: gameCount)) {
    return _DatabaseBoardIconKind.folder;
  }
  if (folder.isSubscribed) return _DatabaseBoardIconKind.subscribedDatabase;
  return _DatabaseBoardIconKind.cloudDatabase;
}

@visibleForTesting
bool libraryCanRemoveCloudFolderFromBoard(LibraryFolder folder) {
  return folder.id != kTwicBookId && !folder.isPermanentLibraryFolder;
}

/// The container classification lives with the rest of the cloud-container
/// invariants (`library_folder_create_guard.dart`) so the Library panes and the
/// save dialog cannot drift apart; these thin wrappers keep the pane-level call
/// sites and their regressions unchanged.
bool libraryFolderIsDatabase(
  LibraryFolder folder,
  List<LibraryFolder> folders, {
  int? gameCount,
}) => libraryCloudNodeIsDatabase(folder, folders, gameCount: gameCount);

/// The container a new folder/database must be created under while
/// [currentFolderId] is the open cloud node.
///
/// Returns the open node for a folder, and its parent folder for a database
/// node (a database contains games only, and the server's
/// `ensure_parent_node_is_folder()` guard rejects child inserts under one that
/// already holds games). Returns `null` for the library top level.
@visibleForTesting
LibraryFolder? libraryCurrentChildCreateParent(
  String? currentFolderId,
  List<LibraryFolder> folders,
) {
  if (currentFolderId == null) return null;
  final current = folders.firstWhereOrNull(
    (folder) => folder.id == currentFolderId,
  );
  if (current == null) return null;
  return libraryChildCreateTarget(
    current: current,
    folders: folders,
    currentIsDatabase: libraryFolderIsDatabase(current, folders),
  ).parent;
}

enum _DatabaseBoardIconKind {
  cloudDatabase,
  folder,
  localDatabase,
  subscribedDatabase,
  twic,
}

/// Visual hierarchy for Library containers:
/// - **Folder** (amber): can hold folders + databases
/// - **Database** (primary/cyan): holds games only
@immutable
class _LibraryKindChrome {
  const _LibraryKindChrome({
    required this.accent,
    required this.wellFill,
    required this.wellBorder,
    required this.kindLabel,
    required this.kindHint,
  });

  final Color accent;
  final Color wellFill;
  final Color wellBorder;
  final String kindLabel;
  final String kindHint;

  static Color folder(ChessColors colors) =>
      colors.isLight ? colors.highlight : const Color(0xFFF5A524);
  static Color database(ChessColors colors) =>
      colors.isLight ? colors.accent : const Color(0xFF38BDF8);

  static Color local(ChessColors colors) =>
      colors.isLight ? const Color(0xFF6136A4) : const Color(0xFFA78BFA);

  static _LibraryKindChrome forKind(
    _DatabaseBoardIconKind kind,
    ChessColors colors,
  ) {
    final folderAmber = folder(colors);
    final databaseCyan = database(colors);
    final localViolet = local(colors);
    final twicTeal =
        colors.isLight ? const Color(0xFF006153) : const Color(0xFF2DD4BF);
    return switch (kind) {
      _DatabaseBoardIconKind.folder => _LibraryKindChrome(
        accent: folderAmber,
        wellFill: folderAmber.withValues(alpha: 0.14),
        wellBorder: folderAmber.withValues(alpha: 0.42),
        kindLabel: 'Folder',
        kindHint: 'Holds folders & databases',
      ),
      _DatabaseBoardIconKind.localDatabase => _LibraryKindChrome(
        accent: localViolet,
        wellFill: localViolet.withValues(alpha: 0.14),
        wellBorder: localViolet.withValues(alpha: 0.42),
        kindLabel: 'Local DB',
        kindHint: 'Games only',
      ),
      _DatabaseBoardIconKind.subscribedDatabase => _LibraryKindChrome(
        accent: databaseCyan,
        wellFill: databaseCyan.withValues(alpha: 0.12),
        wellBorder: databaseCyan.withValues(alpha: 0.40),
        kindLabel: 'Cloud DB',
        kindHint: 'Read-only games',
      ),
      _DatabaseBoardIconKind.twic => _LibraryKindChrome(
        accent: twicTeal,
        wellFill: twicTeal.withValues(alpha: 0.12),
        wellBorder: twicTeal.withValues(alpha: 0.40),
        kindLabel: 'System',
        kindHint: 'ChessEver archive',
      ),
      _DatabaseBoardIconKind.cloudDatabase => _LibraryKindChrome(
        accent: colors.accent,
        wellFill: colors.accent.withValues(alpha: 0.12),
        wellBorder: colors.accent.withValues(alpha: 0.40),
        kindLabel: 'Database',
        kindHint: 'Games only',
      ),
    };
  }
}

class _DatabaseBoardIcon extends StatelessWidget {
  const _DatabaseBoardIcon({
    required this.kind,
    required this.color,
    this.size = 20,
    this.showStorage = false,
  });

  final _DatabaseBoardIconKind kind;
  final Color color;
  final double size;

  // A narrow row has no Source column. Show the local drive here instead.
  final bool showStorage;

  @override
  Widget build(BuildContext context) {
    return switch (kind) {
      _DatabaseBoardIconKind.folder => _FolderHierarchyGlyph(
        color: color,
        size: size,
      ),
      _DatabaseBoardIconKind.twic => Icon(
        Icons.public_rounded,
        color: color,
        size: size * 0.88,
      ),
      _DatabaseBoardIconKind.localDatabase when showStorage => Icon(
        FIcons.hardDrive,
        color: color,
        size: size * .9,
      ),
      _DatabaseBoardIconKind.subscribedDatabase => Stack(
        clipBehavior: Clip.none,
        children: [
          _ChessDatabaseGlyph(color: color, size: size),
          Positioned(
            right: -size * 0.18,
            bottom: -size * 0.12,
            child: Container(
              width: size * 0.52,
              height: size * 0.52,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: context.chessColors.panel,
                shape: BoxShape.circle,
                border: Border.all(color: color.withValues(alpha: 0.55)),
              ),
              child: Icon(
                Icons.cloud_done_rounded,
                color: color,
                size: size * 0.34,
              ),
            ),
          ),
        ],
      ),
      _ => _ChessDatabaseGlyph(color: color, size: size),
    };
  }
}

/// Folder glyph that reads as a *container* (not a database cylinder):
/// open folder shell + nested mini-db chip, so hierarchy is obvious.
class _FolderHierarchyGlyph extends StatelessWidget {
  const _FolderHierarchyGlyph({required this.color, required this.size});

  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned.fill(
            child: Icon(Icons.folder_rounded, color: color, size: size * 0.96),
          ),
          Positioned(
            right: -size * 0.06,
            bottom: -size * 0.04,
            child: Container(
              width: size * 0.48,
              height: size * 0.42,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: context.chessColors.panel,
                borderRadius: BorderRadius.circular(size * 0.10),
                border: Border.all(
                  color: color.withValues(alpha: 0.70),
                  width: 1,
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.28),
                    blurRadius: 3,
                    offset: const Offset(0, 1),
                  ),
                ],
              ),
              child: Icon(
                Icons.table_rows_rounded,
                color: color,
                size: size * 0.26,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ChessDatabaseGlyph extends StatelessWidget {
  const _ChessDatabaseGlyph({required this.color, required this.size});

  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(painter: _ChessDatabaseGlyphPainter(color)),
    );
  }
}

class _ChessDatabaseGlyphPainter extends CustomPainter {
  const _ChessDatabaseGlyphPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 20, size.height / 20);
    final stroke =
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.45
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round;
    final fill =
        Paint()
          ..color = color.withValues(alpha: 0.14)
          ..style = PaintingStyle.fill;
    final squareFill =
        Paint()
          ..color = color.withValues(alpha: 0.42)
          ..style = PaintingStyle.fill;

    final body = Rect.fromLTWH(3.2, 4.4, 13.6, 11.8);
    final top = Rect.fromLTWH(3.2, 2.2, 13.6, 5.0);
    final bottom = Rect.fromLTWH(3.2, 13.7, 13.6, 4.8);

    final path =
        Path()
          ..moveTo(body.left, top.center.dy)
          ..lineTo(body.left, bottom.center.dy)
          ..arcTo(bottom, math.pi, -math.pi, false)
          ..lineTo(body.right, top.center.dy);

    canvas.drawPath(path, fill);
    canvas.drawOval(top, fill);
    canvas.drawPath(path, stroke);
    canvas.drawOval(top, stroke);
    canvas.drawArc(bottom, 0, math.pi, false, stroke);

    const cell = 2.25;
    final boardLeft = body.left + 4.55;
    final boardTop = body.top + 5.25;
    final boardStroke =
        Paint()
          ..color = color.withValues(alpha: 0.72)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.75;
    final board = Rect.fromLTWH(boardLeft, boardTop, cell * 2, cell * 2);
    canvas.drawRect(board, boardStroke);
    canvas.drawRect(Rect.fromLTWH(boardLeft, boardTop, cell, cell), squareFill);
    canvas.drawRect(
      Rect.fromLTWH(boardLeft + cell, boardTop + cell, cell, cell),
      squareFill,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _ChessDatabaseGlyphPainter oldDelegate) {
    return oldDelegate.color != color;
  }
}

const double _kDatabaseBoardTileWidth = 196;
const double _kDatabaseBoardTileHeight = 82;

class _DatabaseBoardTile extends StatefulWidget {
  const _DatabaseBoardTile({
    super.key,
    required this.title,
    required this.iconKind,
    required this.pinned,
    required this.selected,
    required this.source,
    required this.onOpen,
    this.subtitle,
    this.onContextMenu,
  });

  final String title;
  final String? subtitle;
  final _DatabaseBoardIconKind iconKind;
  final bool pinned;
  final bool selected;
  final String source;
  final VoidCallback onOpen;
  final ValueChanged<Offset>? onContextMenu;

  @override
  State<_DatabaseBoardTile> createState() => _DatabaseBoardTileState();
}

class _DatabaseBoardTileState extends State<_DatabaseBoardTile>
    with DeferredPointerStateMixin<_DatabaseBoardTile> {
  final FocusNode _focusNode = FocusNode(debugLabel: 'library-database-tile');
  bool _hovered = false;

  @override
  void dispose() {
    _focusNode.dispose();
    super.dispose();
  }

  void _openFromTile() {
    _focusNode.requestFocus();
    widget.onOpen();
  }

  @override
  Widget build(BuildContext context) {
    final chrome = _LibraryKindChrome.forKind(
      widget.iconKind,
      context.chessColors,
    );
    final isFolder = widget.iconKind == _DatabaseBoardIconKind.folder;
    final borderColor =
        widget.selected
            ? chrome.accent.withValues(alpha: 0.78)
            : _hovered
            ? chrome.accent.withValues(alpha: 0.38)
            : context.chessColors.divider;
    return SizedBox(
      width: _kDatabaseBoardTileWidth,
      height: _kDatabaseBoardTileHeight,
      child: Focus(
        focusNode: _focusNode,
        canRequestFocus: true,
        onKeyEvent: (_, event) {
          if (event is! KeyDownEvent) return KeyEventResult.ignored;
          if (event.logicalKey == LogicalKeyboardKey.enter ||
              event.logicalKey == LogicalKeyboardKey.numpadEnter) {
            _openFromTile();
            return KeyEventResult.handled;
          }
          return KeyEventResult.ignored;
        },
        child: DesktopTooltip(
          message: widget.title,
          child: ClickCursor(
            child: MouseRegion(
              onEnter: (_) => setStateAfterPointerEvent(() => _hovered = true),
              onExit: (_) => setStateAfterPointerEvent(() => _hovered = false),
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: _openFromTile,
                onSecondaryTapUp:
                    widget.onContextMenu == null
                        ? null
                        : (details) =>
                            widget.onContextMenu!(details.globalPosition),
                child: MotionCard(
                  borderRadius: 10,
                  // Same 140 ms easeOutCubic as MotionCard's contact shadow so
                  // fill, border and shadow arrive together.
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 140),
                    curve: Curves.easeOutCubic,
                    padding: const EdgeInsets.fromLTRB(10, 9, 10, 8),
                    decoration: BoxDecoration(
                      color:
                          widget.selected
                              ? chrome.accent.withValues(alpha: 0.12)
                              : (_hovered
                                  ? context.chessColors.hover
                                  : context.chessColors.panel),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: borderColor),
                      // Left edge accent encodes kind (folder amber vs DB primary).
                      boxShadow:
                          widget.selected
                              ? [
                                BoxShadow(
                                  color: chrome.accent.withValues(alpha: 0.20),
                                  blurRadius: 16,
                                  offset: const Offset(0, 5),
                                ),
                              ]
                              : null,
                    ),
                    child: Row(
                      children: [
                        // Kind well — folders are rounded-square “containers”,
                        // databases are slightly rounder “records”.
                        Container(
                          width: 34,
                          height: 34,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: chrome.wellFill,
                            borderRadius: BorderRadius.circular(
                              isFolder ? 8 : 10,
                            ),
                            border: Border.all(color: chrome.wellBorder),
                          ),
                          child: _DatabaseBoardIcon(
                            kind: widget.iconKind,
                            color: chrome.accent,
                            size: 18,
                          ),
                        ),
                        const SizedBox(width: 9),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      widget.title,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: context.chessColors.foreground,
                                        fontSize: 13,
                                        fontWeight: FontWeight.w800,
                                        height: 1.15,
                                      ),
                                    ),
                                  ),
                                  if (widget.pinned) ...[
                                    const SizedBox(width: 5),
                                    Icon(
                                      Icons.push_pin_rounded,
                                      size: 13,
                                      color: chrome.accent,
                                    ),
                                  ],
                                ],
                              ),
                              const SizedBox(height: 5),
                              _CatalogSourceLabel(widget.source),
                              if (widget.subtitle != null) ...[
                                const SizedBox(height: 4),
                                Text(
                                  widget.subtitle!,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: context.chessColors.subduedText(
                                      darkAlpha: 0.62,
                                    ),
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w600,
                                    height: 1.15,
                                  ),
                                ),
                              ],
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
        ),
      ),
    );
  }
}

class _DatabaseBoardListHeader extends StatelessWidget {
  const _DatabaseBoardListHeader({
    required this.columns,
    required this.order,
    required this.ascending,
    required this.onSort,
    required this.onColumnWidthChanged,
    required this.onColumnWidthCommitted,
    required this.onResetWidths,
  });

  final LibraryDatabaseCatalogColumns columns;
  final _CatalogOrder? order;
  final bool ascending;
  final ValueChanged<_CatalogOrder> onSort;
  final VoidCallback? onResetWidths;

  /// Live width on each drag movement.
  final void Function(String key, double width) onColumnWidthChanged;

  /// Final width once the drag ends.
  final void Function(String key, double width) onColumnWidthCommitted;

  @override
  Widget build(BuildContext context) {
    if (isCompactWebLayout(context)) return const SizedBox.shrink();
    final style = kLibraryCatalogHeaderStyle(context).copyWith(
      color: context.chessColors.secondary,
      fontSize: 11.5,
      fontWeight: FontWeight.w600,
    );
    return LibraryCatalogHeaderStrip(
      child: _DatabaseBoardColumnsLayout(
        columns: columns,
        leading: const SizedBox.shrink(),
        name: _ResizableDatabaseHeaderCell(
          label: 'Name',
          onSort: () => onSort(_CatalogOrder.name),
          ascending: order == _CatalogOrder.name ? ascending : null,
          width: columns.nameWidth,
          style: style,
          onChanged: (width) => onColumnWidthChanged('name', width),
          onCommitted: (width) => onColumnWidthCommitted('name', width),
        ),
        details: _ResizableDatabaseHeaderCell(
          label: 'Games',
          onSort: () => onSort(_CatalogOrder.games),
          ascending: order == _CatalogOrder.games ? ascending : null,
          width: columns.gamesWidth,
          style: style,
          onChanged: (width) => onColumnWidthChanged('games', width),
          onCommitted: (width) => onColumnWidthCommitted('games', width),
        ),
        source: _ResizableDatabaseHeaderCell(
          label: 'Source',
          onSort: () => onSort(_CatalogOrder.source),
          ascending: order == _CatalogOrder.source ? ascending : null,
          width: columns.sourceWidth,
          style: style,
          onChanged: (width) => onColumnWidthChanged('source', width),
          onCommitted: (width) => onColumnWidthCommitted('source', width),
        ),
        lastOpened: _ResizableDatabaseHeaderCell(
          label: 'Last opened',
          onSort: () => onSort(_CatalogOrder.opened),
          ascending: order == _CatalogOrder.opened ? ascending : null,
          width: columns.lastOpenedWidth,
          style: style,
          onChanged: (width) => onColumnWidthChanged('lastOpened', width),
          onCommitted: (width) => onColumnWidthCommitted('lastOpened', width),
        ),
        trailing:
            onResetWidths == null
                ? const SizedBox.shrink()
                : library_ui.DesktopHeaderIconButton(
                  unboxed: true,
                  icon: Icons.restart_alt_rounded,
                  message: 'Reset column widths',
                  onPress: onResetWidths,
                ),
      ),
    );
  }
}

class _ResizableDatabaseHeaderCell extends StatefulWidget {
  const _ResizableDatabaseHeaderCell({
    required this.label,
    required this.ascending,
    required this.onSort,
    required this.width,
    required this.style,
    required this.onChanged,
    required this.onCommitted,
  });

  final String label;
  final bool? ascending;
  final VoidCallback onSort;
  final double width;
  final TextStyle style;
  final ValueChanged<double> onChanged;
  final ValueChanged<double> onCommitted;

  @override
  State<_ResizableDatabaseHeaderCell> createState() =>
      _ResizableDatabaseHeaderCellState();
}

class _ResizableDatabaseHeaderCellState
    extends State<_ResizableDatabaseHeaderCell> {
  late double _dragWidth = widget.width;

  @override
  void didUpdateWidget(covariant _ResizableDatabaseHeaderCell oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.width != widget.width) _dragWidth = widget.width;
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: FButton.raw(
            onPress: widget.onSort,
            style: FButtonStyle.ghost(),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(
                  child: Text(
                    widget.label,
                    overflow: TextOverflow.ellipsis,
                    maxLines: 1,
                    style: widget.style,
                  ),
                ),
                if (widget.ascending != null) ...[
                  const SizedBox(width: 4),
                  Icon(
                    widget.ascending!
                        ? Icons.arrow_upward_rounded
                        : Icons.arrow_downward_rounded,
                    color: context.chessColors.secondary,
                    size: 13,
                  ),
                ],
              ],
            ),
          ),
        ),
        Align(
          alignment: Alignment.centerRight,
          child: MouseRegion(
            cursor: SystemMouseCursors.resizeColumn,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onHorizontalDragStart:
                  (_) => _dragWidth = context.size?.width ?? widget.width,
              onHorizontalDragUpdate: (details) {
                _dragWidth += details.delta.dx;
                widget.onChanged(_dragWidth);
              },
              onHorizontalDragEnd: (_) => widget.onCommitted(_dragWidth),
              child: const SizedBox(width: 7, height: double.infinity),
            ),
          ),
        ),
      ],
    );
  }
}

@visibleForTesting
Widget buildLibraryDatabaseCatalogRowForTest({
  required String title,
  required VoidCallback onSelect,
  required VoidCallback onOpen,
  required ValueChanged<Offset> onContextMenu,
  VoidCallback? onPreview,
  bool? expanded,
  VoidCallback? onToggleExpanded,
  ValueChanged<bool>? onSetExpanded,
  LibraryDatabaseCatalogColumns columns = const LibraryDatabaseCatalogColumns(
    showSource: true,
    showLastOpened: true,
  ),
}) {
  return _DatabaseBoardRow(
    title: title,
    details: '1 game',
    source: 'Local',
    lastOpened: 'Never',
    iconKind:
        expanded == null
            ? _DatabaseBoardIconKind.localDatabase
            : _DatabaseBoardIconKind.folder,
    expanded: expanded,
    onToggleExpanded: onToggleExpanded,
    onSetExpanded: onSetExpanded,
    columns: columns,
    pinned: false,
    selected: false,
    onSelect: onSelect,
    onOpen: onOpen,
    onContextMenu: onContextMenu,
    onPreview: onPreview,
  );
}

class _DatabaseBoardRow extends StatefulWidget {
  const _DatabaseBoardRow({
    super.key,
    this.expanded,
    this.onToggleExpanded,
    this.onSetExpanded,
    required this.title,
    required this.details,
    required this.source,
    required this.lastOpened,
    required this.iconKind,
    required this.columns,
    required this.pinned,
    required this.selected,
    required this.onSelect,
    required this.onOpen,
    this.onContextMenu,
    this.onPreview,
    this.reorderKey,
    this.onMoveBefore,
  });

  final String title;
  final String details;
  final String source;
  final String lastOpened;
  final _DatabaseBoardIconKind iconKind;
  final LibraryDatabaseCatalogColumns columns;
  final bool? expanded;
  final VoidCallback? onToggleExpanded;
  final ValueChanged<bool>? onSetExpanded;
  final bool pinned;
  final bool selected;
  final VoidCallback onSelect;
  final VoidCallback onOpen;
  final ValueChanged<Offset>? onContextMenu;
  final VoidCallback? onPreview;
  final String? reorderKey;
  final ValueChanged<String>? onMoveBefore;

  @override
  State<_DatabaseBoardRow> createState() => _DatabaseBoardRowState();
}

class _DatabaseBoardRowState extends State<_DatabaseBoardRow> {
  @override
  Widget build(BuildContext context) {
    final compact = isCompactWebLayout(context);
    final chrome = _LibraryKindChrome.forKind(
      widget.iconKind,
      context.chessColors,
    );
    final row = LibraryCatalogRowFrame(
      selected: widget.selected,
      semanticsLabel:
          '${widget.title}, ${widget.details}, ${widget.source}, '
          '${widget.lastOpened}',
      focusDebugLabel: 'library-database-row',
      height: compact ? 56 : 48,
      openOnTap: compact || widget.expanded == null,
      expanded: widget.expanded,
      onToggleExpanded: widget.onToggleExpanded,
      onSetExpanded: widget.onSetExpanded,
      onSelect: widget.onSelect,
      onOpen: widget.onOpen,
      onContextMenu: widget.onContextMenu,
      builder:
          (context, hovered) =>
              compact
                  ? _compactRow(chrome)
                  : _DatabaseBoardColumnsLayout(
                    columns: widget.columns,
                    leading: Stack(
                      alignment: Alignment.center,
                      children: [
                        AnimatedOpacity(
                          duration: _kLibraryHoverColorDuration,
                          curve: _kLibraryHoverColorCurve,
                          opacity: hovered && widget.reorderKey != null ? 0 : 1,
                          child: SizedBox.square(
                            dimension: 27,
                            child: Center(
                              child: _DatabaseBoardIcon(
                                kind: widget.iconKind,
                                color: chrome.accent,
                                size: 19,
                                showStorage: !widget.columns.showSource,
                              ),
                            ),
                          ),
                        ),
                        // The handle cross-fades with the well on the same timeline
                        // (it used to pop in while the well faded out). It stays
                        // mounted and ignores the pointer while the row is idle.
                        if (widget.reorderKey != null)
                          IgnorePointer(
                            ignoring: !hovered,
                            child: AnimatedOpacity(
                              duration: _kLibraryHoverColorDuration,
                              curve: _kLibraryHoverColorCurve,
                              opacity: hovered ? 1 : 0,
                              child: EscapableDraggable<String>(
                                data: widget.reorderKey!,
                                feedback: Material(
                                  color: Colors.transparent,
                                  child: Icon(
                                    Icons.drag_indicator_rounded,
                                    size: 18,
                                    color: context.chessColors.accent,
                                  ),
                                ),
                                childWhenDragging: const SizedBox(
                                  width: 27,
                                  height: 27,
                                ),
                                child: DesktopTooltip(
                                  message: 'Drag to reorder',
                                  child: MouseRegion(
                                    cursor: SystemMouseCursors.grab,
                                    child: SizedBox(
                                      key: ValueKey<String>(
                                        'library-home-reorder-handle',
                                      ),
                                      width: 27,
                                      height: 27,
                                      child: Icon(
                                        Icons.drag_indicator_rounded,
                                        size: 17,
                                        color: context.chessColors.secondary,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                    name: Row(
                      children: [
                        if (widget.expanded != null)
                          _LibraryFolderDisclosure(expanded: widget.expanded!),
                        Expanded(
                          child: Text(
                            widget.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: libraryCatalogTitleStyle(
                              context,
                              selected: widget.selected,
                            ).copyWith(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                    details: _DatabaseBoardMutedCell(widget.details),
                    source: _CatalogSourceLabel(widget.source),
                    lastOpened: _DatabaseBoardMutedCell(widget.lastOpened),
                    trailing:
                        widget.onContextMenu == null
                            ? (widget.pinned
                                ? Icon(
                                  Icons.push_pin_rounded,
                                  color: chrome.accent,
                                  size: 15,
                                )
                                : const SizedBox.shrink())
                            : Builder(
                              builder:
                                  (
                                    buttonContext,
                                  ) => library_ui.DesktopHeaderIconButton(
                                    unboxed: true,
                                    message: 'More actions for ${widget.title}',
                                    icon:
                                        widget.pinned
                                            ? Icons.push_pin_rounded
                                            : Icons.more_horiz_rounded,
                                    onPress: () {
                                      final box =
                                          buttonContext.findRenderObject()
                                              as RenderBox;
                                      widget.onContextMenu!(
                                        box.localToGlobal(
                                          box.size.bottomCenter(Offset.zero),
                                        ),
                                      );
                                    },
                                  ),
                            ),
                  ),
    );
    final reorderKey = widget.reorderKey;
    final onMoveBefore = widget.onMoveBefore;
    if (reorderKey == null || onMoveBefore == null) return row;
    return DragTarget<String>(
      onWillAcceptWithDetails: (details) => details.data != reorderKey,
      onAcceptWithDetails: (details) => onMoveBefore(details.data),
      builder: (context, candidates, rejected) {
        return DecoratedBox(
          decoration: BoxDecoration(
            border:
                candidates.isEmpty
                    ? null
                    : Border(
                      top: BorderSide(
                        color: context.chessColors.accent,
                        width: 2,
                      ),
                    ),
          ),
          child: row,
        );
      },
    );
  }

  Widget _compactRow(_LibraryKindChrome chrome) {
    final onContextMenu = widget.onContextMenu;
    return Row(
      children: [
        _DatabaseBoardIcon(
          kind: widget.iconKind,
          color: chrome.accent,
          size: 19,
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                widget.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: libraryCatalogTitleStyle(
                  context,
                  selected: widget.selected,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                '${widget.details} · ${widget.source}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: context.chessColors.secondary,
                  fontSize: 11,
                ),
              ),
            ],
          ),
        ),
        if (widget.onPreview != null)
          SizedBox.square(
            dimension: 44,
            child: DesktopDialogIconButton(
              icon: Icons.preview_outlined,
              tooltip: 'Preview ${widget.title}',
              onPress: widget.onPreview,
            ),
          ),
        if (onContextMenu != null)
          Builder(
            builder:
                (context) => SizedBox.square(
                  dimension: 44,
                  child: DesktopDialogIconButton(
                    icon: Icons.more_horiz_rounded,
                    tooltip: 'Actions for ${widget.title}',
                    onPress: () {
                      final box = context.findRenderObject()! as RenderBox;
                      widget.onSelect();
                      onContextMenu(
                        box.localToGlobal(box.size.bottomCenter(Offset.zero)),
                      );
                    },
                  ),
                ),
          )
        else
          Icon(
            Icons.chevron_right_rounded,
            color: context.chessColors.secondary,
            size: 18,
          ),
      ],
    );
  }
}

class _DatabaseBoardColumnsLayout extends StatelessWidget {
  const _DatabaseBoardColumnsLayout({
    required this.columns,
    required this.leading,
    required this.name,
    required this.details,
    required this.source,
    required this.lastOpened,
    required this.trailing,
  });

  final LibraryDatabaseCatalogColumns columns;
  final Widget leading;
  final Widget name;
  final Widget details;
  final Widget source;
  final Widget lastOpened;
  final Widget trailing;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final effective = libraryDatabaseCatalogColumns(
          constraints.maxWidth + 20,
          savedWidths: <String, double>{
            'name': columns.nameWidth,
            'games': columns.gamesWidth,
            'source': columns.sourceWidth,
            'lastOpened': columns.lastOpenedWidth,
          },
        );
        return Row(
          children: [
            SizedBox(
              width: 39,
              child: Align(alignment: Alignment.centerLeft, child: leading),
            ),
            const SizedBox(width: 5),
            SizedBox(width: effective.nameWidth, child: name),
            const SizedBox(width: 12),
            SizedBox(width: effective.gamesWidth, child: details),
            if (effective.showSource) ...[
              const SizedBox(width: 12),
              SizedBox(width: effective.sourceWidth, child: source),
            ],
            if (effective.showLastOpened) ...[
              const SizedBox(width: 12),
              SizedBox(width: effective.lastOpenedWidth, child: lastOpened),
            ],
            const Spacer(),
            const SizedBox(width: 8),
            SizedBox(
              width: 32,
              child: Align(alignment: Alignment.centerRight, child: trailing),
            ),
          ],
        );
      },
    );
  }
}

class _DatabaseBoardMutedCell extends StatelessWidget {
  const _DatabaseBoardMutedCell(this.value);

  final String value;

  @override
  Widget build(BuildContext context) => Text(
    value.isEmpty ? '—' : value,
    maxLines: 1,
    overflow: TextOverflow.ellipsis,
    style: TextStyle(
      color: context.chessColors.secondary,
      fontSize: 12.5,
      fontWeight: FontWeight.w500,
      fontFeatures: [FontFeature.tabularFigures()],
    ),
  );
}

class _CloudDatabaseMiniPreview extends HookConsumerWidget {
  const _CloudDatabaseMiniPreview({required this.folder});

  final LibraryFolder? folder;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selectedId = useState<String?>(null);
    final selectedIds = useState<Set<String>>(<String>{});
    final selectionAnchor = useState<int?>(null);
    final selectionExtent = useState<int?>(null);
    final plyIndex = useState<int>(0);
    final sort = useState(_databaseOrder);
    final scrollController = useDesktopScrollController();
    final activeFolder = folder;
    if (activeFolder == null) {
      return const _LibraryEmpty(
        icon: Icons.storage_rounded,
        title: 'Select a database',
        message: 'Click a database tile above to preview it here.',
      );
    }
    if (activeFolder.id == kTwicBookId) {
      return const _TwicDatabaseMiniPreview();
    }
    final shortcutsFocusNode = useFocusNode(
      debugLabel: 'library-mini-saved-${activeFolder.id}',
    );
    // Focus the table on entry (and when the previewed database changes) so
    // arrow-key navigation works immediately without a mouse click first.
    useEffect(() {
      _requestDatabaseWorkspaceFocusAfterFrame(shortcutsFocusNode);
      return null;
    }, [activeFolder.id]);
    final cloudRefreshNonce = ref.watch(cloudLibraryRefreshNonceProvider);
    final cloudRevision = ref.watch(libraryCloudRevisionProvider);

    final analyses = useLibraryCloudRows(
      scope: libraryCloudDatabaseScope(
        activeFolder.id,
        isSubscribed: activeFolder.isSubscribed,
      ),
      refreshKeys: <Object?>[cloudRefreshNonce, cloudRevision],
      fetch:
          () =>
              activeFolder.isSubscribed
                  ? ref
                      .read(libraryRepositoryProvider)
                      .getSharedFolderAnalysesPaginated(
                        folderId: activeFolder.id,
                        limit: 120,
                      )
                  : ref
                      .read(libraryRepositoryProvider)
                      .getSavedAnalyses(folderId: activeFolder.id),
    );
    final all = analyses.rows ?? const <SavedAnalysis>[];
    final rows = useMemoized<List<SavedAnalysis>>(() {
      final copy = List<SavedAnalysis>.of(all);
      _sortAnalyses(copy, sort.value);
      return copy;
    }, [all, sort.value]);

    useEffect(() {
      if (rows.isEmpty) {
        selectedId.value = null;
      } else if (selectedId.value == null ||
          !rows.any((analysis) => analysis.id == selectedId.value)) {
        selectedId.value = rows.first.id;
      }
      return null;
    }, [rows]);

    final selected = rows.firstWhereOrNull(
      (analysis) => analysis.id == selectedId.value,
    );

    final selectedPlyCount = selected?.chessGame.mainline.length ?? 0;
    final visibleIds = rows.map((row) => row.id).toList(growable: false);
    final clampedSelectedIds = LibraryMultiSelect.clampToRows(
      selectedIds.value,
      visibleIds,
    );

    // Previews open from the natural starting position. Left/right then
    // behaves like normal game playback: right advances from move zero.
    useEffect(() {
      plyIndex.value = 0;
      return null;
    }, [selectedId.value, selectedPlyCount]);

    bool setSelectedPly(int next) {
      final current = selected;
      final clamped = _clampLibraryPreviewPly(current?.chessGame, next);
      if (clamped == plyIndex.value) return true;
      plyIndex.value = clamped;
      _playLibraryPreviewSfxForPly(ref, current?.chessGame, clamped);
      _requestDatabaseWorkspaceFocus(shortcutsFocusNode);
      return true;
    }

    bool selectSavedRow(int index) {
      if (rows.isEmpty) return false;
      final next = index.clamp(0, rows.length - 1).toInt();
      selectedId.value = rows[next].id;
      selectionAnchor.value = next;
      selectionExtent.value = next;
      if (selectedIds.value.isNotEmpty) {
        selectedIds.value = <String>{};
      }
      _requestDatabaseWorkspaceFocus(shortcutsFocusNode);
      _scrollDatabaseWorkspaceListToIndex(
        scrollController,
        next,
        _kDatabaseWorkspaceSavedRowExtent,
      );
      return true;
    }

    bool rangeSelectSavedRow(int index) {
      final next = _rangeSelectLibraryRows(
        rowIds: visibleIds,
        selectedIds: selectedIds.value,
        anchor: selectionAnchor.value,
        index: index,
      );
      if (next == null) return false;
      selectedIds.value = next.selectedIds;
      selectionAnchor.value = next.anchor;
      selectionExtent.value = next.extent;
      selectedId.value = visibleIds[next.extent];
      _requestDatabaseWorkspaceFocus(shortcutsFocusNode);
      _scrollDatabaseWorkspaceListToIndex(
        scrollController,
        next.extent,
        _kDatabaseWorkspaceSavedRowExtent,
      );
      return true;
    }

    bool extendSavedSelection(int delta) {
      final next = LibraryMultiSelect.nextExtent(
        rowIds: visibleIds,
        extent: selectionExtent.value ?? selectionAnchor.value,
        delta: delta,
      );
      return next == null ? false : rangeSelectSavedRow(next);
    }

    bool moveSavedRow(int delta) {
      if (rows.isEmpty) return false;
      final current = rows.indexWhere((a) => a.id == selectedId.value);
      return selectSavedRow((current < 0 ? 0 : current) + delta);
    }

    bool stepSelectedPly(int delta) {
      final current = selected;
      if (current == null) return false;
      return setSelectedPly(plyIndex.value + delta);
    }

    bool openSelectedSaved() {
      final current = rows.firstWhereOrNull((a) => a.id == selectedId.value);
      if (current == null) return false;
      _openAnalysis(
        ref,
        current,
        databaseTitle: activeFolder.name,
        databaseAnalyses: all,
        initialFen: _initialFenForPreviewPly(current.chessGame, plyIndex.value),
      );
      return true;
    }

    void copySelectedSaved() {
      final copyRows = _selectedSavedAnalysesForCopy(
        rows: rows,
        selectedIds: clampedSelectedIds,
        selectedId: selectedId.value,
      );
      unawaited(copySavedAnalysesAsPgn(context: context, analyses: copyRows));
    }

    void selectSavedRowForContextMenu(SavedAnalysis analysis) {
      if (clampedSelectedIds.contains(analysis.id)) return;
      final index = rows.indexWhere((row) => row.id == analysis.id);
      if (index >= 0) selectSavedRow(index);
    }

    void handleSavedRowAction(
      SavedAnalysis analysis,
      LibraryGameAction action,
    ) {
      switch (action) {
        case LibraryGameAction.gameInfo:
          unawaited(
            showSavedAnalysisGameInfoDialog(
              context,
              ref,
              analysis: analysis,
              editable: isWritableLibraryFolder(activeFolder),
            ),
          );
        case LibraryGameAction.copyPgn:
          copySelectedSaved();
        case LibraryGameAction.pasteGames:
          unawaited(
            quickImportClipboardToFolder(
              context: context,
              ref: ref,
              folder: activeFolder,
            ),
          );
        case LibraryGameAction.saveToCloud:
          unawaited(
            _saveAnalysisCopyToCloud(
              context: context,
              ref: ref,
              analysis: analysis,
            ),
          );
        case LibraryGameAction.delete:
          unawaited(
            _onDeleteGame(
              context: context,
              ref: ref,
              analysis: analysis,
              onChanged: () => notifyCloudLibraryChanged(ref),
            ),
          );
        case LibraryGameAction.open:
        case LibraryGameAction.openInNewTab:
        case LibraryGameAction.openInNewWindow:
        case LibraryGameAction.share:
        case LibraryGameAction.copyShareLink:
        case LibraryGameAction.selectAll:
        case LibraryGameAction.copyFen:
        case LibraryGameAction.exportPgn:
          // Not part of the cloud table menu; the pane previews rows in place.
          break;
      }
    }

    return _databaseWorkspaceClipboardShortcuts(
      onCopy: copySelectedSaved,
      child: Focus(
        focusNode: shortcutsFocusNode,
        canRequestFocus: true,
        onKeyEvent:
            (_, event) => _handleDatabaseWorkspaceTableKey(
              event,
              {
                LogicalKeyboardKey.arrowDown: () => moveSavedRow(1),
                LogicalKeyboardKey.arrowUp: () => moveSavedRow(-1),
                LogicalKeyboardKey.arrowLeft: () => stepSelectedPly(-1),
                LogicalKeyboardKey.arrowRight: () => stepSelectedPly(1),
                LogicalKeyboardKey.home: () => selectSavedRow(0),
                LogicalKeyboardKey.end: () => selectSavedRow(rows.length - 1),
                LogicalKeyboardKey.enter: openSelectedSaved,
                LogicalKeyboardKey.numpadEnter: openSelectedSaved,
              },
              shiftActions: {
                LogicalKeyboardKey.arrowUp: () => extendSavedSelection(-1),
                LogicalKeyboardKey.arrowDown: () => extendSavedSelection(1),
                LogicalKeyboardKey.arrowLeft: () => setSelectedPly(0),
                LogicalKeyboardKey.arrowRight:
                    () => setSelectedPly(selectedPlyCount),
              },
            ),
        child: _MiniDatabasePreviewFrame(
          child:
              analyses.isInitialLoading
                  ? Center(
                    child: SizedBox(
                      width: 18,
                      height: 18,
                      child: DesktopSpinner(
                        strokeWidth: 2,
                        valueColor: AlwaysStoppedAnimation(
                          context.chessColors.accent,
                        ),
                      ),
                    ),
                  )
                  : rows.isEmpty
                  ? const _LibraryEmpty(
                    icon: Icons.collections_bookmark_outlined,
                    title: 'No games yet',
                    message: 'Open the database to import or paste games.',
                  )
                  : ResizableSplitView(
                    axis: Axis.horizontal,
                    storageKey:
                        'library_pane.mini.folder.${activeFolder.id}.wide-v2',
                    children: [
                      SplitChild(
                        minSize: 390,
                        initialWeight: 0.52,
                        label: 'Games',
                        child: _DatabaseSavedGamesTable(
                          fitToWidth: true,
                          rows: rows,
                          sort: sort.value,
                          selectedId: selectedId.value,
                          selectedIds: clampedSelectedIds,
                          scrollController: scrollController,
                          onSortChange:
                              (next) => _gateCloudSort(
                                context,
                                next,
                                () => sort.value = next,
                              ),
                          onRangeSelect: rangeSelectSavedRow,
                          onSelect: (analysis) {
                            final index = rows.indexWhere(
                              (row) => row.id == analysis.id,
                            );
                            if (index >= 0) selectSavedRow(index);
                          },
                          onOpen:
                              (analysis) => _openAnalysis(
                                ref,
                                analysis,
                                databaseTitle: activeFolder.name,
                                databaseAnalyses: all,
                              ),
                          canWrite: !activeFolder.isSubscribed,
                          onContextMenuSelect: selectSavedRowForContextMenu,
                          onGameAction: handleSavedRowAction,
                        ),
                      ),
                      SplitChild(
                        minSize: 380,
                        initialWeight: 0.48,
                        label: 'Preview',
                        child: _SavedAnalysisPreviewPanel(
                          analysis: selected,
                          plyIndex: plyIndex.value,
                          onPlyChanged: setSelectedPly,
                          onOpen:
                              selected == null
                                  ? null
                                  : () => _openAnalysis(
                                    ref,
                                    selected,
                                    databaseTitle: activeFolder.name,
                                    databaseAnalyses: all,
                                    initialFen: _initialFenForPreviewPly(
                                      selected.chessGame,
                                      plyIndex.value,
                                    ),
                                  ),
                        ),
                      ),
                    ],
                  ),
        ),
      ),
    );
  }
}

class _TwicDatabaseMiniPreview extends HookConsumerWidget {
  const _TwicDatabaseMiniPreview();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scrollController = useDesktopScrollController();
    final selectedId = useState<String?>(null);
    final selectedIds = useState<Set<String>>(<String>{});
    final selectionAnchor = useState<int?>(null);
    final selectionExtent = useState<int?>(null);
    final plyIndex = useState<int>(0);
    final shortcutsFocusNode = useFocusNode(debugLabel: 'library-mini-twic');
    // Focus the table on entry so arrow-key navigation works immediately
    // without a mouse click first.
    useEffect(() {
      _requestDatabaseWorkspaceFocusAfterFrame(shortcutsFocusNode);
      return null;
    }, const <Object?>[]);
    final state = ref.watch(gamebaseDatabaseGamesPaginatedProvider);
    final games = state.games;
    // The table ends in a loading row while more pages exist. Without this
    // listener nothing ever loaded them, so that row spun forever (and kept
    // the whole window redrawing at the display's refresh rate).
    useEffect(() {
      void onScroll() {
        final pos = scrollController.position;
        if (pos.pixels < pos.maxScrollExtent - 240) return;
        final s = ref.read(gamebaseDatabaseGamesPaginatedProvider);
        if (!s.isLoading && s.hasMore) {
          ref
              .read(gamebaseDatabaseGamesPaginatedProvider.notifier)
              .loadNextPage();
        }
      }

      scrollController.addListener(onScroll);
      return () => scrollController.removeListener(onScroll);
    }, [scrollController]);
    // A page that fits without scrolling never moves the position, so the
    // listener above would not fire; top it up once it has laid out.
    useEffect(() {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!scrollController.hasClients) return;
        final pos = scrollController.position;
        if (pos.pixels < pos.maxScrollExtent - 240) return;
        final s = ref.read(gamebaseDatabaseGamesPaginatedProvider);
        if (!s.isLoading && s.hasMore) {
          ref
              .read(gamebaseDatabaseGamesPaginatedProvider.notifier)
              .loadNextPage();
        }
      });
      return null;
    }, [games.length]);
    useEffect(() {
      if (games.isEmpty) {
        selectedId.value = null;
      } else if (selectedId.value == null ||
          !games.any((game) => game.gameId == selectedId.value)) {
        selectedId.value = games.first.gameId;
      }
      return null;
    }, [games]);
    final selected = games.firstWhereOrNull(
      (game) => game.gameId == selectedId.value,
    );
    final selectedPreview = _watchTwicPreviewGame(ref, selected);
    final selectedPreviewGame = selectedPreview.game;
    final selectedPlyCount = selectedPreviewGame?.mainline.length ?? 0;
    final visibleIds = games.map((game) => game.gameId).toList(growable: false);
    final clampedSelectedIds = LibraryMultiSelect.clampToRows(
      selectedIds.value,
      visibleIds,
    );

    useEffect(() {
      plyIndex.value = 0;
      return null;
    }, [selectedId.value, selectedPlyCount]);

    bool setSelectedTwicPly(int next) {
      // Stepping through a TWIC game is interactive preview navigation.
      if (!admitDesktopAction(
        ProviderScope.containerOf(context, listen: false),
        _twicAccessContext.copyWith(action: DesktopAction.previewNavigate),
        surface: 'twic_preview_navigate',
      )) {
        return true;
      }
      final clamped = _clampLibraryPreviewPly(selectedPreviewGame, next);
      if (clamped == plyIndex.value) return true;
      plyIndex.value = clamped;
      _playLibraryPreviewSfxForPly(ref, selectedPreviewGame, clamped);
      _requestDatabaseWorkspaceFocus(shortcutsFocusNode);
      return true;
    }

    bool selectTwicMiniIndex(int index) {
      if (games.isEmpty) return false;
      final next = index.clamp(0, games.length - 1).toInt();
      selectedId.value = games[next].gameId;
      selectionAnchor.value = next;
      selectionExtent.value = next;
      if (selectedIds.value.isNotEmpty) {
        selectedIds.value = <String>{};
      }
      _requestDatabaseWorkspaceFocus(shortcutsFocusNode);
      _scrollDatabaseWorkspaceListToIndex(
        scrollController,
        next,
        _kDatabaseWorkspaceTwicRowExtent,
      );
      return true;
    }

    bool rangeSelectTwicMiniIndex(int index) {
      final next = _rangeSelectLibraryRows(
        rowIds: visibleIds,
        selectedIds: selectedIds.value,
        anchor: selectionAnchor.value,
        index: index,
      );
      if (next == null) return false;
      selectedIds.value = next.selectedIds;
      selectionAnchor.value = next.anchor;
      selectionExtent.value = next.extent;
      selectedId.value = visibleIds[next.extent];
      _requestDatabaseWorkspaceFocus(shortcutsFocusNode);
      _scrollDatabaseWorkspaceListToIndex(
        scrollController,
        next.extent,
        _kDatabaseWorkspaceTwicRowExtent,
      );
      return true;
    }

    bool extendTwicMiniSelection(int delta) {
      final next = LibraryMultiSelect.nextExtent(
        rowIds: visibleIds,
        extent: selectionExtent.value ?? selectionAnchor.value,
        delta: delta,
      );
      return next == null ? false : rangeSelectTwicMiniIndex(next);
    }

    bool moveTwicMiniSelection(int delta) {
      if (games.isEmpty) return false;
      final current = games.indexWhere((g) => g.gameId == selectedId.value);
      return selectTwicMiniIndex((current < 0 ? 0 : current) + delta);
    }

    bool stepSelectedTwicPly(int delta) {
      final current = selected;
      if (current == null) return false;
      return setSelectedTwicPly(plyIndex.value + delta);
    }

    bool openSelectedTwic() {
      final current = games.firstWhereOrNull(
        (g) => g.gameId == selectedId.value,
      );
      if (current == null) return false;
      openBoardGameTab(
        ref,
        _buildTwicBoardArgs(
          ref,
          current,
          initialFen: _initialFenForPreviewPly(
            selectedPreviewGame,
            plyIndex.value,
          ),
        ),
      );
      return true;
    }

    void copySelectedTwic() {
      if (!admitDesktopAction(
        ProviderScope.containerOf(context, listen: false),
        _twicAccessContext.copyWith(action: DesktopAction.copy),
        surface: 'twic_copy',
      )) {
        return;
      }
      final copyGames = _selectedTwicGamesForCopy(
        games: games,
        selectedIds: clampedSelectedIds,
        selectedId: selectedId.value,
      );
      unawaited(
        copyDesktopGamesAsResolvedPgn(
          context: context,
          ref: ref,
          games: copyGames,
        ),
      );
    }

    return _databaseWorkspaceClipboardShortcuts(
      onCopy: copySelectedTwic,
      child: Focus(
        focusNode: shortcutsFocusNode,
        canRequestFocus: true,
        onKeyEvent:
            (_, event) => _handleDatabaseWorkspaceTableKey(
              event,
              {
                LogicalKeyboardKey.arrowDown: () => moveTwicMiniSelection(1),
                LogicalKeyboardKey.arrowUp: () => moveTwicMiniSelection(-1),
                LogicalKeyboardKey.arrowLeft: () => stepSelectedTwicPly(-1),
                LogicalKeyboardKey.arrowRight: () => stepSelectedTwicPly(1),
                LogicalKeyboardKey.home: () => selectTwicMiniIndex(0),
                LogicalKeyboardKey.end:
                    () => selectTwicMiniIndex(games.length - 1),
                LogicalKeyboardKey.enter: openSelectedTwic,
                LogicalKeyboardKey.numpadEnter: openSelectedTwic,
              },
              shiftActions: {
                LogicalKeyboardKey.arrowUp: () => extendTwicMiniSelection(-1),
                LogicalKeyboardKey.arrowDown: () => extendTwicMiniSelection(1),
                LogicalKeyboardKey.arrowLeft: () => setSelectedTwicPly(0),
                LogicalKeyboardKey.arrowRight:
                    () => setSelectedTwicPly(selectedPlyCount),
              },
            ),
        child: _MiniDatabasePreviewFrame(
          child:
              games.isEmpty && state.isLoading
                  ? Center(
                    child: SizedBox(
                      width: 18,
                      height: 18,
                      child: DesktopSpinner(
                        strokeWidth: 2,
                        valueColor: AlwaysStoppedAnimation(
                          context.chessColors.accent,
                        ),
                      ),
                    ),
                  )
                  : ResizableSplitView(
                    axis: Axis.horizontal,
                    storageKey: 'library_pane.mini.twic.wide-v2',
                    children: [
                      SplitChild(
                        minSize: 390,
                        initialWeight: 0.52,
                        label: 'Games',
                        child: _TwicGamesTable(
                          state: state,
                          scrollController: scrollController,
                          selectedGameId: selectedId.value,
                          selectedGameIds: clampedSelectedIds,
                          onRangeSelect: rangeSelectTwicMiniIndex,
                          onTapGame: (game) {
                            final index = games.indexWhere(
                              (row) => row.gameId == game.gameId,
                            );
                            if (index >= 0) selectTwicMiniIndex(index);
                          },
                          onOpenGame:
                              (game) => openBoardGameTab(
                                ref,
                                _buildTwicBoardArgs(ref, game),
                              ),
                          onContextMenuGame:
                              (game, position) => unawaited(
                                _showTwicGameContextMenu(
                                  context: context,
                                  ref: ref,
                                  position: position,
                                  game: game,
                                ),
                              ),
                        ),
                      ),
                      SplitChild(
                        minSize: 380,
                        initialWeight: 0.48,
                        label: 'Preview',
                        // No room beside the table in a phone-width window.
                        initialCollapsed:
                            (context
                                    .getInheritedWidgetOfExactType<MediaQuery>()
                                    ?.data
                                    .size
                                    .width ??
                                double.infinity) <
                            700,
                        child: _TwicPreviewPanel(
                          game: selected,
                          previewGame: selectedPreviewGame,
                          isResolvingNotation: selectedPreview.isLoading,
                          plyIndex: plyIndex.value,
                          onPlyChanged: setSelectedTwicPly,
                          onOpen:
                              selected == null
                                  ? null
                                  : () => openBoardGameTab(
                                    ref,
                                    _buildTwicBoardArgs(
                                      ref,
                                      selected,
                                      initialFen: _initialFenForPreviewPly(
                                        selectedPreviewGame,
                                        plyIndex.value,
                                      ),
                                    ),
                                  ),
                        ),
                      ),
                    ],
                  ),
        ),
      ),
    );
  }
}

class _LocalDatabaseMiniPreview extends ConsumerWidget {
  const _LocalDatabaseMiniPreview({
    required this.source,
    required this.selectedNode,
    required this.selectedPath,
  });

  final LocalChessSource? source;
  final LocalChessNode? selectedNode;
  final String? selectedPath;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final content = HookConsumer(
      builder: (context, ref, _) => _buildContents(context, ref),
    );
    final path = selectedPath;
    return path == null
        ? content
        : WebPrepSourceAccessGate(path: path, child: content);
  }

  Widget _buildContents(BuildContext context, WidgetRef ref) {
    final node = selectedNode;
    final scrollController = useDesktopScrollController();
    final query = useState<String>('');
    final gameFilter = useState<LocalChessGameFilter>(LocalChessGameFilter());
    final selectedIndex = useState<int>(0);
    final selectedIds = useState<Set<String>>(<String>{});
    final selectionAnchor = useState<int?>(null);
    final selectionExtent = useState<int?>(null);
    final plyIndex = useState<int>(0);
    final shortcutsFocusNode = useFocusNode(debugLabel: 'library-mini-local');
    // Reset the internal query scope when the previewed database changes.
    useEffect(() {
      query.value = '';
      gameFilter.value = LocalChessGameFilter();
      return null;
    }, [selectedPath]);
    final enrichmentEpoch = ref.watch(localPlayerEnrichmentEpochProvider);
    // Focus the table on entry (and when the previewed database changes) so
    // arrow-key navigation works immediately without a mouse click first.
    useEffect(() {
      _requestDatabaseWorkspaceFocusAfterFrame(shortcutsFocusNode);
      return null;
    }, [selectedPath]);

    if (source == null || node == null || selectedPath == null) {
      return const _LibraryEmpty(
        icon: Icons.add_to_drive_outlined,
        title: 'Add a local database',
        message:
            'Open a local folder or files above, then click a tile to preview it.',
      );
    }
    final selectedDatabase = switch (node) {
      LocalChessFolderNode() => selectedLocalChessDatabaseFile(node),
      LocalChessFileNode() => node,
      _ => null,
    };
    final localOpeningTreeIndex = selectedDatabase?.openingTreeIndex;
    final openableLocalTreeIndex =
        localOpeningTreeIndex?.isUsable == true ? localOpeningTreeIndex : null;

    final games =
        selectedDatabase?.games ??
        switch (node) {
          LocalChessFolderNode() => node.gamesInSubtree,
          _ => const <LocalChessGame>[],
        };
    final databaseTitle = node.name.isEmpty ? source!.label : node.name;
    final previewEntryCount = selectedDatabase?.gameCount ?? games.length;
    final previewQueryKey =
        Object.hash(
          selectedPath,
          selectedDatabase?.path,
          selectedDatabase?.gameCount,
          selectedDatabase?.sizeBytes,
          selectedDatabase?.modifiedAt?.millisecondsSinceEpoch,
          enrichmentEpoch,
          query.value,
          gameFilter.value,
        ).toString();
    final previewPageWindow = useState(
      _LocalMiniPreviewPageWindow(previewQueryKey, 0),
    );
    final previewLoadedPages = useState(
      const _LoadedLocalMiniPreviewPages.empty(),
    );
    final effectivePreviewPageWindow =
        previewPageWindow.value.queryKey == previewQueryKey
            ? previewPageWindow.value
            : _LocalMiniPreviewPageWindow(previewQueryKey, 0);
    useEffect(() {
      if (previewPageWindow.value.queryKey != previewQueryKey) {
        previewPageWindow.value = _LocalMiniPreviewPageWindow(
          previewQueryKey,
          0,
        );
      }
      if (previewLoadedPages.value.queryKey != previewQueryKey) {
        previewLoadedPages.value = const _LoadedLocalMiniPreviewPages.empty();
      }
      return null;
    }, [previewQueryKey]);
    // Backfill titles/federations for this database in the background so the
    // preview rows and search pick them up (no-op once already enriched).
    useEffect(() {
      final path = selectedDatabase?.path;
      if (path == null || previewEntryCount <= 0) return null;
      Future<void>.microtask(
        () => ref
            .read(localPlayerEnrichmentServiceProvider)
            .ensureDatabaseEnriched(path),
      );
      return null;
    }, [selectedDatabase?.path, previewEntryCount]);
    final previewPageFuture = useMemoized<Future<LocalChessGameQueryPage?>?>(
      () {
        final database = selectedDatabase;
        if (database == null || previewEntryCount <= 0) return null;
        return _queryLocalMiniPreviewPage(
          ref.read(localChessDatabaseRepositoryProvider),
          databasePath: database.path,
          search: query.value,
          filter: gameFilter.value,
          pageNumber: effectivePreviewPageWindow.pageNumber,
          pageSize: _kLocalMiniPreviewGameQueryPageSize,
        );
      },
      [
        selectedDatabase?.path,
        previewEntryCount,
        query.value,
        gameFilter.value,
        effectivePreviewPageWindow.queryKey,
        effectivePreviewPageWindow.pageNumber,
      ],
    );
    final previewPageSnapshot = useFuture(
      previewPageFuture,
      preserveState: false,
    );
    final previewPage = previewPageSnapshot.data;
    useEffect(() {
      final page = previewPage;
      if (page == null) return null;
      if (previewPageWindow.value.queryKey != previewQueryKey) return null;
      previewLoadedPages.value = previewLoadedPages.value.merge(
        queryKey: previewQueryKey,
        page: page,
      );
      return null;
    }, [previewPage, previewQueryKey]);
    final previewRows = _visibleLocalMiniPreviewRows(
      queryKey: previewQueryKey,
      loaded: previewLoadedPages.value,
      livePage: previewPage,
    );
    // Folder-subtree previews aren't DB-backed, so the SQL search never runs;
    // filter those in memory with the same multi-term semantics.
    final fallbackGames = _filterLocalMiniPreviewGames(games, query.value);
    final visibleGames = previewRows?.games ?? fallbackGames;
    final previewTotalCount =
        previewRows?.totalCount ?? previewPage?.totalCount ?? previewEntryCount;
    final isLoadingPreviewPage =
        previewPageFuture != null &&
        previewPageSnapshot.connectionState != ConnectionState.done;
    final hasMorePreviewRows = previewRows?.hasMore ?? false;
    final previewContextGames = previewRows == null ? games : visibleGames;
    final showPreviewLoadingRow = hasMorePreviewRows || isLoadingPreviewPage;
    final lastScrollLoadRequest = useRef<int?>(null);
    final visibleIds = visibleGames
        .map((game) => game.id)
        .toList(growable: false);
    final clampedSelectedIds = LibraryMultiSelect.clampToRows(
      selectedIds.value,
      visibleIds,
    );

    useEffect(() {
      if (visibleGames.isEmpty) {
        selectedIndex.value = 0;
      } else if (selectedIndex.value >= visibleGames.length) {
        selectedIndex.value = 0;
      }
      return null;
    }, [selectedPath, visibleGames.length]);

    useEffect(
      () {
        lastScrollLoadRequest.value = null;
        return null;
      },
      [
        previewQueryKey,
        visibleGames.length,
        hasMorePreviewRows,
        isLoadingPreviewPage,
      ],
    );

    void requestNextPreviewPage() {
      if (!hasMorePreviewRows || isLoadingPreviewPage) return;
      if (previewRows == null) return;
      final nextPage = previewRows.nextPageNumber;
      if (lastScrollLoadRequest.value == nextPage) return;
      lastScrollLoadRequest.value = nextPage;
      previewPageWindow.value = _LocalMiniPreviewPageWindow(
        previewQueryKey,
        nextPage,
      );
    }

    useEffect(
      () {
        void maybeLoadMore() {
          if (!scrollController.hasClients) return;
          final position = scrollController.position;
          if (!position.hasContentDimensions) return;
          if (position.extentAfter >
              _kLocalMiniPreviewScrollLoadMoreThreshold) {
            return;
          }
          requestNextPreviewPage();
        }

        scrollController.addListener(maybeLoadMore);
        WidgetsBinding.instance.addPostFrameCallback((_) => maybeLoadMore());
        return () => scrollController.removeListener(maybeLoadMore);
      },
      [
        scrollController,
        previewQueryKey,
        visibleGames.length,
        hasMorePreviewRows,
        isLoadingPreviewPage,
        previewRows?.nextPageNumber,
      ],
    );

    final safeIndex =
        visibleGames.isEmpty
            ? 0
            : selectedIndex.value.clamp(0, visibleGames.length - 1).toInt();
    final selectedGame = visibleGames.isEmpty ? null : visibleGames[safeIndex];
    final selectedPreviewGame = useMemoized(
      () =>
          selectedGame == null
              ? null
              : _previewChessGameFromLocalGame(selectedGame),
      [
        selectedPath,
        selectedGame?.id,
        selectedGame?.sourceByteStart,
        selectedGame?.sourceByteEnd,
      ],
    );
    final selectedPlyCount = selectedPreviewGame?.mainline.length ?? 0;

    useEffect(() {
      plyIndex.value = 0;
      return null;
    }, [selectedPath, selectedGame?.id, selectedPlyCount]);

    bool setSelectedLocalPly(int next) {
      final clamped = _clampLibraryPreviewPly(selectedPreviewGame, next);
      if (clamped == plyIndex.value) return true;
      plyIndex.value = clamped;
      _playLibraryPreviewSfxForPly(ref, selectedPreviewGame, clamped);
      _requestDatabaseWorkspaceFocus(shortcutsFocusNode);
      return true;
    }

    bool selectLocalIndex(int index) {
      if (visibleGames.isEmpty) return false;
      final next = index.clamp(0, visibleGames.length - 1).toInt();
      selectedIndex.value = next;
      selectionAnchor.value = next;
      selectionExtent.value = next;
      if (selectedIds.value.isNotEmpty) {
        selectedIds.value = <String>{};
      }
      _requestDatabaseWorkspaceFocus(shortcutsFocusNode);
      _scrollDatabaseWorkspaceListToIndex(
        scrollController,
        next,
        _kLocalMiniPreviewRowExtent,
      );
      return true;
    }

    bool rangeSelectLocalIndex(int index) {
      final next = _rangeSelectLibraryRows(
        rowIds: visibleIds,
        selectedIds: selectedIds.value,
        anchor: selectionAnchor.value,
        index: index,
      );
      if (next == null) return false;
      selectedIds.value = next.selectedIds;
      selectionAnchor.value = next.anchor;
      selectionExtent.value = next.extent;
      selectedIndex.value = next.extent;
      _requestDatabaseWorkspaceFocus(shortcutsFocusNode);
      _scrollDatabaseWorkspaceListToIndex(
        scrollController,
        next.extent,
        _kLocalMiniPreviewRowExtent,
      );
      return true;
    }

    bool extendLocalSelection(int delta) {
      final next = LibraryMultiSelect.nextExtent(
        rowIds: visibleIds,
        extent: selectionExtent.value ?? selectionAnchor.value,
        delta: delta,
      );
      return next == null ? false : rangeSelectLocalIndex(next);
    }

    bool moveLocalSelection(int delta) => selectLocalIndex(safeIndex + delta);

    bool stepSelectedLocalPly(int delta) {
      final current = selectedGame;
      if (current == null) return false;
      return setSelectedLocalPly(plyIndex.value + delta);
    }

    bool openSelectedLocal() {
      final current = selectedGame;
      if (current == null) return false;
      _openLocalPreviewGame(
        ref,
        current,
        databaseTitle: databaseTitle,
        databaseGames: previewContextGames,
        localOpeningTreeIndex: openableLocalTreeIndex,
        initialFen: _initialFenForPreviewPly(
          selectedPreviewGame,
          plyIndex.value,
        ),
      );
      return true;
    }

    void copySelectedLocal() {
      final copyGames = _selectedLocalGamesForCopy(
        games: visibleGames,
        selectedIds: clampedSelectedIds,
        selectedIndex: safeIndex,
      );
      unawaited(
        copyPgnTextsAsPgn(
          context: context,
          pgns: copyGames.map((game) => game.rawPgn),
        ),
      );
    }

    return _databaseWorkspaceClipboardShortcuts(
      onCopy: copySelectedLocal,
      child: Focus(
        focusNode: shortcutsFocusNode,
        canRequestFocus: true,
        onKeyEvent:
            (_, event) => _handleDatabaseWorkspaceTableKey(
              event,
              {
                LogicalKeyboardKey.arrowDown: () => moveLocalSelection(1),
                LogicalKeyboardKey.arrowUp: () => moveLocalSelection(-1),
                LogicalKeyboardKey.arrowLeft: () => stepSelectedLocalPly(-1),
                LogicalKeyboardKey.arrowRight: () => stepSelectedLocalPly(1),
                LogicalKeyboardKey.home: () => selectLocalIndex(0),
                LogicalKeyboardKey.end:
                    () => selectLocalIndex(visibleGames.length - 1),
                LogicalKeyboardKey.enter: openSelectedLocal,
                LogicalKeyboardKey.numpadEnter: openSelectedLocal,
              },
              shiftActions: {
                LogicalKeyboardKey.arrowUp: () => extendLocalSelection(-1),
                LogicalKeyboardKey.arrowDown: () => extendLocalSelection(1),
                LogicalKeyboardKey.arrowLeft: () => setSelectedLocalPly(0),
                LogicalKeyboardKey.arrowRight:
                    () => setSelectedLocalPly(selectedPlyCount),
              },
            ),
        child: _MiniDatabasePreviewFrame(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child:
                    visibleGames.isEmpty && isLoadingPreviewPage
                        ? Center(
                          child: SizedBox(
                            width: 18,
                            height: 18,
                            child: DesktopSpinner(
                              strokeWidth: 2,
                              valueColor: AlwaysStoppedAnimation(
                                context.chessColors.accent,
                              ),
                            ),
                          ),
                        )
                        : selectedGame == null
                        ? _LibraryEmpty(
                          icon:
                              query.value.trim().isEmpty
                                  ? Icons.description_outlined
                                  : Icons.search_off_rounded,
                          title:
                              query.value.trim().isEmpty
                                  ? 'No parsed games here'
                                  : 'No games match "${query.value.trim()}"',
                          message:
                              query.value.trim().isEmpty
                                  ? 'Open the local database view to browse folders/files.'
                                  : 'Try another player, event, opening, or ECO.',
                        )
                        : Row(
                          children: [
                            Expanded(
                              flex: 5,
                              child: Padding(
                                padding: const EdgeInsets.fromLTRB(
                                  20,
                                  12,
                                  10,
                                  20,
                                ),
                                child: Container(
                                  decoration: BoxDecoration(
                                    color: context.chessColors.panel,
                                    borderRadius: BorderRadius.circular(10),
                                    border: Border.all(
                                      color: context.chessColors.divider,
                                    ),
                                  ),
                                  clipBehavior: Clip.antiAlias,
                                  child: Column(
                                    children: [
                                      const _TwicTableHeader(),
                                      Divider(
                                        height: 1,
                                        color: context.chessColors.divider,
                                      ),
                                      Expanded(
                                        child: ListView.builder(
                                          controller: scrollController,
                                          physics: const DesktopScrollPhysics(),
                                          padding: EdgeInsets.zero,
                                          itemExtent:
                                              _kLocalMiniPreviewRowExtent,
                                          itemCount:
                                              visibleGames.length +
                                              (showPreviewLoadingRow ? 1 : 0),
                                          itemBuilder: (context, index) {
                                            if (index >= visibleGames.length) {
                                              return _LocalMiniPreviewLoadingRow(
                                                loadedCount:
                                                    visibleGames.length,
                                                totalCount: previewTotalCount,
                                                isLoading: isLoadingPreviewPage,
                                              );
                                            }
                                            final game = visibleGames[index];
                                            final selected =
                                                clampedSelectedIds.contains(
                                                  game.id,
                                                ) ||
                                                (clampedSelectedIds.isEmpty &&
                                                    index == safeIndex);
                                            return _LocalMiniPreviewTableRow(
                                              game: game,
                                              selected: selected,
                                              onTap:
                                                  () =>
                                                      HardwareKeyboard
                                                              .instance
                                                              .isShiftPressed
                                                          ? rangeSelectLocalIndex(
                                                            index,
                                                          )
                                                          : selectLocalIndex(
                                                            index,
                                                          ),
                                              onDoubleTap:
                                                  () => _openLocalPreviewGame(
                                                    ref,
                                                    game,
                                                    databaseTitle:
                                                        databaseTitle,
                                                    databaseGames:
                                                        previewContextGames,
                                                    localOpeningTreeIndex:
                                                        openableLocalTreeIndex,
                                                  ),
                                            );
                                          },
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                            Expanded(
                              flex: 5,
                              child: _LocalPreviewPanel(
                                game: selectedGame,
                                previewGame: selectedPreviewGame,
                                plyIndex: plyIndex.value,
                                onPlyChanged: setSelectedLocalPly,
                                onOpen:
                                    () => _openLocalPreviewGame(
                                      ref,
                                      selectedGame,
                                      databaseTitle: databaseTitle,
                                      databaseGames: previewContextGames,
                                      localOpeningTreeIndex:
                                          openableLocalTreeIndex,
                                      initialFen: _initialFenForPreviewPly(
                                        selectedPreviewGame,
                                        plyIndex.value,
                                      ),
                                    ),
                              ),
                            ),
                          ],
                        ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _LocalMiniPreviewLoadingRow extends StatelessWidget {
  const _LocalMiniPreviewLoadingRow({
    required this.loadedCount,
    required this.totalCount,
    required this.isLoading,
  });

  final int loadedCount;
  final int totalCount;
  final bool isLoading;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        color: context.chessColors.panel,
        border: Border(
          bottom: BorderSide(color: context.chessColors.divider, width: 1),
        ),
      ),
      child: Row(
        children: [
          SizedBox(
            width: 36,
            child:
                isLoading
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
                    : Icon(
                      Icons.expand_more_rounded,
                      size: 16,
                      color: context.chessColors.muted,
                    ),
          ),
          Expanded(
            child: Text(
              isLoading
                  ? 'Loading more...'
                  : '$loadedCount of $totalCount loaded',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: context.chessColors.muted,
                fontSize: 11,
                fontWeight: FontWeight.w600,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// One row of the local-database mini preview table.
///
/// Deliberately mirrors [_TwicTableRow] — same compact preview column geometry
/// (`_kPreviewColWhite`/`_kPreviewColResult`/`_kPreviewColBlack`/
/// `_kPreviewColEvent`/`_kPreviewColEco`/`_kPreviewColDate`),
/// same [_TwicTableHeader] above it, same hover/selection decoration — so an
/// imported PGN database previews with the exact row shape as the cloud/TWIC
/// databases sitting next to it. The Elo folds into the player column (inline
/// rating) instead of a separate Elo column, matching the compact preview.
class _LocalMiniPreviewTableRow extends StatefulWidget {
  const _LocalMiniPreviewTableRow({
    required this.game,
    required this.selected,
    required this.onTap,
    required this.onDoubleTap,
  });

  final LocalChessGame game;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback onDoubleTap;

  @override
  State<_LocalMiniPreviewTableRow> createState() =>
      _LocalMiniPreviewTableRowState();
}

class _LocalMiniPreviewTableRowState extends State<_LocalMiniPreviewTableRow>
    with DeferredPointerStateMixin<_LocalMiniPreviewTableRow> {
  bool _hovered = false;

  String _meta(Map<String, dynamic> md, String key) =>
      md[key]?.toString().trim() ?? '';

  String _ratingText(Map<String, dynamic> md, String key) {
    final value = int.tryParse(_meta(md, key));
    return value == null || value <= 0 ? '' : value.toString();
  }

  @override
  Widget build(BuildContext context) {
    final md = widget.game.game.metadata;
    final eventTag = _meta(md, 'Event');
    final event =
        desktopTableDisplayValue(eventTag).isEmpty
            ? desktopTableDisplayValue(_meta(md, 'Site'))
            : desktopTableDisplayValue(eventTag);
    final dateTag = _meta(md, 'Date');
    final date = _displayGameDate(dateTag);
    final resultTag = _meta(md, 'Result').replaceAll('½', '1/2');
    final result = resultTag.isEmpty ? '*' : resultTag;

    return ClickCursor(
      child: MouseRegion(
        onEnter: (_) {
          if (!scrollHoverSuppressed && !_hovered) {
            setStateAfterPointerEvent(() => _hovered = true);
          }
        },
        onHover: (_) {
          if (!scrollHoverSuppressed && !_hovered) {
            setStateAfterPointerEvent(() => _hovered = true);
          }
        },
        onExit: (_) {
          if (_hovered) setStateAfterPointerEvent(() => _hovered = false);
        },
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          onDoubleTap: widget.onDoubleTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 100),
            curve: _kLibraryHoverColorCurve,
            decoration: librarySelectedRowDecoration(
              context,
              selected: widget.selected,
              hovered: _hovered,
            ),
            padding: _kPreviewTableCellPadding,
            child: Row(
              children: [
                Expanded(
                  flex: _kPreviewColWhite,
                  child: LocalGamePlayerCell(
                    metadata: md,
                    side: 'White',
                    padding: EdgeInsets.zero,
                    rating: _ratingText(md, 'WhiteElo'),
                  ),
                ),
                const SizedBox(width: _kPreviewColGap),
                SizedBox(
                  width: _kPreviewColResult,
                  child: LibraryTableResultPill(result: result),
                ),
                const SizedBox(width: _kPreviewColGap),
                Expanded(
                  flex: _kPreviewColBlack,
                  child: LocalGamePlayerCell(
                    metadata: md,
                    side: 'Black',
                    padding: EdgeInsets.zero,
                    rating: _ratingText(md, 'BlackElo'),
                  ),
                ),
                const SizedBox(width: _kPreviewColEventGap),
                Expanded(
                  flex: _kPreviewColEvent,
                  child: Text(
                    event,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: context.chessColors.secondary,
                      fontSize: 12,
                    ),
                  ),
                ),
                const SizedBox(width: _kPreviewColGap),
                SizedBox(
                  width: _kPreviewColEco,
                  child: LibraryTableEcoCell(eco: _meta(md, 'ECO')),
                ),
                const SizedBox(width: _kPreviewColGap),
                SizedBox(
                  width: _kPreviewColDate,
                  child: Text(
                    date,
                    textAlign: TextAlign.right,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: context.chessColors.metadata,
                      fontSize: 11,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _MiniDatabasePreviewFrame extends StatelessWidget {
  const _MiniDatabasePreviewFrame({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => child;
}

// Kept as the legacy direct-folder body while the Library home migrates to
// reference-style database tiles; full database browsing now opens via
// DatabaseWorkspacePane instead.
// ignore: unused_element
class _FolderContentView extends HookConsumerWidget {
  const _FolderContentView({
    required this.folderId,
    required this.folders,
    required this.onOpenLocalFiles,
    required this.onNewFolder,
    required this.onOpenEditor,
    required this.onOpenExplorer,
  });

  final String? folderId;
  final List<LibraryFolder> folders;
  final VoidCallback onOpenLocalFiles;
  final VoidCallback onNewFolder;
  final VoidCallback onOpenEditor;
  final VoidCallback onOpenExplorer;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (folderId == null) {
      return const _LibraryEmpty(
        icon: Icons.collections_bookmark_outlined,
        title: 'Pick a folder',
        message:
            'Select one in the rail or create a new folder to start '
            'building your library.',
      );
    }
    // TWIC is the synthetic, read-only system database — it doesn't have a
    // saved-analysis backing, so it gets its own gamebase-driven view that
    // shares the same chrome (header / view-mode toggle / DesktopGameCard
    // layouts) as personal folders.
    if (folderId == kTwicBookId) {
      return _TwicContentView(
        onNewFolder: onNewFolder,
        onOpenLocalFiles: onOpenLocalFiles,
        onOpenEditor: onOpenEditor,
        onOpenExplorer: onOpenExplorer,
      );
    }
    LibraryFolder? folder;
    for (final f in folders) {
      if (f.id == folderId) {
        folder = f;
        break;
      }
    }
    if (folder == null) {
      return const _LibraryEmpty(
        icon: Icons.folder_off_outlined,
        title: 'Folder not found',
        message: 'It may have been removed or moved.',
      );
    }
    final activeFolder = folder;

    // Bump to re-fetch the analyses list after a destructive action
    // (delete) without invalidating any folder-level provider.
    final refreshNonce = useState(0);
    final cloudRefreshNonce = ref.watch(cloudLibraryRefreshNonceProvider);
    final cloudRevision = ref.watch(libraryCloudRevisionProvider);
    final analyses = useLibraryCloudRows(
      scope: libraryCloudDatabaseScope(
        activeFolder.id,
        isSubscribed: activeFolder.isSubscribed,
      ),
      refreshKeys: <Object?>[
        refreshNonce.value,
        cloudRefreshNonce,
        cloudRevision,
      ],
      fetch:
          () =>
              activeFolder.isSubscribed
                  ? ref
                      .read(libraryRepositoryProvider)
                      .getSharedFolderAnalysesPaginated(
                        folderId: activeFolder.id,
                        limit: 200,
                      )
                  : ref
                      .read(libraryRepositoryProvider)
                      .getSavedAnalyses(folderId: activeFolder.id),
    );

    final searchController = useTextEditingController();
    final query = useState<String>('');
    final viewMode = useState(_GamesViewMode.table);
    final sort = useState(_databaseOrder);
    final selectedIds = useState<Set<String>>(<String>{});
    final selectionAnchor = useState<int?>(null);
    final selectionExtent = useState<int?>(null);

    final filtered = useMemoized<List<SavedAnalysis>>(() {
      final all = analyses.rows ?? const <SavedAnalysis>[];
      final q = query.value.trim().toLowerCase();
      final base =
          q.isEmpty
              ? List<SavedAnalysis>.of(all)
              : all.where((a) {
                if (a.title.toLowerCase().contains(q)) return true;
                for (final entry in a.chessGame.metadata.entries) {
                  final v = entry.value;
                  if (v is String && v.toLowerCase().contains(q)) return true;
                }
                return false;
              }).toList();
      _sortAnalyses(base, sort.value);
      return base;
    }, [analyses.rows, query.value, sort.value]);

    final hasGames = analyses.rows?.isNotEmpty ?? false;

    final visibleIds = filtered.map((a) => a.id).toList(growable: false);
    final clampedSelected = LibraryMultiSelect.clampToRows(
      selectedIds.value,
      visibleIds,
    );

    void setRangeSelection(int rowIndex) {
      if (visibleIds.isEmpty) return;
      final anchor =
          (selectionAnchor.value ?? rowIndex)
              .clamp(0, visibleIds.length - 1)
              .toInt();
      final extent = rowIndex.clamp(0, visibleIds.length - 1).toInt();
      selectedIds.value = LibraryMultiSelect.range(
        rowIds: visibleIds,
        from: anchor,
        to: extent,
      );
      selectionAnchor.value = anchor;
      selectionExtent.value = extent;
    }

    void primeSelectionAnchor(int rowIndex) {
      if (visibleIds.isEmpty) return;
      final anchor = rowIndex.clamp(0, visibleIds.length - 1).toInt();
      selectionAnchor.value = anchor;
      selectionExtent.value = anchor;
      if (selectedIds.value.isNotEmpty) {
        selectedIds.value = <String>{};
      }
    }

    void selectContextMenuRow(int rowIndex) {
      if (visibleIds.isEmpty) return;
      final index = rowIndex.clamp(0, visibleIds.length - 1).toInt();
      final rowId = visibleIds[index];
      // A context menu on one of several selected rows must retain that
      // selection so Copy PGN still acts on the intended group.
      if (clampedSelected.contains(rowId)) return;
      selectedIds.value = LibraryMultiSelect.contextMenuSelection(
        selectedIds: clampedSelected,
        rowId: rowId,
      );
      selectionAnchor.value = index;
      selectionExtent.value = index;
    }

    void extendSelectionBy(int delta) {
      final next = LibraryMultiSelect.nextExtent(
        rowIds: visibleIds,
        extent: selectionExtent.value ?? selectionAnchor.value,
        delta: delta,
      );
      if (next == null) return;
      setRangeSelection(next);
    }

    final selectedAnalyses =
        filtered.where((a) => selectedIds.value.contains(a.id)).toList();
    final copyScope = selectedAnalyses.isEmpty ? filtered : selectedAnalyses;

    void pasteIntoActiveFolder() {
      if (!isWritableLibraryFolder(activeFolder)) {
        showDesktopToast(
          context,
          '"${activeFolder.name}" is read-only.',
          error: true,
        );
        return;
      }
      unawaited(
        quickImportClipboardToFolder(
          context: context,
          ref: ref,
          folder: activeFolder,
        ),
      );
    }

    return Container(
      color: context.chessColors.background,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _FolderHeader(
            folder: activeFolder,
            count: analyses.rows?.length,
            isLoading: analyses.isInitialLoading,
            isDatabase: libraryFolderIsDatabase(
              activeFolder,
              folders,
              gameCount: analyses.rows?.length,
            ),
            canCreateSubfolder:
                !activeFolder.isSubscribed &&
                !libraryFolderIsDatabase(
                  activeFolder,
                  folders,
                  gameCount: analyses.rows?.length,
                ),
            hasGames: hasGames,
            onAction:
                (action) => _onFolderAction(
                  context: context,
                  ref: ref,
                  folder: activeFolder,
                  action: action,
                  allFolders: folders,
                ),
            onNewFolder: onNewFolder,
            onOpenLocalFiles: onOpenLocalFiles,
            onOpenEditor: onOpenEditor,
            onOpenExplorer: onOpenExplorer,
          ),
          _ContentToolbar(
            searchController: searchController,
            onSearchChanged: (v) => query.value = v,
            onSearchClear: () => query.value = '',
            viewMode: viewMode.value,
            onViewModeChanged: (m) => viewMode.value = m,
            onExport:
                hasGames
                    ? () => _onFolderAction(
                      context: context,
                      ref: ref,
                      folder: activeFolder,
                      action: LibraryFolderAction.exportPgn,
                      allFolders: folders,
                    )
                    : null,
          ),
          Expanded(
            child: _LibraryBodyShortcuts(
              folder: activeFolder,
              copyScope: copyScope,
              onPaste: pasteIntoActiveFolder,
              onExtendSelectionUp: () => extendSelectionBy(-1),
              onExtendSelectionDown: () => extendSelectionBy(1),
              child: FolderDropTarget(
                enabled: isWritableLibraryFolder(activeFolder),
                folderName: activeFolder.name,
                style: FolderDropStyle.body,
                onAcceptPaths:
                    (paths) => quickImportPathsToFolder(
                      context: context,
                      ref: ref,
                      folder: activeFolder,
                      paths: paths,
                    ),
                child: _GamesBody(
                  folder: activeFolder,
                  analyses: analyses,
                  filtered: filtered,
                  query: query.value,
                  viewMode: viewMode.value,
                  sort: sort.value,
                  onSortChange:
                      (next) => _gateCloudSort(
                        context,
                        next,
                        () => sort.value = next,
                      ),
                  selectedIds: clampedSelected,
                  onPrimeSelectionAnchor: primeSelectionAnchor,
                  onRangeSelect: setRangeSelection,
                  onContextMenuSelect: selectContextMenuRow,
                  onGameAction: (analysis, action) {
                    if (action == LibraryGameAction.selectAll) {
                      selectedIds.value = visibleIds.toSet();
                      selectionAnchor.value = visibleIds.isEmpty ? null : 0;
                      selectionExtent.value =
                          visibleIds.isEmpty ? null : visibleIds.length - 1;
                      return;
                    }
                    if (action == LibraryGameAction.pasteGames) {
                      pasteIntoActiveFolder();
                      return;
                    }
                    if (action == LibraryGameAction.copyPgn &&
                        selectedIds.value.contains(analysis.id)) {
                      // A context menu can replace selection immediately
                      // before it dispatches this action. Resolve the scope
                      // at dispatch time so right-clicking an unselected row
                      // never copies a stale multi-selection.
                      final currentSelectedAnalyses =
                          filtered
                              .where(
                                (item) => selectedIds.value.contains(item.id),
                              )
                              .toList();
                      if (currentSelectedAnalyses.length <= 1) {
                        _onGameAction(
                          context: context,
                          ref: ref,
                          analysis: analysis,
                          action: action,
                          canWrite: isWritableLibraryFolder(activeFolder),
                          onChanged: () => refreshNonce.value++,
                        );
                        return;
                      }
                      unawaited(
                        copySavedAnalysesAsPgn(
                          context: context,
                          analyses: currentSelectedAnalyses,
                        ),
                      );
                      return;
                    }
                    _onGameAction(
                      context: context,
                      ref: ref,
                      analysis: analysis,
                      action: action,
                      canWrite: isWritableLibraryFolder(activeFolder),
                      onChanged: () => refreshNonce.value++,
                    );
                  },
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Wraps the active folder's games body with a focus + shortcut scope so
/// `Ctrl/Cmd+C` copies the visible games as a multi-PGN blob and
/// `Ctrl/Cmd+V` pastes clipboard PGN(s) directly into the folder. The
/// search field claims focus when interacted with, so typing-into-search
/// still pastes plain text — these shortcuts only fire when focus rests on
/// the body region.
class _LibraryBodyShortcuts extends HookWidget {
  const _LibraryBodyShortcuts({
    required this.folder,
    required this.copyScope,
    required this.onPaste,
    required this.onExtendSelectionUp,
    required this.onExtendSelectionDown,
    required this.child,
  });

  final LibraryFolder folder;
  final List<SavedAnalysis> copyScope;
  final VoidCallback onPaste;
  final VoidCallback onExtendSelectionUp;
  final VoidCallback onExtendSelectionDown;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final focusNode = useFocusNode(debugLabel: 'library_body_${folder.id}');
    // Re-claim focus when the user switches between folders so the next
    // Ctrl+V/Ctrl+C lands without having to click the empty listview first.
    useEffect(() {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (focusNode.canRequestFocus) focusNode.requestFocus();
      });
      return null;
    }, [folder.id]);

    void handleCopy() {
      unawaited(copySavedAnalysesAsPgn(context: context, analyses: copyScope));
    }

    return Focus(
      focusNode: focusNode,
      canRequestFocus: true,
      child: Listener(
        behavior: HitTestBehavior.translucent,
        onPointerDown: (_) {
          if (focusNode.canRequestFocus) focusNode.requestFocus();
        },
        child: CallbackShortcuts(
          bindings: <ShortcutActivator, VoidCallback>{
            const SingleActivator(LogicalKeyboardKey.keyV, meta: true): onPaste,
            const SingleActivator(LogicalKeyboardKey.keyV, control: true):
                onPaste,
            const SingleActivator(LogicalKeyboardKey.keyC, meta: true):
                handleCopy,
            const SingleActivator(LogicalKeyboardKey.keyC, control: true):
                handleCopy,
            const SingleActivator(LogicalKeyboardKey.arrowUp, shift: true):
                onExtendSelectionUp,
            const SingleActivator(LogicalKeyboardKey.arrowDown, shift: true):
                onExtendSelectionDown,
          },
          child: child,
        ),
      ),
    );
  }
}

class _FolderHeader extends StatelessWidget {
  const _FolderHeader({
    required this.folder,
    required this.count,
    required this.isLoading,
    required this.isDatabase,
    required this.canCreateSubfolder,
    required this.hasGames,
    required this.onAction,
    required this.onNewFolder,
    required this.onOpenLocalFiles,
    required this.onOpenEditor,
    required this.onOpenExplorer,
    this.showOverflow = true,
    this.subtitleOverride,
    this.iconOverride,
    this.badge,
  });

  final LibraryFolder folder;
  final int? count;
  final bool isLoading;
  final bool isDatabase;
  final bool canCreateSubfolder;
  final bool hasGames;
  final ValueChanged<LibraryFolderAction>? onAction;
  final VoidCallback onNewFolder;
  final VoidCallback onOpenLocalFiles;
  final VoidCallback onOpenEditor;
  final VoidCallback onOpenExplorer;

  /// When false the overflow `…` button is hidden — used by TWIC, which is
  /// non-rename/non-delete and doesn't need an actions menu.
  final bool showOverflow;

  /// Replaces the auto-built "N games" subtitle when set.
  final String? subtitleOverride;

  /// Replaces the default folder icon (used for the TWIC system icon).
  final IconData? iconOverride;

  /// Optional badge widget rendered next to the folder name (TWIC uses
  /// this for the "System database" pill).
  final Widget? badge;

  @override
  Widget build(BuildContext context) {
    final subtitle =
        subtitleOverride ??
        (isLoading
            ? 'Loading…'
            : (count == null
                ? 'Unknown count'
                : '${count!} ${count == 1 ? 'game' : 'games'}'));
    final icon =
        iconOverride ??
        (folder.isSubscribed
            ? Icons.cloud_done_outlined
            : isDatabase
            ? Icons.storage_outlined
            : Icons.folder_rounded);
    return LibraryChromeBar(
      icon: icon,
      title: folder.name,
      meta: subtitle,
      accent:
          isDatabase
              ? _LibraryKindChrome.database(context.chessColors)
              : _LibraryKindChrome.folder(context.chessColors),
      badge: badge ?? (folder.isSubscribed ? const _ReadOnlyBadge() : null),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          LibraryActionsToolbar(
            suggestedFolderId:
                (folder.isSubscribed || folder.id == kTwicBookId)
                    ? null
                    : folder.id,
            onNewFolder: null,
            onNewDatabase: onNewFolder,
            showNewFolderAction: false,
            onImportPgnFiles: onOpenLocalFiles,
            buttonSize: 28,
            iconSize: 14.5,
            spacing: 4,
            hitSize: 34,
          ),
          if (showOverflow &&
              onAction != null &&
              libraryFolderCanPublish(folder)) ...[
            const SizedBox(width: 6),
            LibraryPublishButton(
              folder: folder,
              onPublish: (_) => onAction!(LibraryFolderAction.publishBook),
            ),
          ],
          if (showOverflow &&
              onAction != null &&
              !folder.isSubscribed &&
              !folder.isPermanentLibraryFolder) ...[
            const SizedBox(width: 4),
            DesktopDialogIconButton(
              icon: Icons.delete_outline_rounded,
              tooltip: isDatabase ? 'Delete database' : 'Delete folder',
              tone: DesktopDialogButtonTone.danger,
              onPress: () => onAction!(LibraryFolderAction.delete),
            ),
          ],
          if (showOverflow && onAction != null) ...[
            const SizedBox(width: 2),
            _OverflowMenuButton(
              folder: folder,
              canCreateSubfolder: canCreateSubfolder,
              hasGames: hasGames,
              onAction: onAction!,
            ),
          ],
        ],
      ),
    );
  }
}

class _ReadOnlyBadge extends StatelessWidget {
  const _ReadOnlyBadge();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: context.chessColors.hover.withValues(alpha: 0.9),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
          color: context.chessColors.divider.withValues(alpha: 0.85),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.lock_outline_rounded,
            size: 9,
            color: context.chessColors.muted,
          ),
          SizedBox(width: 4),
          Text(
            'Subscribed',
            style: TextStyle(
              color: context.chessColors.muted,
              fontSize: 9.5,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.3,
              height: 1,
            ),
          ),
        ],
      ),
    );
  }
}

class _OverflowMenuButton extends StatefulWidget {
  const _OverflowMenuButton({
    required this.folder,
    required this.canCreateSubfolder,
    required this.hasGames,
    required this.onAction,
  });

  final LibraryFolder folder;
  final bool canCreateSubfolder;
  final bool hasGames;
  final ValueChanged<LibraryFolderAction> onAction;

  @override
  State<_OverflowMenuButton> createState() => _OverflowMenuButtonState();
}

class _OverflowMenuButtonState extends State<_OverflowMenuButton>
    with DeferredPointerStateMixin<_OverflowMenuButton> {
  final GlobalKey _key = GlobalKey();
  bool _hovered = false;

  void _open() {
    final ctx = _key.currentContext;
    if (ctx == null) return;
    final box = ctx.findRenderObject() as RenderBox?;
    if (box == null) return;
    final pos = box.localToGlobal(Offset(0, box.size.height + 4));
    showLibraryFolderActionsMenu(
      context: context,
      anchor: pos,
      folder: widget.folder,
      canCreateDatabase: widget.canCreateSubfolder,
      hasGames: widget.hasGames,
      includeLibraryHomeAction: false,
      onAction: widget.onAction,
    );
  }

  @override
  Widget build(BuildContext context) {
    return DesktopTooltip(
      message: 'More actions',
      child: ClickCursor(
        child: MouseRegion(
          onEnter: (_) => setStateAfterPointerEvent(() => _hovered = true),
          onExit: (_) => setStateAfterPointerEvent(() => _hovered = false),
          child: GestureDetector(
            key: _key,
            behavior: HitTestBehavior.opaque,
            onTap: _open,
            child: AnimatedContainer(
              duration: _kLibraryHoverColorDuration,
              curve: _kLibraryHoverColorCurve,
              width: 32,
              height: 32,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color:
                    _hovered ? context.chessColors.hover : Colors.transparent,
                borderRadius: BorderRadius.circular(6),
                border: Border.all(
                  color:
                      _hovered
                          ? context.chessColors.divider
                          : Colors.transparent,
                ),
              ),
              child: _EasedColor(
                color:
                    _hovered
                        ? context.chessColors.foreground
                        : context.chessColors.secondary,
                builder:
                    (context, fg, _) =>
                        Icon(Icons.more_horiz_rounded, size: 18, color: fg),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ContentToolbar extends StatelessWidget {
  const _ContentToolbar({
    required this.searchController,
    required this.onSearchChanged,
    required this.onSearchClear,
    required this.viewMode,
    required this.onViewModeChanged,
    required this.onExport,
  });

  final TextEditingController searchController;
  final ValueChanged<String> onSearchChanged;
  final VoidCallback onSearchClear;
  final _GamesViewMode viewMode;
  final ValueChanged<_GamesViewMode> onViewModeChanged;
  final VoidCallback? onExport;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: context.chessColors.background,
        border: Border(
          bottom: BorderSide(
            color: context.chessColors.divider.withValues(alpha: 0.75),
          ),
        ),
      ),
      child: Padding(
        padding: PageGrid.sides(context, top: 8, bottom: 8, phone: 20),
        child: Row(
          children: [
            Expanded(
              child: DesktopSearchField(
                controller: searchController,
                hintText: 'Names, event, opening, ECO',
                onChanged: onSearchChanged,
                onClear: onSearchClear,
              ),
            ),
            const SizedBox(width: 8),
            _ViewModeToggle(value: viewMode, onChanged: onViewModeChanged),
            const SizedBox(width: 8),
            DesktopTooltip(
              message:
                  onExport == null
                      ? 'Folder is empty'
                      : 'Export this folder as a .pgn file',
              child: FButton(
                style: FButtonStyle.outline(),
                onPress: onExport,
                child: const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.save_alt_rounded, size: 12),
                    SizedBox(width: 5),
                    Text('Export', style: TextStyle(fontSize: 12)),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ViewModeToggle extends StatelessWidget {
  const _ViewModeToggle({required this.value, required this.onChanged});

  final _GamesViewMode value;
  final ValueChanged<_GamesViewMode> onChanged;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 32,
      decoration: BoxDecoration(
        color: context.chessColors.panel,
        borderRadius: BorderRadius.circular(7),
        border: Border.all(color: context.chessColors.divider),
      ),
      padding: const EdgeInsets.all(2),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _ViewModeButton(
            icon: Icons.table_rows_outlined,
            tooltip: 'Table view',
            selected: value == _GamesViewMode.table,
            onTap: () => onChanged(_GamesViewMode.table),
          ),
          _ViewModeButton(
            icon: Icons.view_agenda_outlined,
            tooltip: 'Card view',
            selected: value == _GamesViewMode.compact,
            onTap: () => onChanged(_GamesViewMode.compact),
          ),
          _ViewModeButton(
            icon: Icons.view_list_rounded,
            tooltip: 'List view',
            selected: value == _GamesViewMode.list,
            onTap: () => onChanged(_GamesViewMode.list),
          ),
          _ViewModeButton(
            icon: Icons.grid_view_rounded,
            tooltip: 'Grid view',
            selected: value == _GamesViewMode.grid,
            onTap: () => onChanged(_GamesViewMode.grid),
          ),
        ],
      ),
    );
  }
}

class _ViewModeButton extends StatefulWidget {
  const _ViewModeButton({
    required this.icon,
    required this.tooltip,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String tooltip;
  final bool selected;
  final VoidCallback onTap;

  @override
  State<_ViewModeButton> createState() => _ViewModeButtonState();
}

class _ViewModeButtonState extends State<_ViewModeButton>
    with DeferredPointerStateMixin<_ViewModeButton> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final fg =
        widget.selected
            ? context.chessColors.accent
            : (_hovered
                ? context.chessColors.foreground
                : context.chessColors.secondary);
    final bg =
        widget.selected
            ? context.chessColors.accent.withValues(alpha: 0.14)
            : (_hovered ? context.chessColors.hover : Colors.transparent);
    return DesktopTooltip(
      message: widget.tooltip,
      child: ClickCursor(
        child: MouseRegion(
          onEnter: (_) => setStateAfterPointerEvent(() => _hovered = true),
          onExit: (_) => setStateAfterPointerEvent(() => _hovered = false),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: widget.onTap,
            child: AnimatedContainer(
              duration: _kLibraryHoverColorDuration,
              curve: _kLibraryHoverColorCurve,
              width: 30,
              height: 26,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: bg,
                borderRadius: BorderRadius.circular(5),
              ),
              child: _EasedColor(
                color: fg,
                builder:
                    (context, fg, _) => Icon(widget.icon, size: 13, color: fg),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// =====================================================================
// Games body — table or cards
// =====================================================================

class _GamesBody extends ConsumerWidget {
  const _GamesBody({
    required this.folder,
    required this.analyses,
    required this.filtered,
    required this.query,
    required this.viewMode,
    required this.sort,
    required this.onSortChange,
    required this.selectedIds,
    required this.onPrimeSelectionAnchor,
    required this.onRangeSelect,
    required this.onContextMenuSelect,
    required this.onGameAction,
  });

  final LibraryFolder folder;
  final LibraryCloudRowsSnapshot analyses;
  final List<SavedAnalysis> filtered;
  final String query;
  final _GamesViewMode viewMode;
  final _SortConfig sort;
  final ValueChanged<_SortConfig> onSortChange;
  final Set<String> selectedIds;
  final ValueChanged<int> onPrimeSelectionAnchor;
  final ValueChanged<int> onRangeSelect;
  final ValueChanged<int> onContextMenuSelect;
  final void Function(SavedAnalysis analysis, LibraryGameAction action)
  onGameAction;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // A background refresh (realtime revision or post-write nonce) keeps the
    // rows that are already on screen. Only a database with nothing loaded may
    // be replaced by a loading or error placeholder.
    if (analyses.isInitialLoading) {
      return Center(
        child: SizedBox(
          width: 18,
          height: 18,
          child: DesktopSpinner(
            strokeWidth: 2,
            valueColor: AlwaysStoppedAnimation(context.chessColors.accent),
          ),
        ),
      );
    }
    final loadError = analyses.error;
    if (loadError != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            'Could not load games: $loadError',
            style: TextStyle(color: context.chessColors.error, fontSize: 12),
          ),
        ),
      );
    }
    final all = analyses.rows ?? const <SavedAnalysis>[];
    if (all.isEmpty) {
      return _LibraryEmpty(
        icon:
            folder.isSubscribed
                ? Icons.cloud_off_rounded
                : Icons.collections_bookmark_outlined,
        title:
            folder.isSubscribed
                ? 'Subscribed folder is empty'
                : 'This folder is empty',
        message:
            folder.isSubscribed
                ? 'Wait for the owner to share games into it.'
                : 'Drop a .pgn onto this ${kIsWeb ? 'page' : 'window'}, '
                    'paste a PGN from your '
                    'clipboard, or use the Import PGN file action above.',
      );
    }
    if (filtered.isEmpty) {
      return _LibraryEmpty(
        icon: Icons.search_off_rounded,
        title: 'No games match "$query"',
        message: 'Try a different word or clear the search.',
      );
    }
    switch (viewMode) {
      case _GamesViewMode.table:
        return _GamesTable(
          rows: filtered,
          sort: sort,
          onSortChange: onSortChange,
          onOpen:
              (a) => _openAnalysis(
                ref,
                a,
                databaseTitle: folder.name,
                databaseAnalyses: all,
              ),
          canDelete: isWritableLibraryFolder(folder),
          selectedIds: selectedIds,
          onPrimeSelectionAnchor: onPrimeSelectionAnchor,
          onRangeSelect: onRangeSelect,
          onContextMenuSelect: onContextMenuSelect,
          onAction: onGameAction,
        );
      case _GamesViewMode.grid:
        return _GamesGrid(
          rows: filtered,
          databaseRows: all,
          databaseTitle: folder.name,
          onOpen:
              (a) => _openAnalysis(
                ref,
                a,
                databaseTitle: folder.name,
                databaseAnalyses: all,
              ),
          canDelete: isWritableLibraryFolder(folder),
          selectedIds: selectedIds,
          onPrimeSelectionAnchor: onPrimeSelectionAnchor,
          onRangeSelect: onRangeSelect,
          onContextMenuSelect: onContextMenuSelect,
          onAction: onGameAction,
        );
      case _GamesViewMode.compact:
        return _GamesCards(
          rows: filtered,
          databaseRows: all,
          databaseTitle: folder.name,
          layout: DesktopCardLayout.compact,
          onOpen:
              (a) => _openAnalysis(
                ref,
                a,
                databaseTitle: folder.name,
                databaseAnalyses: all,
              ),
          canDelete: isWritableLibraryFolder(folder),
          selectedIds: selectedIds,
          onPrimeSelectionAnchor: onPrimeSelectionAnchor,
          onRangeSelect: onRangeSelect,
          onContextMenuSelect: onContextMenuSelect,
          onAction: onGameAction,
        );
      case _GamesViewMode.list:
        return _GamesCards(
          rows: filtered,
          databaseRows: all,
          databaseTitle: folder.name,
          layout: DesktopCardLayout.list,
          onOpen:
              (a) => _openAnalysis(
                ref,
                a,
                databaseTitle: folder.name,
                databaseAnalyses: all,
              ),
          canDelete: isWritableLibraryFolder(folder),
          selectedIds: selectedIds,
          onPrimeSelectionAnchor: onPrimeSelectionAnchor,
          onRangeSelect: onRangeSelect,
          onContextMenuSelect: onContextMenuSelect,
          onAction: onGameAction,
        );
    }
  }
}

class _GamesCards extends StatelessWidget {
  const _GamesCards({
    required this.rows,
    required this.databaseRows,
    required this.databaseTitle,
    required this.layout,
    required this.onOpen,
    required this.canDelete,
    required this.selectedIds,
    required this.onPrimeSelectionAnchor,
    required this.onRangeSelect,
    required this.onContextMenuSelect,
    required this.onAction,
  });

  final List<SavedAnalysis> rows;
  final List<SavedAnalysis> databaseRows;
  final String databaseTitle;

  /// Vertical-list layouts only — [DesktopCardLayout.compact] or
  /// [DesktopCardLayout.list]. Grid renders through [_GamesGrid] (which
  /// can't share this single-column ListView).
  final DesktopCardLayout layout;
  final ValueChanged<SavedAnalysis> onOpen;
  final bool canDelete;
  final Set<String> selectedIds;
  final ValueChanged<int> onPrimeSelectionAnchor;
  final ValueChanged<int> onRangeSelect;
  final ValueChanged<int> onContextMenuSelect;
  final void Function(SavedAnalysis analysis, LibraryGameAction action)
  onAction;

  @override
  Widget build(BuildContext context) {
    return DesktopGameCardsFlow(
      layout: layout,
      padding: PageGrid.sides(context, top: 4, bottom: 20, phone: 20),
      itemCount: rows.length,
      itemBuilder: (context, i) {
        final a = rows[i];
        return LibraryGameContextMenu(
          analysis: a,
          canDelete: canDelete,
          canPaste: canDelete,
          onContextMenuOpening: () => onContextMenuSelect(i),
          onAction: (action) => onAction(a, action),
          child: _SelectableLibraryGameCard(
            index: i,
            selected: selectedIds.contains(a.id),
            onPrimeSelectionAnchor: onPrimeSelectionAnchor,
            onRangeSelect: onRangeSelect,
            child: DesktopGameCard(
              data: GameCardData.fromSavedAnalysis(a),
              onTap: () {
                if (HardwareKeyboard.instance.isShiftPressed) return;
                onOpen(a);
              },
              dragPayload: GameTabDragPayload(
                id: a.id,
                label: a.title,
                spawn: (r, {required focus}) async {
                  _openAnalysis(
                    r,
                    a,
                    focus: focus,
                    databaseTitle: databaseTitle,
                    databaseAnalyses: databaseRows,
                  );
                },
              ),
              layout: layout,
            ),
          ),
        );
      },
    );
  }
}

/// Grid rendering for the Library. Mirrors `_GamesGrid` in
/// `tournament_games_view.dart` (target ~280 px columns, square-ish
/// tiles), but wraps each cell in [LibraryGameContextMenu] so right-click
/// still opens the saved-analysis menu.
class _GamesGrid extends StatelessWidget {
  const _GamesGrid({
    required this.rows,
    required this.databaseRows,
    required this.databaseTitle,
    required this.onOpen,
    required this.canDelete,
    required this.selectedIds,
    required this.onPrimeSelectionAnchor,
    required this.onRangeSelect,
    required this.onContextMenuSelect,
    required this.onAction,
  });

  final List<SavedAnalysis> rows;
  final List<SavedAnalysis> databaseRows;
  final String databaseTitle;
  final ValueChanged<SavedAnalysis> onOpen;
  final bool canDelete;
  final Set<String> selectedIds;
  final ValueChanged<int> onPrimeSelectionAnchor;
  final ValueChanged<int> onRangeSelect;
  final ValueChanged<int> onContextMenuSelect;
  final void Function(SavedAnalysis analysis, LibraryGameAction action)
  onAction;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = DesktopGameCardsFlow.columnCountForWidth(
          DesktopCardLayout.grid,
          constraints.maxWidth - 40,
        );
        return DesktopScrollHost(
          child: GridView.builder(
            physics: const DesktopScrollPhysics(),
            padding: PageGrid.sides(context, top: 4, bottom: 20, phone: 20),
            addAutomaticKeepAlives: false,
            itemCount: rows.length,
            gridDelegate: DesktopBoardCardGridDelegate(crossAxisCount: columns),
            itemBuilder: (context, i) {
              final a = rows[i];
              return LibraryGameContextMenu(
                analysis: a,
                canDelete: canDelete,
                canPaste: canDelete,
                onContextMenuOpening: () => onContextMenuSelect(i),
                onAction: (action) => onAction(a, action),
                child: _SelectableLibraryGameCard(
                  index: i,
                  selected: selectedIds.contains(a.id),
                  onPrimeSelectionAnchor: onPrimeSelectionAnchor,
                  onRangeSelect: onRangeSelect,
                  child: DesktopGameCard(
                    data: GameCardData.fromSavedAnalysis(a),
                    onTap: () {
                      if (HardwareKeyboard.instance.isShiftPressed) return;
                      onOpen(a);
                    },
                    dragPayload: GameTabDragPayload(
                      id: a.id,
                      label: a.title,
                      spawn: (r, {required focus}) async {
                        _openAnalysis(
                          r,
                          a,
                          focus: focus,
                          databaseTitle: databaseTitle,
                          databaseAnalyses: databaseRows,
                        );
                      },
                    ),
                    layout: DesktopCardLayout.grid,
                  ),
                ),
              );
            },
          ),
        );
      },
    );
  }
}

class _SelectableLibraryGameCard extends StatefulWidget {
  const _SelectableLibraryGameCard({
    required this.index,
    required this.selected,
    required this.onPrimeSelectionAnchor,
    required this.onRangeSelect,
    required this.child,
  });

  final int index;
  final bool selected;
  final ValueChanged<int> onPrimeSelectionAnchor;
  final ValueChanged<int> onRangeSelect;
  final Widget child;

  @override
  State<_SelectableLibraryGameCard> createState() =>
      _SelectableLibraryGameCardState();
}

class _SelectableLibraryGameCardState
    extends State<_SelectableLibraryGameCard> {
  bool _suppressNextTap = false;

  @override
  Widget build(BuildContext context) {
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (event) {
        if (event.buttons & kPrimaryMouseButton == 0) return;
        if (HardwareKeyboard.instance.isShiftPressed) {
          widget.onRangeSelect(widget.index);
          _suppressNextTap = true;
        } else {
          widget.onPrimeSelectionAnchor(widget.index);
        }
      },
      onPointerMove: (event) {
        if (event.buttons & kPrimaryMouseButton == 0) return;
        widget.onRangeSelect(widget.index);
        _suppressNextTap = true;
      },
      child: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onTap: () {
          if (_suppressNextTap) {
            _suppressNextTap = false;
          }
        },
        // The selection ring is a foreground decoration, not a border on
        // the box: a Container border pads its child by the border width, so
        // selecting a card used to inset (and, while the decoration
        // animated, shimmy) the whole card by 0-1.5 px.
        child: AnimatedContainer(
          duration: _kLibraryHoverColorDuration,
          curve: _kLibraryHoverColorCurve,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            color: context.chessColors.accent.withValues(
              alpha: widget.selected ? 0.10 : 0,
            ),
          ),
          foregroundDecoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color:
                  widget.selected
                      ? context.chessColors.accent
                      : const Color(0x00000000),
              width: 1.5,
            ),
          ),
          child: widget.child,
        ),
      ),
    );
  }
}

// =====================================================================
// Sortable games table
// =====================================================================

class _GamesTable extends HookWidget {
  const _GamesTable({
    required this.rows,
    required this.sort,
    required this.onSortChange,
    required this.onOpen,
    required this.canDelete,
    required this.selectedIds,
    required this.onPrimeSelectionAnchor,
    required this.onRangeSelect,
    required this.onContextMenuSelect,
    required this.onAction,
  });

  final List<SavedAnalysis> rows;
  final _SortConfig sort;
  final ValueChanged<_SortConfig> onSortChange;
  final ValueChanged<SavedAnalysis> onOpen;
  final bool canDelete;
  final Set<String> selectedIds;
  final ValueChanged<int> onPrimeSelectionAnchor;
  final ValueChanged<int> onRangeSelect;
  final ValueChanged<int> onContextMenuSelect;
  final void Function(SavedAnalysis analysis, LibraryGameAction action)
  onAction;

  @override
  Widget build(BuildContext context) {
    final scrollController = useDesktopScrollController();
    final columnFlexes = useState(const _GamesTableColumnFlexes());
    final columnOrder = useState(_defaultGamesTableColumns);
    return Padding(
      padding: PageGrid.sides(context, top: 4, bottom: 20, phone: 20),
      child: Container(
        decoration: BoxDecoration(
          color: context.chessColors.panel,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: context.chessColors.divider),
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          children: [
            _GamesTableHeader(
              sort: sort,
              onSortChange: onSortChange,
              columnFlexes: columnFlexes.value,
              columnOrder: columnOrder.value,
              onColumnFlexesChanged: (next) => columnFlexes.value = next,
              onColumnOrderChanged: (next) => columnOrder.value = next,
            ),
            Divider(height: 1, color: context.chessColors.divider),
            Expanded(
              child: ListKeyboardScrollFocus(
                controller: scrollController,
                step: 48,
                child: ListView.separated(
                  controller: scrollController,
                  physics: const DesktopScrollPhysics(),
                  padding: EdgeInsets.zero,
                  itemCount: rows.length,
                  separatorBuilder:
                      (_, __) => Divider(
                        height: 1,
                        color: context.chessColors.divider,
                      ),
                  itemBuilder:
                      (context, i) => _GamesTableRow(
                        index: i + 1,
                        analysis: rows[i],
                        onOpen: () => onOpen(rows[i]),
                        canDelete: canDelete,
                        selectedIds: selectedIds,
                        columnFlexes: columnFlexes.value,
                        columnOrder: columnOrder.value,
                        onPrimeSelectionAnchor:
                            (_) => onPrimeSelectionAnchor(i),
                        onRangeSelect: (_) => onRangeSelect(i),
                        onContextMenuSelect: (_) => onContextMenuSelect(i),
                        onAction: (action) => onAction(rows[i], action),
                      ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// Shared column widths so header and rows always align. Every visible
// games-table column is resizable, reorderable, hideable, and addable.
const _kColNumber = 30.0;
const _kColElo = 56.0;
const _kColResult = 56.0;
const _kColEco = 62.0;
const _kColDate = 88.0;
const _kColSaved = 78.0;
const _kColPlayerWidth = 150.0;
const _kColEventWidth = 128.0;

const _defaultGamesTableColumns = <_GamesTableColumn>[
  _GamesTableColumn.number,
  _GamesTableColumn.white,
  _GamesTableColumn.whiteElo,
  _GamesTableColumn.result,
  _GamesTableColumn.black,
  _GamesTableColumn.blackElo,
  _GamesTableColumn.event,
  _GamesTableColumn.eco,
  _GamesTableColumn.date,
  _GamesTableColumn.saved,
];

enum _GamesTableColumn {
  number,
  white,
  whiteElo,
  result,
  black,
  blackElo,
  event,
  eco,
  date,
  saved,
}

extension _GamesTableColumnMeta on _GamesTableColumn {
  String get label => switch (this) {
    _GamesTableColumn.number => '#',
    _GamesTableColumn.white => 'White',
    _GamesTableColumn.whiteElo => 'Elo W',
    _GamesTableColumn.result => 'Result',
    _GamesTableColumn.black => 'Black',
    _GamesTableColumn.blackElo => 'Elo B',
    _GamesTableColumn.event => 'Event',
    _GamesTableColumn.eco => 'ECO',
    _GamesTableColumn.date => 'Date',
    _GamesTableColumn.saved => 'Saved',
  };

  _SortKey get sortKey => switch (this) {
    _GamesTableColumn.number => _SortKey.number,
    _GamesTableColumn.white => _SortKey.white,
    _GamesTableColumn.whiteElo => _SortKey.whiteElo,
    _GamesTableColumn.result => _SortKey.result,
    _GamesTableColumn.black => _SortKey.black,
    _GamesTableColumn.blackElo => _SortKey.blackElo,
    _GamesTableColumn.event => _SortKey.event,
    _GamesTableColumn.eco => _SortKey.eco,
    _GamesTableColumn.date => _SortKey.date,
    _GamesTableColumn.saved => _SortKey.saved,
  };

  /// Where the heading sits: over the column's values.
  MainAxisAlignment get headerAlignment => switch (this) {
    _GamesTableColumn.number ||
    _GamesTableColumn.whiteElo ||
    _GamesTableColumn.blackElo ||
    _GamesTableColumn.saved => MainAxisAlignment.end,
    _GamesTableColumn.result ||
    _GamesTableColumn.eco => MainAxisAlignment.center,
    _ => MainAxisAlignment.start,
  };
}

class _GamesTableColumnFlexes {
  const _GamesTableColumnFlexes({
    this.number = _kColNumber,
    this.white = _kColPlayerWidth,
    this.whiteElo = _kColElo,
    this.result = _kColResult,
    this.black = _kColPlayerWidth,
    this.blackElo = _kColElo,
    this.event = _kColEventWidth,
    this.eco = _kColEco,
    this.date = _kColDate,
    this.saved = _kColSaved,
  });

  final double number;
  final double white;
  final double whiteElo;
  final double result;
  final double black;
  final double blackElo;
  final double event;
  final double eco;
  final double date;
  final double saved;

  double widthFor(_GamesTableColumn column) => switch (column) {
    _GamesTableColumn.number => number,
    _GamesTableColumn.white => white,
    _GamesTableColumn.whiteElo => whiteElo,
    _GamesTableColumn.result => result,
    _GamesTableColumn.black => black,
    _GamesTableColumn.blackElo => blackElo,
    _GamesTableColumn.event => event,
    _GamesTableColumn.eco => eco,
    _GamesTableColumn.date => date,
    _GamesTableColumn.saved => saved,
  };

  _GamesTableColumnFlexes resized(_GamesTableColumn column, double delta) {
    return switch (column) {
      _GamesTableColumn.number => copyWith(number: number + delta),
      _GamesTableColumn.white => copyWith(white: white + delta),
      _GamesTableColumn.whiteElo => copyWith(whiteElo: whiteElo + delta),
      _GamesTableColumn.result => copyWith(result: result + delta),
      _GamesTableColumn.black => copyWith(black: black + delta),
      _GamesTableColumn.blackElo => copyWith(blackElo: blackElo + delta),
      _GamesTableColumn.event => copyWith(event: event + delta),
      _GamesTableColumn.eco => copyWith(eco: eco + delta),
      _GamesTableColumn.date => copyWith(date: date + delta),
      _GamesTableColumn.saved => copyWith(saved: saved + delta),
    };
  }

  _GamesTableColumnFlexes copyWith({
    double? number,
    double? white,
    double? whiteElo,
    double? result,
    double? black,
    double? blackElo,
    double? event,
    double? eco,
    double? date,
    double? saved,
  }) {
    double clampWidth(double value, double min, double max) =>
        value.clamp(min, max).toDouble();
    return _GamesTableColumnFlexes(
      number: clampWidth(number ?? this.number, 22, 70),
      white: clampWidth(white ?? this.white, 82, 280),
      whiteElo: clampWidth(whiteElo ?? this.whiteElo, 44, 110),
      result: clampWidth(result ?? this.result, 44, 110),
      black: clampWidth(black ?? this.black, 82, 280),
      blackElo: clampWidth(blackElo ?? this.blackElo, 44, 110),
      event: clampWidth(event ?? this.event, 70, _kGamesTableEventMaxWidth),
      eco: clampWidth(eco ?? this.eco, 44, 110),
      date: clampWidth(date ?? this.date, 64, 150),
      saved: clampWidth(saved ?? this.saved, 64, 150),
    );
  }
}

class _GamesTableHeader extends StatelessWidget {
  const _GamesTableHeader({
    required this.sort,
    required this.onSortChange,
    this.columnFlexes = const _GamesTableColumnFlexes(),
    this.columnOrder = _defaultGamesTableColumns,
    this.onColumnFlexesChanged,
    this.onColumnOrderChanged,
    this.leadingInset = 0,
  });

  final _SortConfig sort;
  final ValueChanged<_SortConfig> onSortChange;
  final _GamesTableColumnFlexes columnFlexes;
  final List<_GamesTableColumn> columnOrder;
  final ValueChanged<_GamesTableColumnFlexes>? onColumnFlexesChanged;
  final ValueChanged<List<_GamesTableColumn>>? onColumnOrderChanged;

  /// Extra room before the first label, for a table that sets its header
  /// exactly over rows that start after their selection bar.
  final double leadingInset;

  @override
  Widget build(BuildContext context) {
    void updateWidths(_GamesTableColumnFlexes next) {
      onColumnFlexesChanged?.call(next);
    }

    void reorder(_GamesTableColumn dragged, _GamesTableColumn target) {
      if (dragged == target || onColumnOrderChanged == null) return;
      final next = List<_GamesTableColumn>.of(columnOrder)..remove(dragged);
      final targetIndex = next.indexOf(target);
      next.insert(targetIndex < 0 ? next.length : targetIndex, dragged);
      onColumnOrderChanged!(next);
    }

    Future<void> showColumnMenu(
      _GamesTableColumn column,
      Offset position,
    ) async {
      if (onColumnOrderChanged == null) return;
      final hidden = _defaultGamesTableColumns
          .where((candidate) => !columnOrder.contains(candidate))
          .toList(growable: false);
      final picked = await showDesktopContextMenu<String>(
        context: context,
        position: position,
        width: 220,
        entries: [
          DesktopContextMenuItem(
            value: 'hide:${column.name}',
            icon: Icons.visibility_off_outlined,
            label: 'Hide ${column.label}',
            enabled: columnOrder.length > 1,
          ),
          if (hidden.isNotEmpty) const DesktopContextMenuDivider(),
          for (final hiddenColumn in hidden)
            DesktopContextMenuItem(
              value: 'add:${hiddenColumn.name}',
              icon: Icons.add_rounded,
              label: 'Add ${hiddenColumn.label}',
            ),
        ],
      );
      if (picked == null) return;
      final parts = picked.split(':');
      if (parts.length != 2) return;
      final pickedColumn = _defaultGamesTableColumns.firstWhere(
        (candidate) => candidate.name == parts[1],
        orElse: () => column,
      );
      if (parts[0] == 'hide') {
        if (columnOrder.length <= 1) return;
        onColumnOrderChanged!(
          columnOrder.where((candidate) => candidate != pickedColumn).toList(),
        );
      } else if (parts[0] == 'add' && !columnOrder.contains(pickedColumn)) {
        onColumnOrderChanged!([...columnOrder, pickedColumn]);
      }
    }

    Widget columnHeader(_GamesTableColumn column) {
      final header = GestureDetector(
        behavior: HitTestBehavior.opaque,
        onSecondaryTapDown:
            (details) =>
                unawaited(showColumnMenu(column, details.globalPosition)),
        child: SizedBox(
          width: columnFlexes.widthFor(column),
          child: _HeaderCell(
            label: column.label,
            key_: column.sortKey,
            sort: sort,
            onSortChange: onSortChange,
            alignment: column.headerAlignment,
          ),
        ),
      );

      return DragTarget<_GamesTableColumn>(
        onWillAcceptWithDetails: (details) => details.data != column,
        onAcceptWithDetails: (details) => reorder(details.data, column),
        builder: (context, candidateData, rejectedData) {
          final active = candidateData.isNotEmpty;
          return EscapableLongPressDraggable<_GamesTableColumn>(
            data: column,
            delay: const Duration(milliseconds: 150),
            feedback: Material(
              color: Colors.transparent,
              child: Container(
                width: columnFlexes.widthFor(column),
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                decoration: BoxDecoration(
                  color: context.chessColors.hover.withValues(alpha: 0.92),
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: context.chessColors.accent),
                ),
                child: Text(
                  column.label,
                  style: TextStyle(
                    color: context.chessColors.foreground,
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
            childWhenDragging: Opacity(opacity: 0.35, child: header),
            child: DecoratedBox(
              decoration: BoxDecoration(
                border:
                    active
                        ? Border(
                          left: BorderSide(
                            color: context.chessColors.accent,
                            width: 2,
                          ),
                        )
                        : null,
              ),
              child: header,
            ),
          );
        },
      );
    }

    final visibleColumns =
        columnOrder.isEmpty ? _defaultGamesTableColumns : columnOrder;

    return Container(
      padding: EdgeInsets.fromLTRB(8 + leadingInset, 10, 14, 10),
      color: context.chessColors.hover.withValues(alpha: 0.4),
      child: Row(
        children: [
          for (final column in visibleColumns) ...[
            columnHeader(column),
            _HeaderResizeGap(
              enabled: onColumnFlexesChanged != null,
              onDrag:
                  (delta) => updateWidths(columnFlexes.resized(column, delta)),
            ),
          ],
        ],
      ),
    );
  }
}

class _HeaderResizeGap extends StatefulWidget {
  const _HeaderResizeGap({required this.enabled, required this.onDrag});

  final bool enabled;
  final ValueChanged<double> onDrag;

  @override
  State<_HeaderResizeGap> createState() => _HeaderResizeGapState();
}

class _HeaderResizeGapState extends State<_HeaderResizeGap> {
  // Movement below the 2 px step is carried over instead of dropped, so slow
  // drags still move the column and fast ones do not jump in steps.
  double _pendingDelta = 0;

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled) return const SizedBox(width: 10);
    return MouseRegion(
      cursor: SystemMouseCursors.resizeColumn,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onHorizontalDragStart: (_) => _pendingDelta = 0,
        onHorizontalDragUpdate: (details) {
          _pendingDelta += details.primaryDelta ?? 0;
          if (_pendingDelta.abs() < 2) return;
          final delta = _pendingDelta;
          _pendingDelta = 0;
          widget.onDrag(delta);
        },
        child: SizedBox(
          width: 10,
          child: Center(
            child: SizedBox(
              width: 1,
              height: 18,
              child: DecoratedBox(
                decoration: BoxDecoration(color: context.chessColors.divider),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _HeaderCell extends StatefulWidget {
  const _HeaderCell({
    required this.label,
    required this.key_,
    required this.sort,
    required this.onSortChange,
    this.alignment = MainAxisAlignment.start,
  });

  final String label;
  final _SortKey key_;
  final _SortConfig sort;
  final ValueChanged<_SortConfig> onSortChange;
  final MainAxisAlignment alignment;

  @override
  State<_HeaderCell> createState() => _HeaderCellState();
}

class _HeaderCellState extends State<_HeaderCell>
    with DeferredPointerStateMixin<_HeaderCell> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final active = widget.sort.key == widget.key_;
    final color =
        active
            ? context.chessColors.accent
            : (_hovered
                ? context.chessColors.foreground
                : context.chessColors.metadata);
    return ClickCursor(
      child: MouseRegion(
        onEnter: (_) => setStateAfterPointerEvent(() => _hovered = true),
        onExit: (_) => setStateAfterPointerEvent(() => _hovered = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap:
              () => widget.onSortChange(widget.sort._toggleOrSet(widget.key_)),
          child: _EasedColor(
            color: color,
            builder:
                (context, color, _) => Row(
                  mainAxisAlignment: widget.alignment,
                  children: [
                    // Columns are user-resizable, so a label must give way inside its
                    // own cell instead of spilling past it: a header sliced by the
                    // column edge reads as broken, an ellipsis reads as narrowed.
                    Flexible(
                      child: Text(
                        widget.label,
                        maxLines: 1,
                        softWrap: false,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: color,
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.4,
                        ),
                      ),
                    ),
                    if (active) ...[
                      const SizedBox(width: 4),
                      Icon(
                        widget.sort.dir == _SortDir.asc
                            ? Icons.arrow_upward_rounded
                            : Icons.arrow_downward_rounded,
                        size: 11,
                        color: color,
                      ),
                    ],
                  ],
                ),
          ),
        ),
      ),
    );
  }
}

class _GamesTableRow extends StatefulWidget {
  const _GamesTableRow({
    required this.index,
    required this.analysis,
    required this.onOpen,
    required this.canDelete,
    required this.selectedIds,
    this.columnFlexes = const _GamesTableColumnFlexes(),
    this.columnOrder = _defaultGamesTableColumns,
    required this.onPrimeSelectionAnchor,
    required this.onRangeSelect,
    required this.onContextMenuSelect,
    required this.onAction,
  });

  final int index;
  final SavedAnalysis analysis;
  final VoidCallback onOpen;
  final bool canDelete;
  final Set<String> selectedIds;
  final _GamesTableColumnFlexes columnFlexes;
  final List<_GamesTableColumn> columnOrder;
  final ValueChanged<int> onPrimeSelectionAnchor;
  final ValueChanged<int> onRangeSelect;
  final ValueChanged<int> onContextMenuSelect;
  final ValueChanged<LibraryGameAction> onAction;

  @override
  State<_GamesTableRow> createState() => _GamesTableRowState();
}

class _GamesTableRowState extends State<_GamesTableRow>
    with DeferredPointerStateMixin<_GamesTableRow> {
  bool _hovered = false;
  bool _suppressNextTap = false;

  bool get _selected => widget.selectedIds.contains(widget.analysis.id);

  @override
  Widget build(BuildContext context) {
    final a = widget.analysis;
    final meta = a.chessGame.metadata;
    String s(String key) => (meta[key]?.toString() ?? '').trim();

    final whiteName = s('White').isNotEmpty ? s('White') : (a.whiteName ?? '');
    final blackName = s('Black').isNotEmpty ? s('Black') : (a.blackName ?? '');
    final whiteFed =
        s('WhiteFederation').isNotEmpty ? s('WhiteFederation') : s('WhiteFed');
    final blackFed =
        s('BlackFederation').isNotEmpty ? s('BlackFederation') : s('BlackFed');
    int? fideId(String key) {
      final value = int.tryParse(s(key)) ?? 0;
      return value > 0 ? value : null;
    }

    final whiteTitle = s('WhiteTitle');
    final blackTitle = s('BlackTitle');
    final whiteRating = s('WhiteElo');
    final blackRating = s('BlackElo');
    final whiteFideId = fideId('WhiteFideId');
    final blackFideId = fideId('BlackFideId');
    final event = desktopTableDisplayValue(s('Event'));
    final round = desktopTableDisplayValue(s('Round'));
    final eco = s('ECO');
    final result = s('Result');

    final eventLine =
        round.isNotEmpty && round != '?'
            ? (event.isEmpty ? 'Round $round' : '$event · R$round')
            : event;

    final card = GameTabDragPayload(
      id: a.id,
      label: a.title,
      spawn: (r, {required focus}) async {
        _openAnalysis(r, a, focus: focus);
      },
    );

    Widget cell(_GamesTableColumn column) {
      return SizedBox(
        width: widget.columnFlexes.widthFor(column),
        child: switch (column) {
          _GamesTableColumn.number => Text(
            widget.index.toString(),
            textAlign: TextAlign.right,
            style: TextStyle(
              color: context.chessColors.muted,
              fontSize: 11,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
          _GamesTableColumn.white => _PlayerCell(
            name: whiteName,
            federation: whiteFed,
            fideId: whiteFideId,
            title: whiteTitle,
            abbreviate: false,
          ),
          _GamesTableColumn.whiteElo => _RatingCell(rating: whiteRating),
          _GamesTableColumn.result => _ResultPill(result: result),
          _GamesTableColumn.black => _PlayerCell(
            name: blackName,
            federation: blackFed,
            fideId: blackFideId,
            title: blackTitle,
            abbreviate: false,
          ),
          _GamesTableColumn.blackElo => _RatingCell(rating: blackRating),
          _GamesTableColumn.event => Text(
            eventLine,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: context.chessColors.secondary,
              fontSize: 12,
            ),
          ),
          _GamesTableColumn.eco => _EcoCell(eco: eco),
          _GamesTableColumn.date => Text(
            _displayGameDate(s('Date')),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: context.chessColors.secondary,
              fontSize: 11,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
          _GamesTableColumn.saved => Text(
            _relativeTime(a.updatedAt),
            textAlign: TextAlign.right,
            style: TextStyle(
              color: context.chessColors.muted,
              fontSize: 11,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
        },
      );
    }

    return LibraryGameContextMenu(
      analysis: a,
      canDelete: widget.canDelete,
      canPaste: widget.canDelete,
      onContextMenuOpening: () => widget.onContextMenuSelect(0),
      useLongPress: false,
      onAction: widget.onAction,
      child: ClickCursor(
        child: MouseRegion(
          onEnter: (_) {
            if (!scrollHoverSuppressed && !_hovered) {
              setStateAfterPointerEvent(() => _hovered = true);
            }
          },
          onHover: (_) {
            if (!scrollHoverSuppressed && !_hovered) {
              setStateAfterPointerEvent(() => _hovered = true);
            }
          },
          onExit: (_) {
            if (_hovered) setStateAfterPointerEvent(() => _hovered = false);
          },
          child: EscapableLongPressDraggable<GameTabDragPayload>(
            data: card,
            delay: const Duration(milliseconds: 220),
            hapticFeedbackOnStart: false,
            dragAnchorStrategy: pointerDragAnchorStrategy,
            feedback: _RowDragFeedback(
              label: '${_short(whiteName)} vs ${_short(blackName)}',
            ),
            child: Listener(
              behavior: HitTestBehavior.opaque,
              onPointerDown: (event) {
                if (event.buttons & kPrimaryMouseButton != 0) {
                  if (HardwareKeyboard.instance.isShiftPressed) {
                    widget.onRangeSelect(0);
                    _suppressNextTap = true;
                  } else {
                    widget.onPrimeSelectionAnchor(0);
                  }
                }
                if (event.buttons & kTertiaryButton != 0) {
                  widget.onAction(LibraryGameAction.openInNewTab);
                }
              },
              onPointerMove: (event) {
                if (event.buttons & kPrimaryMouseButton != 0) {
                  widget.onRangeSelect(0);
                  _suppressNextTap = true;
                }
              },
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () {
                  if (_suppressNextTap) {
                    _suppressNextTap = false;
                  }
                },
                onDoubleTap: () {
                  if (isNewTabModifierPressed()) {
                    widget.onAction(LibraryGameAction.openInNewTab);
                    return;
                  }
                  widget.onOpen();
                },
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 100),
                  curve: _kLibraryHoverColorCurve,
                  decoration: librarySelectedRowDecoration(
                    context,
                    selected: _selected,
                    hovered: _hovered,
                    bottomDivider: false,
                    selectedTint: 0.18,
                  ),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                  child: Row(
                    children: [
                      for (final column in widget.columnOrder) ...[
                        cell(column),
                        const SizedBox(width: 10),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// The library table cells now live in library_table_row_style.dart so the
// imported-local-database table renders identical rows. These aliases keep the
// existing private call-sites in this file unchanged.
typedef _PlayerCell = LibraryTablePlayerCell;
typedef _RatingCell = LibraryTableRatingCell;
typedef _EcoCell = LibraryTableEcoCell;
typedef _ResultPill = LibraryTableResultPill;

class _RowDragFeedback extends StatelessWidget {
  const _RowDragFeedback({required this.label});
  final String label;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: context.chessColors.hover,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: context.chessColors.accent.withValues(alpha: 0.6),
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.4),
              blurRadius: 12,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.grid_4x4_outlined,
              size: 14,
              color: context.chessColors.accent,
            ),
            const SizedBox(width: 8),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 220),
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: context.chessColors.foreground,
                  fontSize: 13,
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

// =====================================================================
// Sorting + relative-time helpers
// =====================================================================

void _sortAnalyses(List<SavedAnalysis> rows, _SortConfig c) {
  String s(SavedAnalysis x, String key) =>
      (x.chessGame.metadata[key]?.toString() ?? '').trim().toLowerCase();
  int rating(SavedAnalysis x, String key) => int.tryParse(s(x, key)) ?? -1;
  // The database's own order: the latest save first, a file's games in the
  // order of the file (SavedGameFileOrder). The phone lists it the same way.
  int inDatabase(SavedAnalysis a, SavedAnalysis b) {
    final byTime = b.createdAt.compareTo(a.createdAt);
    return byTime != 0 ? byTime : b.id.compareTo(a.id);
  }

  int cmp(SavedAnalysis a, SavedAnalysis b) {
    switch (c.key) {
      case _SortKey.number:
        return inDatabase(a, b);
      case _SortKey.white:
        return s(a, 'White').compareTo(s(b, 'White'));
      case _SortKey.whiteElo:
        return rating(a, 'WhiteElo').compareTo(rating(b, 'WhiteElo'));
      case _SortKey.result:
        return s(a, 'Result').compareTo(s(b, 'Result'));
      case _SortKey.black:
        return s(a, 'Black').compareTo(s(b, 'Black'));
      case _SortKey.blackElo:
        return rating(a, 'BlackElo').compareTo(rating(b, 'BlackElo'));
      case _SortKey.event:
        return s(a, 'Event').compareTo(s(b, 'Event'));
      case _SortKey.eco:
        return s(a, 'ECO').compareTo(s(b, 'ECO'));
      case _SortKey.date:
        return s(a, 'Date').compareTo(s(b, 'Date'));
      case _SortKey.saved:
        return a.updatedAt.compareTo(b.updatedAt);
    }
  }

  // List.sort shuffles equal rows, so they fall back to the database's order.
  rows.sort((a, b) {
    final order = c.dir == _SortDir.asc ? cmp(a, b) : cmp(b, a);
    return order != 0 ? order : inDatabase(a, b);
  });
}

String _displayGameDate(String raw) {
  final value = desktopTableDisplayValue(raw);
  if (value.isEmpty) return '';
  final parts = value.split('.');
  if (parts.length == 3) {
    final year = parts[0];
    final month = parts[1];
    final day = parts[2];
    if (year.isEmpty || year.contains('?')) return '';
    if (month == '??' && day == '??') return year;
    if (day == '??') return '$month.$year';
    return '$day.$month.$year';
  }
  return value;
}

@visibleForTesting
String debugLibraryDisplayGameDate(String raw) => _displayGameDate(raw);

@visibleForTesting
double get debugLibrarySavedRowExtent => _kDatabaseWorkspaceSavedRowExtent;

@visibleForTesting
double get debugLibraryTwicRowExtent => _kDatabaseWorkspaceTwicRowExtent;

@visibleForTesting
double get debugLibraryLocalRowExtent => _kLocalMiniPreviewRowExtent;

@visibleForTesting
List<LocalChessGame> debugFilterLocalMiniPreviewGames(
  List<LocalChessGame> games,
  String query,
) => _filterLocalMiniPreviewGames(games, query);

@visibleForTesting
void debugScrollLibraryListToIndex(
  ScrollController controller,
  int index,
  double rowExtent,
) {
  _scrollDatabaseWorkspaceListToIndex(controller, index, rowExtent);
}

@visibleForTesting
void debugSortLibraryAnalysesForTest(
  List<SavedAnalysis> rows, {
  required String key,
  required bool ascending,
}) {
  final sortKey = switch (key) {
    'number' => _SortKey.number,
    'white' => _SortKey.white,
    'eloW' => _SortKey.whiteElo,
    'result' => _SortKey.result,
    'black' => _SortKey.black,
    'eloB' => _SortKey.blackElo,
    'event' => _SortKey.event,
    'eco' => _SortKey.eco,
    'date' => _SortKey.date,
    'saved' => _SortKey.saved,
    _ => throw ArgumentError.value(key, 'key', 'Unknown library sort key'),
  };
  _sortAnalyses(
    rows,
    _SortConfig(sortKey, ascending ? _SortDir.asc : _SortDir.desc),
  );
}

String _relativeTime(DateTime t) {
  final d = DateTime.now().difference(t);
  if (d.inSeconds < 60) return 'just now';
  if (d.inMinutes < 60) return '${d.inMinutes}m ago';
  if (d.inHours < 24) return '${d.inHours}h ago';
  if (d.inDays < 7) return '${d.inDays}d ago';
  if (d.inDays < 30) return '${d.inDays ~/ 7}w ago';
  if (d.inDays < 365) return '${d.inDays ~/ 30}mo ago';
  return '${d.inDays ~/ 365}y ago';
}

String _short(String n) {
  if (n.trim().isEmpty) return '—';
  return desktopPlayerSurname(n);
}

void _openLocalPreviewGame(
  WidgetRef ref,
  LocalChessGame localGame, {
  required String databaseTitle,
  required List<LocalChessGame> databaseGames,
  PlayerOpeningTreeIndex? localOpeningTreeIndex,
  String? initialFen,
  bool focus = true,
}) {
  final pgn = localGame.rawPgn.trim();
  if (pgn.isEmpty) return;
  openBoardGameTab(
    ref,
    _boardArgsForLocalPreviewGame(
      localGame,
      databaseTitle: databaseTitle,
      databaseGames: databaseGames,
      localOpeningTreeIndex: localOpeningTreeIndex,
      initialFen: initialFen,
    ),
    reuseExisting: false,
    focus: focus,
  );
}

BoardTabGameArgs _boardArgsForLocalPreviewGame(
  LocalChessGame localGame, {
  required String databaseTitle,
  required List<LocalChessGame> databaseGames,
  PlayerOpeningTreeIndex? localOpeningTreeIndex,
  String? initialFen,
}) {
  final game = localGame.game;
  final md = game.metadata;
  String s(String key) => (md[key]?.toString() ?? '').trim();
  int rating(String key) => int.tryParse(s(key)) ?? 0;
  int? fideId(String key) {
    final value = rating(key);
    return value > 0 ? value : null;
  }

  final pgn = localGame.rawPgn;
  return BoardTabGameArgs(
    pgn: pgn,
    label: localGame.title,
    whiteName: s('White'),
    blackName: s('Black'),
    whiteFederation:
        s('WhiteFederation').isNotEmpty ? s('WhiteFederation') : s('WhiteFed'),
    blackFederation:
        s('BlackFederation').isNotEmpty ? s('BlackFederation') : s('BlackFed'),
    whiteTitle: s('WhiteTitle'),
    blackTitle: s('BlackTitle'),
    whiteRating: rating('WhiteElo'),
    blackRating: rating('BlackElo'),
    whiteFideId: fideId('WhiteFideId'),
    blackFideId: fideId('BlackFideId'),
    fenSeed: game.startingFen,
    initialFen: initialFen,
    databaseTitle: databaseTitle,
    databaseGames: [
      for (final game in _localPreviewBoardContextGames(
        localGame,
        databaseGames,
      ))
        _summaryFromLocalPreviewGame(game),
    ],
    localOpeningTreeIndex: localOpeningTreeIndex,
    localOpeningTreeTitle: databaseTitle,
    enableLocalOpeningTreePicker: true,
    gameListSelectedId: localGame.id,
    librarySaveOrigin: BoardTabLibrarySaveOrigin.localPgnFile(
      sourcePath: localGame.sourcePath,
      sourceIndex: localGame.indexInFile,
      sourceFileGameCount: localGame.fileGameCount,
      sourcePgnFingerprint: localGame.pgnFingerprint,
      sourceRecordRevision: localPgnRecordRevision(pgn),
      title: localGame.title,
    ),
  );
}

const int _kLocalPreviewBoardContextRadius = 30;

List<LocalChessGame> _localPreviewBoardContextGames(
  LocalChessGame selected,
  List<LocalChessGame> databaseGames,
) {
  if (databaseGames.isEmpty) return <LocalChessGame>[selected];

  final selectedIndex = databaseGames.indexWhere(
    (game) => game.id == selected.id,
  );
  if (selectedIndex < 0) return <LocalChessGame>[selected];

  final start =
      selectedIndex - _kLocalPreviewBoardContextRadius < 0
          ? 0
          : selectedIndex - _kLocalPreviewBoardContextRadius;
  final end =
      selectedIndex + _kLocalPreviewBoardContextRadius + 1 >
              databaseGames.length
          ? databaseGames.length
          : selectedIndex + _kLocalPreviewBoardContextRadius + 1;
  return databaseGames.sublist(start, end);
}

TournamentGameSummary _summaryFromLocalPreviewGame(LocalChessGame localGame) {
  final game = localGame.game;
  final md = game.metadata;
  String s(String key) => (md[key]?.toString() ?? '').trim();
  int rating(String key) => int.tryParse(s(key)) ?? 0;
  int? fideId(String key) {
    final value = rating(key);
    return value > 0 ? value : null;
  }

  final pgn = localGame.rawPgn.trim();
  final lastFen =
      game.mainline.isNotEmpty ? game.mainline.last.fen : game.startingFen;
  return TournamentGameSummary(
    id: localGame.id,
    name: localGame.title,
    whitePlayer: s('White'),
    blackPlayer: s('Black'),
    whiteFederation:
        s('WhiteFederation').isNotEmpty ? s('WhiteFederation') : s('WhiteFed'),
    blackFederation:
        s('BlackFederation').isNotEmpty ? s('BlackFederation') : s('BlackFed'),
    whiteTitle: s('WhiteTitle'),
    blackTitle: s('BlackTitle'),
    whiteRating: rating('WhiteElo'),
    blackRating: rating('BlackElo'),
    whiteFideId: fideId('WhiteFideId'),
    blackFideId: fideId('BlackFideId'),
    hasPgn: pgn.isNotEmpty,
    pgn: pgn.isEmpty ? null : pgn,
    fen: lastFen,
    roundLabel: s('Round'),
    status: _statusFromResult(s('Result')),
    openingName: s('Opening').isNotEmpty ? s('Opening') : s('ECO'),
    hasStarted: localGame.hasMoves,
    localPgnSource: TournamentGameLocalPgnSource(
      sourcePath: localGame.sourcePath,
      sourceIndex: localGame.indexInFile,
      sourceFileGameCount: localGame.fileGameCount,
      pgnFingerprint: localGame.pgnFingerprint,
      recordRevision: localPgnRecordRevision(pgn),
      title: localGame.title,
    ),
  );
}

void _openAnalysis(
  WidgetRef ref,
  SavedAnalysis analysis, {
  bool focus = true,
  String databaseTitle = '',
  List<SavedAnalysis> databaseAnalyses = const <SavedAnalysis>[],
  String? initialFen,
  DesktopAccessContext? accessContext,
}) {
  final pgn = exportGameToPgn(analysis.chessGame).trim();
  if (pgn.isEmpty) return;
  openBoardGameTab(
    ref,
    _boardArgsForAnalysis(
      analysis,
      pgn: pgn,
      databaseTitle: databaseTitle,
      databaseAnalyses: databaseAnalyses,
      initialFen: initialFen,
      accessContext: accessContext,
    ),
    reuseExisting: false,
    focus: focus,
  );
}

/// Opens a liked game that the My Likes destination has already admitted at
/// tap time. [openable] is the board's game list: likes outside the free window
/// are not in it, so stepping between games cannot cross the window. The board
/// carries Likes provenance, so the central admission (and a detached window or
/// a restored tab) applies the same window instead of treating the row as an
/// owned document.
void openLibraryLikedAnalysis(
  WidgetRef ref,
  SavedAnalysis analysis, {
  required List<SavedAnalysis> openable,
  bool newWindow = false,
}) {
  final accessContext = likedGameAccessContext(
    analysis,
    DesktopAction.openContent,
  );
  if (newWindow) {
    unawaited(
      _openAnalysisWindow(
        ref,
        analysis,
        databaseTitle: 'My Likes',
        databaseAnalyses: openable,
        accessContext: accessContext,
      ),
    );
    return;
  }
  _openAnalysis(
    ref,
    analysis,
    databaseTitle: 'My Likes',
    databaseAnalyses: openable,
    accessContext: accessContext,
  );
}

Future<void> _openAnalysisWindow(
  WidgetRef ref,
  SavedAnalysis analysis, {
  String databaseTitle = '',
  List<SavedAnalysis> databaseAnalyses = const <SavedAnalysis>[],
  String? initialFen,
  DesktopAccessContext? accessContext,
}) async {
  final pgn = exportGameToPgn(analysis.chessGame).trim();
  if (pgn.isEmpty) return;
  await openBoardGameWindow(
    ref,
    _boardArgsForAnalysis(
      analysis,
      pgn: pgn,
      databaseTitle: databaseTitle,
      databaseAnalyses: databaseAnalyses,
      initialFen: initialFen,
      accessContext: accessContext,
    ),
  );
}

BoardTabGameArgs _boardArgsForAnalysis(
  SavedAnalysis analysis, {
  required String pgn,
  String databaseTitle = '',
  List<SavedAnalysis> databaseAnalyses = const <SavedAnalysis>[],
  String? initialFen,
  DesktopAccessContext? accessContext,
}) {
  final game = analysis.chessGame;
  final md = game.metadata;
  String s(String key) => (md[key]?.toString() ?? '').trim();
  int rating(String key) => int.tryParse(s(key)) ?? 0;
  int? fideId(String key) {
    final value = rating(key);
    return value > 0 ? value : null;
  }

  final whiteName =
      s('White').isNotEmpty ? s('White') : (analysis.whiteName ?? '');
  final blackName =
      s('Black').isNotEmpty ? s('Black') : (analysis.blackName ?? '');
  final fallbackTitle =
      whiteName.isEmpty && blackName.isEmpty
          ? analysis.title
          : '${whiteName.isEmpty ? 'White' : whiteName} vs '
              '${blackName.isEmpty ? 'Black' : blackName}';
  return BoardTabGameArgs(
    pgn: pgn,
    label: analysis.title.isEmpty ? fallbackTitle : analysis.title,
    whiteName: whiteName,
    blackName: blackName,
    whiteFederation:
        s('WhiteFederation').isNotEmpty ? s('WhiteFederation') : s('WhiteFed'),
    blackFederation:
        s('BlackFederation').isNotEmpty ? s('BlackFederation') : s('BlackFed'),
    whiteTitle: s('WhiteTitle'),
    blackTitle: s('BlackTitle'),
    whiteRating: rating('WhiteElo'),
    blackRating: rating('BlackElo'),
    whiteFideId: fideId('WhiteFideId'),
    blackFideId: fideId('BlackFideId'),
    fenSeed: game.startingFen,
    initialFen: initialFen,
    databaseTitle: databaseTitle,
    databaseGames: _summariesFromAnalyses(
      databaseAnalyses.isEmpty ? <SavedAnalysis>[analysis] : databaseAnalyses,
    ),
    gameListSelectedId: analysis.id,
    librarySaveOrigin: BoardTabLibrarySaveOrigin.cloudSavedAnalysis(
      analysisId: analysis.id,
      title: analysis.title.isEmpty ? fallbackTitle : analysis.title,
    ),
    accessContext: accessContext,
  );
}

List<TournamentGameSummary> _summariesFromAnalyses(
  List<SavedAnalysis> analyses, {
  Map<String, String> sourcePgnById = const <String, String>{},
}) {
  return [
    for (final analysis in analyses)
      _summaryFromAnalysis(analysis, sourcePgn: sourcePgnById[analysis.id]),
  ];
}

/// [sourcePgn] is the game's text as it was published, for rows that have
/// one: the board then replays that text rather than a re-export of the
/// parsed game.
TournamentGameSummary _summaryFromAnalysis(
  SavedAnalysis analysis, {
  String? sourcePgn,
}) {
  final game = analysis.chessGame;
  final md = game.metadata;
  String s(String key) => (md[key]?.toString() ?? '').trim();
  int rating(String key) => int.tryParse(s(key)) ?? 0;
  int? fideId(String key) {
    final value = rating(key);
    return value > 0 ? value : null;
  }

  final whiteName =
      s('White').isNotEmpty ? s('White') : (analysis.whiteName ?? '');
  final blackName =
      s('Black').isNotEmpty ? s('Black') : (analysis.blackName ?? '');
  final fallbackTitle =
      whiteName.isEmpty && blackName.isEmpty
          ? 'Game ${analysis.id}'
          : '${whiteName.isEmpty ? 'White' : whiteName} vs '
              '${blackName.isEmpty ? 'Black' : blackName}';
  final pgn = (sourcePgn ?? exportGameToPgn(game)).trim();
  final lastFen =
      game.mainline.isNotEmpty ? game.mainline.last.fen : game.startingFen;
  return TournamentGameSummary(
    id: analysis.id,
    name: analysis.title.isEmpty ? fallbackTitle : analysis.title,
    whitePlayer: whiteName,
    blackPlayer: blackName,
    whiteFederation:
        s('WhiteFederation').isNotEmpty ? s('WhiteFederation') : s('WhiteFed'),
    blackFederation:
        s('BlackFederation').isNotEmpty ? s('BlackFederation') : s('BlackFed'),
    whiteTitle: s('WhiteTitle'),
    blackTitle: s('BlackTitle'),
    whiteRating: rating('WhiteElo'),
    blackRating: rating('BlackElo'),
    whiteFideId: fideId('WhiteFideId'),
    blackFideId: fideId('BlackFideId'),
    hasPgn: pgn.isNotEmpty,
    pgn: pgn.isEmpty ? null : pgn,
    fen: lastFen,
    roundLabel: s('Round'),
    status: _statusFromResult(s('Result')),
    openingName: analysis.openingName ?? s('Opening'),
    startsAt: analysis.updatedAt,
    hasStarted: game.mainline.isNotEmpty,
  );
}

GameStatus _statusFromResult(String result) {
  switch (result.replaceAll('½', '1/2').trim()) {
    case '1-0':
      return GameStatus.whiteWins;
    case '0-1':
      return GameStatus.blackWins;
    case '1/2-1/2':
      return GameStatus.draw;
    case '*':
      return GameStatus.ongoing;
    default:
      return GameStatus.unknown;
  }
}

// =====================================================================
// Folder action handlers (rename / new sub / export / delete / drop)
// =====================================================================

Future<void> _onGameAction({
  required BuildContext context,
  required WidgetRef ref,
  required SavedAnalysis analysis,
  required LibraryGameAction action,
  required bool canWrite,
  required VoidCallback onChanged,
}) async {
  switch (action) {
    case LibraryGameAction.open:
      _openAnalysis(ref, analysis);
    case LibraryGameAction.openInNewTab:
      _openAnalysis(ref, analysis, focus: false);
    case LibraryGameAction.openInNewWindow:
      await _openAnalysisWindow(ref, analysis);
    case LibraryGameAction.share:
      await showSavedAnalysisShareDialog(context: context, analysis: analysis);
    case LibraryGameAction.copyShareLink:
      await copyDesktopShareUrl(
        context,
        buildSavedAnalysisShareUrl(analysis),
        copiedLabel: 'Game link copied to clipboard',
        missingLabel: 'This saved game has no source share link.',
      );
    case LibraryGameAction.gameInfo:
      await showSavedAnalysisGameInfoDialog(
        context,
        ref,
        analysis: analysis,
        editable: canWrite,
      );
    case LibraryGameAction.copyPgn:
      await _onCopyPgn(context: context, analysis: analysis);
    case LibraryGameAction.saveToCloud:
      await _saveAnalysisCopyToCloud(
        context: context,
        ref: ref,
        analysis: analysis,
      );
    case LibraryGameAction.selectAll:
    case LibraryGameAction.pasteGames:
      // These are handled by the folder list, where the complete visible
      // selection and shared Ctrl/Cmd+V import callback are available.
      return;
    case LibraryGameAction.copyFen:
      await _onCopyFen(context: context, analysis: analysis);
    case LibraryGameAction.exportPgn:
      await _onExportSingle(context: context, analysis: analysis);
    case LibraryGameAction.delete:
      await _onDeleteGame(
        context: context,
        ref: ref,
        analysis: analysis,
        onChanged: onChanged,
      );
  }
}

/// "Save To Cloud" on a cloud database row: write *another* copy of the game
/// into a chosen cloud database through the shared save pipeline, so destination
/// selection, quota admission and dedupe behave exactly like a Board save.
///
/// The row already lives in the cloud, so this is an explicit copy — never a
/// move, and never a silent overwrite of the source row.
Future<void> _saveAnalysisCopyToCloud({
  required BuildContext context,
  required WidgetRef ref,
  required SavedAnalysis analysis,
}) async {
  if (analysis.chessGame.mainline.isEmpty) {
    _toast(context, 'Nothing to copy — the game has no moves.', error: true);
    return;
  }
  final title = analysis.title.trim();
  final outcome = await showLibrarySaveToFolderDialog(
    context: context,
    ref: ref,
    games: <ChessGame>[analysis.chessGame],
    sourceLabel: title.isEmpty ? 'library game' : title,
    destinationMode: LibrarySaveDestinationMode.cloudOnly,
  );
  if (outcome == null || !outcome.didSave || !context.mounted) return;
  _toast(context, outcome.toToastMessage());
}

Future<void> _onCopyPgn({
  required BuildContext context,
  required SavedAnalysis analysis,
}) async {
  if (!await ensureWebPgnAccess(context, importing: false)) return;
  // Leaves the app: standard NAGs only, wrapped movetext, terminated file.
  // The exact ChessEver class travels in the private
  // `[ChessEverClassification …]` header tag.
  final pgn = toExternalCompatiblePgn(exportGameToPgn(analysis.chessGame));
  if (pgn.trim().isEmpty) {
    if (!context.mounted) return;
    _toast(context, 'Nothing to copy — the game has no moves.', error: true);
    return;
  }
  await Clipboard.setData(ClipboardData(text: pgn));
  if (!context.mounted) return;
  _toast(context, 'Copied PGN to clipboard.');
}

Future<void> _onCopyFen({
  required BuildContext context,
  required SavedAnalysis analysis,
}) async {
  // Without entering the board view, the most useful position is the one
  // after the last played move (the "current" position from the player's
  // perspective). Falls back to the starting FEN for empty studies.
  final mainline = analysis.chessGame.mainline;
  final fen =
      mainline.isEmpty ? analysis.chessGame.startingFen : mainline.last.fen;
  await Clipboard.setData(ClipboardData(text: fen));
  if (!context.mounted) return;
  final label = mainline.isEmpty ? 'starting FEN' : 'final-position FEN';
  _toast(context, 'Copied $label to clipboard.');
}

Future<void> _onExportSingle({
  required BuildContext context,
  required SavedAnalysis analysis,
}) async {
  final result = await exportSingleAnalysisToDisk(analysis: analysis);
  if (!context.mounted) return;
  if (result.error != null) {
    _toast(context, 'Export failed: ${result.error}', error: true);
    return;
  }
  if (result.cancelled) return;
  if (!result.didWrite) {
    _toast(context, 'Nothing to export — this game has no moves.');
    return;
  }
  _toast(context, 'Exported "${analysis.title}" as PGN.');
}

Future<void> _onDeleteGame({
  required BuildContext context,
  required WidgetRef ref,
  required SavedAnalysis analysis,
  required VoidCallback onChanged,
}) async {
  final confirmed = await showLibraryDeleteAnalysisConfirmation(
    context,
    analysis: analysis,
  );
  if (!confirmed) return;
  try {
    await ref.read(libraryRepositoryProvider).deleteSavedAnalysis(analysis.id);
    onChanged();
    if (!context.mounted) return;
    _toast(context, 'Game "${analysis.title}" deleted.');
  } catch (e, st) {
    ErrorReporter.report(e, stackTrace: st, tag: 'library.delete_game');
    if (!context.mounted) return;
    _toast(context, 'Failed to delete game. Please try again.', error: true);
  }
}

final _pendingCloudFolderNames = <String>{};

Future<LibraryFolder?> _onCreateFolder({
  required BuildContext context,
  required WidgetRef ref,
  required List<LibraryFolder> folders,
  LibraryFolder? lockedParent,
  LibraryFolderCreateKind kind = LibraryFolderCreateKind.folder,
  bool allowKindSelection = false,
  String? suggestedName,
}) async {
  final writableRoots = folders
      .where(
        (f) => !f.isSubscribed && f.parentId == null && f.id != kTwicBookId,
      )
      .toList(growable: false);
  final draft = await showLibraryCreateFolderDialog(
    context,
    availableParents: writableRoots,
    lockedParent: lockedParent,
    kind: kind,
    allowKindSelection: allowKindSelection,
    suggestedName: suggestedName,
  );
  if (draft == null) return null;
  final isDatabase = draft.kind == LibraryFolderCreateKind.database;
  final noun = isDatabase ? 'Database' : 'Folder';
  final parent =
      draft.parentId == null
          ? null
          : folders.firstWhereOrNull((folder) => folder.id == draft.parentId);

  // `user_folders` carries UNIQUE(user_id, name) for the whole account, not per
  // folder. Catch the conflict here so the user gets an actionable message
  // instead of a 23505 mapped to a generic failure.
  if (libraryCloudNodeNamed(draft.name, folders) != null) {
    if (!context.mounted) return null;
    _toast(context, libraryDuplicateCloudNodeMessage(draft.name), error: true);
    return null;
  }

  // The visible stream can lag behind another create. Serialize submissions
  // with the same name and check the current server rows before inserting.
  if (!_pendingCloudFolderNames.add(draft.name)) {
    if (context.mounted) {
      _toast(
        context,
        libraryDuplicateCloudNodeMessage(draft.name),
        error: true,
      );
    }
    return null;
  }

  try {
    if (!context.mounted) return null;
    return await _createCloudFolderAfterNameCheck(
      context: context,
      ref: ref,
      draft: draft,
      parent: parent,
      noun: noun,
      isDatabase: isDatabase,
    );
  } finally {
    _pendingCloudFolderNames.remove(draft.name);
  }
}

Future<LibraryFolder?> _createCloudFolderAfterNameCheck({
  required BuildContext context,
  required WidgetRef ref,
  required LibraryFolderDraft draft,
  required LibraryFolder? parent,
  required String noun,
  required bool isDatabase,
}) async {
  try {
    final currentFolders =
        await ref.read(libraryRepositoryProvider).getFolders();
    if (libraryCloudNodeNamed(draft.name, currentFolders) != null) {
      if (context.mounted) {
        _toast(
          context,
          libraryDuplicateCloudNodeMessage(draft.name),
          error: true,
        );
      }
      return null;
    }
  } catch (e, st) {
    ErrorReporter.report(e, stackTrace: st, tag: 'library.check_folder_name');
    if (context.mounted) {
      _toast(
        context,
        'Could not check the folder name. Please try again.',
        error: true,
      );
    }
    return null;
  }

  // Folders are unlimited; only a new database asks for a slot.
  if (isDatabase) {
    if (!context.mounted) return null;
    final quota = await requestFreemiumQuota(
      context,
      FreemiumQuotaKind.ownedDatabases,
    );
    if (!context.mounted) return null;
    if (!quota.isAllowed) {
      _toast(context, freemiumQuotaBlockedMessage(quota), error: true);
      return null;
    }
  }
  try {
    final created = await ref
        .read(libraryRepositoryProvider)
        .createFolder(
          name: draft.name,
          parentId: draft.parentId,
          icon: isDatabase ? 'database' : 'folder_container',
          nodeType: isDatabase ? 'database' : 'folder',
        );
    ref.invalidate(libraryFoldersStreamProvider);
    ref.invalidate(subscribedBooksProvider);
    if (!context.mounted) return created;
    final destination = parent == null ? '' : ' in "${parent.name}"';
    _toast(context, '$noun "${draft.name}" created$destination');
    return created;
  } catch (e, st) {
    final rejection = freemiumQuotaRejection(
      e,
      fallbackKind: FreemiumQuotaKind.ownedDatabases,
    );
    if (rejection != null) {
      if (!context.mounted) return null;
      _toast(context, freemiumQuotaBlockedMessage(rejection), error: true);
      return null;
    }
    // A rejected container insert is an expected server-side guard (a legacy
    // node the server still treats as a database, or an account-wide duplicate
    // name), so it is surfaced to the user rather than reported as a crash.
    final containerRejection = libraryCreateFolderRejectionMessage(
      e,
      name: draft.name,
      parentName: parent?.name,
    );
    if (containerRejection == null) {
      ErrorReporter.report(e, stackTrace: st, tag: 'library.create_folder');
    }
    if (!context.mounted) return null;
    _toast(
      context,
      containerRejection ?? 'Failed to create $noun. Please try again.',
      error: true,
    );
  }
  return null;
}

Future<void> _showFolderOnLibraryHome({
  required BuildContext context,
  required WidgetRef ref,
  required LibraryFolder folder,
}) async {
  if (folder.id == kTwicBookId) return;
  final focus = ref.read(myDatabasesFocusProvider);
  final isHidden = focus.hiddenCloudFolderIds.contains(folder.id);
  if (!isHidden) {
    _toast(context, '"${folder.name}" is already shown on Library Home.');
    return;
  }
  try {
    await ref
        .read(myDatabasesFocusProvider.notifier)
        .showCloudFolder(folder.id);
    if (!context.mounted) return;
    _toast(context, 'Showing "${folder.name}" on Library Home.');
  } catch (error, stackTrace) {
    ErrorReporter.report(
      error,
      stackTrace: stackTrace,
      tag: 'library.show_on_home',
    );
    if (!context.mounted) return;
    _toast(
      context,
      'Could not show "${folder.name}" on Library Home.',
      error: true,
    );
  }
}

Future<void> _removeFolderFromLibraryHome({
  required BuildContext context,
  required WidgetRef ref,
  required LibraryFolder folder,
}) async {
  if (!libraryCanRemoveCloudFolderFromBoard(folder)) return;
  try {
    await ref
        .read(myDatabasesFocusProvider.notifier)
        .hideCloudFolder(folder.id);
    if (!context.mounted) return;
    _toast(
      context,
      'Removed "${folder.name}" from Library Home. Cloud data was not deleted.',
    );
  } catch (error, stackTrace) {
    ErrorReporter.report(
      error,
      stackTrace: stackTrace,
      tag: 'library.remove_from_home',
    );
    if (!context.mounted) return;
    _toast(
      context,
      'Could not remove "${folder.name}" from Library Home.',
      error: true,
    );
  }
}

Future<void> _onFolderAction({
  required BuildContext context,
  required WidgetRef ref,
  required LibraryFolder folder,
  required LibraryFolderAction action,
  required List<LibraryFolder> allFolders,
}) async {
  switch (action) {
    case LibraryFolderAction.showOnLibraryHome:
      await _showFolderOnLibraryHome(
        context: context,
        ref: ref,
        folder: folder,
      );
    case LibraryFolderAction.removeFromLibraryHome:
      await _removeFolderFromLibraryHome(
        context: context,
        ref: ref,
        folder: folder,
      );
    case LibraryFolderAction.exportPgn:
      await _onExport(
        context: context,
        ref: ref,
        folder: folder,
        allFolders: allFolders,
      );
    case LibraryFolderAction.rename:
      await _onRename(context: context, ref: ref, folder: folder);
    case LibraryFolderAction.newDatabase:
      await _onCreateFolder(
        context: context,
        ref: ref,
        folders: allFolders,
        lockedParent: folder,
        kind: LibraryFolderCreateKind.database,
      );
    case LibraryFolderAction.delete:
      await _onDelete(context: context, ref: ref, folder: folder);
    case LibraryFolderAction.publishBook:
      await showLibraryBookDialog(context, folder: folder);
    case LibraryFolderAction.share:
      await showShareDatabaseDialog(context, folder: folder);
    case LibraryFolderAction.unsubscribe:
      await _onUnsubscribe(context: context, ref: ref, folder: folder);
  }
}

Future<void> _onUnsubscribe({
  required BuildContext context,
  required WidgetRef ref,
  required LibraryFolder folder,
}) async {
  if (!folder.isSubscribed) return;
  final confirmed = await confirmRemoveSharedBook(context, folder: folder);
  if (!confirmed) return;
  try {
    await ref.read(libraryRepositoryProvider).unsubscribeFromBook(folder.id);
    ref.invalidate(subscribedBooksProvider);
    if (!context.mounted) return;
    _toast(context, '"${folder.name}" removed from your library');
  } catch (e, st) {
    ErrorReporter.report(e, stackTrace: st, tag: 'library.unsubscribe_book');
    if (!context.mounted) return;
    _toast(context, 'Could not remove it. Please try again.', error: true);
  }
}

Future<void> _onRename({
  required BuildContext context,
  required WidgetRef ref,
  required LibraryFolder folder,
}) async {
  if (folder.isPermanentLibraryFolder) {
    _toast(context, '"${folder.name}" is part of the default library.');
    return;
  }
  final next = await showLibraryRenameFolderDialog(context, folder: folder);
  if (next == null) return;
  try {
    await ref
        .read(libraryRepositoryProvider)
        .updateFolder(folder.copyWith(name: next, updatedAt: DateTime.now()));
    ref.invalidate(libraryFoldersStreamProvider);
    if (!context.mounted) return;
    _toast(context, 'Renamed to "$next"');
  } catch (e, st) {
    ErrorReporter.report(e, stackTrace: st, tag: 'library.rename_folder');
    if (!context.mounted) return;
    _toast(context, 'Failed to rename folder. Please try again.', error: true);
  }
}

Future<void> _onDelete({
  required BuildContext context,
  required WidgetRef ref,
  required LibraryFolder folder,
}) async {
  if (folder.isPermanentLibraryFolder) {
    _toast(context, '"${folder.name}" cannot be deleted.', error: true);
    return;
  }
  final confirmed = await showLibraryDeleteFolderConfirmation(
    context,
    folder: folder,
  );
  if (!confirmed) return;
  try {
    await deleteLibraryFolderWithPublications(
      supabaseUrl: DesktopEnv.maybeGet('SUPABASE_URL'),
      folder: folder,
      publisher: ref.read(libraryBookPublisherProvider),
      deleteFolder: ref.read(libraryRepositoryProvider).deleteFolder,
    );
    ref.invalidate(libraryFoldersStreamProvider);
    ref.invalidate(subscribedBooksProvider);
    if (!context.mounted) return;
    _toast(context, 'Folder "${folder.name}" deleted from Cloud');
  } catch (e, st) {
    ErrorReporter.report(e, stackTrace: st, tag: 'library.delete_folder');
    if (!context.mounted) return;
    _toast(
      context,
      e is LibraryBookPublicationException
          ? 'Folder kept. ${e.message}'
          : 'Failed to delete folder. Please try again.',
      error: true,
    );
  }
}

Future<void> _onExport({
  required BuildContext context,
  required WidgetRef ref,
  required LibraryFolder folder,
  required List<LibraryFolder> allFolders,
}) async {
  final repo = ref.read(libraryRepositoryProvider);
  final children = allFolders
      .where((f) => f.parentId == folder.id)
      .toList(growable: false);
  final progress = ValueNotifier<_ExportProgress>(
    const _ExportProgress(processed: 0, total: 0, done: false),
  );

  final dialogFuture = showDesktopDialog<void>(
    context,
    barrierDismissible: false,
    builder:
        (_) =>
            _ExportProgressDialog(progress: progress, folderName: folder.name),
  );

  late LibraryExportResult result;
  try {
    result = await exportFolderToDisk(
      repo: repo,
      folder: folder,
      childFolders: children,
      onProgress:
          (processed, total) =>
              progress.value = _ExportProgress(
                processed: processed,
                total: total,
                done: false,
              ),
    );
  } catch (e, st) {
    ErrorReporter.report(e, stackTrace: st, tag: 'library.export_folder');
    result = LibraryExportResult(cancelled: false, error: e);
  } finally {
    progress.value = progress.value.copyWith(done: true);
  }
  await dialogFuture;
  if (!context.mounted) return;

  if (result.error != null) {
    _toast(context, 'Export failed. Please try again.', error: true);
    return;
  }
  if (result.cancelled) return;
  if (!result.didWrite) {
    _toast(context, 'Nothing to export — this folder has no games.');
    return;
  }
  final fileWord = result.writtenFiles.length == 1 ? 'file' : 'files';
  _toast(
    context,
    'Exported ${result.totalGames} '
    '${result.totalGames == 1 ? 'game' : 'games'} to '
    '${result.writtenFiles.length} $fileWord.',
  );
}

void _toast(BuildContext context, String message, {bool error = false}) {
  showDesktopToast(context, message, error: error);
}

// =====================================================================
// Helpers
// =====================================================================

class _LibraryEmpty extends StatelessWidget {
  const _LibraryEmpty({
    required this.icon,
    required this.title,
    required this.message,
    this.action,
  });

  final IconData icon;
  final String title;
  final String message;

  /// What the reader can do about it (a retry, say), under the message.
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460),
        child: Padding(
          padding: const EdgeInsets.all(40),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 64,
                height: 64,
                decoration: BoxDecoration(
                  color: context.chessColors.panel,
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: context.chessColors.accent.withValues(alpha: 0.25),
                  ),
                ),
                alignment: Alignment.center,
                child: Icon(icon, size: 26, color: context.chessColors.accent),
              ),
              const SizedBox(height: 16),
              Text(
                title,
                style: TextStyle(
                  color: context.chessColors.foreground,
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 6),
              Text(
                message,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: context.chessColors.muted,
                  fontSize: 12,
                  height: 1.45,
                ),
              ),
              if (action != null) ...[const SizedBox(height: 16), action!],
            ],
          ),
        ),
      ),
    );
  }
}

/// What the reader can do in an empty folder or database, right there.
class _LibraryEmptyActions extends StatelessWidget {
  const _LibraryEmptyActions({
    required this.primaryLabel,
    required this.primaryIcon,
    required this.onPrimary,
    required this.onImport,
  });

  final String primaryLabel;
  final IconData primaryIcon;
  final VoidCallback onPrimary;
  final VoidCallback onImport;

  @override
  Widget build(BuildContext context) => Wrap(
    alignment: WrapAlignment.center,
    spacing: 8,
    runSpacing: 8,
    children: [
      DesktopToolbarPillButton(
        label: primaryLabel,
        icon: primaryIcon,
        tone: DesktopToolbarPillTone.primary,
        onPress: onPrimary,
      ),
      DesktopToolbarPillButton(
        label: 'Import files',
        icon: Icons.file_upload_outlined,
        onPress: onImport,
      ),
    ],
  );
}

/// A right-click between or below the rows. A row's own menu wins over it.
class _BlankAreaMenu extends StatelessWidget {
  const _BlankAreaMenu({required this.onOpen, required this.child});

  final ValueChanged<Offset>? onOpen;
  final Widget child;

  @override
  Widget build(BuildContext context) => GestureDetector(
    behavior: HitTestBehavior.translucent,
    onSecondaryTapUp:
        onOpen == null ? null : (details) => onOpen!(details.globalPosition),
    child: child,
  );
}

Future<List<String>?> _pickPgnsForCloud(BuildContext context) async {
  try {
    return await pickPgnPathsForCloud();
  } catch (error) {
    if (context.mounted) {
      showDesktopToast(context, localChessOpenErrorMessage(error), error: true);
    }
    return null;
  }
}

class _ExportProgress {
  const _ExportProgress({
    required this.processed,
    required this.total,
    required this.done,
  });
  final int processed;
  final int total;
  final bool done;

  double? get fraction {
    if (total <= 0) return null;
    return (processed / total).clamp(0.0, 1.0);
  }

  _ExportProgress copyWith({int? processed, int? total, bool? done}) =>
      _ExportProgress(
        processed: processed ?? this.processed,
        total: total ?? this.total,
        done: done ?? this.done,
      );
}

class _ExportProgressDialog extends StatefulWidget {
  const _ExportProgressDialog({
    required this.progress,
    required this.folderName,
  });

  final ValueNotifier<_ExportProgress> progress;
  final String folderName;

  @override
  State<_ExportProgressDialog> createState() => _ExportProgressDialogState();
}

class _ExportProgressDialogState extends State<_ExportProgressDialog> {
  @override
  void initState() {
    super.initState();
    widget.progress.addListener(_onChange);
  }

  @override
  void dispose() {
    widget.progress.removeListener(_onChange);
    super.dispose();
  }

  void _onChange() {
    if (!mounted) return;
    final p = widget.progress.value;
    if (p.done) {
      Navigator.of(context, rootNavigator: true).maybePop();
    } else {
      setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.progress.value;
    final text =
        p.total > 0
            ? 'Exporting ${p.processed} / ${p.total} games…'
            : 'Preparing export…';
    return FTheme(
      data: context.chessColors.forui,
      child: Center(
        child: Container(
          width: 360,
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
          decoration: BoxDecoration(
            color: context.chessColors.panel,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: context.chessColors.divider),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Exporting "${widget.folderName}"',
                style: TextStyle(
                  color: context.chessColors.foreground,
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 12),
              ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: DesktopLinearProgress(
                  value: p.fraction,
                  minHeight: 6,
                  color: context.chessColors.accent,
                  backgroundColor: context.chessColors.foreground.withValues(
                    alpha: 0.06,
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                text,
                style: TextStyle(
                  color: context.chessColors.muted,
                  fontSize: 12,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// =====================================================================
// TWIC content view — shares chrome with personal folders
// =====================================================================

/// Right-pane content view for the TWIC system database. Reuses the same
/// [_FolderHeader] and view-mode toggle as personal folders so the layout
/// stays consistent; the differences are: (1) data comes from the gamebase
/// search providers instead of saved analyses, (2) toolbar surfaces a
/// Filter button instead of Export, (3) when the user types a query or
/// applies filters, an event-aggregate chip strip appears so they can
/// drill into a single tournament.
class _TwicContentView extends HookConsumerWidget {
  const _TwicContentView({
    required this.onNewFolder,
    required this.onOpenLocalFiles,
    required this.onOpenEditor,
    required this.onOpenExplorer,
  });

  final VoidCallback onNewFolder;
  final VoidCallback onOpenLocalFiles;
  final VoidCallback onOpenEditor;
  final VoidCallback onOpenExplorer;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final searchController = useTextEditingController();
    final scrollController = useDesktopScrollController();
    final chipScrollController = useDesktopScrollController();
    final viewMode = useState(_GamesViewMode.list);
    final debounce = useRef<Timer?>(null);

    final paginationState = ref.watch(gamebaseDatabaseGamesPaginatedProvider);
    final eventState = ref.watch(twicEventAggregatesPaginatedProvider);
    final selectedEvent = ref.watch(twicSelectedEventProvider);
    final filterCount = ref.watch(activeGamebaseFilterCountProvider);
    final hasUserInput = ref.watch(hasUserInputProvider);
    final searchQuery = ref.watch(librarySearchQueryProvider).trim();
    final rootTotalAsync = ref.watch(twicDatabaseTotalGamesProvider);

    // Pagination on bottom of the games list.
    useEffect(() {
      void onScroll() {
        final pos = scrollController.position;
        if (pos.pixels >= pos.maxScrollExtent - 240) {
          final s = ref.read(gamebaseDatabaseGamesPaginatedProvider);
          if (!s.isLoading && s.hasMore) {
            ref
                .read(gamebaseDatabaseGamesPaginatedProvider.notifier)
                .loadNextPage();
          }
        }
      }

      scrollController.addListener(onScroll);
      return () => scrollController.removeListener(onScroll);
    }, [scrollController]);

    // Pagination on right edge of chip strip.
    useEffect(() {
      void onChipScroll() {
        if (!chipScrollController.hasClients) return;
        final pos = chipScrollController.position;
        if (pos.pixels >= pos.maxScrollExtent - 200) {
          final s = ref.read(twicEventAggregatesPaginatedProvider);
          if (!s.isLoading && s.hasMore) {
            ref
                .read(twicEventAggregatesPaginatedProvider.notifier)
                .loadNextPage();
          }
        }
      }

      chipScrollController.addListener(onChipScroll);
      return () => chipScrollController.removeListener(onChipScroll);
    }, [chipScrollController]);

    useEffect(() {
      return () => debounce.value?.cancel();
    }, const []);

    void onSearchChanged(String value) {
      debounce.value?.cancel();
      debounce.value = Timer(const Duration(milliseconds: 280), () {
        ref.read(twicSelectedEventProvider.notifier).state = null;
        ref.read(librarySearchQueryProvider.notifier).state = value.trim();
      });
    }

    Future<void> openFilters() async {
      final next = await showTwicFilterDialog(
        context: context,
        currentFilter: ref.read(gamebaseFilterProvider),
      );
      if (next != null) {
        ref.read(twicSelectedEventProvider.notifier).state = null;
        ref.read(gamebaseFilterProvider.notifier).state = next;
      }
    }

    final isDefaultView =
        searchQuery.isEmpty &&
        filterCount == 0 &&
        (selectedEvent == null || selectedEvent.trim().isEmpty);
    final int? totalCount;
    final bool isEstimate;
    if (isDefaultView) {
      final exactTotal = rootTotalAsync.valueOrNull;
      totalCount = (exactTotal != null && exactTotal > 0) ? exactTotal : null;
      isEstimate = false;
    } else {
      totalCount =
          paginationState.totalCount > 0 ? paginationState.totalCount : null;
      isEstimate = paginationState.totalCountIsEstimate;
    }

    final selectedAggregate =
        selectedEvent == null
            ? null
            : eventState.events.firstWhereOrNull(
              (a) => a.event == selectedEvent,
            );

    final isInitialLoading =
        paginationState.isLoading && paginationState.games.isEmpty;
    final subtitle =
        totalCount == null
            ? (isInitialLoading
                ? 'Loading games…'
                : 'Searchable ChessEver archive')
            : '${isEstimate ? '~' : ''}${formatCompactCount(totalCount)} games';

    return Container(
      color: context.chessColors.background,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _FolderHeader(
            folder: kTwicFolder,
            count: totalCount,
            isLoading: isInitialLoading,
            isDatabase: true,
            canCreateSubfolder: false,
            hasGames: paginationState.games.isNotEmpty,
            onAction: null,
            onNewFolder: onNewFolder,
            onOpenLocalFiles: onOpenLocalFiles,
            onOpenEditor: onOpenEditor,
            onOpenExplorer: onOpenExplorer,
            showOverflow: false,
            iconOverride: Icons.public_rounded,
            subtitleOverride: subtitle,
            badge: const _SystemDatabaseBadge(),
          ),
          _TwicContentToolbar(
            controller: searchController,
            viewMode: viewMode.value,
            onViewModeChanged: (m) => viewMode.value = m,
            filterCount: filterCount,
            onSearchChanged: onSearchChanged,
            onSearchClear: () {
              debounce.value?.cancel();
              ref.read(twicSelectedEventProvider.notifier).state = null;
              ref.read(librarySearchQueryProvider.notifier).state = '';
            },
            onOpenFilters: openFilters,
            onClearFilters:
                filterCount == 0
                    ? null
                    : () {
                      ref.read(twicSelectedEventProvider.notifier).state = null;
                      ref.read(gamebaseFilterProvider.notifier).state =
                          GamebaseFilter();
                    },
          ),
          if (hasUserInput && eventState.events.isNotEmpty) ...[
            const FDivider(),
            _TwicEventChips(
              controller: chipScrollController,
              events: eventState.events,
              selectedEvent: selectedEvent,
              isLoadingMore:
                  eventState.isLoading && eventState.events.isNotEmpty,
              onSelect: (event) {
                final current = ref.read(twicSelectedEventProvider);
                ref.read(twicSelectedEventProvider.notifier).state =
                    (event == null || current == event) ? null : event;
              },
            ),
          ] else if (hasUserInput && eventState.isLoading) ...[
            const FDivider(),
            const _TwicChipsSkeleton(),
          ],
          if (selectedAggregate != null) ...[
            const FDivider(),
            _TwicSelectedEventBar(
              aggregate: selectedAggregate,
              onClear:
                  () =>
                      ref.read(twicSelectedEventProvider.notifier).state = null,
            ),
          ],
          const FDivider(),
          Expanded(
            child: _TwicGamesBody(
              state: paginationState,
              viewMode: viewMode.value,
              scrollController: scrollController,
              isInitialLoading: isInitialLoading,
              onTapGame: (game) => _openTwicGame(ref, game),
              onContextMenuGame:
                  (game, position) => unawaited(
                    _showTwicGameContextMenu(
                      context: context,
                      ref: ref,
                      position: position,
                      game: game,
                    ),
                  ),
            ),
          ),
        ],
      ),
    );
  }

  void _openTwicGame(
    WidgetRef ref,
    GamesTourModel game, {
    bool focus = true,
    bool reuseExisting = false,
    bool replaceActive = false,
  }) {
    openBoardGameTab(
      ref,
      _buildTwicBoardArgs(ref, game),
      focus: focus,
      reuseExisting: reuseExisting,
      replaceActive: replaceActive,
    );
  }
}

/// Cloud databases and shared books: their own order and the latest changes
/// first are free; any other sort is Premium even on owned data. A denied sort
/// leaves the list as it is and replays once after a verified purchase.
void _gateCloudSort(
  BuildContext context,
  _SortConfig next,
  VoidCallback apply,
) {
  if ((next.key == _SortKey.number && next.dir == _SortDir.asc) ||
      (next.key == _SortKey.saved && next.dir == _SortDir.desc)) {
    apply();
    return;
  }
  if (admitDesktopAction(
    ProviderScope.containerOf(context, listen: false),
    const DesktopAccessContext(
      feature: DesktopFeature.ownedDocument,
      action: DesktopAction.sort,
      origin: DesktopDiscoveryOrigin.ownedDocument,
      ownedDocument: true,
      sortKeyCount: 1,
    ),
    surface: 'cloud_database_sort',
    resume: DesktopAccessResume(
      run: apply,
      stillMatches: () => context.mounted,
    ),
  )) {
    apply();
  }
}

/// TWIC / system database provenance. The list and a static preview are free;
/// every content action (open, preview navigation, PGN fetch, copy, save,
/// share) is Premium.
const DesktopAccessContext _twicAccessContext = DesktopAccessContext(
  feature: DesktopFeature.twic,
  action: DesktopAction.openContent,
  origin: DesktopDiscoveryOrigin.twic,
);

BoardTabGameArgs _buildTwicBoardArgs(
  WidgetRef ref,
  GamesTourModel game, {
  String? initialFen,
  List<GamesTourModel>? listGames,
}) {
  // An advanced search's list is not the shared archive pager, so the
  // board gets its rows and no continuation from that pager.
  final summaries = _twicBoardContextGames(
    game,
    listGames ?? ref.read(gamebaseDatabaseGamesPaginatedProvider).games,
  ).map(TournamentGameSummary.fromGamesTourModel).toList(growable: false);
  return BoardTabGameArgs(
    accessContext: _twicAccessContext,
    gameId: game.gameId,
    pgn: game.pgn ?? '',
    label: '${game.whitePlayer.name} vs ${game.blackPlayer.name}',
    whiteName: game.whitePlayer.name,
    blackName: game.blackPlayer.name,
    whiteFederation: game.whitePlayer.federation,
    blackFederation: game.blackPlayer.federation,
    whiteTitle: game.whitePlayer.title,
    blackTitle: game.blackPlayer.title,
    whiteRating: game.whitePlayer.rating,
    blackRating: game.blackPlayer.rating,
    whiteFideId: game.whitePlayer.fideId,
    blackFideId: game.blackPlayer.fideId,
    fenSeed: game.fen,
    initialFen: initialFen,
    sourceGame: game,
    databaseTitle: 'ChessEver',
    databaseGames: summaries,
    databaseGamesContinuation:
        listGames == null
            ? const BoardTabGamesContinuation.twicDatabase()
            : null,
    gameListSelectedId: game.gameId,
  );
}

const int _kTwicBoardContextRadius = 30;

List<GamesTourModel> _twicBoardContextGames(
  GamesTourModel selected,
  List<GamesTourModel> games,
) {
  if (games.isEmpty) return <GamesTourModel>[selected];

  final selectedIndex = games.indexWhere(
    (game) => game.gameId == selected.gameId,
  );
  if (selectedIndex < 0) return <GamesTourModel>[selected];

  final start =
      selectedIndex - _kTwicBoardContextRadius < 0
          ? 0
          : selectedIndex - _kTwicBoardContextRadius;
  final end =
      selectedIndex + _kTwicBoardContextRadius + 1 > games.length
          ? games.length
          : selectedIndex + _kTwicBoardContextRadius + 1;
  return games.sublist(start, end);
}

enum _TwicGameContextAction {
  open,
  openNewTab,
  openNewWindow,
  openBackground,
  saveToLibrary,
  share,
  copyShareLink,
  whiteProfile,
  blackProfile,
  copyGameId,
}

Future<void> _showTwicGameContextMenu({
  required BuildContext context,
  required WidgetRef ref,
  required Offset position,
  required GamesTourModel game,
  List<GamesTourModel>? listGames,
}) async {
  final canSaveToLibrary = canSaveDesktopGameToLibrary(game);
  final picked = await showDesktopContextMenu<_TwicGameContextAction>(
    context: context,
    position: position,
    width: 248,
    entries: [
      const DesktopContextMenuItem(
        value: _TwicGameContextAction.open,
        icon: Icons.open_in_new_rounded,
        label: 'Open game',
      ),
      const DesktopContextMenuItem(
        value: _TwicGameContextAction.openNewTab,
        icon: Icons.add_to_photos_outlined,
        label: 'Open in new tab',
      ),
      const DesktopContextMenuItem(
        value: _TwicGameContextAction.openNewWindow,
        icon: Icons.open_in_new_rounded,
        label: 'Open in new window',
      ),
      const DesktopContextMenuItem(
        value: _TwicGameContextAction.openBackground,
        icon: Icons.tab_unselected_rounded,
        label: 'Open in background',
      ),
      if (canSaveToLibrary) ...[
        const DesktopContextMenuDivider(),
        const DesktopContextMenuItem(
          value: _TwicGameContextAction.saveToLibrary,
          icon: Icons.library_add_outlined,
          label: 'Save to library',
        ),
      ],
      const DesktopContextMenuDivider(),
      const DesktopContextMenuItem(
        value: _TwicGameContextAction.share,
        icon: Icons.share_rounded,
        label: 'Share Game',
      ),
      const DesktopContextMenuItem(
        value: _TwicGameContextAction.copyShareLink,
        icon: Icons.copy_rounded,
        label: 'Copy share link',
      ),
      const DesktopContextMenuDivider(),
      const DesktopContextMenuItem(
        value: _TwicGameContextAction.whiteProfile,
        icon: Icons.person_outline_rounded,
        label: 'Open White profile',
      ),
      const DesktopContextMenuItem(
        value: _TwicGameContextAction.blackProfile,
        icon: Icons.person_2_outlined,
        label: 'Open Black profile',
      ),
      const DesktopContextMenuDivider(),
      const DesktopContextMenuItem(
        value: _TwicGameContextAction.copyGameId,
        icon: Icons.tag_rounded,
        label: 'Copy game ID',
      ),
    ],
  );
  if (picked == null || !context.mounted) return;

  await _performTwicGameAction(
    context: context,
    ref: ref,
    game: game,
    picked: picked,
    listGames: listGames,
  );
}

Future<void> _performTwicGameAction({
  required BuildContext context,
  required WidgetRef ref,
  required GamesTourModel game,
  required _TwicGameContextAction picked,
  List<GamesTourModel>? listGames,
}) async {
  // Opens admit through the board. Save, share and the share link are content
  // actions on TWIC provenance; the saved-game quota is the save flow's.
  final contentAction = switch (picked) {
    _TwicGameContextAction.saveToLibrary => DesktopAction.save,
    _TwicGameContextAction.share ||
    _TwicGameContextAction.copyShareLink => DesktopAction.share,
    _ => null,
  };
  if (contentAction != null &&
      !admitDesktopAction(
        ProviderScope.containerOf(context, listen: false),
        _twicAccessContext.copyWith(
          action: contentAction,
          quota: DesktopQuota.none,
          additions: 0,
        ),
        surface: 'twic_context_menu',
      )) {
    return;
  }

  switch (picked) {
    case _TwicGameContextAction.open:
      openBoardGameTab(
        ref,
        _buildTwicBoardArgs(ref, game, listGames: listGames),
        focus: true,
        reuseExisting: true,
        replaceActive: true,
      );
    case _TwicGameContextAction.openNewTab:
      openBoardGameTab(
        ref,
        _buildTwicBoardArgs(ref, game, listGames: listGames),
        focus: true,
        reuseExisting: false,
        replaceActive: false,
      );
    case _TwicGameContextAction.openNewWindow:
      await openBoardGameWindow(
        ref,
        _buildTwicBoardArgs(ref, game, listGames: listGames),
      );
    case _TwicGameContextAction.openBackground:
      openBoardGameTab(
        ref,
        _buildTwicBoardArgs(ref, game, listGames: listGames),
        focus: false,
        reuseExisting: false,
        replaceActive: false,
      );
    case _TwicGameContextAction.saveToLibrary:
      await saveDesktopGameToLibrary(
        context: context,
        ref: ref,
        game: game,
        sourceLabel: 'ChessEver',
      );
    case _TwicGameContextAction.share:
      await showDesktopGameShareDialog(context: context, ref: ref, game: game);
    case _TwicGameContextAction.copyShareLink:
      await copyResolvedDesktopGameShareUrl(context, ref: ref, game: game);
    case _TwicGameContextAction.whiteProfile:
      _openTwicPlayerProfile(ref, game.whitePlayer);
    case _TwicGameContextAction.blackProfile:
      _openTwicPlayerProfile(ref, game.blackPlayer);
    case _TwicGameContextAction.copyGameId:
      await Clipboard.setData(ClipboardData(text: game.gameId));
  }
}

void _openTwicPlayerProfile(WidgetRef ref, PlayerCard player) {
  final name = player.name.trim();
  if (name.isEmpty) return;
  openPlayerProfile(
    ref,
    PlayerProfileArgs(
      playerName: name,
      fideId: player.fideId,
      title: player.title.trim().isEmpty ? null : player.title.trim(),
      federation:
          player.federation.trim().isNotEmpty
              ? player.federation.trim()
              : (player.countryCode.trim().isEmpty
                  ? null
                  : player.countryCode.trim()),
      rating: player.rating > 0 ? player.rating : null,
      gamebasePlayerId: player.gamebasePlayerId,
    ),
  );
}

class _SystemDatabaseBadge extends StatelessWidget {
  const _SystemDatabaseBadge();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: context.chessColors.accent.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
          color: context.chessColors.accent.withValues(alpha: 0.40),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.lock_outline_rounded,
            size: 9,
            color: context.chessColors.accent,
          ),
          SizedBox(width: 4),
          Text(
            'System',
            style: TextStyle(
              color: context.chessColors.accent,
              fontSize: 9.5,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.25,
              height: 1,
            ),
          ),
        ],
      ),
    );
  }
}

/// Mirror of [_ContentToolbar] for TWIC: search field + view mode toggle on
/// the left/center, Filters button (with active-count badge) on the right
/// in place of Export. Visually identical chrome — same paddings, same
/// `_ViewModeToggle`, same `DesktopSearchField` so users see one library.
class _TwicContentToolbar extends StatelessWidget {
  const _TwicContentToolbar({
    required this.controller,
    required this.viewMode,
    required this.onViewModeChanged,
    required this.filterCount,
    required this.onSearchChanged,
    required this.onSearchClear,
    required this.onOpenFilters,
    required this.onClearFilters,
  });

  final TextEditingController controller;
  final _GamesViewMode viewMode;
  final ValueChanged<_GamesViewMode> onViewModeChanged;
  final int filterCount;
  final ValueChanged<String> onSearchChanged;
  final VoidCallback onSearchClear;
  final VoidCallback onOpenFilters;
  final VoidCallback? onClearFilters;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: context.chessColors.background,
        border: Border(
          bottom: BorderSide(
            color: context.chessColors.divider.withValues(alpha: 0.75),
          ),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 8, 12, 8),
        child: Row(
          children: [
            Expanded(
              child: DesktopSearchField(
                controller: controller,
                hintText: 'Search players, events, openings…',
                onChanged: onSearchChanged,
                onClear: onSearchClear,
              ),
            ),
            const SizedBox(width: 8),
            _ViewModeToggle(value: viewMode, onChanged: onViewModeChanged),
            const SizedBox(width: 8),
            DesktopTooltip(
              message:
                  filterCount == 0
                      ? 'Filter games'
                      : '$filterCount filter${filterCount == 1 ? '' : 's'} active',
              child: FButton(
                style:
                    filterCount == 0
                        ? FButtonStyle.outline()
                        : FButtonStyle.primary(),
                onPress: onOpenFilters,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.tune_rounded, size: 12),
                    const SizedBox(width: 5),
                    const Text('Filters', style: TextStyle(fontSize: 12)),
                    if (filterCount > 0) ...[
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 1,
                        ),
                        decoration: BoxDecoration(
                          color: kBlackColor.withValues(alpha: 0.25),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          '$filterCount',
                          style: const TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w800,
                            fontFeatures: [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            if (onClearFilters != null) ...[
              const SizedBox(width: 6),
              DesktopTooltip(
                message: 'Clear filters',
                child: FButton(
                  style: FButtonStyle.ghost(),
                  onPress: onClearFilters,
                  child: const Icon(Icons.close_rounded, size: 13),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _TwicEventChips extends StatelessWidget {
  const _TwicEventChips({
    required this.controller,
    required this.events,
    required this.selectedEvent,
    required this.isLoadingMore,
    required this.onSelect,
  });

  final ScrollController controller;
  final List<TwicEventAggregate> events;
  final String? selectedEvent;
  final bool isLoadingMore;
  final ValueChanged<String?> onSelect;

  @override
  Widget build(BuildContext context) {
    final itemCount = events.length + 1 + (isLoadingMore ? 1 : 0);
    return SizedBox(
      height: 52,
      child: ListView.separated(
        controller: controller,
        scrollDirection: Axis.horizontal,
        physics: const DesktopScrollPhysics(),
        padding: PageGrid.sides(context, top: 10, bottom: 10, phone: 20),
        itemCount: itemCount,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (context, index) {
          if (index == 0) {
            return _TwicChip(
              label: 'All events',
              isSelected: selectedEvent == null,
              onTap: () => onSelect(null),
            );
          }
          if (index > events.length) {
            return SizedBox(
              width: 28,
              child: Center(
                child: SizedBox(
                  width: 14,
                  height: 14,
                  child: DesktopSpinner(
                    strokeWidth: 1.5,
                    valueColor: AlwaysStoppedAnimation(
                      context.chessColors.accent,
                    ),
                  ),
                ),
              ),
            );
          }
          final aggregate = events[index - 1];
          return _TwicChip(
            label: aggregate.displayEvent,
            count: aggregate.gameCount,
            isSelected: selectedEvent == aggregate.event,
            onTap: () => onSelect(aggregate.event),
          );
        },
      ),
    );
  }
}

class _TwicChipsSkeleton extends StatelessWidget {
  const _TwicChipsSkeleton();

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 52,
      child: DesktopScrollHost(
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          physics: const NeverScrollableScrollPhysics(),
          padding: PageGrid.sides(context, top: 10, bottom: 10, phone: 20),
          itemCount: 6,
          separatorBuilder: (_, _) => const SizedBox(width: 8),
          itemBuilder:
              (_, i) => Container(
                width: i == 0 ? 80 : 140 + (i * 14),
                decoration: BoxDecoration(
                  color: context.chessColors.hover,
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
        ),
      ),
    );
  }
}

class _TwicChip extends StatefulWidget {
  const _TwicChip({
    required this.label,
    this.count,
    required this.isSelected,
    required this.onTap,
  });
  final String label;
  final int? count;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  State<_TwicChip> createState() => _TwicChipState();
}

class _TwicChipState extends State<_TwicChip>
    with DeferredPointerStateMixin<_TwicChip> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final fg =
        widget.isSelected
            ? context.chessColors.accent
            : (_hovered
                ? context.chessColors.foreground
                : context.chessColors.secondary);
    final bg =
        widget.isSelected
            ? context.chessColors.accent.withValues(alpha: 0.14)
            : (_hovered
                ? context.chessColors.hover
                : context.chessColors.panel);
    final border =
        widget.isSelected
            ? context.chessColors.accent.withValues(alpha: 0.6)
            : context.chessColors.divider;
    return ClickCursor(
      child: MouseRegion(
        onEnter: (_) => setStateAfterPointerEvent(() => _hovered = true),
        onExit: (_) => setStateAfterPointerEvent(() => _hovered = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          child: AnimatedContainer(
            duration: _kLibraryHoverColorDuration,
            curve: _kLibraryHoverColorCurve,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            decoration: BoxDecoration(
              color: bg,
              borderRadius: BorderRadius.circular(999),
              border: Border.all(color: border),
            ),
            child: _EasedColor(
              color: fg,
              builder:
                  (context, fg, _) => Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 220),
                        child: Text(
                          widget.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: fg,
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      if (widget.count != null && widget.count! > 0) ...[
                        const SizedBox(width: 6),
                        Text(
                          formatCompactCount(widget.count!),
                          style: TextStyle(
                            color: fg.withValues(alpha: 0.65),
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ],
                  ),
            ),
          ),
        ),
      ),
    );
  }
}

class _TwicSelectedEventBar extends StatelessWidget {
  const _TwicSelectedEventBar({required this.aggregate, required this.onClear});

  final TwicEventAggregate aggregate;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final dateStr = eventDatesLabel(aggregate.startDate, aggregate.endDate);
    final infoParts = <Widget>[];
    if (aggregate.site != null && aggregate.site!.trim().isNotEmpty) {
      infoParts.add(
        _TwicInfoChip(
          icon: Icons.location_on_rounded,
          label: aggregate.site!.trim(),
        ),
      );
    }
    if (dateStr.isNotEmpty) {
      infoParts.add(_TwicInfoChip(icon: Icons.event_outlined, label: dateStr));
    }
    if (aggregate.avgElo != null) {
      infoParts.add(
        _TwicInfoChip(
          icon: Icons.equalizer_rounded,
          label: 'Avg ${aggregate.avgElo}',
        ),
      );
    }
    if (aggregate.maxElo != null) {
      infoParts.add(
        _TwicInfoChip(
          icon: Icons.star_rounded,
          label: 'Top ${aggregate.maxElo}',
        ),
      );
    }
    if (aggregate.gameCount > 0) {
      infoParts.add(
        _TwicInfoChip(
          icon: Icons.style_outlined,
          label: '${formatCompactCount(aggregate.gameCount)} games',
        ),
      );
    }

    return Container(
      padding: PageGrid.sides(context, top: 12, bottom: 12, phone: 20),
      decoration: BoxDecoration(
        color: context.chessColors.panel,
        border: Border(
          left: BorderSide(color: context.chessColors.accent, width: 2.5),
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  aggregate.displayEvent,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: context.chessColors.foreground,
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.1,
                  ),
                ),
                if (infoParts.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Wrap(spacing: 6, runSpacing: 4, children: infoParts),
                ],
              ],
            ),
          ),
          const SizedBox(width: 12),
          DesktopTooltip(
            message: 'Clear event filter',
            child: FButton(
              style: FButtonStyle.ghost(),
              onPress: onClear,
              child: const Icon(Icons.close_rounded, size: 13),
            ),
          ),
        ],
      ),
    );
  }
}

class _TwicInfoChip extends StatelessWidget {
  const _TwicInfoChip({required this.icon, required this.label});
  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: context.chessColors.hover,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: context.chessColors.divider),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 11, color: context.chessColors.muted),
          const SizedBox(width: 5),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 220),
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: context.chessColors.secondary,
                fontSize: 11,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// TWIC equivalent of [_GamesBody]. Switches between table / compact /
/// list / grid the same way personal folders do, but renders
/// [GamesTourModel] rows instead of [SavedAnalysis] (TWIC games come from
/// the gamebase API, not the user's library).
class _TwicGamesBody extends StatelessWidget {
  const _TwicGamesBody({
    required this.state,
    required this.viewMode,
    required this.scrollController,
    required this.isInitialLoading,
    required this.onTapGame,
    required this.onContextMenuGame,
  });

  final DatabaseGamesPaginationState state;
  final _GamesViewMode viewMode;
  final ScrollController scrollController;
  final bool isInitialLoading;
  final ValueChanged<GamesTourModel> onTapGame;
  final void Function(GamesTourModel game, Offset position) onContextMenuGame;

  @override
  Widget build(BuildContext context) {
    if (isInitialLoading) {
      return Center(
        child: SizedBox(
          width: 18,
          height: 18,
          child: DesktopSpinner(
            strokeWidth: 2,
            valueColor: AlwaysStoppedAnimation(context.chessColors.accent),
          ),
        ),
      );
    }
    if (state.error != null && state.games.isEmpty) {
      return const _LibraryEmpty(
        icon: Icons.cloud_off_outlined,
        title: 'Could not load games',
        message: 'Something went wrong loading games. Please try again.',
      );
    }
    if (state.games.isEmpty) {
      return const _LibraryEmpty(
        icon: Icons.search_off_rounded,
        title: 'No games match',
        message:
            'Try a different player, event, or opening — or clear filters.',
      );
    }

    switch (viewMode) {
      case _GamesViewMode.table:
        return _TwicGamesTable(
          state: state,
          scrollController: scrollController,
          selectedGameId: null,
          onTapGame: onTapGame,
          onContextMenuGame: onContextMenuGame,
        );
      case _GamesViewMode.grid:
        return _TwicGamesGrid(
          state: state,
          scrollController: scrollController,
          onTapGame: onTapGame,
          onContextMenuGame: onContextMenuGame,
        );
      case _GamesViewMode.compact:
        return _TwicGamesCards(
          state: state,
          scrollController: scrollController,
          layout: DesktopCardLayout.compact,
          onTapGame: onTapGame,
          onContextMenuGame: onContextMenuGame,
        );
      case _GamesViewMode.list:
        return _TwicGamesCards(
          state: state,
          scrollController: scrollController,
          layout: DesktopCardLayout.list,
          onTapGame: onTapGame,
          onContextMenuGame: onContextMenuGame,
        );
    }
  }
}

class _TwicGamesCards extends StatelessWidget {
  const _TwicGamesCards({
    required this.state,
    required this.scrollController,
    required this.layout,
    required this.onTapGame,
    required this.onContextMenuGame,
  });

  final DatabaseGamesPaginationState state;
  final ScrollController scrollController;
  final DesktopCardLayout layout;
  final ValueChanged<GamesTourModel> onTapGame;
  final void Function(GamesTourModel game, Offset position) onContextMenuGame;

  @override
  Widget build(BuildContext context) {
    final itemCount = state.games.length + (state.hasMore ? 1 : 0);
    return DesktopGameCardsFlow(
      layout: layout,
      padding: PageGrid.sides(context, top: 4, bottom: 20, phone: 20),
      scrollController: scrollController,
      itemCount: itemCount,
      itemBuilder: (context, i) {
        if (i >= state.games.length) {
          return const _TwicLoadingMoreRow();
        }
        final game = state.games[i];
        return DesktopGameCard(
          data: GameCardData.fromGamesTourModel(game),
          onTap: () => onTapGame(game),
          onContextMenu: (position) => onContextMenuGame(game, position),
          layout: layout,
          allowStockfishFallback: false,
        );
      },
    );
  }
}

class _TwicGamesGrid extends StatelessWidget {
  const _TwicGamesGrid({
    required this.state,
    required this.scrollController,
    required this.onTapGame,
    required this.onContextMenuGame,
  });

  final DatabaseGamesPaginationState state;
  final ScrollController scrollController;
  final ValueChanged<GamesTourModel> onTapGame;
  final void Function(GamesTourModel game, Offset position) onContextMenuGame;

  @override
  Widget build(BuildContext context) {
    final itemCount = state.games.length + (state.hasMore ? 1 : 0);
    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = DesktopGameCardsFlow.columnCountForWidth(
          DesktopCardLayout.grid,
          constraints.maxWidth - 40,
        );
        return GridView.builder(
          controller: scrollController,
          physics: const DesktopScrollPhysics(),
          padding: PageGrid.sides(context, top: 4, bottom: 20, phone: 20),
          itemCount: itemCount,
          gridDelegate: DesktopBoardCardGridDelegate(crossAxisCount: columns),
          itemBuilder: (context, i) {
            if (i >= state.games.length) {
              return const _TwicLoadingMoreRow();
            }
            final game = state.games[i];
            return DesktopGameCard(
              data: GameCardData.fromGamesTourModel(game),
              onTap: () => onTapGame(game),
              onContextMenu: (position) => onContextMenuGame(game, position),
              layout: DesktopCardLayout.grid,
              allowStockfishFallback: false,
            );
          },
        );
      },
    );
  }
}

/// TWIC table view — same column shape as [_GamesTable], same
/// [_PlayerCell]/[_ResultPill] components, but the "Saved" column becomes
/// "Date" (gamebase rows have a game date, not a saved-at timestamp) and
/// header cells aren't sort-clickable: gamebase sort is server-side and
/// not exposed by the paginated provider, so client-side reordering of a
/// single page would be misleading.
class _TwicGamesTable extends StatelessWidget {
  const _TwicGamesTable({
    required this.state,
    required this.scrollController,
    required this.selectedGameId,
    this.selectedGameIds,
    required this.onTapGame,
    required this.onContextMenuGame,
    this.onOpenGame,
    this.onRangeSelect,
    this.endRow,
  });

  final DatabaseGamesPaginationState state;
  final ScrollController scrollController;
  final String? selectedGameId;
  final Set<String>? selectedGameIds;
  final ValueChanged<GamesTourModel> onTapGame;
  final ValueChanged<GamesTourModel>? onOpenGame;
  final ValueChanged<int>? onRangeSelect;
  final void Function(GamesTourModel game, Offset position) onContextMenuGame;

  /// Replaces the loading row at the end of the list (a Retry or a "Search
  /// older games" button); shown even when [state] has no more pages.
  final Widget? endRow;

  @override
  Widget build(BuildContext context) {
    final itemCount =
        state.games.length + (state.hasMore || endRow != null ? 1 : 0);
    return LayoutBuilder(
      // A phone-width table needs its gutter for the player names.
      builder:
          (context, outer) => Padding(
            padding:
                outer.maxWidth < 400
                    ? const EdgeInsets.fromLTRB(6, 4, 6, 8)
                    : PageGrid.sides(context, top: 4, bottom: 20, phone: 20),
            child: Container(
              decoration: BoxDecoration(
                color: context.chessColors.panel,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: context.chessColors.divider),
              ),
              clipBehavior: Clip.antiAlias,
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final showDetails =
                      constraints.maxWidth >= _kPreviewDetailColumnsMinWidth;
                  final showDate =
                      constraints.maxWidth >= _kPreviewDateColumnMinWidth;
                  final playerWidth =
                      showDetails
                          ? _previewPlayerColumnWidth(constraints.maxWidth)
                          : null;
                  return Column(
                    children: [
                      _TwicTableHeader(
                        showDetails: showDetails,
                        showDate: showDate,
                        playerWidth: playerWidth,
                      ),
                      Divider(height: 1, color: context.chessColors.divider),
                      Expanded(
                        child: ListView.builder(
                          controller: scrollController,
                          physics: const DesktopScrollPhysics(),
                          padding: EdgeInsets.zero,
                          itemCount: itemCount,
                          // Every row has a known height, so a scrollbar drag
                          // or End jumps without laying out each row between.
                          itemExtentBuilder:
                              (i, _) =>
                                  i >= itemCount
                                      ? null
                                      : i >= state.games.length
                                      ? _kDatabaseWorkspaceTwicRowExtent + 16
                                      : _kDatabaseWorkspaceTwicRowExtent,
                          itemBuilder: (context, i) {
                            if (i >= state.games.length) {
                              return SizedBox(
                                height: _kDatabaseWorkspaceTwicRowExtent + 16,
                                child: endRow ?? const _TwicLoadingMoreRow(),
                              );
                            }
                            final game = state.games[i];
                            return SizedBox(
                              height: _kDatabaseWorkspaceTwicRowExtent,
                              child: _TwicTableRow(
                                game: game,
                                showDetails: showDetails,
                                showDate: showDate,
                                playerWidth: playerWidth,
                                selected:
                                    (selectedGameIds?.contains(game.gameId) ??
                                        false) ||
                                    game.gameId == selectedGameId,
                                onRangeSelect:
                                    onRangeSelect == null
                                        ? null
                                        : () => onRangeSelect!(i),
                                onTap: () => onTapGame(game),
                                onDoubleTap:
                                    () => (onOpenGame ?? onTapGame)(game),
                                onContextMenu:
                                    (position) =>
                                        onContextMenuGame(game, position),
                              ),
                            );
                          },
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
    );
  }
}

const int _kPreviewColWhite = 6;
const int _kPreviewColBlack = 6;
const int _kPreviewColEvent = 3;

/// The widest a player column gets beside the Event column: room for a long
/// name, its title and rating. Event takes the width left over.
const double _kPreviewColPlayerMax = 320.0;
const double _kPreviewColPlayerShare = 0.4;
const double _kPreviewColResult = 48.0;
const double _kPreviewColEco = 52.0;
const double _kPreviewColDate = 82.0;
const double _kPreviewColGap = 8.0;

/// Black's rating ends where the event name starts; the wider gap keeps them
/// apart.
const double _kPreviewColEventGap = 20.0;

/// Below this width the Event and ECO columns step aside so both player
/// cells keep room for a name and rating instead of drawing over the result.
const double _kPreviewDetailColumnsMinWidth = 620.0;

/// Below this the Date column steps aside as well (a phone-width window),
/// leaving White, Result and Black.
const double _kPreviewDateColumnMinWidth = 360.0;
const EdgeInsets _kPreviewTableCellPadding = EdgeInsets.fromLTRB(
  10,
  10,
  10,
  10,
);

/// The header starts after the bar every row carries on its left edge.
final EdgeInsets _kPreviewTableHeaderPadding =
    _kPreviewTableCellPadding +
    const EdgeInsets.only(left: _kGamesTableRowBarWidth);

/// Each player column's width in a table [tableWidth] wide that shows Event.
double _previewPlayerColumnWidth(double tableWidth) {
  final shared =
      tableWidth -
      _kPreviewTableCellPadding.horizontal -
      _kPreviewColResult -
      _kPreviewColEco -
      _kPreviewColDate -
      _kGamesTableRowBarWidth -
      _kPreviewColEventGap -
      _kPreviewColGap * 4;
  return math.min(_kPreviewColPlayerMax, shared * _kPreviewColPlayerShare);
}

/// A player column: [width] wide, or its flex share without one.
Widget _previewPlayerColumn({required double? width, required Widget child}) =>
    width == null
        ? Expanded(flex: _kPreviewColWhite, child: child)
        : SizedBox(width: width, child: child);

class _TwicTableHeader extends StatelessWidget {
  const _TwicTableHeader({
    this.showDetails = true,
    this.showDate = true,
    this.playerWidth,
  });

  final bool showDetails;
  final bool showDate;
  final double? playerWidth;

  @override
  Widget build(BuildContext context) {
    Widget label(String text, {bool alignEnd = false}) => Text(
      text,
      style: TextStyle(
        color: context.chessColors.metadata,
        fontSize: 11,
        fontWeight: FontWeight.w700,
        letterSpacing: 0.4,
      ),
      textAlign: alignEnd ? TextAlign.right : TextAlign.left,
    );
    if (!showDate) {
      // Phone width: rows stack white over black.
      return Container(
        padding: _kPreviewTableHeaderPadding,
        color: context.chessColors.hover.withValues(alpha: 0.4),
        child: Row(
          children: [
            Expanded(child: label('Players')),
            const SizedBox(width: _kPreviewColGap),
            SizedBox(
              width: _kPreviewColResult,
              child: Center(child: label('Result')),
            ),
          ],
        ),
      );
    }
    return Container(
      padding: _kPreviewTableHeaderPadding,
      color: context.chessColors.hover.withValues(alpha: 0.4),
      child: Row(
        children: [
          _previewPlayerColumn(width: playerWidth, child: label('White')),
          const SizedBox(width: _kPreviewColGap),
          SizedBox(
            width: _kPreviewColResult,
            child: Center(child: label('Result')),
          ),
          const SizedBox(width: _kPreviewColGap),
          _previewPlayerColumn(width: playerWidth, child: label('Black')),
          SizedBox(width: showDetails ? _kPreviewColEventGap : _kPreviewColGap),
          if (showDetails) ...[
            Expanded(flex: _kPreviewColEvent, child: label('Event')),
            const SizedBox(width: _kPreviewColGap),
            SizedBox(
              width: _kPreviewColEco,
              child: Center(child: label('ECO')),
            ),
            const SizedBox(width: _kPreviewColGap),
          ],
          if (showDate)
            SizedBox(
              width: _kPreviewColDate,
              child: Align(
                alignment: Alignment.centerRight,
                child: label('Date', alignEnd: true),
              ),
            ),
        ],
      ),
    );
  }
}

class _TwicTableRow extends StatefulWidget {
  const _TwicTableRow({
    required this.game,
    required this.showDetails,
    this.showDate = true,
    this.playerWidth,
    required this.selected,
    this.onRangeSelect,
    required this.onTap,
    required this.onDoubleTap,
    required this.onContextMenu,
  });

  final GamesTourModel game;
  final bool showDetails;
  final bool showDate;
  final double? playerWidth;
  final bool selected;
  final VoidCallback? onRangeSelect;
  final VoidCallback onTap;
  final VoidCallback onDoubleTap;
  final ValueChanged<Offset> onContextMenu;

  @override
  State<_TwicTableRow> createState() => _TwicTableRowState();
}

class _TwicTableRowState extends State<_TwicTableRow>
    with DeferredPointerStateMixin<_TwicTableRow> {
  bool _hovered = false;
  bool _suppressNextTap = false;

  @override
  Widget build(BuildContext context) {
    final game = widget.game;
    final eco = (game.eco ?? '').trim();
    final result = game.gameStatus.displayText;
    final dateLabel = _formatTwicDate(game.lastMoveTime);

    return ClickCursor(
      child: MouseRegion(
        onEnter: (_) {
          if (!scrollHoverSuppressed && !_hovered) {
            setStateAfterPointerEvent(() => _hovered = true);
          }
        },
        onHover: (_) {
          if (!scrollHoverSuppressed && !_hovered) {
            setStateAfterPointerEvent(() => _hovered = true);
          }
        },
        onExit: (_) {
          if (_hovered) setStateAfterPointerEvent(() => _hovered = false);
        },
        child: Listener(
          behavior: HitTestBehavior.opaque,
          onPointerDown: (event) {
            if (event.buttons & kPrimaryMouseButton == 0) return;
            if (HardwareKeyboard.instance.isShiftPressed &&
                widget.onRangeSelect != null) {
              widget.onRangeSelect!();
              _suppressNextTap = true;
            }
          },
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onSecondaryTapDown:
                (details) => widget.onContextMenu(details.globalPosition),
            onDoubleTap: widget.onDoubleTap,
            onTap: () {
              if (_suppressNextTap) {
                _suppressNextTap = false;
                return;
              }
              if (isNewTabModifierPressed()) {
                widget.onTap();
                return;
              }
              widget.onTap();
            },
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 100),
              curve: _kLibraryHoverColorCurve,
              decoration: librarySelectedRowDecoration(
                context,
                selected: widget.selected,
                hovered: _hovered,
              ),
              padding: _kPreviewTableCellPadding,
              child:
                  widget.showDate
                      ? _wideRow(game, result, eco, dateLabel)
                      : _stackedRow(game, result),
            ),
          ),
        ),
      ),
    );
  }

  /// Phone width: white over black, result on the right, so both names
  /// get the row's full width instead of a column each.
  Widget _stackedRow(GamesTourModel game, String result) {
    final white = game.whitePlayer;
    final black = game.blackPlayer;
    return Row(
      children: [
        Expanded(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _PlayerCell(
                name: white.displayName,
                federation: white.federation,
                title: white.title,
                rating: white.rating > 0 ? white.rating.toString() : '',
                abbreviate: false,
              ),
              _PlayerCell(
                name: black.displayName,
                federation: black.federation,
                title: black.title,
                rating: black.rating > 0 ? black.rating.toString() : '',
                abbreviate: false,
              ),
            ],
          ),
        ),
        const SizedBox(width: _kPreviewColGap),
        SizedBox(width: _kPreviewColResult, child: _ResultPill(result: result)),
      ],
    );
  }

  Widget _wideRow(
    GamesTourModel game,
    String result,
    String eco,
    String dateLabel,
  ) {
    return Row(
      children: [
        _previewPlayerColumn(
          width: widget.playerWidth,
          child: _PlayerCell(
            name: game.whitePlayer.displayName,
            federation: game.whitePlayer.federation,
            title: game.whitePlayer.title,
            rating:
                game.whitePlayer.rating > 0
                    ? game.whitePlayer.rating.toString()
                    : '',
            abbreviate: false,
          ),
        ),
        const SizedBox(width: _kPreviewColGap),
        SizedBox(width: _kPreviewColResult, child: _ResultPill(result: result)),
        const SizedBox(width: _kPreviewColGap),
        _previewPlayerColumn(
          width: widget.playerWidth,
          child: _PlayerCell(
            name: game.blackPlayer.displayName,
            federation: game.blackPlayer.federation,
            title: game.blackPlayer.title,
            rating:
                game.blackPlayer.rating > 0
                    ? game.blackPlayer.rating.toString()
                    : '',
            abbreviate: false,
          ),
        ),
        SizedBox(
          width: widget.showDetails ? _kPreviewColEventGap : _kPreviewColGap,
        ),
        if (widget.showDetails) ...[
          Expanded(
            child: Text(
              game.tourId,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: context.chessColors.secondary,
                fontSize: 12,
              ),
            ),
          ),
          const SizedBox(width: _kPreviewColGap),
          SizedBox(
            width: _kPreviewColEco,
            child: LibraryTableEcoCell(eco: eco),
          ),
          const SizedBox(width: _kPreviewColGap),
        ],
        if (widget.showDate)
          SizedBox(
            width: _kPreviewColDate,
            child: Text(
              dateLabel,
              textAlign: TextAlign.right,
              style: TextStyle(
                color: context.chessColors.metadata,
                fontSize: 11,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
          ),
      ],
    );
  }
}

class _TwicLoadingMoreRow extends StatelessWidget {
  const _TwicLoadingMoreRow();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.symmetric(vertical: 16),
      child: Center(
        child: SizedBox(
          width: 16,
          height: 16,
          child: DesktopSpinner(
            strokeWidth: 2,
            valueColor: AlwaysStoppedAnimation(context.chessColors.accent),
          ),
        ),
      ),
    );
  }
}

String _formatTwicDate(DateTime? date) {
  if (date == null) return '';
  final m = date.month.toString().padLeft(2, '0');
  final d = date.day.toString().padLeft(2, '0');
  return '${date.year}-$m-$d';
}

// =====================================================================
// Opened database workspace tab
// =====================================================================

class DatabaseWorkspacePane extends HookConsumerWidget {
  const DatabaseWorkspacePane({super.key, required this.tabId});

  final String tabId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final args = ref.watch(databaseWorkspaceArgsByTabIdProvider)[tabId];
    if (args == null) {
      return const _LibraryEmpty(
        icon: Icons.table_chart_outlined,
        title: 'Database not available',
        message: 'Open a database from the Library rail to create a workspace.',
      );
    }
    return FTheme(
      data: context.chessColors.forui,
      child: Container(
        color: context.chessColors.background,
        child: switch (args.source) {
          DatabaseWorkspaceSource.twic => _TwicDatabaseWorkspace(tabId: tabId),
          DatabaseWorkspaceSource.folder => _FolderDatabaseWorkspace(
            tabId: tabId,
            args: args,
          ),
          DatabaseWorkspaceSource.local => WebPrepSourceAccessGate(
            path: args.localPath!,
            child: _LocalDatabaseWorkspace(tabId: tabId, args: args),
          ),
        },
      ),
    );
  }
}

// Row extents below must match the actual rendered height of each list's row
// (including the in-row 1px bottom divider) or `_scrollDatabaseWorkspaceListToIndex`
// will compute the wrong scroll target and push the selected row off-screen on
// every keystroke. The lists below pin each row to these heights via SizedBox.
const double _kDatabaseWorkspaceSavedRowExtent = 44.0;
const double _kDatabaseWorkspaceTwicRowExtent = 44.0;
const double _kLocalMiniPreviewRowExtent = 44.0;
const int _kLocalMiniPreviewGameQueryPageSize = 1000;
const double _kLocalMiniPreviewScrollLoadMoreThreshold = 420.0;

typedef _DatabaseWorkspaceKeyAction = bool Function();

class _LocalMiniPreviewPageWindow {
  const _LocalMiniPreviewPageWindow(this.queryKey, this.pageNumber);

  final String queryKey;
  final int pageNumber;
}

class _LoadedLocalMiniPreviewPages {
  const _LoadedLocalMiniPreviewPages({
    required this.queryKey,
    required this.games,
    required this.totalCount,
    required this.nextPageNumber,
    required this.pageSize,
  });

  const _LoadedLocalMiniPreviewPages.empty()
    : queryKey = '',
      games = const <LocalChessGame>[],
      totalCount = 0,
      nextPageNumber = 0,
      pageSize = _kLocalMiniPreviewGameQueryPageSize;

  final String queryKey;
  final List<LocalChessGame> games;
  final int totalCount;
  final int nextPageNumber;
  final int pageSize;

  bool get hasRows => games.isNotEmpty;

  bool get hasMore => nextPageNumber * pageSize < totalCount;

  _LoadedLocalMiniPreviewPages merge({
    required String queryKey,
    required LocalChessGameQueryPage page,
  }) {
    if (page.pageNumber == 0 || this.queryKey != queryKey) {
      return _LoadedLocalMiniPreviewPages(
        queryKey: queryKey,
        games: List<LocalChessGame>.unmodifiable(page.games),
        totalCount: page.totalCount,
        nextPageNumber: page.pageNumber + 1,
        pageSize: page.pageSize,
      );
    }
    if (page.pageNumber < nextPageNumber) return this;
    if (page.pageNumber > nextPageNumber) {
      return _LoadedLocalMiniPreviewPages(
        queryKey: queryKey,
        games: List<LocalChessGame>.unmodifiable(page.games),
        totalCount: page.totalCount,
        nextPageNumber: page.pageNumber + 1,
        pageSize: page.pageSize,
      );
    }
    return _LoadedLocalMiniPreviewPages(
      queryKey: queryKey,
      games: List<LocalChessGame>.unmodifiable(<LocalChessGame>[
        ...games,
        ...page.games,
      ]),
      totalCount: page.totalCount,
      nextPageNumber: page.pageNumber + 1,
      pageSize: page.pageSize,
    );
  }
}

_LoadedLocalMiniPreviewPages? _visibleLocalMiniPreviewRows({
  required String queryKey,
  required _LoadedLocalMiniPreviewPages loaded,
  required LocalChessGameQueryPage? livePage,
}) {
  final hasLoadedRows = loaded.queryKey == queryKey && loaded.hasRows;
  if (livePage == null) return hasLoadedRows ? loaded : null;
  if (livePage.pageNumber == 0 || !hasLoadedRows) {
    return _LoadedLocalMiniPreviewPages(
      queryKey: queryKey,
      games: List<LocalChessGame>.unmodifiable(livePage.games),
      totalCount: livePage.totalCount,
      nextPageNumber: livePage.pageNumber + 1,
      pageSize: livePage.pageSize,
    );
  }
  if (livePage.pageNumber < loaded.nextPageNumber) return loaded;
  if (livePage.pageNumber > loaded.nextPageNumber) {
    return _LoadedLocalMiniPreviewPages(
      queryKey: queryKey,
      games: List<LocalChessGame>.unmodifiable(livePage.games),
      totalCount: livePage.totalCount,
      nextPageNumber: livePage.pageNumber + 1,
      pageSize: livePage.pageSize,
    );
  }
  return _LoadedLocalMiniPreviewPages(
    queryKey: queryKey,
    games: List<LocalChessGame>.unmodifiable(<LocalChessGame>[
      ...loaded.games,
      ...livePage.games,
    ]),
    totalCount: livePage.totalCount,
    nextPageNumber: livePage.pageNumber + 1,
    pageSize: livePage.pageSize,
  );
}

// Multi-term in-memory filter mirroring the repository's SQL search: every
// whitespace-separated term must match the file name, path, or a header value.
List<LocalChessGame> _filterLocalMiniPreviewGames(
  List<LocalChessGame> games,
  String rawQuery,
) {
  final terms = rawQuery
      .trim()
      .toLowerCase()
      .split(RegExp(r'\s+'))
      .where((term) => term.isNotEmpty)
      .toList(growable: false);
  if (terms.isEmpty) return games;
  bool matchesTerm(LocalChessGame game, String term) {
    if (game.fileName.toLowerCase().contains(term)) return true;
    if (game.sourceRelativePath.toLowerCase().contains(term)) return true;
    for (final value in game.game.metadata.values) {
      if (value is String && value.toLowerCase().contains(term)) return true;
    }
    return false;
  }

  return games
      .where((game) => terms.every((term) => matchesTerm(game, term)))
      .toList(growable: false);
}

Future<LocalChessGameQueryPage?> _queryLocalMiniPreviewPage(
  LocalChessDatabaseRepository repository, {
  required String databasePath,
  required String search,
  LocalChessGameFilter? filter,
  required int pageNumber,
  required int pageSize,
}) async {
  try {
    return await repository.localDatabaseGamesPage(
      databasePath: databasePath,
      search: search,
      sortBy: LocalChessGameSortField.originalOrder,
      sortDirection: LocalChessGameSortDirection.asc,
      filter: filter,
      pageNumber: pageNumber,
      pageSize: pageSize,
    );
  } on Object {
    return null;
  }
}

class _LibraryRangeSelection {
  const _LibraryRangeSelection({
    required this.selectedIds,
    required this.anchor,
    required this.extent,
  });

  final Set<String> selectedIds;
  final int anchor;
  final int extent;
}

_LibraryRangeSelection? _rangeSelectLibraryRows({
  required List<String> rowIds,
  required Set<String> selectedIds,
  required int? anchor,
  required int index,
}) {
  if (rowIds.isEmpty) return null;
  final extent = index.clamp(0, rowIds.length - 1).toInt();
  final resolvedAnchor = (anchor ?? extent).clamp(0, rowIds.length - 1).toInt();
  return _LibraryRangeSelection(
    selectedIds: LibraryMultiSelect.range(
      rowIds: rowIds,
      from: resolvedAnchor,
      to: extent,
    ),
    anchor: resolvedAnchor,
    extent: extent,
  );
}

bool _databaseWorkspaceListShortcutAllowed() {
  final focusedContext = primaryFocus?.context;
  if (focusedContext == null) return true;
  if (focusedContext.widget is EditableText) return false;
  return focusedContext.findAncestorWidgetOfExactType<EditableText>() == null;
}

bool _databaseWorkspaceNavigationModifierPressed() {
  final pressed = HardwareKeyboard.instance.logicalKeysPressed;
  return pressed.contains(LogicalKeyboardKey.control) ||
      pressed.contains(LogicalKeyboardKey.controlLeft) ||
      pressed.contains(LogicalKeyboardKey.controlRight) ||
      pressed.contains(LogicalKeyboardKey.meta) ||
      pressed.contains(LogicalKeyboardKey.metaLeft) ||
      pressed.contains(LogicalKeyboardKey.metaRight) ||
      pressed.contains(LogicalKeyboardKey.alt) ||
      pressed.contains(LogicalKeyboardKey.altLeft) ||
      pressed.contains(LogicalKeyboardKey.altRight);
}

KeyEventResult _handleDatabaseWorkspaceTableKey(
  KeyEvent event,
  Map<LogicalKeyboardKey, _DatabaseWorkspaceKeyAction> actions, {
  Map<LogicalKeyboardKey, _DatabaseWorkspaceKeyAction> shiftActions =
      const <LogicalKeyboardKey, _DatabaseWorkspaceKeyAction>{},
}) {
  if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
    return KeyEventResult.ignored;
  }
  if (!_databaseWorkspaceListShortcutAllowed()) {
    return KeyEventResult.ignored;
  }
  if (_databaseWorkspaceNavigationModifierPressed()) {
    return KeyEventResult.ignored;
  }

  final action =
      HardwareKeyboard.instance.isShiftPressed
          ? shiftActions[event.logicalKey]
          : actions[event.logicalKey];
  if (action == null) return KeyEventResult.ignored;
  return action() ? KeyEventResult.handled : KeyEventResult.ignored;
}

void _requestDatabaseWorkspaceFocus(FocusNode focusNode) {
  if (focusNode.canRequestFocus) focusNode.requestFocus();
}

void _requestDatabaseWorkspaceFocusAfterFrame(FocusNode focusNode) {
  WidgetsBinding.instance.addPostFrameCallback((_) {
    if (!_databaseWorkspaceListShortcutAllowed()) return;
    _requestDatabaseWorkspaceFocus(focusNode);
  });
}

Widget _databaseWorkspaceClipboardShortcuts({
  required Widget child,
  VoidCallback? onCopy,
  VoidCallback? onPaste,
}) {
  final bindings = <ShortcutActivator, VoidCallback>{};
  if (onCopy != null) {
    bindings[const SingleActivator(LogicalKeyboardKey.keyC, meta: true)] =
        onCopy;
    bindings[const SingleActivator(LogicalKeyboardKey.keyC, control: true)] =
        onCopy;
  }
  if (onPaste != null) {
    bindings[const SingleActivator(LogicalKeyboardKey.keyV, meta: true)] =
        onPaste;
    bindings[const SingleActivator(LogicalKeyboardKey.keyV, control: true)] =
        onPaste;
  }
  if (bindings.isEmpty) return child;
  return CallbackShortcuts(bindings: bindings, child: child);
}

LibraryFolder _workspaceFolderFromArgs(DatabaseWorkspaceArgs args) {
  final now = DateTime.now();
  return LibraryFolder(
    id: args.folderId,
    userId: '',
    name: args.title,
    color: '#0FB4E5',
    icon: 'database',
    orderIndex: 0,
    createdAt: now,
    updatedAt: now,
    isSubscribed: args.isSubscribed,
  );
}

List<SavedAnalysis> _selectedSavedAnalysesForCopy({
  required List<SavedAnalysis> rows,
  required Set<String> selectedIds,
  required String? selectedId,
}) {
  final selectedRows =
      rows.where((row) => selectedIds.contains(row.id)).toList();
  if (selectedRows.isNotEmpty) return selectedRows;
  final current = rows.firstWhereOrNull((row) => row.id == selectedId);
  return current == null ? const <SavedAnalysis>[] : <SavedAnalysis>[current];
}

List<GamesTourModel> _selectedTwicGamesForCopy({
  required List<GamesTourModel> games,
  required Set<String> selectedIds,
  required String? selectedId,
}) {
  final selectedRows =
      games.where((game) => selectedIds.contains(game.gameId)).toList();
  if (selectedRows.isNotEmpty) return selectedRows;
  final current = games.firstWhereOrNull((game) => game.gameId == selectedId);
  return current == null ? const <GamesTourModel>[] : <GamesTourModel>[current];
}

List<LocalChessGame> _selectedLocalGamesForCopy({
  required List<LocalChessGame> games,
  required Set<String> selectedIds,
  required int selectedIndex,
}) {
  final selectedRows =
      games.where((game) => selectedIds.contains(game.id)).toList();
  if (selectedRows.isNotEmpty) return selectedRows;
  if (games.isEmpty) return const <LocalChessGame>[];
  final index = selectedIndex.clamp(0, games.length - 1).toInt();
  return <LocalChessGame>[games[index]];
}

/// Bring row [index] into view with the minimum scroll possible. Only moves
/// the viewport when the row is currently outside it — arrow-key navigation
/// shouldn't snap the selected row to the top of the list on every step.
void _scrollDatabaseWorkspaceListToIndex(
  ScrollController controller,
  int index,
  double rowExtent,
) {
  if (!controller.hasClients) return;
  final position = controller.position;
  if (!position.hasViewportDimension) return;
  final viewport = position.viewportDimension;
  final pixels = position.pixels;
  final rowTop = index * rowExtent;
  final rowBottom = rowTop + rowExtent;

  double? target;
  if (rowTop < pixels) {
    target = rowTop;
  } else if (rowBottom > pixels + viewport) {
    target = rowBottom - viewport;
  }
  if (target == null) return;

  final clamped = target.clamp(
    position.minScrollExtent,
    position.maxScrollExtent,
  );
  if ((clamped - pixels).abs() < 0.5) return;
  controller.animateTo(
    clamped.toDouble(),
    duration: const Duration(milliseconds: 120),
    curve: Curves.easeOut,
  );
}

/// Identifies a local database source to open in a workspace. [revision] bumps
/// only when the underlying database's contents change (e.g. a player sync
/// appended games). A stable [path]+[revision] lets the kept-alive source be
/// re-served instantly on re-open, while a new revision forces one fresh reload
/// so synced games appear.
@immutable
class LocalDatabaseWorkspaceKey {
  const LocalDatabaseWorkspaceKey(this.path, {this.revision = 0});

  final String path;
  final int revision;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is LocalDatabaseWorkspaceKey &&
          other.path == path &&
          other.revision == revision;

  @override
  int get hashCode => Object.hash(path, revision);
}

/// Loads a persisted local database source and keeps it cached for the session.
///
/// A source that was already imported and persisted loads from its warm
/// local cache and is then pinned with [KeepAliveLink] so re-opening the
/// same database (Library tab, Players "Games" tab) is instant — never
/// re-showing a loading indicator. Content changes flow through the key's
/// [LocalDatabaseWorkspaceKey.revision]; explicit refresh invalidates the entry.
final localDatabaseWorkspaceSourceProvider = FutureProvider.autoDispose
    .family<LocalChessSource, LocalDatabaseWorkspaceKey>((ref, key) async {
      final cancellation = OperationCancellationToken();
      ref.onDispose(cancellation.cancel);
      final path = key.path;
      final live = ref.watch(
        localChessLibraryProvider.select(
          (state) => localDatabaseWorkspaceLiveSource(state, key),
        ),
      );
      final liveSource = live.source;
      if (liveSource != null) {
        if (!live.isIndexing) ref.keepAlive();
        return liveSource;
      }
      final repository = ref.read(localChessDatabaseRepositoryProvider);
      final cached = await repository.loadFreshSource(<String>[path]);
      if (cached != null) {
        if (!cancellation.isCanceled) ref.keepAlive();
        return cached;
      }
      cancellation.throwIfCanceled();
      final type = await io.FileSystemEntity.type(path, followLinks: false);
      cancellation.throwIfCanceled();
      if (type == io.FileSystemEntityType.file &&
          p.extension(path).toLowerCase() == '.pgn') {
        final handle = await openLocalRawPgnCatalog(
          path,
          cancellationToken: cancellation,
        );
        if (cancellation.isCanceled) {
          handle.release();
          throw const OperationCanceledException();
        }
        ref.onDispose(handle.release);
        // Unlike a lightweight persisted-cache descriptor, this owns a worker.
        // Final tab disposal must release it; Board continuation can reacquire.
        return handle.source;
      }
      if (type == io.FileSystemEntityType.file &&
          looksLikeLocalChessFile(path)) {
        final imported = await repository.importSingleFileSource(path: path);
        if (imported != null) {
          if (!cancellation.isCanceled) ref.keepAlive();
          return imported;
        }
      }
      cancellation.throwIfCanceled();
      final paths = <String>[path];
      final source = await scanLocalChessPaths(paths, buildOpeningTree: false);
      await repository.persistSource(source);
      cancellation.throwIfCanceled();
      if (!cancellation.isCanceled) ref.keepAlive();
      return source;
    });

({LocalChessSource? source, bool isIndexing}) localDatabaseWorkspaceLiveSource(
  LocalChessLibraryState state,
  LocalDatabaseWorkspaceKey key,
) {
  final source =
      state.sessionSourceForPath(key.path) ??
      (state.source?.nodeForPath(key.path) == null ? null : state.source);
  final isIndexing = state.backgroundImportForPath(key.path) != null;
  if (source == null || (!isIndexing && key.revision != 0)) {
    return (source: null, isIndexing: false);
  }
  return (source: source, isIndexing: isIndexing);
}

class _LocalDatabaseWorkspace extends HookConsumerWidget {
  const _LocalDatabaseWorkspace({required this.tabId, required this.args});

  final String tabId;
  final DatabaseWorkspaceArgs args;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sourceRevision = useState(0);
    final localPath = args.localPath;
    if (localPath == null || localPath.isEmpty) {
      return const _LibraryEmpty(
        icon: Icons.table_chart_outlined,
        title: 'Local database not available',
        message: 'Open the local database again from the Library home.',
      );
    }

    final workspaceKey = LocalDatabaseWorkspaceKey(
      localPath,
      revision: sourceRevision.value,
    );
    final sourceAsync = ref.watch(
      localDatabaseWorkspaceSourceProvider(workspaceKey),
    );
    final backgroundImportProgress = ref.watch(
      localChessLibraryProvider.select(
        (state) => state.backgroundImportForPath(localPath),
      ),
    );

    Future<void> refreshLocalSource() async {
      sourceRevision.value++;
      final refreshKey = LocalDatabaseWorkspaceKey(
        localPath,
        revision: sourceRevision.value,
      );
      await ref.read(localDatabaseWorkspaceSourceProvider(refreshKey).future);
    }

    void selectPath(String path) {
      final source = sourceAsync.valueOrNull;
      final title = localDatabaseWorkspaceTitle(source, path);
      ref.read(databaseWorkspaceArgsByTabIdProvider.notifier).update((
        existing,
      ) {
        return <String, DatabaseWorkspaceArgs>{
          ...existing,
          tabId: DatabaseWorkspaceArgs.local(localPath: path, title: title),
        };
      });
      ref
          .read(desktopTabsProvider.notifier)
          .rename(tabId, title: title, subtitle: 'Local database');
    }

    return sourceAsync.when(
      skipLoadingOnRefresh: false,
      loading:
          () => Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(
                  width: 20,
                  height: 20,
                  child: DesktopSpinner(strokeWidth: 2),
                ),
                SizedBox(height: 12),
                Text(
                  'Opening database…',
                  style: TextStyle(color: context.chessColors.secondary),
                ),
              ],
            ),
          ),
      error:
          (error, _) => Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _LibraryEmpty(
                  icon: Icons.error_outline_rounded,
                  title: 'Could not open local database',
                  message: localChessOpenErrorMessage(error),
                ),
                SizedBox(
                  width: 120,
                  child: FButton(
                    onPress:
                        () => ref.invalidate(
                          localDatabaseWorkspaceSourceProvider(workspaceKey),
                        ),
                    child: const Text('Retry'),
                  ),
                ),
              ],
            ),
          ),
      data:
          (source) => LocalChessFilesView(
            selectedPath: localPath,
            onSelectPath: selectPath,
            stateOverride: LocalChessLibraryState(
              source: source,
              selectedPath: localPath,
              backgroundImports:
                  backgroundImportProgress == null
                      ? const <String, LocalChessScanProgress>{}
                      : <String, LocalChessScanProgress>{
                        localChessInputPathKey(localPath):
                            backgroundImportProgress,
                      },
            ),
            onRefreshOverride: refreshLocalSource,
            databaseWorkspaceTabId: tabId,
          ),
    );
  }
}

String localDatabaseWorkspaceTitle(LocalChessSource? source, String path) {
  final node = source?.nodeForPath(path);
  final nodeName = node?.name.trim() ?? '';
  if (nodeName.isNotEmpty) return nodeName;
  final sourceLabel = source?.label.trim() ?? '';
  final ownsPath =
      source?.paths.any(
        (candidate) =>
            localChessInputPathKey(candidate) == localChessInputPathKey(path),
      ) ??
      false;
  if (ownsPath && sourceLabel.isNotEmpty) return sourceLabel;
  final basename = p.basename(path).trim();
  return basename.isNotEmpty ? basename : 'Local database';
}

String localDatabaseWorkspacePath(LocalChessSource? source, String path) {
  final node = source?.nodeForPath(path);
  if (node != null) {
    final database = selectedLocalChessDatabaseFile(node);
    if (database != null) return database.path;
  }
  return path;
}

class _FolderDatabaseWorkspace extends HookConsumerWidget {
  const _FolderDatabaseWorkspace({required this.tabId, required this.args});

  final String tabId;
  final DatabaseWorkspaceArgs args;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final phone = isCompactWebLayout(context);
    final tags = useState(<String>{});
    final gameFilter = useState(GameFilter());
    final publicationFolder = ref
        .watch(libraryFoldersStreamProvider)
        .asData
        ?.value
        .firstWhereOrNull((folder) => folder.id == args.folderId);
    final searchController = useTextEditingController();
    final query = useState<String>('');
    final sort = useState(_databaseOrder);
    final selectedId = useState<String?>(null);
    final selectedIds = useState<Set<String>>(<String>{});
    final selectionAnchor = useState<int?>(null);
    final selectionExtent = useState<int?>(null);
    final refreshNonce = useState<int>(0);
    final cloudRefreshNonce = ref.watch(cloudLibraryRefreshNonceProvider);
    final cloudRevision = ref.watch(libraryCloudRevisionProvider);
    final plyIndex = useState<int>(0);
    final listScrollController = useDesktopScrollController();
    final shortcutsFocusNode = useFocusNode(
      debugLabel: 'database-workspace-folder-${args.folderId}',
    );
    final searchFocusNode = useFocusNode(
      debugLabel: 'database-workspace-folder-search-${args.folderId}',
    );

    // The realtime revision, the post-write nonce and the local paging nonce
    // all ask for a fresh fetch. They refresh the rows in place: treating a
    // background refresh as a first load emptied the visible game list for the
    // whole duration of the fetch.
    final analyses = useLibraryCloudRows(
      scope: libraryCloudDatabaseScope(
        args.folderId,
        isSubscribed: args.isSubscribed,
      ),
      refreshKeys: <Object?>[
        refreshNonce.value,
        cloudRefreshNonce,
        cloudRevision,
      ],
      fetch:
          () =>
              args.isSubscribed
                  ? ref
                      .read(libraryRepositoryProvider)
                      .getSharedFolderAnalysesPaginated(
                        folderId: args.folderId,
                        limit: 400,
                      )
                  : ref
                      .read(libraryRepositoryProvider)
                      .getSavedAnalyses(folderId: args.folderId),
    );

    final all = analyses.rows ?? const <SavedAnalysis>[];
    final filtered = useMemoized<List<SavedAnalysis>>(() {
      final q = query.value.trim().toLowerCase();
      final base =
          q.isEmpty
              ? List<SavedAnalysis>.of(all)
              : all.where((a) {
                if (a.title.toLowerCase().contains(q)) return true;
                for (final entry in a.chessGame.metadata.entries) {
                  final v = entry.value;
                  if (v is String && v.toLowerCase().contains(q)) return true;
                }
                return false;
              }).toList();
      if (phone) {
        _applyPhoneLibraryFilters(base, tags.value, gameFilter.value);
      }
      _sortAnalyses(base, sort.value);
      return base;
    }, [all, query.value, sort.value, phone, tags.value, gameFilter.value]);

    useEffect(() {
      if (filtered.isEmpty) {
        selectedId.value = null;
      } else if (selectedId.value == null ||
          !filtered.any((a) => a.id == selectedId.value)) {
        selectedId.value = filtered.first.id;
      }
      return null;
    }, [filtered]);

    useEffect(() {
      if (!phone) _requestDatabaseWorkspaceFocusAfterFrame(shortcutsFocusNode);
      return null;
    }, [args.folderId, phone]);

    final selected = filtered.firstWhereOrNull((a) => a.id == selectedId.value);

    final selectedPlyCount = selected?.chessGame.mainline.length ?? 0;
    final visibleIds = filtered.map((row) => row.id).toList(growable: false);
    final clampedSelectedIds = LibraryMultiSelect.clampToRows(
      selectedIds.value,
      visibleIds,
    );

    // Previews open from the natural starting position. Left/right then
    // behaves like normal game playback: right advances from move zero.
    useEffect(() {
      plyIndex.value = 0;
      return null;
    }, [selectedId.value, selectedPlyCount]);

    bool setSelectedPly(int next) {
      final current = selected;
      final clamped = _clampLibraryPreviewPly(current?.chessGame, next);
      if (clamped == plyIndex.value) return true;
      plyIndex.value = clamped;
      _playLibraryPreviewSfxForPly(ref, current?.chessGame, clamped);
      _requestDatabaseWorkspaceFocus(shortcutsFocusNode);
      return true;
    }

    bool selectSavedIndex(int index) {
      if (filtered.isEmpty) return false;
      final nextIndex = index.clamp(0, filtered.length - 1).toInt();
      selectedId.value = filtered[nextIndex].id;
      selectionAnchor.value = nextIndex;
      selectionExtent.value = nextIndex;
      if (selectedIds.value.isNotEmpty) {
        selectedIds.value = <String>{};
      }
      _requestDatabaseWorkspaceFocus(shortcutsFocusNode);
      _scrollDatabaseWorkspaceListToIndex(
        listScrollController,
        nextIndex,
        _kDatabaseWorkspaceSavedRowExtent,
      );
      return true;
    }

    bool rangeSelectSavedIndex(int index) {
      final next = _rangeSelectLibraryRows(
        rowIds: visibleIds,
        selectedIds: selectedIds.value,
        anchor: selectionAnchor.value,
        index: index,
      );
      if (next == null) return false;
      selectedIds.value = next.selectedIds;
      selectionAnchor.value = next.anchor;
      selectionExtent.value = next.extent;
      selectedId.value = visibleIds[next.extent];
      _requestDatabaseWorkspaceFocus(shortcutsFocusNode);
      _scrollDatabaseWorkspaceListToIndex(
        listScrollController,
        next.extent,
        _kDatabaseWorkspaceSavedRowExtent,
      );
      return true;
    }

    bool extendSavedSelection(int delta) {
      final next = LibraryMultiSelect.nextExtent(
        rowIds: visibleIds,
        extent: selectionExtent.value ?? selectionAnchor.value,
        delta: delta,
      );
      return next == null ? false : rangeSelectSavedIndex(next);
    }

    bool moveSavedSelection(int delta) {
      if (filtered.isEmpty) return false;
      final currentIndex = filtered.indexWhere((a) => a.id == selectedId.value);
      return selectSavedIndex((currentIndex < 0 ? 0 : currentIndex) + delta);
    }

    bool stepSelectedPly(int delta) {
      final current = selected;
      if (current == null) return false;
      return setSelectedPly(plyIndex.value + delta);
    }

    void openSelected(SavedAnalysis analysis) {
      _openAnalysis(
        ref,
        analysis,
        databaseTitle: args.title,
        databaseAnalyses: phone ? filtered : all,
        initialFen:
            !phone && analysis.id == selected?.id
                ? _initialFenForPreviewPly(analysis.chessGame, plyIndex.value)
                : null,
      );
    }

    void copySelectedSaved() {
      final copyRows = _selectedSavedAnalysesForCopy(
        rows: filtered,
        selectedIds: clampedSelectedIds,
        selectedId: selectedId.value,
      );
      unawaited(copySavedAnalysesAsPgn(context: context, analyses: copyRows));
    }

    void pasteIntoWorkspaceFolder([
      ActiveDatabaseWorkspacePasteOwnership? ownership,
    ]) {
      final effectiveOwnership =
          ownership ??
          captureActiveDatabaseWorkspacePasteOwnership(ref: ref, tabId: tabId);
      if (effectiveOwnership == null) return;
      if (args.isSubscribed) {
        showDesktopToast(context, '"${args.title}" is read-only.', error: true);
        return;
      }
      unawaited(
        quickImportClipboardToFolder(
          context: context,
          ref: ref,
          folder: _workspaceFolderFromArgs(args),
          isCurrentOwner: () => effectiveOwnership.isCurrent,
        ).then((count) {
          if (count > 0) refreshNonce.value++;
        }),
      );
    }

    void selectSavedRowForContextMenu(SavedAnalysis analysis) {
      // Keep a multi-selection that already contains the row so Copy PGN still
      // acts on the group the user built; otherwise make the right-clicked row
      // the selection.
      if (clampedSelectedIds.contains(analysis.id)) return;
      final index = filtered.indexWhere((row) => row.id == analysis.id);
      if (index >= 0) selectSavedIndex(index);
    }

    Future<void> importFilesHere() async {
      if (!await ensureWebPgnAccess(context, importing: true) ||
          !context.mounted) {
        return;
      }
      final paths = await _pickPgnsForCloud(context);
      if (paths == null || !context.mounted) return;
      final saved = await quickImportPathsToFolder(
        context: context,
        ref: ref,
        folder: _workspaceFolderFromArgs(args),
        paths: paths,
      );
      if (saved > 0) refreshNonce.value++;
    }

    Future<void> openBlankMenu(Offset position) async {
      final action = await showDesktopContextMenu<VoidCallback>(
        context: context,
        position: position,
        width: 220,
        entries: [
          DesktopContextMenuItem(
            value: pasteIntoWorkspaceFolder,
            icon: Icons.content_paste_rounded,
            label: 'Paste games',
          ),
          DesktopContextMenuItem(
            value: () => unawaited(importFilesHere()),
            icon: Icons.file_upload_outlined,
            label: 'Import files',
          ),
        ],
      );
      if (context.mounted) action?.call();
    }

    void handleSavedRowAction(
      SavedAnalysis analysis,
      LibraryGameAction action,
    ) {
      switch (action) {
        case LibraryGameAction.gameInfo:
          unawaited(
            showSavedAnalysisGameInfoDialog(
              context,
              ref,
              analysis: analysis,
              editable: !args.isSubscribed,
            ),
          );
        case LibraryGameAction.copyPgn:
          copySelectedSaved();
        case LibraryGameAction.pasteGames:
          pasteIntoWorkspaceFolder();
        case LibraryGameAction.saveToCloud:
          unawaited(
            _saveAnalysisCopyToCloud(
              context: context,
              ref: ref,
              analysis: analysis,
            ),
          );
        case LibraryGameAction.delete:
          unawaited(
            _onDeleteGame(
              context: context,
              ref: ref,
              analysis: analysis,
              onChanged: () => refreshNonce.value++,
            ),
          );
        case LibraryGameAction.open:
        case LibraryGameAction.openInNewTab:
        case LibraryGameAction.openInNewWindow:
        case LibraryGameAction.share:
        case LibraryGameAction.copyShareLink:
        case LibraryGameAction.selectAll:
        case LibraryGameAction.copyFen:
        case LibraryGameAction.exportPgn:
          // Not part of the cloud table menu; the pane previews rows in place.
          break;
      }
    }

    useActiveDatabaseWorkspacePasteDispatcher(
      context: context,
      ref: ref,
      tabId: tabId,
      onPaste: (ownership) => pasteIntoWorkspaceFolder(ownership),
    );

    if (phone) {
      return _databaseWorkspaceClipboardShortcuts(
        onPaste: args.isSubscribed ? null : pasteIntoWorkspaceFolder,
        child: _PhoneSavedGames(
          args: args,
          folder: publicationFolder,
          snapshot: analyses,
          rows: filtered,
          controller: searchController,
          onSearch: (value) => query.value = value,
          tags: tags,
          filter: gameFilter,
          sort: sort,
          onOpen: openSelected,
          onRefresh: () => refreshNonce.value++,
          onPaste: pasteIntoWorkspaceFolder,
          onImport: () => unawaited(importFilesHere()),
          onAction: (analysis, action) {
            if (action == LibraryGameAction.copyPgn) {
              unawaited(
                copySavedAnalysesAsPgn(context: context, analyses: [analysis]),
              );
            } else {
              handleSavedRowAction(analysis, action);
            }
          },
        ),
      );
    }

    final iconKind =
        args.isSubscribed
            ? _DatabaseBoardIconKind.subscribedDatabase
            : _DatabaseBoardIconKind.cloudDatabase;

    return _databaseWorkspaceClipboardShortcuts(
      onCopy: copySelectedSaved,
      onPaste: args.isSubscribed ? null : pasteIntoWorkspaceFolder,
      child: Focus(
        focusNode: shortcutsFocusNode,
        canRequestFocus: true,
        onKeyEvent:
            (_, event) => _handleDatabaseWorkspaceTableKey(
              event,
              {
                LogicalKeyboardKey.arrowDown: () => moveSavedSelection(1),
                LogicalKeyboardKey.arrowUp: () => moveSavedSelection(-1),
                LogicalKeyboardKey.arrowLeft: () => stepSelectedPly(-1),
                LogicalKeyboardKey.arrowRight: () => stepSelectedPly(1),
                LogicalKeyboardKey.home: () => selectSavedIndex(0),
                LogicalKeyboardKey.end:
                    () => selectSavedIndex(filtered.length - 1),
                LogicalKeyboardKey.enter: () {
                  if (selected == null) return false;
                  openSelected(selected);
                  return true;
                },
                LogicalKeyboardKey.numpadEnter: () {
                  if (selected == null) return false;
                  openSelected(selected);
                  return true;
                },
              },
              shiftActions: {
                LogicalKeyboardKey.arrowUp: () => extendSavedSelection(-1),
                LogicalKeyboardKey.arrowDown: () => extendSavedSelection(1),
                LogicalKeyboardKey.arrowLeft: () => setSelectedPly(0),
                LogicalKeyboardKey.arrowRight:
                    () => setSelectedPly(selectedPlyCount),
              },
            ),
        child: CollapsingHeaderLayout(
          resetKey: args.folderId,
          collapsedBar: CollapsedHeaderBar(
            title: args.title,
            leading: _DatabaseIconWell(kind: iconKind, size: 26),
            searchFocus: searchFocusNode,
            searchTooltip: 'Search this database',
          ),
          header: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _DatabaseWorkspaceTop(
                header:
                    (controls) => _DatabaseWorkspaceHeader(
                      controls: controls,
                      kind: iconKind,
                      title: args.title,
                      subtitle:
                          '${all.length} ${all.length == 1 ? 'game' : 'games'}',
                      badge:
                          args.isSubscribed
                              ? 'Subscribed database'
                              : 'My database',
                      trailing:
                          !args.isSubscribed &&
                                  publicationFolder != null &&
                                  libraryFolderCanPublish(publicationFolder)
                              ? DesktopDialogIconButton(
                                icon: Icons.publish_rounded,
                                tooltip: 'Publish / edit collection',
                                onPress:
                                    () => showLibraryBookDialog(
                                      context,
                                      folder: publicationFolder,
                                    ),
                              )
                              : null,
                    ),
                toolbar: _DatabaseWorkspaceToolbar(
                  controller: searchController,
                  focusNode: searchFocusNode,
                  hintText: 'Players, events, openings, ECO',
                  onSearchChanged: (v) => query.value = v,
                  onSearchClear: () => query.value = '',
                ),
              ),
            ],
          ),
          body: _BlankAreaMenu(
            onOpen:
                args.isSubscribed || analyses.isInitialLoading
                    ? null
                    : openBlankMenu,
            child:
                analyses.isInitialLoading
                    ? Center(
                      child: SizedBox(
                        width: 18,
                        height: 18,
                        child: DesktopSpinner(
                          strokeWidth: 2,
                          valueColor: AlwaysStoppedAnimation(
                            context.chessColors.accent,
                          ),
                        ),
                      ),
                    )
                    : filtered.isEmpty
                    ? query.value.trim().isNotEmpty
                        ? _LibraryEmpty(
                          icon: Icons.search_off_rounded,
                          title: 'No games match "${query.value}"',
                          message: 'Try another term or clear the search.',
                        )
                        : _LibraryEmpty(
                          icon: Icons.table_rows_outlined,
                          title: 'This database is empty',
                          message:
                              args.isSubscribed
                                  ? 'Its author has not added games yet.'
                                  : 'Copy games as PGN and paste them here, or '
                                      'import PGN files.',
                          action:
                              args.isSubscribed
                                  ? null
                                  : _LibraryEmptyActions(
                                    primaryLabel: 'Paste games',
                                    primaryIcon: Icons.content_paste_rounded,
                                    onPrimary: pasteIntoWorkspaceFolder,
                                    onImport:
                                        () => unawaited(importFilesHere()),
                                  ),
                        )
                    : _DatabaseSavedGamesTable(
                      fitToWidth: true,
                      rows: filtered,
                      sort: sort.value,
                      selectedId: selectedId.value,
                      selectedIds: clampedSelectedIds,
                      scrollController: listScrollController,
                      onSortChange:
                          (next) => _gateCloudSort(
                            context,
                            next,
                            () => sort.value = next,
                          ),
                      onRangeSelect: rangeSelectSavedIndex,
                      onSelect: (analysis) {
                        final index = filtered.indexWhere(
                          (row) => row.id == analysis.id,
                        );
                        if (index >= 0) selectSavedIndex(index);
                      },
                      onOpen: openSelected,
                      canWrite: !args.isSubscribed,
                      onContextMenuSelect: selectSavedRowForContextMenu,
                      onGameAction: handleSavedRowAction,
                    ),
          ),
        ),
      ),
    );
  }
}

class _TwicDatabaseWorkspace extends StatelessWidget {
  const _TwicDatabaseWorkspace({required this.tabId});

  final String tabId;

  @override
  Widget build(BuildContext context) =>
      isCompactWebLayout(context)
          ? _PhoneLibraryMaster(tabId: tabId)
          : _WideTwicDatabaseWorkspace(tabId: tabId);
}

class _WideTwicDatabaseWorkspace extends HookConsumerWidget {
  const _WideTwicDatabaseWorkspace({required this.tabId});

  final String tabId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final searchController = useTextEditingController();
    final debounce = useRef<Timer?>(null);
    final scrollController = useDesktopScrollController();
    final selectedId = useState<String?>(null);
    final selectedIds = useState<Set<String>>(<String>{});
    final selectionAnchor = useState<int?>(null);
    final selectionExtent = useState<int?>(null);
    final plyIndex = useState<int>(0);
    final shortcutsFocusNode = useFocusNode(
      debugLabel: 'database-workspace-twic',
    );
    final searchFocusNode = useFocusNode(
      debugLabel: 'database-workspace-twic-search',
    );
    final searchQuery = useState<String>('');
    final filter = useState<GamebaseFilter>(GamebaseFilter());
    // The advanced search (player, opponent, years…) lives per tab so the
    // browser address can carry it; while it is active it replaces the
    // name search below.
    final advanced = ref.watch(
      databaseGameSearchByTabIdProvider.select(
        (searches) => searches[tabId] ?? DatabaseGameSearch.empty,
      ),
    );
    final advancedKey = advanced.isActive ? advanced.queryKey : null;

    final gamesQuery = _TwicWorkspaceGamesQuery(
      searchQuery: searchQuery.value.trim(),
      filter: filter.value,
    );
    final loadedState =
        advancedKey != null
            ? ref.watch(databaseGameSearchResultsProvider(advancedKey))
            : ref.watch(_twicWorkspaceGamesProvider(gamesQuery));
    final paginationState = useMemoized(
      () => databaseSearchShownGames(advanced, loadedState),
      [loadedState, advanced.variant, advanced.hasOpponent],
    );
    final filterCount = filter.value.activeFilterCount;
    final rootTotalAsync = ref.watch(twicDatabaseTotalGamesProvider);

    useActiveDatabaseWorkspacePasteDispatcher(
      context: context,
      ref: ref,
      tabId: tabId,
      onPaste:
          (_) =>
              showDesktopToast(context, 'ChessEver is read-only.', error: true),
    );

    useEffect(() {
      return () => debounce.value?.cancel();
    }, const []);

    void loadMore() {
      if (advancedKey != null) {
        unawaited(
          ref
              .read(databaseGameSearchResultsProvider(advancedKey).notifier)
              .loadNextPage(),
        );
        return;
      }
      final s = ref.read(_twicWorkspaceGamesProvider(gamesQuery));
      if (!s.isLoading && s.hasMore) {
        ref
            .read(_twicWorkspaceGamesProvider(gamesQuery).notifier)
            .loadNextPage();
      }
    }

    useEffect(() {
      void onScroll() {
        final pos = scrollController.position;
        if (pos.pixels >= pos.maxScrollExtent - 240) loadMore();
      }

      scrollController.addListener(onScroll);
      return () => scrollController.removeListener(onScroll);
    }, [scrollController, gamesQuery, advancedKey]);

    final games = paginationState.games;
    // Client-side filters can leave an advanced page shorter than the
    // table; a list that does not scroll would never ask for more.
    // A search filtered here (event, opening, decisive) reads 2,000 games
    // per load; it continues on scroll or on "Search older games", never on
    // its own, so a sparse search cannot chain requests.
    useEffect(() {
      if (advancedKey == null || advanced.filtersOnClient) return null;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!scrollController.hasClients) return;
        final pos = scrollController.position;
        if (pos.pixels >= pos.maxScrollExtent - 240) loadMore();
      });
      return null;
    }, [games.length, advancedKey]);
    useEffect(() {
      if (games.isEmpty) {
        selectedId.value = null;
      } else if (selectedId.value == null ||
          !games.any((g) => g.gameId == selectedId.value)) {
        selectedId.value = games.first.gameId;
      }
      return null;
    }, [games]);

    useEffect(() {
      _requestDatabaseWorkspaceFocusAfterFrame(shortcutsFocusNode);
      return null;
    }, const []);

    void onSearchChanged(String value) {
      // Typing goes back to searching by name.
      if (advanced.isActive && value.trim().isNotEmpty) {
        setDatabaseGameSearch(ref.read, tabId, DatabaseGameSearch.empty);
      }
      debounce.value?.cancel();
      debounce.value = Timer(const Duration(milliseconds: 280), () {
        searchQuery.value = value.trim();
      });
    }

    void applyAdvanced(DatabaseGameSearch next) {
      if (next.isActive) {
        debounce.value?.cancel();
        searchController.clear();
        searchQuery.value = '';
      }
      setDatabaseGameSearch(ref.read, tabId, next);
      if (scrollController.hasClients) scrollController.jumpTo(0);
    }

    void showPlayerGames(GamebasePlayer player) => applyAdvanced(
      DatabaseGameSearch(player: DatabaseSearchPlayer.fromGamebase(player)),
    );

    Future<void> openFilters() async {
      final next = await showTwicFilterDialog(
        context: context,
        currentFilter: filter.value,
      );
      if (next != null) {
        filter.value = next;
      }
    }

    final listGames = advancedKey != null ? games : null;

    final selected = games.firstWhereOrNull(
      (g) => g.gameId == selectedId.value,
    );
    final selectedPreview = _watchTwicPreviewGame(ref, selected);
    final selectedPreviewGame = selectedPreview.game;
    final selectedPlyCount = selectedPreviewGame?.mainline.length ?? 0;
    final visibleIds = games.map((game) => game.gameId).toList(growable: false);
    final clampedSelectedIds = LibraryMultiSelect.clampToRows(
      selectedIds.value,
      visibleIds,
    );

    useEffect(() {
      plyIndex.value = 0;
      return null;
    }, [selectedId.value, selectedPlyCount]);

    bool setSelectedTwicPly(int next) {
      // Stepping through a TWIC game is interactive preview navigation.
      if (!admitDesktopAction(
        ProviderScope.containerOf(context, listen: false),
        _twicAccessContext.copyWith(action: DesktopAction.previewNavigate),
        surface: 'twic_preview_navigate',
      )) {
        return true;
      }
      final clamped = _clampLibraryPreviewPly(selectedPreviewGame, next);
      if (clamped == plyIndex.value) return true;
      plyIndex.value = clamped;
      _playLibraryPreviewSfxForPly(ref, selectedPreviewGame, clamped);
      _requestDatabaseWorkspaceFocus(shortcutsFocusNode);
      return true;
    }

    bool selectTwicIndex(int index) {
      if (games.isEmpty) return false;
      final nextIndex = index.clamp(0, games.length - 1).toInt();
      selectedId.value = games[nextIndex].gameId;
      selectionAnchor.value = nextIndex;
      selectionExtent.value = nextIndex;
      if (selectedIds.value.isNotEmpty) {
        selectedIds.value = <String>{};
      }
      _requestDatabaseWorkspaceFocus(shortcutsFocusNode);
      _scrollDatabaseWorkspaceListToIndex(
        scrollController,
        nextIndex,
        _kDatabaseWorkspaceTwicRowExtent,
      );
      return true;
    }

    bool rangeSelectTwicIndex(int index) {
      final next = _rangeSelectLibraryRows(
        rowIds: visibleIds,
        selectedIds: selectedIds.value,
        anchor: selectionAnchor.value,
        index: index,
      );
      if (next == null) return false;
      selectedIds.value = next.selectedIds;
      selectionAnchor.value = next.anchor;
      selectionExtent.value = next.extent;
      selectedId.value = visibleIds[next.extent];
      _requestDatabaseWorkspaceFocus(shortcutsFocusNode);
      _scrollDatabaseWorkspaceListToIndex(
        scrollController,
        next.extent,
        _kDatabaseWorkspaceTwicRowExtent,
      );
      return true;
    }

    bool extendTwicSelection(int delta) {
      final next = LibraryMultiSelect.nextExtent(
        rowIds: visibleIds,
        extent: selectionExtent.value ?? selectionAnchor.value,
        delta: delta,
      );
      return next == null ? false : rangeSelectTwicIndex(next);
    }

    bool moveTwicSelection(int delta) {
      if (games.isEmpty) return false;
      final currentIndex = games.indexWhere(
        (g) => g.gameId == selectedId.value,
      );
      return selectTwicIndex((currentIndex < 0 ? 0 : currentIndex) + delta);
    }

    bool stepSelectedTwicPly(int delta) {
      final current = selected;
      if (current == null) return false;
      return setSelectedTwicPly(plyIndex.value + delta);
    }

    bool openSelectedTwic() {
      final current = selected;
      if (current == null) return false;
      openBoardGameTab(
        ref,
        _buildTwicBoardArgs(
          ref,
          current,
          initialFen: _initialFenForPreviewPly(
            selectedPreviewGame,
            plyIndex.value,
          ),
          listGames: listGames,
        ),
      );
      return true;
    }

    final totalCount = rootTotalAsync.valueOrNull;
    final subtitle =
        advancedKey != null
            ? (paginationState.isLoading && games.isEmpty
                ? 'Searching…'
                : '${formatCompactCount(games.length)}'
                    '${paginationState.hasMore ? '+' : ''} '
                    'game${games.length == 1 && !paginationState.hasMore ? '' : 's'} found'
                    '${paginationState.totalCountIsEstimate ? ' in the newest 6,000 · add years to look further back' : ''}')
            : totalCount == null
            ? (paginationState.isLoading && games.isEmpty
                ? 'Loading games…'
                : 'System database')
            : '${formatCompactCount(totalCount)} games';
    // The end of an advanced list: Retry after a failed page, or a button
    // for the next batch of a search filtered here.
    final Widget? advancedEndRow =
        advancedKey == null || paginationState.isLoading
            ? null
            : paginationState.error != null
            ? Center(
              child: DesktopToolbarPillButton(
                label: 'Retry',
                icon: Icons.refresh_rounded,
                onPress:
                    () => unawaited(
                      ref
                          .read(
                            databaseGameSearchResultsProvider(
                              advancedKey,
                            ).notifier,
                          )
                          .retry(),
                    ),
              ),
            )
            : paginationState.hasMore && advanced.filtersOnClient
            ? Center(
              child: DesktopToolbarPillButton(
                key: const ValueKey('database-search-older'),
                label: 'Search older games',
                icon: Icons.history_rounded,
                onPress: loadMore,
              ),
            )
            : null;
    final advancedButton = DatabaseAdvancedSearchButton(
      search: advanced,
      onApply: applyAdvanced,
    );

    // The header's Filters button, also shown in the bar the header folds
    // into. Same pill as Advanced beside it.
    final filtersButton = DesktopToolbarPillButton(
      label: filterCount == 0 ? 'Filters' : 'Filters · $filterCount',
      icon: Icons.tune_rounded,
      tone:
          filterCount == 0
              ? DesktopToolbarPillTone.neutral
              : DesktopToolbarPillTone.primary,
      tooltip:
          filterCount == 0
              ? 'Filter this database'
              : '$filterCount filter${filterCount == 1 ? '' : 's'} active',
      onPress: () => unawaited(openFilters()),
    );

    void copySelectedTwic() {
      if (!admitDesktopAction(
        ProviderScope.containerOf(context, listen: false),
        _twicAccessContext.copyWith(action: DesktopAction.copy),
        surface: 'twic_copy',
      )) {
        return;
      }
      final copyGames = _selectedTwicGamesForCopy(
        games: games,
        selectedIds: clampedSelectedIds,
        selectedId: selectedId.value,
      );
      unawaited(
        copyDesktopGamesAsResolvedPgn(
          context: context,
          ref: ref,
          games: copyGames,
        ),
      );
    }

    return _databaseWorkspaceClipboardShortcuts(
      onCopy: copySelectedTwic,
      child: Focus(
        focusNode: shortcutsFocusNode,
        canRequestFocus: true,
        onKeyEvent:
            (_, event) => _handleDatabaseWorkspaceTableKey(
              event,
              {
                LogicalKeyboardKey.arrowDown: () => moveTwicSelection(1),
                LogicalKeyboardKey.arrowUp: () => moveTwicSelection(-1),
                LogicalKeyboardKey.arrowLeft: () => stepSelectedTwicPly(-1),
                LogicalKeyboardKey.arrowRight: () => stepSelectedTwicPly(1),
                LogicalKeyboardKey.home: () => selectTwicIndex(0),
                LogicalKeyboardKey.end: () => selectTwicIndex(games.length - 1),
                LogicalKeyboardKey.enter: openSelectedTwic,
                LogicalKeyboardKey.numpadEnter: openSelectedTwic,
              },
              shiftActions: {
                LogicalKeyboardKey.arrowUp: () => extendTwicSelection(-1),
                LogicalKeyboardKey.arrowDown: () => extendTwicSelection(1),
                LogicalKeyboardKey.arrowLeft: () => setSelectedTwicPly(0),
                LogicalKeyboardKey.arrowRight:
                    () => setSelectedTwicPly(selectedPlyCount),
              },
            ),
        child: CollapsingHeaderLayout(
          collapsedBar: CollapsedHeaderBar(
            title: 'ChessEver',
            leading: const _DatabaseIconWell(
              kind: _DatabaseBoardIconKind.twic,
              size: 26,
            ),
            searchFocus: searchFocusNode,
            searchTooltip: 'Search this database',
            trailing: [advanced.isActive ? advancedButton : filtersButton],
          ),
          header: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _DatabaseWorkspaceTop(
                header:
                    (controls) => _DatabaseWorkspaceHeader(
                      controls: controls,
                      kind: _DatabaseBoardIconKind.twic,
                      title: 'ChessEver',
                      subtitle: subtitle,
                      badge: 'System database',
                    ),
                toolbar: _DatabaseWorkspaceToolbar(
                  controller: searchController,
                  focusNode: searchFocusNode,
                  hintText: 'Players, events, openings, ECO',
                  searchMaxWidth: kDatabaseSearchFieldWidth,
                  onSearchChanged: onSearchChanged,
                  onSearchClear: () {
                    debounce.value?.cancel();
                    searchQuery.value = '';
                  },
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      advancedButton,
                      if (!advanced.isActive) ...[
                        const SizedBox(width: 8),
                        filtersButton,
                      ],
                    ],
                  ),
                ),
              ),
              if (advanced.isActive)
                DatabaseGameSearchSummary(
                  search: advanced,
                  onChanged: applyAdvanced,
                  onNamesResolved:
                      (next) => setDatabaseGameSearch(ref.read, tabId, next),
                  score:
                      advanced.hasOpponent
                          ? databaseSearchScore(advanced.player!.id, games)
                          : null,
                  scoreIsPartial: paginationState.hasMore,
                  showVariants: databaseSearchHasVariants(
                    advanced,
                    loadedState,
                  ),
                )
              else if (searchQuery.value.isNotEmpty)
                DatabasePlayerChips(
                  query: searchQuery.value,
                  onSelect: showPlayerGames,
                ),
            ],
          ),
          body:
              advancedKey != null &&
                      games.isEmpty &&
                      !paginationState.isLoading &&
                      (!paginationState.hasMore ||
                          paginationState.error != null)
                  ? _DatabaseSearchEmpty(
                    error: paginationState.error != null,
                    onRetry:
                        () => unawaited(
                          ref
                              .read(
                                databaseGameSearchResultsProvider(
                                  advancedKey,
                                ).notifier,
                              )
                              .retry(),
                        ),
                  )
                  : _TwicGamesTable(
                    state: paginationState,
                    endRow: advancedEndRow,
                    scrollController: scrollController,
                    selectedGameId: selectedId.value,
                    selectedGameIds: clampedSelectedIds,
                    onRangeSelect: rangeSelectTwicIndex,
                    onTapGame: (game) {
                      final index = games.indexWhere(
                        (row) => row.gameId == game.gameId,
                      );
                      if (index >= 0) selectTwicIndex(index);
                    },
                    onOpenGame:
                        (game) => openBoardGameTab(
                          ref,
                          _buildTwicBoardArgs(ref, game, listGames: listGames),
                        ),
                    onContextMenuGame:
                        (game, position) => unawaited(
                          _showTwicGameContextMenu(
                            context: context,
                            ref: ref,
                            position: position,
                            game: game,
                            listGames: listGames,
                          ),
                        ),
                  ),
        ),
      ),
    );
  }
}

/// An advanced search with no games, or whose first page failed.
class _DatabaseSearchEmpty extends StatelessWidget {
  const _DatabaseSearchEmpty({required this.error, required this.onRetry});

  final bool error;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            error ? 'The games could not be loaded' : 'No games found',
            style: TextStyle(
              color: context.chessColors.foreground,
              fontSize: 14,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            error
                ? 'Check your connection and try again.'
                : 'Remove a filter to see more games.',
            style: TextStyle(color: context.chessColors.muted, fontSize: 12),
          ),
          if (error) ...[
            const SizedBox(height: 14),
            DesktopToolbarPillButton(
              label: 'Retry',
              icon: Icons.refresh_rounded,
              onPress: onRetry,
            ),
          ],
        ],
      ),
    );
  }
}

class _DatabaseWorkspaceHeader extends StatelessWidget {
  const _DatabaseWorkspaceHeader({
    required this.title,
    required this.subtitle,
    required this.badge,
    this.trailing,
    this.icon = Icons.table_chart_outlined,
    this.kind,
    this.controls,
  });

  final String title;
  final String subtitle;
  final String badge;
  final Widget? trailing;
  final IconData icon;

  /// Shows the icon this database has in Library Home, instead of [icon].
  final _DatabaseBoardIconKind? kind;

  /// The search row, when it shares the title's line.
  final Widget? controls;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: PageGrid.sides(context, top: 16, bottom: 14, phone: 20),
      child: Row(
        children: [
          if (kind case final kind?)
            _DatabaseIconWell(kind: kind)
          else
            Container(
              width: 36,
              height: 36,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: context.chessColors.accent.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: context.chessColors.accent.withValues(alpha: 0.35),
                ),
              ),
              child: Icon(icon, color: context.chessColors.accent, size: 18),
            ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: context.chessColors.foreground,
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    if (kind == null) ...[
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: context.chessColors.panel,
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(
                            color: context.chessColors.divider,
                          ),
                        ),
                        child: Text(
                          badge,
                          style: TextStyle(
                            color: context.chessColors.secondary,
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 3),
                Text(
                  // A database says what it is in the line below its name.
                  kind == null || subtitle == badge
                      ? subtitle
                      : '$subtitle · $badge',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: context.chessColors.metadata,
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
          if (controls != null) ...[const SizedBox(width: 20), controls!],
          if (trailing != null) ...[const SizedBox(width: 12), trailing!],
        ],
      ),
    );
  }
}

/// The width from which the search row shares the title's line.
const double _kDatabaseWorkspaceOneRowWidth = 900.0;

/// A database's title and search: one row where there is room, two where
/// there is not.
class _DatabaseWorkspaceTop extends StatelessWidget {
  const _DatabaseWorkspaceTop({required this.header, required this.toolbar});

  final Widget Function(Widget? controls) header;
  final _DatabaseWorkspaceToolbar toolbar;

  @override
  Widget build(BuildContext context) => BucketedLayoutBuilder<bool>(
    bucket:
        (constraints) => constraints.maxWidth >= _kDatabaseWorkspaceOneRowWidth,
    builder:
        (context, oneRow) =>
            oneRow
                ? header(toolbar.inline())
                : Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [header(null), toolbar],
                ),
  );
}

class _DatabaseWorkspaceToolbar extends StatelessWidget {
  const _DatabaseWorkspaceToolbar({
    required this.controller,
    required this.hintText,
    required this.onSearchChanged,
    required this.onSearchClear,
    this.trailing,
    this.focusNode,
    this.searchMaxWidth,
  });

  final TextEditingController controller;
  final String hintText;
  final ValueChanged<String> onSearchChanged;
  final VoidCallback onSearchClear;
  final Widget? trailing;

  /// The search field's focus, so a folded header's bar can bring it back.
  final FocusNode? focusNode;

  /// With a width, the field keeps it and the controls follow it on the
  /// left instead of the field filling the row.
  final double? searchMaxWidth;

  Widget _field() => DesktopSearchField(
    controller: controller,
    focusNode: focusNode,
    hintText: hintText,
    onChanged: onSearchChanged,
    onClear: onSearchClear,
  );

  /// The same controls without the row's own padding, for the title's line.
  Widget inline() => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      SizedBox(width: kDatabaseSearchFieldWidth, child: _field()),
      if (trailing != null) ...[const SizedBox(width: 12), trailing!],
    ],
  );

  @override
  Widget build(BuildContext context) {
    final field = _field();
    final maxWidth = searchMaxWidth;
    return Padding(
      padding: PageGrid.sides(context, top: 12, bottom: 10, phone: 20),
      child: Row(
        children: [
          if (maxWidth == null)
            Expanded(child: field)
          else
            Flexible(
              child: ConstrainedBox(
                constraints: BoxConstraints(maxWidth: maxWidth),
                child: field,
              ),
            ),
          if (trailing != null) ...[const SizedBox(width: 12), trailing!],
          if (maxWidth != null) const Spacer(),
        ],
      ),
    );
  }
}

/// The icon a database has in Library Home, in a tinted well: in the
/// header, and smaller in the bar the header folds into.
class _DatabaseIconWell extends StatelessWidget {
  const _DatabaseIconWell({required this.kind, this.size = 36});

  final _DatabaseBoardIconKind kind;
  final double size;

  @override
  Widget build(BuildContext context) {
    final chrome = _LibraryKindChrome.forKind(kind, context.chessColors);
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: chrome.wellFill,
        borderRadius: BorderRadius.circular(size * 0.22),
        border: Border.all(color: chrome.wellBorder),
      ),
      child: _DatabaseBoardIcon(
        kind: kind,
        color: chrome.accent,
        size: size * 0.56,
      ),
    );
  }
}

/// Shared row decoration for every desktop library database table
/// (`_GamesTableRow`, `_DatabaseSavedGameRow`, `_TwicTableRow`).
///
/// A selected row gets a 3px [colors.accent] left accent bar plus a tint;
/// unselected/hover rows carry the same-width transparent left border so the
/// row content never shifts horizontally when selection moves. This is the
/// visible "selected row" indicator for the library page tables.
// librarySelectedRowDecoration now lives in library_table_row_style.dart and is
// re-exported above so existing call-sites and tests keep resolving it here.

class _DatabaseSavedGamesTable extends HookWidget {
  const _DatabaseSavedGamesTable({
    required this.rows,
    required this.sort,
    required this.selectedId,
    this.selectedIds,
    required this.scrollController,
    required this.onSortChange,
    required this.onSelect,
    required this.onOpen,
    this.onRangeSelect,
    this.canWrite = false,
    this.onContextMenuSelect,
    this.onGameAction,
    this.columns = _defaultGamesTableColumns,
    this.fitToWidth = false,
  });

  /// Fits the columns to the table's width: the least needed ones are left
  /// out as it narrows and the player columns take up the slack, so a table
  /// beside a board never runs off its edge. It stops once the user sizes,
  /// hides or moves a column by hand; from then on the layout is theirs.
  final bool fitToWidth;

  /// The columns this table opens with, in order. A surface whose rows were
  /// never saved by the user leaves "Saved" out.
  final List<_GamesTableColumn> columns;

  final List<SavedAnalysis> rows;
  final _SortConfig sort;
  final String? selectedId;
  final Set<String>? selectedIds;
  final ScrollController scrollController;
  final ValueChanged<_SortConfig> onSortChange;
  final ValueChanged<SavedAnalysis> onSelect;
  final ValueChanged<SavedAnalysis> onOpen;
  final ValueChanged<int>? onRangeSelect;

  /// `true` when the database these rows belong to accepts writes — a followed
  /// (subscribed) book is read-only, so its row menu keeps Paste/Delete disabled.
  final bool canWrite;

  /// Called when a row's context menu opens, so the surface can select the row
  /// while preserving an existing multi-selection.
  final ValueChanged<SavedAnalysis>? onContextMenuSelect;

  /// Dispatches a cloud game row action (Game info, Copy PGN, Paste games,
  /// Save To Cloud, Delete game). `null` disables right-click on the rows.
  final void Function(SavedAnalysis analysis, LibraryGameAction action)?
  onGameAction;

  @override
  Widget build(BuildContext context) {
    final columnFlexes = useState(const _GamesTableColumnFlexes());
    final columnOrder = useState(columns);
    final userArranged = useState(false);
    return Padding(
      padding: PageGrid.sides(context, top: 4, bottom: 20, phone: 20),
      child: Container(
        decoration: BoxDecoration(
          color: context.chessColors.panel,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: context.chessColors.divider),
        ),
        clipBehavior: Clip.antiAlias,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final fitted =
                fitToWidth && !userArranged.value
                    ? _fitGamesTableColumns(columns, constraints.maxWidth)
                    : null;
            final flexes = fitted?.flexes ?? columnFlexes.value;
            final order = fitted?.order ?? columnOrder.value;
            // The first change by hand starts from what is on screen.
            void arrange({
              _GamesTableColumnFlexes? nextFlexes,
              List<_GamesTableColumn>? nextOrder,
            }) {
              columnFlexes.value = nextFlexes ?? flexes;
              columnOrder.value = nextOrder ?? order;
              userArranged.value = true;
            }

            return Column(
              children: [
                _GamesTableHeader(
                  sort: sort,
                  onSortChange: onSortChange,
                  columnFlexes: flexes,
                  columnOrder: order,
                  leadingInset: fitToWidth ? _kGamesTableRowBarWidth : 0,
                  onColumnFlexesChanged: (next) => arrange(nextFlexes: next),
                  onColumnOrderChanged: (next) => arrange(nextOrder: next),
                ),
                Divider(height: 1, color: context.chessColors.divider),
                Expanded(
                  child: ListView.builder(
                    controller: scrollController,
                    physics: const DesktopScrollPhysics(),
                    padding: EdgeInsets.zero,
                    itemExtent: _kDatabaseWorkspaceSavedRowExtent,
                    itemCount: rows.length,
                    itemBuilder:
                        (context, i) => _DatabaseSavedGameRow(
                          key: libraryDatabaseSavedRowKey(rows[i].id),
                          index: i + 1,
                          analysis: rows[i],
                          selected:
                              (selectedIds?.contains(rows[i].id) ?? false) ||
                              rows[i].id == selectedId,
                          columnFlexes: flexes,
                          columnOrder: order,
                          onRangeSelect:
                              onRangeSelect == null
                                  ? null
                                  : () => onRangeSelect!(i),
                          onSelect: () => onSelect(rows[i]),
                          onOpen: () => onOpen(rows[i]),
                          canWrite: canWrite,
                          onGameAction:
                              onGameAction == null
                                  ? null
                                  : (action) => onGameAction!(rows[i], action),
                          onContextMenuOpening:
                              onContextMenuSelect == null
                                  ? null
                                  : () => onContextMenuSelect!(rows[i]),
                        ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// The selection bar every row starts with.
const _kGamesTableRowBarWidth = 3.0;

/// A row's side padding and selection bar, and the gap after each column.
const _kGamesTableChromeWidth = 22.0 + _kGamesTableRowBarWidth;
const _kGamesTableColumnGap = 10.0;

/// A player column narrower than this drops a lesser column instead.
const _kGamesTableFitPlayerWidth = 104.0;

/// A player column narrower than this drops "Saved" first: when the reader
/// saved a game matters less than who played it.
const _kGamesTableNamePlayerWidth = 150.0;

/// Room for a long name with its flag and title. Past this the event name
/// takes the spare width.
const _kGamesTableRoomyPlayerWidth = 236.0;
const _kGamesTableEventMaxWidth = 640.0;

/// What a narrowing table gives up after "Saved", first to last. Number,
/// players and result always stay.
const _gamesTableFitDropOrder = <List<_GamesTableColumn>>[
  [_GamesTableColumn.event],
  [_GamesTableColumn.whiteElo, _GamesTableColumn.blackElo],
  [_GamesTableColumn.date],
  [_GamesTableColumn.eco],
];

/// [columns] as they fit into [width]: which stay, and how wide the two
/// player columns and the event are so the row ends at the table's edge.
({List<_GamesTableColumn> order, _GamesTableColumnFlexes flexes})
_fitGamesTableColumns(List<_GamesTableColumn> columns, double width) {
  const base = _GamesTableColumnFlexes();
  bool isPlayer(_GamesTableColumn column) =>
      column == _GamesTableColumn.white || column == _GamesTableColumn.black;
  // Everything but the player columns, which are sized last.
  double fixedWidth(List<_GamesTableColumn> order) {
    var total = _kGamesTableChromeWidth;
    for (final column in order) {
      total += _kGamesTableColumnGap;
      if (!isPlayer(column)) total += base.widthFor(column);
    }
    return total;
  }

  final order = List<_GamesTableColumn>.of(columns);
  int players() => order.where(isPlayer).length;
  bool fits(double playerWidth) =>
      fixedWidth(order) + players() * playerWidth <= width;
  if (!fits(_kGamesTableNamePlayerWidth)) {
    order.remove(_GamesTableColumn.saved);
  }
  for (final dropped in _gamesTableFitDropOrder) {
    if (fits(_kGamesTableFitPlayerWidth)) break;
    order.removeWhere(dropped.contains);
  }
  final count = players();
  if (count == 0 || !width.isFinite) return (order: order, flexes: base);
  final spare = width - fixedWidth(order);
  final playerWidth =
      order.contains(_GamesTableColumn.event)
          ? math.min(spare / count, _kGamesTableRoomyPlayerWidth)
          : spare / count;
  return (
    order: order,
    // copyWith keeps each column between its own limits.
    flexes: base.copyWith(
      white: playerWidth,
      black: playerWidth,
      event: base.event + spare - playerWidth * count,
    ),
  );
}

/// The fit rule, for tests: the column names that stay at [width] and the
/// width each player column gets.
@visibleForTesting
({List<String> columns, double playerWidth}) libraryReadOnlyGamesFit(
  double width,
) {
  final fit = _fitGamesTableColumns(_readOnlyGamesTableColumns, width);
  return (
    columns: [for (final column in fit.order) column.name],
    playerWidth: fit.flexes.white,
  );
}

class _DatabaseSavedGameRow extends StatefulWidget {
  const _DatabaseSavedGameRow({
    super.key,
    required this.index,
    required this.analysis,
    required this.selected,
    this.columnFlexes = const _GamesTableColumnFlexes(),
    this.columnOrder = _defaultGamesTableColumns,
    this.onRangeSelect,
    required this.onSelect,
    required this.onOpen,
    this.canWrite = false,
    this.onContextMenuOpening,
    this.onGameAction,
  });

  final int index;
  final SavedAnalysis analysis;
  final bool selected;
  final _GamesTableColumnFlexes columnFlexes;
  final List<_GamesTableColumn> columnOrder;
  final VoidCallback? onRangeSelect;
  final VoidCallback onSelect;
  final VoidCallback onOpen;

  /// Write capability of the database these rows belong to. Disables Paste and
  /// Delete in the row menu for a followed (read-only) book.
  final bool canWrite;

  /// Invoked just before the row menu opens so the surface can select this row
  /// without discarding an existing multi-selection.
  final VoidCallback? onContextMenuOpening;

  /// Dispatches the chosen cloud row action. `null` disables right-click.
  final ValueChanged<LibraryGameAction>? onGameAction;

  @override
  State<_DatabaseSavedGameRow> createState() => _DatabaseSavedGameRowState();
}

class _DatabaseSavedGameRowState extends State<_DatabaseSavedGameRow>
    with DeferredPointerStateMixin<_DatabaseSavedGameRow> {
  bool _hovered = false;
  bool _suppressNextTap = false;

  @override
  Widget build(BuildContext context) {
    final a = widget.analysis;
    final meta = a.chessGame.metadata;
    String s(String key) => (meta[key]?.toString() ?? '').trim();

    final whiteName = s('White').isNotEmpty ? s('White') : (a.whiteName ?? '');
    final blackName = s('Black').isNotEmpty ? s('Black') : (a.blackName ?? '');
    final whiteFed =
        s('WhiteFederation').isNotEmpty ? s('WhiteFederation') : s('WhiteFed');
    final blackFed =
        s('BlackFederation').isNotEmpty ? s('BlackFederation') : s('BlackFed');
    int? fideId(String key) {
      final value = int.tryParse(s(key)) ?? 0;
      return value > 0 ? value : null;
    }

    final whiteTitle = s('WhiteTitle');
    final blackTitle = s('BlackTitle');
    final whiteRating = s('WhiteElo');
    final blackRating = s('BlackElo');
    final whiteFideId = fideId('WhiteFideId');
    final blackFideId = fideId('BlackFideId');
    final event = desktopTableDisplayValue(s('Event'));
    final round = desktopTableDisplayValue(s('Round'));
    final eco = s('ECO');
    final result = s('Result');
    // The same day.month.year as the Date column beside it.
    final saved = _displayGameDate(
      _formatSavedDate(a.updatedAt).replaceAll('-', '.'),
    );
    final named = [whiteName, blackName].any((name) => !{'', '?'}.contains(name));
    final eventLine =
        round.isNotEmpty && round != '?'
            ? (event.isEmpty ? 'Round $round' : '$event · R$round')
            : event.isEmpty && !named
            ? savedGameTitle(a.chessGame)
            : event;

    Widget cell(_GamesTableColumn column) {
      return SizedBox(
        width: widget.columnFlexes.widthFor(column),
        child: switch (column) {
          _GamesTableColumn.number => Text(
            widget.index.toString(),
            textAlign: TextAlign.right,
            style: TextStyle(
              color: context.chessColors.metadata,
              fontSize: 11,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
          _GamesTableColumn.white => _PlayerCell(
            name: whiteName,
            federation: whiteFed,
            fideId: whiteFideId,
            title: whiteTitle,
            abbreviate: false,
          ),
          _GamesTableColumn.whiteElo => _RatingCell(rating: whiteRating),
          _GamesTableColumn.result => _ResultPill(result: result),
          _GamesTableColumn.black => _PlayerCell(
            name: blackName,
            federation: blackFed,
            fideId: blackFideId,
            title: blackTitle,
            abbreviate: false,
          ),
          _GamesTableColumn.blackElo => _RatingCell(rating: blackRating),
          _GamesTableColumn.event => Text(
            eventLine,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: context.chessColors.secondary,
              fontSize: 12,
            ),
          ),
          _GamesTableColumn.eco => _EcoCell(eco: eco),
          _GamesTableColumn.date => Text(
            _displayGameDate(s('Date')),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: context.chessColors.secondary,
              fontSize: 11,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
          _GamesTableColumn.saved => Text(
            saved,
            textAlign: TextAlign.right,
            style: TextStyle(
              color: context.chessColors.metadata,
              fontSize: 11,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
        },
      );
    }

    final onGameAction = widget.onGameAction;
    final row = ClickCursor(
      child: MouseRegion(
        onEnter: (_) => setStateAfterPointerEvent(() => _hovered = true),
        onExit: (_) => setStateAfterPointerEvent(() => _hovered = false),
        child: Listener(
          behavior: HitTestBehavior.opaque,
          onPointerDown: (event) {
            if (event.buttons & kPrimaryMouseButton == 0) return;
            if (HardwareKeyboard.instance.isShiftPressed &&
                widget.onRangeSelect != null) {
              widget.onRangeSelect!();
              _suppressNextTap = true;
            }
          },
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () {
              if (_suppressNextTap) {
                _suppressNextTap = false;
                return;
              }
              widget.onSelect();
            },
            onDoubleTap: widget.onOpen,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 100),
              curve: _kLibraryHoverColorCurve,
              decoration: librarySelectedRowDecoration(
                context,
                selected: widget.selected,
                hovered: _hovered,
              ),
              padding: const EdgeInsets.fromLTRB(8, 10, 14, 10),
              child: Row(
                children: [
                  for (final column in widget.columnOrder) ...[
                    cell(column),
                    const SizedBox(width: 10),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
    if (onGameAction == null) return row;
    // Right-click menu for a row in a cloud database. The row's own tap and
    // double-tap gestures keep primary-button ownership.
    return LibraryCloudGameRowMenu(
      writable: widget.canWrite,
      onContextMenuOpening: widget.onContextMenuOpening,
      onAction: onGameAction,
      child: row,
    );
  }
}

ChessGame _previewChessGameFromLocalGame(LocalChessGame localGame) {
  final parsed = _previewChessGameFromPgn(
    id: localGame.id,
    pgn: localGame.rawPgn,
    fallbackFen: localGame.game.startingFen,
    metadata: localGame.game.metadata,
  );
  return parsed ?? localGame.game;
}

ChessGame? _previewChessGameFromTourGame(GamesTourModel game) {
  return _previewChessGameFromPgn(
    id: game.gameId,
    pgn: game.pgn,
    fallbackFen: game.fen,
    metadata: {
      'White': game.whitePlayer.name,
      'Black': game.blackPlayer.name,
      'WhiteElo': game.whitePlayer.rating,
      'BlackElo': game.blackPlayer.rating,
      'WhiteTitle': game.whitePlayer.title,
      'BlackTitle': game.blackPlayer.title,
      'WhiteFederation': game.whitePlayer.federation,
      'BlackFederation': game.blackPlayer.federation,
      'Event': game.openingName ?? '',
      'ECO': game.eco ?? '',
      'Result': game.effectiveGameStatus.displayText,
    },
  );
}

String? _initialFenForPreviewPly(ChessGame? game, int ply) {
  if (game == null) return null;
  final mainline = game.mainline;
  if (mainline.isEmpty || ply <= 0) return game.startingFen;
  final index = (ply - 1).clamp(0, mainline.length - 1).toInt();
  return mainline[index].fen;
}

int _clampLibraryPreviewPly(ChessGame? game, int ply) {
  if (game == null || game.mainline.isEmpty) return 0;
  return ply.clamp(0, game.mainline.length).toInt();
}

void _playLibraryPreviewSfxForPly(WidgetRef ref, ChessGame? game, int ply) {
  if (game == null || ply <= 0) return;
  final index = ply - 1;
  if (index < 0 || index >= game.mainline.length) return;
  final settings = ref.read(boardSettingsProviderNew).valueOrNull;
  if (settings?.soundEnabled ?? true) {
    AudioPlayerService.instance.playSfxForSan(game.mainline[index].san);
  }
}

ChessGame? _previewChessGameFromPgn({
  required String id,
  required String? pgn,
  required String? fallbackFen,
  required Map<String, dynamic> metadata,
}) {
  final rawPgn = pgn?.trim();
  if (rawPgn != null && rawPgn.isNotEmpty) {
    try {
      final parsed = ChessGame.fromPgn(id, rawPgn);
      final fallback = _validPreviewFen(fallbackFen);
      if (parsed.mainline.isNotEmpty ||
          fallback == null ||
          fallback == parsed.startingFen) {
        return parsed;
      }
      return ChessGame(
        gameId: id,
        startingFen: fallback,
        metadata: parsed.metadata,
        mainline: const [],
      );
    } catch (_) {
      // Fall back to the advertised FEN below. Some Gamebase rows only carry
      // headers until the full PGN is fetched for the board tab.
    }
  }

  final fen = _validPreviewFen(fallbackFen);
  if (fen == null) return null;
  return ChessGame(
    gameId: id,
    startingFen: fen,
    metadata: metadata,
    mainline: const [],
  );
}

String? _validPreviewFen(String? fen) {
  final trimmed = fen?.trim();
  if (trimmed == null || trimmed.isEmpty || !_isPreviewFenValid(trimmed)) {
    return null;
  }
  return trimmed;
}

bool _isPreviewFenValid(String fen) {
  try {
    Setup.parseFen(fen);
    return true;
  } catch (_) {
    return false;
  }
}

class _SavedAnalysisPreviewPanel extends ConsumerWidget {
  const _SavedAnalysisPreviewPanel({
    required this.analysis,
    required this.onOpen,
    required this.onPlyChanged,
    this.plyIndex = 0,
  });

  final SavedAnalysis? analysis;
  final VoidCallback? onOpen;
  final ValueChanged<int> onPlyChanged;

  /// Ply offset into the mainline (0 = starting position, 1 = after first
  /// move, etc.). Driven by the parent's left/right arrow shortcuts.
  final int plyIndex;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final a = analysis;
    if (a == null) return const _EmptyDatabasePreview();
    return _LibraryChessGamePreviewPanel(
      game: a.chessGame,
      plyIndex: plyIndex,
      title: a.title,
      onOpen: onOpen,
      onPlyChanged: onPlyChanged,
    );
  }
}

class _LocalPreviewPanel extends StatelessWidget {
  const _LocalPreviewPanel({
    required this.game,
    required this.previewGame,
    required this.plyIndex,
    required this.onPlyChanged,
    required this.onOpen,
  });

  final LocalChessGame? game;
  final ChessGame? previewGame;
  final int plyIndex;
  final ValueChanged<int> onPlyChanged;
  final VoidCallback? onOpen;

  @override
  Widget build(BuildContext context) {
    final localGame = game;
    if (localGame == null) return const _EmptyDatabasePreview();
    return _LibraryChessGamePreviewPanel(
      game: previewGame ?? localGame.game,
      plyIndex: plyIndex,
      title: localGame.title,
      onOpen: onOpen,
      onPlyChanged: onPlyChanged,
    );
  }
}

class _TwicPreviewPanel extends StatelessWidget {
  const _TwicPreviewPanel({
    required this.game,
    required this.previewGame,
    required this.isResolvingNotation,
    required this.onOpen,
    required this.onPlyChanged,
    this.plyIndex = 0,
  });

  final GamesTourModel? game;
  final ChessGame? previewGame;
  final bool isResolvingNotation;
  final VoidCallback? onOpen;
  final ValueChanged<int> onPlyChanged;
  final int plyIndex;

  @override
  Widget build(BuildContext context) {
    final g = game;
    if (g == null) return const _EmptyDatabasePreview();
    if (previewGame == null) {
      return Padding(
        padding: const EdgeInsets.all(14),
        child: DesktopGameCard(
          layout: DesktopCardLayout.grid,
          data: GameCardData.fromGamesTourModel(g),
          onTap: onOpen ?? () {},
        ),
      );
    }
    return _LibraryChessGamePreviewPanel(
      game: previewGame!,
      plyIndex: plyIndex,
      title: '${g.whitePlayer.displayName} vs ${g.blackPlayer.displayName}',
      isResolvingNotation: isResolvingNotation,
      onOpen: onOpen,
      onPlyChanged: onPlyChanged,
    );
  }
}

class _LibraryChessGamePreviewPanel extends StatelessWidget {
  const _LibraryChessGamePreviewPanel({
    required this.game,
    required this.plyIndex,
    required this.title,
    required this.onOpen,
    required this.onPlyChanged,
    this.isResolvingNotation = false,
  });

  final ChessGame game;
  final int plyIndex;
  final String title;
  final VoidCallback? onOpen;
  final ValueChanged<int> onPlyChanged;
  final bool isResolvingNotation;

  @override
  Widget build(BuildContext context) {
    final mainline = game.mainline;
    final clampedPly =
        mainline.isEmpty ? 0 : plyIndex.clamp(0, mainline.length).toInt();
    final move = clampedPly == 0 ? null : mainline[clampedPly - 1];
    final fen = move?.fen ?? game.startingFen;
    return _LibraryBoardPreviewPanel(
      fen: fen,
      lastMoveUci: move?.uci,
      ply: clampedPly,
      totalPlies: mainline.length,
      lastSan: move?.san,
      title: title,
      onOpen: onOpen,
      game: game,
      moves: mainline,
      isResolvingNotation: isResolvingNotation,
      onPlyChanged: onPlyChanged,
    );
  }
}

/// Shared board + move readout used by the library table preview panels.
/// Renders a static chessground at [fen], highlights [lastMoveUci] and shows
/// the current ply / total beneath the board.
class _LibraryBoardPreviewPanel extends ConsumerStatefulWidget {
  const _LibraryBoardPreviewPanel({
    required this.fen,
    required this.lastMoveUci,
    required this.ply,
    required this.totalPlies,
    required this.lastSan,
    required this.title,
    required this.onOpen,
    required this.game,
    required this.moves,
    required this.isResolvingNotation,
    required this.onPlyChanged,
  });

  final String fen;
  final String? lastMoveUci;
  final int ply;
  final int totalPlies;
  final String? lastSan;
  final String title;
  final VoidCallback? onOpen;
  final ChessGame game;
  final List<ChessMove> moves;
  final bool isResolvingNotation;
  final ValueChanged<int> onPlyChanged;

  @override
  ConsumerState<_LibraryBoardPreviewPanel> createState() =>
      _LibraryBoardPreviewPanelState();
}

class _LibraryBoardPreviewPanelState
    extends ConsumerState<_LibraryBoardPreviewPanel> {
  /// Same pace as the board's own autoplay.
  static const _autoplayStep = Duration(milliseconds: 700);

  Timer? _autoplay;

  /// The ply the last autoplay step started from. When the next tick finds
  /// the preview still there, the step was refused (an access gate said no),
  /// so autoplay stops instead of asking again every tick.
  int? _autoplayStepFrom;

  bool get _isAutoplaying => _autoplay != null;

  void _toggleAutoplay() {
    if (_isAutoplaying) {
      _stopAutoplay();
      return;
    }
    if (widget.ply >= widget.totalPlies) return;
    _autoplayStepFrom = null;
    setState(() {
      _autoplay = Timer.periodic(_autoplayStep, (_) => _autoplayTick());
    });
  }

  void _autoplayTick() {
    if (!mounted ||
        widget.ply >= widget.totalPlies ||
        _autoplayStepFrom == widget.ply) {
      _stopAutoplay();
      return;
    }
    _autoplayStepFrom = widget.ply;
    widget.onPlyChanged(widget.ply + 1);
  }

  void _stopAutoplay() {
    final timer = _autoplay;
    if (timer == null) return;
    timer.cancel();
    _autoplay = null;
    _autoplayStepFrom = null;
    if (mounted) setState(() {});
  }

  /// A manual step takes over from autoplay.
  void _step(int ply) {
    _stopAutoplay();
    widget.onPlyChanged(ply);
  }

  @override
  void didUpdateWidget(covariant _LibraryBoardPreviewPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.game, widget.game)) {
      _autoplay?.cancel();
      _autoplay = null;
      _autoplayStepFrom = null;
    } else if (_isAutoplaying && widget.ply >= widget.totalPlies) {
      _autoplay?.cancel();
      _autoplay = null;
      _autoplayStepFrom = null;
    }
  }

  @override
  void dispose() {
    _autoplay?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final settings =
        ref.watch(boardSettingsProviderNew).valueOrNull ??
        const BoardSettingsNew();
    final canGoBack = widget.ply > 0;
    final canGoForward = widget.ply < widget.totalPlies;
    final playerLine = _previewPlayerLine(
      widget.game,
      fallbackTitle: widget.title,
    );
    // Built once per build, outside the LayoutBuilder: a resize frame then
    // only re-lays-out the notation and board instead of rebuilding every
    // move token.
    final notation = _LibraryNotationPreview(
      game: widget.game,
      activePly: widget.ply,
      isResolvingNotation: widget.isResolvingNotation,
      layoutMode: NotationLayoutMode.inline,
      useFigurine: settings.useFigurine,
      // Raw PGN mode reaches the preview too; until settings load it shows
      // raw PGN, as the board does.
      rawPgnMode:
          ref.watch(boardSettingsProviderNew).valueOrNull?.rawPgnMode ?? true,
      pieceAssets: settings.pieceAssets,
      onLayoutModeChanged: (_) {},
      onPlyChanged: widget.onPlyChanged,
      onFirst: () => widget.onPlyChanged(0),
      onPrevious: () => widget.onPlyChanged(widget.ply - 1),
      onNext: () => widget.onPlyChanged(widget.ply + 1),
      onLast: () => widget.onPlyChanged(widget.totalPlies),
      canGoBack: canGoBack,
      canGoForward: canGoForward,
    );
    // Double-click opens the game from the header, board or notation, but
    // not from the move controls: a double-tap recognizer above them would
    // hold every click for the double-tap timeout, and a quick double click
    // on "next" would open the game.
    Widget openOnDoubleTap(Widget child) => GestureDetector(
      behavior: HitTestBehavior.opaque,
      onDoubleTap: widget.onOpen,
      child: child,
    );
    final board = _LibraryPreviewBoardWithControls(
      board: openOnDoubleTap(
        _LibraryPreviewBoard(
          fen: widget.fen,
          lastMoveUci: widget.lastMoveUci,
          settings: settings,
        ),
      ),
      controls: BoardMoveNavigationStrip(
        canGoBack: canGoBack,
        canGoForward: canGoForward,
        isPlaying: _isAutoplaying,
        onFirst: () => _step(0),
        onPrevious: () => _step(widget.ply - 1),
        onPlayPause: _toggleAutoplay,
        onNext: () => _step(widget.ply + 1),
        onLast: () => _step(widget.totalPlies),
        firstMoveShortcutLabel: 'Shift+←',
        previousMoveShortcutLabel: '←',
        nextMoveShortcutLabel: '→',
        lastMoveShortcutLabel: 'Shift+→',
      ),
    );
    final notationPane = openOnDoubleTap(notation);
    return Padding(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          openOnDoubleTap(
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _PreviewPlayersHeader(
                  whiteName: playerLine.white,
                  blackName: playerLine.black,
                ),
                const SizedBox(height: 4),
                _PreviewGameMeta(
                  game: widget.game,
                  fallbackTitle: widget.title,
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final sideBySide = constraints.maxWidth >= 560;
                if (!sideBySide) {
                  final notationHeight =
                      constraints.maxHeight < 260
                          ? 96.0
                          : math.min(340.0, constraints.maxHeight * 0.45);
                  return Column(
                    children: [
                      Expanded(child: board),
                      const SizedBox(height: 10),
                      SizedBox(height: notationHeight, child: notationPane),
                    ],
                  );
                }

                final notationWidth = math.min(
                  520.0,
                  math.max(320.0, constraints.maxWidth * 0.52),
                );
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(child: board),
                    const SizedBox(width: 10),
                    SizedBox(width: notationWidth, child: notationPane),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _PreviewPlayerLine {
  const _PreviewPlayerLine({required this.white, required this.black});

  final String white;
  final String black;
}

_PreviewPlayerLine _previewPlayerLine(
  ChessGame game, {
  required String fallbackTitle,
}) {
  final md = game.metadata;
  String s(String key) => (md[key]?.toString() ?? '').trim();
  return _previewPlayerLineFromValues(
    white: s('White'),
    black: s('Black'),
    fallbackTitle: fallbackTitle,
  );
}

_PreviewPlayerLine _previewPlayerLineFromValues({
  required String white,
  required String black,
  required String fallbackTitle,
}) {
  final visibleWhite = desktopTablePlayerValue(white);
  final visibleBlack = desktopTablePlayerValue(black);
  if (visibleWhite.isNotEmpty || visibleBlack.isNotEmpty) {
    return _PreviewPlayerLine(white: visibleWhite, black: visibleBlack);
  }
  final parts = fallbackTitle.split(
    RegExp(r'\s+v(?:s\.?|\.)\s+', caseSensitive: false),
  );
  if (parts.length >= 2) {
    return _PreviewPlayerLine(
      white: desktopTablePlayerValue(parts.first),
      black: desktopTablePlayerValue(parts[1]),
    );
  }
  return const _PreviewPlayerLine(white: '', black: '');
}

@visibleForTesting
({String white, String black}) debugLibraryPreviewPlayerNames({
  required String white,
  required String black,
  required String fallbackTitle,
}) {
  final line = _previewPlayerLineFromValues(
    white: white,
    black: black,
    fallbackTitle: fallbackTitle,
  );
  return (white: line.white, black: line.black);
}

class _PreviewPlayersHeader extends StatelessWidget {
  const _PreviewPlayersHeader({
    required this.whiteName,
    required this.blackName,
  });

  final String whiteName;
  final String blackName;

  @override
  Widget build(BuildContext context) {
    final white = desktopTablePlayerValue(whiteName);
    final black = desktopTablePlayerValue(blackName);
    if (white.isEmpty && black.isEmpty) return const SizedBox.shrink();
    if (white.isEmpty || black.isEmpty) {
      return Center(
        child: _PreviewPlayerName(
          name: white.isNotEmpty ? white : black,
          alignRight: false,
        ),
      );
    }
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Flexible(child: _PreviewPlayerName(name: white, alignRight: true)),
        Padding(
          padding: EdgeInsets.symmetric(horizontal: 10),
          child: Text(
            'vs',
            style: TextStyle(
              color: context.chessColors.muted,
              fontSize: 11,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        Flexible(child: _PreviewPlayerName(name: black, alignRight: false)),
      ],
    );
  }
}

String _previewMetadataTitle(String raw) {
  final value = desktopTableDisplayValue(raw);
  if (value.isEmpty) return '';
  final parts = value.split(
    RegExp(r'\s+v(?:s\.?|\.)\s+', caseSensitive: false),
  );
  if (parts.length >= 2 &&
      desktopTablePlayerValue(parts.first).isEmpty &&
      desktopTablePlayerValue(parts[1]).isEmpty) {
    return '';
  }
  return value;
}

String _previewMetadataLine({
  required String event,
  required String date,
  required String fallbackTitle,
}) {
  final visibleEvent = desktopTableDisplayValue(event);
  final title =
      visibleEvent.isEmpty
          ? _previewMetadataTitle(fallbackTitle)
          : visibleEvent;
  final visibleDate = _displayGameDate(date);
  return <String>[
    if (title.isNotEmpty) title,
    if (visibleDate.isNotEmpty) visibleDate,
  ].join('  ·  ');
}

@visibleForTesting
String debugLibraryPreviewMetadataLine({
  required String event,
  required String date,
  required String fallbackTitle,
}) => _previewMetadataLine(
  event: event,
  date: date,
  fallbackTitle: fallbackTitle,
);

class _PreviewGameMeta extends StatelessWidget {
  const _PreviewGameMeta({required this.game, required this.fallbackTitle});

  final ChessGame game;
  final String fallbackTitle;

  @override
  Widget build(BuildContext context) {
    final md = game.metadata;
    String s(String key) => (md[key]?.toString() ?? '').trim();
    final line = _previewMetadataLine(
      event: s('Event'),
      date: s('Date'),
      fallbackTitle: fallbackTitle,
    );
    if (line.isEmpty) return const SizedBox.shrink();
    return Text(
      line,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      textAlign: TextAlign.center,
      style: TextStyle(
        color: context.chessColors.secondary,
        fontSize: 11,
        fontWeight: FontWeight.w600,
        letterSpacing: 0.05,
      ),
    );
  }
}

class _PreviewPlayerName extends StatelessWidget {
  const _PreviewPlayerName({required this.name, required this.alignRight});

  final String name;
  final bool alignRight;

  @override
  Widget build(BuildContext context) {
    return Text(
      name,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      textAlign: alignRight ? TextAlign.right : TextAlign.left,
      style: TextStyle(
        color: context.chessColors.foreground,
        fontSize: 13,
        fontWeight: FontWeight.w700,
      ),
    );
  }
}

/// The preview board with the move controls directly under it, the strip
/// exactly as wide as the board so the two read as one object.
class _LibraryPreviewBoardWithControls extends StatelessWidget {
  const _LibraryPreviewBoardWithControls({
    required this.board,
    required this.controls,
  });

  static const _controlsHeight = 44.0;
  static const _gap = 8.0;

  final Widget board;
  final Widget controls;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final side = math.max(
          0.0,
          math.min(
            constraints.maxWidth,
            constraints.maxHeight - _controlsHeight - _gap,
          ),
        );
        // Too short for a board and controls: the board alone, as before;
        // the arrow keys still step the game.
        if (side < 120) return board;
        return Center(
          child: SizedBox(
            width: side,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox.square(dimension: side, child: board),
                const SizedBox(height: _gap),
                SizedBox(height: _controlsHeight, child: controls),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _LibraryPreviewBoard extends StatelessWidget {
  const _LibraryPreviewBoard({
    required this.fen,
    required this.lastMoveUci,
    required this.settings,
  });

  final String fen;
  final String? lastMoveUci;
  final BoardSettingsNew settings;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final side = math.min(constraints.maxWidth, constraints.maxHeight);
        const orientation = Side.white;
        return Center(
          child: SizedBox.square(
            dimension: side,
            child: cg.StaticChessboard(
              key: ValueKey<String>(
                'library-preview-board:$fen:${lastMoveUci ?? ''}:$orientation',
              ),
              size: side,
              fen: fen,
              orientation: orientation,
              settings: cg.StaticChessboardSettings.fromBoardSettings(
                cg.ChessboardSettings(
                  enableCoordinates: false,
                  colorScheme: settings.colorScheme,
                  pieceAssets: settings.pieceAssets,
                ),
              ),
              shapes: const <cg.Shape>{},
              lastMove: _uciToLastMove(lastMoveUci ?? ''),
            ),
          ),
        );
      },
    );
  }
}

class _LibraryNotationPreview extends StatefulWidget {
  const _LibraryNotationPreview({
    required this.game,
    required this.activePly,
    required this.isResolvingNotation,
    required this.layoutMode,
    required this.useFigurine,
    this.rawPgnMode = false,
    required this.pieceAssets,
    required this.onLayoutModeChanged,
    required this.onPlyChanged,
    required this.onFirst,
    required this.onPrevious,
    required this.onNext,
    required this.onLast,
    required this.canGoBack,
    required this.canGoForward,
  });

  final ChessGame game;
  final int activePly;
  final bool isResolvingNotation;
  final NotationLayoutMode layoutMode;
  final bool useFigurine;
  final bool rawPgnMode;
  final cg.PieceAssets? pieceAssets;
  final ValueChanged<NotationLayoutMode> onLayoutModeChanged;
  final ValueChanged<int> onPlyChanged;
  final VoidCallback onFirst;
  final VoidCallback onPrevious;
  final VoidCallback onNext;
  final VoidCallback onLast;
  final bool canGoBack;
  final bool canGoForward;

  @override
  State<_LibraryNotationPreview> createState() =>
      _LibraryNotationPreviewState();
}

class _LibraryNotationPreviewState extends State<_LibraryNotationPreview> {
  final ScrollController _scrollController = DesktopScrollController();
  final FocusNode _focusNode = FocusNode(debugLabel: 'library-notation');
  late final ValueNotifier<NotationLayoutMode> _layoutModeController =
      ValueNotifier<NotationLayoutMode>(widget.layoutMode)
        ..addListener(_onLayoutModeChanged);
  late final ValueNotifier<List<ChessMovePointer>> _visibleMoveOrderController =
      ValueNotifier<List<ChessMovePointer>>(const <ChessMovePointer>[]);

  @override
  void dispose() {
    _layoutModeController.removeListener(_onLayoutModeChanged);
    _layoutModeController.dispose();
    _visibleMoveOrderController.dispose();
    _focusNode.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _onLayoutModeChanged() {
    if (mounted) setState(() {});
  }

  @override
  void didUpdateWidget(covariant _LibraryNotationPreview oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.layoutMode != widget.layoutMode &&
        _layoutModeController.value != widget.layoutMode) {
      _layoutModeController.value = widget.layoutMode;
    }
  }

  ChessMovePointer get _activePointer {
    if (widget.activePly <= 0 || widget.game.mainline.isEmpty) {
      return const <int>[];
    }
    final index = (widget.activePly - 1).clamp(
      0,
      widget.game.mainline.length - 1,
    );
    return <int>[index.toInt()];
  }

  void _jumpToPointer(ChessMovePointer pointer) {
    if (pointer.isEmpty) {
      widget.onPlyChanged(0);
      return;
    }
    if (pointer.length == 1) {
      widget.onPlyChanged(pointer.first + 1);
    }
  }

  KeyEventResult _handleKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    if (HardwareKeyboard.instance.isControlPressed ||
        HardwareKeyboard.instance.isAltPressed ||
        HardwareKeyboard.instance.isMetaPressed) {
      return KeyEventResult.ignored;
    }
    final key = event.logicalKey;
    final shiftPressed = HardwareKeyboard.instance.isShiftPressed;
    if (key == LogicalKeyboardKey.arrowLeft) {
      if (shiftPressed) {
        if (widget.canGoBack) widget.onFirst();
      } else if (widget.canGoBack) {
        widget.onPrevious();
      }
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowRight) {
      if (shiftPressed) {
        if (widget.canGoForward) widget.onLast();
      } else if (widget.canGoForward) {
        widget.onNext();
      }
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.home) {
      if (widget.canGoBack) widget.onFirst();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.end) {
      if (widget.canGoForward) widget.onLast();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.tab) {
      final next =
          _layoutModeController.value == NotationLayoutMode.ladder
              ? NotationLayoutMode.inline
              : NotationLayoutMode.ladder;
      _layoutModeController.value = next;
      widget.onLayoutModeChanged(next);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowUp ||
        key == LogicalKeyboardKey.arrowDown) {
      final direction =
          key == LogicalKeyboardKey.arrowUp
              ? NotationVerticalDirection.up
              : NotationVerticalDirection.down;
      final target =
          _layoutModeController.value == NotationLayoutMode.inline
              ? notationVerticalPointer(
                game: widget.game,
                activePointer: _activePointer,
                direction: direction,
                visibleMoveOrder: _visibleMoveOrderController.value,
              )
              : notationLadderVerticalPointer(
                game: widget.game,
                activePointer: _activePointer,
                direction: direction,
                mainlineOnly: widget.rawPgnMode,
              );
      if (target != null) _jumpToPointer(target);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: context.chessColors.panel,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: context.chessColors.divider),
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        children: [
          Focus(
            focusNode: _focusNode,
            onKeyEvent: _handleKey,
            child: Listener(
              behavior: HitTestBehavior.translucent,
              onPointerDown: (_) => _focusNode.requestFocus(),
              child: NotationLadderView(
                game: widget.game,
                activePointer: _activePointer,
                onJump: _jumpToPointer,
                scrollController: _scrollController,
                layoutModeController: _layoutModeController,
                visibleMoveOrderController: _visibleMoveOrderController,
                useFigurine: widget.useFigurine,
                rawPgnMode: widget.rawPgnMode,
                pieceAssets: widget.pieceAssets,
                showHeader: false,
              ),
            ),
          ),
          if (widget.isResolvingNotation)
            Positioned(
              left: 0,
              right: 0,
              top: 0,
              child: DesktopLinearProgress(
                minHeight: 1,
                backgroundColor: Colors.transparent,
                valueColor: AlwaysStoppedAnimation(context.chessColors.accent),
              ),
            ),
          if (widget.isResolvingNotation && widget.game.mainline.isEmpty)
            Positioned.fill(
              child: ColoredBox(
                color: context.chessColors.panel.withValues(alpha: 0.72),
                child: Center(
                  child: Padding(
                    padding: EdgeInsets.all(14),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SizedBox(
                          width: 14,
                          height: 14,
                          child: DesktopSpinner(
                            strokeWidth: 1.7,
                            valueColor: AlwaysStoppedAnimation(
                              context.chessColors.accent,
                            ),
                          ),
                        ),
                        SizedBox(width: 8),
                        Text(
                          'Loading notation...',
                          style: TextStyle(
                            color: context.chessColors.secondary,
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

Move? _uciToLastMove(String uci) {
  if (uci.length != 4 && uci.length != 5) return null;
  try {
    final from = Square.fromName(uci.substring(0, 2));
    final to = Square.fromName(uci.substring(2, 4));
    final promotion = uci.length == 5 ? Role.fromChar(uci[4]) : null;
    return NormalMove(from: from, to: to, promotion: promotion);
  } catch (_) {
    return null;
  }
}

class _EmptyDatabasePreview extends StatelessWidget {
  const _EmptyDatabasePreview();

  @override
  Widget build(BuildContext context) {
    return const _LibraryEmpty(
      icon: Icons.grid_4x4_outlined,
      title: 'Select a game',
      message: 'Preview its board and notation here.',
    );
  }
}

String _formatSavedDate(DateTime date) {
  final m = date.month.toString().padLeft(2, '0');
  final d = date.day.toString().padLeft(2, '0');
  return '${date.year}-$m-$d';
}

@visibleForTesting
String localLibraryEntryStatusLine(LocalLibraryEntry entry, {int? count}) {
  final effectiveCount = count ?? entry.gameCount;
  final countLabel =
      effectiveCount == null
          ? 'Not indexed'
          : '${formatCompactCount(effectiveCount)} '
              '${effectiveCount == 1 ? 'game' : 'games'}';
  return '$countLabel - ${_formatSavedDate(entry.addedAt)}';
}

@visibleForTesting
bool libraryFolderHasChildren(List<LibraryFolder> folders, String folderId) =>
    libraryCloudNodeHasChildren(folders, folderId);

@visibleForTesting
List<LibraryFolder> libraryVisibleCloudFolders({
  required List<LibraryFolder> folders,
  required String? parentId,
  Set<String> hiddenIds = const <String>{},
  Set<String> pinnedIds = const <String>{},
}) {
  final visible = folders
      .where(
        (folder) =>
            folder.id != kTwicBookId &&
            (folder.parentId == parentId ||
                (parentId == null && pinnedIds.contains(folder.id))) &&
            !hiddenIds.contains(folder.id),
      )
      .toList(growable: false);
  final sorted = List<LibraryFolder>.of(visible);
  sorted.sort((a, b) {
    final byOrder = a.orderIndex.compareTo(b.orderIndex);
    if (byOrder != 0) return byOrder;
    return a.name.toLowerCase().compareTo(b.name.toLowerCase());
  });
  return sorted;
}

@visibleForTesting
List<LibraryFolder> libraryFolderPath(
  List<LibraryFolder> folders,
  String? folderId,
) {
  if (folderId == null) return const <LibraryFolder>[];
  final byId = {for (final folder in folders) folder.id: folder};
  final path = <LibraryFolder>[];
  final seen = <String>{};
  String? currentId = folderId;
  while (currentId != null && seen.add(currentId)) {
    final folder = byId[currentId];
    if (folder == null) break;
    path.insert(0, folder);
    currentId = folder.parentId;
  }
  return path;
}

@visibleForTesting
String libraryMyDatabasesBreadcrumbText({
  required List<LibraryFolder> folders,
  required String? currentFolderId,
  String? localGroupLabel,
}) {
  final localLabel = localGroupLabel?.trim();
  final segments = <String>['Library Home'];
  if (localLabel != null && localLabel.isNotEmpty) {
    segments.add(localLabel);
  } else {
    segments.addAll(
      libraryFolderPath(folders, currentFolderId).map((folder) => folder.name),
    );
  }
  return segments.join(' › ');
}

// =====================================================================
// Shared with other panes
//
// Collections is a read-only library of published books. It is drawn with
// the Library's own rail, headers, games table and board preview, so these
// open them to it instead of a second implementation growing beside this
// one. Each is the Library widget itself, not a look-alike.
// =====================================================================

/// The 42px header of the Library rail, with its collapse button.
class LibraryRailHeader extends StatelessWidget {
  const LibraryRailHeader({
    super.key,
    required this.title,
    required this.onCollapse,
  });

  final String title;
  final VoidCallback onCollapse;

  @override
  Widget build(BuildContext context) =>
      _RailHeader(title: title, onCollapse: onCollapse);
}

/// A rail group caption with its count ("AUTHORS 12").
class LibraryRailGroupHeader extends StatelessWidget {
  const LibraryRailGroupHeader({
    super.key,
    required this.label,
    required this.count,
  });

  final String label;
  final int count;

  @override
  Widget build(BuildContext context) =>
      _RailGroupHeader(label: label, count: count);
}

/// One destination in the rail: a click selects it, a double click opens it.
class LibraryRailRow extends StatelessWidget {
  const LibraryRailRow({
    super.key,
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
    VoidCallback? onOpen,
    this.leading,
    this.trailingLabel,
  }) : onOpen = onOpen ?? onTap;

  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback onOpen;
  final Widget? leading;
  final String? trailingLabel;

  @override
  Widget build(BuildContext context) => _PinnedSystemFolderRow(
    label: label,
    icon: icon,
    selected: selected,
    onTap: onTap,
    onOpen: onOpen,
    leading: leading,
    trailingLabel: trailingLabel,
  );
}

/// The rail's small centred spinner.
class LibraryRailLoading extends StatelessWidget {
  const LibraryRailLoading({super.key});

  @override
  Widget build(BuildContext context) => const _RailLoading();
}

/// The Library's centred empty state: an icon in a ring, a title, a line.
class LibraryEmptyState extends StatelessWidget {
  const LibraryEmptyState({
    super.key,
    required this.icon,
    required this.title,
    required this.message,
    this.action,
  });

  final IconData icon;
  final String title;
  final String message;
  final Widget? action;

  @override
  Widget build(BuildContext context) =>
      _LibraryEmpty(icon: icon, title: title, message: message, action: action);
}

/// The 48px bar at the top of Library Home, as a frame for its controls.
class LibraryHomeBar extends StatelessWidget {
  const LibraryHomeBar({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder:
          (context, bounds) => Container(
            height: 48,
            padding: EdgeInsets.symmetric(
              horizontal: bounds.maxWidth < 620 ? 8 : PageGrid.gutter,
              vertical: 6,
            ),
            decoration: BoxDecoration(
              color: context.chessColors.panel,
              border: Border(
                bottom: BorderSide(color: context.chessColors.divider),
              ),
            ),
            child: child,
          ),
    );
  }
}

/// The header of a database workspace tab: icon well, title, badge, a line
/// of facts and an optional trailing control.
class LibraryWorkspaceHeader extends StatelessWidget {
  const LibraryWorkspaceHeader({
    super.key,
    required this.title,
    required this.subtitle,
    required this.badge,
    this.icon = Icons.table_chart_outlined,
    this.trailing,
  });

  final String title;
  final String subtitle;
  final String badge;
  final IconData icon;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => _DatabaseWorkspaceHeader(
    title: title,
    subtitle: subtitle,
    badge: badge,
    icon: icon,
    trailing: trailing,
  );
}

/// The search row of a database workspace tab.
class LibraryWorkspaceToolbar extends StatelessWidget {
  const LibraryWorkspaceToolbar({
    super.key,
    required this.controller,
    required this.hintText,
    required this.onSearchChanged,
    required this.onSearchClear,
    this.trailing,
  });

  final TextEditingController controller;
  final String hintText;
  final ValueChanged<String> onSearchChanged;
  final VoidCallback onSearchClear;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => _DatabaseWorkspaceToolbar(
    controller: controller,
    hintText: hintText,
    onSearchChanged: onSearchChanged,
    onSearchClear: onSearchClear,
    trailing: trailing,
  );
}

/// Board arguments for a row of a read-only source (a published collection).
///
/// Built like a cloud database row's, with two differences. The board gets
/// [sourcePgnById]'s text for each game, exactly as published, instead of a
/// re-export of the parsed game. And there is no library save origin: the
/// row is not the reader's record, so Save can never write back to it.
/// [displayed] is the list the board steps through, in the order the table
/// showed it.
BoardTabGameArgs libraryReadOnlyBoardArgs(
  SavedAnalysis row, {
  required String databaseTitle,
  required List<SavedAnalysis> displayed,
  required Map<String, String> sourcePgnById,
  required DesktopAccessContext accessContext,
  String? initialFen,
}) {
  final pgn = (sourcePgnById[row.id] ?? exportGameToPgn(row.chessGame)).trim();
  final args = _boardArgsForAnalysis(
    row,
    pgn: pgn,
    databaseTitle: databaseTitle,
    initialFen: initialFen,
    accessContext: accessContext,
  );
  return BoardTabGameArgs(
    pgn: args.pgn,
    label: args.label,
    whiteName: args.whiteName,
    blackName: args.blackName,
    whiteFederation: args.whiteFederation,
    blackFederation: args.blackFederation,
    whiteTitle: args.whiteTitle,
    blackTitle: args.blackTitle,
    whiteRating: args.whiteRating,
    blackRating: args.blackRating,
    whiteFideId: args.whiteFideId,
    blackFideId: args.blackFideId,
    fenSeed: args.fenSeed,
    initialFen: args.initialFen,
    databaseTitle: databaseTitle,
    databaseGames: _summariesFromAnalyses(
      displayed.isEmpty ? <SavedAnalysis>[row] : displayed,
      sourcePgnById: sourcePgnById,
    ),
    gameListSelectedId: row.id,
    accessContext: accessContext,
  );
}

/// Opening a row of [LibraryReadOnlyGamesPreview]: the row, the rows as the
/// table shows them right now (what the board steps through), and the
/// position the preview was on, if the reader had moved off the start.
typedef LibraryReadOnlyGameOpen =
    void Function(
      SavedAnalysis row,
      List<SavedAnalysis> displayed,
      String? initialFen,
    );

/// The columns of a read-only games table: everything but "Saved", which
/// only means something for games the user saved.
const _readOnlyGamesTableColumns = <_GamesTableColumn>[
  _GamesTableColumn.number,
  _GamesTableColumn.white,
  _GamesTableColumn.whiteElo,
  _GamesTableColumn.result,
  _GamesTableColumn.black,
  _GamesTableColumn.blackElo,
  _GamesTableColumn.event,
  _GamesTableColumn.eco,
  _GamesTableColumn.date,
];

/// The Library's games table beside its board-and-notation preview, over
/// [rows] that are already loaded and that the reader cannot change.
///
/// Same table, same preview and same keys as a cloud database previewed on
/// Library Home (up and down move the row, left and right step the game,
/// Enter opens it), minus everything that writes or copies. [rows] arrive in
/// their own order, which the "#" column keeps; sorting by another column is
/// gated exactly as it is for a cloud database.
class LibraryReadOnlyGamesPreview extends HookConsumerWidget {
  const LibraryReadOnlyGamesPreview({
    super.key,
    required this.scopeId,
    required this.rows,
    required this.onOpen,
    this.splitStorageKey = 'library_pane.readonly.wide',
  });

  /// What these rows are (a collection's slug, say). A new scope starts on
  /// its first row again.
  final String scopeId;
  final List<SavedAnalysis> rows;
  final LibraryReadOnlyGameOpen onOpen;

  /// Where the table/preview split remembers its sizes.
  final String splitStorageKey;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selectedId = useState<String?>(null);
    final plyIndex = useState<int>(0);
    final sort = useState(_databaseOrder);
    final scrollController = useDesktopScrollController();
    final shortcutsFocusNode = useFocusNode(
      debugLabel: 'library-readonly-games-$scopeId',
    );
    useEffect(() {
      _requestDatabaseWorkspaceFocusAfterFrame(shortcutsFocusNode);
      return null;
    }, [scopeId]);

    final sorted = useMemoized<List<SavedAnalysis>>(() {
      final copy = List<SavedAnalysis>.of(rows);
      _sortAnalyses(copy, sort.value);
      return copy;
    }, [rows, sort.value]);

    useEffect(() {
      if (sorted.isEmpty) {
        selectedId.value = null;
      } else if (selectedId.value == null ||
          !sorted.any((row) => row.id == selectedId.value)) {
        selectedId.value = sorted.first.id;
      }
      return null;
    }, [sorted, scopeId]);

    final selected = sorted.firstWhereOrNull(
      (row) => row.id == selectedId.value,
    );
    final selectedPlyCount = selected?.chessGame.mainline.length ?? 0;

    // A preview opens on the starting position; right then plays the game.
    useEffect(() {
      plyIndex.value = 0;
      return null;
    }, [selectedId.value, selectedPlyCount]);

    bool setPly(int next) {
      final clamped = _clampLibraryPreviewPly(selected?.chessGame, next);
      if (clamped == plyIndex.value) return true;
      if (selected != null && ref.read(desktopPastEventAccessEnabledProvider)) {
        final current = selected;
        unawaited(() async {
          final container = ProviderScope.containerOf(context, listen: false);
          final access = await container.read(
            desktopCollectionGameAccessProvider(current).future,
          );
          if (!context.mounted ||
              !await requireDesktopAction(
                container,
                access,
                surface: 'collection_preview',
              ) ||
              !context.mounted ||
              selectedId.value != current.id) {
            return;
          }
          plyIndex.value = clamped;
          _playLibraryPreviewSfxForPly(ref, current.chessGame, clamped);
          _requestDatabaseWorkspaceFocus(shortcutsFocusNode);
        }());
        return false;
      }
      plyIndex.value = clamped;
      _playLibraryPreviewSfxForPly(ref, selected?.chessGame, clamped);
      _requestDatabaseWorkspaceFocus(shortcutsFocusNode);
      return true;
    }

    bool selectRow(int index) {
      if (sorted.isEmpty) return false;
      final next = index.clamp(0, sorted.length - 1).toInt();
      selectedId.value = sorted[next].id;
      _requestDatabaseWorkspaceFocus(shortcutsFocusNode);
      _scrollDatabaseWorkspaceListToIndex(
        scrollController,
        next,
        _kDatabaseWorkspaceSavedRowExtent,
      );
      return true;
    }

    bool moveRow(int delta) {
      if (sorted.isEmpty) return false;
      final current = sorted.indexWhere((row) => row.id == selectedId.value);
      return selectRow((current < 0 ? 0 : current) + delta);
    }

    void open(SavedAnalysis row, {bool fromPreview = false}) {
      onOpen(
        row,
        sorted,
        fromPreview && plyIndex.value > 0
            ? _initialFenForPreviewPly(row.chessGame, plyIndex.value)
            : null,
      );
    }

    bool openSelected() {
      final current = selected;
      if (current == null) return false;
      open(current, fromPreview: true);
      return true;
    }

    return Focus(
      focusNode: shortcutsFocusNode,
      canRequestFocus: true,
      onKeyEvent:
          (_, event) => _handleDatabaseWorkspaceTableKey(
            event,
            {
              LogicalKeyboardKey.arrowDown: () => moveRow(1),
              LogicalKeyboardKey.arrowUp: () => moveRow(-1),
              LogicalKeyboardKey.arrowLeft:
                  () => selected != null && setPly(plyIndex.value - 1),
              LogicalKeyboardKey.arrowRight:
                  () => selected != null && setPly(plyIndex.value + 1),
              LogicalKeyboardKey.home: () => selectRow(0),
              LogicalKeyboardKey.end: () => selectRow(sorted.length - 1),
              LogicalKeyboardKey.enter: openSelected,
              LogicalKeyboardKey.numpadEnter: openSelected,
            },
            shiftActions: {
              LogicalKeyboardKey.arrowLeft: () => setPly(0),
              LogicalKeyboardKey.arrowRight: () => setPly(selectedPlyCount),
            },
          ),
      child: ResizableSplitView(
        axis: Axis.horizontal,
        storageKey: splitStorageKey,
        children: [
          SplitChild(
            minSize: 390,
            initialWeight: 0.56,
            label: 'Games',
            child: _DatabaseSavedGamesTable(
              rows: sorted,
              sort: sort.value,
              selectedId: selectedId.value,
              scrollController: scrollController,
              columns: _readOnlyGamesTableColumns,
              fitToWidth: true,
              onSortChange:
                  (next) =>
                      _gateCloudSort(context, next, () => sort.value = next),
              onSelect: (row) {
                final index = sorted.indexWhere((r) => r.id == row.id);
                if (index >= 0) selectRow(index);
              },
              onOpen: open,
            ),
          ),
          SplitChild(
            minSize: 380,
            initialWeight: 0.44,
            label: 'Preview',
            // Read, not taken: the notation of a read-only source never
            // hands out its PGN.
            child: CollectionPreviewAccessGate(
              row: selected,
              builder:
                  (_) => NotationExportScope(
                    allowPgnCopy: false,
                    child: _SavedAnalysisPreviewPanel(
                      analysis: selected,
                      plyIndex: plyIndex.value,
                      onPlyChanged: setPly,
                      onOpen:
                          selected == null
                              ? null
                              : () => open(selected, fromPreview: true),
                    ),
                  ),
            ),
          ),
        ],
      ),
    );
  }
}

// =====================================================================
// Sorting helper
// =====================================================================

/// Persist only the local disclosure preference, through the existing queue.
Future<void> _changeLibraryFolderExpansion(
  BuildContext context,
  WidgetRef ref,
  String key, {
  bool? expanded,
  bool defaultExpanded = false,
}) async {
  final notifier = ref.read(myDatabasesFocusProvider.notifier);
  try {
    if (expanded == null) {
      await notifier.toggleFolderExpanded(
        key,
        defaultExpanded: defaultExpanded,
      );
    } else {
      await notifier.setFolderExpanded(key, expanded);
    }
  } catch (_) {
    if (context.mounted) {
      showDesktopToast(
        context,
        'Could not save folder expansion.',
        error: true,
      );
    }
  }
}

class _LibraryFolderDisclosure extends StatelessWidget {
  const _LibraryFolderDisclosure({required this.expanded});
  final bool expanded;
  @override
  Widget build(BuildContext context) => Semantics(
    expanded: expanded,
    label: expanded ? 'Expanded folder' : 'Collapsed folder',
    child: IgnorePointer(
      child: SizedBox(
        width: 18,
        child: Icon(
          expanded ? Icons.expand_more_rounded : Icons.chevron_right_rounded,
          size: 16,
          color: context.chessColors.secondary,
        ),
      ),
    ),
  );
}

List<LibraryFolder> _hierarchical(List<LibraryFolder> folders) {
  final byParent = <String?, List<LibraryFolder>>{};
  for (final f in folders) {
    byParent.putIfAbsent(f.parentId, () => []).add(f);
  }
  final out = <LibraryFolder>[];
  final seenIds = <String>{};
  void visit(String? parentId) {
    final children = byParent[parentId];
    if (children == null || children.isEmpty) return;
    children.sort((a, b) => a.orderIndex.compareTo(b.orderIndex));
    for (final folder in children) {
      if (!seenIds.add(folder.id)) continue;
      out.add(folder);
      visit(folder.id);
    }
  }

  visit(null);
  if (out.length < folders.length) {
    for (final folder in folders) {
      if (seenIds.add(folder.id)) out.add(folder);
    }
  }
  return out;
}

/// Hover / selection colour timeline shared by Library chrome: the
/// [AnimatedContainer] fills and the [_EasedColor] foregrounds beside them
/// run on exactly this duration and curve so a row's fill, label and icon
/// change as one instead of a fade next to a snap.
const Duration _kLibraryHoverColorDuration = Duration(milliseconds: 120);
const Curve _kLibraryHoverColorCurve = Curves.easeOutCubic;

/// Eases a foreground [color] (label, icon) on the same timeline as the
/// neighbouring [AnimatedContainer] fill. Paint-only: nothing re-lays out.
class _EasedColor extends StatelessWidget {
  const _EasedColor({required this.color, required this.builder});

  final Color color;
  final Widget Function(BuildContext context, Color color, Widget? child)
  builder;

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<Color?>(
      tween: ColorTween(end: color),
      duration: _kLibraryHoverColorDuration,
      curve: _kLibraryHoverColorCurve,
      builder:
          (context, value, child) => builder(context, value ?? color, child),
    );
  }
}
