import 'dart:async';

import 'package:chessever/desktop/reports/reports_providers.dart';
import 'package:chessever/desktop/reports/reports_query.dart';
import 'package:chessever/desktop/reports/reports_repository.dart';
import 'package:chessever/desktop/services/desktop_board_window_payload.dart';
import 'package:chessever/desktop/state/active_board_game.dart';
import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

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

const _pgnGame1 =
    '[Event "Titled Tuesday"]\n'
    '[White "Alpha, A"]\n'
    '[Black "Beta, B"]\n'
    '[Result "1-0"]\n\n'
    '1. e4 \$241 { [%eval 0.30] } 1... e5 { [%eval 0.25] } '
    '2. Nf3 { [%eval 0.30] } 2... Nc6 { [%eval 0.20] } '
    '3. Bb5 { [%eval 0.35] } 3... a6 { [%eval 0.30] } 1-0';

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
