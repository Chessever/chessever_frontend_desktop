import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/events/visitor_live_feed.dart';
import 'package:chessever/repository/supabase/game/game_repository.dart';
import 'package:chessever/repository/supabase/game/games.dart';
import 'package:chessever/repository/supabase/group_broadcast/group_broadcast.dart';
import 'package:chessever/repository/supabase/group_broadcast/group_tour_repository.dart';
import 'package:chessever/screens/group_event/model/tour_event_card_model.dart';

void main() {
  final now = DateTime.now();
  final live = Games(
    id: 'live',
    tourId: 'tour',
    tourSlug: 'tour',
    roundId: 'round',
    roundSlug: 'round',
    status: '*',
    lastMove: 'e2e4',
    lastMoveTime: now.subtract(const Duration(minutes: 5)),
    fen: 'rnbqkbnr/pppppppp/8/8/4P3/8/PPPP1PPP/RNBQKBNR b KQkq - 0 1',
    players: [
      for (final name in ['White Player', 'Black Player'])
        Player(
          name: name,
          title: '',
          rating: 2400,
          fideId: 0,
          fed: '',
          clock: 0,
          team: '',
        ),
    ],
  );

  ProviderContainer containerFor(_Games games, _Broadcasts broadcasts) {
    final container = ProviderContainer(
      overrides: [
        gameRepositoryProvider.overrideWithValue(games),
        groupBroadcastRepositoryProvider.overrideWithValue(broadcasts),
      ],
    );
    addTearDown(container.dispose);
    final listener = container.listen(visitorLiveFeedProvider, (_, _) {});
    addTearDown(listener.close);
    return container;
  }

  test(
    'visitor Home loads only currently live boards through public reads',
    () async {
      final broadcasts = _Broadcasts();
      final container = containerFor(
        _Games([
          live,
          live.copyWith(id: 'finished', status: '1-0'),
          live.copyWith(id: 'unstarted', lastMove: ''),
          live.copyWith(
            id: 'stale',
            lastMoveTime: now.subtract(const Duration(days: 1)),
          ),
        ]),
        broadcasts,
      );

      final result = await container.read(visitorLiveFeedProvider.future);

      expect(broadcasts.currentReads, 0);
      expect(result.forYouState.hasMore, isFalse);
      expect(
        result.forYouState.events.single.tourEventCategory,
        TourEventCategory.live,
      );
      expect(result.snapshots['event']!.visibleGames.single.gameId, 'live');
    },
  );

  test(
    'visitor Home shows Current event boards when live boards are absent',
    () async {
      final broadcasts = _Broadcasts();
      final finished = live.copyWith(id: 'current-board', status: '1-0');
      final container = containerFor(
        _Games([], currentRows: [finished]),
        broadcasts,
      );

      final result = await container.read(visitorLiveFeedProvider.future);

      expect(broadcasts.currentReads, 1);
      expect(result.forYouState.events.single.id, 'current-event');
      expect(
        result.snapshots['current-event']!.visibleGames.single.gameId,
        'current-board',
      );
    },
  );

  group('match-play round', () {
    Player player(String name, int fideId) => Player(
      name: name,
      title: 'GM',
      rating: 2800,
      fideId: fideId,
      fed: '',
      clock: 0,
      team: '',
    );
    final carlsen = player('Carlsen, Magnus', 1503014);
    final movahed = player('Movahed, Sina', 42520835);
    final caruana = player('Caruana, Fabiano', 2020009);
    final sindarov = player('Sindarov, Javokhir', 14205483);

    Games game(
      String id,
      List<Player> players, {
      required Duration ago,
      String status = '1-0',
      int? board,
    }) => live.copyWith(
      id: id,
      status: status,
      players: players,
      boardNr: board,
      lastMoveTime: now.subtract(ago),
    );

    ForYouPairGameRef ref(String id, List<Player> players) => (
      id: id,
      roundId: 'round',
      fideIds: [for (final p in players) p.fideId],
      whiteName: players[0].name,
      blackName: players[1].name,
    );

    test('fills the row with the live match, then the newest other match, '
        'newest game first, as the signed-in RPC does', () async {
      final liveGame = game(
        'm3',
        [carlsen, movahed],
        ago: const Duration(minutes: 1),
        status: '*',
      );
      final fake = _Games(
        [liveGame],
        pairRows: [
          ref('m3', [carlsen, movahed]),
          ref('m2', [movahed, carlsen]),
          ref('m1', [carlsen, movahed]),
          ref('shell', [movahed, carlsen]),
        ],
        recentRows: [
          liveGame,
          game('m2', [movahed, carlsen], ago: const Duration(minutes: 4)),
          // Another match played in between (an arena round): it still
          // comes after every game of the live match.
          game('o3', [sindarov, caruana], ago: const Duration(minutes: 9)),
          game('m1', [carlsen, movahed], ago: const Duration(minutes: 16)),
          game('o2', [caruana, sindarov], ago: const Duration(hours: 18)),
          game('o1', [sindarov, caruana], ago: const Duration(hours: 19)),
        ],
      );
      final container = containerFor(fake, _Broadcasts());

      final result = await container.read(visitorLiveFeedProvider.future);

      expect(fake.pairReads.single.single.whiteFideId, 1503014);
      expect(fake.recentReads.single, ['round']);
      expect(result.snapshots['event']!.visibleGames.map((g) => g.gameId), [
        'm3',
        'm2',
        'm1',
        'o3',
        'o2',
        'o1',
      ]);
    });

    test(
      'keeps a row whose pairs meet once (single-game rows) as it was',
      () async {
        final first = game(
          'b1',
          [carlsen, movahed],
          ago: const Duration(minutes: 1),
          status: '*',
        );
        final second = game(
          'b2',
          [caruana, sindarov],
          ago: const Duration(minutes: 2),
          status: '*',
        );
        final fake = _Games(
          [first, second],
          pairRows: [
            ref('b1', [carlsen, movahed]),
            ref('b2', [caruana, sindarov]),
          ],
          recentRows: [
            game('old', [carlsen, sindarov], ago: Duration.zero),
          ],
        );
        final container = containerFor(fake, _Broadcasts());

        final result = await container.read(visitorLiveFeedProvider.future);

        expect(fake.pairReads.single, hasLength(2));
        expect(fake.recentReads, isEmpty);
        expect(result.snapshots['event']!.visibleGames.map((g) => g.gameId), [
          'b1',
          'b2',
        ]);
      },
    );

    test('recognises a match by names when players have no FIDE id', () {
      final rounds = matchPlayRoundIdsOf([
        (
          id: 'a',
          roundId: 'arena',
          fideIds: const [],
          whiteName: 'Alpha',
          blackName: 'Beta',
        ),
        (
          id: 'b',
          roundId: 'arena',
          fideIds: const [],
          whiteName: 'beta ',
          blackName: 'Alpha',
        ),
        (
          id: 'c',
          roundId: 'swiss',
          fideIds: const [1, 2],
          whiteName: 'One',
          blackName: 'Two',
        ),
      ]);

      expect(rounds, {'arena'});
    });

    test('a failed fill read keeps the live boards', () async {
      final fake = _FailingGames([
        game('m3', [carlsen, movahed], ago: Duration.zero, status: '*'),
      ]);
      final container = containerFor(fake, _Broadcasts());

      final result = await container.read(visitorLiveFeedProvider.future);

      expect(result.snapshots['event']!.visibleGames.single.gameId, 'm3');
    });
  });
}

