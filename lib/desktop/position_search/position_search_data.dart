import 'dart:async';
import 'dart:convert';

import 'package:chessever/desktop/services/public_website_api.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:http/http.dart' as http;

import 'position_search_location.dart';

final positionSearchClientProvider = Provider<http.Client>((ref) {
  final client = http.Client();
  ref.onDispose(client.close);
  return client;
});

typedef PositionPlayer = ({String name, String detail});
typedef PositionMatch =
    ({
      String id,
      PositionPlayer white,
      PositionPlayer black,
      String result,
      String event,
      String date,
    });

typedef PositionResults = ({List<PositionMatch> games, bool hasMore});

PositionMatch? _parseGame(Object? data) {
  if (data is! Map<String, dynamic>) return null;
  String text(String field) => switch (data[field]) {
    final String s => s.trim(),
    _ => '',
  };
  final id = text('id');
  if (!isPositionSearchGameId(id)) return null;
  PositionPlayer player(String side) {
    final elo = data['${side}Elo'];
    final title = text('${side}Title');
    return (
      name: text(side).isEmpty ? 'Unknown' : text(side),
      detail: [
        if (title.isNotEmpty) title,
        if (elo is int && elo > 0) elo.toString(),
      ].join(' '),
    );
  }

  return (
    id: id,
    white: player('white'),
    black: player('black'),
    result: switch (text('result')) {
      'W' || '1-0' => '1–0',
      'B' || '0-1' => '0–1',
      'D' || '1/2-1/2' || '½-½' => '½–½',
      '' || '*' => '–',
      final other => other,
    },
    date: text('date').split('T').first,
    event: text('event'),
  );
}

/// Only the public game headers are searchable here. A separate game link
/// checks access to the moves when the visitor selects a match.
Future<PositionResults> fetchPositionMatches(
  http.Client client,
  String fen,
  int page, {
  Uri? document,
}) async {
  // Like Events, the public search endpoint allows the production app
  // origin. Go straight there so a slow service binding cannot hold up
  // the first lookup. Other browser origins keep their same-origin route.
  const path = '/api/games/search';
  final query = {'fen': fen, 'page': page.toString()};
  final relay = publicWebsiteApi(
    path,
    document: document,
  ).replace(queryParameters: query);
  final direct = Uri.https('chessever.com', path, query);
  final address =
      const {
            'https://app.chessever.com',
            'https://chessever.com',
          }.contains(relay.origin)
          ? direct
          : relay;
  // A cold website lookup can outlast the first render by several seconds.
  // Keep one deadline across both attempts. Don't retry validation failures,
  // rate limits or an outstanding request that hit the deadline.
  var expired = false;
  Future<http.Response> request() async {
    final http.Response response;
    try {
      response = await client.get(address);
    } on http.ClientException {
      // Browser cross-origin failures arrive without a status code.
      if (expired || address == relay) rethrow;
      return client.get(relay);
    }
    if (!const {502, 503, 504}.contains(response.statusCode)) return response;
    await Future<void>.delayed(const Duration(milliseconds: 350));
    if (expired) return response;
    return client.get(relay);
  }

  final response = await request().timeout(
    const Duration(seconds: 20),
    onTimeout: () {
      expired = true;
      throw TimeoutException('Position search timed out');
    },
  );
  if (response.statusCode != 200) {
    throw http.ClientException('Position lookup failed');
  }
  final body = jsonDecode(utf8.decode(response.bodyBytes));
  if (body case {'games': final List rows, 'hasMore': final bool more}) {
    final games = rows.map(_parseGame).nonNulls.toList(growable: false);
    if (rows.isEmpty || games.isNotEmpty) {
      return (games: games, hasMore: more && page < 200);
    }
  }
  throw const FormatException('Invalid position results');
}
