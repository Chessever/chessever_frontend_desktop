import 'dart:convert';
import 'package:chessever/desktop/auth/desktop_access_providers.dart'
    show verifiedCollectionPassProvider;
import 'dart:io' show HttpClient;

import 'package:chessever/repository/gamebase/miniatures/miniature_players.dart';
import 'package:chessever/repository/lichess/cloud_eval/cloud_eval.dart';
import 'package:dio/dio.dart';
import 'package:dio/io.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:dart_mappable/dart_mappable.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:chessever/screens/gamebase/models/models.dart';
import 'package:chessever/repository/gamebase/search/gamebase_search_models.dart';
import 'package:chessever/repository/gamebase/search/gamebase_search_models_extra.dart';
import 'package:chessever/repository/gamebase/memorial_player.dart';
import 'package:chessever/repository/gamebase/memorial_player_local_search.dart';
import 'package:chessever/repository/gamebase/collections/collection_search_query.dart';
import 'package:chessever/repository/gamebase/collections/collections_models.dart';
import 'package:chessever/repository/gamebase/collections/collection_offers_channel.dart';

import 'explorer_query.dart';

part 'gamebase_repository.mapper.dart';

@MappableClass()
class GamebaseResponse with GamebaseResponseMappable {
  const GamebaseResponse({required this.status, required this.data});

  final String status;
  final GamebaseData data;

  static const fromJson = GamebaseResponseMapper.fromJson;
}

@MappableClass()
class GamebaseData with GamebaseDataMappable {
  const GamebaseData({required this.moves});

  final List<MoveAggregate> moves;

  static const fromJson = GamebaseDataMapper.fromJson;
}

class GamebasePlayerPgnExport {
  const GamebasePlayerPgnExport({
    required this.pgn,
    required this.gameCount,
    this.cacheStatus,
    this.snapshotStatus,
    this.filterVersion,
    this.body,
    this.etag,
    this.gameCountKnown = true,
  });

  /// The whole PGN, or empty when [body] streams it.
  final String pgn;
  final int gameCount;
  final String? cacheStatus;
  final String? snapshotStatus;
  final String? filterVersion;

  /// With `stream: true`: the response body as it arrives. The headers
  /// (count, ETag, snapshot) are read before its first byte.
  final Stream<List<int>>? body;
  final String? etag;

  /// Whether `X-Game-Count` was sent.
  final bool gameCountKnown;
}

Stream<List<int>> _responseBodyStream(Object? data) {
  if (data is ResponseBody) return data.stream;
  if (data is List<int>) return Stream<List<int>>.value(data);
  if (data is String) return Stream<List<int>>.value(utf8.encode(data));
  return const Stream<List<int>>.empty();
}

Future<String> _readResponseText(Object? data) async {
  if (data is String) return data;
  final bytes = <int>[];
  await for (final chunk in _responseBodyStream(data)) {
    bytes.addAll(chunk);
  }
  return utf8.decode(bytes, allowMalformed: true);
}

typedef _WarmProgress =
    ({
      bool reported,
      int? preparedGameCount,
      int? expectedGameCount,
      bool expectedIsEstimate,
      int? monthsDone,
      int? monthsTotal,
      int? queueAhead,
      int? accountCreatedAtMs,
    });

const _WarmProgress _noWarmProgress = (
  reported: false,
  preparedGameCount: null,
  expectedGameCount: null,
  expectedIsEstimate: false,
  monthsDone: null,
  monthsTotal: null,
  queueAhead: null,
  accountCreatedAtMs: null,
);

/// The 202 body while the server prepares a snapshot. `progress: null`
/// means the warm job has not reported yet (still queued). `monthsDone`,
/// `monthsTotal` and `queueAhead` are additive server fields, read when
/// present (hub import-progress contract, section 8).
_WarmProgress _parseExternalPlayerPgnWarmProgress(String? body) {
  try {
    final decoded = jsonDecode(body ?? '');
    if (decoded is! Map<String, dynamic>) return _noWarmProgress;
    int? nonNegativeInt(Object? value) {
      return value is int && value >= 0 ? value : null;
    }

    // Top level, beside `progress`: 0 is running, null unknown.
    final queueAhead = nonNegativeInt(decoded['queueAhead']);
    final progress = decoded['progress'];
    if (progress is! Map<String, dynamic>) {
      return (
        reported: false,
        preparedGameCount: null,
        expectedGameCount: null,
        expectedIsEstimate: false,
        monthsDone: null,
        monthsTotal: null,
        queueAhead: queueAhead,
        accountCreatedAtMs: null,
      );
    }
    return (
      reported: true,
      preparedGameCount: nonNegativeInt(progress['preparedGameCount']),
      expectedGameCount: nonNegativeInt(progress['expectedGameCount']),
      expectedIsEstimate: progress['expectedGameCountKind'] == 'about',
      monthsDone: nonNegativeInt(progress['monthsDone']),
      monthsTotal: nonNegativeInt(progress['monthsTotal']),
      queueAhead: queueAhead,
      accountCreatedAtMs: nonNegativeInt(progress['accountCreatedAtMs']),
    );
  } on FormatException {
    return _noWarmProgress;
  }
}

class GamebaseExternalPlayerPgnPreparingException implements Exception {
  const GamebaseExternalPlayerPgnPreparingException({
    required this.retryAfter,
    this.preparedGameCount,
    this.expectedGameCount,
    this.progressReported = true,
    this.expectedGameCountIsEstimate = false,
    this.monthsDone,
    this.monthsTotal,
    this.queueAhead,
    this.accountCreatedAtMs,
  });

  final Duration retryAfter;
  final int? preparedGameCount;
  final int? expectedGameCount;

  /// False for a 202 with `progress: null`: the job waits in the queue.
  final bool progressReported;

  /// `expectedGameCountKind: "about"`: the count is the provider's listing.
  final bool expectedGameCountIsEstimate;
  final int? monthsDone;
  final int? monthsTotal;

  /// Warm jobs ahead of this one (0: running; null: unknown).
  final int? queueAhead;
  final int? accountCreatedAtMs;

  @override
  String toString() => 'External player PGN cache is being prepared.';
}

enum GamebaseExternalPlayerSource {
  lichess,
  chesscom;

  String get apiPathSegment {
    return switch (this) {
      GamebaseExternalPlayerSource.lichess => 'lichess',
      GamebaseExternalPlayerSource.chesscom => 'chesscom',
    };
  }

  String get label {
    return switch (this) {
      GamebaseExternalPlayerSource.lichess => 'Lichess',
      GamebaseExternalPlayerSource.chesscom => 'Chess.com',
    };
  }
}

enum MiniatureGamesWindow {
  today,
  week,
  all;

  String get apiValue => name;

  String get label {
    return switch (this) {
      MiniatureGamesWindow.today => 'Today',
      MiniatureGamesWindow.week => 'Last 7 days',
      MiniatureGamesWindow.all => 'All time',
    };
  }
}

enum MiniatureGamesSort {
  rating,
  moves,
  recent;

  String get apiValue => name;

  String get label {
    return switch (this) {
      MiniatureGamesSort.rating => 'Rating',
      MiniatureGamesSort.moves => 'Move count',
      MiniatureGamesSort.recent => 'Recent',
    };
  }
}

enum MiniatureGamesSortOrder {
  asc,
  desc;

  String get apiValue => name;

  String get label {
    return switch (this) {
      MiniatureGamesSortOrder.asc => 'Ascending',
      MiniatureGamesSortOrder.desc => 'Descending',
    };
  }
}

enum MiniatureGameResult {
  whiteWins,
  blackWins;

  String get apiValue {
    return switch (this) {
      MiniatureGameResult.whiteWins => 'W',
      MiniatureGameResult.blackWins => 'B',
    };
  }

  String get label {
    return switch (this) {
      MiniatureGameResult.whiteWins => 'White wins',
      MiniatureGameResult.blackWins => 'Black wins',
    };
  }
}

enum MiniatureGameTimeControl {
  classical,
  rapid,
  blitz;

  String get apiValue => name.toUpperCase();

  String get label {
    return switch (this) {
      MiniatureGameTimeControl.classical => 'Classical',
      MiniatureGameTimeControl.rapid => 'Rapid',
      MiniatureGameTimeControl.blitz => 'Blitz',
    };
  }
}

class MiniatureGamesFilter {
  const MiniatureGamesFilter({
    this.window = MiniatureGamesWindow.all,
    this.sort = MiniatureGamesSort.recent,
    this.order = MiniatureGamesSortOrder.desc,
    this.search,
    this.results = const <MiniatureGameResult>{},
    this.eco,
    this.opening,
    this.variation,
    this.ecoCategories = const <String>{},
    this.timeControls = const <MiniatureGameTimeControl>{},
    this.isOnline,
    this.minRating,
    this.maxRating,
    this.minMoves,
    this.maxMoves,
    this.dateFrom,
    this.dateTo,
    this.player,
    this.playerId,
  });

  final MiniatureGamesWindow window;
  final MiniatureGamesSort sort;
  final MiniatureGamesSortOrder order;
  final String? search;
  final Set<MiniatureGameResult> results;
  final String? eco;
  final String? opening;
  final String? variation;
  final Set<String> ecoCategories;
  final Set<MiniatureGameTimeControl> timeControls;
  final bool? isOnline;
  final int? minRating;
  final int? maxRating;
  final int? minMoves;
  final int? maxMoves;
  final String? dateFrom;
  final String? dateTo;
  final String? player;

  /// Gamebase player uuid scoping the list to one player's miniatures (the
  /// Players scorecard). A scope, not a user filter: not counted as active.
  final String? playerId;

  static const defaultFilter = MiniatureGamesFilter();

  bool get hasActiveFilters => activeFilterCount > 0;

  int get activeFilterCount {
    var count = 0;
    if (window != MiniatureGamesWindow.all) count += 1;
    if (results.isNotEmpty) count += 1;
    if (_cleanCsv(eco) != null) count += 1;
    if (_cleanText(opening) != null) count += 1;
    if (_cleanText(variation) != null) count += 1;
    if (ecoCategories.isNotEmpty) count += 1;
    if (timeControls.isNotEmpty) count += 1;
    if (isOnline != null) count += 1;
    if (minRating != null || maxRating != null) count += 1;
    if (minMoves != null || maxMoves != null) count += 1;
    if (_cleanDate(dateFrom) != null || _cleanDate(dateTo) != null) count += 1;
    if (_cleanText(player) != null) count += 1;
    return count;
  }

  MiniatureGamesFilter copyWith({
    MiniatureGamesWindow? window,
    MiniatureGamesSort? sort,
    MiniatureGamesSortOrder? order,
    String? search,
    bool clearSearch = false,
    Set<MiniatureGameResult>? results,
    String? eco,
    bool clearEco = false,
    String? opening,
    bool clearOpening = false,
    String? variation,
    bool clearVariation = false,
    Set<String>? ecoCategories,
    Set<MiniatureGameTimeControl>? timeControls,
    bool? isOnline,
    bool clearOnline = false,
    int? minRating,
    int? maxRating,
    bool clearRating = false,
    int? minMoves,
    int? maxMoves,
    bool clearMoves = false,
    String? dateFrom,
    String? dateTo,
    bool clearDates = false,
    String? player,
    bool clearPlayer = false,
    String? playerId,
    bool clearPlayerId = false,
  }) {
    return MiniatureGamesFilter(
      window: window ?? this.window,
      sort: sort ?? this.sort,
      order: order ?? this.order,
      search: clearSearch ? null : (search ?? this.search),
      results: results ?? this.results,
      eco: clearEco ? null : (eco ?? this.eco),
      opening: clearOpening ? null : (opening ?? this.opening),
      variation: clearVariation ? null : (variation ?? this.variation),
      ecoCategories: ecoCategories ?? this.ecoCategories,
      timeControls: timeControls ?? this.timeControls,
      isOnline: clearOnline ? null : (isOnline ?? this.isOnline),
      minRating: clearRating ? null : (minRating ?? this.minRating),
      maxRating: clearRating ? null : (maxRating ?? this.maxRating),
      minMoves: clearMoves ? null : (minMoves ?? this.minMoves),
      maxMoves: clearMoves ? null : (maxMoves ?? this.maxMoves),
      dateFrom: clearDates ? null : (dateFrom ?? this.dateFrom),
      dateTo: clearDates ? null : (dateTo ?? this.dateTo),
      player: clearPlayer ? null : (player ?? this.player),
      playerId: clearPlayerId ? null : (playerId ?? this.playerId),
    );
  }

