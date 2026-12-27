import 'dart:convert';

import 'package:chessever/desktop/news/news_links.dart';
import 'package:chessever/web/game_view_storage_stub.dart'
    if (dart.library.js_interop) 'package:chessever/web/game_view_storage_web.dart'
    as storage;
import 'package:chessever/web/web_mount.dart';
import 'package:flutter/foundation.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:http/http.dart' as http;

import 'federation_identities.dart';
import 'rankings_location.dart';

part 'ranking_previews.dart';

const rankingPreviewSize = 5;
typedef _Publication = ({String? players, String? federations});

String? _revision(Object? text) =>
    text is String && RegExp(r'^[a-f0-9]{64}$').hasMatch(text) ? text : null;

Uri rankingsApiBase({required bool inBrowser, Uri? page, String? mount}) {
  const api = '/api/chess-players';
  if (!inBrowser) return Uri.https('chessever.com', api);
  final origin = page ?? Uri.base;
  return origin.resolve(
    webBrowserPath('/_rankings$api', mount ?? webMountPath),
  );
}

typedef RankingPlayers =
    ({List<RankedPlayer> players, String? nextCursor, String? summary});
typedef RankingQuery =
    ({String? category, String? country, RankingList list, bool all});

String? _summaryText(Object? value) =>
    value is String && value.trim().isNotEmpty && value.length <= 400
        ? value
        : null;

typedef RankingPeak = ({int? rating, DateTime? period});

RankingPeak _readPeak(Map<String, dynamic> json, String prefix) => (
  rating: json['${prefix}peak_rating'] as int?,
  period: switch (json['${prefix}peak_rating_period']) {
    final String value when value.isNotEmpty => DateTime.tryParse(value),
    _ => null,
  },
);

class RankedPlayer {
  RankedPlayer.fromJson(Map<String, dynamic> json)
    : id = (json['fideid'] ?? json['fideId']) as int,
      listRank = json['rank'] as int?,
      name = json['name'] as String,
      title = json['title'] as String?,
      federation = json['country'] as String?,
      classical = json['rating'] as int?,
      rapid = json['rapid_rating'] as int?,
      blitz = json['blitz_rating'] as int?,
      profilePath = switch (json['profilePath']) {
        final String path => path,
        _ => null,
      },
      birthYear = json['birthday'] as int?,
      inactive =
          (json['flag'] as String?)?.toLowerCase().contains('i') ?? false,
      classicalPeak = _readPeak(json, ''),
      rapidPeak = _readPeak(json, 'rapid_'),
      blitzPeak = _readPeak(json, 'blitz_');

  final int id;

  /// The position in the complete list, supplied with filtered results.
  final int? listRank;
  final String name;
  final String? title;
  final String? federation;
  final int? classical;
  final int? rapid;
  final int? blitz;
  final String? profilePath;
  final int? birthYear;
  final bool inactive;
  final RankingPeak classicalPeak;
  final RankingPeak rapidPeak;
  final RankingPeak blitzPeak;

  // Only the server knows whether this profile is public. Keep its canonical
  // slug (including transliteration) and verify it belongs to this row.
  static final _countryPath = RegExp(
    r'^(/player/[a-z0-9][a-z0-9-]{0,119}/([1-9][0-9]{0,15}))(?:/overview)?$',
  );

  String? get countryProfilePath {
    final match = _countryPath.firstMatch(profilePath ?? '');
    return match != null && match[2] == '$id' && id <= 9007199254740991
        ? match[1]
        : null;
  }

  RankingPeak peak(RankingList list) => switch (list) {
    RankingList.classical => classicalPeak,
    RankingList.rapid => rapidPeak,
    RankingList.blitz => blitzPeak,
  };

  int? rating(RankingList list) => switch (list) {
    RankingList.classical => classical,
    RankingList.rapid => rapid,
    RankingList.blitz => blitz,
  };
}

