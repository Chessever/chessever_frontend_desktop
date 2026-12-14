import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/events/visitor_live_feed.dart';
import 'package:chessever/repository/supabase/game/game_repository.dart';
import 'package:chessever/repository/supabase/game/games.dart';
import 'package:chessever/repository/supabase/group_broadcast/group_broadcast.dart';
import 'package:chessever/repository/supabase/group_broadcast/group_tour_repository.dart';
import 'package:chessever/screens/group_event/model/tour_event_card_model.dart';

void main() {
  test(
    'visitor Home loads only currently live boards through public reads',
    () async {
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
      final container = ProviderContainer(
        overrides: [
          gameRepositoryProvider.overrideWithValue(
            _Games([
              live,
              live.copyWith(id: 'finished', status: '1-0'),
              live.copyWith(id: 'unstarted', lastMove: ''),
              live.copyWith(
                id: 'stale',
                lastMoveTime: now.subtract(const Duration(days: 1)),
              ),
            ]),
          ),
          groupBroadcastRepositoryProvider.overrideWithValue(_Broadcasts()),
        ],
      );
      addTearDown(container.dispose);
      final listener = container.listen(visitorLiveFeedProvider, (_, _) {});
      addTearDown(listener.close);

      final result = await container.read(visitorLiveFeedProvider.future);

      expect(result.forYouState.hasMore, isFalse);
      expect(
        result.forYouState.events.single.tourEventCategory,
        TourEventCategory.live,
      );
      expect(result.snapshots['event']!.visibleGames.single.gameId, 'live');
    },
  );
}

class _Games implements GameRepository {
  _Games(this.rows);

  final List<Games> rows;

  @override
  Future<List<Games>> getTopLiveGames({
    int limit = 200,
    DateTime? activeSince,
  }) async {
    expect(activeSince, isNotNull);
    return rows;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Broadcasts implements GroupBroadcastRepository {
  @override
  Future<Map<String, String>> getTourToGroupBroadcastMapping(
    List<String> tourIds,
  ) async => {'tour': 'event'};

  @override
  Future<Map<String, GroupBroadcast>> getGroupBroadcastsWithElo(
    List<String> ids,
  ) async => {
    'event': GroupBroadcast(
      id: 'event',
      name: 'Live Event',
      createdAt: DateTime.utc(2026, 1, 1),
      search: const [],
    ),
  };

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
