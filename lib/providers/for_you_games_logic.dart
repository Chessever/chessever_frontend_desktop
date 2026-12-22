import 'package:chessever/desktop/knockout/match_play.dart';
import 'package:chessever/repository/supabase/game/games.dart';
import 'package:chessever/repository/supabase/round/round.dart';
import 'package:chessever/repository/supabase/tour/tour.dart';
import 'package:chessever/screens/tour_detail/bracket/utils/knockout_stage_parser.dart';
import 'package:chessever/screens/tour_detail/games_tour/models/games_app_bar_view_model.dart';
import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever/screens/tour_detail/games_tour/providers/games_tour_grouped_provider.dart';
import 'package:chessever/screens/tour_detail/games_tour/providers/knockout_tournament_state_provider.dart';
import 'package:chessever/screens/tour_detail/games_tour/providers/round_ordering.dart';
import 'package:chessever/screens/tour_detail/games_tour/utils/knockout_match_detector.dart';
import 'package:chessever/screens/group_event/providers/live_group_broadcast_id_provider.dart';
import 'package:collection/collection.dart';

const Duration _kActualLiveGameActivityWindow = Duration(minutes: 120);

class ForYouEventGamesSnapshot {
  ForYouEventGamesSnapshot({
    required this.eventId,
    required this.tourId,
    required List<GamesTourModel> visibleGames,
    required List<String> pinnedIds,
    this.isGroupEvent = false,
    this.isKnockoutTournament = false,
    List<String> manualPinnedIds = const [],
    List<String> autoPinnedIds = const [],
    List<String> unpinnedOverrideIds = const [],
  }) : visibleGames = List<GamesTourModel>.unmodifiable(visibleGames),
       pinnedIds = List<String>.unmodifiable(pinnedIds),
       manualPinnedIds = List<String>.unmodifiable(manualPinnedIds),
       autoPinnedIds = List<String>.unmodifiable(autoPinnedIds),
       unpinnedOverrideIds = List<String>.unmodifiable(unpinnedOverrideIds);

  final String eventId;
  final String tourId;
  final List<GamesTourModel> visibleGames;
  final List<String> pinnedIds;
  final bool isGroupEvent;
  final bool isKnockoutTournament;
  final List<String> manualPinnedIds;
  final List<String> autoPinnedIds;
  final List<String> unpinnedOverrideIds;

  bool get hasGames => visibleGames.isNotEmpty;
}

bool areEquivalentForYouSnapshots(
  ForYouEventGamesSnapshot a,
  ForYouEventGamesSnapshot b,
) {
  return a.eventId == b.eventId &&
      a.tourId == b.tourId &&
      a.isGroupEvent == b.isGroupEvent &&
      a.isKnockoutTournament == b.isKnockoutTournament &&
      _stringListsEqual(a.pinnedIds, b.pinnedIds) &&
      _stringListsEqual(a.manualPinnedIds, b.manualPinnedIds) &&
      _stringListsEqual(a.autoPinnedIds, b.autoPinnedIds) &&
      _stringListsEqual(a.unpinnedOverrideIds, b.unpinnedOverrideIds) &&
      _gamesListsEqual(a.visibleGames, b.visibleGames);
}

bool _stringListsEqual(List<String> a, List<String> b) {
  if (identical(a, b)) {
    return true;
  }
  if (a.length != b.length) {
    return false;
  }
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) {
      return false;
    }
  }
  return true;
}

bool _gamesListsEqual(List<GamesTourModel> a, List<GamesTourModel> b) {
  if (identical(a, b)) {
    return true;
  }
  if (a.length != b.length) {
    return false;
  }
  for (var i = 0; i < a.length; i++) {
    if (!_gamesEqual(a[i], b[i])) {
      return false;
    }
  }
  return true;
}

bool _gamesEqual(GamesTourModel a, GamesTourModel b) {
  return a.gameId == b.gameId &&
      _playerCardsEqual(a.whitePlayer, b.whitePlayer) &&
      _playerCardsEqual(a.blackPlayer, b.blackPlayer) &&
      a.whiteTimeDisplay == b.whiteTimeDisplay &&
      a.blackTimeDisplay == b.blackTimeDisplay &&
      a.whiteClockCentiseconds == b.whiteClockCentiseconds &&
      a.blackClockCentiseconds == b.blackClockCentiseconds &&
      a.whiteClockSeconds == b.whiteClockSeconds &&
      a.blackClockSeconds == b.blackClockSeconds &&
      a.gameStatus == b.gameStatus &&
      a.fen == b.fen &&
      a.pgn == b.pgn &&
      a.lastMove == b.lastMove &&
      a.boardNr == b.boardNr &&
      a.roundId == b.roundId &&
      a.roundSlug == b.roundSlug &&
      a.tourId == b.tourId &&
      a.tourSlug == b.tourSlug &&
      a.lastMoveTime == b.lastMoveTime &&
      a.eco == b.eco &&
      a.openingName == b.openingName &&
      a.timeControl == b.timeControl &&
      a.isOnline == b.isOnline;
}

