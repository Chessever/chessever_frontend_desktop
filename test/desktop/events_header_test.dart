import 'dart:async';

import 'package:chessever/desktop/panes/tournaments_pane.dart';
import 'package:chessever/providers/group_event_category.dart';
import 'package:chessever/repository/local_storage/group_broadcast/group_broadcast_local_storage.dart';
import 'package:chessever/repository/supabase/group_broadcast/group_broadcast.dart';
import 'package:chessever/screens/group_event/providers/group_event_screen_provider.dart';
import 'package:chessever/screens/group_event/widget/filter_popup/filter_popup_provider.dart';
import 'package:chessever/utils/event_dates.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

class _BroadcastStorage extends GroupBroadcastLocalStorage {
  _BroadcastStorage({
    required super.ref,
    required super.category,
    required this.fetch,
  });
  final Future<List<GroupBroadcast>> Function() fetch;
  @override
  Future<List<GroupBroadcast>> fetchGroupBroadcasts() => fetch();
  @override
  Future<List<GroupBroadcast>> refresh() => fetch();
}

void main() {
  test('broadcast format chips accept web time controls', () {
    expect(broadcastFormat('Standard'), 'standard');
    expect(broadcastFormat('classical'), 'standard');
    expect(broadcastFormat('90+30'), 'standard');
    expect(broadcastFormat('600+5'), 'rapid');
    expect(broadcastFormat('5 min'), 'blitz');
    expect(broadcastFormat('1+0'), isNull);
    expect(broadcastFormat(null), isNull);
  });

  test('event days are one day or one range, the same in every time zone', () {
    final now = DateTime(2026, 12, 25);
    String days(DateTime? start, DateTime? end) =>
        eventDatesLabel(start, end, now: now);
    final evening = DateTime.utc(2026, 12, 20, 23, 30);
    expect(days(DateTime.utc(2026, 12, 20), evening), 'Dec 20');
    expect(days(evening, null), 'Dec 20');
    expect(days(DateTime.utc(2026, 12, 18), evening), 'Dec 18–20');
    expect(days(DateTime.utc(2026, 11, 28), evening), 'Nov 28–Dec 20');
    expect(
      days(DateTime.utc(2026, 11, 15), DateTime.utc(2027, 2, 7)),
      'Nov 15, 2026–Feb 7, 2027',
    );
    expect(
      eventDatesLabel(DateTime.utc(2026, 12, 18), evening),
      'Dec 18–20, 2026',
    );
    expect(days(null, null), '');
  });

  test('Upcoming starts today UTC, falls back to end and respects pins', () {
    final today = DateTime.utc(2026, 12, 13);
    GroupBroadcast event(
      String id, {
      int? start,
      int? end,
      bool pinned = false,
    }) => GroupBroadcast(
      id: id,
      name: id,
      createdAt: today,
      search: const [],
      dateStart: start == null ? null : today.add(Duration(days: start)),
      dateEnd: end == null ? null : today.add(Duration(days: end)),
      pinnedAt: pinned ? today : null,
    );
    final cards = upcomingBroadcastCards([
      event('later', start: 3),
      event('old', start: -1, end: 2),
      event('fallback', end: 1),
      event('today', start: 0),
      event('unknown'),
      event('pinned', start: 4, pinned: true),
    ], today.add(const Duration(hours: 18)));
    expect(cards.map((c) => c.id), ['pinned', 'today', 'fallback', 'later']);
  });

  test(
    'Upcoming filters raw broadcast formats without adding live events',
    () async {
      final start = DateTime.now().toUtc().add(const Duration(days: 2));
      final container = ProviderContainer(
        overrides: [
          groupBroadcastLocalStorage.overrideWith(
            (ref, category) => _BroadcastStorage(
              ref: ref,
              category: category,
              fetch:
                  () async => [
                    for (final control in ['90+30', 'Rapid', 'Blitz'])
                      GroupBroadcast(
                        id: control,
                        name: control,
                        createdAt: start,
                        search: const [],
                        dateStart: start,
                        timeControl: control,
                      ),
                  ],
            ),
          ),
        ],
      );
      addTearDown(container.dispose);
      container.read(selectedGroupCategoryProvider.notifier).state =
          GroupEventCategory.upcoming;
      container
          .read(currentPastAppliedFilterProvider.notifier)
          .state = defaultFilterPopupState.copyWith(
        formatsAndStates: {'standard', 'rapid'},
      );
      final events = container.listen(groupEventScreenProvider, (_, _) {});
      await container.pump();
      expect(events.read().requireValue.map((card) => card.id), [
        '90+30',
        'Rapid',
      ]);
    },
  );

  test(
    'Discovery folds only for a list that still scrolls, unfolds at top',
    () {
      bool next(bool folded, double pixels, {double max = 2000}) =>
          nextDiscoveryFolded(
            folded: folded,
            pixels: pixels,
            minScrollExtent: 0,
            maxScrollExtent: max,
            foldRoom: 226,
          );
      // A small nudge keeps the grid; scrolling on folds it.
      expect(next(false, 10), isFalse);
      expect(next(false, 40), isTrue);
      // Folded stays folded until the very top.
      expect(next(true, 5), isTrue);
      expect(next(true, 0), isFalse);
      // A list that would fit once the grid folds never folds.
      expect(next(false, 120, max: 200), isFalse);
    },
  );
}
