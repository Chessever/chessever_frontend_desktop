import 'dart:async';

import 'package:chessever/providers/live_stream_lifecycle_provider.dart';
import 'package:chessever/repository/supabase/chess_player/chess_player_repository.dart';
import 'package:chessever/repository/supabase/game/game_repository.dart';
import 'package:chessever/repository/supabase/game/games.dart';
import 'package:chessever/repository/supabase/round/round_repository.dart';
import 'package:chessever/repository/supabase/tour/tour_repository.dart';
import 'package:chessever/screens/chessboard/provider/game_pgn_stream_provider.dart';
import 'package:chessever/screens/favorites/favorite_players_provider.dart';
import 'package:chessever/screens/favorites/story/favorite_story.dart';
import 'package:chessever/screens/standings/player_standing_model.dart';
import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever/widgets/game_filter/game_filter_model.dart';
import 'package:flutter/foundation.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// The Favorites page: every followed player with their line, biggest news
/// first, and who to follow next.
@immutable
class FavoriteStories {
  const FavoriteStories({
    required this.stories,
    required this.suggestions,
    required this.liveBatch,
  });

  final List<FavoriteStory> stories;

  /// More than a page shows; the page takes what it has room for.
  final List<StorySuggestion> suggestions;

  /// The games in play, followed on one connection.
  final LiveGamesBatchKey liveBatch;
}

/// [known] is the player on today's rating list; the favorite itself keeps
/// the rating and title of the day it was added.
StoryPlayer storyPlayerOf(
  PlayerStandingModel player, {
  ChessPlayer? known,
  int? peakRating,
}) {
  final title = known?.title ?? '';
  final rating = known?.rating ?? 0;
  return StoryPlayer(
    name: player.name,
    fideId: (player.fideId ?? 0) > 0 ? player.fideId : null,
    title: title.isEmpty ? player.title : title,
    federation: player.countryCode,
    rating: rating > 0 ? rating : player.score,
    peakRating: peakRating,
    memorialIdentity: _recordOf(player),
  );
}

String? _recordOf(PlayerStandingModel player) {
  final record = player.memorialSourceIdentity?.trim() ?? '';
  return record.isEmpty ? null : record;
}

/// See [StoryPlayer.keyOf].
String storyKeyOf(PlayerStandingModel player) => StoryPlayer.keyOf(
  name: player.name,
  fideId: player.fideId,
  memorialIdentity: player.memorialSourceIdentity,
);

/// Everybody once: older builds saved some players twice.
List<PlayerStandingModel> storyPeople(Iterable<PlayerStandingModel> players) =>
    {
      // The newest save comes first and wins.
      for (final player in players.toList().reversed)
        storyKeyOf(player): player,
    }.values.toList().reversed.toList();

/// What the page reads about the followed players. The list itself is read
/// again and again without a change, which must not start the page over.
String _peopleIn(AsyncValue<FavoritePlayersState> favorites) => [
  for (final player in favorites.valueOrNull?.players ?? const [])
    '${storyKeyOf(player)}|${player.name}|${player.score}|${player.title}',
].join('\n');

/// What has been read this session, so the page comes back at once and a
/// heart added elsewhere asks only for the new player.
class FavoriteStoryCache {
  final Map<int, ({DateTime at, List<GamesTourModel> games})> games = {};
  final Map<String, ({DateTime at, StoryEvent? event})> events = {};
  final Map<int, int> peaks = {};

  /// Players being asked for now, so a page that builds twice asks once.
  final Map<int, Future<void>> asking = {};
  final Set<int> peaksAsked = {};
  Future<void>? askingEvents;

  /// The games in play when they were last read; a change means a game began
  /// or ended.
  Set<String> live = const {};

  /// The page as it was last shown, for coming back to it.
  FavoriteStories? page;

  /// Whether a player's games are to be read now. [visit] is when the reader
  /// came to the page. While they stay, what begins and ends reaches it game
  /// by game (`_readLive`), so nobody's whole list is read again for that;
  /// the list of somebody who has not played for days is read rarely.
  bool gamesDue(int fideId, {required DateTime visit, required DateTime now}) {
    final entry = games[fideId];
    if (entry == null) return true;
    final active = entry.games.any((game) {
      final day = game.lastMoveTime ?? game.gameDay ?? game.dateStart;
      return day != null && now.difference(day).inDays < 4;
    });
    return now.difference(entry.at) >
        Duration(
          minutes:
              !active
                  ? 30
                  : entry.at.isBefore(visit)
                  ? 2
                  : 15,
        );
  }

