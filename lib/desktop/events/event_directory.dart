part of 'desktop_events_panes.dart';

class DesktopEventsPane extends HookConsumerWidget {
  const DesktopEventsPane({super.key, required this.tabId});
  final String tabId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final compact = isCompactWebLayout(context);
    final selection =
        ref.watch(
          eventDirectoryByTabProvider.select((values) => values[tabId]),
        ) ??
        defaultEventDirectory;
    final search = useTextEditingController(text: selection.query);
    final focus = useFocusNode();
    // Drives the header fold below, so the floating search can bring a
    // folded header back with its field focused.
    final fold = useMemoized(CollapsingHeaderController.new);
    useEffect(() => fold.dispose, [fold]);
    final searching = useState(selection.query.isNotEmpty);
    final storage = PageStorage.maybeOf(context);
    final liveKey = (tabId, 'currentByActivity');
    final byActivity = useState(
      storage?.readState(context, identifier: liveKey) != false,
    );
    void toggleLive() {
      byActivity.value = !byActivity.value;
      storage?.writeState(context, byActivity.value, identifier: liveKey);
    }

    final searchVisible = searching.value || selection.query.isNotEmpty;
    final pendingSearch = useRef<Timer?>(null);
    final now = useState(DateTime.now());
    final today = now.value.toUtc().toIso8601String().substring(0, 10);
    final foreground = TickerMode.valuesOf(context).enabled;
    useEffect(() {
      if (!foreground) return null;
      final timer = Timer.periodic(const Duration(minutes: 1), (_) {
        now.value = DateTime.now();
      });
      return timer.cancel;
    }, [foreground]);
    useEffect(() => () => pendingSearch.value?.cancel(), const []);
    useEffect(() {
      pendingSearch.value?.cancel();
      if (search.text.trim() != selection.query) {
        search.text = selection.query;
        searching.value = selection.query.isNotEmpty;
      }
      return null;
    }, [selection]);

    void apply(EventDirectorySelection next) {
      pendingSearch.value?.cancel();
      if (selection == next) return;
      ref
          .read(eventDirectoryByTabProvider.notifier)
          .update((values) => {...values, tabId: next});
    }

    // Restore each list's own month when swiping through Current.
    final months = useRef(<EventPeriod, String?>{});
    useEffect(() {
      months.value[selection.period] = selection.month;
      return null;
    }, [selection.period, selection.month]);

    EventDirectorySelection change({
      EventDirectoryFilter? filter,
      EventPeriod? period,
      int page = 0,
    }) {
      final next = filter ?? selection.filter;
      final chesscom = next == EventDirectoryFilter.chesscom;
      return (
        filter: next,
        period: period ?? selection.period,
        query: String.fromCharCodes(search.text.trim().runes.take(100)),
        date: period == null ? selection.date : null,
        month: period == null ? selection.month : months.value[period],
        page: page,
        series: chesscom ? selection.series : null,
        leaderboard: chesscom && period == null && selection.leaderboard,
        year: chesscom && period == null ? selection.year : null,
      );
    }

    EventDirectorySelection leaderboard({String? year}) => (
      filter: EventDirectoryFilter.chesscom,
      period: EventPeriod.current,
      query: String.fromCharCodes(search.text.trim().runes.take(100)),
      date: null,
      month: null,
      page: 0,
      series: selection.series,
      leaderboard: true,
      year: year,
    );

    void selectSeries(String? series) {
      final next = change();
      apply((
        filter: next.filter,
        period: next.period,
        query: next.query,
        date: next.date,
        month: next.month,
        page: 0,
        series: series,
        leaderboard: next.leaderboard,
        year: next.year,
      ));
    }

    void selectMonth(String? month) {
      months.value[selection.period] = month;
      apply(change(period: selection.period));
    }

    void open(EventCardData card, EventCardData? preview) {
      WebEvent.eventSelect.track(WebPlacement.event);
      focus.unfocus();
      final id =
          openEventLocation(ProviderScope.containerOf(context, listen: false), (
            slug: card.slug,
            section: card.section,
            edition: card.edition,
            tour: null,
            round: null,
            coverage: null,
            combined: false,
          ), card: preview);
      ref.read(eventBoardTimingProvider).start(id);
    }

    void closeSearch() {
      focus.unfocus();
      search.clear();
      searching.value = false;
      apply(change());
    }

    final chesscom = selection.filter == EventDirectoryFilter.chesscom;
    final searchHint =
        selection.leaderboard ? 'Search players' : 'Search events';
    final searchField = Row(
      children: [
        Expanded(
          child: FTextField(
            controller: search,
            focusNode: focus,
            hint: searchHint,
            inputFormatters: [LengthLimitingTextInputFormatter(100)],
            onChange: (_) {
              pendingSearch.value?.cancel();
              if (search.value.composing.isCollapsed) {
                pendingSearch.value = Timer(
                  const Duration(milliseconds: 300),
                  () => apply(change()),
                );
              }
            },
            onSubmit: (_) => apply(change()),
          ),
        ),
        if (compact || selection.query.isNotEmpty)
          PhoneEventButton(
            label: compact ? 'Close search' : 'Clear search',
            icon: const Icon(FIcons.x, size: 18),
            onPress: closeSearch,
          ),
      ],
    );

    EventDirectorySelection switchTo(EventPeriod period) =>
        change(period: period);

