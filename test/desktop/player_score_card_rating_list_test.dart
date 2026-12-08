import 'package:chessever/desktop/services/player_score_card_results.dart';
import 'package:chessever/desktop/widgets/desktop_header_action_button.dart';
import 'package:chessever/desktop/widgets/player_score_card_view.dart';
import 'package:chessever/providers/favorite_players_provider.dart';
import 'package:chessever/providers/player_backfill_provider.dart';
import 'package:chessever/repository/favorites/models/favorite_player.dart';
import 'package:chessever/repository/supabase/game/games.dart';
import 'package:chessever/screens/player_profile/player_profile_data_source.dart';
import 'package:chessever/screens/standings/player_standing_model.dart';
import 'package:chessever/screens/standings/providers/player_ratings_provider.dart';
import 'package:chessever/screens/standings/score_card_screen.dart';
import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever/screens/tour_detail/official_round_results_provider.dart';
import 'package:chessever/screens/tour_detail/provider/tour_detail_mode_provider.dart';
import 'package:chessever/services/official_round_results.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:chessever/utils/responsive_helper.dart';
import 'package:chessever/utils/svg_asset.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forui/forui.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

// IM Atilla Kuru in the Croatian Team Championship 2026 (tour EkpniHMl,
// section "1. A HSL"): the card read +11 where FIDE, Lichess and
// chess-results have -3. The event is labelled rapid, the section is
// classical, and round 2 is a forfeit recorded after 1. d4.
//
// The rows are the ones the score card loads (`getEventGamesByPlayer`): the
// PostgREST shape with the `tours` embed, and each game's PGN.

const _kuru = 51607948;

// What `chess_players` holds for him: a rating and a K for each list.
const _kuruRatings = AllRatingsResult(
  standard: 2523,
  rapid: 2201,
  blitz: 2351,
  standardK: 10,
  rapidK: 40,
  blitzK: 20,
);

const _section =
    '35. ekipno prvenstvo Hrvatske 2026 (Croatian Team Championship) - 1. A HŠL';

const _croatia = <String, dynamic>{
  'name': _section,
  'avg_elo': 2577,
  'tc': '90/40 + 30 min + 30 sec/move',
  'fide_tc': 'standard',
  'fide_tc_legacy': 'standard',
  'section_name': _section,
  'group_broadcasts': {
    'name': '35. ekipno prvenstvo Hrvatske 2026 (Croatian Team Championship)',
    'time_control': 'rapid',
  },
};

Map<String, dynamic> _row(
  int round,
  String id,
  String opponent,
  int opponentRating,
  String status, {
  required bool white,
  required String fen,
  required String lastMove,
  String? pgn,
  Map<String, dynamic>? tours = _croatia,
}) {
  final kuru = {
    'name': 'Kuru, Atilla',
    'title': 'IM',
    'rating': 2523,
    'fideId': _kuru,
    'fed': 'TUR',
  };
  final other = {'name': opponent, 'rating': opponentRating, 'fed': 'CRO'};
  return {
    'id': id,
    'round_id': 'round$round',
    'round_slug': 'round-$round',
    'tour_id': 'EkpniHMl',
    'tour_slug': 'croatian-team-championship-1-a-hsl',
    'status': status,
    'fen': fen,
    'last_move': lastMove,
    'board_nr': 7,
    'players': white ? [kuru, other] : [other, kuru],
    'pgn': pgn ?? '[Result "$status"]\n\n1. e4 c5 2. Nf3 d6 3. d4 cxd4 $status',
    'tours': tours,
  };
}

// The forfeit as production has it (games NeXnQ8DP), headers shortened.
const _forfeitPgn =
    '[Event "Round 2: Kuru, Atilla - Motylev, Alexander"]\n'
    '[Result "1-0"]\n'
    '[WhiteElo "2523"]\n'
    '[BlackElo "2550"]\n'
    '[Termination "Unplayed"]\n'
    '\n'
    '1. d4 \$247 { [%eval 0.43] [%clk 1:30:58] } 1-0';

