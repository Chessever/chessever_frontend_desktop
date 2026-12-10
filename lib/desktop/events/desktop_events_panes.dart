import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:forui/forui.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:chessever/desktop/events/desktop_events.dart';
import 'package:chessever/desktop/panes/tournament_detail_pane.dart';
import 'package:chessever/desktop/services/desktop_web_navigation.dart';
import 'package:chessever/desktop/state/active_tournament.dart';
import 'package:chessever/desktop/state/desktop_tabs.dart';
import 'package:chessever/desktop/state/combined_tournament.dart';
import 'package:chessever/desktop/widgets/desktop_dialog.dart';
import 'package:chessever/desktop/widgets/desktop_dialog_button.dart';
import 'package:chessever/desktop/widgets/desktop_segmented_tabs.dart';
import 'package:chessever/desktop/widgets/desktop_toast.dart';
import 'package:chessever/desktop/widgets/desktop_team_standings_view.dart';
import 'package:chessever/repository/supabase/group_broadcast/group_broadcast.dart';
import 'package:chessever/repository/supabase/group_broadcast/group_tour_repository.dart';
import 'package:chessever/screens/group_event/model/tour_event_card_model.dart';
import 'package:chessever/screens/tour_detail/games_tour/providers/games_app_bar_provider.dart';
import 'package:chessever/screens/tour_detail/provider/tour_detail_mode_provider.dart';
import 'package:chessever/screens/tour_detail/provider/tour_detail_screen_provider.dart';
import 'package:chessever/theme/app_theme.dart';

class DesktopEventsPane extends HookConsumerWidget {
  const DesktopEventsPane({super.key, required this.tabId});
  final String tabId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selection =
        ref.watch(
          eventDirectoryByTabProvider.select((values) => values[tabId]),
        ) ??
        defaultEventDirectory;
    final page = ref.watch(eventDirectoryPageProvider(selection));
    final search = useTextEditingController(text: selection.query);
    final pendingSearch = useRef<Timer?>(null);
    final scroll = useScrollController();
    useEffect(() => () => pendingSearch.value?.cancel(), const []);
    useEffect(() {
      pendingSearch.value?.cancel();
      if (search.text.trim() != selection.query) search.text = selection.query;
      return null;
    }, [selection]);

    void change({
      EventDirectoryFilter? filter,
      bool? past,
      String? date,
      bool clearDate = false,
      int page = 0,
    }) {
      pendingSearch.value?.cancel();
      final next = (
        filter: filter ?? selection.filter,
        past: past ?? selection.past,
        query: String.fromCharCodes(search.text.trim().runes.take(100)),
        date: clearDate ? null : date ?? selection.date,
        page: page,
      );
      if (selection == next) return;
      ref
          .read(eventDirectoryByTabProvider.notifier)
          .update((values) => {...values, tabId: next});
      if (scroll.hasClients) scroll.jumpTo(0);
    }

    final today = DateTime.now().toUtc().toIso8601String().substring(0, 10);
    void selectDate(String? date) {
      change(
        date: date,
        clearDate: date == null,
        past: date == null ? selection.past : date.compareTo(today) < 0,
      );
    }

    void open(EventCardData card) {
      openEventLocation(ProviderScope.containerOf(context, listen: false), (
        slug: card.slug,
        section: null,
        edition: card.edition,
        tour: null,
        round: null,
        coverage: null,
        combined: false,
      ));
    }

