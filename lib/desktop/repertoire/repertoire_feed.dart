import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/repertoire/repertoire_match.dart';
import 'package:chessever/desktop/services/time_control_classifier.dart';
import 'package:chessever/repository/gamebase/search/gamebase_search_models.dart';
import 'package:chessever/repository/supabase/game/game_repository.dart';
import 'package:chessever/repository/supabase/game/games.dart';
import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever/widgets/game_filter/game_filter_model.dart';

/// How a Repertoire feed is read: the reader's pace, rating band and sort,
/// saved with the repertoire (the phone's `RepertoireState.filters`).
@immutable
class RepertoireFeedFilter {
  const RepertoireFeedFilter({
    this.pace = GameTimeControlFilter.all,
    this.minRating = GameFilter.defaultMinRating,
    this.maxRating = GameFilter.absoluteMaxRating,
    this.sort,
  });

  factory RepertoireFeedFilter.of(GameFilter filter) => RepertoireFeedFilter(
    pace: filter.timeControl,
    minRating: filter.minRating,
    maxRating: filter.maxRating,
    sort: filter.sorts.firstOrNull,
  );

  final GameTimeControlFilter pace;
  final int minRating;
  final int maxRating;

  /// One key, as the phone's single-key sort picker writes it. Null: by day,
  /// newest first.
  final GameSortCriterion? sort;

  bool get narrowed =>
      pace != GameTimeControlFilter.all ||
      minRating != GameFilter.defaultMinRating ||
      maxRating != GameFilter.absoluteMaxRating;

  /// Whether [game] is in this view's pace and band. A game whose clock
  /// cannot be read stays in every pace; a side without a rating does not
  /// count against the band.
  bool admits(GamesTourModel game) {
    if (pace != GameTimeControlFilter.all) {
      final category = repertoireGamePace(game);
      if (category != null && category != pace) return false;
    }
    if (minRating != GameFilter.defaultMinRating ||
        maxRating != GameFilter.absoluteMaxRating) {
      final ratings = [
        game.whitePlayer.rating,
        game.blackPlayer.rating,
      ].where((rating) => rating > 0);
      if (ratings.isEmpty) return minRating == GameFilter.defaultMinRating;
      final top = ratings.reduce((a, b) => a > b ? a : b);
      if (top < minRating || top > maxRating) return false;
    }
    return true;
  }

  @override
  bool operator ==(Object other) =>
      other is RepertoireFeedFilter &&
      other.pace == pace &&
      other.minRating == minRating &&
      other.maxRating == maxRating &&
      other.sort?.field == sort?.field &&
      other.sort?.direction == sort?.direction;

  @override
  int get hashCode =>
      Object.hash(pace, minRating, maxRating, sort?.field, sort?.direction);
}

/// The pace a game was played at, or null when its clock says nothing.
GameTimeControlFilter? repertoireGamePace(GamesTourModel game) {
  final fide = game.fideTimeControl?.trim().toLowerCase();
  final category = switch (fide) {
    'standard' || 'classical' => 'classical',
    'rapid' => 'rapid',
    'blitz' => 'blitz',
    _ => classifyTimeControlCategory(game.timeControlText),
  };
  return switch (category) {
    'classical' || 'standard' => GameTimeControlFilter.classical,
    'rapid' => GameTimeControlFilter.rapid,
    'blitz' || 'bullet' => GameTimeControlFilter.blitz,
    _ => null,
  };
}

@immutable
class RepertoireFeedKey {
  const RepertoireFeedKey(this.match, this.view);

  final RepertoireMatch match;
  final RepertoireFeedFilter view;

  @override
  bool operator ==(Object other) =>
      other is RepertoireFeedKey && other.match == match && other.view == view;

  @override
  int get hashCode => Object.hash(match, view);
}

/// One day of a feed: its games newest first.
typedef RepertoireFeedDay = ({DateTime day, List<GamesTourModel> games});

@immutable
class RepertoireFeedState {
  const RepertoireFeedState({
    this.days = const [],
    this.loading = false,
    this.loadingOlder = false,
    this.hasMore = false,
    this.error,
    this.loaded = false,
  });

  final List<RepertoireFeedDay> days;
  final bool loading;
  final bool loadingOlder;
  final bool hasMore;
  final String? error;

  /// The first read has answered (with games or without).
  final bool loaded;

  /// The games in play, first in the list (the phone's Live first).
  List<GamesTourModel> get live => [
    for (final day in days)
      for (final game in day.games)
        if (game.gameStatus == GameStatus.ongoing) game,
  ];

  List<GamesTourModel> get all => [for (final day in days) ...day.games];

  RepertoireFeedState copyWith({
    List<RepertoireFeedDay>? days,
    bool? loading,
    bool? loadingOlder,
    bool? hasMore,
    String? error,
    bool clearError = false,
    bool? loaded,
  }) => RepertoireFeedState(
    days: days ?? this.days,
    loading: loading ?? this.loading,
    loadingOlder: loadingOlder ?? this.loadingOlder,
    hasMore: hasMore ?? this.hasMore,
    error: clearError ? null : error ?? this.error,
    loaded: loaded ?? this.loaded,
  );
}

/// How far back one read looks for a day with games in view, as the old
/// pane did; the server answers each probe from its day index.
const int _kDayProbeLimit = 60;