bool _playerCardsEqual(PlayerCard a, PlayerCard b) {
  return a.name == b.name &&
      a.federation == b.federation &&
      a.title == b.title &&
      a.rating == b.rating &&
      a.countryCode == b.countryCode &&
      a.fideId == b.fideId &&
      a.team == b.team &&
      a.gamebasePlayerId == b.gamebasePlayerId;
}

/// Builds a bounded RPC-backed preview while defensively enforcing the event
/// card's one-category contract. RPC order is preserved inside the selected
/// category so older rounds can backfill missing board slots.
ForYouEventGamesSnapshot buildForYouTopGamesSnapshot({
  required String eventId,
  required List<Games> games,
  required int maxGames,
}) {
  if (games.isEmpty || maxGames <= 0) {
    return ForYouEventGamesSnapshot(
      eventId: eventId,
      tourId: '',
      visibleGames: const [],
      pinnedIds: const [],
    );
  }

  final parsedGames = <({Games raw, GamesTourModel model})>[];
  final seenGameIds = <String>{};
  for (final game in games) {
    try {
      final model = GamesTourModel.fromGame(game);
      if (isEventBoardGameVisible(model) && seenGameIds.add(model.gameId)) {
        parsedGames.add((raw: game, model: model));
      }
    } catch (_) {
      // Match the Games tab's resilience to malformed or stale game rows.
    }
  }

  if (parsedGames.isEmpty) {
    return ForYouEventGamesSnapshot(
      eventId: eventId,
      tourId: '',
      visibleGames: const [],
      pinnedIds: const [],
    );
  }

  var selected = parsedGames.first;
  for (final candidate in parsedGames.skip(1)) {
    final selectedElo = selected.raw.avgElo;
    final candidateElo = candidate.raw.avgElo;
    if (candidateElo != null &&
        (selectedElo == null || candidateElo > selectedElo)) {
      selected = candidate;
    }
  }

  final selectedTourId = selected.model.tourId;
  final visibleGames = parsedGames
      .where((game) => game.model.tourId == selectedTourId)
      .map((game) => game.model)
      .take(maxGames)
      .toList(growable: false);

  return ForYouEventGamesSnapshot(
    eventId: eventId,
    tourId: selectedTourId,
    visibleGames: visibleGames,
    pinnedIds: const [],
  );
}

ForYouEventGamesSnapshot buildForYouEventGamesSnapshot({
  required String eventId,
  required Tour selectedTour,
  required List<Tour> eventTours,
  required List<Round> selectedTourRounds,
  required Map<String, List<Round>> roundsByTourId,
  required List<Games> selectedTourGames,
  required Map<String, List<Games>> gamesByTourId,
  required List<String> liveRoundIds,
  required List<String> pinnedIds,
  List<String> manualPinnedIds = const [],
  List<String> autoPinnedIds = const [],
  List<String> unpinnedOverrideIds = const [],
}) {
  final primaryGames = _mapGames(selectedTourGames);
  final actualLiveRoundIds = _actualLiveRoundIdsFromGameRows(selectedTourGames);
  final effectiveLiveRoundIds =
      actualLiveRoundIds.isNotEmpty ? actualLiveRoundIds : liveRoundIds;
  final isKnockoutTournament =
      _formatSuggestsKnockout(selectedTour.info.format) ||
      KnockoutMatchDetector.isKnockoutMatchFormat(primaryGames);
  final isGroupEvent =
      !isKnockoutTournament &&
      selectedTour.players.isNotEmpty &&
      selectedTour.players.every((player) => player.team != null);

  final sortedPrimaryGames = sortGameModelsForGamesTab(
    games: primaryGames,
    pinnedIds: pinnedIds,
  );

  final roundSortMeta = <String, _RoundSortMeta>{
    for (final round in selectedTourRounds)
      round.id: _RoundSortMeta.fromRound(round),
  };

  final baseRounds =
      selectedTourRounds
          .map(
            (round) => GamesAppBarModel.fromRound(round, effectiveLiveRoundIds),
          )
          .toList();

  final processedRounds = _buildProcessedRounds(
    selectedTour: selectedTour,
    eventTours: eventTours,
    baseRounds: baseRounds,
    roundsByTourId: roundsByTourId,
    gamesByTourId: gamesByTourId,
    liveRoundIds: effectiveLiveRoundIds,
    roundSortMeta: roundSortMeta,
    primaryGames: primaryGames,
    isKnockoutTournament: isKnockoutTournament,
  );

  final gamesByRound = _buildGamesByRound(
    selectedTour: selectedTour,
    processedRounds: processedRounds,
    selectedTourGames: selectedTourGames,
    selectedTourSortedGames: sortedPrimaryGames,
    gamesByTourId: gamesByTourId,
    isKnockoutTournament: isKnockoutTournament,
    pinnedIds: pinnedIds,
  );

  _sortRounds(processedRounds, roundSortMeta, gamesByRound);

  final visibleRounds = _visibleRounds(
    rounds: processedRounds,
    gamesByRound: gamesByRound,
    roundSortMeta: roundSortMeta,
  );

  final orderedVisibleGames =
      isGroupEvent
          ? _flattenGroupEventGames(
            visibleRounds: visibleRounds,
            orderedTourGames: sortedPrimaryGames,
          )
          : _flattenVisibleGames(
            visibleRounds: visibleRounds,
            gamesByRound: gamesByRound,
            isKnockoutTournament: isKnockoutTournament,
          );

  return ForYouEventGamesSnapshot(
    eventId: eventId,
    tourId: selectedTour.id,
    visibleGames: orderedVisibleGames,
    pinnedIds: pinnedIds,
    isGroupEvent: isGroupEvent,
    isKnockoutTournament: isKnockoutTournament,
    manualPinnedIds: manualPinnedIds,
    autoPinnedIds: autoPinnedIds,
    unpinnedOverrideIds: unpinnedOverrideIds,
  );
}

