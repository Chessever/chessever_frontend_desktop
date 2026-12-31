import 'dart:math' as math;

import 'package:collection/collection.dart' show mergeSort;
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:chessever/repository/gamebase/memorial_player_local_search.dart'
    show foldNameAccents;
import 'package:chessever/repository/supabase/base_repository.dart';
import 'package:chessever/repository/supabase/postgrest_filter_value.dart';

// --- Model ---

class ChessPlayer {
  final int fideid;
  final String name;
  final String? title;
  final int? rating;
  final String? country;

  const ChessPlayer({
    required this.fideid,
    required this.name,
    this.title,
    this.rating,
    this.country,
  });

  factory ChessPlayer.fromMap(Map<String, dynamic> map) {
    return ChessPlayer(
      fideid: map['fideid'] as int,
      name: map['name'] as String? ?? '',
      title: map['title'] as String?,
      rating: map['rating'] as int?,
      country: map['country'] as String?,
    );
  }
}

/// What a name search found. When [complete] is false part of the search
/// failed, so players may be missing.
class PlayerNameSearchResult {
  const PlayerNameSearchResult(this.players, {this.complete = true});

  final List<ChessPlayer> players;
  final bool complete;
}

/// The words of [query] a name search looks for: lower case, without accents,
/// and at least two letters long. `%`, `_`, `*` and `\` are pattern signs to
/// the database and appear in no name, so they only separate words.
List<String> playerNameSearchWords(String query) => foldNameAccents(query)
    .split(RegExp(r'[\s,.%_*\\]+'))
    .where((word) => word.length >= 2)
    .toList(growable: false);

// --- Provider ---

final chessPlayerRepositoryProvider = Provider<ChessPlayerRepository>((ref) {
  return ChessPlayerRepository();
});

// --- Repository ---

class ChessPlayerRepository extends BaseRepository {
  static const int _inFilterChunkSize = 150;
  static final Map<int, ChessPlayer?> _playerByFideIdCache = {};

  /// Get top players (by rating)
  ///
  /// [titles] narrows to those FIDE titles (the Miniatures Players chips).
  Future<List<ChessPlayer>> getTopPlayers({
    int limit = 30,
    int offset = 0,
    Iterable<String>? titles,
  }) async {
    var query = supabase
        .from('chess_players')
        .select('fideid, name, title, rating, country')
        .gt('rating', 0)
        .lt('rating', 3300);
    if (titles != null && titles.isNotEmpty) {
      query = query.inFilter('title', titles.toList(growable: false));
    }
    final data = await query
        .order('rating', ascending: false)
        .range(offset, offset + limit - 1);

    return (data as List).map((row) => ChessPlayer.fromMap(row)).toList();
  }

  /// Search all players by name
  Future<List<ChessPlayer>> searchAllPlayers({
    required String query,
    int limit = 30,
    int offset = 0,
    Iterable<String>? titles,
  }) async {
    if (query.trim().isEmpty) {
      return getTopPlayers(limit: limit, offset: offset, titles: titles);
    }

    final term = postgrestIlikeContains(query);
    var filtered = supabase
        .from('chess_players')
        .select('fideid, name, title, rating, country')
        .or('name.ilike.$term,title.ilike.$term')
        .gt('rating', 0)
        .lt('rating', 3300);
    if (titles != null && titles.isNotEmpty) {
      filtered = filtered.inFilter('title', titles.toList(growable: false));
    }
    final data = await filtered
        .order('rating', ascending: false)
        .range(offset, offset + limit - 1);

    return (data as List).map((row) => ChessPlayer.fromMap(row)).toList();
  }

  /// The highest rated players whose name holds every word of [query] in any
  /// order, so "Magnus Carlsen" finds "Carlsen, Magnus".
  ///
  /// Runs in the database's `search_chess_players`, which finds names by index.
  /// Filtering `chess_players` by name from here walks all 1.97M rows for short
  /// words, past the 3 seconds a signed-out visitor gets. Throws when nothing
  /// could be searched.
  Future<PlayerNameSearchResult> searchPlayersByNameWords({
    required String query,
    int limit = 30,
  }) async {
    final words = playerNameSearchWords(query);
    if (words.isEmpty) return const PlayerNameSearchResult([]);

    var failed = false;
    Object? error;
    Future<List<ChessPlayer>> attempt(Future<List<ChessPlayer>> search) =>
        search.catchError((Object e) {
          failed = true;
          error = e;
          return const <ChessPlayer>[];
        });

    // With only two-letter words the function finds names that start with one of
    // them, so strong players with a word anywhere are looked up too. For one
    // word they often fill the list and are the whole answer, so they go first;
    // several words rarely do, so both run at once.
    final startsOnly = words.every((word) => word.length < 3);
    var strong = const <ChessPlayer>[];
    final strongSearch =
        startsOnly ? attempt(_strongPlayersByNameWords(words, limit)) : null;
    if (strongSearch != null && words.length == 1) {
      strong = await strongSearch;
      if (strong.length >= limit) return PlayerNameSearchResult(strong);
    }

    final found = await Future.wait([
      for (final query in _searchFunctionQueries(words))
        attempt(_playersFromSearchFunction(query, words, limit)),
    ]);
    if (strongSearch != null) strong = await strongSearch;
    // One cheap second try, never the full table again.
    if (failed && !startsOnly) {
      strong = await attempt(_strongPlayersByNameWords(words, limit));
    }

    final byId = <int, ChessPlayer>{
      for (final player in [...strong, ...found.expand((list) => list)])
        player.fideid: player,
    };
    if (failed && byId.isEmpty) throw error!;
    final players = byId.values.toList();
    mergeSort(
      players,
      compare: (a, b) => (b.rating ?? -1).compareTo(a.rating ?? -1),
    );
    return PlayerNameSearchResult(
      players.take(limit).toList(growable: false),
      complete: !failed,
    );
  }