  Map<String, dynamic> queryParameters({
    required int limit,
    required int offset,
  }) {
    final query = <String, dynamic>{
      'window': window.apiValue,
      'sort': sort.apiValue,
      'order': order.apiValue,
      'limit': limit,
      'offset': offset,
    };

    final normalizedSearch = _cleanText(search);
    if (normalizedSearch != null) query['q'] = normalizedSearch;
    if (results.isNotEmpty) {
      query['result'] = results.map((result) => result.apiValue).join(',');
    }
    final normalizedEco = _cleanCsv(eco);
    if (normalizedEco != null) query['eco'] = normalizedEco;
    final normalizedOpening = _cleanText(opening);
    if (normalizedOpening != null) query['opening'] = normalizedOpening;
    final normalizedVariation = _cleanText(variation);
    if (normalizedVariation != null) query['variation'] = normalizedVariation;
    if (ecoCategories.isNotEmpty) {
      query['ecoCategory'] = ecoCategories
          .map((c) => c.toUpperCase())
          .join(',');
    }
    if (timeControls.isNotEmpty) {
      query['timeControl'] = timeControls
          .map((control) => control.apiValue)
          .join(',');
    }
    if (isOnline != null) query['isOnline'] = isOnline;
    if (minRating != null) query['minRating'] = minRating;
    if (maxRating != null) query['maxRating'] = maxRating;
    if (minMoves != null) query['minMoves'] = minMoves;
    if (maxMoves != null) query['maxMoves'] = maxMoves;
    final (:from, :to) = _cleanDateRange(dateFrom: dateFrom, dateTo: dateTo);
    if (from != null) query['dateFrom'] = from;
    if (to != null) query['dateTo'] = to;
    final normalizedPlayer = _cleanText(player);
    if (normalizedPlayer != null) query['player'] = normalizedPlayer;
    final normalizedPlayerId = _cleanText(playerId);
    if (normalizedPlayerId != null) query['playerId'] = normalizedPlayerId;

    return query;
  }

  static String? _cleanText(String? value) {
    final trimmed = value?.trim();
    return trimmed == null || trimmed.isEmpty ? null : trimmed;
  }

  static String? _cleanCsv(String? value) {
    final parts =
        value
            ?.split(',')
            .map((part) => part.trim())
            .where((part) => part.isNotEmpty)
            .toList(growable: false) ??
        const <String>[];
    return parts.isEmpty ? null : parts.join(',');
  }

  static String? _cleanDate(String? value) {
    final trimmed = _cleanText(value);
    if (trimmed == null) return null;
    return RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(trimmed) ? trimmed : null;
  }

  static ({String? from, String? to}) _cleanDateRange({
    required String? dateFrom,
    required String? dateTo,
  }) {
    final from = _cleanDate(dateFrom);
    final to = _cleanDate(dateTo);
    if (from != null && to != null && from.compareTo(to) > 0) {
      return (from: to, to: from);
    }
    return (from: from, to: to);
  }
}

class GamebaseMiniaturesPage {
  const GamebaseMiniaturesPage({
    required this.items,
    required this.total,
    required this.limit,
    required this.offset,
  });

  final List<GamebaseMiniature> items;
  final int total;
  final int limit;
  final int offset;

  factory GamebaseMiniaturesPage.fromJson(Map<String, dynamic> json) {
    final data = Map<String, dynamic>.from(json['data'] as Map? ?? const {});
    return GamebaseMiniaturesPage(
      items:
          (data['items'] as List?)
              ?.whereType<Map>()
              .map(
                (item) =>
                    GamebaseMiniature.fromJson(Map<String, dynamic>.from(item)),
              )
              .toList(growable: false) ??
          const <GamebaseMiniature>[],
      total: _readInt(data['total']),
      limit: _readInt(data['limit']),
      offset: _readInt(data['offset']),
    );
  }
}

class GamebaseMiniature {
  const GamebaseMiniature({
    required this.gameId,
    this.avgRating,
    required this.plyCount,
    required this.finalMoveNumber,
    required this.result,
    required this.timeControl,
    required this.isOnline,
    this.date,
    this.event,
    this.eco,
    this.ecoCategory,
    this.opening,
    this.variation,
    this.whiteName,
    this.blackName,
    this.whiteElo,
    this.blackElo,
    this.whitePlayerId,
    this.blackPlayerId,
    this.whiteFed,
    this.blackFed,
  });

  final String gameId;
  final int? avgRating;
  final int plyCount;
  final int finalMoveNumber;
  final String result;
  final String timeControl;
  final bool isOnline;
  final DateTime? date;
  final String? event;
  final String? eco;
  final String? ecoCategory;
  final String? opening;
  final String? variation;
  final String? whiteName;
  final String? blackName;
  final int? whiteElo;
  final int? blackElo;
  final String? whitePlayerId;
  final String? blackPlayerId;
  final String? whiteFed;
  final String? blackFed;

  factory GamebaseMiniature.fromJson(Map<String, dynamic> json) {
    return GamebaseMiniature(
      gameId: _readString(json['gameId']),
      avgRating: _readNullableInt(json['avgRating']),
      plyCount: _readInt(json['plyCount']),
      finalMoveNumber: _readInt(json['finalMoveNumber']),
      result: _readString(json['result']),
      timeControl: _readString(json['timeControl']),
      isOnline: _readBool(json['isOnline']),
      date: _readDate(json['date']),
      event: _readNullableString(json['event']),
      eco: _readNullableString(json['eco']),
      ecoCategory: _readNullableString(json['ecoCategory']),
      opening: _readNullableString(json['opening']),
      variation: _readNullableString(json['variation']),
      whiteName: _readNullableString(json['whiteName']),
      blackName: _readNullableString(json['blackName']),
      whiteElo: _readNullableInt(json['whiteElo']),
      blackElo: _readNullableInt(json['blackElo']),
      whitePlayerId: _readNullableString(json['whitePlayerId']),
      blackPlayerId: _readNullableString(json['blackPlayerId']),
      whiteFed: _readNullableString(json['whiteFed']),
      blackFed: _readNullableString(json['blackFed']),
    );
  }
}

String _readString(Object? value) => value?.toString().trim() ?? '';

String? _readNullableString(Object? value) {
  final trimmed = _readString(value);
  return trimmed.isEmpty ? null : trimmed;
}

int _readInt(Object? value) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  return int.tryParse(value?.toString() ?? '') ?? 0;
}

int? _readNullableInt(Object? value) {
  final parsed = _readInt(value);
  return parsed == 0 && value == null ? null : parsed;
}

bool _readBool(Object? value) {
  if (value is bool) return value;
  final normalized = value?.toString().trim().toLowerCase();
  return normalized == 'true' || normalized == '1';
}

DateTime? _readDate(Object? value) {
  final raw = _readNullableString(value);
  return raw == null ? null : DateTime.tryParse(raw);
}

/// Shared Opening Explorer filter slice.
///
/// Sibling keys are AND-combined by `/api/game-position/*`. Nulls are omitted
/// so a missing axis does not appear in the request.
@visibleForTesting
Map<String, dynamic> buildGamebaseExplorerFilterFields({
  TimeControl? timeControl,
  String? playerId,
  int? minRating,
  int? maxRating,
  String? color,
  String? result,
  int? yearFrom,
  int? yearTo,
  bool? isOnline,
  bool trimPlayerId = false,
}) {
  return gamebaseExplorerFilterFields(
    timeControl: timeControl?.name,
    playerId: playerId,
    minRating: minRating,
    maxRating: maxRating,
    color: color,
    result: result,
    yearFrom: yearFrom,
    yearTo: yearTo,
    isOnline: isOnline,
  );
}

/// POST `/api/game-position/aggregates/query` body with verified FEN/move context.
@visibleForTesting
Map<String, dynamic> buildMoveAggregatesQueryBody({
  required String fen,
  List<String> moves = const [],
  String? playerId,
  TimeControl? timeControl,
  int? minRating,
  int? maxRating,
  String? color,
  String? result,
  int? yearFrom,
  int? yearTo,
  bool? isOnline,
}) {
  final position = GamebaseExplorerPosition.resolve(fen, moves);
  return <String, dynamic>{
    'fen': position.fen,
    'moves': position.moves,
    ...buildGamebaseExplorerFilterFields(
      timeControl: timeControl,
      playerId: playerId,
      minRating: minRating,
      maxRating: maxRating,
      color: color,
      result: result,
      yearFrom: yearFrom,
      yearTo: yearTo,
      isOnline: isOnline,
    ),
  };
}

List<Map<String, String>>? _positionGamesOrderBy(
  GamebaseSortField? sortBy,
  GamebaseSortDirection? sortDirection,
) {
  if (sortBy == null) return null;
  return [
    {
      'field': sortBy.name,
      'direction': sortDirection == GamebaseSortDirection.asc ? 'asc' : 'desc',
    },
  ];
}

/// POST `/api/game-position/games/query` body with verified FEN/move context.
@visibleForTesting
Map<String, dynamic> buildPositionGamesQueryBody({
  required String fen,
  List<String> moves = const [],
  String? uci,
  TimeControl? timeControl,
  String? playerId,
  String? color,
  String? result,
  int? minRating,
  int? maxRating,
  int? yearFrom,
  int? yearTo,
  GamebaseSortField? sortBy,
  GamebaseSortDirection? sortDirection,
  bool? isOnline,
  int pageNumber = 0,
  int pageSize = 20,
  int notationPlies = 0,
}) {
  final position = GamebaseExplorerPosition.resolve(fen, moves);
  final orderBy = _positionGamesOrderBy(sortBy, sortDirection);
  final continuation = position.continuationUci(uci);
  return <String, dynamic>{
    'fen': position.fen,
    'moves': position.moves,
    ...gamebaseExplorerPageFields(
      pageNumber: pageNumber,
      pageSize: pageSize,
      notationPlies: notationPlies,
    ),
    if (continuation != null) 'uci': continuation,
    ...buildGamebaseExplorerFilterFields(
      timeControl: timeControl,
      playerId: playerId,
      minRating: minRating,
      maxRating: maxRating,
      color: color,
      result: result,
      yearFrom: yearFrom,
      yearTo: yearTo,
      isOnline: isOnline,
      trimPlayerId: true,
    ),
    if (orderBy != null) 'orderBy': orderBy,
    if (sortBy != null) 'sortBy': sortBy.name,
    if (sortDirection != null) 'sortDirection': sortDirection.name,
  };
}

/// GET `/api/game-position/games` query parameters with verified FEN.
@visibleForTesting
Map<String, dynamic> buildPositionGamesQueryParameters({
  required String fen,
  String? uci,
  TimeControl? timeControl,
  String? playerId,
  String? color,
  String? result,
  int? minRating,
  int? maxRating,
  int? yearFrom,
  int? yearTo,
  GamebaseSortField? sortBy,
  GamebaseSortDirection? sortDirection,
  bool? isOnline,
  int pageNumber = 0,
  int pageSize = 20,
  int notationPlies = 0,
}) {
  final position = GamebaseExplorerPosition.resolve(fen, const []);
  final continuation = position.continuationUci(uci);
  return <String, dynamic>{
    'fen': position.fen,
    ...gamebaseExplorerPageFields(
      pageNumber: pageNumber,
      pageSize: pageSize,
      notationPlies: notationPlies,
    ),
    if (continuation != null) 'uci': continuation,
    ...buildGamebaseExplorerFilterFields(
      timeControl: timeControl,
      playerId: playerId,
      minRating: minRating,
      maxRating: maxRating,
      color: color,
      result: result,
      yearFrom: yearFrom,
      yearTo: yearTo,
      isOnline: isOnline,
      trimPlayerId: true,
    ),
    if (sortBy != null) 'sortBy': sortBy.name,
    if (sortDirection != null) 'sortDirection': sortDirection.name,
  };
}

/// GET `/api/game-position/fen/games` query parameters with verified FEN.
@visibleForTesting
Map<String, dynamic> buildFenPositionGamesQueryParameters({
  required String fen,
  String? uci,
  TimeControl? timeControl,
  String? playerId,
  String? color,
  String? result,
  int? minRating,
  int? maxRating,
  int? yearFrom,
  int? yearTo,
  GamebaseSortField? sortBy,
  GamebaseSortDirection? sortDirection,
  bool? isOnline,
  int pageNumber = 0,
  int pageSize = 20,
  int notationPlies = 0,
}) {
  final position = GamebaseExplorerPosition.resolve(fen, const []);
  final continuation = position.continuationUci(uci);
  return <String, dynamic>{
    'fen': position.fen,
    ...gamebaseExplorerPageFields(
      pageNumber: pageNumber,
      pageSize: pageSize,
      notationPlies: notationPlies,
    ),
    if (continuation != null) 'uci': continuation,
    ...buildGamebaseExplorerFilterFields(
      timeControl: timeControl,
      playerId: playerId,
      minRating: minRating,
      maxRating: maxRating,
      color: color,
      result: result,
      yearFrom: yearFrom,
      yearTo: yearTo,
      isOnline: isOnline,
      trimPlayerId: true,
    ),
    if (sortBy != null) 'sortBy': sortBy.name,
    if (sortDirection != null) 'sortDirection': sortDirection.name,
  };
}

