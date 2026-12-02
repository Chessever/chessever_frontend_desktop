import 'package:chessever/screens/chessboard/analysis/chess_game.dart';
import 'package:chessever/screens/chessboard/utils/chessever_annotation.dart';

/// Whether [game] is a live broadcast game on screen right now.
///
/// Set from the accepted live-row status when the feed PGN is applied
/// (`finalizeBroadcastPgnMetadata`), never from the PGN's own `Result` header,
/// which only says the PGN is undecided.
bool isLiveBoardGame(ChessGame game) =>
    game.metadata[ChessGame.metadataIsLiveKey] == true;

/// A live mainline move's stored NAGs, as the notation and the board may show
/// them.
///
/// On a live game the only move-quality judgement that belongs on a move is
/// the ChessEver class (`$240`–`$247`) the live report wrote, kept across the
/// feed's bare writes by `carryForwardLiveReportAnnotations`. The standard
/// `$1`–`$7` verdict is that class's portable copy for other readers; on its
/// own it is not ours. A bare broadcaster mark, or a verdict whose class a
/// later report dropped, would otherwise paint `?!` or `!` for a few seconds
/// and vanish with the next write. So the standard verdicts are dropped here;
/// the class still yields its badge, and every other NAG (`±`, `N`, …) stays.
///
/// A verdict the user set and the PGN marks as theirs
/// ([kChesseverUserQualityOverrideNag]) is kept, as are user NAGs, which never
/// live in the tree.
List<int> liveMainlineDisplayNags(Iterable<int> nags) {
  final list = nags.toList(growable: false);
  if (list.contains(kChesseverUserQualityOverrideNag)) return list;
  if (!list.any(_isStandardVerdict)) return list;
  return List<int>.unmodifiable(list.where((nag) => !_isStandardVerdict(nag)));
}

bool _isStandardVerdict(int nag) => nag >= 1 && nag <= 7;
