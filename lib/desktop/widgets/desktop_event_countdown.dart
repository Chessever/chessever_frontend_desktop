import 'package:chessever/desktop/state/signed_out_events_presentation.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/screens/group_event/model/tour_event_card_model.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:chessever/utils/date_time_provider.dart';
import 'package:chessever/widgets/event_card/event_next_round_provider.dart';

/// Whether [event] can still have a next round at [now]. Its planned end is the
/// start of its last round, so an event just past it is not over while that
/// round is late.
@visibleForTesting
bool canHaveNextRound(GroupEventCardModel event, DateTime now) {
  if (event.eventSource != EventSource.lichessBroadcast) return false;
  final end = event.endDate;
  return switch (event.tourEventCategory) {
    TourEventCategory.ongoing || TourEventCategory.upcoming => true,
    TourEventCategory.completed => end != null && isLateStart(end, now),
    TourEventCategory.live => false,
  };
}

/// The round an event card counts down to, if it has one now.
NextRoundInfo? watchCardNextRound(
  BuildContext context,
  WidgetRef ref,
  GroupEventCardModel event,
) {
  final presentation = SignedOutEventsPresentationScope.maybeOf(context);
  final now = presentation?.data?.capturedAt ?? DateTime.now();
  if (!canHaveNextRound(event, now)) return null;
  final next =
      presentation != null
          ? presentation.data?.nextRounds[event.id]
          : ref.watch(eventNextRoundProvider(event.id)).valueOrNull;
  return next != null && next.isNextAt(now) ? next : null;
}

class DesktopEventCountdownLine extends ConsumerWidget {
  const DesktopEventCountdownLine({
    required this.event,
    this.topGap = 0,
    super.key,
  });

  final GroupEventCardModel event;

  /// Space above the line, applied only when the line renders, so a card with
  /// no scheduled round keeps exactly the layout it had without it.
  final double topGap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final nextRound = watchCardNextRound(context, ref, event);
    if (nextRound == null) return const SizedBox.shrink();

    final presentation = SignedOutEventsPresentationScope.maybeOf(context);
    final now = presentation?.data?.capturedAt ?? DateTime.now();
    final ticking =
        presentation == null && TickerMode.valuesOf(context).enabled;
    // Ticking lines read the app's one 1 Hz clock (the live game clocks use it
    // too, so they redraw in the same frame) and rebuild only when their text
    // changes: at midnight while more than a day is left ("tomorrow"), then
    // once a minute, every second in the last hour. Watching the raw tick drew a frame every second for a
    // label that read "3h 12m" for a minute at a time.
    final label =
        ticking
            ? ref.watch(
              dateTimeProvider.select(
                (tick) => desktopRoundStartLabel(
                  roundName: nextRound.name,
                  startsAt: nextRound.startsAt,
                  now: tick.valueOrNull ?? DateTime.now(),
                ),
              ),
            )
            : desktopRoundStartLabel(
              roundName: nextRound.name,
              startsAt: nextRound.startsAt,
              now: now,
            );
    if (label.isEmpty) return const SizedBox.shrink();

    final text = Text(
      label,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        color: context.chessColors.accent,
        fontSize: 10.5,
        fontWeight: FontWeight.w700,
        fontFeatures: [FontFeature.tabularFigures()],
        height: 1.2,
      ),
    );
    // A ticking line repaints each time its text changes; its own layer keeps
    // that off the event card around it.
    final line = ticking ? RepaintBoundary(child: text) : text;
    if (topGap <= 0) return line;
    return Padding(padding: EdgeInsets.only(top: topGap), child: line);
  }
}

@visibleForTesting
String desktopRoundStartLabel({
  required String roundName,
  required DateTime startsAt,
  required DateTime now,
}) {
  final remaining = startsAt.difference(now);
  final cleanRoundName = roundName.trim();
  final prefix = cleanRoundName.isEmpty ? '' : '$cleanRoundName · ';
  if (remaining < -lateRoundGrace) return '';
  if (remaining <= Duration.zero) return '$prefix$lateRoundLabel';
  if (remaining < const Duration(hours: 24)) {
    return '${prefix}starts in ${desktopEventCountdownText(remaining)}';
  }
  return '${prefix}starts ${_desktopEventAbsoluteTime(startsAt, now)}';
}

@visibleForTesting
String desktopEventCountdownText(Duration duration) {
  final totalSeconds = duration.inSeconds.clamp(0, 24 * 3600);
  final hours = totalSeconds ~/ 3600;
  final minutes = (totalSeconds % 3600) ~/ 60;
  final seconds = totalSeconds % 60;

  if (hours > 0) return '${hours}h ${minutes}m';
  if (minutes > 0) return '${minutes}m ${seconds}s';
  return '${seconds}s';
}

String _desktopEventAbsoluteTime(DateTime startsAt, DateTime now) {
  final today = DateTime(now.year, now.month, now.day);
  final startDay = DateTime(startsAt.year, startsAt.month, startsAt.day);
  final dayDelta = startDay.difference(today).inDays;
  final time = '${_twoDigits(startsAt.hour)}:${_twoDigits(startsAt.minute)}';

  if (dayDelta == 1) return 'tomorrow $time';

  const weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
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
  final weekday = weekdays[(startsAt.weekday - 1).clamp(0, 6)];
  final month = months[(startsAt.month - 1).clamp(0, 11)];
  if (startsAt.year == now.year) {
    return '$weekday $month ${startsAt.day}, $time';
  }
  return '$weekday $month ${startsAt.day}, ${startsAt.year}';
}

String _twoDigits(int value) => value.toString().padLeft(2, '0');
