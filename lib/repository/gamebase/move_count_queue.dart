import 'dart:async';

import 'package:chessever/repository/gamebase/gamebase_repository.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Who asks for the move counts of a position.
enum MoveCountAsker {
  /// The Explorer beside a board. Only the newest position is of interest,
  /// whichever board it stands on.
  explorer,

  /// Toby's Book labels: also only for the position now on the board.
  toby,

  /// A game report or the judge of a played game: every answer is needed, in
  /// order, after everything a reader is waiting for.
  report,
}

/// A newer position took this question's place before it was sent.
class MoveCountSuperseded implements Exception {
  const MoveCountSuperseded();
}

/// The one way to the server for move counts by position.
///
/// A count deep in a game can hold a database connection for many seconds,
/// and the server finishes it even when nobody waits any more. So a window
/// has one count on its way, for all its boards together. Meanwhile only the
/// newest position waits; those stepped over are never asked.
class MoveCountQueue {
  /// How long a position must stand still before it is asked about.
  static const Duration rest = Duration(milliseconds: 400);

  /// The same while the board replays its line by itself: longer than a step.
  static const Duration replayRest = Duration(seconds: 2);

  /// A count slower than this no longer holds up the next one.
  static const Duration patience = Duration(seconds: 10);

  /// A report has given up on an answer by then.
  static const Duration _reportPatience = Duration(seconds: 12);

  /// Whether the board in front replays its line by itself.
  bool replaying = false;

  Duration get currentRest => replaying ? replayRest : rest;

  bool _chosen = false;

  /// The reader picked the next position with a click, rather than stepping.
  void moveChosen() => _chosen = true;

  bool takeChosen() {
    final chosen = _chosen;
    _chosen = false;
    return chosen;
  }

  final Map<MoveCountAsker, _Ask> _newest = {};
  final List<_Ask> _inOrder = [];

  /// On the wire, also when slower than [patience].
  final Map<String, _Ask> _sent = {};
  _Ask? _running;
  Timer? _patience;
  bool _disposed = false;

  /// The latest answer: the Explorer and Toby ask about the same position.
  (String, GamebaseResponse)? _latest;
  final Stopwatch _latestAge = Stopwatch();
  static const Duration _latestKeptFor = Duration(minutes: 2);

  Future<GamebaseResponse> ask({
    required MoveCountAsker asker,
    required String fen,
    List<String> moves = const [],
    String filters = '',
    required Future<GamebaseResponse> Function() send,
  }) {
    final key = '$fen|${moves.join(' ')}|$filters';
    if (asker != MoveCountAsker.report) withdraw(asker);
    if (_latest case (final latest, final answer)?
        when latest == key && _latestAge.elapsed < _latestKeptFor) {
      return Future.value(answer);
    }
    if (_sent[key] case final sent?) return sent.answer.future;
    final ask =
        _newest.values.where((ask) => ask.key == key).firstOrNull ??
        _Ask(key, send);
    if (asker == MoveCountAsker.report) {
      _inOrder.add(ask);
    } else {
      _newest[asker] = ask;
    }
    _next();
    return ask.answer.future;
  }

  /// The position [asker] waits for is no longer of interest; with [question]
  /// only if that is the one waiting. A count already on its way is left to
  /// finish.
  void withdraw(MoveCountAsker asker, [Future<GamebaseResponse>? question]) {
    final ask = _newest[asker];
    if (ask == null ||
        (question != null && !identical(ask.answer.future, question))) {
      return;
    }
    _newest.remove(asker);
    if (_newest.containsValue(ask) || _inOrder.contains(ask)) return;
    ask.drop();
  }

  void _next() {
    if (_disposed) return;
    while (_inOrder.isNotEmpty &&
        _inOrder.first.waited.elapsed > _reportPatience) {
      final late = _inOrder.removeAt(0);
      if (!_newest.containsValue(late)) late.drop();
    }
    final ask =
        _newest[MoveCountAsker.explorer] ??
        _newest[MoveCountAsker.toby] ??
        _inOrder.firstOrNull;
    if (ask == null) return;
    if (_running != null) {
      _patience ??= Timer(patience - _running!.sentFor.elapsed, () {
        _patience = null;
        _running = null;
        _next();
      });
      return;
    }
    _newest.removeWhere((_, waiting) => identical(waiting, ask));
    _inOrder.remove(ask);
    unawaited(_send(ask));
  }

  Future<void> _send(_Ask ask) async {
    _running = _sent[ask.key] = ask;
    ask.sentFor.start();
    try {
      final response = await ask.send();
      _latest = (ask.key, response);
      _latestAge
        ..reset()
        ..start();
      ask.answer.complete(response);
    } catch (error, stack) {
      ask.answer.completeError(error, stack);
    } finally {
      if (identical(_sent[ask.key], ask)) _sent.remove(ask.key);
      if (identical(_running, ask)) {
        _patience?.cancel();
        _patience = null;
        _running = null;
        _next();
      }
    }
  }

  void dispose() {
    _disposed = true;
    _patience?.cancel();
  }
}

class _Ask {
  _Ask(this.key, this.send) {
    // Whoever asked may be gone by the time it ends.
    answer.future.ignore();
  }

  final String key;
  final Future<GamebaseResponse> Function() send;
  final Completer<GamebaseResponse> answer = Completer();
  final Stopwatch waited = Stopwatch()..start();
  final Stopwatch sentFor = Stopwatch();

  void drop() => answer.completeError(const MoveCountSuperseded());
}

/// One per window, shared by all its boards.
final moveCountQueueProvider = Provider<MoveCountQueue>((ref) {
  final queue = MoveCountQueue();
  ref.onDispose(queue.dispose);
  return queue;
});
