/// Collections: the published collections catalog, drawn as a read-only
/// Library.
///
/// The layout is Library Home's: a rail on the left (here the catalog and
/// its authors), the 48px bar with search and filters, the catalog list on
/// top and the selected collection's games beside a board preview below. A
/// double click opens a collection in its own tab, as a database does. Every
/// surface is a Library widget; nothing here draws its own chrome.
library;

import 'package:chessever/desktop/state/collections_covers.dart';
import 'package:chessever/desktop/widgets/collections/collection_cover_card.dart';
import 'package:chessever/desktop/widgets/page_scaffold.dart';
import 'package:chessever/desktop/state/direct_screen_preview.dart';
import 'package:chessever/desktop/widgets/desktop_scroll_controller.dart';

import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:cached_network_image_platform_interface/cached_network_image_platform_interface.dart';
import 'package:collection/collection.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:forui/forui.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/events/phone_event_header.dart';
import 'package:chessever/desktop/services/billing/collection_purchase_client.dart';
import 'package:chessever/desktop/shell/compact_web_layout.dart';
import 'package:chessever/desktop/widgets/desktop_game_card.dart';
import 'package:chessever/desktop/widgets/desktop_icon.dart';
import 'package:chessever/desktop/widgets/desktop_tappable.dart';
import 'package:chessever/desktop/widgets/game_card_data.dart';
import 'package:chessever/desktop/widgets/phone_discovery.dart';
import 'package:chessever/desktop/widgets/phone_standing_row.dart';
import 'package:chessever/screens/tour_detail/games_tour/providers/games_list_view_mode_provider.dart';
import 'package:chessever/services/fide_photo_service.dart';
import 'package:chessever/utils/svg_asset.dart';
import 'package:chessever/widgets/federation_flag.dart';
import 'package:chessever/widgets/player_initials_avatar.dart';
import 'package:chessever/desktop/widgets/collections/collection_counts_refresher.dart';
import 'package:chessever/desktop/panes/library_pane.dart'
    show
        LibraryEmptyState,
        LibraryHomeBar,
        LibraryRailGroupHeader,
        LibraryRailHeader,
        LibraryRailLoading,
        LibraryRailRow,
        LibraryReadOnlyGamesPreview,
        LibraryWorkspaceHeader;
import 'package:chessever/desktop/services/collection_publisher.dart';
import 'package:chessever/desktop/services/collections_reader.dart';
import 'package:chessever/desktop/widgets/collections/collection_admin_review_view.dart';
import 'package:chessever/desktop/widgets/collections/collection_book_editor.dart';
import 'package:chessever/desktop/widgets/collections/collection_create_dialog.dart';
import 'package:chessever/desktop/shell/desktop_pane.dart';
import 'package:chessever/desktop/shell/desktop_pane_navigation.dart';
import 'package:chessever/desktop/state/collections_catalog.dart';
import 'package:chessever/desktop/widgets/collections/collection_actions.dart';
import 'package:chessever/desktop/widgets/collections/collection_catalog_row.dart';
import 'package:chessever/desktop/widgets/collections/collection_preview_access_gate.dart';
import 'package:chessever/desktop/widgets/collections/collection_reading_views.dart';
import 'package:chessever/desktop/widgets/collections/collection_text.dart';
import 'package:chessever/desktop/widgets/collapsed_header_bar.dart';
import 'package:chessever/desktop/widgets/collapsing_header.dart';
import 'package:chessever/desktop/widgets/desktop_context_menu.dart';
import 'package:chessever/desktop/widgets/desktop_game_filter_dialog.dart';
import 'package:chessever/desktop/widgets/desktop_header_action_button.dart';
import 'package:chessever/desktop/widgets/desktop_search_field.dart';
import 'package:chessever/desktop/widgets/desktop_toast.dart';
import 'package:chessever/desktop/widgets/desktop_toolbar_metrics.dart';
import 'package:chessever/desktop/widgets/desktop_toolbar_pill_button.dart';
import 'package:chessever/desktop/widgets/library/library_catalog_row.dart';
import 'package:chessever/desktop/widgets/resizable_split_view.dart';
import 'package:chessever/desktop/widgets/spring_scroll_physics.dart';
import 'package:chessever/repository/library/models/saved_analysis.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:chessever/widgets/game_filter/game_filter_model.dart';

part 'phone_collections.dart';

/// An author the catalog should narrow to, asked for from outside the pane
/// (the "by ..." credit of an opened collection). The pane takes it and
/// clears it.
final collectionsAuthorRequestProvider = StateProvider<CollectionAuthor?>(
  (_) => null,
);

/// Selecting a catalog link resets any author/book filter left by a previous visit
/// and makes the corresponding part of the split workspace visible.
final collectionsCatalogRequestProvider = StateProvider<String?>((_) => null);

/// Opens Collections on [author]'s collections.
void showCollectionsByAuthor(BuildContext context, CollectionAuthor author) {
  final container = ProviderScope.containerOf(context, listen: false);
  container.read(collectionsAuthorRequestProvider.notifier).state = author;
  openDesktopPaneFromContainer(container, DesktopPane.collections);
}

/// The filters a published collection can be searched by.
const Set<DesktopGameFilterSection> _catalogFilterSections = {
  DesktopGameFilterSection.eco,
  DesktopGameFilterSection.year,
};

const Set<DesktopGameFilterSection> _collectionFilterSections = {
  DesktopGameFilterSection.eco,
  DesktopGameFilterSection.result,
  DesktopGameFilterSection.year,
};

/// [text] and [filter] as the API takes them, narrowed to [author] when one
/// is chosen and in the order [sort] asks for.
@visibleForTesting
CollectionSearchQuery collectionQueryFor({
  required String text,
  required GameFilter filter,
  CollectionAuthor? author,
  CollectionCatalogSort sort = const CollectionCatalogSort.standard(),
  DateTime? now,
}) {
  final thisYear = (now ?? DateTime.now()).year;
  final years =
      filter.minYear != GameFilter.defaultMinYear || filter.maxYear != thisYear;
  return CollectionSearchQuery(
    text: text.trim(),
    eco: (filter.eco.code ?? '').trim().toUpperCase(),
    result: filter.result.statusValue ?? '',
    minYear: years ? filter.minYear : null,
    maxYear: years ? filter.maxYear : null,
    authorId: author != null && author.hasCatalogIdentity ? author.id : '',
    author: author != null && !author.hasCatalogIdentity ? author.name : '',
    sort: sort.sort,
    order: sort.order,
  );
}

/// [text] and [filter] as one collection's games endpoint takes them, in the
/// collection's own order.
///
/// The catalog's book orders (`lastGameAdded`, `publishedAt`, the columns)
/// are not orders of a collection's games: the games endpoint refuses them
/// with a 400 before it even checks Premium, so a reader would see "Couldn't
/// load the games." for every book.
@visibleForTesting
CollectionSearchQuery collectionGamesQueryFor({
  required String text,
  required GameFilter filter,
  DateTime? now,
}) => collectionGamesSearch(
  collectionQueryFor(text: text, filter: filter, now: now),
);

/// What the reader is told when the catalog could not be read in [asked]'s
/// order. [refused] is the server answering that it does not know the order,
/// which is how a sort it has yet to learn looks.
@visibleForTesting
String collectionSortFailedMessage(
  CollectionCatalogSort asked, {
  required bool refused,
}) {
  final by = asked.column?.label ?? 'last game added';
  if (!refused) return 'Could not sort by $by. Try again.';
  return asked.isNatural
      ? 'Sorting by $by is not available yet.'
      : 'Sorting by $by in reverse is not available yet.';
}

int _collectionFilterCount(GameFilter filter) {
  final thisYear = DateTime.now().year;
  return (filter.eco.isAll ? 0 : 1) +
      (filter.result == GameResultFilter.all ? 0 : 1) +
      (filter.minYear != GameFilter.defaultMinYear || filter.maxYear != thisYear
          ? 1
          : 0);
}

/// A search box's text, a beat after the reader stops typing.
String _useDebounced(String value, Duration delay) {
  final settled = useState(value);
  useEffect(() {
    if (value == settled.value) return null;
    final timer = Timer(delay, () => settled.value = value);
    return timer.cancel;
  }, [value]);
  return settled.value;
}

/// [chosen] as the catalog knows them: the entry with the same id, or with
/// the same name when the credit carried no catalog id.
@visibleForTesting
CollectionAuthor? resolveCollectionAuthor(
  CollectionAuthor? chosen,
  List<CollectionAuthor> known,
) {
  if (chosen == null) return null;
  final name = chosen.name.trim().toLowerCase();
  return known.firstWhereOrNull((author) => author.id == chosen.id) ??
      known.firstWhereOrNull(
        (author) => author.name.trim().toLowerCase() == name,
      ) ??
      chosen;
}

enum _CollectionsViewMode { catalog, reviewQueue, myBooks }