    return ColoredBox(
      color: kBackgroundColor,
      child: FTheme(
        data: FThemes.zinc.dark,
        child: LayoutBuilder(
          builder: (context, bounds) {
            final showCalendar = bounds.maxWidth >= 860;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 18, 20, 8),
                  child: Wrap(
                    spacing: 12,
                    runSpacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      DesktopSegmentedTabs(
                        tabs: [
                          for (final filter in EventDirectoryFilter.values)
                            DesktopSegmentedTab(
                              value: filter,
                              label: filter.label,
                            ),
                        ],
                        selected: selection.filter,
                        onChanged: (filter) => change(filter: filter),
                        wrap: true,
                      ),
                      DesktopSegmentedTabs(
                        tabs: const [
                          DesktopSegmentedTab(
                            value: false,
                            label: 'Live and upcoming',
                          ),
                          DesktopSegmentedTab(value: true, label: 'Past'),
                        ],
                        selected: selection.past,
                        onChanged: (past) => change(past: past),
                        wrap: true,
                      ),
                      SizedBox(
                        width: 225,
                        child: FTextField(
                          controller: search,
                          hint: 'Search events',
                          maxLength: 100,
                          onChange: (_) {
                            pendingSearch.value?.cancel();
                            if (search.value.composing.isCollapsed) {
                              pendingSearch.value = Timer(
                                const Duration(milliseconds: 300),
                                change,
                              );
                            }
                          },
                          onSubmit: (_) => change(),
                        ),
                      ),
                      if (!showCalendar) ...[
                        DesktopDialogButton(
                          label: selection.date ?? 'Choose date',
                          onPress:
                              () => showDesktopDialog<void>(
                                context,
                                width: 300,
                                builder:
                                    (dialogContext) => FDialog(
                                      title: const Text('Event date'),
                                      actions: const [],
                                      body: _EventCalendar(
                                        date: selection.date,
                                        today: today,
                                        onChanged: (date) {
                                          Navigator.of(dialogContext).pop();
                                          if (context.mounted) selectDate(date);
                                        },
                                      ),
                                    ),
                              ),
                        ),
                        const _ChessComEventsButton(),
                      ],
                    ],
                  ),
                ),
                Expanded(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: page.when(
                          loading: () => const _EventsLoading(),
                          error:
                              (_, _) => _EventsMessage(
                                'Events could not be loaded.',
                                onRetry:
                                    () => ref.invalidate(
                                      eventDirectoryPageProvider(selection),
                                    ),
                              ),
                          data:
                              (data) => _EventDirectoryResults(
                                key: ValueKey(selection),
                                selection: selection,
                                initialPage: data,
                                scroll: scroll,
                                onPrevious:
                                    () => change(page: selection.page - 1),
                                onOpen: open,
                              ),
                        ),
                      ),
                      if (showCalendar)
                        SizedBox(
                          width: 285,
                          child: SingleChildScrollView(
                            padding: const EdgeInsets.fromLTRB(0, 12, 20, 24),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                _EventCalendar(
                                  date: selection.date,
                                  today: today,
                                  onChanged: selectDate,
                                ),
                                const SizedBox(height: 8),
                                const _ChessComEventsButton(),
                              ],
                            ),
                          ),
                        ),
                    ],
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

class _EventDirectoryResults extends HookConsumerWidget {
  const _EventDirectoryResults({
    super.key,
    required this.selection,
    required this.initialPage,
    required this.scroll,
    required this.onPrevious,
    required this.onOpen,
  });

  final EventDirectorySelection selection;
  final EventDirectoryPage initialPage;
  final ScrollController scroll;
  final VoidCallback onPrevious;
  final ValueChanged<EventCardData> onOpen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final more = useState<List<EventDirectoryPage>>([]);
    final loading = useState(false);
    final failed = useState(false);
    final next = (more.value.lastOrNull ?? initialPage).nextPage;

    Future<void> loadMore() async {
      final requestPage = (more.value.lastOrNull ?? initialPage).nextPage;
      if (loading.value || requestPage == null) return;
      loading.value = true;
      failed.value = false;
      try {
        final page = await ref.read(desktopEventsReaderProvider).directory((
          filter: selection.filter,
          past: selection.past,
          query: selection.query,
          date: selection.date,
          page: requestPage,
        ));
        if (context.mounted) more.value = [...more.value, page];
      } catch (_) {
        if (context.mounted) failed.value = true;
      } finally {
        if (context.mounted) loading.value = false;
      }
    }

