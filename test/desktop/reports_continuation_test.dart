import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/reports/reports_providers.dart';
import 'package:chessever/desktop/reports/reports_query.dart';
import 'package:chessever/desktop/reports/reports_repository.dart';
import 'package:chessever/desktop/services/desktop_board_window_payload.dart';
import 'package:chessever/desktop/state/active_board_game.dart';
import 'package:chessever/desktop/state/desktop_tabs.dart';
import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';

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
      fen: '8/8/8/8/8/8/8/8 w - - 0 1',
      lastMoveTime: finished,
    );

class _PagingRepository extends ReportsRepository {
  _PagingRepository(this.pages)
    : super(client: () => throw UnimplementedError('no network'));

  final List<ReportsPage> pages;
  final List<ReportsQuery> queries = [];
  final List<ReportsCursor?> cursors = [];
  int _index = 0;

  @override
  ReportsPageRequest requestPage({
    required ReportsQuery query,
    int pageSize = kReportsPageSize,
    ReportsCursor? after,
  }) {
    queries.add(query);
    cursors.add(after);
    final page = pages[_index++];
    return ReportsPageRequest(
      future: Future<ReportsPage>.value(page),
      cancel: () {},
    );
  }
}

void main() {
  test('the board continuation pages the same Reports query', () async {
    final today = DateTime.utc(2026, 12, 20, 12);
    const cursor = (lastMoveTime: '2026-12-19T10:00:00+00:00', gameId: 'a');
    final repository = _PagingRepository([
      ReportsPage(
        items: [_game('a', today), _game('b', today, rating: 2500)],
        nextCursor: cursor,
      ),
      ReportsPage(items: [_game('b', today, rating: 2500), _game('c', today)]),
    ]);
    final container = ProviderContainer(
      overrides: [reportsRepositoryProvider.overrideWithValue(repository)],
    );
    addTearDown(container.dispose);
    final query = ReportsQuery(
      types: const ['brilliant'],
      q: 'carlsen',
      timeControls: const ['blitz'],
    );
    container.listen(reportsFeedProvider(query), (_, __) {});
    await Future<void>.delayed(Duration.zero);
    expect(
      sortReportGames(
        container.read(reportsFeedProvider(query)).items,
      ).map((g) => g.gameId),
      ['a', 'b'],
    );
    expect(repository.queries.single, query);

    await container.read(reportsFeedProvider(query).notifier).loadNextPage();
    expect(repository.cursors, [null, cursor]);
    // The overlapping game is kept once, and the order stays strongest first.
    expect(
      sortReportGames(
        container.read(reportsFeedProvider(query)).items,
      ).map((g) => g.gameId),
      ['a', 'c', 'b'],
    );
  });

  test('continuation signatures differ by query', () {
    final a = BoardTabGamesContinuation.reports(ReportsQuery(q: 'carlsen'));
    final b = BoardTabGamesContinuation.reports(
      ReportsQuery(q: 'carlsen', timeControls: const ['blitz']),
    );
    expect(a.kind, BoardTabGamesContinuationKind.reports);
    expect(a.signature, isNot(b.signature));
    expect(a.signature, contains('/app/reports/all?q=carlsen'));
  });

  group('a detached Board window keeps its Reports continuation', () {
    BoardTabGameArgs args(BoardTabGamesContinuation? continuation) =>
        BoardTabGameArgs(
          gameId: 'game-1',
          pgn: '1. e4 e5 *',
          label: 'Carlsen - Caruana',
          whiteName: 'Carlsen, Magnus',
          blackName: 'Caruana, Fabiano',
          routeGamesContinuation: continuation,
        );

    /// Encodes [continuation] in a Board window payload and reads it back.
    BoardTabGamesContinuation? roundTrip(
      BoardTabGamesContinuation continuation,
    ) {
      final payload = DesktopBoardWindowPayload.fromArgs(args(continuation));
      return DesktopBoardWindowPayload.decode(
        payload.encode(),
      ).args?.routeGamesContinuation;
    }

    /// A payload whose route continuation JSON is [continuation], as an
    /// earlier build wrote it.
    BoardTabGamesContinuation? decodeContinuation(
      Map<String, Object?> continuation,
    ) {
      final json =
          jsonDecode(DesktopBoardWindowPayload.fromArgs(args(null)).encode())
              as Map<String, dynamic>;
      (json['args'] as Map<String, dynamic>)['routeGamesContinuation'] =
          continuation;
      return DesktopBoardWindowPayload.decode(
        jsonEncode(json),
      ).args?.routeGamesContinuation;
    }

    test('every filter survives the round trip', () {
      final query = ReportsQuery(
        types: const ['brilliant', 'comeback'],
        q: 'carlsen najdorf',
        fideId: 1503014,
        playerName: 'Carlsen, Magnus',
        color: 'white',
        playerResults: const ['win', 'draw'],
        results: const ['white'],
        timeControls: const ['blitz'],
        eco: 'B90-B99',
        ratingMin: 2500,
        ratingMax: 2800,
        ratingBasis: 'max',
        feds: const ['NOR', 'USA'],
        titles: const ['GM'],
        tourIds: const ['tour-b', 'tour-a'],
        eventName: 'Fixture Open 2026',
        dateFrom: DateTime.utc(2026, 10, 1),
        dateTo: DateTime.utc(2026, 10, 31),
      );
      // Every key is really present, so the round trip proves something.
      expect(query.toQueryParameters().keys.toSet(), {
        'q',
        'types',
        'player',
        'color',
        'result',
        'presult',
        'tc',
        'eco',
        'elo',
        'basis',
        'fed',
        'title',
        'event',
        'from',
        'to',
      });
      final restored = roundTrip(BoardTabGamesContinuation.reports(query));
      expect(restored?.kind, BoardTabGamesContinuationKind.reports);
      final restoredQuery = restored!.argument! as ReportsQuery;
      expect(restoredQuery, query);
      expect(restoredQuery.queryKey, query.queryKey);
      expect(restoredQuery.tourIds, ['tour-a', 'tour-b']);
      expect(restoredQuery.dateFrom, DateTime.utc(2026, 10, 1));
      expect(restoredQuery.dateFrom!.isUtc, isTrue);
      expect(restoredQuery.dateTo, DateTime.utc(2026, 10, 31));
      expect(
        restored.signature,
        BoardTabGamesContinuation.reports(query).signature,
      );
    });

    test('one type and one day round-trip as the same query', () {
      final day = DateTime.utc(2026, 12, 15);
      final query = ReportsQuery(
        types: const ['brilliant'],
        dateFrom: day,
        dateTo: day,
      );
      expect(
        roundTrip(BoardTabGamesContinuation.reports(query))?.argument,
        query,
      );
      expect(
        roundTrip(
          const BoardTabGamesContinuation.reports(ReportsQuery.empty),
        )?.argument,
        ReportsQuery.empty,
      );
    });

    test('a legacy type-and-day key reads its day as a UTC day', () {
      final restored = decodeContinuation({
        'kind': 'reports',
        'reportsFeedKey': {'gameType': 'brilliant', 'day': '2026-12-15'},
      });
      expect(restored?.kind, BoardTabGamesContinuationKind.reports);
      final query = restored!.argument! as ReportsQuery;
      expect(
        query,
        ReportsQuery(
          types: const ['brilliant'],
          dateFrom: DateTime.utc(2026, 12, 15),
          dateTo: DateTime.utc(2026, 12, 15),
        ),
      );
      expect(query.dateFrom!.isUtc, isTrue);
      expect(query.dateTo!.isUtc, isTrue);
    });

    test('a legacy key with no type or day reads as All', () {
      final restored = decodeContinuation({
        'kind': 'reports',
        'reportsFeedKey': {'gameType': '', 'day': ''},
      });
      expect(restored?.argument, ReportsQuery.empty);
    });

    test('a reports continuation with nothing reads as All', () {
      final restored = decodeContinuation({'kind': 'reports'});
      expect(restored?.kind, BoardTabGamesContinuationKind.reports);
      expect(restored?.argument, ReportsQuery.empty);
    });

    test('a detached window keeps the payload kind', () {
      final payload = DesktopBoardWindowPayload.decode(
        DesktopBoardWindowPayload.fromArgs(
          args(BoardTabGamesContinuation.reports(ReportsQuery(q: 'x'))),
        ).encode(),
      );
      expect(payload.kind, TabKind.board);
    });
  });
}
