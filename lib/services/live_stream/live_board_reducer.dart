import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart'
    show GameStatus;
import 'package:chessever/screens/tour_detail/games_tour/utils/live_game_position_resolver.dart';
import 'package:dartchess/dartchess.dart';
import 'package:flutter/foundation.dart';

/// Decides what a live game shows, from every source that reports on it: the
/// Durable Object stream, /api/live-round, exact database rows and Realtime.
///
/// Pure: no clock, no network, no counters of its own. Ply and position of a
/// board with notation always come from that notation. Contract:
/// live-durable-objects-v1, section 5, shared with the phone app.

enum LiveBoardSource {
  stream('do'),
  liveRound('liveRound'),
  db('db'),
  realtime('realtime');

  const LiveBoardSource(this.wireName);

  final String wireName;

  static LiveBoardSource parse(String name) => values.firstWhere(
    (source) => source.wireName == name.replaceAll('live_round', 'liveRound'),
  );

  /// Reads of the table, which can be compared with one another by their time.
  bool get isSnapshot => this == liveRound || this == db;
}

enum LiveBoardAction { ignore, appendMove, updateMeta, fetchExactPgn }

/// One game as a source reports it. Null means "not said": the board keeps
/// what it has.
@immutable
class LiveWireBoard {
  const LiveWireBoard({
    required this.id,
    required this.ply,
    this.status,
    this.fen,
    this.lastMove,
    this.lastMoveTime,
    this.clockWhite,
    this.clockBlack,
    this.isCorrection = false,
  });

  /// Null for a board that lacks a required field.
  static LiveWireBoard? tryParse(Object? json) {
    if (json is! Map) return null;
    final id = json['id'], ply = json['ply'];
    if (id is! String || id.isEmpty || ply is! num || ply < 0) return null;
    T? field<T>(String key) => json[key] is T ? json[key] as T : null;
    return LiveWireBoard(
      id: id,
      ply: ply.toInt(),
      status: canonicalLiveStatus(field<String>('st')),
      fen: isValidGameFen(field<String>('fen')) ? field<String>('fen') : null,
      lastMove: field<String>('lm'),
      lastMoveTime: field<num>('mt')?.toInt(),
      clockWhite: field<num>('cw'),
      clockBlack: field<num>('cb'),
      isCorrection: json['cor'] == true,
    );
  }

  final String id;
  final int ply;
  final String? status;
  final String? fen;
  final String? lastMove;

  /// Milliseconds since the epoch, like every time in this file.
  final int? lastMoveTime;
  final num? clockWhite;
  final num? clockBlack;
  final bool isCorrection;
}

@immutable
class LiveBoardIncoming {
  const LiveBoardIncoming({
    required this.source,
    required this.board,
    this.at,
    this.epoch,
    this.seq,
    this.full = false,
    this.streamAlive = false,
  });

  final LiveBoardSource source;
  final LiveWireBoard board;

  /// When the source read or published this.
  final int? at;

  /// Order within the stream. A null [seq] is a frame looked at once more.
  final String? epoch;
  final int? seq;

  /// Part of a complete snapshot of the round.
  final bool full;

  /// Whether the stream is connected and has reported on this game.
  final bool streamAlive;
}

typedef PendingTakeback =
    ({LiveBoardSource source, int at, int ply, String? status, String? fenKey});
typedef PendingDbFinish = ({int firstAt, String status, int ply});

@immutable
class LiveBoardState {
  const LiveBoardState({
    required this.ply,
    this.pgn,
    this.fen,
    this.lastMove,
    this.lastMoveTime,
    this.clockWhite,
    this.clockBlack,
    this.status = '*',
    this.epoch,
    this.seq = -1,
    this.lastSource,
    this.lastSourceAt,
    this.pendingTakeback,
    this.pendingDbFinish,
    this.hasUserVariation = false,
  });

  /// The canonical state of a board: ply, position and last move are what
  /// [pgn] says, whatever a cached counter believed.
  factory LiveBoardState.fromPgn(String pgn) {
    final end = _endOf(pgn);
    return LiveBoardState(
      pgn: pgn,
      ply: end.ply,
      fen: end.fen,
      lastMove: end.lastMove,
      status: _resultOf(pgn) ?? '*',
    );
  }

