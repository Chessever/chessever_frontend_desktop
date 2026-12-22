import 'dart:async';

import 'package:chessever/desktop/reports/report_game_type.dart';
import 'package:chessever/desktop/reports/reports_open.dart';
import 'package:chessever/desktop/reports/reports_providers.dart';
import 'package:chessever/desktop/reports/reports_query.dart';
import 'package:chessever/desktop/reports/reports_repository.dart';
import 'package:chessever/desktop/services/desktop_board_window_payload.dart';
import 'package:chessever/desktop/state/active_board_game.dart';
import 'package:chessever/desktop/state/desktop_tabs.dart';
import 'package:chessever/desktop/state/tournament_games.dart';
import 'package:chessever/desktop/widgets/event_games_table.dart';
import 'package:chessever/repository/supabase/game/game_repository.dart';
import 'package:chessever/repository/supabase/game/game_stream_repository.dart';
import 'package:chessever/repository/supabase/game/games.dart';
import 'package:chessever/screens/chessboard/provider/chess_board_screen_provider_new.dart';
import 'package:chessever/screens/chessboard/provider/game_pgn_stream_provider.dart';
import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever/screens/tour_detail/games_tour/providers/games_tour_provider.dart';
import 'package:chessever/utils/date_time_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'support/current_broadcast_games.dart';
import 'support/desktop_premium_test_overrides.dart';
import 'support/real_tab_fixture.dart';

class _QueuedReportsRepository extends ReportsRepository {
  _QueuedReportsRepository(this.pages)
    : super(client: () => throw UnimplementedError('no network in tests'));

  final List<ReportsPage> pages;
  final List<ReportsCursor?> requestedCursors = <ReportsCursor?>[];
  int _nextIndex = 0;

  @override
  ReportsPageRequest requestPage({
    required ReportsQuery query,
    int pageSize = kReportsPageSize,
    ReportsCursor? after,
  }) {
    requestedCursors.add(after);
    final page =
        _nextIndex >= pages.length
            ? const ReportsPage(items: [])
            : pages[_nextIndex++];
    return ReportsPageRequest(
      future: Future<ReportsPage>.value(page),
      cancel: () {},
    );
  }
}

class _CountingGameRepository implements GameRepository {
  int fetchCalls = 0;

