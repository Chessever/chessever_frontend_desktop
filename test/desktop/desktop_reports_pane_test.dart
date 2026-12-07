import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/panes/desktop_reports_pane.dart';
import 'package:chessever/desktop/reports/report_game_type.dart';
import 'package:chessever/desktop/reports/reports_providers.dart';
import 'package:chessever/desktop/reports/reports_repository.dart';
import 'package:chessever/desktop/widgets/desktop_game_card.dart';
import 'package:chessever/desktop/widgets/tournament_games_view.dart';
import 'package:chessever/providers/board_settings_provider_new.dart';
import 'package:chessever/providers/engine_settings_provider.dart';
import 'package:chessever/repository/supabase/game/game_stream_repository.dart';
import 'package:chessever/revenue_cat_service/subscribe_state.dart';
import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever/screens/tour_detail/games_tour/providers/games_list_view_mode_provider.dart';
import 'package:chessever/utils/responsive_helper.dart';

import 'support/collections_fakes.dart';

const _kFen =
    'r1bqkbnr/pppp1ppp/2n5/4p3/4P3/5N2/PPPP1PPP/RNBQKB1R w KQkq - 2 3';

class _FakeReportsRepository extends ReportsRepository {
  _FakeReportsRepository(this.pages)
    : super(client: () => throw UnimplementedError('no network in tests'));

  /// Pages by type; a missing type answers an empty last page.
  final Map<ReportGameType?, ReportsPage> pages;
  final List<ReportGameType?> requested = [];
  final List<ReportsCursor?> cursors = [];

  /// Pages answered after a cursor, in order.
  List<ReportsPage> laterPages = const [];

  @override
  Future<ReportsPage> fetchPage({
    int pageSize = kReportsPageSize,
    ReportsCursor? after,
    DateTime? since,
    DateTime? until,
    ReportGameType? gameType,
  }) async {
    requested.add(gameType);
    cursors.add(after);
    if (after != null) {
      return laterPages[cursors.whereType<Object>().length - 1];
    }
    return pages[gameType] ?? const ReportsPage(items: []);
  }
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

