import 'dart:async';

import 'package:collection/collection.dart';
import 'package:flutter/material.dart';
import 'package:forui/forui.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/widgets/collapsing_header.dart';
import 'package:chessever/desktop/widgets/page_scaffold.dart';
import 'package:chessever/desktop/combined/combined_source_policy.dart';
import 'package:chessever/desktop/events/event_schedule.dart';
import 'package:chessever/desktop/shell/compact_web_layout.dart';
import 'package:chessever/desktop/widgets/desktop_event_favorite_button.dart';
import 'package:chessever/desktop/widgets/desktop_keyboard_action.dart';
import 'package:chessever/desktop/widgets/desktop_segmented_tabs.dart';
import 'package:chessever/desktop/widgets/desktop_toolbar_metrics.dart';
import 'package:chessever/desktop/widgets/tempo_icon.dart';
import 'package:chessever/providers/favorite_events_provider.dart';
import 'package:chessever/repository/supabase/group_broadcast/group_broadcast.dart';
import 'package:chessever/repository/supabase/round/round.dart';
import 'package:chessever/repository/supabase/round/round_repository.dart';
import 'package:chessever/repository/supabase/tour/tour.dart';
import 'package:chessever/screens/group_event/model/tour_event_card_model.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:chessever/utils/date_time_provider.dart';
import 'package:chessever/utils/event_time_control.dart';

/// Rounds often begin a little late, and their games are published later
/// still. Until this long after the start the page keeps waiting for them.
const Duration kEventStartGrace = Duration(hours: 1);

typedef PlannedRoundsKey = ({String tourIds, DateTime startsAt});

/// What an event page can say while there is no game to list yet.
@immutable
class EventBeforeStart {
  const EventBeforeStart({
    required this.categories,
    required this.selectedTourId,
    required this.startsAt,
    required this.changesAt,
  });

  /// The categories the schedule covers: all of them before the event, else
  /// only the selected one, whose stage is still to come.
  final List<TourModel> categories;
  final String selectedTourId;

  /// The first of [categories] to start.
  final DateTime startsAt;

  /// When this stops being true: that start, and its grace, are over.
  final DateTime changesAt;

  String get tourIdsKey =>
      [for (final model in categories) model.tour.id].join(',');

  /// A moved start is another key: its rounds were moved too.
  PlannedRoundsKey get roundsKey => (tourIds: tourIdsKey, startsAt: startsAt);
}

/// Whether an event the website starts at [start] ("2026-12-26", or with a
/// time) can still be ahead. A bare date is a day somewhere on Earth.
bool mayStillStart(String? start, {DateTime? now}) {
  final parsed = DateTime.tryParse(start ?? '');
  if (parsed == null) return true;
  final slack =
      start!.contains('T') ? kEventStartGrace : const Duration(days: 2);
  return parsed.add(slack).isAfter(now ?? DateTime.now());
}

/// Null once the category [selectedTourId] has started, and for an event
/// without dates. A category in play ([liveTourIds]) before its planned start
/// has started too: its date is wrong, or was moved forward.
///
/// [firstRound] is the start of the selected category's first round where it
/// is known. Later than the category's date (an opening ceremony, a delay),
/// it is the start.
EventBeforeStart? resolveEventBeforeStart({
  required List<TourModel> tours,
  required String selectedTourId,
  required DateTime now,
  Iterable<String> liveTourIds = const [],
  DateTime? firstRound,
}) {
  final categories = visibleEventCategories(tours);
  DateTime? startOf(TourModel model) {
    final date = model.tour.dates.firstOrNull;
    return date != null &&
            firstRound != null &&
            model.tour.id == selectedTourId &&
            firstRound.isAfter(date)
        ? firstRound
        : date;
  }

  bool live(TourModel model) => liveTourIds.contains(model.tour.id);
  bool ahead(TourModel model) {
    final start = startOf(model);
    if (start == null || !start.add(kEventStartGrace).isAfter(now)) {
      return false;
    }
    return !(live(model) && start.isAfter(now));
  }

  final selected = categories.firstWhereOrNull(
    (model) => model.tour.id == selectedTourId,
  );
  if (selected == null || !ahead(selected)) return null;
  // A stage nobody has timed yet (a final) has not started either.
  final shown =
      categories.every((model) => startOf(model) == null || ahead(model)) &&
              !categories.any(live)
          ? categories
          : [selected];
  final startsAt = shown
      .map(startOf)
      .nonNulls
      .reduce((a, b) => a.isBefore(b) ? a : b);
  return EventBeforeStart(
    categories: shown,
    selectedTourId: selectedTourId,
    startsAt: startsAt,
    changesAt: startsAt.add(kEventStartGrace),
  );
}

