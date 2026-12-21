// Ported from the phone app's `my_repertoire_screen.dart` (`_SavedLine`,
// `_Entry`), `opening_position_preview.dart` (`openingLineEnd`,
// `openingAfterLine`) and `initial_fen_mainline.dart`
// (`initialFenMoveIndexForMainline`), chessever-frontend stable. The card
// text, the board each entry shows and the position a game opens on follow
// the phone's rules exactly.
import 'package:dartchess/dartchess.dart';

import 'package:chessever/desktop/repertoire/my_repertoire_provider.dart';
import 'package:chessever/desktop/repertoire/repertoire_match.dart';
import 'package:chessever/desktop/repertoire/repertoire_positions_provider.dart';
import 'package:chessever/screens/chessboard/analysis/chess_game.dart';
import 'package:chessever/utils/eco_openings.dart';

/// Where a line ends: the position after [moves] (or [fen] itself, when the
/// moves do not reach it) and the move that got there, for the board to mark
/// as a game card marks its last move.
({String? fen, Move? lastMove}) repertoireLineBoard({
  required List<String> moves,
  String? fen,
}) {
  Position position = Chess.initial;
  Move? last;
  for (final token in moves) {
    final Move? move;
    try {
      move = position.parseSan(token.trim().replaceAll(_sanDecoration, ''));
    } catch (_) {
      return (fen: fen, lastMove: null);
    }
    if (move == null || !position.isLegal(move)) {
      return (fen: fen, lastMove: null);
    }
    position = position.play(move);
    last = move;
  }
  if (moves.isEmpty) return (fen: fen, lastMove: null);
  if (fen != null &&
      repertoirePositionKey(position.fen) != repertoirePositionKey(fen)) {
    // The moves do not reach the saved position: show the position itself.
    return (fen: fen, lastMove: null);
  }
  return (fen: position.fen, lastMove: last);
}

final _sanDecoration = RegExp(r'[+#!?]');

/// "After 3.Bb5" / "After 3...a6": where a line of SAN [moves] ends, for a
/// card's caption. Null for an empty line.
String? repertoireAfterLine(List<String> moves) {
  if (moves.isEmpty) return null;
  final index = moves.length - 1;
  final number = index ~/ 2 + 1;
  return index.isEven
      ? 'After $number.${moves[index]}'
      : 'After $number...${moves[index]}';
}

/// The catalog line of an ECO [code] (the first code of a family range).
List<String> repertoireEcoLine(String code) {
  final record = EcoOpenings.canonicalRecordForCode(code.split('-').first);
  if (record == null) return const [];
  return EcoOpenings.moveTokens(record.moves);
}

enum RepertoireEntryType { opening, position }

/// One saved opening or position as Repertoire draws it: its board, its name
/// and "B90 · After 6.Be3" under it, and what its games are matched by.
class RepertoireEntry {
  factory RepertoireEntry.opening(RepertoireOpening opening) {
    final selection = opening.selection;
    return RepertoireEntry._line(
      kind: RepertoireEntryType.opening,
      id: opening.id,
      title: selection.hierarchyLabel,
      match: opening.match,
      historyFen: opening.positionFen,
      moves: selection.movePath,
      code: selection.codeLabel,
      opening: opening,
    );
  }

  factory RepertoireEntry.position(RepertoirePosition position) =>
      RepertoireEntry._line(
        kind: RepertoireEntryType.position,
        id: position.id,
        title: position.title,
        match: position.match,
        historyFen: position.fen,
        moves: position.moves,
        fen: position.fen,
        position: position,
      );

  factory RepertoireEntry._line({
    required RepertoireEntryType kind,
    required String id,
    required String title,
    required RepertoireMatch match,
    required String? historyFen,
    required List<String> moves,
    String? code,
    String? fen,
    RepertoireOpening? opening,
    RepertoirePosition? position,
  }) {
    final end = repertoireLineBoard(moves: moves, fen: fen);
    // A family saved by its code alone plays its catalog line on the card.
    final familyCode = end.fen == null && code != null ? code : null;
    final cardCaption = [
      if (code != null && familyCode == null) code,
      if (repertoireAfterLine(moves) case final after?) after,
    ].join(' · ');
    String? boardFen = end.fen;
    Move? lastMove = end.lastMove;
    if (boardFen == null && familyCode != null) {
      final catalog = repertoireLineBoard(moves: repertoireEcoLine(familyCode));
      boardFen = catalog.fen;
      lastMove = catalog.lastMove;
    }
    return RepertoireEntry._(
      kind: kind,
      id: id,
      title: title,
      match: match,
      historyFen: historyFen,
      moves: moves,
      boardFen: boardFen,
      lastMove: lastMove,
      ecoLabel: code,
      caption: [
        if (familyCode != null && !title.startsWith(familyCode)) familyCode,
        if (cardCaption.isNotEmpty) cardCaption,
      ].join(' · '),
      opening: opening,
      position: position,
    );
  }

  const RepertoireEntry._({
    required this.kind,
    required this.id,
    required this.title,
    required this.match,
    required this.historyFen,
    required this.moves,
    required this.boardFen,
    required this.lastMove,
    required this.ecoLabel,
    required this.caption,
    this.opening,
    this.position,
  });

  final RepertoireEntryType kind;
  final String id;
  final String title;

  /// What this entry's games are matched by, never the whole repertoire's.
  final RepertoireMatch match;

  /// The position Gamebase is asked by for every older game; null for an
  /// opening matched by its ECO code.
  final String? historyFen;

  /// The SAN line that reached the entry (may be empty for a set-up
  /// position or a whole family).
  final List<String> moves;

  /// The position the entry's board shows, and the move that reached it.
  final String? boardFen;
  final Move? lastMove;

