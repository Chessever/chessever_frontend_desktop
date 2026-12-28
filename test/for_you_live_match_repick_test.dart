import 'dart:async';

import 'package:chessever/providers/favorite_events_provider.dart';
import 'package:chessever/providers/favorite_players_provider.dart';
import 'package:chessever/providers/for_you_games_logic.dart';
import 'package:chessever/providers/for_you_games_provider.dart';
import 'package:chessever/providers/live_refresh.dart';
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

// Speed Chess Championship 2026, 2026-12-16 ~18:00Z: one tour, one round per
// stage. The quarterfinal round (`qhktidXj`) held Lazavik–Praggnanandhaa,
// finished at 17:20; the round of 16 (`60IswAYI`) held Caruana–Sindarov,
// started at 17:30 and still being played. For You kept showing the finished
// quarterfinal: the event and the round of 16 were already live, so nothing
// the feed listened to changed when the new match started.
void main() {
  _refreshRuleTests();

  group('forYouEventsNeedingLiveRepick', () {
    ForYouEventGamesSnapshot row(List<Games> games) =>
        buildForYouTopGamesSnapshot(
          eventId: _eventId,
          games: games,
          maxGames: 12,
        );

    test('a row of finished games while another match is live is stale', () {
      expect(
        forYouEventsNeedingLiveRepick(
          liveBoards: [
            (eventId: _eventId, liveGameIds: {'caruana-sindarov-7'}),
          ],
          snapshots: {_eventId: row(_quarterfinal)},
          lastRequested: const {},
          maxGames: 12,
        ),
        {_eventId},
      );
    });

    test('a row already showing the boards in play is kept', () {
      expect(
        forYouEventsNeedingLiveRepick(
          liveBoards: [
            (eventId: _eventId, liveGameIds: {'caruana-sindarov-7'}),
          ],
          snapshots: {
            _eventId: row([_live('caruana-sindarov-7'), ..._roundOf16Done]),
          },
          lastRequested: const {},
          maxGames: 12,
        ),
        isEmpty,
      );
    });

    test('a row full of live boards is kept when more are live', () {
      final live = [for (var i = 0; i < 30; i++) _live('open-$i')];
      expect(
        forYouEventsNeedingLiveRepick(
          liveBoards: [
            (eventId: _eventId, liveGameIds: {for (final g in live) g.id}),
          ],
          snapshots: {_eventId: row(live)},
          lastRequested: const {},
          maxGames: 12,
        ),
        isEmpty,
      );
    });

    test('a board the row shows in play that has stopped is stale', () {
      expect(
        forYouEventsNeedingLiveRepick(
          liveBoards: [(eventId: _eventId, liveGameIds: <String>{})],
          snapshots: {
            _eventId: row([_live('caruana-sindarov-7'), ..._roundOf16Done]),
          },
          lastRequested: const {},
          maxGames: 12,
        ),
        {_eventId},
      );
    });

    test('one live set is asked for once', () {
      expect(
        forYouEventsNeedingLiveRepick(
          liveBoards: [
            (eventId: _eventId, liveGameIds: {'caruana-sindarov-7'}),
          ],
          snapshots: {_eventId: row(_quarterfinal)},
          lastRequested: {
            _eventId: forYouLiveBoardsSignature({'caruana-sindarov-7'}),
          },
          maxGames: 12,
        ),
        isEmpty,
      );
    });
  });

  test('For You switches to the live match of a shared round, then follows '
      'it to the next game', () {
    fakeAsync((async) {
      final games = _Boards();
      final container = ProviderContainer(
        overrides: [
          groupBroadcastRepositoryProvider.overrideWithValue(_Feed()),
          gameRepositoryProvider.overrideWithValue(games),
          favoriteEventsProvider.overrideWith(_Stars.new),
          favoritePlayersProviderNew.overrideWith(_Players.new),
          liveGroupBroadcastIdsProvider.overrideWith(
            (ref) => Stream.value(const <String>[_eventId]),
          ),
          liveRoundsIdProvider.overrideWith((ref) => const Stream.empty()),
          forYouGamesPerEventLimitProvider.overrideWithValue(
            kDesktopForYouGamesPerEvent,
          ),
        ],
      );
      final feed = container.listen(forYouEventsProvider, (_, __) {});
      List<String>? shown() =>
          container
              .read(forYouTopGamesSnapshotCacheProvider)[_eventId]
              ?.visibleGames
              .map((game) => game.gameId)
              .toList();

      async.elapse(const Duration(milliseconds: 100));
      expect(shown(), _quarterfinal.map((game) => game.id));

      // Caruana–Sindarov starts. The feed is on screen.
      games.inPlay = [_live('caruana-sindarov-1')];
      final check = container.listen(forYouLiveBoardCheckProvider, (_, __) {});
      async.elapse(const Duration(seconds: 1));
      expect(shown()?.first, 'caruana-sindarov-1');
      expect(shown(), isNot(contains('lazavik-pragg-1')));

      // Its first game ends and the second starts: the next check follows.
      games.inPlay = [_live('caruana-sindarov-2')];
      async.elapse(kForYouLiveBoardCheckInterval);
      expect(shown()?.first, 'caruana-sindarov-2');

      // Nothing changes: no more top-games reads.
      final reads = games.topGameReads;
      async.elapse(kForYouLiveBoardCheckInterval * 3);
      expect(games.topGameReads, reads);

      // Off screen: no checks at all.
      check.close();
      final checks = games.liveChecks;
      async.elapse(kForYouLiveBoardCheckInterval * 3);
      expect(games.liveChecks, checks);

      feed.close();
      container.dispose();
    });
  });

  test(
    'a server still answering the finished match is asked once per change',
    () {
      fakeAsync((async) {
        final games = _Boards()..serverFollowsLiveBoards = false;
        final container = ProviderContainer(
          overrides: [
            groupBroadcastRepositoryProvider.overrideWithValue(_Feed()),
            gameRepositoryProvider.overrideWithValue(games),
            favoriteEventsProvider.overrideWith(_Stars.new),
            favoritePlayersProviderNew.overrideWith(_Players.new),
            liveGroupBroadcastIdsProvider.overrideWith(
              (ref) => Stream.value(const <String>[_eventId]),
            ),
            liveRoundsIdProvider.overrideWith((ref) => const Stream.empty()),
            forYouGamesPerEventLimitProvider.overrideWithValue(
              kDesktopForYouGamesPerEvent,
            ),
          ],
        );
        final feed = container.listen(forYouEventsProvider, (_, __) {});
        async.elapse(const Duration(milliseconds: 100));
        final initialReads = games.topGameReads;

        games.inPlay = [_live('caruana-sindarov-1')];
        final check = container.listen(
          forYouLiveBoardCheckProvider,
          (_, __) {},
        );
        async.elapse(kForYouLiveBoardCheckInterval * 5);
        expect(games.topGameReads, initialReads + 1);

        games.inPlay = [_live('caruana-sindarov-2')];
        async.elapse(kForYouLiveBoardCheckInterval * 5);
        expect(games.topGameReads, initialReads + 2);

        check.close();
        feed.close();
        container.dispose();
      });
    },
  );
}

