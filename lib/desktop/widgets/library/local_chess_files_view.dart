import 'package:chessever/desktop/widgets/desktop_scroll_controller.dart';
import 'package:chessever/desktop/services/local_pgn_source.dart';
import 'package:chessever/desktop/services/local_pgn_source_recovery.dart';
import 'dart:async';
import 'package:chessever/desktop/auth/web_pgn_access.dart';
import 'package:chessever/desktop/widgets/drag_escape.dart';
import 'package:chessever/desktop/widgets/web_prep_source_access_gate.dart';
import '../../services/local_chess_pgn_fingerprint.dart';
import '../../state/local_board_games.dart';
import 'package:chessever/desktop/state/local_game_grid_layout.dart';
import 'package:chessever/desktop/state/local_game_page_loader.dart';

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:forui/forui.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/services/local_chess_database_repository.dart';
import 'package:chessever/desktop/services/local_chess_file_scanner.dart';
import 'package:chessever/desktop/services/local_pgn_performance_log.dart';
import 'package:chessever/desktop/services/local_chess_game_filter.dart';
import 'package:chessever/desktop/services/local_chess_pgn_append.dart';
import 'package:chessever/desktop/services/local_database_save_source.dart';
import 'package:chessever/desktop/services/local_raw_pgn_catalog.dart';
import 'package:chessever/desktop/services/local_player_enrichment_service.dart';
import 'package:chessever/desktop/services/player_opening_tree_builder.dart';
import 'package:chessever/desktop/state/active_database_workspace_paste.dart';
import 'package:chessever/desktop/utils/library_multi_select.dart';
import 'package:chessever/screens/chessboard/utils/pgn_external_compat.dart';
import 'package:chessever/desktop/auth/desktop_access_admission.dart';
import 'package:chessever/desktop/auth/desktop_access_context.dart';
import 'package:chessever/desktop/state/active_board_game.dart';
import 'package:chessever/desktop/state/local_chess_library.dart';
import 'package:chessever/desktop/state/tournament_games.dart';
import 'package:chessever/desktop/widgets/collapsed_header_bar.dart';
import 'package:chessever/desktop/widgets/collapsing_header.dart';
import 'package:chessever/desktop/widgets/page_scaffold.dart';
import 'package:chessever/desktop/widgets/player_games_quick_filters.dart';
import 'package:chessever/desktop/widgets/deferred_pointer_state.dart';
import 'package:chessever/desktop/widgets/desktop_context_menu.dart';
import 'package:chessever/desktop/widgets/desktop_dialog_button.dart';
import 'package:chessever/desktop/widgets/desktop_game_filter_dialog.dart';
import 'package:chessever/desktop/widgets/desktop_search_field.dart';
import 'package:chessever/desktop/widgets/desktop_tappable.dart';
import 'package:chessever/desktop/widgets/desktop_tooltip.dart';
import 'package:chessever/desktop/widgets/desktop_toast.dart';
import 'package:chessever/desktop/widgets/library/local_database_show_in_folder.dart';
import 'package:chessever/desktop/widgets/desktop_toolbar_pill_button.dart';
import 'package:chessever/desktop/widgets/desktop_toolbar_metrics.dart';
import 'package:chessever/desktop/widgets/library/library_save_to_folder_dialog.dart';
import 'package:chessever/desktop/widgets/library/library_table_row_style.dart';
import 'package:chessever/desktop/widgets/library/local_game_info_dialog.dart';
import 'package:chessever/desktop/widgets/library/local_game_player_cell.dart';
import 'package:chessever/desktop/widgets/library/library_chrome_bar.dart';
import 'package:chessever/desktop/widgets/library/local_tree_action_button.dart';
import 'package:chessever/desktop/widgets/notation_opening_panel.dart';
import 'package:chessever/desktop/widgets/spring_scroll_physics.dart';
import 'package:chessever/desktop/widgets/table_display_value.dart';
import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:chessever/widgets/game_filter/game_filter_model.dart';
import 'package:chessever/utils/local_pgn_metadata.dart';
import 'package:chessever/utils/host_platform.dart';
import 'package:chessever/desktop/widgets/desktop_spinner.dart';
import 'package:chessever/desktop/events/phone_event_header.dart';
import 'package:chessever/desktop/shell/phone_scroll_actions.dart';
import 'package:chessever/desktop/shell/phone_web_home.dart'
    show PhoneGlassButton;
import 'package:chessever/desktop/widgets/desktop_game_card.dart';
import 'package:chessever/desktop/widgets/game_card_data.dart';

import 'package:chessever/desktop/widgets/library/phone_library_game_card.dart';
import 'package:chessever/screens/chessboard/analysis/chess_game.dart'
    show ChessGame;
import 'package:chessever/screens/tour_detail/games_tour/providers/games_list_view_mode_provider.dart';
import 'package:chessever/services/pgn_file_intake_service.dart'
    show chessGameToImportedGamesTourModel;

part 'phone_prep_catalog.dart';

/// Commands an embedded [LocalChessFilesView] without moving its filter and
/// pagination state into the parent toolbar.
class LocalChessFilesViewController extends ValueNotifier<int> {
  LocalChessFilesViewController() : super(0);

  void saveVisibleGamesToCloud() => value += 1;
}

class LocalChessFilesView extends ConsumerWidget {
  const LocalChessFilesView({
    super.key,
    required this.selectedPath,
    required this.onSelectPath,
    this.stateOverride,
    this.onRefreshOverride,
    this.initialFilter,
    this.onFilterChanged,
    this.playerFideId,
    this.playerAliases = const <String>[],
    this.unclassifiedTimeControl,
    this.showCountMeta = true,
    this.showLatestGamesFirst = false,
    this.showDatabaseHeader = true,
    this.compactTablePadding = false,
    this.phonePrep,
    this.controller,
    this.openingTreeIndexOverride,
    this.onOpenTreeOverride,
    this.onBuildTreeOverride,
    this.databaseWorkspaceTabId,
  });

  final String selectedPath;
  final ValueChanged<String> onSelectPath;
  final LocalChessLibraryState? stateOverride;
  final Future<void> Function()? onRefreshOverride;

  /// Whether the header renders the "N entries · M indexed positions" count
  /// line. Disabled when the view is embedded somewhere that already surfaces
  /// the game count (e.g. the Players Games tab), where the count is redundant.
  final bool showCountMeta;

  /// Starts the table on Date descending instead of original file order.
  /// Used by player profiles, where the newest games are the primary view.
  final bool showLatestGamesFirst;

  /// Whether to render the local database name/actions strip. Embedded player
  /// views already identify the selected source in their own toolbar.
  final bool showDatabaseHeader;

  /// Embed a flat table under the player toolbar, with Columns next to Filters.
  final bool compactTablePadding;

  /// Opt in only for a Prepare profile's header-only PGN catalog.
  final PhonePrepToolbar? phonePrep;

  /// Optional command bridge for toolbar actions owned by an embedding view.
  final LocalChessFilesViewController? controller;

  /// Seeded filters (e.g. from players Overview tap). Applied on first build
  /// and whenever the instance identity / value changes via [useEffect].
  final LocalChessGameFilter? initialFilter;

  /// Notifies parent when the user changes filters from this view.
  final ValueChanged<LocalChessGameFilter>? onFilterChanged;

  /// When set, colour / player-outcome filters resolve relative to this player.
  final String? playerFideId;
  final List<String> playerAliases;

  /// The time control of a game whose headers name none, when the player's
  /// source has one. The Overview counts such games the same way.
  final String? unclassifiedTimeControl;

  /// A refreshed tree index supplied by an embedded owner whose source is not
  /// the global local-library selection.
  final PlayerOpeningTreeIndex? openingTreeIndexOverride;

  /// Lets an embedded owner preserve its own tree opening scope.
  final ValueChanged<PlayerOpeningTreeIndex>? onOpenTreeOverride;

  /// Lets an embedded owner prepare its source before rebuilding a tree.
  final VoidCallback? onBuildTreeOverride;

  /// Routes Ctrl/Cmd+V to an opened database even when focus is in shell chrome.
  final String? databaseWorkspaceTabId;

  @override
  Widget build(BuildContext context, WidgetRef ref) => WebPrepSourceAccessGate(
    path: selectedPath,
    child: HookConsumer(
      builder: (context, ref, _) => _buildContents(context, ref),
    ),
  );

