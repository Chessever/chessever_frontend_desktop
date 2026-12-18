part of 'my_likes_view.dart';

/// Library opens the personal archive. The community ranking remains one
/// option in the header, never a second set of Games and Players tabs.
class _PhoneMyLikes extends HookConsumerWidget {
  const _PhoneMyLikes({
    required this.view,
    required this.query,
    required this.tags,
    required this.counts,
    required this.search,
    required this.onSearch,
    required this.onBack,
    required this.onClear,
    required this.onRefresh,
    required this.onMostLiked,
    required this.onExport,
    required this.onOpen,
    required this.onMore,
  });

  final AsyncValue<MyLikesData> view;
  final LikedAnalysesQuery query;
  final List<LikeTag> tags;
  final Map<String, int> counts;
  final TextEditingController search;
  final ValueChanged<String> onSearch;
  final VoidCallback? onBack;
  final VoidCallback onClear, onRefresh, onMostLiked, onExport;
  final ValueChanged<SavedAnalysis> onOpen, onMore;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Keep the reader's folds and position separate from search results.
    final ordinary = useState(<String>{});
    final filtered = useState(<String>{});
    useEffect(() {
      if (!query.isNarrowed) filtered.value.clear();
      return null;
    }, [query.isNarrowed]);
    final folds = query.isNarrowed ? filtered : ordinary;
    final data = view.valueOrNull;
    final hasLikes = (data?.totalLiked ?? 0) > 0;
    final filterCount =
        query.structuredFilterCount + (query.hasExplicitSort ? 1 : 0);
    final filter = PhoneEventButton(
      label: filterCount == 0 ? 'Filter games' : 'Filter games ($filterCount)',
      icon: Stack(
        clipBehavior: Clip.none,
        children: [
          const Icon(Icons.tune_rounded),
          if (filterCount > 0)
            Positioned(
              top: -6,
              right: -7,
              child: Container(
                width: 16,
                height: 16,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: context.chessColors.accent,
                  shape: BoxShape.circle,
                ),
                child: Text(
                  '$filterCount',
                  style: TextStyle(
                    color: context.chessColors.background,
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
        ],
      ),
      onPress: () => showPhoneEventSheet(context, [const _PhoneLikesFilters()]),
    );
    return PhoneDiscoveryPage(
      title: 'Likes',
      icon: Icons.favorite_rounded,
      onBack: onBack,
      canSearch: hasLikes || query.isNarrowed || search.text.isNotEmpty,
      searchController: search,
      onSearch: onSearch,
      searchHint: 'Search liked games',
      searchTrailing: filter,
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (hasLikes || filterCount > 0) filter,
          PhoneEventButton(
            label: 'My Likes options',
            icon: const Icon(FIcons.ellipsisVertical),
            onPress:
                () => showPhoneEventSheet(context, [
                  PhoneEventAction(
                    label: 'Most liked',
                    icon: Icons.leaderboard_outlined,
                    onPress: onMostLiked,
                  ),
                  if ((data?.visibleCount ?? 0) > 0)
                    PhoneEventAction(
                      label: 'Export PGN',
                      icon: Icons.file_download_outlined,
                      onPress: onExport,
                    ),
                  PhoneEventAction(
                    label: 'Refresh',
                    icon: Icons.refresh_rounded,
                    onPress: onRefresh,
                  ),
                ]),
          ),
        ],
      ),
      pageBuilder:
          (_, __) => view.when(
            skipLoadingOnReload: true,
            loading: () => const Center(child: DesktopSpinner()),
            error:
                (_, __) => Center(
                  child: SingleChildScrollView(
                    child: _MyLikesMessage(
                      title: "Couldn't load your likes",
                      body: 'Check your connection and try again.',
                      actionLabel: 'Retry',
                      actionIcon: Icons.refresh_rounded,
                      onAction: onRefresh,
                    ),
                  ),
                ),
            data: (data) {
              if (data.isEmpty && !query.isNarrowed) {
                return const Center(
                  child: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        PhoneLibraryHeart(size: 88),
                        _MyLikesMessage(
                          title: 'No likes yet',
                          body:
                              'Tap the heart below the moves in a game to save it here.',
                        ),
                      ],
                    ),
                  ),
                );
              }
              // One lazy sliver across every day. A separate sliver per day
              // builds its first card even when hundreds of dates are offscreen.
              final items = <Widget Function()>[];
              for (final section in data.sections) {
                final key = section.key;
                if (key != kMyLikesSortedSectionKey) {
                  final closed = folds.value.contains(key);
                  items.add(
                    () => _PhoneLikesDay(
                      label: formatLikedDateHeader(key),
                      count: section.value.length,
                      collapsed: closed,
                      onToggle: () {
                        final next = {...folds.value};
                        if (!next.remove(key)) next.add(key);
                        folds.value = next;
                      },
                    ),
                  );
                  if (closed) continue;
                }
                for (final entry in section.value) {
                  items.add(
                    () => PhoneLibraryGameCard(
                      key: ValueKey('mylikes_${entry.analysis.id}'),
                      game: entry.game,
                      analysis: entry.analysis,
                      tagCounts: counts,
                      locked: entry.isLocked,
                      onTap: () => onOpen(entry.analysis),
                      onMore: () => onMore(entry.analysis),
                    ),
                  );
                }
              }

              return CustomScrollView(
                key: PageStorageKey(('my-likes', query.isNarrowed)),
                slivers: [
                  if (data.lockedCount > 0 || data.totalLiked <= 5)
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
                        child: Text(
                          data.lockedCount > 0
                              ? 'Premium opens locked games. You can still browse and organize your likes.'
                              : 'Tap the heart below the moves to like a game.',
                          style: TextStyle(
                            color: context.chessColors.secondary,
                            fontSize: 13,
                            height: 1.4,
                          ),
                        ),
                      ),
                    ),
                  if (tags.isNotEmpty)
                    SliverToBoxAdapter(
                      child: SizedBox(
                        height: 48,
                        child: ListView.separated(
                          scrollDirection: Axis.horizontal,
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          itemCount: tags.length,
                          separatorBuilder: (_, __) => const SizedBox(width: 8),
                          itemBuilder: (_, i) {
                            final label = tags[i].label;
                            return Center(
                              child: PhoneLibraryTagFilter(
                                label: label,
                                count: counts[label] ?? 0,
                                selected: query.tags.contains(label),
                                onPress:
                                    () => ref
                                        .read(myLikesQueryProvider.notifier)
                                        .toggleTag(label),
                              ),
                            );
                          },
                        ),
                      ),
                    ),
                  if (items.isEmpty)
                    SliverToBoxAdapter(
                      child: _MyLikesMessage(
                        title: 'No likes match',
                        body: 'Try a different search, tag or filter.',
                        actionLabel: 'Clear all',
                        actionIcon: Icons.filter_alt_off_rounded,
                        onAction: onClear,
                      ),
                    )
                  else
                    SliverPadding(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 80),
                      sliver: SliverList.builder(
                        itemCount: items.length,
                        addAutomaticKeepAlives: false,
                        itemBuilder:
                            (_, i) => Padding(
                              padding: const EdgeInsets.only(bottom: 12),
                              child: items[i](),
                            ),
                      ),
                    ),
                ],
              );
            },
          ),
    );
  }
}