    // The app's search field on wide pages (the phone keeps its own row).
    final wideSearch = DesktopSearchField(
      controller: search,
      focusNode: focus,
      hintText: searchHint,
      inputFormatters: [LengthLimitingTextInputFormatter(100)],
      onChanged: (_) {
        pendingSearch.value?.cancel();
        if (search.value.composing.isCollapsed) {
          pendingSearch.value = Timer(
            const Duration(milliseconds: 300),
            () => apply(change()),
          );
        }
      },
      onEditingComplete: () => apply(change()),
      onClear: closeSearch,
    );

    void openSearch() {
      searching.value = true;
      if (fold.phase == CollapsingHeaderPhase.expanded) {
        focus.requestFocus();
      } else {
        // A folded header excludes focus: show it, then focus.
        fold.reveal(focus: focus);
      }
    }

    Widget results(EventDirectorySelection value, {bool preview = false}) {
      final onSearch = compact && !searchVisible ? openSearch : null;
      if (value.leaderboard) {
        final list = ChesscomLeaderboard(
          key: ValueKey((tabId, 'leaderboard')),
          series: value.series,
          year: value.year,
          query: value.query,
          onYear: (year) => apply(leaderboard(year: year)),
        );
        return compact
            ? _PhoneDirectoryFrame(
              page: (tabId, 'leaderboard'),
              onSearch: preview ? null : onSearch,
              child: PageInset(value: 0, child: list),
            )
            : list;
      }
      return _DirectoryResults(
        key: ValueKey((tabId, value)),
        tabId: tabId,
        selection: value,
        compact: compact,
        preview: preview,
        byActivity: value.period == EventPeriod.current && byActivity.value,
        onLive: toggleLive,
        onClearDay: () => selectMonth(null),
        onBrowseAll:
            value.filter == EventDirectoryFilter.all
                ? () => apply(change(filter: EventDirectoryFilter.fide))
                : null,
        onClearSearch: value.query.isEmpty ? null : closeSearch,
        onPast:
            value.filter == EventDirectoryFilter.chesscom
                ? () => apply(change(period: EventPeriod.past))
                : null,
        now: now.value,
        onPrevious: () => apply(change(page: value.page - 1)),
        onOpen: open,
        onSearch: onSearch,
      );
    }

    final globeOn =
        eventGlobeSupported &&
        !selection.leaderboard &&
        ref.watch(
          eventDirectoryPageProvider(
            selection,
          ).select((page) => page.valueOrNull?.globe ?? true),
        );
    // A list that could not load says so itself, with its own Retry.
    final listFailed =
        globeOn &&
        ref.watch(
          eventDirectoryPageProvider(
            selection,
          ).select((page) => page.hasError && !page.hasValue),
        );
    final globe =
        globeOn &&
        !listFailed &&
        ref.watch(
          eventGlobeByTabProvider.select((tabs) => tabs[tabId] ?? false),
        );
    void toggleGlobe() {
      // A page of its own for Back, like opening an event.
      ref.read(desktopWebPushNextLocationProvider.notifier).state = kIsWeb;
      ref
          .read(eventGlobeByTabProvider.notifier)
          .update((tabs) => {...tabs, tabId: !globe});
    }

