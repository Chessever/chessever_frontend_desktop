import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:flutter/foundation.dart';

/// What this tab knows about how the reader has seen the game on the board.
///
/// The two follow rules ([decideLiveRoundBoardFollow] and
/// `decideMatchPlayFocusFollow`) may only move a reader who watched the game
/// live here and saw it end. Someone who opened a finished game (a link, a
/// search, a list, Back, a reload) stays on it, however late the rest of the
/// event loads.
@immutable
class WatchedGame {
  const WatchedGame({
    required this.gameId,
    this.lastMoveTime,
    this.sawMove = false,
    this.sawEnd = false,
  });

  final String gameId;

  /// The latest move seen while the game had no result.
  final DateTime? lastMoveTime;

  /// A further move arrived while the reader watched.
  final bool sawMove;

  /// The result arrived while the reader watched.
  final bool sawEnd;
}

/// Folds one look at the open game into [previous].
///
/// "Not finished" alone proves nothing: a list row or a slow answer can still
/// say `*` for a game that ended long ago, and the result that follows seconds
/// later then looks like an ending. So the reader must also have seen a move
/// arrive before the result. Only feed times are compared, never the reader's
/// own clock, which may be wrong.
WatchedGame? observeWatchedGame({
  required WatchedGame? previous,
  required String? gameId,
  required bool isFinished,
  required DateTime? lastMoveTime,
}) {
  final id = gameId?.trim() ?? '';
  if (id.isEmpty) return null;
  final before = previous?.gameId == id ? previous : null;
  if (isFinished) {
    final watched = before?.sawMove ?? false;
    return WatchedGame(gameId: id, sawMove: watched, sawEnd: watched);
  }
  final known = before?.lastMoveTime;
  final advanced =
      known != null && lastMoveTime != null && lastMoveTime.isAfter(known);
  return WatchedGame(
    gameId: id,
    lastMoveTime: known == null || advanced ? lastMoveTime : known,
    sawMove: advanced || (before?.sawMove ?? false),
  );
}

/// The board left the screen. An ending nobody saw does not count, so only a
/// game already seen to its end is remembered.
WatchedGame? watchedGameAfterHiding(WatchedGame? previous) =>
    previous?.sawEnd == true ? previous : null;

/// Per-game facts needed to decide whether a spectator live-watching board K
/// of Round N should automatically advance to board K of Round N+1 when the
/// next round starts.
@immutable
class LiveRoundBoardGameFacts {
  const LiveRoundBoardGameFacts({
    required this.id,
    required this.boardNumber,
    required this.displayIndex,
    required this.isStarted,
    required this.isLive,
    required this.isFinished,
  });

  /// Facts of a feed row. A pairing carries the status `*` long before play,
  /// so an unfinished game is live only once it has a move or its round's
  /// scheduled start has passed. The schedule is needed too: the rail does not
  /// refresh the rows of a round the reader is not in.
  LiveRoundBoardGameFacts.fromStatus({
    required this.id,
    required this.boardNumber,
    required this.displayIndex,
    required GameStatus status,
    required bool hasMoves,
    bool roundHasStarted = false,
  }) : isFinished = status.isFinished,
       isLive = status.isOngoing && (hasMoves || roundHasStarted),
       isStarted = status.isFinished || hasMoves || roundHasStarted;

  final String id;

  /// Explicit 1-based board number from the broadcast, when available.
  final int? boardNumber;

  /// 1-based position within the round's display order; used as a fallback
  /// only when rounds do not populate [boardNumber].
  final int displayIndex;

  /// True once the game is under way or over, distinguishing an active round
  /// from future scheduled pairings.
  final bool isStarted;

  /// Under way, with no result yet.
  final bool isLive;
  final bool isFinished;
}

/// One round slice in newest-first rail display order (index 0 is the newest
/// round, higher indices are earlier rounds).
@immutable
class LiveRoundBoardRoundFacts {
  const LiveRoundBoardRoundFacts({required this.roundId, required this.games});

  final String roundId;
  final List<LiveRoundBoardGameFacts> games;
}

@immutable
class LiveRoundBoardFollowState {
  const LiveRoundBoardFollowState({
    required this.focusedGameId,
    required this.startedNewerMatchingGameIds,
    required this.suppressed,
  });

  final String focusedGameId;

  /// Matching same-board game ids in newer rounds that were already started
  /// when we began observing [focusedGameId] (or that we already evaluated).
  final Set<String> startedNewerMatchingGameIds;

  /// True when a newer round's matching board had already started at the time
  /// the reader focused [focusedGameId]. Reviewing an older round while a
  /// newer round is already underway must never yank the reader away.
  final bool suppressed;
}

@immutable
class LiveRoundBoardFollowDecision {
  const LiveRoundBoardFollowDecision({
    required this.state,
    this.followGameId,
    this.followRoundId,
  });

  final LiveRoundBoardFollowState? state;
  final String? followGameId;
  final String? followRoundId;
}

