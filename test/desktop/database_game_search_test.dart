import 'package:chessever/desktop/services/desktop_web_location.dart';
import 'package:chessever/desktop/services/desktop_web_navigation.dart';
import 'package:chessever/desktop/state/database_game_search.dart';
import 'package:chessever/desktop/state/desktop_tabs.dart';
import 'package:chessever/repository/gamebase/gamebase_repository.dart';
import 'package:chessever/repository/gamebase/search/gamebase_search_models.dart';
import 'package:chessever/repository/gamebase/search/gamebase_search_models_extra.dart';
import 'package:chessever/screens/gamebase/models/gamebase_player.dart';
import 'package:chessever/screens/library/providers/gamebase_database_games_provider.dart';
import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

const _karpovId = '4f63495b-0000-4000-8000-000000000001';
const _vladyslavId = '4f63495b-0000-4000-8000-000000000002';
const _kasparovId = '4f63495b-0000-4000-8000-000000000003';

const _anatoly = GamebasePlayer(
  id: _karpovId,
  fideId: '4100026',
  name: 'Karpov, Anatoly',
  gender: PlayerGender.male,
  fed: 'RUS',
  title: 'GM',
  ratingClassical: 2617,
);
const _vladyslav = GamebasePlayer(
  id: _vladyslavId,
  fideId: '14100000',
  name: 'Karpov, Vladyslav',
  gender: PlayerGender.male,
  fed: 'UKR',
  ratingClassical: 2210,
);
const _garry = GamebasePlayer(
  id: _kasparovId,
  fideId: '4100018',
  name: 'Kasparov, Garry',
  gender: PlayerGender.male,
  fed: 'RUS',
  title: 'GM',
  ratingClassical: 2812,
);

/// One Karpov game as `/api/player/{id}/games` returns it: canonical names,
/// result as W/B/D.
Map<String, dynamic> _row(
  int i, {
  bool karpovWhite = true,
  String result = 'D',
  String event = 'World Championship',
  String opponentId = _kasparovId,
  String opponentName = 'Garry Kasparov',
}) => {
  'id': 'game-$i',
  'date': '1985-09-${(i % 28 + 1).toString().padLeft(2, '0')}',
  'timeControl': 'CLASSICAL',
  'result': result,
  'eco': 'B44',
  'opening': 'Sicilian Defense',
  'event': event,
  'white': karpovWhite ? 'Anatoly Karpov' : opponentName,
  'black': karpovWhite ? opponentName : 'Anatoly Karpov',
  'whitePlayerId': karpovWhite ? _karpovId : opponentId,
  'blackPlayerId': karpovWhite ? opponentId : _karpovId,
  'whiteElo': 2700,
  'blackElo': 2700,
  'whiteFed': 'RUS',
  'blackFed': 'RUS',
  'color': karpovWhite ? 'white' : 'black',
};

class _Call {
  _Call(this.playerId, this.params, this.pageNumber, this.pageSize);

  final String playerId;
  final Map<String, Object?> params;
  final int pageNumber;
  final int pageSize;
}

class _Gamebase extends Fake implements GamebaseRepository {
  _Gamebase({List<Map<String, dynamic>>? games}) : games = games ?? const [];

  final List<Map<String, dynamic>> games;
  final List<_Call> playerGamesCalls = [];
  final List<String> nameLookups = [];
  final List<String> searchQueries = [];

  @override
  Future<List<GamebasePlayer>> getPlayers({
    String? name,
    String? fideId,
    int pageNumber = 0,
    int pageSize = 20,
  }) async {
    nameLookups.add(name ?? '');
    final query = (name ?? '').toLowerCase();
    return [
      for (final player in const [_anatoly, _vladyslav, _garry])
        if (player.name.toLowerCase().contains(query)) player,
    ];
  }

  @override
  Future<GamebasePlayer?> getPlayerById(String id) async =>
      const {
        _karpovId: _anatoly,
        _vladyslavId: _vladyslav,
        _kasparovId: _garry,
      }[id];

