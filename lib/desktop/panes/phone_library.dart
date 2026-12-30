part of 'library_pane.dart';

class _PhoneLibraryBoardButton extends ConsumerWidget {
  const _PhoneLibraryBoardButton();

  @override
  Widget build(BuildContext context, WidgetRef ref) => PhoneEventButton(
    label: 'Open board',
    icon: SvgPicture.asset(SvgAsset.analysisBoard, width: 23, height: 23),
    onPress:
        () => ref
            .read(desktopTabsProvider.notifier)
            .open(TabKind.board, reuseExisting: false, focus: true),
  );
}

String _phoneChildCount(int count) => '$count ${count == 1 ? "item" : "items"}';

class _PhoneLibraryList extends ConsumerWidget {
  const _PhoneLibraryList({
    super.key,
    required this.itemBuilder,
    required this.count,
    required this.showLikes,
    required this.onMyLikes,
    required this.loading,
    required this.filtered,
    this.emptyActions,
  });
  final IndexedWidgetBuilder itemBuilder;
  final int count;
  final bool showLikes;
  final VoidCallback onMyLikes;
  final bool loading;
  final bool filtered;
  final Widget? emptyActions;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final owned = ref.watch(libraryFoldersStreamProvider);
    final sharing = ref.watch(subscribedBooksProvider);
    final failed = owned.hasError || sharing.hasError;
    final liked = owned.valueOrNull?.firstWhereOrNull(
      (folder) => folder.isLikedGames,
    );
    final likes =
        showLikes && liked != null
            ? ref.watch(folderAnalysisCountProvider(liked.id)).valueOrNull
            : null;
    Future<void> refresh() async {
      ref.invalidate(libraryFoldersStreamProvider);
      ref.invalidate(subscribedBooksProvider);
      ref.invalidate(twicDatabaseTotalGamesProvider);
      if (liked != null) ref.invalidate(folderAnalysisCountProvider(liked.id));
      try {
        await Future.wait([
          ref.read(libraryFoldersStreamProvider.future),
          ref.read(subscribedBooksProvider.future),
        ]);
      } catch (_) {
        // Show the retry action alongside any folders that are still available.
      }
    }

    return RefreshIndicator(
      onRefresh: refresh,
      color: context.chessColors.accent,
      backgroundColor: context.chessColors.panel,
      child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            sliver: SliverList.builder(
              itemCount: count + (showLikes ? 1 : 0),
              itemBuilder: (context, index) {
                final myLikes = showLikes && index == 0;
                return Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child:
                      myLikes
                          ? _PhoneLibraryCard(
                            title: 'My Likes',
                            subtitle:
                                likes == null
                                    ? 'Games you liked'
                                    : '${formatCompactCount(likes)} ${likes == 1 ? "game" : "games"}',
                            onTap: onMyLikes,
                          )
                          : itemBuilder(context, index - (showLikes ? 1 : 0)),
                );
              },
            ),
          ),
          if (failed || loading || (count == 0 && !showLikes))
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(24, 24, 24, 32),
                child: Column(
                  children: [
                    if (failed) ...[
                      Text(
                        'Some cloud folders could not load.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: context.chessColors.secondary,
                          fontSize: 14,
                        ),
                      ),
                      const SizedBox(height: 10),
                      DesktopToolbarPillButton(
                        label: 'Retry',
                        icon: FIcons.refreshCw,
                        onPress: refresh,
                      ),
                    ] else if (loading)
                      const DesktopSpinner()
                    else ...[
                      Text(
                        filtered
                            ? 'No results match your search'
                            : 'This folder is empty',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: context.chessColors.secondary,
                          fontSize: 14,
                        ),
                      ),
                      if (emptyActions != null) ...[
                        const SizedBox(height: 16),
                        emptyActions!,
                      ],
                    ],
                  ],
                ),
              ),
            ),
          const SliverToBoxAdapter(child: SizedBox(height: 32)),
        ],
      ),
    );
  }
}

