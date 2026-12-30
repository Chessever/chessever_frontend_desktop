part of 'library_pane.dart';

/// Query text and tag chips work independently of Premium. Apply structured
/// filters only after admission, with the same matching rules as other lists.
void _applyPhoneLibraryFilters(
  List<SavedAnalysis> rows,
  Set<String> tags,
  GameFilter filter,
) {
  if (tags.isNotEmpty) {
    rows.removeWhere(
      (game) => !game.tags.any((tag) => tags.contains(tag.trim())),
    );
  }
  if (filter.hasActiveFilters) {
    final matches =
        GameFilterHelper.applyFilter(
          rows.map(savedAnalysisToCardGame).toList(growable: false),
          filter,
        ).map((game) => game.gameId).toSet();
    rows.removeWhere((game) => !matches.contains(game.id));
  }
}

class _PhoneSavedGames extends HookConsumerWidget {
  const _PhoneSavedGames({
    required this.args,
    required this.folder,
    required this.snapshot,
    required this.rows,
    required this.controller,
    required this.onSearch,
    required this.tags,
    required this.filter,
    required this.sort,
    required this.onOpen,
    required this.onRefresh,
    required this.onPaste,
    required this.onImport,
    required this.onAction,
  });

  final DatabaseWorkspaceArgs args;
  final LibraryFolder? folder;
  final LibraryCloudRowsSnapshot snapshot;
  final List<SavedAnalysis> rows;
  final TextEditingController controller;
  final ValueChanged<String> onSearch;
  final ValueNotifier<Set<String>> tags;
  final ValueNotifier<GameFilter> filter;
  final ValueNotifier<_SortConfig> sort;
  final ValueChanged<SavedAnalysis> onOpen;
  final VoidCallback onRefresh;
  final VoidCallback onPaste;
  final VoidCallback onImport;
  final void Function(SavedAnalysis, LibraryGameAction) onAction;

  void _gameActions(BuildContext context, SavedAnalysis row) {
    final entries = cloudDatabaseGameMenuEntries(writable: !args.isSubscribed);
    showPhoneEventSheet(context, [
      PhoneEventAction(
        label: 'Open game',
        icon: FIcons.arrowUpRight,
        onPress: () => onOpen(row),
      ),
      for (final entry
          in entries.whereType<DesktopContextMenuItem<LibraryGameAction>>())
        if (entry.enabled)
          PhoneEventAction(
            label: entry.label,
            icon: entry.icon,
            onPress: () => onAction(row, entry.value),
          ),
    ]);
  }

  void _databaseActions(BuildContext context, WidgetRef ref) {
    final source = folder;
    showPhoneEventSheet(context, [
      PhoneEventAction(
        label: 'Refresh',
        icon: FIcons.refreshCw,
        onPress: onRefresh,
      ),
      if (!args.isSubscribed && source != null) ...[
        PhoneEventAction(
          label: 'Export as PGN',
          icon: FIcons.download,
          onPress: () {
            unawaited(
              _onExport(
                context: context,
                ref: ref,
                folder: source,
                allFolders:
                    ref.read(libraryFoldersStreamProvider).asData?.value ??
                    const [],
              ),
            );
          },
        ),
        PhoneEventAction(
          label: 'Rename',
          icon: FIcons.pencil,
          onPress: () {
            unawaited(_onRename(context: context, ref: ref, folder: source));
          },
        ),
        if (libraryFolderCanPublish(source))
          PhoneEventAction(
            label: 'Publish / edit collection',
            icon: Icons.publish_rounded,
            onPress: () => showLibraryBookDialog(context, folder: source),
          ),
      ],
      Padding(
        padding: EdgeInsets.fromLTRB(8, 14, 8, 6),
        child: Text(
          'Sort by',
          style: TextStyle(color: context.chessColors.secondary, fontSize: 13),
        ),
      ),
      for (final column in _GamesTableColumn.values.where(
        (c) => c != _GamesTableColumn.number,
      ))
        PhoneEventAction(
          label:
              column.label +
              (sort.value.key == column.sortKey
                  ? (sort.value.dir == _SortDir.asc ? ' ↑' : ' ↓')
                  : ''),
          icon: Icons.sort_rounded,
          selected: sort.value.key == column.sortKey,
          onPress: () {
            final next = sort.value._toggleOrSet(column.sortKey);
            _gateCloudSort(context, next, () => sort.value = next);
          },
        ),
    ]);
  }

