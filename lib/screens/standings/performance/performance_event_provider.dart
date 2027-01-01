import 'package:chessever/desktop/events/watched_games.dart'
    show onlineRatingsOfCards;
import 'package:chessever/repository/supabase/game/games.dart';
import 'package:chessever/repository/supabase/round/round.dart';
import 'package:chessever/repository/supabase/tour/tour.dart';
import 'package:chessever/repository/supabase/tour/tour_repository.dart';
import 'package:chessever/screens/standings/official_team_standings.dart';
import 'package:chessever/screens/standings/performance/performance_event.dart';
import 'package:chessever/screens/standings/player_standing_model.dart';
import 'package:chessever/screens/tour_detail/bracket/models/knockout_bracket.dart';
import 'package:chessever/screens/tour_detail/bracket/providers/knockout_bracket_provider.dart';
import 'package:chessever/screens/tour_detail/bracket/utils/knockout_bracket_builder.dart';
import 'package:chessever/screens/tour_detail/games_tour/models/games_app_bar_view_model.dart';
import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever/screens/tour_detail/games_tour/providers/games_tour_provider.dart';
import 'package:chessever/screens/tour_detail/games_tour/providers/knockout_tournament_state_provider.dart';
import 'package:chessever/screens/tour_detail/games_tour/utils/knockout_match_detector.dart';
import 'package:chessever/screens/tour_detail/player_tour/player_tour_screen_provider.dart';
import 'package:chessever/screens/tour_detail/provider/tour_detail_screen_provider.dart';
import 'package:flutter/foundation.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// An event opened from a link, a board or Home is not loaded as a page: its
/// own row says how it is played.
final _performanceTourProvider = FutureProvider.autoDispose
    .family<Tour?, String>((ref, tourId) async {
      final repository = ref.watch(tourRepositoryProvider);
      return (await repository.getToursByIds([tourId])).firstOrNull;
    });

/// The rounds the games loader has read already, not a second request.
final _performanceRoundsProvider = FutureProvider.autoDispose.family<
  List<Round>,
  String
>((ref, tourId) => ref.watch(gamesTourProvider(tourId).notifier).initialRounds);

/// The names of all sections of an event that is not open as a page.
final _performanceSectionsProvider = FutureProvider.autoDispose
    .family<List<String>, String>((ref, id) async {
      final event = await ref
          .watch(tourRepositoryProvider)
          .getEventSections(id);
      return [for (final tour in event?.tours ?? const <Tour>[]) tour.name];
    });

/// What the performance card says about its event, once for all players in
/// it. The key is a tour ID, or several joined by commas for the stages of
/// one knockout shown together. Null when the event cannot be read: the card
/// then shows the games alone.
///
/// Runs again when a result changes, not on every move.
final performanceEventProvider = Provider.autoDispose.family<
  AsyncValue<PerformanceEvent?>,
  String