  @override
  Future<Map<String, dynamic>> getPlayerGames({
    required String playerId,
    String? q,
    String color = 'all',
    String? timeControl,
    String? outcome,
    String? eco,
    String? opening,
    String? variation,
    String? event,
    String? site,
    String? dateFrom,
    String? dateTo,
    String? opponentId,
    int? ratingFrom,
    int? ratingTo,
    bool? isOnline,
    int pageNumber = 0,
    int pageSize = 100,
    bool includeData = false,
  }) async {
    playerGamesCalls.add(
      _Call(
        playerId,
        {
          'q': q,
          'color': color,
          'timeControl': timeControl,
          'outcome': outcome,
          'eco': eco,
          'opening': opening,
          'variation': variation,
          'event': event,
          'site': site,
          'dateFrom': dateFrom,
          'dateTo': dateTo,
          'opponentId': opponentId,
          'isOnline': isOnline,
        },
        pageNumber,
        pageSize,
      ),
    );
    final start = pageNumber * pageSize;
    final page = games.skip(start).take(pageSize).toList();
    return {
      'status': 'success',
      'data': page,
      'metadata': {
        'pageNumber': pageNumber,
        'pageSize': pageSize,
        'hasMore': start + pageSize < games.length,
      },
    };
  }

  @override
  Future<GamebaseGlobalSearchResponse> globalSearch({
    required String query,
    List<String>? resources,
    int pageNumber = 1,
    int pageSize = 20,
    String? result,
    String? color,
    String? timeControl,
    int? yearFrom,
    int? yearTo,
    int? ratingFrom,
    int? ratingTo,
    bool? isOnline,
  }) async {
    searchQueries.add(query);
    // What production returns for "Karpov": 2026 games of other Karpovs.
    return GamebaseGlobalSearchResponse(
      status: 'success',
      results: [
        for (var i = 0; i < 3; i++)
          GamebaseSearchResult(
            resource: 'game',
            id: 'search-$i',
            score: 1,
            label: 'Karpov, Vladyslav - Someone $i',
            preview: {
              'white': 'Karpov, Vladyslav',
              'black': 'Someone $i',
              'result': '1-0',
              'eco': 'C67',
              'event': 'Kyiv Open 2026',
              'date': '2026-06-01',
              'timeControl': 'CLASSICAL',
            },
          ),
      ],
      metadata: GamebasePaginationMetadata(
        pageNumber: pageNumber,
        pageSize: pageSize,
        totalCount: 3,
        hasMoreValue: false,
      ),
    );
  }
}

DatabaseSearchPlayer _pick(GamebasePlayer player) =>
    DatabaseSearchPlayer.fromGamebase(player);

