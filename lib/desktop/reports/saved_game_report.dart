import 'package:dartchess/dartchess.dart';

import 'package:chessever/desktop/services/engine/game_analysis_report.dart'
    show GameMoveClassification;
import 'package:chessever/screens/chessboard/utils/chessever_annotation.dart'
    show classificationFromNags;

/// Whether [pgn] carries a saved ChessEver game report. Ported from the
/// phone's `saved_game_report.dart` (Discovery Reports and Feed eligibility,
/// old reports included): an eval and a report verdict must belong to the
/// same played move. Ordinary glyphs, variations, quoted markers and
/// multi-game files do not qualify.
bool hasSavedGameReport(Object? pgn) {
  // The page query's indexed candidate predicates, checked before parsing.
  if (pgn is! String ||
      !pgn.contains('[%eval ') ||
      !(pgn.contains(r'$24') ||
          pgn.toLowerCase().contains('chessever_annotation'))) {
    return false;
  }
  final parsed = PgnGame.parseMultiGamePgn(pgn);
  if (parsed.length != 1) return false;
  return parsed.single.moves.mainline().any((move) {
    final classification =
        classificationFromNags(move.nags) ??
        reportLegacyClassificationFromComments(move.comments);
    return classification != null &&
        (move.comments?.any(
              (comment) => PgnComment.fromPgn(comment).eval != null,
            ) ??
            false);
  });
}

final RegExp _legacyAnnotation = RegExp(
  r'\[%\s*chessever_annotation\s+([^\]]+?)\s*\]',
  caseSensitive: false,
);

/// The `[%chessever_annotation …]` comment older builds wrote before the
/// `$240`–`$247` NAG block. Same table as the phone's
/// `legacyClassificationFromComments`.
GameMoveClassification? reportLegacyClassificationFromComments(
  Iterable<String>? comments,
) {
  if (comments == null) return null;
  for (final comment in comments) {
    final token =
        _legacyAnnotation.firstMatch(comment)?.group(1)?.trim().toLowerCase();
    if (token == null || token.isEmpty) continue;
    final normalized = token.replaceAll(RegExp(r'[\s-]+'), '_');
    final classification = switch (normalized) {
      'brilliant' || '!!' => GameMoveClassification.brilliant,
      'good' || 'good_move' || 'great' => GameMoveClassification.goodMove,
      'best' || 'best_move' || 'top_move' => GameMoveClassification.bestMove,
      'missed_win' || 'missedwin' => GameMoveClassification.missedWin,
      'inaccuracy' || '?!' => GameMoveClassification.inaccuracy,
      'mistake' || '?' => GameMoveClassification.mistake,
      'blunder' || '??' => GameMoveClassification.blunder,
      'book' || 'book_move' => GameMoveClassification.bookMove,
      '!' => GameMoveClassification.goodMove,
      _ => null,
    };
    if (classification != null) return classification;
  }
  return null;
}
