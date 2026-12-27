import 'dart:collection';

import 'package:chessever/screens/group_event/smart_event/smart_event_tiers.dart';
import 'package:chessever/utils/eco_openings.dart';
import 'package:dartchess/dartchess.dart';
import 'package:flutter/foundation.dart';

// A smart event's plate is a window onto a real board: whole squares cut
// from an 8x8 board, so no square and no piece is ever sliced. An opening
// shows its position after its line with the move that defines it marked; a
// level shows its piece of the title ladder on its home square.
//
// The rules here are the phone app's `smart_event_board_window.dart`, so a
// smart event draws the same picture on every device.

/// Files across every plate window: a plate is 5 squares wide.
const int kSmartPlateFiles = 5;

/// Ranks in a plate: four squares tall, the 5:4 of every card plate.
const int kSmartPlateRanks = 4;

/// A window onto the board, White at the bottom: [files] x [ranks] whole
/// squares from file [file] (a = 0) and rank [rank] (the first rank = 0).
@immutable
class SmartBoardWindow {
  const SmartBoardWindow({
    required this.file,
    required this.rank,
    this.files = kSmartPlateFiles,
    this.ranks = kSmartPlateRanks,
  }) : assert(file >= 0 && file + files <= 8),
       assert(rank >= 0 && rank + ranks <= 8);

  final int file;
  final int rank;
  final int files;
  final int ranks;

  bool contains(Square square) =>
      square.file >= file &&
      square.file < file + files &&
      square.rank >= rank &&
      square.rank < rank + ranks;

  /// "b4-f7": the window's corners, bottom left to top right.
  String get label {
    String name(int f, int r) => '${String.fromCharCode(97 + f)}${r + 1}';
    return '${name(file, rank)}-${name(file + files - 1, rank + ranks - 1)}';
  }

  @override
  bool operator ==(Object other) =>
      other is SmartBoardWindow &&
      other.file == file &&
      other.rank == rank &&
      other.files == files &&
      other.ranks == ranks;

  @override
  int get hashCode => Object.hash(file, rank, files, ranks);

  @override
  String toString() => 'SmartBoardWindow($label)';
}

/// The window that shows a position's story best: every square of the
/// defining move ([heavy], worth 3 each) and as many of the moves before it
/// ([light], 1 each) as fit. Ties go to the window nearer the board's
/// centre, then to the one found first (towards a1).
///
/// The Sicilian's ...c5 shows b4-f7 (c5 marked, e4 in view), the Najdorf's
/// ...a6 shows a4-e7, the Queen's Gambit Declined's 4.Nf3 shows c1-g4.
SmartBoardWindow smartBoardWindowFor({
  required Iterable<Square> heavy,
  Iterable<Square> light = const [],
  int files = kSmartPlateFiles,
  int ranks = kSmartPlateRanks,
}) {
  SmartBoardWindow? best;
  var bestScore = -1;
  var bestDistance = double.infinity;
  for (var file = 0; file + files <= 8; file++) {
    for (var rank = 0; rank + ranks <= 8; rank++) {
      final window = SmartBoardWindow(
        file: file,
        rank: rank,
        files: files,
        ranks: ranks,
      );
      var score = 0;
      for (final s in heavy) {
        if (window.contains(s)) score += 3;
      }
      for (final s in light) {
        if (window.contains(s)) score += 1;
      }
      final dx = file + (files - 1) / 2 - 3.5;
      final dy = rank + (ranks - 1) / 2 - 3.5;
      final distance = dx * dx + dy * dy;
      if (score > bestScore ||
          (score == bestScore && distance < bestDistance)) {
        best = window;
        bestScore = score;
        bestDistance = distance;
      }
    }
  }
  return best!;
}

/// The window centred on [square], clamped to the board: a tier's piece in
/// the middle of its crop, the rook in its a1 corner.
SmartBoardWindow smartBoardWindowAround(
  Square square, {
  int files = kSmartPlateFiles,
  int ranks = kSmartPlateRanks,
}) {
  int centred(int at, int span) => (at - (span - 1) ~/ 2).clamp(0, 8 - span);
  return SmartBoardWindow(
    file: centred(square.file, files),
    rank: centred(square.rank, ranks),
    files: files,
    ranks: ranks,
  );
}

/// An opening as its plate shows it: the moves picked (search, a saved
/// opening context), else the code's canonical line.
@immutable
class SmartPlateLine {
  const SmartPlateLine({this.ecoCode, this.moves = const []});

  /// An ECO code or family ("B90", "B20-B99").
  final String? ecoCode;