/// A tap opens the destination. The overflow target and a long press expose
/// the same actions that desktop users get from the context menu.
class _PhoneLibraryCard extends StatelessWidget {
  const _PhoneLibraryCard({
    super.key,
    required this.title,
    required this.subtitle,
    this.secondary,
    required this.onTap,
    this.onMore,
    this.onPreview,
    this.kind,
    this.pinned = false,
  });
  final String title;
  final String subtitle;
  final String? secondary;
  final VoidCallback onTap;
  final _DatabaseBoardIconKind? kind;
  final ValueChanged<Offset>? onMore;
  final VoidCallback? onPreview;
  final bool pinned;

  void _sources(BuildContext context) {
    showPhoneEventSheet(context, [
      Padding(
        padding: EdgeInsets.fromLTRB(8, 8, 8, 14),
        child: Text(
          'ChessEver source databases',
          style: TextStyle(
            color: context.chessColors.foreground,
            fontSize: 16,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      for (final (name, url) in [
        ('Lichess', 'https://lichess.org/'),
        ('TWIC', 'https://theweekinchess.com/'),
        (
          'Lumbra’s Gigabase',
          'https://lumbrasgigabase.com/en/download-in-pgn-format-en/',
        ),
        ('ChessEver', 'https://chessever.com/'),
      ])
        PhoneEventAction(
          label: name,
          icon: FIcons.externalLink,
          onPress: () async {
            try {
              if (await launchUrl(
                Uri.parse(url),
                mode: LaunchMode.externalApplication,
              )) {
                return;
              }
            } catch (_) {
              // Browser permission or missing URL handler.
            }
            if (context.mounted) {
              showDesktopToast(
                context,
                'Could not open the link.',
                error: true,
              );
            }
          },
        ),
      if (onPreview != null)
        PhoneEventAction(
          label: 'Preview database',
          icon: FIcons.eye,
          onPress: onPreview!,
        ),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final master = kind == _DatabaseBoardIconKind.twic;
    final featured = kind == null || master;
    final side = featured ? 64.0 : 36.0;
    final owner = secondary?.trim();
    final device = kind == _DatabaseBoardIconKind.localDatabase;
    final shared = kind == _DatabaseBoardIconKind.subscribedDatabase;
    final more = onMore;
    final text = TextStyle(
      color: context.chessColors.secondary,
      fontSize: 12,
      height: 1.4,
      fontFeatures: [FontFeature.tabularFigures()],
    );
    return GestureDetector(
      onLongPressStart:
          more == null ? null : (details) => more(details.globalPosition),
      onSecondaryTapUp:
          more == null ? null : (details) => more(details.globalPosition),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: context.chessColors.panel,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          children: [
            Expanded(
              child: DesktopTappable(
                onPress: () {
                  FocusScope.of(context).unfocus();
                  onTap();
                },
                borderRadius: BorderRadius.circular(12),
                child: Padding(
                  padding: EdgeInsets.fromLTRB(12, 14, featured ? 0 : 3, 14),
                  child: Row(
                    children: [
                      if (kind == null)
                        PhoneLibraryHeart(size: side)
                      else
                        Stack(
                          clipBehavior: Clip.none,
                          children: [
                            Container(
                              alignment: Alignment.center,
                              width: side,
                              height: side,
                              decoration: BoxDecoration(
                                color: context.chessColors.background,
                                borderRadius: BorderRadius.circular(
                                  featured ? 18 : 10,
                                ),
                              ),
                              child:
                                  kind == _DatabaseBoardIconKind.folder
                                      ? Icon(
                                        FIcons.folder,
                                        size: 21,
                                        color: context.chessColors.foreground,
                                      )
                                      : _ChessDatabaseGlyph(
                                        color: context.chessColors.foreground,
                                        size: featured ? 36 : 20,
                                      ),
                            ),
                            if (shared || device || pinned)
                              Positioned(
                                bottom: -3,
                                right: -3,
                                child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    color: context.chessColors.hover,
                                    shape: BoxShape.circle,
                                  ),
                                  child: Padding(
                                    padding: const EdgeInsets.all(3),
                                    child: Icon(
                                      shared
                                          ? FIcons.link
                                          : device
                                          ? FIcons.hardDrive
                                          : FIcons.pin,
                                      size: 11,
                                      color: context.chessColors.foreground,
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      const SizedBox(width: 9),
                      Expanded(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                                color: context.chessColors.foreground,
                                height: 1.4,
                              ),
                            ),
                            if (owner != null && owner.isNotEmpty)
                              Text(
                                'by $owner',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: text,
                              ),
                            Text(
                              device ? 'Local · $subtitle' : subtitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: text,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            if (master)
              PhoneEventButton(
                label: 'Database sources and preview',
                icon: Icon(
                  FIcons.info,
                  size: 20,
                  color: context.chessColors.secondary,
                ),
                onPress: () => _sources(context),
              ),
            if (more == null)
              DesktopTappable(
                onPress: onTap,
                child: SizedBox(
                  width: 36,
                  height: 52,
                  child: Icon(
                    FIcons.chevronRight,
                    size: 22,
                    color: context.chessColors.secondary,
                  ),
                ),
              )
            else
              Builder(
                builder:
                    (target) => PhoneEventButton(
                      label: 'Actions for $title',
                      icon: Icon(
                        FIcons.ellipsisVertical,
                        size: 22,
                        color: context.chessColors.secondary,
                      ),
                      onPress: () {
                        final box = target.findRenderObject()! as RenderBox;
                        more(box.localToGlobal(Offset(0, box.size.height / 2)));
                      },
                    ),
              ),
          ],
        ),
      ),
    );
  }
}

class _PhoneLibraryPreviewBar extends StatelessWidget {
  const _PhoneLibraryPreviewBar({required this.title, required this.onBack});
  final String title;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      _libraryBack(onBack),
      Expanded(
        child: Text(
          title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: context.chessColors.foreground,
            fontSize: 16,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
      const _PhoneLibraryBoardButton(),
    ],
  );
}

Widget _libraryBack(VoidCallback back) => PhoneEventButton(
  label: 'Back',
  icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 19),
  onPress: back,
);

class _PhoneLibraryBar extends HookConsumerWidget {
  const _PhoneLibraryBar({
    required this.title,
    required this.onBack,
    required this.search,
    required this.focus,
    required this.onSearch,
    required this.onSubmit,
    required this.onNewFolder,
    required this.onNewDatabase,
    required this.onPaste,
    required this.onImport,
    required this.source,
    required this.onSource,
    required this.folders,
  });
  final String? title;
  final VoidCallback? onBack;
  final TextEditingController search;
  final FocusNode focus;
  final ValueChanged<String> onSearch;
  final VoidCallback onSubmit;
  final VoidCallback? onNewFolder;
  final VoidCallback onNewDatabase;
  final VoidCallback onPaste;
  final VoidCallback onImport;
  final LibraryDatabaseCatalogSourceFilter source;
  final ValueChanged<LibraryDatabaseCatalogSourceFilter> onSource;
  final List<LibraryFolder> folders;

  void _add(BuildContext context) {
    showPhoneEventSheet(context, [
      PhoneEventAction(
        label: 'New database',
        icon: FIcons.database,
        onPress: onNewDatabase,
      ),
      if (onNewFolder != null)
        PhoneEventAction(
          label: 'New folder',
          icon: FIcons.folderPlus,
          onPress: onNewFolder!,
        ),
      PhoneEventAction(
        label: 'Paste PGN',
        icon: FIcons.clipboardPaste,
        onPress: onPaste,
      ),
      PhoneEventAction(
        label: 'Import chess files',
        icon: FIcons.fileUp,
        onPress: onImport,
      ),
    ]);
  }

  void _filter(BuildContext context, WidgetRef ref) {
    final home = ref.read(myDatabasesFocusProvider);
    final hidden = folders.where(
      (f) => home.hiddenCloudFolderIds.contains(f.id),
    );
    showPhoneEventSheet(context, [
      for (final (value, label, icon) in [
        (LibraryDatabaseCatalogSourceFilter.all, 'All sources', FIcons.layers),
        (LibraryDatabaseCatalogSourceFilter.cloud, 'Cloud', FIcons.cloud),
        (LibraryDatabaseCatalogSourceFilter.local, 'Local', FIcons.hardDrive),
      ])
        PhoneEventAction(
          label: label,
          icon: icon,
          selected: source == value,
          onPress: () => onSource(value),
        ),
      if (hidden.isNotEmpty) ...[
        Padding(
          padding: EdgeInsets.fromLTRB(8, 16, 8, 6),
          child: Text(
            'Hidden from Library',
            style: TextStyle(
              color: context.chessColors.secondary,
              fontSize: 13,
            ),
          ),
        ),
        for (final folder in hidden)
          PhoneEventAction(
            label: 'Show ${folder.displayName}',
            icon: FIcons.eye,
            onPress: () async {
              try {
                await ref
                    .read(myDatabasesFocusProvider.notifier)
                    .showCloudFolder(folder.id);
              } catch (_) {
                if (context.mounted) {
                  showDesktopToast(
                    context,
                    'Could not restore the folder.',
                    error: true,
                  );
                }
              }
            },
          ),
      ],
    ]);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final editing = useListenable(focus).hasFocus;
    final back =
        onBack ??
        PhoneWebActions.maybeOf(context)?.onBack ??
        () => Navigator.maybePop(context);
    void cancel() {
      focus.unfocus();
      search.clear();
      onSearch('');
    }

    final filtered = source != LibraryDatabaseCatalogSourceFilter.all;
    return Padding(
      padding: const EdgeInsets.fromLTRB(6, 6, 8, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              _libraryBack(editing ? cancel : back),
              Expanded(
                child: DesktopSearchField(
                  controller: search,
                  focusNode: focus,
                  hintText: 'Search library',
                  onChanged: onSearch,
                  onEditingComplete: onSubmit,
                  onDismissEmpty: cancel,
                ),
              ),
              if (editing)
                DesktopTappable(
                  onPress: cancel,
                  child: Padding(
                    padding: EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                    child: Text(
                      'Cancel',
                      style: TextStyle(
                        fontSize: 14,
                        color: context.chessColors.accent,
                      ),
                    ),
                  ),
                )
              else ...[
                PhoneEventButton(
                  label: 'Filter library',
                  icon: Icon(
                    FIcons.slidersHorizontal,
                    size: 19,
                    color:
                        filtered
                            ? context.chessColors.accent
                            : context.chessColors.foreground,
                  ),
                  onPress: () => _filter(context, ref),
                ),
                const _PhoneLibraryBoardButton(),
                PhoneEventButton(
                  label: 'Add to library',
                  icon: DecoratedBox(
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: context.chessColors.foreground,
                    ),
                    child: Padding(
                      padding: EdgeInsets.all(5),
                      child: Icon(
                        FIcons.plus,
                        size: 21,
                        color: context.chessColors.panel,
                      ),
                    ),
                  ),
                  onPress: () => _add(context),
                ),
              ],
            ],
          ),
          if (title != null || filtered)
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 8, 8, 0),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      title ?? 'Library',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                        color: context.chessColors.foreground,
                      ),
                    ),
                  ),
                  if (filtered)
                    DesktopToolbarPillButton(
                      label:
                          source == LibraryDatabaseCatalogSourceFilter.cloud
                              ? 'Cloud'
                              : 'Local',
                      icon: FIcons.x,
                      onPress:
                          () =>
                              onSource(LibraryDatabaseCatalogSourceFilter.all),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
