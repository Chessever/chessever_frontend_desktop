import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart' show GZipDecoder;
import 'package:chessever/repository/sqlite/app_database.dart';
import 'package:chessever/repository/supabase/game/game_repository.dart';
import 'package:chessever/repository/supabase/game/games.dart';
import 'package:chessever/utils/logger/logger.dart';
import 'package:flutter/foundation.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

final gamesLocalStorage = AutoDisposeProvider<GamesLocalStorage>((ref) {
  return GamesLocalStorage(ref);
});

// ============================================================================
// ISOLATE WORKERS — all heavy JSON/gzip work runs off the main thread
// ============================================================================

/// Marker prefix for gzip-compressed cache entries.
const _gzipPrefix = 'gz:';

/// Isolate worker: `List<Games>` -> string ready for SQLite storage.
///
/// Native builds gzip + base64 the entry, which keeps the row well under
/// Android's 2 MB CursorWindow limit. The browser build stores the plain
/// (legacy) entry that [_decompressAndDecode] already reads, written by
/// [encodeGamesInSlices]: `compute()` runs inline on the page thread there,
/// and IndexedDB has no cursor window to fit. Entries the browser wrote
/// compressed before stay readable.
String _encodeAndCompress(List<Games> games) {
  final jsonStrings = games.map((g) => json.encode(g.toJson())).toList();
  final fullJson = json.encode(jsonStrings);
  final compressed = gzip.encode(utf8.encode(fullJson));
  return '$_gzipPrefix${base64.encode(compressed)}';
}

/// [_encodeAndCompress]'s browser entry, byte for byte, written a few
/// milliseconds at a time.
///
/// A 550-game event took about 20 ms in one go on every live refresh, two
/// missed frames at 120 Hz. Between slices the page draws and takes input.
/// Returns null once [cancelled] says a newer list is being written.
@visibleForTesting
Future<String?> encodeGamesInSlices(
  List<Games> games, {
  required bool Function() cancelled,
  Duration slice = const Duration(milliseconds: 2),
}) async {
  final entry = StringBuffer('[');
  final spent = Stopwatch()..start();
  for (var i = 0; i < games.length; i++) {
    if (spent.elapsed >= slice) {
      await Future<void>.delayed(Duration.zero);
      if (cancelled()) return null;
      spent.reset();
    }
    if (i > 0) entry.write(',');
    entry.write(json.encode(json.encode(games[i].toJson())));
  }
  entry.write(']');
  return entry.toString();
}

/// Whether caching [next] would store exactly what caching [previous] did.
///
/// Compares, in order, every field [Games.toJson] writes, without encoding
/// anything. The Games tab's safety-net poll refetches the whole tournament,
/// and most of those fetches return what is already cached.
@visibleForTesting
bool sameGamesCacheSnapshot(List<Games> previous, List<Games> next) {
  if (identical(previous, next)) return true;
  if (previous.length != next.length) return false;
  for (var i = 0; i < previous.length; i++) {
    if (!_sameCachedGame(previous[i], next[i])) return false;
  }
  return true;
}

bool _sameCachedGame(Games a, Games b) {
  if (identical(a, b)) return true;
  return a.id == b.id &&
      a.roundId == b.roundId &&
      a.roundSlug == b.roundSlug &&
      a.tourId == b.tourId &&
      a.tourSlug == b.tourSlug &&
      a.tourName == b.tourName &&
      a.eventName == b.eventName &&
      a.name == b.name &&
      a.fen == b.fen &&
      a.lastMove == b.lastMove &&
      a.thinkTime == b.thinkTime &&
      a.status == b.status &&
      a.boardNr == b.boardNr &&
      a.lastMoveTime == b.lastMoveTime &&
      a.gameDay == b.gameDay &&
      a.lastClockWhite == b.lastClockWhite &&
      a.lastClockBlack == b.lastClockBlack &&
      a.dateStart == b.dateStart &&
      a.timeStart == b.timeStart &&
      a.roundStartsAt == b.roundStartsAt &&
      a.roundName == b.roundName &&
      a.eco == b.eco &&
      a.openingName == b.openingName &&
      a.timeControl == b.timeControl &&
      a.timeControlText == b.timeControlText &&
      a.fideTimeControl == b.fideTimeControl &&
      a.sectionName == b.sectionName &&
      a.avgElo == b.avgElo &&
      a.groupBroadcastId == b.groupBroadcastId &&
      a.pgn == b.pgn &&
      listEquals(a.search, b.search) &&
      _sameCachedPlayers(a.players, b.players);
}

