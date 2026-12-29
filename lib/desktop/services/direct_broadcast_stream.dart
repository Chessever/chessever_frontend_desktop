import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:chessever/desktop/services/direct_broadcast_reconciler.dart';
import 'package:chessever/desktop/services/direct_broadcast_transport.dart';
import 'package:chessever/providers/live_stream_lifecycle_provider.dart';
import 'package:chessever/repository/supabase/game/game_stream_repository.dart';
import 'package:chessever/repository/supabase/group_broadcast/group_broadcast.dart';
import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart'
    show GameStatus;
import 'package:chessever/web/direct_stream_switch.dart';
import 'package:chessever/web/web_mount.dart';
import 'package:clock/clock.dart';
import 'package:flutter/foundation.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';

/// Origin for direct broadcast NDJSON round streams (`chessever_direct` only).
const String directBroadcastStreamBaseUrl =
    'https://api.broadcast.chessever.com';

/// Effective on/off state for direct broadcast streaming. Combines the build
/// flag, the HTML meta tag injected by `web_worker/index.js`, and the JSON
/// `directStream: false` switch carried by `/api/events/directory`,
/// `/api/live` and `/api/direct-stream`.
final directBroadcastStreamEnabledProvider = StateProvider<bool>(
  (ref) => directStreamSwitchDefault(),
);

/// Updates [directBroadcastStreamEnabledProvider] from a Worker JSON response.
/// Never turns streaming back on if the build or HTML meta switch turned it off.
void syncDirectBroadcastRemoteSwitch(Ref ref, {required bool enabled}) {
  final next = enabled && directStreamSwitchDefault();
  try {
    final notifier = ref.read(directBroadcastStreamEnabledProvider.notifier);
    if (notifier.state != next) {
      notifier.state = next;
    }
  } on StateError {
    // Provider scope was disposed before the response finished.
  }
}

final directBroadcastTransportProvider = Provider<DirectBroadcastTransport>(
  (ref) => createDirectBroadcastTransport(),
);

final directBroadcastEligibilityProvider = Provider<DirectBroadcastEligibility>(
  (ref) => DirectBroadcastEligibility(),
);

final directBroadcastStreamHubProvider = Provider<DirectBroadcastStreamHub>((
  ref,
) {
  final hub = DirectBroadcastStreamHub(
    transport: ref.read(directBroadcastTransportProvider),
    eligibility: ref.read(directBroadcastEligibilityProvider),
    enabled: ref.read(directBroadcastStreamEnabledProvider),
    lifecycleActive: ref.read(liveGameStreamingLifecycleProvider),
    readSwitch: () async {
      const path = '/api/direct-stream';
      final response = await http
          .get(
            kIsWeb
                ? webOwnUrl(Uri.base, path, webMountPath)
                : Uri.https(chesseverComHost, path),
          )
          .timeout(const Duration(seconds: 10));
      if (response.statusCode != 200) return;
      final answer = jsonDecode(response.body);
      if (answer case {'directStream': final bool enabled}) {
        syncDirectBroadcastRemoteSwitch(ref, enabled: enabled);
      }
    },
  );
  ref.listen<bool>(
    directBroadcastStreamEnabledProvider,
    (_, next) => hub.setEnabled(next),
  );
  ref.listen<bool>(
    liveGameStreamingLifecycleProvider,
    (_, next) => hub.setLifecycleActive(next),
  );
  ref.onDispose(hub.dispose);
  return hub;
});

/// One board update inside a `snapshot` or `d` NDJSON frame.
@immutable
class DirectBoardDelta {
  const DirectBoardDelta({
    required this.id,
    required this.ply,
    this.boardNr,
    this.fen,
    this.hasLastMove = false,
    this.lastMove,
    this.status,
    this.clockWhiteSeconds,
    this.clockBlackSeconds,
    this.hasMoveTime = false,
    this.moveTimeMs,
    this.thinkTimeSeconds,
    this.whiteName,
    this.blackName,
    this.corrected = false,
    this.details,
  });

  final String id;
  final int ply;
  final int? boardNr;
  final String? fen;
  final bool hasLastMove;
  final String? lastMove;
  final String? status;
  final int? clockWhiteSeconds;
  final int? clockBlackSeconds;
  final bool hasMoveTime;
  final int? moveTimeMs;
  final int? thinkTimeSeconds;
  final String? whiteName;
  final String? blackName;
  final bool corrected;
  final Map<String, dynamic>? details;

  LiveGameUpdate toLiveGameUpdate({
    required bool isSnapshot,
    required bool isCorrection,
  }) {
    Object? players;
    final detailPlayers = details?['players'];
    if (detailPlayers is List &&
        detailPlayers.length >= 2 &&
        detailPlayers[0] is Map &&
        detailPlayers[1] is Map) {
      players = detailPlayers;
    } else if ((whiteName != null && whiteName!.trim().isNotEmpty) ||
        (blackName != null && blackName!.trim().isNotEmpty)) {
      players = <Map<String, dynamic>>[
        <String, dynamic>{'name': whiteName?.trim() ?? ''},
        <String, dynamic>{'name': blackName?.trim() ?? ''},
      ];
    }

    return LiveGameUpdate(
      gameId: id,
      pgn: null,
      fen: fen,
      lastMove: hasLastMove ? lastMove : null,
      lastMoveTime:
          moveTimeMs != null
              ? DateTime.fromMillisecondsSinceEpoch(
                moveTimeMs!,
                isUtc: true,
              ).toIso8601String()
              : null,
      lastClockWhite: clockWhiteSeconds,
      lastClockBlack: clockBlackSeconds,
      status: status,
      players: players,
      isFullRow: false,
      isDirectStream: true,
      isDirectSnapshot: isSnapshot,
      isDirectCorrection: isCorrection,
      directPly: ply,
      clearLastMove: hasLastMove && lastMove == null,
      clearMoveTime: hasMoveTime && moveTimeMs == null,
    );
  }
}

sealed class DirectBroadcastFrame {
  const DirectBroadcastFrame();
}

final class DirectHelloFrame extends DirectBroadcastFrame {
  const DirectHelloFrame({
    required this.roundId,
    required this.version,
    required this.boards,
    required this.heartbeatMs,
    required this.resumed,
    required this.streamId,
    required this.epoch,
    required this.viewport,
    required this.clamped,
    required this.missing,
    required this.maxViewport,
  });

  final String roundId;
  final int version;
  final int boards;
  final int heartbeatMs;
  final bool resumed;
  final String streamId;
  final int epoch;
  final int viewport;
  final bool clamped;
  final int missing;
  final int maxViewport;
}

final class DirectSnapshotFrame extends DirectBroadcastFrame {
  const DirectSnapshotFrame({required this.version, required this.boards});

  final int version;
  final List<DirectBoardDelta> boards;
}

final class DirectDeltaFrame extends DirectBroadcastFrame {
  const DirectDeltaFrame({required this.version, required this.boards});

  final int version;
  final List<DirectBoardDelta> boards;
}