  static const _fideTitles = {
    'GM',
    'WGM',
    'IM',
    'WIM',
    'FM',
    'WFM',
    'CM',
    'WCM',
  };

  /// [searchPlayersByNameWords] for a field that also takes a FIDE title
  /// ("WGM", "GM Carlsen") or a single letter, which match no name word.
  Future<PlayerNameSearchResult> searchPlayersByNameOrTitle({
    required String query,
    int limit = 30,
  }) async {
    final typed = query.trim();
    if (RegExp(r'^[a-zA-Z]$').hasMatch(typed)) {
      return PlayerNameSearchResult(
        await searchAllPlayers(query: typed, limit: limit),
      );
    }
    final words = typed.split(RegExp(r'[\s,]+'));
    final titles = {
      for (final word in words)
        if (_fideTitles.contains(word.toUpperCase())) word.toUpperCase(),
    };
    final byName = await searchPlayersByNameWords(query: typed, limit: limit);
    if (titles.isEmpty) return byName;

    // "Im" is a surname too, so what the names gave stays in the list.
    final name = words
        .where((word) => !titles.contains(word.toUpperCase()))
        .join(' ');
    final titled =
        playerNameSearchWords(name).isEmpty
            ? PlayerNameSearchResult(
              await getTopPlayers(limit: limit, titles: titles),
            )
            : await searchPlayersByNameWords(query: name, limit: 100);
    final byId = <int, ChessPlayer>{
      for (final player in [
        ...byName.players,
        ...titled.players.where((player) => titles.contains(player.title)),
      ])
        player.fideid: player,
    };
    final players = byId.values.toList();
    mergeSort(
      players,
      compare: (a, b) => (b.rating ?? -1).compareTo(a.rating ?? -1),
    );
    return PlayerNameSearchResult(
      players.take(limit).toList(growable: false),
      complete: byName.complete && titled.complete,
    );
  }

  /// What to ask `search_chess_players` so that it finds every name holding
  /// [words], highest rated first.
  ///
  /// With a longest word of four letters or more it looks for that word
  /// anywhere in the name, by index. Shorter, it only finds names that START
  /// with it: "li wei" would find "Wei, Li" and not "Li, Wei". `%` matches
  /// anything, so it lengthens a word without changing what it finds.
  ///
  /// The function lists names that start with the query first and cuts the list
  /// there, which can drop stronger players. It ignores single characters as
  /// words and no name holds a "=", so ending with one leaves rating order.
  List<String> _searchFunctionQueries(List<String> words) {
    final unique = words.toSet().toList();
    if (unique.every((word) => word.length < 3)) {
      // Two letters are too few for the index, so names that start with either
      // word have to do.
      return [
        for (final word in unique.take(3))
          ['$word%', ...unique.where((other) => other != word), '='].join(' '),
      ];
    }
    if (unique.every((word) => word.length < 4)) {
      final longest = unique.indexWhere((word) => word.length == 3);
      unique[longest] = '${unique[longest]}%';
    }
    return [
      [...unique, '='].join(' '),
    ];
  }

  static const _nameSearchTimeout = Duration(seconds: 9);

  Future<List<ChessPlayer>> _playersFromSearchFunction(
    String query,
    List<String> words,
    int limit,
  ) async {
    final data = await supabase
        .rpc(
          'search_chess_players',
          params: {'search_query': query, 'max_results': limit},
        )
        .timeout(_nameSearchTimeout);
    return [
      for (final row in data as List)
        if (ChessPlayer.fromMap(Map<String, dynamic>.from(row as Map))
            case final player
            // Without an exact match the function answers with lookalikes:
            // "Tatar, Stefan" for "tata steel".
            when words.every(player.name.toLowerCase().contains))
          player,
    ];
  }

