import 'package:chessever/providers/country_dropdown_provider.dart';
import 'package:chessever/repository/supabase/game/game_repository.dart';
import 'package:chessever/repository/supabase/game/games.dart';
import 'package:chessever/screens/countrymen/provider/countrymen_combined_games_provider.dart';
import 'package:country_picker/country_picker.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// A cold load or deep link to Countrymen reads the saved country from disk,
/// so the games notifier starts while the country is still loading. It must
/// wait for it instead of asking the reader to pick a country.
void main() {
  final us = CountryService().findByCode('US')!;
  final day = DateTime(2026, 12, 18);

  ProviderContainer containerFor(
    StateProvider<AsyncValue<Country>> country,
    _FakeGameRepository repo,
  ) {
    final container = ProviderContainer(
      overrides: [
        gameRepositoryProvider.overrideWithValue(repo),
        effectiveCountryProvider.overrideWith((ref) => ref.watch(country)),
      ],
    );
    addTearDown(container.dispose);
    return container;
  }

  test('every game of a blitz match shows, a copied one once', () async {
    Games game(String id, {required String end, bool swapped = false}) {
      final base = _game('USA', day);
      return base.copyWith(
        id: id,
        fen: end,
        players: swapped ? base.players!.reversed.toList() : base.players,
      );
    }

    final country = StateProvider<AsyncValue<Country>>(
      (_) => AsyncValue.data(us),
    );
    final container = containerFor(
      country,
      _FakeGameRepository(
        catalog: [day],
        games: [
          game('game-1', end: 'mate'),
          game('game-2', end: 'resigned', swapped: true),
          game('game-3', end: 'flag'),
          game('game-3-in-another-event', end: 'flag'),
        ],
      ),
    );
    container.listen(countrymenCombinedGamesProvider, (_, _) {});
    await _waitUntil(
      () => container.read(countrymenCombinedGamesProvider).games.isNotEmpty,
    );
    expect(
      {
        for (final game
            in container.read(countrymenCombinedGamesProvider).games)
          game.gameId,
      },
      {'game-1', 'game-2', 'game-3'},
    );
  });

  test(
    'a country that resolves after the first read starts the load',
    () async {
      final country = StateProvider<AsyncValue<Country>>(
        (ref) => const AsyncValue.loading(),
      );
      final repo = _FakeGameRepository(catalog: [day]);
      final container = containerFor(country, repo);
      final seen = <CountrymenCombinedGamesState>[];
      container.listen(
        countrymenCombinedGamesProvider,
        (_, next) => seen.add(next),
        fireImmediately: true,
      );
      await Future<void>.delayed(Duration.zero);

      final resolving = container.read(countrymenCombinedGamesProvider);
      expect(resolving.isLoading, isTrue);
      expect(resolving.error, isNull);
      expect(resolving.needsCountry, isFalse);
      expect(repo.dateCalls, isEmpty);

      container.read(country.notifier).state = AsyncValue.data(us);
      await _waitUntil(
        () => container.read(countrymenCombinedGamesProvider).games.isNotEmpty,
      );

      final loaded = container.read(countrymenCombinedGamesProvider);
      expect(loaded.countryCode, 'US');
      expect(loaded.games.single.gameId, 'USA-18');
      expect(repo.dateCalls, hasLength(1));
      // Never an error or a "select a country" state along the way.
      expect(seen.where((s) => s.error != null), isEmpty);
      expect(seen.where((s) => s.needsCountry), isEmpty);
    },
  );

  test('a country already known loads once', () async {
    final country = StateProvider<AsyncValue<Country>>(
      (ref) => AsyncValue.data(us),
    );
    final repo = _FakeGameRepository(catalog: [day]);
    final container = containerFor(country, repo);
    container.listen(countrymenCombinedGamesProvider, (_, __) {});

    await _waitUntil(
      () => container.read(countrymenCombinedGamesProvider).games.isNotEmpty,
    );
    await Future<void>.delayed(const Duration(milliseconds: 30));
    expect(repo.dateCalls, hasLength(1));
  });

  test(
    'a country that cannot be resolved asks for one, not an error',
    () async {
      final country = StateProvider<AsyncValue<Country>>(
        (ref) => const AsyncValue.loading(),
      );
      final repo = _FakeGameRepository(catalog: [day]);
      final container = containerFor(country, repo);
      container.listen(countrymenCombinedGamesProvider, (_, __) {});
      await Future<void>.delayed(Duration.zero);

      container.read(country.notifier).state = AsyncValue.error(
        StateError('no saved country'),
        StackTrace.empty,
      );
      await Future<void>.delayed(Duration.zero);

      final state = container.read(countrymenCombinedGamesProvider);
      expect(state.needsCountry, isTrue);
      expect(state.isLoading, isFalse);
      expect(state.error, isNull);
      expect(repo.dateCalls, isEmpty);

      // Picking one afterwards loads the games.
      container.read(country.notifier).state = AsyncValue.data(us);
      await _waitUntil(
        () => container.read(countrymenCombinedGamesProvider).games.isNotEmpty,
      );
      expect(
        container.read(countrymenCombinedGamesProvider).needsCountry,
        isFalse,
      );
    },
  );
}

class _FakeGameRepository implements GameRepository {
  _FakeGameRepository({required this.catalog, this.games});

  final List<DateTime> catalog;
  final List<Games>? games;
  final List<DateTime?> dateCalls = [];

  @override
  Future<List<DateTime>> getDistinctDatesForCountry({
    required String countryCode,
    int minElo = 2000,
    int limit = 30,
    int offset = 0,
    DateTime? before,
  }) async {
    dateCalls.add(before);
    return catalog.take(limit).toList();
  }

  @override
  Future<List<Games>> getGamesByCountryAndDate({
    required String countryCode,
    required DateTime date,
    int minElo = 2000,
    String? eco,
  }) async {
    return games ?? [_game(countryCode, date)];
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
