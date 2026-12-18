import 'package:flutter_test/flutter_test.dart';

import 'package:chessever/desktop/events/desktop_events_panes.dart';
import 'package:chessever/desktop/events/desktop_events.dart';

EventDirectoryPage _page(DateTime renderedAt) => EventDirectoryPage({
  'view': 'timeline',
  'groups': [
    {
      'title': 'Live now',
      'cards': [
        {'title': 'League', 'slug': 'league', 'state': 'live'},
      ],
    },
  ],
}, timelineRenderedAt: renderedAt.millisecondsSinceEpoch);

void main() {
  final now = DateTime.utc(2026, 12, 18, 12);

  test('a page the edge served from its stale window is read again soon', () {
    final stale = _page(now.subtract(const Duration(minutes: 5)));
    expect(
      currentDirectoryRefreshDelay(stale, now, now: now, staleRetry: true),
      const Duration(seconds: 4),
    );
    // Once the quick reads are spent, keep the usual 30 s spacing.
    expect(
      currentDirectoryRefreshDelay(stale, now, now: now),
      const Duration(seconds: 30),
    );
  });

  test('a fresh page keeps its minute cadence', () {
    final fresh = _page(now.subtract(const Duration(seconds: 5)));
    expect(
      currentDirectoryRefreshDelay(fresh, null, now: now, staleRetry: true),
      const Duration(seconds: 55),
    );
  });
}
