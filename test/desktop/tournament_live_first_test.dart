import 'dart:async';

import 'package:chessever/desktop/state/tournament_live_first.dart';
import 'package:chessever/providers/group_event_category.dart';
import 'package:chessever/repository/location/location_repository_provider.dart';
import 'package:chessever/repository/supabase/game/game_repository.dart';
import 'package:chessever/screens/group_event/model/tour_event_card_model.dart';
import 'package:chessever/screens/group_event/providers/live_event_feed.dart';
import 'package:chessever/desktop/events/event_player_marks.dart';
import 'package:chessever/desktop/events/watched_games.dart';
import 'package:chessever/desktop/events/what_to_watch.dart';
import 'package:chessever/desktop/events/what_to_watch_games.dart';
import 'package:chessever/desktop/events/what_to_watch_provider.dart';
import 'package:chessever/repository/local_storage/tournament/games/games_local_storage.dart';
import 'package:chessever/repository/supabase/game/games.dart';
import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

class _EventResults implements GameRepository {
  _EventResults(this.games);

  List<Games> games;
  int reads = 0;

  /// The rounds the last read had games of.
  List<String> rounds = const [];

  @override
  Future<bool> hasOnlineRatings(String tourId) async => games.any(
    (game) => game.players!.any((player) => player.onlineRating != null),
  );

