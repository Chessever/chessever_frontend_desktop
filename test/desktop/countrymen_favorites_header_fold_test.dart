import 'support/current_broadcast_games.dart';

import 'package:chessever/desktop/panes/countrymen_pane.dart';
import 'package:chessever/desktop/panes/favorites_pane.dart';
import 'package:chessever/desktop/shell/compact_web_layout.dart';
import 'package:chessever/desktop/widgets/collapsing_header.dart';
import 'package:chessever/desktop/widgets/desktop_search_field.dart';
import 'package:chessever/providers/board_settings_provider_new.dart';
import 'package:chessever/providers/country_dropdown_provider.dart';
import 'package:chessever/providers/engine_settings_provider.dart';
import 'package:chessever/repository/supabase/game/game_stream_repository.dart';
import 'package:chessever/screens/countrymen/provider/countrymen_combined_games_provider.dart';
import 'package:chessever/screens/countrymen/provider/countrymen_mode_provider.dart';
import 'package:chessever/screens/favorites/favorite_players_provider.dart';
import 'package:chessever/screens/favorites/player_games/provider/favorites_combined_games_provider.dart';
import 'package:chessever/screens/favorites/provider/favorites_mode_provider.dart';
import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever/screens/tour_detail/games_tour/providers/games_list_view_mode_provider.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:country_picker/country_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forui/forui.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Countrymen and Favorites fold their header (hero / title row, tabs,
/// search) while the games list scrolls, keep a bar with the tabs, Live
/// first, Filters and search, and unfold at the top.
void main() {
  final games = [
    for (var i = 0; i < 48; i++)
      _game('g$i', GameStatus.draw, rating: 2800 - i),
  ];

  testWidgets('Countrymen header folds while the games list scrolls', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final notifier = _FakeCountrymen(
      CountrymenCombinedGamesState(
        countryCode: 'AZ',
        countryName: 'Azerbaijan',
        hasMore: false,
        games: games,
      ),
    );
    await tester.pumpWidget(
      _app(
        const CountrymenPane(),
        overrides: [
          ..._liveCardOverrides(),
          effectiveCountryProvider.overrideWithValue(
            AsyncValue.data(CountryService().findByCode('AZ')!),
          ),
          countrymenCombinedGamesProvider.overrideWith((ref) => notifier),
        ],
      ),
    );
    final container = ProviderScope.containerOf(
      tester.element(find.byType(CountrymenPane)),
    );
    container.read(selectedCountrymenModeProvider.notifier).state =
        CountrymenScreenMode.games;
    await tester.pump(const Duration(seconds: 1));

    await _expectFolds(
      tester,
      headerControl: find.byKey(const ValueKey('countrymen-live-first')),
    );

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 3));
  });

  testWidgets('Countrymen hero wraps its actions and stats on a phone', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(393, 852);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final notifier = _FakeCountrymen(
      CountrymenCombinedGamesState(
        countryCode: 'AZ',
        countryName: 'Azerbaijan',
        hasMore: false,
        games: games,
      ),
    );
    await tester.pumpWidget(
      _app(
        const CompactWebLayout(enabled: true, child: CountrymenPane()),
        overrides: [
          ..._liveCardOverrides(),
          effectiveCountryProvider.overrideWithValue(
            AsyncValue.data(CountryService().findByCode('AZ')!),
          ),
          countrymenCombinedGamesProvider.overrideWith((ref) => notifier),
        ],
      ),
    );
    await tester.pump(const Duration(seconds: 1));

    // The subtitle keeps its room and both stat pills sit inside the screen.
    final subtitle = find.textContaining('Live games from your countrymen');
    expect(subtitle, findsOneWidget);
    expect(tester.getSize(subtitle).width, greaterThan(150));
    for (final label in ['Live', 'Today', 'Change country']) {
      final rect = tester.getRect(find.text(label).first);
      expect(rect.right, lessThanOrEqualTo(393), reason: label);
    }
    // The test font draws every glyph a full em wide, which overflows the
    // toggle and tab rows below the hero; the hero is checked above.
    tester.takeException();

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 3));
  });

  testWidgets('Favorites header folds while the games list scrolls', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final notifier = _FakeFavorites(
      FavoritesCombinedGamesState(hasMore: false, games: games),
    );
    await tester.pumpWidget(
      _app(
        const FavoritesPane(),
        overrides: [
          ..._liveCardOverrides(),
          favoritePlayersNotifierProvider.overrideWith(
            _FakeFavoritePlayers.new,
          ),
          favoritesCombinedGamesProvider.overrideWith((ref) => notifier),
        ],
      ),
    );
    final container = ProviderScope.containerOf(
      tester.element(find.byType(FavoritesPane)),
    );
    container.read(selectedFavoritesModeProvider.notifier).state =
        FavoritesScreenMode.games;
    await tester.pump(const Duration(seconds: 1));

    await _expectFolds(
      tester,
      headerControl: find.byKey(const ValueKey('favorites-live-first')),
    );

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 3));
  });
}