bool isKnockoutTour({required Tour tour, required List<Games> games}) {
  if (_formatSuggestsKnockout(tour.info.format)) {
    return true;
  }
  return KnockoutMatchDetector.isKnockoutMatchFormat(_mapGames(games));
}

List<GamesTourModel> sortGamesForGamesTab({
  required List<Games> games,
  required List<String> pinnedIds,
}) {
  if (games.isEmpty) {
    return const [];
  }

  final parsedGames = <GamesTourModel>[];
  for (final game in games) {
    try {
      parsedGames.add(GamesTourModel.fromGame(game));
    } catch (_) {
      // Ignore malformed game rows to match tournament detail resiliency.
    }
  }

  return sortGameModelsForGamesTab(games: parsedGames, pinnedIds: pinnedIds);
}

List<GamesTourModel> sortGameModelsForGamesTab({
  required List<GamesTourModel> games,
  required List<String> pinnedIds,
}) {
  if (games.isEmpty) {
    return const [];
  }

  final sortedGames = List<GamesTourModel>.from(games);
  sortedGames.sort((a, b) {
    final aPinned = pinnedIds.contains(a.gameId);
    final bPinned = pinnedIds.contains(b.gameId);
    if (aPinned && !bPinned) return -1;
    if (!aPinned && bPinned) return 1;

    return _compareGameModelsByDisplayOrder(a, b);
  });

  return sortedGames;
}

int _compareGameModelsByDisplayOrder(GamesTourModel a, GamesTourModel b) {
  final roundA = _extractRoundNumber(a.roundSlug);
  final roundB = _extractRoundNumber(b.roundSlug);
  if (roundA != roundB) {
    return roundB.compareTo(roundA);
  }

  final gameA = _extractGameNumber(a.roundSlug);
  final gameB = _extractGameNumber(b.roundSlug);
  if (gameA != gameB) {
    return gameB.compareTo(gameA);
  }

  final aBoard = a.boardNr;
  final bBoard = b.boardNr;
  if (aBoard != null && bBoard != null) {
    return aBoard.compareTo(bBoard);
  }
  if (aBoard != null) return -1;
  if (bBoard != null) return 1;
  return 0;
}

List<String> mergePinnedIds({
  required List<String> manualPins,
  required List<String> autoPins,
}) {
  final seen = <String>{};
  final merged = <String>[];

  for (final pin in manualPins) {
    if (seen.add(pin)) {
      merged.add(pin);
    }
  }

  for (final pin in autoPins) {
    if (seen.add(pin)) {
      merged.add(pin);
    }
  }

  return merged;
}

List<GamesTourModel> _mapGames(List<Games> games) {
  final models = <GamesTourModel>[];
  for (final game in games) {
    try {
      models.add(GamesTourModel.fromGame(game));
    } catch (_) {
      // Ignore invalid display rows.
    }
  }
  return models;
}

List<String> _actualLiveRoundIdsFromGameRows(List<Games> games) {
  final now = DateTime.now();
  final activityByRound = <String, DateTime?>{};

  for (final game in games) {
    if (!GameStatus.fromString(game.status).isOngoing) {
      continue;
    }

    if (game.lastMove == null || game.lastMove!.trim().isEmpty) {
      continue;
    }

    final activity = game.lastMoveTime;
    if (activity == null ||
        activity.isAfter(now.add(const Duration(minutes: 2))) ||
        now.difference(activity) > _kActualLiveGameActivityWindow) {
      continue;
    }

    final current = activityByRound[game.roundId];
    if (!activityByRound.containsKey(game.roundId) ||
        current == null ||
        activity.isAfter(current)) {
      activityByRound[game.roundId] = activity;
    }
  }

  final entries =
      activityByRound.entries.toList()..sort((a, b) {
        final aTime = a.value;
        final bTime = b.value;
        if (aTime == null && bTime == null) {
          return a.key.compareTo(b.key);
        }
        if (aTime == null) {
          return 1;
        }
        if (bTime == null) {
          return -1;
        }
        final timeCompare = bTime.compareTo(aTime);
        if (timeCompare != 0) {
          return timeCompare;
        }
        return a.key.compareTo(b.key);
      });

  return entries.map((entry) => entry.key).toList(growable: false);
}

