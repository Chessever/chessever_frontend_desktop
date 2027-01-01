import 'package:chessever/repository/supabase/game/games.dart';
import 'package:chessever/repository/supabase/round/round.dart';
import 'package:chessever/repository/supabase/round/round_repository.dart';
import 'package:chessever/repository/supabase/tour/tour.dart';
import 'package:chessever/screens/group_event/model/tour_detail_view_model.dart';
import 'package:chessever/screens/standings/official_team_standings.dart';
import 'package:chessever/screens/standings/player_standing_model.dart';
import 'package:chessever/screens/tour_detail/bracket/utils/knockout_stage_parser.dart';
import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever/screens/tour_detail/games_tour/providers/games_tour_provider.dart';
import 'package:chessever/screens/tour_detail/games_tour/utils/knockout_match_detector.dart';
import 'package:chessever/screens/tour_detail/provider/tour_detail_screen_provider.dart';
import 'package:chessever/screens/tour_detail/provider/tour_selection_logic.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

const String kKnockoutStagePrefix = 'knockout-stage';

class KnockoutTournamentState {
  final bool isKnockout;

  /// True when this tour is a team event (`N-team` format or every player
  /// teamed and not an explicit `N-player` knockout). Drives the 4-tab layout.
  final bool isTeamEvent;
  final bool isDetectionPending;
  final String? stageName;
  final List<GamesTourModel> allGames;

  const KnockoutTournamentState({
    required this.isKnockout,
    required this.isTeamEvent,
    this.isDetectionPending = false,
    required this.stageName,
    required this.allGames,
  });

  const KnockoutTournamentState.empty()
    : isKnockout = false,
      isTeamEvent = false,
      isDetectionPending = false,
      stageName = null,
      allGames = const <GamesTourModel>[];
}

final knockoutTournamentStateProvider = Provider.autoDispose.family<
  KnockoutTournamentState,
  String?
>((ref, tourId) {
  if (tourId == null || tourId.isEmpty) {
    return const KnockoutTournamentState.empty();
  }

  final tourDetailAsync = ref.watch(tourDetailScreenProvider);
  final tourDetail = tourDetailAsync.valueOrNull;
  final Tour? tourMetadata = _findTourById(tourDetail, tourId);
  final formatString = tourMetadata?.info.format;
  final metadataRequest = resolveKnockoutRoundMetadataRequest(
    tourDetail: tourDetail,
    tourId: tourId,
  );
  final tourName = metadataRequest.tourName;
  final gamesAsync = ref.watch(gamesTourProvider(tourId));
  final roundEvidenceAsync = ref.watch(
    knockoutRoundMetadataEvidenceProvider(metadataRequest),
  );
  final hasExplicitNonKnockoutFormat = formatRulesOutKnockout(formatString);
  final hasTourNameStageEvidence = hasTrustworthyKnockoutStageMetadata(
    rounds: const <Round>[],
    tourName: tourName,
  );
  final hasRoundMetadataEvidence =
      !hasExplicitNonKnockoutFormat &&
      (hasTourNameStageEvidence || (roundEvidenceAsync.valueOrNull ?? false));

  final rawGames = gamesAsync.valueOrNull ?? const <Games>[];

  final models = <GamesTourModel>[];
  for (final game in rawGames) {
    try {
      models.add(GamesTourModel.fromGame(game));
    } catch (_) {
      // Ignore games that fail to parse into display models
    }
  }

  // Team brackets must never use the player-knockout view: grouping their
  // many boards by player pairing would destroy the team-vs-team structure.
  // Prefer Lichess's teamTable signal, then preserve the phone heuristics for
  // older rows that predate that field.
  final teamPlayers =
      (tourMetadata?.players.isNotEmpty ?? false)
          ? tourMetadata!.players
          : (tourDetail?.aboutTourModel.players ?? const <TournamentPlayer>[]);
  final lowerFormat = (formatString ?? '').toLowerCase();
  final formatSaysTeam = lowerFormat.contains('team');
  final formatSaysPlayer = lowerFormat.contains('player');
  final allPlayersHaveTeam =
      teamPlayers.isNotEmpty && teamPlayers.every((p) => p.team != null);
  final isTeamEvent = resolveTeamEventClassification(
    teamTable: tourMetadata?.info.teamTable,
    formatSaysTeam: formatSaysTeam,
    formatSaysPlayer: formatSaysPlayer,
    allPlayersHaveTeam: allPlayersHaveTeam,
    gamesOnlyPairTeammates: gamesOnlyPairTeammates(models),
    hasOfficialTeamTable:
        buildOfficialTeamStandings(
          info: tourMetadata?.info,
          players: const <PlayerStandingModel>[],
        ) !=
        null,
  );

  // Check format first, then trustworthy stage metadata, then game structure.
  final explicitKnockout = !isTeamEvent && formatSupportsKnockout(formatString);
  final inferredKnockout =
      !isTeamEvent &&
      !explicitKnockout &&
      !hasExplicitNonKnockoutFormat &&
      !hasRoundMetadataEvidence &&
      models.isNotEmpty &&
      KnockoutMatchDetector.isKnockoutMatchFormat(models);
  final isKnockout = isIndividualKnockoutFromEvidence(
    isTeamEvent: isTeamEvent,
    explicitFormat: explicitKnockout,
    explicitNonKnockoutFormat: hasExplicitNonKnockoutFormat,
    roundMetadata: hasRoundMetadataEvidence,
    inferredFromGames: inferredKnockout,
  );
  final metadataDetectionIsLoading =
      !hasTourNameStageEvidence && roundEvidenceAsync.isLoading;
  final gamesDetectionIsLoading = !gamesAsync.hasValue && !gamesAsync.hasError;
  // A team verdict reached before the games load can still be overturned by
  // them ([gamesOnlyPairTeammates]: a Combined section flagged teamTable).
  // Keep it pending until then so the layout tracker, which never demotes a
  // remembered team layout, does not lock it in.
  final isDetectionPending =
      (isTeamEvent && gamesDetectionIsLoading) ||
      (!isTeamEvent &&
          !hasExplicitNonKnockoutFormat &&
          !isKnockout &&
          (metadataDetectionIsLoading || gamesDetectionIsLoading));

  if (models.isEmpty && !isKnockout) {
    return KnockoutTournamentState(
      isKnockout: false,
      isTeamEvent: isTeamEvent,
      isDetectionPending: isDetectionPending,
      stageName: null,
      allGames: models,
    );
  }

  if (!isKnockout) {
    return KnockoutTournamentState(
      isKnockout: false,
      isTeamEvent: isTeamEvent,
      isDetectionPending: isDetectionPending,
      stageName: null,
      allGames: models,
    );
  }

  final stageName = _resolveStageName(
    tourName: tourName,
    formatString: formatString,
  );

  return KnockoutTournamentState(
    isKnockout: true,
    isTeamEvent: false,
    isDetectionPending: false,
    stageName: stageName,
    allGames: models,
  );
});