    final groups = <String, List<EventCardData>>{};
    final seen = <String>{};
    for (final page in [initialPage, ...more.value]) {
      for (final group in page.groups.entries) {
        groups
            .putIfAbsent(group.key, () => [])
            .addAll(group.value.where((card) => seen.add(card.slug)));
      }
    }

    return NotificationListener<ScrollUpdateNotification>(
      onNotification: (notification) {
        if (notification.depth == 0 &&
            notification.metrics.extentAfter < 200 &&
            !failed.value &&
            !loading.value &&
            next != null) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (context.mounted && !failed.value) unawaited(loadMore());
          });
        }
        return false;
      },
      child: ListView(
        controller: scroll,
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
        children: [
          if (groups.values.every((group) => group.isEmpty))
            const _EventsMessage('No events match these filters.'),
          for (final MapEntry(:key, :value) in groups.entries)
            if (value.isNotEmpty) ...[
              const Divider(color: kDividerColor),
              Padding(
                padding: const EdgeInsets.only(top: 10, bottom: 12),
                child: Text(key, style: Theme.of(context).textTheme.titleLarge),
              ),
              LayoutBuilder(
                builder: (context, bounds) {
                  const gap = 10.0;
                  final width =
                      bounds.maxWidth >= 520
                          ? (bounds.maxWidth - gap) / 2
                          : bounds.maxWidth;
                  return Wrap(
                    spacing: gap,
                    runSpacing: gap,
                    children: [
                      for (final card in value)
                        SizedBox(
                          width: width,
                          child: _DirectoryCard(
                            card: card,
                            onOpen: () => onOpen(card),
                          ),
                        ),
                    ],
                  );
                },
              ),
              const SizedBox(height: 16),
            ],
          Wrap(
            spacing: 8,
            children: [
              if (selection.page > 0)
                DesktopDialogButton(
                  label: 'Previous page',
                  onPress: onPrevious,
                ),
              if (next != null)
                DesktopDialogButton(
                  label:
                      loading.value
                          ? 'Loading events…'
                          : failed.value
                          ? 'Retry loading events'
                          : 'Load more',
                  onPress: loading.value ? null : loadMore,
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _EventCalendar extends HookWidget {
  const _EventCalendar({
    required this.date,
    required this.today,
    required this.onChanged,
  });

  final String? date;
  final String today;
  final ValueChanged<String?> onChanged;

  @override
  Widget build(BuildContext context) {
    final value = date == null ? null : DateTime.tryParse(date!);
    final controller = useMemoized(
      () => FCalendarController.date(initialSelection: value),
      [date],
    );
    useEffect(() => controller.dispose, [controller]);
    return Column(
      children: [
        FCalendar(
          key: ValueKey(date),
          controller: controller,
          initialMonth: value,
          today: DateTime.parse(today),
          start: DateTime(1000),
          end: DateTime(10000),
          onPress: (day) {
            final selected = DateFormat('yyyy-MM-dd').format(day);
            onChanged(selected == date ? null : selected);
          },
        ),
        Wrap(
          spacing: 6,
          children: [
            DesktopDialogButton(
              label: 'Today',
              onPress: () => onChanged(today),
            ),
            if (date != null)
              DesktopDialogButton(
                label: 'Clear date',
                onPress: () => onChanged(null),
              ),
          ],
        ),
      ],
    );
  }
}

class _ChessComEventsButton extends StatelessWidget {
  const _ChessComEventsButton();

  @override
  Widget build(BuildContext context) => DesktopDialogButton(
    label: 'Chess.com events',
    onPress: () => launchUrl(Uri.https('chessever.com', '/events/chesscom')),
  );
}

String _eventDate(String? value) {
  final date = DateTime.tryParse(value ?? '');
  if (date == null) return value ?? '';
  return DateFormat(
    value!.contains('T') && !value.endsWith('T00:00:00.000Z')
        ? 'MMM d, y · HH:mm \'UTC\''
        : 'MMM d, y',
  ).format(date);
}

String _eventDates(EventCardData card) => [
  if (card.start != null) _eventDate(card.start),
  if (card.end != null &&
      card.start?.split('T').first != card.end?.split('T').first)
    _eventDate(card.end),
].join(' – ');

class _DirectoryCard extends StatelessWidget {
  const _DirectoryCard({required this.card, required this.onOpen});
  final EventCardData card;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) => DesktopDialogButton(
    label: card.title,
    fillWidth: true,
    onPress: onOpen,
    child: Align(
      alignment: Alignment.centerLeft,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(card.title, style: const TextStyle(fontWeight: FontWeight.w600)),
          if (_eventDates(card).isNotEmpty)
            Text(
              _eventDates(card),
              style: const TextStyle(color: kWhiteColor70),
            ),
          if (card.location case final location? when location.isNotEmpty)
            Text(location, style: const TextStyle(color: kWhiteColor70)),
        ],
      ),
    ),
  );
}

class DesktopEventDetailPane extends ConsumerWidget {
  const DesktopEventDetailPane({super.key, required this.tabId});
  final String tabId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final location = ref.watch(
      eventLocationByTabProvider.select((values) => values[tabId]),
    );
    if (location == null) return const _EventsMessage('Event not found.');
    final request = (
      slug: location.slug,
      section: location.section,
      edition: location.edition,
      tour: location.tour,
      round: location.round,
      coverage: location.coverage == 'board-prizes' ? 'board-prizes' : null,
    );
    return ref
        .watch(eventDetailsProvider(request))
        .when(
          loading: () => const _EventsLoading(),
          error:
              (_, _) => _EventsMessage(
                'This event could not be loaded.',
                onRetry: () => ref.invalidate(eventDetailsProvider(request)),
              ),
          data:
              (details) =>
                  details == null
                      ? const _EventsMessage('Event not found.')
                      : _EventPage(
                        tabId: tabId,
                        location: location,
                        details: details,
                      ),
        );
  }
}

class _EventPage extends HookConsumerWidget {
  const _EventPage({
    required this.tabId,
    required this.location,
    required this.details,
  });

  final String tabId;
  final EventLocation location;
  final EventDetails details;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final section =
        details.sections.contains(location.section)
            ? location.section!
            : details.initialSection;
    final edition = details.edition;
    final tour = details.tour;
    final card = details.card;
    final isGames = section == EventSection.games;
    final normalized = (
      slug: card.slug,
      section: isGames || location.section != null ? section : null,
      edition: location.edition == null ? null : edition,
      tour: location.tour == null ? null : tour,
      round:
          isGames
              ? (details.rounds
                      .where(
                        (round) =>
                            round['id'] == location.round ||
                            round['slug'] == location.round,
                      )
                      .firstOrNull?['id']
                  as String?)
              : null,
      coverage:
          isGames && details.coverage.contains(location.coverage)
              ? location.coverage
              : null,
      combined: isGames && location.combined && details.canCombine,
    );

    void navigate(EventLocation next) {
      ref
          .read(eventLocationByTabProvider.notifier)
          .update((values) => {...values, tabId: next});
    }

    useEffect(() {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!context.mounted ||
            ref.read(eventLocationByTabProvider)[tabId] != location) {
          return;
        }
        ref.read(desktopTabsProvider.notifier).rename(tabId, title: card.title);
        if (normalized != location) {
          ref.read(eventCanonicalizationProvider.notifier).state = (
            tabId: tabId,
            from: eventLocationUri(location).toString(),
            to: eventLocationUri(normalized).toString(),
          );
          navigate(normalized);
        }
      });
      return null;
    }, [location, normalized, card.title]);

    final image = Uri.tryParse(card.image ?? '');
    final artwork =
        image == null || card.image == null
            ? null
            : Uri.https('chessever.com').resolveUri(image);
    return ColoredBox(
      color: kBackgroundColor,
      child: FTheme(
        data: FThemes.zinc.dark,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
              child: Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  DesktopDialogButton(
                    label: '← Events',
                    onPress:
                        () => ref
                            .read(desktopTabsProvider.notifier)
                            .open(TabKind.events),
                  ),
                  DesktopDialogButton(
                    label: 'Copy event link',
                    icon: Icons.link,
                    onPress: () async {
                      final link = Uri.https(
                        'chessever.com',
                      ).resolveUri(eventLocationUri(normalized));
                      await Clipboard.setData(
                        ClipboardData(text: link.toString()),
                      );
                      if (context.mounted) {
                        showDesktopToast(context, 'Event link copied.');
                      }
                    },
                  ),
                ],
              ),
            ),
            Container(
              margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                border: Border.all(color: kDividerColor),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Row(
                children: [
                  if (artwork?.scheme == 'https') ...[
                    ClipRRect(
                      borderRadius: BorderRadius.circular(6),
                      child: Image.network(
                        artwork.toString(),
                        width: 96,
                        height: 56,
                        cacheWidth: 288,
                        cacheHeight: 168,
                        fit: BoxFit.cover,
                        errorBuilder: (_, _, _) => const SizedBox.shrink(),
                      ),
                    ),
                    const SizedBox(width: 12),
                  ],
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          card.title,
                          style: Theme.of(context).textTheme.headlineSmall,
                        ),
                        if (_eventDates(card).isNotEmpty)
                          Text(_eventDates(card)),
                        if (card.location case final venue?
                            when venue.isNotEmpty)
                          Text(venue),
                        if (card.state == 'live')
                          const Text(
                            'Live',
                            style: TextStyle(color: kPrimaryColor),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              child: Wrap(
                spacing: 10,
                runSpacing: 6,
                children: [
                  DesktopSegmentedTabs(
                    tabs: [
                      for (final item in details.sections)
                        DesktopSegmentedTab(
                          value: item,
                          label: _capitalized(item.name),
                        ),
                    ],
                    selected: section,
                    onChanged:
                        (next) =>
                            navigate(selectEventSection(normalized, next)),
                    wrap: true,
                  ),
                  if (details.editions.isNotEmpty &&
                      const {
                        EventSection.games,
                        EventSection.results,
                        EventSection.schedule,
                      }.contains(section))
                    _EventOption(
                      label: 'Edition',
                      items: details.editions,
                      selection: edition,
                      onChange:
                          (id) => navigate((
                            slug: card.slug,
                            section: section,
                            edition: id,
                            tour: null,
                            round: null,
                            coverage: null,
                            combined: false,
                          )),
                    ),
                  if (isGames &&
                      details.rounds.isNotEmpty &&
                      !normalized.combined)
                    _EventOption(
                      label: 'Round',
                      items: [
                        {'id': '', 'title': 'All rounds'},
                        ...details.rounds,
                      ],
                      selection: normalized.round ?? '',
                      onChange:
                          (round) => navigate((
                            slug: card.slug,
                            section: section,
                            edition: normalized.edition,
                            tour: normalized.tour,
                            round: round.isEmpty ? null : round,
                            coverage: normalized.coverage,
                            combined: false,
                          )),
                    ),
                  if (isGames && details.canCombine)
                    DesktopSegmentedTabs(
                      tabs: const [
                        DesktopSegmentedTab(
                          value: false,
                          label: 'Selected section',
                        ),
                        DesktopSegmentedTab(value: true, label: 'Combined'),
                      ],
                      selected: normalized.combined,
                      wrap: true,
                      onChanged:
                          (combined) => navigate((
                            slug: card.slug,
                            section: section,
                            edition: normalized.edition,
                            tour: normalized.tour,
                            round: null,
                            coverage: null,
                            combined: combined,
                          )),
                    ),
                  if (details.tours.length > 1 &&
                      const {
                        EventSection.games,
                        EventSection.results,
                        EventSection.schedule,
                      }.contains(section))
                    _EventOption(
                      label: 'Section',
                      items: details.tours,
                      selection: tour,
                      onChange:
                          (id) => navigate((
                            slug: card.slug,
                            section: section,
                            edition: edition,
                            tour: id,
                            round: null,
                            coverage: normalized.coverage,
                            combined: false,
                          )),
                    ),
                ],
              ),
            ),
            if (isGames && details.coverage.isNotEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: DesktopSegmentedTabs(
                  tabs: [
                    const DesktopSegmentedTab(
                      value: 'games',
                      label: 'Round games',
                    ),
                    for (final tab in details.coverage)
                      DesktopSegmentedTab(
                        value: tab,
                        label:
                            tab == 'board-prizes'
                                ? 'Board Prizes'
                                : _capitalized(tab),
                      ),
                  ],
                  selected: normalized.coverage ?? 'games',
                  onChanged:
                      (tab) => navigate((
                        slug: card.slug,
                        section: section,
                        edition: edition,
                        tour: normalized.tour,
                        round: normalized.round,
                        coverage: tab == 'games' ? null : tab,
                        combined: normalized.combined,
                      )),
                  wrap: true,
                ),
              ),
            Expanded(
              child:
                  normalized.coverage == 'board-prizes'
                      ? _EventBoardPrizes(snapshot: details.boardPrizes)
                      : isGames && tour != null
                      ? _EventGames(
                        tabId: tabId,
                        tour: tour,
                        location: normalized,
                        onRound:
                            (id) => navigate((
                              slug: card.slug,
                              section: section,
                              edition: edition,
                              tour: normalized.tour,
                              round: id,
                              coverage: normalized.coverage,
                              combined: normalized.combined,
                            )),
                      )
                      : _EventEntries(
                        entries: details.entries,
                        section: section,
                        onRound:
                            (round) => navigate((
                              slug: card.slug,
                              section: EventSection.games,
                              edition: edition,
                              tour: tour,
                              round: round,
                              coverage: null,
                              combined: false,
                            )),
                      ),
            ),
          ],
        ),
      ),
    );
  }
}