>((ref, key) {
  final ids = key.split(',').where((id) => id.isNotEmpty).toList();
  if (ids.isEmpty) return const AsyncData(null);
  final open = ref.watch(
    tourDetailScreenProvider.select((state) => state.valueOrNull?.tours),
  );
  final tours = <TourModel>[];
  for (final id in ids) {
    final model = open?.where((t) => t.tour.id == id).firstOrNull;
    if (model != null) {
      tours.add(model);
      continue;
    }
    final read = ref.watch(_performanceTourProvider(id));
    if (read.isLoading && !read.hasValue) return const AsyncLoading();
    final tour = read.valueOrNull;
    if (tour == null) return const AsyncData(null);
    tours.add(TourModel(tour: tour, roundStatus: RoundStatus.ongoing));
  }
  final first = tours.first;
  final isOpen = open?.contains(first) ?? false;
  // The pages of a tournament split by boards are one tournament.
  final pages =
      isOpen && tours.length == 1
          ? resolveActiveStandingTourIds(
            selectedTourId: first.tour.id,
            selectedTourName: first.tour.name,
            tours: [for (final t in open!) (id: t.tour.id, name: t.tour.name)],
          )
          : const <String>{};
  final related =
      pages.length > 1
          ? [
            for (final t in open!)
              if (pages.contains(t.tour.id)) t,
          ]
          : tours;

  if (tourSaysTeams(first.tour)) {
    return AsyncData(
      PerformanceEvent(
        kind: PerformanceEventKind.teams,
        name: first.tour.name,
        format: first.tour.info.format,
        finished: _isLongOver(tours, DateTime.now()),
      ),
    );
  }

  final rounds = <String, List<Round>>{};
  final games = <String, List<Games>>{};
  for (final model in related) {
    final id = model.tour.id;
    ref.watch(completeGamesTourProvider(id).select(standingsGamesSignature));
    final all = ref.read(completeGamesTourProvider(id));
    if (all.hasError && !all.hasValue) return const AsyncData(null);
    if (!all.hasValue) return const AsyncLoading();
    games[id] = all.requireValue;
    final listed = ref.watch(_performanceRoundsProvider(id));
    if (listed.isLoading && !listed.hasValue) return const AsyncLoading();
    rounds[id] = listed.valueOrNull ?? const [];
  }

  var standings = const <PlayerStandingModel>[];
  if (tours.length == 1) {
    final table = ref.watch(tournamentRosterStandingsProvider(first.tour.id));
    if (table.isLoading && !table.hasValue) return const AsyncLoading();
    standings = table.valueOrNull ?? const [];
  }

  // The open event's own bracket knows every stage, so it can tell the
  // final from the match for third place. It is the selected category's:
  // another one's card (Combined) builds its own.
  final wholeBracket =
      isOpen &&
              tours.length == 1 &&
              ref.watch(
                    tourDetailScreenProvider.select(
                      (state) => state.valueOrNull?.aboutTourModel.id,
                    ),
                  ) ==
                  first.tour.id &&
              hasTrustworthyKnockoutStageMetadata(
                rounds: const [],
                tourName: first.tour.name,
              )
          ? ref.watch(knockoutBracketProvider).valueOrNull
          : null;

  // Another stage of the event may settle the title: then first place here
  // is not the win.
  var sections = [for (final t in open ?? const <TourModel>[]) t.tour.name];
  if (!isOpen) {
    final read = ref.watch(_performanceSectionsProvider(first.tour.id));
    if (read.isLoading && !read.hasValue) return const AsyncLoading();
    sections = read.valueOrNull ?? const [];
  }

  try {
    return AsyncData(
      buildPerformanceEvent(
        wholeBracket: wholeBracket,
        tours: related,
        isStages: tours.length > 1,
        rounds: rounds,
        games: games,
        standings: standings,
        sections: sections,
        now: DateTime.now(),
      ),
    );
  } catch (error, stack) {
    // One odd event must not take the player's games away.
    debugPrint('[PerformanceEvent] $key: $error\n$stack');
    return const AsyncData(null);
  }
});

/// Whether [tour] says itself that teams play it. Their event has no places
/// of players and no picture, so its thousands of games need not be read.
/// A flag alone does not say it: games between teammates can clear that.
bool tourSaysTeams(Tour tour) =>
    RegExp(
      r'\bteams?\b',
      caseSensitive: false,
    ).hasMatch(tour.info.format ?? '') &&
    tour.info.teamTable != false;

/// Whether [tour] is played by teams, or as a knockout of players: by its own
/// words, its rounds and its games.
({bool team, bool knockout}) eventKindOf({
  required Tour tour,
  required List<Round> rounds,
  required List<GamesTourModel> games,
}) {
  final format = tour.info.format;
  final words = (format ?? '').toLowerCase();
  final team = resolveTeamEventClassification(
    teamTable: tour.info.teamTable,
    formatSaysTeam: words.contains('team'),
    formatSaysPlayer: words.contains('player'),
    allPlayersHaveTeam:
        tour.players.isNotEmpty && tour.players.every((p) => p.team != null),
    gamesOnlyPairTeammates: gamesOnlyPairTeammates(games),
    hasOfficialTeamTable:
        buildOfficialTeamStandings(info: tour.info, players: const []) != null,
  );
  if (team) return (team: true, knockout: false);
  final notKnockout = formatRulesOutKnockout(format);
  final saysKnockout =
      formatSupportsKnockout(format) ||
      RegExp(
        r'knock\s*-?out|elimination|\bk\.?o\.?\b',
        caseSensitive: false,
      ).hasMatch(format ?? '');
  return (
    team: false,
    knockout: isIndividualKnockoutFromEvidence(
      isTeamEvent: false,
      explicitFormat: saysKnockout,
      explicitNonKnockoutFormat: notKnockout,
      roundMetadata: hasTrustworthyKnockoutStageMetadata(
        rounds: rounds,
        tourName: tour.name,
      ),
      inferredFromGames:
          !saysKnockout &&
          !notKnockout &&
          games.isNotEmpty &&
          KnockoutMatchDetector.isKnockoutMatchFormat(games),
    ),
  );
}