bool _sameCachedPlayers(List<Player>? a, List<Player>? b) {
  if (identical(a, b)) return true;
  if (a == null || b == null || a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    final left = a[i];
    final right = b[i];
    if (left.name != right.name ||
        left.title != right.title ||
        left.rating != right.rating ||
        left.fideId != right.fideId ||
        left.fed != right.fed ||
        left.clock != right.clock ||
        left.team != right.team ||
        left.customPoints != right.customPoints) {
      return false;
    }
  }
  return true;
}

/// Isolate worker: compressed (or legacy raw) cache string -> `List<Games>`.
/// Skips individual corrupted entries instead of throwing away the whole cache.
List<Games> _decompressAndDecode(String cached) {
  String jsonString;
  if (cached.startsWith(_gzipPrefix)) {
    final b64 = cached.substring(_gzipPrefix.length);
    final bytes = base64.decode(b64);
    jsonString = utf8.decode(
      kIsWeb ? const GZipDecoder().decodeBytes(bytes) : gzip.decode(bytes),
    );
  } else {
    // Legacy uncompressed entry — backwards compatible
    jsonString = cached;
  }

  final jsonList = json.decode(jsonString) as List;
  final games = <Games>[];
  for (final item in jsonList) {
    try {
      games.add(Games.fromJson(json.decode(item as String)));
    } catch (_) {
      // Skip individual corrupted game entries rather than losing all
    }
  }
  return games;
}

class _SearchArguments {
  final List<Games> games;
  final String query;
  _SearchArguments(this.games, this.query);
}

class _RecentTourFetch {
  const _RecentTourFetch({required this.games, required this.fetchedAt});

  final List<Games> games;
  final DateTime fetchedAt;
}

List<Games> _searchGamesWorker(_SearchArguments args) {
  final queryLower = args.query.toLowerCase().trim();
  final List<MapEntry<Games, double>> gameScores = [];

  for (final game in args.games) {
    double score = 0.0;
    final searchTerms = game.search ?? [];

    for (final term in searchTerms) {
      final termLower = term.toLowerCase();
      if (termLower == queryLower) {
        score += 120.0;
        break;
      } else if (termLower.startsWith(queryLower)) {
        score += 100.0;
      } else if (termLower.contains(queryLower)) {
        score += 80.0;
      }
    }

    if (score > 0) {
      gameScores.add(MapEntry(game, score));
    }
  }

  gameScores.sort((a, b) => b.value.compareTo(a.value));
  const maxResults = 20;
  return gameScores.take(maxResults).map((e) => e.key).toList();
}

// ============================================================================
// GAMES LOCAL STORAGE
// ============================================================================

class GamesLocalStorage {
  GamesLocalStorage(this.ref);

  final Ref ref;
  static const Duration _recentTourFetchReuseWindow = Duration(seconds: 2);
  static const int _maxRecentTourFetches = 80;
  static final Map<String, Future<List<Games>>> _inFlightTourFetches =
      <String, Future<List<Games>>>{};
  static final Map<String, _RecentTourFetch> _recentTourFetches =
      <String, _RecentTourFetch>{};

  /// The list behind each tour's last successful cache write, so an
  /// unchanged refetch skips encoding and writing the whole catalogue again.
  static final Map<String, List<Games>> _cachedTourGames =
      <String, List<Games>>{};

  /// Counts each tour's cache writes, so a slower older one never replaces a
  /// newer one.
  static final Map<String, int> _cacheWrites = <String, int>{};

  String _getCacheKey(String tourId) => 'games_$tourId';

  List<Games>? _getReusableRecentFetch(String tourId) {
    final recent = _recentTourFetches[tourId];
    if (recent == null) return null;

    if (DateTime.now().difference(recent.fetchedAt) <=
        _recentTourFetchReuseWindow) {
      return recent.games;
    }

    _recentTourFetches.remove(tourId);
    return null;
  }

  void _rememberRecentTourFetch(String tourId, List<Games> games) {
    _recentTourFetches[tourId] = _RecentTourFetch(
      games: games,
      fetchedAt: DateTime.now(),
    );

    while (_recentTourFetches.length > _maxRecentTourFetches) {
      _recentTourFetches.remove(_recentTourFetches.keys.first);
    }
  }

