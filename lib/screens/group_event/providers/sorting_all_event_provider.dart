import 'package:chessever/providers/event_favorite_players_provider.dart';
import 'package:chessever/providers/favorite_events_provider.dart';
import 'package:chessever/screens/group_event/model/tour_event_card_model.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

final tournamentSortingServiceProvider =
    AutoDisposeProvider<TournamentSortingService>((ref) {
      return TournamentSortingService(ref);
    });

/// The house rule for "strongest event first", by average rating.
///
/// Events above 3200 are engine / AI fields rather than human ones, so they
/// sort to the bottom instead of dominating the top. Everything else is
/// highest average rating first, with the title breaking ties so equal-rated
/// events keep a stable order between rebuilds.
///
/// Shared so every list that claims to rank by rating ranks the same way —
/// the Current/For You sorts here, and the Live-first cohort in
/// `orderEventsByLiveCohort`.
int compareGroupEventsByRating(GroupEventCardModel a, GroupEventCardModel b) {
  final isHighEloA = a.maxAvgElo > 3200;
  final isHighEloB = b.maxAvgElo > 3200;

  if (isHighEloA && !isHighEloB) return 1;
  if (!isHighEloA && isHighEloB) return -1;

  final eloComparison = b.maxAvgElo.compareTo(a.maxAvgElo);
  if (eloComparison != 0) return eloComparison;

  return a.title.toLowerCase().compareTo(b.title.toLowerCase());
}

/// Promotes admin pins within an already ranked list without disturbing the
/// order of starred events or the relative order of other events.
List<GroupEventCardModel> prioritizePinnedTours(
  List<GroupEventCardModel> tours,
  Set<String> starredIds,
) {
  final starred = <GroupEventCardModel>[];
  final pinned = <GroupEventCardModel>[];
  final rest = <GroupEventCardModel>[];
  for (final tour in tours) {
    if (starredIds.contains(tour.id)) {
      starred.add(tour);
    } else if (tour.pinnedAt != null) {
      pinned.add(tour);
    } else {
      rest.add(tour);
    }
  }
  if (pinned.isEmpty) return tours;

  pinned.sort((a, b) {
    final byPin = b.pinnedAt!.compareTo(a.pinnedAt!);
    return byPin != 0 ? byPin : a.id.compareTo(b.id);
  });
  return [...starred, ...pinned, ...rest];
}

class TournamentSortingService {
  final Ref ref;

  TournamentSortingService(this.ref);

  List<GroupEventCardModel> sortAllTours(
    List<GroupEventCardModel> tours, {
    Map<String, EventFavoritePlayers>? eventFavoritePlayersMap,
    bool prioritizePins = false,
  }) {
    final filteredList = tours.toList();

    filteredList.sort(compareGroupEventsByRating);

    // Apply favorite sorting (favorited events on top)
    return _applyFavoriteSorting(
      filteredList,
      eventFavoritePlayersMap: eventFavoritePlayersMap,
      prioritizePins: prioritizePins,
    );
  }

  List<GroupEventCardModel> sortCalendarEvents(
    List<GroupEventCardModel> tours, {
    Map<String, EventFavoritePlayers>? eventFavoritePlayersMap,
    bool prioritizeFavorites = true,
  }) {
    final filteredList = tours.toList();

    filteredList.sort((a, b) {
      final dateA = a.startDate ?? a.endDate;
      final dateB = b.startDate ?? b.endDate;

      if (dateA != null && dateB != null) {
        return dateA.compareTo(dateB);
      }
      if (dateA != null) return -1;
      if (dateB != null) return 1;
      return 0;
    });

    if (!prioritizeFavorites) {
      return filteredList;
    }

    // Apply favorite sorting (favorited events on top)
    return _applyFavoriteSorting(
      filteredList,
      eventFavoritePlayersMap: eventFavoritePlayersMap,
    );
  }

  List<GroupEventCardModel> sortUpcomingTours(
    List<GroupEventCardModel> tours, {
    Map<String, EventFavoritePlayers>? eventFavoritePlayersMap,
  }) {
    final filteredList = tours.toList();

    filteredList.sort((a, b) {
      // For upcoming tournaments, also sort by maxElo after favorites
      // Special handling for tournaments with maxElo > 3200
      final eloA = a.maxAvgElo;
      final eloB = b.maxAvgElo;

      final isHighEloA = eloA > 3200;
      final isHighEloB = eloB > 3200;

      // If one has high ELO and the other doesn't, put high ELO at the end
      if (isHighEloA && !isHighEloB) return 1;
      if (!isHighEloA && isHighEloB) return -1;

      // If both are high ELO or both are normal ELO, sort by ELO descending
      final eloComparison = eloB.compareTo(eloA);
      if (eloComparison != 0) return eloComparison;

      final daysA = _extractDaysFromTimeUntilStart(a.timeUntilStart);
      final daysB = _extractDaysFromTimeUntilStart(b.timeUntilStart);
      final daysComparison = daysA.compareTo(daysB);
      if (daysComparison != 0) return daysComparison;
      // Finally sort by title
      return a.title.toLowerCase().compareTo(b.title.toLowerCase());
    });

    // Apply favorite sorting (favorited events on top)
    return _applyFavoriteSorting(
      filteredList,
      eventFavoritePlayersMap: eventFavoritePlayersMap,
    );
  }