String _capitalized(String value) =>
    '${value[0].toUpperCase()}${value.substring(1)}';

class _EventOption extends StatelessWidget {
  const _EventOption({
    required this.label,
    required this.items,
    required this.selection,
    required this.onChange,
  });
  final String label;
  final List<Map<String, dynamic>> items;
  final String? selection;
  final ValueChanged<String> onChange;

  @override
  Widget build(BuildContext context) {
    final counts = <String, int>{};
    final options = <String, String>{};
    for (final item in items) {
      final title = item['title'] as String;
      final count = counts.update(
        title,
        (value) => value + 1,
        ifAbsent: () => 1,
      );
      options[count == 1 ? title : '$title ($count)'] = item['id'] as String;
    }
    return SizedBox(
      width: 195,
      child: FSelect<String>(
        key: ValueKey((label, selection)),
        label: Text(label),
        initialValue: selection,
        items: options,
        onChange: (value) {
          if (value != null && value != selection) onChange(value);
        },
      ),
    );
  }
}

final _eventBroadcastProvider = FutureProvider.autoDispose
    .family<GroupBroadcast, String>(
      (ref, tour) => ref
          .watch(groupBroadcastRepositoryProvider)
          .getGroupBroadcastById(tour)
          .timeout(const Duration(seconds: 10)),
    );