    final categories = _DirectoryCategories(
      selection: selection,
      compact: compact,
      today: today,
      onFilter: (filter) => apply(change(filter: filter)),
      onMonth: selectMonth,
      onSeries: selectSeries,
      globe: globe,
      onGlobe: globeOn ? toggleGlobe : null,
    );
    final body =
        globe
            ? EventGlobe(
              key: ValueKey((tabId, 'globe')),
              selection: selection,
              compact: compact,
              now: now.value,
              onOpen: (card) => open(card, card),
              onClose: toggleGlobe,
            )
            : results(selection);
    final list = compact ? PhoneEventBody(child: body) : body;
    // The pinned strip of the phone's three lists. The full header and the
    // bar it folds into each build their own.
    Widget phoneTitles() => Builder(
      builder: (context) {
        final motion = PhoneEventSwipe.maybeOf(context)!;
        return PhoneSectionTitles(
          controller: motion.page,
          labels: [
            for (final period in EventPeriod.values) period.label,
            if (chesscom) 'Leaderboard',
          ],
          selected:
              selection.leaderboard
                  ? EventPeriod.values.length
                  : selection.period.index,
          position: () => motion.page.value,
          onTap: (index) {
            WebEvent.sectionSelect.track(WebPlacement.event);
            focus.unfocus();
            motion.select(index);
          },
        );
      },
    );
    // The three lists as the app's segmented tabs, and the leaderboard
    // (null) beside them for Chess.com.
    Widget periodTabs() => DesktopSegmentedTabs<EventPeriod?>(
      tabs: [
        for (final p in EventPeriod.values)
          DesktopSegmentedTab(value: p, label: p.label),
        if (chesscom)
          const DesktopSegmentedTab(value: null, label: 'Leaderboard'),
      ],
      selected: selection.leaderboard ? null : selection.period,
      onChanged:
          (period) => apply(period == null ? leaderboard() : switchTo(period)),
    );
    // Live first is on the row for every list, so the tabs after it never
    // move; only Current has live events to bring first.
    final currentList =
        selection.period == EventPeriod.current && !selection.leaderboard;
    Widget liveFirst() => DesktopLiveFirstButton(
      segment: true,
      pressed: currentList && byActivity.value,
      onPress: currentList ? toggleLive : null,
      subject: 'events',
      height: PageGrid.controlHeight,
    );
    // The folded bar keeps Live first and the lists.
    Widget periods() => Row(
      mainAxisSize: MainAxisSize.min,
      spacing: PageGrid.space2,
      children: [liveFirst(), periodTabs()],
    );
    // Every control of the page on one toolbar row, in reading order: the
    // scope, Live first, the lists, Chess.com's series, the month, and search
    // taking the rest of the row. A choice only adds controls after the ones
    // already there, so none of them moves.
    List<Widget> toolbarControls() => [
      DesktopSegmentedTabs<EventDirectoryFilter>(
        tabs: [
          for (final item in EventDirectoryFilter.values)
            DesktopSegmentedTab(value: item, label: item.label),
        ],
        selected: selection.filter,
        onChanged: (filter) => apply(change(filter: filter)),
      ),
      liveFirst(),
      periodTabs(),
      if (globeOn)
        DesktopSegmentIconButton(
          key: const ValueKey('event-globe'),
          icon: FIcons.globe,
          label: globe ? 'Back to the list' : 'See them on the globe',
          selected: globe,
          toggle: true,
          height: PageGrid.controlHeight,
          onPress: toggleGlobe,
        ),
      if (chesscom)
        _SeriesFilter(
          series: selection.series,
          compact: false,
          onChanged: selectSeries,
        ),
      if (selection.period != EventPeriod.current)
        EventMonthFilter(
          month: selection.month,
          today: today,
          past: selection.period == EventPeriod.past,
          compact: false,
          onChanged: selectMonth,
        ),
    ];
    // Categories, periods and search fold into one line while the list
    // scrolls, as Home's Discovery grid folds into its toolbar. A new list
    // (another period, filter, month or search) opens with them shown.
    Widget folding({
      required Widget header,
      required Widget bar,
      required Widget body,
    }) => CollapsingHeaderLayout(
      controller: fold,
      resetKey: selection,
      header: header,
      collapsedBar: bar,
      body: body,
    );
    final phone =
        compact
            ? PhoneEventSwipe(
              tabs: [
                for (final period in EventPeriod.values)
                  PhoneEventTab(
                    label: period.label,
                    selected:
                        selection.period == period && !selection.leaderboard,
                    open: () => apply(switchTo(period)),
                    preview: (_) => results(switchTo(period), preview: true),
                  ),
                if (chesscom)
                  PhoneEventTab(
                    label: 'Leaderboard',
                    selected: selection.leaderboard,
                    open: () => apply(leaderboard()),
                    preview: (_) => results(leaderboard(), preview: true),
                  ),
              ],
              child: folding(
                header: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: chesscom ? PageGrid.compactGutter : 8,
                      ),
                      child: phoneTitles(),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(
                        PageGrid.compactGutter,
                        5,
                        PageGrid.compactGutter,
                        6,
                      ),
                      child: Column(
                        children: [
                          if (!searchVisible ||
                              MediaQuery.viewInsetsOf(context).bottom == 0)
                            categories,
                          if (searchVisible)
                            Padding(
                              key: const ValueKey('directory-search'),
                              padding: const EdgeInsets.only(top: 6),
                              child: searchField,
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
                bar: CollapsedHeaderBar(
                  title: 'Events',
                  horizontalPadding: PageGrid.compactGutter,
                  revealLabel: 'Show event filters',
                  navigation: phoneTitles(),
                  scrollNavigation: false,
                  searchFocus: searchVisible ? focus : null,
                  searchTooltip: searchHint,
                ),
                body: list,
              ),
            )
            : null;
    return ColoredBox(
      color: context.chessColors.background,
      child: FTheme(
        data: context.chessColors.forui,
        child:
            phone ??
            // The app's page: one title, every control on one toolbar row
            // under it, the list on the page grid. It folds into one line
            // while the list scrolls.
            PageScaffold(
              // A wall of posters uses the room a big screen has.
              title: 'Events',
              controller: fold,
              collapsible: true,
              resetKey: selection,
              padBody: false,
              controls: toolbarControls(),
              search: wideSearch,
              collapsedNavigation: (_) => periods(),
              searchFocus: focus,
              searchTooltip: searchHint,
              revealLabel: 'Show event filters',
              body: list,
            ),
      ),
    );
  }
}

class _DirectoryCategories extends StatelessWidget {
  const _DirectoryCategories({
    required this.selection,
    required this.compact,
    required this.today,
    required this.onFilter,
    required this.onMonth,
    required this.onSeries,
    required this.globe,
    required this.onGlobe,
  });
  final EventDirectorySelection selection;
  final bool compact;
  final String today;
  final ValueChanged<EventDirectoryFilter> onFilter;
  final ValueChanged<String?> onMonth;
  final ValueChanged<String?> onSeries;
  final bool globe;

  /// Null where there is no globe.
  final VoidCallback? onGlobe;

  Future<void> _choose(BuildContext context) async {
    final box = context.findRenderObject() as RenderBox;
    final filter = await showDesktopContextMenu<EventDirectoryFilter>(
      context: context,
      width: 230,
      position: box.localToGlobal(Offset(0, box.size.height)),
      entries: [
        for (final item in EventDirectoryFilter.values)
          DesktopContextMenuItem(
            value: item,
            label: item.label,
            icon:
                item == selection.filter
                    ? FIcons.check
                    : switch (item) {
                      EventDirectoryFilter.all => FIcons.trophy,
                      EventDirectoryFilter.fide => FIcons.globe,
                      EventDirectoryFilter.chesscom => FIcons.zap,
                    },
          ),
      ],
    );
    if (context.mounted && filter != null) onFilter(filter);
  }

