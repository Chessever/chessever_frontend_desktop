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
import 'dart:ui' as ui;

import 'package:chessever/desktop/knockout/match_play.dart';
import 'package:chessever/desktop/knockout/match_time_controls.dart';
import 'package:chessever/desktop/state/active_board_game.dart';
import 'package:chessever/desktop/state/desktop_tabs.dart';
import 'package:chessever/desktop/state/tournament_games.dart';
import 'package:chessever/desktop/widgets/event_games_table.dart';
import 'package:chessever/desktop/widgets/match_time_control_segments_view.dart';
import 'package:chessever/desktop/widgets/tournament_games_view.dart';
import 'package:chessever/repository/supabase/game/game_stream_repository.dart';
import 'package:chessever/repository/supabase/game/games.dart';
import 'package:chessever/screens/chessboard/provider/game_pgn_stream_provider.dart';
import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever/screens/tour_detail/games_tour/providers/games_tour_provider.dart';
import 'package:chessever/screens/tour_detail/games_tour/providers/knockout_tournament_state_provider.dart';
import 'package:chessever/screens/tour_detail/games_tour/utils/knockout_match_detector.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:chessever/utils/date_time_provider.dart';
import 'package:chessever/utils/match_time_control_segments.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forui/forui.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'support/current_broadcast_games.dart';
import 'support/real_tab_fixture.dart';

const _tour = 'fqCjSUpE';
const _round = '60IswAYI';
const _playedFen =
    'rnbqkbnr/pppp1ppp/8/4p3/4P3/8/PPPP1PPP/RNBQKBNR w KQkq - 0 2';
const _fideIds = <String, int>{
  'Caruana, Fabiano': 2020009,
  'Sindarov, Javokhir': 14205483,
};
final _outDir = Platform.environment['MATCH_TC_PREVIEW_DIR'];
const _shot = ValueKey('match-tc-shot');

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

void _seedTimeControls() {
  for (final row in _rows) {
    rememberMatchTimeControlForTesting(
      row['id'] as String,
      row['timeControl'] as String,
    );
  }
}

Map<String, String> get _timeControlById => {
  for (final row in _rows) row['id'] as String: row['timeControl'] as String,
};

String get _lastGameId =>
    ([..._rows]..sort(
          (a, b) => (a['round'] as String).compareTo(b['round'] as String),
        )).last['id']
        as String;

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

ThemeData _themeFor(ThemeData base) => base.copyWith(
  textTheme: base.textTheme.apply(
    fontFamily: FThemes.zinc.dark.typography.defaultFontFamily,
  ),
);

class _IdleGames extends StateNotifier<AsyncValue<List<Games>>>
    implements GamesTourNotifier {
  _IdleGames() : super(const AsyncValue.data(<Games>[]));

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);

  @override
  void setDesktopPollingConsumer({
    required String consumerId,
    required bool active,
  }) {}

  @override
  void removeDesktopPollingConsumer(String consumerId) {}
}

Widget _app(
  Widget child, {
  List<Override> overrides = const [],
  bool light = false,
}) {
  final theme = _themeFor(light ? AppTheme.lightTheme : AppTheme.darkTheme);
  final colors = theme.extension<ChessColors>()!;
  return ProviderScope(
    overrides: overrides,
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: theme,
      themeAnimationDuration: Duration.zero,
      home: Scaffold(
        backgroundColor: colors.background,
        body: DefaultTextStyle.merge(
          style: TextStyle(
            color: colors.foreground,
            fontFamily: FThemes.zinc.dark.typography.defaultFontFamily,
          ),
          child: Align(
            alignment: Alignment.topLeft,
            child: RepaintBoundary(key: _shot, child: child),
          ),
        ),
      ),
    ),
  );
}

