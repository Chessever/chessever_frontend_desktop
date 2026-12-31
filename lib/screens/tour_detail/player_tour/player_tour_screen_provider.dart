import 'package:chessever/screens/standings/player_standing_sections_provider.dart';
import 'dart:async';
import 'dart:math' as math;

import 'package:chessever/repository/supabase/game/game_repository.dart';
import 'package:chessever/repository/supabase/game/games.dart';
import 'package:chessever/repository/supabase/supabase.dart';
import 'package:chessever/repository/supabase/tour/tour_repository.dart';
import 'package:chessever/repository/local_storage/favorite/favourate_standings_player_services.dart';
import 'package:chessever/repository/supabase/tour/tour.dart';
import 'package:chessever/screens/standings/player_standing_model.dart';
import 'package:chessever/desktop/events/watched_games.dart'
    show onlineRatingsOfCards;
import 'package:chessever/desktop/events/what_to_watch_games.dart'
    show watchPlayerKey;
import 'package:chessever/screens/standings/utils/fide_rating_change.dart';
import 'package:chessever/screens/group_event/model/tour_detail_view_model.dart';
import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever/screens/tour_detail/games_tour/providers/games_tour_provider.dart';
import 'package:chessever/screens/tour_detail/games_tour/providers/games_tour_screen_provider.dart';
import 'package:chessever/screens/tour_detail/games_tour/providers/on_screen_tours.dart';
import 'package:chessever/screens/tour_detail/official_round_results_provider.dart';
import 'package:chessever/screens/tour_detail/provider/tour_detail_mode_provider.dart';
import 'package:chessever/screens/tour_detail/provider/tour_detail_screen_provider.dart';
import 'package:chessever/services/official_round_results.dart';
import 'package:chessever/utils/broadcast_custom_scoring.dart';
import 'package:flutter/foundation.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

const Duration kStandingsFideEnrichmentTimeout = Duration(seconds: 2);

/// How long an open page keeps the ratings it has read.
const Duration kStandingsFideEloLifetime = Duration(hours: 6);

/// Most list rows the standings read again to tell a forfeit from a played
/// game. The busiest section of the last 90 days had 223 such rows.
const int kStandingsUnplayedCheckLimit = 300;

@visibleForTesting
bool shouldFetchStandingsFideEnrichment({
  required int loadedGameCount,
  required int fideIdCount,
}) {
  return loadedGameCount > 0 && fideIdCount > 0;
}

/// Provides player standings for the tournament detail "Players" tab.
/// Uses [AutoDisposeAsyncNotifier] so the heavy computation only runs when needed
/// and automatically refreshes when any dependency changes.
/// Provides a merged list of games for the tournament, automatically combining
/// games across pagination-purposed categories (e.g. "Boards 1-66" and "Boards 67-126").
/// This ensures components like the ScoreCardScreen have the full context.
final mergedTournamentGamesProvider = AutoDisposeProvider<List<GamesTourModel>>(
  (ref) => ref.watch(_retainedMergedTournamentGamesProvider),
);

final _retainedMergedTournamentGamesProvider = AutoDisposeNotifierProvider<
  _RetainedMergedTournamentGamesNotifier,
  List<GamesTourModel>
>(_RetainedMergedTournamentGamesNotifier.new);

typedef MergedTournamentGamesSourceState =
    ({
      AsyncValue<TourDetailViewModel> tourDetail,
      AsyncValue<GamesScreenModel> gamesTour,
    });

@visibleForTesting
final mergedTournamentGamesSourceProvider =
    Provider.autoDispose<MergedTournamentGamesSourceState>((ref) {
      return (
        tourDetail: ref.watch(tourDetailScreenProvider),
        gamesTour: ref.watch(gamesTourScreenProvider),
      );
    });

class _RetainedMergedTournamentGamesNotifier
    extends AutoDisposeNotifier<List<GamesTourModel>> {
  List<GamesTourModel> _lastSnapshot = const [];

  @override
  List<GamesTourModel> build() {
    final sources = ref.watch(mergedTournamentGamesSourceProvider);
    final tourDetailAsync = sources.tourDetail;
    final gamesTourAsync = sources.gamesTour;

    if (tourDetailAsync.isLoading ||
        tourDetailAsync.hasError ||
        gamesTourAsync.isLoading ||
        gamesTourAsync.hasError) {
      return _lastSnapshot;
    }

    final tourDetail = tourDetailAsync.requireValue;
    final aboutTourModel = tourDetail.aboutTourModel;
    if (aboutTourModel.id.isEmpty) {
      _lastSnapshot = const [];
      return _lastSnapshot;
    }

    final primaryCatalog = ref.watch(
      completeGamesTourProvider(aboutTourModel.id),
    );
    if (!primaryCatalog.hasValue) return _lastSnapshot;

    bool isPaginationCategory(String name) {
      return RegExp(
        r'Boards?\s+\d+[\-\+]?\d*\+?$',
        caseSensitive: false,
      ).hasMatch(name);
    }

    String getCategoryBaseName(String name) {
      return name
          .replaceAll(
            RegExp(r'\s*Boards?\s+\d+[\-\+]?\d*\+?$', caseSensitive: false),
            '',
          )
          .trim();
    }

    final allGames = <GamesTourModel>[];

    if (isPaginationCategory(aboutTourModel.name)) {
      final baseName = getCategoryBaseName(aboutTourModel.name);
      final relatedTours =
          tourDetail.tours
              .where(
                (t) =>
                    isPaginationCategory(t.tour.name) &&
                    getCategoryBaseName(t.tour.name) == baseName,
              )
              .toList();

      if (relatedTours.length > 1) {
        for (final tourModel in relatedTours) {
          final tourGamesAsync = ref.watch(
            completeGamesTourProvider(tourModel.tour.id),
          );
          if (!tourGamesAsync.hasValue) return _lastSnapshot;
          for (final g in tourGamesAsync.requireValue) {
            try {
              allGames.add(GamesTourModel.fromGame(g));
            } catch (_) {}
          }
        }
      } else {
        allGames.addAll(
          _completeTournamentModels(
            screen: gamesTourAsync.requireValue,
            complete: primaryCatalog.requireValue,
          ),
        );
      }
    } else {
      allGames.addAll(
        _completeTournamentModels(
          screen: gamesTourAsync.requireValue,
          complete: primaryCatalog.requireValue,
        ),
      );
    }

    _lastSnapshot = List<GamesTourModel>.unmodifiable(allGames);
    return _lastSnapshot;
  }
}

List<GamesTourModel> _completeTournamentModels({
  required GamesScreenModel screen,
  required List<Games> complete,
}) {
  final screenIsComplete =
      !screen.isSearchMode &&
      screen.gameDisplayMode == GameDisplayMode.all &&
      screen.sourceGameCount == complete.length &&
      screen.gamesTourModels.length == complete.length;
  if (screenIsComplete) return screen.gamesTourModels;

  final models = <GamesTourModel>[];
  for (final game in complete) {
    try {
      models.add(GamesTourModel.fromGame(game));
    } catch (_) {
      // One malformed row must not make all tournament standings disappear.
    }
  }
  return models;
}

/// Search query for the standings tab
final standingsSearchQueryProvider = StateProvider.autoDispose<String>(
  (ref) => '',
);

/// The standings value and the tour scope that produced it.
///
/// Riverpod preserves the previous value while an async provider reloads. The
/// scope must therefore travel with the emitted standings instead of being
/// recomputed independently from the currently selected event.
@immutable
class PlayerTourStandingsSnapshot {
  const PlayerTourStandingsSnapshot({
    this.fromGamesOnly = false,
    this.broadcastId = '',
    this.selectedTourId = '',
    required this.tourIds,
    required this.standings,
  });

  static const empty = PlayerTourStandingsSnapshot(
    tourIds: <String>{},
    standings: <PlayerStandingModel>[],
  );

  final bool fromGamesOnly;
  final String broadcastId;
  final String selectedTourId;
  final Set<String> tourIds;
  final List<PlayerStandingModel> standings;
}

