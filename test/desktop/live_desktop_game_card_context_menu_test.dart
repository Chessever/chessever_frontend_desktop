import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/widgets/desktop_game_card.dart';
import 'package:chessever/desktop/widgets/game_card_data.dart';
import 'package:chessever/desktop/widgets/tournament_games_view.dart';
import 'package:chessever/providers/board_settings_provider_new.dart';
import 'package:chessever/providers/engine_settings_provider.dart';
import 'package:chessever/repository/lichess/cloud_eval/cloud_eval.dart';
import 'package:chessever/repository/supabase/game/game_stream_repository.dart';
import 'package:chessever/screens/chessboard/provider/current_eval_provider.dart';
import 'package:chessever/screens/chessboard/widgets/evaluation_bar_widget.dart';
import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever/screens/tour_detail/games_tour/widgets/game_card_wrapper/live_game_card_provider.dart';
import 'package:chessever/utils/responsive_helper.dart';

const _kFen = 'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1';

class _FakeGameStreamRepository extends GameStreamRepository {
  int individualSubscriptions = 0;
  int batchSubscriptions = 0;
  int roundSubscriptions = 0;
  int tourSubscriptions = 0;

  @override
  Stream<Map<String, dynamic>?> subscribeToGameUpdates(String gameId) {
    individualSubscriptions++;
    return const Stream.empty();
  }

  @override
  Stream<LiveGameUpdate?> subscribeToLiveGameUpdate(String gameId) {
    individualSubscriptions++;
    return const Stream.empty();
  }

  @override
  Stream<Map<String, LiveGameUpdate>> subscribeToLiveGameUpdatesBatch(
    List<String> gameIds,
  ) {
    batchSubscriptions++;
    return const Stream.empty();
  }

  @override
  Stream<Map<String, LiveGameUpdate>> subscribeToLiveGameUpdatesForRound(
    String roundId,
  ) {
    roundSubscriptions++;
    return const Stream.empty();
  }

  @override
  Stream<Map<String, LiveGameUpdate>> subscribeToLiveGameUpdatesForTour(
    String tourId,
  ) {
    tourSubscriptions++;
    return const Stream.empty();
  }
}

