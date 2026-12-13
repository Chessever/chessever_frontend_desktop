// Contract §5 amendment (2026-12-14, knockout-round-names-contract.md): a
// PGN `[Round "A.B"]` tag numbers a match's games by A when A varies across
// the match (2026 Turkish Championship: 3.2, 4.2, ... 7.1), and by B only
// when A is the same for every game. chess.com match files keep A and put
// the game in B: Speed Chess Championship `04.01`...`04.21`, Women's SCC
// `2.1`...`2.14`. Each list below is handed in shuffled, so the order is the
// tags' and never the input's.
import 'package:chessever/desktop/widgets/tournament_bracket_view.dart';
import 'package:chessever/desktop/widgets/tournament_games_view.dart';
import 'package:chessever/repository/supabase/game/games.dart';
import 'package:chessever/repository/supabase/round/round.dart';
import 'package:chessever/repository/supabase/tour/tour.dart';
import 'package:chessever/screens/tour_detail/bracket/models/knockout_bracket.dart';
import 'package:chessever/screens/tour_detail/bracket/utils/knockout_bracket_builder.dart';
import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever/screens/tour_detail/games_tour/utils/knockout_match_detector.dart';
import 'package:flutter_test/flutter_test.dart';

const _nakamura = ('Nakamura, Hikaru', 2016192);
const _so = ('So, Wesley', 5202213);
const _hou = ('Hou, Yifan', 8602980);
const _ju = ('Ju, Wenjun', 8603006);

void main() {
  group('Speed Chess Championship: A shared, the game in B', () {
    // One quarterfinal, 21 games in one round file, all `04.NN`.
    final games = [
      for (var game = 1; game <= 21; game++)
        _game(
          'scc-$game',
          'qf',
          game.isOdd ? _nakamura : _so,
          game.isOdd ? _so : _nakamura,
          game % 3 == 0 ? '1/2-1/2' : (game.isOdd ? '1-0' : '0-1'),
          '04.${game.toString().padLeft(2, '0')}',
          // Every game read in the same minute, as a feed does.
          DateTime.utc(2026, 9, 10, 18, 30),
          board: 22 - game,
        ),
    ];
    final shuffled = [...games.skip(7), ...games.take(7).toList().reversed];
    final inOrder = [for (var game = 1; game <= 21; game++) 'scc-$game'];

    test('the bracket orders the match by B', () {
      final match = _match(shuffled, roundName: 'Quarterfinals');
      expect(match.games.map((game) => game.id), inOrder);
      expect(
        roundTagGameOrder(match.games.map((game) => game.pgn)).firstPartIsGame,
        isFalse,
      );
      expect(
        [
          for (var index = 0; index < match.games.length; index++)
            knockoutMatchLegLabel(match.games, index),
        ],
        [for (var game = 1; game <= 21; game++) 'Game $game'],
      );
    });

    test('match series lists it newest first by B', () {
      final section =
          desktopKnockoutMatchSections([
            for (final game in shuffled) _tourModel(game),
          ]).single;
      expect(section.isMatchPlay, isTrue);
      expect(section.header.games.map((game) => game.gameId), inOrder.reversed);
    });

    test('A alone gives no game numbers', () {
      expect(
        KnockoutMatchDetector.roundTagGameNumbers([
          for (final game in shuffled) _tourModel(game),
        ]),
        isEmpty,
      );
    });
  });

  group("Women's Speed Chess Championship: A shared, short tags", () {
    // `2.1` ... `2.14`, the last four not played yet (0-move shells).
    final games = [
      for (var game = 1; game <= 14; game++)
        _game(
          'wscc-$game',
          'sf',
          game.isOdd ? _hou : _ju,
          game.isOdd ? _ju : _hou,
          game > 10 ? '*' : (game.isOdd ? '1-0' : '1/2-1/2'),
          '2.$game',
          game > 10 ? null : DateTime.utc(2026, 9, 3, 17, game),
          board: game,
          played: game <= 10,
        ),
    ];
    final shuffled = [...games.reversed];

    test('the bracket orders the match by B, shells included', () {
      final match = _match(shuffled, roundName: 'Semifinals');
      expect(match.games.map((game) => game.id), [
        for (var game = 1; game <= 14; game++) 'wscc-$game',
      ]);
    });

    test('match series: played newest first, then the shells in order', () {
      final section =
          desktopKnockoutMatchSections([
            for (final game in shuffled) _tourModel(game),
          ]).single;
      expect(section.header.games.map((game) => game.gameId), [
        for (var game = 10; game >= 1; game--) 'wscc-$game',
        for (var game = 11; game <= 14; game++) 'wscc-$game',
      ]);
    });
  });

  group('A varies: A decides (2026 Turkish Championship)', () {
    // Board numbers that disagree with the game order: B must not decide.
    final games = [
      _game(
        'tr-3',
        'tb',
        _nakamura,
        _so,
        '1-0',
        '3.2',
        DateTime.utc(2026, 12, 5, 18, 45),
      ),
      _game(
        'tr-4',
        'tb',
        _so,
        _nakamura,
        '1-0',
        '4.2',
        DateTime.utc(2026, 12, 5, 18, 45),
      ),
      _game(
        'tr-5',
        'tb',
        _nakamura,
        _so,
        '0-1',
        '5.2',
        DateTime.utc(2026, 12, 5, 18, 45),
      ),
      _game(
        'tr-6',
        'tb',
        _so,
        _nakamura,
        '0-1',
        '6.2',
        DateTime.utc(2026, 12, 5, 18, 45),
      ),
      _game(
        'tr-7',
        'tb',
        _so,
        _nakamura,
        '1-0',
        '7.1',
        DateTime.utc(2026, 12, 5, 18, 45),
      ),
    ];
    final shuffled = [games[4], games[1], games[3], games[0], games[2]];
    const inOrder = ['tr-3', 'tr-4', 'tr-5', 'tr-6', 'tr-7'];

    test('the bracket orders and labels the match by A', () {
      final match = _match(
        shuffled,
        roundName: 'Round 1 | Eşitlik Bozma Maçları',
      );
      expect(match.games.map((game) => game.id), inOrder);
      expect(
        [
          for (var index = 0; index < match.games.length; index++)
            knockoutMatchLegLabel(match.games, index),
        ],
        [
          'Game 3 · Tiebreak',
          'Game 4 · Tiebreak',
          'Game 5 · Tiebreak',
          'Game 6 · Tiebreak',
          'Game 7 · Tiebreak',
        ],
      );
    });

    test('match series lists it newest first by A', () {
      final section =
          desktopKnockoutMatchSections([
            for (final game in shuffled) _tourModel(game),
          ]).single;
      expect(section.header.games.map((game) => game.gameId), inOrder.reversed);
    });
  });
}

