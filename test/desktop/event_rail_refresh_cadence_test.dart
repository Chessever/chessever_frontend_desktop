import 'package:chessever/desktop/state/event_rail_games.dart';
import 'package:chessever/desktop/state/tournament_games.dart';
import 'package:chessever/repository/supabase/game/game_repository.dart';
import 'package:chessever/repository/supabase/game/game_stream_repository.dart';
import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:flutter_test/flutter_test.dart';

TournamentGameSummary _row(String id, GameStatus status) =>
    TournamentGameSummary(
      id: id,
      name: id,
      whitePlayer: 'White',
      blackPlayer: 'Black',
      hasPgn: false,
      status: status,
    );

EventRailRoundMetadata _round(String id, DateTime? startsAt) =>
    EventRailRoundMetadata(
      id: id,
      name: id,
      startsAt: startsAt,
      createdAt: null,
    );

void main() {
  final now = DateTime.utc(2026, 12, 7, 15);

  test('a rail that has not loaded keeps the live cadence', () {
    expect(
      eventRailSafetyRefreshInterval(null, now: now),
      const Duration(seconds: 5),
    );
  });

  test('a game in play or without a result keeps the live cadence', () {
    for (final status in [GameStatus.ongoing, GameStatus.unknown]) {
      final state = EventRailGamesState(
        games: [_row('done', GameStatus.draw), _row('open', status)],
      );
      expect(eventRailHasLiveActivity(state, now: now), isTrue);
      expect(
        eventRailSafetyRefreshInterval(state, now: now),
        const Duration(seconds: 5),
      );
    }
  });

  test('a round starting or just started keeps the live cadence', () {
    final decided = [_row('a', GameStatus.whiteWins)];
    for (final offset in [
      const Duration(minutes: 20),
      const Duration(minutes: -20),
    ]) {
      final state = EventRailGamesState(
        games: decided,
        roundCatalog: [
          _round('r1', now.subtract(const Duration(days: 2))),
          _round('r2', now.add(offset)),
        ],
      );
      expect(eventRailHasLiveActivity(state, now: now), isTrue);
    }
  });

  test('the shared reading tells what a refresh of a round would find', () {
    LiveGameUpdate row(String id, String status, {bool begun = true}) =>
        LiveGameUpdate(
          gameId: id,
          status: status,
          fen: 'any',
          lastMoveTime: begun ? '2026-12-07T15:00:00Z' : null,
        );
    Set<String>? news(List<LiveGameUpdate> rows) =>
        eventRailRoundNews({for (final row in rows) row.gameId: row});
    final before = news([row('a', '*'), row('b', '*', begun: false)]);
    expect(news([row('b', '*', begun: false), row('a', '*')]), before);
    for (final changed in [
      [row('a', '1-0'), row('b', '*')],
      [row('a', '*'), row('b', '*')],
      [row('a', '*'), row('b', '*', begun: false), row('c', '*')],
      [row('a', '*')],
    ]) {
      expect(news(changed), isNot(before));
    }
    // Before and after play, and without a reading, the rail asks itself.
    expect(news([row('a', '1-0')]), isNull);
    expect(news([row('a', '*', begun: false)]), isNull);
    expect(eventRailRoundNews(null), isNull);
  });

  test('a decided rail with no round near its start polls quietly', () {
    final state = EventRailGamesState(
      games: [
        _row('a', GameStatus.whiteWins),
        _row('b', GameStatus.blackWins),
        _row('c', GameStatus.draw),
      ],
      roundCatalog: [
        _round('r1', now.subtract(const Duration(days: 1))),
        _round('r2', now.add(const Duration(hours: 20))),
        _round('r3', null),
      ],
    );
    expect(eventRailHasLiveActivity(state, now: now), isFalse);
    expect(
      eventRailSafetyRefreshInterval(state, now: now),
      const Duration(seconds: 30),
    );
    // A match-play round's next game appears only through the safety
    // refresh, and focus-follow opens it within seconds.
    expect(
      eventRailSafetyRefreshInterval(state, now: now, matchPlayRound: true),
      const Duration(seconds: 5),
    );
  });

  test(
    'keeps live cadence right after a round finishes or while watching an empty round',
    () {
      final recentlyFinished = EventRailGamesState(
        games: [
          TournamentGameSummary(
            id: 'recent',
            name: 'recent',
            whitePlayer: 'White',
            blackPlayer: 'Black',
            hasPgn: false,
            status: GameStatus.whiteWins,
            lastMoveTime: now.subtract(const Duration(minutes: 4)),
          ),
        ],
      );
      expect(eventRailHasLiveActivity(recentlyFinished, now: now), isTrue);
      expect(
        eventRailSafetyRefreshInterval(recentlyFinished, now: now),
        const Duration(seconds: 5),
      );

      final waitingOnExpandedRound = EventRailGamesState(
        games: [_row('done', GameStatus.draw)],
        watchedEmptyRoundIds: const <String>{'round-2'},
      );
      expect(
        eventRailHasLiveActivity(waitingOnExpandedRound, now: now),
        isTrue,
      );
    },
  );
}
