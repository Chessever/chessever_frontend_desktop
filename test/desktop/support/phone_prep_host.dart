import 'package:chessever/desktop/models/player_workspace_models.dart';
import 'package:chessever/desktop/rankings/rankings_reader.dart';
import 'package:chessever/desktop/services/fide_rating_history_service.dart';
import 'package:chessever/providers/player_backfill_provider.dart';
import 'package:chessever/providers/favorite_players_provider.dart';
import 'package:chessever/repository/favorites/models/favorite_player.dart';
import 'package:chessever/screens/player_profile/provider/player_profile_provider.dart';
import 'package:chessever/desktop/panes/player_workspace_pane.dart';
import 'package:chessever/desktop/services/local_chess_database_repository.dart';
import 'package:chessever/desktop/services/player_workspace_repository.dart';
import 'package:chessever/desktop/services/player_opening_tree_builder.dart';
import 'package:chessever/desktop/shell/compact_web_layout.dart';
import 'package:chessever/desktop/shell/phone_web_home.dart';
import 'package:chessever/desktop/state/desktop_tabs.dart';
import 'package:chessever/desktop/state/local_chess_library.dart';
import 'package:chessever/desktop/state/player_stats_provider.dart';
import 'package:chessever/desktop/state/player_workspace.dart';
import 'package:chessever/repository/gamebase/gamebase_repository.dart';
import 'package:chessever/utils/responsive_helper.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forui/forui.dart' show FTheme, FThemes, FToaster;
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'desktop_premium_test_overrides.dart';
import 'phone_prep_sample.dart';
import 'sample_profile_games.dart';
import 'phone_screenshots.dart';

class _PrepFavorites extends FavoritePlayersNotifierNew {
  @override
  Future<List<FavoritePlayer>> build() async => const [];
}

class _PrepRepository extends PlayerWorkspaceRepository {
  _PrepRepository(PlayerWorkspacePlayer player)
    : snapshot = PlayerWorkspaceSnapshot(
        players: [player],
        selectedPlayerId: player.id,
      );
  PlayerWorkspaceSnapshot snapshot;
  @override
  Future<PlayerWorkspaceSnapshot> loadSnapshot() async => snapshot;
  @override
  Future<void> saveSnapshot(PlayerWorkspaceSnapshot next) async {
    snapshot = next;
  }
}

class _PrepCache extends LocalChessDatabaseRepository {
  _PrepCache()
    : super(database: () async => throw StateError('No test database'));
  @override
  PlayerOpeningTreeIndex? loadCompactOpeningTreeIndexForDatabase({
    required String databasePath,
  }) => null;
  @override
  Future<PlayerOpeningTreeIndex?> loadOpeningTreeIndexForDatabase({
    required String databasePath,
  }) async => null;
}