/// Whether a moment has passed; its readers rebuild once when it does.
final momentPassedProvider = Provider.autoDispose.family<bool, DateTime>((
  ref,
  moment,
) {
  final left = moment.difference(DateTime.now());
  if (left <= Duration.zero) return true;
  // Asked again each minute: a timer stands still while a computer sleeps,
  // and a browser's cannot wait longer than 24 days.
  const longest = Duration(minutes: 1);
  final timer = Timer(left < longest ? left : longest, ref.invalidateSelf);
  ref.onDispose(timer.cancel);
  return false;
});

/// [resolveEventBeforeStart] now, and again when its answer changes, so a page
/// left open does not say "Starting now" for the rest of the day.
EventBeforeStart? watchEventBeforeStart(
  WidgetRef ref, {
  required List<TourModel> tours,
  required String selectedTourId,
  Iterable<String> liveTourIds = const [],
  DateTime? firstRound,
}) {
  final event = resolveEventBeforeStart(
    tours: tours,
    selectedTourId: selectedTourId,
    now: DateTime.now(),
    liveTourIds: liveTourIds,
    firstRound: firstRound,
  );
  if (event != null) ref.watch(momentPassedProvider(event.changesAt));
  return event;
}

/// The rounds of several tours, by tour id, for a comma-joined id list.
final eventPlannedRoundsProvider = FutureProvider.autoDispose
    .family<Map<String, List<Round>>, PlannedRoundsKey>(
      (ref, key) => ref
          .watch(roundRepositoryProvider)
          .getRoundsByTourIds(key.tourIds.split(',')),
    );

bool _roundAhead(EventScheduleRound round) =>
    round.startsAt?.add(kEventStartGrace).isAfter(DateTime.now()) ?? false;

/// [lanes] without the days that are over. While the event is still ahead,
/// rounds timed in the past were never corrected: they say nothing.
List<EventScheduleLane> _aheadOnly(List<EventScheduleLane> lanes) {
  final ahead = [
    for (final lane in lanes)
      EventScheduleLane(
        label: lane.label,
        tourIds: lane.tourIds,
        days: [
          for (final day in lane.days)
            if (day.rounds.any(_roundAhead)) day,
        ],
      ),
  ];
  return ahead.where((lane) => lane.days.isNotEmpty).toList();
}

/// The days of play of [event], once its rounds are read.
AsyncValue<List<EventScheduleLane>> watchEventSchedule(
  WidgetRef ref,
  EventBeforeStart event,
  GroupBroadcast broadcast,
) => ref
    .watch(eventPlannedRoundsProvider(event.roundsKey))
    .whenData(
      (rounds) => _aheadOnly(
        buildEventSchedule(
          categories: event.categories,
          roundsByTourId: rounds,
          groupName: broadcast.name,
        ),
      ),
    );

/// Whether every round of the selected category has a day to stand in.
bool scheduleListsEveryRound(WidgetRef ref, EventBeforeStart event) {
  final rounds =
      ref.watch(eventPlannedRoundsProvider(event.roundsKey)).valueOrNull;
  if (rounds == null) return false;
  // By itself: another category has rounds of the same names.
  final own = buildEventSchedule(
    categories: [
      for (final model in event.categories)
        if (model.tour.id == event.selectedTourId) model,
    ],
    roundsByTourId: rounds,
  );
  final listed = {
    for (final lane in _aheadOnly(own))
      for (final day in lane.days)
        for (final round in day.rounds) round.name,
  };
  return (rounds[event.selectedTourId] ?? const <Round>[]).every(
    (round) => listed.contains(round.name.split('|').first.trim()),
  );
}