class RankedFederation {
  RankedFederation._identity(this.slug, this.code, this.name)
    : rank = null,
      average = null;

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

typedef FederationEvent =
    ({String title, String path, String date, String? location});

typedef FederationOverview =
    ({
      int? ratedPlayers,
      int? grandmasters,
      int? women,
      int? juniors,
      String? topPlayerName,
      int? topRating,
      int? topTenAverage,
      String? dataMonth,
      int? newsCount,
      List<FederationEvent> events,
    });

typedef PlayerPeakRating = ({int rating, String? month});

typedef PlayerBiography =
    ({
      List<String> summary,

      /// A checked birth date, as precise as the source: a year, a month or a
      /// day.
      String? birthDate,
      String? birthPlace,

      /// When FIDE awarded the player's current title.
      String? titleYear,
      List<({String? year, String label})> achievements,
      List<({String label, Uri url})> sources,
    });

typedef PlayerNewsArticle =
    ({String title, String path, DateTime? publishedAt});

typedef PlayerNewsGroup =
    ({
      PlayerNewsArticle latest,
      String? imageUrl,
      String description,
      List<PlayerNewsArticle> articles,
    });

typedef PlayerPublicAccount = ({String provider, String label, Uri url});

typedef PlayerEditorial =
    ({
      PlayerBiography? about,
      List<PlayerNewsGroup>? news,
      int newsCount,
      int? birthYear,
      PlayerPeakRating? peakClassical,
    });

// These links come from the published profile. Never substitute accounts
// suggested for preparation or infer handles from a player's name.
List<PlayerPublicAccount> _publicAccounts(Object? rows, int fideId) {
  if (rows is! List) return const [];
  final seen = <Uri>{};
  final accounts = <PlayerPublicAccount>[];
  for (final row in rows) {
    if (row case {
      'provider': final String provider,
      'label': final String label,
      'url': final String url,
    }) {
      final uri = Uri.tryParse(url);
      if (uri == null ||
          uri.scheme != 'https' ||
          uri.userInfo.isNotEmpty ||
          uri.port != 443 ||
          label.trim().isEmpty) {
        continue;
      }
      final host = uri.host.replaceFirst(RegExp(r'^www\.'), '');
      final allowed = switch (provider) {
        'fide' =>
          uri.host == 'ratings.fide.com' && uri.path == '/profile/$fideId',
        'chesscom' => host == 'chess.com' && uri.path.startsWith('/member/'),
        'lichess' => host == 'lichess.org' && uri.path.startsWith('/@/'),
        'youtube' => host == 'youtube.com',
        'twitch' => host == 'twitch.tv',
        'x' => host == 'x.com' || host == 'twitter.com',
        'instagram' ||
        'kick' ||
        'facebook' ||
        'tiktok' => host == '$provider.com',
        _ => false,
      };
      if (allowed && seen.add(uri)) {
        accounts.add((provider: provider, label: label.trim(), url: uri));
      }
    }
  }
  return accounts;
}

PlayerNewsArticle? _playerArticle(Map<String, dynamic> data) {
  final path = data['path'];
  final title = data['title'];
  if (path is! String || title is! String || title.trim().isEmpty) return null;
  final uri = Uri.tryParse(path);
  if (uri == null || uri.hasAuthority || uri.hasScheme) return null;
  final link = NewsLink.parse(Uri.https('chessever.com').resolveUri(uri));
  if (link == null || link.id == null || link.publisher.isAuxiliary) {
    return null;
  }
  return (
    title: title,
    path: link.path,
    publishedAt: DateTime.tryParse(data['publishedAt']?.toString() ?? ''),
  );
}

typedef FederationStory =
    ({
      String title,
      String path,
      String? imageUrl,
      DateTime? publishedAt,
      List<String> roles,
    });

typedef FederationNews =
    ({List<FederationStory> items, int totalCount, int pageSize});

typedef MemorialEntry =
    ({
      int rank,
      String name,
      String title,
      String federation,
      String? federationName,
      String? born,
      String? died,
      int? peakRating,
      String? peakDate,
      String? profilePath,
      String? wikipediaUrl,
      String? ratingSourceUrl,
    });

typedef MemorialCatalog =
    ({List<MemorialEntry> players, int launchCount, String contributionUrl});

class RankingSearchLimit implements Exception {
  const RankingSearchLimit();
}

enum PlayerLinksError { unauthorized, limited, unavailable }

class RankingsReader {
  RankingsReader(
    this._client,
    this._base, {
    DateTime Function()? now,
    RankingPreviews? previews,
  }) : _now = now ?? DateTime.now,
       previews = previews ?? RankingPreviews(now: now);

