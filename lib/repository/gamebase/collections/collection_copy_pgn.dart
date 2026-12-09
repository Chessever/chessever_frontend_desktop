/// What leaves the board for a collection game at each copy level
/// (`docs/collections-marketplace/CONTRACT.md` §10, in `chessever-frontend`).
///
/// Every path that lets a collection game out (Copy PGN, share, export,
/// save to Library, like) goes through [collectionCopyPgn], so `moves` means
/// the same thing everywhere. The board itself keeps showing the full PGN.
library;

import 'package:dartchess/dartchess.dart';

import 'package:chessever/repository/gamebase/collections/collection_copy_rules.dart';

/// [pgn] (one game) as its headers and main line only: no comments
/// (command comments such as `[%clk]` and `[%eval]` included), no
/// variations, no NAGs. The headers are kept as written, `Result` among
/// them, and the movetext ends in the result, except ChessEver's own
/// analysis headers ([_analysisHeaderKeys]), as on the phone.
String movesOnlyPgn(String pgn) {
  final parsed = PgnGame.parsePgn(pgn, initHeaders: PgnGame.emptyHeaders);
  final root = PgnNode<PgnNodeData>();
  PgnNode<PgnNodeData> tail = root;
  for (final move in parsed.moves.mainline()) {
    final child = PgnChildNode<PgnNodeData>(PgnNodeData(san: move.san));
    tail.children.add(child);
    tail = child;
  }
  final headers = Map<String, String>.of(parsed.headers)
    ..removeWhere((key, _) => _analysisHeaderKeys.contains(key.toLowerCase()));
  if (!headers.containsKey('Result')) {
    // dartchess reads a decisive termination into `Result` but not a draw.
    final termination = _termination.firstMatch(pgn.replaceAll(_comment, ' '));
    if (termination != null) headers['Result'] = termination[1]!;
  }
  return PgnGame<PgnNodeData>(
    headers: headers,
    moves: root,
    comments: const <String>[],
  ).makePgn();
}

/// Headers that carry ChessEver's analysis of the game (its Game Report and
/// move classes and Desktop move overrides), not facts about it.
const _analysisHeaderKeys = <String>{
  'chesseverreport',
  'chesseverclassification',
  'chessevermoveoverrides',
};

final RegExp _comment = RegExp(r'\{[^}]*\}|;[^\r\n]*');
final RegExp _termination = RegExp(r'(1-0|0-1|1/2-1/2|\*)\s*$');

/// [pgn] as a copy at [level] carries it: unchanged at `full`, the moves
/// only at `moves`. Callers never reach here at `none`, where copy and save
/// are off; it is treated as `moves` so nothing more leaves by mistake.
String collectionCopyPgn(String pgn, CollectionCopyLevel level) =>
    level == CollectionCopyLevel.full ? pgn : movesOnlyPgn(pgn);

/// Whether a game's own text (its comments) may be handed to the reader
/// outside the board: only when a copy is allowed and carries the analysis.
/// A comment editor seeded with the author's comment is a way to copy it.
bool collectionTextMayLeave({
  required bool allowCopy,
  required CollectionCopyLevel level,
}) => allowCopy && level == CollectionCopyLevel.full;

/// The text a move comment editor opens with: [comment] where the game's
/// text may leave ([textMayLeave]), else empty, so the author's comment is
/// never put in a field the reader can select and copy.
String moveCommentEditorSeed(String? comment, {required bool textMayLeave}) =>
    textMayLeave ? (comment ?? '') : '';