bool _formatSuggestsKnockout(String? format) {
  if (format == null || format.isEmpty) return false;
  final lower = format.toLowerCase();
  return lower.contains('knockout') ||
      lower.contains('single-elimination') ||
      lower.contains('elimination');
}

List<GamesAppBarModel> _buildProcessedRounds({
  required Tour selectedTour,
  required List<Tour> eventTours,
  required List<GamesAppBarModel> baseRounds,
  required Map<String, List<Round>> roundsByTourId,
  required Map<String, List<Games>> gamesByTourId,
  required List<String> liveRoundIds,
  required Map<String, _RoundSortMeta> roundSortMeta,
  required List<GamesTourModel> primaryGames,
  required bool isKnockoutTournament,
}) {
  if (!isKnockoutTournament) {
    return baseRounds;
  }

  final relatedTours =
      eventTours
          .where(
            (tour) => tour.groupBroadcastId == selectedTour.groupBroadcastId,
          )
          .toList()
        ..sort((a, b) {
          final aDate = a.dates.isNotEmpty ? a.dates.first : DateTime(1970);
          final bDate = b.dates.isNotEmpty ? b.dates.first : DateTime(1970);
          return bDate.compareTo(aDate);
        });

  if (relatedTours.length > 1) {
    final stageModels = <GamesAppBarModel>[];

    for (final tour in relatedTours) {
      final tourRounds = roundsByTourId[tour.id] ?? const <Round>[];
      if (tourRounds.isEmpty) {
        continue;
      }

      final stageRoundModels =
          tourRounds
              .map((round) => GamesAppBarModel.fromRound(round, liveRoundIds))
              .toList();
      final tourGames = gamesByTourId[tour.id] ?? const <Games>[];
      final tourModels = _mapGames(tourGames);
      final stageIsKnockout =
          _formatSuggestsKnockout(tour.info.format) ||
          KnockoutMatchDetector.isKnockoutMatchFormat(tourModels);
      if (!stageIsKnockout) {
        continue;
      }

      // Same rule as the Games tab's sibling-tour stages
      // (knockoutStageSortTime): the latest round with games, never the
      // tour's last day or its creation.
      final tourGameRoundIds = {for (final game in tourGames) game.roundId};
      final stageStartsAt =
          knockoutStageSortTime([
            for (final round in stageRoundModels)
              (
                startsAt: round.startsAt,
                hasGames: tourGameRoundIds.contains(round.id),
              ),
          ]) ??
          (tour.dates.isEmpty ? null : tour.dates.first);
      final stageName =
          tour.name.contains('|')
              ? tour.name.split('|').last.trim()
              : tour.name;
      final stageId = '$kKnockoutStagePrefix-${tour.id}';

      roundSortMeta[stageId] = _RoundSortMeta(
        slug: tour.slug,
        createdAt: tour.createdAt,
        startsAt: stageStartsAt,
        roundNumber: _parseRoundNumber(stageName),
        gameNumber: null,
      );

      stageModels.add(
        GamesAppBarModel(
          id: stageId,
          name: stageName,
          startsAt: stageStartsAt,
          roundStatus: _aggregateStageStatus(stageRoundModels),
        ),
      );
    }

    if (stageModels.isNotEmpty) {
      return stageModels;
    }
  }

  final stageGamesMap = <String, List<GamesAppBarModel>>{};
  for (final game in primaryGames) {
    final slug = game.roundSlug?.trim();
    if (slug == null || slug.isEmpty) {
      continue;
    }

    final matchingRound =
        baseRounds.where((round) => round.id == game.roundId).firstOrNull;
    if (matchingRound == null) {
      continue;
    }
    // The round name decides, through the bracket's resolver: "Round 1 |
    // Eşitlik Bozma Maçları" is Round 1, never "Round 1-esitlik-bozma-maclar"
    // read off its slug. The slug only names a round the resolver cannot.
    final stagePart = slug.contains('--') ? slug.split('--').first : slug;
    final stageName =
        resolveLogicalKnockoutStage(matchingRound.name, slug)?.label ??
        _formatStageName(stagePart);
    stageGamesMap.putIfAbsent(stageName, () => []).add(matchingRound);
  }

  if (stageGamesMap.length > 1) {
    final stageModels = <GamesAppBarModel>[];

    for (final entry in stageGamesMap.entries) {
      final stageRounds = entry.value.toSet().toList();
      final stageStartsAt = stageRounds
          .map((round) => round.startsAt)
          .whereType<DateTime>()
          .fold<DateTime?>(null, (latest, value) {
            if (latest == null || value.isAfter(latest)) {
              return value;
            }
            return latest;
          });
      final stageCreatedAt =
          stageRounds
              .map((round) => roundSortMeta[round.id]?.createdAt)
              .whereType<DateTime>()
              .fold<DateTime?>(null, (latest, value) {
                if (latest == null || value.isAfter(latest)) {
                  return value;
                }
                return latest;
              }) ??
          selectedTour.createdAt;
      final stageId =
          '$kKnockoutStagePrefix-${selectedTour.id}-${entry.key.toLowerCase().replaceAll(' ', '-')}';

      roundSortMeta[stageId] = _RoundSortMeta(
        slug: entry.key.toLowerCase().replaceAll(' ', '-'),
        createdAt: stageCreatedAt,
        startsAt: stageStartsAt,
        roundNumber: _parseRoundNumber(entry.key),
        gameNumber: null,
      );

      stageModels.add(
        GamesAppBarModel(
          id: stageId,
          name: entry.key,
          startsAt: stageStartsAt,
          roundStatus: _aggregateStageStatus(stageRounds),
          sourceRoundIds: [for (final round in stageRounds) round.id],
        ),
      );
    }

    return stageModels;
  }

  final logicalRoundId = '$kKnockoutStagePrefix-${selectedTour.id}';
  final logicalRoundName =
      selectedTour.name.contains('|')
          ? selectedTour.name.split('|').last.trim()
          : selectedTour.name;
  final logicalStartsAt = _resolveStageStartDate(
    tour: selectedTour,
    stageRoundModels: baseRounds,
  );

  roundSortMeta[logicalRoundId] = _RoundSortMeta(
    slug: baseRounds.firstOrNull?.name.toLowerCase().replaceAll(' ', '-') ?? '',
    createdAt: selectedTour.createdAt,
    startsAt: logicalStartsAt,
    roundNumber: _parseRoundNumber(logicalRoundName),
    gameNumber: null,
  );

  return [
    GamesAppBarModel(
      id: logicalRoundId,
      name: logicalRoundName,
      startsAt: logicalStartsAt,
      roundStatus: _aggregateStageStatus(baseRounds),
    ),
  ];
}