  final RankingPreviews previews;

  final http.Client _client;
  final Uri _base;
  final DateTime Function() _now;
  static final _restricted = RegExp(
    r'\b(private|no-store|no-cache)\b',
    caseSensitive: false,
  );

  // A short return to a page should reuse the parsed first page, even after
  // its widget and auto-disposed providers have gone away. The result type
  // separates country statistics from rows with the same selection.
  final _recent =
      <(Type, Object), ({DateTime started, Future<Object> result})>{};

  Future<T> _firstPage<T extends Object>(
    Object selection,
    Future<T> Function() load, {
    required bool Function(T) complete,
  }) async {
    final key = (T, selection);
    final now = _now();
    final cached = _recent[key];
    if (cached != null) {
      final age = now.difference(cached.started);
      if (!age.isNegative &&
          age < const Duration(seconds: 30) &&
          cached.started.toUtc().year == now.toUtc().year) {
        return cached.result as Future<T>;
      }
      _recent.remove(key);
    }
    if (_recent.length >= 16) _recent.remove(_recent.keys.first);
    final result = load();
    _recent[key] = (started: now, result: result);
    var keep = false;
    try {
      final page = await result;
      keep = complete(page);
      return page;
    } finally {
      // A late failure must not evict a newer read of the same page.
      if (!keep && identical(_recent[key]?.result, result)) _recent.remove(key);
    }
  }

  Future<Map<String, dynamic>> _get(
    List<String> segments, [
    Map<String, String>? query,
  ]) async => (await _read(segments, query)).data;

  Future<({Map<String, dynamic> data, bool canSave, String? revision})> _read(
    List<String> segments, [
    Map<String, String>? query,
  ]) async {
    final started = _now().toUtc();
    final uri = _base.replace(
      pathSegments: ['', ..._base.pathSegments, ...segments],
      queryParameters: query == null || query.isEmpty ? null : query,
    );
    final response = await _client
        .get(uri, headers: {'Accept': 'application/json'})
        .timeout(const Duration(seconds: 12));
    if (response.statusCode == 429 && query?.containsKey('q') == true) {
      throw const RankingSearchLimit();
    }
    if (response.statusCode != 200) {
      throw http.ClientException('HTTP ${response.statusCode}', uri);
    }
    final now = _now().toUtc();
    return (
      data: jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>,
      canSave:
          started.year == now.year &&
          !response.headers.entries.any(
            (header) =>
                header.key.toLowerCase() == 'cache-control' &&
                _restricted.hasMatch(header.value),
          ),
      revision: _revision(
        response.headers.entries
            .where((e) => e.key.toLowerCase() == 'x-ranking-revision')
            .firstOrNull
            ?.value,
      ),
    );
  }

  // One tiny check is shared by all twelve groups, the directory and any
  // country views. A failed check cannot erase a previously verified list.
  Future<_Publication> _publication() => _firstPage('publication', () async {
    try {
      final json = await _get(['publication']);
      return (
        players: _revision(json['players']),
        federations: _revision(json['federations']),
      );
    } catch (_) {
      return (players: null, federations: null);
    }
  }, complete: (_) => true);

  Future<bool> _current(String key) async {
    final entry = previews._memory[key];
    if (entry == null) return false;
    if (entry.origin == _Origin.response &&
        _now().toUtc().difference(entry.saved) < const Duration(seconds: 30)) {
      return true;
    }
    final version = await _publication();
    final current =
        key == 'federations' ? version.federations : version.players;
    if (entry.origin == _Origin.release) {
      if (current == null || current != entry.revision) return false;
      if (identical(previews._memory[key]?.data, entry.data)) {
        previews._rememberPlayers(
          rankingCategories[key]!,
          entry.data as List<RankedPlayer>,
          current,
        );
      }
    }
    return current == null || current == entry.revision;
  }

  Future<List<RankedFederation>> federations() => _firstPage(
    'federations',
    _loadFederations,
    complete: (rows) => rows.isNotEmpty,
  );

