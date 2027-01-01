import 'dart:async';
import 'dart:convert';

import 'package:chessever/desktop/setup/web_setup.dart';
import 'package:chessever/repository/gamebase/gamebase_repository.dart';
import 'package:chessever/repository/gamebase/memorial_player.dart';
import 'package:chessever/repository/supabase/calendar_event/calendar_event.dart';
import 'package:chessever/repository/supabase/calendar_event/calendar_event_repository.dart';
import 'package:chessever/repository/supabase/chess_player/chess_player_repository.dart';
import 'package:chessever/repository/supabase/group_broadcast/group_broadcast.dart';
import 'package:chessever/repository/supabase/group_broadcast/group_tour_repository.dart';
import 'package:chessever/screens/group_event/model/tour_event_card_model.dart';
import 'package:chessever/screens/favorites/tabs/favorites_players_tab.dart'
    show worldPlayersSearchProvider;
import 'package:chessever/screens/group_event/providers/live_group_broadcast_id_provider.dart';
import 'package:chessever/screens/group_event/providers/supabase_combined_search_provider.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

Map<String, dynamic> _row(int id, String name, int? rating) => {
  'fideid': id,
  'name': name,
  'title': null,
  'rating': rating,
  'country': 'NOR',
};

/// Rows, or null for the error a cancelled statement gives.
typedef _Answer = List<Map<String, dynamic>>? Function();

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final functionCalls = <Map<String, dynamic>>[];
  final tableCalls = <Uri>[];
  final broadcastCalls = <Uri>[];
  final calendarCalls = <Uri>[];
  late _Answer function;
  late _Answer table;
  late List<Map<String, dynamic>>? Function(Uri uri) broadcasts;
  late List<Map<String, dynamic>>? Function(Uri uri) calendarEvents;

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'https://fixture.supabase.co',
      anonKey: 'fixture-key',
      httpClient: MockClient((request) async {
        List<Map<String, dynamic>>? rows = const [];
        if (request.url.path.endsWith('/rpc/search_chess_players')) {
          functionCalls.add(jsonDecode(request.body) as Map<String, dynamic>);
          rows = function();
        } else if (request.url.path.endsWith('/chess_players')) {
          tableCalls.add(request.url);
          rows = table();
        } else if (request.url.path.endsWith('/group_broadcasts')) {
          broadcastCalls.add(request.url);
          rows = broadcasts(request.url);
        } else if (request.url.path.endsWith('/calendar_events')) {
          calendarCalls.add(request.url);
          rows = calendarEvents(request.url);
        }
        return http.Response(
          jsonEncode(
            rows ??
                {
                  'code': '57014',
                  'message': 'canceling statement due to statement timeout',
                },
          ),
          rows == null ? 500 : 200,
          request: request,
          headers: {'content-type': 'application/json'},
        );
      }),
    );
  });
  tearDownAll(() => Supabase.instance.dispose());
  setUp(() {
    functionCalls.clear();
    tableCalls.clear();
    broadcastCalls.clear();
    calendarCalls.clear();
    function = () => const [];
    table = () => const [];
    broadcasts = (_) => const [];
    calendarEvents = (_) => const [];
  });

  List<String> names(PlayerNameSearchResult result) => [
    for (final player in result.players) player.name,
  ];

  test('words drop case, accents, commas, dots and pattern signs', () {
    expect(playerNameSearchWords(' Müller,  J.R. '), ['muller']);
    expect(playerNameSearchWords('Carlsen, Magnus'), ['carlsen', 'magnus']);
    expect(playerNameSearchWords(r'%% __ *\ a'), isEmpty);
    expect(playerNameSearchWords("O'Connor 1503014"), ["o'connor", '1503014']);
    expect(playerNameSearchWords('Карлсен'), ['карлсен']);
  });

  test('a name goes to the database function only, in rating order', () async {
    function =
        () => [
          _row(1, 'Carlsen, Magnus', 2830),
          _row(2, 'Sanico, Magnus Carlsen', 1500),
        ];
    final result = await ChessPlayerRepository().searchPlayersByNameWords(
      query: 'Carlsen, Magnus',
      limit: 25,
    );
    expect(functionCalls, [
      {'search_query': 'carlsen magnus =', 'max_results': 25},
    ]);
    expect(tableCalls, isEmpty);
    expect(names(result), ['Carlsen, Magnus', 'Sanico, Magnus Carlsen']);
    expect(result.complete, isTrue);
  });

  test('lookalikes without the typed words are left out', () async {
    function = () => [_row(1, 'Tatar, Stefan', 2000)];
    final result = await ChessPlayerRepository().searchPlayersByNameWords(
      query: 'tata steel',
    );
    expect(result.players, isEmpty);
    expect(result.complete, isTrue);
  });

  test('two-letter words also read strong players, by rating', () async {
    table = () => [_row(1, 'Ding, Liren', 2730)];
    function = () => [_row(2, 'Li, Chao', 2500), _row(1, 'Ding, Liren', 2730)];
    final repository = ChessPlayerRepository();
    final mixed = await repository.searchPlayersByNameWords(
      query: 'li',
      limit: 25,
    );
    expect(names(mixed), ['Ding, Liren', 'Li, Chao']);
    expect(functionCalls, hasLength(1));
    final sent = tableCalls.single.queryParametersAll;
    expect(sent['rating'], ['gte.2300', 'lt.3300']);
    // With the name filter alone the database reads its whole name index for
    // two letters and runs into the visitor's time limit.
    expect(sent['or'], ['(name.ilike."%li%",games.lt.0)']);
    expect(sent.containsKey('name'), isFalse);

    functionCalls.clear();
    final filled = await repository.searchPlayersByNameWords(
      query: 'li',
      limit: 1,
    );
    expect(names(filled), ['Ding, Liren']);
    expect(functionCalls, isEmpty, reason: 'strong players fill the list');
  });

  test('a three-letter word is looked for anywhere in the name', () async {
    function = () => [_row(1, 'Li, Wei', 1900), _row(2, 'Wei, Li', 1800)];
    final repository = ChessPlayerRepository();
    final both = await repository.searchPlayersByNameWords(query: 'Li Wei');
    expect(names(both), ['Li, Wei', 'Wei, Li']);
    await repository.searchPlayersByNameWords(query: 'van for');
    await repository.searchPlayersByNameWords(query: 'jan');
    expect(functionCalls.map((call) => call['search_query']), [
      'li wei% =',
      'van% for =',
      'jan% =',
    ]);
    expect(tableCalls, isEmpty, reason: 'the function finds everyone');
  });

  test('two two-letter words search strong players at the same time', () async {
    final callsWhenFunctionRan = <int>[];
    function = () {
      callsWhenFunctionRan.add(tableCalls.length);
      return const [];
    };
    await ChessPlayerRepository().searchPlayersByNameWords(query: 'li yu');
    expect(callsWhenFunctionRan, [1, 1]);
    expect(tableCalls.single.queryParametersAll['or'], [
      '(name.ilike."%li%",games.lt.0)',
      '(name.ilike."%yu%",games.lt.0)',
    ]);
  });

  test('two-letter words each get a turn as the start', () async {
    function =
        () => [
          if (functionCalls.length == 1) ...[
            _row(1, 'Li, Yu', 1900),
            _row(2, 'Li, Na', 2429),
          ] else
            _row(3, 'Yu, Li', 2100),
        ];
    final repository = ChessPlayerRepository();
    final both = await repository.searchPlayersByNameWords(query: 'Li Yu');
    expect(functionCalls.map((call) => call['search_query']), [
      'li% yu =',
      'yu% li =',
    ]);
    expect(names(both), ['Yu, Li', 'Li, Yu']);
    expect(both.complete, isTrue);

    // One of the two fails: the other's players stay, marked incomplete.
    functionCalls.clear();
    function =
        () => functionCalls.length == 1 ? null : [_row(3, 'Yu, Li', 2100)];
    final partial = await repository.searchPlayersByNameWords(query: 'li yu');
    expect(names(partial), ['Yu, Li']);
    expect(partial.complete, isFalse);
  });

  test('a failed function gets one bounded second try', () async {
    function = () => null;
    table = () => [_row(1, 'Carlsen, Magnus', 2830)];
    final repository = ChessPlayerRepository();
    final result = await repository.searchPlayersByNameWords(query: 'carlsen');
    expect(names(result), ['Carlsen, Magnus']);
    expect(result.complete, isFalse);
    expect(functionCalls, hasLength(1));
    expect(
      tableCalls.single.queryParametersAll['rating'],
      contains('gte.2300'),
    );

    table = () => const [];
    await expectLater(
      repository.searchPlayersByNameWords(query: 'carlsen'),
      throwsA(isA<PostgrestException>()),
      reason: 'no strong match does not mean no match',
    );
    tableCalls.clear();
    table = () => null;
    await expectLater(
      repository.searchPlayersByNameWords(query: 'carlsen'),
      throwsA(isA<PostgrestException>()),
    );
    expect(tableCalls, hasLength(1));
  });

  test('a title next to a name keeps the players who hold it', () async {
    function =
        () =>
            functionCalls.last['search_query'] == 'carlsen ='
                ? [
                  {..._row(1, 'Carlsen, Magnus', 2830), 'title': 'GM'},
                  _row(2, 'Carlsen, Henrik', 2063),
                ]
                : const [];
    final result = await ChessPlayerRepository().searchPlayersByNameOrTitle(
      query: 'gm Carlsen',
    );
    expect(names(result), ['Carlsen, Magnus']);
  });

  test('a title alone lists its highest rated players', () async {
    table =
        () => [
          {..._row(3, 'Hou, Yifan', 2630), 'title': 'WGM'},
        ];
    final result = await ChessPlayerRepository().searchPlayersByNameOrTitle(
      query: 'wgm',
    );
    expect(names(result), ['Hou, Yifan']);
    expect(tableCalls.single.queryParameters['title'], contains('WGM'));
  });

  test('the setup card shows a failed search as failed, not empty', () async {
    function = () => null;
    table = () => null;
    final container = ProviderContainer();
    addTearDown(container.dispose);
    const ask = (country: 'NOR', query: 'carlsen');
    container.listen(webSetupPlayersProvider(ask), (_, _) {});
    await expectLater(
      container.read(webSetupPlayersProvider(ask).future),
      throwsA(isA<PostgrestException>()),
    );
    function = () => [_row(1, 'Carlsen, Magnus', 2830)];
    container.invalidate(webSetupPlayersProvider(ask));
    final found = await container.read(webSetupPlayersProvider(ask).future);
    expect(found.single.name, 'Carlsen, Magnus');
    expect(found.single.federation, 'NOR');
  });

  test('the setup card calls an incomplete empty search failed', () async {
    // "gm carlsen" matches no name, the search for "carlsen" fails, and its
    // fallback only knows a Carlsen without the title.
    function =
        () =>
            functionCalls.last['search_query'] == 'carlsen =' ? null : const [];
    table = () => [_row(2, 'Carlsen, Henrik', 2310)];
    final container = ProviderContainer();
    addTearDown(container.dispose);
    const ask = (country: 'NOR', query: 'gm carlsen');
    container.listen(webSetupPlayersProvider(ask), (_, _) {});
    await expectLater(
      container.read(webSetupPlayersProvider(ask).future),
      throwsStateError,
    );
  });

  test('nothing to search for sends no request', () async {
    final result = await ChessPlayerRepository().searchPlayersByNameWords(
      query: '%% a',
    );
    expect(result.players, isEmpty);
    expect(functionCalls, isEmpty);
    expect(tableCalls, isEmpty);
  });

  test('a failed search is marked, and searched again next time', () async {
    final container = ProviderContainer(
      overrides: [
        liveGroupBroadcastIdsProvider.overrideWith(
          (_) => Stream.value(const <String>[]),
        ),
        groupBroadcastRepositoryProvider.overrideWithValue(_NoEvents()),
      ],
    );
    addTearDown(container.dispose);
    final provider = supabaseCombinedSearchProvider('zzqxname');
    container.listen(provider, (_, _) {});

    function = () => null;
    expect((await container.read(provider.future)).playersFailed, isTrue);

    function = () => [_row(9, 'Zzqxname, Test', 1800)];
    container.invalidate(provider);
    final retried = await container.read(provider.future);
    expect(retried.playersFailed, isFalse);
    expect(retried.playerResults.single.player?.name, 'Zzqxname, Test');
    expect(retried.playerResults.single.player?.id, 'search_9');

    functionCalls.clear();
    container.invalidate(provider);
    await container.read(provider.future);
    expect(functionCalls, isEmpty, reason: 'a good answer is kept');
  });

  test(
    'Favorites keeps the newest answer and retries the same words',
    () async {
      final repository = _AllPlayers();
      final container = ProviderContainer(
        overrides: [
          chessPlayerRepositoryProvider.overrideWithValue(repository),
          gamebaseRepositoryProvider.overrideWithValue(_NoMemorials()),
        ],
      );
      addTearDown(container.dispose);
      container.listen(worldPlayersSearchProvider, (_, _) {});
      final notifier = container.read(worldPlayersSearchProvider.notifier);
      List<String> names() => [
        for (final p in container.read(worldPlayersSearchProvider).players)
          p.name,
      ];
      ChessPlayer player(String name) => ChessPlayer(fideid: 9, name: name);

      final old = notifier.search('zzqxold');
      final latest = notifier.search('zzqxnew');
      repository.answers['zzqxnew']!.complete([player('New, Zzqxnew')]);
      await latest;
      repository.answers['zzqxold']!.complete([player('Old, Zzqxold')]);
      await old;
      expect(names(), ['New, Zzqxnew']);

      final failing = notifier.search('zzqxfail');
      repository.answers['zzqxfail']!.completeError(Exception('timeout'));
      await failing;
      expect(container.read(worldPlayersSearchProvider).error, isNotNull);
      final retry = notifier.retry();
      repository.answers['zzqxfail']!.complete([player('Zzqxfail, Test')]);
      await retry;
      expect(names(), ['Zzqxfail, Test']);
    },
  );

  test('a search leads with the event a reader means', () {
    // Every event below is as the catalog had it on this day.
    final now = DateTime.utc(2026, 12, 26, 12);
    List<String> search(String query, Map<String, String> events) {
      final found = [
        for (final MapEntry(key: name, value: days) in events.entries)
          GroupBroadcast(
            id: name,
            createdAt: DateTime.utc(2026),
            name: name,
            search: const [],
            dateStart: DateTime.parse('${days.split('/').first}T00:00:00Z'),
            dateEnd: DateTime.parse('${days.split('/').last}T00:00:00Z'),
          ),
      ];
      sortEventsForSearch(found, query, now: now);
      return [for (final event in found) event.name];
    }

    const rapidBlitz = 'FIDE World Rapid & Blitz Championships 2026';
    const youth = 'FIDE World Rapid and Blitz U7-U17 Chess Championships 2026';
    const match = 'FIDE World Chess Championship 2026';
    const world = {
      '2023 FIDE World Rapid Championship': '2023-12-26/2023-12-28',
      '2023 FIDE World Blitz Championship': '2023-12-29/2023-12-30',
      'FIDE World Rapid Championship': '2023-06-06/2023-06-08',
      rapidBlitz: '2026-12-26/2026-12-30',
      youth: '2026-12-09/2026-12-14',
      'FIDE Freestyle Chess World Championship 2027 - Qualifiers':
          '2026-11-30/2026-12-18',
      match: '2026-11-24/2026-12-10',
      'FIDE World Championship 2024': '2024-11-25/2024-12-12',
    };
    // Running now, although older events carry the very words.
    for (final query in ['world rapid championship', 'world blitz']) {
      expect(search(query, world).first, rapidBlitz, reason: query);
    }
    for (final query in ['World Rapid', 'world rapid and blitz']) {
      expect(search(query, world).take(2), [rapidBlitz, youth], reason: query);
    }
    // Its name comes before what is running; the older edition after that.
    expect(search('world championship 2026', world).first, match);
    expect(search('World Championship', world).take(3), [
      match,
      rapidBlitz,
      'FIDE World Championship 2024',
    ]);
    // A typed year is meant.
    expect(
      search('2023 world rapid', world).first,
      '2023 FIDE World Rapid Championship',
    );

    const clubCup = {
      'European Chess Club Cup': '2024-10-20/2024-10-26',
      '41st European Chess Club Cup 2026': '2026-10-17/2026-10-23',
    };
    for (final query in ['european club cup', '41st european club cup']) {
      expect(search(query, clubCup).first, '41st European Chess Club Cup 2026');
    }

    const speed = {
      'Speed Chess Championship XI (2026–27)': '2026-11-16/2027-02-07',
      "Women's Speed Chess Championship 2026": '2026-07-06/2026-08-07',
      'Chess.com Speed Chess Championship 2025': '2026-02-07/2026-02-08',
    };
    expect(
      search('speed chess championship', speed).first,
      'Speed Chess Championship XI (2026–27)',
    );
    // The brand is not the word "chess".
    expect(
      search('chess.com', speed).first,
      'Chess.com Speed Chess Championship 2025',
    );
    expect(
      search('chess', const {
        'Norway Open': '2026-06-02/2026-06-08',
        'Norway Chess': '2026-05-25/2026-06-05',
      }).first,
      'Norway Chess',
    );
  });

  // Countrymen > Events listed Spain, Germany and Berlin under India, because
  // "Spain" ends with India's code IN (31 Dec 2026).
  test('a country lists its own events, not places that end like its code', () {
    bool listed(String place, String name, String code) {
      final (:names, code: fide) = countryLocationPatterns(
        countryName: name,
        countryCode: code,
      );
      RegExp dart(String pattern, {required bool caseSensitive}) => RegExp(
        pattern
            .replaceAll('[^[:alnum:]]', r'[^\p{L}\p{N}]')
            .replaceAll('[[:space:]]', r'\s'),
        caseSensitive: caseSensitive,
        unicode: true,
      );
      return dart(names, caseSensitive: false).hasMatch(place) ||
          fide != null && dart(fide, caseSensitive: true).hasMatch(place);
    }

    for (final (place, name, code) in const [
      ('Madurai, India', 'India', 'IN'),
      ('Auckland, New Zealand.', 'New Zealand', 'NZ'),
      ('Riga (LAT)', 'Latvia', 'LV'),
      ('Ciudad de México, México', 'Mexico', 'MX'),
      ('Hungary, Budapest', 'Hungary', 'HU'),
      ('New York City, USA.', 'United States', 'US'),
    ]) {
      expect(listed(place, name, code), isTrue, reason: '$place in $name');
    }
    for (final (place, name, code) in const [
      ('Madrid, Spain', 'India', 'IN'),
      ('Berlin', 'India', 'IN'),
      ('Various', 'United States', 'US'),
      ('Querétaro, México', 'Colombia', 'CO'),
      ('San Jose, Costa Rica', 'Canada', 'CA'),
      ('Ninh Binh City, Viet Nam', 'Namibia', 'NA'),
      ('Lisle, IL', 'Israel', 'IL'),
      ('Turkistan, Kazakhstan', 'Turkey', 'TR'),
      ('Goyang, South Korea', 'North Korea', 'KP'),
    ]) {
      expect(listed(place, name, code), isFalse, reason: '$place in $name');
    }
  });

  test('event location patterns match countries, diacritics and places without false hits', () {
    expect(eventLocationSearchPatterns('india'), hasLength(1));
    expect(matchesEventLocation('Bhilwara, India', 'india'), isTrue);
    expect(matchesEventLocation('Kolkata, IND', 'india'), isTrue);
    expect(matchesEventLocation('Indianapolis, Indiana, USA', 'india'), isFalse);
    expect(
      matchesEventLocation('Cartagena de Indias, Colombia', 'india'),
      isFalse,
    );

    expect(matchesEventLocation('Istanbul, Türkiye', 'turkey'), isTrue);
    expect(matchesEventLocation('Ankara, TUR', 'turkey'), isTrue);
    expect(matchesEventLocation('Turkistan, Kazakhstan', 'turkey'), isFalse);

    expect(matchesEventLocation('Wrocław, Poland', 'wroclaw'), isTrue);
    expect(matchesEventLocation('Bogotá, Colombia', 'bogota'), isTrue);
    expect(matchesEventLocation('Málaga, Spain', 'malaga'), isTrue);
    expect(matchesEventLocation('Łódź, Poland', 'lodz'), isTrue);
    expect(eventLocationSearchPatterns('wroclaw').single, contains('[lłĺļľ]'));
    expect(eventLocationSearchPatterns('new delhi'), hasLength(2));
    expect(
      matchesEventLocation(
        'Indira Gandhi Sports Complex, New Delhi, India',
        'new delhi',
      ),
      isTrue,
    );
    expect(matchesEventLocation('New York, United States', 'new delhi'), isFalse);

    expect(eventLocationSearchPatterns('li'), isEmpty);
    expect(eventLocationSearchPatterns('in'), isEmpty);
    expect(eventLocationSearchPatterns('no'), isEmpty);
    expect(matchesEventLocation('New York, United States', 'us'), isTrue);
    expect(matchesEventLocation('New York City, USA', 'usa'), isTrue);
  });

  test(
    'event search merges FTS and location matches and survives location failures',
    () async {
      Map<String, dynamic> eventRow({
        required String id,
        required String name,
        required String dateStart,
        String? location,
      }) => {
        'id': id,
        'created_at': '2026-12-01T00:00:00Z',
        'name': name,
        'search': <String>[],
        'max_avg_elo': 2500,
        'date_start': dateStart,
        'date_end': dateStart,
        'time_control': 'Standard',
        'tours': [
          {'id': 'tour_$id', if (location != null) 'location': location},
        ],
      };

      broadcasts = (uri) {
        if (uri.queryParameters.containsKey('search_fts')) {
          return [
            eventRow(
              id: 'all_india_2025',
              name: 'All India Open 2025',
              dateStart: '2025-10-01T00:00:00Z',
              location: null,
            ),
          ];
        }
        if (uri.queryParameters.containsKey('tours.info->>location')) {
          return [
            eventRow(
              id: 'all_india_2025',
              name: 'All India Open 2025',
              dateStart: '2025-10-01T00:00:00Z',
              location: 'Mumbai, India',
            ),
            eventRow(
              id: 'bhilwara_2026',
              name: '3rd Bhilwara International Open 2026',
              dateStart: '2026-12-25T00:00:00Z',
              location: 'Bhilwara, India',
            ),
          ];
        }
        return const [];
      };

      final merged = await GroupBroadcastRepository()
          .searchGroupBroadcastsFromSupabase('india');

      expect(merged.map((e) => e.id).toList(), [
        'bhilwara_2026',
        'all_india_2025',
      ]);
      expect(merged[0].location, 'Bhilwara, India');
      expect(merged[1].location, 'Mumbai, India');
      expect(
        broadcastCalls.any(
          (uri) => uri.queryParameters['tours.info->>location']?.startsWith(
            'imatch.',
          ) ??
          false,
        ),
        isTrue,
      );

      broadcasts = (uri) {
        if (uri.queryParameters.containsKey('tours.info->>location')) {
          return null;
        }
        if (uri.queryParameters.containsKey('search_fts')) {
          return [
            eventRow(
              id: 'all_india_2025',
              name: 'All India Open 2025',
              dateStart: '2025-10-01T00:00:00Z',
              location: 'Mumbai, India',
            ),
          ];
        }
        return const [];
      };

      final fallback = await GroupBroadcastRepository()
          .searchGroupBroadcastsFromSupabase('india');
      expect(fallback.map((e) => e.id).toList(), ['all_india_2025']);
    },
  );

  test('location matches rank running and recent events ahead of old title hits', () {
    final now = DateTime.utc(2026, 12, 29, 12);
    final events = [
      GroupBroadcast(
        id: 'old_title',
        createdAt: now,
        name: 'All India Open 2023',
        search: const [],
        dateStart: DateTime.utc(2023, 5, 1),
        dateEnd: DateTime.utc(2023, 5, 10),
        location: 'Pune, India',
      ),
      GroupBroadcast(
        id: 'recent_loc',
        createdAt: now,
        name: 'Chennai Grand Masters 2026',
        search: const [],
        dateStart: DateTime.utc(2026, 7, 16),
        dateEnd: DateTime.utc(2026, 7, 22),
        location: 'Chennai, India',
      ),
      GroupBroadcast(
        id: 'running_loc',
        createdAt: now,
        name: '3rd Bhilwara International Open 2026',
        search: const [],
        dateStart: DateTime.utc(2026, 12, 25),
        dateEnd: DateTime.utc(2026, 12, 30),
        location: 'Bhilwara, India',
      ),
    ];

    sortEventsForSearch(events, 'india', now: now);

    expect(events.map((e) => e.id).toList(), [
      'running_loc',
      'recent_loc',
      'old_title',
    ]);
  });

  test(
    'event cards keep location and calendar search queries country and city',
    () async {
      final broadcastCard = GroupEventCardModel.fromGroupBroadcast(
        GroupBroadcast(
          id: 'madurai_2026',
          createdAt: DateTime.utc(2026, 12, 1),
          name: 'Athens of the East 6th International Grandmaster Open 2026',
          search: const [],
          location: 'Madurai, India',
        ),
        const [],
      );
      expect(broadcastCard.location, 'Madurai, India');

      final calendarCard = GroupEventCardModel.fromCalendarEvent(
        CalendarEvent(
          name: 'Quantbox Chennai Grand Masters 2026',
          createdAt: DateTime.utc(2026, 7, 1),
          location: '',
          country: 'India',
          city: 'Chennai',
          countryCode: 'IND',
        ),
      );
      expect(calendarCard.location, 'India');
      expect(calendarCard.searchTerms, ['India', 'Chennai', 'IND']);

      calendarEvents = (_) => const [];
      await CalendarEventRepository().searchCalendarEvents('turkey');
      final orClause = calendarCalls.single.queryParameters['or'] ?? '';
      expect(orClause, contains('country.ilike.%turkey%'));
      expect(orClause, contains('city.ilike.%turkey%'));
      expect(orClause, contains('country.ilike.%türkiye%'));
      expect(orClause, contains('location.ilike.%türkiye%'));
    },
  );
}

class _NoEvents extends Fake implements GroupBroadcastRepository {
  @override
  Future<List<GroupBroadcast>> searchGroupBroadcastsFromSupabase(
    String query, {
    bool throwOnError = false,
  }) async => [];
}

class _AllPlayers extends Fake implements ChessPlayerRepository {
  final answers = <String, Completer<List<ChessPlayer>>>{};

  @override
  Future<List<ChessPlayer>> getTopPlayers({
    int limit = 30,
    int offset = 0,
    Iterable<String>? titles,
  }) async => const [];

  @override
  Future<List<ChessPlayer>> searchAllPlayers({
    required String query,
    int limit = 30,
    int offset = 0,
    Iterable<String>? titles,
  }) => (answers[query] = Completer()).future;
}

class _NoMemorials extends Fake implements GamebaseRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      Future<List<MemorialPlayer>>.value(const []);
}
