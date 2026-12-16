import 'package:chessever/desktop/panes/library_pane.dart';
import 'package:chessever/desktop/services/desktop_web_location.dart';
import 'package:chessever/desktop/services/desktop_web_navigation.dart';
import 'package:chessever/desktop/state/database_game_search.dart';
import 'package:chessever/desktop/state/desktop_tabs.dart';
import 'package:chessever/desktop/widgets/desktop_search_field.dart';
import 'package:chessever/desktop/widgets/library/database_game_search_controls.dart';
import 'package:chessever/repository/gamebase/gamebase_repository.dart';
import 'package:chessever/repository/gamebase/search/gamebase_search_models.dart';
import 'package:chessever/repository/gamebase/search/gamebase_search_models_extra.dart';
import 'package:chessever/revenue_cat_service/subscribe_state.dart';
import 'package:chessever/screens/gamebase/models/gamebase_player.dart';
import 'package:chessever/screens/library/providers/gamebase_database_games_provider.dart';
import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'dart:io';

import 'package:chessever/desktop/events/phone_event_header.dart';
import 'package:chessever/desktop/shell/compact_web_layout.dart';
import 'package:chessever/desktop/shell/phone_web_home.dart';
import 'package:chessever/desktop/widgets/library/phone_library_game_card.dart';
import 'package:chessever/utils/responsive_helper.dart';

