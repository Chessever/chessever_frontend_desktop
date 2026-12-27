part of 'collections_pane.dart';

// Searching the authors already on screen misses authors on later pages.
// Ask the same service as the catalog, leaving out book-only sort keys.
final _phoneAuthors = StateNotifierProvider.autoDispose.family<
  CollectionCatalogNotifier<CollectionAuthor>,
  CollectionCatalogState<CollectionAuthor>,
  CollectionSearchQuery
>((ref, query) {
  final reader = ref.watch(collectionsReaderProvider);
  return CollectionCatalogNotifier<CollectionAuthor>(
    (offset) => reader.searchAuthors(query, offset),
    idOf: (author) => author.id,
  );
});

class _PhoneCollections extends ConsumerWidget {
  const _PhoneCollections({
    required this.catalog,
    required this.query,
    required this.authorSearch,
    required this.selected,
    required this.author,
    required this.viewMode,
    required this.onAuthor,
    required this.search,
    required this.onSearch,
    required this.filterCount,
    required this.onFilters,
    required this.onReset,
    required this.sort,
    required this.onSort,
    required this.onRefresh,
  });

  final CollectionCatalogState<Collection> catalog;
  final CollectionSearchQuery query;
  final String authorSearch;
  final ValueNotifier<int> selected;
  final CollectionAuthor? author;
  final ValueNotifier<_CollectionsViewMode> viewMode;
  final ValueChanged<CollectionAuthor?> onAuthor;
  final TextEditingController search;
  final ValueChanged<String> onSearch;
  final int filterCount;
  final VoidCallback onFilters;
  final VoidCallback onReset;
  final CollectionCatalogSort sort;
  final ValueChanged<CollectionSortColumn> onSort;
  final VoidCallback onRefresh;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final identity = ref.watch(publisherIdentityProvider).valueOrNull;
    final canPublish = identity?.canPublish ?? false;
    final isSuperadmin = identity?.isSuperadmin ?? false;
    final pendingCount =
        isSuperadmin
            ? ref.watch(pendingReviewCountProvider).valueOrNull ?? 0
            : 0;
    if (viewMode.value == _CollectionsViewMode.reviewQueue && isSuperadmin) {
      return PhoneDiscoveryPage(
        title: 'Review queue',
        onBack: () => viewMode.value = _CollectionsViewMode.catalog,
        pageBuilder:
            (_, _) => CollectionAdminReviewView(onCatalogChanged: onRefresh),
      );
    }
    if (viewMode.value == _CollectionsViewMode.myBooks && canPublish) {
      return PhoneDiscoveryPage(
        title: 'My books',
        onBack: () => viewMode.value = _CollectionsViewMode.catalog,
        pageBuilder: (_, _) => _MyBooksView(onCatalogChanged: onRefresh),
      );
    }
    final writer = author;
    final browsing = selected.value != 0;
    final books = selected.value == 1;
    final filters = _filterButton(context, filterCount, onFilters);
    final authorQuery = CollectionSearchQuery(
      text: authorSearch,
      eco: query.eco,
      minYear: query.minYear,
      maxYear: query.maxYear,
    );
    final authorsProvider =
        authorQuery.isActive
            ? _phoneAuthors(authorQuery)
            : collectionAuthorsProvider;
    final authors = ref.watch(authorsProvider);

    void actions() => showPhoneEventSheet(context, [
      if (isSuperadmin && writer == null)
        PhoneEventAction(
          label:
              pendingCount > 0
                  ? 'Review queue ($pendingCount)'
                  : 'Review queue',
          icon: Icons.fact_check_outlined,
          onPress: () => viewMode.value = _CollectionsViewMode.reviewQueue,
        ),
      if (canPublish && writer == null)
        PhoneEventAction(
          label: 'My books',
          icon: Icons.menu_book_outlined,
          onPress: () => viewMode.value = _CollectionsViewMode.myBooks,
        ),
      PhoneEventAction(
        label: 'Refresh',
        icon: Icons.refresh_rounded,
        onPress: () {
          onRefresh();
          if (authorQuery.isActive) {
            ref.read(authorsProvider.notifier).refresh();
          }
        },
      ),
      if (filterCount > 0)
        PhoneEventAction(
          label: 'Clear filters',
          icon: Icons.filter_alt_off_outlined,
          onPress: onReset,
        ),
      if (books) ...[
        Padding(
          padding: EdgeInsets.fromLTRB(8, 14, 8, 6),
          child: Text(
            'Sort by',
            style: TextStyle(
              color: context.chessColors.secondary,
              fontSize: 13,
            ),
          ),
        ),
        for (final column in CollectionSortColumn.values)
          PhoneEventAction(
            label:
                '${column.label[0].toUpperCase()}${column.label.substring(1)}'
                '${sort.column == column ? (sort.ascending ? " ↑" : " ↓") : ""}',
            icon: Icons.sort_rounded,
            selected:
                sort.column == column ||
                (sort.isStandard &&
                    column == CollectionSortColumn.lastGameAdded),
            onPress: () => onSort(column),
          ),
      ],
    ]);

