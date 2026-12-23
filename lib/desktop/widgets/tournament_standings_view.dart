import 'package:chessever/desktop/share/standings_share_button.dart';
import 'package:chessever/desktop/widgets/page_scaffold.dart';
import 'package:chessever/desktop/widgets/fide_photo_rendition.dart';
import 'package:chessever/desktop/widgets/desktop_scroll_controller.dart';
import 'package:chessever/repository/supabase/tour/published_tiebreak.dart';
import 'package:chessever/desktop/widgets/player_standing_section_select.dart';
import 'package:chessever/screens/tour_detail/provider/tour_detail_screen_provider.dart';
import 'dart:async';
import 'dart:math' as math;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:cached_network_image_platform_interface/cached_network_image_platform_interface.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:forui/forui.dart';
import 'package:chessever/desktop/widgets/deferred_pointer_state.dart';
import 'package:chessever/services/official_round_results.dart';
import 'package:chessever/screens/tour_detail/official_round_results_provider.dart';

import 'package:chessever/desktop/panes/tournament_detail_pane.dart'
    show tournamentDetailStandingsSearchByTabIdProvider;
import 'package:chessever/desktop/state/active_player.dart';
import 'package:chessever/desktop/state/active_tournament.dart';
import 'package:chessever/desktop/state/desktop_tabs.dart';
import 'package:chessever/desktop/state/consultation_pairs_provider.dart';
import 'package:chessever/desktop/widgets/consultation_pair_name.dart';
import 'package:chessever/utils/consultation_pairs.dart';
import 'package:chessever/widgets/backfilled_federation_flag.dart';
import 'package:chessever/desktop/widgets/cursor_mode.dart';
import 'package:chessever/desktop/widgets/desktop_search_field.dart';
import 'package:chessever/desktop/widgets/desktop_tooltip.dart';
import 'package:chessever/desktop/widgets/phone_standing_row.dart';
import 'package:chessever/desktop/widgets/spring_scroll_physics.dart';
import 'package:chessever/desktop/widgets/tournament_games_view.dart'
    show openTournamentGameTab;
import 'package:chessever/services/fide_photo_service.dart';
import 'package:chessever/screens/standings/player_standing_model.dart';
import 'package:chessever/screens/tour_detail/provider/tour_detail_mode_provider.dart'
    show selectedBroadcastModelProvider;
import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever/screens/tour_detail/games_tour/providers/knockout_tournament_state_provider.dart';
import 'package:chessever/screens/tour_detail/player_tour/player_tour_screen_provider.dart';
import 'package:chessever/desktop/widgets/event_rail_search.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:chessever/utils/location_service_provider.dart';
import 'package:chessever/widgets/federation_flag.dart';
import 'package:chessever/widgets/player_initials_avatar.dart';
import 'package:chessever/desktop/widgets/desktop_spinner.dart';

typedef StandingsPhotoResolver = Future<String?> Function(String? fideId);
typedef StandingsGameOpener =
    void Function(GamesTourModel game, List<GamesTourModel> eventGames);

@visibleForTesting
List<GamesTourModel> scopeTournamentStandingsGames(
  PlayerTourStandingsSnapshot snapshot,
  Iterable<GamesTourModel> games,
) {
  final tourIds = {
    for (final tourId in snapshot.tourIds)
      if (tourId.trim().isNotEmpty) tourId.trim(),
  };
  if (tourIds.isEmpty) return const <GamesTourModel>[];
  return List<GamesTourModel>.unmodifiable(
    games.where((game) => tourIds.contains(game.tourId.trim())),
  );
}

@visibleForTesting
TournamentStandingsRoundTable buildTournamentStandingsRoundTable({
  required List<PlayerStandingModel> standings,
  required List<GamesTourModel> games,
  List<OfficialRoundResults> officialResults = const [],
  bool allowMultipleGamesPerStage = false,
}) {
  final standingIndex = _TournamentStandingIdentityIndex(standings);

  final uniqueGames = <String, GamesTourModel>{};
  for (final game in games) {
    final existing = uniqueGames[game.gameId];
    if (existing == null ||
        (!(existing.gameStatus.isFinished || existing.isDoubleForfeit) &&
            (game.gameStatus.isFinished || game.isDoubleForfeit))) {
      uniqueGames[game.gameId] = game;
    }
  }

  final cellsByPlayerAndStage =
      <String, Map<String, List<TournamentStandingsRoundCell>>>{};
  final stages = <String, _TournamentStandingsStage>{};
  final orderedGames =
      uniqueGames.values.toList()..sort((a, b) => a.gameId.compareTo(b.gameId));
  for (final game in orderedGames) {
    final stage = _standingsStage(game);
    if (stage == null) continue;
    stages.putIfAbsent(stage.key, () => stage);

    void addForSide({required bool playedWhite}) {
      final playerCard = playedWhite ? game.whitePlayer : game.blackPlayer;
      final opponentCard = playedWhite ? game.blackPlayer : game.whitePlayer;
      final standing = standingIndex.find(playerCard);
      if (standing == null) return;
      final opponentStanding = standingIndex.find(opponentCard);
      final opponentRank = standingIndex.rankFor(opponentCard);
      final opponentRating =
          (opponentStanding?.score ?? 0) > 0
              ? opponentStanding!.score
              : (opponentCard.rating > 0 ? opponentCard.rating : null);
      final playerKey = _primaryStandingKey(standing.fideId, standing.name);
      final playerStages = cellsByPlayerAndStage.putIfAbsent(
        playerKey,
        () => {},
      );
      final candidate = TournamentStandingsRoundCell(
        game: game,
        round: stage.round,
        resultText:
            game.isDoubleForfeit
                ? '0'
                : _resultForPlayer(game.gameStatus, playedWhite),
        playedWhite: playedWhite,
        opponentName: opponentStanding?.name ?? opponentCard.name,
        opponentRank: opponentRank,
        opponentRating: opponentRating,
        opponentTitle: opponentStanding?.title ?? opponentCard.title,
        opponentFed: opponentStanding?.countryCode ?? opponentCard.federation,
        nonPlayed: game.isDoubleForfeit,
        isOngoing:
            !game.isDoubleForfeit &&
            (game.gameStatus == GameStatus.ongoing ||
                game.gameStatus == GameStatus.unknown),
      );
      playerStages.putIfAbsent(stage.key, () => []).add(candidate);
    }

    addForSide(playedWhite: true);
    addForSide(playedWhite: false);
  }

  // Provenance validation happens once per section in the shared provider.
  // A real or ambiguous recorded round is never replaced by a result-only row.
  for (final round in officialResults) {
    for (final result in round.results) {
      final matches =
          standings
              .where(
                (player) => officialResultMatchesPlayer(
                  result,
                  playerName: player.name,
                  playerFideId: player.fideId,
                ),
              )
              .toList();
      if (matches.length != 1) continue;
      final player = matches.single;
      final playerKey = _primaryStandingKey(player.fideId, player.name);
      final stage = _TournamentStandingsStage(
        key: 'round:${round.roundNumber}',
        id: '${round.roundNumber}',
        label: '${round.roundNumber}',
        round: round.roundNumber,
      );
      final playerStages = cellsByPlayerAndStage.putIfAbsent(
        playerKey,
        () => {},
      );
      if (playerStages.containsKey(stage.key)) continue;
      final opponents =
          standings.where((p) {
            final fideId = int.tryParse(result.opponentFideId ?? '');
            if (fideId != null && fideId > 0 && (p.fideId ?? 0) > 0) {
              return p.fideId == fideId;
            }
            return p.name.trim().toLowerCase() ==
                result.opponentName.trim().toLowerCase();
          }).toList();
      final opponent = opponents.length == 1 ? opponents.single : null;
      stages.putIfAbsent(stage.key, () => stage);
      playerStages[stage.key] = [
        TournamentStandingsRoundCell(
          game: null,
          round: round.roundNumber,
          resultText:
              result.points == .5 ? '½' : result.points.toInt().toString(),
          playedWhite: result.color == 'white',
          opponentName: opponent?.name ?? result.opponentName,
          opponentRank: opponent?.overallRank ?? result.opponentRank,
          opponentRating:
              (opponent?.score ?? 0) > 0
                  ? opponent!.score
                  : result.opponentRating?.toInt(),
          opponentTitle: opponent?.title ?? result.opponentTitle,
          opponentFed: opponent?.countryCode ?? result.opponentFed,
          nonPlayed: result.nonPlayed,
          isOngoing: false,
        ),
      ];
    }
  }

  final sortedStages = stages.values.toList()..sort();
  final columns = <TournamentStandingsColumn>[];
  final cells = <String, Map<String, TournamentStandingsRoundCell>>{};
  // Ordinary rounds stay single-column and conflict-safe. Only a confirmed
  // knockout caller opts into the existing per-game stage columns.
  for (final stage in sortedStages) {
    var slotCount = 1;
    if (allowMultipleGamesPerStage) {
      for (final playerStages in cellsByPlayerAndStage.values) {
        slotCount = math.max(slotCount, playerStages[stage.key]?.length ?? 0);
      }
    }
    for (var slot = 0; slot < slotCount; slot += 1) {
      columns.add(
        TournamentStandingsColumn(
          id: slotCount == 1 ? stage.id : '${stage.id}-${slot + 1}',
          label: slotCount == 1 ? stage.label : '${stage.label} · ${slot + 1}',
          round: stage.round,
          stageKey: stage.key,
          slot: slot,
        ),
      );
    }
  }

  for (final playerEntry in cellsByPlayerAndStage.entries) {
    final playerCells = <String, TournamentStandingsRoundCell>{};
    for (final column in columns) {
      final stageCells = playerEntry.value[column.stageKey];
      if (stageCells == null || stageCells.isEmpty) continue;
      if (allowMultipleGamesPerStage) {
        if (column.slot < stageCells.length) {
          playerCells[column.id] = stageCells[column.slot];
        }
        continue;
      }
      playerCells[column.id] =
          stageCells.length == 1
              ? stageCells.single
              : TournamentStandingsRoundCell.conflicted(round: column.round);
    }
    cells[playerEntry.key] = playerCells;
  }

  return TournamentStandingsRoundTable(columns: columns, cellsByPlayer: cells);
}

