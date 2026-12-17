import 'dart:async';
import 'dart:convert';

import 'package:chessever/desktop/rankings/rankings_location.dart';
import 'package:chessever/desktop/rankings/rankings_reader.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

const _category = (
  category: 'classical-rating-leaders',
  country: null,
  list: RankingList.classical,
  all: false,
);

RankingQuery _country({
  String code = 'POL',
  RankingList list = RankingList.classical,
  bool all = false,
}) => (category: null, country: code, list: list, all: all);

const _rows = {
  'players': [
    {'fideid': 1, 'name': 'Player', 'rank': 1},
  ],
  'nextCursor': 'second',
};
const _overview = {
  'ratedPlayers': 10,
  'grandmasters': 0,
  'women': 3,
  'juniors': 2,
  'events': [],
};

void main() {
  final base = rankingsApiBase(inBrowser: false);

  test('the live directory can correct, remove or add a federation', () async {
    final response = Completer<List<RankedFederation>>();
    final container = ProviderContainer(
      overrides: [
        rankedFederationsProvider.overrideWith((ref) => response.future),
      ],
    );
    addTearDown(container.dispose);
    final known = rankedCountryProvider('poland');
    final added = rankedCountryProvider('new-country');
    final removed = rankedCountryProvider('norway');
    for (final provider in [known, added, removed]) {
      container.listen(provider, (_, _) {});
    }
    final poland = container.read(known).requireValue!;
    expect(poland.code, 'POL');
    expect(poland.rank, isNull);
    expect(poland.average, isNull);
    expect(container.read(added).isLoading, isTrue);
    expect(container.read(removed).requireValue!.code, 'NOR');
    response.complete([
      RankedFederation.fromJson({
        'code': 'POL',
        'slug': 'poland',
        'name': 'Updated name',
        'rank': 8,
        'topTenAverage': 2645,
      }),
      RankedFederation.fromJson({
        'code': 'NEW',
        'slug': 'new-country',
        'name': 'New country',
      }),
    ]);
    await container.read(rankedFederationsProvider.future);
    final updated = container.read(known).requireValue!;
    expect(updated.name, 'Updated name');
    expect(updated.rank, 8);
    expect(updated.average, 2645);
    expect(container.read(added).requireValue!.code, 'NEW');
    expect(container.read(removed).requireValue, isNull);
  });

  test('a failed directory leaves known rows available for display', () async {
    final container = ProviderContainer(
      overrides: [
        rankedFederationsProvider.overrideWith(
          (ref) async => throw Exception('offline'),
        ),
      ],
    );
    addTearDown(container.dispose);
    final known = rankedCountryProvider('poland');
    container.listen(known, (_, _) {});
    await expectLater(
      container.read(rankedFederationsProvider.future),
      throwsException,
    );
    expect(container.read(known).requireValue!.code, 'POL');
    expect(container.read(rankedCountryProvider('unknown')).hasError, isTrue);
  });

  test(
    'concurrent reads and quick returns share parsed public pages',
    () async {
      final calls = <Uri>[];
      final reader = RankingsReader(
        MockClient((request) async {
          calls.add(request.url);
          final data = switch (request.url.pathSegments.last) {
            'federations' => {
              'federations': [
                {'code': 'POL', 'slug': 'poland', 'name': 'Poland'},
              ],
            },
            'overview' => _overview,
            _ => _rows,
          };
          return http.Response(jsonEncode(data), 200);
        }),
        base,
      );

      Future<List<Object>> open() => Future.wait([
        reader.federations(),
        reader.players(_category, limit: 3),
        reader.players(_category),
        reader.players(_country()),
        reader.federationOverview(_country()),
        reader.players(_country(list: RankingList.blitz)),
        reader.players(_country(all: true)),
        reader.federationOverview(_country(code: 'NOR')),
      ]);
      final pages = await Future.wait([open(), open()]);
      final back = await open();
      expect(calls, hasLength(8));
      expect(calls.toSet(), hasLength(8));
      final rows = back[3] as RankingPlayers;
      expect(rows.players, same((pages.first[3] as RankingPlayers).players));
      expect(rows.nextCursor, 'second');
      expect(() => rows.players[0] = rows.players[0], throwsUnsupportedError);
    },
  );

  test('revisits do not extend the 30-second lifetime', () async {
    var calls = 0;
    final start = DateTime.utc(2026);
    var now = start;
    final reader = RankingsReader(
      MockClient((request) async {
        calls++;
        return http.Response(jsonEncode(_rows), 200);
      }),
      base,
      now: () => now,
    );
    await reader.players(_country());
    now = start.add(const Duration(seconds: 29));
    await reader.players(_country());
    expect(calls, 1);
    now = start.add(const Duration(seconds: 30));
    await reader.players(_country());
    expect(calls, 2);
  });

  test(
    'search and later pages never share or replace the first page',
    () async {
      final calls = <Uri>[];
      final reader = RankingsReader(
        MockClient((request) async {
          calls.add(request.url);
          return http.Response(jsonEncode(_rows), 200);
        }),
        base,
      );
      for (var i = 0; i < 2; i++) {
        await reader.players(_country());
        await reader.players(_country(), search: 'Player');
        await reader.players(_country(), cursor: 'second');
      }
      expect(calls.map((uri) => uri.query), [
        '',
        'q=Player',
        'cursor=second',
        'q=Player',
        'cursor=second',
      ]);
    },
  );

  test('failed, invalid, empty and partial responses allow a retry', () async {
    final replies = [
      http.Response('', 503),
      http.Response('{', 200),
      http.Response('{"players":[]}', 200),
      http.Response(jsonEncode(_rows), 200),
      http.Response(jsonEncode({..._overview, 'women': null}), 200),
      http.Response(jsonEncode(_overview), 200),
    ];
    final reader = RankingsReader(
      MockClient((_) async => replies.removeAt(0)),
      base,
    );
    await expectLater(
      reader.players(_country()),
      throwsA(isA<http.ClientException>()),
    );
    await expectLater(reader.players(_country()), throwsFormatException);
    expect((await reader.players(_country())).players, isEmpty);
    expect((await reader.players(_country())).players.single.id, 1);
    expect((await reader.federationOverview(_country())).women, isNull);
    expect((await reader.federationOverview(_country())).women, 3);
    expect(replies, isEmpty);
  });

  test('a long browsing session evicts the oldest first page', () async {
    var calls = 0;
    final reader = RankingsReader(
      MockClient((request) async {
        calls++;
        return http.Response(jsonEncode(_rows), 200);
      }),
      base,
    );
    for (final code
        in 'POL NOR IND ESP NED USA CHN ARM LAT FRA GER ITA ENG CZE UKR AUS CAN'
            .split(' ')) {
      await reader.players(_country(code: code));
    }
    expect(calls, 17);
    await reader.players(_country(code: 'CAN'));
    expect(calls, 17);
    await reader.players(_country());
    expect(calls, 18);
  });
}
