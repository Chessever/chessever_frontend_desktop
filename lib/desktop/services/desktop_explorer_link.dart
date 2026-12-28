import 'package:dartchess/dartchess.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:chessever/desktop/services/position_board.dart';
import 'package:chessever/utils/eco_openings.dart';

/// Explorer and position links open a board with its Explorer showing, and
/// `/play` on a position a board with its Play from here dialog.
bool openDesktopExplorerLink(Uri uri, ProviderContainer container) {
  final segments = uri.pathSegments;
  final query = uri.queryParameters;
  // `explorer=1` was the retired Explorer tab's own mark on /analysis.
  if (query.keys.any(
    (key) => !const {'fen', 'moves', 'explorer'}.contains(key),
  )) {
    return false;
  }
  var moves = query['moves']?.replaceAllMapped(
    RegExp(r'([a-h][1-8][qrbn]?)\.(?=[a-h][1-8])'),
    (dot) => '${dot[1]} ',
  );
  if (segments.first == 'openings') {
    if (segments.length != 2 ||
        query.containsKey('fen') ||
        !RegExp(r'^[A-E][0-9]{2}$').hasMatch(segments[1])) {
      return false;
    }
    moves ??=
        EcoOpenings.canonicalRecordForCode(segments[1])?.moves ??
        EcoOpenings.getFamily(segments[1])?.moves;
    if (moves == null) return false;
  }
  if (segments.first == 'positions' && !query.containsKey('fen')) return false;
  final line = _routeLine(query['fen'], moves);
  if (line == null && (moves != null || query.containsKey('fen'))) return false;
  return openPositionBoard(
    container,
    fen: line?.fen,
    moves: line?.moves ?? const [],
    playFromHere: segments.first == 'play',
  ).isNotEmpty;
}

// Match the mobile app's line validation and castling convention.
({String fen, List<String> moves})? _routeLine(String? fen, String? moves) {
  try {
    String? target;
    if (fen != null) target = Chess.fromSetup(Setup.parseFen(fen)).fen;
    if (moves == null) {
      return target == null ? null : (fen: target, moves: const <String>[]);
    }
    final tokens = EcoOpenings.moveTokens(
      moves.replaceAll(RegExp(r'\b\d+\.(?:\.\.)?\s*'), ''),
    );
    if (tokens.isEmpty || tokens.length > 300) return null;
    Position position = Chess.initial;
    final ucis = <String>[];
    for (final token in tokens) {
      Move? move;
      if (RegExp(r'^[a-h][1-8][a-h][1-8][qrbn]?$').hasMatch(token)) {
        final uci = NormalMove.fromUci(token);
        if (position.isLegal(uci)) {
          move = uci;
        } else {
          final alternate = _castlingUcis[token];
          if (alternate != null) {
            final castle = NormalMove.fromUci(alternate);
            if (position.isLegal(castle)) move = castle;
          }
        }
      } else {
        move = position.parseSan(token.replaceAll(RegExp(r'[!?]'), ''));
      }
      if (move == null) return null;
      final isCastle =
          move is NormalMove &&
          position.board.pieceAt(move.from)?.role == Role.king &&
          position.board.pieceAt(move.to)?.role == Role.rook;
      ucis.add(isCastle ? _castlingUcis[move.uci] ?? move.uci : move.uci);
      position = position.play(move);
    }
    if (target != null &&
        target.split(' ').take(4).join(' ') !=
            position.fen.split(' ').take(4).join(' ')) {
      return null;
    }
    return (fen: target ?? position.fen, moves: List.unmodifiable(ucis));
  } catch (_) {
    return null;
  }
}

const _castlingUcis = {
  'e1g1': 'e1h1',
  'e1h1': 'e1g1',
  'e1c1': 'e1a1',
  'e1a1': 'e1c1',
  'e8g8': 'e8h8',
  'e8h8': 'e8g8',
  'e8c8': 'e8a8',
  'e8a8': 'e8c8',
};