class TournamentStandingsRoundTable {
  const TournamentStandingsRoundTable({
    required this.columns,
    required Map<String, Map<String, TournamentStandingsRoundCell>>
    cellsByPlayer,
  }) : _cellsByPlayer = cellsByPlayer;

  final List<TournamentStandingsColumn> columns;
  final Map<String, Map<String, TournamentStandingsRoundCell>> _cellsByPlayer;

  List<int> get rounds => <int>{
    for (final column in columns)
      if (column.round case final round?) round,
  }.toList(growable: false);

  TournamentStandingsRoundCell? cellFor(PlayerStandingModel player, int round) {
    for (final column in columns) {
      if (column.round == round) return cellForColumn(player, column);
    }
    return null;
  }

  TournamentStandingsRoundCell? cellForColumn(
    PlayerStandingModel player,
    TournamentStandingsColumn column,
  ) {
    return _cellsByPlayer[_primaryStandingKey(
      player.fideId,
      player.name,
    )]?[column.id];
  }

  List<TournamentStandingsRoundCell> cellsFor(PlayerStandingModel player) {
    final playerCells =
        _cellsByPlayer[_primaryStandingKey(player.fideId, player.name)];
    if (playerCells == null) return const [];
    return [
      for (final column in columns)
        if (playerCells[column.id] case final cell?) cell,
    ];
  }
}

class TournamentStandingsColumn {
  const TournamentStandingsColumn({
    required this.id,
    required this.label,
    required this.round,
    required this.stageKey,
    required this.slot,
  });

  final String id;
  final String label;
  final int? round;
  final String stageKey;
  final int slot;

  double get width => math.min(120, math.max(46, label.length * 7 + 16));
}

class TournamentStandingsRoundCell {
  const TournamentStandingsRoundCell({
    required GamesTourModel? game,
    required this.round,
    required this.resultText,
    required this.playedWhite,
    required this.opponentName,
    required this.opponentRank,
    required this.opponentRating,
    required this.isOngoing,
    this.opponentTitle,
    this.opponentFed,
    this.nonPlayed = false,
  }) : recordedGame = game,
       isConflicted = false;

  const TournamentStandingsRoundCell.conflicted({required this.round})
    : recordedGame = null,
      isConflicted = true,
      resultText = '?',
      playedWhite = false,
      opponentName = '',
      opponentRank = null,
      opponentRating = null,
      opponentTitle = null,
      opponentFed = null,
      nonPlayed = false,
      isOngoing = false;

  static const conflictMessage = 'Conflicting game records for this round.';
  final bool isConflicted;
  final GamesTourModel? recordedGame;

  /// Compatibility for existing board-backed consumers; result-only and
  /// conflicted cells never call the Board opener.
  GamesTourModel get game =>
      recordedGame ??
      (throw StateError(
        isConflicted ? conflictMessage : 'Only the result is available.',
      ));
  final String? opponentTitle;
  final String? opponentFed;
  final bool nonPlayed;
  final int? round;
  final String resultText;
  final bool playedWhite;
  final String opponentName;
  final int? opponentRank;
  final int? opponentRating;
  final bool isOngoing;

  String get tooltipMessage {
    if (isConflicted) return conflictMessage;
    final rank = opponentRank == null ? '' : '#$opponentRank ';
    final rating = opponentRating == null ? '' : ' · $opponentRating';
    return '$rank$opponentName$rating';
  }
}

class _TournamentStandingIdentityIndex {
  _TournamentStandingIdentityIndex(List<PlayerStandingModel> standings) {
    for (var index = 0; index < standings.length; index++) {
      final standing = standings[index];
      final rank = standing.overallRank ?? index + 1;
      final fideId = standing.fideId;
      if (fideId != null && fideId > 0) {
        _standingByFideId.putIfAbsent(fideId, () => standing);
        _rankByFideId.putIfAbsent(fideId, () => rank);
      }

      final name = _normalizeStandingName(standing.name);
      if (name.isEmpty || _ambiguousNames.contains(name)) continue;
      final existing = _standingByName[name];
      if (existing != null &&
          _primaryStandingKey(existing.fideId, existing.name) !=
              _primaryStandingKey(standing.fideId, standing.name)) {
        _ambiguousNames.add(name);
        _standingByName.remove(name);
        _rankByName.remove(name);
      } else {
        _standingByName.putIfAbsent(name, () => standing);
        _rankByName.putIfAbsent(name, () => rank);
      }
    }
  }

  final Map<int, PlayerStandingModel> _standingByFideId = {};
  final Map<int, int> _rankByFideId = {};
  final Map<String, PlayerStandingModel> _standingByName = {};
  final Map<String, int> _rankByName = {};
  final Set<String> _ambiguousNames = {};

  PlayerStandingModel? find(PlayerCard player) {
    final fideId = player.fideId;
    if (fideId != null && fideId > 0) {
      return _standingByFideId[fideId];
    }
    final name = _normalizeStandingName(player.name);
    if (name.isEmpty || _ambiguousNames.contains(name)) return null;
    return _standingByName[name];
  }

  int? rankFor(PlayerCard player) {
    final fideId = player.fideId;
    if (fideId != null && fideId > 0) return _rankByFideId[fideId];
    final name = _normalizeStandingName(player.name);
    if (name.isEmpty || _ambiguousNames.contains(name)) return null;
    return _rankByName[name];
  }
}

String _primaryStandingKey(int? fideId, String name) {
  return fideId != null && fideId > 0
      ? 'fide:$fideId'
      : 'name:${_normalizeStandingName(name)}';
}

String _normalizeStandingName(String name) {
  return name
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9]+'), ' ')
      .trim()
      .replaceAll(RegExp(r'\s+'), ' ');
}

int? _standingsRoundNumber(GamesTourModel game) {
  int? parse(String value, {required bool allowBareNumber}) {
    final roundMatch = RegExp(
      r'(?:round|r)[\s_-]*(\d+)',
      caseSensitive: false,
    ).firstMatch(value);
    if (roundMatch != null) return int.tryParse(roundMatch.group(1)!);
    if (!allowBareNumber) return null;
    final numberMatch = RegExp(r'(\d+)').firstMatch(value);
    return numberMatch == null ? null : int.tryParse(numberMatch.group(1)!);
  }

  final slug = game.roundSlug?.trim();
  if (slug != null && slug.isNotEmpty) {
    return parse(slug, allowBareNumber: true);
  }
  return parse(game.roundId.trim(), allowBareNumber: false);
}