final class DirectPingFrame extends DirectBroadcastFrame {
  const DirectPingFrame({required this.version, required this.atMs});

  final int version;
  final int atMs;
}

final class DirectByeFrame extends DirectBroadcastFrame {
  const DirectByeFrame({required this.reason});

  final String reason;
}

/// Parses one NDJSON line from `/api/stream/round/<id>`.
/// Returns null for blank/whitespace lines; throws [FormatException] on any
/// malformed JSON, unknown frame type, or invalid field shape.
DirectBroadcastFrame? parseDirectBroadcastFrame(String rawLine) {
  final line = rawLine.trim();
  if (line.isEmpty) return null;
  final decoded = jsonDecode(line);
  if (decoded is! Map) {
    throw const FormatException('Direct broadcast frame must be a JSON object');
  }
  final map = decoded.cast<String, dynamic>();
  final type = map['t'];
  switch (type) {
    case 'hello':
      final roundId = _requireString(map, 'round');
      final streamId = _requireString(map, 'streamId');
      final epoch = _requireInt(map, 'epoch');
      return DirectHelloFrame(
        roundId: roundId,
        version: _optionalInt(map, 'v') ?? 0,
        boards: _optionalInt(map, 'boards') ?? 0,
        heartbeatMs: _optionalInt(map, 'heartbeat') ?? 30000,
        resumed: _optionalBool(map, 'resumed') ?? false,
        streamId: streamId,
        epoch: epoch,
        viewport: _optionalInt(map, 'viewport') ?? 0,
        clamped: _optionalBool(map, 'clamped') ?? false,
        missing: _optionalInt(map, 'missing') ?? 0,
        maxViewport: _optionalInt(map, 'maxViewport') ?? 250,
      );
    case 'snapshot':
      return DirectSnapshotFrame(
        version: _requireInt(map, 'v'),
        boards: _parseBoardList(map['b']),
      );
    case 'd':
      return DirectDeltaFrame(
        version: _requireInt(map, 'v'),
        boards: _parseBoardList(map['b']),
      );
    case 'ping':
      return DirectPingFrame(
        version: _optionalInt(map, 'v') ?? 0,
        atMs: _optionalInt(map, 'at') ?? 0,
      );
    case 'bye':
      final reason = map['reason'];
      if (reason != null && reason is! String) {
        throw const FormatException('Invalid bye.reason field');
      }
      return DirectByeFrame(reason: (reason as String?) ?? '');
    default:
      // Fault G1: ignore unknown future frame types without dropping the line.
      if (type is String && type.isNotEmpty) return null;
      throw FormatException('Missing or invalid direct broadcast frame type: $type');
  }
}

List<DirectBoardDelta> _parseBoardList(Object? raw) {
  if (raw is! List) {
    throw const FormatException('Board list "b" must be a JSON array');
  }
  final out = <DirectBoardDelta>[];
  for (final item in raw) {
    if (item is! Map) {
      throw const FormatException('Board delta entry must be a JSON object');
    }
    final map = item.cast<String, dynamic>();
    final id = _requireString(map, 'id');
    final ply = _requireInt(map, 'ply');
    if (ply < 0) {
      throw FormatException('Board delta ply must be non-negative: $ply');
    }
    final hasLastMove = map.containsKey('lm');
    final lastMove = _optionalString(map, 'lm');
    final hasMoveTime = map.containsKey('mt');
    final moveTimeMs = _optionalInt(map, 'mt');
    final detailsRaw = map['details'];
    if (detailsRaw != null && detailsRaw is! Map) {
      throw const FormatException('Board delta details must be a JSON object');
    }
    out.add(
      DirectBoardDelta(
        id: id,
        ply: ply,
        boardNr: _optionalInt(map, 'n'),
        fen: _optionalString(map, 'fen'),
        hasLastMove: hasLastMove,
        lastMove: lastMove,
        status: _optionalString(map, 'st'),
        clockWhiteSeconds: _optionalInt(map, 'cw'),
        clockBlackSeconds: _optionalInt(map, 'cb'),
        hasMoveTime: hasMoveTime,
        moveTimeMs: moveTimeMs,
        thinkTimeSeconds: _optionalInt(map, 'tt'),
        whiteName: _optionalString(map, 'w'),
        blackName: _optionalString(map, 'bl'),
        corrected: _optionalBool(map, 'corrected') ?? false,
        details:
            detailsRaw == null
                ? null
                : Map<String, dynamic>.from(detailsRaw as Map),
      ),
    );
  }
  return out;
}

String _requireString(Map<String, dynamic> map, String key) {
  final value = map[key];
  if (value is! String || value.isEmpty) {
    throw FormatException('Missing or invalid string field "$key"');
  }
  return value;
}

String? _optionalString(Map<String, dynamic> map, String key) {
  final value = map[key];
  if (value == null) return null;
  if (value is! String) {
    throw FormatException('Invalid string field "$key"');
  }
  return value;
}

int _requireInt(Map<String, dynamic> map, String key) {
  final value = map[key];
  if (value is! num) {
    throw FormatException('Missing or invalid numeric field "$key"');
  }
  return value.round();
}

int? _optionalInt(Map<String, dynamic> map, String key) {
  final value = map[key];
  if (value == null) return null;
  if (value is! num) {
    throw FormatException('Invalid numeric field "$key"');
  }
  return value.round();
}

bool? _optionalBool(Map<String, dynamic> map, String key) {
  final value = map[key];
  if (value == null) return null;
  if (value is! bool) {
    throw FormatException('Invalid boolean field "$key"');
  }
  return value;
}

/// Encodes 1-based board numbers into compact ranges (`1-12,15,20-25`).
/// Drops non-positive numbers, deduplicates, sorts ascending, and caps at
/// [maxBoards]. Returns null when nothing valid remains.
String? encodeDirectBoardRanges(
  Iterable<int> boardNumbers, {
  int maxBoards = 250,
}) {
  if (maxBoards <= 0) return null;
  final sorted =
      boardNumbers.where((n) => n > 0).toSet().toList(growable: false)..sort();
  if (sorted.isEmpty) return null;
  final capped =
      sorted.length > maxBoards ? sorted.sublist(0, maxBoards) : sorted;
  final ranges = <String>[];
  var start = capped.first;
  var end = start;
  for (var i = 1; i < capped.length; i++) {
    final current = capped[i];
    if (current == end + 1) {
      end = current;
    } else {
      ranges.add(start == end ? '$start' : '$start-$end');
      start = current;
      end = current;
    }
  }
  ranges.add(start == end ? '$start' : '$start-$end');
  return ranges.join(',');
}

const List<Duration> _reconnectBaseDelays = <Duration>[
  Duration(seconds: 1),
  Duration(seconds: 2),
  Duration(seconds: 4),
  Duration(seconds: 8),
  Duration(seconds: 15),
  Duration(seconds: 30),
  Duration(seconds: 60),
];

