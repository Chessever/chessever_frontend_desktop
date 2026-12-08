import 'dart:convert';

import 'package:chessever/screens/chessboard/analysis/chess_game.dart';
import 'package:chessever/services/lichess_move_annotations_service.dart';
import 'package:crypto/crypto.dart';

const _tag = 'ChessEverMoveOverrides';

/// Kept in a private PGN header, not in move prose, so the override survives
/// save/copy/paste without printing markers in another application's notation.
/// A replacement is also ordinary PGN commentary, independently of the header.
typedef BoardGeneratedMoveEdit =
    ({bool textOverridden, String? replacement, bool qualityCleared});

const _emptyEdit = (
  textOverridden: false,
  replacement: null as String?,
  qualityCleared: false,
);

// Bind to the whole move prefix rather than just the ply or destination FEN.
// A correction, different opening, or promoted variation must not inherit it.
String _moveKey(ChessGame game, int ply) => _digest(
  [
    game.startingFen,
    ...game.mainline.take(ply + 1).map((move) => move.uci),
  ].join(' '),
);

String _digest(String text) => sha256.convert(utf8.encode(text)).toString();

// PGN readers can fold line breaks in a brace comment. Match the replacement
// across those changes without rewriting the prose that the user typed.
String _normalizedProse(String text) =>
    text.replaceAll(RegExp(r'\s+'), ' ').trim();
String _proseKey(String text) => _digest(_normalizedProse(text));

Map<int, BoardGeneratedMoveEdit> boardGeneratedMoveEdits(ChessGame game) {
  final header = game.metadata[_tag];
  if (header is! String) return const {};
  final result = <int, BoardGeneratedMoveEdit>{};
  for (final token in header.split(' ')) {
    final fields = token.split(':');
    if (fields.length != 4) continue;
    final ply = int.tryParse(fields[0]);
    final flags = int.tryParse(fields[2]);
    if (ply == null ||
        ply < 0 ||
        ply >= game.mainline.length ||
        flags == null ||
        flags < 1 ||
        flags > 3 ||
        fields[1] != _moveKey(game, ply)) {
      continue;
    }
    String? replacement;
    if (flags & 1 != 0 && fields[3].isNotEmpty) {
      for (final comment
          in (game.mainline[ply].comments ?? const <String>[]).reversed) {
        if (_proseKey(comment) == fields[3]) {
          replacement = comment;
          break;
        }
      }
    }
    result[ply] = (
      textOverridden: flags & 1 != 0,
      replacement: replacement,
      qualityCleared: flags & 2 != 0,
    );
  }
  return result;
}

ChessGame _writeEdits(ChessGame game, Map<int, BoardGeneratedMoveEdit> edits) {
  final tokens = <String>[];
  for (final ply in edits.keys.toList()..sort()) {
    final edit = edits[ply]!;
    final flags = (edit.textOverridden ? 1 : 0) + (edit.qualityCleared ? 2 : 0);
    final replacement = edit.replacement;
    final proseKey = replacement == null ? '' : _proseKey(replacement);
    tokens.add('$ply:${_moveKey(game, ply)}:$flags:$proseKey');
  }
  return game.copyWith(metadata: {...game.metadata, _tag: tokens.join(' ')});
}

String? boardFetchedComment(
  BoardGeneratedMoveEdit? edit,
  LichessMoveAnnotation? fetched,
) {
  if (edit?.textOverridden == true) return edit!.replacement;
  final text = fetched?.comment.trim();
  return text == null || text.isEmpty ? null : text;
}

/// Removes only the separately authored replacement from the move's comments.
List<String> boardCommentsWithoutFetchedReplacement(
  ChessMove move,
  BoardGeneratedMoveEdit? edit,
) {
  final comments = move.comments ?? const <String>[];
  final replacement = edit?.replacement;
  if (replacement == null) return comments;
  final index = comments.lastIndexOf(replacement);
  if (index < 0) return comments;
  return [...comments.take(index), ...comments.skip(index + 1)];
}

ChessGame editBoardFetchedComment(ChessGame game, int ply, String? text) {
  if (ply < 0 || ply >= game.mainline.length) return game;
  final edits = boardGeneratedMoveEdits(game);
  final previous = edits[ply] ?? _emptyEdit;
  final move = game.mainline[ply];
  final comments = boardCommentsWithoutFetchedReplacement(move, previous);
  // PGN brace comments cannot contain their closing delimiter.
  final prose = (text ?? '').replaceAll('}', '').trim();
  final normalized = _normalizedProse(prose);
  // An identical authored comment already supplies the visible prose; do not
  // duplicate it or later mistake it for the fetched replacement.
  final replacement =
      normalized.isEmpty ||
              comments.any((comment) => _normalizedProse(comment) == normalized)
          ? null
          : prose;
  final edit = (
    textOverridden: true,
    replacement: replacement,
    qualityCleared: previous.qualityCleared,
  );
  if (edit == previous) return game;
  final next =
      replacement == null && identical(comments, move.comments)
          ? game
          : game.copyWith(
            mainline: [
              ...game.mainline.take(ply),
              move.copyWith(
                comments: [...comments, if (replacement != null) replacement],
              ),
              ...game.mainline.skip(ply + 1),
            ],
          );
  return _writeEdits(next, {...edits, ply: edit});
}

ChessGame clearBoardGeneratedQuality(ChessGame game, int ply) {
  if (ply < 0 || ply >= game.mainline.length) return game;
  final edits = boardGeneratedMoveEdits(game);
  final previous = edits[ply] ?? _emptyEdit;
  if (previous.qualityCleared) return game;
  return _writeEdits(game, {
    ...edits,
    ply: (
      textOverridden: previous.textOverridden,
      replacement: previous.replacement,
      qualityCleared: true,
    ),
  });
}

/// Apply only the matching private edits to a newly accepted feed snapshot.
ChessGame carryBoardGeneratedMoveEdits({
  required ChessGame current,
  required ChessGame incoming,
  required int matchedPlies,
  required ChessMove Function(ChessMove) clearStoredQuality,
}) {
  var result = incoming;
  for (final entry in boardGeneratedMoveEdits(current).entries) {
    final ply = entry.key;
    if (ply >= matchedPlies ||
        ply >= incoming.mainline.length ||
        _moveKey(current, ply) != _moveKey(incoming, ply)) {
      continue;
    }
    final edit = entry.value;
    if (edit.textOverridden) {
      result = editBoardFetchedComment(result, ply, edit.replacement);
    }
    if (edit.qualityCleared) {
      final line = result.mainline.toList();
      line[ply] = clearStoredQuality(line[ply]);
      result = clearBoardGeneratedQuality(result.copyWith(mainline: line), ply);
    }
  }
  return result;
}