  Widget _buildContents(BuildContext context, WidgetRef ref) {
    // Rebuild for the fields this view reads, not for every import progress
    // tick (`scanProgress`), then read the current state whole.
    ref.watch(
      localChessLibraryProvider.select(
        (state) => (
          state.source,
          state.isScanning,
          state.error,
          state.treeBuilds,
          state.backgroundImports,
        ),
      ),
    );
    final watchedState = ref.read(localChessLibraryProvider);
    final state = stateOverride ?? watchedState;
    final source = state.source;
    final node = source?.nodeForPath(selectedPath);
    final searchController = useTextEditingController();
    final searchFocusNode = useFocusNode(
      debugLabel: 'local-chess-files-search',
    );
    final query = useState<String>('');
    final gameFilter = useState<LocalChessGameFilter>(
      initialFilter ?? LocalChessGameFilter(),
    );
    final fallbackController = useMemoized(LocalChessFilesViewController.new);
    useEffect(() => fallbackController.dispose, [fallbackController]);
    final saveRequest = useValueListenable(controller ?? fallbackController);
    final handledSaveRequest = useRef(0);
    final latestPasteIntoLocalDatabase =
        useRef<ValueChanged<ActiveDatabaseWorkspacePasteOwnership>?>(null);
    latestPasteIntoLocalDatabase.value = null;
    useActiveDatabaseWorkspacePasteDispatcher(
      context: context,
      ref: ref,
      tabId: databaseWorkspaceTabId,
      onPaste:
          (ownership) => latestPasteIntoLocalDatabase.value?.call(ownership),
    );
    final sort = useState(
      showLatestGamesFirst
          ? const _LocalGamesSortConfig(
            _LocalGamesSortKey.date,
            _LocalGamesSortDir.desc,
          )
          : const _LocalGamesSortConfig(
            _LocalGamesSortKey.originalOrder,
            _LocalGamesSortDir.asc,
          ),
    );

    // Pick up Overview → Games handoff and external clear without wiping
    // in-view edits when the parent re-passes the same filter instance.
    useEffect(() {
      final next = initialFilter;
      if (next != null && next != gameFilter.value) {
        gameFilter.value = next;
      }
      return null;
    }, [initialFilter]);

    Future<void> pickFolder() async {
      final opened =
          await ref.read(localChessLibraryProvider.notifier).pickFolder();
      if (!opened) return;
      final selected = ref.read(localChessLibraryProvider).selectedPath;
      if (selected != null) onSelectPath(selected);
    }

    Future<void> pickFiles() async {
      final opened =
          await ref.read(localChessLibraryProvider.notifier).pickFiles();
      if (!opened) return;
      final selected = ref.read(localChessLibraryProvider).selectedPath;
      if (selected != null) onSelectPath(selected);
    }

    if (state.isScanning) {
      return const _LocalLoading();
    }
    if (state.error != null) {
      return _LocalEmpty(
        icon: Icons.error_outline_rounded,
        title: 'Could not open local files',
        message: state.error!,
        onOpenFolder: pickFolder,
        onOpenFiles: pickFiles,
      );
    }
    if (source == null || node == null) {
      return _LocalEmpty(
        icon: Icons.account_tree_outlined,
        title: 'Open local chess files',
        message:
            'Browse a folder, choose chess files, or drop files here. Games '
            'and positions stay on disk until you explicitly save them to '
            'your ChessEver library.',
        onOpenFolder: pickFolder,
        onOpenFiles: pickFiles,
      );
    }

    final selectedDatabase = selectedLocalChessDatabaseFile(node);
    final overrideTreeIndex = openingTreeIndexOverride;
    final openableTreeIndex =
        overrideTreeIndex?.isUsable == true
            ? overrideTreeIndex
            : selectedDatabase?.openingTreeIndex?.isUsable == true
            ? selectedDatabase!.openingTreeIndex
            : null;
    // Database workspace tabs render from a stable source snapshot, while
    // tree-build progress is published by the live Library notifier. Prefer
    // that live progress so a Build Tree click is visible immediately even
    // when [stateOverride] supplies the database contents.
    final treeBuildProgress =
        watchedState.treeBuildForPath(selectedDatabase?.path) ??
        state.treeBuildForPath(selectedDatabase?.path);
    final isBrowsingFolder =
        node is LocalChessFolderNode && selectedDatabase == null;
    final allGames = selectedDatabase?.games ?? const <LocalChessGame>[];
    final databaseEntryCount = selectedDatabase?.gameCount ?? allGames.length;
    final databaseTitle = selectedDatabase?.name ?? source.label;
    final backgroundImportProgress = state.backgroundImportForPath(
      selectedDatabase?.path,
    );
    final isBackgroundImporting = backgroundImportProgress != null;
    final isDirectPgnCatalog =
        selectedDatabase?.rawPgnCatalog != null ||
        (selectedDatabase?.contentFingerprint.isEmpty == true &&
            selectedDatabase?.pgnOffsetIndex != null);
    final hasSearchIndex = !isDirectPgnCatalog;
    final needsSearchIndex =
        query.value.trim().isNotEmpty ||
        gameFilter.value.hasActiveFilters ||
        sort.value.key != _LocalGamesSortKey.originalOrder ||
        sort.value.dir != _LocalGamesSortDir.asc;
    useEffect(
      () {
        final path = selectedDatabase?.path;
        if (stateOverride != null ||
            path == null ||
            !needsSearchIndex ||
            hasSearchIndex ||
            isBackgroundImporting) {
          return null;
        }
        Future<void>.microtask(
          () => ref
              .read(localChessLibraryProvider.notifier)
              .ensureSearchIndex(path),
        );
        return null;
      },
      [
        selectedDatabase?.path,
        needsSearchIndex,
        hasSearchIndex,
        isBackgroundImporting,
        stateOverride,
      ],
    );
    final enrichmentEpoch = ref.watch(localPlayerEnrichmentEpochProvider);
    final databaseQueryKey =
        Object.hash(
          selectedDatabase?.path,
          selectedDatabase?.gameCount,
          selectedDatabase?.sizeBytes,
          selectedDatabase?.modifiedAt?.millisecondsSinceEpoch,
          hasSearchIndex,
          isBackgroundImporting,
          enrichmentEpoch,
          query.value,
          sort.value.key,
          sort.value.dir,
          gameFilter.value,
          playerFideId,
          Object.hashAll(playerAliases),
        ).toString();
    useEffect(
      () {
        final path = selectedDatabase?.path;
        if (path == null ||
            databaseEntryCount <= 0 ||
            !hasSearchIndex ||
            isBackgroundImporting) {
          return null;
        }
        Future<void>.microtask(
          () => ref
              .read(localPlayerEnrichmentServiceProvider)
              .ensureDatabaseEnriched(path),
        );
        return null;
      },
      [
        selectedDatabase?.path,
        databaseEntryCount,
        hasSearchIndex,
        isBackgroundImporting,
      ],
    );
    final fallbackFiltered = useMemoized(
      () {
        final q = query.value.trim().toLowerCase();
        final event = phonePrep?.event?.toLowerCase();
        final base =
            allGames.where((game) {
              if (event != null &&
                  phonePrepEventName(game)?.toLowerCase() != event) {
                return false;
              }
              if (q.isNotEmpty && !_matches(game, q)) return false;
              return localChessGameMatchesFilter(
                game,
                gameFilter.value,
                playerFideId: playerFideId,
                playerAliases: playerAliases,
                unclassifiedTimeControl: unclassifiedTimeControl,
              );
            }).toList();
        _sortLocalGames(base, sort.value);
        return base;
      },
      [
        allGames,
        query.value,
        sort.value,
        gameFilter.value,
        playerFideId,
        Object.hashAll(playerAliases),
        unclassifiedTimeControl,
        phonePrep?.event,
      ],
    );
    // The table keeps its search and filters. Cloud save builds a separate
    // unfiltered page loader so a one-row view cannot upload just one game.
    final databasePageLoad = useMemoized<LocalDatabasePageLoad?>(() {
      final database = selectedDatabase;
      if (database == null ||
          databaseEntryCount <= 0 ||
          isBackgroundImporting) {
        return null;
      }
      final search = query.value;
      final querySort = sort.value;
      final filter = gameFilter.value;
      final descriptor = database.rawPgnCatalog;
      if (descriptor != null) {
        return (int page) async {
          final clock = Stopwatch()..start();
          final result = await localRawPgnCatalogPage(
            LocalRawPgnCatalogPageQuery(
              descriptor: descriptor,
              search: search,
              sortBy: _localRepositorySortField(querySort.key),
              sortDirection: _localRepositorySortDirection(querySort.dir),
              filter: filter,
              playerFideId: playerFideId,
              playerAliases: playerAliases,
              pageNumber: page,
              pageSize: _kLocalDatabaseGameQueryPageSize,
            ),
          );
          LocalPgnPerformanceLog.event(
            'table_page',
            'route=catalog page=$page elapsedMs=${clock.elapsedMilliseconds} '
                'rows=${result?.games.length ?? 0}',
          );
          return result;
        };
      }
      if (!hasSearchIndex) return null;
      final repository = ref.read(localChessDatabaseRepositoryProvider);
      return (int page) async {
        final clock = Stopwatch()..start();
        final result = await repository.localDatabaseGamesPage(
          databasePath: database.path,
          search: search,
          sortBy: _localRepositorySortField(querySort.key),
          sortDirection: _localRepositorySortDirection(querySort.dir),
          filter: filter,
          playerFideId: playerFideId,
          playerAliases: playerAliases,
          pageNumber: page,
          pageSize: _kLocalDatabaseGameQueryPageSize,
        );
        LocalPgnPerformanceLog.event(
          'table_page',
          'route=index page=$page elapsedMs=${clock.elapsedMilliseconds} '
              'rows=${result?.games.length ?? 0}',
        );
        return result;
      };
    }, [databaseQueryKey]);
    final pageLoader = useMemoized(
      () =>
          databasePageLoad == null
              ? null
              : LocalGamePageLoader(databasePageLoad),
      [databasePageLoad],
    );
    useListenable(pageLoader);
    useEffect(() {
      pageLoader?.request(0);
      return pageLoader?.dispose;
    }, [pageLoader]);
    final databaseRows =
        pageLoader == null || pageLoader.pages.isEmpty
            ? null
            : _LoadedLocalDatabasePages(
              queryKey: databaseQueryKey,
              pages: {
                for (final e in pageLoader.pages.entries) e.key: e.value.games,
              },
              totalCount: pageLoader.totalCount ?? 0,
              pageSize: _kLocalDatabaseGameQueryPageSize,
            );
    final filtered = databaseRows?.loadedGames ?? fallbackFiltered;
    final totalFilteredCount = databaseRows?.totalCount ?? filtered.length;
    final isLoadingDatabasePage = pageLoader?.isLoading ?? false;
    final boardContextGames = filtered;
    LocalBoardGamesSource? boardSource(LocalChessGame selected, int rank) {
      // A cached preview is not a complete catalog or a ranked query page.
      // Do not turn an early click into a permanently truncated Board source.
      if (databaseRows == null && allGames.length < databaseEntryCount) {
        return null;
      }
      final source =
          databaseRows == null
              ? LocalBoardGamesSource.catalog(fallbackFiltered)
              : LocalBoardGamesSource.query(
                path: selectedDatabase!.path,
                totalCount: totalFilteredCount,
                rawPgnCatalog: selectedDatabase.rawPgnCatalog,
                search: query.value,
                sortBy: _localRepositorySortField(sort.value.key),
                sortDirection: _localRepositorySortDirection(sort.value.dir),
                filter: gameFilter.value,
                playerFideId: playerFideId,
                playerAliases: List.unmodifiable(playerAliases),
              );
      source.rememberSelection(selected.id, rank);
      return source;
    }

    void selectLocalPath(String path) {
      ref.read(localChessLibraryProvider.notifier).selectPath(path);
      onSelectPath(path);
    }

    /// Builds an unfiltered whole-database save source, or explains why it cannot.
    ///
    /// Never returns a source that only covers a loaded page: an unfinished
    /// index is reported as such, and a session-only preview is replaced by an
    /// enumeration read straight from the source PGN.
    Future<LibrarySaveGameSource?> openDatabaseSaveSource(String path) async {
      // The table query may contain a search or player filter. Save to cloud
      // promises the whole database, so page the source without those filters.
      if (databasePageLoad != null && selectedDatabase != null) {
        final descriptor = selectedDatabase.rawPgnCatalog;
        final LocalDatabasePageLoad loadPage =
            descriptor != null
                ? (page) => localRawPgnCatalogPage(
                  LocalRawPgnCatalogPageQuery(
                    descriptor: descriptor,
                    pageNumber: page,
                    pageSize: _kLocalDatabaseGameQueryPageSize,
                  ),
                )
                : (page) => ref
                    .read(localChessDatabaseRepositoryProvider)
                    .localDatabaseGamesPage(
                      databasePath: path,
                      pageNumber: page,
                      pageSize: _kLocalDatabaseGameQueryPageSize,
                    );
        // Read page 0 before handing the source over: the save's total must be
        // the query's own answer, never what the table happens to have loaded
        // (clicking Save to cloud before the first page lands must not shrink
        // the upload to the session preview). The page is reused, not re-read.
        try {
          final firstPage = await loadPage(0);
          if (firstPage == null) {
            if (context.mounted) {
              showDesktopToast(
                context,
                'The local database could not be read. Refresh it and try '
                'again.',
                error: true,
              );
            }
            return null;
          }
          return LocalDatabaseSaveEnumeration(
            loadPage: loadPage,
            totalCount: firstPage.totalCount,
            pageSize: _kLocalDatabaseGameQueryPageSize,
            prefetchedPages: <int, LocalChessGameQueryPage>{0: firstPage},
          );
        } catch (error) {
          if (context.mounted) {
            showDesktopToast(
              context,
              'Could not read the whole local database: $error',
              error: true,
            );
          }
          return null;
        }
      }
      // No paged query exists yet. A running index build is transient — the
      // database is about to become fully searchable, so say so rather than
      // uploading whatever subset happens to be in memory.
      final importProgress = backgroundImportProgress;
      if (importProgress != null) {
        final percent = (importProgress.fraction * 100).round().clamp(0, 100);
        showDesktopToast(
          context,
          'This database is still being prepared ($percent%). '
          'Try Save to cloud again when it finishes.',
          error: true,
        );
        return null;
      }
      // A workspace in session-preview state holds only the file's first page
      // in memory. Enumerate the source PGN itself so the preview is never what
      // gets uploaded.
      if (path.toLowerCase().endsWith('.pgn')) {
        if (context.mounted) {
          showDesktopToast(
            context,
            'Reading the whole local database before saving...',
          );
        }
        try {
          return await openLocalDatabaseSaveEnumerationFromPgn(
            path: path,
            sourceLabel: databaseTitle,
            pageSize: _kLocalDatabaseGameQueryPageSize,
          );
        } catch (error) {
          if (context.mounted) {
            showDesktopToast(
              context,
              'Could not read the whole local database: $error',
              error: true,
            );
          }
          return null;
        }
      }
      showDesktopToast(
        context,
        'Only a single local PGN database can be saved to the cloud.',
        error: true,
      );
      return null;
    }

    /// Saves every game in the local database, regardless of table filters.
    /// The dialog pulls one bounded batch at a time.
    Future<void> saveVisible() async {
      final database = selectedDatabase;
      final path = database?.path;
      final databaseSourceName =
          database == null
              ? localChessDatabaseStemForLabel(databaseTitle)
              : localChessDatabaseStemForPath(database.path);
      if (path == null || path.trim().isEmpty) {
        showDesktopToast(
          context,
          'Open a single local database before saving it to the cloud.',
          error: true,
        );
        return;
      }
      final source = await openDatabaseSaveSource(path);
      if (source == null) return;
      try {
        if (source.totalCount <= 0) {
          if (context.mounted) {
            showDesktopToast(
              context,
              'This local database has no entries to save.',
            );
          }
          return;
        }
        if (!context.mounted) return;
        // This workspace *is* one local database, so the cloud copy is a new
        // cloud database named after the file, created inside the destination
        // folder the user picks — never a dump of these games into an existing
        // cloud database, and never a truncated page of them.
        final outcome = await showLibrarySaveToFolderDialog(
          context: context,
          ref: ref,
          gameSource: source,
          sourceLabel: databaseTitle,
          destinationMode: LibrarySaveDestinationMode.cloudOnly,
          newDatabaseName: databaseSourceName,
        );
        if (outcome == null || !outcome.didSave || !context.mounted) return;
        showDesktopToast(context, outcome.toToastMessage());
      } finally {
        source.release();
      }
    }

    useEffect(() {
      if (saveRequest <= handledSaveRequest.value) return null;
      handledSaveRequest.value = saveRequest;
      unawaited(saveVisible());
      return null;
    }, [saveRequest]);

    Future<void> pasteIntoLocalDatabase([
      ActiveDatabaseWorkspacePasteOwnership? ownership,
    ]) async {
      final effectiveOwnership =
          ownership ??
          captureActiveDatabaseWorkspacePasteOwnership(
            ref: ref,
            tabId: databaseWorkspaceTabId,
          );
      if (databaseWorkspaceTabId != null && effectiveOwnership == null) return;
      final target = selectedDatabase;
      if (target == null) {
        showDesktopToast(
          context,
          'Open a single local PGN database before pasting.',
          error: true,
        );
        return;
      }
      if (!await ensureWebPgnAccess(context, importing: true) ||
          !context.mounted) {
        return;
      }
      if (effectiveOwnership?.isCurrent == false) return;
      final clipboard = await Clipboard.getData(Clipboard.kTextPlain);
      if (effectiveOwnership?.isCurrent == false) return;
      final text = clipboard?.text?.trim();
      if (text == null || text.isEmpty) {
        if (context.mounted) {
          showDesktopToast(
            context,
            'Clipboard is empty — copy a PGN first.',
            error: true,
          );
        }
        return;
      }
      try {
        final count = await appendPgnTextToLocalChessDatabaseFile(
          repository: ref.read(localChessDatabaseRepositoryProvider),
          filePath: target.path,
          text: text,
          fallbackFingerprints: {
            for (final game in target.games)
              if (game.pgnFingerprint.trim().isNotEmpty) game.pgnFingerprint,
          },
          isCurrentOwner:
              effectiveOwnership == null
                  ? null
                  : () => effectiveOwnership.isCurrent,
        );
        if (!context.mounted) return;
        if (count <= 0) {
          final repeat = appendableLocalPgnParts(text).isNotEmpty;
          showDesktopToast(
            context,
            repeat
                ? 'Already in ${target.name}. Nothing was added.'
                : 'Clipboard does not contain a PGN with moves.',
            error: !repeat,
          );
          return;
        }
        if (onRefreshOverride != null) {
          await onRefreshOverride!();
        } else {
          final notifier = ref.read(localChessLibraryProvider.notifier);
          final refreshed = await notifier.refreshFile(target.path);
          if (!refreshed) {
            await notifier.refresh();
          }
        }
        if (!context.mounted) return;
        ref.read(localChessLibraryProvider.notifier).selectPath(target.path);
        onSelectPath(target.path);
        showDesktopToast(
          context,
          'Pasted $count ${count == 1 ? 'game' : 'games'} into ${target.name}.',
        );
      } catch (e) {
        if (!context.mounted) return;
        showDesktopToast(
          context,
          'Could not paste into local PGN: $e',
          error: true,
        );
      }
    }

    latestPasteIntoLocalDatabase.value =
        (ownership) => unawaited(pasteIntoLocalDatabase(ownership));

    void openDatabaseTree() {
      final database = selectedDatabase;
      if (database == null || openableTreeIndex == null) return;
      final override = onOpenTreeOverride;
      if (override != null) {
        override(openableTreeIndex);
        return;
      }
      _openLocalDatabaseTree(
        ref,
        database,
        title: '${database.name} Tree',
        sourceLabel: databaseTitle,
      );
    }

    void rebuildDatabaseTree() {
      // Building an opening tree is Premium; the database and its games stay
      // free. Denied => no build starts.
      if (!admitDesktopAction(
        ProviderScope.containerOf(context, listen: false),
        const DesktopAccessContext(
          feature: DesktopFeature.openingTree,
          action: DesktopAction.recompute,
          origin: DesktopDiscoveryOrigin.localFile,
        ),
        surface: 'local_files_build_tree',
      )) {
        return;
      }
      final override = onBuildTreeOverride;
      if (override != null) {
        override();
        return;
      }
      final database = selectedDatabase;
      if (database == null) return;
      ref
          .read(localChessLibraryProvider.notifier)
          .rebuildOpeningTree(database.path);
    }

    void cancelDatabaseTreeBuild() {
      final database = selectedDatabase;
      if (database == null) return;
      ref
          .read(localChessLibraryProvider.notifier)
          .cancelOpeningTreeBuild(database.path);
    }

    // Prepare uses a complete, header-only PGN catalog. Keep the query,
    // player-relative filters and source admission in this shared reader.
    final phone = phonePrep;
    if (phone != null && selectedDatabase != null) {
      return _PhonePrepCatalog(
        toolbar: phone,
        database: selectedDatabase,
        games: fallbackFiltered,
        query: query,
        search: searchController,
        filter: gameFilter.value,
        onFilter: (next) {
          gameFilter.value = next;
          onFilterChanged?.call(next);
        },
        sort: sort.value,
        onSort: (next) => sort.value = next,
        onRefresh: onRefreshOverride,
        onSelectPath: onSelectPath,
        onPaste: pasteIntoLocalDatabase,
        onSaveDatabase: saveVisible,
        tree: openableTreeIndex,
      );
    }

    // Colour is the player's: a database of nobody in particular has none.
    final hasPlayer =
        playerFideId?.trim().isNotEmpty == true || playerAliases.isNotEmpty;

    void setFilter(LocalChessGameFilter next) {
      gameFilter.value = next;
      onFilterChanged?.call(next);
    }

    Future<void> openFilterDialog() async {
      final next = await showDesktopGameFilterDialog(
        context: context,
        currentFilter:
            hasPlayer
                ? gameFilter.value.base.copyWith(
                  color: GameColorFilter.all,
                  timeControl: GameTimeControlFilter.all,
                )
                : gameFilter.value.base,
        showFormatFilter: true,
        sections: {...DesktopGameFilterSection.values}..removeAll([
          DesktopGameFilterSection.color,
          if (hasPlayer) DesktopGameFilterSection.timeControl,
        ]),
      );
      if (next == null || !context.mounted) return;
      setFilter(
        hasPlayer
            ? gameFilter.value.applyingMoreFilters(next)
            : gameFilter.value.applyingDialog(next),
      );
    }

    // The database header and its search row fold away while the table
    // scrolls, leaving a bar with the title, search and Filters.
    final headerChildren = <Widget>[
      if (showDatabaseHeader)
        _LocalHeader(
          source: source,
          node: node,
          showCountMeta: showCountMeta,
          onOpenFolder: pickFolder,
          onOpenFiles: pickFiles,
          onRefresh: () {
            if (onRefreshOverride != null) {
              unawaited(onRefreshOverride!());
              return;
            }
            unawaited(ref.read(localChessLibraryProvider.notifier).refresh());
          },
          onSave: filtered.isEmpty ? null : saveVisible,
          treeBuildProgress: treeBuildProgress,
          backgroundImportProgress: backgroundImportProgress,
          onOpenTree: openableTreeIndex == null ? null : openDatabaseTree,
          onBuildTree:
              selectedDatabase == null || openableTreeIndex != null
                  ? null
                  : rebuildDatabaseTree,
          onCancelTreeBuild:
              treeBuildProgress?.isActive == true
                  ? cancelDatabaseTreeBuild
                  : null,
          onSelectPath: selectLocalPath,
          onShowInFolder:
              selectedDatabase == null
                  ? null
                  : () => unawaited(
                    revealLocalDatabasePath(context, selectedDatabase.path),
                  ),
          onRevealFolder:
              node is LocalChessFolderNode
                  ? () => unawaited(revealLocalFolderPath(context, node.path))
                  : null,
        ),
      if (!isBrowsingFolder)
        // The table's own edge closes this row.
        Padding(
          padding:
              compactTablePadding
                  ? EdgeInsets.symmetric(
                    horizontal: PageInset.of(context),
                    vertical: 12,
                  )
                  : PageGrid.sides(context, top: 10, bottom: 8, phone: 20),
          child: Row(
            children: [
              Expanded(
                child: DesktopSearchField(
                  controller: searchController,
                  focusNode: searchFocusNode,
                  hintText: 'Players, events, openings, ECO',
                  onChanged: (value) => query.value = value,
                  onClear: () => query.value = '',
                ),
              ),
              const SizedBox(width: 8),
              DesktopGameFilterButton(
                key: const ValueKey<String>('local-chess-files-filter-button'),
                filter: gameFilter.value.base,
                // Include player-outcome (Overview W/D/L handoff)
                // so the badge reflects filters not stored on base.
                activeCountOverride:
                    hasPlayer
                        ? gameFilter.value.moreFilterCount
                        : gameFilter.value.activeFilterCount,
                label: hasPlayer ? 'More filters' : 'Filters',
                onPress: () => unawaited(openFilterDialog()),
              ),
              if (gameFilter.value.hasActiveFilters) ...[
                const SizedBox(width: 6),
                ClearDesktopGameFiltersButton(
                  key: const ValueKey<String>(
                    'local-chess-files-clear-filters',
                  ),
                  onPress: () => setFilter(LocalChessGameFilter()),
                ),
              ],
              const SizedBox(width: 8),
              const _LocalColumnsButton(),
              if (query.value.trim().isNotEmpty ||
                  gameFilter.value.hasActiveFilters) ...[
                const SizedBox(width: 8),
                DesktopToolbarCountPill(
                  key: const ValueKey<String>('local-chess-files-loaded-count'),
                  label: _localDatabaseCountLabel(
                    totalFilteredCount: totalFilteredCount,
                    databaseEntryCount: databaseEntryCount,
                    isFiltered: true,
                  ),
                ),
              ],
            ],
          ),
        ),
      if (!isBrowsingFolder && hasPlayer)
        Padding(
          padding: EdgeInsets.fromLTRB(
            PageInset.of(context),
            0,
            PageInset.of(context),
            PageGrid.space3,
          ),
          child: PlayerGamesQuickFilters(
            filter: gameFilter.value,
            onChanged: setFilter,
          ),
        ),
    ];
    final bodyChildren = <Widget>[
      if (isBrowsingFolder && node.children.isNotEmpty)
        _LocalChildrenStrip(
          folder: node,
          selectedPath: selectedPath,
          onSelect: selectLocalPath,
        ),
      if (pageLoader?.errors.containsKey(0) == true && databaseRows == null)
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Text('Could not load database rows. '),
            FButton(
              style: FButtonStyle.ghost(),
              onPress: () => pageLoader?.retry(0),
              child: const Text('Retry'),
            ),
          ],
        ),
      Expanded(
        child: GestureDetector(
          behavior: HitTestBehavior.translucent,
          // Below the rows, or in an empty database. A row's own menu wins.
          onSecondaryTapUp:
              selectedDatabase == null || hasPlayer
                  ? null
                  : (details) => unawaited(
                    _openLocalBlankMenu(
                      context,
                      details.globalPosition,
                      onPaste: pasteIntoLocalDatabase,
                    ),
                  ),
          child:
              isBrowsingFolder
                  ? _LocalFolderBrowseState(folder: node)
                  : databaseEntryCount == 0
                  ? _LocalNodeEmpty(node: node)
                  : filtered.isEmpty && isLoadingDatabasePage
                  ? const _LocalLoading()
                  : filtered.isEmpty
                  ? _LocalEmpty(
                    icon: Icons.search_off_rounded,
                    title:
                        query.value.trim().isEmpty
                            ? 'No games match these filters'
                            : 'No games match "${query.value.trim()}"',
                    message:
                        gameFilter.value.hasActiveFilters
                            ? 'Change or clear the filters above.'
                            : 'Try another player, event or opening.',
                    onOpenFolder: hasPlayer ? null : pickFolder,
                    onOpenFiles: hasPlayer ? null : pickFiles,
                  )
                  : _LocalGamesTable(
                    databaseTitle: databaseTitle,
                    database: selectedDatabase,
                    games: filtered,
                    databaseGames: boardContextGames,
                    boardSource: boardSource,
                    sort: sort.value,
                    onSortChange: (next) => sort.value = next,
                    onRefresh: onRefreshOverride,
                    onPaste: pasteIntoLocalDatabase,
                    onSaveToCloud: () => unawaited(saveVisible()),
                    onSelectPath: onSelectPath,
                    totalCount: totalFilteredCount,
                    virtualRows: databaseRows,
                    pageSize: _kLocalDatabaseGameQueryPageSize,
                    onRequestPage: (page) => pageLoader?.request(page),
                    onDemandPages: (pages) => pageLoader?.demand(pages),
                    pageErrors: pageLoader?.errors.keys.toSet() ?? const {},
                    onRetryPage: (page) => pageLoader?.retry(page),
                    compactPadding: compactTablePadding,
                  ),
        ),
      ),
    ];
    return CallbackShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        const SingleActivator(LogicalKeyboardKey.keyV, control: true):
            pasteIntoLocalDatabase,
        const SingleActivator(LogicalKeyboardKey.keyV, meta: true):
            pasteIntoLocalDatabase,
      },
      child: Focus(
        autofocus: true,
        child: FTheme(
          data: context.chessColors.forui,
          child: Container(
            color: context.chessColors.background,
            child:
                showDatabaseHeader
                    ? CollapsingHeaderLayout(
                      resetKey: selectedPath,
                      enabled: !isBrowsingFolder,
                      collapsedBar: CollapsedHeaderBar(
                        title: node.name.isEmpty ? source.label : node.name,
                        leading: _LocalBarIcon(icon: _iconFor(node)),
                        searchFocus: searchFocusNode,
                        searchTooltip: 'Search this database',
                        horizontalPadding: 14,
                        trailing: [
                          DesktopGameFilterButton(
                            key: const ValueKey<String>(
                              'local-chess-files-bar-filter-button',
                            ),
                            filter: gameFilter.value.base,
                            activeCountOverride:
                                gameFilter.value.activeFilterCount,
                            onPress: () => unawaited(openFilterDialog()),
                          ),
                        ],
                      ),
                      header: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: headerChildren,
                      ),
                      body: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: bodyChildren,
                      ),
                    )
                    : Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [...headerChildren, ...bodyChildren],
                    ),
          ),
        ),
      ),
    );
  }
}