/// Prefer Lichess's explicit `tour.teamTable` signal. The older heuristics are
/// retained only for rows ingested before the data hub preserved that field.
///
/// Every signal yields to the games themselves, the same rule as mobile's
/// `resolveIsTeamEvent`: a tour whose team-tagged boards never pair two
/// DIFFERENT teams ([gamesOnlyPairTeammates]) is not a team event. Lichess
/// publishes Total Chess "Group Stage | Combined" with teamTable=true, a
/// "(team)" format and every player tagged with their own group, so each
/// board reads "Group A vs Group A".
bool resolveTeamEventClassification({
  required bool? teamTable,
  required bool formatSaysTeam,
  required bool formatSaysPlayer,
  required bool allPlayersHaveTeam,
  bool hasOfficialTeamTable = false,
  bool gamesOnlyPairTeammates = false,
}) =>
    !gamesOnlyPairTeammates &&
    // A validated organizer team table is proof on its own: the 2026 Russian
    // Rapid Teams feeds carry no teamTable flag, a "9-round Swiss" format and
    // no team labels, yet the event is a team one.
    (hasOfficialTeamTable ||
        (teamTable ??
            (formatSaysTeam || (!formatSaysPlayer && allPlayersHaveTeam))));

/// True when at least two boards carry a team tag on both sides and every one
/// of them pairs two players of the SAME team: a tour that groups players
/// ("Group A") rather than one where teams meet. One board between two
/// different teams clears it, as do games without tags (team events whose
/// roster labels never reach the games, such as the official-table Russian
/// Rapid Teams feeds). Mirrors mobile's `gamesOnlyPairTeammates`.
bool gamesOnlyPairTeammates(List<GamesTourModel> games) {
  var teammateBoards = 0;
  for (final g in games) {
    final wTeam = g.whitePlayer.team?.trim();
    final bTeam = g.blackPlayer.team?.trim();
    if (wTeam == null || wTeam.isEmpty || bTeam == null || bTeam.isEmpty) {
      continue;
    }
    if (wTeam != bTeam) return false;
    teammateBoards++;
  }
  return teammateBoards >= 2;
}