/// One HTTP request exactly as a [GamebaseRepository] method sends it: the
/// method, the full URL (base URL included) and the body or query map.
///
/// Headers are deliberately not part of it: they carry the signed-in user's
/// bearer token, which must never become part of a cache key.
@immutable
class GamebaseWireRequest {
  const GamebaseWireRequest({
    required this.method,
    required this.url,
    required this.payload,
  });

  /// `GET` or `POST`.
  final String method;
  final String url;

  /// The POST body, or the GET query parameters.
  final Map<String, dynamic> payload;

  /// A stable text form of the whole request, with map keys sorted at every
  /// level, so two requests that would put the same bytes on the wire always
  /// produce the same identity whatever order their fields were built in.
  String get identity => jsonEncode(<String, Object?>{
    'method': method,
    'url': url,
    'payload': _canonicalJson(payload),
  });

  static Object? _canonicalJson(Object? value) {
    if (value is Map) {
      final keys = value.keys.map((key) => key.toString()).toList()..sort();
      return <String, Object?>{
        for (final key in keys) key: _canonicalJson(value[key]),
      };
    }
    if (value is Iterable) {
      return value.map(_canonicalJson).toList(growable: false);
    }
    return value;
  }

  @override
  String toString() => 'GamebaseWireRequest($method $url $payload)';
}

/// What one Toby reading poll got back (see
/// [GamebaseRepository.getTobyReading]). [statusCode] is null when no HTTP
/// answer arrived.
typedef GamebaseTobyReply =
    ({int? statusCode, Map<String, dynamic>? data, Duration? retryAfter});

class GamebaseRepository {
  final Dio _dio;
  final String? Function()? _collectionRewardToken;
  final String _baseUrl;
  static const Duration _aggregateReceiveTimeout = Duration(seconds: 75);
  static const Duration _pgnExportReceiveTimeout = Duration(seconds: 240);
  static const Duration _aggregateTimeoutRetryDelay = Duration(
    milliseconds: 750,
  );
  static const int _aggregateReceiveTimeoutRetries = 1;

  // All client builds call the Supabase Edge Function proxy so the upstream
  // Gamebase API key stays server-side.
  GamebaseRepository(
    this._dio, {
    String? baseUrl,
    String? collectionOffersChannel,
    String? Function()? collectionRewardToken,
  }) : _collectionRewardToken = collectionRewardToken,
       _baseUrl = baseUrl ?? _resolveBaseUrl(),
       _collectionOffersChannel =
           collectionOffersChannel ?? currentCollectionOffersChannel();

  /// The sales channel named on every collections request (`offers=`), so
  /// gamebase sends the `offer` object and leaves out what this build cannot
  /// sell. See `collection_offers_channel.dart`.
  final String _collectionOffersChannel;

  /// Set once a gamebase older than 1.17.0 refused `offers` with a 400 and
  /// the same read worked without it. Such a server sends no `offer`, so
  /// every collection reads as before.
  bool _offersUnknownToServer = false;

  /// Sentinel base URL used when nothing is configured. Requests against it
  /// fail rather than reaching a baked-in upstream key.
  static const String unconfiguredBaseUrl =
      'https://invalid.local/gamebase-proxy-not-configured';

  /// Whether this build can actually reach the gamebase.
  ///
  /// Callers that walk a position tree (opening-book detection in Game
  /// Analysis) ask first, so an unconfigured build skips the walk instead of
  /// spending a request per opening move to learn nothing.
  bool get isConfigured => _baseUrl != unconfiguredBaseUrl;

  static const Map<String, String> _releaseEnvValues = <String, String>{
    'SUPABASE_URL': String.fromEnvironment('SUPABASE_URL', defaultValue: ''),
    'SUPABASE_ANON_KEY': String.fromEnvironment(
      'SUPABASE_ANON_KEY',
      defaultValue: '',
    ),
    'GAMEBASE_PROXY_BASE': String.fromEnvironment(
      'GAMEBASE_PROXY_BASE',
      defaultValue: '',
    ),
  };

  static String _resolveBaseUrl() {
    final explicitProxy = _env('GAMEBASE_PROXY_BASE');
    if (explicitProxy != null && explicitProxy.isNotEmpty) {
      return _trimTrailingSlash(explicitProxy);
    }

    final supabaseUrl = _env('SUPABASE_URL');
    if (supabaseUrl != null && supabaseUrl.isNotEmpty) {
      return '${_trimTrailingSlash(supabaseUrl)}/functions/v1/gamebase-proxy';
    }

    // Keep the failure explicit: requests will fail with a configuration
    // error instead of silently falling back to a baked-in upstream key.
    return unconfiguredBaseUrl;
  }

  /// The other spelling of a castling UCI, or null when [uci] is not one.
  ///
  /// dartchess emits the Chess960 king-to-rook form (`e1h1`) while the backend
  /// answers in the classical king-to-g/c form (`e1g1`), so anything comparing
  /// a board move against a gamebase `uci` has to bridge the two — otherwise a
  /// castle silently reads as "a move the database has never seen".
  static String? alternateCastlingUci(String uci) {
    const pairs = <String, String>{
      'e1h1': 'e1g1',
      'e1g1': 'e1h1',
      'e1a1': 'e1c1',
      'e1c1': 'e1a1',
      'e8h8': 'e8g8',
      'e8g8': 'e8h8',
      'e8a8': 'e8c8',
      'e8c8': 'e8a8',
    };
    return pairs[uci];
  }

  static String? _env(String key) {
    final releaseValue = _releaseEnvValues[key]?.trim() ?? '';
    if (releaseValue.isNotEmpty) return releaseValue;
    if (kDebugMode) {
      try {
        final value = dotenv.env[key]?.trim();
        if (value != null && value.isNotEmpty) return value;
      } catch (_) {
        // dotenv not initialized; caller handles the missing value.
      }
    }
    return null;
  }

  static String _trimTrailingSlash(String value) =>
      value.endsWith('/') ? value.substring(0, value.length - 1) : value;

  Map<String, String> get _headers {
    final headers = <String, String>{
      'Accept': 'application/json',
      'Content-Type': 'application/json',
    };

    final anonKey = _env('SUPABASE_ANON_KEY');
    if (anonKey == null || anonKey.isEmpty) return headers;

    String? accessToken;
    try {
      accessToken = Supabase.instance.client.auth.currentSession?.accessToken;
    } catch (_) {
      accessToken = null;
    }

    headers['apikey'] = anonKey;
    headers['Authorization'] = 'Bearer ${accessToken ?? anonKey}';
    return headers;
  }

  Options _requestOptions({Duration? receiveTimeout}) =>
      Options(headers: _headers, receiveTimeout: receiveTimeout);

  bool get _useDirectOpeningTreeApi =>
      kDebugMode && (_env('GAMEBASE_API_KEY')?.isNotEmpty == true);

  String get _openingTreeBaseUrl {
    if (!_useDirectOpeningTreeApi) return _baseUrl;
    final explicitBase = _env('GAMEBASE_OPENING_TREE_BASE');
    if (explicitBase != null && explicitBase.isNotEmpty) {
      return _trimTrailingSlash(explicitBase);
    }
    return 'https://service.chessever.com';
  }

  Options _openingTreeRequestOptions() {
    if (!_useDirectOpeningTreeApi) return _requestOptions();
    return Options(
      headers: <String, String>{
        'Accept': 'application/json',
        'Content-Type': 'application/json',
        'X-API-Key': _env('GAMEBASE_API_KEY')!,
      },
    );
  }

  String get _miniaturesBaseUrl {
    if (!_useDirectOpeningTreeApi) return _baseUrl;
    final explicitBase = _env('GAMEBASE_MINIATURES_BASE');
    if (explicitBase != null && explicitBase.isNotEmpty) {
      return _trimTrailingSlash(explicitBase);
    }
    return 'https://service.chessever.com';
  }

  Options _miniaturesRequestOptions() {
    if (!_useDirectOpeningTreeApi) return _requestOptions();
    return Options(
      headers: <String, String>{
        'Accept': 'application/json',
        'Content-Type': 'application/json',
        'X-API-Key': _env('GAMEBASE_API_KEY')!,
      },
    );
  }

  /// How long one Toby reading request may wait for its answer. Gamebase
  /// holds a poll for up to 8 s before it answers "pending", so this must
  /// outlast that on every platform: the browser adapter counts connect and
  /// receive time together, and has no connect timeout of its own.
  static const Duration tobyReceiveTimeout = Duration(seconds: 15);

  /// One poll for Toby's reading of a position (`POST /api/next-move`,
  /// protocol 2). [body] is the whole request, built by the caller.
  ///
  /// Returns what came back without judging it: the status code (null when
  /// no HTTP answer arrived: a lost connection, a timeout or [cancelToken]),
  /// the JSON body when there was one, and `Retry-After`. [recheckAccess]
  /// asks the service to read the reader's membership fresh rather than from
  /// its short-lived cache. The caller sends it once, for a reader the service
  /// refused while the app believes they have Premium.
  Future<GamebaseTobyReply> getTobyReading(
    Map<String, Object?> body,
    CancelToken cancelToken, {
    bool recheckAccess = false,
  }) => _postToby(
    '/api/next-move',
    body,
    cancelToken,
    recheckAccess: recheckAccess,
  );

  /// One poll for Toby's estimate of the level each side played at
  /// (`POST /api/toby-performance`, version 1). [body] is the whole request,
  /// built by the caller. The answer comes back unjudged, exactly as
  /// [getTobyReading]'s does: 200 with the estimate, 202 with progress and
  /// `Retry-After` while Gamebase is still reading the game.
  Future<GamebaseTobyReply> getTobyPerformance(
    Map<String, Object?> body,
    CancelToken cancelToken, {
    bool recheckAccess = false,
  }) => _postToby(
    '/api/toby-performance',
    body,
    cancelToken,
    recheckAccess: recheckAccess,
  );

  Future<GamebaseTobyReply> _postToby(
    String path,
    Map<String, Object?> body,
    CancelToken cancelToken, {
    required bool recheckAccess,
  }) async {
    try {
      final response = await _dio.post<Object?>(
        '$_baseUrl$path',
        data: body,
        cancelToken: cancelToken,
        options: Options(
          headers: <String, String>{
            ..._headers,
            if (recheckAccess) 'Cache-Control': 'no-cache',
          },
          receiveTimeout: tobyReceiveTimeout,
        ),
      );
      return (
        statusCode: response.statusCode,
        data: _tobyJson(response.data),
        retryAfter: _retryAfter(response.headers.value('retry-after')),
      );
    } on DioException catch (error) {
      final response = error.response;
      return (
        statusCode: response?.statusCode,
        data: _tobyJson(response?.data),
        retryAfter: _retryAfter(response?.headers.value('retry-after')),
      );
    }
  }

  static Map<String, dynamic>? _tobyJson(Object? data) {
    var value = data;
    if (value is String && value.isNotEmpty) {
      try {
        value = jsonDecode(value);
      } on FormatException {
        return null;
      }
    }
    return value is Map ? Map<String, dynamic>.from(value) : null;
  }

  /// `Retry-After` in whole seconds. The HTTP-date form is not used by
  /// Gamebase and reads as absent.
  static Duration? _retryAfter(String? header) {
    final seconds = int.tryParse(header?.trim() ?? '');
    if (seconds == null || seconds < 0) return null;
    return Duration(seconds: seconds);
  }

  Future<GamebaseResponse> getMoveAggregates({
    required String fen,
    List<String> moves = const [],
    String? playerId,
    TimeControl? timeControl,
    int? minRating,
    int? maxRating,
    String? color,
    String? result,
    int? yearFrom,
    int? yearTo,
    bool? isOnline,
  }) => _getMoveAggregates(
    fen: fen,
    moves: moves,
    playerId: playerId,
    timeControl: timeControl,
    minRating: minRating,
    maxRating: maxRating,
    color: color,
    result: result,
    yearFrom: yearFrom,
    yearTo: yearTo,
    isOnline: isOnline,
  );

  Future<GamebaseResponse> getEngineMoveAggregates({
    required String fen,
    required List<String> moves,
    required CancelToken cancelToken,
  }) => _getMoveAggregates(
    fen: fen,
    moves: moves,
    prewarmGames: false,
    cancelToken: cancelToken,
  );

