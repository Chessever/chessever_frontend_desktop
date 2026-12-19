import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/auth/web_visitor.dart';
import 'package:chessever/desktop/events/phone_event_header.dart';
import 'package:chessever/desktop/panes/desktop_likes_pane.dart';
import 'package:chessever/desktop/services/likes/community_likes_models.dart';
import 'package:chessever/desktop/services/likes/community_likes_repository.dart';
import 'package:chessever/desktop/shell/compact_web_layout.dart';
import 'package:chessever/desktop/state/community_likes_providers.dart';
import 'package:chessever/desktop/state/desktop_tabs.dart';
import 'package:chessever/desktop/state/library_destination.dart';
import 'package:chessever/desktop/widgets/library/my_likes/my_likes_view.dart';
import 'package:chessever/desktop/widgets/collapsing_header.dart';
import 'package:chessever/desktop/widgets/tournament_games_view.dart';
import 'package:chessever/desktop/widgets/desktop_friendly_state.dart';
import 'package:chessever/desktop/widgets/desktop_game_card.dart';
import 'package:chessever/desktop/widgets/desktop_like_count_heart.dart';
import 'package:chessever/desktop/widgets/game_view_mode_toggle.dart';
import 'package:chessever/desktop/widgets/phone_discovery.dart';
import 'package:chessever/desktop/widgets/phone_standing_row.dart';
import 'package:chessever/providers/board_settings_provider_new.dart';
import 'package:chessever/providers/favorite_players_provider.dart';
import 'package:chessever/repository/favorites/models/favorite_player.dart';
import 'package:chessever/providers/engine_settings_provider.dart';
import 'package:chessever/repository/supabase/game/game_stream_repository.dart';
import 'package:chessever/revenue_cat_service/subscribe_state.dart';
import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever/screens/tour_detail/games_tour/providers/games_list_view_mode_provider.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:chessever/desktop/widgets/desktop_segmented_tabs.dart';
import 'package:chessever/desktop/widgets/page_scaffold.dart';
import 'package:chessever/utils/responsive_helper.dart';

import 'support/collections_fakes.dart';
import 'support/phone_screenshots.dart';

const _kFen =
    'r1bqkbnr/pppp1ppp/2n5/4p3/4P3/5N2/PPPP1PPP/RNBQKB1R w KQkq - 2 3';

class _NoFavorites extends FavoritePlayersNotifierNew {
  @override
  Future<List<FavoritePlayer>> build() async => const [];
}

class _FakeRepository implements CommunityLikesRepository {
  _FakeRepository(
    this.result, {
    this.laterPages = const [],
    this.byPeriod = const {},
    this.pendingByPeriod = const {},
    this.byQuery = const {},
  });

  final CommunityLikesResult result;
  final Map<CommunityLikesPeriod, CommunityLikesResult> byPeriod;
  final Map<CommunityLikesPeriod, Future<CommunityLikesResult>> pendingByPeriod;
  final Map<CommunityLikesQuery, CommunityLikesResult> byQuery;
  final List<CommunityLikesResult> laterPages;
  final List<CommunityLikesQuery> queries = [];
  final List<CommunityLikesCursor> cursors = [];

