import 'dart:async';
import 'dart:io';

import 'package:chessever/providers/event_pin_refresh_provider.dart';
import 'package:chessever/providers/for_you_games_provider.dart';
import 'package:chessever/providers/for_you_games_logic.dart';
import 'package:chessever/repository/api_utils/api_exceptions.dart';
import 'package:chessever/repository/supabase/game/game_stream_repository.dart';
import 'package:chessever/repository/supabase/game/games.dart';
import 'package:chessever/repository/supabase/round/round.dart';
import 'package:chessever/repository/supabase/round/round_repository.dart';
import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever/screens/tour_detail/games_tour/providers/games_pin_provider.dart';
import 'package:chessever/screens/chessboard/provider/game_pgn_stream_provider.dart';
import 'package:chessever/screens/tour_detail/games_tour/providers/games_tour_provider.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:http/http.dart' show ClientException;

class _FakeForYouPinStorage implements ForYouPinStorage {
  final Map<String, List<String>> pinsByTourId;
  final Map<String, List<String>> unpinnedOverridesByTourId;

  _FakeForYouPinStorage({
    Map<String, List<String>>? initialPins,
    Map<String, List<String>>? initialUnpinnedOverrides,
  }) : pinsByTourId = {
         for (final entry
             in (initialPins ?? const <String, List<String>>{}).entries)
           entry.key: List<String>.from(entry.value),
       },
       unpinnedOverridesByTourId = {
         for (final entry
             in (initialUnpinnedOverrides ?? const <String, List<String>>{})
                 .entries)
           entry.key: List<String>.from(entry.value),
       };

  @override
  Future<void> addPinnedGameId(String tourId, String gameId) async {
    final pins = pinsByTourId.putIfAbsent(tourId, () => <String>[]);
    if (!pins.contains(gameId)) {
      pins.add(gameId);
    }
  }

  @override
  Future<List<String>> getPinnedGameIds(String tourId) async {
    return List<String>.from(pinsByTourId[tourId] ?? const <String>[]);
  }

  @override
  Future<List<String>> getUnpinnedGameIds(String tourId) async {
    return List<String>.from(
      unpinnedOverridesByTourId[tourId] ?? const <String>[],
    );
  }

  @override
  Future<void> removePinnedGameId(String tourId, String gameId) async {
    final pins = pinsByTourId[tourId];
    if (pins == null) {
      return;
    }
    pins.removeWhere((pinnedGameId) => pinnedGameId == gameId);
  }

  @override
  Future<void> addUnpinnedGameId(String tourId, String gameId) async {
    final overrides = unpinnedOverridesByTourId.putIfAbsent(
      tourId,
      () => <String>[],
    );
    if (!overrides.contains(gameId)) {
      overrides.add(gameId);
    }
  }

  @override
  Future<void> removeUnpinnedGameId(String tourId, String gameId) async {
    final overrides = unpinnedOverridesByTourId[tourId];
    if (overrides == null) {
      return;
    }
    overrides.removeWhere((pinnedGameId) => pinnedGameId == gameId);
  }
}

PlayerCard _player(String name) {
  return PlayerCard(
    name: name,
    federation: 'USA',
    title: 'GM',
    rating: 2700,
    countryCode: 'USA',
    team: null,
  );
}

GamesTourModel _game(String id, {String tourId = 'tour-1'}) {
  return GamesTourModel(
    gameId: id,
    whitePlayer: _player('White $id'),
    blackPlayer: _player('Black $id'),
    whiteTimeDisplay: '--:--',
    blackTimeDisplay: '--:--',
    whiteClockCentiseconds: 0,
    blackClockCentiseconds: 0,
    gameStatus: GameStatus.ongoing,
    roundId: 'round-1',
    tourId: tourId,
  );
}