Widget _rail({
  required double width,
  required double height,
  bool light = false,
}) {
  final games = _railRows();
  final activeId = _lastGameId;
  final background = light ? ChessColors.light.background : kBackgroundColor;
  return _app(
    SizedBox(
      width: width,
      height: height,
      child: ColoredBox(
        color: background,
        child: const EventGamesTable(tabId: 'fixture-board'),
      ),
    ),
    light: light,
    overrides: [
      currentBroadcastGames,
      gamesTourProvider.overrideWith((ref, tourId) => _IdleGames()),
      isTeamEventProvider.overrideWith((ref, id) => false),
      knockoutTournamentStateProvider.overrideWith(
        (ref, id) => KnockoutTournamentState(
          isKnockout: true,
          isTeamEvent: false,
          stageName: null,
          allGames: const <GamesTourModel>[],
        ),
      ),
      desktopTabsProvider.overrideWith((ref) => realTabFixture()),
      boardTabGameArgsByTabIdProvider.overrideWith(
        (ref) => {
          'fixture-board': BoardTabGameArgs(
            gameId: activeId,
            pgn: '1. e4 e5 *',
            label: 'Speed Chess Championship',
            whiteName: 'Sindarov, Javokhir',
            blackName: 'Caruana, Fabiano',
            tournamentTitle: 'Speed Chess Championship',
            eventGames: games,
            gameListSelectedId: activeId,
          ),
        },
      ),
      gameUpdatesStreamProvider.overrideWith(
        (ref, gameId) => const Stream<Map<String, dynamic>?>.empty(),
      ),
      gameUpdatesBatchStreamProvider.overrideWith(
        (ref, key) => const Stream<Map<String, LiveGameUpdate>>.empty(),
      ),
      dateTimeProvider.overrideWith(
        (ref) => Stream.value(DateTime.utc(2026, 12, 17, 12)),
      ),
    ],
  );
}

Future<void> _capture(WidgetTester tester, String name) async {
  final dir = _outDir;
  if (dir == null) return;
  final boundary = tester.renderObject<RenderRepaintBoundary>(
    find.byKey(_shot),
  );
  await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: 2);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    Directory(dir).createSync(recursive: true);
    File('$dir/$name.png').writeAsBytesSync(bytes!.buffer.asUint8List());
  });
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

/// The real Caruana–Sindarov header, its totals and game count made to
/// match [segments] (the fixture's own when empty).
MatchHeaderModel _headerFor(List<MatchTimeControlSegment> segments) {
  final real = desktopKnockoutMatchSections(_tourRows()).single.header;
  if (segments.isEmpty) return real;
  final count = segments.fold(0, (sum, s) => sum + s.gameCount);
  return MatchHeaderModel(
    matchKey: real.matchKey,
    player1Card: real.player1Card,
    player2Card: real.player2Card,
    player1Score: segments.fold(0.0, (sum, s) => sum + s.aPoints),
    player2Score: segments.fold(0.0, (sum, s) => sum + s.bPoints),
    games: [for (var i = 0; i < count; i++) real.games[i % real.games.length]],
    roundName: real.roundName,
    isComplete: real.isComplete,
  );
}

List<TextSpan> _spans(WidgetTester tester, Finder finder) {
  final spans = <TextSpan>[];
  for (final element
      in find
          .descendant(of: finder, matching: find.byType(RichText))
          .evaluate()) {
    (element.widget as RichText).text.visitChildren((span) {
      if (span is TextSpan && span.text != null) spans.add(span);
      return true;
    });
  }
  return spans;
}

/// The text a finder holds, without the tempo glyph.
String _plain(WidgetTester tester, Finder finder) =>
    [
      for (final span in _spans(tester, finder))
        if (!_isIcon(span)) span.text!,
    ].join();

bool _isIcon(TextSpan span) => span.style?.fontFamily == 'MaterialIcons';

/// The score figures (not the dash), side A first.
List<TextSpan> _scoreSpans(WidgetTester tester, Finder finder) => [
  for (final span in _spans(tester, finder))
    if (!_isIcon(span) &&
        span.style?.fontSize == MatchSegmentType.scoreSize &&
        span.text != '–')
      span,
];