void main() {
  group('advanced search maps to GET /api/player/{A}/games', () {
    test('a player alone asks for every game in either colour', () {
      final search = DatabaseGameSearch(player: _pick(_anatoly));
      expect(search.isActive, isTrue);
      expect(search.playerGamesParams(), {'color': 'all'});
    });

    test('every field has its parameter', () {
      final search = DatabaseGameSearch(
        player: _pick(_anatoly),
        opponent: _pick(_garry),
        color: DatabaseSearchColor.white,
        yearFrom: 1984,
        yearTo: 1990,
        result: DatabaseSearchResult.playerWins,
        eco: 'b44',
        timeControl: DatabaseSearchTimeControl.classical,
      );
      expect(search.playerGamesParams(), {
        'color': 'white',
        'opponentId': _kasparovId,
        'dateFrom': '1984-01-01',
        // The server's dateTo is exclusive: 1990 is all of 1990.
        'dateTo': '1991-01-01',
        'outcome': 'win',
        'eco': 'B44',
        'timeControl': 'CLASSICAL',
        'isOnline': false,
      });
    });

    test('colour, result and time control values', () {
      DatabaseGameSearch with_({
        DatabaseSearchColor color = DatabaseSearchColor.any,
        DatabaseSearchResult result = DatabaseSearchResult.any,
        DatabaseSearchTimeControl tc = DatabaseSearchTimeControl.any,
      }) => DatabaseGameSearch(
        player: _pick(_anatoly),
        color: color,
        result: result,
        timeControl: tc,
      );

      expect(
        with_(color: DatabaseSearchColor.black).playerGamesParams()['color'],
        'black',
      );
      expect(
        with_(
          result: DatabaseSearchResult.opponentWins,
        ).playerGamesParams()['outcome'],
        'loss',
      );
      expect(
        with_(result: DatabaseSearchResult.draw).playerGamesParams()['outcome'],
        'draw',
      );
      // Decisive is two results; it is filtered here, not sent.
      expect(
        with_(
          result: DatabaseSearchResult.decisive,
        ).playerGamesParams().containsKey('outcome'),
        isFalse,
      );
      expect(with_(tc: DatabaseSearchTimeControl.online).playerGamesParams(), {
        'color': 'all',
        'isOnline': true,
      });
      for (final tc in [
        DatabaseSearchTimeControl.rapid,
        DatabaseSearchTimeControl.blitz,
      ]) {
        expect(with_(tc: tc).playerGamesParams(), {
          'color': 'all',
          'timeControl': tc.name.toUpperCase(),
          'isOnline': false,
        });
      }
    });

    test('ECO codes, prefixes, ranges and lists go to the server', () {
      for (final entry
          in {
            'B': 'B',
            'b9': 'B9',
            'D30-D42': 'D30-D42',
            'C60, C65': 'C60,C65',
          }.entries) {
        final search = DatabaseGameSearch(
          player: _pick(_anatoly),
          eco: entry.key,
        );
        expect(search.playerGamesParams()['eco'], entry.value);
        expect(search.openingName, isNull);
      }
    });

    test('event and opening names never reach the server', () {
      // Player + free-text event on the server measured 7.4 s on prod.
      final search = DatabaseGameSearch(
        player: _pick(_anatoly),
        event: 'Linares',
        eco: 'Najdorf',
      );
      final params = search.playerGamesParams();
      expect(params.containsKey('event'), isFalse);
      expect(params.containsKey('opening'), isFalse);
      expect(params.containsKey('q'), isFalse);
      expect(params.containsKey('eco'), isFalse);
      expect(search.filtersOnClient, isTrue);

      expect(search.matchesRow(_row(1, event: 'Linares 1992')), isFalse);
      expect(
        search.matchesRow({
          ..._row(1, event: 'Linares 1992'),
          'opening': 'Sicilian Defense',
          'variation': 'Najdorf Variation',
        }),
        isTrue,
      );
      expect(
        search.matchesRow({
          ..._row(1, event: 'Tilburg'),
          'variation': 'Najdorf Variation',
        }),
        isFalse,
      );
    });

    test('decisive keeps wins and losses only', () {
      final search = DatabaseGameSearch(
        player: _pick(_anatoly),
        result: DatabaseSearchResult.decisive,
      );
      expect(search.matchesRow(_row(1, result: 'W')), isTrue);
      expect(search.matchesRow(_row(1, result: 'B')), isTrue);
      expect(search.matchesRow(_row(1, result: 'D')), isFalse);
      expect(search.matchesRow(_row(1, result: '*')), isFalse);
    });

    test('years in the wrong order are swapped, and an opponent equal to '
        'the player is dropped', () {
      final search =
          DatabaseGameSearch(
            player: _pick(_anatoly),
            opponent: _pick(_anatoly),
            yearFrom: 1990,
            yearTo: 1984,
          ).normalized();
      expect(search.yearFrom, 1984);
      expect(search.yearTo, 1990);
      expect(search.opponent, isNull);
    });
  });

  group('address', () {
    test('round-trips every field', () {
      final search = DatabaseGameSearch(
        player: _pick(_anatoly),
        opponent: _pick(_garry),
        color: DatabaseSearchColor.black,
        yearFrom: 1984,
        yearTo: 1990,
        event: 'World Championship',
        result: DatabaseSearchResult.decisive,
        eco: 'B44',
        timeControl: DatabaseSearchTimeControl.classical,
      );
      final query = search.toQueryParameters();
      expect(query, {
        'player': _karpovId,
        'opponent': _kasparovId,
        'color': 'black',
        'from': '1984',
        'to': '1990',
        'event': 'World Championship',
        'result': 'decisive',
        'eco': 'B44',
        'tc': 'classical',
      });
      final back = DatabaseGameSearch.fromQueryParameters(query);
      // Names are not in the address; everything the server reads is.
      expect(back.player!.id, _karpovId);
      expect(back.opponent!.id, _kasparovId);
      expect(back.player!.isResolved, isFalse);
      expect(back.queryKey, search.queryKey);
      expect(back.toQueryParameters(), query);
    });

    test('bad values are dropped and a bad player id is no search', () {
      expect(
        DatabaseGameSearch.fromQueryParameters({'player': 'karpov'}).isActive,
        isFalse,
      );
      final search = DatabaseGameSearch.fromQueryParameters({
        'player': _karpovId,
        'opponent': 'nope',
        'color': 'purple',
        'from': '12',
        'to': '1990',
        'result': 'maybe',
        'tc': 'bullet',
      });
      expect(search.toQueryParameters(), {'player': _karpovId, 'to': '1990'});
    });

    test('names do not change the query key', () {
      final named = DatabaseGameSearch(player: _pick(_anatoly), yearTo: 1990);
      const bare = DatabaseGameSearch(
        player: DatabaseSearchPlayer(id: _karpovId),
        yearTo: 1990,
      );
      expect(named.queryKey, bare.queryKey);
    });

    test(
      'a shared link reopens the search and the address follows it',
      () async {
        final container = ProviderContainer();
        addTearDown(container.dispose);
        const link =
            '/databases/twic?player=$_karpovId&opponent=$_kasparovId'
            '&from=1984&to=1990';
        expect(
          await openDesktopWebLocation(Uri.parse(link), container),
          isTrue,
        );
        final tab = container.read(desktopTabsProvider).active!;
        expect(tab.kind, TabKind.databaseWorkspace);
        final search =
            container.read(databaseGameSearchByTabIdProvider)[tab.id]!;
        expect(search.player!.id, _karpovId);
        expect(search.opponent!.id, _kasparovId);
        expect(search.yearFrom, 1984);
        expect(search.yearTo, 1990);
        expect(
          Uri.parse(container.read(desktopWebLocationProvider)),
          Uri.parse(
            '/databases/twic?player=$_karpovId&opponent=$_kasparovId'
            '&from=1984&to=1990',
          ),
        );

        // Clearing the search returns the bare address.
        setDatabaseGameSearch(container.read, tab.id, DatabaseGameSearch.empty);
        expect(container.read(desktopWebLocationProvider), '/databases/twic');

        // Back to the filtered address restores it in the same tab.
        await openDesktopWebLocation(Uri.parse(link), container);
        expect(container.read(desktopTabsProvider).active!.id, tab.id);
        expect(
          container.read(databaseGameSearchByTabIdProvider)[tab.id]!.yearFrom,
          1984,
        );
        // And the bare address ends it.
        await openDesktopWebLocation(Uri.parse('/databases/twic'), container);
        expect(
          container.read(databaseGameSearchByTabIdProvider)[tab.id],
          isNull,
        );
      },
    );
  });

  test('Back and Forward restore the search a page held', () async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    await openDesktopWebLocation(
      Uri.parse('/databases/twic?player=$_karpovId'),
      container,
    );
    final tab = container.read(desktopTabsProvider).active!;
    final karpovPage = captureDesktopWebPage(container);
    setDatabaseGameSearch(
      container.read,
      tab.id,
      DatabaseGameSearch(player: _pick(_garry)),
    );
    final kasparovPage = captureDesktopWebPage(container);
    setDatabaseGameSearch(container.read, tab.id, DatabaseGameSearch.empty);
    final barePage = captureDesktopWebPage(container);

    karpovPage();
    expect(
      container.read(databaseGameSearchByTabIdProvider)[tab.id]!.player!.id,
      _karpovId,
    );
    kasparovPage();
    expect(
      container.read(databaseGameSearchByTabIdProvider)[tab.id]!.player!.id,
      _kasparovId,
    );
    barePage();
    expect(container.read(databaseGameSearchByTabIdProvider)[tab.id], isNull);
  });

  group('removable chips', () {
    test('one chip per active field, removing one keeps the rest', () {
      final search = DatabaseGameSearch(
        player: _pick(_anatoly),
        opponent: _pick(_garry),
        yearFrom: 1984,
        yearTo: 1990,
        result: DatabaseSearchResult.opponentWins,
        eco: 'Najdorf',
      );
      final chips = databaseSearchChips(search);
      expect(chips.map((chip) => chip.label), [
        'Anatoly Karpov',
        'vs Garry Kasparov',
        '1984–1990',
        'Kasparov wins',
        'Opening: Najdorf',
      ]);
      final withoutYears = databaseSearchWithout(
        search,
        DatabaseSearchField.years,
      );
      expect(withoutYears.yearFrom, isNull);
      expect(withoutYears.opponent, isNotNull);
      expect(
        databaseSearchWithout(search, DatabaseSearchField.player).isActive,
        isFalse,
      );
    });
  });

  group('player lookup key', () {
    test('only plain names are looked up', () {
      expect(databasePlayerLookupKey('  Karpov  '), 'karpov');
      expect(databasePlayerLookupKey('Ka'), isNull);
      expect(databasePlayerLookupKey('eco:B90'), isNull);
      expect(databasePlayerLookupKey('"Karpov"'), isNull);
      expect(databasePlayerLookupKey('1985'), isNull);
      expect(databasePlayerLookupKey('Anatoly   Karpov'), 'anatoly karpov');
    });
  });

  test('Chess960 is an event of that name without an opening code', () {
    bool chess960(String? event, {String? eco, String? canonical}) =>
        isChess960Row({
          'event': event,
          'canonicalEvent': canonical,
          'eco': eco,
        });
    expect(chess960('FIDE Freestyle Chess World Championship KO'), isTrue);
    expect(chess960('Fischer Random WCh', eco: '?'), isTrue);
    expect(chess960('Chess 960 Open', eco: ' '), isTrue);
    expect(chess960('Weissenhaus Play-In'), isTrue);
    expect(chess960('TCEC FRC 7'), isTrue);
    expect(chess960('Rd 3', canonical: 'Champions Chess960'), isTrue);
    // A standard game of a Freestyle event has its opening code.
    expect(chess960('Freestyle Friday', eco: 'B40'), isFalse);
    expect(chess960('World Blitz Final KO 2025'), isFalse);
    expect(chess960('Paris Rapid'), isFalse);
    expect(chess960('Open A1960'), isFalse);
    expect(chess960(null), isFalse);
  });

  test('score counts each game from Player A\'s side', () {
    GamesTourModel game(String id, String whiteId, String blackId, String r) =>
        GamesTourModel(
          gameId: id,
          whitePlayer: PlayerCard(
            name: 'W',
            federation: '',
            title: '',
            rating: 0,
            countryCode: '',
            team: null,
            gamebasePlayerId: whiteId,
          ),
          blackPlayer: PlayerCard(
            name: 'B',
            federation: '',
            title: '',
            rating: 0,
            countryCode: '',
            team: null,
            gamebasePlayerId: blackId,
          ),
          whiteTimeDisplay: '',
          blackTimeDisplay: '',
          whiteClockCentiseconds: 0,
          blackClockCentiseconds: 0,
          gameStatus: GameStatus.fromString(r),
          roundId: 'r',
          tourId: 't',
        );
    final score = databaseSearchScore(_karpovId, [
      game('1', _karpovId, _kasparovId, '1-0'),
      game('2', _kasparovId, _karpovId, '1-0'),
      game('3', _kasparovId, _karpovId, '0-1'),
      game('4', _karpovId, _kasparovId, '1/2-1/2'),
      game('5', _karpovId, _kasparovId, '*'),
      game('6', _vladyslavId, _kasparovId, '1-0'),
    ]);
    expect(score, const DatabaseSearchScore(wins: 2, draws: 1, losses: 1));
  });

  group('results pager', () {
    ProviderContainer containerFor(_Gamebase gamebase) {
      final container = ProviderContainer(
        overrides: [gamebaseRepositoryProvider.overrideWithValue(gamebase)],
      );
      addTearDown(container.dispose);
      return container;
    }

    Future<DatabaseGamesPaginationState> settle(
      ProviderContainer container,
      String key,
    ) async {
      final sub = container.listen(
        databaseGameSearchResultsProvider(key),
        (_, _) {},
      );
      addTearDown(sub.close);
      for (var i = 0; i < 50; i++) {
        final state = container.read(databaseGameSearchResultsProvider(key));
        if (!state.isLoading) return state;
        await Future<void>.delayed(Duration.zero);
      }
      fail('the search never finished loading');
    }

    test('a pair is read whole for its score line', () async {
      final gamebase = _Gamebase(
        games: [
          for (var i = 0; i < 260; i++)
            _row(i, karpovWhite: i.isEven, result: i % 3 == 0 ? 'W' : 'D'),
        ],
      );
      final container = containerFor(gamebase);
      final search = DatabaseGameSearch(
        player: _pick(_anatoly),
        opponent: _pick(_garry),
        yearFrom: 1984,
        yearTo: 1990,
      );
      final state = await settle(container, search.queryKey);
      expect(state.games, hasLength(260));
      expect(state.hasMore, isFalse);
      expect(gamebase.playerGamesCalls.map((c) => c.pageNumber), [0, 1]);
      final call = gamebase.playerGamesCalls.first;
      expect(call.playerId, _karpovId);
      expect(call.params['opponentId'], _kasparovId);
      expect(call.params['dateFrom'], '1984-01-01');
      expect(call.params['dateTo'], '1991-01-01');
      expect(call.params['color'], 'all');
      expect(call.params['event'], isNull);
      expect(call.params['q'], isNull);
      // Canonical names from the endpoint, not "Karpov, Ana".
      expect(state.games.first.whitePlayer.name, 'Anatoly Karpov');
    });

    test(
      'Standard and Chess960 split the pair without a new request',
      () async {
        final gamebase = _Gamebase(
          games: [
            for (var i = 0; i < 6; i++) _row(i, result: 'W'),
            for (var i = 6; i < 10; i++)
              {..._row(i, event: 'Freestyle Chess Paris'), 'eco': null},
          ],
        );
        final container = containerFor(gamebase);
        final all = DatabaseGameSearch(
          player: _pick(_anatoly),
          opponent: _pick(_garry),
        );
        final loaded = await settle(container, all.queryKey);
        final requests = gamebase.playerGamesCalls.length;
        expect(databaseSearchHasVariants(all, loaded), isTrue);

        DatabaseSearchScore scoreOf(DatabaseSearchVariant variant) {
          final search = all.copyWith(variant: variant);
          // The address carries the choice, the request does not.
          expect(
            DatabaseGameSearch.fromQueryParameters(
              search.toQueryParameters(),
            ).variant,
            variant,
          );
          expect(search.queryKey, all.queryKey);
          return databaseSearchScore(
            _karpovId,
            databaseSearchShownGames(search, loaded).games,
          );
        }

        expect(
          scoreOf(DatabaseSearchVariant.all),
          const DatabaseSearchScore(wins: 6, draws: 4, losses: 0),
        );
        expect(
          scoreOf(DatabaseSearchVariant.standard),
          const DatabaseSearchScore(wins: 6, draws: 0, losses: 0),
        );
        expect(
          scoreOf(DatabaseSearchVariant.chess960),
          const DatabaseSearchScore(wins: 0, draws: 4, losses: 0),
        );
        expect(gamebase.playerGamesCalls, hasLength(requests));
      },
    );

    test('event text is matched on the player\'s games here', () async {
      final gamebase = _Gamebase(
        games: [
          for (var i = 0; i < 30; i++)
            _row(
              i,
              event: i % 10 == 0 ? 'Linares 199${i ~/ 10}' : 'Tilburg',
              opponentId: _vladyslavId,
            ),
        ],
      );
      final container = containerFor(gamebase);
      final search = DatabaseGameSearch(
        player: _pick(_anatoly),
        event: 'linares',
      );
      final state = await settle(container, search.queryKey);
      expect(state.games.map((g) => g.gameId), [
        'game-0',
        'game-10',
        'game-20',
      ]);
      expect(gamebase.playerGamesCalls.single.params['event'], isNull);
    });
  });

  test('a client-side filter stops after the newest 6,000 games', () async {
    final gamebase = _Gamebase(
      games: [
        for (var i = 0; i < 7000; i++)
          _row(i, event: i == 6500 ? 'Linares' : 'Tilburg'),
      ],
    );
    final container = ProviderContainer(
      overrides: [gamebaseRepositoryProvider.overrideWithValue(gamebase)],
    );
    addTearDown(container.dispose);
    final search = DatabaseGameSearch(
      player: _pick(_anatoly),
      event: 'Linares',
    );
    final key = search.queryKey;
    final sub = container.listen(
      databaseGameSearchResultsProvider(key),
      (_, _) {},
    );
    addTearDown(sub.close);
    final notifier = container.read(
      databaseGameSearchResultsProvider(key).notifier,
    );
    for (var i = 0; i < 200; i++) {
      final state = container.read(databaseGameSearchResultsProvider(key));
      if (!state.isLoading && !state.hasMore) break;
      if (!state.isLoading) await notifier.loadNextPage();
      await Future<void>.delayed(Duration.zero);
    }
    final state = container.read(databaseGameSearchResultsProvider(key));
    expect(
      gamebase.playerGamesCalls,
      hasLength(DatabaseGameSearchNotifier.maxClientFilteredPages),
    );
    expect(state.games, isEmpty);
    expect(state.hasMore, isFalse);
    expect(state.totalCountIsEstimate, isTrue);
  });
}