Future<ProviderContainer> pumpPrepProfile(
  WidgetTester t, {
  String? gamesPath,
  Size size = const Size(390, 760),
  List<Override> overrides = const [],
  bool empty = false,
  bool accountOnly = false,
  VoidCallback? onPublicLookup,
  bool localFiles = false,
  PlayerWorkspaceRepository? homeRepo,
  VoidCallback? onBack,
  LinkedPrepSection? link,
}) async {
  t.view.devicePixelRatio = 1;
  t.view.physicalSize = size;
  addTearDown(t.view.reset);
  const id = 'sample-prep';
  final player = PlayerWorkspacePlayer(
    id: id,
    displayName: accountOnly ? 'Club opponent' : 'Magnus Carlsen',
    title: accountOnly ? null : 'GM',
    country: accountOnly ? null : 'NOR',
    fideId: accountOnly ? null : '1503014',
    createdAtMs: 1,
    accounts:
        empty
            ? const {}
            : {
              if (!accountOnly)
                PlayerWorkspaceSource.chessever: PlayerWorkspaceAccount(
                  source: PlayerWorkspaceSource.chessever,
                  username: 'Magnus Carlsen',
                  externalId: '1503014',
                  displayName: 'Magnus Carlsen',
                  ratings: const {'classical': 2778},
                  pgnPath:
                      gamesPath ??
                      (localFiles
                          ? 'test/fixtures/navara_stellwagen_corus_2006.pgn'
                          : 'sample/prep.pgn'),
                  gameCount: 130,
                ),
              PlayerWorkspaceSource.lichess: PlayerWorkspaceAccount(
                source: PlayerWorkspaceSource.lichess,
                username: 'DrNykterstein',
                pgnPath:
                    localFiles
                        ? 'test/fixtures/notation_chessbase_order.pgn'
                        : 'sample/lichess.pgn',
                gameCount: 96,
              ),
              PlayerWorkspaceSource.chesscom: PlayerWorkspaceAccount(
                source: PlayerWorkspaceSource.chesscom,
                username: 'MagnusCarlsen',
                pgnPath:
                    localFiles
                        ? 'test/fixtures/prewarmed_report_nakamura_bok_2026.pgn'
                        : 'sample/chess.pgn',
                gameCount: 48,
              ),
            },
  );
  final store = homeRepo ?? _PrepRepository(player);
  final cache = _PrepCache();
  final container = ProviderContainer(
    overrides: [
      ...desktopPremiumTestOverrides,
      if (homeRepo == null)
        favoritePlayersProviderNew.overrideWith(_PrepFavorites.new),
      chessPlayerByFideIdProvider.overrideWith((_, _) async => null),
      playerProfileGamesKeyProvider.overrideWith((_, key) {
        onPublicLookup?.call();
        return SampleProfileGames(key, empty: empty);
      }),
      twicProfileSummaryProvider.overrideWith(
        (_, _) async => const TwicProfileSummary(
          gamebasePlayerId: 'public',
          totalGames: 3000,
          totalEvents: 43,
        ),
      ),
      twicPlayerStatsProvider.overrideWith((ref, request) async {
        if (empty) return null;
        if (request.scope == TwicStatsScope.allGames)
          return sampleProfileAnalytics;
        final games = ref.watch(
          playerProfileGamesKeyProvider(request.playerKey),
        );
        const stats = sampleProfileAnalytics;
        final total = switch (games.playerResultFilter) {
          PlayerResultFilter.win => stats.resultStats.wins,
          PlayerResultFilter.draw => stats.resultStats.draws,
          PlayerResultFilter.loss => stats.resultStats.losses,
          PlayerResultFilter.all => stats.colorStats.whiteGames,
        };
        return PlayerAnalytics(
          openingStats: const [],
          colorStats: stats.colorStats,
          resultStats: ResultStatistics(
            totalGames: total,
            wins: 0,
            draws: 0,
            losses: 0,
          ),
          recentForm: const [],
          avgOpponentRating: stats.avgOpponentRating,
        );
      }),
      playerTwicEventCardsProvider.overrideWith((_, _) async => const {}),
      playerEventsKeyProvider.overrideWith(
        (_, _) async => [
          PlayerEventData(
            tourId: 'event',
            tourName: 'Chess Masters',
            gamesPlayed: 9,
            score: 6,
            startDate: DateTime(2026, 1, 15),
            endDate: DateTime(2026, 1, 26),
            dominantTimeControl: 'Classical',
          ),
        ],
      ),
      playerEditorialProvider.overrideWith(
        (_, id) async => (
          birthYear: 1990,
          accounts: <PlayerPublicAccount>[],
          about: null,
          newsCount: 0,
          news: null,
        ),
      ),
      playerProfileDataKeyProvider.overrideWith((_, key) async {
        onPublicLookup?.call();
        return PlayerProfileData(
          fideId: key.fideId!,
          name: key.playerName,
          federation: 'NOR',
          title: 'GM',
          birthday: null,
          classicalRating: 2838,
          rapidRating: 2830,
          blitzRating: 2880,
        );
      }),
      fideRatingHistoryProvider.overrideWith(
        (_, _) async => FideRatingHistory({
          for (final type in FideRatingHistoryType.values)
            type: [
              for (final (i, value)
                  in [
                    2796,
                    2800,
                    2802,
                    2809,
                    2805,
                    2810,
                    2825,
                    2833,
                    2837,
                    2821,
                    2816,
                    2825,
                    2830,
                    2830,
                    2818,
                    2800,
                  ].indexed)
                FideRatingHistoryPoint(
                  month: DateTime.utc(2025, i + 1),
                  rating: value + [0, 30, 80][type.index],
                  games: 8,
                ),
            ],
        }),
      ),
      playerWorkspaceRepositoryProvider.overrideWithValue(store),
      playerWorkspaceProvider.overrideWith(
        (ref) => PlayerWorkspaceNotifier(
          workspaceRepository: store,
          gamebaseRepository: ref.watch(gamebaseRepositoryProvider),
          localRepository: cache,
        ),
      ),
      localChessDatabaseRepositoryProvider.overrideWithValue(cache),
      localChessLibraryProvider.overrideWith(
        (ref) => LocalChessLibraryNotifier(localDatabaseRepository: cache),
      ),
      playerStatsProvider.overrideWith(
        (_, request) async => phonePrepSampleFor(request),
      ),
      ...overrides,
    ],
  );
  addTearDown(container.dispose);
  final tabs = container.read(desktopTabsProvider.notifier);
  final tabId = tabs.open(TabKind.players, reuseExisting: false);
  if (homeRepo == null) {
    tabs.navigateActive(
      TabKind.players,
      subtitle: playerWorkspaceRouteSubtitle(id),
    );
  }
  if (link != null) {
    container.read(linkedPrepSectionProvider(tabId).notifier).state = link;
  }
  await t.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: RepaintBoundary(
        key: phoneShotKey,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          builder: (context, child) {
            ResponsiveHelper.init(context);
            return CompactWebLayout(
              enabled: true,
              child: FTheme(
                data: FThemes.zinc.dark,
                child: FToaster(child: child!),
              ),
            );
          },
          home: Scaffold(
            body: PhoneWebActions(
              onBack: onBack ?? () => tabs.goBack(),
              onSearch: () {},
              onProfile: ({VoidCallback? onTodayOptions}) {},
              onBotvinnik: () {},
              onPane: (_) {},
              child: PlayerWorkspacePane(tabId: tabId),
            ),
          ),
        ),
      ),
    ),
  );
  await t.pump();
  await t.pump(const Duration(milliseconds: 350));
  await t.pump(const Duration(milliseconds: 350));
  return container;
}
