/// Superadmin collection review queue and catalog management surface.
///
/// Mirrors the review workflow of the retired web superadmin console:
/// superadmins filter across pending submissions ("In review", oldest first),
/// drafts, published, archived, or all collections, search by title/author,
/// inspect each submission's offer/pricing/copy rules and PGNs, and approve or
/// request changes from inside [showCollectionBookEditor].
library;

import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:cached_network_image_platform_interface/cached_network_image_platform_interface.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/panes/library_pane.dart'
    show LibraryEmptyState, LibraryRailLoading;
import 'package:chessever/desktop/services/collection_publisher.dart';
import 'package:chessever/desktop/widgets/collections/collection_book_editor.dart';
import 'package:chessever/desktop/widgets/collections/collection_create_dialog.dart';
import 'package:chessever/desktop/widgets/desktop_scroll_controller.dart';
import 'package:chessever/desktop/widgets/desktop_search_field.dart';
import 'package:chessever/desktop/widgets/desktop_toolbar_pill_button.dart';
import 'package:chessever/desktop/widgets/library/collection_offer_fields.dart';
import 'package:chessever/desktop/widgets/spring_scroll_physics.dart';
import 'package:chessever/theme/app_theme.dart';

const _pageSize = 50;

/// Human-friendly elapsed waiting time since [submittedAt].
String collectionWaitingLabel(DateTime? submittedAt, {DateTime? now}) {
  if (submittedAt == null) return 'waiting for review';
  final diff = (now ?? DateTime.now()).difference(submittedAt);
  if (diff.isNegative || diff.inMinutes < 1) return 'submitted just now';
  if (diff.inHours < 1) return 'waiting ${diff.inMinutes}m';
  if (diff.inDays < 1) return 'waiting ${diff.inHours}h';
  if (diff.inDays < 14) return 'waiting ${diff.inDays}d';
  final local = submittedAt.toLocal();
  const months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];
  return 'submitted ${months[local.month - 1]} ${local.day}';
}

class CollectionAdminReviewView extends HookConsumerWidget {
  const CollectionAdminReviewView({super.key, this.onCatalogChanged});

  /// Called after an edit/approval/unpublish so the public catalog refreshes.
  final VoidCallback? onCatalogChanged;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pendingCount = ref.watch(pendingReviewCountProvider).valueOrNull ?? 0;
    final filter = useState<AdminBookFilter>(AdminBookFilter.review);
    final searchController = useTextEditingController();
    final typed = useState('');
    final query = useState('');
    final reloadTick = useState(0);

    final items = useState<List<OwnBook>>(<OwnBook>[]);
    final total = useState<int>(0);
    final loading = useState<bool>(true);
    final loadingMore = useState<bool>(false);
    final error = useState<String?>(null);

    // Debounce search text so typing does not fire a network request per key.
    useEffect(() {
      if (typed.value == query.value) return null;
      final timer = Timer(
        const Duration(milliseconds: 250),
        () => query.value = typed.value.trim(),
      );
      return timer.cancel;
    }, [typed.value]);

    // Fetch first page whenever filter, search query, or manual refresh changes.
    useEffect(() {
      var alive = true;
      loading.value = true;
      error.value = null;
      () async {
        try {
          final page = await ref
              .read(collectionPublisherProvider)
              .listBooks(
                filter: filter.value,
                query: query.value,
                limit: _pageSize,
                offset: 0,
              );
          if (!alive) return;
          items.value = page.items;
          total.value = page.total;
          loading.value = false;
        } catch (e) {
          if (!alive) return;
          error.value =
              e is CollectionPublisherException
                  ? e.message
                  : 'Could not load collections for review.';
          loading.value = false;
        }
      }();
      return () {
        alive = false;
      };
    }, [filter.value, query.value, reloadTick.value]);

    Future<void> loadMore() async {
      if (loadingMore.value || items.value.length >= total.value) return;
      loadingMore.value = true;
      error.value = null;
      try {
        final page = await ref
            .read(collectionPublisherProvider)
            .listBooks(
              filter: filter.value,
              query: query.value,
              limit: _pageSize,
              offset: items.value.length,
            );
        if (!context.mounted) return;
        items.value = [...items.value, ...page.items];
        total.value = page.total;
      } catch (e) {
        if (!context.mounted) return;
        error.value =
            e is CollectionPublisherException
                ? e.message
                : 'Could not load more collections.';
      } finally {
        if (context.mounted) loadingMore.value = false;
      }
    }

    void refreshAll() {
      ref.invalidate(pendingReviewCountProvider);
      ref.invalidate(ownBooksProvider);
      reloadTick.value++;
    }

    Future<void> openEditor(String bookId) async {
      final changed = await showCollectionBookEditor(
        context,
        bookId: bookId,
        isSuperadmin: true,
      );
      if (changed) {
        refreshAll();
        onCatalogChanged?.call();
      }
    }

    Future<void> newCollection() async {
      final bookId = await showCreateCollectionDialog(context);
      if (bookId == null || !context.mounted) return;
      refreshAll();
      await openEditor(bookId);
    }

