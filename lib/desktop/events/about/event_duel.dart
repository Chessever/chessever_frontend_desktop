import 'package:chessever/desktop/events/about/event_about_data.dart';
import 'package:chessever/desktop/events/about/event_games.dart';
import 'package:chessever/desktop/events/about/event_history.dart';
import 'package:chessever/desktop/events/about/event_words.dart';
import 'package:chessever/desktop/events/about/knockout_story.dart';
import 'package:chessever/screens/tour_detail/bracket/models/knockout_bracket.dart';
import 'package:chessever/screens/tour_detail/bracket/utils/knockout_round_name.dart';
import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever/screens/tour_detail/games_tour/utils/knockout_match_detector.dart';

/// Two players of an event and what they have between them in it. No widgets
/// here.
class EventDuel {
  EventDuel._({
    required this.about,
    required this.aKey,
    required this.bKey,
    required this.a,
    required this.b,
    required this.rounds,
    required this.playoff,
    this.stage,
    this.match,
  });

  /// Null when one of them is not in the event.
  static EventDuel? of(EventAbout about, String aKey, String bKey) {
    final a = about.cards[aKey];
    final b = about.cards[bKey];
    if (a == null || b == null || aKey == bKey) return null;
    final all = about.games.between(aKey, bKey);
    final playoff = [
      for (final round in all)
        if (about.steps.hasPlayoff &&
            !about.knockoutFormat &&
            about.steps.ofGame(round.game) == about.steps.total + 1 &&
            (round.points != null || round.live))
          round,
    ];
    final found = about.matches[(aKey, bKey)];
    return EventDuel._(
      about: about,
      aKey: aKey,
      bKey: bKey,
      a: a,
      b: b,
      rounds: [
        for (final round in all)
          if (!playoff.contains(round) &&
              (about.knockoutFormat ||
                  (about.steps.ofGame(round.game) ?? 0) <= about.steps.total))
            round,
      ],
      playoff: playoff,
      stage: found?.$1,
      match: found?.$2,
    );
  }

  final EventAbout about;
  final String aKey;
  final String bKey;
  final PlayerCard a;
  final PlayerCard b;

  /// Their games here from the side of [a], the playoff apart.
  final List<EventRound> rounds;
  final List<EventRound> playoff;
  final KnockoutStage? stage;
  final KnockoutDuel? match;

  bool get knockout => match != null;
  bool get here => rounds.isNotEmpty || playoff.isNotEmpty || knockout;

  /// What the panel is about: the playoff once there is one.
  List<EventRound> get shown => playoff.isNotEmpty ? playoff : rounds;

  late final EventRound? live =
      [...playoff, ...rounds].where((round) => round.live).firstOrNull;

  /// The game to put on the board: the one being played, else the last one
  /// with moves.
  late final EventRound? onBoard =
      live ??
      shown.reversed
          .where((round) => round.points != null && round.game.hasStarted)
          .firstOrNull;

  static double _sum(Iterable<EventRound> rounds) =>
      rounds.fold(0, (sum, round) => sum + (round.points ?? 0));

  static int _done(Iterable<EventRound> rounds) =>
      rounds.where((round) => round.points != null).length;

  String _scoreOf(List<EventRound> rounds) {
    final a = _sum(rounds);
    return '${pointsText(a)}–${pointsText(_done(rounds) - a)}';
  }

  /// "1–0", "2½–1½", or "v" while there is nothing to count.
  String get score {
    if (match case final match?) {
      if (match.results.isEmpty && live == null) return 'v';
      final left = match.aKey == aKey ? match.a : match.b;
      final right = match.aKey == aKey ? match.b : match.a;
      return '${pointsText(match.pointsOf(left))}–'
          '${pointsText(match.pointsOf(right))}';
    }
    return _done(shown) == 0 ? 'v' : _scoreOf(shown);
  }

  bool get _isFinal => RegExp(
    r'^finals?$',
    caseSensitive: false,
  ).hasMatch(stage?.label.trim() ?? '');

  String? get winnerKey {
    final match = this.match;
    final winner = match?.winner;
    return winner == null
        ? null
        : winner == match!.a
        ? match.aKey
        : match.bKey;
  }

