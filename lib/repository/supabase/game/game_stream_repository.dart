import 'package:collection/collection.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Compares two timestamps truncated to whole milliseconds so millisecond
/// direct-stream timestamps (`mt`) and microsecond Postgres timestamps
/// (`last_move_time`) compare equal for the same move.
int? compareLiveTimestampsMs(DateTime? a, DateTime? b) {
  if (a == null || b == null) return null;
  return a.millisecondsSinceEpoch.compareTo(b.millisecondsSinceEpoch);
}

/// Returns true when [a] and [b] represent the same millisecond instant
/// (or are both null).
bool sameLiveTimestampMs(DateTime? a, DateTime? b) {
  if (a == null && b == null) return true;
  if (a == null || b == null) return false;
  return a.millisecondsSinceEpoch == b.millisecondsSinceEpoch;
}

class LiveGameUpdate {
  static const DeepCollectionEquality _playersEquality =
      DeepCollectionEquality();

  const LiveGameUpdate({
    required this.gameId,
    this.pgn,
    this.fen,
    this.lastMove,
    this.lastMoveTime,
    this.lastClockWhite,
    this.lastClockBlack,
    this.status,
    this.players,
    this.isFullRow = false,
    this.isDirectStream = false,
    this.isDirectSnapshot = false,
    this.isDirectCorrection = false,
    this.directPly,
    this.clearLastMove = false,
    this.clearMoveTime = false,
  });

  factory LiveGameUpdate.fromRow(Map<String, dynamic> row) {
    return LiveGameUpdate(
      gameId: row['id'] as String,
      pgn: row['pgn'] as String?,
      fen: row['fen'] as String?,
      lastMove: row['last_move'] as String?,
      lastMoveTime: row['last_move_time'] as String?,
      lastClockWhite: row['last_clock_white'] as num?,
      lastClockBlack: row['last_clock_black'] as num?,
      status: row['status'] as String?,
      players: row['players'],
      isFullRow: true,
    );
  }

  factory LiveGameUpdate.fromLegacyMap(
    String gameId,
    Map<String, dynamic> row, {
    bool isFullRow = false,
  }) {
    return LiveGameUpdate(
      gameId: gameId,
      pgn: row['pgn'] as String?,
      fen: row['fen'] as String?,
      lastMove: row['last_move'] as String?,
      lastMoveTime: row['last_move_time'] as String?,
      lastClockWhite: row['last_clock_white'] as num?,
      lastClockBlack: row['last_clock_black'] as num?,
      status: row['status'] as String?,
      players: row['players'],
      isFullRow: isFullRow,
    );
  }

  final String gameId;
  final String? pgn;
  final String? fen;
  final String? lastMove;
  final String? lastMoveTime;
  final num? lastClockWhite;
  final num? lastClockBlack;
  final String? status;
  final Object? players;

  /// True when this value came from the repository's full selected games row.
  /// In that form a null/zero is canonical data, not an omitted partial field.
  final bool isFullRow;

  /// True when this value originated from the direct broadcast NDJSON stream.
  final bool isDirectStream;

  /// True when this direct update came from a `snapshot` frame (not `d`).
  final bool isDirectSnapshot;

  /// True when this direct update is a server-confirmed correction/takeback
  /// (either `corrected: true`, same-epoch lower ply with higher `v`, or a
  /// lower ply delivered by a post-reconnect `snapshot`).
  final bool isDirectCorrection;

  /// Half-move count reported by the direct stream delta.
  final int? directPly;

  /// Explicit null `lm` from the direct stream (clear last move).
  final bool clearLastMove;

  /// Explicit null `mt` from the direct stream (clear move timestamp).
  final bool clearMoveTime;

  Map<String, dynamic> toLegacyMap() {
    return {
      'pgn': pgn,
      'fen': fen,
      'last_move': lastMove,
      'last_move_time': lastMoveTime,
      'last_clock_white': lastClockWhite,
      'last_clock_black': lastClockBlack,
      'status': status,
      'players': players,
    };
  }

  bool get hasPositionChange =>
      isFullRow ||
      pgn != null ||
      fen != null ||
      lastMove != null ||
      clearLastMove ||
      status != null;

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        other is LiveGameUpdate &&
            other.gameId == gameId &&
            other.pgn == pgn &&
            other.fen == fen &&
            other.lastMove == lastMove &&
            other.lastMoveTime == lastMoveTime &&
            other.lastClockWhite == lastClockWhite &&
            other.lastClockBlack == lastClockBlack &&
            other.status == status &&
            _playersEquality.equals(other.players, players) &&
            other.isFullRow == isFullRow &&
            other.isDirectStream == isDirectStream &&
            other.isDirectSnapshot == isDirectSnapshot &&
            other.isDirectCorrection == isDirectCorrection &&
            other.directPly == directPly &&
            other.clearLastMove == clearLastMove &&
            other.clearMoveTime == clearMoveTime;
  }

  @override
  int get hashCode {
    return Object.hash(
      gameId,
      pgn,
      fen,
      lastMove,
      lastMoveTime,
      lastClockWhite,
      lastClockBlack,
      status,
      _playersEquality.hash(players),
      isFullRow,
      isDirectStream,
      isDirectSnapshot,
      isDirectCorrection,
      directPly,
      clearLastMove,
      clearMoveTime,
    );
  }
}