  /// Finished events by their last day, the newest first. A league between
  /// two rounds is listed in Past too; it comes after them, because the day it
  /// ends is still ahead.
  List<GroupEventCardModel> sortPastTours(
    List<GroupEventCardModel> tours, {
    bool ascending = false,
    DateTime? now,
    Map<String, EventFavoritePlayers>? eventFavoritePlayersMap,
    bool prioritizeFavorites = true,
  }) {
    var sortedTours = <GroupEventCardModel>[];
    sortedTours = tours;
    final today = _day((now ?? DateTime.now()).toUtc());

    sortedTours.sort((a, b) {
      final datesA = _eventDays(a);
      final datesB = _eventDays(b);

      if (datesA == null && datesB == null) return 0;
      if (datesA == null) return 1;
      if (datesB == null) return -1;

      final endDateA = datesA.end;
      final endDateB = datesB.end;

      final runningA = endDateA.isAfter(today);
      if (runningA != endDateB.isAfter(today)) return runningA ? 1 : -1;

      final endComparison = endDateA.compareTo(endDateB);

      if (endComparison != 0) {
        return ascending ? endComparison : -endComparison;
      } else {
        final startDateA = datesA.start;
        final startDateB = datesB.start;
        final startComparison = startDateA.compareTo(startDateB);
        return ascending ? startComparison : -startComparison;
      }
    });

    if (!prioritizeFavorites) {
      return sortedTours;
    }

    // Apply favorite sorting (favorited events on top)
    return _applyFavoriteSorting(
      sortedTours,
      eventFavoritePlayersMap: eventFavoritePlayersMap,
    );
  }

  int _extractDaysFromTimeUntilStart(String txt) {
    if (txt.isEmpty) return 999999;
    final s = txt.trim().toLowerCase().replaceAll('in', '').trim();

    if (s.contains('minute') || s.contains('hour')) return 0;

    final dayMatch = RegExp(r'(\d+)\s*day').firstMatch(s);
    if (dayMatch != null) return int.parse(dayMatch.group(1)!);

    final monMatch = RegExp(r'(\d+)\s*month').firstMatch(s);
    if (monMatch != null) return int.parse(monMatch.group(1)!) * 30;

    final yrMatch = RegExp(r'(\d+)\s*year').firstMatch(s);
    if (yrMatch != null) return int.parse(yrMatch.group(1)!) * 365;

    return 999999;
  }

  List<GroupEventCardModel> sortBasedOnFavorite({
    required List<GroupEventCardModel> tours,
    required List<String> favorites,
    Map<String, EventFavoritePlayers>? eventFavoritePlayersMap,
    Map<String, DateTime>? favoriteTimestamps,
    bool prioritizePins = false,
  }) {
    return _sortWithHeartPriority(
      tours,
      favorites,
      eventFavoritePlayersMap,
      favoriteTimestamps,
      prioritizePins: prioritizePins,
    );
  }