/// Growing pause with jitter for reconnects. When [overloaded] is true (for
/// example 429 or 503), starts at the >= 4 s step (and respects [retryAfterSeconds]).
Duration directStreamReconnectDelay(
  int attempt, {
  int? retryAfterSeconds,
  bool overloaded = false,
  Random? random,
}) {
  final effectiveAttempt =
      overloaded ? max(attempt + 2, 2) : max(attempt, 0);
  final index =
      effectiveAttempt < _reconnectBaseDelays.length
          ? effectiveAttempt
          : _reconnectBaseDelays.length - 1;
  final baseMs = _reconnectBaseDelays[index].inMilliseconds;
  final jitter = 0.75 + 0.5 * (random ?? Random()).nextDouble();
  var delayMs = (baseMs * jitter).round();
  if (overloaded && delayMs < 4000) {
    delayMs = 4000;
  }
  if (retryAfterSeconds != null && retryAfterSeconds > 0) {
    final floorMs = retryAfterSeconds * 1000;
    if (delayMs < floorMs) {
      delayMs = floorMs;
    }
  }
  return Duration(milliseconds: delayMs);
}

/// Checks whether a round belongs to a `group_broadcasts.broadcast_writer ==
/// 'chessever_direct'` event. Caches definitive answers permanently and
/// transient errors only for [errorCooldown]. Fails closed (`false`) on error
/// or uninitialized client.
class DirectBroadcastEligibility {
  DirectBroadcastEligibility({
    Future<bool> Function(String roundId, String? tourId)? resolver,
    this.errorCooldown = const Duration(minutes: 1),
  }) : _resolver = resolver;

  final Future<bool> Function(String roundId, String? tourId)? _resolver;
  final Duration errorCooldown;
  final Map<String, bool> _roundCache = {};
  final Map<String, bool> _tourCache = {};
  final Map<String, DateTime> _errorUntil = {};
  final Map<String, Future<bool>> _inFlight = {};

  String _errorKey(String rId, String? tId) =>
      (tId != null && tId.isNotEmpty) ? 't:$tId|r:$rId' : 'r:$rId';

  /// Seeds a known `roundId` -> `broadcast_writer` mapping from API payloads.
  void seedRoundWriter(String roundId, String? writer) {
    final id = roundId.trim();
    if (id.isEmpty) return;
    _roundCache[id] = writer == GroupBroadcast.chesseverDirectWriter;
    _errorUntil.remove('r:$id');
  }

  /// Seeds a known `tourId` -> `broadcast_writer` mapping from API payloads.
  void seedTourWriter(String tourId, String? writer) {
    final id = tourId.trim();
    if (id.isEmpty) return;
    _tourCache[id] = writer == GroupBroadcast.chesseverDirectWriter;
  }

  bool hasDefinitiveAnswer(String roundId, {String? tourId}) {
    final rId = roundId.trim();
    if (rId.isNotEmpty && _roundCache.containsKey(rId)) return true;
    final tId = tourId?.trim();
    if (tId != null && tId.isNotEmpty && _tourCache.containsKey(tId)) {
      return true;
    }
    return false;
  }

  bool? cachedEligibility(String roundId, {String? tourId}) {
    final rId = roundId.trim();
    if (rId.isNotEmpty && _roundCache.containsKey(rId)) {
      return _roundCache[rId];
    }
    final tId = tourId?.trim();
    if (tId != null && tId.isNotEmpty && _tourCache.containsKey(tId)) {
      return _tourCache[tId];
    }
    final key = _errorKey(rId, tId);
    final until = _errorUntil[key] ?? _errorUntil['r:$rId'];
    if (until != null) {
      if (clock.now().isBefore(until)) return false;
      _errorUntil.remove(key);
      _errorUntil.remove('r:$rId');
    }
    return null;
  }

  Future<bool> isEligible(String roundId, {String? tourId}) {
    final rId = roundId.trim();
    final tId = tourId?.trim();
    if (rId.isEmpty) return Future<bool>.value(false);
    final cached = cachedEligibility(rId, tourId: tId);
    if (cached != null) return Future<bool>.value(cached);
    final key = _errorKey(rId, tId);
    return _inFlight.putIfAbsent(key, () async {
      try {
        final allowed = await (_resolver ?? _querySupabase)(rId, tId);
        _errorUntil.remove(key);
        _errorUntil.remove('r:$rId');
        _roundCache[rId] = allowed;
        if (tId != null && tId.isNotEmpty) _tourCache[tId] = allowed;
        return allowed;
      } catch (_) {
        _errorUntil[key] = clock.now().add(errorCooldown);
        return false;
      } finally {
        _inFlight.remove(key);
      }
    });
  }

  static Future<bool> _querySupabase(String roundId, String? tourId) async {
    final SupabaseClient client;
    try {
      client = Supabase.instance.client;
    } catch (_) {
      return false;
    }
    if (tourId != null && tourId.isNotEmpty) {
      final row =
          await client
              .from('tours')
              .select('id,group_broadcasts(broadcast_writer)')
              .eq('id', tourId)
              .maybeSingle();
      if (row != null) {
        return _extractWriter(row['group_broadcasts']) ==
            GroupBroadcast.chesseverDirectWriter;
      }
    }
    final roundRow =
        await client
            .from('rounds')
            .select(
              'id,tour_id,tours!rounds_tour_id_fkey(id,group_broadcasts(broadcast_writer))',
            )
            .eq('id', roundId)
            .maybeSingle();
    if (roundRow == null) return false;
    final tour = roundRow['tours'];
    final tourMap =
        tour is Map
            ? tour
            : (tour is List && tour.isNotEmpty && tour.first is Map
                ? tour.first as Map
                : null);
    if (tourMap == null) return false;
    return _extractWriter(tourMap['group_broadcasts']) ==
        GroupBroadcast.chesseverDirectWriter;
  }

  static String? _extractWriter(Object? raw) {
    if (raw is Map) return raw['broadcast_writer']?.toString();
    if (raw is List && raw.isNotEmpty && raw.first is Map) {
      return (raw.first as Map)['broadcast_writer']?.toString();
    }
    return null;
  }
}

/// One retained direct-stream move entry kept per game so an open board can
/// replay accepted moves immediately after a database load or gap read closes.
@immutable
class DirectStreamMoveRecord {
  const DirectStreamMoveRecord({
    required this.gameId,
    required this.ply,
    required this.epoch,
    required this.version,
    this.uci,
    this.fen,
    this.clockWhiteSeconds,
    this.clockBlackSeconds,
    this.status,
    this.lastMoveTime,
  });

  final String gameId;
  final int ply;
  final int epoch;
  final int version;
  final String? uci;
  final String? fen;
  final int? clockWhiteSeconds;
  final int? clockBlackSeconds;
  final String? status;
  final String? lastMoveTime;

  LiveGameUpdate toLiveGameUpdate() => LiveGameUpdate(
    gameId: gameId,
    fen: fen,
    lastMove: uci,
    lastMoveTime: lastMoveTime,
    lastClockWhite: clockWhiteSeconds,
    lastClockBlack: clockBlackSeconds,
    status: status,
    isFullRow: false,
    isDirectStream: true,
    isDirectCorrection: false,
    directPly: ply,
  );
}