Games _rpcGame({
  required String id,
  required String tourId,
  required String roundId,
  required int avgElo,
  required int boardNr,
}) {
  return Games(
    id: id,
    roundId: roundId,
    roundSlug: roundId,
    tourId: tourId,
    tourSlug: tourId,
    players: [
      Player(
        name: 'White $id',
        title: 'GM',
        rating: 2700,
        fideId: 1,
        fed: 'USA',
        clock: 600,
        team: '',
      ),
      Player(
        name: 'Black $id',
        title: 'GM',
        rating: 2690,
        fideId: 2,
        fed: 'USA',
        clock: 600,
        team: '',
      ),
    ],
    lastMove: 'e2e4',
    status: 'ongoing',
    boardNr: boardNr,
    avgElo: avgElo,
  );
}

ForYouEventGamesSnapshot _snapshot(
  String eventId, {
  String tourId = 'tour-1',
  List<GamesTourModel>? visibleGames,
  List<String> pinnedIds = const <String>[],
  List<String> manualPinnedIds = const <String>[],
  List<String> autoPinnedIds = const <String>[],
  List<String> unpinnedOverrideIds = const <String>[],
  bool hasGames = true,
}) {
  final games =
      visibleGames ??
      (hasGames
          ? [_game('mock-game', tourId: tourId)]
          : const <GamesTourModel>[]);
  return ForYouEventGamesSnapshot(
    eventId: eventId,
    tourId: tourId,
    visibleGames: games,
    pinnedIds: pinnedIds,
    manualPinnedIds: manualPinnedIds,
    autoPinnedIds: autoPinnedIds,
    unpinnedOverrideIds: unpinnedOverrideIds,
  );
}

Round _round({
  required String id,
  required String tourId,
  required DateTime createdAt,
}) {
  return Round(
    id: id,
    slug: id,
    tourId: tourId,
    tourSlug: tourId,
    name: 'Round $id',
    createdAt: createdAt,
    startsAt: createdAt.add(const Duration(hours: 1)),
    url: 'https://example.com/$id',
  );
}