  void _rememberCachedTourGames(String tourId, List<Games> games) {
    _cachedTourGames
      ..remove(tourId)
      ..[tourId] = games;
    while (_cachedTourGames.length > _maxRecentTourFetches) {
      _cachedTourGames.remove(_cachedTourGames.keys.first);
    }
  }

  /// Writes [games] as [tourId]'s cache entry unless the last entry this
  /// session wrote for it holds the same games.
  void _saveGamesToCache(String tourId, List<Games> games) {
    // Any newer list, an unchanged one too, ends an older write still encoding.
    final write = (_cacheWrites[tourId] ?? 0) + 1;
    _cacheWrites[tourId] = write;
    final written = _cachedTourGames[tourId];
    if (written != null && sameGamesCacheSnapshot(written, games)) {
      // Keep only the newest of two equal lists reachable.
      _rememberCachedTourGames(tourId, games);
      return;
    }
    unawaited(
      _writeGamesToCache(
        tourId,
        games,
        replaced: () => _cacheWrites[tourId] != write,
      ),
    );
  }

  Future<void> _writeGamesToCache(
    String tourId,
    List<Games> games, {
    required bool Function() replaced,
  }) async {
    // Read now: this provider can be disposed while the entry is encoded.
    final logger = ref.read(loggerProvider);
    try {
      final db = ref.read(appDatabaseProvider);
      // Native builds encode in a background isolate (see _encodeAndCompress).
      final encoded =
          kIsWeb
              ? await encodeGamesInSlices(games, cancelled: replaced)
              : await compute(_encodeAndCompress, games);
      if (encoded == null || replaced()) return;
      await db.setCache(key: _getCacheKey(tourId), value: encoded);
      _rememberCachedTourGames(tourId, games);
    } catch (e) {
      logger.logError('Failed to save games to cache: $e', null);
    }
  }

  @visibleForTesting
  static void resetCacheWriteMemoForTesting() => _cachedTourGames.clear();

  Future<({bool found, List<Games> games})> _readCachedGames(
    String tourId,
  ) async {
    final db = ref.read(appDatabaseProvider);
    final entry = await db.getCache(key: _getCacheKey(tourId));
    if (entry == null) {
      return (found: false, games: <Games>[]);
    }

    final games = await compute(_decompressAndDecode, entry.value);
    return (found: true, games: games);
  }

  /// Fetch games from Supabase, return immediately, compress+cache in background.
  Future<List<Games>> fetchAndSaveGames(
    String tourId, {
    bool forceRefresh = false,
    String? priorityRoundId,
    void Function(List<Games>)? onPriorityRound,
    Future<void> Function()? afterPriorityRound,
  }) async {
    // Coalesce only non-forced callers onto an in-flight fetch. A forceRefresh
    // caller must get its own guaranteed-fresh fetch rather than piggybacking
    // on an earlier non-forced request that may predate a just-finished game.
    final existingFetch = _inFlightTourFetches[tourId];
    if (existingFetch != null && !forceRefresh) {
      return existingFetch;
    }

    if (!forceRefresh) {
      final recentGames = _getReusableRecentFetch(tourId);
      if (recentGames != null) {
        return recentGames;
      }
    }

    final fetch = _fetchAndSaveGames(
      tourId,
      priorityRoundId: priorityRoundId,
      onPriorityRound: onPriorityRound,
      afterPriorityRound: afterPriorityRound,
    );
    _inFlightTourFetches[tourId] = fetch;
    try {
      return await fetch;
    } finally {
      if (identical(_inFlightTourFetches[tourId], fetch)) {
        _inFlightTourFetches.remove(tourId);
      }
    }
  }

  Future<List<Games>> _fetchAndSaveGames(
    String tourId, {
    String? priorityRoundId,
    void Function(List<Games>)? onPriorityRound,
    Future<void> Function()? afterPriorityRound,
  }) async {
    try {
      ref.read(loggerProvider).logInfo('Fetching games for tourId: $tourId');

      final repository = ref.read(gameRepositoryProvider);
      final games =
          priorityRoundId == null
              ? await repository.getGamesByTourId(tourId)
              : await repository.getTourGamePreviews(
                tourId,
                priorityRoundId: priorityRoundId,
                onPriorityRound: onPriorityRound,
                afterPriorityRound: afterPriorityRound,
              );

      // A knockout's tiebreak order lives in the PGN `[Round]` tag; fill it
      // for the few games that need it (contract §5).
      var ordered = games;
      if (knockoutLegGameIdsNeedingPgn(games).isNotEmpty) {
        try {
          ordered = await repository.withKnockoutLegPgns(games);
        } catch (_) {
          // Never lose the list over its order.
        }
      }
      _rememberRecentTourFetch(tourId, ordered);
      _saveGamesToCache(tourId, ordered);

      return ordered;
    } catch (error, st) {
      ref.read(loggerProvider).logError(error, st);
      rethrow;
    }
  }

