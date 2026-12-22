import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/reports/report_game_type.dart';
import 'package:chessever/desktop/reports/reports_providers.dart';
import 'package:chessever/desktop/reports/reports_query.dart';
import 'package:chessever/desktop/reports/reports_repository.dart';
import 'package:chessever/desktop/state/active_board_game.dart';
import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';

PlayerCard _player(String name) => PlayerCard(
  name: name,
  federation: 'NOR',
  title: 'GM',
  rating: 2700,
  countryCode: 'NOR',
  fideId: null,
  team: null,
);

GamesTourModel _game(String id) => GamesTourModel(
  gameId: id,
  whitePlayer: _player('White $id'),
  blackPlayer: _player('Black $id'),
  whiteTimeDisplay: '--:--',
  blackTimeDisplay: '--:--',
  whiteClockCentiseconds: 0,
  blackClockCentiseconds: 0,
  gameStatus: GameStatus.whiteWins,
  roundId: 'round-1',
  tourId: 'tour-1',
  eventName: 'Fixture Open 2026',
  fen: '8/8/8/8/8/8/8/8 w - - 0 1',
  lastMoveTime: DateTime.utc(2026, 12, 20, 12),
);

ReportsPage _page(
  List<String> ids, {
  ReportsCursor? next,
  Map<String, int> storyPlies = const {},
  Map<String, ReportGameType> storyTypes = const {},
}) => ReportsPage(
  items: [for (final id in ids) _game(id)],
  nextCursor: next,
  storyPlies: storyPlies,
  storyTypes: storyTypes,
);

/// One page request the test answers by hand.
class _PendingPage {
  _PendingPage(this.query, this.after);

  final ReportsQuery query;
  final ReportsCursor? after;
  final Completer<ReportsPage> completer = Completer<ReportsPage>();
  bool cancelled = false;

  void complete(ReportsPage page) => completer.complete(page);

  void fail(Object error) => completer.completeError(error);
}

/// Every page stays pending until the test completes it. Cancelling a page
/// fails it the way the real repository does.
class _CompleterRepository extends ReportsRepository {
  _CompleterRepository()
    : super(client: () => throw UnimplementedError('no network'));

  final List<_PendingPage> requests = [];

  List<_PendingPage> forQuery(ReportsQuery query) => [
    for (final request in requests)
      if (request.query == query) request,
  ];

  @override
  ReportsPageRequest requestPage({
    required ReportsQuery query,
    int pageSize = kReportsPageSize,
    ReportsCursor? after,
  }) {
    final pending = _PendingPage(query, after);
    requests.add(pending);
    return ReportsPageRequest(
      future: pending.completer.future,
      cancel: () {
        if (pending.cancelled || pending.completer.isCompleted) return;
        pending.cancelled = true;
        pending.fail(const ReportRequestCancelled());
      },
    );
  }
}