  /// Ranks starred events, optional Current pins, favorite-player events,
  /// and the remaining events in that order.
  List<GroupEventCardModel> _sortWithHeartPriority(
    List<GroupEventCardModel> tours,
    List<String> starredFavorites,
    Map<String, EventFavoritePlayers>? eventFavoritePlayersMap,
    Map<String, DateTime>? favoriteTimestamps, {
    bool prioritizePins = false,
  }) {
    // Get favorite player counts for all events
    final eventFavoritePlayerCounts = <String, int>{};

    if (eventFavoritePlayersMap != null) {
      for (final tour in tours) {
        final data = eventFavoritePlayersMap[tour.id];
        if (data != null && data.hasFavorites) {
          eventFavoritePlayerCounts[tour.id] = data.count;
        }
      }
    }

    final starredEvents = <GroupEventCardModel>[];
    final heartedEvents = <GroupEventCardModel>[];
    final regularEvents = <GroupEventCardModel>[];

    for (final tour in tours) {
      if (starredFavorites.contains(tour.id)) {
        starredEvents.add(tour);
      } else if ((eventFavoritePlayerCounts[tour.id] ?? 0) > 0) {
        heartedEvents.add(tour);
      } else {
        regularEvents.add(tour);
      }
    }

    // Sort starred events by timestamp (most recent first), then by event date
    starredEvents.sort((a, b) {
      final timestampA = favoriteTimestamps?[a.id];
      final timestampB = favoriteTimestamps?[b.id];

      // Primary sort: by favorite timestamp (newest first)
      if (timestampA != null && timestampB != null) {
        final timestampComparison = timestampB.compareTo(timestampA);
        if (timestampComparison != 0) return timestampComparison;
      }

      // If only one has timestamp, prioritize it
      if (timestampA != null) return -1;
      if (timestampB != null) return 1;

      // Tertiary sort: by event date (latest event first)
      // For starred events, use startDate primarily (for upcoming) or endDate (for past)
      final dateA = a.startDate ?? a.endDate;
      final dateB = b.startDate ?? b.endDate;

      if (dateA != null && dateB != null) {
        return dateB.compareTo(dateA); // Latest event first
      }
      if (dateA != null) return -1;
      if (dateB != null) return 1;

      return 0;
    });

    // Sort hearted events by favorite player count (descending), then by ELO average, then by event date
    // High ELO events (>3200, typically engine/AI events) are pushed to bottom of this group
    heartedEvents.sort((a, b) {
      final eloA = a.maxAvgElo;
      final eloB = b.maxAvgElo;
      final isHighEloA = eloA > 3200;
      final isHighEloB = eloB > 3200;

      // First: push high ELO events (engine/AI) to the bottom
      if (isHighEloA && !isHighEloB) return 1;
      if (!isHighEloA && isHighEloB) return -1;

      final countA = eventFavoritePlayerCounts[a.id] ?? 0;
      final countB = eventFavoritePlayerCounts[b.id] ?? 0;

      // Primary sort: by count (more favorites first)
      if (countA != countB) {
        return countB.compareTo(countA);
      }

      // Secondary sort: by max average ELO (higher ELO first when heart counts are equal)
      if (eloA != eloB) {
        return eloB.compareTo(eloA); // Higher ELO first
      }

      // Tertiary sort: by timestamp (if ELOs are also equal, show most recent first)
      final timestampA = favoriteTimestamps?[a.id];
      final timestampB = favoriteTimestamps?[b.id];

      if (timestampA != null && timestampB != null) {
        final timestampComparison = timestampB.compareTo(timestampA);
        if (timestampComparison != 0) return timestampComparison;
      }

      // Quaternary sort: by event date (latest event first)
      final dateA = a.startDate ?? a.endDate;
      final dateB = b.startDate ?? b.endDate;

      if (dateA != null && dateB != null) {
        return dateB.compareTo(dateA); // Latest event first
      }
      if (dateA != null) return -1;
      if (dateB != null) return 1;

      return 0;
    });

    // Sort regular events: push high ELO events (>3200, engine/AI) to bottom, then sort by ELO descending
    regularEvents.sort((a, b) {
      final eloA = a.maxAvgElo;
      final eloB = b.maxAvgElo;
      final isHighEloA = eloA > 3200;
      final isHighEloB = eloB > 3200;

      // First: push high ELO events (engine/AI) to the bottom
      if (isHighEloA && !isHighEloB) return 1;
      if (!isHighEloA && isHighEloB) return -1;

      // Then sort by ELO descending
      if (eloA != eloB) {
        return eloB.compareTo(eloA);
      }

      // Finally by title
      return a.title.toLowerCase().compareTo(b.title.toLowerCase());
    });

    final ranked = [...starredEvents, ...heartedEvents, ...regularEvents];
    return prioritizePins
        ? prioritizePinnedTours(ranked, starredFavorites.toSet())
        : ranked;
  }

  /// Apply favorite sorting to put favorited events on top
  /// Uses the favoriteEventsProvider to get the list of favorited event IDs
  List<GroupEventCardModel> _applyFavoriteSorting(
    List<GroupEventCardModel> tours, {
    Map<String, EventFavoritePlayers>? eventFavoritePlayersMap,
    bool prioritizePins = false,
  }) {
    final favoritesAsync = ref.read(favoriteEventsProvider);

    // If favorites are loading or failed, still check for hearted events
    final favorites = favoritesAsync.valueOrNull;
    final favoriteIds =
        favorites
            ?.map((e) => e.eventId)
            .where((id) => id.isNotEmpty)
            .toList() ??
        <String>[];

    // Build timestamp map for sorting within groups
    final favoriteTimestamps = <String, DateTime>{};
    if (favorites != null) {
      for (final fav in favorites) {
        favoriteTimestamps[fav.eventId] = fav.createdAt;
      }
    }

    // Use updated sortBasedOnFavorite method with heart priority
    return sortBasedOnFavorite(
      tours: tours,
      favorites: favoriteIds,
      eventFavoritePlayersMap: eventFavoritePlayersMap,
      favoriteTimestamps: favoriteTimestamps,
      prioritizePins: prioritizePins,
    );
  }

  /// The calendar days [event] runs, as its card writes them.
  static ({DateTime start, DateTime end})? _eventDays(
    GroupEventCardModel event,
  ) {
    final start = event.startDate ?? event.endDate;
    final end = event.endDate ?? event.startDate;
    if (start == null || end == null) return null;
    return (start: _day(start), end: _day(end));
  }

  static DateTime _day(DateTime date) =>
      DateTime.utc(date.year, date.month, date.day);
}