/// Handle returned by [DirectBroadcastStreamHub.subscribeRound].
class DirectRoundSubscription {
  DirectRoundSubscription._(this._hub, this._session, this._listener);

  final DirectBroadcastStreamHub _hub;
  final _RoundSession _session;
  final _RoundListener _listener;
  bool _cancelled = false;

  void updateViewport(
    Set<int> boardNrs,
    Set<String> gameIds, {
    Set<String> finishedGameIds = const {},
  }) {
    if (_cancelled) return;
    _listener.boardNrs = Set<int>.of(boardNrs);
    _listener.gameIds = Set<String>.of(gameIds);
    _listener.finishedGameIds = Set<String>.of(finishedGameIds);
    _hub._onListenerViewportChanged(_session);
  }

  void cancel() {
    if (_cancelled) return;
    _cancelled = true;
    _hub._removeListener(_session, _listener);
  }
}

/// Shared tab-wide manager for direct broadcast NDJSON round streams.
///
/// Enforces:
/// - strict `chessever_direct` eligibility
/// - at most [maxOpenStreams] open connections per tab
/// - immediate teardown when hidden or remotely switched off
/// - per-game coverage tracking (uncovered boards after an empty or partial
///   snapshot remain on Supabase and trigger jittered full-snapshot retries)
/// - changed-epoch full-snapshot reconnect (never trusts a partial `?since=`
///   resume across server restarts)
/// - Rule 3 takeback/ply guards
class DirectBroadcastStreamHub {
  DirectBroadcastStreamHub({
    required this.transport,
    required this.eligibility,
    this.baseUrl = directBroadcastStreamBaseUrl,
    bool enabled = true,
    bool lifecycleActive = true,
    Random? random,
    this.maxOpenStreams = 3,
    this.defaultSilenceTimeout = const Duration(seconds: 45),
    this.viewportDebounce = const Duration(seconds: 1),
    this.initialViewportDebounce = const Duration(milliseconds: 200),
    this.initialViewportWindow = const Duration(seconds: 2),
    this.uncoveredRetryBase = const Duration(seconds: 6),
    this.uncoveredRetryMax = const Duration(seconds: 30),
    this.maxUncoveredRetries = 4,
    this.postHelloSnapshotGrace = const Duration(milliseconds: 500),
    this.directProtectionWindow = const Duration(seconds: 60),
    this.stableConnectionWindow = const Duration(seconds: 30),
    this.readSwitch,
  }) : _enabled = enabled,
       _lifecycleActive = lifecycleActive,
       _random = random ?? Random();

  final DirectBroadcastTransport transport;
  final DirectBroadcastEligibility eligibility;
  final String baseUrl;
  final Random _random;
  final int maxOpenStreams;
  final Duration defaultSilenceTimeout;
  final Duration viewportDebounce;
  final Duration initialViewportDebounce;
  final Duration initialViewportWindow;
  final Duration uncoveredRetryBase;
  final Duration uncoveredRetryMax;
  final int maxUncoveredRetries;
  final Duration postHelloSnapshotGrace;
  final Duration directProtectionWindow;
  final Duration stableConnectionWindow;

  bool _enabled;
  bool _lifecycleActive;
  bool _disposed = false;
  int _activitySeq = 0;

  static const int maxRetainedMovesPerGame = 32;

  /// Asks the site whether the stream is still wanted. An open tab hears of
  /// the off switch this way: every [switchEvery] while it shows live games,
  /// and when a line opens again.
  final Future<void> Function()? readSwitch;
  static const Duration switchEvery = Duration(minutes: 5);
  static const Duration _switchGap = Duration(minutes: 1);
  DateTime _switchReadAt = clock.now();
  Timer? _switchTimer;

  void _readSwitch() {
    final read = readSwitch;
    final now = clock.now();
    if (read == null ||
        _disposed ||
        !_lifecycleActive ||
        !_sessions.values.any((session) => session.eligible == true) ||
        now.difference(_switchReadAt).abs() < _switchGap) {
      return;
    }
    _switchReadAt = now;
    // Without an answer everything stays as it is.
    unawaited(read().catchError((_) {}));
  }

  final Map<String, _RoundSession> _sessions = {};
  final Map<String, DirectStreamGameState> _streamStates = {};
  final Map<String, List<DirectStreamMoveRecord>> _recentMoves = {};

  bool get isStreamingPermitted => !_disposed && _enabled && _lifecycleActive;

  /// Last accepted stream state for [gameId], kept separate from DB rows.
  DirectStreamGameState? streamStateForGame(String gameId) =>
      _streamStates[gameId];

  /// Retained accepted moves for [gameId], ordered ascending by ply and
  /// optionally filtered to entries with `ply > afterPly`.
  List<DirectStreamMoveRecord> recentMovesForGame(
    String gameId, {
    int afterPly = -1,
  }) {
    final list = _recentMoves[gameId];
    if (list == null || list.isEmpty) return const <DirectStreamMoveRecord>[];
    if (afterPly < 0) return List<DirectStreamMoveRecord>.unmodifiable(list);
    return List<DirectStreamMoveRecord>.unmodifiable(
      list.where((record) => record.ply > afterPly),
    );
  }

  void _recordRecentMove({
    required DirectStreamGameState state,
    required String? uci,
    required bool isCorrection,
  }) {
    if (state.ply <= 0) {
      if (isCorrection) _recentMoves.remove(state.gameId);
      return;
    }
    final list = _recentMoves.putIfAbsent(
      state.gameId,
      () => <DirectStreamMoveRecord>[],
    );
    var effectiveUci = (uci != null && uci.trim().isNotEmpty) ? uci.trim() : null;
    if (effectiveUci == null && state.fen != null) {
      final stateKey = directPositionKey(state.fen);
      if (stateKey != null) {
        for (final existing in list) {
          if (existing.ply == state.ply &&
              existing.uci != null &&
              directPositionKey(existing.fen) == stateKey) {
            effectiveUci = existing.uci;
            break;
          }
        }
      }
    }
    list.removeWhere((record) => record.ply >= state.ply);
    list.add(
      DirectStreamMoveRecord(
        gameId: state.gameId,
        ply: state.ply,
        epoch: state.epoch,
        version: state.version,
        uci: effectiveUci,
        fen: state.fen,
        clockWhiteSeconds: state.clockWhiteSeconds,
        clockBlackSeconds: state.clockBlackSeconds,
        status: state.status,
        lastMoveTime: state.lastMoveTime,
      ),
    );
    if (list.length > maxRetainedMovesPerGame) {
      list.removeRange(0, list.length - maxRetainedMovesPerGame);
    }
  }

  /// Takes over [state] from a database row that is ahead of the stream.
  void advanceStreamStateForGame(DirectStreamGameState state) {
    if (_streamStates.containsKey(state.gameId)) {
      _streamStates[state.gameId] = state;
    }
  }

