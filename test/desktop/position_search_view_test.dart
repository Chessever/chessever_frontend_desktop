import 'dart:convert';

import 'package:chessever/desktop/position_search/position_search_data.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

const _fen = '3r2k1/pb3ppp/1p2p1n1/1Pp1P1q1/8/P1Q1PPP1/1B1RB2P/6K1 w - - 0 1';
const _names = [
  'Magnus Carlsen',
  'Hikaru Nakamura',
  'Fabiano Caruana',
  'Wesley So',
  'Alireza Firouzja',
  'Arjun Erigaisi',
  'Anish Giri',
  'Vincent Keymer',
  'Nihal Sarin',
  'Levon Aronian',
];

// Sample results for layout and paging tests, independent of live games.
http.Response _page(List<int> ids, {bool more = false}) => http.Response.bytes(
  utf8.encode(
    jsonEncode({
      'games': [
        for (final i in ids)
          {
            'id': 'game-$i',
            'white': _names[i * 2],
            'black': _names[i * 2 + 1],
            'whiteTitle': 'GM',
            'blackTitle': 'GM',
            'whiteElo': 2830 - i * 21,
            'blackElo': 2800 - i * 18,
            'result': ['W', 'D', 'B'][i % 3],
            'event':
                ['Winter Invitational', 'Masters Open', 'City Rapid'][i % 3],
            'date': '2026-12-${14 - i}T15:00:00Z',
          },
      ],
      'hasMore': more,
    }),
  ),
  200,
);

void main() {
  test(
    'production opens search directly and can fall back on a blocked read',
    () async {
      for (final host in [
        'https://app.chessever.com/',
        'https://chessever.com/',
        'https://chessever.com/webapp/',
      ]) {
        final requests = <Uri>[];
        final client = MockClient((request) async {
          requests.add(request.url);
          if (requests.length == 1) throw http.ClientException('Cross origin');
          return _page([0]);
        });
        final result = await fetchPositionMatches(
          client,
          _fen,
          3,
          document: Uri.parse(host),
        );
        expect(result.games.single.id, 'game-0');
        expect(requests.map((u) => u.origin + u.path), [
          'https://chessever.com/api/games/search',
          '${host}_rankings/api/games/search',
        ]);
        for (final url in requests) {
          expect(url.queryParameters, {'fen': _fen, 'page': '3'});
        }
      }
    },
  );

  test('preview hosts only use their own binding', () async {
    final requests = <Uri>[];
    final client = MockClient((request) async {
      requests.add(request.url);
      return _page([]);
    });
    await fetchPositionMatches(
      client,
      _fen,
      0,
      document: Uri.parse('https://preview.example/'),
    );
    expect(requests.single.host, 'preview.example');
    expect(requests.single.path, '/_rankings/api/games/search');
  });
}