  /// The ECO code or family range of an opening; null for a position.
  final String? ecoLabel;

  /// "B90 · After 6.Be3" under the title.
  final String caption;

  final RepertoireOpening? opening;
  final RepertoirePosition? position;

  bool get isOpening => kind == RepertoireEntryType.opening;

  /// Every entry's games are Premium, an opening's and a position's alike
  /// (Trello #1529, the phone's 40.7.1).
  bool get gamesArePremium => true;
}

/// Every entry of a repertoire, openings first, then positions, each in the
/// order they were saved.
List<RepertoireEntry> repertoireEntries({
  required Iterable<RepertoireOpening> openings,
  required Iterable<RepertoirePosition> positions,
}) => [
  for (final opening in openings) RepertoireEntry.opening(opening),
  for (final position in positions) RepertoireEntry.position(position),
];

/// The positions a game from the whole repertoire's feed opens on, best
/// first: every saved position, then every opening's board from the longest
/// line down (the phone's `replayFens`). A game lands on the best of them it
/// reaches.
List<String> repertoireReplayFens({
  required Iterable<RepertoireOpening> openings,
  required Iterable<RepertoirePosition> positions,
}) {
  final byDepth =
      openings.toList()..sort(
        (a, b) =>
            b.selection.movePath.length.compareTo(a.selection.movePath.length),
      );
  return [
    for (final position in positions) position.fen,
    for (final opening in byDepth)
      if (RepertoireEntry.opening(opening).boardFen case final fen?) fen,
  ];
}

/// The mainline index (−1 for the starting position) of the
/// highest-priority [candidates] FEN the game's [moves] reach from
/// [startingFen], at its first occurrence; null when it reaches none. The
/// phone's `initialFenMoveIndexForMainline`, on SAN moves.
int? repertoireReplayIndex({
  required String startingFen,
  required List<String> moves,
  required List<String> candidates,
}) {
  final ranks = <String, int>{};
  for (var i = 0; i < candidates.length; i++) {
    ranks.putIfAbsent(
      repertoirePositionKey(_normalFen(candidates[i])),
      () => i,
    );
  }
  if (ranks.isEmpty) return null;
  Position board;
  try {
    board = Chess.fromSetup(Setup.parseFen(startingFen));
  } catch (_) {
    return null;
  }
  var bestRank = candidates.length;
  int? bestIndex;
  for (var i = -1; i < moves.length; i++) {
    if (i >= 0) {
      final Move? move;
      try {
        move = board.parseSan(moves[i].trim().replaceAll(_sanDecoration, ''));
      } catch (_) {
        break;
      }
      if (move == null || !board.isLegal(move)) break;
      board = board.play(move);
    }
    final rank = ranks[repertoirePositionKey(board.fen)];
    if (rank != null && rank < bestRank) {
      bestRank = rank;
      bestIndex = i;
      if (rank == 0) break;
    }
  }
  return bestIndex;
}

/// The FEN a game opened from Repertoire lands on: the position after
/// [repertoireReplayIndex] moves, or null when the game reaches no
/// candidate (the board then opens where it always does).
String? repertoireReplayFen({
  required String startingFen,
  required List<String> moves,
  required List<String> candidates,
}) {
  final index = repertoireReplayIndex(
    startingFen: startingFen,
    moves: moves,
    candidates: candidates,
  );
  if (index == null) return null;
  Position board = Chess.fromSetup(Setup.parseFen(startingFen));
  for (var i = 0; i <= index; i++) {
    final move = board.parseSan(moves[i].trim().replaceAll(_sanDecoration, ''));
    if (move == null) return null;
    board = board.play(move);
  }
  return board.fen;
}

/// dartchess's own writing of [fen], so a candidate and a replayed board
/// agree on the en-passant field; a FEN it cannot read is kept as written.
String _normalFen(String fen) {
  try {
    return Chess.fromSetup(Setup.parseFen(fen.trim())).fen;
  } catch (_) {
    return fen.trim();
  }
}

/// [repertoireReplayFen] for a game's [pgn]: null when there is no PGN, it
/// does not read, or its mainline reaches none of [candidates].
String? repertoireReplayFenForPgn(
  String? pgn, {
  required List<String> candidates,
}) {
  final text = pgn?.trim();
  if (text == null || text.isEmpty || candidates.isEmpty) return null;
  try {
    final game = ChessGame.fromPgn('', text);
    return repertoireReplayFen(
      startingFen: game.startingFen,
      moves: [for (final move in game.mainline) move.san],
      candidates: candidates,
    );
  } catch (_) {
    return null;
  }
}

/// Saved and Games use the same matching rules as the header suggestions.
/// Match the displayed move numbers as well as a bare SAN line.
class RepertoireSearch {
  RepertoireSearch(String search) : _query = _normalize(search);

  static final _number = RegExp(r'(^|\s)\d+\.{1,3}\s*');
  static final _apostrophe = RegExp(r"[’‘']");
  static final _separator = RegExp(r'[\s,·›–—\-]+');
  static String _normalize(String value) =>
      value
          .toLowerCase()
          .replaceAll(_number, ' ')
          .replaceAll(_apostrophe, '')
          .replaceAll('defence', 'defense')
          .replaceAll(_separator, ' ')
          .trim();

  final String _query;
  late final _words = _query.split(' ');

  bool matchesText(Iterable<String?> fields) {
    if (_query.isEmpty) return true;
    final text = _normalize(fields.whereType<String>().join(' '));
    return _words.every(text.contains);
  }

  bool matchesEntry(RepertoireEntry entry) => matchesText([
    entry.title,
    entry.caption,
    entry.ecoLabel,
    ...entry.match.ecoCodes,
    ...entry.moves,
  ]);
}