void main() {
  test('desktop refresh and card leaves share all twelve realtime games', () {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    final games = List.generate(12, (i) => _game('game-$i'));
    LiveGamesBatchKey? subscribedKey;
    final container = ProviderContainer(
      overrides: [
        forYouGamesPerEventLimitProvider.overrideWithValue(12),
        shouldStreamProvider.overrideWith((ref) => true),
        forYouEventSnapshotProvider.overrideWith((ref, eventId) {
          return AsyncValue.data(_snapshot(eventId, visibleGames: games));
        }),
        gameUpdatesBatchStreamProvider.overrideWith((ref, key) {
          subscribedKey = key;
          return const Stream.empty();
        }),
      ],
    );
    addTearDown(container.dispose);
    final subscription = container.listen(
      forYouEventGamesWithAutoRefreshProvider('event'),
      (_, __) {},
      fireImmediately: true,
    );
    addTearDown(subscription.close);
    expect(subscribedKey, isNotNull);
    expect(subscribedKey!.gameIds, hasLength(12));
    expect(
      subscribedKey,
      forYouEventLiveBatchKey(
        eventId: 'event',
        tourId: 'tour-1',
        games: games,
        maxGames: 12,
      ),
    );
  });

  test('For You shares one bounded batch that retains terminal rows', () {
    debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    final games = List<GamesTourModel>.generate(
      kDesktopForYouGamesPerEvent + 2,
      (index) =>
          index == 1
              ? _game('game-$index').copyWith(gameStatus: GameStatus.whiteWins)
              : _game('game-$index'),
      growable: false,
    );

    final key = forYouEventLiveBatchKey(
      eventId: 'event-1',
      tourId: 'tour-1',
      games: games,
    );
    final sameKeyForCardLeaves = forYouEventLiveBatchKey(
      eventId: 'event-1',
      tourId: 'tour-1',
      games: games,
    );

    expect(key, sameKeyForCardLeaves);
    expect(key.gameIds, hasLength(kDesktopForYouGamesPerEvent));
    expect(key.gameIds, contains('game-1'));
    expect(key.gameIds, isNot(contains('game-12')));
  });

  TestWidgetsFlutterBinding.ensureInitialized();
  final triggerPinRefreshProvider = Provider.family<void Function(), String?>((
    ref,
    eventId,
  ) {
    return () => bumpEventPinRefreshSignal(ref, eventId);
  });

  test(
    'top-game snapshot keeps one category, deduplicates, and backfills rounds',
    () {
      final snapshot = buildForYouTopGamesSnapshot(
        eventId: 'biel-2026',
        maxGames: 4,
        games: [
          _rpcGame(
            id: 'masters-board-1',
            tourId: 'masters',
            roundId: 'masters-round',
            avgElo: 2604,
            boardNr: 1,
          ),
          _rpcGame(
            id: 'masters-board-1',
            tourId: 'masters',
            roundId: 'masters-round',
            avgElo: 2604,
            boardNr: 1,
          ),
          _rpcGame(
            id: 'open-board-1',
            tourId: 'open',
            roundId: 'open-round',
            avgElo: 2416,
            boardNr: 1,
          ),
          _rpcGame(
            id: 'masters-board-2',
            tourId: 'masters',
            roundId: 'masters-round',
            avgElo: 2604,
            boardNr: 2,
          ),
          _rpcGame(
            id: 'masters-previous-board-1',
            tourId: 'masters',
            roundId: 'masters-previous-round',
            avgElo: 2604,
            boardNr: 1,
          ),
          _rpcGame(
            id: 'masters-previous-board-2',
            tourId: 'masters',
            roundId: 'masters-previous-round',
            avgElo: 2604,
            boardNr: 2,
          ),
        ],
      );

      expect(snapshot.tourId, 'masters');
      expect(snapshot.visibleGames.map((game) => game.gameId), [
        'masters-board-1',
        'masters-board-2',
        'masters-previous-board-1',
        'masters-previous-board-2',
      ]);
      expect(
        snapshot.visibleGames.map((game) => game.gameId).toSet(),
        hasLength(4),
      );
      expect(
        snapshot.visibleGames.every((game) => game.tourId == 'masters'),
        isTrue,
      );
    },
  );

  test('unchanged RPC snapshots preserve cache identity', () {
    final current = <String, ForYouEventGamesSnapshot>{
      'event-1': _snapshot('event-1', visibleGames: [_game('game-1')]),
    };
    final incoming = <String, ForYouEventGamesSnapshot>{
      'event-1': _snapshot('event-1', visibleGames: [_game('game-1')]),
    };

    final merged = mergeForYouTopGameSnapshots(
      current: current,
      incoming: incoming,
      replace: false,
    );

    expect(identical(merged, current), isTrue);
  });

  test('RPC refresh replaces only changed event entries', () {
    final event1 = _snapshot('event-1', visibleGames: [_game('game-1')]);
    final event2 = _snapshot('event-2', visibleGames: [_game('game-2')]);
    final current = <String, ForYouEventGamesSnapshot>{
      'event-1': event1,
      'event-2': event2,
    };

    final merged = mergeForYouTopGameSnapshots(
      current: current,
      incoming: {
        'event-1': _snapshot('event-1', visibleGames: [_game('game-1')]),
        'event-2': _snapshot('event-2', visibleGames: [_game('game-3')]),
      },
      replace: false,
    );

    expect(identical(merged['event-1'], event1), isTrue);
    expect(merged['event-2']?.visibleGames.single.gameId, 'game-3');
  });

  test('a boardless fetch never erases an event that already has boards', () {
    // A live event whose top-game fetch comes back empty (timed-out batch,
    // failed RPC catch path, live refresh racing a round rollover) must keep
    // its last good preview. An empty snapshot collapses the whole For You
    // row, so blanking it here made a live event vanish from the desktop feed.
    final live = _snapshot('event-live', visibleGames: [_game('game-1')]);
    final current = <String, ForYouEventGamesSnapshot>{'event-live': live};
    final incoming = <String, ForYouEventGamesSnapshot>{
      'event-live': _snapshot('event-live', hasGames: false),
    };

    for (final replace in [false, true]) {
      final merged = mergeForYouTopGameSnapshots(
        current: current,
        incoming: incoming,
        replace: replace,
      );

      expect(
        identical(merged['event-live'], live),
        isTrue,
        reason: 'replace: $replace kept no boards for a live event',
      );
      expect(merged['event-live']!.hasGames, isTrue);
    }
  });

  test('an event that never had boards still resolves to an empty snapshot',
      () {
    // The preserve rule above must not stop a genuinely boardless event from
    // resolving — otherwise its row would sit on skeletons forever.
    final merged = mergeForYouTopGameSnapshots(
      current: const <String, ForYouEventGamesSnapshot>{},
      incoming: {'event-empty': _snapshot('event-empty', hasGames: false)},
      replace: true,
    );

    expect(merged.containsKey('event-empty'), isTrue);
    expect(merged['event-empty']!.hasGames, isFalse);
  });

  test('the For You feed keeps a row for every event, hidden or not', () {
    // `_eventVisibility` is a one-way latch: the only code that can mark an
    // event visible again lives inside the section widget. If the ListView
    // sizes itself to the visible subset, a collapsed event unmounts and can
    // never come back — it stays hidden for the whole session, surviving
    // pull-to-refresh and provider invalidation.
    final paneSource =
        File('lib/desktop/panes/tournaments_pane.dart').readAsStringSync();

    expect(
      paneSource,
      contains('1 + events.length + (showTrailingSpinner ? 1 : 0)'),
    );
    expect(
      paneSource,
      isNot(contains('1 + visibleEvents.length + (showTrailingSpinner')),
    );
  });

  test('eventPinRefreshProvider only increments the matching event key', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);

    expect(container.read(eventPinRefreshProvider('event-a')), 0);
    expect(container.read(eventPinRefreshProvider('event-b')), 0);

    container.read(triggerPinRefreshProvider('event-a'))();
    container.read(triggerPinRefreshProvider(''))();
    container.read(triggerPinRefreshProvider(null))();

    expect(container.read(eventPinRefreshProvider('event-a')), 1);
    expect(container.read(eventPinRefreshProvider('event-b')), 0);
  });

  test('live round id changes invalidate For You snapshots', () {
    expect(
      shouldRefreshForYouSnapshotsForLiveRoundIds(null, const <String>[]),
      isFalse,
    );
    expect(
      shouldRefreshForYouSnapshotsForLiveRoundIds(null, const ['round-2']),
      isTrue,
    );
    expect(
      shouldRefreshForYouSnapshotsForLiveRoundIds(
        const ['round-2', 'round-3'],
        const ['round-3', 'round-2'],
      ),
      isFalse,
    );
    expect(
      shouldRefreshForYouSnapshotsForLiveRoundIds(
        const ['round-2'],
        const ['round-3'],
      ),
      isTrue,
    );
  });

  test(
    'live-first network class is not a reportable unexpected Sentry error',
    () {
      final addressFailure = ClientException(
        "Can't assign requested address",
        Uri.parse(
          'https://example.supabase.co/rest/v1/rpc/get_for_you_group_broadcasts',
        ),
      );

      expect(
        shouldReportForYouLiveFirstQueryFailure(addressFailure),
        isFalse,
      );
      expect(
        shouldReportForYouLiveFirstQueryFailure(
          NetworkException('No internet connection'),
        ),
        isFalse,
      );
      expect(
        shouldReportForYouLiveFirstQueryFailure(
          const SocketException('Connection failed'),
        ),
        isFalse,
      );
      expect(
        shouldReportForYouLiveFirstQueryFailure(
          TimeoutException('Future not completed'),
        ),
        isFalse,
      );
      expect(
        shouldReportForYouLiveFirstQueryFailure(Exception('rpc failed')),
        isTrue,
      );
      expect(
        shouldReportForYouLiveFirstQueryFailure(
          StateError('unexpected repository state'),
        ),
        isTrue,
      );
      expect(
        shouldReportForYouLiveFirstQueryFailure(
          GenericApiException('Database error: permission denied'),
        ),
        isTrue,
      );
    },
  );

  test('mergeLiveUpdatesIntoForYouSnapshot patches visible game rows', () {
    const afterE4 =
        'rnbqkbnr/pppppppp/8/8/4P3/8/PPPP1PPP/RNBQKBNR b KQkq - 0 1';
    final baseSnapshot = _snapshot(
      'event-1',
      visibleGames: [_game('game-1'), _game('game-2')],
    );

    final updatedSnapshot = mergeLiveUpdatesIntoForYouSnapshot(
      baseSnapshot,
      const <String, LiveGameUpdate>{
        'game-1': LiveGameUpdate(
          gameId: 'game-1',
          fen: afterE4,
          lastMove: 'e2e4',
          lastMoveTime: '2026-06-30T15:01:02.000Z',
          lastClockWhite: 177,
          lastClockBlack: 180,
          status: '1-0',
        ),
      },
    );

    expect(updatedSnapshot, isNot(same(baseSnapshot)));
    expect(updatedSnapshot.visibleGames[0].fen, afterE4);
    expect(updatedSnapshot.visibleGames[0].lastMove, 'e2e4');
    expect(updatedSnapshot.visibleGames[0].gameStatus, GameStatus.whiteWins);
    expect(updatedSnapshot.visibleGames[0].whiteClockSeconds, 177);
    expect(updatedSnapshot.visibleGames[1], same(baseSnapshot.visibleGames[1]));
  });

  test(
    'mergeLiveUpdatesIntoForYouTopGameSnapshotCache preserves other events',
    () {
      const afterE4 =
          'rnbqkbnr/pppppppp/8/8/4P3/8/PPPP1PPP/RNBQKBNR b KQkq - 0 1';
      final eventOneSnapshot = _snapshot(
        'event-1',
        visibleGames: [_game('game-1')],
      );
      final eventTwoSnapshot = _snapshot(
        'event-2',
        visibleGames: [_game('game-2')],
      );
      final cache = <String, ForYouEventGamesSnapshot>{
        'event-1': eventOneSnapshot,
        'event-2': eventTwoSnapshot,
      };

      final updatedCache = mergeLiveUpdatesIntoForYouTopGameSnapshotCache(
        cache,
        'event-1',
        const <String, LiveGameUpdate>{
          'game-1': LiveGameUpdate(
            gameId: 'game-1',
            fen: afterE4,
            lastMove: 'e2e4',
          ),
        },
      );

      expect(updatedCache, isNot(same(cache)));
      expect(updatedCache['event-1']?.visibleGames.single.fen, afterE4);
      expect(updatedCache['event-2'], same(eventTwoSnapshot));
      expect(
        mergeLiveUpdatesIntoForYouTopGameSnapshotCache(
          cache,
          'event-3',
          const <String, LiveGameUpdate>{},
        ),
        same(cache),
      );
    },
  );

  test('mergeEffectivePins keeps legacy ordering when no overrides exist', () {
    final merged = mergeEffectivePins(
      manualPins: const ['game-a', 'game-b'],
      autoPins: const ['game-b', 'game-c'],
      unpinnedOverrides: const [],
    );

    expect(merged, ['game-a', 'game-b', 'game-c']);
  });

  test(
    'groupRoundsByTourIdPreservingOrder sorts each tour by createdAt and keeps empty tours',
    () {
      final now = DateTime(2026, 3, 25, 12);

      final grouped = groupRoundsByTourIdPreservingOrder(
        rounds: [
          _round(
            id: 'tour-b-late',
            tourId: 'tour-b',
            createdAt: now.add(const Duration(hours: 1)),
          ),
          _round(
            id: 'tour-a-late',
            tourId: 'tour-a',
            createdAt: now.add(const Duration(hours: 2)),
          ),
          _round(id: 'tour-a-early', tourId: 'tour-a', createdAt: now),
          _round(
            id: 'tour-b-early',
            tourId: 'tour-b',
            createdAt: now.subtract(const Duration(hours: 1)),
          ),
        ],
        tourIds: const ['tour-a', 'tour-b', 'tour-c'],
      );

      expect(grouped['tour-a']!.map((round) => round.id), [
        'tour-a-early',
        'tour-a-late',
      ]);
      expect(grouped['tour-b']!.map((round) => round.id), [
        'tour-b-early',
        'tour-b-late',
      ]);
      expect(grouped['tour-c'], isEmpty);
    },
  );

  test(
    'forYouPinActionProvider writes manual pins against the provided tour id',
    () async {
      final storage = _FakeForYouPinStorage();
      final container = ProviderContainer(
        overrides: [
          forYouPinStorageProvider.overrideWithValue(storage),
          forYouEventSnapshotProvider.overrideWith((ref, eventId) {
            return AsyncValue.data(_snapshot(eventId));
          }),
        ],
      );
      addTearDown(container.dispose);

      await container
          .read(forYouPinActionProvider)
          .togglePin(eventId: 'event-1', gameId: 'game-1', tourId: 'tour-b');

      expect(storage.pinsByTourId['tour-b'], ['game-1']);
      expect(storage.pinsByTourId['tour-a'], isNull);
      expect(storage.unpinnedOverridesByTourId['tour-b'], isNull);
    },
  );

  test(
    'forYouPinActionProvider removes existing manual pins from the same tour',
    () async {
      final storage = _FakeForYouPinStorage(
        initialPins: {
          'tour-b': ['game-1', 'game-2'],
        },
      );
      final container = ProviderContainer(
        overrides: [
          forYouPinStorageProvider.overrideWithValue(storage),
          forYouEventSnapshotProvider.overrideWith((ref, eventId) {
            return AsyncValue.data(
              _snapshot(
                eventId,
                manualPinnedIds: const ['game-1', 'game-2'],
                pinnedIds: const ['game-1', 'game-2'],
              ),
            );
          }),
        ],
      );
      addTearDown(container.dispose);

      await container
          .read(forYouPinActionProvider)
          .togglePin(eventId: 'event-1', gameId: 'game-1', tourId: 'tour-b');

      expect(storage.pinsByTourId['tour-b'], ['game-2']);
      expect(storage.unpinnedOverridesByTourId['tour-b'], isNull);
    },
  );

  test(
    'forYouPinActionProvider stores persistent unpin overrides for auto-pinned games',
    () async {
      final storage = _FakeForYouPinStorage();
      final container = ProviderContainer(
        overrides: [
          forYouPinStorageProvider.overrideWithValue(storage),
          forYouEventSnapshotProvider.overrideWith((ref, eventId) {
            return AsyncValue.data(
              _snapshot(
                eventId,
                autoPinnedIds: const ['game-1'],
                pinnedIds: const ['game-1'],
              ),
            );
          }),
        ],
      );
      addTearDown(container.dispose);

      await container
          .read(forYouPinActionProvider)
          .togglePin(eventId: 'event-1', gameId: 'game-1', tourId: 'tour-b');

      expect(storage.pinsByTourId['tour-b'], isNull);
      expect(storage.unpinnedOverridesByTourId['tour-b'], ['game-1']);
    },
  );

  test(
    'forYouPinActionProvider re-pins games by clearing the override first',
    () async {
      final storage = _FakeForYouPinStorage(
        initialUnpinnedOverrides: {
          'tour-b': ['game-1'],
        },
      );
      final container = ProviderContainer(
        overrides: [
          forYouPinStorageProvider.overrideWithValue(storage),
          forYouEventSnapshotProvider.overrideWith((ref, eventId) {
            return AsyncValue.data(
              _snapshot(eventId, unpinnedOverrideIds: const ['game-1']),
            );
          }),
        ],
      );
      addTearDown(container.dispose);

      await container
          .read(forYouPinActionProvider)
          .togglePin(eventId: 'event-1', gameId: 'game-1', tourId: 'tour-b');

      expect(storage.pinsByTourId['tour-b'], ['game-1']);
      expect(storage.unpinnedOverridesByTourId['tour-b'], isEmpty);
    },
  );
}
