import 'package:flutter_test/flutter_test.dart';

import 'package:chessever/desktop/knockout/match_play.dart';
import 'package:chessever/desktop/state/tournament_games.dart';
import 'package:chessever/desktop/widgets/event_games_table.dart';
import 'package:chessever/desktop/widgets/tournament_games_view.dart';
import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';

/// Speed Chess Championship XI, Round of 16 (tour fqCjSUpE, round 60IswAYI)
/// as production held it: all eight matches in ONE round, game 1 and game 2
/// of every match pre-created, only Nakamura vs Erdogmus under way.
const _tour = 'fqCjSUpE';
const _round = '60IswAYI';
const _playedFen =
    'rnbqkbnr/pppp1ppp/8/4p3/4P3/8/PPPP1PPP/RNBQKBNR w KQkq - 0 2';
final _game1End = DateTime.utc(2026, 11, 16, 17, 14, 54);
final _game2Move = DateTime.utc(2026, 11, 16, 17, 25, 59);
final _now = DateTime.utc(2026, 11, 16, 17, 26, 30);

const _players = <String, int>{
  'Nakamura, Hikaru': 2016192,
  'Erdogmus, Yagiz Kaan': 44599790,
  'Carlsen, Magnus': 1503014,
  'Movahed, Sina': 42520835,
  'Abdusattorov, Nodirbek': 14204118,
  'Keymer, Vincent': 12940690,
  'Nihal Sarin': 25092340,
  'Niemann, Hans Moke': 2093596,
  'Firouzja, Alireza': 12573981,
  'Artemiev, Vladislav': 24101605,
  'Caruana, Fabiano': 2020009,
  'Sindarov, Javokhir': 14205483,
  'Lazavik, Denis': 13515110,
  'Andreikin, Dmitry': 4158814,
  'So, Wesley': 5202213,
  'Praggnanandhaa R': 25059530,
};

TournamentGameSummary _row(
  String id,
  int board,
  String white,
  String black, {
  String? tag,
  GameStatus status = GameStatus.ongoing,
  DateTime? movedAt,
  String roundId = _round,
  String roundName = 'Round of 16',
  int? whiteFideId,
  int? blackFideId,
}) {
  final moved = movedAt != null;
  return TournamentGameSummary(
    id: id.contains(':') ? id : '$_round-$id',
    name: '$white - $black',
    whitePlayer: white,
    blackPlayer: black,
    whiteFideId: whiteFideId ?? _players[white],
    blackFideId: blackFideId ?? _players[black],
    hasPgn: tag != null,
    pgn:
        tag == null
            ? null
            : '[Event "Speed Chess Championship"]\n[Round "$tag"]\n'
                '[Board "7"]\n[White "$white"]\n[Black "$black"]\n\n*',
    tourId: _tour,
    roundId: roundId,
    roundSlug: 'round-of-16',
    roundName: roundName,
    boardNumber: board,
    status: status,
    hasStarted: moved,
    lastMoveTime: movedAt,
    fen: moved ? _playedFen : null,
  );
}

/// The production fixture. [tags] adds the PGN `[Round]` tag that the board
/// rail's lean rows never carry.
List<TournamentGameSummary> _fixture({bool tags = false}) {
  String? t(String value) => tags ? value : null;
  return [
    _row(
      'pq36vc',
      1,
      'Nakamura, Hikaru',
      'Erdogmus, Yagiz Kaan',
      tag: t('01.01'),
      status: GameStatus.draw,
      movedAt: _game1End,
    ),
    _row('src7cv', 2, 'Carlsen, Magnus', 'Movahed, Sina', tag: t('01.01')),
    _row(
      '1iw36s7',
      3,
      'Abdusattorov, Nodirbek',
      'Keymer, Vincent',
      tag: t('01.01'),
    ),
    _row('ck9pdy', 4, 'Nihal Sarin', 'Niemann, Hans Moke', tag: t('01.01')),
    _row(
      '78pcxs',
      5,
      'Firouzja, Alireza',
      'Artemiev, Vladislav',
      tag: t('01.01'),
    ),
    _row(
      'um9vyy',
      6,
      'Caruana, Fabiano',
      'Sindarov, Javokhir',
      tag: t('01.01'),
    ),
    _row('1lcthoy', 7, 'Lazavik, Denis', 'Andreikin, Dmitry', tag: t('01.01')),
    _row('1siueax', 8, 'So, Wesley', 'Praggnanandhaa R', tag: t('01.01')),
    _row('67v3yr', 9, 'Niemann, Hans Moke', 'Nihal Sarin', tag: t('01.02')),
    _row('1fw7jih', 10, 'Andreikin, Dmitry', 'Lazavik, Denis', tag: t('01.02')),
    _row('1a45jh4', 11, 'Movahed, Sina', 'Carlsen, Magnus', tag: t('01.02')),
    _row(
      '1md2dlh',
      12,
      'Erdogmus, Yagiz Kaan',
      'Nakamura, Hikaru',
      tag: t('01.02'),
      movedAt: _game2Move,
    ),
    _row(
      '1i7jwd7',
      13,
      'Artemiev, Vladislav',
      'Firouzja, Alireza',
      tag: t('01.02'),
    ),
    _row('1igry3e', 14, 'Praggnanandhaa R', 'So, Wesley', tag: t('01.02')),
    _row(
      'w84g18',
      15,
      'Keymer, Vincent',
      'Abdusattorov, Nodirbek',
      tag: t('01.02'),
    ),
    _row(
      '166s5u7',
      16,
      'Sindarov, Javokhir',
      'Caruana, Fabiano',
      tag: t('01.02'),
    ),
  ];
}

