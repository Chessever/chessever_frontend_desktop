import 'dart:convert';

import 'package:chessever/repository/supabase/game/game_repository.dart';
import 'package:chessever/utils/event_liveness.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final requests = <String>[];
  var games = <Map<String, Object?>>[];

  Map<String, Object?> game(String tourId, String at) => {
    'tour_id': tourId,
    'last_move': 'e2e4',
    'last_move_time': at,
  };

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'https://synthetic.invalid',
      anonKey: 'synthetic-anon',
      httpClient: MockClient((request) async {
        final table = request.url.pathSegments.last;
        requests.add(table);
        final asked = request.url.queryParameters['id'] ?? '';
        final rows = switch (table) {
          'games' => games,
          'tours' => [
            for (final (id, event) in [
              ('open', 'festival'),
              ('women', 'festival'),
              ('blitz', 'blitz-cup'),
            ])
              if (asked.contains(id)) {'id': id, 'group_broadcast_id': event},
          ],
          'group_broadcasts' => [
            for (final (id, control) in [
              ('festival', 'standard'),
              ('blitz-cup', 'blitz'),
            ])
              if (asked.contains(id)) {'id': id, 'time_control': control},
          ],
          _ => throw StateError('unexpected read of $table'),
        };
        return http.Response(
          jsonEncode(rows),
          200,
          request: request,
          headers: {'content-type': 'application/json'},
        );
      }),
    );
  });

  test('a repeated sweep asks only for the games', () async {
    final repository = GameRepository();
    final tours = LiveTourDirectory();
    games = [
      game('open', '2026-12-22T12:00:00Z'),
      game('women', '2026-12-22T12:05:00Z'),
    ];
    final first = await repository.getLiveGameActivityByEvent(tours: tours);
    expect(requests, ['games', 'tours', 'group_broadcasts']);
    expect(first.latestMoveByEvent.keys, ['festival']);
    expect(
      first.latestMoveByEvent['festival']!.toUtc(),
      DateTime.utc(2026, 12, 22, 12, 5),
    );
    expect(first.timeControlByEvent, {'festival': 'standard'});

    requests.clear();
    final again = await repository.getLiveGameActivityByEvent(tours: tours);
    expect(requests, ['games']);
    expect(again.latestMoveByEvent, first.latestMoveByEvent);
    expect(again.timeControlByEvent, first.timeControlByEvent);

    // A new tour is looked up on its own.
    requests.clear();
    games.add(game('blitz', '2026-12-22T12:06:00Z'));
    final grown = await repository.getLiveGameActivityByEvent(tours: tours);
    expect(requests, ['games', 'tours', 'group_broadcasts']);
    expect(grown.timeControlByEvent, {
      'festival': 'standard',
      'blitz-cup': 'blitz',
    });
  });

  test('a looked-up tour is asked for again after ten minutes', () {
    var now = DateTime(2026, 12, 22, 12);
    final tours = LiveTourDirectory(now: () => now)
      ..remember('open', eventId: 'festival', timeControl: 'standard');
    expect(tours['open']?.eventId, 'festival');
    now = now.add(LiveTourDirectory.maxAge);
    expect(tours['open'], isNull);
  });
}
