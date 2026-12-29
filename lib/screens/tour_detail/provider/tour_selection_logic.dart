import 'package:chessever/repository/supabase/tour/tour.dart';
import 'package:chessever/screens/tour_detail/games_tour/models/games_app_bar_view_model.dart';

RoundStatus calculateTourRoundStatus({
  required String tourId,
  required DateTime now,
  required DateTime startDate,
  required DateTime endDate,
  required List<String> liveTourIds,
}) {
  if (now.isBefore(startDate)) {
    return RoundStatus.upcoming;
  } else if (now.isAfter(endDate)) {
    return RoundStatus.completed;
  } else if (liveTourIds.contains(tourId)) {
    return RoundStatus.live;
  } else {
    return RoundStatus.ongoing;
  }
}

Tour? findTourById(List<TourModel> tourModels, String? tourId) {
  if (tourId == null || tourId.isEmpty) {
    return null;
  }

  for (final tourModel in tourModels) {
    if (tourModel.tour.id == tourId) {
      return tourModel.tour;
    }
  }

  return null;
}

typedef OpenableSection =
    ({String id, String slug, List<DateTime> dates, int avgElo, bool isMirror});

/// The section a new opening of an event shows, from its [sections], oldest
/// first. Prefer live play, then the latest stage under way or completed.
///
/// [playing] names sections known to have boards in play. It may be empty:
/// the dates alone tell a finished Rapid from the Blitz that follows it.
OpenableSection? sectionToOpen(
  List<OpenableSection> sections, {
  required DateTime now,
  Set<String> playing = const {},
}) {
  final oldest = sections.firstOrNull;
  if (oldest == null) return null;

  DateTime day(DateTime date) {
    final utc = date.toUtc();
    return DateTime.utc(utc.year, utc.month, utc.day);
  }

  // The last date is the start of the last round, so its whole day counts.
  bool over(OpenableSection section) =>
      section.dates.isNotEmpty && day(now).isAfter(day(section.dates.last));
  bool underWay(OpenableSection section) =>
      section.dates.isNotEmpty &&
      !now.isBefore(section.dates.first) &&
      !over(section);

  final live = [
    for (final section in sections)
      if (playing.contains(section.id) && !over(section)) section,
  ];
  // Open and Women play the same days, but pause at different minutes: a
  // pause in one does not hand the opening to the other.
  bool besideLive(OpenableSection section) =>
      underWay(section) &&
      live.any(
        (other) =>
            other.dates.isNotEmpty &&
            day(other.dates.first) == day(section.dates.first) &&
            day(other.dates.last) == day(section.dates.last),
      );
  final current = [
    for (final section in sections)
      if (live.isEmpty
          ? underWay(section)
          : live.contains(section) || besideLive(section))
        section,
  ];
  // In a break between stages or after the event, keep the latest stage
  // that has started. Never jump ahead to a future section.
  final candidates =
      current.isNotEmpty
          ? current
          : [
            for (final section in sections)
              if (section.dates.isNotEmpty &&
                  !now.isBefore(section.dates.first))
                section,
          ];
  if (candidates.isEmpty) return oldest;
  final real = candidates.where((section) => !section.isMirror);
  final choice = real.isEmpty ? candidates : real;
  return choice.reduce((a, b) {
    if (a.dates.isNotEmpty && b.dates.isNotEmpty) {
      final order = day(b.dates.first).compareTo(day(a.dates.first));
      if (order != 0) return order > 0 ? b : a;
    }
    if (a == oldest) return a;
    return b.avgElo > a.avgElo ? b : a;
  });
}

