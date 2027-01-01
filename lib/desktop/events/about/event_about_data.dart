import 'package:chessever/desktop/events/about/event_games.dart';
import 'package:chessever/desktop/events/about/event_plan.dart';
import 'package:chessever/desktop/events/about/event_story.dart';
import 'package:chessever/desktop/events/about/knockout_story.dart';
import 'package:chessever/desktop/events/event_before_start.dart';
import 'package:chessever/desktop/events/watched_games.dart'
    show onlineRatingsOfCards;
import 'package:chessever/desktop/events/what_to_watch_games.dart'
    show watchPlayerKey;
import 'package:chessever/repository/supabase/game/games.dart';
import 'package:chessever/repository/supabase/round/round.dart';
import 'package:chessever/repository/supabase/round/round_repository.dart';
import 'package:chessever/repository/supabase/tour/tour.dart';
import 'package:chessever/screens/standings/performance/performance_event.dart'
    show isDecidingStageOf;
import 'package:chessever/screens/standings/performance/performance_event_provider.dart'
    show eventKindOf, tourSaysTeams;
import 'package:chessever/screens/standings/player_standing_model.dart';
import 'package:chessever/screens/tour_detail/bracket/models/knockout_bracket.dart';
import 'package:chessever/screens/tour_detail/bracket/utils/knockout_bracket_builder.dart';
import 'package:chessever/screens/tour_detail/bracket/utils/knockout_stage_parser.dart';
import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever/screens/tour_detail/games_tour/providers/games_tour_provider.dart';
import 'package:chessever/screens/tour_detail/player_tour/player_tour_screen_provider.dart';
import 'package:chessever/screens/tour_detail/provider/tour_detail_screen_provider.dart';
import 'package:chessever/utils/online_ratings.dart';
import 'package:flutter/foundation.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// How long before a round its event is asked for news again.
const kAboutFollowsBefore = Duration(hours: 1);

/// One section of an event: its group broadcast and its tour.
typedef EventAboutKey = ({String event, String tour});

/// What the picture of an event on its About page is made of.
class EventAbout {
  EventAbout({
    required this.tour,
    required this.tours,
    required this.moment,
    required this.knockoutFormat,
    required this.steps,
    required this.progress,
    required this.games,
    required this.players,
    required this.names,
    required this.plan,
    this.startsAt,
    this.race,
    this.boards,
    this.knockout,
    this.bracket,
    this.ranked = false,
    this.qualifies = false,
    this.online,
  });

  final Tour tour;

  /// The tours whose games are shown: this one, the pages of one big open, or
  /// the stages of one knockout.
  final List<String> tours;
  final EventMoment moment;
  final bool knockoutFormat;
  final EventSteps steps;
  final EventProgress progress;
  final EventGames games;

  /// Everyone known to play, highest rated first.
  final List<PlayerCard> players;
  final EventNames names;

  /// How the event is played, stage by stage.
  final EventPlan plan;

  /// The next round, or the event itself.
  final DateTime? startsAt;

  final EventRace? race;

  /// The games of a broadcast that shows only some boards.
  final EventBoards? boards;
  final KnockoutStory? knockout;
  final KnockoutBracket? bracket;

  /// The table breaks ties the event's own way.
  final bool ranked;

  /// First place leads into a knockout, not to the title.
  final bool qualifies;

  /// The chess.com ratings of a chess.com event: everything here is on that
  /// scale then.
  final EventOnlineRatings? online;

  /// The rating beside a name: [PlayerCard.rating] is FIDE's, and in a
  /// chess.com event the one they came with there is shown, as in Standings.
  int ratingOf(PlayerCard player) => _ratingOf(online, player);

  /// The rating the opponent of [round] came into the game with.
  int ratingIn(EventRound round) => switch (online) {
    null => round.opponent.rating,
    final online =>
      online.ratingIn(
            round.game.gameId,
            watchPlayerKey(
              fideId: round.opponent.fideId,
              name: round.opponent.name,
            ),
          ) ??
          0,
  };

  /// Whether results can come while the page stands open. A finished event, or
  /// one that is days away, is read once and never asked for again.
  bool follows(DateTime now) =>
      live && (progress.playing || _playSoon(now) || startsAt == null) ||
      before && _playSoon(now);

  /// A round is about to begin, or should have by now: some begin late.
  bool _playSoon(DateTime now) => [
    if (startsAt case final at?) at,
    for (final step in steps.timed) step.startsAt!,
  ].any((at) {
    final ahead = at.difference(now);
    return ahead <= kAboutFollowsBefore && ahead > const Duration(hours: -4);
  });

