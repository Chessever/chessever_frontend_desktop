import 'package:chessever/screens/tour_detail/games_tour/models/games_app_bar_view_model.dart';

typedef RoundDateResolver = DateTime? Function(GamesAppBarModel model);
typedef RoundHasGames = bool Function(GamesAppBarModel model);
typedef RoundIsFullyPlayed = bool Function(GamesAppBarModel model);
typedef RoundHasStartedActivity = bool Function(GamesAppBarModel model);

/// How far ahead the Board event rail lets a scheduled round jump to the top.
/// The Games tab promotes without a window; see
/// [pickUpcomingRoundForPromotion].
const Duration upcomingRoundPromotionWindow = Duration(hours: 2);

/// Orders an event's rounds (or knockout stage rows) for the Games tab, the
/// round picker and Combined. The contract, shared with the phone (40.5.8):
///
/// * The live, or else the most recent, round is on top: started rounds
///   newest first by their real time. The next round is pinned above them
///   once every started round is played out ([pickUpcomingRoundForPromotion]).
/// * Rounds that have not started follow, soonest first.
/// * A round with no games and no time never moves a real round: with
///   [hasGames] given, it goes last whatever its status says (a stray round
///   a feed left behind, Turkish Championship 2026). A live round keeps its
///   place even before its boards load.
/// * A round with no time sorts after every dated round in either direction,
///   so a newest-first list never opens on an undated row.
/// * Names never decide the order between dated rounds; only plain
///   "Round N" names break a tie or a jump in dates.
List<GamesAppBarModel> sortRoundsForDisplay(
  List<GamesAppBarModel> models, {
  required RoundDateResolver resolveDate,
  RoundHasGames? hasGames,
  RoundIsFullyPlayed? isRoundFullyPlayed,
  RoundHasStartedActivity? hasStartedActivity,
  Duration? promotionWindow,
  DateTime? now,
}) {
  if (models.length <= 1) return List<GamesAppBarModel>.from(models);

  if (hasGames != null) {
    bool isVoid(GamesAppBarModel model) =>
        model.roundStatus != RoundStatus.live &&
        !hasGames(model) &&
        !(hasStartedActivity?.call(model) ?? false) &&
        resolveDate(model) == null;
    final voids = models.where(isVoid).toList();
    if (voids.isNotEmpty && voids.length < models.length) {
      return <GamesAppBarModel>[
        ...sortRoundsForDisplay(
          models.where((model) => !isVoid(model)).toList(),
          resolveDate: resolveDate,
          hasGames: hasGames,
          isRoundFullyPlayed: isRoundFullyPlayed,
          hasStartedActivity: hasStartedActivity,
          promotionWindow: promotionWindow,
          now: now,
        ),
        ...voids,
      ];
    }
  }

  final effectiveNow = now ?? DateTime.now();
  final useGenericRoundOrder = _shouldUseGenericRoundOrder(models);
  bool isStarted(GamesAppBarModel model) => _isStartedRound(
    model,
    effectiveNow,
    resolveDate,
    hasStartedActivity: hasStartedActivity,
  );

  final started = models.where(isStarted).toList()
    ..sort((a, b) {
      // A live round leads even before its boards (and its time) load.
      final aLive = a.roundStatus == RoundStatus.live;
      final bLive = b.roundStatus == RoundStatus.live;
      if (aLive != bLive) return aLive ? -1 : 1;
      if (useGenericRoundOrder) {
        final roundCompare = _compareByGenericRoundNumber(a, b);
        if (roundCompare != 0) return roundCompare;
      }
      return _compareByStart(a, b, false, resolveDate);
    });
  final future = models.where((model) => !isStarted(model)).toList()
    ..sort((a, b) => _compareByStart(a, b, true, resolveDate));
  final promoted = pickUpcomingRoundForPromotion(
    models,
    resolveDate: resolveDate,
    hasGames: hasGames,
    isRoundFullyPlayed: isRoundFullyPlayed,
    hasStartedActivity: hasStartedActivity,
    promotionWindow: promotionWindow,
    now: effectiveNow,
  );

  return <GamesAppBarModel>[
    if (promoted != null) promoted,
    ...started.where((round) => round.id != promoted?.id),
    ...future.where((round) => round.id != promoted?.id),
  ];
}

