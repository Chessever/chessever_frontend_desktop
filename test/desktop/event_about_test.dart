import 'package:chessever/desktop/events/about/event_about_data.dart';
import 'package:chessever/desktop/events/about/event_games.dart';
import 'package:chessever/desktop/events/about/event_history.dart';
import 'package:chessever/desktop/head_to_head/versus_models.dart';
import 'package:chessever/desktop/head_to_head/versus_provider.dart';
import 'package:chessever/repository/supabase/round/round.dart';
import 'package:chessever/repository/supabase/tour/tour.dart';
import 'package:chessever/screens/standings/performance/performance_event.dart';
import 'package:chessever/screens/standings/player_standing_model.dart';
import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

const _names = {1: 'Alpha, A', 2: 'Beta, B', 3: 'Gamma, C', 4: 'Delta, D'};

PlayerCard _player(int id) => PlayerCard(
  name: _names[id]!,
  federation: '',
  title: '',
  rating: 2600 - id * 10,
  countryCode: '',
  team: null,
  fideId: id,
);

GamesTourModel _game(int round, int white, int black, GameStatus status) =>
    GamesTourModel(
      gameId: '$round-$white-$black',
      whitePlayer: _player(white),
      blackPlayer: _player(black),
      whiteTimeDisplay: '',
      blackTimeDisplay: '',
      whiteClockCentiseconds: 0,
      blackClockCentiseconds: 0,
      gameStatus: status,
      roundId: 'round-$round',
      roundSlug: 'round-$round',
      tourId: 'festival',
      fen: 'r1bqkbnr/pppp1ppp/2n5/4p3/4P3/5N2/PPPP1PPP/RNBQKB1R w KQkq - 2 3',
      lastMove: 'b8c6',
    );

Map<String, dynamic> _archived(String id, String date, String result) => {
  'id': id,
  'date': date,
  'event': 'Rapid',
  'white': _names[1],
  'black': _names[2],
  'whiteFideId': '1',
  'blackFideId': '2',
  'result': result,
  'outcome': result == 'D' ? 'draw' : 'win',
  'color': 'white',
};

