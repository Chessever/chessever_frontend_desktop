import 'dart:async';
import 'dart:math';

import 'package:chessever/repository/supabase/game/game_stream_repository.dart';
import 'package:chessever/screens/chessboard/provider/live_round_rows.dart';
import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:clock/clock.dart';
import 'package:collection/collection.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Fetches what the live feed lost for the games on screen.
///
/// Under load the feed drops changes for minutes and says nothing. A card then
/// counts the old player's clock down to zero, and a lost last move or result
/// never comes. So a running game is looked at a little after its clock has
/// run out without a result, or when its channel has been silent for a while.
/// All games due at that moment share one light read; only those that changed
/// are read in full, and that row goes into the same stream as a live move.
/// While nothing changes the pause doubles, so a long think costs next to
/// nothing.
class LiveFeedCatchUp {
  LiveFeedCatchUp(this._repository, {Random? random, bool Function(String)? isCovered})
    : _spread = (random ?? Random()).nextDouble(),
      _isCovered = isCovered;

  final GameStreamRepository Function() _repository;

  /// Whether the card of a game reads the database anyway.
  final bool Function(String gameId)? _isCovered;

  /// From 0 to 1. Hundreds of readers watch the same games: each waits up to
  /// twice the time given here, so they do not ask in the same second.
  final double _spread;

  Duration _spreadOut(Duration time) => time * (1 + _spread);

  static const Duration silentAfter = Duration(seconds: 25);
  static const Duration longestPause = Duration(seconds: 100);
  static const Duration afterResult = Duration(seconds: 15);
  static const Duration afterZero = Duration(seconds: 10);

  /// A game without a move for so long is not being played any more.
  static const Duration givenUpAfter = Duration(hours: 3);
  static const Duration tick = Duration(seconds: 5);
  static const Duration _readLimit = Duration(seconds: 10);

  /// Clocks run out one by one at the end of a round: one read for several.
  static const Duration _shortestGap = Duration(seconds: 10);

  final Set<LiveFeedChannel> _channels = {};
  final Map<String, int> _onScreen = {};
  Timer? _timer;
  DateTime? _askedAt;
  bool _asking = false;
  bool _disposed = false;

  LiveFeedChannel open(void Function(Map<String, LiveGameUpdate>) repair) {
    final channel = LiveFeedChannel._(this, repair, clock.now());
    _channels.add(channel);
    _timer ??= Timer.periodic(tick, (_) => unawaited(_look()));
    return channel;
  }

  void _close(LiveFeedChannel channel) {
    _channels.remove(channel);
    if (_channels.isEmpty) {
      _timer?.cancel();
      _timer = null;
    }
  }

  /// A card shows [gameId]. Returns how to take that back.
  void Function() show(String gameId) {
    _onScreen.update(gameId, (count) => count + 1, ifAbsent: () => 1);
    return () {
      final left = (_onScreen[gameId] ?? 1) - 1;
      left > 0 ? _onScreen[gameId] = left : _onScreen.remove(gameId);
    };
  }

  /// Another source knows another result than the feed has brought.
  void expectResult(String gameId) {
    for (final channel in _channels) {
      channel._games[gameId]?.expectResult();
    }
  }

  /// Another source knows that the game has begun.
  void expectStart(String gameId) {
    for (final channel in _channels) {
      channel._games[gameId]?.expectStart();
    }
  }

  Future<void> _look() async {
    if (_disposed || _asking) return;
    final now = clock.now();
    final asked = _askedAt;
    if (asked != null && now.difference(asked).abs() < _shortestGap) return;
    final due = <LiveFeedChannel, Map<String, LiveGameUpdate>>{};
    for (final channel in _channels) {
      final games = channel._due(now, _onScreen);
      if (games.isNotEmpty) due[channel] = games;
    }
    if (due.isEmpty) return;

    _asking = true;
    _askedAt = now;
    try {
      final repository = _repository();
      final states = await repository
          .fetchLiveGameStates({for (final games in due.values) ...games.keys})
          .timeout(_readLimit);
      final changed = <String>{
        for (final games in due.values)
          for (final row in games.values)
            if (states[row.gameId]?.differsFrom(row) ?? false) row.gameId,
      };
      final rows =
          changed.isEmpty
              ? const <String, LiveGameUpdate>{}
              : await repository
                  .fetchCurrentLiveGameUpdates(changed.toList(growable: false))
                  .timeout(_readLimit);
      if (_disposed) return;
      for (final MapEntry(key: channel, value: games) in due.entries) {
        if (_channels.contains(channel)) channel._answer(games, rows);
      }
    } catch (_) {
      // The feed may recover first; until then the pauses grow as if nothing
      // had changed, so an outage is not met by more questions.
      for (final MapEntry(key: channel, value: games) in due.entries) {
        channel._answer(games, const {});
      }
    } finally {
      _asking = false;
    }
  }