    return PhoneDiscoveryPage(
      key: ValueKey(writer?.id),
      title: writer?.name ?? 'Collections',
      onBack: writer == null ? null : () => onAuthor(null),
      tabs:
          writer == null
              ? const ['About', 'Collections', 'Authors']
              : const ['About', 'Collections'],
      selected: selected.value,
      onSelected: (index) => selected.value = index,
      searchController: search,
      onSearch: onSearch,
      canSearch: browsing,
      searchHint: books ? 'Search collections' : 'Search authors',
      searchTrailing: filters,
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (browsing) filters,
          PhoneEventButton(
            label: 'Collection options',
            icon: const Icon(FIcons.ellipsisVertical),
            onPress: actions,
          ),
        ],
      ),
      pageBuilder:
          (_, index) => switch (index) {
            0 =>
              writer == null
                  ? const _PhoneCollectionsAbout()
                  : _AuthorAbout(author: writer, listed: catalog.total),
            1 => _PhoneCatalogList<Collection>(
              key: PageStorageKey(query),
              name: 'collections',
              state: catalog,
              onRefresh: onRefresh,
              onMore:
                  () =>
                      ref
                          .read(collectionCatalogProvider(query).notifier)
                          .loadMore(),
              onClear:
                  query.text.isNotEmpty || filterCount > 0 ? onReset : null,
              row: (item) => _PhoneCollectionCard(collection: item),
            ),
            _ => _PhoneCatalogList<CollectionAuthor>(
              key: PageStorageKey(authorQuery),
              name: 'authors',
              state: authors,
              onRefresh: () => ref.read(authorsProvider.notifier).refresh(),
              onMore: () => ref.read(authorsProvider.notifier).loadMore(),
              onClear: authorQuery.isActive ? onReset : null,
              row:
                  (item) => _PhoneAuthorCard(
                    author: item,
                    onOpen: () => onAuthor(item),
                  ),
            ),
          },
    );
  }
}

Widget _filterButton(BuildContext context, int count, VoidCallback onPress) =>
    PhoneEventButton(
      label: count > 0 ? 'Filters ($count)' : 'Filters',
      icon: Icon(
        Icons.tune_rounded,
        color:
            count > 0
                ? context.chessColors.accent
                : context.chessColors.foreground,
      ),
      onPress: onPress,
    );

class _PhoneCollectionsAbout extends StatelessWidget {
  const _PhoneCollectionsAbout();

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
    children: [
      Text(
        'About collections',
        style: TextStyle(
          color: context.chessColors.foreground,
          fontSize: 18,
          fontWeight: FontWeight.w700,
        ),
      ),
      SizedBox(height: 12),
      Text(
        'Explore curated chess games with their original PGN annotations and variations.',
        style: TextStyle(
          color: context.chessColors.foreground,
          fontSize: 14,
          height: 1.5,
        ),
      ),
      SizedBox(height: 16),
      Text(
        'Open a collection to read about it, replay its games, or browse its players. '
        'Use search and filters to find games, or choose Authors to see the collections by each author.',
        style: TextStyle(
          color: context.chessColors.secondary,
          fontSize: 14,
          height: 1.5,
        ),
      ),
    ],
  );
}

class _PhoneCatalogList<T> extends HookWidget {
  const _PhoneCatalogList({
    required super.key,
    required this.state,
    required this.name,
    required this.onRefresh,
    required this.onMore,
    required this.onClear,
    required this.row,
  });
  final CollectionCatalogState<T> state;
  final String name;
  final VoidCallback onRefresh;
  final VoidCallback onMore;
  final VoidCallback? onClear;
  final Widget Function(T) row;