    final isReviewEmpty =
        filter.value == AdminBookFilter.review && query.value.isEmpty;

    return Container(
      color: context.chessColors.background,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 10),
            child: Row(
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Collection submissions & review',
                      style: TextStyle(
                        color: context.chessColors.foreground,
                        fontSize: 17,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      pendingCount == 0
                          ? 'No pending submissions waiting for approval.'
                          : pendingCount == 1
                          ? '1 submission waiting for your approval.'
                          : '$pendingCount submissions waiting for your approval.',
                      style: TextStyle(
                        color: context.chessColors.secondary,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
                const Spacer(),
                DesktopToolbarPillButton(
                  label: 'Refresh',
                  icon: Icons.refresh_rounded,
                  onPress: refreshAll,
                ),
                const SizedBox(width: 8),
                DesktopToolbarPillButton(
                  label: 'New collection',
                  icon: Icons.add_rounded,
                  tone: DesktopToolbarPillTone.primary,
                  onPress: () => unawaited(newCollection()),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
            child: Row(
              children: [
                Expanded(
                  child: Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final option in AdminBookFilter.values)
                        DesktopToolbarPillButton(
                          key: ValueKey('admin-review-filter-${option.name}'),
                          icon: switch (option) {
                            AdminBookFilter.review => Icons.fact_check_outlined,
                            AdminBookFilter.all => Icons.auto_stories_outlined,
                            AdminBookFilter.draft => Icons.edit_note_rounded,
                            AdminBookFilter.published => Icons.public_rounded,
                            AdminBookFilter.archived => Icons.archive_outlined,
                          },
                          label:
                              option == AdminBookFilter.review
                                  ? '${option.label} ($pendingCount)'
                                  : option.label,
                          tone:
                              filter.value == option
                                  ? DesktopToolbarPillTone.primary
                                  : DesktopToolbarPillTone.neutral,
                          onPress: () {
                            if (filter.value != option) {
                              filter.value = option;
                            }
                          },
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                SizedBox(
                  width: 240,
                  child: DesktopSearchField(
                    controller: searchController,
                    hintText: 'Search title or author…',
                    onChanged: (value) => typed.value = value,
                    onClear: () {
                      searchController.clear();
                      typed.value = '';
                      query.value = '';
                    },
                  ),
                ),
              ],
            ),
          ),
          Divider(height: 1, color: context.chessColors.divider),
          Expanded(
            child:
                loading.value && items.value.isEmpty
                    ? const Center(
                      child: Padding(
                        padding: EdgeInsets.symmetric(vertical: 24),
                        child: LibraryRailLoading(),
                      ),
                    )
                    : error.value != null && items.value.isEmpty
                    ? Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            error.value!,
                            style: TextStyle(
                              color: context.chessColors.secondary,
                              fontSize: 13,
                            ),
                          ),
                          const SizedBox(height: 12),
                          DesktopToolbarPillButton(
                            label: 'Try again',
                            icon: Icons.refresh_rounded,
                            onPress: refreshAll,
                          ),
                        ],
                      ),
                    )
                    : items.value.isEmpty
                    ? Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          LibraryEmptyState(
                            icon:
                                isReviewEmpty
                                    ? Icons.check_circle_outline_rounded
                                    : Icons.menu_book_outlined,
                            title:
                                isReviewEmpty
                                    ? 'Nothing waiting for review'
                                    : 'No collections match these filters',
                            message:
                                isReviewEmpty
                                    ? 'Submitted collections from authors and partners appear here until you approve them or request changes.'
                                    : 'Switch status filter or clear your search to see other collections.',
                          ),
                          if (isReviewEmpty) ...[
                            const SizedBox(height: 12),
                            DesktopToolbarPillButton(
                              label: 'Show all collections',
                              icon: Icons.list_alt_rounded,
                              onPress: () => filter.value = AdminBookFilter.all,
                            ),
                          ],
                        ],
                      ),
                    )
                    : DesktopScrollHost(
                      child: ListView.separated(
                        physics: const DesktopScrollPhysics(),
                        padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
                        itemCount:
                            items.value.length +
                            (items.value.length < total.value ? 1 : 0),
                        separatorBuilder:
                            (_, _) => Divider(
                              height: 1,
                              color: context.chessColors.foreground.withValues(
                                alpha: 0.06,
                              ),
                            ),
                        itemBuilder: (context, index) {
                          if (index >= items.value.length) {
                            final remaining = total.value - items.value.length;
                            return Padding(
                              padding: const EdgeInsets.symmetric(vertical: 14),
                              child: Center(
                                child: DesktopToolbarPillButton(
                                  label:
                                      loadingMore.value
                                          ? 'Loading…'
                                          : 'Show more ($remaining left)',
                                  icon: Icons.expand_more_rounded,
                                  busy: loadingMore.value,
                                  onPress:
                                      loadingMore.value
                                          ? null
                                          : () => unawaited(loadMore()),
                                ),
                              ),
                            );
                          }
                          final book = items.value[index];
                          return _AdminBookRow(
                            book: book,
                            onOpen: () => unawaited(openEditor(book.id)),
                          );
                        },
                      ),
                    ),
          ),
        ],
      ),
    );
  }
}

