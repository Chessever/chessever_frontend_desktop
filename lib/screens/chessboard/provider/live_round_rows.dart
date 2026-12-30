import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:chessever/providers/live_stream_lifecycle_provider.dart';
import 'package:chessever/repository/supabase/game/game_stream_repository.dart';
import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart'
    show GameStatus;
import 'package:chessever/screens/tour_detail/games_tour/utils/live_game_position_resolver.dart';
import 'package:chessever/web/web_mount.dart';
import 'package:clock/clock.dart';
import 'package:flutter/foundation.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:http/http.dart' as http;

/// The rows of a round's games by id; null when the server has switched this
/// off.
typedef FetchLiveRound =
    Future<Map<String, LiveGameUpdate>?> Function(String roundId);

/// A game as the database has it, without its moves and players.
@immutable
class LiveRoundRow {
  const LiveRoundRow(this.row, {this.takenBack = const {}});

  final LiveGameUpdate row;

  /// What the database had before and withdrew ([liveRoundPositionKeys]). The
  /// feed can still bring it a minute later.
  final Set<String> takenBack;
}

/// Names a position by its ply, and once more together with its result.
List<String> liveRoundPositionKeys(String fen, GameStatus status) {
  final position =
      '${plyFromFen(fen)} ${fen.trim().split(RegExp(r'\s+')).take(4).join(' ')}';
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
/// The rows are for display only and never become the shared base game: they
/// have no moves, so a board would take its own next row for a step back.
class LiveRoundRows {
  LiveRoundRows(this._fetch, {Random? random}) : _random = random ?? Random();

  final FetchLiveRound _fetch;
  final Random _random;

  static const Duration pause = Duration(seconds: 3);
  static const Duration beforeStart = Duration(seconds: 10);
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
          round.answeredAt != null &&
          now.difference(round.answeredAt!).abs() < _current,
    );
  }

  /// Keeps [gameId] current while its card is on screen. Returns how to stop.
  void Function() watch(
    String roundId,
    String gameId,
    void Function(LiveRoundRow?) onRow,
  ) {
    final now = clock.now();
    _rounds.removeWhere(
      (id, round) =>
          id != roundId &&
          round.watchers.isEmpty &&
          !round.asking &&
          now.difference(round.answeredAt ?? now) > offPause,
    );
    final round = _rounds.putIfAbsent(roundId, _Round.new);
    (round.watchers[gameId] ??= {}).add(onRow);
    final answered = round.answeredAt;
    if (answered == null || now.difference(answered) > lookAgain) {
      round.nextAt ??= now.add(_gather);
    }
    _schedule();
    return () {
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
      if (at == null || round.asking || round.watchers.isEmpty) continue;
      if (next == null || at.isBefore(next)) next = at;
    }
    if (next == null) return;
    final wait = next.difference(clock.now());
    _timer = Timer(wait > Duration.zero ? wait : Duration.zero, () {
      final now = clock.now();
      for (final MapEntry(key: id, value: round) in _rounds.entries.toList()) {
        final at = round.nextAt;
        if (at == null || round.asking || round.watchers.isEmpty) continue;
        if (!at.isAfter(now)) unawaited(_ask(id, round));
      }
      _schedule();
    });
  }

  Future<void> _ask(String roundId, _Round round) async {
    round.asking = true;
    Duration? wait;
    try {
      final rows = await _fetch(roundId).timeout(_readLimit);
      if (_disposed) return;
      round.failures = 0;
      if (rows == null) {
        round.answeredAt = null;
        round.clear();
        wait = offPause;
      } else {
        round
          ..answeredAt = clock.now()
          ..take(rows);
        wait = _pauseAfter(round, rows.values);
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
    _rounds.clear();
  }
}

class _Round {
  final Map<String, Set<void Function(LiveRoundRow?)>> watchers = {};
  final Map<String, LiveRoundRow> rows = {};
  final Set<String> _steppedBack = {};
  DateTime? answeredAt;
  DateTime? nextAt;
  bool asking = false;
  bool wasPlayed = false;
  int failures = 0;

  void _tell(String gameId, LiveRoundRow? row) {
    for (final watcher in [...?watchers[gameId]]) {
      watcher(row);
    }
  }

  void clear() {
    final ids = rows.keys.toList();
    rows.clear();
    _steppedBack.clear();
    for (final id in ids) {
      _tell(id, null);
    }
  }

  void take(Map<String, LiveGameUpdate> answer) {
    for (final MapEntry(key: id, value: next) in answer.entries) {
      if (!isValidGameFen(next.fen)) continue;
      final held = rows[id];
      if (held?.row == next) {
        _steppedBack.remove(id);
        continue;
      }
      var takenBack = held?.takenBack ?? const <String>{};
      if (held != null && _isBehind(next, held.row)) {
        // Two answers in a row, or it was only one from another cache.
        if (_steppedBack.add(id)) continue;
        final was = liveRoundPositionKeys(
          held.row.fen!,
          GameStatus.fromString(held.row.status),
        );
        final samePosition = _position(next) == _position(held.row);
        takenBack = {...takenBack, samePosition ? was.last : was.first};
      }
      _steppedBack.remove(id);
      if (takenBack.isNotEmpty) {
        takenBack = takenBack.difference(
          liveRoundPositionKeys(
            next.fen!,
            GameStatus.fromString(next.status),
          ).toSet(),
        );
      }
      _tell(id, rows[id] = LiveRoundRow(next, takenBack: takenBack));
    }
  }

  static String _position(LiveGameUpdate row) =>
      liveRoundPositionKeys(row.fen!, GameStatus.unknown).first;

  static bool _isBehind(LiveGameUpdate next, LiveGameUpdate held) {
    final plies = (plyFromFen(next.fen) ?? 0) - (plyFromFen(held.fen) ?? 0);
    if (plies != 0) return plies < 0;
    final nextAt = DateTime.tryParse(next.lastMoveTime ?? '');
    final heldAt = DateTime.tryParse(held.lastMoveTime ?? '');
    if (nextAt != null && heldAt != null && nextAt != heldAt) {
      return nextAt.isBefore(heldAt);
    }
    return _position(next) == _position(held) &&
        GameStatus.fromString(held.status).isFinished &&
        !GameStatus.fromString(next.status).isFinished;
  }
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
    final json =
        jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
    if (json['off'] == true) return null;
    return {
      for (final row in (json['games'] as List).cast<Map<String, dynamic>>())
        row['id'] as String: LiveGameUpdate.fromLegacyMap(
          row['id'] as String,
          row,
        ),
    };
  });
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
