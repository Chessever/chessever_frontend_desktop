import 'package:dartchess/dartchess.dart';
import 'package:flutter/foundation.dart';

import 'package:chessever/repository/gamebase/search/gamebase_search_models.dart';
import 'package:chessever/desktop/services/time_control_classifier.dart';
import 'package:chessever/desktop/services/player_identity_name.dart';
import 'package:chessever/screens/chessboard/analysis/chess_game.dart';
import 'package:chessever/screens/gamebase/models/models.dart';
import 'package:chessever/screens/library/utils/gamebase_pgn_builder.dart';

enum PlayerOpeningTreeStatus { idle, building, complete, canceled, error }

@immutable
class PlayerOpeningTreeProgress {
  const PlayerOpeningTreeProgress({
    this.status = PlayerOpeningTreeStatus.idle,
    this.currentPage = 0,
    this.fetchedGames = 0,
    this.processedGames = 0,
    this.skippedGames = 0,
    this.indexedPositions = 0,
    this.gamesDownloadComplete = false,
    this.gamesDownloadFailed = false,
    this.totalGames,
    this.priorityColor,
    this.priorityFetchedGames,
    this.priorityTotalGames,
    this.error,
  });

  final PlayerOpeningTreeStatus status;
  final int currentPage;
  final int fetchedGames;
  final int processedGames;
  final int skippedGames;
  final int indexedPositions;
  final bool gamesDownloadComplete;
  final bool gamesDownloadFailed;
  final int? totalGames;
  final String? priorityColor;
  final int? priorityFetchedGames;
  final int? priorityTotalGames;
  final String? error;

  bool get isRunning => status == PlayerOpeningTreeStatus.building;

  PlayerOpeningTreeProgress copyWith({
    PlayerOpeningTreeStatus? status,
    int? currentPage,
    int? fetchedGames,
    int? processedGames,
    int? skippedGames,
    int? indexedPositions,
    bool? gamesDownloadComplete,
    bool? gamesDownloadFailed,
    int? totalGames,
    String? priorityColor,
    int? priorityFetchedGames,
    int? priorityTotalGames,
    String? error,
  }) {
    return PlayerOpeningTreeProgress(
      status: status ?? this.status,
      currentPage: currentPage ?? this.currentPage,
      fetchedGames: fetchedGames ?? this.fetchedGames,
      processedGames: processedGames ?? this.processedGames,
      skippedGames: skippedGames ?? this.skippedGames,
      indexedPositions: indexedPositions ?? this.indexedPositions,
      gamesDownloadComplete:
          gamesDownloadComplete ?? this.gamesDownloadComplete,
      gamesDownloadFailed: gamesDownloadFailed ?? this.gamesDownloadFailed,
      totalGames: totalGames ?? this.totalGames,
      priorityColor: priorityColor ?? this.priorityColor,
      priorityFetchedGames: priorityFetchedGames ?? this.priorityFetchedGames,
      priorityTotalGames: priorityTotalGames ?? this.priorityTotalGames,
      error: error,
    );
  }
}

@immutable
class PlayerOpeningTreeState {
  const PlayerOpeningTreeState({
    this.playerId,
    this.treeId,
    this.progress = const PlayerOpeningTreeProgress(),
    this.index = const PlayerOpeningTreeIndex.empty(),
  });

  final String? playerId;
  final String? treeId;
  final PlayerOpeningTreeProgress progress;
  final PlayerOpeningTreeIndex index;

  bool get hasUsableIndex => index.positionCount > 0;
  bool get isReady => progress.status == PlayerOpeningTreeStatus.complete;

  PlayerOpeningTreeState copyWith({
    String? playerId,
    String? treeId,
    PlayerOpeningTreeProgress? progress,
    PlayerOpeningTreeIndex? index,
  }) {
    return PlayerOpeningTreeState(
      playerId: playerId ?? this.playerId,
      treeId: treeId ?? this.treeId,
      progress: progress ?? this.progress,
      index: index ?? this.index,
    );
  }
}

@immutable
class PlayerOpeningTreeIndex {
  const PlayerOpeningTreeIndex({
    required this.treeId,
    required this.playerId,
    required this.maxPly,
    required this.rootNodeId,
    required this.generatedAt,
    required this.nodesById,
    required this.nodesByFenKey,
    required this.gamesByFen,
    required this.gameRowsById,
    this.localMovesByFen = const <String, List<MoveAggregate>>{},
    this.persistedPositionCount,
    this.persistedGameCount,
  });

  const PlayerOpeningTreeIndex.empty()
    : treeId = null,
      playerId = null,
      maxPly = 0,
      rootNodeId = 0,
      generatedAt = null,
      nodesById = const <int, PlayerOpeningTreeNode>{},
      nodesByFenKey = const <String, PlayerOpeningTreeNode>{},
      gamesByFen = const <String, List<PlayerOpeningTreeGameRef>>{},
      gameRowsById = const <String, Map<String, dynamic>>{},
      localMovesByFen = const <String, List<MoveAggregate>>{},
      persistedPositionCount = null,
      persistedGameCount = null;

  final String? treeId;
  final String? playerId;
  final int maxPly;
  final int rootNodeId;
  final DateTime? generatedAt;
  final Map<int, PlayerOpeningTreeNode> nodesById;
  final Map<String, PlayerOpeningTreeNode> nodesByFenKey;
  final Map<String, List<PlayerOpeningTreeGameRef>> gamesByFen;
  final Map<String, Map<String, dynamic>> gameRowsById;
  final Map<String, List<MoveAggregate>> localMovesByFen;
  final int? persistedPositionCount;
  final int? persistedGameCount;

  int get positionCount =>
      persistedPositionCount ??
      (localMovesByFen.isNotEmpty
          ? localMovesByFen.length
          : nodesByFenKey.length);
  int get downloadedGameCount => persistedGameCount ?? gameRowsById.length;
  bool get isUsable => treeId?.trim().isNotEmpty == true && positionCount > 0;

  factory PlayerOpeningTreeIndex.fromSnapshot(
    PlayerOpeningTreeSnapshot snapshot,
  ) {
    return PlayerOpeningTreeIndex(
      treeId: snapshot.treeId,
      playerId: snapshot.playerId,
      maxPly: snapshot.maxPly,
      rootNodeId: snapshot.rootNodeId,
      generatedAt: snapshot.generatedAt,
      nodesById: Map<int, PlayerOpeningTreeNode>.unmodifiable({
        for (final node in snapshot.nodes) node.id: node,
      }),
      nodesByFenKey: Map<String, PlayerOpeningTreeNode>.unmodifiable({
        for (final node in snapshot.nodes) _fenKey(node.fenKey): node,
      }),
      gamesByFen: const <String, List<PlayerOpeningTreeGameRef>>{},
      gameRowsById: const <String, Map<String, dynamic>>{},
      persistedPositionCount: snapshot.nodes.length,
    );
  }

  PlayerOpeningTreeIndex copyWithIdentity({String? treeId, String? playerId}) {
    return PlayerOpeningTreeIndex(
      treeId: treeId ?? this.treeId,
      playerId: playerId ?? this.playerId,
      maxPly: maxPly,
      rootNodeId: rootNodeId,
      generatedAt: generatedAt,
      nodesById: nodesById,
      nodesByFenKey: nodesByFenKey,
      gamesByFen: gamesByFen,
      gameRowsById: gameRowsById,
      localMovesByFen: localMovesByFen,
      persistedPositionCount: persistedPositionCount,
      persistedGameCount: persistedGameCount,
    );
  }

  PlayerOpeningTreeIndex copyWithGames(PlayerOpeningTreeGamesIndex games) {
    return PlayerOpeningTreeIndex(
      treeId: treeId,
      playerId: playerId,
      maxPly: maxPly,
      rootNodeId: rootNodeId,
      generatedAt: generatedAt,
      nodesById: nodesById,
      nodesByFenKey: nodesByFenKey,
      gamesByFen: games.gamesByFen,
      gameRowsById: games.gameRowsById,
      localMovesByFen: localMovesByFen,
      persistedPositionCount: persistedPositionCount,
      persistedGameCount: games.gameRowsById.length,
    );
  }