  @override
  Future<Games> getGameWithPGN(String gameId) async {
    fetchCalls++;
    throw StateError('Unexpected getGameWithPGN($gameId) call');
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _IdleTourGames extends StateNotifier<AsyncValue<List<Games>>>
    implements GamesTourNotifier {
  _IdleTourGames() : super(const AsyncData(<Games>[]));

  @override
  void setDesktopPollingConsumer({
    required String consumerId,
    required bool active,
  }) {}

  @override
  void removeDesktopPollingConsumer(String consumerId) {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _IdleGameStreamRepository extends GameStreamRepository {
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

const _pgnGame1 =
    '[Event "Titled Tuesday"]\n'
    '[White "Alpha, A"]\n'
    '[Black "Beta, B"]\n'
    '[Result "1-0"]\n\n'
    '1. e4 \$241 { [%eval 0.30] } 1... e5 { [%eval 0.25] } '
    '2. Nf3 { [%eval 0.30] } 2... Nc6 { [%eval 0.20] } '
    '3. Bb5 { [%eval 0.35] } 3... a6 { [%eval 0.30] } 1-0';

const _pgnGame2 =
    '[Event "Titled Tuesday"]\n'
    '[White "Gamma, G"]\n'
    '[Black "Delta, D"]\n'
    '[Result "1-0"]\n\n'
    '1. d4 \$241 { [%eval 0.25] } 1... d5 { [%eval 0.20] } '
    '2. c4 { [%eval 0.30] } 2... e6 { [%eval 0.25] } '
    '3. Nc3 { [%eval 0.35] } 3... Nf6 { [%eval 0.30] } 1-0';

const _pgnGame3 =
    '[Event "Titled Tuesday"]\n'
    '[White "Epsilon, E"]\n'
    '[Black "Zeta, Z"]\n'
    '[Result "1-0"]\n\n'
    '1. c4 \$241 { [%eval 0.20] } 1... e5 { [%eval 0.15] } '
    '2. Nc3 { [%eval 0.20] } 2... Nf6 { [%eval 0.15] } '
    '3. Nf3 { [%eval 0.25] } 3... Nc6 { [%eval 0.20] } 1-0';

PlayerCard _player(String name, int rating) => PlayerCard(
  name: name,
  federation: 'NOR',
  title: 'GM',
  rating: rating,
  countryCode: 'NOR',
  fideId: name.hashCode,
  team: null,
);

GamesTourModel _reportGame(
  String id, {
  required DateTime finishedAt,
  required int rating,
  String pgn = _pgnGame1,
  String white = 'White',
  String black = 'Black',
}) => GamesTourModel(
  gameId: id,
  whitePlayer: _player('$white $id', rating),
  blackPlayer: _player('$black $id', rating),
  whiteTimeDisplay: '00:29',
  blackTimeDisplay: '00:00',
  whiteClockCentiseconds: 2900,
  blackClockCentiseconds: 0,
  gameStatus: GameStatus.whiteWins,
  roundId: 'rd-9',
  tourId: 'tour-tt',
  tourSlug: 'titled-tuesday',
  eventName: 'Titled Tuesday December 15 2026',
  pgn: pgn,
  fen: 'r1bqkbnr/pppp1ppp/2n5/1B2p3/4P3/5N2/PPPP1PPP/RNBQK2R b KQkq - 3 3',
  lastMoveTime: finishedAt,
);

void main() {
  final day1 = DateTime.utc(2026, 12, 15, 20, 0);
  final day0 = DateTime.utc(2026, 12, 14, 20, 0);

  testWidgets(
    'Reports sidebar loads further pages past the 28-game first page and skips filtered-out pages',
    (tester) async {
      final feedKey = ReportsQuery(types: const ['brilliant']);
      final page1Games = [
        for (var i = 0; i < 28; i++)
          _reportGame(
            'p1-$i',
            finishedAt: day1,
            rating: 2800 - i * 10,
            white: 'Page1White',
          ),
      ];
      final page3Games = [
        for (var i = 0; i < 28; i++)
          _reportGame(
            'p3-$i',
            finishedAt: day0,
            rating: 2700 - i * 10,
            white: 'Page3White',
          ),
      ];
      final repository = _QueuedReportsRepository([
        ReportsPage(
          items: page1Games,
          nextCursor: (lastMoveTime: day1.toIso8601String(), gameId: 'p1-27'),
        ),
        // Filtered-out raw page: zero surviving items, cursor still advances.
        ReportsPage(
          items: const [],
          nextCursor: (lastMoveTime: day0.toIso8601String(), gameId: 'empty'),
        ),
        ReportsPage(items: page3Games),
      ]);

      final initialSummaries = [
        for (final g in sortReportGames(page1Games))
          TournamentGameSummary.fromGamesTourModel(g),
      ];
      final first = initialSummaries.first;
      final args = BoardTabGameArgs(
        gameId: first.id,
        pgn: first.pgn ?? '',
        label: first.name,
        whiteName: first.whitePlayer,
        blackName: first.blackPlayer,
        viewSource: ChessboardView.forYou,
        revealReportOnOpen: true,
        routeTitle: 'Reports · Brilliant',
        routeGames: initialSummaries,
        routeGamesContinuation: BoardTabGamesContinuation.reports(feedKey),
        gameListSelectedId: first.id,
      );

      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            currentBroadcastGames,
            ...desktopPremiumTestOverrides,
            reportsRepositoryProvider.overrideWithValue(repository),
            gameStreamRepositoryProvider.overrideWithValue(
              _IdleGameStreamRepository(),
            ),
            gameUpdatesBatchStreamProvider.overrideWith(
              (ref, key) => const Stream<Map<String, LiveGameUpdate>>.empty(),
            ),
            gamesTourProvider.overrideWith((ref, tourId) => _IdleTourGames()),
            dateTimeProvider.overrideWith(
              (ref) => Stream<DateTime>.value(day1),
            ),
            desktopTabsProvider.overrideWith((ref) => realTabFixture()),
            boardTabGameArgsByTabIdProvider.overrideWith(
              (ref) => <String, BoardTabGameArgs>{'fixture-board': args},
            ),
          ],
          child: const MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 320,
                height: 800,
                child: EventGamesTable(tabId: 'fixture-board'),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.text('Reports · Brilliant'), findsOneWidget);
      expect(find.text('28+ games'), findsOneWidget);

      // Scroll to the bottom of the 28-game sidebar: loads through the empty
      // intermediate page and appends Page 3 so the sidebar reaches 56 games.
      final list = find.byType(ListView);
      for (var i = 0; i < 4; i++) {
        await tester.drag(list, const Offset(0, -1000));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));
      }

      expect(repository.requestedCursors, hasLength(3));
      expect(find.text('56 games'), findsOneWidget);
    },
  );

  testWidgets(
    'Next game in Reports · Brilliant preserves revealReportOnOpen, seeks to each game story moment, and avoids redundant PGN fetches',
    (tester) async {
      final feedKey = ReportsQuery(types: const ['brilliant']);
      final g1 = _reportGame(
        'g1',
        finishedAt: day1,
        rating: 2800,
        pgn: _pgnGame1,
        white: 'Alpha',
        black: 'Beta',
      );
      final g2 = _reportGame(
        'g2',
        finishedAt: day1,
        rating: 2700,
        pgn: _pgnGame2,
        white: 'Gamma',
        black: 'Delta',
      );
      final repository = _QueuedReportsRepository([
        ReportsPage(items: [g1, g2], storyPlies: const {'g1': 3, 'g2': 5}),
      ]);
      final gameRepo = _CountingGameRepository();
      final summaries = [
        TournamentGameSummary.fromGamesTourModel(g1),
        TournamentGameSummary.fromGamesTourModel(g2),
      ];
      final g1StoryFen = reportInitialFenForGame(
        type: ReportGameType.brilliant,
        gameId: 'g1',
        pgn: _pgnGame1,
        storyPlies: const {'g1': 3, 'g2': 5},
      );
      final g2StoryFen = reportInitialFenForGame(
        type: ReportGameType.brilliant,
        gameId: 'g2',
        pgn: _pgnGame2,
        storyPlies: const {'g1': 3, 'g2': 5},
      );
      expect(g1StoryFen, isNotNull);
      expect(g2StoryFen, isNotNull);
      expect(g1StoryFen, isNot(g2StoryFen));

      final initialArgs = BoardTabGameArgs(
        gameId: 'g1',
        pgn: _pgnGame1,
        label: summaries.first.name,
        whiteName: summaries.first.whitePlayer,
        blackName: summaries.first.blackPlayer,
        initialFen: g1StoryFen,
        revealReportOnOpen: true,
        reportStoryPlies: const {'g1': 3, 'g2': 5},
        viewSource: ChessboardView.forYou,
        routeTitle: 'Reports · Brilliant',
        routeGames: summaries,
        routeGamesContinuation: BoardTabGamesContinuation.reports(feedKey),
        gameListSelectedId: 'g1',
      );

      WidgetRef? capturedRef;
      BuildContext? capturedContext;

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            currentBroadcastGames,
            ...desktopPremiumTestOverrides,
            reportsRepositoryProvider.overrideWithValue(repository),
            gameRepositoryProvider.overrideWithValue(gameRepo),
            desktopTabsProvider.overrideWith((ref) => realTabFixture()),
            boardTabGameArgsByTabIdProvider.overrideWith(
              (ref) => <String, BoardTabGameArgs>{'fixture-board': initialArgs},
            ),
          ],
          child: MaterialApp(
            home: Consumer(
              builder: (context, ref, _) {
                capturedRef = ref;
                capturedContext = context;
                ref.watch(reportsFeedProvider(feedKey));
                return const SizedBox.shrink();
              },
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      await navigateActiveEventGame(
        capturedRef!,
        context: capturedContext!,
        delta: 1,
      );
      await tester.pump();

      final container = ProviderScope.containerOf(capturedContext!);
      final opened =
          container.read(boardTabGameArgsByTabIdProvider)['fixture-board'];
      expect(opened?.gameId, 'g2');
      expect(opened?.revealReportOnOpen, isTrue);
      expect(opened?.initialFen, g2StoryFen);
      expect(
        opened?.routeGamesContinuation?.kind,
        BoardTabGamesContinuationKind.reports,
      );
      expect(gameRepo.fetchCalls, 0);
    },
  );

  testWidgets(
    'Next game in Reports · All keeps initialFen null instead of jumping to openGame.fen',
    (tester) async {
      const feedKey = ReportsQuery.empty;
      final g1 = _reportGame(
        'a1',
        finishedAt: day1,
        rating: 2800,
        pgn: _pgnGame1,
      );
      final g2 = _reportGame(
        'a2',
        finishedAt: day1,
        rating: 2700,
        pgn: _pgnGame2,
      );
      final repository = _QueuedReportsRepository([
        ReportsPage(items: [g1, g2]),
      ]);
      final summaries = [
        TournamentGameSummary.fromGamesTourModel(g1),
        TournamentGameSummary.fromGamesTourModel(g2),
      ];
      final initialArgs = BoardTabGameArgs(
        gameId: 'a1',
        pgn: _pgnGame1,
        label: summaries.first.name,
        whiteName: summaries.first.whitePlayer,
        blackName: summaries.first.blackPlayer,
        revealReportOnOpen: true,
        viewSource: ChessboardView.forYou,
        routeTitle: 'Reports',
        routeGames: summaries,
        routeGamesContinuation: const BoardTabGamesContinuation.reports(
          feedKey,
        ),
        gameListSelectedId: 'a1',
      );

      WidgetRef? capturedRef;
      BuildContext? capturedContext;

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            currentBroadcastGames,
            ...desktopPremiumTestOverrides,
            reportsRepositoryProvider.overrideWithValue(repository),
            gameRepositoryProvider.overrideWithValue(_CountingGameRepository()),
            desktopTabsProvider.overrideWith((ref) => realTabFixture()),
            boardTabGameArgsByTabIdProvider.overrideWith(
              (ref) => <String, BoardTabGameArgs>{'fixture-board': initialArgs},
            ),
          ],
          child: MaterialApp(
            home: Consumer(
              builder: (context, ref, _) {
                capturedRef = ref;
                capturedContext = context;
                ref.watch(reportsFeedProvider(feedKey));
                return const SizedBox.shrink();
              },
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      await navigateActiveEventGame(
        capturedRef!,
        context: capturedContext!,
        delta: 1,
      );
      await tester.pump();

      final container = ProviderScope.containerOf(capturedContext!);
      final opened =
          container.read(boardTabGameArgsByTabIdProvider)['fixture-board'];
      expect(opened?.gameId, 'a2');
      expect(opened?.revealReportOnOpen, isTrue);
      expect(opened?.initialFen, isNull);
    },
  );

  testWidgets(
    'Next game at the last loaded report crosses page boundaries even when intermediate page sorts higher on the same day',
    (tester) async {
      final feedKey = ReportsQuery(types: const ['brilliant']);
      final lastOfPage1 = _reportGame(
        'day1-low',
        finishedAt: day1,
        rating: 2100,
        pgn: _pgnGame1,
      );
      final higherSameDay = _reportGame(
        'day1-high',
        finishedAt: day1,
        rating: 2750,
        pgn: _pgnGame2,
      );
      final nextDayGame = _reportGame(
        'day0-first',
        finishedAt: day0,
        rating: 2650,
        pgn: _pgnGame3,
      );
      final repository = _QueuedReportsRepository([
        ReportsPage(
          items: [lastOfPage1],
          storyPlies: const {'day1-low': 3},
          nextCursor: (
            lastMoveTime: day1.toIso8601String(),
            gameId: 'day1-low',
          ),
        ),
        // Page 2 has only a higher-rated game from the same day, which sorts
        // BEFORE `day1-low`.
        ReportsPage(
          items: [higherSameDay],
          storyPlies: const {'day1-high': 5},
          nextCursor: (
            lastMoveTime: day1.toIso8601String(),
            gameId: 'day1-high',
          ),
        ),
        // Page 3 has an older day's game, which sorts AFTER `day1-low`.
        ReportsPage(items: [nextDayGame], storyPlies: const {'day0-first': 5}),
      ]);

      final initialArgs = BoardTabGameArgs(
        gameId: 'day1-low',
        pgn: _pgnGame1,
        label: 'Last of page 1',
        whiteName: lastOfPage1.whitePlayer.name,
        blackName: lastOfPage1.blackPlayer.name,
        revealReportOnOpen: true,
        reportStoryPlies: const {'day1-low': 3},
        viewSource: ChessboardView.forYou,
        routeTitle: 'Reports · Brilliant',
        routeGames: [TournamentGameSummary.fromGamesTourModel(lastOfPage1)],
        routeGamesContinuation: BoardTabGamesContinuation.reports(feedKey),
        gameListSelectedId: 'day1-low',
      );

      WidgetRef? capturedRef;
      BuildContext? capturedContext;

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            currentBroadcastGames,
            ...desktopPremiumTestOverrides,
            reportsRepositoryProvider.overrideWithValue(repository),
            gameRepositoryProvider.overrideWithValue(_CountingGameRepository()),
            desktopTabsProvider.overrideWith((ref) => realTabFixture()),
            boardTabGameArgsByTabIdProvider.overrideWith(
              (ref) => <String, BoardTabGameArgs>{'fixture-board': initialArgs},
            ),
          ],
          child: MaterialApp(
            home: Consumer(
              builder: (context, ref, _) {
                capturedRef = ref;
                capturedContext = context;
                return const SizedBox.shrink();
              },
            ),
          ),
        ),
      );
      await tester.pump();

      // Phone swipe peek reports an unknown next game while more pages exist
      // (so swipe is allowed instead of blocked at the page boundary).
      final peekBeforeEnd = peekActiveEventGame(capturedRef!, delta: 1);
      expect(peekBeforeEnd, isNotNull);
      expect(peekBeforeEnd!.game, isNull);

      await navigateActiveEventGame(
        capturedRef!,
        context: capturedContext!,
        delta: 1,
      );
      await tester.pump();

      final container = ProviderScope.containerOf(capturedContext!);
      final opened =
          container.read(boardTabGameArgsByTabIdProvider)['fixture-board'];
      expect(repository.requestedCursors, hasLength(3));
      expect(opened?.gameId, 'day0-first');
      expect(opened?.revealReportOnOpen, isTrue);
      expect(
        opened?.initialFen,
        reportInitialFenForGame(
          type: ReportGameType.brilliant,
          gameId: 'day0-first',
          pgn: _pgnGame3,
          storyPlies: const {'day0-first': 5},
        ),
      );

      // Now at the true end of the feed (`hasMore == false`), peek returns null.
      expect(peekActiveEventGame(capturedRef!, delta: 1), isNull);
    },
  );