  /// A card has no notation; it starts from the first thing it hears.
  factory LiveBoardState.seed(LiveBoardIncoming incoming) {
    final board = incoming.board;
    return LiveBoardState(
      ply: board.ply,
      fen: board.fen,
      lastMove: board.lastMove,
      lastMoveTime: board.lastMoveTime,
      clockWhite: board.clockWhite,
      clockBlack: board.clockBlack,
      status: board.status ?? '*',
      epoch: incoming.epoch,
      seq: incoming.seq ?? -1,
      lastSource: incoming.source,
      lastSourceAt: incoming.at,
    );
  }

  final String? pgn;
  final int ply;
  final String? fen;
  final String? lastMove;
  final int? lastMoveTime;
  final num? clockWhite;
  final num? clockBlack;
  final String status;
  final String? epoch;
  final int seq;
  final LiveBoardSource? lastSource;
  final int? lastSourceAt;
  final PendingTakeback? pendingTakeback;
  final PendingDbFinish? pendingDbFinish;
  final bool hasUserVariation;

  bool get isFinished => status != '*';

  /// The same board after its notation was replaced (a repair, a restored
  /// tab). What the sources said so far still orders what they say next.
  LiveBoardState rebasedOn(String nextPgn) {
    if (nextPgn == pgn) return this;
    final end = _endOf(nextPgn);
    final result = _resultOf(nextPgn);
    // The official notation of the last move can come before its result.
    final keepsResult =
        result == '*' && end.ply == ply && isSameLivePosition(end.fen, fen);
    return LiveBoardState(
      pgn: nextPgn,
      ply: end.ply,
      fen: end.fen,
      lastMove: end.lastMove,
      lastMoveTime: lastMoveTime,
      clockWhite: clockWhite,
      clockBlack: clockBlack,
      status: keepsResult ? status : result ?? status,
      epoch: epoch,
      seq: seq,
      lastSource: lastSource,
      lastSourceAt: lastSourceAt,
      hasUserVariation: hasUserVariation,
    );
  }

  LiveBoardState copyWith({
    String? pgn,
    bool clearPgn = false,
    int? ply,
    String? fen,
    String? lastMove,
    int? lastMoveTime,
    num? clockWhite,
    num? clockBlack,
    String? status,
    String? epoch,
    int? seq,
    LiveBoardSource? lastSource,
    int? lastSourceAt,
    PendingTakeback? pendingTakeback,
    PendingDbFinish? pendingDbFinish,
    bool clearPending = false,
    bool? hasUserVariation,
  }) => LiveBoardState(
    pgn: clearPgn ? null : pgn ?? this.pgn,
    ply: ply ?? this.ply,
    fen: fen ?? this.fen,
    lastMove: lastMove ?? this.lastMove,
    lastMoveTime: lastMoveTime ?? this.lastMoveTime,
    clockWhite: clockWhite ?? this.clockWhite,
    clockBlack: clockBlack ?? this.clockBlack,
    status: status ?? this.status,
    epoch: epoch ?? this.epoch,
    seq: seq ?? this.seq,
    lastSource: lastSource ?? this.lastSource,
    lastSourceAt: lastSourceAt ?? this.lastSourceAt,
    pendingTakeback:
        pendingTakeback ?? (clearPending ? null : this.pendingTakeback),
    pendingDbFinish:
        pendingDbFinish ?? (clearPending ? null : this.pendingDbFinish),
    hasUserVariation: hasUserVariation ?? this.hasUserVariation,
  );
}

@immutable
class LiveBoardDecision {
  const LiveBoardDecision(this.action, this.state, {this.target});

  final LiveBoardAction action;

  /// The board from now on. With [LiveBoardAction.fetchExactPgn] it still
  /// shows what it showed: a board never goes blank while it is repaired.
  final LiveBoardState state;

  /// What the exact notation should lead to. A card, which draws no moves,
  /// can show it right away. Null when the source sent no position.
  final LiveBoardState? target;

  bool get fetchExactPgn => action == LiveBoardAction.fetchExactPgn;

  /// The reader is on a line of their own: move the game on beneath it.
  bool get preserveUserCursor => state.hasUserVariation;
}

