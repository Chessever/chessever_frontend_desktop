import 'dart:convert';

import 'package:chessever/repository/supabase/game/game_repository.dart';
import 'package:chessever/repository/supabase/game/games.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> _row(String id, {int board = 1}) => <String, dynamic>{
  'id': id,
  'round_id': 'r1',
  'round_slug': 'round-1',
  'tour_id': 't1',
  'tour_slug': 'open',
  'name': 'Carlsen - Caruana',
  'fen': 'rnbqkbnr/pppppppp/8/8/4P3/8/PPPP1PPP/RNBQKBNR b KQkq - 0 1',
  'last_move': 'e2e4',
  'think_time': 12,
  'status': '*',
  'search': ['carlsen', 'caruana'],
  'board_nr': board,
  'last_move_time': '2026-12-01T14:03:11.250+00:00',
  'game_day': '2026-12-01',
  'last_clock_white': 5990,
  'last_clock_black': 6000,
  'date_start': '2026-12-01',
  'time_start': '15:00:00',
  'eco': 'B20',
  'opening_name': 'Sicilian Defense',
  'players': [
    {
      'name': 'Carlsen, Magnus',
      'title': 'GM',
      'rating': 2830,
      'fideId': 1503014,
      'fed': 'NOR',
      'clock': 5990,
      'team': '',
      'customPoints': 1.5,
    },
    {
      'name': 'Caruana, Fabiano',
      'title': 'GM',
      'rating': 2805.0,
      'fideId': 2020009,
      'fed': 'USA',
      'clock': 6000,
      'team': '',
    },
  ],
  'tours': {
    'name': 'Open',
    'tc': '90 min + 30 sec',
    'fide_tc': 'standard',
    'section_name': 'Open',
    'avg_elo': 2711.4,
    'group_broadcasts': {
      'id': 'gb1',
      'name': 'Winter Open 2026',
      'date_start': '2026-11-28',
      'date_end': '2026-12-06',
      'max_avg_elo': 2750,
      'time_control': 'standard',
    },
  },
  'round_schedule': {'name': 'Round 4', 'starts_at': '2026-12-01T15:00:00Z'},
};

List<Object?> _fields(Games game) => <Object?>[
  game.toJson().toString(),
  game.eventDateStart,
  game.eventDateEnd,
  game.eventMaxAvgElo,
  game.players?.map((p) => p.customPoints).toList(),
];

void main() {
  test('the browser decode matches the isolate round trip', () {
    final rows = <dynamic>[
      _row('g1'),
      _row('g2', board: 2),
      _row('g1', board: 9), // duplicate id: the first row wins
    ];
    // What the isolate parses: every row encoded and decoded again.
    final roundTrip = (jsonDecode(jsonEncode(rows)) as List).toList();

    final inline = decodeGameRowsInline(rows);
    final viaStrings = decodeGameRowsInline(roundTrip);

    expect(inline.map((g) => g.id), ['g1', 'g2']);
    expect(inline.first.boardNr, 1);
    expect(inline.map(_fields).toList(), viaStrings.map(_fields).toList());
  });
}
