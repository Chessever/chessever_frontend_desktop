import 'dart:async';

import 'package:chessever/desktop/events/event_player_marks.dart';
import 'package:chessever/desktop/events/what_to_watch.dart';
import 'package:chessever/desktop/events/what_to_watch_games.dart';
import 'package:chessever/providers/country_dropdown_provider.dart';
import 'package:chessever/providers/favorite_players_provider.dart';
import 'package:chessever/repository/favorites/models/favorite_player.dart';
import 'package:chessever/repository/local_storage/tournament/games/games_local_storage.dart';
import 'package:chessever/repository/supabase/game/game_repository.dart'
    show GameRepository, gameRepositoryProvider;
import 'package:chessever/repository/supabase/game/games.dart';
import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever/screens/tour_detail/games_tour/providers/games_tour_provider.dart';
import 'package:chessever/utils/fide_time_control_pool.dart';
import 'package:chessever/utils/online_ratings.dart';
import 'package:collection/collection.dart'
    show DeepCollectionEquality, IterableExtension, IterableIntegerExtension;
import 'package:flutter/foundation.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// A round with fewer boards than this is read at a glance.
const whatToWatchMinimumBoards = 12;

/// How often the boards in time trouble are put in order again. Following
/// every second would move boards while somebody looks at them.
const _clockOrderLasts = Duration(seconds: 5);

/// The runs without a loss are only about now: an event that ended says
/// nothing about them.
const _unbeatenIsAbout = Duration(days: 3);

typedef WhatToWatchKey = ({String tabId, String tourId});

/// The players of an event, as FIDE ids in order with commas between them, in
/// one kind of game (`standard`, `rapid` or `blitz`).
typedef UnbeatenKey = ({String pool, String players});

/// The shields of an event's players: FIDE id to games without a loss, over all
/// events. The server lists only runs it checked against FIDE's own games.
final unbeatenShieldsProvider = FutureProvider.autoDispose
    .family<Map<int, int>, UnbeatenKey>((ref, key) async {
      final again = Timer(const Duration(minutes: 20), ref.invalidateSelf);
      ref.onDispose(again.cancel);
      final ids = [
        for (final id in key.players.split(','))
          if (int.tryParse(id) case final id?) id,
      ];
      return readUnbeatenShields(key.pool, ids);
    });

/// As [unbeatenShieldsProvider], once.
Future<Map<int, int>> readUnbeatenShields(
  String pool,
  Iterable<int> fideIds,
) async {
  try {
    return {
      // The ids go into the address, so not all of a big open at once.
      for (final some in fideIds.slices(200))
        for (final row in await Supabase.instance.client
            .from('player_unbeaten_shield')
            .select('fide_id,games')
            .eq('time_class', pool)
            .inFilter('fide_id', some)
            .timeout(const Duration(seconds: 10)))
          if ((row['fide_id'], row['games']) case (
            final num id,
            final num games,
          ))
            id.toInt(): games.toInt(),
    };
  } catch (error) {
    // One filter fewer; the rest do not need it.
    debugPrint('What to watch: shields not read: $error');
    return const {};
  }
}

/// The highest FIDE rating of each of [fideIds], over classical, rapid and
/// blitz. Throws when it cannot be read.
Future<Map<int, int>> readBestFideRatings(Iterable<int> fideIds) async => {
  // The ids go into the address, so not all of a big event at once.
  for (final some in fideIds.slices(200))
    for (final row in await Supabase.instance.client
        .from('chess_players')
        .select('fideid,rating,rapid_rating,blitz_rating')
        .inFilter('fideid', some)
        .timeout(const Duration(seconds: 10)))
      if (row['fideid'] case final num id)
        id.toInt():
            [
              for (final list in const [
                'rating',
                'rapid_rating',
                'blitz_rating',
              ])
                if (row[list] case final num rating) rating.toInt() else 0,
            ].max,
};

/// The FIDE ids of everybody in a chess.com event without its own ratings;
/// nobody of another event, whose flames need no other ratings.
Set<int> chessComPlayers(Iterable<WatchGame> games) => {
  if (isChessComEvent(games) &&
      games.every(
        (game) =>
            game.white.onlineRating == null && game.black.onlineRating == null,
      ))
    for (final game in games)
      for (final side in [game.white, game.black])
        if (side.fideId > 0) side.fideId,
};

