import 'dart:async';

import 'package:chessever/desktop/events/what_to_watch.dart';
import 'package:chessever/desktop/events/what_to_watch_games.dart';
import 'package:chessever/desktop/events/what_to_watch_provider.dart';
import 'package:chessever/utils/online_ratings.dart';
import 'package:chessever/repository/supabase/game/game_repository.dart';
import 'package:chessever/screens/countrymen/provider/countrymen_combined_games_provider.dart';
import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever/utils/fide_time_control_pool.dart';
import 'package:flutter/foundation.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// How often the open rounds are asked for new results while the list is on
/// screen. A card on screen takes a loss into account by itself.
const _resultsAgain = Duration(seconds: 30);

/// Who is on fire and unbeaten in one event of a list.
@immutable
class EventMarks {
  const EventMarks({
    required this.pool,
    this.onFire = const {},
    this.unbeaten = const {},
    this.online,
  });

  /// `standard`, `rapid` or `blitz`.
  final String pool;

  /// As [onlineRatingsOf] gives it.
  final EventOnlineRatings? online;

  /// As [playersOnFire] gives it.
  final Map<String, Map<String, int>> onFire;

  /// As [unbeatenPlayers] gives it.
  final Map<int, int> unbeaten;
}

@immutable
class WatchedGamesState {
  const WatchedGamesState({
    this.watch = const WhatToWatchState(pool: null),
    this.events = const {},
  });

  /// The filters and the games each matches, across the events.
  final WhatToWatchState watch;

  /// Tour id to its marks.
  final Map<String, EventMarks> events;
}

/// The filters and marks of the Countrymen games: what an event's own page
/// shows, for a list with games of many events.
///
/// A flame needs every game of an event and the list holds a few, so the
/// results of the events now being played are read once beside it.
final countrymenWatchProvider = StateNotifierProvider.autoDispose
    .family<WatchedGamesNotifier, WatchedGamesState, String?>((
      ref,
      federation,
    ) {
      final repository = ref.read(gameRepositoryProvider);
      final notifier = WatchedGamesNotifier(
        readEvents: (tourIds) async {
          final events = await repository.getEventResults(tourIds);
          return events.map(
            (tourId, games) => MapEntry(
              tourId,
              games.map(watchGameOf).nonNulls.toList(growable: false),
            ),
          );
        },
        readRounds: repository.getRoundResults,
        readShields: readUnbeatenShields,
        readBestRatings: readBestFideRatings,
      );
      ref
        ..listen(
          watchReaderProvider,
          (_, reader) => notifier.setReader(
            // All of them are countrymen here.
            WatchReader(favorites: reader.favorites),
          ),
          fireImmediately: true,
        )
        ..listen(
          countrymenGamesFor(federation).select((state) => state.games),
          (_, games) => notifier.setGames(games),
          fireImmediately: true,
        );
      return notifier;
    });

WatchGame _watchGameOfCard(GamesTourModel game) {
  WatchSide side(PlayerCard player) => WatchSide(
    name: player.name,
    fideId: player.fideId ?? 0,
    rating: player.rating,
    federation: player.federation,
    onlineRating: player.onlineRating,
  );
  return WatchGame(
    id: game.gameId,
    roundId: game.roundId,
    roundStart: game.roundStartsAt ?? game.lastMoveTime,
    white: side(game.whitePlayer),
    black: side(game.blackPlayer),
    whitePoints: whitePointsOf(game.gameStatus),
    played: game.hasStarted,
    lastMoveAt: game.lastMoveTime,
  );
}

/// [onlineRatingsOf] for the games of an event as its lists hold them.
EventOnlineRatings? onlineRatingsOfCards(Iterable<GamesTourModel> games) =>
    games.any((game) => isChessComGame(game.gameId))
        ? onlineRatingsOf([for (final game in games) _watchGameOfCard(game)])
        : null;

typedef _RoundResults = Map<String, ({String status, bool played})>;