class _PhoneLikesDay extends StatelessWidget {
  const _PhoneLikesDay({
    required this.label,
    required this.count,
    required this.collapsed,
    required this.onToggle,
  });

  final String label;
  final int count;
  final bool collapsed;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) => Semantics(
    expanded: !collapsed,
    child: DesktopTappable(
      onPress: onToggle,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        decoration: BoxDecoration(
          color: context.chessColors.panel,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: context.chessColors.foreground.withValues(alpha: .1),
          ),
        ),
        child: Row(
          spacing: 12,
          children: [
            Container(
              width: 4,
              height: 20,
              decoration: BoxDecoration(
                color: context.chessColors.accent,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            Expanded(
              child: Text(
                '$label • $count ${count == 1 ? "game" : "games"}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: context.chessColors.foreground,
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            Icon(
              collapsed
                  ? Icons.keyboard_arrow_down_rounded
                  : Icons.keyboard_arrow_up_rounded,
              color: context.chessColors.foreground.withValues(alpha: .5),
              size: 20,
            ),
          ],
        ),
      ),
    ),
  );
}

class _PhoneLikesFilters extends HookConsumerWidget {
  const _PhoneLikesFilters();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final query = ref.watch(myLikesQueryProvider);
    final draft = useState(query);
    Widget choices<T>(
      String title,
      List<T> options,
      T selected,
      String Function(T) label,
      ValueChanged<T> select,
    ) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 18, bottom: 8),
          child: Text(
            title,
            style: TextStyle(
              color: context.chessColors.foreground,
              fontWeight: FontWeight.w600,
              fontSize: 16,
            ),
          ),
        ),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final option in options)
              Semantics(
                selected: option == selected,
                child: DesktopTappable(
                  onPress: () => select(option),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 11,
                    ),
                    decoration: BoxDecoration(
                      color:
                          option == selected
                              ? context.chessColors.accent.withValues(alpha: .1)
                              : context.chessColors.hover,
                      border: Border.all(
                        color:
                            option == selected
                                ? context.chessColors.accent.withValues(
                                  alpha: .35,
                                )
                                : context.chessColors.divider,
                      ),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      label(option),
                      style: TextStyle(
                        color:
                            option == selected
                                ? context.chessColors.accent
                                : context.chessColors.foreground,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        choices(
          'Result',
          LikedGamesResultFilter.values,
          draft.value.result,
          (v) => v.label,
          (v) => draft.value = draft.value.copyWith(result: v),
        ),
        choices(
          'Time control',
          LikedGamesTimeControlFilter.values,
          draft.value.timeControl,
          (v) => v.label,
          (v) => draft.value = draft.value.copyWith(timeControl: v),
        ),
        choices(
          'Sort by',
          LikedGamesSort.values,
          draft.value.sort,
          (v) => v.label,
          (v) => draft.value = draft.value.copyWith(sort: v),
        ),
        const SizedBox(height: 20),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            DesktopToolbarPillButton(
              label: 'Reset',
              height: 44,
              icon: Icons.refresh_rounded,
              onPress: () => draft.value = const LikedAnalysesQuery(),
            ),
            DesktopToolbarPillButton(
              label: 'Apply',
              height: 44,
              icon: Icons.check_rounded,
              tone: DesktopToolbarPillTone.primary,
              onPress: () {
                final notifier = ref.read(myLikesQueryProvider.notifier);
                final next = draft.value;
                if (next.result != query.result) {
                  notifier.setResult(next.result);
                }
                if (next.timeControl != query.timeControl) {
                  notifier.setTimeControl(next.timeControl);
                }
                if (next.sort != query.sort) notifier.setSort(next.sort);
                Navigator.of(context).pop();
              },
            ),
          ],
        ),
      ],
    );
  }
}

/// A scrollable sheet also fits all tag choices above a landscape keyboard.
void _showPhoneTags(BuildContext context, String likeId) {
  showPhoneEventSheet(context, [
    Padding(
      padding: EdgeInsets.symmetric(vertical: 16),
      child: Text(
        'Tags',
        style: TextStyle(
          color: context.chessColors.foreground,
          fontSize: 16,
          fontWeight: FontWeight.w700,
        ),
      ),
    ),
    Consumer(
      builder: (_, ref, __) {
        final selected = ref.watch(likedGameTagsProvider(likeId));
        return Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            for (final tag in kLikeTags)
              LikeTagToggle(
                tag: tag,
                selected: selected.contains(tag.label),
                onPressed: () {
                  final next = [...ref.read(likedGameTagsProvider(likeId))];
                  if (!next.remove(tag.label)) next.add(tag.label);
                  ref
                      .read(likedGamesProvider.notifier)
                      .setTagsForLikeId(likeId, next);
                },
              ),
          ],
        );
      },
    ),
    const SizedBox(height: 10),
    PhoneEventAction(label: 'Done', icon: Icons.check_rounded, onPress: () {}),
  ]);
}
