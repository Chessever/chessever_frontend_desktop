// Time-control segments of a match-play match (Speed Chess Championship:
// 5+1, then 3+1, then 1+1) in the board rail and on the Games tab, from the
// real Caruana–Sindarov Round of 16 match.
//
// With MATCH_TC_PREVIEW_DIR set it also writes PNGs of the rail and of the
// Games tab match header at 1280 and 375 px, with and without the segments:
//
//   MATCH_TC_PREVIEW_DIR=/tmp/match-tc flutter test \
//     test/desktop/match_time_control_segments_view_test.dart
import 'dart:convert';
import 'dart:io';

import 'package:chessever/desktop/knockout/match_play.dart';
import 'package:chessever/desktop/knockout/match_time_controls.dart';
import 'package:chessever/desktop/state/tournament_games.dart';
import 'package:chessever/desktop/widgets/event_games_table.dart';
import 'package:chessever/desktop/widgets/match_time_control_segments_view.dart';
import 'package:chessever/desktop/widgets/tournament_games_view.dart';
import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever/utils/match_time_control_segments.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forui/forui.dart';

const _tour = 'fqCjSUpE';
const _round = '60IswAYI';
const _playedFen =
    'rnbqkbnr/pppp1ppp/8/4p3/4P3/8/PPPP1PPP/RNBQKBNR w KQkq - 0 2';
const _fideIds = <String, int>{
  'Caruana, Fabiano': 2020009,
  'Sindarov, Javokhir': 14205483,
};

final List<Map<String, dynamic>> _rows = [
  for (final row
      in (jsonDecode(
                File(
                  'test/fixtures/scc_2026_r16_caruana_sindarov.json',
                ).readAsStringSync(),
              )
              as Map<String, dynamic>)['games']
          as List)
    row as Map<String, dynamic>,
];

/// The rail's lean rows: no PGN, so no `[Round]` tag; game order comes from
/// results and move times, exactly as production reads them.
List<TournamentGameSummary> _railRows() => [
  for (final row in _rows)
    TournamentGameSummary(
      id: row['id'] as String,
      name: '${row['white']} - ${row['black']}',
      whitePlayer: row['white'] as String,
      blackPlayer: row['black'] as String,
      whiteFideId: _fideIds[row['white']],
      blackFideId: _fideIds[row['black']],
      whiteTitle: 'GM',
      blackTitle: 'GM',
      whiteFederation: row['white'] == 'Caruana, Fabiano' ? 'USA' : 'UZB',
      blackFederation: row['black'] == 'Caruana, Fabiano' ? 'USA' : 'UZB',
      whiteRating: row['white'] == 'Caruana, Fabiano' ? 2738 : 2725,
      blackRating: row['black'] == 'Caruana, Fabiano' ? 2738 : 2725,
      hasPgn: false,
      tourId: _tour,
      roundId: _round,
      roundSlug: 'round-of-16',
      roundName: 'Round of 16',
      status: GameStatus.fromString(row['status'] as String?),
      hasStarted: true,
      lastMoveTime: DateTime.parse(row['lastMoveTime'] as String),
      fen: _playedFen,
    ),
];

PlayerCard _card(String name) => PlayerCard(
  name: name,
  federation: name == 'Caruana, Fabiano' ? 'USA' : 'UZB',
  title: 'GM',
  rating: name == 'Caruana, Fabiano' ? 2738 : 2725,
  countryCode: name == 'Caruana, Fabiano' ? 'US' : 'UZ',
  team: null,
  fideId: _fideIds[name],
);

/// The Games tab's rows: no PGN either.
List<GamesTourModel> _tourRows() => [
  for (final row in _rows)
    GamesTourModel(
      gameId: row['id'] as String,
      whitePlayer: _card(row['white'] as String),
      blackPlayer: _card(row['black'] as String),
      whiteTimeDisplay: '',
      blackTimeDisplay: '',
      whiteClockCentiseconds: 0,
      blackClockCentiseconds: 0,
      gameStatus: GameStatus.fromString(row['status'] as String?),
      roundId: _round,
      roundSlug: 'round-of-16',
      tourId: _tour,
      fen: _playedFen,
      lastMoveTime: DateTime.parse(row['lastMoveTime'] as String),
    ),
];

Map<String, String> get _timeControlById => {
  for (final row in _rows) row['id'] as String: row['timeControl'] as String,
};

Future<void> _loadFonts() async {
  final inter = FontLoader(FThemes.zinc.dark.typography.defaultFontFamily);
  for (final weight in ['Regular', 'Medium', 'SemiBold', 'Bold']) {
    inter.addFont(
      rootBundle.load('packages/forui/assets/fonts/inter/Inter-$weight.ttf'),
    );
  }
  await inter.load();
  final icons = FontLoader('MaterialIcons')
    ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'));
  await icons.load();
}

/// A run of [a] side-A wins, [b] side-B wins, [d] draws and [live] games in
/// progress at [timeControl].
List<MatchSegmentGame> _run(
  String timeControl,
  String prefix, {
  int a = 0,
  int b = 0,
  int d = 0,
  int live = 0,
}) {
  var n = 0;
  MatchSegmentGame game(double? ap, double? bp) => MatchSegmentGame(
    id: '$prefix${n++}',
    timeControl: timeControl,
    played: true,
    aPoints: ap,
    bPoints: bp,
  );
  return [
    for (var i = 0; i < a; i++) game(1, 0),
    for (var i = 0; i < b; i++) game(0, 1),
    for (var i = 0; i < d; i++) game(0.5, 0.5),
    for (var i = 0; i < live; i++) game(null, null),
  ];
}

