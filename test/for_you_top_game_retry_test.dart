import 'package:chessever/providers/favorite_events_provider.dart';
import 'package:chessever/providers/favorite_players_provider.dart';
import 'package:chessever/providers/for_you_games_logic.dart';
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
      // Still loading: an empty row would say the event has no games.
      expect(container.read(forYouTopGamesSnapshotCacheProvider), isEmpty);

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

  // chessever.com, 2026-12-28: on a slow connection the boards of 20 events
  // took 9 s to arrive. The page gave up after 6 s, showed the World Rapid
  // without games and started the same download again, over and over.
  test('boards that arrive slowly are waited for and asked for once', () {
    fakeAsync((async) {
      final games = _SlowLine(const Duration(seconds: 1));
      final container = _openFeed(async, games);
      ForYouEventGamesSnapshot? row(String id) =>
          container.read(forYouTopGamesSnapshotCacheProvider)[id];

      // The list does not wait for them, and no row claims to have no games.
      async.elapse(const Duration(seconds: 7));
      expect(container.read(forYouEventsProvider).isLoading, isFalse);
      expect(container.read(forYouEventsProvider).events, hasLength(20));
      expect(row(_eventId), isNull);

      async.elapse(const Duration(seconds: 6));
      expect(row(_eventId)?.hasGames, isTrue);
      async.elapse(const Duration(minutes: 2));
      expect(row('event-19')?.hasGames, isTrue);
      expect(games.asked.expand((part) => part), hasLength(20));

      container.dispose();
    });
  });

  test('an event missing from an answer is asked for again with the list, and '
      'boards already shown are never lost', () {
    fakeAsync((async) {
      final games = _SlowLine(Duration.zero)..without = const {'event-3'};
      final container = _openFeed(async, games);
      bool? filled(String id) =>
          container.read(forYouTopGamesSnapshotCacheProvider)[id]?.hasGames;
      final opened = DateTime.now();
      void reread(int minutes) {
        container
            .read(forYouEventsProvider.notifier)
            .keepListCurrent(now: opened.add(Duration(minutes: minutes)));
        async.elapse(const Duration(seconds: 1));
      }

      async.elapse(const Duration(seconds: 1));
      expect((filled('event-3'), filled(_eventId)), (false, true));

      // Not live, so nothing but the list's own read would ask for it.
      games.without = const {_eventId};
      reread(6);
      expect((filled('event-3'), filled(_eventId)), (true, true));

      container.dispose();
    });
  });
}

/// The feed with 20 events, [_eventId] first, and [games] as the server.
ProviderContainer _openFeed(FakeAsync async, _SlowLine games) {
  final container = ProviderContainer(
    overrides: [
      groupBroadcastRepositoryProvider.overrideWithValue(
        _Feed(more: [for (var i = 1; i < 20; i++) 'event-$i']),
      ),
      gameRepositoryProvider.overrideWithValue(games),
      favoriteEventsProvider.overrideWith(_Stars.new),
      favoritePlayersProviderNew.overrideWith(_Players.new),
      liveGroupBroadcastIdsProvider.overrideWith(
        (ref) => Stream.value(const <String>[]),
      ),
      liveRoundsIdProvider.overrideWith((ref) => const Stream.empty()),
    ],
  );
  container.listen(forYouEventsProvider, (_, _) {});
  return container;
}

const _eventId = 'fide_world_chess_championship_2026';

/// Brings an answer after [perEvent] for every event it holds, and leaves
/// out the events in [without].
class _SlowLine implements GameRepository {
  _SlowLine(this.perEvent);

  Duration perEvent;
  Set<String> without = const {};
  final asked = <List<String>>[];

  @override
  Future<Map<String, List<Games>>> getForYouTopGamesByEventIds({
    required List<String> eventIds,
    int boardsPerEvent = 4,
  }) async {
    asked.add(eventIds);
    await Future<void>.delayed(perEvent * eventIds.length);
    return {
      for (final id in eventIds)
        if (!without.contains(id)) id: [_game()],
    };
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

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
  _Feed({this.more = const []});

  /// Finished events after [_eventId].
  final List<String> more;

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
      for (final id in more)
        GroupBroadcast(
          id: id,
          name: id,
          search: const [],
          createdAt: now,
          dateStart: now.subtract(const Duration(days: 9)),
          dateEnd: now.subtract(const Duration(days: 1)),
          maxAvgElo: 2400,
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
