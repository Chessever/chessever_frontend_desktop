import 'dart:async';
import 'dart:math' as math;

import 'package:chessever/desktop/state/live_event_ids.dart';
import 'package:chessever/repository/supabase/round/round.dart';
import 'package:chessever/repository/supabase/round/round_repository.dart';
import 'package:chessever/repository/supabase/tour/tour_repository.dart';
import 'package:flutter/foundation.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// How long after its planned start a round nobody has played yet is still
/// the next one. Organizers run late (World Rapid 2026, round 5: 66 minutes);
/// a round that is never played is gone after this.
const Duration lateRoundGrace = Duration(hours: 6);

/// What stands in the countdown's place once the planned start has passed.
const String lateRoundLabel = 'starting soon';

/// Whether [startsAt] has passed, but by no more than [lateRoundGrace].
bool isLateStart(DateTime startsAt, DateTime now) =>
    !startsAt.isAfter(now) && now.difference(startsAt) <= lateRoundGrace;

class NextRoundInfo {
  final String name;

  /// Planned start, local time. In the past for a round that is late.
  final DateTime startsAt;

  const NextRoundInfo({required this.name, required this.startsAt});
}

/// The next round of an event, from the [rounds] of all its sections: the
/// earliest planned one that has not begun and is at most [lateRoundGrace]
/// late, so a late round comes before every future one. On equal starts the
/// first in [rounds] wins.
///
/// [begunRoundIds] are the rounds with a move or a result in any game.
/// The phone app follows the same rule.
NextRoundInfo? pickNextRound(
  Iterable<Round> rounds, {
  required Set<String> begunRoundIds,
  required DateTime now,
}) {
  Round? best;
  for (final round in rounds) {
    final startsAt = round.startsAt;
    if (startsAt == null || begunRoundIds.contains(round.id)) continue;
    if (!startsAt.isAfter(now) && !isLateStart(startsAt, now)) continue;
    if (best == null || startsAt.isBefore(best.startsAt!)) best = round;
  }
  return best == null
      ? null
      : NextRoundInfo(name: best.name, startsAt: best.startsAt!.toLocal());
}

/// Resolves the next round ([pickNextRound]) across every tour that belongs to
/// the given group-broadcast event. Calendar/community events have no rounds
/// in our DB, so we skip the network call for those.
///
/// Two reads, and a third small one only while a round's planned start is less
/// than [lateRoundGrace] ago. An event in play says so instead: nothing is
/// read for it, and its next round is resolved again when play stops.
///
/// Kept for some minutes without a card on screen, so scrolling a card away
/// and back does not show its loading state again. Not for good: it follows
/// the live events, which costs requests of its own.
final eventNextRoundProvider = FutureProvider.autoDispose.family<
  NextRoundInfo?,
  String
>((ref, eventId) async {
  if (eventId.startsWith('cal_event_')) return null;

  final link = ref.keepAlive();
  Timer? unwatched;
  Timer? recheck;
  var disposed = false;
  ref.onCancel(() => unwatched = Timer(const Duration(minutes: 5), link.close));
  ref.onResume(() => unwatched?.cancel());
  ref.onDispose(() {
    disposed = true;
    unwatched?.cancel();
    recheck?.cancel();
  });

  final isLive = ref.watch(
    liveEventIdsProvider.select((ids) => ids.contains(eventId)),
  );
  if (isLive) return null;

  NextRoundInfo? next;
  try {
    final tourRepo = ref.read(tourRepositoryProvider);
    final roundRepo = ref.read(roundRepositoryProvider);
    final tours = await tourRepo.getTourByGroupId(eventId);
    if (tours.isEmpty) return null;

    final tourIds = tours.map((t) => t.id).toList(growable: false);
    final grouped = await roundRepo.getRoundsByTourIds(tourIds);
    final rounds = [for (final section in grouped.values) ...section];

    final now = DateTime.now();
    final overdue = [
      for (final round in rounds)
        if (round.startsAt case final startsAt? when isLateStart(startsAt, now))
          round.id,
    ];
    var begun = const <String>{};
    if (overdue.isNotEmpty) {
      try {
        begun = await roundRepo.getBegunRoundIds(overdue);
      } catch (e) {
        // Unknown: name no late round rather than one already played.
        debugPrint('[eventNextRoundProvider] $eventId begun rounds: $e');
        begun = overdue.toSet();
      }
    }
    next = pickNextRound(rounds, begunRoundIds: begun, now: now);
  } catch (e) {
    debugPrint('[eventNextRoundProvider] $eventId: $e');
    return null;
  }
  if (next == null || disposed) return next;

  // Asked again soon after the planned start, which may have been moved,
  // and when a round nobody played has to make way. Spread over a minute,
  // because every open app reaches the start together.
  final now = DateTime.now();
  final due =
      next.startsAt.isAfter(now)
          ? next.startsAt
          : next.startsAt.add(lateRoundGrace);
  final wait =
      due.difference(now) + Duration(seconds: 5 + math.Random().nextInt(60));
  // A browser fires a timer of more than 24 days at once.
  if (wait < const Duration(days: 1)) {
    recheck = Timer(wait, ref.invalidateSelf);
  }
  return next;
});