Future<void> _openLocalBlankMenu(
  BuildContext context,
  Offset position, {
  required Future<void> Function() onPaste,
}) async {
  final paste = await showDesktopContextMenu<bool>(
    context: context,
    position: position,
    width: 220,
    entries: const [
      DesktopContextMenuItem(
        value: true,
        icon: Icons.content_paste_rounded,
        label: 'Paste games',
      ),
    ],
  );
  if (paste == true && context.mounted) await onPaste();
}

/// A table that is its page's one list (a player's Games) shows its scrollbar
/// at the page's edge, over the margin, like every other page.
Widget _pageScrollbar({
  required ScrollController? controller,
  required Widget child,
}) =>
    controller == null
        ? child
        : Scrollbar(
          controller: controller,
          notificationPredicate: (n) => n.metrics.axis == Axis.vertical,
          child: child,
        );

Widget _tableScrollbar(
  BuildContext context, {
  required ScrollController controller,
  required bool onPage,
  required Widget child,
}) =>
    onPage
        ? ScrollConfiguration(
          behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
          child: child,
        )
        : Scrollbar(
          controller: controller,
          thumbVisibility: true,
          child: child,
        );

class _LocalHeader extends StatelessWidget {
  const _LocalHeader({
    required this.source,
    required this.node,
    required this.showCountMeta,
    required this.onOpenFolder,
    required this.onOpenFiles,
    required this.onRefresh,
    required this.onSave,
    required this.treeBuildProgress,
    required this.backgroundImportProgress,
    required this.onOpenTree,
    required this.onBuildTree,
    required this.onCancelTreeBuild,
    required this.onSelectPath,
    this.onShowInFolder,
    this.onRevealFolder,
  });

  final LocalChessSource source;
  final LocalChessNode node;
  final bool showCountMeta;
  final VoidCallback onOpenFolder;
  final VoidCallback onOpenFiles;
  final VoidCallback onRefresh;
  final VoidCallback? onSave;
  final LocalChessTreeBuildProgress? treeBuildProgress;
  final LocalChessScanProgress? backgroundImportProgress;
  final VoidCallback? onOpenTree;
  final VoidCallback? onBuildTree;
  final VoidCallback? onCancelTreeBuild;
  final ValueChanged<String> onSelectPath;

  /// Reveals the open database's own file in the OS file manager. `null` when
  /// the selected node is not a single local database file.
  final VoidCallback? onShowInFolder;

  /// Reveals the open FOLDER itself in the OS file manager. `null` when the
  /// selected node is not a folder.
  final VoidCallback? onRevealFolder;

  @override
  Widget build(BuildContext context) {
    final selectedDatabase = selectedLocalChessDatabaseFile(node);
    final showInFolder = onShowInFolder;
    final isDatabaseView = selectedDatabase != null;
    final (gameCount, fileCount, unsupportedCount) = switch (node) {
      LocalChessFolderNode(
        :final gameCount,
        :final fileCount,
        :final unsupportedCount,
      ) =>
        (gameCount, fileCount, unsupportedCount),
      LocalChessFileNode(:final gameCount, :final isPlayable) => (
        gameCount,
        1,
        isPlayable ? 0 : 1,
      ),
      _ => (0, 0, 0),
    };
    // The entry count is hidden when embedded where the game count is already
    // surfaced (e.g. the Players Games tab). The internal "indexed positions"
    // metric is never shown — it reads as redundant in every context. Tree-build
    // progress and the "recognized only" note stay.
    final metaParts = <String>[];
    final treeProgress = treeBuildProgress;
    if (selectedDatabase == null) {
      if (showCountMeta) {
        metaParts.add(
          '$fileCount files · ${localChessEntryCountLabel(gameCount)}',
        );
      }
    } else {
      if (showCountMeta) {
        metaParts.add(localChessEntryCountLabel(selectedDatabase.gameCount));
      }
      if (backgroundImportProgress != null) {
        metaParts.add('search setup ${backgroundImportProgress!.percent}%');
      }
      if (treeProgress?.isActive == true) {
        metaParts.add('tree ${treeProgress!.percent}%');
      } else if (treeProgress?.phase == LocalChessTreeBuildPhase.failed) {
        metaParts.add('tree rebuild failed');
      }
    }
    if (unsupportedCount != 0) {
      metaParts.add('$unsupportedCount recognized only');
    }
    final meta = metaParts.join(' · ');
    return LibraryChromeBar(
      icon: _iconFor(node),
      title: node.name.isEmpty ? source.label : node.name,
      meta: meta,
      badge:
          isDatabaseView
              ? Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: context.chessColors.hover.withValues(alpha: 0.9),
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(
                    color: context.chessColors.divider.withValues(alpha: 0.85),
                  ),
                ),
                child: Text(
                  'Local',
                  style: TextStyle(
                    color: context.chessColors.secondary,
                    fontSize: 9.5,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.2,
                    height: 1,
                  ),
                ),
              )
              : null,
      bottom:
          isDatabaseView
              ? null
              : _Breadcrumb(
                source: source,
                node: node,
                onSelectPath: onSelectPath,
              ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (!isDatabaseView) ...[
            _HeaderAction(
              tooltip: 'Open another local folder',
              icon: Icons.folder_open_outlined,
              onPress: onOpenFolder,
            ),
            const SizedBox(width: 2),
            _HeaderAction(
              tooltip: 'Open local chess files',
              icon: Icons.file_open_outlined,
              onPress: onOpenFiles,
            ),
            const SizedBox(width: 2),
            _HeaderAction(
              tooltip: 'Rescan this local source',
              icon: Icons.refresh_rounded,
              onPress: onRefresh,
            ),
            if (onRevealFolder != null) ...[
              const SizedBox(width: 2),
              _HeaderAction(
                tooltip: kLocalDatabaseShowInFolderLabel,
                icon: Icons.folder_open_outlined,
                onPress: onRevealFolder!,
              ),
            ],
            const SizedBox(width: 6),
          ],
          if (isDatabaseView) ...[
            LocalTreeActionButton(
              progress: treeBuildProgress,
              onOpen: onOpenTree,
              onBuild: onBuildTree,
              onCancel: onCancelTreeBuild,
            ),
            const SizedBox(width: 2),
            if (showInFolder != null)
              _HeaderAction(
                tooltip: kLocalDatabaseShowInFolderLabel,
                icon: Icons.folder_open_outlined,
                onPress: showInFolder,
              ),
            const SizedBox(width: 6),
          ],
          DesktopToolbarPillButton(
            label: 'Save to cloud',
            icon: Icons.library_add_outlined,
            onPress: onSave,
            tone: DesktopToolbarPillTone.primary,
            tooltip:
                onSave == null
                    ? 'No parsed local entries here'
                    : 'Save the whole local database to your cloud library',
          ),
        ],
      ),
    );
  }
}

class _HeaderAction extends StatelessWidget {
  const _HeaderAction({
    required this.tooltip,
    required this.icon,
    required this.onPress,
  });

  final String tooltip;
  final IconData icon;
  final VoidCallback onPress;

  @override
  Widget build(BuildContext context) {
    return DesktopTooltip(
      message: tooltip,
      child: FButton.icon(onPress: onPress, child: Icon(icon, size: 16)),
    );
  }
}

class _Breadcrumb extends StatelessWidget {
  const _Breadcrumb({
    required this.source,
    required this.node,
    required this.onSelectPath,
  });

  final LocalChessSource source;
  final LocalChessNode node;
  final ValueChanged<String> onSelectPath;

  @override
  Widget build(BuildContext context) {
    final nodes = source.breadcrumbNodesForPath(node.path);
    return Wrap(
      spacing: 6,
      runSpacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        for (var i = 0; i < nodes.length; i++) ...[
          if (i > 0)
            Icon(
              Icons.chevron_right_rounded,
              size: 13,
              color: context.chessColors.muted,
            ),
          _BreadcrumbSegment(
            label: i == 0 ? source.label : nodes[i].name,
            isCurrent: i == nodes.length - 1,
            onPress: () => onSelectPath(nodes[i].path),
          ),
        ],
      ],
    );
  }
}

class _BreadcrumbSegment extends StatelessWidget {
  const _BreadcrumbSegment({
    required this.label,
    required this.isCurrent,
    required this.onPress,
  });

  final String label;
  final bool isCurrent;
  final VoidCallback onPress;

