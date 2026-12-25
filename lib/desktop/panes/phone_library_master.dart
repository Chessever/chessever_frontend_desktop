part of 'library_pane.dart';

/// Use the same paged archive as the board's next/previous game actions.
/// This keeps the active event and search attached when a game opens.
class _PhoneLibraryMaster extends HookConsumerWidget {
  const _PhoneLibraryMaster({required this.tabId});

  final String tabId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final query = ref.watch(librarySearchQueryProvider);
    final filter = ref.watch(gamebaseFilterProvider);
    final event = ref.watch(twicSelectedEventProvider);
    final hasFilters = query.isNotEmpty || filter.hasActiveFilters;
    // The advanced search replaces the archive pager while it is active.
    final advanced = ref.watch(
      databaseGameSearchByTabIdProvider.select(
        (searches) => searches[tabId] ?? DatabaseGameSearch.empty,
      ),
    );
    final advancedKey = advanced.isActive ? advanced.queryKey : null;
    final loaded =
        advancedKey != null
            ? ref.watch(databaseGameSearchResultsProvider(advancedKey))
            : ref.watch(gamebaseDatabaseGamesPaginatedProvider);
    final games = useMemoized(
      () => databaseSearchShownGames(advanced, loaded),
      [loaded, advanced.variant, advanced.hasOpponent],
    );
    final events =
        hasFilters && advancedKey == null
            ? ref.watch(twicEventAggregatesPaginatedProvider)
            : null;
    // Only the unfiltered archive has an exact opening-root count.
    final searching = hasFilters || event != null;
    final count =
        advancedKey != null
            ? games.games.length
            : searching
            ? games.totalCount
            : ref.watch(twicDatabaseTotalGamesProvider).valueOrNull ?? 0;
    final estimate =
        advancedKey == null && searching && games.totalCountIsEstimate;
    final search = useTextEditingController(text: query);
    final delay = useRef<Timer?>(null);
    final scroll = useDesktopScrollController(keepScrollOffset: false);
    final chips = useDesktopScrollController(keepScrollOffset: false);

    useActiveDatabaseWorkspacePasteDispatcher(
      context: context,
      ref: ref,
      tabId: tabId,
      onPaste:
          (_) =>
              showDesktopToast(context, 'ChessEver is read-only.', error: true),
    );
    useEffect(() => () => delay.value?.cancel(), const []);

    void reset({bool resetEvents = true}) {
      if (scroll.hasClients) scroll.jumpTo(0);
      if (resetEvents) {
        if (chips.hasClients) chips.jumpTo(0);
        ref.read(twicSelectedEventProvider.notifier).state = null;
      }
    }

    void changeSearch(String raw) {
      delay.value?.cancel();
      final next = raw.trim();
      // Typing goes back to searching by name.
      if (advanced.isActive && next.isNotEmpty) {
        setDatabaseGameSearch(ref.read, tabId, DatabaseGameSearch.empty);
      }
      void apply() {
        if (!context.mounted || ref.read(librarySearchQueryProvider) == next) {
          return;
        }
        reset();
        ref.read(librarySearchQueryProvider.notifier).state = next;
      }

      if (next.isEmpty) {
        apply();
      } else {
        delay.value = Timer(const Duration(milliseconds: 280), apply);
      }
    }

    Future<void> filters() async {
      FocusScope.of(context).unfocus();
      final next = await showTwicFilterDialog(
        context: context,
        currentFilter: filter,
        title: 'Filter games',
      );
      if (next == null || !context.mounted) return;
      reset();
      ref.read(gamebaseFilterProvider.notifier).state = next;
    }

    void applyAdvanced(DatabaseGameSearch next) {
      if (next.isActive) {
        delay.value?.cancel();
        search.clear();
        ref.read(librarySearchQueryProvider.notifier).state = '';
      }
      reset();
      setDatabaseGameSearch(ref.read, tabId, next);
    }

    void showPlayerGames(GamebasePlayer player) => applyAdvanced(
      DatabaseGameSearch(player: DatabaseSearchPlayer.fromGamebase(player)),
    );

    void open(GamesTourModel game) => openBoardGameTab(
      ref,
      _buildTwicBoardArgs(
        ref,
        game,
        listGames: advancedKey != null ? games.games : null,
      ),
    );

    void more(GamesTourModel game) {
      void action(_TwicGameContextAction value) {
        unawaited(
          _performTwicGameAction(
            context: context,
            ref: ref,
            game: game,
            picked: value,
            listGames: advancedKey != null ? games.games : null,
          ),
        );
      }

      showPhoneEventSheet(context, [
        PhoneEventAction(
          label: 'Open game',
          icon: FIcons.externalLink,
          onPress: () => open(game),
        ),
        if (canSaveDesktopGameToLibrary(game))
          PhoneEventAction(
            label: 'Save to library',
            icon: FIcons.bookmark,
            onPress: () => action(_TwicGameContextAction.saveToLibrary),
          ),
        PhoneEventAction(
          label: 'Share game',
          icon: FIcons.share2,
          onPress: () => action(_TwicGameContextAction.share),
        ),
        PhoneEventAction(
          label: 'Copy link',
          icon: FIcons.link,
          onPress: () => action(_TwicGameContextAction.copyShareLink),
        ),
        PhoneEventAction(
          label: 'Copy PGN',
          icon: FIcons.copy,
          onPress: () {
            if (!admitDesktopAction(
              ProviderScope.containerOf(context, listen: false),
              _twicAccessContext.copyWith(action: DesktopAction.copy),
              surface: 'twic_copy',
            )) {
              return;
            }
            unawaited(
              copyDesktopGamesAsResolvedPgn(
                context: context,
                ref: ref,
                games: [game],
              ),
            );
          },
        ),
        for (final player in [game.whitePlayer, game.blackPlayer])
          PhoneEventAction(
            label: player.name,
            icon: FIcons.user,
            onPress: () => _openTwicPlayerProfile(ref, player),
          ),
      ]);
    }