  Future<List<RankedFederation>> _loadFederations() async {
    final saved = previews.federations();
    if (saved != null && await _current('federations')) return saved;
    final result = await _read(['federations']);
    final entries = List<RankedFederation>.unmodifiable(
      (result.data['federations'] as List).cast<Map<String, dynamic>>().map(
        RankedFederation.fromJson,
      ),
    );
    if (result.canSave) previews._rememberFederations(entries, result.revision);
    return previews.federations() ?? entries;
  }

  Future<List<RankedPlayer>> search(String query) async {
    final result = await _get(['search'], {'q': query});
    return _players(result['results']);
  }

  Future<FederationOverview> federationOverview(RankingQuery query) =>
      _firstPage(
        query,
        () => _loadFederationOverview(query),
        // The server returns null for individual count queries that failed.
        complete:
            (page) =>
                page.ratedPlayers != null &&
                page.grandmasters != null &&
                page.women != null &&
                page.juniors != null,
      );

  Future<FederationOverview> _loadFederationOverview(RankingQuery query) async {
    final data = await _get(
      ['country', query.country!, 'overview'],
      {
        if (query.list != RankingList.classical) 'list': query.list.name,
        if (query.all) 'scope': 'all',
      },
    );
    return (
      ratedPlayers: data['ratedPlayers'] as int?,
      grandmasters: data['grandmasters'] as int?,
      women: data['women'] as int?,
      juniors: data['juniors'] as int?,
      topPlayerName: data['topRatedPlayerName'] as String?,
      topRating: data['topRatedPlayerRating'] as int?,
      topTenAverage: data['topTenAverage'] as int?,
      dataMonth: data['dataMonth'] as String?,
      newsCount: data['newsCount'] as int?,
      events: List<FederationEvent>.unmodifiable(
        (data['events'] as List).cast<Map<String, dynamic>>().map(
          (event) => (
            title: event['title'] as String,
            path: event['href'] as String,
            date: event['dateStart'] as String,
            location: event['location'] as String?,
          ),
        ),
      ),
    );
  }

  // Never prefetch, store in ranking previews or attach auth to public reads.
  Future<List<PlayerPublicAccount>> playerLinks(
    int fideId,
    String token,
  ) async {
    if (token.isEmpty) throw PlayerLinksError.unauthorized;
    final uri = _base.replace(
      pathSegments: ['', ..._base.pathSegments, 'player', '$fideId', 'links'],
    );
    final request =
        http.Request('GET', uri)
          ..followRedirects = false
          ..headers.addAll({
            'Accept': 'application/json',
            'Authorization': 'Bearer $token',
          });
    final response = await _client
        .send(request)
        .then(http.Response.fromStream)
        .timeout(const Duration(seconds: 12));
    if (response.statusCode == 401) throw PlayerLinksError.unauthorized;
    if (response.statusCode == 429) throw PlayerLinksError.limited;
    if (response.statusCode != 200) throw PlayerLinksError.unavailable;
    final data =
        jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
    final accounts = _publicAccounts(data['accounts'], fideId);
    if (accounts.isEmpty) throw PlayerLinksError.unavailable;
    return accounts;
  }

