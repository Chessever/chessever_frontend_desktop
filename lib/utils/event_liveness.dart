/// When an EVENT is live: one rule for every surface of the shell.
///
/// An event is live when the server says so, when its card was classified
/// live, or when its id is in the live event set. That set
/// (`liveGroupBroadcastIdsProvider`) is the union of:
///
/// * the settings ledger (`settings.live_round_ids` through the
///   `get_strict_live_group_broadcast_ids` RPC), written by the data hub;
/// * the RPC's between-games branch (a match whose next game has not begun);
/// * board evidence: an unfinished game with a move inside its time control's
///   window ([isEventLiveFromGameActivity]).
///
/// The third source is what makes Live independent of who writes the boards.
/// Speed Chess Championship is streamed by our own broadcasting service, not
/// pulled from Lichess, and the ledger drops it between games; its boards
/// still say it is live.
library;

/// How long after its newest move an unfinished game keeps its event live.
///
/// The data hub's backend windows (`live_round_freshness.py`): long enough
/// for a legal think in each time control, short enough that a stalled
/// source stops reading as live.
Duration liveGameActivityWindow(String? timeControl) {
  final normalized = (timeControl ?? '').trim().toLowerCase();
  if (normalized.contains('bullet') || normalized.contains('blitz')) {
    return const Duration(minutes: 10);
  }
  if (normalized.contains('rapid')) return const Duration(minutes: 20);
  return const Duration(hours: 2);
}

/// The widest [liveGameActivityWindow]; the games query reads this far back.
const Duration kLiveGameActivityLookback = Duration(hours: 2);

/// Newest move per event among unfinished games, and each event's time
/// control.
class LiveGameActivity {
  const LiveGameActivity({
    this.latestMoveByEvent = const {},
    this.timeControlByEvent = const {},
  });

  final Map<String, DateTime> latestMoveByEvent;
  final Map<String, String?> timeControlByEvent;
}

/// The event and time control of tours already looked up. Both almost never
/// change, so a repeated activity read asks only about tours it has not met.
class LiveTourDirectory {
  LiveTourDirectory({DateTime Function() now = DateTime.now}) : _now = now;

  /// A tour moved to another event, or a corrected time control, is picked
  /// up after this long.
  static const maxAge = Duration(minutes: 10);

  final DateTime Function() _now;
  final Map<String, ({String eventId, String? timeControl, DateTime readAt})>
  _tours = {};

  ({String eventId, String? timeControl})? operator [](String tourId) {
    final tour = _tours[tourId];
    if (tour == null) return null;
    final age = _now().difference(tour.readAt);
    if (age.isNegative || age >= maxAge) return null;
    return (eventId: tour.eventId, timeControl: tour.timeControl);
  }

  void remember(String tourId, {required String eventId, String? timeControl}) {
    _tours[tourId] = (
      eventId: eventId,
      timeControl: timeControl,
      readAt: _now(),
    );
  }
}

/// Whether an unfinished game with a move at [latestMove] keeps its event
/// live at [now]. A move stamped slightly in the future (clock skew) counts.
bool isEventLiveFromGameActivity({
  required DateTime? latestMove,
  required String? timeControl,
  required DateTime now,
}) {
  if (latestMove == null) return false;
  return !now.isAfter(latestMove.add(liveGameActivityWindow(timeControl)));
}

/// The events [activity] proves live at [now], sorted so the live id list
/// only changes when membership does (its consumers re-run on any change).
List<String> liveEventIdsFromGameActivity(
  LiveGameActivity activity, {
  required DateTime now,
}) {
  return <String>[
    for (final entry in activity.latestMoveByEvent.entries)
      if (entry.key.isNotEmpty &&
          isEventLiveFromGameActivity(
            latestMove: entry.value,
            timeControl: activity.timeControlByEvent[entry.key],
            now: now,
          ))
        entry.key,
  ]..sort();
}

/// The one Live rule for an event, whatever wrote its data.
///
/// * [serverState] is chessever.com's card state (`live`, `current`,
///   `upcoming`, `past`). `past` is the archive and is never live.
/// * [isLiveCategory] is a card already classified live.
/// * [eventIds] are the event's group ids, checked against [liveEventIds].
bool isEventLive({
  String? serverState,
  bool isLiveCategory = false,
  Iterable<String> eventIds = const [],
  Set<String> liveEventIds = const {},
}) {
  if (serverState == 'past') return false;
  if (serverState == 'live' || isLiveCategory) return true;
  for (final id in eventIds) {
    if (id.isNotEmpty && liveEventIds.contains(id)) return true;
  }
  return false;
}