/// The chess.com ratings of a chess.com event ([onlineRatingsOf]), from the
/// games its page holds.
final eventOnlineRatingsProvider = Provider.autoDispose
    .family<EventOnlineRatings?, String>((ref, tourId) {
      final games = ref.watch(gamesTourProvider(tourId)).valueOrNull;
      return games == null
          ? null
          : onlineRatingsOf(games.map(watchGameOf).nonNulls.toList());
    });

/// The games of a chess.com event with their players and results, for what
/// shows a few of them.
class _EventResults {
  _EventResults(this._repository, this._tourId, this._keep);

  final GameRepository _repository;
  final String _tourId;

  /// Holds on to what was read for some time after the last question.
  final void Function() _keep;

  static const _fresh = Duration(minutes: 5);

  List<WatchGame> _games = const [];
  DateTime? _readAt;
  Future<void> _before = Future.value();

  /// The games with those of [roundId]; none of an event without chess.com
  /// ratings. One question at a time: the next one may have its answer.
  Future<List<WatchGame>> withRound(String roundId) {
    final answer = _before.then((_) => _withRound(roundId));
    _before = answer.then((_) {}, onError: (_) {});
    return answer;
  }

  Future<List<WatchGame>> _withRound(String roundId) async {
    _keep();
    final readAt = _readAt;
    if (readAt == null) {
      if (!await _repository.hasOnlineRatings(_tourId)) return const [];
    } else if (DateTime.now().difference(readAt) < _fresh &&
        _games.any((game) => game.roundId == roundId)) {
      return _games;
    }
    // A round that is over stays as it was read. The last one may be half
    // here: its other games come later.
    final open = {
      for (final game in _games)
        if (game.whitePoints == null) game.roundId,
      if (_games.isNotEmpty) _games.last.roundId,
    };
    final settled = {
      for (final game in _games)
        if (!open.contains(game.roundId)) game.roundId,
    };
    final read = await _repository.getEventResults([
      _tourId,
    ], settledRoundIds: settled);
    _readAt = DateTime.now();
    return _games = [
      for (final game in _games)
        if (settled.contains(game.roundId)) game,
      ...(read[_tourId] ?? const <Games>[]).map(watchGameOf).nonNulls,
    ]..sort((a, b) => a.id.compareTo(b.id));
  }
}

final _eventResultsProvider = Provider.autoDispose
    .family<_EventResults, String>((ref, tourId) {
      final kept = ref.keepAlive();
      Timer? over;
      ref.onDispose(() => over?.cancel());
      return _EventResults(ref.read(gameRepositoryProvider), tourId, () {
        over?.cancel();
        over = Timer(const Duration(minutes: 30), kept.close);
      });
    });

/// The games of an event whose page or list is open, waited for while they
/// load: a second read would ask for the same ones. Null without a page, or
/// when its games could not be read.
Future<List<Games>?> _gamesOfOpenPage(Ref ref, String tourId) async {
  final container = ref.container;
  // A board and the list beside it begin in one frame, the board first.
  await null;
  final page = gamesTourProvider(tourId);
  if (!container.exists(page)) return null;
  try {
    return await container.read(page.notifier).waitForCompleteCatalog();
  } catch (_) {
    return null;
  }
}

/// The chess.com ratings of a chess.com event for the games of one round shown
/// away from the event's page: on Home, among the Countrymen, on a board opened
/// from there. A game has the rating a player came into it with, so the event
/// is asked again only for a round that began after the last read, and then for
/// the rounds that were not over.
final eventRoundRatingsProvider = FutureProvider.autoDispose
    .family<EventOnlineRatings?, ({String tourId, String roundId})>((
      ref,
      key,
    ) async {
      final container = ref.container;
      final page = await _gamesOfOpenPage(ref, key.tourId);
      if (page != null && page.any((game) => game.roundId == key.roundId)) {
        return onlineRatingsOf(page.map(watchGameOf).nonNulls.toList());
      }
      return onlineRatingsOf(
        await container
            .read(_eventResultsProvider(key.tourId))
            .withRound(key.roundId),
      );
    });