final playerTourStandingsSnapshotProvider = AutoDisposeAsyncNotifierProvider<
  PlayerTourScreenNotifier,
  PlayerTourStandingsSnapshot
>(PlayerTourScreenNotifier.new);

/// List-compatible facade retained for standings UI consumers.
final playerTourScreenProvider =
    Provider.autoDispose<AsyncValue<List<PlayerStandingModel>>>((ref) {
      return ref
          .watch(playerTourStandingsSnapshotProvider)
          .whenData((snapshot) => snapshot.standings);
    });

final tournamentRosterRefreshIntervalProvider = Provider<Duration>(
  (ref) => const Duration(minutes: 1),
);
final tournamentRosterRetryDelayProvider = Provider<Duration>(
  (ref) => const Duration(seconds: 3),
);

/// Quick retries after a failed roster read, each twice as slow as the last.
/// After them the read waits for the ordinary refresh.
const int _rosterQuickRetries = 3;

enum _StandingSnapshotSource { roster, live }

class _StandingSnapshotAccumulator {
  final List<({PlayerStandingModel player, _StandingSnapshotSource source})>
  _players = [];
  final Map<int, int> _indexByFideId = {};
  final Map<String, int> _indexByName = {};
  final Map<String, int> _anonymousIndexByName = {};
  final Set<String> _ambiguousNames = {};

  /// The server's newest table: its row and place for each player here.
  final Map<int, ({PlayerStandingModel player, int place})> _rosterByIndex = {};

  void clear() {
    _players.clear();
    _rosterByIndex.clear();
    _indexByFideId.clear();
    _indexByName.clear();
    _anonymousIndexByName.clear();
    _ambiguousNames.clear();
  }

  List<PlayerStandingModel> merge(
    Iterable<PlayerStandingModel> candidates, {
    required _StandingSnapshotSource source,
  }) {
    if (source == _StandingSnapshotSource.roster) _rosterByIndex.clear();
    for (final (place, candidate) in candidates.indexed) {
      final fideId = _positiveStandingFideId(candidate.fideId);
      final name = _standingSnapshotNormalizeName(candidate.name);
      var index = fideId == null ? null : _indexByFideId[fideId];
      if (index == null &&
          fideId == null &&
          name.isNotEmpty &&
          _ambiguousNames.contains(name)) {
        index = _anonymousIndexByName[name];
      }
      final nameIndex =
          name.isEmpty || _ambiguousNames.contains(name)
              ? null
              : _indexByName[name];
      if (index == null && nameIndex != null) {
        final existingFideId = _positiveStandingFideId(
          _players[nameIndex].player.fideId,
        );
        if (fideId == null ||
            existingFideId == null ||
            fideId == existingFideId) {
          index = nameIndex;
        }
      }

      if (index == null) {
        index = _players.length;
        _players.add((player: candidate, source: source));
        if (fideId == null &&
            name.isNotEmpty &&
            _ambiguousNames.contains(name)) {
          _anonymousIndexByName[name] = index;
        }
      } else {
        final current = _players[index];
        var resolvedPlayer = current.player;
        var resolvedSource = current.source;
        if (_shouldReplaceStandingSnapshot(
          current.player,
          current.source,
          candidate,
          source,
        )) {
          resolvedPlayer = candidate;
          resolvedSource = source;
        }
        final learnedFideId =
            _positiveStandingFideId(resolvedPlayer.fideId) ??
            _positiveStandingFideId(current.player.fideId) ??
            fideId;
        if (_positiveStandingFideId(resolvedPlayer.fideId) == null &&
            learnedFideId != null) {
          resolvedPlayer = resolvedPlayer.copyWith(fideId: learnedFideId);
        }
        _players[index] = (player: resolvedPlayer, source: resolvedSource);
      }
      if (source == _StandingSnapshotSource.roster) {
        _rosterByIndex[index] ??= (player: candidate, place: place);
      }

      if (fideId != null) _indexByFideId[fideId] = index;
      if (name.isNotEmpty && !_ambiguousNames.contains(name)) {
        if (nameIndex != null && nameIndex != index) {
          final previousFideId = _positiveStandingFideId(
            _players[nameIndex].player.fideId,
          );
          final currentFideId = _positiveStandingFideId(
            _players[index].player.fideId,
          );
          if (previousFideId != null &&
              currentFideId != null &&
              previousFideId != currentFideId) {
            _ambiguousNames.add(name);
            _indexByName.remove(name);
          } else {
            _indexByName[name] = index;
          }
        } else {
          _indexByName[name] = index;
        }
      }
    }
    return _ordered();
  }

  /// The rows in table order, each numbered with its place.
  ///
  /// While the server's table has every score shown here, its order and ranks
  /// stand as they are: it applies the event's own tiebreaks. When a result is
  /// ahead of it, points decide, and it still separates players on equal
  /// points, so ties do not swap back and forth between the two sources.
  List<PlayerStandingModel> _ordered() {
    const last = 1 << 30;
    int rosterRank(int index) =>
        _rosterByIndex[index]?.player.overallRank ?? last;

    final rosterIsCurrent =
        _rosterByIndex.values.any((row) => row.player.overallRank != null) &&
        _players.indexed.every((entry) {
          final roster = _rosterByIndex[entry.$1]?.player.matchScore;
          final shown = entry.$2.player.matchScore;
          return _rosterByIndex.containsKey(entry.$1) &&
              _standingSnapshotPoints(roster) ==
                  _standingSnapshotPoints(shown) &&
              _standingSnapshotPlayed(roster) == _standingSnapshotPlayed(shown);
        });

    final order = List<int>.generate(_players.length, (index) => index);
    if (rosterIsCurrent) {
      order.sort(
        (a, b) => _rosterByIndex[a]!.place.compareTo(_rosterByIndex[b]!.place),
      );
    } else {
      order.sort((a, b) {
        final first = _players[a].player;
        final second = _players[b].player;
        final byPoints = _standingSnapshotPoints(
          second.matchScore,
        ).compareTo(_standingSnapshotPoints(first.matchScore));
        if (byPoints != 0) return byPoints;
        final byRoster = rosterRank(a).compareTo(rosterRank(b));
        if (byRoster != 0) return byRoster;
        final byRow = (first.overallRank ?? last).compareTo(
          second.overallRank ?? last,
        );
        return byRow != 0 ? byRow : a.compareTo(b);
      });
    }

    return List<PlayerStandingModel>.unmodifiable([
      for (final (position, index) in order.indexed)
        _players[index].player.copyWith(
          overallRank:
              (rosterIsCurrent
                  ? _rosterByIndex[index]!.player.overallRank
                  : null) ??
              position + 1,
        ),
    ]);
  }
}

int? _positiveStandingFideId(int? fideId) {
  return fideId != null && fideId > 0 ? fideId : null;
}

String _standingSnapshotNormalizeName(String name) => name
    .toLowerCase()
    .replaceAll(RegExp(r'[^a-z0-9]+'), ' ')
    .trim()
    .replaceAll(RegExp(r'\s+'), ' ');

bool _shouldReplaceStandingSnapshot(
  PlayerStandingModel current,
  _StandingSnapshotSource currentSource,
  PlayerStandingModel candidate,
  _StandingSnapshotSource candidateSource,
) {
  final currentPlayed = _standingSnapshotPlayed(current.matchScore);
  final candidatePlayed = _standingSnapshotPlayed(candidate.matchScore);
  if (candidatePlayed != currentPlayed) return candidatePlayed > currentPlayed;
  if (candidateSource == _StandingSnapshotSource.live) return true;
  return currentSource == _StandingSnapshotSource.roster;
}

int _standingSnapshotPlayed(String? score) {
  final parts = score?.replaceAll(RegExp(r'\s+'), '').split('/') ?? const [];
  return parts.length == 2 ? int.tryParse(parts.last) ?? -1 : -1;
}

double _standingSnapshotPoints(String? score) =>
    double.tryParse(score?.split('/').first.trim() ?? '') ?? 0;