  Future<GamebaseResponse> _getMoveAggregates({
    required String fen,
    List<String> moves = const [],
    String? playerId,
    TimeControl? timeControl,
    int? minRating,
    int? maxRating,
    String? color,
    String? result,
    int? yearFrom,
    int? yearTo,
    bool? isOnline,
    bool prewarmGames = true,
    CancelToken? cancelToken,
  }) async {
    try {
      final body = buildMoveAggregatesQueryBody(
        fen: fen,
        moves: moves,
        playerId: playerId,
        timeControl: timeControl,
        minRating: minRating,
        maxRating: maxRating,
        color: color,
        result: result,
        yearFrom: yearFrom,
        yearTo: yearTo,
        isOnline: isOnline,
      );

      if (!prewarmGames) body['prewarmGames'] = false;

      if (kDebugMode) {
        debugPrint('[GamebaseRepository] getMoveAggregates:');
        debugPrint('  URL: $_baseUrl/api/game-position/aggregates/query');
        debugPrint(
          '  Body: ${{
            ...body,
            // Avoid dumping huge move lists in logs
            if (moves.length > 8) 'moves': '[${moves.length} moves]',
          }}',
        );
      }

      late final Response<dynamic> response;
      for (var attempt = 0; ; attempt++) {
        try {
          // Use POST /aggregates/query so the backend can compute deep move
          // trees beyond the pre-indexed opening window. Cold replay-backed
          // queries can legitimately take longer than the repository-wide
          // timeout, so this endpoint gets a wider per-request receive window.
          response = await _dio.post(
            '$_baseUrl/api/game-position/aggregates/query',
            data: body,
            cancelToken: cancelToken,
            options: _requestOptions(receiveTimeout: _aggregateReceiveTimeout),
          );
          break;
        } on DioException catch (e) {
          // Treat "no data for this position" as an empty result, not an
          // error. This is common for uncommon/midgame positions.
          if (e.response?.statusCode == 404) {
            return const GamebaseResponse(
              status: 'success',
              data: GamebaseData(moves: []),
            );
          }

          if (e.type == DioExceptionType.receiveTimeout &&
              cancelToken?.isCancelled != true &&
              attempt < _aggregateReceiveTimeoutRetries) {
            if (kDebugMode) {
              debugPrint(
                '[GamebaseRepository] aggregates receive timeout; retrying once',
              );
            }
            await Future<void>.delayed(_aggregateTimeoutRetryDelay);
            continue;
          }
          rethrow;
        }
      }

      if (kDebugMode) {
        final moves = response.data['data']?['moves'] as List?;
        debugPrint('  Response: ${moves?.length ?? 0} moves returned');
      }