List<Map<String, dynamic>> _kuruRows({
  String? forfeitPgn = _forfeitPgn,
  Map<String, dynamic>? tours = _croatia,
}) {
  Map<String, dynamic> row(
    int round,
    String id,
    String opponent,
    int rating,
    String status, {
    required bool white,
    required String fen,
    required String lastMove,
    String? pgn,
  }) => _row(
    round,
    id,
    opponent,
    rating,
    status,
    white: white,
    fen: fen,
    lastMove: lastMove,
    pgn: pgn,
    tours: tours,
  );
  return [
    row(
      1,
      '0JKqLJOz',
      'Predke, Alexandr',
      2615,
      '1-0',
      white: false,
      fen: '3Q4/8/5r2/4p1k1/1P3p2/2PQ4/5PKP/2q5 b - - 5 62',
      lastMove: 'h3d3',
    ),
    row(
      2,
      'NeXnQ8DP',
      'Motylev, Alexander',
      2550,
      '1-0',
      white: true,
      fen: 'rnbqkbnr/pppppppp/8/8/3P4/8/PPP1PPPP/RNBQKBNR b KQkq - 0 1',
      lastMove: 'd2d4',
      pgn: forfeitPgn ?? '',
    ),
    row(
      3,
      'TiZug6CY',
      'Saric, Ivan',
      2630,
      '1-0',
      white: false,
      fen: '8/3r4/P6P/1B1k4/5p2/1K6/5pR1/8 w - - 3 60',
      lastMove: 'e5d5',
    ),
    row(
      4,
      '9tKaKgSH',
      'Subelj, Jan',
      2526,
      '1/2-1/2',
      white: false,
      fen: '2kr2r1/pbp2p2/1p1pn3/3p3p/2PP4/PP1BBP2/6PP/2KR3R w - - 2 19',
      lastMove: 'h8g8',
    ),
    row(
      5,
      'lwimkWGq',
      'Fedorchuk, Sergey A.',
      2585,
      '1/2-1/2',
      white: true,
      fen: '8/4k3/8/5nK1/8/8/8/8 w - - 0 92',
      lastMove: 'h6f5',
    ),
    row(
      6,
      'wK5pPyOw',
      'Kosakowski, Jakub',
      2523,
      '1/2-1/2',
      white: false,
      fen: '4r3/pp4k1/4q2r/2Q2p2/P1BP4/1P3PP1/6K1/3R4 b - - 10 36',
      lastMove: 'b5c4',
    ),
    row(
      7,
      '3Kl51EqM',
      'Sargsyan, Shant',
      2648,
      '1/2-1/2',
      white: true,
      fen: 'r1b2rk1/1p2ppbp/np3np1/3P4/3P4/2N2N2/PP2BPPP/R1B1K2R w KQ - 2 11',
      lastMove: 'b8a6',
    ),
    row(
      8,
      '79jvAd0h',
      'Gumularz, Szymon',
      2608,
      '1-0',
      white: false,
      fen: 'r4rk1/2q2pbp/ppn3p1/3npb2/1PP1N3/1Q1P1NPP/1B3PB1/R3R1K1 b - - 0 18',
      lastMove: 'c3c4',
    ),
    row(
      9,
      '9B4dQJvp',
      'Horvath, Dominik',
      2566,
      '1-0',
      white: true,
      fen: '2rk4/pp2P3/5qp1/8/4P1Q1/6BP/P4PPK/3r4 b - - 0 33',
      lastMove: 'd6e7',
    ),
  ];
}

List<GamesTourModel> _games(List<Map<String, dynamic>> rows) =>
    convertEventPlayerGameRows(rows.map(Games.fromJson));

/// The card's numbers, through the same calls as `PlayerScoreCardView.build`.
({
  List<PlayerScoreCardResult> results,
  List<String> pools,
  ScorecardMetricResult metrics,
})
_card(
  List<GamesTourModel> games, {
  AllRatingsResult? ratings = _kuruRatings,
  int playerRating = 2523,
}) {
  final results = buildPlayerScoreCardResults(
    playerName: 'Kuru, Atilla',
    playerFideId: _kuru,
    games: games,
  );
  final pools = scoreCardRatingPools(results);
  final metrics = calculateScorecardMetrics(
    playerRating: playerRating.toDouble(),
    kFactor: null,
    games: scoreCardMetricGames(
      results,
      pools: pools,
      playerRating: playerRating.toDouble(),
      kFactorFor:
          (pool, rating) => scoreCardKFactor(
            pool: pool,
            publishedK: ratings?.getK(pool),
            rating: rating,
            title: 'IM',
          ),
    ),
  );
  return (results: results, pools: pools, metrics: metrics);
}