  bool eventDue(
    String tourId, {
    required DateTime visit,
    required DateTime now,
  }) => switch (events[tourId]) {
    final entry? =>
      now.difference(entry.at) >
          Duration(minutes: entry.at.isBefore(visit) ? 1 : 5),
    null => true,
  };
}

final favoriteStoryCacheProvider = Provider<FavoriteStoryCache>(
  (ref) => FavoriteStoryCache(),
);

/// Whether the page is in view, and not in a tab behind another one.
final favoriteStoryVisibleProvider = StateProvider.autoDispose<bool>(
  (_) => true,
);

/// The followed players' games in play, by the server; null until it answers.
final favoriteStoryLiveIdsProvider =
    StateNotifierProvider.autoDispose<FavoriteStoryLiveIds, Set<String>?>((
      ref,
    ) {
      ref.watch(favoritePlayersNotifierProvider.select(_peopleIn));
      final players =
          ref.read(favoritePlayersNotifierProvider).valueOrNull?.players;
      final ids = FavoriteStoryLiveIds(ref.read(gameRepositoryProvider), {
        for (final player in players ?? const <PlayerStandingModel>[])
          if ((player.fideId ?? 0) > 0) player.fideId!,
      });
      void look() =>
          ids.looking =
              ref.read(favoriteStoryVisibleProvider) &&
              ref.read(liveGameStreamingLifecycleProvider);
      ref.listen(favoriteStoryVisibleProvider, (_, _) => look());
      ref.listen(liveGameStreamingLifecycleProvider, (_, _) => look());
      look();
      return ids;
    });

/// Asks which of the players' games are on, every half minute while the page
/// is in view ([looking]). The last good answer stands through an error.
class FavoriteStoryLiveIds extends StateNotifier<Set<String>?> {
  FavoriteStoryLiveIds(this._repository, this._players) : super(null) {
    _timer = Timer.periodic(_every, (_) {
      if (_looking) unawaited(ask());
    });
    unawaited(ask());
  }

  static const _every = Duration(seconds: 30);

  final GameRepository _repository;
  final Set<int> _players;
  Timer? _timer;
  bool _asking = false;

  bool _looking = true;
  set looking(bool value) {
    if (_looking == value) return;
    _looking = value;
    if (value) unawaited(ask());
  }