  @override
  Widget build(BuildContext context) {
    final month =
        selection.period == EventPeriod.current || selection.leaderboard
            ? null
            : EventMonthFilter(
              month: selection.month,
              today: today,
              past: selection.period == EventPeriod.past,
              compact: compact,
              onChanged: onMonth,
            );
    final label = selection.filter.label;
    return Row(
      children: [
        Expanded(
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            child: Builder(
              builder:
                  (anchor) => DesktopTappable(
                    onPress: () => _choose(anchor),
                    child: Container(
                      height: 42,
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Flexible(
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                label,
                                style: TextStyle(
                                  color: context.chessColors.foreground,
                                  fontWeight: FontWeight.w600,
                                  fontSize: 15,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 5),
                          Icon(
                            FIcons.chevronDown,
                            size: 16,
                            color: context.chessColors.accent,
                          ),
                        ],
                      ),
                    ),
                  ),
            ),
          ),
        ),
        if (selection.filter == EventDirectoryFilter.chesscom) ...[
          const SizedBox(width: 4),
          _SeriesFilter(
            series: selection.series,
            compact: compact,
            onChanged: onSeries,
          ),
        ],
        if (month != null) ...[const SizedBox(width: 6), month],
        if (onGlobe case final onGlobe?)
          PhoneEventButton(
            label: globe ? 'Back to the list' : 'See them on the globe',
            icon: Icon(
              FIcons.globe,
              color: globe ? context.chessColors.accent : null,
            ),
            onPress: onGlobe,
          ),
      ],
    );
  }
}

/// Narrows Chess.com to one of its series.
class _SeriesFilter extends StatelessWidget {
  const _SeriesFilter({
    required this.series,
    required this.compact,
    required this.onChanged,
  });

  final String? series;
  final bool compact;
  final ValueChanged<String?> onChanged;

  Future<void> _choose(BuildContext context) async {
    final box = context.findRenderObject() as RenderBox;
    // The menu returns null when it is dismissed, so "All" is a value.
    const all = '';
    final chosen = await showDesktopContextMenu<String>(
      context: context,
      width: 230,
      position: box.localToGlobal(Offset(0, box.size.height)),
      entries: [
        for (final (id, label) in [
          (all, 'All series'),
          for (final entry in chesscomCompetitions.entries)
            (entry.key, entry.value),
        ])
          DesktopContextMenuItem(
            value: id,
            label: label,
            icon: id == (series ?? all) ? FIcons.check : FIcons.trophy,
          ),
      ],
    );
    if (context.mounted && chosen != null) {
      onChanged(chosen == all ? null : chosen);
    }
  }

  @override
  Widget build(BuildContext context) {
    final name = chesscomCompetitions[series];
    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: compact ? 136 : 230),
      child: Builder(
        builder:
            (anchor) => EventFilterButton(
              label: name ?? 'Series',
              semanticsLabel:
                  name == null
                      ? 'Filter events by series'
                      : 'Filter events by series, $name',
              active: series != null,
              compact: compact,
              onPress: () => _choose(anchor),
            ),
      ),
    );
  }
}

// Use the same ranking as the phone's Current list. A directory card can
// combine several sections, so match all their group IDs to local favorites.
List<EventCardData> _rankCurrent(WidgetRef ref, Iterable<EventCardData> cards) {
  final players = ref.watch(eventFavoritePlayersCacheProvider);
  final stars = <String, DateTime>{};
  if (cards.any((card) => card.groupIds.isNotEmpty)) {
    final favorites = ref.watch(favoriteEventsProvider).valueOrNull;
    if (favorites != null) {
      for (final favorite in favorites) {
        stars[favorite.eventId] = favorite.createdAt;
      }
    }
  }
  final broadcasts = Map<GroupEventCardModel, EventCardData>.identity();
  final calendar = <EventCardData>[];
  final liveIds = ref.watch(liveEventIdsProvider);
  for (final card in cards) {
    if (card.groupIds.isEmpty) {
      calendar.add(card);
      continue;
    }
    final id = card.groupIds.reduce((a, b) {
      final starred = stars[b];
      if (starred != null) {
        return stars[a] == null || starred.isAfter(stars[a]!) ? b : a;
      }
      if (stars.containsKey(a)) return a;
      return (players[b]?.count ?? 0) > (players[a]?.count ?? 0) ? b : a;
    });
    final event = GroupEventCardModel(
      id: id,
      title: card.title,
      dates: '',
      maxAvgElo: card.maxAvgElo,
      pinnedAt: card.pinnedAt,
      timeUntilStart: '',
      tourEventCategory:
          card.isLiveAmong(liveIds)
              ? TourEventCategory.live
              : TourEventCategory.ongoing,
      timeControl: '',
      startDate: _eventUtcDate(card.start),
      endDate: _eventUtcDate(card.end),
    );
    broadcasts[event] = card;
  }
  final ranked = ref
      .watch(tournamentSortingServiceProvider)
      .sortBasedOnFavorite(
        tours: broadcasts.keys.toList(),
        favorites: stars.keys.toList(),
        favoriteTimestamps: stars,
        eventFavoritePlayersMap: players,
        prioritizePins: true,
      );
  return [for (final event in ranked) broadcasts[event]!, ...calendar];
}