/// Refreshable official standings keyed by the immutable tour owned by a Board
/// tab. A tagged live snapshot can update this stream only when it explicitly
/// includes [tourId], so a preserved async value can never leak across events.
final tournamentRosterStandingsProvider = StreamProvider.autoDispose
    .family<List<PlayerStandingModel>, String>((ref, rawTourId) {
      final tourId = rawTourId.trim();
      if (tourId.isEmpty) {
        return Stream.value(const <PlayerStandingModel>[]);
      }

      final officialTour = ref.watch(
        tourDetailScreenProvider.select((value) {
          return value.valueOrNull?.tours
              .where((item) => item.tour.id == tourId)
              .firstOrNull
              ?.tour;
        }),
      );
      final officialInfo = officialTour?.info;
      final selectedSectionId = ref.watch(
        selectedPlayerStandingSectionProvider(tourId),
      );
      final section = selectedOfficialPlayerSection(
        officialInfo?.playerStandingSections ?? const [],
        selectedSectionId,
      );
      final authoritative =
          section != null ||
          officialTour?.usesExternalStandings == true ||
          officialInfo?.standingsSource == 'chess-results';
      final repository = ref.read(tourRepositoryProvider);
      final refreshInterval = ref.read(tournamentRosterRefreshIntervalProvider);
      final retryDelay = ref.read(tournamentRosterRetryDelayProvider);
      // Desktop and web: refresh only while a surface on screen shows the
      // tour. A hidden Board tab keeps this provider alive, and used to read
      // the roster every minute behind Home.
      final onScreenTours = ref.read(onScreenTourRegistryProvider);
      bool tourOnScreen() => onScreenTours?.contains(tourId) ?? true;

      final controller = StreamController<List<PlayerStandingModel>>();
      final accumulator = _StandingSnapshotAccumulator();
      Timer? timer;
      var disposed = false;
      var hasListeners = false;
      var listenerGeneration = 0;
      var rosterAuthoritativelyEmpty = false;
      // The database has no such tour, so asking again cannot help.
      var tourMissing = false;
      var failures = 0;
      List<PlayerStandingModel> gameRows = const [];
      Future<void>? activeRefresh;
      var refreshQueued = false;
      late void Function(Duration delay) schedule;
      late Future<void> Function() refresh;
      // When the next refresh is due, while the tour is off screen.
      DateTime? dueWhileHidden;

      void emit(
        Iterable<PlayerStandingModel> standings, {
        required _StandingSnapshotSource source,
      }) {
        if (disposed) return;
        final rows = standings.toList(growable: false);
        if (source == _StandingSnapshotSource.roster) {
          rosterAuthoritativelyEmpty = rows.isEmpty;
          if (rosterAuthoritativelyEmpty) {
            accumulator.clear();
            // A tour without a roster can still have scored games.
            controller.add(gameRows);
            return;
          }
        } else if (rosterAuthoritativelyEmpty) {
          controller.add(gameRows);
          return;
        }
        if (authoritative) {
          if (source == _StandingSnapshotSource.roster) {
            controller.add(rows);
          }
          return;
        }
        controller.add(accumulator.merge(rows, source: source));
      }

      schedule = (Duration delay) {
        timer?.cancel();
        timer = null;
        dueWhileHidden = null;
        if (disposed || !hasListeners || tourMissing) return;
        if (!tourOnScreen()) {
          dueWhileHidden = DateTime.now().add(delay);
          return;
        }
        timer = Timer(delay, () => unawaited(refresh()));
      };

      Future<void> performRefresh() async {
        final generation = listenerGeneration;
        try {
          final players =
              section?.players ?? await repository.getTourPlayers(tourId);
          if (disposed || !hasListeners || generation != listenerGeneration) {
            return;
          }
          failures = 0;
          if (players == null) {
            tourMissing = true;
            emit(const [], source: _StandingSnapshotSource.roster);
            return;
          }
          emit(
            authoritative
                ? publishedStandingRows(players)
                : players.map(
                  (player) => PlayerStandingModel.fromPlayer(
                    player,
                  ).copyWith(overallRank: player.rank),
                ),
            source: _StandingSnapshotSource.roster,
          );
          schedule(refreshInterval);
        } catch (error, stackTrace) {
          if (disposed || !hasListeners || generation != listenerGeneration) {
            return;
          }
          controller.addError(error, stackTrace);
          schedule(
            failures < _rosterQuickRetries
                ? retryDelay * (1 << failures)
                : refreshInterval,
          );
          failures += 1;
        }
      }

      refresh = () {
        if (disposed || !hasListeners || tourMissing) {
          return Future<void>.value();
        }
        final inFlight = activeRefresh;
        if (inFlight != null) {
          refreshQueued = true;
          return inFlight;
        }

        timer?.cancel();
        final operation = performRefresh();
        activeRefresh = operation;
        unawaited(
          operation.whenComplete(() {
            if (!identical(activeRefresh, operation)) return;
            activeRefresh = null;
            if (refreshQueued && !disposed && hasListeners) {
              refreshQueued = false;
              timer?.cancel();
              unawaited(refresh());
            }
          }),
        );
        return operation;
      };

      ref.listen<AsyncValue<PlayerTourStandingsSnapshot>>(
        playerTourStandingsSnapshotProvider,
        (previous, next) {
          final snapshot = next.valueOrNull;
          gameRows =
              snapshot != null &&
                      snapshot.fromGamesOnly &&
                      snapshot.tourIds.singleOrNull == tourId
                  ? snapshot.standings
                  : const [];
          if (snapshot != null && snapshot.tourIds.contains(tourId)) {
            emit(snapshot.standings, source: _StandingSnapshotSource.live);
          }
        },
        fireImmediately: true,
      );

      void pauseRefresh() {
        if (!hasListeners) return;
        hasListeners = false;
        listenerGeneration += 1;
        timer?.cancel();
        refreshQueued = false;
      }

      void resumeRefresh() {
        if (disposed || hasListeners) return;
        hasListeners = true;
        listenerGeneration += 1;
        unawaited(refresh());
      }

      final stopOnScreenListener = onScreenTours?.listen(tourId, () {
        if (disposed || !hasListeners) return;
        if (!tourOnScreen()) {
          // Leaving the screen: keep the due time, drop the timer.
          if (timer != null) {
            timer!.cancel();
            timer = null;
            dueWhileHidden ??= DateTime.now().add(refreshInterval);
          }
          return;
        }
        final due = dueWhileHidden;
        if (due == null) return;
        final wait = due.difference(DateTime.now());
        schedule(wait.isNegative ? Duration.zero : wait);
      });

      controller.onListen = resumeRefresh;
      controller.onCancel = pauseRefresh;
      ref.onCancel(pauseRefresh);
      ref.onResume(resumeRefresh);
      ref.onDispose(() {
        disposed = true;
        hasListeners = false;
        listenerGeneration += 1;
        refreshQueued = false;
        timer?.cancel();
        stopOnScreenListener?.call();
        unawaited(controller.close());
      });
      return controller.stream;
    });

@visibleForTesting
Set<String> resolveActiveStandingTourIds({
  required String selectedTourId,
  required String selectedTourName,
  required Iterable<({String id, String name})> tours,
}) {
  if (selectedTourId.trim().isEmpty) return const <String>{};
  final ids = <String>{selectedTourId};
  if (!_isStandingPaginationCategory(selectedTourName)) {
    return Set.unmodifiable(ids);
  }
  final baseName = _standingCategoryBaseName(selectedTourName);
  for (final tour in tours) {
    if (_isStandingPaginationCategory(tour.name) &&
        _standingCategoryBaseName(tour.name) == baseName) {
      ids.add(tour.id);
    }
  }
  return Set.unmodifiable(ids);
}

bool _isStandingPaginationCategory(String name) {
  return RegExp(
    r'Boards?\s+\d+[\-\+]?\d*\+?$',
    caseSensitive: false,
  ).hasMatch(name);
}