/// The last day is over, by a wide margin: every game has its result.
bool _isLongOver(List<TourModel> tours, DateTime now) {
  final lastDay = tours
      .expand((t) => t.tour.dates)
      .fold<DateTime?>(
        null,
        (last, day) => last == null || day.isAfter(last) ? day : last,
      );
  return tours.every((t) => t.roundStatus == RoundStatus.completed) ||
      lastDay != null && now.difference(lastDay).inHours > 36;
}

/// How the event is played, and what follows from it.
PerformanceEvent buildPerformanceEvent({
  required List<TourModel> tours,
  required Map<String, List<Round>> rounds,
  required Map<String, List<Games>> games,
  required List<PlayerStandingModel> standings,
  required DateTime now,

  KnockoutBracket? wholeBracket,

  /// Several stages of one event, shown together.
  bool isStages = false,

  /// The names of all sections of the event.
  List<String> sections = const [],
}) {
  final tour = tours.first.tour;
  final format = tour.info.format;
  final allRounds = [for (final list in rounds.values) ...list];
  final models = <GamesTourModel>[];
  for (final game in games.values.expand((list) => list)) {
    try {
      models.add(GamesTourModel.fromGame(game));
    } catch (_) {
      // A row without two players is no game.
    }
  }

  final starts = [
    for (final round in allRounds)
      if (round.startsAt?.isAfter(now) ?? false) round.startsAt!,
  ]..sort();
  final completed =
      starts.isEmpty &&
      _isLongOver(tours, now) &&
      !models.any(
        (g) =>
            !g.gameStatus.isFinished &&
            g.hasStarted &&
            (g.lastMoveTime == null ||
                now.difference(g.lastMoveTime!).inHours < 6),
      );

  final (team: isTeams, knockout: isKnockout) = eventKindOf(
    tour: tour,
    rounds: allRounds,
    games: models,
  );
  final name =
      isStages && tour.name.contains('|')
          ? tour.name.substring(0, tour.name.lastIndexOf('|')).trim()
          : tour.name;
  if (isTeams) {
    return PerformanceEvent(
      kind: PerformanceEventKind.teams,
      name: name,
      format: format,
      finished: completed,
    );
  }

  if (isKnockout) {
    return PerformanceEvent(
      kind: PerformanceEventKind.knockout,
      name: name,
      format: format,
      finished: completed,
      readAt: now,
      nextRoundStart: starts.firstOrNull,
      bracket:
          wholeBracket ??
          buildKnockoutBracket(
            selectedTour: tour,
            siblingTours: [for (final t in tours) t.tour],
            roundsByTourId: rounds,
            gamesByTourId: games,
            now: now,
          ),
    );
  }
  if (isStages) {
    // Groups or sections side by side have no place in common.
    return PerformanceEvent(
      kind: PerformanceEventKind.places,
      name: name,
      format: format,
      finished: completed,
    );
  }

  final numbers = <String, int>{};
  for (final round in allRounds) {
    final number =
        PerformanceEvent.roundNumber(round.name) ??
        PerformanceEvent.roundNumber(round.slug);
    if (number != null) numbers[round.id] = number;
  }
  final listed = numbers.values.fold(0, (a, b) => a > b ? a : b);
  return PerformanceEvent.withPlaces(
    name: name,
    format: format,
    standings: standings,
    games: models,
    roundNumbers: numbers,
    totalRounds: PerformanceEvent.roundsIn(format, listed: listed),
    roundsMayGrow: PerformanceEvent.roundsIn(format, listed: 0) == null,
    completed: completed,
    nextRoundStart: starts.firstOrNull,
    decidedIn: performanceDecidedIn(tour.name, sections),
    hasOwnRatings: onlineRatingsOfCards(models) != null,
  );
}