  Future<PlayerEditorial> playerEditorial(int fideId) async {
    final data = await _get(['player', '$fideId', 'editorial']);
    final about = data['about'] as Map<String, dynamic>?;
    final news = data['news'] as Map<String, dynamic>?;
    final year = data['birthYear'];
    final items = news?['items'] as List?;
    // This endpoint returns the complete group list. Count only stories that
    // can actually be opened in the app.
    final groups =
        items == null
            ? null
            : <PlayerNewsGroup>[
              for (final row in items.whereType<Map<String, dynamic>>())
                if (_playerArticle(row) case final latest?)
                  (
                    latest: latest,
                    imageUrl: row['imageUrl'] as String?,
                    description: row['description'] as String? ?? '',
                    articles: (row['articles'] as List? ?? const [])
                        .whereType<Map<String, dynamic>>()
                        .map(_playerArticle)
                        .nonNulls
                        .toList(growable: false),
                  ),
            ];
    return (
      birthYear:
          year is int && year >= 1000 && year <= DateTime.now().year
              ? year
              : null,
      peakClassical: switch (data['peakClassical']) {
        {'rating': final int rating, 'month': final month} when rating > 0 => (
          rating: rating,
          month: month is String ? month : null,
        ),
        _ => null,
      },
      about:
          about == null
              ? null
              : (
                summary: (about['summary'] as List).cast<String>(),
                birthDate: about['birthDate'] as String?,
                birthPlace: about['birthPlace'] as String?,
                titleYear: about['titleYear'] as String?,
                achievements: (about['achievements'] as List)
                    .cast<Map<String, dynamic>>()
                    .map(
                      (row) => (
                        year: row['year'] as String?,
                        label: row['label'] as String,
                      ),
                    )
                    .toList(growable: false),
                sources: [
                  for (final row
                      in (about['sources'] as List)
                          .cast<Map<String, dynamic>>())
                    if (Uri.tryParse(row['url'] as String) case final uri?
                        when uri.scheme == 'https' &&
                            uri.host.isNotEmpty &&
                            uri.userInfo.isEmpty)
                      (label: row['label'] as String, url: uri),
                ],
              ),
      news: groups,
      newsCount: groups?.length ?? 0,
    );
  }

  Future<FederationNews> federationNews(String code, int page) async {
    final data = await _get(
      ['country', code, 'news'],
      {if (page > 1) 'page': '$page'},
    );
    return (
      items: (data['items'] as List)
          .cast<Map<String, dynamic>>()
          .map<FederationStory>(
            (item) => (
              title: item['title'] as String,
              path: item['path'] as String,
              imageUrl: item['imageUrl'] as String?,
              publishedAt: DateTime.tryParse(
                item['publishedAt'] as String? ?? '',
              ),
              roles: (item['roles'] as List).cast<String>(),
            ),
          )
          .toList(growable: false),
      totalCount: data['totalCount'] as int,
      pageSize: data['pageSize'] as int,
    );
  }

  Future<MemorialCatalog> memorial() async {
    final data = await _get(['memorial']);
    return (
      launchCount: data['launchCount'] as int,
      contributionUrl: data['contributionUrl'] as String,
      players: (data['players'] as List)
          .cast<Map<String, dynamic>>()
          .map(
            (player) => (
              rank: player['rank'] as int,
              name: player['name'] as String,
              title: player['title'] as String,
              federation: player['lastFederationCode'] as String,
              federationName: player['federationName'] as String?,
              born: player['born'] as String?,
              died: player['died'] as String?,
              peakRating: player['peakRating'] as int?,
              peakDate: player['peakDate'] as String?,
              profilePath: player['profilePath'] as String?,
              wikipediaUrl: player['wikipediaUrl'] as String?,
              ratingSourceUrl: player['ratingSourceUrl'] as String?,
            ),
          )
          .toList(growable: false),
    );
  }

  Future<RankingPlayers> players(
    RankingQuery query, {
    String? cursor,
    int? limit,
    String search = '',
  }) {
    if (cursor != null || search.isNotEmpty) {
      return _loadPlayers(query, cursor: cursor, limit: limit, search: search);
    }
    return _firstPage(
      (query, limit),
      () => _loadPlayers(query, limit: limit),
      complete: (page) => page.players.isNotEmpty,
    );
  }

  Future<List<RankedPlayer>> preview(RankingCategory category) async {
    final saved = previews.players(category);
    if (saved != null && await _current(category.slug)) return saved;
    final page = await players((
      category: category.slug,
      country: null,
      list: category.list,
      all: false,
    ), limit: rankingPreviewSize);
    return previews.players(category) ?? page.players;
  }