  @override
  Future<BoardSettingsNew> build() async {
    final settings = BoardSettingsNew(
      showEvaluationBar: false,
      gamesListViewModeIndex: initialMode.index,
    );
    state = AsyncValue.data(settings);
    return settings;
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

PlayerCard _player(String name, int rating) => PlayerCard(
  name: name,
  federation: 'NOR',
  title: 'GM',
  rating: rating,
  countryCode: 'NOR',
  fideId: name.hashCode,
  team: null,
);

GamesTourModel _game(String id, DateTime finished, {int rating = 2700}) =>
    GamesTourModel(
      gameId: id,
      whitePlayer: _player('White $id', rating),
      blackPlayer: _player('Black $id', rating),
      whiteTimeDisplay: '--:--',
      blackTimeDisplay: '--:--',
      whiteClockCentiseconds: 0,
      blackClockCentiseconds: 0,
      gameStatus: GameStatus.whiteWins,
      roundId: 'round-1',
      tourId: 'tour-1',
      eventName: 'Fixture Open 2026',
      fen: _kFen,
      lastMoveTime: finished,
    );

Future<(_FakeReportsRepository, ProviderContainer)> _pump(
  WidgetTester tester, {
  required Map<ReportGameType?, ReportsPage> pages,
  GamesListViewMode viewMode = GamesListViewMode.gamesCard,
}) async {
  return _pumpWith(tester, _FakeReportsRepository(pages), viewMode: viewMode);
}

Future<(_FakeReportsRepository, ProviderContainer)> _pumpWith(
  WidgetTester tester,
  _FakeReportsRepository repository, {
  GamesListViewMode viewMode = GamesListViewMode.gamesCard,
}) async {
  tester.view.physicalSize = const Size(1440, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        reportsRepositoryProvider.overrideWithValue(repository),
        subscriptionProvider.overrideWith(
          (ref) => FakeSubscription(SubscriptionState()),
        ),
        gameStreamRepositoryProvider.overrideWithValue(_FakeGameStream()),
        boardSettingsProviderNew.overrideWith(
          () => _NoEvalBoardSettings(viewMode),
        ),
        engineSettingsProviderNew.overrideWith(_NoGaugeEngineSettings.new),
      ],
      child: MaterialApp(
        home: Builder(
          builder: (context) {
            ResponsiveHelper.init(context);
            return const Scaffold(body: DesktopReportsPane(tabId: 'reports-1'));
          },
        ),
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 50));
  final container = ProviderScope.containerOf(
    tester.element(find.byType(DesktopReportsPane)),
  );
  return (repository, container);
}

Future<void> _settle(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump(const Duration(seconds: 1));
}

void main() {
  final today = DateTime.now().toUtc();
  final yesterday = today.subtract(const Duration(days: 1));

  for (final mode in GamesListViewMode.values) {
    testWidgets('${mode.name} renders report cards grouped by day', (
      tester,
    ) async {
      final (repository, _) = await _pump(
        tester,
        viewMode: mode,
        pages: {
          null: ReportsPage(
            items: [
              _game('older', yesterday, rating: 2800),
              _game('weak', today, rating: 2500),
              _game('strong', today, rating: 2850),
            ],
          ),
        },
      );
      expect(repository.requested, [null]);
      expect(tester.takeException(), isNull);
      final cards =
          tester
              .widgetList<LiveDesktopGameCard>(find.byType(LiveDesktopGameCard))
              .toList();
      // Newest day first, strongest pairing first within the day.
      expect(cards.map((c) => c.game.gameId), ['strong', 'weak', 'older']);
      expect(cards.every((c) => !c.streamingEnabled), isTrue);
      expect(find.text('Today'), findsOneWidget);
      expect(find.text('Yesterday'), findsOneWidget);
      expect(find.text('2 reports'), findsOneWidget);
      expect(find.byType(DesktopGameCardsSliverFlow), findsNWidgets(2));
      if (mode == GamesListViewMode.gamesCard) {
        // Board cards are tall; the end of the list is built only near it.
        expect(find.text('No more reports'), findsOneWidget);
      }
      await _settle(tester);
    });
  }

  testWidgets('a day folds from its heading', (tester) async {
    await _pump(
      tester,
      pages: {
        null: ReportsPage(items: [_game('a', today), _game('b', yesterday)]),
      },
    );
    expect(find.byType(LiveDesktopGameCard), findsNWidgets(2));
    await tester.tap(find.text('Today'));
    await tester.pump();
    final cards = tester.widgetList<LiveDesktopGameCard>(
      find.byType(LiveDesktopGameCard),
    );
    expect(cards.map((c) => c.game.gameId), ['b']);
    await tester.tap(find.text('Today'));
    await tester.pump();
    expect(find.byType(LiveDesktopGameCard), findsNWidgets(2));
    await _settle(tester);
  });

  testWidgets('a report type reloads the list and shows its meaning', (
    tester,
  ) async {
    final (repository, container) = await _pump(
      tester,
      pages: {
        null: ReportsPage(items: [_game('any', today)]),
        ReportGameType.brilliant: ReportsPage(
          items: [_game('sac', today)],
          storyPlies: const {'sac': 21},
        ),
      },
    );
    expect(
      find.text('Every saved report, including unclassified games.'),
      findsOneWidget,
    );
    await tester.tap(find.text('Brilliant'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(container.read(reportsGameTypeProvider), ReportGameType.brilliant);
    expect(repository.requested.last, ReportGameType.brilliant);
    expect(find.text(ReportGameType.brilliant.description), findsOneWidget);
    final cards = tester.widgetList<LiveDesktopGameCard>(
      find.byType(LiveDesktopGameCard),
    );
    expect(cards.map((c) => c.game.gameId), ['sac']);
    expect(container.read(reportsPaginationProvider).storyPlies, {'sac': 21});

    // The active type pressed again goes back to All.
    await tester.tap(find.text('Brilliant'));
    await tester.pump();
    expect(container.read(reportsGameTypeProvider), isNull);
    await _settle(tester);
  });

  testWidgets('player search filters loaded reports and can be cleared', (
    tester,
  ) async {
    await _pump(
      tester,
      pages: {
        null: ReportsPage(items: [_game('one', today), _game('two', today)]),
      },
    );
    await tester.enterText(find.byType(EditableText), 'White two');
    await tester.pump();
    final cards = tester.widgetList<LiveDesktopGameCard>(
      find.byType(LiveDesktopGameCard),
    );
    expect(cards.map((c) => c.game.gameId), ['two']);

    await tester.enterText(find.byType(EditableText), 'nobody');
    await tester.pump();
    expect(find.text('No reports with "nobody"'), findsOneWidget);
    await tester.tap(find.text('Clear search'));
    await tester.pump();
    expect(find.byType(LiveDesktopGameCard), findsNWidgets(2));
    await _settle(tester);
  });

  testWidgets('a short list keeps loading pages until the end', (tester) async {
    const cursor = (lastMoveTime: '2026-12-06T10:00:00+00:00', gameId: 'a');
    final repository = _FakeReportsRepository({
        null: ReportsPage(items: [_game('a', today)], nextCursor: cursor),
      })
      ..laterPages = [
        ReportsPage(items: [_game('a', today), _game('b', yesterday)]),
      ];
    await tester.pumpWidget(const SizedBox.shrink());
    final (_, container) = await _pumpWith(tester, repository);
    await tester.pump(const Duration(milliseconds: 50));
    expect(repository.cursors, [null, cursor]);
    // The overlapping game is kept once.
    expect(
      container.read(reportsPaginationProvider).items.map((g) => g.gameId),
      ['a', 'b'],
    );
    expect(find.byType(LiveDesktopGameCard), findsNWidgets(2));
    expect(find.text('No more reports'), findsOneWidget);
    await _settle(tester);
  });

  testWidgets('an empty type says so', (tester) async {
    await _pump(tester, pages: const {});
    expect(find.text('No reports yet'), findsOneWidget);
    await _settle(tester);
  });
}