String _standingCategoryBaseName(String name) {
  return name
      .replaceAll(
        RegExp(r'\s*Boards?\s+\d+[\-\+]?\d*\+?$', caseSensitive: false),
        '',
      )
      .trim();
}

/// Rows of a published (official) table in published order. Roster players
/// the source does not rank — byes, withdrawals, feed-only names — are not
/// official rows; ranking them by list position would invent places.
@visibleForTesting
List<PlayerStandingModel> publishedStandingRows(
  Iterable<TournamentPlayer> players,
) {
  final ranked =
      players
          .where(
            (p) =>
                p.rank != null &&
                p.rank! > 0 &&
                p.score != null &&
                p.score!.isFinite,
          )
          .indexed
          .toList()
        ..sort((a, b) {
          final byRank = a.$2.rank!.compareTo(b.$2.rank!);
          return byRank == 0 ? a.$1.compareTo(b.$1) : byRank;
        });
  return [
    for (final (_, player) in ranked)
      PlayerStandingModel.fromPlayer(player).copyWith(overallRank: player.rank),
  ];
}

List<PlayerStandingModel> assignOverallRanks(
  List<PlayerStandingModel> standings,
) {
  return [
    for (var i = 0; i < standings.length; i++)
      standings[i].copyWith(overallRank: standings[i].overallRank ?? i + 1),
  ];
}

List<PlayerStandingModel> filterStandingsByQuery(
  List<PlayerStandingModel> standings,
  String rawQuery,
) {
  final query = _normalizeStandingSearch(rawQuery);
  if (query.isEmpty) return standings;

  return standings
      .where((player) {
        final searchable = [
          player.name,
          player.title ?? '',
          player.countryCode,
        ].join(' ');
        return _matchesStandingSearch(searchable, query);
      })
      .toList(growable: false);
}

String _normalizeStandingSearch(String value) {
  return value
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9]+'), ' ')
      .trim()
      .split(RegExp(r'\s+'))
      .where((part) => part.isNotEmpty)
      .join(' ');
}

bool _matchesStandingSearch(String value, String normalizedQuery) {
  final normalizedValue = _normalizeStandingSearch(value);
  if (normalizedValue.isEmpty) return false;
  if (normalizedValue.contains(normalizedQuery)) return true;

  final queryTokens = normalizedQuery.split(' ');
  return queryTokens.every(normalizedValue.contains);
}

/// Score / played resolution policy:
///
///   Lichess (and chess-results) ship a per-player `score` that already
///   accounts for custom scoring (e.g. Norway Chess 3-1-0 + armageddon 1.5)
///   and any other rules we can't reproduce from raw `1/0/½` outcomes. So
///   whenever the source value is present and not demonstrably stale, surface
///   it verbatim. "Stale" = the loaded game feed proves more finished games
///   than the source row claims; in that case we trust the live calculation.
///
///   A row the organizer's published table ranks ([officialRow]) is never
///   stale by that measure: chess-results leaves forfeits out of a team
///   event's player list, and name matching can hand one player a namesake's
///   games, so "more finished games" does not mean a newer score there.
@visibleForTesting
({double? score, int played}) resolveStandingScore({
  required double? sourceScore,
  required int sourcePlayed,
  required double calculatedScore,
  required int calculatedPlayed,
  bool officialRow = false,
}) {
  // No source score: trust the live calculation.
  if (sourceScore == null) {
    return (score: calculatedScore, played: calculatedPlayed);
  }
  if (officialRow) {
    return (score: sourceScore, played: sourcePlayed);
  }
  // Stale-source guard (preserved from main): when the loaded game feed proves
  // more finished games than the source row claims, the source score is lagging
  // behind, so trust the live calculation instead.
  if (calculatedPlayed > sourcePlayed) {
    return (score: calculatedScore, played: calculatedPlayed);
  }
  // Broadcast standings scores can be custom event points (Norway Chess: a
  // classical win is 3 points). Preserve the source score and use the loaded
  // games only to keep the played count fresh.
  return resolveBroadcastStandingScore(
    sourceScore: sourceScore,
    sourcePlayed: sourcePlayed,
    calculatedScore: calculatedScore,
    calculatedPlayed: calculatedPlayed,
    preserveSourceScore: true,
  );
}

/// Whether a roster row carries the organizer's own rank and score, i.e. the
/// tour's standings come from the published table and the table lists this
/// player.
@visibleForTesting
bool isOfficialStandingRow({
  required bool useExternalOrder,
  required int? rank,
  required double? score,
}) => useExternalOrder && rank != null && score != null;

/// A published table owns its membership, as on chess-results.com and mobile.
/// Feed players it does not list are dropped, so they get no invented rank
/// and add no game-derived tiebreak columns. A table with no ranked row yet
/// is not published, and keeps every player.
@visibleForTesting
List<TournamentPlayer> publishedTableMembers(
  List<TournamentPlayer> players, {
  required bool useExternalOrder,
  required bool singleTourScope,
}) {
  bool official(TournamentPlayer p) => isOfficialStandingRow(
    useExternalOrder: useExternalOrder && singleTourScope,
    rank: p.rank,
    score: p.score,
  );
  if (!players.any(official)) return players;
  return players.where(official).toList(growable: false);
}

/// Whether to skip the client-side resort and trust the server-supplied order.
///
/// Two sources qualify: chess-results tours (`useExternalOrder`) and Lichess
/// broadcasts that ship a per-player `rank` for every player. Either source
/// applies the official tournament tiebreaks (DE/SB/KS, etc.) which we
/// cannot reproduce. We still fall back to client sort when the feed proves
/// the source order is stale.
@visibleForTesting
bool shouldPreserveExternalStandingOrder({
  required bool useExternalOrder,
  required bool hasUniversalRank,
  required bool hasStaleExternalScores,
}) {
  if (hasStaleExternalScores) return false;
  return useExternalOrder || hasUniversalRank;
}

/// Result-affecting signature of a tour's games. Watching
/// `gamesTourProvider(tourId).select(standingsGamesSignature)` rebuilds on new
/// games, result changes and team labels, not on clock or move ticks.
String standingsGamesSignature(AsyncValue<List<Games>> gamesAsync) =>
    _standingsGamesSignature(gamesAsync);

String _standingsGamesSignature(AsyncValue<List<Games>> gamesAsync) {
  final games = gamesAsync.valueOrNull;
  if (games == null) {
    return gamesAsync.isLoading ? 'loading' : 'error';
  }

  return games
      .map((game) {
        final playersSignature =
            game.players?.map(_standingsPlayerSignature).join('~') ?? '';
        return [
          game.id,
          game.roundId,
          game.tourId,
          game.status ?? '',
          game.boardNr ?? '',
          game.timeControl ?? '',
          // The rating list is read from the section's clock, label and
          // name too.
          game.timeControlText ?? '',
          game.fideTimeControl ?? '',
          game.sectionName ?? '',
          playersSignature,
        ].join('|');
      })
      .join('||');
}

String _standingsPlayerSignature(Player player) {
  return [
    player.name,
    player.title,
    player.rating,
    player.fideId,
    player.fed,
    player.team,
  ].join(':');
}

