import 'package:chessever/providers/country_dropdown_provider.dart';
import 'package:chessever/repository/supabase/game/game_repository.dart';
import 'package:chessever/repository/supabase/game/games.dart';
import 'package:chessever/screens/countrymen/provider/countrymen_combined_games_provider.dart';
import 'package:chessever/widgets/game_filter/game_filter_model.dart';
import 'package:country_picker/country_picker.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

void main() {
  final us = CountryService().findByCode('US')!;
  final day1 = DateTime(2026, 9, 14);
  final day2 = DateTime(2026, 9, 13);
  final day3 = DateTime(2026, 9, 12);
  final day4 = DateTime(2026, 9, 11);

  test(
    'rankings keep exact FIDE codes through date paging, search and retry',
    () async {
      final repo = _FakeGameRepository(
        catalog: [day1, day2, day3, day4],
        includeMismatch: true,
      );
      final container = ProviderContainer(
        overrides: [gameRepositoryProvider.overrideWithValue(repo)],
      );
      addTearDown(container.dispose);
      final temporary = container.read(temporaryCountryProvider.notifier);
      temporary.state = us;
      for (final code in [
        'UZB',
        'IND',
        'AZE',
        'MGL',
        'PHI',
        'ENG',
        'SCO',
        'WLS',
        'NRU',
        'CUR',
      ]) {
        final provider = rankingCountryGamesProvider(code);
        final subscription = container.listen(provider, (_, __) {});
        await Future<void>.delayed(Duration.zero);
        expect(container.read(provider).filteredGames.map((g) => g.gameId), [
          '$code-14',
          '$code-13',
          '$code-12',
        ]);
        final notifier = container.read(countrymenGamesFor(code).notifier);
        await notifier.loadMoreGames();
        expect(container.read(provider).games.last.gameId, '$code-11');
        await notifier.searchGames('White');
        expect(container.read(provider).games.single.gameId, '$code-14');
        await notifier.clearSearch();
        await notifier.refreshGames();
        expect(container.read(provider).countryCode, code);
        expect(
          repo.dateCalls.map((call) => call.countryCode),
          everyElement(code),
        );
        repo.dateCalls.clear();
        subscription.close();
      }
      expect(temporary.state, same(us));
      expect(container.exists(effectiveCountryProvider), isFalse);
      expect(container.exists(countryDropdownProvider), isFalse);
    },
  );

  test(
    'a late date load cannot replace search or its opening filters',
    () async {
      final repo = _FakeGameRepository(catalog: [day1, day2]);
      final container = ProviderContainer(
        overrides: [gameRepositoryProvider.overrideWithValue(repo)],
      );
      addTearDown(container.dispose);
      final provider = rankingCountryGamesProvider('SCO');
      container.listen(provider, (_, __) {});
      final notifier = container.read(provider.notifier);
      // Search while the newest-date probe is still in flight.
      await notifier.searchGames('White');
      await Future<void>.delayed(Duration.zero);
      expect(container.read(provider).games.single.gameId, 'SCO-14');
      notifier.applyFilter(GameFilter(eco: GameEcoFilter.forCode('B90')));
      expect(container.read(provider).filteredGames, isEmpty);
      notifier.clearFilter();
      expect(container.read(provider).filteredGames.single.gameId, 'SCO-14');
      expect(container.read(provider).searchQuery, 'White');
      await notifier.clearSearch();
      expect(container.read(provider).filteredGames, hasLength(2));
    },
  );

  test('browsing rankings leaves the saved Azerbaijan feed in place', () async {
    final repo = _FakeGameRepository(catalog: [day1]);
    final az = CountryService().findByCode('AZ')!;
    final container = ProviderContainer(
      overrides: [
        gameRepositoryProvider.overrideWithValue(repo),
        effectiveCountryProvider.overrideWith((ref) => AsyncValue.data(az)),
      ],
    );
    addTearDown(container.dispose);
    final saved = countrymenGamesFor(null);
    final visited = countrymenGamesFor('UZB');
    container.listen(saved, (_, __) {});
    await Future<void>.delayed(Duration.zero);
    expect(container.read(saved).games.single.gameId, 'AZE-14');
    final browsing = container.listen(visited, (_, __) {});
    await Future<void>.delayed(Duration.zero);
    expect(container.read(visited).filteredGames.single.gameId, 'UZB-14');
    final notifier = container.read(visited.notifier);
    notifier.setLiveOnly(true);
    expect(container.read(saved).liveOnly, isFalse);
    notifier.setLiveOnly(false);
    final pairing = container.read(visited).games.single;
    final replacement = container.read(saved).games.single;
    expect(
      notifier.acceptLiveGame(
        pairing,
        pairing.copyWith(whitePlayer: replacement.whitePlayer),
      ),
      isTrue,
    ); // Black still represents Uzbekistan.
    final corrected = pairing.copyWith(
      whitePlayer: replacement.whitePlayer,
      blackPlayer: replacement.blackPlayer,
    );
    expect(notifier.acceptLiveGame(pairing, corrected), isFalse);
    await Future<void>.delayed(Duration.zero);
    expect(container.read(visited).games, isEmpty);
    browsing.close();
    await container.pump();
    expect(container.exists(visited), isFalse);
    expect(container.read(saved).filteredGames.single.gameId, 'AZE-14');
    expect(container.read(temporaryCountryProvider), isNull);
    expect(
      container.read(effectiveCountryProvider).requireValue.countryCode,
      'AZ',
    );
  });

  test('an ambiguous picker code cannot fall back to England', () async {
    final repo = _FakeGameRepository(catalog: [day1]);
    final container = ProviderContainer(
      overrides: [gameRepositoryProvider.overrideWithValue(repo)],
    );
    addTearDown(container.dispose);
    final provider = rankingCountryGamesProvider('GB');
    container.listen(provider, (_, __) {});
    await container.read(provider.notifier).refreshGames();
    expect(container.read(provider).games, isEmpty);
    expect(container.read(provider).isLoading, isFalse);
    expect(repo.dateCalls, isEmpty);
    expect(container.exists(effectiveCountryProvider), isFalse);
  });

  test(
    'pages dates with a newest-day cursor instead of a 30-date DISTINCT',
    () async {
      final repo = _FakeGameRepository(catalog: [day1, day2, day3, day4]);
      final countryProvider = StateProvider<Country>((ref) => us);
      final container = ProviderContainer(
        overrides: [
          gameRepositoryProvider.overrideWithValue(repo),
          effectiveCountryProvider.overrideWith(
            (ref) => AsyncValue.data(ref.watch(countryProvider)),
          ),
        ],
      );
      addTearDown(container.dispose);
      container.listen(countrymenCombinedGamesProvider, (_, __) {});

      await _waitUntil(
        () => container.read(countrymenCombinedGamesProvider).games.length == 3,
      );

      expect(repo.dateCalls, hasLength(1));
      expect(repo.dateCalls.single.limit, 3);
      expect(repo.dateCalls.single.before, isNull);
      expect(repo.dateCalls.single.offset, 0);
      expect(
        container
            .read(countrymenCombinedGamesProvider)
            .games
            .map((g) => g.gameId),
        ['USA-14', 'USA-13', 'USA-12'],
      );

      await container
          .read(countrymenCombinedGamesProvider.notifier)
          .loadMoreGames();
      await _waitUntil(
        () => container.read(countrymenCombinedGamesProvider).games.length == 4,
      );

      expect(repo.dateCalls, hasLength(2));
      expect(repo.dateCalls.last.limit, 3);
      expect(repo.dateCalls.last.before, day3);
      expect(
        container
            .read(countrymenCombinedGamesProvider)
            .games
            .map((g) => g.gameId),
        ['USA-14', 'USA-13', 'USA-12', 'USA-11'],
      );
    },
  );
}