      return GamebaseResponseMapper.fromMap(response.data);
    } on DioException catch (e) {
      // Treat "no data for this position" as an empty result, not an error.
      // This is common for uncommon/midgame positions.
      if (e.response?.statusCode == 404) {
        return const GamebaseResponse(
          status: 'success',
          data: GamebaseData(moves: []),
        );
      }
      throw Exception('Failed to load gamebase stats: $e');
    } catch (e) {
      throw Exception('Failed to load gamebase stats: $e');
    }
  }

  /// Search players by name.
  /// Note: pageNumber is 0-indexed per the API spec.
  Future<List<GamebasePlayer>> getPlayers({
    String? name,
    String? fideId,
    int pageNumber = 0,
    int pageSize = 20,
  }) async {
    try {
      final queryParams = {
        'pageNumber': pageNumber,
        'pageSize': pageSize,
        if (name != null && name.isNotEmpty) 'name': name,
        if (fideId != null && fideId.isNotEmpty) 'fideId': fideId,
      };

      if (kDebugMode) {
        debugPrint(
          '[GamebaseRepository] getPlayers: name="$name" page=$pageNumber',
        );
      }

      final response = await _dio.get(
        '$_baseUrl/api/player',
        queryParameters: queryParams,
        options: _requestOptions(),
      );

      final List data = response.data['data'] ?? [];
      return data.map((e) => GamebasePlayer.fromJson(e)).toList();
    } on DioException catch (e) {
      if (kDebugMode) {
        debugPrint('[GamebaseRepository] getPlayers DioException:');
        debugPrint('  Status: ${e.response?.statusCode}');
        debugPrint('  Message: ${e.message}');
        debugPrint('  Response: ${e.response?.data}');
      }
      throw Exception(
        'Failed to search players: ${e.response?.statusCode ?? 'network error'} - ${e.message}',
      );
    } catch (e) {
      throw Exception('Failed to search players: $e');
    }
  }

  Future<GamebasePlayer?> getPlayerById(String id) async {
    try {
      final response = await _dio.get(
        '$_baseUrl/api/player/$id',
        options: _requestOptions(),
      );

      return GamebasePlayer.fromJson(response.data['data']);
    } catch (e) {
      return null;
    }
  }

  Future<List<MemorialPlayer>> getMemorialPlayers({
    String? name,
    String? federation,
    bool includeWithoutGames = false,
    int pageNumber = 0,
    int pageSize = 20,
  }) async {
    final response = await _dio.get(
      '$_baseUrl/api/player/memorial',
      queryParameters: <String, dynamic>{
        if (name != null && name.trim().isNotEmpty) 'name': name.trim(),
        if (federation != null && federation.trim().isNotEmpty)
          'fed': federation.trim().toUpperCase(),
        'includeWithoutGames': includeWithoutGames,
        'pageNumber': pageNumber,
        'pageSize': pageSize,
      },
      options: Options(headers: _headers),
    );
    final data = response.data['data'];
    if (data is! List) return const [];
    return data
        .whereType<Map>()
        .map((row) => MemorialPlayer.fromJson(Map<String, dynamic>.from(row)))
        .toList(growable: false);
  }

  Future<GamebaseGame?> getGameById(String id) async {
    try {
      final response = await _dio.get(
        '$_baseUrl/api/game/$id',
        options: _requestOptions(),
      );

      return GamebaseGame.fromJson(response.data['data']);
    } catch (e) {
      return null;
    }
  }

  /// Fetch a game by ID with full PGN included.
  /// Returns a [GamebaseGameWithPgn] containing the game data and raw PGN.
  Future<GamebaseGameWithPgn?> getGameWithPgn(String id) async {
    if (kDebugMode) {
      debugPrint('[GamebaseRepository] getGameWithPgn called with id: $id');
    }
    try {
      final response = await _dio.get(
        '$_baseUrl/api/game/$id',
        queryParameters: {'includePgn': true},
        options: _requestOptions(),
      );

      final data = response.data['data'];
      if (data == null) {
        if (kDebugMode) {
          debugPrint('[GamebaseRepository] API returned null data for id: $id');
        }
        return null;
      }

      if (kDebugMode) {
        final dataMap = Map<String, dynamic>.from(data);
        debugPrint(
          '[GamebaseRepository] API response keys: ${dataMap.keys.toList()}',
        );
        debugPrint(
          '[GamebaseRepository] pgn present: ${dataMap['pgn'] != null}, length: ${(dataMap['pgn'] as String?)?.length ?? 0}',
        );
        debugPrint(
          '[GamebaseRepository] data field present: ${dataMap['data'] != null}',
        );
        if (dataMap['data'] != null) {
          final innerData = dataMap['data'];
          if (innerData is Map) {
            debugPrint(
              '[GamebaseRepository] inner data keys: ${innerData.keys.toList()}',
            );
          }
        }
      }

      return GamebaseGameWithPgn.fromJson(Map<String, dynamic>.from(data));
    } on DioException catch (e) {
      if (kDebugMode) {
        debugPrint('[GamebaseRepository] getGameWithPgn DioException:');
        debugPrint('  Status: ${e.response?.statusCode}');
        debugPrint('  Message: ${e.message}');
        debugPrint('  URL: $_baseUrl/api/game/$id');
      }
      return null;
    } catch (e) {
      if (kDebugMode) {
        debugPrint('[GamebaseRepository] getGameWithPgn error: $e');
      }
      return null;
    }
  }

  /// Fetch decisive short games from the Gamebase miniatures index.
  ///
  /// The backend defines miniatures as decisive games ending by move 25.
  /// Pagination is offset-based and `sort=recent` keeps this desktop shelf from
  /// surfacing stale rows when historical rating metadata is incomplete.
  Future<GamebaseMiniaturesPage> getMiniatures({
    MiniatureGamesFilter filter = MiniatureGamesFilter.defaultFilter,
    int limit = 50,
    int offset = 0,
  }) async {
    try {
      final response = await _dio.get(
        '$_miniaturesBaseUrl/api/miniatures',
        queryParameters: filter.queryParameters(limit: limit, offset: offset),
        options: _miniaturesRequestOptions(),
      );

      final data = response.data;
      if (data is! Map) {
        throw Exception('Unexpected response format');
      }
      return GamebaseMiniaturesPage.fromJson(Map<String, dynamic>.from(data));
    } on DioException catch (e) {
      if (kDebugMode) {
        debugPrint('[GamebaseRepository] getMiniatures DioException:');
        debugPrint('  Status: ${e.response?.statusCode}');
        debugPrint('  Message: ${e.message}');
        debugPrint('  Response: ${e.response?.data}');
      }
      throw Exception(
        'Failed to load miniatures: ${e.response?.statusCode ?? 'network error'} - ${e.message}',
      );
    } catch (e) {
      throw Exception('Failed to load miniatures: $e');
    }
  }

  /// Gamebase miniatures leaderboard rows: a player's W-L record across
  /// miniatures and their gamebase player id. The desktop Players view ranks
  /// by rating from `chess_players`; this only decorates a row and scopes a
  /// scorecard, so no sort is sent.
  Future<MiniaturePlayersPage> getMiniaturePlayers({
    String? search,
    int limit = 20,
    int offset = 0,
  }) async {
    try {
      final searchClean = (search ?? '').trim();
      final response = await _dio.get(
        '$_miniaturesBaseUrl/api/miniatures/players',
        queryParameters: {
          'window': MiniatureGamesWindow.all.apiValue,
          'limit': limit,
          'offset': offset,
          if (searchClean.isNotEmpty) 'q': searchClean,
        },
        options: _miniaturesRequestOptions(),
      );
      final data = response.data;
      if (data is! Map) {
        throw Exception('Unexpected response format');
      }
      return MiniaturePlayersPage.fromJson(Map<String, dynamic>.from(data));
    } on DioException catch (e) {
      throw Exception(
        'Failed to load miniature players: '
        '${e.response?.statusCode ?? 'network error'}',
      );
    }
  }

  // ---------------------------------------------------------------------
  // Published collections, as readers browse them (`/api/collections...`).
  // Same calls as the phone app; here they go through the proxy, which adds
  // the server key and forwards this account's token on the gated reads.
  // ---------------------------------------------------------------------

  /// One page of the published books a search matches
  /// (`GET /api/collections/catalog/books`), in the team's order.
  Future<CollectionsPage> searchCollectionBooks({
    CollectionSearchQuery search = const CollectionSearchQuery(),
    int limit = 40,
    int offset = 0,
  }) async => CollectionsPage.fromJson(
    await _getCollectionsData(
      '/api/collections/catalog/books',
      what: 'collection search',
      queryParameters: {...search.parameters, 'limit': limit, 'offset': offset},
    ),
  );

  /// One page of the authors a search matches
  /// (`GET /api/collections/catalog/authors`).
  Future<({List<CollectionAuthor> items, int total})> searchCollectionAuthors({
    CollectionSearchQuery search = const CollectionSearchQuery(),
    int offset = 0,
    int limit = 40,
  }) async {
    final data = await _getCollectionsData(
      '/api/collections/catalog/authors',
      what: 'collection authors',
      queryParameters: {...search.parameters, 'offset': offset, 'limit': limit},
    );
    if (data is! Map || data['items'] is! List || data['total'] is! num) {
      throw const FormatException('Invalid collection authors response');
    }
    return (
      items: [
        for (final item in data['items'] as List)
          if (item is Map)
            CollectionAuthor.fromJson(Map<String, dynamic>.from(item)),
      ],
      total: (data['total'] as num).toInt(),
    );
  }

  /// A published collection with its About text, section tree and bound
  /// events (`GET /api/collections/:slug`; an id works too). For a Premium
  /// collection the answer carries the server's verdict for this account.
  /// [fresh] asks it to judge anew (right after a purchase).
  Future<Collection> getCollection(String slug, {bool fresh = false}) async {
    final data = await _getCollectionsData(
      '/api/collections/${Uri.encodeComponent(slug)}',
      what: 'collection',
      fresh: fresh,
    );
    if (data is! Map) {
      throw const FormatException('Unexpected collection response format');
    }
    return Collection.fromJson(Map<String, dynamic>.from(data));
  }

  /// One page of a collection's games in section-tree order
  /// (`GET /api/collections/:slug/games`). [includePgn] adds each game's
  /// whole PGN. A Premium collection answers only an entitled account;
  /// anyone else gets a [CollectionsRequestException] whose
  /// [CollectionsRequestException.isPremiumGate] is true.
  Future<CollectionGamesPage> getCollectionGames(
    String slug, {
    String? section,
    String? playerKey,
    String? eco,
    CollectionSearchQuery search = const CollectionSearchQuery(),
    bool includePgn = false,
    int limit = 100,
    int offset = 0,
    bool fresh = false,
  }) async {
    final data = await _getCollectionsData(
      '/api/collections/${Uri.encodeComponent(slug)}/games',
      what: 'collection games',
      fresh: fresh,
      queryParameters: {
        ...search.parameters,
        if (section != null && section.isNotEmpty) 'section': section,
        if (playerKey != null && playerKey.isNotEmpty) 'player': playerKey,
        if (eco != null && eco.isNotEmpty) 'eco': eco,
        if (includePgn) 'include': 'pgn',
        'limit': limit,
        'offset': offset,
      },
    );
    return CollectionGamesPage.fromJson(data);
  }

  /// Everyone who played in a collection, most games first
  /// (`GET /api/collections/:slug/players`). Gated like the games.
  Future<List<CollectionPlayer>> getCollectionPlayers(
    String slug, {
    bool fresh = false,
  }) async {
    final data = await _getCollectionsData(
      '/api/collections/${Uri.encodeComponent(slug)}/players',
      what: 'collection players',
      fresh: fresh,
    );
    return CollectionPlayer.listFromJson(data);
  }

  /// The published collections (books unless [kind] says otherwise) bound
  /// to the event [anchors] name (`GET /api/collections/for-event`).
  Future<List<Collection>> getCollectionsForEvent(
    CollectionEventAnchors anchors, {
    CollectionKind kind = CollectionKind.book,
  }) async {
    if (anchors.isEmpty) return const [];
    final data = await _getCollectionsData(
      '/api/collections/for-event',
      what: 'event collections',
      queryParameters: anchors.toQuery(kind: kind),
    );
    return collectionsForEventFromJson(data);
  }

  /// Counts a read (`POST .../view` with `{viewerId}`) or sets this
  /// account's star (`PUT .../star` with `{starred}`). Answers the
  /// collection's current counts.
  Future<Map<String, dynamic>> recordCollectionEngagement(
    String slug,
    Map<String, dynamic> body, {
    bool star = false,
  }) async {
    try {
      final response = await _dio.request(
        '$_baseUrl/api/collections/${Uri.encodeComponent(slug)}/${star ? 'star' : 'view'}',
        data: body,
        queryParameters: _withOffers(null),
        options: Options(method: star ? 'PUT' : 'POST', headers: _headers),
      );
      return Map<String, dynamic>.from(
        unwrapCollectionsEnvelope(
              response.data,
              statusCode: response.statusCode,
            )
            as Map,
      );
    } on DioException catch (e) {
      _throwCollectionsRefusal(e);
      rethrow;
    }
  }

  /// GETs a collections endpoint and returns its envelope's `data`. List
  /// values in [queryParameters] repeat their key (`?tour=a&tour=b`).
  /// [fresh] sends `Cache-Control: no-cache`, which Gamebase takes as
  /// "check my Premium again".
  Future<void> submitGameAnalysisVideo({
    required String gameId,
    required String pgn,
    required String url,
    required String authorName,
    String? language,
    String? submissionId,
  }) async {
    final token = Supabase.instance.client.auth.currentSession?.accessToken;
    if (token == null) throw StateError('Sign in to submit a video.');
    final path =
        '$_baseUrl/api/collections/videos${submissionId == null ? '' : '/${Uri.encodeComponent(submissionId)}'}';
    final data = {
      if (gameId.isNotEmpty) 'gameId': gameId,
      'pgn': pgn,
      'url': url,
      'authorName': authorName,
      if (language != null) 'language': language,
    };
    final options = Options(
      headers: {..._headers, 'Authorization': 'Bearer $token'},
    );
    final response =
        submissionId == null
            ? await _dio.post(path, data: data, options: options)
            : await _dio.put(path, data: data, options: options);
    unwrapCollectionsEnvelope(response.data, statusCode: response.statusCode);
  }

  /// Who may attach analysis: superadmins anywhere, collection owners on
  /// games in their own collections. Gamebase enforces the same rule on submit.
  Future<({bool superadmin, bool ownsCollections, bool canAttach})>
  getGameVideoRights({String gameId = '', String? pgn}) async {
    const none = (superadmin: false, ownsCollections: false, canAttach: false);
    final token = Supabase.instance.client.auth.currentSession?.accessToken;
    if (token == null) return none;
    final response = await _dio.post(
      '$_baseUrl/api/collections/videos/eligibility',
      data: {
        if (gameId.isNotEmpty) 'gameId': gameId,
        if (pgn != null && pgn.isNotEmpty && pgn.length <= 250000) 'pgn': pgn,
      },
      options: Options(
        headers: {..._headers, 'Authorization': 'Bearer $token'},
      ),
    );
    final data = unwrapCollectionsEnvelope(
      response.data,
      statusCode: response.statusCode,
    );
    if (data is! Map) return none;
    return (
      superadmin: data['superadmin'] == true,
      ownsCollections: data['ownsCollections'] == true,
      canAttach: data['canAttach'] == true,
    );
  }

  Future<List<Map<String, dynamic>>> getOwnGameAnalysisVideos(
    String gameId,
  ) async {
    final token = Supabase.instance.client.auth.currentSession?.accessToken;
    if (token == null) return const [];
    final data = await _getCollectionsData(
      '/api/collections/videos/mine',
      what: 'video submissions',
      queryParameters: {if (gameId.isNotEmpty) 'gameId': gameId},
    );
    return data is Map && data['items'] is List
        ? [
          for (final row in data['items'])
            if (row is Map) Map<String, dynamic>.from(row),
        ]
        : const [];
  }

  Future<void> followGameVideoAuthor(String authorId, bool followed) async {
    final token = Supabase.instance.client.auth.currentSession?.accessToken;
    if (token == null) throw StateError('Sign in to follow authors.');
    final response = await _dio.put(
      '$_baseUrl/api/collections/video-authors/follow',
      data: {'authorId': authorId, 'followed': followed},
      options: Options(
        headers: {..._headers, 'Authorization': 'Bearer $token'},
      ),
    );
    unwrapCollectionsEnvelope(response.data, statusCode: response.statusCode);
  }

  /// Author-attributed videos for this game, regardless of its entry point.
  Future<List<Map<String, dynamic>>> getGameAnalysisVideos({
    required String gameId,
    String? pgn,
    String? bearer,
  }) async {
    final response = await _dio.post(
      '$_baseUrl/api/collections/game-videos',
      queryParameters: _withOffers(null),
      data: {
        if (gameId.isNotEmpty) 'gameId': gameId,
        if (pgn != null && pgn.isNotEmpty && pgn.length <= 250000) 'pgn': pgn,
      },
      options: Options(
        headers: {
          ..._headers,
          if (bearer != null && bearer.isNotEmpty)
            'Authorization': 'Bearer $bearer',
        },
      ),
    );
    final data = unwrapCollectionsEnvelope(
      response.data,
      statusCode: response.statusCode,
    );
    if (data is! Map || data['streams'] is! List) return const [];
    return [
      for (final item in data['streams'] as List)
        if (item is Map) Map<String, dynamic>.from(item),
    ];
  }

  Future<Object?> _getCollectionsData(
    String path, {
    required String what,
    Map<String, dynamic>? queryParameters,
    bool fresh = false,
    String? bearer,
  }) async {
    Future<Response<dynamic>> read(bool withOffers) {
      final token =
          bearer == null && path.startsWith('/api/collections/')
              ? _collectionRewardToken?.call()
              : null;
      return _dio.get(
        '$_baseUrl$path',
        queryParameters:
            withOffers ? _withOffers(queryParameters) : queryParameters,
        options: Options(
          headers: {
            ..._headers,
            if (bearer != null) 'Authorization': 'Bearer $bearer',
            if (token != null) 'x-rewarded-session': token,
            if (fresh || token != null) ...{
              'Cache-Control': 'no-cache',
              'Pragma': 'no-cache',
            },
          },
          listFormat: ListFormat.multi,
        ),
      );
    }

    try {
      Response<dynamic> response;
      final sendOffers = !_offersUnknownToServer;
      try {
        response = await read(sendOffers);
      } on DioException catch (e) {
        // A gamebase older than 1.17.0 validates some collection reads
        // strictly (catalog authors and books, for-opening, catalog games,
        // stories) and answers an unknown `offers` with a 400. Ask again
        // without it, and stop sending it for this session once that works.
        if (!sendOffers || e.response?.statusCode != 400) rethrow;
        response = await read(false);
        _offersUnknownToServer = true;
      }
      return unwrapCollectionsEnvelope(
        response.data,
        statusCode: response.statusCode,
      );
    } on DioException catch (e) {
      _throwCollectionsRefusal(e);
      throw CollectionsRequestException(
        'Failed to load $what',
        statusCode: e.response?.statusCode,
      );
    }
  }

  /// [queryParameters] with this build's sales channel added.
  Map<String, dynamic>? _withOffers(Map<String, dynamic>? queryParameters) =>
      _offersUnknownToServer
          ? queryParameters
          : {...?queryParameters, 'offers': _collectionOffersChannel};

  /// Throws what a refused collections request means, when its body says:
  /// Gamebase's own `{status: "error"}` envelope (a 404 slug, a 400 search,
  /// the Premium gate), or the proxy's "this route is not allowed here",
  /// which is a function deployed before collections were readable.
  void _throwCollectionsRefusal(DioException e) {
    final body = e.response?.data;
    if (body is! Map) return;
    final status = e.response?.statusCode;
    if (body['status'] == 'error') {
      unwrapCollectionsEnvelope(body, statusCode: status);
    }
    final proxyError = body['error'];
    if (proxyError == 'route_not_allowed' ||
        proxyError == 'method_not_allowed') {
      throw CollectionsRequestException(
        'Collections are not available here yet',
        statusCode: status,
        code: kCollectionsNotAvailable,
      );
    }
  }

  Future<CloudEval?> getEvalByFen(String fen) async {
    try {
      final normalizedFen = _normalizeEvalFenForLookup(fen);
      final response = await _dio.get(
        '$_baseUrl/api/eval',
        queryParameters: {'fen': normalizedFen},
        options: _requestOptions(),
      );

      if (response.data['status'] == 'success') {
        return CloudEval.fromJson(
          Map<String, dynamic>.from(response.data['data']),
        );
      }
      return null;
    } on DioException catch (e) {
      if (e.response?.statusCode == 404) return null;
      if (kDebugMode) {
        debugPrint('[GamebaseRepository] getEvalByFen error: $e');
      }
      return null;
    } catch (e) {
      if (kDebugMode) {
        debugPrint('[GamebaseRepository] getEvalByFen error: $e');
      }
      return null;
    }
  }

  /// Canonicalize FEN for the eval endpoint.
  ///
  /// The backend accepts either 6-field or normalized 4-field FENs, but the
  /// client always sends the canonical 4-field form for stable cache keys.
  ///
  /// The eval service keys positions by the first four FEN fields only:
  /// board, side to move, castling rights, en passant square.
  static String _normalizeEvalFenForLookup(String fen) {
    final parts = fen.trim().split(RegExp(r'\s+'));
    if (parts.length < 4) return fen.trim();
    return parts.take(4).join(' ');
  }

  Future<GamebaseSearchMetadata> getSearchMetadata() async {
    try {
      final response = await _dio.get(
        '$_baseUrl/api/search/metadata',
        options: _requestOptions(),
      );

      final data = response.data;
      if (data is! Map) {
        throw Exception('Unexpected response format');
      }

      final map = Map<String, dynamic>.from(data);
      // The backend returns { status: "success", data: { resources: [...] } }
      // So we need to dig into 'data' first.
      final payload = map['data'];
      if (payload is! Map) {
        throw Exception('Unexpected response payload');
      }

      return GamebaseSearchMetadata.fromJson(
        Map<String, dynamic>.from(payload),
      );
    } catch (e) {
      throw Exception('Failed to load search metadata: $e');
    }
  }

  /// One page of the games two federations played (Head to Head ›
  /// Countries): exact score groups (`overall`, `tally`) on the first page,
  /// the broadcast ids the archive already covers, and game previews.
  /// A later page passes the previous page's `next` as `after`.
  Future<Map<String, dynamic>> getFederationGames(
    Map<String, dynamic> query,
  ) async {
    final response = await _dio.post<Map<String, dynamic>>(
      '$_baseUrl/api/search/query',
      data: {'resource': 'federationGames', ...query},
      options: _requestOptions(),
    );
    final page = response.data;
    if (page == null ||
        page['status'] != 'success' ||
        page['evidencePolicy'] != 'corroborated-v1' ||
        page['data'] is! List ||
        (!query.containsKey('after') &&
            (page['overall'] is! List ||
                page['tally'] is! List ||
                page['coveredBroadcastIds'] is! List))) {
      throw const FormatException('Invalid federation archive response');
    }
    return page;
  }

  Future<GamebaseSearchQueryResponse> queryResource({
    required Map<String, dynamic> body,
  }) async {
    try {
      final response = await _dio.post(
        '$_baseUrl/api/search/query',
        data: body,
        options: _requestOptions(),
      );

      final data = response.data;
      if (data is! Map) {
        throw Exception('Unexpected response format');
      }
      return GamebaseSearchQueryResponse.fromJson(
        Map<String, dynamic>.from(data),
      );
    } catch (e) {
      throw Exception('Failed to query resource: $e');
    }
  }

  Future<GamebaseGlobalSearchResponse> globalSearch({
    required String query,
    List<String>? resources,
    int pageNumber = 1,
    int pageSize = 20,
    String? result,
    String? color,
    String? timeControl,
    int? yearFrom,
    int? yearTo,
    int? ratingFrom,
    int? ratingTo,
    bool? isOnline,
  }) async {
    try {
      final queryParams = {
        'q': query,
        'pageNumber': pageNumber,
        'pageSize': pageSize,
        if (resources != null) 'resources': resources,
        if (result != null) 'result': result,
        if (color != null) 'color': color,
        if (timeControl != null) 'timeControl': timeControl,
        if (yearFrom != null) 'yearFrom': yearFrom,
        if (yearTo != null) 'yearTo': yearTo,
        if (ratingFrom != null) 'ratingFrom': ratingFrom,
        if (ratingTo != null) 'ratingTo': ratingTo,
        if (isOnline != null) 'isOnline': isOnline,
      };

      if (kDebugMode) {
        debugPrint(
          '[GamebaseRepository] globalSearch: q="$query" page=$pageNumber',
        );
      }

      final response = await _dio.get(
        '$_baseUrl/api/search',
        queryParameters: queryParams,
        options: _requestOptions(),
      );

      final data = response.data;
      if (data is! Map) {
        throw Exception('Unexpected response format');
      }
      return GamebaseGlobalSearchResponse.fromJson(
        Map<String, dynamic>.from(data),
      );
    } on DioException catch (e) {
      if (kDebugMode) {
        debugPrint('[GamebaseRepository] globalSearch DioException:');
        debugPrint('  Status: ${e.response?.statusCode}');
        debugPrint('  Message: ${e.message}');
        debugPrint('  Response: ${e.response?.data}');
      }
      throw Exception(
        'Failed to perform global search: ${e.response?.statusCode ?? 'network error'} - ${e.message}',
      );
    } catch (e) {
      throw Exception('Failed to perform global search: $e');
    }
  }

  Future<GamebaseEventSearchResponse> searchEvents({
    required String query,
    int pageNumber = 1,
    int pageSize = 20,
    String? result,
    String? color,
    String? timeControl,
    int? yearFrom,
    int? yearTo,
    int? ratingFrom,
    int? ratingTo,
    bool? isOnline,
  }) async {
    try {
      final queryParams = {
        'q': query,
        'pageNumber': pageNumber,
        'pageSize': pageSize,
        if (result != null) 'result': result,
        if (color != null) 'color': color,
        if (timeControl != null) 'timeControl': timeControl,
        if (yearFrom != null) 'yearFrom': yearFrom,
        if (yearTo != null) 'yearTo': yearTo,
        if (ratingFrom != null) 'ratingFrom': ratingFrom,
        if (ratingTo != null) 'ratingTo': ratingTo,
        if (isOnline != null) 'isOnline': isOnline,
      };

      final response = await _dio.get(
        '$_baseUrl/api/search/events',
        queryParameters: queryParams,
        options: _requestOptions(),
      );

      final data = response.data;
      if (data is! Map) {
        throw Exception('Unexpected response format');
      }
      return GamebaseEventSearchResponse.fromJson(
        Map<String, dynamic>.from(data),
      );
    } on DioException catch (e) {
      if (kDebugMode) {
        debugPrint('[GamebaseRepository] searchEvents DioException:');
        debugPrint('  Status: ${e.response?.statusCode}');
        debugPrint('  Message: ${e.message}');
        debugPrint('  Response: ${e.response?.data}');
      }
      throw Exception(
        'Failed to search events: ${e.response?.statusCode ?? 'network error'} - ${e.message}',
      );
    } catch (e) {
      throw Exception('Failed to search events: $e');
    }
  }

  /// Fetch events for a specific player using player-id scoped aggregation.
  /// Maps to GET /api/player/{playerId}/events.
  ///
  /// [pageNumber] is 0-indexed, matching the other player endpoints.
  Future<GamebaseEventSearchResponse> getPlayerEvents({
    required String playerId,
    String? q,
    String color = 'all',
    String? timeControl,
    String? outcome,
    String? eco,
    String? opening,
    String? variation,
    String? event,
    String? site,
    String? dateFrom,
    String? dateTo,
    String? opponentId,
    int? ratingFrom,
    int? ratingTo,
    bool? isOnline,
    int pageNumber = 0,
    int pageSize = 24,
  }) async {
    final queryParams = <String, dynamic>{
      'color': color,
      if (q != null && q.isNotEmpty) 'q': q,
      'pageNumber': pageNumber,
      'pageSize': pageSize,
      if (timeControl != null) 'timeControl': timeControl,
      if (outcome != null) 'outcome': outcome,
      if (eco != null) 'eco': eco,
      if (opening != null) 'opening': opening,
      if (variation != null) 'variation': variation,
      if (event != null) 'event': event,
      if (site != null) 'site': site,
      if (dateFrom != null) 'dateFrom': dateFrom,
      if (dateTo != null) 'dateTo': dateTo,
      if (opponentId != null) 'opponentId': opponentId,
      if (ratingFrom != null) 'ratingFrom': ratingFrom,
      if (ratingTo != null) 'ratingTo': ratingTo,
      if (isOnline != null) 'isOnline': isOnline,
    };

    if (kDebugMode) {
      debugPrint(
        '[GamebaseRepository] getPlayerEvents: playerId=$playerId filters=$queryParams',
      );
    }

    try {
      final response = await _dio.get(
        '$_baseUrl/api/player/$playerId/events',
        queryParameters: queryParams,
        options: _requestOptions(),
      );

      final data = response.data;
      if (data is! Map) {
        throw Exception('Unexpected response format');
      }
      return GamebaseEventSearchResponse.fromJson(
        Map<String, dynamic>.from(data),
      );
    } on DioException catch (e) {
      if (kDebugMode) {
        debugPrint('[GamebaseRepository] getPlayerEvents DioException:');
        debugPrint('  Status: ${e.response?.statusCode}');
        debugPrint('  Message: ${e.message}');
        debugPrint('  Response: ${e.response?.data}');
      }
      throw Exception(
        'Failed to load player events: ${e.response?.statusCode ?? 'network error'} - ${e.message}',
      );
    } catch (e) {
      throw Exception('Failed to load player events: $e');
    }
  }

  /// Fetch games for a specific player with server-side filtering.
  /// Maps to GET /api/player/{playerId}/games.
  ///
  /// [pageNumber] is 0-indexed (unlike globalSearch which is 1-indexed).
  /// [outcome] uses 'win'/'loss'/'draw' (player perspective, not W/B/D).
  /// [includeData] requests compact move data (`data.m`, `data.md`, `data.sf`)
  /// when the caller needs to parse local continuations; most list views should
  /// leave this off.
  Future<Map<String, dynamic>> getPlayerGames({
    required String playerId,
    String? q,
    String color = 'all',
    String? timeControl,
    String? outcome,
    String? eco,
    String? opening,
    String? variation,
    String? event,
    String? site,
    String? dateFrom,
    String? dateTo,
    String? opponentId,
    int? ratingFrom,
    int? ratingTo,
    bool? isOnline,
    int pageNumber = 0,
    int pageSize = 100,
    bool includeData = false,
  }) async {
    final queryParams = <String, dynamic>{
      'color': color,
      if (q != null && q.isNotEmpty) 'q': q,
      'pageNumber': pageNumber,
      'pageSize': pageSize,
      if (timeControl != null) 'timeControl': timeControl,
      if (outcome != null) 'outcome': outcome,
      if (eco != null) 'eco': eco,
      if (opening != null) 'opening': opening,
      if (variation != null) 'variation': variation,
      if (event != null) 'event': event,
      if (site != null) 'site': site,
      if (dateFrom != null) 'dateFrom': dateFrom,
      if (dateTo != null) 'dateTo': dateTo,
      if (opponentId != null) 'opponentId': opponentId,
      if (ratingFrom != null) 'ratingFrom': ratingFrom,
      if (ratingTo != null) 'ratingTo': ratingTo,
      if (isOnline != null) 'isOnline': isOnline,
      if (includeData) 'includeData': true,
    };

    if (kDebugMode) {
      debugPrint(
        '[GamebaseRepository] getPlayerGames: playerId=$playerId filters=$queryParams',
      );
    }

    final response = await _dio.get(
      '$_baseUrl/api/player/$playerId/games',
      queryParameters: queryParams,
      options: _requestOptions(),
    );

    return Map<String, dynamic>.from(response.data);
  }

  /// Fetch a player's games as one PGN blob.
  ///
  /// Maps to GET /api/player/fide/{fideId}/games.pgn when a FIDE ID is
  /// available, otherwise GET /api/player/{playerId}/games.pgn. Returns null
  /// when the deployed proxy/API does not support the endpoint yet so callers
  /// can fall back to paged JSON.
  /// With [stream], the body is returned as it arrives
  /// ([GamebasePlayerPgnExport.body]) instead of as one string.
  Future<GamebasePlayerPgnExport?> getPlayerGamesPgn({
    required String playerId,
    String? fideId,
    String? dateFrom,
    bool stream = false,
    CancelToken? cancelToken,
  }) async {
    try {
      final cleanFideId = fideId?.trim();
      final path =
          cleanFideId != null && cleanFideId.isNotEmpty
              ? '$_baseUrl/api/player/fide/${Uri.encodeComponent(cleanFideId)}/games.pgn'
              : '$_baseUrl/api/player/$playerId/games.pgn';
      final response = await _dio.get<Object?>(
        path,
        cancelToken: cancelToken,
        queryParameters: <String, dynamic>{
          if (dateFrom != null) 'dateFrom': dateFrom,
        },
        options: Options(
          headers: <String, String>{
            ..._headers,
            'Accept': 'application/x-chess-pgn, text/plain, */*',
          },
          receiveTimeout: _pgnExportReceiveTimeout,
          responseType: stream ? ResponseType.stream : ResponseType.plain,
        ),
      );

      final gameCount = int.tryParse(
        response.headers.value('x-game-count') ?? '',
      );
      final cacheStatus = response.headers.value('x-pgn-cache');

      return GamebasePlayerPgnExport(
        pgn: stream ? '' : (response.data as String?) ?? '',
        body: stream ? _responseBodyStream(response.data) : null,
        etag: response.headers.value('etag'),
        gameCount: gameCount ?? 0,
        gameCountKnown: gameCount != null,
        cacheStatus: cacheStatus,
      );
    } on DioException catch (e) {
      final statusCode = e.response?.statusCode;
      if (statusCode == 403 ||
          statusCode == 404 ||
          statusCode == 405 ||
          statusCode == 501) {
        return null;
      }
      rethrow;
    }
  }

  /// Fetch an external player source as one server-cached PGN snapshot.
  ///
  /// The gamebase endpoint serves a recently checked shared snapshot directly,
  /// then revalidates stale snapshots and expands them on the server.
  /// Returns null when the deployed proxy/API does not support the endpoint yet.
  /// Production player source sync treats that as an unavailable backend source,
  /// not as permission to hit Lichess/Chess.com from the client.
  Future<GamebasePlayerPgnExport?> getExternalPlayerGamesPgn({
    required GamebaseExternalPlayerSource source,
    required String username,
    bool refresh = false,
    bool prepare = true,
    int? sinceMs,
    int? dateFromMs,
    int? untilMs,
    Set<String> timeControls = const {},
    Duration? receiveTimeout,
    CancelToken? cancelToken,
    bool stream = false,
    ProgressCallback? onReceiveProgress,
  }) async {
    final cleanUsername = username.trim();
    if (cleanUsername.isEmpty) return null;

    try {
      final path =
          '$_baseUrl/api/player/${source.apiPathSegment}/${Uri.encodeComponent(cleanUsername)}/games.pgn';
      final response = await _dio.get<Object?>(
        path,
        cancelToken: cancelToken,
        onReceiveProgress: onReceiveProgress,
        queryParameters: <String, dynamic>{
          if (refresh) 'refresh': 'true',
          if (prepare) 'prepare': 'true',
          if (sinceMs != null && sinceMs >= 0) 'since': sinceMs,
          if (dateFromMs != null) 'dateFrom': dateFromMs,
          if (untilMs != null) 'until': untilMs,
          if (timeControls.isNotEmpty)
            'timeControls': (timeControls.toList()..sort()).join(','),
        },
        options: Options(
          headers: <String, String>{
            ..._headers,
            'Accept': 'application/x-chess-pgn, text/plain, */*',
          },
          receiveTimeout: receiveTimeout ?? _pgnExportReceiveTimeout,
          responseType: stream ? ResponseType.stream : ResponseType.plain,
        ),
      );

      if (response.statusCode == 202 ||
          response.headers.value('x-pgn-cache')?.toLowerCase() == 'warming') {
        final retryAfterSeconds =
            int.tryParse(response.headers.value('retry-after') ?? '') ?? 15;
        final progress = _parseExternalPlayerPgnWarmProgress(
          await _readResponseText(response.data),
        );
        throw GamebaseExternalPlayerPgnPreparingException(
          retryAfter: Duration(seconds: retryAfterSeconds.clamp(1, 60)),
          preparedGameCount: progress.preparedGameCount,
          expectedGameCount: progress.expectedGameCount,
          progressReported: progress.reported,
          expectedGameCountIsEstimate: progress.expectedIsEstimate,
          monthsDone: progress.monthsDone,
          monthsTotal: progress.monthsTotal,
          queueAhead: progress.queueAhead,
          accountCreatedAtMs: progress.accountCreatedAtMs,
        );
      }

      final pgn = stream ? '' : (response.data as String?) ?? '';
      final gameCount = int.tryParse(
        response.headers.value('x-game-count') ?? '',
      );
      final cacheStatus = response.headers.value('x-pgn-cache');
      final snapshotStatus = response.headers.value('x-pgn-snapshot');
      final filterVersion = response.headers.value('x-pgn-filter-version');

      return GamebasePlayerPgnExport(
        pgn: pgn,
        body: stream ? _responseBodyStream(response.data) : null,
        etag: response.headers.value('etag'),
        gameCount: gameCount ?? 0,
        gameCountKnown: gameCount != null,
        cacheStatus: cacheStatus,
        snapshotStatus: snapshotStatus,
        filterVersion: filterVersion,
      );
    } on DioException catch (e) {
      final statusCode = e.response?.statusCode;
      if (statusCode == 403 || statusCode == 405 || statusCode == 501) {
        return null;
      }
      rethrow;
    }
  }

  Future<Map<String, dynamic>> getMemorialPlayerGames({
    required String sourceIdentity,
    String? q,
    String color = 'all',
    String? timeControl,
    String? outcome,
    String? eco,
    String? opening,
    String? variation,
    String? event,
    String? site,
    String? dateFrom,
    String? dateTo,
    String? opponentId,
    int? ratingFrom,
    int? ratingTo,
    bool? isOnline,
    int pageNumber = 0,
    int pageSize = 100,
    bool includeData = false,
  }) async {
    final queryParams = <String, dynamic>{
      'color': color,
      if (q != null && q.isNotEmpty) 'q': q,
      'pageNumber': pageNumber,
      'pageSize': pageSize,
      if (includeData) 'includeData': true,
      if (timeControl != null) 'timeControl': timeControl,
      if (outcome != null) 'outcome': outcome,
      if (eco != null) 'eco': eco,
      if (opening != null) 'opening': opening,
      if (variation != null) 'variation': variation,
      if (event != null) 'event': event,
      if (site != null) 'site': site,
      if (dateFrom != null) 'dateFrom': dateFrom,
      if (dateTo != null) 'dateTo': dateTo,
      if (opponentId != null) 'opponentId': opponentId,
      if (ratingFrom != null) 'ratingFrom': ratingFrom,
      if (ratingTo != null) 'ratingTo': ratingTo,
      if (isOnline != null) 'isOnline': isOnline,
    };
    return _getMemorialResource(
      sourceIdentity,
      'games',
      queryParams,
      whenUnlisted: const {
        'data': <Object>[],
        'metadata': {'totalCount': 0, 'hasMore': false},
      },
    );
  }

  final Map<String, String> _memorialRegularPlayerIds = {};

  /// Reads a Memorial player's `games` or `stats`.
  ///
  /// The games service keeps its own Memorial list and answers 404 for anyone
  /// added to ours after its last update. Those players' games are still filed
  /// under their own FIDE ID, so read them there instead of showing none.
  /// Someone without one gets [whenUnlisted], or the 404 when that is null.
  Future<Map<String, dynamic>> _getMemorialResource(
    String sourceIdentity,
    String resource,
    Map<String, dynamic> queryParams, {
    Map<String, dynamic>? whenUnlisted,
  }) async {
    Future<Map<String, dynamic>> read(String player) async {
      final response = await _dio.get(
        '$_baseUrl/api/player/$player/$resource',
        queryParameters: queryParams,
        options: _requestOptions(),
      );
      return Map<String, dynamic>.from(response.data);
    }

    final knownId = _memorialRegularPlayerIds[sourceIdentity];
    if (knownId != null) return read(knownId);
    try {
      return await read('memorial/${Uri.encodeComponent(sourceIdentity)}');
    } on DioException catch (e) {
      if (e.response?.statusCode != 404) rethrow;
      final regularId = await _regularPlayerIdForMemorial(sourceIdentity);
      if (regularId == null) {
        if (whenUnlisted == null) rethrow;
        return whenUnlisted;
      }
      _memorialRegularPlayerIds[sourceIdentity] = regularId;
      return read(regularId);
    }
  }

  /// Null unless the FIDE ID is known to be this player's own: some old
  /// numbers were given to someone else later.
  Future<String?> _regularPlayerIdForMemorial(String sourceIdentity) async {
    final memorial = await findBundledMemorialPlayerBySourceIdentity(
      sourceIdentity,
    );
    final fideId = memorial?.fideId;
    if (memorial == null ||
        !memorial.hasGames ||
        memorial.fideIdStatus != 'valid' ||
        fideId != sourceIdentity) {
      return null;
    }
    for (final player in await getPlayers(fideId: fideId)) {
      if (player.fideId.trim() == fideId && player.id.trim().isNotEmpty) {
        return player.id.trim();
      }
    }
    return null;
  }

  /// What a player's games download holds before it starts (Gamebase
  /// 1.36.0): `totalGames` (the download's X-Game-Count), first and last
  /// game, games per time control, the peak game rating, current ratings
  /// and the top openings. Null when the server does not have the endpoint
  /// yet (404, 405, 501); a 503 (slow read, Retry-After) throws.
  Future<Map<String, dynamic>?> getPlayerDownloadPreview({
    String? playerId,
    String? fideId,
  }) async {
    final fide = fideId?.trim();
    final path =
        fide != null && fide.isNotEmpty
            ? '$_baseUrl/api/player/fide/${Uri.encodeComponent(fide)}/download-preview'
            : '$_baseUrl/api/player/${Uri.encodeComponent(playerId ?? '')}/download-preview';
    try {
      final response = await _dio.get(path, options: _requestOptions());
      final data = response.data;
      return data is Map ? Map<String, dynamic>.from(data) : null;
    } on DioException catch (e) {
      final code = e.response?.statusCode;
      if (code == 403 || code == 404 || code == 405 || code == 501) {
        return null;
      }
      rethrow;
    }
  }

  /// Fetch exact aggregated stats for a specific player with server-side filters.
  /// Maps to GET /api/player/{playerId}/stats.
  Future<Map<String, dynamic>> getPlayerStats({
    required String playerId,
    String? q,
    String color = 'all',
    String? timeControl,
    String? outcome,
    String? eco,
    String? opening,
    String? variation,
    String? event,
    String? site,
    String? dateFrom,
    String? dateTo,
    String? opponentId,
    int? ratingFrom,
    int? ratingTo,
    bool? isOnline,
  }) async {
    final queryParams = <String, dynamic>{
      'color': color,
      if (q != null && q.isNotEmpty) 'q': q,
      if (timeControl != null) 'timeControl': timeControl,
      if (outcome != null) 'outcome': outcome,
      if (eco != null) 'eco': eco,
      if (opening != null) 'opening': opening,
      if (variation != null) 'variation': variation,
      if (event != null) 'event': event,
      if (site != null) 'site': site,
      if (dateFrom != null) 'dateFrom': dateFrom,
      if (dateTo != null) 'dateTo': dateTo,
      if (opponentId != null) 'opponentId': opponentId,
      if (ratingFrom != null) 'ratingFrom': ratingFrom,
      if (ratingTo != null) 'ratingTo': ratingTo,
      if (isOnline != null) 'isOnline': isOnline,
    };

    final response = await _dio.get(
      '$_baseUrl/api/player/$playerId/stats',
      queryParameters: queryParams,
      options: _requestOptions(),
    );

    return Map<String, dynamic>.from(response.data);
  }

  Future<Map<String, dynamic>> getMemorialPlayerStats({
    required String sourceIdentity,
    String? q,
    String color = 'all',
    String? timeControl,
    String? outcome,
    String? eco,
    String? opening,
    String? variation,
    String? event,
    String? site,
    String? dateFrom,
    String? dateTo,
    String? opponentId,
    int? ratingFrom,
    int? ratingTo,
    bool? isOnline,
  }) async {
    final queryParams = <String, dynamic>{
      'color': color,
      if (q != null && q.isNotEmpty) 'q': q,
      if (timeControl != null) 'timeControl': timeControl,
      if (outcome != null) 'outcome': outcome,
      if (eco != null) 'eco': eco,
      if (opening != null) 'opening': opening,
      if (variation != null) 'variation': variation,
      if (event != null) 'event': event,
      if (site != null) 'site': site,
      if (dateFrom != null) 'dateFrom': dateFrom,
      if (dateTo != null) 'dateTo': dateTo,
      if (opponentId != null) 'opponentId': opponentId,
      if (ratingFrom != null) 'ratingFrom': ratingFrom,
      if (ratingTo != null) 'ratingTo': ratingTo,
      if (isOnline != null) 'isOnline': isOnline,
    };
    return _getMemorialResource(sourceIdentity, 'stats', queryParams);
  }

  /// Start or reuse a backend-built player opening tree.
  ///
  /// Build Tree tabs always pass `forceRebuild: false`; the parameter remains
  /// explicit for the API surface, but callers should not force rebuilds from
  /// the desktop UI.
  Future<Map<String, dynamic>> startPlayerOpeningTreeBuild({
    required String playerId,
    int maxPly = 40,
    bool forceRebuild = false,
  }) async {
    final baseUrl = _openingTreeBaseUrl;
    final url = '$baseUrl/api/player/$playerId/opening-tree/build';
    try {
      if (kDebugMode) {
        debugPrint(
          '[PlayerOpeningTree][Repository] build request '
          'url=$url mode=${_useDirectOpeningTreeApi ? 'direct' : 'proxy'} '
          'player=$playerId maxPly=$maxPly forceRebuild=$forceRebuild',
        );
      }
      final response = await _dio.post(
        url,
        data: <String, dynamic>{'maxPly': maxPly, 'forceRebuild': forceRebuild},
        options: _openingTreeRequestOptions(),
      );
      if (kDebugMode) {
        debugPrint(
          '[PlayerOpeningTree][Repository] build response '
          'player=$playerId http=${response.statusCode} body=${_debugBody(response.data)}',
        );
      }
      return Map<String, dynamic>.from(response.data);
    } on DioException catch (e) {
      if (kDebugMode) {
        debugPrint(
          '[PlayerOpeningTree][Repository] build failed '
          'player=$playerId http=${e.response?.statusCode} type=${e.type} '
          'body=${_debugBody(e.response?.data)}',
        );
      }
      rethrow;
    }
  }

  Future<Map<String, dynamic>> startMemorialOpeningTreeBuild({
    required String sourceIdentity,
    int maxPly = 24,
    bool forceRebuild = false,
  }) async {
    final response = await _dio.post(
      '$_openingTreeBaseUrl/api/player/memorial/'
      '${Uri.encodeComponent(sourceIdentity)}/opening-tree/build',
      data: <String, dynamic>{'maxPly': maxPly, 'forceRebuild': forceRebuild},
      options: _openingTreeRequestOptions(),
    );
    return Map<String, dynamic>.from(response.data);
  }

  /// Poll the backend player opening tree build status.
  Future<Map<String, dynamic>> getPlayerOpeningTreeStatus({
    required String playerId,
    required String treeId,
  }) async {
    final response = await _dio.get(
      '$_openingTreeBaseUrl/api/player/$playerId/opening-tree/status',
      queryParameters: <String, dynamic>{'treeId': treeId},
      options: _openingTreeRequestOptions(),
    );
    if (kDebugMode) {
      debugPrint(
        '[PlayerOpeningTree][Repository] status response '
        'player=$playerId treeId=$treeId http=${response.statusCode} '
        'body=${_debugBody(response.data)}',
      );
    }
    return Map<String, dynamic>.from(response.data);
  }

  Future<Map<String, dynamic>> getMemorialOpeningTreeStatus({
    required String sourceIdentity,
    required String treeId,
  }) async {
    final response = await _dio.get(
      '$_openingTreeBaseUrl/api/player/memorial/'
      '${Uri.encodeComponent(sourceIdentity)}/opening-tree/status',
      queryParameters: <String, dynamic>{'treeId': treeId},
      options: _openingTreeRequestOptions(),
    );
    return Map<String, dynamic>.from(response.data);
  }

  /// Download a ready backend player opening tree.
  ///
  /// Returns `null` when the backend responds with HTTP 202, meaning the tree is
  /// still being prepared.
  Future<Map<String, dynamic>?> getPlayerOpeningTree({
    required String playerId,
    required String treeId,
  }) async {
    try {
      final response = await _dio.get(
        '$_openingTreeBaseUrl/api/player/$playerId/opening-tree',
        queryParameters: <String, dynamic>{'treeId': treeId},
        options: _openingTreeRequestOptions(),
      );
      if (kDebugMode) {
        debugPrint(
          '[PlayerOpeningTree][Repository] download tree '
          'player=$playerId treeId=$treeId http=${response.statusCode} '
          'body=${_debugBody(response.data)}',
        );
      }
      if (response.statusCode == 202) return null;
      return Map<String, dynamic>.from(response.data);
    } on DioException catch (e) {
      if (kDebugMode) {
        debugPrint(
          '[PlayerOpeningTree][Repository] download tree failed '
          'player=$playerId treeId=$treeId http=${e.response?.statusCode} '
          'type=${e.type} body=${_debugBody(e.response?.data)}',
        );
      }
      if (e.response?.statusCode == 202) return null;
      rethrow;
    }
  }

  Future<Map<String, dynamic>?> getMemorialOpeningTree({
    required String sourceIdentity,
    required String treeId,
  }) async {
    try {
      final response = await _dio.get(
        '$_openingTreeBaseUrl/api/player/memorial/'
        '${Uri.encodeComponent(sourceIdentity)}/opening-tree',
        queryParameters: <String, dynamic>{'treeId': treeId},
        options: _openingTreeRequestOptions(),
      );
      if (response.statusCode == 202) return null;
      return Map<String, dynamic>.from(response.data);
    } on DioException catch (e) {
      if (e.response?.statusCode == 202) return null;
      rethrow;
    }
  }

  /// The request [getPositionGames] puts on the wire for these arguments:
  /// a POST of the body to `/games/query` when the move line survives
  /// sanitization, otherwise a GET of the query parameters to `/games`.
  ///
  /// Anything that caches position-games pages keys them by this, so a page
  /// is only ever reused for a request that is byte-for-byte the same.
  GamebaseWireRequest positionGamesRequest({
    required String fen,
    List<String> moves = const [],
    String? uci,
    TimeControl? timeControl,
    String? playerId,
    String? color,
    String? result,
    int? minRating,
    int? maxRating,
    int? yearFrom,
    int? yearTo,
    GamebaseSortField? sortBy,
    GamebaseSortDirection? sortDirection,
    bool? isOnline,
    int pageNumber = 0,
    int pageSize = 20,
    int notationPlies = 0,
  }) {
    final position = GamebaseExplorerPosition.resolve(fen, moves);
    final normalizedMoves = position.moves;
    if (normalizedMoves.isNotEmpty) {
      return GamebaseWireRequest(
        method: 'POST',
        url: '$_baseUrl/api/game-position/games/query',
        payload: buildPositionGamesQueryBody(
          fen: position.fen,
          moves: normalizedMoves,
          uci: uci,
          timeControl: timeControl,
          playerId: playerId,
          color: color,
          result: result,
          minRating: minRating,
          maxRating: maxRating,
          yearFrom: yearFrom,
          yearTo: yearTo,
          sortBy: sortBy,
          sortDirection: sortDirection,
          isOnline: isOnline,
          pageNumber: pageNumber,
          pageSize: pageSize,
          notationPlies: notationPlies,
        ),
      );
    }
    return GamebaseWireRequest(
      method: 'GET',
      url: '$_baseUrl/api/game-position/games',
      payload: buildPositionGamesQueryParameters(
        fen: position.fen,
        uci: uci,
        timeControl: timeControl,
        playerId: playerId,
        color: color,
        result: result,
        minRating: minRating,
        maxRating: maxRating,
        yearFrom: yearFrom,
        yearTo: yearTo,
        sortBy: sortBy,
        sortDirection: sortDirection,
        isOnline: isOnline,
        pageNumber: pageNumber,
        pageSize: pageSize,
        notationPlies: notationPlies,
      ),
    );
  }

  /// The request [getFenPositionGames] puts on the wire for these arguments.
  GamebaseWireRequest fenPositionGamesRequest({
    required String fen,
    String? uci,
    TimeControl? timeControl,
    String? playerId,
    String? color,
    String? result,
    int? minRating,
    int? maxRating,
    int? yearFrom,
    int? yearTo,
    GamebaseSortField? sortBy,
    GamebaseSortDirection? sortDirection,
    bool? isOnline,
    int pageNumber = 0,
    int pageSize = 20,
    int notationPlies = 0,
  }) {
    return GamebaseWireRequest(
      method: 'GET',
      url: '$_baseUrl/api/game-position/fen/games',
      payload: buildFenPositionGamesQueryParameters(
        fen: fen,
        uci: uci,
        timeControl: timeControl,
        playerId: playerId,
        color: color,
        result: result,
        minRating: minRating,
        maxRating: maxRating,
        yearFrom: yearFrom,
        yearTo: yearTo,
        sortBy: sortBy,
        sortDirection: sortDirection,
        isOnline: isOnline,
        pageNumber: pageNumber,
        pageSize: pageSize,
        notationPlies: notationPlies,
      ),
    );
  }

  /// List example games for a given position (and optionally a specific move from that position).
  ///
  /// Pagination is 0-indexed per the API spec for this endpoint.
  Future<GamebaseSearchQueryResponse> getPositionGames({
    required String fen,
    List<String> moves = const [],
    String? uci,
    TimeControl? timeControl,
    String? playerId,
    String? color,
    String? result,
    int? minRating,
    int? maxRating,
    int? yearFrom,
    int? yearTo,
    GamebaseSortField? sortBy,
    GamebaseSortDirection? sortDirection,
    bool? isOnline,
    int pageNumber = 0,
    int pageSize = 20,
    int notationPlies = 0,
  }) async {
    try {
      final request = positionGamesRequest(
        fen: fen,
        moves: moves,
        uci: uci,
        timeControl: timeControl,
        playerId: playerId,
        color: color,
        result: result,
        minRating: minRating,
        maxRating: maxRating,
        yearFrom: yearFrom,
        yearTo: yearTo,
        sortBy: sortBy,
        sortDirection: sortDirection,
        isOnline: isOnline,
        pageNumber: pageNumber,
        pageSize: pageSize,
        notationPlies: notationPlies,
      );

      if (kDebugMode && moves.isNotEmpty) {
        final sentMoves = (request.payload['moves'] as List?) ?? const [];
        if (sentMoves.length != moves.length) {
          debugPrint(
            '[GamebaseRepository] Dropping mismatched move path for games query',
          );
        }
      }

      final response =
          request.method == 'POST'
              ? await _dio.post(
                request.url,
                data: request.payload,
                options: _requestOptions(),
              )
              : await _dio.get(
                request.url,
                queryParameters: request.payload,
                options: _requestOptions(),
              );

      final data = response.data;
      if (data is! Map) {
        throw Exception('Unexpected response format');
      }
      return GamebaseSearchQueryResponse.fromJson(
        Map<String, dynamic>.from(data),
      );
    } catch (e) {
      throw Exception('Failed to load position games: $e');
    }
  }

  /// List games containing the exact FEN position, independent of move order.
  ///
  /// Uses the FEN-specific endpoint so pasted/custom positions can be searched
  /// directly without requiring a move aggregate or next-move selection. Filter
  /// and sort surface mirrors `getPositionGames` — see the OpenAPI spec for
  /// `/api/game-position/fen/games` (and the POST `/query` variant for
  /// multi-key sort via `orderBy`).
  Future<GamebaseSearchQueryResponse> getFenPositionGames({
    required String fen,
    String? uci,
    TimeControl? timeControl,
    String? playerId,
    String? color,
    String? result,
    int? minRating,
    int? maxRating,
    int? yearFrom,
    int? yearTo,
    GamebaseSortField? sortBy,
    GamebaseSortDirection? sortDirection,
    bool? isOnline,
    int pageNumber = 0,
    int pageSize = 20,
    int notationPlies = 0,
  }) async {
    try {
      final request = fenPositionGamesRequest(
        fen: fen,
        uci: uci,
        timeControl: timeControl,
        playerId: playerId,
        color: color,
        result: result,
        minRating: minRating,
        maxRating: maxRating,
        yearFrom: yearFrom,
        yearTo: yearTo,
        sortBy: sortBy,
        sortDirection: sortDirection,
        isOnline: isOnline,
        pageNumber: pageNumber,
        pageSize: pageSize,
        notationPlies: notationPlies,
      );
      final response = await _dio.get(
        request.url,
        queryParameters: request.payload,
        options: _requestOptions(),
      );

      final data = response.data;
      if (data is! Map) {
        throw Exception('Unexpected response format');
      }
      return GamebaseSearchQueryResponse.fromJson(
        Map<String, dynamic>.from(data),
      );
    } on DioException catch (e) {
      if (e.response?.statusCode == 404) {
        return GamebaseSearchQueryResponse(
          status: 'success',
          data: const [],
          metadata: GamebasePaginationMetadata(
            pageNumber: pageNumber,
            pageSize: pageSize,
            hasMoreValue: false,
          ),
        );
      }
      throw Exception('Failed to load FEN position games: $e');
    } catch (e) {
      throw Exception('Failed to load FEN position games: $e');
    }
  }
}