  @override
  Widget build(BuildContext context) {
    final scroll = useDesktopScrollController();
    useEffect(() {
      if (!state.hasMore || state.isLoadingMore || state.moreError != null) {
        return null;
      }
      var watching = true;
      void loadIfNeeded() {
        if (watching &&
            scroll.hasClients &&
            scroll.position.extentAfter < 450) {
          onMore();
        }
      }

      scroll.addListener(loadIfNeeded);
      WidgetsBinding.instance.addPostFrameCallback((_) => loadIfNeeded());
      return () {
        watching = false;
        scroll.removeListener(loadIfNeeded);
      };
    }, [state, scroll]);

    if (state.isLoading) return const CollectionLoading();
    final error = state.error;
    final badQuery =
        error is CollectionsRequestException && error.statusCode == 400;
    if (error != null && !badQuery) {
      return CollectionLoadError(
        title: "Couldn't load $name.",
        error: error,
        onRetry: onRefresh,
      );
    }
    if (state.items.isEmpty) {
      return ListView(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 32),
        children: [
          Text(
            badQuery
                ? 'Check your search'
                : onClear == null
                ? 'No $name yet'
                : 'No matching $name',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: context.chessColors.foreground,
              fontSize: 16,
              fontWeight: FontWeight.w600,
            ),
          ),
          if (onClear != null)
            Center(
              child: DesktopToolbarPillButton(
                label: 'Clear search and filters',
                icon: Icons.close_rounded,
                onPress: onClear!,
              ),
            ),
        ],
      );
    }
    return ListView.separated(
      controller: scroll,
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 80),
      itemCount: state.items.length + (state.hasMore ? 1 : 0),
      separatorBuilder: (_, _) => const SizedBox(height: 8),
      itemBuilder:
          (_, index) =>
              index < state.items.length
                  ? row(state.items[index])
                  : SizedBox(
                    height: 56,
                    child: _CatalogFooter(
                      failed: state.moreError != null,
                      onRetry: onMore,
                    ),
                  ),
    );
  }
}

TextStyle _phoneCardTitle(BuildContext context) => TextStyle(
  color: context.chessColors.foreground,
  fontWeight: FontWeight.w600,
  fontSize: 16,
  height: 1.2,
);
TextStyle _phoneCardNote(BuildContext context) => TextStyle(
  color: context.chessColors.secondary,
  fontSize: 12,
  height: 1.33,
  fontFeatures: [FontFeature.tabularFigures()],
);
BoxDecoration _phoneCardSurface(BuildContext context) => BoxDecoration(
  color: context.chessColors.panel,
  borderRadius: BorderRadius.all(Radius.circular(8)),
);

class _PhoneAuthorCard extends StatelessWidget {
  const _PhoneAuthorCard({required this.author, required this.onOpen});
  final CollectionAuthor author;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) => DesktopTappable(
    onPress: onOpen,
    child: Container(
      decoration: _phoneCardSurface(context),
      padding: const EdgeInsets.all(12),
      child: Row(
        children: [
          _AuthorPhoto(url: author.avatarUrl, size: 54),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  author.name,
                  style: _phoneCardTitle(context),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 4),
                Text(
                  [
                    author.bookCount == 1
                        ? '1 collection'
                        : '${author.bookCount} collections',
                    if (author.gameCount > 0)
                      collectionGamesLabel(author.gameCount),
                  ].join(' · '),
                  style: _phoneCardNote(context),
                ),
              ],
            ),
          ),
          Icon(
            FIcons.chevronRight,
            size: 18,
            color: context.chessColors.secondary,
          ),
        ],
      ),
    ),
  );
}

List<Widget> _phoneCollectionActions(
  BuildContext context,
  Collection collection,
  bool starred,
) => [
  PhoneEventAction(
    label: starred ? 'Unstar' : 'Star',
    icon: starred ? Icons.star_rounded : Icons.star_outline_rounded,
    onPress: () => pressCollectionStar(context, collection),
  ),
  PhoneEventAction(
    label: 'Share collection',
    icon: Icons.ios_share_rounded,
    onPress:
        () => runCollectionShareAction(
          context,
          collection,
          CollectionShareAction.share,
        ),
  ),
  PhoneEventAction(
    label: 'Copy collection link',
    icon: Icons.copy_rounded,
    onPress:
        () => runCollectionShareAction(
          context,
          collection,
          CollectionShareAction.copyLink,
        ),
  ),
];