  @override
  Future<CommunityLikesResult> fetch(
    CommunityLikesQuery query, {
    int limit = kCommunityLikesPageSize,
    CommunityLikesCursor? after,
  }) async {
    queries.add(query);
    if (after != null) {
      cursors.add(after);
      return laterPages[cursors.length - 1];
    }
    final pending = pendingByPeriod[query.period];
    if (pending != null) return await pending;
    return byQuery[query] ?? byPeriod[query.period] ?? result;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeGameStream extends GameStreamRepository {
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
}

class _NoEvalBoardSettings extends BoardSettingsNotifierNew {
  _NoEvalBoardSettings(this.initialMode);

  final GamesListViewMode initialMode;
  final List<int> savedViewModes = [];

  @override
  Future<BoardSettingsNew> build() async {
    final settings = BoardSettingsNew(
      showEvaluationBar: false,
      gamesListViewModeIndex: initialMode.index,
    );
    state = AsyncValue.data(settings);
    return settings;
  }

  @override
  Future<void> setGamesListViewModeIndex(int index) async {
    savedViewModes.add(index);
    state = AsyncValue.data(
      state.requireValue.copyWith(gamesListViewModeIndex: index),
    );
  }
}

class _NoGaugeEngineSettings extends EngineSettingsNotifierNew {
  @override
  Future<EngineSettings> build() async {
    const settings = EngineSettings(showEngineGauge: false);
    state = const AsyncValue.data(settings);
    return settings;
  }
}

PlayerCard _player(String name, int fideId) {
  final (federation, rating) = switch (fideId) {
    2020009 => ('USA', 2792),
    46616543 => ('IND', 2783),
    _ => ('NOR', 2831),
  };
  return PlayerCard(
    name: name,
    federation: federation,
    title: 'GM',
    rating: rating,
    countryCode: federation,
    fideId: fideId,
    team: null,
  );
}

CommunityLikesEntry _entry(int rank, int likes, PlayerCard w, PlayerCard b) =>
    CommunityLikesEntry(
      rank: rank,
      likes: likes,
      game: GamesTourModel(
        gameId: 'game-$rank',
        source: GameSource.gamebase,
        whitePlayer: w,
        blackPlayer: b,
        whiteTimeDisplay: '--:--',
        blackTimeDisplay: '--:--',
        whiteClockCentiseconds: 0,
        blackClockCentiseconds: 0,
        gameStatus: GameStatus.whiteWins,
        roundId: 'gamebase',
        tourId: 'Norway Chess',
        eventName: 'Norway Chess',
        openingName: switch (rank) {
          2 => 'Queen’s Gambit',
          3 => 'Caro-Kann Defense',
          _ => 'King’s Knight Opening',
        },
        eco: switch (rank) {
          2 => 'D06',
          3 => 'B12',
          _ => 'C40',
        },
        gameDay: DateTime.utc(2026, 6, 3),
        fen: switch (rank) {
          2 => 'rnbqkbnr/ppp1pppp/8/3p4/2PP4/8/PP2PPPP/RNBQKBNR b KQkq c3 0 2',
          3 => 'rnbqkbnr/pp2pppp/2p5/3p4/3PP3/8/PPP2PPP/RNBQKBNR w KQkq d6 0 3',
          _ => _kFen,
        },
      ),
    );

/// [capturePhoneShot] without its image precache: the phone ranking's
/// player photos never resolve in a test, so the precache would wait forever.
Future<void> _shot(WidgetTester tester, String dir, String name) async {
  await tester.pump(const Duration(milliseconds: 175));
  final boundary = tester.renderObject<RenderRepaintBoundary>(
    find.byKey(phoneShotKey),
  );
  final image = await tester.runAsync(() => boundary.toImage());
  final bytes = await tester.runAsync(
    () => image!.toByteData(format: ui.ImageByteFormat.png),
  );
  image!.dispose();
  Directory(dir).createSync(recursive: true);
  File('$dir/$name.png').writeAsBytesSync(bytes!.buffer.asUint8List());
}

Future<_FakeRepository> _pump(
  WidgetTester tester, {
  CommunityLikesResult? result,
  List<CommunityLikesResult> laterPages = const [],
  Map<CommunityLikesPeriod, CommunityLikesResult> byPeriod = const {},
  Map<CommunityLikesPeriod, Future<CommunityLikesResult>> pendingByPeriod =
      const {},
  Map<CommunityLikesQuery, CommunityLikesResult> byQuery = const {},
  SubscriptionState? subscription,
  GamesListViewMode viewMode = GamesListViewMode.gamesCard,
  double width = 1440,
  double height = 820,
  bool readOnlyPresentation = false,
  List<Override> extraOverrides = const [],
}) async {
  // Wide enough that the test font's full-em glyphs fit the compact
  // scorecards' rating rows, the column width every games list uses.
  tester.view.physicalSize = Size(width, height);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);

  final carlsen = _player('Carlsen, Magnus', 1503014);
  final caruana = _player('Caruana, Fabiano', 2020009);
  final gukesh = _player('Gukesh D', 46616543);
  final repository = _FakeRepository(
    result ??
        CommunityLikesResult.ranked([
          _entry(1, 1240, carlsen, caruana),
          _entry(2, 31, gukesh, carlsen),
          _entry(3, 4, caruana, gukesh),
        ]),
    laterPages: laterPages,
    byPeriod: byPeriod,
    pendingByPeriod: pendingByPeriod,
    byQuery: byQuery,
  );
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        communityLikesRepositoryProvider.overrideWithValue(repository),
        favoritePlayersProviderNew.overrideWith(_NoFavorites.new),
        subscriptionProvider.overrideWith(
          (ref) => FakeSubscription(subscription ?? SubscriptionState()),
        ),
        gameStreamRepositoryProvider.overrideWithValue(_FakeGameStream()),
        boardSettingsProviderNew.overrideWith(
          () => _NoEvalBoardSettings(viewMode),
        ),
        engineSettingsProviderNew.overrideWith(_NoGaugeEngineSettings.new),
        ...extraOverrides,
      ],
      child: MaterialApp(
        home: Builder(
          builder: (context) {
            ResponsiveHelper.init(context);
            return Scaffold(
              body: RepaintBoundary(
                key: phoneShotKey,
                child: CompactWebLayout(
                  enabled: true,
                  child: DesktopLikesPane(
                    tabId: 'likes-1',
                    readOnlyPresentation: readOnlyPresentation,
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
  await tester.pump(const Duration(milliseconds: 50));
  return repository;
}

void main() {
  testWidgets(
    'read-only production Likes keeps ranking identities and counts without live card work',
    (tester) async {
      await _pump(
        tester,
        readOnlyPresentation: true,
        viewMode: GamesListViewMode.chessBoardGrid,
      );
      final cards =
          tester
              .widgetList<LiveDesktopGameCard>(find.byType(LiveDesktopGameCard))
              .toList();
      expect(cards.map((c) => c.game.gameId).toList(), [
        'game-1',
        'game-2',
        'game-3',
      ]);
      expect(
        cards.every((c) => c.readOnlyPresentation && !c.streamingEnabled),
        isTrue,
      );
      expect(
        tester
            .widgetList<DesktopBoardLikeBadge>(
              find.byType(DesktopBoardLikeBadge),
            )
            .map((b) => b.likes)
            .toList(),
        [1240, 31, 4],
      );
      expect(find.text('Public game preview'), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 500));
    },
  );

  for (final mode in GamesListViewMode.values) {
    testWidgets(
      '${mode.name} keeps every slot filled after overlapping pages',
      (tester) async {
        final white = _player('White', 1);
        final black = _player('Black', 2);
        final entries = [
          for (var i = 1; i <= 6; i++) _entry(i, 10 - i, white, black),
        ];
        const firstCursor = (likes: 7, gameId: 'game-3', rank: 3);
        const overlapCursor = (likes: 6, gameId: 'game-3', rank: 6);
        const nextCursor = (likes: 5, gameId: 'game-5', rank: 10);
        final repository = await _pump(
          tester,
          viewMode: mode,
          result: CommunityLikesResult.ranked(
            entries.take(3).toList(),
            nextCursor: firstCursor,
          ),
          laterPages: [
            CommunityLikesResult.ranked(
              entries.take(3).toList(),
              nextCursor: overlapCursor,
            ),
            CommunityLikesResult.ranked([
              entries[1],
              entries[2],
              entries[3],
              entries[4],
            ], nextCursor: nextCursor),
            CommunityLikesResult.ranked([
              entries[0],
              entries[3],
              entries[5],
              entries[5],
            ]),
          ],
        );

        for (final count in [3, 5, 6]) {
          await tester.scrollUntilVisible(
            find.text('Show more'),
            300,
            scrollable: find.descendant(
              of: find.byType(CustomScrollView),
              matching: find.byType(Scrollable),
            ),
          );
          await tester.tap(find.text('Show more'));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 50));

          expect(tester.takeException(), isNull);
          final cards = tester.widgetList<LiveDesktopGameCard>(
            find.byType(LiveDesktopGameCard),
          );
          expect(cards.map((card) => card.game.gameId), [
            for (var i = 1; i <= count; i++) 'game-$i',
          ]);
          final grid = tester.widget<SliverGrid>(find.byType(SliverGrid));
          expect(grid.delegate.estimatedChildCount, count);
        }
        expect(repository.cursors, [firstCursor, overlapCursor, nextCursor]);
        expect(find.text('Show more'), findsNothing);

        // Let the header finish folding; the bar keeps the section tabs.
        await tester.pump(const Duration(milliseconds: 300));
        await tester.tap(find.text('Players').hitTestable());
        await tester.pump();
        // Each side played six distinct games with 9+8+7+6+5+4 likes.
        expect(find.text('39'), findsNWidgets(2));
        expect(tester.takeException(), isNull);
        await tester.pump(const Duration(seconds: 2));
      },
    );
  }

  testWidgets('top-right view controls update the shared saved choice', (
    tester,
  ) async {
    await _pump(tester);
    final toggle = find.byType(GameViewModeToggle);
    final container = ProviderScope.containerOf(
      tester.element(find.byType(DesktopLikesPane)),
    );
    final settings =
        container.read(boardSettingsProviderNew.notifier)
            as _NoEvalBoardSettings;
    final rect = tester.getRect(toggle);
    // On the page's one toolbar row, after the period controls, centred on
    // the same line as them.
    expect(rect.height, closeTo(PageGrid.controlHeight, 0.5));
    expect(
      rect.center.dy,
      closeTo(
        tester
            .getRect(find.byType(DesktopSegmentedTabs<CommunityLikesPeriod>))
            .center
            .dy,
        0.5,
      ),
    );
    expect(rect.left, greaterThan(tester.getTopRight(find.text('Year')).dx));

    for (final (icon, mode, layout) in [
      (
        Icons.view_list_rounded,
        GamesListViewMode.chessBoard,
        DesktopCardLayout.list,
      ),
      (
        Icons.grid_view_rounded,
        GamesListViewMode.chessBoardGrid,
        DesktopCardLayout.grid,
      ),
      (
        Icons.view_agenda_outlined,
        GamesListViewMode.gamesCard,
        DesktopCardLayout.compact,
      ),
    ]) {
      await tester.tap(
        find.descendant(of: toggle, matching: find.byIcon(icon)),
      );
      await tester.pump();
      expect(container.read(gamesListViewModeProvider), mode);
      expect(
        tester
            .widgetList<DesktopGameCard>(find.byType(DesktopGameCard))
            .map((card) => card.layout),
        everyElement(layout),
      );
    }
    expect(settings.savedViewModes, [2, 1, 0]);
    expect(tester.takeException(), isNull);
    await tester.pump(const Duration(seconds: 2));
  });

  for (final mode in GamesListViewMode.values) {
    testWidgets('${mode.name} fits a narrow desktop pane', (tester) async {
      await _pump(tester, viewMode: mode, width: 760);
      expect(tester.takeException(), isNull);
      // The toolbar row wraps as a whole inside the page grid.
      final toggle = tester.getRect(find.byType(GameViewModeToggle));
      expect(toggle.right, lessThanOrEqualTo(740));
      expect(toggle.left, greaterThanOrEqualTo(20));
      expect(find.byType(DesktopGameCard), findsNWidgets(3));
    });
  }

  testWidgets('scorecards carry their likes and event above each card', (
    tester,
  ) async {
    final repository = await _pump(tester);

    expect(tester.takeException(), isNull);
    expect(find.byType(GameViewModeToggle), findsOneWidget);
    expect(find.text('1.2K'), findsOneWidget);
    expect(find.text('31'), findsOneWidget);
    expect(find.text('Norway Chess'), findsNWidgets(3));
    expect(find.byType(DesktopGameCard), findsNWidgets(3));
    final layouts = tester
        .widgetList<DesktopGameCard>(find.byType(DesktopGameCard))
        .map((card) => card.layout);
    expect(layouts, everyElement(DesktopCardLayout.compact));
    // Week is the default. A free user sees the weekly cards exactly as
    // Premium does (no lock, no tint, menu on); the open shows the paywall.
    expect(repository.queries.single.period, CommunityLikesPeriod.week);
    expect(
      tester
          .widgetList<DesktopGameCard>(find.byType(DesktopGameCard))
          .map((card) => card.lockedReason),
      everyElement(isNull),
    );
    expect(
      tester
          .widgetList<LiveDesktopGameCard>(find.byType(LiveDesktopGameCard))
          .map((card) => card.enableContextMenu),
      everyElement(isTrue),
    );
  });

  testWidgets('grid view sets each like count on its board', (tester) async {
    await _pump(tester, viewMode: GamesListViewMode.chessBoardGrid);

    expect(tester.takeException(), isNull);
    final cards = tester.widgetList<DesktopGameCard>(
      find.byType(DesktopGameCard),
    );
    expect(
      cards.map((card) => card.layout),
      everyElement(DesktopCardLayout.grid),
    );
    final hearts =
        tester
            .widgetList<DesktopLikeCountHeart>(
              find.byType(DesktopLikeCountHeart),
            )
            .map((heart) => heart.likes)
            .toList();
    expect(hearts, [1240, 31, 4]);
    expect(cards.map((card) => card.lockedReason), everyElement(isNull));
  });

  testWidgets('list view follows the choice and gates at the click', (
    tester,
  ) async {
    await _pump(tester, viewMode: GamesListViewMode.chessBoard);

    expect(tester.takeException(), isNull);
    final cards = tester.widgetList<DesktopGameCard>(
      find.byType(DesktopGameCard),
    );
    expect(
      cards.map((card) => card.layout),
      everyElement(DesktopCardLayout.list),
    );
    expect(cards.map((card) => card.lockedReason), everyElement(isNull));
    expect(find.byType(DesktopLikeCountHeart), findsNWidgets(3));
  });

  testWidgets('the view toggle is only offered on Games', (tester) async {
    await _pump(tester);
    expect(find.byType(GameViewModeToggle), findsOneWidget);

    await tester.tap(find.text('Players'));
    await tester.pump();
    expect(find.byType(GameViewModeToggle), findsNothing);
    await tester.pump(const Duration(seconds: 2));
  });

  group('Phone discovery', () {
    setUpAll(loadPhoneFonts);
    final shots = Platform.environment['PHONE_SHOTS_DIR'];
    Future<void> settle(WidgetTester tester) async {
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 330));
      await tester.pump();
    }

    testWidgets(
      'swiping between games, players and About keeps the ranking and filters by player',
      (tester) async {
        final repo = await _pump(tester, width: 390, height: 760);
        expect(find.byType(PhoneGameSliver), findsOneWidget);
        expect(find.byType(PhonePairingFooter), findsNWidgets(3));
        expect(find.text('C40 King’s Knight Opening'), findsOneWidget);
        if (shots != null) {
          await capturePhoneShot(tester, shots, 'likes-pairings');
        }
        await tester.tap(find.byType(PhoneGameViewButton));
        await settle(tester);
        expect(find.byType(PhonePreviewGrid), findsOneWidget);
        expect(find.byType(DesktopLikeCountHeart), findsNWidgets(3));
        if (shots != null) {
          await capturePhoneShot(tester, shots, 'likes-grid');
          for (final period in ['Today', 'Month', 'Year', 'Week']) {
            await tester.tap(find.text(period));
            await settle(tester);
            await capturePhoneShot(
              tester,
              shots,
              'likes-${period.toLowerCase()}',
            );
          }
          await tester.tap(find.byIcon(Icons.chevron_left_rounded));
          await settle(tester);
          await capturePhoneShot(tester, shots, 'likes-previous');
          await tester.tap(find.byIcon(Icons.chevron_right_rounded));
          await settle(tester);
        }
        await tester.tap(find.byType(PhoneGameViewButton));
        await settle(tester);
        expect(find.byType(PhonePreviewGrid), findsNothing);
        expect(find.byType(DesktopLikeCountHeart), findsWidgets);
        if (shots != null) {
          await capturePhoneShot(tester, shots, 'likes-large');
        }
        await tester.tap(find.text('Week'));
        await settle(tester);
        expect(repo.queries.last.period, CommunityLikesPeriod.week);
        await tester.dragFrom(const Offset(382, 400), const Offset(-220, 0));
        await settle(tester);
        expect(find.byType(PhoneGameSliver), findsOneWidget);
        final drag = await tester.startGesture(const Offset(287, 390));
        await drag.moveBy(const Offset(-163, 0));
        await tester.pump();
        expect(find.byType(PhoneStandingRow), findsWidgets);
        expect(find.byType(PhoneGameSliver), findsOneWidget);
        await drag.up();
        await settle(tester);
        expect(find.byType(PhoneStandingRow), findsNWidgets(3));
        expect(repo.queries.last.period, CommunityLikesPeriod.week);
        if (shots != null) {
          await capturePhoneShot(tester, shots, 'likes-players');
        }
        await tester.tap(find.byType(PhoneStandingRow).first);
        await settle(tester);
        expect(find.text('All games'), findsOneWidget);
        expect(
          tester
              .widget<PhoneGameSliver>(find.byType(PhoneGameSliver))
              .itemCount,
          2,
        );
        if (shots != null) {
          await capturePhoneShot(tester, shots, 'likes-filter');
        }
        await tester.tap(find.text('All games'));
        await settle(tester);
        expect(
          tester
              .widget<PhoneGameSliver>(find.byType(PhoneGameSliver))
              .itemCount,
          3,
        );
        await tester.dragFrom(const Offset(75, 390), const Offset(210, 0));
        await settle(tester);
        expect(find.text('My Likes'), findsOneWidget);
        if (shots != null) {
          await capturePhoneShot(tester, shots, 'likes-about');
        }
        expect(tester.takeException(), isNull);
      },
    );
    for (final size in [const Size(320, 568), const Size(740, 360)]) {
      testWidgets('ranking fits $size', (tester) async {
        await _pump(
          tester,
          width: size.width,
          height: size.height,
          viewMode: GamesListViewMode.chessBoardGrid,
        );
        expect(find.byType(PhoneGameSliver), findsOneWidget);
        await tester.tap(find.text('Players'));
        await settle(tester);
        expect(find.byType(PhoneStandingRow), findsWidgets);
        expect(tester.takeException(), isNull);
      });
    }
  });

  testWidgets('phone Likes keeps dates, views, and players tappable', (
    tester,
  ) async {
    final repository = await _pump(
      tester,
      width: 320,
      result: const CommunityLikesResult.notLive(),
    );
    await tester.tap(find.text('Month'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    expect(repository.queries.last.period, CommunityLikesPeriod.month);
    await tester.tap(find.byIcon(Icons.chevron_left_rounded));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    expect(repository.queries.last.isCurrent(DateTime.now()), isFalse);

    await tester.tap(find.byType(PhoneGameViewButton));
    await tester.pump();
    final container = ProviderScope.containerOf(
      tester.element(find.byType(DesktopLikesPane)),
    );
    expect(
      container.read(gamesListViewModeProvider),
      GamesListViewMode.chessBoardGrid,
    );
    await tester.tap(find.text('Players'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 320));
    await tester.pump();
    expect(
      container.read(communityLikesSectionProvider),
      CommunityLikesSection.players,
    );
    expect(tester.takeException(), isNull);
    await tester.pump(const Duration(milliseconds: 350));
  });

  testWidgets("today's ranking draws its cards unlocked", (tester) async {
    final repository = await _pump(tester);
    await tester.tap(find.text('Today'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(repository.queries.last.period, CommunityLikesPeriod.today);
    final card = tester.widget<DesktopGameCard>(
      find.byType(DesktopGameCard).first,
    );
    expect(card.lockedReason, isNull);
    expect(tester.takeException(), isNull);
    // Let the pressed segment's hover and motion timers finish.
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('picking a player narrows Games to their games', (tester) async {
    await _pump(tester);

    await tester.tap(find.text('Players'));
    await tester.pump();
    expect(tester.takeException(), isNull);
    // Carlsen played games 1 and 2: 1240 + 31 = 1271 likes, ranked first.
    // Caruana: 1240 + 4 = 1244, also 1.2K; Gukesh 31 + 4 = 35.
    expect(find.text('1.2K'), findsNWidgets(2));
    expect(find.text('35'), findsOneWidget);

    await tester.tap(find.text('Gukesh D'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(
      find.text('Games with Gukesh D', findRichText: true),
      findsOneWidget,
    );
    expect(find.byType(DesktopGameCard), findsNWidgets(2));
    expect(find.text('All games'), findsOneWidget);

    await tester.tap(find.text('All games'));
    await tester.pump();
    expect(find.byType(DesktopGameCard), findsNWidgets(3));
    expect(tester.takeException(), isNull);
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('empty, not-live and About states render', (tester) async {
    await _pump(tester, result: const CommunityLikesResult.ranked([]));
    // Every fallback ranking is empty too, so the message stays.
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.text('No games liked in this period'), findsOneWidget);

    await tester.tap(find.text('About'));
    await tester.pump();
    expect(find.text('Games the community loves.'), findsOneWidget);
    expect(find.text('Open Library'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('an empty week falls back to the month that has games', (
    tester,
  ) async {
    final repository = await _pump(
      tester,
      byPeriod: {
        CommunityLikesPeriod.week: const CommunityLikesResult.ranked([]),
      },
    );
    await tester.pump(const Duration(milliseconds: 50));

    expect(
      repository.queries.map((query) => query.period),
      containsAllInOrder([
        CommunityLikesPeriod.week,
        CommunityLikesPeriod.month,
      ]),
    );
    expect(find.text('No games liked in this period'), findsNothing);
    expect(find.byType(DesktopGameCard), findsNWidgets(3));
    expect(tester.takeException(), isNull);
    await tester.pump(const Duration(seconds: 2));
  });

  for (final section in ['Games', 'Players']) {
    for (final period in [
      CommunityLikesPeriod.today,
      CommunityLikesPeriod.week,
    ]) {
      testWidgets('$section keeps a manually selected empty ${period.name}', (
        tester,
      ) async {
        await _pump(
          tester,
          byPeriod: {
            CommunityLikesPeriod.week: const CommunityLikesResult.ranked([]),
            CommunityLikesPeriod.today: const CommunityLikesResult.ranked([]),
          },
        );
        await tester.pump(const Duration(milliseconds: 50));
        final container = ProviderScope.containerOf(
          tester.element(find.byType(DesktopLikesPane)),
        );
        // Preserve the initial automatic choice, then exercise real controls.
        expect(
          container.read(communityLikesPeriodProvider),
          CommunityLikesPeriod.month,
        );
        if (section == 'Players') {
          await tester.tap(find.text('Players'));
          await tester.pump();
        }
        await tester.tap(find.text(period.label));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        expect(container.read(communityLikesPeriodProvider), period);
        expect(container.read(communityLikesDayProvider), isNull);
        expect(
          find.text(
            period == CommunityLikesPeriod.today
                ? 'No games liked yet today'
                : 'No games liked in this period',
          ),
          findsOneWidget,
        );
        expect(find.byType(DesktopGameCard), findsNothing);
        expect(tester.takeException(), isNull);
        await tester.pump(const Duration(seconds: 2));
      });
    }
  }

  testWidgets('date arrows retain an empty historical ranking', (tester) async {
    final previous =
        CommunityLikesQuery(
          CommunityLikesPeriod.month,
          DateTime.now(),
        ).previous!;
    await _pump(
      tester,
      byQuery: {previous: const CommunityLikesResult.ranked([])},
    );
    await tester.tap(find.text('Month'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(find.byIcon(Icons.chevron_left_rounded));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    final container = ProviderScope.containerOf(
      tester.element(find.byType(DesktopLikesPane)),
    );
    expect(
      container.read(communityLikesPeriodProvider),
      CommunityLikesPeriod.month,
    );
    expect(container.read(communityLikesDayProvider), previous.start);
    expect(find.text(previous.label(DateTime.now())), findsOneWidget);
    expect(find.text('No games liked in this period'), findsOneWidget);
    expect(find.byType(DesktopGameCard), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pump(const Duration(seconds: 2));
  });

  for (final returnToWeek in [false, true]) {
    testWidgets(
      'manual ${returnToWeek ? 'Today to Week' : 'active Week'} cancels a pending fallback',
      (tester) async {
        final month = Completer<CommunityLikesResult>();
        final repository = await _pump(
          tester,
          byPeriod: {
            CommunityLikesPeriod.week: const CommunityLikesResult.ranked([]),
            CommunityLikesPeriod.today: const CommunityLikesResult.ranked([]),
          },
          pendingByPeriod: {CommunityLikesPeriod.month: month.future},
        );
        expect(
          repository.queries.map((q) => q.period),
          contains(CommunityLikesPeriod.month),
        );
        if (returnToWeek) {
          await tester.tap(find.text('Today'));
          await tester.pump();
        }
        await tester.tap(find.text('Week'));
        await tester.pump();
        month.complete(const CommunityLikesResult.ranked([]));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        final container = ProviderScope.containerOf(
          tester.element(find.byType(DesktopLikesPane)),
        );
        expect(
          container.read(communityLikesPeriodProvider),
          CommunityLikesPeriod.week,
        );
        expect(
          repository.queries.any((q) => q.period == CommunityLikesPeriod.year),
          isFalse,
        );
        expect(find.text('No games liked in this period'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.pump(const Duration(seconds: 2));
      },
    );
  }

  testWidgets('a later empty refresh does not restart initial auto-selection', (
    tester,
  ) async {
    final byPeriod = <CommunityLikesPeriod, CommunityLikesResult>{};
    final repository = await _pump(tester, byPeriod: byPeriod);
    expect(find.byType(DesktopGameCard), findsNWidgets(3));
    final container = ProviderScope.containerOf(
      tester.element(find.byType(DesktopLikesPane)),
    );
    byPeriod[CommunityLikesPeriod.week] = const CommunityLikesResult.ranked([]);
    await tester.tap(find.byIcon(Icons.refresh_rounded));
    await tester.pumpAndSettle();
    expect(
      container.read(communityLikesPeriodProvider),
      CommunityLikesPeriod.week,
    );
    expect(
      repository.queries.every((q) => q.period == CommunityLikesPeriod.week),
      isTrue,
    );
    expect(find.text('No games liked in this period'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pump(const Duration(seconds: 2));
  });

  group('a ranking that does not arrive', () {
    Override failing() => communityLikesProvider.overrideWith(
      (ref, query) =>
          Future<CommunityLikesResult>.error(StateError('preview_unavailable')),
    );

    testWidgets('a visitor gets a friendly note, retry, sign-in and Events', (
      tester,
    ) async {
      await _pump(
        tester,
        extraOverrides: [webVisitorProvider.overrideWithValue(true), failing()],
      );
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.byType(DesktopFriendlyState), findsOneWidget);
      expect(
        find.text('Community favorites are resting for a moment'),
        findsOneWidget,
      );
      expect(find.text('Retry'), findsOneWidget);
      expect(find.text('Sign in'), findsOneWidget);
      expect(find.text('Browse events'), findsOneWidget);
      expect(find.textContaining('connection'), findsNothing);
      expect(find.textContaining('preview_unavailable'), findsNothing);

      await tester.tap(find.text('Browse events'));
      await tester.pump();
      final container = ProviderScope.containerOf(
        tester.element(find.byType(DesktopLikesPane)),
      );
      expect(container.read(desktopTabsProvider).active?.kind, TabKind.events);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 2));
    });

    testWidgets('a signed-in reader keeps the existing message and Retry', (
      tester,
    ) async {
      await _pump(
        tester,
        extraOverrides: [
          webVisitorProvider.overrideWithValue(false),
          failing(),
        ],
      );
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.text('Could not load the ranking'), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);
      expect(find.text('Check your connection and try again.'), findsOneWidget);
      expect(find.byType(DesktopFriendlyState), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  });

  testWidgets('a backend without the ranking says so', (tester) async {
    await _pump(tester, result: const CommunityLikesResult.notLive());
    expect(find.text('Rankings are not live yet'), findsOneWidget);
  });

  // My Likes opens the Library's own destination, the one its rail selects,
  // from every section and at every width.
  void expectMyLikesOpened(WidgetTester tester) {
    final container = ProviderScope.containerOf(
      tester.element(find.byType(DesktopLikesPane)),
    );
    expect(container.read(desktopTabsProvider).active?.kind, TabKind.library);
    expect(
      container.read(libraryDestinationRequestProvider)?.$2,
      kMyLikesDestinationId,
    );
  }

  for (final section in ['Games', 'About']) {
    testWidgets('the header My Likes button opens My Likes from $section', (
      tester,
    ) async {
      await _pump(tester);
      if (section != 'Games') {
        await tester.tap(find.text(section));
        await tester.pump();
      }
      final button = find.text('My Likes');
      expect(button, findsOneWidget);
      await tester.tap(button);
      await tester.pump();
      expectMyLikesOpened(tester);
      expect(tester.takeException(), isNull);
      await tester.pump(const Duration(seconds: 2));
    });
  }

  testWidgets('phone Likes keeps My Likes as a labelled heart', (tester) async {
    await _pump(
      tester,
      width: 320,
      result: const CommunityLikesResult.notLive(),
    );
    final heart = find.byWidgetPredicate(
      (widget) => widget is PhoneEventButton && widget.label == 'My Likes',
    );
    expect(heart, findsOneWidget);
    expect(
      find.descendant(
        of: heart,
        matching: find.byIcon(Icons.favorite_outline_rounded),
      ),
      findsOneWidget,
    );
    await tester.tap(heart);
    await tester.pump();
    expectMyLikesOpened(tester);
    expect(tester.takeException(), isNull);
    await tester.pump(const Duration(seconds: 2));
  });

  // The section tabs, actions and period controls fold away while a long
  // ranking scrolls, and come back at its top.
  for (final phone in [false, true]) {
    testWidgets('${phone ? 'phone' : 'desktop'} Likes header folds while '
        'the ranking scrolls', (tester) async {
      final carlsen = _player('Carlsen, Magnus', 1503014);
      final caruana = _player('Caruana, Fabiano', 2020009);
      await _pump(
        tester,
        width: phone ? 390 : 1440,
        height: phone ? 760 : 820,
        viewMode: GamesListViewMode.chessBoard,
        result: CommunityLikesResult.ranked([
          for (var i = 1; i <= 30; i++) _entry(i, 200 - i, carlsen, caruana),
        ]),
      );
      await tester.pump(const Duration(milliseconds: 300));
      final layout = find.byType(CollapsingHeaderLayout);
      // One fold per page: on the phone the discovery page folds its title
      // row, section strip and the period controls together.
      expect(layout, findsOneWidget);
      final week = find.text('Week').hitTestable();
      final reveal = find.byKey(const ValueKey('collapsed-header-reveal'));
      expect(week, findsOneWidget);
      expect(reveal, findsNothing);

      final list = find.byType(CustomScrollView).first;
      final at = tester.getCenter(list);
      final pointer = TestPointer(1, PointerDeviceKind.mouse);
      await tester.sendEventToBinding(pointer.hover(at));
      Future<void> wheel(double dy) async {
        await tester.sendEventToBinding(pointer.scroll(Offset(0, dy)));
        // The wheel eases the list; the fold starts once it passes 24 px.
        for (var i = 0; i < 4; i++) {
          await tester.pump(const Duration(milliseconds: 150));
        }
      }

      await wheel(400);
      expect(week, findsNothing);
      if (phone) {
        // The folded bar keeps the sections and brings everything back.
        final back = find.byKey(const ValueKey('discovery-reveal'));
        expect(back.hitTestable(), findsOneWidget);
        expect(find.text('Players').hitTestable(), findsOneWidget);
        await tester.tap(back);
        for (var i = 0; i < 4; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
        expect(week, findsOneWidget);
        await wheel(400);
      } else {
        // The bar keeps the section tabs and the period's arrows.
        expect(reveal.hitTestable(), findsOneWidget);
        expect(find.text('Players').hitTestable(), findsOneWidget);
        expect(find.text('My Likes').hitTestable(), findsNothing);
        expect(
          find.bySemanticsLabel(RegExp('^Most liked, ')).hitTestable(),
          findsOneWidget,
        );
        expect(tester.getRect(reveal).bottom, lessThan(80));
      }

      await wheel(-5000);
      await tester.pump(const Duration(milliseconds: 300));
      expect(week, findsOneWidget);
      expect(reveal, findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 2));
    });
  }

  // The Likes page sits on the app's page grid: the app background, one
  // "Likes" title, and the title and the ranking on the same edge.
  // `WAVE2_SHOTS_DIR=<dir>` writes Games and About at 1280, 768 and 375 px.
  group('page grid', () {
    final shots = Platform.environment['WAVE2_SHOTS_DIR'];
    final before = Platform.environment['WAVE2_BEFORE'] == '1';
    setUpAll(loadPhoneFonts);
    for (final width in const [1920.0, 1280.0, 1000.0, 768.0, 375.0]) {
      testWidgets('Likes sits on the page grid at ${width.toInt()}px', (
        tester,
      ) async {
        final phone = width < 600;
        await _pump(
          tester,
          width: width,
          height: phone ? 760 : 860,
          viewMode: GamesListViewMode.chessBoardGrid,
        );
        await tester.pump(const Duration(milliseconds: 300));
        final name = '${width.toInt()}';
        if (shots != null) {
          await _shot(tester, '$shots/likes', '$name-games');
        }
        expect(tester.takeException(), isNull);
        if (!before) {
          expect(
            find.byWidgetPredicate(
              (w) => w is ColoredBox && w.color == kBlackColor,
            ),
            findsNothing,
          );
          if (!phone) {
            final inset = PageGrid.inset(width);
            final title = tester.getRect(find.text('Likes').first);
            final card = tester.getRect(find.byType(DesktopGameCard).first);
            expect(title.left, closeTo(inset, 0.5));
            expect(card.left, closeTo(inset, 0.5));
            expect(
              tester.widget<Text>(find.text('Likes').first).style?.fontSize,
              PageTitleRow.titleStyle.fontSize,
            );
          }
        }
        await tester.tap(find.text('About'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 600));
        if (shots != null) {
          await _shot(tester, '$shots/likes', '$name-about');
        }
        expect(tester.takeException(), isNull);
        if (!before && !phone) {
          final inset = PageGrid.inset(width);
          final heading = find.text('Games the community loves.');
          expect(tester.getRect(heading).left, closeTo(inset, 0.5));
          expect(
            tester.widget<Text>(heading).style?.fontSize,
            PageTitleRow.sectionStyle.fontSize,
          );
        }
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(seconds: 2));
      });
    }
  });

  test('section provider defaults to Games', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    expect(
      container.read(communityLikesSectionProvider),
      CommunityLikesSection.games,
    );
    expect(DesktopCardLayout.compact, isNotNull);
  });
}