Future<void> _expectFolds(
  WidgetTester tester, {
  required Finder headerControl,
}) async {
  const reveal = ValueKey('collapsed-header-reveal');
  const search = ValueKey('collapsed-header-search');
  expect(find.byType(CollapsingHeaderLayout), findsOneWidget);
  expect(find.byKey(reveal), findsNothing, reason: 'No bar at the top.');
  expect(headerControl.hitTestable(), findsOneWidget);
  final listTop = tester.getTopLeft(find.byType(CustomScrollView)).dy;

  await tester.drag(find.byType(CustomScrollView), const Offset(0, -400));
  await tester.pump();
  await tester.pump(const Duration(seconds: 1));

  expect(find.byKey(reveal).hitTestable(), findsOneWidget);
  expect(headerControl.hitTestable(), findsNothing);
  expect(
    tester.getTopLeft(find.byType(CustomScrollView)).dy,
    lessThan(listTop - 60),
    reason: 'The list takes the folded header\'s room.',
  );

  // The bar's search drops the header over the list, focused on the field.
  await tester.tap(find.byKey(search));
  await tester.pump();
  await tester.pump(const Duration(seconds: 1));
  // The field keeps its width on the slot's start edge.
  final field = find.byType(DesktopSearchField);
  expect(field.hitTestable(at: Alignment.centerLeft), findsOneWidget);
  expect(Focus.of(tester.element(find.byType(EditableText))).hasFocus, isTrue);
  // A click in the list folds the peek again.
  await tester.tapAt(tester.getCenter(find.byType(CustomScrollView)));
  await tester.pump();
  await tester.pump(const Duration(seconds: 2));
  expect(find.byKey(reveal).hitTestable(), findsOneWidget);

  // Back at the top, the header opens again and the bar leaves.
  await tester.drag(find.byType(CustomScrollView), const Offset(0, 3000));
  await tester.pump();
  await tester.pump(const Duration(seconds: 2));
  expect(headerControl.hitTestable(), findsOneWidget);
  expect(find.byKey(reveal), findsNothing);
  expect(tester.getTopLeft(find.byType(CustomScrollView)).dy, listTop);
}

Widget _app(Widget child, {List<Override> overrides = const []}) {
  return ProviderScope(
    overrides: [
      gamesListViewModeProvider.overrideWithValue(
        GamesListViewMode.chessBoardGrid,
      ),
      ...overrides,
    ],
    child: MaterialApp(
      theme: AppTheme.darkTheme,
      home: FTheme(
        data: FThemes.zinc.dark,
        child: FToaster(child: Scaffold(body: child)),
      ),
    ),
  );
}

GamesTourModel _game(String id, GameStatus status, {int rating = 2700}) {
  PlayerCard player(String name) => PlayerCard(
    name: name,
    federation: 'AZE',
    title: 'GM',
    rating: rating,
    countryCode: 'AZ',
    team: null,
  );
  return GamesTourModel(
    gameId: id,
    whitePlayer: player('White $id'),
    blackPlayer: player('Black $id'),
    whiteTimeDisplay: '--:--',
    blackTimeDisplay: '--:--',
    whiteClockCentiseconds: 0,
    blackClockCentiseconds: 0,
    gameStatus: status,
    roundId: 'round-$id',
    tourId: 'tour-$id',
    gameDay: DateTime.now(),
  );
}

/// Lets a pane mount real game cards offline: no Realtime, no engine.
List<Override> _liveCardOverrides() => [
  currentBroadcastGames,
  gameStreamRepositoryProvider.overrideWithValue(_SilentGameStreamRepository()),
  boardSettingsProviderNew.overrideWith(_QuietBoardSettings.new),
  engineSettingsProviderNew.overrideWith(_QuietEngineSettings.new),
];

class _SilentGameStreamRepository extends GameStreamRepository {
  @override
  Stream<Map<String, dynamic>?> subscribeToGameUpdates(String gameId) =>
      const Stream.empty();

  @override
  Stream<LiveGameUpdate?> subscribeToLiveGameUpdate(String gameId) =>
      const Stream.empty();

  @override
  Stream<Map<String, LiveGameUpdate>> subscribeToLiveGameUpdatesBatch(
    List<String> gameIds,
  ) => const Stream.empty();

  @override
  Stream<Map<String, LiveGameUpdate>> subscribeToLiveGameUpdatesForRound(
    String roundId,
  ) => const Stream.empty();

  @override
  Stream<Map<String, LiveGameUpdate>> subscribeToLiveGameUpdatesForTour(
    String tourId,
  ) => const Stream.empty();
}

class _QuietBoardSettings extends BoardSettingsNotifierNew {
  @override
  Future<BoardSettingsNew> build() async {
    const settings = BoardSettingsNew(showEvaluationBar: false);
    state = const AsyncValue.data(settings);
    return settings;
  }
}

class _QuietEngineSettings extends EngineSettingsNotifierNew {
  @override
  Future<EngineSettings> build() async {
    const settings = EngineSettings(showEngineGauge: false);
    state = const AsyncValue.data(settings);
    return settings;
  }
}

class _FakeCountrymen extends StateNotifier<CountrymenCombinedGamesState>
    implements CountrymenCombinedGamesNotifier {
  _FakeCountrymen(super.state);

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _FakeFavorites extends StateNotifier<FavoritesCombinedGamesState>
    implements FavoritesCombinedGamesNotifier {
  _FakeFavorites(super.state);

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _FakeFavoritePlayers extends FavoritePlayersNotifier {
  @override
  Future<FavoritePlayersState> build() async =>
      const FavoritePlayersState(players: [], isLoading: false);
}