_TournamentStandingsStage? _standingsStage(GamesTourModel game) {
  final round = _standingsRoundNumber(game);
  if (round != null) {
    return _TournamentStandingsStage(
      key: 'round:$round',
      id: '$round',
      label: '$round',
      round: round,
    );
  }

  final slug = game.roundSlug?.trim() ?? '';
  final rawLabel = slug.isNotEmpty ? slug : game.roundId.trim();
  final normalized = rawLabel
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9]+'), ' ')
      .trim()
      .replaceAll(RegExp(r'\s+'), ' ');
  if (normalized.isEmpty) return null;
  final label = switch (normalized) {
    'final' || 'finals' => 'Finals',
    'tie break' || 'tiebreak' || 'tie breaks' || 'tiebreaks' => 'Tiebreak',
    'armageddon' => 'Armageddon',
    _ => normalized
        .split(' ')
        .map((word) => '${word[0].toUpperCase()}${word.substring(1)}')
        .join(' '),
  };
  return _TournamentStandingsStage(
    key: 'stage:$normalized',
    id: 'stage-${normalized.replaceAll(' ', '-')}',
    label: label,
    round: null,
  );
}

class _TournamentStandingsStage
    implements Comparable<_TournamentStandingsStage> {
  const _TournamentStandingsStage({
    required this.key,
    required this.id,
    required this.label,
    required this.round,
  });

  final String key;
  final String id;
  final String label;
  final int? round;

  int get _namedOrder => switch (label.toLowerCase()) {
    'finals' => 0,
    'tiebreak' => 1,
    'armageddon' => 2,
    _ => 3,
  };

  @override
  int compareTo(_TournamentStandingsStage other) {
    final leftRound = round;
    final rightRound = other.round;
    if (leftRound != null && rightRound != null) {
      return leftRound.compareTo(rightRound);
    }
    if (leftRound != null) return -1;
    if (rightRound != null) return 1;
    final order = _namedOrder.compareTo(other._namedOrder);
    return order != 0 ? order : label.compareTo(other.label);
  }
}

String _resultForPlayer(GameStatus status, bool playedWhite) {
  return switch (status) {
    GameStatus.whiteWins => playedWhite ? '1' : '0',
    GameStatus.blackWins => playedWhite ? '0' : '1',
    GameStatus.draw => '½',
    GameStatus.ongoing || GameStatus.unknown => '•',
  };
}

/// Finds players in the standings table of [tabId]. The text is kept with the
/// tab, so it survives a trip to a game and back.
///
/// Beside it, the table can be shared.
Widget standingsFilterField(
  WidgetRef ref,
  String tabId,
  TextEditingController controller, {
  FocusNode? focusNode,
  StandingsTable table = StandingsTable.players,
}) {
  final query = tournamentDetailStandingsSearchByTabIdProvider(tabId).notifier;
  return Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Flexible(
        child: DesktopSearchField(
          controller: controller,
          focusNode: focusNode,
          hintText: 'Find a player',
          onChanged: (text) => ref.read(query).state = text,
          onClear: () => ref.read(query).state = '',
        ),
      ),
      const SizedBox(width: 8),
      StandingsShareButton(table: table),
    ],
  );
}

/// Standings sub-view of the Tournament Detail.
///
/// Uses [playerTourScreenProvider] to surface the ranked desktop standings with
/// player, rating, and event score columns.
class TournamentStandingsView extends HookConsumerWidget {
  const TournamentStandingsView({
    super.key,
    required this.tabId,
    required this.tournamentId,
    this.tournamentTitle = '',
    this.photoResolver,
    this.gameOpener,
    this.compact = false,
    this.eventSearch,
    this.phoneQuery,
    this.teamEvent = false,
    this.showFilter = true,
  });

  /// Whether this is the individual table of a team event.
  final bool teamEvent;

  /// False when the page's own header holds [standingsFilterField].
  final bool showFilter;

  final String tabId;
  final String tournamentId;
  final String tournamentTitle;
  final StandingsPhotoResolver? photoResolver;
  final StandingsGameOpener? gameOpener;
  final bool compact;
  final EventRailSearch? eventSearch;

  /// Non-null on the phone event list. This uses the event's full roster
  /// and rank order, independently of the in-game [compact] rail.
  final String? phoneQuery;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final openGeneration = useRef(0);
    if (compact) {
      final tourId = tournamentId.trim();
      final compactStandings =
          tourId.isEmpty
              ? const AsyncValue<List<PlayerStandingModel>>.data(
                <PlayerStandingModel>[],
              )
              : ref.watch(tournamentRosterStandingsProvider(tourId));
      return _CompactTournamentStandings(
        consultationPairs: watchConsultationPairs(ref, tourId),
        standings: compactStandings,
        search: eventSearch,
        photoResolver:
            photoResolver ??
            (fideId) => FidePhotoService.getPhotoUrlOrNull(fideId),
        onOpenScoreCard: (player) => _openScoreCard(ref, player),
      );
    }

    final phoneList = phoneQuery != null;
    final standings = ref.watch(playerTourStandingsSnapshotProvider);
    final standingsScope = standings.valueOrNull;
    // Separate sections are not interchangeable. Combined/mirror tables keep
    // their existing game-backed behavior until there is one canonical roster.
    final officialResults =
        !phoneList && standingsScope?.tourIds.length == 1
            ? ref
                    .watch(
                      officialRoundResultsProvider(
                        standingsScope!.tourIds.single,
                      ),
                    )
                    .valueOrNull ??
                const <OfficialRoundResults>[]
            : const <OfficialRoundResults>[];
    final officialRosterByTourId =
        <String, AsyncValue<List<PlayerStandingModel>>>{
          for (final tourId in standingsScope?.tourIds ?? const <String>{})
            tourId: ref.watch(tournamentRosterStandingsProvider(tourId)),
        };
    // Consultation pairs of the tours in this table, matched on the row's
    // name; the row keeps that name as its identity.
    final consultationPairSets = [
      for (final tourId in standingsScope?.tourIds ?? const <String>{})
        watchConsultationPairs(ref, tourId),
    ];
    ConsultationPair? consultationPairFor(String name) {
      for (final pairs in consultationPairSets) {
        final pair = pairs.lookup(name);
        if (pair != null) return pair;
      }
      return null;
    }

    final detail = ref.watch(tourDetailScreenProvider).valueOrNull;
    final selectedTourId = detail?.aboutTourModel.id ?? '';
    // Do not borrow a different tab/section's knockout classification. Combined
    // snapshots cannot apply one tour's format to all their games either.
    final knockoutState =
        !phoneList &&
                selectedTourId.isNotEmpty &&
                standingsScope?.tourIds.length == 1 &&
                standingsScope!.tourIds.contains(selectedTourId)
            ? ref.watch(knockoutTournamentStateProvider(selectedTourId))
            : null;
    final allowMultipleGamesPerStage =
        knockoutState != null &&
        knockoutState.isKnockout &&
        !knockoutState.isTeamEvent &&
        !knockoutState.isDetectionPending;
    final selectedTour =
        detail?.tours
            .where((item) => item.tour.id == selectedTourId)
            .firstOrNull
            ?.tour;
    final sections = selectedTour?.info.playerStandingSections ?? const [];
    // Source of truth lives in the provider so the search text restores
    // after the tab.kind flip to Board and back. The controller is local
    // because TextEditingController itself can't survive widget disposal,
    // but its initial text is seeded from the persisted query.
    final query = ref.watch(
      tournamentDetailStandingsSearchByTabIdProvider(tabId),
    );
    final searchController = useTextEditingController(text: query);
    final horizontalController = useDesktopScrollController();
    final games =
        phoneList
            ? const <GamesTourModel>[]
            : ref.watch(mergedTournamentGamesProvider);
    // If the provider is mutated by another path (e.g. tests, clear-all),
    // reflect it in the controller without clobbering the user's caret on
    // ordinary keystrokes.
    if (searchController.text != query) {
      searchController.value = TextEditingValue(
        text: query,
        selection: TextSelection.collapsed(offset: query.length),
      );
    }