void main() {
  group('a classical section under an event labelled rapid', () {
    final card = _card(_games(_kuruRows()));

    test('the rows carry what the section says about itself', () {
      final game = card.results.first.game!;
      expect(game.timeControl, 'rapid');
      expect(game.timeControlText, '90/40 + 30 min + 30 sec/move');
      expect(game.fideTimeControl, 'standard');
      expect(game.sectionName, _section);
    });

    test('every game is on the classical list', () {
      expect(card.pools, List.filled(9, 'standard'));
      expect(card.metrics.byPool.keys, ['standard']);
    });

    test('K 10, not the K 40 of his rapid rating, and no rated forfeit', () {
      const expected = [-3.71, null, -3.51, 0.04, 0.88, 0.0, 1.73, -3.80, 5.62];
      final raw = card.metrics.rawGameRatingChanges;
      expect(raw, hasLength(9));
      for (var i = 0; i < expected.length; i++) {
        final reason = 'round ${i + 1}';
        if (expected[i] == null) {
          expect(raw[i], isNull, reason: reason);
        } else {
          expect(raw[i], closeTo(expected[i]!, 0.005), reason: reason);
        }
      }
      // What each row shows: whole points.
      expect(card.metrics.gameRatingChanges, [-4, null, -4, 0, 1, 0, 2, -4, 6]);
    });

    test('the event total is -3, as Lichess and chess-results have it', () {
      expect(card.metrics.ratingChange, -3);
      expect(card.metrics.byPool['standard']!.ratingChange, -3);
    });

    test('the forfeit still scores: 4 points from 9', () {
      final forfeit = card.results[1];
      expect(forfeit.nonPlayed, isTrue);
      expect(forfeit.points, 1);
      final scored = card.results.where((row) => row.points != null);
      expect(scored, hasLength(9));
      expect(scored.fold<double>(0, (sum, row) => sum + row.points!), 4);
      // Eight games on the list, three points in them.
      final list = card.metrics.byPool['standard']!;
      expect(list.games, 8);
      expect(list.score, 3);
    });

    test('the performance is over the eight games that were played', () {
      // The card's estimate is the linear one it shares with chessever.com
      // (2587.6 average, 3/8): 2488. With the forfeit counted it read 2539.
      // FIDE's own table gives 2501 and 2540 for the same games.
      expect(card.metrics.performanceRating, 2488);
    });

    test('what the card read before: one K for all nine, from the label', () {
      // `filtered.first.timeControl` was "rapid", so rapid_k 40 rated every
      // row, the forfeit among them.
      final before = calculateScorecardMetrics(
        playerRating: 2523,
        kFactor: _kuruRatings.getK('rapid')!.toDouble(),
        games: [
          for (final row in card.results)
            ScorecardMetricGame(
              points: row.points,
              opponentRating: row.opponent.rating.toDouble(),
            ),
        ],
      );
      expect(before.ratingChange, 11);
      expect(before.performanceRating, 2539);
    });

    test('without the published K the estimate is still a classical one', () {
      // 2523 is over 2400: K 10. The label's "rapid" would have said 20.
      expect(
        _card(_games(_kuruRows()), ratings: null).metrics.ratingChange,
        -3,
      );
    });
  });

  group('rows that say less', () {
    test('cached by an older build: the clock alone is enough', () {
      // No section label, no section name, only the flat keys the disk
      // cache of an older build wrote.
      final rows = [
        for (final row in _kuruRows())
          {
            ...row,
            'tours': null,
            'time_control': 'rapid',
            'time_control_text': '90/40 + 30 min + 30 sec/move',
          },
      ];
      final card = _card(_games(rows));
      expect(card.results.first.game!.fideTimeControl, isNull);
      expect(card.pools.toSet(), {'standard'});
      expect(card.metrics.ratingChange, -3);
    });

    test('with nothing from the section, the event label stands', () {
      final rows = [
        for (final row in _kuruRows())
          {...row, 'tours': null, 'time_control': 'rapid'},
      ];
      final card = _card(_games(rows));
      expect(card.pools.toSet(), {'rapid'});
      // Rapid K 40, and still no rated forfeit.
      expect(card.metrics.ratingChange, -11);
    });

    test('a list row with no PGN is taken as played until it is read', () {
      // The card's own rows always carry PGN. A row handed over from a
      // tournament list does not, and the position of such a row can be the
      // one it was loaded with, so it is not called a forfeit on that alone.
      final card = _card(_games(_kuruRows(forfeitPgn: null)));
      expect(card.results[1].nonPlayed, isFalse);
      expect(card.metrics.gameRatingChanges[1], 5);
      expect(card.metrics.ratingChange, 3);
    });
  });

  group('a card whose games are on two lists', () {
    final card = _card(knockout());

    test('each game keeps its own list and its own K', () {
      expect(card.pools, ['standard', 'standard', 'rapid']);
      final raw = card.metrics.rawGameRatingChanges;
      // K 10: a loss to 2615 and a win against 2550.
      expect(raw[0], closeTo(-3.71, 0.005));
      expect(raw[1], closeTo(5.39, 0.005));
      // K 40 for the playoff loss to 2630: four times the classical change.
      expect(raw[2], closeTo(-14.03, 0.005));
    });

    test('there is no single change or performance, one for each list', () {
      expect(card.metrics.ratingChange, isNull);
      expect(card.metrics.performanceRating, isNull);
      expect(card.metrics.byPool.keys, ['standard', 'rapid']);
      expect(card.metrics.byPool['standard']!.ratingChange, 2);
      expect(card.metrics.byPool['standard']!.games, 2);
      expect(card.metrics.byPool['rapid']!.ratingChange, -14);
      expect(card.metrics.byPool['rapid']!.games, 1);
    });
  });

  test('an official result with no game follows its section', () {
    final results = [
      ...buildPlayerScoreCardResults(
        playerName: 'Kuru, Atilla',
        playerFideId: _kuru,
        games: _games(_kuruRows().take(1).toList()),
      ),
      const PlayerScoreCardResult(
        official: OfficialRoundResult(
          playerName: 'Kuru, Atilla',
          roundId: 'round10',
          roundName: 'Round 10',
          roundNumber: 10,
          tourId: 'EkpniHMl',
          points: 1,
          opponentName: 'Unrelayed Opponent',
          opponentRating: 2500,
        ),
        playerIsWhite: true,
      ),
    ];
    expect(scoreCardRatingPools(results, fallbackPool: 'blitz'), [
      'standard',
      'standard',
    ]);
    expect(scoreCardRatingPools([results.last], fallbackPool: 'blitz'), [
      'blitz',
    ]);
  });

  test('the K of a list: published first, then the estimate', () {
    double k(String pool, {int? published, double? rating, String? title}) =>
        scoreCardKFactor(
          pool: pool,
          publishedK: published,
          rating: rating,
          title: title,
        );
    expect(k('standard', published: 10, rating: 2523), 10);
    expect(k('rapid', published: 40, rating: 2523), 40);
    expect(k('rapid', rating: 2523), 20);
    expect(k('blitz', rating: 2700, title: 'GM'), 20);
    expect(k('standard', rating: 2523), 10);
    expect(k('standard', rating: 2300, title: 'IM'), 10);
    expect(k('standard', rating: 2300), 20);
    expect(k('standard'), 20);
  });

  testWidgets('the card shows -3, the forfeit and the list in use', (
    tester,
  ) async {
    await _pumpCard(tester, _games(_kuruRows()));

    // The event's change, and the score with the forfeit point in it.
    expect(find.text('-3'), findsOneWidget);
    expect(find.text('+11'), findsNothing);
    expect(find.text('4 / 9'), findsOneWidget);
    expect(find.text('2488'), findsOneWidget);

    // Round 2 says why it has no change; its badge keeps the plain result.
    expect(find.text('NP'), findsOneWidget);
    expect(find.text('1 NP'), findsNothing);
    expect(find.text('+22'), findsNothing);
    expect(find.text('-4'), findsNWidgets(3));
    expect(find.text('+6'), findsOneWidget);

    // Classical is the list in use; the event's label said rapid.
    expect(_tileLabelColor(tester, 'Classical'), kPrimaryColor);
    expect(_tileLabelColor(tester, 'Rapid'), kLightGreyColor);
    expect(_tileLabelColor(tester, 'Blitz'), kLightGreyColor);

    // The marked tile and the NP word sit under a tooltip, and keep the
    // card's own font and line height all the same.
    TextStyle? type(Finder text) =>
        tester.renderObject<RenderParagraph>(text).text.style;
    final marked = type(find.text('Classical'));
    final plain = type(find.text('Rapid'));
    expect(marked?.fontFamily, plain?.fontFamily);
    expect(marked?.height, plain?.height);
    expect(marked?.fontSize, plain?.fontSize);
    final change = type(find.text('+6'));
    expect(type(find.text('NP'))?.fontFamily, change?.fontFamily);
    expect(type(find.text('NP'))?.height, change?.height);
  });

  testWidgets('scorecard actions sit next to their related content', (
    tester,
  ) async {
    await _pumpCard(tester, _games(_kuruRows()));

    final profile = find.text('Open player profile');
    expect(profile, findsOneWidget);
    final profileRect = tester.getRect(profile);
    final score = tester.getRect(find.text('4 / 9'));
    final gamesHeading = tester.getRect(find.text('Tournament games'));
    expect(profileRect.top, greaterThan(score.bottom));
    expect(profileRect.right, lessThan(gamesHeading.left));
    expect(profile.hitTestable(), findsOneWidget);
    final profileButton = tester.getRect(
      find.byType(DesktopHeaderActionButton),
    );
    expect(profileButton.left, 20);
    expect(profileButton.width, 320);
  });

  testWidgets('scorecard uses the phone heart in both favorite states', (
    tester,
  ) async {
    await _pumpCard(tester, _games(_kuruRows()));
    final outline = _heartAsset(SvgAsset.favouriteIcon2);
    final filled = _heartAsset(SvgAsset.favouriteRedIcon);
    expect(outline, findsOneWidget);
    final favoriteControl = find.ancestor(
      of: outline,
      matching: find.byType(FButton),
    );
    expect(favoriteControl.hitTestable(), findsOneWidget);
    final name = tester.getRect(find.text('Kuru, Atilla'));
    final favorite = tester.getRect(favoriteControl);
    expect(favorite.left - name.right, inInclusiveRange(0, 32));
    expect(favorite.center.dy, closeTo(name.center.dy, 2));
    expect(filled, findsNothing);
    expect(find.text('Favorite'), findsNothing);

    final container = ProviderScope.containerOf(
      tester.element(find.byType(PlayerScoreCardView)),
    );
    final favorites = container.read(favoritePlayersProviderNew.notifier);
    (favorites as _TestFavorites).markFavorited();
    await tester.pump();
    expect(outline, findsNothing);
    expect(filled, findsOneWidget);
    expect(find.text('Favorited'), findsNothing);
  });

  testWidgets('two lists on one card: an estimate for each, no total', (
    tester,
  ) async {
    await _pumpCard(tester, knockout());

    // Both lists are in use, and each has its own row of estimates.
    expect(_tileLabelColor(tester, 'Classical'), kPrimaryColor);
    expect(_tileLabelColor(tester, 'Rapid'), kPrimaryColor);
    expect(_tileLabelColor(tester, 'Blitz'), kLightGreyColor);
    expect(find.text('Classical'), findsNWidgets(2));
    expect(find.text('Rapid'), findsNWidgets(2));
    expect(find.text('+2'), findsOneWidget);
    expect(find.text('-14'), findsNWidgets(2));
    expect(find.text('1 / 3'), findsOneWidget);

    // The two estimate columns line up under their headings.
    final perfHeading = tester.getTopRight(find.text('EST. PERF.')).dx;
    final changeHeading = tester.getTopRight(find.text('EST. ELO Δ')).dx;
    expect(tester.getTopRight(find.text('+2')).dx, changeHeading);
    expect(tester.getTopRight(find.text('-14').first).dx, changeHeading);
    expect(perfHeading, lessThan(changeHeading));
  });
}