/// The few columns that tell whether a game moved on.
class LiveGameState {
  const LiveGameState({
    this.status,
    this.lastMove,
    this.lastMoveTime,
    this.lastClockWhite,
    this.lastClockBlack,
  });

  final String? status;
  final String? lastMove;
  final String? lastMoveTime;
  final num? lastClockWhite;
  final num? lastClockBlack;

  bool differsFrom(LiveGameUpdate row) =>
      status != row.status ||
      lastMove != row.lastMove ||
      !sameLiveTimestampMs(
        DateTime.tryParse(lastMoveTime ?? ''),
        DateTime.tryParse(row.lastMoveTime ?? ''),
      ) ||
      (lastClockWhite != null && lastClockWhite != row.lastClockWhite) ||
      (lastClockBlack != null && lastClockBlack != row.lastClockBlack);
}

/// Repository provider for game streaming.
final gameStreamRepositoryProvider = Provider<GameStreamRepository>((ref) {
  return GameStreamRepository();
});

/// Repository for streaming game updates from Supabase Realtime.
class GameStreamRepository {
  static const String _liveUpdateColumns =
      'id,pgn,fen,last_move,last_move_time,last_clock_white,'
      'last_clock_black,status,players';

  /// Reads the current canonical row after a stream snapshot appears to move
  /// backwards.
  ///
  /// Supabase's table `stream()` combines an initial PostgREST snapshot with
  /// Realtime snapshots, but does not label an emission as a reconnect/select
  /// versus a row mutation. A rare backward PGN therefore needs one exact,
  /// lightweight confirmation before it can replace retained live state.
  Future<LiveGameUpdate?> fetchCurrentLiveGameUpdate(String gameId) async {
    final id = gameId.trim();
    if (id.isEmpty) return null;
    final row =
        await Supabase.instance.client
            .from('games')
            .select(_liveUpdateColumns)
            .eq('id', id)
            .maybeSingle();
    return row == null ? null : LiveGameUpdate.fromRow(row);
  }

  /// Reads the current canonical rows for several live games in one request.
  /// Single-game batches call [fetchCurrentLiveGameUpdate] so single-board
  /// callers and test overrides behave identically.
  Future<Map<String, LiveGameUpdate>> fetchCurrentLiveGameUpdates(
    List<String> gameIds,
  ) async {
    final uniqueIds = {
      for (final id in gameIds)
        if (id.trim().isNotEmpty) id.trim(),
    }.toList(growable: false);
    if (uniqueIds.isEmpty) return const <String, LiveGameUpdate>{};
    if (uniqueIds.length == 1) {
      final single = await fetchCurrentLiveGameUpdate(uniqueIds.single);
      return single == null
          ? const <String, LiveGameUpdate>{}
          : <String, LiveGameUpdate>{single.gameId: single};
    }
    final rows = await Supabase.instance.client
        .from('games')
        .select(_liveUpdateColumns)
        .inFilter('id', uniqueIds);
    return <String, LiveGameUpdate>{
      for (final row in rows) row['id'] as String: LiveGameUpdate.fromRow(row),
    };
  }

  /// Reads only what tells whether [gameIds] moved on, in one light request.
  Future<Map<String, LiveGameState>> fetchLiveGameStates(
    Set<String> gameIds,
  ) async {
    if (gameIds.isEmpty) return const <String, LiveGameState>{};
    final rows = await Supabase.instance.client
        .from('games')
        .select(
          'id,status,last_move,last_move_time,last_clock_white,last_clock_black',
        )
        .inFilter('id', gameIds.toList(growable: false));
    return {
      for (final row in rows)
        row['id'] as String: LiveGameState(
          status: row['status'] as String?,
          lastMove: row['last_move'] as String?,
          lastMoveTime: row['last_move_time'] as String?,
          lastClockWhite: row['last_clock_white'] as num?,
          lastClockBlack: row['last_clock_black'] as num?,
        ),
    };
  }

  /// Subscribe to PGN updates for a specific game
  Stream<String?> subscribeToPgn(String gameId) {
    return Supabase.instance.client
        .from('games')
        .stream(primaryKey: ['id'])
        .eq('id', gameId)
        .map((data) => data.isEmpty ? null : data.first['pgn'] as String?);
  }