  Future<void> _filters(BuildContext context) async {
    final next = await showDesktopGameFilterDialog(
      context: context,
      currentFilter: filter.value,
      sections: const {
        DesktopGameFilterSection.timeControl,
        DesktopGameFilterSection.rating,
        DesktopGameFilterSection.eco,
        DesktopGameFilterSection.result,
        DesktopGameFilterSection.year,
      },
    );
    if (!context.mounted || next == null) return;
    void apply() => filter.value = next;
    if (!next.hasActiveFilters ||
        admitDesktopAction(
          ProviderScope.containerOf(context, listen: false),
          DesktopAccessContext(
            feature:
                args.isSubscribed
                    ? DesktopFeature.sharedBook
                    : DesktopFeature.ownedDocument,
            action: DesktopAction.filter,
            origin:
                args.isSubscribed
                    ? DesktopDiscoveryOrigin.sharedBook
                    : DesktopDiscoveryOrigin.ownedDocument,
            ownedDocument: !args.isSubscribed,
            filterCriteriaCount: next.activeFilterCount,
          ),
          surface: 'cloud_database_filter',
          resume: DesktopAccessResume(
            run: apply,
            stillMatches: () => context.mounted,
          ),
        )) {
      apply();
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final source = snapshot.rows;
    final counts = useMemoized(() {
      final map = <String, int>{};
      for (final game in source ?? const <SavedAnalysis>[]) {
        for (final label in normalizeLikeTagLabels(game.tags)) {
          map.update(label, (count) => count + 1, ifAbsent: () => 1);
        }
      }
      return map;
    }, [source]);
    final labels = {
      for (final tag in kLikeTags)
        if (counts.containsKey(tag.label)) tag.label,
      ...counts.keys,
      ...tags.value,
    };
    final searching = controller.text.trim().isNotEmpty;
    final hasGames = source?.isNotEmpty == true;
    final filterCount = filter.value.activeFilterCount;
    final filters = PhoneEventButton(
      label: 'Filter games',
      icon: Icon(
        FIcons.slidersHorizontal,
        color:
            filterCount > 0
                ? context.chessColors.accent
                : context.chessColors.foreground,
      ),
      onPress: () => _filters(context),
    );
    return PhoneDiscoveryPage(
      title: folder?.name ?? args.title,
      searchController: controller,
      onSearch: onSearch,
      canSearch: hasGames || searching,
      searchHint: 'Search games',
      searchTrailing: filters,
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const _PhoneLibraryBoardButton(),
          if (!args.isSubscribed)
            PhoneEventButton(
              label: 'Add games',
              icon: const Icon(FIcons.plus),
              onPress:
                  () => showPhoneEventSheet(context, [
                    PhoneEventAction(
                      label: 'Paste games',
                      icon: Icons.content_paste_rounded,
                      onPress: onPaste,
                    ),
                    PhoneEventAction(
                      label: 'Import files',
                      icon: Icons.file_upload_outlined,
                      onPress: onImport,
                    ),
                  ]),
            ),
          PhoneEventButton(
            label: 'Database options',
            icon: const Icon(FIcons.ellipsisVertical),
            onPress: () => _databaseActions(context, ref),
          ),
          if (hasGames || filterCount > 0) filters,
        ],
      ),
      pageBuilder: (_, _) {
        if (snapshot.isInitialLoading) {
          return const Center(child: DesktopSpinner());
        }
        if (snapshot.error != null) {
          return Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Could not load this database',
                  style: TextStyle(color: context.chessColors.foreground),
                ),
                const SizedBox(height: 10),
                DesktopToolbarPillButton(
                  label: 'Retry',
                  icon: Icons.refresh_rounded,
                  onPress: onRefresh,
                ),
              ],
            ),
          );
        }
        return CustomScrollView(
          key: PageStorageKey(snapshot.scope),
          slivers: [
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 4, 12, 8),
              sliver: SliverToBoxAdapter(
                child: Row(
                  children: [
                    if (args.isSubscribed) ...[
                      Icon(
                        FIcons.lock,
                        size: 14,
                        color: context.chessColors.secondary,
                        semanticLabel: 'Read-only',
                      ),
                      const SizedBox(width: 5),
                    ],
                    Expanded(
                      child: Text(
                        '${rows.length} ${rows.length == 1 ? 'game' : 'games'}',
                        style: TextStyle(
                          color: context.chessColors.secondary,
                          fontSize: 12,
                          fontFeatures: [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                    if (filterCount > 0)
                      DesktopToolbarPillButton(
                        label: 'Clear filters ($filterCount)',
                        icon: FIcons.x,
                        onPress: () => filter.value = GameFilter(),
                      ),
                  ],
                ),
              ),
            ),
            if (labels.isNotEmpty)
              SliverToBoxAdapter(
                child: SizedBox(
                  height: 50,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.fromLTRB(16, 0, 8, 12),
                    children: [
                      for (final label in labels)
                        Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: PhoneLibraryTagFilter(
                            label: label,
                            count: counts[label] ?? 0,
                            selected: tags.value.contains(label),
                            onPress: () {
                              final next = {...tags.value};
                              if (!next.remove(label)) next.add(label);
                              tags.value = next;
                            },
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            if (rows.isEmpty)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.only(top: 36),
                  child: Column(
                    children: [
                      Text(
                        hasGames
                            ? 'No matching games'
                            : 'This database is empty',
                        style: TextStyle(
                          color: context.chessColors.foreground,
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      if (searching ||
                          tags.value.isNotEmpty ||
                          filterCount > 0) ...[
                        const SizedBox(height: 12),
                        DesktopToolbarPillButton(
                          label: 'Show all games',
                          icon: FIcons.x,
                          onPress: () {
                            controller.clear();
                            onSearch('');
                            tags.value = {};
                            filter.value = GameFilter();
                          },
                        ),
                      ] else if (!args.isSubscribed) ...[
                        const SizedBox(height: 16),
                        _LibraryEmptyActions(
                          primaryLabel: 'Paste games',
                          primaryIcon: Icons.content_paste_rounded,
                          onPrimary: onPaste,
                          onImport: onImport,
                        ),
                      ],
                    ],
                  ),
                ),
              )
            else
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 80),
                sliver: SliverList.builder(
                  itemCount: rows.length,
                  itemBuilder: (context, index) {
                    final game = rows[index];
                    return Padding(
                      key: libraryDatabaseSavedRowKey(game.id),
                      padding: const EdgeInsets.only(bottom: 12),
                      child: _databaseWorkspaceClipboardShortcuts(
                        onCopy: () => onAction(game, LibraryGameAction.copyPgn),
                        child: PhoneLibraryGameCard(
                          analysis: game,
                          tagCounts: counts,
                          onTap: () => onOpen(game),
                          onMore: () => _gameActions(context, game),
                        ),
                      ),
                    );
                  },
                ),
              ),
          ],
        );
      },
    );
  }
}