// Match the directory's UTC date fields. An event spanning two months
// belongs once, under the month it finishes in Past or starts in Upcoming.
// Events pinned by admins lead Upcoming in their own section, newest pin first.
Map<String, List<EventCardData>> _monthSections(
  EventPeriod period,
  Iterable<EventCardData> cards,
) {
  final past = period == EventPeriod.past;
  final dated = <DateTime, List<EventCardData>>{};
  final undated = <EventCardData>[];
  final pinned = <EventCardData>[];
  for (final card in cards) {
    if (!past && card.pinnedAt != null) {
      pinned.add(card);
      continue;
    }
    final start = card.start ?? card.startsAt;
    final raw = past ? card.end ?? start : start ?? card.end;
    final day = raw == null ? null : DateTime.tryParse(raw.split('T').first);
    if (day == null) {
      undated.add(card);
    } else {
      (dated[DateTime.utc(day.year, day.month)] ??= []).add(card);
    }
  }
  pinned.sort((a, b) => b.pinnedAt!.compareTo(a.pinnedAt!));
  final months = dated.keys.toList()..sort();
  final label = DateFormat.yMMMM('en_US');
  return {
    if (pinned.isNotEmpty) 'Pinned': pinned,
    for (final month in past ? months.reversed : months)
      label.format(month): dated[month]!,
    if (undated.isNotEmpty) 'Dates to be confirmed': undated,
  };
}

typedef _StoredDirectoryPages =
    ({
      EventDirectoryPage latest,
      EventDirectoryPage visible,
      List<EventDirectoryPage> more,
    });

// The edge answers an expired Current page at once while it reads a new
// one (web_worker/event_api_cache.js). A page this old came from that stale
// window: read it again soon, when the replacement is in place.
const _staleCurrentPageAge = Duration(seconds: 20);
const _staleCurrentPageRetry = Duration(seconds: 4);
const _staleCurrentPageRetries = 2;

@visibleForTesting
Duration currentDirectoryRefreshDelay(
  EventDirectoryPage page,
  DateTime? lastRead, {
  DateTime? now,
  bool staleRetry = false,
}) {
  const minute = Duration(minutes: 1);
  const minimum = Duration(seconds: 30);
  now ??= DateTime.now();
  final age = Duration(
    milliseconds: now.millisecondsSinceEpoch - page.timelineRenderedAt!,
  );
  if (age.isNegative || page.groups.values.every((cards) => cards.isEmpty)) {
    return minute;
  }
  if (staleRetry && age > _staleCurrentPageAge) return _staleCurrentPageRetry;
  final hasHints = page.groups.values.any(
    (cards) => cards.any((card) => card.openingGroupSize != null),
  );
  final due = (hasHints ? const Duration(seconds: 45) : minute) - age;
  // A retained page can refresh immediately on return. Space out actual
  // reads even if the server keeps returning an old timestamp.
  final elapsed = lastRead == null ? minimum : now.difference(lastRead);
  if (elapsed.isNegative) return minute;
  final wait = due > minimum - elapsed ? due : minimum - elapsed;
  return wait.isNegative ? Duration.zero : wait;
}

class _DirectoryResults extends HookConsumerWidget {
  const _DirectoryResults({
    super.key,
    required this.selection,
    required this.tabId,
    required this.compact,
    required this.preview,
    required this.byActivity,
    required this.onLive,
    required this.onClearDay,
    required this.onBrowseAll,
    required this.onClearSearch,
    required this.onPast,
    required this.now,
    required this.onPrevious,
    required this.onOpen,
    this.onSearch,
  });

  final String tabId;
  final EventDirectorySelection selection;
  final bool compact;
  final bool preview;
  final bool byActivity;
  final VoidCallback onLive;
  final VoidCallback onClearDay;
  final VoidCallback? onBrowseAll;
  final VoidCallback? onClearSearch;

  /// Opens the finished events, where a quiet list points to them.
  final VoidCallback? onPast;
  final DateTime now;
  final VoidCallback onPrevious;
  final void Function(EventCardData card, EventCardData? preview) onOpen;
  final VoidCallback? onSearch;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final provider = eventDirectoryPageProvider(selection);
    final first = ref.watch(provider);
    final scroll = useDesktopScrollController();
    final storage = PageStorage.maybeOf(context);
    final loading = useState(false);
    final failed = useState(false);

    // Keep the rows a visitor is reading stable, including the loaded pages
    // behind them. Adopt a new order when they scroll back to the top.
    final latest = first.valueOrNull;
    final currentTimeline =
        selection == defaultEventDirectory &&
        latest?.timelineRenderedAt != null;
    final storageKey = (tabId, selection.period, 'directoryPages');
    final saved = useMemoized(() {
      final value = storage?.readState(context, identifier: storageKey);
      return value is _StoredDirectoryPages && identical(value.latest, latest)
          ? value
          : null;
    });
    final more = useState<List<EventDirectoryPage>>(saved?.more ?? const []);
    final displayed = useRef(saved?.visible ?? latest);
    final atTop = useListenableSelector(
      currentTimeline ? scroll : null,
      () => scroll.hasClients && scroll.offset <= 0,
    );
    if (!currentTimeline || atTop || displayed.value == null) {
      displayed.value = latest;
    }
    final visible = displayed.value;
    useEffect(() {
      if (!preview && latest != null && visible != null) {
        storage?.writeState(context, (
          latest: latest,
          visible: visible,
          more: more.value,
        ), identifier: storageKey);
      }
      return null;
    }, [preview, latest, visible, more.value]);

    // While scrolled, a replacement or removed event must not inherit an old
    // opening hint. Keep the original address even if there is no match.
    void select(EventCardData card) {
      final group = card.groupIds.singleOrNull;
      if (latest == visible || latest == null || group == null) {
        onOpen(card, card);
        return;
      }
      final match =
          latest.groups.values
              .expand((cards) => cards)
              .where(
                (candidate) =>
                    candidate.slug == card.slug &&
                    candidate.edition == card.edition &&
                    candidate.groupIds.singleOrNull == group,
              )
              .singleOrNull;
      onOpen(card, match);
    }

