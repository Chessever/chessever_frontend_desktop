import 'dart:async';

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
  );
}

/// What has been read this session, so the page comes back at once and a
/// heart added elsewhere asks only for the new player.
class FavoriteStoryCache {
  static const _gamesLast = Duration(minutes: 2);
  static const _eventsLast = Duration(minutes: 1);

  final Map<int, ({DateTime at, List<GamesTourModel> games})> games = {};
  final Map<String, ({DateTime at, StoryEvent? event})> events = {};
  final Map<int, int> peaks = {};

  /// Players being asked for now, so a page that builds twice asks once.
  final Map<int, Future<void>> asking = {};
  final Set<int> peaksAsked = {};

  /// The games in play when they were last read; a change means a game began
  /// or ended.
  Set<String> live = const {};

  void clear() {
    games.clear();
    events.clear();
    live = const {};
  }

  bool gamesFresh(int fideId, DateTime now) => switch (games[fideId]) {
    final entry? => now.difference(entry.at) < _gamesLast,
    null => false,
  };

  bool eventFresh(String tourId, DateTime now) => switch (events[tourId]) {
    final entry? => now.difference(entry.at) < _eventsLast,
    null => false,
  };
}

final favoriteStoryCacheProvider = Provider<FavoriteStoryCache>(
  (ref) => FavoriteStoryCache(),
);

/// The followed players' games in play, by the server; null until it answers.
final favoriteStoryLiveIdsProvider =
    StateNotifierProvider.autoDispose<FavoriteStoryLiveIds, Set<String>?>((
      ref,
    ) {
      final players = ref.watch(
        favoritePlayersNotifierProvider.select((s) => s.valueOrNull?.players),
      );
      return FavoriteStoryLiveIds(ref.read(gameRepositoryProvider), {
        for (final player in players ?? const <PlayerStandingModel>[])
          if ((player.fideId ?? 0) > 0) player.fideId!,
      });
    });

/// Asks which of the players' games are on, every half minute while the page
/// is in view ([visible]). The last good answer stands through an error.
class FavoriteStoryLiveIds extends StateNotifier<Set<String>?> {
  FavoriteStoryLiveIds(this._repository, this._players) : super(null) {
    _timer = Timer.periodic(_every, (_) {
      if (visible) unawaited(ask());
    });
    unawaited(ask());
  }

  static const _every = Duration(seconds: 30);

  final GameRepository _repository;
  final Set<int> _players;
  Timer? _timer;
  bool _asking = false;

  bool get visible => _visible;
  bool _visible = true;
  set visible(bool value) {
    if (_visible == value) return;
    _visible = value;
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

  @override
  Future<FavoriteStories> build() async {
    final players =
        ref.watch(
          favoritePlayersNotifierProvider.select((s) => s.valueOrNull?.players),
        ) ??
        const <PlayerStandingModel>[];
    final live = ref.watch(favoriteStoryLiveIdsProvider);
    return _load(players, live);
  }

  /// Pull to refresh: everything again.
  Future<void> refresh() async {
    ref.read(favoriteStoryCacheProvider).clear();
    ref.invalidateSelf();
    await future;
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
    final ids = {
      for (final player in players)
        if ((player.fideId ?? 0) > 0) player.fideId!,
    };

    final stale = ids.where((id) => !cache.gamesFresh(id, now)).toList();
    var failed = 0;
    Object? error;
    Future<void> ask(int id) async {
      final games = await repository.getLatestGamesOfPlayer(
        id,
        limit: kStoryGamesRead,
      );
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
    if (failed > 0 && failed == ids.length && cache.games.isEmpty) {
      throw error!;
    }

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
          _readEvents(tours, rounds, cache, byPlayer.values, now),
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
    );
    final suggested = buildStorySuggestions(
      stories: stories,
      gamesByPlayer: byPlayer,
      events: events,
      count: 6,
      now: now,
    );
    return FavoriteStories(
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
      final games = _models(await repository.getGamesByIds(wanted.toList()));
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
      // A result moves the standings too.
      if (cache.live.difference(live).isNotEmpty) cache.events.clear();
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
    Iterable<List<StoryGame>> players,
    DateTime now,
  ) async {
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
    final wanted = [
      for (final id in tours)
        if (id.isNotEmpty && !cache.eventFresh(id, now)) id,
    ];
    if (wanted.isEmpty) return;
    try {
      final (standings, next) =
          await (
            tourRepository.getTourStandings(wanted),
            roundRepository.getNextRoundStarts(wanted, now: now),
          ).wait;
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
      final players = await repository.getPlayersByFideIds([
        for (final s in suggestions)
          if (s.player.fideId case final id?) id,
      ]);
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
      return await repository.getPlayersByFideIds(ids);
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
      cache.peaks.addAll(await repository.getPeakRatings(wanted));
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