  Future<RankingPlayers> _loadPlayers(
    RankingQuery query, {
    String? cursor,
    int? limit,
    String search = '',
  }) async {
    final firstPage = cursor == null && search.isEmpty && limit == null;
    if (firstPage) {
      final saved = previews.page(query);
      if (saved != null && await _current(RankingPreviews.pageKey(query))) {
        return saved;
      }
    }
    final result = await _read(
      query.country == null
          ? ['category', query.category!]
          : ['country', query.country!],
      {
        if (query.country != null && query.list != RankingList.classical)
          'list': query.list.name,
        if (query.all) 'scope': 'all',
        if (cursor != null) 'cursor': cursor,
        if (limit != null) 'limit': '$limit',
        if (search.isNotEmpty) 'q': search,
      },
    );
    final rows = result.data['players'];
    final players = _players(rows);
    final nextCursor = result.data['nextCursor'] as String?;
    final title =
        firstPage
            ? countryRankingTitle(query.country, query.list, query.all)
            : null;
    final summary = result.data['rankingSummary'];
    final page = (
      players: players,
      nextCursor: nextCursor,
      summary:
          title != null && summary is Map && summary['title'] == title
              ? _summaryText(summary['description'])
              : null,
    );
    // A response from an older server can carry the same rating revision.
    // Persist only rows with profile decisions and, where expected, a summary.
    // Unversioned country pages stay in memory only for quick switches.
    if (firstPage &&
        result.canSave &&
        (result.revision != null || query.country != null) &&
        (title == null || page.summary != null) &&
        (query.country == null ||
            (rows as List).every(
              (row) => row is Map && row.containsKey('profilePath'),
            ))) {
      previews._rememberPage(query, page, result.revision);
    }
    if (result.canSave &&
        limit == rankingPreviewSize &&
        cursor == null &&
        search.isEmpty &&
        !query.all &&
        query.country == null) {
      final category = rankingCategories[query.category];
      if (category != null && category.group != null) {
        previews._rememberPlayers(category, players, result.revision);
      }
    }
    // Older relays drop q and return an ordinary page. Never present that as
    // matches, or renumber a filtered list from one.
    if (search.isNotEmpty && players.any((p) => (p.listRank ?? 0) < 1)) {
      throw const FormatException('Missing ranking search positions');
    }
    return page;
  }

  List<RankedPlayer> _players(Object? value) => List<RankedPlayer>.unmodifiable(
    (value as List).cast<Map<String, dynamic>>().map(RankedPlayer.fromJson),
  );
}

final rankingsReaderProvider = Provider<RankingsReader>((ref) {
  final client = http.Client();
  ref.onDispose(client.close);
  return RankingsReader(client, rankingsApiBase(inBrowser: kIsWeb));
});

final rankedFederationsProvider = FutureProvider.autoDispose(
  (ref) => ref.watch(rankingsReaderProvider).federations(),
);

final federationPreviewProvider = Provider.autoDispose((ref) {
  final previews = ref.watch(rankingsReaderProvider).previews;
  final live = ref.watch(rankedFederationsProvider);
  final saved = live.hasValue ? null : previews.federations();
  return saved == null ? live : AsyncData(saved);
});

// Start the table and the overview without waiting for the entire directory.
// Only the live response can supply a rank, an average or a definitive miss.
final rankedCountryProvider = Provider.autoDispose.family((ref, String slug) {
  final directory = ref.watch(rankedFederationsProvider);
  final identity = federationIdentities[slug];
  if (!directory.hasValue && identity != null) {
    return AsyncData<RankedFederation?>(
      RankedFederation._identity(slug, identity.$1, identity.$2),
    );
  }
  return directory.whenData(
    (entries) => entries.where((entry) => entry.slug == slug).firstOrNull,
  );
});

final playerEditorialProvider = FutureProvider.autoDispose.family(
  (ref, int fideId) =>
      ref.watch(rankingsReaderProvider).playerEditorial(fideId),
);

final federationNewsProvider = FutureProvider.autoDispose.family(
  (ref, ({String country, int page}) query) => ref
      .watch(rankingsReaderProvider)
      .federationNews(query.country, query.page),
);

final federationOverviewProvider = FutureProvider.autoDispose.family(
  (ref, RankingQuery query) =>
      ref.watch(rankingsReaderProvider).federationOverview(query),
);

final memorialCatalogProvider = FutureProvider.autoDispose(
  (ref) => ref.watch(rankingsReaderProvider).memorial(),
);

final rankingSearchProvider = FutureProvider.autoDispose.family(
  (ref, String query) => ref.watch(rankingsReaderProvider).search(query),
);

final rankingPreviewProvider = FutureProvider.autoDispose.family(
  (ref, RankingCategory category) =>
      ref.watch(rankingsReaderProvider).preview(category),
);
