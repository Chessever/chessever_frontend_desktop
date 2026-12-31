import 'dart:convert';
import 'dart:typed_data';

import 'package:chessever/desktop/widgets/memorial_player_about_view.dart';
import 'package:chessever/providers/favorite_players_provider.dart';
import 'package:chessever/repository/favorites/models/favorite_player.dart';
import 'package:chessever/repository/gamebase/gamebase_repository.dart';
import 'package:chessever/repository/gamebase/memorial_player.dart';
import 'package:chessever/repository/gamebase/memorial_player_about.dart';
import 'package:chessever/repository/gamebase/memorial_player_local_search.dart';
import 'package:chessever/repository/gamebase/memorial_tree_scope.dart';
import 'package:chessever/screens/player_profile/player_profile_data_source.dart';
import 'package:chessever/screens/player_profile/provider/player_profile_provider.dart';
import 'package:chessever/screens/favorites/story/favorite_stories_provider.dart';
import 'package:chessever/screens/standings/player_standing_model.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// A games service that lists no Memorial player, only regular ones.
class _UnlistedMemorialAdapter implements HttpClientAdapter {
  final List<String> paths = [];

  @override
  void close({bool force = false}) {}

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final path = options.uri.path;
    paths.add(path);
    final body = switch (path) {
      '/api/player' => {
        'data': [
          {
            'id': 'regular-novikov',
            'fideId': '14100037',
            'name': 'Novikov, Igor',
            'gender': 'MALE',
            'fed': 'USA',
          },
        ],
      },
      '/api/player/regular-novikov/games' => {
        'data': [
          {'id': 'game-1'},
        ],
      },
      '/api/player/regular-novikov/stats' => {
        'data': {
          'totals': {'games': 1226},
        },
      },
      _ => null,
    };
    return ResponseBody.fromString(
      jsonEncode(body ?? {'status': 'error'}),
      body == null ? 404 : 200,
      headers: {
        'content-type': ['application/json'],
      },
    );
  }
}

