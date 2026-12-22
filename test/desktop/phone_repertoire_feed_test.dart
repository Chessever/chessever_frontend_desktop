import 'package:chessever/desktop/auth/desktop_access_admission.dart';
import 'package:chessever/desktop/auth/desktop_access_decision.dart';
import 'package:chessever/desktop/auth/desktop_access_providers.dart';
import 'package:chessever/desktop/auth/desktop_entitlement_snapshot.dart';
import 'package:chessever/desktop/repertoire/repertoire_actions.dart';
import 'package:chessever/desktop/repertoire/repertoire_entry.dart';
import 'package:chessever/desktop/repertoire/repertoire_feed.dart';
import 'package:chessever/desktop/repertoire/repertoire_match.dart';
import 'package:chessever/desktop/repertoire/repertoire_positions_provider.dart';
import 'package:chessever/desktop/shell/compact_web_layout.dart';
import 'package:chessever/desktop/state/active_board_game.dart';
import 'package:chessever/desktop/state/desktop_tabs.dart';
import 'package:chessever/desktop/widgets/desktop_game_card.dart';
import 'package:chessever/desktop/widgets/desktop_position_games_table.dart';
import 'package:chessever/desktop/widgets/repertoire/repertoire_feed_view.dart';
import 'package:chessever/desktop/widgets/repertoire/repertoire_saved_list.dart';
import 'package:chessever/desktop/widgets/repertoire/repertoire_ui.dart';
import 'package:chessever/desktop/widgets/round_header_card.dart';
import 'package:chessever/desktop/widgets/tournament_games_view.dart';
import 'package:chessever/providers/board_settings_provider_new.dart';
import 'package:chessever/providers/engine_settings_provider.dart';
import 'package:chessever/repository/gamebase/gamebase_repository.dart';
import 'package:chessever/repository/gamebase/search/gamebase_search_models.dart';
import 'package:chessever/revenue_cat_service/subscribe_state.dart';
import 'package:chessever/screens/gamebase/models/gamebase_game.dart'
    show TimeControl;
import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever/screens/tour_detail/games_tour/providers/games_list_view_mode_provider.dart';
import 'package:chessever/screens/tour_detail/games_tour/providers/games_tour_provider.dart'
    show shouldStreamProvider;
import 'package:chessever/utils/responsive_helper.dart';
import 'package:chessever/widgets/game_filter/game_filter_model.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forui/forui.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'support/desktop_premium_test_overrides.dart';

class _Settings extends BoardSettingsNotifierNew {
  @override
  Future<BoardSettingsNew> build() async =>
      const BoardSettingsNew(soundEnabled: false, showEvaluationBar: false);
}

class _Engine extends EngineSettingsNotifierNew {
  @override
  Future<EngineSettings> build() async =>
      const EngineSettings(showEngineGauge: false);
}

class _History extends Fake implements GamebaseRepository {
  String? requested;

  @override
  Future<GamebaseSearchQueryResponse> getPositionGames({
    required String fen,
    List<String> moves = const [],
    String? uci,
    TimeControl? timeControl,
    String? playerId,
    String? color,
    String? result,
    int? minRating,
    int? maxRating,
    int? yearFrom,
    int? yearTo,
    GamebaseSortField? sortBy,
    GamebaseSortDirection? sortDirection,
    bool? isOnline,
    int pageNumber = 0,
    int pageSize = 20,
    int notationPlies = 0,
  }) async {
    requested = fen;
    return GamebaseSearchQueryResponse(
      status: 'success',
      data: const [
        {
          'id': 'historical',
          'white': 'Carlsen',
          'black': 'Tari',
          'result': '1-0',
          'continuation': ['e7e6'],
        },
      ],
      metadata: GamebasePaginationMetadata(
        pageNumber: pageNumber,
        pageSize: pageSize,
        hasMoreValue: false,
      ),
    );
  }
}

