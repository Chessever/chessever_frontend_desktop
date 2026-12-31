// Ported from the phone's test/versus_result_provider_test.dart.
import 'dart:convert';
import 'package:chessever/repositories/official_round_results_repository.dart';
import 'package:chessever/screens/tour_detail/official_round_results_provider.dart';
import 'package:chessever/repository/gamebase/gamebase_repository.dart';
import 'package:chessever/repository/supabase/game/game_repository.dart';
import 'package:chessever/repository/supabase/game/games.dart';
import 'package:chessever/desktop/head_to_head/versus_models.dart';
import 'package:chessever/desktop/head_to_head/versus_provider.dart';
import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever/widgets/game_filter/game_filter_model.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show SupabaseClient;

const _pair = VersusPair(
  VersusSide.player(fideId: 1503014, name: 'Carlsen, Magnus'),
  VersusSide.player(fideId: 4100018, name: 'Kasparov, Garry'),
);
const _a = '55555555-5555-4555-8555-555555555555';
const _b = '66666666-6666-4666-8666-666666666666';

Map<String, dynamic> _row(String id, int year, {bool draw = false}) => {
  'id': id,
  'date': '$year-01-01',
  'event': 'Rapid',
  'white': 'Kasparov, Garry',
  'black': 'Carlsen, Magnus',
  'whiteFideId': '4100018',
  'blackFideId': '1503014',
  'result': draw ? 'D' : 'W',
  'outcome': draw ? 'draw' : 'loss',
  'color': 'black',
};

class _Broadcasts extends Fake implements GameRepository {
  _Broadcasts(this.count, {this.withoutMoves = false, this.day});
  final int? count;
  final bool withoutMoves;
  final DateTime? day;

  @override
  Future<({List<Games> games, int rawFetched})> getHeadToHeadGamesPage({
    required List<int> fideIds,
    required int limit,
    required int offset,
  }) async {
    expect(fideIds, [1503014, 4100018]);
    if (count == null) throw StateError('broadcast unavailable');
    final games = [
      for (var i = 0; i < count!; i++)
        Games(
          id: 'broadcast-$i',
          roundId: 'r',
          roundSlug: 'round',
          tourId: 't',
          tourSlug: 'event',
          status: '1-0',
          gameDay: day,
          lastMove: withoutMoves ? null : 'e2e4',
          players: [
            for (final side in [_pair.a, _pair.b])
              Player(
                name: side.name,
                fideId: side.fideId!,
                title: 'GM',
                fed: '',
                rating: 0,
                clock: 0,
                team: '',
              ),
          ],
        ),
    ];
    return (games: games, rawFetched: games.length);
  }
}

Future<VersusResult> _match({
  required List<List<Map<String, dynamic>>>? archivePages,
  required int? broadcasts,
  OfficialRoundResultsRepository? rounds,
  DateTime? day,
}) => _container(
  () => archivePages,
  _Broadcasts(broadcasts, withoutMoves: rounds != null, day: day),
  rounds: rounds,
).read(versusResultProvider(_pair).future);

/// Both sources of [_pair]; [reads] gathers the archive's requests.
ProviderContainer _container(
  List<List<Map<String, dynamic>>>? Function() archive,
  GameRepository broadcasts, {
  OfficialRoundResultsRepository? rounds,
  List<String>? reads,
}) {
  final dio = Dio();
  dio.interceptors.add(
    InterceptorsWrapper(
      onRequest: (request, handler) {
        final query = request.queryParameters;
        final archivePages = archive();
        reads?.add(request.uri.path);
        if (request.uri.path == '/api/player') {
          final left = query['fideId'] == _pair.a.id;
          handler.resolve(
            Response(
              requestOptions: request,
              data: {
                'data': [
                  {
                    'id': left ? _a : _b,
                    'fideId': query['fideId'],
                    'name': left ? _pair.a.name : _pair.b.name,
                    'gender': 'MALE',
                    'fed': left ? 'NOR' : 'RUS',
                  },
                ],
              },
            ),
          );
          return;
        }
        expect(request.uri.path, '/api/player/$_a/games');
        expect(query['opponentId'], _b);
        if (archivePages == null) {
          handler.reject(DioException(requestOptions: request));
          return;
        }
        final page = query['pageNumber'] as int;
        handler.resolve(
          Response(
            requestOptions: request,
            data: {
              'data': archivePages[page],
              'metadata': {'hasMore': page + 1 < archivePages.length},
            },
          ),
        );
      },
    ),
  );
  final container = ProviderContainer(
    overrides: [
      gamebaseRepositoryProvider.overrideWithValue(
        GamebaseRepository(dio, baseUrl: 'https://example.invalid'),
      ),
      gameRepositoryProvider.overrideWithValue(broadcasts),
      if (rounds != null)
        officialRoundResultsRepositoryProvider.overrideWithValue(rounds),
    ],
  );
  addTearDown(container.dispose);
  return container;
}

List<Map<String, dynamic>> _pages(List<List<Map<String, dynamic>>> pages) => [
  for (final page in pages) ...page,
];