List<MatchTimeControlSegment> _fixtureSegments() {
  final section = desktopKnockoutMatchSections(_tourRows()).single;
  return matchPlayTimeControlSegments(
    chronology: section.matchPlayChronology!,
    anchorIsWhiteById: section.anchorIsWhiteById!,
    timeControlOf: (id) => _timeControlById[id],
  );
}

void main() {
  setUpAll(_loadFonts);
  setUp(resetMatchTimeControlCacheForTesting);

  group('the rule over what the screens hold', () {
    test('rail rows without PGN still score 3/3/2½ vs 4/5/4½', () {
      final round =
          buildMatchPlayRound<TournamentGameSummary>(
            _railRows(),
            (game) => matchPlayFactsOfSummary(game, now: DateTime.utc(2027)),
          )!;
      final match = round.matches.single;
      // Side A is White of game 1.
      expect(match.firstFacts.whiteName, 'Caruana, Fabiano');
      final segments = matchPlayTimeControlSegments(
        chronology: match.chronologicalFacts,
        anchorIsWhiteById: match.anchorIsWhiteById,
        timeControlOf: (id) => _timeControlById[id],
      );
      expect([for (final s in segments) s.label], ['5+1', '3+1', '1+1']);
      expect(
        [for (final s in segments) matchSegmentScoreLabel(s)],
        ['3–4', '3–5', '2½–4½'],
      );
      expect(match.aPoints, 8.5);
      expect(match.bPoints, 13.5);
    });

    test('Games tab sections carry the match for its segments', () {
      final section = desktopKnockoutMatchSections(_tourRows()).single;
      expect(section.header.player1Card.name, 'Caruana, Fabiano');
      final segments = matchPlayTimeControlSegments(
        chronology: section.matchPlayChronology!,
        anchorIsWhiteById: section.anchorIsWhiteById!,
        timeControlOf: (id) => _timeControlById[id],
      );
      expect(
        [for (final s in segments) (s.aPoints, s.bPoints)],
        [(3.0, 4.0), (3.0, 5.0), (2.5, 4.5)],
      );
    });

    test('rail runs follow the display order, shells stay put', () {
      final segments = matchTimeControlSegments(const [
        MatchSegmentGame(id: 'g1', timeControl: '300+1', played: true),
        MatchSegmentGame(id: 'g2', timeControl: '300+1', played: true),
        MatchSegmentGame(id: 'g3', timeControl: '60+1', played: true),
      ]);
      // Newest first, then a shell.
      final runs = eventRailTimeControlRuns([
        'g3',
        'g2',
        'g1',
        'shell',
      ], segments);
      expect(
        [for (final r in runs) (r.start, r.end, r.segment?.label)],
        [(0, 1, '1+1'), (1, 4, '5+1')],
      );
      expect(eventRailTimeControlRuns(['a', 'b'], const []), [
        (start: 0, end: 2, segment: null),
      ]);
    });
  });

  group('Games tab match header', () {
    // Every case at desktop width (the 1280 px window's Games tab) and at a
    // 375 px phone (343 px card) and a 320 px phone (288 px card), dark and
    // light. The card must keep the pre-redesign height: 56 px for a
    // one-clock match and 74 px with the segment line (one 15 px line + 3 px
    // gap), 2208a411 / 8328be0a.
    final cases =
        <String, ({List<MatchTimeControlSegment> segments, bool showScore})>{
          'three': (segments: _fixtureSegments(), showScore: true),
          'two': (
            segments: matchTimeControlSegments([
              ..._run('300+1', 'a', a: 4, b: 3, d: 1),
              ..._run('180+1', 'b', a: 1, b: 1, d: 2),
            ]),
            showScore: true,
          ),
          'long': (
            segments: matchTimeControlSegments([
              ..._run('300+1', 'a', a: 10, b: 9, d: 5),
              ..._run('180+1', 'b', a: 8, b: 12, d: 4),
              ..._run('60+1', 'c', a: 9, b: 10, d: 5),
            ]),
            showScore: true,
          ),
          'live': (
            segments: matchTimeControlSegments([
              ..._run('300+1', 'a', a: 3, b: 2),
              ..._run('180+1', 'b', a: 1, b: 2, d: 1),
              ..._run('60+1', 'c', a: 1, live: 1),
            ]),
            showScore: true,
          ),
          'hidden-scores': (segments: _fixtureSegments(), showScore: false),
          'one-clock': (
            segments: const <MatchTimeControlSegment>[],
            showScore: true,
          ),
        };

    test('the cases hold what they name', () {
      expect(
        [
          for (final s in cases['long']!.segments)
            matchSegmentScoreLabel(s, decimal: true),
        ],
        ['12.5–11.5', '10–14', '11.5–12.5'],
      );
      expect(
        [
          for (final s in cases['two']!.segments)
            matchSegmentScoreLabel(s, decimal: true),
        ],
        ['4.5–3.5', '2–2'],
      );
      final live = cases['live']!.segments.last;
      expect(live.finishedGames, lessThan(live.gameCount));
    });
  });
}