  PlayerOpeningTreeGamesIndex toGamesIndex() {
    return PlayerOpeningTreeGamesIndex(
      gamesByFen: gamesByFen,
      gameRowsById: gameRowsById,
    );
  }

  /// Filtered move lists already computed for an index, keyed by position and
  /// criteria. The index is immutable, and a scoped board (Prep) asks for the
  /// same position several times per move while its database query is in
  /// flight; without this each ask re-walked and re-filtered every game at the
  /// position, which at shallow plies is the whole file.
  static final Expando<Map<String, List<MoveAggregate>>> _filteredMovesCache =
      Expando<Map<String, List<MoveAggregate>>>('filteredMovesCache');
  static const int _filteredMovesCacheLimit = 128;

  List<MoveAggregate> movesForFen(
    String fen, {
    PlayerOpeningTreeFilterCriteria filters =
        const PlayerOpeningTreeFilterCriteria(),
  }) {
    if (localMovesByFen.isNotEmpty || filters.hasOpponentIdentityFilters) {
      final key = _fenKey(fen);
      if (!filters.hasFilters) {
        return _valueForFenKey(localMovesByFen, key) ?? const <MoveAggregate>[];
      }
      final cache =
          _filteredMovesCache[this] ??= <String, List<MoveAggregate>>{};
      final cacheKey = '$key\u0002${filters.cacheSignature}';
      final cached = cache.remove(cacheKey);
      if (cached != null) {
        // Re-insert so the map's insertion order doubles as recency order.
        cache[cacheKey] = cached;
        return cached;
      }
      final computed = _filteredMovesForFenKey(key, filters);
      cache[cacheKey] = computed;
      if (cache.length > _filteredMovesCacheLimit) {
        cache.remove(cache.keys.first);
      }
      return computed;
    }
    final node = _valueForFenKey(nodesByFenKey, _fenKey(fen));
    if (node == null) return const <MoveAggregate>[];
    final moves = node.moves
      .map((move) => move.toMoveAggregate(filters: filters))
      .where((move) => move.total > 0)
      .toList(growable: false)..sort((a, b) => b.total.compareTo(a.total));
    return List<MoveAggregate>.unmodifiable(moves);
  }

  List<MoveAggregate> _filteredMovesForFenKey(
    String key,
    PlayerOpeningTreeFilterCriteria filters,
  ) {
    final builders = <String, _MutableMoveAggregate>{};
    for (final ref in _filteredRefsForKey(key, filters)) {
      final row = gameRowsById[ref.gameId];
      if (row == null) continue;
      final uci = _nextUciForRef(row, ref);
      if (uci == null) continue;
      final canonicalDate = _canonicalDateForRow(row);
      builders
          .putIfAbsent(uci, () => _MutableMoveAggregate(uci))
          .addGame(
            result: row['result']?.toString() ?? '*',
            gameId: ref.gameId,
            date:
                canonicalDate == null ? null : DateTime.tryParse(canonicalDate),
          );
    }
    final moves =
        builders.values.map((builder) => builder.toAggregate()).toList()
          ..sort((a, b) => b.total.compareTo(a.total));
    return List<MoveAggregate>.unmodifiable(moves);
  }

  List<Map<String, dynamic>> gamesForFen(
    String fen, {
    String? uci,
    PlayerOpeningTreeFilterCriteria filters =
        const PlayerOpeningTreeFilterCriteria(),
    required GamebaseSortField sortBy,
    required GamebaseSortDirection sortDirection,
    required int pageNumber,
    required int pageSize,
  }) {
    final key = _fenKey(fen);
    var refs = _filteredRefsForKey(key, filters);
    final pinned = uci?.trim().toLowerCase();
    if (pinned != null && pinned.isNotEmpty) {
      refs = refs
          .where((ref) => _refContinuationStartsWith(ref, pinned))
          .toList(growable: false);
    }

    final rows = refs
        .map(_rowForRef)
        .whereType<Map<String, dynamic>>()
        .toList(growable: false);
    // Sort values are read once per row: the comparator used to re-parse
    // both rows' dates on every comparison (about 2·N·log N parses).
    final keyed = <(Map<String, dynamic>, Object)>[
      for (final row in rows) (row, _sortValueForRow(row, sortBy)),
    ]..sort((a, b) {
      final cmp = _compareSortValues(a.$2, b.$2);
      return sortDirection == GamebaseSortDirection.asc ? cmp : -cmp;
    });
    final sorted = [for (final entry in keyed) entry.$1];

    final start = pageNumber * pageSize;
    if (start >= sorted.length) return const <Map<String, dynamic>>[];
    final end = (start + pageSize).clamp(0, sorted.length).toInt();
    return sorted.sublist(start, end);
  }

  int gamesCountForFen(
    String fen, {
    String? uci,
    PlayerOpeningTreeFilterCriteria filters =
        const PlayerOpeningTreeFilterCriteria(),
  }) {
    final refs = _filteredRefsForKey(_fenKey(fen), filters);
    final pinned = uci?.trim().toLowerCase();
    if (pinned == null || pinned.isEmpty) return refs.length;
    return refs.where((ref) => _refContinuationStartsWith(ref, pinned)).length;
  }

  List<PlayerOpeningTreeGameRef> _filteredRefsForKey(
    String key,
    PlayerOpeningTreeFilterCriteria filters,
  ) {
    if (gamesByFen.isEmpty && gameRowsById.isNotEmpty) {
      return _replayRowsForFenKey(key, filters: filters);
    }
    final refs =
        _valueForFenKey(gamesByFen, key) ?? const <PlayerOpeningTreeGameRef>[];
    if (!filters.hasFilters) return refs;
    return refs
        .where((ref) {
          final row = gameRowsById[ref.gameId];
          return row != null && filters.matches(row);
        })
        .toList(growable: false);
  }

  Map<String, dynamic>? _rowForRef(PlayerOpeningTreeGameRef ref) {
    final row = gameRowsById[ref.gameId];
    if (row == null) return null;
    final date = _canonicalDateForRow(row);
    return Map<String, dynamic>.unmodifiable(<String, dynamic>{
      ...row,
      if (date != null) 'date': date,
      'fen': ref.fen,
      'continuation': _continuationForRef(row, ref),
    });
  }

  bool _refContinuationStartsWith(PlayerOpeningTreeGameRef ref, String uci) {
    final row = gameRowsById[ref.gameId];
    if (row == null) return false;
    return _nextUciForRef(row, ref) == uci;
  }

  List<PlayerOpeningTreeGameRef> _replayRowsForFenKey(
    String key, {
    required PlayerOpeningTreeFilterCriteria filters,
  }) {
    final refs = <PlayerOpeningTreeGameRef>[];
    for (final entry in gameRowsById.entries) {
      final row = entry.value;
      if (filters.hasFilters && !filters.matches(row)) continue;
      final ref = _replayRowForFenKey(gameId: entry.key, row: row, fenKey: key);
      if (ref != null) refs.add(ref);
    }
    return List<PlayerOpeningTreeGameRef>.unmodifiable(refs);
  }

  static Object _sortValueForRow(
    Map<String, dynamic> row,
    GamebaseSortField sortBy,
  ) {
    switch (sortBy) {
      case GamebaseSortField.date:
        return DateTime.tryParse(row['date']?.toString() ?? '') ??
            DateTime.fromMillisecondsSinceEpoch(0);
      case GamebaseSortField.avgElo:
        final w = _readInt(row['whiteElo']);
        final bl = _readInt(row['blackElo']);
        if (w <= 0 && bl <= 0) return 0;
        if (w <= 0) return bl;
        if (bl <= 0) return w;
        return ((w + bl) / 2).round();
      case GamebaseSortField.whiteElo:
        return _readInt(row['whiteElo']);
      case GamebaseSortField.blackElo:
        return _readInt(row['blackElo']);
      case GamebaseSortField.whiteName:
        return row['white']?.toString().toLowerCase() ?? '';
      case GamebaseSortField.blackName:
        return row['black']?.toString().toLowerCase() ?? '';
      case GamebaseSortField.result:
        return row['result']?.toString() ?? '';
      case GamebaseSortField.eco:
        return row['eco']?.toString() ?? '';
      case GamebaseSortField.opening:
        return row['opening']?.toString() ?? '';
      case GamebaseSortField.event:
        return row['event']?.toString() ?? '';
      default:
        return row['date']?.toString() ?? '';
    }
  }