List<EventScheduleLane> _lanesOf(
  WidgetRef ref,
  EventBeforeStart event,
  GroupBroadcast broadcast,
) => watchEventSchedule(ref, event, broadcast).valueOrNull ?? const [];

EventScheduleLane? _laneOf(
  List<EventScheduleLane> lanes,
  EventBeforeStart event,
) =>
    lanes.firstWhereOrNull(
      (lane) => lane.tourIds.contains(event.selectedTourId),
    ) ??
    lanes.firstOrNull;

/// The Games section before the first pairings: when play starts, the star,
/// and the days of play.
class EventBeforeStartView extends StatelessWidget {
  const EventBeforeStartView({
    super.key,
    required this.event,
    required this.broadcast,
  });

  final EventBeforeStart event;
  final GroupBroadcast broadcast;

  @override
  Widget build(BuildContext context) {
    final gutter = isCompactWebLayout(context) ? 12.0 : PageGrid.gutter;
    return CollapsingHeaderScrollView(
      primary: false,
      padding: EdgeInsets.fromLTRB(gutter, 16, gutter, 40),
      child: Align(
        alignment: AlignmentDirectional.topStart,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 900),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              EventStartStrip(event: event, broadcast: broadcast),
              const SizedBox(height: 22),
              EventScheduleList(event: event, broadcast: broadcast),
              const SizedBox(height: 14),
              Text(
                'Games appear here once the organizer publishes the pairings.',
                style: TextStyle(
                  color: context.chessColors.metadata,
                  fontSize: 13,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Holds the strip's place while the event is read, so the page below it does
/// not jump.
class EventStartPlaceholder extends StatelessWidget {
  const EventStartPlaceholder({super.key});

  @override
  Widget build(BuildContext context) {
    final colors = context.chessColors;
    return Container(
      height: isCompactWebLayout(context) ? 190 : 100,
      decoration: BoxDecoration(
        color: colors.panel,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: colors.divider),
      ),
    );
  }
}

/// The countdown to the first round with the event's star beside it.
class EventStartStrip extends ConsumerWidget {
  const EventStartStrip({
    super.key,
    required this.event,
    required this.broadcast,
  });

  final EventBeforeStart event;
  final GroupBroadcast broadcast;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.chessColors;
    final compact = isCompactWebLayout(context);
    final first = _laneOf(
      _lanesOf(ref, event, broadcast),
      event,
    )?.days.firstOrNull?.rounds.firstWhereOrNull(_roundAhead);
    final startsAt = first?.startsAt ?? event.startsAt.toLocal();
    final when = Wrap(
      spacing: 14,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        _Countdown(startsAt: startsAt),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              '${first?.name ?? 'Play'} starts',
              style: TextStyle(color: colors.secondary, fontSize: 13),
            ),
            const SizedBox(height: 2),
            Text(
              '${_dayName(startsAt)}, ${_clock(startsAt)}',
              style: TextStyle(
                color: colors.foreground,
                fontSize: 15,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ],
    );
    final star = EventStarAction(broadcast: broadcast);
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: colors.panel,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: colors.divider),
      ),
      child:
          compact
              ? Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [when, const SizedBox(height: 14), star],
              )
              : Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 24,
                runSpacing: 14,
                children: [when, star],
              ),
    );
  }
}

