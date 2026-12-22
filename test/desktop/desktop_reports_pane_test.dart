import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:chessever/desktop/widgets/reports_filter_dialog.dart';
import 'package:chessever/repository/gamebase/gamebase_repository.dart';
import 'package:chessever/repository/supabase/group_broadcast/group_broadcast.dart';
import 'package:chessever/repository/supabase/group_broadcast/group_tour_repository.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forui/forui.dart' show FTheme, FThemes, FToaster;
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/events/phone_event_header.dart';
import 'package:chessever/desktop/panes/desktop_reports_pane.dart';
import 'package:chessever/desktop/reports/report_game_type.dart';
import 'package:chessever/desktop/reports/reports_name_lookup.dart';
import 'package:chessever/desktop/reports/reports_providers.dart';
import 'package:chessever/desktop/reports/reports_query.dart';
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
  _FakeReportsRepository(this.pages, {this.legacyFallback = false})
    : super(client: () => throw UnimplementedError('no network in tests'));

  /// Pages by type (or queryKey); a missing key answers an empty last page.
  final Map<Object?, ReportsPage> pages;
  final bool legacyFallback;
  final List<ReportsQuery> requested = [];
  final List<ReportsCursor?> cursors = [];

  /// Pages answered after a cursor, in order.
  List<ReportsPage> laterPages = const [];

  Object? _key(ReportsQuery query) {
    final onlyType =
        query.q.isEmpty &&
        query.types.length <= 1 &&
        // One type is a tab, not a filter.
        query.activeFilterCount == 0;
    if (onlyType) {
      if (query.types.isEmpty) return null;
      return ReportGameType.fromKey(query.types.single);
    }
    return query.queryKey;
  }

  @override
  ReportsPageRequest requestPage({
    required ReportsQuery query,
    int pageSize = kReportsPageSize,
    ReportsCursor? after,
  }) {
    return ReportsPageRequest(future: _answer(query, after), cancel: () {});
  }

  Future<ReportsPage> _answer(ReportsQuery query, ReportsCursor? after) async {
    requested.add(query);
    cursors.add(after);
    if (after != null) {
      return laterPages[cursors.whereType<Object>().length - 1];
    }
    final page = pages[_key(query)] ?? const ReportsPage(items: []);
    return legacyFallback
        ? ReportsPage(
          items: page.items,
          nextCursor: page.nextCursor,
          storyPlies: page.storyPlies,
          storyTypes: page.storyTypes,
          legacyFallback: true,
        )
        : page;
  }
}

class _UnavailableSearchRepository extends _FakeReportsRepository {
  _UnavailableSearchRepository(super.pages);

  @override
  ReportsPageRequest requestPage({
    required ReportsQuery query,
    int pageSize = kReportsPageSize,
    ReportsCursor? after,
  }) {
    if (query.isDefault) {
      return super.requestPage(query: query, pageSize: pageSize, after: after);
    }
    return ReportsPageRequest(
      future: Future<ReportsPage>.error(const ReportSearchUnavailable()),
      cancel: () {},
    );
  }
}

/// Holds chosen first pages until the test answers them, and fails chosen
/// requests.
class _ScriptedReportsRepository extends _FakeReportsRepository {
  _ScriptedReportsRepository(super.pages);

  /// First pages by queryKey, answered when the test completes them.
  final Map<String, Completer<ReportsPage>> gates = {};

  /// The error a request fails with, or null to answer it.
  Object? Function(ReportsQuery query, ReportsCursor? after)? failWith;

  @override
  ReportsPageRequest requestPage({
    required ReportsQuery query,
    int pageSize = kReportsPageSize,
    ReportsCursor? after,
  }) {
    final error = failWith?.call(query, after);
    if (error != null) {
      requested.add(query);
      cursors.add(after);
      return ReportsPageRequest(
        future: Future<ReportsPage>.error(error),
        cancel: () {},
      );
    }
    final gate = gates[query.queryKey];
    if (gate != null && after == null) {
      requested.add(query);
      cursors.add(after);
      return ReportsPageRequest(future: gate.future, cancel: () {});
    }
    return super.requestPage(query: query, pageSize: pageSize, after: after);
  }
}

class _FakeNameLookup implements ReportsNameLookup {
  _FakeNameLookup({
    this.events = const [],
    this.tours = const {},
    this.eventLabel,
  });

  final List<ReportsEventOption> events;
  final Map<String, List<String>> tours;
  final String? eventLabel;

  /// When set, an event's tours wait for it.
  Completer<List<String>>? toursGate;

  /// When set, player lookups wait for it.
  Completer<String?>? playerGate;
  final List<int> playerCalls = [];
  final List<List<String>> eventCalls = [];

  @override
  Future<String?> playerName(int fideId) async {
    playerCalls.add(fideId);
    final gate = playerGate;
    if (gate != null) return gate.future;
    return null;
  }