  static int _compareSortValues(Object av, Object bv) {
    if (av is num && bv is num) return av.compareTo(bv);
    if (av is DateTime && bv is DateTime) return av.compareTo(bv);
    return av.toString().compareTo(bv.toString());
  }
}

@immutable
class PlayerOpeningTreeSnapshot {
  const PlayerOpeningTreeSnapshot({
    required this.treeId,
    required this.playerId,
    required this.maxPly,
    required this.rootNodeId,
    required this.generatedAt,
    required this.fenKeys,
    required this.nodes,
  });

  final String treeId;
  final String playerId;
  final int maxPly;
  final int rootNodeId;
  final DateTime? generatedAt;
  final List<String> fenKeys;
  final List<PlayerOpeningTreeNode> nodes;

  factory PlayerOpeningTreeSnapshot.fromJson(Map<String, dynamic> json) {
    final fenKeys = List<String>.unmodifiable(
      (json['fk'] as List? ?? const []).map((key) => key.toString().trim()),
    );
    return PlayerOpeningTreeSnapshot(
      treeId: (json['tid'] ?? json['treeId'])?.toString() ?? '',
      playerId: (json['pid'] ?? json['playerId'])?.toString() ?? '',
      maxPly: _readInt(json['mp'] ?? json['maxPly']),
      rootNodeId: _readInt(json['r'] ?? json['rootNodeId']),
      generatedAt: DateTime.tryParse(
        (json['g'] ?? json['generatedAt'])?.toString() ?? '',
      ),
      fenKeys: fenKeys,
      nodes: List<PlayerOpeningTreeNode>.unmodifiable(
        ((json['n'] ?? json['nodes']) as List? ?? const [])
            .whereType<Map>()
            .map(
              (node) => PlayerOpeningTreeNode.fromJson(
                Map<String, dynamic>.from(node),
                fenKeys: fenKeys,
              ),
            ),
      ),
    );
  }
}

@immutable
class PlayerOpeningTreeNode {
  const PlayerOpeningTreeNode({
    required this.id,
    required this.fenKey,
    required this.ply,
    required this.moves,
  });

  final int id;
  final String fenKey;
  final int ply;
  final List<PlayerOpeningTreeMove> moves;

  factory PlayerOpeningTreeNode.fromJson(
    Map<String, dynamic> json, {
    List<String> fenKeys = const <String>[],
  }) {
    final fenIndex = _readInt(json['f']);
    final compactFen =
        fenIndex >= 0 && fenIndex < fenKeys.length ? fenKeys[fenIndex] : '';
    return PlayerOpeningTreeNode(
      id: _readInt(json['id']),
      fenKey:
          compactFen.isNotEmpty
              ? compactFen
              : json['fenKey']?.toString().trim() ?? '',
      ply: _readInt(json['p'] ?? json['ply']),
      moves: List<PlayerOpeningTreeMove>.unmodifiable(
        ((json['m'] ?? json['moves']) as List? ?? const [])
            .whereType<Map>()
            .map(
              (move) => PlayerOpeningTreeMove.fromJson(
                Map<String, dynamic>.from(move),
              ),
            ),
      ),
    );
  }
}

@immutable
class PlayerOpeningTreeMove {
  const PlayerOpeningTreeMove({
    required this.uci,
    required this.childNodeId,
    required this.white,
    required this.black,
    required this.draws,
    required this.total,
    this.lastPlayed,
    this.sampleGameId,
    this.filterBuckets = const <PlayerOpeningTreeFilterBucket>[],
  });

  final String uci;
  final int childNodeId;
  final int white;
  final int black;
  final int draws;
  final int total;
  final DateTime? lastPlayed;
  final String? sampleGameId;
  final List<PlayerOpeningTreeFilterBucket> filterBuckets;

  factory PlayerOpeningTreeMove.fromJson(Map<String, dynamic> json) {
    final buckets = <PlayerOpeningTreeFilterBucket>[];
    final rawBuckets = json['filterBuckets'];
    if (rawBuckets is Map) {
      for (final entry in rawBuckets.entries) {
        final value = entry.value;
        if (value is! Map) continue;
        buckets.add(
          PlayerOpeningTreeFilterBucket.fromLegacyJson(
            entry.key.toString(),
            Map<String, dynamic>.from(value),
          ),
        );
      }
    }
    final compactBuckets = json['fb'];
    if (compactBuckets is List) {
      for (final bucket in compactBuckets) {
        if (bucket is! List) continue;
        final parsed = PlayerOpeningTreeFilterBucket.fromCompactTuple(bucket);
        if (parsed != null) buckets.add(parsed);
      }
    }

    return PlayerOpeningTreeMove(
      uci: (json['u'] ?? json['uci'])?.toString().trim().toLowerCase() ?? '',
      childNodeId: _readInt(json['c'] ?? json['childNodeId']),
      white: _readInt(json['w'] ?? json['white']),
      black: _readInt(json['b'] ?? json['black']),
      draws: _readInt(json['d'] ?? json['draws']),
      total: _readInt(json['t'] ?? json['total']),
      lastPlayed: DateTime.tryParse(
        (json['lp'] ?? json['lastPlayed'])?.toString() ?? '',
      ),
      sampleGameId: (json['sg'] ?? json['sampleGameId'])?.toString().trim(),
      filterBuckets: List<PlayerOpeningTreeFilterBucket>.unmodifiable(buckets),
    );
  }

  MoveAggregate toMoveAggregate({
    PlayerOpeningTreeFilterCriteria filters =
        const PlayerOpeningTreeFilterCriteria(),
  }) {
    final stats = filters.hasMoveBucketFilters ? _filteredStats(filters) : null;
    final resolved =
        stats ??
        PlayerOpeningTreeStats(
          white: white,
          black: black,
          draws: draws,
          total: total,
        );
    return MoveAggregate(
      uci: uci,
      white: resolved.white,
      black: resolved.black,
      draws: resolved.draws,
      total: resolved.total,
      gameId: sampleGameId,
      lastPlayed: stats == null ? lastPlayed : _filteredLastPlayed(filters),
    );
  }

  /// Newest game among the buckets [f] keeps, so the date agrees with the
  /// filtered counts. Snapshots cached before buckets carried a date fall back
  /// to the date of the whole move.
  DateTime? _filteredLastPlayed(PlayerOpeningTreeFilterCriteria f) {
    DateTime? latest;
    var hasGames = false;
    for (final bucket in filterBuckets) {
      if (bucket.stats.total <= 0 || !_bucketMatches(bucket, f)) continue;
      hasGames = true;
      final date = bucket.lastPlayed;
      if (date != null && (latest == null || date.isAfter(latest))) {
        latest = date;
      }
    }
    return hasGames ? latest ?? lastPlayed : null;
  }

  PlayerOpeningTreeStats _filteredStats(PlayerOpeningTreeFilterCriteria f) {
    var white = 0;
    var black = 0;
    var draws = 0;
    var total = 0;
    for (final bucket in filterBuckets) {
      if (!_bucketMatches(bucket, f)) continue;
      white += bucket.stats.white;
      black += bucket.stats.black;
      draws += bucket.stats.draws;
      total += bucket.stats.total;
    }
    return PlayerOpeningTreeStats(
      white: white,
      black: black,
      draws: draws,
      total: total,
    );
  }
}

@immutable
class PlayerOpeningTreeFilterBucket {
  const PlayerOpeningTreeFilterBucket({
    required this.color,
    required this.timeControl,
    required this.isOnline,
    required this.stats,
    this.lastPlayed,
  });