/// Lets the notifier's awaits, provider rebuilds and the container's
/// scheduled disposals run.
Future<void> _settle() async {
  for (var i = 0; i < 5; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

BoardTabGameArgs _boardTab(ReportsQuery query) => BoardTabGameArgs(
  gameId: 'a1',
  pgn: '',
  label: 'White a1 - Black a1',
  whiteName: 'White a1',
  blackName: 'Black a1',
  routeGamesContinuation: BoardTabGamesContinuation.reports(query),
);

void main() {
  final queryA = ReportsQuery(q: 'carlsen');
  final queryB = ReportsQuery(q: 'caruana');

  late _CompleterRepository repository;
  late ProviderContainer container;

  setUp(() {
    repository = _CompleterRepository();
    container = ProviderContainer(
      overrides: [reportsRepositoryProvider.overrideWithValue(repository)],
    );
    addTearDown(container.dispose);
  });

  /// The Reports pane on screen: watches what it shows.
  ProviderSubscription<ReportsPaginationState> showPane() => container.listen(
    reportsPaginationProvider,
    (_, __) {},
    fireImmediately: true,
  );

  ReportsPaginationState shown() => container.read(reportsPaginationProvider);

  Future<void> loadA() async {
    container.read(reportsQueryProvider.notifier).state = queryA;
    await _settle();
    repository.forQuery(queryA).single.complete(_page(['a1', 'a2']));
    await _settle();
    expect(shown().items.map((g) => g.gameId), ['a1', 'a2']);
    expect(shown().query, queryA);
  }

  group('the list on screen while another query loads', () {
    test('keeps the previous list, dimmed, until the new page lands', () async {
      showPane();
      await loadA();

      container.read(reportsQueryProvider.notifier).state = queryB;
      await _settle();
      expect(repository.forQuery(queryB), hasLength(1));
      final stale = shown();
      expect(stale.query, queryA, reason: 'cards keep their own query');
      expect(stale.items.map((g) => g.gameId), ['a1', 'a2']);
      expect(stale.isLoading, isTrue);
      expect(stale.error, isNull);
      expect(container.exists(reportsFeedProvider(queryA)), isTrue);

      repository.forQuery(queryB).single.complete(_page(['b1']));
      await _settle();
      final fresh = shown();
      expect(fresh.query, queryB);
      expect(fresh.items.map((g) => g.gameId), ['b1']);
      expect(fresh.isLoading, isFalse);
      expect(
        container.exists(reportsFeedProvider(queryA)),
        isFalse,
        reason: 'no pane and no Board tab holds the old query',
      );
    });

    test('the stale list carries no error of its own', () async {
      showPane();
      container.read(reportsQueryProvider.notifier).state = queryA;
      await _settle();
      repository
          .forQuery(queryA)
          .single
          .complete(
            _page(
              ['a1'],
              next: (lastMoveTime: '2026-12-20T12:00:00Z', gameId: 'a1'),
            ),
          );
      await _settle();
      unawaited(
        container.read(reportsFeedProvider(queryA).notifier).loadNextPage(),
      );
      await _settle();
      repository.forQuery(queryA).last.fail(Exception('network'));
      await _settle();
      expect(shown().error, "Couldn't load more reports");

      container.read(reportsQueryProvider.notifier).state = queryB;
      await _settle();
      final stale = shown();
      expect(stale.query, queryA);
      expect(stale.items.map((g) => g.gameId), ['a1']);
      expect(stale.isLoading, isTrue);
      expect(stale.error, isNull);
    });

    test(
      'switching back while the new page loads shows the live list',
      () async {
        showPane();
        await loadA();
        container.read(reportsQueryProvider.notifier).state = queryB;
        await _settle();
        expect(shown().isLoading, isTrue);

        container.read(reportsQueryProvider.notifier).state = queryA;
        await _settle();
        final live = shown();
        expect(live.query, queryA);
        expect(live.items.map((g) => g.gameId), ['a1', 'a2']);
        expect(live.isLoading, isFalse);
        expect(repository.forQuery(queryA), hasLength(1), reason: 'no reload');
        expect(
          repository.forQuery(queryB).single.cancelled,
          isTrue,
          reason: 'the abandoned query disposes and aborts its page',
        );
      },
    );
  });

  test('a Board tab holding a query keeps its feed alive', () async {
    final pane = showPane();
    await loadA();
    final tabs = container.read(boardTabGameArgsByTabIdProvider.notifier);
    tabs.state = {'board-1': _boardTab(queryA)};
    await _settle();

    // The pane moves on to B and its page lands: the pane no longer watches A.
    container.read(reportsQueryProvider.notifier).state = queryB;
    await _settle();
    repository.forQuery(queryB).single.complete(_page(['b1']));
    await _settle();
    expect(shown().query, queryB);
    expect(container.exists(reportsFeedProvider(queryA)), isTrue);

    // The pane closes too.
    pane.close();
    await _settle();
    expect(container.exists(reportsFeedProvider(queryA)), isTrue);
    expect(
      container.read(reportsFeedProvider(queryA)).items.map((g) => g.gameId),
      ['a1', 'a2'],
      reason: 'the Board tab still pages the same loaded list',
    );
    expect(repository.forQuery(queryA), hasLength(1));

    tabs.state = const {};
    await _settle();
    expect(container.exists(reportsFeedProvider(queryA)), isFalse);
  });

  group('errors', () {
    test('a failed refresh keeps the list and its stories', () async {
      showPane();
      container.read(reportsQueryProvider.notifier).state = queryA;
      await _settle();
      repository
          .forQuery(queryA)
          .single
          .complete(
            _page(
              ['a1', 'a2'],
              storyPlies: {'a1': 7},
              storyTypes: {'a1': ReportGameType.brilliant},
            ),
          );
      await _settle();

      unawaited(container.read(reportsFeedProvider(queryA).notifier).refresh());
      await _settle();
      expect(shown().isRefreshing, isTrue);
      repository.forQuery(queryA).last.fail(const ReportsRequestException('x'));
      await _settle();

      final state = shown();
      expect(state.error, "Couldn't refresh reports");
      expect(state.errorRetryable, isTrue);
      expect(state.isLoading, isFalse);
      expect(state.items.map((g) => g.gameId), ['a1', 'a2']);
      expect(state.storyPlies, {'a1': 7});
      expect(state.storyTypes, {'a1': ReportGameType.brilliant});
    });

    test('a failed first page shows the request message', () async {
      showPane();
      container.read(reportsQueryProvider.notifier).state = queryA;
      await _settle();
      repository
          .forQuery(queryA)
          .single
          .fail(
            const ReportsRequestException(
              'Search took too long. Narrow the filters and try again.',
            ),
          );
      await _settle();
      expect(
        shown().error,
        'Search took too long. Narrow the filters and try again.',
      );
      expect(shown().errorRetryable, isTrue);
      expect(shown().items, isEmpty);
    });

    test('a rejected query offers no retry', () async {
      const message =
          "This search can't be run. Shorten it or change the filters.";
      showPane();
      container.read(reportsQueryProvider.notifier).state = queryA;
      await _settle();
      repository
          .forQuery(queryA)
          .single
          .fail(const ReportsRequestException(message, retryable: false));
      await _settle();
      expect(shown().error, message);
      expect(shown().errorRetryable, isFalse);
    });

    test(
      'a rejected refresh keeps the server message over the generic one',
      () async {
        const message =
            "This search can't be run. Shorten it or change the filters.";
        showPane();
        await loadA();
        unawaited(
          container.read(reportsFeedProvider(queryA).notifier).refresh(),
        );
        await _settle();
        repository
            .forQuery(queryA)
            .last
            .fail(const ReportsRequestException(message, retryable: false));
        await _settle();
        expect(shown().error, message);
        expect(shown().errorRetryable, isFalse);
        expect(shown().items.map((g) => g.gameId), ['a1', 'a2']);
      },
    );
  });

  test(
    'waitForInFlight waits through a refresh that cancels its page',
    () async {
      showPane();
      container.read(reportsQueryProvider.notifier).state = queryA;
      await _settle();
      repository
          .forQuery(queryA)
          .single
          .complete(
            _page(
              ['a1'],
              next: (lastMoveTime: '2026-12-20T12:00:00Z', gameId: 'a1'),
            ),
          );
      await _settle();
      final notifier = container.read(reportsFeedProvider(queryA).notifier);

      unawaited(notifier.loadNextPage());
      await _settle();
      final nextPage = repository.forQuery(queryA).last;
      expect(nextPage.after, isNotNull);

      var waited = false;
      unawaited(notifier.waitForInFlight().then((_) => waited = true));
      await _settle();
      expect(waited, isFalse);

      unawaited(notifier.refresh());
      await _settle();
      expect(nextPage.cancelled, isTrue);
      expect(waited, isFalse, reason: "the refresh's page is still on its way");

      final refreshPage = repository.forQuery(queryA).last;
      expect(refreshPage.after, isNull);
      refreshPage.complete(_page(['a1', 'r1']));
      await _settle();
      expect(waited, isTrue);
      expect(
        container.read(reportsFeedProvider(queryA)).items.map((g) => g.gameId),
        ['a1', 'r1'],
      );
    },
  );
}
