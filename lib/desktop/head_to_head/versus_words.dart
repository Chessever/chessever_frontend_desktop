import 'dart:math' as math;

import 'package:chessever/desktop/head_to_head/versus_models.dart';
import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';

// The phone's words (chessever-frontend
// lib/screens/for_you/discovery/versus/versus_words.dart); keep the two in
// step when either changes.

/// "Carlsen" of "Carlsen, Magnus", and "Gukesh" of "Gukesh D".
String versusName(VersusSide side) {
  final name = side.name.trim();
  if (name.indexOf(',') > 0) return name.split(',').first.trim();
  return name
      .split(RegExp(r'\s+'))
      .lastWhere(
        (word) => word.replaceAll('.', '').length > 1,
        orElse: () => name,
      );
}

String _fullName(VersusSide side) =>
    side.name.split(',').map((part) => part.trim()).toList().reversed.join(' ');

/// Both sides' names, in full where the two would read the same.
(String, String) versusNames(VersusSide a, VersusSide b) {
  final left = versusName(a);
  final right = versusName(b);
  return left == right ? (_fullName(a), _fullName(b)) : (left, right);
}

/// Where the score is of: " in blitz", " online", " in online blitz",
/// " in blitz over the board"; empty for every game. [online] is null for
/// both kinds, false for over the board.
String _where(String? format, bool? online) => switch ((format, online)) {
  (null, null) => '',
  (null, true) => ' online',
  (null, false) => ' over the board',
  (final format, null) => ' in $format',
  (final format, true) => ' in online $format',
  (final format, false) => ' in $format over the board',
};

/// "game" or "games" of a kind: "online blitz games", "classical game",
/// "blitz games over the board".
String versusGamesOf(int count, {String? format, bool? online}) => [
  if (online == true) 'online',
  if (format != null) format,
  count == 1 ? 'game' : 'games',
  if (online == false) 'over the board',
].join(' ');

/// The headline over the photos: who is ahead, before anybody reads a
/// number. It says of what: of one time control when one is picked ([format],
/// "classical"), of the games played [online] or over the board, of those
/// [a] had White in or Black ([aWhite]), or only of the games a search or
/// filter left ([some]).
/// [total] is null while there is nothing to say yet: loading, or locked,
/// where the headline must not give the score away.
String versusHeadline(
  String a,
  String b,
  VersusTally? total, {
  String? format,
  bool? online,
  bool? aWhite,
  bool some = false,
}) {
  if (total == null) return '$a v $b';
  // With a colour and a time control in it the line is long enough; the one
  // over the bar says the rest.
  final where =
      some
          ? ' in these games'
          : _where(format, aWhite != null && format != null ? null : online);
  // The colour of the one the line is about.
  String as(bool isA) =>
      some || aWhite == null ? '' : ' as ${isA == aWhite ? 'White' : 'Black'}';
  final both = some || aWhite == null ? '' : ' with $a${as(true)}';
  final games = total.games;
  if (games == 0) return 'They have not met$both$where yet';
  final level = total.aPoints == total.bPoints;
  if (games == 1) {
    final game =
        some
            ? 'this game'
            : 'their only ${versusGamesOf(1, format: format, online: online)}';
    if (level) return 'They drew $game$both';
    final aWon = total.aWins == 1;
    return '${aWon ? a : b} won $game${as(aWon)}';
  }
  if (level) return 'They are level$both$where';
  final aAhead = total.aPoints > total.bPoints;
  final ahead = aAhead ? a : b;
  if (games < 5) {
    final what = '${as(aAhead)}$where';
    return '$ahead leads${what.isEmpty ? ' after $games games' : what}';
  }
  final share = (aAhead ? total.aPoints : total.bPoints) / games;
  final how =
      share <= .55
          ? 'just ahead'
          : share <= .65
          ? 'ahead'
          : 'far ahead';
  return '$ahead is $how${as(aAhead)}$where';
}

/// The headline of two sides whose every game was Chess960, or every one of
/// their [online] or over the board games.
String versusOnlyChess960({bool? online}) =>
    'They have only met${_where(null, online)} in Chess960';

/// The line over the bar: "They have played 98 times since 2022", "in 2026"
/// when it was all one year; of [some] of them, "7 classical games since
/// 2023".
String versusMetText(
  VersusHistory history,
  int games, {
  String? format,
  bool? online,
  bool some = false,
}) {
  final since = history.since?.year;
  final oneYear = since != null && since == history.last?.day.year;
  final when = since == null ? '' : ' ${oneYear ? 'in' : 'since'} $since';
  if (some || format != null || online != null) {
    return '$games '
        '${versusGamesOf(games, format: format, online: online)}$when';
  }
  if (games == 1) return 'They have played once before';
  return 'They have played ${games == 2 ? 'twice' : '$games times'}$when';
}

/// When the two first met, and how their last game ended.
class VersusHistory {
  const VersusHistory({this.since, this.last});

  /// Over the games of [counted]: a forfeit is no last time.
  factory VersusHistory.of(
    VersusPair pair,
    List<GamesTourModel> games,
    Set<String> counted,
  ) {
    DateTime? since;
    ({DateTime day, double points})? last;
    for (final game in games) {
      if (!counted.contains(game.gameId)) continue;
      final day = versusPlayedOn(game);
      if (day == null) continue;
      if (since == null || day.isBefore(since)) since = day;
      if (last == null || day.isAfter(last.day)) {
        final aWhite = pair.a.holds(game.whitePlayer);
        last = (
          day: day,
          points:
              game.gameStatus == GameStatus.draw
                  ? .5
                  : (game.gameStatus == GameStatus.whiteWins) == aWhite
                  ? 1
                  : 0,
        );
      }
    }
    return VersusHistory(since: since, last: last);
  }

  final DateTime? since;

  /// The day of their last game, and side A's points in it.
  final ({DateTime day, double points})? last;
}

/// The share of the points a rating gives [a] against [b], by the Elo table's
/// own formula; null without both ratings.
double? versusExpected(int a, int b) =>
    a <= 0 || b <= 0 ? null : 1 / (1 + math.pow(10, (b - a) / 400));
