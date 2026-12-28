import 'dart:math' as math;

/// The ways to narrow a big round to the boards worth opening, in the order
/// their buttons stand.
enum WatchFilter {
  favorites,
  countrymen,
  onFire,
  unbeaten,
  timeTrouble,
  upsets;

  /// Says something about a running board only, so it ends with the round.
  /// The others stay: a finished upset is still an upset.
  bool get liveOnly => this == timeTrouble;

  /// Not offered for now: only the boards on screen have running clocks. The
  /// others keep those of the time the page was loaded, so the filter named
  /// boards that were fine and missed those in trouble.
  bool get isOffered => this != timeTrouble;
}

/// What [filter] means, in the words shown to the reader. [pool] is null for a
/// list with games of several events.
String watchFilterMeaning(
  WatchFilter filter, {
  required String? pool,
}) => switch (filter) {
  WatchFilter.favorites => 'Players you follow',
  WatchFilter.countrymen => 'Players from your country',
  WatchFilter.onFire =>
    '$onFireMargin+ above their rating in '
        '${pool == null ? 'their' : 'this'} event',
  WatchFilter.timeTrouble => switch (timeTroubleSeconds(pool ?? 'standard')) {
    final seconds when seconds < 60 => 'Under $seconds seconds left',
    final seconds => 'Under ${seconds ~/ 60} minutes left',
  },
  WatchFilter.upsets => 'A player rated $upsetRatingGap+ lower won',
  WatchFilter.unbeaten =>
    'Unbeaten in $unbeatenRun+ '
        '${switch (pool) {
          null => 'games at this time control',
          'standard' => 'classical games',
          _ => '$pool games',
        }}',
};

/// Rating points a performance is above the player's rating to be on fire.
const onFireMargin = 200;

/// Rating points between two players for a win to be an upset.
const upsetRatingGap = 150;

/// Games in a row without a loss that make a player unbeaten.
const unbeatenRun = 10;

/// What the filters read from one running board.
class WatchBoard {
  const WatchBoard({
    required this.gameId,
    required this.fen,
    required this.pool,
    this.whiteClock,
    this.blackClock,
    this.lastMoveAt,
  });

  final String gameId;
  final String fen;

  /// `standard`, `rapid` or `blitz`.
  final String pool;

  /// Seconds left after each side's last move, null when the feed has none.
  final int? whiteClock;
  final int? blackClock;

  /// When the last move was played: the other side's clock runs since then.
  final DateTime? lastMoveAt;

  /// Seconds on the lower clock at [now], null when the feed has no clocks.
  /// Below zero, the running clock ended that long ago without a result.
  int? lowestClock(DateTime now) {
    // A clock of zero is a feed without clocks far more often than a flag.
    int? side(int? clock, {required bool running}) {
      if (clock == null || clock <= 0) return null;
      final since = lastMoveAt;
      return !running || since == null
          ? clock
          : clock - math.max(0, now.difference(since).inSeconds);
    }

    final whiteToMove = !fen.contains(' b ');
    final white = side(whiteClock, running: whiteToMove);
    final black = side(blackClock, running: !whiteToMove);
    if (white == null || black == null) return white ?? black;
    return math.min(white, black);
  }
}

/// Clock at which a side is in time trouble, in seconds: what players call
/// time trouble in each kind of game. At the end of a big round that can be
/// half the running boards (World Rapid 47 of 81), so the list starts with
/// the shortest clock.
int timeTroubleSeconds(String pool) => switch (pool) {
  'blitz' => 15,
  'rapid' => 30,
  _ => 300,
};

/// A clock that ran out this long ago belongs to a board whose feed stopped.
const _feedStoppedAfter = 60;

/// Follows the running boards of a section and says which ones are in time
/// trouble. A board leaves the list later than it enters, so the list does not
/// flicker with every increment.
class WatchTracker {
  final Map<String, WatchBoard> _boards = {};
  final Set<String> _timeTrouble = {};

  int get liveCount => _boards.length;

  /// Replaces the running boards. One missing here has finished.
  void updateBoards(Iterable<WatchBoard> live) {
    _boards
      ..clear()
      ..addEntries([for (final board in live) MapEntry(board.gameId, board)]);
    _timeTrouble.removeWhere((id) => !_boards.containsKey(id));
    for (final MapEntry(key: id, value: board) in _boards.entries) {
      // A clock of zero is a feed without clocks far more often than a flag.
      final low = [board.whiteClock, board.blackClock].nonNulls
          .where((seconds) => seconds > 0)
          .fold<int?>(
            null,
            (least, seconds) =>
                least == null ? seconds : math.min(least, seconds),
          );
      final limit = timeTroubleSeconds(board.pool);
      if (low == null || low > limit * 5 / 3) {
        _timeTrouble.remove(id);
      } else if (low <= limit) {
        _timeTrouble.add(id);
      }
    }
  }

  /// The boards in time trouble at [now], shortest clock first.
  List<String> timeTrouble(DateTime now) {
    final clocks = {
      for (final id in _timeTrouble)
        if (_boards[id]!.lowestClock(now) case final clock?
            when clock > -_feedStoppedAfter)
          id: clock,
    };
    return clocks.keys.toList()..sort((a, b) {
      final byClock = clocks[a]!.compareTo(clocks[b]!);
      return byClock != 0 ? byClock : a.compareTo(b);
    });
  }
}