class _EventGames extends HookConsumerWidget {
  const _EventGames({
    required this.tabId,
    required this.tour,
    required this.location,
    required this.onRound,
  });
  final String tabId;
  final String tour;
  final EventLocation location;
  final ValueChanged<String> onRound;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final broadcast = ref.watch(_eventBroadcastProvider(tour));
    final group = broadcast.valueOrNull;
    final ownEvent = ref.watch(tournamentForTabProvider(tabId));
    final active = ref.watch(
      desktopTabsProvider.select((state) => state.activeId == tabId),
    );
    final selectedGroup = ref.watch(
      selectedBroadcastModelProvider.select((value) => value?.id),
    );
    final detail = ref.watch(tourDetailScreenProvider).valueOrNull;
    final matchingTour =
        selectedGroup == group?.id && detail?.aboutTourModel.id == tour;
    final segment = switch (location.coverage) {
      'standings' ||
      'players' ||
      'board-prizes' => TournamentDetailSegment.standings,
      'bracket' => TournamentDetailSegment.bracket,
      'about' => TournamentDetailSegment.about,
      _ => TournamentDetailSegment.games,
    };
    final ready = useState<EventLocation?>(null);
    useEffect(
      () {
        if (!active || group == null) return null;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!context.mounted ||
              ref.read(desktopTabsProvider).activeId != tabId) {
            return;
          }
          ref
              .read(tournamentDetailSegmentByTabIdProvider(tabId).notifier)
              .state = segment;
          if (ownEvent?.id != group.id) {
            ref
                .read(tournamentByTabIdProvider.notifier)
                .update(
                  (values) => {
                    ...values,
                    tabId: GroupEventCardModel.fromGroupBroadcast(
                      group,
                      const [],
                    ),
                  },
                );
          }
          if (selectedGroup != group.id) {
            ref.read(selectedBroadcastModelProvider.notifier).state = group;
            return;
          }
          if (!matchingTour &&
              detail?.tours.any((item) => item.tour.id == tour) == true) {
            unawaited(
              ref.read(tourDetailScreenProvider.notifier).updateSelection(tour),
            );
            return;
          }
          if (matchingTour) {
            final selected = ref
                .read(combinedTournamentSelectionProvider)
                .contains(group.id);
            if (selected != location.combined) {
              unawaited(
                ref
                    .read(combinedTournamentSelectionProvider.notifier)
                    .select(group.id, location.combined),
              );
            }
            if (segment == TournamentDetailSegment.standings) {
              ref.read(teamStandingsModeByTabIdProvider(tabId).notifier).state =
                  location.coverage == 'players'
                      ? DesktopTeamStandingsMode.players
                      : DesktopTeamStandingsMode.teams;
            }
            final round = location.round;
            final pending = ref.read(userSelectedRoundProvider);
            if (round != pending?.id) {
              ref.read(userSelectedRoundProvider.notifier).state =
                  round == null ? null : (id: round, userSelected: true);
            }
            if (ready.value != location) {
              ready.value = location;
            }
          }
        });
        return null;
      },
      [
        active,
        group?.id,
        ownEvent?.id,
        selectedGroup,
        detail,
        matchingTour,
        location,
        segment,
      ],
    );

    ref.listen(userSelectedRoundProvider, (_, next) {
      if (active &&
          matchingTour &&
          ready.value == location &&
          next != null &&
          next.userSelected &&
          next.id != location.round) {
        onRound(next.id);
      }
    });
    return broadcast.when(
      loading: () => const _EventsLoading(),
      error:
          (_, _) => _EventsMessage(
            'Game coverage could not be loaded.',
            onRetry: () => ref.invalidate(_eventBroadcastProvider(tour)),
          ),
      data:
          (_) =>
              matchingTour && ready.value == location
                  ? TournamentDetailPane(
                    key: ValueKey((tour, segment)),
                    tabId: tabId,
                    embedded: true,
                    initialRoundId: location.round,
                  )
                  : _EventCoveragePending(tour: tour),
    );
  }
}

