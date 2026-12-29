import 'package:chessever/repository/supabase/game/game_stream_repository.dart';
import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart'
    show GameStatus;
import 'package:chessever/screens/tour_detail/games_tour/utils/live_game_position_resolver.dart';
import 'package:flutter/foundation.dart';

/// Returns the canonical 4-field position key (piece placement, side to move,
/// castling rights, en passant square) for a valid FEN, or null otherwise.
String? directPositionKey(String? fen) {
  final raw = fen?.trim();
  if (raw == null || raw.isEmpty || !isValidGameFen(raw)) return null;
  final parts = raw.split(RegExp(r'\s+'));
  if (parts.length < 4) return null;
  return parts.take(4).join(' ');
}

/// Removes any `'clock'` centisecond field from a `players` payload so database
/// player metadata (names, ratings, titles, federations) can enrich a direct
/// stream view without overwriting stream clocks.
Object? stripClockFromPlayers(Object? players) {
  if (players == null) return null;
  if (players is List) {
    return <Object?>[
      for (final item in players)
        item is Map
            ? (Map<String, dynamic>.from(item)..remove('clock'))
            : item,
    ];
  }
  return players;
}

/// Last accepted direct-stream state for one game, kept separate from the
/// database row so reconciliation never mixes stream ordering with DB lag.
@immutable
class DirectStreamGameState {
  const DirectStreamGameState({
    required this.gameId,
    required this.epoch,
    required this.version,
    required this.ply,
    required this.receivedAt,
    this.fen,
    this.lastMove,
    this.lastMoveTime,
    this.clockWhiteSeconds,
    this.clockBlackSeconds,
    this.status,
    this.players,
    this.isSnapshot = false,
    this.clearLastMove = false,
    this.clearMoveTime = false,
  });

  final String gameId;
  final int epoch;
  final int version;
  final int ply;
  final String? fen;
  final String? lastMove;
  final String? lastMoveTime;
  final int? clockWhiteSeconds;
  final int? clockBlackSeconds;
  final String? status;
  final Object? players;
  final DateTime receivedAt;
  final bool isSnapshot;
  final bool clearLastMove;
  final bool clearMoveTime;

  String? get positionKey => directPositionKey(fen);

  /// True while the direct stream is connected and covering the game, or while
  /// less than [protectionWindow] has elapsed since [receivedAt].
  bool isProtected({
    required bool streamAlive,
    required DateTime now,
    Duration protectionWindow = const Duration(seconds: 60),
  }) {
    if (streamAlive) return true;
    if (now.isBefore(receivedAt)) return true;
    return now.difference(receivedAt) < protectionWindow;
  }

  LiveGameUpdate toLiveGameUpdate({
    String? pgn,
    Object? enrichedPlayers,
    bool isCorrection = false,
  }) {
    return LiveGameUpdate(
      gameId: gameId,
      pgn: pgn,
      fen: fen,
      lastMove: lastMove,
      lastMoveTime: lastMoveTime,
      lastClockWhite: clockWhiteSeconds,
      lastClockBlack: clockBlackSeconds,
      status: status,
      players: enrichedPlayers ?? stripClockFromPlayers(players),
      isFullRow: false,
      isDirectStream: true,
      isDirectSnapshot: isSnapshot,
      isDirectCorrection: isCorrection,
      directPly: ply,
      clearLastMove: clearLastMove || lastMove == null,
      clearMoveTime: clearMoveTime || lastMoveTime == null,
    );
  }
}