  test(
    'DesktopBoardWindowPayload round-trips Reports continuation, reveal flag, and story plies',
    () {
      final feedKey = ReportsQuery(
        types: const ['brilliant'],
        q: 'carlsen',
        dateFrom: DateTime.utc(2026, 12, 15, 14, 30),
        dateTo: DateTime.utc(2026, 12, 15, 14, 30),
      );
      final args = BoardTabGameArgs(
        gameId: 'g1',
        pgn: _pgnGame1,
        label: 'Alpha vs Beta',
        whiteName: 'Alpha',
        blackName: 'Beta',
        revealReportOnOpen: true,
        reportStoryPlies: const {'g1': 17, 'g2': 25},
        routeTitle: 'Reports · Brilliant',
        routeGamesContinuation: BoardTabGamesContinuation.reports(feedKey),
      );

      final encoded = DesktopBoardWindowPayload.fromArgs(args).encode();
      final decoded = DesktopBoardWindowPayload.decode(encoded);

      expect(decoded.args?.revealReportOnOpen, isTrue);
      expect(decoded.args?.reportStoryPlies, const {'g1': 17, 'g2': 25});
      expect(
        decoded.args?.routeGamesContinuation?.kind,
        BoardTabGamesContinuationKind.reports,
      );
      expect(decoded.args?.routeGamesContinuation?.argument, feedKey);
    },
  );