  final String? color;
  final String? timeControl;
  final bool? isOnline;
  final PlayerOpeningTreeStats stats;

  /// Date of the newest game in this bucket; null in older snapshots.
  final DateTime? lastPlayed;

  factory PlayerOpeningTreeFilterBucket.fromLegacyJson(
    String key,
    Map<String, dynamic> json,
  ) {
    final bucket = _parseBucketKey(key);
    return PlayerOpeningTreeFilterBucket(
      color: _normalizeBucketColor(bucket['color']),
      timeControl: _normalizeBucketTimeControl(bucket['timeControl']),
      isOnline: _parseBucketBool(bucket['isOnline']),
      stats: PlayerOpeningTreeStats.fromJson(json),
      lastPlayed: DateTime.tryParse(
        (json['lp'] ?? json['lastPlayed'])?.toString() ?? '',
      ),
    );
  }

  static PlayerOpeningTreeFilterBucket? fromCompactTuple(List<dynamic> tuple) {
    if (tuple.length < 7) return null;
    return PlayerOpeningTreeFilterBucket(
      color: _normalizeBucketColor(tuple[0]),
      timeControl: _normalizeBucketTimeControl(tuple[1]),
      isOnline: _parseBucketBool(tuple[2]),
      stats: PlayerOpeningTreeStats(
        total: _readInt(tuple[3]),
        white: _readInt(tuple[4]),
        black: _readInt(tuple[5]),
        draws: _readInt(tuple[6]),
      ),
      lastPlayed:
          tuple.length >= 8
              ? DateTime.tryParse(tuple[7]?.toString() ?? '')
              : null,
    );
  }
}

@immutable
class PlayerOpeningTreeStats {
  const PlayerOpeningTreeStats({
    required this.white,
    required this.black,
    required this.draws,
    required this.total,
  });

  final int white;
  final int black;
  final int draws;
  final int total;

  factory PlayerOpeningTreeStats.fromJson(Map<String, dynamic> json) {
    return PlayerOpeningTreeStats(
      white: _readInt(json['white']),
      black: _readInt(json['black']),
      draws: _readInt(json['draws']),
      total: _readInt(json['total']),
    );
  }
}

@immutable
class PlayerOpeningTreeFilterCriteria {
  const PlayerOpeningTreeFilterCriteria({
    this.playerId,
    this.playerIds = const <String>[],
    this.playerFideIds = const <String>[],
    this.playerNames = const <String>[],
    this.opponentIds = const <String>[],
    this.opponentFideIds = const <String>[],
    this.opponentNames = const <String>[],
    this.timeControl,
    this.minRating,
    this.maxRating,
    this.color,
    this.result,
    this.isOnline,
    this.yearFrom,
    this.yearTo,
  });

  final String? playerId;
  final List<String> playerIds;
  final List<String> playerFideIds;
  final List<String> playerNames;
  final List<String> opponentIds;
  final List<String> opponentFideIds;
  final List<String> opponentNames;
  final TimeControl? timeControl;
  final int? minRating;
  final int? maxRating;
  final String? color;
  final String? result;
  final bool? isOnline;
  final int? yearFrom;
  final int? yearTo;

  bool get hasFilters =>
      playerId?.trim().isNotEmpty == true ||
      playerIds.any((value) => value.trim().isNotEmpty) ||
      playerFideIds.any((value) => value.trim().isNotEmpty) ||
      playerNames.any((value) => value.trim().isNotEmpty) ||
      opponentIds.any((value) => value.trim().isNotEmpty) ||
      opponentFideIds.any((value) => value.trim().isNotEmpty) ||
      opponentNames.any((value) => value.trim().isNotEmpty) ||
      timeControl != null ||
      minRating != null ||
      maxRating != null ||
      color != null ||
      result != null ||
      isOnline != null ||
      yearFrom != null ||
      yearTo != null;

  bool get hasMoveBucketFilters =>
      timeControl != null || color != null || isOnline != null;

  /// Value identity of these criteria, for memoizing results computed from
  /// them. Covers every field [matches] and the move walk read.
  String get cacheSignature {
    String list(List<String> values) =>
        '${values.length}:${values.join('\u0001')}';
    return <Object?>[
      playerId == null ? '-' : '+$playerId',
      list(playerIds),
      list(playerFideIds),
      list(playerNames),
      list(opponentIds),
      list(opponentFideIds),
      list(opponentNames),
      timeControl?.name,
      minRating,
      maxRating,
      color == null ? '-' : '+$color',
      result == null ? '-' : '+$result',
      isOnline,
      yearFrom,
      yearTo,
    ].join('\u0003');
  }

  bool matches(Map<String, dynamic> row) {
    final wantedColor = color?.trim().toLowerCase();
    final actualPlayerColor = _playerColorForCriteria(row, this);
    if (hasPlayerIdentityFilters) {
      if (actualPlayerColor == null) return false;
      if ((wantedColor == 'white' || wantedColor == 'black') &&
          actualPlayerColor != wantedColor) {
        return false;
      }
    }

    if (hasOpponentIdentityFilters) {
      if (actualPlayerColor == null) return false;
      final opponentColor = actualPlayerColor == 'white' ? 'black' : 'white';
      if (!_sideMatchesIdentity(
        row,
        opponentColor,
        ids: opponentIds,
        fideIds: opponentFideIds,
        names: opponentNames,
      )) {
        return false;
      }
    }

    if (timeControl != null &&
        !_timeControlMatches(row['timeControl'], timeControl!)) {
      return false;
    }

    final wantedResult = result?.trim().toUpperCase();
    if (wantedResult != null &&
        wantedResult.isNotEmpty &&
        _resultCode(row['result']) != wantedResult) {
      return false;
    }

    if (isOnline != null && _readBool(row['isOnline']) != isOnline) {
      return false;
    }

    final year = _yearForRow(row);
    if (yearFrom != null && (year == null || year < yearFrom!)) return false;
    if (yearTo != null && (year == null || year > yearTo!)) return false;

    final rating = _ratingForFilter(row, filters: this);
    if (minRating != null && (rating == null || rating < minRating!)) {
      return false;
    }
    if (maxRating != null && (rating == null || rating > maxRating!)) {
      return false;
    }

    return true;
  }

  bool get hasPlayerIdentityFilters {
    return playerId?.trim().isNotEmpty == true ||
        playerIds.any((value) => value.trim().isNotEmpty) ||
        playerFideIds.any((value) => value.trim().isNotEmpty) ||
        playerNames.any((value) => value.trim().isNotEmpty);
  }

  bool get hasOpponentIdentityFilters {
    return opponentIds.any((value) => value.trim().isNotEmpty) ||
        opponentFideIds.any((value) => value.trim().isNotEmpty) ||
        opponentNames.any((value) => value.trim().isNotEmpty);
  }
}

@immutable
class PlayerOpeningTreeGameRef {
  const PlayerOpeningTreeGameRef({
    required this.gameId,
    required this.fen,
    required this.ply,
  });

  final String gameId;
  final String fen;
  final int ply;
}

@immutable
class PlayerOpeningTreeGamesIndex {
  const PlayerOpeningTreeGamesIndex({
    required this.gamesByFen,
    required this.gameRowsById,
  });

  const PlayerOpeningTreeGamesIndex.empty()
    : gamesByFen = const <String, List<PlayerOpeningTreeGameRef>>{},
      gameRowsById = const <String, Map<String, dynamic>>{};

  final Map<String, List<PlayerOpeningTreeGameRef>> gamesByFen;
  final Map<String, Map<String, dynamic>> gameRowsById;

  int get gameCount => gameRowsById.length;
  int get positionCount => gamesByFen.length;
}

String _fenKey(String fen) => _fenKeyWithFieldLimit(fen, 4);

String _legacyFenKey(String fen) => _fenKeyWithFieldLimit(fen, 2);

String _fenKeyWithFieldLimit(String fen, int fieldLimit) {
  return fen
      .trim()
      .split(RegExp(r'\s+'))
      .where((field) => field.isNotEmpty)
      .take(fieldLimit)
      .join(' ');
}

