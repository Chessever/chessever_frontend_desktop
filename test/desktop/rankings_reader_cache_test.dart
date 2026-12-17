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

  test(
    'country profiles require a public path for the exact FIDE identity',
    () {
      String? path(Object? value) =>
          RankedPlayer.fromJson({
            'fideid': 42,
            'name': 'García, José',
            'profilePath': value,
          }).countryProfilePath;
      const valid = '/player/jose-garcia/42';
      expect(path(valid), valid);
      expect(path('$valid/overview'), valid);
      for (final invalid in [
        null,
        false,
        '/player/jose-garcia/43',
        'https://example.org$valid',
        '//example.org$valid',
        '/player/../42',
        '$valid?redirect=other',
        '$valid-reused',
        '$valid/games',
      ]) {
        expect(path(invalid), isNull, reason: '$invalid');
      }
    },
  );

  group('publication-backed rankings', () {
    final rapid = rankingCategory(RankingList.rapid, RankingGroup.women);
    final query = (
      category: rapid.slug,
      country: null,
      list: rapid.list,
      all: false,
    );
    final disk = <String, String>{};
    final calls = <Uri>[];
    var now = DateTime.utc(2026, 12, 1);
    var version = 'a' * 64;
    var federationVersion = 'f' * 64;
    var policy = 'public';
    var count = 5;
    var unavailable = false;
    var verified = true;
    var legacy = false;
    Object? summary;
    String? profile(int i) => i == 1 ? null : '/player/player-$i/$i';
    RankingsReader open({
      bool denied = false,
      String release = '',
    }) => RankingsReader(
      MockClient((request) async {
        calls.add(request.url);
        final endpoint = request.url.pathSegments.last;
        if (endpoint == 'publication') {
          if (unavailable) return http.Response('', 503);
          return http.Response(
            jsonEncode({'players': version, 'federations': federationVersion}),
            200,
          );
        }
        final directory = endpoint == 'federations';
        final country = request.url.pathSegments.contains('country');
        return http.Response(
          jsonEncode(
            directory
                ? {
                  'federations': [
                    for (final (i, code)
                        in 'POL USA IND ARM FRA CHN ENG UKR GER UZB HUN'
                            .split(' ')
                            .indexed)
                      {
                        'code': code,
                        'slug': code.toLowerCase(),
                        'name': code,
                        'rank': i + 1,
                        'topTenAverage':
                            federationVersion.startsWith('f') ? 2700 : 2701,
                      },
                  ],
                }
                : {
                  if (country)
                    'rankingSummary':
                        endpoint == 'IND'
                            ? summary
                            : {
                              'title': countryRankingTitle(
                                endpoint,
                                RankingList.values.byName(
                                  request.url.queryParameters['list'] ??
                                      'classical',
                                ),
                                request.url.queryParameters['scope'] == 'all',
                              ),
                              'description': 'Summary for $endpoint',
                            },
                  'players': [
                    for (var i = 1; i <= count; i++)
                      {
                        'fideid': i,
                        'name': 'Player $i',
                        if (!legacy && country) 'profilePath': profile(i),
                        'rank': i,
                        'rating': 2800 - i,
                        'rapid_rating':
                            version.startsWith('a') ? 2700 - i : 2710 - i,
                        'blitz_rating': 2600 - i,
                        'birthday': 1990,
                        'flag': 'i',
                        'peak_rating': 2801,
                        'peak_rating_period': '2025-11-01',
                      },
                  ],
                  'nextCursor': 'second-page',
                },
          ),
          200,
          headers: {
            'content-type': 'application/json; charset=utf-8',
            if (verified)
              'X-Ranking-Revision': directory ? federationVersion : version,
            'Cache-Control': policy,
          },
        );
      }),
      base,
      now: () => now,
      previews: RankingPreviews(
        release: release,
        now: () => now,
        read: (key) => denied ? throw StateError('denied') : disk[key],
        write: (key, value) {
          if (denied) throw StateError('denied');
          disk[key] = value;
        },
        remove: disk.remove,
      ),
    );
    setUp(() {
      disk.clear();
      calls.clear();
      now = DateTime.utc(2026, 12, 1);
      version = 'a' * 64;
      federationVersion = 'f' * 64;
      count = 5;
      policy = 'public';
      unavailable = false;
      verified = true;
      legacy = false;
      summary = {
        'title': 'Top Chess Players in India – FIDE Classical Rankings',
        'description': 'First-page ranking summary',
      };
    });

    String seed({DateTime? saved, int rows = 5}) => jsonEncode({
      'saved': (saved ?? now).millisecondsSinceEpoch,
      'revision': 'a' * 64,
      'cards': {
        for (final category in rankingCategories.values.where(
          (c) => c.group != null,
        ))
          category.slug: [
            for (int i = 1; i <= rows; i++)
              {
                'fideid': i,
                'name': 'Bundled $i',
                'rating': 2800 - i,
                'rapid_rating': 2700 - i,
                'blitz_rating': 2600 - i,
              },
          ],
      },
      'federations': [
        for (final (i, code)
            in 'POL USA IND ARM FRA CHN ENG UKR GER UZB'.split(' ').indexed)
          {'code': code, 'rank': i + 1, 'topTenAverage': 2700 - i},
      ],
    });

    test(
      'new browser paints all groups before one shared check and saves only confirmed cards',
      () async {
        final reader = open(release: seed());
        final groups = rankingCategories.values.where((c) => c.group != null);
        for (final category in groups) {
          expect(reader.previews.players(category)!.last.name, 'Bundled 5');
        }
        expect(reader.previews.releaseTopTen()!.first.slug, 'poland');
        expect(reader.previews.federations(), isNull);
        expect(reader.previews.page(query), isNull);
        expect(calls, isEmpty);
        expect(disk, isEmpty);
        await Future.wait(groups.map(reader.preview));
        expect(calls.map((u) => u.pathSegments.last), ['publication']);
        expect(disk, hasLength(12));
        expect((await reader.federations()), hasLength(11));
        expect(calls.last.pathSegments.last, 'federations');
      },
    );

    test(
      'a changed publication supersedes the build and survives reload',
      () async {
        version = 'b' * 64;
        final release = seed();
        final reader = open(release: release);
        expect(reader.previews.players(rapid)!.first.rapid, 2699);
        expect((await reader.preview(rapid)).first.rapid, 2709);
        expect(calls.map((u) => u.pathSegments.last), [
          'publication',
          rapid.slug,
        ]);
        expect(
          open(release: release).previews.players(rapid)!.first.rapid,
          2709,
        );
      },
    );

    test(
      'an unusable build or failed check leaves live lists available',
      () async {
        for (final release in [
          '{',
          seed(rows: 4),
          seed(saved: now.add(const Duration(days: 1))),
          seed(saved: now.subtract(const Duration(days: 35))),
        ]) {
          expect(open(release: release).previews.players(rapid), isNull);
        }
        final dec = seed(saved: DateTime.utc(2026, 12, 31));
        now = DateTime.utc(2027);
        final reader = open(release: dec, denied: true);
        expect(reader.previews.releaseTopTen(), isNull);
        expect(
          reader.previews.players(
            rankingCategory(RankingList.blitz, RankingGroup.girls),
          ),
          isNull,
        );
        expect(reader.previews.players(rapid)!.first.name, 'Bundled 1');
        unavailable = true;
        expect((await reader.preview(rapid)).first.name, 'Player 1');
        expect(calls.map((u) => u.pathSegments.last), [
          'publication',
          rapid.slug,
        ]);
      },
    );

    test(
      'one marker confirms cards, full directory and country across months',
      () async {
        Future<void> visit(RankingsReader reader) async {
          await Future.wait<Object>([
            reader.preview(rapid),
            reader.federations(),
            reader.players(_country(list: RankingList.rapid)),
          ]);
        }

        await visit(open());
        expect(calls, hasLength(3));
        expect(calls.any((uri) => uri.query == 'limit=5'), isTrue);
        calls.clear();
        now = DateTime.utc(2027, 1, 3);
        final reader = open();
        expect(reader.previews.players(rapid), hasLength(5));
        expect(reader.previews.federations(), hasLength(11));
        final cached = reader.previews.page(_country(list: RankingList.rapid))!;
        expect(cached.nextCursor, 'second-page');
        expect(cached.players.first.profilePath, isNull);
        expect(cached.players[1].profilePath, '/player/player-2/2');
        expect(cached.players.first.classicalPeak.rating, 2801);
        expect(
          cached.players.first.classicalPeak.period,
          DateTime(2025, 11, 1),
        );
        expect(cached.players.first.inactive, isTrue);
        await visit(reader);
        expect(calls.map((u) => u.pathSegments.last), ['publication']);
        // A correction during the same month changes only the player lists.
        calls.clear();
        now = now.add(const Duration(hours: 2));
        version = 'b' * 64;
        await visit(reader);
        expect(
          calls.map((u) => u.pathSegments.last),
          unorderedEquals(['publication', rapid.slug, 'POL']),
        );
        expect(reader.previews.players(rapid)!.first.rapid, 2709);
        expect(
          reader.previews
              .page(_country(list: RankingList.rapid))!
              .players
              .first
              .rapid,
          2709,
        );
        calls.clear();
        federationVersion = 'c' * 64;
        await visit(open());
        expect(calls.map((u) => u.pathSegments.last), [
          'publication',
          'federations',
        ]);
        expect(open().previews.federations()!.first.average, 2701);
      },
    );

    test(
      'only complete country summaries persist with their original list',
      () async {
        final india = _country(code: 'IND', list: RankingList.rapid);
        const title = 'Top Chess Players in India – FIDE Rapid Rankings';
        for (final invalid in [
          null,
          1,
          summary,
          {'title': title, 'description': '  '},
          {'title': title, 'description': 's' * 401},
        ]) {
          summary = invalid;
          final page = await open().players(india);
          expect(page.summary, isNull);
          expect(page.players, hasLength(5));
          expect(open().previews.page(india), isNull);
        }
        const text = 'Two players share the highest rapid rating.';
        summary = {'title': title, 'description': text};
        final reader = open();
        expect((await reader.players(india)).summary, text);
        expect((await reader.players(india, cursor: 'next')).summary, isNull);
        expect((await reader.players(india, search: 'name')).summary, isNull);
        expect((await reader.players(_country())).summary, 'Summary for POL');
        expect(open().previews.page(_country(code: 'IND')), isNull);
        expect(open().previews.page(india)?.summary, text);
        calls.clear();
        expect((await open().players(india)).summary, text);
        expect(calls.map((u) => u.pathSegments.last), ['publication']);
      },
    );

    test(
      'a legacy country response cannot pin rows without paths to the current revision',
      () async {
        legacy = true;
        final reader = open();
        final rows = await reader.players(_country());
        expect(rows.players, hasLength(5));
        expect(reader.previews.page(_country()), isNull);
        legacy = false;
        final refreshed = await open().players(_country());
        expect(refreshed.players[1].countryProfilePath, '/player/player-2/2');
        expect(calls.map((u) => u.pathSegments.last), ['POL', 'POL']);
      },
    );

    test(
      'country lists are bounded and isolated by country, list and scope',
      () async {
        final reader = open();
        await reader.players(_country());
        expect(reader.previews.page(_country(all: true)), isNull);
        expect(reader.previews.page(_country(list: RankingList.blitz)), isNull);
        expect(reader.previews.page(_country(code: 'IND')), isNull);
        for (final code in 'USA NOR ENG IND FRA CHN ARM UKR GER HUN UZB ESP'
            .split(' ')) {
          await reader.players(_country(code: code));
        }
        expect(disk.keys.where((key) => key.contains('.page.')), hasLength(12));
        expect(open().previews.page(_country()), isNull);
        expect(open().previews.page(_country(code: 'ESP')), isNotNull);
      },
    );

    test(
      'unversioned country pages paint briefly without being persisted',
      () async {
        verified = false;
        final reader = open();
        final blitz = _country(list: RankingList.blitz);
        final page = await reader.players(blitz);
        expect(reader.previews.page(blitz)?.players, same(page.players));
        expect(disk, isEmpty);
        now = now.add(const Duration(seconds: 30));
        expect(reader.previews.page(blitz), isNull);
        expect(await reader.players(blitz), isNotNull);
        expect(calls, hasLength(2));
        for (final value in ['private', 'no-store', 'no-cache']) {
          policy = value;
          final restricted = open();
          await restricted.players(blitz);
          expect(restricted.previews.page(blitz), isNull);
        }
      },
    );

    test('only verified public first pages can persist', () async {
      final reader = open();
      await reader.players(query, limit: 5, cursor: 'next');
      await reader.players(query, limit: 5, search: 'private');
      await reader.players((
        category: rapid.slug,
        country: null,
        list: rapid.list,
        all: true,
      ), limit: 5);
      for (final value in ['private', 'no-store', 'no-cache']) {
        policy = value;
        await open().preview(rapid);
        await open().players(_country());
      }
      policy = 'public';
      version = 'not-a-publication';
      await open().preview(rapid);
      await open().players(_country());
      expect(disk, isEmpty);
    });

    test('only age-based lists roll over in January', () async {
      final junior = rankingCategory(RankingList.blitz, RankingGroup.juniors);
      final reader = open();
      await reader.preview(junior);
      await reader.preview(rapid);
      now = DateTime.utc(2027);
      expect(reader.previews.players(junior), isNull);
      expect(reader.previews.players(rapid), hasLength(5));
    });

    test(
      'failed version checks and bad responses keep the verified copy',
      () async {
        final limited = open(denied: true);
        await limited.preview(rapid);
        expect(limited.previews.players(rapid), hasLength(5));
        expect(disk, isEmpty);
        await open().preview(rapid);
        final key = disk.keys.single;
        final original = disk[key]!;
        unavailable = true;
        calls.clear();
        expect(await open().preview(rapid), hasLength(5));
        expect(calls.single.pathSegments.last, 'publication');
        unavailable = false;
        version = 'b' * 64;
        count = 2;
        expect(await open().preview(rapid), hasLength(5));
        expect(disk[key], original);
        final decoded = jsonDecode(original) as Map<String, dynamic>;
        for (final damaged in [
          '{',
          'x' * 8193,
          jsonEncode({...decoded, 'saved': now.millisecondsSinceEpoch + 1000}),
          jsonEncode({...decoded, 'rows': List.filled(5, decoded['rows'][0])}),
          jsonEncode({...decoded, 'revision': 'invalid'}),
        ]) {
          disk[key] = damaged;
          expect(open().previews.players(rapid), isNull);
        }
      },
    );

    test(
      'a temporary fallback cannot replace verified cards or standings',
      () async {
        final reader = open();
        await reader.preview(rapid);
        await reader.federations();
        now = now.add(const Duration(hours: 1));
        version = 'b' * 64;
        federationVersion = 'c' * 64;
        verified = false;
        expect((await reader.preview(rapid)).first.rapid, 2699);
        policy = 'no-store';
        expect((await reader.federations()).first.average, 2700);
        expect(reader.previews.players(rapid)!.first.rapid, 2699);
        expect(reader.previews.federations()!.first.average, 2700);
      },
    );
  });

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
