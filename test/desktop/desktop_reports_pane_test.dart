import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forui/forui.dart' show FTheme, FThemes, FToaster;
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/events/phone_event_header.dart';
import 'package:chessever/desktop/panes/desktop_reports_pane.dart';
import 'package:chessever/desktop/reports/report_game_type.dart';
import 'package:chessever/desktop/reports/reports_providers.dart';
import 'package:chessever/desktop/reports/reports_repository.dart';
import 'package:chessever/desktop/shell/compact_web_layout.dart';
import 'package:chessever/desktop/widgets/collapsing_header.dart';
import 'package:chessever/desktop/widgets/desktop_game_card.dart';
import 'package:chessever/desktop/widgets/phone_discovery.dart';
import 'package:chessever/desktop/widgets/tournament_games_view.dart';
import 'package:chessever/providers/board_settings_provider_new.dart';
import 'package:chessever/providers/engine_settings_provider.dart';
import 'package:chessever/repository/supabase/game/game_stream_repository.dart';
import 'package:chessever/revenue_cat_service/subscribe_state.dart';
import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever/screens/tour_detail/games_tour/providers/games_list_view_mode_provider.dart';
import 'package:chessever/desktop/widgets/page_scaffold.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:chessever/utils/responsive_helper.dart';

import 'support/collections_fakes.dart';
import 'support/phone_screenshots.dart';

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