  @override
  Widget build(BuildContext context) {
    final text = ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 220),
      child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
    );

    if (isCurrent) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
        child: DefaultTextStyle.merge(
          style: TextStyle(
            color: context.chessColors.secondary,
            fontSize: 11,
            fontWeight: FontWeight.w600,
          ),
          child: text,
        ),
      );
    }

    return FButton(
      style: _breadcrumbButtonStyle(context),
      mainAxisSize: MainAxisSize.min,
      onPress: onPress,
      child: text,
    );
  }
}

FBaseButtonStyle Function(FButtonStyle style) _breadcrumbButtonStyle(
  BuildContext context,
) {
  return FButtonStyle.ghost(
    (style) => style.copyWith(
      decoration: FWidgetStateMap({
        WidgetState.hovered | WidgetState.pressed: BoxDecoration(
          color: context.chessColors.hover,
          borderRadius: BorderRadius.circular(5),
        ),
        WidgetState.any: BoxDecoration(borderRadius: BorderRadius.circular(5)),
      }),
      contentStyle:
          (content) => content.copyWith(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
            textStyle: FWidgetStateMap({
              WidgetState.hovered | WidgetState.pressed: TextStyle(
                color: context.chessColors.foreground,
                fontSize: 11,
                fontWeight: FontWeight.w600,
              ),
              WidgetState.any: TextStyle(
                color: context.chessColors.muted,
                fontSize: 11,
                fontWeight: FontWeight.w500,
              ),
            }),
          ),
    ),
  );
}

class _LocalChildrenStrip extends StatelessWidget {
  const _LocalChildrenStrip({
    required this.folder,
    required this.selectedPath,
    required this.onSelect,
  });

  final LocalChessFolderNode folder;
  final String selectedPath;
  final ValueChanged<String> onSelect;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 112,
      child: DesktopScrollHost(
        child: ListView.separated(
          physics: const DesktopScrollPhysics(),
          scrollDirection: Axis.horizontal,
          padding: PageGrid.sides(context, top: 2, bottom: 12, phone: 20),
          itemCount: folder.children.length,
          separatorBuilder: (_, __) => const SizedBox(width: 8),
          itemBuilder: (context, i) {
            final child = folder.children[i];
            return _LocalChildCard(
              node: child,
              selected: child.path == selectedPath,
              onTap: () => onSelect(child.path),
            );
          },
        ),
      ),
    );
  }
}

class _LocalChildCard extends StatelessWidget {
  const _LocalChildCard({
    required this.node,
    required this.selected,
    required this.onTap,
  });

  final LocalChessNode node;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final meta = switch (node) {
      LocalChessFolderNode(:final fileCount, :final gameCount) =>
        '$fileCount files · ${localChessEntryCountLabel(gameCount)}',
      LocalChessFileNode(
        status: LocalChessFileStatus.parsed,
        :final gameCount,
      ) =>
        localChessEntryCountLabel(gameCount),
      LocalChessFileNode(:final message) => message ?? 'recognized only',
      _ => '',
    };
    return SizedBox(
      width: 220,
      child: FButton(
        style: _localChildCardButtonStyle(context, selected: selected),
        mainAxisSize: MainAxisSize.max,
        onPress: onTap,
        child: Row(
          children: [
            Icon(_iconFor(node), size: 18, color: context.chessColors.accent),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    node.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: context.chessColors.foreground,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    meta,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: context.chessColors.muted,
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

FBaseButtonStyle Function(FButtonStyle style) _localChildCardButtonStyle(
  BuildContext context, {
  required bool selected,
}) {
  return FButtonStyle.ghost(
    (style) => style.copyWith(
      decoration: FWidgetStateMap({
        WidgetState.hovered | WidgetState.pressed: BoxDecoration(
          color: context.chessColors.hover,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color:
                selected
                    ? context.chessColors.accent.withValues(alpha: 0.55)
                    : context.chessColors.foreground.withValues(alpha: 0.12),
          ),
        ),
        WidgetState.focused: BoxDecoration(
          color: context.chessColors.hover,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: context.chessColors.accent.withValues(alpha: 0.70),
          ),
        ),
        WidgetState.any: BoxDecoration(
          color: context.chessColors.panel,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color:
                selected
                    ? context.chessColors.accent.withValues(alpha: 0.45)
                    : context.chessColors.divider,
          ),
        ),
      }),
      contentStyle:
          (content) => content.copyWith(padding: const EdgeInsets.all(12)),
    ),
  );
}

enum _LocalGameRowAction { gameInfo, copyPgn, pasteGames, saveToCloud, delete }

Future<void> _showLocalGameColumns(
  BuildContext context,
  WidgetRef ref,
  Offset position,
) async {
  final layoutNotifier = ref.read(localGameGridLayoutProvider.notifier);
  final current = ref.read(localGameGridLayoutProvider);
  final choice = await showDesktopContextMenu<String>(
    context: context,
    position: position,
    entries: [
      for (final id in current.order)
        DesktopContextMenuItem(
          value: id,
          icon:
              current.hidden.contains(id)
                  ? Icons.check_box_outline_blank
                  : Icons.check_box_outlined,
          label: _localColumnLabel(_LocalGamesSortKey.values.byName(id)),
          enabled: id != 'originalOrder',
        ),
      const DesktopContextMenuDivider(),
      const DesktopContextMenuItem(
        value: 'reset',
        icon: Icons.restart_alt,
        label: 'Reset columns',
      ),
    ],
  );
  if (!context.mounted || choice == null) return;
  if (choice == 'reset') {
    layoutNotifier.reset();
    return;
  }
  final hidden = {...ref.read(localGameGridLayoutProvider).hidden};
  if (!hidden.remove(choice)) hidden.add(choice);
  layoutNotifier.update(
    ref.read(localGameGridLayoutProvider).copyWith(hidden: hidden),
  );
  unawaited(layoutNotifier.save());
}

class _LocalColumnsButton extends ConsumerWidget {
  const _LocalColumnsButton();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return DesktopToolbarPillButton(
      label: 'Columns',
      icon: Icons.view_column_outlined,
      tooltip:
          'Show, hide or reset columns. Drag headers to reorder or double-click an edge to fit loaded rows.',
      onPress: () {
        final box = context.findRenderObject();
        if (box is RenderBox) {
          unawaited(
            _showLocalGameColumns(
              context,
              ref,
              box.localToGlobal(Offset(0, box.size.height)),
            ),
          );
        }
      },
    );
  }
}

class _LocalGamesTable extends HookConsumerWidget {
  const _LocalGamesTable({
    required this.databaseTitle,
    required this.database,
    required this.games,
    required this.databaseGames,
    required this.boardSource,
    required this.sort,
    required this.onSortChange,
    required this.onRefresh,
    required this.onPaste,
    required this.onSaveToCloud,
    required this.onSelectPath,
    required this.totalCount,
    required this.virtualRows,
    required this.pageSize,
    required this.onRequestPage,
    required this.onDemandPages,
    required this.pageErrors,
    required this.onRetryPage,
    required this.compactPadding,
  });

  final String databaseTitle;
  final LocalChessFileNode? database;
  final List<LocalChessGame> games;
  final List<LocalChessGame> databaseGames;
  final LocalBoardGamesSource? Function(LocalChessGame, int) boardSource;
  final _LocalGamesSortConfig sort;
  final ValueChanged<_LocalGamesSortConfig> onSortChange;
  final Future<void> Function()? onRefresh;
  final Future<void> Function() onPaste;

  /// Whole-database cloud save, owned by the view that knows the paging query.
  final VoidCallback onSaveToCloud;
  final ValueChanged<String> onSelectPath;
  final int totalCount;
  final _LoadedLocalDatabasePages? virtualRows;
  final int pageSize;
  final ValueChanged<int> onRequestPage;
  final ValueChanged<Iterable<int>> onDemandPages;
  final Set<int> pageErrors;
  final ValueChanged<int> onRetryPage;
  final bool compactPadding;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final controller = useDesktopScrollController();
    final focusNode = useFocusNode(debugLabel: 'local-pgn-games-table');
    final scheduledPages = useRef<Set<int>>(<int>{});
    final pendingSelectionIndex = useRef<int?>(null);
    final horizontalController = useDesktopScrollController();
    final layout = ref.watch(localGameGridLayoutProvider);
    final layoutNotifier = ref.read(localGameGridLayoutProvider.notifier);
    final columns =
        layout.visible
            .map((id) => _LocalGamesSortKey.values.byName(id))
            .toList();
    final resizedColumnWidths = {
      for (final e in layout.widths.entries)
        _LocalGamesSortKey.values.byName(e.key): e.value,
    };
    final headerCellKeys = useMemoized(
      () => {for (final key in _kLocalGameColumnOrder) key: GlobalKey()},
    );
    void setWidth(_LocalGamesSortKey key, double width) {
      layoutNotifier.update(
        ref
            .read(localGameGridLayoutProvider)
            .copyWith(
              widths: {
                ...ref.read(localGameGridLayoutProvider).widths,
                key.name: width.clamp(_localGamesColumnMinWidth(key), 2400.0),
              },
            ),
      );
    }

    void startColumnResize(_LocalGamesSortKey key) {
      final box = headerCellKeys[key]?.currentContext?.findRenderObject();
      if (box is RenderBox && box.hasSize) setWidth(key, box.size.width);
    }

    void updateColumnResize(_LocalGamesSortKey key, double delta) {
      final current = ref.read(localGameGridLayoutProvider).widths[key.name];
      if (current != null) setWidth(key, current + delta);
    }

    void autoFitColumn(_LocalGamesSortKey key) {
      // Bounded to the loaded page window; never scan/hydrate a whole database.
      double widest = 0;
      final samples = <String>[
        key.name.toUpperCase(),
        for (final game in games.take(400)) _localColumnText(game, key),
      ];
      for (final text in samples) {
        final painter = TextPainter(
          text: TextSpan(
            text: text,
            style: DefaultTextStyle.of(
              context,
            ).style.copyWith(fontSize: 13, fontWeight: FontWeight.w600),
          ),
          textDirection: Directionality.of(context),
          textScaler: MediaQuery.textScalerOf(context),
        )..layout();
        if (painter.width > widest) widest = painter.width;
        painter.dispose();
      }
      setWidth(
        key,
        widest +
            (key == _LocalGamesSortKey.white || key == _LocalGamesSortKey.black
                ? 60
                : 28),
      );
      unawaited(layoutNotifier.save());
    }

    void reorderColumn(_LocalGamesSortKey source, _LocalGamesSortKey target) {
      final order = [...ref.read(localGameGridLayoutProvider).order];
      final targetIndex = order.indexOf(target.name);
      order.remove(source.name);
      order.insert(targetIndex, source.name);
      layoutNotifier.update(
        ref.read(localGameGridLayoutProvider).copyWith(order: order),
      );
      unawaited(layoutNotifier.save());
    }

    final openableTreeIndex =
        database?.openingTreeIndex?.isUsable == true
            ? database!.openingTreeIndex
            : null;
    final selectedId = useState<String?>(null);
    final selectedIds = useState<Set<String>>(<String>{});
    final selectionAnchor = useState<int?>(null);
    final selectionExtent = useState<int?>(null);
    final visibleIds = useMemoized(
      () => games.map((game) => game.id).toList(growable: false),
      [games],
    );
    final idToIndex = useMemoized(
      () => <String, int>{
        for (var i = 0; i < games.length; i++) games[i].id: i,
      },
      [games],
    );
    final rowIndexById = useMemoized(
      () => <String, int>{
        for (var i = 0; i < games.length; i++)
          games[i].id: virtualRows?.indexOfGame(games[i].id) ?? i,
      },
      [games, virtualRows],
    );
    final itemCount = virtualRows?.totalCount ?? totalCount;
    useEffect(() {
      var active = true;
      var scheduled = false;
      void scheduleDemand() {
        if (scheduled) return;
        scheduled = true;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          scheduled = false;
          if (!active ||
              !context.mounted ||
              !controller.hasClients ||
              virtualRows == null ||
              itemCount == 0) {
            return;
          }
          final position = controller.position;
          final first = (position.pixels / _kLocalGameRowHeight).floor().clamp(
            0,
            itemCount - 1,
          );
          final last = ((position.pixels + position.viewportDimension) /
                  _kLocalGameRowHeight)
              .floor()
              .clamp(first, itemCount - 1);
          onDemandPages([
            for (var p = first ~/ pageSize; p <= last ~/ pageSize; p++) p,
          ]);
        });
      }

