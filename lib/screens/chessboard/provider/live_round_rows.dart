import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:chessever/providers/live_stream_lifecycle_provider.dart';
import 'package:chessever/repository/supabase/game/game_stream_repository.dart';
import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart'
    show GameStatus;
import 'package:chessever/screens/tour_detail/games_tour/utils/live_game_position_resolver.dart';
import 'package:chessever/services/live_stream/live_board_reducer.dart';
import 'package:chessever/services/live_stream/live_ws_client.dart';
import 'package:chessever/web/web_mount.dart';
import 'package:clock/clock.dart';
import 'package:flutter/foundation.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:http/http.dart' as http;

/// A round's games by id, and when the server read them.
typedef LiveRoundAnswer = ({DateTime? at, Map<String, LiveGameUpdate> rows});

/// Reads one round; null when the server has switched this off.
typedef FetchLiveRound = Future<LiveRoundAnswer?> Function(String roundId);

/// A game as the database has it, without its moves and players.
@immutable
class LiveRoundRow {
  const LiveRoundRow(this.row, {this.takenBack = const {}});

  final LiveGameUpdate row;

  /// What the database had before and withdrew ([liveRoundPositionKeys]). The
  /// feed can still bring it a minute later.
  final Set<String> takenBack;
}

/// Names a position by its ply, and once more together with its result. Pieces
/// and side to move only, as in [isSameLivePosition].
List<String> liveRoundPositionKeys(String fen, GameStatus status) {
  final position =
      '${plyFromFen(fen)} ${fen.trim().split(RegExp(r'\s+')).take(2).join(' ')}';
  return [position, '$position ${status.name}'];
}

/// Reads the rounds on screen from the database every few seconds, for the
/// cards.
///
/// The live feed runs a minute and more behind when thousands watch the same
/// round. The rows themselves are current, and /api/live-round answers for
/// all readers of a place with one small read. One question per round, shared
/// by all its cards, and none while the app is hidden or nothing is played.
///
/// Where the round is also streamed ([LiveRoundStream]), its frames land in
/// the same rows within a moment, and the questions become a rare safety net.
/// [reduceLiveBoard] decides for both what a card shows.
///
/// The rows are for display only and never become the shared base game: they
/// have no moves, so a board would take its own next row for a step back.
class LiveRoundRows {
  LiveRoundRows(this._fetch, {Random? random, LiveRoundStream? stream})
    : _random = random ?? Random(),
      _stream = stream {
    stream
      ?..onFrame = _takeFrame
      ..onAlive = _streamChanged;
  }

  final FetchLiveRound _fetch;
  final Random _random;
  final LiveRoundStream? _stream;

  static const Duration pause = Duration(seconds: 3);
  static const Duration beforeStart = Duration(seconds: 10);

  /// Between two questions about a round that is streamed: enough to notice a
  /// stream that has gone quiet, or a result it never got.
  static const Duration whileStreamed = Duration(seconds: 10);
  static const Duration longestPause = Duration(seconds: 30);
  static const Duration offPause = Duration(minutes: 5);

  /// A round that was over is looked at again when somebody opens it later.
  static const Duration lookAgain = Duration(minutes: 1);

  /// Cards built in the same frame share the first question.
  static const Duration _gather = Duration(milliseconds: 150);
  static const Duration _current = Duration(seconds: 15);
  static const Duration _givenUpAfter = Duration(hours: 3);
  static const Duration _readLimit = Duration(seconds: 8);

  final Map<String, _Round> _rounds = {};
  Timer? _timer;
  bool _active = true;
  bool _disposed = false;

  set active(bool value) {
    if (_active == value) return;
    _active = value;
    _stream?.active = value;
    if (value) {
      final soon = clock.now().add(_gather);
      for (final round in _rounds.values) {
        if (round.nextAt != null) round.nextAt = soon;
      }
    }
    _schedule();
  }

  LiveRoundRow? rowOf(String roundId, String gameId) =>
      _rounds[roundId]?.rows[gameId];

  /// Whether the database was asked about the game just now, so that nobody
  /// has to ask whether the feed has lost something.
  bool covers(String gameId) {
    final now = clock.now();
    return _rounds.values.any(
      (round) =>
          round.rows.containsKey(gameId) &&
          (round.isStreamed(gameId) ||
              (round.answeredAt != null &&
                  now.difference(round.answeredAt!).abs() < _current)),
    );
  }

  /// Whether the stream is connected and has reported on the game.
  bool isStreamed(String roundId, String gameId) =>
      _rounds[roundId]?.isStreamed(gameId) ?? false;