  bool get before => moment == EventMoment.before || moment == EventMoment.soon;
  bool get live => moment == EventMoment.live;
  bool get after => moment == EventMoment.after;

  /// Everybody plays everybody, and few enough to see it in one table.
  bool get roundRobin =>
      !knockoutFormat &&
      isRoundRobinFormat(tour.info.format) &&
      players.length > 2 &&
      players.length <= 16;

  /// Pairings are out: the games of the first round, or all of them.
  bool get paired => games.players.isNotEmpty;

  /// Everyone by [eventPlayerKey].
  late final Map<String, PlayerCard> cards = {
    for (final player in players) eventPlayerKey(player): player,
  };

  /// The games of every round, by board.
  late final Map<int, List<GamesTourModel>> byStep = () {
    final found = <int, Map<String, GamesTourModel>>{};
    for (final key in games.players.keys) {
      for (final round in games.roundsOf(key)) {
        if (steps.ofGame(round.game) case final step?) {
          (found[step] ??= {})[round.game.gameId] = round.game;
        }
      }
    }
    return {
      for (final MapEntry(:key, :value) in found.entries)
        key:
            value.values.toList()..sort((a, b) {
              final byBoard = (a.boardNr ?? 9999).compareTo(b.boardNr ?? 9999);
              return byBoard != 0 ? byBoard : a.gameId.compareTo(b.gameId);
            }),
    };
  }();

  /// The place of [racer] in the table as it stands: the published one once
  /// the event is over, a shared one while it is played.
  int placeOf(EventRacer racer) =>
      after && racer.rank < 1 << 20
          ? racer.rank
          : race!.place(racer, race!.last);

  EventStep? step(int number) =>
      steps.steps.where((step) => step.number == number).firstOrNull;

  /// Every match of the knockout by its two players, with its stage.
  late final Map<(String, String), (KnockoutStage, KnockoutDuel)> matches = {
    for (final stage in bracket?.stages ?? const <KnockoutStage>[])
      for (final match in stage.matches)
        if (KnockoutDuel(match) case final duel) ...{
          (duel.aKey, duel.bKey): (stage, duel),
          (duel.bKey, duel.aKey): (stage, duel),
        },
  };
}

int _ratingOf(EventOnlineRatings? online, PlayerCard player) =>
    online == null
        ? player.rating
        : online
                .runOf(watchPlayerKey(fideId: player.fideId, name: player.name))
                ?.start ??
            player.rating;

/// The rounds of a tour, read again when a game names one that is new.
final _roundsProvider = FutureProvider.autoDispose.family<List<Round>, String>((
  ref,
  tourId,
) async {
  final loader = ref.watch(gamesTourProvider(tourId).notifier);
  final first = await loader.initialRounds;
  final known = {for (final round in first) round.id};
  final added = ref.watch(
    completeGamesTourProvider(tourId).select((games) {
      final ids = {
        for (final game in games.valueOrNull ?? const <Games>[])
          if (game.roundId.isNotEmpty && !known.contains(game.roundId))
            game.roundId,
      };
      return (ids.toList()..sort()).join(',');
    }),
  );
  return added.isEmpty
      ? first
      : ref.read(roundRepositoryProvider).getRoundsByTourId(tourId);
});

/// The games of a tour, read into models once however many moves are played:
/// again only when a result, a pairing or a player changes, or a game begins.
final _modelsProvider = Provider.autoDispose
    .family<({List<Games> rows, List<GamesTourModel> models})?, String>((
      ref,
      tourId,
    ) {
      ref.watch(
        completeGamesTourProvider(tourId).select((games) {
          var begun = 0;
          for (final game in games.valueOrNull ?? const <Games>[]) {
            if (game.lastMove?.isNotEmpty ?? false) begun++;
          }
          return (standingsGamesSignature(games), begun);
        }),
      );
      final games = ref.read(completeGamesTourProvider(tourId));
      if (!games.hasValue && !games.hasError) return null;
      final rows = games.valueOrNull ?? const <Games>[];
      final models = <GamesTourModel>[];
      for (final row in rows) {
        try {
          models.add(GamesTourModel.fromGame(row));
        } catch (_) {
          // A pairing without its two players yet.
        }
      }
      return (rows: rows, models: models);
    });