const _expectedSideA = <String>[
  'Nakamura, Hikaru',
  'Carlsen, Magnus',
  'Abdusattorov, Nodirbek',
  'Nihal Sarin',
  'Firouzja, Alireza',
  'Caruana, Fabiano',
  'Lazavik, Denis',
  'So, Wesley',
];

MatchPlayRound<TournamentGameSummary> _build(
  List<TournamentGameSummary> rows,
) =>
    buildMatchPlayRound<TournamentGameSummary>(
      rows,
      (game) => matchPlayFactsOfSummary(game, now: _now),
    )!;

List<String> _sideA(MatchPlayRound<TournamentGameSummary> round) => [
  for (final match in round.matches) match.firstFacts.whiteName,
];

List<String> _ids(Iterable<TournamentGameSummary> games) => [
  for (final game in games) game.id.replaceFirst('$_round-', ''),
];

/// A plain Swiss-style round: eight boards, every pair once.
List<TournamentGameSummary> _plainRound() => [
  for (var board = 1; board <= 8; board++)
    _row(
      'plain-$board',
      board,
      'White $board',
      'Black $board',
      roundId: 'swiss-r5',
      roundName: 'Round 5',
      whiteFideId: 100 + board,
      blackFideId: 200 + board,
      status: board.isEven ? GameStatus.whiteWins : GameStatus.draw,
      movedAt: _game1End.add(Duration(minutes: board)),
    ),
];

/// A World Cup style knockout: game 1 and game 2 of every match in separate
/// source rounds that share a stage name. No pair repeats inside a round.
List<TournamentGameSummary> _legsInSeparateRounds() => [
  for (var match = 1; match <= 4; match++) ...[
    _row(
      'wc-g1-$match',
      match,
      'Seed $match',
      'Challenger $match',
      roundId: 'wc-r1-game-1',
      roundName: 'Round 1',
      whiteFideId: 300 + match,
      blackFideId: 400 + match,
      status: GameStatus.draw,
      movedAt: _game1End.add(Duration(minutes: match)),
    ),
    _row(
      'wc-g2-$match',
      match,
      'Challenger $match',
      'Seed $match',
      roundId: 'wc-r1-game-2',
      roundName: 'Round 1',
      whiteFideId: 400 + match,
      blackFideId: 300 + match,
      status: GameStatus.blackWins,
      movedAt: _game2Move.add(Duration(minutes: match)),
    ),
  ],
];