String _debugBody(Object? data) {
  final text = data?.toString() ?? 'null';
  if (text.length <= 500) return text;
  return '${text.substring(0, 500)}...';
}

final gamebaseRepositoryProvider = Provider<GamebaseRepository>((ref) {
  final dio = Dio(
    BaseOptions(
      // In a browser Dio's connect timeout runs until the first response
      // bytes, so a slow-starting PGN export would be aborted; the browser
      // owns connection timing there and the receive timeouts still apply.
      connectTimeout: kIsWeb ? null : const Duration(seconds: 10),
      receiveTimeout: const Duration(seconds: 30),
    ),
  );
  // Dio's own adapter drops an idle connection after 3 s, so a reader who
  // pauses between positions pays a fresh TCP + TLS handshake (plus the
  // proxy hop) on the next explorer request. A minute of idle keep-alive
  // covers ordinary reading pauses; the socket still closes the moment the
  // server closes its end.
  // The web build keeps Dio's default browser adapter (dart:io's HttpClient
  // does not exist there); the browser manages its own keep-alive.
  if (!kIsWeb) {
    dio.httpClientAdapter = IOHttpClientAdapter(
      createHttpClient:
          () => HttpClient()..idleTimeout = const Duration(seconds: 60),
    );
  }
  return GamebaseRepository(
    dio,
    collectionRewardToken:
        !kIsWeb
            ? null
            : () {
              final pass = ref.read(verifiedCollectionPassProvider);
              if (pass == null) return null;
              return pass.tokenFor(
                Supabase.instance.client.auth.currentSession?.user.id,
              );
            },
  );
});