typedef KnockoutRoundMetadataRequest = ({String tourId, String tourName});

KnockoutRoundMetadataRequest resolveKnockoutRoundMetadataRequest({
  required TourDetailViewModel? tourDetail,
  required String tourId,
}) => (
  tourId: tourId,
  tourName:
      _findTourById(tourDetail, tourId)?.name ??
      tourDetail?.aboutTourModel.name ??
      '',
);

final knockoutRoundMetadataEvidenceProvider = FutureProvider.autoDispose
    .family<bool, KnockoutRoundMetadataRequest>((ref, request) async {
      // Reuse the opening list only alongside an existing games loader.
      // Standalone checks and invalidations must still see newly added stages.
      final games = gamesTourProvider(request.tourId);
      final rounds =
          await (!ref.state.isRefreshing &&
                  !ref.state.isReloading &&
                  ref.exists(games)
              ? ref.read(games.notifier).initialRounds
              : ref
                  .watch(roundRepositoryProvider)
                  .getRoundsByTourId(request.tourId));
      return hasTrustworthyKnockoutStageMetadata(
        rounds: rounds,
        tourName: request.tourName,
      );
    });

bool isIndividualKnockoutFromEvidence({
  required bool isTeamEvent,
  required bool explicitFormat,
  bool explicitNonKnockoutFormat = false,
  required bool roundMetadata,
  required bool inferredFromGames,
}) =>
    !isTeamEvent &&
    !explicitNonKnockoutFormat &&
    (explicitFormat || roundMetadata || inferredFromGames);

/// Conservative evidence that a feed is an elimination event before enough
/// games exist for repeated-matchup detection.
///
/// Plain `Round 3` metadata is intentionally insufficient because Swiss and
/// round-robin feeds use it too. Decimal/tiebreak legs, named elimination
/// stages, stage-bearing slugs, and stage-scoped tour names are trustworthy.
bool hasTrustworthyKnockoutStageMetadata({
  required Iterable<Round> rounds,
  required String tourName,
}) {
  final tourDescriptor = parseKnockoutTourStageDescriptor(tourName);
  final tourHasStage = tourDescriptor.stage != null;
  if (tourHasStage &&
      (tourName.contains('|') || _containsNamedEliminationStage(tourName))) {
    return true;
  }

  for (final round in rounds) {
    final name = round.name.trim();
    final slug = round.slug.trim().toLowerCase();
    final resolved = resolveLogicalKnockoutStage(
      name,
      slug,
      tourName: tourName,
    );
    if (resolved == null) continue;

    if (RegExp(r'^round\s+\d+[._]\d+', caseSensitive: false).hasMatch(name) ||
        RegExp(
          r'\b(?:tie[ -]?breaks?|rapid|blitz|armageddon)\b',
          caseSensitive: false,
        ).hasMatch(name) ||
        _containsNamedEliminationStage(name) ||
        slug.contains('--') ||
        slug.startsWith('stage-') ||
        (tourHasStage && _isGenericKnockoutLeg(name, slug))) {
      return true;
    }
  }

  return false;
}

bool _containsNamedEliminationStage(String value) => RegExp(
  r'\b(?:round\s+of\s+\d+|last\s+\d+|quarter[ -]?finals?|semi[ -]?finals?|finals?|third[ -]?place|bronze)\b',
  caseSensitive: false,
).hasMatch(value);

bool _isGenericKnockoutLeg(String name, String slug) {
  final normalizedName = name.trim().toLowerCase();
  final normalizedSlug = slug.replaceAll('_', '-');
  return RegExp(
        r'^(?:game|leg|tie[ -]?breaks?|rapid|blitz|armageddon)\b',
        caseSensitive: false,
      ).hasMatch(normalizedName) ||
      RegExp(
        r'^(?:game|leg|tie-?breaks?|rapid|blitz|armageddon)(?:-|$)',
      ).hasMatch(normalizedSlug);
}

/// True when the current tour is a team event.
final isTeamEventProvider = Provider.autoDispose.family<bool, String?>((
  ref,
  tourId,
) {
  if (tourId == null || tourId.isEmpty) return false;
  return ref.watch(knockoutTournamentStateProvider(tourId)).isTeamEvent;
});

