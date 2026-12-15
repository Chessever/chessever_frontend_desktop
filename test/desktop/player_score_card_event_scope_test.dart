import 'dart:io';

import 'package:flutter/material.dart';
import 'package:forui/forui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:chessever/desktop/state/active_board_game.dart';
import 'package:chessever/desktop/state/active_player.dart';
import 'package:chessever/desktop/state/desktop_tabs.dart';
import 'package:chessever/desktop/shell/compact_web_layout.dart';
import 'package:chessever/desktop/shell/phone_web_home.dart';
import 'package:chessever/providers/favorite_players_provider.dart';
import 'package:chessever/repository/favorites/models/favorite_player.dart';
import 'package:chessever/desktop/widgets/player_score_card_view.dart';
import 'package:chessever/desktop/widgets/desktop_header_action_button.dart';
import 'package:chessever/providers/player_backfill_provider.dart';
import 'package:chessever/screens/standings/player_standing_model.dart';
import 'package:chessever/screens/standings/providers/player_ratings_provider.dart';
import 'package:chessever/screens/player_profile/player_profile_data_source.dart';
import 'package:chessever/screens/chessboard/provider/chess_board_screen_provider_new.dart';
import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever/repository/supabase/tour/tour.dart';
import 'package:chessever/repository/supabase/tour/tour_repository.dart';
import 'package:chessever/repository/supabase/game/game_repository.dart';
import 'package:chessever/repository/supabase/game/games.dart';
import 'package:chessever/utils/responsive_helper.dart';
import 'event_player_board_scope_test.dart' as fixture;
import 'support/current_broadcast_games.dart';
import 'support/phone_screenshots.dart';

class _Favorites extends FavoritePlayersNotifierNew {
  @override
  Future<List<FavoritePlayer>> build() async => const [];
}

