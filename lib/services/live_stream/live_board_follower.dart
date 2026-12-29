import 'dart:async';
import 'dart:math';

import 'package:chessever/repository/supabase/game/game_stream_repository.dart';
import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever/screens/tour_detail/games_tour/utils/live_game_position_resolver.dart';
import 'package:chessever/services/live_stream/live_board_reducer.dart';
import 'package:clock/clock.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Reads the full row of a game, once for all boards that ask at the moment.
class LiveExactRows {
  LiveExactRows(this._repository);

  final GameStreamRepository Function() _repository;
  final Map<String, Future<LiveGameUpdate?>> _reading = {};

  Future<LiveGameUpdate?> read(String gameId) =>
      _reading[gameId] ??= _repository()
          .fetchCurrentLiveGameUpdate(gameId)
          .timeout(const Duration(seconds: 10))
          .whenComplete(() => _reading.remove(gameId));
}

final liveExactRowsProvider = Provider<LiveExactRows>(
  (ref) => LiveExactRows(() => ref.read(gameStreamRepositoryProvider)),
);

/// What the board shows of the broadcast right now.
typedef LiveBoardView =
    ({
      /// The broadcast notation the board holds, never the reader's own moves.
      String pgn,

      /// The row shared with cards and clocks.
      GamesTourModel? game,

      /// The reader stands somewhere else than at the last broadcast move.
      bool hasUserVariation,
    });

/// Puts [row] on the board. [confirmed] when it was judged here already and
/// may also take something back.
typedef ApplyLiveRow = void Function(LiveGameUpdate row, {bool confirmed});

/// Follows one game for one open board.
///
/// Everything the stream and /api/live-round report goes through
/// [reduceLiveBoard]: a next move goes onto the board at once, a gap or a
/// correction makes it read the exact notation. Full rows of the database and
/// Realtime come past [takeRow] first, so that one running late does not undo
/// what the stream has brought.
class LiveBoardFollower {
  LiveBoardFollower({
    required this.gameId,
    required this.view,
    required this.apply,
    required this.readExact,
    required this.isStreamed,
    this.onEnd,
    Random? random,
  }) : _random = random ?? Random();

  final String gameId;
  final LiveBoardView? Function() view;
  final ApplyLiveRow apply;
  final Future<LiveGameUpdate?> Function(String gameId) readExact;
  final bool Function() isStreamed;

  /// The game has been over for [afterEnd]: nothing more to follow.
  final void Function()? onEnd;
  final Random _random;

  static const Duration afterEnd = Duration(seconds: 15);
  Timer? _endTimer;

  /// The stream is ahead of the database, so the notation can take a moment.
  static const List<Duration> _waits = [
    Duration.zero,
    Duration(milliseconds: 400),
    Duration(milliseconds: 800),
    Duration(milliseconds: 1500),
    Duration(seconds: 3),
    Duration(seconds: 6),
  ];

  /// Notation that could not be had is not asked for again at once.
  static const Duration _pause = Duration(seconds: 30);

  LiveBoardState? _state;
  LiveBoardIncoming? _latest;

  /// The position the table itself has had. What it withdraws after that is a
  /// move taken back, not a table that runs late.
  String? _inTable;

  _Wanted? _wanted;
  bool _repairing = false;
  int _attempt = 0;
  String? _failedKey;
  DateTime? _failedAt;
  String? _correctedKey;
  bool _disposed = false;

  /// The board by its own notation, with status and clocks of the shared row.
  LiveBoardState? _current() {
    final view = this.view();
    if (view == null) return null;
    final pgn = view.pgn;
    final state = _state?.rebasedOn(pgn) ?? LiveBoardState.fromPgn(pgn);
    final game = view.game;
    return state.copyWith(
      status: canonicalLiveStatus(game?.gameStatus.displayText),
      lastMoveTime: game?.lastMoveTime?.millisecondsSinceEpoch,
      clockWhite: _sameSecond(state.clockWhite, game?.whiteClockSeconds),
      clockBlack: _sameSecond(state.clockBlack, game?.blackClockSeconds),
      hasUserVariation: view.hasUserVariation,
    );
  }

