import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:chessever/repository/supabase/game/game_repository.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late http.Request request;
  http.Response Function(http.Request)? server;
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'https://fixture.supabase.co',
      anonKey: 'fixture-key',
      httpClient: MockClient((r) async {
        request = r;
        if (server case final answer?) return answer(r);
        return http.Response(
          jsonEncode([
            {
              'id': 'g',
              'tour_id': 't',
              'tour_slug': 't',
              'round_id': 'r',
              'round_slug': 'round-1',
              'status': '*',
              'players': [],
            },
          ]),
          200,
          request: r,
          headers: {'content-type': 'application/json'},
        );
      }),
    );
  });
  tearDownAll(() async {
    await Supabase.instance.dispose();
  });
  test(
    'Combined uses a lightweight, deterministic page scoped to both real ids',
    () async {
      final rows = await GameRepository().getCombinedRoundGamesPage(
        't',
        'r',
        offset: 16,
        limit: 1000,
      );
      final params = request.url.queryParameters;
      expect(params['tour_id'], 'eq.t');
      expect(params['round_id'], 'eq.r');
      expect(params['is_mirror'], 'eq.false');
      expect(params['order'], 'board_nr.asc.nullslast,id.asc.nullslast');
      expect(params['offset'], '16');
      expect(params['limit'], '1000');
      final columns = params['select']!;
      expect(RegExp(r'\bpgn\b').hasMatch(columns), isFalse);
      expect(columns, contains('players'));
      expect(columns, contains('last_clock_white'));
      expect(rows.single.id, 'g');
    },
  );
  test('an event reads its round and event once, not in every row', () async {
    final asked = <String>[];
    var newRound = false;
    var firstGame = 0;
    Map<String, Object?> row(int i) => {
      'id': 'g${i.toString().padLeft(4, '0')}',
      'tour_id': 't',
      'tour_slug': 't',
      'round_id': i == 1100 ? 'late' : 'r${i % 2}',
      'round_slug': 'round',
      'status': '1-0',
      'players': [],
    };
    server = (r) {
      final table = r.url.pathSegments.last;
      final q = r.url.queryParameters;
      asked.add(table);
      final body = switch (table) {
        'tours' => {
          'name': 'Open',
          'section_name': 'Open',
          'tc': '15+10',
          'avg_elo': 2500,
          'group_broadcasts': {'name': 'World Rapid', 'time_control': 'rapid'},
        },
        'rounds' => [
          for (final id in ['r0', 'r1', if (newRound) 'late'])
            {
              'id': id,
              'name': 'Round $id',
              'starts_at': '2026-12-28T11:05:00Z',
            },
        ],
        _ =>
          [
                for (var i = firstGame; i <= 1100; i++)
                  if ('gt.${row(i)['id']}'.compareTo(q['id'] ?? '') > 0) row(i),
              ]
              .skip(int.parse(q['offset'] ?? '0'))
              .take(int.parse(q['limit']!))
              .toList(),
      };
      if (table == 'games') {
        expect(q['select'], isNot(contains('(')), reason: 'Nothing nested.');
        expect(q['tour_id'], 'eq.t');
      }
      // The last round is created while the games are read.
      if (table == 'rounds') newRound = true;
      return http.Response(
        jsonEncode(body),
        200,
        request: r,
        headers: {'content-type': 'application/json'},
      );
    };
    addTearDown(() => server = null);

    final games = await GameRepository().getGamesByTourId('t');
    expect(games.map((game) => game.id).toSet(), hasLength(1101));
    expect(games.every((game) => game.timeControl == 'rapid'), isTrue);
    expect(games.every((game) => game.sectionName == 'Open'), isTrue);
    expect(games.every((game) => game.roundStartsAt != null), isTrue);
    expect(asked.where((table) => table == 'tours'), hasLength(1));
    expect(asked.where((table) => table == 'rounds'), hasLength(2));

    // A game deleted between two pages hides no other one.
    final answer = server!;
    server = (r) {
      final response = answer(r);
      if (r.url.pathSegments.last == 'games') firstGame = 1;
      return response;
    };
    final whole = await GameRepository().getTourGameUpdates('t');
    expect(whole.map((game) => game.id).toSet(), hasLength(1101));
    expect(whole.every((game) => game.sectionName == 'Open'), isTrue);

    // The refresh of the rounds being played reads nothing but them.
    asked.clear();
    await GameRepository().getTourGameUpdates('t', roundIds: ['r1', 'r3']);
    expect(asked.toSet(), {'games'});
    expect(request.url.queryParameters['round_id'], 'in.("r1","r3")');
    expect(request.url.queryParameters['select'], isNot(contains('players')));
  });
  test('counting an event does not read its games', () async {
    // One row of many: the server answers 206, not 200.
    server =
        (r) => http.Response(
          '',
          206,
          request: r,
          headers: {'content-range': '0-0/1022'},
        );
    addTearDown(() => server = null);
    final repo = GameRepository();
    final counts = {
      'event': await repo.countGamesByTourId('t'),
      'rounds': await repo.countEventRailGamesByRoundIds(['r1', 'r2']),
    };
    expect(counts, {'event': 1022, 'rounds': 1022});
    expect(request.method, 'HEAD');
    expect(request.url.queryParameters['limit'], '1');
    server =
        (r) => http.Response(
          '',
          200,
          request: r,
          headers: {'content-range': '*/0'},
        );
    expect(await repo.countGamesByTourId('t'), 0);
  });
  test('invalid bounds fail before a request', () async {
    final repo = GameRepository();
    for (final bounds in [(-1, 16), (0, 0), (0, 1001)]) {
      await expectLater(
        repo.getCombinedRoundGamesPage(
          't',
          'r',
          offset: bounds.$1,
          limit: bounds.$2,
        ),
        throwsArgumentError,
      );
    }
  });
}
