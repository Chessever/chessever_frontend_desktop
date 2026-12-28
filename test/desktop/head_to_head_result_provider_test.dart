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
  _Broadcasts(this.count, {this.withoutMoves = false});
  final int? count;
  final bool withoutMoves;

  @override
  Future<({List<Games> games, Map<String, String> lichessIds, int rawFetched})>
  getHeadToHeadGamesPage({
    List<int>? fideIds,
    List<String>? federations,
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
    return (
      games: games,
      lichessIds: const <String, String>{},
      rawFetched: games.length,
    );
  }
}

Future<VersusResult> _match({
  required List<List<Map<String, dynamic>>>? archivePages,
  required int? broadcasts,
  OfficialRoundResultsRepository? rounds,
}) {
  final dio = Dio();
  dio.interceptors.add(
    InterceptorsWrapper(
      onRequest: (request, handler) {
        final query = request.queryParameters;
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
      gameRepositoryProvider.overrideWithValue(
        _Broadcasts(broadcasts, withoutMoves: rounds != null),
      ),
      if (rounds != null)
        officialRoundResultsRepositoryProvider.overrideWithValue(rounds),
    ],
  );
  addTearDown(container.dispose);
  return container.read(versusResultProvider(_pair).future);
}

class _CountryBroadcasts extends Fake implements GameRepository {
  DateTime? played = DateTime(2024, 7, 11);
  bool fail = false;
  final offsets = <int>[];

  @override
  Future<({List<Games> games, Map<String, String> lichessIds, int rawFetched})>
  getHeadToHeadGamesPage({
    List<int>? fideIds,
    List<String>? federations,
    required int limit,
    required int offset,
  }) async {
    if (fail) throw StateError('broadcast unavailable');
    expect(federations, ['USA', 'RUS']);
    offsets.add(offset);
    return (
      games: [
        if (offset == 3000)
          Games(
            id: 'relay-id',
            dateStart: played,
            gameDay: DateTime(2025, 6, 10),
            roundId: 'round',
            roundSlug: 'round',
            tourId: 'tour',
            tourSlug: 'event',
            status: '1-0',
            lastMove: 'e2e4',
            players: [
              for (final fed in ['USA', 'RUS'])
                Player(
                  name: fed,
                  fideId: 1,
                  title: '',
                  fed: fed,
                  rating: 0,
                  clock: 0,
                  team: '',
                ),
            ],
          ),
      ],
      lichessIds: const <String, String>{},
      rawFetched: offset < 3000 ? limit : 1,
    );
  }
}

class _CountryArchive extends Fake implements GamebaseRepository {
  var fail = false;
  var covered = <String>[];
  String? eligibleSince;
  Map<String, dynamic> firstScore = {};
  final calls = <Map<String, dynamic>>[];
  @override
  Future<Map<String, dynamic>> getFederationGames(
    Map<String, dynamic> query,
  ) async {
    calls.add(query);
    if (fail) throw StateError('archive unavailable');
    final older = query['after'] != null || query['query'] == '1996';
    final rows = [
      <String, dynamic>{
        ..._row(older ? _b : _a, older ? 1996 : 2010),
        'whiteFed': 'RUS',
        'blackFed': 'USA',
        if (!older) ...firstScore,
      },
    ];
    final all = [
      {'whiteFed': 'USA', 'result': 'B', 'pool': 'blitz', 'count': 12000},
      {'whiteFed': 'RUS', 'result': 'D', 'pool': 'standard', 'count': 2000},
    ];
    return {
      'data': rows,
      'next': older ? null : {'day': '2010-01-01', 'id': _a},
      if (query['after'] == null) 'overall': all,
      'coveredBroadcastIds': covered,
      'eligibleSince': eligibleSince,
      if (query['after'] == null)
        'tally': query['query'] == '1996' ? [all.last] : all,
    };
  }
}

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

  test(
    'country archives must advertise verified federation evidence',
    () async {
      final dio = Dio();
      var verified = false;
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (request, handler) {
            handler.resolve(
              Response(
                requestOptions: request,
                data: {
                  'status': 'success',
                  'data': [],
                  'overall': [],
                  'tally': [],
                  'coveredBroadcastIds': [],
                  if (verified) 'evidencePolicy': 'corroborated-v1',
                },
              ),
            );
          },
        ),
      );
      final repo = GamebaseRepository(dio, baseUrl: 'https://example.invalid');
      final query = {'sideA': 'USA', 'sideB': 'RUS'};
      await expectLater(repo.getFederationGames(query), throwsFormatException);
      verified = true;
      expect((await repo.getFederationGames(query))['data'], isEmpty);
    },
  );

  test(
    'a reviewed country card keeps its moves and month-only date across pages',
    () async {
      const pgn = '[Date "2010.01.??"]\n[Result "1/2-1/2"]\n\n1. e4 e5 1/2-1/2';
      final archive =
          _CountryArchive()
            ..firstScore = {
              'date': null,
              'sortDay': '2010-01-01',
              'reviewedPgn': pgn,
            };
      final container = ProviderContainer(
        overrides: [
          gameRepositoryProvider.overrideWithValue(_CountryBroadcasts()),
          gamebaseRepositoryProvider.overrideWithValue(archive),
        ],
      );
      addTearDown(container.dispose);
      final provider = versusResultProvider(
        VersusPair(VersusSide.country('USA'), VersusSide.country('RUS')),
      );
      container.listen(provider, (_, _) {});
      final first = await container.read(provider.future);
      expect(archive.calls.single['includeReviewedScores'], true);
      final reviewed = first.games.singleWhere((g) => g.gameId == _a);
      expect(reviewed.lastMoveTime, isNull);
      expect(reviewed.pgn, pgn);
      expect(reviewed.lastMove, 'e7e5');
      expect(reviewed.fen, isNotNull);
      await container.read(provider.notifier).loadMore();
      expect(container.read(provider).requireValue.games.map((g) => g.gameId), [
        'relay-id',
        _a,
        _b,
      ]);
    },
  );

  test(
    'countries score the full archive and page through older games',
    () async {
      final broadcasts = _CountryBroadcasts();
      final archive = _CountryArchive();
      final container = ProviderContainer(
        overrides: [
          gameRepositoryProvider.overrideWithValue(broadcasts),
          gamebaseRepositoryProvider.overrideWithValue(archive),
        ],
      );
      addTearDown(container.dispose);
      final pair = VersusPair(
        VersusSide.country('USA'),
        VersusSide.country('RUS'),
      );
      final provider = versusResultProvider(pair);
      container.listen(provider, (_, _) {});
      final first = await container.read(provider.future);
      expect(broadcasts.offsets.last, 3000);
      expect(archive.calls.single['broadcastIds'], ['relay-id']);
      expect(first.score.total.games, 14001);
      expect(first.score.aAsWhite.bWins, 12000);
      expect(first.score.aAsBlack.draws, 2000);
      expect(first.games.first.gameId, 'relay-id');
      expect(first.hasMore, isTrue);
      archive.fail = true;
      await expectLater(
        container.read(provider.notifier).loadMore(),
        throwsStateError,
      );
      archive.fail = false;
      await container.read(provider.notifier).loadMore();
      expect(archive.calls.last['after'], {'day': '2010-01-01', 'id': _a});
      final last = container.read(provider).requireValue;
      expect(
        last.games.map((g) => g.gameId),
        containsAll([_a, _b, 'relay-id']),
      );
      expect(last.score.total.games, 14001);
      expect(last.hasMore, isFalse);
      container.read(versusQueryProvider.notifier).state = '1996';
      final filtered = await container.read(provider.future);
      expect(archive.calls.last.containsKey('after'), isFalse);
      expect(filtered.score.total.games, 14001);
      expect(filtered.filteredScore!.total.games, 2000);
      expect(filtered.games.single.gameId, _b);
      expect(broadcasts.offsets.where((offset) => offset == 0), hasLength(1));
      archive.covered = ['relay-id'];
      container.invalidate(provider);
      final overlapping = await container.read(provider.future);
      expect(overlapping.score.total.games, 14000);
      archive.covered = [];
      archive.eligibleSince = '1992-02-15';
      broadcasts.played = DateTime(1972, 7, 11);
      container.invalidate(versusCountryBroadcastProvider(pair));
      expect((await container.read(provider.future)).score.total.games, 14000);
      archive.fail = true;
      container.invalidate(provider);
      final legacy = await container.read(provider.future);
      expect(legacy.missingCountrySource, MissingCountrySource.archive);
      expect(legacy.score.total.games, 0);
      broadcasts.played = null;
      container.invalidate(versusCountryBroadcastProvider(pair));
      expect((await container.read(provider.future)).score.total.games, 0);
      broadcasts.played = DateTime(2024, 7, 11);
      container.invalidate(versusCountryBroadcastProvider(pair));
      expect((await container.read(provider.future)).score.total.games, 1);
      archive.fail = false;
      broadcasts.fail = true;
      container.invalidate(versusCountryBroadcastProvider(pair));
      final archiveOnly = await container.read(provider.future);
      expect(archiveOnly.missingCountrySource, MissingCountrySource.broadcasts);
      expect(archiveOnly.score.total.games, 14000);
      archive.fail = true;
      container.invalidate(provider);
      await expectLater(container.read(provider.future), throwsStateError);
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
    expect(
      (await _match(archivePages: archive, broadcasts: null)).games,
      hasLength(4),
    );
    expect(
      (await _match(archivePages: null, broadcasts: 2)).games,
      hasLength(2),
    );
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