  /// The shared row has whole seconds; the finer value stays while they agree.
  static num? _sameSecond(num? mine, int? shared) =>
      mine?.round() == shared ? mine : shared;

  void take(LiveBoardIncoming incoming) {
    if (_disposed) return;
    final current = _current();
    if (current == null) return;
    if (incoming.source == LiveBoardSource.stream) _latest = incoming;
    final decision = reduceLiveBoard(current, incoming);
    final state = _state = decision.state;
    switch (decision.action) {
      case LiveBoardAction.ignore:
        break;
      case LiveBoardAction.appendMove || LiveBoardAction.updateMeta:
        // Another board of the same game can have been faster.
        final shared = plyFromFen(view()?.game?.fen) ?? 0;
        apply(_rowOf(state), confirmed: shared <= state.ply);
      case LiveBoardAction.fetchExactPgn:
        _want(current, incoming.board);
    }
    checkEnd();
  }

  /// Judges a full row: applies it, drops it, or leaves it to the board's own
  /// rules by calling [passed].
  void takeRow(
    LiveGameUpdate row,
    LiveBoardSource source, {
    required void Function() passed,
  }) {
    final current = _current();
    final fen = resolveFreshestGameFen(
      fen: row.fen,
      pgn: row.pgn,
      lastMove: row.lastMove,
    );
    final ply = plyFromFen(fen);
    // Nothing but this kind of row so far: the board's own rules hold.
    final isMixed =
        current?.lastSource == LiveBoardSource.stream ||
        current?.lastSource == LiveBoardSource.liveRound ||
        isStreamed();
    if (current == null || fen == null || ply == null || !isMixed) {
      return passed();
    }
    final same = ply == current.ply && isSameLivePosition(fen, current.fen);
    if (!same && _inTable == _key(current.ply, current.fen)) return passed();
    if (same) _inTable = _key(ply, fen);
    if (ply > current.ply) {
      _inTable = _key(ply, fen);
      passed();
      // The stream may be one move further still.
      return _catchUp();
    }

    final decision = reduceLiveBoard(
      current,
      LiveBoardIncoming(
        source: source,
        at: clock.now().millisecondsSinceEpoch,
        streamAlive: isStreamed(),
        board: LiveWireBoard(
          id: gameId,
          ply: ply,
          fen: fen,
          status: canonicalLiveStatus(row.status),
          lastMove: row.lastMove,
          lastMoveTime:
              DateTime.tryParse(row.lastMoveTime ?? '')?.millisecondsSinceEpoch,
          clockWhite: row.lastClockWhite,
          clockBlack: row.lastClockBlack,
        ),
      ),
    );
    _state = decision.state;
    // This is the exact row the reducer asks for.
    if (decision.fetchExactPgn) return apply(row, confirmed: true);
    if (!same) return;
    // The official notation of the position on the board, with the result and
    // the clocks the reducer settled on: this row can be older than they are.
    apply(_withFactsOf(row, decision.state), confirmed: true);
    checkEnd();
  }

  /// A finished game is followed a little longer, for a last correction, and
  /// then no more.
  void checkEnd() {
    if (_disposed) return;
    if (!(_current()?.isFinished ?? false)) {
      _endTimer?.cancel();
      _endTimer = null;
      return;
    }
    _endTimer ??= Timer(afterEnd, () {
      _endTimer = null;
      // Still reading the last moves: a little longer.
      _repairing ? checkEnd() : onEnd?.call();
    });
  }

  LiveGameUpdate _rowOf(LiveBoardState state) {
    return LiveGameUpdate(
      gameId: gameId,
      pgn: state.pgn,
      // As the board writes it itself, or it would parse everything anew.
      fen: resolveFinalPositionFromPgn(state.pgn)?.fen ?? state.fen,
      lastMove: state.lastMove,
      lastMoveTime: _timeOf(state.lastMoveTime, view()?.game?.lastMoveTime),
      lastClockWhite: state.clockWhite,
      lastClockBlack: state.clockBlack,
      status: state.status,
    );
  }