/// Pure decision function for live-round same-board auto-follow.
///
/// Mirrors `decideMatchPlayFocusFollow`:
/// - Watches the spectator's currently focused board slot (preferring explicit
///   1-based `boardNumber`, falling back to `displayIndex` when a round omits
///   board numbers).
/// - Suppresses auto-follow if a newer round's matching board was ALREADY
///   started when the spectator opened this game (so browsing past rounds is
///   never interrupted).
/// - Waits while the focused game has no result, so an ongoing game is never
///   yanked mid-play.
/// - Never moves a reader who did not watch the focused game live to its end
///   ([sawFocusedGameEnd], see [observeWatchedGame]).
/// - Never discards unsaved analysis (`isUserAnalysing()`).
/// - When the next round starts and publishes the same board slot, returns its
///   `followGameId` + `followRoundId` so the board advances smoothly in place.
LiveRoundBoardFollowDecision decideLiveRoundBoardFollow({
  required LiveRoundBoardFollowState? previous,
  required String? focusedGameId,
  required List<LiveRoundBoardRoundFacts> rounds,
  required bool sawFocusedGameEnd,
  required bool Function() isUserAnalysing,
}) {
  final focusId = focusedGameId?.trim() ?? '';
  if (focusId.isEmpty || rounds.isEmpty) {
    return const LiveRoundBoardFollowDecision(state: null);
  }

  var focusedRoundIndex = -1;
  LiveRoundBoardGameFacts? focusedGame;
  for (var roundIdx = 0; roundIdx < rounds.length; roundIdx++) {
    for (final game in rounds[roundIdx].games) {
      if (game.id == focusId) {
        focusedRoundIndex = roundIdx;
        focusedGame = game;
        break;
      }
    }
    if (focusedGame != null) break;
  }
  if (focusedGame == null || focusedRoundIndex < 0) {
    return const LiveRoundBoardFollowDecision(state: null);
  }

  final explicitBoard =
      focusedGame.boardNumber != null && focusedGame.boardNumber! > 0
          ? focusedGame.boardNumber!
          : null;
  final targetSlot = explicitBoard ?? focusedGame.displayIndex;
  if (targetSlot <= 0) {
    return const LiveRoundBoardFollowDecision(state: null);
  }

  // `rounds` is newest-first, so indices 0 .. focusedRoundIndex - 1 are newer
  // rounds than the focused game's round.
  final newerMatches = <({String roundId, LiveRoundBoardGameFacts game})>[];
  for (var roundIdx = 0; roundIdx < focusedRoundIndex; roundIdx++) {
    final round = rounds[roundIdx];
    LiveRoundBoardGameFacts? match;
    if (explicitBoard != null) {
      for (final game in round.games) {
        if (game.boardNumber == explicitBoard) {
          match = game;
          break;
        }
      }
      // Only fall back to displayIndex if the newer round omits board numbers
      // altogether; never jump to a different explicit board number.
      if (match == null &&
          round.games.every(
            (game) => game.boardNumber == null || game.boardNumber! <= 0,
          )) {
        for (final game in round.games) {
          if (game.displayIndex == explicitBoard) {
            match = game;
            break;
          }
        }
      }
    } else {
      for (final game in round.games) {
        if (game.displayIndex == targetSlot) {
          match = game;
          break;
        }
      }
    }
    if (match != null && match.id != focusId) {
      newerMatches.add((roundId: round.roundId, game: match));
    }
  }

  final startedNewer = <String>{
    for (final entry in newerMatches)
      if (entry.game.isStarted) entry.game.id,
  };

  if (previous == null || previous.focusedGameId != focusId) {
    return LiveRoundBoardFollowDecision(
      state: LiveRoundBoardFollowState(
        focusedGameId: focusId,
        startedNewerMatchingGameIds: Set<String>.unmodifiable(startedNewer),
        suppressed: startedNewer.isNotEmpty,
      ),
    );
  }

  final newlyStarted = startedNewer.difference(
    previous.startedNewerMatchingGameIds,
  );
  if (newlyStarted.isEmpty) {
    return LiveRoundBoardFollowDecision(state: previous);
  }

  final consumed = LiveRoundBoardFollowState(
    focusedGameId: focusId,
    startedNewerMatchingGameIds: Set<String>.unmodifiable(<String>{
      ...previous.startedNewerMatchingGameIds,
      ...startedNewer,
    }),
    suppressed: previous.suppressed,
  );
  if (previous.suppressed) {
    return LiveRoundBoardFollowDecision(state: consumed);
  }
  // Never yank the reader out of an ongoing game mid-play; hold the decision
  // unconsumed so the transition fires as soon as this game finishes.
  if (!focusedGame.isFinished) {
    return LiveRoundBoardFollowDecision(state: previous);
  }
  if (!sawFocusedGameEnd || isUserAnalysing()) {
    return LiveRoundBoardFollowDecision(state: consumed);
  }

  // Prefer the newest live matching board; otherwise take the nearest newer
  // started round's matching board.
  ({String roundId, LiveRoundBoardGameFacts game})? target;
  for (final entry in newerMatches) {
    if (!newlyStarted.contains(entry.game.id)) continue;
    if (entry.game.isLive) {
      target = entry;
      break;
    }
    target ??= entry;
  }
  return LiveRoundBoardFollowDecision(
    state: consumed,
    followGameId: target?.game.id,
    followRoundId: target?.roundId,
  );
}
