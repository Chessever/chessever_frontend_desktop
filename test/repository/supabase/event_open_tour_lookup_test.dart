import 'dart:async';
import 'dart:convert';

import 'package:chessever/repository/supabase/game/game_repository.dart';
import 'package:chessever/repository/supabase/round/round_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Which lookup a request is.
String _lookupOf(Uri url) {
  final query = Uri.decodeComponent(url.query);
  if (url.path.endsWith('/games')) {
    return query.contains('status=in.') ? 'live' : 'recent';
  }
  if (query.contains('games!')) return 'playedRounds';
  return query.contains('starts_at=lte.') ? 'started' : 'upcoming';
}

const _latency = Duration(milliseconds: 40);

final _requests = <Uri>[];
var _inFlight = 0;
var _maxInFlight = 0;
var _answers = <String, Object>{};

List<Map<String, Object>> _tour(String id) => [
  {'tour_id': id, 'starts_at': '2026-12-01T10:00:00Z'},
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'http://127.0.0.1:54321',
      anonKey: 'LOCAL-FIXTURE-KEY',
      authOptions: const FlutterAuthClientOptions(autoRefreshToken: false),
      httpClient: MockClient((request) async {
        _requests.add(request.url);
        _inFlight++;
        if (_inFlight > _maxInFlight) _maxInFlight = _inFlight;
        try {
          await Future<void>.delayed(_latency);
          final answer = _answers[_lookupOf(request.url)] ?? const <Object>[];
          if (answer is int) {
            return http.Response(
              jsonEncode({'message': 'boom', 'code': 'XX000'}),
              answer,
              headers: {'content-type': 'application/json'},
              request: request,
            );
          }
          return http.Response(
            jsonEncode(answer),
            200,
            headers: {'content-type': 'application/json'},
            request: request,
          );
        } finally {
          _inFlight--;
        }
      }),
    );
  });

  tearDownAll(() async {
    await Supabase.instance.dispose();
  });

  setUp(() {
    _requests.clear();
    _inFlight = 0;
    _maxInFlight = 0;
    _answers = <String, Object>{};
  });

  test('a finished event resolves its tour in one round trip', () async {
    _answers = {'recent': _tour('t2'), 'started': _tour('t3')};
    final watch = Stopwatch()..start();
    final id = await GameRepository().getMostRelevantTourId(
      tourIds: const ['t1', 't2', 't3'],
    );
    watch.stop();
    // ignore: avoid_print
    print(
      'getMostRelevantTourId: ${_requests.length} requests, '
      'max $_maxInFlight in flight, ${watch.elapsedMilliseconds} ms '
      'at ${_latency.inMilliseconds} ms latency',
    );

    expect(id, 't2');
    // One after another, this waited for the live and the recent lookup
    // (2 x latency); an upcoming event waited for all four.
    expect(_maxInFlight, 4);
    expect(watch.elapsed, lessThan(_latency * 2));
  });

  test('an upcoming event resolves its tour in one round trip', () async {
    _answers = {'upcoming': _tour('t4')};
    final watch = Stopwatch()..start();
    final id = await GameRepository().getMostRelevantTourId(
      tourIds: const ['t1', 't4'],
    );
    watch.stop();
    // ignore: avoid_print
    print(
      'getMostRelevantTourId (upcoming): ${_requests.length} requests, '
      '${watch.elapsedMilliseconds} ms at ${_latency.inMilliseconds} ms '
      'latency',
    );

    expect(id, 't4');
    expect(watch.elapsed, lessThan(_latency * 2));
  });

  test('lookups keep their priority order', () async {
    _answers = {
      'live': _tour('t1'),
      'recent': _tour('t2'),
      'started': _tour('t3'),
      'upcoming': _tour('t4'),
    };
    expect(
      await GameRepository().getMostRelevantTourId(tourIds: const ['t1']),
      't1',
    );
    _answers = {'started': _tour('t3'), 'upcoming': _tour('t4')};
    expect(
      await GameRepository().getMostRelevantTourId(tourIds: const ['t1']),
      't3',
    );
    _answers = {'upcoming': _tour('t4')};
    expect(
      await GameRepository().getMostRelevantTourId(tourIds: const ['t1']),
      't4',
    );
    _answers = {};
    expect(
      await GameRepository().getMostRelevantTourId(tourIds: const ['t1']),
      isNull,
    );
  });

  test(
    'a failed lookup counts only when nothing ahead of it answered',
    () async {
      // A later lookup failing never hides an earlier answer.
      _answers = {'recent': _tour('t2'), 'upcoming': 500};
      expect(
        await GameRepository().getMostRelevantTourId(tourIds: const ['t1']),
        't2',
      );
      // An earlier lookup failing ends the search, as it did when the
      // lookups ran one after another, even though a later one answered.
      _answers = {'live': 500, 'recent': _tour('t2')};
      expect(
        await GameRepository().getMostRelevantTourId(tourIds: const ['t1']),
        isNull,
      );
    },
  );

  test('played round times ask for one game id per round', () async {
    _answers = {
      'playedRounds': [
        {
          'tour_id': 't1',
          'starts_at': '2026-12-02T10:00:00Z',
          'games': [
            {'id': 'g1'},
          ],
        },
        {
          'tour_id': 't1',
          'starts_at': '2026-12-01T10:00:00Z',
          'games': [
            {'id': 'g2'},
          ],
        },
      ],
    };
    final latest = await RoundRepository().getLatestPlayedRoundTimesByTourIds(
      const ['t1'],
    );
    expect(latest, {'t1': DateTime.parse('2026-12-02T10:00:00Z')});
    final params = _requests.single.queryParameters;
    expect(params['games.limit'], '1');
    expect(params['games.is_mirror'], 'eq.false');
  });
}