/// Pure stream-vs-stream reducer.
///
/// Between stream messages ONLY `(epoch, version)` decide ordering, never `ply`
/// or `lastMoveTime`. In the same epoch, `version >= current.version` is
/// accepted in arrival order (after a viewport change, newly added boards
/// arrive as a `d` frame with unchanged `v`), while `version < current.version`
/// is rejected. This handles takebacks with `mt: null` (Fault B), continuations
/// after a takeback (Fault C), mistaken terminal results cleared by `'*'` at a
/// higher `v` (Fault D), and late results with `mt: null`.
({DirectStreamGameState state, bool accepted, bool isCorrection})
acceptDirectStreamMessage({
  required DirectStreamGameState? current,
  required DirectStreamGameState incoming,
  required bool isSnapshot,
  required bool awaitingPostReconnectSnapshot,
  required bool corrected,
}) {
  if (current == null) {
    return (state: incoming, accepted: true, isCorrection: corrected);
  }
  if (incoming.epoch < current.epoch) {
    return (state: current, accepted: false, isCorrection: false);
  }
  if (incoming.epoch > current.epoch) {
    if (!isSnapshot && awaitingPostReconnectSnapshot && !corrected) {
      return (state: current, accepted: false, isCorrection: false);
    }
    return (
      state: incoming,
      accepted: true,
      isCorrection:
          corrected ||
          incoming.ply < current.ply ||
          incoming.status != current.status,
    );
  }

  // Same epoch: accept v >= current.version in arrival order (viewport adds
  // arrive as `d` frames with unchanged `v`).
  if (incoming.version < current.version) {
    return (state: current, accepted: false, isCorrection: false);
  }
  if (!isSnapshot &&
      !corrected &&
      awaitingPostReconnectSnapshot &&
      incoming.ply < current.ply) {
    // Rule 3: after a reconnect, a lower ply is trusted only from a snapshot
    // (or an explicit `corrected: true` flag), never from an ordinary `d`.
    return (state: current, accepted: false, isCorrection: false);
  }

  final mergedLastMove =
      incoming.clearLastMove ? null : (incoming.lastMove ?? current.lastMove);
  final mergedLastMoveTime =
      incoming.clearMoveTime
          ? null
          : (incoming.lastMoveTime ?? current.lastMoveTime);
  final merged = DirectStreamGameState(
    gameId: incoming.gameId,
    epoch: incoming.epoch,
    version: incoming.version,
    ply: incoming.ply,
    fen: incoming.fen ?? current.fen,
    lastMove: mergedLastMove,
    lastMoveTime: mergedLastMoveTime,
    clockWhiteSeconds: incoming.clockWhiteSeconds ?? current.clockWhiteSeconds,
    clockBlackSeconds: incoming.clockBlackSeconds ?? current.clockBlackSeconds,
    status: incoming.status ?? current.status,
    players: incoming.players ?? current.players,
    receivedAt: incoming.receivedAt,
    isSnapshot: isSnapshot,
    clearLastMove: incoming.clearLastMove || mergedLastMove == null,
    clearMoveTime: incoming.clearMoveTime || mergedLastMoveTime == null,
  );
  final statusReopenedOrChanged =
      GameStatus.fromString(current.status).isFinished &&
      incoming.status != null &&
      incoming.status != current.status;
  return (
    state: merged,
    accepted: true,
    isCorrection:
        corrected || incoming.ply < current.ply || statusReopenedOrChanged,
  );
}

/// Returns true only when [retainedPgn] is at least as long as [streamState]
/// and ends on a different position (takeback or alternate line).
///
/// Never drops a PGN whose final position matches [streamState] (Fault A: late
/// results arrive with `corrected: true, mt: null`), nor a shorter PGN from
/// normal write-behind lag.
bool shouldDropRetainedPgnForStreamPosition({
  required String? retainedPgn,
  required DirectStreamGameState streamState,
}) {
  final raw = retainedPgn?.trim();
  final streamPosKey = streamState.positionKey;
  if (raw == null || raw.isEmpty || streamPosKey == null) return false;
  final pgnSnap = resolveFinalPositionFromPgn(raw);
  if (pgnSnap == null) return false;
  if (directPositionKey(pgnSnap.fen) == streamPosKey) return false;
  if (pgnSnap.moveCount < streamState.ply) return false;
  return true;
}

/// Checks whether [dbRow] matches [streamState]'s canonical 4-field position.
({bool positionMatches, bool pgnMatches}) matchDbRowToStreamPosition({
  required LiveGameUpdate dbRow,
  required DirectStreamGameState streamState,
}) {
  final streamPosKey = streamState.positionKey;
  if (streamPosKey == null) {
    return (positionMatches: false, pgnMatches: false);
  }
  final dbPgn = dbRow.pgn?.trim();
  if (dbPgn != null && dbPgn.isNotEmpty) {
    final pgnSnap = resolveFinalPositionFromPgn(dbPgn);
    final pgnMatches =
        (pgnSnap != null && directPositionKey(pgnSnap.fen) == streamPosKey) ||
        (pgnSnap == null &&
            streamState.ply == 0 &&
            (dbRow.fen == null || directPositionKey(dbRow.fen) == streamPosKey));
    final fenMatches =
        dbRow.fen == null || directPositionKey(dbRow.fen) == streamPosKey;
    return (positionMatches: pgnMatches && fenMatches, pgnMatches: pgnMatches);
  }
  final fenMatches =
      dbRow.fen != null && directPositionKey(dbRow.fen) == streamPosKey;
  return (positionMatches: fenMatches, pgnMatches: false);
}