/// How long the table must insist on a result the stream does not know.
const int kDbFinishConfirmMs = 5000;

LiveBoardDecision reduceLiveBoard(
  LiveBoardState current,
  LiveBoardIncoming incoming,
) {
  var state = current;
  final board = incoming.board;
  final fromStream = incoming.source == LiveBoardSource.stream;
  var isNewEpoch = false;
  if (fromStream && incoming.seq != null) {
    if (incoming.epoch == state.epoch && incoming.seq! <= state.seq) {
      return LiveBoardDecision(LiveBoardAction.ignore, state);
    }
    isNewEpoch = state.epoch != null && incoming.epoch != state.epoch;
    state = state.copyWith(epoch: incoming.epoch, seq: incoming.seq);
  }

  if (board.ply > state.ply) return _forward(state, incoming);
  if (board.ply == state.ply) return _samePly(state, incoming);

  if (board.isCorrection) return _repair(state, incoming);
  if (fromStream) {
    // A restarted publisher sends everything it has: that is the game now.
    return isNewEpoch && incoming.full
        ? _repair(state, incoming)
        : LiveBoardDecision(LiveBoardAction.ignore, state);
  }
  if (!incoming.source.isSnapshot || incoming.source != state.lastSource) {
    return LiveBoardDecision(LiveBoardAction.ignore, state);
  }
  return _onSecondRead(state, incoming, _repair);
}

LiveBoardDecision _forward(LiveBoardState state, LiveBoardIncoming incoming) {
  final played = _playOne(state, incoming.board);
  if (played == null) return _repair(state, incoming);
  return LiveBoardDecision(
    LiveBoardAction.appendMove,
    _withFacts(
      _agreed(state, incoming),
      incoming.board,
      // The position as this app writes it, not as the source does.
    ).copyWith(pgn: played.pgn, fen: played.fen, clearPending: true),
  );
}

LiveBoardDecision _samePly(LiveBoardState state, LiveBoardIncoming incoming) {
  final board = incoming.board;
  final isSnapshot = incoming.source.isSnapshot;
  final fromStream = incoming.source == LiveBoardSource.stream;
  if (board.isCorrection) return _repair(state, incoming);

  final moved = board.lastMoveTime, was = state.lastMoveTime;
  final isNewer = moved != null && was != null && moved > was;
  final isOlder = moved != null && was != null && moved < was;
  if (_differs(state.fen, board.fen)) {
    // Another move in place of the last one. The stream knows; without one the
    // table has to say it twice, and a single Realtime row proves nothing.
    if (fromStream) return _repair(state, incoming);
    return isSnapshot &&
            !incoming.streamAlive &&
            (incoming.source == state.lastSource ||
                state.lastSource == LiveBoardSource.stream)
        ? _onSecondRead(state, incoming, _repair)
        : LiveBoardDecision(LiveBoardAction.ignore, state);
  }

  // The stream speaks for itself; what the table adds meanwhile has to be
  // newer than what is on the board.
  final trusted = fromStream || !incoming.streamAlive;
  final takesClocks = trusted ? !isOlder : isNewer;
  final next = state.copyWith(
    fen: state.fen ?? board.fen,
    lastMove: state.lastMove ?? board.lastMove,
    lastMoveTime:
        was == null || (takesClocks && isNewer) ? board.lastMoveTime : null,
    clockWhite:
        takesClocks || state.clockWhite == null ? board.clockWhite : null,
    clockBlack:
        takesClocks || state.clockBlack == null ? board.clockBlack : null,
  );

  final status = board.status;
  if (status == null || status == state.status) {
    return _meta(
      state,
      _agreed(next, incoming).copyWith(
        clearPending: true,
        // A clock tick of the stream does not refute the table's result.
        pendingDbFinish: fromStream ? next.pendingDbFinish : null,
      ),
    );
  }
  if (status == '*') {
    // A finished game is only reopened by a correction, or by the table
    // saying so twice when no stream contradicts it.
    if (!isSnapshot || incoming.streamAlive) return _meta(state, next);
    return _onSecondRead(
      next,
      incoming,
      (confirmed, _) => LiveBoardDecision(
        LiveBoardAction.updateMeta,
        _withResult(_agreed(confirmed, incoming), '*'),
      ),
    );
  }
  if (!trusted) {
    final at = incoming.at;
    final first = state.pendingDbFinish;
    if (at == null) return _meta(state, next);
    if (first == null || first.status != status || first.ply != board.ply) {
      return _meta(
        state,
        next.copyWith(
          pendingDbFinish: (firstAt: at, status: status, ply: board.ply),
        ),
      );
    }
    if (at - first.firstAt < kDbFinishConfirmMs) return _meta(state, next);
  }
  return LiveBoardDecision(
    LiveBoardAction.updateMeta,
    _withResult(_agreed(next, incoming), status),
  );
}