Map<String, List<GamesTourModel>> _buildGamesByRound({
  required Tour selectedTour,
  required List<GamesAppBarModel> processedRounds,
  required List<Games> selectedTourGames,
  required List<GamesTourModel> selectedTourSortedGames,
  required Map<String, List<Games>> gamesByTourId,
  required bool isKnockoutTournament,
  required List<String> pinnedIds,
}) {
  if (!isKnockoutTournament) {
    final result = <String, List<GamesTourModel>>{};
    for (final round in processedRounds) {
      result[round.id] = selectedTourSortedGames
          .where((game) => game.roundId == round.id)
          .toList(growable: false);
    }
    return result;
  }

  final result = <String, List<GamesTourModel>>{
    for (final round in processedRounds) round.id: <GamesTourModel>[],
  };
  final hasSyntheticStages = processedRounds.any(
    (round) => round.id.startsWith('$kKnockoutStagePrefix-'),
  );
  final isRoundSlugDerivedStages =
      hasSyntheticStages &&
      processedRounds.any(
        (round) =>
            round.id.startsWith('$kKnockoutStagePrefix-${selectedTour.id}-'),
      );

  if (hasSyntheticStages && !isRoundSlugDerivedStages) {
    for (final round in processedRounds) {
      final stageTourId = round.id.replaceFirst('$kKnockoutStagePrefix-', '');
      final stageGames = _mapGames(
        gamesByTourId[stageTourId] ?? const <Games>[],
      );
      result[round.id] = _pinOnlySort(stageGames, pinnedIds);
    }
    return result;
  }

  if (isRoundSlugDerivedStages) {
    // A stage row lists the source rounds it holds; a game joins the row
    // that holds its round. Rows from before sourceRoundIds keep the slug
    // match below.
    final stageIdByRoundId = <String, String>{
      for (final round in processedRounds)
        for (final roundId in round.sourceRoundIds) roundId: round.id,
    };
    for (final game in selectedTourSortedGames) {
      final stageId = stageIdByRoundId[game.roundId];
      if (stageId != null) {
        result[stageId]!.add(game);
        continue;
      }
      final gameSlug = (game.roundSlug ?? '').trim().toLowerCase();
      if (gameSlug.isEmpty) {
        continue;
      }

      final stagePart = (gameSlug.contains('--')
              ? gameSlug.split('--').first
              : gameSlug)
          .replaceAll(' ', '-');

      for (final round in processedRounds) {
        if (!round.id.startsWith('$kKnockoutStagePrefix-')) {
          continue;
        }

        final roundStagePart = round.id.split('-').skip(3).join('-');
        if (roundStagePart == stagePart) {
          result[round.id]!.add(game);
          break;
        }
      }
    }
    return result;
  }

  final selectedStageId = '$kKnockoutStagePrefix-${selectedTour.id}';
  result[selectedStageId] = _pinOnlySort(selectedTourSortedGames, pinnedIds);
  return result;
}