class PlayerTourScreenNotifier
    extends AutoDisposeAsyncNotifier<PlayerTourStandingsSnapshot> {
  @override
  Future<PlayerTourStandingsSnapshot> build() async {
    // Keep provider alive while the page is visible to avoid eager disposal
    ref.keepAlive();

    // build() intentionally does not watch
    // `standingsSearchQueryProvider`. The full ranked standings are
    // recomputed only when the tour / games / broadcast change; search
    // filtering is applied cheaply in-widget so typing doesn't re-run the
    // (expensive) FIDE-Elo fetch and enrichment pass on every keystroke.
    final selectedBroadcast = ref.watch(selectedBroadcastModelProvider);

    if (selectedBroadcast == null || selectedBroadcast.id.isEmpty) {
      return PlayerTourStandingsSnapshot.empty;
    }

    final tourDetailAsync = ref.watch(tourDetailScreenProvider);
    if (tourDetailAsync.hasError) {
      final last = _previousForBroadcast(selectedBroadcast.id);
      if (last != null) {
        return last;
      }
      Error.throwWithStackTrace(
        tourDetailAsync.error!,
        tourDetailAsync.stackTrace ?? StackTrace.current,
      );
    }

    final tourDetail = tourDetailAsync.valueOrNull;
    if (tourDetail == null) {
      return _previousForBroadcast(selectedBroadcast.id) ??
          PlayerTourStandingsSnapshot.empty;
    }
    final aboutTourModel = tourDetail.aboutTourModel;
    if (aboutTourModel.id.isEmpty) {
      return _previousFor(
            broadcastId: selectedBroadcast.id,
            tourId: aboutTourModel.id,
          ) ??
          PlayerTourStandingsSnapshot.empty;
    }

    // Detect if this is a pagination-purposed category (e.g. "Boards 1-66")
    final List<TourModel> relatedTours;
    if (_isPaginationCategory(aboutTourModel.name)) {
      final baseName = _getCategoryBaseName(aboutTourModel.name);
      relatedTours =
          tourDetail.tours
              .where(
                (t) =>
                    _isPaginationCategory(t.tour.name) &&
                    _getCategoryBaseName(t.tour.name) == baseName,
              )
              .toList();
    } else {
      relatedTours =
          tourDetail.tours
              .where((e) => e.tour.id == aboutTourModel.id)
              .toList();
    }

    final catalogs = [
      for (final tour in relatedTours)
        ref.watch(completeGamesTourFutureProvider(tour.tour.id).future),
    ];
    final allGames = <GamesTourModel>[];
    for (final games in await Future.wait(catalogs)) {
      for (final game in games) {
        try {
          allGames.add(GamesTourModel.fromGame(game));
        } catch (_) {
          // Skip malformed rows to keep standings resilient during live ingest.
        }
      }
    }

    final allPlayers = <TournamentPlayer>[];
    for (final tourModel in relatedTours) {
      allPlayers.addAll(tourModel.tour.players);
    }

    final sections =
        relatedTours.length == 1
            ? relatedTours.first.tour.info.playerStandingSections
            : const <OfficialPlayerSection>[];
    final section = selectedOfficialPlayerSection(
      sections,
      ref.watch(selectedPlayerStandingSectionProvider(aboutTourModel.id)),
    );
    if (section != null) {
      allPlayers
        ..clear()
        ..addAll(section.players);
    }
    final scopedGames =
        section == null
            ? allGames
            : scopeOfficialSectionGames(section, allGames);

    // Trust the server-side standings order only when scope is a single tour
    // that the data hub has flagged as canonically sorted (currently from
    // chess-results.com). Multi-tour pagination categories (e.g. "Boards 1-66"
    // + "Boards 67-126") interleave players from independent standings. In
    // that case, fall back to client-side sort.
    final useExternalOrder =
        relatedTours.length == 1 &&
        (section != null || relatedTours.first.tour.usesExternalStandings);

    // Reuse the card's verified pairings only for sections with result-only
    // candidates. Keep the first standings render independent of this read.
    final doubtfulTours = {
      for (final game in scopedGames)
        if (game.gameStatus.isFinished &&
            !game.hasStarted &&
            !game.isDoubleForfeit)
          game.tourId,
    };
    final official = <OfficialRoundResults>[
      for (final model in relatedTours)
        if (doubtfulTours.contains(model.tour.id) &&
            chessResultsEventKey(model.tour.info.standings) != null)
          ...?ref.watch(
            officialRoundResultsProvider(
              model.tour.id,
            ).select((data) => data.valueOrNull),
          ),
    ];
    final builtStandings = await _buildStandingsFromData(
      tournamentPlayers: allPlayers,
      gamesTourModels: scopedGames,
      officialResults: official,
      useExternalOrder: useExternalOrder,
      singleTourScope: relatedTours.length == 1,
    );

    if (builtStandings.isEmpty) {
      return _previousFor(
            broadcastId: selectedBroadcast.id,
            tourId: aboutTourModel.id,
          ) ??
          PlayerTourStandingsSnapshot.empty;
    }

    // Assign 1-based ranks in unfiltered order. These stay attached to each
    // player so in-widget filter preserves the overall standing position.
    final rankedStandings = assignOverallRanks(builtStandings);
    return PlayerTourStandingsSnapshot(
      broadcastId: selectedBroadcast.id,
      selectedTourId: aboutTourModel.id,
      tourIds: {for (final tour in relatedTours) tour.tour.id},
      fromGamesOnly:
          !useExternalOrder && allPlayers.isEmpty && scopedGames.isNotEmpty,
      standings: rankedStandings,
    );
  }

  PlayerTourStandingsSnapshot? _previousFor({
    required String broadcastId,
    required String tourId,
  }) {
    final previous = state.valueOrNull;
    if (previous == null ||
        previous.broadcastId != broadcastId ||
        previous.selectedTourId != tourId) {
      return null;
    }
    return previous;
  }

  PlayerTourStandingsSnapshot? _previousForBroadcast(String broadcastId) {
    final previous = state.valueOrNull;
    if (previous == null || previous.broadcastId != broadcastId) {
      return null;
    }
    return previous;
  }

  /// Identifies categories like "Boards 1-66", "Boards 67-126", "Boards 252+"
  bool _isPaginationCategory(String name) {
    return _isStandingPaginationCategory(name);
  }

  /// Extracts the base name before the pagination suffix (e.g. "Open | Boards 1-50" -> "Open |")
  String _getCategoryBaseName(String name) {
    return _standingCategoryBaseName(name);
  }

  /// Ratings already read, by FIDE id; null for an id the server does not
  /// know. The standings are built again after every result, and the ratings
  /// change once a month.
  final Map<int, StandingsFideElo?> _fideElo = {};
  DateTime _fideEloSince = DateTime.now();

  Future<Map<int, StandingsFideElo?>> _fetchFideEloBatch(
    Set<int> wanted,
  ) async {
    final now = DateTime.now();
    if (now.difference(_fideEloSince) > kStandingsFideEloLifetime) {
      _fideElo.clear();
      _fideEloSince = now;
    }
    final fideIds = [
      for (final id in wanted)
        if (!_fideElo.containsKey(id)) id,
    ];
    if (fideIds.isEmpty) return _fideElo;
    try {
      final supabase = ref.read(supabaseProvider);
      final rows = await supabase
          .from('chess_players')
          .select(
            'fideid, rating, rapid_rating, blitz_rating, k, rapid_k, blitz_k',
          )
          .inFilter('fideid', fideIds)
          .timeout(kStandingsFideEnrichmentTimeout);

      for (final id in fideIds) {
        _fideElo[id] = null;
      }
      for (final row in rows) {
        final id = row['fideid'];
        if (id is! int) continue;
        _fideElo[id] = StandingsFideElo(
          standard: row['rating'] as int?,
          rapid: row['rapid_rating'] as int?,
          blitz: row['blitz_rating'] as int?,
          standardK: row['k'] as int?,
          rapidK: row['rapid_k'] as int?,
          blitzK: row['blitz_k'] as int?,
        );
      }
    } catch (e) {
      debugPrint('Error fetching FIDE Elo batch: $e');
    }
    return _fideElo;
  }

  Future<List<PlayerStandingModel>> _buildStandingsFromData({
    required List<TournamentPlayer> tournamentPlayers,
    required List<GamesTourModel> gamesTourModels,
    required List<OfficialRoundResults> officialResults,
    required bool useExternalOrder,
    required bool singleTourScope,
  }) async {
    var players = List<TournamentPlayer>.from(tournamentPlayers);

    // Remove duplicates using a composite key (name + fideId + team) to avoid
    // merging similarly named players across different teams.
    final seen = <String>{};
    players =
        players.where((player) {
          final key =
              '${_canonicalName(player.name)}-${player.fideId ?? 0}-${player.team ?? ''}';
          if (seen.contains(key)) return false;
          seen.add(key);
          return true;
        }).toList();

    // Fallback: if tour has no player roster but has games, extract players
    // from the games themselves. This handles tournaments where the upstream
    // source didn't populate the players array (e.g. knockout stages).
    if (players.isEmpty && gamesTourModels.isNotEmpty) {
      final seenKeys = <String>{};
      for (final game in gamesTourModels) {
        for (final card in [game.whitePlayer, game.blackPlayer]) {
          final key = _canonicalName(card.name);
          if (key.isEmpty || seenKeys.contains(key)) continue;
          seenKeys.add(key);
          players.add(
            TournamentPlayer(
              name: card.name,
              federation: card.federation.isNotEmpty ? card.federation : null,
              title: card.title.isNotEmpty ? card.title : null,
              fideId: card.fideId,
              rating: card.rating > 0 ? card.rating : null,
              played: 0,
              team: _nonEmptyTeam(card.team),
            ),
          );
        }
      }
    }

    // Team standings group roster rows by team. Fill a missing roster team
    // label from the player's game card; never override a roster label.
    if (players.any((player) => _nonEmptyTeam(player.team) == null)) {
      final cardTeamByName = <String, String>{};
      for (final game in gamesTourModels) {
        for (final card in [game.whitePlayer, game.blackPlayer]) {
          final team = _nonEmptyTeam(card.team);
          final key = _canonicalName(card.name);
          if (team == null || key.isEmpty) continue;
          cardTeamByName.putIfAbsent(key, () => team);
        }
      }
      if (cardTeamByName.isNotEmpty) {
        players = [
          for (final player in players)
            _nonEmptyTeam(player.team) == null &&
                    cardTeamByName.containsKey(_canonicalName(player.name))
                ? player.copyWith(
                  team: cardTeamByName[_canonicalName(player.name)],
                )
                : player,
        ];
      }
    }

    // Index games by normalized player name
    final gamesByPlayerKey = <String, List<_PlayerGameRef>>{};

    for (final game in gamesTourModels) {
      for (final ref in _expandGameRefs(game)) {
        if (ref.key.isEmpty) continue;
        gamesByPlayerKey.putIfAbsent(ref.key, () => []).add(ref);
      }
    }

    // Batch-fetch FIDE per-time-control ratings + K-factors for every player
    // with a fideId. This lets us apply the authoritative K (e.g. rapid_k=10
    // for someone who hit 2400 in rapid, not the hardcoded 20) instead of
    // guessing. One round-trip, all players at once.
    final fideIds = <int>{};
    for (final player in players) {
      final id = player.fideId;
      if (id != null && id > 0) fideIds.add(id);
    }
    // Also include opponents discovered via gamesByPlayerKey, since the
    // opponent's rating feeds into the expected-score calc.
    for (final game in gamesTourModels) {
      for (final card in [game.whitePlayer, game.blackPlayer]) {
        final id = card.fideId;
        if (id != null && id > 0) fideIds.add(id);
      }
    }
    // A forfeit scores in the event and is not rated. Only players whose
    // source publishes no rating change are estimated here, so only their
    // doubtful rows are read again, beside the ratings below.
    final freshUnplayedRowsRead = _freshRowsForUnplayedCheck([
      for (final player in players)
        if (player.ratingDiff == null)
          ...?gamesByPlayerKey[_canonicalName(player.name)]?.map(
            (ref) => ref.game,
          ),
    ]);
    final fideEloByFideId =
        shouldFetchStandingsFideEnrichment(
              loadedGameCount: gamesTourModels.length,
              fideIdCount: fideIds.length,
            )
            ? await _fetchFideEloBatch(fideIds)
            : const <int, StandingsFideElo?>{};
    final freshUnplayedRows = await freshUnplayedRowsRead;
    final byRound = {for (final round in officialResults) round.roundId: round};
    final unplayed = <String, bool>{};
    bool isUnplayed(GamesTourModel game) => unplayed.putIfAbsent(
      game.gameId,
      () =>
          tournamentGameRecord(
            game,
            fresh: freshUnplayedRows[game.gameId],
            official: officialPairingForGame(game, byRound),
          ) ==
          TournamentGameRecord.unplayed,
    );

    // Enrich player data and compute match results
    final enrichedPlayers = <TournamentPlayer>[];
    var hasStaleExternalScores = false;

    for (final player in players) {
      final key = _canonicalName(player.name);
      final playerGames = gamesByPlayerKey[key] ?? const <_PlayerGameRef>[];
      final referenceCard =
          playerGames.isNotEmpty ? playerGames.first.playerCard : null;

      final updatedPlayer = player.copyWith(
        federation:
            (player.federation?.trim().isNotEmpty ?? false)
                ? player.federation
                : _nonEmpty(referenceCard?.federation) ?? player.federation,
        title:
            (player.title?.trim().isNotEmpty ?? false)
                ? player.title
                : _nonEmpty(referenceCard?.title) ?? player.title,
        rating:
            (player.rating != null && player.rating! > 0)
                ? player.rating
                : _positive(referenceCard?.rating) ?? player.rating,
        fideId:
            (player.fideId != null && player.fideId! > 0)
                ? player.fideId
                : referenceCard?.fideId ?? player.fideId,
      );

      var calculatedScore = 0.0;
      var gamesPlayed = 0;

      for (final gameRef in playerGames) {
        final status = gameRef.game.gameStatus;
        if (status == GameStatus.ongoing || status == GameStatus.unknown) {
          continue;
        }

        gamesPlayed++;
        switch (status) {
          case GameStatus.whiteWins:
            if (gameRef.isWhite) calculatedScore += 1.0;
            break;
          case GameStatus.blackWins:
            if (!gameRef.isWhite) calculatedScore += 1.0;
            break;
          case GameStatus.draw:
            calculatedScore += 0.5;
            break;
          default:
            break;
        }
      }

      // Detect a lagging external standings order. Two cases mark it stale:
      //   - (main) a source score exists but the loaded feed already proves more
      //     finished games than the source row claims, so its ordering lags.
      //   - (custom-scoring) an external-order tour ships no source score for a
      //     player yet the feed has finished games, so the source order can't
      //     reflect them.
      //
      // Neither applies to a published table (`useExternalOrder`) row by row:
      // a ranked row is the organizer's number, and a row the table does not
      // list sorts after it whatever its games say.
      final officialRow = isOfficialStandingRow(
        useExternalOrder: useExternalOrder,
        rank: player.rank,
        score: player.score,
      );
      final outsideOfficialTable = useExternalOrder && player.rank == null;
      if (!officialRow &&
          !outsideOfficialTable &&
          ((player.score != null && gamesPlayed > player.played) ||
              (useExternalOrder &&
                  player.score == null &&
                  gamesPlayed > player.played))) {
        hasStaleExternalScores = true;
      }

      final resolvedScore = resolveStandingScore(
        sourceScore: player.score,
        sourcePlayed: player.played,
        calculatedScore: calculatedScore,
        calculatedPlayed: gamesPlayed,
        officialRow: officialRow,
      );

      enrichedPlayers.add(
        updatedPlayer.copyWith(
          score: resolvedScore.score,
          played: resolvedScore.played,
          ratingDiff:
              updatedPlayer.ratingDiff ??
              standingsFallbackRatingDiff(
                games: [
                  for (final gameRef in playerGames)
                    (game: gameRef.game, isWhite: gameRef.isWhite),
                ],
                playerFideId: updatedPlayer.fideId,
                rosterRating: updatedPlayer.rating,
                fideEloByFideId: fideEloByFideId,
                isUnplayed: isUnplayed,
              ),
        ),
      );
    }

    // Buchholz Cut-1 tiebreaker: sum of opponents' final scores minus the
    // single lowest opponent score. Requires every player's score to be known,
    // so it runs as a second pass after the enrichment loop above.
    final scoreByKey = <String, double>{};
    for (final player in enrichedPlayers) {
      scoreByKey[_canonicalName(player.name)] = player.score ?? 0.0;
    }

    final buchholzByKey = <String, double>{};
    for (final player in enrichedPlayers) {
      final key = _canonicalName(player.name);
      final playerGames = gamesByPlayerKey[key] ?? const <_PlayerGameRef>[];

      final opponentScores = <double>[];
      for (final gameRef in playerGames) {
        final status = gameRef.game.gameStatus;
        if (status == GameStatus.ongoing || status == GameStatus.unknown) {
          continue;
        }
        final opponentCard =
            gameRef.isWhite
                ? gameRef.game.blackPlayer
                : gameRef.game.whitePlayer;
        final opponentKey = _canonicalGameKey(opponentCard.name);
        if (opponentKey.isEmpty) continue;
        opponentScores.add(scoreByKey[opponentKey] ?? 0.0);
      }

      double buchholz;
      if (opponentScores.isEmpty) {
        buchholz = 0.0;
      } else {
        final sum = opponentScores.fold<double>(0.0, (a, b) => a + b);
        final lowest = opponentScores.reduce((a, b) => a < b ? a : b);
        buchholz = sum - lowest;
      }
      buchholzByKey[key] = buchholz;
    }

    // Trust the server-supplied ranking whenever it exists AND scope is a
    // single tour. Lichess applies the tournament's official tiebreak system
    // (Direct Encounter, Sonneborn-Berger, Koya, etc.) which we cannot
    // reproduce client-side. chess-results tours come pre-sorted too
    // (flagged via `useExternalOrder`). Multi-tour pagination scopes concat
    // players from independent standings — ranks collide there, so client
    // sort is the only meaningful order. If any source row is behind the
    // loaded game feed, the order is stale too; re-sort client-side so
    // updated game-derived scores do not appear below lower scores.
    final hasUniversalRank =
        singleTourScope &&
        enrichedPlayers.isNotEmpty &&
        enrichedPlayers.every((p) => p.rank != null);
    final preserveExternalOrder = shouldPreserveExternalStandingOrder(
      useExternalOrder: useExternalOrder,
      hasUniversalRank: hasUniversalRank,
      hasStaleExternalScores: hasStaleExternalScores,
    );
    if (preserveExternalOrder && !useExternalOrder) {
      enrichedPlayers.sort((a, b) {
        final aRank = a.rank ?? 1 << 30;
        final bRank = b.rank ?? 1 << 30;
        if (aRank != bRank) return aRank.compareTo(bRank);
        // Stable tie-break fallback: heavier score wins, then rating.
        final aScore = a.score ?? 0.0;
        final bScore = b.score ?? 0.0;
        if (bScore != aScore) return bScore.compareTo(aScore);
        return (b.rating ?? 0).compareTo(a.rating ?? 0);
      });
    } else if (!preserveExternalOrder) {
      enrichedPlayers.sort((a, b) {
        final aScore = a.score ?? 0.0;
        final bScore = b.score ?? 0.0;
        if (bScore != aScore) return bScore.compareTo(aScore);

        final aBuch = buchholzByKey[_canonicalName(a.name)] ?? 0.0;
        final bBuch = buchholzByKey[_canonicalName(b.name)] ?? 0.0;
        if (bBuch != aBuch) return bBuch.compareTo(aBuch);

        return (b.rating ?? 0).compareTo(a.rating ?? 0);
      });
    }

    final online =
        singleTourScope ? onlineRatingsOfCards(gamesTourModels) : null;
    return publishedTableMembers(
          enrichedPlayers,
          useExternalOrder: useExternalOrder,
          singleTourScope: singleTourScope,
        )
        .map(
          (player) {
            final run = online?.runOf(
              watchPlayerKey(fideId: player.fideId, name: player.name),
            );
            return PlayerStandingModel.fromPlayer(player).copyWith(
              overallRank:
                  useExternalOrder && singleTourScope ? player.rank : null,
              onlineRating: run?.start,
              onlineRatingChange: run?.change,
            );
          },
        )
        .toList();
  }

  /// Normalizes a player's name into a canonical form so that "Magnus Carlsen"
  /// and "Carlsen Magnus" collapse to the same key.
  String _canonicalName(String name) => _canonicalGameKey(name);

  String? _nonEmpty(String? value) =>
      (value != null && value.trim().isNotEmpty) ? value : null;

  int? _positive(int? value) => (value != null && value > 0) ? value : null;

  /// Rows already read again for the unplayed check, by game id.
  final Map<String, GamesTourModel> _unplayedCheckRows = {};

  /// The doubtful rows of [games], read again with their PGN.
  ///
  /// A list row with a result and no reply to White's first move (or no
  /// move at all) may be a forfeit, an unrelayed board, or a row still
  /// holding the position it was loaded with ([unplayedCheckNeedsFreshRow]).
  /// Only the server's row with its PGN can say. The phone loads the PGN of
  /// these rows with its list; here they are few and are read when a rating
  /// change needs them. A read that fails leaves them rated, as before.
  /// Never throws.
  Future<Map<String, GamesTourModel>> _freshRowsForUnplayedCheck(
    Iterable<GamesTourModel> games,
  ) async {
    final doubtful = <String, GamesTourModel>{};
    for (final game in games) {
      if (!unplayedCheckNeedsFreshRow(game)) continue;
      // A read is kept while the list still shows the result it was read for.
      if (_unplayedCheckRows[game.gameId]?.gameStatus == game.gameStatus) {
        continue;
      }
      doubtful[game.gameId] = game;
      if (doubtful.length >= kStandingsUnplayedCheckLimit) break;
    }
    if (doubtful.isNotEmpty) {
      try {
        final rows = await ref
            .read(gameRepositoryProvider)
            .getGamesForUnplayedCheck(doubtful.keys.toList(growable: false))
            .timeout(kStandingsFideEnrichmentTimeout);
        if (_unplayedCheckRows.length > 4 * kStandingsUnplayedCheckLimit) {
          _unplayedCheckRows.clear();
        }
        for (final row in rows) {
          final game = doubtful[row.id];
          if (game == null) continue;
          _unplayedCheckRows[row.id] = gameWithUnplayedCheckRow(game, row);
        }
      } catch (e) {
        debugPrint('Error reading games for the unplayed check: $e');
      }
    }
    return _unplayedCheckRows;
  }
}