enum DirectReconcileAction {
  /// No stream state exists for this game: follow main's existing DB path.
  useDatabaseLegacyPath,

  /// Stream state is protected (or no DB row exists yet): show stream state,
  /// optionally enriched with matching DB PGN and clock-stripped DB players.
  useStreamView,

  /// Protection expired and the DB row reached the stream's position with a
  /// compatible status: clear stream state and hand control back to Postgres.
  handBackToDatabase,

  /// Protection expired and the DB row differs from the stream's position or
  /// drops a terminal result: keep showing the stream state and ask for one
  /// confirmed read.
  needsConfirmedRead,
}

@immutable
class DirectReconcileResult {
  const DirectReconcileResult({
    required this.action,
    required this.row,
    required this.dbMatchedStreamPosition,
    required this.shouldClearStreamState,
    required this.shouldDropPgn,
  });

  final DirectReconcileAction action;
  final LiveGameUpdate? row;
  final bool dbMatchedStreamPosition;
  final bool shouldClearStreamState;
  final bool shouldDropPgn;
}

/// The single pure reconciliation function shared by cards, catch-up, the open
/// board, and safety reads.
///
/// Rules:
/// - No [streamState] -> exact existing database path (`useDatabaseLegacyPath`).
/// - While protected (stream alive, or gone for less than [protectionWindow]),
///   [dbRow] may only ADD its PGN and clock-stripped players, and only when its
///   final position matches [streamState]'s position. It never alters position,
///   last move, move time, clocks, or status.
/// - Once protection ends, a [dbRow] that reached [streamState]'s position with
///   a compatible status takes over (`handBackToDatabase`); one that differs
///   triggers one confirmed read (`needsConfirmedRead`).
DirectReconcileResult reconcileDirectLiveGame({
  required DirectStreamGameState? streamState,
  required LiveGameUpdate? dbRow,
  required bool streamAlive,
  required DateTime now,
  Duration protectionWindow = const Duration(seconds: 60),
  String? retainedPgn,
  bool isStreamCorrection = false,
}) {
  if (streamState == null) {
    return DirectReconcileResult(
      action: DirectReconcileAction.useDatabaseLegacyPath,
      row: dbRow,
      dbMatchedStreamPosition: false,
      shouldClearStreamState: false,
      shouldDropPgn: false,
    );
  }

  final protected = streamState.isProtected(
    streamAlive: streamAlive,
    now: now,
    protectionWindow: protectionWindow,
  );
  final match =
      dbRow == null
          ? (positionMatches: false, pgnMatches: false)
          : matchDbRowToStreamPosition(dbRow: dbRow, streamState: streamState);
  final dropPgn =
      !match.pgnMatches &&
      shouldDropRetainedPgnForStreamPosition(
        retainedPgn: retainedPgn,
        streamState: streamState,
      );

  if (protected) {
    return DirectReconcileResult(
      action: DirectReconcileAction.useStreamView,
      row: streamState.toLiveGameUpdate(
        pgn: match.pgnMatches ? dbRow!.pgn : null,
        enrichedPlayers:
            match.positionMatches
                ? (stripClockFromPlayers(dbRow!.players) ??
                    stripClockFromPlayers(streamState.players))
                : null,
        isCorrection: isStreamCorrection,
      ),
      dbMatchedStreamPosition: match.positionMatches,
      shouldClearStreamState: false,
      shouldDropPgn: dropPgn,
    );
  }

  if (dbRow == null) {
    return DirectReconcileResult(
      action: DirectReconcileAction.useStreamView,
      row: streamState.toLiveGameUpdate(isCorrection: isStreamCorrection),
      dbMatchedStreamPosition: false,
      shouldClearStreamState: false,
      shouldDropPgn: dropPgn,
    );
  }

  final streamStatus = GameStatus.fromString(streamState.status);
  final dbStatus = GameStatus.fromString(dbRow.status);
  final statusCompatible = !streamStatus.isFinished || dbStatus == streamStatus;
  if (match.positionMatches && statusCompatible) {
    return DirectReconcileResult(
      action: DirectReconcileAction.handBackToDatabase,
      row: dbRow,
      dbMatchedStreamPosition: true,
      shouldClearStreamState: true,
      shouldDropPgn: false,
    );
  }

  return DirectReconcileResult(
    action: DirectReconcileAction.needsConfirmedRead,
    row: streamState.toLiveGameUpdate(isCorrection: isStreamCorrection),
    dbMatchedStreamPosition: match.positionMatches,
    shouldClearStreamState: false,
    shouldDropPgn: dropPgn,
  );
}