/// The segment type scale: an 11 px w500 `secondary` label with its
/// cap-height glyph, 12 px w700 tabular scores in the given side colours,
/// and the main score's dash colour.
void _expectSegmentType(
  WidgetTester tester,
  Finder labelFinder,
  Finder scoreFinder,
  ({Color a, Color b})? scoreColors,
  ChessColors colors,
) {
  final labelSpans = [
    for (final span in _spans(tester, labelFinder))
      if (span.style?.fontSize == MatchSegmentType.labelSize && !_isIcon(span))
        span,
  ];
  // The tempo glyph, when shown, is the label's size and colour.
  for (final icon in tester.widgetList<Icon>(
    find.descendant(of: labelFinder, matching: find.byType(Icon)),
  )) {
    expect(icon.size, MatchSegmentType.iconSize);
    expect(icon.color, colors.secondary);
  }
  expect(labelSpans, isNotEmpty);
  for (final span in labelSpans) {
    expect(span.style!.color, colors.secondary);
    expect(span.style!.fontWeight, MatchSegmentType.labelWeight);
  }
  final sizes = {
    for (final span in [
      ..._spans(tester, labelFinder),
      ..._spans(tester, scoreFinder),
    ])
      if (span.text!.trim().isNotEmpty) span.style!.fontSize,
  };
  // At most two text sizes in a segment.
  expect(
    sizes.difference({MatchSegmentType.labelSize, MatchSegmentType.scoreSize}),
    isEmpty,
  );
  if (scoreColors == null) return;
  final scores = _scoreSpans(tester, scoreFinder);
  expect(scores, hasLength(2));
  for (final span in scores) {
    expect(span.style!.fontWeight, MatchSegmentType.scoreWeight);
    expect(span.style!.fontFeatures, const [FontFeature.tabularFigures()]);
  }
  expect(scores.first.style!.color, scoreColors.a);
  expect(scores.last.style!.color, scoreColors.b);
  final dash = _spans(tester, scoreFinder).firstWhere((s) => s.text == '–');
  expect(dash.style!.color, matchScoreDashColor(colors));
  expect(dash.style!.color, colors.secondary);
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

  group('board rail', () {
    testWidgets('a divider opens each time-control run of the open match', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(EventGamesTable.width, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      _seedTimeControls();
      await tester.pumpWidget(
        _rail(width: EventGamesTable.width, height: 1400),
      );
      await tester.pump();

      expect(find.byType(MatchSegmentDivider), findsNWidgets(3));
      Finder label(String tc) =>
          find.byKey(ValueKey('match-segment-label-$tc'));
      Finder score(String tc) =>
          find.byKey(ValueKey('match-segment-score-$tc'));
      expect(_plain(tester, label('60+1')), '1+1');
      expect(_plain(tester, label('180+1')), '3+1');
      expect(_plain(tester, label('300+1')), '5+1');
      expect(_plain(tester, score('60+1')), '2½–4½');
      expect(_plain(tester, score('180+1')), '3–5');
      expect(_plain(tester, score('300+1')), '3–4');
      // Newest segment first, like the rows under it.
      expect(
        tester.getTopLeft(label('60+1')).dy,
        lessThan(tester.getTopLeft(label('180+1')).dy),
      );
      expect(
        tester.getTopLeft(label('180+1')).dy,
        lessThan(tester.getTopLeft(label('300+1')).dy),
      );
      // The header strip's type and colours: Sindarov (side B) leads every
      // segment, so side A reads in error red and side B in accent.
      _expectSegmentType(tester, label('60+1'), score('60+1'), (
        a: ChessColors.dark.error,
        b: ChessColors.dark.accent,
      ), ChessColors.dark);
      // Label and score share one baseline across the hairline.
      expect(
        tester.getSize(label('60+1')).height,
        tester.getSize(score('60+1')).height,
      );
      expect(
        tester.getTopLeft(label('60+1')).dy,
        tester.getTopLeft(score('60+1')).dy,
      );
      expect(tester.takeException(), isNull);
      await _capture(tester, 'rail-1280-after');

      await tester.pumpWidget(
        _rail(width: EventGamesTable.width, height: 1400, light: true),
      );
      await tester.pump();
      expect(tester.takeException(), isNull);
      await _capture(tester, 'rail-1280-light-after');
    });

    testWidgets('without clocks the rail is unchanged', (tester) async {
      tester.view.physicalSize = const Size(EventGamesTable.width, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        _rail(width: EventGamesTable.width, height: 1400),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.byType(MatchSegmentDivider), findsNothing);
      expect(tester.takeException(), isNull);
      await _capture(tester, 'rail-1280-before');
    });

    // At 375 px the web app shows the board as a swipe carousel with no
    // section headers; the match view there is the Games tab header below.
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

    for (final MapEntry(key: themeName, value: light)
        in const {'dark': false, 'light': true}.entries) {
      for (final MapEntry(key: widthName, value: width)
          in const {'1280': 1000.0, '375': 343.0, '320': 288.0}.entries) {
        for (final MapEntry(key: caseName, value: spec) in cases.entries) {
          testWidgets('$caseName at $widthName px ($themeName)', (
            tester,
          ) async {
            tester.view.physicalSize = Size(width + 32, 140);
            tester.view.devicePixelRatio = 1;
            addTearDown(tester.view.reset);
            final colors = light ? ChessColors.light : ChessColors.dark;
            final segments = spec.segments;
            final header = _headerFor(segments);
            await tester.pumpWidget(
              _app(
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: SizedBox(
                    width: width,
                    child: buildKnockoutMatchSectionHeaderForTesting(
                      header,
                      showSchedule: false,
                      showScore: spec.showScore,
                      timeControlSegments: segments,
                    ),
                  ),
                ),
                light: light,
              ),
            );
            await tester.pumpAndSettle();
            expect(tester.takeException(), isNull);

            // The hard rule: the pre-redesign header height.
            expect(
              tester.getSize(find.byType(AnimatedContainer).first).height,
              segments.isEmpty ? 56.0 : 74.0,
            );
            await _capture(tester, 'header-$caseName-$widthName-$themeName');
            if (segments.isEmpty) {
              expect(find.byType(MatchSegmentStrip), findsNothing);
              return;
            }

            final cells = [
              for (final segment in segments)
                find.byKey(
                  ValueKey('match-segment-cell-${segment.timeControl}'),
                ),
            ];
            // One line box for every cell. Desktop and phones hold the
            // segments on one line under the caption (a phone may drop the
            // tempo glyphs), except three long scores on a 320 px phone: the
            // caption then joins the segments in two even rows inside the
            // same height.
            final caption = find.byKey(const ValueKey('match-segment-caption'));
            expect(caption, findsOneWidget);
            expect(_plain(tester, caption), '${header.games.length} games');
            expect(
              {for (final c in cells) tester.getSize(c).height},
              {MatchSegmentStrip.rowHeight},
            );
            final tops = {for (final c in cells) tester.getTopLeft(c).dy};
            if (widthName == '1280') {
              for (final cell in cells) {
                expect(
                  find.descendant(of: cell, matching: find.byType(Icon)),
                  findsOneWidget,
                );
              }
            }
            if (caseName == 'long' && widthName == '320') {
              expect(tops.length, 2);
              expect(
                tester.getTopLeft(caption).dy,
                tester.getTopLeft(cells.first).dy,
              );
            } else {
              expect(tops.length, 1);
              expect(
                tester.getBottomLeft(caption).dy,
                lessThanOrEqualTo(tester.getTopLeft(cells.first).dy),
              );
            }
            // Never squeezed: every cell gets its natural width.
            for (final cell in cells) {
              final paragraph = tester.renderObject<RenderParagraph>(
                find
                    .descendant(of: cell, matching: find.byType(RichText))
                    .first,
              );
              expect(paragraph.didExceedMaxLines, isFalse);
              expect(
                tester.getSize(cell).width - paragraph.size.width,
                greaterThanOrEqualTo(2 * MatchSegmentStrip.cellPaddingX - 1),
              );
            }

            // The main score's colours, side by side.
            final mainA =
                spec.showScore
                    ? tester
                        .widget<Text>(find.text(header.player1ScoreLabel).first)
                        .style!
                        .color
                    : null;
            for (var i = 0; i < segments.length; i++) {
              final segment = segments[i];
              _expectSegmentType(
                tester,
                cells[i],
                cells[i],
                spec.showScore && segment.finishedGames > 0
                    ? (
                      a: matchScoreToneColor(
                        colors,
                        matchSegmentTone(segment, sideA: true),
                      ),
                      b: matchScoreToneColor(
                        colors,
                        matchSegmentTone(segment, sideA: false),
                      ),
                    )
                    : null,
                colors,
              );
            }
            if (caseName == 'three') {
              // Sindarov leads the match and every segment: the segment
              // colours are literally the main score's.
              final spans = _scoreSpans(tester, cells.first);
              expect(spans.first.style!.color, mainA);
              expect(spans.first.style!.color, colors.error);
              expect(spans.last.style!.color, colors.accent);
            }
            // The live segment's subtle tonal fill; finished ones are bare.
            final currentIndex = segments.indexWhere(
              (s) => s.finishedGames < s.gameCount,
            );
            for (var i = 0; i < segments.length; i++) {
              final decoration = tester.widget<Container>(cells[i]).decoration;
              if (i == currentIndex) {
                expect(
                  (decoration as BoxDecoration).color,
                  colors.foreground.withValues(
                    alpha: MatchSegmentStrip.highlightAlpha(colors),
                  ),
                );
              } else {
                expect(decoration, isNull);
              }
            }
            if (!spec.showScore) {
              expect(_scoreSpans(tester, cells.first), isEmpty);
            }
          });
        }
      }
    }

    testWidgets('very narrow widths drop the glyphs, then wrap evenly', (
      tester,
    ) async {
      final segments = matchTimeControlSegments([
        ..._run('300+1', 'a', a: 10, b: 9, d: 5),
        ..._run('180+1', 'b', a: 8, b: 12, d: 4),
        ..._run('60+1', 'c', a: 9, b: 10, d: 5),
      ]);
      tester.view.physicalSize = const Size(300, 120);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        _app(
          SizedBox(
            width: 300,
            height: 100,
            child: ColoredBox(
              color: ChessColors.dark.panel,
              child: Center(
                child: SizedBox(
                  width: 260,
                  child: MatchSegmentStrip(
                    segments: segments,
                    decimalPoints: true,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      final cells = [
        for (final segment in segments)
          find.byKey(ValueKey('match-segment-cell-${segment.timeControl}')),
      ];
      // No tempo glyph once the clocks must carry the line alone.
      expect(
        find.descendant(of: cells.first, matching: find.byType(Icon)),
        findsNothing,
      );
      final firstRowTop = tester.getTopLeft(cells[0]).dy;
      expect(tester.getTopLeft(cells[1]).dy, firstRowTop);
      expect(tester.getTopLeft(cells[2]).dy, greaterThan(firstRowTop));
      final stripCenter = tester.getCenter(find.byType(MatchSegmentStrip)).dx;
      expect(tester.getCenter(cells[2]).dx, closeTo(stripCenter, 1));
      await _capture(tester, 'strip-260-wrap');
    });

    testWidgets('segment semantics name the clock, score and live state', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      final segments = matchTimeControlSegments(const [
        MatchSegmentGame(
          id: 'a',
          timeControl: '300+1',
          played: true,
          aPoints: 1,
          bPoints: 0,
        ),
        MatchSegmentGame(
          id: 'b',
          timeControl: '180+1',
          played: true,
          aPoints: 0.5,
          bPoints: 0.5,
        ),
        MatchSegmentGame(id: 'c', timeControl: '60+1', played: true),
      ]);
      await tester.pumpWidget(
        _app(
          Center(
            child: MatchSegmentStrip(segments: segments, decimalPoints: true),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final label = tester.getSemantics(find.byType(MatchSegmentStrip)).label;
      expect(label, contains('5+1, games 1 to 1, 1–0'));
      expect(label, contains('3+1, games 2 to 2, 0.5–0.5'));
      expect(label, contains('1+1, games 3 to 3, in progress'));
      expect(tester.takeException(), isNull);
      handle.dispose();
    });
  });
}