void main() {
  testWidgets('grouped cards keep live updates and open the current game', (
    tester,
  ) async {
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    final repository = _FakeGameStreamRepository();
    final opened = <String>[];
    final games = {
      for (final id in ['a', 'b', 'c', 'd'])
        id: _game(id: id, status: GameStatus.ongoing).copyWith(fen: _kFen),
    };

    Future<void> show(
      DesktopCardLayout layout,
      List<List<String>> groups,
    ) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            boardSettingsProviderNew.overrideWith(
              _EvaluationBarOffNotifier.new,
            ),
            engineSettingsProviderNew.overrideWith(
              _EngineSettingsOnNotifier.new,
            ),
            gameStreamRepositoryProvider.overrideWithValue(repository),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: CustomScrollView(
                controller: scroll,
                slivers: [
                  for (final ids in groups)
                    DesktopGameCardsSliverFlow(
                      layout: layout,
                      itemCount: ids.length,
                      itemBuilder: (_, index) {
                        final id = ids[index];
                        return LiveDesktopGameCard(
                          game: games[id]!,
                          layout: layout,
                          tournamentTitle: 'Test Event',
                          onTap: () => opened.add(id),
                        );
                      },
                    ),
                  const SliverToBoxAdapter(child: SizedBox(height: 800)),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump();
    }

    final cards = find.byType(DesktopGameCard);
    List<DesktopGameCard> visible() =>
        tester.widgetList<DesktopGameCard>(cards).toList();
    await show(DesktopCardLayout.compact, [
      ['a', 'b'],
      ['c'],
    ]);
    final sibling = visible()[1];
    final container = ProviderScope.containerOf(tester.element(cards.first));
    final live = container.read(baseGameProvider('a').notifier);

    // Feed the card's actual Riverpod subscription without replacing its sliver.
    scroll.jumpTo(8);
    await tester.pump();
    const afterNf3 =
        'rnbqkbnr/pppppppp/8/8/8/5N2/PPPPPPPP/RNBQKB1R b KQkq - 1 1';
    live.state = games['a']!.copyWith(fen: afterNf3, lastMove: 'g1f3');
    await tester.pump();
    expect(visible().first.data.fen, afterNf3);
    expect(visible().first.data.lastMove, 'g1f3');
    live.state = live.state!.copyWith(whiteClockSeconds: 59);
    await tester.pump();
    expect(visible().first.data.whiteClockSeconds, 59);
    live.state = live.state!.copyWith(gameStatus: GameStatus.whiteWins);
    await tester.pump();
    expect(visible().first.data.status, GameStatus.whiteWins);
    expect(visible()[1], same(sibling));

    // The same group sizes can represent a different filter and order.
    await show(DesktopCardLayout.compact, [
      ['c', 'd'],
      ['a'],
    ]);
    expect(visible().map((card) => card.data.id), ['c', 'd', 'a']);
    await tester.tap(cards.first);
    expect(opened, ['c']);
    await show(DesktopCardLayout.list, [
      ['d', 'a'],
    ]);
    expect(visible().map((card) => card.data.id), ['d', 'a']);
    expect(
      visible().every((card) => card.layout == DesktopCardLayout.list),
      isTrue,
    );
    await tester.tap(cards.first);
    expect(opened, ['c', 'd']);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets(
    'game opens with one tap and shows actions on long press on phone web',
    (tester) async {
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      var opened = 0;
      var selected = 0;
      await _pumpCard(
        tester,
        _game(status: GameStatus.whiteWins),
        onTap: () => opened += 1,
        onSelect: () => selected += 1,
      );

      final card = find.byType(DesktopGameCard);
      await tester.tap(card);
      expect(opened, 1);
      expect(selected, 0);

      await tester.longPress(card);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.text('Save to library'), findsOneWidget);
      expect(opened, 1);
      expect(tester.takeException(), isNull);
    },
    skip: !kIsWeb,
  );

  testWidgets('Home game cards select and open on the same click', (
    tester,
  ) async {
    final actions = <String>[];
    await _pumpCard(
      tester,
      _game(status: GameStatus.whiteWins),
      openOnSingleClick: true,
      onSelect: () => actions.add('selected'),
      onTap: () => actions.add('opened'),
    );

    await tester.tap(find.byType(DesktopGameCard));
    expect(actions, ['selected', 'opened']);
  });

  testWidgets('finished live game cards can be saved from right-click menu', (
    tester,
  ) async {
    await _pumpCard(tester, _game(status: GameStatus.whiteWins));

    await _openContextMenu(tester);

    expect(find.text('Save to library'), findsOneWidget);
  });

  testWidgets('ongoing live game cards omit save-to-library action', (
    tester,
  ) async {
    await _pumpCard(tester, _game(status: GameStatus.ongoing));

    await _openContextMenu(tester);

    expect(find.text('Save to library'), findsNothing);
    expect(find.text('Share Game'), findsOneWidget);
  });

  testWidgets('grid cards hide eval rail when board setting is disabled', (
    tester,
  ) async {
    await _pumpDesktopGameCard(
      tester,
      _cardData(),
      _EvaluationBarOffNotifier.new,
    );

    expect(find.byType(EvaluationBarWidgetForGames), findsNothing);
  });

  testWidgets('grid cards show eval rail when board setting is enabled', (
    tester,
  ) async {
    await _pumpDesktopGameCard(
      tester,
      _cardData(),
      _EvaluationBarOnNotifier.new,
    );

    expect(find.byType(EvaluationBarWidgetForGames), findsOneWidget);
  });

  testWidgets('desktop context cards share one batch realtime stream', (
    tester,
  ) async {
    final repository = _FakeGameStreamRepository();
    final games = <GamesTourModel>[
      _game(id: 'game-1', status: GameStatus.ongoing),
      _game(id: 'game-2', status: GameStatus.ongoing),
    ];

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          boardSettingsProviderNew.overrideWith(_EvaluationBarOnNotifier.new),
          engineSettingsProviderNew.overrideWith(_EngineSettingsOnNotifier.new),
          gameStreamRepositoryProvider.overrideWithValue(repository),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: Column(
              children: [
                for (final game in games)
                  SizedBox(
                    width: 340,
                    height: 150,
                    child: LiveDesktopGameCard(
                      game: game,
                      tournamentTitle: 'Test Event',
                      routeGames: games,
                      layout: DesktopCardLayout.compact,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(repository.batchSubscriptions, 1);
    expect(repository.individualSubscriptions, 0);
    expect(repository.roundSubscriptions, 0);
    expect(repository.tourSubscriptions, 0);
  });
}

Future<void> _pumpCard(
  WidgetTester tester,
  GamesTourModel game, {
  VoidCallback? onTap,
  VoidCallback? onSelect,
  bool openOnSingleClick = false,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        boardSettingsProviderNew.overrideWith(_EvaluationBarOnNotifier.new),
        engineSettingsProviderNew.overrideWith(_EngineSettingsOnNotifier.new),
        gameStreamRepositoryProvider.overrideWithValue(
          _FakeGameStreamRepository(),
        ),
      ],
      child: MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 340,
              child: LiveDesktopGameCard(
                game: game,
                tournamentTitle: 'Test Event',
                layout: DesktopCardLayout.compact,
                onTap: onTap,
                onSelect: onSelect,
                openOnSingleClick: openOnSingleClick,
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pump();
}

Future<void> _pumpDesktopGameCard(
  WidgetTester tester,
  GameCardData data,
  BoardSettingsNotifierNew Function() createNotifier,
) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        boardSettingsProviderNew.overrideWith(createNotifier),
        engineSettingsProviderNew.overrideWith(_EngineSettingsOnNotifier.new),
        gameCardEvalWithStockfishFallbackProvider.overrideWith(
          (ref, fen) async => _cloudEval(),
        ),
        gameCardEvalCacheOnlyProvider.overrideWith(
          (ref, fen) async => _cloudEval(),
        ),
      ],
      child: MaterialApp(
        home: Builder(
          builder: (context) {
            ResponsiveHelper.init(context);
            return Scaffold(
              body: Center(
                child: SizedBox(
                  width: 260,
                  height: 320,
                  child: DesktopGameCard(
                    data: data,
                    layout: DesktopCardLayout.grid,
                    allowStockfishFallback: false,
                    onTap: () {},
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
}

Future<void> _openContextMenu(WidgetTester tester) async {
  await tester.tapAt(
    tester.getCenter(find.byType(DesktopGameCard)),
    buttons: kSecondaryMouseButton,
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 250));
}

GamesTourModel _game({String? id, required GameStatus status}) {
  return GamesTourModel(
    gameId: id ?? 'game-${status.name}',
    whitePlayer: _player('White'),
    blackPlayer: _player('Black'),
    whiteTimeDisplay: '--:--',
    blackTimeDisplay: '--:--',
    whiteClockCentiseconds: 0,
    blackClockCentiseconds: 0,
    gameStatus: status,
    roundId: 'round-1',
    tourId: 'tour-1',
    tourSlug: 'test-event',
  );
}

PlayerCard _player(String name) {
  return PlayerCard(
    name: name,
    federation: 'USA',
    title: 'GM',
    rating: 2700,
    countryCode: 'USA',
    team: null,
  );
}

CloudEval _cloudEval() {
  return CloudEval(
    fen: _kFen,
    knodes: 0,
    depth: 12,
    pvs: [Pv(moves: 'e2e4', cp: 32)],
    requestedMultiPv: 1,
  );
}

GameCardData _cardData() {
  return const GameCardData(
    id: 'live-grid-card',
    title: 'White vs Black',
    whiteName: 'White',
    blackName: 'Black',
    whiteFederation: 'USA',
    blackFederation: 'USA',
    whiteTitle: 'GM',
    blackTitle: 'GM',
    whiteRating: 2700,
    blackRating: 2700,
    fen: _kFen,
    status: GameStatus.ongoing,
    hasStarted: true,
  );
}

class _EvaluationBarOffNotifier extends BoardSettingsNotifierNew {
  @override
  Future<BoardSettingsNew> build() async {
    const settings = BoardSettingsNew(showEvaluationBar: false);
    state = const AsyncValue.data(settings);
    return settings;
  }
}

class _EvaluationBarOnNotifier extends BoardSettingsNotifierNew {
  @override
  Future<BoardSettingsNew> build() async {
    const settings = BoardSettingsNew(showEvaluationBar: true);
    state = const AsyncValue.data(settings);
    return settings;
  }
}

class _EngineSettingsOnNotifier extends EngineSettingsNotifierNew {
  @override
  Future<EngineSettings> build() async {
    const settings = EngineSettings(showEngineGauge: true);
    state = const AsyncValue.data(settings);
    return settings;
  }
}
