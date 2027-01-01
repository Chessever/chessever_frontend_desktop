import 'dart:async';
import 'dart:math' as math;

import 'package:chessever/desktop/state/live_event_ids.dart';
import 'package:chessever/providers/live_stream_lifecycle_provider.dart';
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

  /// Whether it may still be named: an answer can be hours old, for example
  /// after the computer slept.
  bool isNextAt(DateTime now) =>
      startsAt.isAfter(now) || isLateStart(startsAt, now);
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
  final best = _nextRound(rounds, begunRoundIds: begunRoundIds, now: now);
  return best == null
      ? null
      : NextRoundInfo(name: best.name, startsAt: best.startsAt!.toLocal());
}

Round? _nextRound(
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
  return best;
}

/// The rounds of [rounds] that [pickNextRound] must know to have begun: every
/// late one, and, once the event is under way, the one it would name. Rounds
/// are played before their planned start too: "Runda 8 in 1h" stood on an
/// event whose Runda 8 was a day old. Null when that cannot be read.
@visibleForTesting
Future<Set<String>?> begunBeforeNext(
  Iterable<Round> rounds, {
  required DateTime now,
  required Future<Set<String>> Function(List<String> roundIds) read,
}) async {
  final late = {
    for (final round in rounds)
      if (round.startsAt case final startsAt? when isLateStart(startsAt, now))
        round.id,
  };
  final underWay = rounds.any(
    (round) => round.startsAt?.isAfter(now) == false,
  );
  final begun = <String>{}, asked = <String>{};
  for (var tries = 0; tries < 4; tries++) {
    final next = _nextRound(
      rounds,
      begunRoundIds: tries == 0 ? late : begun,
      now: now,
    );
    final ask = {
      ...late,
      if (underWay && next != null) next.id,
    }.difference(asked);
    if (ask.isEmpty) break;
    try {
      begun.addAll(await read(ask.toList(growable: false)));
    } catch (e) {
      debugPrint('[eventNextRoundProvider] begun rounds: $e');
      return null;
    }
    asked.addAll(ask);
  }
  return begun;
}

/// Resolves the next round ([pickNextRound]) across every tour that belongs to
/// the given group-broadcast event. Calendar/community events have no rounds
/// in our DB, so we skip the network call for those.
///
/// Two reads, and a third small one once the event is under way. An event in play says so instead: nothing is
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

  final readAt = DateTime.now();
  final seldom = Duration(seconds: 600 + math.Random().nextInt(300));
  NextRoundInfo? next;
  var unsure = false;
  // It may have been played while the app was away.
  ref.listen(liveGameStreamingLifecycleProvider, (_, awake) {
    final now = DateTime.now();
    final startsAt = next?.startsAt;
    if (awake &&
        startsAt != null &&
        !startsAt.isAfter(now) &&
        now.difference(readAt) > const Duration(minutes: 5)) {
      ref.invalidateSelf();
    }
  });
  try {
    final tourRepo = ref.read(tourRepositoryProvider);
    final roundRepo = ref.read(roundRepositoryProvider);
    final tours = await tourRepo.getTourByGroupId(eventId);
    if (tours.isEmpty || disposed) return null;

    final tourIds = tours.map((t) => t.id).toList(growable: false);
    final grouped = await roundRepo.getRoundsByTourIds(tourIds);
    if (disposed) return null;
    final rounds = [for (final section in grouped.values) ...section];

    final now = DateTime.now();
    final known = await begunBeforeNext(
      rounds,
      now: now,
      read: roundRepo.getBegunRoundIds,
    );
    unsure = known == null;
    // Unknown: name no late round rather than one already played.
    final begun =
        known ??
        {
          for (final round in rounds)
            if (round.startsAt case final at? when isLateStart(at, now))
              round.id,
        };
    next = pickNextRound(rounds, begunRoundIds: begun, now: now);
  } catch (e) {
    debugPrint('[eventNextRoundProvider] $eventId: $e');
    if (!disposed) recheck = Timer(seldom, ref.invalidateSelf);
    return null;
  }
  // The words change by themselves at the planned start and at the end of the
  // grace. The round is asked for again only now and then while it is late, in
  // case its start was moved, and once a day before that: spread out, because
  // every open app reaches those moments together.
  if (disposed) return next;
  if (unsure) {
    recheck = Timer(seldom, ref.invalidateSelf);
  } else if (next != null) {
    final untilStart = next.startsAt.difference(readAt);
    final wait = (untilStart.isNegative ? Duration.zero : untilStart) + seldom;
    // A browser fires a timer of more than 24 days at once.
    const day = Duration(days: 1);
    recheck = Timer(wait > day ? day : wait, ref.invalidateSelf);
  }
  return next;
});