const _weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
const _months = [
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

/// The site's own clock: 24 hours, as on the event cards.
String _clock(DateTime time) =>
    '${time.hour.toString().padLeft(2, '0')}:'
    '${time.minute.toString().padLeft(2, '0')}';

String _weekday(DateTime time) =>
    DateUtils.isSameDay(time, DateTime.now())
        ? 'Today'
        : _weekdays[time.weekday - 1];

String _dayName(DateTime time) {
  final day = _weekday(time);
  return day == 'Today' ? day : '$day ${_months[time.month - 1]} ${time.day}';
}

@visibleForTesting
List<(String, String)> eventCountdownParts(Duration left) {
  String two(int value) => value.toString().padLeft(2, '0');
  final (days, hours, minutes, seconds) = (
    left.inDays,
    left.inHours % 24,
    left.inMinutes % 60,
    left.inSeconds % 60,
  );
  if (left <= Duration.zero) return const [];
  if (days > 0) {
    return [('$days', 'd'), (two(hours), 'h'), (two(minutes), 'm')];
  }
  if (hours > 0) {
    return [('$hours', 'h'), (two(minutes), 'm'), (two(seconds), 's')];
  }
  return [('$minutes', 'm'), (two(seconds), 's')];
}

class _Countdown extends ConsumerWidget {
  const _Countdown({required this.startsAt});

  final DateTime startsAt;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.chessColors;
    String read(DateTime now) => eventCountdownParts(
      startsAt.difference(now),
    ).map((part) => '${part.$1}${part.$2}').join(' ');
    // The app's one 1 Hz clock; this rebuilds only when its text changes, and
    // rests behind another tab.
    final text =
        TickerMode.valuesOf(context).enabled
            ? ref.watch(
              dateTimeProvider.select(
                (tick) => read(tick.valueOrNull ?? DateTime.now()),
              ),
            )
            : read(DateTime.now());
    final number = TextStyle(
      color: colors.foreground,
      fontSize: 24,
      height: 1.25,
      fontWeight: FontWeight.w700,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    final unit = TextStyle(
      color: colors.accent,
      fontSize: 13,
      fontWeight: FontWeight.w600,
    );
    return RepaintBoundary(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: Color.alphaBlend(
            colors.accent.withValues(alpha: 0.12),
            colors.panel,
          ),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: colors.accent.withValues(alpha: 0.5)),
        ),
        child:
            text.isEmpty
                ? Text(
                  'Starting now',
                  style: number.copyWith(fontSize: 18, height: 1.65),
                )
                : Text.rich(
                  TextSpan(
                    children: [
                      for (final (index, part) in text.split(' ').indexed) ...[
                        if (index > 0) TextSpan(text: '  ', style: unit),
                        TextSpan(
                          text: part.substring(0, part.length - 1),
                          style: number,
                        ),
                        TextSpan(
                          text: ' ${part.substring(part.length - 1)}',
                          style: unit,
                        ),
                      ],
                    ],
                  ),
                  semanticsLabel: 'Starts in $text',
                ),
      ),
    );
  }
}

/// The star of an event still ahead, and what it does.
class EventStarAction extends StatelessWidget {
  const EventStarAction({
    super.key,
    required this.broadcast,
    this.atEnd = false,
  });

  final GroupBroadcast broadcast;

  /// Stands at the right edge of the page.
  final bool atEnd;

  @override
  Widget build(BuildContext context) {
    final compact = isCompactWebLayout(context);
    return Column(
      crossAxisAlignment:
          compact
              ? CrossAxisAlignment.stretch
              : atEnd
              ? CrossAxisAlignment.end
              : CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        _StarEventButton(broadcast: broadcast),
        const SizedBox(height: 6),
        // A star made here reaches the phone; the browser itself stays quiet.
        Text(
          'Round alerts come through the ChessEver phone app.',
          textAlign: compact ? TextAlign.center : null,
          style: TextStyle(color: context.chessColors.metadata, fontSize: 12),
        ),
      ],
    );
  }
}

class _StarEventButton extends ConsumerStatefulWidget {
  const _StarEventButton({required this.broadcast});

  final GroupBroadcast broadcast;

  @override
  ConsumerState<_StarEventButton> createState() => _StarEventButtonState();
}

class _StarEventButtonState extends ConsumerState<_StarEventButton> {
  bool _busy = false;
  bool _hovered = false;