class _FailingGames extends _Games {
  _FailingGames(super.rows);

  @override
  Future<List<ForYouPairGameRef>> getForYouRoundPairGames(
    List<ForYouRoundPair> pairs,
  ) async => throw Exception('offline');
}

class _Games implements GameRepository {
  _Games(
    this.rows, {
    this.currentRows = const [],
    this.pairRows = const [],
    this.recentRows = const [],
  });

  final List<Games> rows;
  final List<Games> currentRows;
  final List<ForYouPairGameRef> pairRows;
  final List<Games> recentRows;
  final List<List<ForYouRoundPair>> pairReads = [];
  final List<List<String>> recentReads = [];

  @override
  Future<List<ForYouPairGameRef>> getForYouRoundPairGames(
    List<ForYouRoundPair> pairs,
  ) async {
    pairReads.add(pairs);
    return pairRows;
  }

  @override
  Future<List<Games>> getForYouRecentRoundGames({
    required List<String> roundIds,
    required int perRound,
  }) async {
    recentReads.add(roundIds);
    return recentRows;
  }

  @override
  Future<List<Games>> getTopLiveGames({
    int limit = 200,
    DateTime? activeSince,
  }) async {
    expect(activeSince, isNotNull);
    return rows;
  }

  @override
  Future<List<Games>> getForYouEventGames({
    required List<String> tourIds,
    int neededCount = 4,
  }) async {
    expect(tourIds, ['tour']);
    return currentRows;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Broadcasts implements GroupBroadcastRepository {
  int currentReads = 0;

  @override
  Future<Map<String, String>> getTourToGroupBroadcastMapping(
    List<String> tourIds,
  ) async => {if (tourIds.contains('tour')) 'tour': 'event'};

  @override
  Future<Map<String, GroupBroadcast>> getGroupBroadcastsWithElo(
    List<String> ids,
  ) async => {
    if (ids.contains('event'))
      'event': GroupBroadcast(
        id: 'event',
        name: 'Live Event',
        createdAt: DateTime.utc(2026, 1, 1),
        search: const [],
      ),
  };

  @override
  Future<List<GroupBroadcast>> getCurrentGroupBroadcasts({
    int? limit,
    int? offset,
    String? afterId,
    String orderBy = 'max_avg_elo',
    bool ascending = false,
    List<String>? timeControlFilters,
    int? minElo,
    int? maxElo,
  }) async {
    currentReads++;
    return [
      GroupBroadcast(
        id: 'current-event',
        name: 'Current Event',
        createdAt: DateTime.utc(2026, 1, 1),
        search: const [],
      ),
    ];
  }

  @override
  Future<List<String>> getTourIdsForGroupBroadcast(
    String groupBroadcastId,
  ) async {
    expect(groupBroadcastId, 'current-event');
    return ['tour'];
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