PlayerCard _player(String name, int rating, [String fed = 'NOR']) => PlayerCard(
  name: name,
  federation: fed,
  title: 'GM',
  rating: rating,
  countryCode: fed,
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
  Size? phoneSize,
}) async {
  tester.view.physicalSize = phoneSize ?? const Size(1440, 900);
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
        builder:
            phoneSize == null
                ? null
                : (_, child) => RepaintBoundary(
                  key: phoneShotKey,
                  child: FTheme(
                    data: FThemes.zinc.dark,
                    child: FToaster(child: child!),
                  ),
                ),
        theme:
            phoneSize == null
                ? null
                : ThemeData.dark().copyWith(
                  scaffoldBackgroundColor: Colors.black,
                ),
        home: Builder(
          builder: (context) {
            ResponsiveHelper.init(context);
            const pane = Scaffold(body: DesktopReportsPane(tabId: 'reports-1'));
            return phoneSize == null
                ? pane
                : const CompactWebLayout(enabled: true, child: pane);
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

/// The pane at [width] inside the shot boundary, compact below 600 px.
Future<ProviderContainer> _pumpGrid(
  WidgetTester tester,
  double width,
  Map<ReportGameType?, ReportsPage> pages,
) async {
  final phone = width < 600;
  tester.view.physicalSize = Size(width, phone ? 760 : 860);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        reportsRepositoryProvider.overrideWithValue(
          _FakeReportsRepository(pages),
        ),
        subscriptionProvider.overrideWith(
          (ref) => FakeSubscription(SubscriptionState()),
        ),
        gameStreamRepositoryProvider.overrideWithValue(_FakeGameStream()),
        boardSettingsProviderNew.overrideWith(
          () => _NoEvalBoardSettings(GamesListViewMode.chessBoardGrid),
        ),
        engineSettingsProviderNew.overrideWith(_NoGaugeEngineSettings.new),
      ],
      child: MaterialApp(
        theme: ThemeData.dark(),
        builder:
            (_, child) => RepaintBoundary(
              key: phoneShotKey,
              child: FTheme(
                data: FThemes.zinc.dark,
                child: FToaster(child: child!),
              ),
            ),
        home: Builder(
          builder: (context) {
            ResponsiveHelper.init(context);
            return Scaffold(
              backgroundColor: kBackgroundColor,
              body: CompactWebLayout(
                enabled: phone,
                child: const DesktopReportsPane(tabId: 'reports-1'),
              ),
            );
          },
        ),
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
  return ProviderScope.containerOf(
    tester.element(find.byType(DesktopReportsPane)),
  );
}

/// [capturePhoneShot] without its image precache, which waits on network
/// images a test never resolves.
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

Future<void> _settle(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump(const Duration(seconds: 1));
}

void main() {
  final today = DateTime.now().toUtc();
  final yesterday = today.subtract(const Duration(days: 1));
  group('Phone reports', () {
    final shots = Platform.environment['PHONE_SHOTS_DIR'];
    if (shots != null) setUpAll(loadPhoneFonts);
    final games = [
      _game('one', today).copyWith(
        whitePlayer: _player('Magnus Carlsen', 2831),
        blackPlayer: _player('Fabiano Caruana', 2792, 'USA'),
        eventName: 'Norway Chess',
        eco: 'C67',
        fen:
            'r1bq1rk1/ppp1bppp/2np1n2/4p3/B3P3/2P2N2/PP1P1PPP/RNBQR1K1 w - - 1 8',
      ),
      _game('two', today).copyWith(
        whitePlayer: _player('Gukesh Dommaraju', 2783, 'IND'),
        blackPlayer: _player('Hikaru Nakamura', 2802, 'USA'),
        gameStatus: GameStatus.draw,
        eventName: 'Norway Chess',
        eco: 'D37',
        fen:
            'r1bq1rk1/ppp1bppp/2n1pn2/3p4/2PP1B2/2N1PN2/PP3PPP/R2QKB1R w KQ - 5 7',
      ),
      _game('three', yesterday).copyWith(
        whitePlayer: _player('Judit Polgar', 2675, 'HUN'),
        blackPlayer: _player('Viswanathan Anand', 2751, 'IND'),
        gameStatus: GameStatus.blackWins,
        eventName: 'World Rapid Championship',
        eco: 'C44',
      ),
      _game('four', yesterday).copyWith(
        whitePlayer: _player('Hou Yifan', 2633, 'CHN'),
        blackPlayer: _player('Anna Muzychuk', 2549, 'UKR'),
        eventName: 'World Blitz Championship',
        eco: 'B90',
        fen: 'rnbqkb1r/1p2pppp/p2p1n2/8/3NP3/2N5/PPP2PPP/R1BQKB1R w KQkq - 0 6',
      ),
    ];
    for (final mode in GamesListViewMode.values) {
      testWidgets('${mode.name} uses the mobile layout for each date', (
        tester,
      ) async {
        await _pumpWith(
          tester,
          _FakeReportsRepository({null: ReportsPage(items: games)}),
          phoneSize: const Size(390, 800),
          viewMode: mode,
        );
        expect(find.byType(PhoneGameSliver), findsWidgets);
        expect(find.byType(PhoneGameViewButton), findsOneWidget);
        expect(find.text('2 reports'), findsNothing);
        final cards = find.byType(LiveDesktopGameCard);
        expect(
          tester.getTopLeft(cards.first).dy ==
              tester.getTopLeft(cards.at(1)).dy,
          mode == GamesListViewMode.chessBoardGrid,
        );
        if (mode == GamesListViewMode.gamesCard) {
          expect(find.text('C67'), findsOneWidget);
          expect(find.text('Norway Chess'), findsNWidgets(2));
        }
        if (shots != null) {
          await capturePhoneShot(tester, shots, 'reports-${mode.name}');
        }
        expect(tester.takeException(), isNull);
        await _settle(tester);
      });
    }

    testWidgets('narrow screen can filter by category and toggle back to all', (
      tester,
    ) async {
      final (repository, container) = await _pumpWith(
        tester,
        _FakeReportsRepository({
          null: ReportsPage(items: games),
          ReportGameType.brilliant: ReportsPage(items: [games.last]),
          ReportGameType.missedChance: ReportsPage(items: [games[1], games[2]]),
        }),
        phoneSize: const Size(320, 568),
      );
      await tester.ensureVisible(find.text('Brilliant'));
      await tester.tap(find.text('Brilliant'));
      await tester.pumpAndSettle();
      expect(repository.requested.last, ReportGameType.brilliant);
      expect(find.byType(LiveDesktopGameCard), findsOneWidget);
      if (shots != null) {
        tester.view.physicalSize = const Size(390, 800);
        await capturePhoneShot(tester, shots, 'reports-brilliant');
      }
      await tester.tap(find.text('Brilliant'));
      await tester.pumpAndSettle();
      expect(container.read(reportsGameTypeProvider), isNull);
      await tester.tap(find.text('Missed Chance'));
      await tester.pumpAndSettle();
      expect(repository.requested.last, ReportGameType.missedChance);
      expect(find.byType(LiveDesktopGameCard), findsNWidgets(2));
      if (shots != null) {
        await capturePhoneShot(tester, shots, 'reports-missed');
      }
      await _settle(tester);
    });

    testWidgets('search expands matching folds, then restores prior folds', (
      tester,
    ) async {
      await _pumpWith(
        tester,
        _FakeReportsRepository({null: ReportsPage(items: games)}),
        phoneSize: const Size(390, 800),
      );
      await tester.tap(find.text('Today'));
      await tester.pump();
      expect(find.byType(LiveDesktopGameCard), findsNWidgets(2));
      if (shots != null) {
        await capturePhoneShot(tester, shots, 'reports-folded');
      }
      await tester.tap(find.byKey(const ValueKey('event-search')));
      await tester.pump(const Duration(milliseconds: 240));
      await tester.enterText(find.byType(EditableText), 'Carlsen');
      await tester.pump();
      final match = tester.widget<LiveDesktopGameCard>(
        find.byType(LiveDesktopGameCard),
      );
      expect(match.game.gameId, 'one');
      if (shots != null) {
        await capturePhoneShot(tester, shots, 'reports-search');
      }
      await tester.enterText(find.byType(EditableText), 'nobody');
      await tester.pump();
      expect(find.text('No reports with "nobody"'), findsOneWidget);
      await tester.tap(
        find.byWidgetPredicate(
          (w) => w is PhoneEventButton && w.label == 'Close search',
        ),
      );
      await tester.pump();
      expect(find.byType(LiveDesktopGameCard), findsNWidgets(2));
      expect(find.byType(EditableText), findsNothing);
      await _settle(tester);
    });

    testWidgets('holding a date offers sharing without folding the day', (
      tester,
    ) async {
      await _pumpWith(
        tester,
        _FakeReportsRepository({null: ReportsPage(items: games)}),
        phoneSize: const Size(390, 800),
      );
      await tester.longPress(find.text('Today'));
      await tester.pumpAndSettle();
      expect(find.text('Share reports'), findsOneWidget);
      expect(find.text('Copy link'), findsOneWidget);
      expect(find.byType(LiveDesktopGameCard), findsNWidgets(4));
      if (shots != null) {
        await capturePhoneShot(tester, shots, 'reports-share');
      }
      final messenger = tester.binding.defaultBinaryMessenger;
      String? copied;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String;
        }
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
      );
      await tester.tap(find.text('Copy link'));
      await tester.pumpAndSettle();
      expect(find.text('Link copied to clipboard'), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      expect(
        copied,
        'https://chessever.com/app/reports/all?date=${today.toIso8601String().split('T').first}',
      );
      await _settle(tester);
    });

    testWidgets(
      'a linked category reveals its chip and can be shared on hold',
      (tester) async {
        final (_, container) = await _pumpWith(
          tester,
          _FakeReportsRepository({
            null: ReportsPage(items: games),
            ReportGameType.marathon: ReportsPage(items: [games.first]),
          }),
          phoneSize: const Size(320, 568),
        );
        container.read(reportsGameTypeProvider.notifier).state =
            ReportGameType.marathon;
        await tester.pumpAndSettle();
        final chip = find.text('Marathon');
        expect(chip.hitTestable(), findsOneWidget);
        await tester.longPress(chip);
        await tester.pumpAndSettle();
        expect(find.text('Share reports'), findsOneWidget);
        expect(
          container.read(reportsGameTypeProvider),
          ReportGameType.marathon,
        );
        await _settle(tester);
      },
    );

    testWidgets('pull to refresh works even on empty reports', (tester) async {
      final (repository, _) = await _pumpWith(
        tester,
        _FakeReportsRepository({}),
        phoneSize: const Size(320, 568),
      );
      expect(find.text('No reports yet'), findsOneWidget);
      repository.pages[null] = ReportsPage(items: games);
      await tester.dragFrom(const Offset(120, 140), const Offset(0, 320));
      await tester.pumpAndSettle();
      expect(repository.requested, [null, null]);
      expect(find.byType(LiveDesktopGameCard), findsNWidgets(4));
      await _settle(tester);
    });

    testWidgets('clear an empty linked day without losing its report type', (
      tester,
    ) async {
      final (repository, container) = await _pumpWith(
        tester,
        _FakeReportsRepository({}),
        phoneSize: const Size(320, 568),
      );
      container.read(reportsGameTypeProvider.notifier).state =
          ReportGameType.brilliant;
      container.read(reportsDateProvider.notifier).state = DateTime.utc(
        2026,
        1,
        9,
      );
      await tester.pumpAndSettle();
      expect(find.text('Jan 9, 2026'), findsOneWidget);
      expect(find.byType(LiveDesktopGameCard), findsNothing);
      repository.pages[ReportGameType.brilliant] = ReportsPage(
        items: [games.first],
      );
      await tester.tap(find.byKey(const ValueKey('reports_clear_date')));
      await tester.pumpAndSettle();
      expect(container.read(reportsDateProvider), isNull);
      expect(container.read(reportsGameTypeProvider), ReportGameType.brilliant);
      expect(find.text('Jan 9, 2026'), findsNothing);
      expect(find.byType(LiveDesktopGameCard), findsOneWidget);
      await _settle(tester);
    });
  });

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

  testWidgets('a report type reloads the list with no caption under the row', (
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
    await tester.tap(find.text('Brilliant'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(container.read(reportsGameTypeProvider), ReportGameType.brilliant);
    expect(repository.requested.last, ReportGameType.brilliant);
    expect(find.text(ReportGameType.brilliant.description), findsNothing);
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

  testWidgets('the report types fold into a bar while the list scrolls', (
    tester,
  ) async {
    final (_, container) = await _pump(
      tester,
      pages: {
        null: ReportsPage(
          items: [for (var i = 0; i < 40; i++) _game('g$i', today)],
        ),
      },
    );
    container.read(reportsDateProvider.notifier).state = DateTime.utc(
      today.year,
      today.month,
      today.day,
    );
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(CollapsingHeaderLayout), findsOneWidget);
    final chip = find.text(reportGameTypeLabel(ReportGameType.brilliant));
    final reveal = find.byKey(const ValueKey('collapsed-header-reveal'));
    expect(chip.hitTestable(), findsOneWidget);
    expect(reveal, findsNothing);

    final pointer = TestPointer(1, PointerDeviceKind.mouse);
    await tester.sendEventToBinding(pointer.hover(const Offset(720, 600)));
    Future<void> wheel(double dy) async {
      await tester.sendEventToBinding(pointer.scroll(Offset(0, dy)));
      // The wheel eases the list; the fold starts once it passes 24 px.
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 150));
      }
    }

    await wheel(500);
    // Folded: the bar names the type and keeps the pinned day and search.
    expect(chip.hitTestable(), findsNothing);
    expect(reveal.hitTestable(), findsOneWidget);
    expect(tester.getRect(reveal).bottom, lessThan(80));
    expect(
      find
          .descendant(
            of: find.byKey(const ValueKey('reports_collapsed_type')),
            matching: find.text('All'),
          )
          .hitTestable(),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('reports_clear_date_collapsed')).hitTestable(),
      findsOneWidget,
    );

    // Search drops the toolbar over the list with its field focused.
    await tester.tap(find.byKey(const ValueKey('collapsed-header-search')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 300));
    expect(chip.hitTestable(), findsOneWidget);
    expect(
      tester.widget<EditableText>(find.byType(EditableText)).focusNode.hasFocus,
      isTrue,
    );

    // Back at the top the toolbar opens in place.
    FocusManager.instance.primaryFocus?.unfocus();
    await wheel(-5000);
    await tester.pump(const Duration(milliseconds: 300));
    expect(chip.hitTestable(), findsOneWidget);
    expect(reveal, findsNothing);
    expect(tester.takeException(), isNull);
    await _settle(tester);
  });

  // Reports sits on the app's page grid: the app background, one
  // "Reports" title, the types under it and the cards on the title's edge.
  // `WAVE2_SHOTS_DIR=<dir>` writes the page at 1280, 768 and 375 px.
  group('page grid', () {
    final shots = Platform.environment['WAVE2_SHOTS_DIR'];
    final before = Platform.environment['WAVE2_BEFORE'] == '1';
    setUpAll(loadPhoneFonts);
    for (final width in const [1280.0, 1000.0, 768.0, 375.0]) {
      testWidgets('Reports sits on the page grid at ${width.toInt()}px', (
        tester,
      ) async {
        final phone = width < 600;
        final container = await _pumpGrid(tester, width, {
          null: ReportsPage(
            items: [
              for (var i = 0; i < 6; i++) _game('t$i', today),
              for (var i = 0; i < 6; i++) _game('y$i', yesterday),
            ],
          ),
        });
        container.read(reportsDateProvider.notifier).state = DateTime.utc(
          today.year,
          today.month,
          today.day,
        );
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pump(const Duration(milliseconds: 300));
        final name = '${width.toInt()}';
        if (shots != null) await _shot(tester, '$shots/reports', name);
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
            final title = tester.getRect(find.text('Reports').first);
            final card = tester.getRect(find.byType(LiveDesktopGameCard).first);
            final pinned = tester.getRect(
              find.byKey(const ValueKey('reports_clear_date')),
            );
            expect(title.left, closeTo(inset, 0.5));
            expect(card.left, closeTo(inset, 0.5));
            expect(pinned.left, closeTo(inset, 0.5));
            // The pinned day sits in the body, under the header's types.
            final brilliant = tester.getRect(
              find.text(reportGameTypeLabel(ReportGameType.brilliant)),
            );
            expect(pinned.top, greaterThan(brilliant.bottom));
          }
        }
        await _settle(tester);
      });
    }
  });

  testWidgets('an empty type says so', (tester) async {
    await _pump(tester, pages: const {});
    expect(find.text('No reports yet'), findsOneWidget);
    await _settle(tester);
  });
}