Tour selectDefaultTour({
  required List<TourModel> tourModels,
  required List<String> liveTourIds,
  String? currentSelectedId,
  String? savedTourId,
  String? activityTourId,
  Map<String, DateTime> latestPlayedRoundAtByTourId = const {},
}) {
  final hasStartedTours = tourModels.any(
    (model) => model.roundStatus != RoundStatus.upcoming,
  );

  bool canUseSelection(TourModel model) {
    if (!hasStartedTours) {
      return true;
    }
    return model.roundStatus != RoundStatus.upcoming;
  }

  Tour? findSelectableTour(String? tourId) {
    if (tourId == null || tourId.isEmpty) {
      return null;
    }

    for (final model in tourModels) {
      if (model.tour.id == tourId && canUseSelection(model)) {
        return model.tour;
      }
    }

    return null;
  }

  final currentTour = findSelectableTour(currentSelectedId);
  if (currentTour != null) {
    return currentTour;
  }

  // A mirror tour ("Combined") republishes the sections' games, so it is live
  // whenever any section is and can carry the event's top avg_elo. It stays
  // reachable as a tab but is never the default while a real section exists.
  final sectionModels =
      tourModels.where((model) => !model.tour.isMirror).toList();
  if (sectionModels.isNotEmpty && sectionModels.length < tourModels.length) {
    return selectDefaultTour(
      tourModels: sectionModels,
      liveTourIds: liveTourIds,
      savedTourId: savedTourId,
      activityTourId: activityTourId,
      latestPlayedRoundAtByTourId: latestPlayedRoundAtByTourId,
    );
  }

  final liveModels =
      tourModels
          .where((model) => model.roundStatus == RoundStatus.live)
          .toList()
        ..sort(
          (a, b) => _compareLiveTourPriority(
            a,
            b,
            latestPlayedRoundAtByTourId: latestPlayedRoundAtByTourId,
          ),
        );
  if (liveModels.isNotEmpty) {
    return liveModels.first.tour;
  }

  final latestPlayedModels =
      tourModels
          .where(
            (model) =>
                canUseSelection(model) &&
                latestPlayedRoundAtByTourId.containsKey(model.tour.id),
          )
          .toList()
        ..sort(
          (a, b) => _compareTourRelevance(
            a,
            b,
            latestPlayedRoundAtByTourId: latestPlayedRoundAtByTourId,
            activityTourId: activityTourId,
          ),
        );
  if (latestPlayedModels.isNotEmpty) {
    return latestPlayedModels.first.tour;
  }

  final activityTour = findSelectableTour(activityTourId);
  if (activityTour != null) {
    return activityTour;
  }

  final savedTour = findSelectableTour(savedTourId);
  if (savedTour != null) {
    return savedTour;
  }

  final selectableModels =
      hasStartedTours
          ? tourModels
              .where((model) => model.roundStatus != RoundStatus.upcoming)
              .toList()
          : List<TourModel>.from(tourModels);

  if (selectableModels.isNotEmpty) {
    final toursWithDates =
        selectableModels.where((model) => model.tour.dates.isNotEmpty).toList();

    if (toursWithDates.isNotEmpty) {
      final firstStart = toursWithDates.first.tour.dates.first;
      final allSameStart = toursWithDates.every(
        (model) =>
            model.tour.dates.first.year == firstStart.year &&
            model.tour.dates.first.month == firstStart.month &&
            model.tour.dates.first.day == firstStart.day,
      );

      if (allSameStart) {
        final withElo =
            toursWithDates.where((model) => model.tour.avgElo != null).toList()
              ..sort((a, b) => b.tour.avgElo!.compareTo(a.tour.avgElo!));
        if (withElo.isNotEmpty) {
          return withElo.first.tour;
        }
      } else {
        toursWithDates.sort((a, b) {
          final dateCompare = b.tour.dates.first.compareTo(a.tour.dates.first);
          if (dateCompare != 0) {
            return dateCompare;
          }
          final aElo = a.tour.avgElo ?? 0;
          final bElo = b.tour.avgElo ?? 0;
          return bElo.compareTo(aElo);
        });
        return toursWithDates.first.tour;
      }
    }

    final withElo =
        selectableModels.where((model) => model.tour.avgElo != null).toList()
          ..sort((a, b) => b.tour.avgElo!.compareTo(a.tour.avgElo!));
    if (withElo.isNotEmpty) {
      return withElo.first.tour;
    }
  }

  final ongoingTours =
      tourModels
          .where((model) => model.roundStatus == RoundStatus.ongoing)
          .toList()
        ..sort((a, b) {
          final aDate =
              a.tour.dates.isNotEmpty ? a.tour.dates.first : DateTime(1970);
          final bDate =
              b.tour.dates.isNotEmpty ? b.tour.dates.first : DateTime(1970);
          return bDate.compareTo(aDate);
        });
  if (ongoingTours.isNotEmpty) {
    return ongoingTours.first.tour;
  }

  final completedTours =
      tourModels
          .where((model) => model.roundStatus == RoundStatus.completed)
          .toList()
        ..sort((a, b) {
          final aDate =
              a.tour.dates.isNotEmpty ? a.tour.dates.last : DateTime(1970);
          final bDate =
              b.tour.dates.isNotEmpty ? b.tour.dates.last : DateTime(1970);
          return bDate.compareTo(aDate);
        });
  if (completedTours.isNotEmpty) {
    return completedTours.first.tour;
  }

  final upcomingTours =
      tourModels
          .where((model) => model.roundStatus == RoundStatus.upcoming)
          .toList()
        ..sort((a, b) {
          final aDate =
              a.tour.dates.isNotEmpty ? a.tour.dates.first : DateTime(1970);
          final bDate =
              b.tour.dates.isNotEmpty ? b.tour.dates.first : DateTime(1970);
          return aDate.compareTo(bDate);
        });
  if (upcomingTours.isNotEmpty) {
    return upcomingTours.first.tour;
  }

  return tourModels.first.tour;
}