/// [game] with the status, position and PGN the server holds for it now.
@visibleForTesting
GamesTourModel gameWithUnplayedCheckRow(
  GamesTourModel game,
  UnplayedCheckRow row,
) {
  final fen = row.fen?.trim() ?? '';
  final lastMove = row.lastMove?.trim() ?? '';
  final pgn = row.pgn ?? '';
  return game.copyWith(
    gameStatus: GameStatus.fromString(row.status),
    isDoubleForfeit:
        GameStatus.fromString(row.status) == GameStatus.bothLost,
    fen: fen,
    clearFen: fen.isEmpty,
    lastMove: lastMove,
    clearLastMove: lastMove.isEmpty,
    pgn: pgn,
    clearPgn: pgn.trim().isEmpty,
  );
}

/// A player's rating change over an event from the list's own games: the
/// fallback when the source publishes none.
///
/// Each game is rated on its own FIDE list ([ratingPoolForGame]), which
/// picks the K and the rating. The event's label is one value for every
/// section, and put a classical section on the rapid list. A game Black never
/// moved in scores in the event and is not rated ([isUnplayed]). Games on
/// more than one list have no single change, so the answer is null then, as
/// it is when no game could be rated.
@visibleForTesting
int? standingsFallbackRatingDiff({
  required Iterable<({GamesTourModel game, bool isWhite})> games,
  required int? playerFideId,
  required int? rosterRating,
  required Map<int, StandingsFideElo?> fideEloByFideId,
  required bool Function(GamesTourModel game) isUnplayed,
}) {
  var total = 0.0;
  var rated = false;
  final pools = <String>{};
  final playerFide =
      playerFideId == null ? null : fideEloByFideId[playerFideId];
  for (final (:game, :isWhite) in games) {
    final status = game.gameStatus;
    if (status == GameStatus.ongoing || status == GameStatus.unknown) continue;
    final pool = normalizedRatingPool(ratingPoolForGame(game));
    pools.add(pool);
    if (isUnplayed(game)) continue;

    final playerCard = isWhite ? game.whitePlayer : game.blackPlayer;
    final opponentCard = isWhite ? game.blackPlayer : game.whitePlayer;
    final playerRating =
        _getPlayerRating(game, playerCard: playerCard, isWhite: isWhite) ??
        (rosterRating != null && rosterRating > 0
            ? rosterRating.toDouble()
            : null);
    final opponentRating = _getPlayerRating(
      game,
      playerCard: opponentCard,
      isWhite: !isWhite,
    );
    if (playerRating == null || opponentRating == null) continue;

    final opponentFideId = opponentCard.fideId;
    final opponentFide =
        opponentFideId != null ? fideEloByFideId[opponentFideId] : null;
    // Prefer FIDE per-time-control rating + K from chess_players.
    // A 2405 standard player can have rapid_k=10 while our old heuristic
    // hardcoded K=20 for rapid: twice the real rating change.
    total += _calculateFideRatingChange(
      playerFide?.getRating(pool)?.toDouble() ?? playerRating,
      opponentFide?.getRating(pool)?.toDouble() ?? opponentRating,
      status,
      isWhite,
      title: playerCard.title,
      timeControl: pool,
      fideK: playerFide?.getK(pool),
    );
    rated = true;
  }
  return rated && pools.length == 1 ? total.round() : null;
}