// A knockout section: two classical games and a rapid playoff, told apart
// by the playoff's own TimeControl tag.
List<GamesTourModel> knockout() {
  final rows = _kuruRows().take(3).toList();
  rows[1] = {
    ...rows[1],
    'pgn': '[Result "1-0"]\n\n1. d4 d5 2. c4 e6 1-0',
    'fen': 'rnbqkbnr/ppp2ppp/4p3/3p4/2PP4/8/PP2PPPP/RNBQKBNR w KQkq - 0 3',
  };
  rows[2] = {
    ...rows[2],
    'pgn': '[TimeControl "900+10"]\n[Result "1-0"]\n\n1. e4 c5 2. Nf3 1-0',
  };
  return _games(rows);
}

/// The label of a rating tile, apart from the same word in the estimates.
Color? _tileLabelColor(WidgetTester tester, String label) =>
    tester.widget<Text>(find.text(label).first).style?.color;

Future<void> _pumpCard(WidgetTester tester, List<GamesTourModel> games) async {
  // The rating tiles' icons are not in the test bundle, and the image error
  // box that stands in for one is taller than the icon.
  final originalOnError = FlutterError.onError;
  FlutterError.onError = (details) {
    if (details.exceptionAsString().contains('A RenderFlex overflowed')) {
      return;
    }
    originalOnError?.call(details);
  };
  addTearDown(() => FlutterError.onError = originalOnError);
  addTearDown(() => tester.view.resetPhysicalSize());
  addTearDown(() => tester.view.resetDevicePixelRatio());
  tester.view.physicalSize = const Size(1600, 1100);
  tester.view.devicePixelRatio = 1;

  const player = PlayerStandingModel(
    countryCode: 'TUR',
    title: 'IM',
    name: 'Kuru, Atilla',
    score: 2523,
    scoreChange: -3,
    matchScore: null,
  );

  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        officialRoundResultsProvider.overrideWith(
          (ref, tourId) async => const <OfficialRoundResults>[],
        ),
        backfilledStandingPlayerProvider.overrideWith(
          (ref, player) async => player,
        ),
        allRatingsProvider.overrideWith((ref, request) async => _kuruRatings),
        scoreCardGamesContextProvider.overrideWith((ref) => games),
        scoreCardHasEventContextProvider.overrideWith((ref) => true),
        scoreCardPlayerProfileDataSourceProvider.overrideWith(
          (ref) => PlayerProfileDataSource.twic,
        ),
        selectedBroadcastModelProvider.overrideWith((ref) => null),
        favoritePlayersProviderNew.overrideWith(_TestFavorites.new),
      ],
      child: WidgetsApp(
        color: kBackgroundColor,
        pageRouteBuilder:
            <T>(settings, builder) => PageRouteBuilder<T>(
              settings: settings,
              pageBuilder: (context, _, _) => builder(context),
            ),
        home: Builder(
          builder: (context) {
            ResponsiveHelper.init(context);
            return const SizedBox(
              width: 1600,
              height: 1100,
              child: PlayerScoreCardView(player: player),
            );
          },
        ),
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 50));
}

Finder _heartAsset(String asset) => find.byWidgetPredicate(
  (widget) =>
      widget is SvgPicture &&
      widget.bytesLoader is SvgAssetLoader &&
      (widget.bytesLoader as SvgAssetLoader).assetName == asset,
);

class _TestFavorites extends FavoritePlayersNotifierNew {
  @override
  Future<List<FavoritePlayer>> build() async => const [];

  void markFavorited() {
    state = AsyncData([
      FavoritePlayer(
        id: 'favorite',
        userId: 'test-user',
        playerName: 'Kuru, Atilla',
        metadata: const {},
        createdAt: DateTime.utc(2026),
        updatedAt: DateTime.utc(2026),
      ),
    ]);
  }
}
