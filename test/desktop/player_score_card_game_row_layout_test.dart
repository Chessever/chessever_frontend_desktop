import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/widgets/player_score_card_view.dart';
import 'package:chessever/services/official_round_results.dart';
import 'package:chessever/screens/tour_detail/official_round_results_provider.dart';
import 'package:chessever/providers/player_backfill_provider.dart';
import 'package:chessever/providers/favorite_players_provider.dart';
import 'package:chessever/repository/favorites/models/favorite_player.dart';
import 'package:chessever/screens/player_profile/player_profile_data_source.dart';
import 'package:chessever/screens/standings/player_standing_model.dart';
import 'package:chessever/screens/standings/providers/player_ratings_provider.dart';
import 'package:chessever/screens/standings/score_card_screen.dart';
import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever/screens/tour_detail/provider/tour_detail_mode_provider.dart';
import 'package:chessever/utils/responsive_helper.dart';

void main() {
  testWidgets(
    'scorecard aligns rating tiles and keeps game rows actionable',
    (tester) async {
      final originalOnError = FlutterError.onError;
      FlutterError.onError = (details) {
        if (details.exceptionAsString().contains('A RenderFlex overflowed')) {
          return;
        }
        originalOnError?.call(details);
      };
      addTearDown(() => FlutterError.onError = originalOnError);

      addTearDown(() => tester.view.resetPhysicalSize());
      tester.view.physicalSize = const Size(1600, 900);
      tester.view.devicePixelRatio = 1;

      const player = PlayerStandingModel(
        countryCode: 'GER',
        title: 'FM',
        name: 'Guttkin, Ilya',
        score: 2280,
        scoreChange: 0,
        matchScore: '1 / 1',
      );
      final game = _game(
        white: _player(
          name: 'Guttkin, Ilya',
          federation: 'GER',
          title: 'FM',
          rating: 2280,
          fideId: 1001,
        ),
        black: _player(
          name: 'Schueler, Tobias',
          federation: 'GER',
          rating: 2038,
          fideId: 2002,
        ),
        status: GameStatus.whiteWins,
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            officialRoundResultsProvider.overrideWith((ref, tourId) async => [
              OfficialRoundResults(roundId: 'round-2', roundName: 'Round 2',
                roundNumber: 2, tourId: 'event-1', results: [
                  const OfficialRoundResult(playerName: 'Guttkin, Ilya',
                    roundId: 'round-2', roundName: 'Round 2', roundNumber: 2,
                    tourId: 'event-1', points: 0, color: 'black',
                    opponentName: 'Official Opponent', opponentRating: 2100),
                ]),
            ]),
            backfilledStandingPlayerProvider.overrideWith(
              (ref, player) async => player,
            ),
            allRatingsProvider.overrideWith(
              (ref, request) async =>
                  const AllRatingsResult(
                    standard: 2280,
                    standardK: 20,
                    rapid: 2280,
                    rapidK: 20,
                  ),
            ),
            scoreCardGamesContextProvider.overrideWith((ref) => [game]),
            scoreCardHasEventContextProvider.overrideWith((ref) => true),
            scoreCardPlayerProfileDataSourceProvider.overrideWith(
              (ref) => PlayerProfileDataSource.twic,
            ),
            selectedBroadcastModelProvider.overrideWith((ref) => null),
            favoritePlayersProviderNew.overrideWith(
              _TestFavoritePlayersNotifier.new,
            ),
          ],
          child: MaterialApp(
            home: Builder(
              builder: (context) {
                ResponsiveHelper.init(context);
                return const Scaffold(
                  body: SizedBox(
                    width: 1600,
                    height: 900,
                    child: PlayerScoreCardView(player: player),
                  ),
                );
              },
            ),
          ),
        ),
      );

      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      Rect ratingTileRect(String label) {
        final tile = find.ancestor(
          of: find.text(label),
          matching: find.byWidgetPredicate(
            (widget) =>
                widget is Container && widget.constraints?.maxHeight == 92,
          ),
        );
        expect(tile, findsOneWidget);
        return tester.getRect(tile);
      }

      final classical = ratingTileRect('Classical');
      final rapid = ratingTileRect('Rapid');
      final blitz = ratingTileRect('Blitz');
      expect(rapid.width, closeTo(classical.width, 0.01));
      expect(rapid.width, closeTo(blitz.width, 0.01));
      expect(rapid.height, classical.height);
      expect(rapid.height, blitz.height);
      expect(
        rapid.left - classical.right,
        closeTo(blitz.left - rapid.right, 0.01),
      );
      expect(
        tester.widget<Text>(find.text('Rapid')).style?.color,
        isNot(tester.widget<Text>(find.text('Classical')).style?.color),
      );

      expect(find.text('Tournament games'), findsOneWidget);
      expect(find.textContaining('middle-click'), findsNothing);
      expect(find.text('Open player profile'), findsOneWidget);
      expect(find.text('Open profile'), findsNothing);
      expect(find.text('Showing games from this tournament.'), findsNothing);

      final nameFinder = find.text('Schueler, Tobias');
      final ratingFinder = find.text('2038');
      final changeFinder = find.text('+4').last;
      final roundFinder = find.text('1').first;
      final resultFinder = find.text('1').last;

      expect(nameFinder, findsOneWidget);
      expect(find.text('Official Opponent'), findsOneWidget);
      expect(find.text('Only the result is available.'), findsNothing);
      expect(ratingFinder, findsOneWidget);
      expect(changeFinder, findsOneWidget);

      final roundRight = tester.getTopRight(roundFinder).dx;
      final resultLeft = tester.getTopLeft(resultFinder).dx;
      final resultRight = tester.getTopRight(resultFinder).dx;
      final nameLeft = tester.getTopLeft(nameFinder).dx;
      final nameRight = tester.getTopRight(nameFinder).dx;
      final ratingLeft = tester.getTopLeft(ratingFinder).dx;
      final ratingRight = tester.getTopRight(ratingFinder).dx;
      final changeLeft = tester.getTopLeft(changeFinder).dx;

      expect(resultLeft - roundRight, lessThan(40));
      expect(resultRight, lessThan(nameLeft));
      expect(ratingLeft - nameRight, lessThan(18));
      expect(changeLeft - ratingRight, lessThan(16));

      final badgeFinder = find.ancestor(
        of: resultFinder,
        matching: find.byWidgetPredicate((widget) {
          final decoration = widget is Container ? widget.decoration : null;
          return decoration is BoxDecoration &&
              decoration.shape == BoxShape.circle &&
              decoration.color == Colors.white;
        }),
      );
      expect(badgeFinder, findsOneWidget);

      final resultText = tester.widget<Text>(resultFinder);
      expect(resultText.style?.color, Colors.black);

      final mouse = await tester.startGesture(
        tester.getCenter(resultFinder),
        kind: PointerDeviceKind.mouse,
        buttons: kSecondaryMouseButton,
      );
      await mouse.up();
      await tester.pumpAndSettle();
      expect(find.text('Open game'), findsOneWidget);
      expect(find.text('Open opponent score card'), findsOneWidget);
    },
  );
}

PlayerCard _player({
  required String name,
  required String federation,
  String title = '',
  required int rating,
  required int fideId,
}) {
  return PlayerCard(
    name: name,
    federation: federation,
    title: title,
    rating: rating,
    countryCode: federation,
    team: null,
    fideId: fideId,
  );
}

GamesTourModel _game({
  required PlayerCard white,
  required PlayerCard black,
  required GameStatus status,
}) {
  return GamesTourModel(
    gameId: 'game-1',
    whitePlayer: white,
    blackPlayer: black,
    whiteTimeDisplay: '',
    blackTimeDisplay: '',
    whiteClockCentiseconds: 0,
    blackClockCentiseconds: 0,
    gameStatus: status,
    roundId: 'round-1',
    roundSlug: 'round-1',
    tourId: 'event-1',
    tourSlug: 'Krefelder Pfingstopen 2026',
    timeControl: 'rapid',
    fideTimeControl: 'rapid',
  );
}

class _TestFavoritePlayersNotifier extends FavoritePlayersNotifierNew {
  @override
  Future<List<FavoritePlayer>> build() async => const [];
}