  /// The same search among the few thousand players rated 2300 or more. The
  /// rating bound keeps it small whatever the words are, as long as it reads by
  /// rating. After a few calls on a connection PostgreSQL plans without knowing
  /// the words and picks the name index, which it reads whole for two letters:
  /// visitors hit their 3 second limit at random. No player has fewer than 0
  /// games, and no index covers `games`, so asking for that too rules it out.
  Future<List<ChessPlayer>> _strongPlayersByNameWords(
    List<String> words,
    int limit,
  ) async {
    var builder = supabase
        .from('chess_players')
        .select('fideid, name, title, rating, country')
        .gte('rating', 2300)
        .lt('rating', 3300);
    for (final word in words) {
      builder = builder.or(
        'name.ilike.${postgrestIlikeContains(word)},games.lt.0',
      );
    }
    final data = await builder
        .order('rating', ascending: false, nullsFirst: false)
        .limit(limit)
        .retry(enabled: false)
        .timeout(_nameSearchTimeout);
    return [for (final row in data) ChessPlayer.fromMap(row)];
  }

  /// Get players by country (FIDE federation code)
  Future<List<ChessPlayer>> getPlayersByCountry({
    required String countryCode,
    String? searchQuery,
    int limit = 30,
    int offset = 0,
  }) async {
    var builder = supabase
        .from('chess_players')
        .select('fideid, name, title, rating, country')
        .eq('country', countryCode)
        .gt('rating', 0)
        .lt('rating', 3300);

    if (searchQuery != null && searchQuery.trim().isNotEmpty) {
      final term = postgrestIlikeContains(searchQuery);
      builder = builder.or('name.ilike.$term,title.ilike.$term');
    }

    final data = await builder
        .order('rating', ascending: false)
        .range(offset, offset + limit - 1);

    return (data as List).map((row) => ChessPlayer.fromMap(row)).toList();
  }

  /// Get a single player by FIDE ID
  Future<ChessPlayer?> getPlayerByFideId(int fideId) async {
    if (fideId <= 0) return null;
    final cached = _playerByFideIdCache[fideId];
    if (cached != null || _playerByFideIdCache.containsKey(fideId)) {
      return cached;
    }

    final data =
        await supabase
            .from('chess_players')
            .select('fideid, name, title, rating, country')
            .eq('fideid', fideId)
            .maybeSingle();

    if (data == null) {
      _playerByFideIdCache[fideId] = null;
      return null;
    }

    final player = ChessPlayer.fromMap(data);
    _playerByFideIdCache[fideId] = player;
    return player;
  }

  /// Each player's highest classical rating, only where the record is known
  /// to be complete.
  Future<Map<int, int>> getPeakRatings(Iterable<int> fideIds) async {
    final ids = fideIds.where((id) => id > 0).toSet().toList();
    final peaks = <int, int>{};
    for (var i = 0; i < ids.length; i += _inFilterChunkSize) {
      final rows = await supabase
          .from('chess_players')
          .select('fideid, peak_rating')
          .eq('peak_rating_complete', true)
          .inFilter(
            'fideid',
            ids.sublist(i, math.min(i + _inFilterChunkSize, ids.length)),
          );
      for (final row in (rows as List).cast<Map<String, dynamic>>()) {
        if (row['peak_rating'] case final num peak) {
          peaks[(row['fideid'] as num).toInt()] = peak.toInt();
        }
      }
    }
    return peaks;
  }

  /// Batch load players by FIDE IDs with in-memory caching.
  Future<Map<int, ChessPlayer>> getPlayersByFideIds(
    Iterable<int> fideIds,
  ) async {
    final ids = fideIds.where((id) => id > 0).toSet();
    if (ids.isEmpty) return const <int, ChessPlayer>{};

    final result = <int, ChessPlayer>{};
    final missing = <int>[];

    for (final id in ids) {
      final cached = _playerByFideIdCache[id];
      if (cached != null) {
        result[id] = cached;
      } else if (!_playerByFideIdCache.containsKey(id)) {
        missing.add(id);
      }
    }

    if (missing.isNotEmpty) {
      for (int i = 0; i < missing.length; i += _inFilterChunkSize) {
        final end =
            (i + _inFilterChunkSize < missing.length)
                ? i + _inFilterChunkSize
                : missing.length;
        final chunk = missing.sublist(i, end);
        final rows = await supabase
            .from('chess_players')
            .select('fideid, name, title, rating, country')
            .inFilter('fideid', chunk);

        final fetchedIds = <int>{};
        for (final row in (rows as List)) {
          final player = ChessPlayer.fromMap(Map<String, dynamic>.from(row));
          fetchedIds.add(player.fideid);
          _playerByFideIdCache[player.fideid] = player;
          result[player.fideid] = player;
        }

        for (final requestedId in chunk) {
          if (!fetchedIds.contains(requestedId)) {
            _playerByFideIdCache[requestedId] = null;
          }
        }
      }
    }

    return result;
  }
}