  /// Clears the retained stream state after handing control back to Postgres
  /// or completing a confirmed read.
  void clearStreamStateForGame(String gameId) {
    _streamStates.remove(gameId);
    _recentMoves.remove(gameId);
  }

  /// Latest stream ply seen on an active covered connection for [gameId].
  int? latestPlyForGame(String gameId) {
    if (!isGameStreamAlive(gameId)) return null;
    return _streamStates[gameId]?.ply;
  }

  /// True while [gameId] is actively covered by a healthy stream OR within
  /// [directProtectionWindow] of the last accepted stream message.
  bool isDirectPositionProtected(String gameId, {DateTime? now}) {
    final state = _streamStates[gameId];
    if (state == null) return false;
    return state.isProtected(
      streamAlive: isGameStreamAlive(gameId),
      now: now ?? clock.now(),
      protectionWindow: directProtectionWindow,
    );
  }

  /// True ONLY when [gameId]'s round has an open healthy connection that has
  /// received `hello` AND has already delivered a `snapshot` or `d` frame for
  /// [gameId] in the current connection/epoch (or restored across a same-epoch
  /// `resumed: true` reconnect).
  bool isGameStreamAlive(String gameId) {
    if (!isStreamingPermitted || gameId.isEmpty) return false;
    for (final session in _sessions.values) {
      if (session.isAliveForGame(gameId)) return true;
    }
    return false;
  }

  /// Registers a listener for [roundId]. Safe to call multiple times for the
  /// same round (one shared HTTP stream serves all listeners).
  DirectRoundSubscription subscribeRound({
    required String roundId,
    String? tourId,
    required Set<int> boardNrs,
    required Set<String> gameIds,
    Set<String> finishedGameIds = const {},
    required void Function(LiveGameUpdate) onDelta,
  }) {
    final normalizedRoundId = roundId.trim();
    final session = _sessions.putIfAbsent(
      normalizedRoundId,
      () => _RoundSession(this, normalizedRoundId),
    );
    if (tourId != null && tourId.trim().isNotEmpty) {
      session.tourId ??= tourId.trim();
    }
    final listener = _RoundListener(
      boardNrs: Set<int>.of(boardNrs),
      gameIds: Set<String>.of(gameIds),
      finishedGameIds: Set<String>.of(finishedGameIds),
      onDelta: onDelta,
    );
    session.listeners.add(listener);
    if (readSwitch != null) {
      _switchTimer ??= Timer.periodic(switchEvery, (_) => _readSwitch());
    }
    session.activitySeq = ++_activitySeq;
    _ensureEligibilityAndReconcile(session);
    session.syncViewport();
    return DirectRoundSubscription._(this, session, listener);
  }

  void setEnabled(bool enabled) {
    if (_enabled == enabled) return;
    _enabled = enabled;
    _reconcileOpenStreams();
  }

  void setLifecycleActive(bool active) {
    if (_lifecycleActive == active) return;
    _lifecycleActive = active;
    _reconcileOpenStreams();
  }

  void _onListenerViewportChanged(_RoundSession session) {
    session.activitySeq = ++_activitySeq;
    session.syncViewport();
    _ensureEligibilityAndReconcile(session);
  }

  void _removeListener(_RoundSession session, _RoundListener listener) {
    session.listeners.remove(listener);
    if (session.listeners.isEmpty) {
      session.dispose();
      _sessions.remove(session.roundId);
    } else {
      session.syncViewport();
    }
    _reconcileOpenStreams();
  }

  void _ensureEligibilityAndReconcile(_RoundSession session) {
    if (_disposed || session.disposed || session.unsupported) return;
    if (session.eligible == null) {
      final cached = eligibility.cachedEligibility(
        session.roundId,
        tourId: session.tourId,
      );
      if (cached != null) {
        if (eligibility.hasDefinitiveAnswer(
          session.roundId,
          tourId: session.tourId,
        )) {
          session.eligible = cached;
        } else {
          session.scheduleEligibilityRecheck(eligibility.errorCooldown);
        }
      } else if (!session.checkingEligibility) {
        session.checkingEligibility = true;
        unawaited(
          eligibility
              .isEligible(session.roundId, tourId: session.tourId)
              .then((allowed) {
                session.checkingEligibility = false;
                if (_disposed || session.disposed) return;
                if (eligibility.hasDefinitiveAnswer(
                  session.roundId,
                  tourId: session.tourId,
                )) {
                  session.eligible = allowed;
                  _reconcileOpenStreams();
                } else {
                  session.scheduleEligibilityRecheck(eligibility.errorCooldown);
                }
              }),
        );
      }
    }
    _reconcileOpenStreams();
  }

  void _reconcileOpenStreams() {
    if (!isStreamingPermitted) {
      for (final session in _sessions.values) {
        session.pause();
      }
      return;
    }

    final candidates =
        _sessions.values
            .where(
              (s) =>
                  !s.disposed &&
                  !s.unsupported &&
                  s.eligible == true &&
                  s.hasRequestedBoards,
            )
            .toList(growable: false)
          ..sort((a, b) => b.activitySeq.compareTo(a.activitySeq));

    final keepOpen = <String>{
      for (final session in candidates.take(maxOpenStreams)) session.roundId,
    };

    for (final session in _sessions.values) {
      if (keepOpen.contains(session.roundId)) {
        session.activate();
      } else {
        session.pause();
      }
    }
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _switchTimer?.cancel();
    for (final session in _sessions.values.toList(growable: false)) {
      session.dispose();
    }
    _sessions.clear();
    _streamStates.clear();
    _recentMoves.clear();
  }
}

class _RoundListener {
  _RoundListener({
    required this.boardNrs,
    required this.gameIds,
    required this.finishedGameIds,
    required this.onDelta,
  });

  Set<int> boardNrs;
  Set<String> gameIds;
  Set<String> finishedGameIds;
  final void Function(LiveGameUpdate) onDelta;
}

class _RoundSession {
  _RoundSession(this.hub, this.roundId);

  final DirectBroadcastStreamHub hub;
  final String roundId;
  String? tourId;
  int activitySeq = 0;

  final List<_RoundListener> listeners = [];
  bool? eligible;
  bool checkingEligibility = false;
  bool unsupported = false;
  bool active = false;
  bool disposed = false;

  int? _lastEpoch;
  int _lastV = 0;
  int? _lastCoveredEpoch;
  bool _forceFullSnapshot = false;
  bool _hasHello = false;
  bool _awaitingPostReconnectSnapshot = true;
  String? _streamId;
  String? _activeViewportBoards;
  String? _inFlightViewportBoards;
  bool _hasSentViewportPost = false;
  DateTime? _connectedAt;
  int _connectionGen = 0;
  int _reconnectAttempt = 0;
  int _uncoveredRetryAttempt = 0;
  bool _connecting = false;

  DirectBroadcastStreamConnection? _connection;
  StreamSubscription<String>? _lineSub;
  Timer? _reconnectTimer;
  Timer? _silenceTimer;
  Timer? _viewportTimer;
  Timer? _uncoveredRetryTimer;
  Timer? _snapshotGraceTimer;
  Timer? _eligibilityRecheckTimer;
  Set<String>? _gaveUpUncoveredGameIds;