    // Only the unfiltered Current page can carry verified opening hints.
    // Give its refresh a 15 s head start on expiry, also after a tab switch.
    final active = TickerMode.valuesOf(context).enabled;
    final lastRead = useRef<DateTime?>(null);
    final staleRetries = useRef(0);
    useEffect(() {
      if (first.isLoading) lastRead.value = DateTime.now();
      if (!currentTimeline ||
          preview ||
          !active ||
          first.isLoading ||
          loading.value) {
        return null;
      }
      Timer? timer;
      void schedule() {
        timer?.cancel();
        final staleRetry = staleRetries.value < _staleCurrentPageRetries;
        final wait =
            first.hasError
                ? const Duration(minutes: 1)
                : currentDirectoryRefreshDelay(
                  latest!,
                  lastRead.value,
                  staleRetry: staleRetry,
                );
        final retrying = staleRetry && wait == _staleCurrentPageRetry;
        timer = Timer(wait, () {
          if (!context.mounted || ref.read(provider).isLoading) return;
          if (retrying) staleRetries.value++;
          lastRead.value = DateTime.now();
          ref.invalidate(provider);
        });
      }

      // A hidden browser tab can stop drawing frames before a hook rebuilds.
      final lifecycle = AppLifecycleListener(
        onHide: () => timer?.cancel(),
        onShow: schedule,
      );
      if (WidgetsBinding.instance.lifecycleState
          case null ||
              AppLifecycleState.resumed ||
              AppLifecycleState.inactive) {
        schedule();
      }
      return () {
        lifecycle.dispose();
        timer?.cancel();
      };
    }, [currentTimeline, preview, active, first, loading.value]);