  /// Keeps an open board current: [onReport] gets everything a source says
  /// about the game, for the board to judge by its own notation. What is known
  /// already comes first. Returns how to stop.
  ///
  /// A board alone asks for no reads unless its round is streamed: it has
  /// Realtime and a safety read of its own. It takes part in what the cards
  /// and the rail ask for.
  void Function() follow(
    String roundId,
    String gameId,
    void Function(LiveBoardIncoming) onReport,
  ) {
    final round = _open(roundId);
    (round.followers[gameId] ??= {}).add(onReport);
    final stopStream = _stream?.watch(roundId, gameId);
    _schedule();
    var stopped = false;
    scheduleMicrotask(() {
      final known = round.states[gameId];
      if (stopped || _disposed || known == null) return;
      onReport(
        LiveBoardIncoming(
          source: known.lastSource ?? LiveBoardSource.liveRound,
          at: known.lastSourceAt,
          streamAlive: round.isStreamed(gameId),
          board: LiveWireBoard(
            id: gameId,
            ply: known.ply,
            status: known.status,
            fen: known.fen,
            lastMove: known.lastMove,
            lastMoveTime: known.lastMoveTime,
            clockWhite: known.clockWhite,
            clockBlack: known.clockBlack,
          ),
        ),
      );
    });
    return () {
      stopped = true;
      final followers = round.followers[gameId];
      followers?.remove(onReport);
      if (followers?.isEmpty ?? false) round.followers.remove(gameId);
      stopStream?.call();
      _schedule();
    };
  }

  bool _takeFrame(String roundId, LiveWsFrame frame) {
    final round = _rounds[roundId];
    if (round == null) return false;
    final readAt = round.readAt?.millisecondsSinceEpoch;
    var changed = false;
    for (final board in frame.boards) {
      round.streamed.add(board.id);
      // What a round looked like when its stream stopped long ago takes
      // nothing back from a later read of the table.
      final isStale =
          frame.isSnapshot &&
          readAt != null &&
          frame.pubAt < readAt &&
          board.ply < (round.states[board.id]?.ply ?? 0);
      if (isStale) continue;
      changed |= round.hear(
        LiveBoardIncoming(
          source: LiveBoardSource.stream,
          epoch: frame.epoch,
          seq: frame.seq,
          at: frame.pubAt,
          full: frame.isSnapshot,
          streamAlive: true,
          board: board,
        ),
      );
    }
    return changed;
  }

  void _streamChanged(String roundId, bool alive) {
    final round = _rounds[roundId];
    if (round == null || round.streamAlive == alive) return;
    round.streamAlive = alive;
    if (alive) {
      // The safety net under a stream that only a board follows.
      if (round.answeredAt == null) round.nextAt ??= clock.now().add(_gather);
      return _schedule();
    }
    round.streamed.clear();
    // The cards keep what they show and go on from the table.
    if (round.nextAt != null) round.nextAt = clock.now().add(_gather);
    _schedule();
  }

  _Round _open(String roundId) {
    final now = clock.now();
    _rounds.removeWhere(
      (id, round) =>
          id != roundId &&
          round.watchers.isEmpty &&
          round.followers.isEmpty &&
          !round.asking &&
          now.difference(round.answeredAt ?? now) > offPause,
    );
    return _rounds.putIfAbsent(roundId, _Round.new);
  }

  /// Keeps [gameId] current while its card is on screen. Returns how to stop.
  void Function() watch(
    String roundId,
    String gameId,
    void Function(LiveRoundRow?) onRow,
  ) {
    final now = clock.now();
    final round = _open(roundId);
    (round.watchers[gameId] ??= {}).add(onRow);
    final answered = round.answeredAt;
    if (answered == null || now.difference(answered) > lookAgain) {
      round.nextAt ??= now.add(_gather);
    }
    final stopStream = _stream?.watch(roundId, gameId);
    _schedule();
    return () {
      stopStream?.call();
      final watchers = round.watchers[gameId];
      watchers?.remove(onRow);
      if (watchers?.isEmpty ?? false) round.watchers.remove(gameId);
      _schedule();
    };
  }

  void _schedule() {
    _timer?.cancel();
    _timer = null;
    if (_disposed || !_active) return;
    DateTime? next;
    for (final round in _rounds.values) {
      final at = round.nextAt;
      if (at == null || round.asking || !round.isAskedFor) continue;
      if (next == null || at.isBefore(next)) next = at;
    }
    if (next == null) return;
    final wait = next.difference(clock.now());
    _timer = Timer(wait > Duration.zero ? wait : Duration.zero, () {
      final now = clock.now();
      for (final MapEntry(key: id, value: round) in _rounds.entries.toList()) {
        final at = round.nextAt;
        if (at == null || round.asking || !round.isAskedFor) continue;
        if (!at.isAfter(now)) unawaited(_ask(id, round));
      }
      _schedule();
    });
  }

