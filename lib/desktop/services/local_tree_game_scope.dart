import 'dart:typed_data';

import 'package:chessever/desktop/services/compact_local_tree_index.dart';
import 'package:chessever/screens/gamebase/models/models.dart';

/// The games of one tree that a set of filters keeps, by place in the file.
///
/// A player's tree asks at every move which of that player's games reached
/// the position. Whether a game passes the filters does not depend on the
/// position, so it is worked out once for the whole tree. A move then costs
/// what its own matches cost, however many games the tree has.
class LocalTreeGameScope {
  LocalTreeGameScope._(this._dateRanks, this._dates);

  factory LocalTreeGameScope(Map<int, String> datesByGame) {
    final dates = datesByGame.values.toSet().toList()..sort();
    final rankByDate = <String, int>{
      for (final (rank, date) in dates.indexed) date: rank + 1,
    };
    var games = 0;
    for (final game in datesByGame.keys) {
      if (game >= games) games = game + 1;
    }
    final dateRanks = Uint32List(games);
    datesByGame.forEach((game, date) => dateRanks[game] = rankByDate[date]!);
    return LocalTreeGameScope._(dateRanks, dates);
  }

  /// Per game: 0 when it is filtered out, otherwise the place of its date
  /// among [_dates], counted from 1.
  final Uint32List _dateRanks;
  final List<String> _dates;

  int _rank(CompactLocalTreePositionMatch match) =>
      match.indexInFile < _dateRanks.length ? _dateRanks[match.indexInFile] : 0;

  /// The kept games among [matches], ordered by date and then by their place
  /// in the file.
  List<CompactLocalTreePositionMatch> gamesByDate(
    Iterable<CompactLocalTreePositionMatch> matches, {
    required bool ascending,
  }) {
    return <CompactLocalTreePositionMatch>[
      for (final match in matches)
        if (_rank(match) != 0) match,
    ]..sort((left, right) {
      final byDate = _rank(left) - _rank(right);
      if (byDate != 0) return ascending ? byDate : -byDate;
      return left.indexInFile - right.indexInFile;
    });
  }

  /// The moves played from a position in the kept games, most played first.
  List<LocalTreeScopedMove> moves(
    Iterable<CompactLocalTreePositionMatch> matches,
  ) {
    final byUci = <String, LocalTreeScopedMove>{};
    for (final match in matches) {
      final uci = match.nextUci;
      final rank = _rank(match);
      if (rank == 0 || uci == null || uci.isEmpty) continue;
      (byUci[uci] ??= LocalTreeScopedMove._(uci, match.indexInFile))._add(
        match.result,
        _dates[rank - 1],
      );
    }
    return byUci.values.toList()..sort((left, right) {
      final byTotal = right.total - left.total;
      return byTotal != 0 ? byTotal : left.uci.compareTo(right.uci);
    });
  }
}

/// One move of [LocalTreeGameScope.moves].
class LocalTreeScopedMove {
  LocalTreeScopedMove._(this.uci, this.firstGame);

  final String uci;

  /// Place in the file of the first game counted; the only one when [total]
  /// is 1.
  final int firstGame;

  int _white = 0;
  int _black = 0;
  int _draws = 0;
  String _lastDate = '';
  String _lastDateKey = '';

  int get total => _white + _black + _draws;

  void _add(int result, String date) {
    switch (result) {
      case 1:
        _white++;
      case 2:
        _black++;
      default:
        _draws++;
    }
    // Most games of a move share few dates: skip the text work for repeats.
    if (date == _lastDate) return;
    final key = date.replaceAll('.', '-');
    if (key.compareTo(_lastDateKey) > 0) {
      _lastDate = date;
      _lastDateKey = key;
    }
  }

  /// [gameId] names the game of a move played once.
  MoveAggregate toMoveAggregate({
    String? gameId,
    required DateTime? Function(String date) parseDate,
  }) => MoveAggregate(
    uci: uci,
    white: _white,
    black: _black,
    draws: _draws,
    total: total,
    gameId: gameId,
    lastPlayed: parseDate(_lastDateKey),
  );
}