// Home stayed old until a reload on 2026-12-22: nothing read the event list
// again while the page was open, and a failed read was never repeated.
void _refreshRuleTests() {
  test('an open feed reads its boards at most every two minutes, a feed '
      'nobody sees not at all', () {
    fakeAsync((async) {
      // One Swiss round: 60 boards, one finishes every 20 s, and another
      // event goes live or ends every 55 s.
      var left = [for (var i = 0; i < 60; i++) _live('swiss-$i')];
      final games = _Boards()..inPlay = left;
      final liveIds = StreamController<List<String>>();
      final container = ProviderContainer(
        overrides: [
          groupBroadcastRepositoryProvider.overrideWithValue(_Feed()),
          gameRepositoryProvider.overrideWithValue(games),
          favoriteEventsProvider.overrideWith(_Stars.new),
          favoritePlayersProviderNew.overrideWith(_Players.new),
          liveGroupBroadcastIdsProvider.overrideWith((ref) => liveIds.stream),
          liveRoundsIdProvider.overrideWith((ref) => const Stream.empty()),
          forYouGamesPerEventLimitProvider.overrideWithValue(
            kDesktopForYouGamesPerEvent,
          ),
        ],
      );
      final feed = container.listen(forYouEventsProvider, (_, _) {});
      liveIds.add(const [_eventId]);
      async.elapse(const Duration(milliseconds: 100));
      var screen = container.listen(forYouLiveBoardCheckProvider, (_, _) {});
      List<String> shown() => [
        for (final game in container
            .read(forYouTopGamesSnapshotCacheProvider)[_eventId]!
            .visibleGames
            .take(kDesktopForYouGamesPerEvent))
          game.gameId,
      ];
      var second = 0;
      int readsIn(Duration time) {
        final before = games.topGameReads;
        for (final end = second + time.inSeconds; second < end;) {
          async.elapse(const Duration(seconds: 1));
          second++;
          if (second % 20 == 0 && left.length > 12) {
            final gone = left[second * 7919 % left.length].id;
            games.inPlay =
                left = [
                  for (final game in left)
                    if (game.id != gone) game,
                ];
            if (shown().contains(gone)) {
              container
                  .read(forYouEventsProvider.notifier)
                  .refreshTopGamesForEvent(
                    _eventId,
                    finishedGameId: gone,
                    finishedStatus: '1-0',
                  );
            }
          }
          if (second % 55 == 0) {
            liveIds.add([_eventId, if (second % 110 == 0) 'another']);
          }
        }
        return games.topGameReads - before;
      }

      // Five, and one with the list's own five-minute read. It was about 22.
      expect(readsIn(const Duration(minutes: 10)), inInclusiveRange(4, 6));

      // On another page, or with the window hidden, nothing is read.
      screen.close();
      expect(readsIn(const Duration(minutes: 5)), 0);

      // Back again it reads at once, and a reader's own refresh never waits.
      screen = container.listen(forYouLiveBoardCheckProvider, (_, _) {});
      expect(readsIn(const Duration(seconds: 1)), 1);
      final before = games.topGameReads;
      container.read(forYouEventsProvider.notifier).refresh();
      async.elapse(const Duration(milliseconds: 100));
      expect(games.topGameReads, greaterThan(before));

      // The next round starts: the row shows none of its boards yet.
      games.inPlay = left = [_live('next-round-1'), _live('next-round-2')];
      async.elapse(kForYouLiveBoardCheckInterval);
      expect(shown().take(2), ['next-round-1', 'next-round-2']);

      screen.close();
      feed.close();
      container.dispose();
      liveIds.close();
    });
  });

  // On 2026-12-28 the database stopped two of three visitors' questions for 30
  // events and more at once, and each was asked again as a whole.
  test('a long feed asks in parts; a part that fails waits longer each time '
      'and costs the others nothing', () {
    fakeAsync((async) {
      final ids = [for (var i = 0; i < 29; i++) 'event-$i'];
      final games =
          _Boards()
            ..answersAfter = const Duration(seconds: 1)
            ..broken = {ids[15]};
      var session = false;
      final liveIds = StreamController<List<String>>();
      final container = ProviderContainer(
        overrides: [
          forYouHasSessionProvider.overrideWithValue(() => session),
          groupBroadcastRepositoryProvider.overrideWithValue(
            _Feed()..newEvents = ids,
          ),
          gameRepositoryProvider.overrideWithValue(games),
          favoriteEventsProvider.overrideWith(_Stars.new),
          favoritePlayersProviderNew.overrideWith(_Players.new),
          liveGroupBroadcastIdsProvider.overrideWith((ref) => liveIds.stream),
          liveRoundsIdProvider.overrideWith((ref) => const Stream.empty()),
        ],
      );
      liveIds.add(const []);
      container.listen(forYouEventsProvider, (_, _) {});
      final notifier = container.read(forYouEventsProvider.notifier);
      bool? filled(int i) =>
          container.read(forYouTopGamesSnapshotCacheProvider)[ids[i]]?.hasGames;

      // The first rows show the list; it does not wait for the others.
      async.elapse(const Duration(milliseconds: 1100));
      expect(container.read(forYouEventsProvider).isLoading, isFalse);
      expect(container.read(forYouEventsProvider).events, hasLength(30));
      expect((filled(0), filled(11), filled(12)), (true, true, null));

      async.elapse(const Duration(seconds: 2));
      expect(games.asked.map((part) => part.length), [12, 12, 6]);
      expect(games.overlapped, isFalse);
      expect((filled(12), filled(24)), (false, true));

      // Only that part is asked again, after 3, 10, 30, 60 and 120 s, however
      // often its events go live or the open page checks the boards in play.
      games.asked.clear();
      final screen = container.listen(forYouLiveBoardCheckProvider, (_, _) {});
      for (var i = 0; i < 12; i++) {
        liveIds.add(i.isEven ? ids : ids.sublist(0, 20));
        async.elapse(const Duration(seconds: 20));
      }
      screen.close();
      final again = games.asked.where((part) => part.contains(ids[15]));
      expect(again, hasLength(5));
      for (final part in again) {
        expect(part, ids.sublist(12, 24));
      }

      games.broken = const {};
      async.elapse(const Duration(minutes: 3));
      expect(filled(12), isTrue);
      games.asked.clear();
      async.elapse(const Duration(minutes: 10));
      expect(games.asked, isEmpty);

      // Signed in there is time enough for one question.
      session = true;
      notifier.refresh();
      async.elapse(const Duration(seconds: 2));
      expect(games.asked.map((part) => part.length), [30]);
      container.dispose();
    });
  });

  test('an open feed re-reads its list, and recovers from failed reads', () {
    fakeAsync((async) {
      final feed = _Feed();
      final games = _Boards();
      final container = ProviderContainer(
        overrides: [
          groupBroadcastRepositoryProvider.overrideWithValue(feed),
          gameRepositoryProvider.overrideWithValue(games),
          favoriteEventsProvider.overrideWith(_Stars.new),
          favoritePlayersProviderNew.overrideWith(_Players.new),
          liveGroupBroadcastIdsProvider.overrideWith(
            (ref) => Stream.value(const <String>[_eventId]),
          ),
          liveRoundsIdProvider.overrideWith((ref) => const Stream.empty()),
        ],
      );
      final loading = <bool>[];
      container.listen(
        forYouEventsProvider,
        (_, next) => loading.add(next.isLoading),
      );
      async.elapse(const Duration(milliseconds: 100));
      final notifier = container.read(forYouEventsProvider.notifier);
      final opened = DateTime.now();
      void check(Duration later) {
        notifier.keepListCurrent(now: opened.add(later));
        async.elapse(const Duration(milliseconds: 100));
      }

      List<String> shown() => [
        for (final event in container.read(forYouEventsProvider).events)
          event.id,
      ];
      expect(shown(), [_eventId]);
      loading.clear();

      feed.newEvents = const ['new_event'];
      check(const Duration(minutes: 1));
      expect(feed.reads, 1, reason: 'a fresh list is not read again');

      feed.down = true;
      check(const Duration(minutes: 6));
      check(const Duration(minutes: 6, seconds: 1));
      expect(feed.reads, 2, reason: 'a failed read waits before the next');
      expect(shown(), [_eventId]);

      feed.down = false;
      check(const Duration(minutes: 6, seconds: 10));
      expect(shown(), unorderedEquals([_eventId, 'new_event']));
      expect(loading, isNot(contains(true)));

      // Applying a filter replaces the feed; the checks follow the new one.
      container.listen(forYouLiveBoardCheckProvider, (_, _) {});
      async.elapse(const Duration(seconds: 1));
      container.invalidate(forYouEventsProvider);
      async.elapse(const Duration(seconds: 1));
      games.inPlay = [_live('caruana-sindarov-1')];
      async.elapse(kForYouLiveBoardCheckInterval);
      expect(
        container
            .read(forYouTopGamesSnapshotCacheProvider)[_eventId]
            ?.visibleGames
            .first
            .gameId,
        'caruana-sindarov-1',
      );

      container.dispose();
    });
  });

  test('a new round is asked for again after its read failed', () {
    fakeAsync((async) {
      final games = _Boards();
      final container = ProviderContainer(
        overrides: [
          groupBroadcastRepositoryProvider.overrideWithValue(_Feed()),
          gameRepositoryProvider.overrideWithValue(games),
          favoriteEventsProvider.overrideWith(_Stars.new),
          favoritePlayersProviderNew.overrideWith(_Players.new),
          liveGroupBroadcastIdsProvider.overrideWith(
            (ref) => Stream.value(const <String>[_eventId]),
          ),
          liveRoundsIdProvider.overrideWith((ref) => const Stream.empty()),
        ],
      );
      container.listen(forYouEventsProvider, (_, _) {});
      async.elapse(const Duration(milliseconds: 100));
      final notifier = container.read(forYouEventsProvider.notifier);
      final opened = DateTime.now();

      games
        ..inPlay = [_live('caruana-sindarov-1')]
        ..down = true;
      notifier.checkLiveBoards(now: opened);
      async.elapse(const Duration(milliseconds: 100));
      games.down = false;
      notifier.checkLiveBoards(now: opened.add(const Duration(minutes: 1)));
      async.elapse(const Duration(milliseconds: 100));

      expect(
        container
            .read(forYouTopGamesSnapshotCacheProvider)[_eventId]
            ?.visibleGames
            .first
            .gameId,
        'caruana-sindarov-1',
      );
      container.dispose();
    });
  });

  test('a live-id stream that closed after a failed read is opened again', () {
    fakeAsync((async) {
      var opened = 0;
      final values = StreamProvider.autoDispose<List<String>>(
        (ref) => keepLiveStream(ref, () async* {
          opened++;
          if (opened == 2) throw Exception('statement timeout');
          yield ['round-$opened'];
        }),
      );
      final container = ProviderContainer();
      container.listen(values, (_, _) {});
      async.elapse(const Duration(milliseconds: 100));
      expect(container.read(values).valueOrNull, ['round-1']);
      async.elapse(const Duration(seconds: 15));
      expect(container.read(values).valueOrNull, isNot(['round-1']));
      expect(container.read(values).hasError, isFalse);
      container.dispose();
    });
  });
}