  Future<void> _toggle() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await toggleDesktopEventFavorite(
        context: context,
        ref: ref,
        event: GroupEventCardModel.fromGroupBroadcast(
          widget.broadcast,
          const [],
        ),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.chessColors;
    final starred = ref.watch(isEventFavoritedProvider(widget.broadcast.id));
    final compact = isCompactWebLayout(context);
    final ink =
        starred
            ? colors.foreground
            : colors.isLight
            ? colors.panel
            : kBlack3Color;
    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: DesktopKeyboardAction(
        label: starred ? 'Unstar event' : 'Star event',
        selected: starred,
        focusRingRadius: 8,
        onPress: _busy ? null : () => unawaited(_toggle()),
        child: Container(
          constraints: BoxConstraints(minHeight: compact ? 48 : 40),
          padding: const EdgeInsets.symmetric(horizontal: 20),
          decoration: BoxDecoration(
            color:
                starred
                    ? (_hovered ? colors.hover : colors.panel)
                    : (_hovered ? colors.accentHover : colors.accent),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: starred ? colors.divider : Colors.transparent,
            ),
          ),
          child: Row(
            mainAxisSize: compact ? MainAxisSize.max : MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                starred ? Icons.star_rounded : Icons.star_border_rounded,
                size: 20,
                color:
                    starred
                        ? (colors.isLight
                            ? colors.highlight
                            : const Color(0xFFFFC857))
                        : ink,
              ),
              const SizedBox(width: 8),
              Text(
                starred ? 'Starred' : 'Star event',
                style: TextStyle(
                  color: ink,
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The event's days of play in the reader's time zone. Nothing while the
/// rounds load, or when none of them has a time.
class EventScheduleList extends ConsumerStatefulWidget {
  const EventScheduleList({
    super.key,
    required this.event,
    required this.broadcast,
  });

  final EventBeforeStart event;
  final GroupBroadcast broadcast;

  @override
  ConsumerState<EventScheduleList> createState() => _EventScheduleListState();
}

class _EventScheduleListState extends ConsumerState<EventScheduleList> {
  /// The group picked here; null follows the selected category.
  String? _picked;
  (DateTime, TimeControlBucket?)? _openDay;

  @override
  void didUpdateWidget(EventScheduleList oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.event.selectedTourId != widget.event.selectedTourId) {
      _picked = null;
      _openDay = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.chessColors;
    final lanes = _lanesOf(ref, widget.event, widget.broadcast);
    final lane =
        lanes.firstWhereOrNull((lane) => lane.label == _picked) ??
        _laneOf(lanes, widget.event);
    if (lane == null || lane.days.isEmpty) return const SizedBox.shrink();
    final title = Semantics(
      header: true,
      child: Text(
        'Schedule',
        style: TextStyle(
          color: colors.foreground,
          fontSize: 18,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (lanes.length < 2)
          title
        else
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 16,
            runSpacing: 10,
            children: [
              title,
              DesktopSegmentedTabs<String?>(
                tabs: [
                  for (final lane in lanes)
                    DesktopSegmentedTab(
                      value: lane.label,
                      label: lane.label ?? 'All',
                    ),
                ],
                selected: lane.label,
                wrap: lanes.length > 3 || isCompactWebLayout(context),
                height:
                    isCompactWebLayout(context)
                        ? 44
                        : DesktopButtonMetrics.height,
                onChanged:
                    (label) => setState(() {
                      _picked = label;
                      _openDay = null;
                    }),
              ),
            ],
          ),
        const SizedBox(height: 10),
        Container(
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: colors.panel,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: colors.divider),
          ),
          child: Column(
            children: [
              for (final (index, day) in lane.days.indexed) ...[
                if (index > 0) Divider(height: 1, color: colors.divider),
                _DayRow(
                  key: ValueKey((day.date, day.kind)),
                  day: day,
                  showsMonth: lane.days.any(
                    (other) => other.date.month != lane.days.first.date.month,
                  ),
                  open: _openDay == (day.date, day.kind),
                  onToggle:
                      () => setState(() {
                        final key = (day.date, day.kind);
                        _openDay = _openDay == key ? null : key;
                      }),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 10),
        Text(
          'Times are shown in your time zone.',
          style: TextStyle(color: colors.metadata, fontSize: 12),
        ),
      ],
    );
  }
}

/// One day of play; opened, the time of each of its rounds.
class _DayRow extends StatefulWidget {
  const _DayRow({
    super.key,
    required this.day,
    required this.showsMonth,
    required this.open,
    required this.onToggle,
  });

  final EventScheduleDay day;

  /// The event runs into another month, so a day number is not enough.
  final bool showsMonth;
  final bool open;
  final VoidCallback onToggle;

  @override
  State<_DayRow> createState() => _DayRowState();
}

class _DayRowState extends State<_DayRow> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final colors = context.chessColors;
    final day = widget.day;
    final timed = [
      for (final round in day.rounds)
        if (round.startsAt != null) round,
    ];
    final expands = timed.length > 1;
    final kind = switch (day.kind) {
      TimeControlBucket.classical => 'Classical',
      TimeControlBucket.rapid => 'Rapid',
      TimeControlBucket.blitz => 'Blitz',
      null => null,
    };
    final muted = TextStyle(color: colors.secondary, fontSize: 12.5);
    final row = Container(
      constraints: const BoxConstraints(minHeight: 58),
      padding: const EdgeInsets.fromLTRB(14, 8, 14, 8),
      color: expands && _hovered ? colors.hover : null,
      child: Row(
        children: [
          SizedBox(
            width: 40,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(_weekday(day.date), maxLines: 1, style: muted),
                Text(
                  '${day.date.day}',
                  style: TextStyle(
                    color: colors.foreground,
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                if (widget.showsMonth)
                  Text(_months[day.date.month - 1], maxLines: 1, style: muted),
              ],
            ),
          ),
          const SizedBox(width: 14),
          if (day.kind case final bucket?) ...[
            TempoIcon(category: bucket.name, size: 20),
            const SizedBox(width: 14),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  kind ?? day.summary,
                  style: TextStyle(
                    color: colors.foreground,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                if (kind != null) Text(day.summary, style: muted),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Text(
            _clock(day.startsAt),
            style: TextStyle(
              color: colors.foreground,
              fontSize: 14,
              fontWeight: FontWeight.w600,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          const SizedBox(width: 6),
          SizedBox.square(
            dimension: 18,
            child:
                expands
                    ? Icon(
                      widget.open ? FIcons.chevronUp : FIcons.chevronDown,
                      size: 16,
                      color: colors.metadata,
                    )
                    : null,
          ),
        ],
      ),
    );
    if (!expands) return MergeSemantics(child: row);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        MouseRegion(
          onEnter: (_) => setState(() => _hovered = true),
          onExit: (_) => setState(() => _hovered = false),
          child: MergeSemantics(
            child: Semantics(
              expanded: widget.open,
              child: DesktopKeyboardAction(
                label:
                    '${_dayName(day.date)}, ${kind == null ? '' : '$kind, '}'
                    '${day.summary}, ${_clock(day.startsAt)}',
                focusRingRadius: 0,
                onPress: widget.onToggle,
                child: row,
              ),
            ),
          ),
        ),
        if (widget.open)
          Padding(
            padding: const EdgeInsets.fromLTRB(68, 0, 38, 12),
            child: _RoundTimes(rounds: timed),
          ),
      ],
    );
  }
}

/// The rounds of an opened day, read down and then across, in as many
/// columns as fit.
class _RoundTimes extends StatelessWidget {
  const _RoundTimes({required this.rounds});

  final List<EventScheduleRound> rounds;

  @override
  Widget build(BuildContext context) {
    final colors = context.chessColors;
    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = (constraints.maxWidth / 130).floor().clamp(1, 4);
        final perColumn = (rounds.length / columns).ceil();
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (var column = 0; column < columns; column++) ...[
              if (column > 0) const SizedBox(width: 22),
              Expanded(
                child: Column(
                  children: [
                    for (final round in rounds
                        .skip(column * perColumn)
                        .take(perColumn))
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 3),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                round.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: colors.secondary,
                                  fontSize: 12.5,
                                ),
                              ),
                            ),
                            const SizedBox(width: 6),
                            Text(
                              _clock(round.startsAt!),
                              style: TextStyle(
                                color: colors.foreground,
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ],
        );
      },
    );
  }
}