class _PhoneCollectionCard extends ConsumerWidget {
  const _PhoneCollectionCard({required this.collection});
  final Collection collection;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final book = collection.kind == CollectionKind.book;
    final starred = ref.watch(collectionStarredProvider(collection.slug));
    final purchases = ref.watch(collectionPurchaseClientProvider);
    final offer = collectionOfferNote(
      collection,
      owned: collectionIsOwned(collection, watchOwnedCollectionIds(ref)),
      sells: purchases.sells,
      usdPrices: purchases.showsUsdPrices,
    );
    final stars = collectionStarCount(ref, collection);
    final views = collectionViewCount(ref, collection);
    final author = collectionCredit(collection);
    final date = collectionDateRange(collection.dateStart, collection.dateEnd);
    final identity =
        book
            ? (author == null ? collection.subtitle : 'by $author')
            : [
              if (collection.location != null) collection.location,
              if (date != null) date,
            ].join(' · ');
    final caption = collectionCaption(collection);
    void open() => openCollectionTab(ref, collection);
    final width = (MediaQuery.sizeOf(context).width * .275).clamp(76.0, 108.0);

    return GestureDetector(
      onLongPress:
          () => showPhoneEventSheet(context, [
            PhoneEventAction(
              label: 'Open',
              icon: Icons.open_in_new_rounded,
              onPress: open,
            ),
            ..._phoneCollectionActions(context, collection, starred),
          ]),
      child: DesktopTappable(
        onPress: open,
        child: Container(
          decoration: _phoneCardSurface(context),
          padding: const EdgeInsets.all(6),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _PhoneCollectionCover(collection: collection, width: width),
              const SizedBox(width: 10),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        collection.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: _phoneCardTitle(context),
                      ),
                      if (identity != null && identity.isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text(
                          identity,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: _phoneCardNote(context),
                        ),
                      ],
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 10,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            collectionGamesLabel(collection.gameCount),
                            style: _phoneCardNote(context),
                          ),
                          if (book)
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.visibility_outlined,
                                  size: 14,
                                  color: context.chessColors.secondary,
                                ),
                                const SizedBox(width: 4),
                                Text('$views', style: _phoneCardNote(context)),
                              ],
                            ),
                          if (offer != null)
                            Text(offer, style: _phoneCardNote(context)),
                        ],
                      ),
                      if (caption != null && caption != identity) ...[
                        const SizedBox(height: 6),
                        Text(
                          caption,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: _phoneCardNote(context),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              DesktopTappable(
                semanticsLabel:
                    '${starred ? 'Unstar' : 'Star'} ${collection.title}',
                onPress: () => pressCollectionStar(context, collection),
                child: SizedBox(
                  width: 44,
                  height: 64,
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      DesktopIcon(
                        starred ? SvgAsset.starFilledIcon : SvgAsset.starIcon,
                        color: starred ? null : context.chessColors.secondary,
                        size: 20,
                      ),
                      if (book && stars > 0) ...[
                        const SizedBox(height: 5),
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text('$stars', style: _phoneCardNote(context)),
                        ),
                      ],
                    ],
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

/// Keep the entire standing jacket visible in the same 5:4 slot as event art.
class _PhoneCollectionCover extends StatelessWidget {
  const _PhoneCollectionCover({required this.collection, required this.width});
  final Collection collection;
  final double width;

  @override
  Widget build(BuildContext context) {
    final address = collection.coverUrl?.trim() ?? '';
    final event = collection.kind == CollectionKind.event;
    final fallback = Center(
      child:
          event
              ? Icon(
                Icons.emoji_events_rounded,
                color: context.chessColors.accent,
                size: 42,
              )
              : SizedBox.square(
                dimension: width * .46,
                child: CustomPaint(
                  painter: _BookPlatePainter(context.chessColors.foreground),
                ),
              ),
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(6),
      child: Container(
        width: width,
        height: width * .8,
        color: context.chessColors.hover,
        child:
            address.isEmpty
                ? fallback
                : CachedNetworkImage(
                  imageUrl: address,
                  fit: event ? BoxFit.cover : BoxFit.contain,
                  memCacheWidth: collectionThumbDecodeWidth(context, width),
                  imageRenderMethodForWeb: ImageRenderMethodForWeb.HttpGet,
                  placeholder: (_, _) => fallback,
                  errorWidget: (_, _, _) => fallback,
                ),
      ),
    );
  }
}

// The phone library's three stacked boards, on a 16-unit pixel grid.
class _BookPlatePainter extends CustomPainter {
  const _BookPlatePainter(this.ink);

  /// The theme's text colour; the boards are tints of it.
  final Color ink;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..isAntiAlias = false;
    final step = size.shortestSide / 16;
    void square(int x, int y, int side, double tint) => canvas.drawRect(
      Rect.fromLTWH(x * step, y * step, side * step, side * step),
      paint..color = ink.withValues(alpha: tint),
    );
    square(0, 0, 12, .08);
    square(2, 2, 12, .08);
    square(4, 4, 12, .16);
    for (int row = 0; row < 4; row++) {
      for (int col = 0; col < 4; col++) {
        if ((row + col).isEven) square(4 + 3 * col, 4 + 3 * row, 3, .5);
      }
    }
  }

  @override
  bool shouldRepaint(_BookPlatePainter oldDelegate) => oldDelegate.ink != ink;
}

class _PhoneCollectionScope extends StatelessWidget {
  const _PhoneCollectionScope({
    required this.sections,
    required this.selected,
    required this.onSection,
    required this.player,
    required this.onClearPlayer,
    required this.filterCount,
    required this.onReset,
  });

  final List<CollectionSection> sections;
  final CollectionSection? selected;
  final ValueChanged<CollectionSection?> onSection;
  final CollectionPlayer? player;
  final VoidCallback onClearPlayer;
  final int filterCount;
  final VoidCallback onReset;

  @override
  Widget build(BuildContext context) {
    void pick() => showPhoneEventSheet(context, [
      PhoneEventAction(
        label: 'All games',
        selected: selected == null,
        onPress: () => onSection(null),
      ),
      for (final section in sections)
        PhoneEventAction(
          label: _sectionLabel(section),
          selected: selected?.id == section.id,
          icon:
              section.kind == CollectionSectionKind.part
                  ? Icons.folder_open_rounded
                  : null,
          onPress: () => onSection(section),
        ),
    ]);

    Widget option(String label, IconData icon, VoidCallback action) => Flexible(
      child: DesktopTappable(
        onPress: action,
        child: SizedBox(
          height: 44,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: context.chessColors.foreground,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const SizedBox(width: 4),
              Icon(icon, color: context.chessColors.accent, size: 18),
            ],
          ),
        ),
      ),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        spacing: 10,
        children: [
          if (sections.isNotEmpty)
            option(
              selected == null ? 'All games' : _sectionLabel(selected!),
              FIcons.chevronDown,
              pick,
            ),
          if (player case final current?)
            option(current.name, FIcons.x, onClearPlayer),
          if (filterCount > 0)
            option('Filters ($filterCount)', FIcons.x, onReset),
        ],
      ),
    );
  }
}