class CollectionsPane extends HookConsumerWidget {
  const CollectionsPane({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    useCollectionCountsRefresh(context, ref);
    final phone = isCompactWebLayout(context);
    final searchController = useTextEditingController();
    final typed = useState('');
    final debounced = _useDebounced(
      typed.value,
      const Duration(milliseconds: 300),
    );
    final text = phone && typed.value.isEmpty ? '' : debounced;
    final filter = useState(GameFilter());
    final author = useState<CollectionAuthor?>(null);
    final catalogTab = useState(1);
    final authorTab = useState(1);
    // Catalog, a superadmin's review queue, or a publisher's own books.
    final viewMode = useState(_CollectionsViewMode.catalog);
    final selectedSlug = useState<String?>(null);
    final splitController = useMemoized(ResizableSplitViewController.new);
    final catalogPanels = useMemoized(ResizableSplitViewController.new);
    // The list keeps its place when the preview opens under it.
    final listKey = useMemoized(GlobalKey.new);

    // A public link or an opened collection's author credit always shows the
    // requested catalog, even if a previous search or collapsed pane hid it.
    final requestedAuthor = ref.watch(collectionsAuthorRequestProvider);
    final requestedCatalog = ref.watch(collectionsCatalogRequestProvider);
    useEffect(() {
      if (requestedAuthor == null && requestedCatalog == null) return null;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!context.mounted ||
            ref.read(collectionsAuthorRequestProvider) != requestedAuthor ||
            ref.read(collectionsCatalogRequestProvider) != requestedCatalog) {
          return;
        }
        author.value = requestedAuthor;
        catalogTab.value = switch (requestedCatalog) {
          'authors' => 2,
          'about' => 0,
          _ => 1,
        };
        authorTab.value = 1;
        viewMode.value = _CollectionsViewMode.catalog;
        selectedSlug.value = null;
        searchController.clear();
        typed.value = '';
        filter.value = GameFilter();
        if (requestedCatalog == 'authors') splitController.restore(0);
        catalogPanels.restore(0);
        catalogPanels.restore(1);
        ref.read(collectionsAuthorRequestProvider.notifier).state = null;
        ref.read(collectionsCatalogRequestProvider.notifier).state = null;
      });
      return null;
    }, [requestedAuthor, requestedCatalog]);

    // A credit only knows the author's name and id. The catalog's own entry
    // has the photo, the description and the counts.
    final knownAuthors = ref.watch(
      collectionAuthorsProvider.select((state) => state.items),
    );
    final shownAuthor = resolveCollectionAuthor(author.value, knownAuthors);

    // The order the headers ask for, and the order of the rows on screen:
    // the same once the first page in the new order is here. Until then the
    // rows stay as they were, so a press never blanks the list.
    final sort = useState(const CollectionCatalogSort.standard());
    final shownSort = useState(const CollectionCatalogSort.standard());
    // Orders the server answered it does not know. A header steps over them
    // until its column is come to afresh.
    final refusedSorts = useRef(<CollectionCatalogSort>{});

    final searchingAuthors =
        phone && shownAuthor == null && catalogTab.value == 2;
    CollectionSearchQuery queryIn(CollectionCatalogSort order) =>
        collectionQueryFor(
          text: searchingAuthors ? '' : text,
          filter: filter.value,
          author: shownAuthor,
          sort: order,
        );
    final asked = ref.watch(collectionCatalogProvider(queryIn(sort.value)));
    final awaitingSort = sort.value != shownSort.value;
    final query = queryIn(shownSort.value);
    final catalog =
        awaitingSort ? ref.watch(collectionCatalogProvider(query)) : asked;

    // The asked order arrives, or the read fails and the catalog goes back
    // to the order it had.
    useEffect(() {
      if (!awaitingSort || asked.isLoading) return null;
      final order = sort.value;
      final failure = asked.error;
      // A search that fails in the old order too is not the order's doing,
      // and the team's own order is never one to go back from.
      final sortFailed =
          failure != null && catalog.error == null && !order.isStandard;
      Future.microtask(() {
        if (!context.mounted || sort.value != order) return;
        if (!sortFailed) {
          shownSort.value = order;
          return;
        }
        final refused =
            failure is CollectionsRequestException && failure.statusCode == 400;
        if (refused) refusedSorts.value.add(order);
        sort.value = shownSort.value;
        showDesktopToast(
          context,
          collectionSortFailedMessage(order, refused: refused),
          error: true,
        );
      });
      return null;
    }, [awaitingSort, asked.isLoading, asked.error, sort.value]);

    final covers = ref.watch(collectionsCoversProvider);

    // Keep the server's chronological order even when a collection is starred.
    final items = catalog.items;
    // A new order can leave the open collection off the first page. It stays
    // open from what was last read of it until its row is paged in again.
    final lastSelected = useRef<Collection?>(null);
    final selected =
        items.firstWhereOrNull(
          (collection) => collection.slug == selectedSlug.value,
        ) ??
        (lastSelected.value?.slug == selectedSlug.value
            ? lastSelected.value
            : null);
    lastSelected.value = selected;

    void selectAuthor(CollectionAuthor? next) {
      author.value = next;
      viewMode.value = _CollectionsViewMode.catalog;
      selectedSlug.value = null;
    }

    void pressSort(CollectionSortColumn column) {
      // A refusal is remembered for one trip through a column, so the header
      // can step back from a reverse the server does not know. Coming to the
      // column afresh asks the server again: it may have learned the order.
      if (sort.value.column != column) {
        refusedSorts.value.removeWhere((order) => order.column == column);
      }
      sort.value = sort.value.after(column, refused: refusedSorts.value);
    }

    Future<void> editFilters() async {
      final next = await showDesktopGameFilterDialog(
        context: context,
        currentFilter: filter.value,
        sections: _catalogFilterSections,
      );
      if (next == null) return;
      // Clearing the filters clears the order with them, as on the phone.
      if (_collectionFilterCount(next) == 0 &&
          _collectionFilterCount(filter.value) > 0) {
        sort.value = shownSort.value = const CollectionCatalogSort.standard();
      }
      filter.value = next;
    }

    void refresh() {
      // The server may have learned an order since it refused it.
      refusedSorts.value.clear();
      ref.read(collectionCatalogProvider(query).notifier).refresh();
      ref.read(collectionAuthorsProvider.notifier).refresh();
    }

    if (phone) {
      void resetSearch() {
        searchController.clear();
        typed.value = '';
      }

      return _PhoneCollections(
        catalog: catalog,
        query: query,
        authorSearch: searchingAuthors ? text.trim() : '',
        selected: shownAuthor == null ? catalogTab : authorTab,
        author: shownAuthor,
        viewMode: viewMode,
        onAuthor: (next) {
          resetSearch();
          authorTab.value = 1;
          selectAuthor(next);
        },
        search: searchController,
        onSearch: (value) => typed.value = value,
        filterCount: _collectionFilterCount(filter.value),
        onFilters: editFilters,
        onReset: () {
          resetSearch();
          filter.value = GameFilter();
        },
        sort: sort.value,
        onSort: pressSort,
        onRefresh: refresh,
      );
    }

    final catalogList = _CatalogList(
      key: listKey,
      covers: covers,
      state: catalog,
      items: items,
      // An order never empties the catalog.
      searching:
          text.trim().isNotEmpty ||
          _collectionFilterCount(filter.value) > 0 ||
          shownAuthor != null,
      sort: sort.value,
      shownSort: shownSort.value,
      onSort: pressSort,
      selectedSlug: selectedSlug.value,
      onSelect: (collection) => selectedSlug.value = collection.slug,
      onOpen: (collection) => openCollectionTab(ref, collection),
      onLoadMore:
          () => ref.read(collectionCatalogProvider(query).notifier).loadMore(),
      onRetry:
          () => ref.read(collectionCatalogProvider(query).notifier).refresh(),
    );

    return FTheme(
      data: context.chessColors.forui,
      child: Container(
        color: context.chessColors.background,
        child: ResizableSplitView(
          axis: Axis.horizontal,
          storageKey: 'collections_pane.main',
          controller: splitController,
          children: [
            SplitChild(
              minSize: 200,
              maxSize: 420,
              initialWeight: 0.20,
              label: 'Collections',
              collapsedIcon: Icons.view_sidebar_outlined,
              child: _CollectionsRail(
                selectedAuthor: shownAuthor,
                onSelectAuthor: selectAuthor,
                viewMode: viewMode.value,
                onSelectReviewQueue: () {
                  author.value = null;
                  selectedSlug.value = null;
                  viewMode.value = _CollectionsViewMode.reviewQueue;
                },
                onSelectMyBooks: () {
                  author.value = null;
                  selectedSlug.value = null;
                  viewMode.value = _CollectionsViewMode.myBooks;
                },
                onCollapse: () => splitController.collapse(0),
              ),
            ),
            SplitChild(
              minSize: 480,
              initialWeight: 0.80,
              label: 'Content',
              dismissible: false,
              child: switch (viewMode.value) {
                _CollectionsViewMode.reviewQueue => CollectionAdminReviewView(
                  onCatalogChanged: refresh,
                ),
                _CollectionsViewMode.myBooks => _MyBooksView(
                  onCatalogChanged: refresh,
                ),
                _CollectionsViewMode.catalog => Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _CollectionsBar(
                      author: shownAuthor,
                      onBack: () => selectAuthor(null),
                      searchController: searchController,
                      onQueryChanged: (value) => typed.value = value,
                      filter: filter.value,
                      activeFilters: _collectionFilterCount(filter.value),
                      onEditFilters: () => unawaited(editFilters()),
                      onRefresh: refresh,
                      sort: sort.value,
                      onSort: (order) => sort.value = order,
                      covers: covers,
                      onCovers: (next) {
                        selectedSlug.value = null;
                        ref
                            .read(collectionsCoversProvider.notifier)
                            .choose(next);
                      },
                    ),
                    Expanded(
                      child:
                          selected == null && shownAuthor == null
                              // Nothing to preview yet: the whole page is the
                              // catalog.
                              ? catalogList
                              : ResizableSplitView(
                                axis: Axis.vertical,
                                storageKey: 'collections_pane.home_split',
                                controller: catalogPanels,
                                children: [
                                  SplitChild(
                                    // Room for the column header and two rows.
                                    minSize: 220,
                                    initialWeight: 0.45,
                                    label: 'Catalog',
                                    child: catalogList,
                                  ),
                                  SplitChild(
                                    minSize: 260,
                                    initialWeight: 0.55,
                                    label: 'Preview',
                                    child:
                                        selected != null
                                            ? _CollectionPreview(
                                              key: ValueKey(selected.slug),
                                              collection: selected,
                                            )
                                            : _AuthorAbout(
                                              author: shownAuthor!,
                                              listed: catalog.total,
                                            ),
                                  ),
                                ],
                              ),
                    ),
                  ],
                ),
              },
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Rail

class _CollectionsRail extends ConsumerWidget {
  const _CollectionsRail({
    required this.selectedAuthor,
    required this.onSelectAuthor,
    required this.viewMode,
    required this.onSelectReviewQueue,
    required this.onSelectMyBooks,
    required this.onCollapse,
  });

  final CollectionAuthor? selectedAuthor;
  final ValueChanged<CollectionAuthor?> onSelectAuthor;
  final _CollectionsViewMode viewMode;
  final VoidCallback onSelectReviewQueue;
  final VoidCallback onSelectMyBooks;
  final VoidCallback onCollapse;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final authors = ref.watch(collectionAuthorsProvider);
    // The publisher and superadmin review surfaces exist only for accounts
    // the console authorises: a reader's rail is unchanged.
    final identity = ref.watch(publisherIdentityProvider).valueOrNull;
    final canPublish = identity?.canPublish ?? false;
    final isSuperadmin = identity?.isSuperadmin ?? false;
    final pendingCount =
        isSuperadmin
            ? ref.watch(pendingReviewCountProvider).valueOrNull ?? 0
            : 0;
    final ownCount =
        canPublish ? ref.watch(ownBooksProvider).valueOrNull?.length : null;
    final all = ref.watch(
      collectionCatalogProvider(const CollectionSearchQuery()),
    );
    return Container(
      color: context.chessColors.panel,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          LibraryRailHeader(title: 'Collections', onCollapse: onCollapse),
          Expanded(
            child: DesktopScrollHost(
              child: ListView(
                physics: const DesktopScrollPhysics(),
                padding: const EdgeInsets.symmetric(vertical: 10),
                children: [
                  LibraryRailGroupHeader(label: 'Catalog', count: all.total),
                  LibraryRailRow(
                    label: 'All collections',
                    icon: Icons.auto_stories_outlined,
                    selected:
                        selectedAuthor == null &&
                        viewMode == _CollectionsViewMode.catalog,
                    onTap: () => onSelectAuthor(null),
                  ),
                  if (isSuperadmin) ...[
                    const SizedBox(height: 12),
                    LibraryRailGroupHeader(
                      label: 'Admin review',
                      count: pendingCount,
                    ),
                    LibraryRailRow(
                      label: 'Review queue',
                      icon: Icons.fact_check_outlined,
                      trailingLabel: pendingCount > 0 ? '$pendingCount' : null,
                      selected: viewMode == _CollectionsViewMode.reviewQueue,
                      onTap: onSelectReviewQueue,
                    ),
                  ],
                  if (canPublish) ...[
                    const SizedBox(height: 12),
                    LibraryRailGroupHeader(
                      label: 'My books',
                      count: ownCount ?? 0,
                    ),
                    LibraryRailRow(
                      label: 'My books',
                      icon: Icons.menu_book_outlined,
                      selected: viewMode == _CollectionsViewMode.myBooks,
                      onTap: onSelectMyBooks,
                    ),
                  ],
                  const SizedBox(height: 12),
                  LibraryRailGroupHeader(
                    label: 'Authors',
                    count: authors.total,
                  ),
                  if (authors.isLoading)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 14),
                      child: LibraryRailLoading(),
                    )
                  else if (authors.error != null)
                    _RailNote(
                      text: 'Authors could not be loaded.',
                      action: 'Try again',
                      onAction:
                          () =>
                              ref
                                  .read(collectionAuthorsProvider.notifier)
                                  .refresh(),
                    )
                  else if (authors.items.isEmpty)
                    const _RailNote(
                      text:
                          'Authors will appear here when their collections '
                          'are published.',
                    )
                  else ...[
                    for (final author in authors.items)
                      LibraryRailRow(
                        label: author.name,
                        icon: Icons.person_outline_rounded,
                        leading: _AuthorPhoto(url: author.avatarUrl, size: 16),
                        trailingLabel: '${author.bookCount}',
                        selected: selectedAuthor?.id == author.id,
                        onTap: () => onSelectAuthor(author),
                      ),
                    if (authors.isLoadingMore)
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 10),
                        child: LibraryRailLoading(),
                      )
                    else if (authors.hasMore)
                      LibraryRailRow(
                        label:
                            authors.moreError != null
                                ? 'Try loading more again'
                                : 'Show more authors',
                        icon: Icons.expand_more_rounded,
                        selected: false,
                        onTap:
                            () =>
                                ref
                                    .read(collectionAuthorsProvider.notifier)
                                    .loadMore(),
                      ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The publisher's own books (partner's `/collections` list): every book
/// this account owns on the console route, published or draft, with its
/// standing and its readers. Opening one (or double-clicking its row)
/// edits it; "New collection" starts an empty draft.
class _MyBooksView extends ConsumerWidget {
  const _MyBooksView({this.onCatalogChanged});

  final VoidCallback? onCatalogChanged;

  Future<void> _openEditor(
    BuildContext context,
    WidgetRef ref,
    String bookId,
  ) async {
    final changed = await showCollectionBookEditor(context, bookId: bookId);
    if (changed) {
      ref.invalidate(ownBooksProvider);
      ref.invalidate(pendingReviewCountProvider);
      onCatalogChanged?.call();
    }
  }

  Future<void> _newCollection(BuildContext context, WidgetRef ref) async {
    final bookId = await showCreateCollectionDialog(context);
    if (bookId == null || !context.mounted) return;
    ref.invalidate(ownBooksProvider);
    await _openEditor(context, ref, bookId);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final books = ref.watch(ownBooksProvider);
    return Container(
      color: context.chessColors.background,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: PageGrid.sides(context, top: 14, bottom: 10, phone: 20),
            child: Row(
              children: [
                if (!isCompactWebLayout(context))
                  Text(
                    'My books',
                    style: TextStyle(
                      color: context.chessColors.foreground,
                      fontSize: 17,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                const Spacer(),
                DesktopToolbarPillButton(
                  label: 'Refresh',
                  icon: Icons.refresh_rounded,
                  onPress: () => ref.invalidate(ownBooksProvider),
                ),
                const SizedBox(width: 8),
                DesktopToolbarPillButton(
                  label: 'New collection',
                  icon: Icons.add_rounded,
                  tone: DesktopToolbarPillTone.primary,
                  onPress: () => _newCollection(context, ref),
                ),
              ],
            ),
          ),
          Expanded(
            child: books.when(
              loading:
                  () => const Center(
                    child: Padding(
                      padding: EdgeInsets.symmetric(vertical: 24),
                      child: LibraryRailLoading(),
                    ),
                  ),
              error:
                  (error, _) => Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          error is CollectionPublisherException
                              ? error.message
                              : 'Your collections could not be loaded.',
                          style: TextStyle(
                            color: context.chessColors.secondary,
                            fontSize: 13,
                          ),
                        ),
                        const SizedBox(height: 12),
                        DesktopToolbarPillButton(
                          label: 'Try again',
                          icon: Icons.refresh_rounded,
                          onPress: () => ref.invalidate(ownBooksProvider),
                        ),
                      ],
                    ),
                  ),
              data:
                  (items) =>
                      items.isEmpty
                          ? Center(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const LibraryEmptyState(
                                  icon: Icons.menu_book_outlined,
                                  title: 'No collections yet',
                                  message:
                                      'Create one, add its games, and submit it for ChessEver approval.',
                                ),
                                const SizedBox(height: 12),
                                DesktopToolbarPillButton(
                                  label: 'New collection',
                                  icon: Icons.add_rounded,
                                  tone: DesktopToolbarPillTone.primary,
                                  onPress: () => _newCollection(context, ref),
                                ),
                              ],
                            ),
                          )
                          : DesktopScrollHost(
                            child: ListView.builder(
                              physics: const DesktopScrollPhysics(),
                              padding: PageGrid.sides(
                                context,
                                top: 4,
                                bottom: 16,
                                phone: 20,
                              ),
                              itemCount: items.length,
                              itemBuilder: (context, index) {
                                final book = items[index];
                                return _OwnBookRow(
                                  book: book,
                                  onOpen:
                                      () => _openEditor(context, ref, book.id),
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

class _OwnBookRow extends StatelessWidget {
  const _OwnBookRow({required this.book, required this.onOpen});

  final OwnBook book;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final collection = book.collection;
    final coverUrl = collection.coverUrl?.trim() ?? '';
    return GestureDetector(
      onDoubleTap: onOpen,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 7),
        child: Row(
          children: [
            if (coverUrl.isNotEmpty)
              CachedNetworkImage(
                imageUrl: coverUrl,
                width: 44,
                height: 66,
                fit: BoxFit.cover,
                memCacheWidth: 88,
                imageRenderMethodForWeb: ImageRenderMethodForWeb.HttpGet,
                fadeInDuration: const Duration(milliseconds: 120),
                placeholder: (_, _) => const SizedBox(width: 44, height: 66),
                errorWidget: (_, _, _) => const SizedBox(width: 44, height: 66),
              )
            else
              const SizedBox(width: 44, height: 66),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    collection.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: context.chessColors.foreground,
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    [
                      if (collection.author?.trim().isNotEmpty ?? false)
                        collection.author!.trim(),
                      book.stageLine,
                    ].join(' · '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: context.chessColors.secondary,
                      fontSize: 12,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${collection.gameCount} games · ${collection.viewCount} reads · ${collection.starCount} stars',
                    style: TextStyle(
                      color: context.chessColors.metadata,
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            DesktopToolbarPillButton(
              label: 'Edit',
              icon: Icons.edit_outlined,
              onPress: onOpen,
            ),
          ],
        ),
      ),
    );
  }
}

class _RailNote extends StatelessWidget {
  const _RailNote({required this.text, this.action, this.onAction});

  final String text;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 2, 18, 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            text,
            style: TextStyle(
              color: context.chessColors.secondary,
              fontSize: 12,
              height: 1.4,
            ),
          ),
          if (action != null && onAction != null) ...[
            const SizedBox(height: 8),
            DesktopToolbarPillButton(
              label: action!,
              icon: Icons.refresh_rounded,
              onPress: onAction,
            ),
          ],
        ],
      ),
    );
  }
}

/// An author's photo as a small circle, or the person glyph without one.
class _AuthorPhoto extends StatelessWidget {
  const _AuthorPhoto({required this.url, required this.size});

  final String? url;
  final double size;

  @override
  Widget build(BuildContext context) {
    final glyph = Icon(
      Icons.person_outline_rounded,
      size: size * 0.9,
      color: context.chessColors.metadata,
    );
    final address = url?.trim() ?? '';
    if (address.isEmpty) return SizedBox.square(dimension: size, child: glyph);
    return ClipOval(
      child: CachedNetworkImage(
        imageUrl: address,
        width: size,
        height: size,
        fit: BoxFit.cover,
        memCacheWidth: collectionThumbDecodeWidth(context, size),
        imageRenderMethodForWeb: ImageRenderMethodForWeb.HttpGet,
        fadeInDuration: const Duration(milliseconds: 120),
        placeholder: (_, _) => SizedBox.square(dimension: size, child: glyph),
        errorWidget:
            (_, _, _) => SizedBox.square(dimension: size, child: glyph),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Bar

class _CollectionsBar extends StatelessWidget {
  const _CollectionsBar({
    required this.author,
    required this.onBack,
    required this.searchController,
    required this.onQueryChanged,
    required this.filter,
    required this.activeFilters,
    required this.onEditFilters,
    required this.onRefresh,
    required this.sort,
    required this.onSort,
    required this.covers,
    required this.onCovers,
  });

  final CollectionAuthor? author;
  final VoidCallback onBack;
  final TextEditingController searchController;
  final ValueChanged<String> onQueryChanged;
  final GameFilter filter;
  final int activeFilters;
  final VoidCallback onEditFilters;
  final VoidCallback onRefresh;
  final CollectionCatalogSort sort;
  final ValueChanged<CollectionCatalogSort> onSort;
  final bool covers;
  final ValueChanged<bool> onCovers;

  @override
  Widget build(BuildContext context) {
    final insideAuthor = author != null;
    return LibraryHomeBar(
      child: LayoutBuilder(
        builder:
            (context, constraints) => Row(
              children: [
                Icon(
                  Icons.auto_stories_outlined,
                  size: 17,
                  color: context.chessColors.accent,
                ),
                const SizedBox(width: 9),
                if (insideAuthor) ...[
                  DesktopHeaderIconButton(
                    icon: Icons.arrow_back_rounded,
                    tooltip: 'Back to all collections',
                    onPress: onBack,
                  ),
                  const SizedBox(width: 4),
                ],
                if (constraints.maxWidth >= 650 || insideAuthor)
                  ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth:
                          insideAuthor
                              ? (constraints.maxWidth < 650 ? 100 : 220)
                              : 110,
                    ),
                    child: Text(
                      insideAuthor ? author!.name : 'Collections',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: context.chessColors.foreground,
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                const SizedBox(width: 10),
                Expanded(
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: DesktopSearchField(
                      controller: searchController,
                      hintText: 'Search collections',
                      onChanged: onQueryChanged,
                      onClear: () {
                        searchController.clear();
                        onQueryChanged('');
                      },
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Builder(
                  builder:
                      (buttonContext) => DesktopToolbarPillButton(
                        label: 'Sort',
                        icon: Icons.sort_rounded,
                        onPress: () async {
                          final box =
                              buttonContext.findRenderObject()! as RenderBox;
                          final options = [
                            const (
                              CollectionCatalogSort.standard(),
                              'Last game added: newest first',
                            ),
                            (
                              CollectionCatalogSort.by(
                                CollectionSortColumn.lastGameAdded,
                                ascending: true,
                              ),
                              'Last game added: oldest first',
                            ),
                            (
                              CollectionCatalogSort.by(
                                CollectionSortColumn.publishedAt,
                                ascending: false,
                              ),
                              'Published: newest first',
                            ),
                            (
                              CollectionCatalogSort.by(
                                CollectionSortColumn.publishedAt,
                                ascending: true,
                              ),
                              'Published: oldest first',
                            ),
                            // The list sorts these from its headings.
                            if (covers) ...[
                              (
                                CollectionCatalogSort.by(
                                  CollectionSortColumn.name,
                                  ascending: true,
                                ),
                                'Title: A to Z',
                              ),
                              (
                                CollectionCatalogSort.by(
                                  CollectionSortColumn.author,
                                  ascending: true,
                                ),
                                'Author: A to Z',
                              ),
                              (
                                CollectionCatalogSort.by(
                                  CollectionSortColumn.games,
                                  ascending: false,
                                ),
                                'Most games',
                              ),
                              (
                                CollectionCatalogSort.by(
                                  CollectionSortColumn.views,
                                  ascending: false,
                                ),
                                'Most viewed',
                              ),
                              (
                                CollectionCatalogSort.by(
                                  CollectionSortColumn.stars,
                                  ascending: false,
                                ),
                                'Most stars',
                              ),
                            ],
                          ];
                          final selected = await showDesktopContextMenu<
                            CollectionCatalogSort
                          >(
                            context: buttonContext,
                            position: box.localToGlobal(
                              Offset(0, box.size.height),
                            ),
                            width: 285,
                            entries: [
                              for (final (option, label) in options)
                                DesktopContextMenuItem(
                                  value: option,
                                  label: label,
                                  icon:
                                      sort.sort == option.sort &&
                                              sort.ascending == option.ascending
                                          ? Icons.check_rounded
                                          : Icons.sort_rounded,
                                ),
                            ],
                          );
                          if (selected != null && buttonContext.mounted) {
                            onSort(selected);
                          }
                        },
                      ),
                ),
                const SizedBox(width: 4),
                DesktopGameFilterButton(
                  filter: filter,
                  activeCountOverride: activeFilters,
                  onPress: onEditFilters,
                ),
                const SizedBox(width: 4),
                DesktopHeaderIconButton(
                  icon:
                      covers
                          ? Icons.view_list_rounded
                          : Icons.grid_view_rounded,
                  tooltip: covers ? 'Show as a list' : 'Show covers',
                  onPress: () => onCovers(!covers),
                ),
                const SizedBox(width: 4),
                DesktopHeaderIconButton(
                  icon: Icons.refresh_rounded,
                  tooltip: 'Refresh collections',
                  onPress: onRefresh,
                ),
              ],
            ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Catalog list

enum _CollectionRowAction { open, star, share, copyLink, copyImage, saveImage }

class _CatalogList extends HookConsumerWidget {
  const _CatalogList({
    super.key,
    required this.covers,
    required this.state,
    required this.items,
    required this.searching,
    required this.sort,
    required this.shownSort,
    required this.onSort,
    required this.selectedSlug,
    required this.onSelect,
    required this.onOpen,
    required this.onLoadMore,
    required this.onRetry,
  });

  /// The wall of covers instead of the rows.
  final bool covers;
  final CollectionCatalogState<Collection> state;
  final List<Collection> items;
  final bool searching;

  /// The order the headers show: what was last asked for.
  final CollectionCatalogSort sort;

  /// The order [items] are in.
  final CollectionCatalogSort shownSort;
  final ValueChanged<CollectionSortColumn> onSort;
  final String? selectedSlug;
  final ValueChanged<Collection> onSelect;
  final ValueChanged<Collection> onOpen;
  final VoidCallback onLoadMore;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // No remembered offset: a new order's list starts from its top.
    final scrollController = useDesktopScrollController(
      keepScrollOffset: false,
    );

    // The next page is asked for as the list nears its end, and also when a
    // short first page does not fill the pane at all.
    // The listener outlives a rebuild, so it calls whichever callback the
    // latest build was given: a new search has its own next page.
    final loadMore = useRef(onLoadMore);
    loadMore.value = onLoadMore;
    useEffect(() {
      void maybeLoadMore() {
        if (!scrollController.hasClients) return;
        if (scrollController.position.extentAfter < 600) loadMore.value();
      }

      scrollController.addListener(maybeLoadMore);
      WidgetsBinding.instance.addPostFrameCallback((_) => maybeLoadMore());
      return () => scrollController.removeListener(maybeLoadMore);
    }, [scrollController, items.length, state.hasMore, covers]);

    // The preview takes the lower part of the page as it opens: the picked
    // row stays in sight above it.
    useEffect(() {
      final index = items.indexWhere((item) => item.slug == selectedSlug);
      if (index < 0) return null;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!context.mounted || !scrollController.hasClients) return;
        final position = scrollController.position;
        final top = index * CollectionCatalogRow.height;
        final end = top + CollectionCatalogRow.height;
        if (top < position.pixels) {
          scrollController.jumpTo(top);
        } else if (end > position.pixels + position.viewportDimension) {
          scrollController.jumpTo(end - position.viewportDimension);
        }
      });
      return null;
    }, [selectedSlug]);

    Future<void> showMenu(Collection collection, Offset position) async {
      final starred = ref.read(collectionStarredProvider(collection.slug));
      final action = await showDesktopContextMenu<_CollectionRowAction>(
        context: context,
        position: position,
        entries: [
          const DesktopContextMenuItem(
            value: _CollectionRowAction.open,
            icon: Icons.open_in_new_rounded,
            label: 'Open',
          ),
          DesktopContextMenuItem(
            value: _CollectionRowAction.star,
            icon: starred ? Icons.star_outline_rounded : Icons.star_rounded,
            label: starred ? 'Unstar' : 'Star',
          ),
          const DesktopContextMenuDivider(),
          ...collectionShareMenuEntries(
            share: _CollectionRowAction.share,
            copyLink: _CollectionRowAction.copyLink,
            copyImage: _CollectionRowAction.copyImage,
            saveImage: _CollectionRowAction.saveImage,
          ),
        ],
      );
      if (!context.mounted) return;
      switch (action) {
        case _CollectionRowAction.open:
          onOpen(collection);
        case _CollectionRowAction.star:
          unawaited(pressCollectionStar(context, collection));
        case _CollectionRowAction.share:
        case _CollectionRowAction.copyLink:
        case _CollectionRowAction.copyImage:
        case _CollectionRowAction.saveImage:
          unawaited(
            runCollectionShareAction(context, collection, switch (action) {
              _CollectionRowAction.copyLink => CollectionShareAction.copyLink,
              _CollectionRowAction.copyImage => CollectionShareAction.copyImage,
              _CollectionRowAction.saveImage => CollectionShareAction.saveImage,
              _ => CollectionShareAction.share,
            }),
          );
        case null:
          break;
      }
    }

    final Widget body;
    if (state.isLoading) {
      body = const CollectionLoading();
    } else if (state.error != null) {
      final error = state.error;
      final badSearch =
          error is CollectionsRequestException && error.statusCode == 400;
      body =
          badSearch
              ? const LibraryEmptyState(
                icon: Icons.search_off_rounded,
                title: 'Check your search',
                message:
                    'Use an ECO code such as B20 or a tag like '
                    '[White "Carlsen"].',
              )
              : CollectionLoadError(
                title: "Couldn't load collections.",
                error: error,
                onRetry: onRetry,
              );
    } else if (items.isEmpty) {
      body =
          searching
              ? const LibraryEmptyState(
                icon: Icons.search_off_rounded,
                title: 'No matches',
                message: 'Try another search or clear filters.',
              )
              : const LibraryEmptyState(
                icon: Icons.auto_stories_outlined,
                title: 'No collections yet',
                message: 'Published collections will be listed here.',
              );
    } else {
      final hasFooter =
          state.isLoadingMore || state.moreError != null || state.hasMore;
      Widget cover(BuildContext context, int index) {
        if (index >= items.length) {
          return _CatalogFooter(
            failed: state.moreError != null,
            onRetry: onLoadMore,
          );
        }
        final collection = items[index];
        return CollectionCoverCard(
          key: ValueKey('collection-cover-${collection.id}'),
          collection: collection,
          onOpen: () => onOpen(collection),
          onContextMenu:
              (position) => unawaited(showMenu(collection, position)),
        );
      }

      body =
          covers
              ? GridView.builder(
                key: ValueKey(('covers', shownSort)),
                controller: scrollController,
                physics: const DesktopScrollPhysics(),
                padding: const EdgeInsets.symmetric(vertical: 20),
                gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
                  maxCrossAxisExtent: 212,
                  mainAxisExtent: CollectionCoverCard.heightFor(context),
                  mainAxisSpacing: 24,
                  crossAxisSpacing: 20,
                ),
                itemCount: items.length + (hasFooter ? 1 : 0),
                itemBuilder: cover,
              )
              : ListView.builder(
                // A list of its own for each order, so none inherits a scroll.
                key: ValueKey(shownSort),
                controller: scrollController,
                physics: const DesktopScrollPhysics(),
                padding: EdgeInsets.zero,
                itemExtent: CollectionCatalogRow.height,
                itemCount: items.length + (hasFooter ? 1 : 0),
                itemBuilder: (context, index) {
                  if (index >= items.length) {
                    return _CatalogFooter(
                      failed: state.moreError != null,
                      onRetry: onLoadMore,
                    );
                  }
                  final collection = items[index];
                  return CollectionCatalogRow(
                    key: ValueKey('collection-${collection.id}'),
                    collection: collection,
                    selected: collection.slug == selectedSlug,
                    onSelect: () => onSelect(collection),
                    onOpen: () => onOpen(collection),
                    onContextMenu:
                        (position) => unawaited(showMenu(collection, position)),
                  );
                },
              );
    }

    return Container(
      color: context.chessColors.background,
      // The table starts and ends on the page grid, under its toolbar.
      child: LayoutBuilder(
        builder:
            (context, bounds) => Padding(
              padding: EdgeInsets.symmetric(
                horizontal: bounds.maxWidth < 620 ? 0 : PageGrid.gutter,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (!covers)
                    CollectionCatalogHeader(sort: sort, onSort: onSort),
                  Expanded(child: body),
                ],
              ),
            ),
      ),
    );
  }
}

/// The last line of the catalog while more of it is on the way, or after a
/// page failed (the rows above stay).
class _CatalogFooter extends StatelessWidget {
  const _CatalogFooter({required this.failed, required this.onRetry});

  final bool failed;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    if (!failed) return const CollectionLoading();
    return Center(
      child: DesktopToolbarPillButton(
        label: "Couldn't load more. Try again",
        icon: Icons.refresh_rounded,
        onPress: onRetry,
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Preview of the selected collection

class _CollectionPreview extends ConsumerWidget {
  const _CollectionPreview({super.key, required this.collection});

  /// The catalog row, shown until the collection itself is read.
  final Collection collection;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final slug = collection.slug;
    final detailAsync = ref.watch(collectionDetailProvider(slug));
    final detail = detailAsync.valueOrNull ?? collection;
    return _CollectionGames(
      collection: detail,
      // The lock is the server's to call: wait for its verdict on a Premium
      // collection instead of asking for games it would refuse.
      // Only the first read waits: a re-read (confirming a purchase) keeps
      // what is on screen, and with it the button that started it.
      awaitingVerdict:
          detailAsync.isLoading &&
          !detailAsync.hasValue &&
          collection.mode != CollectionMode.free,
      splitStorageKey: 'collections_pane.preview.wide',
      emptyMessage: 'Open the collection to read about it.',
    );
  }
}

/// A collection's games in the Library's table beside its board preview, or
/// what stands in for them: the locked contents, a spinner, an error with a
/// retry, an empty state.
class _CollectionGames extends ConsumerWidget {
  const _CollectionGames({
    required this.collection,
    required this.splitStorageKey,
    required this.emptyMessage,
    this.awaitingVerdict = false,
    this.query = const CollectionSearchQuery(),
    this.player,
    this.section,
  });

  final Collection collection;
  final String splitStorageKey;
  final String emptyMessage;
  final bool awaitingVerdict;

  /// A search inside the collection, matched by the server.
  final CollectionSearchQuery query;

  /// Only this player's games.
  final CollectionPlayer? player;

  /// Only this chapter's or round's games. A part stands for its chapters.
  final CollectionSection? section;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final slug = collection.slug;
    if (awaitingVerdict) return const CollectionLoading();
    if (_collectionPageLocked(context, ref, collection)) {
      return CollectionLockedContents(collection: collection);
    }
    final searching = query.isActive;
    final CollectionGamesFilter filter = (
      slug: slug,
      query: query,
      player: null,
    );
    final gamesAsync =
        searching
            ? ref.watch(collectionFilteredGamesProvider(filter))
            : ref.watch(collectionGamesProvider(slug));
    void retry() {
      ref.invalidate(collectionDetailProvider(slug));
      if (searching) {
        ref.invalidate(collectionFilteredGamesProvider(filter));
      } else {
        ref.invalidate(collectionGamesProvider(slug));
      }
    }

    return gamesAsync.when(
      loading: () => const CollectionLoading(),
      error: (error, _) {
        // The server kept the games from this account: the same preview a
        // collection known to be locked shows, never an error.
        if (isCollectionAccessGate(error)) {
          return CollectionLockedContents(collection: collection);
        }
        return CollectionLoadError(
          title: "Couldn't load the games.",
          error: error,
          onRetry: retry,
        );
      },
      data: (games) {
        final sectionId = section?.id;
        final inScope = _scopeGames(games, player: player, section: section);
        // A book opens on its latest game; a sort the reader asked the
        // server for, and an event's round order, stay as they arrive.
        final scoped =
            collection.kind == CollectionKind.book && query.sort == 'default'
                ? collectionGamesNewestFirst(inScope)
                : inScope;
        if (scoped.isEmpty) {
          return LibraryEmptyState(
            icon:
                searching || player != null || sectionId != null
                    ? Icons.search_off_rounded
                    : Icons.auto_stories_outlined,
            title:
                searching || player != null
                    ? 'No games match this search.'
                    : sectionId != null
                    ? 'No games in this chapter or round.'
                    : 'No games in this collection yet.',
            message:
                searching || player != null || sectionId != null
                    ? 'Try another search or clear filters.'
                    : emptyMessage,
          );
        }
        final rows = [for (final game in scoped) game.row];
        if (isCompactWebLayout(context)) {
          final layout = ref.watch(gamesListViewModeProvider).phoneLayout;
          return CustomScrollView(
            key: PageStorageKey((slug, query, player?.key, sectionId)),
            slivers: [
              PhoneGameSliver(
                itemCount: rows.length,
                itemBuilder:
                    (context, index) => DesktopGameCard(
                      key: ValueKey('collection-game-${rows[index].id}'),
                      data: GameCardData.fromSavedAnalysis(rows[index]),
                      layout: layout,
                      onTap:
                          () => openCollectionGame(
                            ref,
                            collectionTitle: collection.title,
                            games: scoped,
                            row: rows[index],
                            displayed: rows,
                            collection: collection,
                          ),
                    ),
              ),
              const SliverToBoxAdapter(child: SizedBox(height: 80)),
            ],
          );
        }
        return LibraryReadOnlyGamesPreview(
          scopeId: [
            slug,
            query.hashCode,
            player?.key ?? '',
            sectionId ?? '',
          ].join('|'),
          rows: rows,
          splitStorageKey: splitStorageKey,
          onOpen:
              (SavedAnalysis row, displayed, initialFen) => openCollectionGame(
                ref,
                collectionTitle: collection.title,
                games: scoped,
                row: row,
                displayed: displayed,
                initialFen: initialFen,
                // The detail is the one gate (CONTRACT §12): its effective
                // verdicts and each game's effective level decide what may
                // leave the board, closed locally while restricted.
                collection: collection,
              ),
        );
      },
    );
  }
}

/// [games] narrowed to one player and to one section. A part holds no games
/// of its own, so it stands for every chapter under it.
@visibleForTesting
List<CollectionGame> scopeCollectionGames(
  List<CollectionGame> games, {
  CollectionPlayer? player,
  CollectionSection? section,
}) => _scopeGames(games, player: player, section: section);

List<CollectionGame> _scopeGames(
  List<CollectionGame> games, {
  CollectionPlayer? player,
  CollectionSection? section,
}) {
  if (player == null && section == null) return games;
  final keys =
      player == null ? const <String>{} : {player.key, ...player.aliasKeys};
  final sectionIds =
      section == null
          ? const <String>{}
          : {
            section.id,
            for (final below in _flatSections(section.children)) below.id,
          };
  return [
    for (final game in games)
      if ((player == null || keys.any(game.card.involves)) &&
          (section == null || sectionIds.contains(game.sectionId)))
        game,
  ];
}

/// An author's photo and description, shown while their collections are
/// listed and none is selected.
class _AuthorAbout extends StatelessWidget {
  const _AuthorAbout({required this.author, required this.listed});

  final CollectionAuthor author;

  /// How many of their collections the catalog lists right now: the count
  /// for an author the catalog has no entry for.
  final int listed;

  @override
  Widget build(BuildContext context) {
    final paragraphs = collectionParagraphs(author.about);
    final hasPhoto = author.avatarUrl?.trim().isNotEmpty ?? false;
    final count = author.bookCount > 0 ? author.bookCount : listed;
    return DesktopScrollHost(
      child: ListView(
        physics: const DesktopScrollPhysics(),
        padding: PageGrid.sides(context, top: 18, bottom: 24, phone: 20),
        children: [
          Align(
            alignment: Alignment.topLeft,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 640),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      if (hasPhoto) ...[
                        _AuthorPhoto(url: author.avatarUrl, size: 56),
                        const SizedBox(width: 14),
                      ],
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              author.name,
                              style: TextStyle(
                                color: context.chessColors.foreground,
                                fontSize: 16,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              [
                                if (count == 1)
                                  '1 collection'
                                else if (count > 1)
                                  '$count collections',
                                if (author.gameCount > 0)
                                  collectionGamesLabel(author.gameCount),
                              ].join(' · '),
                              style: TextStyle(
                                color: context.chessColors.metadata,
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  if (paragraphs.isEmpty)
                    Text(
                      'No author description available yet.',
                      style: TextStyle(
                        color: context.chessColors.secondary,
                        fontSize: 13,
                      ),
                    )
                  else
                    for (var i = 0; i < paragraphs.length; i++) ...[
                      if (i > 0) const SizedBox(height: 10),
                      SelectableText(
                        paragraphs[i],
                        style: TextStyle(
                          color: context.chessColors.secondary,
                          fontSize: 13,
                          height: 1.55,
                        ),
                      ),
                    ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// An opened collection

// Only the client-side membership guess can be waived. The server decides
// which games it can return, and a paid purchase still needs its verdict.
bool _collectionPageLocked(
  BuildContext context,
  WidgetRef ref,
  Collection collection,
) {
  final link = DirectScreenScope.watch(context, ref)?.link;
  if (link?.pathSegments.lastOrNull == collection.slug &&
      collection.mode.premiumReads &&
      collection.contentLocked == null) {
    return false;
  }
  return watchCollectionLocked(ref, collection);
}

/// One collection in its own tab: the Library's database workspace header and
/// toolbar over About, Games and Players.
class CollectionWorkspacePane extends HookConsumerWidget {
  const CollectionWorkspacePane({super.key, required this.tabId});

  final String tabId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final args = ref.watch(
      collectionWorkspaceArgsByTabIdProvider.select((byTab) => byTab[tabId]),
    );
    if (args == null) {
      const empty = LibraryEmptyState(
        icon: Icons.auto_stories_outlined,
        title: 'This collection is no longer open',
        message: 'Open it again from Collections.',
      );
      if (isCompactWebLayout(context)) {
        return PhoneDiscoveryPage(
          title: 'Collection',
          pageBuilder: (_, _) => empty,
        );
      }
      return empty;
    }
    return FTheme(
      data: context.chessColors.forui,
      child: Container(
        color: context.chessColors.background,
        child: _CollectionWorkspace(
          key: ValueKey(args.slug),
          args: args,
          tabId: tabId,
        ),
      ),
    );
  }
}

class _CollectionWorkspace extends HookConsumerWidget {
  const _CollectionWorkspace({
    super.key,
    required this.args,
    required this.tabId,
  });
  final String tabId;

  final CollectionWorkspaceArgs args;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final slug = args.slug;
    final detailAsync = ref.watch(collectionDetailProvider(slug));
    final detail = detailAsync.valueOrNull;
    final searchController = useTextEditingController();
    final searchFocus = useFocusNode(debugLabel: 'collection-search');
    final typed = useState('');
    final phone = isCompactWebLayout(context);
    final debounced = _useDebounced(
      typed.value,
      const Duration(milliseconds: 200),
    );
    final text = phone && typed.value.isEmpty ? '' : debounced;
    final filter = useState(GameFilter());
    final tab = ref.watch(collectionWorkspaceSectionProvider(tabId));
    void selectTab(CollectionWorkspaceSection section) =>
        ref.read(collectionWorkspaceSectionProvider(tabId).notifier).state =
            section;
    final player = useState<CollectionPlayer?>(null);
    final sectionId = useState<String?>(null);

    // Opening a book counts as a read, once per time it is opened.
    final counted = useRef(false);
    useEffect(() {
      if (detail == null || counted.value) return null;
      counted.value = true;
      unawaited(
        trackCollectionRead(
          ProviderScope.containerOf(context, listen: false),
          detail,
        ),
      );
      return null;
    }, [detail?.slug]);

    if (detail == null) {
      if (phone) {
        return PhoneDiscoveryPage(
          title: args.title,
          pageBuilder:
              (_, _) =>
                  detailAsync.hasError
                      ? CollectionLoadError(
                        title: "Couldn't load this collection.",
                        error: detailAsync.error,
                        onRetry:
                            () =>
                                ref.invalidate(collectionDetailProvider(slug)),
                      )
                      : const CollectionLoading(),
        );
      }
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          LibraryWorkspaceHeader(
            icon: Icons.auto_stories_outlined,
            title: args.title,
            subtitle: '',
            badge: 'Collection',
          ),
          const FDivider(),
          Expanded(
            child:
                detailAsync.hasError
                    ? CollectionLoadError(
                      title: "Couldn't load this collection.",
                      error: detailAsync.error,
                      onRetry:
                          () => ref.invalidate(collectionDetailProvider(slug)),
                    )
                    : const CollectionLoading(),
          ),
        ],
      );
    }

    final locked = _collectionPageLocked(context, ref, detail);
    // A locked collection opens on what it can show; an open one on its games.
    final shownTab =
        tab ??
        (locked
            ? CollectionWorkspaceSection.about
            : CollectionWorkspaceSection.games);
    final playersAsync =
        locked ? null : ref.watch(collectionPlayersProvider(slug));
    final players = playersAsync?.valueOrNull;
    final query = collectionGamesQueryFor(text: text, filter: filter.value);
    final sections = _flatSections(detail.sections);
    final section = sections.firstWhereOrNull((s) => s.id == sectionId.value);

    Future<void> editFilters() async {
      final next = await showDesktopGameFilterDialog(
        context: context,
        currentFilter: filter.value,
        sections: _collectionFilterSections,
      );
      if (next != null) filter.value = next;
    }

    Future<void> pickSection(Offset position) async {
      final picked = await showDesktopContextMenu<String>(
        context: context,
        position: position,
        width: 320,
        entries: [
          const DesktopContextMenuItem(
            value: '',
            icon: Icons.all_inbox_rounded,
            label: 'All games',
          ),
          for (final s in sections)
            DesktopContextMenuItem(
              value: s.id,
              icon:
                  s.kind == CollectionSectionKind.part
                      ? Icons.folder_open_rounded
                      : Icons.subdirectory_arrow_right_rounded,
              label: _sectionLabel(s),
            ),
        ],
      );
      if (picked == null) return;
      sectionId.value = picked.isEmpty ? null : picked;
    }

    void showAuthor() {
      final name = detail.author?.trim() ?? '';
      if (name.isEmpty) return;
      showCollectionsByAuthor(
        context,
        CollectionAuthor(id: detail.authorId ?? name, name: name),
      );
    }

    Widget pill(
      CollectionWorkspaceSection value,
      String label,
      IconData icon,
    ) => DesktopToolbarPillButton(
      label: label,
      icon: icon,
      height: desktopToolbarControlHeight,
      tone:
          shownTab == value
              ? DesktopToolbarPillTone.primary
              : DesktopToolbarPillTone.neutral,
      onPress: () => selectTab(value),
    );

    Widget content(CollectionWorkspaceSection sectionTab) =>
        switch (sectionTab) {
          CollectionWorkspaceSection.about => CollectionAboutView(
            collection: detail,
            locked: locked,
            playerCount: players?.length,
            onShowAuthor: showAuthor,
          ),
          CollectionWorkspaceSection.games => _CollectionGames(
            collection: detail,
            splitStorageKey: 'collections_pane.workspace.wide',
            emptyMessage: 'Its games will appear here once it has some.',
            query: query,
            player: player.value,
            section: section,
          ),
          CollectionWorkspaceSection.players => _CollectionPlayers(
            collection: detail,
            locked: locked,
            players: playersAsync,
            filterText: text,
            onShowGames: (picked) {
              if (phone) {
                searchController.clear();
                typed.value = '';
                sectionId.value = null;
              }
              player.value = picked;
              selectTab(CollectionWorkspaceSection.games);
            },
            onRetry: () => ref.invalidate(collectionPlayersProvider(slug)),
          ),
        };

    if (phone) {
      final searchingGames = shownTab == CollectionWorkspaceSection.games;
      final activeFilters = _collectionFilterCount(filter.value);
      final starred = ref.watch(collectionStarredProvider(detail.slug));
      return PhoneDiscoveryPage(
        key: ValueKey((slug, shownTab == CollectionWorkspaceSection.players)),
        title: detail.title,
        tabs: const ['About', 'Games', 'Players'],
        selected: shownTab.index,
        onSelected:
            (index) => selectTab(CollectionWorkspaceSection.values[index]),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (searchingGames && !locked) const PhoneGameViewButton(),
            PhoneEventButton(
              label: 'More options',
              icon: const Icon(FIcons.ellipsisVertical),
              onPress:
                  () => showPhoneEventSheet(context, [
                    if (searchingGames && !locked)
                      PhoneEventAction(
                        label:
                            activeFilters > 0
                                ? 'Filters ($activeFilters)'
                                : 'Filters',
                        icon: Icons.tune_rounded,
                        onPress: editFilters,
                      ),
                    ..._phoneCollectionActions(context, detail, starred),
                  ]),
            ),
          ],
        ),
        searchController: searchController,
        onSearch: (value) => typed.value = value,
        canSearch: !locked && shownTab != CollectionWorkspaceSection.about,
        searchHint: searchingGames ? 'Search collection' : 'Search players',
        searchTrailing:
            searchingGames
                ? _filterButton(context, activeFilters, editFilters)
                : null,
        pageBuilder: (_, index) {
          final page = CollectionWorkspaceSection.values[index];
          final body = content(page);
          if (page != CollectionWorkspaceSection.games || locked) return body;
          return Column(
            children: [
              if (sections.isNotEmpty ||
                  player.value != null ||
                  activeFilters > 0)
                _PhoneCollectionScope(
                  sections: sections,
                  selected: section,
                  onSection: (selected) => sectionId.value = selected?.id,
                  player: player.value,
                  onClearPlayer: () => player.value = null,
                  filterCount: activeFilters,
                  onReset: () => filter.value = GameFilter(),
                ),
              Expanded(child: body),
            ],
          );
        },
      );
    }

    final views = collectionViewCount(ref, detail);
    final kindIcon =
        detail.kind == CollectionKind.event
            ? Icons.emoji_events_outlined
            : Icons.auto_stories_outlined;

    // The tabs, built afresh for the folded bar as well as the header.
    Widget tabs() => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        pill(
          CollectionWorkspaceSection.about,
          'About',
          Icons.info_outline_rounded,
        ),
        const SizedBox(width: 4),
        pill(
          CollectionWorkspaceSection.games,
          'Games',
          Icons.table_rows_outlined,
        ),
        const SizedBox(width: 4),
        pill(
          CollectionWorkspaceSection.players,
          'Players',
          Icons.groups_outlined,
        ),
      ],
    );

    Widget filterButton() => DesktopGameFilterButton(
      filter: filter.value,
      activeCountOverride: _collectionFilterCount(filter.value),
      onPress: () => unawaited(editFilters()),
    );

    // The header folds into a one-line bar while the list below scrolls:
    // the title, the About/Games/Players switch, the filters, and a search
    // button that brings the field back focused.
    return CollapsingHeaderLayout(
      resetKey: shownTab,
      collapsedBar: CollapsedHeaderBar(
        title: detail.title,
        revealLabel: 'Show collection details',
        leading: _WorkspaceIconWell(icon: kindIcon, size: 28),
        navigation: tabs(),
        trailingMinWidth: 760,
        trailing: [filterButton()],
        searchFocus: searchFocus,
        searchTooltip: 'Search this collection',
      ),
      header: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          LibraryWorkspaceHeader(
            icon: kindIcon,
            title: detail.title,
            subtitle: collectionFactsLine(detail),
            badge:
                locked
                    ? collectionLockedBadge(detail)
                    : collectionKindLabel(detail.kind),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                CollectionShareButton(collection: detail),
                const SizedBox(width: 12),
                if (detail.kind == CollectionKind.book) ...[
                  Icon(
                    Icons.visibility_outlined,
                    size: 14,
                    color: context.chessColors.metadata,
                  ),
                  const SizedBox(width: 5),
                  LibraryCatalogMutedCell('$views'),
                  const SizedBox(width: 12),
                ],
                // The glyph is inset in the square that takes the pointer;
                // moved out by that much, it ends on the margin the toolbar
                // under it ends on.
                Transform.translate(
                  offset: const Offset(6, 0),
                  child: CollectionStarButton(collection: detail),
                ),
              ],
            ),
          ),
          const FDivider(),
          _WorkspaceSearchRow(
            controller: searchController,
            focusNode: searchFocus,
            hintText: 'Search this collection: players, events, openings, ECO',
            onSearchChanged: (value) => typed.value = value,
            onSearchClear: () {
              searchController.clear();
              typed.value = '';
            },
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [tabs(), const SizedBox(width: 12), filterButton()],
            ),
          ),
          if (shownTab == CollectionWorkspaceSection.games &&
              !locked &&
              (sections.isNotEmpty || player.value != null))
            _GamesScopeBar(
              sectionLabel:
                  sections.isEmpty
                      ? null
                      : (section == null
                          ? 'All games'
                          : _sectionLabel(section)),
              onPickSection: pickSection,
              playerName: player.value?.name,
              onClearPlayer: () => player.value = null,
            ),
          const FDivider(),
        ],
      ),
      body: _GamesTableDrivesFold(child: content(shownTab)),
    );
  }
}

/// The square that holds a workspace's glyph, as the Library header draws
/// it, at the folded bar's size.
class _WorkspaceIconWell extends StatelessWidget {
  const _WorkspaceIconWell({required this.icon, required this.size});

  final IconData icon;
  final double size;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    alignment: Alignment.center,
    decoration: BoxDecoration(
      color: context.chessColors.accent.withValues(alpha: 0.12),
      borderRadius: BorderRadius.circular(size * 0.22),
      border: Border.all(
        color: context.chessColors.accent.withValues(alpha: 0.35),
      ),
    ),
    child: Icon(icon, color: context.chessColors.accent, size: size * 0.5),
  );
}

/// The Library workspace's search row (`LibraryWorkspaceToolbar`'s layout),
/// with a focus node the folded bar's search button can reach.
class _WorkspaceSearchRow extends StatelessWidget {
  const _WorkspaceSearchRow({
    required this.controller,
    required this.focusNode,
    required this.hintText,
    required this.onSearchChanged,
    required this.onSearchClear,
    required this.trailing,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final String hintText;
  final ValueChanged<String> onSearchChanged;
  final VoidCallback onSearchClear;
  final Widget trailing;

  @override
  Widget build(BuildContext context) => Padding(
    padding: PageGrid.sides(context, top: 12, bottom: 10, phone: 20),
    child: Row(
      children: [
        Expanded(
          child: DesktopSearchField(
            controller: controller,
            focusNode: focusNode,
            hintText: hintText,
            onChanged: onSearchChanged,
            onClear: onSearchClear,
          ),
        ),
        const SizedBox(width: 12),
        trailing,
      ],
    ),
  );
}

/// Lets only the games table drive the header fold. The board preview
/// beside it has its own notation list, which scrolls with every move and
/// starts at its top for every game picked: left to reach the fold, it
/// would open the header again on each new row.
class _GamesTableDrivesFold extends StatelessWidget {
  const _GamesTableDrivesFold({required this.child});

  final Widget child;

  static final _inPreview = Expando<bool>('collection-preview-scroll');

  static bool _fromPreview(BuildContext? source) {
    if (source is! Element) return false;
    return _inPreview[source] ??=
        source.findAncestorWidgetOfExactType<CollectionPreviewAccessGate>() !=
        null;
  }

  @override
  Widget build(BuildContext context) =>
      NotificationListener<ScrollMetricsNotification>(
        onNotification: (notification) => _fromPreview(notification.context),
        child: NotificationListener<ScrollNotification>(
          onNotification: (notification) => _fromPreview(notification.context),
          child: child,
        ),
      );
}

String _sectionLabel(CollectionSection section) {
  final title = section.title?.trim() ?? '';
  if (title.isEmpty || title == section.label.trim()) return section.label;
  return section.label.isEmpty ? title : '${section.label}: $title';
}

/// A part, then its chapters: the order the collection lists them in.
List<CollectionSection> _flatSections(List<CollectionSection> sections) => [
  for (final section in sections) ...[
    section,
    ..._flatSections(section.children),
  ],
];

/// The line above the games that says which of them are shown: the chapter
/// or round, and the player when the table is narrowed to one.
class _GamesScopeBar extends StatelessWidget {
  const _GamesScopeBar({
    required this.sectionLabel,
    required this.onPickSection,
    required this.playerName,
    required this.onClearPlayer,
  });

  final String? sectionLabel;
  final ValueChanged<Offset> onPickSection;
  final String? playerName;
  final VoidCallback onClearPlayer;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: PageGrid.sides(context, bottom: 10, phone: 20),
      child: Row(
        children: [
          if (sectionLabel != null)
            Flexible(
              child: Builder(
                builder:
                    (context) => DesktopToolbarPillButton(
                      label: sectionLabel!,
                      icon: Icons.segment_rounded,
                      tooltip: 'Select chapter or round',
                      trailing: Icon(
                        Icons.expand_more_rounded,
                        size: 15,
                        color: context.chessColors.metadata,
                      ),
                      onPress: () {
                        final box = context.findRenderObject() as RenderBox?;
                        if (box == null) return;
                        onPickSection(
                          box.localToGlobal(Offset(0, box.size.height + 4)),
                        );
                      },
                    ),
              ),
            ),
          if (sectionLabel != null && playerName != null)
            const SizedBox(width: 6),
          if (playerName != null)
            Flexible(
              child: DesktopToolbarPillButton(
                label: playerName!,
                icon: Icons.person_outline_rounded,
                tone: DesktopToolbarPillTone.primary,
                tooltip: 'Show every player again',
                trailing: const Icon(Icons.close_rounded, size: 14),
                onPress: onClearPlayer,
              ),
            ),
        ],
      ),
    );
  }
}

class _CollectionPlayers extends StatelessWidget {
  const _CollectionPlayers({
    required this.collection,
    required this.locked,
    required this.players,
    required this.filterText,
    required this.onShowGames,
    required this.onRetry,
  });

  final Collection collection;
  final bool locked;
  final AsyncValue<List<CollectionPlayer>>? players;
  final String filterText;
  final ValueChanged<CollectionPlayer> onShowGames;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final async = players;
    if (locked || async == null) {
      return CollectionLockedContents(collection: collection);
    }
    return async.when(
      loading: () => const CollectionLoading(),
      error: (error, _) {
        if (isCollectionAccessGate(error)) {
          return CollectionLockedContents(collection: collection);
        }
        return CollectionLoadError(
          title: "Couldn't load the players.",
          error: error,
          onRetry: onRetry,
        );
      },
      data: (all) {
        final needle = filterText.trim().toLowerCase();
        final shown =
            needle.isEmpty
                ? all
                : [
                  for (final player in all)
                    if (player.name.toLowerCase().contains(needle)) player,
                ];
        if (shown.isEmpty) {
          return LibraryEmptyState(
            icon:
                needle.isEmpty
                    ? Icons.groups_outlined
                    : Icons.search_off_rounded,
            title:
                needle.isEmpty
                    ? 'No players in this collection yet.'
                    : 'No players match this search.',
            message:
                needle.isEmpty
                    ? 'They appear here with its games.'
                    : 'Try another search.',
          );
        }
        if (isCompactWebLayout(context)) {
          return ListView.builder(
            key: PageStorageKey((collection.slug, 'players', needle)),
            padding: const EdgeInsets.only(bottom: 80),
            itemCount: shown.length,
            itemBuilder:
                (_, index) => _PhoneCollectionPlayer(
                  rank: index + 1,
                  player: shown[index],
                  onOpen: () => onShowGames(shown[index]),
                ),
          );
        }
        return CollectionPlayersTable(players: shown, onShowGames: onShowGames);
      },
    );
  }
}