    return Column(
      children: [
        if (sections.isNotEmpty)
          PlayerStandingSectionSelect(
            tourId: selectedTourId,
            sections: sections,
          ),
        if (!phoneList && showFilter)
          Padding(
            padding: PageGrid.sides(context, top: 12, bottom: 4),
            child: Align(
              alignment: Alignment.centerLeft,
              child: standingsFilterField(
                ref,
                tabId,
                searchController,
                table:
                    teamEvent
                        ? StandingsTable.teamPlayers
                        : StandingsTable.players,
              ),
            ),
          ),
        Expanded(
          child: standings.when(
            skipLoadingOnRefresh: true,
            skipLoadingOnReload: true,
            data: (snapshot) {
              // The enclosing tournament ID can be the whole festival. Keep
              // the section attached to the displayed rows during refreshes.
              final sectionId =
                  snapshot.selectedTourId.trim().isNotEmpty
                      ? snapshot.selectedTourId
                      : snapshot.tourIds.singleOrNull;
              // Pagination categories ("Boards 1-66" + "Boards 67-126") carry
              // independent 1..n tables; concatenating them interleaves
              // duplicate ranks, so they use the combined snapshot instead.
              final hasCompleteOfficialRoster =
                  officialRosterByTourId.length == 1 &&
                  officialRosterByTourId.values.every(
                    (value) => value.hasValue,
                  );
              final players =
                  hasCompleteOfficialRoster
                      ? assignOverallRanks(
                        _mergeOfficialRosterRows(
                          officialRosterByTourId.values.expand(
                            (value) =>
                                value.valueOrNull ??
                                const <PlayerStandingModel>[],
                          ),
                        ),
                      )
                      : snapshot.standings;
              if (players.isEmpty) return const _Empty();
              if (phoneQuery case final text?) {
                final filter = EventRailSearch(text);
                final matches =
                    filter.isEmpty
                        ? null
                        : [
                          for (final (i, player) in players.indexed)
                            if (filter.matches(
                              [
                                player.title,
                                player.name,
                                player.countryCode,
                                player.team,
                              ].whereType<String>().join(' '),
                            ))
                              i,
                        ];
                if (matches != null && matches.isEmpty) {
                  return const EventRailSearchMessage('No matching players.');
                }
                return ListView.builder(
                  key: PageStorageKey((
                    'phone-standings',
                    tabId,
                    tournamentId,
                    selectedTourId,
                    !filter.isEmpty,
                  )),
                  primary: false,
                  padding: const EdgeInsets.only(bottom: 92),
                  itemCount: matches?.length ?? players.length,
                  itemBuilder: (context, index) {
                    final original = matches?[index] ?? index;
                    final player = players[original];
                    return PhoneStandingRow(
                      player: player,
                      rank: player.overallRank ?? original + 1,
                      photoResolver: photoResolver,
                      onOpenScoreCard:
                          () => _openScoreCard(ref, player, sectionId),
                    );
                  },
                );
              }
              final q = query.trim().toLowerCase();
              final filtered =
                  q.isEmpty
                      ? players
                      : players
                          .where((p) {
                            if (p.name.toLowerCase().contains(q)) return true;
                            if ((p.title ?? '').toLowerCase().contains(q)) {
                              return true;
                            }
                            if (p.countryCode.toLowerCase().contains(q)) {
                              return true;
                            }
                            return false;
                          })
                          .toList(growable: false);
              if (filtered.isEmpty) {
                return Center(
                  child: Padding(
                    padding: const EdgeInsets.all(32),
                    child: Text(
                      'No standings match "$q"',
                      style: TextStyle(
                        color: context.chessColors.secondary,
                        fontSize: 13,
                      ),
                    ),
                  ),
                );
              }
              final scopedGames = scopeTournamentStandingsGames(
                snapshot,
                games,
              );
              final roundTable = buildTournamentStandingsRoundTable(
                standings: players,
                games: scopedGames,
                officialResults: officialResults,
                allowMultipleGamesPerStage: allowMultipleGamesPerStage,
              );
              final tiebreakColumns = <String, PublishedTiebreak>{};
              for (final player in players) {
                for (final tiebreak in player.tiebreaks) {
                  tiebreakColumns.putIfAbsent(
                    tiebreak.identity,
                    () => tiebreak,
                  );
                }
              }
              final publishedTiebreaks = tiebreakColumns.values.toList(
                growable: false,
              );
              // Chess-Results SNo and Club/City columns appear only when the
              // table publishes them, so other tables keep their layout.
              final identity = _StandingsIdentityColumns(
                startNumber: players.any((p) => p.startNumber != null),
                club: players.any((p) => _clubName(p) != null),
              );
              // Built once outside the LayoutBuilder: the rows never depend on
              // the width, so a resize frame only re-lays them out.
              final list = DesktopScrollHost(
                child: ListView.separated(
                  key: PageStorageKey<String>(
                    'tournament-detail-standings:$tabId',
                  ),
                  physics: const DesktopScrollPhysics(),
                  padding: PageGrid.sides(context, top: 8, bottom: 24),
                  itemCount: filtered.length + 1,
                  separatorBuilder:
                      (_, i) => Divider(
                        color:
                            i == 0
                                ? Colors.transparent
                                : context.chessColors.divider,
                        height: 1,
                      ),
                  itemBuilder: (context, i) {
                    if (i == 0) {
                      return _StandingsHeaderRow(
                        columns: roundTable.columns,
                        tiebreaks: publishedTiebreaks,
                        identity: identity,
                      );
                    }

                    final p = filtered[i - 1];
                    return _StandingsPlayerRow(
                      player: p,
                      rank: p.overallRank ?? players.indexOf(p) + 1,
                      flagFederation: _flagFederation(ref, p.countryCode),
                      rounds: roundTable,
                      tiebreaks: publishedTiebreaks,
                      identity: identity,
                      photoResolver:
                          photoResolver ??
                          (fideId) =>
                              FidePhotoService.getPhotoUrlOrNull(fideId),
                      onOpenScoreCard: () => _openScoreCard(ref, p, sectionId),
                      onOpenGame:
                          (game) =>
                              _openGame(ref, game, scopedGames, openGeneration),
                      consultationPair: consultationPairFor(p.name),
                    );
                  },
                ),
              );
              return LayoutBuilder(
                builder: (context, constraints) {
                  final requiredWidth =
                      _StandingsLayout.tableWidth(roundTable.columns) +
                      identity.width +
                      publishedTiebreaks.length *
                          _StandingsLayout.tiebreakWidth +
                      _StandingsLayout.horizontalPadding;
                  final contentWidth = math.max(
                    constraints.maxWidth,
                    requiredWidth,
                  );
                  return Scrollbar(
                    controller: horizontalController,
                    scrollbarOrientation: ScrollbarOrientation.bottom,
                    child: SingleChildScrollView(
                      controller: horizontalController,
                      scrollDirection: Axis.horizontal,
                      physics: const DesktopScrollPhysics(),
                      child: SizedBox(
                        width: contentWidth,
                        height: constraints.maxHeight,
                        child: list,
                      ),
                    ),
                  );
                },
              );
            },
            loading:
                () => Center(
                  child: SizedBox(
                    width: 18,
                    height: 18,
                    child: DesktopSpinner(
                      strokeWidth: 2,
                      valueColor: AlwaysStoppedAnimation(
                        context.chessColors.accent,
                      ),
                    ),
                  ),
                ),
            error:
                (e, _) => Center(
                  child: Padding(
                    padding: const EdgeInsets.all(32),
                    child: Text(
                      'Could not load standings: $e',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: context.chessColors.error,
                        fontSize: 12,
                      ),
                    ),
                  ),
                ),
          ),
        ),
      ],
    );
  }

  String _flagFederation(WidgetRef ref, String countryCode) {
    // Some broadcasts ship the federation under non-ISO codes (e.g. FIDE
    // 3-letter); fall back to the LocationService mapping so the flag still
    // renders. Empty country = blank slot, not a broken image.
    final rawFed = countryCode.trim();
    final mappedFed = ref
        .read(locationServiceProvider)
        .getValidCountryCode(rawFed);
    return rawFed.isNotEmpty ? rawFed : mappedFed;
  }

  void _openScoreCard(
    WidgetRef ref,
    PlayerStandingModel player, [
    String? sectionId,
  ]) {
    openEventPlayerScoreCard(
      ref,
      player,
      tourId: sectionId ?? tournamentId,
      broadcast: ref.read(selectedBroadcastModelProvider),
    );
  }

  void _openGame(
    WidgetRef ref,
    GamesTourModel game,
    List<GamesTourModel> eventGames,
    ObjectRef<int> openGeneration,
  ) {
    final customOpener = gameOpener;
    if (customOpener != null) {
      customOpener(game, eventGames);
      return;
    }
    final generation = ++openGeneration.value;
    final capturedTournament = ref.read(tournamentByTabIdProvider)[tabId];
    final title =
        tournamentTitle.trim().isNotEmpty
            ? tournamentTitle.trim()
            : (game.tourName?.trim().isNotEmpty == true
                ? game.tourName!.trim()
                : (game.eventName?.trim().isNotEmpty == true
                    ? game.eventName!.trim()
                    : tournamentId));
    unawaited(
      openTournamentGameTab(
        ref,
        game,
        title,
        eventGames: eventGames,
        canCommitOpen: (container) {
          final tabs = container.read(desktopTabsProvider);
          final currentTournament =
              container.read(tournamentByTabIdProvider)[tabId];
          final segment = container.read(
            tournamentDetailSegmentByTabIdProvider(tabId),
          );
          return openGeneration.value == generation &&
              tabs.activeId == tabId &&
              (tabs.active?.kind == TabKind.tournamentDetail ||
                  tabs.active?.kind == TabKind.eventDetail) &&
              currentTournament?.id == capturedTournament?.id &&
              segment == TournamentDetailSegment.standings;
        },
      ),
    );
  }
}

