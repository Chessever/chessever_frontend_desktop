import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:forui/forui.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:skeletonizer/skeletonizer.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:chessever/desktop/events/desktop_events.dart';
import 'package:chessever/desktop/events/phone_catalog_header.dart';
import 'package:chessever/desktop/events/phone_event_header.dart';
import 'package:chessever/desktop/events/phone_event_swipe.dart';
import 'package:chessever/desktop/shell/compact_web_layout.dart';
import 'package:chessever/desktop/panes/tournament_detail_pane.dart';
import 'package:chessever/desktop/services/broadcast_video_streams.dart';
import 'package:chessever/desktop/services/desktop_web_navigation.dart';
import 'package:chessever/desktop/state/active_tournament.dart';
import 'package:chessever/desktop/state/broadcast_video_streams_provider.dart';
import 'package:chessever/desktop/state/desktop_tabs.dart';
import 'package:chessever/desktop/state/combined_tournament.dart';
import 'package:chessever/desktop/widgets/desktop_dialog_button.dart';
import 'package:chessever/desktop/widgets/broadcast_video_panel.dart';
import 'package:chessever/desktop/widgets/desktop_segmented_tabs.dart';
import 'package:chessever/desktop/widgets/scroll_edge_arrows.dart';
import 'package:chessever/desktop/widgets/desktop_toast.dart';
import 'package:chessever/desktop/widgets/desktop_tooltip.dart';
import 'package:chessever/desktop/widgets/desktop_team_standings_view.dart';
import 'package:chessever/repository/supabase/group_broadcast/group_broadcast.dart';
import 'package:chessever/repository/supabase/group_broadcast/group_tour_repository.dart';
import 'package:chessever/screens/group_event/model/tour_event_card_model.dart';
import 'package:chessever/screens/tour_detail/games_tour/providers/games_app_bar_provider.dart';
import 'package:chessever/screens/tour_detail/games_tour/providers/games_tour_provider.dart';
import 'package:chessever/screens/tour_detail/games_tour/models/games_app_bar_view_model.dart';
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
      ), card: card);
    }

    final calendar = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _EventCalendar(
          date: selection.date,
          today: today,
          onChanged: selectDate,
        ),
        const SizedBox(height: 12),
        const _ChessComEventsButton(),
      ],
    );
    final filters = Wrap(
      spacing: 12,
      runSpacing: 8,
      children: [
        _EventTabGroup(
          options: {
            for (final filter in EventDirectoryFilter.values)
              filter: filter.label,
          },
          value: selection.filter,
          onChange: (filter) => change(filter: filter),
        ),
        _EventTabGroup(
          options: const {false: 'Live and upcoming', true: 'Past'},
          value: selection.past,
          onChange: (past) => change(past: past),
        ),
      ],
    );
    final searchField = FTextField(
      controller: search,
      hint: 'Search events',
      inputFormatters: [LengthLimitingTextInputFormatter(100)],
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
    );

    return ColoredBox(
      color: kBlackColor,
      child: FTheme(
        data: FThemes.zinc.dark,
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1280),
            child: LayoutBuilder(
              builder: (context, bounds) {
                final wide = bounds.maxWidth >= 940;
                final gutter = bounds.maxWidth >= 640 ? 24.0 : 16.0;
                final narrowCalendar =
                    wide
                        ? null
                        : Align(
                          alignment: Alignment.centerLeft,
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 360),
                            child: calendar,
                          ),
                        );
                final list = page.when(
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
                        onPrevious: () => change(page: selection.page - 1),
                        onOpen: open,
                        leading: narrowCalendar,
                      ),
                );
                return Padding(
                  padding: EdgeInsets.fromLTRB(
                    gutter,
                    wide ? 28 : 18,
                    gutter,
                    0,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (wide)
                        Row(
                          children: [
                            Expanded(child: filters),
                            const SizedBox(width: 20),
                            SizedBox(width: 256, child: searchField),
                          ],
                        )
                      else ...[
                        filters,
                        const SizedBox(height: 12),
                        searchField,
                      ],
                      const SizedBox(height: 20),
                      Expanded(
                        child:
                            wide
                                ? Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Expanded(child: list),
                                    const SizedBox(width: 20),
                                    SizedBox(
                                      width: 272,
                                      child: SingleChildScrollView(
                                        child: calendar,
                                      ),
                                    ),
                                  ],
                                )
                                : list,
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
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
    this.leading,
  });

  final EventDirectorySelection selection;
  final EventDirectoryPage initialPage;
  final ScrollController scroll;
  final VoidCallback onPrevious;
  final ValueChanged<EventCardData> onOpen;
  final Widget? leading;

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
        padding: const EdgeInsets.only(bottom: 40),
        children: [
          if (leading case final content?) ...[
            content,
            const SizedBox(height: 20),
          ],
          if (groups.values.every((group) => group.isEmpty))
            const _EventsMessage('No events match these filters.'),
          for (final MapEntry(:key, :value) in groups.entries)
            if (value.isNotEmpty) ...[
              const Divider(height: 1, color: kDividerColor),
              Padding(
                padding: const EdgeInsets.only(top: 10, bottom: 12),
                child: Text(
                  key,
                  style: const TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w600,
                    color: kWhiteColor,
                  ),
                ),
              ),
              LayoutBuilder(
                builder: (context, bounds) {
                  const gap = 12.0;
                  final width =
                      bounds.maxWidth >= 600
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
              const SizedBox(height: 38),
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

class _EventTabGroup<T> extends StatelessWidget {
  const _EventTabGroup({
    required this.options,
    required this.value,
    required this.onChange,
  });
  final Map<T, String> options;
  final T value;
  final ValueChanged<T> onChange;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(4),
    decoration: BoxDecoration(
      color: kPopUpColor,
      border: Border.all(color: kDividerColor),
      borderRadius: BorderRadius.circular(8),
    ),
    child: Wrap(
      spacing: 2,
      runSpacing: 2,
      children: [
        for (final option in options.entries)
          _EventTextButton(
            label: option.value,
            selected: option.key == value,
            onPress: () => onChange(option.key),
          ),
      ],
    ),
  );
}

FBaseButtonStyle Function(FButtonStyle) _eventButtonStyle({
  bool selected = false,
  Color fill = Colors.transparent,
  Color border = Colors.transparent,
  double radius = 4,
}) => FButtonStyle.ghost(
  (style) => style.copyWith(
    decoration: FWidgetStateMap({
      WidgetState.hovered | WidgetState.focused: BoxDecoration(
        color: selected ? kPrimaryColor.withValues(alpha: .13) : kBlack2Color,
        border: Border.all(color: kPrimaryColor.withValues(alpha: .5)),
        borderRadius: BorderRadius.circular(radius),
      ),
      WidgetState.any: BoxDecoration(
        color: selected ? kPrimaryColor.withValues(alpha: .13) : fill,
        border: Border.all(color: border),
        borderRadius: BorderRadius.circular(radius),
      ),
    }),
  ),
);

class _EventTextButton extends StatelessWidget {
  const _EventTextButton({
    required this.label,
    required this.onPress,
    this.selected = false,
    this.border = Colors.transparent,
    this.semanticLabel,
    this.compact = false,
  });
  final String label;
  final VoidCallback? onPress;
  final bool selected;
  final Color border;
  final String? semanticLabel;
  final bool compact;

  @override
  Widget build(BuildContext context) => FButton.raw(
    selected: selected,
    style: _eventButtonStyle(selected: selected, border: border),
    onPress: onPress,
    child: ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 36),
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: compact ? 0 : 12),
        child: Center(
          widthFactor: 1,
          heightFactor: 1,
          child: Text(
            label,
            semanticsLabel: semanticLabel,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 13,
              fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
              color: selected ? kActiveCalendarColor : kWhiteColor70,
            ),
          ),
        ),
      ),
    ),
  );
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
    final initial = DateTime.parse(date ?? today);
    final month = useState(DateTime.utc(initial.year, initial.month));
    useEffect(() {
      if (date != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (context.mounted) {
            month.value = DateTime.utc(initial.year, initial.month);
          }
        });
      }
      return null;
    }, [date]);
    final shown = month.value;
    final leading = shown.weekday - 1;
    final days = DateTime.utc(shown.year, shown.month + 1, 0).day;
    void changeMonth(int step) {
      month.value = DateTime.utc(shown.year, shown.month + step);
    }

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: kPopUpColor,
        border: Border.all(color: kDividerColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              _EventTextButton(
                label: '‹',
                semanticLabel: 'Previous month',
                onPress:
                    shown.year == 1000 && shown.month == 1
                        ? null
                        : () => changeMonth(-1),
              ),
              Expanded(
                child: Text(
                  DateFormat('MMMM yyyy').format(shown),
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: kWhiteColor,
                  ),
                ),
              ),
              _EventTextButton(
                label: '›',
                semanticLabel: 'Next month',
                onPress:
                    shown.year == 9999 && shown.month == 12
                        ? null
                        : () => changeMonth(1),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Row(
            children: [
              for (final day in const [
                'Mon',
                'Tue',
                'Wed',
                'Thu',
                'Fri',
                'Sat',
                'Sun',
              ])
                Expanded(
                  child: Center(
                    child: Text(
                      day,
                      style: TextStyle(fontSize: 11, color: kWhiteColor70),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          for (var offset = 0; offset < leading + days; offset += 7)
            Row(
              children: [
                for (var weekday = 0; weekday < 7; weekday++)
                  Expanded(
                    child: _day(shown, offset + weekday - leading + 1, days),
                  ),
              ],
            ),
          const SizedBox(height: 6),
          const Divider(height: 1, color: kDividerColor),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              _EventTextButton(
                label: 'Today',
                onPress: () {
                  final day = DateTime.parse(today);
                  month.value = DateTime.utc(day.year, day.month);
                  onChanged(today);
                },
              ),
              if (date != null)
                _EventTextButton(
                  label: 'Clear date',
                  onPress: () => onChanged(null),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _day(DateTime month, int day, int count) {
    if (day < 1 || day > count) return const SizedBox(height: 36);
    final value = DateTime.utc(month.year, month.month, day);
    final key = DateFormat('yyyy-MM-dd').format(value);
    return _EventTextButton(
      label: '$day',
      semanticLabel: DateFormat.yMMMd().format(value),
      compact: true,
      selected: key == date,
      border: key == today ? kActiveCalendarColor : Colors.transparent,
      onPress: () => onChanged(key == date ? null : key),
    );
  }
}

class _ChessComEventsButton extends StatelessWidget {
  const _ChessComEventsButton();

  @override
  Widget build(BuildContext context) => IntrinsicWidth(
    child: _EventTextButton(
      label: 'Chess.com events',
      border: kWhiteColor70,
      onPress: () => launchUrl(Uri.https('chessever.com', '/events/chesscom')),
    ),
  );
}

DateTime? _eventUtcDate(String? value) {
  if (value == null) return null;
  final timestamp = value.contains('T') ? value : '${value}T00:00:00Z';
  return DateTime.tryParse(timestamp)?.toUtc();
}

String _eventDate(String? value) {
  final date = _eventUtcDate(value);
  return date == null ? value ?? '' : DateFormat.yMMMd('en_US').format(date);
}

String _eventDates(EventCardData card) {
  final start = card.start;
  final end = card.end;
  if (start == null ||
      end == null ||
      start.split('T').first == end.split('T').first) {
    return _eventDate(start ?? end);
  }
  final date = _eventUtcDate(start);
  final left = date == null ? start : DateFormat('MMM d').format(date);
  return '$left–${_eventDate(end)}';
}

const _eventMetaStyle = TextStyle(
  fontSize: 12,
  height: 1.3,
  color: kWhiteColor70,
);

class _DirectoryCard extends StatelessWidget {
  const _DirectoryCard({required this.card, required this.onOpen});
  final EventCardData card;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final startsAt = DateTime.tryParse(card.startsAt ?? '')?.toUtc();
    final date = _eventDates(card);
    final time =
        startsAt == null
            ? ''
            : "${DateFormat.jm('en_US').format(startsAt)} UTC";
    final dateTime = [
      date,
      time,
    ].where((value) => value.isNotEmpty).join(' · ');
    return FButton.raw(
      style: _eventButtonStyle(
        fill: kPopUpColor,
        border: kDividerColor,
        radius: 0,
      ),
      onPress: onOpen,
      child: Container(
        constraints: const BoxConstraints(minHeight: 98),
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Text(
                    card.title,
                    style: const TextStyle(
                      color: kWhiteColor,
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                      height: 1.32,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                const Icon(Icons.arrow_forward, size: 16, color: kWhiteColor70),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (dateTime.isNotEmpty)
                        Text(dateTime, style: _eventMetaStyle),
                      if (card.location case final location?
                          when location.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Row(
                            children: [
                              const Icon(
                                Icons.location_on_outlined,
                                size: 12,
                                color: kWhiteColor70,
                              ),
                              const SizedBox(width: 4),
                              Expanded(
                                child: Text(
                                  location,
                                  style: _eventMetaStyle,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                _EventStatus(state: card.state, startsAt: startsAt),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _EventStatus extends HookWidget {
  const _EventStatus({required this.state, this.startsAt});
  final String state;
  final DateTime? startsAt;

  @override
  Widget build(BuildContext context) {
    final now = useState(DateTime.now());
    useEffect(() {
      if (startsAt == null || state != 'upcoming') return null;
      final timer = Timer.periodic(
        const Duration(minutes: 1),
        (_) => now.value = DateTime.now(),
      );
      return timer.cancel;
    }, [startsAt, state]);
    final remaining = startsAt?.difference(now.value);
    final countdown =
        state == 'upcoming' && remaining != null && !remaining.isNegative;
    final label = switch (state) {
      'live' => 'LIVE',
      'past' => 'FINISHED',
      _ when !countdown => 'UPCOMING',
      _ when remaining.inDays > 0 =>
        'in ${remaining.inDays}d ${remaining.inHours % 24}h',
      _ when remaining.inHours > 0 =>
        'in ${remaining.inHours}h ${remaining.inMinutes % 60}m',
      _ => 'in ${remaining.inMinutes.clamp(1, 60)}m',
    };
    final color = switch (state) {
      'live' => kRedColor,
      'past' => kWhiteColor70,
      _ => kActiveCalendarColor,
    };
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (state == 'live') ...[
          Container(
            width: 6,
            height: 6,
            decoration: BoxDecoration(
              color: color,
              shape: BoxShape.circle,
              boxShadow: [BoxShadow(color: color, blurRadius: 4)],
            ),
          ),
          const SizedBox(width: 6),
        ],
        Text(
          label,
          style: TextStyle(
            color: color,
            fontSize: 11,
            fontWeight: FontWeight.w600,
            letterSpacing: countdown ? 0 : 1,
          ),
        ),
      ],
    );
  }
}

class DesktopEventDetailPane extends HookConsumerWidget {
  const DesktopEventDetailPane({super.key, required this.tabId});
  final String tabId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final retained =
        useRef<({EventDetailsRequest request, EventDetails details})?>(null);
    final preview = ref.watch(
      eventPreviewByTabProvider.select((values) => values[tabId]),
    );
    final location = ref.watch(
      eventLocationByTabProvider.select((values) => values[tabId]),
    );
    final home = ref.watch(
      homeEventSourceByTabProvider.select((sources) => sources[tabId]),
    );
    final active = ref.watch(
      desktopTabsProvider.select((tabs) => tabs.activeId == tabId),
    );
    final openingFromHome = preview?.waitingFrom != null;
    final visibleTour =
        openingFromHome
            ? preview?.primaryTour
            : location?.tour ??
                (location?.edition == null &&
                        location?.slug == preview?.card.slug
                    ? preview?.primaryTour
                    : null);
    // Home previews start the first board while the route resolves. Once the
    // catalog arrives, the coverage pane owns Home's verified group lookup.
    if (active && openingFromHome && visibleTour != null) {
      ref.watch(gamesTourProvider(visibleTour).notifier);
    }
    if (active &&
        preview == null &&
        visibleTour != null &&
        location?.section == EventSection.games &&
        location?.coverage != 'board-prizes') {
      final group = ref.watch(_eventBroadcastProvider(visibleTour)).valueOrNull;
      if (group != null) ref.watch(initialGroupToursProvider(group.id));
    }
    if (openingFromHome) {
      return _EventPreviewPane(
        card: preview!.card,
        loadingTabs: true,
        showGamesTab: true,
        content: const _EventsLoading(),
      );
    }
    final phone = isCompactWebLayout(context);
    if (location == null) {
      const message = _EventsMessage('Event not found.');
      return phone
          ? const _EventPreviewPane(card: null, content: message)
          : message;
    }
    final request = _detailsFor(location);
    final detail = ref.watch(eventDetailsProvider(request));
    final catalog = detail.valueOrNull;
    final section =
        catalog == null || catalog.sections.contains(location.section)
            ? location.section
            : catalog.initialSection;
    final tour = catalog == null ? location.tour : catalog.tour;
    // Start from the link while the catalog and group resolve. The Games pane
    // renders only the selected tour from the catalog and reuses this loader.
    if (active &&
        preview == null &&
        section == EventSection.games &&
        location.coverage == null &&
        !location.combined &&
        tour != null) {
      ref
          .watch(gamesTourProvider(tour).notifier)
          .prioritizeInitialRound(location.round);
    }
    Widget pending(Widget content, {bool loading = false}) {
      final card = preview?.card;
      if (loading &&
          location.section == EventSection.games &&
          location.coverage == null &&
          !location.combined &&
          home != null &&
          home.slug == location.slug &&
          home.edition == location.edition &&
          (location.tour == null || location.tour == home.tourId) &&
          card?.slug == location.slug) {
        return _EventPage(
          tabId: tabId,
          location: location,
          details: EventDetails.gamesPreview(
            card: card!,
            edition: home.edition,
            tour: home.tourId,
          ),
          loadingTabs: true,
        );
      }
      final previous = retained.value;
      if (previous != null &&
          previous.details.card.slug == location.slug &&
          previous.request.edition == request.edition &&
          previous.request.tour == request.tour) {
        return _EventPage(
          tabId: tabId,
          location: location,
          details: previous.details,
          pendingContent: content,
        );
      }
      final currentCard = card?.slug == location.slug ? card : null;
      if (currentCard == null && !loading && !phone) return content;
      return _EventPreviewPane(
        card: currentCard,
        loadingTabs: loading,
        showGamesTab: location.section == EventSection.games,
        content: content,
      );
    }

    return detail.when(
      loading: () => pending(const _EventsLoading(), loading: true),
      error:
          (_, _) => pending(
            _EventsMessage(
              'This event could not be loaded.',
              onRetry: () => ref.invalidate(eventDetailsProvider(request)),
            ),
          ),
      data: (details) {
        if (details == null) {
          return pending(const _EventsMessage('Event not found.'));
        }
        retained.value = (request: request, details: details);
        return _EventPage(tabId: tabId, location: location, details: details);
      },
    );
  }
}

class _EventPreviewPane extends StatelessWidget {
  const _EventPreviewPane({
    required this.card,
    required this.content,
    this.loadingTabs = false,
    this.showGamesTab = false,
  });

  final EventCardData? card;
  final Widget content;
  final bool loadingTabs;
  final bool showGamesTab;

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: kBackgroundColor,
    child: FTheme(
      data: FThemes.zinc.dark,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (isCompactWebLayout(context))
            PhoneEventHeader(
              title: card?.title ?? 'Events',
              isLive: card?.state == 'live',
              loading: loadingTabs,
              tabs: [
                if (showGamesTab && loadingTabs)
                  PhoneEventTab(label: 'Games', selected: true, open: () {}),
              ],
            )
          else
            Container(
              margin: const EdgeInsets.fromLTRB(24, 18, 24, 12),
              decoration: BoxDecoration(
                color: kBlack2Color,
                border: Border.all(color: kDividerColor),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (card case final event?) _EventHero(card: event),
                  if (loadingTabs)
                    _EventToolbar(
                      navigation: _EventTabsPending(showGames: showGamesTab),
                      actions: const [],
                    ),
                ],
              ),
            ),
          Expanded(child: content),
        ],
      ),
    ),
  );
}

class _EventTabsPending extends StatelessWidget {
  const _EventTabsPending({this.showGames = true});

  final bool showGames;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    spacing: 8,
    children: [
      if (showGames)
        const _EventTextButton(label: 'Games', selected: true, onPress: null),
      Semantics(
        label: 'Loading event tabs',
        child: const Skeletonizer(
          key: ValueKey('event-tabs-shimmer'),
          effect: ShimmerEffect(
            baseColor: kBlack3Color,
            highlightColor: kDarkGreyColor,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 8,
            children: [
              Bone(width: 62, height: 24, uniRadius: 6),
              Bone(width: 70, height: 24, uniRadius: 6),
              Bone(width: 67, height: 24, uniRadius: 6),
              Bone(width: 62, height: 24, uniRadius: 6),
            ],
          ),
        ),
      ),
    ],
  );
}

EventDetailsRequest _detailsFor(EventLocation location) => (
  slug: location.slug,
  section: location.section,
  edition: location.edition,
  tour: location.tour,
  round: location.round,
  coverage: location.coverage == 'board-prizes' ? 'board-prizes' : null,
);

TournamentDetailSegment _coverageSegment(EventLocation location) =>
    switch (location.coverage) {
      'standings' ||
      'players' ||
      'board-prizes' => TournamentDetailSegment.standings,
      'bracket' => TournamentDetailSegment.bracket,
      'about' => TournamentDetailSegment.about,
      _ => TournamentDetailSegment.games,
    };

class _EventPage extends HookConsumerWidget {
  const _EventPage({
    required this.tabId,
    required this.location,
    required this.details,
    this.pendingContent,
    this.loadingTabs = false,
  });

  final String tabId;
  final EventLocation location;
  final EventDetails details;
  final Widget? pendingContent;
  final bool loadingTabs;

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
    final canSelectCombined = isGames && details.canCombine;
    final hasStandings = details.coverage.contains('standings');
    final visibleSections = [
      if (!loadingTabs)
        for (final item in details.sections)
          if (item != EventSection.players || !hasStandings) item,
    ];
    const combinedOption = '';
    final normalized =
        loadingTabs || pendingContent != null
            ? location
            : (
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
      if (loadingTabs || pendingContent != null) return null;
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
    }, [location, normalized, card.title, pendingContent != null, loadingTabs]);

    final phone = isCompactWebLayout(context);
    Widget directoryContent(EventDetails data, EventLocation target) =>
        target.coverage == 'board-prizes'
            ? _EventBoardPrizes(snapshot: data.boardPrizes)
            : _EventEntries(
              entries: data.entries,
              section: target.section ?? data.initialSection,
              nextEditionLabel: data.nextEditionLabel,
              nextEditionHref: data.nextEditionHref,
              latestSeriesWinner: data.latestSeriesWinner,
              selectedEditionLabel: data.selectedEditionLabel,
              onRound:
                  (round) => navigate((
                    slug: data.card.slug,
                    section: EventSection.games,
                    edition: data.edition,
                    tour: data.tour,
                    round: round,
                    coverage: null,
                    combined: false,
                  )),
            );

    Widget preview(EventLocation target) => Consumer(
      builder: (context, ref, _) {
        // Share the request with the destination so a swipe hands off to
        // an already loading or ready page, without changing the URL.
        final data =
            ref.watch(eventDetailsProvider(_detailsFor(target))).valueOrNull;
        if (target.section == EventSection.games &&
            target.coverage != 'board-prizes') {
          return PhoneBroadcastPreview(
            tabId: tabId,
            segment: _coverageSegment(target),
            tourId: data?.tour ?? target.tour ?? tour,
            roundId: target.round,
          );
        }
        return data == null
            ? const _EventsLoading()
            : directoryContent(data, target);
      },
    );
    final tabs =
        phone
            ? phoneCatalogTabs(
              details: details,
              location: normalized,
              navigate: navigate,
              preview: preview,
            )
            : const <PhoneEventTab>[];
    Widget desktopHeader(
      Widget? gamesControls,
      Widget? search,
      Widget? roundActions,
    ) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 18, 24, 4),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              _EventTextButton(
                label: '← Events',
                onPress:
                    () => ref
                        .read(desktopTabsProvider.notifier)
                        .open(TabKind.events),
              ),
              DesktopDialogIconButton(
                icon: Icons.link,
                tooltip: 'Copy event link',
                onPress: () async {
                  final link = Uri.https(
                    'chessever.com',
                  ).resolveUri(eventLocationUri(normalized));
                  await Clipboard.setData(ClipboardData(text: link.toString()));
                  if (context.mounted) {
                    showDesktopToast(context, 'Event link copied.');
                  }
                },
              ),
            ],
          ),
        ),
        Container(
          margin: const EdgeInsets.fromLTRB(24, 4, 24, 12),
          decoration: BoxDecoration(
            color: kBlack2Color,
            border: Border.all(color: kDividerColor),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _EventHero(
                card: card,
                isSeries: details.isSeries,
                ticketUrl: details.ticketUrl,
              ),
              const Divider(height: 1, color: kDividerColor),
              _EventToolbar(
                navigation: Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 4,
                  children: [
                    if (loadingTabs) const _EventTabsPending(),
                    for (final item in visibleSections) ...[
                      _EventTextButton(
                        label: item.label,
                        selected:
                            (section == item &&
                                (!isGames || normalized.coverage == null)) ||
                            (item == EventSection.players &&
                                isGames &&
                                normalized.coverage == 'players'),
                        onPress:
                            () =>
                                navigate(selectEventSection(normalized, item)),
                      ),
                      if (item == EventSection.games)
                        for (final tab in details.coverage)
                          if (tab != 'players' ||
                              (!hasStandings &&
                                  !details.sections.contains(
                                    EventSection.players,
                                  )))
                            _EventTextButton(
                              label:
                                  tab == 'board-prizes'
                                      ? 'Board Prizes'
                                      : _capitalized(tab),
                              selected: isGames && normalized.coverage == tab,
                              onPress:
                                  () => navigate((
                                    slug: card.slug,
                                    section: EventSection.games,
                                    edition: edition,
                                    tour: normalized.tour,
                                    round: normalized.round,
                                    coverage: tab,
                                    combined: false,
                                  )),
                            ),
                    ],
                  ],
                ),
                actions: [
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
                  if (canSelectCombined ||
                      (details.tours.length > 1 &&
                          const {
                            EventSection.games,
                            EventSection.results,
                            EventSection.schedule,
                          }.contains(section)))
                    _EventOption(
                      label: 'Section',
                      items: [
                        if (canSelectCombined)
                          {'id': combinedOption, 'title': 'Combined'},
                        ...details.tours,
                      ],
                      selection: normalized.combined ? combinedOption : tour,
                      onChange: (id) {
                        final combined = id == combinedOption;
                        navigate((
                          slug: card.slug,
                          section: section,
                          edition: combined ? normalized.edition : edition,
                          tour: combined ? normalized.tour : id,
                          round: null,
                          coverage: combined ? null : normalized.coverage,
                          combined: combined,
                        ));
                      },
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
                  if (search != null) SizedBox(width: 216, child: search),
                  if (roundActions != null) roundActions,
                  if (gamesControls != null) gamesControls,
                ],
              ),
            ],
          ),
        ),
      ],
    );

    Widget buildHeader(Widget? controls, Widget? search, Widget? roundActions) {
      if (!phone) return desktopHeader(controls, search, roundActions);
      return PhoneCatalogHeader(
        tabId: tabId,
        location: normalized,
        details: details,
        navigate: navigate,
        tabs: tabs,
        loading: loadingTabs,
        hero: _EventHero(
          card: card,
          isSeries: details.isSeries,
          ticketUrl: details.ticketUrl,
        ),
        controls: controls,
        roundActions: roundActions,
      );
    }

    final Widget body;
    if (pendingContent case final pending?) {
      body = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          buildHeader(null, null, null),
          Expanded(child: phone ? PhoneEventBody(child: pending) : pending),
        ],
      );
    } else if (normalized.coverage != 'board-prizes' &&
        isGames &&
        tour != null) {
      body = _EventGames(
        tabId: tabId,
        prefetchGames: loadingTabs || details.tours.singleOrNull?['id'] == tour,
        tour: tour,
        location: normalized,
        buildHeader: buildHeader,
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
      );
    } else {
      body = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          buildHeader(null, null, null),
          Expanded(
            child:
                phone
                    ? PhoneEventBody(
                      child: directoryContent(details, normalized),
                    )
                    : directoryContent(details, normalized),
          ),
        ],
      );
    }
    return ColoredBox(
      color: kBackgroundColor,
      child: FTheme(
        data: FThemes.zinc.dark,
        child: phone ? PhoneEventSwipe(tabs: tabs, child: body) : body,
      ),
    );
  }
}