final _leadsOn = RegExp(
  r'knock-?\s?out|play-?\s?offs?\b|\bfinals?\b|semi-?final|quarter-?final',
  caseSensitive: false,
);

/// The picture of one section of an event. Null for an event nothing can be
/// drawn from (teams, a tour without players and games): the page then says
/// in words what it says today.
final eventAboutProvider = Provider.autoDispose
    .family<AsyncValue<EventAbout?>, EventAboutKey>((ref, key) {
      final open = ref.watch(
        tourDetailScreenProvider.select((state) {
          final tours = state.valueOrNull?.tours;
          return tours != null &&
                  tours.any((model) => model.tour.id == key.tour)
              ? tours
              : null;
        }),
      );
      final List<Tour> sections;
      if (open != null) {
        sections = [for (final model in open) model.tour];
      } else {
        final read = ref.watch(initialGroupToursProvider(key.event));
        if (read.isLoading && !read.hasValue) return const AsyncLoading();
        sections = read.valueOrNull ?? const [];
      }
      final tour = sections.where((tour) => tour.id == key.tour).firstOrNull;
      if (tour == null) return const AsyncData(null);

      try {
        return _read(ref, tour, sections);
      } catch (error, stack) {
        // One odd event must not take its page away.
        debugPrint('[EventAbout] ${tour.id}: $error\n$stack');
        return const AsyncData(null);
      }
    });

AsyncValue<EventAbout?> _read(Ref ref, Tour tour, List<Tour> sections) {
  // Nothing is drawn of a team event: its games are not read for that.
  if (tourSaysTeams(tour)) return const AsyncData(null);
  final own = ref.watch(_modelsProvider(tour.id));
  final ownRounds = ref.watch(_roundsProvider(tour.id));
  if (own == null || ownRounds.isLoading && !ownRounds.hasValue) {
    return const AsyncLoading();
  }
  final kind = eventKindOf(
    tour: tour,
    rounds: ownRounds.valueOrNull ?? const [],
    games: own.models,
  );
  if (kind.team) return const AsyncData(null);

  // The pages of an open split by boards are one event, and so are the
  // stages of one knockout.
  final pages = resolveActiveStandingTourIds(
    selectedTourId: tour.id,
    selectedTourName: tour.name,
    tours: [for (final t in sections) (id: t.id, name: t.name)],
  );
  final related =
      kind.knockout
          ? filterKnockoutSiblingTours(
            selectedTour: tour,
            siblingTours: sections,
          )
          : [
            for (final t in sections)
              if (pages.contains(t.id)) t,
          ];
  final rounds = <String, List<Round>>{};
  final rows = <String, List<Games>>{};
  final models = <GamesTourModel>[];
  for (final t in related) {
    final read = ref.watch(_modelsProvider(t.id));
    final listed = ref.watch(_roundsProvider(t.id));
    if (read == null || listed.isLoading && !listed.hasValue) {
      return const AsyncLoading();
    }
    rows[t.id] = read.rows;
    models.addAll(read.models);
    rounds[t.id] = listed.valueOrNull ?? const [];
  }

  // A table is only asked for where the event has one.
  var standings = const <PlayerStandingModel>[];
  if (!kind.knockout) {
    for (final t in related) {
      final table = ref.watch(tournamentRosterStandingsProvider(t.id));
      if (table.isLoading && !table.hasValue) return const AsyncLoading();
      standings = [...standings, ...?table.valueOrNull];
    }
  }

  final now = DateTime.now();
  final about = buildEventAbout(
    tour: tour,
    sections: sections,
    related: related,
    knockout: kind.knockout,
    rounds: rounds,
    rows: rows,
    models: models,
    standings: standings,
    now: now,
  );
  // Looked at again when play is near, and once the start has passed.
  if (about != null && !about.after) {
    if (about.startsAt case final start?) {
      for (final moment in [
        start.subtract(kAboutFollowsBefore),
        start.add(kEventStartGrace),
      ]) {
        if (moment.isAfter(now)) ref.watch(momentPassedProvider(moment));
      }
    }
  }
  return AsyncData(about);
}

/// Published ranks first, else by points and rating.
List<PlayerStandingModel> _inTableOrder(List<PlayerStandingModel> rows) {
  double points(PlayerStandingModel row) =>
      double.tryParse((row.matchScore ?? '').split('/').first.trim()) ?? 0;
  if (rows.isNotEmpty && rows.every((row) => row.overallRank != null)) {
    return [...rows]..sort((a, b) => a.overallRank!.compareTo(b.overallRank!));
  }
  return [...rows]..sort((a, b) {
    final byPoints = points(b).compareTo(points(a));
    return byPoints != 0 ? byPoints : b.score.compareTo(a.score);
  });
}