    Future<void> loadMore() =>
        advancedKey != null
            ? ref
                .read(databaseGameSearchResultsProvider(advancedKey).notifier)
                .loadNextPage()
            : ref
                .read(gamebaseDatabaseGamesPaginatedProvider.notifier)
                .loadNextPage();

    Widget? endOfList() {
      if (games.isLoading) {
        return const SizedBox.square(
          dimension: 22,
          child: DesktopSpinner(strokeWidth: 2),
        );
      }
      if (games.error != null || games.hasMore) {
        final retry = games.error != null;
        return DesktopToolbarPillButton(
          label: retry ? 'Retry' : 'Show more games',
          icon: retry ? FIcons.refreshCw : FIcons.chevronDown,
          onPress:
              advancedKey != null && retry
                  ? () => unawaited(
                    ref
                        .read(
                          databaseGameSearchResultsProvider(
                            advancedKey,
                          ).notifier,
                        )
                        .retry(),
                  )
                  : games.games.isEmpty && retry
                  ? () => ref.invalidate(gamebaseDatabaseGamesPaginatedProvider)
                  : loadMore,
        );
      }
      if (games.games.isEmpty) {
        return Text(
          'No games found',
          style: TextStyle(color: context.chessColors.secondary),
        );
      }
      return null;
    }

    return PhoneDiscoveryPage(
      title: 'ChessEver Database',
      trailing: const _PhoneLibraryBoardButton(),
      controls: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 2, 8, 6),
            child: Row(
              children: [
                Expanded(
                  child: DesktopSearchField(
                    controller: search,
                    hintText: 'Search player, event or opening',
                    onChanged: changeSearch,
                  ),
                ),
                const SizedBox(width: 4),
                DatabaseAdvancedSearchButton(
                  search: advanced,
                  onApply: applyAdvanced,
                  compact: true,
                ),
                if (!advanced.isActive)
                  PhoneEventButton(
                    label: 'Filter games',
                    icon: Badge.count(
                      count: filter.activeFilterCount,
                      isLabelVisible: filter.hasActiveFilters,
                      backgroundColor: context.chessColors.accent,
                      textColor: context.chessColors.background,
                      child: const Icon(FIcons.slidersHorizontal),
                    ),
                    onPress: filters,
                  ),
              ],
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
                      ? databaseSearchScore(advanced.player!.id, games.games)
                      : null,
              scoreIsPartial: games.hasMore,
              showVariants: databaseSearchHasVariants(advanced, loaded),
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            )
          else if (query.isNotEmpty)
            DatabasePlayerChips(
              query: query,
              onSelect: showPlayerGames,
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            ),
        ],
      ),
      pageBuilder:
          (context, _) => NotificationListener<ScrollUpdateNotification>(
            onNotification: (notification) {
              final metrics = notification.metrics;
              if (metrics.extentAfter > 220 ||
                  (notification.scrollDelta ?? 0) <= 0) {
                return false;
              }
              if (metrics.axis == Axis.horizontal &&
                  events != null &&
                  events.hasMore &&
                  events.error == null) {
                unawaited(
                  ref
                      .read(twicEventAggregatesPaginatedProvider.notifier)
                      .loadNextPage(),
                );
              } else if (metrics.axis == Axis.vertical &&
                  games.hasMore &&
                  games.error == null) {
                unawaited(loadMore());
              }
              return false;
            },
            child: CustomScrollView(
              controller: scroll,
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              slivers: [
                if (count > 0)
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                      child: Text(
                        advancedKey != null
                            ? '${formatCompactCount(count)}'
                                '${games.hasMore ? '+' : ''} games found'
                                '${games.totalCountIsEstimate ? ' in the newest 6,000' : ''}'
                            : '${estimate ? '~' : ''}${formatCompactCount(count)} games',
                        style: TextStyle(
                          color: context.chessColors.secondary,
                          fontSize: 12,
                        ),
                      ),
                    ),
                  ),
                if (events != null && events.events.isNotEmpty)
                  SliverToBoxAdapter(
                    child: _TwicEventChips(
                      controller: chips,
                      events: events.events,
                      selectedEvent: event,
                      isLoadingMore: events.isLoading,
                      onSelect: (value) {
                        reset(resetEvents: false);
                        ref.read(twicSelectedEventProvider.notifier).state =
                            value == event ? null : value;
                      },
                    ),
                  ),
                SliverPadding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 4,
                  ),
                  sliver: SliverList.separated(
                    itemCount: games.games.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 8),
                    itemBuilder: (_, i) {
                      final game = games.games[i];
                      return PhoneLibraryGameCard(
                        key: ValueKey(game.gameId),
                        game: game,
                        eventName: game.tourId,
                        date: game.lastMoveTime,
                        onTap: () => open(game),
                        onMore: () => more(game),
                      );
                    },
                  ),
                ),
                if (endOfList() case final message?)
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        vertical: 24,
                        horizontal: 16,
                      ),
                      child: Center(child: message),
                    ),
                  ),
              ],
            ),
          ),
    );
  }
}