List<GamesAppBarModel> _visibleRounds({
  required List<GamesAppBarModel> rounds,
  required Map<String, List<GamesTourModel>> gamesByRound,
  required Map<String, _RoundSortMeta> roundSortMeta,
}) {
  final isMultiStageKnockout = rounds.any(
    (round) => round.id.startsWith('$kKnockoutStagePrefix-'),
  );

  final isPreConfigured = rounds.every(
    (round) => _hasConfiguredStartTime(round, roundSortMeta),
  );
  final hasLiveOrOngoing = rounds.any(
    (candidate) =>
        candidate.roundStatus == RoundStatus.live ||
        candidate.roundStatus == RoundStatus.ongoing,
  );
  final hasCompleted = rounds.any(
    (candidate) => candidate.roundStatus == RoundStatus.completed,
  );
  final allAreUpcoming = rounds.every(
    (candidate) =>
        candidate.roundStatus == RoundStatus.upcoming ||
        (gamesByRound[candidate.id]?.isEmpty ?? true),
  );

  final visibleRounds = <GamesAppBarModel>[];
  for (final round in rounds) {
    final roundGames = gamesByRound[round.id] ?? const <GamesTourModel>[];
    if (roundGames.isEmpty) {
      continue;
    }

    if (isMultiStageKnockout) {
      visibleRounds.add(round);
      continue;
    }

    if (isPreConfigured) {
      visibleRounds.add(round);
      continue;
    }

    if (allAreUpcoming) {
      visibleRounds.add(round);
      continue;
    }

    if (hasLiveOrOngoing) {
      if (round.roundStatus != RoundStatus.upcoming) {
        visibleRounds.add(round);
      }
      continue;
    }

    if (hasCompleted && round.roundStatus == RoundStatus.upcoming) {
      final upcomingRounds =
          rounds
              .where(
                (candidate) =>
                    candidate.roundStatus == RoundStatus.upcoming &&
                    (gamesByRound[candidate.id]?.isNotEmpty ?? false),
              )
              .toList()
            ..sort((a, b) => _compareByStart(a, b, true, roundSortMeta));

      if (upcomingRounds.isNotEmpty && upcomingRounds.first.id == round.id) {
        visibleRounds.add(round);
      }
      continue;
    }

    if (round.roundStatus != RoundStatus.upcoming) {
      visibleRounds.add(round);
    }
  }

  return visibleRounds;
}

List<GamesTourModel> _flattenVisibleGames({
  required List<GamesAppBarModel> visibleRounds,
  required Map<String, List<GamesTourModel>> gamesByRound,
  required bool isKnockoutTournament,
}) {
  final orderedGames = <GamesTourModel>[];

  for (final round in visibleRounds) {
    final roundGames = gamesByRound[round.id] ?? const <GamesTourModel>[];
    if (roundGames.isEmpty) {
      continue;
    }

    final isKnockoutRound =
        isKnockoutTournament &&
        (round.id.startsWith('$kKnockoutStagePrefix-') ||
            round.id.toLowerCase().startsWith('knockout-round-'));

    if (!isKnockoutRound) {
      orderedGames.addAll(roundGames);
      continue;
    }

    final matches = KnockoutMatchDetector.groupByMatches(roundGames);
    for (final matchGames in matches.values) {
      orderedGames.addAll(matchGames);
    }
  }

  return orderedGames;
}

List<GamesTourModel> _flattenGroupEventGames({
  required List<GamesAppBarModel> visibleRounds,
  required List<GamesTourModel> orderedTourGames,
}) {
  final flattened = <GamesTourModel>[];

  for (final round in visibleRounds) {
    final grouped = _groupEventGames(round.id, orderedTourGames);
    for (final games in grouped.values) {
      flattened.addAll(games);
    }
  }

  return flattened;
}

Map<String, List<GamesTourModel>> _groupEventGames(
  String roundId,
  List<GamesTourModel> games,
) {
  final grouped = <String, List<GamesTourModel>>{};
  final roundGames = games
      .where((game) => game.roundId == roundId)
      .toList(growable: false);

  for (final game in roundGames) {
    final whiteTeam =
        (game.whitePlayer.team?.isNotEmpty ?? false)
            ? game.whitePlayer.team!
            : game.whitePlayer.countryCode;
    final blackTeam =
        (game.blackPlayer.team?.isNotEmpty ?? false)
            ? game.blackPlayer.team!
            : game.blackPlayer.countryCode;
    final matchupKey = _canonicalMatchupKey(whiteTeam, blackTeam);
    grouped.putIfAbsent(matchupKey, () => <GamesTourModel>[]).add(game);
  }

  return grouped;
}

String _canonicalMatchupKey(String firstTeam, String secondTeam) {
  final normalizedFirst = firstTeam.trim().toLowerCase();
  final normalizedSecond = secondTeam.trim().toLowerCase();

  if (normalizedFirst.compareTo(normalizedSecond) <= 0) {
    return '$normalizedFirst\u0000$normalizedSecond';
  }

  return '$normalizedSecond\u0000$normalizedFirst';
}

List<GamesTourModel> _pinOnlySort(
  List<GamesTourModel> games,
  List<String> pinnedIds,
) {
  if (games.isEmpty || pinnedIds.isEmpty) {
    return games;
  }

  final sorted = List<GamesTourModel>.from(games);
  sorted.sort((a, b) {
    final aPinned = pinnedIds.contains(a.gameId);
    final bPinned = pinnedIds.contains(b.gameId);
    if (aPinned && !bPinned) return -1;
    if (!aPinned && bPinned) return 1;
    return _compareGameModelsByDisplayOrder(a, b);
  });
  return sorted;
}