void main() {
  group('PGN game index', () {
    test('reads S.NN and S.SET.G round tags', () {
      expect(matchPlayGameIndexFromPgn('[Round "01.02"]\n\n*'), (
        set: 0,
        game: 2,
      ));
      expect(
        matchPlayGameIndexFromPgn('[Event "x"]\n[Round "03.02.03"]\n\n*'),
        (set: 2, game: 3),
      );
    });

  });

  group('the match-play gate', () {
    test('the SCC round is match-play', () {
      expect(
        isMatchPlayRound(_fixture(), (game) => matchPlayFactsOfSummary(game)),
        isTrue,
      );
      expect(eventRailMayHoldMatchPlay(_fixture()), isTrue);
    });

    test('a round where every pair meets once is not', () {
      expect(
        isMatchPlayRound(_plainRound(), (g) => matchPlayFactsOfSummary(g)),
        isFalse,
      );
      expect(eventRailMayHoldMatchPlay(_plainRound()), isFalse);
      expect(buildMatchPlayRound(_plainRound(), matchPlayFactsOfSummary), null);
    });

  });

  group('the SCC fixture', () {
    for (final tags in [false, true]) {
      final label = tags ? 'with PGN round tags' : 'from lean rail rows';
      test('folds into eight matches, side A = White of game 1 ($label)', () {
        final round = _build(_fixture(tags: tags));
        expect(round.matches, hasLength(8));
        expect(round.looseGames, isEmpty);
        expect(_sideA(round), _expectedSideA);
      });

    }

    test('a 0-move shell is never live', () {
      final shell = matchPlayFactsOfSummary(_fixture()[1], now: _now);
      expect(shell.hasMoves, isFalse);
      expect(shell.isLive, isFalse);
      final live = matchPlayFactsOfSummary(_fixture()[11], now: _now);
      expect(live.isLive, isTrue);
    });
  });

  group('renumbering robustness', () {
    test('a later game inserted on a low board keeps side A (lean rows)', () {
      // Game 2 finished, game 3 under way; chess.com inserted game 3 at the
      // top of the file and the ingest renumbered every board after it.
      final rows = [
        _row(
          'chess.com:3',
          1,
          'Nakamura, Hikaru',
          'Erdogmus, Yagiz Kaan',
          movedAt: _now,
        ),
        for (final game in _fixture())
          game.id == '$_round-1md2dlh'
              ? _row(
                '1md2dlh',
                game.boardNumber! + 1,
                'Erdogmus, Yagiz Kaan',
                'Nakamura, Hikaru',
                status: GameStatus.blackWins,
                movedAt: _game2Move,
              )
              : _renumbered(game, game.boardNumber! + 1),
      ];
      final round = _build(rows);
      expect(_sideA(round), _expectedSideA);
      final match = round.matches.first;
      expect(_ids(match.displayGames), ['chess.com:3', '1md2dlh', 'pq36vc']);
      expect(match.anchorIsWhite('chess.com:3'), isTrue);
      expect(match.aPoints, 1.5);
      expect(match.bPoints, 0.5);
    });

  });

  group('tournament Games tab sections', () {
    List<GamesTourModel> models({bool tags = false}) => [
      for (final row in _fixture(tags: tags))
        gamesTourModelFromTournamentSummary(row),
    ];

    test('match-play sections: A left, display order, A–B score', () {
      final sections = desktopKnockoutMatchSections(models(tags: true));
      expect(sections, hasLength(8));
      expect([for (final s in sections) s.header.player1], _expectedSideA);
      final nakamura = sections.first;
      expect(nakamura.isMatchPlay, isTrue);
      expect(nakamura.header.player2, 'Erdogmus, Yagiz Kaan');
      expect(
        [for (final game in nakamura.header.games) game.gameId],
        ['$_round-1md2dlh', '$_round-pq36vc'],
      );
      expect(nakamura.header.player1ScoreLabel, '0.5');
      expect(nakamura.header.player2ScoreLabel, '0.5');
      expect(nakamura.anchorIsWhiteById, {
        '$_round-pq36vc': true,
        '$_round-1md2dlh': false,
      });
    });

    test('other knockout rounds keep the detector sections', () {
      final legs = [
        for (final row in _legsInSeparateRounds())
          gamesTourModelFromTournamentSummary(row),
      ];
      final sections = desktopKnockoutMatchSections(legs);
      final expected = orderedKnockoutMatchEntriesForDisplay(legs);
      expect(
        [for (final s in sections) s.key],
        [for (final e in expected) e.key],
      );
      expect(
        [
          for (final s in sections) [for (final g in s.header.games) g.gameId],
        ],
        [
          for (final e in expected)
            [for (final g in knockoutMatchGamesForDisplay(e.value)) g.gameId],
        ],
      );
      expect(sections.every((s) => !s.isMatchPlay), isTrue);
    });

  });


  group('focus follow', () {
    MatchPlayGameFacts g(String id, {bool moves = false, bool done = false}) =>
        MatchPlayGameFacts(
          id: id,
          roundId: _round,
          whiteName: 'A',
          blackName: 'B',
          isFinished: done,
          hasMoves: moves || done,
        );

    MatchPlayFollowDecision step(
      MatchPlayFollowState? previous,
      List<MatchPlayGameFacts> games, {
      String focus = 'g1',
      bool analysing = false,
      bool sawEnd = true,
    }) => decideMatchPlayFocusFollow(
      previous: previous,
      focusedGameId: focus,
      matchGames: games,
      sawFocusedGameEnd: sawEnd,
      isUserAnalysing: () => analysing,
    );

    test('follows once when the next game starts while watching', () {
      final first = step(null, [g('g1', done: true), g('g2')]);
      expect(first.followGameId, isNull);
      expect(first.state!.suppressed, isFalse);
      final started = step(first.state, [
        g('g1', done: true),
        g('g2', moves: true),
      ]);
      expect(started.followGameId, 'g2');
      final again = step(started.state, [
        g('g1', done: true),
        g('g2', moves: true),
      ]);
      expect(again.followGameId, isNull);
    });

    test('never jumps on the first look at a historical game', () {
      final first = step(null, [
        g('g1', done: true),
        g('g2', done: true),
        g('g3', moves: true),
      ]);
      expect(first.followGameId, isNull);
      expect(first.state!.suppressed, isTrue);
      // The reader chose game 1 after game 3 was live: game 4 must not pull.
      final next = step(first.state, [
        g('g1', done: true),
        g('g2', done: true),
        g('g3', done: true),
        g('g4', moves: true),
      ]);
      expect(next.followGameId, isNull);
    });

  });
}

TournamentGameSummary _renumbered(TournamentGameSummary game, int board) =>
    TournamentGameSummary(
      id: game.id,
      name: game.name,
      whitePlayer: game.whitePlayer,
      blackPlayer: game.blackPlayer,
      whiteFideId: game.whiteFideId,
      blackFideId: game.blackFideId,
      hasPgn: game.hasPgn,
      pgn: game.pgn,
      tourId: game.tourId,
      roundId: game.roundId,
      roundSlug: game.roundSlug,
      roundName: game.roundName,
      boardNumber: board,
      status: game.status,
      hasStarted: game.hasStarted,
      lastMoveTime: game.lastMoveTime,
      fen: game.fen,
    );