  @override
  Future<List<ReportsEventOption>> searchEvents(String query) async => [
    for (final event in events)
      if (event.name.toLowerCase().contains(query.toLowerCase())) event,
  ];

  @override
  Future<List<String>> tourIdsForEvent(String eventId) async =>
      toursGate?.future ?? tours[eventId] ?? const [];

  @override
  Future<String?> eventName(List<String> tourIds) async {
    eventCalls.add(tourIds);
    return eventLabel;
  }
}

/// Every event search fails, as the real one does without a connection.
class _OfflineEvents implements GroupBroadcastRepository {
  @override
  Future<List<GroupBroadcast>> searchGroupBroadcastsFromSupabase(
    String query, {
    bool throwOnError = false,
  }) async => throwOnError ? throw StateError('offline') : const [];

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
  required Map<Object?, ReportsPage> pages,
  GamesListViewMode viewMode = GamesListViewMode.gamesCard,
}) async {
  return _pumpWith(tester, _FakeReportsRepository(pages), viewMode: viewMode);
}

Future<(_FakeReportsRepository, ProviderContainer)> _pumpWith(
  WidgetTester tester,
  _FakeReportsRepository repository, {
  GamesListViewMode viewMode = GamesListViewMode.gamesCard,
  Size? phoneSize,
  ReportsNameLookup? names,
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
        if (names != null) reportsNameLookupProvider.overrideWithValue(names),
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
  Map<Object?, ReportsPage> pages,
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
      expect(repository.requested.last.types, ['brilliant']);
      expect(find.byType(LiveDesktopGameCard), findsOneWidget);
      if (shots != null) {
        tester.view.physicalSize = const Size(390, 800);
        await capturePhoneShot(tester, shots, 'reports-brilliant');
      }
      await tester.tap(find.text('Brilliant'));
      await tester.pumpAndSettle();
      expect(container.read(reportsQueryProvider).types, isEmpty);
      await tester.tap(find.text('Missed Chance'));
      await tester.pumpAndSettle();
      expect(repository.requested.last.types, ['missed_chance']);
      expect(find.byType(LiveDesktopGameCard), findsNWidgets(2));
      if (shots != null) {
        await capturePhoneShot(tester, shots, 'reports-missed');
      }
      await _settle(tester);
    });

    testWidgets('search asks the server and restores prior folds on close', (
      tester,
    ) async {
      final carlsen = ReportsQuery(q: 'Carlsen');
      final nobody = ReportsQuery(q: 'nobody');
      await _pumpWith(
        tester,
        _FakeReportsRepository({
          null: ReportsPage(items: games),
          carlsen.queryKey: ReportsPage(items: [games.first]),
          nobody.queryKey: const ReportsPage(items: []),
        }),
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
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pump();
      final match = tester.widget<LiveDesktopGameCard>(
        find.byType(LiveDesktopGameCard),
      );
      expect(match.game.gameId, 'one');
      if (shots != null) {
        await capturePhoneShot(tester, shots, 'reports-search');
      }
      await tester.enterText(find.byType(EditableText), 'nobody');
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pump();
      expect(find.text('No reports with "nobody"'), findsOneWidget);
      await tester.tap(
        find.byWidgetPredicate(
          (w) => w is PhoneEventButton && w.label == 'Close search',
        ),
      );
      await tester.pump();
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
        container.read(reportsQueryProvider.notifier).state = ReportsQuery(
          types: const ['marathon'],
        );
        await tester.pumpAndSettle();
        final chip = find.text('Marathon');
        expect(chip.hitTestable(), findsOneWidget);
        await tester.longPress(chip);
        await tester.pumpAndSettle();
        expect(find.text('Share reports'), findsOneWidget);
        expect(container.read(reportsQueryProvider).types, ['marathon']);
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
      expect(repository.requested, hasLength(2));
      expect(repository.requested.every((q) => q.isDefault), isTrue);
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
      container.read(reportsQueryProvider.notifier).state = ReportsQuery(
        types: const ['brilliant'],
        dateFrom: DateTime.utc(2026, 1, 9),
        dateTo: DateTime.utc(2026, 1, 9),
      );
      await tester.pumpAndSettle();
      expect(find.text('Jan 9, 2026'), findsOneWidget);
      expect(find.byType(LiveDesktopGameCard), findsNothing);
      repository.pages[ReportGameType.brilliant] = ReportsPage(
        items: [games.first],
      );
      await tester.tap(find.byKey(const ValueKey('reports_filter_chip_date')));
      await tester.pumpAndSettle();
      expect(container.read(reportsQueryProvider).dateFrom, isNull);
      expect(container.read(reportsQueryProvider).types, ['brilliant']);
      expect(find.text('Jan 9, 2026'), findsNothing);
      expect(find.byType(LiveDesktopGameCard), findsOneWidget);
      await _settle(tester);
    });

    testWidgets('Clear all keeps the chosen category chip', (tester) async {
      final (_, container) = await _pumpWith(
        tester,
        _FakeReportsRepository({}),
        phoneSize: const Size(390, 800),
      );
      container.read(reportsQueryProvider.notifier).state = ReportsQuery(
        types: const ['brilliant'],
        timeControls: const ['blitz'],
        dateFrom: DateTime.utc(2026, 1, 9),
        dateTo: DateTime.utc(2026, 1, 9),
      );
      await tester.pumpAndSettle();
      final clearAll = find.byKey(const ValueKey('reports_clear_all_filters'));
      await tester.ensureVisible(clearAll);
      await tester.pumpAndSettle();
      await tester.tap(clearAll);
      await tester.pumpAndSettle();
      expect(
        container.read(reportsQueryProvider),
        ReportsQuery(types: const ['brilliant']),
      );
      expect(find.text('No Brilliant reports yet'), findsOneWidget);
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
      expect(repository.requested, hasLength(1));
      expect(repository.requested.single.isDefault, isTrue);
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
    expect(container.read(reportsQueryProvider).types, ['brilliant']);
    expect(repository.requested.last.types, ['brilliant']);
    expect(find.text(ReportGameType.brilliant.description), findsNothing);
    final cards = tester.widgetList<LiveDesktopGameCard>(
      find.byType(LiveDesktopGameCard),
    );
    expect(cards.map((c) => c.game.gameId), ['sac']);
    expect(container.read(reportsPaginationProvider).storyPlies, {'sac': 21});

    // The active type pressed again goes back to All.
    await tester.tap(find.text('Brilliant'));
    await tester.pump();
    expect(container.read(reportsQueryProvider).types, isEmpty);
    await _settle(tester);
  });

  testWidgets('search asks the server after the debounce and can be cleared', (
    tester,
  ) async {
    final whiteTwo = ReportsQuery(q: 'White two');
    final nobody = ReportsQuery(q: 'nobody');
    final (repository, container) = await _pump(
      tester,
      pages: {
        null: ReportsPage(items: [_game('one', today), _game('two', today)]),
        whiteTwo.queryKey: ReportsPage(items: [_game('two', today)]),
        nobody.queryKey: const ReportsPage(items: []),
      },
    );
    await tester.enterText(find.byType(EditableText), 'White two');
    await tester.pump(const Duration(milliseconds: 100));
    expect(container.read(reportsQueryProvider).q, isEmpty);
    await tester.pump(const Duration(milliseconds: 250));
    await tester.pump();
    expect(container.read(reportsQueryProvider).q, 'White two');
    expect(repository.requested.last.q, 'White two');
    final cards = tester.widgetList<LiveDesktopGameCard>(
      find.byType(LiveDesktopGameCard),
    );
    expect(cards.map((c) => c.game.gameId), ['two']);

    await tester.enterText(find.byType(EditableText), 'nobody');
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pump();
    expect(find.text('No reports with "nobody"'), findsOneWidget);
    await tester.tap(find.text('Clear search'));
    await tester.pump();
    await tester.pump();
    expect(container.read(reportsQueryProvider).q, isEmpty);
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
    final dayQuery = ReportsQuery(
      dateFrom: DateTime.utc(today.year, today.month, today.day),
      dateTo: DateTime.utc(today.year, today.month, today.day),
    );
    final (_, container) = await _pump(
      tester,
      pages: {
        dayQuery.queryKey: ReportsPage(
          items: [for (var i = 0; i < 40; i++) _game('g$i', today)],
        ),
      },
    );
    container.read(reportsQueryProvider.notifier).state = dayQuery;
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
      find
          .byKey(const ValueKey('reports_clear_filters_collapsed'))
          .hitTestable(),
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
        final dayQuery = ReportsQuery(
          dateFrom: DateTime.utc(today.year, today.month, today.day),
          dateTo: DateTime.utc(today.year, today.month, today.day),
        );
        final container = await _pumpGrid(tester, width, {
          dayQuery.queryKey: ReportsPage(
            items: [
              for (var i = 0; i < 6; i++) _game('t$i', today),
              for (var i = 0; i < 6; i++) _game('y$i', yesterday),
            ],
          ),
        });
        container.read(reportsQueryProvider.notifier).state = dayQuery;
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
              find.byKey(const ValueKey('reports_filter_chip_date')),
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

  testWidgets('the filter dialog applies types and filters as one query', (
    tester,
  ) async {
    final query = ReportsQuery(
      types: const ['brilliant', 'comeback'],
      timeControls: const ['blitz'],
    );
    final (repository, container) = await _pump(
      tester,
      pages: {query.queryKey: const ReportsPage(items: [])},
    );
    await tester.tap(find.text('Filters'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey('reports_filter_type_brilliant')),
    );
    await tester.tap(
      find.byKey(const ValueKey('reports_filter_type_comeback')),
    );
    await tester.ensureVisible(find.text('Blitz'));
    await tester.tap(find.text('Blitz'));
    await tester.tap(find.text('Apply'));
    await tester.pumpAndSettle();
    expect(container.read(reportsQueryProvider).types, [
      'brilliant',
      'comeback',
    ]);
    expect(container.read(reportsQueryProvider).timeControls, ['blitz']);
    expect(repository.requested.last.types, ['brilliant', 'comeback']);
    expect(find.text('No reports match these filters'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('reports_filter_chip_types')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('reports_filter_chip_tc')),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const ValueKey('reports_filter_chip_tc')));
    await tester.pumpAndSettle();
    expect(container.read(reportsQueryProvider).timeControls, isEmpty);
    expect(container.read(reportsQueryProvider).types, [
      'brilliant',
      'comeback',
    ]);
    await _settle(tester);
  });

  testWidgets('a backend without the RPC says search is unavailable', (
    tester,
  ) async {
    final repository = _FakeReportsRepository({
      null: ReportsPage(items: [_game('one', today)]),
    }, legacyFallback: true);
    await _pumpWith(tester, repository);
    expect(
      find.byKey(const ValueKey('reports_search_unavailable')),
      findsOneWidget,
    );
    expect(find.byType(LiveDesktopGameCard), findsOneWidget);
    // The filter button is disabled, so no dialog opens.
    await tester.tap(find.text('Filters'));
    await tester.pumpAndSettle();
    expect(find.text('REPORT TYPES'), findsNothing);
    await _settle(tester);
  });

  testWidgets('a filtered query on a backend without the RPC asks to clear', (
    tester,
  ) async {
    final repository = _UnavailableSearchRepository({
      null: ReportsPage(items: [_game('one', today)]),
    });
    await _pumpWith(tester, repository);
    await tester.enterText(find.byType(EditableText), 'carlsen');
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pump();
    expect(find.text("Search isn't available right now"), findsOneWidget);
    expect(find.text('Clear search and filters'), findsOneWidget);
    await tester.tap(find.text('Clear search and filters'));
    await tester.pump();
    await tester.pump();
    expect(find.byType(LiveDesktopGameCard), findsOneWidget);
    await _settle(tester);
  });

  group('Reports search and filter audit', () {
    Finder dialogField(String key) => find.descendant(
      of: find.byKey(ValueKey(key)),
      matching: find.byType(EditableText),
    );

    testWidgets('Clear all keeps a single report type and drops several', (
      tester,
    ) async {
      final (_, container) = await _pump(tester, pages: const {});
      container.read(reportsQueryProvider.notifier).state = ReportsQuery(
        types: const ['brilliant'],
        timeControls: const ['blitz'],
        feds: const ['NOR'],
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('reports_clear_all_filters')));
      await tester.pumpAndSettle();
      expect(
        container.read(reportsQueryProvider),
        ReportsQuery(types: const ['brilliant']),
      );
      // One type is a tab: the empty list names it.
      expect(find.text('No Brilliant reports yet'), findsOneWidget);

      container.read(reportsQueryProvider.notifier).state = ReportsQuery(
        types: const ['brilliant', 'comeback'],
        timeControls: const ['blitz'],
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('reports_clear_all_filters')));
      await tester.pumpAndSettle();
      expect(container.read(reportsQueryProvider), ReportsQuery.empty);
      await _settle(tester);
    });

    testWidgets("the dialog's Clear all keeps the search and the type tab", (
      tester,
    ) async {
      final (_, container) = await _pump(tester, pages: const {});
      container.read(reportsQueryProvider.notifier).state = ReportsQuery(
        q: 'carlsen',
        types: const ['brilliant'],
        timeControls: const ['blitz'],
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Filters'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Clear all'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Apply'));
      await tester.pumpAndSettle();
      expect(
        container.read(reportsQueryProvider),
        ReportsQuery(q: 'carlsen', types: const ['brilliant']),
      );
      await _settle(tester);
    });

    testWidgets('the active filters stay while an empty list loads', (
      tester,
    ) async {
      final repository = _ScriptedReportsRepository({});
      final filtered = ReportsQuery(
        timeControls: const ['blitz'],
        feds: const ['NOR'],
      );
      repository.gates[filtered.queryKey] = Completer<ReportsPage>();
      final (_, container) = await _pumpWith(tester, repository);
      container.read(reportsQueryProvider.notifier).state = filtered;
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(container.read(reportsPaginationProvider).isLoading, isTrue);
      expect(find.byKey(const ValueKey('reports_filter_chip_tc')), findsOne);
      expect(find.byKey(const ValueKey('reports_filter_chip_fed')), findsOne);
      expect(
        find.byKey(const ValueKey('reports_clear_all_filters')),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const ValueKey('reports_clear_all_filters')));
      await tester.pump();
      expect(container.read(reportsQueryProvider), ReportsQuery.empty);
      await _settle(tester);
    });

    testWidgets('a search that is off cannot be focused or typed into', (
      tester,
    ) async {
      final repository = _FakeReportsRepository({
        null: ReportsPage(items: [_game('one', today)]),
      }, legacyFallback: true);
      final (_, container) = await _pumpWith(tester, repository);
      final field = tester.widget<EditableText>(find.byType(EditableText));
      field.focusNode.requestFocus();
      await tester.pump();
      expect(field.focusNode.hasFocus, isFalse);
      await tester.tap(find.byType(EditableText), warnIfMissed: false);
      await tester.pump();
      expect(field.focusNode.hasFocus, isFalse);
      expect(container.read(reportsQueryProvider).q, isEmpty);
      expect(repository.requested, hasLength(1));
      await _settle(tester);
    });

    testWidgets('federation and title codes are checked before Apply', (
      tester,
    ) async {
      final (_, container) = await _pump(tester, pages: const {});
      await tester.tap(find.text('Filters'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(dialogField('reports_filter_fed'));
      await tester.enterText(dialogField('reports_filter_fed'), 'NORWAY, US');
      await tester.enterText(dialogField('reports_filter_title'), 'GM1');
      await tester.pump();
      await tester.tap(find.text('Apply'));
      await tester.pumpAndSettle();
      // Still open, each field saying what is wrong.
      expect(find.text('REPORT TYPES'), findsOneWidget);
      expect(
        find.text('Use three-letter federation codes, e.g. NOR, USA'),
        findsOneWidget,
      );
      expect(
        find.text('Use titles of letters only, e.g. GM, WIM'),
        findsOneWidget,
      );
      expect(container.read(reportsQueryProvider), ReportsQuery.empty);

      // Commas and spaces both split.
      await tester.enterText(dialogField('reports_filter_fed'), 'nor usa,ind');
      await tester.enterText(dialogField('reports_filter_title'), 'gm wgm');
      await tester.pump();
      await tester.tap(find.text('Apply'));
      await tester.pumpAndSettle();
      expect(find.text('REPORT TYPES'), findsNothing);
      expect(container.read(reportsQueryProvider).feds, ['IND', 'NOR', 'USA']);
      expect(container.read(reportsQueryProvider).titles, ['GM', 'WGM']);
      await _settle(tester);
    });

    testWidgets('a linked player is named once without reloading the list', (
      tester,
    ) async {
      final names = _FakeNameLookup()..playerGate = Completer<String?>();
      final linked = ReportsQuery(fideId: 1503014);
      final repository = _FakeReportsRepository({
        linked.queryKey: ReportsPage(items: [_game('a', today)]),
      });
      final (_, container) = await _pumpWith(tester, repository, names: names);
      container.read(reportsQueryProvider.notifier).state = linked;
      await tester.pumpAndSettle();
      expect(find.text('Player 1503014'), findsOneWidget);
      final requests = repository.requested.length;

      names.playerGate!.complete('Carlsen, Magnus');
      await tester.pumpAndSettle();
      expect(
        container.read(reportsQueryProvider).playerName,
        'Carlsen, Magnus',
      );
      expect(find.text('Player: Carlsen, Magnus'), findsOneWidget);
      expect(names.playerCalls, [1503014]);
      expect(repository.requested, hasLength(requests));
      expect(find.byType(LiveDesktopGameCard), findsOneWidget);
      await _settle(tester);
    });

    testWidgets('a player Gamebase cannot name is named by a loaded game', (
      tester,
    ) async {
      final names = _FakeNameLookup();
      final linked = ReportsQuery(fideId: 1503014);
      final game = _game('a', today).copyWith(
        whitePlayer: PlayerCard(
          name: 'Magnus Carlsen',
          federation: 'NOR',
          title: 'GM',
          rating: 2831,
          countryCode: 'NOR',
          fideId: 1503014,
          team: null,
        ),
      );
      final repository = _FakeReportsRepository({
        linked.queryKey: ReportsPage(items: [game]),
      });
      final (_, container) = await _pumpWith(tester, repository, names: names);
      container.read(reportsQueryProvider.notifier).state = linked;
      await tester.pumpAndSettle();
      expect(container.read(reportsQueryProvider).playerName, 'Magnus Carlsen');
      expect(find.text('Player: Magnus Carlsen'), findsOneWidget);
      expect(names.playerCalls, [1503014]);
      await _settle(tester);
    });

    testWidgets('the event picker filters by every tour of the event', (
      tester,
    ) async {
      final names = _FakeNameLookup(
        events: const [
          ReportsEventOption(id: 'gb1', name: 'Norway Chess 2026'),
          ReportsEventOption(id: 'gb2', name: 'Tata Steel 2026'),
        ],
        tours: const {
          'gb1': ['tourB', 'tourA'],
        },
      );
      final (repository, container) = await _pumpWith(
        tester,
        _FakeReportsRepository({}),
        names: names,
      );
      await tester.tap(find.text('Filters'));
      await tester.pumpAndSettle();
      final search = dialogField('reports_filter_event_search');
      await tester.ensureVisible(search);
      await tester.enterText(search, 'norway');
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();
      expect(find.text('Tata Steel 2026'), findsNothing);
      await tester.ensureVisible(
        find.byKey(const ValueKey('reports_filter_event_gb1')),
      );
      await tester.tap(find.byKey(const ValueKey('reports_filter_event_gb1')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('reports_filter_event_selected')),
        findsOneWidget,
      );
      await tester.tap(find.text('Apply'));
      await tester.pumpAndSettle();
      final query = container.read(reportsQueryProvider);
      expect(query.tourIds, ['tourA', 'tourB']);
      expect(query.eventName, 'Norway Chess 2026');
      expect(repository.requested.last.tourIds, ['tourA', 'tourB']);
      expect(find.text('Event: Norway Chess 2026'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('reports_filter_chip_event')));
      await tester.pumpAndSettle();
      expect(container.read(reportsQueryProvider).tourIds, isEmpty);
      expect(container.read(reportsQueryProvider).eventName, isNull);
      await _settle(tester);
    });

    testWidgets('a failed event search does not say there are no events', (
      tester,
    ) async {
      await _pumpWith(
        tester,
        _FakeReportsRepository({}),
        names: RepositoryReportsNameLookup(
          gamebase: GamebaseRepository(Dio(), baseUrl: 'http://example.test'),
          events: _OfflineEvents(),
        ),
      );
      await tester.tap(find.text('Filters'));
      await tester.pumpAndSettle();
      final search = dialogField('reports_filter_event_search');
      await tester.ensureVisible(search);
      await tester.enterText(search, 'norway');
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();
      expect(find.text('No events found'), findsNothing);
      expect(find.text('Event search is unavailable'), findsOneWidget);
      await _settle(tester);
    });

    for (final fails in [false, true]) {
      testWidgets('Apply waits for a picked event (fails: $fails)', (
        tester,
      ) async {
        final names = _FakeNameLookup(
          events: const [
            ReportsEventOption(id: 'gb1', name: 'Norway Chess 2026'),
          ],
        )..toursGate = Completer<List<String>>();
        final (_, container) = await _pumpWith(
          tester,
          _FakeReportsRepository({}),
          names: names,
        );
        await tester.tap(find.text('Filters'));
        await tester.pumpAndSettle();
        final search = dialogField('reports_filter_event_search');
        await tester.ensureVisible(search);
        await tester.enterText(search, 'norway');
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pump();
        final option = find.byKey(const ValueKey('reports_filter_event_gb1'));
        await tester.ensureVisible(option);
        await tester.tap(option);
        await tester.pump(const Duration(milliseconds: 250));
        await tester.tap(find.text('Apply'));
        await tester.pump(const Duration(milliseconds: 250));
        // Still open: closing now would drop the event.
        expect(find.byType(ReportsFilterForm), findsOneWidget);
        expect(find.text('Loading event…'), findsOneWidget);
        if (fails) {
          names.toursGate!.completeError(StateError('offline'));
        } else {
          names.toursGate!.complete(['tourA']);
        }
        await tester.pumpAndSettle();
        if (fails) {
          expect(find.byType(ReportsFilterForm), findsOneWidget);
          expect(find.text("Couldn't load this event"), findsOneWidget);
          expect(find.text('Apply'), findsOneWidget);
        } else {
          expect(find.byType(ReportsFilterForm), findsNothing);
          expect(container.read(reportsQueryProvider).tourIds, ['tourA']);
          expect(
            container.read(reportsQueryProvider).eventName,
            'Norway Chess 2026',
          );
        }
        await _settle(tester);
      });
    }

    testWidgets('a linked event is named from its tours', (tester) async {
      final names = _FakeNameLookup(eventLabel: 'Norway Chess 2026');
      final (_, container) = await _pumpWith(
        tester,
        _FakeReportsRepository({}),
        names: names,
      );
      container.read(reportsQueryProvider.notifier).state = parseReportsQuery(
        Uri.parse('/app/reports/all?event=tourB,tourA'),
      );
      await tester.pumpAndSettle();
      expect(
        container.read(reportsQueryProvider).eventName,
        'Norway Chess 2026',
      );
      expect(find.text('Event: Norway Chess 2026'), findsOneWidget);
      expect(names.eventCalls, [
        ['tourA', 'tourB'],
      ]);
      await _settle(tester);
    });

    testWidgets('a refused search offers to clear it instead of Retry', (
      tester,
    ) async {
      final repository = _ScriptedReportsRepository({
        null: ReportsPage(items: [_game('one', today)]),
      });
      repository.failWith =
          (query, _) =>
              query.q.isEmpty
                  ? null
                  : const ReportsRequestException(
                    "This search can't be run. Shorten it or change the filters.",
                    retryable: false,
                  );
      final (_, container) = await _pumpWith(tester, repository);
      await tester.enterText(find.byType(EditableText), 'x' * 40);
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();
      expect(
        find.text(
          "This search can't be run. Shorten it or change the filters.",
        ),
        findsOneWidget,
      );
      expect(find.text('Retry'), findsNothing);
      await tester.tap(find.text('Clear search and filters'));
      await tester.pumpAndSettle();
      expect(container.read(reportsQueryProvider), ReportsQuery.empty);
      expect(find.byType(LiveDesktopGameCard), findsOneWidget);
      await _settle(tester);
    });

    testWidgets('a refused next page offers to clear instead of Retry', (
      tester,
    ) async {
      const cursor = (lastMoveTime: '2026-12-06T10:00:00+00:00', gameId: 'a');
      final filtered = ReportsQuery(timeControls: const ['blitz']);
      final repository = _ScriptedReportsRepository({
        filtered.queryKey: ReportsPage(
          items: [_game('a', today)],
          nextCursor: cursor,
        ),
      });
      repository.failWith =
          (query, after) =>
              after == null
                  ? null
                  : const ReportsRequestException(
                    "This search can't be run. Shorten it or change the filters.",
                    retryable: false,
                  );
      final (_, container) = await _pumpWith(tester, repository);
      container.read(reportsQueryProvider.notifier).state = filtered;
      await tester.pumpAndSettle();
      expect(find.byType(LiveDesktopGameCard), findsOneWidget);
      expect(
        find.text(
          "This search can't be run. Shorten it or change the filters.",
        ),
        findsOneWidget,
      );
      expect(find.text('Retry'), findsNothing);
      expect(find.text('Clear search and filters'), findsOneWidget);
      await _settle(tester);
    });

    testWidgets('rating bounds typed digit by digit apply as typed', (
      tester,
    ) async {
      final (_, container) = await _pump(tester, pages: const {});
      await tester.tap(find.text('Filters'));
      await tester.pumpAndSettle();
      final min = dialogField('reports_filter_rating_min');
      final max = dialogField('reports_filter_rating_max');
      await tester.ensureVisible(min);
      // Each keystroke is its own edit, as a reader types.
      for (final text in ['2', '25', '250', '2500']) {
        await tester.enterText(min, text);
        await tester.pump();
      }
      for (final text in ['2', '27', '270', '2700']) {
        await tester.enterText(max, text);
        await tester.pump();
      }
      expect(
        tester.widget<EditableText>(min).controller.text,
        '2500',
        reason: 'a partial Max never rewrites Min',
      );
      await tester.tap(find.text('Apply'));
      await tester.pumpAndSettle();
      final applied = container.read(reportsQueryProvider);
      expect(applied.ratingMin, 2500);
      expect(applied.ratingMax, 2700);
      expect(
        find.byKey(const ValueKey('reports_filter_chip_rating')),
        findsOne,
      );

      // Whole numbers the wrong way round are put in order on Apply.
      await tester.tap(find.text('Filters'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(min);
      await tester.enterText(min, '2700');
      await tester.enterText(max, '2500');
      await tester.pump();
      await tester.tap(find.text('Apply'));
      await tester.pumpAndSettle();
      expect(container.read(reportsQueryProvider).ratingMin, 2500);
      expect(container.read(reportsQueryProvider).ratingMax, 2700);
      await _settle(tester);
    });

    testWidgets('moving a date range applies both dates as typed', (
      tester,
    ) async {
      final (_, container) = await _pump(tester, pages: const {});
      final from = dialogField('reports_filter_date_from');
      final to = dialogField('reports_filter_date_to');
      Future<void> move(
        (String, String) old,
        List<(Finder, String)> edits,
      ) async {
        container.read(reportsQueryProvider.notifier).state = ReportsQuery(
          dateFrom: DateTime.utc(2026, 12, int.parse(old.$1)),
          dateTo: DateTime.utc(2026, 12, int.parse(old.$2)),
        );
        await tester.pump();
        await tester.tap(find.text('Filters'));
        await tester.pumpAndSettle();
        await tester.ensureVisible(to);
        for (final (field, text) in edits) {
          await tester.enterText(field, text);
          await tester.pump();
        }
        await tester.tap(find.text('Apply'));
        await tester.pumpAndSettle();
      }

      // Later, From first: the new From is past the old To.
      await move(('01', '01'), [(from, '2026-12-05'), (to, '2026-12-10')]);
      var applied = container.read(reportsQueryProvider);
      expect(applied.dateFrom, DateTime.utc(2026, 12, 5));
      expect(applied.dateTo, DateTime.utc(2026, 12, 10));

      // Earlier, To first: the new To is before the old From.
      await move(('20', '25'), [(to, '2026-12-10'), (from, '2026-12-05')]);
      applied = container.read(reportsQueryProvider);
      expect(applied.dateFrom, DateTime.utc(2026, 12, 5));
      expect(applied.dateTo, DateTime.utc(2026, 12, 10));
      await _settle(tester);
    });

    testWidgets('Max basis chosen before a bound is kept', (tester) async {
      final (_, container) = await _pump(tester, pages: const {});
      await tester.tap(find.text('Filters'));
      await tester.pumpAndSettle();
      final maxBasis = find.byKey(const ValueKey('reports_filter_basis_max'));
      await tester.ensureVisible(maxBasis);
      await tester.tap(maxBasis);
      await tester.pump();
      final min = dialogField('reports_filter_rating_min');
      await tester.enterText(min, '2700');
      await tester.pump();
      // Clearing the only bound and typing it again keeps the choice too.
      await tester.enterText(min, '');
      await tester.pump();
      await tester.enterText(min, '2700');
      await tester.pump();
      await tester.tap(find.text('Apply'));
      await tester.pumpAndSettle();
      final applied = container.read(reportsQueryProvider);
      expect(applied.ratingMin, 2700);
      expect(applied.ratingBasis, 'max');
      await _settle(tester);
    });

    testWidgets('search text in its debounce survives a tab and the filters', (
      tester,
    ) async {
      final (_, container) = await _pump(tester, pages: const {});
      final field = find.byType(EditableText).first;

      // A type tab pressed inside the debounce keeps the text and sends it.
      await tester.enterText(field, 'carls');
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.text('Brilliant'));
      await tester.pump();
      expect(tester.widget<EditableText>(field).controller.text, 'carls');
      expect(container.read(reportsQueryProvider).q, 'carls');
      expect(container.read(reportsQueryProvider).types, ['brilliant']);
      await tester.pump(const Duration(milliseconds: 400));
      expect(container.read(reportsQueryProvider).q, 'carls');

      // The filters opened inside the debounce start from the typed text,
      // and Apply keeps it.
      await tester.enterText(field, 'carlsen');
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.text('Filters'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Apply'));
      await tester.pumpAndSettle();
      expect(container.read(reportsQueryProvider).q, 'carlsen');
      expect(tester.widget<EditableText>(field).controller.text, 'carlsen');
      await _settle(tester);
    });

    testWidgets('a looked-up name does not erase text being typed', (
      tester,
    ) async {
      final names = _FakeNameLookup()..playerGate = Completer<String?>();
      final linked = ReportsQuery(fideId: 1503014);
      final repository = _FakeReportsRepository({
        linked.queryKey: ReportsPage(items: [_game('a', today)]),
      });
      final (_, container) = await _pumpWith(tester, repository, names: names);
      container.read(reportsQueryProvider.notifier).state = linked;
      await tester.pumpAndSettle();
      final field = find.byType(EditableText).first;
      await tester.enterText(field, 'sicil');
      await tester.pump(const Duration(milliseconds: 100));
      names.playerGate!.complete('Carlsen, Magnus');
      await tester.pump();
      await tester.pump();
      expect(
        container.read(reportsQueryProvider).playerName,
        'Carlsen, Magnus',
      );
      expect(tester.widget<EditableText>(field).controller.text, 'sicil');
      await tester.pump(const Duration(milliseconds: 400));
      expect(container.read(reportsQueryProvider).q, 'sicil');
      expect(container.read(reportsQueryProvider).fideId, 1503014);
      expect(tester.widget<EditableText>(field).controller.text, 'sicil');
      await _settle(tester);
    });

    testWidgets('a new query keeps the previous list, dimmed, until it lands', (
      tester,
    ) async {
      final repository = _ScriptedReportsRepository({
        null: ReportsPage(items: [_game('a', today), _game('b', today)]),
      });
      final searched = ReportsQuery(q: 'carlsen');
      final gate =
          repository.gates[searched.queryKey] = Completer<ReportsPage>();
      final (_, container) = await _pumpWith(tester, repository);
      expect(find.byType(LiveDesktopGameCard), findsNWidgets(2));

      container.read(reportsQueryProvider.notifier).state = searched;
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      final shown = container.read(reportsPaginationProvider);
      expect(shown.query, ReportsQuery.empty);
      expect(shown.isLoading, isTrue);
      expect(find.byType(LiveDesktopGameCard), findsNWidgets(2));
      double listOpacity() =>
          tester
              .widget<AnimatedOpacity>(
                find
                    .ancestor(
                      of: find.byType(LiveDesktopGameCard).first,
                      matching: find.byType(AnimatedOpacity),
                    )
                    .first,
              )
              .opacity;
      expect(listOpacity(), 0.55);

      gate.complete(ReportsPage(items: [_game('c', today)]));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      final cards = tester.widgetList<LiveDesktopGameCard>(
        find.byType(LiveDesktopGameCard),
      );
      expect(cards.map((c) => c.game.gameId), ['c']);
      expect(listOpacity(), 1);
      await _settle(tester);
    });
  });
}