  /// The light refresh of a loaded event ([GameRepository.getTourGameUpdates]).
  Future<List<Games>> fetchGameUpdates(
    String tourId, {
    Iterable<String>? roundIds,
  }) => ref
      .read(gameRepositoryProvider)
      .getTourGameUpdates(tourId, roundIds: roundIds);

  /// [loaded] with the whole rows of [newIds], in the order the catalog has.
  Future<List<Games>> addNewGames(
    String tourId,
    List<Games> loaded,
    List<String> newIds,
  ) async {
    final repository = ref.read(gameRepositoryProvider);
    final games = [
      ...loaded,
      ...await repository.getTourGamesByIds(tourId, newIds),
    ]..sort((a, b) => a.id.compareTo(b.id));
    // A loaded game may still be played; its PGN of now would never be renewed.
    return repository.withKnockoutLegPgns(games, only: newIds.toSet());
  }

  /// Keeps a refreshed event for the next visit.
  void saveRefreshedGames(String tourId, List<Games> games) =>
      _saveGamesToCache(tourId, games);

  /// Read games from cache. Falls through to network fetch on any failure.
  Future<List<Games>> getGames(String tourId) async {
    try {
      final cachedGames = await _readCachedGames(tourId);
      if (cachedGames.found) {
        return cachedGames.games;
      }
      return await fetchAndSaveGames(tourId);
    } catch (error, _) {
      // Cache corrupt / CursorWindow overflow / decode failure —
      // fall through to fresh network fetch. The next save will write
      // a proper compressed entry, self-healing the cache.
      try {
        return await fetchAndSaveGames(tourId);
      } catch (_) {
        return <Games>[];
      }
    }
  }

  /// Read only cached games. Never falls through to the network.
  Future<List<Games>> getCachedGames(String tourId) async {
    try {
      return (await _readCachedGames(tourId)).games;
    } catch (error, _) {
      return <Games>[];
    }
  }

  Future<List<Games>> fetchAndSaveCountrymanGames(String countryCode) async {
    try {
      final games = await ref
          .read(gameRepositoryProvider)
          .getGamesByCountryCode(countryCode);
      return games;
    } catch (error, _) {
      return <Games>[];
    }
  }

  Future<List<Games>> getCountrymanGames(String countryCode) async {
    try {
      final loadNow = 25;

      final gameJsonList = await ref
          .read(gameRepositoryProvider)
          .getGamesByCountryCode(countryCode)
          .then((games) => games.map((g) => json.encode(g.toJson())).toList());

      if (gameJsonList.length <= loadNow) {
        return gameJsonList.map((e) => Games.fromJson(json.decode(e))).toList();
      }

      final initial = gameJsonList.take(loadNow).toList();
      final remaining = gameJsonList.skip(loadNow).toList();

      final initialParsed =
          initial.map((e) => Games.fromJson(json.decode(e))).toList();

      compute(_decodeGamesInIsolate, remaining).then((parsedRemaining) {
        final all = [...initialParsed, ...parsedRemaining];
        ref.read(fullGamesProvider.notifier).state = all;
      });

      return initialParsed;
    } catch (error, _) {
      return <Games>[];
    }
  }

  Future<List<Games>> refresh(String tourId) async {
    try {
      return await fetchAndSaveGames(tourId, forceRefresh: true);
    } catch (error, _) {
      return <Games>[];
    }
  }

  Future<List<Games>> searchGamesByName({
    required String tourId,
    required String query,
  }) async {
    try {
      final games = await getGames(tourId);

      if (query.isEmpty) {
        return games;
      }

      return await compute(_searchGamesWorker, _SearchArguments(games, query));
    } catch (e, _) {
      return <Games>[];
    }
  }
}

final fullGamesProvider = StateProvider<List<Games>>((ref) => []);

List<Games> _decodeGamesInIsolate(List<String> gameJsonList) {
  return gameJsonList.map((e) {
    final decoded = json.decode(e) as Map<String, dynamic>;
    return Games.fromJson(decoded);
  }).toList();
}