  /// Subscribe to last move updates for a specific game
  Stream<String?> subscribeToLastMove(String gameId) {
    return Supabase.instance.client
        .from('games')
        .stream(primaryKey: ['id'])
        .eq('id', gameId)
        .map(
          (data) => data.isEmpty ? null : data.first['last_move'] as String?,
        );
  }

  /// Subscribe to FEN updates for a specific game
  Stream<String?> subscribeToFen(String gameId) {
    return Supabase.instance.client
        .from('games')
        .stream(primaryKey: ['id'])
        .eq('id', gameId)
        .map((data) => data.isEmpty ? null : data.first['fen'] as String?);
  }

  /// Subscribe to status updates for a specific game
  Stream<String?> subscribeToStatus(String gameId) {
    return Supabase.instance.client
        .from('games')
        .stream(primaryKey: ['id'])
        .eq('id', gameId)
        .map((data) => data.isEmpty ? null : data.first['status'] as String?);
  }

  /// Comprehensive single-game streaming for focused board views.
  Stream<Map<String, dynamic>?> subscribeToGameUpdates(String gameId) {
    return subscribeToLiveGameUpdate(
      gameId,
    ).map((update) => update?.toLegacyMap()).distinct(_sameLegacyUpdate);
  }

  Stream<LiveGameUpdate?> subscribeToLiveGameUpdate(String gameId) {
    return Supabase.instance.client
        .from('games')
        .stream(primaryKey: ['id'])
        .eq('id', gameId)
        .map((data) {
          if (data.isEmpty) return null;
          return LiveGameUpdate.fromRow(data.first);
        })
        .distinct();
  }

  /// One Realtime stream for a small set of visible games.
  ///
  /// Supabase's stream API performs the initial select and then merges
  /// Realtime row changes by primary key. Batching the live games rendered in a
  /// visible context replaces N per-card channels with a few scoped channels
  /// while preserving atomic PGN/FEN/clock/status updates from the same `games`
  /// row.
  Stream<Map<String, LiveGameUpdate>> subscribeToLiveGameUpdatesBatch(
    List<String> gameIds,
  ) {
    final uniqueIds = gameIds.toSet().toList(growable: false);
    if (uniqueIds.isEmpty) {
      return Stream.value(const <String, LiveGameUpdate>{});
    }

    return Supabase.instance.client
        .from('games')
        .stream(primaryKey: ['id'])
        .inFilter('id', uniqueIds)
        .map((rows) {
          return {
            for (final row in rows)
              row['id'] as String: LiveGameUpdate.fromRow(row),
          };
        })
        .distinct(_sameLiveGameUpdateBatch);
  }

  Stream<Map<String, LiveGameUpdate>> subscribeToLiveGameUpdatesForRound(
    String roundId,
  ) {
    final id = roundId.trim();
    if (id.isEmpty) {
      return Stream.value(const <String, LiveGameUpdate>{});
    }

    return Supabase.instance.client
        .from('games')
        .stream(primaryKey: ['id'])
        .eq('round_id', id)
        .map(_rowsToLiveGameUpdateMap)
        .distinct(_sameLiveGameUpdateBatch);
  }

  Stream<Map<String, LiveGameUpdate>> subscribeToLiveGameUpdatesForTour(
    String tourId,
  ) {
    final id = tourId.trim();
    if (id.isEmpty) {
      return Stream.value(const <String, LiveGameUpdate>{});
    }

    return Supabase.instance.client
        .from('games')
        .stream(primaryKey: ['id'])
        .eq('tour_id', id)
        .map(_rowsToLiveGameUpdateMap)
        .distinct(_sameLiveGameUpdateBatch);
  }
}

Map<String, LiveGameUpdate> _rowsToLiveGameUpdateMap(
  List<Map<String, dynamic>> rows,
) {
  return {
    for (final row in rows) row['id'] as String: LiveGameUpdate.fromRow(row),
  };
}

bool _sameLegacyUpdate(
  Map<String, dynamic>? previous,
  Map<String, dynamic>? next,
) {
  if (identical(previous, next)) return true;
  if (previous == null || next == null) return previous == next;
  return previous['pgn'] == next['pgn'] &&
      previous['fen'] == next['fen'] &&
      previous['last_move'] == next['last_move'] &&
      previous['last_move_time'] == next['last_move_time'] &&
      previous['last_clock_white'] == next['last_clock_white'] &&
      previous['last_clock_black'] == next['last_clock_black'] &&
      previous['status'] == next['status'] &&
      const DeepCollectionEquality().equals(
        previous['players'],
        next['players'],
      );
}

bool _sameLiveGameUpdateBatch(
  Map<String, LiveGameUpdate> previous,
  Map<String, LiveGameUpdate> next,
) {
  if (identical(previous, next)) return true;
  if (previous.length != next.length) return false;
  for (final entry in previous.entries) {
    if (next[entry.key] != entry.value) {
      return false;
    }
  }
  return true;
}