/// The chess.com ratings of the event [tourId] for a game of [roundId]: as the
/// event's own page has them while it is open, else [eventRoundRatingsProvider].
/// Null for an event without them.
EventOnlineRatings? watchEventRatings(
  WidgetRef ref, {
  required String tourId,
  required String roundId,
}) {
  final pageIsRead =
      ref.exists(gamesTourProvider(tourId)) &&
      ref.watch(
        completeGamesTourProvider(tourId).select((games) => games.hasValue),
      );
  return pageIsRead
      ? ref.watch(eventOnlineRatingsProvider(tourId))
      : ref
          .watch(eventRoundRatingsProvider((tourId: tourId, roundId: roundId)))
          .valueOrNull;
}

/// The same for a list with games of several events, by tour id.
Map<String, EventOnlineRatings> watchRatingsOfGames(
  WidgetRef ref,
  Iterable<GamesTourModel> games,
) {
  // The newest round listed: a read for it has the rounds before it too.
  final newest = <String, GamesTourModel>{};
  for (final game in games) {
    if (!isChessComGame(game.gameId) || game.tourId.isEmpty) continue;
    final other = newest[game.tourId];
    if (other == null ||
        (game.roundStartsAt?.isAfter(other.roundStartsAt ?? DateTime(0)) ??
            false)) {
      newest[game.tourId] = game;
    }
  }
  return {
    for (final MapEntry(key: tourId, value: game) in newest.entries)
      if (watchEventRatings(ref, tourId: tourId, roundId: game.roundId)
          case final ratings?)
        tourId: ratings,
  };
}

/// The rating beside [name] on a board or in its list of the event's games:
/// chess.com's in a chess.com event, else [fide].
int watchEventRating(
  WidgetRef ref, {
  required String tourId,
  required String roundId,
  required String gameId,
  int? fideId,
  required String name,
  required int fide,
}) {
  if (!isChessComGame(gameId) || tourId.isEmpty) return fide;
  final ratings = watchEventRatings(ref, tourId: tourId, roundId: roundId);
  return ratings == null
      ? fide
      : onlineRatingIn(
        ratings,
        gameId: gameId,
        player: watchPlayerKey(fideId: fideId, name: name),
      );
}

/// The reader's own side of the filters: who they follow, and their country.
final watchReaderProvider = Provider.autoDispose<WatchReader>((ref) {
  final favorites = ref.watch(favoritePlayersProviderNew).valueOrNull;
  return WatchReader(
    favorites: {
      for (final player in favorites ?? const <FavoritePlayer>[])
        watchPlayerKey(
          fideId: int.tryParse(player.fideId ?? ''),
          name: player.playerName,
        ),
    },
    country: ref.watch(countryDropdownProvider).valueOrNull?.countryCode ?? '',
  );
});

@immutable
class WhatToWatchState {
  const WhatToWatchState({
    this.pool = 'standard',
    this.selected,
    this.matches = const {},
    this.shortestClocks = const [],
    this.onFire = const {},
    this.unbeaten = const {},
  });

  /// `standard`, `rapid` or `blitz`: the event's time control.
  /// Null for a list with games of several events.
  final String? pool;
  final WatchFilter? selected;

  /// Game ids of every filter, across the event's rounds.
  final Map<WatchFilter, Set<String>> matches;

  /// The boards in time trouble, shortest clock first.
  final List<String> shortestClocks;

  /// As [playersOnFire] gives it.
  final Map<String, Map<String, int>> onFire;

  /// As [unbeatenPlayers] gives it.
  final Map<int, int> unbeaten;

  Set<String> gamesOf(WatchFilter filter) => matches[filter] ?? const {};

  @override
  bool operator ==(Object other) =>
      other is WhatToWatchState &&
      other.pool == pool &&
      other.selected == selected &&
      listEquals(other.shortestClocks, shortestClocks) &&
      identical(other.onFire, onFire) &&
      identical(other.unbeaten, unbeaten) &&
      WatchFilter.values.every(
        (filter) => setEquals(other.gamesOf(filter), gamesOf(filter)),
      );