  final Set<String> _coveredGameIds = {};
  final Set<String> _lastCoveredGameIds = {};
  final Set<int> _coveredBoardNrs = {};
  final Set<String> _streamFinishedGameIds = {};

  Set<int> get _mergedBoardNrs => {
    for (final listener in listeners) ...listener.boardNrs,
  };

  Set<String> get _requestedGameIds => {
    for (final listener in listeners)
      if (listener.boardNrs.any((n) => n > 0)) ...listener.gameIds,
  };

  bool _isGameFinished(String gameId) =>
      _streamFinishedGameIds.contains(gameId) ||
      listeners.any((l) => l.finishedGameIds.contains(gameId));

  Set<String> get _uncoveredOngoingGameIds => {
    for (final id in _requestedGameIds)
      if (!_coveredGameIds.contains(id) && !_isGameFinished(id)) id,
  };

  void scheduleEligibilityRecheck(Duration delay) {
    if (disposed || eligible != null || _eligibilityRecheckTimer != null) {
      return;
    }
    _eligibilityRecheckTimer = Timer(delay, () {
      _eligibilityRecheckTimer = null;
      if (disposed || eligible != null) return;
      hub._ensureEligibilityAndReconcile(this);
    });
  }

  bool get hasRequestedBoards => encodeDirectBoardRanges(_mergedBoardNrs) != null;

  bool isAliveForGame(String gameId) =>
      active &&
      !disposed &&
      !unsupported &&
      _hasHello &&
      _connection != null &&
      _coveredGameIds.contains(gameId);

  void activate() {
    if (disposed || unsupported) return;
    active = true;
    if (_connection == null && !_connecting && _reconnectTimer == null) {
      _open();
    }
  }

  void pause() {
    active = false;
    _cancelTimers();
    _closeConnection(clearCoverage: true);
  }

  void dispose() {
    if (disposed) return;
    disposed = true;
    active = false;
    _eligibilityRecheckTimer?.cancel();
    _eligibilityRecheckTimer = null;
    _cancelTimers();
    _closeConnection(clearCoverage: true);
    listeners.clear();
  }

  void _postViewportNow(int gen, String boards) {
    final streamId = _streamId;
    if (!active || disposed || !_hasHello || streamId == null) return;
    final pruneCoverage = listeners.every((l) => l.gameIds.isNotEmpty);
    final requestedGameIds = Set<String>.of(_requestedGameIds);
    _hasSentViewportPost = true;
    _inFlightViewportBoards = boards;
    final uri = Uri.parse('${hub.baseUrl}/api/stream/viewport');
    unawaited(
      hub.transport
          .postViewport(uri, streamId: streamId, boards: boards)
          .catchError((_) => false)
          .then((ok) {
            if (!active || disposed || gen != _connectionGen) return;
            if (_inFlightViewportBoards == boards) {
              _inFlightViewportBoards = null;
            }
            if (ok) {
              _activeViewportBoards = boards;
              if (pruneCoverage && requestedGameIds.isNotEmpty) {
                _coveredGameIds.retainAll(requestedGameIds);
                _lastCoveredGameIds.retainAll(requestedGameIds);
              }
              final latest = encodeDirectBoardRanges(_mergedBoardNrs);
              if (latest != null &&
                  latest != _activeViewportBoards &&
                  _viewportTimer == null &&
                  _inFlightViewportBoards == null) {
                syncViewport();
              }
            } else {
              _closeConnection(clearCoverage: true);
              _open();
            }
          }),
    );
  }

  void syncViewport() {
    if (!active || disposed || unsupported) return;
    if (_gaveUpUncoveredGameIds != null) {
      final hasNewOngoing = _uncoveredOngoingGameIds.any(
        (id) => !_gaveUpUncoveredGameIds!.contains(id),
      );
      if (hasNewOngoing) {
        _gaveUpUncoveredGameIds = null;
        _uncoveredRetryAttempt = 0;
      }
    }
    final encoded = encodeDirectBoardRanges(_mergedBoardNrs);
    if (encoded == null) {
      _cancelTimers();
      _closeConnection(clearCoverage: true);
      return;
    }
    if ((encoded == _activeViewportBoards && _inFlightViewportBoards == null) ||
        (_inFlightViewportBoards != null &&
            encoded == _inFlightViewportBoards)) {
      _viewportTimer?.cancel();
      _viewportTimer = null;
      return;
    }
    if (_connection == null && !_connecting) {
      if (_reconnectTimer == null) _open();
      return;
    }
    if (!_hasHello || _streamId == null) return;
    final useInitialDebounce =
        !_hasSentViewportPost &&
        _connectedAt != null &&
        clock.now().difference(_connectedAt!) <= hub.initialViewportWindow;
    final delay =
        useInitialDebounce
            ? hub.initialViewportDebounce
            : hub.viewportDebounce;
    _viewportTimer?.cancel();
    _viewportTimer = Timer(delay, () {
      _viewportTimer = null;
      if (!active || disposed || !_hasHello || _streamId == null) return;
      final latestBoards = encodeDirectBoardRanges(_mergedBoardNrs);
      if (latestBoards == null ||
          latestBoards == _activeViewportBoards ||
          latestBoards == _inFlightViewportBoards) {
        return;
      }
      _postViewportNow(_connectionGen, latestBoards);
    });
  }

  void _open() {
    if (!active || disposed || unsupported || !hub.isStreamingPermitted) return;
    final boards = encodeDirectBoardRanges(_mergedBoardNrs);
    if (boards == null) return;
    hub._readSwitch();
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    _uncoveredRetryTimer?.cancel();
    _uncoveredRetryTimer = null;

    final gen = ++_connectionGen;
    final sentSince =
        (!_forceFullSnapshot && _lastV > 0 && _lastEpoch != null) ? _lastV : 0;
    final sentEpoch = sentSince > 0 ? _lastEpoch : null;
    final query = <String, String>{
      'boards': boards,
      if (sentSince > 0) 'since': '$sentSince',
      if (sentEpoch != null) 'epoch': '$sentEpoch',
    };
    final uri = Uri.parse(
      '${hub.baseUrl}/api/stream/round/${Uri.encodeComponent(roundId)}',
    ).replace(queryParameters: query);

    _connecting = true;
    _hasHello = false;
    _awaitingPostReconnectSnapshot = true;
    _streamId = null;
    _activeViewportBoards = boards;
    _coveredGameIds.clear();
    _coveredBoardNrs.clear();

    unawaited(() async {
      try {
        final conn = await hub.transport.open(uri);
        if (!active || disposed || gen != _connectionGen) {
          await conn.close();
          return;
        }
        _connecting = false;
        _connection = conn;
        _armSilenceTimer(gen, hub.defaultSilenceTimeout);
        _lineSub = conn.lines.listen(
          (line) => _onLine(gen, line, sentSince: sentSince),
          onError: (_) => _handleDrop(gen),
          onDone: () => _handleDrop(gen),
          cancelOnError: true,
        );
      } on DirectBroadcastHttpException catch (error) {
        if (gen != _connectionGen) return;
        _connecting = false;
        if (error.statusCode == 404) {
          unsupported = true;
          _cancelTimers();
          _closeConnection(clearCoverage: true);
          return;
        }
        _handleDrop(
          gen,
          overloaded: error.statusCode == 429 || error.statusCode == 503,
          retryAfterSeconds: error.retryAfterSeconds,
        );
      } catch (_) {
        if (gen != _connectionGen) return;
        _connecting = false;
        _handleDrop(gen);
      }
    }());
  }

