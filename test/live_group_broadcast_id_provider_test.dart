import 'dart:async';

import 'package:chessever/repository/supabase/group_broadcast/group_broadcast.dart';
import 'package:chessever/repository/supabase/group_broadcast/group_tour_repository.dart';
import 'package:chessever/repository/supabase/game/game_repository.dart';
import 'package:chessever/repository/supabase/round/round.dart';
import 'package:chessever/repository/supabase/round/round_repository.dart';
import 'package:chessever/repository/supabase/settings/settings.dart';
import 'package:chessever/repository/supabase/settings/settings_repository.dart';
import 'package:chessever/repository/supabase/tour/tour.dart';
import 'package:chessever/repository/supabase/tour/tour_repository.dart';
import 'package:chessever/screens/group_event/providers/live_board_activity.dart';
import 'package:chessever/screens/group_event/providers/live_group_broadcast_id_provider.dart';
import 'package:chessever/utils/event_liveness.dart';
import 'package:flutter/widgets.dart' show AppLifecycleState;
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

class _SilentSettingsRepository implements SettingsRepository {
  @override
  Future<Settings?> getSettings() async => null;

  @override
  Stream<Settings?> subscribeToSettings() => const Stream<Settings?>.empty();

  @override
  Stream<List<String>> subscribeToLiveGroupBroadcastIds() =>
      const Stream<List<String>>.empty();

