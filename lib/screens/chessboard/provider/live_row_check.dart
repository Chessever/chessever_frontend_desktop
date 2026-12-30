import 'dart:async';

import 'package:chessever/providers/live_stream_lifecycle_provider.dart';
import 'package:chessever/repository/supabase/game/game_stream_repository.dart';
import 'package:clock/clock.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Asks the server which row is right when the live feed brings one older than
/// what a card shows: a move taken back, or only a late row.
///
/// Under load the feed runs a minute late, and then nearly every row of every
/// card is late. Each used to be asked about on its own: one reader of the
/// World Blitz sent 20 questions a second, which made the database busier and
/// the feed later still. So all cards of an app share one question at a time,
/// and a game is not asked about again at once.
class LiveRowCheck {
  LiveRowCheck(this._repository);

  final GameStreamRepository Function() _repository;

  /// Between two questions; doubled after each that fails.
  static const Duration gap = Duration(seconds: 2);
  static const Duration longestGap = Duration(seconds: 30);

  /// Between two questions about the same game; doubled while the answer stays
  /// the same.
  static const Duration gamePause = Duration(seconds: 10);
  static const Duration longestGamePause = Duration(seconds: 40);

  /// How long a row the server has answered with a newer one counts as late.
  static const Duration lateFor = Duration(minutes: 1);
  static const int mostGames = 30;
  static const Duration _readLimit = Duration(seconds: 10);

  final Map<String, _CheckedGame> _games = {};
  Duration _gap = gap;
  DateTime? _askedAt;
  Timer? _timer;
  bool _asking = false;
  bool _active = true;
  bool _disposed = false;

  /// False while the app is hidden: nothing is asked then.
  set active(bool value) {
    _active = value;
    _schedule();
  }

  /// The row the server has once it was asked about [rejected]. [cancel] when
  /// nobody waits for it any more.
  ({Future<LiveGameUpdate> answer, void Function() cancel}) ask(
    String gameId,
    LiveGameUpdate rejected,
  ) {
    final game = _games.putIfAbsent(gameId, _CheckedGame.new);
    final waiter = Completer<LiveGameUpdate>();
    game.waiting[waiter] = rejected;
    _schedule();
    return (answer: waiter.future, cancel: () => game.waiting.remove(waiter));
  }

  void _schedule() {
    _timer?.cancel();
    _timer = null;
    if (_disposed || !_active || _asking) return;
    final now = clock.now();
    DateTime? next;
    for (final game in _games.values) {
      final due = game.dueAt(now);
      if (due != null && (next == null || due.isBefore(next))) next = due;
    }
    if (next == null) return;
    var wait = next.difference(now);
    if (_askedAt case final asked?) {
      // Also a moment after [now]; further off, the computer's clock was set.
      final left = _gap - now.difference(asked).abs();
      if (left > wait) wait = left;
    }
    // Never at once: cards built in the same frame share the question.
    _timer = Timer(wait > Duration.zero ? wait : Duration.zero, _read);
  }

  Future<void> _read() async {
    final now = clock.now();
    final due = <({String id, DateTime at})>[
      for (final MapEntry(key: id, value: game) in _games.entries)
        if (game.dueAt(now) case final at? when !at.isAfter(now))
          (id: id, at: at),
    ]..sort((a, b) => a.at.compareTo(b.at));
    if (due.isEmpty) return _schedule();

    final asked = {
      for (final (:id, at: _) in due.take(mostGames))
        id: Map.of(_games[id]!.waiting),
    };
    _asking = true;
    _askedAt = now;
    try {
      final rows = await _repository()
          .fetchCurrentLiveGameUpdates(asked.keys.toList(growable: false))
          .timeout(_readLimit);
      if (_disposed) return;
      _gap = gap;
      for (final MapEntry(key: id, value: waiting) in asked.entries) {
        _games[id]!.answered(rows[id], waiting);
      }
    } catch (_) {
      // Everybody goes on waiting: a move taken back must not be lost.
      _gap = _gap * 2 > longestGap ? longestGap : _gap * 2;
    } finally {
      _asking = false;
      final now = clock.now();
      _games.removeWhere((_, game) => game.isForgotten(now));
      _schedule();
    }
  }

  void dispose() {
    _disposed = true;
    _timer?.cancel();
    _games.clear();
  }
}

class _CheckedGame {
  final Map<Completer<LiveGameUpdate>, LiveGameUpdate> waiting = {};

  /// Rows the server has answered with another one, and when.
  final Map<LiveGameUpdate, DateTime> _late = {};
  LiveGameUpdate? _answer;
  Duration _pause = LiveRowCheck.gamePause;
  DateTime? _nextAt;

  /// When somebody waiting may be answered; null when nobody waits.
  DateTime? dueAt(DateTime now) {
    DateTime? first;
    for (final row in waiting.values) {
      // Known to be late, so there is nothing to ask, unless the feed says
      // nothing else for so long that the game may really be back there.
      final at = _late[row]?.add(LiveRowCheck.lateFor) ?? now;
      if (first == null || at.isBefore(first)) first = at;
    }
    final next = _nextAt;
    return first == null || next == null || next.isBefore(first) ? first : next;
  }

  void answered(
    LiveGameUpdate? row,
    Map<Completer<LiveGameUpdate>, LiveGameUpdate> asked,
  ) {
    final now = clock.now();
    final longer = _pause * 2;
    _pause =
        row != null && row != _answer
            ? LiveRowCheck.gamePause
            : longer > LiveRowCheck.longestGamePause
            ? LiveRowCheck.longestGamePause
            : longer;
    _nextAt = now.add(_pause);
    if (row == null) return;
    _answer = row;
    _late.removeWhere((_, at) => now.difference(at) >= LiveRowCheck.lateFor);
    for (final MapEntry(key: waiter, value: rejected) in asked.entries) {
      if (rejected != row) _late[rejected] = now;
      if (waiting.remove(waiter) != null) waiter.complete(row);
    }
  }

  bool isForgotten(DateTime now) =>
      waiting.isEmpty &&
      (_nextAt == null || now.difference(_nextAt!) >= LiveRowCheck.lateFor);
}

final liveRowCheckProvider = Provider<LiveRowCheck>((ref) {
  final check = LiveRowCheck(() => ref.read(gameStreamRepositoryProvider));
  ref.listen<bool>(
    liveGameStreamingLifecycleProvider,
    (_, active) => check.active = active,
    fireImmediately: true,
  );
  ref.onDispose(check.dispose);
  return check;
});