import 'support/collections_fakes.dart';
import 'support/phone_screenshots.dart';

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

  group('ChessEver database workspace', () {
    // PHONE_SHOTS_DIR=<dir> writes screenshots of these flows.
    final shots = Platform.environment['PHONE_SHOTS_DIR'];
    Future<void> shoot(WidgetTester tester, String name) async {
      if (shots != null) await capturePhoneShot(tester, shots, name);
    }

    setUpAll(() async {
      await loadPhoneFonts();
      TestWidgetsFlutterBinding.ensureInitialized();
      SharedPreferences.setMockInitialValues(<String, Object>{});
      await Supabase.initialize(
        url: 'https://placeholder.supabase.co',
        anonKey: 'placeholder-key',
        authOptions: const FlutterAuthClientOptions(autoRefreshToken: false),
        httpClient: MockClient(
          (_) async => throw StateError('No network in tests'),
        ),
      );
    });
    tearDownAll(() => Supabase.instance.dispose());

    Future<ProviderContainer> pumpWorkspace(
      WidgetTester tester,
      _Gamebase gamebase,
    ) async {
      tester.view.physicalSize = const Size(1400, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            databaseWorkspaceArgsByTabIdProvider.overrideWith(
              (_) => const {'master': DatabaseWorkspaceArgs.twic()},
            ),
            gamebaseRepositoryProvider.overrideWithValue(gamebase),
            twicDatabaseTotalGamesProvider.overrideWith((_) async => 7100000),
            subscriptionProvider.overrideWith(
              (_) => FakeSubscription(SubscriptionState(isSubscribed: true)),
            ),
          ],
          child: MaterialApp(
            builder:
                (context, child) =>
                    RepaintBoundary(key: phoneShotKey, child: child!),
            home: const Scaffold(body: DatabaseWorkspacePane(tabId: 'master')),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      return ProviderScope.containerOf(
        tester.element(find.byType(DatabaseWorkspacePane)),
      );
    }

    Future<void> settleFrames(WidgetTester tester) async {
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
    }

    testWidgets('"Karpov" shows player chips; Anatoly opens his games', (
      tester,
    ) async {
      final gamebase = _Gamebase(
        games: [
          for (var i = 0; i < 12; i++)
            _row(i, karpovWhite: i.isEven, result: i.isEven ? 'W' : 'D'),
        ],
      );
      final container = await pumpWorkspace(tester, gamebase);

      // The search field keeps a natural width on desktop.
      final fieldWidth = tester.getSize(find.byType(DesktopSearchField)).width;
      expect(fieldWidth, lessThanOrEqualTo(kDatabaseSearchFieldWidth));

      await tester.enterText(
        find.descendant(
          of: find.byType(DesktopSearchField),
          matching: find.byType(EditableText),
        ),
        'Karpov',
      );
      await tester.pump(const Duration(milliseconds: 300));
      await settleFrames(tester);

      // Plain search still asks for games by name, plus one player lookup.
      expect(gamebase.searchQueries.last, 'Karpov');
      expect(gamebase.nameLookups, ['karpov']);
      // Both Karpovs are offered; nothing is merged.
      expect(find.byType(DatabasePlayerChip), findsNWidgets(2));
      expect(find.text('Anatoly Karpov'), findsOneWidget);
      expect(find.text('Vladyslav Karpov'), findsOneWidget);
      expect(find.text('2617'), findsOneWidget);
      await shoot(tester, 'wide-1-karpov-player-chips');

      await tester.tap(find.text('Anatoly Karpov'));
      await settleFrames(tester);
      await shoot(tester, 'wide-2-anatoly-karpov-games');

      final search =
          container.read(databaseGameSearchByTabIdProvider)['master'];
      expect(search?.player?.id, _karpovId);
      expect(gamebase.playerGamesCalls.single.playerId, _karpovId);
      expect(gamebase.playerGamesCalls.single.params['color'], 'all');
      // The name box is cleared and his games are listed.
      expect(
        tester
            .widget<EditableText>(
              find.descendant(
                of: find.byType(DesktopSearchField),
                matching: find.byType(EditableText),
              ),
            )
            .controller
            .text,
        isEmpty,
      );
      expect(find.text('Garry Kasparov'), findsWidgets);
      expect(find.text('Clear'), findsOneWidget);

      // Clear returns to the plain search.
      await tester.tap(find.text('Clear'));
      await settleFrames(tester);
      expect(
        container.read(databaseGameSearchByTabIdProvider)['master'],
        isNull,
      );
    });

    testWidgets('Advanced: Karpov vs Kasparov, 1984–1990, shows the score', (
      tester,
    ) async {
      final gamebase = _Gamebase(
        games: [
          for (var i = 0; i < 9; i++)
            _row(
              i,
              karpovWhite: i.isEven,
              // Karpov wins 0 and 3; Kasparov wins 1 (Karpov White? no: odd
              // rows have Karpov Black, so 'W' is Kasparov's win); rest drawn.
              result: switch (i) {
                0 => 'W',
                1 => 'W',
                3 => 'B',
                _ => 'D',
              },
            ),
        ],
      );
      final container = await pumpWorkspace(tester, gamebase);

      await tester.tap(find.text('Advanced'));
      await settleFrames(tester);
      expect(find.byType(DatabaseAdvancedSearchPanel), findsOneWidget);
      await shoot(tester, 'wide-3-advanced-panel');
      // Fixed-width fields, never stretched across the pane.
      expect(
        tester.getSize(find.byType(DatabaseAdvancedSearchPanel)).width,
        lessThanOrEqualTo(kDatabaseAdvancedPanelWidth),
      );

      Future<void> pickPlayer(String fieldKey, String text, String name) async {
        await tester.enterText(
          find.descendant(
            of: find.byKey(ValueKey(fieldKey)),
            matching: find.byType(EditableText),
          ),
          text,
        );
        await tester.pump(const Duration(milliseconds: 300));
        await settleFrames(tester);
        await tester.tap(
          find.descendant(
            of: find.byKey(ValueKey(fieldKey)),
            matching: find.text(name),
          ),
        );
        await settleFrames(tester);
      }

      await pickPlayer('advanced-player', 'Karpov', 'Anatoly Karpov');
      await pickPlayer('advanced-opponent', 'Kasparov', 'Garry Kasparov');
      await tester.enterText(
        find.descendant(
          of: find.byKey(const ValueKey('advanced-year-from')),
          matching: find.byType(EditableText),
        ),
        '1984',
      );
      await tester.enterText(
        find.descendant(
          of: find.byKey(const ValueKey('advanced-year-to')),
          matching: find.byType(EditableText),
        ),
        '1990',
      );
      await shoot(tester, 'wide-4-advanced-filled');
      await tester.tap(find.byKey(const ValueKey('advanced-search-submit')));
      await settleFrames(tester);
      await shoot(tester, 'wide-5-karpov-vs-kasparov');

      final search =
          container.read(databaseGameSearchByTabIdProvider)['master']!;
      expect(search.player!.id, _karpovId);
      expect(search.opponent!.id, _kasparovId);
      final call = gamebase.playerGamesCalls.single;
      expect(call.params['opponentId'], _kasparovId);
      expect(call.params['dateFrom'], '1984-01-01');
      expect(call.params['dateTo'], '1991-01-01');

      final line = tester.widget<DatabaseSearchScoreLine>(
        find.byType(DatabaseSearchScoreLine),
      );
      expect(line.player, 'Anatoly Karpov');
      expect(line.opponent, 'Garry Kasparov');
      expect(
        line.score,
        const DatabaseSearchScore(wins: 2, draws: 6, losses: 1),
      );
      expect(find.text('1984–1990'), findsOneWidget);
    });

    testWidgets('a sparse event search asks before reading older games', (
      tester,
    ) async {
      final gamebase = _Gamebase(
        games: [
          for (var i = 0; i < 2600; i++)
            _row(i, event: i == 2500 ? 'Linares' : 'Tilburg'),
        ],
      );
      final container = await pumpWorkspace(tester, gamebase);
      setDatabaseGameSearch(
        container.read,
        'master',
        DatabaseGameSearch(player: _pick(_anatoly), event: 'Linares'),
      );
      await settleFrames(tester);
      // One load: 8 pages, no match yet, and no request on its own.
      expect(gamebase.playerGamesCalls, hasLength(8));
      expect(find.text('No games found'), findsNothing);
      await settleFrames(tester);
      expect(gamebase.playerGamesCalls, hasLength(8));

      await tester.tap(find.byKey(const ValueKey('database-search-older')));
      await settleFrames(tester);
      expect(gamebase.playerGamesCalls, hasLength(11));
      expect(find.text('Linares'), findsWidgets);
      expect(find.byKey(const ValueKey('database-search-older')), findsNothing);
    });

    testWidgets('phone layout: chips, then the player\'s games', (
      tester,
    ) async {
      final gamebase = _Gamebase(
        games: [
          for (var i = 0; i < 6; i++)
            _row(i, karpovWhite: i.isEven, result: i.isEven ? 'W' : 'D'),
        ],
      );
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 760);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            databaseWorkspaceArgsByTabIdProvider.overrideWith(
              (_) => const {'master': DatabaseWorkspaceArgs.twic()},
            ),
            gamebaseRepositoryProvider.overrideWithValue(gamebase),
            twicDatabaseTotalGamesProvider.overrideWith((_) async => 7100000),
            subscriptionProvider.overrideWith(
              (_) => FakeSubscription(SubscriptionState(isSubscribed: true)),
            ),
          ],
          child: MaterialApp(
            builder: (context, child) {
              ResponsiveHelper.init(context);
              return RepaintBoundary(key: phoneShotKey, child: child!);
            },
            home: Scaffold(
              body: CompactWebLayout(
                enabled: true,
                child: PhoneWebActions(
                  onBack: () {},
                  onProfile: ({onTodayOptions}) {},
                  onBotvinnik: () {},
                  onSearch: () {},
                  onPane: (_) {},
                  child: const DatabaseWorkspacePane(tabId: 'master'),
                ),
              ),
            ),
          ),
        ),
      );
      await settleFrames(tester);
      await tester.enterText(find.byType(TextField), 'Karpov');
      await tester.pump(const Duration(milliseconds: 300));
      await settleFrames(tester);
      expect(find.byType(DatabasePlayerChip), findsNWidgets(2));
      await shoot(tester, 'phone-1-karpov-player-chips');

      await tester.tap(find.text('Anatoly Karpov'));
      await settleFrames(tester);
      final container = ProviderScope.containerOf(
        tester.element(find.byType(DatabaseWorkspacePane)),
      );
      expect(
        container.read(databaseGameSearchByTabIdProvider)['master']?.player?.id,
        _karpovId,
      );
      expect(find.byType(PhoneLibraryGameCard), findsWidgets);
      expect(find.text('6 games found'), findsOneWidget);
      await shoot(tester, 'phone-2-anatoly-karpov-games');

      // Advanced opens as a modal on phones; its fields fill the width.
      await tester.tap(
        find.byWidgetPredicate(
          (w) => w is PhoneEventButton && w.label == 'Advanced search',
        ),
      );
      await settleFrames(tester);
      final panel = tester.widget<DatabaseAdvancedSearchPanel>(
        find.byType(DatabaseAdvancedSearchPanel),
      );
      expect(panel.compact, isTrue);
      expect(panel.initial.player?.id, _karpovId);
      await shoot(tester, 'phone-3-advanced');
      await tester.ensureVisible(find.text('Cancel'));
      await settleFrames(tester);
      await tester.tap(find.text('Cancel'));
      await settleFrames(tester);
      expect(find.byType(DatabaseAdvancedSearchPanel), findsNothing);
    });
  });
}
