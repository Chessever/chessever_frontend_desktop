import 'package:dartchess/dartchess.dart';

import 'package:chessever/desktop/services/tournament_server/eco_library.dart';
import 'package:chessever/desktop/services/tournament_server/tournament_models.dart';
import 'package:chessever/repository/library/library_game_event.dart';
import 'package:chessever/screens/chessboard/analysis/chess_game.dart';
import 'package:chessever/utils/eco_openings.dart';

/// Canonical opening line for persistence. Unlike the board cursor path, this
/// remains stable when the user browses backward or enters a variation.
List<String> boardEcoMainlineUcis(ChessGame game) =>
    game.mainline.map((move) => move.uci).toList(growable: false);

/// Returns the most specific built-in ECO whose move sequence is a prefix of
/// the current standard-start board line.
///
/// A null result is intentional: saving must not manufacture an ECO when the
/// current line is outside the openings ChessEver can recognize locally.
EcoOpeningSeed? recognizedEcoForBoardLine({
  required String startingFen,
  required List<String> movesUci,
}) {
  if (startingFen.trim() != Chess.initial.fen) return null;

  final line = movesUci
      .map((move) => move.trim().toLowerCase())
      .where((move) => move.isNotEmpty)
      .toList(growable: false);
  EcoOpeningSeed? best;

  for (final opening in kBuiltInEcoLibrary) {
    final sequence = opening.moveSequence;
    if (sequence.isEmpty || sequence.length > line.length) continue;

    var matches = true;
    for (var i = 0; i < sequence.length; i++) {
      if (sequence[i].trim().toLowerCase() != line[i]) {
        matches = false;
        break;
      }
    }
    if (matches &&
        (best == null || sequence.length > best.moveSequence.length)) {
      best = opening;
    }
  }

  return best;
}

/// Adds a locally recognized ECO to a board snapshot only when its PGN does
/// not already carry a meaningful ECO value.
Map<String, dynamic> metadataWithRecognizedBoardEco({
  required Map<String, dynamic> metadata,
  required String startingFen,
  required List<String> movesUci,
}) {
  final result = Map<String, dynamic>.from(metadata);
  final existing = result['ECO']?.toString().trim() ?? '';
  if (existing.isNotEmpty && !RegExp(r'^\?+$').hasMatch(existing)) {
    return result;
  }

  final recognized = recognizedEcoForBoardLine(
    startingFen: startingFen,
    movesUci: movesUci,
  );
  if (recognized == null) {
    result.remove('ECO');
  } else {
    result['ECO'] = recognized.eco;
  }
  return result;
}

/// What a saved game is called: its players, else its event, else the opening
/// played, for an analysis nobody has named.
String savedGameTitle(ChessGame game) {
  String player(String key) {
    final name = game.metadata[key]?.toString().trim() ?? '';
    return name == '?' ? '' : name;
  }

  final white = player('White');
  final black = player('Black');
  if (white.isEmpty && black.isEmpty) {
    final eco =
        recognizedEcoForBoardLine(
          startingFen: game.startingFen,
          movesUci: boardEcoMainlineUcis(game),
        )?.eco;
    return savedGameEventName(game.metadata) ??
        EcoOpenings.getOpeningName(eco) ??
        'Saved analysis';
  }
  return '${white.isEmpty ? 'White' : white} vs '
      '${black.isEmpty ? 'Black' : black}';
}