FavoritePlayer favorite({
  required String id,
  required String name,
  String? fideId,
  String? memorialSourceIdentity,
}) {
  final now = DateTime.utc(2026, 8, 25);
  return FavoritePlayer(
    id: id,
    userId: 'test-user',
    fideId: fideId,
    playerName: name,
    metadata: {
      if (memorialSourceIdentity != null)
        'memorialSourceIdentity': memorialSourceIdentity,
    },
    createdAt: now,
    updatedAt: now,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a Memorial player\'s age counts birthdays, never guesses one', () {
    expect(memorialAge('1943-03-09', '2008-01-17'), 64);
    expect(memorialAge('1936-11-09', '1992-06-28'), 55);
    expect(memorialAge('1943-03-09', '2008-03-09'), 65);
    expect(memorialAge('1943', '2008-01-17'), isNull);
    expect(memorialAge('1963-01-01', '2023-02-07'), isNull);
    expect(memorialAge(null, '2008-01-17'), isNull);
    expect(memorialAge('2008-01-17', '1943-03-09'), isNull);
  });

  test('a Memorial peak opens the rankings of its month', () {
    expect(memorialPeakMonth('July 1999'), '1999-07');
    expect(memorialPeakMonth('Jan 2012'), '2012-01');
    expect(memorialPeakMonth('1970'), isNull);
    expect(memorialPeakMonth(null), isNull);
  });

  group('Memorial player identity', () {
    test('Favorites shows each followed person once, and loses nobody', () {
      PlayerStandingModel saved(String name, int? fideId, [String? record]) =>
          PlayerStandingModel(
            countryCode: '',
            title: null,
            name: name,
            score: 0,
            scoreChange: 0,
            matchScore: null,
            fideId: fideId,
            memorialSourceIdentity: record,
          );
      final people = storyPeople([
        // Older builds saved the title with the name, and a blank record.
        saved('Carlsen, Magnus', 1503014, ''),
        saved('GM Carlsen, Magnus', 1503014),
        // Two records of the past that share a FIDE ID, and with it a photo.
        saved('Novikov, Igor', 14100037, 'memorial:one'),
        saved('Novikov, Ilya', 14100037, 'memorial:two'),
        saved('GM Tal, Mikhail', null),
      ]);
      expect(people.map((player) => player.name), [
        'Carlsen, Magnus',
        'Novikov, Igor',
        'Novikov, Ilya',
        'GM Tal, Mikhail',
      ]);
      // The page finds the saved player again by the same key.
      for (final player in people) {
        expect(storyPlayerOf(player).key, storyKeyOf(player));
      }
    });

    test(
      'Favorites does not read every player again while the page is open',
      () {
        final start = DateTime.utc(2026, 12, 30, 14);
        final cache =
            FavoriteStoryCache()..games[1] = (at: start, games: const []);
        DateTime after(int minutes) => start.add(Duration(minutes: minutes));
        expect(cache.gamesDue(2, visit: start, now: start), isTrue);
        expect(cache.gamesDue(1, visit: start, now: after(10)), isFalse);
        expect(cache.gamesDue(1, visit: after(31), now: after(31)), isTrue);
      },
    );

    test('opening-tree scope round-trips without pretending to be a UUID', () {
      const sourceIdentity = 'memorial:memorial-e03cdf6af47b368c';
      final scope = memorialTreeScopeKey(sourceIdentity);

      expect(scope, 'memorial-source:memorial%3Amemorial-e03cdf6af47b368c');
      expect(memorialSourceIdentityFromTreeScope(scope), sourceIdentity);
      expect(
        memorialSourceIdentityFromTreeScope('ordinary-player-uuid'),
        isNull,
      );
    });

    test('same common name does not merge distinct no-ID identities', () {
      final ordinaryIvanov = favorite(id: 'ordinary', name: 'Ivanov, Igor');
      final memorialIvanov = favorite(
        id: 'memorial-a',
        name: 'Ivanov, Igor',
        memorialSourceIdentity: 'memorial:memorial-aaaaaaaaaaaaaaaa',
      );

      expect(
        favoritePlayerMatchesIdentity(
          ordinaryIvanov,
          playerName: 'Ivanov, Igor',
          memorialSourceIdentity: 'memorial:memorial-aaaaaaaaaaaaaaaa',
        ),
        isFalse,
      );
      expect(
        favoritePlayerMatchesIdentity(
          memorialIvanov,
          playerName: 'Ivanov, Igor',
          memorialSourceIdentity: 'memorial:memorial-bbbbbbbbbbbbbbbb',
        ),
        isFalse,
      );
    });

    test('removing a player takes every row of theirs and nobody else', () {
      List<String> removed(
        List<FavoritePlayer> rows, {
        String? fideId,
        required String name,
        String? memorial,
      }) => [
        for (final row in favoriteRowsToRemove(
          rows,
          fideId: fideId,
          playerName: name,
          memorialSourceIdentity: memorial,
        ))
          row.id,
      ];

      final rows = [
        favorite(id: 'plain', name: 'Carlsen, Magnus', fideId: '1503014'),
        favorite(id: 'titled', name: 'GM Carlsen, Magnus', fideId: '1503014'),
        favorite(id: 'zero-a', name: 'Junior, Anna', fideId: '0'),
        favorite(id: 'zero-b', name: 'Junior, Ben', fideId: '0'),
      ];
      expect(removed(rows, name: 'Carlsen, Magnus'), ['plain', 'titled']);
      expect(removed(rows, fideId: '0', name: 'Junior, Anna'), ['zero-a']);

      const memorial = 'memorial:memorial-aaaaaaaaaaaaaaaa';
      final twice = [
        favorite(id: 'a', name: 'Tal, M', memorialSourceIdentity: memorial),
        favorite(
          id: 'b',
          name: 'Tal, Mihail',
          memorialSourceIdentity: memorial,
        ),
        favorite(id: 'other', name: 'Tal, M'),
      ];
      expect(removed(twice, name: 'Tal, M', memorial: memorial), ['a', 'b']);
    });

    test('a valid shared FIDE ID unifies the established player identity', () {
      final fischer = favorite(
        id: 'fischer',
        name: 'Fischer, Robert James',
        fideId: '2000016',
      );
      expect(
        favoritePlayerMatchesIdentity(
          fischer,
          fideId: '2000016',
          playerName: 'Fischer, Robert James',
          memorialSourceIdentity: '2000016',
        ),
        isTrue,
      );
    });

    test('portrait URL uses natural-order, diacritic-safe memorial slugs', () {
      expect(
        memorialPlayerPhotoUrl(
          playerName: 'Spassky, Boris V.',
          sourceIdentity: 'spassky',
        ),
        'https://chessever.com/images/memorial/players/boris-spassky.webp',
      );
      expect(
        memorialPlayerPhotoUrl(
          playerName: 'Tal, Mikhail N.',
          sourceIdentity: 'tal',
        ),
        endsWith('/mikhail-n-tal.webp'),
      );
      expect(
        memorialPlayerPhotoUrl(
          playerName: 'Tal, Mikhail',
          sourceIdentity: 'memorial:memorial-e03cdf6af47b368c',
        ),
        'https://chessever.com/images/memorial/players/mikhail-tal.webp',
      );
      expect(
        memorialPlayerPhotoUrl(
          playerName: 'Hernández Onna, Román',
          sourceIdentity: '3500063',
        ),
        'https://chessever.com/images/memorial/players/roman-hernandez-onna.webp',
      );
      expect(
        memorialPlayerPhotoUrl(
          playerName: 'Tal, Mikhail',
          sourceIdentity: null,
        ),
        isNull,
      );
    });
  });

  group('Bundled Memorial search', () {
    test('finds a no-FIDE legend in natural name order', () async {
      final results = await searchBundledMemorialPlayers(query: 'Mikhail Tal');

      expect(results, isNotEmpty);
      expect(results.first.player.name, 'Tal, Mikhail');
      expect(
        results.first.player.sourceIdentity,
        'memorial:memorial-e03cdf6af47b368c',
      );
      expect(results.first.player.fideId, isNull);
    });

    test(
      'supports reviewed aliases and FIDE IDs without a network lookup',
      () async {
        final aliasResults = await searchBundledMemorialPlayers(
          query: 'Bill Goichberg',
        );
        final fideResults = await searchBundledMemorialPlayers(
          query: '2000016',
        );

        expect(aliasResults.first.player.name, 'Goichberg, William');
        expect(aliasResults.first.matchedText, 'Bill Goichberg');
        expect(fideResults.first.player.name, 'Fischer, Robert James');
        expect(bundledMemorialCatalogLoadCount, 1);
      },
    );

    test(
      'canonicalizes duplicate catalog rows by reviewed source identity',
      () async {
        final results = await searchBundledMemorialPlayers(query: 'Rantanen');

        expect(results, hasLength(1));
        expect(results.single.player.name, 'Rantanen, Yrjö');
        expect(results.single.player.routeId, '500038');
        expect(results.single.player.hasGames, isTrue);
      },
    );
  });

  test(
    'a Memorial player the games service does not list keeps their games',
    () async {
      final adapter = _UnlistedMemorialAdapter();
      final repository = GamebaseRepository(
        Dio()..httpClientAdapter = adapter,
        baseUrl: 'https://example.test',
      );

      for (var visit = 0; visit < 2; visit++) {
        final games = await repository.getMemorialPlayerGames(
          sourceIdentity: '14100037',
        );
        expect((games['data'] as List).single['id'], 'game-1');
      }
      expect(adapter.paths, [
        '/api/player/memorial/14100037/games',
        '/api/player',
        '/api/player/regular-novikov/games',
        '/api/player/regular-novikov/games',
      ]);

      // That list carries no total, so the count must come from the stats.
      final container = ProviderContainer(
        overrides: [gamebaseRepositoryProvider.overrideWithValue(repository)],
      );
      addTearDown(container.dispose);
      final summary = await container.read(
        twicProfileSummaryProvider(
          const PlayerProfileKey(
            fideId: 14100037,
            playerName: 'Novikov, Igor',
            source: PlayerProfileDataSource.twic,
            memorialSourceIdentity: '14100037',
          ),
        ).future,
      );
      expect(summary?.totalGames, 1226);

      // Lisa Lane never had a FIDE ID: an empty list, not an error page.
      final none = await repository.getMemorialPlayerGames(
        sourceIdentity: 'memorial:memorial-c59db127d660f8fa',
      );
      expect(none['data'], isEmpty);
      expect((none['metadata'] as Map)['hasMore'], isFalse);
    },
  );

  group('Bundled Memorial overview', () {
    test('loads authored biography for a no-FIDE identity', () async {
      final overview = await loadBundledMemorialPlayerOverview(
        'memorial:memorial-e03cdf6af47b368c',
      );

      expect(overview, isNotNull);
      expect(overview!.player.name, 'Tal, Mikhail');
      expect(overview.player.birthDate, '1936-11-09');
      expect(overview.player.deathDate, '1992-06-28');
      expect(
        overview.about?.summary.join(' '),
        contains('World Chess Champion'),
      );
      expect(overview.about?.achievements, isNotEmpty);
    });

    test('loads authored biography for a numeric identity', () async {
      final overview = await loadBundledMemorialPlayerOverview('2000016');

      expect(overview, isNotNull);
      expect(overview!.player.name, 'Fischer, Robert James');
      expect(overview.about?.sources.first.url.host, 'en.wikipedia.org');
      expect(
        overview.about?.summary.join(' '),
        contains('eleventh World Chess Champion'),
      );
    });
  });
}