class _PhoneCollectionPlayer extends HookWidget {
  const _PhoneCollectionPlayer({
    required this.rank,
    required this.player,
    required this.onOpen,
  });
  final int rank;
  final CollectionPlayer player;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final fideId = player.fideId;
    final photo = useFuture(
      useMemoized(
        () =>
            fideId == null || fideId.isEmpty
                ? null
                : FidePhotoService.getPhotoUrlOrNull(fideId),
        [fideId],
      ),
      preserveState: false,
    );
    final fed = player.fed?.trim() ?? '';
    final rating = player.bestElo ?? 0;
    return PhoneStandingFrame(
      rank: rank,
      semanticsLabel: [
        player.title,
        player.name,
        fed,
        if (rating > 0) '$rating',
        collectionGamesLabel(player.games),
        'Show their games',
      ].whereType<String>().where((s) => s.isNotEmpty).join(', '),
      onOpen: onOpen,
      avatar:
          (size) => PlayerInitialsAvatar(
            photoUrl: photo.data,
            initials: getPlayerInitials(player.name),
            size: size,
            title: player.title,
            borderRadius: 8,
          ),
      identity: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            player.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: _phoneCardTitle(context),
          ),
          if (fed.isNotEmpty || rating > 0) ...[
            const SizedBox(height: 4),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                spacing: 6,
                children: [
                  if (fed.isNotEmpty && fed != '?')
                    FederationFlag(
                      federation: fed,
                      width: 18,
                      height: 12,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  if (rating > 0)
                    Text(
                      '$rating',
                      style: TextStyle(
                        color: context.chessColors.secondary,
                        fontSize: 14,
                      ),
                    ),
                ],
              ),
            ),
          ],
        ],
      ),
      score: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 6,
        children: [
          DesktopIcon(
            SvgAsset.chase_grid,
            color: context.chessColors.secondary,
            size: 18,
          ),
          Text('${player.games}', style: _phoneCardTitle(context)),
        ],
      ),
    );
  }
}
