import 'package:chessever/desktop/widgets/memorial_player_about_view.dart';
import 'package:chessever/providers/favorite_players_provider.dart';
import 'package:chessever/repository/favorites/models/favorite_player.dart';
import 'package:chessever/repository/gamebase/memorial_player.dart';
import 'package:chessever/repository/gamebase/memorial_player_about.dart';
import 'package:chessever/repository/gamebase/memorial_player_local_search.dart';
import 'package:chessever/repository/gamebase/memorial_tree_scope.dart';
import 'package:flutter_test/flutter_test.dart';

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

  group('Memorial player identity', () {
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
      expect(
        overview.about?.summary.join(' '),
        contains('eleventh World Chess Champion'),
      );
    });
  });
}