  Future<void> _ask(String roundId, _Round round) async {
    round.asking = true;
    Duration? wait;
    try {
      final answer = await _fetch(roundId).timeout(_readLimit);
      if (_disposed) return;
      round.failures = 0;
      if (answer == null) {
        round.answeredAt = null;
        if (!round.streamAlive) round.clear();
        wait = offPause;
      } else {
        if (round.take(answer)) round.answeredAt = clock.now();
        wait = _pauseAfter(round, answer.rows.values);
        if (wait != null && round.streamAlive && wait < whileStreamed) {
          wait = whileStreamed;
        }
      }
    } catch (_) {
      final longer = pause * (1 << min(++round.failures, 4));
      wait = longer > longestPause ? longestPause : longer;
    } finally {
      round
        ..asking = false
        ..nextAt =
            wait == null
                ? null
                // Not everybody in the same second.
                : clock.now().add(wait * (0.9 + _random.nextDouble() * 0.2));
      _schedule();
    }
  }

  /// Looks at the whole answer: games that are only paired have no position
  /// yet, so [_Round.rows] leaves them out.
  Duration? _pauseAfter(_Round round, Iterable<LiveGameUpdate> answer) {
    final now = clock.now();
    var waiting = false, open = false;
    for (final row in answer) {
      if (GameStatus.fromString(row.status).isFinished) continue;
      open = true;
      final movedAt = DateTime.tryParse(row.lastMoveTime ?? '');
      if (movedAt == null) {
        waiting = true;
      } else if (now.difference(movedAt).abs() < _givenUpAfter) {
        round.wasPlayed = true;
        // A list of many rounds asks for one of them a second.
        final watched =
            _rounds.values.where((round) => round.watchers.isNotEmpty).length;
        final seconds = Duration(seconds: watched);
        return seconds > pause ? seconds : pause;
      }
    }
    if (waiting) return beforeStart;
    if (open) return lookAgain;
    // Over. Results are often corrected at the very end: one more look.
    final again = round.wasPlayed;
    round.wasPlayed = false;
    return again ? beforeStart : null;
  }

  void dispose() {
    _disposed = true;
    _timer?.cancel();
    _stream?.dispose();
    _rounds.clear();
  }
}

class _Round {
  final Map<String, Set<void Function(LiveRoundRow?)>> watchers = {};
  final Map<String, Set<void Function(LiveBoardIncoming)>> followers = {};
  final Map<String, LiveRoundRow> rows = {};
  final Map<String, LiveBoardState> states = {};

  /// The games the open stream has reported on.
  final Set<String> streamed = {};
  bool streamAlive = false;

  /// When the server read the rows, by its own clock.
  DateTime? readAt;
  DateTime? answeredAt;
  DateTime? nextAt;
  bool asking = false;
  bool wasPlayed = false;
  int failures = 0;

  bool get isAskedFor =>
      watchers.isNotEmpty || (streamAlive && followers.isNotEmpty);

  bool isStreamed(String gameId) => streamAlive && streamed.contains(gameId);

  void _tell(String gameId, LiveRoundRow? row) {
    for (final watcher in [...?watchers[gameId]]) {
      watcher(row);
    }
  }

  void clear() {
    final ids = rows.keys.toList();
    rows.clear();
    states.clear();
    readAt = null;
    for (final id in ids) {
      _tell(id, null);
    }
  }

  /// False for an answer from another cache, older than the one at hand.
  bool take(LiveRoundAnswer answer) {
    final at = answer.at, last = readAt;
    if (at != null && last != null) {
      if (at.isBefore(last)) return false;
      // The same read once more proves nothing about a move taken back.
      if (at.isAtSameMomentAs(last)) return true;
    }
    readAt = at ?? last;
    for (final MapEntry(key: id, value: row) in answer.rows.entries) {
      final ply = plyFromFen(row.fen);
      if (ply == null || !isValidGameFen(row.fen)) continue;
      hear(
        LiveBoardIncoming(
          source: LiveBoardSource.liveRound,
          at: (at ?? clock.now()).millisecondsSinceEpoch,
          streamAlive: isStreamed(id),
          board: liveWireBoardFromRow(row, ply: ply),
        ),
        row: row,
      );
    }
    return true;
  }

  /// Whether the card of the game shows something else now.
  bool hear(LiveBoardIncoming incoming, {LiveGameUpdate? row}) {
    final id = incoming.board.id;
    for (final follower in [...?followers[id]]) {
      follower(incoming);
    }
    final held = states[id];
    if (held == null) {
      if (incoming.board.fen == null) return false;
      return _show(id, states[id] = LiveBoardState.seed(incoming), row: row);
    }
    final decision = reduceLiveBoard(held, incoming);
    // A card draws no moves, so it need not wait for them.
    final next = decision.target ?? decision.state;
    states[id] = next;
    if (decision.action == LiveBoardAction.ignore || next.fen == null) {
      return false;
    }
    return _show(id, next, row: row, held: held);
  }