class _EventHero extends StatelessWidget {
  const _EventHero({required this.card, this.isSeries = false, this.ticketUrl});

  final EventCardData card;
  final bool isSeries;
  final String? ticketUrl;

  @override
  Widget build(BuildContext context) {
    final image = Uri.tryParse(card.image ?? '');
    final artwork =
        image == null || card.image == null
            ? null
            : Uri.https('chessever.com').resolveUri(image);
    final heroDates = [
      _eventDate(card.start ?? card.end),
      if (card.start != null &&
          card.end != null &&
          card.start!.split('T').first != card.end!.split('T').first)
        _eventDate(card.end),
    ].join(' – ');
    return LayoutBuilder(
      builder: (context, bounds) {
        final compact = bounds.maxWidth < 620;
        final imageWidth = compact ? 96.0 : 176.0;
        final fallback = Center(
          child: Image.asset(
            'assets/pngs/chessever-logo-mark.png',
            width: imageWidth * .28,
            cacheWidth: 128,
            cacheHeight: 128,
          ),
        );
        return Padding(
          padding: EdgeInsets.all(compact ? 12 : 20),
          child: Row(
            children: [
              SizedBox(
                width: imageWidth,
                height: imageWidth * 9 / 16,
                child:
                    artwork?.scheme == 'https'
                        ? Image.network(
                          artwork.toString(),
                          fit: BoxFit.cover,
                          cacheWidth: 352,
                          cacheHeight: 198,
                          errorBuilder: (_, _, _) => fallback,
                        )
                        : fallback,
              ),
              SizedBox(width: compact ? 12 : 20),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      card.title,
                      style: TextStyle(
                        color: kWhiteColor,
                        fontSize: compact ? 20 : 30,
                        fontWeight: FontWeight.w700,
                        height: 1.15,
                      ),
                    ),
                    if (!isSeries && heroDates.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Text(
                          heroDates,
                          style: const TextStyle(
                            fontSize: 14,
                            color: kWhiteColor70,
                          ),
                        ),
                      ),
                    if (card.location case final venue? when venue.isNotEmpty)
                      Text(
                        venue,
                        style: const TextStyle(
                          fontSize: 14,
                          color: kWhiteColor70,
                        ),
                      ),
                    if (ticketUrl case final href?)
                      _EventTextButton(
                        label: 'Official tickets',
                        onPress: () => launchUrl(Uri.parse(href)),
                      ),
                    if (card.state == 'live')
                      const Padding(
                        padding: EdgeInsets.only(top: 8),
                        child: _EventStatus(state: 'live'),
                      ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

String _capitalized(String value) =>
    '${value[0].toUpperCase()}${value.substring(1)}';

class _EventToolbar extends StatelessWidget {
  const _EventToolbar({required this.navigation, required this.actions});

  final Widget navigation;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: kBackgroundColor,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 8,
        children: [
          ScrollEdgeArrows(
            axis: Axis.horizontal,
            shrinkWrap: true,
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: navigation,
            ),
          ),
          if (actions.isNotEmpty)
            Wrap(
              spacing: 12,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: actions,
            ),
        ],
      ),
    ),
  );
}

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
    const fieldWidth = 195.0;
    final menuWidth =
        (MediaQuery.sizeOf(context).width - 16).clamp(0.0, 360.0).toDouble();
    final select = _EventOptionField(
      key: ValueKey((label, selection)),
      options: options,
      selection: selection,
      onChange: onChange,
      fieldWidth: fieldWidth,
      menuWidth: menuWidth,
    );
    return Semantics(
      label: label,
      child: Stack(
        children: [
          Padding(padding: const EdgeInsets.only(top: 7), child: select),
          PositionedDirectional(
            top: 0,
            start: 12,
            child: IgnorePointer(
              child: ExcludeSemantics(
                child: ColoredBox(
                  color: kBlack2Color,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: Text(
                      label,
                      style: const TextStyle(
                        color: kWhiteColor70,
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _EventOptionField extends StatefulWidget {
  const _EventOptionField({
    required super.key,
    required this.options,
    required this.selection,
    required this.onChange,
    required this.fieldWidth,
    required this.menuWidth,
  });

  final Map<String, String> options;
  final String? selection;
  final ValueChanged<String> onChange;
  final double fieldWidth;
  final double menuWidth;

  @override
  State<_EventOptionField> createState() => _EventOptionFieldState();
}

class _EventOptionFieldState extends State<_EventOptionField>
    with TickerProviderStateMixin {
  late final _select = FSelectController<String>(
    vsync: this,
    value: widget.selection,
  );
  late final _tooltip = FTooltipController(vsync: this);
  Timer? _hoverDelay;

  @override
  void initState() {
    super.initState();
    _select.popover.addListener(_popoverChanged);
  }

  void _popoverChanged() {
    if (!_select.popover.status.isDismissed) _hideTooltip();
  }

  void _hideTooltip() {
    _hoverDelay?.cancel();
    if (_tooltip.status.isForwardOrCompleted) unawaited(_tooltip.hide());
  }

  @override
  void dispose() {
    _hoverDelay?.cancel();
    _select.dispose();
    _tooltip.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final titles = {
      for (final entry in widget.options.entries) entry.value: entry.key,
    };
    final selected = titles[widget.selection];
    return MouseRegion(
      onEnter: (_) {
        if (selected == null || !_select.popover.status.isDismissed) return;
        _hoverDelay = Timer(const Duration(milliseconds: 350), () {
          if (_select.popover.status.isDismissed) unawaited(_tooltip.show());
        });
      },
      onExit: (_) => _hideTooltip(),
      child: Listener(
        onPointerDown: (_) => _hideTooltip(),
        child: DesktopTooltip(
          message: selected ?? '',
          controller: _tooltip,
          hover: false,
          maxWidth: math.max(0.0, widget.menuWidth - 16),
          child: SizedBox(
            width: widget.fieldWidth,
            child: FSelect<String>.rich(
              controller: _select,
              format: (value) => titles[value] ?? '',
              popoverConstraints: FPortalConstraints(
                minWidth: math.min(widget.fieldWidth, widget.menuWidth),
                maxWidth: widget.menuWidth,
                maxHeight: 300,
              ),
              children: [
                for (final MapEntry(:key, :value) in widget.options.entries)
                  FSelectItem<String>(
                    value: value,
                    title: Text(
                      key,
                      softWrap: true,
                      overflow: TextOverflow.visible,
                    ),
                  ),
              ],
              onChange: (value) {
                if (value != null && value != widget.selection) {
                  widget.onChange(value);
                }
              },
            ),
          ),
        ),
      ),
    );
  }
}

final _eventBroadcastProvider = FutureProvider.autoDispose
    .family<GroupBroadcast, String>(
      (ref, id) => ref
          .watch(groupBroadcastRepositoryProvider)
          .getGroupBroadcastById(id)
          .timeout(const Duration(seconds: 10)),
    );

class _EventGames extends HookConsumerWidget {
  const _EventGames({
    required this.tabId,
    required this.prefetchGames,
    required this.tour,
    required this.location,
    required this.onRound,
    required this.buildHeader,
  });
  final String tabId;
  final bool prefetchGames;
  final String tour;
  final EventLocation location;
  final ValueChanged<String> onRound;
  final Widget Function(
    Widget? gamesControls,
    Widget? search,
    Widget? roundActions,
  )
  buildHeader;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final home = ref.watch(
      homeEventSourceByTabProvider.select((sources) => sources[tabId]),
    );
    // A different edition or a catalog redirect can select another tour.
    final groupId =
        home?.slug == location.slug && home?.tourId == tour
            ? home?.groupId
            : null;
    final lookup = _eventBroadcastProvider(groupId ?? tour);
    final direct = ref.watch(lookup);
    // Missing groups still go through the normal tour lookup.
    final fallback =
        groupId != null &&
        (direct.hasError ||
            direct.hasValue && direct.valueOrNull?.id != groupId);
    final broadcast =
        fallback ? ref.watch(_eventBroadcastProvider(tour)) : direct;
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
    final segment = _coverageSegment(location);
    final ready = useState<EventLocation?>(null);
    // A verified Home preview or single-tour catalog can start the same
    // auto-disposed loader the Games pane will use during the group lookup.
    // Watching the notifier keeps it alive without rebuilding on game updates.
    if (active &&
        prefetchGames &&
        groupId != null &&
        !fallback &&
        segment == TournamentDetailSegment.games &&
        !location.combined &&
        ready.value != location) {
      final games = ref.watch(gamesTourProvider(tour).notifier);
      if (location.round case final round?) games.prioritizeInitialRound(round);
    }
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
            ref.read(tourDetailScreenProvider.notifier).selectLinkedTour(tour);
            return;
          }
          if (groupId != null &&
              !fallback &&
              !matchingTour &&
              detail != null &&
              detail.tours.every((item) => item.tour.id != tour) &&
              ref.read(selectedBroadcastModelProvider)?.id == groupId &&
              ref.read(tourDetailScreenProvider).asData?.value == detail &&
              ref.read(homeEventSourceByTabProvider)[tabId] == home) {
            // The tour moved after the Home lookup. Resolve it once without the hint.
            ref
                .read(homeEventSourceByTabProvider.notifier)
                .update((sources) => {...sources}..remove(tabId));
            return;
          }
          if (!matchingTour &&
              (detail == null ||
                  detail.tours.any((item) => item.tour.id == tour))) {
            ref.read(tourDetailScreenProvider.notifier).selectLinkedTour(tour);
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
        home,
        fallback,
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
    // A switch between Games and Standings on the same loaded tour only
    // changes the visible panel. Waiting on the post-frame provider sync
    // would flash a loader in place of the page the swipe just revealed.
    final previous = ready.value;
    final switchingPanel =
        isCompactWebLayout(context) &&
        active &&
        previous != null &&
        previous.slug == location.slug &&
        previous.edition == location.edition &&
        previous.tour == location.tour &&
        previous.round == location.round &&
        previous.combined == location.combined &&
        previous.coverage != location.coverage &&
        ownEvent?.id == group?.id;
    if (group != null &&
        matchingTour &&
        (ready.value == location || switchingPanel)) {
      final roundBar = ref.watch(gamesAppBarProvider).valueOrNull;
      final defaultRound =
          roundBar?.gamesAppBarModels
              .where((item) => item.id == roundBar.selectedId)
              .firstOrNull;
      final videoRound =
          location.round ?? defaultRound?.sourceRoundIds.singleOrNull;
      final platform =
          kIsWeb
              ? BroadcastVideoClientPlatform.web
              : BroadcastVideoClientPlatform.desktop;
      final canUseRecentVideo =
          location.round == null &&
          defaultRound?.roundStatus != RoundStatus.live &&
          defaultRound?.roundStatus != RoundStatus.ongoing;
      final completedRounds =
          canUseRecentVideo
              ? (roundBar?.gamesAppBarModels ?? const <GamesAppBarModel>[])
                  .where((round) => round.roundStatus == RoundStatus.completed)
                  .toList()
              : <GamesAppBarModel>[];
      completedRounds.sort(
        (a, b) => (b.startsAt?.millisecondsSinceEpoch ?? 0).compareTo(
          a.startsAt?.millisecondsSinceEpoch ?? 0,
        ),
      );
      final coverageScope = ref.watch(
        eventVideoScopeProvider(
          EventVideoScopeRequest(
            preferred: BroadcastVideoScope(tourId: tour, roundId: videoRound),
            platform: platform,
            recentCompletedRounds: completedRounds
                .expand((round) => round.sourceRoundIds.reversed)
                .where((roundId) => roundId != videoRound)
                .toSet()
                .take(3),
          ),
        ),
      );
      return TournamentDetailPane(
        key: ValueKey((tour, segment)),
        tabId: tabId,
        embedded: true,
        embeddedSegment: switchingPanel ? segment : null,
        embeddedHeaderBuilder:
            (controls, search, roundActions) => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                buildHeader(controls, search, roundActions),
                if (controls != null)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 24),
                    child: BroadcastVideoPanel(
                      tourId: tour,
                      tournamentStorageId: group.id,
                      roundId: coverageScope.roundId,
                      active: active,
                      eventOverview: true,
                      clientPlatform: platform,
                      maxPlayerWidth: 850,
                      maxPlayerHeight:
                          (MediaQuery.sizeOf(context).height * .44)
                              .clamp(160.0, 480.0)
                              .toDouble(),
                    ),
                  ),
              ],
            ),
        initialRoundId: location.round,
      );
    }
    final content = broadcast.when(
      loading: () => const _EventsLoading(),
      error:
          (_, _) => _EventsMessage(
            'Game coverage could not be loaded.',
            onRetry:
                () => ref.invalidate(
                  fallback ? _eventBroadcastProvider(tour) : lookup,
                ),
          ),
      data: (_) => _EventCoveragePending(tour: tour),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        buildHeader(null, null, null),
        Expanded(
          child:
              isCompactWebLayout(context)
                  ? PhoneEventBody(child: content)
                  : content,
        ),
      ],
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
    this.nextEditionLabel,
    this.nextEditionHref,
    this.latestSeriesWinner,
    this.selectedEditionLabel,
  });
  final String? nextEditionLabel;
  final String? nextEditionHref;
  final Map<String, dynamic>? latestSeriesWinner;
  final String? selectedEditionLabel;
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
    final hasHighlights =
        section == EventSection.about &&
        (nextEditionLabel != null || latestSeriesWinner != null);
    if (entries.isEmpty && !hasHighlights && selectedEditionLabel == null) {
      return _EventsMessage(switch (section) {
        EventSection.about => 'No additional event details are available.',
        EventSection.games => 'Game coverage is unavailable for this edition.',
        EventSection.players => 'Player information has not been published.',
        EventSection.results => 'Results will appear when available.',
        EventSection.schedule => 'Round times have not been published.',
        EventSection.news => 'No news has been published for this event.',
      });
    }
    final groups = <String, List<Map<String, dynamic>>>{};
    for (final entry in entries) {
      final group =
          entry['group'] as String? ??
          (section == EventSection.about
              ? entry['title'] == 'Event overview'
                  ? 'overview'
                  : entry['href'] != null
                  ? 'links'
                  : 'facts'
              : 'other');
      groups.putIfAbsent(group, () => []).add(entry);
    }
    const headings = {
      'overview': 'Event overview',
      'facts': 'Tournament details',
      'stages': 'Event stages',
      'roster': 'Players',
      'standings': 'Standings',
      'awards': 'Documented results and prizes',
      'schedule': 'Schedule',
      'links': 'Event links',
    };
    const tableHeaders = {
      'facts': ['Detail', 'Value'],
      'stages': ['Stage', 'Details'],
      'roster': ['Player', 'Rating'],
      'standings': ['Rank', 'Name', 'Points'],
      'awards': ['Player', 'Award', 'Amount'],
      'schedule': ['Date', 'Time', 'Round / activity'],
    };

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(24, 18, 24, 40),
      child: Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: section == EventSection.about ? double.infinity : 1152,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (hasHighlights) ...[
                Wrap(
                  spacing: 32,
                  runSpacing: 12,
                  children: [
                    if (nextEditionLabel case final label?)
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Next confirmed edition',
                            style: _eventMetaStyle,
                          ),
                          _highlightLink(context, label, nextEditionHref),
                        ],
                      ),
                    if (latestSeriesWinner case final winner?)
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Latest documented winner',
                            style: _eventMetaStyle,
                          ),
                          Wrap(
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Text('${winner['name']} · '),
                              _highlightLink(
                                context,
                                'Results for ${winner['date']}',
                                winner['href'] as String?,
                              ),
                            ],
                          ),
                        ],
                      ),
                  ],
                ),
                const SizedBox(height: 20),
              ],
              for (final group in groups.entries) ...[
                if (headings[group.key] case final heading?) ...[
                  Text(
                    heading,
                    style: const TextStyle(
                      color: kWhiteColor,
                      fontSize: 18,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 10),
                ],
                if (tableHeaders[group.key] case final headers?)
                  _eventTable(context, group.key, headers, group.value)
                else
                  for (final item in group.value)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child:
                          group.key == 'overview'
                              ? Align(
                                alignment: Alignment.centerLeft,
                                child: ConstrainedBox(
                                  constraints: const BoxConstraints(
                                    maxWidth: 680,
                                  ),
                                  child: _eventText(
                                    item['description'] as String? ?? '',
                                    muted: true,
                                  ),
                                ),
                              )
                              : Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  _eventCell(
                                    context,
                                    item,
                                    item['title'] as String? ?? '',
                                  ),
                                  if (item['description']
                                      case final String value
                                      when value.isNotEmpty)
                                    _eventText(value, muted: true),
                                ],
                              ),
                    ),
                const SizedBox(height: 18),
              ],
              if (selectedEditionLabel case final label?
                  when section == EventSection.about)
                _eventText(label),
            ],
          ),
        ),
      ),
    );
  }

  Widget _eventText(String text, {bool muted = false}) => SelectableText(
    text,
    style: TextStyle(
      fontSize: 14,
      height: 1.45,
      color: muted ? kWhiteColor70 : kWhiteColor,
    ),
  );

  Widget _highlightLink(BuildContext context, String label, String? href) {
    const style = TextStyle(color: kActiveCalendarColor, fontSize: 15);
    return href == null
        ? Text(label, style: style)
        : FButton.raw(
          style: _eventButtonStyle(),
          onPress: () => unawaited(_open(context, href)),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 3),
            child: Text(label, style: style),
          ),
        );
  }

  Widget _eventCell(
    BuildContext context,
    Map<String, dynamic> entry,
    String label,
  ) {
    final href = entry['href'] as String?;
    final round = entry['round'] as String?;
    if (round == null && (href == null || href.isEmpty)) {
      return _eventText(label);
    }
    return Align(
      alignment: Alignment.centerLeft,
      child: _EventTextButton(
        label: label,
        onPress: () {
          if (round != null) {
            onRound(round);
          } else {
            unawaited(_open(context, href!));
          }
        },
      ),
    );
  }

  Widget _eventTable(
    BuildContext context,
    String group,
    List<String> headers,
    List<Map<String, dynamic>> entries,
  ) {
    const edge = BorderSide(color: kDividerColor);
    final linkColumn = group == 'schedule' ? 2 : 0;
    return Table(
      border: const TableBorder(
        top: edge,
        bottom: edge,
        left: edge,
        right: edge,
        horizontalInside: edge,
      ),
      columnWidths: switch (group) {
        'facts' => {
          0: const MinColumnWidth(
            FixedColumnWidth(224),
            FractionColumnWidth(.34),
          ),
        },
        'stages' => {0: const FractionColumnWidth(.26)},
        'standings' => {
          0: const FixedColumnWidth(56),
          2: const FixedColumnWidth(76),
        },
        'schedule' => {
          0: const FractionColumnWidth(.25),
          1: const FractionColumnWidth(.22),
        },
        'roster' => {1: const FixedColumnWidth(80)},
        _ => null,
      },
      defaultVerticalAlignment: TableCellVerticalAlignment.middle,
      children: [
        TableRow(
          decoration: const BoxDecoration(color: kBlack2Color),
          children: [
            for (final header in headers)
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                child: Text(header, style: _eventMetaStyle),
              ),
          ],
        ),
        for (final entry in entries)
          TableRow(
            children: [
              for (var index = 0; index < headers.length; index++)
                Builder(
                  builder: (context) {
                    final cells =
                        (entry['cells'] as List?)?.cast<String>() ??
                        [
                          entry['title'] as String? ?? '',
                          entry['description'] as String? ?? '',
                        ];
                    final label = index < cells.length ? cells[index] : '';
                    return Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 7,
                      ),
                      child:
                          index == linkColumn
                              ? _eventCell(context, entry, label)
                              : _eventText(label),
                    );
                  },
                ),
            ],
          ),
      ],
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
