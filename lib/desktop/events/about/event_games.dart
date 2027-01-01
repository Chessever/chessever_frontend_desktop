import 'package:chessever/desktop/knockout/match_play.dart';
import 'package:chessever/desktop/widgets/desktop_compact_player_identity.dart'
    show desktopPlayerSurname;
import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever/screens/tour_detail/games_tour/utils/knockout_match_detector.dart';

// The games of an event as its About page reads them. The phone has the same
// in lib/screens/head_to_head/head_to_head_event.dart.

/// Who a player is inside one event: their FIDE id, else their name.
String eventPlayerKey(PlayerCard player) {
  final id = player.fideId;
  return id != null && id > 0 ? '$id' : player.name.trim().toLowerCase();
}

/// "Vachier-Lagrave, Maxime" as it is said: "Maxime Vachier-Lagrave".
String eventFullName(String name) {
  final text = name.trim();
  final comma = text.indexOf(',');
  if (comma <= 0 || comma == text.length - 1) return text;
  final family = text.substring(0, comma).trim();
  final given = text.substring(comma + 1).trim();
  return family.isEmpty || given.isEmpty ? text : '$given $family';
}

/// A move was played and no result is known.
bool eventGameIsLive(GamesTourModel game) =>
    matchPlayFactsOfTourModel(game).isLive;

/// The games of one match, first game first.
List<GamesTourModel> orderedMatchGames(List<GamesTourModel> games) {
  if (games.length < 2) return games;
  if (buildMatchPlayRound(games, matchPlayFactsOfTourModel) case final round?
      when round.looseGames.isEmpty && round.matches.length == 1) {
    return round.matches.single.chronologicalGames;
  }
  final ordered = [
    for (final match
        in KnockoutMatchDetector.groupByMatchesAcrossAllRounds(games).values)
      ...match,
  ];
  return ordered.length == games.length ? ordered : games;
}

/// One game of one player: the game, seen from their side.
class EventRound {
  EventRound({
    required this.game,
    required this.meWhite,
    this.number,
    this.startsAt,
  });

  final GamesTourModel game;
  final bool meWhite;

  /// The round's number, when the event numbers its rounds.
  final int? number;
  final DateTime? startsAt;

  PlayerCard get me => meWhite ? game.whitePlayer : game.blackPlayer;
  PlayerCard get opponent => meWhite ? game.blackPlayer : game.whitePlayer;

  /// 1, ½ or 0 for this player; null until the game has a result.
  double? get points => switch (game.effectiveGameStatus) {
    GameStatus.draw => 0.5,
    GameStatus.whiteWins => meWhite ? 1 : 0,
    GameStatus.blackWins => meWhite ? 0 : 1,
    GameStatus.bothLost => 0,
    _ => null,
  };

  late final bool live = eventGameIsLive(game);

  String get roundName {
    if (number != null) return 'Round $number';
    final slug = KnockoutMatchDetector.formatRoundSlug(game.roundSlug);
    return slug.isEmpty ? 'This round' : slug;
  }
}

/// The games of an event, by player.
class EventGames {
  EventGames(
    List<GamesTourModel> games, {
    Map<String, DateTime?> roundStarts = const {},
  }) {
    // Read once for each round's name, not for every game and comparison.
    final numbers = <String?, int?>{};
    final natural = <String?, String>{};
    for (final game in games) {
      final slug = game.roundSlug;
      final number = numbers.putIfAbsent(slug, () => _roundNumber(slug));
      natural.putIfAbsent(slug, () => _natural(slug));
      for (final white in const [true, false]) {
        final me = white ? game.whitePlayer : game.blackPlayer;
        final key = eventPlayerKey(me);
        if (key.isEmpty) continue;
        players.putIfAbsent(key, () => me);
        (_games[key] ??= []).add(
          EventRound(
            game: game,
            meWhite: white,
            number: number,
            startsAt: roundStarts[game.roundId],
          ),
        );
      }
    }
    for (final rounds in _games.values) {
      // One round without a start would make the order depend on which two
      // are compared, so starts decide only when every round has one.
      final timed = rounds.every((round) => round.startsAt != null);
      rounds.sort((a, b) {
        final byStart = timed ? a.startsAt!.compareTo(b.startsAt!) : 0;
        return byStart != 0 ? byStart : _inOrder(a, b, natural);
      });
    }
  }

  final Map<String, List<EventRound>> _games = {};
  final Map<String, PlayerCard> players = {};

  List<EventRound> roundsOf(String key) => _games[key] ?? const [];

  /// The games [a] and [b] play against each other here, first game first,
  /// from the side of [a].
  List<EventRound> between(String a, String b) =>
      _between[(a, b)] ??= _findBetween(a, b);

  final _between = <(String, String), List<EventRound>>{};

  List<EventRound> _findBetween(String a, String b) {
    final rounds = [
      for (final round in roundsOf(a))
        if (eventPlayerKey(round.opponent) == b) round,
    ];
    if (rounds.length < 2) return rounds;
    final starts = {for (final round in rounds) round.startsAt};
    if (!starts.contains(null) && starts.length == rounds.length) return rounds;
    final byId = {for (final round in rounds) round.game.gameId: round};
    return [
      for (final game in orderedMatchGames([for (final r in rounds) r.game]))
        if (byId[game.gameId] case final round?) round,
    ];
  }

  static int _inOrder(
    EventRound a,
    EventRound b,
    Map<String?, String> natural,
  ) {
    if (a.number != b.number) {
      return (a.number ?? 9999).compareTo(b.number ?? 9999);
    }
    final aDay = a.game.bucketDate;
    final bDay = b.game.bucketDate;
    if (aDay != null && bDay != null && aDay != bDay) {
      return aDay.compareTo(bDay);
    }
    final bySlug = natural[a.game.roundSlug]!.compareTo(
      natural[b.game.roundSlug]!,
    );
    if (bySlug != 0) return bySlug;
    final byBoard = (a.game.boardNr ?? 9999).compareTo(b.game.boardNr ?? 9999);
    return byBoard != 0 ? byBoard : a.game.gameId.compareTo(b.game.gameId);
  }

  static final _digits = RegExp(r'\d+');
  static final _round = RegExp(r'\bround[-_\s]*(\d+)\b', caseSensitive: false);

  /// A round's name with its numbers written so that they sort as numbers.
  static String _natural(String? slug) =>
      (slug ?? '').replaceAllMapped(_digits, (m) => m[0]!.padLeft(4, '0'));

  static int? _roundNumber(String? slug) =>
      int.tryParse(_round.firstMatch(slug ?? '')?.group(1) ?? '');
}

/// The names of an event's players for a narrow place: the surname, or the
/// whole name where two players share it.
class EventNames {
  EventNames(Iterable<PlayerCard> players) {
    final seen = <String, Set<String>>{};
    for (final player in players) {
      (seen[_surname(player.name)] ??= {}).add(eventPlayerKey(player));
    }
    _shared = {
      for (final MapEntry(:key, :value) in seen.entries)
        if (value.length > 1) key,
    };
  }

  late final Set<String> _shared;

  static String _surname(String name) => desktopPlayerSurname(name).trim();

  String short(PlayerCard player) {
    final surname = _surname(player.name);
    return surname.length < 2 || _shared.contains(surname)
        ? eventFullName(player.name)
        : surname;
  }

  String full(PlayerCard player) => eventFullName(player.name);
}

/// "4½", "0", "½".
String pointsText(double points) {
  final whole = points.floor();
  final half = points - whole >= 0.5;
  return half ? '${whole == 0 ? '' : whole}½' : '$whole';
}