GamesAppBarModel? pickPreferredRoundForSelection(
  List<GamesAppBarModel> models, {
  required RoundDateResolver resolveDate,
  RoundHasGames? hasGames,
  RoundIsFullyPlayed? isRoundFullyPlayed,
  RoundHasStartedActivity? hasStartedActivity,
  DateTime? now,
}) {
  if (models.isEmpty) return null;

  final effectiveNow = now ?? DateTime.now();
  final allHaveStartTimes = models.every((m) => resolveDate(m) != null);
  final useGenericRoundOrder = _shouldUseGenericRoundOrder(models);

  bool include(GamesAppBarModel model) => hasGames?.call(model) ?? true;

  final liveRounds =
      models
          .where((m) => m.roundStatus == RoundStatus.live && include(m))
          .toList()
        ..sort((a, b) => _compareByStart(a, b, false, resolveDate));
  if (liveRounds.isNotEmpty) {
    return liveRounds.first;
  }

  // The display order pins this round on top, so selection lands on it too,
  // with or without start times.
  final promoted = pickUpcomingRoundForPromotion(
    models,
    resolveDate: resolveDate,
    hasGames: hasGames,
    isRoundFullyPlayed: isRoundFullyPlayed,
    hasStartedActivity: hasStartedActivity,
    now: effectiveNow,
  );
  if (promoted != null) {
    return promoted;
  }

  if (allHaveStartTimes) {
    final startedRounds =
        models
            .where(
              (m) =>
                  _isStartedRound(m, effectiveNow, resolveDate) && include(m),
            )
            .toList()
          ..sort((a, b) {
            if (useGenericRoundOrder) {
              final roundCompare = _compareByGenericRoundNumber(a, b);
              if (roundCompare != 0) return roundCompare;
            }
            return _compareByStart(a, b, false, resolveDate);
          });
    if (startedRounds.isNotEmpty) {
      return startedRounds.first;
    }
  }

  for (final status in const [
    RoundStatus.live,
    RoundStatus.ongoing,
    RoundStatus.completed,
    RoundStatus.upcoming,
  ]) {
    final candidates = models
        .where((m) => m.roundStatus == status && include(m))
        .toList();
    if (candidates.isEmpty) continue;
    candidates.sort((a, b) {
      if (useGenericRoundOrder && status != RoundStatus.upcoming) {
        final roundCompare = _compareByGenericRoundNumber(a, b);
        if (roundCompare != 0) return roundCompare;
      }
      return _compareByStart(a, b, status == RoundStatus.upcoming, resolveDate);
    });
    return candidates.first;
  }

  final fallback = models.where(include);
  if (fallback.isEmpty) return null;
  return fallback.first;
}

/// The round pinned above every other one: the next round, as soon as its
/// boards are published and every round that has started is played out.
///
/// There is no start-time window. Rounds set to "start after previous" have
/// no start time at all (Khelo Chess India 94.0, round 9), and pairings out
/// the evening before are still the next thing to watch. A live round always
/// keeps the top slot.
///
/// [hasStartedActivity], when the caller has it, decides which rounds have
/// started: published pairings are not play, whatever the round's date says.
///
/// [promotionWindow] restores the old schedule gate for a caller that wants
/// it (the Board event rail): only a round starting within it is promoted.
GamesAppBarModel? pickUpcomingRoundForPromotion(
  List<GamesAppBarModel> models, {
  required RoundDateResolver resolveDate,
  RoundHasGames? hasGames,
  RoundIsFullyPlayed? isRoundFullyPlayed,
  RoundHasStartedActivity? hasStartedActivity,
  Duration? promotionWindow,
  DateTime? now,
}) {
  final effectiveNow = now ?? DateTime.now();
  bool include(GamesAppBarModel model) => hasGames?.call(model) ?? true;
  bool fullyPlayed(GamesAppBarModel model) =>
      isRoundFullyPlayed?.call(model) ??
      model.roundStatus == RoundStatus.completed;
  bool started(GamesAppBarModel model) => hasStartedActivity != null
      ? hasStartedActivity(model)
      : _isStartedRound(model, effectiveNow, resolveDate);
  bool insideWindow(GamesAppBarModel model) {
    if (promotionWindow == null) return true;
    final startsAt = resolveDate(model);
    if (startsAt == null) return false;
    final untilStart = startsAt.difference(effectiveNow);
    return untilStart >= Duration.zero && untilStart <= promotionWindow;
  }

  // A live round owns the top slot even when every board loaded for it
  // already reports a result, or none is loaded yet.
  if (models.any((model) => model.roundStatus == RoundStatus.live)) {
    return null;
  }

  final startedRounds = models.where(
    (model) => include(model) && started(model),
  );
  if (startedRounds.isEmpty || !startedRounds.every(fullyPlayed)) return null;

  final nextRounds =
      models
          .where(
            (model) => include(model) && !started(model) && insideWindow(model),
          )
          .toList()
        ..sort((a, b) => _compareByStart(a, b, true, resolveDate));

  return nextRounds.isEmpty ? null : nextRounds.first;
}

bool _isStartedRound(
  GamesAppBarModel model,
  DateTime now,
  RoundDateResolver resolveDate, {
  RoundHasStartedActivity? hasStartedActivity,
}) {
  if (hasStartedActivity?.call(model) ?? false) {
    return true;
  }
  if (model.roundStatus == RoundStatus.live ||
      model.roundStatus == RoundStatus.ongoing ||
      model.roundStatus == RoundStatus.completed) {
    return true;
  }
  final startsAt = resolveDate(model);
  if (startsAt == null) return false;
  return !startsAt.isAfter(now);
}

int _compareByStart(
  GamesAppBarModel a,
  GamesAppBarModel b,
  bool ascending,
  RoundDateResolver resolveDate,
) => compareRoundsByStart(
  a,
  b,
  ascending: ascending,
  resolveDate: resolveDate,
);