T? _valueForFenKey<T>(Map<String, T> values, String key) {
  final exact = values[key];
  if (exact != null) return exact;
  final legacyKey = _legacyFenKey(key);
  if (legacyKey == key) return null;
  return values[legacyKey];
}

bool _matchesFenKey(String fen, String key) {
  final canonicalKey = _fenKey(fen);
  if (canonicalKey == key) return true;
  final keyFields = key.split(RegExp(r'\s+'));
  return keyFields.length == 2 && _legacyFenKey(canonicalKey) == key;
}

String playerOpeningTreeFenKey(String fen) => _fenKey(fen);

/// Builds the opening move tree directly from downloaded game rows.
///
/// This is the local batch path originally used by `feat/built-tree-v1`. It
/// remains compatible with the newer snapshot-backed index so callers can use
/// either source without changing the explorer UI.
Future<PlayerOpeningTreeIndex> buildPlayerOpeningTreeBatchAsync(
  List<Map<String, dynamic>> rows,
) {
  return compute(_buildPlayerOpeningTreeBatch, rows);
}

PlayerOpeningTreeIndex mergePlayerOpeningTreeIndexes(
  PlayerOpeningTreeIndex left,
  PlayerOpeningTreeIndex right,
) {
  if (left.positionCount == 0 && left.gameRowsById.isEmpty) return right;
  if (right.positionCount == 0 && right.gameRowsById.isEmpty) return left;

  final mergedMoves = Map<String, List<MoveAggregate>>.from(
    left.localMovesByFen,
  );
  for (final entry in right.localMovesByFen.entries) {
    final builders = <String, _MutableMoveAggregate>{};
    for (final move
        in left.localMovesByFen[entry.key] ?? const <MoveAggregate>[]) {
      builders
          .putIfAbsent(move.uci, () => _MutableMoveAggregate(move.uci))
          .addAggregate(move);
    }
    for (final move in entry.value) {
      builders
          .putIfAbsent(move.uci, () => _MutableMoveAggregate(move.uci))
          .addAggregate(move);
    }
    final moves =
        builders.values.map((builder) => builder.toAggregate()).toList()
          ..sort((a, b) => b.total.compareTo(a.total));
    mergedMoves[entry.key] = List<MoveAggregate>.unmodifiable(moves);
  }

  final mergedGames = mergePlayerOpeningGamesIndexes(
    left.toGamesIndex(),
    right.toGamesIndex(),
  );
  return PlayerOpeningTreeIndex(
    treeId: left.treeId ?? right.treeId ?? 'local-v1',
    playerId: left.playerId ?? right.playerId,
    maxPly: left.maxPly > right.maxPly ? left.maxPly : right.maxPly,
    rootNodeId: 0,
    generatedAt: DateTime.now().toUtc(),
    nodesById: const <int, PlayerOpeningTreeNode>{},
    nodesByFenKey: const <String, PlayerOpeningTreeNode>{},
    gamesByFen: mergedGames.gamesByFen,
    gameRowsById: mergedGames.gameRowsById,
    localMovesByFen: Map<String, List<MoveAggregate>>.unmodifiable(mergedMoves),
    persistedGameCount: mergedGames.gameCount,
  );
}

PlayerOpeningTreeIndex _buildPlayerOpeningTreeBatch(
  List<Map<String, dynamic>> rows,
) {
  final movesByFen = <String, Map<String, _MutableMoveAggregate>>{};
  final gamesByFen = <String, Map<String, PlayerOpeningTreeGameRef>>{};
  final gameRowsById = <String, Map<String, dynamic>>{};
  var maxPly = 0;

  for (final row in rows) {
    final pgn = _pgnForRow(row);
    if (pgn == null) continue;

    late final ChessGame game;
    try {
      game = ChessGame.fromPgn(row['id']?.toString() ?? 'game', pgn);
    } on Object {
      continue;
    }
    if (game.mainline.isEmpty) continue;

    final result = _resultForRow(row, game);
    final date = _dateForRow(row, game);
    final normalizedRow = _normalizedRow(row, game, date, result);
    final gameId = normalizedRow['id']?.toString().trim();
    if (gameId == null || gameId.isEmpty) continue;
    final line = <String>[
      for (final move in game.mainline) move.uci.trim().toLowerCase(),
    ].where((move) => move.isNotEmpty).toList(growable: false);
    if (line.length > maxPly) maxPly = line.length;
    gameRowsById[gameId] = _compactGameRow(<String, dynamic>{
      ...normalizedRow,
      'startingFen': game.startingFen,
    }, line);

    var previousFen =
        game.startingFen.trim().isEmpty ? Chess.initial.fen : game.startingFen;
    for (var ply = 0; ply < game.mainline.length; ply++) {
      final move = game.mainline[ply];
      final key = _fenKey(previousFen);
      final uci = move.uci.trim().toLowerCase();
      if (uci.isNotEmpty) {
        movesByFen
            .putIfAbsent(key, () => <String, _MutableMoveAggregate>{})
            .putIfAbsent(uci, () => _MutableMoveAggregate(uci))
            .addGame(result: result, gameId: gameId, date: date);
      }
      gamesByFen.putIfAbsent(
        key,
        () => <String, PlayerOpeningTreeGameRef>{},
      )[gameId] = PlayerOpeningTreeGameRef(
        gameId: gameId,
        fen: previousFen,
        ply: ply,
      );
      previousFen = move.fen;
    }

    final finalKey = _fenKey(previousFen);
    gamesByFen.putIfAbsent(
      finalKey,
      () => <String, PlayerOpeningTreeGameRef>{},
    )[gameId] = PlayerOpeningTreeGameRef(
      gameId: gameId,
      fen: previousFen,
      ply: line.length,
    );
  }

  final frozenMoves = <String, List<MoveAggregate>>{};
  for (final entry in movesByFen.entries) {
    final moves =
        entry.value.values.map((builder) => builder.toAggregate()).toList()
          ..sort((a, b) => b.total.compareTo(a.total));
    frozenMoves[entry.key] = List<MoveAggregate>.unmodifiable(moves);
  }
  final frozenGames = <String, List<PlayerOpeningTreeGameRef>>{};
  for (final entry in gamesByFen.entries) {
    frozenGames[entry.key] = List<PlayerOpeningTreeGameRef>.unmodifiable(
      entry.value.values,
    );
  }
  final frozenRows = <String, Map<String, dynamic>>{};
  for (final entry in gameRowsById.entries) {
    frozenRows[entry.key] = Map<String, dynamic>.unmodifiable(entry.value);
  }

  return PlayerOpeningTreeIndex(
    treeId: 'local-v1',
    playerId: null,
    maxPly: maxPly,
    rootNodeId: 0,
    generatedAt: DateTime.now().toUtc(),
    nodesById: const <int, PlayerOpeningTreeNode>{},
    nodesByFenKey: const <String, PlayerOpeningTreeNode>{},
    gamesByFen: Map<String, List<PlayerOpeningTreeGameRef>>.unmodifiable(
      frozenGames,
    ),
    gameRowsById: Map<String, Map<String, dynamic>>.unmodifiable(frozenRows),
    localMovesByFen: Map<String, List<MoveAggregate>>.unmodifiable(frozenMoves),
    persistedGameCount: frozenRows.length,
  );
}

Future<PlayerOpeningTreeGamesIndex> buildPlayerOpeningGamesIndexBatchAsync(
  List<Map<String, dynamic>> rows,
) {
  return compute(_buildPlayerOpeningGamesIndexBatch, rows);
}