  String _roundOf(EventRound round) {
    final step = about.steps.ofGame(round.game);
    return about.steps.steps.where((s) => s.number == step).firstOrNull?.name ??
        round.roundName;
  }

  /// Over the score: "Round 7", "Semifinals", "Playoff".
  String title(EventClock clock) {
    if (stage case final stage?) return stageOfMatch(stage.label);
    if (playoff.isNotEmpty) return 'Playoff';
    final first = rounds.firstOrNull;
    if (first == null) return about.before ? 'Not paired yet' : 'No game here';
    // Several games here: the one on now, else all of them by name.
    if (rounds.length > 1 && (live != null || _done(rounds) > 0)) {
      if (live case final live?) return _roundOf(live);
      final names = {for (final round in rounds) _roundOf(round)};
      if (names.length > 2) return '${_done(rounds)} games here';
      final numbers =
          [for (final round in rounds) round.number].nonNulls.toSet().toList();
      return numbers.length == 2
          ? '${about.players.length == 2 ? 'Games' : 'Rounds'} '
              '${numbers.first} and ${numbers.last}'
          : names.join(' and ');
    }
    return _roundOf(first);
  }

  /// Under the score: what is going on, or when it was.
  String line(EventClock clock) {
    if (match case final match?) {
      if (live case final live?) {
        final number = match.games.indexWhere(
          (game) => game.gameId == live.game.gameId,
        );
        return number < 0 || match.games.length == 1
            ? 'Being played'
            : '${gameLabel(number)} is being played';
      }
      if (winnerKey case final key?) {
        final name = about.names.short(key == aKey ? a : b);
        return _isFinal ? '$name won the final' : '$name went on';
      }
      if (match.results.isNotEmpty) return 'Not decided yet';
      final at = rounds.firstOrNull?.startsAt ?? about.startsAt;
      return at == null ? '' : '${clock.shortDay(at)}, ${clock.time(at)}';
    }
    if (live != null) return 'Being played';
    if (playoff.isNotEmpty && rounds.isNotEmpty) {
      return '${_roundOf(rounds.first)}: ${_scoreOf(rounds)}';
    }
    final first =
        shown.where((round) => round.points != null).lastOrNull ??
        shown.firstOrNull;
    if (first == null) return '';
    final at = first.startsAt ?? playedOn(first.game);
    if (at == null) return '';
    return first.points == null
        ? '${clock.shortDay(at)}, ${clock.time(at)}'
        : clock.shortDay(at);
  }

  /// "Game 2", "Tiebreak 1": the games of a match by their own names, else
  /// counted.
  String gameLabel(int index) => _labels[index];

  late final List<String> _labels = () {
    final games = match?.games ?? const <GamesTourModel>[];
    String own(GamesTourModel game) {
      final name = parseKnockoutRoundName(
        KnockoutMatchDetector.formatRoundSlug(game.roundSlug),
      );
      final number = name.legIndex;
      return switch (name.legKind) {
        KnockoutLegKind.game when number != null => 'Game $number',
        KnockoutLegKind.tiebreak =>
          number == null ? 'Tiebreak' : 'Tiebreak $number',
        KnockoutLegKind.decider => 'Last game',
        _ => '',
      };
    }

    final names = [for (final game in games) own(game)];
    return names.contains('') || names.toSet().length != names.length
        ? [for (var i = 1; i <= games.length; i++) 'Game $i']
        : names;
  }();

  /// Their finished games of this event, the last one first.
  late final List<PairGame> gamesHere = () {
    final list = <PairGame>[];
    final numbers = {
      for (final (i, game)
          in (match?.games ?? const <GamesTourModel>[]).indexed)
        game.gameId: i,
    };
    for (final (i, round) in [...rounds, ...playoff].indexed) {
      final points = round.points;
      if (points == null || !round.game.hasStarted) continue;
      final number = numbers[round.game.gameId];
      final tie = i - rounds.length;
      list.add(
        PairGame(
          game: round.game,
          points: points,
          startsAt: round.startsAt,
          label:
              tie >= 0
                  ? playoff.length == 1
                      ? 'Playoff'
                      : 'Playoff ${tie + 1}'
                  : number != null
                  ? gameLabel(number)
                  : _roundOf(round),
        ),
      );
    }
    return list.reversed.toList();
  }();
}