  void _onLine(int gen, String line, {required int sentSince}) {
    if (!active || disposed || gen != _connectionGen) return;
    final DirectBroadcastFrame? frame;
    try {
      frame = parseDirectBroadcastFrame(line);
    } on FormatException {
      _handleDrop(gen);
      return;
    }
    if (frame == null) return;

    switch (frame) {
      case DirectHelloFrame():
        // Point 2 + live server bug #2: resuming with ?since=&epoch= across a
        // restart. Old servers (`resumed: true` with changed epoch) may return
        // only part of the round, so force a clean full-snapshot reconnect.
        // Newer servers refuse the resume (`resumed: false`) and send a full
        // snapshot on this connection.
        if (_lastEpoch != null && frame.epoch != _lastEpoch && sentSince > 0) {
          if (frame.resumed) {
            _lastEpoch = frame.epoch;
            _lastV = 0;
            _lastCoveredEpoch = null;
            _lastCoveredGameIds.clear();
            _forceFullSnapshot = true;
            _closeConnection(clearCoverage: true);
            _open();
            return;
          }
          _lastV = 0;
          _lastCoveredEpoch = null;
          _lastCoveredGameIds.clear();
          _coveredGameIds.clear();
          _coveredBoardNrs.clear();
          _awaitingPostReconnectSnapshot = true;
        } else if (_lastEpoch != null && frame.epoch != _lastEpoch) {
          _lastV = 0;
          _lastCoveredEpoch = null;
          _lastCoveredGameIds.clear();
          _coveredGameIds.clear();
          _coveredBoardNrs.clear();
        }
        final wasHello = _hasHello;
        _lastEpoch = frame.epoch;
        _forceFullSnapshot = false;
        _hasHello = true;
        _streamId = frame.streamId;
        if (!wasHello) {
          // Fault G2: track connection start instead of resetting backoff here;
          // backoff only resets after staying alive for stableConnectionWindow.
          _connectedAt = clock.now();
        }
        // Fault F: on resumed: true in the same epoch, restore coverage for
        // boards that did not receive a new move during the short break.
        if (frame.resumed && frame.epoch == _lastCoveredEpoch) {
          _coveredGameIds.addAll(
            _lastCoveredGameIds.intersection(_requestedGameIds),
          );
          _awaitingPostReconnectSnapshot = false;
        } else if (!frame.resumed && !wasHello) {
          _lastCoveredEpoch = null;
          _lastCoveredGameIds.clear();
        }
        final heartbeatMs = (frame.heartbeatMs * 1.5).round();
        final timeout =
            heartbeatMs > hub.defaultSilenceTimeout.inMilliseconds
                ? Duration(milliseconds: heartbeatMs)
                : hub.defaultSilenceTimeout;
        _armSilenceTimer(gen, timeout);
        // Fault E: send boards added while the line was opening immediately.
        final wished = encodeDirectBoardRanges(_mergedBoardNrs);
        if (wished != null &&
            wished != _activeViewportBoards &&
            wished != _inFlightViewportBoards) {
          _postViewportNow(gen, wished);
        }
        // Point 4 + Point 9: only arm the snapshot grace timer on the first
        // hello of a non-resumed connection with unfinished requested games.
        if (!wasHello) {
          _snapshotGraceTimer?.cancel();
          _snapshotGraceTimer = null;
          if (!frame.resumed &&
              frame.boards > 0 &&
              _uncoveredOngoingGameIds.isNotEmpty) {
            _snapshotGraceTimer = Timer(hub.postHelloSnapshotGrace, () {
              _snapshotGraceTimer = null;
              if (!active || disposed || gen != _connectionGen) return;
              _checkUncoveredBoards(gen);
            });
          }
        }
      case DirectSnapshotFrame():
        _snapshotGraceTimer?.cancel();
        _snapshotGraceTimer = null;
        _armSilenceTimer(gen, hub.defaultSilenceTimeout);
        if (frame.boards.isNotEmpty) {
          _lastV = max(_lastV, frame.version);
        }
        _applyFrameBoards(
          frame.boards,
          version: frame.version,
          isSnapshot: true,
        );
        _awaitingPostReconnectSnapshot = false;
        _checkUncoveredBoards(gen);
      case DirectDeltaFrame():
        _armSilenceTimer(gen, hub.defaultSilenceTimeout);
        _lastV = max(_lastV, frame.version);
        _applyFrameBoards(
          frame.boards,
          version: frame.version,
          isSnapshot: false,
        );
        _checkUncoveredBoards(gen, scheduleOnlyIfPending: true);
      case DirectPingFrame():
        _armSilenceTimer(gen, hub.defaultSilenceTimeout);
      case DirectByeFrame():
        _handleDrop(gen);
    }
  }