void main() {
  test(
    'head-to-head counts a verified result without moves, even when filtered',
    () async {
      const url = 'https://chess-results.com/tnr123.aspx';
      final players = [
        for (final side in [_pair.a, _pair.b])
          {'name': side.name, 'fideId': side.fideId},
      ];
      var result = '1 - 0';
      final queries = <String?>[];
      final client = SupabaseClient(
        'https://synthetic.invalid',
        'anon',
        httpClient: MockClient((request) async {
          queries.add(request.url.queryParameters['id']);
          return http.Response(
            jsonEncode([
              {
                'id': 'r',
                'slug': 'round-1',
                'tour_id': 't',
                'tour': {
                  'id': 't',
                  'info': {'standings': url},
                  'players': players,
                },
                'pairings': {
                  'format': 'individual',
                  'round_number': 1,
                  'sourceUrl': url,
                  'pairings': [
                    {
                      'white': players.first,
                      'black': players.last,
                      'result': result,
                    },
                  ],
                },
              },
            ]),
            200,
            request: request,
          );
        }),
      );
      addTearDown(client.dispose);
      Future<VersusResult> read() => _match(
        archivePages: [[]],
        broadcasts: 1,
        rounds: OfficialRoundResultsRepository(client),
      );
      final match = await read();
      expect(match.score.total.aWins, 1);
      expect(
        match
            .narrowed(
              _pair,
              VersusNarrowing(
                filter: GameFilter(result: GameResultFilter.whiteWins),
              ),
            )
            .score
            .total
            .aWins,
        1,
      );
      result = '+ - -';
      expect((await read()).score.total.games, 0);
      result = '0 - 1';
      expect((await read()).score.total.games, 0);
      expect(queries, List.filled(3, 'in.("r")'));
    },
  );

  final archive = [
    [_row('9lx', 2020, draw: true), _row('rapid-1', 2004)],
    [
      _row('rapid-1', 2004),
      _row('rapid-2', 2004, draw: true),
      _row('blitz', 2004),
    ],
  ];
  test('archive-only meetings have a card for every scored game', () async {
    final match = await _match(archivePages: archive, broadcasts: 0);
    expect(match.games.map((g) => g.gameId), [
      '9lx',
      'rapid-1',
      'rapid-2',
      'blitz',
    ]);
    expect(match.score.total.aPoints, 1);
    expect(match.score.total.bPoints, 3);
    expect(match.games.every((g) => g.source == GameSource.gamebase), isTrue);
    final filtered = match.narrowed(
      _pair,
      VersusNarrowing(filter: GameFilter(), query: '2004'),
    );
    expect(filtered.games.map((g) => g.gameId).toSet(), filtered.score.counted);
    expect(filtered.games, hasLength(3));
  });

  test('the larger source supplies both score and cards', () async {
    final moreArchive = await _match(archivePages: archive, broadcasts: 1);
    expect(moreArchive.games, hasLength(4));
    expect(moreArchive.games.first.source, GameSource.gamebase);
    final moreBroadcast = await _match(archivePages: archive, broadcasts: 5);
    expect(moreBroadcast.games, hasLength(5));
    expect(moreBroadcast.score.total.aWins, 5);
    expect(moreBroadcast.games.first.source, GameSource.supabase);
  });

  test('either service can supply games if the other fails', () async {
    final archived = await _match(archivePages: archive, broadcasts: null);
    expect(archived.games, hasLength(4));
    final relayed = await _match(archivePages: null, broadcasts: 2);
    expect(relayed.games, hasLength(2));
    // The page says so: the score may miss games.
    expect([archived.incomplete, relayed.incomplete], [true, true]);
  });

  test("a game the archive does not have yet counts on top, once", () async {
    final rows = [
      [..._pages(archive), _row('last', 2026)],
    ];
    // Another day: the archive's newest game is not this one.
    final fresh = await _match(
      archivePages: rows,
      broadcasts: 1,
      day: DateTime(2026, 1, 9),
    );
    expect(fresh.incomplete, isFalse);
    expect(fresh.games.first.gameId, 'broadcast-0');
    expect(fresh.score.total.aWins, 1);
    expect(fresh.score.total.games, 6);

    // The same game from both sources: Carlsen beat Kasparov with White.
    final both = await _match(
      archivePages: [
        [
          ..._pages(archive),
          {..._row('last', 2026), 'color': 'white', 'outcome': 'win'},
        ],
      ],
      broadcasts: 1,
      day: DateTime(2026, 1, 2),
    );
    expect(both.score.total.games, 5);
    expect(both.score.total.aWins, 1);
    expect(both.games.any((g) => g.gameId == 'broadcast-0'), isFalse);
  });

  test('a swap reads nothing again, a missing source is asked again', () async {
    final reads = <String>[];
    List<List<Map<String, dynamic>>>? pages;
    final container = _container(() => pages, _Broadcasts(1), reads: reads);
    final swapped = VersusPair(_pair.b, _pair.a);
    final partial = await container.read(versusResultProvider(_pair).future);
    expect(partial.incomplete, isTrue);

    pages = archive;
    final whole = await container.read(versusResultProvider(swapped).future);
    expect(whole.incomplete, isFalse);
    expect(whole.score.total.aWins, 2);
    expect(whole.score.aAsWhite.aWins, 2);
    final asked = reads.length;
    container.invalidate(versusResultProvider(_pair));
    final back = await container.read(versusResultProvider(_pair).future);
    expect(back.score.total.bWins, 2);
    expect(back.score.aAsBlack.bWins, 2);
    expect(reads, hasLength(asked));
  });

  test('an unavailable source does not establish an empty matchup', () async {
    await expectLater(
      _match(archivePages: null, broadcasts: 0),
      throwsA(isA<DioException>()),
    );
    await expectLater(
      _match(archivePages: [[]], broadcasts: null),
      throwsStateError,
    );
    expect((await _match(archivePages: [[]], broadcasts: 0)).games, isEmpty);
  });
}