KnockoutMatch _match(List<Games> games, {required String roundName}) {
  final roundId = games.first.roundId;
  final tour = Tour(
    id: 'tour',
    name: 'Match tags',
    slug: 'match-tags',
    info: TourInfo(format: 'Knockout'),
    createdAt: DateTime.utc(2026, 9, 1),
    url: 'https://lichess.org/broadcast/tour',
    tier: 1,
    dates: [DateTime.utc(2026, 9, 1)],
    players: const [],
    groupBroadcastId: 'group',
  );
  final bracket = buildKnockoutBracket(
    selectedTour: tour,
    siblingTours: const [],
    roundsByTourId: {
      'tour': [
        Round(
          id: roundId,
          slug: roundId,
          tourId: 'tour',
          tourSlug: 'tour',
          name: roundName,
          createdAt: DateTime.utc(2026, 9, 1),
          startsAt: DateTime.utc(2026, 9, 1),
          url: 'https://lichess.org/broadcast/tour/$roundId/$roundId',
        ),
      ],
    },
    gamesByTourId: {'tour': games},
    now: DateTime.utc(2026, 9, 2),
  );
  return bracket.stages.single.matches.single;
}

Games _game(
  String id,
  String roundId,
  (String, int) white,
  (String, int) black,
  String status,
  String roundTag,
  DateTime? lastMoveTime, {
  int? board,
  bool played = true,
}) => Games(
  id: id,
  roundId: roundId,
  roundSlug: roundId,
  tourId: 'tour',
  tourSlug: 'tour',
  players: [_player(white), _player(black)],
  status: status,
  boardNr: board,
  lastMove: played ? 'e2e4' : null,
  lastMoveTime: lastMoveTime,
  pgn: '[Round "$roundTag"]\n\n${played ? '1. e4 ' : ''}$status',
);

Player _player((String, int) player) => Player(
  name: player.$1,
  title: 'GM',
  rating: 2700,
  fideId: player.$2,
  fed: 'USA',
  clock: 0,
  team: '',
);

GamesTourModel _tourModel(Games game) => GamesTourModel(
  gameId: game.id,
  whitePlayer: _card(game.players![0]),
  blackPlayer: _card(game.players![1]),
  whiteTimeDisplay: '',
  blackTimeDisplay: '',
  whiteClockCentiseconds: 0,
  blackClockCentiseconds: 0,
  gameStatus: GameStatus.fromString(game.status),
  roundId: game.roundId,
  roundSlug: game.roundSlug,
  tourId: game.tourId,
  boardNr: game.boardNr,
  lastMove: game.lastMove,
  lastMoveTime: game.lastMoveTime,
  pgn: game.pgn,
);

PlayerCard _card(Player player) => PlayerCard(
  name: player.name,
  federation: player.fed,
  title: player.title,
  rating: player.rating,
  countryCode: player.fed,
  team: null,
  fideId: player.fideId,
);