  @override
  Stream<List<String>> subscribeToLiveRoundIds() =>
      const Stream<List<String>>.empty();

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _StreamingSettingsRepository implements SettingsRepository {
  _StreamingSettingsRepository();

  final StreamController<Settings?> _controller =
      StreamController<Settings?>.broadcast();

  Settings? currentSettings;

  @override
  Future<Settings?> getSettings() async => currentSettings;

  @override
  Stream<Settings?> subscribeToSettings() => _controller.stream;

  void add(Settings? settings) {
    currentSettings = settings;
    _controller.add(settings);
  }

  void addError(Object error) {
    _controller.addError(error, StackTrace.current);
  }

  Future<void> dispose() => _controller.close();

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _FakeGroupBroadcastRepository implements GroupBroadcastRepository {
  _FakeGroupBroadcastRepository({this.broadcasts = const []});

  final List<GroupBroadcast> broadcasts;

  @override
  Future<List<GroupBroadcast>> getGroupBroadcastsByIdsOrNames(
    List<String> identifiers,
  ) async {
    return broadcasts
        .where(
          (broadcast) =>
              identifiers.contains(broadcast.id) ||
              identifiers.contains(broadcast.name),
        )
        .toList(growable: false);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _FakeTourRepository implements TourRepository {
  _FakeTourRepository({this.tours = const []});

  final List<Tour> tours;

  @override
  Future<Map<String, List<Tour>>> getToursByGroupBroadcastIds(
    List<String> groupBroadcastIds,
  ) async {
    final result = <String, List<Tour>>{};
    for (final groupBroadcastId in groupBroadcastIds) {
      result[groupBroadcastId] = tours
          .where((tour) => tour.groupBroadcastId == groupBroadcastId)
          .toList(growable: false);
    }
    return result;
  }

  @override
  Future<List<Tour>> getToursByIds(List<String> tourIds) async {
    return tours
        .where((tour) => tourIds.contains(tour.id))
        .toList(growable: false);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _FakeRoundRepository implements RoundRepository {
  _FakeRoundRepository({this.rounds = const []});

  final List<Round> rounds;

  @override
  Future<List<Round>> getRoundsByIds(List<String> roundIds) async {
    return rounds
        .where((round) => roundIds.contains(round.id))
        .toList(growable: false);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _FakeGameRepository implements GameRepository {
  _FakeGameRepository({
    this.latestMoveTimesByRoundId = const {},
    this.activity = const LiveGameActivity(),
    this.ledger,
  });

  /// The RPC's answer; null makes it fail, for the client-sweep fallback.
  final List<String> Function(List<String> liveRoundIds)? ledger;
  int sweeps = 0;

  /// Holds sweeps back until completed.
  Completer<void>? sweepGate;

  final Map<String, DateTime> latestMoveTimesByRoundId;
  LiveGameActivity activity;

  @override
  Future<LiveGameActivity> getLiveGameActivityByEvent({
    Duration within = const Duration(hours: 2),
    LiveTourDirectory? tours,
  }) async {
    sweeps++;
    await sweepGate?.future;
    return activity;
  }

  @override
  Future<Map<String, DateTime>> getLatestLastMoveTimesByRoundIds(
    List<String> roundIds,
  ) async {
    return {
      for (final roundId in roundIds)
        if (latestMoveTimesByRoundId[roundId] != null)
          roundId: latestMoveTimesByRoundId[roundId]!,
    };
  }

  @override
  Future<List<String>> getStrictLiveGroupBroadcastIds({
    required List<String> liveRoundIds,
    int staleAfterSeconds = 7200,
  }) async {
    if (ledger case final answer?) return answer(liveRoundIds);
    throw StateError('use the client-sweep fallback in this fake');
  }

  @override
  Future<List<String>> getGroupBroadcastIdsWithLiveGames({
    List<String>? eventIds,
    int staleAfterSeconds = 7200,
  }) async {
    return const <String>[];
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

GroupBroadcast _broadcast({
  required String id,
  required String name,
  DateTime? start,
  DateTime? end,
}) {
  return GroupBroadcast(
    id: id,
    createdAt: DateTime(2026, 4, 9, 12),
    name: name,
    search: const <String>[],
    dateStart: start,
    dateEnd: end,
  );
}

Tour _tour({required String id, required String groupBroadcastId}) {
  return Tour.fromJson({
    'id': id,
    'name': 'Tour $id',
    'slug': id,
    'info': {
      'format': 'Swiss',
      'tc': '90+30',
      'players': '',
      'location': 'Test City',
    },
    'created_at': DateTime(2026, 4, 9, 10).toIso8601String(),
    'url': 'https://example.com/$id',
    'tier': 1,
    'dates': [DateTime(2026, 4, 9, 12).toIso8601String()],
    'players': const <Map<String, dynamic>>[],
    'search': const <String>[],
    'group_broadcast_id': groupBroadcastId,
    'avg_elo': 2700,
  });
}

Round _round({
  required String id,
  required String tourId,
  required DateTime startsAt,
}) {
  return Round(
    id: id,
    slug: id,
    tourId: tourId,
    tourSlug: tourId,
    name: 'Round $id',
    createdAt: startsAt.subtract(const Duration(hours: 1)),
    startsAt: startsAt,
    url: 'https://example.com/$id',
  );
}

Settings _settings({
  List<String> liveGroupBroadcastIds = const <String>[],
  List<String> liveRoundIds = const <String>[],
}) {
  return Settings(
    id: 1,
    createdAt: DateTime(2026, 4, 9, 10),
    liveGroupBroadcastIds: liveGroupBroadcastIds,
    liveTourIds: const <String>[],
    liveRoundIds: liveRoundIds,
  );
}

Future<void> _pumpUntil(
  bool Function() condition, {
  String Function()? reason,
}) async {
  for (var i = 0; i < 100; i += 1) {
    if (condition()) {
      return;
    }
    await Future<void>.delayed(const Duration(milliseconds: 1));
  }
  fail(reason?.call() ?? 'condition was not met');
}

ProviderContainer _sweepContainer(
  SettingsRepository settings,
  GameRepository games,
  DateTime Function() now,
) => ProviderContainer(
  overrides: [
    settingsRepositoryProvider.overrideWithValue(settings),
    groupBroadcastRepositoryProvider.overrideWithValue(
      _FakeGroupBroadcastRepository(),
    ),
    tourRepositoryProvider.overrideWithValue(_FakeTourRepository()),
    roundRepositoryProvider.overrideWithValue(_FakeRoundRepository()),
    gameRepositoryProvider.overrideWithValue(games),
    liveBoardActivityProvider.overrideWithValue(LiveBoardActivity(now: now)),
    liveLedgerResolveGapProvider.overrideWithValue(Duration.zero),
  ],
);

void main() {
  test('merges board evidence after the ledger, without duplicates', () {
    expect(
      mergeLiveEventIds(
        ledger: const ['a', ' b ', ''],
        fromBoards: const ['b', 'gb_fqCjSUpE'],
      ),
      ['a', 'b', 'gb_fqCjSUpE'],
    );
  });

  test('empty live-round settings still keep configured live event IDs', () {
    expect(
      fallbackConfiguredLiveGroupBroadcastIds(const [
        'event-a',
        '',
        '  event-b  ',
      ]),
      ['event-a', 'event-b'],
    );
    expect(fallbackConfiguredLiveGroupBroadcastIds(const []), isEmpty);
  });

  group('liveGroupBroadcastIdsProvider', () {
    test(
      'emits a fallback immediately before settings snapshots arrive',
      () async {
        final container = ProviderContainer(
          overrides: [
            settingsRepositoryProvider.overrideWithValue(
              _SilentSettingsRepository(),
            ),
            groupBroadcastRepositoryProvider.overrideWithValue(
              _FakeGroupBroadcastRepository(),
            ),
            tourRepositoryProvider.overrideWithValue(_FakeTourRepository()),
            roundRepositoryProvider.overrideWithValue(_FakeRoundRepository()),
            gameRepositoryProvider.overrideWithValue(_FakeGameRepository()),
          ],
        );
        addTearDown(container.dispose);

        await expectLater(
          container
              .read(liveGroupBroadcastIdsProvider.future)
              .timeout(const Duration(milliseconds: 100)),
          completion(isEmpty),
        );
      },
    );

    // Speed Chess Championship XI (gb_fqCjSUpE) is streamed by our own
    // broadcasting service. On 2026-12-21 17:51 UTC its Quarterfinals round
    // (qhktidXj) was missing from settings.live_round_ids between two games of
    // Nakamura-Nihal while other (Lichess) events stayed in the ledger. Its
    // boards still prove it live: board evidence joins the ledger.
    for (final (name, liveRoundIds) in [
      ('with other live rounds in the ledger', ['lichess-round']),
      ('with an empty ledger', <String>[]),
    ]) {
      test('adds an event whose boards are moving, $name', () async {
        final now = DateTime.now();
        final settingsRepository = _StreamingSettingsRepository();
        final container = ProviderContainer(
          overrides: [
            settingsRepositoryProvider.overrideWithValue(settingsRepository),
            groupBroadcastRepositoryProvider.overrideWithValue(
              _FakeGroupBroadcastRepository(),
            ),
            tourRepositoryProvider.overrideWithValue(_FakeTourRepository()),
            roundRepositoryProvider.overrideWithValue(_FakeRoundRepository()),
            gameRepositoryProvider.overrideWithValue(
              _FakeGameRepository(
                activity: LiveGameActivity(
                  latestMoveByEvent: {
                    'gb_fqCjSUpE': now.subtract(const Duration(minutes: 1)),
                    'stalled_blitz': now.subtract(const Duration(minutes: 25)),
                  },
                  timeControlByEvent: const {
                    'gb_fqCjSUpE': 'blitz',
                    'stalled_blitz': 'blitz',
                  },
                ),
              ),
            ),
          ],
        );
        final emitted = <List<String>>[];
        final subscription = container.listen<AsyncValue<List<String>>>(
          liveGroupBroadcastIdsProvider,
          (_, next) => next.whenData(emitted.add),
          fireImmediately: true,
        );
        addTearDown(subscription.close);
        addTearDown(container.dispose);
        addTearDown(settingsRepository.dispose);

        settingsRepository.add(
          _settings(
            liveGroupBroadcastIds: const ['sunway_sitges_2026'],
            liveRoundIds: liveRoundIds,
          ),
        );
        await _pumpUntil(
          () => emitted.any((ids) => ids.contains('gb_fqCjSUpE')),
          reason: () => 'SCC was not emitted; emitted=$emitted',
        );
        expect(emitted.last, isNot(contains('stalled_blitz')));
      });
    }

    test(
      'keeps the last live ids when Supabase realtime reports a channel error',
      () async {
        final now = DateTime.now();
        final broadcast = _broadcast(
          id: 'event-1',
          name: 'Event One',
          start: now.subtract(const Duration(days: 1)),
          end: now.add(const Duration(days: 1)),
        );
        final tour = _tour(id: 'tour-1', groupBroadcastId: broadcast.id);
        final round = _round(
          id: 'round-1',
          tourId: tour.id,
          startsAt: now.subtract(const Duration(minutes: 45)),
        );
        final settingsRepository = _StreamingSettingsRepository();
        final groupBroadcastRepository = _FakeGroupBroadcastRepository(
          broadcasts: [broadcast],
        );
        final tourRepository = _FakeTourRepository(tours: [tour]);
        final roundRepository = _FakeRoundRepository(rounds: [round]);
        final gameRepository = _FakeGameRepository(
          latestMoveTimesByRoundId: {
            round.id: now.subtract(const Duration(minutes: 5)),
          },
        );
        final container = ProviderContainer(
          overrides: [
            settingsRepositoryProvider.overrideWithValue(settingsRepository),
            groupBroadcastRepositoryProvider.overrideWithValue(
              groupBroadcastRepository,
            ),
            tourRepositoryProvider.overrideWithValue(tourRepository),
            roundRepositoryProvider.overrideWithValue(roundRepository),
            gameRepositoryProvider.overrideWithValue(gameRepository),
          ],
        );
        final emittedIds = <List<String>>[];
        final subscription = container.listen<AsyncValue<List<String>>>(
          liveGroupBroadcastIdsProvider,
          (_, next) => next.whenData(emittedIds.add),
          fireImmediately: true,
        );
        addTearDown(subscription.close);
        addTearDown(container.dispose);
        addTearDown(settingsRepository.dispose);

        await _pumpUntil(
          () => emittedIds.any((ids) => ids.isEmpty),
          reason: () => 'initial fallback was not emitted',
        );

        settingsRepository.add(
          _settings(
            liveGroupBroadcastIds: [broadcast.id],
            liveRoundIds: [round.id],
          ),
        );

        await _pumpUntil(
          () => emittedIds.any(
            (ids) => ids.length == 1 && ids.single == broadcast.id,
          ),
          reason:
              () =>
                  'live event id was not emitted; emitted=$emittedIds '
                  'state=${container.read(liveGroupBroadcastIdsProvider)}',
        );

        settingsRepository.addError(
          Exception(
            'RealtimeSubscribeException(status: '
            'RealtimeSubscribeStatus.channelError, details: null)',
          ),
        );
        await Future<void>.delayed(Duration.zero);

        expect(container.read(liveGroupBroadcastIdsProvider).valueOrNull, [
          broadcast.id,
        ]);
        expect(emittedIds.last, [broadcast.id]);
      },
    );

    group('board sweeps', () {
      late DateTime clock;
      late _StreamingSettingsRepository settings;
      late _FakeGameRepository games;
      late ProviderContainer container;
      late List<List<String>> emitted;

      LiveGameActivity moving(List<String> events) => LiveGameActivity(
        latestMoveByEvent: {
          for (final id in events)
            id: clock.subtract(const Duration(minutes: 1)),
        },
        timeControlByEvent: {for (final id in events) id: 'blitz'},
      );

      void rounds(List<String> ids) =>
          settings.add(_settings(liveRoundIds: ids));

      setUp(() {
        clock = DateTime(2026, 12, 22, 12);
        settings =
            _StreamingSettingsRepository()
              ..currentSettings = _settings(liveRoundIds: const ['a']);
        // Round "a" makes event "a" live, and so on.
        games = _FakeGameRepository(ledger: (rounds) => rounds);
        emitted = [];
        container = _sweepContainer(settings, games, () => clock);
      });
      tearDown(() async {
        container.dispose();
        await settings.dispose();
      });

      ProviderSubscription<AsyncValue<List<String>>> listen() =>
          container.listen<AsyncValue<List<String>>>(
            liveGroupBroadcastIdsProvider,
            (_, next) => next.whenData(emitted.add),
            fireImmediately: true,
          );

      test('live-round changes reuse the last sweep', () async {
        games.activity = moving(['scc']);
        listen();
        await pumpEventQueue();
        expect(emitted.last, ['a', 'scc']);
        expect(games.sweeps, 1);

        for (final ids in [
          ['a', 'b'],
          ['a', 'b', 'c'],
          ['a', 'b', 'c', 'd'],
        ]) {
          clock = clock.add(const Duration(seconds: 5));
          rounds(ids);
          await pumpEventQueue();
          expect(emitted.last, [...ids, 'scc']);
        }
        expect(games.sweeps, 1);
      });

      // The server rewrote the same ids in a new order every few seconds
      // during Titled Tuesday; each rewrite cost every open tab an RPC.
      test(
        'the same live ids in another order are not checked again',
        () async {
          var checks = 0;
          games = _FakeGameRepository(
            ledger: (rounds) {
              checks++;
              return rounds;
            },
          );
          container.dispose();
          container = _sweepContainer(settings, games, () => clock);
          listen();
          await pumpEventQueue();
          void rewrite(List<String> events, List<String> rounds) =>
              settings.add(
                _settings(liveGroupBroadcastIds: events, liveRoundIds: rounds),
              );
          rewrite(['x', 'y'], ['a', 'b']);
          await pumpEventQueue();
          final before = checks;
          rewrite(['y', 'x'], ['b', 'a']);
          rewrite(['x', 'y'], ['b', 'a']);
          await pumpEventQueue();
          expect(checks, before);
          rewrite(['x', 'y'], ['b', 'a', 'c']);
          await pumpEventQueue();
          expect(checks, before + 1);
        },
      );

      test('reused evidence still ages out of its window', () {
        final boards = LiveBoardActivity(now: () => clock);
        games.activity = LiveGameActivity(
          latestMoveByEvent: {
            'scc': clock.subtract(const Duration(minutes: 9, seconds: 40)),
          },
          timeControlByEvent: const {'scc': 'blitz'},
        );
        return boards.refresh(games).then((_) {
          expect(boards.liveEventIds, ['scc']);
          clock = clock.add(const Duration(seconds: 30));
          expect(boards.isDue, isFalse);
          expect(boards.liveEventIds, isEmpty);
        });
      });

      test('reopening an event page does not sweep again', () async {
        final first = listen();
        await pumpEventQueue();
        first.close();
        await pumpEventQueue();
        listen();
        await pumpEventQueue();
        expect(games.sweeps, 1);
        clock = clock.add(kLiveBoardSweepGap);
        rounds(['a', 'b']);
        await pumpEventQueue();
        expect(games.sweeps, 2);
      });

      test('ledger marks do not wait for a slow sweep', () async {
        games
          ..sweepGate = Completer<void>()
          ..activity = moving(['scc']);
        listen();
        await pumpEventQueue();
        expect(emitted.last, ['a']);
        // A change while it runs still ends with the sweep's events.
        rounds(['a', 'b']);
        await pumpEventQueue();
        games.sweepGate!.complete();
        await pumpEventQueue();
        expect(emitted.last, ['a', 'b', 'scc']);
        expect(games.sweeps, 1);
      });

      test(
        'an event the ledger drops is checked on its boards at once',
        () async {
          games.activity = moving(['a', 'b']);
          settings.currentSettings = _settings(liveRoundIds: const ['a', 'b']);
          listen();
          await pumpEventQueue();
          expect(emitted.last, ['a', 'b']);

          // "a" finished; "b" is only between games and still has boards.
          clock = clock.add(const Duration(seconds: 5));
          games.activity = moving(['b']);
          rounds(const []);
          await pumpEventQueue();
          expect(emitted.last, ['b']);
          expect(games.sweeps, 2);
        },
      );

      test('a failed sweep keeps recent evidence, then lets it go', () async {
        games.activity = moving(['scc']);
        listen();
        await pumpEventQueue();
        games.sweepGate =
            Completer<void>()
              ..future.ignore()
              ..completeError(StateError('offline'));
        clock = clock.add(const Duration(minutes: 1));
        rounds(['a', 'b']);
        await pumpEventQueue();
        expect(games.sweeps, 2);
        expect(emitted.last, ['a', 'b', 'scc']);
        clock = clock.add(const Duration(minutes: 5));
        rounds(['a', 'b', 'c']);
        await pumpEventQueue();
        expect(emitted.last, ['a', 'b', 'c']);
      });
    });

    testWidgets('a hidden window stops refreshing and catches up on return', (
      tester,
    ) async {
      final settings = _StreamingSettingsRepository();
      final games = _FakeGameRepository(ledger: (rounds) => rounds);
      var clock = DateTime(2026, 12, 22, 12);
      final container = _sweepContainer(settings, games, () => clock);
      Future<void> minutes(int count) async {
        for (var i = 0; i < count; i++) {
          clock = clock.add(const Duration(minutes: 1));
          await tester.pump(const Duration(minutes: 1));
        }
      }

      void lifecycle(List<AppLifecycleState> states) =>
          states.forEach(tester.binding.handleAppLifecycleStateChanged);

      final subscription = container.listen(
        liveGroupBroadcastIdsProvider,
        (_, __) {},
      );
      await tester.pump();
      expect(games.sweeps, 1);
      await minutes(2);
      expect(games.sweeps, 3);

      lifecycle([AppLifecycleState.inactive, AppLifecycleState.hidden]);
      await minutes(10);
      expect(games.sweeps, 3);

      lifecycle([AppLifecycleState.inactive, AppLifecycleState.resumed]);
      await tester.pump();
      expect(games.sweeps, 4);

      subscription.close();
      container.dispose();
      unawaited(settings.dispose());
      await tester.pump(const Duration(milliseconds: 1));
    });

    test('classifies Supabase realtime subscribe errors as recoverable', () {
      expect(
        isRecoverableRealtimeSettingsStreamError(
          Exception(
            'RealtimeSubscribeException(status: '
            'RealtimeSubscribeStatus.channelError, details: null)',
          ),
        ),
        isTrue,
      );
      expect(
        isRecoverableRealtimeSettingsStreamError(Exception('PostgREST failed')),
        isFalse,
      );
    });
  });

  group('computeStrictLiveGroupBroadcastIds', () {
    final now = DateTime(2026, 4, 9, 18);
    final broadcast = _broadcast(
      id: 'event-1',
      name: 'Event One',
      start: now.subtract(const Duration(days: 1)),
      end: now.add(const Duration(days: 1)),
    );
    final tour = _tour(id: 'tour-1', groupBroadcastId: broadcast.id);
    final round = _round(
      id: 'round-1',
      tourId: tour.id,
      startsAt: now.subtract(const Duration(minutes: 45)),
    );
    final toursByBroadcastId = <String, List<Tour>>{
      broadcast.id: [tour],
    };

    test('keeps event live when a live round has a recent move', () {
      final result = computeStrictLiveGroupBroadcastIds(
        broadcasts: [broadcast],
        configuredLiveEntries: [broadcast.id],
        toursByGroupBroadcastId: toursByBroadcastId,
        liveRounds: [round],
        latestMoveTimesByRoundId: {
          round.id: now.subtract(const Duration(minutes: 10)),
        },
        now: now,
      );

      expect(result, [broadcast.id]);
    });

    test('drops event when the latest move is older than two hours', () {
      final result = computeStrictLiveGroupBroadcastIds(
        broadcasts: [broadcast],
        configuredLiveEntries: [broadcast.id],
        toursByGroupBroadcastId: toursByBroadcastId,
        liveRounds: [round],
        latestMoveTimesByRoundId: {
          round.id: now.subtract(const Duration(hours: 2, minutes: 1)),
        },
        now: now,
      );

      expect(result, isEmpty);
    });

    test('uses the round start time when no move has arrived yet', () {
      final freshRound = _round(
        id: 'round-2',
        tourId: tour.id,
        startsAt: now.subtract(const Duration(minutes: 90)),
      );

      final staleRound = _round(
        id: 'round-3',
        tourId: tour.id,
        startsAt: now.subtract(const Duration(hours: 3)),
      );

      final freshResult = computeStrictLiveGroupBroadcastIds(
        broadcasts: [broadcast],
        configuredLiveEntries: [broadcast.id],
        toursByGroupBroadcastId: toursByBroadcastId,
        liveRounds: [freshRound],
        latestMoveTimesByRoundId: const <String, DateTime>{},
        now: now,
      );

      final staleResult = computeStrictLiveGroupBroadcastIds(
        broadcasts: [broadcast],
        configuredLiveEntries: [broadcast.id],
        toursByGroupBroadcastId: toursByBroadcastId,
        liveRounds: [staleRound],
        latestMoveTimesByRoundId: const <String, DateTime>{},
        now: now,
      );

      expect(freshResult, [broadcast.id]);
      expect(staleResult, isEmpty);
    });

    test('keeps event live even when the broadcast end date is stale', () {
      final staleScheduleBroadcast = _broadcast(
        id: 'event-2',
        name: 'Event Two',
        start: now.subtract(const Duration(days: 2)),
        end: now.subtract(const Duration(hours: 12)),
      );
      final staleScheduleTour = _tour(
        id: 'tour-2',
        groupBroadcastId: staleScheduleBroadcast.id,
      );
      final staleScheduleRound = _round(
        id: 'round-4',
        tourId: staleScheduleTour.id,
        startsAt: now.subtract(const Duration(hours: 1)),
      );

      final result = computeStrictLiveGroupBroadcastIds(
        broadcasts: [staleScheduleBroadcast],
        configuredLiveEntries: [staleScheduleBroadcast.id],
        toursByGroupBroadcastId: {
          staleScheduleBroadcast.id: [staleScheduleTour],
        },
        liveRounds: [staleScheduleRound],
        latestMoveTimesByRoundId: {
          staleScheduleRound.id: now.subtract(const Duration(minutes: 5)),
        },
        now: now,
      );

      expect(result, [staleScheduleBroadcast.id]);
    });

    test('supports configured live entries that match the event name', () {
      final result = computeStrictLiveGroupBroadcastIds(
        broadcasts: [broadcast],
        configuredLiveEntries: [broadcast.name],
        toursByGroupBroadcastId: toursByBroadcastId,
        liveRounds: [round],
        latestMoveTimesByRoundId: {
          round.id: now.subtract(const Duration(minutes: 5)),
        },
        now: now,
      );

      expect(result, [broadcast.id]);
    });
  });
}