  test(
    'reportsFeedProvider stays alive while a Board tab holds its continuation and disposes when closed',
    () async {
      final feedKey = ReportsQuery(types: const ['brilliant']);
      final g1 = _reportGame('keep-1', finishedAt: day1, rating: 2800);
      final repository = _QueuedReportsRepository([
        ReportsPage(items: [g1], storyPlies: const {'keep-1': 7}),
        ReportsPage(items: [g1], storyPlies: const {'keep-1': 7}),
      ]);
      final container = ProviderContainer(
        overrides: [reportsRepositoryProvider.overrideWithValue(repository)],
      );
      addTearDown(container.dispose);

      final sub = container.listen(reportsFeedProvider(feedKey), (_, _) {});
      await Future<void>.delayed(Duration.zero);
      expect(repository.requestedCursors, hasLength(1));

      // Attach a Board tab referencing this feed key, then release the pane
      // listener (as happens when clicking a card replaces the Reports tab).
      container.read(boardTabGameArgsByTabIdProvider.notifier).state = {
        'board-1': BoardTabGameArgs(
          gameId: 'keep-1',
          pgn: _pgnGame1,
          label: 'Alpha vs Beta',
          whiteName: 'Alpha',
          blackName: 'Beta',
          routeGamesContinuation: BoardTabGamesContinuation.reports(feedKey),
        ),
      };
      sub.close();
      await Future<void>.delayed(Duration.zero);

      // Still alive with its original loaded page and storyPlies.
      expect(container.read(reportsFeedProvider(feedKey)).storyPlies, const {
        'keep-1': 7,
      });
      expect(repository.requestedCursors, hasLength(1));

      // Closing the Board tab releases the keepAlive hold so it disposes.
      container.read(boardTabGameArgsByTabIdProvider.notifier).state = const {};
      await Future<void>.delayed(Duration.zero);

      final sub2 = container.listen(reportsFeedProvider(feedKey), (_, _) {});
      await Future<void>.delayed(Duration.zero);
      expect(repository.requestedCursors, hasLength(2));
      sub2.close();
    },
  );
}