double? _extractRatingFromPGN(String? pgn, bool isWhite) {
  if (pgn == null || pgn.isEmpty) return null;

  final patterns =
      isWhite
          ? [
            RegExp(r'\[WhiteElo "(\d+(?:\.\d+)?)"\]'),
            RegExp(r'\[WhiteElo (\d+(?:\.\d+)?)\]'),
            RegExp(r'WhiteElo\s+(\d+(?:\.\d+)?)'),
          ]
          : [
            RegExp(r'\[BlackElo "(\d+(?:\.\d+)?)"\]'),
            RegExp(r'\[BlackElo (\d+(?:\.\d+)?)\]'),
            RegExp(r'BlackElo\s+(\d+(?:\.\d+)?)'),
          ];

  for (final pattern in patterns) {
    final match = pattern.firstMatch(pgn);
    if (match != null && match.group(1) != null) {
      final rating = double.tryParse(match.group(1)!);
      if (rating != null && rating > 0) {
        return rating;
      }
    }
  }
  return null;
}

double? _getPlayerRating(
  GamesTourModel game, {
  required PlayerCard playerCard,
  required bool isWhite,
}) {
  if (playerCard.rating > 0) {
    return playerCard.rating.toDouble();
  }

  final pgnRating = _extractRatingFromPGN(game.pgn, isWhite);
  if (pgnRating != null && pgnRating > 0) {
    return pgnRating;
  }

  return null;
}