class _Tours implements TourRepository {
  @override
  Future<List<Tour>> getTourByGroupId(String id) async => [
    Tour(
      id: 'event-a',
      name: 'Event A',
      slug: 'event-a',
      info: TourInfo.fromJson({}),
      createdAt: DateTime(2026),
      url: '',
      tier: 0,
      dates: [],
      players: [],
      groupBroadcastId: 'parent-a',
    ),
  ];
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Games implements GameRepository {
  @override
  Future<Games> getGameWithPGN(String id) async => throw StateError('offline');
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _History extends EventPlayerGamesNotifier {
  @override
  Future<List<GamesTourModel>> build(EventPlayerGamesKey key) async => [
    for (var round = 1; round <= 9; round++) _game(round),
  ];
}

GamesTourModel _game(int round) {
  final model = fixture.model(round);
  final (name, country, rating) = _opponents[round - 1];
  final player = model.whitePlayer.copyWith(clearCustomPoints: true);
  final opponent = model.blackPlayer.copyWith(
    title: 'GM',
    federation: country,
    name: name,
    rating: rating,
    fideId: 200 + round,
    clearCustomPoints: true,
  );
  return model.copyWith(
    tourSlug: 'Open Championship',
    whitePlayer: round.isOdd ? player : opponent,
    blackPlayer: round.isOdd ? opponent : player,
    gameStatus: round.isOdd ? GameStatus.whiteWins : GameStatus.draw,
  );
}

const _opponents = [
  ('Daniel Mitchell', 'USA', 2442),
  ('Arun Narayan', 'IND', 2520),
  ('Nicolas Fournier', 'FRA', 2494),
  ('Dmitri Alexandrov', 'GER', 2576),
  ('Aleksander Nowak', 'POL', 2456),
  ('Oscar Andersson', 'SWE', 2510),
  ('Leo Edwards', 'ENG', 2467),
  ('Thomas Park', 'CAN', 2492),
  ('Rafael Costa', 'BRA', 2580),
];

ProviderContainer _container() {
  final container = ProviderContainer(
    overrides: [
      currentBroadcastGames,
      favoritePlayersProviderNew.overrideWith(_Favorites.new),
      backfilledStandingPlayerProvider.overrideWith(
        (ref, player) async => player,
      ),
      allRatingsProvider.overrideWith(
        (ref, request) async =>
            const AllRatingsResult(standard: 2500, rapid: 2520, blitz: 2560),
      ),
      eventPlayerGamesProvider.overrideWith(_History.new),
      tourRepositoryProvider.overrideWithValue(_Tours()),
      gameRepositoryProvider.overrideWithValue(_Games()),
    ],
  );
  addTearDown(container.dispose);
  return container;
}

void main() {
  setUpAll(loadPhoneFonts);
  for (final size in [
    const Size(320, 480),
    const Size(390, 664),
    const Size(740, 280),
  ]) {
    testWidgets('phone scorecard scroll and tap at $size', (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final container = _container();
      var back = 0;
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: RepaintBoundary(
            key: phoneShotKey,
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: ThemeData.dark(),
              home: Builder(
                builder: (context) {
                  ResponsiveHelper.init(context);
                  return Scaffold(
                    body: CompactWebLayout(
                      enabled: true,
                      child: PhoneWebActions(
                        onSearch: () {},
                        onBack: () => back++,
                        onProfile: ({onTodayOptions}) {},
                        onBotvinnik: () {},
                        onPane: (_) {},
                        child: PlayerScoreCardView(
                          player: const PlayerStandingModel(
                            name: 'Alexander Christensen',
                            fideId: 101,
                            countryCode: 'NOR',
                            title: 'GM',
                            score: 2500,
                            scoreChange: 0,
                            matchScore: '7 / 9',
                          ),
                          tabContext: PlayerScoreCardTabContext(
                            hasEventContext: true,
                            profileDataSource: PlayerProfileDataSource.supabase,
                            gamesContext: [_game(1)],
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('Open Championship'), findsOneWidget);
      expect(find.text('7 / 9'), findsOneWidget);
      final shots = Platform.environment['PHONE_SHOTS_DIR'];
      if (shots != null) {
        await capturePhoneShot(
          tester,
          shots,
          'scorecard-${size.width.toInt()}',
        );
      }
      await tester.ensureVisible(find.text('Open player profile'));
      await tester.tap(find.text('Open player profile'));
      await tester.pumpAndSettle();
      expect(
        container.read(desktopTabsProvider).active?.kind,
        TabKind.playerProfile,
      );
      final previous = container.read(desktopTabsProvider).activeId;
      final list = find.byType(ListView);
      await tester.drag(list, const Offset(0, -200));
      await tester.pumpAndSettle();
      final opponent =
          find
              .byWidgetPredicate(
                (widget) =>
                    widget is Text &&
                    _opponents.any((o) => o.$1 == widget.data),
              )
              .hitTestable()
              .first;
      await tester.drag(opponent, const Offset(0, -120));
      await tester.pumpAndSettle();
      expect(container.read(desktopTabsProvider).activeId, previous);
      await tester.tap(opponent);
      await tester.pumpAndSettle();
      expect(
        container.read(desktopTabsProvider).active?.kind,
        TabKind.playerScoreCard,
      );
      await tester.tap(find.byIcon(FIcons.chevronRight).hitTestable().first);
      await tester.pumpAndSettle();
      expect(container.read(desktopTabsProvider).active?.kind, TabKind.board);
      await tester.tap(find.bySemanticsLabel('Back').first);
      await tester.pump(const Duration(milliseconds: 250));
      await tester.pumpAndSettle();
      expect(back, 1);
      await tester.pumpWidget(const SizedBox());
    });
  }
  testWidgets('expanded card row retains scope and heading is passive', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    const player = PlayerStandingModel(
      name: 'Player',
      fideId: 101,
      countryCode: '',
      title: '',
      score: 2500,
      scoreChange: 0,
      matchScore: '7 / 9',
    );
    final games = [
      for (var round = 1; round <= 9; round++) fixture.model(round),
    ];
    final container = _container();
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          home: Builder(
            builder: (context) {
              ResponsiveHelper.init(context);
              return Scaffold(
                body: PlayerScoreCardView(
                  player: player,
                  tabContext: PlayerScoreCardTabContext(
                    hasEventContext: true,
                    profileDataSource: PlayerProfileDataSource.supabase,
                    gamesContext: games,
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    // Exercise the production row callback, not a hand-built Board destination.
    final dynamic row =
        tester
            .widgetList(
              find.byWidgetPredicate(
                (widget) => widget.runtimeType.toString() == '_GameRow',
              ),
            )
            .first;
    final GamesTourModel clicked = row.game as GamesTourModel;
    row.onTap();
    await tester.pumpAndSettle();
    final firstId = container.read(desktopTabsProvider).activeId!;
    final first = container.read(boardTabGameArgsByTabIdProvider)[firstId]!;
    expect(first.gameId, clicked.gameId);
    expect(first.eventGamesKey, isNull);
    expect(first.eventPlayerScope?.playerName, 'Player');
    expect(first.eventPlayerScope?.fideId, 101);
    expect(first.eventGames, hasLength(9));
    expect(first.eventBroadcastId, 'parent-a');
    expect(first.viewSource, ChessboardView.tour);
    expect(first.label, startsWith('Player · '));
    expect(
      tester
          .widgetList<DesktopHeaderActionButton>(
            find.byType(DesktopHeaderActionButton),
          )
          .where((w) => w.label == 'Tournament games'),
      isEmpty,
    );
    await tester.tap(find.text('Tournament games'));
    await tester.pumpAndSettle();
    expect(container.read(desktopTabsProvider).activeId, firstId);
    expect(find.text('Open player profile'), findsWidgets);
    await tester.pumpWidget(const SizedBox());
  });
}