class WatchedGamesNotifier extends StateNotifier<WatchedGamesState> {
  WatchedGamesNotifier({
    required this.readEvents,
    required this.readRounds,
    required this.readShields,
    required this.readBestRatings,
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now,
       super(const WatchedGamesState());

  final Future<Map<String, List<WatchGame>>> Function(Iterable<String> tourIds)
  readEvents;
  final Future<_RoundResults> Function(Iterable<String> roundIds) readRounds;
  final Future<Map<int, int>> Function(String pool, Set<int> players)
  readShields;
  final Future<Map<int, int>> Function(Iterable<int> players) readBestRatings;
  final DateTime Function() _now;

  Timer? _timer;
  bool _reading = false;
  WatchReader _reader = const WatchReader();

  /// The list's own games, by event.
  Map<String, List<WatchGame>> _listed = const {};
  final Map<String, String> _pools = {};

  /// Every game of the events that are on, once read.
  final Map<String, List<WatchGame>> _events = {};
  final Set<String> _asked = {};
  final Map<String, Map<int, int>> _shields = {};
  final Map<int, int> _bestRatings = {};
  Map<String, EventMarks> _marks = const {};

  void setReader(WatchReader reader) {
    _reader = reader;
    _publish();
  }

  void setGames(List<GamesTourModel> games) {
    final listed = <String, List<WatchGame>>{};
    for (final game in games) {
      final tourId = game.tourId;
      if (tourId.isEmpty) continue;
      (listed[tourId] ??= []).add(_watchGameOfCard(game));
      _pools[tourId] ??= resolveTourFidePool(
        declared: game.fideTimeControl,
        clockText: game.timeControlText,
        eventLabel: game.timeControl,
        sectionName: game.sectionName,
      );
    }
    _listed = listed;
    _publish();
    unawaited(_readNewEvents());
  }

  /// Picks [filter], or shows every board when it is picked already.
  void toggle(WatchFilter filter) {
    _publish(selected: state.watch.selected == filter ? null : filter);
  }

  /// Follows the results while the list is on screen.
  void setActive(bool active) {
    if (active == (_timer != null)) return;
    _timer?.cancel();
    _timer =
        active
            ? Timer.periodic(_resultsAgain, (_) => unawaited(readResults()))
            : null;
  }

  Future<void> _readNewEvents() async {
    final now = _now();
    final tours = [
      for (final MapEntry(key: tourId, value: games) in _listed.entries)
        if (isCurrentEvent(games, now) && _asked.add(tourId)) tourId,
    ];
    if (tours.isEmpty) return;
    try {
      final events = await readEvents(tours);
      final players = <String, Set<int>>{};
      for (final MapEntry(key: tourId, value: games) in events.entries) {
        final ids = players[_pools[tourId]!] ??= {};
        for (final game in games) {
          for (final side in [game.white, game.black]) {
            if (side.fideId > 0) ids.add(side.fideId);
          }
        }
      }
      final shields = {
        for (final MapEntry(key: pool, value: ids) in players.entries)
          if (ids.isNotEmpty) pool: await readShields(pool, ids),
      };
      final onChessCom = {
        for (final games in events.values) ...chessComPlayers(games),
      };
      final bestRatings =
          onChessCom.isEmpty
              ? const <int, int>{}
              : await readBestRatings(onChessCom);
      if (!mounted) return;
      _bestRatings.addAll(bestRatings);
      _events.addAll(events);
      for (final MapEntry(key: pool, value: found) in shields.entries) {
        _shields[pool] = {...?_shields[pool], ...found};
      }
      _readMarks(tours);
    } catch (error) {
      // No marks for these; the list itself does not need them.
      debugPrint('Watched games: events not read: $error');
      _asked.removeAll(tours);
    }
  }

  /// Asks how the games still being played ended.
  @visibleForTesting
  Future<void> readResults() async {
    if (_reading) return;
    final now = _now();
    final open = {
      for (final games in _events.values)
        for (final game in games)
          if (game.whitePoints == null &&
              !(game.roundStart?.isAfter(now) ?? true) &&
              now.difference(game.roundStart!) < const Duration(hours: 12))
            game.roundId,
    };
    if (open.isEmpty) return;
    _reading = true;
    try {
      final results = await readRounds(open);
      if (!mounted) return;
      final changed = <String>[];
      for (final MapEntry(key: tourId, value: games) in _events.entries) {
        var ended = false;
        final next = [
          for (final game in games)
            if (results[game.id] case final result?
                when game.whitePoints == null)
              if (whitePointsOf(GameStatus.fromString(result.status))
                  case final points?)
                () {
                  ended = true;
                  return game.endedWith(points, played: result.played);
                }()
              else
                game
            else
              game,
        ];
        if (!ended) continue;
        _events[tourId] = next;
        changed.add(tourId);
      }
      if (changed.isNotEmpty) _readMarks(changed);
    } catch (error) {
      debugPrint('Watched games: results not read: $error');
    } finally {
      _reading = false;
    }
  }

  void _readMarks(Iterable<String> tourIds) {
    final now = _now();
    _marks = {
      ..._marks,
      for (final tourId in tourIds)
        if (_events[tourId] case final games?)
          tourId: EventMarks(
            pool: _pools[tourId]!,
            onFire: playersOnFire(games, bestRatings: _bestRatings),
            online: onlineRatingsOf(games),
            unbeaten:
                isCurrentEvent(games, now)
                    ? unbeatenPlayers(
                      games,
                      _shields[_pools[tourId]] ?? const {},
                    )
                    : const {},
          ),
    };
    _publish();
  }

  static const _same = Object();

  void _publish({Object? selected = _same}) {
    if (!mounted) return;
    final matches = <WatchFilter, Set<String>>{};
    for (final MapEntry(key: tourId, value: listed) in _listed.entries) {
      final marks = _marks[tourId];
      final results = {
        for (final game in _events[tourId] ?? const <WatchGame>[])
          game.id: game,
      };
      watchMatchesOfGames(
        [for (final game in listed) results[game.id] ?? game],
        reader: _reader,
        onFire: marks?.onFire ?? const {},
        unbeaten: marks?.unbeaten ?? const {},
      ).forEach((filter, ids) => (matches[filter] ??= {}).addAll(ids));
    }
    state = WatchedGamesState(
      watch: WhatToWatchState(
        pool: null,
        selected:
            identical(selected, _same)
                ? state.watch.selected
                : selected as WatchFilter?,
        matches: matches,
      ),
      events: _marks,
    );
  }

  @override
  void dispose() {
    _timer?.cancel();
    _timer = null;
    super.dispose();
  }
}
