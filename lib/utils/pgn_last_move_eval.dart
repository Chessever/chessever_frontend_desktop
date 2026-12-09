import 'package:chessever/repository/lichess/cloud_eval/cloud_eval.dart';

/// The evaluation a game's PGN already carries for the position its main line
/// ends on, or null.
///
/// Reads `[%eval 0.35]`, `[%eval 0.35,22]`, `[%eval #3]` and `[%eval #-3]` from
/// the comment after the last main-line move. ChessEver reports (the analysis
/// Worker writes one into most finished broadcast games) and Lichess both write
/// it in pawns from White's point of view, the same as [Pv.cp] in centipawns.
///
/// The eval is returned only when that last move leads to [fen]: its move
/// number and side to move must match the FEN's. A PGN that trails the live
/// position (the broadcast writes `fen` and `pgn` separately) therefore never
/// labels the newer position with an older eval.
///
/// One pass over the movetext; comments, variations and NAGs are skipped.
CloudEval? lastMoveEvalFromPgn({required String? pgn, required String? fen}) {
  if (pgn == null || pgn.isEmpty || fen == null) return null;
  final expectedPly = _plyOfFen(fen);
  if (expectedPly == null || expectedPly == 0) return null;

  final s = pgn;
  final n = s.length;
  var i = _movetextStart(s);
  var variationDepth = 0;
  int? pendingNumber;
  var pendingBlack = false;
  var ply = -1;
  StringBuffer? lastComment;

  while (i < n) {
    final c = s.codeUnitAt(i);
    if (c == _openBrace) {
      final end = s.indexOf('}', i + 1);
      if (end < 0) break;
      if (variationDepth == 0 && ply > 0) {
        (lastComment ??= StringBuffer()).write(s.substring(i + 1, end));
      }
      i = end + 1;
      continue;
    }
    if (c == _semicolon) {
      final end = s.indexOf('\n', i + 1);
      i = end < 0 ? n : end + 1;
      continue;
    }
    if (c == _openParen) {
      variationDepth++;
      i++;
      continue;
    }
    if (c == _closeParen) {
      if (variationDepth > 0) variationDepth--;
      i++;
      continue;
    }
    if (_isSpace(c)) {
      i++;
      continue;
    }

    var j = i;
    while (j < n && !_endsToken(s.codeUnitAt(j))) {
      j++;
    }
    var token = s.substring(i, j);
    i = j;
    if (variationDepth > 0) continue;
    if (_results.contains(token)) break;
    if (token.startsWith(r'$')) continue;

    final number = _moveNumber.firstMatch(token);
    if (number != null) {
      pendingNumber = int.parse(number.group(1)!);
      pendingBlack = number.group(2)!.length >= 3;
      token = number.group(3)!;
      if (token.isEmpty) continue;
    }
    if (_onlyDots.hasMatch(token)) continue;

    final moveNumber = pendingNumber;
    if (moveNumber != null) {
      ply = (moveNumber - 1) * 2 + (pendingBlack ? 2 : 1);
      pendingNumber = null;
    } else if (ply > 0) {
      ply++;
    } else {
      // A move with no number before it to anchor the count.
      return null;
    }
    lastComment = null;
  }

  if (ply != expectedPly) return null;
  final comment = lastComment?.toString();
  if (comment == null) return null;
  final match = _evalTag.firstMatch(comment);
  if (match == null) return null;
  return _cloudEval(fen, match.group(1)!, match.group(2));
}

const int _openBrace = 0x7B; // {
const int _semicolon = 0x3B; // ;
const int _openParen = 0x28; // (
const int _closeParen = 0x29; // )

const Set<String> _results = {'1-0', '0-1', '1/2-1/2', '*'};
final RegExp _moveNumber = RegExp(r'^(\d+)(\.+)(.*)$');
final RegExp _onlyDots = RegExp(r'^\.+$');
final RegExp _evalTag = RegExp(r'\[%eval\s+([^\s,\]]+)(?:\s*,\s*(\d+))?');
final RegExp _whitespace = RegExp(r'\s+');

bool _isSpace(int c) => c == 0x20 || c == 0x0A || c == 0x0D || c == 0x09;

bool _endsToken(int c) =>
    _isSpace(c) ||
    c == _openBrace ||
    c == 0x7D ||
    c == _openParen ||
    c == _closeParen ||
    c == _semicolon;

/// Index of the first character after the tag pairs.
int _movetextStart(String s) {
  var i = 0;
  final n = s.length;
  while (i < n) {
    var lineEnd = s.indexOf('\n', i);
    if (lineEnd < 0) lineEnd = n;
    final line = s.substring(i, lineEnd).trim();
    if (line.isNotEmpty && !line.startsWith('[')) return i;
    i = lineEnd + 1;
  }
  return n;
}

/// The number of half-moves played to reach [fen], counted from move 1.
int? _plyOfFen(String fen) {
  final fields = fen.trim().split(_whitespace);
  if (fields.length < 6) return null;
  final fullMove = int.tryParse(fields[5]);
  if (fullMove == null || fullMove < 1) return null;
  return switch (fields[1]) {
    'w' => (fullMove - 1) * 2,
    'b' => (fullMove - 1) * 2 + 1,
    _ => null,
  };
}

CloudEval? _cloudEval(String fen, String score, String? depthText) {
  final depth = int.tryParse(depthText ?? '') ?? 0;
  Pv pv;
  if (score.startsWith('#') || score.startsWith('-#')) {
    final negative = score.startsWith('-');
    final moves = int.tryParse(score.replaceAll('#', ''));
    // `#0` is a position already mated: the result says it better.
    if (moves == null || moves == 0) return null;
    final mate = negative ? -moves.abs() : moves;
    pv = Pv(moves: '', cp: mate.sign * 100000, isMate: true, mate: mate);
  } else {
    final pawns = double.tryParse(score);
    if (pawns == null || !pawns.isFinite) return null;
    pv = Pv(moves: '', cp: (pawns * 100).round());
  }
  return CloudEval(
    fen: fen,
    knodes: 0,
    depth: depth,
    pvs: [pv],
    requestedMultiPv: 1,
  );
}