LiveBoardState _withResult(LiveBoardState state, String status) {
  final pgn = state.pgn;
  return state.copyWith(
    status: status,
    pgn: pgn == null ? null : pgnWithResult(pgn, status),
    clearPending: true,
  );
}

LiveBoardDecision _meta(LiveBoardState before, LiveBoardState after) {
  final same =
      before.fen == after.fen &&
      before.lastMove == after.lastMove &&
      before.lastMoveTime == after.lastMoveTime &&
      before.clockWhite == after.clockWhite &&
      before.clockBlack == after.clockBlack &&
      before.status == after.status;
  return LiveBoardDecision(
    same ? LiveBoardAction.ignore : LiveBoardAction.updateMeta,
    after,
  );
}

/// Two reads of the table at different times, one after the other, that say
/// the same. A cached answer read twice has one time and counts once.
LiveBoardDecision _onSecondRead(
  LiveBoardState state,
  LiveBoardIncoming incoming,
  LiveBoardDecision Function(LiveBoardState, LiveBoardIncoming) confirmed,
) {
  final board = incoming.board;
  final at = incoming.at;
  final first = state.pendingTakeback;
  final last =
      first?.source == incoming.source
          ? first!.at
          : incoming.source == state.lastSource
          ? state.lastSourceAt
          : null;
  if (at == null || (last != null && at <= last)) {
    return LiveBoardDecision(LiveBoardAction.ignore, state);
  }
  final read = (
    source: incoming.source,
    at: at,
    ply: board.ply,
    status: board.status,
    fenKey: _positionKey(board.fen),
  );
  final waiting = state.copyWith(pendingTakeback: read);
  final agrees =
      first != null &&
      first.source == read.source &&
      first.ply == read.ply &&
      first.status == read.status &&
      first.fenKey == read.fenKey;
  return agrees
      ? confirmed(waiting, incoming)
      : LiveBoardDecision(LiveBoardAction.ignore, waiting);
}

LiveBoardDecision _repair(LiveBoardState state, LiveBoardIncoming incoming) {
  final board = incoming.board;
  return LiveBoardDecision(
    LiveBoardAction.fetchExactPgn,
    state,
    target:
        board.fen == null
            ? null
            : _withFacts(
              _agreed(state, incoming),
              board,
            ).copyWith(clearPgn: true, clearPending: true),
  );
}

LiveBoardState _withFacts(LiveBoardState state, LiveWireBoard board) =>
    state.copyWith(
      ply: board.ply,
      fen: board.fen,
      lastMove: board.lastMove,
      lastMoveTime: board.lastMoveTime,
      clockWhite: board.clockWhite,
      clockBlack: board.clockBlack,
      status: board.status,
    );

/// While the stream lives it stays the source of the board, so a table that
/// trails it can never take a move back.
LiveBoardState _agreed(LiveBoardState state, LiveBoardIncoming incoming) =>
    incoming.source != LiveBoardSource.stream && incoming.streamAlive
        ? state
        : state.copyWith(
          lastSource: incoming.source,
          lastSourceAt: incoming.at,
        );