PlayerOpeningTreeGamesIndex mergePlayerOpeningGamesIndexes(
  PlayerOpeningTreeGamesIndex left,
  PlayerOpeningTreeGamesIndex right,
) {
  if (left.gameRowsById.isEmpty) return right;
  if (right.gameRowsById.isEmpty) return left;

  final mergedRefs = Map<String, List<PlayerOpeningTreeGameRef>>.from(
    left.gamesByFen,
  );
  for (final entry in right.gamesByFen.entries) {
    final refs = <String, PlayerOpeningTreeGameRef>{
      for (final ref
          in left.gamesByFen[entry.key] ?? const <PlayerOpeningTreeGameRef>[])
        ref.gameId: ref,
      for (final ref in entry.value) ref.gameId: ref,
    };
    mergedRefs[entry.key] = List<PlayerOpeningTreeGameRef>.unmodifiable(
      refs.values,
    );
  }

  return PlayerOpeningTreeGamesIndex(
    gamesByFen: Map<String, List<PlayerOpeningTreeGameRef>>.unmodifiable(
      mergedRefs,
    ),
    gameRowsById: Map<String, Map<String, dynamic>>.unmodifiable(
      <String, Map<String, dynamic>>{
        ...left.gameRowsById,
        ...right.gameRowsById,
      },
    ),
  );
}

PlayerOpeningTreeGamesIndex _buildPlayerOpeningGamesIndexBatch(
  List<Map<String, dynamic>> rows,
) {
  final gamesByFen = <String, Map<String, PlayerOpeningTreeGameRef>>{};
  final gameRowsById = <String, Map<String, dynamic>>{};

  for (final row in rows) {
    final pgn = _pgnForRow(row);
    if (pgn == null) continue;

    late final ChessGame game;
    try {
      game = ChessGame.fromPgn(row['id']?.toString() ?? 'game', pgn);
    } catch (_) {
      continue;
    }
    if (game.mainline.isEmpty) continue;

    final result = _resultForRow(row, game);
    final date = _dateForRow(row, game);
    final normalizedRow = _normalizedRow(row, game, date, result);
    final gameId = normalizedRow['id']?.toString().trim();
    if (gameId == null || gameId.isEmpty) continue;
    final line = <String>[
      for (final move in game.mainline) move.uci.trim().toLowerCase(),
    ].where((m) => m.isNotEmpty).toList(growable: false);
    gameRowsById[gameId] = _compactGameRow(<String, dynamic>{
      ...normalizedRow,
      'startingFen': game.startingFen,
    }, line);

    var previousFen =
        game.startingFen.trim().isEmpty ? Chess.initial.fen : game.startingFen;
    for (var i = 0; i < game.mainline.length; i++) {
      final key = _fenKey(previousFen);
      gamesByFen.putIfAbsent(
        key,
        () => <String, PlayerOpeningTreeGameRef>{},
      )[gameId] = PlayerOpeningTreeGameRef(
        gameId: gameId,
        fen: previousFen,
        ply: i,
      );

      previousFen = game.mainline[i].fen;
    }

    final finalKey = _fenKey(previousFen);
    gamesByFen.putIfAbsent(
      finalKey,
      () => <String, PlayerOpeningTreeGameRef>{},
    )[gameId] = PlayerOpeningTreeGameRef(
      gameId: gameId,
      fen: previousFen,
      ply: line.length,
    );
  }

  final frozenGames = <String, List<PlayerOpeningTreeGameRef>>{};
  for (final entry in gamesByFen.entries) {
    frozenGames[entry.key] = List<PlayerOpeningTreeGameRef>.unmodifiable(
      entry.value.values,
    );
  }

  final frozenRows = <String, Map<String, dynamic>>{};
  for (final entry in gameRowsById.entries) {
    frozenRows[entry.key] = Map<String, dynamic>.unmodifiable(entry.value);
  }

  return PlayerOpeningTreeGamesIndex(
    gamesByFen: Map<String, List<PlayerOpeningTreeGameRef>>.unmodifiable(
      frozenGames,
    ),
    gameRowsById: Map<String, Map<String, dynamic>>.unmodifiable(frozenRows),
  );
}

class _MutableMoveAggregate {
  _MutableMoveAggregate(this.uci);

  final String uci;
  int white = 0;
  int black = 0;
  int draws = 0;
  final Set<String> gameIds = <String>{};
  DateTime? lastPlayed;

  int get total => white + black + draws;

  void addGame({
    required String result,
    required Object? gameId,
    DateTime? date,
  }) {
    switch (_normalizeResult(result)) {
      case '1-0':
        white += 1;
        break;
      case '0-1':
        black += 1;
        break;
      case '1/2-1/2':
        draws += 1;
        break;
      default:
        draws += 1;
    }
    final id = gameId?.toString().trim();
    if (id != null && id.isNotEmpty) gameIds.add(id);
    if (date != null && (lastPlayed == null || date.isAfter(lastPlayed!))) {
      lastPlayed = date;
    }
  }

  void addAggregate(MoveAggregate aggregate) {
    white += aggregate.white;
    black += aggregate.black;
    draws += aggregate.draws;
    final id = aggregate.gameId?.trim();
    if (id != null && id.isNotEmpty) gameIds.add(id);
    final date = aggregate.lastPlayed;
    if (date != null && (lastPlayed == null || date.isAfter(lastPlayed!))) {
      lastPlayed = date;
    }
  }

  MoveAggregate toAggregate() {
    return MoveAggregate(
      uci: uci,
      white: white,
      black: black,
      draws: draws,
      total: total,
      gameId: total == 1 && gameIds.length == 1 ? gameIds.first : null,
      lastPlayed: lastPlayed,
    );
  }
}

GamebaseSearchQueryResponse localPlayerTreeGamesResponse({
  required PlayerOpeningTreeIndex index,
  required String fen,
  required String? uci,
  PlayerOpeningTreeFilterCriteria filters =
      const PlayerOpeningTreeFilterCriteria(),
  required GamebaseSortField sortBy,
  required GamebaseSortDirection sortDirection,
  required int pageNumber,
  required int pageSize,
}) {
  final total = index.gamesCountForFen(fen, uci: uci, filters: filters);
  final rows = index.gamesForFen(
    fen,
    uci: uci,
    filters: filters,
    sortBy: sortBy,
    sortDirection: sortDirection,
    pageNumber: pageNumber,
    pageSize: pageSize,
  );
  return GamebaseSearchQueryResponse(
    status: 'success',
    data: rows,
    metadata: GamebasePaginationMetadata(
      pageNumber: pageNumber,
      pageSize: pageSize,
      totalCount: total,
      hasMoreValue: (pageNumber + 1) * pageSize < total,
    ),
  );
}

Map<String, String> _parseBucketKey(String key) {
  final bucket = <String, String>{};
  for (final part in key.split('|')) {
    final index = part.indexOf('=');
    if (index <= 0 || index == part.length - 1) continue;
    bucket[part.substring(0, index)] = part.substring(index + 1);
  }
  return bucket;
}

bool _bucketMatches(
  PlayerOpeningTreeFilterBucket bucket,
  PlayerOpeningTreeFilterCriteria f,
) {
  final color = f.color?.trim().toLowerCase();
  if (color != null && color.isNotEmpty && bucket.color != color) {
    return false;
  }

  final timeControl =
      f.timeControl == null
          ? null
          : _normalizeBucketTimeControl(f.timeControl!.name);
  if (timeControl != null && bucket.timeControl != timeControl) {
    return false;
  }

  if (f.isOnline != null && bucket.isOnline != f.isOnline) {
    return false;
  }

  return true;
}

String? _normalizeBucketColor(Object? value) {
  final raw = value?.toString().trim().toLowerCase();
  return switch (raw) {
    'w' || 'white' => 'white',
    'b' || 'black' => 'black',
    _ => raw == null || raw.isEmpty ? null : raw,
  };
}

String? _normalizeBucketTimeControl(Object? value) {
  final raw = value?.toString().trim().toLowerCase();
  return switch (raw) {
    'c' || 'classical' => 'classical',
    'r' || 'rapid' => 'rapid',
    'b' || 'blitz' => 'blitz',
    'bullet' => 'bullet',
    'ultrabullet' ||
    'ultra_bullet' ||
    'ultra-bullet' ||
    'ultra bullet' => 'ultrabullet',
    _ => raw == null || raw.isEmpty ? null : raw,
  };
}

bool? _parseBucketBool(Object? value) {
  final raw = value?.toString().trim().toLowerCase();
  return switch (raw) {
    '1' || 'true' => true,
    '0' || 'false' => false,
    _ => null,
  };
}

