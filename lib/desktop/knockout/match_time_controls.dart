/// Time-control segments of a match-play match, for the board rail and the
/// Games tab.
///
/// The rule is `lib/utils/match_time_control_segments.dart` (shared with the
/// phone). This file only feeds it: each played game's PGN `TimeControl` tag,
/// and side A's points from the match-play facts.
///
/// Rail and Games tab rows carry no PGN, and the games table has no clock
/// column, so the tag is read from the PGN once per game and kept for the
/// session (a game's clock never changes). Only played games of a match the
/// reader has open on screen are read.
library;

import 'dart:collection';

import 'package:chessever/desktop/knockout/match_play.dart';
import 'package:chessever/repository/supabase/game/game_repository.dart';
import 'package:chessever/utils/match_time_control_segments.dart';
import 'package:flutter/foundation.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

const int _cacheLimit = 4096;

/// Game id -> PGN `TimeControl` tag, oldest first.
final LinkedHashMap<String, String> _timeControlById =
    LinkedHashMap<String, String>();

void _remember(String id, String timeControl) {
  _timeControlById.remove(id);
  _timeControlById[id] = timeControl;
  while (_timeControlById.length > _cacheLimit) {
    _timeControlById.remove(_timeControlById.keys.first);
  }
}

@visibleForTesting
void resetMatchTimeControlCacheForTesting() => _timeControlById.clear();

@visibleForTesting
void rememberMatchTimeControlForTesting(String id, String timeControl) =>
    _remember(id, timeControl);

/// The `TimeControl` tags of the games in a comma-joined id list. Games whose
/// PGN has no readable tag are left out. A failed read returns what it has.
final matchGameTimeControlsProvider = FutureProvider.autoDispose
    .family<Map<String, String>, String>((ref, idsKey) async {
      final ids = [
        for (final id in idsKey.split(','))
          if (id.isNotEmpty) id,
      ];
      final missing = [
        for (final id in ids)
          if (!_timeControlById.containsKey(id)) id,
      ];
      if (missing.isNotEmpty) {
        try {
          final pgns = await ref
              .read(gameRepositoryProvider)
              .getGamePgnsByIds(missing);
          for (final MapEntry(key: id, value: pgn) in pgns.entries) {
            final tag = pgnTimeControlTag(pgn);
            if (tag != null) _remember(id, tag);
          }
        } catch (_) {
          // No segments is the old view; never fail the list over them.
        }
      }
      return {
        for (final id in ids)
          if (_timeControlById[id] case final tag?) id: tag,
      };
    });

/// The time-control segments of one match-play match, or an empty list.
///
/// [chronology] is the match, game 1 first ([MatchPlayMatch.chronologicalFacts]);
/// [anchorIsWhiteById] says whether side A has White in each game. A game's
/// inline PGN, when the row carries one, is read before anything is fetched.
/// Watches [matchGameTimeControlsProvider] only while a played game's clock
/// is still unknown.
List<MatchTimeControlSegment> watchMatchPlayTimeControlSegments(
  WidgetRef ref, {
  required List<MatchPlayGameFacts> chronology,
  required Map<String, bool> anchorIsWhiteById,
}) {
  final played = [
    for (final game in chronology)
      if (game.isFinished || game.hasMoves) game,
  ];
  if (played.length < 2) return const <MatchTimeControlSegment>[];
  final missing = <String>[];
  for (final game in played) {
    if (_timeControlById.containsKey(game.id)) continue;
    final inline = pgnTimeControlTag(game.pgn);
    if (inline != null) {
      _remember(game.id, inline);
    } else {
      missing.add(game.id);
    }
  }
  if (missing.isNotEmpty) {
    missing.sort();
    final fetched =
        ref.watch(matchGameTimeControlsProvider(missing.join(','))).valueOrNull;
    if (fetched == null) return const <MatchTimeControlSegment>[];
  }
  return matchPlayTimeControlSegments(
    chronology: chronology,
    anchorIsWhiteById: anchorIsWhiteById,
    timeControlOf: (id) => _timeControlById[id],
  );
}

/// [matchTimeControlSegments] over a match-play match. Pure.
List<MatchTimeControlSegment> matchPlayTimeControlSegments({
  required List<MatchPlayGameFacts> chronology,
  required Map<String, bool> anchorIsWhiteById,
  required String? Function(String gameId) timeControlOf,
}) {
  return matchTimeControlSegments([
    for (final game in chronology)
      () {
        final anchorIsWhite = anchorIsWhiteById[game.id] ?? true;
        final finished =
            game.isFinished &&
            game.whitePoints != null &&
            game.blackPoints != null;
        return MatchSegmentGame(
          id: game.id,
          timeControl: timeControlOf(game.id),
          played: game.isFinished || game.hasMoves,
          aPoints:
              finished
                  ? (anchorIsWhite ? game.whitePoints : game.blackPoints)
                  : null,
          bPoints:
              finished
                  ? (anchorIsWhite ? game.blackPoints : game.whitePoints)
                  : null,
        );
      }(),
  ]);
}