class _EventCoveragePending extends ConsumerWidget {
  const _EventCoveragePending({required this.tour});
  final String tour;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final detail = ref.watch(tourDetailScreenProvider);
    if (detail.hasError ||
        (detail.hasValue &&
            !detail.requireValue.tours.any((item) => item.tour.id == tour))) {
      return _EventsMessage(
        'Game coverage is unavailable for this section.',
        onRetry:
            () =>
                ref
                    .read(tourDetailScreenProvider.notifier)
                    .refreshTourDetails(),
      );
    }
    return const _EventsLoading();
  }
}

class _EventBoardPrizes extends HookWidget {
  const _EventBoardPrizes({required this.snapshot});
  final Map<String, dynamic>? snapshot;

  @override
  Widget build(BuildContext context) {
    final selectedBoard = useState(0);
    final data = snapshot;
    if (data == null) {
      return const _EventsMessage('Board-prize standings are unavailable.');
    }
    final boards = data['boards'] as List;
    final finalResult = data['final'] == true;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                finalResult
                    ? 'Board-prize final rankings'
                    : 'Board-prize standings',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              Text("${data['section']} · Round ${data['round']}"),
              const SizedBox(height: 8),
              DesktopSegmentedTabs<int>(
                tabs: [
                  for (var i = 0; i < boards.length; i++)
                    DesktopSegmentedTab(value: i, label: 'Board ${i + 1}'),
                ],
                selected: selectedBoard.value,
                onChanged: (index) => selectedBoard.value = index,
                wrap: true,
              ),
            ],
          ),
        ),
        Expanded(
          child: _EventEntries(
            section: EventSection.results,
            onRound: (_) {},
            entries: [
              for (final row in boards[selectedBoard.value] as List)
                {
                  'title': "${row['rank']}. ${row['name']}",
                  'description':
                      "${row['team']} · Rating ${row['rating']} · Performance ${row['performance']} · ${row['games']} games",
                },
              {'title': 'Chess-Results', 'href': data['sourceUrl']},
            ],
          ),
        ),
      ],
    );
  }
}