RoundStatus _aggregateStageStatus(List<GamesAppBarModel> rounds) {
  if (rounds.any((round) => round.roundStatus == RoundStatus.live)) {
    return RoundStatus.live;
  }
  if (rounds.any((round) => round.roundStatus == RoundStatus.ongoing)) {
    return RoundStatus.ongoing;
  }
  if (rounds.every((round) => round.roundStatus == RoundStatus.completed)) {
    return RoundStatus.completed;
  }
  if (rounds.every((round) => round.roundStatus == RoundStatus.upcoming)) {
    return RoundStatus.upcoming;
  }
  return RoundStatus.ongoing;
}

DateTime? _resolveStageStartDate({
  required Tour tour,
  required List<GamesAppBarModel> stageRoundModels,
}) {
  final candidates = <DateTime>[...tour.dates, tour.createdAt];
  for (final round in stageRoundModels) {
    if (round.startsAt != null) {
      candidates.add(round.startsAt!);
    }
  }

  if (candidates.isEmpty) {
    return null;
  }

  return candidates.reduce(
    (latest, date) => date.isAfter(latest) ? date : latest,
  );
}

void _sortRounds(
  List<GamesAppBarModel> rounds,
  Map<String, _RoundSortMeta> roundSortMeta,
  Map<String, List<GamesTourModel>> gamesByRound,
) {
  final effectiveDates = <String, DateTime?>{
    for (final round in rounds)
      round.id: matchPlayEffectiveRoundTime(
        scheduledStartsAt: _roundEventDateTime(round, roundSortMeta),
        games: gamesByRound[round.id] ?? const <GamesTourModel>[],
        factsOf: matchPlayFactsOfTourModel,
        identityOf: matchPlayIdentityOfTourModel,
      ),
  };
  // Only a round with boards can be pinned as the next round.
  final ordered = sortRoundsForDisplay(
    rounds,
    resolveDate: (round) => effectiveDates[round.id],
    hasGames: (round) => gamesByRound[round.id]?.isNotEmpty ?? false,
  );
  rounds
    ..clear()
    ..addAll(ordered);
}

bool _hasConfiguredStartTime(
  GamesAppBarModel round,
  Map<String, _RoundSortMeta> roundSortMeta,
) {
  final meta = roundSortMeta[round.id];
  return meta?.startsAt != null || round.startsAt != null;
}

int _compareByStart(
  GamesAppBarModel a,
  GamesAppBarModel b,
  bool ascending,
  Map<String, _RoundSortMeta> roundSortMeta,
) {
  final aStart = _roundEventDateTime(a, roundSortMeta);
  final bStart = _roundEventDateTime(b, roundSortMeta);

  int compare;
  if (aStart == null && bStart == null) {
    compare = a.name.compareTo(b.name);
  } else if (aStart == null) {
    compare = 1;
  } else if (bStart == null) {
    compare = -1;
  } else {
    compare = aStart.compareTo(bStart);
    if (compare == 0) {
      compare = a.name.compareTo(b.name);
    }
  }

  return ascending ? compare : -compare;
}

DateTime? _roundEventDateTime(
  GamesAppBarModel round,
  Map<String, _RoundSortMeta> roundSortMeta,
) {
  final meta = roundSortMeta[round.id];
  return meta?.startsAt ?? round.startsAt ?? meta?.createdAt;
}

String _formatStageName(String stagePart) {
  final lower = stagePart.toLowerCase().trim();

  // Only a whole "round-N" is a round number; anything after it is a leg
  // name, title-cased below instead of glued to the number.
  final roundNumber = RegExp(r'^round-(\d+)$').firstMatch(lower);
  if (roundNumber != null) {
    return 'Round ${roundNumber.group(1)}';
  }
  if (lower == 'quarterfinals' || lower == 'quarterfinal') {
    return 'Quarterfinals';
  }
  if (lower == 'semifinals' || lower == 'semifinal') {
    return 'Semifinals';
  }
  if (lower == 'finals' || lower == 'final') {
    return 'Finals';
  }

  return stagePart
      .split(RegExp(r'[-_\s]'))
      .where((value) => value.isNotEmpty)
      .map((value) => value[0].toUpperCase() + value.substring(1))
      .join(' ');
}

int _extractRoundNumber(String? roundSlug) {
  return _parseRoundNumber(roundSlug) ?? 0;
}

int _extractGameNumber(String? roundSlug) {
  return _parseGameNumber(roundSlug) ?? 0;
}

int? _parseRoundNumber(String? value) {
  if (value == null || value.isEmpty) return null;

  final lower = value.toLowerCase();
  if (lower.contains('final') &&
      !lower.contains('semifinal') &&
      !lower.contains('quarterfinal')) {
    return 300;
  }
  if (lower.contains('semifinal')) {
    return 200;
  }
  if (lower.contains('quarterfinal')) {
    return 100;
  }

  final match =
      RegExp(r'round[\s_\-:]*?(\d+)', caseSensitive: false).firstMatch(value) ??
      RegExp(r'\b(\d{1,3})\b').firstMatch(value);
  return match == null ? null : int.tryParse(match.group(1)!);
}