/// The table without the games of a playoff. A roster can count them like the
/// rounds before: "8½ from 13 games" for a champion who was level on 7.
List<PlayerStandingModel> _withoutPlayoff(
  List<PlayerStandingModel> rows,
  EventGames games,
  EventSteps steps,
) {
  if (!steps.hasPlayoff) return rows;
  return [
    for (final row in rows)
      () {
        var regular = 0.0;
        var extra = 0.0;
        for (final round in games.roundsOf(
          eventPlayerKey(cardOfStanding(row)),
        )) {
          final points = round.points ?? 0;
          (steps.ofGame(round.game) ?? 0) > steps.total
              ? extra += points
              : regular += points;
        }
        final table = double.tryParse(
          (row.matchScore ?? '').split('/').first.trim(),
        );
        return extra > 0 && table == regular + extra
            ? row.copyWith(matchScore: '$regular / ${steps.total}')
            : row;
      }(),
  ];
}

/// The table of an event whose list of players has no points: added up from
/// its games, as the Standings tab does. Without this everybody of a festival
/// in its fifth round stood at 0.
List<PlayerStandingModel> _addedUp(
  List<PlayerStandingModel> rows,
  EventGames games,
  EventSteps steps,
) {
  final counted = [
    for (final row in rows)
      () {
        var points = 0.0;
        var played = 0;
        for (final round in games.roundsOf(
          eventPlayerKey(cardOfStanding(row)),
        )) {
          if ((steps.ofGame(round.game) ?? 0) > steps.total) continue;
          final own = eventRoundPoints(round);
          if (own == null) continue;
          points += own;
          played++;
        }
        return (row: row, points: points, played: played);
      }(),
  ];
  counted.sort((a, b) {
    final byPoints = b.points.compareTo(a.points);
    return byPoints != 0 ? byPoints : b.row.score.compareTo(a.row.score);
  });
  return [
    for (final (index, entry) in counted.indexed)
      entry.row.copyWith(
        matchScore: '${entry.points} / ${entry.played}',
        overallRank: index + 1,
      ),
  ];
}

PlayerCard _cardOf(TournamentPlayer player) => PlayerCard(
  name: player.name.trim(),
  federation: player.federation ?? '',
  title: player.title ?? '',
  rating: player.rating ?? 0,
  countryCode: player.federation ?? '',
  team: player.team,
  fideId: player.fideId,
);

