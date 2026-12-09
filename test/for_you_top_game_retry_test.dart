import 'package:chessever/providers/favorite_events_provider.dart';
import 'package:chessever/providers/favorite_players_provider.dart';
import 'package:chessever/providers/for_you_games_provider.dart';
import 'package:chessever/repository/favorites/models/favorite_event.dart';
import 'package:chessever/repository/favorites/models/favorite_player.dart';
import 'package:chessever/repository/supabase/game/game_repository.dart';
import 'package:chessever/repository/supabase/game/games.dart';
import 'package:chessever/repository/supabase/group_broadcast/group_broadcast.dart';
import 'package:chessever/repository/supabase/group_broadcast/group_tour_repository.dart';
import 'package:chessever/screens/group_event/providers/live_group_broadcast_id_provider.dart';
import 'package:chessever/screens/tour_detail/games_tour/providers/live_rounds_id_provider.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

void main() {
  test('retry delays back off and settle at two minutes', () {
    expect(forYouTopGameRetryDelay(0), const Duration(seconds: 3));
    expect(forYouTopGameRetryDelay(1), const Duration(seconds: 10));
    expect(forYouTopGameRetryDelay(3), const Duration(seconds: 60));
    expect(forYouTopGameRetryDelay(9), const Duration(minutes: 2));
  });

  // Seen on app.chessever.com (2026-12-08): the first top-games read timed
  // out, the World Championship row was cached with no games, and nothing
  // fetched it again because the event was between rounds.
  test('an event whose first games read failed gets its games on retry', () {
    fakeAsync((async) {
      final games = _FlakyBoards();
      final container = ProviderContainer(
        overrides: [
          groupBroadcastRepositoryProvider.overrideWithValue(_Feed()),
          gameRepositoryProvider.overrideWithValue(games),
          favoriteEventsProvider.overrideWith(_Stars.new),
          favoritePlayersProviderNew.overrideWith(_Players.new),
          liveGroupBroadcastIdsProvider.overrideWith(
            (ref) => Stream.value(const <String>[]),
          ),
          liveRoundsIdProvider.overrideWith((ref) => const Stream.empty()),
        ],
      );
      final sub = container.listen(forYouEventsProvider, (_, __) {});

      async.elapse(const Duration(milliseconds: 100));
      expect(container.read(forYouEventsProvider).isLoading, isFalse);
      expect(games.calls, 1);
      expect(
        container.read(forYouTopGamesSnapshotCacheProvider)[_eventId]?.hasGames,
        isFalse,
      );

      async.elapse(const Duration(seconds: 4));
      expect(games.calls, 2);
      final snapshot =
          container.read(forYouTopGamesSnapshotCacheProvider)[_eventId];
      expect(snapshot?.visibleGames.map((game) => game.gameId), ['AiVxfFne']);

      // Resolved: no further reads.
      async.elapse(const Duration(minutes: 5));
      expect(games.calls, 2);

      sub.close();
      container.dispose();
    });
  });
}

const _eventId = 'fide_world_chess_championship_2026';

class _FlakyBoards implements GameRepository {
  int calls = 0;

  @override
  Future<Map<String, List<Games>>> getForYouTopGamesByEventIds({
    required List<String> eventIds,
    int boardsPerEvent = 4,
  }) async {
    calls++;
    if (calls == 1) throw Exception('statement timeout');
    return {
      for (final id in eventIds) id: [if (id == _eventId) _game()],
    };
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Games _game() => Games.fromJson({
  'id': 'AiVxfFne',
  'event_id': _eventId,
  'tour_id': 'qfkdt8mn',
  'tour_slug': 'fide-world-chess-championship-2026',
  'round_id': 'vRbnvNEi',
  'round_slug': 'game-12',
  'name': 'Gukesh D - Sindarov, Javokhir',
  'search': ['Gukesh D - Sindarov, Javokhir'],
  'status': '0-1',
  'fen': '1k2r3/1p1brpR1/p2p4/2p4p/2P2b1P/1PPB1P2/P1K1qBQ1/7R w - - 2 34',
  'last_move': 'e6e2',
  'board_nr': 1,
  'avg_elo': 2746,
  'players': [
    {
      'fed': 'IND',
      'name': 'Gukesh D',
      'title': 'GM',
      'fideId': 46616543,
      'rating': 2710,
      'clock': 46500,
    },
    {
      'fed': 'UZB',
      'name': 'Sindarov, Javokhir',
      'title': 'GM',
      'fideId': 14205483,
      'rating': 2782,
      'clock': 188400,
    },
  ],
  'last_move_time': '2026-12-08T17:21:50.772848+00:00',
});

class _Feed implements GroupBroadcastRepository {
  @override
  Future<List<GroupBroadcast>> getForYouGroupBroadcasts({
    int limit = 20,
    int offset = 0,
    List<String>? timeControlFilters,
    int? minElo,
    int? maxElo,
    List<String>? statusFilters,
  }) async {
    if (offset > 0) return const [];
    final now = DateTime.now();
    return [
      GroupBroadcast(
        id: _eventId,
        name: 'FIDE World Chess Championship 2026',
        search: const [],
        createdAt: now,
        dateStart: now.subtract(const Duration(days: 14)),
        dateEnd: now.add(const Duration(days: 3)),
        maxAvgElo: 2746,
      ),
    ];
  }

  @override
  Future<List<GroupBroadcast>> getGroupBroadcastsByIdsOrNames(
    List<String> ids,
  ) async => const [];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Stars extends FavoriteEventsNotifier {
  @override
  Future<List<FavoriteEvent>> build() async => const [];
}

class _Players extends FavoritePlayersNotifierNew {
  @override
  Future<List<FavoritePlayer>> build() async => [];
}