/// A Repertoire feed: the games [RepertoireFeedKey.match] matches, by day
/// newest first, read through `repertoire_newest_day` and `repertoire_games`
/// (the phone's server functions), narrowed by [RepertoireFeedKey.view].
final repertoireFeedProvider = NotifierProvider.autoDispose
    .family<RepertoireFeedNotifier, RepertoireFeedState, RepertoireFeedKey>(
      RepertoireFeedNotifier.new,
    );

class RepertoireFeedNotifier
    extends AutoDisposeFamilyNotifier<RepertoireFeedState, RepertoireFeedKey> {
  int _generation = 0;

  @override
  RepertoireFeedState build(RepertoireFeedKey arg) {
    _generation++;
    if (arg.match.isEmpty) {
      return const RepertoireFeedState(loaded: true);
    }
    final generation = _generation;
    Future.microtask(() {
      if (generation == _generation) unawaited(_loadFirst(generation));
    });
    return const RepertoireFeedState(loading: true);
  }

  GameRepository get _repository => ref.read(gameRepositoryProvider);

  List<GamesTourModel> _models(List<Games> rows) {
    final models = <GamesTourModel>[];
    for (final row in rows) {
      try {
        final model = GamesTourModel.fromGame(row);
        if (arg.view.admits(model)) models.add(model);
      } catch (_) {
        // A row without two named players cannot be drawn as a card.
      }
    }
    return models;
  }

  /// The newest day before [before] (or the newest at all) with a game in
  /// view, and its games; null when there is none within reach.
  Future<({RepertoireFeedDay? day, bool more})> _nextDay(
    DateTime? before,
  ) async {
    var day = await _repository.getRepertoireNewestDay(
      match: arg.match,
      before: before,
    );
    var probes = 0;
    while (day != null && probes < _kDayProbeLimit) {
      probes++;
      final games = _models(
        await _repository.getRepertoireGamesOnDay(match: arg.match, day: day),
      );
      if (games.isNotEmpty) {
        return (day: (day: day, games: games), more: true);
      }
      day = await _repository.getRepertoireNewestDay(
        match: arg.match,
        before: day,
      );
    }
    return (day: null, more: day != null);
  }

  Future<void> _loadFirst(int generation) async {
    try {
      final next = await _nextDay(null);
      if (generation != _generation) return;
      state = RepertoireFeedState(
        days: [if (next.day case final day?) day],
        hasMore: next.day != null && next.more,
        loaded: true,
      );
    } catch (_) {
      if (generation != _generation) return;
      state = const RepertoireFeedState(
        error: 'Games could not be loaded. Try again.',
        loaded: true,
      );
    }
  }

  /// Reads the next older day with games in view.
  Future<void> loadOlder() async {
    if (state.loadingOlder || state.days.isEmpty || !state.hasMore) return;
    final generation = _generation;
    state = state.copyWith(loadingOlder: true, clearError: true);
    try {
      final next = await _nextDay(state.days.last.day);
      if (generation != _generation) return;
      state = state.copyWith(
        days: [...state.days, if (next.day case final day?) day],
        hasMore: next.day != null && next.more,
        loadingOlder: false,
      );
    } catch (_) {
      if (generation != _generation) return;
      state = state.copyWith(
        loadingOlder: false,
        error: 'Older games could not be loaded. Try again.',
      );
    }
  }

  /// Reads the newest day again: new games join the top, finished games
  /// take their result. Older days already read stay as they are.
  Future<void> refresh() async {
    if (state.loading || arg.match.isEmpty) return;
    final generation = _generation;
    try {
      final next = await _nextDay(null);
      if (generation != _generation) return;
      final fresh = next.day;
      if (fresh == null) return;
      final days = state.days.toList();
      if (days.isNotEmpty && days.first.day == fresh.day) {
        days[0] = fresh;
      } else {
        days.insert(0, fresh);
      }
      state = state.copyWith(
        days: days,
        hasMore: state.days.isEmpty ? next.more : state.hasMore,
        loaded: true,
        clearError: true,
      );
    } catch (_) {
      // A missed refresh is not shown: the list keeps what it had.
    }
  }

  /// Starts again from the newest day (a retry after an error).
  Future<void> reload() async {
    final generation = ++_generation;
    state = const RepertoireFeedState(loading: true);
    await _loadFirst(generation);
  }
}

/// [games] in the order a [view]'s sort asks for; by day (as read) when it
/// asks for none.
List<GamesTourModel> sortRepertoireGames(
  List<GamesTourModel> games,
  RepertoireFeedFilter view,
) {
  final sort = view.sort;
  if (sort == null) return games;
  int? value(GamesTourModel game) => switch (sort.field) {
    GamebaseSortField.whiteElo => game.whitePlayer.rating,
    GamebaseSortField.blackElo => game.blackPlayer.rating,
    GamebaseSortField.avgElo =>
      (game.whitePlayer.rating + game.blackPlayer.rating) ~/ 2,
    _ => game.bucketDate?.microsecondsSinceEpoch,
  };
  final ascending = sort.direction == GamebaseSortDirection.asc;
  final indexed =
      games.asMap().entries.toList()..sort((a, b) {
        final left = value(a.value);
        final right = value(b.value);
        if (left == null || right == null) {
          if (left == right) return a.key.compareTo(b.key);
          return left == null ? 1 : -1;
        }
        final order = ascending ? left.compareTo(right) : right.compareTo(left);
        return order != 0 ? order : a.key.compareTo(b.key);
      });
  return [for (final entry in indexed) entry.value];
}
