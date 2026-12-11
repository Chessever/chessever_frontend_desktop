import 'dart:convert';

import 'package:chessever/web/web_mount.dart';
import 'package:flutter/foundation.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:http/http.dart' as http;

import 'rankings_location.dart';

Uri rankingsApiBase({required bool inBrowser, Uri? page, String? mount}) {
  const api = '/api/chess-players';
  if (!inBrowser) return Uri.https('chessever.com', api);
  final origin = page ?? Uri.base;
  return origin.resolve(
    webBrowserPath('/_rankings$api', mount ?? webMountPath),
  );
}

typedef RankingPlayers = ({List<RankedPlayer> players, String? nextCursor});
typedef RankingQuery =
    ({String? category, String? country, RankingList list, bool all});

class RankedPlayer {
  RankedPlayer.fromJson(Map<String, dynamic> json)
    : id = (json['fideid'] ?? json['fideId']) as int,
      name = json['name'] as String,
      title = json['title'] as String?,
      federation = json['country'] as String?,
      classical = json['rating'] as int?,
      rapid = json['rapid_rating'] as int?,
      blitz = json['blitz_rating'] as int?,
      profilePath = json['profilePath'] as String?;

  final int id;
  final String name;
  final String? title;
  final String? federation;
  final int? classical;
  final int? rapid;
  final int? blitz;
  final String? profilePath;

  int? rating(RankingList list) => switch (list) {
    RankingList.classical => classical,
    RankingList.rapid => rapid,
    RankingList.blitz => blitz,
  };
}

class RankedFederation {
  RankedFederation.fromJson(Map<String, dynamic> json)
    : code = json['code'] as String,
      name = json['name'] as String,
      slug = json['slug'] as String,
      rank = json['rank'] as int?,
      average = json['topTenAverage'] as int?;

  final String code;
  final String name;
  final String slug;
  final int? rank;
  final int? average;
}

class RankingsReader {
  RankingsReader(this._client, this._base);

  final http.Client _client;
  final Uri _base;

  Future<Map<String, dynamic>> _get(
    List<String> segments, [
    Map<String, String>? query,
  ]) async {
    final uri = _base.replace(
      pathSegments: ['', ..._base.pathSegments, ...segments],
      queryParameters: query == null || query.isEmpty ? null : query,
    );
    final response = await _client
        .get(uri, headers: {'Accept': 'application/json'})
        .timeout(const Duration(seconds: 12));
    if (response.statusCode != 200) {
      throw http.ClientException('HTTP ${response.statusCode}', uri);
    }
    return jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
  }

  Future<List<RankedFederation>> federations() async {
    final result = await _get(['federations']);
    return (result['federations'] as List)
        .cast<Map<String, dynamic>>()
        .map(RankedFederation.fromJson)
        .toList(growable: false);
  }

  Future<List<RankedPlayer>> search(String query) async {
    final result = await _get(['search'], {'q': query});
    return _players(result['results']);
  }

  Future<RankingPlayers> players(
    RankingQuery query, {
    String? cursor,
    int? limit,
  }) async {
    final result = await _get(
      query.country == null
          ? ['category', query.category!]
          : ['country', query.country!],
      {
        if (query.country != null && query.list != RankingList.classical)
          'list': query.list.name,
        if (query.all) 'scope': 'all',
        if (cursor != null) 'cursor': cursor,
        if (limit != null) 'limit': '$limit',
      },
    );
    return (
      players: _players(result['players']),
      nextCursor: result['nextCursor'] as String?,
    );
  }

  List<RankedPlayer> _players(Object? value) => (value as List)
      .cast<Map<String, dynamic>>()
      .map(RankedPlayer.fromJson)
      .toList(growable: false);
}

final rankingsReaderProvider = Provider<RankingsReader>((ref) {
  final client = http.Client();
  ref.onDispose(client.close);
  return RankingsReader(client, rankingsApiBase(inBrowser: kIsWeb));
});

final rankedFederationsProvider = FutureProvider.autoDispose(
  (ref) => ref.watch(rankingsReaderProvider).federations(),
);

final rankingSearchProvider = FutureProvider.autoDispose.family(
  (ref, String query) => ref.watch(rankingsReaderProvider).search(query),
);

final rankingPreviewProvider = FutureProvider.autoDispose.family(
  (ref, RankingCategory category) => ref.watch(rankingsReaderProvider).players((
    category: category.slug,
    country: null,
    list: category.list,
    all: false,
  ), limit: 3),
);
