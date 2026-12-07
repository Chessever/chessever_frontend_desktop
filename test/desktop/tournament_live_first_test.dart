import 'dart:async';
import 'dart:io';

import 'package:chessever/desktop/state/tournament_live_first.dart';
import 'package:chessever/providers/group_event_category.dart';
import 'package:chessever/repository/supabase/game/game_repository.dart';
import 'package:chessever/screens/group_event/model/tour_event_card_model.dart';
import 'package:chessever/screens/group_event/providers/live_event_feed.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('desktop chrome tooltips never install a long-press recognizer', () {
    // An ancestor long-press GestureDetector wins the gesture arena over the
    // button's own tap recognizer past kLongPressTimeout, swallowing slow
    // clicks on every tooltipped desktop control.
    final source =
        File('lib/desktop/widgets/desktop_tooltip.dart').readAsStringSync();
    expect(source, contains('longPress: false'));
  });

  test('shows Live first on For You and Current but not Past', () {
    expect(shouldShowTournamentLiveFirst(GroupEventCategory.forYou), isTrue);
    expect(shouldShowTournamentLiveFirst(GroupEventCategory.current), isTrue);
    expect(shouldShowTournamentLiveFirst(GroupEventCategory.past), isFalse);
  });

  test(
    'restored Live-first choice replaces the normal-order default',
    () async {
      final store = _FakeTournamentLiveFirstStore(readValue: true);
      final controller = TournamentLiveFirstController(store);
      addTearDown(controller.dispose);

      expect(controller.state, isFalse);

      await controller.restored;

      expect(controller.state, isTrue);
    },
  );

  test('a user change wins over a late preference restore', () async {
    final store = _DelayedTournamentLiveFirstStore();
    final controller = TournamentLiveFirstController(store);
    addTearDown(controller.dispose);

    await controller.setEnabled(false);
    store.completeRead(true);
    await controller.restored;

    expect(controller.state, isFalse);
    expect(store.writes, [false]);
  });

  test('live-first ordering is stable and keeps every event', () {
    final events = [
      _event('favorite-ongoing', TourEventCategory.ongoing),
      _event('live-a', TourEventCategory.live),
      _event('upcoming', TourEventCategory.upcoming),
      _event('live-b', TourEventCategory.live),
      _event('completed', TourEventCategory.completed),
    ];

    final ordered = orderEventsByLiveCohort(
      events: events,
      cohortIds: const ['live-a', 'live-b'],
    );

    expect(ordered.map((event) => event.id), [
      'live-a',
      'live-b',
      'favorite-ongoing',
      'upcoming',
      'completed',
    ]);
    expect(events.map((event) => event.id), [
      'favorite-ongoing',
      'live-a',
      'upcoming',
      'live-b',
      'completed',
    ]);
  });

  test('the strongest live event leads the promoted cohort', () {
    final events = [
      _event('quiet-ongoing', TourEventCategory.ongoing, maxAvgElo: 2900),
      _event('live-weak', TourEventCategory.live, maxAvgElo: 2400),
      _event('live-strong', TourEventCategory.live, maxAvgElo: 2780),
    ];

    // Cohort ids arrive weakest-first — the realtime live-id stream has no
    // ranking of its own. Average rating decides, not arrival order.
    final ordered = orderEventsByLiveCohort(
      events: events,
      cohortIds: const ['live-weak', 'live-strong'],
    );

    expect(ordered.map((event) => event.id), [
      'live-strong',
      'live-weak',
      'quiet-ongoing',
    ]);
  });

  test('cohort rank follows the house rating rule, engine fields last', () {
    final events = [
      _event('live-engine', TourEventCategory.live, maxAvgElo: 3600),
      _event('live-super', TourEventCategory.live, maxAvgElo: 2800),
      _event('live-club', TourEventCategory.live, maxAvgElo: 2100),
      _event('not-live', TourEventCategory.ongoing, maxAvgElo: 2950),
    ];

    final ordered = orderEventsByLiveCohort(
      events: events,
      cohortIds: const ['live-engine', 'live-super', 'live-club'],
    );

    // Above 3200 is an engine / AI field, so it sorts under the human events
    // exactly as the Current and For You lists rank them.
    expect(ordered.map((event) => event.id), [
      'live-super',
      'live-club',
      'live-engine',
      'not-live',
    ]);
  });

  test('equal-rated live events keep a stable order by title', () {
    final events = [
      _event('zurich-open', TourEventCategory.live, maxAvgElo: 2600),
      _event('amsterdam-open', TourEventCategory.live, maxAvgElo: 2600),
    ];

    final ordered = orderEventsByLiveCohort(
      events: events,
      cohortIds: const ['zurich-open', 'amsterdam-open'],
    );

    expect(ordered.map((event) => event.id), ['amsterdam-open', 'zurich-open']);
  });

  test('fresh live-game activity uses the two-hour games window', () {
    final now = DateTime.utc(2026, 8, 19, 12);

    expect(
      isFreshLiveGame(
        isOngoing: true,
        lastMoveTime: now.subtract(const Duration(minutes: 20)),
        lastMove: 'e2e4',
        now: now,
      ),
      isTrue,
    );
    expect(
      isFreshLiveGame(
        isOngoing: true,
        lastMoveTime: now.subtract(const Duration(hours: 2, minutes: 1)),
        lastMove: 'e2e4',
        now: now,
      ),
      isFalse,
    );
    expect(
      isFreshLiveGame(
        isOngoing: false,
        lastMoveTime: now.subtract(const Duration(minutes: 1)),
        lastMove: 'e2e4',
        now: now,
      ),
      isFalse,
    );
    expect(
      isFreshLiveGame(
        isOngoing: true,
        lastMoveTime: now.subtract(const Duration(minutes: 1)),
        lastMove: '   ',
        now: now,
      ),
      isFalse,
    );
  });

  test('strict live RPC rows keep only non-empty event ids', () {
    expect(
      parseStrictLiveGroupBroadcastIds([
        {'group_broadcast_id': 'event-a'},
        {'group_broadcast_id': ''},
        {'group_broadcast_id': 'event-a'},
        {'other': 'event-b'},
        'ignored',
      ]),
      ['event-a'],
    );
    expect(parseStrictLiveGroupBroadcastIds(null), isEmpty);
  });

  test(
    'Live first reorders from Live-filter IDs even when event badges stay ongoing',
    () {
      final events = [
        _event('favorite-ongoing', TourEventCategory.ongoing),
        _event('live-from-filter', TourEventCategory.ongoing),
        _event('upcoming', TourEventCategory.upcoming),
      ];

      final liveIds = mergeTournamentLiveEventIds(
        configuredIds: const ['live-from-filter'],
        liveFilterIds: const ['live-from-filter'],
      );
      final ordered = orderEventsByLiveCohort(
        events: events,
        cohortIds: liveIds,
      );

      expect(liveFirstGameActivityWindow, const Duration(hours: 8));
      expect(ordered.map((event) => event.id), [
        'live-from-filter',
        'favorite-ongoing',
        'upcoming',
      ]);
    },
  );

  test('disabled live-first ordering preserves the existing order', () {
    final events = [
      _event('favorite-ongoing', TourEventCategory.ongoing),
      _event('live', TourEventCategory.live),
      _event('upcoming', TourEventCategory.upcoming),
    ];

    // Off means the cohort query is never run, so there is no cohort to rank
    // by and the server's canonical page order stands. A live badge on its
    // own must not promote anything.
    final ordered = orderEventsByLiveCohort(
      events: events,
      cohortIds: const <String>[],
    );

    expect(ordered.map((event) => event.id), [
      'favorite-ongoing',
      'live',
      'upcoming',
    ]);
  });

  test('hydrated source returns to personalized order after on then off', () {
    final source = [
      _event('personalized-a', TourEventCategory.ongoing),
      _event('live-b', TourEventCategory.live),
      _event('personalized-c', TourEventCategory.ongoing),
    ];
    final hydrated = mergeLiveEventsPreservingSourceOrder(
      current: source,
      additions: [_event('live-d', TourEventCategory.upcoming)],
      liveIds: const ['live-b', 'live-d'],
    );

    // Off → on → off. Each step is what a fetch in that mode produces: no
    // cohort query while off, the server's ranked cohort while on. Nothing
    // client-side has to remember the personalized order for the last step to
    // match the first.
    final initialOff = orderEventsByLiveCohort(
      events: hydrated,
      cohortIds: const <String>[],
    );
    final enabled = orderEventsByLiveCohort(
      events: hydrated,
      cohortIds: const ['live-b', 'live-d'],
    );
    final disabledAgain = orderEventsByLiveCohort(
      events: hydrated,
      cohortIds: const <String>[],
    );

    expect(initialOff.map((event) => event.id), [
      'personalized-a',
      'live-b',
      'personalized-c',
      'live-d',
    ]);
    expect(enabled.map((event) => event.id), [
      'live-b',
      'live-d',
      'personalized-a',
      'personalized-c',
    ]);
    expect(disabledAgain.map((event) => event.id), [
      'personalized-a',
      'live-b',
      'personalized-c',
      'live-d',
    ]);
    expect(source.map((event) => event.id), [
      'personalized-a',
      'live-b',
      'personalized-c',
    ]);
  });
}

class _FakeTournamentLiveFirstStore implements TournamentLiveFirstStore {
  _FakeTournamentLiveFirstStore({required this.readValue});

  final bool? readValue;
  final List<bool> writes = <bool>[];

  @override
  Future<bool?> read() async => readValue;

  @override
  Future<void> write(bool value) async {
    writes.add(value);
  }
}

class _DelayedTournamentLiveFirstStore implements TournamentLiveFirstStore {
  final _read = Completer<bool?>();
  final List<bool> writes = <bool>[];

  void completeRead(bool? value) => _read.complete(value);

  @override
  Future<bool?> read() => _read.future;

  @override
  Future<void> write(bool value) async {
    writes.add(value);
  }
}

GroupEventCardModel _event(
  String id,
  TourEventCategory category, {
  int maxAvgElo = 2500,
}) {
  return GroupEventCardModel(
    id: id,
    title: id,
    dates: '',
    maxAvgElo: maxAvgElo,
    timeUntilStart: '',
    tourEventCategory: category,
    timeControl: 'Standard',
    endDate: null,
    startDate: null,
  );
}