  void dispose() {
    _disposed = true;
    _channels.clear();
    _timer?.cancel();
    _timer = null;
  }
}

/// What a feed subscription tells its catch-up.
abstract interface class LiveFeedListener<T> {
  /// False while the app is hidden: the feed is off then. True again on
  /// return and whenever the feed opens anew: it reads all rows then.
  set active(bool value);

  /// Takes what the feed brought and returns what to show.
  T heard(T value);

  void close();
}

/// One feed subscription with the rows it brought last.
class LiveFeedChannel implements LiveFeedListener<Map<String, LiveGameUpdate>> {
  LiveFeedChannel._(this._owner, this._repair, this._heardAt);

  final LiveFeedCatchUp _owner;
  final void Function(Map<String, LiveGameUpdate>) _repair;
  final Map<String, _Watched> _games = {};
  DateTime _heardAt;

  bool _active = true;

  /// The next rows are read, not played just now.
  bool _readAgain = true;

  @override
  set active(bool value) {
    _active = value;
    if (value) _readAgain = true;
  }

  /// The feed repeats every row it holds with each change, also those a repair
  /// has overtaken.
  @override
  Map<String, LiveGameUpdate> heard(Map<String, LiveGameUpdate> rows) {
    _heardAt = clock.now();
    final shown = <String, LiveGameUpdate>{};
    _games.removeWhere((id, _) => !rows.containsKey(id));
    for (final MapEntry(key: id, value: row) in rows.entries) {
      final game = _games.putIfAbsent(id, () => _Watched(row, _owner))
        ..hear(row, readAgain: _readAgain);
      shown[id] = game.row;
    }
    _readAgain = false;
    return shown;
  }

  Map<String, LiveGameUpdate> _due(DateTime now, Map<String, int> onScreen) {
    if (!_active) return const {};
    final silent =
        now.difference(_heardAt) >=
        _owner._spreadOut(LiveFeedCatchUp.silentAfter);
    final shown = _games.entries.where(
      (game) =>
          onScreen.containsKey(game.key) &&
          !(_owner._isCovered?.call(game.key) ?? false),
    );
    final due = {
      for (final MapEntry(key: id, value: game) in shown)
        if (game.isDue(now, silent: silent)) id: game.row,
    };
    if (silent && due.isNotEmpty) {
      // Games that have not begun are no reason to ask, but the first move can
      // be lost like any other.
      for (final MapEntry(key: id, value: game) in shown) {
        if (game.waitsForStart(now) || game.isDueSoon(now, silent: silent)) {
          due[id] = game.row;
        }
      }
    }
    return due;
  }

  void _answer(
    Map<String, LiveGameUpdate> asked,
    Map<String, LiveGameUpdate> rows,
  ) {
    // One lost change proves the feed broken: the others are not left alone
    // for longer then.
    final repaired = asked.entries.any(
      (game) => rows[game.key] != null && rows[game.key] != game.value,
    );
    for (final MapEntry(key: id, value: before) in asked.entries) {
      final game = _games[id];
      // The feed was faster than the read.
      if (game == null || !identical(game.row, before)) continue;
      final row = rows[id];
      if (row == null || row == before) {
        game.nothingNew(sureOfFeed: !repaired);
      } else {
        game.repair(row);
      }
    }
    if (repaired) {
      _repair({
        for (final MapEntry(key: id, value: game) in _games.entries)
          id: game.row,
      });
    }
  }

  @override
  void close() => _owner._close(this);
}

class _Watched {
  _Watched(this.row, this._owner)
    : fromFeed = row,
      _nextLook = clock.now(),
      _nextClockLook = clock.now() {
    _startClock(DateTime.tryParse(row.lastMoveTime ?? ''));
  }

  final LiveFeedCatchUp _owner;

  /// What is shown, and what the feed itself brought last.
  LiveGameUpdate row;
  LiveGameUpdate fromFeed;
  Duration _pause = LiveFeedCatchUp.silentAfter;
  DateTime _nextLook;
  DateTime _nextClockLook;
  bool _checkResult = false;
  bool _expected = false;
  bool _startExpected = false;

  /// When the running clock reaches zero; null when that says nothing.
  DateTime? _zeroAt;

  bool get _finished => GameStatus.fromString(row.status).isFinished;

  void hear(LiveGameUpdate next, {required bool readAgain}) {
    if (next == fromFeed) return;
    final overtaken = row != fromFeed;
    fromFeed = next;
    // Old moves the feed delivers late, after a read has overtaken them.
    if (overtaken && _isOlder(next, row)) return;
    final now = clock.now();
    _take(next, now, now);
    // A live move was made just now. Its time stamp is the server's, and the
    // reader's own clock can be minutes off.
    _startClock(readAgain ? DateTime.tryParse(next.lastMoveTime ?? '') : now);
  }