Tour? _findTourById(TourDetailViewModel? viewModel, String tourId) {
  if (viewModel == null) return null;
  for (final TourModel tourModel in viewModel.tours) {
    if (tourModel.tour.id == tourId) {
      return tourModel.tour;
    }
  }
  return null;
}

/// The round picker and pinning must agree on stages without starting a
/// games download to classify every other tour in the broadcast.
bool shouldIncludeNamedKnockoutStageTour(Tour tour, {bool? detectedTeamEvent}) {
  final format = tour.info.format;
  final lowerFormat = (format ?? '').toLowerCase();
  final isTeam =
      detectedTeamEvent ??
      resolveTeamEventClassification(
        teamTable: tour.info.teamTable,
        formatSaysTeam: lowerFormat.contains('team'),
        formatSaysPlayer: lowerFormat.contains('player'),
        allPlayersHaveTeam:
            tour.players.isNotEmpty &&
            tour.players.every((player) => player.team != null),
      );
  if (isTeam ||
      lowerFormat.contains('team') ||
      formatRulesOutKnockout(format)) {
    return false;
  }
  return formatSupportsKnockout(format) ||
      parseKnockoutTourStageDescriptor(tour.name).stage != null;
}

/// Whether [tour] is a knockout stage of the section [selected] belongs to.
///
/// One broadcast can hold the Open and the Women's knockout. They are two
/// brackets, not stages of one: the Section box names one of them.
bool isKnockoutStageOfSection(Tour selected, Tour tour) =>
    shouldIncludeNamedKnockoutStageTour(tour) &&
    _isWomensKnockout(tour.name) == _isWomensKnockout(selected.name);

final RegExp _openGroup = RegExp(
  r'\b(?:open|absoluto|men|mens|boys)\b',
  caseSensitive: false,
);

/// The event's own name and what follows its first "|" are read apart: in
/// "World Blitz Open & Women | Open Knockout" only the second names the
/// section. A part that names both groups names neither, as for past winners.
bool _isWomensKnockout(String name) {
  final bar = name.indexOf('|');
  bool women(String part) =>
      isWomensSection(part) && !_openGroup.hasMatch(part);
  return bar < 0
      ? women(name)
      : women(name.substring(0, bar)) || women(name.substring(bar + 1));
}

/// Whether the broadcast of [selected] has a knockout of another section.
bool hasKnockoutOfAnotherSection(Tour selected, Iterable<Tour> tours) =>
    (selected.groupBroadcastId?.isNotEmpty ?? false) &&
    tours.any(
      (tour) =>
          tour.groupBroadcastId == selected.groupBroadcastId &&
          shouldIncludeNamedKnockoutStageTour(tour) &&
          !isKnockoutStageOfSection(selected, tour),
    );

bool formatSupportsKnockout(String? format) {
  if (format == null || format.isEmpty) return false;
  final lower = format.toLowerCase();
  return lower.contains('knockout') ||
      lower.contains('single-elimination') ||
      lower.contains('elimination');
}

final _gamesOfOneMatch = RegExp(r'^\s*\d+ game match\s*$');

bool formatRulesOutKnockout(String? format) {
  if (format == null || format.isEmpty) return false;
  final lower = format.toLowerCase().replaceAll('_', ' ').replaceAll('-', ' ');
  return lower.contains('swiss') ||
      lower.contains('round robin') ||
      lower.contains('all play all') ||
      lower.contains('league') ||
      // "12-game Match": two players, whatever its rounds are called.
      _gamesOfOneMatch.hasMatch(lower);
}

String? _resolveStageName({
  required String tourName,
  required String? formatString,
}) {
  if (tourName.isNotEmpty) {
    final extracted = KnockoutMatchDetector.extractTournamentRoundName(
      tourName,
    );
    if (extracted.isNotEmpty) {
      return extracted;
    }
  }

  if (formatString == null || formatString.isEmpty) {
    return null;
  }

  final lower = formatString.toLowerCase();
  final stagePatterns = <RegExp>[
    RegExp(r'(quarterfinals?)'),
    RegExp(r'(semifinals?)'),
    RegExp(r'(finals?)'),
    RegExp(r'(round\s+\d+)'),
  ];

  for (final pattern in stagePatterns) {
    final match = pattern.firstMatch(lower);
    if (match != null) {
      final value = match.group(0);
      if (value != null && value.isNotEmpty) {
        return value
            .split(' ')
            .map(
              (word) =>
                  word.isEmpty
                      ? word
                      : word[0].toUpperCase() + word.substring(1),
            )
            .join(' ');
      }
    }
  }

  return null;
}