class _DateCall {
  const _DateCall({
    required this.countryCode,
    required this.limit,
    required this.offset,
    required this.before,
  });

  final String countryCode;
  final int limit;
  final int offset;
  final DateTime? before;
}

class _FakeGameRepository implements GameRepository {
  _FakeGameRepository({required this.catalog, this.includeMismatch = false});

  final List<DateTime> catalog;
  final bool includeMismatch;
  final List<_DateCall> dateCalls = [];

  @override
  Future<List<DateTime>> getDistinctDatesForCountry({
    required String countryCode,
    int minElo = 2000,
    int limit = 30,
    int offset = 0,
    DateTime? before,
  }) async {
    dateCalls.add(
      _DateCall(
        countryCode: countryCode,
        limit: limit,
        offset: offset,
        before: before,
      ),
    );
    Iterable<DateTime> remaining = catalog;
    if (before != null) {
      final cursor = DateTime(before.year, before.month, before.day);
      remaining = remaining.where((day) => day.isBefore(cursor));
    }
    return remaining.skip(offset).take(limit).toList();
  }

  @override
  Future<List<Games>> getGamesByCountryAndDate({
    required String countryCode,
    required DateTime date,
    int minElo = 2000,
    String? eco,
  }) async {
    return [if (includeMismatch) _game('USA', date), _game(countryCode, date)];
  }

  @override
  Future<List<Games>> searchCountrymenGames({
    required String countryCode,
    String? query,
    int limit = 30,
    int offset = 0,
  }) async {
    return [_game('USA', catalog.first), _game(countryCode, catalog.first)];
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Games _game(String fed, DateTime day) {
  return Games(
    id: '$fed-${day.day}',
    roundId: 'round-1',
    roundSlug: 'round-1',
    tourId: 'tour-1',
    tourSlug: 'Test Event',
    status: '1-0',
    lastMove: 'e4',
    dateStart: day,
    lastMoveTime: day,
    gameDay: day,
    players: [
      Player(
        name: 'White $fed',
        title: 'GM',
        rating: 2700,
        fideId: 1,
        fed: fed,
        clock: 0,
        team: '',
      ),
      Player(
        name: 'Black $fed',
        title: 'GM',
        rating: 2650,
        fideId: 2,
        fed: fed,
        clock: 0,
        team: '',
      ),
    ],
  );
}

Future<void> _waitUntil(bool Function() condition) async {
  for (var i = 0; i < 100; i++) {
    if (condition()) return;
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
  fail('Condition was not met before timeout.');
}
