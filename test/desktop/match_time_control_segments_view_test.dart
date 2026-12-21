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
      expect(find.text('1+1'), findsOneWidget);
      expect(find.text('3+1'), findsOneWidget);
      expect(find.text('5+1'), findsOneWidget);
      expect(find.text('2½–4½'), findsOneWidget);
      expect(find.text('3–5'), findsOneWidget);
      expect(find.text('3–4'), findsOneWidget);
      // Newest segment first, like the rows under it.
      expect(
        tester.getTopLeft(find.text('1+1')).dy,
        lessThan(tester.getTopLeft(find.text('3+1')).dy),
      );
      expect(
        tester.getTopLeft(find.text('3+1')).dy,
        lessThan(tester.getTopLeft(find.text('5+1')).dy),
      );
      final labelStyle = tester.widget<Text>(find.text('1+1')).style!;
      final scoreStyle = tester.widget<Text>(find.text('2½–4½')).style!;
      expect(labelStyle.fontSize, greaterThanOrEqualTo(12));
      expect(scoreStyle.fontSize, greaterThanOrEqualTo(13));
      expect(scoreStyle.color, ChessColors.dark.foreground);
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
    for (final MapEntry(key: themeName, value: light)
        in const {'dark': false, 'light': true}.entries) {
      for (final MapEntry(key: label, value: width)
          in const {'1280': 1000.0, '375': 343.0}.entries) {
        testWidgets('segment strip at $label px ($themeName)', (tester) async {
          tester.view.physicalSize = Size(width + 32, 220);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.reset);
          final section = desktopKnockoutMatchSections(_tourRows()).single;
          final segments = matchPlayTimeControlSegments(
            chronology: section.matchPlayChronology!,
            anchorIsWhiteById: section.anchorIsWhiteById!,
            timeControlOf: (id) => _timeControlById[id],
          );

          Future<double> pump(List<MatchTimeControlSegment> segments) async {
            await tester.pumpWidget(
              _app(
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: SizedBox(
                    width: width,
                    child: buildKnockoutMatchSectionHeaderForTesting(
                      section.header,
                      showSchedule: false,
                      timeControlSegments: segments,
                    ),
                  ),
                ),
                light: light,
              ),
            );
            await tester.pumpAndSettle();
            expect(tester.takeException(), isNull);
            return tester.getSize(find.byKey(_shot)).height;
          }

          final before = await pump(const []);
          expect(find.byType(MatchSegmentStrip), findsNothing);
          await _capture(tester, 'header-$label-before-$themeName');

          final after = await pump(segments);
          expect(find.byType(MatchSegmentStrip), findsOneWidget);
          expect(find.text('2.5–4.5'), findsOneWidget);
          // Equal single-line cells on one baseline; the scorecard fits in
          // the pre-redesign caption-line height.
          final cells = [
            for (final segment in segments)
              find.byKey(ValueKey('match-segment-cell-${segment.timeControl}')),
          ];
          final widths = {for (final cell in cells) tester.getSize(cell).width};
          expect(widths.length, 1);
          final labelTops = {
            for (final segment in segments)
              tester.getTopLeft(find.text(segment.label)).dy,
          };
          expect(labelTops.length, 1);
          final scoreTops = {
            for (final segment in segments)
              tester
                  .getTopLeft(
                    find.text(matchSegmentScoreLabel(segment, decimal: true)),
                  )
                  .dy,
          };
          expect(scoreTops.length, 1);
          // Same vertical size as the pre-redesign single-line strip:
          // 74 px card (18 px added to the 56 px caption-only card),
          // 106 px including the test's 16 px padding.
          expect(
            tester.getSize(find.byType(AnimatedContainer).first).height,
            74.0,
          );
          expect(after - before, 18.0);
          expect(after, 106.0);
          await _capture(tester, 'header-$label-after-$themeName');
        });
      }
    }

    testWidgets('the live segment reads tonally brighter', (tester) async {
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
          aPoints: 0,
          bPoints: 1,
        ),
        MatchSegmentGame(id: 'c', timeControl: '60+1', played: true),
      ]);
      expect(segments.last.finishedGames, 0);
      for (final light in [false, true]) {
        final colors = (light ? ChessColors.light : ChessColors.dark);
        await tester.pumpWidget(
          _app(
            SizedBox(
              width: 640,
              height: 150,
              child: ColoredBox(
                color: colors.background,
                child: Center(
                  child: MatchSegmentStrip(
                    segments: segments,
                    decimalPoints: true,
                  ),
                ),
              ),
            ),
            light: light,
          ),
        );
        await tester.pumpAndSettle();
        expect(
          tester.widget<Text>(find.text('5+1')).style!.color,
          colors.secondary,
        );
        expect(
          tester.widget<Text>(find.text('1+1')).style!.color,
          colors.foreground,
        );
        final liveCell = tester.widget<Container>(
          find.byKey(const ValueKey('match-segment-cell-60+1')),
        );
        expect(liveCell.decoration, isA<BoxDecoration>());
        final finishedCell = tester.widget<Container>(
          find.byKey(const ValueKey('match-segment-cell-300+1')),
        );
        expect(finishedCell.decoration, isNull);
        expect(tester.takeException(), isNull);
        await _capture(tester, 'header-1280-live-${light ? 'light' : 'dark'}');
      }
    });

    testWidgets('narrow widths wrap into equal centered cells', (tester) async {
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
          aPoints: 1,
          bPoints: 0,
        ),
        MatchSegmentGame(
          id: 'c',
          timeControl: '60+1',
          played: true,
          aPoints: 0,
          bPoints: 1,
        ),
      ]);
      tester.view.physicalSize = const Size(200, 240);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        _app(
          SizedBox(
            width: 200,
            height: 220,
            child: ColoredBox(
              color: ChessColors.dark.background,
              child: Center(
                child: SizedBox(
                  width: 160,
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
      final widths = {for (final cell in cells) tester.getSize(cell).width};
      expect(widths.length, 1);
      final firstRowTop = tester.getTopLeft(cells[0]).dy;
      expect(tester.getTopLeft(cells[1]).dy, firstRowTop);
      expect(tester.getTopLeft(cells[2]).dy, greaterThan(firstRowTop));
      final stripCenter = tester.getCenter(find.byType(MatchSegmentStrip)).dx;
      expect(tester.getCenter(cells[2]).dx, closeTo(stripCenter, 1));
      await _capture(tester, 'header-160-wrap');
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