RepertoireEntry _saved(String name, List<String> moves) =>
    RepertoireEntry.position(
      RepertoirePosition(
        fen: repertoireLineEnd(moves)!.fen,
        title: name,
        moves: moves,
      ),
    );

final _position = _saved('Queen’s Gambit', ['d4', 'd5', 'c4']);

GamesTourModel _game(
  String id, {
  bool live = false,
  int rating = 2500,
  DateTime? moved,
}) {
  PlayerCard player(String name) => PlayerCard(
    name: name,
    federation: 'NOR',
    title: 'GM',
    rating: rating,
    countryCode: 'NO',
    team: null,
  );
  return GamesTourModel(
    gameId: id,
    source: GameSource.twic,
    whitePlayer: player('Magnus Carlsen'),
    blackPlayer: player('Aryan Tari'),
    whiteTimeDisplay: '',
    blackTimeDisplay: '',
    whiteClockCentiseconds: 0,
    blackClockCentiseconds: 0,
    gameStatus: live ? GameStatus.ongoing : GameStatus.whiteWins,
    gameDay: DateTime.now().toUtc(),
    lastMoveTime:
        moved ?? DateTime.now().toUtc().subtract(const Duration(seconds: 1)),
    lastMove: 'c2c4',
    fen: _position.boardFen,
    pgn: '1. d4 d5 2. c4',
    roundId: 'round',
    tourId: 'tournament',
    eventName: 'Invitational',
  );
}

class _Feed extends RepertoireFeedNotifier {
  _Feed(this.data);

  final RepertoireFeedState data;
  int reads = 0;
  int refreshes = 0;
  int older = 0;
  RepertoireFeedDay? nextDay;

  @override
  RepertoireFeedState build(RepertoireFeedKey arg) {
    reads++;
    return data;
  }

  @override
  Future<void> refresh() async {
    refreshes++;
  }

  @override
  Future<void> loadOlder() async {
    older++;
    if (nextDay case final day?) {
      state = state.copyWith(days: [...state.days, day], hasMore: false);
    }
  }
}