List<PlayerStandingModel> _mergeOfficialRosterRows(
  Iterable<PlayerStandingModel> rows,
) {
  final byIdentity = <String, PlayerStandingModel>{};
  for (final row in rows) {
    byIdentity[_primaryStandingKey(row.fideId, row.name)] = row;
  }
  return byIdentity.values.toList(growable: false);
}

class _CompactTournamentStandings extends StatelessWidget {
  const _CompactTournamentStandings({
    required this.standings,
    required this.search,
    required this.photoResolver,
    required this.onOpenScoreCard,
    this.consultationPairs = ConsultationPairs.none,
  });

  final AsyncValue<List<PlayerStandingModel>> standings;
  final EventRailSearch? search;
  final ConsultationPairs consultationPairs;
  final StandingsPhotoResolver photoResolver;
  final ValueChanged<PlayerStandingModel> onOpenScoreCard;

  @override
  Widget build(BuildContext context) {
    return standings.when(
      skipLoadingOnRefresh: true,
      skipLoadingOnReload: true,
      data: (players) {
        if (players.isEmpty) return const _Empty();
        final filter = search;
        final rows = [
          for (final (index, player) in players.indexed)
            if (filter == null ||
                filter.matches(player.name) ||
                filter.matches(player.team))
              (player: player, rank: player.overallRank ?? index + 1),
        ];
        if (rows.isEmpty) {
          return const EventRailSearchMessage('No matching players.');
        }
        return DesktopScrollHost(
          child: ListView.separated(
            key: const PageStorageKey<String>('event-rail-standings'),
            physics: const DesktopScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(8, 2, 8, 10),
            itemCount: rows.length,
            separatorBuilder:
                (_, __) =>
                    Divider(color: context.chessColors.divider, height: 1),
            itemBuilder: (context, index) {
              final (:player, :rank) = rows[index];
              return _CompactStandingRow(
                // Stable per-player identity, mirroring the web rail's
                // `key={row.playerId}` (CompactStandingsList.tsx:130), so a
                // standings refresh reuses each row's element and hover state
                // instead of rebuilding from the first changed row down.
                key: ValueKey<String>(
                  'event-standing-${player.fideId ?? player.name}',
                ),
                player: player,
                rank: rank,
                photoResolver: photoResolver,
                onOpen: () => onOpenScoreCard(player),
                consultationPair: consultationPairs.lookup(player.name),
              );
            },
          ),
        );
      },
      loading:
          () => Center(
            child: SizedBox(
              width: 18,
              height: 18,
              child: DesktopSpinner(
                strokeWidth: 2,
                valueColor: AlwaysStoppedAnimation(context.chessColors.accent),
              ),
            ),
          ),
      error:
          (_, __) => Center(
            child: Padding(
              padding: EdgeInsets.all(24),
              child: Text(
                'Could not load standings.',
                style: TextStyle(
                  color: context.chessColors.error,
                  fontSize: 12,
                ),
              ),
            ),
          ),
    );
  }
}

class _CompactStandingRow extends StatefulWidget {
  const _CompactStandingRow({
    super.key,
    required this.player,
    required this.rank,
    required this.photoResolver,
    required this.onOpen,
    this.consultationPair,
  });

  final PlayerStandingModel player;
  final int rank;
  final StandingsPhotoResolver photoResolver;
  final VoidCallback onOpen;

  /// The row is a consultation pair: its members on the one line, each with
  /// their own flag and title. Null renders the row as always.
  final ConsultationPair? consultationPair;

  @override
  State<_CompactStandingRow> createState() => _CompactStandingRowState();
}

class _CompactStandingRowState extends State<_CompactStandingRow> {
  bool _hovered = false;
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final player = widget.player;
    final playerKey = _standingWidgetKey(player);
    final rating = player.score > 0 ? player.score.toString() : '';
    final points = _standingsPoints(player.matchScore);
    final active = _hovered || _focused;
    final pair = widget.consultationPair;