const _eventId = 'gb_fqCjSUpE';
const _tourId = 'fqCjSUpE';
const _quarterfinalRound = 'qhktidXj';
const _roundOf16 = '60IswAYI';

final _quarterfinal = [
  for (var i = 1; i <= 5; i++)
    _game(
      id: 'lazavik-pragg-$i',
      round: _quarterfinalRound,
      white: 'Lazavik, Denis',
      black: 'Praggnanandhaa R',
      status: '1-0',
      board: i,
    ),
];

final _roundOf16Done = [
  for (var i = 1; i <= 3; i++)
    _game(
      id: 'so-pragg-$i',
      round: _roundOf16,
      white: 'So, Wesley',
      black: 'Praggnanandhaa R',
      status: '1/2-1/2',
      board: i,
    ),
];

Games _live(String id) => _game(
  id: id,
  round: _roundOf16,
  white: 'Caruana, Fabiano',
  black: 'Sindarov, Javokhir',
  status: '*',
  board: null,
);

Games _game({
  required String id,
  required String round,
  required String white,
  required String black,
  required String status,
  required int? board,
}) => Games.fromJson({
  'id': id,
  'event_id': _eventId,
  'tour_id': _tourId,
  'tour_slug': 'speed-chess-championship-2026',
  'round_id': round,
  'round_slug': round,
  'name': '$white - $black',
  'search': ['$white - $black'],
  'status': status,
  'fen': 'rnbqkbnr/pppp1ppp/8/4p3/4P3/8/PPPP1PPP/RNBQKBNR w KQkq - 0 2',
  'last_move': 'e7e5',
  'board_nr': board,
  'avg_elo': 2714,
  'players': [
    {'fed': 'USA', 'name': white, 'title': 'GM', 'rating': 2780},
    {'fed': 'UZB', 'name': black, 'title': 'GM', 'rating': 2760},
  ],
  'last_move_time': DateTime.now().toUtc().toIso8601String(),
});