  @override
  int get hashCode => Object.hash(
    pool,
    selected,
    Object.hashAll(shortestClocks),
    identityHashCode(onFire),
    identityHashCode(unbeaten),
    Object.hashAll([
      for (final filter in WatchFilter.values)
        Object.hashAllUnordered(gamesOf(filter)),
    ]),
  );
}

final whatToWatchProvider = StateNotifierProvider.autoDispose.family<
  WhatToWatchNotifier,
  WhatToWatchState,
  WhatToWatchKey
>((ref, key) {
  final notifier = WhatToWatchNotifier();
  ProviderSubscription<AsyncValue<Map<int, int>>>? unbeaten;
  UnbeatenKey? unbeatenKey;
  void readUnbeaten(List<Games> games) {
    final players = {
      for (final game in games)
        for (final player in game.players ?? const <Player>[])
          if (player.fideId > 0) player.fideId,
    };
    final next = (
      pool: _poolOf(games.first),
      players: (players.toList()..sort()).join(','),
    );
    if (players.isEmpty || next == unbeatenKey) return;
    unbeatenKey = next;
    unbeaten?.close();
    unbeaten = ref.listen(unbeatenShieldsProvider(next), (_, shields) {
      if (shields.valueOrNull case final found?) notifier.setShields(found);
    }, fireImmediately: true);
  }

  // Everybody's best rating is read once; who joins later is asked for then.
  final asked = <int>{};
  Future<void> readBestRatings() async {
    final players = notifier.chessComEventPlayers.difference(asked);
    if (players.isEmpty) return;
    asked.addAll(players);
    try {
      notifier.addBestRatings(await readBestFideRatings(players));
    } catch (error) {
      // No flames until the games are read again.
      asked.removeAll(players);
      debugPrint('What to watch: ratings not read: $error');
    }
  }

  ref
    ..listen(
      watchReaderProvider,
      (_, reader) => notifier.setReader(reader),
      fireImmediately: true,
    )
    ..listen(gamesTourProvider(key.tourId), (_, next) {
      final games = next.valueOrNull ?? const <Games>[];
      notifier.setGames(
        games,
        // The first look at an event may hold one round of it.
        complete:
            ref.read(gamesTourProvider(key.tourId).notifier).isCatalogComplete,
      );
      unawaited(readBestRatings());
      if (games.isNotEmpty && notifier.isCurrent) readUnbeaten(games);
    }, fireImmediately: true);
  return notifier;
});

class WhatToWatchNotifier extends StateNotifier<WhatToWatchState> {
  WhatToWatchNotifier({DateTime Function()? now})
    : _now = now ?? DateTime.now,
      super(const WhatToWatchState());

  final DateTime Function() _now;
  final WatchTracker _tracker = WatchTracker();
  Timer? _ticker;

  List<WatchGame> _games = const [];

  /// The games seen here before they had a result.
  final Set<String> _waited = {};
  bool _complete = false;
  String _pool = 'standard';
  WatchReader _reader = const WatchReader();
  Map<int, int> _shields = const {};
  Map<int, int>? _bestRatings;
  Map<int, int> _unbeaten = const {};
  Map<WatchFilter, Set<String>> _gameMatches = const {};
  Map<String, Map<String, int>> _onFire = const {};
  List<String> _shortestClocks = const [];
  DateTime? _orderedAt;

  void setGames(List<Games> games, {bool complete = true}) {
    _tracker.updateBoards(games.map(watchBoardOf).nonNulls);
    final read = games.map(watchGameOf).nonNulls.toList();
    _games = withResultsBeforeMoves(read, waited: _waited, now: _now());
    _waited.addAll([
      for (final game in read)
        if (game.whitePoints == null) game.id,
    ]);
    _complete = complete;
    if (games.isNotEmpty) _pool = _poolOf(games.first);
    _readGames();
  }

  void setReader(WatchReader reader) {
    _reader = reader;
    _readGames();
  }

  void setShields(Map<int, int> shields) {
    _shields = shields;
    _readGames();
  }

  /// As [chessComPlayers] gives it, of the whole event.
  Set<int> get chessComEventPlayers =>
      _complete ? chessComPlayers(_games) : const {};

  void addBestRatings(Map<int, int> ratings) {
    _bestRatings = {...?_bestRatings, ...ratings};
    _readGames();
  }