Future<_Feed> _pump(
  WidgetTester tester, {
  Size size = const Size(390, 760),
  bool active = false,
  List<RepertoireEntry>? entries,
  String search = '',
  bool open = true,
  bool detail = false,
  GamesListViewMode mode = GamesListViewMode.gamesCard,
  GameFilter? filters,
  RepertoireFeedState? data,
  RepertoireFeedDay? nextDay,
  VoidCallback? onRemove,
  VoidCallback? onSaved,
  _History? history,
}) async {
  await tester.binding.setSurfaceSize(size);
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final now = DateTime.now();
  final feed = _Feed(
    data ??
        RepertoireFeedState(
          loaded: true,
          days: [
            (
              day: now,
              games: [
                _game('finished'),
                _game('live', live: true, rating: 2700),
              ],
            ),
            (
              day: DateTime(now.year, now.month, now.day - 1),
              games: [_game('older', rating: 2600)],
            ),
          ],
        ),
  )..nextDay = nextDay;
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        repertoireFeedProvider.overrideWith(() => feed),
        boardSettingsProviderNew.overrideWith(_Settings.new),
        engineSettingsProviderNew.overrideWith(_Engine.new),
        shouldStreamProvider.overrideWith((_) => false),
        if (history != null) ...[
          ...desktopPremiumTestOverrides,
          gamebaseRepositoryProvider.overrideWithValue(history),
        ] else ...[
          subscriptionProvider.overrideWith(
            (_) => SubscriptionNotifier.stub(SubscriptionState()),
          ),
          desktopEntitlementProvider.overrideWithValue(
            const DesktopEntitlementSnapshot(accountId: 'reader'),
          ),
        ],
        gamesListViewModeProvider.overrideWith((_) => mode),
      ],
      child: MaterialApp(
        home: Builder(
          builder: (context) {
            ResponsiveHelper.init(context);
            return FTheme(
              data: FThemes.zinc.dark,
              child: Scaffold(
                body: CompactWebLayout(
                  enabled: true,
                  child:
                      detail
                          ? RepertoireFeedView.entry(
                            account: 'reader',
                            entry: _position,
                            search: search,
                            filters: filters ?? GameFilter(),
                            active: active,
                            open: open,
                            onRemove: onRemove ?? () {},
                          )
                          : RepertoireFeedView.whole(
                            account: 'reader',
                            entries: entries ?? [_position],
                            search: search,
                            filters: filters ?? GameFilter(),
                            active: active,
                            open: open,
                            onOpenSaved: onSaved ?? () {},
                          ),
                ),
              ),
            );
          },
        ),
      ),
    ),
  );
  await tester.pump();
  return feed;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  for (final mode in GamesListViewMode.values) {
    testWidgets(
      'desktop uses the event ${mode.name} layout even for one game',
      (tester) async {
        await _pump(
          tester,
          size: const Size(1220, 800),
          mode: mode,
          data: RepertoireFeedState(
            loaded: true,
            days: [
              (day: DateTime(2026, 11, 21), games: [_game('only')]),
            ],
          ),
        );
        final cards = find.byType(LiveDesktopGameCard);
        final card = tester.widget<LiveDesktopGameCard>(cards);
        expect(card.layout, mode.desktopLayout);
        expect(card.routeGames.single.gameId, 'only');
        expect(card.onTap, isNotNull);
        expect(find.byType(DesktopGameCardsSliverFlow), findsOneWidget);
        if (mode == GamesListViewMode.chessBoardGrid) {
          expect(tester.getSize(cards).width, closeTo((1220 - 48 - 24) / 4, 1));
        }
        await tester.tap(find.byType(RoundHeaderCard));
        await tester.pump();
        expect(cards, findsNothing);
        await tester.tap(find.byType(RoundHeaderCard));
        await tester.pump();
        expect(cards, findsOneWidget);
      },
    );
  }

  testWidgets('desktop board navigation follows promoted and folded groups', (
    tester,
  ) async {
    await _pump(tester, size: const Size(1250, 840));
    List<String> route() =>
        tester
            .widget<LiveDesktopGameCard>(find.byType(LiveDesktopGameCard).first)
            .routeGames
            .map((game) => game.gameId)
            .toList();
    expect(route(), ['live', 'finished', 'older']);
    await tester.tap(find.byType(RoundHeaderCard).at(1));
    await tester.pump();
    expect(route(), ['live', 'older']);
  });

  testWidgets(
    'desktop always promotes in-play games and keeps stale games under their date',
    (tester) async {
      await _pump(
        tester,
        size: const Size(1250, 840),
        data: RepertoireFeedState(
          loaded: true,
          days: [
            (
              day: DateTime.now(),
              games: [
                _game('finished'),
                _game('now', live: true),
                _game(
                  'stale',
                  live: true,
                  moved: DateTime.now().subtract(const Duration(days: 3)),
                ),
              ],
            ),
          ],
        ),
      );
      expect(
        tester
            .widget<LiveDesktopGameCard>(find.byType(LiveDesktopGameCard).first)
            .routeGames
            .map((game) => game.gameId),
        ['now', 'finished', 'stale'],
      );
      expect(find.byType(RoundHeaderCard), findsNWidgets(2));
    },
  );

  testWidgets(
    'desktop finds a named position after a transposition, including an exact FEN without PGN',
    (tester) async {
      final other = _saved('Other line', ['e4', 'e5']);
      await _pump(
        tester,
        size: const Size(1250, 840),
        entries: [_position, other],
        search: "queen's gambit",
        data: RepertoireFeedState(
          loaded: true,
          days: [
            (
              day: DateTime.now(),
              games: [
                _game('exact').copyWith(clearPgn: true),
                _game('transposed').copyWith(
                  pgn: '1. c4 d5 2. d4 e6',
                  fen: repertoireLineEnd(['c4', 'd5', 'd4', 'e6'])!.fen,
                ),
                _game('other').copyWith(pgn: '1. e4 e5', fen: other.boardFen),
              ],
            ),
          ],
        ),
      );
      expect(
        tester
            .widget<LiveDesktopGameCard>(find.byType(LiveDesktopGameCard).first)
            .routeGames
            .map((game) => game.gameId),
        ['exact', 'transposed'],
      );
    },
  );

  testWidgets(
    'desktop finds players in either order across event and opening fields',
    (tester) async {
      await _pump(
        tester,
        size: const Size(1250, 840),
        search: 'carlsen magnus invitational b90 sicilian defense',
        data: RepertoireFeedState(
          loaded: true,
          days: [
            (
              day: DateTime.now(),
              games: [
                _game(
                  'matching',
                ).copyWith(eco: 'B90', openingName: 'Sicilian defence'),
                _game(
                  'other',
                ).copyWith(eco: 'B92', openingName: 'Sicilian defence'),
              ],
            ),
          ],
        ),
      );
      expect(
        tester
            .widget<LiveDesktopGameCard>(find.byType(LiveDesktopGameCard))
            .game
            .gameId,
        'matching',
      );
    },
  );

  testWidgets(
    'Saved searches numbered moves and only removes visible positions',
    (tester) async {
      final first = _saved('Sicilian', ['e4', 'c5']);
      final second = _saved('Open Sicilian', ['e4', 'c5', 'Nf3']);
      var removed = <RepertoireEntry>[];
      await tester.pumpWidget(
        ProviderScope(
          overrides: [boardSettingsProviderNew.overrideWith(_Settings.new)],
          child: MaterialApp(
            home: FTheme(
              data: FThemes.zinc.dark,
              child: Scaffold(
                body: RepertoireSavedList(
                  entries: [first, _position, second],
                  selectedId: _position.id,
                  subscribed: true,
                  search: '1.e4 c5',
                  onSelect: (_) {},
                  onRemove: (_) {},
                  onRemoveMany: (rows) => removed = rows,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(find.text('Queen’s Gambit'), findsNothing);
      expect(find.text('Sicilian'), findsOneWidget);
      expect(find.text('Open Sicilian'), findsOneWidget);
      for (final key in [
        'repertoire_select',
        'repertoire_select_all',
        'repertoire_remove_checked',
      ]) {
        await tester.tap(find.byKey(ValueKey(key)));
        await tester.pumpAndSettle();
      }
      expect(removed, [first, second]);
    },
  );

  testWidgets(
    'search offers to check older days without fetching unbounded history',
    (tester) async {
      final feed = await _pump(
        tester,
        size: const Size(1250, 840),
        active: true,
        search: 'Other player',
        data: RepertoireFeedState(
          loaded: true,
          hasMore: true,
          days: [
            (day: DateTime.now(), games: [_game('one')]),
          ],
        ),
      );
      expect(find.text('No matches in the loaded games.'), findsOneWidget);
      expect(feed.older, 0);
      await tester.tap(find.text('Load older games'));
      await tester.pump();
      expect(feed.older, 1);
    },
  );

  testWidgets('desktop loads older days when one game cannot scroll', (
    tester,
  ) async {
    final feed = await _pump(
      tester,
      size: const Size(1400, 1000),
      nextDay: (day: DateTime(2026, 11, 20), games: [_game('previous')]),
      active: true,
      detail: true,
      data: RepertoireFeedState(
        loaded: true,
        hasMore: true,
        days: [
          (day: DateTime(2026, 11, 21), games: [_game('only')]),
        ],
      ),
    );
    expect(feed.older, 1);
    expect(find.byType(LiveDesktopGameCard), findsNWidgets(2));
  });

  testWidgets(
    'Live first promotes in-play games and swipes omit folded dates',
    (tester) async {
      final feed = await _pump(tester);
      List<String> route() =>
          tester
              .widget<LiveDesktopGameCard>(
                find.byType(LiveDesktopGameCard).first,
              )
              .routeGames
              .map((game) => game.gameId)
              .toList();
      expect(route(), ['finished', 'live', 'older']);
      expect(find.text('Today • 2 games'), findsOneWidget);
      final toggle = find.byKey(const ValueKey('repertoire_live_first'));
      await tester.tap(toggle);
      await tester.pump();
      expect(find.text('Live • 1 game'), findsOneWidget);
      expect(route(), ['live', 'finished', 'older']);
      await tester.tap(find.text('Today • 1 game'));
      await tester.pump();
      expect(route(), ['live', 'older']);
      await tester.tap(toggle);
      await tester.pump();
      expect(route(), ['older']);
      await tester.pump(kRepertoireRefreshInterval);
      expect(feed.refreshes, 0);
      expect(tester.takeException(), isNull);
    },
  );

  for (final size in const [Size(320, 568), Size(740, 360)]) {
    testWidgets('entry, removal, board grid and history fit $size', (
      tester,
    ) async {
      var removed = false;
      await _pump(
        tester,
        size: size,
        detail: true,
        mode: GamesListViewMode.chessBoardGrid,
        onRemove: () => removed = true,
      );
      expect(find.text('Queen’s Gambit'), findsOneWidget);
      expect(
        tester.getSize(find.byType(RepertoireBoard)),
        const Size.square(44),
      );
      final card = tester.widget<LiveDesktopGameCard>(
        find.byType(LiveDesktopGameCard).first,
      );
      expect(card.layout, DesktopCardLayout.grid);
      expect(card.streamingEnabled, isFalse);
      await tester.tap(find.byIcon(Icons.delete_outline));
      await tester.pump();
      expect(removed, isTrue);
      await tester.drag(find.byType(CustomScrollView), const Offset(0, -1500));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 700));
      expect(find.text('All games'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets(
    'a rating sort has one flat swipe order, with a link to saved positions',
    (tester) async {
      var opened = false;
      await _pump(
        tester,
        filters: GameFilter(sorts: [RepertoireSortChoice.strongest.criterion!]),
        onSaved: () => opened = true,
      );
      final card = tester.widget<LiveDesktopGameCard>(
        find.byType(LiveDesktopGameCard).first,
      );
      expect(card.routeGames.map((game) => game.gameId), [
        'live',
        'older',
        'finished',
      ]);
      expect(find.textContaining('Today'), findsNothing);
      await tester.tap(find.text('Your positions'));
      await tester.pump(const Duration(milliseconds: 220));
      expect(opened, isTrue);
    },
  );

  for (final size in const [Size(390, 760), Size(1220, 800)]) {
    testWidgets('without Premium at $size: 20 games, no older day, '
        'and every open asks', (tester) async {
      final feed = await _pump(
        tester,
        size: size,
        open: false,
        active: true,
        nextDay: (day: DateTime(2026, 11, 20), games: [_game('previous')]),
        data: RepertoireFeedState(
          loaded: true,
          hasMore: true,
          days: [
            (
              day: DateTime(2026, 11, 21),
              games: [for (var i = 0; i < 25; i++) _game('g$i')],
            ),
          ],
        ),
      );
      final container = ProviderScope.containerOf(
        tester.element(find.byType(RepertoireFeedView)),
      );
      final asked = <DesktopAccessReason>[];
      addTearDown(
        registerDesktopPaywallPresenter(container, (
          decision, {
          context,
          resume,
          required surface,
        }) async {
          asked.add(decision.reason);
          return false;
        }),
      );

      final card = tester.widget<LiveDesktopGameCard>(
        find.byType(LiveDesktopGameCard).first,
      );
      expect(card.routeGames, hasLength(kRepertoireFreePreviewGames));
      // The menu, a drag and a new window open with this context.
      expect(card.accessContext, kRepertoireAccessContext);
      card.onTap!();
      await tester.pump();
      expect(asked, [DesktopAccessReason.premiumRepertoireGames]);
      expect(container.read(desktopTabsProvider).tabs, isEmpty);

      final unlock = find.text('Unlock all games');
      await tester.scrollUntilVisible(
        unlock,
        600,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pump(const Duration(milliseconds: 700));
      expect(find.text('Load older games'), findsNothing);
      expect(feed.older, 0);
    });
  }

  testWidgets('stale unfinished rows do not offer Live first', (tester) async {
    final past = DateTime.now().subtract(const Duration(days: 3));
    await _pump(
      tester,
      data: RepertoireFeedState(
        loaded: true,
        days: [
          (day: past, games: [_game('stale', live: true, moved: past)]),
        ],
      ),
    );
    expect(find.byType(LiveDesktopGameCard), findsOneWidget);
    expect(find.byKey(const ValueKey('repertoire_live_first')), findsNothing);
  });

  testWidgets('one tap opens a matching archive game and closes the overlay', (
    tester,
  ) async {
    final history = _History();
    await _pump(
      tester,
      history: history,
      detail: true,
      active: true,
      data: const RepertoireFeedState(loaded: true),
    );
    final container = ProviderScope.containerOf(
      tester.element(find.byType(RepertoireFeedView)),
      listen: false,
    );
    await tester.tap(find.text('All games'));
    await tester.pumpAndSettle();
    expect(history.requested, _position.boardFen);
    await tester.tap(find.text('Carlsen'));
    await tester.pumpAndSettle();
    final game = container.read(boardTabGameArgsByTabIdProvider).values.single;
    expect(game.gameId, 'historical');
    expect(game.initialFen, _position.boardFen);
    expect(game.databaseGamesPagination?.exactFenSearch, isTrue);
    expect(find.byType(DesktopPositionGamesTable), findsNothing);
  });

  testWidgets('other position tables still select on a single tap', (
    tester,
  ) async {
    final controller = DesktopPositionGamesTableController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...desktopPremiumTestOverrides,
          gamebaseRepositoryProvider.overrideWithValue(_History()),
          boardSettingsProviderNew.overrideWith(_Settings.new),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: DesktopPositionGamesTable(
              fen: _position.boardFen!,
              exactFenSearch: true,
              controller: controller,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final container = ProviderScope.containerOf(
      tester.element(find.byType(DesktopPositionGamesTable)),
      listen: false,
    );
    await tester.tap(find.text('Carlsen'));
    await tester.pump();
    expect(controller.selectedRowId, 'historical');
    expect(container.read(boardTabGameArgsByTabIdProvider), isEmpty);
  });

  testWidgets(
    'All games opens the exact position inside a phone-sized dialog',
    (tester) async {
      await _pump(
        tester,
        size: const Size(320, 568),
        detail: true,
        active: true,
        data: const RepertoireFeedState(loaded: true),
      );
      await tester.tap(find.text('All games'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      final table = tester.widget<DesktopPositionGamesTable>(
        find.byType(DesktopPositionGamesTable),
      );
      expect(table.fen, _position.boardFen);
      expect(table.exactFenSearch, isTrue);
      await tester.tap(find.byIcon(Icons.close_rounded));
      await tester.pumpAndSettle();
      expect(find.byType(DesktopPositionGamesTable), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'a short feed can load more without scrolling and refreshes while active',
    (tester) async {
      final feed = await _pump(
        tester,
        active: true,
        data: RepertoireFeedState(
          loaded: true,
          hasMore: true,
          days: [
            (day: DateTime.now(), games: [_game('played')]),
          ],
        ),
      );
      final card = tester.widget<LiveDesktopGameCard>(
        find.byType(LiveDesktopGameCard),
      );
      expect(card.readOnlyPresentation, isFalse);
      expect(card.streamingEnabled, isFalse);
      await tester.tap(find.text('Load older games'));
      await tester.pump(kRepertoireRefreshInterval);
      expect(feed.older, 1);
      expect(feed.refreshes, 1);
    },
  );
}