/// The board after one more move, when that move is legal and leads exactly
/// to the position the source sent. History is never made up.
({String? pgn, String fen})? _playOne(
  LiveBoardState state,
  LiveWireBoard board,
) {
  final fen = state.fen, next = board.fen, uci = board.lastMove?.trim();
  if (board.ply != state.ply + 1 ||
      fen == null ||
      next == null ||
      uci == null ||
      uci.isEmpty) {
    return null;
  }
  try {
    final position = Chess.fromSetup(Setup.parseFen(fen));
    final move = Move.parse(uci.toLowerCase());
    if (move == null || !position.isLegal(move)) return null;
    final (after, san) = position.makeSan(move);
    if (_differs(after.fen, next)) return null;
    final pgn = state.pgn;
    if (pgn == null) return (pgn: null, fen: after.fen);
    final longer = appendMoveToPgn(
      pgn,
      before: position,
      san: san,
      clock: position.turn == Side.white ? board.clockWhite : board.clockBlack,
      result: board.status ?? state.status,
    );
    // Read back: an unusual ending of the notation must not swallow the move.
    final end = _endOf(longer);
    return end.ply == board.ply && !_differs(end.fen, next)
        ? (pgn: longer, fen: after.fen)
        : null;
  } catch (_) {
    return null;
  }
}

final _pgnResult = RegExp(r'(?:^|(?<=\s))(?:1-0|0-1|1/2-1/2|\*)\s*$');

final _resultTag = RegExp(r'^\[Result\s+"[^"]*"\]', multiLine: true);

/// [pgn] ending in [result], in its header as well when it has one there.
@visibleForTesting
String pgnWithResult(String pgn, String result) {
  final played = pgn.trimRight().replaceFirst(_pgnResult, '').trimRight();
  final gap =
      played.isEmpty
          ? ''
          : played.endsWith(']')
          ? '\n\n'
          : ' ';
  return '$played$gap$result'.replaceFirst(_resultTag, '[Result "$result"]');
}

@visibleForTesting
String appendMoveToPgn(
  String pgn, {
  required Position before,
  required String san,
  num? clock,
  String result = '*',
}) {
  final played = pgn.trimRight().replaceFirst(_pgnResult, '').trimRight();
  final hasMoves = played.isNotEmpty && !played.endsWith(']');
  final number =
      before.turn == Side.white
          ? '${before.fullmoves}. '
          : hasMoves && !played.endsWith('}')
          ? ''
          : '${before.fullmoves}... ';
  final gap =
      hasMoves
          ? ' '
          : played.isEmpty
          ? ''
          : '\n\n';
  var time = '';
  if (clock != null && clock >= 0) {
    final seconds = clock.round();
    String two(int value) => value.toString().padLeft(2, '0');
    time =
        ' { [%clk ${seconds ~/ 3600}:${two(seconds ~/ 60 % 60)}:${two(seconds % 60)}] }';
  }
  return pgnWithResult('$played$gap$number$san$time', result);
}

({int ply, String fen, String? lastMove}) _endOf(String pgn) {
  if (resolveFinalPositionFromPgn(pgn) case final end?) {
    return (
      ply: plyFromFen(end.fen) ?? end.moveCount,
      fen: end.fen,
      lastMove: end.lastMoveUci,
    );
  }
  // No moves yet: the start, which need not be the usual one.
  var fen = Chess.initial.fen;
  try {
    fen = PgnGame.startingPosition(PgnGame.parsePgn(pgn).headers).fen;
  } catch (_) {
    // Unreadable notation is a board nobody has moved on.
  }
  return (ply: plyFromFen(fen) ?? 0, fen: fen, lastMove: null);
}

String? _resultOf(String pgn) {
  final token = _pgnResult.firstMatch(pgn.trimRight())?.group(0)?.trim();
  return canonicalLiveStatus(token);
}

/// `*`, `1-0`, `0-1` or `1/2-1/2`; null when [status] says nothing.
String? canonicalLiveStatus(String? status) => switch (GameStatus.fromString(
  status,
)) {
  GameStatus.ongoing => '*',
  GameStatus.whiteWins => '1-0',
  GameStatus.blackWins => '0-1',
  GameStatus.draw => '1/2-1/2',
  GameStatus.unknown => null,
};

/// Pieces and side to move. Castling and en passant fields are written
/// differently by different sources for the same position.
String? _positionKey(String? fen) =>
    fen?.trim().split(RegExp(r'\s+')).take(2).join(' ');

bool _differs(String? a, String? b) =>
    a != null && b != null && _positionKey(a) != _positionKey(b);

/// Whether both name the same pieces with the same side to move.
bool isSameLivePosition(String? a, String? b) =>
    a != null && b != null && !_differs(a, b);