String? _pgnForRow(Map<String, dynamic> row) {
  final pgn = row['pgn']?.toString().trim();
  if (pgn != null && pgn.isNotEmpty && pgn.contains(RegExp(r'\d+\s*\.'))) {
    return pgn;
  }
  final data = row['data'];
  if (data is Map) {
    return buildPgnFromGamebaseData(Map<String, dynamic>.from(data));
  }
  return null;
}

Map<String, dynamic> _normalizedRow(
  Map<String, dynamic> row,
  ChessGame game,
  DateTime? date,
  String result,
) {
  String pick(String key, String fallback) {
    final raw = row[key]?.toString().trim();
    if (raw != null && raw.isNotEmpty) return raw;
    final md = game.metadata[key]?.toString().trim();
    if (md != null && md.isNotEmpty) return md;
    return fallback;
  }

  int pickInt(String key) {
    final parsed = _readInt(row[key]);
    if (parsed > 0) return parsed;
    return _readInt(game.metadata[key]);
  }

  final id = row['id']?.toString().trim();
  return <String, dynamic>{
    ...row,
    'id': id == null || id.isEmpty ? game.gameId : id,
    'whitePlayerId':
        row['whitePlayerId'] ?? row['white_player_id'] ?? row['whiteId'],
    'blackPlayerId':
        row['blackPlayerId'] ?? row['black_player_id'] ?? row['blackId'],
    'white': pick('white', pick('White', 'White')),
    'black': pick('black', pick('Black', 'Black')),
    'whiteTitle': pick('whiteTitle', pick('WhiteTitle', '')),
    'blackTitle': pick('blackTitle', pick('BlackTitle', '')),
    'whiteFed': pick('whiteFed', pick('WhiteFed', '')),
    'blackFed': pick('blackFed', pick('BlackFed', '')),
    'whiteElo': pickInt('whiteElo') > 0 ? pickInt('whiteElo') : null,
    'blackElo': pickInt('blackElo') > 0 ? pickInt('blackElo') : null,
    'whiteFideId': row['whiteFideId'] ?? game.metadata['WhiteFideId'],
    'blackFideId': row['blackFideId'] ?? game.metadata['BlackFideId'],
    'result': result,
    'date': date?.toIso8601String() ?? row['date']?.toString(),
    'timeControl':
        row['timeControl'] ??
        row['time_control'] ??
        row['timeControlType'] ??
        game.metadata['TimeControl'],
    'isOnline':
        row['isOnline'] ??
        row['is_online'] ??
        row['online'] ??
        _inferOnlineFromRow(row, game),
    'eco': pick('eco', pick('ECO', '')),
    'opening': pick('opening', pick('Opening', '')),
    'variation': pick('variation', pick('Variation', '')),
    'broadcastName':
        row['broadcastName'] ??
        row['broadcast_name'] ??
        row['groupBroadcastName'] ??
        row['group_broadcast_name'],
    'broadcast_name':
        row['broadcast_name'] ??
        row['broadcastName'] ??
        row['group_broadcast_name'] ??
        row['groupBroadcastName'],
    'event': pick('event', pick('Event', 'Gamebase')),
    'site': pick('site', pick('Site', '')),
    'pgn': row['pgn'] ?? _pgnForRow(row),
  };
}

Map<String, dynamic> _compactGameRow(
  Map<String, dynamic> row,
  List<String> line,
) {
  final compact = <String, dynamic>{
    'id': row['id'],
    'whitePlayerId': row['whitePlayerId'],
    'blackPlayerId': row['blackPlayerId'],
    'white': row['white'],
    'black': row['black'],
    'whiteTitle': row['whiteTitle'],
    'blackTitle': row['blackTitle'],
    'whiteFed': row['whiteFed'],
    'blackFed': row['blackFed'],
    'whiteElo': row['whiteElo'],
    'blackElo': row['blackElo'],
    'whiteFideId': row['whiteFideId'],
    'blackFideId': row['blackFideId'],
    'result': row['result'],
    'date': row['date'],
    'timeControl': row['timeControl'],
    'isOnline': row['isOnline'],
    'eco': row['eco'],
    'opening': row['opening'],
    'variation': row['variation'],
    'broadcastName': row['broadcastName'],
    'broadcast_name': row['broadcast_name'],
    'groupBroadcastName': row['groupBroadcastName'],
    'group_broadcast_name': row['group_broadcast_name'],
    'event': row['event'],
    'site': row['site'],
    'sourcePath': row['sourcePath'],
    'sourceRelativePath': row['sourceRelativePath'],
    'fileName': row['fileName'],
    'indexInFile': row['indexInFile'],
    'fileGameCount': row['fileGameCount'],
    'startingFen': row['startingFen'],
    'pgn': row['pgn'],
    'pgnHash': row['pgnHash'],
    'headers': row['headers'],
    'metadata': row['metadata'],
    'line': List<String>.unmodifiable(line),
  };
  compact.removeWhere((_, value) => value == null);
  return compact;
}

String _resultForRow(Map<String, dynamic> row, ChessGame game) {
  final raw = row['result']?.toString().trim();
  if (raw != null && raw.isNotEmpty) return _normalizeResult(raw);
  final md = game.metadata['Result']?.toString().trim();
  if (md != null && md.isNotEmpty) return _normalizeResult(md);
  return '*';
}

String _normalizeResult(String raw) {
  switch (raw.replaceAll('½', '1/2').trim()) {
    case 'W':
    case '1-0':
      return '1-0';
    case 'B':
    case '0-1':
      return '0-1';
    case 'D':
    case '1/2-1/2':
      return '1/2-1/2';
    default:
      return '*';
  }
}

DateTime? _dateForRow(Map<String, dynamic> row, ChessGame game) {
  final direct = DateTime.tryParse(row['date']?.toString() ?? '');
  if (direct != null) return direct;
  final pgnDate = game.metadata['Date']?.toString().trim();
  if (pgnDate == null || pgnDate.isEmpty) return null;
  return DateTime.tryParse(pgnDate.replaceAll('.', '-'));
}

List<String> _lineForRow(Map<String, dynamic> row) {
  final raw = row['line'];
  if (raw is List) {
    final line = raw
        .map((m) => m.toString().trim().toLowerCase())
        .where((m) => m.isNotEmpty)
        .toList(growable: false);
    if (line.isNotEmpty) return line;
  }
  final pgn = _pgnForRow(row);
  if (pgn == null) return const <String>[];
  try {
    final game = ChessGame.fromPgn(row['id']?.toString() ?? 'cached-game', pgn);
    return <String>[
      for (final move in game.mainline) move.uci.trim().toLowerCase(),
    ].where((move) => move.isNotEmpty).toList(growable: false);
  } on Object {
    return const <String>[];
  }
}

String? _canonicalDateForRow(Map<String, dynamic> row) {
  String? readDate(Object? value) {
    final raw = value?.toString().trim();
    if (raw == null || raw.isEmpty || raw == '?') return null;
    final parsed =
        DateTime.tryParse(raw) ?? DateTime.tryParse(raw.replaceAll('.', '-'));
    return parsed?.toIso8601String();
  }

  final direct = readDate(row['date']);
  if (direct != null) return direct;
  for (final containerKey in const ['headers', 'metadata']) {
    final container = row[containerKey];
    if (container is Map) {
      final fromMetadata = readDate(container['Date'] ?? container['date']);
      if (fromMetadata != null) return fromMetadata;
    }
  }
  final pgn = _pgnForRow(row);
  if (pgn == null) return null;
  try {
    final game = ChessGame.fromPgn(row['id']?.toString() ?? 'cached-game', pgn);
    return readDate(game.metadata['Date']);
  } on Object {
    return null;
  }
}

List<String> _continuationForRef(
  Map<String, dynamic> row,
  PlayerOpeningTreeGameRef ref,
) {
  final line = _lineForRow(row);
  if (ref.ply >= line.length) return const <String>[];
  return List<String>.unmodifiable(line.sublist(ref.ply));
}