  /// SAN moves from the start ("e4", "c5").
  final List<String> moves;

  String get _key => '${ecoCode ?? ''}|${moves.join(' ')}';

  @override
  bool operator ==(Object other) =>
      other is SmartPlateLine && other._key == _key;

  @override
  int get hashCode => _key.hashCode;
}

/// Where an opening's line arrives: the position, the move that defines it
/// (its last) and where the three moves before it landed.
@immutable
class SmartPlatePosition {
  const SmartPlatePosition({
    required this.fen,
    required this.from,
    required this.to,
    this.recent = const [],
  });

  final String fen;

  /// The defining move's squares (a castle is the king's own two).
  final Square from;
  final Square to;
  final List<Square> recent;

  /// The window [ranks] tall that shows this position best.
  SmartBoardWindow window({int ranks = kSmartPlateRanks}) =>
      smartBoardWindowFor(heavy: [from, to], light: recent, ranks: ranks);
}

/// Resolved lines, most recently used last: a row of cards replays each line
/// once, not on every build.
final LinkedHashMap<String, SmartPlatePosition?> _resolved = LinkedHashMap();
const int _resolvedLimit = 64;

/// [line] replayed as its plate shows it: its moves, else the code's
/// canonical line, else its family's. Null when nothing replays (the plate
/// then falls back to the deck).
SmartPlatePosition? resolveSmartPlateLine(SmartPlateLine line) {
  final key = line._key;
  if (_resolved.containsKey(key)) {
    final hit = _resolved.remove(key);
    _resolved[key] = hit;
    return hit;
  }
  final position = _resolve(line);
  _resolved[key] = position;
  if (_resolved.length > _resolvedLimit) _resolved.remove(_resolved.keys.first);
  return position;
}

SmartPlatePosition? _resolve(SmartPlateLine line) {
  var replayed = _replay(line.moves);
  final code = line.ecoCode?.trim().toUpperCase() ?? '';
  if (replayed == null && code.isNotEmpty) {
    for (final moves in [
      EcoOpenings.canonicalRecordForCode(code)?.moves,
      EcoOpenings.getFamily(code)?.moves,
      EcoOpenings.canonicalRecordForCode(code.split('-').first.trim())?.moves,
    ]) {
      if (moves == null) continue;
      replayed = _replay(EcoOpenings.moveTokens(moves));
      if (replayed != null) break;
    }
  }
  if (replayed == null) return null;
  final last = replayed.moves.last;
  return SmartPlatePosition(
    fen: replayed.fen,
    from: last.from,
    to: last.to,
    recent: [
      for (final move in replayed.moves.reversed.skip(1).take(3)) move.to,
    ],
  );
}

/// [sans] played from the standard start, up to the first token that is not
/// a legal move. Null when not one move plays.
({String fen, List<({Square from, Square to})> moves})? _replay(
  List<String> sans,
) {
  Position position = Chess.initial;
  final moves = <({Square from, Square to})>[];
  for (final raw in sans) {
    final san = raw.trim();
    if (san.isEmpty) continue;
    final move = position.parseSan(san);
    if (move is! NormalMove) break;
    moves.add(_squaresOf(position, move));
    position = position.play(move);
  }
  if (moves.isEmpty) return null;
  return (fen: position.fen, moves: moves);
}

/// A move's two squares as a board shows them. dartchess spells a castle as
/// the king taking its own rook; the plate marks where the king lands.
({Square from, Square to}) _squaresOf(Position position, NormalMove move) {
  final king = position.board.pieceAt(move.from);
  final target = position.board.pieceAt(move.to);
  final castles =
      king?.role == Role.king &&
      target?.role == Role.rook &&
      target?.color == king?.color;
  if (!castles) return (from: move.from, to: move.to);
  final kingside = move.to.file > move.from.file;
  return (
    from: move.from,
    to: Square.fromCoords(kingside ? File.g : File.c, move.from.rank),
  );
}

/// The position a tier's plate shows: its piece alone, White's, on its home
/// square.
String smartTierPlateFen(SmartEventTier tier) {
  final rows = <String>[];
  for (var rank = 7; rank >= 0; rank--) {
    if (rank != tier.home.rank) {
      rows.add('8');
      continue;
    }
    final before = tier.home.file;
    final after = 7 - before;
    rows.add(
      '${before > 0 ? before : ''}'
      '${tier.piece.uppercaseLetter}'
      '${after > 0 ? after : ''}',
    );
  }
  return '${rows.join('/')} w - - 0 1';
}