int? _parseGameNumber(String? value) {
  if (value == null || value.isEmpty) return null;
  final match = RegExp(
    r'(?:game|board|match)[\s_\-:]*?(\d+)',
    caseSensitive: false,
  ).firstMatch(value);
  return match == null ? null : int.tryParse(match.group(1)!);
}

class _RoundSortMeta {
  const _RoundSortMeta({
    required this.slug,
    required this.createdAt,
    required this.startsAt,
    required this.roundNumber,
    required this.gameNumber,
  });

  final String slug;
  final DateTime createdAt;
  final DateTime? startsAt;
  final int? roundNumber;
  final int? gameNumber;

  factory _RoundSortMeta.fromRound(Round round) {
    return _RoundSortMeta(
      slug: round.slug,
      createdAt: round.createdAt,
      startsAt: round.startsAt,
      roundNumber:
          _parseRoundNumber(round.name) ?? _parseRoundNumber(round.slug),
      gameNumber: _parseGameNumber(round.name) ?? _parseGameNumber(round.slug),
    );
  }
}

/// Whether a board row is an actual in-progress game with recent activity.
bool isFreshLiveGame({
  required bool isOngoing,
  required DateTime? lastMoveTime,
  String? lastMove,
  DateTime? now,
  Duration staleAfter = liveIndicatorStaleAfter,
}) {
  if (!isOngoing) return false;
  if (lastMove != null && lastMove.trim().isEmpty) return false;
  if (lastMoveTime == null) return false;

  final effectiveNow = now ?? DateTime.now();
  if (lastMoveTime.isAfter(effectiveNow.add(const Duration(minutes: 2)))) {
    return false;
  }
  return !effectiveNow.isAfter(lastMoveTime.add(staleAfter));
}

/// Event IDs whose cached For You top-game preview currently shows a fresh
/// in-progress board.
Set<String> liveEventIdsFromForYouSnapshots(
  Map<String, ForYouEventGamesSnapshot> snapshots, {
  DateTime? now,
}) {
  final ids = <String>{};
  snapshots.forEach((eventId, snapshot) {
    if (snapshot.visibleGames.any(
      (game) => isFreshLiveGame(
        isOngoing: game.gameStatus.isOngoing,
        lastMoveTime: game.lastMoveTime,
        lastMove: game.lastMove,
        now: now,
      ),
    )) {
      ids.add(eventId);
    }
  });
  return ids;
}

/// What one live-board check saw for one For You event: the ids of the boards
/// in any of its tours that are in play right now.
typedef ForYouEventLiveBoards = ({String eventId, Set<String> liveGameIds});

/// The For You events whose row must be fetched again because the boards in
/// play changed under it.
///
/// A row is one round of one tour, chosen by `get_for_you_top_games`. A
/// match-play stage (Speed Chess Championship, a knockout with one round per
/// stage) or an arena keeps several matches in one event, so a new match can
/// start while the row still shows a finished one, and nothing else tells
/// the feed: the event was already live and its round already in the live
/// set. An event needs a new pick when its row shows fewer of the boards in
/// play than it has room for (none of Caruana–Sindarov while it shows the
/// finished Lazavik–Praggnanandhaa), or when a board it shows as in play is
/// no longer in play.
///
/// [lastRequested] holds, per event, the live set a fetch was last asked for.
/// An event is asked for once per live set, so a server that still answers
/// with the same row is not asked again every check; the next start or
/// finish asks again.
Set<String> forYouEventsNeedingLiveRepick({
  required Iterable<ForYouEventLiveBoards> liveBoards,
  required Map<String, ForYouEventGamesSnapshot> snapshots,
  required Map<String, String> lastRequested,
  required int maxGames,
}) {
  final needed = <String>{};
  if (maxGames <= 0) return needed;
  for (final entry in liveBoards) {
    final snapshot = snapshots[entry.eventId];
    // An event with no row yet is loaded by the feed itself.
    if (snapshot == null) continue;
    final live = entry.liveGameIds;
    final shown = snapshot.visibleGames.take(maxGames);
    var shownLive = 0;
    var shownFinishedElsewhere = false;
    for (final game in shown) {
      if (live.contains(game.gameId)) {
        shownLive++;
      } else if (game.gameStatus == GameStatus.ongoing) {
        shownFinishedElsewhere = true;
      }
    }
    final room = live.length < maxGames ? live.length : maxGames;
    if (shownLive >= room && !shownFinishedElsewhere) continue;
    final signature = forYouLiveBoardsSignature(live);
    if (lastRequested[entry.eventId] == signature) continue;
    needed.add(entry.eventId);
  }
  return needed;
}

/// Order-free key of one event's boards in play.
String forYouLiveBoardsSignature(Iterable<String> liveGameIds) {
  final ids = liveGameIds.toList()..sort();
  return ids.join('|');
}