String? _nextUciForRef(Map<String, dynamic> row, PlayerOpeningTreeGameRef ref) {
  final line = _lineForRow(row);
  if (ref.ply < 0 || ref.ply >= line.length) return null;
  return line[ref.ply];
}

PlayerOpeningTreeGameRef? _replayRowForFenKey({
  required String gameId,
  required Map<String, dynamic> row,
  required String fenKey,
}) {
  final line = _lineForRow(row);
  final startingFen = _startingFenForRow(row);
  Position position;
  try {
    position = Chess.fromSetup(
      Setup.parseFen(startingFen),
      ignoreImpossibleCheck: true,
    );
  } on Object {
    return null;
  }

  PlayerOpeningTreeGameRef? latest;
  for (var ply = 0; ply <= line.length; ply++) {
    final currentFen = position.fen;
    if (_matchesFenKey(currentFen, fenKey)) {
      latest = PlayerOpeningTreeGameRef(
        gameId: gameId,
        fen: currentFen,
        ply: ply,
      );
    }
    if (ply == line.length) break;

    try {
      position = position.play(NormalMove.fromUci(line[ply]));
    } on Object {
      break;
    }
  }
  return latest;
}

String _startingFenForRow(Map<String, dynamic> row) {
  final startingFen = row['startingFen']?.toString().trim();
  if (startingFen != null && startingFen.isNotEmpty) return startingFen;
  final fen = row['fen']?.toString().trim();
  if (fen != null && fen.isNotEmpty) return fen;
  return Chess.initial.fen;
}

String? _playerColorForRow(Map<String, dynamic> row, String playerId) {
  final normalized = playerId.trim().toLowerCase();
  if (normalized.isEmpty) return null;
  final whiteId = row['whitePlayerId']?.toString().trim().toLowerCase();
  if (whiteId == normalized) return 'white';
  final blackId = row['blackPlayerId']?.toString().trim().toLowerCase();
  if (blackId == normalized) return 'black';
  return null;
}

bool _timeControlMatches(Object? rawValue, TimeControl wanted) {
  final category = classifyTimeControlCategory(rawValue);
  return category == wanted.name.toLowerCase();
}

String _resultCode(Object? value) {
  switch (_normalizeResult(value?.toString() ?? '*')) {
    case '1-0':
      return 'W';
    case '0-1':
      return 'B';
    case '1/2-1/2':
      return 'D';
    default:
      return '';
  }
}

int? _yearForRow(Map<String, dynamic> row) {
  final date = DateTime.tryParse(row['date']?.toString() ?? '');
  if (date != null) return date.year;
  final raw = row['year']?.toString().trim();
  if (raw == null || raw.isEmpty) return null;
  return int.tryParse(raw.length >= 4 ? raw.substring(0, 4) : raw);
}

int? _ratingForFilter(
  Map<String, dynamic> row, {
  required PlayerOpeningTreeFilterCriteria filters,
}) {
  final wantedColor = filters.color?.trim().toLowerCase();
  if (wantedColor == 'white') {
    final rating = _readInt(row['whiteElo']);
    return rating > 0 ? rating : null;
  }
  if (wantedColor == 'black') {
    final rating = _readInt(row['blackElo']);
    return rating > 0 ? rating : null;
  }

  final playerColor = _playerColorForCriteria(row, filters);
  if (playerColor == 'white') {
    final rating = _readInt(row['whiteElo']);
    return rating > 0 ? rating : null;
  }
  if (playerColor == 'black') {
    final rating = _readInt(row['blackElo']);
    return rating > 0 ? rating : null;
  }

  final white = _readInt(row['whiteElo']);
  final black = _readInt(row['blackElo']);
  if (white <= 0 && black <= 0) return null;
  if (white <= 0) return black;
  if (black <= 0) return white;
  return ((white + black) / 2).round();
}

bool? _readBool(Object? value) {
  if (value is bool) return value;
  final raw = value?.toString().trim().toLowerCase();
  if (raw == null || raw.isEmpty) return null;
  if (raw == 'true' || raw == '1' || raw == 'yes' || raw == 'online') {
    return true;
  }
  if (raw == 'false' || raw == '0' || raw == 'no' || raw == 'otb') {
    return false;
  }
  return null;
}

bool _inferOnlineFromRow(Map<String, dynamic> row, ChessGame game) {
  final haystack =
      <String>[
        row['site']?.toString() ?? '',
        row['event']?.toString() ?? '',
        row['sourcePath']?.toString() ?? '',
        row['fileName']?.toString() ?? '',
        game.metadata['Site']?.toString() ?? '',
        game.metadata['Event']?.toString() ?? '',
      ].join(' ').toLowerCase();
  return haystack.contains('lichess') ||
      haystack.contains('chess.com') ||
      haystack.contains('chess24') ||
      haystack.contains('playchess') ||
      haystack.contains('fics') ||
      haystack.contains('internet chess club') ||
      haystack.contains('chessclub.com') ||
      haystack.contains('tornelo') ||
      haystack.contains('online');
}

String? _playerColorForCriteria(
  Map<String, dynamic> row,
  PlayerOpeningTreeFilterCriteria filters,
) {
  for (final id in _normalizedFilterValues([
    filters.playerId,
    ...filters.playerIds,
  ])) {
    final color = _playerColorForRow(row, id);
    if (color != null) return color;
  }

  for (final fideId in _normalizedFilterValues(filters.playerFideIds)) {
    final white = row['whiteFideId']?.toString().trim().toLowerCase();
    if (white == fideId) return 'white';
    final black = row['blackFideId']?.toString().trim().toLowerCase();
    if (black == fideId) return 'black';
  }

  final wantedFideIds = _normalizedFilterValues(filters.playerFideIds);
  for (final name in _normalizedPlayerNames(filters.playerNames)) {
    final white = _normalizePlayerName(row['white']?.toString());
    if (white == name &&
        _allowsNameFallback(row['whiteFideId'], wantedFideIds)) {
      return 'white';
    }
    final black = _normalizePlayerName(row['black']?.toString());
    if (black == name &&
        _allowsNameFallback(row['blackFideId'], wantedFideIds)) {
      return 'black';
    }
  }

  return null;
}

bool _sideMatchesIdentity(
  Map<String, dynamic> row,
  String side, {
  required List<String> ids,
  required List<String> fideIds,
  required List<String> names,
}) {
  final normalizedSide = side == 'black' ? 'black' : 'white';
  final playerId =
      row['${normalizedSide}PlayerId']?.toString().trim().toLowerCase();
  if (playerId != null && _normalizedFilterValues(ids).contains(playerId)) {
    return true;
  }
  final fideId =
      row['${normalizedSide}FideId']?.toString().trim().toLowerCase();
  if (fideId != null && _normalizedFilterValues(fideIds).contains(fideId)) {
    return true;
  }
  if (!_allowsNameFallback(
    row['${normalizedSide}FideId'],
    _normalizedFilterValues(fideIds),
  )) {
    return false;
  }
  final name = _normalizePlayerName(row[normalizedSide]?.toString());
  return name != null && _normalizedPlayerNames(names).contains(name);
}

bool _allowsNameFallback(Object? sideFideId, Set<String> wantedFideIds) {
  final actual = sideFideId?.toString().trim().toLowerCase() ?? '';
  return wantedFideIds.isEmpty ||
      actual.isEmpty ||
      wantedFideIds.contains(actual);
}

Set<String> _normalizedFilterValues(Iterable<Object?> values) {
  return {
    for (final value in values)
      if (value?.toString().trim().isNotEmpty == true)
        value!.toString().trim().toLowerCase(),
  };
}

Set<String> _normalizedPlayerNames(Iterable<Object?> values) {
  return {
    for (final value in values)
      if (_normalizePlayerName(value?.toString()) case final normalized?)
        normalized,
  };
}

String? _normalizePlayerName(String? value) {
  final key = playerIdentityNameKey(value);
  return key.isEmpty ? null : key;
}

int _readInt(Object? value) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  return int.tryParse(value?.toString() ?? '') ?? 0;
}