  void repair(LiveGameUpdate next) {
    final now = clock.now();
    _take(
      next,
      now.add(LiveFeedCatchUp.silentAfter),
      now.add(LiveFeedCatchUp._shortestGap),
    );
    _startClock(DateTime.tryParse(next.lastMoveTime ?? ''));
  }

  void _take(LiveGameUpdate next, DateTime look, DateTime clockLook) {
    final wasFinished = _finished;
    final moved =
        next.lastMove != row.lastMove || next.lastMoveTime != row.lastMoveTime;
    row = next;
    _pause = LiveFeedCatchUp.silentAfter;
    _nextLook = look;
    _nextClockLook = clockLook;
    _expected = false;
    // A result can arrive before the last move, or without it. One that brings
    // a move is complete.
    _checkResult = _finished && !wasFinished && !moved;
    if (_checkResult) {
      _nextLook = clock.now().add(
        _owner._spreadOut(LiveFeedCatchUp.afterResult),
      );
    }
  }

  /// A clock that is out already when its row comes says nothing about a lost
  /// move.
  void _startClock(DateTime? movedAt) {
    final side = row.fen?.split(' ').elementAtOrNull(1);
    final left = side == 'b' ? row.lastClockBlack : row.lastClockWhite;
    final zeroAt =
        movedAt == null || side == null || left == null
            ? null
            : movedAt.add(Duration(seconds: left.ceil()));
    _zeroAt = zeroAt != null && zeroAt.isAfter(clock.now()) ? zeroAt : null;
  }

  void nothingNew({required bool sureOfFeed}) {
    _checkResult = _expected = false;
    if (!sureOfFeed) _pause = LiveFeedCatchUp.silentAfter;
    _nextLook = _nextClockLook = clock.now().add(_pause);
    if (!sureOfFeed) return;
    final longer = _pause * 2;
    _pause =
        longer > LiveFeedCatchUp.longestPause
            ? LiveFeedCatchUp.longestPause
            : longer;
  }

  void expectResult() => _expected = true;

  /// Pairings are not asked for, so a dead feed would leave them at the start
  /// position for good.
  void expectStart() {
    if (_finished || row.lastMoveTime != null) return;
    _expected = true;
    if (_startExpected) return;
    _startExpected = true;
    _nextLook = clock.now().add(LiveFeedCatchUp._shortestGap * _owner._spread);
  }

  bool isDue(DateTime now, {required bool silent}) {
    if (_finished) {
      return (_checkResult || _expected) && !now.isBefore(_nextLook);
    }
    if (_expected && !now.isBefore(_nextLook)) return true;
    if (!_isPlayed(now)) return false;
    final zeroAt = _zeroAt;
    if (zeroAt != null &&
        !now.isBefore(
          zeroAt.add(_owner._spreadOut(LiveFeedCatchUp.afterZero)),
        ) &&
        !now.isBefore(_nextClockLook)) {
      return true;
    }
    return silent && !now.isBefore(_nextLook);
  }

  /// Taken along with a read that happens anyway, so that games do not each
  /// ask at their own moment.
  bool isDueSoon(DateTime now, {required bool silent}) =>
      !_finished && isDue(now.add(const Duration(seconds: 15)), silent: silent);

  bool waitsForStart(DateTime now) =>
      !_finished && row.lastMoveTime == null && !now.isBefore(_nextLook);

  bool _isPlayed(DateTime now) {
    final movedAt = DateTime.tryParse(row.lastMoveTime ?? '');
    return movedAt != null &&
        now.difference(movedAt).abs() < LiveFeedCatchUp.givenUpAfter;
  }

  static bool _isOlder(LiveGameUpdate a, LiveGameUpdate b) {
    final first = DateTime.tryParse(a.lastMoveTime ?? '');
    final second = DateTime.tryParse(b.lastMoveTime ?? '');
    return first != null && second != null && first.isBefore(second);
  }
}

final liveFeedCatchUpProvider = Provider<LiveFeedCatchUp>((ref) {
  final catchUp = LiveFeedCatchUp(
    () => ref.read(gameStreamRepositoryProvider),
    isCovered: (gameId) => ref.read(liveRoundRowsProvider).covers(gameId),
  );
  ref.onDispose(catchUp.dispose);
  return catchUp;
});

/// Watched by whatever shows a live game: only those are looked at.
final liveGameOnScreenProvider = Provider.autoDispose.family<void, String>((
  ref,
  gameId,
) {
  ref.onDispose(ref.read(liveFeedCatchUpProvider).show(gameId));
});