/// The server: `get_for_you_top_games` answers with the boards in play
/// first when [serverFollowsLiveBoards], else always with the quarterfinal.
class _Boards implements GameRepository {
  List<Games> inPlay = const [];
  bool serverFollowsLiveBoards = true;
  int topGameReads = 0;
  bool down = false;
  int liveChecks = 0;

  /// What each question asked for, and what the server cannot answer.
  final asked = <List<String>>[];
  Set<String> broken = const {};
  Duration answersAfter = Duration.zero;
  int _open = 0;
  bool overlapped = false;

  @override
  Future<Map<String, List<Games>>> getForYouTopGamesByEventIds({
    required List<String> eventIds,
    int boardsPerEvent = 4,
  }) async {
    topGameReads++;
    asked.add(eventIds);
    if (answersAfter > Duration.zero) {
      overlapped |= ++_open > 1;
      await Future<void>.delayed(answersAfter);
      _open--;
    }
    if (down || eventIds.any(broken.contains)) {
      throw Exception('statement timeout');
    }
    final rows =
        serverFollowsLiveBoards && inPlay.isNotEmpty
            ? [...inPlay, ..._roundOf16Done]
            : _quarterfinal;
    return {
      for (final id in eventIds)
        if (id == _eventId || id.startsWith('event-')) id: rows,
    };
  }