class _AdminBookRow extends StatelessWidget {
  const _AdminBookRow({required this.book, required this.onOpen});

  final OwnBook book;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final collection = book.collection;
    final coverUrl = collection.coverUrl?.trim() ?? '';
    final offerText =
        book.offer != null ? collectionOfferSummary(book.offer!) : null;
    final pgnAccessLabel =
        book.offer != null
            ? (book.offer!.copyRules.isOpen ? 'PGN open' : 'PGN restricted')
            : null;
    final submittedInfo =
        book.inReview
            ? [
              if (book.createdBy?.trim().isNotEmpty ?? false)
                'Submitted by ${book.createdBy!.trim()}',
              collectionWaitingLabel(book.review.submittedAt),
            ].join(' · ')
            : book.createdBy?.trim().isNotEmpty ?? false
            ? 'By account ${book.createdBy!.trim()}'
            : null;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        children: [
          Expanded(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onDoubleTap: onOpen,
              child: Row(
                children: [
                  _CoverThumb(url: coverUrl),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                collection.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: context.chessColors.foreground,
                                  fontSize: 14,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            _StatusChip(book: book),
                          ],
                        ),
                        const SizedBox(height: 3),
                        Text(
                          [
                            if (collection.author?.trim().isNotEmpty ?? false)
                              collection.author!.trim(),
                            '${collection.gameCount} ${collection.gameCount == 1 ? 'game' : 'games'}',
                            if (offerText != null) offerText,
                            if (pgnAccessLabel != null) pgnAccessLabel,
                          ].join(' · '),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: context.chessColors.secondary,
                            fontSize: 12,
                          ),
                        ),
                        if (submittedInfo != null) ...[
                          const SizedBox(height: 2),
                          Text(
                            submittedInfo,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: context.chessColors.hint,
                              fontSize: 12,
                            ),
                          ),
                        ],
                        if (book.changesRequested &&
                            book.review.note.trim().isNotEmpty) ...[
                          const SizedBox(height: 3),
                          Text(
                            'Note sent: ${book.review.note.trim()}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: context.chessColors.error,
                              fontSize: 11.5,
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
          const SizedBox(width: 12),
          DesktopToolbarPillButton(
            label: book.inReview ? 'Review' : 'Manage',
            icon:
                book.inReview ? Icons.fact_check_outlined : Icons.edit_outlined,
            tone:
                book.inReview
                    ? DesktopToolbarPillTone.primary
                    : DesktopToolbarPillTone.neutral,
            onPress: onOpen,
          ),
        ],
      ),
    );
  }
}

class _CoverThumb extends StatelessWidget {
  const _CoverThumb({required this.url});

  final String url;

  @override
  Widget build(BuildContext context) {
    final fallback = Container(
      width: 44,
      height: 66,
      decoration: BoxDecoration(
        color: context.chessColors.panel,
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: context.chessColors.divider),
      ),
      child: Icon(
        Icons.auto_stories_outlined,
        size: 18,
        color: context.chessColors.hint,
      ),
    );
    if (url.isEmpty) return fallback;
    return ClipRRect(
      borderRadius: BorderRadius.circular(4),
      child: CachedNetworkImage(
        imageUrl: url,
        width: 44,
        height: 66,
        fit: BoxFit.cover,
        memCacheWidth: 88,
        imageRenderMethodForWeb: ImageRenderMethodForWeb.HttpGet,
        fadeInDuration: const Duration(milliseconds: 120),
        placeholder: (_, _) => fallback,
        errorWidget: (_, _, _) => fallback,
      ),
    );
  }
}

class _StatusChip extends StatelessWidget {
  const _StatusChip({required this.book});

  final OwnBook book;

  @override
  Widget build(BuildContext context) {
    final (Color fg, Color bg, Color border) =
        book.inReview
            ? (
              context.chessColors.accent,
              context.chessColors.accent.withValues(alpha: 0.14),
              context.chessColors.accent.withValues(alpha: 0.35),
            )
            : book.changesRequested
            ? (
              context.chessColors.error,
              context.chessColors.error.withValues(alpha: 0.14),
              context.chessColors.error.withValues(alpha: 0.35),
            )
            : book.isPublished
            ? (
              context.chessColors.success,
              context.chessColors.success.withValues(alpha: 0.14),
              context.chessColors.success.withValues(alpha: 0.35),
            )
            : (
              context.chessColors.secondary,
              context.chessColors.foreground.withValues(alpha: 0.06),
              context.chessColors.divider,
            );
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(5),
        border: Border.all(color: border),
      ),
      child: Text(
        book.statusLabel,
        style: TextStyle(
          color: fg,
          fontSize: 11,
          fontWeight: FontWeight.w600,
          height: 1.2,
        ),
      ),
    );
  }
}