      controller.addListener(scheduleDemand);
      scheduleDemand();
      return () {
        active = false;
        controller.removeListener(scheduleDemand);
      };
    }, [controller, virtualRows, itemCount, onDemandPages]);

    LocalChessGame? gameAt(int index) {
      final rows = virtualRows;
      if (rows != null) return rows.gameAt(index);
      return index >= 0 && index < games.length ? games[index] : null;
    }

    void requestPageForIndex(int index) {
      final rows = virtualRows;
      if (rows == null || index < 0 || index >= rows.totalCount) return;
      final pageNumber = index ~/ pageSize;
      if (rows.hasPage(pageNumber) || !scheduledPages.value.add(pageNumber)) {
        return;
      }
      WidgetsBinding.instance.addPostFrameCallback((_) {
        scheduledPages.value.remove(pageNumber);
        if (context.mounted) onRequestPage(pageNumber);
      });
    }

    final clampedSelectedIds = _clampLocalSelection(
      selectedIds.value,
      visibleIds,
    );
    final effectiveSelectedIds =
        clampedSelectedIds.isNotEmpty
            ? clampedSelectedIds
            : selectedId.value == null
            ? const <String>{}
            : <String>{selectedId.value!};

    List<LocalChessGame> currentSelectedGames() {
      return _localGamesForSelection(
        games: games,
        idToIndex: idToIndex,
        selectedIds: effectiveSelectedIds,
        selectedId: selectedId.value,
      );
    }

    useEffect(() {
      if (games.isEmpty) {
        selectedId.value = null;
        selectedIds.value = <String>{};
        selectionAnchor.value = null;
        selectionExtent.value = null;
      } else if (selectedId.value != null &&
          !visibleIds.contains(selectedId.value)) {
        selectedId.value = null;
        selectedIds.value = clampedSelectedIds;
        selectionAnchor.value = null;
        selectionExtent.value = null;
      } else if (clampedSelectedIds.length != selectedIds.value.length) {
        selectedIds.value = clampedSelectedIds;
      }
      return null;
    }, [games]);

    useEffect(() {
      final index = pendingSelectionIndex.value;
      if (index == null) return null;
      final game = gameAt(index);
      if (game == null) return null;
      pendingSelectionIndex.value = null;
      selectedId.value = game.id;
      selectedIds.value = <String>{};
      selectionAnchor.value = index;
      selectionExtent.value = index;
      return null;
    }, [games, virtualRows]);

    void scrollToIndex(int index) {
      if (!controller.hasClients) return;
      final position = controller.position;
      if (!position.hasViewportDimension) return;
      final viewport = position.viewportDimension;
      final pixels = position.pixels;
      final rowTop = index * _kLocalGameRowHeight;
      final rowBottom = rowTop + _kLocalGameRowHeight;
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

    void selectIndex(int index, {bool toggle = false, bool range = false}) {
      if (itemCount <= 0) return;
      final next = index.clamp(0, itemCount - 1).toInt();
      final game = gameAt(next);
      if (game == null) {
        pendingSelectionIndex.value = next;
        requestPageForIndex(next);
        scrollToIndex(next);
        return;
      }
      final id = game.id;
      if (range) {
        final anchor = selectionAnchor.value ?? next;
        final start = anchor < next ? anchor : next;
        final end = anchor < next ? next : anchor;
        selectedIds.value = {
          for (var i = start; i <= end; i++)
            if (gameAt(i) case final game?) game.id,
        };
        selectedId.value = id;
        selectionExtent.value = next;
      } else if (toggle) {
        final updated = Set<String>.of(effectiveSelectedIds);
        if (!updated.add(id)) updated.remove(id);
        selectedIds.value = updated;
        selectedId.value = id;
        selectionAnchor.value = next;
        selectionExtent.value = next;
      } else {
        selectedId.value = id;
        selectedIds.value = <String>{};
        selectionAnchor.value = next;
        selectionExtent.value = next;
      }
      scrollToIndex(next);
      focusNode.requestFocus();
    }

    bool moveSelection(int delta, {bool range = false}) {
      if (itemCount <= 0) return false;
      final current =
          selectionExtent.value ?? rowIndexById[selectedId.value ?? ''] ?? -1;
      final next =
          (current < 0 ? 0 : current + delta).clamp(0, itemCount - 1).toInt();
      selectIndex(next, range: range);
      return true;
    }

    bool selectBoundary(int index, {bool range = false}) {
      if (itemCount <= 0) return false;
      selectIndex(index, range: range);
      return true;
    }

    bool openSelectedGame() {
      if (games.isEmpty) return false;
      final index = idToIndex[selectedId.value ?? ''] ?? -1;
      final game = games[index < 0 ? 0 : index];
      _openLocalGame(
        ref,
        context,
        game,
        sourceLabel: databaseTitle,
        databaseGames: databaseGames,
        localOpeningTreeIndex: openableTreeIndex,
        boardSource: boardSource(game, rowIndexById[game.id] ?? 0),
        onRefresh: onRefresh,
      );
      return true;
    }

    KeyEventResult handleTableKey(FocusNode node, KeyEvent event) {
      if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
        return KeyEventResult.ignored;
      }
      final pressed = HardwareKeyboard.instance.logicalKeysPressed;
      final hasShortcutModifier =
          pressed.contains(LogicalKeyboardKey.control) ||
          pressed.contains(LogicalKeyboardKey.controlLeft) ||
          pressed.contains(LogicalKeyboardKey.controlRight) ||
          pressed.contains(LogicalKeyboardKey.meta) ||
          pressed.contains(LogicalKeyboardKey.metaLeft) ||
          pressed.contains(LogicalKeyboardKey.metaRight) ||
          pressed.contains(LogicalKeyboardKey.alt) ||
          pressed.contains(LogicalKeyboardKey.altLeft) ||
          pressed.contains(LogicalKeyboardKey.altRight);
      if (hasShortcutModifier) return KeyEventResult.ignored;
      final shift =
          pressed.contains(LogicalKeyboardKey.shift) ||
          pressed.contains(LogicalKeyboardKey.shiftLeft) ||
          pressed.contains(LogicalKeyboardKey.shiftRight);
      final handled = switch (event.logicalKey) {
        LogicalKeyboardKey.arrowDown => moveSelection(1, range: shift),
        LogicalKeyboardKey.arrowUp => moveSelection(-1, range: shift),
        LogicalKeyboardKey.home => selectBoundary(0, range: shift),
        LogicalKeyboardKey.end => selectBoundary(itemCount - 1, range: shift),
        LogicalKeyboardKey.enter ||
        LogicalKeyboardKey.numpadEnter when !shift => openSelectedGame(),
        _ => false,
      };
      return handled ? KeyEventResult.handled : KeyEventResult.ignored;
    }

    Future<void> copySelectedGames({List<LocalChessGame>? scope}) =>
        _copyLocalGames(context, scope ?? currentSelectedGames());

    Future<void> deleteSelectedGames({List<LocalChessGame>? scope}) =>
        _deleteLocalGames(
          context,
          ref,
          target: database,
          gamesToDelete: scope ?? currentSelectedGames(),
          onRefresh: onRefresh,
          onSelectPath: onSelectPath,
          clearSelection: () {
            selectedIds.value = <String>{};
            selectedId.value = null;
          },
        );

    Future<void> openRowMenu(LocalChessGame game, Offset position) async {
      final rowIndex = rowIndexById[game.id] ?? -1;
      if (rowIndex < 0) return;
      final rowScope =
          effectiveSelectedIds.contains(game.id)
              ? currentSelectedGames()
              : <LocalChessGame>[game];
      if (!effectiveSelectedIds.contains(game.id)) {
        selectIndex(rowIndex);
      }
      final action = await showDesktopContextMenu<_LocalGameRowAction>(
        context: context,
        position: position,
        width: 220,
        entries: [
          const DesktopContextMenuItem(
            value: _LocalGameRowAction.gameInfo,
            icon: Icons.info_outline_rounded,
            label: 'Game info',
          ),
          const DesktopContextMenuItem(
            value: _LocalGameRowAction.copyPgn,
            icon: Icons.content_copy_rounded,
            label: 'Copy PGN',
          ),
          DesktopContextMenuItem(
            value: _LocalGameRowAction.pasteGames,
            icon: Icons.content_paste_rounded,
            label: 'Paste games',
            enabled: database != null,
          ),
          const DesktopContextMenuItem(
            value: _LocalGameRowAction.saveToCloud,
            icon: Icons.library_add_outlined,
            label: 'Save To Cloud',
          ),
          const DesktopContextMenuDivider(),
          DesktopContextMenuItem(
            value: _LocalGameRowAction.delete,
            icon: Icons.delete_outline_rounded,
            label: 'Delete game',
            destructive: true,
            enabled: database != null,
          ),
        ],
      );
      if (action == null || !context.mounted) return;
      switch (action) {
        case _LocalGameRowAction.gameInfo:
          // A player's downloaded games are replaced by the next sync, so
          // an edit there would not last.
          unawaited(
            database == null || compactPadding
                ? showLocalGameInfoDialog(context, game)
                : showLocalGameDetailsEditor(
                  context,
                  ref,
                  game,
                  onRefresh: onRefresh,
                ),
          );
        case _LocalGameRowAction.copyPgn:
          unawaited(copySelectedGames(scope: rowScope));
        case _LocalGameRowAction.pasteGames:
          unawaited(onPaste());
        case _LocalGameRowAction.saveToCloud:
          // The row action names the same destination as the header action: a
          // NEW cloud database named after this local database. Saving only the
          // clicked or selected rows would create a database under the
          // database's own name holding a fraction of it, so it saves the whole
          // database just like the header button.
          onSaveToCloud();
        case _LocalGameRowAction.delete:
          unawaited(deleteSelectedGames(scope: rowScope));
      }
    }

    return CallbackShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        const SingleActivator(LogicalKeyboardKey.keyC, control: true):
            () => unawaited(copySelectedGames()),
        const SingleActivator(LogicalKeyboardKey.keyC, meta: true):
            () => unawaited(copySelectedGames()),
        const SingleActivator(LogicalKeyboardKey.keyA, control: true): () {
          selectedIds.value = visibleIds.toSet();
          if (games.isNotEmpty) selectedId.value = games.last.id;
        },
        const SingleActivator(LogicalKeyboardKey.keyA, meta: true): () {
          selectedIds.value = visibleIds.toSet();
          if (games.isNotEmpty) selectedId.value = games.last.id;
        },
        const SingleActivator(LogicalKeyboardKey.delete):
            () => unawaited(deleteSelectedGames()),
        const SingleActivator(LogicalKeyboardKey.backspace):
            () => unawaited(deleteSelectedGames()),
      },
      child: Focus(
        focusNode: focusNode,
        canRequestFocus: true,
        onKeyEvent: handleTableKey,
        child: _pageScrollbar(
          controller: compactPadding ? controller : null,
          child: Padding(
            padding:
                compactPadding
                    ? EdgeInsets.symmetric(horizontal: PageInset.of(context))
                    : PageGrid.sides(context, top: 4, bottom: 20, phone: 20),
            child: Column(
              children: [
                Expanded(
                  child: Container(
                    decoration: BoxDecoration(
                      color: context.chessColors.panel,
                      borderRadius:
                          compactPadding ? null : BorderRadius.circular(10),
                      border:
                          compactPadding
                              ? null
                              : Border.all(color: context.chessColors.divider),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: LayoutBuilder(
                      builder: (context, constraints) {
                        final resolved = _resolveLocalColumnWidths(
                          columns,
                          resizedColumnWidths,
                          constraints.maxWidth - 22,
                        );
                        final columnWidths = <int, TableColumnWidth>{
                          for (var i = 0; i < resolved.length; i++)
                            i: FixedColumnWidth(resolved[i]),
                        };
                        final contentWidth = resolved.fold<double>(
                          22,
                          (sum, width) => sum + width,
                        );
                        return Scrollbar(
                          controller: horizontalController,
                          thumbVisibility: true,
                          notificationPredicate:
                              (n) => n.metrics.axis == Axis.horizontal,
                          child: SingleChildScrollView(
                            controller: horizontalController,
                            scrollDirection: Axis.horizontal,
                            child: SizedBox(
                              width: contentWidth,
                              height: constraints.maxHeight,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  _LocalGamesHeaderRow(
                                    labelColor:
                                        compactPadding
                                            ? context.chessColors.secondary
                                            : context.chessColors.metadata,
                                    sort: sort,
                                    onSortChange: onSortChange,
                                    columnWidths: columnWidths,
                                    columns: columns,
                                    headerCellKeys: headerCellKeys,
                                    onReorder: reorderColumn,
                                    onColumns:
                                        (position) => _showLocalGameColumns(
                                          context,
                                          ref,
                                          position,
                                        ),
                                    onResizeEnd:
                                        () => unawaited(layoutNotifier.save()),
                                    onResizeStart: startColumnResize,
                                    onResizeUpdate: updateColumnResize,
                                    onResizeReset: autoFitColumn,
                                  ),
                                  Divider(
                                    height: 1,
                                    color: context.chessColors.divider,
                                  ),
                                  Expanded(
                                    child: _tableScrollbar(
                                      context,
                                      controller: controller,
                                      onPage: compactPadding,
                                      child: ListView.builder(
                                        key: const ValueKey(
                                          'local-games-table-list',
                                        ),
                                        controller: controller,
                                        physics: const DesktopScrollPhysics(),
                                        itemExtent: _kLocalGameRowHeight,
                                        itemCount: itemCount,
                                        itemBuilder: (context, index) {
                                          final game = gameAt(index);
                                          if (game == null) {
                                            if (pageErrors.contains(
                                              index ~/ pageSize,
                                            )) {
                                              return Row(
                                                children: [
                                                  const SizedBox(width: 12),
                                                  const Text(
                                                    'Could not load rows. ',
                                                  ),
                                                  FButton(
                                                    style: FButtonStyle.ghost(),
                                                    onPress:
                                                        () => onRetryPage(
                                                          index ~/ pageSize,
                                                        ),
                                                    child: const Text('Retry'),
                                                  ),
                                                ],
                                              );
                                            }
                                            return _LocalGamesPlaceholderRow(
                                              index: index,
                                              columnWidths: columnWidths,
                                              columns: columns,
                                            );
                                          }
                                          return _LocalGamesDataRow(
                                            key: ValueKey(
                                              'local-game-table-${game.id}',
                                            ),
                                            index: index,
                                            game: game,
                                            metadataColor:
                                                compactPadding
                                                    ? context.chessColors.hint
                                                    : context
                                                        .chessColors
                                                        .metadata,
                                            selected: effectiveSelectedIds
                                                .contains(game.id),
                                            columnWidths: columnWidths,
                                            columns: columns,
                                            onTapDown: (details) {
                                              final keys =
                                                  HardwareKeyboard
                                                      .instance
                                                      .logicalKeysPressed;
                                              selectIndex(
                                                index,
                                                toggle:
                                                    keys.contains(
                                                      LogicalKeyboardKey
                                                          .controlLeft,
                                                    ) ||
                                                    keys.contains(
                                                      LogicalKeyboardKey
                                                          .controlRight,
                                                    ) ||
                                                    keys.contains(
                                                      LogicalKeyboardKey
                                                          .metaLeft,
                                                    ) ||
                                                    keys.contains(
                                                      LogicalKeyboardKey
                                                          .metaRight,
                                                    ),
                                                range:
                                                    LibraryMultiSelect.rangeModifierPressed(
                                                      keys,
                                                    ),
                                              );
                                            },
                                            onDoubleTap: () {
                                              selectIndex(index);
                                              _openLocalGame(
                                                ref,
                                                context,
                                                game,
                                                sourceLabel: databaseTitle,
                                                databaseGames: databaseGames,
                                                localOpeningTreeIndex:
                                                    openableTreeIndex,
                                                boardSource: boardSource(
                                                  game,
                                                  index,
                                                ),
                                                onRefresh: onRefresh,
                                              );
                                            },
                                            onSecondaryTapUp:
                                                (details) => unawaited(
                                                  openRowMenu(
                                                    game,
                                                    details.globalPosition,
                                                  ),
                                                ),
                                          );
                                        },
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        );
                      },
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

const double _kLocalGameRowHeight = 44;

/// Rows per page for the database table. Shared with the whole-database cloud
/// save so the upload enumerates the table's own paging (`Save to cloud` used
/// to stop at whatever this page size had loaded).
const int _kLocalDatabaseGameQueryPageSize = kLocalDatabaseSaveBatchSize;
const String _kLocalDatabaseTreeStartingFen =
    'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1';

class _LoadedLocalDatabasePages {
  const _LoadedLocalDatabasePages({
    required this.queryKey,
    required this.pages,
    required this.totalCount,
    required this.pageSize,
  });

  final String queryKey;
  final Map<int, List<LocalChessGame>> pages;
  final int totalCount;
  final int pageSize;

  bool get hasRows => pages.values.any((page) => page.isNotEmpty);

  List<LocalChessGame> get loadedGames {
    final pageNumbers = pages.keys.toList(growable: false)..sort();
    return List<LocalChessGame>.unmodifiable(<LocalChessGame>[
      for (final pageNumber in pageNumbers) ...pages[pageNumber]!,
    ]);
  }

  bool hasPage(int pageNumber) => pages.containsKey(pageNumber);

  LocalChessGame? gameAt(int index) {
    if (index < 0 || index >= totalCount || pageSize <= 0) return null;
    final page = pages[index ~/ pageSize];
    if (page == null) return null;
    final offset = index % pageSize;
    return offset < page.length ? page[offset] : null;
  }

  int? indexOfGame(String gameId) {
    for (final entry in pages.entries) {
      final offset = entry.value.indexWhere((game) => game.id == gameId);
      if (offset >= 0) return entry.key * pageSize + offset;
    }
    return null;
  }
}

String _localDatabaseCountLabel({
  required int totalFilteredCount,
  required int databaseEntryCount,
  required bool isFiltered,
}) {
  if (isFiltered) {
    return '$totalFilteredCount / $databaseEntryCount entries';
  }
  return localChessEntryCountLabel(databaseEntryCount);
}

enum _LocalGamesSortKey {
  originalOrder,
  white,
  whiteElo,
  black,
  blackElo,
  result,
  eco,
  opening,
  event,
  date,
  annotator,
}

enum _LocalGamesSortDir { asc, desc }

class _LocalGamesSortConfig {
  const _LocalGamesSortConfig(this.key, this.dir);

  final _LocalGamesSortKey key;
  final _LocalGamesSortDir dir;
}

LocalChessGameSortField _localRepositorySortField(_LocalGamesSortKey key) {
  return switch (key) {
    _LocalGamesSortKey.originalOrder => LocalChessGameSortField.originalOrder,
    _LocalGamesSortKey.white => LocalChessGameSortField.white,
    _LocalGamesSortKey.whiteElo => LocalChessGameSortField.whiteElo,
    _LocalGamesSortKey.black => LocalChessGameSortField.black,
    _LocalGamesSortKey.blackElo => LocalChessGameSortField.blackElo,
    _LocalGamesSortKey.result => LocalChessGameSortField.result,
    _LocalGamesSortKey.eco => LocalChessGameSortField.eco,
    _LocalGamesSortKey.opening => LocalChessGameSortField.opening,
    _LocalGamesSortKey.event => LocalChessGameSortField.event,
    _LocalGamesSortKey.date => LocalChessGameSortField.date,
    _LocalGamesSortKey.annotator => LocalChessGameSortField.originalOrder,
  };
}

LocalChessGameSortDirection _localRepositorySortDirection(
  _LocalGamesSortDir dir,
) {
  return switch (dir) {
    _LocalGamesSortDir.asc => LocalChessGameSortDirection.asc,
    _LocalGamesSortDir.desc => LocalChessGameSortDirection.desc,
  };
}

/// Sorts by one column. Its values are read from the PGN headers once per
/// game, not once per comparison: thousands of games take over a hundred
/// thousand comparisons, which froze the page when the table opened.
void _sortLocalGames(List<LocalChessGame> games, _LocalGamesSortConfig sort) {
  final sign = sort.dir == _LocalGamesSortDir.asc ? 1 : -1;
  final rows = [
    for (final game in games)
      (game: game, value: _localSortValue(game, sort.key)),
  ];
  rows.sort((a, b) {
    final left = a.value;
    final right = b.value;
    // Games without a value go last in both directions.
    final order =
        left == null || right == null
            ? (left == null ? 1 : 0) - (right == null ? 1 : 0)
            : sign * left.compareTo(right);
    return order != 0
        ? order
        : a.game.indexInFile.compareTo(b.game.indexInFile);
  });
  for (var i = 0; i < rows.length; i++) {
    games[i] = rows[i].game;
  }
}

Comparable<dynamic>? _localSortValue(
  LocalChessGame game,
  _LocalGamesSortKey key,
) {
  final md = game.game.metadata;
  String? text(String value) {
    final clean = value.trim();
    return clean.isEmpty || clean == '?' || clean == '-'
        ? null
        : clean.toLowerCase();
  }

  return switch (key) {
    _LocalGamesSortKey.originalOrder => game.indexInFile,
    _LocalGamesSortKey.white => text(_playerName(md, 'White')),
    _LocalGamesSortKey.whiteElo => _rating(md, 'WhiteElo'),
    _LocalGamesSortKey.result => text(_result(md)),
    _LocalGamesSortKey.black => text(_playerName(md, 'Black')),
    _LocalGamesSortKey.blackElo => _rating(md, 'BlackElo'),
    _LocalGamesSortKey.eco => text(_meta(md, 'ECO')),
    _LocalGamesSortKey.opening => text(_opening(md)),
    _LocalGamesSortKey.event => text(_event(md)),
    _LocalGamesSortKey.date => text(_date(md)),
    _LocalGamesSortKey.annotator => null,
  };
}

Set<String> _clampLocalSelection(Set<String> selectedIds, List<String> rowIds) {
  if (selectedIds.isEmpty) return const <String>{};
  final visible = rowIds.toSet();
  return selectedIds.where(visible.contains).toSet();
}

List<LocalChessGame> _localGamesForSelection({
  required List<LocalChessGame> games,
  required Map<String, int> idToIndex,
  required Set<String> selectedIds,
  required String? selectedId,
}) {
  if (games.isEmpty) return const <LocalChessGame>[];
  if (selectedIds.isNotEmpty) {
    final selectedIndexes = <int>[];
    for (final id in selectedIds) {
      final index = idToIndex[id];
      if (index != null && index >= 0 && index < games.length) {
        selectedIndexes.add(index);
      }
    }
    selectedIndexes.sort();
    return selectedIndexes.map((index) => games[index]).toList(growable: false);
  }
  final index = idToIndex[selectedId ?? ''];
  if (index == null || index < 0 || index >= games.length) {
    return <LocalChessGame>[games.first];
  }
  return <LocalChessGame>[games[index]];
}

// Shared column geometry for the local database table. Header, loading and
// data rows all receive the same TableColumnWidth map so resizing never breaks
// alignment while virtualized pages are loaded.
const double _kLocalColNumber = 44;
const double _kLocalColElo = 56;
const double _kLocalColResult = 72;
const double _kLocalColEco = 62;
const double _kLocalColDate = 88;
const double _kLocalCellGap = 6;

const List<_LocalGamesSortKey> _kLocalGameColumnOrder = <_LocalGamesSortKey>[
  _LocalGamesSortKey.originalOrder,
  _LocalGamesSortKey.white,
  _LocalGamesSortKey.whiteElo,
  _LocalGamesSortKey.result,
  _LocalGamesSortKey.black,
  _LocalGamesSortKey.blackElo,
  _LocalGamesSortKey.event,
  _LocalGamesSortKey.eco,
  _LocalGamesSortKey.opening,
  _LocalGamesSortKey.date,
  _LocalGamesSortKey.annotator,
];

List<double> _resolveLocalColumnWidths(
  List<_LocalGamesSortKey> columns,
  Map<_LocalGamesSortKey, double> resized,
  double available,
) {
  final widths = [
    for (final key in columns)
      (resized[key] ??
              switch (key) {
                _LocalGamesSortKey.originalOrder => _kLocalColNumber,
                _LocalGamesSortKey.white || _LocalGamesSortKey.black => 180.0,
                _LocalGamesSortKey.whiteElo ||
                _LocalGamesSortKey.blackElo => _kLocalColElo,
                _LocalGamesSortKey.result => _kLocalColResult,
                _LocalGamesSortKey.eco => _kLocalColEco,
                _LocalGamesSortKey.date => _kLocalColDate,
                _ => 160.0,
              })
          .clamp(_localGamesColumnMinWidth(key), 2400.0),
  ];
  final total = widths.fold<double>(0, (a, b) => a + b);
  final flexible = [
    for (var i = 0; i < columns.length; i++)
      if (!resized.containsKey(columns[i]) &&
          [
            _LocalGamesSortKey.white,
            _LocalGamesSortKey.black,
            _LocalGamesSortKey.event,
            _LocalGamesSortKey.opening,
          ].contains(columns[i]))
        i,
  ];
  if (available > total && flexible.isNotEmpty) {
    for (final i in flexible) {
      widths[i] += (available - total) / flexible.length;
    }
  }
  return widths;
}

List<Widget> _orderedLocalCells(
  List<_LocalGamesSortKey> columns,
  List<Widget> canonical,
) => [
  for (final key in columns)
    KeyedSubtree(
      key: ValueKey('local-cell-${key.name}'),
      child: canonical[_kLocalGameColumnOrder.indexOf(key)],
    ),
];

String _localColumnLabel(_LocalGamesSortKey key) => switch (key) {
  _LocalGamesSortKey.originalOrder => '#',
  _LocalGamesSortKey.whiteElo => 'Elo W',
  _LocalGamesSortKey.blackElo => 'Elo B',
  _ => '${key.name[0].toUpperCase()}${key.name.substring(1)}',
};
String _localColumnText(LocalChessGame game, _LocalGamesSortKey key) {
  final md = game.game.metadata;
  return desktopTableDisplayValue(switch (key) {
    _LocalGamesSortKey.originalOrder => '${game.indexInFile + 1}',
    _LocalGamesSortKey.white => _playerName(md, 'White'),
    _LocalGamesSortKey.black => _playerName(md, 'Black'),
    _LocalGamesSortKey.whiteElo => _meta(md, 'WhiteElo'),
    _LocalGamesSortKey.blackElo => _meta(md, 'BlackElo'),
    _LocalGamesSortKey.result => _result(md),
    _LocalGamesSortKey.event => _event(md),
    _LocalGamesSortKey.eco => _meta(md, 'ECO'),
    _LocalGamesSortKey.opening => _opening(md),
    _LocalGamesSortKey.date => _date(md),
    _LocalGamesSortKey.annotator => _meta(md, 'Annotator'),
  });
}

double _localGamesColumnMinWidth(_LocalGamesSortKey key) => switch (key) {
  _LocalGamesSortKey.originalOrder => 36,
  _LocalGamesSortKey.white || _LocalGamesSortKey.black => 96,
  _LocalGamesSortKey.whiteElo || _LocalGamesSortKey.blackElo => 48,
  _LocalGamesSortKey.result => 52,
  _LocalGamesSortKey.event || _LocalGamesSortKey.opening => 88,
  _LocalGamesSortKey.eco => 54,
  _LocalGamesSortKey.date => 82,
  _LocalGamesSortKey.annotator => 88,
};

EdgeInsets _localGamesCellPadding(int index) => EdgeInsets.only(
  left: index == 0 ? 0 : _kLocalCellGap,
  right: index == _kLocalGameColumnOrder.length - 1 ? 0 : _kLocalCellGap,
);

class _LocalGamesPlaceholderRow extends StatelessWidget {
  const _LocalGamesPlaceholderRow({
    required this.index,
    required this.columnWidths,
    required this.columns,
  });

  final int index;
  final Map<int, TableColumnWidth> columnWidths;
  final List<_LocalGamesSortKey> columns;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(8, 10, 14, 10),
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(color: context.chessColors.divider, width: 1),
        ),
      ),
      child: Table(
        columnWidths: columnWidths,
        defaultVerticalAlignment: TableCellVerticalAlignment.middle,
        children: [
          TableRow(
            children: _orderedLocalCells(columns, [
              Padding(
                padding: _localGamesCellPadding(0),
                child: Text(
                  '${index + 1}',
                  style: TextStyle(
                    color: context.chessColors.subduedText(darkAlpha: 0.30),
                    fontSize: 11,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
              Padding(
                padding: _localGamesCellPadding(1),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Container(
                    width: 120,
                    height: 7,
                    decoration: BoxDecoration(
                      color: context.chessColors.foreground.withValues(
                        alpha: 0.06,
                      ),
                      borderRadius: BorderRadius.circular(999),
                    ),
                  ),
                ),
              ),
              for (var i = 2; i < _kLocalGameColumnOrder.length; i++)
                const SizedBox.shrink(),
            ]),
          ),
        ],
      ),
    );
  }
}

class _LocalGamesHeaderRow extends StatelessWidget {
  const _LocalGamesHeaderRow({
    required this.labelColor,
    required this.sort,
    required this.onSortChange,
    required this.columnWidths,
    required this.columns,
    required this.headerCellKeys,
    required this.onResizeStart,
    required this.onResizeUpdate,
    required this.onResizeReset,
    required this.onResizeEnd,
    required this.onReorder,
    required this.onColumns,
  });

  final Color labelColor;
  final _LocalGamesSortConfig sort;
  final ValueChanged<_LocalGamesSortConfig> onSortChange;
  final Map<int, TableColumnWidth> columnWidths;
  final List<_LocalGamesSortKey> columns;
  final Map<_LocalGamesSortKey, GlobalKey> headerCellKeys;
  final ValueChanged<_LocalGamesSortKey> onResizeStart;
  final void Function(_LocalGamesSortKey key, double delta) onResizeUpdate;
  final ValueChanged<_LocalGamesSortKey> onResizeReset;
  final VoidCallback onResizeEnd;
  final void Function(_LocalGamesSortKey, _LocalGamesSortKey) onReorder;
  final ValueChanged<Offset> onColumns;

  @override
  Widget build(BuildContext context) {
    const cells =
        <({String label, _LocalGamesSortKey key, Alignment alignment})>[
          (
            label: '#',
            key: _LocalGamesSortKey.originalOrder,
            alignment: Alignment.centerRight,
          ),
          (
            label: 'WHITE',
            key: _LocalGamesSortKey.white,
            alignment: Alignment.centerLeft,
          ),
          (
            label: 'ELO W',
            key: _LocalGamesSortKey.whiteElo,
            alignment: Alignment.centerRight,
          ),
          (
            label: 'RESULT',
            key: _LocalGamesSortKey.result,
            alignment: Alignment.center,
          ),
          (
            label: 'BLACK',
            key: _LocalGamesSortKey.black,
            alignment: Alignment.centerLeft,
          ),
          (
            label: 'ELO B',
            key: _LocalGamesSortKey.blackElo,
            alignment: Alignment.centerRight,
          ),
          (
            label: 'EVENT',
            key: _LocalGamesSortKey.event,
            alignment: Alignment.centerLeft,
          ),
          (
            label: 'ECO',
            key: _LocalGamesSortKey.eco,
            alignment: Alignment.center,
          ),
          (
            label: 'OPENING',
            key: _LocalGamesSortKey.opening,
            alignment: Alignment.centerLeft,
          ),
          (
            label: 'DATE',
            key: _LocalGamesSortKey.date,
            alignment: Alignment.centerLeft,
          ),
          (
            label: 'ANNOTATOR',
            key: _LocalGamesSortKey.annotator,
            alignment: Alignment.centerLeft,
          ),
        ];

    final orderedCells = [
      for (final key in columns) cells.firstWhere((cell) => cell.key == key),
    ];
    return GestureDetector(
      onSecondaryTapUp: (details) => onColumns(details.globalPosition),
      child: Container(
        color: context.chessColors.hover.withValues(alpha: 0.4),
        padding: const EdgeInsets.fromLTRB(8, 0, 14, 0),
        child: Table(
          columnWidths: columnWidths,
          defaultVerticalAlignment: TableCellVerticalAlignment.middle,
          children: [
            TableRow(
              children: [
                for (var i = 0; i < orderedCells.length; i++)
                  _LocalResizableHeaderCell(
                    key: headerCellKeys[orderedCells[i].key],
                    columnKey: orderedCells[i].key,
                    padding: _localGamesCellPadding(
                      _kLocalGameColumnOrder.indexOf(orderedCells[i].key),
                    ),
                    onDragStart: () => onResizeStart(orderedCells[i].key),
                    onDragUpdate:
                        (delta) => onResizeUpdate(orderedCells[i].key, delta),
                    onReset: () => onResizeReset(orderedCells[i].key),
                    onDragEnd: onResizeEnd,
                    child: DragTarget<_LocalGamesSortKey>(
                      onWillAcceptWithDetails:
                          (d) => d.data != orderedCells[i].key,
                      onAcceptWithDetails:
                          (d) => onReorder(d.data, orderedCells[i].key),
                      builder:
                          (context, candidates, rejected) =>
                              EscapableDraggable<_LocalGamesSortKey>(
                                data: orderedCells[i].key,
                                axis: Axis.horizontal,
                                feedback: Material(
                                  color: context.chessColors.hover,
                                  child: Padding(
                                    padding: const EdgeInsets.all(10),
                                    child: Text(
                                      orderedCells[i].label,
                                      style: TextStyle(
                                        color: context.chessColors.accent,
                                        fontSize: 12,
                                      ),
                                    ),
                                  ),
                                ),
                                child: ColoredBox(
                                  color:
                                      candidates.isEmpty
                                          ? Colors.transparent
                                          : context.chessColors.accent
                                              .withValues(alpha: 0.12),
                                  child: _LocalHeaderCell(
                                    orderedCells[i].label,
                                    labelColor: labelColor,
                                    sortKey: orderedCells[i].key,
                                    sort: sort,
                                    alignment: orderedCells[i].alignment,
                                    onSortChange: onSortChange,
                                  ),
                                ),
                              ),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _LocalResizableHeaderCell extends StatelessWidget {
  const _LocalResizableHeaderCell({
    super.key,
    required this.columnKey,
    required this.padding,
    required this.onDragStart,
    required this.onDragUpdate,
    required this.onReset,
    required this.onDragEnd,
    required this.child,
  });

  final _LocalGamesSortKey columnKey;
  final EdgeInsets padding;
  final VoidCallback onDragStart;
  final ValueChanged<double> onDragUpdate;
  final VoidCallback onReset;
  final VoidCallback onDragEnd;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 42,
      child: Stack(
        fit: StackFit.expand,
        clipBehavior: Clip.none,
        children: [
          Padding(padding: padding, child: child),
          Positioned(
            top: 0,
            right: 0,
            bottom: 0,
            width: 14,
            child: _LocalColumnResizeHandle(
              key: ValueKey<String>('local-column-resizer-${columnKey.name}'),
              onDragStart: onDragStart,
              onDragUpdate: onDragUpdate,
              onReset: onReset,
              onDragEnd: onDragEnd,
            ),
          ),
        ],
      ),
    );
  }
}

class _LocalColumnResizeHandle extends StatefulWidget {
  const _LocalColumnResizeHandle({
    super.key,
    required this.onDragStart,
    required this.onDragUpdate,
    required this.onReset,
    required this.onDragEnd,
  });

  final VoidCallback onDragStart;
  final ValueChanged<double> onDragUpdate;
  final VoidCallback onReset;
  final VoidCallback onDragEnd;

  @override
  State<_LocalColumnResizeHandle> createState() =>
      _LocalColumnResizeHandleState();
}

class _LocalColumnResizeHandleState extends State<_LocalColumnResizeHandle> {
  bool _hovered = false;
  bool _dragging = false;

  @override
  Widget build(BuildContext context) {
    final highlighted = _hovered || _dragging;
    return MouseRegion(
      cursor: SystemMouseCursors.resizeColumn,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onDoubleTap: widget.onReset,
        onHorizontalDragStart: (_) {
          widget.onDragStart();
          setState(() => _dragging = true);
        },
        onHorizontalDragUpdate:
            (details) => widget.onDragUpdate(details.delta.dx),
        onHorizontalDragEnd: (_) {
          setState(() => _dragging = false);
          widget.onDragEnd();
        },
        onHorizontalDragCancel: () {
          setState(() => _dragging = false);
          widget.onDragEnd();
        },
        child: Align(
          alignment: Alignment.centerRight,
          // Eased over a readable span: the old 80 ms linear step read as
          // the rule blinking between widths rather than thickening.
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 140),
            curve: Curves.easeOutCubic,
            width: highlighted ? 2 : 1,
            color:
                highlighted
                    ? context.chessColors.accent
                    : context.chessColors.divider,
          ),
        ),
      ),
    );
  }
}

class _LocalHeaderCell extends StatelessWidget {
  const _LocalHeaderCell(
    this.label, {
    required this.labelColor,
    required this.sortKey,
    required this.sort,
    required this.onSortChange,
    this.alignment = Alignment.centerLeft,
  });

  final String label;
  final Color labelColor;
  final _LocalGamesSortKey sortKey;
  final _LocalGamesSortConfig sort;
  final ValueChanged<_LocalGamesSortConfig> onSortChange;
  final Alignment alignment;

  @override
  Widget build(BuildContext context) {
    final active = sort.key == sortKey;
    final nextDir =
        active
            ? sort.dir == _LocalGamesSortDir.asc
                ? _LocalGamesSortDir.desc
                : _LocalGamesSortDir.asc
            : sortKey == _LocalGamesSortKey.date
            ? _LocalGamesSortDir.desc
            : _LocalGamesSortDir.asc;

    if (sortKey == _LocalGamesSortKey.annotator) {
      return Align(
        alignment: alignment,
        child: Text(
          label,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: labelColor,
            fontSize: 11,
            fontWeight: FontWeight.w700,
          ),
        ),
      );
    }
    return DesktopTooltip(
      message: 'Sort by $label',
      hoverEnterDuration: const Duration(milliseconds: 450),
      child: DesktopTappable(
        hoverColor: context.chessColors.foreground.withValues(alpha: 0.04),
        onPress: () => onSortChange(_LocalGamesSortConfig(sortKey, nextDir)),
        child: Align(
          alignment: alignment,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: Text(
                  label,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: active ? context.chessColors.accent : labelColor,
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.4,
                  ),
                ),
              ),
              if (active)
                Icon(
                  sort.dir == _LocalGamesSortDir.asc
                      ? Icons.arrow_drop_up
                      : Icons.arrow_drop_down,
                  size: 12,
                  color: context.chessColors.accent,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _LocalGamesDataRow extends StatefulWidget {
  const _LocalGamesDataRow({
    super.key,
    required this.metadataColor,
    required this.index,
    required this.game,
    required this.selected,
    required this.columnWidths,
    required this.columns,
    required this.onTapDown,
    required this.onDoubleTap,
    required this.onSecondaryTapUp,
  });

  final Color metadataColor;
  final int index;
  final LocalChessGame game;
  final bool selected;
  final Map<int, TableColumnWidth> columnWidths;
  final List<_LocalGamesSortKey> columns;
  final GestureTapDownCallback onTapDown;
  final VoidCallback onDoubleTap;
  final GestureTapUpCallback onSecondaryTapUp;

  @override
  State<_LocalGamesDataRow> createState() => _LocalGamesDataRowState();
}

class _LocalGamesDataRowState extends State<_LocalGamesDataRow>
    with DeferredPointerStateMixin<_LocalGamesDataRow> {
  bool _hovered = false;

  // The cells read only the game and the column order. Reusing the same cell
  // widgets when neither changed means a resize, a column drag or a hover
  // re-lays-out the row instead of rebuilding all eleven cells.
  List<Widget>? _cachedCells;

  @override
  void didUpdateWidget(covariant _LocalGamesDataRow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.game, widget.game) ||
        oldWidget.metadataColor != widget.metadataColor ||
        !listEquals(oldWidget.columns, widget.columns)) {
      _cachedCells = null;
    }
  }

  String _ratingText(int? value) =>
      value == null || value <= 0 ? '' : value.toString();

  @override
  Widget build(BuildContext context) {
    final md = widget.game.game.metadata;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setStateAfterPointerEvent(() => _hovered = true),
      onExit: (_) => setStateAfterPointerEvent(() => _hovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: widget.onTapDown,
        onSecondaryTapUp: widget.onSecondaryTapUp,
        onDoubleTap: widget.onDoubleTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 100),
          curve: Curves.easeOutCubic,
          decoration: librarySelectedRowDecoration(
            context,
            selected: widget.selected,
            hovered: _hovered,
          ).copyWith(
            border: Border(
              bottom: BorderSide(color: context.chessColors.divider),
            ),
          ),
          foregroundDecoration: BoxDecoration(
            border: Border(
              left: BorderSide(
                width: 3,
                color:
                    widget.selected
                        ? context.chessColors.accent
                        : Colors.transparent,
              ),
            ),
          ),
          padding: const EdgeInsets.fromLTRB(8, 10, 14, 10),
          child: Table(
            columnWidths: widget.columnWidths,
            defaultVerticalAlignment: TableCellVerticalAlignment.middle,
            children: [
              TableRow(
                children:
                    _cachedCells ??= _orderedLocalCells(widget.columns, [
                      Padding(
                        padding: _localGamesCellPadding(0),
                        child: _LocalMonoRight(
                          '${widget.game.indexInFile + 1}',
                          color: widget.metadataColor,
                        ),
                      ),
                      Padding(
                        padding: _localGamesCellPadding(1),
                        child: LocalGamePlayerCell(
                          metadata: md,
                          side: 'White',
                          padding: EdgeInsets.zero,
                          // A record whose players are placeholders still names
                          // its sides, so the row never reads as a blank/broken
                          // entry next to games that carry full headers.
                          unknownSideLabel: true,
                        ),
                      ),
                      Padding(
                        padding: _localGamesCellPadding(2),
                        child: LibraryTableRatingCell(
                          rating: _ratingText(_rating(md, 'WhiteElo')),
                        ),
                      ),
                      Padding(
                        padding: _localGamesCellPadding(3),
                        child: LibraryTableResultPill(result: _result(md)),
                      ),
                      Padding(
                        padding: _localGamesCellPadding(4),
                        child: LocalGamePlayerCell(
                          metadata: md,
                          side: 'Black',
                          padding: EdgeInsets.zero,
                          unknownSideLabel: true,
                        ),
                      ),
                      Padding(
                        padding: _localGamesCellPadding(5),
                        child: LibraryTableRatingCell(
                          rating: _ratingText(_rating(md, 'BlackElo')),
                        ),
                      ),
                      Padding(
                        padding: _localGamesCellPadding(6),
                        child: _LocalCellText(
                          _event(md),
                          color: context.chessColors.secondary,
                        ),
                      ),
                      Padding(
                        padding: _localGamesCellPadding(7),
                        child: LibraryTableEcoCell(eco: _meta(md, 'ECO')),
                      ),
                      Padding(
                        padding: _localGamesCellPadding(8),
                        child: _LocalCellText(
                          _opening(md),
                          color: context.chessColors.secondary,
                        ),
                      ),
                      Padding(
                        padding: _localGamesCellPadding(9),
                        child: _LocalMonoRight(
                          _date(md),
                          color: widget.metadataColor,
                          textAlign: TextAlign.left,
                        ),
                      ),
                      Padding(
                        padding: _localGamesCellPadding(10),
                        child: _LocalCellText(
                          _meta(md, 'Annotator'),
                          color: context.chessColors.secondary,
                        ),
                      ),
                    ]),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Left-aligned single-line text cell (`—` when blank).
class _LocalCellText extends StatelessWidget {
  const _LocalCellText(this.value, {required this.color});

  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final display = desktopTableDisplayValue(value);
    return Text(
      display,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(color: color, fontSize: 12, height: 1.1),
    );
  }
}

/// Tabular figures; dates opt into a stable left-aligned origin.
class _LocalMonoRight extends StatelessWidget {
  const _LocalMonoRight(
    this.value, {
    required this.color,
    this.textAlign = TextAlign.right,
  });

  final Color color;
  final TextAlign textAlign;

  final String value;

  @override
  Widget build(BuildContext context) {
    final display = desktopTableDisplayValue(value);
    return Text(
      display,
      textAlign: textAlign,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        color: color,
        fontSize: 11,
        height: 1.1,
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
    );
  }
}

String _meta(Map<String, dynamic> md, String key) =>
    (md[key]?.toString().trim() ?? '');

String _playerName(Map<String, dynamic> md, String key) {
  return desktopTablePlayerValue(_meta(md, key));
}

int? _rating(Map<String, dynamic> md, String key) {
  final value = int.tryParse(_meta(md, key));
  return value == null || value <= 0 ? null : value;
}

String _result(Map<String, dynamic> md) {
  final result = _meta(md, 'Result').replaceAll('½', '1/2');
  return result.isEmpty ? '*' : result;
}

String _opening(Map<String, dynamic> md) {
  final opening = desktopTableDisplayValue(_meta(md, 'Opening'));
  if (opening.isNotEmpty) return opening;
  return desktopTableDisplayValue(_meta(md, 'Variation'));
}

String _event(Map<String, dynamic> md) {
  final event = desktopTableDisplayValue(_meta(md, 'Event'));
  return event.isEmpty ? desktopTableDisplayValue(_meta(md, 'Site')) : event;
}

String _date(Map<String, dynamic> md) {
  final date = _meta(md, 'Date');
  if (date.isEmpty ||
      date == '?' ||
      date == '-' ||
      date.contains('?') ||
      !RegExp(r'^\d{4}').hasMatch(date) ||
      int.tryParse(date.substring(0, 4)) == 0) {
    return '';
  }
  return date;
}

class _LocalNodeEmpty extends StatelessWidget {
  const _LocalNodeEmpty({required this.node});

  final LocalChessNode node;

  @override
  Widget build(BuildContext context) {
    final message = switch (node) {
      LocalChessFolderNode(:final scanError) when scanError != null =>
        'Some files could not be read: $scanError',
      LocalChessFolderNode(:final fileCount) when fileCount == 0 =>
        'This folder has no recognized chess files. Drop or choose a folder '
            'that contains $localChessEmptyFolderFormatsMessage',
      LocalChessFolderNode() =>
        'This folder has recognized chess files, but no playable entries.',
      LocalChessFileNode(:final message) =>
        message ?? 'No playable entries were found in this file.',
      _ => 'No local chess entries were found here.',
    };
    return _LocalEmpty(
      icon: _iconFor(node),
      title: 'No playable entries',
      message: message,
    );
  }
}

class _LocalFolderBrowseState extends StatelessWidget {
  const _LocalFolderBrowseState({required this.folder});

  final LocalChessFolderNode folder;

  @override
  Widget build(BuildContext context) {
    final playableDatabases = folder.playableDatabaseCount;
    if (folder.fileCount == 0 || playableDatabases == 0) {
      return _LocalNodeEmpty(node: folder);
    }

    return _LocalEmpty(
      icon: Icons.account_tree_outlined,
      title: 'Choose a database',
      message:
          'This folder contains $playableDatabases playable '
          '${playableDatabases == 1 ? 'database' : 'databases'}. '
          'Select one from the folder tree or cards above.',
    );
  }
}

class _LocalEmpty extends StatelessWidget {
  const _LocalEmpty({
    required this.icon,
    required this.title,
    required this.message,
    this.onOpenFolder,
    this.onOpenFiles,
  });

  final IconData icon;
  final String title;
  final String message;
  final VoidCallback? onOpenFolder;
  final VoidCallback? onOpenFiles;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480),
        child: Padding(
          padding: const EdgeInsets.all(40),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 64,
                height: 64,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: context.chessColors.panel,
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: context.chessColors.accent.withValues(alpha: 0.25),
                  ),
                ),
                child: Icon(icon, size: 28, color: context.chessColors.accent),
              ),
              const SizedBox(height: 16),
              Text(
                title,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: context.chessColors.foreground,
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                message,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: context.chessColors.secondary,
                  fontSize: 13,
                  height: 1.45,
                ),
              ),
              if (onOpenFolder != null || onOpenFiles != null) ...[
                const SizedBox(height: 18),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    if (onOpenFolder != null)
                      DesktopToolbarPillButton(
                        label: 'Open folder',
                        icon: Icons.folder_open_outlined,
                        onPress: onOpenFolder,
                        tone: DesktopToolbarPillTone.primary,
                      ),
                    if (onOpenFolder != null && onOpenFiles != null)
                      const SizedBox(width: 8),
                    if (onOpenFiles != null)
                      DesktopToolbarPillButton(
                        label: 'Open files',
                        icon: Icons.file_open_outlined,
                        onPress: onOpenFiles,
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _LocalLoading extends StatelessWidget {
  const _LocalLoading();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: 20,
            height: 20,
            child: DesktopSpinner(
              strokeWidth: 2,
              valueColor: AlwaysStoppedAnimation(context.chessColors.accent),
            ),
          ),
          SizedBox(height: 12),
          Text(
            'Scanning local chess files…',
            style: TextStyle(
              color: context.chessColors.secondary,
              fontSize: 13,
            ),
          ),
        ],
      ),
    );
  }
}

// Mirrors the repository's SQL search semantics: every whitespace-separated
// term must match the file name, path, or some PGN header value.
bool _matches(LocalChessGame game, String query) {
  final terms = query.split(RegExp(r'\s+')).where((term) => term.isNotEmpty);
  for (final term in terms) {
    if (!_matchesTerm(game, term)) return false;
  }
  return true;
}

bool _matchesTerm(LocalChessGame game, String term) {
  if (game.fileName.toLowerCase().contains(term)) return true;
  if (game.sourceRelativePath.toLowerCase().contains(term)) return true;
  for (final value in game.game.metadata.values) {
    if (value is String && value.toLowerCase().contains(term)) return true;
  }
  return false;
}

Future<void> _copyLocalGames(
  BuildContext context,
  List<LocalChessGame> gamesToCopy,
) async {
  if (!await ensureWebPgnAccess(context, importing: false)) return;
  if (!context.mounted) return;
  final parts = gamesToCopy
      .map((game) => game.rawPgn.trim())
      .where((pgn) => pgn.isNotEmpty && appendableLocalPgnParts(pgn).isNotEmpty)
      .toList(growable: false);
  if (parts.isEmpty) {
    showDesktopToast(
      context,
      'No selected PGN with moves available to copy.',
      error: true,
    );
    return;
  }
  await Clipboard.setData(
    ClipboardData(text: toExternalCompatiblePgn(parts.join('\n\n'))),
  );
  if (!context.mounted) return;
  final skipped = gamesToCopy.length - parts.length;
  showDesktopToast(
    context,
    skipped == 0
        ? 'Copied ${parts.length} ${parts.length == 1 ? 'game' : 'games'} as PGN.'
        : 'Copied ${parts.length} ${parts.length == 1 ? 'game' : 'games'}; $skipped had no PGN moves available.',
  );
}

Future<void> _deleteLocalGames(
  BuildContext context,
  WidgetRef ref, {
  required LocalChessFileNode? target,
  required List<LocalChessGame> gamesToDelete,
  required Future<void> Function()? onRefresh,
  required ValueChanged<String> onSelectPath,
  required VoidCallback clearSelection,
}) async {
  if (target == null || gamesToDelete.isEmpty) return;
  final localLibrary = ref.read(localChessLibraryProvider.notifier);
  // Capture selection identity before the asynchronous confirmation.
  final revisions = <int, String>{};
  try {
    for (final game in gamesToDelete) {
      revisions[game.indexInFile] = game.recordRevision;
    }
  } catch (error) {
    if (context.mounted) showDesktopToast(context, '$error', error: true);
    return;
  }
  final confirmed = await showLocalPgnDeleteGamesConfirmation(
    context,
    count: gamesToDelete.length,
    databaseName: target.name,
  );
  if (!confirmed || !context.mounted) return;
  try {
    final removed = await removeLocalPgnGamesFromDatabaseFile(
      repository: ref.read(localChessDatabaseRepositoryProvider),
      filePath: target.path,
      indexesInFile: gamesToDelete.map((game) => game.indexInFile).toSet(),
      expectedRecordRevisions: revisions,
      expectedFileGameCount: gamesToDelete.first.fileGameCount,
    );
    // Invalidate every session snapshot even if this view closed meanwhile.
    await localLibrary.refreshSavedFile(target.path);
    if (!context.mounted) return;
    if (onRefresh != null) {
      await onRefresh();
    }
    if (!context.mounted) return;
    ref.read(localChessLibraryProvider.notifier).selectPath(target.path);
    onSelectPath(target.path);
    clearSelection();
    showDesktopToast(
      context,
      'Deleted $removed ${removed == 1 ? 'game' : 'games'} from ${target.name}.',
    );
  } on LocalChessPgnSavedCacheRefreshException catch (e) {
    await localLibrary.refreshSavedFile(target.path, warning: e.toString());
    if (!context.mounted) return;
    clearSelection();
    showDesktopToast(
      context,
      'Games deleted. The database cache needs refresh.',
    );
  } catch (e) {
    if (!context.mounted) return;
    showDesktopToast(
      context,
      'Could not delete from local PGN: $e',
      error: true,
    );
  }
}

Future<bool> showLocalPgnDeleteGamesConfirmation(
  BuildContext context, {
  required int count,
  required String databaseName,
}) async {
  final confirmed = await showGeneralDialog<bool>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Delete local PGN games',
    barrierColor: Colors.black.withValues(alpha: 0.55),
    transitionDuration: const Duration(milliseconds: 140),
    pageBuilder:
        (ctx, _, _) => FTheme(
          data: ctx.chessColors.forui,
          child: Center(
            child: Container(
              width: 440,
              padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
              decoration: BoxDecoration(
                color: ctx.chessColors.panel,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: ctx.chessColors.divider),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.4),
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
                        color: ctx.chessColors.destructive,
                        size: 18,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'Delete $count ${count == 1 ? 'game' : 'games'}?',
                          style: TextStyle(
                            color: ctx.chessColors.foreground,
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'This rewrites "$databaseName" on $hostLocalStorageName and removes the selected PGN ${count == 1 ? 'entry' : 'entries'}. This cannot be undone.',
                    style: TextStyle(
                      color: ctx.chessColors.secondary,
                      fontSize: 12,
                      height: 1.5,
                    ),
                  ),
                  const SizedBox(height: 18),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      DesktopDialogButton(
                        label: 'Cancel',
                        onPress: () => Navigator.of(ctx).pop(false),
                      ),
                      const SizedBox(width: 8),
                      DesktopDialogButton(
                        label: 'Delete',
                        tone: DesktopDialogButtonTone.danger,
                        onPress: () => Navigator.of(ctx).pop(true),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
  );
  return confirmed == true;
}

void _openLocalDatabaseTree(
  WidgetRef ref,
  LocalChessFileNode database, {
  required String title,
  required String sourceLabel,
}) {
  final index = database.openingTreeIndex;
  if (index == null || !index.isUsable) return;
  final tabId = openBoardGameTab(
    ref,
    BoardTabGameArgs(
      pgn: '',
      label: title,
      whiteName: '',
      blackName: '',
      fenSeed: _kLocalDatabaseTreeStartingFen,
      initialFen: _kLocalDatabaseTreeStartingFen,
      databaseTitle: sourceLabel,
      localOpeningTreeIndex: _localOpeningTreeHandle(index),
      localOpeningTreeTitle: sourceLabel,
      enableLocalOpeningTreePicker: true,
      // Exploring a local tree is Premium; the board admission decides.
      accessContext: const DesktopAccessContext(
        feature: DesktopFeature.openingTree,
        action: DesktopAction.previewNavigate,
        origin: DesktopDiscoveryOrigin.localFile,
      ),
    ),
    reuseExisting: false,
  );
  if (tabId.isEmpty) return;
  ref.read(rightRailActivePageProvider(tabId).notifier).state = 1;
}

void _openLocalGame(
  WidgetRef ref,
  BuildContext context,
  LocalChessGame localGame, {
  required String sourceLabel,
  required List<LocalChessGame> databaseGames,
  PlayerOpeningTreeIndex? localOpeningTreeIndex,
  bool focus = true,
  required LocalBoardGamesSource? boardSource,
  Future<void> Function()? onRefresh,
}) {
  final clock = Stopwatch()..start();
  LocalPgnPerformanceLog.watchFrames('game_open');
  LocalPgnPerformanceLog.event(
    'game_open_start',
    'index=${localGame.indexInFile} inlinePgn=${localGame.hasInlineRawPgn} '
        'contextRows=${databaseGames.length}',
  );
  if (boardSource == null) {
    showDesktopToast(
      context,
      'The full database list is still loading. Please try again shortly.',
    );
    return;
  }
  final BoardTabGameArgs args;
  try {
    // The picked record is read here (its physical range, then its identity
    // checks) before anything opens, so a record that genuinely cannot be read
    // reports which record and why instead of a dead click.
    args = _boardArgsForLocalGame(
      localGame,
      sourceLabel: sourceLabel,
      databaseGames: databaseGames,
      localOpeningTreeIndex:
          localOpeningTreeIndex == null
              ? null
              : _localOpeningTreeHandle(localOpeningTreeIndex),
      boardSource: boardSource,
    );
  } on Object catch (error) {
    LocalPgnPerformanceLog.event(
      'game_open_failed',
      'elapsedMs=${clock.elapsedMilliseconds} errorType=${error.runtimeType}',
    );
    // Never a silent no-op: name the record, state the reason, offer the
    // repair. Wording comes from the shared local-PGN failure vocabulary.
    showDesktopToast(
      context,
      localPgnOpenRecordErrorMessage(
        indexInFile: localGame.indexInFile,
        fileName: localGame.fileName,
        title: localGame.title,
        error: error,
      ),
      error: true,
      actionLabel: onRefresh == null ? null : 'Refresh',
      onAction: onRefresh == null ? null : () => unawaited(onRefresh()),
    );
    return;
  }
  LocalPgnPerformanceLog.event(
    'game_args_ready',
    'elapsedMs=${clock.elapsedMilliseconds} pgnChars=${args.pgn.length}',
  );
  final tabId = openBoardGameTab(ref, args, reuseExisting: false, focus: focus);
  LocalPgnPerformanceLog.event(
    'game_tab_opened',
    'elapsedMs=${clock.elapsedMilliseconds} opened=${tabId.isNotEmpty}',
  );
}

PlayerOpeningTreeIndex _localOpeningTreeHandle(PlayerOpeningTreeIndex index) {
  if (index.nodesById.isEmpty &&
      index.nodesByFenKey.isEmpty &&
      index.gamesByFen.isEmpty &&
      index.gameRowsById.isEmpty) {
    return index;
  }
  return PlayerOpeningTreeIndex(
    treeId: index.treeId,
    playerId: index.playerId,
    maxPly: index.maxPly,
    rootNodeId: index.rootNodeId,
    generatedAt: index.generatedAt,
    nodesById: const <int, PlayerOpeningTreeNode>{},
    nodesByFenKey: const <String, PlayerOpeningTreeNode>{},
    gamesByFen: const <String, List<PlayerOpeningTreeGameRef>>{},
    gameRowsById: const <String, Map<String, dynamic>>{},
    persistedPositionCount: index.positionCount,
    persistedGameCount: index.downloadedGameCount,
  );
}

BoardTabGameArgs _boardArgsForLocalGame(
  LocalChessGame localGame, {
  required String sourceLabel,
  required List<LocalChessGame> databaseGames,
  PlayerOpeningTreeIndex? localOpeningTreeIndex,
  required LocalBoardGamesSource boardSource,
}) {
  final game = localGame.game;
  final md = game.metadata;
  String s(String key) => (md[key]?.toString() ?? '').trim();
  int rating(String key) => int.tryParse(s(key)) ?? 0;
  int? fideId(String key) {
    final value = rating(key);
    return value > 0 ? value : null;
  }

  final readClock = Stopwatch()..start();
  final pgn = localGame.rawPgn;
  LocalPgnPerformanceLog.event(
    'record_read',
    'index=${localGame.indexInFile} elapsedMs=${readClock.elapsedMilliseconds} '
        'pgnChars=${pgn.length}',
  );
  final identityClock = Stopwatch()..start();
  final fingerprint = localChessPgnFingerprint(pgn);
  final revision = localPgnRecordRevision(pgn);
  LocalPgnPerformanceLog.event(
    'record_identity',
    'index=${localGame.indexInFile} elapsedMs=${identityClock.elapsedMilliseconds}',
  );
  return BoardTabGameArgs(
    pgn: pgn,
    label: localGame.title,
    whiteName: s('White'),
    blackName: s('Black'),
    whiteFederation: localPgnFederation(md, 'White'),
    blackFederation: localPgnFederation(md, 'Black'),
    whiteTitle: s('WhiteTitle'),
    blackTitle: s('BlackTitle'),
    whiteRating: rating('WhiteElo'),
    blackRating: rating('BlackElo'),
    whiteFideId: fideId('WhiteFideId'),
    blackFideId: fideId('BlackFideId'),
    fenSeed: game.startingFen,
    databaseTitle: sourceLabel,
    databaseGames: _summariesFromLocalGames(
      _localBoardContextGames(localGame, databaseGames),
    ),
    databaseGamesContinuation: BoardTabGamesContinuation.localPgn(boardSource),
    localOpeningTreeIndex: localOpeningTreeIndex,
    localOpeningTreeTitle: sourceLabel,
    enableLocalOpeningTreePicker: true,
    gameListSelectedId: localGame.id,
    librarySaveOrigin: BoardTabLibrarySaveOrigin.localPgnFile(
      sourcePath: localGame.sourcePath,
      sourceIndex: localGame.indexInFile,
      sourceFileGameCount: localGame.fileGameCount,
      sourcePgnFingerprint: fingerprint,
      sourceRecordRevision: revision,
      title: localGame.title,
    ),
  );
}

const int _kLocalBoardContextRadius = 30;

List<LocalChessGame> _localBoardContextGames(
  LocalChessGame selected,
  List<LocalChessGame> databaseGames,
) {
  if (databaseGames.isEmpty) return <LocalChessGame>[selected];

  final selectedIndex = databaseGames.indexWhere(
    (game) => game.id == selected.id,
  );
  if (selectedIndex < 0) return <LocalChessGame>[selected];

  final start =
      selectedIndex - _kLocalBoardContextRadius < 0
          ? 0
          : selectedIndex - _kLocalBoardContextRadius;
  final end =
      selectedIndex + _kLocalBoardContextRadius + 1 > databaseGames.length
          ? databaseGames.length
          : selectedIndex + _kLocalBoardContextRadius + 1;
  return databaseGames.sublist(start, end);
}

List<TournamentGameSummary> _summariesFromLocalGames(
  List<LocalChessGame> games,
) {
  final clock = Stopwatch()..start();
  final summaries = <TournamentGameSummary>[];
  for (final game in games) {
    final rowClock = Stopwatch()..start();
    summaries.add(_summaryFromLocalGame(game));
    if (rowClock.elapsedMilliseconds >= 16) {
      LocalPgnPerformanceLog.event(
        'context_row',
        'index=${game.indexInFile} elapsedMs=${rowClock.elapsedMilliseconds}',
      );
    }
  }
  LocalPgnPerformanceLog.event(
    'context_rows',
    'rows=${games.length} elapsedMs=${clock.elapsedMilliseconds}',
  );
  return summaries;
}

TournamentGameSummary _summaryFromLocalGame(LocalChessGame localGame) {
  final game = localGame.game;
  final md = game.metadata;
  String s(String key) => (md[key]?.toString() ?? '').trim();
  int rating(String key) => int.tryParse(s(key)) ?? 0;
  int? fideId(String key) {
    final value = rating(key);
    return value > 0 ? value : null;
  }

  // One unreadable neighbour must not abort the open of the row the user
  // picked: this summary is rail context, so it degrades to "no PGN". Nothing
  // is invented — an unread record gets no fingerprint and no revision, so a
  // later save still fails safe instead of adopting an unverified identity.
  String pgn;
  try {
    pgn = localGame.rawPgn.trim();
  } on Object {
    pgn = '';
  }
  final lastFen =
      game.mainline.isNotEmpty ? game.mainline.last.fen : game.startingFen;
  return TournamentGameSummary(
    id: localGame.id,
    name: localGame.title,
    whitePlayer: s('White'),
    blackPlayer: s('Black'),
    whiteFederation: localPgnFederation(md, 'White'),
    blackFederation: localPgnFederation(md, 'Black'),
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
      pgnFingerprint: pgn.isEmpty ? '' : localChessPgnFingerprint(pgn),
      recordRevision: pgn.isEmpty ? '' : localPgnRecordRevision(pgn),
      title: localGame.title,
    ),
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

/// The header's icon well, sized for the bar it folds into.
class _LocalBarIcon extends StatelessWidget {
  const _LocalBarIcon({required this.icon});

  final IconData icon;

  @override
  Widget build(BuildContext context) => Container(
    width: 24,
    height: 24,
    alignment: Alignment.center,
    decoration: BoxDecoration(
      color: context.chessColors.accent.withValues(alpha: 0.12),
      borderRadius: BorderRadius.circular(6),
      border: Border.all(
        color: context.chessColors.accent.withValues(alpha: 0.38),
      ),
    ),
    child: Icon(icon, color: context.chessColors.accent, size: 13),
  );
}

IconData _iconFor(LocalChessNode node) {
  return switch (node) {
    LocalChessFolderNode() => Icons.folder_rounded,
    LocalChessFileNode(status: LocalChessFileStatus.parsed) =>
      Icons.description_outlined,
    LocalChessFileNode(status: LocalChessFileStatus.noGames) =>
      Icons.article_outlined,
    LocalChessFileNode(status: LocalChessFileStatus.unsupported) =>
      Icons.lock_outline_rounded,
    LocalChessFileNode(status: LocalChessFileStatus.failed) =>
      Icons.error_outline_rounded,
    _ => Icons.insert_drive_file_outlined,
  };
}