  bool _show(
    String id,
    LiveBoardState state, {
    LiveGameUpdate? row,
    LiveBoardState? held,
  }) {
    final was = rows[id];
    var takenBack = was?.takenBack ?? const <String>{};
    final status = GameStatus.fromString(state.status);
    if (held?.fen case final fen?) {
      final samePosition = isSameLivePosition(fen, state.fen);
      final keys = liveRoundPositionKeys(
        fen,
        GameStatus.fromString(held!.status),
      );
      if (!samePosition && state.ply <= held.ply) {
        takenBack = {...takenBack, keys.first};
      } else if (samePosition && held.isFinished && !state.isFinished) {
        takenBack = {...takenBack, keys.last};
      }
    }
    if (takenBack.isNotEmpty) {
      takenBack = takenBack.difference(
        liveRoundPositionKeys(state.fen!, status).toSet(),
      );
    }
    // Milliseconds are all the stream has; a row says it more exactly.
    final movedAt = state.lastMoveTime;
    final exact = [row?.lastMoveTime, was?.row.lastMoveTime].firstWhere(
      (time) =>
          movedAt != null &&
          DateTime.tryParse(time ?? '')?.millisecondsSinceEpoch == movedAt,
      orElse: () => null,
    );
    final shown = LiveRoundRow(
      LiveGameUpdate(
        gameId: id,
        fen: state.fen,
        lastMove: state.lastMove,
        lastMoveTime:
            exact ??
            (movedAt == null
                ? null
                : DateTime.fromMillisecondsSinceEpoch(
                  movedAt,
                  isUtc: true,
                ).toIso8601String()),
        lastClockWhite: state.clockWhite,
        lastClockBlack: state.clockBlack,
        status: state.status,
      ),
      takenBack: takenBack,
    );
    if (was?.row == shown.row && setEquals(was?.takenBack, takenBack)) {
      return false;
    }
    _tell(id, rows[id] = shown);
    return true;
  }
}

/// A row of the table in the words of the stream.
LiveWireBoard liveWireBoardFromRow(LiveGameUpdate row, {required int ply}) =>
    LiveWireBoard(
      id: row.gameId,
      ply: ply,
      status: canonicalLiveStatus(row.status),
      fen: row.fen,
      lastMove: row.lastMove,
      lastMoveTime:
          DateTime.tryParse(row.lastMoveTime ?? '')?.millisecondsSinceEpoch,
      clockWhite: row.lastClockWhite,
      clockBlack: row.lastClockBlack,
    );

/// The body of /api/live-round; null when it says that it is switched off.
@visibleForTesting
LiveRoundAnswer? parseLiveRound(String body) {
  final json = jsonDecode(body) as Map<String, dynamic>;
  if (json['off'] == true) return null;
  final at = json['at'];
  return (
    at:
        at is num
            ? DateTime.fromMillisecondsSinceEpoch(at.toInt(), isUtc: true)
            : null,
    rows: {
      for (final row in (json['games'] as List).cast<Map<String, dynamic>>())
        row['id'] as String: LiveGameUpdate.fromLegacyMap(
          row['id'] as String,
          row,
        ),
    },
  );
}

final liveRoundRowsProvider = Provider<LiveRoundRows>((ref) {
  final client = http.Client();
  final rows = LiveRoundRows((roundId) async {
    final path = '/api/live-round/$roundId';
    final response = await client.get(
      kIsWeb
          ? webOwnUrl(Uri.base, path, webMountPath)
          : Uri.https(chesseverComHost, path),
    );
    if (response.statusCode != 200) throw http.ClientException('No round');
    return parseLiveRound(utf8.decode(response.bodyBytes));
  }, stream: ref.watch(liveRoundStreamProvider));
  ref.listen<bool>(
    liveGameStreamingLifecycleProvider,
    (_, active) => rows.active = active,
    fireImmediately: true,
  );
  ref.onDispose(() {
    rows.dispose();
    client.close();
  });
  return rows;
});

typedef LiveRoundGame = ({String roundId, String gameId});

final liveRoundRowProvider = StateNotifierProvider.autoDispose
    .family<_RowNotifier, LiveRoundRow?, LiveRoundGame>((ref, game) {
      final rows = ref.watch(liveRoundRowsProvider);
      final notifier = _RowNotifier(rows.rowOf(game.roundId, game.gameId));
      ref.onDispose(rows.watch(game.roundId, game.gameId, notifier.take));
      return notifier;
    });

class _RowNotifier extends StateNotifier<LiveRoundRow?> {
  _RowNotifier(super.state);

  void take(LiveRoundRow? row) {
    if (mounted) state = row;
  }
}