// Heuristic K-factor fallback used only when FIDE's per-time-control K is
// unavailable. FIDE's authoritative K (sticky 2400 → 10, U18 < 2300 → 40,
// default 20) lives in `chess_players.{k,rapid_k,blitz_k}` and must be
// preferred; see [_calculateFideRatingChange].
int _heuristicKFactor(double rating, {String? title, String? timeControl}) {
  final tc = timeControl?.toLowerCase();
  if (tc == 'rapid' || tc == 'blitz') {
    return 20;
  }

  if (rating >= 2400) {
    return 10;
  }

  if (title != null) {
    final t = title.toUpperCase();
    if (t == 'GM' || t == 'IM') {
      return 10;
    }
  }

  return 20;
}

double _calculateFideRatingChange(
  double playerRating,
  double opponentRating,
  GameStatus gameStatus,
  bool isWhite, {
  String? title,
  String? timeControl,
  int? fideK,
}) {
  double actualScore;

  switch (gameStatus) {
    case GameStatus.whiteWins:
      actualScore = isWhite ? 1.0 : 0.0;
      break;
    case GameStatus.blackWins:
      actualScore = isWhite ? 0.0 : 1.0;
      break;
    case GameStatus.draw:
      actualScore = 0.5;
      break;
    default:
      return 0.0;
  }

  final ratingDiff = (opponentRating - playerRating).clamp(-400.0, 400.0);
  final expectedScore = 1 / (1 + math.pow(10, ratingDiff / 400.0));
  final kFactor =
      fideK ??
      _heuristicKFactor(playerRating, title: title, timeControl: timeControl);
  return kFactor * (actualScore - expectedScore);
}

/// One player's FIDE per-time-control ratings + K-factors, as stored in
/// `chess_players`. Source of truth for Elo change calculations.
@visibleForTesting
class StandingsFideElo {
  const StandingsFideElo({
    this.standard,
    this.rapid,
    this.blitz,
    this.standardK,
    this.rapidK,
    this.blitzK,
  });

  final int? standard;
  final int? rapid;
  final int? blitz;
  final int? standardK;
  final int? rapidK;
  final int? blitzK;

  int? getRating(String timeControl) {
    final tc = timeControl.toLowerCase();
    final raw = switch (tc) {
      'standard' || 'classical' => standard,
      'rapid' => rapid,
      'blitz' => blitz,
      _ => standard,
    };
    if (raw == null || raw <= 0) return null;
    return raw;
  }

  int? getK(String timeControl) {
    final tc = timeControl.toLowerCase();
    final raw = switch (tc) {
      'standard' || 'classical' => standardK,
      'rapid' => rapidK,
      'blitz' => blitzK,
      _ => standardK,
    };
    if (raw == null || raw <= 0) return null;
    return raw;
  }
}

class _PlayerGameRef {
  _PlayerGameRef({
    required this.key,
    required this.game,
    required this.playerCard,
    required this.isWhite,
  });

  final String key;
  final GamesTourModel game;
  final PlayerCard playerCard;
  final bool isWhite;
}

Iterable<_PlayerGameRef> _expandGameRefs(GamesTourModel game) {
  final whiteRef = _PlayerGameRef(
    key: _canonicalGameKey(game.whitePlayer.name),
    game: game,
    playerCard: game.whitePlayer,
    isWhite: true,
  );

  final blackRef = _PlayerGameRef(
    key: _canonicalGameKey(game.blackPlayer.name),
    game: game,
    playerCard: game.blackPlayer,
    isWhite: false,
  );

  return <_PlayerGameRef>[whiteRef, blackRef];
}

final RegExp _whitespace = RegExp(r'\s+');

/// Canonical names by the name as the feed spells it. Standings are worked
/// out again on every live refresh and look each player up many times.
final Map<String, String> _canonicalNames = {};

String _canonicalGameKey(String name) {
  final known = _canonicalNames[name];
  if (known != null) return known;
  if (_canonicalNames.length >= 8192) _canonicalNames.clear();
  return _canonicalNames[name] = _canonicalize(name);
}

String _canonicalize(String name) {
  final normalized = name
      .toLowerCase()
      .replaceAll(',', '')
      .trim()
      .split(_whitespace)
      .where((part) => part.isNotEmpty)
      .join(' ');

  if (normalized.isEmpty) return normalized;

  final parts = normalized.split(' ');
  if (parts.length == 2) {
    final reversed = '${parts[1]} ${parts[0]}';
    return normalized.compareTo(reversed) <= 0 ? normalized : reversed;
  }
  return normalized;
}

/// Version counter to force refreshes when favorites change
final favoritesVersionProvider = StateProvider<int>((ref) => 0);

final tournamentFavoritePlayersProvider =
    FutureProvider<List<PlayerStandingModel>>((ref) async {
      // Watch the version to make this provider reactive to favorite changes
      ref.watch(favoritesVersionProvider);

      final favoritesService = ref.read(favoriteStandingsPlayerService);
      return favoritesService.getFavoritePlayers();
    });

String? _nonEmptyTeam(String? team) {
  final trimmed = team?.trim();
  return trimmed == null || trimmed.isEmpty ? null : trimmed;
}