  void _applyFrameBoards(
    List<DirectBoardDelta> boards, {
    required int version,
    required bool isSnapshot,
  }) {
    final currentEpoch = _lastEpoch ?? 0;
    final now = clock.now();
    for (final delta in boards) {
      Object? players;
      final detailPlayers = delta.details?['players'];
      if (detailPlayers is List &&
          detailPlayers.length >= 2 &&
          detailPlayers[0] is Map &&
          detailPlayers[1] is Map) {
        players = detailPlayers;
      } else if ((delta.whiteName != null &&
              delta.whiteName!.trim().isNotEmpty) ||
          (delta.blackName != null && delta.blackName!.trim().isNotEmpty)) {
        players = <Map<String, dynamic>>[
          <String, dynamic>{'name': delta.whiteName?.trim() ?? ''},
          <String, dynamic>{'name': delta.blackName?.trim() ?? ''},
        ];
      }
      final incoming = DirectStreamGameState(
        gameId: delta.id,
        epoch: currentEpoch,
        version: version,
        ply: delta.ply,
        fen: delta.fen,
        lastMove: delta.hasLastMove ? delta.lastMove : null,
        lastMoveTime:
            delta.moveTimeMs != null
                ? DateTime.fromMillisecondsSinceEpoch(
                  delta.moveTimeMs!,
                  isUtc: true,
                ).toIso8601String()
                : null,
        clockWhiteSeconds: delta.clockWhiteSeconds,
        clockBlackSeconds: delta.clockBlackSeconds,
        status: delta.status,
        players: players,
        receivedAt: now,
        isSnapshot: isSnapshot,
        clearLastMove: delta.hasLastMove && delta.lastMove == null,
        clearMoveTime: delta.hasMoveTime && delta.moveTimeMs == null,
      );
      final previous = hub._streamStates[delta.id];
      final accepted = acceptDirectStreamMessage(
        current: previous,
        incoming: incoming,
        isSnapshot: isSnapshot,
        awaitingPostReconnectSnapshot: _awaitingPostReconnectSnapshot,
        corrected: delta.corrected,
        playedPositions:
            () => {
              for (final move
                  in hub._recentMoves[delta.id] ??
                      const <DirectStreamMoveRecord>[])
                if (directPositionKey(move.fen) case final key?) move.ply: key,
            },
      );
      if (!accepted.accepted) {
        // The database is ahead: nothing to show, but the game is covered.
        if (!identical(accepted.state, previous)) {
          hub._streamStates[delta.id] = accepted.state;
          _coveredGameIds.add(delta.id);
          _lastCoveredEpoch = currentEpoch;
          _lastCoveredGameIds.add(delta.id);
        }
        continue;
      }
      hub._streamStates[delta.id] = accepted.state;
      final recordUci =
          delta.hasLastMove
              ? delta.lastMove
              : (previous != null && accepted.state.ply == previous.ply
                  ? accepted.state.lastMove
                  : null);
      hub._recordRecentMove(
        state: accepted.state,
        uci: recordUci,
        isCorrection: accepted.isCorrection,
      );
      _coveredGameIds.add(delta.id);
      _lastCoveredEpoch = currentEpoch;
      _lastCoveredGameIds.add(delta.id);
      if (delta.boardNr != null && delta.boardNr! > 0) {
        _coveredBoardNrs.add(delta.boardNr!);
      }
      final status = GameStatus.fromString(accepted.state.status);
      if (status.isFinished) {
        _streamFinishedGameIds.add(delta.id);
      } else if (status == GameStatus.ongoing) {
        _streamFinishedGameIds.remove(delta.id);
      }
      _emitDelta(
        accepted.state.toLiveGameUpdate(isCorrection: accepted.isCorrection),
      );
    }
  }

  void _checkUncoveredBoards(int gen, {bool scheduleOnlyIfPending = false}) {
    final missing = _uncoveredOngoingGameIds;
    if (missing.isEmpty) {
      _uncoveredRetryAttempt = 0;
      _gaveUpUncoveredGameIds = null;
      _uncoveredRetryTimer?.cancel();
      _uncoveredRetryTimer = null;
      return;
    }
    if (_gaveUpUncoveredGameIds != null &&
        missing.every(_gaveUpUncoveredGameIds!.contains)) {
      _uncoveredRetryTimer?.cancel();
      _uncoveredRetryTimer = null;
      return;
    }
    if (scheduleOnlyIfPending || _uncoveredRetryTimer != null) return;
    if (_uncoveredRetryAttempt >= hub.maxUncoveredRetries) {
      // Point 4: stop tearing down a healthy stream forever for boards that
      // are never covered; leave those games on Supabase.
      _gaveUpUncoveredGameIds = Set<String>.of(missing);
      _uncoveredRetryTimer?.cancel();
      _uncoveredRetryTimer = null;
      return;
    }
    // Live server bug #1: when many clients connect after a restart, later
    // readers can get an empty or partial snapshot. Keep missing games on
    // Supabase and ask again after a jittered pause without `?since=`.
    final baseMs =
        hub.uncoveredRetryBase.inMilliseconds *
        (1 << min(_uncoveredRetryAttempt, 4));
    final cappedMs = min(baseMs, hub.uncoveredRetryMax.inMilliseconds);
    final jitteredMs = (cappedMs * (1.0 + hub._random.nextDouble())).round();
    _uncoveredRetryAttempt++;
    _uncoveredRetryTimer = Timer(Duration(milliseconds: jitteredMs), () {
      _uncoveredRetryTimer = null;
      if (!active || disposed || gen != _connectionGen) return;
      final stillMissing = _uncoveredOngoingGameIds;
      if (stillMissing.isEmpty) {
        _uncoveredRetryAttempt = 0;
        _gaveUpUncoveredGameIds = null;
        return;
      }
      if (_gaveUpUncoveredGameIds != null &&
          stillMissing.every(_gaveUpUncoveredGameIds!.contains)) {
        return;
      }
      _forceFullSnapshot = true;
      _closeConnection(clearCoverage: true);
      _open();
    });
  }

  void _emitDelta(LiveGameUpdate update) {
    final snapshot = List<_RoundListener>.of(listeners);
    for (final listener in snapshot) {
      if (listener.gameIds.isEmpty ||
          listener.gameIds.contains(update.gameId)) {
        listener.onDelta(update);
      }
    }
  }

  void _armSilenceTimer(int gen, Duration timeout) {
    _silenceTimer?.cancel();
    _silenceTimer = Timer(timeout, () {
      _silenceTimer = null;
      if (!active || disposed || gen != _connectionGen) return;
      _handleDrop(gen);
    });
  }

  void _handleDrop(
    int gen, {
    bool overloaded = false,
    int? retryAfterSeconds,
  }) {
    if (gen != _connectionGen) return;
    final connectedAt = _connectedAt;
    if (connectedAt != null &&
        clock.now().difference(connectedAt) >= hub.stableConnectionWindow) {
      _reconnectAttempt = 0;
    }
    _closeConnection(clearCoverage: true);
    if (!active || disposed || unsupported || !hub.isStreamingPermitted) return;
    final delay = directStreamReconnectDelay(
      _reconnectAttempt,
      retryAfterSeconds: retryAfterSeconds,
      overloaded: overloaded,
      random: hub._random,
    );
    _reconnectAttempt++;
    _reconnectTimer?.cancel();
    _reconnectTimer = Timer(delay, () {
      _reconnectTimer = null;
      if (!active || disposed || unsupported || !hub.isStreamingPermitted) {
        return;
      }
      _open();
    });
  }

  void _cancelTimers() {
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    _silenceTimer?.cancel();
    _silenceTimer = null;
    _viewportTimer?.cancel();
    _viewportTimer = null;
    _uncoveredRetryTimer?.cancel();
    _uncoveredRetryTimer = null;
    _snapshotGraceTimer?.cancel();
    _snapshotGraceTimer = null;
  }

  void _closeConnection({required bool clearCoverage}) {
    _connectionGen++;
    _connecting = false;
    _hasHello = false;
    _connectedAt = null;
    _streamId = null;
    _inFlightViewportBoards = null;
    _silenceTimer?.cancel();
    _silenceTimer = null;
    _viewportTimer?.cancel();
    _viewportTimer = null;
    _uncoveredRetryTimer?.cancel();
    _uncoveredRetryTimer = null;
    _snapshotGraceTimer?.cancel();
    _snapshotGraceTimer = null;
    if (clearCoverage) {
      _coveredGameIds.clear();
      _coveredBoardNrs.clear();
    }
    final sub = _lineSub;
    _lineSub = null;
    unawaited(sub?.cancel());
    final conn = _connection;
    _connection = null;
    unawaited(conn?.close());
  }
}