  @override
  Future<Map<String, List<Games>>> getEventResults(
    Iterable<String> tourIds, {
    Set<String> settledRoundIds = const {},
  }) async {
    reads++;
    final read = [
      for (final game in games)
        if (!settledRoundIds.contains(game.roundId)) game,
    ];
    rounds = [for (final game in read) game.roundId];
    return {for (final tourId in tourIds) tourId: read};
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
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

  group('what to watch', () {
    final start = DateTime.utc(2026, 12, 27, 14);
    test('the flag follows where the visitor is', () {
      String? country(String place) =>
          countryOfTrace('fl=1f1\nh=chessever.com\nip=1.1.1.1\n$place\ntls=1');
      expect(country('loc=TR'), 'TR');
      // Unknown, and the Tor network: the browser's language decides then.
      expect(country('loc=XX'), isNull);
      expect(country('loc=T1'), isNull);
      expect(country('colo=IST'), isNull);
    });

    test('time trouble follows the clock', () {
      final tracker = WatchTracker();
      List<String> after({required int white, int black = 600}) {
        tracker.updateBoards([
          WatchBoard(
            gameId: 'g',
            fen: '8/8/8/8/8/8/8/8 w - - 0 40',
            pool: 'rapid',
            whiteClock: white,
            blackClock: black,
          ),
        ]);
        return tracker.timeTrouble(start);
      }

      expect(after(white: 29), ['g']);
      // The increment lifts the clock a little: still in trouble.
      expect(after(white: 45), ['g']);
      expect(after(white: 60), isEmpty);
      expect(after(white: 45), isEmpty);
      // A feed without clocks sends zero.
      expect(after(white: 0, black: 0), isEmpty);
    });

    test('the shortest running clock comes first, a dead feed goes', () {
      WatchBoard running(String id, int white, int black, {int ago = 0}) =>
          WatchBoard(
            gameId: id,
            fen: '8/8/8/8/8/8/8/8 w - - 0 40',
            pool: 'rapid',
            whiteClock: white,
            blackClock: black,
            lastMoveAt: start.subtract(Duration(seconds: ago)),
          );
      final tracker =
          WatchTracker()..updateBoards([
            running('calm', 28, 600),
            // White has been thinking for 20 of these seconds.
            running('thinking', 25, 600, ago: 20),
            running('other side', 600, 9, ago: 100),
            running('stopped', 5, 600, ago: 3600),
          ]);
      expect(tracker.timeTrouble(start), ['thinking', 'other side', 'calm']);
    });

    test('a page opened before the round sees its results', () {
      Player player(int id, int rating) => Player(
        fed: 'NOR',
        name: 'P$id',
        title: '',
        fideId: id,
        rating: rating,
        clock: 0,
        team: '',
      );
      // As the rows stand in the page: a result without its moves.
      Games row(String id, int player1, String status, {String? move}) => Games(
        id: id,
        roundId: 'r1',
        roundSlug: 'round-1',
        tourId: 't',
        tourSlug: 't',
        status: status,
        players: [player(player1, 2700), player(player1 + 100, 2400)],
        fen: '8/8/8/8/8/8/8/8 w - - 0 40',
        lastMove: move,
        lastClockWhite: 5,
        lastClockBlack: 5,
        roundStartsAt: start,
      );
      var now = start.subtract(const Duration(minutes: 5));
      WhatToWatchNotifier page() {
        final notifier = WhatToWatchNotifier(now: () => now)
          ..setShields(const {1: 17, 2: 17});
        addTearDown(notifier.dispose);
        return notifier;
      }

      final open = page()..setGames([row('a', 1, '*'), row('b', 2, '*')]);
      expect(open.state.unbeaten, {1: 17, 2: 17});
      // Before the start a result is not from a game.
      final early = page()..setGames([row('a', 1, '0-1'), row('b', 2, '*')]);
      expect(early.state.unbeaten, {1: 17, 2: 17});

      now = start.add(const Duration(minutes: 40));
      open.setGames([row('a', 1, '0-1'), row('b', 2, '*')]);
      expect(open.state.unbeaten, {2: 17});
      expect(open.state.gamesOf(WatchFilter.upsets), {'a'});
      // The list outlives the filters, when somebody goes to Standings and back.
      final back = page()..setGames([row('a', 1, '0-1'), row('b', 2, '*')]);
      expect(back.state.unbeaten, {2: 17});
      // Loaded during the round, a result without a move is a forfeit.
      final late =
          page()
            ..setGames([row('a', 1, '0-1'), row('b', 2, '*', move: 'e2e4')]);
      expect(late.state.unbeaten, {1: 17, 2: 17});
      expect(late.state.gamesOf(WatchFilter.upsets), isEmpty);
      // Unless this page saw the game before it began.
      final slow =
          page()
            ..setGames([row('a', 1, '*'), row('b', 2, '*', move: 'e2e4')])
            ..setGames([row('a', 1, '0-1'), row('b', 2, '*', move: 'e2e4')]);
      expect(slow.state.unbeaten, {2: 17});
      // Its clocks are from the time it was loaded, so nobody is named.
      expect(late.state.gamesOf(WatchFilter.timeTrouble), isEmpty);
    });

    group('from the games of the event', () {
      WatchSide player(int id, int rating, {String fed = 'NOR'}) =>
          WatchSide(name: 'P$id', fideId: id, rating: rating, federation: fed);
      // Player 1 beats somebody stronger in every round but [lost].
      List<WatchGame> event({
        required int rounds,
        int? lost,
        int opponents = 2500,
        Set<int> missing = const {},
      }) => [
        for (var round = 1; round <= rounds; round++)
          if (!missing.contains(round))
            WatchGame(
              id: 'r$round',
              roundId: 'round-$round',
              roundStart: start.add(Duration(hours: round)),
              white: player(1, 2300),
              black: player(100 + round, opponents, fed: 'GER'),
              whitePoints: round == lost ? 0 : 1,
              lastMoveAt: start.add(Duration(hours: round, minutes: 30)),
            )
          else
            WatchGame(
              id: 'other$round',
              roundId: 'round-$round',
              roundStart: start.add(Duration(hours: round)),
              white: player(200 + round, 2300),
              black: player(300 + round, 2300),
              whitePoints: 1,
            ),
      ];

      test('on fire counts every round so far and only with all its games', () {
        final onFire = playersOnFire(event(rounds: 6));
        expect(onFire.keys, ['r4', 'r5', 'r6']);
        // 2300 beating 2500s every time performs at 3300.
        expect(onFire['r4'], {'fide:1': 1000});
        // A loss is counted at once, in its own round.
        final beaten = playersOnFire([
          ...event(rounds: 4, opponents: 2400),
          WatchGame(
            id: 'r5',
            roundId: 'round-5',
            roundStart: start.add(const Duration(hours: 5)),
            white: player(1, 2300),
            black: player(400, 1500),
            whitePoints: 0,
          ),
        ]);
        expect(beaten.keys, ['r4']);
        // Only some boards were broadcast: the missing game may be a loss.
        expect(playersOnFire(event(rounds: 6, missing: {3})), isEmpty);
      });

      test('on fire in a chess.com event', () {
        // As they are added afterwards: only the first round has a start time.
        // Every board is there, so round 3 was sat out.
        final games = [
          for (final game in event(rounds: 6, missing: {3}))
            WatchGame(
              id: 'chess.com:${game.id}',
              roundId: game.roundId,
              roundStart: game.roundId == 'round-1' ? game.roundStart : null,
              white: game.white,
              black: game.black,
              whitePoints: game.whitePoints,
              lastMoveAt: game.roundStart!.add(const Duration(minutes: 9)),
            ),
        ];
        Set<String> flames(Map<int, int>? best) =>
            playersOnFire(games.reversed, bestRatings: best).keys.toSet();
        expect(flames(const {}), {'chess.com:r5', 'chess.com:r6'});
        // Better than the old rating beside the name says.
        expect(flames(const {1: 3200}), isEmpty);
        expect(flames(null), isEmpty);
      });

      test('a chess.com game on Home shows the ratings of its event', () async {
        // 31 December 2026: Home and a board opened from there had Nakamura at
        // his FIDE rating, the event's page at his chess.com one.
        Games game(int round, {int? online, String status = '*'}) =>
            Games.fromJson({
              'id': 'chess.com:$round',
              'round_id': 'round-$round',
              'round_slug': 'round-$round',
              'tour_id': 'third',
              'tour_slug': 'third',
              'status': status,
              'last_move': 'e2e4',
              'last_move_time': '2027-01-01T02:0$round:00Z',
              'players': [
                {
                  'name': 'Nakamura, Hikaru',
                  'fideId': 2016192,
                  'rating': 2800,
                  'onlineRating': online,
                },
                {'name': 'P$round', 'fideId': round, 'onlineRating': 3400},
              ],
            });
        final repository = _EventResults([
          game(1, online: 3415, status: '1-0'),
          game(2),
        ]);
        final container = ProviderContainer(
          overrides: [gameRepositoryProvider.overrideWithValue(repository)],
        );
        addTearDown(container.dispose);
        Future<int> ratingIn(int round) async {
          final shown = eventRoundRatingsProvider((
            tourId: 'third',
            roundId: 'round-$round',
          ));
          container.listen(shown, (_, _) {});
          final ratings = await container.read(shown.future);
          return onlineRatingIn(
            ratings!,
            gameId: 'chess.com:$round',
            player: 'fide:2016192',
          );
        }

        expect(await ratingIn(2), 3423);
        expect(await ratingIn(1), 3415);
        expect(repository.reads, 1);

        // A new round is read with the results before it.
        repository.games = [
          game(1, online: 3415, status: '1-0'),
          game(2, status: '1-0'),
          game(3),
        ];
        expect(await ratingIn(3), 3430);
        expect(repository.reads, 2);
        // Round 1 was over: not asked for again.
        expect(repository.rounds, ['round-2', 'round-3']);
        // Paired, but not in the database's answer yet.
        expect(await ratingIn(4), 3430);

        // An event from before the ratings were kept is not read for them.
        repository
          ..reads = 0
          ..games = [game(1)..players!.removeLast()];
        final old = eventRoundRatingsProvider((
          tourId: 'old',
          roundId: 'round-1',
        ));
        container.listen(old, (_, _) {});
        expect(await container.read(old.future), isNull);
        expect(repository.reads, 0);
      });

      test(
        'chess.com ratings are carried when the feed falls back to FIDE',
        () {
          // 3+0 Thursday, 24 December 2026: round 1 came with chess.com's
          // ratings, the other rounds with FIDE's. Chess.com's own page had
          // Tahmasebi at 3130 before round 2.
          WatchGame game(
            int round,
            int mine,
            int other,
            int theirs,
            double won,
          ) => WatchGame(
            id: 'chess.com:$round',
            roundId: 'round-$round',
            roundStart: start.add(Duration(minutes: round * 7)),
            white: WatchSide(
              name: 'Tahmasebi, Hamidreza',
              fideId: 12537527,
              rating: 2327,
              onlineRating: mine,
            ),
            black: WatchSide(
              name: 'P$other',
              fideId: other,
              rating: 2300,
              onlineRating: theirs,
            ),
            whitePoints: won,
          );
          final online =
              onlineRatingsOf([
                game(3, 2327, 3, 2800, 1),
                game(1, 3145, 1, 2657, 0),
                game(2, 2327, 2, 2604, 0),
              ])!;
          const me = 'fide:12537527';
          expect(online.ratingIn('chess.com:1', me), 3145);
          expect(online.ratingIn('chess.com:2', me), 3130);
          expect(online.changeIn('chess.com:1', me), -15);
          expect(online.runOf(me)!.start, 3145);
          // A round whose number fits is believed over the estimate.
          final real =
              onlineRatingsOf([
                game(1, 3145, 1, 2657, 0),
                game(2, 3128, 2, 2604, 1),
              ])!;
          expect(real.ratingIn('chess.com:2', me), 3128);
          expect(real.changeIn('chess.com:1', me), -17);
          // Other events have none.
          expect(onlineRatingsOf(event(rounds: 4)), isNull);
        },
      );

      test('a won upset stays, and a loss takes the shield at once', () {
        Map<WatchFilter, Set<String>> matches(List<WatchGame> games) =>
            watchMatchesOfGames(
              games,
              reader: const WatchReader(favorites: {'fide:103'}, country: 'DE'),
              onFire: const {},
              unbeaten: unbeatenPlayers(games, const {1: 17}),
            );
        final won = matches(event(rounds: 3));
        expect(won[WatchFilter.upsets], {'r1', 'r2', 'r3'});
        expect(won[WatchFilter.unbeaten], {'r1', 'r2', 'r3'});
        expect(won[WatchFilter.favorites], {'r3'});
        // FIDE writes GER where the reader's country is DE.
        expect(won[WatchFilter.countrymen], {'r1', 'r2', 'r3'});
        final lost = matches(event(rounds: 3, lost: 3));
        expect(lost[WatchFilter.upsets], {'r1', 'r2'});
        expect(lost[WatchFilter.unbeaten], isEmpty);
        // One round without a start time does not hide the loss.
        const early = WatchGame(
          id: 'early',
          roundId: 'no-start',
          white: WatchSide(name: 'A'),
          black: WatchSide(name: 'B'),
        );
        expect(
          matches([early, ...event(rounds: 3, lost: 3)])[WatchFilter.unbeaten],
          isEmpty,
        );
      });

      test('a list of several events follows their results', () async {
        final now = DateTime.now().toUtc();
        WatchGame game(String event, int round, int player, double? points) =>
            WatchGame(
              id: '$event$round',
              roundId: '$event-round$round',
              roundStart: now.subtract(Duration(hours: 6 - round)),
              white: WatchSide(name: 'P$player', fideId: player, rating: 2300),
              black: WatchSide(
                name: 'O$round',
                fideId: player * 100 + round,
                rating: 2500,
              ),
              whitePoints: points,
            );
        final reads = <String>[];
        // Player 1 plays the fifth round of a rapid event after four wins,
        // player 2 the second of a classical one.
        final notifier = WatchedGamesNotifier(
          readEvents: (ids) async {
            reads.addAll(ids);
            return {
              'a': [
                for (var round = 1; round <= 5; round++)
                  game('a', round, 1, round == 5 ? null : 1),
              ],
              'b': [game('b', 1, 2, 0.5), game('b', 2, 2, null)],
            };
          },
          readRounds: (rounds) async {
            expect(rounds, {'a-round5', 'b-round2'});
            return {'b2': (status: '0-1', played: true)};
          },
          readBestRatings: (_) async => const {},
          readShields:
              (pool, players) async =>
                  pool == 'standard' ? const {2: 14} : const {},
        );
        addTearDown(notifier.dispose);
        GamesTourModel listed(String event, int round, int player) =>
            GamesTourModel.fromGame(
              Games(
                id: '$event$round',
                roundId: '$event-round$round',
                roundSlug: 'round-$round',
                tourId: event,
                tourSlug: event,
                players: [
                  for (final id in [player, player * 100 + round])
                    Player(
                      name: 'P$id',
                      title: '',
                      rating: 2300,
                      fideId: id,
                      fed: 'USA',
                      clock: 0,
                      team: '',
                    ),
                ],
                status: '*',
                lastMove: 'e2e4',
                roundStartsAt: now.subtract(Duration(hours: 6 - round)),
                fideTimeControl: event == 'a' ? 'rapid' : 'standard',
              ),
            );

        notifier.setGames([listed('a', 5, 1), listed('b', 2, 2)]);
        await pumpEventQueue();
        expect(reads, ['a', 'b']);
        expect(notifier.state.events['a']!.onFire['a5'], contains('fide:1'));
        expect(notifier.state.events['b']!.unbeaten, {2: 14});
        expect(
          notifier.state.watch.gamesOf(WatchFilter.unbeaten),
          contains('b2'),
        );

        await notifier.readResults();
        expect(notifier.state.events['b']!.unbeaten, isEmpty);
        expect(notifier.state.watch.gamesOf(WatchFilter.unbeaten), isEmpty);
        expect(notifier.state.events['a']!.onFire['a5'], contains('fide:1'));
      });

      test('an open game wears the marks of its card, read once', () async {
        final today = DateTime.now().toUtc();
        Player player(int id, int rating) => Player(
          name: 'P$id',
          title: '',
          rating: rating,
          fideId: id,
          fed: 'NOR',
          clock: 0,
          team: '',
        );
        // Player 1 won four rounds and is playing the fifth.
        final store = _EventStore([
          for (var round = 1; round <= 5; round++)
            Games(
              id: 'r$round',
              roundId: 'round-$round',
              roundSlug: 'round-$round',
              tourId: 'event',
              tourSlug: 'event',
              players: [player(1, 2300), player(100 + round, 2500)],
              status: round == 5 ? '*' : '1-0',
              lastMove: 'e2e4',
              fideTimeControl: 'rapid',
              roundStartsAt: today.subtract(Duration(hours: 6 - round)),
            ),
        ]);
        final container = ProviderContainer(
          overrides: [
            gamesLocalStorage.overrideWithValue(store),
            unbeatenShieldsProvider.overrideWith((ref, key) async {
              expect(key, (pool: 'rapid', players: '1,105'));
              return const {1: 17};
            }),
          ],
        );
        addTearDown(container.dispose);
        Future<PlayerForm?> white(double? points) async =>
            (await container.read(
              openGameFormsProvider((
                tourId: 'event',
                gameId: 'r5',
                whitePoints: points,
              )).future,
            )).white;

        final playing = await white(null);
        expect(playing?.pointsAboveRating, 1000);
        expect(playing?.unbeatenGames, 17);
        // Losing the open game takes the shield before the server knows.
        final beaten = await white(0);
        expect(beaten?.unbeatenGames, isNull);
        expect(store.reads, 1);

        // A loss of the round before, in a list that was read before it.
        final before = store.games[3];
        store.games[3] = Games(
          id: before.id,
          roundId: before.roundId,
          roundSlug: before.roundSlug,
          tourId: before.tourId,
          tourSlug: before.tourSlug,
          players: before.players,
          status: '0-1',
          fideTimeControl: 'rapid',
          roundStartsAt: before.roundStartsAt,
        );
        container.invalidate(openGameFormsProvider);
        expect((await white(null))?.unbeatenGames, isNull);
      });
    });
  });
}

class _EventStore implements GamesLocalStorage {
  _EventStore(this.games);

  final List<Games> games;
  int reads = 0;

  @override
  Future<List<Games>> fetchAndSaveGames(
    String tourId, {
    bool forceRefresh = false,
    String? priorityRoundId,
    void Function(List<Games>)? onPriorityRound,
    Future<void> Function()? afterPriorityRound,
  }) async {
    reads++;
    return games;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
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