int _compareLiveTourPriority(
  TourModel a,
  TourModel b, {
  required Map<String, DateTime> latestPlayedRoundAtByTourId,
}) {
  final eloCompare = (b.tour.avgElo ?? 0).compareTo(a.tour.avgElo ?? 0);
  if (eloCompare != 0) return eloCompare;

  final aLatest = latestPlayedRoundAtByTourId[a.tour.id];
  final bLatest = latestPlayedRoundAtByTourId[b.tour.id];
  if (aLatest != null && bLatest != null) {
    final latestCompare = bLatest.compareTo(aLatest);
    if (latestCompare != 0) return latestCompare;
  } else if (aLatest != null) {
    return -1;
  } else if (bLatest != null) {
    return 1;
  }

  final aDate = a.tour.dates.isNotEmpty ? a.tour.dates.first : DateTime(1970);
  final bDate = b.tour.dates.isNotEmpty ? b.tour.dates.first : DateTime(1970);
  final dateCompare = bDate.compareTo(aDate);
  if (dateCompare != 0) return dateCompare;
  return a.tour.id.compareTo(b.tour.id);
}

int _compareTourRelevance(
  TourModel a,
  TourModel b, {
  required Map<String, DateTime> latestPlayedRoundAtByTourId,
  required String? activityTourId,
}) {
  final aLatest = latestPlayedRoundAtByTourId[a.tour.id];
  final bLatest = latestPlayedRoundAtByTourId[b.tour.id];
  if (aLatest != null && bLatest != null) {
    final latestCompare = bLatest.compareTo(aLatest);
    if (latestCompare != 0) return latestCompare;
  } else if (aLatest != null) {
    return -1;
  } else if (bLatest != null) {
    return 1;
  }

  if (aLatest == null && bLatest == null) {
    final aHasActivity = a.tour.id == activityTourId;
    final bHasActivity = b.tour.id == activityTourId;
    if (aHasActivity != bHasActivity) return aHasActivity ? -1 : 1;
  }

  final eloCompare = (b.tour.avgElo ?? 0).compareTo(a.tour.avgElo ?? 0);
  if (eloCompare != 0) return eloCompare;

  final aDate = a.tour.dates.isNotEmpty ? a.tour.dates.first : DateTime(1970);
  final bDate = b.tour.dates.isNotEmpty ? b.tour.dates.first : DateTime(1970);
  final dateCompare = bDate.compareTo(aDate);
  if (dateCompare != 0) return dateCompare;
  return a.tour.id.compareTo(b.tour.id);
}