    // Keep the existing cadence for other filters and older servers.
    final lastTick = useRef(now);
    useEffect(() {
      if (currentTimeline ||
          preview ||
          !active ||
          selection.period == EventPeriod.past) {
        return null;
      }
      final changed = lastTick.value != now;
      lastTick.value = now;
      if (changed || DateTime.now().difference(now).inMinutes > 0) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!context.mounted ||
              loading.value ||
              !scroll.hasClients ||
              scroll.offset > 0 ||
              ref.read(provider).isLoading) {
            return;
          }
          if (more.value.isNotEmpty) more.value = [];
          ref.invalidate(provider);
        });
      }
      return null;
    }, [now, active, preview, currentTimeline]);
    final pages = [if (visible != null) visible, ...more.value];
    final next = pages.lastOrNull?.nextPage;
    Future<void> loadMore() async {
      if (preview || loading.value || next == null || next <= selection.page) {
        return;
      }
      loading.value = true;
      failed.value = false;
      try {
        final page = await ref.read(desktopEventsReaderProvider).directory((
          filter: selection.filter,
          period: selection.period,
          query: selection.query,
          date: selection.date,
          month: selection.month,
          page: next,
          series: selection.series,
          leaderboard: false,
          year: selection.year,
        ));
        if (!context.mounted) return;
        more.value = [...more.value, page];
      } catch (_) {
        if (context.mounted) failed.value = true;
      } finally {
        if (context.mounted) loading.value = false;
      }
    }

    final groups = <String, List<EventCardData>>{};
    final seen = <(String, String?)>{};
    for (final page in pages) {
      for (final entry in page.groups.entries) {
        for (final card in entry.value) {
          if (seen.add((card.slug, card.edition))) {
            (groups[entry.key] ??= []).add(card);
          }
        }
      }
    }
    final current = selection.period == EventPeriod.current;
    // The shared Live rule: the server's `live` or a live group id.
    final liveIds =
        current ? ref.watch(liveEventIdsProvider) : const <String>{};
    if (current && groups.isNotEmpty) {
      // A quiet Chess.com list continues with the next starts and the latest
      // results, after everything that is on now.
      final coming = <EventCardData>[], finished = <EventCardData>[];
      final cards = <EventCardData>[];
      for (final card in groups.values.expand((list) => list)) {
        (onPast == null || card.isLiveAmong(liveIds)
                ? cards
                : switch (card.state) {
                  'upcoming' => coming,
                  'past' => finished,
                  _ => cards,
                })
            .add(card);
      }
      final ordered = {
        if (byActivity)
          ...currentEventGroups(cards, now, liveEventIds: liveIds)
        else if (cards.isNotEmpty)
          EventPeriod.current.label: _rankCurrent(ref, cards),
        if (coming.isNotEmpty) 'Coming up': coming,
        if (finished.isNotEmpty) 'Latest results': finished,
      };
      groups
        ..clear()
        ..addAll(ordered);
    }
    if (!current && groups.isNotEmpty && selection.month == null) {
      final sections = _monthSections(
        selection.period,
        groups.values.expand((list) => list),
      );
      groups
        ..clear()
        ..addAll(sections);
    }
    final latestResults = groups.containsKey('Latest results');
    final showMore = next != null;
    final tools =
        compact &&
        onSearch != null &&
        !preview &&
        !PhoneWebActions.keyboardVisibleOf(context);
    void retry() => ref.invalidate(provider);
    final content = NotificationListener<ScrollUpdateNotification>(
      onNotification: (event) {
        if (event.depth == 0 &&
            event.metrics.axis == Axis.vertical &&
            event.metrics.extentAfter < 320 &&
            !failed.value &&
            showMore) {
          unawaited(loadMore());
        }
        return false;
      },
      child: LayoutBuilder(
        builder: (context, bounds) {
          // Wide pages span the pane and keep the cards on the page grid.
          final inset = compact ? 0.0 : PageInset.of(context);
          final gap = compact ? 9.0 : PageGrid.space4;
          final width = bounds.maxWidth - 2 * inset;
          // Posters as wide as they stay easy to read: four to a regular page,
          // and larger ones, five or more, past it.
          final minPoster = width > _kLargePosterWidth ? 320.0 : 264.0;
          final columns =
              compact ? 1 : math.max(1, (width + gap) ~/ (minPoster + gap));
          final posterWidth =
              columns == 1 ? null : (width - gap * (columns - 1)) / columns;
          Widget rows(List<EventCardData> cards, {bool spread = false}) {
            // The few left over share the whole line. One alone takes two
            // columns, or half of a wide page.
            final across = spread ? math.max(2, cards.length) : columns;
            final spreadWidth =
                !spread
                    ? null
                    : columns < 4
                    ? posterWidth! * 2 + gap
                    : (width - gap * (across - 1)) / across;
            return SliverList.builder(
              addAutomaticKeepAlives: false,
              itemCount: (cards.length / across).ceil(),
              itemBuilder:
                  (context, index) => Padding(
                    padding: EdgeInsets.only(bottom: gap),
                    child: IntrinsicHeight(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        spacing: gap,
                        children: [
                          for (final card in cards
                              .skip(index * across)
                              .take(across))
                            SizedBox(
                              width: spreadWidth ?? posterWidth ?? width,
                              child: EventDirectoryCard(
                                card: card,
                                live: card.isLiveAmong(liveIds),
                                compact: compact,
                                posterWidth: posterWidth,
                                spreadWidth: spreadWidth,
                                now: now,
                                onOpen: () => select(card),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
            );
          }

          // Whole rows of posters, then the few left over as wide cards that
          // share the last line, so none is left half empty. A list still
          // [growing] keeps them single: its next page fills the line.
          List<Widget> section(
            List<EventCardData> cards, {
            required bool growing,
          }) {
            final left = cards.length % columns;
            final spread = left > 0 && left * 2 <= columns && !growing;
            final whole = spread ? cards.length - left : cards.length;
            return [
              if (whole > 0) rows(cards.sublist(0, whole)),
              if (spread) rows(cards.sublist(whole), spread: true),
            ];
          }

          return CustomScrollView(
            key: PageStorageKey((tabId, selection, byActivity)),
            controller: scroll,
            physics: const DesktopScrollPhysics(),
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            slivers: [
              SliverPadding(
                padding: EdgeInsets.symmetric(horizontal: inset),
                sliver: SliverMainAxisGroup(
                  slivers: [
                    if (selection.date case final day?)
                      SliverToBoxAdapter(
                        child: Align(
                          alignment: AlignmentDirectional.centerStart,
                          child: _directoryPill(
                            label: 'Clear ${_eventDate(day)}',
                            icon: FIcons.x,
                            onPress: onClearDay,
                          ),
                        ),
                      ),
                    if (selection.year case final year?)
                      SliverPadding(
                        padding: const EdgeInsets.only(bottom: PageGrid.space2),
                        sliver: SliverToBoxAdapter(
                          child: Align(
                            alignment: AlignmentDirectional.centerStart,
                            child: _directoryPill(
                              label: 'Clear $year',
                              icon: FIcons.x,
                              onPress: onClearDay,
                            ),
                          ),
                        ),
                      ),
                    if (selection.page > 0)
                      SliverToBoxAdapter(
                        child: Align(
                          alignment: AlignmentDirectional.centerStart,
                          child: _directoryPill(
                            label: 'Previous',
                            icon: FIcons.chevronUp,
                            onPress: onPrevious,
                          ),
                        ),
                      ),
                    if (first.hasError && !first.hasValue && !first.isLoading)
                      SliverFillRemaining(
                        hasScrollBody: false,
                        child: _EventsMessage(
                          'Couldn’t load ${selection.filter.label}',
                          onRetry: retry,
                          action:
                              onBrowseAll == null
                                  ? null
                                  : DesktopDialogButton(
                                    icon: FIcons.globe,
                                    label: 'Browse All Events',
                                    onPress: onBrowseAll,
                                  ),
                        ),
                      )
                    else if (pages.isEmpty)
                      SliverFillRemaining(
                        child: _DirectoryLoading(
                          compact: compact,
                          columns: columns,
                          posterWidth: posterWidth,
                          gap: gap,
                        ),
                      )
                    else if (groups.isEmpty)
                      SliverFillRemaining(
                        hasScrollBody: false,
                        child: _EventsMessage(
                          onPast != null &&
                                  selection.period == EventPeriod.upcoming &&
                                  selection.query.isEmpty
                              ? 'No upcoming Chess.com events are announced yet.'
                              : 'No events match these filters.',
                          action:
                              onClearSearch != null
                                  ? DesktopDialogButton(
                                    icon: FIcons.x,
                                    label: 'Clear search',
                                    onPress: onClearSearch,
                                  )
                                  : onPast != null &&
                                      selection.period != EventPeriod.past
                                  ? DesktopDialogButton(
                                    icon: FIcons.trophy,
                                    label: 'See past events',
                                    onPress: onPast,
                                  )
                                  : null,
                        ),
                      ),
                    for (final MapEntry(:key, :value) in groups.entries) ...[
                      if (key != selection.period.label)
                        SliverToBoxAdapter(
                          child: Padding(
                            padding: EdgeInsets.fromLTRB(
                              compact ? 2 : 0,
                              compact ? 7 : PageGrid.space2,
                              compact ? 2 : 0,
                              compact ? 10 : PageGrid.space3,
                            ),
                            child: Text(
                              key,
                              style:
                                  compact
                                      ? TextStyle(
                                        fontSize: 15,
                                        fontWeight: FontWeight.w600,
                                        color: context.chessColors.foreground,
                                      )
                                      : PageTitleRow.sectionStyle.copyWith(
                                        color: context.chessColors.foreground,
                                      ),
                            ),
                          ),
                        ),
                      ...section(
                        value,
                        growing: showMore && key == groups.keys.last,
                      ),
                    ],
                    if (latestResults)
                      SliverToBoxAdapter(
                        child: Center(
                          child: _directoryPill(
                            label: 'All past events',
                            icon: FIcons.arrowRight,
                            onPress: onPast,
                          ),
                        ),
                      ),
                    if (showMore)
                      SliverToBoxAdapter(
                        child: Center(
                          child: _directoryPill(
                            label:
                                loading.value
                                    ? 'Loading…'
                                    : failed.value
                                    ? 'Retry loading events'
                                    : 'Load more',
                            icon: FIcons.chevronDown,
                            busy: loading.value,
                            onPress: loading.value ? null : loadMore,
                          ),
                        ),
                      ),
                    SliverToBoxAdapter(
                      child: SizedBox(
                        height:
                            tools
                                ? (current ? 136 : 74)
                                : compact
                                ? 18
                                : PageGrid.space6,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
    if (!compact) return content;
    return _PhoneDirectoryFrame(
      page: (tabId, selection, byActivity),
      onSearch: tools ? onSearch : null,
      live: current && (groups.isNotEmpty || byActivity) ? byActivity : null,
      onLive: onLive,
      child: content,
    );
  }
}

/// The outline of the list that is coming: a heading and the first cards, so
/// the page never opens on an empty screen.
class _DirectoryLoading extends StatelessWidget {
  const _DirectoryLoading({
    required this.compact,
    required this.columns,
    required this.posterWidth,
    required this.gap,
  });

  final bool compact;
  final int columns;
  final double? posterWidth;
  final double gap;

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Loading events',
    child: ExcludeSemantics(
      child: SingleChildScrollView(
        physics: const NeverScrollableScrollPhysics(),
        child: Skeletonizer(
          effect: ShimmerEffect(
            baseColor: context.chessColors.hover,
            highlightColor: context.chessColors.raised,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: EdgeInsets.fromLTRB(
                  compact ? 2 : 0,
                  compact ? 9 : PageGrid.space3,
                  0,
                  compact ? 12 : PageGrid.space4,
                ),
                child: const Bone(width: 128, height: 16, uniRadius: 4),
              ),
              for (var row = 0; row < (columns == 1 ? 8 : 4); row++)
                Padding(
                  padding: EdgeInsets.only(bottom: gap),
                  child: Row(
                    spacing: gap,
                    children: [
                      for (var column = 0; column < columns; column++)
                        Expanded(
                          child: EventDirectoryCardPending(
                            compact: compact,
                            posterWidth: posterWidth,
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
  );
}

/// A phone list with its floating Live first ([live], null without one) and
/// search buttons.
class _PhoneDirectoryFrame extends StatelessWidget {
  const _PhoneDirectoryFrame({
    required this.page,
    required this.child,
    required this.onSearch,
    this.live,
    this.onLive,
  });

  final Object page;
  final Widget child;
  final VoidCallback? onSearch;
  final bool? live;
  final VoidCallback? onLive;

  @override
  Widget build(BuildContext context) {
    final tools =
        onSearch != null && !PhoneWebActions.keyboardVisibleOf(context);
    return PhoneScrollScope(
      enabled: tools,
      page: page,
      child: Stack(
        fit: StackFit.expand,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: PageGrid.compactGutter,
            ),
            child: child,
          ),
          if (tools)
            PositionedDirectional(
              end: PageGrid.compactGutter,
              bottom: 10,
              child: PhoneFloatingActions(
                child: Flex(
                  direction:
                      MediaQuery.sizeOf(context).height < 500
                          ? Axis.horizontal
                          : Axis.vertical,
                  mainAxisSize: MainAxisSize.min,
                  spacing: 10,
                  children: [
                    if (live case final live?)
                      PhoneGlassButton(
                        label: live ? 'Turn off Live first' : 'Live first',
                        liveFirst: live,
                        disc: 50,
                        onPress: onLive!,
                      ),
                    PhoneGlassButton(
                      label: 'Search events',
                      onPress: onSearch!,
                      disc: 50,
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// The app's toolbar pill, reachable and pressable from the keyboard (Enter
/// and Space) and announced as a button with a tap action.
Widget _directoryPill({
  required String label,
  required IconData icon,
  required VoidCallback? onPress,
  String? semanticsLabel,
  bool busy = false,
}) => Semantics(
  container: true,
  button: true,
  enabled: onPress != null,
  label: semanticsLabel ?? label,
  onTap: onPress,
  excludeSemantics: true,
  child: DesktopKeyboardAction(
    focusRingRadius: 8,
    onPress: onPress,
    child: DesktopToolbarPillButton(
      label: label,
      icon: icon,
      busy: busy,
      height: _kDirectoryControlHeight,
      onPress: onPress,
    ),
  ),
);

/// The header controls share the app's segmented-tab height (Home's too).
const double _kDirectoryControlHeight = 38;

/// Past this content width the posters get larger.
const double _kLargePosterWidth = 1320;