/// When a game with this [lastMove] started: at [online], when the feed put
/// its board online, unless that was days ahead.
DateTime startNearLastMove(DateTime? online, DateTime lastMove) =>
    online != null &&
            online.isBefore(lastMove) &&
            lastMove.difference(online) < const Duration(hours: 12)
        ? online
        : lastMove;

/// What a round's own games say about when they were played.
typedef RoundGameTime = ({
  DateTime? dateStart,
  String? timeStart,
  DateTime? lastMoveTime,
});

/// When a round started: as planned, unless all its games were played well
/// before that. Zamenhof Memorial 2026 played Runda 8 the evening before its
/// planned start, and the list had it above Runda 9 as "Today".
DateTime? roundStartFromGames(
  DateTime? planned,
  Iterable<RoundGameTime> games,
) {
  if (planned == null || games.isEmpty) return planned;
  DateTime? first;
  for (final game in games) {
    final last = game.lastMoveTime?.toUtc();
    // Midnight is a day without a time. An hour early is an early start.
    if (last == null ||
        last == DateTime.utc(last.year, last.month, last.day) ||
        planned.difference(last) < const Duration(hours: 1)) {
      return planned;
    }
    final day = game.dateStart?.toIso8601String().split('T').first;
    final began = DateTime.tryParse('${day}T${game.timeStart}Z');
    final start = startNearLastMove(began, last);
    if (first == null || start.isBefore(first)) first = start;
  }
  return first;
}

/// Compares two rounds of an event by start, for every round list (Games
/// tab, round picker, For You). Same rule as the phone.
///
/// A live round leads. A round with no time goes last whichever way the list
/// runs: flipping the whole comparison for newest-first used to lift every
/// undated round to the top (2026 Turkish Championship's four stray rounds,
/// "Armageddon" and "Tiebreak 1 | Game 2", above the Final). Ties, and rounds
/// that both lack a time, fall back to the "Round N" number in the list's
/// direction, then the name.
int compareRoundsByStart(
  GamesAppBarModel a,
  GamesAppBarModel b, {
  required bool ascending,
  required RoundDateResolver resolveDate,
}) {
  final aLive = a.roundStatus == RoundStatus.live;
  final bLive = b.roundStatus == RoundStatus.live;
  if (aLive != bLive) return aLive ? -1 : 1;

  final aStart = resolveDate(a);
  final bStart = resolveDate(b);
  if (aStart == null || bStart == null) {
    if (aStart != null) return -1;
    if (bStart != null) return 1;
    return _compareByGenericRoundNumber(a, b, ascending: ascending);
  }
  final compare = aStart.compareTo(bStart);
  if (compare != 0) return ascending ? compare : -compare;
  return _compareByGenericRoundNumber(a, b, ascending: ascending);
}

bool _shouldUseGenericRoundOrder(List<GamesAppBarModel> models) {
  if (models.every((model) => model.roundStatus == RoundStatus.upcoming)) {
    return false;
  }

  return models.every((model) => _genericRoundNumber(model.name) != null);
}

int _compareByGenericRoundNumber(
  GamesAppBarModel a,
  GamesAppBarModel b, {
  bool ascending = false,
}) {
  final aNumber = _genericRoundNumber(a.name);
  final bNumber = _genericRoundNumber(b.name);
  if (aNumber == null && bNumber == null) return a.name.compareTo(b.name);
  if (aNumber == null) return 1;
  if (bNumber == null) return -1;

  final numberCompare = ascending
      ? aNumber.compareTo(bNumber)
      : bNumber.compareTo(aNumber);
  if (numberCompare != 0) return numberCompare;
  return a.name.compareTo(b.name);
}

int? _genericRoundNumber(String name) {
  final match = RegExp(
    r'^round\s+(\d+)$',
    caseSensitive: false,
  ).firstMatch(name.trim());
  return match == null ? null : int.tryParse(match.group(1)!);
}

/// One source round of a synthetic knockout stage row, as its time reads it.
typedef StageSourceRoundTime = ({DateTime? startsAt, bool hasGames});

/// The time a synthetic knockout stage row is ordered by (phone 40.5.8).
///
/// A stage is as recent as the latest of its rounds that has games. A slot
/// scheduled for later with no boards yet never lifts it: Turkish
/// Championship 2026 put a row of old tiebreaks above the final being played
/// because that row also held the final's 16:00 tiebreak slot. A stage with
/// no games yet is as far off as its first scheduled round. Rounds that have
/// games but no time give null; callers fill it from the games themselves.
DateTime? knockoutStageSortTime(Iterable<StageSourceRoundTime> rounds) {
  DateTime? latestPlayed;
  DateTime? earliestScheduled;
  var anyGames = false;
  for (final round in rounds) {
    final startsAt = round.startsAt;
    if (round.hasGames) {
      anyGames = true;
      if (startsAt != null &&
          (latestPlayed == null || startsAt.isAfter(latestPlayed))) {
        latestPlayed = startsAt;
      }
    }
    if (startsAt != null &&
        (earliestScheduled == null || startsAt.isBefore(earliestScheduled))) {
      earliestScheduled = startsAt;
    }
  }
  return anyGames ? latestPlayed : earliestScheduled;
}
