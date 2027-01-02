import 'package:chessever/repository/supabase/group_broadcast/group_broadcast.dart';
import 'package:chessever/screens/group_event/model/tour_event_card_model.dart';
import 'package:chessever/screens/group_event/providers/live_event_feed.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('missingLiveEventIds', () {
    test('returns live ids the feed has not loaded yet', () {
      expect(
        missingLiveEventIds(
          knownIds: const ['loaded-a', 'loaded-b', ''],
          liveIds: const ['loaded-a', ' titled-tuesday ', 'loaded-b'],
        ),
        {'titled-tuesday'},
      );
    });

  });

  group('appendUnknownBroadcasts', () {
    test('appends unseen broadcasts and skips duplicates', () {
      final current = [_broadcast('loaded')];
      final merged = appendUnknownBroadcasts(
        current: current,
        incoming: [
          _broadcast('loaded'),
          _broadcast('titled-tuesday'),
          _broadcast('titled-tuesday'),
        ],
      );

      expect(merged.map((broadcast) => broadcast.id), [
        'loaded',
        'titled-tuesday',
      ]);
      expect(current.map((broadcast) => broadcast.id), ['loaded']);
    });
  });

  group('mergeLiveEventsPreservingSourceOrder', () {
    test('refreshes an already-loaded event without moving it', () {
      final current = [
        _event('starred', TourEventCategory.ongoing),
        _event('titled-tuesday', TourEventCategory.upcoming),
        _event('club', TourEventCategory.ongoing),
      ];

      final merged = mergeLiveEventsPreservingSourceOrder(
        current: current,
        liveIds: const ['titled-tuesday'],
      );

      expect(merged.map((event) => event.id), [
        'starred',
        'titled-tuesday',
        'club',
      ]);
      expect(merged[1].tourEventCategory, TourEventCategory.live);
    });

  });
}

GroupBroadcast _broadcast(String id) {
  final now = DateTime.now();
  return GroupBroadcast(
    id: id,
    createdAt: now,
    name: id,
    search: const <String>[],
    maxAvgElo: 2700,
    dateStart: now.subtract(const Duration(hours: 1)),
    dateEnd: now.add(const Duration(hours: 8)),
    timeControl: 'blitz',
  );
}

GroupEventCardModel _event(String id, TourEventCategory category) {
  return GroupEventCardModel(
    id: id,
    title: id,
    dates: '',
    maxAvgElo: 2700,
    timeUntilStart: '',
    tourEventCategory: category,
    timeControl: 'Blitz',
    endDate: DateTime.now().add(const Duration(hours: 8)),
    startDate: DateTime.now().subtract(const Duration(hours: 1)),
  );
}