    return Semantics(
      button: true,
      label: 'Open ${pair?.fullLabel ?? player.name} score card',
      child: Focus(
        onFocusChange: (focused) => setState(() => _focused = focused),
        onKeyEvent: (node, event) {
          if (event is! KeyDownEvent) return KeyEventResult.ignored;
          if (event.logicalKey == LogicalKeyboardKey.enter ||
              event.logicalKey == LogicalKeyboardKey.space) {
            widget.onOpen();
            return KeyEventResult.handled;
          }
          return KeyEventResult.ignored;
        },
        child: ClickCursor(
          child: MouseRegion(
            onEnter: (_) {
              if (!scrollHoverSuppressed && !_hovered) {
                setState(() => _hovered = true);
              }
            },
            onHover: (_) {
              if (!scrollHoverSuppressed && !_hovered) {
                setState(() => _hovered = true);
              }
            },
            onExit: (_) {
              if (_hovered) setState(() => _hovered = false);
            },
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: widget.onOpen,
              child: AnimatedContainer(
                key: Key('event-rail-standing-$playerKey'),
                duration: const Duration(milliseconds: 100),
                curve: Curves.easeOutCubic,
                height: 44,
                padding: const EdgeInsets.symmetric(horizontal: 6),
                decoration: BoxDecoration(
                  color:
                      active ? context.chessColors.hover : Colors.transparent,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Row(
                  children: [
                    ConstrainedBox(
                      constraints: const BoxConstraints(minWidth: 24),
                      child: Text(
                        '${widget.rank}',
                        maxLines: 1,
                        softWrap: false,
                        style: TextStyle(
                          color: context.chessColors.metadata,
                          fontSize: 11.5,
                          fontFeatures: [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                    _StandingsPlayerAvatar(
                      key: Key('event-rail-standing-avatar-$playerKey'),
                      player: player,
                      photoResolver: widget.photoResolver,
                      size: 28,
                      pairMember: pair?.members.first,
                    ),
                    const SizedBox(width: 7),
                    if (pair != null)
                      Expanded(
                        child: DesktopConsultationPairName(
                          pair: pair,
                          style: TextStyle(
                            color: context.chessColors.foreground,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                          ),
                          titleStyle: TextStyle(
                            color: context.chessColors.accent,
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                          ),
                          flag: const ConsultationPairFlagSize(
                            width: 18,
                            height: 12,
                          ),
                        ),
                      )
                    else ...[
                      SizedBox(
                        width: 18,
                        height: 12,
                        child:
                            player.countryCode.trim().isEmpty
                                ? const SizedBox.shrink()
                                : FederationFlag(
                                  federation: player.countryCode,
                                  width: 18,
                                  height: 12,
                                  borderRadius: BorderRadius.circular(2),
                                ),
                      ),
                      const SizedBox(width: 6),
                      if ((player.title ?? '').isNotEmpty) ...[
                        Text(
                          player.title!,
                          style: TextStyle(
                            color: context.chessColors.accent,
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(width: 5),
                      ],
                      Expanded(
                        child: Text(
                          player.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: context.chessColors.foreground,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                    if (rating.isNotEmpty) ...[
                      const SizedBox(width: 6),
                      Text(
                        rating,
                        maxLines: 1,
                        softWrap: false,
                        style: TextStyle(
                          color: context.chessColors.secondary,
                          fontSize: 10.5,
                          fontFeatures: [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                    const SizedBox(width: 8),
                    ConstrainedBox(
                      constraints: const BoxConstraints(minWidth: 38),
                      child: Text(
                        points,
                        key: Key('event-rail-standing-points-$playerKey'),
                        maxLines: 1,
                        softWrap: false,
                        textAlign: TextAlign.right,
                        style: TextStyle(
                          color: context.chessColors.foreground,
                          fontSize: 13,
                          fontWeight: FontWeight.w800,
                          fontFeatures: [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: EdgeInsets.all(32),
        child: Text(
          'No standings published yet.',
          style: TextStyle(color: context.chessColors.metadata, fontSize: 12),
        ),
      ),
    );
  }
}

String? _clubName(PlayerStandingModel player) {
  final club = player.club?.trim();
  return club == null || club.isEmpty ? null : club;
}

/// Which optional Chess-Results identity columns (SNo, Club/City) this table
/// shows. Decided over the whole table, not per row.
class _StandingsIdentityColumns {
  const _StandingsIdentityColumns({
    required this.startNumber,
    required this.club,
  });

  final bool startNumber;
  final bool club;

  double get width =>
      (startNumber ? _StandingsLayout.startNumberWidth : 0) +
      (club ? _StandingsLayout.clubWidth : 0);
}

abstract final class _StandingsLayout {
  static const horizontalPadding = 48.0;
  static const rankWidth = 32.0;
  static const startNumberWidth = 44.0;
  static const clubWidth = 180.0;
  static const avatarSlotWidth = 50.0;
  static const playerWidth = 300.0;
  static const ratingWidth = 72.0;
  static const pointsWidth = 62.0;
  static const tiebreakWidth = 96.0;

  static double tableWidth(List<TournamentStandingsColumn> columns) {
    return rankWidth +
        avatarSlotWidth +
        playerWidth +
        ratingWidth +
        pointsWidth +
        columns.fold<double>(0, (width, column) => width + column.width);
  }
}

class _StandingsHeaderRow extends StatelessWidget {
  const _StandingsHeaderRow({
    required this.columns,
    required this.tiebreaks,
    required this.identity,
  });

  final List<TournamentStandingsColumn> columns;
  final List<PublishedTiebreak> tiebreaks;
  final _StandingsIdentityColumns identity;

  @override
  Widget build(BuildContext context) {
    final style = TextStyle(
      color: context.chessColors.metadata,
      fontSize: 12,
      fontWeight: FontWeight.w700,
      letterSpacing: 0.4,
    );

    return Padding(
      padding: const EdgeInsets.fromLTRB(0, 0, 0, 8),
      child: Row(
        children: [
          SizedBox(
            width: _StandingsLayout.rankWidth,
            child: Text('#', style: style),
          ),
          if (identity.startNumber)
            SizedBox(
              key: Key('standings-header-start-number'),
              width: _StandingsLayout.startNumberWidth,
              child: Text('SNo', style: style),
            ),
          const SizedBox(width: _StandingsLayout.avatarSlotWidth),
          SizedBox(
            width: _StandingsLayout.playerWidth,
            child: Text('Player', style: style),
          ),
          const _HeaderCell(
            label: 'Rating',
            width: _StandingsLayout.ratingWidth,
          ),
          if (identity.club)
            SizedBox(
              key: Key('standings-header-club'),
              width: _StandingsLayout.clubWidth,
              child: Padding(
                padding: EdgeInsets.only(left: 8),
                child: Text('Club/City', style: style),
              ),
            ),
          const _HeaderCell(label: 'Pts.', width: _StandingsLayout.pointsWidth),
          for (final tiebreak in tiebreaks)
            DesktopTooltip(
              message: tiebreak.description,
              child: SizedBox(
                width: _StandingsLayout.tiebreakWidth,
                child: Text(
                  tiebreak.label,
                  textAlign: TextAlign.center,
                  style: style.copyWith(color: context.chessColors.secondary),
                ),
              ),
            ),
          for (final column in columns)
            SizedBox(
              key: Key('standings-round-header-${column.id}'),
              width: column.width,
              child: Text(
                column.label,
                textAlign: TextAlign.center,
                style: style,
              ),
            ),
        ],
      ),
    );
  }
}

class _HeaderCell extends StatelessWidget {
  const _HeaderCell({required this.label, required this.width});

  final String label;
  final double width;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: width,
      child: Text(
        label,
        textAlign: TextAlign.center,
        style: TextStyle(
          color: context.chessColors.metadata,
          fontSize: 12,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.4,
        ),
      ),
    );
  }
}

class _StandingsPlayerRow extends StatelessWidget {
  const _StandingsPlayerRow({
    required this.player,
    required this.rank,
    required this.flagFederation,
    required this.rounds,
    required this.tiebreaks,
    required this.identity,
    required this.photoResolver,
    required this.onOpenScoreCard,
    required this.onOpenGame,
    this.consultationPair,
  });

  final PlayerStandingModel player;
  final int rank;
  final String flagFederation;

  /// The row is a consultation pair: one member a line, each with their own
  /// flag and title, and either name opens the pair's score card. Null
  /// renders the row as always.
  final ConsultationPair? consultationPair;
  final TournamentStandingsRoundTable rounds;
  final List<PublishedTiebreak> tiebreaks;
  final _StandingsIdentityColumns identity;
  final StandingsPhotoResolver photoResolver;
  final VoidCallback onOpenScoreCard;
  final ValueChanged<GamesTourModel> onOpenGame;

  @override
  Widget build(BuildContext context) {
    final points = _standingsPoints(player.matchScore);
    final rating = player.score > 0 ? player.score.toString() : '';
    final playerKey = _standingWidgetKey(player);
    final publishedValues = {
      for (final value in player.tiebreaks)
        value.identity: value.formattedPoints,
    };

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          SizedBox(
            width: _StandingsLayout.rankWidth,
            child: Text(
              '$rank',
              style: TextStyle(
                color: context.chessColors.metadata,
                fontSize: 13,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
          ),
          if (identity.startNumber)
            SizedBox(
              width: _StandingsLayout.startNumberWidth,
              child: Text(
                player.startNumber?.toString() ?? '',
                key: Key('standings-start-number-$playerKey'),
                style: TextStyle(
                  color: context.chessColors.secondary,
                  fontSize: 13,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
            ),
          SizedBox(
            width: _StandingsLayout.avatarSlotWidth,
            child: Align(
              alignment: Alignment.centerLeft,
              child: _StandingsPlayerAvatar(
                key: Key('standings-player-avatar-$playerKey'),
                player: player,
                photoResolver: photoResolver,
                pairMember: consultationPair?.members.first,
              ),
            ),
          ),
          SizedBox(
            width: _StandingsLayout.playerWidth,
            child:
                consultationPair != null
                    ? _StandingsPairIdentity(
                      key: Key('standings-pair-$playerKey'),
                      pair: consultationPair!,
                      onOpenScoreCard: onOpenScoreCard,
                    )
                    : Row(
                      children: [
                        SizedBox(
                          key: Key('standings-flag-$playerKey'),
                          width: 26,
                          height: 17,
                          child:
                              flagFederation.isEmpty
                                  ? const SizedBox.shrink()
                                  : FederationFlag(
                                    federation: flagFederation,
                                    width: 26,
                                    height: 17,
                                    borderRadius: BorderRadius.circular(2),
                                  ),
                        ),
                        const SizedBox(width: 8),
                        if ((player.title ?? '').isNotEmpty) ...[
                          Text(
                            player.title!,
                            key: Key('standings-title-$playerKey'),
                            style: TextStyle(
                              color: context.chessColors.accent,
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(width: 6),
                        ],
                        Expanded(
                          child: _PlayerNameLink(
                            playerName: player.name,
                            onTap: onOpenScoreCard,
                          ),
                        ),
                        const SizedBox(width: 10),
                      ],
                    ),
          ),
          SizedBox(
            width: _StandingsLayout.ratingWidth,
            child: Text(
              rating,
              key: Key('standings-rating-$playerKey'),
              textAlign: TextAlign.center,
              style: TextStyle(
                color: context.chessColors.secondary,
                fontSize: 13,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
          ),
          if (identity.club)
            SizedBox(
              width: _StandingsLayout.clubWidth,
              child: Padding(
                padding: const EdgeInsets.only(left: 8, right: 8),
                child: DesktopTooltip(
                  message: _clubName(player) ?? '',
                  child: Text(
                    _clubName(player) ?? '',
                    key: Key('standings-club-$playerKey'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    softWrap: false,
                    style: TextStyle(
                      color: context.chessColors.secondary,
                      fontSize: 13,
                    ),
                  ),
                ),
              ),
            ),
          SizedBox(
            width: _StandingsLayout.pointsWidth,
            child: Text(
              points,
              key: Key('standings-points-$playerKey'),
              maxLines: 1,
              softWrap: false,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: context.chessColors.foreground,
                fontSize: 14,
                fontWeight: FontWeight.w700,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
          ),
          for (final tiebreak in tiebreaks)
            SizedBox(
              width: _StandingsLayout.tiebreakWidth,
              child: Text(
                publishedValues[tiebreak.identity] ?? '',
                key: Key('standings-tiebreak-$playerKey-${tiebreak.label}'),
                textAlign: TextAlign.center,
                semanticsLabel:
                    '${tiebreak.description}: ${publishedValues[tiebreak.identity] ?? "unpublished"}',
                style: TextStyle(
                  color: context.chessColors.secondary,
                  fontSize: 13,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
            ),
          for (final column in rounds.columns)
            SizedBox(
              key: Key('standings-round-$playerKey-${column.id}'),
              width: column.width,
              child: Center(
                child: Builder(
                  builder: (context) {
                    final cell = rounds.cellForColumn(player, column);
                    return cell == null
                        ? const SizedBox(width: 26, height: 26)
                        : StandingsRoundResult(
                          cell: cell,
                          onOpen: () => onOpenGame(cell.game),
                        );
                  },
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _StandingsPlayerAvatar extends StatefulWidget {
  const _StandingsPlayerAvatar({
    super.key,
    required this.player,
    required this.photoResolver,
    this.size = 40,
    this.pairMember,
  });

  final PlayerStandingModel player;
  final StandingsPhotoResolver photoResolver;
  final double size;

  /// A consultation pair's row shows its first member: that member's photo
  /// and initials, never initials read off the pair's name.
  final ConsultationPairMember? pairMember;

  @override
  State<_StandingsPlayerAvatar> createState() => _StandingsPlayerAvatarState();
}

class _StandingsPlayerAvatarState extends State<_StandingsPlayerAvatar> {
  Future<String?>? _photoFuture;
  String? _resolvedFideId;

  @override
  void initState() {
    super.initState();
    _syncFuture();
  }

  /// A pair's photo is its first member's, never the side's.
  String? get _photoFideId {
    final member = widget.pairMember;
    return member != null
        ? member.fideId?.toString()
        : widget.player.fideId?.toString();
  }

  @override
  void didUpdateWidget(covariant _StandingsPlayerAvatar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_photoFideId != _resolvedFideId ||
        oldWidget.photoResolver != widget.photoResolver) {
      _syncFuture();
    }
  }

  void _syncFuture() {
    _resolvedFideId = _photoFideId;
    _photoFuture = widget.photoResolver(_resolvedFideId);
  }

  @override
  Widget build(BuildContext context) {
    final member = widget.pairMember;
    final initials =
        member != null
            ? member.initials
            : getPlayerInitials(widget.player.name);
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final cachePx = (widget.size * dpr).round().clamp(32, 256);
    return FutureBuilder<String?>(
      future: _photoFuture,
      builder: (context, snapshot) {
        final photoUrl = snapshot.data;
        return ClipRRect(
          borderRadius: BorderRadius.circular(7),
          child:
              photoUrl != null && photoUrl.isNotEmpty
                  ? CachedNetworkImage(
                    key: Key(
                      'standings-player-photo-${_standingWidgetKey(widget.player)}',
                    ),
                    // The photo at the avatar's size, not the 300 px source.
                    imageUrl: fidePhotoRendition(photoUrl, cachePx)!,
                    width: widget.size,
                    height: widget.size,
                    fit: BoxFit.cover,
                    memCacheWidth: cachePx,
                    memCacheHeight: cachePx,
                    imageRenderMethodForWeb: ImageRenderMethodForWeb.HttpGet,
                    placeholder:
                        (_, __) => _StandingsAvatarFallback(
                          initials: initials,
                          size: widget.size,
                        ),
                    errorWidget:
                        (_, __, ___) => _StandingsAvatarFallback(
                          initials: initials,
                          size: widget.size,
                        ),
                  )
                  : _StandingsAvatarFallback(
                    initials: initials,
                    size: widget.size,
                  ),
        );
      },
    );
  }
}

class _StandingsAvatarFallback extends StatelessWidget {
  const _StandingsAvatarFallback({required this.initials, required this.size});

  final String initials;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: context.chessColors.hover,
        border: Border.all(color: context.chessColors.divider),
      ),
      alignment: Alignment.center,
      child: Text(
        initials,
        style: TextStyle(
          color: context.chessColors.secondary,
          fontSize: 12,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

class StandingsRoundResult extends StatefulWidget {
  const StandingsRoundResult({
    super.key,
    required this.cell,
    required this.onOpen,
  });
  final TournamentStandingsRoundCell cell;
  final VoidCallback onOpen;
  @override
  State<StandingsRoundResult> createState() => _StandingsRoundResultState();
}

class _StandingsRoundResultState extends State<StandingsRoundResult>
    with
        SingleTickerProviderStateMixin,
        DeferredPointerStateMixin<StandingsRoundResult> {
  late final FPopoverController _controller = FPopoverController(vsync: this);
  Timer? _dismiss;
  bool _pinned = false;
  void _show() {
    _dismiss?.cancel();
    if (mounted) _controller.show();
  }

  void _hideLater() {
    _dismiss?.cancel();
    if (!_pinned) {
      _dismiss = Timer(const Duration(milliseconds: 140), () {
        if (mounted) _controller.hide();
      });
    }
  }

  void _activate() {
    if (widget.cell.recordedGame != null) {
      _controller.hide();
      widget.onOpen();
    } else {
      _pinned = true;
      _show();
    }
  }

  @override
  void dispose() {
    _dismiss?.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cell = widget.cell;
    final background =
        cell.isOngoing || cell.isConflicted
            ? Colors.transparent
            : cell.playedWhite
            ? const Color(0xFFE8E8E8)
            : context.chessColors.isLight
            ? context.chessColors.secondary
            : context.chessColors.hover;
    final foreground =
        cell.isOngoing || cell.isConflicted
            ? context.chessColors.secondary
            : cell.playedWhite
            ? kBlack2Color
            : kWhiteColor;
    return FTheme(
      data: context.chessColors.forui,
      child: FPopover(
        controller: _controller,
        childAnchor: Alignment.topCenter,
        popoverAnchor: Alignment.bottomCenter,
        spacing: const FPortalSpacing(6),
        hideRegion: FPopoverHideRegion.anywhere,
        popoverBuilder:
            (context, _) => MouseRegion(
              onEnter: (_) => runAfterPointerEvent(_show),
              onExit: (_) => runAfterPointerEvent(_hideLater),
              child: Container(
                padding: const EdgeInsets.all(10),
                constraints: BoxConstraints(
                  maxWidth: math.min(
                    420,
                    MediaQuery.sizeOf(context).width - 24,
                  ),
                ),
                decoration: BoxDecoration(
                  color: context.chessColors.panel,
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: context.chessColors.divider),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (cell.isConflicted)
                      Text(
                        TournamentStandingsRoundCell.conflictMessage,
                        style: TextStyle(
                          color: context.chessColors.secondary,
                          fontSize: 11,
                        ),
                      ),
                    if (!cell.isConflicted)
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (cell.opponentRank != null) ...[
                            Text(
                              '#${cell.opponentRank}',
                              style: TextStyle(
                                color: context.chessColors.secondary,
                              ),
                            ),
                            const SizedBox(width: 6),
                          ],
                          if ((cell.opponentFed ?? '').isNotEmpty) ...[
                            FederationFlag(
                              federation: cell.opponentFed!,
                              width: 20,
                              height: 14,
                            ),
                            const SizedBox(width: 6),
                          ],
                          if ((cell.opponentTitle ?? '').isNotEmpty) ...[
                            Text(
                              cell.opponentTitle!,
                              style: TextStyle(
                                color: context.chessColors.accent,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(width: 5),
                          ],
                          Flexible(
                            child: Text(
                              cell.opponentName,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: context.chessColors.foreground,
                              ),
                            ),
                          ),
                          if ((cell.opponentRating ?? 0) > 0) ...[
                            const SizedBox(width: 5),
                            Text(
                              '(${cell.opponentRating})',
                              style: TextStyle(
                                color: context.chessColors.secondary,
                              ),
                            ),
                          ],
                        ],
                      ),
                    if (cell.nonPlayed)
                      Padding(
                        padding: EdgeInsets.only(top: 5),
                        child: Text(
                          'NP',
                          style: TextStyle(
                            color: context.chessColors.secondary,
                            fontSize: 11,
                          ),
                        ),
                      ),
                    if (cell.recordedGame == null && !cell.isConflicted)
                      Padding(
                        padding: EdgeInsets.only(top: 6),
                        child: Text(
                          'Only the result is available.',
                          style: TextStyle(
                            color: context.chessColors.secondary,
                            fontSize: 11,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
        child: MouseRegion(
          onEnter: (_) {
            if (!scrollHoverSuppressed) runAfterPointerEvent(_show);
          },
          onHover: (_) {
            if (!scrollHoverSuppressed &&
                !_controller.status.isForwardOrCompleted) {
              runAfterPointerEvent(_show);
            }
          },
          onExit: (_) {
            if (_controller.status.isForwardOrCompleted || _dismiss != null) {
              runAfterPointerEvent(_hideLater);
            }
          },
          child: Semantics(
            button: true,
            label:
                cell.isConflicted
                    ? TournamentStandingsRoundCell.conflictMessage
                    : '${cell.opponentName}: ${cell.resultText}${cell.nonPlayed ? ' NP' : ''}',
            child: Focus(
              onFocusChange: (focused) {
                if (focused) {
                  _show();
                } else {
                  _pinned = false;
                  _hideLater();
                }
              },
              onKeyEvent: (node, event) {
                if (event is! KeyDownEvent) return KeyEventResult.ignored;
                if (event.logicalKey == LogicalKeyboardKey.escape) {
                  _pinned = false;
                  _controller.hide();
                  return KeyEventResult.handled;
                }
                if (event.logicalKey == LogicalKeyboardKey.enter ||
                    event.logicalKey == LogicalKeyboardKey.space) {
                  _activate();
                  return KeyEventResult.handled;
                }
                return KeyEventResult.ignored;
              },
              child: ClickCursor(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: _activate,
                  child: Container(
                    width: 26,
                    height: 26,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: background,
                      border: Border.all(
                        color:
                            cell.playedWhite && !cell.isOngoing
                                ? const Color(0xFFCECECE)
                                : context.chessColors.foreground.withValues(
                                  alpha: .28,
                                ),
                      ),
                    ),
                    child: Text(
                      cell.resultText,
                      style: TextStyle(
                        color: foreground,
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        height: 1,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

String _standingsPoints(String? matchScore) {
  final raw = matchScore?.split('/').first.trim() ?? '';
  if (raw.isEmpty) return '';
  final value = double.tryParse(raw);
  if (value == null) return raw;
  return value == value.roundToDouble()
      ? value.toInt().toString()
      : value.toStringAsFixed(1);
}

String _standingWidgetKey(PlayerStandingModel player) {
  return player.fideId?.toString() ?? _normalizeStandingName(player.name);
}

/// A consultation pair in the standings identity cell: one member a line,
/// each with their own flag and title in the row's styles. Each name is a
/// link to the pair's score card, as the single name is for a player.
class _StandingsPairIdentity extends StatelessWidget {
  const _StandingsPairIdentity({
    super.key,
    required this.pair,
    required this.onOpenScoreCard,
  });

  final ConsultationPair pair;
  final VoidCallback onOpenScoreCard;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final (index, member) in pair.members.indexed) ...[
          if (index > 0) const SizedBox(height: 2),
          Row(
            children: [
              SizedBox(
                width: 26,
                height: 17,
                child: BackfilledFederationFlag(
                  federation: member.fed ?? '',
                  fideId: member.fideId,
                  width: 26,
                  height: 17,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(width: 8),
              if (member.title != null) ...[
                Text(
                  member.title!,
                  style: TextStyle(
                    color: context.chessColors.accent,
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(width: 6),
              ],
              Expanded(
                child: _PlayerNameLink(
                  playerName: member.name,
                  semanticLabel: 'Open ${pair.fullLabel} score card',
                  onTap: onOpenScoreCard,
                ),
              ),
              const SizedBox(width: 10),
            ],
          ),
        ],
      ],
    );
  }
}

class _PlayerNameLink extends StatefulWidget {
  const _PlayerNameLink({
    required this.playerName,
    required this.onTap,
    this.semanticLabel,
  });

  final String playerName;
  final VoidCallback onTap;

  /// Screen-reader text; defaults to opening [playerName]'s score card.
  final String? semanticLabel;

  @override
  State<_PlayerNameLink> createState() => _PlayerNameLinkState();
}

class _PlayerNameLinkState extends State<_PlayerNameLink> {
  bool _hovered = false;
  bool _focused = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final active = _hovered || _focused || _pressed;
    final color =
        _pressed
            ? context.chessColors.accent.withValues(alpha: 0.82)
            : context.chessColors.foreground;

    return Semantics(
      button: true,
      label: widget.semanticLabel ?? 'Open ${widget.playerName} score card',
      child: Focus(
        onFocusChange: (focused) => setState(() => _focused = focused),
        onKeyEvent: (node, event) {
          if (event is! KeyDownEvent) {
            return KeyEventResult.ignored;
          }
          final key = event.logicalKey;
          if (key == LogicalKeyboardKey.enter ||
              key == LogicalKeyboardKey.space) {
            widget.onTap();
            return KeyEventResult.handled;
          }
          return KeyEventResult.ignored;
        },
        child: ClickCursor(
          child: MouseRegion(
            onEnter: (_) {
              if (!scrollHoverSuppressed && !_hovered) {
                setState(() => _hovered = true);
              }
            },
            onHover: (_) {
              if (!scrollHoverSuppressed && !_hovered) {
                setState(() => _hovered = true);
              }
            },
            onExit: (_) {
              if (_hovered || _pressed) {
                setState(() {
                  _hovered = false;
                  _pressed = false;
                });
              }
            },
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: widget.onTap,
              onTapDown: (_) => setState(() => _pressed = true),
              onTapUp: (_) => setState(() => _pressed = false),
              onTapCancel: () => setState(() => _pressed = false),
              child: Text(
                widget.playerName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: color,
                  fontSize: 14,
                  fontWeight: FontWeight.w500,
                  decoration:
                      active ? TextDecoration.underline : TextDecoration.none,
                  decorationColor: context.chessColors.accent,
                  decorationThickness: 1.2,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
