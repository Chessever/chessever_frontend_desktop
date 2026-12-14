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
}

class _Games implements GameRepository {
  _Games(this.rows, {this.currentRows = const []});

  final List<Games> rows;
  final List<Games> currentRows;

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