/// [eventAboutProvider] without its reading. Null when nothing can be drawn.
@visibleForTesting
EventAbout? buildEventAbout({
  required Tour tour,
  required List<Tour> sections,
  required List<Tour> related,
  required bool knockout,
  required Map<String, List<Round>> rounds,
  required Map<String, List<Games>> rows,
  required List<GamesTourModel> models,
  required List<PlayerStandingModel> standings,
  required DateTime now,
}) {
  final ids = [for (final t in related) t.id];
  final allRounds = [for (final list in rounds.values) ...list];
  final listed = [for (final t in related) ...t.players];
  final format = tour.info.format;
  final steps = EventSteps.of(
    rounds: allRounds,
    games: models,
    format: format,
    players: listed.length,
  );
  final progress = EventProgress.of(steps, models, now: now);
  final games = EventGames(
    models,
    roundStarts: {for (final round in allRounds) round.id: round.startsAt},
  );
  final cards = <String, PlayerCard>{};
  for (final player in listed) {
    if (player.name.trim().isEmpty) continue;
    final card = _cardOf(player);
    cards[eventPlayerKey(card)] = card;
  }
  // A game can leave out the rating the list of players has.
  for (final MapEntry(:key, :value) in games.players.entries) {
    final known = cards[key];
    if (known == null || value.rating > 0 || known.rating == 0) {
      cards[key] = value;
    }
  }
  final online = onlineRatingsOfCards(models);
  final players =
      cards.values.toList()..sort((a, b) {
        final byRating = _ratingOf(online, b).compareTo(_ratingOf(online, a));
        return byRating != 0 ? byRating : a.name.compareTo(b.name);
      });
  final names = EventNames(players);
  final next = steps.timed
      .map((step) => step.startsAt!)
      .where((at) => at.add(kEventStartGrace).isAfter(now))
      .fold<DateTime?>(null, (a, b) => a == null || b.isBefore(a) ? b : a);
  final startsAt = next ?? tour.dates.firstOrNull;
  final ahead = startsAt != null && startsAt.add(kEventStartGrace).isAfter(now);

  final others = [
    for (final t in sections)
      if (!ids.contains(t.id)) t,
  ];
  final stageGames = StageGames.of(
    rounds,
    tourNames: {for (final t in related) t.id: t.name},
    now: now,
  );
  EventPlan plan({KnockoutStory? story, bool over = false}) => planOf(
    tour: tour,
    steps: steps,
    progress: progress,
    players: players.length,
    over: over,
    now: now,
    knockout: knockout,
    story: story,
    before: [
      for (final other in others)
        if (isDecidingStageOf(tour.name, other.name)) other,
    ],
    later: [
      for (final other in others)
        if (isDecidingStageOf(other.name, tour.name)) other,
    ],
    games: stageGames,
  );

  KnockoutBracket? bracket;
  KnockoutStory? story;
  if (knockout && models.isNotEmpty) {
    bracket = buildKnockoutBracket(
      selectedTour: tour,
      siblingTours: sections,
      roundsByTourId: rounds,
      gamesByTourId: rows,
      now: now,
    );
    story = KnockoutStory.of(bracket);
  }

  final scored = listed.any((player) => (player.score ?? 0) > 0);
  if (progress.reached == 0 && !scored) {
    if (players.isEmpty && !ahead) return null;
    if (players.isNotEmpty && models.isEmpty && !ahead) return null;
    return EventAbout(
      tour: tour,
      tours: ids,
      moment: players.isEmpty ? EventMoment.soon : EventMoment.before,
      knockoutFormat: knockout,
      steps: steps,
      progress: progress,
      games: games,
      players: players,
      names: names,
      startsAt: startsAt,
      knockout: story,
      bracket: bracket,
      plan: plan(story: story),
      online: online,
    );
  }

  final lastDay = [
    if (tour.dates.lastOrNull case final last?) last,
    for (final step in steps.timed) step.startsAt!,
  ].fold<DateTime?>(null, (a, b) => a == null || b.isAfter(a) ? b : a);
  final gone =
      lastDay != null && now.difference(lastDay) > const Duration(hours: 30);
  final toCome = steps.timed.any(
    (step) => step.number > progress.reached && step.startsAt!.isAfter(now),
  );
  final finished =
      !progress.playing &&
      !toCome &&
      (gone ||
          progress.done >= steps.total + (steps.hasPlayoff ? 1 : 0) &&
              steps.total > 0);

  EventAbout page({EventRace? race, EventBoards? boards, bool? over}) =>
      EventAbout(
        tour: tour,
        tours: ids,
        moment: over ?? finished ? EventMoment.after : EventMoment.live,
        knockoutFormat: knockout,
        steps: steps,
        progress: progress,
        games: games,
        players: players,
        names: names,
        startsAt: next,
        race: race,
        boards: boards,
        knockout: story,
        bracket: bracket,
        plan: plan(story: story, over: over ?? finished),
        online: online,
        ranked:
            tour.usesExternalStandings ||
            tour.players.isNotEmpty &&
                tour.players.every((player) => player.rank != null),
        qualifies: others.any(
          (other) =>
              _leadsOn.hasMatch(other.name.split('|').last) &&
              !_leadsOn.hasMatch(tour.name.split('|').last) &&
              isDecidingStageOf(other.name, tour.name),
        ),
      );
  EventAbout? someBoards() =>
      models.isEmpty
          ? null
          : page(
            boards: EventBoards.of(
              steps: steps,
              progress: progress,
              games: models,
            ),
          );

  if (knockout) {
    return story != null ? page(over: story.over) : someBoards();
  }
  final whole =
      related.length == 1 && tour.usesExternalStandings ||
      coversWholeEvent(
        steps: steps,
        games: models,
        reached: progress.reached,
        listed: listed.length,
        format: format,
      );
  if (!whole || standings.isEmpty) return someBoards();
  final published = standings.any(
    (row) =>
        (double.tryParse((row.matchScore ?? '').split('/').first.trim()) ?? 0) >
        0,
  );
  return page(
    race: EventRace.of(
      event: games,
      standings:
          published
              ? _inTableOrder(_withoutPlayoff(standings, games, steps))
              : _addedUp(standings, games, steps),
      steps: steps,
      progress: progress,
    ),
  );
}