  /// Puts the clocks in order again now and then while the tab is on screen.
  void setActive(bool active) {
    if (active == (_ticker != null)) return;
    _ticker?.cancel();
    _ticker =
        active ? Timer.periodic(_clockOrderLasts, (_) => _publish()) : null;
  }

  /// Picks [filter], or shows every board when it is picked already.
  void toggle(WatchFilter filter) {
    state = _next(selected: state.selected == filter ? null : filter);
  }

  void _readGames() {
    if (!mounted) return;
    final onFire =
        _complete
            ? playersOnFire(_games, bestRatings: _bestRatings)
            : const <String, Map<String, int>>{};
    // The cards below follow this map, so it changes only with its content.
    if (!const DeepCollectionEquality().equals(onFire, _onFire)) {
      _onFire = onFire;
    }
    final unbeaten =
        isCurrent ? unbeatenPlayers(_games, _shields) : const <int, int>{};
    if (!mapEquals(unbeaten, _unbeaten)) _unbeaten = unbeaten;
    _gameMatches = watchMatchesOfGames(
      _games,
      reader: _reader,
      onFire: _onFire,
      unbeaten: _unbeaten,
    );
    _publish();
  }

  bool get isCurrent => isCurrentEvent(_games, _now());

  void _publish() {
    if (!mounted) return;
    final next = _next(
      // Nothing can match a filter about running boards once they are over.
      selected:
          _tracker.liveCount == 0 && (state.selected?.liveOnly ?? false)
              ? null
              : state.selected,
    );
    if (next != state) state = next;
  }

  WhatToWatchState _next({required WatchFilter? selected}) {
    final now = _now();
    final clocks =
        WatchFilter.timeTrouble.isOffered
            ? _tracker.timeTrouble(now)
            : const <String>[];
    final orderedAt = _orderedAt;
    if (orderedAt == null || now.difference(orderedAt) >= _clockOrderLasts) {
      _shortestClocks = clocks;
      _orderedAt = now;
    }
    return WhatToWatchState(
      pool: _pool,
      selected: selected,
      matches: {..._gameMatches, WatchFilter.timeTrouble: clocks.toSet()},
      shortestClocks: _shortestClocks,
      onFire: _onFire,
      unbeaten: _unbeaten,
    );
  }

  @override
  void dispose() {
    _ticker?.cancel();
    _ticker = null;
    super.dispose();
  }
}

/// Whether the event is on, or ended within the last days.
bool isCurrentEvent(List<WatchGame> games, DateTime now) {
  final latest = games
      .map((game) => game.roundStart)
      .nonNulls
      .fold<DateTime?>(
        null,
        (last, start) => last == null || start.isAfter(last) ? start : last,
      );
  return latest != null && now.difference(latest) < _unbeatenIsAbout;
}

/// A game on a board of its own, and White's points once it is over.
typedef OpenGameKey = ({String tourId, String gameId, double? whitePoints});

/// The flame and shield of the two players of an open game, as its card in the
/// event shows them.
///
/// They depend on the games these two already finished, so the event is read
/// once and not followed: following it would keep every open board asking for
/// all games of the event.
final openGameFormsProvider = FutureProvider.autoDispose
    .family<({PlayerForm? white, PlayerForm? black}), OpenGameKey>((
      ref,
      key,
    ) async {
      const none = (white: null, black: null);
      final rows = await _gamesOfEvent(ref, key);
      final row = rows.firstWhereOrNull((game) => game.id == key.gameId);
      final open = row == null ? null : watchGameOf(row);
      if (open == null) return none;
      final read = withResultsBeforeMoves(
        rows.map(watchGameOf).nonNulls.toList(),
        now: DateTime.now(),
      );
      final games = [
        for (final game in read)
          if (key.whitePoints case final points? when game.id == key.gameId)
            game.endedWith(points)
          else
            game,
      ];
      final pool = _poolOf(row!);
      final players = [
        for (final side in [open.white, open.black])
          if (side.fideId > 0) side.fideId,
      ]..sort();
      final shields =
          players.isEmpty || !isCurrentEvent(games, DateTime.now())
              ? const <int, int>{}
              : await ref.watch(
                unbeatenShieldsProvider((
                  pool: pool,
                  players: players.join(','),
                )).future,
              );
      final onFire = playersOnFire(
        games,
        bestRatings: await ref.watch(
          _bestRatingsReadProvider(
            (chessComPlayers(games).toList()..sort()).join(','),
          ).future,
        ),
      );
      final unbeaten = unbeatenPlayers(games, shields);
      final online = onlineRatingsOf(games);
      PlayerForm? form(WatchSide side) => PlayerForm.of(
        onFire: onFire,
        unbeaten: unbeaten,
        pool: pool,
        gameId: key.gameId,
        fideId: side.fideId,
        name: side.name,
        online: online,
      );
      return (white: form(open.white), black: form(open.black));
    });