class _EventEntries extends StatelessWidget {
  const _EventEntries({
    required this.entries,
    required this.section,
    required this.onRound,
  });
  final List<Map<String, dynamic>> entries;
  final EventSection section;
  final ValueChanged<String> onRound;

  Future<void> _open(BuildContext context, String href) async {
    final link = Uri.tryParse(href);
    if (link == null) return;
    final uri = Uri.https('chessever.com').resolveUri(link);
    if (uri.scheme != 'https' && uri.scheme != 'http') return;
    final container = ProviderScope.containerOf(context, listen: false);
    if (uri.host == 'chessever.com' &&
        await openDesktopAttachment(uri, container)) {
      return;
    }
    await launchUrl(uri);
  }

  @override
  Widget build(BuildContext context) {
    if (entries.isEmpty) {
      return _EventsMessage(switch (section) {
        EventSection.about => 'No additional event details are available.',
        EventSection.games => 'Game coverage is unavailable for this edition.',
        EventSection.players => 'Player information has not been published.',
        EventSection.results => 'Results will appear when available.',
        EventSection.schedule => 'Round times have not been published.',
        EventSection.news => 'No news has been published for this event.',
      });
    }
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 24),
      itemCount: entries.length,
      separatorBuilder: (_, _) => const Divider(color: kDividerColor),
      itemBuilder: (context, index) {
        final entry = entries[index];
        final title = entry['title'] as String? ?? '';
        final description = entry['description'] as String?;
        final href = entry['href'] as String?;
        final round = entry['round'] as String?;
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (round != null || (href?.isNotEmpty ?? false))
                DesktopDialogButton(
                  label: title,
                  onPress: () {
                    if (round != null) {
                      onRound(round);
                    } else {
                      unawaited(_open(context, href!));
                    }
                  },
                )
              else if (title.isNotEmpty)
                Text(
                  title,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              if (description != null && description.isNotEmpty)
                SelectableText(
                  description,
                  style: const TextStyle(color: kWhiteColor70),
                ),
            ],
          ),
        );
      },
    );
  }
}

class _EventsLoading extends StatelessWidget {
  const _EventsLoading();
  @override
  Widget build(BuildContext context) =>
      const Center(child: CircularProgressIndicator());
}

class _EventsMessage extends StatelessWidget {
  const _EventsMessage(this.text, {this.onRetry});
  final String text;
  final VoidCallback? onRetry;
  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(text),
          if (onRetry != null) ...[
            const SizedBox(height: 8),
            DesktopDialogButton(label: 'Try again', onPress: onRetry),
          ],
        ],
      ),
    ),
  );
}
