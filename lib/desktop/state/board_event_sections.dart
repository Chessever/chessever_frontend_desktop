import 'package:flutter/foundation.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/combined/combined_source_policy.dart';
import 'package:chessever/desktop/combined/tour_category_ordering.dart';
import 'package:chessever/repository/supabase/tour/tour.dart';
import 'package:chessever/repository/supabase/tour/tour_repository.dart';
import 'package:chessever/screens/tour_detail/games_tour/models/games_app_bar_view_model.dart';
import 'package:chessever/screens/tour_detail/provider/event_sections_watch.dart';

/// The sections of the event a game on the board belongs to: the Open, the
/// Women, a knockout. In the event page's order.
@immutable
class BoardEventSections {
  const BoardEventSections({
    required this.eventName,
    required this.tours,
    required this.readAt,
  });

  final String eventName;
  final List<TourModel> tours;
  final DateTime readAt;

  bool contains(String tourId) => tours.any((model) => model.tour.id == tourId);

  /// How long after its last known round an event may still gain a section: a
  /// knockout is often added days after the Swiss.
  static const _mayGrowFor = Duration(days: 7);

  /// Whether a list that opens at [now] should look for new sections: not
  /// right after the last look, and not when that look found an event that was
  /// long over. Only a click asks, so this is no steady load.
  bool shouldLookAgain(DateTime now) {
    if (now.difference(readAt) <= kSectionsAgeOnOpen) return false;
    final dates = [for (final model in tours) ...model.tour.dates];
    final limit = readAt.subtract(_mayGrowFor);
    return dates.isEmpty || dates.any((date) => date.isAfter(limit));
  }
}

/// By the id of any section. Fails, or is empty, when there is no such event:
/// a game from the game database carries its event's name as the id.
final boardEventSectionsProvider = FutureProvider.autoDispose
    .family<BoardEventSections, String>((ref, tourId) async {
      final event = await ref
          .read(tourRepositoryProvider)
          .getEventSections(tourId);
      return boardEventSections(
        event?.tours ?? const [],
        eventName: event?.name ?? '',
        openTourId: tourId,
        now: DateTime.now(),
      );
    });

@visibleForTesting
BoardEventSections boardEventSections(
  List<Tour> tours, {
  required String eventName,
  required String openTourId,
  required DateTime now,
}) {
  final models = [
    for (final tour in tours)
      TourModel(
        tour: tour,
        roundStatus:
            tour.dates.isNotEmpty && tour.dates.first.isAfter(now)
                ? RoundStatus.upcoming
                : RoundStatus.completed,
      ),
  ];
  final visible = visibleEventCategories(models);
  return BoardEventSections(
    eventName: eventName,
    tours: sortTourCategoriesForDisplay([
      ...visible,
      // The open game's own section is always there to return to, also the
      // organizer's own "Combined", which the event page leaves out.
      for (final model in models)
        if (model.tour.id == openTourId && !visible.contains(model)) model,
    ], now: now),
    readAt: now,
  );
}