  static LiveGameUpdate _withFactsOf(
    LiveGameUpdate row,
    LiveBoardState state,
  ) => LiveGameUpdate(
    gameId: row.gameId,
    pgn: row.pgn,
    fen: row.fen,
    lastMove: row.lastMove,
    lastMoveTime: _timeOf(
      state.lastMoveTime,
      DateTime.tryParse(row.lastMoveTime ?? ''),
    ),
    lastClockWhite: state.clockWhite,
    lastClockBlack: state.clockBlack,
    status: state.status,
    players: row.players,
    isFullRow: row.isFullRow,
  );

  /// The table counts microseconds: the same moment must stay the same.
  static String? _timeOf(int? movedAt, DateTime? exact) =>
      movedAt == null
          ? null
          : (exact?.millisecondsSinceEpoch == movedAt
                  ? exact!
                  : DateTime.fromMillisecondsSinceEpoch(movedAt, isUtc: true))
              .toIso8601String();

  static String _key(int ply, String? fen) =>
      '$ply ${fen?.trim().split(RegExp(r'\s+')).take(2).join(' ')}';

  void _want(LiveBoardState current, LiveWireBoard board) {
    final key = _key(board.ply, board.fen);
    // A correction can stay marked as one in every later frame.
    if (key == _correctedKey && board.ply == current.ply) return;
    final failedAt = _failedAt;
    if (key == _failedKey &&
        failedAt != null &&
        clock.now().difference(failedAt) < _pause) {
      return;
    }
    // A newer move has not been waited for yet.
    if (board.ply > (_wanted?.ply ?? -1)) _attempt = 0;
    _wanted = (
      key: key,
      ply: board.ply,
      fen: board.fen,
      isForward: board.ply > current.ply,
    );
    if (!_repairing) unawaited(_repair());
  }

  Future<void> _repair() async {
    _repairing = true;
    try {
      while (_attempt < _waits.length) {
        final wait = _waits[_attempt++];
        // Many readers miss the same move: not all in the same instant.
        final spread = Duration(milliseconds: _random.nextInt(150));
        await Future<void>.delayed(
          wait * (1 + _random.nextDouble() * 0.5) + spread,
        );
        if (_disposed || _wanted == null) return;
        LiveGameUpdate? row;
        try {
          row = await readExact(gameId);
        } catch (_) {
          continue;
        }
        final wanted = _wanted;
        if (_disposed || wanted == null) return;
        if (row != null && _applyExact(row, wanted)) {
          _wanted = null;
          return;
        }
      }
      _failedKey = _wanted?.key;
      _failedAt = clock.now();
      _wanted = null;
    } finally {
      _repairing = false;
    }
  }

  /// Whether [row] is what was [wanted]. An older one that still leads on from
  /// the board is taken as well, but the reading goes on.
  bool _applyExact(LiveGameUpdate row, _Wanted wanted) {
    final pgn = row.pgn?.trim() ?? '';
    final current = _current();
    if (current == null) return true;
    final end = LiveBoardState.fromPgn(pgn);
    // Meanwhile the board got there by another way.
    if (wanted.isForward && current.ply >= wanted.ply) return true;
    final isIt =
        wanted.isForward
            ? end.ply >= wanted.ply
            : wanted.fen == null
            ? end.ply == wanted.ply
            : isSameLivePosition(end.fen, wanted.fen);
    if (!isIt && end.ply <= current.ply) return false;
    if (isIt && !wanted.isForward) _correctedKey = wanted.key;
    _inTable = _key(end.ply, end.fen);
    apply(row, confirmed: true);
    // The table can be a move behind one the stream has told already.
    _catchUp();
    return isIt || (wanted.isForward && (_current()?.ply ?? 0) >= wanted.ply);
  }

  /// Plays what the stream said while the board had no notation to add it to.
  void _catchUp() {
    final latest = _latest, current = _current();
    if (latest == null || current == null) return;
    if (latest.board.ply != current.ply + 1) return;
    take(
      LiveBoardIncoming(
        source: latest.source,
        at: latest.at,
        streamAlive: latest.streamAlive,
        board: latest.board,
      ),
    );
  }

  void dispose() {
    _disposed = true;
    _endTimer?.cancel();
    _wanted = null;
  }
}

typedef _Wanted = ({String key, int ply, String? fen, bool isForward});
