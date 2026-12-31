import 'package:chessever/repository/supabase/tour/tour.dart';
import 'package:chessever/screens/tour_detail/games_tour/models/games_app_bar_view_model.dart';
import 'package:chessever/utils/event_time_control.dart';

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
    ({
      String id,
      String slug,
      String name,
      List<DateTime> dates,
      int avgElo,
      bool isMirror,
      TimeControlBucket? speed,
    });

final RegExp _women = RegExp(
  r'\b(?:women|womens|woman|girls|ladies|female)\b',
  caseSensitive: false,
);

/// Whether a section's name says that women or girls play in it.
bool isWomensSection(String name) => _women.hasMatch(name);

/// The stronger section first, Open before Women, then a stable order.
int _bySectionStrength(OpenableSection a, OpenableSection b) {
  int women(OpenableSection section) => isWomensSection(section.name) ? 1 : 0;
  for (final order in [
    b.avgElo.compareTo(a.avgElo),
    women(a).compareTo(women(b)),
  ]) {
    if (order != 0) return order;
  }
  return a.id.compareTo(b.id);
}

/// A section the reader chose from an event's Section list, and when.
typedef SectionPick = ({String id, DateTime at});

/// How long a pick counts although another section is on: long enough to go
/// back to where one was, not to miss the Blitz after a day of Rapid.
const pickBesidePlay = Duration(minutes: 30);

/// How long a pick counts while nothing is on.
const pickWithoutPlay = Duration(hours: 12);

/// Whether a section is being played: live, or between its first and last
/// round with an hour on both sides. Its last date is the start of its last
/// round.
bool _isOn(
  OpenableSection section,
  DateTime now,
  Iterable<String> liveTourIds,
) =>
    liveTourIds.contains(section.id) ||
    section.dates.isNotEmpty &&
        !now.isBefore(section.dates.first.subtract(const Duration(hours: 1))) &&
        !now.isAfter(section.dates.last.add(const Duration(hours: 1)));

/// The section a new opening of an event shows.
///
/// A [pick] counts as long as its section is on, however old it is. Beside
/// other play it counts for [pickBesidePlay]; then the section of the same
/// kind that is on opens (Women's Rapid, Women's Blitz). While nothing is on
/// it counts for [pickWithoutPlay]. Without a pick that counts: the strongest
/// live section, then [defaultSection].
///
/// The phone app has the same rule and the same table of cases; change both
/// together. A link names its section itself and never comes here.
OpenableSection? sectionToOpen(
  List<OpenableSection> sections, {
  required DateTime now,
  required Iterable<String> liveTourIds,
  SectionPick? pick,
}) {
  final own = sections.where((section) => !section.isMirror).toList();
  final choice = own.isEmpty ? sections : own;
  // By the live list first: while a last round is played, its section already
  // reads as over by its dates.
  OpenableSection? unpicked(List<OpenableSection> from) {
    final live =
        from.where((section) => liveTourIds.contains(section.id)).toList()
          ..sort(_bySectionStrength);
    return live.firstOrNull ?? defaultSection(from, now) ?? from.firstOrNull;
  }

  final picked = sections.where((section) => section.id == pick?.id);
  if (pick == null || picked.isEmpty) return unpicked(choice);
  if (_isOn(picked.first, now, liveTourIds)) return picked.first;

  final age = now.difference(pick.at);
  final on =
      choice.where((section) => _isOn(section, now, liveTourIds)).toList();
  if (age <= (on.isEmpty ? pickWithoutPlay : pickBesidePlay)) {
    return picked.first;
  }
  final women = isWomensSection(picked.first.name);
  final sameKind =
      on.where((section) => isWomensSection(section.name) == women).toList();
  return unpicked(sameKind.isEmpty ? choice : sameKind);
}

/// The section an event opens on while none is live: the one played next, or,
/// when all are over, the one played last. A section between its first and
/// last round counts as next. Null when none has dates.
OpenableSection? defaultSection(List<OpenableSection> sections, DateTime now) {
  final own = sections.where((section) => !section.isMirror);
  final dated =
      (own.isEmpty ? sections : own)
          .where((section) => section.dates.isNotEmpty)
          .toList();
  if (dated.isEmpty) return null;
  final ahead =
      dated.where((section) => !section.dates.last.isBefore(now)).toList();
  if (ahead.isEmpty) {
    dated.sort((a, b) {
      final byEnd = b.dates.last.compareTo(a.dates.last);
      return byEnd != 0 ? byEnd : _bySectionStrength(a, b);
    });
    return dated.first;
  }
  DateTime next(OpenableSection section) =>
      section.dates.first.isBefore(now) ? now : section.dates.first;
  ahead.sort((a, b) {
    final byNext = next(a).compareTo(next(b));
    return byNext != 0 ? byNext : _bySectionStrength(a, b);
  });
  return ahead.first;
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