  Future<void> ask() async {
    if (_asking) return;
    _asking = true;
    try {
      final ids = await _repository.getLiveGameIdsOfPlayers(_players);
      if (!mounted || ids == null) return;
      if (state != null && setEquals(state, ids)) return;
      state = Set.unmodifiable(ids);
    } catch (error) {
      debugPrint('[FavoriteStories] live: $error');
    } finally {
      _asking = false;
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }
}

final favoriteStoriesProvider =
    AsyncNotifierProvider.autoDispose<FavoriteStoriesNotifier, FavoriteStories>(
      FavoriteStoriesNotifier.new,
    );

class FavoriteStoriesNotifier
    extends AutoDisposeAsyncNotifier<FavoriteStories> {
  /// Players asked for at the same time.
  static const _lanes = 8;

  /// Longer than the database lets a read run: a request without an answer
  /// must not hold everybody else's cards back.
  static const _patience = Duration(seconds: 12);

  DateTime? _visit;
  int _retries = 0;

  @override
  Future<FavoriteStories> build() {
    _visit ??= DateTime.now();
    ref.watch(favoritePlayersNotifierProvider.select(_peopleIn));
    final players =
        ref.read(favoritePlayersNotifierProvider).valueOrNull?.players ??
        const <PlayerStandingModel>[];
    return _load(storyPeople(players), ref.watch(favoriteStoryLiveIdsProvider));
  }

  /// The reader is back on the page after a while.
  void visit() {
    _visit = DateTime.now();
    _retries = 0;
    ref.invalidateSelf();
  }

  /// Some games could not be read: asks for those again, a few times.
  void _again() {
    if (_retries >= 3) return;
    _retries++;
    final timer = Timer(Duration(seconds: 15 * _retries), ref.invalidateSelf);
    ref.onDispose(timer.cancel);
  }

  Future<FavoriteStories> _load(
    List<PlayerStandingModel> players,
    Set<String>? live,
  ) async {
    final cache = ref.read(favoriteStoryCacheProvider);
    // Read before the first wait: the page may be gone after it.
    final repository = ref.read(gameRepositoryProvider);
    final tours = ref.read(tourRepositoryProvider);
    final rounds = ref.read(roundRepositoryProvider);
    final ranked = ref.read(chessPlayerRepositoryProvider);
    final now = DateTime.now();
    final visit = _visit ?? now;
    var gone = false;
    ref.onDispose(() => gone = true);
    final ids = {
      for (final player in players)
        if ((player.fideId ?? 0) > 0) player.fideId!,
    };

    final stale = [
      for (final id in ids)
        if (cache.gamesDue(id, visit: visit, now: now)) id,
    ];
    var failed = 0;
    Object? error;
    Future<void> ask(int id) async {
      final games = await repository
          .getLatestGamesOfPlayer(id, limit: kStoryGamesRead)
          .timeout(_patience);
      cache.games[id] = (at: now, games: _models(games));
    }

    await _inLanes(stale, (id) async {
      try {
        await (cache.asking[id] ??= ask(id).whenComplete(() {
          // Not returned: it is this very future, which would wait on itself.
          cache.asking.remove(id);
        }));
      } catch (e) {
        // One player's games failing leaves the others theirs.
        failed++;
        error = e;
        debugPrint('[FavoriteStories] games of $id: $e');
      }
    });
    if (failed == 0) _retries = 0;
    if (failed > 0 && !gone) _again();
    if (failed > 0 && !ids.any(cache.games.containsKey)) throw error!;

    if (live != null) await _readLive(repository, cache, ids, live);

    bool isLive(GamesTourModel game) =>
        live == null
            ? game.hasStarted && GameFilterHelper.isLiveNow(game)
            : live.contains(game.gameId);

    final byPlayer = <int, List<StoryGame>>{
      for (final id in ids)
        id: [
          for (final game in cache.games[id]?.games ?? const <GamesTourModel>[])
            if (StoryGame.of(game, id) case final story?) story,
        ],
    };
    final (known, _, _) =
        await (
          _readPlayers(ranked, ids),
          _readEvents(
            tours,
            rounds,
            cache,
            byPlayer.values,
            visit: visit,
            now: now,
          ),
          _readPeaks(ranked, cache, ids),
        ).wait;

    final events = {
      for (final MapEntry(:key, :value) in cache.events.entries)
        if (value.event != null) key: value.event!,
    };
    final stories = buildFavoriteStories(
      players: [
        for (final player in players)
          storyPlayerOf(
            player,
            known: known[player.fideId],
            peakRating: cache.peaks[player.fideId],
          ),
      ],
      gamesByPlayer: byPlayer,
      events: events,
      isLive: isLive,
      now: now,
      unread: {
        for (final id in ids)
          if (!cache.games.containsKey(id)) id,
      },
    );
    final suggested = buildStorySuggestions(
      stories: stories,
      gamesByPlayer: byPlayer,
      events: events,
      count: 6,
      now: now,
    );
    return cache.page = FavoriteStories(
      stories: stories,
      suggestions: await _rated(ranked, suggested),
      liveBatch: LiveGamesBatchKey(
        scopeId: 'favorites_story',
        gameIds: [
          for (final story in stories)
            if (story.live?.game.gameId case final id?) id,
        ],
      ),
    );
  }

  static List<GamesTourModel> _models(List<Games> games) => [
    for (final game in games)
      if ((game.players?.length ?? 0) > 1) GamesTourModel.fromGame(game),
  ];

  /// The games that began or ended since the last look, read once and given
  /// to the players in them. A game that is on carries its clocks and moves.
  static Future<void> _readLive(
    GameRepository repository,
    FavoriteStoryCache cache,
    Set<int> ids,
    Set<String> live,
  ) async {
    // Read whole already: a player's list alone has no clocks or moves.
    final whole = {
      for (final id in ids)
        for (final game in cache.games[id]?.games ?? const <GamesTourModel>[])
          if ((game.pgn ?? '').isNotEmpty) game.gameId,
    };
    final wanted = {
      ...live.difference(cache.live),
      ...cache.live.difference(live),
      ...live.difference(whole),
    };
    if (wanted.isEmpty) return;
    try {
      final games = _models(
        await repository.getGamesByIds(wanted.toList()).timeout(_patience),
      );
      for (final game in games) {
        for (final id in [game.whitePlayer.fideId, game.blackPlayer.fideId]) {
          final entry = ids.contains(id) ? cache.games[id] : null;
          if (entry == null) continue;
          cache.games[id!] = (
            at: entry.at,
            games: [game, ...entry.games.where((g) => g.gameId != game.gameId)],
          );
        }
      }
      // A result moves its own event's standings.
      final ended = cache.live.difference(live);
      for (final game in games) {
        if (ended.contains(game.gameId)) cache.events.remove(game.tourId);
      }
      cache.live = live;
    } catch (error) {
      debugPrint('[FavoriteStories] live games: $error');
    }
  }

  /// The event each player last played in, when it was in the last two weeks.
  static Future<void> _readEvents(
    TourRepository tourRepository,
    RoundRepository roundRepository,
    FavoriteStoryCache cache,
    Iterable<List<StoryGame>> players, {
    required DateTime visit,
    required DateTime now,
  }) async {
    final tours = <String>{};
    for (final games in players) {
      final last = games.fold<StoryGame?>(null, (newest, game) {
        if (game.day == null) return newest;
        return newest == null || !game.day!.isBefore(newest.day!)
            ? _newer(newest, game)
            : newest;
      });
      final day = last?.day;
      if (last == null || day == null) continue;
      if (now.difference(day).inDays > 14) continue;
      tours.add(last.game.tourId);
    }
    // The page builds again as soon as it knows who is playing.
    while (cache.askingEvents != null) {
      await cache.askingEvents;
    }
    final wanted = [
      for (final id in tours)
        if (id.isNotEmpty && cache.eventDue(id, visit: visit, now: now)) id,
    ];
    if (wanted.isEmpty) return;
    final done = Completer<void>();
    cache.askingEvents = done.future;
    try {
      final (standings, next) = await (
        tourRepository.getTourStandings(wanted),
        roundRepository.getNextRoundStarts(wanted, now: now),
      ).wait.timeout(_patience);
      for (final tour in standings) {
        final ranked = StoryEvent.isRanked(
          tour.format,
          teams: tour.players.any((p) => (p.team ?? '').isNotEmpty),
        );
        cache.events[tour.id] = (
          at: now,
          event:
              !ranked
                  ? null
                  : StoryEvent(
                    id: tour.id,
                    name: shortEventName(tour.name),
                    places: {
                      for (final p in tour.players)
                        if (p.fideId != null &&
                            p.rank != null &&
                            p.score != null)
                          p.fideId!: (
                            rank: p.rank!,
                            score: p.score!,
                            played: p.played,
                            ratingChange: p.ratingDiff,
                          ),
                    },
                    leaderScore: tour.players.fold(
                      0,
                      (best, p) => (p.score ?? 0) > best ? p.score! : best,
                    ),
                    nextRound: next[tour.id],
                    decidedLater: tour.decidedLater,
                  ),
        );
      }
    } catch (error) {
      // Without the standings the lines come from the games alone.
      debugPrint('[FavoriteStories] standings: $error');
    } finally {
      cache.askingEvents = null;
      done.complete();
    }
  }

  /// A game carries the rating it was played at, often a blitz one; who to
  /// follow is introduced by their classical rating.
  static Future<List<StorySuggestion>> _rated(
    ChessPlayerRepository repository,
    List<StorySuggestion> suggestions,
  ) async {
    if (suggestions.isEmpty) return suggestions;
    try {
      final players = await repository
          .getPlayersByFideIds([
            for (final s in suggestions)
              if (s.player.fideId case final id?) id,
          ])
          .timeout(_patience);
      return [
        for (final s in suggestions)
          s.withRating(players[s.player.fideId]?.rating ?? 0),
      ];
    } catch (error) {
      debugPrint('[FavoriteStories] ratings: $error');
      return [for (final s in suggestions) s.withRating(0)];
    }
  }

  static StoryGame _newer(StoryGame? a, StoryGame b) {
    if (a == null) return b;
    final before = a.game.lastMoveTime;
    final after = b.game.lastMoveTime;
    if (before == null || after == null) return b;
    return after.isBefore(before) && a.day == b.day ? a : b;
  }

  static Future<Map<int, ChessPlayer>> _readPlayers(
    ChessPlayerRepository repository,
    Set<int> ids,
  ) async {
    try {
      return await repository.getPlayersByFideIds(ids).timeout(_patience);
    } catch (error) {
      // The rating the favorite was saved with stands in.
      debugPrint('[FavoriteStories] ratings: $error');
      return const {};
    }
  }

  static Future<void> _readPeaks(
    ChessPlayerRepository repository,
    FavoriteStoryCache cache,
    Set<int> ids,
  ) async {
    final wanted = ids.difference(cache.peaksAsked);
    if (wanted.isEmpty) return;
    try {
      cache.peaks.addAll(
        await repository.getPeakRatings(wanted).timeout(_patience),
      );
      cache.peaksAsked.addAll(wanted);
    } catch (error) {
      debugPrint('[FavoriteStories] peak ratings: $error');
    }
  }

  static Future<void> _inLanes<T>(
    List<T> items,
    Future<void> Function(T item) run,
  ) async {
    var next = 0;
    Future<void> lane() async {
      while (next < items.length) {
        await run(items[next++]);
      }
    }

    await Future.wait([for (var i = 0; i < _lanes; i++) lane()]);
  }
}
