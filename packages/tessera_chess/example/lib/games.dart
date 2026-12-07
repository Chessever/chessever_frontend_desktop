import 'dart:math' as math;

import 'package:dartchess/dartchess.dart';

/// One ply of a generated game.
typedef Ply = ({String fen, String? uci});

/// Deterministic pseudo-games for the feed: legal random moves that prefer
/// captures, so boards thin out and change the way real games do.
class GameBank {
  GameBank({this.plies = 48});

  final int plies;
  final Map<int, List<Ply>> _games = {};

  List<Ply> game(int index) =>
      _games.putIfAbsent(index, () => _generate(index));

  List<Ply> _generate(int seed) {
    final random = math.Random(seed * 7919 + 13);
    Position pos = Chess.initial;
    final out = <Ply>[(fen: pos.fen, uci: null)];
    for (var i = 0; i < plies; i++) {
      final moves = <NormalMove>[];
      final captures = <NormalMove>[];
      for (final entry in pos.legalMoves.entries) {
        for (final to in entry.value.squares) {
          final move = NormalMove(from: entry.key, to: to);
          final promotes =
              pos.board.roleAt(entry.key) == Role.pawn &&
              (to.rank == Rank.first || to.rank == Rank.eighth);
          final m =
              promotes
                  ? NormalMove(from: entry.key, to: to, promotion: Role.queen)
                  : move;
          (pos.board.pieceAt(to) != null ? captures : moves).add(m);
        }
      }
      if (moves.isEmpty && captures.isEmpty) break;
      final pool =
          captures.isNotEmpty && random.nextDouble() < 0.45
              ? captures
              : [...moves, ...captures];
      final move = pool[random.nextInt(pool.length)];
      pos = pos.play(move);
      out.add((fen: pos.fen, uci: move.uci));
    }
    return out;
  }
}