void main() {
  test('games from the archive count although they carry no moves', () async {
    final container = ProviderContainer(
      overrides: [
        versusResultProvider.overrideWith(
          (ref, pair) => VersusResult.archiveWith(
            pair,
            versusArchiveGames([
              _archived('a', '2025-03-01', 'W'),
              _archived('b', '2025-04-01', 'D'),
            ]),
            const [],
          ),
        ),
      ],
    );
    addTearDown(container.dispose);
    const key = (a: 1, b: 2);
    container.listen(pairGamesProvider(key), (_, _) {});
    final games = await container.read(pairGamesProvider(key).future);
    final before = gamesBefore(
      games: games,
      a: _player(2),
      here: const [],
      to: DateTime.utc(2025, 3, 28),
    );
    expect(before.games.map((game) => game.points), [0]);
    expect(before.metSince, isTrue);
  });

  test('a game of the same day in another section counts beside these', () {
    // World Blitz 2026: one game in the Swiss, a match in the knockout that
    // evening, and the archive has all of them under numbers of its own.
    final day = DateTime.utc(2026, 12, 30);
    GamesTourModel game(String id, GameStatus status) =>
        _game(1, 1, 2, status).copyWith(gameId: id, lastMoveTime: day);
    final match = [
      game('match-1', GameStatus.whiteWins),
      game('match-2', GameStatus.draw),
    ];
    final here = [
      for (final played in match) EventRound(game: played, meWhite: true),
    ];
    final before = gamesBefore(
      games: [
        game('swiss', GameStatus.whiteWins),
        game('copy-1', GameStatus.whiteWins),
        game('copy-2', GameStatus.draw),
      ],
      a: _player(1),
      here: here,
      to: day,
    );
    expect(before.games.map((game) => game.points), [1]);
    expect(before.metSince, isFalse);
  });

  test('a list of players without points is added up from the games', () {
    // A festival in its second round: everybody stood at 0 and shared the lead.
    final games = [
      _game(1, 1, 2, GameStatus.draw),
      _game(1, 3, 4, GameStatus.whiteWins),
      _game(2, 3, 1, GameStatus.whiteWins),
      _game(2, 2, 4, GameStatus.ongoing),
    ];
    final standings = [
      for (final id in _names.keys)
        PlayerStandingModel(
          countryCode: '',
          name: _names[id]!,
          score: 2600 - id * 10,
          scoreChange: 0,
          matchScore: '0 / 1',
          fideId: id,
          overallRank: id,
        ),
    ];
    final now = DateTime.utc(2026, 1, 2, 12);
    final about = buildEventAbout(
      tour: _festival,
      sections: [_festival],
      related: [_festival],
      knockout: false,
      rounds: {
        'festival': [
          for (final day in [1, 2])
            Round.fromJson({
              'id': 'round-$day',
              'slug': 'round-$day',
              'tour_id': 'festival',
              'tour_slug': 'festival',
              'name': 'Round $day',
              'created_at': '2026-01-01T00:00:00Z',
              'starts_at': '2026-01-0${day}T10:00:00Z',
              'url': '',
            }),
        ],
      },
      rows: const {'festival': []},
      models: games,
      standings: standings,
      now: now,
    );
    final race = about!.race!;
    expect(race.leaders(race.last).map((racer) => racer.card.name), [
      'Gamma, C',
    ]);

    final event = PerformanceEvent.withPlaces(
      name: 'Festival',
      format: '9-round Swiss',
      standings: standings,
      games: games,
      totalRounds: 9,
    );
    expect(event.leader!.name, 'Gamma, C');
    expect(event.entryOf('Alpha, A', 1)!.place, isNot(1));
  });

  test('a chess.com event counts with its own ratings', () {
    // By FIDE the order is 1, 2, 3, 4; by chess.com it is the other way round.
    PlayerCard player(int id) => PlayerCard(
      name: _names[id]!,
      federation: '',
      title: '',
      rating: 2600 - id * 10,
      countryCode: '',
      team: null,
      fideId: id,
      onlineRating: 2800 + id * 10,
    );
    final games = [
      for (final (round, white, black) in [(1, 1, 2), (1, 3, 4)])
        _game(round, white, black, GameStatus.whiteWins).copyWith(
          gameId: 'chess.com:$round$white$black',
          whitePlayer: player(white),
          blackPlayer: player(black),
        ),
    ];
    final standings = [
      for (final (place, id) in [1, 3, 2, 4].indexed)
        PlayerStandingModel(
          countryCode: '',
          name: _names[id]!,
          score: 2600 - id * 10,
          scoreChange: 0,
          matchScore: place < 2 ? '1 / 1' : '0 / 1',
          fideId: id,
          overallRank: place + 1,
        ),
    ];
    final about =
        buildEventAbout(
          tour: _festival,
          sections: [_festival],
          related: [_festival],
          knockout: false,
          rounds: const {'festival': []},
          rows: const {'festival': []},
          models: games,
          standings: standings,
          now: DateTime.utc(2026, 1, 2, 12),
        )!;
    expect(about.players.map(about.ratingOf), [2840, 2830, 2820, 2810]);
    // FIDE's stays with the player: profiles and favorites are given it.
    expect(about.players.first.rating, 2560);

    final event = PerformanceEvent.withPlaces(
      name: 'Blitz',
      format: '9-round Swiss',
      standings: standings,
      games: games,
      online: about.online,
    );
    // Beta is the third seed there and the second by FIDE's ratings.
    expect(
      [for (final id in _names.keys) event.entryOf('', id)!.seed],
      [4, 3, 2, 1],
    );
    // The lower rated won: more than half a point above what was expected.
    expect(event.entryOf('', 1)!.surplus, greaterThan(.5));
  });
}

final _festival = Tour.fromJson({
  'id': 'festival',
  'name': 'Festival',
  'slug': 'festival',
  'url': '',
  'info': {'format': '9-round Swiss'},
  'created_at': '2026-01-01T00:00:00Z',
  'dates': ['2026-01-01T10:00:00Z', '2026-01-09T10:00:00Z'],
  'players': [
    for (final MapEntry(:key, :value) in _names.entries)
      {'name': value, 'fideId': key, 'rating': 2600 - key * 10, 'played': 1},
  ],
});
