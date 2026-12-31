import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever/desktop/widgets/tournament_games_view.dart';
import 'package:chessever/repository/supabase/game/games.dart';
import 'package:chessever/screens/tour_detail/games_tour/utils/knockout_match_detector.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // Total Chess World Championship Tour Pilot 2026, Semifinals (qEXour3L) on
  // 2026-11-17: every game of the stage published on day one as a 0-move `*`
  // board. Games 1-4 played, Game 5 in play.
  group('stages published up front', () {
    GamesTourModel leg(
      int n,
      String white,
      String black, {
      required bool played,
      required bool finished,
      required DateTime roundStart,
    }) => _game(
      '$white-$n',
      n.isOdd ? white : black,
      n.isOdd ? black : white,
      roundSlug: 'game-$n',
      gameStatus: finished ? GameStatus.draw : GameStatus.ongoing,
      roundStartsAt: roundStart,
    ).copyWith(
      lastMove: played ? 'e2e4' : null,
      lastMoveTime: played ? roundStart.add(const Duration(minutes: 5)) : null,
      whiteClockSeconds: played ? 300 : null,
      blackClockSeconds: played ? 300 : null,
    );

    final day = DateTime.utc(2026, 11, 17, 14);
    final games = [
      for (var n = 1; n <= 8; n++)
        leg(
          n,
          'Giri, Anish',
          'Vachier-Lagrave, Maxime',
          played: n <= 5,
          finished: n <= 4,
          roundStart: day.add(Duration(hours: n)),
        ),
      // A match that started later but has nothing in play right now.
      for (var n = 1; n <= 8; n++)
        leg(
          n,
          'Caruana, Fabiano',
          'Firouzja, Alireza',
          played: n <= 4,
          finished: n <= 4,
          roundStart: day.add(Duration(hours: n + 1)),
        ),
    ];

    test('between games, matches keep board order', () {
      final finishedOnly = [
        for (final game in games)
          if (game.roundSlug != 'game-5') game,
      ];
      final withBoards = [
        for (final game in finishedOnly)
          game.copyWith(
            roundId: 'round-${game.roundSlug}',
            // Caruana-Firouzja started and finished later, on board 2.
            boardNr:
                game.whitePlayer.name.startsWith('Caruana') ||
                        game.blackPlayer.name.startsWith('Caruana')
                    ? 2
                    : 1,
          ),
      ];
      expect(
        [
          for (final section in desktopKnockoutMatchSections(withBoards))
            section.header.player1,
        ],
        ['Giri, Anish', 'Caruana, Fabiano'],
      );
    });

    test('side by side, board order holds while another match plays', () {
      // Giri-MVL (board 1) finished Game 5 first; Caruana-Firouzja (board 2)
      // is still playing a game.
      final sideBySide = [
        for (final game in games)
          if (!(game.roundSlug == 'game-5' &&
                  game.whitePlayer.name.startsWith('Caruana') ||
              game.blackPlayer.name.startsWith('Caruana')))
            game.copyWith(
              roundId: 'round-${game.roundSlug}',
              boardNr:
                  game.whitePlayer.name.startsWith('Giri') ||
                          game.blackPlayer.name.startsWith('Giri')
                      ? 1
                      : 2,
              gameStatus:
                  game.roundSlug == 'game-5'
                      ? GameStatus.draw
                      : game.gameStatus,
            ),
        _game(
          'caruana-live',
          'Caruana, Fabiano',
          'Firouzja, Alireza',
          roundSlug: 'game-5',
          boardNr: 2,
          gameStatus: GameStatus.ongoing,
        ).copyWith(
          roundId: 'round-game-5',
          lastMove: 'e2e4',
          lastMoveTime: DateTime.utc(2026, 11, 17, 15, 40),
          whiteClockSeconds: 300,
          blackClockSeconds: 300,
        ),
      ];
      expect(
        [
          for (final section in desktopKnockoutMatchSections(sideBySide))
            section.header.player1,
        ],
        ['Giri, Anish', 'Caruana, Fabiano'],
      );
    });

    test('a match with a game in play comes first', () {
      final sections = desktopKnockoutMatchSections(games);
      expect(sections.first.header.player1, 'Giri, Anish');
    });

    test('live game, then finished newest first, then future games', () {
      final giri = desktopKnockoutMatchSections(
        games,
      ).firstWhere((section) => section.header.player1 == 'Giri, Anish');
      expect(
        [for (final game in giri.header.games) game.roundSlug],
        [
          'game-5',
          'game-4',
          'game-3',
          'game-2',
          'game-1',
          'game-6',
          'game-7',
          'game-8',
        ],
      );
    });
  });

  test(
    'Total Chess resets weighted scores on Day 2 and separates Armageddon',
    () {
      final section =
          desktopKnockoutMatchSections(
            [
                  _game(
                    '7',
                    'Beta',
                    'Alpha',
                    roundSlug: 'game-7-fast-classic',
                    gameStatus: GameStatus.whiteWins,
                  ),
                  _game(
                    '8',
                    'Beta',
                    'Alpha',
                    roundSlug: 'game-8-blitz',
                    gameStatus: GameStatus.blackWins,
                  ),
                  _game('1', 'Alpha', 'Beta', roundSlug: 'game-1-blitz'),
                  _game(
                    '5',
                    'Beta',
                    'Alpha',
                    roundSlug: 'game-5-rapid',
                    gameStatus: GameStatus.blackWins,
                  ),
                  _game(
                    'arm',
                    'Beta',
                    'Alpha',
                    roundSlug: 'armageddon',
                    gameStatus: GameStatus.ongoing,
                  ).copyWith(lastMove: 'e2e4'),
                ]
                .map(
                  (game) => game.copyWith(
                    tourId: '6PTzCQFL',
                    roundId: game.roundSlug,
                  ),
                )
                .toList(),
          ).single;

      expect(section.header.player1, 'Alpha');
      expect(section.totalChessGroups.map((group) => group.label), [
        'Armageddon',
        'Day 2',
        'Day 1',
      ]);
      expect(section.totalChessGroups.map((group) => group.score), [
        null,
        '1–0',
        '4½–8½',
      ]);
      expect(section.header.games.map((game) => game.gameId), [
        'arm',
        '8',
        '7',
        '5',
        '1',
      ]);
    },
  );

  group('confirmed knockout presentation', () {
    test('groups complete player pairings without game-N round slugs', () {
      final games = [
        _game('g1', 'Alpha', 'Beta'),
        _game('g2', 'Beta', 'Alpha'),
        _game('g3', 'Gamma', 'Delta'),
        _game('g4', 'Delta', 'Gamma'),
      ];

      expect(KnockoutMatchDetector.isKnockoutMatchFormat(games), isFalse);
      expect(KnockoutMatchDetector.canGroupConfirmedKnockout(games), isTrue);
      expect(KnockoutMatchDetector.groupByMatches(games), hasLength(2));
    });

    test('supports a one-game match once knockout state is confirmed', () {
      final games = [_game('g1', 'Alpha', 'Beta')];

      expect(KnockoutMatchDetector.canGroupConfirmedKnockout(games), isTrue);
    });

    test('falls back when any game has unresolved placeholder entrants', () {
      final games = [
        _game('g1', 'Alpha', 'Beta'),
        _game('g2', 'Winner of Match 1', 'TBD'),
      ];

      expect(KnockoutMatchDetector.canGroupConfirmedKnockout(games), isFalse);
    });
  });

  group('Desktop knockout games presentation mode', () {
    test('shows match sections only in Match series mode', () {
      expect(
        shouldShowKnockoutMatchSections(
          isKnockout: true,
          canGroup: true,
          presentation: DesktopKnockoutGamesPresentation.matchSeries,
        ),
        isTrue,
      );
      expect(
        shouldShowKnockoutMatchSections(
          isKnockout: true,
          canGroup: true,
          presentation: DesktopKnockoutGamesPresentation.allBoards,
        ),
        isFalse,
      );
    });

    test('does not manufacture match sections for unsupported rounds', () {
      expect(
        shouldShowKnockoutMatchSections(
          isKnockout: false,
          canGroup: true,
          presentation: DesktopKnockoutGamesPresentation.matchSeries,
        ),
        isFalse,
      );
      expect(
        shouldShowKnockoutMatchSections(
          isKnockout: true,
          canGroup: false,
          presentation: DesktopKnockoutGamesPresentation.matchSeries,
        ),
        isFalse,
      );
    });

    test('orders later knockout stages before earlier-stage matches', () {
      final games = [
        _game(
          'qf-board-1',
          'Quarterfinal A',
          'Quarterfinal B',
          roundSlug: 'quarterfinals-match-3-4',
          boardNr: 1,
        ),
        _game(
          'sf-board-1',
          'Semifinal A',
          'Semifinal B',
          roundSlug: 'semifinals-match-2',
          boardNr: 1,
        ),
        _game(
          'qf-board-2',
          'Quarterfinal C',
          'Quarterfinal D',
          roundSlug: 'quarterfinals-match-3-4',
          boardNr: 2,
        ),
      ];

      final matches = orderedKnockoutMatchEntriesForDisplay(games);

      expect(matches, hasLength(3));
      expect(matches.first.value.single.gameId, 'sf-board-1');
      expect(
        matches.skip(1).map((entry) => entry.value.single.gameId),
        <String>['qf-board-1', 'qf-board-2'],
      );
    });

    test('orders latest pairing first within the same knockout stage', () {
      final games = [
        _game(
          'earlier-pairing',
          'Nakamura, Hikaru',
          'Lazavik, Denis',
          roundSlug: 'quarterfinals-match-3-4',
          boardNr: 1,
          roundStartsAt: DateTime.utc(2026, 8, 14, 9, 40),
        ),
        _game(
          'later-pairing',
          'Carlsen, Magnus',
          'Firouzja, Alireza',
          roundSlug: 'quarterfinals-match-3-4',
          boardNr: 2,
          roundStartsAt: DateTime.utc(2026, 8, 14, 11, 40),
        ),
      ];

      expect(
        orderedKnockoutMatchEntriesForDisplay(
          games,
        ).map((entry) => entry.value.single.gameId),
        <String>['later-pairing', 'earlier-pairing'],
      );
    });

    test('keeps vs state neutral before any game result is reported', () {
      final header = KnockoutMatchDetector.createMatchHeader('pairing', [
        _game(
          'g1',
          'Nakamura, Hikaru',
          'Lazavik, Denis',
          gameStatus: GameStatus.ongoing,
        ),
      ]);

      expect(header.hasReportedScore, isFalse);
      expect(header.player1ResultTone, MatchPlayerResultTone.neutral);
      expect(header.player2ResultTone, MatchPlayerResultTone.neutral);
    });

    test('prefers per-game time_start over a shared round start', () {
      final source = Games.fromJson({
        'id': 'scheduled-pairing',
        'round_id': 'shared-quarterfinal-round',
        'round_slug': 'quarterfinals-match-3-4',
        'tour_id': 'playoffs',
        'tour_slug': 'playoffs',
        'players': [
          {'name': 'Nakamura, Hikaru', 'rating': 2792},
          {'name': 'Lazavik, Denis', 'rating': 2621},
        ],
        'status': 'ONGOING',
        'date_start': '2026-08-15',
        'time_start': '11:40:00',
        'round_schedule': {
          'name': 'Quarterfinals | Match 3 & 4',
          'starts_at': '2026-08-15T10:00:00Z',
        },
      });
      final game = GamesTourModel.fromGame(source);
      final header = KnockoutMatchDetector.createMatchHeader('pairing', [game]);

      expect(source.timeStart, '11:40:00');
      expect(source.toJson()['time_start'], '11:40:00');
      expect(game.timeStart, '11:40:00');
      expect(header.startsAt, DateTime.utc(2026, 8, 15, 11, 40));
    });

    test('a match starts when it is played, not when it was put online', () {
      GamesTourModel game(DateTime online, DateTime round, DateTime lastMove) =>
          _game('g', 'White', 'Black', roundStartsAt: round).copyWith(
            dateStart: online,
            timeStart: online.toIso8601String().substring(11, 19),
            lastMoveTime: lastMove,
          );
      final round = DateTime.utc(2026, 12, 28, 9);
      final evening = round.subtract(const Duration(hours: 13));
      final over = round.add(const Duration(hours: 3));
      final tiebreak = over.add(const Duration(hours: 1));

      expect(
        firstGameStart([
          game(tiebreak, tiebreak, tiebreak),
          game(evening, round, over),
        ]),
        round,
      );
      // Played the evening before the planned start.
      expect(
        firstGameStart([
          game(evening, round, evening.add(const Duration(hours: 2))),
        ]),
        evening,
      );
      // No time of its own, only its day.
      final day = DateTime(2026, 12, 28);
      expect(
        firstGameStart([game(evening, round, day).copyWith(gameDay: day)]),
        round,
      );
    });
  });
}

GamesTourModel _game(
  String id,
  String white,
  String black, {
  String roundSlug = 'playoffs',
  int? boardNr,
  PlayerCard? whitePlayer,
  PlayerCard? blackPlayer,
  GameStatus gameStatus = GameStatus.draw,
  DateTime? roundStartsAt,
}) => GamesTourModel(
  gameId: id,
  whitePlayer: whitePlayer ?? _player(white),
  blackPlayer: blackPlayer ?? _player(black),
  whiteTimeDisplay: '',
  blackTimeDisplay: '',
  whiteClockCentiseconds: 0,
  blackClockCentiseconds: 0,
  gameStatus: gameStatus,
  roundId: 'playoffs',
  roundSlug: roundSlug,
  boardNr: boardNr,
  tourId: 'tour',
  roundStartsAt: roundStartsAt,
);

PlayerCard _player(
  String name, {
  String federation = 'FIDE',
  String title = '',
  int rating = 2500,
}) => PlayerCard(
  name: name,
  federation: federation,
  title: title,
  rating: rating,
  countryCode: federation,
  team: null,
);
