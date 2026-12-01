import 'package:collection/collection.dart';

import '../../screens/chessboard/analysis/chess_game.dart';
import '../../screens/chessboard/utils/chessever_annotation.dart';
import '../../screens/chessboard/utils/chessever_report_stamp.dart';
import 'engine/game_analysis_report.dart';

/// Engine evidence is reusable across records; permission to export it is not.
GameAnalysisReport? eligibleBoardOutputReport({
  required ChessGame game,
  required GameAnalysisReport? report,
  required bool explicitlyVisibleForActivation,
}) {
  if (!explicitlyVisibleForActivation ||
      report == null ||
      report.moves.isEmpty ||
      report.fingerprint != gameReportFingerprint(game)) {
    return null;
  }
  return report;
}

/// Shared by the Library action and successive-save routing regressions.
/// A resolver is allowed only for an unchanged opening record, never merely
/// because a committed working snapshot is clean.
Future<ChessGame> resolveBoardLibrarySaveGame({
  required bool useOpeningSource,
  required ChessGame workingGame,
  required Future<ChessGame> Function() resolveOpeningSource,
}) async => useOpeningSource ? await resolveOpeningSource() : workingGame;

/// Overlays a tab's user NAGs (`userMoveNagsProvider`) on the mainline. A user
/// quality glyph replaces the move's other quality and classification marks
/// and adds [kChesseverUserQualityOverrideNag], and drops the report stamp
/// ([kChesseverReportStampTag]). Merging twice gives the same
/// result as merging once.
ChessGame mergeUserMainlineNags(ChessGame game, Map<int, List<int>> userNags) {
  if (userNags.isEmpty) return game;
  bool isQuality(int nag) =>
      (nag >= 1 && nag <= 7) || isChesseverClassificationNag(nag);
  var changed = false;
  var userVerdict = false;
  final mainline = <ChessMove>[
    for (var index = 0; index < game.mainline.length; index++)
      (() {
        final overlay = userNags[index] ?? const <int>[];
        if (overlay.isEmpty) return game.mainline[index];
        final existing = game.mainline[index].nags ?? const <int>[];
        final overlayHasQuality = overlay.any(isQuality);
        if (overlayHasQuality) userVerdict = true;
        final mergedNags = <int>[
          ...overlay,
          ...existing.where(
            (nag) =>
                !overlay.contains(nag) &&
                !(overlayHasQuality &&
                    (isQuality(nag) ||
                        nag == kChesseverUserQualityOverrideNag ||
                        nag == kPgnNullAnnotationNag)),
          ),
          if (overlayHasQuality) kChesseverUserQualityOverrideNag,
        ];
        changed = true;
        return game.mainline[index].copyWith(
          nags: List<int>.unmodifiable(mergedNags),
        );
      })(),
  ];
  final merged = changed ? game.copyWith(mainline: mainline) : game;
  // A user verdict makes the PGN partly the user's: it must no longer vouch
  // for itself as ChessEver's analysis, even after a copy drops `$248`.
  return userVerdict ? withoutChesseverReportStamp(merged) : merged;
}

// Quality and positional symbols are independent fields. A late positional
// edit must not accidentally erase committed report quality, while an explicit
// late quality edit/clear must replace the whole verdict (including metadata).
List<int>? _rebaseNags(
  List<int>? before,
  List<int>? saved,
  List<int>? current,
) {
  if (const ListEquality<int>().equals(before, current)) return saved;
  bool quality(int nag) =>
      (nag >= 1 && nag <= 7) ||
      isChesseverClassificationNag(nag) ||
      nag == kChesseverUserQualityOverrideNag ||
      nag == kPgnNullAnnotationNag;
  final old = before ?? const <int>[];
  final now = current ?? const <int>[];
  final committed = saved ?? const <int>[];
  final verdictUnchanged = const SetEquality<int>().equals(
    old.where(quality).toSet(),
    now.where(quality).toSet(),
  );
  return [
    ...(verdictUnchanged ? committed : now).where(quality),
    for (final nag in {...committed, ...now})
      if (!quality(nag) &&
          (old.contains(nag) == now.contains(nag)
              ? committed.contains(nag)
              : now.contains(nag)))
        nag,
  ];
}

/// Promote the captured, successfully persisted snapshot, not today's report.
/// Rebase edits made during the await field-by-field onto that baseline. Only
/// matching move prefixes inherit annotations; deleted/replaced moves never
/// come back, and current variations are never replaced by an older snapshot.
ChessGame rebaseBoardAfterSavedSnapshot({
  required ChessGame before,
  required ChessGame saved,
  required ChessGame current,
}) {
  if (before.startingFen != saved.startingFen ||
      before.startingFen != current.startingFen) {
    return current;
  }
  const equality = DeepCollectionEquality();
  T pick<T>(T old, T committed, T now) =>
      equality.equals(old, now) ? committed : now;
  var matchingPrefix = true;
  final moves = <ChessMove>[];
  for (var i = 0; i < current.mainline.length; i++) {
    final now = current.mainline[i];
    matchingPrefix =
        matchingPrefix &&
        i < before.mainline.length &&
        i < saved.mainline.length &&
        before.mainline[i].uci == now.uci &&
        saved.mainline[i].uci == now.uci;
    if (!matchingPrefix) {
      moves.add(now);
      continue;
    }
    final old = before.mainline[i];
    final committed = saved.mainline[i];
    moves.add(
      ChessMove(
        num: now.num,
        fen: now.fen,
        san: now.san,
        uci: now.uci,
        turn: now.turn,
        clockTime: pick(old.clockTime, committed.clockTime, now.clockTime),
        eval: pick(old.eval, committed.eval, now.eval),
        comments: pick(old.comments, committed.comments, now.comments),
        startingComments: pick(
          old.startingComments,
          committed.startingComments,
          now.startingComments,
        ),
        nags: _rebaseNags(old.nags, committed.nags, now.nags),
        variations: now.variations,
      ),
    );
  }
  final metadata = Map<String, dynamic>.of(current.metadata);
  // Preserve runtime-only metadata absent from PGN (live/extension policy).
  for (final entry in saved.metadata.entries) {
    if (equality.equals(
      before.metadata[entry.key],
      current.metadata[entry.key],
    )) {
      metadata[entry.key] = entry.value;
    }
  }
  // These optional headers can be explicitly cleared in the save editor.
  // Omitted runtime-only keys must still survive. A later user edit wins.
  for (final tag in const ['Annotator', 'WhiteTeam', 'BlackTeam', 'Source']) {
    if (before.metadata.containsKey(tag) &&
        !saved.metadata.containsKey(tag) &&
        equality.equals(before.metadata[tag], current.metadata[tag])) {
      metadata.remove(tag);
    }
  }
  return current.copyWith(
    mainline: moves,
    metadata: metadata,
    rootComments: pick(
      before.rootComments,
      saved.rootComments,
      current.rootComments,
    ),
  );
}