/// The games the event's own page holds, else one read shared by the boards
/// opened from that event for some minutes.
Future<List<Games>> _gamesOfEvent(Ref ref, OpenGameKey key) async {
  bool hasGame(List<Games> games) => games.any((game) => game.id == key.gameId);
  final container = ref.container;
  final page = await _gamesOfOpenPage(ref, key.tourId);
  if (page != null && hasGame(page)) return page;
  final read = _eventGamesReadProvider(key.tourId);
  final games = await container.read(read.future);
  // Read before this round was paired.
  return hasGame(games) ? games : container.refresh(read.future);
}

/// The best ratings of these FIDE ids (in order, with commas between them),
/// shared by the boards opened from an event; null when they were not read.
final _bestRatingsReadProvider = FutureProvider.autoDispose
    .family<Map<int, int>?, String>((ref, players) async {
      final kept = ref.keepAlive();
      final over = Timer(const Duration(minutes: 5), kept.close);
      ref.onDispose(over.cancel);
      try {
        return await readBestFideRatings([
          for (final id in players.split(','))
            if (int.tryParse(id) case final id?) id,
        ]);
      } catch (error) {
        kept.close();
        debugPrint('What to watch: ratings not read: $error');
        return null;
      }
    });

final _eventGamesReadProvider = FutureProvider.autoDispose
    .family<List<Games>, String>((ref, tourId) async {
      final kept = ref.keepAlive();
      final over = Timer(const Duration(minutes: 5), kept.close);
      ref.onDispose(over.cancel);
      try {
        return await ref.read(gamesLocalStorage).fetchAndSaveGames(tourId);
      } catch (_) {
        kept.close();
        rethrow;
      }
    });

String _poolOf(Games game) => resolveTourFidePool(
  declared: game.fideTimeControl,
  clockText: game.timeControlText,
  eventLabel: game.timeControl,
  sectionName: game.sectionName,
);

/// The running board [game] describes, or null when it is not being played.
@visibleForTesting
WatchBoard? watchBoardOf(Games game) {
  final players = game.players;
  final fen = game.fen?.trim() ?? '';
  if (!GameStatus.fromString(game.status).isOngoing ||
      (game.lastMove?.trim() ?? '').isEmpty ||
      fen.isEmpty ||
      players == null ||
      players.length < 2) {
    return null;
  }
  return WatchBoard(
    gameId: game.id,
    fen: fen,
    pool: _poolOf(game),
    whiteClock: game.lastClockWhite,
    blackClock: game.lastClockBlack,
    lastMoveAt: game.lastMoveTime,
  );
}

/// [game] as the filters about players and results read it, or null without
/// two players.
WatchGame? watchGameOf(Games game) {
  final players = game.players;
  if (players == null || players.length < 2) return null;
  WatchSide side(Player player) => WatchSide(
    name: player.name,
    fideId: player.fideId,
    rating: player.rating,
    federation: player.fed,
    onlineRating: player.onlineRating,
  );
  return WatchGame(
    id: game.id,
    roundId: game.roundId,
    roundStart: game.roundStartsAt,
    white: side(players[0]),
    black: side(players[1]),
    whitePoints: whitePointsOf(GameStatus.fromString(game.status)),
    played: (game.lastMove?.trim() ?? '').isNotEmpty,
    lastMoveAt: game.lastMoveTime,
  );
}

/// White's points, or null while the game is not over.
double? whitePointsOf(GameStatus status) => switch (status) {
  GameStatus.whiteWins => 1,
  GameStatus.blackWins => 0,
  GameStatus.draw => 0.5,
  _ => null,
};