  @override
  Future<List<({String gameId, String tourId, String roundId})>>
  getForYouLiveBoardRefs({
    required List<String> tourIds,
    required DateTime activeSince,
    int limit = 500,
  }) async {
    liveChecks++;
    return [
      for (final game in inPlay)
        if (tourIds.contains(game.tourId))
          (gameId: game.id, tourId: game.tourId, roundId: game.roundId),
    ];
  }

  @override
  Future<Map<String, List<int>>> getForYouFavoritePlayerFideIdsByEventIds({
    required List<String> eventIds,
    required List<int> favoriteFideIds,
  }) async => const {};

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Feed implements GroupBroadcastRepository {
  List<String> newEvents = const [];
  bool down = false;
  int reads = 0;

  @override
  Future<List<GroupBroadcast>> getForYouGroupBroadcasts({
    int limit = 20,
    int offset = 0,
    List<String>? timeControlFilters,
    int? minElo,
    int? maxElo,
    List<String>? statusFilters,
  }) async {
    reads++;
    if (down) throw Exception('statement timeout');
    if (offset > 0) return const [];
    final now = DateTime.now();
    return [
      for (final id in newEvents)
        GroupBroadcast(
          id: id,
          name: id,
          search: const [],
          createdAt: now,
          dateStart: now.subtract(const Duration(days: 1)),
          dateEnd: now.add(const Duration(days: 3)),
          maxAvgElo: 2800,
        ),
      GroupBroadcast(
        id: _eventId,
        name: 'Speed Chess Championship 2026',
        search: const [],
        createdAt: now,
        dateStart: now.subtract(const Duration(days: 30)),
        dateEnd: now.add(const Duration(days: 3)),
        maxAvgElo: 2714,
      ),
    ];
  }

  @override
  Future<Map<String, List<String>>> getTourIdsByGroupBroadcastIds(
    List<String> groupBroadcastIds,
  ) async => {
    for (final id in groupBroadcastIds)
      if (id == _eventId) id: const [_tourId],
  };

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
